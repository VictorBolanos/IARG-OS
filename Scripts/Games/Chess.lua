---------------------------------------------------------------------------
-- Chess.lua -- Chess against the computer (game chess)
--   Mouse or arrows + Enter: pick a piece, then its target
--   1-3 level   N new game   U take back   Esc exit (the game is kept)
-- You play white. Beating a level opens the next one; you have three lives.
--
-- Board: B[square] with square = row * 10 + column, rows 2 (rank 8) to 9
-- (rank 1) and columns 1 to 8. White pieces are positive, black negative,
-- 0 is empty and OFF marks the border, so moves never need range checks.
---------------------------------------------------------------------------

-- BD, Utils, SoundSystem are globals loaded by IARG-OS.lua

Chess = { KeyRepeat = { LeftArrow = true, RightArrow = true, UpArrow = true, DownArrow = true } }

local PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING = 1, 2, 3, 4, 5, 6   -- also the sprite order
local WHITE, BLACK, OFF = 1, -1, 99
local VALUE = { 100, 320, 330, 500, 900, 20000 }

local STRAIGHT = { -10, 10, -1, 1 }
local DIAGONAL = { -11, -9, 9, 11 }
local ALL_DIRS = { -10, 10, -1, 1, -11, -9, 9, 11 }
local JUMPS    = { -21, -19, -12, -8, 8, 12, 19, 21 }
local DIRS     = { [BISHOP] = DIAGONAL, [ROOK] = STRAIGHT, [QUEEN] = ALL_DIRS, [KING] = ALL_DIRS, [KNIGHT] = JUMPS }

local LEVELS = {
    { name = "Easy",   depth = 1, noise = 90, quiet = false },
    { name = "Medium", depth = 2, noise = 12, quiet = true },
    { name = "Hard",   depth = 3, noise = 0,  quiet = true },
}
local NODES_PER_TICK = 120      -- the computer thinks in slices, not to freeze the screen
local THINK_TICKS    = 20       -- minimum time before it answers

---------------------------------------------------------------------------
-- Position

local B      = {}
local turn   = WHITE
local castle = {}       -- rights still alive: [square of the rook] = true
local ep     = 0        -- square behind a pawn that has just moved two
local half   = 0        -- half moves since the last capture or pawn move
local king   = {}       -- [side] = square
local score  = 0        -- material and placement, positive is good for white

-- Placement bonus for white; black uses the mirrored square
local PLACE = {}
for piece = PAWN, KING do
    PLACE[piece] = {}
    for r = 2, 9 do
        for c = 1, 8 do
            local center = 7 - math.abs(c - 4.5) - math.abs(r - 5.5)   -- 0 in a corner, 6 in the middle
            local bonus
            if piece == PAWN then
                bonus = (8 - r) * 6 + ((c == 4 or c == 5) and (r <= 6 and 14 or -8) or 0)
            elseif piece == KING then
                bonus = r == 9 and ((c <= 3 or c >= 7) and 25 or 0) or -20
            elseif piece == ROOK then
                bonus = r == 3 and 20 or (c == 4 or c == 5) and 6 or 0
            elseif piece == QUEEN then
                bonus = center * 2
            else
                bonus = center * 7 - (r == 9 and 10 or 0)
            end
            PLACE[piece][r * 10 + c] = VALUE[piece] + bonus
        end
    end
end

