# frozen_string_literal: true

# Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
# and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
# a1, bit 1 = b1, ..., bit 63 = h8.
module Lock
  # ==== 1. What the lock detector reads ====

  # What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
  class Pieces
    attr_accessor :white_pawns, :black_pawns, :white_king, :black_king, :white_bishops, :black_bishops, :others,
                  :en_passant

    def initialize
      @white_pawns = 0
      @black_pawns = 0
      @white_king = 0
      @black_king = 0
      @white_bishops = 0
      @black_bishops = 0
      @others = 0   # knights, rooks and queens of both sides
      @en_passant = false   # the side to move can capture en passant
    end
  end

  # ==== 2. Bitboards ====

  ALL = 0xFFFFFFFFFFFFFFFF
  FILE_A = 0x0101010101010101
  FILE_H = 0x8080808080808080
  RANK_1 = 255
  RANK_8 = 0xFF00000000000000
  DARK_SQUARES = 0xAA55AA55AA55AA55   # a1 is dark

  # Every square of the set and its eight neighbours.
  def self.zone(w)
    v = (w | (w << 8) | (w >> 8)) & ALL
    return v | ((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)
  end

  # ==== 3. The static tests: the sides that can never be mated ====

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
    attr_accessor :wp, :bp, :wk, :bk, :wb, :bb, :w_twin, :b_twin

    def initialize
      @wp = 0
      @bp = 0
      @wk = 0
      @bk = 0
      @wb = 0
      @bb = 0
      @w_twin = 0
      @b_twin = 0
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
      hits = (((t1 = ((s.b_bish << 8) | (s.b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t2 = s.b_cone >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin)
        leaks |= ASK_WHITE
      end
    end
    if (ask & ASK_BLACK) != 0
      hits = (((t1 = ((s.w_bish << 8) | (s.w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t3 = (s.w_cone << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin)
        leaks |= ASK_BLACK
      end
    end
    return leaks
  end

  # One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  def self.lock_level(c, out)
    wp = c.wp
    bp = c.bp
    if (((t4 = fill_north(wp, (bp & ~c.wk) ^ ALL)) & RANK_8) | ((t5 = fill_south(bp, (wp & ~c.bk) ^ ALL)) & RANK_1) | (((((t4 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t4 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t5)) != 0
      return false
    end
    w_fixed = wp
    b_fixed = bp
    w_king = c.wk
    b_king = c.bk
    w_take = c.wk
    b_take = c.bk
    w_wall = ALL
    b_wall = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = wp & ~b_take
      b_wall = bp & ~w_take
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      w = w_king
      b = b_king
      w_open = (wf | (((t6 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t6 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
      b_open = (bf | (((t7 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t7 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      bt = (t8 = b_take | b) | (fill_south(t8 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t9 = w_take | w) | (fill_north(t9 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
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

  # Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  # bishops of one side on one colour.
  def self.lock_census(c, ask)
    if (c.w_twin | c.b_twin) != 0
      return 0
    end
    s = Reach.new
    if !lock_level(c, s)
      return 0
    end
    return ask & ~net_leaks_to(c, s, ask)
  end

  # ==== 4. The answers ====

  # No game reaches a board without both kings, or with the two side by side.
  def self.kings_stand(p)
    if p.white_king == 0 || p.black_king == 0 || (p.white_king & (p.white_king - 1)) != 0 || (p.black_king & (p.black_king - 1)) != 0
      return false
    end
    return (zone(p.white_king) & p.black_king) == 0
  end

  # Of the sides in ask, those the lock proves.
  def self.proven_sides(p, ask)
    if p.others != 0 || p.en_passant || !kings_stand(p)
      return 0
    end
    c = Census.new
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

  # Can White (white = true) or Black never be mated, by the lock detector?
  def self.cannot_be_mated(p, white)
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK) != 0
  end

  # Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def self.never_mated(p)
    return proven_sides(p, ASK_BOTH)
  end

  # ==== 5. A FEN's pieces ====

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
    else
      p.others |= sq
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
    p.en_passant = (white ? ((((t10 = target >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t10 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.white_pawns : ((((t11 = (target << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t11 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.black_pawns) != 0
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
