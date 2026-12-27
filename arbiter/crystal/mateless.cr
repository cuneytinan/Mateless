# Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
# Bitboards, magic bitboards, moves made and taken back in place. A UInt64 is a set of squares, bit 0 = a1.
module Mateless
  # ==== 1. Pieces, colours, squares ====

  # A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  BLACK     =   0
  WHITE     =   8
  PAWN      =   1
  KING      =   2
  QUEEN     =   3
  KNIGHT    =   4
  ROOK      =   5
  BISHOP    =   6
  NO_SQUARE =  -1
  MAX_MOVES = 256

  # A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
  FLAG_CASTLE     = 1
  FLAG_EN_PASSANT = 2
  FLAG_DOUBLE     = 4
  FLAG_PROMOTION  = 8
  private PROMOTIONS      = [
    QUEEN.to_u8, ROOK.to_u8, BISHOP.to_u8, KNIGHT.to_u8,
  ].to_unsafe

  # ==== 2. Bitboards ====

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
  def self.bit(sq : Int32) : UInt64
    return 1.to_u64!.unsafe_shl(sq)
  end

  @[AlwaysInline]
  def self.several(w : UInt64) : Bool
    return (w & (w &- 1_u64)) != 0_u64
  end

  # The two squares beside every square of the set.
  @[AlwaysInline]
  def self.sideways(w : UInt64) : UInt64
    return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H)
  end

  @[AlwaysInline]
  def self.sideways2(w : UInt64) : UInt64
    return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH)
  end

  @[AlwaysInline]
  def self.north(w : UInt64) : UInt64
    return w << 8
  end

  @[AlwaysInline]
  def self.south(w : UInt64) : UInt64
    return w >> 8
  end

  # Every square of the set and its eight neighbours.
  @[AlwaysInline]
  def self.zone(w : UInt64) : UInt64
    v = w | (w << 8) | (w >> 8)
    return v | sideways(v)
  end

  # The four diagonal neighbours of every square of the set.
  @[AlwaysInline]
  def self.diagonal(w : UInt64) : UInt64
    return sideways((w << 8) | (w >> 8))
  end

  # What pawns attack: White's north, Black's south.
  @[AlwaysInline]
  def self.pawn_hits(p : UInt64, white : Bool) : UInt64
    return white ? sideways(p << 8) : sideways(p >> 8)
  end

  # One step the way a side's pawns go.
  @[AlwaysInline]
  def self.ahead(p : UInt64, white : Bool) : UInt64
    return white ? p << 8 : p >> 8
  end

  # The tables, filled once by build_tables.
  private KNIGHT_FROM     = Pointer(UInt64).malloc(64)
  private KING_FROM       = Pointer(UInt64).malloc(64)
  private WHITE_PAWN_FROM = Pointer(UInt64).malloc(64)
  private BLACK_PAWN_FROM = Pointer(UInt64).malloc(64)
  private BETWEEN         = Pointer(UInt64).malloc(4096) # [a << 6 | b]: the squares strictly between a and b on one line
  private LINE_OF         = Pointer(UInt64).malloc(4096) # the whole line through a and b
  private ROOK_MASK       = Pointer(UInt64).malloc(64)
  private BISHOP_MASK     = Pointer(UInt64).malloc(64)
  private ROOK_SHIFT      = Pointer(Int32).malloc(64)
  private BISHOP_SHIFT    = Pointer(Int32).malloc(64)
  private ROOK_AT         = Pointer(Int32).malloc(64)
  private BISHOP_AT       = Pointer(Int32).malloc(64)
  private SLIDER_FROM     = Pointer(UInt64).malloc(107648) # the magic bitboards' attack sets, rooks and bishops
  private ROOK_OPEN       = Pointer(UInt64).malloc(64)     # on an empty board
  private BISHOP_OPEN     = Pointer(UInt64).malloc(64)
  @@tables_built = false

  # Magic numbers, found once by random search; building the tables checks every one of them.
  private ROOK_MAGIC = [
    0x1080004008801020_u64, 0x0840092002C03000_u64, 0x1900200010400900_u64, 0x0880100008000480_u64,
    0x4200100420080200_u64, 0x8100020100080400_u64, 0x0200040110886200_u64, 0x0200008040220411_u64,
    0x0404800084400220_u64, 0x0000401000402000_u64, 0x0086001081220440_u64, 0x0408800800100280_u64,
    0x000A001201040820_u64, 0x8848800200840080_u64, 0x4001000100040200_u64, 0x0442000102105084_u64,
    0x9080010020804100_u64, 0x0040404000201009_u64, 0x0000808010002009_u64, 0x2200090021D00100_u64,
    0x0008008008040080_u64, 0x0004004002010040_u64, 0x0011040008015042_u64, 0x00000A0001768104_u64,
    0x0000800080204009_u64, 0x2010004140002001_u64, 0x9800200280100080_u64, 0x1000100080080080_u64,
    0x0442000A00049020_u64, 0x2100040080020080_u64, 0x0800120400900148_u64, 0x0010040A00128541_u64,
    0x2800804000800030_u64, 0x1010002000400041_u64, 0x4000200011004100_u64, 0x0610008410800800_u64,
    0x0400802402800800_u64, 0xC100020080800400_u64, 0x0002000802000401_u64, 0x0182085882000401_u64,
    0x0220204000808000_u64, 0x2860100040024022_u64, 0x0001002004110040_u64, 0x99101042000A0020_u64,
    0x0004080004008080_u64, 0x0010040002008080_u64, 0x2012004881020004_u64, 0x8300842444820011_u64,
    0x0088403882010200_u64, 0x0820400080210100_u64, 0x0110910040A00300_u64, 0x0801100280080480_u64,
    0x0242009008200600_u64, 0x1002000489500200_u64, 0x0040800200010080_u64, 0x0091800041000080_u64,
    0x0000209300488001_u64, 0x04C1002414824001_u64, 0x020020000B001041_u64, 0x7000100004200901_u64,
    0x8002002004100802_u64, 0x30010002084C0007_u64, 0x0888221800813004_u64, 0x4000002840840112_u64,
  ].to_unsafe
  private BISHOP_MAGIC = [
    0xA010041108003100_u64, 0x006082020A002900_u64, 0x6810010619200000_u64, 0x08281A0520000408_u64,
    0x0001104001000400_u64, 0x0018901008048400_u64, 0x00040A0210245280_u64, 0x000200210808A402_u64,
    0x9140048410821200_u64, 0x0800091010820041_u64, 0x20504804832202C0_u64, 0x0100091401081000_u64,
    0x8021011140000012_u64, 0x0810020804450400_u64, 0x208B0542109008A2_u64, 0x0080084A08040204_u64,
    0x0040E2A80811244C_u64, 0x2505022008008108_u64, 0x0430220100420040_u64, 0x010A040420220040_u64,
    0x1105000290400000_u64, 0x0093001200822120_u64, 0x4000A62048043004_u64, 0x280120048A015004_u64,
    0x006090002A020814_u64, 0x44042000240800D0_u64, 0x01102800040A4400_u64, 0x1004080080220040_u64,
    0x0001001011004024_u64, 0x0010044000805040_u64, 0x0914041200820100_u64, 0x0004821012821480_u64,
    0x0024040500C05021_u64, 0x0088611002080200_u64, 0x0116080A00040020_u64, 0x4000020080080080_u64,
    0x2450450140840040_u64, 0x0000880201484100_u64, 0x0222020404020092_u64, 0x8081110600002E00_u64,
    0x2842101105000801_u64, 0x1100809008001025_u64, 0x00020202221C0400_u64, 0x0422014022009020_u64,
    0x0210046102100C00_u64, 0xC004008082029102_u64, 0x00AA461801101200_u64, 0x0404080080201108_u64,
    0x020542108C205002_u64, 0x0410544804100100_u64, 0x0040910841100000_u64, 0x0400200042021100_u64,
    0x00004204850400C0_u64, 0x0200100410A42102_u64, 0x1040020801210102_u64, 0x0805040410420000_u64,
    0x2884804130100200_u64, 0x800C262201242000_u64, 0x1058000194108800_u64, 0x0014221054420204_u64,
    0x0104000012A02200_u64, 0x0200881003300100_u64, 0x0140400202840100_u64, 0x0402020801010201_u64,
  ].to_unsafe
  @[AlwaysInline]
  def self.rook_from(sq : Int32, occ : UInt64) : UInt64
    return SLIDER_FROM[ROOK_AT[sq] &+ ((occ & ROOK_MASK[sq]) &* ROOK_MAGIC[sq]).unsafe_shr(ROOK_SHIFT[sq]).to_i32!]
  end

  @[AlwaysInline]
  def self.bishop_from(sq : Int32, occ : UInt64) : UInt64
    return SLIDER_FROM[BISHOP_AT[sq] &+ ((occ & BISHOP_MASK[sq]) &* BISHOP_MAGIC[sq]).unsafe_shr(BISHOP_SHIFT[sq]).to_i32!]
  end

  def self.on_board(file : Int32, rank : Int32) : Bool
    return file >= 0 && file < 8 && rank >= 0 && rank < 8
  end

  # The squares from sq on in one direction, up to and with the first one of occ.
  def self.ray(sq : Int32, df : Int32, dr : Int32, occ : UInt64) : UInt64
    w = 0_u64
    f = (sq & 7) &+ df
    r = (sq >> 3) &+ dr
    while on_board(f, r)
      b = bit(8 &* r &+ f)
      w |= b
      if (occ & b) != 0_u64
        break
      end
      f &+= df
      r &+= dr
    end
    return w
  end

  def self.rook_rays(sq : Int32, occ : UInt64) : UInt64
    return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ)
  end

  def self.bishop_rays(sq : Int32, occ : UInt64) : UInt64
    return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ)
  end

  # The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.
  def self.fill_magic(sq : Int32, rook : Bool, at : Int32) : Int32
    file_ends = RANK_1 | RANK_8
    rank_ends = FILE_A | FILE_H
    edges = (file_ends & ~RANK_1.unsafe_shl(sq & 56)) | (rank_ends & ~FILE_A.unsafe_shl(sq & 7))
    mask = (rook ? rook_rays(sq, 0_u64) : bishop_rays(sq, 0_u64)) & ~edges
    magic = rook ? ROOK_MAGIC[sq] : BISHOP_MAGIC[sq]
    occ = 0_u64
    bits = mask.popcount.to_i32!
    size = 1.unsafe_shl(bits)
    0.upto(size &- 1) do |_|
      set = rook ? rook_rays(sq, occ) : bishop_rays(sq, occ)
      slot = at &+ (occ &* magic).unsafe_shr(64 &- bits).to_i32!
      if SLIDER_FROM[slot] != 0_u64 && SLIDER_FROM[slot] != set
        raise "a magic number is wrong"
      end
      SLIDER_FROM[slot] = set
      occ = (occ &- mask) & mask
    end
    if rook
      ROOK_MASK[sq] = mask
      ROOK_SHIFT[sq] = 64 &- bits
      ROOK_AT[sq] = at
    else
      BISHOP_MASK[sq] = mask
      BISHOP_SHIFT[sq] = 64 &- bits
      BISHOP_AT[sq] = at
    end
    return at &+ size
  end

  def self.build_tables : Nil
    if @@tables_built
      return
    end
    at = 0
    0.upto(64 &- 1) do |sq|
      b = bit(sq)
      one = sideways(b)
      two = sideways2(b)
      KNIGHT_FROM[sq] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
      KING_FROM[sq] = zone(b) & ~b
      WHITE_PAWN_FROM[sq] = sideways(b << 8)
      BLACK_PAWN_FROM[sq] = sideways(b >> 8)
    end
    0.upto(64 &- 1) do |sq|
      at = fill_magic(sq, true, at)
    end
    0.upto(64 &- 1) do |sq|
      at = fill_magic(sq, false, at)
    end
    0.upto(64 &- 1) do |sq|
      ROOK_OPEN[sq] = rook_from(sq, 0_u64)
      BISHOP_OPEN[sq] = bishop_from(sq, 0_u64)
    end
    0.upto(64 &- 1) do |a|
      0.upto(64 &- 1) do |b|
        ab = bit(a) | bit(b)
        if (ROOK_OPEN[a] & bit(b)) != 0_u64
          BETWEEN[(a << 6) | b] = rook_from(a, ab) & rook_from(b, ab)
          LINE_OF[(a << 6) | b] = (ROOK_OPEN[a] & ROOK_OPEN[b]) | ab
        end
        if (BISHOP_OPEN[a] & bit(b)) != 0_u64
          BETWEEN[(a << 6) | b] = bishop_from(a, ab) & bishop_from(b, ab)
          LINE_OF[(a << 6) | b] = (BISHOP_OPEN[a] & BISHOP_OPEN[b]) | ab
        end
      end
    end
    @@tables_built = true
  end

  # ==== 3. The position ====

  class Position
    getter bb = Pointer(UInt64).malloc(16)          # the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    property side = 0                               # the side to move
    property en_passant = 0                         # the en passant square, only while a legal capture onto it exists
    property halfmove = 0                           # plies since the last capture or pawn move
    property castling = 0                           # rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    getter board = Pointer(UInt8).malloc(64)        # the man on each square
    getter rights_at = Pointer(UInt8).malloc(64)    # the rights lost when a man leaves or lands on a square
    getter castling_rook = Pointer(UInt8).malloc(4) # the square of each right's rook
  end

  @[AlwaysInline]
  def self.men(p : Position, man : Int32) : UInt64
    return p.bb[man]
  end

  @[AlwaysInline]
  def self.occupied(p : Position) : UInt64
    return p.bb[WHITE] | p.bb[BLACK]
  end

  @[AlwaysInline]
  def self.king_square(p : Position, colour : Int32) : Int32
    return p.bb[colour | KING].trailing_zeros_count.to_i32!
  end

  def self.copy_position(to : Position, from : Position) : Nil
    to.side = from.side
    to.en_passant = from.en_passant
    to.halfmove = from.halfmove
    to.castling = from.castling
    0.upto(16 &- 1) do |i|
      to.bb[i] = from.bb[i]
    end
    0.upto(64 &- 1) do |i|
      to.board[i] = from.board[i]
    end
    0.upto(64 &- 1) do |i|
      to.rights_at[i] = from.rights_at[i]
    end
    0.upto(4 &- 1) do |i|
      to.castling_rook[i] = from.castling_rook[i]
    end
  end

  # ==== 4. Attacks ====

  # Does colour `by` attack sq, with the board occupied as occ?
  def self.attacked_by(p : Position, sq : Int32, by : Int32, occ : UInt64) : Bool
    pawn = by == WHITE ? BLACK_PAWN_FROM[sq] : WHITE_PAWN_FROM[sq]
    if (pawn & men(p, by | PAWN)) != 0_u64
      return true
    end
    if (KNIGHT_FROM[sq] & men(p, by | KNIGHT)) != 0_u64
      return true
    end
    if (KING_FROM[sq] & men(p, by | KING)) != 0_u64
      return true
    end
    queens = men(p, by | QUEEN)
    rooks = men(p, by | ROOK) | queens
    bishops = men(p, by | BISHOP) | queens
    if (ROOK_OPEN[sq] & rooks) != 0_u64 && (rook_from(sq, occ) & rooks) != 0_u64
      return true
    end
    return (BISHOP_OPEN[sq] & bishops) != 0_u64 && (bishop_from(sq, occ) & bishops) != 0_u64
  end

  # Is the side to move in check?
  def self.in_check(p : Position) : Bool
    return attacked_by(p, king_square(p, p.side), p.side ^ WHITE, occupied(p))
  end

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  def self.attacks_of(bb : Pointer(UInt64), by : Int32, occ : UInt64) : UInt64
    a = pawn_hits(bb[by | PAWN], by == WHITE) | KING_FROM[bb[by | KING].trailing_zeros_count.to_i32!]
    n = bb[by | KNIGHT]
    if n != 0_u64
      one = sideways(n)
      two = sideways2(n)
      a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
    end
    r = bb[by | ROOK] | bb[by | QUEEN]
    while r != 0_u64
      a |= rook_from(r.trailing_zeros_count.to_i32!, occ)
      r &= r &- 1_u64
    end
    b = bb[by | BISHOP] | bb[by | QUEEN]
    while b != 0_u64
      a |= bishop_from(b.trailing_zeros_count.to_i32!, occ)
      b &= b &- 1_u64
    end
    return a
  end

  # Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
  def self.en_passant_legal(p : Position, from : Int32, to : Int32) : Bool
    us = p.side
    them = us ^ WHITE
    king = king_square(p, us)
    captured = bit(to ^ 8)
    occ = (occupied(p) & ~bit(from) & ~captured) | bit(to)
    pawn = us == WHITE ? WHITE_PAWN_FROM[king] : BLACK_PAWN_FROM[king]
    if (pawn & men(p, them | PAWN) & ~captured) != 0_u64
      return false
    end
    if (KNIGHT_FROM[king] & men(p, them | KNIGHT)) != 0_u64
      return false
    end
    queens = men(p, them | QUEEN)
    if (rook_from(king, occ) & (men(p, them | ROOK) | queens)) != 0_u64
      return false
    end
    return (bishop_from(king, occ) & (men(p, them | BISHOP) | queens)) == 0_u64
  end

  # Can a pawn of the side to move legally capture onto sq en passant?
  def self.can_capture_en_passant(p : Position, sq : Int32) : Bool
    w = (p.side == WHITE ? BLACK_PAWN_FROM[sq] : WHITE_PAWN_FROM[sq]) & men(p, p.side | PAWN)
    while w != 0_u64
      if en_passant_legal(p, w.trailing_zeros_count.to_i32!, sq)
        return true
      end
      w &= w &- 1_u64
    end
    return false
  end

  # ==== 5. Legal moves ====

  # What the moves of a position have in common: the king to move, how many men check it (2: two or
  # more), the squares that answer a check (all of them when there is none), and the pinned men.
  struct Context
    property king = 0
    property checks = 0
    property evade = 0_u64
    property pinned = 0_u64
  end

  @[AlwaysInline]
  def self.look(p : Position, c : Pointer(Context)) : Nil
    us = p.side
    them = us ^ WHITE
    king = king_square(p, us)
    occ = occupied(p)
    queens = men(p, them | QUEEN)
    rooks = men(p, them | ROOK) | queens
    bishops = men(p, them | BISHOP) | queens
    pawn = us == WHITE ? WHITE_PAWN_FROM[king] : BLACK_PAWN_FROM[king]
    check = (KNIGHT_FROM[king] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN))
    pinned = 0_u64
    snipers = (ROOK_OPEN[king] & rooks) | (BISHOP_OPEN[king] & bishops)
    while snipers != 0_u64 # sliders on a line with the king: a check, or a pin when one man stands between
      s = snipers.trailing_zeros_count.to_i32!
      on_line = BETWEEN[(king << 6) | s] & occ
      snipers &= snipers &- 1_u64
      if on_line == 0_u64
        check |= bit(s)
      elsif !several(on_line)
        pinned |= on_line & men(p, us)
      end
    end
    c.value.king = king
    c.value.pinned = pinned
    c.value.checks = check == 0_u64 ? 0 : several(check) ? 2 : 1
    c.value.evade = check == 0_u64 ? ALL : several(check) ? 0_u64 : BETWEEN[(king << 6) | check.trailing_zeros_count.to_i32!] | check
  end

  # Is the way free for the king on `king` to castle with its rook on `rook`?
  def self.castling_open(occ : UInt64, king : Int32, rook : Int32) : Bool
    rank = king & 56
    king_to = rank | (rook > king ? 6 : 2)
    rook_to = rank | (rook > king ? 5 : 3)
    way = BETWEEN[(king << 6) | king_to] | BETWEEN[(rook << 6) | rook_to] | bit(king_to) | bit(rook_to)
    return (way & occ & ~bit(king) & ~bit(rook)) == 0_u64
  end

  # And safe? attacks: what the other side attacks, the king off the board; it gives no check.
  def self.castling_safe(p : Position, king : Int32, rook : Int32, attacks : UInt64) : Bool
    them = p.side ^ WHITE
    rank = king & 56
    king_to = rank | (rook > king ? 6 : 2)
    rook_to = rank | (rook > king ? 5 : 3)
    if ((BETWEEN[(king << 6) | king_to] | bit(king_to)) & attacks) != 0_u64
      return false
    end
    after = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(king_to) | bit(rook_to) # the rook may have stood in a rook's way
    return (rook_from(king_to, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0_u64
  end

  # The legal targets of the king of the side to move: its steps and its castlings.
  def self.king_targets(p : Position, c : Pointer(Context)) : UInt64
    us = p.side
    king = c.value.king
    occ = occupied(p)
    targets = KING_FROM[king] & ~men(p, us)
    castles = 0_u64
    if p.castling != 0 && c.value.checks == 0
      first = us == WHITE ? 0 : 2
      first.upto(first &+ 2 &- 1) do |i|
        if (p.castling.unsafe_shr(i) & 1) != 0 && castling_open(occ, king, p.castling_rook[i].to_i32!)
          castles |= bit(p.castling_rook[i].to_i32!)
        end
      end
    end
    if (targets | castles) == 0_u64
      return 0_u64
    end
    attacks = attacks_of(p.bb, us ^ WHITE, occ & ~bit(king))
    targets &= ~attacks
    while castles != 0_u64
      rook = castles.trailing_zeros_count.to_i32!
      castles &= castles &- 1_u64
      if castling_safe(p, king, rook, attacks)
        targets |= bit(rook)
      end
    end
    return targets
  end

  # The legal targets of the man on from, a man of the side to move.
  @[AlwaysInline]
  def self.targets_of(p : Position, from : Int32, c : Pointer(Context)) : UInt64
    kind = p.board[from].to_i32! & 7
    us = p.side
    if kind == KING
      return king_targets(p, c)
    end
    allowed = c.value.evade
    if (c.value.pinned & bit(from)) != 0_u64
      allowed &= LINE_OF[(c.value.king << 6) | from]
    end
    if kind == PAWN
      white = us == WHITE
      empty = ~occupied(p)
      one = ahead(bit(from), white) & empty
      two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty
      hits = white ? WHITE_PAWN_FROM[from] : BLACK_PAWN_FROM[from]
      targets = (one | two | (hits & men(p, us ^ WHITE))) & allowed
      if p.en_passant != NO_SQUARE && (hits & bit(p.en_passant)) != 0_u64 && en_passant_legal(p, from, p.en_passant)
        targets |= bit(p.en_passant)
      end
      return targets
    end
    allowed &= ~men(p, us)
    if kind == KNIGHT
      return KNIGHT_FROM[from] & allowed
    end
    if kind == BISHOP
      return bishop_from(from, occupied(p)) & allowed
    end
    if kind == ROOK
      return rook_from(from, occupied(p)) & allowed
    end
    return (rook_from(from, occupied(p)) | bishop_from(from, occupied(p))) & allowed
  end

  # The flags of the move from -> to of a man of this kind.
  @[AlwaysInline]
  def self.flags_of(p : Position, kind : Int32, from : Int32, to : Int32) : Int32
    if kind == PAWN
      if to == p.en_passant
        return FLAG_EN_PASSANT
      end
      if to == from &+ 16 || from == to &+ 16
        return FLAG_DOUBLE
      end
      return to < 8 || to > 55 ? FLAG_PROMOTION : 0
    end
    if kind == KING && (men(p, p.side) & bit(to)) != 0_u64
      return FLAG_CASTLE
    end
    return 0
  end

  # The pawns of the side to move that no move is left to, pins and checks aside.
  @[AlwaysInline]
  def self.stuck_pawns(p : Position) : UInt64
    if p.en_passant != NO_SQUARE
      return 0_u64
    end
    empty = ~occupied(p)
    enemies = men(p, p.side ^ WHITE)
    free = p.side == WHITE ? (empty >> 8) | sideways(enemies >> 8) : (empty << 8) | sideways(enemies << 8)
    return men(p, p.side | PAWN) & ~free
  end

  # Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
  # promotion once), and returns how many they are.
  def self.write_moves(p : Position, out_ : Pointer(Int32), at : Int32) : Int32
    c = Context.new
    look(p, pointerof(c))
    n = at
    own = men(p, p.side) & ~stuck_pawns(p)
    while own != 0_u64
      from = own.trailing_zeros_count.to_i32!
      kind = p.board[from].to_i32! & 7
      targets = targets_of(p, from, pointerof(c))
      own &= own &- 1_u64
      while targets != 0_u64
        to = targets.trailing_zeros_count.to_i32!
        targets &= targets &- 1_u64
        out_[n] = from | (to << 6) | (flags_of(p, kind, from, to) << 12)
        n &+= 1
      end
    end
    return n &- at
  end

  # The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
  def self.legal_moves(p : Position, out_ : Pointer(Int32)) : Int32
    return write_moves(p, out_, 0)
  end

  # How many legal moves there are, each promotion counted.
  def self.count_moves(p : Position) : Int32
    c = Context.new
    look(p, pointerof(c))
    n = 0
    own = men(p, p.side)
    pawns = men(p, p.side | PAWN) & ~c.pinned
    if p.en_passant == NO_SQUARE # the pawns that are not pinned, all at once
      white = p.side == WHITE
      empty = ~occupied(p)
      enemies = men(p, p.side ^ WHITE)
      last = white ? RANK_8 : RANK_1
      one = ahead(pawns, white) & empty
      two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty & c.evade
      up = ahead(pawns, white)
      left = (up >> 1) & ~FILE_H & enemies & c.evade
      right = (up << 1) & ~FILE_A & enemies & c.evade
      one &= c.evade
      n = one.popcount.to_i32! &+ two.popcount.to_i32! &+ left.popcount.to_i32! &+ right.popcount.to_i32!
      if ((one | left | right) & last) != 0_u64
        n &+= 3 &* ((one & last).popcount.to_i32! &+ (left & last).popcount.to_i32! &+ (right & last).popcount.to_i32!)
      end
      own &= ~pawns
    end
    while own != 0_u64
      from = own.trailing_zeros_count.to_i32!
      targets = targets_of(p, from, pointerof(c))
      own &= own &- 1_u64
      n &+= targets.popcount.to_i32!
      if (p.board[from].to_i32! & 7) == PAWN
        n &+= 3 &* (targets & (RANK_1 | RANK_8)).popcount.to_i32!
      end
    end
    return n
  end

  # How the side to move stands: PLAYING while it has a legal move.
  PLAYING    = 0
  STALEMATED = 1
  MATED      = 2

  def self.standing(p : Position) : Int32
    c = Context.new
    look(p, pointerof(c))
    us = p.side
    own = men(p, us)
    occ = occupied(p)
    if c.checks == 0 # out of check, any move of a man that is not pinned will do: no attack map needed
      free = ~c.pinned
      pawns = men(p, us | PAWN) & free
      if (ahead(pawns, us == WHITE) & ~occ) != 0_u64
        return PLAYING
      end
      w = men(p, us | KNIGHT) & free
      while w != 0_u64
        if (KNIGHT_FROM[w.trailing_zeros_count.to_i32!] & ~own) != 0_u64
          return PLAYING
        end
        w &= w &- 1_u64
      end
      w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free
      while w != 0_u64
        if (bishop_from(w.trailing_zeros_count.to_i32!, occ) & ~own) != 0_u64
          return PLAYING
        end
        w &= w &- 1_u64
      end
      w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free
      while w != 0_u64
        if (rook_from(w.trailing_zeros_count.to_i32!, occ) & ~own) != 0_u64
          return PLAYING
        end
        w &= w &- 1_u64
      end
    end
    if king_targets(p, pointerof(c)) != 0_u64
      return PLAYING
    end
    if c.checks == 2 && p.en_passant == NO_SQUARE
      return MATED
    end
    rest = own & ~stuck_pawns(p) & ~bit(c.king)
    while rest != 0_u64
      if targets_of(p, rest.trailing_zeros_count.to_i32!, pointerof(c)) != 0_u64
        return PLAYING
      end
      rest &= rest &- 1_u64
    end
    return c.checks > 0 ? MATED : STALEMATED
  end

  # ==== 6. Moves made and taken back ====

  # Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
  # unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
  @[AlwaysInline]
  def self.make(p : Position, move : Int32, promotion : Int32) : UInt64
    from = move & 63
    to = (move >> 6) & 63
    flags = move >> 12
    us = p.side
    them = us ^ WHITE
    man = p.board[from].to_i32!
    captured = 0
    castling = p.castling
    halfmove = p.halfmove
    en_passant = p.en_passant
    f = bit(from)
    t = bit(to)
    if (flags & FLAG_CASTLE) != 0
      rook = us | ROOK
      rank = from & 56
      king_to = rank | (to > from ? 6 : 2)
      rook_to = rank | (to > from ? 5 : 3)
      p.bb[man] ^= f ^ bit(king_to)
      p.bb[rook] ^= t ^ bit(rook_to)
      p.bb[us] ^= f ^ t ^ bit(king_to) ^ bit(rook_to)
      p.board[from] = 0_u8
      p.board[to] = 0_u8
      p.board[king_to] = man.to_u8!
      p.board[rook_to] = rook.to_u8!
      p.halfmove = halfmove &+ 1
    else
      captured = p.board[to].to_i32!
      if captured != 0
        p.bb[captured] ^= t
        p.bb[them] ^= t
      elsif (flags & FLAG_EN_PASSANT) != 0
        p.bb[them | PAWN] ^= bit(to ^ 8)
        p.bb[them] ^= bit(to ^ 8)
        p.board[to ^ 8] = 0_u8
      end
      now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man
      p.bb[man] ^= f
      p.bb[now] ^= t
      p.bb[us] ^= f | t
      p.board[from] = 0_u8
      p.board[to] = now.to_u8!
      p.halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove &+ 1
    end
    if castling != 0
      p.castling = castling & ~(p.rights_at[from].to_i32! | p.rights_at[to].to_i32!)
    end
    p.side = them
    p.en_passant = NO_SQUARE
    if (flags & FLAG_DOUBLE) != 0 && can_capture_en_passant(p, (from &+ to) >> 1)
      p.en_passant = (from &+ to) >> 1
    end
    return (move | (man << 16) | (captured << 20) | (castling << 24)).to_u64! | ((en_passant &+ 1).to_u64! << 28) | (halfmove.to_u64! << 35)
  end

  # Takes back a move, from what make returned.
  @[AlwaysInline]
  def self.unmake(p : Position, undo : UInt64) : Nil
    low = (undo & 0x000000000FFFFFFF_u64).to_i32!
    from = low & 63
    to = (low >> 6) & 63
    flags = (low >> 12) & 15
    man = (low >> 16) & 15
    captured = (low >> 20) & 15
    them = p.side
    us = them ^ WHITE
    f = bit(from)
    t = bit(to)
    if (flags & FLAG_CASTLE) != 0
      rook = us | ROOK
      rank = from & 56
      king_to = rank | (to > from ? 6 : 2)
      rook_to = rank | (to > from ? 5 : 3)
      p.bb[man] ^= f ^ bit(king_to)
      p.bb[rook] ^= t ^ bit(rook_to)
      p.bb[us] ^= f ^ t ^ bit(king_to) ^ bit(rook_to)
      p.board[king_to] = 0_u8
      p.board[rook_to] = 0_u8
      p.board[from] = man.to_u8!
      p.board[to] = rook.to_u8!
    else
      p.bb[p.board[to].to_i32!] ^= t
      p.bb[man] ^= f
      p.bb[us] ^= f | t
      p.board[from] = man.to_u8!
      p.board[to] = captured.to_u8!
      if captured != 0
        p.bb[captured] ^= t
        p.bb[them] ^= t
      elsif (flags & FLAG_EN_PASSANT) != 0
        p.bb[them | PAWN] ^= bit(to ^ 8)
        p.bb[them] ^= bit(to ^ 8)
        p.board[to ^ 8] = (them | PAWN).to_u8!
      end
    end
    p.side = us
    p.castling = (low >> 24) & 15
    p.en_passant = ((undo >> 28) & 0x7F_u64).to_i32! &- 1
    p.halfmove = (undo >> 35).to_i32!
  end

  # The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
  def self.lines_of(p : Position, depth : Int32, moves : Pointer(Int32), at : Int32) : UInt64
    if depth == 1
      return count_moves(p).to_u64!
    end
    n = write_moves(p, moves, at)
    lines = 0_u64
    at.upto(at &+ n &- 1) do |i|
      choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1
      0.upto(choices &- 1) do |c|
        undo = make(p, moves[i], PROMOTIONS[c].to_i32!)
        lines &+= lines_of(p, depth &- 1, moves, at &+ MAX_MOVES)
        unmake(p, undo)
      end
    end
    return lines
  end

  def self.perft(p : Position, depth : Int32) : UInt64
    if depth <= 0
      return 1_u64
    end
    moves = Pointer(Int32).malloc(MAX_MOVES &* depth)
    lines = lines_of(p, depth, moves, 0)
    return lines
  end

  # ==== 7. The code of a position, and sets of positions ====

  # The exact code of a position, four words: three bit planes of the kinds and one of the white men.
  # The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
  # and with Black to move the last word is turned over. Equal codes are equal positions.
  WORDS = 4
  @[AlwaysInline]
  def self.write_code(p : Position, out_ : Pointer(UInt64), at : Int32) : Nil
    b = p.bb
    pawns = b[1] | b[9]
    kings = b[2] | b[10]
    queens = b[3] | b[11]
    knights = b[4] | b[12]
    rooks = b[5] | b[13]
    bishops = b[6] | b[14]
    middle = kings | queens | bishops
    last = b[WHITE]
    if p.castling != 0
      0.upto(4 &- 1) do |i|
        if (p.castling.unsafe_shr(i) & 1) != 0
          middle |= bit(p.castling_rook[i].to_i32!)
        end
      end
    end
    if p.en_passant != NO_SQUARE
      last |= bit(p.en_passant)
    end
    out_[at] = pawns | queens | rooks
    out_[at &+ 1] = middle
    out_[at &+ 2] = knights | rooks | bishops
    out_[at &+ 3] = p.side == WHITE ? last : ~last
  end

  # A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
  # a new generation. A slot is generation << 16 | tag and the four words of the code.
  SLOT       = 5
  FIRST_BITS = 8

  class PositionSet
    property slots = Pointer(UInt64).null # 1 << bits slots, with room for 1 << room
    property spare = Pointer(UInt64).null # the table before the last growth, for the next one
    property bits = 0
    property room = 0
    property spare_room = 0
    property generation = 0
    property used = 0
  end

  def self.set_start(s : PositionSet) : Nil
    s.bits = FIRST_BITS
    s.room = FIRST_BITS
    s.generation = 1
    s.used = 0
    s.spare_room = 0
    s.slots = Pointer(UInt64).malloc(SLOT.unsafe_shl(FIRST_BITS))
    s.spare = Pointer(UInt64).malloc(SLOT)
  end

  def self.set_clear(s : PositionSet) : Nil
    while s.bits > FIRST_BITS && 40 &* s.used < 7.unsafe_shl(s.bits)
      s.bits &-= 1 # as large as the last search needed
    end
    if s.generation > 2147483392
      s.generation = 0
      0.upto(SLOT.unsafe_shl(s.room) &- 1) do |i|
        s.slots[i] = 0_u64
      end
      0.upto(SLOT.unsafe_shl(s.spare_room) &- 1) do |i|
        s.spare[i] = 0_u64
      end
    end
    s.generation &+= 1
    s.used = 0
  end

  # Where in a table of 1 << bits slots the search for a code begins.
  @[AlwaysInline]
  def self.code_hash(a : UInt64, b : UInt64, c : UInt64, d : UInt64, bits : Int32) : Int32
    mixed = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16))
    return (mixed &* 0x9E3779B97F4A7C15_u64).unsafe_shr(64 &- bits).to_i32!
  end

  # The slot of the code k[at..]: its own, or the free one where it goes.
  @[AlwaysInline]
  def self.set_find(s : PositionSet, k : Pointer(UInt64), at : Int32) : Int32
    a = k[at]
    b = k[at &+ 1]
    c = k[at &+ 2]
    d = k[at &+ 3]
    slot = code_hash(a, b, c, d, s.bits)
    last = 1.unsafe_shl(s.bits) &- 1
    i = SLOT &* slot
    while (s.slots[i] >> 16).to_i32! == s.generation && (s.slots[i &+ 1] != a || s.slots[i &+ 2] != b || s.slots[i &+ 3] != c || s.slots[i &+ 4] != d)
      slot = (slot &+ 1) & last
      i = SLOT &* slot
    end
    return i
  end

  # Twice the slots: the positions move into the other table, under a new generation.
  def self.set_grow(s : PositionSet) : Nil
    old = s.slots
    size = 1.unsafe_shl(s.bits)
    before = s.generation
    room = s.room
    s.bits &+= 1
    if s.spare_room < s.bits
      s.spare = Pointer(UInt64).malloc(SLOT.unsafe_shl(s.bits))
      s.spare_room = s.bits
    end
    s.slots = s.spare
    s.room = s.spare_room
    s.spare = old
    s.spare_room = room
    s.generation &+= 1
    0.step(to: SLOT &* size &- 1, by: 5) do |i|
      if (old[i] >> 16).to_i32! != before
        next
      end
      to = set_find(s, old, i &+ 1)
      s.slots[to] = (s.generation.to_u64! << 16) | (old[i] & 0x000000000000FFFF_u64)
      1.upto(SLOT &- 1) do |j|
        s.slots[to &+ j] = old[i &+ j]
      end
    end
  end

  # The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
  @[AlwaysInline]
  def self.set_put(s : PositionSet, k : Pointer(UInt64), at : Int32, tag : Int32) : Int32
    i = set_find(s, k, at)
    if (s.slots[i] >> 16).to_i32! == s.generation
      return (s.slots[i] & 0x000000000000FFFF_u64).to_i32!
    end
    s.slots[i] = (s.generation.to_u64! << 16) | tag.to_u64!
    0.upto(WORDS &- 1) do |j|
      s.slots[i &+ 1 &+ j] = k[at &+ j]
    end
    s.used &+= 1
    if 10 &* s.used > 7.unsafe_shl(s.bits)
      set_grow(s)
    end
    return -1
  end

  # A new tag for a code of the set.
  @[AlwaysInline]
  def self.set_tag(s : PositionSet, k : Pointer(UInt64), at : Int32, tag : Int32) : Nil
    i = set_find(s, k, at)
    s.slots[i] = (s.generation.to_u64! << 16) | tag.to_u64!
  end

  # ==== 8. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  ASK_WHITE = 1
  ASK_BLACK = 2
  ASK_BOTH  = 3
  @[AlwaysInline]
  def self.ask_bit(colour : Int32) : Int32
    return colour == WHITE ? ASK_WHITE : ASK_BLACK
  end

  # The material test: has the mater of `flagged` too little material to mate at all?
  def self.material_test(p : Position, flagged : Int32) : Bool
    mater = flagged ^ WHITE
    if (men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0_u64
      return false
    end
    knights = men(p, mater | KNIGHT)
    bishops = men(p, mater | BISHOP)
    if (knights | bishops) == 0_u64
      return men(p, mater | PAWN) == 0_u64
    end
    if (men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0_u64
      return false
    end
    own_knights = men(p, flagged | KNIGHT)
    own_bishops = men(p, flagged | BISHOP)
    if knights != 0_u64
      return bishops == 0_u64 && !several(knights) && (own_knights | own_bishops | men(p, flagged | ROOK)) == 0_u64
    end
    dark = (bishops & DARK_SQUARES) != 0_u64
    light = (bishops & ~DARK_SQUARES) != 0_u64
    if dark && light
      return false
    end
    return (own_knights | (own_bishops & (dark ? ~DARK_SQUARES : DARK_SQUARES))) == 0_u64
  end

  # The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  # bitboards, the side to move and the en passant square; it plays no move.

  # What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  # squares where its king's second flight rule does not count (its twin bishops may stand there).
  struct Census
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
  struct Reach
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
  def self.fill_north(g : UInt64, p : UInt64) : UInt64
    a = g | (p & (g << 8))
    q = p & (p << 8)
    b = a | (q & (a << 16))
    r = q & (q << 16)
    return b | (r & (b << 32))
  end

  @[AlwaysInline]
  def self.fill_south(g : UInt64, p : UInt64) : UInt64
    a = g | (p & (g >> 8))
    q = p & (p >> 8)
    b = a | (q & (a >> 16))
    r = q & (q >> 16)
    return b | (r & (b >> 32))
  end

  # The squares a man of either side can take on: its king's reach, and on along the pawns' files.
  @[AlwaysInline]
  def self.takes_south(t : UInt64, wall : UInt64) : UInt64
    return t | south(fill_south(t & ~wall, ~wall))
  end

  @[AlwaysInline]
  def self.takes_north(t : UInt64, wall : UInt64) : UInt64
    return t | north(fill_north(t & ~wall, ~wall))
  end

  # Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  # at most one; the king squares where it may not be used.
  @[AlwaysInline]
  def self.twin_squares(b : UInt64) : UInt64
    dark = b & DARK_SQUARES
    light = b & ~DARK_SQUARES
    return (several(dark) ? ~DARK_SQUARES : 0_u64) | (several(light) ? DARK_SQUARES : 0_u64)
  end

  @[AlwaysInline]
  def self.take_census(b : Pointer(UInt64), c : Pointer(Census)) : Nil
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
  def self.net_catches(hits : UInt64, king : UInt64, bishops : UInt64, cone : UInt64, mater : UInt64, boxed : UInt64, twins : UInt64) : Bool
    free = ~(cone | boxed | zone(mater) | hits)
    spare = free & ~bishops
    two = (north(free) | south(free)) & sideways(free) & ~twins
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0_u64
  end

  # Of the sides in ask, those whose king the net can catch.
  @[AlwaysInline]
  def self.net_leaks_to(c : Pointer(Census), s : Pointer(Reach), ask : Int32) : Int32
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
  def self.pawns_break(w_cone : UInt64, b_cone : UInt64) : Bool
    return ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0_u64
  end

  # One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  def self.lock_level(c : Pointer(Census), out_ : Pointer(Reach)) : Bool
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
  def self.lock_census(c : Pointer(Census), ask : Int32) : Int32
    if (c.value.w_twin | c.value.b_twin) != 0_u64
      return 0
    end
    s = Reach.new
    if !lock_level(c, pointerof(s))
      return 0
    end
    return ask & ~net_leaks_to(c, pointerof(s), ask)
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  def self.lock_board(b : Pointer(UInt64), ask : Int32) : Int32
    pieces = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN] | b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    if pieces != 0_u64
      return 0
    end
    c = Census.new
    take_census(b, pointerof(c))
    return lock_census(pointerof(c), ask)
  end

  def self.lock_test(p : Position, ask : Int32) : Int32
    return p.en_passant != NO_SQUARE ? 0 : lock_board(p.bb, ask)
  end

  # Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
  # detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
  TEST_MATERIAL = 1
  TEST_LOCK     = 2
  TEST_BOTH     = 3

  # Of the sides in ask, those the static tests in `tests` prove.
  def self.static_tests(p : Position, ask : Int32, tests : Int32) : Int32
    proven = 0
    if (tests & TEST_MATERIAL) != 0
      if (ask & ASK_WHITE) != 0 && material_test(p, WHITE)
        proven |= ASK_WHITE
      end
      if (ask & ASK_BLACK) != 0 && material_test(p, BLACK)
        proven |= ASK_BLACK
      end
    end
    if (tests & TEST_LOCK) != 0 && (ask & ~proven) != 0
      proven |= lock_test(p, ask & ~proven)
    end
    return proven
  end

  # Is the side to move in a pawn's check?
  @[AlwaysInline]
  def self.pawn_check(p : Position) : Bool
    return (pawn_hits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0_u64
  end

  # ==== 11. The searches ====

  # The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  # to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  # met before, and where the static tests prove the side.
  DOMINO_PLIES =  3
  DOMINO_MOVES = 10

  # What a proof rests on, or why there is none.
  MATERIAL     = 0
  LOCK         = 1
  DOMINO       = 2
  STUCK        = 3
  DEEP         = 4
  RULES        = 5
  MATE         = 6
  HORIZON      = 7
  BUDGET       = 8
  NOTHING      = 9
  REASON_NAMES = [
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", "",
  ]

  # The memory of the searches; one is enough for any number of them, one after another.
  class Search
    getter position = Position.new
    getter code = Pointer(UInt64).malloc(4) # of the position a search stands at
    getter seen = PositionSet.new
    property flagged = 0 # one side: the search's budget left and why it failed
    property budget = 0
    property failure = 0
    getter budgets = Pointer(Int32).malloc(2) # both sides at once: the same for each, and the sides whose search failed
    getter failures = Pointer(Int32).malloc(2)
    property dead = 0
    property moves = 0 # the moves played for the last answer
  end

  # The static tests that a move can change, asked after it while no en passant square stands.
  @[AlwaysInline]
  def self.tests_after(p : Position, checked : Bool, kind : Int32, to : Int32, flags : Int32) : Int32
    capture = (p.board[to].to_i32! != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0
    tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0
    if capture || kind == PAWN || p.en_passant != NO_SQUARE || checked
      tests |= TEST_LOCK
    end
    return tests
  end

  def self.fails(s : Search, why : Int32) : Bool
    s.failure = why
    return false
  end

  def self.domino(s : Search, depth : Int32, tests : Int32) : Bool
    p = s.position
    write_code(p, s.code, 0)
    if set_put(s.seen, s.code, 0, 0) >= 0
      return true # met before: looked at there
    end
    if tests != 0 && static_tests(p, ask_bit(s.flagged), tests) != 0
      return true
    end
    if depth == 0
      stands = standing(p)
      if stands == PLAYING
        return fails(s, HORIZON)
      end
      return stands == MATED && p.side == s.flagged ? fails(s, MATE) : true
    end
    c = Context.new
    look(p, pointerof(c))
    checked = c.checks > 0 && pawn_check(p)
    any = false
    own = men(p, p.side) & ~stuck_pawns(p)
    while own != 0_u64
      from = own.trailing_zeros_count.to_i32!
      kind = p.board[from].to_i32! & 7
      targets = targets_of(p, from, pointerof(c))
      own &= own &- 1_u64
      if targets != 0_u64
        any = true
      end
      while targets != 0_u64
        to = targets.trailing_zeros_count.to_i32!
        flags = flags_of(p, kind, from, to)
        choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1
        next_ = tests_after(p, checked, kind, to, flags)
        targets &= targets &- 1_u64
        0.upto(choices &- 1) do |i|
          if s.budget <= 0
            return fails(s, BUDGET)
          end
          s.budget &-= 1
          undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i].to_i32!)
          ok = domino(s, depth &- 1, p.en_passant == NO_SQUARE ? next_ : 0)
          unmake(p, undo)
          if !ok
            return false
          end
        end
      end
    end
    return !any && p.side == s.flagged && c.checks > 0 ? fails(s, MATE) : true
  end

  # The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
  # stands as before when it is done.
  def self.run(s : Search, flagged : Int32, plies : Int32, budget : Int32) : Bool
    set_clear(s.seen)
    s.flagged = flagged
    s.budget = budget
    s.failure = NOTHING
    return domino(s, plies, 0)
  end

  # Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
  # keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
  def self.fail_both(s : Search, sides : Int32, why : Int32) : Nil
    m = sides & ~s.dead
    if (m & ASK_WHITE) != 0
      s.failures[0] = why
    end
    if (m & ASK_BLACK) != 0
      s.failures[1] = why
    end
    s.dead |= m
  end

  # One more move for the sides in live: those that can pay for it.
  @[AlwaysInline]
  def self.pay(s : Search, live : Int32) : Int32
    spent = 0
    0.upto(2 &- 1) do |i|
      if (live.unsafe_shr(i) & 1) == 0
        next
      end
      if s.budgets[i] <= 0
        spent |= 1.unsafe_shl(i)
      else
        s.budgets[i] &-= 1
      end
    end
    if spent != 0
      fail_both(s, spent, BUDGET)
    end
    return live & ~spent
  end

  def self.domino_both(s : Search, depth : Int32, live : Int32, tests : Int32) : Nil
    p = s.position
    write_code(p, s.code, 0)
    met = set_put(s.seen, s.code, 0, live)
    if met >= 0
      live &= ~met
      if live == 0
        return
      end
      set_tag(s.seen, s.code, 0, met | live)
    end
    if tests != 0
      live &= ~static_tests(p, live, tests)
    end
    if live == 0
      return
    end
    mated = ask_bit(p.side)
    if depth == 0
      stands = standing(p)
      if stands == PLAYING
        fail_both(s, live, HORIZON)
      elsif stands == MATED
        fail_both(s, live & mated, MATE)
      end
      return
    end
    c = Context.new
    look(p, pointerof(c))
    checked = c.checks > 0 && pawn_check(p)
    any = false
    own = men(p, p.side) & ~stuck_pawns(p)
    while own != 0_u64
      from = own.trailing_zeros_count.to_i32!
      kind = p.board[from].to_i32! & 7
      targets = targets_of(p, from, pointerof(c))
      own &= own &- 1_u64
      if targets != 0_u64
        any = true
      end
      while targets != 0_u64
        to = targets.trailing_zeros_count.to_i32!
        flags = flags_of(p, kind, from, to)
        choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1
        next_ = tests_after(p, checked, kind, to, flags)
        targets &= targets &- 1_u64
        0.upto(choices &- 1) do |i|
          live = pay(s, live)
          if live == 0
            return
          end
          undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i].to_i32!)
          domino_both(s, depth &- 1, live, p.en_passant == NO_SQUARE ? next_ : 0)
          unmake(p, undo)
          live &= ~s.dead
          if live == 0
            return
          end
        end
      end
    end
    if !any && c.checks > 0
      fail_both(s, live & mated, MATE)
    end
  end

  # Of the sides in ask, those the searches from p prove.
  def self.run_both(s : Search, p : Position, ask : Int32, plies : Int32, budget : Int32) : Int32
    copy_position(s.position, p)
    if ask == ASK_WHITE || ask == ASK_BLACK
      proven = run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget)
      s.failures[ask >> 1] = s.failure
      return proven ? ask : 0
    end
    set_clear(s.seen)
    s.budgets[0] = budget
    s.budgets[1] = budget
    s.failures[0] = NOTHING
    s.failures[1] = NOTHING
    s.dead = 0
    domino_both(s, plies, ask, 0)
    return ask & ~s.dead
  end

  # ==== 12. The ladder ====

  # An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
  struct Proof
    property proven = false
    property reason = 0
    property moves = 0
  end

  def self.answer(s : Search, proven : Bool, reason : Int32) : Proof
    a = Proof.new
    a.proven = proven
    a.reason = reason
    a.moves = s.moves
    return a
  end

  # Can White (white = true) or Black never be mated from p, whatever legal moves are played?
  def self.cannot_be_mated(s : Search, p : Position, white : Bool) : Proof
    flagged = white ? WHITE : BLACK
    s.moves = 0
    if material_test(p, flagged)
      return answer(s, true, MATERIAL)
    end
    if lock_test(p, ask_bit(flagged)) != 0
      return answer(s, true, LOCK)
    end
    copy_position(s.position, p)
    proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES &- s.budget
    if proven
      return answer(s, true, DOMINO)
    end
    return answer(s, false, s.failure)
  end

  # ==== 13. Reading a FEN ====

  # Why a FEN is refused; 0: it is read.
  READ              = 0
  SYNTAX            = 1
  KINGS             = 2
  PAWN_RANK         = 3
  OPPONENT_IN_CHECK = 4
  PAWNS             = 5
  PIECES            = 6
  PROMOTED          = 7
  CAPTURES          = 8
  CHECKS            = 9
  private FEN_ERRORS        = [
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks",
  ]

  # Puts a man (or 0) on a square and returns the one that was there.
  def self.put(p : Position, sq : Int32, man : Int32) : Int32
    before = p.board[sq].to_i32!
    if before != 0
      p.bb[before] ^= bit(sq)
      p.bb[before & WHITE] ^= bit(sq)
    end
    if man != 0
      p.bb[man] |= bit(sq)
      p.bb[man & WHITE] |= bit(sq)
    end
    p.board[sq] = man.to_u8!
    return before
  end

  # Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
  # pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
  # side has lost men.
  @[AlwaysInline]
  def self.beyond(n : Int32, start : Int32) : Int32
    return n > start ? n &- start : 0
  end

  def self.material_problem(p : Position) : Int32
    0.upto(2 &- 1) do |i|
      us = i == 0 ? WHITE : BLACK
      pawns = men(p, us | PAWN).popcount.to_i32!
      bishops = men(p, us | BISHOP)
      extra = beyond(men(p, us | QUEEN).popcount.to_i32!, 1) &+ beyond(men(p, us | ROOK).popcount.to_i32!, 2) &+ beyond(men(p, us | KNIGHT).popcount.to_i32!, 2) &+ beyond((bishops & DARK_SQUARES).popcount.to_i32!, 1) &+ beyond((bishops & ~DARK_SQUARES).popcount.to_i32!, 1)
      if pawns > 8
        return PAWNS
      end
      if men(p, us).popcount.to_i32! > 16
        return PIECES
      end
      if extra > 8 &- pawns
        return PROMOTED
      end
    end
    fewest_room = uninitialized Int32[9] # [j]: the fewest file changes for the pawns so far, from the first j starting files
    fewest = fewest_room.to_unsafe
    0.upto(2 &- 1) do |i|
      us = i == 0 ? WHITE : BLACK
      pawns = men(p, us | PAWN)
      pawn_file = FILE_A
      if (north(fill_north(pawns, ALL)) & pawns) == 0_u64
        next # no two on one file: each may have stayed on its own
      end
      0.upto(9 &- 1) do |j|
        fewest[j] = 0
      end
      0.upto(8 &- 1) do |file|
        n = (pawns & pawn_file).popcount.to_i32!
        pawn_file = pawn_file << 1
        0.upto(n &- 1) do |_|
          left = fewest[0]
          fewest[0] = 99
          1.upto(9 &- 1) do |j|
            away = file > j &- 1 ? file &- (j &- 1) : j &- 1 &- file
            here = left &+ away
            left = fewest[j]
            fewest[j] = here < fewest[j &- 1] ? here : fewest[j &- 1]
          end
        end
      end
      if fewest[8] > 16 &- men(p, us ^ WHITE).popcount.to_i32!
        return CAPTURES
      end
    end
    return READ
  end

  # The men that check the king on `king`, of colour by.
  def self.checkers(p : Position, king : Int32, by : Int32) : UInt64
    occ = occupied(p)
    queens = men(p, by | QUEEN)
    return ((by == WHITE ? BLACK_PAWN_FROM[king] : WHITE_PAWN_FROM[king]) & men(p, by | PAWN)) | (KNIGHT_FROM[king] & men(p, by | KNIGHT)) | (rook_from(king, occ) & (men(p, by | ROOK) | queens)) | (bishop_from(king, occ) & (men(p, by | BISHOP) | queens))
  end

  # Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
  def self.safe_with(p : Position, a : Int32, man_a : Int32, b : Int32, man_b : Int32, c : Int32, man_c : Int32) : Bool
    old_a = put(p, a, man_a)
    old_b = put(p, b, man_b)
    old_c = c >= 0 ? put(p, c, man_c) : 0
    safe = !in_check(p)
    if c >= 0
      put(p, c, old_c)
    end
    put(p, b, old_b)
    put(p, a, old_a)
    return safe
  end

  # Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
  def self.answers_all(king : Int32, checking : UInt64, s : Int32, filled : UInt64) : Bool
    rest = checking & ~bit(s)
    while rest != 0_u64
      if (BETWEEN[(king << 6) | rest.trailing_zeros_count.to_i32!] & filled) == 0_u64
        return false
      end
      rest &= rest &- 1_u64
    end
    return true
  end

  # Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
  # back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
  # the halfmove clock running.
  def self.check_explained(p : Position, en_passant : Int32, quiet : Bool) : Bool
    side = p.side
    mover = side ^ WHITE
    king = king_square(p, side)
    white = mover == WHITE
    up = white ? 8 : -8
    first = white ? 0 : 7
    if en_passant != NO_SQUARE
      return safe_with(p, en_passant &- up, mover | PAWN, en_passant &+ up, 0, -1, 0)
    end
    checking = checkers(p, king, mover)
    all = men(p, mover)
    empty = ~occupied(p)
    # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    # pawn that promoted: each only if one is missing
    missing = men(p, side).popcount.to_i32! < 16
    passant = missing && men(p, side | PAWN).popcount.to_i32! < 8
    promoted = men(p, mover | PAWN).popcount.to_i32! < 8
    taken = missing && !quiet ? side | KNIGHT : 0
    while all != 0_u64
      s = all.trailing_zeros_count.to_i32!
      man = p.board[s].to_i32!
      kind = man & 7
      file = s & 7
      rank = white ? s >> 3 : 7 &- (s >> 3)
      one = s &- up
      all &= all &- 1_u64
      if !quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7) # a pawn's advance or capture
        free = (empty & bit(one)) != 0_u64
        if free && answers_all(king, checking, s, bit(one)) && safe_with(p, one, mover | PAWN, s, 0, -1, 0)
          return true
        end
        if free && kind == PAWN && rank == 3 && (empty & bit(one &- up)) != 0_u64 && answers_all(king, checking, s, bit(one &- up)) && safe_with(p, one &- up, mover | PAWN, s, 0, -1, 0)
          return true
        end
        -1.step(to: 1, by: 2) do |side_step|
          x = one &+ side_step
          if file &+ side_step < 0 || file &+ side_step > 7 || (empty & bit(x)) == 0_u64
            next
          end
          if taken != 0 && answers_all(king, checking, s, bit(x)) && safe_with(p, x, mover | PAWN, s, taken, -1, 0)
            return true
          end
          if kind == PAWN && passant && rank == 5 && free && answers_all(king, checking, s, bit(x) | bit(one)) && safe_with(p, x, mover | PAWN, s, 0, one, side | PAWN)
            return true
          end
        end
      end
      if kind == PAWN
        next
      end
      from = KING_FROM[s] # a piece's move
      if kind == KNIGHT
        from = KNIGHT_FROM[s]
      end
      if kind == BISHOP
        from = bishop_from(s, occupied(p))
      end
      if kind == ROOK
        from = rook_from(s, occupied(p))
      end
      if kind == QUEEN
        from = rook_from(s, occupied(p)) | bishop_from(s, occupied(p))
      end
      from &= empty
      while from != 0_u64
        x = from.trailing_zeros_count.to_i32!
        from &= from &- 1_u64
        if answers_all(king, checking, s, bit(x)) && safe_with(p, x, man, s, taken, -1, 0)
          return true
        end
      end
      if kind == KING && rank == 0 && (file == 2 || file == 6) # castling, from any two files
        rook = file == 6 ? s &- 1 : s &+ 1
        if p.board[rook].to_i32! != (mover | ROOK)
          next
        end
        1.upto(7 &- 1) do |king_file|
          0.upto(8 &- 1) do |rook_file|
            a = 8 &* first &+ king_file
            b = 8 &* first &+ rook_file
            if rook_file == king_file || (file == 6) != (rook_file > king_file)
              next
            end
            if ((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0_u64
              next
            end
            if !answers_all(king, checking, rook, bit(a) | bit(b))
              next
            end
            put(p, s, 0)
            put(p, rook, 0)
            put(p, a, man)
            put(p, b, mover | ROOK)
            safe = !in_check(p)
            put(p, a, 0)
            put(p, b, 0)
            put(p, s, man)
            put(p, rook, mover | ROOK)
            if safe
              return true
            end
          end
        end
      end
    end
    return false
  end

  # A letter of a FEN: the man it stands for, or 0.
  def self.man_of(letter : Int32) : Int32
    small = letter | 32
    colour = letter == small ? BLACK : WHITE
    if small == 112
      return colour | PAWN
    end
    if small == 110
      return colour | KNIGHT
    end
    if small == 98
      return colour | BISHOP
    end
    if small == 114
      return colour | ROOK
    end
    if small == 113
      return colour | QUEEN
    end
    if small == 107
      return colour | KING
    end
    return 0
  end

  # The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
  # board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
  # have given: both colours start alike.
  def self.read_castling(p : Position, text : Pointer(UInt8), from : Int32, to : Int32) : Nil
    king_file = -1
    rook_files_room = uninitialized Int32[2]
    rook_files = rook_files_room.to_unsafe
    rook_files[0] = -1
    rook_files[1] = -1
    p.castling = 0
    from.upto(to &- 1) do |i|
      letter = text[i].to_i32! | 32
      white = letter != text[i].to_i32!
      us = white ? WHITE : BLACK
      first = white ? 0 : 56
      king = king_square(p, us) &- first
      file = -1
      if text[i].to_i32! == 45 || king < 0 || king > 7
        next
      end
      rooks = men(p, us | ROOK)
      if letter == 107
        (king &+ 1).upto(8 &- 1) do |f|
          if (rooks & bit(first &+ f)) != 0_u64
            file = f
          end
        end
      elsif letter == 113
        (king &- 1).downto(0) do |f|
          if (rooks & bit(first &+ f)) != 0_u64
            file = f
          end
        end
      elsif letter >= 97 && letter <= 104 && (rooks & bit(first &+ letter &- 97)) != 0_u64
        file = letter &- 97
      end
      if file < 0
        next
      end
      wing = file > king ? 0 : 1
      if (king_file >= 0 && king_file != king) || (rook_files[wing] >= 0 && rook_files[wing] != file)
        next
      end
      king_file = king
      rook_files[wing] = file
      right = (white ? 0 : 2) &+ wing
      p.castling |= 1.unsafe_shl(right)
      p.castling_rook[right] = (first &+ file).to_u8!
    end
    0.upto(64 &- 1) do |sq|
      p.rights_at[sq] = 0_u8
    end
    if king_file >= 0
      p.rights_at[king_file] = 3_u8
      p.rights_at[56 &+ king_file] = 12_u8
    end
    0.upto(2 &- 1) do |wing|
      if rook_files[wing] < 0
        next
      end
      p.rights_at[rook_files[wing]] = 1.unsafe_shl(wing).to_u8!
      p.rights_at[56 &+ rook_files[wing]] = 4.unsafe_shl(wing).to_u8!
    end
  end

  # A number, at most 9999, or -1 when something else than a digit is in it.
  def self.read_number(text : Pointer(UInt8), from : Int32, to : Int32) : Int32
    n = 0
    if to == from &+ 1 && text[from].to_i32! == 45
      return 0
    end
    from.upto(to &- 1) do |i|
      if text[i].to_i32! < 48 || text[i].to_i32! > 57
        return -1
      end
      n = 10 &* n &+ (text[i].to_i32! &- 48)
      if n > 9999
        n = 9999
      end
    end
    return n
  end

  def self.castling_letter(letter : Int32) : Bool
    small = letter | 32
    return (small >= 97 && small <= 104) || small == 107 || small == 113
  end

  # Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
  def self.read_fen_bytes(p : Position, text : Pointer(UInt8), n : Int32, strict : Bool) : Int32
    start_room = uninitialized Int32[6]
    start = start_room.to_unsafe
    end__room = uninitialized Int32[6]
    end_ = end__room.to_unsafe
    fields = 0
    i = 0
    build_tables()
    0.upto(6 &- 1) do |f| # the fields; those after the side to move may be missing
      start[f] = 0
      end_[f] = 0
    end
    while i < n && fields < 6
      while i < n && (text[i].to_i32! == 32 || (text[i].to_i32! >= 9 && text[i].to_i32! <= 13))
        i &+= 1
      end
      if i == n
        break
      end
      start[fields] = i
      while i < n && text[i].to_i32! != 32 && (text[i].to_i32! < 9 || text[i].to_i32! > 13)
        i &+= 1
      end
      end_[fields] = i
      fields &+= 1
    end
    if fields < 2
      return SYNTAX
    end
    # the board
    0.upto(16 &- 1) do |k|
      p.bb[k] = 0_u64
    end
    0.upto(64 &- 1) do |sq|
      p.board[sq] = 0_u8
    end
    rank = 7
    file = 0
    (start[0]).upto(end_[0] &- 1) do |k|
      letter = text[k].to_i32!
      if letter == 47
        if file != 8 || rank == 0
          return SYNTAX
        end
        rank &-= 1
        file = 0
      elsif letter >= 49 && letter <= 56
        file &+= letter &- 48
      else
        man = man_of(letter)
        if man == 0 || file > 7
          return SYNTAX
        end
        put(p, 8 &* rank &+ file, man)
        file &+= 1
      end
    end
    if file != 8 || rank != 0
      return SYNTAX
    end
    # the other fields
    if end_[1] &- start[1] != 1 || (text[start[1]].to_i32! != 119 && text[start[1]].to_i32! != 98)
      return SYNTAX
    end
    white = text[start[1]].to_i32! == 119
    rights = end_[2] &- start[2] > 1 || (fields > 2 && text[start[2]].to_i32! != 45)
    if rights
      (start[2]).upto(end_[2] &- 1) do |k|
        if !castling_letter(text[k].to_i32!)
          return SYNTAX
        end
      end
    end
    square = NO_SQUARE
    if end_[3] &- start[3] == 2
      f = text[start[3]].to_i32! &- 97
      r = text[start[3] &+ 1].to_i32! &- 49
      if !on_board(f, r)
        return SYNTAX
      end
      square = 8 &* r &+ f
    elsif fields > 3 && (end_[3] &- start[3] != 1 || text[start[3]].to_i32! != 45)
      return SYNTAX
    end
    p.side = white ? WHITE : BLACK
    p.en_passant = NO_SQUARE
    p.halfmove = read_number(text, start[4], end_[4])
    if p.halfmove < 0 || read_number(text, start[5], end_[5]) < 0
      return SYNTAX
    end
    if men(p, WHITE | KING).popcount.to_i32! != 1 || men(p, BLACK | KING).popcount.to_i32! != 1
      return KINGS
    end
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0_u64
      return PAWN_RANK
    end
    read_castling(p, text, start[2], end_[2])
    # the en passant square stands only behind a pawn that has just advanced two squares
    up = white ? 8 : -8
    if square != NO_SQUARE
      stands = (square >> 3) == (white ? 5 : 2) && p.halfmove == 0 && p.board[square].to_i32! == 0
      if !stands || p.board[square &+ up].to_i32! != 0 || p.board[square &- up].to_i32! != ((p.side ^ WHITE) | PAWN)
        square = NO_SQUARE
      end
    end
    if attacked_by(p, king_square(p, p.side ^ WHITE), p.side, occupied(p))
      return OPPONENT_IN_CHECK
    end
    if strict
      problem = material_problem(p)
      if problem != READ
        return problem
      end
      if square != NO_SQUARE && !check_explained(p, square, false)
        square = NO_SQUARE
      end
      if square == NO_SQUARE && in_check(p) && (p.halfmove == 0 || !check_explained(p, NO_SQUARE, true))
        if !check_explained(p, NO_SQUARE, false)
          return CHECKS
        end
        p.halfmove = 0 # only a capture or a pawn move gives this check: the clock starts again
      end
    end
    if square != NO_SQUARE && can_capture_en_passant(p, square)
      p.en_passant = square
    end
    return READ
  end

  # ==== 14. A game ====

  # How a game stands.
  ONGOING              =  0
  WHITE_MATES          =  1
  BLACK_MATES          =  2
  STALEMATE            =  3
  SEVENTY_FIVE_MOVES   =  4
  FIVEFOLD             =  5
  DEAD_POSITION        =  6
  WHITE_ON_TIME        =  7
  BLACK_ON_TIME        =  8
  WHITE_BY_RESIGNATION =  9
  BLACK_BY_RESIGNATION = 10
  DRAW_ON_TIME         = 11
  DRAW_ON_RESIGNATION  = 12
  FIFTY_MOVES          = 13
  THREEFOLD            = 14
  RESULT_NAMES         = [
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition",
  ]
  MAX_HISTORY = 160

  # A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  class Game
    getter position = Position.new
    property result = 0        # ONGOING until the game ends
    property ply = 0           # plies played
    property repetitions = 0   # how many times the position has occurred
    property white_down_at = 0 # the ply at which each side was proven unable to mate, or -1
    property black_down_at = 0
    property fifty_moves = false # the rules it ends at by itself
    property threefold = false
    getter history = Pointer(UInt64).malloc(640) # the codes of the positions since the last capture or pawn move
    property length = 0
    property passant_before = false # of the position before: did an en passant capture stand, a pawn's check?
    property check_before = false
    getter search = Mateless.new_search
  end

  @[AlwaysInline]
  def self.same_code(k : Pointer(UInt64), i : Int32, j : Int32) : Bool
    return k[i] == k[j] && k[i &+ 1] == k[j &+ 1] && k[i &+ 2] == k[j &+ 2] && k[i &+ 3] == k[j &+ 3]
  end

  # Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
  def self.lower_flags(g : Game, tests : Int32) : Nil
    p = g.position
    s = g.search
    ask = (g.black_down_at < 0 ? ASK_WHITE : 0) | (g.white_down_at < 0 ? ASK_BLACK : 0)
    if ask == 0
      return
    end
    proven = tests != 0 ? static_tests(p, ask, tests) : 0
    if (ask & ~proven) != 0
      open = ask & ~proven
      proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
    end
    if (proven & ASK_BLACK) != 0
      g.white_down_at = g.ply
    end
    if (proven & ASK_WHITE) != 0
      g.black_down_at = g.ply
    end
  end

  # How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
  def self.judge(g : Game, tests : Int32) : Nil
    p = g.position
    stands = standing(p)
    if stands != PLAYING
      g.result = stands == STALEMATED ? STALEMATE : p.side == WHITE ? BLACK_MATES : WHITE_MATES
      return
    end
    lower_flags(g, tests)
    if p.halfmove >= (g.fifty_moves ? 100 : 150)
      g.result = g.fifty_moves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES
    elsif g.repetitions >= (g.threefold ? 3 : 5)
      g.result = g.threefold ? THREEFOLD : FIVEFOLD
    elsif g.white_down_at >= 0 && g.black_down_at >= 0
      g.result = DEAD_POSITION
    end
    g.passant_before = p.en_passant != NO_SQUARE
    g.check_before = pawn_check(p)
  end

  def self.game_open(g : Game, p : Position, fifty_moves : Bool, threefold : Bool) : Nil
    copy_position(g.position, p)
    g.result = ONGOING
    g.ply = 0
    g.repetitions = 1
    g.white_down_at = -1
    g.black_down_at = -1
    g.fifty_moves = fifty_moves
    g.threefold = threefold
    g.length = 1
    write_code(p, g.history, 0)
    judge(g, TEST_BOTH)
  end

  # Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
  # false when it is not legal or the game is over.
  def self.game_play(g : Game, from : Int32, to : Int32, promotion : Int32) : Bool
    p = g.position
    if g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63
      return false
    end
    if (men(p, p.side) & bit(from)) == 0_u64
      return false
    end
    c = Context.new
    look(p, pointerof(c))
    if (targets_of(p, from, pointerof(c)) & bit(to)) == 0_u64
      return false
    end
    flags = flags_of(p, p.board[from].to_i32! & 7, from, to)
    promotes = (flags & FLAG_PROMOTION) != 0
    if promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)
      return false
    end
    make(p, from | (to << 6) | (flags << 12), promotion)
    g.ply &+= 1
    # a position before a capture or a pawn move can never come back
    if p.halfmove == 0
      g.length = 0
    end
    if g.length == MAX_HISTORY
      WORDS.upto(MAX_HISTORY &* WORDS &- 1) do |i|
        g.history[i &- WORDS] = g.history[i]
      end
      g.length &-= 1
    end
    now = WORDS &* g.length
    write_code(p, g.history, now)
    g.length &+= 1
    g.repetitions = 1
    (now &- 2 &* WORDS).step(to: 0, by: -8) do |i|
      if same_code(g.history, i, now)
        g.repetitions &+= 1
      end
    end
    tests = p.halfmove == 0 ? TEST_BOTH : g.passant_before || g.check_before ? TEST_LOCK : 0
    judge(g, p.en_passant != NO_SQUARE ? 0 : tests)
    return true
  end

  # May the player to move claim a draw (the 50-move rule or threefold repetition)?
  def self.game_can_claim(g : Game) : Bool
    return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3)
  end

  # The result if the flag of White (white = true) or Black falls now, or that side resigns.
  def self.game_verdict(g : Game, white : Bool, resigns : Bool) : Int32
    if g.result != ONGOING
      return g.result
    end
    if (white ? g.black_down_at : g.white_down_at) >= 0
      return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME
    end
    if white
      return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME
    end
    return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME
  end

  # ==== 15. The rest of the interface ====

  # Why a FEN is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or "checks"
  # (the last five only when strict).
  class FenError < Exception
  end

  # Reads a FEN, or raises a FenError.
  def self.read_fen(fen : String, strict = true) : Position
    p = Position.new
    why = read_fen_bytes(p, fen.to_unsafe, fen.bytesize, strict)
    raise FenError.new(FEN_ERRORS[why]) if why != READ
    p
  end

  # The memory of the searches: one for each fiber or thread, for any number of questions.
  def self.new_search : Search
    s = Search.new
    set_start(s.seen)
    s
  end

  # Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  def self.new_game(p : Position, fifty_moves = false, threefold = false) : Game
    g = Game.new
    game_open(g, p, fifty_moves, threefold)
    g
  end
end
