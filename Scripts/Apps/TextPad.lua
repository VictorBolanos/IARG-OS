---------------------------------------------------------------------------
-- TextPad.lua -- Text editor
-- Launch with: edit [file]
--   Ctrl+S save (asks the name of a new file)   Ctrl+Shift+S save as
--   Ctrl+R rename     Ctrl+F find, F3 next      Ctrl+G go to line
--   Ctrl+Z undo       Ctrl+C / X / V copy, cut, paste lines
--   Esc exit
---------------------------------------------------------------------------

-- BD, Utils, VFS, SaveSystem are globals loaded by IARG-OS.lua

TextPad = { KeyRepeat = "all" }

local MAX_UNDO  = 40
local NUM_W     = 4         -- columns of the line numbers
local TEXT_X    = 2
local TEXT_Y    = BD.CONTENT_Y + 12
local MSG_TICKS = 150

local _video, _font, _theme, _onClose

local node       = nil      -- VFS node of the open file, nil if new
local folder     = nil      -- where a new file is saved
local lines      = { "" }
local curLine    = 1
local curCol     = 1
local scrollTop  = 1
local scrollLeft = 0
local length     = 0        -- characters of the whole text
local dirty      = false
local blinkT     = 0
local undo       = {}       -- { text, line, col }
local lastEdit   = nil      -- kind of the last edit: equal ones share an undo
local lineCopied = false    -- the previous key was Ctrl+C or Ctrl+X
local clipboard  = nil      -- list of lines, kept between files
local findText   = ""
local message    = nil      -- { text, kind, ticks }
local prompt     = nil      -- { label, field, accept } while asking something
local confirming = false    -- "unsaved changes" dialog

---------------------------------------------------------------------------
-- Text

local function visibleRows()
    return math.floor((BD.SH - BD.CHAR_H - 4 - TEXT_Y) / BD.CHAR_H)
end

local function visibleCols() return BD.CLI_CHARS - NUM_W end

local function serialize() return table.concat(lines, "\n") end

local function setText(text)
    lines = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do table.insert(lines, line) end
    length = #text
end

