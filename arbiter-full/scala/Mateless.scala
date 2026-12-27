// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A Long is a set of squares, bit 0 = a1.
object Mateless {

  // ==== 1. Pieces, colours, squares ====

  // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  final val BLACK = 0
  final val WHITE = 8
  final val PAWN = 1
  final val KING = 2
  final val QUEEN = 3
  final val KNIGHT = 4
  final val ROOK = 5
  final val BISHOP = 6
  final val NO_SQUARE = -1
  final val MAX_MOVES = 256

  // A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
  final val FLAG_CASTLE = 1
  final val FLAG_EN_PASSANT = 2
  final val FLAG_DOUBLE = 4
  final val FLAG_PROMOTION = 8
  private val PROMOTIONS: Array[Byte] = Array(
    QUEEN, ROOK, BISHOP, KNIGHT
  )

  // ==== 2. Bitboards ====

  private final val ALL = -1L
  private final val FILE_A = 0x0101010101010101L
  private final val FILE_H = -0x7F7F7F7F7F7F7F80L
  private final val FILE_AB = 0x0303030303030303L
  private final val FILE_GH = -0x3F3F3F3F3F3F3F40L
  private final val RANK_1 = 0xFFL
  private final val RANK_3 = 0x0000000000FF0000L
  private final val RANK_6 = 0x0000FF0000000000L
  private final val RANK_8 = -0x0100000000000000L
  private final val DARK_SQUARES = -0x55AA55AA55AA55ABL   // a1 is dark
  private def bit(sq: Int): Long = {
    return 1.toLong << sq
  }

  private def several(w: Long): Boolean = {
    return (w & (w - 1L)) != 0L
  }

  // The two squares beside every square of the set.
  private def sideways(w: Long): Long = {
    return ((w << 1) & ~FILE_A) | ((w >>> 1) & ~FILE_H)
  }

  private def sideways2(w: Long): Long = {
    return ((w << 2) & ~FILE_AB) | ((w >>> 2) & ~FILE_GH)
  }

  private def north(w: Long): Long = {
    return w << 8
  }

  private def south(w: Long): Long = {
    return w >>> 8
  }

  // Every square of the set and its eight neighbours.
  private def zone(w: Long): Long = {
    val v = w | (w << 8) | (w >>> 8)
    return v | sideways(v)
  }

  // The four diagonal neighbours of every square of the set.
  private def diagonal(w: Long): Long = {
    return sideways((w << 8) | (w >>> 8))
  }

  // What pawns attack: White's north, Black's south.
  private def pawnHits(p: Long, white: Boolean): Long = {
    return if (white) sideways(p << 8) else sideways(p >>> 8)
  }

  // One step the way a side's pawns go.
  private def ahead(p: Long, white: Boolean): Long = {
    return if (white) p << 8 else p >>> 8
  }

  // The tables, filled once by buildTables.
  private val knightFrom = new Array[Long](64)
  private val kingFrom = new Array[Long](64)
  private val whitePawnFrom = new Array[Long](64)
  private val blackPawnFrom = new Array[Long](64)
  private val between = new Array[Long](4096)   // [a << 6 | b]: the squares strictly between a and b on one line
  private val lineOf = new Array[Long](4096)   // the whole line through a and b
  private val rookMask = new Array[Long](64)
  private val bishopMask = new Array[Long](64)
  private val rookShift = new Array[Int](64)
  private val bishopShift = new Array[Int](64)
  private val rookAt = new Array[Int](64)
  private val bishopAt = new Array[Int](64)
  private val sliderFrom = new Array[Long](107648)   // the magic bitboards' attack sets, rooks and bishops
  private val rookOpen = new Array[Long](64)   // on an empty board
  private val bishopOpen = new Array[Long](64)
  private val bitsIn = new Array[Byte](512)   // how many bits a number below 512 has
  private var tablesBuilt = false

  // Magic numbers, found once by random search; building the tables checks every one of them.
  private val ROOK_MAGIC: Array[Long] = Array(
    0x1080004008801020L, 0x0840092002C03000L, 0x1900200010400900L, 0x0880100008000480L, 0x4200100420080200L,
    -0x7EFFFDFEFFF7FC00L, 0x0200040110886200L, 0x0200008040220411L, 0x0404800084400220L, 0x0000401000402000L,
    0x0086001081220440L, 0x0408800800100280L, 0x000A001201040820L, -0x77B77FFDFF7BFF80L, 0x4001000100040200L,
    0x0442000102105084L, -0x6F7FFEFFDF7FBF00L, 0x0040404000201009L, 0x0000808010002009L, 0x2200090021D00100L,
    0x0008008008040080L, 0x0004004002010040L, 0x0011040008015042L, 0x00000A0001768104L, 0x0000800080204009L,
    0x2010004140002001L, -0x67FFDFFD7FEFFF80L, 0x1000100080080080L, 0x0442000A00049020L, 0x2100040080020080L,
    0x0800120400900148L, 0x0010040A00128541L, 0x2800804000800030L, 0x1010002000400041L, 0x4000200011004100L,
    0x0610008410800800L, 0x0400802402800800L, -0x3EFFFDFF7F7FFC00L, 0x0002000802000401L, 0x0182085882000401L,
    0x0220204000808000L, 0x2860100040024022L, 0x0001002004110040L, -0x66EFEFBDFFF5FFE0L, 0x0004080004008080L,
    0x0010040002008080L, 0x2012004881020004L, -0x7CFF7BDBBB7DFFEFL, 0x0088403882010200L, 0x0820400080210100L,
    0x0110910040A00300L, 0x0801100280080480L, 0x0242009008200600L, 0x1002000489500200L, 0x0040800200010080L,
    0x0091800041000080L, 0x0000209300488001L, 0x04C1002414824001L, 0x020020000B001041L, 0x7000100004200901L,
    -0x7FFDFFDFFBEFF7FEL, 0x30010002084C0007L, 0x0888221800813004L, 0x4000002840840112L
  )
  private val BISHOP_MAGIC: Array[Long] = Array(
    -0x5FEFFBEEF7FFCF00L, 0x006082020A002900L, 0x6810010619200000L, 0x08281A0520000408L, 0x0001104001000400L,
    0x0018901008048400L, 0x00040A0210245280L, 0x000200210808A402L, -0x6EBFFB7BEF7DEE00L, 0x0800091010820041L,
    0x20504804832202C0L, 0x0100091401081000L, -0x7FDEFEEEBFFFFFEEL, 0x0810020804450400L, 0x208B0542109008A2L,
    0x0080084A08040204L, 0x0040E2A80811244CL, 0x2505022008008108L, 0x0430220100420040L, 0x010A040420220040L,
    0x1105000290400000L, 0x0093001200822120L, 0x4000A62048043004L, 0x280120048A015004L, 0x006090002A020814L,
    0x44042000240800D0L, 0x01102800040A4400L, 0x1004080080220040L, 0x0001001011004024L, 0x0010044000805040L,
    0x0914041200820100L, 0x0004821012821480L, 0x0024040500C05021L, 0x0088611002080200L, 0x0116080A00040020L,
    0x4000020080080080L, 0x2450450140840040L, 0x0000880201484100L, 0x0222020404020092L, -0x7F7EEEF9FFFFD200L,
    0x2842101105000801L, 0x1100809008001025L, 0x00020202221C0400L, 0x0422014022009020L, 0x0210046102100C00L,
    -0x3FFBFF7F7DFD6EFEL, 0x00AA461801101200L, 0x0404080080201108L, 0x020542108C205002L, 0x0410544804100100L,
    0x0040910841100000L, 0x0400200042021100L, 0x00004204850400C0L, 0x0200100410A42102L, 0x1040020801210102L,
    0x0805040410420000L, 0x2884804130100200L, -0x7FF3D9DDFEDBE000L, 0x1058000194108800L, 0x0014221054420204L,
    0x0104000012A02200L, 0x0200881003300100L, 0x0140400202840100L, 0x0402020801010201L
  )
  private def rookFrom(sq: Int, occ: Long): Long = {
    return sliderFrom(rookAt(sq) + (((occ & rookMask(sq)) * ROOK_MAGIC(sq)) >>> rookShift(sq)).toInt)
  }

  private def bishopFrom(sq: Int, occ: Long): Long = {
    return sliderFrom(bishopAt(sq) + (((occ & bishopMask(sq)) * BISHOP_MAGIC(sq)) >>> bishopShift(sq)).toInt)
  }

  // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
  private def slidersOn(sq: Int, occ: Long, bishops: Long, rooks: Long): Long = {
    return (bishopFrom(sq, occ) & bishops) | (rookFrom(sq, occ) & rooks)
  }

  private def snipersOn(sq: Int, bishops: Long, rooks: Long): Long = {
    return (bishopOpen(sq) & bishops) | (rookOpen(sq) & rooks)
  }

  private def squaresBetween(a: Int, b: Int): Long = {
    return between((a << 6) | b)
  }

  private def lineThrough(a: Int, b: Int): Long = {
    return lineOf((a << 6) | b)
  }

  private def onBoard(file: Int, rank: Int): Boolean = {
    return file >= 0 && file < 8 && rank >= 0 && rank < 8
  }

  // The squares from sq on in one direction, up to and with the first one of occ.
  private def ray(sq: Int, df: Int, dr: Int, occ: Long): Long = {
    var w = 0L
    var f = (sq & 7) + df
    var r = (sq >> 3) + dr
    var go1 = true
    while (go1 && onBoard(f, r)) {
      val b = bit(8 * r + f)
      w |= b
      if ((occ & b) != 0L) {
        go1 = false
      } else {
        f += df
        r += dr
      }
    }
    return w
  }

