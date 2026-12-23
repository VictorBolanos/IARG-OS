---------------------------------------------------------------------------
-- Utils.lua -- Shared utilities for IARG-OS
-- Centralized character input handling and text processing
---------------------------------------------------------------------------

-- BD is global loaded by IARG-OS.lua

Utils = {}

---------------------------------------------------------------------------
-- Keyboard: InputName -> printable character
--
-- Always returns ONE byte (or nil), so every text field can move its cursor
-- byte by byte. The font has no accented letters: only the glyphs ñ Ñ ¿ ¡,
-- at the custom bytes 127-130.
--
-- Three layouts (command "keys"):
--   mix  the historical IARG-OS one: US names unshifted, Spanish digits row
--   es   Spanish keyboard, by physical key
--   us   US keyboard
-- Each entry is { plain, shift, altgr }.
---------------------------------------------------------------------------

local GLYPH_n, GLYPH_N, GLYPH_QUESTION, GLYPH_EXCLAIM = "\127", "\128", "\129", "\130"

local SPANISH_DIGITS = {
    Alpha1 = {"1", "!", "|"},  Alpha2 = {"2", '"', "@"},  Alpha3 = {"3", "#", "#"},
    Alpha4 = {"4", "$", "~"},  Alpha5 = {"5", "%"},       Alpha6 = {"6", "&", "^"},
    Alpha7 = {"7", "/", "{"},  Alpha8 = {"8", "(", "["},  Alpha9 = {"9", ")", "]"},
    Alpha0 = {"0", "=", "}"},
}

local LAYOUTS = {
    mix = {
        Minus        = {"-", "_"},           Equals       = {"=", "+", "*"},
        LeftBracket  = {"[", "{"},           RightBracket = {"]", "}"},
        Semicolon    = {";", ":"},           Quote        = {"'", "@", "`"},
        Comma        = {",", ";", "<"},      Period       = {".", ":", ">"},
        Slash        = {"/", "?", GLYPH_QUESTION},
        Backslash    = {"\\", "|", GLYPH_EXCLAIM},
        BackQuote    = {GLYPH_n, GLYPH_N, "~"},
    },
    es = {
        Minus        = {"-", "_"},           Equals       = {"+", "*", "]"},
        LeftBracket  = {"'", "?"},           RightBracket = {GLYPH_EXCLAIM, GLYPH_QUESTION},
        Semicolon    = {"`", "^", "["},      Quote        = {"'", '"', "{"},
        Comma        = {",", ";"},           Period       = {".", ":"},
        Slash        = {"c", "C", "}"},      Backslash    = {"\\", "|", "\\"},
        BackQuote    = {GLYPH_n, GLYPH_N},   Less         = {"<", ">"},
    },
    us = {
        Alpha1 = {"1", "!", GLYPH_EXCLAIM},  Alpha2 = {"2", "@"},  Alpha3 = {"3", "#"},
        Alpha4 = {"4", "$"},                 Alpha5 = {"5", "%"},  Alpha6 = {"6", "^"},
        Alpha7 = {"7", "&"},                 Alpha8 = {"8", "*"},  Alpha9 = {"9", "("},
        Alpha0 = {"0", ")"},
        Minus        = {"-", "_"},           Equals       = {"=", "+"},
        LeftBracket  = {"[", "{"},           RightBracket = {"]", "}"},
        Semicolon    = {";", ":"},           Quote        = {"'", '"'},
        Comma        = {",", "<"},           Period       = {".", ">"},
        Slash        = {"/", "?", GLYPH_QUESTION},
        Backslash    = {"\\", "|"},          BackQuote    = {"`", "~"},
    },
}
for key, chars in pairs(SPANISH_DIGITS) do
    LAYOUTS.mix[key] = chars
    LAYOUTS.es[key]  = chars
end

-- Keys that mean one symbol whatever the layout is
local DIRECT = {
    Space = " ", Exclaim = "!", DoubleQuote = '"', Hash = "#", Dollar = "$", Percent = "%",
    Ampersand = "&", LeftParen = "(", RightParen = ")", Asterisk = "*", Plus = "+",
    Colon = ":", Less = "<", Greater = ">", Question = "?", At = "@", Caret = "^",
    Underscore = "_", LeftCurlyBracket = "{", Pipe = "|", RightCurlyBracket = "}", Tilde = "~",
    KeypadPeriod = ".", KeypadDivide = "/", KeypadMultiply = "*", KeypadMinus = "-",
    KeypadPlus = "+", KeypadEquals = "=",
}

local _layoutName = "mix"
local _altGr      = false   -- AltGr held, kept up to date by IARG-OS.lua

function Utils:SetAltGr(held) _altGr = held and true or false end
function Utils:GetLayout()    return _layoutName end

function Utils:SetLayout(name)
    if not LAYOUTS[name] then return false end
    _layoutName = name
    return true
end

function Utils:InputToChar(name, shift)
    if #name == 1 and name:match("%u") then
        return shift and name or name:lower()
    end
    local pad = name:match("^Keypad(%d)$")
    if pad then return pad end
    local keys = LAYOUTS[_layoutName][name]
    if keys then
        if _altGr then return keys[3] end
        return shift and keys[2] or keys[1]
    end
    return DIRECT[name]
