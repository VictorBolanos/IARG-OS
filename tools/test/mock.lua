-- Fake Retro Gadgets API, enough to run the whole gadget outside the game.
-- Checks every drawing call, so anything out of the screen is an error.
-- run.py puts SOURCES (path -> text) in front of this file.

local W, H = 336, 160
T = { frame = {}, sounds = {}, requests = {}, logs = {}, time = 0, dt = 1 / 60, saves = 0 }

local realClock = os.clock

---------------------------------------------------------------------------
-- Values. Reading an unknown field raises an error, as in the game.

local function strict(kind, fields)
    return setmetatable(fields, {
        __index = function(_, k) error(kind .. " has no field " .. tostring(k), 2) end,
        __newindex = function(_, k) error(kind .. "." .. tostring(k) .. " cannot be set", 2) end,
    })
end

local channel = {}      -- private data of the colors
local function newColor(r, g, b, a)
    for _, v in ipairs({ r, g, b, a or 255 }) do
        assert(type(v) == "number" and v >= 0 and v <= 255, "bad color component " .. tostring(v))
    end
    local c = strict("color", {})
    channel[c] = { r, g, b, a or 255 }
    return c
end
Color = function(r, g, b) assert(T.booted, "Color() while loading a module"); return newColor(r, g, b) end
ColorRGBA = newColor
color = strict("color table", { black = newColor(0, 0, 0), white = newColor(255, 255, 255), clear = newColor(0, 0, 0, 0) })

function vec2(x, y)
    assert(type(x) == "number" and type(y) == "number", "vec2 needs two numbers")
    return strict("vec2", { X = x, Y = y })
end

function log(text) table.insert(T.logs, tostring(text)) end

---------------------------------------------------------------------------
-- VideoChip

local function rgba(c)
    assert(channel[c], "not a color")
    return table.concat(channel[c], " ")
end

local function point(p, what)
    local x, y = p.X, p.Y
    assert(x == math.floor(x) and y == math.floor(y), what .. ": fractional position " .. x .. "," .. y)
    if x < 0 or y < 0 or x >= W or y >= H then error(what .. ": out of the screen " .. x .. "," .. y, 3) end
    return x .. " " .. y
end

local function add(...) table.insert(T.frame, table.concat({ ... }, " ")) end

local video = strict("VideoChip", {
    Width = W, Height = H,
    RenderOnScreen = function() end,
    Clear = function(_, c) T.frame = {}; add("fill", 0, 0, W - 1, H - 1, rgba(c)); T.chars = {} end,
    FillRect = function(_, a, b, c)
        assert(a.X <= b.X and a.Y <= b.Y, "FillRect with swapped corners")
        add("fill", point(a, "FillRect"), point(b, "FillRect"), rgba(c))
    end,
    DrawRect = function(_, a, b, c)
        assert(a.X <= b.X and a.Y <= b.Y, "DrawRect with swapped corners")
        add("rect", point(a, "DrawRect"), point(b, "DrawRect"), rgba(c))
    end,
    DrawLine = function(_, a, b, c) add("line", point(a, "DrawLine"), point(b, "DrawLine"), rgba(c)) end,
    DrawSprite = function(_, p, sheet, sx, sy, tint)
        assert(sheet and sheet.path, "DrawSprite without a sheet")
        point(p, "DrawSprite")
        if sheet.path:find("Img/Fonts/") then
            point(vec2(p.X + 3, p.Y + 6), "text")
            table.insert(T.chars, { p.X, p.Y, sy * 32 + sx })
        end
        add("sprite", p.X, p.Y, sheet.path, sx, sy, rgba(tint))
    end,
    DrawCustomSprite = function(_, p, sheet, offset, size, tint)
        point(p, "DrawCustomSprite")
        point(vec2(p.X + size.X - 1, p.Y + size.Y - 1), "DrawCustomSprite")
        add("custom", p.X, p.Y, sheet.path, offset.X, offset.Y, size.X, size.Y, rgba(tint))
    end,
})

