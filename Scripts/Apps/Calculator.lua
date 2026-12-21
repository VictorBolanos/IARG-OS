---------------------------------------------------------------------------
-- Calculator.lua -- Professional Retro Calculator for IARG-OS
--
-- Layout: 4x5 button grid + history panel
-- Usage: run calc
-- Controls:
--   Arrow Keys  - Navigate button grid
--   Enter       - Press selected button
--   Ctrl+C      - Clear calculation
--   Escape      - Exit calculator
--   Numpad      - Direct input
---------------------------------------------------------------------------

-- No requires -- BD, VFS are globals

Calculator = {}

local _video    = nil
local _font     = nil
local _theme    = nil
local _onClose  = nil

-- Calculator state
local calcState = {
    display = "0",
    previousValue = 0,
    operation = nil,
    isNewNumber = true,
    memory = 0,
    history = {},
    maxHistory = 10,
    cursorX = 1,
    cursorY = 1
}

-- Professional layout: Left grid (4x5) + Right history panel
local buttons = {
    {"C", "CE", "", "/"},
    {"7", "8", "9", "*"},
    {"4", "5", "6", "-"},
    {"1", "2", "3", "+"},
    {"0", ".", "+-", "="}
}

-- Layout dimensions
local GRID_COLS = 4
local GRID_ROWS = 5
local BUTTON_WIDTH = 40
local BUTTON_HEIGHT = 25
local GRID_START_X = 10
local GRID_START_Y = 50
local GRID_WIDTH = GRID_COLS * BUTTON_WIDTH
local HISTORY_START_X = GRID_START_X + GRID_WIDTH + 20
local HISTORY_WIDTH = 140


---------------------------------------------------------------------------
-- Utility functions

local function getThemeColor(colorName)
    if not _theme then return Color(255, 255, 255) end
    
    local colors = {
        text = _theme.text or Color(255, 255, 255),
        dim = _theme.dim or Color(150, 150, 150),
        success = _theme.success or Color(100, 255, 100),
        error = _theme.error or Color(255, 100, 100),
        bg = _theme.bg or Color(0, 0, 0),
        button = _theme.prompt or Color(100, 150, 200),
        selected = _theme.success or Color(100, 255, 100)
    }
    
    return colors[colorName] or colors.text
end

local function tp(x, y, txt, col)
    if not _font or not _video then return end
    for i = 1, #txt do
        local ch = txt:sub(i, i)
        _video:DrawSprite(vec2(x + (i-1) * 6, y), _font,
            ch:byte()%32, math.floor(ch:byte()/32), col, color.clear)
    end
end

---------------------------------------------------------------------------
-- Calculator functions

local function addToHistory(operation)
    table.insert(calcState.history, operation)
    if #calcState.history > calcState.maxHistory then
        table.remove(calcState.history, 1)
    end
end

local function formatNumber(num)
    if math.abs(num) >= 1000000 or (math.abs(num) < 0.001 and num ~= 0) then
        return string.format("%.6e", num)
    else
        local result = string.format("%.10f", num)
        result = result:gsub("0*$", "")
        result = result:gsub("%.$", "")
        return result
    end
end

local function getCurrentDisplay()
    return calcState.display
end

local function setCurrentDisplay(value)
    calcState.display = value
    calcState.isNewNumber = false
end

local function getCurrentValue()
    local val = tonumber(calcState.display)
    return val or 0
end

local function performOperation()
    if calcState.operation then
        local current = getCurrentValue()
        local result
        
        if calcState.operation == "+" then
            result = calcState.previousValue + current
        elseif calcState.operation == "-" then
            result = calcState.previousValue - current
        elseif calcState.operation == "*" then
            result = calcState.previousValue * current
        elseif calcState.operation == "/" then
            if current == 0 then
                calcState.display = "Error"
                calcState.isNewNumber = true
                return
            end
            result = calcState.previousValue / current
        end
        
        local previous = calcState.previousValue
        local operation = calcState.operation
        calcState.display = formatNumber(result)
        calcState.previousValue = result
        calcState.operation = nil
        calcState.isNewNumber = true

        addToHistory(formatNumber(previous) .. " " .. operation .. " " ..
            formatNumber(current) .. " = " .. formatNumber(result))
    end
