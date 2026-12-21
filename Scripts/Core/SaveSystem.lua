---------------------------------------------------------------------------
-- SaveSystem.lua -- FlashMemory persistence
--
-- The whole state lives in one table on FlashMemory0:
--   { version = BD.SAVE_VERSION, config = {...}, vfs = {...}, highScores = {...} }
-- Every Save rewrites that table, so fields not owned by the VFS/config
-- (high scores) are cached here and written back each time.
---------------------------------------------------------------------------

-- BD, VFS are globals loaded by IARG-OS.lua
SaveSystem = {}
local flash = nil
local _highScores = nil   -- cached copy, nil = not read yet

function SaveSystem:Init(f) flash=f end
function SaveSystem:HasData() return flash~=nil and flash.Usage>0 end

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

local function readFlash()
    if not flash or flash.Usage == 0 then return nil end
    local ok, data = pcall(function() return flash:Load() end)
    if ok and type(data) == "table" and data.version == BD.SAVE_VERSION then
        return data
    end
    return nil
end

function SaveSystem:Save(config)
    if not flash then return false end
    if _highScores == nil then
        local data = readFlash()
        _highScores = data and data.highScores or {}
    end
    return flash:Save({
        version    = BD.SAVE_VERSION,
        config     = plainConfig(config),
        vfs        = VFS:Serialize(),
        highScores = _highScores,
    })
end

function SaveSystem:Load()
    local data = readFlash()
    if not data then VFS:Init(); return nil end
    VFS:Deserialize(data.vfs)
    _highScores = data.highScores or {}
    return data.config
end

function SaveSystem:SaveHighScores(highScores)
    _highScores = highScores or {}
    return self:Save(OSConfig)
end

function SaveSystem:LoadHighScores()
    if _highScores == nil then
        local data = readFlash()
        _highScores = data and data.highScores or {}
    end
    return _highScores
end

---------------------------------------------------------------------------

return SaveSystem
