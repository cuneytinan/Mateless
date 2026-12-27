-- Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
-- and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
-- a1, bit 1 = b1, ..., bit 63 = h8.
-- The numbers with names stand in the code as numbers. Lua 5.4 or later.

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
    others = 0,   -- knights, rooks and queens of both sides
    en_passant = false,   -- the side to move can capture en passant
  }
end

-- ==== 2. Bitboards ====

local ALL <const> = 0xFFFFFFFFFFFFFFFF
local FILE_A <const> = 0x0101010101010101
local FILE_H <const> = 0x8080808080808080
local RANK_1 <const> = 255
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

-- ==== 3. The static tests: the sides that can never be mated ====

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

-- One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
-- -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
-- structure leaks whichever side is asked about, otherwise the sets the net reads.
local function lock_level(c, out)
  local wp = c.wp
  local bp = c.bp
  local t6 = fill_north(wp, ~(bp & ~c.wk))
  local t7 = fill_south(bp, ~(wp & ~c.bk))
  if ((t6 & RANK_8) | (t7 & RANK_1) | (((((t6 << 1) & ~FILE_A) | ((t6 >> 1) & ~FILE_H)) << 8) & t7)) ~= 0 then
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
    local t8 = bf >> 8
    local w_open = ~(wf | ((t8 << 1) & ~FILE_A) | ((t8 >> 1) & ~FILE_H))
    local t9 = wf << 8
    local b_open = ~(bf | ((t9 << 1) & ~FILE_A) | ((t9 >> 1) & ~FILE_H))
    w = fill_king(w, w_open)
    b = fill_king(b, b_open)
    local t10 = b_take | b
    local bt = t10 | (fill_south(t10 & ~b_wall, ~b_wall) >> 8)
    local t11 = w_take | w
    local wt = t11 | (fill_north(t11 & ~w_wall, ~w_wall) << 8)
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
    local t12 = (w_bish << 8) | (w_bish >> 8)   -- a bishop meets a pawn's path
    local t13 = (b_bish << 8) | (b_bish >> 8)
    if (((((t12 << 1) & ~FILE_A) | ((t12 >> 1) & ~FILE_H)) & b_cone) | ((((t13 << 1) & ~FILE_A) | ((t13 >> 1) & ~FILE_H)) & w_cone)) ~= 0 then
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

-- ==== 4. The answers ====

-- No game reaches a board without both kings, or with the two side by side.
local function kings_stand(p)
  if p.white_king == 0 or p.black_king == 0 or (p.white_king & (p.white_king - 1)) ~= 0 or (p.black_king & (p.black_king - 1)) ~= 0 then
    return false
  end
  return (zone(p.white_king) & p.black_king) == 0
end

-- Of the sides in ask, those the lock proves.
local function proven_sides(p, ask)
  if p.others ~= 0 or p.en_passant or not kings_stand(p) then
    return 0
  end
  local c = {}
  c.wp = p.white_pawns
  c.bp = p.black_pawns
  c.wk = p.white_king
  c.bk = p.black_king
  c.wb = p.white_bishops
  c.bb = p.black_bishops
  c.w_twin = twin_squares(c.wb)
  c.b_twin = twin_squares(c.bb)
  return lock_census(c, ask)
end

-- Can White (white = true) or Black never be mated, by the lock detector?
local function cannot_be_mated(p, white)
  return proven_sides(p, white and 1 or 2) ~= 0
end

-- Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
local function never_mated(p)
  return proven_sides(p, 3)
end

-- ==== 5. A FEN's pieces ====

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
  else
    p.others = p.others | sq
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
}