end


local function pressButton(button)
    if button == "C" then
        calcState.display = "0"
        calcState.previousValue = 0
        calcState.operation = nil
        calcState.isNewNumber = true
    elseif button == "CE" then
        calcState.display = "0"
        calcState.isNewNumber = true
    elseif button == "" then
        if not calcState.isNewNumber and #calcState.display > 1 then
            calcState.display = calcState.display:sub(1, -2)
        elseif #calcState.display == 1 then
            calcState.display = "0"
            calcState.isNewNumber = true
        end
    elseif button == "+-" then
        local current = getCurrentValue()
        calcState.display = formatNumber(-current)
        calcState.isNewNumber = true
    elseif button == "+" or button == "-" or button == "*" or button == "/" then
        -- Chain operations: 2 + 3 * -> shows 5 and waits for the next number
        if calcState.operation and not calcState.isNewNumber then
            performOperation()
            if calcState.display == "Error" then return end
        end
        calcState.previousValue = getCurrentValue()
        calcState.operation = button
        calcState.isNewNumber = true
    elseif button == "=" then
        performOperation()
    elseif button == "0" or button == "1" or button == "2" or button == "3" or
           button == "4" or button == "5" or button == "6" or button == "7" or
           button == "8" or button == "9" then
        if calcState.isNewNumber then
            calcState.display = button
            calcState.isNewNumber = false
        else
            if calcState.display ~= "0" then
                calcState.display = calcState.display .. button
            end
        end
    elseif button == "." then
        if calcState.isNewNumber then
            calcState.display = "0."
            calcState.isNewNumber = false
        elseif not calcState.display:find("%.") then
            calcState.display = calcState.display .. "."
        end
    end
end

---------------------------------------------------------------------------
-- Input handling

local function getCurrentButton()
    if calcState.cursorY <= #buttons and calcState.cursorX <= #buttons[calcState.cursorY] then
        return buttons[calcState.cursorY][calcState.cursorX]
    end
    return nil
end

local function moveCursor(dx, dy)
    calcState.cursorX = math.max(1, math.min(GRID_COLS, calcState.cursorX + dx))
    calcState.cursorY = math.max(1, math.min(GRID_ROWS, calcState.cursorY + dy))
end

---------------------------------------------------------------------------
-- Drawing functions

local function drawDisplay()
    -- Display background - compact and centered
    local displayWidth = GRID_WIDTH
    local displayHeight = 30
    local displayX = GRID_START_X
    local displayY = GRID_START_Y - 35
    
    _video:FillRect(vec2(displayX, displayY), vec2(displayWidth, displayHeight), getThemeColor("bg"))
    _video:DrawRect(vec2(displayX, displayY), vec2(displayWidth, displayHeight), getThemeColor("text"))
    
    -- Display text - right aligned
    local displayText = getCurrentDisplay()
    local textX = displayX + displayWidth - #displayText * 6 - 5
    local textY = displayY + (displayHeight - 7) / 2
    tp(textX, textY, displayText, getThemeColor("text"))
end

