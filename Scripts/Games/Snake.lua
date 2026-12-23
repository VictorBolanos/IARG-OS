---------------------------------------------------------------------------
-- Snake.lua -- Snake (game snake)
--   Arrows or WASD turn   P pause   Enter new game when it ends   Esc exit
---------------------------------------------------------------------------

-- BD, Utils, SaveSystem, SoundSystem are globals loaded by IARG-OS.lua

Snake = { KeyRepeat = {} }

local CELL = 7
local COLS, ROWS = 36, 19
local BX, BY = 3, BD.CONTENT_Y + 6
local SX = BX + COLS * CELL + 10
local START_DELAY, MIN_DELAY = 9, 3     -- ticks per step
local BONUS_TICKS = 300

local TURNS = {
    UpArrow = { 0, -1 }, DownArrow = { 0, 1 }, LeftArrow = { -1, 0 }, RightArrow = { 1, 0 },
    W = { 0, -1 }, S = { 0, 1 }, A = { -1, 0 }, D = { 1, 0 },
}

local _video, _font, _theme, _onClose
local _body, _dir, _queue       -- head first; pending turns
local _food, _bonus             -- { x, y }, the bonus also has ticks
local _score, _eaten, _timer
local _state                    -- "ready", "play", "pause" or "over"
local _rank                     -- place in the score table when it ends

local function occupied(x, y)
    for _, s in ipairs(_body) do
        if s[1] == x and s[2] == y then return true end
    end
    return (_food and _food[1] == x and _food[2] == y) or (_bonus and _bonus[1] == x and _bonus[2] == y) or false
end

local function freeCell()
    for _ = 1, 500 do
        local x, y = math.random(0, COLS - 1), math.random(0, ROWS - 1)
        if not occupied(x, y) then return { x, y } end
    end
    return nil
end

local function newGame()
    _body = {}
    for i = 0, 3 do _body[i + 1] = { 12 - i, 9 } end
    _dir, _queue = { 1, 0 }, {}
    _food, _bonus = nil, nil
    _food = freeCell()
    _score, _eaten, _timer, _rank = 0, 0, 0, nil
    _state = "ready"
end

local function finish()
    if _state == "over" then return end
    _state = "over"
    _rank = SaveSystem:AddScore("snake", _score, { length = #_body })
    SoundSystem:Sfx("gameover")
end

local function step()
    if #_queue > 0 then _dir = table.remove(_queue, 1) end
    local x, y = _body[1][1] + _dir[1], _body[1][2] + _dir[2]
    if x < 0 or y < 0 or x >= COLS or y >= ROWS then finish(); return end

    local ate = _food and x == _food[1] and y == _food[2]
    if not ate then table.remove(_body) end     -- the tail leaves its cell first
    for _, s in ipairs(_body) do
        if s[1] == x and s[2] == y then
            finish()
            return
        end
    end
    table.insert(_body, 1, { x, y })
    if ate then
        _eaten = _eaten + 1
        _score = _score + 10
        _food = nil
        _food = freeCell()
        if _eaten % 5 == 0 then
            _bonus = freeCell()
            if _bonus then _bonus.ticks = BONUS_TICKS end
        end
        SoundSystem:Sfx("eat")
    elseif _bonus and x == _bonus[1] and y == _bonus[2] then
        _score = _score + 10 + math.floor(_bonus.ticks / 6)
        _bonus = nil
        SoundSystem:Sfx("level")
    end
end

function Snake:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    newGame()
end

-- Leaving in the middle of a game also counts
function Snake:OnClose()
    if _state == "play" or _state == "pause" then SaveSystem:AddScore("snake", _score, { length = #_body }) end
    _state = "over"
end

function Snake:HandleKey(name)
    if name == "Escape" then _onClose(); return end
    if _state == "over" then
        if name == "Return" or name == "KeypadEnter" then newGame() end
        return
    end
    if name == "P" then
        if _state == "play" then _state = "pause" elseif _state == "pause" then _state = "play" end
        return
    end
    local turn = TURNS[name]
    if not turn or _state == "pause" then return end
    local last = _queue[#_queue] or _dir
    if turn[1] ~= -last[1] and turn[2] ~= -last[2] and #_queue < 3 then table.insert(_queue, turn) end
    _state = "play"
end

function Snake:Update()
    if _state ~= "play" then return end
    if _bonus then
        _bonus.ticks = _bonus.ticks - 1
        if _bonus.ticks <= 0 then _bonus = nil end
    end
    _timer = _timer + 1
    if _timer >= math.max(MIN_DELAY, START_DELAY - math.floor(_eaten / 5)) then
        _timer = 0
        step()
    end
end

function Snake:Draw()
    local function text(y, txt, col) Utils:DrawText(_video, _font, SX, y, txt, col) end
    local function cell(x, y, col, inset)
        local px, py = BX + x * CELL, BY + y * CELL
        _video:FillRect(vec2(px + inset, py + inset), vec2(px + CELL - 1 - inset, py + CELL - 1 - inset), col)
    end
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)
    _video:DrawRect(vec2(BX - 1, BY - 1), vec2(BX + COLS * CELL, BY + ROWS * CELL), _theme.dim)

    if _food then cell(_food[1], _food[2], _theme.error, 1) end
    if _bonus and (_bonus.ticks > 90 or _bonus.ticks % 10 < 5) then cell(_bonus[1], _bonus[2], _theme.prompt, 0) end
    for i = #_body, 1, -1 do cell(_body[i][1], _body[i][2], i == 1 and _theme.text or _theme.success, i == 1 and 0 or 1) end

    text(BY, "SCORE", _theme.dim)
    text(BY + 8, tostring(_score), _theme.text)
    text(BY + 20, "LENGTH", _theme.dim)
    text(BY + 28, tostring(#_body), _theme.text)
    text(BY + 40, "BEST", _theme.dim)
    local scores = SaveSystem:GetScores("snake")
    if #scores == 0 then text(BY + 48, "-", _theme.output) end
    for i, s in ipairs(scores) do
        if i > 5 then break end
        text(BY + 40 + i * 8, i .. ". " .. s.score, _theme.output)
    end
    text(BY + 100, "Arrows turn", _theme.dim)
    text(BY + 108, "P pause", _theme.dim)
    text(BY + 116, "Esc exit", _theme.dim)

    if _state == "ready" then
        Utils:DrawDialog(_video, _font, _theme, "SNAKE", { "Press an arrow to start" })
    elseif _state == "pause" then
        Utils:DrawDialog(_video, _font, _theme, "PAUSED", { "P to continue" })
    elseif _state == "over" then
        Utils:DrawDialog(_video, _font, _theme, "GAME OVER",
            { "Score " .. _score, _rank and "Number " .. _rank .. " of your best" or "", "Enter to play again" }, _theme.error)
    end
end

---------------------------------------------------------------------------

return Snake
