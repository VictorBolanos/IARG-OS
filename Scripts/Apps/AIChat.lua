---------------------------------------------------------------------------
-- AIChat.lua -- AI chat (run ai)
--   Enter send   Esc exit   Ctrl+L new chat   Ctrl+C stop waiting
--   Ctrl+S save the chat to a file            Up repeat the last message
--   Ctrl+Up/Down, PageUp/PageDown scroll
-- The settings are in ~/ai.cfg, see AIClient.lua.
--
-- History is kept in UTF-8 (what the API speaks). Text typed on the gadget
-- uses the font glyph bytes 127-130 for ñ Ñ ¿ ¡ and is converted with
-- Utils:ToUTF8 before storing; it is converted back only for display.
---------------------------------------------------------------------------

-- BD, VFS, Utils, SaveSystem, AIClient, Net are globals loaded by IARG-OS.lua

AIChat = { KeyRepeat = "all" }

local SESSION_KEY = "__aichat_session__"
local MAX_HISTORY = 20      -- messages kept in the session and sent to the API
local MAX_INPUT   = 1000
local INPUT_ROWS  = 3
local DEFAULT_SYSTEM = "You are IARG, the assistant built into IARG-OS, a small retro computer "
    .. "with an 82-column text screen. Answer briefly (under 120 words) in plain text, "
    .. "without markdown, tables or emoji. Reply in the user's language."

local _video, _font, _theme, _onClose
local _history = {}         -- { role, content }
local _lines   = {}         -- { text, kind } ready to draw
local _field   = { text = "", cursor = 0 }
local _blink   = 0
local _scroll  = 0
local _request = nil        -- handle while waiting for the answer
local _waiting = false
local _session = 0          -- answers of an older chat are ignored

---------------------------------------------------------------------------
-- Screen lines

