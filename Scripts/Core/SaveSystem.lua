---------------------------------------------------------------------------
-- SaveSystem.lua -- FlashMemory persistence
--
-- The whole state lives in one table on FlashMemory0:
--   { version = BD.SAVE_VERSION, config = {...}, vfs = {...},
--     highScores = {...}, scores = { snake = {...}, ... } }
-- Every Save rewrites that table, so fields not owned by the VFS/config
-- (scores) are cached here and written back each time.
-- highScores is the Tetris list (its original place); other games use scores.
---------------------------------------------------------------------------

-- BD, VFS are globals loaded by IARG-OS.lua
SaveSystem = {}

local MAX_SCORES = 10

local flash       = nil
local _highScores = {}
local _scores     = {}
local _error      = nil     -- text of the last problem, nil if all is well
local _locked     = false   -- true if the flash has data we could not read

function SaveSystem:Init(f)
    flash = f
    _highScores, _scores = {}, {}
    _error, _locked = nil, false
end

-- Only plain values can be stored in the FlashMemory
local function plainConfig(config)
    local out = {}
    for k, v in pairs(config or {}) do
        local t = type(v)
        if t == "string" or t == "number" or t == "boolean" then out[k] = v end
    end
    out.username = out.username or "user"
    out.theme    = out.theme or 0
    return out
end

-- Returns true, or false if nothing was written (see LastError)
function SaveSystem:Save(config)
    if not flash then _error = "no FlashMemory0"; return false end
    if _locked then return false end   -- never overwrite data we could not read
    local ok, saved = pcall(function()
        return flash:Save({
            version    = BD.SAVE_VERSION,
            config     = plainConfig(config),
            vfs        = VFS:Serialize(),
            highScores = _highScores,
            scores     = _scores,
        })
    end)
    if not ok then
        _error = "flash error: " .. tostring(saved)
    elseif not saved then
        _error = "FlashMemory full"
    else
        _error = nil
    end
    return _error == nil
end

-- Loads the VFS and the scores. Returns the config, or nil on a new or
-- unreadable flash. Any version with a file list is accepted.
function SaveSystem:Load()
    VFS:Init()
    if not flash or flash.Usage == 0 then return nil end
    local ok, data = pcall(function() return flash:Load() end)
    if not ok or type(data) ~= "table" or (data.version and type(data.vfs) ~= "table") then
        _locked = true
        _error = "the FlashMemory has data that cannot be read"
        log("SaveSystem: " .. _error .. ": " .. tostring(data))
        return nil
    end
    VFS:Deserialize(data.vfs)
    if type(data.highScores) == "table" then _highScores = data.highScores end
    if type(data.scores) == "table" then _scores = data.scores end
    return type(data.config) == "table" and data.config or nil
end

function SaveSystem:LastError() return _error end
function SaveSystem:IsLocked()  return _locked end

-- Used and total bytes, or nil without a flash
function SaveSystem:Usage()
    if not flash then return nil end
    return flash.Usage, flash.Size
end

-- Forgets everything and allows writing again (command "format")
function SaveSystem:Wipe()
    _highScores, _scores = {}, {}
    _error, _locked = nil, false
    VFS:Init()
end

---------------------------------------------------------------------------
-- Scores: lists of { score, date, ... } sorted from best to worst

function SaveSystem:GetScores(game)
    if game == "tetris" then return _highScores end
    _scores[game] = _scores[game] or {}
    return _scores[game]
end

-- Adds a result with extra fields (lines, level...). Returns its position in
-- the table, or nil if it did not make it.
function SaveSystem:AddScore(game, score, extra)
    if score <= 0 then return nil end
    local list = self:GetScores(game)
    local entry = { score = score, date = "----------" }
    for k, v in pairs(extra or {}) do entry[k] = v end
    pcall(function()
        local dt = gdt.RealityChip:GetDateTime()
        entry.date = string.format("%04d-%02d-%02d", dt.year, dt.month, dt.day)
    end)
    local pos = #list + 1
    while pos > 1 and list[pos - 1].score < score do pos = pos - 1 end
    if pos > MAX_SCORES then return nil end
    table.insert(list, pos, entry)
    while #list > MAX_SCORES do table.remove(list) end
    self:Save(OSConfig)
    return pos
end

---------------------------------------------------------------------------

return SaveSystem
