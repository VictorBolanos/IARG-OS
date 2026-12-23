---------------------------------------------------------------------------
-- RetroMixer.lua -- "RetroWave 3000", an 8 channel sequencer (run mixer [clip])
--   Arrows move            Q-P A-L Z-C write a note    Delete clear the cell
--   1-5 mode of the note   Space play or stop          PageUp/PageDown tempo
--   Tab instrument         M mute the channel          Ctrl+Left/Right length
--   Ctrl+D double the clip Ctrl+L clear all            Ctrl+S save  Ctrl+O open
-- Mouse: click a cell to select it, right click to clear it.
-- The clip stays in memory when the app closes.
---------------------------------------------------------------------------

-- BD, Utils, VFS, SaveSystem, SoundSystem, CLI are globals loaded by IARG-OS.lua

RetroMixer = {
    KeyRepeat = {
        LeftArrow = true, RightArrow = true, UpArrow = true, DownArrow = true,
        PageUp = true, PageDown = true, Backspace = true,
    },
}

local CHANNELS = 8
local MAX_LENGTH = 64
local VISIBLE = 16
local MIN_BPM, MAX_BPM = 30, 300

-- "sample" plays the .wav notes of the ROM; the others are synth presets
local INSTRUMENTS = {
    "sample", "lead", "softLead", "flute", "pluck", "pad", "bell", "bass", "synthBass", "kick", "snare", "hiHat",
}
local MODES = {
    { name = "Normal", volume = 75,  octave = 0 },
    { name = "Low",    volume = 75,  octave = -1 },
    { name = "High",   volume = 75,  octave = 1 },
    { name = "Soft",   volume = 40,  octave = 0 },
    { name = "Loud",   volume = 100, octave = 0 },
}

-- The octaves follow the names of the samples in the ROM
local KEY_NOTES = {
    Q = "C3", W = "D3", E = "E3", R = "F3", T = "G3", Y = "A4", U = "B4", I = "C5", O = "D5", P = "E5",
    A = "A2", S = "C4", D = "D4", F = "E4", G = "F4", H = "G4", J = "A4", K = "B4", L = "C5",
    Z = "B3", X = "E5", C = "F5",
}

local _video, _font, _theme, _onClose

-- Clip. grid[channel][column] = { note, mode } or nil
local grid, instrument, muted = {}, {}, {}
local bpm, length = 120, 16
local fileNode = nil
local dirty = false

-- Screen
local curCh, curCol, scroll = 1, 1, 0
local lastMode = 1
local playing, playCol, playT = false, 1, 0
local prompt  = nil         -- { label, field, accept }
local message = nil         -- { text, kind, ticks }
local blinkT  = 0

local function resetClip()
    for ch = 1, CHANNELS do
        grid[ch], instrument[ch], muted[ch] = {}, "sample", false
    end
    bpm, length, fileNode, dirty = 120, 16, nil, false
end
resetClip()

local function say(text, kind) message = { text = text, kind = kind or "success", ticks = 180 } end

---------------------------------------------------------------------------
-- .wavy files
--   wavy 2
--   bpm 120
--   length 16
--   ch1 lead C4 - E4:3        one token per column: note[:mode], "-" is empty
--   ch2! kick C3              "!" is a muted channel

local function clipToText()
    local out = { "wavy 2", "bpm " .. bpm, "length " .. length }
    for ch = 1, CHANNELS do
        local parts, last = {}, 0
        for col = 1, length do
            local cell = grid[ch][col]
            parts[col] = "-"
            if cell then
                parts[col] = cell.note .. (cell.mode ~= 1 and ":" .. cell.mode or "")
                last = col
            end
        end
        if last > 0 or instrument[ch] ~= "sample" or muted[ch] then
            table.insert(out, "ch" .. ch .. (muted[ch] and "! " or " ") .. instrument[ch]
                .. (last > 0 and " " .. table.concat(parts, " ", 1, last) or ""))
        end
    end
    return table.concat(out, "\n")
end

local function setCell(ch, col, note, mode)
    if not grid[ch] or not col or col < 1 or col > MAX_LENGTH or not SoundSystem:NoteToMidi(note) then return end
    grid[ch][col] = { note = note, mode = MODES[mode] and mode or 1 }
end

