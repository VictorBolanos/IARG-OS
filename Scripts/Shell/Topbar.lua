---------------------------------------------------------------------------
-- Topbar.lua -- Top bar with logo, title, status icons and real-time clock
--
-- SPRITES:
--   sprOsLogoSmall.png   24x10 px, full image drawn with DrawCustomSprite
--   sprSystem.png        9x9 px icons; the clock is at column 0, row 0
---------------------------------------------------------------------------

-- BD, Utils, Net, SoundSystem, SaveSystem are globals loaded by IARG-OS.lua

Topbar = {}

local _video   = nil
local _font    = nil
local _sprLogo = nil
local _sprSys  = nil
local _reality = nil
local _theme   = nil
local _tick    = 0

local LOGO_W, LOGO_H = 24, 10
local ICO = 9
local TEXT_Y = 3

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

function Topbar:Init(video, font, sprLogo, sprSys, realityChip)
    _video   = video
    _font    = font
    _sprLogo = sprLogo
    _sprSys  = sprSys
    _reality = realityChip
end

function Topbar:SetTheme(t)
    _theme = t
    Utils:SetPlainAlways(t.light)
end

local function clockText()
    if not _reality then return "--:--" end
    local dt = _reality:GetDateTime()
    return string.format("%d %s %02d:%02d", dt.day, MONTHS[dt.month] or "?", dt.hour, dt.min)
end

-- title is the current folder or the name of the open app
function Topbar:Draw(title)
    if not _video or not _theme then return end
    _tick = (_tick + 1) % 60

    _video:FillRect(vec2(0, 0), vec2(BD.SW - 1, BD.TOPBAR_H - 1), _theme.topbar)
    _video:DrawLine(vec2(0, BD.TOPBAR_H - 1), vec2(BD.SW - 1, BD.TOPBAR_H - 1), _theme.dim)

    if _sprLogo then
        -- The logo has white letters: give it a dark plate on a light bar
        if _theme.light then _video:FillRect(vec2(0, 0), vec2(LOGO_W + 3, BD.TOPBAR_H - 2), _theme.text) end
        _video:DrawCustomSprite(vec2(2, 0), _sprLogo, vec2(0, 0), vec2(LOGO_W, LOGO_H), color.white, color.clear)
    else
        Utils:DrawText(_video, _font, 2, TEXT_Y, "IARG-OS", _theme.tbtext)
    end

    if #title > 40 then title = ".." .. title:sub(-38) end
    Utils:DrawCentered(_video, _font, 0, BD.SW, TEXT_Y, title, _theme.tbtext)

    -- Right side: clock, then status texts to its left
    local time = clockText()
    local x = BD.SW - #time * BD.CHAR_W - 3
    Utils:DrawText(_video, _font, x, TEXT_Y, time, _theme.tbclock)
    if _sprSys then
        x = x - ICO - 2
        _video:DrawCustomSprite(vec2(x, 1), _sprSys, vec2(0, 0), vec2(ICO, ICO), _theme.tbclock, color.clear)
    end
    local function status(text, col)
        x = x - (#text + 1) * BD.CHAR_W
        Utils:DrawText(_video, _font, x, TEXT_Y, text, col)
    end
    if SaveSystem:LastError() then status("DISK!", _theme.error) end
    if SoundSystem:GetVolume() == 0 then status("MUTE", _theme.dim) end
    if Net:IsBusy() then status(_tick < 30 and "NET" or "   ", _theme.success) end
end

---------------------------------------------------------------------------

return Topbar
