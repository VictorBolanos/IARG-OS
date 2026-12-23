---------------------------------------------------------------------------
-- Expr.lua -- Math expression evaluator (calculator app and "calc" command)
--
--   Expr:Eval("2+3*(4-1)^2")  -> 29, or nil plus the reason
--   Expr:Format(value)        -> short text for a number
-- Operators + - * / ^ and %, which is a percentage at the end of a term
-- (50% = 0.5) and the remainder between two values (7 % 3 = 1). Angles are
-- in degrees. "ans" is the last result.
---------------------------------------------------------------------------

Expr = {}

local _ans = 0

local CONSTANTS = { pi = math.pi, e = math.exp(1) }

local FUNCTIONS = {
    sqrt = math.sqrt, abs = math.abs, exp = math.exp, ln = math.log,
    log = function(x) return math.log(x) / math.log(10) end,
    sin = function(x) return math.sin(math.rad(x)) end,
    cos = function(x) return math.cos(math.rad(x)) end,
    tan = function(x) return math.tan(math.rad(x)) end,
    asin = function(x) return math.deg(math.asin(x)) end,
    acos = function(x) return math.deg(math.acos(x)) end,
    atan = function(x) return math.deg(math.atan(x)) end,
    floor = math.floor, ceil = math.ceil,
    round = function(x) return math.floor(x + 0.5) end,
}

local _src, _pos

local function peek()
    _pos = _src:find("%S", _pos) or #_src + 1
    return _src:sub(_pos, _pos)
end

local function accept(c)
    if peek() ~= c then return false end
    _pos = _pos + 1
    return true
end

local parseSum

local function parseAtom()
    local c = peek()
    if c == "" then error("incomplete expression", 0) end
    if accept("(") then
        local v = parseSum()
        accept(")")     -- a missing closing bracket at the end is fine
        return v
    end
    local hex = _src:match("^0[xX]%x+", _pos)
    if hex then
        _pos = _pos + #hex
        return tonumber(hex)
    end
    local num = _src:match("^%d*%.?%d*", _pos)
    if num:find("%d") then
        _pos = _pos + #num
        local exp = _src:match("^[eE][%+%-]?%d+", _pos)
        if exp then
            num = num .. exp
            _pos = _pos + #exp
        end
        return tonumber(num) or error("bad number: " .. num, 0)
    end
    local word = _src:match("^%a+", _pos)
    if not word then error("unexpected '" .. c .. "'", 0) end
    _pos = _pos + #word
    word = word:lower()
    if word == "ans" then return _ans end
    if CONSTANTS[word] then return CONSTANTS[word] end
    local fn = FUNCTIONS[word]
    if not fn then error("unknown name: " .. word, 0) end
    if peek() ~= "(" then error(word .. " needs brackets: " .. word .. "(x)", 0) end
    return fn(parseAtom())
end

local parseUnary

local function parsePower()
    local base = parseAtom()
    while peek() == "%" do
        -- Postfix percentage, unless a value follows (remainder)
        local after = _src:match("^%s*(.)", _pos + 1)
        if after and after:find("[%w%.%(]") then break end
        _pos = _pos + 1
        base = base / 100
    end
    if accept("^") then return base ^ parseUnary() end
    return base
end

parseUnary = function()
    if accept("-") then return -parseUnary() end
    if accept("+") then return parseUnary() end
    return parsePower()
end

local function parseProduct()
    local v = parseUnary()
    while true do
        if accept("*") then v = v * parseUnary()
        elseif accept("/") then
            local d = parseUnary()
            if d == 0 then error("division by zero", 0) end
            v = v / d
        elseif accept("%") then
            local d = parseUnary()
            if d == 0 then error("division by zero", 0) end
            v = v % d
        elseif peek():find("[%a%(]") then
            v = v * parsePower()        -- 2pi, 3(4+1)
        else return v end
    end
end

parseSum = function()
    local v = parseProduct()
    while true do
        if accept("+") then v = v + parseProduct()
        elseif accept("-") then v = v - parseProduct()
        else return v end
    end
end

function Expr:Eval(text)
    _src, _pos = text, 1
    local ok, v = pcall(function()
        local r = parseSum()
        if peek() ~= "" then error("unexpected '" .. peek() .. "'", 0) end
        return r
    end)
    if not ok then return nil, tostring(v) end
    if v ~= v then return nil, "undefined result" end
    if v == math.huge or v == -math.huge then return nil, "result too big" end
    _ans = v
    return v
end

function Expr:Format(v)
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%.0f", v) end
    return string.format("%.10g", v)
end

---------------------------------------------------------------------------

return Expr
