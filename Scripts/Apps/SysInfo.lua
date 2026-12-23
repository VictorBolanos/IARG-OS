---------------------------------------------------------------------------
-- SysInfo.lua -- System monitor (sys)
--   Tab or arrows change the page   Esc exit
-- Everything shown is read from the hardware: CPU, RAM and network come from
-- the RealityChip (the real computer), the rest from the gadget modules.
-- What cannot be read is shown as "n/a", never invented.
---------------------------------------------------------------------------

-- BD, Utils, VFS, SaveSystem, SoundSystem, Net are globals loaded by IARG-OS.lua

SystemInfo = {}

local PAGES   = { "Performance", "Gadget" }
local SAMPLES = 100         -- points of each graph
local PERIOD  = 0.5         -- seconds between samples

local _video, _font, _theme, _onClose
local _page  = 1
local _timer = 0
local _data  = {}           -- last readings
local _cpu, _net = {}, {}   -- samples for the graphs

-- Reads a value from the hardware, nil if that property does not exist
local function read(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end

local function push(list, value)
    table.insert(list, value or 0)
    if #list > SAMPLES then table.remove(list, 1) end
end

local function sample()
    local reality = gdt.RealityChip
    _data.cpu   = read(function() return reality.Cpu.TotalUsage end)
    _data.cores = read(function() return reality.Cpu.CoresUsage end)
    _data.ramUsed = read(function() return reality.Ram.Used end)
    _data.ramFree = read(function() return reality.Ram.Available end)
    _data.sent     = read(function() return reality.Network.TotalSent end)
    _data.received = read(function() return reality.Network.TotalReceived end)
    push(_cpu, _data.cpu)
    push(_net, (_data.received or 0) + (_data.sent or 0))
end

function SystemInfo:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    _page, _timer = 1, 0
    _cpu, _net, _data = {}, {}, {}
    sample()
end

function SystemInfo:HandleKey(name)
    if name == "Escape" then _onClose()
    elseif name == "Tab" or name == "LeftArrow" or name == "RightArrow" then _page = _page % #PAGES + 1 end
end

function SystemInfo:HandleMouse(button, x, y, down)
    if down and y >= BD.CONTENT_Y and y < BD.CONTENT_Y + 12 then
        _page = x < BD.SW / 2 and 1 or 2
    end
end

function SystemInfo:Update()
    _timer = _timer + gdt.CPU0.DeltaTime
    if _timer >= PERIOD then
        _timer = 0
        sample()
    end
end

---------------------------------------------------------------------------
-- Draw

local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end

local function bar(x, y, w, h, part, col)
    part = math.max(0, math.min(1, part))
    _video:DrawRect(vec2(x, y), vec2(x + w - 1, y + h - 1), _theme.dim)
    local fill = math.floor((w - 2) * part)
    if fill > 0 then _video:FillRect(vec2(x + 1, y + 1), vec2(x + fill, y + h - 2), col) end
end

local function graph(x, y, w, h, values, max, col)
    _video:DrawRect(vec2(x, y), vec2(x + w - 1, y + h - 1), _theme.dim)
    local step = (w - 3) / (SAMPLES - 1)
    for i, v in ipairs(values) do
        local px = x + 1 + math.floor((SAMPLES - #values + i - 1) * step)
        local ph = math.floor((h - 3) * math.min(1, v / max))
        _video:DrawLine(vec2(px, y + h - 2 - ph), vec2(px, y + h - 2), col)
    end
end

local function percent(v) return v and string.format("%d%%", math.floor(v + 0.5)) or "n/a" end

local function loadColor(v)
    return v > 85 and _theme.error or v > 60 and _theme.prompt or _theme.success
end

local function drawPerformance()
    local y = BD.CONTENT_Y + 16
    text(4, y, "CPU " .. percent(_data.cpu), _theme.text)
    graph(4, y + 9, 160, 34, _cpu, 100, loadColor(_data.cpu or 0))

    text(172, y, "Network", _theme.text)
    local peak = 0.1
    for _, v in ipairs(_net) do peak = math.max(peak, v) end
    local speed = _data.received and string.format("down %.1f  up %.1f Mbps", _data.received, _data.sent or 0) or "n/a"
    text(BD.SW - 4 - #speed * BD.CHAR_W, y, speed, _theme.output)
    graph(172, y + 9, 160, 34, _net, peak, _theme.prompt)

    y = y + 49
    local used, free = _data.ramUsed, _data.ramFree
    if used and free and used + free > 0 then
        text(4, y, string.format("RAM  %.1f of %.1f GB", used / 1024, (used + free) / 1024), _theme.text)
        bar(172, y, 160, 7, used / (used + free), loadColor(100 * used / (used + free)))
    else
        text(4, y, "RAM  n/a", _theme.text)
    end

    -- One column per core
    y = y + 14
    local cores = _data.cores or {}
    local count = math.min(32, #cores)
    text(4, y, #cores > 0 and "Cores: " .. #cores or "Cores: n/a", _theme.text)
    local w = count > 0 and math.min(20, math.floor(328 / count)) or 0
    for i = 1, count do
        local x = 4 + (i - 1) * w
        local h = math.floor(36 * math.min(1, cores[i] / 100))
        _video:FillRect(vec2(x, y + 47), vec2(x + w - 3, y + 47), _theme.dim)
        if h > 0 then _video:FillRect(vec2(x, y + 47 - h), vec2(x + w - 3, y + 46), loadColor(cores[i])) end
    end
end

local function drawGadget()
    local y = BD.CONTENT_Y + 16
    local function row(label, value, part)
        text(4, y, label, _theme.success)
        text(80, y, tostring(value), _theme.text)
        if part then bar(232, y, 100, 7, part, loadColor(part * 100)) end
        y = y + 10
    end
    local t = math.floor(gdt.CPU0.Time)
    local used, size = SaveSystem:Usage()
    local items = VFS:CountNodes()
    row("System", "IARG-OS " .. BD.VERSION)
    row("Uptime", string.format("%d:%02d:%02d", math.floor(t / 3600), math.floor(t / 60) % 60, t % 60))
    row("Speed", gdt.CPU0.DeltaTime > 0 and math.floor(1 / gdt.CPU0.DeltaTime + 0.5) .. " ticks per second" or "n/a")
    row("Screen", _video.Width .. "x" .. _video.Height)
    if used and size and size > 0 then
        row("FlashMemory", used .. " of " .. size .. " bytes", used / size)
    else
        row("FlashMemory", "n/a")
    end
    row("Items", items .. " of " .. BD.VFS_MAX_NODES, items / BD.VFS_MAX_NODES)
    row("Last save", SaveSystem:LastError() or "ok")
    row("Network", Net:Problem() or "ready")
    row("Sound", SoundSystem:IsAvailable()
        and gdt.AudioChip0.ChannelsCount .. " channels, volume " .. SoundSystem:GetVolume() .. "%" or "no AudioChip0")
    row("Keyboard", "layout " .. Utils:GetLayout())
    row("Mouse", read(function() return gdt.Mouse0 end) and "connected" or "not connected")
end

function SystemInfo:Draw()
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)
    for i, name in ipairs(PAGES) do
        local x = (i - 1) * BD.SW / 2
        Utils:DrawCentered(_video, _font, x, BD.SW / 2, BD.CONTENT_Y + 3, name, i == _page and _theme.prompt or _theme.dim)
        if i == _page then
            _video:DrawLine(vec2(x, BD.CONTENT_Y + 11), vec2(x + BD.SW / 2 - 1, BD.CONTENT_Y + 11), _theme.prompt)
        end
    end
    if _page == 1 then drawPerformance() else drawGadget() end
    text(4, BD.SH - 9, _page == 1 and "" or "Tab changes the page   Esc exit", _theme.dim)
end

---------------------------------------------------------------------------

return SystemInfo
