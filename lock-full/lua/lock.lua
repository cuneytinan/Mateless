-- Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
-- pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
-- integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
-- The numbers with names stand in the code as numbers. Lua 5.4 or later.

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
-- ==== 1. What the lock detector reads ====

-- What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
local function new_pieces()
  return {
    white_pawns = 0,
    black_pawns = 0,
    white_king = 0,
    black_king = 0,
    white_bishops = 0,
    black_bishops = 0,
    white_knights = 0,
    black_knights = 0,
    white_rooks = 0,
    black_rooks = 0,
    white_queens = 0,
    black_queens = 0,
    white_to_move = false,
    en_passant = false,   -- the side to move can capture en passant
    white_castles = false,   -- White has a castling right (its king and that rook in place)
    black_castles = false,
  }
end

-- ==== 2. Pieces, colours, squares ====

-- A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
-- BLACK = 0, WHITE = 8
-- PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6
-- NO_SQUARE = -1

-- ==== 3. Bitboards ====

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
local function several(w)
  return (w & (w - 1)) ~= 0
end

-- The two squares beside every square of the set.
local function sideways(w)
  return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H)
end

-- Every square of the set and its eight neighbours.
local function zone(w)
  local v = w | (w << 8) | (w >> 8)
  return v | ((v << 1) & ~FILE_A) | ((v >> 1) & ~FILE_H)
end

-- The squares a knight and a king step to.
local knight_from = {
  [0] = 0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
  0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
  0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
  0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
  0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
  0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
  0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
  0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
  0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
  0x5088008850000000, 0xA0100010A0000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
  0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, 0x8800885000000000, 0x100010A000000000,
  0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
  0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000
}
local king_from = {
  [0] = 0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
  0x0000000000007050, 0x000000000000E0A0, 0x000000000000C040, 0x0000000000030203, 0x0000000000070507,
  0x00000000000E0A0E, 0x00000000001C141C, 0x0000000000382838, 0x0000000000705070, 0x0000000000E0A0E0,
  0x0000000000C040C0, 0x0000000003020300, 0x0000000007050700, 0x000000000E0A0E00, 0x000000001C141C00,
  0x0000000038283800, 0x0000000070507000, 0x00000000E0A0E000, 0x00000000C040C000, 0x0000000302030000,
  0x0000000705070000, 0x0000000E0A0E0000, 0x0000001C141C0000, 0x0000003828380000, 0x0000007050700000,
  0x000000E0A0E00000, 0x000000C040C00000, 0x0000030203000000, 0x0000070507000000, 0x00000E0A0E000000,
  0x00001C141C000000, 0x0000382838000000, 0x0000705070000000, 0x0000E0A0E0000000, 0x0000C040C0000000,
  0x0003020300000000, 0x0007050700000000, 0x000E0A0E00000000, 0x001C141C00000000, 0x0038283800000000,
  0x0070507000000000, 0x00E0A0E000000000, 0x00C040C000000000, 0x0302030000000000, 0x0705070000000000,
  0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, 0xE0A0E00000000000,
  0xC040C00000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
  0x2838000000000000, 0x5070000000000000, 0xA0E0000000000000, 0x40C0000000000000
}

-- Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
local function bishops_see(from, occ)
  local open = ~occ
  local seen = 0
  local ne = from
  local nw = from
  local se = from
  local sw = from
  while (ne | nw | se | sw) ~= 0 do
    ne = (ne << 9) & ~FILE_A
    nw = (nw << 7) & ~FILE_H
    se = (se >> 7) & ~FILE_A
    sw = (sw >> 9) & ~FILE_H
    seen = seen | ne | nw | se | sw
    ne = ne & open
    nw = nw & open
    se = se & open
    sw = sw & open
  end
  return seen
end

local function rooks_see(from, occ)
  local open = ~occ
  local seen = 0
  local n = from
  local s = from
  local e = from
  local w = from
  while (n | s | e | w) ~= 0 do
    n = n << 8
    s = s >> 8
    e = (e << 1) & ~FILE_A
    w = (w >> 1) & ~FILE_H
    seen = seen | n | s | e | w
    n = n & open
    s = s & open
    e = e & open
    w = w & open
  end
  return seen
end

local function bishop_from(sq, occ)
  return bishops_see(1 << sq, occ)
end

local function rook_from(sq, occ)
  return rooks_see(1 << sq, occ)
end

-- Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
local function sliders_on(sq, occ, bishops, rooks)
  local seen = 0
  if bishops ~= 0 then
    seen = bishop_from(sq, occ) & bishops
  end
  if rooks ~= 0 then
    seen = seen | (rook_from(sq, occ) & rooks)
  end
  return seen
end

local function snipers_on(sq, bishops, rooks)
  return sliders_on(sq, 0, bishops, rooks)
end

-- The squares strictly between a and b on one line, and the whole line through them.
local function squares_between(a, b)
  local slant = bishop_from(a, 1 << b)
  if (slant & (1 << b)) ~= 0 then
    return slant & bishop_from(b, 1 << a)
  end
  return rook_from(a, 1 << b) & rook_from(b, 1 << a)
end

local function line_through(a, b)
  local slant = bishop_from(a, 0)
  return ((slant & (1 << b)) ~= 0 and (slant & bishop_from(b, 0)) or (rook_from(a, 0) & rook_from(b, 0))) | (1 << a) | (1 << b)
end

-- ==== 4. Attacks ====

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
  local b = bb[by | 6] | bb[by | 3]
  if r ~= 0 then
    a = a | rooks_see(r, occ)
  end
  if b ~= 0 then
    a = a | bishops_see(b, occ)
  end
  return a
end

-- ==== 5. The static tests: the sides that can never be mated ====

-- The side asked about is the one that is to be proven unable to be mated (the flagged side); the
-- other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
-- these bits.
-- ASK_WHITE = 1, ASK_BLACK = 2, ASK_BOTH = 3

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

local function take_census(b, side, c)
  c.side = side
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
    local t2 = (s.b_bish << 8) | (s.b_bish >> 8)
    local t3 = s.b_cone >> 8
    local hits = ((t2 << 1) & ~FILE_A) | ((t2 >> 1) & ~FILE_H) | ((t3 << 1) & ~FILE_A) | ((t3 >> 1) & ~FILE_H)
    if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin) then
      leaks = leaks | 1
    end
  end
  if (ask & 2) ~= 0 then
    local t4 = (s.w_bish << 8) | (s.w_bish >> 8)
    local t5 = s.w_cone << 8
    local hits = ((t4 << 1) & ~FILE_A) | ((t4 >> 1) & ~FILE_H) | ((t5 << 1) & ~FILE_A) | ((t5 >> 1) & ~FILE_H)
    if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin) then
      leaks = leaks | 2
    end
  end
  return leaks
