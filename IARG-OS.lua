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
--   Wifi0         -- network (CPU0 EventChannel2)
--   Mouse0        -- mouse (CPU0 EventChannel3, optional)
--   AudioChip0    -- audio (optional)
--
-- CODE ASSETS (.lua), paths from the gadget root:
--   Scripts/Data/   BD
--   Scripts/Core/   Utils, Json, Expr, VFS, SaveSystem, SoundSystem, Net, AIClient
--   Scripts/Shell/  Topbar, Shell, Commands, CLI
--   Scripts/Apps/   TextPad, AIChat, Calculator, SysInfo, RetroMixer, Screensaver
--   Scripts/Games/  Tetris, Chess, Snake, Mines
--
-- SPRITESHEETS (.png):
--   Img/Fonts/fontPrincipal.png   -- text font, 5x8 cells, 4x7 glyphs
--   Img/Fonts/fontLight.png       -- same font without outline (light theme)
--   Img/System/sprOsLogoSmall.png -- topbar logo 24x10 px
--   Img/System/sprSystem.png      -- 9x9 px icons (clock, folder, file)
--   Img/Games/sprChess.png        -- 16x16 chess pieces
---------------------------------------------------------------------------

-- Load all modules as globals so they are visible to each other
BD          = require("/Scripts/Data/BD.lua")
Utils       = require("/Scripts/Core/Utils.lua")
Json        = require("/Scripts/Core/Json.lua")
Expr        = require("/Scripts/Core/Expr.lua")
VFS         = require("/Scripts/Core/VFS.lua")
SaveSystem  = require("/Scripts/Core/SaveSystem.lua")
SoundSystem = require("/Scripts/Core/SoundSystem.lua")
Net         = require("/Scripts/Core/Net.lua")
AIClient    = require("/Scripts/Core/AIClient.lua")
Topbar      = require("/Scripts/Shell/Topbar.lua")
Shell       = require("/Scripts/Shell/Shell.lua")
Commands    = require("/Scripts/Shell/Commands.lua")
CLI         = require("/Scripts/Shell/CLI.lua")
TextPad     = require("/Scripts/Apps/TextPad.lua")
AIChat      = require("/Scripts/Apps/AIChat.lua")
Calculator  = require("/Scripts/Apps/Calculator.lua")
SystemInfo  = require("/Scripts/Apps/SysInfo.lua")
RetroMixer  = require("/Scripts/Apps/RetroMixer.lua")
Screensaver = require("/Scripts/Apps/Screensaver.lua")
Tetris      = require("/Scripts/Games/Tetris.lua")
Chess       = require("/Scripts/Games/Chess.lua")
Snake       = require("/Scripts/Games/Snake.lua")
Mines       = require("/Scripts/Games/Mines.lua")

-- Hardware
local video     = gdt.VideoChip0
local flash     = gdt.FlashMemory0
local rom       = gdt.ROM
local reality   = gdt.RealityChip
local wifi      = nil
local audioChip = nil
pcall(function() wifi = gdt.Wifi0 end)
pcall(function() audioChip = gdt.AudioChip0 end)

-- Sprites -- safe load with pcall
local font    = nil
local sprLogo = nil
local sprSys  = nil

pcall(function() font    = rom.User.SpriteSheets["Img/Fonts/fontPrincipal.png"]  end)
pcall(function() sprLogo = rom.User.SpriteSheets["Img/System/sprOsLogoSmall.png"] end)
pcall(function() sprSys  = rom.User.SpriteSheets["Img/System/sprSystem.png"]      end)

pcall(function() Utils:SetPlainFont(rom.User.SpriteSheets["Img/Fonts/fontLight.png"]) end)

-- Fallback to system StandardFont if user font not found
-- StandardFont is 8x8 -- adjust the text metrics accordingly
if not font then
    pcall(function() font = rom.System.SpriteSheets["StandardFont"] end)
    Utils:SetPlainFont(nil)     -- never mix glyphs of two sizes
    if font then
        BD.CHAR_W, BD.CHAR_H = 8, 8
        BD.CLI_CHARS = 41
    end
end

-- Global OS state
local DEFAULT_CONFIG = { username = "user", theme = 0, volume = 80, sfx = true, keymap = "mix", saver = 5 }
OSConfig  = {}
activeApp = nil   -- nil = CLI, otherwise a key of APPS (e.g. "TextPad")

