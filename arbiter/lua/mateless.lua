-- Mateless's arbiter: can this side still be mated? On the standard library only (Lua 5.3 or later); see ../README.md.
-- Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in a table filled
-- as it is needed. A set of squares is an integer, bit 0 = a1. The numbers with names stand in the code as numbers.
-- ==== 1. Pieces, colours, squares ====

-- A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
-- BLACK = 0, WHITE = 8
-- PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6
-- NO_SQUARE = -1
-- MAX_MOVES = 256

-- A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
-- FLAG_CASTLE = 1, FLAG_EN_PASSANT = 2, FLAG_DOUBLE = 4, FLAG_PROMOTION = 8
local PROMOTIONS = {
  [0] = 3, 5, 6, 4
}

-- ==== 2. Bitboards ====

local ALL <const> = 0xFFFFFFFFFFFFFFFF
local FILE_A <const> = 0x0101010101010101
local FILE_H <const> = 0x8080808080808080
local FILE_AB <const> = 0x0303030303030303
local FILE_GH <const> = 0xC0C0C0C0C0C0C0C0
local RANK_1 <const> = 255
local RANK_3 <const> = 0x0000000000FF0000
local RANK_6 <const> = 0x0000FF0000000000
local RANK_8 <const> = 0xFF00000000000000
local DARK_SQUARES <const> = 0xAA55AA55AA55AA55   -- a1 is dark

-- The two squares beside every square of the set.
local function sideways(w)
  return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H)
end

-- Every square of the set and its eight neighbours.
local function zone(w)
  local v = w | (w << 8) | (w >> 8)
  return v | ((v << 1) & ~FILE_A) | ((v >> 1) & ~FILE_H)
end

-- The tables, filled once by build_tables.

-- Magic numbers, found once by random search; building the tables checks every one of them.

-- The squares from sq on in one direction, up to and with the first one of occ.

-- The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.

local function zeros(n, value)
  local a = {}
  if value == nil then value = 0 end
  for i = 0, n - 1 do a[i] = value end
  return a
end

local LSB_OF = {
  [0] = 0, 1, 2, 53, 3, 7, 54, 27, 4, 38, 41, 8, 34, 55, 48, 28, 62, 5, 39, 46, 44, 42, 22, 9, 24, 35, 59, 56, 49, 18, 29, 11,
  63, 52, 6, 26, 37, 40, 33, 47, 61, 45, 43, 21, 23, 58, 17, 10, 51, 25, 36, 32, 60, 20, 57, 16, 50, 31, 19, 15, 30, 14, 13, 12
}
-- The lowest square of a set that is not empty.
local function lsb(w) return LSB_OF[((w & -w) * 0x022FDD63CC95386D) >> 58] end

local function count(w)
  w = w - ((w >> 1) & 0x5555555555555555)
  w = (w & 0x3333333333333333) + ((w >> 2) & 0x3333333333333333)
  return (((w + (w >> 4)) & 0x0F0F0F0F0F0F0F0F) * 0x0101010101010101) >> 56
end

-- The squares a rook or bishop on sq attacks, the board occupied as occ.
local function rays(sq, steps, occ)
  local w = 0
  for i = 1, #steps, 2 do
    local f, r = (sq & 7) + steps[i], (sq >> 3) + steps[i + 1]
    while f >= 0 and f < 8 and r >= 0 and r < 8 do
      w = w | 1 << (8 * r + f)
      if occ >> (8 * r + f) & 1 ~= 0 then break end
      f, r = f + steps[i], r + steps[i + 1]
    end
  end
  return w
end

-- The squares a man on sq hops to by these steps.
local function hops(sq, steps)
  local w = 0
  for i = 1, #steps, 2 do
    local f, r = (sq & 7) + steps[i], (sq >> 3) + steps[i + 1]
    if f >= 0 and f < 8 and r >= 0 and r < 8 then w = w | 1 << (8 * r + f) end
  end
  return w
end

local ROOK_STEPS, BISHOP_STEPS = {1, 0, -1, 0, 0, 1, 0, -1}, {1, 1, -1, -1, 1, -1, -1, 1}
local knight_from, king_from, white_pawn_from, black_pawn_from = {}, {}, {}, {}
local ROOK_FROM, BISHOP_FROM = {}, {}   -- a slider's attacks from each square, by the men that stand on its lines
local rook_mask, bishop_mask, rook_open, bishop_open = {}, {}, {}, {}
local between, line_of = zeros(4096), zeros(4096)   -- [a << 6 | b]: the squares between a and b, the whole line
do
  -- The squares on a slider's lines whose men can stop it: all but the last of each.
  local function inner(sq, steps)
    local w = 0
    for i = 1, 8, 2 do
      local step = {steps[i], steps[i + 1]}
      local ray = rays(sq, step, 0)
      for s = 0, 63 do if ray >> s & 1 ~= 0 and hops(s, step) ~= 0 then w = w | 1 << s end end
    end
    return w
  end
  for sq = 0, 63 do
    knight_from[sq] = hops(sq, {1, 2, 2, 1, 2, -1, 1, -2, -1, -2, -2, -1, -2, 1, -1, 2})
    king_from[sq] = hops(sq, ROOK_STEPS) | hops(sq, BISHOP_STEPS)
    white_pawn_from[sq], black_pawn_from[sq] = hops(sq, {1, 1, -1, 1}), hops(sq, {1, -1, -1, -1})
    ROOK_FROM[sq], BISHOP_FROM[sq] = {}, {}
    rook_mask[sq], bishop_mask[sq] = inner(sq, ROOK_STEPS), inner(sq, BISHOP_STEPS)
    rook_open[sq], bishop_open[sq] = rays(sq, ROOK_STEPS, 0), rays(sq, BISHOP_STEPS, 0)
  end
  for a = 0, 63 do
    for i = 0, 3 do
      local from, at = i < 2 and ROOK_STEPS or BISHOP_STEPS, i % 2 * 4
      local steps = {from[at + 1], from[at + 2], from[at + 3], from[at + 4]}
      local line = rays(a, steps, 0)
      for b = 0, 63 do
        if line >> b & 1 ~= 0 then
          line_of[a << 6 | b] = line | 1 << a
          between[a << 6 | b] = rays(a, steps, 1 << b) & rays(b, steps, 1 << a)
        end
      end
    end
  end
end
local function rook_miss(sq, occ)
  local w = rays(sq, ROOK_STEPS, occ)
  ROOK_FROM[sq][occ & rook_mask[sq]] = w
  return w
end
local function bishop_miss(sq, occ)
  local w = rays(sq, BISHOP_STEPS, occ)
  BISHOP_FROM[sq][occ & bishop_mask[sq]] = w
  return w
end
local function rook_from(sq, occ) return ROOK_FROM[sq][occ & rook_mask[sq]] or rook_miss(sq, occ) end
local function bishop_from(sq, occ) return BISHOP_FROM[sq][occ & bishop_mask[sq]] or bishop_miss(sq, occ) end

-- A set of positions, each with a small tag.
local function set_clear(s) s.tags = {} end
-- The tag of the position, or -1 when it is not in the set; then it is added with `tag`.
local function set_put(s, k, at, tag)
  local tags, code = s.tags, k[at]
  local before = tags[code]
  if before then return before end
  tags[code] = tag
  return -1
end
local function set_tag(s, k, at, tag) s.tags[k[at]] = tag end

-- The exact code of a position: equal codes are equal positions.
local pack = string.pack
local function write_code(p, out, at)
  local b = p.bb
  local bishops, queens, rooks = b[6] | b[14], b[3] | b[11], b[5] | b[13]
  out[at] = pack("i8i8i8i8i4", b[1] | b[9] | queens | rooks, b[2] | b[10] | queens | bishops, b[4] | b[12] | rooks | bishops, b[8],
    p.side | p.castling << 4 | (p.en_passant + 1) << 8)
end
local function same_code(k, i, j) return k[i] == k[j] end

-- ==== 3. The position ====

local function new_position()
  return {
    bb = zeros(16),   -- the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    side = 0,   -- the side to move
    en_passant = 0,   -- the en passant square, only while a legal capture onto it exists
    halfmove = 0,   -- plies since the last capture or pawn move
    castling = 0,   -- rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    board = zeros(64),   -- the man on each square
    rights_at = zeros(64),   -- the rights lost when a man leaves or lands on a square
    castling_rook = zeros(4),   -- the square of each right's rook
  }
end

