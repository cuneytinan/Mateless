# Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
# pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
# integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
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
    property white_knights = 0_u64
    property black_knights = 0_u64
    property white_rooks = 0_u64
    property black_rooks = 0_u64
    property white_queens = 0_u64
    property black_queens = 0_u64
    property white_to_move = false
    property en_passant = false    # the side to move can capture en passant
    property white_castles = false # White has a castling right (its king and that rook in place)
    property black_castles = false
  end

  # ==== 2. Pieces, colours, squares ====

  # A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  private BLACK     =  0
  private WHITE     =  8
  private PAWN      =  1
  private KING      =  2
  private QUEEN     =  3
  private KNIGHT    =  4
  private ROOK      =  5
  private BISHOP    =  6
  private NO_SQUARE = -1

  # ==== 3. Bitboards ====

  private ALL          = 0xFFFFFFFFFFFFFFFF_u64
  private FILE_A       = 0x0101010101010101_u64
  private FILE_H       = 0x8080808080808080_u64
  private FILE_AB      = 0x0303030303030303_u64
  private FILE_GH      = 0xC0C0C0C0C0C0C0C0_u64
  private RANK_1       =               0xFF_u64
  private RANK_3       = 0x0000000000FF0000_u64
  private RANK_6       = 0x0000FF0000000000_u64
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
  private def self.sideways2(w : UInt64) : UInt64
    return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH)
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

  # What pawns attack: White's north, Black's south.
  @[AlwaysInline]
  private def self.pawn_hits(p : UInt64, white : Bool) : UInt64
    return white ? sideways(p << 8) : sideways(p >> 8)
  end

  # One step the way a side's pawns go.
  @[AlwaysInline]
  private def self.ahead(p : UInt64, white : Bool) : UInt64
    return white ? p << 8 : p >> 8
  end

  # The squares a knight and a king step to.
  private KNIGHT_FROM = [
    0x0000000000020400_u64, 0x0000000000050800_u64, 0x00000000000A1100_u64, 0x0000000000142200_u64,
    0x0000000000284400_u64, 0x0000000000508800_u64, 0x0000000000A01000_u64, 0x0000000000402000_u64,
    0x0000000002040004_u64, 0x0000000005080008_u64, 0x000000000A110011_u64, 0x0000000014220022_u64,
    0x0000000028440044_u64, 0x0000000050880088_u64, 0x00000000A0100010_u64, 0x0000000040200020_u64,
    0x0000000204000402_u64, 0x0000000508000805_u64, 0x0000000A1100110A_u64, 0x0000001422002214_u64,
    0x0000002844004428_u64, 0x0000005088008850_u64, 0x000000A0100010A0_u64, 0x0000004020002040_u64,
    0x0000020400040200_u64, 0x0000050800080500_u64, 0x00000A1100110A00_u64, 0x0000142200221400_u64,
    0x0000284400442800_u64, 0x0000508800885000_u64, 0x0000A0100010A000_u64, 0x0000402000204000_u64,
    0x0002040004020000_u64, 0x0005080008050000_u64, 0x000A1100110A0000_u64, 0x0014220022140000_u64,
    0x0028440044280000_u64, 0x0050880088500000_u64, 0x00A0100010A00000_u64, 0x0040200020400000_u64,
    0x0204000402000000_u64, 0x0508000805000000_u64, 0x0A1100110A000000_u64, 0x1422002214000000_u64,
    0x2844004428000000_u64, 0x5088008850000000_u64, 0xA0100010A0000000_u64, 0x4020002040000000_u64,
    0x0400040200000000_u64, 0x0800080500000000_u64, 0x1100110A00000000_u64, 0x2200221400000000_u64,
    0x4400442800000000_u64, 0x8800885000000000_u64, 0x100010A000000000_u64, 0x2000204000000000_u64,
    0x0004020000000000_u64, 0x0008050000000000_u64, 0x00110A0000000000_u64, 0x0022140000000000_u64,
    0x0044280000000000_u64, 0x0088500000000000_u64, 0x0010A00000000000_u64, 0x0020400000000000_u64,
  ].to_unsafe
  private KING_FROM = [
    0x0000000000000302_u64, 0x0000000000000705_u64, 0x0000000000000E0A_u64, 0x0000000000001C14_u64,
    0x0000000000003828_u64, 0x0000000000007050_u64, 0x000000000000E0A0_u64, 0x000000000000C040_u64,
    0x0000000000030203_u64, 0x0000000000070507_u64, 0x00000000000E0A0E_u64, 0x00000000001C141C_u64,
    0x0000000000382838_u64, 0x0000000000705070_u64, 0x0000000000E0A0E0_u64, 0x0000000000C040C0_u64,
    0x0000000003020300_u64, 0x0000000007050700_u64, 0x000000000E0A0E00_u64, 0x000000001C141C00_u64,
    0x0000000038283800_u64, 0x0000000070507000_u64, 0x00000000E0A0E000_u64, 0x00000000C040C000_u64,
    0x0000000302030000_u64, 0x0000000705070000_u64, 0x0000000E0A0E0000_u64, 0x0000001C141C0000_u64,
    0x0000003828380000_u64, 0x0000007050700000_u64, 0x000000E0A0E00000_u64, 0x000000C040C00000_u64,
    0x0000030203000000_u64, 0x0000070507000000_u64, 0x00000E0A0E000000_u64, 0x00001C141C000000_u64,
    0x0000382838000000_u64, 0x0000705070000000_u64, 0x0000E0A0E0000000_u64, 0x0000C040C0000000_u64,
    0x0003020300000000_u64, 0x0007050700000000_u64, 0x000E0A0E00000000_u64, 0x001C141C00000000_u64,
    0x0038283800000000_u64, 0x0070507000000000_u64, 0x00E0A0E000000000_u64, 0x00C040C000000000_u64,
    0x0302030000000000_u64, 0x0705070000000000_u64, 0x0E0A0E0000000000_u64, 0x1C141C0000000000_u64,
    0x3828380000000000_u64, 0x7050700000000000_u64, 0xE0A0E00000000000_u64, 0xC040C00000000000_u64,
    0x0203000000000000_u64, 0x0507000000000000_u64, 0x0A0E000000000000_u64, 0x141C000000000000_u64,
    0x2838000000000000_u64, 0x5070000000000000_u64, 0xA0E0000000000000_u64, 0x40C0000000000000_u64,
  ].to_unsafe

  # Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
  private def self.bishops_see(from : UInt64, occ : UInt64) : UInt64
    open = ~occ
    seen = 0_u64
    ne = from
    nw = from
    se = from
    sw = from
    while (ne | nw | se | sw) != 0_u64
      ne = (ne << 9) & ~FILE_A
      nw = (nw << 7) & ~FILE_H
      se = (se >> 7) & ~FILE_A
      sw = (sw >> 9) & ~FILE_H
      seen |= ne | nw | se | sw
      ne &= open
      nw &= open
      se &= open
      sw &= open
    end
    return seen
  end

  private def self.rooks_see(from : UInt64, occ : UInt64) : UInt64
    open = ~occ
    seen = 0_u64
    n = from
    s = from
    e = from
    w = from
    while (n | s | e | w) != 0_u64
      n = n << 8
      s = s >> 8
      e = (e << 1) & ~FILE_A
      w = (w >> 1) & ~FILE_H
      seen |= n | s | e | w
      n &= open
      s &= open
      e &= open
      w &= open
    end
    return seen
  end

  private def self.bishop_from(sq : Int32, occ : UInt64) : UInt64
    return bishops_see(bit(sq), occ)
  end

  private def self.rook_from(sq : Int32, occ : UInt64) : UInt64
    return rooks_see(bit(sq), occ)
  end

  # Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
  private def self.sliders_on(sq : Int32, occ : UInt64, bishops : UInt64, rooks : UInt64) : UInt64
    seen = 0_u64
    if bishops != 0_u64
      seen = bishop_from(sq, occ) & bishops
    end
    if rooks != 0_u64
      seen |= rook_from(sq, occ) & rooks
    end
    return seen
  end

  private def self.snipers_on(sq : Int32, bishops : UInt64, rooks : UInt64) : UInt64
    return sliders_on(sq, 0_u64, bishops, rooks)
  end

  # The squares strictly between a and b on one line, and the whole line through them.
  private def self.squares_between(a : Int32, b : Int32) : UInt64
    slant = bishop_from(a, bit(b))
    if (slant & bit(b)) != 0_u64
      return slant & bishop_from(b, bit(a))
    end
    return rook_from(a, bit(b)) & rook_from(b, bit(a))
  end

  private def self.line_through(a : Int32, b : Int32) : UInt64
    slant = bishop_from(a, 0_u64)
    return ((slant & bit(b)) != 0_u64 ? slant & bishop_from(b, 0_u64) : rook_from(a, 0_u64) & rook_from(b, 0_u64)) | bit(a) | bit(b)
  end

  # ==== 4. Attacks ====

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  private def self.attacks_of(bb : Pointer(UInt64), by : Int32, occ : UInt64) : UInt64
    a = pawn_hits(bb[by | PAWN], by == WHITE) | KING_FROM[bb[by | KING].trailing_zeros_count.to_i32!]
    n = bb[by | KNIGHT]
    if n != 0_u64
      one = sideways(n)
      two = sideways2(n)
      a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
    end
    r = bb[by | ROOK] | bb[by | QUEEN]
    b = bb[by | BISHOP] | bb[by | QUEEN]
    if r != 0_u64
      a |= rooks_see(r, occ)
    end
    if b != 0_u64
      a |= bishops_see(b, occ)
    end
    return a
  end

  # ==== 5. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  private ASK_WHITE = 1
  private ASK_BLACK = 2
  private ASK_BOTH  = 3
  @[AlwaysInline]
  private def self.ask_bit(colour : Int32) : Int32
    return colour == WHITE ? ASK_WHITE : ASK_BLACK
  end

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
    property side = 0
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

  @[AlwaysInline]
  private def self.take_census(b : Pointer(UInt64), side : Int32, c : Pointer(Census)) : Nil
    c.value.side = side
    c.value.wp = b[WHITE | PAWN]
    c.value.bp = b[BLACK | PAWN]
    c.value.wk = b[WHITE | KING]
    c.value.bk = b[BLACK | KING]
    c.value.wb = b[WHITE | BISHOP]
    c.value.bb = b[BLACK | BISHOP]
    c.value.w_twin = twin_squares(c.value.wb)
    c.value.b_twin = twin_squares(c.value.bb)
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

  # The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
  # square (0: none), and the level fails if it can move after all.

  # The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
  # ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
  # enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
  # `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
  # squares it can never step to; block: squares a bishop's line never crosses.
  private def self.diagonal_meets(from : Int32, block : UInt64, squares : UInt64) : Bool
    return (bishop_from(from, block) & squares) != 0_u64
  end

  private def self.stalemate_guard(taken : UInt64, reach : UInt64, shut : UInt64, enemy_king : UInt64, enemy_bishops : Bool, block : UInt64) : UInt64
    guard = 0_u64
    while taken != 0_u64
      sq = taken.trailing_zeros_count.to_i32!
      pawn = bit(sq)
      near = KING_FROM[sq]
      from = near & enemy_king
      kings = reach & ~(near | pawn)
      closed = shut | near | pawn
      held = true
      taken &= taken &- 1_u64
      while kings != 0_u64 && held
        k = kings.trailing_zeros_count.to_i32!
        kings &= kings &- 1_u64
        if (KING_FROM[k] & ~closed) != 0_u64
          held = false
        elsif enemy_bishops && diagonal_meets(k, block | pawn, from)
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
  @[AlwaysInline]
  private def self.check_seed(c : Pointer(Census)) : UInt64
    white = c.value.side == WHITE
    king = white ? c.value.wk : c.value.bk
    enemy = white ? c.value.bk : c.value.wk
    own = white ? c.value.wp : c.value.bp
    pawns = white ? c.value.bp : c.value.wp
    if (c.value.wb | c.value.bb) != 0_u64
      return king
    end
    checking = pawn_hits(king, white) & pawns
    if checking == 0_u64
      return king
    end
    steps = KING_FROM[king.trailing_zeros_count.to_i32!] & ~own & ~pawn_hits(pawns, !white) & ~KING_FROM[enemy.trailing_zeros_count.to_i32!]
    if steps == 0_u64 || (pawn_hits(checking, !white) & own) != 0_u64
      return king
    end
    return steps
  end

  # One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  private def self.lock_level(c : Pointer(Census), frozen : UInt64, out_ : Pointer(Reach)) : Bool
    wp = c.value.wp
    bp = c.value.bp
    wk = c.value.wk
    bk = c.value.bk
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    if pawns_break(fill_north(wp, ~((bp & ~wk) | frozen)), fill_south(bp, ~((wp & ~bk) | frozen)))
      return false
    end
    near_white = white_frozen ? zone(wk) : 0_u64
    near_black = black_frozen ? zone(bk) : 0_u64
    w_seed = frozen == 0_u64 && c.value.side == WHITE ? check_seed(c) : wk
    b_seed = frozen == 0_u64 && c.value.side == BLACK ? check_seed(c) : bk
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
      wf = w_fixed & w_wall & south(b_wall | w_fixed)
      bf = b_fixed & b_wall & north(w_wall | b_fixed)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      b_hits = sideways(south(bf))
      w_hits = sideways(north(wf))
      w = w_king
      b = b_king
      w_open = ~(wf | b_hits | near_black)
      b_open = ~(bf | w_hits | near_white)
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
      if (white_frozen && w != wk) || (black_frozen && b != bk)
        return false # the frozen king can move
      end
      bt = takes_south(b_take | b, b_wall)
      wt = takes_north(w_take | w, w_wall)
      block = wf | bf
      w_taken = wp & bt & wf
      b_taken = bp & wt & bf
      wg = 0_u64
      bg = 0_u64
      if c.value.wb == 0_u64 && w_taken != 0_u64 && wp == wf
        wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.value.bb != 0_u64, block)
      end
      if c.value.bb == 0_u64 && b_taken != 0_u64 && bp == bf
        bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.value.wb != 0_u64, block)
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
    if (w_guard | b_guard) != 0_u64 # a king that takes a guarded pawn ends the game: its reach stops there
      w_open = ~(w_fixed | sideways(south(b_fixed)) | near_black | (bp & b_guard))
      b_open = ~(b_fixed | sideways(north(w_fixed)) | near_white | (wp & w_guard))
      w_king = w_seed
      b_king = b_seed
      # both kings' reaches in one loop, two steps a round: a processor works on the two at once
      w_east = w_open & ~FILE_A
      w_west = w_open & ~FILE_H
      b_east = b_open & ~FILE_A
      b_west = b_open & ~FILE_H
      w_seen = 0_u64
      b_seen = 0_u64
      while ((w_king ^ w_seen) | (b_king ^ b_seen)) != 0_u64
        v = w_king | (w_king << 8) | (w_king >> 8)
        u = b_king | (b_king << 8) | (b_king >> 8)
        w_seen = w_king | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west)
        b_seen = b_king | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west)
        v = w_seen | (w_seen << 8) | (w_seen >> 8)
        u = b_seen | (b_seen << 8) | (b_seen >> 8)
        w_king = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west)
        b_king = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west)
      end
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

  # Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  # them: the reachable positions fall into three families by what the pair has done: A, neither has
  # moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  # one does. With k pairs there are 3^k families, each started from the ones a step before it.
  private MAX_PAIRS = 3

  # A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  # squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  private struct Family
    property wp = 0_u64
    property bp = 0_u64
    property wall = 0_u64
    property w_king = 0_u64
    property b_king = 0_u64
    property w_take = 0_u64
    property b_take = 0_u64
    property w_bish = 0_u64
    property b_bish = 0_u64
    property w_cone = 0_u64
    property b_cone = 0_u64
    property w_fixed = 0_u64
    property b_fixed = 0_u64
  end

  # lock_level on a family, in place.
  private def self.family_level(c : Pointer(Census), g : Pointer(Family), frozen : UInt64) : Bool
    wp = g.value.wp
    bp = g.value.bp
    wk = c.value.wk
    bk = c.value.bk
    wall = g.value.wall | frozen
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = white_frozen ? zone(wk) : 0_u64
    near_black = black_frozen ? zone(bk) : 0_u64
    if pawns_break(fill_north(wp, ~((bp & ~g.value.w_take) | wall)), fill_south(bp, ~((wp & ~g.value.b_take) | wall)))
      return false
    end
    w_fixed = wp
    b_fixed = bp
    w_king = g.value.w_king
    b_king = g.value.b_king
    w_take = g.value.w_take
    b_take = g.value.b_take
    w_wall = ALL
    b_wall = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = (wp & ~b_take) | wall
      b_wall = (bp & ~w_take) | wall
      wf = w_fixed & w_wall & south(b_wall | w_fixed)
      bf = b_fixed & b_wall & north(w_wall | b_fixed)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      w = w_king
      b = b_king
      w_open = ~(wf | sideways(south(bf)) | near_black)
      b_open = ~(bf | sideways(north(wf)) | near_white)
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
      if (white_frozen && w != wk) || (black_frozen && b != bk)
        return false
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
    w_bish = g.value.w_bish
    b_bish = g.value.b_bish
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
        return false
      end
    end
    g.value.w_king = w_king
    g.value.b_king = b_king
    g.value.w_take = w_take
    g.value.b_take = b_take
    g.value.w_bish = w_bish
    g.value.b_bish = b_bish
    g.value.w_cone = w_cone
    g.value.b_cone = b_cone
    g.value.w_fixed = w_fixed
    g.value.b_fixed = b_fixed
    return true
  end

  # A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
  # that have not moved; they must be fixed.
  private def self.family_proves(c : Pointer(Census), g : Pointer(Family), frozen : UInt64, held : UInt64, ask : Int32) : Int32
    if !family_level(c, g, frozen)
      return 0
    end
    if (held & ~(g.value.w_fixed | g.value.b_fixed)) != 0_u64
      return 0
    end
    s = Reach.new
    s.w_cone = g.value.w_cone
    s.b_cone = g.value.b_cone
    s.w_king = g.value.w_king
    s.b_king = g.value.b_king
    s.w_bish = g.value.w_bish
    s.b_bish = g.value.b_bish
    s.boxed = 0_u64
    return ask & ~net_leaks_to(c, pointerof(s), ask)
  end

  # The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
  private POWER_OF_3 = [
    1_u8, 3_u8, 9_u8, 27_u8,
  ].to_unsafe

  private def self.families_prove(c : Pointer(Census), first : Pointer(Family), gaps : UInt64, k : Int32, frozen : UInt64, ask : Int32) : Int32
    # of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    sets_room = uninitialized UInt64[162]
    sets = sets_room.to_unsafe
    gap_room = uninitialized UInt64[3]
    gap = gap_room.to_unsafe
    0.upto(k &- 1) do |i|
      gap[i] = bit(gaps.trailing_zeros_count.to_i32!)
      gaps &= gaps &- 1_u64
    end
    sets[0] = first.value.w_king
    sets[1] = first.value.b_king
    sets[2] = first.value.w_take
    sets[3] = first.value.b_take
    sets[4] = first.value.w_bish
    sets[5] = first.value.b_bish
    1.upto(POWER_OF_3[k].to_i32! &- 1) do |f|
      if ask == 0
        return 0
      end
      g = Family.new
      g.wp = c.value.wp
      g.bp = c.value.bp
      g.wall = 0_u64
      g.w_king = 0_u64
      g.b_king = 0_u64
      g.w_take = 0_u64
      g.b_take = 0_u64
      g.w_bish = 0_u64
      g.b_bish = 0_u64
      held = 0_u64
      rest = f
      0.upto(k &- 1) do |i|
        state = rest % 3
        pawn = state == 1 ? south(gap[i]) : north(gap[i])
        rest //= 3
        if state == 0
          g.wall |= gap[i]
          held |= south(gap[i]) | north(gap[i])
          next
        end
        if state == 1
          g.wp = (g.wp & ~pawn) | gap[i]
        else
          g.bp = (g.bp & ~pawn) | gap[i]
        end
        from = 6 &* (f &- state &* POWER_OF_3[i].to_i32!)
        g.w_king |= sets[from] & ~gap[i]
        g.b_king |= sets[from &+ 1] & ~gap[i]
        g.w_take |= sets[from &+ 2]
        g.b_take |= sets[from &+ 3]
        g.w_bish |= sets[from &+ 4] & ~gap[i]
        g.b_bish |= sets[from &+ 5] & ~gap[i]
      end
      ask = family_proves(c, pointerof(g), frozen, held, ask)
      sets[6 &* f] = g.w_king
      sets[6 &* f &+ 1] = g.b_king
      sets[6 &* f &+ 2] = g.w_take
      sets[6 &* f &+ 3] = g.b_take
      sets[6 &* f &+ 4] = g.w_bish
      sets[6 &* f &+ 5] = g.b_bish
    end
    return ask
  end

  # A level with open pairs: the families first, then the level itself for the sides family A did not leak
  # to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
  private def self.pairs_level(c : Pointer(Census), gaps : UInt64, k : Int32, frozen : UInt64, ask : Int32) : Int32
    rest = ask
    proven = 0
    s = Reach.new
    if k <= MAX_PAIRS
      g = Family.new
      g.wp = c.value.wp
      g.bp = c.value.bp
      g.wall = gaps
      g.w_king = c.value.wk
      g.b_king = c.value.bk
      g.w_take = c.value.wk
      g.b_take = c.value.bk
      g.w_bish = c.value.wb
      g.b_bish = c.value.bb
      if !family_level(c, pointerof(g), frozen)
        return 0
      end
      s.w_cone = g.w_cone
      s.b_cone = g.b_cone
      s.w_king = g.w_king
      s.b_king = g.b_king
      s.w_bish = g.w_bish
      s.b_bish = g.b_bish
      s.boxed = 0_u64
      if ((south(gaps) | north(gaps)) & ~(g.w_fixed | g.b_fixed)) == 0_u64
        rest = ask & ~net_leaks_to(c, pointerof(s), ask)
        if rest != 0
          proven = families_prove(c, pointerof(g), gaps, k, frozen, rest)
        end
      end
      rest &= ~proven
    end
    if rest != 0 && lock_level(c, frozen, pointerof(s))
      proven |= rest & ~net_leaks_to(c, pointerof(s), rest)
    end
    return proven
  end

  # Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  # another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  # it only stands in the way.
  private struct Boxes
    property wx = 0_u64
    property bx = 0_u64
    property w_steps = 0_u64
    property b_steps = 0_u64
    property wk_holds = false
    property bk_holds = false
  end

  # The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  private def self.boxed_steps(knights : UInt64, rooks : UInt64, queens : UInt64, own : UInt64) : UInt64
    straight = rooks | queens
    steps = sideways(straight) | north(straight) | south(straight) | diagonal(queens)
    if (steps & ~own) != 0_u64
      return 0_u64
    end
    while knights != 0_u64
      steps |= KNIGHT_FROM[knights.trailing_zeros_count.to_i32!]
      knights &= knights &- 1_u64
    end
    return (steps & ~own) != 0_u64 ? 0_u64 : steps
  end

  # Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  # and out of the enemy king's and bishops' reach.
  private def self.still_bishops(b : UInt64, held : UInt64, enemy_reach : UInt64) : UInt64
    still = b & ~enemy_reach
    last = 0_u64
    while still != last
      m = still
      last = still
      while m != 0_u64
        one = bit(m.trailing_zeros_count.to_i32!)
        m &= m &- 1_u64
        if (diagonal(one) & ~(held | last)) != 0_u64
          still &= ~one
        end
      end
    end
    return still
  end

  # One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
  private def self.boxed_level(c : Pointer(Census), x : Pointer(Boxes), frozen : UInt64, out_ : Pointer(Reach)) : Bool
    wp = c.value.wp
    bp = c.value.bp
    wk = c.value.wk
    bk = c.value.bk
    wx = x.value.wx
    bx = x.value.bx
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = white_frozen ? zone(wk) : 0_u64
    near_black = black_frozen ? zone(bk) : 0_u64
    w_cone = wp
    b_cone = bp
    w_fixed = wp
    b_fixed = bp
    w_king = wk
    b_king = bk
    w_bish = c.value.wb
    b_bish = c.value.bb
    w_take = wk
    b_take = bk
    changed = true
    while changed
      w_boxed = wx & ~(b_king | b_bish)
      b_boxed = bx & ~(w_king | w_bish)
      walls = frozen | w_boxed | b_boxed
      w_wall = (wp & ~b_take) | walls
      b_wall = (bp & ~w_take) | walls
      wf = w_fixed & w_wall & south(b_wall | w_fixed)
      bf = b_fixed & b_wall & north(w_wall | b_fixed)
      wc = fill_north(w_cone, ~b_wall)
      bc = fill_south(b_cone, ~w_wall)
      w_still = still_bishops(c.value.wb, wf | w_boxed, b_king | b_bish)
      b_still = still_bishops(c.value.bb, bf | b_boxed, w_king | w_bish)
      w = w_king
      b = b_king
      wb = w_bish
      bb = b_bish
      open = ~(wf | bf)
      w_open = ~(wf | sideways(south(bf)) | near_black | w_boxed | w_still)
      b_open = ~(bf | sideways(north(wf)) | near_white | b_boxed | b_still)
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
      # and both sides' bishops
      open_east = open & ~FILE_A
      open_west = open & ~FILE_H
      wb_seen = 0_u64
      bb_seen = 0_u64
      while ((wb ^ wb_seen) | (bb ^ bb_seen)) != 0_u64
        v = (wb << 8) | (wb >> 8)
        u = (bb << 8) | (bb >> 8)
        wb_seen = wb | ((v << 1) & open_east) | ((v >> 1) & open_west)
        bb_seen = bb | ((u << 1) & open_east) | ((u >> 1) & open_west)
        v = (wb_seen << 8) | (wb_seen >> 8)
        u = (bb_seen << 8) | (bb_seen >> 8)
        wb = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west)
        bb = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west)
      end
      bt = takes_south(b_take | b, b_wall)
      wt = takes_north(w_take | w, w_wall)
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
    if pawns_break(w_cone, b_cone)
      return false
    end
    if ((north(sideways(w_cone)) & bx) | (south(sideways(b_cone)) & wx)) != 0_u64
      return false # a pawn can take one
    end
    if (white_frozen && w_king != wk) || (black_frozen && b_king != bk)
      return false
    end
    if ((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0_u64
      return false
    end
    # does every step square stay held?
    w_held = w_fixed | w_last | still_bishops(c.value.wb, w_fixed | w_last, b_king | b_bish) | (white_frozen && x.value.wk_holds ? wk : 0_u64)
    b_held = b_fixed | b_last | still_bishops(c.value.bb, b_fixed | b_last, w_king | w_bish) | (black_frozen && x.value.bk_holds ? bk : 0_u64)
    if ((x.value.w_steps & ~w_held) | (x.value.b_steps & ~b_held)) != 0_u64
      return false
    end
    out_.value.w_cone = w_cone
    out_.value.b_cone = b_cone
    out_.value.w_king = w_king
    out_.value.b_king = b_king
    out_.value.w_bish = w_bish
    out_.value.b_bish = b_bish
    out_.value.boxed = wx | bx
    return true
  end

  # A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
  private def self.rook_or_queen_free(b : Pointer(UInt64)) : Bool
    w = b[WHITE | ROOK] | b[WHITE | QUEEN]
    v = b[BLACK | ROOK] | b[BLACK | QUEEN]
    return ((sideways(w) & ~b[WHITE]) | (sideways(v) & ~b[BLACK])) != 0_u64
  end

  # The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  private def self.boxed_test(b : Pointer(UInt64), side : Int32, castling : Int32, ask : Int32) : Int32
    wk = b[WHITE | KING]
    bk = b[BLACK | KING]
    none = 0_u64
    x = Boxes.new
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN]
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    x.wk_holds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & bit(6)) >> 1) | ((wk & bit(2)) << 1))) == 0_u64
    x.bk_holds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & bit(62)) >> 1) | ((bk & bit(58)) << 1))) == 0_u64
    x.w_steps = boxed_steps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wk_holds ? none : wk))
    if x.wx != 0_u64 && x.w_steps == 0_u64
      return 0
    end
    x.b_steps = boxed_steps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bk_holds ? none : bk))
    if x.bx != 0_u64 && x.b_steps == 0_u64
      return 0
    end
    c = Census.new
    take_census(b, side, pointerof(c))
    held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp))
    open = ask
    s = Reach.new
    0.upto(3 &- 1) do |i|
      if open == 0
        break
      end
      frozen = i == 0 ? 0_u64 : i == 1 ? wk : bk
      own = i == 1 ? x.wx | c.wb : x.bx | c.bb
      if frozen != 0_u64 && (KING_FROM[frozen.trailing_zeros_count.to_i32!] & ~(held | own)) != 0_u64
        next
      end
      if boxed_level(pointerof(c), pointerof(x), frozen, pointerof(s))
        open = net_leaks_to(pointerof(c), pointerof(s), open)
      end
    end
    return ask & ~open
  end

  # The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  # no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
  private def self.mater_stuck(b : Pointer(UInt64), flagged : Int32) : Bool
    mater = flagged ^ WHITE
    white = flagged == WHITE
    pawns = b[flagged | PAWN]
    king = b[flagged | KING]
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    occ = pawns | king | enemy_pawns | enemy_king
    up = ahead(pawns, white)
    enemy_up = ahead(enemy_pawns, !white)
    if (enemy_up & ~occ) != 0_u64 && (up & ~occ) != 0_u64
      return false
    end
    hits = pawn_hits(pawns, white)
    enemy_hits = pawn_hits(enemy_pawns, !white)
    if (hits & (enemy_pawns | enemy_king)) != 0_u64
      return false # a capture is left
    end
    one = up & ~occ
    two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
    pushes = one | two
    near = KING_FROM[enemy_king.trailing_zeros_count.to_i32!]
    steps = KING_FROM[king.trailing_zeros_count.to_i32!] & ~pawns & ~enemy_hits & ~near
    check = (king & enemy_hits) != 0_u64
    if check && steps == 0_u64
      return false # mated now
    end
    stays = pushes != 0_u64 && !check # a pawn moves instead: the king stays
    if steps == 0_u64 && !stays
      return true # stalemate now
    end
    covered = stays ? KING_FROM[king.trailing_zeros_count.to_i32!] : ALL # next to the king wherever it goes
    m = steps
    while m != 0_u64
      covered &= KING_FROM[m.trailing_zeros_count.to_i32!]
      m &= m &- 1_u64
    end
    if (enemy_up & ~(pawns | enemy_pawns | enemy_king | (steps == 0_u64 ? king : 0_u64))) != 0_u64
      return false # a pawn may be freed
    end
    if (enemy_hits & pawns) != 0_u64
      return false # or take one
    end
    blocked = pawns & ahead(up & occ, !white) # these pawns keep their attacks
    if (near & ~(enemy_pawns | pawn_hits(blocked, white) | covered)) != 0_u64
      return false
    end
    if (pushes & (enemy_hits | near)) != 0_u64
      return false # a push opens a capture
    end
    return (two & sideways(enemy_pawns)) == 0_u64 # no en passant
  end

  # The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  # move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  # this one.
  private def self.forced_step(b : Pointer(UInt64), side : Int32, after : Pointer(UInt64)) : Bool
    them = side ^ WHITE
    white = side == WHITE
    king = b[side | KING]
    own = b[side | PAWN]
    enemies = b[them | PAWN]
    checking = pawn_hits(king, white) & enemies
    step = KING_FROM[king.trailing_zeros_count.to_i32!] & ~own & ~pawn_hits(enemies, !white) & ~KING_FROM[b[them | KING].trailing_zeros_count.to_i32!]
    if step == 0_u64 || several(step) || (pawn_hits(checking, !white) & own) != 0_u64
      return false
    end
    0.upto(16 &- 1) do |i|
      after[i] = b[i]
    end
    after[side | KING] = step
    after[side] = (b[side] & ~king) | step
    after[them | PAWN] = enemies & ~step
    after[them] = b[them] & ~step
    return true
  end

  # One level: of the sides in open, those it leaves open.
  @[AlwaysInline]
  private def self.one_level(c : Pointer(Census), gaps : UInt64, frozen : UInt64, open : Int32) : Int32
    if gaps != 0_u64
      return open & ~pairs_level(c, gaps, gaps.popcount.to_i32!, frozen, open)
    end
    s = Reach.new
    if !lock_level(c, frozen, pointerof(s))
      return open
    end
    return net_leaks_to(c, pointerof(s), open)
  end

  # The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  # frozen at first, then White's, then Black's.
  private def self.simple_test(b : Pointer(UInt64), side : Int32, ask : Int32) : Int32
    c = Census.new
    take_census(b, side, pointerof(c))
    gaps = north(c.wp) & south(c.bp) & ~(c.wp | c.bp)
    open = one_level(pointerof(c), gaps, 0_u64, ask)
    if open != 0
      held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp))
      if (KING_FROM[c.wk.trailing_zeros_count.to_i32!] & ~held) == 0_u64
        open = one_level(pointerof(c), gaps, c.wk, open)
      end
      if open != 0 && (KING_FROM[c.bk.trailing_zeros_count.to_i32!] & ~held) == 0_u64
        open = one_level(pointerof(c), gaps, c.bk, open)
      end
      if (open & ask_bit(side)) != 0 && (c.wb | c.bb) == 0_u64 && mater_stuck(b, side)
        open &= ~ask_bit(side)
      end
    end
    return ask & ~open
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  private def self.lock_board(b : Pointer(UInt64), side : Int32, castling : Int32, ask : Int32) : Int32
    bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP]
    simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops
    if (b[WHITE] | b[BLACK]) != simple
      return rook_or_queen_free(b) ? 0 : boxed_test(b, side, castling, ask)
    end
    if bishops == 0_u64 && (pawn_hits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0_u64
      after_room = uninitialized UInt64[16]
      after = after_room.to_unsafe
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
  private def self.can_move(b : Pointer(UInt64), mover : Int32, en_passant : Int32) : Bool
    other = mover ^ WHITE
    white = mover == WHITE
    pawns = b[mover | PAWN]
    king = b[mover | KING]
    occ = b[WHITE] | b[BLACK]
    k = king.trailing_zeros_count.to_i32!
    steps = KING_FROM[k] & ~b[mover]
    if steps != 0_u64 && (steps & ~attacks_of(b, other, occ & ~king)) != 0_u64
      return true
    end
    if pawns == 0_u64
      return false
    end
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = (pawn_hits(king, white) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | sliders_on(k, occ, bishops, rooks)
    if several(checking)
      return false
    end
    evade = checking == 0_u64 ? ALL : squares_between(k, checking.trailing_zeros_count.to_i32!) | checking
    pinned = 0_u64
    snipers = snipers_on(k, bishops, rooks)
    while snipers != 0_u64
      on_line = squares_between(k, snipers.trailing_zeros_count.to_i32!) & occ
      snipers &= snipers &- 1_u64
      if on_line != 0_u64 && !several(on_line)
        pinned |= on_line & pawns
      end
    end
    passant = en_passant < 64 ? bit(en_passant) : 0_u64
    while pawns != 0_u64
      from = pawns.trailing_zeros_count.to_i32!
      pawn = bit(from)
      one = ahead(pawn, white) & ~occ
      two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
      hits = pawn_hits(pawn, white)
      line = (pinned & pawn) != 0_u64 ? line_through(k, from) : ALL
      capture = hits & passant & line
      pawns &= pawns &- 1_u64
      if ((one | two | (hits & b[other])) & line & evade) != 0_u64
        return true
      end
      # an en passant capture answers the check of the pawn it takes too
      if capture != 0_u64 && (checking == 0_u64 || ((ahead(capture, !white) & checking) | (evade & capture)) != 0_u64)
        return true
      end
    end
    return false
  end

  # After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  # a legal move? With quiet, a move that gives check counts as one that leaves it a move.
  private def self.leaves_a_move(b : Pointer(UInt64), side : Int32, from : Int32, to : Int32, kind : Int32, now : Int32, two : Bool, en_passant : Bool, quiet : Bool) : Bool
    mater = side ^ WHITE
    after_room = uninitialized UInt64[16]
    after = after_room.to_unsafe
    t = bit(to)
    taken = en_passant ? ahead(t, mater == WHITE) : t & b[mater]
    0.upto(16 &- 1) do |i|
      after[i] = b[i]
    end
    after[side | kind] ^= bit(from)
    after[side] ^= bit(from) | t
    after[mater | PAWN] &= ~taken
    after[mater] &= ~taken
    after[side | now] |= t
    if can_move(after, mater, two ? (from &+ to) >> 1 : 64)
      return true
    end
    return quiet && (attacks_of(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0_u64
  end

  # Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
  # quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
  # (false) with a castling right of side's, or where no single move can mend what is open.
  private PIECE_KINDS = [
    KNIGHT.to_u8, BISHOP.to_u8, ROOK.to_u8, QUEEN.to_u8,
  ].to_unsafe

  private def self.every_move_sticks(b : Pointer(UInt64), side : Int32, castling : Int32, en_passant : Int32, quiet : Bool, none_is_right : Bool) : Bool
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
    enemy_hits = pawn_hits(enemy_pawns, !white)
    if !quiet && (several(ahead(enemy_pawns, !white) & ~occ) || several(enemy_hits & own))
      return false
    end
    checking = pawn_hits(king, white) & enemy_pawns
    check = checking != 0_u64
    twice = several(checking)
    any = false
    if twice && !quiet
      return false
    end
    allowed = !check ? ALL : twice ? 0_u64 : checking # in check: the king's steps, and taking the checking pawn
    k = king.trailing_zeros_count.to_i32!
    targets = KING_FROM[k] & ~own & ~enemy_hits & ~KING_FROM[enemy_king.trailing_zeros_count.to_i32!]
    while targets != 0_u64
      any = true
      if leaves_a_move(b, side, k, targets.trailing_zeros_count.to_i32!, KING, KING, false, false, quiet)
        return false
      end
      targets &= targets &- 1_u64
    end
    0.upto(4 &- 1) do |i|
      kind = PIECE_KINDS[i].to_i32!
      pieces = b[side | kind]
      while pieces != 0_u64
        from = pieces.trailing_zeros_count.to_i32!
        pieces &= pieces &- 1_u64
        targets = 0_u64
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
        while targets != 0_u64
          any = true
          if leaves_a_move(b, side, from, targets.trailing_zeros_count.to_i32!, kind, kind, false, false, quiet)
            return false
          end
          targets &= targets &- 1_u64
        end
      end
    end
    passant = en_passant == NO_SQUARE ? 0_u64 : bit(en_passant)
    pawns = b[side | PAWN]
    if check && (twice || (ahead(passant, !white) & checking) == 0_u64)
      passant = 0_u64
    end
    while pawns != 0_u64
      from = pawns.trailing_zeros_count.to_i32!
      hits = pawn_hits(bit(from), white)
      one = check ? 0_u64 : ahead(bit(from), white) & ~occ
      two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
      pawns &= pawns &- 1_u64
      targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
      while targets != 0_u64
        to = targets.trailing_zeros_count.to_i32!
        any = true
        targets &= targets &- 1_u64
        if to < 8 || to > 55
          0.upto(4 &- 1) do |i|
            if leaves_a_move(b, side, from, to, PAWN, PIECE_KINDS[i].to_i32!, false, false, quiet)
              return false
            end
          end
        elsif leaves_a_move(b, side, from, to, PAWN, PAWN, (two & bit(to)) != 0_u64, (hits & passant & bit(to)) != 0_u64, quiet)
          return false
        end
      end
    end
    return any || (quiet ? none_is_right : !check)
  end

  # The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  # has none or more than one.
  private def self.only_move(b : Pointer(UInt64), side : Int32) : Int32
    other = side ^ WHITE
    move = -1
    white = side == WHITE
    pawns = b[side | PAWN]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    k = king.trailing_zeros_count.to_i32!
    steps = KING_FROM[k] & ~b[side]
    if steps != 0_u64
      steps &= ~attacks_of(b, other, occ & ~king)
    end
    if several(steps)
      return -1
    end
    if steps != 0_u64
      move = k | (steps.trailing_zeros_count.to_i32! << 6)
    end
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = (pawn_hits(king, white) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | sliders_on(k, occ, bishops, rooks)
    if several(checking)
      return move
    end
    evade = checking == 0_u64 ? ALL : squares_between(k, checking.trailing_zeros_count.to_i32!) | checking
    pinned = 0_u64
    snipers = snipers_on(k, bishops, rooks)
    while snipers != 0_u64
      on_line = squares_between(k, snipers.trailing_zeros_count.to_i32!) & occ
      snipers &= snipers &- 1_u64
      if on_line != 0_u64 && !several(on_line)
        pinned |= on_line & pawns
      end
    end
    while pawns != 0_u64
      from = pawns.trailing_zeros_count.to_i32!
      pawn = bit(from)
      one = ahead(pawn, white) & ~occ
      two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
      targets = (one | two | (pawn_hits(pawn, white) & b[other])) & evade
      pawns &= pawns &- 1_u64
      if (pinned & pawn) != 0_u64
        targets &= line_through(k, from)
      end
      if targets == 0_u64
        next
      end
      if move >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0_u64
        return -1 # a promotion is four moves
      end
      move = from | (targets.trailing_zeros_count.to_i32! << 6)
    end
    return move
  end

  # The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
  # moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
  # en passant right.
  private def self.stalemated_on(b : Pointer(UInt64), side : Int32, castling : Int32, flagged : Int32) : Bool
    mater = flagged ^ WHITE
    if b[flagged] != (b[flagged | PAWN] | b[flagged | KING])
      return false
    end
    if (b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0_u64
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
    f = bit(from)
    t = bit(to)
    after_room = uninitialized UInt64[16]
    after = after_room.to_unsafe
    0.upto(16 &- 1) do |i|
      after[i] = b[i]
    end
    after[mater | PAWN] &= ~t
    after[mater | BISHOP] &= ~t
    after[mater] &= ~t
    after[flagged | ((b[flagged | KING] & f) != 0_u64 ? KING : PAWN)] ^= f | t
    after[flagged] ^= f | t
    two = (b[flagged | PAWN] & f) != 0_u64 && (to == from &+ 16 || from == to &+ 16)
    return every_move_sticks(after, mater, castling, two ? (from &+ to) >> 1 : NO_SQUARE, true, true)
  end

  # ==== 7. The answers ====

  # No game reaches a board without both kings, or with the two side by side.
  private def self.kings_stand(p : Pieces) : Bool
    if p.white_king == 0_u64 || p.black_king == 0_u64 || several(p.white_king) || several(p.black_king)
      return false
    end
    return (zone(p.white_king) & p.black_king) == 0_u64
  end

  # The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
  private def self.write_boards(p : Pieces, b : Pointer(UInt64)) : Nil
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
  private def self.proven_sides(p : Pieces, ask : Int32, locks : Bool, stalemates : Bool) : Int32
    if p.en_passant || !kings_stand(p)
      return 0
    end
    b_room = uninitialized UInt64[16]
    b = b_room.to_unsafe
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
  def self.cannot_be_mated(p : Pieces, white : Bool) : Bool
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, true, true) != 0
  end

  # Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def self.never_mated(p : Pieces) : Int32
    return proven_sides(p, ASK_BOTH, true, true)
  end

  # Its two halves, for a program that asks them at different times: the lock, and the last rule, the
  # stalemated flagged side.
  def self.locked(p : Pieces, white : Bool) : Bool
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, true, false) != 0
  end

  def self.stalemated_flagged(p : Pieces, white : Bool) : Bool
    return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, false, true) != 0
  end

  # ==== 8. A FEN's pieces ====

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

  # A letter of the castling field: does it name a right whose king and rook stand in place?
  private def self.right_stands(p : Pieces, c : Int32, white : Bool) : Bool
    king = white ? p.white_king & RANK_1 : p.black_king & RANK_8
    rooks = white ? p.white_rooks & RANK_1 : p.black_rooks & RANK_8
    if king == 0_u64
      return false
    end
    up = white ? c : c &- 32
    king_file = king.trailing_zeros_count.to_i32! & 7
    while rooks != 0_u64
      file = rooks.trailing_zeros_count.to_i32! & 7
      rooks &= rooks &- 1_u64
      if up == 75 && file > king_file
        return true
      end
      if up == 81 && file < king_file
        return true
      end
      if up != 75 && up != 81 && file == up &- 65 && file != king_file
        return true
      end
    end
    return false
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
    p.white_knights = sets[6]
    p.black_knights = sets[7]
    p.white_rooks = sets[8]
    p.black_rooks = sets[9]
    p.white_queens = sets[10]
    p.black_queens = sets[11]
    return next_field(text, n, i)
  end

  # The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  # a pawn can capture onto it.
  private def self.read_fields(p : Pieces, text : Pointer(UInt8), n : Int32, from : Int32) : Nil
    white = from >= n || text[from].to_i32! != 98
    i = next_field(text, n, from)
    p.white_to_move = white
    while i < n && text[i].to_i32! != 32
      c = text[i].to_i32!
      i &+= 1
      if c >= 65 && c <= 90 && right_stands(p, c, true)
        p.white_castles = true
      end
      if c >= 97 && c <= 122 && right_stands(p, c, false)
        p.black_castles = true
      end
    end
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