local bootTick = 0
local osReady  = false

local function currentTheme()
    return BD.THEMES[OSConfig.theme] or BD.THEMES[0]
end

---------------------------------------------------------------------------
-- Start: settings and files. Runs on the first tick (Color() is available).

local function applyConfig(saved)
    OSConfig = {}
    for k, v in pairs(DEFAULT_CONFIG) do OSConfig[k] = v end
    for k, v in pairs(saved or {}) do OSConfig[k] = v end
    if not BD.THEMES[OSConfig.theme] then OSConfig.theme = 0 end
    SoundSystem:SetVolume(tonumber(OSConfig.volume) or DEFAULT_CONFIG.volume)
    SoundSystem:SetSfx(OSConfig.sfx)
    if not Utils:SetLayout(OSConfig.keymap) then OSConfig.keymap = Utils:GetLayout() end
end

local function startSystem()
    BD.BuildThemes()
    pcall(function()
        local d = reality:GetDateTime()
        math.randomseed(d.yday * 86400 + d.hour * 3600 + d.min * 60 + d.sec)
    end)
    SaveSystem:Init(flash)
    SoundSystem:Init(audioChip)
    Net:Init(wifi)
    applyConfig(SaveSystem:Load())
    Topbar:Init(video, font, sprLogo, sprSys, reality)
    Topbar:SetTheme(currentTheme())
end

---------------------------------------------------------------------------
-- Boot screen

-- 5x5 letters of the big logo
local LOGO = {
    { "#####", "..#..", "..#..", "..#..", "#####" },   -- I
    { ".###.", "#...#", "#####", "#...#", "#...#" },   -- A
    { "####.", "#...#", "####.", "#..#.", "#...#" },   -- R
    { ".####", "#....", "#..##", "#...#", ".####" },   -- G
    { ".....", ".....", "#####", ".....", "....." },   -- -
    { ".###.", "#...#", "#...#", "#...#", ".###." },   -- O
    { ".####", "#....", ".###.", "....#", "####." },   -- S
}
local LOGO_PX = 5

local bootMsg = ""

