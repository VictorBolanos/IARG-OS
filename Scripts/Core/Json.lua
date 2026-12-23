---------------------------------------------------------------------------
-- Json.lua -- Minimal JSON encoder/decoder for the network features
--
--   Json:Decode(text)  -> value, or nil plus the reason (null becomes nil)
--   Json:Quote(text)   -> JSON string literal
---------------------------------------------------------------------------

Json = {}

function Json:Quote(s)
    s = s:gsub('[%c"\\]', function(c)
        if c == '"' or c == "\\" then return "\\" .. c end
        if c == "\n" then return "\\n" end
        return string.format("\\u%04x", c:byte())
    end)
    return '"' .. s .. '"'
end

-- Encode a Unicode code point as UTF-8
local function utf8char(cp)
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
    end
    if cp < 0x10000 then
        return string.char(0xE0 + math.floor(cp / 0x1000),
            0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
    end
    return string.char(0xF0 + math.floor(cp / 0x40000),
        0x80 + math.floor(cp / 0x1000) % 0x40,
        0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local ESCAPES = { n = "\n", t = "\t", r = "\r", b = "", f = "" }

-- Reads the string whose opening quote is at q. Returns text, next index.
local function readString(txt, q)
    local out, i = {}, q + 1
    while true do
        local j = txt:find('["\\]', i)
        if not j then error("unclosed string", 0) end
        table.insert(out, txt:sub(i, j - 1))
        if txt:sub(j, j) == '"' then return table.concat(out), j + 1 end
        local e = txt:sub(j + 1, j + 1)
        i = j + 2
        if e == "u" then
            local cp = tonumber(txt:sub(i, i + 3), 16)
            i = i + 4
            if cp and cp >= 0xD800 and cp <= 0xDBFF and txt:sub(i, i + 1) == "\\u" then
                local lo = tonumber(txt:sub(i + 2, i + 5), 16)
                if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                    cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                    i = i + 6
                end
            end
            if cp then table.insert(out, utf8char(cp)) end
        else
            table.insert(out, ESCAPES[e] or e)
        end
    end
end

local LITERALS = { ["true"] = true, ["false"] = false }

local readValue

local function skip(txt, i)
    return txt:find("%S", i) or error("unexpected end", 0)
end

-- Reads "[a, b]" or "{"k": v}" starting at i
local function readContainer(txt, i, isObject)
    local out, close = {}, isObject and "}" or "]"
    i = skip(txt, i + 1)
    if txt:sub(i, i) == close then return out, i + 1 end
    while true do
        local key, value
        if isObject then
            if txt:sub(i, i) ~= '"' then error("key expected at " .. i, 0) end
            key, i = readString(txt, i)
            i = skip(txt, i)
            if txt:sub(i, i) ~= ":" then error("':' expected at " .. i, 0) end
            i = skip(txt, i + 1)
        end
        value, i = readValue(txt, i)
        if isObject then out[key] = value else table.insert(out, value) end
        i = skip(txt, i)
        local c = txt:sub(i, i)
        if c == close then return out, i + 1 end
        if c ~= "," then error("',' expected at " .. i, 0) end
        i = skip(txt, i + 1)
    end
end

readValue = function(txt, i)
    local c = txt:sub(i, i)
    if c == '"' then return readString(txt, i) end
    if c == "{" or c == "[" then return readContainer(txt, i, c == "{") end
    local word = txt:match("^[%w%+%-%.]+", i)
    if not word then error("unexpected character at " .. i, 0) end
    i = i + #word
    if word == "null" then return nil, i end
    if LITERALS[word] ~= nil then return LITERALS[word], i end
    return tonumber(word) or error("bad value: " .. word, 0), i
end

function Json:Decode(txt)
    if not txt or not txt:find("%S") then return nil, "empty response" end
    local ok, value = pcall(function() return (readValue(txt, skip(txt, 1))) end)
    if not ok then return nil, tostring(value) end
    return value
end

---------------------------------------------------------------------------

return Json
