---------------------------------------------------------------------------
-- Mines.lua -- Minesweeper (game mines)
--   Mouse: left opens, right puts a flag
--   Keys: arrows move, Space or Enter open, F flag, 1-3 level, Esc exit
-- Opening a number that already has its flags opens the cells around it.
---------------------------------------------------------------------------

-- BD, Utils, SaveSystem, SoundSystem are globals loaded by IARG-OS.lua

Mines = {}

local CELL = 9
local BY   = BD.CONTENT_Y + 3
local LEVELS = {
    { name = "Easy",   cols = 10, rows = 10, mines = 12, factor = 1 },
    { name = "Medium", cols = 18, rows = 14, mines = 38, factor = 3 },
    { name = "Hard",   cols = 26, rows = 15, mines = 78, factor = 6 },
}
local SX = 246      -- side panel

local _video, _font, _theme, _onClose
local _level = 1
local _bx = 0               -- left edge of the board
local _cells = {}           -- [y][x] = { mine, open, flag, near }
local _cx, _cy = 1, 1       -- keyboard cursor
local _state = "ready"      -- "ready", "play", "won" or "lost"
local _time, _left, _flags, _score = 0, 0, 0, 0

local function level() return LEVELS[_level] end

local function around(x, y, fn)
    for dy = -1, 1 do
        for dx = -1, 1 do
            local row = _cells[y + dy]
            if row and row[x + dx] and (dx ~= 0 or dy ~= 0) then fn(row[x + dx], x + dx, y + dy) end
        end
    end
end

local function newGame()
    local l = level()
    _cells = {}
    for y = 1, l.rows do
        _cells[y] = {}
        for x = 1, l.cols do _cells[y][x] = { near = 0 } end
    end
    _bx = math.floor((SX - l.cols * CELL) / 2)
    _cx, _cy = math.ceil(l.cols / 2), math.ceil(l.rows / 2)
    _state, _time, _flags, _score = "ready", 0, 0, 0
    _left = l.cols * l.rows - l.mines
end

-- The mines are placed after the first click, away from it
local function placeMines(sx, sy)
    local l, placed = level(), 0
    while placed < l.mines do
        local x, y = math.random(l.cols), math.random(l.rows)
        local c = _cells[y][x]
        if not c.mine and (math.abs(x - sx) > 1 or math.abs(y - sy) > 1) then
            c.mine = true
            placed = placed + 1
            around(x, y, function(n) n.near = n.near + 1 end)
        end
    end
end

local function open(x, y)
    local stack = { { x, y } }
    while #stack > 0 do
        local p = table.remove(stack)
        local c = _cells[p[2]][p[1]]
        if not c.open and not c.flag then
            c.open = true
            if c.mine then
                _state = "lost"
                SoundSystem:Sfx("gameover")
                return
            end
            _left = _left - 1
            if c.near == 0 then
                around(p[1], p[2], function(_, nx, ny) table.insert(stack, { nx, ny }) end)
            end
        end
    end
end

local function dig(x, y)
    if _state == "ready" then
        placeMines(x, y)
        _state = "play"
    end
    local c = _cells[y][x]
    if c.flag then return end
    if c.open then
        local flags = 0
        around(x, y, function(n) if n.flag then flags = flags + 1 end end)
        if c.near == 0 or flags ~= c.near then return end
        around(x, y, function(_, nx, ny) if _state == "play" then open(nx, ny) end end)
    else
        open(x, y)
    end
    if _state == "play" and _left == 0 then
        _state = "won"
        _score = math.max(10, 300 - math.floor(_time)) * level().factor
        SaveSystem:AddScore("mines", _score, { level = _level })
        SoundSystem:Sfx("win")
    elseif _state == "play" then
        SoundSystem:Sfx("click")
    end
end

local function flag(x, y)
    local c = _cells[y][x]
    if c.open then return end
    c.flag = not c.flag
    _flags = _flags + (c.flag and 1 or -1)
    SoundSystem:Sfx("rotate")