local function drawBoot()
    bootTick = bootTick + 1
    local t = bootTick
    video:RenderOnScreen()
    video:Clear(color.black)

    if t == 1 then
        startSystem()
        SoundSystem:PlaySample("boot.wav")
    end
    if t <= BD.BOOT_BLACK_END then return end

    local theme = currentTheme()
    video:FillRect(vec2(0, 0), vec2(BD.SW - 1, BD.SH - 1), theme.bg)

    -- Big logo, revealed column by column
    local letterW = 6 * LOGO_PX
    local lx = math.floor((BD.SW - #LOGO * letterW + LOGO_PX) / 2)
    local ly = 38
    local shown = (t - BD.BOOT_BLACK_END) / (BD.BOOT_FADEIN_END - BD.BOOT_BLACK_END) * #LOGO * 6
    for n, rows in ipairs(LOGO) do
        for r, row in ipairs(rows) do
            for c = 1, #row do
                if row:sub(c, c) == "#" and (n - 1) * 6 + c <= shown then
                    local x = lx + (n - 1) * letterW + (c - 1) * LOGO_PX
                    local y = ly + (r - 1) * LOGO_PX
                    video:FillRect(vec2(x, y), vec2(x + LOGO_PX - 2, y + LOGO_PX - 2),
                        n <= 4 and theme.prompt or theme.success)
                end
            end
        end
    end
    Utils:DrawCentered(video, font, 0, BD.SW, ly + 34, "Intelligent Autonomous RetroGadget OS", theme.output)
    Utils:DrawCentered(video, font, 0, BD.SW, BD.SH - 12, "v" .. BD.VERSION .. "  -  press any key to skip", theme.dim)

    -- Progress bar
    if t >= BD.BOOT_PROGRESS_START then
        local prog = math.min(1, (t - BD.BOOT_PROGRESS_START) / (BD.BOOT_PROGRESS_END - BD.BOOT_PROGRESS_START))
        local bx, by, w = 60, 98, BD.SW - 120
        video:DrawRect(vec2(bx, by), vec2(bx + w - 1, by + 6), theme.dim)
        local fill = math.floor((w - 4) * prog)
        if fill > 0 then
            video:FillRect(vec2(bx + 2, by + 2), vec2(bx + 1 + fill, by + 4), theme.prompt)
        end
        bootMsg = BD.BOOT_MESSAGES[t] or bootMsg
        Utils:DrawCentered(video, font, 0, BD.SW, by + 11, bootMsg, theme.output)
    end

    -- Fade-out
    if t >= BD.BOOT_FADEOUT_START then
        local a = math.min(1, (t - BD.BOOT_FADEOUT_START) / (BD.BOOT_FADEOUT_END - BD.BOOT_FADEOUT_START))
        video:FillRect(vec2(0, 0), vec2(BD.SW - 1, BD.SH - 1), ColorRGBA(0, 0, 0, math.floor(255 * a)))
    end
end

---------------------------------------------------------------------------
-- App registry
-- One entry per app: how to get its module (a global loaded above) and, if
-- its Init needs something special, how to call it. Every app has HandleKey,
-- Update and Draw. Optional: HandleMouse, OnClose (called however the app
-- ends) and KeyRepeat (see "Key repeat" below).

local APPS = {
    TextPad    = { title = "TextPad", get = function() return TextPad end,
                   init = function(m, t, data, close) m:Init(video, font, t, data, CLI:GetCWD(), close) end },
    AIChat     = { title = "AI Chat", get = function() return AIChat end },
    Calculator = { title = "Calculator", get = function() return Calculator end },
    SysInfo    = { title = "System monitor", get = function() return SystemInfo end },
    RetroMixer = { title = "RetroMixer", get = function() return RetroMixer end,
                   init = function(m, t, data, close) m:Init(video, font, t, close, data) end },
    Screensaver = { title = "Screensaver", get = function() return Screensaver end, quiet = true,
                   init = function(m, t, data, close) m:Init(video, font, t, close, data) end },
    Tetris     = { title = "Tetris", get = function() return Tetris end },
    Chess      = { title = "Chess", get = function() return Chess end },
    Snake      = { title = "Snake", get = function() return Snake end },
    Mines      = { title = "Mines", get = function() return Mines end },
}

local function activeModule()
    return activeApp and APPS[activeApp].get() or nil
end

local function closeApp()
    local mod = activeModule()
    activeApp = nil
    if mod and mod.OnClose then
        local ok, err = pcall(mod.OnClose, mod)
        if not ok then log("OnClose: " .. tostring(err)) end
    end
end

-- Calls a method of the app (or of the CLI). An error closes the app and is
-- shown in the console instead of stopping the whole gadget.
local function guard(mod, method, ...)
    local ok, err = pcall(mod[method], mod, ...)
    if ok then return end
    log(method .. ": " .. tostring(err))
    local title = activeApp and APPS[activeApp].title or "Console"
    closeApp()
    SoundSystem:StopAll()
    CLI:Out(title .. " stopped by an error:", "error")
    CLI:Out(tostring(err), "error")
end

local function reboot()
    activeApp = nil
    Shell:Cancel()
    SoundSystem:StopAll()
    bootTick, bootMsg, osReady = 0, "", false
end

local function launchApp(name, data)
    if name == "__reboot__" then reboot(); return true end
    local entry = APPS[name]
    if not entry then return false end
    local mod = entry.get()

    local function onClose()
        closeApp()
        if not entry.quiet then CLI:Out(entry.title .. " closed.", "dim") end
    end

    activeApp = name
    if entry.init then
        guard({ run = function() entry.init(mod, currentTheme(), data, onClose) end }, "run")
    else
        guard(mod, "Init", video, font, currentTheme(), onClose)
    end
    return true
end

local function openConsole()
    osReady = true
    CLI:Init(video, font, currentTheme(), launchApp)
    if SaveSystem:IsLocked() then
        CLI:Out("WARNING: " .. SaveSystem:LastError() .. ".", "error")
        CLI:Out("Nothing will be saved, so your data stays untouched. 'format confirm' starts from zero.", "error")
    end
    if VFS:Resolve("~/autorun.sh", VFS:GetRoot()) then Shell:Run("sh ~/autorun.sh") end
end

---------------------------------------------------------------------------
-- EventChannel1 -- KeyboardChip connected to CPU0 EventChannel 1

-- The keyboard event only carries the key name, so the modifiers are
-- followed via ButtonDown/ButtonUp
local _shiftHeld = false
local _ctrlHeld  = false
local _altGrHeld = false

-- Key repeat: KeyboardChip sends one event per press, so holding a key is
-- repeated here. mod.KeyRepeat is "all" (text apps) or a table of key names;
-- without it only the arrows, Backspace and Delete repeat.
local DEFAULT_REPEAT = { LeftArrow = true, RightArrow = true, UpArrow = true, DownArrow = true,
                         Backspace = true, Delete = true, PageUp = true, PageDown = true }
local NEVER_REPEAT   = { Return = true, KeypadEnter = true, Escape = true, Tab = true }
local _heldKey  = nil
local _heldTime = 0
local _idle     = 0     -- seconds without input, for the screensaver

local function pressKey(name)
    -- Windows sends LeftControl together with AltGr: that is not a Ctrl
    guard(activeModule() or CLI, "HandleKey", name, _shiftHeld, _ctrlHeld and not _altGrHeld)
end

local function canRepeat(name)
    if DEFAULT_REPEAT[name] and not activeApp then return true end
    local mode = (activeModule() or CLI).KeyRepeat or DEFAULT_REPEAT
    if mode ~= "all" then return mode[name] == true end
    return DEFAULT_REPEAT[name] or not (_ctrlHeld or NEVER_REPEAT[name] or name:match("^F%d+$"))
end

local function repeatKey(dt)
    if not _heldKey then return end
    _heldTime = _heldTime + dt
    if _heldTime < BD.KEY_REPEAT_DELAY then return end
    _heldTime = BD.KEY_REPEAT_DELAY - BD.KEY_REPEAT_RATE
    if canRepeat(_heldKey) then pressKey(_heldKey) end
end

function eventChannel1(sender, event)
    if event.Type ~= "KeyboardChipEvent" then return end
    local name = tostring(event.InputName):gsub("^KeyboardChip%.", "")

    if name == "LeftShift" or name == "RightShift" then
        _shiftHeld = event.ButtonDown
    elseif name == "LeftControl" or name == "RightControl" then
        _ctrlHeld = event.ButtonDown
    elseif name == "AltGr" or name == "RightAlt" then
        _altGrHeld = event.ButtonDown
        Utils:SetAltGr(_altGrHeld)
    elseif event.ButtonDown then
        _idle = 0
        if not osReady then
            if bootTick > 1 then openConsole() end      -- any key skips the boot
            return
        end
        _heldKey, _heldTime = name, 0
        pressKey(name)
    elseif name == _heldKey then
        _heldKey = nil
    end
end

---------------------------------------------------------------------------
-- EventChannel2 -- Wifi0 connected to CPU0 EventChannel 2

function eventChannel2(sender, event)
    if event.Type ~= "WifiWebResponseEvent" then return end
    guard(Net, "HandleEvent", event)
end

---------------------------------------------------------------------------
-- EventChannel3 -- Mouse0 connected to CPU0 EventChannel 3

function eventChannel3(sender, event)
    if not osReady or event.Type ~= "MouseEvent" then return end
    _idle = 0
    local mod = activeModule()
    if mod and mod.HandleMouse then
        guard(mod, "HandleMouse", event.Button, event.X, event.Y, event.ButtonDown)
    end
end

---------------------------------------------------------------------------
-- Update

function update()
    if not osReady then
        drawBoot()
        if bootTick >= BD.BOOT_DONE then openConsole() end
        return
    end

    -- Logic
    local dt = gdt.CPU0.DeltaTime
    repeatKey(dt)
    guard(Net, "Update", dt)
    guard(Shell, "Update", dt)
    if not osReady then return end      -- a script may have rebooted

    if activeApp or Shell:IsBusy() then _idle = 0 else _idle = _idle + dt end
    local minutes = tonumber(OSConfig.saver) or 0
    if minutes > 0 and _idle > minutes * 60 then launchApp("Screensaver") end

    guard(activeModule() or CLI, "Update")

    -- Render. The app may have closed itself during Update.
    video:RenderOnScreen()
    video:Clear(color.black)
    guard(activeModule() or CLI, "Draw")
    if activeApp ~= "Screensaver" then
        Topbar:Draw(activeApp and APPS[activeApp].title or VFS:DisplayPath(CLI:GetCWD()))
    end
end
