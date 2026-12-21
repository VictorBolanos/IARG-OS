---------------------------------------------------------------------------
-- IARG-OS.lua -- Main script. Link to CPU0.
--
-- HARDWARE:
--   CPU0          -- this script
--   VideoChip0    -- screen 336x160
--   FlashMemory0  -- MEDIUM or LARGE
--   ROM           -- assets
--   RealityChip   -- real-time clock
--   KeyboardChip0 -- keyboard (CPU0 EventChannel1)
--   Wifi0         -- network for AIChat (CPU0 EventChannel2)
--   Mouse0        -- mouse (CPU0 EventChannel3, optional)
--   AudioChip0    -- audio (optional)
--
-- CODE ASSETS (.lua), paths from the gadget root:
--   Scripts/Data/   BD
--   Scripts/Core/   Utils, VFS, SaveSystem, SoundSystem
--   Scripts/Shell/  Topbar, CLI
--   Scripts/Apps/   TextPad, AIChat, Calculator, SysInfo, RetroMixer
--   Scripts/Games/  Tetris, Chess
--
-- SPRITESHEETS (.png):
--   Img/Fonts/fontPrincipal.png   -- text font, 5x8 cells, 4x7 glyphs
--   Img/Fonts/fontLight.png       -- same font without outline (unused)
--   Img/System/sprOsLogoSmall.png -- topbar logo 24x10 px
--   Img/System/sprSystem.png      -- 9x9 px icons (clock, folder, file)
--   Img/Games/sprChess.png        -- 16x16 chess pieces
---------------------------------------------------------------------------

-- Root-level requires
-- Load all modules as globals so they are visible to each other
BD          = require("/Scripts/Data/BD.lua")
Utils       = require("/Scripts/Core/Utils.lua")
VFS         = require("/Scripts/Core/VFS.lua")
SaveSystem  = require("/Scripts/Core/SaveSystem.lua")
SoundSystem = require("/Scripts/Core/SoundSystem.lua")
Topbar      = require("/Scripts/Shell/Topbar.lua")
CLI         = require("/Scripts/Shell/CLI.lua")
TextPad     = require("/Scripts/Apps/TextPad.lua")
AIChat      = require("/Scripts/Apps/AIChat.lua")
Calculator  = require("/Scripts/Apps/Calculator.lua")
Tetris      = require("/Scripts/Games/Tetris.lua")
Chess       = require("/Scripts/Games/Chess.lua")
SystemInfo  = require("/Scripts/Apps/SysInfo.lua")
RetroMixer  = require("/Scripts/Apps/RetroMixer.lua")

-- Hardware
local video    = gdt.VideoChip0
local flash    = gdt.FlashMemory0
local rom      = gdt.ROM
local reality  = gdt.RealityChip
local keyboard = gdt.KeyboardChip0
local wifi      = gdt.Wifi0
local mouse     = nil
pcall(function() mouse = gdt.Mouse0 end)
local audioChip = nil
pcall(function() audioChip = gdt.AudioChip0 end)

-- Sprites -- safe load with pcall
local font    = nil
local sprLogo = nil
local sprSys  = nil

pcall(function() font    = rom.User.SpriteSheets["Img/Fonts/fontPrincipal.png"]  end)
pcall(function() sprLogo = rom.User.SpriteSheets["Img/System/sprOsLogoSmall.png"] end)
pcall(function() sprSys  = rom.User.SpriteSheets["Img/System/sprSystem.png"]      end)

-- Fallback to system StandardFont if user font not found
-- StandardFont is 8x8 -- adjust CHAR_W/H accordingly
if not font then
    pcall(function() font = rom.System.SpriteSheets["StandardFont"] end)
    if font then
        BD.CHAR_W = 8
        BD.CHAR_H = 8
    end
end

-- Global OS state
OSConfig  = { username = "user", theme = 0 }
activeApp = nil   -- nil = CLI, otherwise a key of APPS (e.g. "textpad")

-- Lifecycle flags
local bootTick = 0
local bootDone = false
local bootMsg  = ""
local osReady  = false

---------------------------------------------------------------------------
-- Tprint for boot screen -- same logic as Utils:Tprint from reference project
-- Uses font and video directly without module dependencies

