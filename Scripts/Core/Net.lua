---------------------------------------------------------------------------
-- Net.lua -- HTTP requests over Wifi0 with callbacks and a timeout
--
--   Net:Get(url, cb)                     cb(text, err, status)
--   Net:Post(url, headers, body, cb)     text is nil when err is set
-- Both return a handle for Net:Cancel. IARG-OS.lua forwards the
-- WifiWebResponseEvent (EventChannel2) and calls Update every tick.
---------------------------------------------------------------------------

Net = {}

local TIMEOUT = 40      -- seconds

local _wifi    = nil
local _pending = {}     -- handle -> { cb, left }

function Net:Init(wifi)
    _wifi = wifi
    _pending = {}
end

-- Reason why the network cannot be used, or nil
function Net:Problem()
    if not _wifi then return "no Wifi0 module" end
    if _wifi.AccessDenied then return "network permission denied by the player" end
    return nil
end

local function start(cb, send)
    local problem = Net:Problem()
    if problem then cb(nil, problem); return nil end
    local ok, handle = pcall(send)
    if not ok or handle == nil then
        cb(nil, "request failed: " .. tostring(handle))
        return nil
    end
    _pending[handle] = { cb = cb, left = TIMEOUT }
    return handle
end

function Net:Get(url, cb)
    return start(cb, function() return _wifi:WebGet(url) end)
end

function Net:Post(url, headers, body, cb)
    return start(cb, function()
        return _wifi:WebCustomRequest(url, "POST", headers, "application/json", body)
    end)
end

function Net:Cancel(handle)
    if not handle or not _pending[handle] then return end
    _pending[handle] = nil
    pcall(function() _wifi:WebAbort(handle) end)
end

function Net:IsBusy() return next(_pending) ~= nil end

function Net:HandleEvent(event)
    local req = _pending[event.RequestHandle]
    if not req then return end      -- cancelled or timed out
    _pending[event.RequestHandle] = nil
    local status = event.ResponseCode
    if event.IsError and not (status and status >= 400) then
        req.cb(nil, "network error: " .. tostring(event.ErrorMessage or "unknown"), status)
    elseif status and status >= 400 then
        -- The body usually explains the problem, so it is passed as 4th value
        req.cb(nil, "HTTP " .. status, status, event.Text)
    else
        req.cb(event.Text or "", nil, status)
    end
end

function Net:Update(dt)
    local late = {}
    for handle, req in pairs(_pending) do
        req.left = req.left - dt
        if req.left <= 0 then table.insert(late, handle) end
    end
    for _, handle in ipairs(late) do
        local req = _pending[handle]
        self:Cancel(handle)
        req.cb(nil, "no answer after " .. TIMEOUT .. " seconds")
    end
end

-- Percent-encodes text for a URL. text uses the font glyph bytes.
function Net:Escape(text)
    return (Utils:ToUTF8(text):gsub("[^%w%-%._~]", function(c)
        return string.format("%%%02X", c:byte())
    end))
end

---------------------------------------------------------------------------

return Net