local function push(prefix, text, kind)
    for i, ln in ipairs(Utils:WrapText(text, BD.CLI_CHARS - #prefix)) do
        table.insert(_lines, { (i == 1 and prefix or string.rep(" ", #prefix)) .. ln, kind })
    end
    _scroll = 0
end

local function pushMessage(msg)
    if msg.role == "user" then
        push("You: ", Utils:FixEncoding(msg.content), "prompt")
    else
        push("AI:  ", AIClient:ToScreen(msg.content), "text")
    end
    push("", "", "dim")
end

---------------------------------------------------------------------------
-- Session, saved in a hidden file: one "role|content" per line

local function trimHistory()
    while #_history > MAX_HISTORY do table.remove(_history, 1) end
    -- Never start the context with an orphan assistant reply
    while #_history > 0 and _history[1].role ~= "user" do table.remove(_history, 1) end
end

local function saveSession()
    trimHistory()
    local parts = {}
    for _, msg in ipairs(_history) do
        table.insert(parts, msg.role .. "|" .. msg.content:gsub("\\", "\\\\"):gsub("\n", "\\n"))
    end
    local root = VFS:GetRoot()
    local node = VFS:FindChild(root, SESSION_KEY) or VFS:CreateFile(root, SESSION_KEY, BD.NT_TXT, "")
    if node then node.data = table.concat(parts, "\n") end
    if not SaveSystem:Save(OSConfig) then
        push("", "Chat not saved: " .. tostring(SaveSystem:LastError()), "error")
    end
end

local function loadSession()
    _history = {}
    local node = VFS:FindChild(VFS:GetRoot(), SESSION_KEY)
    for line in ((node and node.data or "") .. "\n"):gmatch("([^\n]*)\n") do
        local role, content = line:match("^(%a+)|(.*)$")
        if role then
            content = content:gsub("\\(.)", function(c) return c == "n" and "\n" or c end)
            table.insert(_history, { role = role, content = content })
        end
    end
    trimHistory()
end

---------------------------------------------------------------------------
-- Conversation

local function send(text)
    local msg = { role = "user", content = Utils:ToUTF8(text) }
    table.insert(_history, msg)
    trimHistory()
    pushMessage(msg)
    _waiting = true
    local session = _session
    _request = AIClient:Chat(AIClient:Config().system or DEFAULT_SYSTEM, _history, function(answer, err)
        if session ~= _session then return end
        _waiting, _request = false, nil
        if err then
            -- Take the question back so it can be sent again with Enter
            table.remove(_history)
            push("", err, "error")
            push("", "", "dim")
            if _field.text == "" then _field = { text = text, cursor = #text } end
            return
        end
        local reply = { role = "assistant", content = answer }
        table.insert(_history, reply)
        pushMessage(reply)
        saveSession()
    end)
end

local function stopWaiting()
    if not _waiting then return end
    Net:Cancel(_request)
    _waiting, _request = false, nil
    _session = _session + 1
    table.remove(_history)
end

local function export()
    if #_history == 0 then push("", "Nothing to save yet.", "dim"); return end
    local root, n = VFS:GetRoot(), 1
    while VFS:FindChild(root, "chat" .. n .. ".txt") do n = n + 1 end
    local parts = {}
    for _, msg in ipairs(_history) do
        local text = msg.role == "user" and Utils:FixEncoding(msg.content) or AIClient:ToScreen(msg.content)
        table.insert(parts, (msg.role == "user" and "You: " or "AI: ") .. text)
    end
    local text = table.concat(parts, "\n\n"):sub(1, BD.TP_MAX_CHARS)
    local node, err = VFS:Write("chat" .. n .. ".txt", root, text)
    if node and not SaveSystem:Save(OSConfig) then node, err = nil, SaveSystem:LastError() end
    push("", node and "Saved to " .. VFS:DisplayPath(node) or "Not saved: " .. tostring(err), node and "success" or "error")
end

---------------------------------------------------------------------------
-- Layout: the input grows up to INPUT_ROWS rows

local function inputRows()
    return math.min(INPUT_ROWS, math.floor(#_field.text / (BD.CLI_CHARS - 2)) + 1)
end

local function visibleLines()
    return math.floor((BD.SH - 5 - inputRows() * BD.CHAR_H - BD.CONTENT_Y - 2) / BD.CHAR_H)
end

local function scrollBy(n)
    _scroll = math.max(0, math.min(_scroll + n, #_lines - visibleLines()))
end

---------------------------------------------------------------------------
-- App

function AIChat:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    _lines, _blink, _waiting, _request = {}, 0, false, nil
    _session = _session + 1
    local cfg = AIClient:Config()
    push("", "Model: " .. cfg.model, "dim")
    push("", "Ctrl+L new chat   Ctrl+S save to file   PageUp/PageDown scroll   Esc exit", "dim")
    push("", "", "dim")
    if not cfg.apikey then
        push("", "There is no API key yet. To get a free one, go to console.groq.com and then:", "error")
        push("", "  edit ~/ai.cfg      and write one line:  apikey=gsk_...", "text")
        push("", "", "dim")
    end
    loadSession()
    for _, msg in ipairs(_history) do pushMessage(msg) end
end

-- However the app ends, a pending answer is not wanted any more
function AIChat:OnClose() stopWaiting() end

function AIChat:HandleKey(name, shift, ctrl)
    _blink = 0
    if name == "Escape" then _onClose()
    elseif ctrl and name == "C" then
        if _waiting then stopWaiting(); push("", "Stopped.", "dim") else _field = { text = "", cursor = 0 } end
    elseif ctrl and name == "L" then
        stopWaiting()
        _lines, _history = {}, {}
        push("", "New chat.", "dim")
        saveSession()
    elseif ctrl and name == "S" then export()
    elseif name == "PageUp" then scrollBy(visibleLines() - 1)
    elseif name == "PageDown" then scrollBy(1 - visibleLines())
    elseif ctrl and name == "UpArrow" then scrollBy(1)
    elseif ctrl and name == "DownArrow" then scrollBy(-1)
    elseif name == "UpArrow" then
        for i = #_history, 1, -1 do
            if _history[i].role == "user" then
                local text = Utils:FixEncoding(_history[i].content)
                _field = { text = text, cursor = #text }
                break
            end
        end
    elseif name == "Return" or name == "KeypadEnter" then
        local text = _field.text:match("^%s*(.-)%s*$")
        if text ~= "" and not _waiting then
            _field = { text = "", cursor = 0 }
            send(text)
        end
    else
        Utils:EditField(_field, name, shift, ctrl, MAX_INPUT)
    end
end

function AIChat:Update()
    _blink = (_blink + 1) % (BD.CURSOR_BLINK * 2)
end

function AIChat:Draw()
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)
    local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end

    -- Conversation
    local vis = visibleLines() - (_waiting and 1 or 0)
    local first = math.max(1, #_lines - vis + 1 - _scroll)
    local y = BD.CONTENT_Y + 2
    for i = first, math.min(#_lines, first + vis - 1) do
        text(2, y, _lines[i][1], _theme[_lines[i][2]])
        y = y + BD.CHAR_H
    end
    if _waiting then text(2, y, "AI:  thinking" .. string.rep(".", math.floor(_blink / 15) + 1), _theme.dim) end

    -- Input box, scrolled so the cursor row is always visible
    local width, rows = BD.CLI_CHARS - 2, inputRows()
    local top = BD.SH - 2 - rows * BD.CHAR_H
    _video:DrawLine(vec2(0, top - 2), vec2(BD.SW - 1, top - 2), _theme.dim)
    if _scroll > 0 then
        local info = _scroll .. " more below"
        text(BD.SW - (#info + 1) * BD.CHAR_W, top - 2 - BD.CHAR_H, info, _theme.prompt)
    end
    text(2, top, ">", _theme.prompt)
    local curRow = math.floor(_field.cursor / width)
    local firstRow = math.max(0, curRow - rows + 1)
    for r = 0, rows - 1 do
        local from = (firstRow + r) * width
        text(10, top + r * BD.CHAR_H, _field.text:sub(from + 1, from + width), _theme.text)
    end
    if _blink < BD.CURSOR_BLINK then
        local cx = 10 + (_field.cursor - curRow * width) * BD.CHAR_W
        local cy = top + (curRow - firstRow) * BD.CHAR_H
        _video:DrawLine(vec2(cx, cy), vec2(cx, cy + BD.CHAR_H - 1), _theme.cursor)
    end
end

---------------------------------------------------------------------------

return AIChat