local function drawButtons()
    for y, row in ipairs(buttons) do
        for x, button in ipairs(row) do
            local buttonX = GRID_START_X + (x - 1) * BUTTON_WIDTH
            local buttonY = GRID_START_Y + (y - 1) * BUTTON_HEIGHT
            
            -- Button background
            local buttonColor = getThemeColor("button")
            if x == calcState.cursorX and y == calcState.cursorY then
                buttonColor = getThemeColor("selected")
            end
            
            _video:FillRect(vec2(buttonX, buttonY), vec2(BUTTON_WIDTH - 2, BUTTON_HEIGHT - 2), buttonColor)
            _video:DrawRect(vec2(buttonX, buttonY), vec2(BUTTON_WIDTH - 2, BUTTON_HEIGHT - 2), getThemeColor("text"))
            
            -- Button text - centered
            local buttonText = tostring(button)
            local textX = buttonX + (BUTTON_WIDTH - #buttonText * 6) / 2
            local textY = buttonY + (BUTTON_HEIGHT - 7) / 2
            tp(textX, textY, buttonText, getThemeColor("text"))
        end
    end
end

local function drawHistory()
    -- History panel background
    local historyX = HISTORY_START_X
    local historyY = GRID_START_Y - 35
    local historyHeight = GRID_ROWS * BUTTON_HEIGHT + 35
    
    _video:FillRect(vec2(historyX, historyY), vec2(HISTORY_WIDTH, historyHeight), getThemeColor("bg"))
    _video:DrawRect(vec2(historyX, historyY), vec2(HISTORY_WIDTH, historyHeight), getThemeColor("text"))
    
    -- History title
    tp(historyX + 5, historyY + 5, "HISTORY", getThemeColor("success"))
    
    -- History entries
    if #calcState.history > 0 then
        local entryY = historyY + 20
        local maxEntries = math.min(8, #calcState.history)
        
        for i = #calcState.history - maxEntries + 1, #calcState.history do
            local entry = calcState.history[i]
            local displayEntry = entry
            if #displayEntry > 20 then
                displayEntry = displayEntry:sub(1, 17) .. "..."
            end
            
            tp(historyX + 5, entryY, displayEntry, getThemeColor("dim"))
            entryY = entryY + 10
            
            if entryY > historyY + historyHeight - 10 then
                break
            end
        end
    else
        tp(historyX + 5, historyY + 30, "No operations yet", getThemeColor("dim"))
    end
end

---------------------------------------------------------------------------
-- Public interface

function Calculator:Init(video, font, theme, onClose)
    _video = video
    _font = font
    _theme = theme
    _onClose = onClose
    
    -- Reset calculator state
    calcState.display = "0"
    calcState.previousValue = 0
    calcState.operation = nil
    calcState.isNewNumber = true
    calcState.memory = 0
    calcState.history = {}
    calcState.cursorX = 1
    calcState.cursorY = 4
    
    return true
end

function Calculator:HandleKey(name, shift, ctrl)
    if ctrl then
        if name == "C" then
            calcState.display = "0"
            calcState.previousValue = 0
            calcState.operation = nil
            calcState.isNewNumber = true
            return true
        end
    end
    
    if name == "Escape" then
        if _onClose then _onClose() end
        return true
    elseif name == "Return" or name == "KeypadEnter" then
        local button = getCurrentButton()
        if button then
            pressButton(button)
        end
        return true
    elseif name == "UpArrow" then
        moveCursor(0, -1)
        return true
    elseif name == "DownArrow" then
        moveCursor(0, 1)
        return true
    elseif name == "LeftArrow" then
        moveCursor(-1, 0)
        return true
    elseif name == "RightArrow" then
        moveCursor(1, 0)
        return true
    elseif name == "Backspace" then
        pressButton("")
        return true
    elseif name == "Space" then
        pressButton("=")
        return true
    end
    
    -- Direct input: digits and operators from the main keyboard or numpad,
    -- using the same key-to-char mapping as the rest of the OS
    local ch = Utils:InputToChar(name, shift)
    if ch == "," then ch = "." end
    if ch and ch:match("^[%d%.%+%-%*/=]$") then
        pressButton(ch)
        return true
    end

    return false
end

function Calculator:Update()
    -- Calculator doesn't need continuous updates
end

function Calculator:Draw()
    if not _video or not _theme then return end
    
    -- Clear screen
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(_video.Width - 1, _video.Height - 1), getThemeColor("bg"))
    
    -- Title
    tp(10, BD.CONTENT_Y + 2, "RETRO CALCULATOR v1.0", getThemeColor("success"))
    
    -- Draw calculator interface
    drawDisplay()
    drawButtons()
    drawHistory()
    
    -- Help text - simplified
    tp(10, 300, " Navigate | Enter Select | Ctrl+C Clear | Esc Exit", getThemeColor("dim"))
end

---------------------------------------------------------------------------

return Calculator
