---------------------------------------------------------------------------
-- AIClient.lua -- Client for any OpenAI-compatible chat API
--
-- Shared by the AI chat app and the "ask" command. Settings come from the
-- file ai.cfg in the root folder, one key=value per line:
--   apikey=gsk_xxx                         (free key: console.groq.com)
--   model=llama-3.3-70b-versatile          (optional)
--   url=https://.../v1/chat/completions    (optional)
--   system=You are ...                     (optional, for the chat app)
-- The key is a secret: never print it nor log it.
--
-- Messages are { role, content } with content in UTF-8.
---------------------------------------------------------------------------

AIClient = {}

local MAX_TOKENS = 1024

local DEFAULTS = {
    model = "llama-3.3-70b-versatile",
    url   = "https://api.groq.com/openai/v1/chat/completions",
}

-- Reads ai.cfg. Returns { apikey, model, url, system }; apikey may be nil.
function AIClient:Config()
    local cfg = { model = DEFAULTS.model, url = DEFAULTS.url }
    local node = VFS:FindChild(VFS:GetRoot(), "ai.cfg")
    for line in ((node and node.data or "") .. "\n"):gmatch("([^\n]*)\n") do
        local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
        if k and v ~= "" then cfg[k:lower()] = v end
    end
    if cfg.system then cfg.system = Utils:ToUTF8((cfg.system:gsub("\\n", "\n"))) end
    return cfg
end

local function errorText(err, status, body)
    if status == 401 then return "HTTP 401: invalid API key" end
    if status == 429 then return "HTTP 429: rate limit, try again later" end
    local data = Json:Decode(body)
    local info = type(data) == "table" and data.error
    local msg = type(info) == "table" and info.message or type(info) == "string" and info
    return msg and (err .. ": " .. Utils:FixEncoding(tostring(msg))) or err
end

-- Sends the conversation. cb(text, err): text in UTF-8, err ready to show.
-- Returns the request handle for Net:Cancel.
function AIClient:Chat(system, messages, cb)
    local cfg = self:Config()
    if not cfg.apikey then
        cb(nil, "No API key. Create ~/ai.cfg with the line apikey=...")
        return nil
    end
    local parts = {}
    if system and system ~= "" then
        table.insert(parts, '{"role":"system","content":' .. Json:Quote(system) .. "}")
    end
    for _, m in ipairs(messages) do
        table.insert(parts, '{"role":' .. Json:Quote(m.role) .. ',"content":' .. Json:Quote(m.content) .. "}")
    end
    local body = '{"model":' .. Json:Quote(cfg.model) .. ',"messages":[' .. table.concat(parts, ",")
        .. '],"max_tokens":' .. MAX_TOKENS .. "}"

    return Net:Post(cfg.url, { Authorization = "Bearer " .. cfg.apikey }, body,
        function(text, err, status, errBody)
            if err then cb(nil, errorText(err, status, errBody)); return end
            local data, why = Json:Decode(text)
            local choice = type(data) == "table" and type(data.choices) == "table" and data.choices[1]
            local content = choice and choice.message and choice.message.content
            if type(content) ~= "string" then
                cb(nil, "Unexpected answer: " .. (why or "no text in it"))
                return
            end
            cb(content)
        end)
end

-- Plain text in font glyphs, ready to draw
function AIClient:ToScreen(s)
    s = s:gsub("%*%*(.-)%*%*", "%1"):gsub("`+", "")
    s = ("\n" .. s):gsub("\n#+%s*", "\n"):gsub("\n(%s*)%*%s+", "\n%1- "):sub(2)
    return Utils:FixEncoding(s)
end

---------------------------------------------------------------------------

return AIClient