local function moveTo(line, col)
    curLine = math.max(1, math.min(line, #lines))
    curCol  = math.max(1, math.min(col, #lines[curLine] + 1))
    if curLine < scrollTop then scrollTop = curLine end
    if curLine >= scrollTop + visibleRows() then scrollTop = curLine - visibleRows() + 1 end
    if curCol <= scrollLeft then scrollLeft = curCol - 1 end
    if curCol > scrollLeft + visibleCols() then scrollLeft = curCol - visibleCols() end
end

local function say(text, kind)
    message = { text = text, kind = kind or "success", ticks = MSG_TICKS }
end

-- Call before each change. Returns false if extra characters do not fit.
local function beginEdit(kind, extra)
    if length + extra > BD.TP_MAX_CHARS then
        say("File full: " .. BD.TP_MAX_CHARS .. " characters", "error")
        return false
    end
    if kind ~= lastEdit then
        table.insert(undo, { serialize(), curLine, curCol })
        if #undo > MAX_UNDO then table.remove(undo, 1) end
    end
    lastEdit = kind
    length = length + extra
    dirty = true
    return true
end

---------------------------------------------------------------------------
-- Files

local function writeFlash(text)
    if SaveSystem:Save(OSConfig) then
        dirty = false
        say(text)
        return true
    end
    say("Not saved: " .. tostring(SaveSystem:LastError()), "error")
    return false
end

local function ask(label, text, accept)
    prompt = { label = label, field = { text = text, cursor = #text }, accept = accept }
end

local function saveAs()
    ask("Save as: ", "", function(name)
        if not name:find("%.") then name = name .. ".txt" end
        local parent, last = VFS:ResolveNew(name, folder)
        if not parent then return last end
        local new, err = VFS:CreateFile(parent, last, VFS:TypeFor(last), serialize())
        if not new then return err end
        node = new
        writeFlash("Saved: " .. VFS:DisplayPath(node))
    end)
end

local function save()
    if not VFS:Exists(node) then saveAs(); return end
    node.data = serialize()
    writeFlash("Saved: " .. node.name)
end

local function rename()
    if not node then saveAs(); return end
    ask("Rename: ", node.name, function(name)
        local ok, err = VFS:ValidName(name)
        if ok then ok, err = VFS:Move(node, node.parent, name) end
        if not ok then return err end
        local wasDirty = dirty
        writeFlash("Renamed: " .. name)
        dirty = wasDirty        -- the text itself has not been saved
    end)
end

---------------------------------------------------------------------------
-- Search

local function findNext()
    if findText == "" then return "nothing to find" end
    local what = findText:lower()
    for i = 0, #lines do
        local n = (curLine - 1 + i) % #lines + 1
        local at = lines[n]:lower():find(what, i == 0 and curCol + 1 or 1, true)
        if at then
            moveTo(n, at)
            return
        end
    end
    return "not found: " .. findText
end

local function find()
    ask("Find: ", findText, function(text)
        findText = text
        return findNext()
    end)
end

local function goToLine()
    ask("Go to line: ", "", function(text)
        if not tonumber(text) then return "not a number" end
        moveTo(math.floor(tonumber(text)), 1)
    end)
end

---------------------------------------------------------------------------
-- Editing

local function insertText(text)
    if not beginEdit(text == " " and "space" or "type", #text) then return end
    local l = lines[curLine]
    lines[curLine] = l:sub(1, curCol - 1) .. text .. l:sub(curCol)
    moveTo(curLine, curCol + #text)
end

local function newLine()
    local l = lines[curLine]
    local before = l:sub(1, curCol - 1)
    local indent = before:match("^ *")      -- keep the indentation
    if not beginEdit("line", 1 + #indent) then return end
    lines[curLine] = before
    table.insert(lines, curLine + 1, indent .. l:sub(curCol))
    moveTo(curLine + 1, #indent + 1)
end

-- Joins a line with the next one
local function joinNext(n)
    beginEdit("join", -1)
    lines[n] = lines[n] .. table.remove(lines, n + 1)
end

local function backspace()
    if curCol > 1 then
        beginEdit("delete", -1)
        local l = lines[curLine]
        lines[curLine] = l:sub(1, curCol - 2) .. l:sub(curCol)
        moveTo(curLine, curCol - 1)
    elseif curLine > 1 then
        local col = #lines[curLine - 1] + 1
        joinNext(curLine - 1)
        moveTo(curLine - 1, col)
    end
end

local function delete()
    local l = lines[curLine]
    if curCol <= #l then
        beginEdit("delete", -1)
        lines[curLine] = l:sub(1, curCol - 1) .. l:sub(curCol + 1)
    elseif curLine < #lines then
        joinNext(curLine)
    end
end

-- Copies the current line; repeating the key adds the following ones
local function copyLine(cut)
    if not lineCopied then clipboard = {} end
    table.insert(clipboard, lines[curLine])
    if cut then
        beginEdit("cut", -math.min(length, #lines[curLine] + 1))
        table.remove(lines, curLine)
        if #lines == 0 then lines = { "" } end
        moveTo(curLine, 1)
    else
        moveTo(curLine + 1, 1)
    end
    say(#clipboard .. (#clipboard == 1 and " line" or " lines") .. (cut and " cut" or " copied") .. ". Ctrl+V pastes.")
end

local function paste()
    if not clipboard then return end
    if not beginEdit("paste", #table.concat(clipboard, "\n") + 1) then return end
    lastEdit = nil
    for i, l in ipairs(clipboard) do table.insert(lines, curLine + i - 1, l) end
    moveTo(curLine + #clipboard, 1)
end

local function undoLast()
    local u = table.remove(undo)
    if not u then say("Nothing to undo", "dim"); return end
    setText(u[1])
    moveTo(u[2], u[3])
    lastEdit = nil
    dirty = true
end

---------------------------------------------------------------------------
-- Keys

local CTRL = {
    S = function(shift) if shift then saveAs() else save() end end,
    R = rename, Tab = rename, F = find, G = goToLine, Z = undoLast, V = paste,
    C = function() copyLine(false) end,
    X = function() copyLine(true) end,
    Home = function() moveTo(1, 1) end,
    End = function() moveTo(#lines, #lines[#lines] + 1) end,
    LeftArrow = function()
        local before = lines[curLine]:sub(1, curCol - 1)
        moveTo(curLine, #(before:match("^(.*%f[%w])%w") or "") + 1)
    end,
    RightArrow = function()
        local at = lines[curLine]:find("%f[%w]", curCol + 1)
        moveTo(curLine, at or #lines[curLine] + 1)
    end,
}

local PLAIN = {
    UpArrow   = function() moveTo(curLine - 1, curCol) end,
    DownArrow = function() moveTo(curLine + 1, curCol) end,
    PageUp    = function() moveTo(curLine - visibleRows(), curCol) end,
    PageDown  = function() moveTo(curLine + visibleRows(), curCol) end,
    Home      = function() moveTo(curLine, 1) end,
    End       = function() moveTo(curLine, #lines[curLine] + 1) end,
    LeftArrow = function()
        if curCol > 1 then moveTo(curLine, curCol - 1)
        elseif curLine > 1 then moveTo(curLine - 1, #lines[curLine - 1] + 1) end
    end,
    RightArrow = function()
        if curCol <= #lines[curLine] then moveTo(curLine, curCol + 1)
        elseif curLine < #lines then moveTo(curLine + 1, 1) end
    end,
    F3          = function()
        local err = findNext()
        if err then say(err, "error") end
    end,
    Return      = newLine,
    KeypadEnter = newLine,
    Backspace   = backspace,
    Delete      = delete,
    Tab         = function() insertText("    ") end,
}

local EDIT_KEYS = { Return = true, KeypadEnter = true, Backspace = true, Delete = true, Tab = true }

local function promptKey(name, shift, ctrl)
    if name == "Escape" then
        prompt = nil
    elseif name == "Return" or name == "KeypadEnter" then
        local text = prompt.field.text:match("^%s*(.-)%s*$")
        if text == "" then prompt = nil; return end
        local err = prompt.accept(text)
        if err then say(err, "error") else prompt = nil end
    else
        Utils:EditField(prompt.field, name, shift, ctrl, 60)
    end
end

local function dialogKey(name)
    if name == "Escape" then
        confirming = false
    elseif name == "N" then
        _onClose()
    elseif name == "S" or name == "Return" or name == "KeypadEnter" then
        confirming = false
        save()
        if not dirty then _onClose() end    -- a new file asks its name first
    end
end

function TextPad:HandleKey(name, shift, ctrl)
    blinkT, message = 0, nil
    if prompt then promptKey(name, shift, ctrl); return end
    if confirming then dialogKey(name); return end
    if name == "Escape" then
        if dirty then confirming = true else _onClose() end
        return
    end
    local action
    if ctrl then action = CTRL[name] else action = PLAIN[name] end
    if action then
        action(shift)
        -- Moving the cursor starts a new undo step
        if not ctrl and not EDIT_KEYS[name] then lastEdit = nil end
    elseif not ctrl then
        local ch = Utils:InputToChar(name, shift)
        if ch then insertText(ch) end
    end
    lineCopied = ctrl and (name == "C" or name == "X")
end

---------------------------------------------------------------------------
-- Life cycle

function TextPad:Init(video, font, theme, fileNode, currentDir, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    node, folder = fileNode, currentDir or VFS:GetRoot()
    dirty, confirming, prompt, message = false, false, nil, nil
    undo, lastEdit, lineCopied = {}, nil, false
    blinkT, scrollTop, scrollLeft = 0, 1, 0
    -- Files saved by old versions may contain UTF-8
    setText(Utils:FixEncoding(node and node.data or ""))
    moveTo(1, 1)
end

function TextPad:Update()
    blinkT = (blinkT + 1) % (BD.CURSOR_BLINK * 2)
    if message then
        message.ticks = message.ticks - 1
        if message.ticks <= 0 then message = nil end
    end
end

---------------------------------------------------------------------------
-- Draw

local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end

local function caret(x, y)
    if blinkT < BD.CURSOR_BLINK then
        _video:DrawLine(vec2(x, y), vec2(x, y + BD.CHAR_H - 1), _theme.cursor)
    end
end

function TextPad:Draw()
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)

    -- Header: question, message or file name
    local hy = BD.CONTENT_Y + 1
    if prompt then
        text(TEXT_X, hy, prompt.label, _theme.prompt)
        local x = TEXT_X + #prompt.label * BD.CHAR_W
        local shown, col = Utils:FieldView(prompt.field, BD.CLI_CHARS - #prompt.label)
        text(x, hy, shown, _theme.text)
        caret(x + col * BD.CHAR_W, hy)
    else
        local name = (node and node.name or "new file") .. (dirty and " *" or "")
        text(TEXT_X, hy, name, dirty and _theme.prompt or _theme.text)
        local help = "Ctrl: S save  R rename  F find  Z undo  Esc exit"
        text(BD.SW - #help * BD.CHAR_W - 2, hy, help, _theme.dim)
    end
    _video:DrawLine(vec2(0, BD.CONTENT_Y + 9), vec2(BD.SW - 1, BD.CONTENT_Y + 9), _theme.dim)

    -- Lines
    local textX = TEXT_X + NUM_W * BD.CHAR_W
    for i = 0, visibleRows() - 1 do
        local n = scrollTop + i
        local line = lines[n]
        if not line then break end
        local y = TEXT_Y + i * BD.CHAR_H
        text(TEXT_X, y, string.format("%3d", n), n == curLine and _theme.prompt or _theme.dim)
        text(textX, y, line:sub(scrollLeft + 1, scrollLeft + visibleCols()), _theme.text)
        if n == curLine and not prompt and not confirming then
            caret(textX + (curCol - 1 - scrollLeft) * BD.CHAR_W, y)
        end
    end

    -- Status bar
    local sy = BD.SH - BD.CHAR_H - 2
    _video:FillRect(vec2(0, sy - 1), vec2(BD.SW - 1, BD.SH - 1), _theme.topbar)
    if message then
        text(TEXT_X, sy, message.text:sub(1, 56), _theme[message.kind])
    else
        text(TEXT_X, sy, "Line " .. curLine .. "/" .. #lines .. "  Col " .. curCol, _theme.dim)
    end
    local count = length .. "/" .. BD.TP_MAX_CHARS
    text(BD.SW - #count * BD.CHAR_W - 2, sy, count, _theme.dim)

    if confirming then
        Utils:DrawDialog(_video, _font, _theme, "UNSAVED CHANGES",
            { "", "S  save and exit", "N  exit without saving", "Esc  keep editing" }, _theme.error)
    end
end

---------------------------------------------------------------------------

return TextPad