local function copy_position(to, from)
  to.side = from.side
  to.en_passant = from.en_passant
  to.halfmove = from.halfmove
  to.castling = from.castling
  for i = 0, 15 do
    to.bb[i] = from.bb[i]
  end
  for i = 0, 63 do
    to.board[i] = from.board[i]
  end
  for i = 0, 63 do
    to.rights_at[i] = from.rights_at[i]
  end
  for i = 0, 3 do
    to.castling_rook[i] = from.castling_rook[i]
  end
end

-- ==== 4. Attacks ====

-- Does colour `by` attack sq, with the board occupied as occ?
local function attacked_by(p, sq, by, occ)
  local pawn = by == 8 and black_pawn_from[sq] or white_pawn_from[sq]
  if (pawn & p.bb[by | 1]) ~= 0 then
    return true
  end
  if (knight_from[sq] & p.bb[by | 4]) ~= 0 then
    return true
  end
  if (king_from[sq] & p.bb[by | 2]) ~= 0 then
    return true
  end
  local queens = p.bb[by | 3]
  local rooks = p.bb[by | 5] | queens
  local bishops = p.bb[by | 6] | queens
  if (rook_open[sq] & rooks) ~= 0 and ((ROOK_FROM[sq][occ & rook_mask[sq]] or rook_miss(sq, occ)) & rooks) ~= 0 then
    return true
  end
  return (bishop_open[sq] & bishops) ~= 0 and ((BISHOP_FROM[sq][occ & bishop_mask[sq]] or bishop_miss(sq, occ)) & bishops) ~= 0
end

-- Is the side to move in check?
local function in_check(p)
  return attacked_by(p, lsb(p.bb[p.side | 2]), p.side ~ 8, p.bb[8] | p.bb[0])
end

-- Every square colour `by` attacks, or defends, with the board occupied as occ.
local function attacks_of(bb, by, occ)
  local a = (by == 8 and sideways(bb[by | 1] << 8) or sideways(bb[by | 1] >> 8)) | king_from[lsb(bb[by | 2])]
  local n = bb[by | 4]
  if n ~= 0 then
    local one = ((n << 1) & ~FILE_A) | ((n >> 1) & ~FILE_H)
    local two = ((n << 2) & ~FILE_AB) | ((n >> 2) & ~FILE_GH)
    a = a | (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
  end
  local r = bb[by | 5] | bb[by | 3]
  while r ~= 0 do
    a = a | rook_from(LSB_OF[((r & -r) * 0x022FDD63CC95386D) >> 58], occ)
    r = r & (r - 1)
  end
  local b = bb[by | 6] | bb[by | 3]
  while b ~= 0 do
    a = a | bishop_from(LSB_OF[((b & -b) * 0x022FDD63CC95386D) >> 58], occ)
    b = b & (b - 1)
  end
  return a
end

-- Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
local function en_passant_legal(p, from, to)
  local us = p.side
  local them = us ~ 8
  local king = lsb(p.bb[us | 2])
  local captured = 1 << (to ~ 8)
  local occ = ((p.bb[8] | p.bb[0]) & ~(1 << from) & ~captured) | (1 << to)
  local pawn = us == 8 and white_pawn_from[king] or black_pawn_from[king]
  if (pawn & p.bb[them | 1] & ~captured) ~= 0 then
    return false
  end
  if (knight_from[king] & p.bb[them | 4]) ~= 0 then
    return false
  end
  local queens = p.bb[them | 3]
  if ((ROOK_FROM[king][occ & rook_mask[king]] or rook_miss(king, occ)) & (p.bb[them | 5] | queens)) ~= 0 then
    return false
  end
  return ((BISHOP_FROM[king][occ & bishop_mask[king]] or bishop_miss(king, occ)) & (p.bb[them | 6] | queens)) == 0
end

-- Can a pawn of the side to move legally capture onto sq en passant?
local function can_capture_en_passant(p, sq)
  local w = (p.side == 8 and black_pawn_from[sq] or white_pawn_from[sq]) & p.bb[p.side | 1]
  while w ~= 0 do
    if en_passant_legal(p, LSB_OF[((w & -w) * 0x022FDD63CC95386D) >> 58], sq) then
      return true
    end
    w = w & (w - 1)
  end
  return false
end

-- ==== 5. Legal moves ====

-- What the moves of a position have in common: the king to move, how many men check it (2: two or
-- more), the squares that answer a check (all of them when there is none), and the pinned men.
local function look(p, c)
  local us = p.side
  local them = us ~ 8
  local king = lsb(p.bb[us | 2])
  local occ = p.bb[8] | p.bb[0]
  local queens = p.bb[them | 3]
  local rooks = p.bb[them | 5] | queens
  local bishops = p.bb[them | 6] | queens
  local pawn = us == 8 and white_pawn_from[king] or black_pawn_from[king]
  local check = (knight_from[king] & p.bb[them | 4]) | (pawn & p.bb[them | 1])
  local pinned = 0
  local snipers = (rook_open[king] & rooks) | (bishop_open[king] & bishops)
  while snipers ~= 0 do   -- sliders on a line with the king: a check, or a pin when one man stands between
    local s = LSB_OF[((snipers & -snipers) * 0x022FDD63CC95386D) >> 58]
    local on_line = between[(king << 6) | s] & occ
    snipers = snipers & (snipers - 1)
    if on_line == 0 then
      check = check | (1 << s)
    elseif not ((on_line & (on_line - 1)) ~= 0) then
      pinned = pinned | (on_line & p.bb[us])
    end
  end
  c.king = king
  c.pinned = pinned
  c.checks = check == 0 and 0 or (check & (check - 1)) ~= 0 and 2 or 1
  c.evade = check == 0 and ALL or (check & (check - 1)) ~= 0 and 0 or (between[(king << 6) | LSB_OF[((check & -check) * 0x022FDD63CC95386D) >> 58]] | check)
end

-- Is the way free for the king on `king` to castle with its rook on `rook`?
local function castling_open(occ, king, rook)
  local rank = king & 56
  local king_to = rank | (rook > king and 6 or 2)
  local rook_to = rank | (rook > king and 5 or 3)
  local way = between[(king << 6) | king_to] | between[(rook << 6) | rook_to] | (1 << king_to) | (1 << rook_to)
  return (way & occ & ~(1 << king) & ~(1 << rook)) == 0
end

-- And safe? attacks: what the other side attacks, the king off the board; it gives no check.
local function castling_safe(p, king, rook, attacks)
  local them = p.side ~ 8
  local rank = king & 56
  local king_to = rank | (rook > king and 6 or 2)
  local rook_to = rank | (rook > king and 5 or 3)
  if ((between[(king << 6) | king_to] | (1 << king_to)) & attacks) ~= 0 then
    return false
  end
  -- the rook may have stood in a rook's way
  local after = ((p.bb[8] | p.bb[0]) & ~(1 << king) & ~(1 << rook)) | (1 << king_to) | (1 << rook_to)
  return ((ROOK_FROM[king_to][after & rook_mask[king_to]] or rook_miss(king_to, after)) & (p.bb[them | 5] | p.bb[them | 3])) == 0
end

-- The legal targets of the king of the side to move: its steps and its castlings.
local function king_targets(p, c)
  local us = p.side
  local king = c.king
  local occ = p.bb[8] | p.bb[0]
  local targets = king_from[king] & ~p.bb[us]
  local castles = 0
  if p.castling ~= 0 and c.checks == 0 then
    local first = us == 8 and 0 or 2
    for i = first, first + 2 - 1 do
      if ((p.castling >> i) & 1) ~= 0 and castling_open(occ, king, p.castling_rook[i]) then
        castles = castles | (1 << p.castling_rook[i])
      end
    end
  end
  if (targets | castles) == 0 then
    return 0
  end
  local attacks = attacks_of(p.bb, us ~ 8, occ & ~(1 << king))
  targets = targets & ~attacks
  while castles ~= 0 do
    local rook = LSB_OF[((castles & -castles) * 0x022FDD63CC95386D) >> 58]
    castles = castles & (castles - 1)
    if castling_safe(p, king, rook, attacks) then
      targets = targets | (1 << rook)
    end
  end
  return targets
end

-- The legal targets of the man on from, a man of the side to move.
local function targets_of(p, from, c)
  local kind = p.board[from] & 7
  local us = p.side
  if kind == 2 then
    return king_targets(p, c)
  end
  local allowed = c.evade
  if (c.pinned & (1 << from)) ~= 0 then
    allowed = allowed & line_of[(c.king << 6) | from]
  end
  if kind == 1 then
    local white = us == 8
    local empty = ~(p.bb[8] | p.bb[0])
    local one = (white and ((1 << from) << 8) or ((1 << from) >> 8)) & empty
    local two = (white and ((one & (white and RANK_3 or RANK_6)) << 8) or ((one & (white and RANK_3 or RANK_6)) >> 8)) & empty
    local hits = white and white_pawn_from[from] or black_pawn_from[from]
    local targets = (one | two | (hits & p.bb[us ~ 8])) & allowed
    if p.en_passant ~= -1 and (hits & (1 << p.en_passant)) ~= 0 and en_passant_legal(p, from, p.en_passant) then
      targets = targets | (1 << p.en_passant)
    end
    return targets
  end
  allowed = allowed & ~p.bb[us]
  if kind == 4 then
    return knight_from[from] & allowed
  end
  if kind == 6 then
    return bishop_from(from, p.bb[8] | p.bb[0]) & allowed
  end
  if kind == 5 then
    return rook_from(from, p.bb[8] | p.bb[0]) & allowed
  end
  return (rook_from(from, p.bb[8] | p.bb[0]) | bishop_from(from, p.bb[8] | p.bb[0])) & allowed
end

-- The flags of the move from -> to of a man of this kind.
local function flags_of(p, kind, from, to)
  if kind == 1 then
    if to == p.en_passant then
      return 2
    end
    if to == from + 16 or from == to + 16 then
      return 4
    end
    return (to < 8 or to > 55) and 8 or 0
  end
  if kind == 2 and (p.bb[p.side] & (1 << to)) ~= 0 then
    return 1
  end
  return 0
end

-- The pawns of the side to move that no move is left to, pins and checks aside.
local function stuck_pawns(p)
  if p.en_passant ~= -1 then
    return 0
  end
  local empty = ~(p.bb[8] | p.bb[0])
  local enemies = p.bb[p.side ~ 8]
  local free = p.side == 8 and ((empty >> 8) | sideways(enemies >> 8)) or ((empty << 8) | sideways(enemies << 8))
  return p.bb[p.side | 1] & ~free
end

-- Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
-- promotion once), and returns how many they are.
local function write_moves(p, out, at)
  local c = {}
  look(p, c)
  local n = at
  local own = p.bb[p.side] & ~stuck_pawns(p)
  while own ~= 0 do
    local from = LSB_OF[((own & -own) * 0x022FDD63CC95386D) >> 58]
    local kind = p.board[from] & 7
    local targets = targets_of(p, from, c)
    own = own & (own - 1)
    while targets ~= 0 do
      local to = LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58]
      targets = targets & (targets - 1)
      out[n] = from | (to << 6) | (flags_of(p, kind, from, to) << 12)
      n = n + 1
    end
  end
  return n - at
