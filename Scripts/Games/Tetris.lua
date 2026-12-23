---------------------------------------------------------------------------
-- Tetris.lua -- Classic Tetris for IARG-OS
-- Launch with: game tetris
-- Controls: Left/Right=move  Up/Z=rotate  Down=soft drop  Space=hard drop
--           C=hold  P=pause  Enter=new game when it ends  Esc=exit
---------------------------------------------------------------------------

-- BD, Utils, SaveSystem, SoundSystem are globals loaded by IARG-OS.lua

Tetris = {
    -- Up (rotate) must not repeat while held
    KeyRepeat = { LeftArrow = true, RightArrow = true, DownArrow = true },
}

---------------------------------------------------------------------------
-- Layout constants

local BLOCK     = 7       -- px per cell
local BOARD_W   = 10      -- columns
local BOARD_H   = 20      -- rows

local HX        = 6       -- high scores and controls X position
local BX        = 133     -- board left pixel (centered)
local BY        = 16      -- board top pixel (BD.CONTENT_Y + 4)
local SX        = BX + BOARD_W * BLOCK + 10   -- score panel

---------------------------------------------------------------------------
-- Tetrominoes: each piece = list of {row,col} offsets from pivot
-- Rotations stored as separate tables (all 4 rotations precomputed)

local PIECES = {
    -- I
    {
        {{0,0},{0,1},{0,2},{0,3}},
        {{0,2},{1,2},{2,2},{3,2}},
        {{2,0},{2,1},{2,2},{2,3}},
        {{0,1},{1,1},{2,1},{3,1}},
        color = 1
    },
    -- O
    {
        {{0,0},{0,1},{1,0},{1,1}},
        {{0,0},{0,1},{1,0},{1,1}},
        {{0,0},{0,1},{1,0},{1,1}},
        {{0,0},{0,1},{1,0},{1,1}},
        color = 2
    },
    -- T
    {
        {{0,1},{1,0},{1,1},{1,2}},
        {{0,1},{1,1},{1,2},{2,1}},
        {{1,0},{1,1},{1,2},{2,1}},
        {{0,1},{1,0},{1,1},{2,1}},
        color = 3
    },
    -- S
    {
        {{0,1},{0,2},{1,0},{1,1}},
        {{0,1},{1,1},{1,2},{2,2}},
        {{1,1},{1,2},{2,0},{2,1}},
        {{0,0},{1,0},{1,1},{2,1}},
        color = 4
    },
    -- Z
    {
        {{0,0},{0,1},{1,1},{1,2}},
        {{0,2},{1,1},{1,2},{2,1}},
        {{1,0},{1,1},{2,1},{2,2}},
        {{0,1},{1,0},{1,1},{2,0}},
        color = 5
    },
    -- J
    {
        {{0,0},{1,0},{1,1},{1,2}},
        {{0,1},{0,2},{1,1},{2,1}},
        {{1,0},{1,1},{1,2},{2,2}},
        {{0,1},{1,1},{2,0},{2,1}},
        color = 6
    },
    -- L
    {
        {{0,2},{1,0},{1,1},{1,2}},
        {{0,1},{1,1},{2,1},{2,2}},
        {{1,0},{1,1},{1,2},{2,0}},
        {{0,0},{0,1},{1,1},{2,1}},
        color = 7
    },
}

-- Piece colors (index 1-7) -- will be set as Color() in Init
local COLORS = {}
local COLOR_DATA = {
    {0,   220, 220},  -- 1 I  cyan
    {220, 220, 0  },  -- 2 O  yellow
    {180, 0,   220},  -- 3 T  purple
    {0,   220, 0  },  -- 4 S  green
    {220, 0,   0  },  -- 5 Z  red
    {0,   0,   220},  -- 6 J  blue
    {220, 120, 0  },  -- 7 L  orange
}

---------------------------------------------------------------------------
-- State

local _video    = nil
local _font     = nil
local _theme    = nil
local _onClose  = nil

