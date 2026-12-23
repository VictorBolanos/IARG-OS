---------------------------------------------------------------------------
-- SoundSystem.lua -- Audio system for IARG-OS
--
-- Everything here plays on channel 0 (channels go from 0 to ChannelsCount-1);
-- RetroMixer uses channels 1-8 of the same chip.
--   SoundSystem:Init(audioChip)   pass gdt.AudioChip0 (may be nil)
--   SoundSystem:PlaySample(name)  ROM sample by name ("boot.wav")
--   SoundSystem:Sfx(name)         short synthesized effect, see EFFECTS
--   SoundSystem:Melody(text)      "C4 E4 G4:2 - C5", used by the "play" command
--   SoundSystem:StopAll()         silences every channel
---------------------------------------------------------------------------

SoundSystem = {}

local _chip    = nil    -- AudioChip0
local CHANNEL  = 0
local _volume  = 80     -- 0-100
local _sfxOn   = true

-- Notes as { midi, seconds }, played one after another with a synth preset
local EFFECTS = {
    success  = { "coin",      {72, .05}, {79, .09} },
    error    = { "synthBass", {45, .09}, {40, .14} },
    move     = { "pluck",     {72, .03} },
    rotate   = { "pluck",     {79, .03} },
    drop     = { "kick",      {40, .07} },
    line     = { "lead",      {72, .05}, {76, .05}, {79, .05}, {84, .10} },
    level    = { "lead",      {67, .07}, {72, .07}, {76, .07}, {84, .16} },
    eat      = { "coin",      {76, .06} },
    capture  = { "snare",     {72, .07} },
    check    = { "bell",      {81, .12}, {81, .12} },
    gameover = { "synthBass", {60, .12}, {55, .12}, {51, .12}, {48, .30} },
    win      = { "lead",      {60, .09}, {64, .09}, {67, .09}, {72, .09}, {76, .25} },
    click    = { "pluck",     {84, .02} },
}

function SoundSystem:Init(audioChip)
    _chip = audioChip
    if not _chip then
        log("SoundSystem: no AudioChip0 found")
        return false
    end
    self:SetVolume(_volume)
    return true
end

function SoundSystem:IsAvailable() return _chip ~= nil end

---------------------------------------------------------------------------
-- Playback. Every call is protected: sound must never break the OS.

function SoundSystem:PlaySample(name)
    if not _chip then return false end
    local ok = pcall(function()
        local sample = gdt.ROM.User.AudioSamples[name]
        assert(sample, "missing sample")
        _chip:SetChannelVolume(100, CHANNEL)
        _chip:SetChannelPitch(1, CHANNEL)
        _chip:Play(sample, CHANNEL)
    end)
    return ok
end

-- Plays { {midi, seconds}, ... } as one synth track. midi 0 is a rest.
local function playNotes(preset, notes, channel)
    if not _chip then return false end
    local track, t = { AudioSynth = preset, Loop = false, Notes = {} }, 0
    for _, n in ipairs(notes) do
        if n[1] > 0 then
            table.insert(track.Notes, { Time = t, Note = n[1], Duration = n[2] * 0.9 })
        end
        t = t + n[2]
    end
    local ok, err = pcall(function()
        _chip:SetChannelVolume(100, channel)
        _chip:SetChannelPitch(1, channel)
        _chip:PlaySynthTrack(track, channel)
    end)
    if not ok then log("SoundSystem: " .. tostring(err)) end
    return ok
end

function SoundSystem:Sfx(name)
    local e = EFFECTS[name]
    if not e or not _chip or not _sfxOn then return false end
    local notes = {}
    for i = 2, #e do notes[i - 1] = e[i] end
    return playNotes(e[1], notes, CHANNEL)
end

-- One note of a sequencer. track 1-8 maps to a channel of the chip.
-- instrument is a synth preset, or "sample" for the note samples of the ROM.
function SoundSystem:PlayNote(track, name, instrument, volume, octave, seconds)
    if not _chip then return false end
    local ok, err = pcall(function()
        local channel = 1 + (track - 1) % (_chip.ChannelsCount - 1)     -- channel 0 is for effects
        local sample = instrument == "sample" and gdt.ROM.User.AudioSamples[name .. ".wav"]
        _chip:Stop(channel)
        _chip:SetChannelVolume(volume, channel)
        if sample then
            _chip:SetChannelPitch(2 ^ octave, channel)
            _chip:Play(sample, channel)
        else
            _chip:SetChannelPitch(1, channel)
            local synth = audioSynth[instrument] or audioSynth.pluck
            _chip:PlaySynthNote(self:NoteToMidi(name) + 12 * octave, seconds, synth, channel)
        end
    end)
    if not ok then log("SoundSystem: " .. tostring(err)) end
    return ok
end

function SoundSystem:EffectNames()
    local names = {}
    for k in pairs(EFFECTS) do table.insert(names, k) end
    table.sort(names)
    return names
end

local SEMITONES = { C = 0, D = 2, E = 4, F = 5, G = 7, A = 9, B = 11 }

-- "C4", "F#5", "Bb3" -> MIDI number, or nil
function SoundSystem:NoteToMidi(name)
    local letter, acc, oct = name:upper():match("^([A-G])([#B]?)(%d)$")
    if not letter then return nil end
    local shift = acc == "#" and 1 or acc == "B" and -1 or 0
    return 12 * (tonumber(oct) + 1) + SEMITONES[letter] + shift
end

-- Notes separated by spaces, "-" is a rest and ":2" the length in beats.
-- Returns true, or false plus the token that is wrong.
function SoundSystem:Melody(text, bpm, preset)
    local beat, notes = 60 / (bpm or 180), {}
    for token in text:gmatch("%S+") do
        local name, beats = token:match("^([^:]+):([%d%.]+)$")
        name = name or token
        local midi = name == "-" and 0 or self:NoteToMidi(name)
        if not midi then return false, token end
        table.insert(notes, { midi, beat * (tonumber(beats) or 1) })
    end
    return playNotes(preset or "lead", notes, CHANNEL)
end

function SoundSystem:StopAll()
    if not _chip then return end
    pcall(function()
        for ch = 0, _chip.ChannelsCount - 1 do _chip:Stop(ch) end
    end)
end

---------------------------------------------------------------------------
-- Settings

function SoundSystem:SetVolume(vol)
    _volume = math.max(0, math.min(100, math.floor(vol)))
    if _chip then _chip.Volume = _volume end
end

function SoundSystem:GetVolume()   return _volume end
function SoundSystem:SetSfx(on)    _sfxOn = on and true or false end
function SoundSystem:IsSfxOn()     return _sfxOn end

---------------------------------------------------------------------------

return SoundSystem