end

-- The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
local function legal_moves(p, out)
  return write_moves(p, out, 0)
end

-- How many legal moves there are, each promotion counted.
local function count_moves(p)
  local c = {}
  look(p, c)
  local n = 0
  local own = p.bb[p.side]
  local pawns = p.bb[p.side | 1] & ~c.pinned
  if p.en_passant == -1 then   -- the pawns that are not pinned, all at once
    local white = p.side == 8
    local empty = ~(p.bb[8] | p.bb[0])
    local enemies = p.bb[p.side ~ 8]
    local last = white and RANK_8 or RANK_1
    local one = (white and (pawns << 8) or (pawns >> 8)) & empty
    local two = (white and ((one & (white and RANK_3 or RANK_6)) << 8) or ((one & (white and RANK_3 or RANK_6)) >> 8)) & empty & c.evade
    local up = white and (pawns << 8) or (pawns >> 8)
    local left = (up >> 1) & ~FILE_H & enemies & c.evade
    local right = (up << 1) & ~FILE_A & enemies & c.evade
    one = one & c.evade
    n = count(one) + count(two) + count(left) + count(right)
    if ((one | left | right) & last) ~= 0 then
      n = n + 3 * (count(one & last) + count(left & last) + count(right & last))
    end
    own = own & ~pawns
  end
  while own ~= 0 do
    local from = LSB_OF[((own & -own) * 0x022FDD63CC95386D) >> 58]
    local targets = targets_of(p, from, c)
    own = own & (own - 1)
    n = n + count(targets)
    if (p.board[from] & 7) == 1 then
      n = n + 3 * count(targets & (RANK_1 | RANK_8))
    end
  end
  return n
end

-- How the side to move stands: PLAYING while it has a legal move.
-- PLAYING = 0, STALEMATED = 1, MATED = 2
local function standing(p)
  local c = {}
  look(p, c)
  local us = p.side
  local own = p.bb[us]
  local occ = p.bb[8] | p.bb[0]
  if c.checks == 0 then   -- out of check, any move of a man that is not pinned will do: no attack map needed
    local free = ~c.pinned
    local pawns = p.bb[us | 1] & free
    if ((us == 8 and (pawns << 8) or (pawns >> 8)) & ~occ) ~= 0 then
      return 0
    end
    local w = p.bb[us | 4] & free
    while w ~= 0 do
      if (knight_from[LSB_OF[((w & -w) * 0x022FDD63CC95386D) >> 58]] & ~own) ~= 0 then
        return 0
      end
      w = w & (w - 1)
    end
    w = (p.bb[us | 6] | p.bb[us | 3]) & free
    while w ~= 0 do
      if (bishop_from(LSB_OF[((w & -w) * 0x022FDD63CC95386D) >> 58], occ) & ~own) ~= 0 then
        return 0
      end
      w = w & (w - 1)
    end
    w = (p.bb[us | 5] | p.bb[us | 3]) & free
    while w ~= 0 do
      if (rook_from(LSB_OF[((w & -w) * 0x022FDD63CC95386D) >> 58], occ) & ~own) ~= 0 then
        return 0
      end
      w = w & (w - 1)
    end
  end
  if king_targets(p, c) ~= 0 then
    return 0
  end
  if c.checks == 2 and p.en_passant == -1 then
    return 2
  end
  local rest = own & ~stuck_pawns(p) & ~(1 << c.king)
  while rest ~= 0 do
    if targets_of(p, LSB_OF[((rest & -rest) * 0x022FDD63CC95386D) >> 58], c) ~= 0 then
      return 0
    end
    rest = rest & (rest - 1)
  end
  return c.checks > 0 and 2 or 1
end

-- ==== 6. Moves made and taken back ====

-- Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
-- unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
local function make(p, move, promotion)
  local from = move & 63
  local to = (move >> 6) & 63
  local flags = move >> 12
  local us = p.side
  local them = us ~ 8
  local man = p.board[from]
  local captured = 0
  local castling = p.castling
  local halfmove = p.halfmove
  local en_passant = p.en_passant
  local f = 1 << from
  local t = 1 << to
  if (flags & 1) ~= 0 then
    local rook = us | 5
    local rank = from & 56
    local king_to = rank | (to > from and 6 or 2)
    local rook_to = rank | (to > from and 5 or 3)
    p.bb[man] = p.bb[man] ~ f ~ (1 << king_to)
    p.bb[rook] = p.bb[rook] ~ t ~ (1 << rook_to)
    p.bb[us] = p.bb[us] ~ f ~ t ~ (1 << king_to) ~ (1 << rook_to)
    p.board[from] = 0
    p.board[to] = 0
    p.board[king_to] = man
    p.board[rook_to] = rook
    p.halfmove = halfmove + 1
  else
    captured = p.board[to]
    if captured ~= 0 then
      p.bb[captured] = p.bb[captured] ~ t
      p.bb[them] = p.bb[them] ~ t
    elseif (flags & 2) ~= 0 then
      p.bb[them | 1] = p.bb[them | 1] ~ (1 << (to ~ 8))
      p.bb[them] = p.bb[them] ~ (1 << (to ~ 8))
      p.board[to ~ 8] = 0
    end
    local now = (flags & 8) ~= 0 and (us | promotion) or man
    p.bb[man] = p.bb[man] ~ f
    p.bb[now] = p.bb[now] ~ t
    p.bb[us] = p.bb[us] ~ (f | t)
    p.board[from] = 0
    p.board[to] = now
    p.halfmove = (captured ~= 0 or (man & 7) == 1) and 0 or (halfmove + 1)
  end
  if castling ~= 0 then
    p.castling = castling & ~(p.rights_at[from] | p.rights_at[to])
  end
  p.side = them
  p.en_passant = -1
  if (flags & 4) ~= 0 and can_capture_en_passant(p, (from + to) >> 1) then
    p.en_passant = (from + to) >> 1
  end
  return move | (man << 16) | (captured << 20) | (castling << 24) | ((en_passant + 1) << 28) | (halfmove << 35)
