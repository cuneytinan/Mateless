// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
object Lock {

  // ==== 1. What the lock detector reads ====

  // What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
  final class Pieces {
    var whitePawns = 0L
    var blackPawns = 0L
    var whiteKing = 0L
    var blackKing = 0L
    var whiteBishops = 0L
    var blackBishops = 0L
    var others = 0L   // knights, rooks and queens of both sides
    var enPassant = false   // the side to move can capture en passant
  }

  // ==== 2. Bitboards ====

  private final val ALL = -1L
  private final val FILE_A = 0x0101010101010101L
  private final val FILE_H = -0x7F7F7F7F7F7F7F80L
  private final val RANK_1 = 0xFFL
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

  // ==== 3. The static tests: the sides that can never be mated ====

  // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  // these bits.
  private final val ASK_WHITE = 1
  private final val ASK_BLACK = 2
  private final val ASK_BOTH = 3

  // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  // bitboards, the side to move and the en passant square; it plays no move.

  // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  // squares where its king's second flight rule does not count (its twin bishops may stand there).
  private final class Census {
    var wp = 0L
    var bp = 0L
    var wk = 0L
    var bk = 0L
    var wb = 0L
    var bb = 0L
    var wTwin = 0L
    var bTwin = 0L
  }

  // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  // and the squares that boxed men hold.
  private final class Reach {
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

  // One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  // structure leaks whichever side is asked about, otherwise the sets the net reads.
  private def lockLevel(c: Census, out: Reach): Boolean = {
    val wp = c.wp
    val bp = c.bp
    if (pawnsBreak(fillNorth(wp, ~(bp & ~c.wk)), fillSouth(bp, ~(wp & ~c.bk)))) {
      return false
    }
    var wFixed = wp
    var bFixed = bp
    var wKing = c.wk
    var bKing = c.bk
    var wTake = c.wk
    var bTake = c.bk
    var wWall = ALL
    var bWall = ALL
    var changed = true
    var go1 = true
    while (go1 && changed) {
      val wWallBefore = wWall
      val bWallBefore = bWall
      wWall = wp & ~bTake
      bWall = bp & ~wTake
      val wf = wFixed & wWall & south(bWall | wFixed)
      val bf = bFixed & bWall & north(wWall | bFixed)
      if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
        go1 = false
      } else {
        var w = wKing
        var b = bKing
        val wOpen = ~(wf | sideways(south(bf)))
        val bOpen = ~(bf | sideways(north(wf)))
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

  // Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  // bishops of one side on one colour.
  private def lockCensus(c: Census, ask: Int): Int = {
    if ((c.wTwin | c.bTwin) != 0L) {
      return 0
    }
    val s = new Reach
    if (!lockLevel(c, s)) {
      return 0
    }
    return ask & ~netLeaksTo(c, s, ask)
  }

  // ==== 4. The answers ====

  // No game reaches a board without both kings, or with the two side by side.
  private def kingsStand(p: Pieces): Boolean = {
    if (p.whiteKing == 0L || p.blackKing == 0L || several(p.whiteKing) || several(p.blackKing)) {
      return false
    }
    return (zone(p.whiteKing) & p.blackKing) == 0L
  }

  // Of the sides in ask, those the lock proves.
  private def provenSides(p: Pieces, ask: Int): Int = {
    if (p.others != 0L || p.enPassant || !kingsStand(p)) {
      return 0
    }
    val c = new Census
    c.wp = p.whitePawns
    c.bp = p.blackPawns
    c.wk = p.whiteKing
    c.bk = p.blackKing
    c.wb = p.whiteBishops
    c.bb = p.blackBishops
    c.wTwin = twinSquares(c.wb)
    c.bTwin = twinSquares(c.bb)
    return lockCensus(c, ask)
  }

  // Can White (white = true) or Black never be mated, by the lock detector?
  def cannotBeMated(p: Pieces, white: Boolean): Boolean = {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK) != 0
  }

  // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def neverMated(p: Pieces): Int = {
    return provenSides(p, ASK_BOTH)
  }

  // ==== 5. A FEN's pieces ====

  // The first byte of the text's next field from i on: past what is left of this one, and the spaces.
  private def nextField(text: Array[Byte], n: Int, i0: Int): Int = {
    var i = i0
    while (i < n && text(i).toInt != ' ') {
      i += 1
    }
    while (i < n && text(i).toInt == ' ') {
      i += 1
    }
    return i
  }

  // For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
  // 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
  private val FEN_MAN: Array[Byte] = Array(
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92,
    108, 124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7,
    11, 1, 11, 9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
  )

  // The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
  private def readBoard(p: Pieces, text: Array[Byte], n: Int): Int = {
    val sets = new Array[Long](13)
    var i = 0
    var sq = 56
    var end = 64
    var k = 0
    while (k < 13) {
      sets(k) = 0L
      k += 1
    }
    var go2 = true
    while (go2 && i < n && text(i).toInt != ' ') {
      val c = text(i).toInt
      i += 1
      if (c == '/') {
        end -= 8
        sq = end - 8
        if (end == 0) {
          go2 = false
        }
      } else {
        val man = if (c < 128) FEN_MAN(c).toInt else 11
        if (sq < end) {
          sets(man & 15) |= bit(sq)
        }
        sq += (man >> 4) + 1
      }
    }
    p.whitePawns = sets(0)
    p.blackPawns = sets(1)
    p.whiteKing = sets(2)
    p.blackKing = sets(3)
    p.whiteBishops = sets(4)
    p.blackBishops = sets(5)
    p.others = sets(6) | sets(7) | sets(8) | sets(9) | sets(10) | sets(11)
    return nextField(text, n, i)
  }

  // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  // a pawn can capture onto it.
  private def readFields(p: Pieces, text: Array[Byte], n: Int, from: Int): Unit = {
    val white = from >= n || text(from).toInt != 'b'
    var i = nextField(text, n, from)
    i = nextField(text, n, i)
    if (i + 1 >= n) {
      return
    }
    val targetFile = text(i).toInt - 'a'
    val targetRank = text(i + 1).toInt - '1'
    if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
      return
    }
    val target = bit(8 * targetRank + targetFile)
    p.enPassant = (if (white) sideways(south(target)) & p.whitePawns else sideways(north(target)) & p.blackPawns) != 0L
  }

  private def readPieces(p: Pieces, text: Array[Byte], n: Int): Unit = {
    val from = readBoard(p, text, n)
    readFields(p, text, n, from)
  }

  /** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
  def fromFen(fen: String): Pieces = {
    val p = new Pieces
    readPieces(p, fen.getBytes("ISO-8859-1"), fen.length)
    p
  }
}