end

-- The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
-- square (0: none), and the level fails if it can move after all.
local function stalemate_guard(taken, reach, shut, enemy_king, enemy_bishops, block)
  local guard = 0
  while taken ~= 0 do
    local sq = LSB_OF[((taken & -taken) * 0x022FDD63CC95386D) >> 58]
    local pawn = 1 << sq
    local near = king_from[sq]
    local from = near & enemy_king
    local kings = reach & ~(near | pawn)
    local closed = shut | near | pawn
    local held = true
    taken = taken & (taken - 1)
    while kings ~= 0 and held do
      local k = LSB_OF[((kings & -kings) * 0x022FDD63CC95386D) >> 58]
      kings = kings & (kings - 1)
      if (king_from[k] & ~closed) ~= 0 then
        held = false
      elseif enemy_bishops and (bishop_from(k, block | pawn) & from) ~= 0 then
        held = false
      end
    end
    if held then
      guard = guard | pawn
    end
  end
  return guard
end

-- The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
-- squares it can step to: those, or its own square when the rule does not apply (no step at all, a
-- pawn that can take the checking one, a bishop on the board).
local function check_seed(c)
  local white = c.side == 8
  local king = white and c.wk or c.bk
  local enemy = white and c.bk or c.wk
  local own = white and c.wp or c.bp
  local pawns = white and c.bp or c.wp
  if (c.wb | c.bb) ~= 0 then
    return king
  end
  local checking = (white and sideways(king << 8) or sideways(king >> 8)) & pawns
  if checking == 0 then
    return king
  end
  local steps = king_from[LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]] & ~own & ~(not white and sideways(pawns << 8) or sideways(pawns >> 8)) & ~king_from[LSB_OF[((enemy & -enemy) * 0x022FDD63CC95386D) >> 58]]
  if steps == 0 or ((not white and sideways(checking << 8) or sideways(checking >> 8)) & own) ~= 0 then
    return king
  end
  return steps
end

-- One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
-- -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
-- structure leaks whichever side is asked about, otherwise the sets the net reads.
local function lock_level(c, frozen, out)
  local wp = c.wp
  local bp = c.bp
  local wk = c.wk
  local bk = c.bk
  local white_frozen = frozen == wk
  local black_frozen = frozen == bk
  local t6 = fill_north(wp, ~((bp & ~wk) | frozen))
  local t7 = fill_south(bp, ~((wp & ~bk) | frozen))
  if ((t6 & RANK_8) | (t7 & RANK_1) | (((((t6 << 1) & ~FILE_A) | ((t6 >> 1) & ~FILE_H)) << 8) & t7)) ~= 0 then
    return false
  end
  local near_white = white_frozen and zone(wk) or 0
  local near_black = black_frozen and zone(bk) or 0
  local w_seed = frozen == 0 and c.side == 8 and check_seed(c) or wk
  local b_seed = frozen == 0 and c.side == 0 and check_seed(c) or bk
  local w_fixed = wp
  local b_fixed = bp
  local w_king = w_seed
  local b_king = b_seed
  local w_take = w_seed
  local b_take = b_seed
  local w_wall = ALL
  local b_wall = ALL
  local w_guard = ALL
  local b_guard = ALL
  local changed = true
  while changed do
    local w_wall_before = w_wall
    local b_wall_before = b_wall
    w_wall = (wp & ~(b_take & ~w_guard)) | frozen
    b_wall = (bp & ~(w_take & ~b_guard)) | frozen
    local wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
    local bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
    if w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed then
      break
    end
    local t8 = bf >> 8
    local b_hits = ((t8 << 1) & ~FILE_A) | ((t8 >> 1) & ~FILE_H)
    local t9 = wf << 8
    local w_hits = ((t9 << 1) & ~FILE_A) | ((t9 >> 1) & ~FILE_H)
    local w = w_king
    local b = b_king
    local w_open = ~(wf | b_hits | near_black)
    local b_open = ~(bf | w_hits | near_white)
    w = fill_king(w, w_open)
    b = fill_king(b, b_open)
    if (white_frozen and w ~= wk) or (black_frozen and b ~= bk) then
      return false   -- the frozen king can move
    end
    local t10 = b_take | b
    local bt = t10 | (fill_south(t10 & ~b_wall, ~b_wall) >> 8)
    local t11 = w_take | w
    local wt = t11 | (fill_north(t11 & ~w_wall, ~w_wall) << 8)
    local block = wf | bf
    local w_taken = wp & bt & wf
    local b_taken = bp & wt & bf
    local wg = 0
    local bg = 0
    if c.wb == 0 and w_taken ~= 0 and wp == wf then
      wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.bb ~= 0, block)
    end
    if c.bb == 0 and b_taken ~= 0 and bp == bf then
      bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.wb ~= 0, block)
    end
    changed = wg ~= w_guard or bg ~= b_guard or wf ~= w_fixed or bf ~= b_fixed or w ~= w_king or b ~= b_king or bt ~= b_take or wt ~= w_take
    w_fixed = wf
    b_fixed = bf
    w_king = w
    b_king = b
    w_take = wt
    b_take = bt
    w_guard = wg
    b_guard = bg
  end
  if (w_guard | b_guard) ~= 0 then   -- a king that takes a guarded pawn ends the game: its reach stops there
    local t12 = b_fixed >> 8
    local w_open = ~(w_fixed | ((t12 << 1) & ~FILE_A) | ((t12 >> 1) & ~FILE_H) | near_black | (bp & b_guard))
    local t13 = w_fixed << 8
    local b_open = ~(b_fixed | ((t13 << 1) & ~FILE_A) | ((t13 >> 1) & ~FILE_H) | near_white | (wp & w_guard))
    w_king = w_seed
    b_king = b_seed
    w_king = fill_king(w_king, w_open)
    b_king = fill_king(b_king, b_open)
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

-- Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
-- them: the reachable positions fall into three families by what the pair has done: A, neither has
-- moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
-- one does. With k pairs there are 3^k families, each started from the ones a step before it.
-- MAX_PAIRS = 3

-- A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
-- squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.