end

---------------------------------------------------------------------------
-- Single-line text field, shared by every prompt of the OS.
-- field = { text = "", cursor = 0 }. Returns true if the key was used.

function Utils:EditField(field, name, shift, ctrl, maxLen)
    local text, cur = field.text, field.cursor
    if name == "LeftArrow" then
        cur = math.max(0, cur - 1)
        if ctrl then
            while cur > 0 and not (text:sub(cur, cur) == " " and text:sub(cur + 1, cur + 1) ~= " ") do
                cur = cur - 1
            end
        end
    elseif name == "RightArrow" then
        cur = math.min(#text, cur + 1)
        if ctrl then
            while cur < #text and not (text:sub(cur, cur) == " " and text:sub(cur + 1, cur + 1) ~= " ") do
                cur = cur + 1
            end
        end
    elseif name == "Home" then
        cur = 0
    elseif name == "End" then
        cur = #text
    elseif name == "Backspace" then
        if cur > 0 then
            text = text:sub(1, cur - 1) .. text:sub(cur + 1)
            cur = cur - 1
        end
    elseif name == "Delete" then
        text = text:sub(1, cur) .. text:sub(cur + 2)
    elseif ctrl and name == "U" then
        text = text:sub(cur + 1)
        cur = 0
    elseif ctrl then
        return false
    else
        local ch = self:InputToChar(name, shift)
        if not ch then return false end
        if #text < maxLen then
            text = text:sub(1, cur) .. ch .. text:sub(cur + 1)
            cur = cur + 1
        end
    end
    field.text, field.cursor = text, cur
    return true
end

-- Part of the field that fits in width columns, and the cursor column in it
function Utils:FieldView(field, width)
    local first = math.max(0, field.cursor - width + 1)
    return field.text:sub(first + 1, first + width), field.cursor - first
end

---------------------------------------------------------------------------
-- Calculate sprite coordinates for special characters
-- Standard ASCII: col = char % 32, row = math.floor(char / 32)
-- Special chars (127-130): custom mapping

function Utils:GetSpriteCoords(ch)
    local byteVal = ch:byte()
    
    -- Special Spanish characters (bytes above 126)
    if byteVal == 127 then  -- ñ (row3col31)
        return 31, 3
    elseif byteVal == 128 then  -- Ñ (row4col0)
        return 0, 4
    elseif byteVal == 129 then  -- ¿ (row4col1)
        return 1, 4
    elseif byteVal == 130 then  -- ¡ (row4col3)
        return 3, 4
    else
        -- Standard ASCII calculation (bytes 0-126)
        return byteVal % 32, math.floor(byteVal / 32)
    end
end

---------------------------------------------------------------------------
-- Convert UTF-8 special chars to custom font sprite bytes
-- Sprite positions: ñ=row3col31 (char 127) Ñ=row4col0 (char 128) ¿=row4col1 (char 129) ¡=row4col3 (char 130)

local UTF8_MAP = {
    -- Glyphs that exist in the font (bytes 127-130)
    {"\195\177", "\127"},  -- ñ
    {"\195\145", "\128"},  -- Ñ
    {"\194\191", "\129"},  -- ¿
    {"\194\161", "\130"},  -- ¡
    -- Accented letters -> base letter
    {"\195\161", "a"}, {"\195\160", "a"}, {"\195\162", "a"}, {"\195\164", "a"},
    {"\195\169", "e"}, {"\195\168", "e"}, {"\195\170", "e"}, {"\195\171", "e"},
    {"\195\173", "i"}, {"\195\172", "i"}, {"\195\174", "i"}, {"\195\175", "i"},
    {"\195\179", "o"}, {"\195\178", "o"}, {"\195\180", "o"}, {"\195\182", "o"},
    {"\195\186", "u"}, {"\195\185", "u"}, {"\195\187", "u"}, {"\195\188", "u"},
    {"\195\129", "A"}, {"\195\128", "A"}, {"\195\137", "E"}, {"\195\136", "E"},
    {"\195\141", "I"}, {"\195\140", "I"}, {"\195\147", "O"}, {"\195\146", "O"},
    {"\195\154", "U"}, {"\195\153", "U"}, {"\195\156", "U"},
    {"\195\167", "c"}, {"\195\135", "C"},
    -- Typographic punctuation -> ASCII
    {"\226\128\152", "'"}, {"\226\128\153", "'"},
    {"\226\128\156", '"'}, {"\226\128\157", '"'},
    {"\226\128\147", "-"}, {"\226\128\148", "-"},
    {"\226\128\166", "..."}, {"\194\160", " "},
}

function Utils:FixEncoding(s)
    if not s:find("[\194-\244]") then return s end   -- plain ASCII or font bytes
    for _, pair in ipairs(UTF8_MAP) do
        s = s:gsub(pair[1], pair[2])
    end
    -- Any other multi-byte UTF-8 sequence (emoji, symbols...) has no glyph
    s = s:gsub("[\240-\244][\128-\191][\128-\191][\128-\191]", "?")
    s = s:gsub("[\224-\239][\128-\191][\128-\191]", "?")
    s = s:gsub("[\194-\223][\128-\191]", "?")
    return s
end

-- Inverse of the font glyph bytes: turns the custom bytes 127-130 back into
-- UTF-8 so text typed on the gadget can be sent to web APIs.
function Utils:ToUTF8(s)
    if not s:find("[\127-\130]") then return s end
    local map = { [127] = "\195\177", [128] = "\195\145", [129] = "\194\191", [130] = "\194\161" }
    local out, i = {}, 1
    while i <= #s do
        local b = s:byte(i)
        -- Real UTF-8 sequences are copied whole: their continuation bytes
        -- can be 128-130 too and must not be taken for glyphs
        local len = b >= 240 and 4 or b >= 224 and 3 or b >= 194 and 2 or 1
        table.insert(out, len == 1 and map[b] or s:sub(i, i + len - 1))
        i = i + len
    end
    return table.concat(out)
end

---------------------------------------------------------------------------
-- Text wrapping utility for text display
---------------------------------------------------------------------------

function Utils:WrapText(txt, maxW)
    local out = {}
    for para in (txt.."\n"):gmatch("([^\n]*)\n") do
        if not para:find("%S") then
            table.insert(out, "")
        else
            -- Keep the indentation of the first line of the paragraph
            local cur, indent = "", para:match("^%s*")
            if #indent >= maxW then indent = "" end
            para = para:sub(#indent + 1)
            for word in para:gmatch("%S+") do
                local test = #cur>0 and (cur.." "..word) or (indent..word)
                indent = ""
                if #test > maxW then
                    if #cur>0 then table.insert(out,cur); cur=word end
                    if #word>maxW or #cur==0 then
                        while #word>maxW do
                            table.insert(out,word:sub(1,maxW))
                            word=word:sub(maxW+1)
                        end
                        cur=word
                    end
                else cur=test end
            end
            if #cur>0 then table.insert(out,cur) end
        end
    end
    return #out>0 and out or {""}
end

---------------------------------------------------------------------------
-- DrawSprite-based text print (single line, uses custom font)
-- Used by CLI, TextPad, AIChat, Topbar via their local tp wrappers

local _plainFont            -- same glyphs without the dark outline
local _plainAlways = false  -- light theme: the outline would blur dark letters

function Utils:SetPlainFont(font) _plainFont = font end
function Utils:SetPlainAlways(on) _plainAlways = on end

-- plain = dark text on a bright box, drawn without outline
function Utils:DrawText(video, font, x, y, txt, col, plain)
    if (plain or _plainAlways) and _plainFont then font = _plainFont end
    if not font or not video then return end
    for i = 1, #txt do
        local b = txt:byte(i)
        if b ~= 32 then
            local sx, sy = b % 32, math.floor(b / 32)
            if b >= 127 then sx, sy = self:GetSpriteCoords(txt:sub(i, i)) end
            video:DrawSprite(vec2(x + (i-1)*BD.CHAR_W, y), font, sx, sy, col, color.clear)
        end
    end
end

-- Same, centered in the box that starts at x and is w pixels wide
function Utils:DrawCentered(video, font, x, w, y, txt, col, plain)
    self:DrawText(video, font, x + math.floor((w - #txt * BD.CHAR_W) / 2), y, txt, col, plain)
end

-- Box with a title and centered lines, used by dialogs and game overlays
function Utils:DrawDialog(video, font, theme, title, lines, accent)
    local cols = #title
    for _, ln in ipairs(lines) do cols = math.max(cols, #ln) end
    local w = cols * BD.CHAR_W + 16
    local h = (#lines + 1) * (BD.CHAR_H + 2) + 12
    local x = math.floor((BD.SW - w) / 2)
    local y = BD.CONTENT_Y + math.floor((BD.CONTENT_H - h) / 2)
    video:FillRect(vec2(x, y), vec2(x + w - 1, y + h - 1), theme.bg)
    video:DrawRect(vec2(x, y), vec2(x + w - 1, y + h - 1), accent or theme.prompt)
    self:DrawCentered(video, font, x, w, y + 5, title, accent or theme.prompt)
    for i, ln in ipairs(lines) do
        self:DrawCentered(video, font, x, w, y + 8 + i * (BD.CHAR_H + 2), ln, theme.text)
    end
end

-- Lays out short texts in columns, like ls does. Returns a multiline string.
function Utils:Columns(items, width)
    local colW = 0
    for _, it in ipairs(items) do colW = math.max(colW, #it + 2) end
    local perRow = math.max(1, math.floor(width / colW))
    local rows = math.ceil(#items / perRow)
    local out = {}
    for r = 1, rows do
        local line = ""
        for c = 0, perRow - 1 do
            local it = items[c * rows + r]
            if it then line = line .. string.rep(" ", c * colW - #line) .. it end
        end
        table.insert(out, line)
    end
    return table.concat(out, "\n")
end

---------------------------------------------------------------------------

return Utils