end

-- Takes back a move, from what make returned.
local function unmake(p, undo)
  local low = undo & 0x000000000FFFFFFF
  local from = low & 63
  local to = (low >> 6) & 63
  local flags = (low >> 12) & 15
  local man = (low >> 16) & 15
  local captured = (low >> 20) & 15
  local them = p.side
  local us = them ~ 8
  local f = 1 << from
  local t = 1 << to
  if (flags & 1) ~= 0 then
    local rook = us | 5
    local rank = from & 56
    local king_to = rank | (to > from and 6 or 2)
    local rook_to = rank | (to > from and 5 or 3)
    p.bb[man] = p.bb[man] ~ f ~ (1 << king_to)
    p.bb[rook] = p.bb[rook] ~ t ~ (1 << rook_to)
    p.bb[us] = p.bb[us] ~ f ~ t ~ (1 << king_to) ~ (1 << rook_to)
    p.board[king_to] = 0
    p.board[rook_to] = 0
    p.board[from] = man
    p.board[to] = rook
  else
    p.bb[p.board[to]] = p.bb[p.board[to]] ~ t
    p.bb[man] = p.bb[man] ~ f
    p.bb[us] = p.bb[us] ~ (f | t)
    p.board[from] = man
    p.board[to] = captured
    if captured ~= 0 then
      p.bb[captured] = p.bb[captured] ~ t
      p.bb[them] = p.bb[them] ~ t
    elseif (flags & 2) ~= 0 then
      p.bb[them | 1] = p.bb[them | 1] ~ (1 << (to ~ 8))
      p.bb[them] = p.bb[them] ~ (1 << (to ~ 8))
      p.board[to ~ 8] = them | 1
    end
  end
  p.side = us
  p.castling = (low >> 24) & 15
  p.en_passant = ((undo >> 28) & 127) - 1
  p.halfmove = undo >> 35
end

-- The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
local function lines_of(p, depth, moves, at)
  if depth == 1 then
    return count_moves(p)
  end
  local n = write_moves(p, moves, at)
  local lines = 0
  for i = at, at + n - 1 do
    local choices = ((moves[i] >> 12) & 8) ~= 0 and 4 or 1
    for c = 0, choices - 1 do
      local undo = make(p, moves[i], PROMOTIONS[c])
      lines = lines + lines_of(p, depth - 1, moves, at + 256)
      unmake(p, undo)
    end
  end
  return lines
end

local function perft(p, depth)
  if depth <= 0 then
    return 1
  end
  local moves = zeros(256 * depth)
  local lines = lines_of(p, depth, moves, 0)
  return lines
end

-- ==== 7. The code of a position, and sets of positions ====

-- The exact code of a position, four words: three bit planes of the kinds and one of the white men.
-- The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
-- and with Black to move the last word is turned over. Equal codes are equal positions.
-- WORDS = 4

-- A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
-- a new generation. A slot is generation << 16 | tag and the four words of the code.
-- SLOT = 5, FIRST_BITS = 8

-- Where in a table of 1 << bits slots the search for a code begins.

-- The slot of the code k[at..]: its own, or the free one where it goes.

-- Twice the slots: the positions move into the other table, under a new generation.

-- The tag of the code, or -1 when it is not in the set; then it is added with `tag`.

-- A new tag for a code of the set.

-- ==== 8. The static tests: the sides that can never be mated ====

-- The side asked about is the one that is to be proven unable to be mated (the flagged side); the
-- other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
-- these bits.
-- ASK_WHITE = 1, ASK_BLACK = 2, ASK_BOTH = 3

-- The material test: has the mater of `flagged` too little material to mate at all?
local function material_test(p, flagged)
  local mater = flagged ~ 8
  if (p.bb[mater | 5] | p.bb[mater | 3]) ~= 0 then
    return false
  end
  local knights = p.bb[mater | 4]
  local bishops = p.bb[mater | 6]
  if (knights | bishops) == 0 then
    return p.bb[mater | 1] == 0
  end
  if (p.bb[8 | 1] | p.bb[0 | 1]) ~= 0 then
    return false
  end
  local own_knights = p.bb[flagged | 4]
  local own_bishops = p.bb[flagged | 6]
  if knights ~= 0 then
    return bishops == 0 and not ((knights & (knights - 1)) ~= 0) and (own_knights | own_bishops | p.bb[flagged | 5]) == 0
  end
  local dark = (bishops & DARK_SQUARES) ~= 0
  local light = (bishops & ~DARK_SQUARES) ~= 0
  if dark and light then
    return false
  end
  return (own_knights | (own_bishops & (dark and ~DARK_SQUARES or DARK_SQUARES))) == 0
end

-- The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
-- bitboards, the side to move and the en passant square; it plays no move.

-- What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
-- squares where its king's second flight rule does not count (its twin bishops may stand there).

-- What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
-- and the squares that boxed men hold.

-- Every square reachable from g by steps north (south) through squares of p, in three shifts.
local function fill_north(g, p)
  local a = g | (p & (g << 8))
  local q = p & (p << 8)
  local b = a | (q & (a << 16))
  local r = q & (q << 16)
  return b | (r & (b << 32))
end

local function fill_south(g, p)
  local a = g | (p & (g >> 8))
  local q = p & (p >> 8)
  local b = a | (q & (a >> 16))
  local r = q & (q >> 16)
  return b | (r & (b >> 32))
end

-- The king's reach from k through the squares of m.
local function fill_king(k, m)
  local not_a = m & ~FILE_A
  local not_h = m & ~FILE_H
  local last = 0
  local w = k
  while w ~= last do
    local v = w | (w << 8) | (w >> 8)
    last = w
    w = w | (v & m) | ((v << 1) & not_a) | ((v >> 1) & not_h)
  end
  return w
end

-- The bishops' reach from b through the squares of m.
local function fill_bishops(b, m)
  local not_a = m & ~FILE_A
  local not_h = m & ~FILE_H
  local last = 0
  local w = b
  while w ~= last do
    local v = (w << 8) | (w >> 8)
    last = w
    w = w | ((v << 1) & not_a) | ((v >> 1) & not_h)
  end
  return w
end

-- Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
-- at most one; the king squares where it may not be used.
local function twin_squares(b)
  local dark = b & DARK_SQUARES
  local light = b & ~DARK_SQUARES
  return ((dark & (dark - 1)) ~= 0 and ~DARK_SQUARES or 0) | ((light & (light - 1)) ~= 0 and DARK_SQUARES or 0)
end

local function take_census(b, c)
  c.wp = b[8 | 1]
  c.bp = b[0 | 1]
  c.wk = b[8 | 2]
  c.bk = b[0 | 2]
  c.wb = b[8 | 6]
  c.bb = b[0 | 6]
  c.w_twin = twin_squares(c.wb)
  c.b_twin = twin_squares(c.bb)
end

-- The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
-- ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
-- where the mater's king can; twins: where the second flight rule does not count.
local function net_catches(hits, king, bishops, cone, mater, boxed, twins)
  local free = ~(cone | boxed | zone(mater) | hits)
  local spare = free & ~bishops
  local two = ((free << 8) | (free >> 8)) & (((free << 1) & ~FILE_A) | ((free >> 1) & ~FILE_H)) & ~twins
  return (hits & king & ~(((spare << 1) & ~FILE_A) | ((spare >> 1) & ~FILE_H) | (spare << 8) | (spare >> 8) | two)) ~= 0
end

-- Of the sides in ask, those whose king the net can catch.
local function net_leaks_to(c, s, ask)
  local leaks = 0
  if (ask & 1) ~= 0 then
    local t4 = (s.b_bish << 8) | (s.b_bish >> 8)
    local t5 = s.b_cone >> 8
    local hits = ((t4 << 1) & ~FILE_A) | ((t4 >> 1) & ~FILE_H) | ((t5 << 1) & ~FILE_A) | ((t5 >> 1) & ~FILE_H)
    if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin) then
      leaks = leaks | 1
    end
  end
  if (ask & 2) ~= 0 then
    local t6 = (s.w_bish << 8) | (s.w_bish >> 8)
    local t7 = s.w_cone << 8
    local hits = ((t6 << 1) & ~FILE_A) | ((t6 >> 1) & ~FILE_H) | ((t7 << 1) & ~FILE_A) | ((t7 >> 1) & ~FILE_H)
    if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin) then
      leaks = leaks | 2
    end
  end
  return leaks
end