-- The text on the screen, as lines from top to bottom
local cache = {}
function T.screen()
    if T.chars and cache.chars == T.chars and cache.count == #T.chars then return cache.text end
    local rows, ys = {}, {}
    for _, c in ipairs(T.chars or {}) do
        if not rows[c[2]] then rows[c[2]] = {}; table.insert(ys, c[2]) end
        table.insert(rows[c[2]], c)
    end
    table.sort(ys)
    local out = {}
    for _, y in ipairs(ys) do
        table.sort(rows[y], function(a, b) return a[1] < b[1] end)
        local line, x = "", BD.CLI_X - 4
        for _, c in ipairs(rows[y]) do
            if c[1] > x + 4 then line = line .. string.rep(" ", math.floor((c[1] - x) / 4) - 1) end
            line = line .. string.char(c[3])
            x = c[1]
        end
        table.insert(out, line)
    end
    cache = { chars = T.chars, count = #(T.chars or {}), text = table.concat(out, "\n") }
    return cache.text
end

---------------------------------------------------------------------------
-- The other modules

local flash = { Size = 32768, Usage = 0, content = "{}" }

-- FlashMemory keeps a copy; Lua code as text is enough to imitate it
local function encode(v)
    if type(v) == "table" then
        local parts = {}
        for k, x in pairs(v) do table.insert(parts, "[" .. encode(k) .. "]=" .. encode(x)) end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif type(v) == "string" then return string.format("%q", v) end
    assert(type(v) == "number" or type(v) == "boolean", "cannot be saved: " .. type(v))
    return tostring(v)
end
function flash:Save(t)
    local text = encode(t)
    if #text > self.Size then return false end
    self.content, self.Usage = text, #text
    T.saves = T.saves + 1
    return true
end
function flash:Load() return loadstring("return " .. self.content)() end
T.flash = flash

local ROM_SAMPLES = { ["boot.wav"] = true }
for name in ("A2 B3 C3 D3 E3 F3 G3 A4 B4 C4 D4 E4 F4 G4 C5 D5 E5 F5"):gmatch("%S+") do ROM_SAMPLES[name .. ".wav"] = true end
for name in pairs(ROM_SAMPLES) do ROM_SAMPLES[name] = { Name = name } end

local function chan(ch) assert(type(ch) == "number" and ch >= 0 and ch < 16 and ch % 1 == 0, "bad channel " .. tostring(ch)) end
local function sound(...) table.insert(T.sounds, table.concat({ ... }, " ")) end
local presets = {}
for name in ("lead softLead flute pluck pad bell bass synthBass kick snare hiHat coin jump laser explosion"):gmatch("%S+") do
    presets[name] = { Name = name }
end
audioSynth = presets
local audio = {
    ChannelsCount = 16, Volume = 100,
    Play = function(_, s, ch) assert(s and s.Name, "no sample"); chan(ch); sound("play", s.Name, ch) end,
    Stop = function(_, ch) chan(ch) end,
    IsPlaying = function(_, ch) chan(ch); return false end,
    SetChannelVolume = function(_, v, ch) assert(v >= 0 and v <= 100, "bad volume"); chan(ch) end,
    SetChannelPitch = function(_, v, ch) assert(v > 0, "bad pitch"); chan(ch) end,
    PlaySynthNote = function(_, note, dur, synth, ch)
        assert(note > 0 and note < 128 and dur > 0 and synth.Name, "bad note"); chan(ch)
        sound("note", note, synth.Name, ch)
    end,
    PlaySynthTrack = function(_, t, ch)
        chan(ch); assert(presets[t.AudioSynth], "unknown preset " .. tostring(t.AudioSynth)); assert(#t.Notes > 0, "empty track")
        sound("track", t.AudioSynth, #t.Notes, ch)
    end,
}

local handle = 0
local function request(url, headers, body)
    handle = handle + 1
    table.insert(T.requests, { handle = handle, url = url, headers = headers, body = body })
    return handle
end
local wifi = {
    AccessDenied = false,
    WebGet = function(_, url) return request(url) end,
    WebAbort = function(_, h) return true end,
    WebCustomRequest = function(_, url, method, headers, ctype, body)
        assert(method == "POST" and ctype, "bad request")
        return request(url, headers, body)
    end,
}

-- Answers the last request
function T.answer(text, status)
    local r = table.remove(T.requests)
    eventChannel2(nil, { Type = "WifiWebResponseEvent", RequestHandle = r.handle, ResponseCode = status or 200,
        IsError = (status or 200) >= 400, ErrorMessage = "", Text = text, Url = r.url })
    return r
end

local reality = {
    GetDateTime = function()
        return { year = 2026, month = 12, day = 23, yday = 357, wday = 4, hour = 18, min = 5, sec = 7, isdst = false }
    end,
    Cpu = { TotalUsage = 37.2, CoresUsage = { 10, 80, 35, 92, 5, 44, 61, 20 } },
    Ram = { Available = 9000, Used = 7300 },
    Network = { TotalSent = 0.3, TotalReceived = 4.25 },
}

gdt = setmetatable({
    VideoChip0 = video, FlashMemory0 = flash, RealityChip = reality, AudioChip0 = audio, Wifi0 = wifi,
    CPU0 = setmetatable({}, { __index = function(_, k)
        if k == "Time" then return T.time elseif k == "DeltaTime" then return T.dt end
        error("CPU0 has no field " .. tostring(k))
    end }),
    ROM = {
        User = {
            SpriteSheets = setmetatable({}, { __index = function(_, k)
                assert(SHEETS[k], "missing sheet " .. k)
                return { path = k }
            end }),
            AudioSamples = ROM_SAMPLES,
        },
        System = { SpriteSheets = {} },
    },
}, { __index = function(_, k) error("no module " .. tostring(k)) end })

function require(path)
    local src = SOURCES[path:gsub("^/", "")]
    assert(src, "missing script " .. path)
    local fn, err = loadstring(src, "=" .. path:match("[^/]+$"))
    assert(fn, err)
    return fn()
end

---------------------------------------------------------------------------
-- Player

function T.tick(n)
    for _ = 1, n or 1 do
        T.time = T.time + T.dt
        local t0 = realClock()
        update()
        T.slowest = math.max(T.slowest or 0, realClock() - t0)
    end
end

local function send(name, down)
    eventChannel1(nil, { Type = "KeyboardChipEvent", InputName = name, ButtonDown = down, ButtonUp = not down })
end

-- T.key("S", "ctrl"), T.key("LeftArrow")
function T.key(name, mods)
    mods = mods or ""
    if mods:find("ctrl") then send("LeftControl", true) end
    if mods:find("shift") then send("LeftShift", true) end
    send(name, true)
    T.tick()
    send(name, false)
    if mods:find("shift") then send("LeftShift", false) end
    if mods:find("ctrl") then send("LeftControl", false) end
end
T.send = send

local KEYS = {}
for name in ([[Space Minus Equals LeftBracket RightBracket Semicolon Quote Comma Period Slash Backslash BackQuote
    Alpha0 Alpha1 Alpha2 Alpha3 Alpha4 Alpha5 Alpha6 Alpha7 Alpha8 Alpha9 Less Greater Pipe At Hash Tilde Caret
    KeypadMultiply KeypadPlus LeftCurlyBracket RightCurlyBracket Ampersand Underscore]]):gmatch("%S+") do
    table.insert(KEYS, name)
end
for c = 65, 90 do table.insert(KEYS, string.char(c)) end

function T.type(text)
    for i = 1, #text do
        local ch, done = text:sub(i, i), false
        for _, name in ipairs(KEYS) do
            for _, shift in ipairs({ false, true }) do
                if not done and Utils:InputToChar(name, shift) == ch then
                    T.key(name, shift and "shift" or "")
                    done = true
                end
            end
        end
        assert(done, "no key for " .. ch)
    end
end

function T.run(line)
    T.type(line)
    T.key("Return")
    T.tick(3)
    return T.screen()
end

function T.click(x, y, button)
    for _, down in ipairs({ true, false }) do
        eventChannel3(nil, { Type = "MouseEvent", Button = button or "MouseLeft", X = x, Y = y, ButtonDown = down })
        T.tick()
    end
end

function T.shot(name)
    print("@@SHOT " .. name)
    print(table.concat(T.frame, "\n"))
    print("@@END")
end

-- Starts the gadget. save = Lua text of the FlashMemory content.
function T.boot(save)
    flash.content = save or "{}"
    flash.Usage = save and #save or 0
    T.booted = false
    local fn, err = loadstring(SOURCES["IARG-OS.lua"], "=IARG-OS.lua")
    assert(fn, err)
    fn()
    T.booted = true
end
