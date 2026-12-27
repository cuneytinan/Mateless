# Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
# and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
# a1, bit 1 = b1, ..., bit 63 = h8.
module Lock
  # ==== 1. What the lock detector reads ====

  # What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
  class Pieces
    property white_pawns = 0_u64
    property black_pawns = 0_u64
    property white_king = 0_u64
    property black_king = 0_u64
    property white_bishops = 0_u64
    property black_bishops = 0_u64
    property others = 0_u64     # knights, rooks and queens of both sides
    property en_passant = false # the side to move can capture en passant
  end

  # ==== 2. Bitboards ====

  private ALL          = 0xFFFFFFFFFFFFFFFF_u64
  private FILE_A       = 0x0101010101010101_u64
  private FILE_H       = 0x8080808080808080_u64
  private RANK_1       =               0xFF_u64
  private RANK_8       = 0xFF00000000000000_u64
  private DARK_SQUARES = 0xAA55AA55AA55AA55_u64 # a1 is dark
  @[AlwaysInline]
  private def self.bit(sq : Int32) : UInt64
    return 1.to_u64!.unsafe_shl(sq)
  end

  @[AlwaysInline]
  private def self.several(w : UInt64) : Bool
    return (w & (w &- 1_u64)) != 0_u64
  end

  # The two squares beside every square of the set.
  @[AlwaysInline]
  private def self.sideways(w : UInt64) : UInt64
    return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H)
  end

  @[AlwaysInline]
  private def self.north(w : UInt64) : UInt64
    return w << 8
  end

  @[AlwaysInline]
  private def self.south(w : UInt64) : UInt64
    return w >> 8
  end

  # Every square of the set and its eight neighbours.
  @[AlwaysInline]
  private def self.zone(w : UInt64) : UInt64
    v = w | (w << 8) | (w >> 8)
    return v | sideways(v)
  end

  # The four diagonal neighbours of every square of the set.
  @[AlwaysInline]
  private def self.diagonal(w : UInt64) : UInt64
    return sideways((w << 8) | (w >> 8))
  end

  # ==== 3. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  private ASK_WHITE = 1
  private ASK_BLACK = 2
  private ASK_BOTH  = 3

  # The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  # bitboards, the side to move and the en passant square; it plays no move.

  # What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  # squares where its king's second flight rule does not count (its twin bishops may stand there).
  private struct Census
    property wp = 0_u64
    property bp = 0_u64
    property wk = 0_u64
    property bk = 0_u64
    property wb = 0_u64
    property bb = 0_u64
    property w_twin = 0_u64
    property b_twin = 0_u64
  end

  # What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  # and the squares that boxed men hold.
  private struct Reach
    property w_cone = 0_u64
    property b_cone = 0_u64
    property w_king = 0_u64
    property b_king = 0_u64
    property w_bish = 0_u64
    property b_bish = 0_u64
    property boxed = 0_u64
  end

  # Every square reachable from g by steps north (south) through squares of p, in three shifts.
  @[AlwaysInline]
  private def self.fill_north(g : UInt64, p : UInt64) : UInt64
    a = g | (p & (g << 8))
    q = p & (p << 8)
    b = a | (q & (a << 16))
    r = q & (q << 16)
    return b | (r & (b << 32))
  end

  @[AlwaysInline]
  private def self.fill_south(g : UInt64, p : UInt64) : UInt64
    a = g | (p & (g >> 8))
    q = p & (p >> 8)
    b = a | (q & (a >> 16))
    r = q & (q >> 16)
    return b | (r & (b >> 32))
  end

  # The squares a man of either side can take on: its king's reach, and on along the pawns' files.
  @[AlwaysInline]
  private def self.takes_south(t : UInt64, wall : UInt64) : UInt64
    return t | south(fill_south(t & ~wall, ~wall))
  end

  @[AlwaysInline]
  private def self.takes_north(t : UInt64, wall : UInt64) : UInt64
    return t | north(fill_north(t & ~wall, ~wall))
  end

  # Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  # at most one; the king squares where it may not be used.
  @[AlwaysInline]
  private def self.twin_squares(b : UInt64) : UInt64
    dark = b & DARK_SQUARES
    light = b & ~DARK_SQUARES
    return (several(dark) ? ~DARK_SQUARES : 0_u64) | (several(light) ? DARK_SQUARES : 0_u64)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  @[AlwaysInline]
  private def self.net_catches(hits : UInt64, king : UInt64, bishops : UInt64, cone : UInt64, mater : UInt64, boxed : UInt64, twins : UInt64) : Bool
    free = ~(cone | boxed | zone(mater) | hits)
    spare = free & ~bishops
    two = (north(free) | south(free)) & sideways(free) & ~twins
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0_u64
  end

  # Of the sides in ask, those whose king the net can catch.
  @[AlwaysInline]
  private def self.net_leaks_to(c : Pointer(Census), s : Pointer(Reach), ask : Int32) : Int32
    leaks = 0
    if (ask & ASK_WHITE) != 0
      hits = diagonal(s.value.b_bish) | sideways(south(s.value.b_cone))
      if net_catches(hits, s.value.w_king, s.value.w_bish, s.value.w_cone, s.value.b_king, s.value.boxed, c.value.w_twin)
        leaks |= ASK_WHITE
      end
    end
    if (ask & ASK_BLACK) != 0
      hits = diagonal(s.value.w_bish) | sideways(north(s.value.w_cone))
      if net_catches(hits, s.value.b_king, s.value.b_bish, s.value.b_cone, s.value.w_king, s.value.boxed, c.value.b_twin)
        leaks |= ASK_BLACK
      end
    end
    return leaks
  end

  # Can a pawn promote, or a pawn capture a pawn?
  @[AlwaysInline]
  private def self.pawns_break(w_cone : UInt64, b_cone : UInt64) : Bool
    return ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0_u64
  end

  # One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  private def self.lock_level(c : Pointer(Census), out_ : Pointer(Reach)) : Bool
    wp = c.value.wp
    bp = c.value.bp
    if pawns_break(fill_north(wp, ~(bp & ~c.value.wk)), fill_south(bp, ~(wp & ~c.value.bk)))
      return false
    end
    w_fixed = wp
    b_fixed = bp
    w_king = c.value.wk
    b_king = c.value.bk
    w_take = c.value.wk
    b_take = c.value.bk
    w_wall = ALL
    b_wall = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = wp & ~b_take
      b_wall = bp & ~w_take
      wf = w_fixed & w_wall & south(b_wall | w_fixed)
      bf = b_fixed & b_wall & north(w_wall | b_fixed)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      w = w_king
      b = b_king
      w_open = ~(wf | sideways(south(bf)))
      b_open = ~(bf | sideways(north(wf)))
      # both kings' reaches in one loop, two steps a round: a processor works on the two at once
      w_east = w_open & ~FILE_A
      w_west = w_open & ~FILE_H
      b_east = b_open & ~FILE_A
      b_west = b_open & ~FILE_H
      w_seen = 0_u64
      b_seen = 0_u64
      while ((w ^ w_seen) | (b ^ b_seen)) != 0_u64
        v = w | (w << 8) | (w >> 8)
        u = b | (b << 8) | (b >> 8)
        w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west)
        b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west)
        v = w_seen | (w_seen << 8) | (w_seen >> 8)
        u = b_seen | (b_seen << 8) | (b_seen >> 8)
        w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west)
        b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west)
      end
      bt = takes_south(b_take | b, b_wall)
      wt = takes_north(w_take | w, w_wall)
      changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take
      w_fixed = wf
      b_fixed = bf
      w_king = w
      b_king = b
      w_take = wt
      b_take = bt
    end
    w_cone = fill_north(wp, ~b_wall)
    b_cone = fill_south(bp, ~w_wall)
    w_bish = c.value.wb
    b_bish = c.value.bb
    if pawns_break(w_cone, b_cone)
      return false
    end
    if (w_bish | b_bish) != 0_u64
      open = ~(w_fixed | b_fixed)
      # and both sides' bishops
      open_east = open & ~FILE_A
      open_west = open & ~FILE_H
      wb_seen = 0_u64
      bb_seen = 0_u64
      while ((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0_u64
        v = (w_bish << 8) | (w_bish >> 8)
        u = (b_bish << 8) | (b_bish >> 8)
        wb_seen = w_bish | ((v << 1) & open_east) | ((v >> 1) & open_west)
        bb_seen = b_bish | ((u << 1) & open_east) | ((u >> 1) & open_west)
        v = (wb_seen << 8) | (wb_seen >> 8)
        u = (bb_seen << 8) | (bb_seen >> 8)
        w_bish = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west)
        b_bish = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west)
      end
      if ((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0_u64
        return false # a bishop meets a pawn's path
      end
    end
    out_.value.w_cone = w_cone
    out_.value.b_cone = b_cone
    out_.value.w_king = w_king
    out_.value.b_king = b_king
    out_.value.w_bish = w_bish
    out_.value.b_bish = b_bish
    out_.value.boxed = 0_u64
    return true
  end

  # Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  # bishops of one side on one colour.
  private def self.lock_census(c : Pointer(Census), ask : Int32) : Int32
    if (c.value.w_twin | c.value.b_twin) != 0_u64
      return 0
    end
    s = Reach.new
    if !lock_level(c, pointerof(s))
      return 0
    end
    return ask & ~net_leaks_to(c, pointerof(s), ask)
  end

  # ==== 4. The answers ====

  # No game reaches a board without both kings, or with the two side by side.
  private def self.kings_stand(p : Pieces) : Bool
    if p.white_king == 0_u64 || p.black_king == 0_u64 || several(p.white_king) || several(p.black_king)
      return false
    end
    return (zone(p.white_king) & p.black_king) == 0_u64
  end

  # Of the sides in ask, those the lock proves.
  private def self.proven_sides(p : Pieces, ask : Int32) : Int32
    if p.others != 0_u64 || p.en_passant || !kings_stand(p)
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
    return lock_census(pointerof(c), ask)
  end

  # Can White (white = true) or Black never be mated, by the lock detector?
  def self.cannot_be_mated(p : Pieces, white : Bool) : Bool
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK) != 0
  end

  # Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def self.never_mated(p : Pieces) : Int32
    return proven_sides(p, ASK_BOTH)
  end

  # ==== 5. A FEN's pieces ====

  # The first byte of the text's next field from i on: past what is left of this one, and the spaces.
  private def self.next_field(text : Pointer(UInt8), n : Int32, i : Int32) : Int32
    while i < n && text[i].to_i32! != 32
      i &+= 1
    end
    while i < n && text[i].to_i32! == 32
      i &+= 1
    end
    return i
  end

  # For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
  # 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
  private FEN_MAN = [
    11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8,
    11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8,
    11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8,
    11_u8, 12_u8, 28_u8, 44_u8, 60_u8, 76_u8, 92_u8, 108_u8, 124_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8,
    11_u8, 11_u8, 11_u8, 4_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 2_u8, 11_u8, 11_u8, 6_u8,
    11_u8, 0_u8, 10_u8, 8_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8,
    11_u8, 11_u8, 11_u8, 5_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 3_u8, 11_u8, 11_u8, 7_u8,
    11_u8, 1_u8, 11_u8, 9_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8, 11_u8,
    11_u8,
  ].to_unsafe

  # The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
  private def self.read_board(p : Pieces, text : Pointer(UInt8), n : Int32) : Int32
    sets_room = uninitialized UInt64[13]
    sets = sets_room.to_unsafe
    i = 0
    sq = 56
    end_ = 64
    0.upto(13 &- 1) do |k|
      sets[k] = 0_u64
    end
    while i < n && text[i].to_i32! != 32
      c = text[i].to_i32!
      i &+= 1
      if c == 47
        end_ &-= 8
        sq = end_ &- 8
        if end_ == 0
          break
        end
        next
      end
      man = c < 128 ? FEN_MAN[c].to_i32! : 11
      if sq < end_
        sets[man & 15] |= bit(sq)
      end
      sq &+= (man >> 4) &+ 1
    end
    p.white_pawns = sets[0]
    p.black_pawns = sets[1]
    p.white_king = sets[2]
    p.black_king = sets[3]
    p.white_bishops = sets[4]
    p.black_bishops = sets[5]
    p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11]
    return next_field(text, n, i)
  end

  # The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  # a pawn can capture onto it.
  private def self.read_fields(p : Pieces, text : Pointer(UInt8), n : Int32, from : Int32) : Nil
    white = from >= n || text[from].to_i32! != 98
    i = next_field(text, n, from)
    i = next_field(text, n, i)
    if i &+ 1 >= n
      return
    end
    target_file = text[i].to_i32! &- 97
    target_rank = text[i &+ 1].to_i32! &- 49
    if target_file < 0 || target_file > 7 || target_rank < 0 || target_rank > 7
      return
    end
    target = bit(8 &* target_rank &+ target_file)
    p.en_passant = (white ? sideways(south(target)) & p.white_pawns : sideways(north(target)) & p.black_pawns) != 0_u64
  end

  private def self.read_pieces(p : Pieces, text : Pointer(UInt8), n : Int32) : Nil
    from = read_board(p, text, n)
    read_fields(p, text, n, from)
  end

  # The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
  def self.from_fen(fen : String) : Pieces
    p = Pieces.new
    read_pieces(p, fen.to_unsafe, fen.bytesize)
    p
  end
end