-- Files of version 1: 'grid[1][2] = {' and then 'note = "C4",' 'mode = 1,'.
-- They always played one column per second, up to the last note.
local function readOldClip(text)
    local ch, col, note, last = nil, nil, nil, 1
    for line in text:gmatch("[^\r\n]+") do
        local c, k = line:match("^%s*grid%[(%d+)%]%[(%d+)%]%s*=%s*{")
        if c then
            ch, col, note = tonumber(c), tonumber(k), nil
        elseif ch then
            note = line:match('^%s*note%s*=%s*"([^"]*)"') or note
            local mode = line:match("^%s*mode%s*=%s*(%d+)")
            if mode and note then
                setCell(ch, col, note, tonumber(mode))
                last = math.max(last, col)
            end
        end
    end
    bpm, length = MIN_BPM, math.min(last, MAX_LENGTH)
end

local function readClip(text)
    for line in text:gmatch("[^\r\n]+") do
        local key, value = line:match("^(%a+) (%d+)$")
        if key == "bpm" then bpm = math.max(MIN_BPM, math.min(MAX_BPM, tonumber(value)))
        elseif key == "length" then length = math.max(1, math.min(MAX_LENGTH, tonumber(value))) end
        local ch, mute, inst, notes = line:match("^ch(%d)(!?) (%a+)(.*)$")
        ch = tonumber(ch)
        if ch and grid[ch] then
            instrument[ch], muted[ch] = inst, mute == "!"
            local col = 0
            for token in notes:gmatch("%S+") do
                col = col + 1
                local note, mode = token:match("^(%w+):?(%d*)$")
                if note then setCell(ch, col, note, tonumber(mode) or 1) end
            end
        end
    end
end

local function stop()
    playing = false
    SoundSystem:StopAll()
end

-- Returns an error, or nil if the clip is open
local function openClip(node)
    if not node or node.type == BD.NT_FOLDER then return "no such clip" end
    local text = node.data or ""
    local isNew = text:find("^wavy 2")
    if not isNew and not text:find("totalColumns%s*=") then return node.name .. " is not a clip" end
    stop()
    resetClip()
    if isNew then readClip(text) else readOldClip(text) end
    fileNode = node
    curCh, curCol, scroll, playCol = 1, 1, 0, 1
    say("Opened " .. node.name)
end

local function findClip(name)
    local cwd = CLI:GetCWD()
    return VFS:Resolve(name, cwd) or VFS:Resolve(name .. ".wavy", cwd)
end

local function writeFile(node)
    node.data = clipToText()
    if SaveSystem:Save(OSConfig) then
        fileNode, dirty = node, false
        say("Saved " .. VFS:DisplayPath(node))
    else
        say("Not saved: " .. tostring(SaveSystem:LastError()), "error")
    end
end

