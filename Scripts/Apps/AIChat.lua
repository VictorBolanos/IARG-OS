---------------------------------------------------------------------------
-- AIChat.lua -- AI Chat for IARG-OS
-- Provider: Groq (free) -- sign up at console.groq.com
-- Create ai.cfg in root (one key=value per line):
--   apikey=gsk_xxx
--   model=llama-3.3-70b-versatile          (optional)
--   url=https://.../v1/chat/completions    (optional, any OpenAI-compatible API)
--   system=You are ...                     (optional system prompt)
-- run ai  |  Enter=send  ESC=exit  Ctrl+L=clear  Ctrl+Up/Down=scroll
--
-- History is kept in UTF-8 (what the API speaks). Text typed on the gadget
-- uses the font glyph bytes 127-130 for ñ Ñ ¿ ¡ and is converted with
-- Utils:ToUTF8 before storing; text is converted back with
-- Utils:FixEncoding only for display.
---------------------------------------------------------------------------

-- BD, VFS are globals loaded by IARG-OS.lua

AIChat = {}

local _video, _font, _theme, _wifi, _onClose
local _apikey  = ""
local _model   = "llama-3.3-70b-versatile"
local _url     = "https://api.groq.com/openai/v1/chat/completions"
local _history = {}
local _lines   = {}
local _input, _cursor, _blink = "", 0, 0
local _scroll  = 0
local _pending, _waiting, _dotT, _dots = nil, false, 0, 0
local _sw, _sh, _chatY, _chatH, _promptY, _sepY, _charsW
local SESSION_KEY = "__aichat_session__"
local MAX_HISTORY = 20      -- messages kept in the session and sent to the API
local DEFAULT_SYSTEM = "You are IARG, the assistant built into IARG-OS, a small retro computer "
    .. "with a 82-column text screen. Answer briefly (under 120 words) in plain text, "
    .. "without markdown, tables or emoji. Reply in the user's language."
local _system = DEFAULT_SYSTEM

---------------------------------------------------------------------------
local function tp(x, y, txt, col)
    if not _font or not _video then return end
    for i = 1, #txt do
        local ch = txt:sub(i,i)
        local spriteCol, spriteRow = Utils:GetSpriteCoords(ch)
        _video:DrawSprite(vec2(x+(i-1)*BD.CHAR_W,y),_font,
            spriteCol,spriteRow,col,color.clear)
    end
end

local function wrap(txt, maxW)
    return Utils:WrapText(txt, maxW)
end