-- lock_level on a family, in place.
local function family_level(c, g, frozen)
  local wp = g.wp
  local bp = g.bp
  local wk = c.wk
  local bk = c.bk
  local wall = g.wall | frozen
  local white_frozen = frozen == wk
  local black_frozen = frozen == bk
  local near_white = white_frozen and zone(wk) or 0
  local near_black = black_frozen and zone(bk) or 0
  local t16 = fill_north(wp, ~((bp & ~g.w_take) | wall))
  local t17 = fill_south(bp, ~((wp & ~g.b_take) | wall))
  if ((t16 & RANK_8) | (t17 & RANK_1) | (((((t16 << 1) & ~FILE_A) | ((t16 >> 1) & ~FILE_H)) << 8) & t17)) ~= 0 then
    return false
  end
  local w_fixed = wp
  local b_fixed = bp
  local w_king = g.w_king
  local b_king = g.b_king
  local w_take = g.w_take
  local b_take = g.b_take
  local w_wall = ALL
  local b_wall = ALL
  local changed = true
  while changed do
    local w_wall_before = w_wall
    local b_wall_before = b_wall
    w_wall = (wp & ~b_take) | wall
    b_wall = (bp & ~w_take) | wall
    local wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
    local bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
    if w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed then
      break
    end
    local w = w_king
    local b = b_king
    local t18 = bf >> 8
    local w_open = ~(wf | ((t18 << 1) & ~FILE_A) | ((t18 >> 1) & ~FILE_H) | near_black)
    local t19 = wf << 8
    local b_open = ~(bf | ((t19 << 1) & ~FILE_A) | ((t19 >> 1) & ~FILE_H) | near_white)
    w = fill_king(w, w_open)
    b = fill_king(b, b_open)
    if (white_frozen and w ~= wk) or (black_frozen and b ~= bk) then
      return false
    end
    local t20 = b_take | b
    local bt = t20 | (fill_south(t20 & ~b_wall, ~b_wall) >> 8)
    local t21 = w_take | w
    local wt = t21 | (fill_north(t21 & ~w_wall, ~w_wall) << 8)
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
  local w_bish = g.w_bish
  local b_bish = g.b_bish
  if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & ~FILE_A) | ((w_cone >> 1) & ~FILE_H)) << 8) & b_cone)) ~= 0 then
    return false
  end
  if (w_bish | b_bish) ~= 0 then
    local open = ~(w_fixed | b_fixed)
    w_bish = fill_bishops(w_bish, open)
    b_bish = fill_bishops(b_bish, open)
    local t22 = (w_bish << 8) | (w_bish >> 8)
    local t23 = (b_bish << 8) | (b_bish >> 8)
    if (((((t22 << 1) & ~FILE_A) | ((t22 >> 1) & ~FILE_H)) & b_cone) | ((((t23 << 1) & ~FILE_A) | ((t23 >> 1) & ~FILE_H)) & w_cone)) ~= 0 then
      return false
    end
  end
  g.w_king = w_king
  g.b_king = b_king
  g.w_take = w_take
  g.b_take = b_take
  g.w_bish = w_bish
  g.b_bish = b_bish
  g.w_cone = w_cone
  g.b_cone = b_cone
  g.w_fixed = w_fixed
  g.b_fixed = b_fixed
  return true
end

-- A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
-- that have not moved; they must be fixed.
local function family_proves(c, g, frozen, held, ask)
  if not family_level(c, g, frozen) then
    return 0
  end
  if (held & ~(g.w_fixed | g.b_fixed)) ~= 0 then
    return 0
  end
  local s = {}
  s.w_cone = g.w_cone
  s.b_cone = g.b_cone
  s.w_king = g.w_king
  s.b_king = g.b_king
  s.w_bish = g.w_bish
  s.b_bish = g.b_bish
  s.boxed = 0
  return ask & ~net_leaks_to(c, s, ask)
end

-- The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
local POWER_OF_3 = {
  [0] = 1, 3, 9, 27
}
local function families_prove(c, first, gaps, k, frozen, ask)
  local sets = zeros(162)   -- of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
  local gap = zeros(3)
  for i = 0, k - 1 do
    gap[i] = 1 << LSB_OF[((gaps & -gaps) * 0x022FDD63CC95386D) >> 58]
    gaps = gaps & (gaps - 1)
  end
  sets[0] = first.w_king
  sets[1] = first.b_king
  sets[2] = first.w_take
  sets[3] = first.b_take
  sets[4] = first.w_bish
  sets[5] = first.b_bish
  for f = 1, POWER_OF_3[k] - 1 do
    if ask == 0 then
      return 0
    end
    local g = {}
    g.wp = c.wp
    g.bp = c.bp
    g.wall = 0
    g.w_king = 0
    g.b_king = 0
    g.w_take = 0
    g.b_take = 0
    g.w_bish = 0
    g.b_bish = 0
    local held = 0
    local rest = f
    for i = 0, k - 1 do
      local state = rest % 3
      local pawn = state == 1 and (gap[i] >> 8) or (gap[i] << 8)
      rest = rest // 3
      if state == 0 then
        g.wall = g.wall | gap[i]
        held = held | (gap[i] >> 8) | (gap[i] << 8)
        goto continue
      end
      if state == 1 then
        g.wp = (g.wp & ~pawn) | gap[i]
      else
        g.bp = (g.bp & ~pawn) | gap[i]
      end
      local from = 6 * (f - state * POWER_OF_3[i])
      g.w_king = g.w_king | (sets[from] & ~gap[i])
      g.b_king = g.b_king | (sets[from + 1] & ~gap[i])
      g.w_take = g.w_take | sets[from + 2]
      g.b_take = g.b_take | sets[from + 3]
      g.w_bish = g.w_bish | (sets[from + 4] & ~gap[i])
      g.b_bish = g.b_bish | (sets[from + 5] & ~gap[i])
      ::continue::
    end
    ask = family_proves(c, g, frozen, held, ask)
    sets[6 * f] = g.w_king
    sets[6 * f + 1] = g.b_king
    sets[6 * f + 2] = g.w_take
    sets[6 * f + 3] = g.b_take
    sets[6 * f + 4] = g.w_bish
    sets[6 * f + 5] = g.b_bish
  end
  return ask
end

-- A level with open pairs: the families first, then the level itself for the sides family A did not leak
-- to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
local function pairs_level(c, gaps, k, frozen, ask)
  local rest = ask
  local proven = 0
  local s = {}
  if k <= 3 then
    local g = {}
    g.wp = c.wp
    g.bp = c.bp
    g.wall = gaps
    g.w_king = c.wk
    g.b_king = c.bk
    g.w_take = c.wk
    g.b_take = c.bk
    g.w_bish = c.wb
    g.b_bish = c.bb
    if not family_level(c, g, frozen) then
      return 0
    end
    s.w_cone = g.w_cone
    s.b_cone = g.b_cone
    s.w_king = g.w_king
    s.b_king = g.b_king
    s.w_bish = g.w_bish
    s.b_bish = g.b_bish
    s.boxed = 0
    if (((gaps >> 8) | (gaps << 8)) & ~(g.w_fixed | g.b_fixed)) == 0 then
      rest = ask & ~net_leaks_to(c, s, ask)
      if rest ~= 0 then
        proven = families_prove(c, g, gaps, k, frozen, rest)
      end
    end
    rest = rest & ~proven
  end
  if rest ~= 0 and lock_level(c, frozen, s) then
    proven = proven | (rest & ~net_leaks_to(c, s, rest))
  end
  return proven