-- One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
-- -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
-- structure leaks whichever side is asked about, otherwise the sets the net reads.
local function lock_level(c, out)
  local wp = c.wp
  local bp = c.bp
  local t8 = fill_north(wp, ~(bp & ~c.wk))
  local t9 = fill_south(bp, ~(wp & ~c.bk))
  if ((t8 & RANK_8) | (t9 & RANK_1) | (((((t8 << 1) & ~FILE_A) | ((t8 >> 1) & ~FILE_H)) << 8) & t9)) ~= 0 then
    return false
  end
  local w_fixed = wp
  local b_fixed = bp
  local w_king = c.wk
  local b_king = c.bk
  local w_take = c.wk
  local b_take = c.bk
  local w_wall = ALL
  local b_wall = ALL
  local changed = true
  while changed do
    local w_wall_before = w_wall
    local b_wall_before = b_wall
    w_wall = wp & ~b_take
    b_wall = bp & ~w_take
    local wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
    local bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
    if w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed then
      break
    end
    local w = w_king
    local b = b_king
    local t10 = bf >> 8
    local w_open = ~(wf | ((t10 << 1) & ~FILE_A) | ((t10 >> 1) & ~FILE_H))
    local t11 = wf << 8
    local b_open = ~(bf | ((t11 << 1) & ~FILE_A) | ((t11 >> 1) & ~FILE_H))
    w = fill_king(w, w_open)
    b = fill_king(b, b_open)
    local t12 = b_take | b
    local bt = t12 | (fill_south(t12 & ~b_wall, ~b_wall) >> 8)
    local t13 = w_take | w
    local wt = t13 | (fill_north(t13 & ~w_wall, ~w_wall) << 8)
    changed = wf ~= w_fixed or bf ~= b_fixed or w ~= w_king or b ~= b_king or bt ~= b_take or wt ~= w_take
    w_fixed = wf
    b_fixed = bf
    w_king = w
    b_king = b
    w_take = wt
    b_take = bt
  end
  local w_cone = fill_north(wp, ~b_wall)
  local b_cone = fill_south(bp, ~w_wall)
  local w_bish = c.wb
  local b_bish = c.bb
  if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & ~FILE_A) | ((w_cone >> 1) & ~FILE_H)) << 8) & b_cone)) ~= 0 then
    return false
  end
  if (w_bish | b_bish) ~= 0 then
    local open = ~(w_fixed | b_fixed)
    w_bish = fill_bishops(w_bish, open)
    b_bish = fill_bishops(b_bish, open)
    local t14 = (w_bish << 8) | (w_bish >> 8)   -- a bishop meets a pawn's path
    local t15 = (b_bish << 8) | (b_bish >> 8)
    if (((((t14 << 1) & ~FILE_A) | ((t14 >> 1) & ~FILE_H)) & b_cone) | ((((t15 << 1) & ~FILE_A) | ((t15 >> 1) & ~FILE_H)) & w_cone)) ~= 0 then
      return false
    end
  end
  out.w_cone = w_cone
  out.b_cone = b_cone
  out.w_king = w_king
  out.b_king = b_king
  out.w_bish = w_bish
  out.b_bish = b_bish
  out.boxed = 0
  return true
end

-- Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
-- bishops of one side on one colour.
local function lock_census(c, ask)
  if (c.w_twin | c.b_twin) ~= 0 then
    return 0
  end
  local s = {}
  if not lock_level(c, s) then
    return 0
  end
  return ask & ~net_leaks_to(c, s, ask)
end

-- The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
local function lock_board(b, ask)
  local pieces = b[8 | 4] | b[8 | 5] | b[8 | 3] | b[0 | 4] | b[0 | 5] | b[0 | 3]
  if pieces ~= 0 then
    return 0
  end
  local c = {}
  take_census(b, c)
  return lock_census(c, ask)
end

local function lock_test(p, ask)
  return p.en_passant ~= -1 and 0 or lock_board(p.bb, ask)
end

-- Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
-- detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
-- TEST_MATERIAL = 1, TEST_LOCK = 2, TEST_BOTH = 3

-- Of the sides in ask, those the static tests in `tests` prove.
local function static_tests(p, ask, tests)
  local proven = 0
  if (tests & 1) ~= 0 then
    if (ask & 1) ~= 0 and material_test(p, 8) then
      proven = proven | 1
    end
    if (ask & 2) ~= 0 and material_test(p, 0) then
      proven = proven | 2
    end
  end
  if (tests & 2) ~= 0 and (ask & ~proven) ~= 0 then
    proven = proven | lock_test(p, ask & ~proven)
  end
  return proven
end

-- ==== 11. The searches ====

-- The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
-- to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
-- met before, and where the static tests prove the side.
-- DOMINO_PLIES = 3, DOMINO_MOVES = 10

-- What a proof rests on, or why there is none.
-- MATERIAL = 0, LOCK = 1, DOMINO = 2, STUCK = 3, DEEP = 4, RULES = 5, MATE = 6, HORIZON = 7, BUDGET = 8, NOTHING = 9
local REASON_NAMES = {
  [0] = "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
}

-- The memory of the searches; one is enough for any number of them, one after another.
local function new_search()
  return {
    position = new_position(),
    code = zeros(4),   -- of the position a search stands at
    seen = {},
    flagged = 0,   -- one side: the search's budget left and why it failed
    budget = 0,
    failure = 0,
    budgets = zeros(2),   -- both sides at once: the same for each, and the sides whose search failed
    failures = zeros(2),
    dead = 0,
    moves = 0,   -- the moves played for the last answer
  }
end

-- The static tests that a move can change, asked after it while no en passant square stands.
local function tests_after(p, checked, kind, to, flags)
  local capture = (p.board[to] ~= 0 and (flags & 1) == 0) or (flags & 2) ~= 0
  local tests = (capture or (flags & 8) ~= 0) and 1 or 0
  if capture or kind == 1 or p.en_passant ~= -1 or checked then
    tests = tests | 2
  end
  return tests
end

local function fails(s, why)
  s.failure = why
  return false
end

local function domino(s, depth, tests)
  local p = s.position
  write_code(p, s.code, 0)
  if set_put(s.seen, s.code, 0, 0) >= 0 then
    return true   -- met before: looked at there
  end
  if tests ~= 0 and static_tests(p, s.flagged == 8 and 1 or 2, tests) ~= 0 then
    return true
  end
  if depth == 0 then
    local stands = standing(p)
    if stands == 0 then
      return fails(s, 7)
    end
    if stands == 2 and p.side == s.flagged then
      return fails(s, 6)
    end
    return true
  end
  local c = {}
  look(p, c)
  local checked = c.checks > 0 and ((p.side == 8 and sideways(p.bb[p.side | 2] << 8) or sideways(p.bb[p.side | 2] >> 8)) & p.bb[(p.side ~ 8) | 1]) ~= 0
  local any = false
  local own = p.bb[p.side] & ~stuck_pawns(p)
  while own ~= 0 do
    local from = LSB_OF[((own & -own) * 0x022FDD63CC95386D) >> 58]
    local kind = p.board[from] & 7
    local targets = targets_of(p, from, c)
    own = own & (own - 1)
    if targets ~= 0 then
      any = true
    end
    while targets ~= 0 do
      local to = LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58]
      local flags = flags_of(p, kind, from, to)
      local choices = (flags & 8) ~= 0 and 4 or 1
      local next = tests_after(p, checked, kind, to, flags)
      targets = targets & (targets - 1)
      for i = 0, choices - 1 do
        if s.budget <= 0 then
          return fails(s, 8)
        end
        s.budget = s.budget - 1
        local undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i])
        local ok = domino(s, depth - 1, p.en_passant == -1 and next or 0)
        unmake(p, undo)
        if not ok then
          return false
        end
      end
    end
  end
  if not any and p.side == s.flagged and c.checks > 0 then
    return fails(s, 6)
  end
  return true
end

-- The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
-- stands as before when it is done.
local function run(s, flagged, plies, budget)
  set_clear(s.seen)
  s.flagged = flagged
  s.budget = budget
  s.failure = 9
  return domino(s, plies, 0)
end

-- Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
-- keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
local function fail_both(s, sides, why)
  local m = sides & ~s.dead
  if (m & 1) ~= 0 then
    s.failures[0] = why
  end
  if (m & 2) ~= 0 then
    s.failures[1] = why
  end
  s.dead = s.dead | m
end

-- One more move for the sides in live: those that can pay for it.
local function pay(s, live)
  local spent = 0
  for i = 0, 1 do
    if ((live >> i) & 1) == 0 then
      goto continue
    end
    if s.budgets[i] <= 0 then
      spent = spent | (1 << i)
    else
      s.budgets[i] = s.budgets[i] - 1
    end
    ::continue::
  end
  if spent ~= 0 then
    fail_both(s, spent, 8)
  end
  return live & ~spent
