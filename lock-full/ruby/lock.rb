# frozen_string_literal: true

# Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
# pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
# integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
module Lock
  def self.lsb(w)
    (w & -w).bit_length - 1
  end

  def self.count(w)
    n = 0
    while w != 0
      w &= w - 1
      n += 1
    end
    n
  end

  # ==== 1. What the lock detector reads ====

  # What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
  class Pieces
    attr_accessor :white_pawns, :black_pawns, :white_king, :black_king, :white_bishops, :black_bishops,
                  :white_knights, :black_knights, :white_rooks, :black_rooks, :white_queens, :black_queens,
                  :white_to_move, :en_passant, :white_castles, :black_castles

    def initialize
      @white_pawns = 0
      @black_pawns = 0
      @white_king = 0
      @black_king = 0
      @white_bishops = 0
      @black_bishops = 0
      @white_knights = 0
      @black_knights = 0
      @white_rooks = 0
      @black_rooks = 0
      @white_queens = 0
      @black_queens = 0
      @white_to_move = false
      @en_passant = false   # the side to move can capture en passant
      @white_castles = false   # White has a castling right (its king and that rook in place)
      @black_castles = false
    end
  end

  # ==== 2. Pieces, colours, squares ====

  # A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  BLACK = 0
  WHITE = 8
  PAWN = 1
  KING = 2
  QUEEN = 3
  KNIGHT = 4
  ROOK = 5
  BISHOP = 6
  NO_SQUARE = -1

  # ==== 3. Bitboards ====

  ALL = 0xFFFFFFFFFFFFFFFF
  FILE_A = 0x0101010101010101
  FILE_H = 0x8080808080808080
  FILE_AB = 0x0303030303030303
  FILE_GH = 0xC0C0C0C0C0C0C0C0
  RANK_1 = 255
  RANK_3 = 0x0000000000FF0000
  RANK_6 = 0x0000FF0000000000
  RANK_8 = 0xFF00000000000000
  DARK_SQUARES = 0xAA55AA55AA55AA55   # a1 is dark

  # Every square of the set and its eight neighbours.
  def self.zone(w)
    v = (w | (w << 8) | (w >> 8)) & ALL
    return v | ((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)
  end

  # The squares a knight and a king step to.
  KNIGHT_FROM = [
    0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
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
  ].freeze
  KING_FROM = [
    0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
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
  ].freeze

  # Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
  def self.bishops_see(from, occ)
    open = occ ^ ALL
    seen = 0
    ne = from
    nw = from
    se = from
    sw = from
    while (ne | nw | se | sw) != 0
      ne = (ne << 9) & 0xFEFEFEFEFEFEFEFE
      nw = (nw << 7) & 0x7F7F7F7F7F7F7F7F
      se = (se >> 7) & 0xFEFEFEFEFEFEFEFE
      sw = (sw >> 9) & 0x7F7F7F7F7F7F7F7F
      seen |= ne | nw | se | sw
      ne &= open
      nw &= open
      se &= open
      sw &= open
    end
    return seen
  end

  def self.rooks_see(from, occ)
    open = occ ^ ALL
    seen = 0
    n = from
    s = from
    e = from
    w = from
    while (n | s | e | w) != 0
      n = (n << 8) & ALL
      s = s >> 8
      e = (e << 1) & 0xFEFEFEFEFEFEFEFE
      w = (w >> 1) & 0x7F7F7F7F7F7F7F7F
      seen |= n | s | e | w
      n &= open
      s &= open
      e &= open
      w &= open
    end
    return seen
  end

  def self.bishop_from(sq, occ)
    return bishops_see((1 << sq) & ALL, occ)
  end

  def self.rook_from(sq, occ)
    return rooks_see((1 << sq) & ALL, occ)
  end

  # Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
  def self.sliders_on(sq, occ, bishops, rooks)
    seen = 0
    if bishops != 0
      seen = bishop_from(sq, occ) & bishops
    end
    if rooks != 0
      seen |= rook_from(sq, occ) & rooks
    end
    return seen
  end

  def self.snipers_on(sq, bishops, rooks)
    return sliders_on(sq, 0, bishops, rooks)
  end

  # The squares strictly between a and b on one line, and the whole line through them.
  def self.squares_between(a, b)
    slant = bishop_from(a, (1 << b) & ALL)
    if (slant & (1 << b)) != 0
      return slant & bishop_from(b, (1 << a) & ALL)
    end
    return rook_from(a, (1 << b) & ALL) & rook_from(b, (1 << a) & ALL)
  end

  def self.line_through(a, b)
    slant = bishop_from(a, 0)
    return (((slant & (1 << b)) != 0 ? slant & bishop_from(b, 0) : rook_from(a, 0) & rook_from(b, 0)) | (1 << a) | (1 << b)) & ALL
  end

  # ==== 4. Attacks ====

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  def self.attacks_of(bb, by, occ)
    a = (by == WHITE ? (((t2 = (bb[by | PAWN] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = bb[by | PAWN] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) | KING_FROM[lsb(bb[by | KING])]
    n = bb[by | KNIGHT]
    if n != 0
      one = ((n << 1) & 0xFEFEFEFEFEFEFEFE) | ((n >> 1) & 0x7F7F7F7F7F7F7F7F)
      two = ((n << 2) & 0xFCFCFCFCFCFCFCFC) | ((n >> 2) & 0x3F3F3F3F3F3F3F3F)
      a |= ((one << 16) | (one >> 16) | (two << 8) | (two >> 8)) & ALL
    end
    r = bb[by | ROOK] | bb[by | QUEEN]
    b = bb[by | BISHOP] | bb[by | QUEEN]
    if r != 0
      a |= rooks_see(r, occ)
    end
    if b != 0
      a |= bishops_see(b, occ)
    end
    return a
  end

  # ==== 5. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  ASK_WHITE = 1
  ASK_BLACK = 2
  ASK_BOTH = 3

  # The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  # bitboards, the side to move and the en passant square; it plays no move.

  # What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  # squares where its king's second flight rule does not count (its twin bishops may stand there).
  class Census
    attr_accessor :wp, :bp, :wk, :bk, :wb, :bb, :w_twin, :b_twin, :side

    def initialize
      @wp = 0
      @bp = 0
      @wk = 0
      @bk = 0
      @wb = 0
      @bb = 0
      @w_twin = 0
      @b_twin = 0
      @side = 0
    end
  end

  # What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  # and the squares that boxed men hold.
  class Reach
    attr_accessor :w_cone, :b_cone, :w_king, :b_king, :w_bish, :b_bish, :boxed

    def initialize
      @w_cone = 0
      @b_cone = 0
      @w_king = 0
      @b_king = 0
      @w_bish = 0
      @b_bish = 0
      @boxed = 0
    end
  end

  # Every square reachable from g by steps north (south) through squares of p, in three shifts.
  def self.fill_north(g, p)
    a = g | (p & (g << 8))
    q = p & (p << 8)
    b = a | (q & (a << 16))
    r = q & (q << 16)
    return b | (r & (b << 32))
  end

  def self.fill_south(g, p)
    a = g | (p & (g >> 8))
    q = p & (p >> 8)
    b = a | (q & (a >> 16))
    r = q & (q >> 16)
    return b | (r & (b >> 32))
  end

  # The king's reach from k through the squares of m.
  def self.fill_king(k, m)
    not_a = m & 0xFEFEFEFEFEFEFEFE
    not_h = m & 0x7F7F7F7F7F7F7F7F
    last = 0
    w = k
    while w != last
      v = (w | (w << 8) | (w >> 8)) & ALL
      last = w
      w |= (v & m) | ((v << 1) & not_a) | ((v >> 1) & not_h)
    end
    return w
  end

  # The bishops' reach from b through the squares of m.
  def self.fill_bishops(b, m)
    not_a = m & 0xFEFEFEFEFEFEFEFE
    not_h = m & 0x7F7F7F7F7F7F7F7F
    last = 0
    w = b
    while w != last
      v = ((w << 8) | (w >> 8)) & ALL
      last = w
      w |= ((v << 1) & not_a) | ((v >> 1) & not_h)
    end
    return w
  end

  # Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  # at most one; the king squares where it may not be used.
  def self.twin_squares(b)
    dark = b & DARK_SQUARES
    light = b & 0x55AA55AA55AA55AA
    return ((dark & (dark - 1)) != 0 ? 0x55AA55AA55AA55AA : 0) | ((light & (light - 1)) != 0 ? DARK_SQUARES : 0)
  end

  def self.take_census(b, side, c)
    c.side = side
    c.wp = b[WHITE | PAWN]
    c.bp = b[BLACK | PAWN]
    c.wk = b[WHITE | KING]
    c.bk = b[BLACK | KING]
    c.wb = b[WHITE | BISHOP]
    c.bb = b[BLACK | BISHOP]
    c.w_twin = twin_squares(c.wb)
    c.b_twin = twin_squares(c.bb)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  def self.net_catches(hits, king, bishops, cone, mater, boxed, twins)
    free = (cone | boxed | zone(mater) | hits) ^ ALL
    spare = free & ~bishops
    two = ((free << 8) | (free >> 8)) & (((free << 1) & 0xFEFEFEFEFEFEFEFE) | ((free >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~twins
    return (hits & king & ~((((spare << 1) & 0xFEFEFEFEFEFEFEFE) | ((spare >> 1) & 0x7F7F7F7F7F7F7F7F) | (spare << 8) | (spare >> 8) | two) & ALL)) != 0
  end

  # Of the sides in ask, those whose king the net can catch.
  def self.net_leaks_to(c, s, ask)
    leaks = 0
    if (ask & ASK_WHITE) != 0
      hits = (((t1 = ((s.b_bish << 8) | (s.b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t4 = s.b_cone >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t4 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin)
        leaks |= ASK_WHITE
      end
    end
    if (ask & ASK_BLACK) != 0
      hits = (((t1 = ((s.w_bish << 8) | (s.w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t5 = (s.w_cone << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t5 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin)
        leaks |= ASK_BLACK
      end
    end
    return leaks
  end

  # The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
  # square (0: none), and the level fails if it can move after all.
  def self.stalemate_guard(taken, reach, shut, enemy_king, enemy_bishops, block)
    guard = 0
    while taken != 0
      sq = (((taken & -taken).bit_length) - 1)
      pawn = (1 << sq) & ALL
      near = KING_FROM[sq]
      from = near & enemy_king
      kings = reach & ~(near | pawn)
      closed = shut | near | pawn
      held = true
      taken &= taken - 1
      while kings != 0 && held
        k = (((kings & -kings).bit_length) - 1)
        kings &= kings - 1
        if (KING_FROM[k] & ~closed) != 0
          held = false
        elsif enemy_bishops && (bishop_from(k, block | pawn) & from) != 0
          held = false
        end
      end
      if held
        guard |= pawn
      end
    end
    return guard
  end

  # The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
  # squares it can step to: those, or its own square when the rule does not apply (no step at all, a
  # pawn that can take the checking one, a bishop on the board).
  def self.check_seed(c)
    white = c.side == WHITE
    king = white ? c.wk : c.bk
    enemy = white ? c.bk : c.wk
    own = white ? c.wp : c.bp
    pawns = white ? c.bp : c.wp
    if (c.wb | c.bb) != 0
      return king
    end
    checking = (white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & pawns
    if checking == 0
      return king
    end
    steps = KING_FROM[(((king & -king).bit_length) - 1)] & ~own & ~(!white ? (((t2 = (pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~KING_FROM[(((enemy & -enemy).bit_length) - 1)]
    if steps == 0 || ((!white ? (((t2 = (checking << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = checking >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & own) != 0
      return king
    end
    return steps
  end

  # One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  def self.lock_level(c, frozen, out)
    wp = c.wp
    bp = c.bp
    wk = c.wk
    bk = c.bk
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    if (((t6 = fill_north(wp, ((bp & ~wk) | frozen) ^ ALL)) & RANK_8) | ((t7 = fill_south(bp, ((wp & ~bk) | frozen) ^ ALL)) & RANK_1) | (((((t6 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t6 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t7)) != 0
      return false
    end
    near_white = white_frozen ? zone(wk) : 0
    near_black = black_frozen ? zone(bk) : 0
    w_seed = frozen == 0 && c.side == WHITE ? check_seed(c) : wk
    b_seed = frozen == 0 && c.side == BLACK ? check_seed(c) : bk
    w_fixed = wp
    b_fixed = bp
    w_king = w_seed
    b_king = b_seed
    w_take = w_seed
    b_take = b_seed
    w_wall = ALL
    b_wall = ALL
    w_guard = ALL
    b_guard = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = (wp & ~(b_take & ~w_guard)) | frozen
      b_wall = (bp & ~(w_take & ~b_guard)) | frozen
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      b_hits = (((t8 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t8 >> 1) & 0x7F7F7F7F7F7F7F7F)
      w_hits = (((t9 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t9 >> 1) & 0x7F7F7F7F7F7F7F7F)
      w = w_king
      b = b_king
      w_open = (wf | b_hits | near_black) ^ ALL
      b_open = (bf | w_hits | near_white) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      if (white_frozen && w != wk) || (black_frozen && b != bk)
        return false   # the frozen king can move
      end
      bt = (t10 = b_take | b) | (fill_south(t10 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t11 = w_take | w) | (fill_north(t11 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
      block = wf | bf
      w_taken = wp & bt & wf
      b_taken = bp & wt & bf
      wg = 0
      bg = 0
      if c.wb == 0 && w_taken != 0 && wp == wf
        wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.bb != 0, block)
      end
      if c.bb == 0 && b_taken != 0 && bp == bf
        bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.wb != 0, block)
      end
      changed = wg != w_guard || bg != b_guard || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take
      w_fixed = wf
      b_fixed = bf
      w_king = w
      b_king = b
      w_take = wt
      b_take = bt
      w_guard = wg
      b_guard = bg
    end
    if (w_guard | b_guard) != 0   # a king that takes a guarded pawn ends the game: its reach stops there
      w_open = (w_fixed | (((t12 = b_fixed >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t12 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black | (bp & b_guard)) ^ ALL
      b_open = (b_fixed | (((t13 = (w_fixed << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t13 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white | (wp & w_guard)) ^ ALL
      w_king = w_seed
      b_king = b_seed
      w_king = fill_king(w_king, w_open)
      b_king = fill_king(b_king, b_open)
    end
    w_cone = fill_north(wp, b_wall ^ ALL)
    b_cone = fill_south(bp, w_wall ^ ALL)
    w_bish = c.wb
    b_bish = c.bb
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0
      return false
    end
    if (w_bish | b_bish) != 0
      open = (w_fixed | b_fixed) ^ ALL
      w_bish = fill_bishops(w_bish, open)
      b_bish = fill_bishops(b_bish, open)
      if ((((((t1 = ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 = ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0
        return false   # a bishop meets a pawn's path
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

  # Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  # them: the reachable positions fall into three families by what the pair has done: A, neither has
  # moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  # one does. With k pairs there are 3^k families, each started from the ones a step before it.
  MAX_PAIRS = 3

  # A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  # squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  class Family
    attr_accessor :wp, :bp, :wall, :w_king, :b_king, :w_take, :b_take, :w_bish, :b_bish, :w_cone, :b_cone,
                  :w_fixed, :b_fixed

    def initialize
      @wp = 0
      @bp = 0
      @wall = 0
      @w_king = 0
      @b_king = 0
      @w_take = 0
      @b_take = 0
      @w_bish = 0
      @b_bish = 0
      @w_cone = 0
      @b_cone = 0
      @w_fixed = 0
      @b_fixed = 0
    end
  end

  # lock_level on a family, in place.
  def self.family_level(c, g, frozen)
    wp = g.wp
    bp = g.bp
    wk = c.wk
    bk = c.bk
    wall = g.wall | frozen
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = white_frozen ? zone(wk) : 0
    near_black = black_frozen ? zone(bk) : 0
    if (((t14 = fill_north(wp, ((bp & ~g.w_take) | wall) ^ ALL)) & RANK_8) | ((t15 = fill_south(bp, ((wp & ~g.b_take) | wall) ^ ALL)) & RANK_1) | (((((t14 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t14 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t15)) != 0
      return false
    end
    w_fixed = wp
    b_fixed = bp
    w_king = g.w_king
    b_king = g.b_king
    w_take = g.w_take
    b_take = g.b_take
    w_wall = ALL
    b_wall = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = (wp & ~b_take) | wall
      b_wall = (bp & ~w_take) | wall
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      w = w_king
      b = b_king
      w_open = (wf | (((t16 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t16 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black) ^ ALL
      b_open = (bf | (((t17 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t17 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      if (white_frozen && w != wk) || (black_frozen && b != bk)
        return false
      end
      bt = (t18 = b_take | b) | (fill_south(t18 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t19 = w_take | w) | (fill_north(t19 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
      changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take
      w_fixed = wf
      b_fixed = bf
      w_king = w
      b_king = b
      w_take = wt
      b_take = bt
    end
    w_cone = fill_north(wp, b_wall ^ ALL)
    b_cone = fill_south(bp, w_wall ^ ALL)
    w_bish = g.w_bish
    b_bish = g.b_bish
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0
      return false
    end
    if (w_bish | b_bish) != 0
      open = (w_fixed | b_fixed) ^ ALL
      w_bish = fill_bishops(w_bish, open)
      b_bish = fill_bishops(b_bish, open)
      if ((((((t1 = ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 = ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0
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

  # A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
  # that have not moved; they must be fixed.
  def self.family_proves(c, g, frozen, held, ask)
    if !family_level(c, g, frozen)
      return 0
    end
    if (held & ~(g.w_fixed | g.b_fixed)) != 0
      return 0
    end
    s = Reach.new
    s.w_cone = g.w_cone
    s.b_cone = g.b_cone
    s.w_king = g.w_king
    s.b_king = g.b_king
    s.w_bish = g.w_bish
    s.b_bish = g.b_bish
    s.boxed = 0
    return ask & ~net_leaks_to(c, s, ask)
  end

  # The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
  POWER_OF_3 = [1, 3, 9, 27].freeze
  def self.families_prove(c, first, gaps, k, frozen, ask)
    sets = Array.new(162, 0)   # of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    gap = Array.new(3, 0)
    0.upto(k - 1) do |i|
      gap[i] = (1 << (((gaps & -gaps).bit_length) - 1)) & ALL
      gaps &= gaps - 1
    end
    sets[0] = first.w_king
    sets[1] = first.b_king
    sets[2] = first.w_take
    sets[3] = first.b_take
    sets[4] = first.w_bish
    sets[5] = first.b_bish
    1.upto(POWER_OF_3[k] - 1) do |f|
      if ask == 0
        return 0
      end
      g = Family.new
      g.wp = c.wp
      g.bp = c.bp
      g.wall = 0
      g.w_king = 0
      g.b_king = 0
      g.w_take = 0
      g.b_take = 0
      g.w_bish = 0
      g.b_bish = 0
      held = 0
      rest = f
      0.upto(k - 1) do |i|
        state = rest % 3
        pawn = state == 1 ? gap[i] >> 8 : (gap[i] << 8) & ALL
        rest /= 3
        if state == 0
          g.wall |= gap[i]
          held |= ((gap[i] >> 8) | (gap[i] << 8)) & ALL
          next
        end
        if state == 1
          g.wp = (g.wp & ~pawn) | gap[i]
        else
          g.bp = (g.bp & ~pawn) | gap[i]
        end
        from = 6 * (f - state * POWER_OF_3[i])
        g.w_king |= sets[from] & ~gap[i]
        g.b_king |= sets[from + 1] & ~gap[i]
        g.w_take |= sets[from + 2]
        g.b_take |= sets[from + 3]
        g.w_bish |= sets[from + 4] & ~gap[i]
        g.b_bish |= sets[from + 5] & ~gap[i]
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

  # A level with open pairs: the families first, then the level itself for the sides family A did not leak
  # to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
  def self.pairs_level(c, gaps, k, frozen, ask)
    rest = ask
    proven = 0
    s = Reach.new
    if k <= MAX_PAIRS
      g = Family.new
      g.wp = c.wp
      g.bp = c.bp
      g.wall = gaps
      g.w_king = c.wk
      g.b_king = c.bk
      g.w_take = c.wk
      g.b_take = c.bk
      g.w_bish = c.wb
      g.b_bish = c.bb
      if !family_level(c, g, frozen)
        return 0
      end
      s.w_cone = g.w_cone
      s.b_cone = g.b_cone
      s.w_king = g.w_king
      s.b_king = g.b_king
      s.w_bish = g.w_bish
      s.b_bish = g.b_bish
      s.boxed = 0
      if (((gaps >> 8) | (gaps << 8)) & ~(g.w_fixed | g.b_fixed) & ALL) == 0
        rest = ask & ~net_leaks_to(c, s, ask)
        if rest != 0
          proven = families_prove(c, g, gaps, k, frozen, rest)
        end
      end
      rest &= ~proven
    end
    if rest != 0 && lock_level(c, frozen, s)
      proven |= rest & ~net_leaks_to(c, s, rest)
    end
    return proven
  end

  # Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  # another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  # it only stands in the way.
  class Boxes
    attr_accessor :wx, :bx, :w_steps, :b_steps, :wk_holds, :bk_holds

    def initialize
      @wx = 0
      @bx = 0
      @w_steps = 0
      @b_steps = 0
      @wk_holds = false
      @bk_holds = false
    end
  end

  # The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  def self.boxed_steps(knights, rooks, queens, own)
    straight = rooks | queens
    steps = (((straight << 1) & 0xFEFEFEFEFEFEFEFE) | ((straight >> 1) & 0x7F7F7F7F7F7F7F7F) | (straight << 8) | (straight >> 8) | (((t1 = ((queens << 8) | (queens >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ALL
    if (steps & ~own) != 0
      return 0
    end
    while knights != 0
      steps |= KNIGHT_FROM[(((knights & -knights).bit_length) - 1)]
      knights &= knights - 1
    end
    return (steps & ~own) != 0 ? 0 : steps
  end

  # Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  # and out of the enemy king's and bishops' reach.
  def self.still_bishops(b, held, enemy_reach)
    still = b & ~enemy_reach
    last = 0
    while still != last
      m = still
      last = still
      while m != 0
        one = (1 << (((m & -m).bit_length) - 1)) & ALL
        m &= m - 1
        if (((((t1 = ((one << 8) | (one >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~(held | last)) != 0
          still &= ~one
        end
      end
    end
    return still
  end

  # One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
  def self.boxed_level(c, x, frozen, out)
    wp = c.wp
    bp = c.bp
    wk = c.wk
    bk = c.bk
    wx = x.wx
    bx = x.bx
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = white_frozen ? zone(wk) : 0
    near_black = black_frozen ? zone(bk) : 0
    w_cone = wp
    b_cone = bp
    w_fixed = wp
    b_fixed = bp
    w_king = wk
    b_king = bk
    w_bish = c.wb
    b_bish = c.bb
    w_take = wk
    b_take = bk
    changed = true
    while changed
      w_boxed = wx & ~(b_king | b_bish)
      b_boxed = bx & ~(w_king | w_bish)
      walls = frozen | w_boxed | b_boxed
      w_wall = (wp & ~b_take) | walls
      b_wall = (bp & ~w_take) | walls
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      wc = fill_north(w_cone, b_wall ^ ALL)
      bc = fill_south(b_cone, w_wall ^ ALL)
      w_still = still_bishops(c.wb, wf | w_boxed, b_king | b_bish)
      b_still = still_bishops(c.bb, bf | b_boxed, w_king | w_bish)
      w = w_king
      b = b_king
      wb = w_bish
      bb = b_bish
      open = (wf | bf) ^ ALL
      w_open = (wf | (((t20 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t20 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black | w_boxed | w_still) ^ ALL
      b_open = (bf | (((t21 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t21 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white | b_boxed | b_still) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      wb = fill_bishops(wb, open)
      bb = fill_bishops(bb, open)
      bt = (t22 = b_take | b) | (fill_south(t22 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t23 = w_take | w) | (fill_north(t23 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
      changed = wc != w_cone || bc != b_cone || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || wb != w_bish || bb != b_bish || bt != b_take || wt != w_take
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
    w_last = wx & ~(b_king | b_bish)
    b_last = bx & ~(w_king | w_bish)
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0
      return false
    end
    if ((((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & bx) | (((((b_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((b_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) >> 8) & wx)) != 0
      return false   # a pawn can take one
    end
    if (white_frozen && w_king != wk) || (black_frozen && b_king != bk)
      return false
    end
    if ((((((t1 = ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 = ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0
      return false
    end
    # does every step square stay held?
    w_held = w_fixed | w_last | still_bishops(c.wb, w_fixed | w_last, b_king | b_bish) | (white_frozen && x.wk_holds ? wk : 0)
    b_held = b_fixed | b_last | still_bishops(c.bb, b_fixed | b_last, w_king | w_bish) | (black_frozen && x.bk_holds ? bk : 0)
    if ((x.w_steps & ~w_held) | (x.b_steps & ~b_held)) != 0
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

  # A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
  def self.rook_or_queen_free(b)
    w = b[WHITE | ROOK] | b[WHITE | QUEEN]
    v = b[BLACK | ROOK] | b[BLACK | QUEEN]
    return (((((w << 1) & 0xFEFEFEFEFEFEFEFE) | ((w >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~b[WHITE]) | ((((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~b[BLACK])) != 0
  end

  # The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  def self.boxed_test(b, side, castling, ask)
    wk = b[WHITE | KING]
    bk = b[BLACK | KING]
    none = 0
    x = Boxes.new
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN]
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    x.wk_holds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & (1 << 6)) >> 1) | ((wk & (1 << 2)) << 1))) == 0
    x.bk_holds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & (1 << 62)) >> 1) | ((bk & (1 << 58)) << 1))) == 0
    x.w_steps = boxed_steps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wk_holds ? none : wk))
    if x.wx != 0 && x.w_steps == 0
      return 0
    end
    x.b_steps = boxed_steps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bk_holds ? none : bk))
    if x.bx != 0 && x.b_steps == 0
      return 0
    end
    c = Census.new
    take_census(b, side, c)
    held = c.wp | c.bp | (((t24 = ((c.wp << 8) | (c.bp >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t24 >> 1) & 0x7F7F7F7F7F7F7F7F)
    open = ask
    s = Reach.new
    0.upto(2) do |i|
      if open == 0
        break
      end
      frozen = i == 0 ? 0 : i == 1 ? wk : bk
      own = i == 1 ? x.wx | c.wb : x.bx | c.bb
      if frozen != 0 && (KING_FROM[(((frozen & -frozen).bit_length) - 1)] & ~(held | own)) != 0
        next
      end
      if boxed_level(c, x, frozen, s)
        open = net_leaks_to(c, s, open)
      end
    end
    return ask & ~open
  end

  # The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  # no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
  def self.mater_stuck(b, flagged)
    mater = flagged ^ WHITE
    white = flagged == WHITE
    pawns = b[flagged | PAWN]
    king = b[flagged | KING]
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    occ = pawns | king | enemy_pawns | enemy_king
    up = white ? (pawns << 8) & ALL : pawns >> 8
    enemy_up = !white ? (enemy_pawns << 8) & ALL : enemy_pawns >> 8
    if (enemy_up & ~occ) != 0 && (up & ~occ) != 0
      return false
    end
    hits = white ? (((t2 = (pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    enemy_hits = !white ? (((t2 = (enemy_pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = enemy_pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    if (hits & (enemy_pawns | enemy_king)) != 0
      return false   # a capture is left
    end
    one = up & ~occ
    two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
    pushes = one | two
    near = KING_FROM[(((enemy_king & -enemy_king).bit_length) - 1)]
    steps = KING_FROM[(((king & -king).bit_length) - 1)] & ~pawns & ~enemy_hits & ~near
    check = (king & enemy_hits) != 0
    if check && steps == 0
      return false   # mated now
    end
    stays = pushes != 0 && !check   # a pawn moves instead: the king stays
    if steps == 0 && !stays
      return true   # stalemate now
    end
    covered = stays ? KING_FROM[(((king & -king).bit_length) - 1)] : ALL   # next to the king wherever it goes
    m = steps
    while m != 0
      covered &= KING_FROM[(((m & -m).bit_length) - 1)]
      m &= m - 1
    end
    if (enemy_up & ~(pawns | enemy_pawns | enemy_king | (steps == 0 ? king : 0))) != 0
      return false   # a pawn may be freed
    end
    if (enemy_hits & pawns) != 0
      return false   # or take one
    end
    blocked = pawns & (!white ? ((up & occ) << 8) & ALL : (up & occ) >> 8)   # these pawns keep their attacks
    if (near & ~(enemy_pawns | (white ? (((t2 = (blocked << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = blocked >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) | covered)) != 0
      return false
    end
    if (pushes & (enemy_hits | near)) != 0
      return false   # a push opens a capture
    end
    return (two & (((enemy_pawns << 1) & 0xFEFEFEFEFEFEFEFE) | ((enemy_pawns >> 1) & 0x7F7F7F7F7F7F7F7F))) == 0   # no en passant
  end

  # The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  # move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  # this one.
  def self.forced_step(b, side, after)
    them = side ^ WHITE
    white = side == WHITE
    king = b[side | KING]
    own = b[side | PAWN]
    enemies = b[them | PAWN]
    checking = (white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & enemies
    step = KING_FROM[(((king & -king).bit_length) - 1)] & ~own & ~(!white ? (((t2 = (enemies << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = enemies >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~KING_FROM[lsb(b[them | KING])]
    if step == 0 || (step & (step - 1)) != 0 || ((!white ? (((t2 = (checking << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = checking >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & own) != 0
      return false
    end
    0.upto(15) do |i|
      after[i] = b[i]
    end
    after[side | KING] = step
    after[side] = (b[side] & ~king) | step
    after[them | PAWN] = enemies & ~step
    after[them] = b[them] & ~step
    return true
  end

  # One level: of the sides in open, those it leaves open.
  def self.one_level(c, gaps, frozen, open)
    if gaps != 0
      return open & ~pairs_level(c, gaps, count(gaps), frozen, open)
    end
    s = Reach.new
    if !lock_level(c, frozen, s)
      return open
    end
    return net_leaks_to(c, s, open)
  end

  # The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  # frozen at first, then White's, then Black's.
  def self.simple_test(b, side, ask)
    c = Census.new
    take_census(b, side, c)
    gaps = (c.wp << 8) & (c.bp >> 8) & ~(c.wp | c.bp)
    open = one_level(c, gaps, 0, ask)
    if open != 0
      held = c.wp | c.bp | (((t25 = ((c.wp << 8) | (c.bp >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t25 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if (KING_FROM[lsb(c.wk)] & ~held) == 0
        open = one_level(c, gaps, c.wk, open)
      end
      if open != 0 && (KING_FROM[lsb(c.bk)] & ~held) == 0
        open = one_level(c, gaps, c.bk, open)
      end
      if (open & (side == WHITE ? ASK_WHITE : ASK_BLACK)) != 0 && (c.wb | c.bb) == 0 && mater_stuck(b, side)
        open &= ~(side == WHITE ? ASK_WHITE : ASK_BLACK)
      end
    end
    return ask & ~open
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  def self.lock_board(b, side, castling, ask)
    bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP]
    simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops
    if (b[WHITE] | b[BLACK]) != simple
      return rook_or_queen_free(b) ? 0 : boxed_test(b, side, castling, ask)
    end
    if bishops == 0 && ((side == WHITE ? (((t2 = (b[side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = b[side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[(side ^ WHITE) | PAWN]) != 0
      after = Array.new(16, 0)
      if forced_step(b, side, after)
        return simple_test(after, side ^ WHITE, ask)
      end
    end
    return simple_test(b, side, ask)
  end

  # ==== 6. The stuck mater and the stalemated side, move by move ====

  # With the side asked about to move and a mater of a king and pawns: does every legal move of that side
  # leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
  # mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
  # whatever the mater plays, the side asked about (a king and pawns) is stalemated.

  # Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
  # behind a double step just made (64: none). An en passant capture counts even where a pin along
  # the rank forbids it, so "none" is always right.
  def self.can_move(b, mover, en_passant)
    other = mover ^ WHITE
    white = mover == WHITE
    pawns = b[mover | PAWN]
    king = b[mover | KING]
    occ = b[WHITE] | b[BLACK]
    k = (((king & -king).bit_length) - 1)
    steps = KING_FROM[k] & ~b[mover]
    if steps != 0 && (steps & ~attacks_of(b, other, occ & ~king)) != 0
      return true
    end
    if pawns == 0
      return false
    end
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = ((white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | sliders_on(k, occ, bishops, rooks)
    if (checking & (checking - 1)) != 0
      return false
    end
    evade = checking == 0 ? ALL : squares_between(k, (((checking & -checking).bit_length) - 1)) | checking
    pinned = 0
    snipers = snipers_on(k, bishops, rooks)
    while snipers != 0
      on_line = squares_between(k, (((snipers & -snipers).bit_length) - 1)) & occ
      snipers &= snipers - 1
      if on_line != 0 && !((on_line & (on_line - 1)) != 0)
        pinned |= on_line & pawns
      end
    end
    passant = en_passant < 64 ? (1 << en_passant) & ALL : 0
    while pawns != 0
      from = (((pawns & -pawns).bit_length) - 1)
      pawn = (1 << from) & ALL
      one = (white ? (pawn << 8) & ALL : pawn >> 8) & ~occ & ALL
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
      hits = white ? (((t2 = (pawn << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawn >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
      line = (pinned & pawn) != 0 ? line_through(k, from) : ALL
      capture = hits & passant & line
      pawns &= pawns - 1
      if ((one | two | (hits & b[other])) & line & evade) != 0
        return true
      end
      # an en passant capture answers the check of the pawn it takes too
      if capture != 0 && (checking == 0 || (((!white ? (capture << 8) & ALL : capture >> 8) & checking) | (evade & capture)) != 0)
        return true
      end
    end
    return false
  end

  # After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  # a legal move? With quiet, a move that gives check counts as one that leaves it a move.
  def self.leaves_a_move(b, side, from, to, kind, now, two, en_passant, quiet)
    mater = side ^ WHITE
    after = Array.new(16, 0)
    t = (1 << to) & ALL
    taken = en_passant ? (mater == WHITE ? (t << 8) & ALL : t >> 8) : t & b[mater]
    0.upto(15) do |i|
      after[i] = b[i]
    end
    after[side | kind] ^= (1 << from) & ALL
    after[side] ^= ((1 << from) | t) & ALL
    after[mater | PAWN] &= ~taken
    after[mater] &= ~taken
    after[side | now] |= t
    if can_move(after, mater, two ? (from + to) >> 1 : 64)
      return true
    end
    return quiet && (attacks_of(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0
  end

  # Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
  # quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
  # (false) with a castling right of side's, or where no single move can mend what is open.
  PIECE_KINDS = [KNIGHT, BISHOP, ROOK, QUEEN].freeze
  def self.every_move_sticks(b, side, castling, en_passant, quiet, none_is_right)
    mater = side ^ WHITE
    white = side == WHITE
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    own = b[side]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    if b[mater] != (enemy_pawns | enemy_king)
      return false
    end
    if (castling & (white ? 3 : 12)) != 0
      return false
    end
    enemy_hits = !white ? (((t2 = (enemy_pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = enemy_pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    if !quiet && (((t26 = (!white ? (enemy_pawns << 8) & ALL : enemy_pawns >> 8) & ~occ & ALL) & (t26 - 1)) != 0 || ((t27 = enemy_hits & own) & (t27 - 1)) != 0)
      return false
    end
    checking = (white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & enemy_pawns
    check = checking != 0
    twice = (checking & (checking - 1)) != 0
    any = false
    if twice && !quiet
      return false
    end
    allowed = !check ? ALL : twice ? 0 : checking   # in check: the king's steps, and taking the checking pawn
    k = (((king & -king).bit_length) - 1)
    targets = KING_FROM[k] & ~own & ~enemy_hits & ~KING_FROM[(((enemy_king & -enemy_king).bit_length) - 1)]
    while targets != 0
      any = true
      if leaves_a_move(b, side, k, (((targets & -targets).bit_length) - 1), KING, KING, false, false, quiet)
        return false
      end
      targets &= targets - 1
    end
    0.upto(3) do |i|
      kind = PIECE_KINDS[i]
      pieces = b[side | kind]
      while pieces != 0
        from = (((pieces & -pieces).bit_length) - 1)
        pieces &= pieces - 1
        targets = 0
        if kind == KNIGHT
          targets = KNIGHT_FROM[from]
        end
        if kind == BISHOP || kind == QUEEN
          targets |= bishop_from(from, occ)
        end
        if kind == ROOK || kind == QUEEN
          targets |= rook_from(from, occ)
        end
        targets &= ~own & allowed
        while targets != 0
          any = true
          if leaves_a_move(b, side, from, (((targets & -targets).bit_length) - 1), kind, kind, false, false, quiet)
            return false
          end
          targets &= targets - 1
        end
      end
    end
    passant = en_passant == NO_SQUARE ? 0 : (1 << en_passant) & ALL
    pawns = b[side | PAWN]
    if check && (twice || ((!white ? (passant << 8) & ALL : passant >> 8) & checking) == 0)
      passant = 0
    end
    while pawns != 0
      from = (((pawns & -pawns).bit_length) - 1)
      hits = white ? (((t2 = ((1 << from) << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = ((1 << from) & ALL) >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
      one = check ? 0 : (white ? ((1 << from) << 8) & ALL : ((1 << from) & ALL) >> 8) & ~occ & ALL
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
      pawns &= pawns - 1
      targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        any = true
        targets &= targets - 1
        if to < 8 || to > 55
          0.upto(3) do |i|
            if leaves_a_move(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)
              return false
            end
          end
        elsif leaves_a_move(b, side, from, to, PAWN, PAWN, (two & (1 << to)) != 0, (hits & passant & (1 << to)) != 0, quiet)
          return false
        end
      end
    end
    return any || (quiet ? none_is_right : !check)
  end

  # The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  # has none or more than one.
  def self.only_move(b, side)
    other = side ^ WHITE
    move = -1
    white = side == WHITE
    pawns = b[side | PAWN]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    k = (((king & -king).bit_length) - 1)
    steps = KING_FROM[k] & ~b[side]
    if steps != 0
      steps &= ~attacks_of(b, other, occ & ~king)
    end
    if (steps & (steps - 1)) != 0
      return -1
    end
    if steps != 0
      move = k | ((((steps & -steps).bit_length) - 1) << 6)
    end
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = ((white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | sliders_on(k, occ, bishops, rooks)
    if (checking & (checking - 1)) != 0
      return move
    end
    evade = checking == 0 ? ALL : squares_between(k, (((checking & -checking).bit_length) - 1)) | checking
    pinned = 0
    snipers = snipers_on(k, bishops, rooks)
    while snipers != 0
      on_line = squares_between(k, (((snipers & -snipers).bit_length) - 1)) & occ
      snipers &= snipers - 1
      if on_line != 0 && !((on_line & (on_line - 1)) != 0)
        pinned |= on_line & pawns
      end
    end
    while pawns != 0
      from = (((pawns & -pawns).bit_length) - 1)
      pawn = (1 << from) & ALL
      one = (white ? (pawn << 8) & ALL : pawn >> 8) & ~occ & ALL
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
      targets = (one | two | ((white ? (((t2 = (pawn << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawn >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other])) & evade
      pawns &= pawns - 1
      if (pinned & pawn) != 0
        targets &= line_through(k, from)
      end
      if targets == 0
        next
      end
      if move >= 0 || (targets & (targets - 1)) != 0 || (targets & (RANK_1 | RANK_8)) != 0
        return -1   # a promotion is four moves
      end
      move = from | ((((targets & -targets).bit_length) - 1) << 6)
    end
    return move
  end

  # The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
  # moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
  # en passant right.
  def self.stalemated_on(b, side, castling, flagged)
    mater = flagged ^ WHITE
    if b[flagged] != (b[flagged | PAWN] | b[flagged | KING])
      return false
    end
    if (b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0
      return false
    end
    if side == mater
      return every_move_sticks(b, mater, castling, NO_SQUARE, true, false)
    end
    move = only_move(b, flagged)
    if move < 0
      return false
    end
    from = move & 63
    to = move >> 6
    f = (1 << from) & ALL
    t = (1 << to) & ALL
    after = Array.new(16, 0)
    0.upto(15) do |i|
      after[i] = b[i]
    end
    after[mater | PAWN] &= ~t
    after[mater | BISHOP] &= ~t
    after[mater] &= ~t
    after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t
    after[flagged] ^= f | t
    two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16)
    return every_move_sticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true)
  end

  # ==== 7. The answers ====

  # No game reaches a board without both kings, or with the two side by side.
  def self.kings_stand(p)
    if p.white_king == 0 || p.black_king == 0 || (p.white_king & (p.white_king - 1)) != 0 || (p.black_king & (p.black_king - 1)) != 0
      return false
    end
    return (zone(p.white_king) & p.black_king) == 0
  end

  # The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
  def self.write_boards(p, b)
    b[WHITE | PAWN] = p.white_pawns
    b[BLACK | PAWN] = p.black_pawns
    b[WHITE | KING] = p.white_king
    b[BLACK | KING] = p.black_king
    b[WHITE | BISHOP] = p.white_bishops
    b[BLACK | BISHOP] = p.black_bishops
    b[WHITE | KNIGHT] = p.white_knights
    b[BLACK | KNIGHT] = p.black_knights
    b[WHITE | ROOK] = p.white_rooks
    b[BLACK | ROOK] = p.black_rooks
    b[WHITE | QUEEN] = p.white_queens
    b[BLACK | QUEEN] = p.black_queens
    b[WHITE] = p.white_pawns | p.white_king | p.white_bishops | p.white_knights | p.white_rooks | p.white_queens
    b[BLACK] = p.black_pawns | p.black_king | p.black_bishops | p.black_knights | p.black_rooks | p.black_queens
  end

  # Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
  # stalemated flagged side.
  def self.proven_sides(p, ask, locks, stalemates)
    if p.en_passant || !kings_stand(p)
      return 0
    end
    b = Array.new(16, 0)
    write_boards(p, b)
    side = p.white_to_move ? WHITE : BLACK
    castling = (p.white_castles ? 3 : 0) | (p.black_castles ? 12 : 0)
    proven = locks ? lock_board(b, side, castling, ask) : 0
    if stalemates
      if (ask & ~proven & ASK_WHITE) != 0 && stalemated_on(b, side, castling, WHITE)
        proven |= ASK_WHITE
      end
      if (ask & ~proven & ASK_BLACK) != 0 && stalemated_on(b, side, castling, BLACK)
        proven |= ASK_BLACK
      end
    end
    return proven
  end

  # Can White (white = true) or Black never be mated, by the lock detector?
  def self.cannot_be_mated(p, white)
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, true, true) != 0
  end

  # Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def self.never_mated(p)
    return proven_sides(p, ASK_BOTH, true, true)
  end

  # Its two halves, for a program that asks them at different times: the lock, and the last rule, the
  # stalemated flagged side.
  def self.locked(p, white)
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, true, false) != 0
  end

  def self.stalemated_flagged(p, white)
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, false, true) != 0
  end

  # ==== 8. A FEN's pieces ====

  # The first byte of the text's next field from i on: past what is left of this one, and the spaces.
  def self.next_field(text, n, i)
    while i < n && text[i] != 32
      i += 1
    end
    while i < n && text[i] == 32
      i += 1
    end
    return i
  end

  # A letter of the castling field: does it name a right whose king and rook stand in place?
  def self.right_stands(p, c, white)
    king = white ? p.white_king & RANK_1 : p.black_king & RANK_8
    rooks = white ? p.white_rooks & RANK_1 : p.black_rooks & RANK_8
    if king == 0
      return false
    end
    up = white ? c : c - 32
    king_file = (((king & -king).bit_length) - 1) & 7
    while rooks != 0
      file = (((rooks & -rooks).bit_length) - 1) & 7
      rooks &= rooks - 1
      if up == 75 && file > king_file
        return true
      end
      if up == 81 && file < king_file
        return true
      end
      if up != 75 && up != 81 && file == up - 65 && file != king_file
        return true
      end
    end
    return false
  end

  # One man of a FEN, on the squares sq.
  def self.put_man(p, c, sq)
    if c == 80
      p.white_pawns |= sq
    elsif c == 112
      p.black_pawns |= sq
    elsif c == 75
      p.white_king |= sq
    elsif c == 107
      p.black_king |= sq
    elsif c == 66
      p.white_bishops |= sq
    elsif c == 98
      p.black_bishops |= sq
    elsif c == 78
      p.white_knights |= sq
    elsif c == 110
      p.black_knights |= sq
    elsif c == 82
      p.white_rooks |= sq
    elsif c == 114
      p.black_rooks |= sq
    elsif c == 81
      p.white_queens |= sq
    else
      p.black_queens |= sq
    end
  end

  # The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
  def self.read_board(p, text, n)
    i = 0
    rank = 7
    file = 0
    while i < n && text[i] != 32
      c = text[i]
      i += 1
      if c == 47
        rank -= 1
        file = 0
      elsif c >= 49 && c <= 56
        file += c - 48
      else
        if rank >= 0 && file < 8
          put_man(p, c, (1 << (8 * rank + file)) & ALL)
        end
        file += 1
      end
    end
    return next_field(text, n, i)
  end

  # The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  # a pawn can capture onto it.
  def self.read_fields(p, text, n, from)
    white = from >= n || text[from] != 98
    i = next_field(text, n, from)
    p.white_to_move = white
    while i < n && text[i] != 32
      c = text[i]
      i += 1
      if c >= 65 && c <= 90 && right_stands(p, c, true)
        p.white_castles = true
      end
      if c >= 97 && c <= 122 && right_stands(p, c, false)
        p.black_castles = true
      end
    end
    i = next_field(text, n, i)
    if i + 1 >= n
      return
    end
    target_file = text[i] - 97
    target_rank = text[i + 1] - 49
    if target_file < 0 || target_file > 7 || target_rank < 0 || target_rank > 7
      return
    end
    target = (1 << (8 * target_rank + target_file)) & ALL
    p.en_passant = (white ? ((((t28 = target >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t28 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.white_pawns : ((((t29 = (target << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t29 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.black_pawns) != 0
  end

  def self.read_pieces(p, text, n)
    from = read_board(p, text, n)
    read_fields(p, text, n, from)
  end

  # The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
  def self.from_fen(fen)
    p = Pieces.new
    read_pieces(p, fen.bytes, fen.bytesize)
    p
  end
end