end

-- Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
-- another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
-- it only stands in the way.

-- The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
local function boxed_steps(knights, rooks, queens, own)
  local straight = rooks | queens
  local t24 = (queens << 8) | (queens >> 8)
  local steps = ((straight << 1) & ~FILE_A) | ((straight >> 1) & ~FILE_H) | (straight << 8) | (straight >> 8) | ((t24 << 1) & ~FILE_A) | ((t24 >> 1) & ~FILE_H)
  if (steps & ~own) ~= 0 then
    return 0
  end
  while knights ~= 0 do
    steps = steps | knight_from[LSB_OF[((knights & -knights) * 0x022FDD63CC95386D) >> 58]]
    knights = knights & (knights - 1)
  end
  return (steps & ~own) ~= 0 and 0 or steps
end

-- Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
-- and out of the enemy king's and bishops' reach.
local function still_bishops(b, held, enemy_reach)
  local still = b & ~enemy_reach
  local last = 0
  while still ~= last do
    local m = still
    last = still
    while m ~= 0 do
      local one = 1 << LSB_OF[((m & -m) * 0x022FDD63CC95386D) >> 58]
      m = m & (m - 1)
      local t25 = (one << 8) | (one >> 8)
      if ((((t25 << 1) & ~FILE_A) | ((t25 >> 1) & ~FILE_H)) & ~(held | last)) ~= 0 then
        still = still & ~one
      end
    end
  end
  return still
end

-- One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
local function boxed_level(c, x, frozen, out)
  local wp = c.wp
  local bp = c.bp
  local wk = c.wk
  local bk = c.bk
  local wx = x.wx
  local bx = x.bx
  local white_frozen = frozen == wk
  local black_frozen = frozen == bk
  local near_white = white_frozen and zone(wk) or 0
  local near_black = black_frozen and zone(bk) or 0
  local w_cone = wp
  local b_cone = bp
  local w_fixed = wp
  local b_fixed = bp
  local w_king = wk
  local b_king = bk
  local w_bish = c.wb
  local b_bish = c.bb
  local w_take = wk
  local b_take = bk
  local changed = true
  while changed do
    local w_boxed = wx & ~(b_king | b_bish)
    local b_boxed = bx & ~(w_king | w_bish)
    local walls = frozen | w_boxed | b_boxed
    local w_wall = (wp & ~b_take) | walls
    local b_wall = (bp & ~w_take) | walls
    local wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
    local bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
    local wc = fill_north(w_cone, ~b_wall)
    local bc = fill_south(b_cone, ~w_wall)
    local w_still = still_bishops(c.wb, wf | w_boxed, b_king | b_bish)
    local b_still = still_bishops(c.bb, bf | b_boxed, w_king | w_bish)
    local w = w_king
    local b = b_king
    local wb = w_bish
    local bb = b_bish
    local open = ~(wf | bf)
    local t26 = bf >> 8
    local w_open = ~(wf | ((t26 << 1) & ~FILE_A) | ((t26 >> 1) & ~FILE_H) | near_black | w_boxed | w_still)
    local t27 = wf << 8
    local b_open = ~(bf | ((t27 << 1) & ~FILE_A) | ((t27 >> 1) & ~FILE_H) | near_white | b_boxed | b_still)
    w = fill_king(w, w_open)
    b = fill_king(b, b_open)
    wb = fill_bishops(wb, open)
    bb = fill_bishops(bb, open)
    local t28 = b_take | b
    local bt = t28 | (fill_south(t28 & ~b_wall, ~b_wall) >> 8)
    local t29 = w_take | w
    local wt = t29 | (fill_north(t29 & ~w_wall, ~w_wall) << 8)
    changed = wc ~= w_cone or bc ~= b_cone or wf ~= w_fixed or bf ~= b_fixed or w ~= w_king or b ~= b_king or wb ~= w_bish or bb ~= b_bish or bt ~= b_take or wt ~= w_take
    w_cone = wc
    b_cone = bc
    w_fixed = wf
    b_fixed = bf
    w_king = w
    b_king = b
    w_bish = wb
    b_bish = bb
    w_take = wt
    b_take = bt
  end
  local w_last = wx & ~(b_king | b_bish)
  local b_last = bx & ~(w_king | w_bish)
  if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & ~FILE_A) | ((w_cone >> 1) & ~FILE_H)) << 8) & b_cone)) ~= 0 then
    return false
  end
  if ((((((w_cone << 1) & ~FILE_A) | ((w_cone >> 1) & ~FILE_H)) << 8) & bx) | (((((b_cone << 1) & ~FILE_A) | ((b_cone >> 1) & ~FILE_H)) >> 8) & wx)) ~= 0 then
    return false   -- a pawn can take one
  end
  if (white_frozen and w_king ~= wk) or (black_frozen and b_king ~= bk) then
    return false
  end
  local t30 = (w_bish << 8) | (w_bish >> 8)
  local t31 = (b_bish << 8) | (b_bish >> 8)
  if (((((t30 << 1) & ~FILE_A) | ((t30 >> 1) & ~FILE_H)) & b_cone) | ((((t31 << 1) & ~FILE_A) | ((t31 >> 1) & ~FILE_H)) & w_cone)) ~= 0 then
    return false
  end
  -- does every step square stay held?
  local w_held = w_fixed | w_last | still_bishops(c.wb, w_fixed | w_last, b_king | b_bish) | (white_frozen and x.wk_holds and wk or 0)
  local b_held = b_fixed | b_last | still_bishops(c.bb, b_fixed | b_last, w_king | w_bish) | (black_frozen and x.bk_holds and bk or 0)
  if ((x.w_steps & ~w_held) | (x.b_steps & ~b_held)) ~= 0 then
    return false
  end
  out.w_cone = w_cone
  out.b_cone = b_cone
  out.w_king = w_king
  out.b_king = b_king
  out.w_bish = w_bish
  out.b_bish = b_bish
  out.boxed = wx | bx
  return true
end

