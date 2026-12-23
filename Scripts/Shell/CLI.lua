---------------------------------------------------------------------------
-- CLI.lua -- Console: output buffer, input line, history and keys
--
-- The commands are in Commands.lua and the interpreter in Shell.lua. This
-- file only shows text and edits the line:
--   Enter run          Tab complete         Up/Down history
--   Ctrl+Up/Down, PageUp/PageDown scroll    Ctrl+Left/Right jump a word
--   Ctrl+C cancel      Ctrl+U delete to the start      Ctrl+L clear
---------------------------------------------------------------------------

-- BD, VFS, Utils, Shell are globals loaded by IARG-OS.lua

CLI = { KeyRepeat = "all" }

local MAX_OUTPUT  = 400     -- lines kept
local MAX_HISTORY = 50

local _video, _font, _theme, _onLaunch

local outputBuf = {}        -- { { text, kind }, ... } segments per line
local field     = { text = "", cursor = 0 }
local blinkT    = 0
local history   = {}        -- newest first
local histIdx   = 0
local draft     = ""        -- line being written before browsing the history
local scroll    = 0         -- lines up from the bottom
local cwd       = nil

---------------------------------------------------------------------------
-- Output

local function pushLine(segs)
    table.insert(outputBuf, segs)
    if #outputBuf > MAX_OUTPUT then table.remove(outputBuf, 1) end
    scroll = 0
end

-- text may have several lines, or be a list of { text, kind } segments for
-- one line. kind is a theme colour name (output, text, prompt, success,
-- error, dim); it is resolved when drawing, so old lines follow the theme.
function CLI:Out(text, kind)
    if type(text) == "table" then pushLine(text); return end
    kind = kind or "output"
    text = Utils:FixEncoding(text):gsub("\t", "  "):gsub("\r", "")
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        repeat
            pushLine({ { line:sub(1, BD.CLI_CHARS), kind } })
            line = line:sub(BD.CLI_CHARS + 1)
        until line == ""
    end
end

function CLI:Clear()
    outputBuf = {}
    scroll = 0
end

---------------------------------------------------------------------------
-- State

function CLI:Init(video, font, themeData, onLaunch)
    _video, _font, _theme, _onLaunch = video, font, themeData, onLaunch
    cwd = VFS:GetRoot()
    outputBuf, history = {}, {}
    field = { text = "", cursor = 0 }
    histIdx, scroll, draft = 0, 0, ""

    self:Out("IARG-OS v" .. BD.VERSION .. " -- Intelligent Autonomous RetroGadget OS", "success")
    self:Out("Type 'help' to see the commands. Tab completes, Up repeats.", "dim")
    self:Out("")
end

function CLI:SetTheme(t) _theme = t end
function CLI:GetHistory() return history end

-- Current folder. Goes back to the root if it has been deleted.
function CLI:GetCWD()
    if not VFS:Exists(cwd) then cwd = VFS:GetRoot() end
    return cwd
end

function CLI:SetCWD(node) cwd = node end

-- Opens an app of the registry in IARG-OS.lua. Returns false if unknown.
function CLI:Launch(app, data) return _onLaunch(app, data) end

---------------------------------------------------------------------------
-- Input

local function promptText()
    local path = VFS:DisplayPath(CLI:GetCWD())
    if #path > 30 then path = ".." .. path:sub(-28) end
    return path .. " " .. BD.PROMPT_PREFIX
end

local function setInput(text)
    field.text, field.cursor = text, #text
end

local function visibleLines()
    return math.floor((BD.SH - BD.CHAR_H - 6 - BD.CONTENT_Y) / BD.CHAR_H)
end