local function Tprint(x, y, txt, r, g, b, maxWidth)
    if not font then return end
    maxWidth = maxWidth or 80

    -- Word wrap
    local function wrap(text, maxC)
        local lines = {}
        local cur = ""
        for para in text:gmatch("[^\n]+") do
            local words = {}
            for w in para:gmatch("%S+") do table.insert(words, w) end
            for _, w in ipairs(words) do
                local test = #cur > 0 and (cur.." "..w) or w
                if #test > maxC then
                    if #cur > 0 then table.insert(lines, cur); cur = w
                    else table.insert(lines, w); cur = "" end
                else cur = test end
            end
            if #cur > 0 then table.insert(lines, cur); cur = "" end
        end
        return table.concat(lines, "\n")
    end

    txt = wrap(txt, maxWidth)
    local line, charPos = 0, 0
    for i = 1, #txt do
        local ch = txt:sub(i, i)
        if ch == "\n" then
            line = line + 1; charPos = 0
        else
            video:DrawSprite(
                vec2(x + BD.CHAR_W * charPos, y + BD.CHAR_H * line),
                font,
                ch:byte() % 32,
                math.floor(ch:byte() / 32),
                Color(r, g, b),
                color.clear)
            charPos = charPos + 1
        end
    end
end

---------------------------------------------------------------------------
-- Boot screen