end

local function domino_both(s, depth, live, tests)
  local p = s.position
  write_code(p, s.code, 0)
  local met = set_put(s.seen, s.code, 0, live)
  if met >= 0 then
    live = live & ~met
    if live == 0 then
      return
    end
    set_tag(s.seen, s.code, 0, met | live)
  end
  if tests ~= 0 then
    live = live & ~static_tests(p, live, tests)
  end
  if live == 0 then
    return
  end
  local mated = p.side == 8 and 1 or 2
  if depth == 0 then
    local stands = standing(p)
    if stands == 0 then
      fail_both(s, live, 7)
    elseif stands == 2 then
      fail_both(s, live & mated, 6)
    end
    return
  end
  local c = {}
  look(p, c)
  local checked = c.checks > 0 and ((p.side == 8 and sideways(p.bb[p.side | 2] << 8) or sideways(p.bb[p.side | 2] >> 8)) & p.bb[(p.side ~ 8) | 1]) ~= 0
  local any = false
  local own = p.bb[p.side] & ~stuck_pawns(p)
  while own ~= 0 do
    local from = LSB_OF[((own & -own) * 0x022FDD63CC95386D) >> 58]
    local kind = p.board[from] & 7
    local targets = targets_of(p, from, c)
    own = own & (own - 1)
    if targets ~= 0 then
      any = true
    end
    while targets ~= 0 do
      local to = LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58]
      local flags = flags_of(p, kind, from, to)
      local choices = (flags & 8) ~= 0 and 4 or 1
      local next = tests_after(p, checked, kind, to, flags)
      targets = targets & (targets - 1)
      for i = 0, choices - 1 do
        live = pay(s, live)
        if live == 0 then
          return
        end
        local undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i])
        domino_both(s, depth - 1, live, p.en_passant == -1 and next or 0)
        unmake(p, undo)
        live = live & ~s.dead
        if live == 0 then
          return
        end
      end
    end
  end
  if not any and c.checks > 0 then
    fail_both(s, live & mated, 6)
  end
end

-- Of the sides in ask, those the searches from p prove.
local function run_both(s, p, ask, plies, budget)
  copy_position(s.position, p)
  if ask == 1 or ask == 2 then
    local proven = run(s, ask == 1 and 8 or 0, plies, budget)
    s.failures[ask >> 1] = s.failure
    return proven and ask or 0
  end
  set_clear(s.seen)
  s.budgets[0] = budget
  s.budgets[1] = budget
  s.failures[0] = 9
  s.failures[1] = 9
  s.dead = 0
  domino_both(s, plies, ask, 0)
  return ask & ~s.dead
end

-- ==== 12. The ladder ====

-- An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
local function answer(s, proven, reason)
  local a = {}
  a.proven = proven
  a.reason = reason
  a.moves = s.moves
  return a
end

-- Can White (white = true) or Black never be mated from p, whatever legal moves are played?
local function cannot_be_mated(s, p, white)
  local flagged = white and 8 or 0
  s.moves = 0
  if material_test(p, flagged) then
    return answer(s, true, 0)
  end
  if lock_test(p, flagged == 8 and 1 or 2) ~= 0 then
    return answer(s, true, 1)
  end
  copy_position(s.position, p)
  local proven = run(s, flagged, 3, 10)
  s.moves = 10 - s.budget
  if proven then
    return answer(s, true, 2)
  end
  return answer(s, false, s.failure)
end

-- ==== 13. Reading a FEN ====

-- Why a FEN is refused; 0: it is read.
-- READ = 0, SYNTAX = 1, KINGS = 2, PAWN_RANK = 3, OPPONENT_IN_CHECK = 4, PAWNS = 5, PIECES = 6, PROMOTED = 7, CAPTURES = 8, CHECKS = 9
local FEN_ERRORS = {
  [0] = "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
}

-- Puts a man (or 0) on a square and returns the one that was there.
local function put(p, sq, man)
  local before = p.board[sq]
  if before ~= 0 then
    p.bb[before] = p.bb[before] ~ (1 << sq)
    p.bb[before & 8] = p.bb[before & 8] ~ (1 << sq)
  end
  if man ~= 0 then
    p.bb[man] = p.bb[man] | (1 << sq)
    p.bb[man & 8] = p.bb[man & 8] | (1 << sq)
  end
  p.board[sq] = man
  return before
end

local function material_problem(p)
  for i = 0, 1 do
    local us = i == 0 and 8 or 0
    local pawns = count(p.bb[us | 1])
    local bishops = p.bb[us | 6]
    local t16 = count(p.bb[us | 3])
    local t17 = count(p.bb[us | 5])
    local t18 = count(p.bb[us | 4])
    local t19 = count(bishops & DARK_SQUARES)
    local t20 = count(bishops & ~DARK_SQUARES)
    local extra = (t16 > 1 and (t16 - 1) or 0) + (t17 > 2 and (t17 - 2) or 0) + (t18 > 2 and (t18 - 2) or 0) + (t19 > 1 and (t19 - 1) or 0) + (t20 > 1 and (t20 - 1) or 0)
    if pawns > 8 then
      return 5
    end
    if count(p.bb[us]) > 16 then
      return 6
    end
    if extra > 8 - pawns then
      return 7
    end
  end
  local fewest = zeros(9)   -- [j]: the fewest file changes for the pawns so far, from the first j starting files
  for i = 0, 1 do
    local us = i == 0 and 8 or 0
    local pawns = p.bb[us | 1]
    local pawn_file = FILE_A
    if ((fill_north(pawns, ALL) << 8) & pawns) == 0 then
      goto continue   -- no two on one file: each may have stayed on its own
    end
    for j = 0, 8 do
      fewest[j] = 0
    end
    for file = 0, 7 do
      local n = count(pawns & pawn_file)
      pawn_file = pawn_file << 1
      for one = 0, n - 1 do
        local left = fewest[0]
        fewest[0] = 99
        for j = 1, 8 do
          local away = file > j - 1 and (file - (j - 1)) or (j - 1 - file)
          local here = left + away
          left = fewest[j]
          fewest[j] = here < fewest[j - 1] and here or fewest[j - 1]
        end
      end
    end
    if fewest[8] > 16 - count(p.bb[us ~ 8]) then
      return 8
    end
    ::continue::
  end
  return 0
end

-- The men that check the king on `king`, of colour by.
local function checkers(p, king, by)
  local occ = p.bb[8] | p.bb[0]
  local queens = p.bb[by | 3]
  return ((by == 8 and black_pawn_from[king] or white_pawn_from[king]) & p.bb[by | 1]) | (knight_from[king] & p.bb[by | 4]) | ((ROOK_FROM[king][occ & rook_mask[king]] or rook_miss(king, occ)) & (p.bb[by | 5] | queens)) | ((BISHOP_FROM[king][occ & bishop_mask[king]] or bishop_miss(king, occ)) & (p.bb[by | 6] | queens))
end

-- Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
local function safe_with(p, a, man_a, b, man_b, c, man_c)
  local old_a = put(p, a, man_a)
  local old_b = put(p, b, man_b)
  local old_c = c >= 0 and put(p, c, man_c) or 0
  local safe = not in_check(p)
  if c >= 0 then
    put(p, c, old_c)
  end
  put(p, b, old_b)
  put(p, a, old_a)
  return safe
end

-- Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
local function answers_all(king, checking, s, filled)
  local rest = checking & ~(1 << s)
  while rest ~= 0 do
    if (between[(king << 6) | LSB_OF[((rest & -rest) * 0x022FDD63CC95386D) >> 58]] & filled) == 0 then
      return false
    end
    rest = rest & (rest - 1)
  end
  return true
end

-- Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
-- back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
-- the halfmove clock running.
local function check_explained(p, en_passant, quiet)
  local side = p.side
  local mover = side ~ 8
  local king = lsb(p.bb[side | 2])
  local white = mover == 8
  local up = white and 8 or (-8)
  local first = white and 0 or 7
  if en_passant ~= -1 then
    return safe_with(p, en_passant - up, mover | 1, en_passant + up, 0, -1, 0)
  end
  local checking = checkers(p, king, mover)
  local all = p.bb[mover]
  local empty = ~(p.bb[8] | p.bb[0])
  -- what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  -- pawn that promoted: each only if one is missing
  local missing = count(p.bb[side]) < 16
  local passant = missing and count(p.bb[side | 1]) < 8
  local promoted = count(p.bb[mover | 1]) < 8
  local taken = missing and not quiet and (side | 4) or 0
  while all ~= 0 do
    local s = LSB_OF[((all & -all) * 0x022FDD63CC95386D) >> 58]
    local man = p.board[s]
    local kind = man & 7
    local file = s & 7
    local rank = white and (s >> 3) or (7 - (s >> 3))
    local one = s - up
    all = all & (all - 1)
    local t21
    if kind == 1 then
      t21 = rank >= 2
    else
      t21 = promoted and kind ~= 2 and rank == 7
    end
    if not quiet and t21 then   -- a pawn's advance or capture
      local free = (empty & (1 << one)) ~= 0
      if free and answers_all(king, checking, s, 1 << one) and safe_with(p, one, mover | 1, s, 0, -1, 0) then
        return true
      end
      if free and kind == 1 and rank == 3 and (empty & (1 << (one - up))) ~= 0 and answers_all(king, checking, s, 1 << (one - up)) and safe_with(p, one - up, mover | 1, s, 0, -1, 0) then
        return true
      end
      for side_step = -1, 1, 2 do
        local x = one + side_step
        if file + side_step < 0 or file + side_step > 7 or (empty & (1 << x)) == 0 then
          goto continue
        end
        if taken ~= 0 and answers_all(king, checking, s, 1 << x) and safe_with(p, x, mover | 1, s, taken, -1, 0) then
          return true
        end
        if kind == 1 and passant and rank == 5 and free and answers_all(king, checking, s, (1 << x) | (1 << one)) and safe_with(p, x, mover | 1, s, 0, one, side | 1) then
          return true
        end
        ::continue::
      end
    end
    if kind == 1 then
      goto continue
    end
    local from = king_from[s]   -- a piece's move
    if kind == 4 then
      from = knight_from[s]
    end
    if kind == 6 then
      from = bishop_from(s, p.bb[8] | p.bb[0])
    end
    if kind == 5 then
      from = rook_from(s, p.bb[8] | p.bb[0])
    end
    if kind == 3 then
      from = rook_from(s, p.bb[8] | p.bb[0]) | bishop_from(s, p.bb[8] | p.bb[0])
    end
    from = from & empty
    while from ~= 0 do
      local x = LSB_OF[((from & -from) * 0x022FDD63CC95386D) >> 58]
      from = from & (from - 1)
      if answers_all(king, checking, s, 1 << x) and safe_with(p, x, man, s, taken, -1, 0) then
        return true
      end
    end
    if kind == 2 and rank == 0 and (file == 2 or file == 6) then   -- castling, from any two files
      local rook = file == 6 and (s - 1) or (s + 1)
      if p.board[rook] ~= (mover | 5) then
        goto continue
      end
      for king_file = 1, 6 do
        for rook_file = 0, 7 do
          local a = 8 * first + king_file
          local b = 8 * first + rook_file
          if rook_file == king_file or (file == 6) ~= (rook_file > king_file) then
            goto continue
          end
          if (((1 << a) | (1 << b)) & ~(empty | (1 << s) | (1 << rook))) ~= 0 then
            goto continue
          end
          if not answers_all(king, checking, rook, (1 << a) | (1 << b)) then
            goto continue
          end
          put(p, s, 0)
          put(p, rook, 0)
          put(p, a, man)
          put(p, b, mover | 5)
          local safe = not in_check(p)
          put(p, a, 0)
          put(p, b, 0)
          put(p, s, man)
          put(p, rook, mover | 5)
          if safe then
            return true
          end
          ::continue::
        end
      end
    end
    ::continue::
  end
  return false
end

-- A letter of a FEN: the man it stands for, or 0.
local function man_of(letter)
  local small = letter | 32
  local colour = letter == small and 0 or 8
  if small == 112 then
    return colour | 1
  end
  if small == 110 then
    return colour | 4
  end
  if small == 98 then
    return colour | 6
  end
  if small == 114 then
    return colour | 5
  end
  if small == 113 then
    return colour | 3
  end
  if small == 107 then
    return colour | 2
  end
  return 0
end

-- The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
-- board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
-- have given: both colours start alike.
local function read_castling(p, text, from, to)
  local king_file = -1
  local rook_files = zeros(2)
  rook_files[0] = -1
  rook_files[1] = -1
  p.castling = 0
  for i = from, to - 1 do
    local letter = text[i] | 32
    local white = letter ~= text[i]
    local us = white and 8 or 0
    local first = white and 0 or 56
    local king = lsb(p.bb[us | 2]) - first
    local file = -1
    if text[i] == 45 or king < 0 or king > 7 then
      goto continue
    end
    local rooks = p.bb[us | 5]
    if letter == 107 then
      for f = king + 1, 7 do
        if (rooks & (1 << (first + f))) ~= 0 then
          file = f
        end
      end
    elseif letter == 113 then
      for f = king - 1, 0, -1 do
        if (rooks & (1 << (first + f))) ~= 0 then
          file = f
        end
      end
    elseif letter >= 97 and letter <= 104 and (rooks & (1 << (first + letter - 97))) ~= 0 then
      file = letter - 97
    end
    if file < 0 then
      goto continue
    end
    local wing = file > king and 0 or 1
    if (king_file >= 0 and king_file ~= king) or (rook_files[wing] >= 0 and rook_files[wing] ~= file) then
      goto continue
    end
    king_file = king
    rook_files[wing] = file
    local right = (white and 0 or 2) + wing
    p.castling = p.castling | (1 << right)
    p.castling_rook[right] = first + file
    ::continue::
  end
  for sq = 0, 63 do
    p.rights_at[sq] = 0
  end
  if king_file >= 0 then
    p.rights_at[king_file] = 3
    p.rights_at[56 + king_file] = 12
  end
  for wing = 0, 1 do
    if rook_files[wing] < 0 then
      goto continue
    end
    p.rights_at[rook_files[wing]] = 1 << wing
    p.rights_at[56 + rook_files[wing]] = 4 << wing
    ::continue::
  end
end

-- A number, at most 9999, or -1 when something else than a digit is in it.
local function read_number(text, from, to)
  local n = 0
  if to == from + 1 and text[from] == 45 then
    return 0
  end
  for i = from, to - 1 do
    if text[i] < 48 or text[i] > 57 then
      return -1
    end
    n = 10 * n + (text[i] - 48)
    if n > 9999 then
      n = 9999
    end
  end
  return n
end

local function castling_letter(letter)
  local small = letter | 32
  return (small >= 97 and small <= 104) or small == 107 or small == 113
end

-- Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
local function read_fen_bytes(p, text, n, strict)
  local start = zeros(6)
  local end_ = zeros(6)
  local fields = 0
  local i = 0
  for f = 0, 5 do   -- the fields; those after the side to move may be missing
    start[f] = 0
    end_[f] = 0
  end
  while i < n and fields < 6 do
    while i < n and (text[i] == 32 or (text[i] >= 9 and text[i] <= 13)) do
      i = i + 1
    end
    if i == n then
      break
    end
    start[fields] = i
    while i < n and text[i] ~= 32 and (text[i] < 9 or text[i] > 13) do
      i = i + 1
    end
    end_[fields] = i
    fields = fields + 1
  end
  if fields < 2 then
    return 1
  end
  -- the board
  for k = 0, 15 do
    p.bb[k] = 0
  end
  for sq = 0, 63 do
    p.board[sq] = 0
  end
  local rank = 7
  local file = 0
  for k = start[0], end_[0] - 1 do
    local letter = text[k]
    if letter == 47 then
      if file ~= 8 or rank == 0 then
        return 1
      end
      rank = rank - 1
      file = 0
    elseif letter >= 49 and letter <= 56 then
      file = file + (letter - 48)
    else
      local man = man_of(letter)
      if man == 0 or file > 7 then
        return 1
      end
      put(p, 8 * rank + file, man)
      file = file + 1
    end
  end
  if file ~= 8 or rank ~= 0 then
    return 1
  end
  -- the other fields
  if end_[1] - start[1] ~= 1 or (text[start[1]] ~= 119 and text[start[1]] ~= 98) then
    return 1
  end
  local white = text[start[1]] == 119
  local rights = end_[2] - start[2] > 1 or (fields > 2 and text[start[2]] ~= 45)
  if rights then
    for k = start[2], end_[2] - 1 do
      if not castling_letter(text[k]) then
        return 1
      end
    end
  end
  local square = -1
  if end_[3] - start[3] == 2 then
    local f = text[start[3]] - 97
    local r = text[start[3] + 1] - 49
    if not (f >= 0 and f < 8 and r >= 0 and r < 8) then
      return 1
    end
    square = 8 * r + f
  elseif fields > 3 and (end_[3] - start[3] ~= 1 or text[start[3]] ~= 45) then
    return 1
  end
  p.side = white and 8 or 0
  p.en_passant = -1
  p.halfmove = read_number(text, start[4], end_[4])
  if p.halfmove < 0 or read_number(text, start[5], end_[5]) < 0 then
    return 1
  end
  if count(p.bb[8 | 2]) ~= 1 or count(p.bb[0 | 2]) ~= 1 then
    return 2
  end
  if ((p.bb[8 | 1] | p.bb[0 | 1]) & (RANK_1 | RANK_8)) ~= 0 then
    return 3
  end
  read_castling(p, text, start[2], end_[2])
  -- the en passant square stands only behind a pawn that has just advanced two squares
  local up = white and 8 or (-8)
  if square ~= -1 then
    local stands = (square >> 3) == (white and 5 or 2) and p.halfmove == 0 and p.board[square] == 0
    if not stands or p.board[square + up] ~= 0 or p.board[square - up] ~= ((p.side ~ 8) | 1) then
      square = -1
    end
  end
  if attacked_by(p, lsb(p.bb[(p.side ~ 8) | 2]), p.side, p.bb[8] | p.bb[0]) then
    return 4
  end
  if strict then
    local problem = material_problem(p)
    if problem ~= 0 then
      return problem
    end
    if square ~= -1 and not check_explained(p, square, false) then
      square = -1
    end
    if square == -1 and in_check(p) and (p.halfmove == 0 or not check_explained(p, -1, true)) then
      if not check_explained(p, -1, false) then
        return 9
      end
      p.halfmove = 0   -- only a capture or a pawn move gives this check: the clock starts again
    end
  end
  if square ~= -1 and can_capture_en_passant(p, square) then
    p.en_passant = square
  end
  return 0