local function worth(piece, sq)
    if piece > 0 then return PLACE[piece][sq] end
    return -PLACE[-piece][(11 - sq // 10) * 10 + sq % 10]
end

local function put(sq, piece)
    local old = B[sq]
    if old ~= 0 then score = score - worth(old, sq) end
    B[sq] = piece
    if piece ~= 0 then score = score + worth(piece, sq) end
end

local function resetPosition()
    for sq = 0, 119 do B[sq] = OFF end
    for r = 2, 9 do
        for c = 1, 8 do B[r * 10 + c] = 0 end
    end
    score = 0
    local back = { ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK }
    for c = 1, 8 do
        put(20 + c, -back[c])
        put(30 + c, -PAWN)
        put(80 + c, PAWN)
        put(90 + c, back[c])
    end
    turn, ep, half = WHITE, 0, 0
    castle = { [21] = true, [28] = true, [91] = true, [98] = true }
    king = { [WHITE] = 95, [BLACK] = 25 }
end

local function attacked(sq, by)
    if B[sq + 9 * by] == by * PAWN or B[sq + 11 * by] == by * PAWN then return true end
    for _, d in ipairs(JUMPS) do
        if B[sq + d] == by * KNIGHT then return true end
    end
    for i, d in ipairs(ALL_DIRS) do
        local s = sq + d
        if B[s] == by * KING then return true end
        while B[s] == 0 do s = s + d end
        local p = B[s] * by
        if p == QUEEN or p == (i <= 4 and ROOK or BISHOP) then return true end
    end
    return false
end

local function inCheck(side) return attacked(king[side], -side) end

---------------------------------------------------------------------------
-- Moves are { from, to, promotion or false, value of the captured piece }

local function addPawn(list, from, to, gain)
    if to < 30 or to >= 90 then
        for piece = QUEEN, KNIGHT, -1 do
            table.insert(list, { from, to, piece, gain + VALUE[piece] })
        end
    else
        table.insert(list, { from, to, false, gain })
    end
end

-- Moves of the side to play, without checking if its king is left in check
local function generate(capturesOnly)
    local list, side = {}, turn
    for r = 20, 90, 10 do
        for from = r + 1, r + 8 do
            local piece = B[from] * side
            if piece == PAWN then
                local step = -10 * side
                for d = -1, 1, 2 do
                    local to = from + step + d
                    local target = B[to]
                    if target ~= OFF and target * side < 0 then addPawn(list, from, to, VALUE[-target * side])
                    elseif to == ep and ep ~= 0 then table.insert(list, { from, to, false, VALUE[PAWN] }) end
                end
                if B[from + step] == 0 and (not capturesOnly or from + step < 30 or from + step >= 90) then
                    addPawn(list, from, from + step, 0)
                    local home = side == WHITE and 80 or 30
                    if r == home and B[from + 2 * step] == 0 then
                        table.insert(list, { from, from + 2 * step, false, 0 })
                    end
                end
            elseif piece > 0 and piece <= KING then
                local slides = piece ~= KNIGHT and piece ~= KING
                for _, d in ipairs(DIRS[piece]) do
                    local to = from + d
                    while B[to] ~= OFF do
                        local target = B[to] * side
                        if target > 0 then break end
                        if target < 0 then
                            table.insert(list, { from, to, false, VALUE[-target] })
                            break
                        end
                        if not capturesOnly then table.insert(list, { from, to, false, 0 }) end
                        if not slides then break end
                        to = to + d
                    end
                end
                -- Castling: rights, empty path, and the king never crosses an attack
                if piece == KING and not capturesOnly and (castle[from + 3] or castle[from - 4])
                    and from == (side == WHITE and 95 or 25) and not attacked(from, -side) then
                    if castle[from + 3] and B[from + 1] == 0 and B[from + 2] == 0 and not attacked(from + 1, -side) then
                        table.insert(list, { from, from + 2, false, 0 })
                    end
                    if castle[from - 4] and B[from - 1] == 0 and B[from - 2] == 0 and B[from - 3] == 0
                        and not attacked(from - 1, -side) then
                        table.insert(list, { from, from - 2, false, 0 })
                    end
                end
            end
        end
    end
    return list
end

-- Squares where a move ends castling rights: the king's and the rooks'
local RIGHTS = { [21] = { 21 }, [28] = { 28 }, [25] = { 21, 28 }, [91] = { 91 }, [98] = { 98 }, [95] = { 91, 98 } }

-- Plays a move and returns what "undo" needs to take it back
local function make(m)
    local from, to = m[1], m[2]
    local piece, captured = B[from], B[to]
    local u = { captured, castle, ep, half, score, 0 }
    local kind = piece * turn
    put(from, 0)
    put(to, m[3] and m[3] * turn or piece)
    half = (kind == PAWN or captured ~= 0) and 0 or half + 1
    if kind == PAWN and to == ep and ep ~= 0 then
        u[6] = to + 10 * turn           -- pawn captured in passing
        put(u[6], 0)
    end
    ep = (kind == PAWN and math.abs(to - from) == 20) and (from + to) // 2 or 0
    if kind == KING then
        king[turn] = to
        if to - from == 2 then put(from + 3, 0); put(from + 1, ROOK * turn)
        elseif from - to == 2 then put(from - 4, 0); put(from - 1, ROOK * turn) end
    end
    if RIGHTS[from] or RIGHTS[to] then
        castle = table.clone(castle)
        for _, sq in ipairs(RIGHTS[from] or {}) do castle[sq] = nil end
        for _, sq in ipairs(RIGHTS[to] or {}) do castle[sq] = nil end
    end
    turn = -turn
    return u
end

local function unmake(m, u)
    turn = -turn
    local from, to = m[1], m[2]
    B[from] = m[3] and PAWN * turn or B[to]
    B[to] = u[1]
    if u[6] ~= 0 then B[u[6]] = -PAWN * turn end
    if B[from] == KING * turn then
        king[turn] = from
        if to - from == 2 then B[from + 1] = 0; B[from + 3] = ROOK * turn
        elseif from - to == 2 then B[from - 1] = 0; B[from - 4] = ROOK * turn end
    end
    castle, ep, half, score = u[2], u[3], u[4], u[5]
end

local function legalMoves()
    local legal, side = {}, turn
    for _, m in ipairs(generate(false)) do
        local u = make(m)
        if not inCheck(side) then table.insert(legal, m) end
        unmake(m, u)
    end
    return legal
end

-- Text that identifies the position, to detect repetitions
local function positionKey()
    local parts = { turn, ep }
    for _, sq in ipairs({ 21, 28, 91, 98 }) do table.insert(parts, castle[sq] and 1 or 0) end
    for r = 20, 90, 10 do table.insert(parts, table.concat(B, ",", r + 1, r + 8)) end
    return table.concat(parts, ";")
end

---------------------------------------------------------------------------
-- Computer player: alpha-beta search inside a coroutine

local seen  = {}        -- [positionKey] = times it has been on the board
local nodes = 0

local function breathe()
    nodes = nodes + 1
    if nodes % NODES_PER_TICK == 0 then coroutine.yield() end
end

-- Best captures first, which makes the search much shorter
local function order(list)
    for _, m in ipairs(list) do
        m[5] = m[4] > 0 and m[4] * 10 - VALUE[math.abs(B[m[1]])] / 10 or 0
    end
    table.sort(list, function(a, b) return a[5] > b[5] end)
    return list
end

-- Follows captures until the position is calm
local function quiesce(alpha, beta)
    breathe()
    local best = score * turn
    if best >= beta then return best end
    alpha = math.max(alpha, best)
    local side = turn
    for _, m in ipairs(order(generate(true))) do
        local u = make(m)
        if not inCheck(side) then
            local v = -quiesce(-beta, -alpha)
            unmake(m, u)
            best = math.max(best, v)
            alpha = math.max(alpha, v)
            if alpha >= beta then return best end
        else
            unmake(m, u)
        end
    end
    return best
end

local function search(depth, alpha, beta, ply, quiet)
    if depth == 0 then
        if quiet then return quiesce(alpha, beta) end
        return score * turn
    end
    breathe()
    local side, best = turn, nil
    for _, m in ipairs(order(generate(false))) do
        local u = make(m)
        if not inCheck(side) then
            local v = -search(depth - 1, -beta, -alpha, ply + 1, quiet)
            unmake(m, u)
            if not best or v > best then best = v end
            alpha = math.max(alpha, v)
            if alpha >= beta then return best end
        else
            unmake(m, u)
        end
    end
    if best then return best end
    return inCheck(side) and -100000 + ply or 0     -- mate, the sooner the better, or stalemate
end

local function think(level)
    local moves = legalMoves()
    for i = #moves, 2, -1 do        -- shuffle, so equal moves vary between games
        local j = math.random(i)
        moves[i], moves[j] = moves[j], moves[i]
    end
    local best, bestValue = nil, -math.huge
    for _, m in ipairs(order(moves)) do
        local u = make(m)
        local v
        if (seen[positionKey()] or 0) >= 2 then v = 0       -- it would be a draw
        else v = -search(level.depth - 1, -math.huge, -bestValue + level.noise, 1, level.quiet) end
        unmake(m, u)
        v = v + math.random() * level.noise
        if v > bestValue then best, bestValue = m, v end
    end
    return best
end

---------------------------------------------------------------------------
-- Game

local _video, _font, _theme, _onClose
local _sprites, _colors

local _level   = 1
local _lives   = 3
local _state   = nil        -- "play", "promote", "over", or nil before the first game
local _result  = nil        -- { title, text, color, next } when the game is over
local _cursor  = 85
local _picked  = nil        -- square of the selected piece
local _targets = {}         -- [square] = move of the selected piece
local _legal   = {}
local _history = {}         -- { move text, captured, position before it }
local _shown   = {}         -- copy of B to draw: the search moves pieces on B
local _check   = nil        -- square of a king in check
local _brain   = nil        -- coroutine while the computer thinks
local _answer  = nil        -- move it has chosen, played when _wait ends
local _wait    = 0

local function snapshot()
    return { table.clone(B), turn, castle, ep, half, table.clone(king), score }
end

local function squareName(sq) return string.char(96 + sq % 10) .. (10 - sq // 10) end

local function unpick() _picked, _targets = nil, {} end

local function finish(title, text, kind, onNext)
    _state = "over"
    _result = { title, text, kind, onNext }
end

local function drawn()
    if half >= 100 then return "50 moves without progress" end
    if (seen[positionKey()] or 0) >= 3 then return "Position repeated 3 times" end
    local minors = 0
    for r = 20, 90, 10 do
        for sq = r + 1, r + 8 do
            local p = math.abs(B[sq])
            if p == KNIGHT or p == BISHOP then minors = minors + 1
            elseif p ~= 0 and p ~= KING then return nil end
        end
    end
    return minors <= 1 and "Not enough pieces to win" or nil
end

local startTurn, newGame

-- After every move: is the game over? If not, who plays?
function startTurn()
    _shown = table.clone(B)
    _legal = legalMoves()
    _check = inCheck(turn) and king[turn] or nil
    unpick()
    if #_legal > 0 then
        local reason = drawn()
        if reason then
            finish("DRAW", reason, "prompt", newGame)
            return
        end
        _state = "play"
        if _check then SoundSystem:Sfx("check") end
        if turn == BLACK then
            _wait = THINK_TICKS
            _brain = coroutine.create(think)
        end
    elseif not _check then
        finish("DRAW", "Stalemate", "prompt", newGame)
    elseif turn == BLACK then
        SoundSystem:Sfx("win")
        if _level < #LEVELS then
            finish("CHECKMATE, YOU WIN!", "Next level: " .. LEVELS[_level + 1].name, "success", function()
                _level = _level + 1
                newGame()
            end)
        else
            finish("CHECKMATE, YOU WIN!", "You have beaten every level", "success", function()
                _level, _lives = 1, 3
                newGame()
            end)
        end
    else
        SoundSystem:Sfx("gameover")
        _lives = _lives - 1
        if _lives > 0 then
            finish("CHECKMATE", _lives == 1 and "1 life left" or _lives .. " lives left", "error", newGame)
        else
            finish("GAME OVER", "No lives left", "error", function()
                _level, _lives = 1, 3
                newGame()
            end)
        end
    end
end

function newGame()
    resetPosition()
    seen = { [positionKey()] = 1 }
    _history, _brain, _answer, _result = {}, nil, nil, nil
    _cursor = 85
    startTurn()
end

local function play(m)
    local entry = { squareName(m[1]) .. squareName(m[2]), 0, snapshot(), m }
    if B[m[1]] == KING * turn and math.abs(m[2] - m[1]) == 2 then entry[1] = m[2] > m[1] and "O-O" or "O-O-O" end
    if m[3] then entry[1] = entry[1] .. "=" .. ("PNBRQ"):sub(m[3], m[3]) end
    local mover = turn
    local u = make(m)
    entry[2] = u[6] ~= 0 and -PAWN * mover or u[1]
    table.insert(_history, entry)
    local key = positionKey()
    seen[key] = (seen[key] or 0) + 1
    SoundSystem:Sfx(entry[2] ~= 0 and "capture" or "move")
    startTurn()
end

-- Goes back to the player's previous turn
local function takeBack()
    if _brain or #_history == 0 or _state ~= "play" then return end
    for _ = 1, math.min(2, #_history) do
        local key = positionKey()
        seen[key] = seen[key] - 1
        local s = table.remove(_history)[3]
        B, turn, castle, ep, half, king, score = s[1], s[2], s[3], s[4], s[5], s[6], s[7]
    end
    startTurn()
end

local function choose(sq)
    _cursor = sq
    if turn ~= WHITE or _brain then return end
    local m = _targets[sq]
    if m then
        if m[3] then _state = "promote" else play(m) end
        return
    end
    local again = _picked == sq
    unpick()
    if again or B[sq] <= 0 then return end
    for _, move in ipairs(_legal) do
        -- Of the four promotions, the queen comes first
        if move[1] == sq and not _targets[move[2]] then _targets[move[2]] = move end
    end
    _picked = sq
    SoundSystem:Sfx("click")
end

local PROMOTIONS = { QUEEN, ROOK, BISHOP, KNIGHT }
local PROMO_KEYS = { Q = QUEEN, R = ROOK, B = BISHOP, N = KNIGHT, Return = QUEEN, KeypadEnter = QUEEN }

local function promote(piece)
    local m = _targets[_cursor]
    play({ m[1], m[2], piece, m[4] })
end

---------------------------------------------------------------------------
-- App

local CELL    = 16
local BOARD_X = 112
local BOARD_Y = BD.CONTENT_Y + 4
local RIGHT_X = BOARD_X + 8 * CELL + 8
local PROMO_X = BOARD_X + 2 * CELL
local PROMO_Y = BOARD_Y + 3 * CELL + 8

function Chess:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    _sprites = gdt.ROM.User.SpriteSheets["Img/Games/sprChess.png"]
    _colors = {
        light = Color(150, 165, 190), dark = Color(84, 98, 128),
        white = Color(255, 255, 255), black = Color(240, 120, 70),
        last  = Color(120, 140, 80),  target = Color(120, 230, 130),
    }
    if not _state then newGame() elseif _state == "over" then _result[4]() end
end

local MOVES = { LeftArrow = -1, RightArrow = 1, UpArrow = -10, DownArrow = 10 }

function Chess:HandleKey(name)
    if name == "Escape" then
        if _state == "promote" then _state = "play"; unpick() else _onClose() end
        return
    end
    local enter = name == "Return" or name == "KeypadEnter" or name == "Space"
    if _state == "over" then
        if enter then _result[4]() end
        return
    end
    if _state == "promote" then
        if PROMO_KEYS[name] then promote(PROMO_KEYS[name]) end
        return
    end
    local pick = tonumber(name:match("^Alpha([1-3])$") or name:match("^Keypad([1-3])$"))
    if pick then
        _level, _lives = pick, 3
        newGame()
    elseif MOVES[name] then
        if _shown[_cursor + MOVES[name]] ~= OFF then _cursor = _cursor + MOVES[name] end
    elseif enter then choose(_cursor)
    elseif name == "N" then newGame()
    elseif name == "U" then takeBack() end
end

function Chess:HandleMouse(button, x, y, down)
    if not down then return end
    if _state == "over" then
        _result[4]()
    elseif _state == "promote" then
        local i = math.floor((x - PROMO_X) / CELL) + 1
        if y >= PROMO_Y and y < PROMO_Y + CELL and PROMOTIONS[i] then promote(PROMOTIONS[i]) end
    else
        local c, r = math.floor((x - BOARD_X) / CELL) + 1, math.floor((y - BOARD_Y) / CELL) + 2
        if c >= 1 and c <= 8 and r >= 2 and r <= 9 then choose(r * 10 + c) end
    end
end

function Chess:Update()
    if not _brain then return end
    _wait = _wait - 1
    if not _answer then
        local ok, move = coroutine.resume(_brain, LEVELS[_level])
        if not ok then
            _brain, _state = nil, nil       -- the board is half way through a search
            error(move)
        end
        _answer = move
    elseif _wait <= 0 then
        local move = _answer
        _brain, _answer = nil, nil
        play(move)
    end
end

---------------------------------------------------------------------------
-- Draw

local function text(x, y, txt, col) Utils:DrawText(_video, _font, x, y, txt, col) end

local function drawPiece(x, y, piece)
    _video:DrawSprite(vec2(x, y), _sprites, math.abs(piece) - 1, 0, piece > 0 and _colors.white or _colors.black, color.clear)
end

local function drawBoard()
    local last = _history[#_history] and _history[#_history][4]
    for r = 2, 9 do
        for c = 1, 8 do
            local sq = r * 10 + c
            local x, y = BOARD_X + (c - 1) * CELL, BOARD_Y + (r - 2) * CELL
            local corner = vec2(x + CELL - 1, y + CELL - 1)
            local col = (r + c) % 2 == 1 and _colors.light or _colors.dark
            if last and (last[1] == sq or last[2] == sq) then col = _colors.last end
            if sq == _check then col = _theme.error end
            _video:FillRect(vec2(x, y), corner, col)
            local piece = _shown[sq]
            if piece ~= 0 then drawPiece(x, y, piece) end
            if _targets[sq] then
                if piece ~= 0 then _video:DrawRect(vec2(x, y), corner, _colors.target)
                else _video:FillRect(vec2(x + 6, y + 6), vec2(x + 9, y + 9), _colors.target) end
            end
            if sq == _picked then _video:DrawRect(vec2(x, y), corner, _colors.target) end
            if sq == _cursor and _state == "play" then
                _video:DrawRect(vec2(x, y), corner, _colors.white)
            end
        end
        text(BOARD_X - 7, BOARD_Y + (r - 2) * CELL + 5, tostring(10 - r), _theme.dim)
    end
    for c = 1, 8 do text(BOARD_X + (c - 1) * CELL + 6, BOARD_Y + 8 * CELL + 3, string.char(96 + c), _theme.dim) end
end

local function drawTaken(y, side)
    local n = 0
    for _, h in ipairs(_history) do
        if h[2] * side > 0 then
            drawPiece(RIGHT_X + (n % 8) * 9, y + (n // 8) * 14, h[2])
            n = n + 1
        end
    end
end

function Chess:Draw()
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)

    -- Left: level, lives, help
    local y = BOARD_Y
    for i, l in ipairs(LEVELS) do
        text(4, y, i .. " " .. l.name, i == _level and _theme.prompt or _theme.dim)
        y = y + 8
    end
    text(4, y + 6, "Lives " .. _lives .. " of 3", _theme.text)
    local status, col = "Your turn (white)", _theme.success
    if _state == "over" then status, col = "Game over", _theme.dim
    elseif _brain then status, col = "Thinking...", _theme.dim
    elseif _check then status, col = "CHECK! Your turn", _theme.error end
    text(4, y + 20, status, col)
    local help = { "Click or arrows", "and Enter to move", "1-3 level", "N   new game", "U   take back", "Esc exit" }
    for i, ln in ipairs(help) do text(4, BD.SH - 56 + i * 8, ln, _theme.dim) end

    drawBoard()

    -- Right: captured pieces and last moves
    text(RIGHT_X, BOARD_Y, "Captured", _theme.dim)
    drawTaken(BOARD_Y + 7, BLACK)
    drawTaken(BOARD_Y + 36, WHITE)
    text(RIGHT_X, BOARD_Y + 70, "Moves", _theme.dim)
    local total = math.ceil(#_history / 2)
    for i = math.max(1, total - 7), total do
        local w, b = _history[i * 2 - 1], _history[i * 2]
        text(RIGHT_X, BOARD_Y + 78 + (i - math.max(1, total - 7)) * 8,
            string.format("%2d %-7s%s", i, w[1], b and b[1] or ""), i == total and _theme.text or _theme.output)
    end

    if _state == "promote" then
        _video:FillRect(vec2(PROMO_X - 4, PROMO_Y - 12), vec2(PROMO_X + 4 * CELL + 3, PROMO_Y + CELL + 11), _theme.bg)
        _video:DrawRect(vec2(PROMO_X - 4, PROMO_Y - 12), vec2(PROMO_X + 4 * CELL + 3, PROMO_Y + CELL + 11), _theme.prompt)
        text(PROMO_X + 6, PROMO_Y - 9, "Promote to:", _theme.text)
        for i, piece in ipairs(PROMOTIONS) do
            drawPiece(PROMO_X + (i - 1) * CELL, PROMO_Y, piece)
            text(PROMO_X + (i - 1) * CELL + 6, PROMO_Y + CELL + 2, ("QRBN"):sub(i, i), _theme.dim)
        end
    elseif _state == "over" then
        Utils:DrawDialog(_video, _font, _theme, _result[1], { _result[2], "", "Enter to continue" }, _theme[_result[3]])
    end
end

---------------------------------------------------------------------------

return Chess