local board     = {}    -- [row][col] = color index (0=empty)
local curPiece  = nil   -- {type, rot, row, col}
local nextPiece = nil
local holdPiece = nil
local canHold   = true

local bag       = {}    -- pieces still to come out of the current set of 7

local score     = 0
local lines     = 0
local level     = 1
local combo     = 0     -- consecutive pieces that cleared lines
local gameOver  = false
local paused    = false
local rank      = nil   -- place in the high scores when it ends

local dropTimer    = 0
local dropInterval = 48   -- ticks between auto-drops (decreases with level)

local LOCK_DELAY   = 30   -- ticks before piece locks after landing
local MAX_RESETS   = 15   -- moves that can delay the lock of one piece
local lockTimer    = 0
local lockResets   = 0

local flash = nil         -- { rows, ticks } white rows after clearing

local function tp(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end

---------------------------------------------------------------------------
-- Board helpers

local function newBoard()
    local b = {}
    for r = 1, BOARD_H do
        b[r] = {}
        for c = 1, BOARD_W do b[r][c] = 0 end
    end
    return b
end

local function getCells(piece)
    local t    = PIECES[piece.type]
    local rot  = t[piece.rot]
    local cells = {}
    for _, off in ipairs(rot) do
        table.insert(cells, {r = piece.row + off[1], c = piece.col + off[2]})
    end
    return cells
end

local function isValid(piece, dr, dc, drot)
    local p = {
        type = piece.type,
        rot  = drot or piece.rot,
        row  = piece.row + (dr or 0),
        col  = piece.col + (dc or 0),
    }
    for _, cell in ipairs(getCells(p)) do
        if cell.c < 1 or cell.c > BOARD_W then return false end
        if cell.r > BOARD_H then return false end
        if cell.r >= 1 and board[cell.r][cell.c] ~= 0 then return false end
    end
    return true
end

-- Every set of 7 pieces has one of each, in random order
local function nextFromBag()
    if #bag == 0 then
        for i = 1, #PIECES do table.insert(bag, math.random(#bag + 1), i) end
    end
    return { type = table.remove(bag), rot = 1, row = 1, col = 4 }
end

local function finish()
    if gameOver then return end
    gameOver = true
    rank = SaveSystem:AddScore("tetris", score, { lines = lines, level = level })
    SoundSystem:Sfx("gameover")
end

-- Puts a piece in play. The game ends if it does not fit.
local function enter(piece)
    curPiece = piece
    dropTimer, lockTimer, lockResets = 0, 0, 0
    if not isValid(curPiece, 0, 0) then finish() end
end

local function clearLines()
    local cleared = {}
    for row = 1, BOARD_H do
        local full = true
        for c = 1, BOARD_W do
            if board[row][c] == 0 then full = false; break end
        end
        if full then table.insert(cleared, row) end
    end
    for _, row in ipairs(cleared) do
        table.remove(board, row)
        local empty = {}
        for c = 1, BOARD_W do empty[c] = 0 end
        table.insert(board, 1, empty)
    end
    return cleared
end

local function lockPiece()
    local col = PIECES[curPiece.type].color
    for _, cell in ipairs(getCells(curPiece)) do
        if cell.r >= 1 then board[cell.r][cell.c] = col end
    end
    local cleared = clearLines()
    if #cleared > 0 then
        local pts = { 100, 300, 500, 800 }
        score = score + (pts[#cleared] + 50 * combo) * level
        combo = combo + 1
        lines = lines + #cleared
        flash = { rows = cleared, ticks = 6 }
        local newLevel = math.floor(lines / 10) + 1
        SoundSystem:Sfx(newLevel > level and "level" or "line")
        level = newLevel
        dropInterval = math.max(4, 48 - (level - 1) * 4)
    else
        combo = 0
        SoundSystem:Sfx("drop")
    end
    canHold = true
    local piece = nextPiece
    nextPiece = nextFromBag()
    enter(piece)
end

local function newGame()
    board = newBoard()
    bag, holdPiece, canHold = {}, nil, true
    score, lines, level, combo = 0, 0, 1, 0
    gameOver, paused, rank, flash = false, false, nil, nil
    dropInterval = 48
    nextPiece = nextFromBag()
    enter(nextFromBag())
end

-- A move of a landed piece gives more time before it locks, up to a limit
local function delayLock()
    if lockResets < MAX_RESETS then
        lockTimer = 0
        lockResets = lockResets + 1
    end
end

local function getGhostRow()
    local dr = 0
    while isValid(curPiece, dr+1, 0) do dr = dr + 1 end
    return dr
end

local function hardDrop()
    local dr = getGhostRow()
    score = score + dr * 2
    curPiece.row = curPiece.row + dr
    lockPiece()
end

local function rotate(dir)
    local t    = PIECES[curPiece.type]
    local nrot = ((curPiece.rot - 1 + dir) % 4) + 1
    -- Try basic rotation, then wall kicks
    local kicks = {{0,0},{0,-1},{0,1},{0,-2},{0,2},{-1,0},{-1,-1},{-1,1}}
    for _, k in ipairs(kicks) do
        local p = {type=curPiece.type, rot=nrot,
                   row=curPiece.row+k[1], col=curPiece.col+k[2]}
        if isValid(p, 0, 0) then
            curPiece.rot = nrot
            curPiece.row = p.row
            curPiece.col = p.col
            delayLock()
            SoundSystem:Sfx("rotate")
            return
        end
    end
end

---------------------------------------------------------------------------
-- Draw helpers

local function drawBlock(r, c, col)
    local px = BX + (c-1) * BLOCK
    local py = BY + (r-1) * BLOCK
    _video:FillRect(vec2(px, py), vec2(px+BLOCK-2, py+BLOCK-2), col)
end

local function drawSmallBlock(px, py, col)
    _video:FillRect(vec2(px, py), vec2(px+4, py+4), col)
end

---------------------------------------------------------------------------
-- App

function Tetris:Init(video, font, theme, onClose)
    _video   = video
    _font    = font
    _theme   = theme
    _onClose = onClose
    COLORS = {}
    for i, d in ipairs(COLOR_DATA) do
        COLORS[i] = Color(d[1], d[2], d[3])
    end
    newGame()
end

-- Leaving in the middle of a game also counts
function Tetris:OnClose()
    if not gameOver then SaveSystem:AddScore("tetris", score, { lines = lines, level = level }) end
    gameOver = true
end

local function hold()
    if not canHold then return end
    canHold = false
    local held = holdPiece
    holdPiece = { type = curPiece.type, rot = 1, row = 1, col = 4 }
    if not held then
        held = nextPiece
        nextPiece = nextFromBag()
    end
    enter(held)
end

local function moveSide(dc)
    if isValid(curPiece, 0, dc) then
        curPiece.col = curPiece.col + dc
        delayLock()
        SoundSystem:Sfx("move")
    end
end

function Tetris:HandleKey(name)
    if name == "Escape" then _onClose(); return end
    local enterKey = name == "Return" or name == "KeypadEnter"
    if gameOver then
        if enterKey then newGame() end
        return
    end
    if name == "P" or enterKey then paused = not paused; return end
    if paused then return end

    if name == "LeftArrow" then moveSide(-1)
    elseif name == "RightArrow" then moveSide(1)
    elseif name == "UpArrow" or name == "X" then rotate(1)
    elseif name == "Z" then rotate(-1)
    elseif name == "Space" then hardDrop()
    elseif name == "C" then hold()
    elseif name == "DownArrow" then
        if isValid(curPiece, 1, 0) then
            curPiece.row = curPiece.row + 1
            score = score + 1
            dropTimer = 0
        end
    end
end

function Tetris:Update()
    if flash then
        flash.ticks = flash.ticks - 1
        if flash.ticks <= 0 then flash = nil end
    end
    if gameOver or paused then return end
    dropTimer = dropTimer + 1
    if not isValid(curPiece, 1, 0) then
        lockTimer = lockTimer + 1
        if lockTimer >= LOCK_DELAY then lockPiece() end
    elseif dropTimer >= dropInterval then
        curPiece.row = curPiece.row + 1
        dropTimer, lockTimer = 0, 0
    end
end

---------------------------------------------------------------------------
-- Draw

local function drawPreview(piece, y, col)
    if not piece then return end
    for _, off in ipairs(PIECES[piece.type][1]) do
        drawSmallBlock(SX + off[2] * 6, y + off[1] * 6, col)
    end
end

function Tetris:Draw()
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)

    -- Left: best scores and controls
    tp(HX, BY, "BEST", _theme.success)
    for i, hs in ipairs(SaveSystem:GetScores("tetris")) do
        if i > 8 then break end
        local mine = gameOver and i == rank
        tp(HX, BY + 2 + i * 8, string.format("%d. %06d  L%s", i, hs.score, tostring(hs.level or "?")),
            mine and _theme.success or _theme.text)
    end
    local help = { "Arrows  move, rotate", "Space   drop", "Z       rotate left", "C       hold", "P       pause", "Esc     exit" }
    for i, ln in ipairs(help) do tp(HX, BY + 84 + i * 8, ln, _theme.dim) end

    -- Board
    _video:DrawRect(vec2(BX - 2, BY - 2), vec2(BX + BOARD_W * BLOCK, BY + BOARD_H * BLOCK), _theme.dim)
    _video:FillRect(vec2(BX - 1, BY - 1), vec2(BX + BOARD_W * BLOCK - 1, BY + BOARD_H * BLOCK - 1), _theme.topbar)
    for r = 1, BOARD_H do
        for c = 1, BOARD_W do
            local val = board[r][c]
            if val ~= 0 then drawBlock(r, c, gameOver and _theme.dim or COLORS[val]) end
        end
    end

    if not gameOver and not paused then
        local ghost = getGhostRow()
        for _, cell in ipairs(getCells(curPiece)) do
            local px, py = BX + (cell.c - 1) * BLOCK, BY + (cell.r + ghost - 1) * BLOCK
            if ghost > 0 then _video:DrawRect(vec2(px, py), vec2(px + BLOCK - 2, py + BLOCK - 2), _theme.dim) end
        end
        for _, cell in ipairs(getCells(curPiece)) do
            if cell.r >= 1 then drawBlock(cell.r, cell.c, COLORS[PIECES[curPiece.type].color]) end
        end
    end
    if flash then
        for _, r in ipairs(flash.rows) do
            local y = BY + (r - 1) * BLOCK
            _video:FillRect(vec2(BX, y), vec2(BX + BOARD_W * BLOCK - 2, y + BLOCK - 2), _theme.text)
        end
    end

    -- Right: score, next and held pieces
    local function stat(y, label, value)
        tp(SX, y, label, _theme.dim)
        tp(SX, y + 8, tostring(value), _theme.text)
    end
    stat(BY, "SCORE", score)
    stat(BY + 20, "LINES", lines)
    stat(BY + 40, "LEVEL", level)
    tp(SX, BY + 62, "NEXT", _theme.dim)
    drawPreview(nextPiece, BY + 72, COLORS[PIECES[nextPiece.type].color])
    tp(SX, BY + 98, "HOLD", _theme.dim)
    if holdPiece then
        drawPreview(holdPiece, BY + 108, canHold and COLORS[PIECES[holdPiece.type].color] or _theme.dim)
    end

    if gameOver then
        Utils:DrawDialog(_video, _font, _theme, "GAME OVER",
            { "Score " .. score, rank and "Number " .. rank .. " of your best" or "", "Enter to play again" }, _theme.error)
    elseif paused then
        Utils:DrawDialog(_video, _font, _theme, "PAUSED", { "P to continue" })
    end
end

---------------------------------------------------------------------------

return Tetris