local function scrollBy(n)
    scroll = math.max(0, math.min(scroll + n, #outputBuf - visibleLines()))
end

local function browseHistory(step)
    if histIdx == 0 then draft = field.text end
    histIdx = math.max(0, math.min(histIdx + step, #history))
    setInput(history[histIdx] or draft)
end

local function submit()
    local line = field.text
    local prompt = promptText()
    CLI:Out({ { prompt, "prompt" }, { line:sub(1, BD.CLI_CHARS - #prompt), "text" } })
    setInput("")
    histIdx = 0
    if not line:find("%S") then return end
    if history[1] ~= line then
        table.insert(history, 1, line)
        if #history > MAX_HISTORY then table.remove(history) end
    end
    Shell:Run(line)
end

local function complete()
    local after = field.text:sub(field.cursor + 1)
    local before, options = Shell:Complete(field.text:sub(1, field.cursor))
    if #before + #after <= BD.CLI_MAX_INPUT then
        field.text, field.cursor = before .. after, #before
    end
    if #options > 0 then
        CLI:Out(Utils:Columns(options, BD.CLI_CHARS), "dim")
    end
end

function CLI:HandleKey(name, shift, ctrl)
    blinkT = 0
    if ctrl and name == "C" then
        if Shell:Cancel() then self:Out("^C cancelled", "error") else setInput("") end
        SoundSystem:StopAll()
    elseif ctrl and name == "L" then self:Clear()
    elseif name == "PageUp" then scrollBy(visibleLines() - 1)
    elseif name == "PageDown" then scrollBy(1 - visibleLines())
    elseif ctrl and name == "UpArrow" then scrollBy(1)
    elseif ctrl and name == "DownArrow" then scrollBy(-1)
    elseif name == "UpArrow" then browseHistory(1)
    elseif name == "DownArrow" then browseHistory(-1)
    elseif name == "Escape" then setInput("")
    elseif name == "Return" or name == "KeypadEnter" then
        -- While a command is running the line waits; Ctrl+C stops it
        if not Shell:IsBusy() then submit() end
    elseif name == "Tab" then complete()
    elseif Utils:EditField(field, name, shift, ctrl, BD.CLI_MAX_INPUT) then
        scroll = 0
    end
end

---------------------------------------------------------------------------
-- Drawing

function CLI:Update()
    blinkT = (blinkT + 1) % (BD.CURSOR_BLINK * 2)
end

function CLI:Draw()
    if not _video or not _theme then return end
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)

    -- Output
    local vis = visibleLines()
    local first = math.max(1, #outputBuf - vis + 1 - scroll)
    for row = 0, vis - 1 do
        local x = BD.CLI_X
        for _, seg in ipairs(outputBuf[first + row] or {}) do
            Utils:DrawText(_video, _font, x, BD.CONTENT_Y + 1 + row * BD.CHAR_H, seg[1], _theme[seg[2]] or _theme.output)
            x = x + #seg[1] * BD.CHAR_W
        end
    end

    -- Separator, with the position when scrolled up
    local promptY = BD.SH - BD.CHAR_H - 2
    _video:DrawLine(vec2(0, promptY - 3), vec2(BD.SW - 1, promptY - 3), _theme.dim)
    if scroll > 0 then
        local info = " " .. scroll .. " more below "
        local x = BD.SW - #info * BD.CHAR_W - 4
        _video:FillRect(vec2(x, promptY - 6), vec2(BD.SW - 5, promptY), _theme.bg)
        Utils:DrawText(_video, _font, x, promptY - 6, info, _theme.prompt)
    end

    -- Input line
    local prefix = promptText()
    if Shell:IsBusy() then
        prefix = ("|/-\\"):sub(math.floor(blinkT / 8) % 4 + 1):sub(1, 1) .. " working, Ctrl+C stops " .. BD.PROMPT_PREFIX
    end
    Utils:DrawText(_video, _font, BD.CLI_X, promptY, prefix, _theme.prompt)
    local x = BD.CLI_X + #prefix * BD.CHAR_W
    local text, col = Utils:FieldView(field, BD.CLI_CHARS - #prefix)
    Utils:DrawText(_video, _font, x, promptY, text, _theme.text)
    if blinkT < BD.CURSOR_BLINK then
        local cx = x + col * BD.CHAR_W
        _video:DrawLine(vec2(cx, promptY), vec2(cx, promptY + BD.CHAR_H - 1), _theme.cursor)
    end
end

---------------------------------------------------------------------------

return CLI
