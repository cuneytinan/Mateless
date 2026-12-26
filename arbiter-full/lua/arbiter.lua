-- Mateless's arbiter, full version, in its simplest form.
--
-- Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
-- resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
-- when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
-- answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
--
--   1. the material test   the other side has too little material to mate at all;
--   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
--                          side runs into a stalemate whatever is played (lock.lua);
--   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
--                          played in all, in a stalemate or in a position that a rung above proves.
--   When the search ends without having met a mate:
--   4. the stuck mater     whatever the side plays, the other side has no legal move;
--   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
--   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
--                          can come before it does (clock.lua).
--
-- Sound, not complete: what it proves is certain. What it does not prove stays open: the search
-- met a mate (then the side can be mated), or it reached its last ply or its budget (then the
-- answer is unknown, and the side's opponent is taken to be able to mate).
--
-- A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
-- since every later position is reached from this one by legal moves. The game also counts
-- repetitions and ends at the move rule and the repetition rule.
--
-- Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
-- kept from one search to the next. This version leaves all of that out. The answers are the same,
-- and so are the numbers of moves the searches play.
--
-- Squares: a1 = 0, b1 = 1, ..., h8 = 63.
local clock = require("clock")
local lock = require("lock")

local arbiter = {}

---@class Position
---@field board string[]          the FEN letter of the man on each square, "." when empty: board[0] to board[63]
---@field white_to_move boolean
---@field rooks table             the rooks that may still castle, by letter: K and Q for White's king side and queen
---                               side, k and q for Black's; nil where there is none
---@field en_passant integer?     the en passant square, only while a legal capture onto it exists
---@field halfmove integer        plies since the last capture or pawn move

---@class Move
---@field from integer
---@field to integer              castling is the king's move onto its own rook
---@field promotion string?       "q", "r", "b" or "n"

---@class Proof
---@field proven boolean          the side can never be mated
---@field reason string           proven by "material", "lock", "domino", "stuck", "deep" or "rules"; not proven because
---                               the search met a "mate", its last ply ("horizon"), or ran out of nodes ("budget")
---@field nodes integer           the moves the searches played

local DOMINO_PLIES = 3
local DOMINO_NODES = 10
local DEEP_PLIES = 9
local DEEP_NODES = 5000
local RULE_PLIES = 40   -- the move rule is asked about from so many plies before it on
local RULE_NODES = 200000

local KNIGHT_STEPS = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}}
local ROOK_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
local BISHOP_STEPS = {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
local KING_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
-- The steps of each piece; a rook, a bishop and a queen repeat theirs.
local STEPS = {n = KNIGHT_STEPS, k = KING_STEPS, q = KING_STEPS, r = ROOK_STEPS, b = BISHOP_STEPS}

-- ---- The board ----

local function man_of(kind, white) return white and kind:upper() or kind end   -- White's "n" is "N"
local WHITE = {P = true, N = true, B = true, R = true, Q = true, K = true}
local BLACK = {p = true, n = true, b = true, r = true, q = true, k = true}
local function is_own(man, white) return (white and WHITE or BLACK)[man] == true end

-- The man on a file and rank: "." when the square is empty, " " off the board.
local function at(board, file, rank)
  return file >= 0 and file < 8 and rank >= 0 and rank < 8 and board[8 * rank + file] or " "
end

local function count(board, man)
  local n = 0
  for sq = 0, 63 do if board[sq] == man then n = n + 1 end end
  return n
end

-- The men on dark squares only; a1 is dark.
local function count_on_dark(board, man)
  local n = 0
  for sq = 0, 63 do if board[sq] == man and (sq % 8 + sq // 8) % 2 == 0 then n = n + 1 end end
  return n
end

local function square_of(board, man)
  for sq = 0, 63 do if board[sq] == man then return sq end end
end

local function copy(board)
  return table.move(board, 0, 63, 0, {})
end

-- Does a man of White (by_white = true) or Black attack the square?
local function attacked(board, sq, by_white)
  local file, rank = sq % 8, sq // 8
  local behind = by_white and rank - 1 or rank + 1   -- a white pawn attacks from one rank below
  local pawn, knight = man_of("p", by_white), man_of("n", by_white)
  local king, queen = man_of("k", by_white), man_of("q", by_white)
  local rook, bishop = man_of("r", by_white), man_of("b", by_white)
  if at(board, file - 1, behind) == pawn or at(board, file + 1, behind) == pawn then return true end
  for _, step in ipairs(KNIGHT_STEPS) do
    if at(board, file + step[1], rank + step[2]) == knight then return true end
  end
  for _, step in ipairs(KING_STEPS) do
    local df, dr = step[1], step[2]
    local f, r = file + df, rank + dr
    if at(board, f, r) == king then return true end
    while at(board, f, r) == "." do f, r = f + df, r + dr end
    local man = at(board, f, r)
    if man == queen or man == (df ~= 0 and dr ~= 0 and bishop or rook) then return true end
  end
  return false
end

local function in_check(board, white) return attacked(board, square_of(board, man_of("k", white)), not white) end

-- ---- Moves ----

-- The squares the man on `from` may move to, before asking whether its king is then in check, from
-- a1 to h8.
local function targets(p, from)
  local board, white = p.board, p.white_to_move
  local file, rank, kind = from % 8, from // 8, board[from]:lower()
  local squares = {}
  local function add(sq) squares[#squares + 1] = sq end
  if kind == "p" then
    local up = white and 1 or -1
    if at(board, file, rank + up) == "." then
      add(from + 8 * up)
      if rank == (white and 1 or 6) and at(board, file, rank + 2 * up) == "." then add(from + 16 * up) end
    end
    for df = -1, 1, 2 do
      local man, to = at(board, file + df, rank + up), from + 8 * up + df
      if is_own(man, not white) or (man == "." and to == p.en_passant) then add(to) end
    end
  else
    for _, step in ipairs(STEPS[kind]) do
      local f, r = file + step[1], rank + step[2]
      while kind ~= "n" and kind ~= "k" and at(board, f, r) == "." do
        add(8 * r + f)
        f, r = f + step[1], r + step[2]
      end
      local man = at(board, f, r)
      if man == "." or is_own(man, not white) then add(8 * r + f) end
    end
    if kind == "k" then
      add(p.rooks[man_of("k", white)])
      add(p.rooks[man_of("q", white)])
    end
  end
  table.sort(squares)
  return squares
end

local function is_castling(p, m)
  return p.board[m.from]:lower() == "k" and is_own(p.board[m.to], p.white_to_move)
end

-- The board after a move.
local function move_men(p, m)
  local board = copy(p.board)
  local man, first = board[m.from], m.from - m.from % 8
  if is_castling(p, m) then
    local rook, king_side = board[m.to], m.to > m.from
    board[m.from], board[m.to] = ".", "."
    board[first + (king_side and 6 or 2)] = man
    board[first + (king_side and 5 or 3)] = rook
    return board
  end
  if man:lower() == "p" and m.from % 8 ~= m.to % 8 and board[m.to] == "." then
    board[first + m.to % 8] = "."   -- the pawn taken en passant
  end
  board[m.from] = "."
  board[m.to] = m.promotion and man_of(m.promotion, p.white_to_move) or man
  return board
end

-- May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
-- else may stand, and the king may not start, pass or land on an attacked square.
local function may_castle(p, king, rook)
  local first = king - king % 8
  local king_to, rook_to = first + (rook > king and 6 or 2), first + (rook > king and 5 or 3)
  for sq = first, first + 7 do
    local king_path = sq >= math.min(king, king_to) and sq <= math.max(king, king_to)
    local rook_path = sq >= math.min(rook, rook_to) and sq <= math.max(rook, rook_to)
    if (king_path or rook_path) and p.board[sq] ~= "." and sq ~= king and sq ~= rook then return false end
    if king_path and attacked(p.board, sq, not p.white_to_move) then return false end
  end
  return true
end

local function is_legal(p, m)
  if is_castling(p, m) and not may_castle(p, m.from, m.to) then return false end
  return not in_check(move_men(p, m), p.white_to_move)
end

--- The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
---@param p Position
---@return Move[]
function arbiter.legal_moves(p)
  local moves = {}
  for from = 0, 63 do
    if is_own(p.board[from], p.white_to_move) then
      for _, to in ipairs(targets(p, from)) do
        if is_legal(p, {from = from, to = to}) then
          if p.board[from]:lower() == "p" and (to < 8 or to >= 56) then
            for promotion in ("qrbn"):gmatch(".") do
              moves[#moves + 1] = {from = from, to = to, promotion = promotion}
            end
          else
            moves[#moves + 1] = {from = from, to = to}
          end
        end
      end
    end
  end
  return moves
end

-- Can the side to move legally capture onto the en passant square?
local function can_capture_en_passant(p, square)
  local file, rank = square % 8, p.white_to_move and 4 or 3   -- the rank its pawns capture from
  for df = -1, 1, 2 do
    if at(p.board, file + df, rank) == man_of("p", p.white_to_move)
      and is_legal(p, {from = 8 * rank + file + df, to = square}) then return true end
  end
  return false
end

--- The position after a legal move.
---@param p Position
---@param m Move
---@return Position
function arbiter.after_move(p, m)
  local kind = p.board[m.from]:lower()
  local capture = p.board[m.to] ~= "." and not is_castling(p, m)
  local q = {
    board = move_men(p, m),
    white_to_move = not p.white_to_move,
    rooks = {},
    halfmove = (kind == "p" or capture) and 0 or p.halfmove + 1,
  }
  -- A castling right goes when its king moves, or its rook moves or is taken.
  for right, rook in pairs(p.rooks) do
    local king_moved = kind == "k" and is_own(right, p.white_to_move)
    if not king_moved and rook ~= m.from and rook ~= m.to then q.rooks[right] = rook end
  end
  local passed = (m.from + m.to) // 2
  if kind == "p" and math.abs(m.to - m.from) == 16 and can_capture_en_passant(q, passed) then q.en_passant = passed end
  return q
end

--- The number of lines of `depth` legal moves.
---@param p Position
---@param depth integer
---@return integer
function arbiter.perft(p, depth)
  if depth == 0 then return 1 end
  local moves = arbiter.legal_moves(p)
  if depth == 1 then return #moves end
  local total = 0
  for _, m in ipairs(moves) do total = total + arbiter.perft(arbiter.after_move(p, m), depth - 1) end
  return total
end

-- Two positions are the same when their keys are: the halfmove clock does not count.
local function key(p)
  local r = p.rooks
  return table.concat(p.board, "", 0, 63) .. " " ..
    table.concat({tostring(p.white_to_move), r.K or "-", r.Q or "-", r.k or "-", r.q or "-", p.en_passant or "-"}, " ")
end

-- ---- Reading a FEN ----

-- A field that must be a number or "-": its value (at most 9999), 0 for "-"; nil when it is neither.
local function number(field)
  if field == "-" then return 0 end
  if not field:find("^%d+$") then return nil end
  local digits = field:match("^0*(.*)$")
  return #digits > 4 and 9999 or tonumber(digits) or 0
end

-- The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
-- rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
-- stands on another file than the rights before it have given: both colours start alike.
local function read_castling(field, board)
  local rooks = {}
  local king_file, rook_files = nil, {}   -- by side: k and q
  for c in field:gmatch("%a") do
    local letter = c:lower()
    local white = c ~= letter
    local first, rook = white and 0 or 56, man_of("r", white)
    local king, file = nil, nil
    for f = 0, 7 do if board[first + f] == man_of("k", white) then king = f end end
    for f = 0, 7 do
      if king and board[first + f] == rook then
        if letter == "k" and f > king then file = f end             -- the last one
        if letter == "q" and f < king then file = file or f end     -- the first one
        if letter == ("abcdefgh"):sub(f + 1, f + 1) then file = f end
      end
    end
    if file then
      local side = file > king and "k" or "q"
      if (king_file or king) == king and (rook_files[side] or file) == file then
        king_file, rook_files[side] = king, file
        rooks[man_of(side, white)] = first + file
      end
    end
  end
  return rooks
end

local function count_men(board, white)
  local n = 0
  for sq = 0, 63 do if is_own(board[sq], white) then n = n + 1 end end
  return n
end

-- Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
-- missing pawns could have become (a bishop never changes colour); or pawns off their files by more
-- captures than the other side has lost men. Nil when there is nothing of the kind.
local function material_problem(board)
  for _, white in ipairs({true, false}) do
    local pawns = count(board, man_of("p", white))
    local dark = count_on_dark(board, man_of("b", white))
    local light = count(board, man_of("b", white)) - dark
    local extra = math.max(0, count(board, man_of("q", white)) - 1) + math.max(0, count(board, man_of("r", white)) - 2)
      + math.max(0, count(board, man_of("n", white)) - 2) + math.max(0, dark - 1) + math.max(0, light - 1)
    if pawns > 8 then return "pawns" end
    if count_men(board, white) > 16 then return "pieces" end
    if extra > 8 - pawns then return "promo" end
  end
  for _, white in ipairs({true, false}) do
    -- fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
    -- h-file, from the first j starting files, one pawn from each.
    local fewest = {[0] = 0, 0, 0, 0, 0, 0, 0, 0, 0}
    for file = 0, 7 do
      for rank = 1, 6 do
        if at(board, file, rank) == man_of("p", white) then
          local following = {[0] = 99}
          for j = 1, 8 do
            following[j] = math.min(following[j - 1], fewest[j - 1] + math.abs(file - (j - 1)))
          end
          fewest = following
        end
      end
    end
    if fewest[8] > 16 - count_men(board, not white) then return "captures" end
  end
  return nil
end

-- Did the check on the side to move come from a last move? True when some move of the other side,
-- the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
-- advance it records; with quiet, only moves that leave the halfmove clock running.
local function check_explained(p, en_passant, quiet)
  local b, white, mover = p.board, p.white_to_move, not p.white_to_move
  local pawn, up = man_of("p", mover), mover and 8 or -8   -- the way the mover's pawns go

  -- With these men put on the board (a square and a man, another square and man, ...), is the king
  -- out of check?
  local function safe(...)
    local changed, puts = copy(b), {...}
    for i = 1, #puts, 2 do changed[puts[i]] = puts[i + 1] end
    return not in_check(changed, white)
  end

  if en_passant then return safe(en_passant - up, pawn, en_passant + up, ".") end
  local men = count_men(b, white)
  -- What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
  -- passant, and a pawn that promoted: each only if a man or a pawn is missing.
  local taken = men < 16 and not quiet and man_of("n", white) or "."
  local passant, promoted = men < 16 and count(b, man_of("p", white)) < 8, count(b, pawn) < 8

  -- a pawn's advance, or its capture (promoting on the last rank)
  local function by_pawn(to, kind, height)
    local behind = to - up
    if b[behind] == "." and safe(behind, pawn, to, ".") then return true end
    if kind == "p" and height == 3 and b[behind] == "." and b[behind - up] == "."
      and safe(behind - up, pawn, to, ".") then return true end
    for df = -1, 1, 2 do
      if at(b, to % 8 + df, behind // 8) == "." then
        if taken ~= "." and safe(behind + df, pawn, to, taken) then return true end
        if kind == "p" and passant and height == 5 and b[behind] == "."
          and safe(behind + df, pawn, to, ".", behind, man_of("p", white)) then return true end
      end
    end
    return false
  end

  -- a piece's move
  local function by_piece(to, kind)
    for _, step in ipairs(STEPS[kind]) do
      local f, r = to % 8 + step[1], to // 8 + step[2]
      while at(b, f, r) == "." do
        if safe(8 * r + f, b[to], to, taken) then return true end
        if kind == "n" or kind == "k" then break end
        f, r = f + step[1], r + step[2]
      end
    end
    return false
  end

  -- castling, from any files
  local function by_castling(to)
    local king_side, first = to % 8 == 6, to - to % 8
    local rook = king_side and to - 1 or to + 1
    local function free(sq) return b[sq] == "." or sq == to or sq == rook end
    if b[rook] ~= man_of("r", mover) then return false end
    for king_from = first + 1, first + 6 do
      for rook_from = king_side and king_from + 1 or first, king_side and first + 7 or king_from - 1 do
        if free(king_from) and free(rook_from)
          and safe(to, ".", rook, ".", king_from, b[to], rook_from, b[rook]) then return true end
      end
    end
    return false
  end

  for to = 0, 63 do
    if is_own(b[to], mover) then
      local kind = b[to]:lower()
      local height = mover and to // 8 or 7 - to // 8   -- the rank, counted from the mover's side
      local promotion = promoted and kind ~= "p" and kind ~= "k" and height == 7
      if not quiet and (promotion or (kind == "p" and height >= 2)) and by_pawn(to, kind, height) then return true end
      if kind ~= "p" and by_piece(to, kind) then return true end
      if kind == "k" and height == 0 and (to % 8 == 2 or to % 8 == 6) and by_castling(to) then return true end
    end
  end
  return false
end

--- Reads a FEN. Returns nil and why it is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces,
--- promo, captures or checks (the last five only when strict, as it is unless loose = true).
---@param fen string
---@param loose boolean?
---@return Position?
---@return string?
function arbiter.read_fen(fen, loose)
  -- the fields; those after the side to move may be missing
  local fields = {}
  for field in fen:gmatch("%S+") do fields[#fields + 1] = field end
  if #fields < 2 then return nil, "syntax" end
  local side, castling, ep = fields[2], fields[3] or "-", fields[4] or "-"

  -- the board
  local board, rank, file = {}, 7, 0
  for sq = 0, 63 do board[sq] = "." end
  for c in fields[1]:gmatch(".") do
    if c == "/" then
      if file ~= 8 or rank == 0 then return nil, "syntax" end
      rank, file = rank - 1, 0
    elseif c:find("[1-8]") then
      file = file + tonumber(c)
    else
      if not c:find("[pnbrqkPNBRQK]") or file > 7 then return nil, "syntax" end
      board[8 * rank + file] = c
      file = file + 1
    end
  end
  if file ~= 8 or rank ~= 0 then return nil, "syntax" end

  -- the other fields
  if side ~= "w" and side ~= "b" then return nil, "syntax" end
  if castling ~= "-" and castling:find("[^KQkqA-Ha-h]") then return nil, "syntax" end
  if ep ~= "-" and not ep:find("^[a-h][1-8]$") then return nil, "syntax" end
  local halfmove = number(fields[5] or "-")
  if not halfmove or not number(fields[6] or "-") then return nil, "syntax" end
  if count(board, "K") ~= 1 or count(board, "k") ~= 1 then return nil, "kings" end
  for f = 0, 7 do
    if board[f]:lower() == "p" or board[56 + f]:lower() == "p" then return nil, "pawnrank" end
  end
  local white = side == "w"
  local p = {board = board, white_to_move = white, rooks = read_castling(castling, board), halfmove = halfmove}

  -- The en passant square stands only behind a pawn that has just advanced two squares.
  local square = nil
  if ep ~= "-" and ep:sub(2) == (white and "6" or "3") and halfmove == 0 then
    local up, s = white and 8 or -8, 8 * (ep:byte(2) - ("1"):byte()) + ep:byte(1) - ("a"):byte()
    if board[s] == "." and board[s + up] == "." and board[s - up] == man_of("p", not white) then square = s end
  end

  if in_check(board, not white) then return nil, "oppcheck" end
  if not loose then
    local problem = material_problem(board)
    if problem then return nil, problem end
    if square and not check_explained(p, square) then square = nil end
    if not square and in_check(board, white) and not (halfmove > 0 and check_explained(p, nil, true)) then
      if not check_explained(p) then return nil, "checks" end
      p.halfmove = 0   -- only a capture or a pawn move gives this check: the clock starts again
    end
  end
  if square and can_capture_en_passant(p, square) then p.en_passant = square end
  return p
end

-- ---- The static tests ----

-- 1. The material test: has the side that would mate too little material to mate at all?
local function material_test(p, white)
  local b, mater = p.board, not white
  if count(b, man_of("q", mater)) + count(b, man_of("r", mater)) > 0 then return false end
  local knights, bishops = count(b, man_of("n", mater)), count(b, man_of("b", mater))
  if knights + bishops == 0 then return count(b, man_of("p", mater)) == 0 end   -- a king, or a king and pawns
  if count(b, "P") + count(b, "p") > 0 then return false end
  local own_knights, own_bishops = count(b, man_of("n", white)), count(b, man_of("b", white))
  if knights > 0 then   -- one knight: the king must have a bishop, a knight or a rook of its own in its way
    return knights == 1 and bishops == 0 and own_knights + own_bishops + count(b, man_of("r", white)) == 0
  end
  -- bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
  local dark, own_dark = count_on_dark(b, man_of("b", mater)), count_on_dark(b, man_of("b", white))
  if dark > 0 and dark < bishops then return false end
  return own_knights == 0 and (dark > 0 and own_bishops - own_dark or own_dark) == 0
end

-- 2. What the lock detector (lock.lua) reads from this position.
local function pieces_of(p)
  local function set(man)
    local s = 0
    for sq = 0, 63 do if p.board[sq] == man then s = s | 1 << sq end end
    return s
  end
  return {
    white_pawns = set("P"), black_pawns = set("p"), white_king = set("K"), black_king = set("k"),
    white_bishops = set("B"), black_bishops = set("b"), white_knights = set("N"), black_knights = set("n"),
    white_rooks = set("R"), black_rooks = set("r"), white_queens = set("Q"), black_queens = set("q"),
    white_to_move = p.white_to_move, en_passant = p.en_passant ~= nil,
    white_castles = (p.rooks.K or p.rooks.Q) ~= nil, black_castles = (p.rooks.k or p.rooks.q) ~= nil,
  }
end

-- Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
-- move while an en passant capture stood, and a step out of a pawn's check. While an en passant
-- capture stands they are not asked.
local function tests_change(p, q)
  if q.en_passant then return false end
  local king, pawn = square_of(p.board, man_of("k", p.white_to_move)), man_of("p", not p.white_to_move)
  local ahead = king // 8 + (p.white_to_move and 1 or -1)
  local pawn_check = at(p.board, king % 8 - 1, ahead) == pawn or at(p.board, king % 8 + 1, ahead) == pawn
  return q.halfmove == 0 or p.en_passant ~= nil or pawn_check
end

-- ---- The searches ----

-- What a search keeps: the side asked about (white), the moves it may play (budget), where the
-- repetition rule ends the game (drawn: the keys of the positions), the positions met, with their
-- halfmove clocks (seen), the moves played so far (nodes) and why it fails, once it does (reason).
local function new_search(white, budget, drawn)
  return {white = white, budget = budget, drawn = drawn or {}, seen = {}, nodes = 0, reason = "budget"}
end

local function fails(s, why)
  s.reason = why
  return false
end

-- 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
-- from this position end without a mate, within `depth` plies? changed: can the static tests say
-- something new here?
local function domino(s, p, depth, changed)
  local now = key(p)
  if s.drawn[now] or s.seen[now] then return true end
  s.seen[now] = p.halfmove
  if changed and (material_test(p, s.white) or lock.locked(pieces_of(p), s.white)) then return true end
  local moves = arbiter.legal_moves(p)
  if #moves == 0 then   -- a mate of the side asked about; if not, a stalemate or a mate of the other side
    return not in_check(p.board, s.white) or fails(s, "mate")
  end
  if depth == 0 then return fails(s, "horizon") end
  for _, m in ipairs(moves) do
    if s.nodes == s.budget then return fails(s, "budget") end
    s.nodes = s.nodes + 1
    local q = arbiter.after_move(p, m)
    if not domino(s, q, depth - 1, tests_change(p, q)) then return false end
  end
  return true
end

-- 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
-- move starts the clock again; what can follow that move the ladder says. Does every line from this
-- position end without a mate, and with every such move leading where no mate can follow? bound: the
-- clock bound (clock.lua), or nil; dead: the positions after such moves where none can.
local function outlasts(s, p, move_rule, bound, dead)
  local now = key(p)
  -- met with as many plies left, or more
  if s.drawn[now] or (s.seen[now] or move_rule) <= p.halfmove then return true end
  s.seen[now] = p.halfmove
  if bound and not bound:in_time(p.board, p.white_to_move, move_rule - p.halfmove) then return true end
  local moves = arbiter.legal_moves(p)
  for _, quiet in ipairs({false, true}) do   -- the captures and pawn moves first
    for _, m in ipairs(moves) do
      local q = arbiter.after_move(p, m)
      if q.halfmove > 0 == quiet then
        if s.nodes >= s.budget then return fails(s, "budget") end
        s.nodes = s.nodes + 1
        if q.white_to_move == s.white and in_check(q.board, s.white) and #arbiter.legal_moves(q) == 0 then return fails(s, "mate") end
        if quiet then
          if not outlasts(s, q, move_rule, bound, dead) then return false end
        elseif not dead[key(q)] then
          local proof = arbiter.cannot_be_mated(q, s.white)
          s.nodes = s.nodes + proof.nodes
          if not proof.proven then return fails(s, "horizon") end
          dead[key(q)] = true
        end
      end
    end
  end
  return true
end

-- 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
-- of them a move after any move of the side asked about. Not asked while that side may castle, nor
-- where the game is over.
local function stuck_mater(p, white)
  local rooks = p.rooks
  if p.white_to_move ~= white or rooks[man_of("k", white)] or rooks[man_of("q", white)] then return false end
  for kind in ("nbrq"):gmatch(".") do if square_of(p.board, man_of(kind, not white)) then return false end end
  for _, m in ipairs(arbiter.legal_moves(p)) do
    if #arbiter.legal_moves(arbiter.after_move(p, m)) > 0 then return false end
  end
  return true
end

-- The ladder. drawn: where the repetition rule ends the game; changed: can the static tests say
-- something new here?
local function prove(p, white, move_rule, drawn, changed)
  if changed and material_test(p, white) then return {proven = true, reason = "material", nodes = 0} end
  local pieces = pieces_of(p)
  if changed and lock.locked(pieces, white) or lock.stalemated_flagged(pieces, white) then
    return {proven = true, reason = "lock", nodes = 0}
  end
  local first = new_search(white, DOMINO_NODES)
  if domino(first, p, DOMINO_PLIES) then return {proven = true, reason = "domino", nodes = first.nodes} end
  local last, nodes, proven = first, first.nodes, false
  if first.reason ~= "mate" then
    if stuck_mater(p, white) then return {proven = true, reason = "stuck", nodes = nodes} end
    last = new_search(white, DEEP_NODES)
    proven = domino(last, p, DEEP_PLIES)
    nodes = nodes + last.nodes
    if proven then return {proven = true, reason = "deep", nodes = nodes} end
  elseif nodes == 0 then
    return {proven = false, reason = "mate", nodes = 0}   -- mated already
  end
  if move_rule > 0 and p.halfmove + RULE_PLIES >= move_rule then
    last = new_search(white, RULE_NODES, drawn)
    local bound = next(p.rooks) == nil and clock.new(p.board, white) or nil
    proven = p.halfmove >= move_rule or outlasts(last, p, move_rule, bound, {})
    nodes = nodes + math.min(last.nodes, RULE_NODES)
  elseif next(drawn) then
    last = new_search(white, first.reason == "mate" and DOMINO_NODES or DEEP_NODES, drawn)
    proven = domino(last, p, DEEP_PLIES)
    nodes = nodes + last.nodes
  end
  return {proven = proven, reason = proven and "rules" or last.reason, nodes = nodes}
end

--- Can White (white = true) or Black never be mated, whatever legal moves are played?
---@param p Position
---@param white boolean
---@param move_rule integer?    the plies without a capture or a pawn move at which the game ends by itself
---                             (150 or 100); none: it does not
---@return Proof
function arbiter.cannot_be_mated(p, white, move_rule)
  return prove(p, white, move_rule or 0, {}, true)
end

-- ---- A game ----

---@class Game
---@field position Position
---@field result string            "ongoing" until the game ends
---@field ply integer              plies played
---@field repetitions integer      how many times the position has occurred
---@field white_down_at integer?   the ply at which each side was proven unable to mate
---@field black_down_at integer?
local Game = {}
Game.__index = Game

--- A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
--- rules.fifty_moves; and at fivefold repetition, or at threefold with rules.threefold.
---@param position Position
---@param rules { fifty_moves: boolean?, threefold: boolean? }?
---@return Game
function arbiter.new_game(position, rules)
  local g = setmetatable({
    position = position, rules = rules or {}, result = "ongoing", ply = 0, repetitions = 1,
    history = {key(position)},   -- the positions since the last capture or pawn move
  }, Game)
  g:judge(true)
  return g
end

--- Plays a move and brings the result up to date; false when it is not legal or the game is over.
---@param move Move
---@return boolean
function Game:play(move)
  if self.result ~= "ongoing" then return false end
  local legal = false
  for _, m in ipairs(arbiter.legal_moves(self.position)) do
    if m.from == move.from and m.to == move.to and m.promotion == move.promotion then legal = true end
  end
  if not legal then return false end
  local before = self.position
  self.position = arbiter.after_move(before, move)
  self.ply = self.ply + 1
  -- A position before a capture or a pawn move can never come back.
  if self.position.halfmove == 0 then self.history = {} end
  local now = key(self.position)
  table.insert(self.history, now)
  self.repetitions = 0
  for _, earlier in ipairs(self.history) do
    if earlier == now then self.repetitions = self.repetitions + 1 end
  end
  self:judge(tests_change(before, self.position))
  return true
end

-- How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
-- a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
-- the game. changed: can the static tests say something new?
function Game:judge(changed)
  local p, rules = self.position, self.rules
  if #arbiter.legal_moves(p) == 0 then
    if not in_check(p.board, p.white_to_move) then self.result = "stalemate"
    else self.result = p.white_to_move and "black checkmates" or "white checkmates" end
    return
  end
  local move_rule, repetition = rules.fifty_moves and 100 or 150, rules.threefold and 3 or 5
  local times, drawn = {}, {}   -- the positions before this one, and those that need to occur only once more
  for i = 1, #self.history - 1 do
    local earlier = self.history[i]
    times[earlier] = (times[earlier] or 0) + 1
    if times[earlier] >= repetition - 1 then drawn[earlier] = true end
  end
  if not self.white_down_at and prove(p, false, move_rule, drawn, changed).proven then self.white_down_at = self.ply end
  if not self.black_down_at and prove(p, true, move_rule, drawn, changed).proven then self.black_down_at = self.ply end
  if p.halfmove >= move_rule then
    self.result = rules.fifty_moves and "50-move rule" or "75-move rule"
  elseif self.repetitions >= repetition then
    self.result = rules.threefold and "threefold repetition" or "fivefold repetition"
  elseif self.white_down_at and self.black_down_at then
    self.result = "dead position"
  end
end

--- May the player to move claim a draw (the 50-move rule or threefold repetition)?
---@return boolean
function Game:can_claim()
  return self.result == "ongoing" and (self.position.halfmove >= 100 or self.repetitions >= 3)
end

--- The result if the flag of White (white = true) or Black falls now, or that side resigns.
---@param white boolean
---@param resigns boolean?
---@return string
function Game:verdict(white, resigns)
  if self.result ~= "ongoing" then return self.result end
  local opponent_down_at = self.white_down_at
  if white then opponent_down_at = self.black_down_at end
  if opponent_down_at then return resigns and "draw on resignation" or "draw on time" end   -- it can never mate
  return (white and "black wins " or "white wins ") .. (resigns and "by resignation" or "on time")
end

return arbiter