-- A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
local function rook_or_queen_free(b)
  local w = b[8 | 5] | b[8 | 3]
  local v = b[0 | 5] | b[0 | 3]
  return (((((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H)) & ~b[8]) | ((((v << 1) & ~FILE_A) | ((v >> 1) & ~FILE_H)) & ~b[0])) ~= 0
end

-- The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
local function boxed_test(b, side, castling, ask)
  local wk = b[8 | 2]
  local bk = b[0 | 2]
  local none = 0
  local x = {}
  x.wx = b[8 | 4] | b[8 | 5] | b[8 | 3]
  x.bx = b[0 | 4] | b[0 | 5] | b[0 | 3]
  -- A frozen king may hold a step only without a castling right left, and not where a castling leaves
  -- it beside its rook (the tests are not asked after a castling).
  x.wk_holds = (castling & 3) == 0 and (b[8 | 5] & (((wk & (1 << 6)) >> 1) | ((wk & (1 << 2)) << 1))) == 0
  x.bk_holds = (castling & 12) == 0 and (b[0 | 5] & (((bk & (1 << 62)) >> 1) | ((bk & (1 << 58)) << 1))) == 0
  x.w_steps = boxed_steps(b[8 | 4], b[8 | 5], b[8 | 3], b[8] & ~(x.wk_holds and none or wk))
  if x.wx ~= 0 and x.w_steps == 0 then
    return 0
  end
  x.b_steps = boxed_steps(b[0 | 4], b[0 | 5], b[0 | 3], b[0] & ~(x.bk_holds and none or bk))
  if x.bx ~= 0 and x.b_steps == 0 then
    return 0
  end
  local c = {}
  take_census(b, side, c)
  local t32 = (c.wp << 8) | (c.bp >> 8)
  local held = c.wp | c.bp | ((t32 << 1) & ~FILE_A) | ((t32 >> 1) & ~FILE_H)
  local open = ask
  local s = {}
  for i = 0, 2 do
    if open == 0 then
      break
    end
    local frozen = i == 0 and 0 or i == 1 and wk or bk
    local own = i == 1 and (x.wx | c.wb) or (x.bx | c.bb)
    if frozen ~= 0 and (king_from[LSB_OF[((frozen & -frozen) * 0x022FDD63CC95386D) >> 58]] & ~(held | own)) ~= 0 then
      goto continue
    end
    if boxed_level(c, x, frozen, s) then
      open = net_leaks_to(c, s, open)
    end
    ::continue::
  end
  return ask & ~open
end

-- The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
-- no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
local function mater_stuck(b, flagged)
  local mater = flagged ~ 8
  local white = flagged == 8
  local pawns = b[flagged | 1]
  local king = b[flagged | 2]
  local enemy_pawns = b[mater | 1]
  local enemy_king = b[mater | 2]
  local occ = pawns | king | enemy_pawns | enemy_king
  local up = white and (pawns << 8) or (pawns >> 8)
  local enemy_up = not white and (enemy_pawns << 8) or (enemy_pawns >> 8)
  if (enemy_up & ~occ) ~= 0 and (up & ~occ) ~= 0 then
    return false
  end
  local hits = white and sideways(pawns << 8) or sideways(pawns >> 8)
  local enemy_hits = not white and sideways(enemy_pawns << 8) or sideways(enemy_pawns >> 8)
  if (hits & (enemy_pawns | enemy_king)) ~= 0 then
    return false   -- a capture is left
  end
  local one = up & ~occ
  local two = (white and ((one & (white and RANK_3 or RANK_6)) << 8) or ((one & (white and RANK_3 or RANK_6)) >> 8)) & ~occ
  local pushes = one | two
  local near = king_from[LSB_OF[((enemy_king & -enemy_king) * 0x022FDD63CC95386D) >> 58]]
  local steps = king_from[LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]] & ~pawns & ~enemy_hits & ~near
  local check = (king & enemy_hits) ~= 0
  if check and steps == 0 then
    return false   -- mated now
  end
  local stays = pushes ~= 0 and not check   -- a pawn moves instead: the king stays
  if steps == 0 and not stays then
    return true   -- stalemate now
  end
  -- next to the king wherever it goes
  local covered = stays and king_from[LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]] or ALL
  local m = steps
  while m ~= 0 do
    covered = covered & king_from[LSB_OF[((m & -m) * 0x022FDD63CC95386D) >> 58]]
    m = m & (m - 1)
  end
  if (enemy_up & ~(pawns | enemy_pawns | enemy_king | (steps == 0 and king or 0))) ~= 0 then
    return false   -- a pawn may be freed
  end
  if (enemy_hits & pawns) ~= 0 then
    return false   -- or take one
  end
  local blocked = pawns & (not white and ((up & occ) << 8) or ((up & occ) >> 8))   -- these pawns keep their attacks
  if (near & ~(enemy_pawns | (white and sideways(blocked << 8) or sideways(blocked >> 8)) | covered)) ~= 0 then
    return false
  end
  if (pushes & (enemy_hits | near)) ~= 0 then
    return false   -- a push opens a capture
  end
  return (two & (((enemy_pawns << 1) & ~FILE_A) | ((enemy_pawns >> 1) & ~FILE_H))) == 0   -- no en passant
end

-- The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
-- move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
-- this one.
local function forced_step(b, side, after)
  local them = side ~ 8
  local white = side == 8
  local king = b[side | 2]
  local own = b[side | 1]
  local enemies = b[them | 1]
  local checking = (white and sideways(king << 8) or sideways(king >> 8)) & enemies
  local step = king_from[LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]] & ~own & ~(not white and sideways(enemies << 8) or sideways(enemies >> 8)) & ~king_from[lsb(b[them | 2])]
  if step == 0 or (step & (step - 1)) ~= 0 or ((not white and sideways(checking << 8) or sideways(checking >> 8)) & own) ~= 0 then
    return false
  end
  for i = 0, 15 do
    after[i] = b[i]
  end
  after[side | 2] = step
  after[side] = (b[side] & ~king) | step
  after[them | 1] = enemies & ~step
  after[them] = b[them] & ~step
  return true
end

-- One level: of the sides in open, those it leaves open.
local function one_level(c, gaps, frozen, open)
  if gaps ~= 0 then
    return open & ~pairs_level(c, gaps, count(gaps), frozen, open)
  end
  local s = {}
  if not lock_level(c, frozen, s) then
    return open
  end
  return net_leaks_to(c, s, open)
end