local function drawBoot()
    bootTick = bootTick + 1
    local t  = bootTick
    video:Clear(color.black)

    -- Play boot sound on first tick
    if t == 1 then
        SoundSystem:Init(audioChip)
        SoundSystem:PlayBoot(rom)
    end

    if t <= BD.BOOT_BLACK_END then return end

    -- Use real screen dimensions for boot layout
    local sw = video.Width
    local sh = video.Height

    -- Centered logo
    local logo  = "IARG-OS"
    local logoX = math.floor((sw - #logo * BD.CHAR_W) / 2)
    local logoY = math.floor(sh / 2) - 20
    Tprint(logoX, logoY, logo, 80, 200, 255)

    local sub  = "Intelligent Autonomous RetroGadget OS"
    local subX = math.floor((sw - #sub * BD.CHAR_W) / 2)
    Tprint(subX, logoY + BD.CHAR_H + 4, sub, 130, 130, 155)

    -- Progress bar
    if t >= BD.BOOT_PROGRESS_START and t <= BD.BOOT_PROGRESS_END then
        local prog = (t - BD.BOOT_PROGRESS_START) /
                     math.max(1, BD.BOOT_PROGRESS_END - BD.BOOT_PROGRESS_START)
        local bx, by = 20, math.floor(sh / 2) + 8
        local pw, ph = sw - 40, 5

        video:FillRect(vec2(bx, by),     vec2(bx+pw-1, by+ph-1), Color(22,22,40))
        video:DrawRect(vec2(bx, by),     vec2(bx+pw-1, by+ph-1), Color(55,55,80))
        local fw = math.max(0, math.floor((pw-2)*prog))
        if fw > 0 then
            video:FillRect(vec2(bx+1,by+1), vec2(bx+fw, by+ph-2), Color(80,200,255))
        end

        if BD.BOOT_MESSAGES[t] then bootMsg = BD.BOOT_MESSAGES[t] end
        if bootMsg ~= "" then
            local mx = math.floor((BD.SW - #bootMsg * BD.CHAR_W) / 2)
            Tprint(mx, by + ph + 4, bootMsg, 130, 130, 155)
        end
    end

    -- Fade-out
    if t >= BD.BOOT_FADEOUT_START then
        local a = math.min(1.0,
            (t - BD.BOOT_FADEOUT_START) /
            math.max(1, BD.BOOT_FADEOUT_END - BD.BOOT_FADEOUT_START))
        video:FillRect(vec2(0,0), vec2(BD.SW-1,BD.SH-1),
            ColorRGBA(0,0,0, math.floor(255*a)))
    end

    if t >= BD.BOOT_DONE then bootDone = true end
end

---------------------------------------------------------------------------
-- App registry
-- One entry per app: the CLI launch name maps to the activeApp key, the
-- module (a global loaded above) and how to call its Init. Every app has
-- HandleKey/Update/Draw; HandleMouse and HandleWifiEvent are optional.

local function currentTheme()
    return BD.THEMES[OSConfig.theme] or BD.THEMES[0]
end

local APPS = {
    TextPad    = { key = "textpad",    title = "TextPad",
                   init = function(m, t, data, close) m:Init(video, font, t, data, CLI:GetCWD(), close) end },
    AIChat     = { key = "aichat",     title = "AIChat",
                   init = function(m, t, data, close) m:Init(video, font, t, wifi, close) end },
    Calculator = { key = "calculator", title = "Calculator" },
    Tetris     = { key = "tetris",     title = "Tetris" },
    Chess      = { key = "chess",      title = "Chess" },
    SysInfo    = { key = "sysinfo",    title = "SystemInfo" },
    RetroMixer = { key = "retromixer", title = "RetroMixer",
                   init = function(m, t, data, close) m:Init(video, font, t, close, data) end },
}

-- Modules are resolved lazily so the table works even if a global is
-- reassigned after load.
local APP_MODULES = {
    textpad = function() return TextPad end,
    aichat = function() return AIChat end,
    calculator = function() return Calculator end,
    tetris = function() return Tetris end,
    chess = function() return Chess end,
    sysinfo = function() return SystemInfo end,
    retromixer = function() return RetroMixer end,
}

local function activeModule()
    if not activeApp then return nil end
    local get = APP_MODULES[activeApp]
    return get and get() or nil
end

local function launchApp(name, data)
    local entry = APPS[name]
    if not entry then return false end
    local mod = APP_MODULES[entry.key]()
    if not mod then
        CLI:_out("Error: app " .. name .. " is not loaded", currentTheme().error)
        return true
    end

    local function onClose()
        activeApp = nil
        CLI:_out(entry.title .. " closed.", currentTheme().dim)
    end

    activeApp = entry.key
    local ok, err = pcall(function()
        if entry.init then
            entry.init(mod, currentTheme(), data, onClose)
        else
            mod:Init(video, font, currentTheme(), onClose)
        end
    end)
    if not ok then
        activeApp = nil
        log("App init failed (" .. name .. "): " .. tostring(err))
        CLI:_out("Error starting " .. name .. ": " .. tostring(err), currentTheme().error)
    end
    return true
end

---------------------------------------------------------------------------
-- OS init -- safe to call Color() here

local function initOS()
    -- Build themes (Color() is now available)
    BD.BuildThemes()

    -- Persistent data
    SaveSystem:Init(flash)
    if flash.Usage == 0 then
        VFS:Init()
    else
        local cfg = SaveSystem:Load()
        if cfg then OSConfig = cfg end
    end

    local theme = currentTheme()

    Topbar:Init(video, font, sprLogo, sprSys, reality)
    Topbar:SetTheme(theme)

    CLI:Init(video, font, theme, keyboard, function(app, data)
        if app == "__theme__" then
            local nt = BD.THEMES[data] or BD.THEMES[0]
            Topbar:SetTheme(nt)
            CLI:SetTheme(nt)
            return
        end
        launchApp(app, data)
    end)

    osReady = true
end

---------------------------------------------------------------------------
-- EventChannel1 -- KeyboardChip connected to CPU0 EventChannel 1

-- Track modifier keys state internally (the keyboard event only carries
-- the key name, so Shift/Ctrl are followed via ButtonDown/ButtonUp)
local _shiftHeld = false
local _ctrlHeld  = false

function eventChannel1(sender, event)
    if not osReady then return end
    if event.Type ~= "KeyboardChipEvent" then return end

    local name = event.InputName:gsub("^KeyboardChip%.", "")

    if name == "LeftShift" or name == "RightShift" then
        _shiftHeld = event.ButtonDown
        return
    end
    if name == "LeftControl" or name == "RightControl" then
        _ctrlHeld = event.ButtonDown
        return
    end

    local mod = activeModule()
    if event.ButtonDown then
        if mod then
            mod:HandleKey(name, _shiftHeld, _ctrlHeld)
        else
            CLI:HandleKey(name, _shiftHeld, _ctrlHeld)
        end
    elseif not mod then
        -- Key release - only for CLI smooth scroll
        CLI:HandleKeyRelease(name, _shiftHeld, _ctrlHeld)
    end
end

---------------------------------------------------------------------------
-- EventChannel2 -- Wifi0 connected to CPU0 EventChannel 2

function eventChannel2(sender, event)
    if not osReady then return end
    if event.Type ~= "WifiWebResponseEvent" then return end
    -- AIChat handles its own responses even if it was closed mid-request,
    -- so a late answer is still stored in the session.
    if AIChat and AIChat.HandleWifiEvent then
        AIChat:HandleWifiEvent(event)
    end
end

---------------------------------------------------------------------------
-- EventChannel3 -- Mouse0 connected to CPU0 EventChannel 3

function eventChannel3(sender, event)
    if not osReady then return end
    if event.Type ~= "MouseEvent" then return end
    local mod = activeModule()
    if mod and mod.HandleMouse then
        mod:HandleMouse(event.Button, event.X, event.Y, event.ButtonDown)
    end
end

---------------------------------------------------------------------------
-- Update

function update()
    if not bootDone then
        drawBoot()
        return
    end

    if not osReady then
        initOS()
        return
    end

    -- Logic
    SoundSystem:Update()
    local mod = activeModule()
    if mod then mod:Update() else CLI:Update() end

    -- Render
    video:RenderOnScreen()
    video:Clear(color.black)

    local cwdNode = CLI:GetCWD()
    local cwdName = (cwdNode and cwdNode.parent) and cwdNode.name or ""
    Topbar:Draw(cwdName)

    -- The app may have closed itself during Update
    mod = activeModule()
    if mod then mod:Draw() else CLI:Draw() end
end