end

-- ==== 14. A game ====

-- How a game stands.
-- ONGOING = 0, WHITE_MATES = 1, BLACK_MATES = 2, STALEMATE = 3, SEVENTY_FIVE_MOVES = 4, FIVEFOLD = 5, DEAD_POSITION = 6, WHITE_ON_TIME = 7, BLACK_ON_TIME = 8, WHITE_BY_RESIGNATION = 9, BLACK_BY_RESIGNATION = 10, DRAW_ON_TIME = 11, DRAW_ON_RESIGNATION = 12, FIFTY_MOVES = 13, THREEFOLD = 14
local RESULT_NAMES = {
  [0] = "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
  "dead position", "white wins on time", "black wins on time", "white wins by resignation",
  "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
}
-- MAX_HISTORY = 160

-- A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
-- fifty_moves and at threefold repetition with threefold; and at a dead position.
local function new_game()
  return {
    position = new_position(),
    result = 0,   -- ONGOING until the game ends
    ply = 0,   -- plies played
    repetitions = 0,   -- how many times the position has occurred
    white_down_at = 0,   -- the ply at which each side was proven unable to mate, or -1
    black_down_at = 0,
    fifty_moves = false,   -- the rules it ends at by itself
    threefold = false,
    history = zeros(640),   -- the codes of the positions since the last capture or pawn move
    length = 0,
    passant_before = false,   -- of the position before: did an en passant capture stand, a pawn's check?
    check_before = false,
    search = new_search(),
  }
end

-- Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
local function lower_flags(g, tests)
  local p = g.position
  local s = g.search
  local ask = (g.black_down_at < 0 and 1 or 0) | (g.white_down_at < 0 and 2 or 0)
  if ask == 0 then
    return
  end
  local proven = tests ~= 0 and static_tests(p, ask, tests) or 0
  if (ask & ~proven) ~= 0 then
    local open = ask & ~proven
    proven = proven | run_both(s, p, open, 3, 10)
  end
  if (proven & 2) ~= 0 then
    g.white_down_at = g.ply
  end
  if (proven & 1) ~= 0 then
    g.black_down_at = g.ply
  end
end

-- How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
local function judge(g, tests)
  local p = g.position
  local stands = standing(p)
  if stands ~= 0 then
    g.result = stands == 1 and 3 or p.side == 8 and 2 or 1
    return
  end
  lower_flags(g, tests)
  if p.halfmove >= (g.fifty_moves and 100 or 150) then
    g.result = g.fifty_moves and 13 or 4
  elseif g.repetitions >= (g.threefold and 3 or 5) then
    g.result = g.threefold and 14 or 5
  elseif g.white_down_at >= 0 and g.black_down_at >= 0 then
    g.result = 6
  end
  g.passant_before = p.en_passant ~= -1
  g.check_before = ((p.side == 8 and sideways(p.bb[p.side | 2] << 8) or sideways(p.bb[p.side | 2] >> 8)) & p.bb[(p.side ~ 8) | 1]) ~= 0
end

local function game_open(g, p, fifty_moves, threefold)
  copy_position(g.position, p)
  g.result = 0
  g.ply = 0
  g.repetitions = 1
  g.white_down_at = -1
  g.black_down_at = -1
  g.fifty_moves = fifty_moves
  g.threefold = threefold
  g.length = 1
  write_code(p, g.history, 0)
  judge(g, 3)
end

-- Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
-- false when it is not legal or the game is over.
local function game_play(g, from, to, promotion)
  local p = g.position
  if g.result ~= 0 or from < 0 or from > 63 or to < 0 or to > 63 then
    return false
  end
  if (p.bb[p.side] & (1 << from)) == 0 then
    return false
  end
  local c = {}
  look(p, c)
  if (targets_of(p, from, c) & (1 << to)) == 0 then
    return false
  end
  local flags = flags_of(p, p.board[from] & 7, from, to)
  local promotes = (flags & 8) ~= 0
  if promotes ~= (promotion ~= 0) or (promotes and promotion ~= 3 and promotion ~= 5 and promotion ~= 6 and promotion ~= 4) then
    return false
  end
  make(p, from | (to << 6) | (flags << 12), promotion)
  g.ply = g.ply + 1
  -- a position before a capture or a pawn move can never come back
  if p.halfmove == 0 then
    g.length = 0
  end
  if g.length == 160 then
    for i = 4, 160 * 4 - 1 do
      g.history[i - 4] = g.history[i]
    end
    g.length = g.length - 1
  end
  local now = 4 * g.length
  write_code(p, g.history, now)
  g.length = g.length + 1
  g.repetitions = 1
  for i = now - 2 * 4, 0, -8 do
    if same_code(g.history, i, now) then
      g.repetitions = g.repetitions + 1
    end
  end
  local tests = p.halfmove == 0 and 3 or (g.passant_before or g.check_before) and 2 or 0
  judge(g, p.en_passant ~= -1 and 0 or tests)
  return true
end

-- May the player to move claim a draw (the 50-move rule or threefold repetition)?
local function game_can_claim(g)
  return g.result == 0 and (g.position.halfmove >= 100 or g.repetitions >= 3)
end

-- The result if the flag of White (white = true) or Black falls now, or that side resigns.
local function game_verdict(g, white, resigns)
  if g.result ~= 0 then
    return g.result
  end
  if (white and g.black_down_at or g.white_down_at) >= 0 then
    return resigns and 12 or 11
  end
  if white then
    return resigns and 10 or 8
  end
  return resigns and 9 or 7
end

-- ==== 15. The rest of the interface ====

local M = {
  BLACK = 0, WHITE = 8, PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6, NO_SQUARE = -1, RULES = 5,
  ONGOING = 0,
  REASON_NAMES = REASON_NAMES, RESULT_NAMES = RESULT_NAMES, new_search = new_search, legal_moves = legal_moves, perft = perft,
  cannot_be_mated = cannot_be_mated, game_play = game_play, game_can_claim = game_can_claim, game_verdict = game_verdict
}

-- Reads a FEN; strict unless loose is true. Returns the position, or nil and why it is refused: "syntax", "kings", "pawnrank",
-- "oppcheck", "pawns", "pieces", "promo", "captures" or "checks" (the last five only when strict).
function M.read_fen(fen, loose)
  local text, p = {}, new_position()
  for i = 1, #fen do text[i - 1] = fen:byte(i) end
  local why = read_fen_bytes(p, text, #fen, not loose)
  if why ~= 0 then return nil, FEN_ERRORS[why] end
  return p
end

-- Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
-- fifty_moves and at threefold repetition with threefold; and at a dead position.
function M.new_game(p, fifty_moves, threefold)
  local g = new_game()
  game_open(g, p, fifty_moves, threefold)
  return g
end

return M
