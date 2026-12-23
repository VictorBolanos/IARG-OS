---------------------------------------------------------------------------
-- Screensaver.lua -- Screensavers (saver [matrix|stars|pipes])
-- Any key or mouse button closes it. IARG-OS.lua also opens it after
-- OSConfig.saver minutes without using the console.
---------------------------------------------------------------------------

-- BD, Utils are globals loaded by IARG-OS.lua

Screensaver = { KeyRepeat = {} }

local _video, _font, _theme, _onClose
local _style = nil          -- table with start and draw

---------------------------------------------------------------------------
-- Falling characters

local ROWS = math.floor(BD.SH / BD.CHAR_H)
local TAIL = 9

local _drops

local function randomChar() return string.char(math.random(33, 126)) end

local function newDrop()
    local d = { y = -math.random(0, ROWS), speed = 0.15 + math.random() * 0.35, chars = {} }
    for i = 1, TAIL do d.chars[i] = randomChar() end
    return d
end

local matrix = {
    start = function()
        _drops = {}
        for i = 1, 42 do _drops[i] = newDrop() end
    end,
    draw = function()
        for i, d in ipairs(_drops) do
            local old = math.floor(d.y)
            d.y = d.y + d.speed
            if math.floor(d.y) ~= old then
                table.insert(d.chars, 1, randomChar())
                table.remove(d.chars)
            end
            if d.y - TAIL > ROWS then _drops[i] = newDrop() end
            for k, ch in ipairs(d.chars) do
                local row = math.floor(d.y) - k + 1
                if row >= 0 and row < ROWS then
                    local col = k == 1 and _theme.text or k < 5 and _theme.success or _theme.dim
                    Utils:DrawText(_video, _font, (i - 1) * 8 + 2, row * BD.CHAR_H, ch, col)
                end
            end
        end
    end,
}

---------------------------------------------------------------------------
-- Star field

local _stars

local function newStar(z)
    return { x = math.random() * 2 - 1, y = math.random() * 2 - 1, z = z or 1 }
end

local stars = {
    start = function()
        _stars = {}
        for i = 1, 90 do _stars[i] = newStar(math.random()) end
    end,
    draw = function()
        for i, s in ipairs(_stars) do
            s.z = s.z - 0.006
            local z = math.max(s.z, 0.01)
            local x = math.floor(BD.SW / 2 + s.x / z * 60)
            local y = math.floor(BD.SH / 2 + s.y / z * 40)
            if s.z <= 0.01 or x < 0 or y < 0 or x >= BD.SW - 1 or y >= BD.SH - 1 then
                _stars[i] = newStar()
            else
                local col = z < 0.35 and _theme.text or z < 0.7 and _theme.prompt or _theme.dim
                local size = z < 0.35 and 1 or 0
                _video:FillRect(vec2(x, y), vec2(x + size, y + size), col)
            end
        end
    end,
}

---------------------------------------------------------------------------
-- Pipes that grow

local CELL = 8
local DIRS = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }
local KINDS = { "prompt", "success", "error", "text", "output" }

local _segments, _head, _wait

local function newPipe()
    _head = { x = math.random(1, 40), y = math.random(1, 18), dir = math.random(4), kind = KINDS[math.random(#KINDS)] }
end

local pipes = {
    start = function()
        _segments, _wait = {}, 0
        newPipe()
    end,
    draw = function()
        _wait = _wait + 1
        if _wait >= 3 then
            _wait = 0
            if math.random() < 0.25 then _head.dir = (_head.dir + (math.random() < 0.5 and 0 or 2)) % 4 + 1 end
            local d = DIRS[_head.dir]
            local x, y = _head.x + d[1], _head.y + d[2]
            if x < 0 or y < 0 or x > 41 or y > 19 or math.random() < 0.02 then
                newPipe()
            else
                table.insert(_segments, { _head.x, _head.y, x, y, _head.kind })
                _head.x, _head.y = x, y
            end
            if #_segments > 350 then _segments = {} end
        end
        for _, s in ipairs(_segments) do
            local x1, x2 = math.min(s[1], s[3]) * CELL + 2, math.max(s[1], s[3]) * CELL + 5
            local y1, y2 = math.min(s[2], s[4]) * CELL + 2, math.max(s[2], s[4]) * CELL + 5
            _video:FillRect(vec2(x1, y1), vec2(x2, y2), _theme[s[5]])
        end
    end,
}

---------------------------------------------------------------------------
-- App

local STYLES = { matrix = matrix, stars = stars, pipes = pipes }
local NAMES  = { "matrix", "stars", "pipes" }

function Screensaver:Init(video, font, theme, onClose, name)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    _style = STYLES[name or ""] or STYLES[NAMES[math.random(#NAMES)]]
    _style.start()
end

function Screensaver:HandleKey() _onClose() end

function Screensaver:HandleMouse(button, x, y, down)
    if down then _onClose() end
end

function Screensaver:Update() end

-- Uses the whole screen: the topbar is not drawn over this app
function Screensaver:Draw()
    _video:FillRect(vec2(0, 0), vec2(BD.SW - 1, BD.SH - 1), color.black)
    _style.draw()
end

---------------------------------------------------------------------------

return Screensaver