-- The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
-- frozen at first, then White's, then Black's.
local function simple_test(b, side, ask)
  local c = {}
  take_census(b, side, c)
  local gaps = (c.wp << 8) & (c.bp >> 8) & ~(c.wp | c.bp)
  local open = one_level(c, gaps, 0, ask)
  if open ~= 0 then
    local t33 = (c.wp << 8) | (c.bp >> 8)
    local held = c.wp | c.bp | ((t33 << 1) & ~FILE_A) | ((t33 >> 1) & ~FILE_H)
    if (king_from[LSB_OF[((c.wk & -c.wk) * 0x022FDD63CC95386D) >> 58]] & ~held) == 0 then
      open = one_level(c, gaps, c.wk, open)
    end
    if open ~= 0 and (king_from[LSB_OF[((c.bk & -c.bk) * 0x022FDD63CC95386D) >> 58]] & ~held) == 0 then
      open = one_level(c, gaps, c.bk, open)
    end
    if (open & (side == 8 and 1 or 2)) ~= 0 and (c.wb | c.bb) == 0 and mater_stuck(b, side) then
      open = open & ~(side == 8 and 1 or 2)
    end
  end
  return ask & ~open
end

-- The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
local function lock_board(b, side, castling, ask)
  local bishops = b[8 | 6] | b[0 | 6]
  local simple = b[8 | 1] | b[0 | 1] | b[8 | 2] | b[0 | 2] | bishops
  if (b[8] | b[0]) ~= simple then
    return rook_or_queen_free(b) and 0 or boxed_test(b, side, castling, ask)
  end
  if bishops == 0 and ((side == 8 and sideways(b[side | 2] << 8) or sideways(b[side | 2] >> 8)) & b[(side ~ 8) | 1]) ~= 0 then
    local after = zeros(16)
    if forced_step(b, side, after) then
      return simple_test(after, side ~ 8, ask)
    end
  end
  return simple_test(b, side, ask)
end

-- ==== 6. The stuck mater and the stalemated side, move by move ====

-- With the side asked about to move and a mater of a king and pawns: does every legal move of that side
-- leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
-- mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
-- whatever the mater plays, the side asked about (a king and pawns) is stalemated.

-- Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
-- behind a double step just made (64: none). An en passant capture counts even where a pin along
-- the rank forbids it, so "none" is always right.
local function can_move(b, mover, en_passant)
  local other = mover ~ 8
  local white = mover == 8
  local pawns = b[mover | 1]
  local king = b[mover | 2]
  local occ = b[8] | b[0]
  local k = LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]
  local steps = king_from[k] & ~b[mover]
  if steps ~= 0 and (steps & ~attacks_of(b, other, occ & ~king)) ~= 0 then
    return true
  end
  if pawns == 0 then
    return false
  end
  local bishops = b[other | 6] | b[other | 3]
  local rooks = b[other | 5] | b[other | 3]
  local checking = ((white and sideways(king << 8) or sideways(king >> 8)) & b[other | 1]) | (knight_from[k] & b[other | 4]) | sliders_on(k, occ, bishops, rooks)
  if (checking & (checking - 1)) ~= 0 then
    return false
  end
  local evade = checking == 0 and ALL or (squares_between(k, LSB_OF[((checking & -checking) * 0x022FDD63CC95386D) >> 58]) | checking)
  local pinned = 0
  local snipers = snipers_on(k, bishops, rooks)
  while snipers ~= 0 do
    local on_line = squares_between(k, LSB_OF[((snipers & -snipers) * 0x022FDD63CC95386D) >> 58]) & occ
    snipers = snipers & (snipers - 1)
    if on_line ~= 0 and not ((on_line & (on_line - 1)) ~= 0) then
      pinned = pinned | (on_line & pawns)
    end
  end
  local passant = en_passant < 64 and (1 << en_passant) or 0
  while pawns ~= 0 do
    local from = LSB_OF[((pawns & -pawns) * 0x022FDD63CC95386D) >> 58]
    local pawn = 1 << from
    local one = (white and (pawn << 8) or (pawn >> 8)) & ~occ
    local two = (white and ((one & (white and RANK_3 or RANK_6)) << 8) or ((one & (white and RANK_3 or RANK_6)) >> 8)) & ~occ
    local hits = white and sideways(pawn << 8) or sideways(pawn >> 8)
    local line = (pinned & pawn) ~= 0 and line_through(k, from) or ALL
    local capture = hits & passant & line
    pawns = pawns & (pawns - 1)
    if ((one | two | (hits & b[other])) & line & evade) ~= 0 then
      return true
    end
    -- an en passant capture answers the check of the pawn it takes too
    if capture ~= 0 and (checking == 0 or (((not white and (capture << 8) or (capture >> 8)) & checking) | (evade & capture)) ~= 0) then
      return true
    end
  end
  return false
end

-- After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
-- a legal move? With quiet, a move that gives check counts as one that leaves it a move.
local function leaves_a_move(b, side, from, to, kind, now, two, en_passant, quiet)
  local mater = side ~ 8
  local after = zeros(16)
  local t = 1 << to
  local taken = en_passant and (mater == 8 and (t << 8) or (t >> 8)) or (t & b[mater])
  for i = 0, 15 do
    after[i] = b[i]
  end
  after[side | kind] = after[side | kind] ~ (1 << from)
  after[side] = after[side] ~ ((1 << from) | t)
  after[mater | 1] = after[mater | 1] & ~taken
  after[mater] = after[mater] & ~taken
  after[side | now] = after[side | now] | t
  if can_move(after, mater, two and ((from + to) >> 1) or 64) then
    return true
  end
  return quiet and (attacks_of(after, side, after[8] | after[0]) & after[mater | 2]) ~= 0
end

-- Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
-- quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
-- (false) with a castling right of side's, or where no single move can mend what is open.
local PIECE_KINDS = {
  [0] = 4, 6, 5, 3
}
local function every_move_sticks(b, side, castling, en_passant, quiet, none_is_right)
  local mater = side ~ 8
  local white = side == 8
  local enemy_pawns = b[mater | 1]
  local enemy_king = b[mater | 2]
  local own = b[side]
  local king = b[side | 2]
  local occ = b[8] | b[0]
  if b[mater] ~= (enemy_pawns | enemy_king) then
    return false
  end
  if (castling & (white and 3 or 12)) ~= 0 then
    return false
  end
  local enemy_hits = not white and sideways(enemy_pawns << 8) or sideways(enemy_pawns >> 8)
  if not quiet and (several((not white and (enemy_pawns << 8) or (enemy_pawns >> 8)) & ~occ) or several(enemy_hits & own)) then
    return false
  end
  local checking = (white and sideways(king << 8) or sideways(king >> 8)) & enemy_pawns
  local check = checking ~= 0
  local twice = (checking & (checking - 1)) ~= 0
  local any = false
  if twice and not quiet then
    return false
  end
  local allowed = not check and ALL or twice and 0 or checking   -- in check: the king's steps, and taking the checking pawn
  local k = LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]
  local targets = king_from[k] & ~own & ~enemy_hits & ~king_from[LSB_OF[((enemy_king & -enemy_king) * 0x022FDD63CC95386D) >> 58]]
  while targets ~= 0 do
    any = true
    if leaves_a_move(b, side, k, LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58], 2, 2, false, false, quiet) then
      return false
    end
    targets = targets & (targets - 1)
  end
  for i = 0, 3 do
    local kind = PIECE_KINDS[i]
    local pieces = b[side | kind]
    while pieces ~= 0 do
      local from = LSB_OF[((pieces & -pieces) * 0x022FDD63CC95386D) >> 58]
      pieces = pieces & (pieces - 1)
      targets = 0
      if kind == 4 then
        targets = knight_from[from]
      end
      if kind == 6 or kind == 3 then
        targets = targets | bishop_from(from, occ)
      end
      if kind == 5 or kind == 3 then
        targets = targets | rook_from(from, occ)
      end
      targets = targets & ~own & allowed
      while targets ~= 0 do
        any = true
        if leaves_a_move(b, side, from, LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58], kind, kind, false, false, quiet) then
          return false
        end
        targets = targets & (targets - 1)
      end
    end
  end
  local passant = en_passant == -1 and 0 or (1 << en_passant)
  local pawns = b[side | 1]
  if check and (twice or ((not white and (passant << 8) or (passant >> 8)) & checking) == 0) then
    passant = 0
  end
  while pawns ~= 0 do
    local from = LSB_OF[((pawns & -pawns) * 0x022FDD63CC95386D) >> 58]
    local hits = white and sideways((1 << from) << 8) or sideways((1 << from) >> 8)
    local one = check and 0 or ((white and ((1 << from) << 8) or ((1 << from) >> 8)) & ~occ)
    local two = (white and ((one & (white and RANK_3 or RANK_6)) << 8) or ((one & (white and RANK_3 or RANK_6)) >> 8)) & ~occ
    pawns = pawns & (pawns - 1)
    targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
    while targets ~= 0 do
      local to = LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58]
      any = true
      targets = targets & (targets - 1)
      if to < 8 or to > 55 then
        for i = 0, 3 do
          if leaves_a_move(b, side, from, to, 1, PIECE_KINDS[i], false, false, quiet) then
            return false
          end
        end
      elseif leaves_a_move(b, side, from, to, 1, 1, (two & (1 << to)) ~= 0, (hits & passant & (1 << to)) ~= 0, quiet) then
        return false
      end
    end
  end
  local t34
  if quiet then
    t34 = none_is_right
  else
    t34 = not check
  end
  return any or t34
end

-- The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
-- has none or more than one.
local function only_move(b, side)
  local other = side ~ 8
  local move = -1
  local white = side == 8
  local pawns = b[side | 1]
  local king = b[side | 2]
  local occ = b[8] | b[0]
  local k = LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58]
  local steps = king_from[k] & ~b[side]
  if steps ~= 0 then
    steps = steps & ~attacks_of(b, other, occ & ~king)
  end
  if (steps & (steps - 1)) ~= 0 then
    return -1
  end
  if steps ~= 0 then
    move = k | (LSB_OF[((steps & -steps) * 0x022FDD63CC95386D) >> 58] << 6)
  end
  local bishops = b[other | 6] | b[other | 3]
  local rooks = b[other | 5] | b[other | 3]
  local checking = ((white and sideways(king << 8) or sideways(king >> 8)) & b[other | 1]) | (knight_from[k] & b[other | 4]) | sliders_on(k, occ, bishops, rooks)
  if (checking & (checking - 1)) ~= 0 then
    return move
  end
  local evade = checking == 0 and ALL or (squares_between(k, LSB_OF[((checking & -checking) * 0x022FDD63CC95386D) >> 58]) | checking)
  local pinned = 0
  local snipers = snipers_on(k, bishops, rooks)
  while snipers ~= 0 do
    local on_line = squares_between(k, LSB_OF[((snipers & -snipers) * 0x022FDD63CC95386D) >> 58]) & occ
    snipers = snipers & (snipers - 1)
    if on_line ~= 0 and not ((on_line & (on_line - 1)) ~= 0) then
      pinned = pinned | (on_line & pawns)
    end
  end
  while pawns ~= 0 do
    local from = LSB_OF[((pawns & -pawns) * 0x022FDD63CC95386D) >> 58]
    local pawn = 1 << from
    local one = (white and (pawn << 8) or (pawn >> 8)) & ~occ
    local two = (white and ((one & (white and RANK_3 or RANK_6)) << 8) or ((one & (white and RANK_3 or RANK_6)) >> 8)) & ~occ
    local targets = (one | two | ((white and sideways(pawn << 8) or sideways(pawn >> 8)) & b[other])) & evade
    pawns = pawns & (pawns - 1)
    if (pinned & pawn) ~= 0 then
      targets = targets & line_through(k, from)
    end
    if targets == 0 then
      goto continue
    end
    if move >= 0 or (targets & (targets - 1)) ~= 0 or (targets & (RANK_1 | RANK_8)) ~= 0 then
      return -1   -- a promotion is four moves
    end
    move = from | (LSB_OF[((targets & -targets) * 0x022FDD63CC95386D) >> 58] << 6)
    ::continue::
  end
  return move
end

-- The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
-- moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
-- en passant right.
local function stalemated_on(b, side, castling, flagged)
  local mater = flagged ~ 8
  if b[flagged] ~= (b[flagged | 1] | b[flagged | 2]) then
    return false
  end
  if (b[mater | 4] | b[mater | 5] | b[mater | 3]) ~= 0 then
    return false
  end
  if side == mater then
    return every_move_sticks(b, mater, castling, -1, true, false)
  end
  local move = only_move(b, flagged)
  if move < 0 then
    return false
  end
  local from = move & 63
  local to = move >> 6
  local f = 1 << from
  local t = 1 << to
  local after = zeros(16)
  for i = 0, 15 do
    after[i] = b[i]
  end
  after[mater | 1] = after[mater | 1] & ~t
  after[mater | 6] = after[mater | 6] & ~t
  after[mater] = after[mater] & ~t
  after[flagged | ((b[flagged | 2] & f) ~= 0 and 2 or 1)] = after[flagged | ((b[flagged | 2] & f) ~= 0 and 2 or 1)] ~ (f | t)
  after[flagged] = after[flagged] ~ (f | t)
  local two = (b[flagged | 1] & f) ~= 0 and (to == from + 16 or from == to + 16)
  return every_move_sticks(after, mater, castling, two and ((from + to) >> 1) or -1, true, true)
end

-- ==== 7. The answers ====