end

function Mines:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    newGame()
end

local MOVES = { LeftArrow = { -1, 0 }, RightArrow = { 1, 0 }, UpArrow = { 0, -1 }, DownArrow = { 0, 1 } }

function Mines:HandleKey(name)
    if name == "Escape" then _onClose(); return end
    local pick = tonumber(name:match("^Alpha([1-3])$") or name:match("^Keypad([1-3])$"))
    if pick then
        _level = pick
        newGame()
        return
    end
    local enter = name == "Return" or name == "KeypadEnter"
    if _state == "won" or _state == "lost" then
        if enter then newGame() end
        return
    end
    local m = MOVES[name]
    if m then
        _cx = math.max(1, math.min(level().cols, _cx + m[1]))
        _cy = math.max(1, math.min(level().rows, _cy + m[2]))
    elseif enter or name == "Space" then dig(_cx, _cy)
    elseif name == "F" then flag(_cx, _cy) end
end

function Mines:HandleMouse(button, x, y, down)
    if not down then return end
    if _state == "won" or _state == "lost" then newGame(); return end
    local cx, cy = math.floor((x - _bx) / CELL) + 1, math.floor((y - BY) / CELL) + 1
    if not _cells[cy] or not _cells[cy][cx] then return end
    _cx, _cy = cx, cy
    if tostring(button):find("Right") then flag(cx, cy) else dig(cx, cy) end
end

function Mines:Update()
    if _state == "play" then _time = _time + gdt.CPU0.DeltaTime end
end

local NEAR_KIND = { "prompt", "success", "error", "text", "output", "output", "output", "output" }

function Mines:Draw()
    local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)
    local ended = _state == "won" or _state == "lost"
    for y, row in ipairs(_cells) do
        for x, c in ipairs(row) do
            local px, py = _bx + (x - 1) * CELL, BY + (y - 1) * CELL
            local corner = vec2(px + CELL - 2, py + CELL - 2)
            if c.open or (ended and c.mine) then
                _video:FillRect(vec2(px, py), corner, c.open and c.mine and _theme.error or _theme.topbar)
                if c.mine then text(px + 2, py + 1, "*", _theme.text)
                elseif c.near > 0 then text(px + 2, py + 1, tostring(c.near), _theme[NEAR_KIND[c.near]]) end
            else
                _video:FillRect(vec2(px, py), corner, _theme.dim)
                if c.flag then Utils:DrawText(_video, _font, px + 2, py + 1, "P", _theme.bg, true) end
            end
            if x == _cx and y == _cy and not ended then
                _video:DrawRect(vec2(px - 1, py - 1), vec2(px + CELL - 1, py + CELL - 1), _theme.cursor)
            end
        end
    end

    text(SX, BY, "MINES", _theme.dim)
    text(SX, BY + 8, tostring(level().mines - _flags), _theme.text)
    text(SX, BY + 20, "TIME", _theme.dim)
    text(SX, BY + 28, tostring(math.floor(_time)), _theme.text)
    for i, l in ipairs(LEVELS) do
        text(SX, BY + 36 + i * 8, i .. " " .. l.name, i == _level and _theme.prompt or _theme.dim)
    end
    local best = SaveSystem:GetScores("mines")[1]
    text(SX, BY + 74, "BEST " .. (best and best.score or "-"), _theme.output)
    text(SX, BY + 92, "Click or Space open", _theme.dim)
    text(SX, BY + 100, "Right or F flag", _theme.dim)
    text(SX, BY + 108, "Esc exit", _theme.dim)
    if ended then
        local won = _state == "won"
        text(SX, BY + 124, won and "YOU WIN! " .. _score or "BOOM!", won and _theme.success or _theme.error)
        text(SX, BY + 132, "Enter to play again", _theme.text)
    end
end

---------------------------------------------------------------------------

return Mines
