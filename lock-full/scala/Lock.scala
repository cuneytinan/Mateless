// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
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
    var whiteKnights = 0L
    var blackKnights = 0L
    var whiteRooks = 0L
    var blackRooks = 0L
    var whiteQueens = 0L
    var blackQueens = 0L
    var whiteToMove = false
    var enPassant = false   // the side to move can capture en passant
    var whiteCastles = false   // White has a castling right (its king and that rook in place)
    var blackCastles = false
  }

  // ==== 2. Pieces, colours, squares ====

  // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  private final val BLACK = 0
  private final val WHITE = 8
  private final val PAWN = 1
  private final val KING = 2
  private final val QUEEN = 3
  private final val KNIGHT = 4
  private final val ROOK = 5
  private final val BISHOP = 6
  private final val NO_SQUARE = -1

  // ==== 3. Bitboards ====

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

  // The squares a knight and a king step to.
  private val knightFrom: Array[Long] = Array(
    0x0000000000020400L, 0x0000000000050800L, 0x00000000000A1100L, 0x0000000000142200L, 0x0000000000284400L,
    0x0000000000508800L, 0x0000000000A01000L, 0x0000000000402000L, 0x0000000002040004L, 0x0000000005080008L,
    0x000000000A110011L, 0x0000000014220022L, 0x0000000028440044L, 0x0000000050880088L, 0x00000000A0100010L,
    0x0000000040200020L, 0x0000000204000402L, 0x0000000508000805L, 0x0000000A1100110AL, 0x0000001422002214L,
    0x0000002844004428L, 0x0000005088008850L, 0x000000A0100010A0L, 0x0000004020002040L, 0x0000020400040200L,
    0x0000050800080500L, 0x00000A1100110A00L, 0x0000142200221400L, 0x0000284400442800L, 0x0000508800885000L,
    0x0000A0100010A000L, 0x0000402000204000L, 0x0002040004020000L, 0x0005080008050000L, 0x000A1100110A0000L,
    0x0014220022140000L, 0x0028440044280000L, 0x0050880088500000L, 0x00A0100010A00000L, 0x0040200020400000L,
    0x0204000402000000L, 0x0508000805000000L, 0x0A1100110A000000L, 0x1422002214000000L, 0x2844004428000000L,
    0x5088008850000000L, -0x5FEFFFEF60000000L, 0x4020002040000000L, 0x0400040200000000L, 0x0800080500000000L,
    0x1100110A00000000L, 0x2200221400000000L, 0x4400442800000000L, -0x77FF77B000000000L, 0x100010A000000000L,
    0x2000204000000000L, 0x0004020000000000L, 0x0008050000000000L, 0x00110A0000000000L, 0x0022140000000000L,
    0x0044280000000000L, 0x0088500000000000L, 0x0010A00000000000L, 0x0020400000000000L
  )
  private val kingFrom: Array[Long] = Array(
    0x0000000000000302L, 0x0000000000000705L, 0x0000000000000E0AL, 0x0000000000001C14L, 0x0000000000003828L,
    0x0000000000007050L, 0x000000000000E0A0L, 0x000000000000C040L, 0x0000000000030203L, 0x0000000000070507L,
    0x00000000000E0A0EL, 0x00000000001C141CL, 0x0000000000382838L, 0x0000000000705070L, 0x0000000000E0A0E0L,
    0x0000000000C040C0L, 0x0000000003020300L, 0x0000000007050700L, 0x000000000E0A0E00L, 0x000000001C141C00L,
    0x0000000038283800L, 0x0000000070507000L, 0x00000000E0A0E000L, 0x00000000C040C000L, 0x0000000302030000L,
    0x0000000705070000L, 0x0000000E0A0E0000L, 0x0000001C141C0000L, 0x0000003828380000L, 0x0000007050700000L,
    0x000000E0A0E00000L, 0x000000C040C00000L, 0x0000030203000000L, 0x0000070507000000L, 0x00000E0A0E000000L,
    0x00001C141C000000L, 0x0000382838000000L, 0x0000705070000000L, 0x0000E0A0E0000000L, 0x0000C040C0000000L,
    0x0003020300000000L, 0x0007050700000000L, 0x000E0A0E00000000L, 0x001C141C00000000L, 0x0038283800000000L,
    0x0070507000000000L, 0x00E0A0E000000000L, 0x00C040C000000000L, 0x0302030000000000L, 0x0705070000000000L,
    0x0E0A0E0000000000L, 0x1C141C0000000000L, 0x3828380000000000L, 0x7050700000000000L, -0x1F5F200000000000L,
    -0x3FBF400000000000L, 0x0203000000000000L, 0x0507000000000000L, 0x0A0E000000000000L, 0x141C000000000000L,
    0x2838000000000000L, 0x5070000000000000L, -0x5F20000000000000L, 0x40C0000000000000L
  )

  // Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
  private def bishopsSee(from: Long, occ: Long): Long = {
    val open = ~occ
    var seen = 0L
    var ne = from
    var nw = from
    var se = from
    var sw = from
    while ((ne | nw | se | sw) != 0L) {
      ne = (ne << 9) & ~FILE_A
      nw = (nw << 7) & ~FILE_H
      se = (se >>> 7) & ~FILE_A
      sw = (sw >>> 9) & ~FILE_H
      seen |= ne | nw | se | sw
      ne &= open
      nw &= open
      se &= open
      sw &= open
    }
    return seen
  }

  private def rooksSee(from: Long, occ: Long): Long = {
    val open = ~occ
    var seen = 0L
    var n = from
    var s = from
    var e = from
    var w = from
    while ((n | s | e | w) != 0L) {
      n = n << 8
      s = s >>> 8
      e = (e << 1) & ~FILE_A
      w = (w >>> 1) & ~FILE_H
      seen |= n | s | e | w
      n &= open
      s &= open
      e &= open
      w &= open
    }
    return seen
  }

  private def bishopFrom(sq: Int, occ: Long): Long = {
    return bishopsSee(bit(sq), occ)
  }

  private def rookFrom(sq: Int, occ: Long): Long = {
    return rooksSee(bit(sq), occ)
  }

  // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
  private def slidersOn(sq: Int, occ: Long, bishops: Long, rooks: Long): Long = {
    var seen = 0L
    if (bishops != 0L) {
      seen = bishopFrom(sq, occ) & bishops
    }
    if (rooks != 0L) {
      seen |= rookFrom(sq, occ) & rooks
    }
    return seen
  }

  private def snipersOn(sq: Int, bishops: Long, rooks: Long): Long = {
    return slidersOn(sq, 0L, bishops, rooks)
  }

  // The squares strictly between a and b on one line, and the whole line through them.
  private def squaresBetween(a: Int, b: Int): Long = {
    val slant = bishopFrom(a, bit(b))
    if ((slant & bit(b)) != 0L) {
      return slant & bishopFrom(b, bit(a))
    }
    return rookFrom(a, bit(b)) & rookFrom(b, bit(a))
  }

  private def lineThrough(a: Int, b: Int): Long = {
    val slant = bishopFrom(a, 0L)
    return (if ((slant & bit(b)) != 0L) slant & bishopFrom(b, 0L) else rookFrom(a, 0L) & rookFrom(b, 0L)) | bit(a) | bit(b)
  }

  // ==== 4. Attacks ====

  // Every square colour `by` attacks, or defends, with the board occupied as occ.
  private def attacksOf(bb: Array[Long], by: Int, occ: Long): Long = {
    var a = pawnHits(bb(by | PAWN), by == WHITE) | kingFrom(java.lang.Long.numberOfTrailingZeros(bb(by | KING)))
    val n = bb(by | KNIGHT)
    if (n != 0L) {
      val one = sideways(n)
      val two = sideways2(n)
      a |= (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8)
    }
    val r = bb(by | ROOK) | bb(by | QUEEN)
    val b = bb(by | BISHOP) | bb(by | QUEEN)
    if (r != 0L) {
      a |= rooksSee(r, occ)
    }
    if (b != 0L) {
      a |= bishopsSee(b, occ)
    }
    return a
  }

  // ==== 5. The static tests: the sides that can never be mated ====

  // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  // these bits.
  private final val ASK_WHITE = 1
  private final val ASK_BLACK = 2
  private final val ASK_BOTH = 3
  private def askBit(colour: Int): Int = {
    return if (colour == WHITE) ASK_WHITE else ASK_BLACK
  }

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
    var side = 0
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
    var go1 = true
    while (go1 && changed) {
      val wWallBefore = wWall
      val bWallBefore = bWall
      wWall = (wp & ~(bTake & ~wGuard)) | frozen
      bWall = (bp & ~(wTake & ~bGuard)) | frozen
      val wf = wFixed & wWall & south(bWall | wFixed)
      val bf = bFixed & bWall & north(wWall | bFixed)
      if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
        go1 = false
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
  private final val MAX_PAIRS = 3

  // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  private final class Family {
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
    var go2 = true
    while (go2 && changed) {
      val wWallBefore = wWall
      val bWallBefore = bWall
      wWall = (wp & ~bTake) | wall
      bWall = (bp & ~wTake) | wall
      val wf = wFixed & wWall & south(bWall | wFixed)
      val bf = bFixed & bWall & north(wWall | bFixed)
      if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
        go2 = false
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
  private final class Boxes {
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
    var go3 = true
    while (go3 && i < 3) {
      if (open == 0) {
        go3 = false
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

  // ==== 6. The stuck mater and the stalemated side, move by move ====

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

  // ==== 7. The answers ====

  // No game reaches a board without both kings, or with the two side by side.
  private def kingsStand(p: Pieces): Boolean = {
    if (p.whiteKing == 0L || p.blackKing == 0L || several(p.whiteKing) || several(p.blackKing)) {
      return false
    }
    return (zone(p.whiteKing) & p.blackKing) == 0L
  }

  // The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
  private def writeBoards(p: Pieces, b: Array[Long]): Unit = {
    b(WHITE | PAWN) = p.whitePawns
    b(BLACK | PAWN) = p.blackPawns
    b(WHITE | KING) = p.whiteKing
    b(BLACK | KING) = p.blackKing
    b(WHITE | BISHOP) = p.whiteBishops
    b(BLACK | BISHOP) = p.blackBishops
    b(WHITE | KNIGHT) = p.whiteKnights
    b(BLACK | KNIGHT) = p.blackKnights
    b(WHITE | ROOK) = p.whiteRooks
    b(BLACK | ROOK) = p.blackRooks
    b(WHITE | QUEEN) = p.whiteQueens
    b(BLACK | QUEEN) = p.blackQueens
    b(WHITE) = p.whitePawns | p.whiteKing | p.whiteBishops | p.whiteKnights | p.whiteRooks | p.whiteQueens
    b(BLACK) = p.blackPawns | p.blackKing | p.blackBishops | p.blackKnights | p.blackRooks | p.blackQueens
  }

  // Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
  // stalemated flagged side.
  private def provenSides(p: Pieces, ask: Int, locks: Boolean, stalemates: Boolean): Int = {
    if (p.enPassant || !kingsStand(p)) {
      return 0
    }
    val b = new Array[Long](16)
    writeBoards(p, b)
    val side = if (p.whiteToMove) WHITE else BLACK
    val castling = (if (p.whiteCastles) 3 else 0) | (if (p.blackCastles) 12 else 0)
    var proven = if (locks) lockBoard(b, side, castling, ask) else 0
    if (stalemates) {
      if ((ask & ~proven & ASK_WHITE) != 0 && stalematedOn(b, side, castling, WHITE)) {
        proven |= ASK_WHITE
      }
      if ((ask & ~proven & ASK_BLACK) != 0 && stalematedOn(b, side, castling, BLACK)) {
        proven |= ASK_BLACK
      }
    }
    return proven
  }

  // Can White (white = true) or Black never be mated, by the lock detector?
  def cannotBeMated(p: Pieces, white: Boolean): Boolean = {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, true, true) != 0
  }

  // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def neverMated(p: Pieces): Int = {
    return provenSides(p, ASK_BOTH, true, true)
  }

  // Its two halves, for a program that asks them at different times: the lock, and the last rule, the
  // stalemated flagged side.
  def locked(p: Pieces, white: Boolean): Boolean = {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, true, false) != 0
  }

  def stalematedFlagged(p: Pieces, white: Boolean): Boolean = {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, false, true) != 0
  }

  // ==== 8. A FEN's pieces ====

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

  // A letter of the castling field: does it name a right whose king and rook stand in place?
  private def rightStands(p: Pieces, c: Int, white: Boolean): Boolean = {
    val king = if (white) p.whiteKing & RANK_1 else p.blackKing & RANK_8
    var rooks = if (white) p.whiteRooks & RANK_1 else p.blackRooks & RANK_8
    if (king == 0L) {
      return false
    }
    val up = if (white) c else c - 32
    val kingFile = java.lang.Long.numberOfTrailingZeros(king) & 7
    while (rooks != 0L) {
      val file = java.lang.Long.numberOfTrailingZeros(rooks) & 7
      rooks &= rooks - 1L
      if (up == 'K' && file > kingFile) {
        return true
      }
      if (up == 'Q' && file < kingFile) {
        return true
      }
      if (up != 'K' && up != 'Q' && file == up - 'A' && file != kingFile) {
        return true
      }
    }
    return false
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
    var go4 = true
    while (go4 && i < n && text(i).toInt != ' ') {
      val c = text(i).toInt
      i += 1
      if (c == '/') {
        end -= 8
        sq = end - 8
        if (end == 0) {
          go4 = false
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
    p.whiteKnights = sets(6)
    p.blackKnights = sets(7)
    p.whiteRooks = sets(8)
    p.blackRooks = sets(9)
    p.whiteQueens = sets(10)
    p.blackQueens = sets(11)
    return nextField(text, n, i)
  }

  // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  // a pawn can capture onto it.
  private def readFields(p: Pieces, text: Array[Byte], n: Int, from: Int): Unit = {
    val white = from >= n || text(from).toInt != 'b'
    var i = nextField(text, n, from)
    p.whiteToMove = white
    while (i < n && text(i).toInt != ' ') {
      val c = text(i).toInt
      i += 1
      if (c >= 'A' && c <= 'Z' && rightStands(p, c, true)) {
        p.whiteCastles = true
      }
      if (c >= 'a' && c <= 'z' && rightStands(p, c, false)) {
        p.blackCastles = true
      }
    }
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