-- No game reaches a board without both kings, or with the two side by side.
local function kings_stand(p)
  if p.white_king == 0 or p.black_king == 0 or (p.white_king & (p.white_king - 1)) ~= 0 or (p.black_king & (p.black_king - 1)) ~= 0 then
    return false
  end
  return (zone(p.white_king) & p.black_king) == 0
end

-- The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
local function write_boards(p, b)
  b[8 | 1] = p.white_pawns
  b[0 | 1] = p.black_pawns
  b[8 | 2] = p.white_king
  b[0 | 2] = p.black_king
  b[8 | 6] = p.white_bishops
  b[0 | 6] = p.black_bishops
  b[8 | 4] = p.white_knights
  b[0 | 4] = p.black_knights
  b[8 | 5] = p.white_rooks
  b[0 | 5] = p.black_rooks
  b[8 | 3] = p.white_queens
  b[0 | 3] = p.black_queens
  b[8] = p.white_pawns | p.white_king | p.white_bishops | p.white_knights | p.white_rooks | p.white_queens
  b[0] = p.black_pawns | p.black_king | p.black_bishops | p.black_knights | p.black_rooks | p.black_queens
end

-- Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
-- stalemated flagged side.
local function proven_sides(p, ask, locks, stalemates)
  if p.en_passant or not kings_stand(p) then
    return 0
  end
  local b = zeros(16)
  write_boards(p, b)
  local side = p.white_to_move and 8 or 0
  local castling = (p.white_castles and 3 or 0) | (p.black_castles and 12 or 0)
  local proven = locks and lock_board(b, side, castling, ask) or 0
  if stalemates then
    if (ask & ~proven & 1) ~= 0 and stalemated_on(b, side, castling, 8) then
      proven = proven | 1
    end
    if (ask & ~proven & 2) ~= 0 and stalemated_on(b, side, castling, 0) then
      proven = proven | 2
    end
  end
  return proven
end

-- Can White (white = true) or Black never be mated, by the lock detector?
local function cannot_be_mated(p, white)
  return proven_sides(p, white and 1 or 2, true, true) ~= 0
end

-- Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
local function never_mated(p)
  return proven_sides(p, 3, true, true)
end

-- Its two halves, for a program that asks them at different times: the lock, and the last rule, the
-- stalemated flagged side.
local function locked(p, white)
  return proven_sides(p, white and 1 or 2, true, false) ~= 0
end

local function stalemated_flagged(p, white)
  return proven_sides(p, white and 1 or 2, false, true) ~= 0
end

-- ==== 8. A FEN's pieces ====

-- The first byte of the text's next field from i on: past what is left of this one, and the spaces.
local function next_field(text, n, i)
  while i < n and text[i] ~= 32 do
    i = i + 1
  end
  while i < n and text[i] == 32 do
    i = i + 1
  end
  return i
end

-- A letter of the castling field: does it name a right whose king and rook stand in place?
local function right_stands(p, c, white)
  local king = white and (p.white_king & RANK_1) or (p.black_king & RANK_8)
  local rooks = white and (p.white_rooks & RANK_1) or (p.black_rooks & RANK_8)
  if king == 0 then
    return false
  end
  local up = white and c or (c - 32)
  local king_file = LSB_OF[((king & -king) * 0x022FDD63CC95386D) >> 58] & 7
  while rooks ~= 0 do
    local file = LSB_OF[((rooks & -rooks) * 0x022FDD63CC95386D) >> 58] & 7
    rooks = rooks & (rooks - 1)
    if up == 75 and file > king_file then
      return true
    end
    if up == 81 and file < king_file then
      return true
    end
    if up ~= 75 and up ~= 81 and file == up - 65 and file ~= king_file then
      return true
    end
  end
  return false
end

-- One man of a FEN, on the squares sq.
local function put_man(p, c, sq)
  if c == 80 then
    p.white_pawns = p.white_pawns | sq
  elseif c == 112 then
    p.black_pawns = p.black_pawns | sq
  elseif c == 75 then
    p.white_king = p.white_king | sq
  elseif c == 107 then
    p.black_king = p.black_king | sq
  elseif c == 66 then
    p.white_bishops = p.white_bishops | sq
  elseif c == 98 then
    p.black_bishops = p.black_bishops | sq
  elseif c == 78 then
    p.white_knights = p.white_knights | sq
  elseif c == 110 then
    p.black_knights = p.black_knights | sq
  elseif c == 82 then
    p.white_rooks = p.white_rooks | sq
  elseif c == 114 then
    p.black_rooks = p.black_rooks | sq
  elseif c == 81 then
    p.white_queens = p.white_queens | sq
  else
    p.black_queens = p.black_queens | sq
  end
end

-- The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
local function read_board(p, text, n)
  local i = 0
  local rank = 7
  local file = 0
  while i < n and text[i] ~= 32 do
    local c = text[i]
    i = i + 1
    if c == 47 then
      rank = rank - 1
      file = 0
    elseif c >= 49 and c <= 56 then
      file = file + (c - 48)
    else
      if rank >= 0 and file < 8 then
        put_man(p, c, 1 << (8 * rank + file))
      end
      file = file + 1
    end
  end
  return next_field(text, n, i)
end

-- The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
-- a pawn can capture onto it.
local function read_fields(p, text, n, from)
  local white = from >= n or text[from] ~= 98
  local i = next_field(text, n, from)
  p.white_to_move = white
  while i < n and text[i] ~= 32 do
    local c = text[i]
    i = i + 1
    if c >= 65 and c <= 90 and right_stands(p, c, true) then
      p.white_castles = true
    end
    if c >= 97 and c <= 122 and right_stands(p, c, false) then
      p.black_castles = true
    end
  end
  i = next_field(text, n, i)
  if i + 1 >= n then
    return
  end
  local target_file = text[i] - 97
  local target_rank = text[i + 1] - 49
  if target_file < 0 or target_file > 7 or target_rank < 0 or target_rank > 7 then
    return
  end
  local target = 1 << (8 * target_rank + target_file)
  p.en_passant = (white and (sideways(target >> 8) & p.white_pawns) or (sideways(target << 8) & p.black_pawns)) ~= 0
end

local function read_pieces(p, text, n)
  local from = read_board(p, text, n)
  read_fields(p, text, n, from)
end

-- The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
local function from_fen(fen)
  local p, text = new_pieces(), {}
  for i = 1, #fen do text[i - 1] = fen:byte(i) end
  read_pieces(p, text, #fen)
  return p
end

return {
  from_fen = from_fen,
  cannot_be_mated = cannot_be_mated,
  never_mated = never_mated,
  locked = locked,
  stalemated_flagged = stalemated_flagged,
}
