---------------------------------------------------------------------------
-- Calculator.lua -- Scientific calculator (run calc)
--   Type an expression and press Enter, or click the buttons.
--   Up/Down previous expressions   Ctrl+L clear the tape   Esc exit
-- The evaluator is Expr.lua, shared with the "calc" command.
---------------------------------------------------------------------------

-- BD, Utils, Expr are globals loaded by IARG-OS.lua

Calculator = { KeyRepeat = "all" }

-- Label, and the text it types if it is not the label itself
local BUTTONS = {
    { "7", "8", "9", "/", "sqrt" },
    { "4", "5", "6", "*", "^" },
    { "1", "2", "3", "-", "(" },
    { "0", ".", "%", "+", ")" },
    { "sin", "cos", "tan", "pi", "ans" },
    { "log", "ln", "DEL", "C", "=" },
}
local TYPES = { sqrt = "sqrt(", sin = "sin(", cos = "cos(", tan = "tan(", log = "log(", ln = "ln(" }

local BW, BH, GAP = 30, 18, 3
local GRID_X = BD.SW - 5 * (BW + GAP) - 2
local GRID_Y = BD.CONTENT_Y + 20
local TAPE_W = GRID_X - 8
local COLS   = math.floor((TAPE_W - 6) / BD.CHAR_W)
local MAX_TAPE = 40

local _video, _font, _theme, _onClose
local _field   = { text = "", cursor = 0 }
local _tape    = {}         -- { expression, result, ok }
local _browse  = 0
local _blink   = 0
local _pressed = nil        -- label being shown as pressed
local _pressT  = 0

local function calculate()
    if not _field.text:find("%S") then return end
    local v, err = Expr:Eval(_field.text)
    table.insert(_tape, { _field.text, v and Expr:Format(v) or err, v ~= nil })
    if #_tape > MAX_TAPE then table.remove(_tape, 1) end
    _browse = 0
    if v then _field = { text = "", cursor = 0 } else SoundSystem:Sfx("error") end
end

-- Continues with the last result when an operator comes first: "+5"
local function prepare(first)
    if _field.text == "" and first:find("^[%+%-%*/%^%%]") and #_tape > 0 then
        _field = { text = "ans", cursor = 3 }
    end
end

local function insert(text)
    prepare(text)
    local c = _field.cursor
    _field.text = _field.text:sub(1, c) .. text .. _field.text:sub(c + 1)
    _field.cursor = c + #text
end

local function press(label)
    _pressed, _pressT = label, 8
    if label == "=" then calculate()
    elseif label == "C" then _field = { text = "", cursor = 0 }
    elseif label == "DEL" then Utils:EditField(_field, "Backspace", false, false, 120)
    else insert(TYPES[label] or label) end
end

function Calculator:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    _field = { text = "", cursor = 0 }
    _browse, _blink, _pressed = 0, 0, nil
end

function Calculator:HandleKey(name, shift, ctrl)
    _blink = 0
    if name == "Escape" then _onClose()
    elseif name == "Return" or name == "KeypadEnter" then press("=")
    elseif ctrl and name == "L" then _tape = {}
    elseif name == "UpArrow" or name == "DownArrow" then
        _browse = math.max(0, math.min(#_tape, _browse + (name == "UpArrow" and 1 or -1)))
        local old = _tape[#_tape + 1 - _browse]
        local text = _browse > 0 and old[1] or ""
        _field = { text = text, cursor = #text }
    else
        local ch = not ctrl and Utils:InputToChar(name, shift)
        if ch then prepare(ch) end
        Utils:EditField(_field, name, shift, ctrl, 120)
    end
end

function Calculator:HandleMouse(button, x, y, down)
    if not down then return end
    local c = math.floor((x - GRID_X) / (BW + GAP))
    local r = math.floor((y - GRID_Y) / (BH + GAP))
    local row = BUTTONS[r + 1]
    if row and row[c + 1] and (x - GRID_X) % (BW + GAP) < BW and (y - GRID_Y) % (BH + GAP) < BH then
        press(row[c + 1])
    end
end

function Calculator:Update()
    _blink = (_blink + 1) % (BD.CURSOR_BLINK * 2)
    if _pressT > 0 then
        _pressT = _pressT - 1
        if _pressT == 0 then _pressed = nil end
    end
end

function Calculator:Draw()
    local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)

    -- Expression
    local ey = BD.CONTENT_Y + 4
    _video:DrawRect(vec2(2, ey - 2), vec2(BD.SW - 3, ey + BD.CHAR_H + 2), _theme.prompt)
    local shown, col = Utils:FieldView(_field, BD.CLI_CHARS - 4)
    text(6, ey, shown, _theme.text)
    if _blink < BD.CURSOR_BLINK then
        local cx = 6 + col * BD.CHAR_W
        _video:DrawLine(vec2(cx, ey), vec2(cx, ey + BD.CHAR_H - 1), _theme.cursor)
    end

    -- Tape, newest at the bottom
    local rows = math.floor((BD.SH - GRID_Y - 12) / (BD.CHAR_H * 2 + 2))
    local y = GRID_Y
    if #_tape == 0 then
        text(4, y, "Examples: 2*(3+4)^2   50%*80", _theme.dim)
        text(4, y + 9, "sqrt(2)  sin(30)  0xFF  ans/2", _theme.dim)
        text(4, y + 18, "Angles are in degrees.", _theme.dim)
    end
    for i = math.max(1, #_tape - rows + 1), #_tape do
        local t = _tape[i]
        text(4, y, t[1]:sub(1, COLS), _theme.dim)
        local result = (t[3] and "= " or "") .. t[2]
        result = result:sub(1, COLS)
        text(4 + TAPE_W - 6 - #result * BD.CHAR_W, y + BD.CHAR_H, result, t[3] and _theme.success or _theme.error)
        y = y + BD.CHAR_H * 2 + 2
    end
    text(4, BD.SH - 9, "Enter =   Up/Down recall   Esc exit", _theme.dim)

    -- Buttons
    for r, row in ipairs(BUTTONS) do
        for c, label in ipairs(row) do
            local x, by = GRID_X + (c - 1) * (BW + GAP), GRID_Y + (r - 1) * (BH + GAP)
            local corner = vec2(x + BW - 1, by + BH - 1)
            local digit = label:find("^[%d%.]$")
            local color1 = label == "=" and _theme.success or digit and _theme.text or _theme.prompt
            if _pressed == label then
                _video:FillRect(vec2(x, by), corner, color1)
                color1 = _theme.bg
            else
                _video:FillRect(vec2(x, by), corner, _theme.topbar)
                _video:DrawRect(vec2(x, by), corner, _theme.dim)
            end
            Utils:DrawCentered(_video, _font, x, BW, by + 6, label, color1, _pressed == label)
        end
    end
end

---------------------------------------------------------------------------

return Calculator