local function ask(label, text, accept)
    prompt = { label = label, field = { text = text, cursor = #text }, accept = accept }
end

local function save()
    if VFS:Exists(fileNode) then writeFile(fileNode); return end
    ask("Save as: ", "", function(name)
        if not name:find("%.wavy$") then name = name .. ".wavy" end
        local parent, last = VFS:ResolveNew(name, CLI:GetCWD())
        if not parent then return last end
        local node, err = VFS:CreateFile(parent, last, VFS:TypeFor(last), "")
        if not node then return err end
        writeFile(node)
    end)
end

---------------------------------------------------------------------------
-- Editing and playback

local function columnTime() return 30 / bpm end     -- half a beat

local function playCell(ch, cell)
    local m = MODES[cell.mode]
    SoundSystem:PlayNote(ch, cell.note, instrument[ch], m.volume, m.octave, columnTime() * 0.9)
end

local function playColumn()
    for ch = 1, CHANNELS do
        local cell = grid[ch][playCol]
        if cell and not muted[ch] then playCell(ch, cell) end
    end
end

local function moveTo(ch, col)
    curCh  = math.max(1, math.min(CHANNELS, ch))
    curCol = math.max(1, math.min(length, col))
    scroll = math.max(curCol - VISIBLE, math.min(scroll, curCol - 1))
    scroll = math.max(0, math.min(scroll, length - VISIBLE))
end

local function setLength(n)
    length = math.max(1, math.min(MAX_LENGTH, n))
    if playCol > length then playCol = 1 end
    dirty = true
    moveTo(curCh, curCol)
end

local function doubleClip()
    if length * 2 > MAX_LENGTH then say("The limit is " .. MAX_LENGTH .. " columns", "error"); return end
    for ch = 1, CHANNELS do
        for col = 1, length do
            local cell = grid[ch][col]
            grid[ch][col + length] = cell and { note = cell.note, mode = cell.mode } or nil
        end
    end
    setLength(length * 2)
end

local function nextInstrument(step)
    local at = table.find(INSTRUMENTS, instrument[curCh]) or 1
    instrument[curCh] = INSTRUMENTS[(at - 1 + step) % #INSTRUMENTS + 1]
    dirty = true
    playCell(curCh, grid[curCh][curCol] or { note = "C4", mode = 1 })
end

local CTRL = {
    S = save,
    O = function()
        ask("Open: ", "", function(name) return openClip(findClip(name)) end)
    end,
    L = function()
        stop()
        resetClip()
        moveTo(1, 1)
        say("New clip", "dim")
    end,
    D = doubleClip,
    LeftArrow  = function() setLength(length - 1) end,
    RightArrow = function() setLength(length + 1) end,
}

local PLAIN = {
    UpArrow    = function() moveTo(curCh - 1, curCol) end,
    DownArrow  = function() moveTo(curCh + 1, curCol) end,
    LeftArrow  = function() moveTo(curCh, curCol - 1) end,
    RightArrow = function() moveTo(curCh, curCol + 1) end,
    Home       = function() moveTo(curCh, 1) end,
    End        = function() moveTo(curCh, length) end,
    PageUp     = function() bpm = math.min(MAX_BPM, bpm + 5); dirty = true end,
    PageDown   = function() bpm = math.max(MIN_BPM, bpm - 5); dirty = true end,
    M          = function() muted[curCh] = not muted[curCh]; dirty = true end,
    Delete     = function() grid[curCh][curCol] = nil; dirty = true end,
    Space      = function()
        if playing then stop(); return end
        playing, playCol, playT = true, 1, 0
        playColumn()
    end,
}
PLAIN.Backspace = PLAIN.Delete

function RetroMixer:HandleKey(name, shift, ctrl)
    blinkT = 0
    if prompt then
        if name == "Escape" then prompt = nil
        elseif name == "Return" or name == "KeypadEnter" then
            local text = prompt.field.text:match("^%s*(.-)%s*$")
            local err = text ~= "" and prompt.accept(text)
            if err then say(err, "error") else prompt = nil end
        else Utils:EditField(prompt.field, name, shift, ctrl, 60) end
        return
    end
    if name == "Escape" then _onClose(); return end
    if ctrl then
        if CTRL[name] then CTRL[name]() end
        return
    end
    if name == "Tab" then nextInstrument(shift and -1 or 1); return end
    if PLAIN[name] then PLAIN[name](); return end
    local mode = tonumber(name:match("^Alpha([1-5])$") or name:match("^Keypad([1-5])$"))
    local cell = grid[curCh][curCol]
    if mode then
        lastMode = mode
        if not cell then return end
        cell.mode = mode
    elseif KEY_NOTES[name] then
        cell = { note = KEY_NOTES[name], mode = cell and cell.mode or lastMode }
        grid[curCh][curCol] = cell
    else
        return
    end
    dirty = true
    if not playing then playCell(curCh, cell) end
end

---------------------------------------------------------------------------
-- Life cycle

function RetroMixer:Init(video, font, theme, onClose, clipName)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    prompt, message, blinkT, playing = nil, nil, 0, false
    if not VFS:Exists(fileNode) then fileNode = nil end
    if clipName then
        local err = openClip(findClip(clipName))
        if err then say(clipName .. ": " .. err, "error") end
    end
end

function RetroMixer:OnClose() stop() end

function RetroMixer:Update()
    blinkT = (blinkT + 1) % (BD.CURSOR_BLINK * 2)
    if message then
        message.ticks = message.ticks - 1
        if message.ticks <= 0 then message = nil end
    end
    if not playing then return end
    playT = playT + gdt.CPU0.DeltaTime
    if playT >= columnTime() then
        playT = math.min(playT - columnTime(), columnTime())
        playCol = playCol % length + 1
        playColumn()
    end
end

---------------------------------------------------------------------------
-- Draw

local CW, CH_H = 14, 11
local GX, GY   = 52, BD.CONTENT_Y + 22
local PX       = GX + VISIBLE * CW + 5

function RetroMixer:HandleMouse(button, x, y, down)
    if not down or prompt then return end
    local ch = math.floor((y - GY) / CH_H) + 1
    if ch < 1 or ch > CHANNELS then return end
    local col = math.floor((x - GX) / CW) + 1
    if x < GX then
        moveTo(ch, curCol)
        PLAIN.M()
    elseif col <= VISIBLE and col + scroll <= length then
        moveTo(ch, col + scroll)
        if tostring(button):find("Right") then PLAIN.Delete()
        elseif grid[curCh][curCol] and not playing then playCell(curCh, grid[curCh][curCol]) end
    end
end

function RetroMixer:Draw()
    local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)

    -- Header
    local hy = BD.CONTENT_Y + 3
    text(4, hy, "RETROWAVE 3000", _theme.success)
    text(68, hy, (fileNode and fileNode.name or "new clip") .. (dirty and " *" or ""), _theme.text)
    local state = playing and "PLAYING " .. playCol .. "/" .. length or "Space to play"
    text(BD.SW - 4 - #state * BD.CHAR_W, hy, state, playing and _theme.prompt or _theme.dim)

    -- Grid
    for i = 1, math.min(VISIBLE, length) do
        local col = scroll + i
        local x = GX + (i - 1) * CW
        text(x + 3, GY - 8, tostring(col), (col - 1) % 4 == 0 and _theme.text or _theme.dim)
        for ch = 1, CHANNELS do
            local y = GY + (ch - 1) * CH_H
            local cell = grid[ch][col]
            local corner = vec2(x + CW - 2, y + CH_H - 2)
            local back = _theme.topbar
            if cell then back = muted[ch] and _theme.dim or _theme.success end
            if playing and col == playCol then back = cell and _theme.prompt or _theme.dim end
            _video:FillRect(vec2(x, y), corner, back)
            if cell then Utils:DrawText(_video, _font, x + 3, y + 1, cell.note, _theme.bg, true)
            elseif back == _theme.topbar then
                _video:FillRect(vec2(x + 5, y + 4), vec2(x + 6, y + 5), _theme.dim)
            end
            if ch == curCh and col == curCol then _video:DrawRect(vec2(x - 1, y - 1), vec2(x + CW - 1, y + CH_H - 1), _theme.cursor) end
        end
    end
    for ch = 1, CHANNELS do
        local y = GY + (ch - 1) * CH_H + 1
        text(4, y, ch .. " " .. (muted[ch] and "(mute)" or instrument[ch]),
            muted[ch] and _theme.dim or ch == curCh and _theme.prompt or _theme.output)
    end

    -- Panel
    local cell = grid[curCh][curCol]
    text(PX, GY, "BPM " .. bpm, _theme.text)
    text(PX, GY + 8, "Len " .. length, _theme.text)
    text(PX, GY + 24, cell and "Note " .. cell.note or "Empty", _theme.output)
    for i, m in ipairs(MODES) do
        text(PX, GY + 28 + i * 8, i .. " " .. m.name, i == (cell and cell.mode or lastMode) and _theme.prompt or _theme.dim)
    end

    -- Bottom: question, message and help
    local y = GY + CHANNELS * CH_H + 5
    if prompt then
        text(4, y, prompt.label, _theme.prompt)
        local x = 4 + #prompt.label * BD.CHAR_W
        local shown, col = Utils:FieldView(prompt.field, 60)
        text(x, y, shown, _theme.text)
        if blinkT < BD.CURSOR_BLINK then
            local cx = x + col * BD.CHAR_W
            _video:DrawLine(vec2(cx, y), vec2(cx, y + BD.CHAR_H - 1), _theme.cursor)
        end
    end
    if message then
        text(4, prompt and y + 8 or y, message.text, _theme[message.kind])
    elseif not prompt then
        text(4, y, "Q-P A-L Z-C notes   1-5 mode   Del clear   Tab instrument   M mute   PgUp/PgDn BPM", _theme.dim)
        text(4, y + 9, "Ctrl: S save  O open  L new  D double  Left/Right length             Esc exit", _theme.dim)
    end
end

---------------------------------------------------------------------------

return RetroMixer