  private def rookRays(sq: Int, occ: Long): Long = {
    return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ)
  }

  private def bishopRays(sq: Int, occ: Long): Long = {
    return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ)
  }

  // The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
  private def fillMagic(sq: Int, rook: Boolean, at: Int): Int = {
    val fileEnds = RANK_1 | RANK_8
    val rankEnds = FILE_A | FILE_H
    val edges = (fileEnds & ~(RANK_1 << (sq & 56))) | (rankEnds & ~(FILE_A << (sq & 7)))
    val mask = (if (rook) rookRays(sq, 0L) else bishopRays(sq, 0L)) & ~edges
    val magic = if (rook) ROOK_MAGIC(sq) else BISHOP_MAGIC(sq)
    var occ = 0L
    val bits = java.lang.Long.bitCount(mask)
    val size = 1 << bits
    var i = 0
    while (i < size) {
      val set = if (rook) rookRays(sq, occ) else bishopRays(sq, occ)
      val slot = at + ((occ * magic) >>> (64 - bits)).toInt
      if (sliderFrom(slot) != 0L && sliderFrom(slot) != set) {
        throw new IllegalStateException("a magic number is wrong")
      }
      sliderFrom(slot) = set
      occ = (occ - mask) & mask
      i += 1
    }
    if (rook) {
      rookMask(sq) = mask
      rookShift(sq) = 64 - bits
      rookAt(sq) = at
    } else {
      bishopMask(sq) = mask
      bishopShift(sq) = 64 - bits
      bishopAt(sq) = at
    }
    return at + size
  }

  private def buildTables(): Unit = {
    if (tablesBuilt) {
      return
    }
    var at = 0
    var i = 1
    while (i < 512) {
      bitsIn(i) = (bitsIn(i >> 1).toInt + (i & 1)).toByte
      i += 1
    }
    var sq = 0
    while (sq < 64) {
      val b = bit(sq)
      val one = sideways(b)
      val two = sideways2(b)
      knightFrom(sq) = (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8)
      kingFrom(sq) = zone(b) & ~b
      whitePawnFrom(sq) = sideways(b << 8)
      blackPawnFrom(sq) = sideways(b >>> 8)
      sq += 1
    }
    var sq2 = 0
    while (sq2 < 64) {
      at = fillMagic(sq2, true, at)
      sq2 += 1
    }
    var sq3 = 0
    while (sq3 < 64) {
      at = fillMagic(sq3, false, at)
      sq3 += 1
    }
    var sq4 = 0
    while (sq4 < 64) {
      rookOpen(sq4) = rookFrom(sq4, 0L)
      bishopOpen(sq4) = bishopFrom(sq4, 0L)
      sq4 += 1
    }
    var a = 0
    while (a < 64) {
      var b2 = 0
      while (b2 < 64) {
        val ab = bit(a) | bit(b2)
        if ((rookOpen(a) & bit(b2)) != 0L) {
          between((a << 6) | b2) = rookFrom(a, ab) & rookFrom(b2, ab)
          lineOf((a << 6) | b2) = (rookOpen(a) & rookOpen(b2)) | ab
        }
        if ((bishopOpen(a) & bit(b2)) != 0L) {
          between((a << 6) | b2) = bishopFrom(a, ab) & bishopFrom(b2, ab)
          lineOf((a << 6) | b2) = (bishopOpen(a) & bishopOpen(b2)) | ab
        }
        b2 += 1
      }
      a += 1
    }
    tablesBuilt = true
  }

  // ==== 3. The position ====

  final class Position {
    val bb = new Array[Long](16)   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    var side = 0   // the side to move
    var enPassant = 0   // the en passant square, only while a legal capture onto it exists
    var halfmove = 0   // plies since the last capture or pawn move
    var castling = 0   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    val board = new Array[Byte](64)   // the man on each square
    val rightsAt = new Array[Byte](64)   // the rights lost when a man leaves or lands on a square
    val castlingRook = new Array[Byte](4)   // the square of each right's rook
  }

  private def men(p: Position, man: Int): Long = {
    return p.bb(man)
  }

  private def occupied(p: Position): Long = {
    return p.bb(WHITE) | p.bb(BLACK)
  }

  private def kingSquare(p: Position, colour: Int): Int = {
    return java.lang.Long.numberOfTrailingZeros(p.bb(colour | KING))
  }

  private def copyPosition(to: Position, from: Position): Unit = {
    to.side = from.side
    to.enPassant = from.enPassant
    to.halfmove = from.halfmove
    to.castling = from.castling
    var i = 0
    while (i < 16) {
      to.bb(i) = from.bb(i)
      i += 1
    }
    var i2 = 0
    while (i2 < 64) {
      to.board(i2) = from.board(i2)
      i2 += 1
    }
    var i3 = 0
    while (i3 < 64) {
      to.rightsAt(i3) = from.rightsAt(i3)
      i3 += 1
    }
    var i4 = 0
    while (i4 < 4) {
      to.castlingRook(i4) = from.castlingRook(i4)
      i4 += 1
    }
  }

  // ==== 4. Attacks ====

  // Does colour `by` attack sq, with the board occupied as occ?
  private def attackedBy(p: Position, sq: Int, by: Int, occ: Long): Boolean = {
    val pawn = if (by == WHITE) blackPawnFrom(sq) else whitePawnFrom(sq)
    if ((pawn & men(p, by | PAWN)) != 0L) {
      return true
    }
    if ((knightFrom(sq) & men(p, by | KNIGHT)) != 0L) {
      return true
    }
    if ((kingFrom(sq) & men(p, by | KING)) != 0L) {
      return true
    }
    val queens = men(p, by | QUEEN)
    val rooks = men(p, by | ROOK) | queens
    val bishops = men(p, by | BISHOP) | queens
    if ((rookOpen(sq) & rooks) != 0L && (rookFrom(sq, occ) & rooks) != 0L) {
      return true
    }
    return (bishopOpen(sq) & bishops) != 0L && (bishopFrom(sq, occ) & bishops) != 0L
  }

  // Is the side to move in check?
  private def inCheck(p: Position): Boolean = {
    return attackedBy(p, kingSquare(p, p.side), p.side ^ WHITE, occupied(p))
  }

  // Every square colour `by` attacks, or defends, with the board occupied as occ.
  private def attacksOf(bb: Array[Long], by: Int, occ: Long): Long = {
    var a = pawnHits(bb(by | PAWN), by == WHITE) | kingFrom(java.lang.Long.numberOfTrailingZeros(bb(by | KING)))
    val n = bb(by | KNIGHT)
    if (n != 0L) {
      val one = sideways(n)
      val two = sideways2(n)
      a |= (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8)
    }
    var r = bb(by | ROOK) | bb(by | QUEEN)
    while (r != 0L) {
      a |= rookFrom(java.lang.Long.numberOfTrailingZeros(r), occ)
      r &= r - 1L
    }
    var b = bb(by | BISHOP) | bb(by | QUEEN)
    while (b != 0L) {
      a |= bishopFrom(java.lang.Long.numberOfTrailingZeros(b), occ)
      b &= b - 1L
    }
    return a
  }

  // Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
  private def enPassantLegal(p: Position, from: Int, to: Int): Boolean = {
    val us = p.side
    val them = us ^ WHITE
    val king = kingSquare(p, us)
    val captured = bit(to ^ 8)
    val occ = (occupied(p) & ~bit(from) & ~captured) | bit(to)
    val pawn = if (us == WHITE) whitePawnFrom(king) else blackPawnFrom(king)
    if ((pawn & men(p, them | PAWN) & ~captured) != 0L) {
      return false
    }
    if ((knightFrom(king) & men(p, them | KNIGHT)) != 0L) {
      return false
    }
    val queens = men(p, them | QUEEN)
    if ((rookFrom(king, occ) & (men(p, them | ROOK) | queens)) != 0L) {
      return false
    }
    return (bishopFrom(king, occ) & (men(p, them | BISHOP) | queens)) == 0L
  }

  // Can a pawn of the side to move legally capture onto sq en passant?
  private def canCaptureEnPassant(p: Position, sq: Int): Boolean = {
    var w = (if (p.side == WHITE) blackPawnFrom(sq) else whitePawnFrom(sq)) & men(p, p.side | PAWN)
    while (w != 0L) {
      if (enPassantLegal(p, java.lang.Long.numberOfTrailingZeros(w), sq)) {
        return true
      }
      w &= w - 1L
    }
    return false
  }

  // ==== 5. Legal moves ====

  // What the moves of a position have in common: the king to move, how many men check it (2: two or
  // more), the squares that answer a check (all of them when there is none), and the pinned men.
  final class Context {
    var king = 0
    var checks = 0
    var evade = 0L
    var pinned = 0L
  }

  private def look(p: Position, c: Context): Unit = {
    val us = p.side
    val them = us ^ WHITE
    val king = kingSquare(p, us)
    val occ = occupied(p)
    val queens = men(p, them | QUEEN)
    val rooks = men(p, them | ROOK) | queens
    val bishops = men(p, them | BISHOP) | queens
    val pawn = if (us == WHITE) whitePawnFrom(king) else blackPawnFrom(king)
    var check = (knightFrom(king) & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN))
    var pinned = 0L
    var snipers = (rookOpen(king) & rooks) | (bishopOpen(king) & bishops)
    while (snipers != 0L) {   // sliders on a line with the king: a check, or a pin when one man stands between
      val s = java.lang.Long.numberOfTrailingZeros(snipers)
      val onLine = between((king << 6) | s) & occ
      snipers &= snipers - 1L
      if (onLine == 0L) {
        check |= bit(s)
      } else if (!several(onLine)) {
        pinned |= onLine & men(p, us)
      }
    }
    c.king = king
    c.pinned = pinned
    c.checks = if (check == 0L) 0 else if (several(check)) 2 else 1
    c.evade = if (check == 0L) ALL else if (several(check)) 0L else between((king << 6) | java.lang.Long.numberOfTrailingZeros(check)) | check
  }

  // Is the way free for the king on `king` to castle with its rook on `rook`?
  private def castlingOpen(occ: Long, king: Int, rook: Int): Boolean = {
    val rank = king & 56
    val kingTo = rank | (if (rook > king) 6 else 2)
    val rookTo = rank | (if (rook > king) 5 else 3)
    val way = between((king << 6) | kingTo) | between((rook << 6) | rookTo) | bit(kingTo) | bit(rookTo)
    return (way & occ & ~bit(king) & ~bit(rook)) == 0L
  }

  // And safe? attacks: what the other side attacks, the king off the board; it gives no check.
  private def castlingSafe(p: Position, king: Int, rook: Int, attacks: Long): Boolean = {
    val them = p.side ^ WHITE
    val rank = king & 56
    val kingTo = rank | (if (rook > king) 6 else 2)
    val rookTo = rank | (if (rook > king) 5 else 3)
    if (((between((king << 6) | kingTo) | bit(kingTo)) & attacks) != 0L) {
      return false
    }
    val after = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(kingTo) | bit(rookTo)   // the rook may have stood in a rook's way
    return (rookFrom(kingTo, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0L
  }

  // The legal targets of the king of the side to move: its steps and its castlings.
  private def kingTargets(p: Position, c: Context): Long = {
    val us = p.side
    val king = c.king
    val occ = occupied(p)
    var targets = kingFrom(king) & ~men(p, us)
    var castles = 0L
    if (p.castling != 0 && c.checks == 0) {
      val first = if (us == WHITE) 0 else 2
      var i = first
      while (i < first + 2) {
        if (((p.castling >> i) & 1) != 0 && castlingOpen(occ, king, p.castlingRook(i).toInt)) {
          castles |= bit(p.castlingRook(i).toInt)
        }
        i += 1
      }
    }
    if ((targets | castles) == 0L) {
      return 0L
    }
    val attacks = attacksOf(p.bb, us ^ WHITE, occ & ~bit(king))
    targets &= ~attacks
    while (castles != 0L) {
      val rook = java.lang.Long.numberOfTrailingZeros(castles)
      castles &= castles - 1L
      if (castlingSafe(p, king, rook, attacks)) {
        targets |= bit(rook)
      }
    }
    return targets
  }

  // The legal targets of the man on from, a man of the side to move.
  private def targetsOf(p: Position, from: Int, c: Context): Long = {
    val kind = p.board(from).toInt & 7
    val us = p.side
    if (kind == KING) {
      return kingTargets(p, c)
    }
    var allowed = c.evade
    if ((c.pinned & bit(from)) != 0L) {
      allowed &= lineOf((c.king << 6) | from)
    }
    if (kind == PAWN) {
      val white = us == WHITE
      val empty = ~occupied(p)
      val one = ahead(bit(from), white) & empty
      val two = ahead(one & (if (white) RANK_3 else RANK_6), white) & empty
      val hits = if (white) whitePawnFrom(from) else blackPawnFrom(from)
      var targets = (one | two | (hits & men(p, us ^ WHITE))) & allowed
      if (p.enPassant != NO_SQUARE && (hits & bit(p.enPassant)) != 0L && enPassantLegal(p, from, p.enPassant)) {
        targets |= bit(p.enPassant)
      }
      return targets
    }
    allowed &= ~men(p, us)
    if (kind == KNIGHT) {
      return knightFrom(from) & allowed
    }
    if (kind == BISHOP) {
      return bishopFrom(from, occupied(p)) & allowed
    }
    if (kind == ROOK) {
      return rookFrom(from, occupied(p)) & allowed
    }
    return (rookFrom(from, occupied(p)) | bishopFrom(from, occupied(p))) & allowed
  }

  // The flags of the move from -> to of a man of this kind.
  private def flagsOf(p: Position, kind: Int, from: Int, to: Int): Int = {
    if (kind == PAWN) {
      if (to == p.enPassant) {
        return FLAG_EN_PASSANT
      }
      if (to == from + 16 || from == to + 16) {
        return FLAG_DOUBLE
      }
      return if (to < 8 || to > 55) FLAG_PROMOTION else 0
    }
    if (kind == KING && (men(p, p.side) & bit(to)) != 0L) {
      return FLAG_CASTLE
    }
    return 0
  }

  // The pawns of the side to move that no move is left to, pins and checks aside.
  private def stuckPawns(p: Position): Long = {
    if (p.enPassant != NO_SQUARE) {
      return 0L
    }
    val empty = ~occupied(p)
    val enemies = men(p, p.side ^ WHITE)
    val free = if (p.side == WHITE) (empty >>> 8) | sideways(enemies >>> 8) else (empty << 8) | sideways(enemies << 8)
    return men(p, p.side | PAWN) & ~free
  }

  // Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
  // promotion once), and returns how many they are.
  private def writeMoves(p: Position, out: Array[Int], at: Int): Int = {
    val c = new Context
    look(p, c)
    var n = at
    var own = men(p, p.side) & ~stuckPawns(p)
    while (own != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(own)
      val kind = p.board(from).toInt & 7
      var targets = targetsOf(p, from, c)
      own &= own - 1L
      while (targets != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(targets)
        targets &= targets - 1L
        out(n) = from | (to << 6) | (flagsOf(p, kind, from, to) << 12)
        n += 1
      }
    }
    return n - at
  }

  // The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
  def legalMoves(p: Position, out: Array[Int]): Int = {
    return writeMoves(p, out, 0)
  }

  // How many legal moves there are, each promotion counted.
  private def countMoves(p: Position): Int = {
    val c = new Context
    look(p, c)
    var n = 0
    var own = men(p, p.side)
    val pawns = men(p, p.side | PAWN) & ~c.pinned
    if (p.enPassant == NO_SQUARE) {   // the pawns that are not pinned, all at once
      val white = p.side == WHITE
      val empty = ~occupied(p)
      val enemies = men(p, p.side ^ WHITE)
      val last = if (white) RANK_8 else RANK_1
      var one = ahead(pawns, white) & empty
      val two = ahead(one & (if (white) RANK_3 else RANK_6), white) & empty & c.evade
      val up = ahead(pawns, white)
      val left = (up >>> 1) & ~FILE_H & enemies & c.evade
      val right = (up << 1) & ~FILE_A & enemies & c.evade
      one &= c.evade
      n = java.lang.Long.bitCount(one) + java.lang.Long.bitCount(two) + java.lang.Long.bitCount(left) + java.lang.Long.bitCount(right)
      if (((one | left | right) & last) != 0L) {
        n += 3 * (java.lang.Long.bitCount(one & last) + java.lang.Long.bitCount(left & last) + java.lang.Long.bitCount(right & last))
      }
      own &= ~pawns
    }
    while (own != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(own)
      val targets = targetsOf(p, from, c)
      own &= own - 1L
      n += java.lang.Long.bitCount(targets)
      if ((p.board(from).toInt & 7) == PAWN) {
        n += 3 * java.lang.Long.bitCount(targets & (RANK_1 | RANK_8))
      }
    }
    return n
  }

  // How the side to move stands: PLAYING while it has a legal move.
  final val PLAYING = 0
  final val STALEMATED = 1
  final val MATED = 2
  private def standing(p: Position): Int = {
    val c = new Context
    look(p, c)
    val us = p.side
    val own = men(p, us)
    val occ = occupied(p)
    if (c.checks == 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
      val free = ~c.pinned
      val pawns = men(p, us | PAWN) & free
      if ((ahead(pawns, us == WHITE) & ~occ) != 0L) {
        return PLAYING
      }
      var w = men(p, us | KNIGHT) & free
      while (w != 0L) {
        if ((knightFrom(java.lang.Long.numberOfTrailingZeros(w)) & ~own) != 0L) {
          return PLAYING
        }
        w &= w - 1L
      }
      w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free
      while (w != 0L) {
        if ((bishopFrom(java.lang.Long.numberOfTrailingZeros(w), occ) & ~own) != 0L) {
          return PLAYING
        }
        w &= w - 1L
      }
      w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free
      while (w != 0L) {
        if ((rookFrom(java.lang.Long.numberOfTrailingZeros(w), occ) & ~own) != 0L) {
          return PLAYING
        }
        w &= w - 1L
      }
    }
    if (kingTargets(p, c) != 0L) {
      return PLAYING
    }
    if (c.checks == 2 && p.enPassant == NO_SQUARE) {
      return MATED
    }
    var rest = own & ~stuckPawns(p) & ~bit(c.king)
    while (rest != 0L) {
      if (targetsOf(p, java.lang.Long.numberOfTrailingZeros(rest), c) != 0L) {
        return PLAYING
      }
      rest &= rest - 1L
    }
    return if (c.checks > 0) MATED else STALEMATED
  }

  // ==== 6. Moves made and taken back ====

  // Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
  // unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
  private def make(p: Position, move: Int, promotion: Int): Long = {
    val from = move & 63
    val to = (move >> 6) & 63
    val flags = move >> 12
    val us = p.side
    val them = us ^ WHITE
    val man = p.board(from).toInt
    var captured = 0
    val castling = p.castling
    val halfmove = p.halfmove
    val enPassant = p.enPassant
    val f = bit(from)
    val t = bit(to)
    if ((flags & FLAG_CASTLE) != 0) {
      val rook = us | ROOK
      val rank = from & 56
      val kingTo = rank | (if (to > from) 6 else 2)
      val rookTo = rank | (if (to > from) 5 else 3)
      p.bb(man) ^= f ^ bit(kingTo)
      p.bb(rook) ^= t ^ bit(rookTo)
      p.bb(us) ^= f ^ t ^ bit(kingTo) ^ bit(rookTo)
      p.board(from) = 0
      p.board(to) = 0
      p.board(kingTo) = man.toByte
      p.board(rookTo) = rook.toByte
      p.halfmove = halfmove + 1
    } else {
      captured = p.board(to).toInt
      if (captured != 0) {
        p.bb(captured) ^= t
        p.bb(them) ^= t
      } else if ((flags & FLAG_EN_PASSANT) != 0) {
        p.bb(them | PAWN) ^= bit(to ^ 8)
        p.bb(them) ^= bit(to ^ 8)
        p.board(to ^ 8) = 0
      }
      val now = if ((flags & FLAG_PROMOTION) != 0) us | promotion else man
      p.bb(man) ^= f
      p.bb(now) ^= t
      p.bb(us) ^= f | t
      p.board(from) = 0
      p.board(to) = now.toByte
      p.halfmove = if (captured != 0 || (man & 7) == PAWN) 0 else halfmove + 1
    }
    if (castling != 0) {
      p.castling = castling & ~(p.rightsAt(from).toInt | p.rightsAt(to).toInt)
    }
    p.side = them
    p.enPassant = NO_SQUARE
    if ((flags & FLAG_DOUBLE) != 0 && canCaptureEnPassant(p, (from + to) >> 1)) {
      p.enPassant = (from + to) >> 1
    }
    return (move | (man << 16) | (captured << 20) | (castling << 24)).toLong | ((enPassant + 1).toLong << 28) | (halfmove.toLong << 35)
  }

  // Takes back a move, from what make returned.
  private def unmake(p: Position, undo: Long): Unit = {
    val low = (undo & 0x000000000FFFFFFFL).toInt
    val from = low & 63
    val to = (low >> 6) & 63
    val flags = (low >> 12) & 15
    val man = (low >> 16) & 15
    val captured = (low >> 20) & 15
    val them = p.side
    val us = them ^ WHITE
    val f = bit(from)
    val t = bit(to)
    if ((flags & FLAG_CASTLE) != 0) {
      val rook = us | ROOK
      val rank = from & 56
      val kingTo = rank | (if (to > from) 6 else 2)
      val rookTo = rank | (if (to > from) 5 else 3)
      p.bb(man) ^= f ^ bit(kingTo)
      p.bb(rook) ^= t ^ bit(rookTo)
      p.bb(us) ^= f ^ t ^ bit(kingTo) ^ bit(rookTo)
      p.board(kingTo) = 0
      p.board(rookTo) = 0
      p.board(from) = man.toByte
      p.board(to) = rook.toByte
    } else {
      p.bb(p.board(to).toInt) ^= t
      p.bb(man) ^= f
      p.bb(us) ^= f | t
      p.board(from) = man.toByte
      p.board(to) = captured.toByte
      if (captured != 0) {
        p.bb(captured) ^= t
        p.bb(them) ^= t
      } else if ((flags & FLAG_EN_PASSANT) != 0) {
        p.bb(them | PAWN) ^= bit(to ^ 8)
        p.bb(them) ^= bit(to ^ 8)
        p.board(to ^ 8) = (them | PAWN).toByte
      }
    }
    p.side = us
    p.castling = (low >> 24) & 15
    p.enPassant = ((undo >>> 28) & 0x7FL).toInt - 1
    p.halfmove = (undo >>> 35).toInt
  }

  // The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
  private def linesOf(p: Position, depth: Int, moves: Array[Int], at: Int): Long = {
    if (depth == 1) {
      return countMoves(p).toLong
    }
    val n = writeMoves(p, moves, at)
    var lines = 0L
    var i = at
    while (i < at + n) {
      val choices = if (((moves(i) >> 12) & FLAG_PROMOTION) != 0) 4 else 1
      var c = 0
      while (c < choices) {
        val undo = make(p, moves(i), PROMOTIONS(c).toInt)
        lines += linesOf(p, depth - 1, moves, at + MAX_MOVES)
        unmake(p, undo)
        c += 1
      }
      i += 1
    }
    return lines
  }

  def perft(p: Position, depth: Int): Long = {
    if (depth <= 0) {
      return 1L
    }
    val moves = new Array[Int](MAX_MOVES * depth)
    val lines = linesOf(p, depth, moves, 0)
    return lines
  }

  // ==== 7. The code of a position, and sets of positions ====

  // The exact code of a position, four words: three bit planes of the kinds and one of the white men.
  // The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
  // and with Black to move the last word is turned over. Equal codes are equal positions.
  final val WORDS = 4
  private def writeCode(p: Position, out: Array[Long], at: Int): Unit = {
    val b = p.bb
    val pawns = b(1) | b(9)
    val kings = b(2) | b(10)
    val queens = b(3) | b(11)
    val knights = b(4) | b(12)
    val rooks = b(5) | b(13)
    val bishops = b(6) | b(14)
    var middle = kings | queens | bishops
    var last = b(WHITE)
    if (p.castling != 0) {
      var i = 0
      while (i < 4) {
        if (((p.castling >> i) & 1) != 0) {
          middle |= bit(p.castlingRook(i).toInt)
        }
        i += 1
      }
    }
    if (p.enPassant != NO_SQUARE) {
      last |= bit(p.enPassant)
    }
    out(at) = pawns | queens | rooks
    out(at + 1) = middle
    out(at + 2) = knights | rooks | bishops
    out(at + 3) = if (p.side == WHITE) last else ~last
  }

  // A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
  // a new generation. A slot is generation << 16 | tag and the four words of the code.
  final val SLOT = 5
  final val FIRST_BITS = 8
  final class PositionSet {
    var slots: Array[Long] = _   // 1 << bits slots, with room for 1 << room
    var spare: Array[Long] = _   // the table before the last growth, for the next one
    var bits = 0
    var room = 0
    var spareRoom = 0
    var generation = 0
    var used = 0
  }

  private def setStart(s: PositionSet): Unit = {
    s.bits = FIRST_BITS
    s.room = FIRST_BITS
    s.generation = 1
    s.used = 0
    s.spareRoom = 0
    s.slots = new Array[Long](SLOT << FIRST_BITS)
    s.spare = new Array[Long](SLOT)
  }

  private def setClear(s: PositionSet): Unit = {
    while (s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits)) {
      s.bits -= 1   // as large as the last search needed
    }
    if (s.generation > 2147483392) {
      s.generation = 0
      var i = 0
      while (i < (SLOT << s.room)) {
        s.slots(i) = 0L
        i += 1
      }
      var i2 = 0
      while (i2 < (SLOT << s.spareRoom)) {
        s.spare(i2) = 0L
        i2 += 1
      }
    }
    s.generation += 1
    s.used = 0
  }

  // Where in a table of 1 << bits slots the search for a code begins.
  private def codeHash(a: Long, b: Long, c: Long, d: Long, bits: Int): Int = {
    val mixed = a ^ ((b << 16) | (b >>> 48)) ^ ((c << 32) | (c >>> 32)) ^ ((d << 48) | (d >>> 16))
    return ((mixed * -0x61C8864680B583EBL) >>> (64 - bits)).toInt
  }

  // The slot of the code k[at..]: its own, or the free one where it goes.
  private def setFind(s: PositionSet, k: Array[Long], at: Int): Int = {
    val a = k(at)
    val b = k(at + 1)
    val c = k(at + 2)
    val d = k(at + 3)
    var slot = codeHash(a, b, c, d, s.bits)
    val last = (1 << s.bits) - 1
    var i = SLOT * slot
    while ((s.slots(i) >>> 16).toInt == s.generation && (s.slots(i + 1) != a || s.slots(i + 2) != b || s.slots(i + 3) != c || s.slots(i + 4) != d)) {
      slot = (slot + 1) & last
      i = SLOT * slot
    }
    return i
  }

  // Twice the slots: the positions move into the other table, under a new generation.
  private def setGrow(s: PositionSet): Unit = {
    val old = s.slots
    val size = 1 << s.bits
    val before = s.generation
    val room = s.room
    s.bits += 1
    if (s.spareRoom < s.bits) {
      s.spare = new Array[Long](SLOT << s.bits)
      s.spareRoom = s.bits
    }
    s.slots = s.spare
    s.room = s.spareRoom
    s.spare = old
    s.spareRoom = room
    s.generation += 1
    var i = 0
    while (i < SLOT * size) {
      if (!((old(i) >>> 16).toInt != before)) {
        val to = setFind(s, old, i + 1)
        s.slots(to) = (s.generation.toLong << 16) | (old(i) & 0x000000000000FFFFL)
        var j = 1
        while (j < SLOT) {
          s.slots(to + j) = old(i + j)
          j += 1
        }
      }
      i += 5
    }
  }

  private def setHas(s: PositionSet, k: Array[Long], at: Int): Boolean = {
    return (s.slots(setFind(s, k, at)) >>> 16).toInt == s.generation
  }

  // The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
  private def setPut(s: PositionSet, k: Array[Long], at: Int, tag: Int): Int = {
    val i = setFind(s, k, at)
    if ((s.slots(i) >>> 16).toInt == s.generation) {
      return (s.slots(i) & 0x000000000000FFFFL).toInt
    }
    s.slots(i) = (s.generation.toLong << 16) | tag.toLong
    var j = 0
    while (j < WORDS) {
      s.slots(i + 1 + j) = k(at + j)
      j += 1
    }
    s.used += 1
    if (10 * s.used > (7 << s.bits)) {
      setGrow(s)
    }
    return -1
  }

  // A new tag for a code of the set.
  private def setTag(s: PositionSet, k: Array[Long], at: Int, tag: Int): Unit = {
    val i = setFind(s, k, at)
    s.slots(i) = (s.generation.toLong << 16) | tag.toLong
  }

  // ==== 8. The static tests: the sides that can never be mated ====

  // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  // these bits.
  final val ASK_WHITE = 1
  final val ASK_BLACK = 2
  final val ASK_BOTH = 3
  private def askBit(colour: Int): Int = {
    return if (colour == WHITE) ASK_WHITE else ASK_BLACK
  }

  // The material test: has the mater of `flagged` too little material to mate at all?
  private def materialTest(p: Position, flagged: Int): Boolean = {
    val mater = flagged ^ WHITE
    if ((men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0L) {
      return false
    }
    val knights = men(p, mater | KNIGHT)
    val bishops = men(p, mater | BISHOP)
    if ((knights | bishops) == 0L) {
      return men(p, mater | PAWN) == 0L
    }
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0L) {
      return false
    }
    val ownKnights = men(p, flagged | KNIGHT)
    val ownBishops = men(p, flagged | BISHOP)
    if (knights != 0L) {
      return bishops == 0L && !several(knights) && (ownKnights | ownBishops | men(p, flagged | ROOK)) == 0L
    }
    val dark = (bishops & DARK_SQUARES) != 0L
    val light = (bishops & ~DARK_SQUARES) != 0L
    if (dark && light) {
      return false
    }
    return (ownKnights | (ownBishops & (if (dark) ~DARK_SQUARES else DARK_SQUARES))) == 0L
  }

  // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  // bitboards, the side to move and the en passant square; it plays no move.

  // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  // squares where its king's second flight rule does not count (its twin bishops may stand there).
  final class Census {
    var wp = 0L
    var bp = 0L
    var wk = 0L
    var bk = 0L
    var wb = 0L
    var bb = 0L
    var wTwin = 0L
    var bTwin = 0L
    var side = 0
  }

  // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  // and the squares that boxed men hold.
  final class Reach {
    var wCone = 0L
    var bCone = 0L
    var wKing = 0L
    var bKing = 0L
    var wBish = 0L
    var bBish = 0L
    var boxed = 0L
  }

  // Every square reachable from g by steps north (south) through squares of p, in three shifts.
  private def fillNorth(g: Long, p: Long): Long = {
    val a = g | (p & (g << 8))
    val q = p & (p << 8)
    val b = a | (q & (a << 16))
    val r = q & (q << 16)
    return b | (r & (b << 32))
  }

  private def fillSouth(g: Long, p: Long): Long = {
    val a = g | (p & (g >>> 8))
    val q = p & (p >>> 8)
    val b = a | (q & (a >>> 16))
    val r = q & (q >>> 16)
    return b | (r & (b >>> 32))
  }

  // The squares a man of either side can take on: its king's reach, and on along the pawns' files.
  private def takesSouth(t: Long, wall: Long): Long = {
    return t | south(fillSouth(t & ~wall, ~wall))
  }

  private def takesNorth(t: Long, wall: Long): Long = {
    return t | north(fillNorth(t & ~wall, ~wall))
  }

  // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  // at most one; the king squares where it may not be used.
  private def twinSquares(b: Long): Long = {
    val dark = b & DARK_SQUARES
    val light = b & ~DARK_SQUARES
    return (if (several(dark)) ~DARK_SQUARES else 0L) | (if (several(light)) DARK_SQUARES else 0L)
  }

  private def takeCensus(b: Array[Long], side: Int, c: Census): Unit = {
    c.side = side
    c.wp = b(WHITE | PAWN)
    c.bp = b(BLACK | PAWN)
    c.wk = b(WHITE | KING)
    c.bk = b(BLACK | KING)
    c.wb = b(WHITE | BISHOP)
    c.bb = b(BLACK | BISHOP)
    c.wTwin = twinSquares(c.wb)
    c.bTwin = twinSquares(c.bb)
  }

  // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  // where the mater's king can; twins: where the second flight rule does not count.
  private def netCatches(hits: Long, king: Long, bishops: Long, cone: Long, mater: Long, boxed: Long, twins: Long): Boolean = {
    val free = ~(cone | boxed | zone(mater) | hits)
    val spare = free & ~bishops
    val two = (north(free) | south(free)) & sideways(free) & ~twins
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0L
  }

  // Of the sides in ask, those whose king the net can catch.
  private def netLeaksTo(c: Census, s: Reach, ask: Int): Int = {
    var leaks = 0
    if ((ask & ASK_WHITE) != 0) {
      val hits = diagonal(s.bBish) | sideways(south(s.bCone))
      if (netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin)) {
        leaks |= ASK_WHITE
      }
    }
    if ((ask & ASK_BLACK) != 0) {
      val hits = diagonal(s.wBish) | sideways(north(s.wCone))
      if (netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin)) {
        leaks |= ASK_BLACK
      }
    }
    return leaks
  }

  // Can a pawn promote, or a pawn capture a pawn?
  private def pawnsBreak(wCone: Long, bCone: Long): Boolean = {
    return ((wCone & RANK_8) | (bCone & RANK_1) | (north(sideways(wCone)) & bCone)) != 0L
  }

  // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
  // square (0: none), and the level fails if it can move after all.

  // The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
  // ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
  // enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
  // `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
  // squares it can never step to; block: squares a bishop's line never crosses.
  private def diagonalMeets(from: Int, block: Long, squares: Long): Boolean = {
    return (bishopFrom(from, block) & squares) != 0L
  }

  private def stalemateGuard(taken0: Long, reach: Long, shut: Long, enemyKing: Long, enemyBishops: Boolean, block: Long): Long = {
    var taken = taken0
    var guard = 0L
    while (taken != 0L) {
      val sq = java.lang.Long.numberOfTrailingZeros(taken)
      val pawn = bit(sq)
      val near = kingFrom(sq)
      val from = near & enemyKing
      var kings = reach & ~(near | pawn)
      val closed = shut | near | pawn
      var held = true
      taken &= taken - 1L
      while (kings != 0L && held) {
        val k = java.lang.Long.numberOfTrailingZeros(kings)
        kings &= kings - 1L
        if ((kingFrom(k) & ~closed) != 0L) {
          held = false
        } else if (enemyBishops && diagonalMeets(k, block | pawn, from)) {
          held = false
        }
      }
      if (held) {
        guard |= pawn
      }
    }
    return guard
  }

  // The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
  // squares it can step to: those, or its own square when the rule does not apply (no step at all, a
  // pawn that can take the checking one, a bishop on the board).
  private def checkSeed(c: Census): Long = {
    val white = c.side == WHITE
    val king = if (white) c.wk else c.bk
    val enemy = if (white) c.bk else c.wk
    val own = if (white) c.wp else c.bp
    val pawns = if (white) c.bp else c.wp
    if ((c.wb | c.bb) != 0L) {
      return king
    }
    val checking = pawnHits(king, white) & pawns
    if (checking == 0L) {
      return king
    }
    val steps = kingFrom(java.lang.Long.numberOfTrailingZeros(king)) & ~own & ~pawnHits(pawns, !white) & ~kingFrom(java.lang.Long.numberOfTrailingZeros(enemy))
    if (steps == 0L || (pawnHits(checking, !white) & own) != 0L) {
      return king
    }
    return steps
  }

  // One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  // structure leaks whichever side is asked about, otherwise the sets the net reads.
  private def lockLevel(c: Census, frozen: Long, out: Reach): Boolean = {
    val wp = c.wp
    val bp = c.bp
    val wk = c.wk
    val bk = c.bk
    val whiteFrozen = frozen == wk
    val blackFrozen = frozen == bk
    if (pawnsBreak(fillNorth(wp, ~((bp & ~wk) | frozen)), fillSouth(bp, ~((wp & ~bk) | frozen)))) {
      return false
    }
    val nearWhite = if (whiteFrozen) zone(wk) else 0L
    val nearBlack = if (blackFrozen) zone(bk) else 0L
    val wSeed = if (frozen == 0L && c.side == WHITE) checkSeed(c) else wk
    val bSeed = if (frozen == 0L && c.side == BLACK) checkSeed(c) else bk
    var wFixed = wp
    var bFixed = bp
    var wKing = wSeed
    var bKing = bSeed
    var wTake = wSeed
    var bTake = bSeed
    var wWall = ALL
    var bWall = ALL
    var wGuard = ALL
    var bGuard = ALL
    var changed = true
    var go2 = true
    while (go2 && changed) {
      val wWallBefore = wWall
      val bWallBefore = bWall
      wWall = (wp & ~(bTake & ~wGuard)) | frozen
      bWall = (bp & ~(wTake & ~bGuard)) | frozen
      val wf = wFixed & wWall & south(bWall | wFixed)
      val bf = bFixed & bWall & north(wWall | bFixed)
      if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
        go2 = false
      } else {
        val bHits = sideways(south(bf))
        val wHits = sideways(north(wf))
        var w = wKing
        var b = bKing
        val wOpen = ~(wf | bHits | nearBlack)
        val bOpen = ~(bf | wHits | nearWhite)
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        val wEast = wOpen & ~FILE_A
        val wWest = wOpen & ~FILE_H
        val bEast = bOpen & ~FILE_A
        val bWest = bOpen & ~FILE_H
        var wSeen = 0L
        var bSeen = 0L
        while (((w ^ wSeen) | (b ^ bSeen)) != 0L) {
          var v = w | (w << 8) | (w >>> 8)
          var u = b | (b << 8) | (b >>> 8)
          wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
          bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
          v = wSeen | (wSeen << 8) | (wSeen >>> 8)
          u = bSeen | (bSeen << 8) | (bSeen >>> 8)
          w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
          b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
        }
        if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
          return false   // the frozen king can move
        }
        val bt = takesSouth(bTake | b, bWall)
        val wt = takesNorth(wTake | w, wWall)
        val block = wf | bf
        val wTaken = wp & bt & wf
        val bTaken = bp & wt & bf
        var wg = 0L
        var bg = 0L
        if (c.wb == 0L && wTaken != 0L && wp == wf) {
          wg = stalemateGuard(wTaken, w, wf | bHits, b, c.bb != 0L, block)
        }
        if (c.bb == 0L && bTaken != 0L && bp == bf) {
          bg = stalemateGuard(bTaken, b, bf | wHits, w, c.wb != 0L, block)
        }
        changed = wg != wGuard || bg != bGuard || wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
        wFixed = wf
        bFixed = bf
        wKing = w
        bKing = b
        wTake = wt
        bTake = bt
        wGuard = wg
        bGuard = bg
      }
    }
    if ((wGuard | bGuard) != 0L) {   // a king that takes a guarded pawn ends the game: its reach stops there
      val wOpen = ~(wFixed | sideways(south(bFixed)) | nearBlack | (bp & bGuard))
      val bOpen = ~(bFixed | sideways(north(wFixed)) | nearWhite | (wp & wGuard))
      wKing = wSeed
      bKing = bSeed
      // both kings' reaches in one loop, two steps a round: a processor works on the two at once
      val wEast = wOpen & ~FILE_A
      val wWest = wOpen & ~FILE_H
      val bEast = bOpen & ~FILE_A
      val bWest = bOpen & ~FILE_H
      var wSeen = 0L
      var bSeen = 0L
      while (((wKing ^ wSeen) | (bKing ^ bSeen)) != 0L) {
        var v = wKing | (wKing << 8) | (wKing >>> 8)
        var u = bKing | (bKing << 8) | (bKing >>> 8)
        wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
        bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
        v = wSeen | (wSeen << 8) | (wSeen >>> 8)
        u = bSeen | (bSeen << 8) | (bSeen >>> 8)
        wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
        bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
      }
    }
    val wCone = fillNorth(wp, ~bWall)
    val bCone = fillSouth(bp, ~wWall)
    var wBish = c.wb
    var bBish = c.bb
    if (pawnsBreak(wCone, bCone)) {
      return false
    }
    if ((wBish | bBish) != 0L) {
      val open = ~(wFixed | bFixed)
      // and both sides' bishops
      val openEast = open & ~FILE_A
      val openWest = open & ~FILE_H
      var wbSeen = 0L
      var bbSeen = 0L
      while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0L) {
        var v = (wBish << 8) | (wBish >>> 8)
        var u = (bBish << 8) | (bBish >>> 8)
        wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest)
        bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest)
        v = (wbSeen << 8) | (wbSeen >>> 8)
        u = (bbSeen << 8) | (bbSeen >>> 8)
        wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest)
        bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest)
      }
      if (((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0L) {
        return false   // a bishop meets a pawn's path
      }
    }
    out.wCone = wCone
    out.bCone = bCone
    out.wKing = wKing
    out.bKing = bKing
    out.wBish = wBish
    out.bBish = bBish
    out.boxed = 0L
    return true
  }

  // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  // them: the reachable positions fall into three families by what the pair has done: A, neither has
  // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  // one does. With k pairs there are 3^k families, each started from the ones a step before it.
  final val MAX_PAIRS = 3

  // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  final class Family {
    var wp = 0L
    var bp = 0L
    var wall = 0L
    var wKing = 0L
    var bKing = 0L
    var wTake = 0L
    var bTake = 0L
    var wBish = 0L
    var bBish = 0L
    var wCone = 0L
    var bCone = 0L
    var wFixed = 0L
    var bFixed = 0L
  }

  // lockLevel on a family, in place.
  private def familyLevel(c: Census, g: Family, frozen: Long): Boolean = {
    val wp = g.wp
    val bp = g.bp
    val wk = c.wk
    val bk = c.bk
    val wall = g.wall | frozen
    val whiteFrozen = frozen == wk
    val blackFrozen = frozen == bk
    val nearWhite = if (whiteFrozen) zone(wk) else 0L
    val nearBlack = if (blackFrozen) zone(bk) else 0L
    if (pawnsBreak(fillNorth(wp, ~((bp & ~g.wTake) | wall)), fillSouth(bp, ~((wp & ~g.bTake) | wall)))) {
      return false
    }
    var wFixed = wp
    var bFixed = bp
    var wKing = g.wKing
    var bKing = g.bKing
    var wTake = g.wTake
    var bTake = g.bTake
    var wWall = ALL
    var bWall = ALL
    var changed = true
    var go3 = true
    while (go3 && changed) {
      val wWallBefore = wWall
      val bWallBefore = bWall
      wWall = (wp & ~bTake) | wall
      bWall = (bp & ~wTake) | wall
      val wf = wFixed & wWall & south(bWall | wFixed)
      val bf = bFixed & bWall & north(wWall | bFixed)
      if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
        go3 = false
      } else {
        var w = wKing
        var b = bKing
        val wOpen = ~(wf | sideways(south(bf)) | nearBlack)
        val bOpen = ~(bf | sideways(north(wf)) | nearWhite)
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        val wEast = wOpen & ~FILE_A
        val wWest = wOpen & ~FILE_H
        val bEast = bOpen & ~FILE_A
        val bWest = bOpen & ~FILE_H
        var wSeen = 0L
        var bSeen = 0L
        while (((w ^ wSeen) | (b ^ bSeen)) != 0L) {
          var v = w | (w << 8) | (w >>> 8)
          var u = b | (b << 8) | (b >>> 8)
          wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
          bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
          v = wSeen | (wSeen << 8) | (wSeen >>> 8)
          u = bSeen | (bSeen << 8) | (bSeen >>> 8)
          w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
          b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
        }
        if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
          return false
        }
        val bt = takesSouth(bTake | b, bWall)
        val wt = takesNorth(wTake | w, wWall)
        changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
        wFixed = wf
        bFixed = bf
        wKing = w
        bKing = b
        wTake = wt
        bTake = bt
      }
    }
    val wCone = fillNorth(wp, ~bWall)
    val bCone = fillSouth(bp, ~wWall)
    var wBish = g.wBish
    var bBish = g.bBish
    if (pawnsBreak(wCone, bCone)) {
      return false
    }
    if ((wBish | bBish) != 0L) {
      val open = ~(wFixed | bFixed)
      // and both sides' bishops
      val openEast = open & ~FILE_A
      val openWest = open & ~FILE_H
      var wbSeen = 0L
      var bbSeen = 0L
      while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0L) {
        var v = (wBish << 8) | (wBish >>> 8)
        var u = (bBish << 8) | (bBish >>> 8)
        wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest)
        bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest)
        v = (wbSeen << 8) | (wbSeen >>> 8)
        u = (bbSeen << 8) | (bbSeen >>> 8)
        wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest)
        bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest)
      }
      if (((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0L) {
        return false
      }
    }
    g.wKing = wKing
    g.bKing = bKing
    g.wTake = wTake
    g.bTake = bTake
    g.wBish = wBish
    g.bBish = bBish
    g.wCone = wCone
    g.bCone = bCone
    g.wFixed = wFixed
    g.bFixed = bFixed
    return true
  }

  // A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
  // that have not moved; they must be fixed.
  private def familyProves(c: Census, g: Family, frozen: Long, held: Long, ask: Int): Int = {
    if (!familyLevel(c, g, frozen)) {
      return 0
    }
    if ((held & ~(g.wFixed | g.bFixed)) != 0L) {
      return 0
    }
    val s = new Reach
    s.wCone = g.wCone
    s.bCone = g.bCone
    s.wKing = g.wKing
    s.bKing = g.bKing
    s.wBish = g.wBish
    s.bBish = g.bBish
    s.boxed = 0L
    return ask & ~netLeaksTo(c, s, ask)
  }

  // The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
  private val POWER_OF_3: Array[Byte] = Array(
    1, 3, 9, 27
  )
  private def familiesProve(c: Census, first: Family, gaps0: Long, k: Int, frozen: Long, ask0: Int): Int = {
    var gaps = gaps0
    var ask = ask0
    val sets = new Array[Long](162)   // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    val gap = new Array[Long](3)
    var i = 0
    while (i < k) {
      gap(i) = bit(java.lang.Long.numberOfTrailingZeros(gaps))
      gaps &= gaps - 1L
      i += 1
    }
    sets(0) = first.wKing
    sets(1) = first.bKing
    sets(2) = first.wTake
    sets(3) = first.bTake
    sets(4) = first.wBish
    sets(5) = first.bBish
    var f = 1
    while (f < POWER_OF_3(k).toInt) {
      if (ask == 0) {
        return 0
      }
      val g = new Family
      g.wp = c.wp
      g.bp = c.bp
      g.wall = 0L
      g.wKing = 0L
      g.bKing = 0L
      g.wTake = 0L
      g.bTake = 0L
      g.wBish = 0L
      g.bBish = 0L
      var held = 0L
      var rest = f
      var i2 = 0
      while (i2 < k) {
        val state = rest % 3
        val pawn = if (state == 1) south(gap(i2)) else north(gap(i2))
        rest /= 3
        if (state == 0) {
          g.wall |= gap(i2)
          held |= south(gap(i2)) | north(gap(i2))
        } else {
          if (state == 1) {
            g.wp = (g.wp & ~pawn) | gap(i2)
          } else {
            g.bp = (g.bp & ~pawn) | gap(i2)
          }
          val from = 6 * (f - state * POWER_OF_3(i2).toInt)
          g.wKing |= sets(from) & ~gap(i2)
          g.bKing |= sets(from + 1) & ~gap(i2)
          g.wTake |= sets(from + 2)
          g.bTake |= sets(from + 3)
          g.wBish |= sets(from + 4) & ~gap(i2)
          g.bBish |= sets(from + 5) & ~gap(i2)
        }
        i2 += 1
      }
      ask = familyProves(c, g, frozen, held, ask)
      sets(6 * f) = g.wKing
      sets(6 * f + 1) = g.bKing
      sets(6 * f + 2) = g.wTake
      sets(6 * f + 3) = g.bTake
      sets(6 * f + 4) = g.wBish
      sets(6 * f + 5) = g.bBish
      f += 1
    }
    return ask
  }

  // A level with open pairs: the families first, then the level itself for the sides family A did not leak
  // to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
  private def pairsLevel(c: Census, gaps: Long, k: Int, frozen: Long, ask: Int): Int = {
    var rest = ask
    var proven = 0
    val s = new Reach
    if (k <= MAX_PAIRS) {
      val g = new Family
      g.wp = c.wp
      g.bp = c.bp
      g.wall = gaps
      g.wKing = c.wk
      g.bKing = c.bk
      g.wTake = c.wk
      g.bTake = c.bk
      g.wBish = c.wb
      g.bBish = c.bb
      if (!familyLevel(c, g, frozen)) {
        return 0
      }
      s.wCone = g.wCone
      s.bCone = g.bCone
      s.wKing = g.wKing
      s.bKing = g.bKing
      s.wBish = g.wBish
      s.bBish = g.bBish
      s.boxed = 0L
      if (((south(gaps) | north(gaps)) & ~(g.wFixed | g.bFixed)) == 0L) {
        rest = ask & ~netLeaksTo(c, s, ask)
        if (rest != 0) {
          proven = familiesProve(c, g, gaps, k, frozen, rest)
        }
      }
      rest &= ~proven
    }
    if (rest != 0 && lockLevel(c, frozen, s)) {
      proven |= rest & ~netLeaksTo(c, s, rest)
    }
    return proven
  }

  // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  // it only stands in the way.
  final class Boxes {
    var wx = 0L
    var bx = 0L
    var wSteps = 0L
    var bSteps = 0L
    var wkHolds = false
    var bkHolds = false
  }

  // The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  private def boxedSteps(knights0: Long, rooks: Long, queens: Long, own: Long): Long = {
    var knights = knights0
    val straight = rooks | queens
    var steps = sideways(straight) | north(straight) | south(straight) | diagonal(queens)
    if ((steps & ~own) != 0L) {
      return 0L
    }
    while (knights != 0L) {
      steps |= knightFrom(java.lang.Long.numberOfTrailingZeros(knights))
      knights &= knights - 1L
    }
    return if ((steps & ~own) != 0L) 0L else steps
  }

  // Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  // and out of the enemy king's and bishops' reach.
  private def stillBishops(b: Long, held: Long, enemyReach: Long): Long = {
    var still = b & ~enemyReach
    var last = 0L
    while (still != last) {
      var m = still
      last = still
      while (m != 0L) {
        val one = bit(java.lang.Long.numberOfTrailingZeros(m))
        m &= m - 1L
        if ((diagonal(one) & ~(held | last)) != 0L) {
          still &= ~one
        }
      }
    }
    return still
  }

  // One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
  private def boxedLevel(c: Census, x: Boxes, frozen: Long, out: Reach): Boolean = {
    val wp = c.wp
    val bp = c.bp
    val wk = c.wk
    val bk = c.bk
    val wx = x.wx
    val bx = x.bx
    val whiteFrozen = frozen == wk
    val blackFrozen = frozen == bk
    val nearWhite = if (whiteFrozen) zone(wk) else 0L
    val nearBlack = if (blackFrozen) zone(bk) else 0L
    var wCone = wp
    var bCone = bp
    var wFixed = wp
    var bFixed = bp
    var wKing = wk
    var bKing = bk
    var wBish = c.wb
    var bBish = c.bb
    var wTake = wk
    var bTake = bk
    var changed = true
    while (changed) {
      val wBoxed = wx & ~(bKing | bBish)
      val bBoxed = bx & ~(wKing | wBish)
      val walls = frozen | wBoxed | bBoxed
      val wWall = (wp & ~bTake) | walls
      val bWall = (bp & ~wTake) | walls
      val wf = wFixed & wWall & south(bWall | wFixed)
      val bf = bFixed & bWall & north(wWall | bFixed)
      val wc = fillNorth(wCone, ~bWall)
      val bc = fillSouth(bCone, ~wWall)
      val wStill = stillBishops(c.wb, wf | wBoxed, bKing | bBish)
      val bStill = stillBishops(c.bb, bf | bBoxed, wKing | wBish)
      var w = wKing
      var b = bKing
      var wb = wBish
      var bb = bBish
      val open = ~(wf | bf)
      val wOpen = ~(wf | sideways(south(bf)) | nearBlack | wBoxed | wStill)
      val bOpen = ~(bf | sideways(north(wf)) | nearWhite | bBoxed | bStill)
      // both kings' reaches in one loop, two steps a round: a processor works on the two at once
      val wEast = wOpen & ~FILE_A
      val wWest = wOpen & ~FILE_H
      val bEast = bOpen & ~FILE_A
      val bWest = bOpen & ~FILE_H
      var wSeen = 0L
      var bSeen = 0L
      while (((w ^ wSeen) | (b ^ bSeen)) != 0L) {
        var v = w | (w << 8) | (w >>> 8)
        var u = b | (b << 8) | (b >>> 8)
        wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
        bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
        v = wSeen | (wSeen << 8) | (wSeen >>> 8)
        u = bSeen | (bSeen << 8) | (bSeen >>> 8)
        w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest)
        b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest)
      }
      // and both sides' bishops
      val openEast = open & ~FILE_A
      val openWest = open & ~FILE_H
      var wbSeen = 0L
      var bbSeen = 0L
      while (((wb ^ wbSeen) | (bb ^ bbSeen)) != 0L) {
        var v = (wb << 8) | (wb >>> 8)
        var u = (bb << 8) | (bb >>> 8)
        wbSeen = wb | ((v << 1) & openEast) | ((v >>> 1) & openWest)
        bbSeen = bb | ((u << 1) & openEast) | ((u >>> 1) & openWest)
        v = (wbSeen << 8) | (wbSeen >>> 8)
        u = (bbSeen << 8) | (bbSeen >>> 8)
        wb = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest)
        bb = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest)
      }
      val bt = takesSouth(bTake | b, bWall)
      val wt = takesNorth(wTake | w, wWall)
      changed = wc != wCone || bc != bCone || wf != wFixed || bf != bFixed || w != wKing || b != bKing || wb != wBish || bb != bBish || bt != bTake || wt != wTake
      wCone = wc
      bCone = bc
      wFixed = wf
      bFixed = bf
      wKing = w
      bKing = b
      wBish = wb
      bBish = bb
      wTake = wt
      bTake = bt
    }
    val wLast = wx & ~(bKing | bBish)
    val bLast = bx & ~(wKing | wBish)
    if (pawnsBreak(wCone, bCone)) {
      return false
    }
    if (((north(sideways(wCone)) & bx) | (south(sideways(bCone)) & wx)) != 0L) {
      return false   // a pawn can take one
    }
    if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
      return false
    }
    if (((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0L) {
      return false
    }
    // does every step square stay held?
    val wHeld = wFixed | wLast | stillBishops(c.wb, wFixed | wLast, bKing | bBish) | (if (whiteFrozen && x.wkHolds) wk else 0L)
    val bHeld = bFixed | bLast | stillBishops(c.bb, bFixed | bLast, wKing | wBish) | (if (blackFrozen && x.bkHolds) bk else 0L)
    if (((x.wSteps & ~wHeld) | (x.bSteps & ~bHeld)) != 0L) {
      return false
    }
    out.wCone = wCone
    out.bCone = bCone
    out.wKing = wKing
    out.bKing = bKing
    out.wBish = wBish
    out.bBish = bBish
    out.boxed = wx | bx
    return true
  }

  // A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
  private def rookOrQueenFree(b: Array[Long]): Boolean = {
    val w = b(WHITE | ROOK) | b(WHITE | QUEEN)
    val v = b(BLACK | ROOK) | b(BLACK | QUEEN)
    return ((sideways(w) & ~b(WHITE)) | (sideways(v) & ~b(BLACK))) != 0L
  }

  // The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  private def boxedTest(b: Array[Long], side: Int, castling: Int, ask: Int): Int = {
    val wk = b(WHITE | KING)
    val bk = b(BLACK | KING)
    val none = 0L
    val x = new Boxes
    x.wx = b(WHITE | KNIGHT) | b(WHITE | ROOK) | b(WHITE | QUEEN)
    x.bx = b(BLACK | KNIGHT) | b(BLACK | ROOK) | b(BLACK | QUEEN)
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    x.wkHolds = (castling & 3) == 0 && (b(WHITE | ROOK) & (((wk & bit(6)) >>> 1) | ((wk & bit(2)) << 1))) == 0L
    x.bkHolds = (castling & 12) == 0 && (b(BLACK | ROOK) & (((bk & bit(62)) >>> 1) | ((bk & bit(58)) << 1))) == 0L
    x.wSteps = boxedSteps(b(WHITE | KNIGHT), b(WHITE | ROOK), b(WHITE | QUEEN), b(WHITE) & ~(if (x.wkHolds) none else wk))
    if (x.wx != 0L && x.wSteps == 0L) {
      return 0
    }
    x.bSteps = boxedSteps(b(BLACK | KNIGHT), b(BLACK | ROOK), b(BLACK | QUEEN), b(BLACK) & ~(if (x.bkHolds) none else bk))
    if (x.bx != 0L && x.bSteps == 0L) {
      return 0
    }
    val c = new Census
    takeCensus(b, side, c)
    val held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp))
    var open = ask
    val s = new Reach
    var i = 0
    var go4 = true
    while (go4 && i < 3) {
      if (open == 0) {
        go4 = false
      } else {
        val frozen = if (i == 0) 0L else if (i == 1) wk else bk
        val own = if (i == 1) x.wx | c.wb else x.bx | c.bb
        if (!(frozen != 0L && (kingFrom(java.lang.Long.numberOfTrailingZeros(frozen)) & ~(held | own)) != 0L)) {
          if (boxedLevel(c, x, frozen, s)) {
            open = netLeaksTo(c, s, open)
          }
        }
      }
      i += 1
    }
    return ask & ~open
  }

  // The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  // no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
  private def materStuck(b: Array[Long], flagged: Int): Boolean = {
    val mater = flagged ^ WHITE
    val white = flagged == WHITE
    val pawns = b(flagged | PAWN)
    val king = b(flagged | KING)
    val enemyPawns = b(mater | PAWN)
    val enemyKing = b(mater | KING)
    val occ = pawns | king | enemyPawns | enemyKing
    val up = ahead(pawns, white)
    val enemyUp = ahead(enemyPawns, !white)
    if ((enemyUp & ~occ) != 0L && (up & ~occ) != 0L) {
      return false
    }
    val hits = pawnHits(pawns, white)
    val enemyHits = pawnHits(enemyPawns, !white)
    if ((hits & (enemyPawns | enemyKing)) != 0L) {
      return false   // a capture is left
    }
    val one = up & ~occ
    val two = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ
    val pushes = one | two
    val near = kingFrom(java.lang.Long.numberOfTrailingZeros(enemyKing))
    val steps = kingFrom(java.lang.Long.numberOfTrailingZeros(king)) & ~pawns & ~enemyHits & ~near
    val check = (king & enemyHits) != 0L
    if (check && steps == 0L) {
      return false   // mated now
    }
    val stays = pushes != 0L && !check   // a pawn moves instead: the king stays
    if (steps == 0L && !stays) {
      return true   // stalemate now
    }
    var covered = if (stays) kingFrom(java.lang.Long.numberOfTrailingZeros(king)) else ALL   // next to the king wherever it goes
    var m = steps
    while (m != 0L) {
      covered &= kingFrom(java.lang.Long.numberOfTrailingZeros(m))
      m &= m - 1L
    }
    if ((enemyUp & ~(pawns | enemyPawns | enemyKing | (if (steps == 0L) king else 0L))) != 0L) {
      return false   // a pawn may be freed
    }
    if ((enemyHits & pawns) != 0L) {
      return false   // or take one
    }
    val blocked = pawns & ahead(up & occ, !white)   // these pawns keep their attacks
    if ((near & ~(enemyPawns | pawnHits(blocked, white) | covered)) != 0L) {
      return false
    }
    if ((pushes & (enemyHits | near)) != 0L) {
      return false   // a push opens a capture
    }
    return (two & sideways(enemyPawns)) == 0L   // no en passant
  }

  // The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  // move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  // this one.
  private def forcedStep(b: Array[Long], side: Int, after: Array[Long]): Boolean = {
    val them = side ^ WHITE
    val white = side == WHITE
    val king = b(side | KING)
    val own = b(side | PAWN)
    val enemies = b(them | PAWN)
    val checking = pawnHits(king, white) & enemies
    val step = kingFrom(java.lang.Long.numberOfTrailingZeros(king)) & ~own & ~pawnHits(enemies, !white) & ~kingFrom(java.lang.Long.numberOfTrailingZeros(b(them | KING)))
    if (step == 0L || several(step) || (pawnHits(checking, !white) & own) != 0L) {
      return false
    }
    var i = 0
    while (i < 16) {
      after(i) = b(i)
      i += 1
    }
    after(side | KING) = step
    after(side) = (b(side) & ~king) | step
    after(them | PAWN) = enemies & ~step
    after(them) = b(them) & ~step
    return true
  }

  // One level: of the sides in open, those it leaves open.
  private def oneLevel(c: Census, gaps: Long, frozen: Long, open: Int): Int = {
    if (gaps != 0L) {
      return open & ~pairsLevel(c, gaps, java.lang.Long.bitCount(gaps), frozen, open)
    }
    val s = new Reach
    if (!lockLevel(c, frozen, s)) {
      return open
    }
    return netLeaksTo(c, s, open)
  }

  // The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  // frozen at first, then White's, then Black's.
  private def simpleTest(b: Array[Long], side: Int, ask: Int): Int = {
    val c = new Census
    takeCensus(b, side, c)
    val gaps = north(c.wp) & south(c.bp) & ~(c.wp | c.bp)
    var open = oneLevel(c, gaps, 0L, ask)
    if (open != 0) {
      val held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp))
      if ((kingFrom(java.lang.Long.numberOfTrailingZeros(c.wk)) & ~held) == 0L) {
        open = oneLevel(c, gaps, c.wk, open)
      }
      if (open != 0 && (kingFrom(java.lang.Long.numberOfTrailingZeros(c.bk)) & ~held) == 0L) {
        open = oneLevel(c, gaps, c.bk, open)
      }
      if ((open & askBit(side)) != 0 && (c.wb | c.bb) == 0L && materStuck(b, side)) {
        open &= ~askBit(side)
      }
    }
    return ask & ~open
  }

  // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  private def lockBoard(b: Array[Long], side: Int, castling: Int, ask: Int): Int = {
    val bishops = b(WHITE | BISHOP) | b(BLACK | BISHOP)
    val simple = b(WHITE | PAWN) | b(BLACK | PAWN) | b(WHITE | KING) | b(BLACK | KING) | bishops
    if ((b(WHITE) | b(BLACK)) != simple) {
      return if (rookOrQueenFree(b)) 0 else boxedTest(b, side, castling, ask)
    }
    if (bishops == 0L && (pawnHits(b(side | KING), side == WHITE) & b((side ^ WHITE) | PAWN)) != 0L) {
      val after = new Array[Long](16)
      if (forcedStep(b, side, after)) {
        return simpleTest(after, side ^ WHITE, ask)
      }
    }
    return simpleTest(b, side, ask)
  }

  private def lockTest(p: Position, ask: Int): Int = {
    return if (p.enPassant != NO_SQUARE) 0 else lockBoard(p.bb, p.side, p.castling, ask)
  }

  // Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
  // detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
  final val TEST_MATERIAL = 1
  final val TEST_LOCK = 2
  final val TEST_BOTH = 3

  // Of the sides in ask, those the static tests in `tests` prove.
  private def staticTests(p: Position, ask: Int, tests: Int): Int = {
    var proven = 0
    if ((tests & TEST_MATERIAL) != 0) {
      if ((ask & ASK_WHITE) != 0 && materialTest(p, WHITE)) {
        proven |= ASK_WHITE
      }
      if ((ask & ASK_BLACK) != 0 && materialTest(p, BLACK)) {
        proven |= ASK_BLACK
      }
    }
    if ((tests & TEST_LOCK) != 0 && (ask & ~proven) != 0) {
      proven |= lockTest(p, ask & ~proven)
    }
    return proven
  }

  // Is the side to move in a pawn's check?
  private def pawnCheck(p: Position): Boolean = {
    return (pawnHits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0L
  }

  // ==== 9. The stuck mater and the stalemated side, move by move ====

  // With the side asked about to move and a mater of a king and pawns: does every legal move of that side
  // leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
  // mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
  // whatever the mater plays, the side asked about (a king and pawns) is stalemated.

  // Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
  // behind a double step just made (64: none). An en passant capture counts even where a pin along
  // the rank forbids it, so "none" is always right.
  private def canMove(b: Array[Long], mover: Int, enPassant: Int): Boolean = {
    val other = mover ^ WHITE
    val white = mover == WHITE
    var pawns = b(mover | PAWN)
    val king = b(mover | KING)
    val occ = b(WHITE) | b(BLACK)
    val k = java.lang.Long.numberOfTrailingZeros(king)
    val steps = kingFrom(k) & ~b(mover)
    if (steps != 0L && (steps & ~attacksOf(b, other, occ & ~king)) != 0L) {
      return true
    }
    if (pawns == 0L) {
      return false
    }
    val bishops = b(other | BISHOP) | b(other | QUEEN)
    val rooks = b(other | ROOK) | b(other | QUEEN)
    val checking = (pawnHits(king, white) & b(other | PAWN)) | (knightFrom(k) & b(other | KNIGHT)) | slidersOn(k, occ, bishops, rooks)
    if (several(checking)) {
      return false
    }
    val evade = if (checking == 0L) ALL else squaresBetween(k, java.lang.Long.numberOfTrailingZeros(checking)) | checking
    var pinned = 0L
    var snipers = snipersOn(k, bishops, rooks)
    while (snipers != 0L) {
      val onLine = squaresBetween(k, java.lang.Long.numberOfTrailingZeros(snipers)) & occ
      snipers &= snipers - 1L
      if (onLine != 0L && !several(onLine)) {
        pinned |= onLine & pawns
      }
    }
    val passant = if (enPassant < 64) bit(enPassant) else 0L
    while (pawns != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(pawns)
      val pawn = bit(from)
      val one = ahead(pawn, white) & ~occ
      val two = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ
      val hits = pawnHits(pawn, white)
      val line = if ((pinned & pawn) != 0L) lineThrough(k, from) else ALL
      val capture = hits & passant & line
      pawns &= pawns - 1L
      if (((one | two | (hits & b(other))) & line & evade) != 0L) {
        return true
      }
      // an en passant capture answers the check of the pawn it takes too
      if (capture != 0L && (checking == 0L || ((ahead(capture, !white) & checking) | (evade & capture)) != 0L)) {
        return true
      }
    }
    return false
  }

  // After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  // a legal move? With quiet, a move that gives check counts as one that leaves it a move.
  private def leavesAMove(b: Array[Long], side: Int, from: Int, to: Int, kind: Int, now: Int, two: Boolean, enPassant: Boolean, quiet: Boolean): Boolean = {
    val mater = side ^ WHITE
    val after = new Array[Long](16)
    val t = bit(to)
    val taken = if (enPassant) ahead(t, mater == WHITE) else t & b(mater)
    var i = 0
    while (i < 16) {
      after(i) = b(i)
      i += 1
    }
    after(side | kind) ^= bit(from)
    after(side) ^= bit(from) | t
    after(mater | PAWN) &= ~taken
    after(mater) &= ~taken
    after(side | now) |= t
    if (canMove(after, mater, if (two) (from + to) >> 1 else 64)) {
      return true
    }
    return quiet && (attacksOf(after, side, after(WHITE) | after(BLACK)) & after(mater | KING)) != 0L
  }

  // Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
  // quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
  // (false) with a castling right of side's, or where no single move can mend what is open.
  private val PIECE_KINDS: Array[Byte] = Array(
    KNIGHT, BISHOP, ROOK, QUEEN
  )
  private def everyMoveSticks(b: Array[Long], side: Int, castling: Int, enPassant: Int, quiet: Boolean, noneIsRight: Boolean): Boolean = {
    val mater = side ^ WHITE
    val white = side == WHITE
    val enemyPawns = b(mater | PAWN)
    val enemyKing = b(mater | KING)
    val own = b(side)
    val king = b(side | KING)
    val occ = b(WHITE) | b(BLACK)
    if (b(mater) != (enemyPawns | enemyKing)) {
      return false
    }
    if ((castling & (if (white) 3 else 12)) != 0) {
      return false
    }
    val enemyHits = pawnHits(enemyPawns, !white)
    if (!quiet && (several(ahead(enemyPawns, !white) & ~occ) || several(enemyHits & own))) {
      return false
    }
    val checking = pawnHits(king, white) & enemyPawns
    val check = checking != 0L
    val twice = several(checking)
    var any = false
    if (twice && !quiet) {
      return false
    }
    val allowed = if (!check) ALL else if (twice) 0L else checking   // in check: the king's steps, and taking the checking pawn
    val k = java.lang.Long.numberOfTrailingZeros(king)
    var targets = kingFrom(k) & ~own & ~enemyHits & ~kingFrom(java.lang.Long.numberOfTrailingZeros(enemyKing))
    while (targets != 0L) {
      any = true
      if (leavesAMove(b, side, k, java.lang.Long.numberOfTrailingZeros(targets), KING, KING, false, false, quiet)) {
        return false
      }
      targets &= targets - 1L
    }
    var i = 0
    while (i < 4) {
      val kind = PIECE_KINDS(i).toInt
      var pieces = b(side | kind)
      while (pieces != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(pieces)
        pieces &= pieces - 1L
        targets = 0L
        if (kind == KNIGHT) {
          targets = knightFrom(from)
        }
        if (kind == BISHOP || kind == QUEEN) {
          targets |= bishopFrom(from, occ)
        }
        if (kind == ROOK || kind == QUEEN) {
          targets |= rookFrom(from, occ)
        }
        targets &= ~own & allowed
        while (targets != 0L) {
          any = true
          if (leavesAMove(b, side, from, java.lang.Long.numberOfTrailingZeros(targets), kind, kind, false, false, quiet)) {
            return false
          }
          targets &= targets - 1L
        }
      }
      i += 1
    }
    var passant = if (enPassant == NO_SQUARE) 0L else bit(enPassant)
    var pawns = b(side | PAWN)
    if (check && (twice || (ahead(passant, !white) & checking) == 0L)) {
      passant = 0L
    }
    while (pawns != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(pawns)
      val hits = pawnHits(bit(from), white)
      val one = if (check) 0L else ahead(bit(from), white) & ~occ
      val two = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ
      pawns &= pawns - 1L
      targets = one | two | (hits & b(mater) & allowed) | (hits & passant)
      while (targets != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(targets)
        any = true
        targets &= targets - 1L
        if (to < 8 || to > 55) {
          var i2 = 0
          while (i2 < 4) {
            if (leavesAMove(b, side, from, to, PAWN, PIECE_KINDS(i2).toInt, false, false, quiet)) {
              return false
            }
            i2 += 1
          }
        } else if (leavesAMove(b, side, from, to, PAWN, PAWN, (two & bit(to)) != 0L, (hits & passant & bit(to)) != 0L, quiet)) {
          return false
        }
      }
    }
    return any || (if (quiet) noneIsRight else !check)
  }

  // The stuck mater, for the side to move.
  private def stuckMater(p: Position, flagged: Int): Boolean = {
    return p.side == flagged && everyMoveSticks(p.bb, flagged, p.castling, p.enPassant, false, true)
  }

  // The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  // has none or more than one.
  private def onlyMove(b: Array[Long], side: Int): Int = {
    val other = side ^ WHITE
    var move = -1
    val white = side == WHITE
    var pawns = b(side | PAWN)
    val king = b(side | KING)
    val occ = b(WHITE) | b(BLACK)
    val k = java.lang.Long.numberOfTrailingZeros(king)
    var steps = kingFrom(k) & ~b(side)
    if (steps != 0L) {
      steps &= ~attacksOf(b, other, occ & ~king)
    }
    if (several(steps)) {
      return -1
    }
    if (steps != 0L) {
      move = k | (java.lang.Long.numberOfTrailingZeros(steps) << 6)
    }
    val bishops = b(other | BISHOP) | b(other | QUEEN)
    val rooks = b(other | ROOK) | b(other | QUEEN)
    val checking = (pawnHits(king, white) & b(other | PAWN)) | (knightFrom(k) & b(other | KNIGHT)) | slidersOn(k, occ, bishops, rooks)
    if (several(checking)) {
      return move
    }
    val evade = if (checking == 0L) ALL else squaresBetween(k, java.lang.Long.numberOfTrailingZeros(checking)) | checking
    var pinned = 0L
    var snipers = snipersOn(k, bishops, rooks)
    while (snipers != 0L) {
      val onLine = squaresBetween(k, java.lang.Long.numberOfTrailingZeros(snipers)) & occ
      snipers &= snipers - 1L
      if (onLine != 0L && !several(onLine)) {
        pinned |= onLine & pawns
      }
    }
    while (pawns != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(pawns)
      val pawn = bit(from)
      val one = ahead(pawn, white) & ~occ
      val two = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ
      var targets = (one | two | (pawnHits(pawn, white) & b(other))) & evade
      pawns &= pawns - 1L
      if ((pinned & pawn) != 0L) {
        targets &= lineThrough(k, from)
      }
      if (!(targets == 0L)) {
        if (move >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0L) {
          return -1   // a promotion is four moves
        }
        move = from | (java.lang.Long.numberOfTrailingZeros(targets) << 6)
      }
    }
    return move
  }

  // The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
  // moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
  // en passant right.
  private def stalematedOn(b: Array[Long], side: Int, castling: Int, flagged: Int): Boolean = {
    val mater = flagged ^ WHITE
    if (b(flagged) != (b(flagged | PAWN) | b(flagged | KING))) {
      return false
    }
    if ((b(mater | KNIGHT) | b(mater | ROOK) | b(mater | QUEEN)) != 0L) {
      return false
    }
    if (side == mater) {
      return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false)
    }
    val move = onlyMove(b, flagged)
    if (move < 0) {
      return false
    }
    val from = move & 63
    val to = move >> 6
    val f = bit(from)
    val t = bit(to)
    val after = new Array[Long](16)
    var i = 0
    while (i < 16) {
      after(i) = b(i)
      i += 1
    }
    after(mater | PAWN) &= ~t
    after(mater | BISHOP) &= ~t
    after(mater) &= ~t
    after(flagged | (if ((b(flagged | KING) & f) != 0L) KING else PAWN)) ^= f | t
    after(flagged) ^= f | t
    val two = (b(flagged | PAWN) & f) != 0L && (to == from + 16 || from == to + 16)
    return everyMoveSticks(after, mater, castling, if (two) (from + to) >> 1 else NO_SQUARE, true, true)
  }

  private def stalematedSide(p: Position, flagged: Int): Boolean = {
    return p.enPassant == NO_SQUARE && stalematedOn(p.bb, p.side, p.castling, flagged)
  }

  // Of the sides in ask not yet in proven, those it proves, with proven.
  private def stalematedSides(p: Position, ask: Int, proven0: Int): Int = {
    var proven = proven0
    val open = ask & ~proven
    if ((open & ASK_WHITE) != 0 && stalematedSide(p, WHITE)) {
      proven |= ASK_WHITE
    }
    if ((open & ASK_BLACK) != 0 && stalematedSide(p, BLACK)) {
      proven |= ASK_BLACK
    }
    return proven
  }

  // ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

  // Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
  // men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
  // (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
  // as if only the pawns stood on the board, and the king asked about helps.
  final val MAX_LEFT = 40
  final val LEVELS = 21
  final val FAR = 63
  final val EXACT_MEN = 4
  final val MAX_PLACES = 8192

  // The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
  // on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
  final val MATER_KING = 7
  final val OTHER_KING = 0

  // The region of one pawn structure and one mater.
  final class Region {
    var started = false
    var wp = 0L   // the pawns
    var bp = 0L
    var mater = 0   // helpers: how many men besides the king the side asked about has
    var helpers = 0
    var kings = 0L   // where the king asked about may stand
    var depth = 0   // the tables go this many moves deep
    var stamp = 0   // what is stamped lower belongs to a region before this one
    var made: Array[Int] = _   // [index * 64 + square]: the stamp of the man's rows of tables
    var reach: Array[Long] = _   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    var hits: Array[Long] = _   // and what it may then attack
    var attack: Array[Long] = _   // [index * 64 + square]: what it attacks from there
    var moves: Array[Byte] = _   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    var slot: Array[Byte] = _   // [k * 64 + square]: the square's number in the net on k
    var flight: Array[Byte] = _   // [k * 9 + number]: the other way round
    var net: Array[Long] = _   // [k]: the squares of the net on k
    var whole: Array[Int] = _   // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
    var frontAt: Array[Int] = _
    var fronts: Array[Int] = _   // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    var firstFront = 0
    var frontsUsed = 0
    var frontsSize = 0
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    var places: Array[Long] = _
    var placeSlots: Array[Int] = _   // their hash table: firstPlace + number, or less for a free slot
    var firstPlace = 0
    var placesUsed = 0
    var placesSize = 0
    var gapAt: Array[Int] = _   // [placement * 64 + k]: where in gaps the list for a mate on k begins
    var gaps: Array[Int] = _   // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    var gapsUsed = 0
    var gapsSize = 0
  }

  final val PLACE = 5
  private def regionStart(r: Region): Unit = {
    r.started = true
    r.mater = -1
    r.stamp = 0
    r.made = new Array[Int](512)
    r.reach = new Array[Long](512 * LEVELS)
    r.hits = new Array[Long](512 * LEVELS)
    r.attack = new Array[Long](512)
    r.moves = new Array[Byte](512 * 64)
    r.slot = new Array[Byte](4096)
    r.flight = new Array[Byte](64 * 9)
    r.net = new Array[Long](64)
    r.whole = new Array[Int](64)
    r.frontAt = new Array[Int](512 * 64)
    r.frontsUsed = 1
    r.frontsSize = 4096
    r.fronts = new Array[Int](r.frontsSize)
    r.firstPlace = 1
    r.placesUsed = 0
    r.placesSize = 256
    r.places = new Array[Long](PLACE * r.placesSize)
    r.placeSlots = new Array[Int](2 * r.placesSize)
    r.gapAt = new Array[Int](64 * r.placesSize)
    r.gapsSize = 4096
    r.gaps = new Array[Int](r.gapsSize)
  }

  private def forgetPlaces(r: Region): Unit = {
    r.firstPlace += r.placesUsed
    r.placesUsed = 0
    r.gapsUsed = 0
    if (r.firstPlace < 1073741824) {
      return
    }
    r.firstPlace = 1
    var i = 0
    while (i < 2 * r.placesSize) {
      r.placeSlots(i) = 0
      i += 1
    }
  }

  // The region of the pawns wp and bp, with nothing in its tables yet.
  private def regionOpen(r: Region, wp: Long, bp: Long, mater: Int, helpers: Int, depth: Int): Unit = {
    val materHits = if (mater == WHITE) pawnHits(wp, true) else pawnHits(bp, false)
    val own = if (mater == WHITE) bp else wp
    r.wp = wp
    r.bp = bp
    r.mater = mater
    r.helpers = helpers
    r.depth = depth
    r.kings = ~(wp | bp | materHits)
    r.stamp += 1
    if (r.frontsUsed > 1000000) {
      var i = 0
      while (i < 512 * 64) {
        r.frontAt(i) = 0
        i += 1
      }
      r.frontsUsed = 1
    }
    r.firstFront = r.frontsUsed
    var rest = r.kings
    while (rest != 0L) {
      val k = java.lang.Long.numberOfTrailingZeros(rest)
      var n = 1
      var flights = kingFrom(k) & ~own & ~materHits
      rest &= rest - 1L
      r.net(k) = flights | bit(k)
      r.slot(k * 64 + k) = 0
      r.flight(k * 9) = k.toByte
      while (flights != 0L) {
        val sq = java.lang.Long.numberOfTrailingZeros(flights)
        flights &= flights - 1L
        r.slot(k * 64 + sq) = n.toByte
        r.flight(k * 9 + n) = sq.toByte
        n += 1
      }
      r.whole(k) = (1 << n) - 1
    }
    var sq2 = 0   // what each man attacks, the pawns alone on the board
    while (sq2 < 64) {
      val rook = rookFrom(sq2, wp | bp)
      val bishop = bishopFrom(sq2, wp | bp)
      r.attack(OTHER_KING * 64 + sq2) = kingFrom(sq2)
      r.attack(MATER_KING * 64 + sq2) = kingFrom(sq2)
      r.attack(KNIGHT * 64 + sq2) = knightFrom(sq2)
      r.attack(BISHOP * 64 + sq2) = bishop
      r.attack(ROOK * 64 + sq2) = rook
      r.attack(QUEEN * 64 + sq2) = rook | bishop
      sq2 += 1
    }
    forgetPlaces(r)
  }

  private def rowsMade(r: Region, row: Int): Boolean = {
    return r.made(row) == r.stamp
  }

  // The rows of the tables for one man (index, on sq): the walk from its square, move by move.
  private def makeRows(r: Region, index: Int, sq: Int): Unit = {
    val from = index * 64 + sq
    var open = ~(r.wp | r.bp)
    var seen = bit(sq)
    var hits = r.attack(from)
    r.made(from) = r.stamp
    if (index == MATER_KING || index == OTHER_KING) {   // a king never steps where a pawn attacks
      val white = (index == MATER_KING) == (r.mater == WHITE)
      open &= ~(if (white) pawnHits(r.bp, false) else pawnHits(r.wp, true))
    }
    var to2 = 0
    while (to2 < 64) {
      r.moves(from * 64 + to2) = FAR.toByte
      to2 += 1
    }
    r.moves(from * 64 + sq) = 0
    r.reach(from * LEVELS) = seen
    r.hits(from * LEVELS) = hits
    var m = 1
    while (m <= r.depth) {
      var fresh = hits & open & ~seen
      seen |= fresh
      while (fresh != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(fresh)
        fresh &= fresh - 1L
        hits |= r.attack(index * 64 + to)
        r.moves(from * 64 + to) = m.toByte
      }
      r.reach(from * LEVELS + m) = seen
      r.hits(from * LEVELS + m) = hits
      m += 1
    }
  }

  // The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
  private def makeFront(r: Region, index: Int, sq: Int, k: Int): Int = {
    if (r.frontsUsed + 600 > r.frontsSize) {
      r.fronts = java.util.Arrays.copyOf(r.fronts, 2 * r.frontsSize)
      r.frontsSize *= 2
    }
    val at = r.frontsUsed
    var end = at + 1
    var all = 0
    val from = (index * 64 + sq) * LEVELS
    // a man never stands on k, and the mater's king neither gives the check nor stands next to k
    val net = if (index == MATER_KING) r.net(k) & ~bit(k) else r.net(k)
    var before = 0L
    var useful = 0L   // the squares it covers something from
    var rest = net
    while (rest != 0L) {
      useful |= r.attack(index * 64 + java.lang.Long.numberOfTrailingZeros(rest))
      rest &= rest - 1L
    }
    useful &= (if (index == MATER_KING) ~kingFrom(k) & ~bit(k) else ~bit(k))
    var m = 0
    while (m <= r.depth) {
      var squares = r.reach(from + m) & ~before & useful
      before = r.reach(from + m)
      while (squares != 0L) {
        var w = r.attack(index * 64 + java.lang.Long.numberOfTrailingZeros(squares)) & net
        var mask = 0
        squares &= squares - 1L
        while (w != 0L) {
          mask |= 1 << r.slot(k * 64 + java.lang.Long.numberOfTrailingZeros(w)).toInt
          w &= w - 1L
        }
        var useless = false
        var i = at + 1
        while (i < end) {
          if ((r.fronts(i) & mask) == mask) {
            useless = true
          }
          i += 1
        }
        if (!useless) {
          var kept = at + 1   // drop the ways of the same cost that cover less
          var i2 = at + 1
          while (i2 < end) {
            val way = r.fronts(i2)
            if (!((way >> 9) == m && (way & 511 & ~mask) == 0)) {
              r.fronts(kept) = way
              kept += 1
            }
            i2 += 1
          }
          r.fronts(kept) = (m << 9) | mask
          end = kept + 1
          all |= mask
        }
      }
      m += 1
    }
    r.fronts(at) = all
    r.fronts(end) = -1
    r.frontsUsed = end + 1
    r.frontAt((index * 64 + sq) * 64 + k) = at
    return at
  }

  // The searches under a move rule (section 11 has the others): one region at a time.
  final class Clock {
    val regions = Array(new Region, new Region)   // the last region of each mater: 0 Black, 1 White
    var region: Region = _
    val materIndex = new Array[Int](16)   // the men on the board now, but the pawns
    val materSquare = new Array[Int](16)
    var materMen = 0
    val helperIndex = new Array[Int](16)
    val helperSquare = new Array[Int](16)
    var helpers = 0
    var king = 0
    val pushes = new Array[Long](2)   // by colour: where its pawns can step, what they attack, the pawns worth taking
    val pawnsHit = new Array[Long](2)
    val prey = new Array[Long](2)
    val pawnTakes = new Array[Boolean](2)   // can one of its pawns take a pawn; is a man worth taking
    val victim = new Array[Boolean](16)
    val found = new Array[Int](256)   // the list being made; no way of this many moves or more can add to it
    var foundCount = 0
    var limit = 0
    val front = new Array[Int](16)   // the men's fronts, and all that the men from each on can cover
    val beyond = new Array[Int](17)
  }

  // Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
  private def addGap(c: Clock, cost: Int, open: Int): Unit = {
    var n = 0
    var i = 0
    while (i < c.foundCount) {
      if ((c.found(i) >> 9) <= cost && (c.found(i) & 511 & ~open) == 0) {
        return
      }
      i += 1
    }
    var i2 = 0
    while (i2 < c.foundCount) {
      val gap = c.found(i2)
      if (!((gap >> 9) >= cost && (open & ~gap) == 0)) {
        c.found(n) = gap
        n += 1
      }
      i2 += 1
    }
    c.found(n) = (cost << 9) | open
    c.foundCount = n + 1
    if (open == 0) {
      c.limit = cost
    }
  }

  // Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
  private def mayLeave(c: Clock, open: Int): Boolean = {
    return (open & 1) == 0 && bitsIn(open).toInt <= c.helpers
  }

  // Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
  private def coverNet(c: Clock, whole: Int, j: Int, cost: Int, covered: Int): Unit = {
    val fronts = c.region.fronts
    val best = whole & ~(covered | c.beyond(j))
    var i = c.front(j) + 1
    if (!mayLeave(c, best)) {
      return
    }
    var f = 0
    while (f < c.foundCount) {
      if ((c.found(f) >> 9) <= cost && (c.found(f) & 511 & ~best) == 0) {
        return
      }
      f += 1
    }
    if (j == c.materMen - 1) {
      if (mayLeave(c, whole & ~covered)) {
        addGap(c, cost, whole & ~covered)
      }
      while (fronts(i) >= 0 && cost + (fronts(i) >> 9) < c.limit) {
        val open = whole & ~(covered | fronts(i))
        if (mayLeave(c, open)) {
          addGap(c, cost + (fronts(i) >> 9), open)
        }
        i += 1
      }
      return
    }
    coverNet(c, whole, j + 1, cost, covered)
    while (fronts(i) >= 0 && cost + (fronts(i) >> 9) < c.limit) {
      coverNet(c, whole, j + 1, cost + (fronts(i) >> 9), covered | (fronts(i) & 511))
      i += 1
    }
  }

  // Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
  private def makeGaps(c: Clock, place: Int, k: Int): Boolean = {
    val r = c.region
    val whole = r.whole(k)
    c.foundCount = 0
    c.limit = r.depth + 1
    c.beyond(c.materMen) = 0
    var j2 = c.materMen - 1
    while (j2 >= 0) {
      var at = r.frontAt((c.materIndex(j2) * 64 + c.materSquare(j2)) * 64 + k)
      if (at < r.firstFront) {
        at = makeFront(r, c.materIndex(j2), c.materSquare(j2), k)
      }
      c.front(j2) = at
      c.beyond(j2) = c.beyond(j2 + 1) | r.fronts(at)
      j2 -= 1
    }
    if (c.materMen <= EXACT_MEN) {
      coverNet(c, whole, 0, 0, 0)
    } else {
      var m = 0
      while (m <= r.depth) {
        var open = whole
        var j3 = 0
        while (j3 < c.materMen) {
          var i = c.front(j3) + 1
          while (r.fronts(i) >= 0 && (r.fronts(i) >> 9) <= m) {
            open &= ~r.fronts(i)
            i += 1
          }
          j3 += 1
        }
        if (mayLeave(c, open)) {
          addGap(c, m, open)
        }
        m += 1
      }
    }
    if (c.foundCount == 0) {
      return false
    }
    if (r.gapsUsed + 257 > r.gapsSize) {
      r.gaps = java.util.Arrays.copyOf(r.gaps, 2 * r.gapsSize)
      r.gapsSize *= 2
    }
    r.gapAt(place * 64 + k) = r.gapsUsed
    var i2 = 0   // the cheapest first
    while (i2 < c.foundCount) {
      val gap = c.found(i2)
      var j = r.gapsUsed + i2
      while (j > r.gapsUsed && r.gaps(j - 1) > gap) {
        r.gaps(j) = r.gaps(j - 1)
        j -= 1
      }
      r.gaps(j) = gap
      i2 += 1
    }
    r.gapsUsed += c.foundCount
    r.gaps(r.gapsUsed) = -1
    r.gapsUsed += 1
    return true
  }

  private def placeHash(a: Long, b: Long, c: Long): Int = {
    return (((a ^ ((b << 21) | (b >>> 43)) ^ ((c << 42) | (c >>> 22))) * -0x61C8864680B583EBL) >>> 33).toInt
  }

  // The number of the placement of the mater's men.
  private def findPlace(r: Region, a: Long, b: Long, c: Long): Int = {
    var last = 2 * r.placesSize - 1
    var slot = placeHash(a, b, c) & last
    while (r.placeSlots(slot) >= r.firstPlace) {
      val number = r.placeSlots(slot) - r.firstPlace
      val i = PLACE * number
      if (r.places(i) == a && r.places(i + 1) == b && r.places(i + 2) == c) {
        return number
      }
      slot = (slot + 1) & last
    }
    if (r.placesUsed == r.placesSize) {
      if (r.placesSize == MAX_PLACES) {
        forgetPlaces(r)
      } else {
        val size = r.placesSize
        r.placesSize = 2 * size
        r.places = java.util.Arrays.copyOf(r.places, 2 * PLACE * size)
        r.gapAt = java.util.Arrays.copyOf(r.gapAt, 128 * size)
        r.placeSlots = new Array[Int](4 * size)
        last = 4 * size - 1
        var i2 = 0
        while (i2 < size) {
          val x = r.places(PLACE * i2)
          val y = r.places(PLACE * i2 + 1)
          val z = r.places(PLACE * i2 + 2)
          slot = placeHash(x, y, z) & last
          while (r.placeSlots(slot) != 0) {
            slot = (slot + 1) & last
          }
          r.placeSlots(slot) = r.firstPlace + i2
          i2 += 1
        }
      }
      return findPlace(r, a, b, c)
    }
    val place = r.placesUsed
    val at = PLACE * place
    r.places(at) = a
    r.places(at + 1) = b
    r.places(at + 2) = c
    r.places(at + 3) = 0L
    r.places(at + 4) = 0L
    r.placeSlots(slot) = r.firstPlace + place
    r.placesUsed += 1
    return place
  }

  // Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
  private def helpersStand(c: Clock, k: Int, open: Int, used: Int, moves: Int): Boolean = {
    if (open == 0) {
      return true
    }
    val r = c.region
    val number = java.lang.Long.numberOfTrailingZeros(open.toLong)
    val sq = r.flight(k * 9 + number).toInt
    var j = 0
    while (j < c.helpers) {
      val need = r.moves((c.helperIndex(j) * 64 + c.helperSquare(j)) * 64 + sq).toInt
      if (((used >> j) & 1) == 0 && need <= moves && helpersStand(c, k, open & (open - 1), used | (1 << j), moves - need)) {
        return true
      }
      j += 1
    }
    return false
  }

  // Can the side asked about be mated within `left` plies?
  private def mateInTime(c: Clock, p: Position, left: Int): Boolean = {
    val r = c.region
    val materMoves = p.side == r.mater
    val most = if (materMoves) (left + 1) >> 1 else left >> 1   // the moves each side has
    val own = if (materMoves) most - 1 else most
    if (most < 1) {
      return false
    }
    var checks = 0L   // the squares some man may attack by then: any but the king, any
    var covered = 0L
    var j = 0
    while (j < c.materMen) {
      val hits = r.hits((c.materIndex(j) * 64 + c.materSquare(j)) * LEVELS + most)
      if (c.materIndex(j) != MATER_KING) {
        checks |= hits
      }
      covered |= hits
      j += 1
    }
    var squares = r.reach(c.king * LEVELS + own) & r.kings & checks
    if (squares == 0L) {
      return false
    }
    val b = p.bb
    val m = r.mater
    val queens = b(m | QUEEN)
    val rooks = b(m | ROOK)
    val bishops = b(m | BISHOP)
    val knights = b(m | KNIGHT)
    val king = b(m | KING)
    val place = findPlace(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king)
    val at = PLACE * place
    squares &= ~r.places(at + 4)
    while (squares != 0L) {
      val k = java.lang.Long.numberOfTrailingZeros(squares)
      val open = r.net(k) & ~covered
      squares &= squares - 1L
      if (!(open != 0L && (c.helpers == 0 || (several(open) && java.lang.Long.bitCount(open) > c.helpers)))) {
        if ((r.places(at + 3) & bit(k)) == 0L) {
          r.places(at + 3) |= bit(k)
          if (!makeGaps(c, place, k)) {
            r.places(at + 4) |= bit(k)
          }
        }
        if (!((r.places(at + 4) & bit(k)) != 0L)) {
          var i = r.gapAt(place * 64 + k)
          val spare = own - r.moves(c.king * 64 + k).toInt
          while (r.gaps(i) >= 0 && (r.gaps(i) >> 9) <= most) {
            if (helpersStand(c, k, r.gaps(i) & 511, 0, spare)) {
              return true
            }
            i += 1
          }
        }
      }
    }
    return false
  }

  // Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
  private def exitInTime(c: Clock, p: Position, left: Int): Boolean = {
    val r = c.region
    val us = p.side >> 3
    if (p.enPassant != NO_SQUARE) {
      return true
    }
    if (left >= 2 && ((c.pushes(0) | c.pushes(1)) != 0L || c.pawnTakes(0) || c.pawnTakes(1))) {
      return true
    }
    if ((c.pushes(us) & ~occupied(p)) != 0L || c.pawnTakes(us)) {
      return true
    }
    var by = 0
    while (by < 2) {
      // the moves of the side that takes, and those of the other one before the last of them
      val most = if (by == us) (left + 1) >> 1 else left >> 1
      val other = if (by == us) most - 1 else most
      if (!(most < 1)) {
        val mater = (by << 3) == r.mater
        var met = 0L   // where a man worth taking may stand by then
        val menTaken = if (mater) c.helpers else c.materMen
        val menTaking = if (mater) c.materMen else c.helpers
        var j = 0
        while (j < menTaken) {
          val index = if (mater) c.helperIndex(j) else c.materIndex(j)
          val sq = if (mater) c.helperSquare(j) else c.materSquare(j)
          if (index != MATER_KING && c.victim((if (by == 0) WHITE else BLACK) | index)) {
            met |= r.reach((index * 64 + sq) * LEVELS + other)
          }
          j += 1
        }
        if ((met & c.pawnsHit(by)) != 0L) {
          return true
        }
        var j2 = 0
        while (j2 < menTaking) {
          val index = if (mater) c.materIndex(j2) else c.helperIndex(j2)
          val sq = if (mater) c.materSquare(j2) else c.helperSquare(j2)
          val row = index * 64 + sq
          if ((r.reach(row * LEVELS + most) & met & ~bit(sq)) != 0L || (r.hits(row * LEVELS + most - 1) & c.prey(by)) != 0L) {
            return true
          }
          j2 += 1
        }
        if (!mater) {
          if ((r.reach(c.king * LEVELS + most) & met & ~bit(c.king)) != 0L || (r.hits(c.king * LEVELS + most - 1) & c.prey(by)) != 0L) {
            return true
          }
        }
      }
      by += 1
    }
    return false
  }

  // Can a mate or an exit still come in the `left` plies before the rule ends the game?
  private def inTime(c: Clock, p: Position, left: Int): Boolean = {
    val r = c.region
    var mater = men(p, r.mater) & ~men(p, r.mater | PAWN)
    var others = men(p, r.mater ^ WHITE) & ~men(p, (r.mater ^ WHITE) | PAWN)
    c.materMen = 0
    while (mater != 0L) {
      val sq = java.lang.Long.numberOfTrailingZeros(mater)
      var kind = p.board(sq).toInt & 7
      mater &= mater - 1L
      if (kind == KING) {
        kind = MATER_KING
      }
      if (!rowsMade(r, kind * 64 + sq)) {
        makeRows(r, kind, sq)
      }
      c.materIndex(c.materMen) = kind
      c.materSquare(c.materMen) = sq
      c.materMen += 1
    }
    c.helpers = 0
    while (others != 0L) {
      val sq = java.lang.Long.numberOfTrailingZeros(others)
      var kind = p.board(sq).toInt & 7
      others &= others - 1L
      if (kind == KING) {
        kind = OTHER_KING
      }
      if (!rowsMade(r, kind * 64 + sq)) {
        makeRows(r, kind, sq)
      }
      if (kind == OTHER_KING) {
        c.king = sq
      } else {
        c.helperIndex(c.helpers) = kind
        c.helperSquare(c.helpers) = sq
        c.helpers += 1
      }
    }
    return exitInTime(c, p, left) || mateInTime(c, p, left)
  }

  // Does taking this man leave the mater without the material to mate?
  private def deadWithout(p: Position, mater: Int, man: Int): Boolean = {
    var q = java.lang.Long.bitCount(men(p, mater | QUEEN))
    var r = java.lang.Long.bitCount(men(p, mater | ROOK))
    var b = java.lang.Long.bitCount(men(p, mater | BISHOP))
    var n = java.lang.Long.bitCount(men(p, mater | KNIGHT))
    var pawns = java.lang.Long.bitCount(men(p, mater | PAWN))
    var others = java.lang.Long.bitCount(men(p, mater ^ WHITE)) - 1
    if ((man & WHITE) != mater) {
      others -= 1
    } else if ((man & 7) == PAWN) {
      pawns -= 1
    } else if ((man & 7) == KNIGHT) {
      n -= 1
    } else if ((man & 7) == BISHOP) {
      b -= 1
    } else if ((man & 7) == ROOK) {
      r -= 1
    } else {
      q -= 1
    }
    if (q + r + b + n + pawns == 0) {
      return true
    }
    return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0
  }

  // Gets the clock ready for a search from p.
  private def clockOpen(c: Clock, p: Position, mater: Int, left: Int): Unit = {
    val wp = men(p, WHITE | PAWN)
    val bp = men(p, BLACK | PAWN)
    val pawns = wp | bp
    val other = mater ^ WHITE
    val helpers = java.lang.Long.bitCount(men(p, other) & ~men(p, other | PAWN)) - 1
    val depth = (left + 1) >> 1
    val r = c.regions(mater >> 3)
    if (!r.started) {
      regionStart(r)
    }
    c.region = r
    if (r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth) {
      regionOpen(r, wp, bp, mater, helpers, depth)
    } else if (r.helpers != helpers) {
      r.helpers = helpers
      forgetPlaces(r)
    }
    var i = 0
    while (i < 2) {
      val white = i == 1
      val own = if (white) wp else bp
      val enemies = if (white) bp else wp
      val enemyPawn = if (white) BLACK | PAWN else WHITE | PAWN
      val worth = enemies != 0L && !deadWithout(p, mater, enemyPawn)
      c.pushes(i) = ahead(own, white) & ~pawns
      c.pawnsHit(i) = pawnHits(own, white)
      c.prey(i) = if (worth) enemies else 0L
      c.pawnTakes(i) = (c.pawnsHit(i) & c.prey(i)) != 0L
      var kind = QUEEN
      while (kind <= BISHOP) {
        val man = (i << 3) | kind
        c.victim(man) = men(p, man) != 0L && !deadWithout(p, mater, man)
        kind += 1
      }
      i += 1
    }
  }

  // ==== 11. The searches ====

  // The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  // to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  // met before, and where the static tests prove the side.
  final val DOMINO_PLIES = 3
  final val DOMINO_MOVES = 10
  final val DEEP_PLIES = 9
  final val DEEP_MOVES = 5000
  final val RULE_MOVES = 200000
  final val MAX_DEPTH = 48

  // What a proof rests on, or why there is none.
  final val MATERIAL = 0
  final val LOCK = 1
  final val DOMINO = 2
  final val STUCK = 3
  final val DEEP = 4
  final val RULES = 5
  final val MATE = 6
  final val HORIZON = 7
  final val BUDGET = 8
  final val NOTHING = 9
  val REASON_NAMES: Array[String] = Array(
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
  )

  // The memory of the searches; one is enough for any number of them, one after another.
  final class Search {
    val position = new Position
    val code = new Array[Long](4)   // of the position a search stands at
    val seen = new PositionSet
    var flagged = 0   // one side: the search's budget left and why it failed
    var budget = 0
    var failure = 0
    val budgets = new Array[Int](2)   // both sides at once: the same for each, and the sides whose search failed
    val failures = new Array[Int](2)
    var dead = 0
    val drawn = new PositionSet   // the positions where the repetition rule ends the game
    var useDrawn = false   // are there any; does the search running now stop at them
    var heedDrawn = false
    val clock = new Clock
    val rulePosition = new Position   // the search under a move rule
    val ruleSeen = new PositionSet   // positions met, with their clocks; exits proven
    val ruleDead = new PositionSet
    val ruleTargets = new Array[Long](768)
    val ruleFrom = new Array[Int](768)
    var ruleFlagged = 0
    var ruleBudget = 0
    var ruleFailure = 0
    var moveRule = 0
    var bounded = false   // no castling rights left
    var moves = 0   // the moves played for the last answer
  }

  // The static tests that a move can change, asked after it while no en passant square stands.
  private def testsAfter(p: Position, checked: Boolean, kind: Int, to: Int, flags: Int): Int = {
    val capture = (p.board(to).toInt != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0
    var tests = if (capture || (flags & FLAG_PROMOTION) != 0) TEST_MATERIAL else 0
    if (capture || kind == PAWN || p.enPassant != NO_SQUARE || checked) {
      tests |= TEST_LOCK
    }
    return tests
  }

  private def fails(s: Search, why: Int): Boolean = {
    s.failure = why
    return false
  }

  private def domino(s: Search, depth: Int, tests: Int): Boolean = {
    val p = s.position
    writeCode(p, s.code, 0)
    if (s.heedDrawn && setHas(s.drawn, s.code, 0)) {
      return true   // the repetition rule ends the game
    }
    if (setPut(s.seen, s.code, 0, 0) >= 0) {
      return true   // met before: looked at there
    }
    if (tests != 0 && staticTests(p, askBit(s.flagged), tests) != 0) {
      return true
    }
    if (depth == 0) {
      val stands = standing(p)
      if (stands == PLAYING) {
        return fails(s, HORIZON)
      }
      return if (stands == MATED && p.side == s.flagged) fails(s, MATE) else true
    }
    val c = new Context
    look(p, c)
    val checked = c.checks > 0 && pawnCheck(p)
    var any = false
    var own = men(p, p.side) & ~stuckPawns(p)
    while (own != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(own)
      val kind = p.board(from).toInt & 7
      var targets = targetsOf(p, from, c)
      own &= own - 1L
      if (targets != 0L) {
        any = true
      }
      while (targets != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(targets)
        val flags = flagsOf(p, kind, from, to)
        val choices = if ((flags & FLAG_PROMOTION) != 0) 4 else 1
        val next = testsAfter(p, checked, kind, to, flags)
        targets &= targets - 1L
        var i = 0
        while (i < choices) {
          if (s.budget <= 0) {
            return fails(s, BUDGET)
          }
          s.budget -= 1
          val undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS(i).toInt)
          val ok = domino(s, depth - 1, if (p.enPassant == NO_SQUARE) next else 0)
          unmake(p, undo)
          if (!ok) {
            return false
          }
          i += 1
        }
      }
    }
    return if (!any && p.side == s.flagged && c.checks > 0) fails(s, MATE) else true
  }

  // The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
  // stands as before when it is done.
  private def run(s: Search, flagged: Int, plies: Int, budget: Int): Boolean = {
    setClear(s.seen)
    s.flagged = flagged
    s.budget = budget
    s.failure = NOTHING
    return domino(s, plies, 0)
  }

  // Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
  // keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
  private def failBoth(s: Search, sides: Int, why: Int): Unit = {
    val m = sides & ~s.dead
    if ((m & ASK_WHITE) != 0) {
      s.failures(0) = why
    }
    if ((m & ASK_BLACK) != 0) {
      s.failures(1) = why
    }
    s.dead |= m
  }

  // One more move for the sides in live: those that can pay for it.
  private def pay(s: Search, live: Int): Int = {
    var spent = 0
    var i = 0
    while (i < 2) {
      if (!(((live >> i) & 1) == 0)) {
        if (s.budgets(i) <= 0) {
          spent |= 1 << i
        } else {
          s.budgets(i) -= 1
        }
      }
      i += 1
    }
    if (spent != 0) {
      failBoth(s, spent, BUDGET)
    }
    return live & ~spent
  }

  private def dominoBoth(s: Search, depth: Int, live0: Int, tests: Int): Unit = {
    var live = live0
    val p = s.position
    writeCode(p, s.code, 0)
    val met = setPut(s.seen, s.code, 0, live)
    if (met >= 0) {
      live &= ~met
      if (live == 0) {
        return
      }
      setTag(s.seen, s.code, 0, met | live)
    }
    if (tests != 0) {
      live &= ~staticTests(p, live, tests)
    }
    if (live == 0) {
      return
    }
    val mated = askBit(p.side)
    if (depth == 0) {
      val stands = standing(p)
      if (stands == PLAYING) {
        failBoth(s, live, HORIZON)
      } else if (stands == MATED) {
        failBoth(s, live & mated, MATE)
      }
      return
    }
    val c = new Context
    look(p, c)
    val checked = c.checks > 0 && pawnCheck(p)
    var any = false
    var own = men(p, p.side) & ~stuckPawns(p)
    while (own != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(own)
      val kind = p.board(from).toInt & 7
      var targets = targetsOf(p, from, c)
      own &= own - 1L
      if (targets != 0L) {
        any = true
      }
      while (targets != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(targets)
        val flags = flagsOf(p, kind, from, to)
        val choices = if ((flags & FLAG_PROMOTION) != 0) 4 else 1
        val next = testsAfter(p, checked, kind, to, flags)
        targets &= targets - 1L
        var i = 0
        while (i < choices) {
          live = pay(s, live)
          if (live == 0) {
            return
          }
          val undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS(i).toInt)
          dominoBoth(s, depth - 1, live, if (p.enPassant == NO_SQUARE) next else 0)
          unmake(p, undo)
          live &= ~s.dead
          if (live == 0) {
            return
          }
          i += 1
        }
      }
    }
    if (!any && c.checks > 0) {
      failBoth(s, live & mated, MATE)
    }
  }

  // Of the sides in ask, those the searches from p prove.
  private def runBoth(s: Search, p: Position, ask: Int, plies: Int, budget: Int): Int = {
    copyPosition(s.position, p)
    if (ask == ASK_WHITE || ask == ASK_BLACK) {
      val proven = run(s, if (ask == ASK_WHITE) WHITE else BLACK, plies, budget)
      s.failures(ask >> 1) = s.failure
      return if (proven) ask else 0
    }
    setClear(s.seen)
    s.budgets(0) = budget
    s.budgets(1) = budget
    s.failures(0) = NOTHING
    s.failures(1) = NOTHING
    s.dead = 0
    dominoBoth(s, plies, ask, 0)
    return ask & ~s.dead
  }

  // The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
  private def exitIsDead(s: Search): Boolean = {
    val p = s.rulePosition
    val flagged = s.ruleFlagged
    writeCode(p, s.code, 0)
    if (setHas(s.ruleDead, s.code, 0)) {
      return true
    }
    var proven = staticTests(p, askBit(flagged), TEST_BOTH) != 0 || stalematedSide(p, flagged)
    if (!proven) {
      copyPosition(s.position, p)
      proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
      s.ruleBudget -= DOMINO_MOVES - s.budget
      if (!proven && s.failure != MATE) {
        proven = stuckMater(p, flagged)
        if (!proven) {
          proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
          s.ruleBudget -= DEEP_MOVES - s.budget
        }
      }
    }
    if (!proven) {
      return false
    }
    writeCode(p, s.code, 0)
    setPut(s.ruleDead, s.code, 0, 0)
    return true
  }

  // Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
  private def ruleMove(s: Search, ply: Int, move: Int, isExit: Boolean): Boolean = {
    val p = s.rulePosition
    val choices = if (((move >> 12) & FLAG_PROMOTION) != 0) 4 else 1
    var i = 0
    while (i < choices) {
      if (s.ruleBudget <= 0) {
        s.ruleFailure = BUDGET
        return true
      }
      s.ruleBudget -= 1
      val undo = make(p, move, PROMOTIONS(i).toInt)
      var hit = false
      if (p.side == s.ruleFlagged && inCheck(p) && standing(p) == MATED) {
        s.ruleFailure = MATE
        hit = true
      } else if (!isExit) {
        hit = ruleHits(s, ply + 1)
      } else if (!exitIsDead(s)) {
        s.ruleFailure = HORIZON
        hit = true
      }
      unmake(p, undo)
      if (hit) {
        return true
      }
      i += 1
    }
    return false
  }

  // The search under a move rule: depth first through the region, the exits of each position first, cut where the
  // rule or repetition ends the game and where the clock's bound says that nothing can come in time.
  private def ruleHits(s: Search, ply: Int): Boolean = {
    val p = s.rulePosition
    writeCode(p, s.code, 0)
    if (s.useDrawn && setHas(s.drawn, s.code, 0)) {
      return false
    }
    val met = setPut(s.ruleSeen, s.code, 0, p.halfmove)
    if (met >= 0) {   // met before: again only with a lower clock
      if (met <= p.halfmove) {
        return false
      }
      setTag(s.ruleSeen, s.code, 0, p.halfmove)
    }
    val left = s.moveRule - p.halfmove
    if (left <= 0) {
      return false
    }
    if (s.bounded && !inTime(s.clock, p, left)) {
      return false
    }
    val c = new Context
    look(p, c)
    var n = 16 * ply
    var own = men(p, p.side) & ~stuckPawns(p)
    val enemies = men(p, p.side ^ WHITE)
    while (own != 0L) {
      val from = java.lang.Long.numberOfTrailingZeros(own)
      own &= own - 1L
      s.ruleFrom(n) = from
      s.ruleTargets(n) = targetsOf(p, from, c)
      n += 1
    }
    var i = 16 * ply
    while (i < n) {
      val from = s.ruleFrom(i)
      val kind = p.board(from).toInt & 7
      var targets = if (kind == PAWN) s.ruleTargets(i) else s.ruleTargets(i) & enemies
      while (targets != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(targets)
        targets &= targets - 1L
        if (ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), true)) {
          return true
        }
      }
      i += 1
    }
    var i2 = 16 * ply
    while (i2 < n) {
      val from = s.ruleFrom(i2)
      val kind = p.board(from).toInt & 7
      var targets = if (kind == PAWN) 0L else s.ruleTargets(i2) & ~enemies
      while (targets != 0L) {
        val to = java.lang.Long.numberOfTrailingZeros(targets)
        targets &= targets - 1L
        if (ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), false)) {
          return true
        }
      }
      i2 += 1
    }
    return false
  }

  // The searches again under the rules, for a side they left open without them (first: why the first one failed). True
  // when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
  private def runRules(s: Search, p: Position, flagged: Int, moveRule: Int, first: Int): Boolean = {
    var proven = false
    if (moveRule > 0 && p.halfmove + MAX_LEFT >= moveRule) {
      val stands = standing(p)
      copyPosition(s.rulePosition, p)
      setClear(s.ruleSeen)
      setClear(s.ruleDead)
      s.ruleFlagged = flagged
      s.ruleBudget = RULE_MOVES
      s.ruleFailure = NOTHING
      s.moveRule = moveRule
      s.bounded = p.castling == 0
      if (stands != PLAYING) {
        proven = p.side != flagged || stands == STALEMATED
        if (!proven) {
          s.ruleFailure = MATE
        }
      } else {
        clockOpen(s.clock, p, flagged ^ WHITE, moveRule - p.halfmove)
        proven = !ruleHits(s, 0)
      }
      s.moves += RULE_MOVES - (if (s.ruleBudget > 0) s.ruleBudget else 0)
      s.failure = s.ruleFailure
    } else if (s.useDrawn) {
      val budget = if (first == MATE) DOMINO_MOVES else DEEP_MOVES
      copyPosition(s.position, p)
      s.heedDrawn = true
      proven = run(s, flagged, DEEP_PLIES, budget)
      s.heedDrawn = false
      s.moves += budget - s.budget
    }
    return proven
  }

  // ==== 12. The ladder ====

  // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
  final class Proof {
    var proven = false
    var reason = 0
    var moves = 0
  }

  private def answer(s: Search, proven: Boolean, reason: Int): Proof = {
    val a = new Proof
    a.proven = proven
    a.reason = reason
    a.moves = s.moves
    return a
  }

  // Can White (white = true) or Black never be mated from p, whatever legal moves are played?
  def cannotBeMated(s: Search, p: Position, white: Boolean, moveRule: Int): Proof = {
    val flagged = if (white) WHITE else BLACK
    s.moves = 0
    if (materialTest(p, flagged)) {
      return answer(s, true, MATERIAL)
    }
    if (lockTest(p, askBit(flagged)) != 0) {
      return answer(s, true, LOCK)
    }
    if (stalematedSide(p, flagged)) {
      return answer(s, true, LOCK)
    }
    copyPosition(s.position, p)
    var proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if (proven) {
      return answer(s, true, DOMINO)
    }
    val first = s.failure
    if (first != MATE) {
      if (stuckMater(p, flagged)) {
        return answer(s, true, STUCK)
      }
      proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
      s.moves += DEEP_MOVES - s.budget
      if (proven) {
        return answer(s, true, DEEP)
      }
    }
    s.useDrawn = false
    proven = runRules(s, p, flagged, moveRule, first)
    if (proven) {
      return answer(s, true, RULES)
    }
    return answer(s, false, s.failure)
  }

  // ==== 13. Reading a FEN ====

  // Why a FEN is refused; 0: it is read.
  final val READ = 0
  final val SYNTAX = 1
  final val KINGS = 2
  final val PAWN_RANK = 3
  final val OPPONENT_IN_CHECK = 4
  final val PAWNS = 5
  final val PIECES = 6
  final val PROMOTED = 7
  final val CAPTURES = 8
  final val CHECKS = 9
  private val FEN_ERRORS: Array[String] = Array(
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
  )

  // Puts a man (or 0) on a square and returns the one that was there.
  private def put(p: Position, sq: Int, man: Int): Int = {
    val before = p.board(sq).toInt
    if (before != 0) {
      p.bb(before) ^= bit(sq)
      p.bb(before & WHITE) ^= bit(sq)
    }
    if (man != 0) {
      p.bb(man) |= bit(sq)
      p.bb(man & WHITE) |= bit(sq)
    }
    p.board(sq) = man.toByte
    return before
  }

  // Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
  // pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
  // side has lost men.
  private def beyond(n: Int, start: Int): Int = {
    return if (n > start) n - start else 0
  }

  private def materialProblem(p: Position): Int = {
    var i = 0
    while (i < 2) {
      val us = if (i == 0) WHITE else BLACK
      val pawns = java.lang.Long.bitCount(men(p, us | PAWN))
      val bishops = men(p, us | BISHOP)
      val extra = beyond(java.lang.Long.bitCount(men(p, us | QUEEN)), 1) + beyond(java.lang.Long.bitCount(men(p, us | ROOK)), 2) + beyond(java.lang.Long.bitCount(men(p, us | KNIGHT)), 2) + beyond(java.lang.Long.bitCount(bishops & DARK_SQUARES), 1) + beyond(java.lang.Long.bitCount(bishops & ~DARK_SQUARES), 1)
      if (pawns > 8) {
        return PAWNS
      }
      if (java.lang.Long.bitCount(men(p, us)) > 16) {
        return PIECES
      }
      if (extra > 8 - pawns) {
        return PROMOTED
      }
      i += 1
    }
    val fewest = new Array[Int](9)   // [j]: the fewest file changes for the pawns so far, from the first j starting files
    var i2 = 0
    while (i2 < 2) {
      val us = if (i2 == 0) WHITE else BLACK
      val pawns = men(p, us | PAWN)
      var pawnFile = FILE_A
      if (!((north(fillNorth(pawns, ALL)) & pawns) == 0L)) {   // no two on one file: each may have stayed on its own
        var j = 0
        while (j < 9) {
          fewest(j) = 0
          j += 1
        }
        var file = 0
        while (file < 8) {
          val n = java.lang.Long.bitCount(pawns & pawnFile)
          pawnFile = pawnFile << 1
          var one = 0
          while (one < n) {
            var left = fewest(0)
            fewest(0) = 99
            var j2 = 1
            while (j2 < 9) {
              val away = if (file > j2 - 1) file - (j2 - 1) else j2 - 1 - file
              val here = left + away
              left = fewest(j2)
              fewest(j2) = if (here < fewest(j2 - 1)) here else fewest(j2 - 1)
              j2 += 1
            }
            one += 1
          }
          file += 1
        }
        if (fewest(8) > 16 - java.lang.Long.bitCount(men(p, us ^ WHITE))) {
          return CAPTURES
        }
      }
      i2 += 1
    }
    return READ
  }

  // The men that check the king on `king`, of colour by.
  private def checkers(p: Position, king: Int, by: Int): Long = {
    val occ = occupied(p)
    val queens = men(p, by | QUEEN)
    return ((if (by == WHITE) blackPawnFrom(king) else whitePawnFrom(king)) & men(p, by | PAWN)) | (knightFrom(king) & men(p, by | KNIGHT)) | (rookFrom(king, occ) & (men(p, by | ROOK) | queens)) | (bishopFrom(king, occ) & (men(p, by | BISHOP) | queens))
  }

  // Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
  private def safeWith(p: Position, a: Int, manA: Int, b: Int, manB: Int, c: Int, manC: Int): Boolean = {
    val oldA = put(p, a, manA)
    val oldB = put(p, b, manB)
    val oldC = if (c >= 0) put(p, c, manC) else 0
    val safe = !inCheck(p)
    if (c >= 0) {
      put(p, c, oldC)
    }
    put(p, b, oldB)
    put(p, a, oldA)
    return safe
  }

  // Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
  private def answersAll(king: Int, checking: Long, s: Int, filled: Long): Boolean = {
    var rest = checking & ~bit(s)
    while (rest != 0L) {
      if ((between((king << 6) | java.lang.Long.numberOfTrailingZeros(rest)) & filled) == 0L) {
        return false
      }
      rest &= rest - 1L
    }
    return true
  }

  // Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
  // back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
  // the halfmove clock running.
  private def checkExplained(p: Position, enPassant: Int, quiet: Boolean): Boolean = {
    val side = p.side
    val mover = side ^ WHITE
    val king = kingSquare(p, side)
    val white = mover == WHITE
    val up = if (white) 8 else -8
    val first = if (white) 0 else 7
    if (enPassant != NO_SQUARE) {
      return safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0)
    }
    val checking = checkers(p, king, mover)
    var all = men(p, mover)
    val empty = ~occupied(p)
    // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    // pawn that promoted: each only if one is missing
    val missing = java.lang.Long.bitCount(men(p, side)) < 16
    val passant = missing && java.lang.Long.bitCount(men(p, side | PAWN)) < 8
    val promoted = java.lang.Long.bitCount(men(p, mover | PAWN)) < 8
    val taken = if (missing && !quiet) side | KNIGHT else 0
    while (all != 0L) {
      val s = java.lang.Long.numberOfTrailingZeros(all)
      val man = p.board(s).toInt
      val kind = man & 7
      val file = s & 7
      val rank = if (white) s >> 3 else 7 - (s >> 3)
      val one = s - up
      all &= all - 1L
      if (!quiet && (if (kind == PAWN) rank >= 2 else promoted && kind != KING && rank == 7)) {   // a pawn's advance or capture
        val free = (empty & bit(one)) != 0L
        if (free && answersAll(king, checking, s, bit(one)) && safeWith(p, one, mover | PAWN, s, 0, -1, 0)) {
          return true
        }
        if (free && kind == PAWN && rank == 3 && (empty & bit(one - up)) != 0L && answersAll(king, checking, s, bit(one - up)) && safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
          return true
        }
        var sideStep = -1
        while (sideStep <= 1) {
          val x = one + sideStep
          if (!(file + sideStep < 0 || file + sideStep > 7 || (empty & bit(x)) == 0L)) {
            if (taken != 0 && answersAll(king, checking, s, bit(x)) && safeWith(p, x, mover | PAWN, s, taken, -1, 0)) {
              return true
            }
            if (kind == PAWN && passant && rank == 5 && free && answersAll(king, checking, s, bit(x) | bit(one)) && safeWith(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
              return true
            }
          }
          sideStep += 2
        }
      }
      if (!(kind == PAWN)) {
        var from = kingFrom(s)   // a piece's move
        if (kind == KNIGHT) {
          from = knightFrom(s)
        }
        if (kind == BISHOP) {
          from = bishopFrom(s, occupied(p))
        }
        if (kind == ROOK) {
          from = rookFrom(s, occupied(p))
        }
        if (kind == QUEEN) {
          from = rookFrom(s, occupied(p)) | bishopFrom(s, occupied(p))
        }
        from &= empty
        while (from != 0L) {
          val x = java.lang.Long.numberOfTrailingZeros(from)
          from &= from - 1L
          if (answersAll(king, checking, s, bit(x)) && safeWith(p, x, man, s, taken, -1, 0)) {
            return true
          }
        }
        if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   // castling, from any two files
          val rook = if (file == 6) s - 1 else s + 1
          if (!(p.board(rook).toInt != (mover | ROOK))) {
            var kingFile = 1
            while (kingFile < 7) {
              var rookFile = 0
              while (rookFile < 8) {
                val a = 8 * first + kingFile
                val b = 8 * first + rookFile
                if (!(rookFile == kingFile || (file == 6) != (rookFile > kingFile))) {
                  if (!(((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0L)) {
                    if (!(!answersAll(king, checking, rook, bit(a) | bit(b)))) {
                      put(p, s, 0)
                      put(p, rook, 0)
                      put(p, a, man)
                      put(p, b, mover | ROOK)
                      val safe = !inCheck(p)
                      put(p, a, 0)
                      put(p, b, 0)
                      put(p, s, man)
                      put(p, rook, mover | ROOK)
                      if (safe) {
                        return true
                      }
                    }
                  }
                }
                rookFile += 1
              }
              kingFile += 1
            }
          }
        }
      }
    }
    return false
  }

  // A letter of a FEN: the man it stands for, or 0.
  private def manOf(letter: Int): Int = {
    val small = letter | 32
    val colour = if (letter == small) BLACK else WHITE
    if (small == 'p') {
      return colour | PAWN
    }
    if (small == 'n') {
      return colour | KNIGHT
    }
    if (small == 'b') {
      return colour | BISHOP
    }
    if (small == 'r') {
      return colour | ROOK
    }
    if (small == 'q') {
      return colour | QUEEN
    }
    if (small == 'k') {
      return colour | KING
    }
    return 0
  }

  // The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
  // board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
  // have given: both colours start alike.
  private def readCastling(p: Position, text: Array[Byte], from: Int, to: Int): Unit = {
    var kingFile = -1
    val rookFiles = new Array[Int](2)
    rookFiles(0) = -1
    rookFiles(1) = -1
    p.castling = 0
    var i = from
    while (i < to) {
      val letter = text(i).toInt | 32
      val white = letter != text(i).toInt
      val us = if (white) WHITE else BLACK
      val first = if (white) 0 else 56
      val king = kingSquare(p, us) - first
      var file = -1
      if (!(text(i).toInt == '-' || king < 0 || king > 7)) {
        val rooks = men(p, us | ROOK)
        if (letter == 'k') {
          var f = king + 1
          while (f < 8) {
            if ((rooks & bit(first + f)) != 0L) {
              file = f
            }
            f += 1
          }
        } else if (letter == 'q') {
          var f2 = king - 1
          while (f2 >= 0) {
            if ((rooks & bit(first + f2)) != 0L) {
              file = f2
            }
            f2 -= 1
          }
        } else if (letter >= 'a' && letter <= 'h' && (rooks & bit(first + letter - 'a')) != 0L) {
          file = letter - 'a'
        }
        if (!(file < 0)) {
          val wing = if (file > king) 0 else 1
          if (!((kingFile >= 0 && kingFile != king) || (rookFiles(wing) >= 0 && rookFiles(wing) != file))) {
            kingFile = king
            rookFiles(wing) = file
            val right = (if (white) 0 else 2) + wing
            p.castling |= 1 << right
            p.castlingRook(right) = (first + file).toByte
          }
        }
      }
      i += 1
    }
    var sq = 0
    while (sq < 64) {
      p.rightsAt(sq) = 0
      sq += 1
    }
    if (kingFile >= 0) {
      p.rightsAt(kingFile) = 3
      p.rightsAt(56 + kingFile) = 12
    }
    var wing2 = 0
    while (wing2 < 2) {
      if (!(rookFiles(wing2) < 0)) {
        p.rightsAt(rookFiles(wing2)) = (1 << wing2).toByte
        p.rightsAt(56 + rookFiles(wing2)) = (4 << wing2).toByte
      }
      wing2 += 1
    }
  }

  // A number, at most 9999, or -1 when something else than a digit is in it.
  private def readNumber(text: Array[Byte], from: Int, to: Int): Int = {
    var n = 0
    if (to == from + 1 && text(from).toInt == '-') {
      return 0
    }
    var i = from
    while (i < to) {
      if (text(i).toInt < '0' || text(i).toInt > '9') {
        return -1
      }
      n = 10 * n + (text(i).toInt - '0')
      if (n > 9999) {
        n = 9999
      }
      i += 1
    }
    return n
  }

  private def castlingLetter(letter: Int): Boolean = {
    val small = letter | 32
    return (small >= 'a' && small <= 'h') || small == 'k' || small == 'q'
  }

  // Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
  private def readFenBytes(p: Position, text: Array[Byte], n: Int, strict: Boolean): Int = {
    val start = new Array[Int](6)
    val end = new Array[Int](6)
    var fields = 0
    var i = 0
    buildTables()
    var f2 = 0   // the fields; those after the side to move may be missing
    while (f2 < 6) {
      start(f2) = 0
      end(f2) = 0
      f2 += 1
    }
    var go5 = true
    while (go5 && i < n && fields < 6) {
      while (i < n && (text(i).toInt == ' ' || (text(i).toInt >= 9 && text(i).toInt <= 13))) {
        i += 1
      }
      if (i == n) {
        go5 = false
      } else {
        start(fields) = i
        while (i < n && text(i).toInt != ' ' && (text(i).toInt < 9 || text(i).toInt > 13)) {
          i += 1
        }
        end(fields) = i
        fields += 1
      }
    }
    if (fields < 2) {
      return SYNTAX
    }
    // the board
    var k = 0
    while (k < 16) {
      p.bb(k) = 0L
      k += 1
    }
    var sq = 0
    while (sq < 64) {
      p.board(sq) = 0
      sq += 1
    }
    var rank = 7
    var file = 0
    var k2 = start(0)
    while (k2 < end(0)) {
      val letter = text(k2).toInt
      if (letter == '/') {
        if (file != 8 || rank == 0) {
          return SYNTAX
        }
        rank -= 1
        file = 0
      } else if (letter >= '1' && letter <= '8') {
        file += letter - '0'
      } else {
        val man = manOf(letter)
        if (man == 0 || file > 7) {
          return SYNTAX
        }
        put(p, 8 * rank + file, man)
        file += 1
      }
      k2 += 1
    }
    if (file != 8 || rank != 0) {
      return SYNTAX
    }
    // the other fields
    if (end(1) - start(1) != 1 || (text(start(1)).toInt != 'w' && text(start(1)).toInt != 'b')) {
      return SYNTAX
    }
    val white = text(start(1)).toInt == 'w'
    val rights = end(2) - start(2) > 1 || (fields > 2 && text(start(2)).toInt != '-')
    if (rights) {
      var k3 = start(2)
      while (k3 < end(2)) {
        if (!castlingLetter(text(k3).toInt)) {
          return SYNTAX
        }
        k3 += 1
      }
    }
    var square = NO_SQUARE
    if (end(3) - start(3) == 2) {
      val f = text(start(3)).toInt - 'a'
      val r = text(start(3) + 1).toInt - '1'
      if (!onBoard(f, r)) {
        return SYNTAX
      }
      square = 8 * r + f
    } else if (fields > 3 && (end(3) - start(3) != 1 || text(start(3)).toInt != '-')) {
      return SYNTAX
    }
    p.side = if (white) WHITE else BLACK
    p.enPassant = NO_SQUARE
    p.halfmove = readNumber(text, start(4), end(4))
    if (p.halfmove < 0 || readNumber(text, start(5), end(5)) < 0) {
      return SYNTAX
    }
    if (java.lang.Long.bitCount(men(p, WHITE | KING)) != 1 || java.lang.Long.bitCount(men(p, BLACK | KING)) != 1) {
      return KINGS
    }
    if (((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0L) {
      return PAWN_RANK
    }
    readCastling(p, text, start(2), end(2))
    // the en passant square stands only behind a pawn that has just advanced two squares
    val up = if (white) 8 else -8
    if (square != NO_SQUARE) {
      val stands = (square >> 3) == (if (white) 5 else 2) && p.halfmove == 0 && p.board(square).toInt == 0
      if (!stands || p.board(square + up).toInt != 0 || p.board(square - up).toInt != ((p.side ^ WHITE) | PAWN)) {
        square = NO_SQUARE
      }
    }
    if (attackedBy(p, kingSquare(p, p.side ^ WHITE), p.side, occupied(p))) {
      return OPPONENT_IN_CHECK
    }
    if (strict) {
      val problem = materialProblem(p)
      if (problem != READ) {
        return problem
      }
      if (square != NO_SQUARE && !checkExplained(p, square, false)) {
        square = NO_SQUARE
      }
      if (square == NO_SQUARE && inCheck(p) && (p.halfmove == 0 || !checkExplained(p, NO_SQUARE, true))) {
        if (!checkExplained(p, NO_SQUARE, false)) {
          return CHECKS
        }
        p.halfmove = 0   // only a capture or a pawn move gives this check: the clock starts again
      }
    }
    if (square != NO_SQUARE && canCaptureEnPassant(p, square)) {
      p.enPassant = square
    }
    return READ
  }

  // ==== 14. A game ====

  // How a game stands.
  final val ONGOING = 0
  final val WHITE_MATES = 1
  final val BLACK_MATES = 2
  final val STALEMATE = 3
  final val SEVENTY_FIVE_MOVES = 4
  final val FIVEFOLD = 5
  final val DEAD_POSITION = 6
  final val WHITE_ON_TIME = 7
  final val BLACK_ON_TIME = 8
  final val WHITE_BY_RESIGNATION = 9
  final val BLACK_BY_RESIGNATION = 10
  final val DRAW_ON_TIME = 11
  final val DRAW_ON_RESIGNATION = 12
  final val FIFTY_MOVES = 13
  final val THREEFOLD = 14
  val RESULT_NAMES: Array[String] = Array(
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
  )
  final val MAX_HISTORY = 160

  // A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  // fiftyMoves and at threefold repetition with threefold; and at a dead position.
  final class Game {
    val position = new Position
    var result = 0   // ONGOING until the game ends
    var ply = 0   // plies played
    var repetitions = 0   // how many times the position has occurred
    var whiteDownAt = 0   // the ply at which each side was proven unable to mate, or -1
    var blackDownAt = 0
    var fiftyMoves = false   // the rules it ends at by itself
    var threefold = false
    val history = new Array[Long](640)   // the codes of the positions since the last capture or pawn move
    var length = 0
    var passantBefore = false   // of the position before: did an en passant capture stand, a pawn's check?
    var checkBefore = false
    val search: Search = newSearch()
  }

  private def sameCode(k: Array[Long], i: Int, j: Int): Boolean = {
    return k(i) == k(j) && k(i + 1) == k(j + 1) && k(i + 2) == k(j + 2) && k(i + 3) == k(j + 3)
  }

  // The positions before this one that need to come only once more for the game to end.
  private def findDrawn(g: Game, repetition: Int): Unit = {
    val s = g.search
    val n = g.length - 1
    s.useDrawn = false
    if (n < 4 * (repetition - 2) + 1) {
      return   // a position comes back at the earliest 4 plies later
    }
    setClear(s.drawn)
    var i = 0
    while (i < n) {
      var times = 0
      var j = i
      while (j < n) {
        if (sameCode(g.history, WORDS * i, WORDS * j)) {
          times += 1
        }
        j += 2
      }
      if (times >= repetition - 1 && setPut(s.drawn, g.history, WORDS * i, 0) < 0) {
        s.useDrawn = true
      }
      i += 1
    }
  }

  // Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
  private def lowerFlags(g: Game, tests: Int): Unit = {
    val p = g.position
    val s = g.search
    val ask = (if (g.blackDownAt < 0) ASK_WHITE else 0) | (if (g.whiteDownAt < 0) ASK_BLACK else 0)
    if (ask == 0) {
      return
    }
    var proven = if (tests != 0) staticTests(p, ask, tests) else 0
    proven = stalematedSides(p, ask, proven)
    if ((ask & ~proven) != 0) {
      val open = ask & ~proven
      proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
      val first = new Array[Int](2)
      var deep = 0
      val me = askBit(p.side)
      var i = 0
      while (i < 2) {
        first(i) = s.failures(i)
        if ((open & ~proven & (1 << i)) != 0 && first(i) != MATE) {
          deep |= 1 << i
        }
        i += 1
      }
      if ((deep & me) != 0 && stuckMater(p, p.side)) {
        proven |= me
        deep &= ~me
      }
      if (deep != 0) {
        proven |= runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES)
      }
      if ((ask & ~proven) != 0) {
        findDrawn(g, if (g.threefold) 3 else 5)
        var i2 = 0
        while (i2 < 2) {
          if ((ask & ~proven & (1 << i2)) != 0 && runRules(s, p, if (i2 == 0) WHITE else BLACK, if (g.fiftyMoves) 100 else 150, first(i2))) {
            proven |= 1 << i2
          }
          i2 += 1
        }
      }
    }
    if ((proven & ASK_BLACK) != 0) {
      g.whiteDownAt = g.ply
    }
    if ((proven & ASK_WHITE) != 0) {
      g.blackDownAt = g.ply
    }
  }

  // How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
  private def judge(g: Game, tests: Int): Unit = {
    val p = g.position
    val stands = standing(p)
    if (stands != PLAYING) {
      g.result = if (stands == STALEMATED) STALEMATE else if (p.side == WHITE) BLACK_MATES else WHITE_MATES
      return
    }
    lowerFlags(g, tests)
    if (p.halfmove >= (if (g.fiftyMoves) 100 else 150)) {
      g.result = if (g.fiftyMoves) FIFTY_MOVES else SEVENTY_FIVE_MOVES
    } else if (g.repetitions >= (if (g.threefold) 3 else 5)) {
      g.result = if (g.threefold) THREEFOLD else FIVEFOLD
    } else if (g.whiteDownAt >= 0 && g.blackDownAt >= 0) {
      g.result = DEAD_POSITION
    }
    g.passantBefore = p.enPassant != NO_SQUARE
    g.checkBefore = pawnCheck(p)
  }

  private def gameOpen(g: Game, p: Position, fiftyMoves: Boolean, threefold: Boolean): Unit = {
    copyPosition(g.position, p)
    g.result = ONGOING
    g.ply = 0
    g.repetitions = 1
    g.whiteDownAt = -1
    g.blackDownAt = -1
    g.fiftyMoves = fiftyMoves
    g.threefold = threefold
    g.length = 1
    writeCode(p, g.history, 0)
    judge(g, TEST_BOTH)
  }

  // Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
  // false when it is not legal or the game is over.
  def gamePlay(g: Game, from: Int, to: Int, promotion: Int): Boolean = {
    val p = g.position
    if (g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
      return false
    }
    if ((men(p, p.side) & bit(from)) == 0L) {
      return false
    }
    val c = new Context
    look(p, c)
    if ((targetsOf(p, from, c) & bit(to)) == 0L) {
      return false
    }
    val flags = flagsOf(p, p.board(from).toInt & 7, from, to)
    val promotes = (flags & FLAG_PROMOTION) != 0
    if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) {
      return false
    }
    make(p, from | (to << 6) | (flags << 12), promotion)
    g.ply += 1
    // a position before a capture or a pawn move can never come back
    if (p.halfmove == 0) {
      g.length = 0
    }
    if (g.length == MAX_HISTORY) {
      var i = WORDS
      while (i < MAX_HISTORY * WORDS) {
        g.history(i - WORDS) = g.history(i)
        i += 1
      }
      g.length -= 1
    }
    val now = WORDS * g.length
    writeCode(p, g.history, now)
    g.length += 1
    g.repetitions = 1
    var i2 = now - 2 * WORDS
    while (i2 >= 0) {
      if (sameCode(g.history, i2, now)) {
        g.repetitions += 1
      }
      i2 -= 8
    }
    val tests = if (p.halfmove == 0) TEST_BOTH else if (g.passantBefore || g.checkBefore) TEST_LOCK else 0
    judge(g, if (p.enPassant != NO_SQUARE) 0 else tests)
    return true
  }

  // May the player to move claim a draw (the 50-move rule or threefold repetition)?
  def gameCanClaim(g: Game): Boolean = {
    return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3)
  }

  // The result if the flag of White (white = true) or Black falls now, or that side resigns.
  def gameVerdict(g: Game, white: Boolean, resigns: Boolean): Int = {
    if (g.result != ONGOING) {
      return g.result
    }
    if ((if (white) g.blackDownAt else g.whiteDownAt) >= 0) {
      return if (resigns) DRAW_ON_RESIGNATION else DRAW_ON_TIME
    }
    if (white) {
      return if (resigns) BLACK_BY_RESIGNATION else BLACK_ON_TIME
    }
    return if (resigns) WHITE_BY_RESIGNATION else WHITE_ON_TIME
  }

  // ==== 15. The rest of the interface ====

  /** Reads a FEN. Throws IllegalArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
    * "pieces", "promo", "captures" or "checks" (the last five only when strict). */
  def readFen(fen: String, strict: Boolean = true): Position = {
    val text = fen.map(c => if (c < 128) c.toByte else 1.toByte).toArray
    val p = new Position
    val why = readFenBytes(p, text, text.length, strict)
    if (why != READ) throw new IllegalArgumentException(FEN_ERRORS(why))
    p
  }

  /** The memory of the searches: one for each thread, for any number of questions. */
  def newSearch(): Search = {
    val s = new Search
    setStart(s.seen)
    setStart(s.drawn)
    setStart(s.ruleSeen)
    setStart(s.ruleDead)
    s
  }

  /** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    * fiftyMoves and at threefold repetition with threefold; and at a dead position. */
  def newGame(p: Position, fiftyMoves: Boolean = false, threefold: Boolean = false): Game = {
    val g = new Game
    gameOpen(g, p, fiftyMoves, threefold)
    g
  }
}