local function pushLines(prefix, text, colorKey)
    local maxW = _charsW - #prefix
    if maxW < 10 then maxW = 10 end
    local wrapped = wrap(text, maxW)
    for i, ln in ipairs(wrapped) do
        local display = (i==1) and (prefix..ln) or (string.rep(" ",#prefix)..ln)
        table.insert(_lines, {text=display, col=colorKey})
    end
    table.insert(_lines, {text="", col="sys"})
    _scroll = 0
end

local function pushSys(text)
    for _, ln in ipairs(wrap(text, _charsW)) do
        table.insert(_lines, {text=ln, col="sys"})
    end
    _scroll = 0
end

local function pushErr(text)
    for _, ln in ipairs(wrap(text, _charsW)) do
        table.insert(_lines, {text=ln, col="err"})
    end
    table.insert(_lines, {text="", col="sys"})
    _scroll = 0
end

---------------------------------------------------------------------------
local function fixEncoding(s)
    return Utils:FixEncoding(s)
end

local function stripMarkdown(s)
    s = s:gsub("%*%*(.-)%*%*","%1"):gsub("__(.-)__","%1")
    s = s:gsub("%*(.-)%*","%1"):gsub("`(.-)`%s*","%1")
    s = s:gsub("^#+%s*",""):gsub("\n#+%s*","\n")
    s = s:gsub("\n[%-%*]%s+","\n"):gsub("^[%-%*]%s+","")
    return s
end

local function trimHistory()
    while #_history > MAX_HISTORY do table.remove(_history, 1) end
    -- Never start the context with an orphan assistant reply
    while #_history > 0 and _history[1].role ~= "user" do table.remove(_history, 1) end
end

-- Stores the session in its VFS node. persist=true also writes the flash.
local function saveSession(persist)
    trimHistory()
    local parts = {}
    for _, msg in ipairs(_history) do
        local safe = msg.content:gsub("|","||"):gsub("\n","\\n")
        table.insert(parts, msg.role.."|"..safe)
    end
    local root = VFS:GetRoot()
    local node = VFS:FindChild(root, SESSION_KEY)
    if not node then
        node = VFS:CreateFile(root, SESSION_KEY, BD.NT_TXT, "")
    end
    if node then node.data = table.concat(parts,"\n") end
    if persist and SaveSystem and OSConfig then SaveSystem:Save(OSConfig) end
end

local function loadSession()
    local root = VFS:GetRoot()
    local node = VFS:FindChild(root, SESSION_KEY)
    if not node or not node.data or #node.data==0 then return false end
    _history = {}
    for line in (node.data.."\n"):gmatch("([^\n]*)\n") do
        local role, content = line:match("^([^|]+)|(.*)$")
        if role and content then
            content = content:gsub("\\n","\n"):gsub("||","|")
            table.insert(_history, {role=role, content=content})
        end
    end
    -- Old sessions stored ñ/¿/¡ as font glyph bytes; normalise to UTF-8
    for _, msg in ipairs(_history) do
        if msg.role == "user" then msg.content = Utils:ToUTF8(msg.content) end
    end
    trimHistory()
    return #_history > 0
end

local function loadConfig()
    local root = VFS:GetRoot()
    local node = VFS:FindChild(root, "ai.cfg")
    if not node or not node.data or #node.data==0 then return false end
    for line in (node.data.."\n"):gmatch("([^\n]*)\n") do
        local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
        if k=="apikey" and v and #v>0 then _apikey=v end
        if k=="model"  and v and #v>0 then _model=v  end
        if k=="url"    and v and #v>0 then _url=v    end
        if k=="system" and v and #v>0 then _system=v:gsub("\\n","\n") end
    end
    return true
end

local function jsonStr(s)
    s=s:gsub('\\','\\\\'):gsub('"','\\"')
    s=s:gsub('\n','\\n'):gsub('\r','\\r'):gsub('\t','\\t')
    return '"'..s..'"'
end

local function buildBody()
    local parts = {}
    if _system and #_system > 0 then
        table.insert(parts,'{"role":"system","content":'..jsonStr(_system)..'}')
    end
    for _, msg in ipairs(_history) do
        table.insert(parts,'{"role":'..jsonStr(msg.role)..',"content":'..jsonStr(msg.content)..'}')
    end
    return '{"model":'..jsonStr(_model)..',"messages":['..table.concat(parts,",")..'],"max_tokens":1024}'
end

-- Encode a Unicode code point as UTF-8
local function utf8char(cp)
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
    end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 0x1000),
            0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end
    return string.char(0xF0 + math.floor(cp / 0x40000),
        0x80 + math.floor(cp / 0x1000) % 0x40,
        0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local ESCAPES = { n="\n", t="\t", r="\r", b="", f="", ['"']='"', ["\\"]="\\", ["/"]="/" }

-- Reads the JSON string literal whose opening quote is at index q.
-- Returns the decoded UTF-8 text, or nil if the string is not closed.
local function readJsonString(txt, q)
    local out = {}
    local i = q + 1
    local n = #txt
    while i <= n do
        local c = txt:sub(i, i)
        if c == '"' then
            return table.concat(out)
        elseif c == "\\" then
            local e = txt:sub(i + 1, i + 1)
            if e == "u" then
                local cp = tonumber(txt:sub(i + 2, i + 5), 16)
                i = i + 6
                if cp and cp >= 0xD800 and cp <= 0xDBFF and txt:sub(i, i + 1) == "\\u" then
                    local lo = tonumber(txt:sub(i + 2, i + 5), 16)
                    if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                        cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                        i = i + 6
                    end
                end
                if cp then table.insert(out, utf8char(cp)) end
            else
                table.insert(out, ESCAPES[e] or e)
                i = i + 2
            end
        else
            -- Copy a run of plain characters in one go
            local j = txt:find('["\\]', i)
            if not j then return nil end
            table.insert(out, txt:sub(i, j - 1))
            i = j
        end
    end
    return nil
end

-- Finds "key": "<string>" after position from and returns the decoded string
local function jsonField(txt, key, from)
    local _, e = txt:find('"' .. key .. '"%s*:%s*"', from or 1)
    if not e then return nil end
    return readJsonString(txt, e)
end

local function parseBody(txt)
    if not txt or #txt==0 then return nil,"empty response" end
    -- OpenAI format: {"choices":[{"message":{"role":"assistant","content":"..."}}]}
    local choices = txt:find('"choices"', 1, true)
    local content = jsonField(txt, "content", choices or 1)
    if content then return content, nil end
    -- Error format: {"error":{"message":"..."}}
    local errPos = txt:find('"error"', 1, true)
    local err = errPos and jsonField(txt, "message", errPos)
    return nil, err or "could not parse response"
end

-- Error message from a non-200 response body, if the API sent one
local function apiError(txt)
    if not txt then return nil end
    local errPos = txt:find('"error"', 1, true)
    if not errPos then return nil end
    return jsonField(txt, "message", errPos)
end

local function sendMessage(userText)
    if _waiting then return end
    if #_apikey==0 then pushErr("No API key. Create 'ai.cfg' in root."); return end
    if not _wifi   then pushErr("Wifi module not found."); return end
    if _wifi.AccessDenied then pushErr("Network permission denied."); return end
    table.insert(_history, {role="user", content=Utils:ToUTF8(userText)})
    pushLines("You: ", userText, "user")
    saveSession(false)
    _waiting=true; _dots=0; _dotT=0
    local headers = {Authorization="Bearer ".._apikey}
    _pending = _wifi:WebCustomRequest(_url,"POST",headers,"application/json",buildBody())
end

---------------------------------------------------------------------------
function AIChat:HandleWifiEvent(event)
    if not _waiting then return end
    if event.RequestHandle ~= _pending then return end
    _waiting=false; _pending=nil
    if event.IsError then pushErr("Network error: "..(event.ErrorMessage or "unknown")); return end
    if event.ResponseCode==401 then pushErr("HTTP 401: Invalid API key."); return end
    if event.ResponseCode==429 then pushErr("HTTP 429: Rate limit. Retry later."); return end
    if event.ResponseCode~=200 then
        local msg = apiError(event.Text)
        pushErr("HTTP "..tostring(event.ResponseCode)..(msg and (": "..fixEncoding(msg)) or ""))
        return
    end
    local text, err = parseBody(event.Text)
    if err then
        pushErr("Parse error: "..fixEncoding(err))
    else
        table.insert(_history, {role="assistant", content=text})
        pushLines("AI:  ", fixEncoding(stripMarkdown(text)), "ai")
        saveSession(true)
    end
end

---------------------------------------------------------------------------
function AIChat:_toChar(name, shift)
    return Utils:InputToChar(name, shift)
end

---------------------------------------------------------------------------
function AIChat:HandleKey(name, shift, ctrl)
    if name=="Escape" then if _onClose then _onClose() end; return end
    if ctrl and name=="L" then
        _lines={}; _history={}; _scroll=0
        saveSession(true); pushSys("Chat cleared."); return
    end
    local vis = math.floor(_chatH/BD.CHAR_H)
    if ctrl and name=="UpArrow" then
        _scroll=math.min(_scroll+1, math.max(0,#_lines-vis)); return
    end
    if ctrl and name=="DownArrow" then _scroll=math.max(0,_scroll-1); return end
    if _waiting then return end
    if name=="LeftArrow"  then _cursor=math.max(0,_cursor-1); return end
    if name=="RightArrow" then _cursor=math.min(#_input,_cursor+1); return end
    if name=="Home"       then _cursor=0; return end
    if name=="End"        then _cursor=#_input; return end
    if name=="Backspace" then
        if _cursor>0 then _input=_input:sub(1,_cursor-1).._input:sub(_cursor+1); _cursor=_cursor-1 end
        return
    end
    if name=="Delete" then
        if _cursor<#_input then _input=_input:sub(1,_cursor).._input:sub(_cursor+2) end
        return
    end
    if name=="Return" or name=="KeypadEnter" then
        local msg=_input:match("^%s*(.-)%s*$")
        if msg and #msg>0 then sendMessage(msg); _input=""; _cursor=0 end
        return
    end
    if #_input < _charsW-4 then
        local ch = self:_toChar(name,shift)
        if ch then _input=_input:sub(1,_cursor)..ch.._input:sub(_cursor+1); _cursor=_cursor+1 end
    end
end

---------------------------------------------------------------------------
function AIChat:Init(video, font, theme, wifi, onClose)
    _video=video; _font=font; _theme=theme; _wifi=wifi; _onClose=onClose
    _sw=video.Width; _sh=video.Height
    local promptH=BD.CHAR_H+4
    _promptY=_sh-promptH+1; _sepY=_sh-promptH-2
    _chatY=BD.CONTENT_Y+2; _chatH=_sepY-_chatY-2
    _charsW=math.floor((_sw-4)/BD.CHAR_W)
    _lines={}; _history={}; _input=""; _cursor=0
    _blink=0; _scroll=0; _waiting=false; _pending=nil
    _apikey=""; _system=DEFAULT_SYSTEM
    local ok=loadConfig()
    pushSys("IARG-OS AI Chat  |  model: ".._model)
    pushSys("Ctrl+L=clear  Ctrl+Up/Down=scroll  ESC=exit")
    if not ok or #_apikey==0 then
        pushErr("No API key! Create 'ai.cfg' in root: apikey=gsk_...")
        pushSys("Free key at: console.groq.com")
    else
        if loadSession() and #_history>0 then
            for _, msg in ipairs(_history) do
                local prefix = msg.role=="user" and "You: " or "AI:  "
                local text   = msg.role=="user" and msg.content or stripMarkdown(msg.content)
                pushLines(prefix, fixEncoding(text), msg.role=="user" and "user" or "ai")
            end
            pushSys("-- Session restored ("..#_history.." messages) --")
        else
            pushSys("Ready. Type a message and press Enter.")
        end
    end
    pushSys(string.rep("-", math.min(_charsW,42)))
end

---------------------------------------------------------------------------
function AIChat:Update()
    _blink=_blink+1
    if _blink>=BD.CURSOR_BLINK*2 then _blink=0 end
    if _waiting then
        _dotT=_dotT+1
        if _dotT>=15 then _dotT=0; _dots=(_dots%4)+1 end
    end
end

---------------------------------------------------------------------------
function AIChat:Draw()
    if not _video or not _theme then return end
    local colMap={user=_theme.prompt,ai=_theme.text,sys=_theme.dim,err=_theme.error}
    _video:FillRect(vec2(0,BD.CONTENT_Y),vec2(_sw-1,_sh-1),_theme.bg)
    local vis=math.floor(_chatH/BD.CHAR_H)
    local total=#_lines
    local maxS=math.max(0,total-vis)
    if _scroll>maxS then _scroll=maxS end
    local extraLine=nil
    if _waiting then
        extraLine={text="AI:  "..string.rep(".",_dots),col="ai"}
        total=total+1
    end
    local startIdx=math.max(1,total-vis+1-_scroll)
    for i=startIdx, startIdx+vis-1 do
        if i>=1 then
            local entry=nil
            if i<=#_lines then
                entry=_lines[i]
            elseif extraLine and i==#_lines+1 then
                entry=extraLine
            end
            if entry==nil then break end
            local lineY=_chatY+(i-startIdx)*BD.CHAR_H
            if entry.text~="" then
                tp(2,lineY,entry.text,colMap[entry.col] or _theme.dim)
            end
        end
    end
    if _scroll>0 then
        local ind="^".._scroll
        tp(_sw-(#ind+1)*BD.CHAR_W,_chatY,ind,_theme.dim)
    end
    _video:DrawLine(vec2(0,_sepY),vec2(_sw-1,_sepY),_theme.dim)
    if _waiting then
        tp(2,_promptY,"Waiting"..string.rep(".",_dots),_theme.dim)
    else
        local pfx="> "
        tp(2,_promptY,pfx,_theme.prompt)
        local ix=2+#pfx*BD.CHAR_W
        tp(ix,_promptY,_input,_theme.text)
        if _blink<BD.CURSOR_BLINK then
            local cx=ix+_cursor*BD.CHAR_W
            _video:DrawLine(vec2(cx,_promptY),vec2(cx,_promptY+BD.CHAR_H-1),_theme.cursor)
        end
    end
end

---------------------------------------------------------------------------

return AIChat