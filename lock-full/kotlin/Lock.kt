// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
object Lock {

    // ==== 1. What the lock detector reads ====

    // What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
    class Pieces {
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
    private const val BLACK = 0
    private const val WHITE = 8
    private const val PAWN = 1
    private const val KING = 2
    private const val QUEEN = 3
    private const val KNIGHT = 4
    private const val ROOK = 5
    private const val BISHOP = 6
    private const val NO_SQUARE = -1
    // ==== 3. Bitboards ====

    private const val ALL = -1L
    private const val FILE_A = 0x0101010101010101L
    private const val FILE_H = -0x7F7F7F7F7F7F7F80L
    private const val FILE_AB = 0x0303030303030303L
    private const val FILE_GH = -0x3F3F3F3F3F3F3F40L
    private const val RANK_1 = 0xFFL
    private const val RANK_3 = 0x0000000000FF0000L
    private const val RANK_6 = 0x0000FF0000000000L
    private const val RANK_8 = -0x0100000000000000L
    private const val DARK_SQUARES = -0x55AA55AA55AA55ABL   // a1 is dark
    private fun bit(sq: Int): Long {
        return 1.toLong() shl sq
    }

    private fun several(w: Long): Boolean {
        return (w and (w - 1L)) != 0L
    }

    // The two squares beside every square of the set.
    private fun sideways(w: Long): Long {
        return ((w shl 1) and FILE_A.inv()) or ((w ushr 1) and FILE_H.inv())
    }

    private fun sideways2(w: Long): Long {
        return ((w shl 2) and FILE_AB.inv()) or ((w ushr 2) and FILE_GH.inv())
    }

    private fun north(w: Long): Long {
        return w shl 8
    }

    private fun south(w: Long): Long {
        return w ushr 8
    }

    // Every square of the set and its eight neighbours.
    private fun zone(w: Long): Long {
        val v = w or (w shl 8) or (w ushr 8)
        return v or sideways(v)
    }

    // The four diagonal neighbours of every square of the set.
    private fun diagonal(w: Long): Long {
        return sideways((w shl 8) or (w ushr 8))
    }

    // What pawns attack: White's north, Black's south.
    private fun pawnHits(p: Long, white: Boolean): Long {
        return if (white) sideways(p shl 8) else sideways(p ushr 8)
    }

    // One step the way a side's pawns go.
    private fun ahead(p: Long, white: Boolean): Long {
        return if (white) p shl 8 else p ushr 8
    }

    // The squares a knight and a king step to.
    private val knightFrom = longArrayOf(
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
    private val kingFrom = longArrayOf(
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
    private fun bishopsSee(from: Long, occ: Long): Long {
        val open_ = occ.inv()
        var seen = 0L
        var ne = from
        var nw = from
        var se = from
        var sw = from
        while ((ne or nw or se or sw) != 0L) {
            ne = (ne shl 9) and FILE_A.inv()
            nw = (nw shl 7) and FILE_H.inv()
            se = (se ushr 7) and FILE_A.inv()
            sw = (sw ushr 9) and FILE_H.inv()
            seen = seen or ne or nw or se or sw
            ne = ne and open_
            nw = nw and open_
            se = se and open_
            sw = sw and open_
        }
        return seen
    }

    private fun rooksSee(from: Long, occ: Long): Long {
        val open_ = occ.inv()
        var seen = 0L
        var n = from
        var s = from
        var e = from
        var w = from
        while ((n or s or e or w) != 0L) {
            n = n shl 8
            s = s ushr 8
            e = (e shl 1) and FILE_A.inv()
            w = (w ushr 1) and FILE_H.inv()
            seen = seen or n or s or e or w
            n = n and open_
            s = s and open_
            e = e and open_
            w = w and open_
        }
        return seen
    }

    private fun bishopFrom(sq: Int, occ: Long): Long {
        return bishopsSee(bit(sq), occ)
    }

    private fun rookFrom(sq: Int, occ: Long): Long {
        return rooksSee(bit(sq), occ)
    }

    // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
    private fun slidersOn(sq: Int, occ: Long, bishops: Long, rooks: Long): Long {
        var seen = 0L
        if (bishops != 0L) {
            seen = bishopFrom(sq, occ) and bishops
        }
        if (rooks != 0L) {
            seen = seen or (rookFrom(sq, occ) and rooks)
        }
        return seen
    }

    private fun snipersOn(sq: Int, bishops: Long, rooks: Long): Long {
        return slidersOn(sq, 0L, bishops, rooks)
    }

    // The squares strictly between a and b on one line, and the whole line through them.
    private fun squaresBetween(a: Int, b: Int): Long {
        val slant = bishopFrom(a, bit(b))
        if ((slant and bit(b)) != 0L) {
            return slant and bishopFrom(b, bit(a))
        }
        return rookFrom(a, bit(b)) and rookFrom(b, bit(a))
    }

    private fun lineThrough(a: Int, b: Int): Long {
        val slant = bishopFrom(a, 0L)
        return (if ((slant and bit(b)) != 0L) slant and bishopFrom(b, 0L) else rookFrom(a, 0L) and rookFrom(b, 0L)) or bit(a) or bit(b)
    }

    // ==== 4. Attacks ====

    // Every square colour `by` attacks, or defends, with the board occupied as occ.
    private fun attacksOf(bb: LongArray, by_: Int, occ: Long): Long {
        var a = pawnHits(bb[by_ or PAWN], by_ == WHITE) or kingFrom[java.lang.Long.numberOfTrailingZeros(bb[by_ or KING])]
        val n = bb[by_ or KNIGHT]
        if (n != 0L) {
            val one = sideways(n)
            val two = sideways2(n)
            a = a or (one shl 16) or (one ushr 16) or (two shl 8) or (two ushr 8)
        }
        val r = bb[by_ or ROOK] or bb[by_ or QUEEN]
        val b = bb[by_ or BISHOP] or bb[by_ or QUEEN]
        if (r != 0L) {
            a = a or rooksSee(r, occ)
        }
        if (b != 0L) {
            a = a or bishopsSee(b, occ)
        }
        return a
    }

    // ==== 5. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private const val ASK_WHITE = 1
    private const val ASK_BLACK = 2
    private const val ASK_BOTH = 3
    private fun askBit(colour: Int): Int {
        return if (colour == WHITE) ASK_WHITE else ASK_BLACK
    }

    // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
    // bitboards, the side to move and the en passant square; it plays no move.
    // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
    // squares where its king's second flight rule does not count (its twin bishops may stand there).
    private class Census {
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
    private class Reach {
        var wCone = 0L
        var bCone = 0L
        var wKing = 0L
        var bKing = 0L
        var wBish = 0L
        var bBish = 0L
        var boxed = 0L
    }

    // Every square reachable from g by steps north (south) through squares of p, in three shifts.
    private fun fillNorth(g: Long, p: Long): Long {
        val a = g or (p and (g shl 8))
        val q = p and (p shl 8)
        val b = a or (q and (a shl 16))
        val r = q and (q shl 16)
        return b or (r and (b shl 32))
    }

    private fun fillSouth(g: Long, p: Long): Long {
        val a = g or (p and (g ushr 8))
        val q = p and (p ushr 8)
        val b = a or (q and (a ushr 16))
        val r = q and (q ushr 16)
        return b or (r and (b ushr 32))
    }

    // The squares a man of either side can take on: its king's reach, and on along the pawns' files.
    private fun takesSouth(t: Long, wall: Long): Long {
        return t or south(fillSouth(t and wall.inv(), wall.inv()))
    }

    private fun takesNorth(t: Long, wall: Long): Long {
        return t or north(fillNorth(t and wall.inv(), wall.inv()))
    }

    // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
    // at most one; the king squares where it may not be used.
    private fun twinSquares(b: Long): Long {
        val dark = b and DARK_SQUARES
        val light = b and DARK_SQUARES.inv()
        return (if (several(dark)) DARK_SQUARES.inv() else 0L) or (if (several(light)) DARK_SQUARES else 0L)
    }

    private fun takeCensus(b: LongArray, side: Int, c: Census) {
        c.side = side
        c.wp = b[WHITE or PAWN]
        c.bp = b[BLACK or PAWN]
        c.wk = b[WHITE or KING]
        c.bk = b[BLACK or KING]
        c.wb = b[WHITE or BISHOP]
        c.bb = b[BLACK or BISHOP]
        c.wTwin = twinSquares(c.wb)
        c.bTwin = twinSquares(c.bb)
    }

    // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
    // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
    // where the mater's king can; twins: where the second flight rule does not count.
    private fun netCatches(hits: Long, king: Long, bishops: Long, cone: Long, mater: Long, boxed: Long, twins: Long): Boolean {
        val free = (cone or boxed or zone(mater) or hits).inv()
        val spare = free and bishops.inv()
        val two = (north(free) or south(free)) and sideways(free) and twins.inv()
        return (hits and king and (sideways(spare) or north(spare) or south(spare) or two).inv()) != 0L
    }

    // Of the sides in ask, those whose king the net can catch.
    private fun netLeaksTo(c: Census, s: Reach, ask: Int): Int {
        var leaks = 0
        if ((ask and ASK_WHITE) != 0) {
            val hits = diagonal(s.bBish) or sideways(south(s.bCone))
            if (netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin)) {
                leaks = leaks or ASK_WHITE
            }
        }
        if ((ask and ASK_BLACK) != 0) {
            val hits = diagonal(s.wBish) or sideways(north(s.wCone))
            if (netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin)) {
                leaks = leaks or ASK_BLACK
            }
        }
        return leaks
    }

    // Can a pawn promote, or a pawn capture a pawn?
    private fun pawnsBreak(wCone: Long, bCone: Long): Boolean {
        return ((wCone and RANK_8) or (bCone and RANK_1) or (north(sideways(wCone)) and bCone)) != 0L
    }

    // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
    // square (0: none), and the level fails if it can move after all.
    // The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
    // ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
    // enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
    // `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
    // squares it can never step to; block: squares a bishop's line never crosses.
    private fun diagonalMeets(from: Int, block: Long, squares: Long): Boolean {
        return (bishopFrom(from, block) and squares) != 0L
    }

    private fun stalemateGuard(taken0: Long, reach: Long, shut: Long, enemyKing: Long, enemyBishops: Boolean, block: Long): Long {
        var taken = taken0
        var guard = 0L
        while (taken != 0L) {
            val sq = java.lang.Long.numberOfTrailingZeros(taken)
            val pawn = bit(sq)
            val near = kingFrom[sq]
            val from = near and enemyKing
            var kings = reach and (near or pawn).inv()
            val closed = shut or near or pawn
            var held = true
            taken = taken and (taken - 1L)
            while (kings != 0L && held) {
                val k = java.lang.Long.numberOfTrailingZeros(kings)
                kings = kings and (kings - 1L)
                if ((kingFrom[k] and closed.inv()) != 0L) {
                    held = false
                } else if (enemyBishops && diagonalMeets(k, block or pawn, from)) {
                    held = false
                }
            }
            if (held) {
                guard = guard or pawn
            }
        }
        return guard
    }

    // The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
    // squares it can step to: those, or its own square when the rule does not apply (no step at all, a
    // pawn that can take the checking one, a bishop on the board).
    private fun checkSeed(c: Census): Long {
        val white = c.side == WHITE
        val king = if (white) c.wk else c.bk
        val enemy = if (white) c.bk else c.wk
        val own = if (white) c.wp else c.bp
        val pawns = if (white) c.bp else c.wp
        if ((c.wb or c.bb) != 0L) {
            return king
        }
        val checking = pawnHits(king, white) and pawns
        if (checking == 0L) {
            return king
        }
        val steps = kingFrom[java.lang.Long.numberOfTrailingZeros(king)] and own.inv() and pawnHits(pawns, !white).inv() and kingFrom[java.lang.Long.numberOfTrailingZeros(enemy)].inv()
        if (steps == 0L || (pawnHits(checking, !white) and own) != 0L) {
            return king
        }
        return steps
    }

    // One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private fun lockLevel(c: Census, frozen: Long, out_: Reach): Boolean {
        val wp = c.wp
        val bp = c.bp
        val wk = c.wk
        val bk = c.bk
        val whiteFrozen = frozen == wk
        val blackFrozen = frozen == bk
        if (pawnsBreak(fillNorth(wp, ((bp and wk.inv()) or frozen).inv()), fillSouth(bp, ((wp and bk.inv()) or frozen).inv()))) {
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
        while (changed) {
            val wWallBefore = wWall
            val bWallBefore = bWall
            wWall = (wp and (bTake and wGuard.inv()).inv()) or frozen
            bWall = (bp and (wTake and bGuard.inv()).inv()) or frozen
            val wf = wFixed and wWall and south(bWall or wFixed)
            val bf = bFixed and bWall and north(wWall or bFixed)
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break
            }
            val bHits = sideways(south(bf))
            val wHits = sideways(north(wf))
            var w = wKing
            var b = bKing
            val wOpen = (wf or bHits or nearBlack).inv()
            val bOpen = (bf or wHits or nearWhite).inv()
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            val wEast = wOpen and FILE_A.inv()
            val wWest = wOpen and FILE_H.inv()
            val bEast = bOpen and FILE_A.inv()
            val bWest = bOpen and FILE_H.inv()
            var wSeen = 0L
            var bSeen = 0L
            while (((w xor wSeen) or (b xor bSeen)) != 0L) {
                var v = w or (w shl 8) or (w ushr 8)
                var u = b or (b shl 8) or (b ushr 8)
                wSeen = w or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                bSeen = b or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
                v = wSeen or (wSeen shl 8) or (wSeen ushr 8)
                u = bSeen or (bSeen shl 8) or (bSeen ushr 8)
                w = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                b = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
            }
            if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
                return false   // the frozen king can move
            }
            val bt = takesSouth(bTake or b, bWall)
            val wt = takesNorth(wTake or w, wWall)
            val block = wf or bf
            val wTaken = wp and bt and wf
            val bTaken = bp and wt and bf
            var wg = 0L
            var bg = 0L
            if (c.wb == 0L && wTaken != 0L && wp == wf) {
                wg = stalemateGuard(wTaken, w, wf or bHits, b, c.bb != 0L, block)
            }
            if (c.bb == 0L && bTaken != 0L && bp == bf) {
                bg = stalemateGuard(bTaken, b, bf or wHits, w, c.wb != 0L, block)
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
        if ((wGuard or bGuard) != 0L) {   // a king that takes a guarded pawn ends the game: its reach stops there
            val wOpen = (wFixed or sideways(south(bFixed)) or nearBlack or (bp and bGuard)).inv()
            val bOpen = (bFixed or sideways(north(wFixed)) or nearWhite or (wp and wGuard)).inv()
            wKing = wSeed
            bKing = bSeed
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            val wEast = wOpen and FILE_A.inv()
            val wWest = wOpen and FILE_H.inv()
            val bEast = bOpen and FILE_A.inv()
            val bWest = bOpen and FILE_H.inv()
            var wSeen = 0L
            var bSeen = 0L
            while (((wKing xor wSeen) or (bKing xor bSeen)) != 0L) {
                var v = wKing or (wKing shl 8) or (wKing ushr 8)
                var u = bKing or (bKing shl 8) or (bKing ushr 8)
                wSeen = wKing or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                bSeen = bKing or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
                v = wSeen or (wSeen shl 8) or (wSeen ushr 8)
                u = bSeen or (bSeen shl 8) or (bSeen ushr 8)
                wKing = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                bKing = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
            }
        }
        val wCone = fillNorth(wp, bWall.inv())
        val bCone = fillSouth(bp, wWall.inv())
        var wBish = c.wb
        var bBish = c.bb
        if (pawnsBreak(wCone, bCone)) {
            return false
        }
        if ((wBish or bBish) != 0L) {
            val open_ = (wFixed or bFixed).inv()
            // and both sides' bishops
            val openEast = open_ and FILE_A.inv()
            val openWest = open_ and FILE_H.inv()
            var wbSeen = 0L
            var bbSeen = 0L
            while (((wBish xor wbSeen) or (bBish xor bbSeen)) != 0L) {
                var v = (wBish shl 8) or (wBish ushr 8)
                var u = (bBish shl 8) or (bBish ushr 8)
                wbSeen = wBish or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
                bbSeen = bBish or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
                v = (wbSeen shl 8) or (wbSeen ushr 8)
                u = (bbSeen shl 8) or (bbSeen ushr 8)
                wBish = wbSeen or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
                bBish = bbSeen or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
            }
            if (((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0L) {
                return false   // a bishop meets a pawn's path
            }
        }
        out_.wCone = wCone
        out_.bCone = bCone
        out_.wKing = wKing
        out_.bKing = bKing
        out_.wBish = wBish
        out_.bBish = bBish
        out_.boxed = 0L
        return true
    }

    // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
    // them: the reachable positions fall into three families by what the pair has done: A, neither has
    // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
    // one does. With k pairs there are 3^k families, each started from the ones a step before it.
    private const val MAX_PAIRS = 3
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    private class Family {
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
    private fun familyLevel(c: Census, g: Family, frozen: Long): Boolean {
        val wp = g.wp
        val bp = g.bp
        val wk = c.wk
        val bk = c.bk
        val wall = g.wall or frozen
        val whiteFrozen = frozen == wk
        val blackFrozen = frozen == bk
        val nearWhite = if (whiteFrozen) zone(wk) else 0L
        val nearBlack = if (blackFrozen) zone(bk) else 0L
        if (pawnsBreak(fillNorth(wp, ((bp and g.wTake.inv()) or wall).inv()), fillSouth(bp, ((wp and g.bTake.inv()) or wall).inv()))) {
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
        while (changed) {
            val wWallBefore = wWall
            val bWallBefore = bWall
            wWall = (wp and bTake.inv()) or wall
            bWall = (bp and wTake.inv()) or wall
            val wf = wFixed and wWall and south(bWall or wFixed)
            val bf = bFixed and bWall and north(wWall or bFixed)
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break
            }
            var w = wKing
            var b = bKing
            val wOpen = (wf or sideways(south(bf)) or nearBlack).inv()
            val bOpen = (bf or sideways(north(wf)) or nearWhite).inv()
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            val wEast = wOpen and FILE_A.inv()
            val wWest = wOpen and FILE_H.inv()
            val bEast = bOpen and FILE_A.inv()
            val bWest = bOpen and FILE_H.inv()
            var wSeen = 0L
            var bSeen = 0L
            while (((w xor wSeen) or (b xor bSeen)) != 0L) {
                var v = w or (w shl 8) or (w ushr 8)
                var u = b or (b shl 8) or (b ushr 8)
                wSeen = w or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                bSeen = b or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
                v = wSeen or (wSeen shl 8) or (wSeen ushr 8)
                u = bSeen or (bSeen shl 8) or (bSeen ushr 8)
                w = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                b = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
            }
            if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
                return false
            }
            val bt = takesSouth(bTake or b, bWall)
            val wt = takesNorth(wTake or w, wWall)
            changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
            wFixed = wf
            bFixed = bf
            wKing = w
            bKing = b
            wTake = wt
            bTake = bt
        }
        val wCone = fillNorth(wp, bWall.inv())
        val bCone = fillSouth(bp, wWall.inv())
        var wBish = g.wBish
        var bBish = g.bBish
        if (pawnsBreak(wCone, bCone)) {
            return false
        }
        if ((wBish or bBish) != 0L) {
            val open_ = (wFixed or bFixed).inv()
            // and both sides' bishops
            val openEast = open_ and FILE_A.inv()
            val openWest = open_ and FILE_H.inv()
            var wbSeen = 0L
            var bbSeen = 0L
            while (((wBish xor wbSeen) or (bBish xor bbSeen)) != 0L) {
                var v = (wBish shl 8) or (wBish ushr 8)
                var u = (bBish shl 8) or (bBish ushr 8)
                wbSeen = wBish or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
                bbSeen = bBish or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
                v = (wbSeen shl 8) or (wbSeen ushr 8)
                u = (bbSeen shl 8) or (bbSeen ushr 8)
                wBish = wbSeen or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
                bBish = bbSeen or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
            }
            if (((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0L) {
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
    private fun familyProves(c: Census, g: Family, frozen: Long, held: Long, ask: Int): Int {
        if (!familyLevel(c, g, frozen)) {
            return 0
        }
        if ((held and (g.wFixed or g.bFixed).inv()) != 0L) {
            return 0
        }
        val s = Reach()
        s.wCone = g.wCone
        s.bCone = g.bCone
        s.wKing = g.wKing
        s.bKing = g.bKing
        s.wBish = g.wBish
        s.bBish = g.bBish
        s.boxed = 0L
        return ask and netLeaksTo(c, s, ask).inv()
    }

    // The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
    private val POWER_OF_3 = byteArrayOf(
        1, 3, 9, 27
    )
    private fun familiesProve(c: Census, first: Family, gaps0: Long, k: Int, frozen: Long, ask0: Int): Int {
        var gaps = gaps0
        var ask = ask0
        val sets = LongArray(162)   // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
        val gap = LongArray(3)
        for (i in 0 until k) {
            gap[i] = bit(java.lang.Long.numberOfTrailingZeros(gaps))
            gaps = gaps and (gaps - 1L)
        }
        sets[0] = first.wKing
        sets[1] = first.bKing
        sets[2] = first.wTake
        sets[3] = first.bTake
        sets[4] = first.wBish
        sets[5] = first.bBish
        for (f in 1 until POWER_OF_3[k].toInt()) {
            if (ask == 0) {
                return 0
            }
            val g = Family()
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
            for (i in 0 until k) {
                val state = rest % 3
                val pawn = if (state == 1) south(gap[i]) else north(gap[i])
                rest /= 3
                if (state == 0) {
                    g.wall = g.wall or gap[i]
                    held = held or south(gap[i]) or north(gap[i])
                    continue
                }
                if (state == 1) {
                    g.wp = (g.wp and pawn.inv()) or gap[i]
                } else {
                    g.bp = (g.bp and pawn.inv()) or gap[i]
                }
                val from = 6 * (f - state * POWER_OF_3[i].toInt())
                g.wKing = g.wKing or (sets[from] and gap[i].inv())
                g.bKing = g.bKing or (sets[from + 1] and gap[i].inv())
                g.wTake = g.wTake or sets[from + 2]
                g.bTake = g.bTake or sets[from + 3]
                g.wBish = g.wBish or (sets[from + 4] and gap[i].inv())
                g.bBish = g.bBish or (sets[from + 5] and gap[i].inv())
            }
            ask = familyProves(c, g, frozen, held, ask)
            sets[6 * f] = g.wKing
            sets[6 * f + 1] = g.bKing
            sets[6 * f + 2] = g.wTake
            sets[6 * f + 3] = g.bTake
            sets[6 * f + 4] = g.wBish
            sets[6 * f + 5] = g.bBish
        }
        return ask
    }

    // A level with open pairs: the families first, then the level itself for the sides family A did not leak
    // to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
    private fun pairsLevel(c: Census, gaps: Long, k: Int, frozen: Long, ask: Int): Int {
        var rest = ask
        var proven = 0
        val s = Reach()
        if (k <= MAX_PAIRS) {
            val g = Family()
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
            if (((south(gaps) or north(gaps)) and (g.wFixed or g.bFixed).inv()) == 0L) {
                rest = ask and netLeaksTo(c, s, ask).inv()
                if (rest != 0) {
                    proven = familiesProve(c, g, gaps, k, frozen, rest)
                }
            }
            rest = rest and proven.inv()
        }
        if (rest != 0 && lockLevel(c, frozen, s)) {
            proven = proven or (rest and netLeaksTo(c, s, rest).inv())
        }
        return proven
    }

    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    private class Boxes {
        var wx = 0L
        var bx = 0L
        var wSteps = 0L
        var bSteps = 0L
        var wkHolds = false
        var bkHolds = false
    }

    // The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
    private fun boxedSteps(knights0: Long, rooks: Long, queens: Long, own: Long): Long {
        var knights = knights0
        val straight = rooks or queens
        var steps = sideways(straight) or north(straight) or south(straight) or diagonal(queens)
        if ((steps and own.inv()) != 0L) {
            return 0L
        }
        while (knights != 0L) {
            steps = steps or knightFrom[java.lang.Long.numberOfTrailingZeros(knights)]
            knights = knights and (knights - 1L)
        }
        return if ((steps and own.inv()) != 0L) 0L else steps
    }

    // Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
    // and out of the enemy king's and bishops' reach.
    private fun stillBishops(b: Long, held: Long, enemyReach: Long): Long {
        var still = b and enemyReach.inv()
        var last = 0L
        while (still != last) {
            var m = still
            last = still
            while (m != 0L) {
                val one = bit(java.lang.Long.numberOfTrailingZeros(m))
                m = m and (m - 1L)
                if ((diagonal(one) and (held or last).inv()) != 0L) {
                    still = still and one.inv()
                }
            }
        }
        return still
    }

    // One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
    private fun boxedLevel(c: Census, x: Boxes, frozen: Long, out_: Reach): Boolean {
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
            val wBoxed = wx and (bKing or bBish).inv()
            val bBoxed = bx and (wKing or wBish).inv()
            val walls = frozen or wBoxed or bBoxed
            val wWall = (wp and bTake.inv()) or walls
            val bWall = (bp and wTake.inv()) or walls
            val wf = wFixed and wWall and south(bWall or wFixed)
            val bf = bFixed and bWall and north(wWall or bFixed)
            val wc = fillNorth(wCone, bWall.inv())
            val bc = fillSouth(bCone, wWall.inv())
            val wStill = stillBishops(c.wb, wf or wBoxed, bKing or bBish)
            val bStill = stillBishops(c.bb, bf or bBoxed, wKing or wBish)
            var w = wKing
            var b = bKing
            var wb = wBish
            var bb = bBish
            val open_ = (wf or bf).inv()
            val wOpen = (wf or sideways(south(bf)) or nearBlack or wBoxed or wStill).inv()
            val bOpen = (bf or sideways(north(wf)) or nearWhite or bBoxed or bStill).inv()
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            val wEast = wOpen and FILE_A.inv()
            val wWest = wOpen and FILE_H.inv()
            val bEast = bOpen and FILE_A.inv()
            val bWest = bOpen and FILE_H.inv()
            var wSeen = 0L
            var bSeen = 0L
            while (((w xor wSeen) or (b xor bSeen)) != 0L) {
                var v = w or (w shl 8) or (w ushr 8)
                var u = b or (b shl 8) or (b ushr 8)
                wSeen = w or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                bSeen = b or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
                v = wSeen or (wSeen shl 8) or (wSeen ushr 8)
                u = bSeen or (bSeen shl 8) or (bSeen ushr 8)
                w = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
                b = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
            }
            // and both sides' bishops
            val openEast = open_ and FILE_A.inv()
            val openWest = open_ and FILE_H.inv()
            var wbSeen = 0L
            var bbSeen = 0L
            while (((wb xor wbSeen) or (bb xor bbSeen)) != 0L) {
                var v = (wb shl 8) or (wb ushr 8)
                var u = (bb shl 8) or (bb ushr 8)
                wbSeen = wb or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
                bbSeen = bb or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
                v = (wbSeen shl 8) or (wbSeen ushr 8)
                u = (bbSeen shl 8) or (bbSeen ushr 8)
                wb = wbSeen or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
                bb = bbSeen or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
            }
            val bt = takesSouth(bTake or b, bWall)
            val wt = takesNorth(wTake or w, wWall)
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
        val wLast = wx and (bKing or bBish).inv()
        val bLast = bx and (wKing or wBish).inv()
        if (pawnsBreak(wCone, bCone)) {
            return false
        }
        if (((north(sideways(wCone)) and bx) or (south(sideways(bCone)) and wx)) != 0L) {
            return false   // a pawn can take one
        }
        if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
            return false
        }
        if (((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0L) {
            return false
        }
        // does every step square stay held?
        val wHeld = wFixed or wLast or stillBishops(c.wb, wFixed or wLast, bKing or bBish) or (if (whiteFrozen && x.wkHolds) wk else 0L)
        val bHeld = bFixed or bLast or stillBishops(c.bb, bFixed or bLast, wKing or wBish) or (if (blackFrozen && x.bkHolds) bk else 0L)
        if (((x.wSteps and wHeld.inv()) or (x.bSteps and bHeld.inv())) != 0L) {
            return false
        }
        out_.wCone = wCone
        out_.bCone = bCone
        out_.wKing = wKing
        out_.bKing = bKing
        out_.wBish = wBish
        out_.bBish = bBish
        out_.boxed = wx or bx
        return true
    }

    // A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
    private fun rookOrQueenFree(b: LongArray): Boolean {
        val w = b[WHITE or ROOK] or b[WHITE or QUEEN]
        val v = b[BLACK or ROOK] or b[BLACK or QUEEN]
        return ((sideways(w) and b[WHITE].inv()) or (sideways(v) and b[BLACK].inv())) != 0L
    }

    // The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
    private fun boxedTest(b: LongArray, side: Int, castling: Int, ask: Int): Int {
        val wk = b[WHITE or KING]
        val bk = b[BLACK or KING]
        val none = 0L
        val x = Boxes()
        x.wx = b[WHITE or KNIGHT] or b[WHITE or ROOK] or b[WHITE or QUEEN]
        x.bx = b[BLACK or KNIGHT] or b[BLACK or ROOK] or b[BLACK or QUEEN]
        // A frozen king may hold a step only without a castling right left, and not where a castling leaves
        // it beside its rook (the tests are not asked after a castling).
        x.wkHolds = (castling and 3) == 0 && (b[WHITE or ROOK] and (((wk and bit(6)) ushr 1) or ((wk and bit(2)) shl 1))) == 0L
        x.bkHolds = (castling and 12) == 0 && (b[BLACK or ROOK] and (((bk and bit(62)) ushr 1) or ((bk and bit(58)) shl 1))) == 0L
        x.wSteps = boxedSteps(b[WHITE or KNIGHT], b[WHITE or ROOK], b[WHITE or QUEEN], b[WHITE] and (if (x.wkHolds) none else wk).inv())
        if (x.wx != 0L && x.wSteps == 0L) {
            return 0
        }
        x.bSteps = boxedSteps(b[BLACK or KNIGHT], b[BLACK or ROOK], b[BLACK or QUEEN], b[BLACK] and (if (x.bkHolds) none else bk).inv())
        if (x.bx != 0L && x.bSteps == 0L) {
            return 0
        }
        val c = Census()
        takeCensus(b, side, c)
        val held = c.wp or c.bp or sideways(north(c.wp) or south(c.bp))
        var open_ = ask
        val s = Reach()
        for (i in 0 until 3) {
            if (open_ == 0) {
                break
            }
            val frozen = if (i == 0) 0L else if (i == 1) wk else bk
            val own = if (i == 1) x.wx or c.wb else x.bx or c.bb
            if (frozen != 0L && (kingFrom[java.lang.Long.numberOfTrailingZeros(frozen)] and (held or own).inv()) != 0L) {
                continue
            }
            if (boxedLevel(c, x, frozen, s)) {
                open_ = netLeaksTo(c, s, open_)
            }
        }
        return ask and open_.inv()
    }

    // The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
    // no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
    private fun materStuck(b: LongArray, flagged: Int): Boolean {
        val mater = flagged xor WHITE
        val white = flagged == WHITE
        val pawns = b[flagged or PAWN]
        val king = b[flagged or KING]
        val enemyPawns = b[mater or PAWN]
        val enemyKing = b[mater or KING]
        val occ = pawns or king or enemyPawns or enemyKing
        val up = ahead(pawns, white)
        val enemyUp = ahead(enemyPawns, !white)
        if ((enemyUp and occ.inv()) != 0L && (up and occ.inv()) != 0L) {
            return false
        }
        val hits = pawnHits(pawns, white)
        val enemyHits = pawnHits(enemyPawns, !white)
        if ((hits and (enemyPawns or enemyKing)) != 0L) {
            return false   // a capture is left
        }
        val one = up and occ.inv()
        val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
        val pushes = one or two
        val near = kingFrom[java.lang.Long.numberOfTrailingZeros(enemyKing)]
        val steps = kingFrom[java.lang.Long.numberOfTrailingZeros(king)] and pawns.inv() and enemyHits.inv() and near.inv()
        val check = (king and enemyHits) != 0L
        if (check && steps == 0L) {
            return false   // mated now
        }
        val stays = pushes != 0L && !check   // a pawn moves instead: the king stays
        if (steps == 0L && !stays) {
            return true   // stalemate now
        }
        // next to the king wherever it goes
        var covered = if (stays) kingFrom[java.lang.Long.numberOfTrailingZeros(king)] else ALL
        var m = steps
        while (m != 0L) {
            covered = covered and kingFrom[java.lang.Long.numberOfTrailingZeros(m)]
            m = m and (m - 1L)
        }
        if ((enemyUp and (pawns or enemyPawns or enemyKing or (if (steps == 0L) king else 0L)).inv()) != 0L) {
            return false   // a pawn may be freed
        }
        if ((enemyHits and pawns) != 0L) {
            return false   // or take one
        }
        val blocked = pawns and ahead(up and occ, !white)   // these pawns keep their attacks
        if ((near and (enemyPawns or pawnHits(blocked, white) or covered).inv()) != 0L) {
            return false
        }
        if ((pushes and (enemyHits or near)) != 0L) {
            return false   // a push opens a capture
        }
        return (two and sideways(enemyPawns)) == 0L   // no en passant
    }

    // The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
    // move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
    // this one.
    private fun forcedStep(b: LongArray, side: Int, after: LongArray): Boolean {
        val them = side xor WHITE
        val white = side == WHITE
        val king = b[side or KING]
        val own = b[side or PAWN]
        val enemies = b[them or PAWN]
        val checking = pawnHits(king, white) and enemies
        val step = kingFrom[java.lang.Long.numberOfTrailingZeros(king)] and own.inv() and pawnHits(enemies, !white).inv() and kingFrom[java.lang.Long.numberOfTrailingZeros(b[them or KING])].inv()
        if (step == 0L || several(step) || (pawnHits(checking, !white) and own) != 0L) {
            return false
        }
        for (i in 0 until 16) {
            after[i] = b[i]
        }
        after[side or KING] = step
        after[side] = (b[side] and king.inv()) or step
        after[them or PAWN] = enemies and step.inv()
        after[them] = b[them] and step.inv()
        return true
    }

    // One level: of the sides in open, those it leaves open.
    private fun oneLevel(c: Census, gaps: Long, frozen: Long, open_: Int): Int {
        if (gaps != 0L) {
            return open_ and pairsLevel(c, gaps, java.lang.Long.bitCount(gaps), frozen, open_).inv()
        }
        val s = Reach()
        if (!lockLevel(c, frozen, s)) {
            return open_
        }
        return netLeaksTo(c, s, open_)
    }

    // The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
    // frozen at first, then White's, then Black's.
    private fun simpleTest(b: LongArray, side: Int, ask: Int): Int {
        val c = Census()
        takeCensus(b, side, c)
        val gaps = north(c.wp) and south(c.bp) and (c.wp or c.bp).inv()
        var open_ = oneLevel(c, gaps, 0L, ask)
        if (open_ != 0) {
            val held = c.wp or c.bp or sideways(north(c.wp) or south(c.bp))
            if ((kingFrom[java.lang.Long.numberOfTrailingZeros(c.wk)] and held.inv()) == 0L) {
                open_ = oneLevel(c, gaps, c.wk, open_)
            }
            if (open_ != 0 && (kingFrom[java.lang.Long.numberOfTrailingZeros(c.bk)] and held.inv()) == 0L) {
                open_ = oneLevel(c, gaps, c.bk, open_)
            }
            if ((open_ and askBit(side)) != 0 && (c.wb or c.bb) == 0L && materStuck(b, side)) {
                open_ = open_ and askBit(side).inv()
            }
        }
        return ask and open_.inv()
    }

    // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
    private fun lockBoard(b: LongArray, side: Int, castling: Int, ask: Int): Int {
        val bishops = b[WHITE or BISHOP] or b[BLACK or BISHOP]
        val simple = b[WHITE or PAWN] or b[BLACK or PAWN] or b[WHITE or KING] or b[BLACK or KING] or bishops
        if ((b[WHITE] or b[BLACK]) != simple) {
            return if (rookOrQueenFree(b)) 0 else boxedTest(b, side, castling, ask)
        }
        if (bishops == 0L && (pawnHits(b[side or KING], side == WHITE) and b[(side xor WHITE) or PAWN]) != 0L) {
            val after = LongArray(16)
            if (forcedStep(b, side, after)) {
                return simpleTest(after, side xor WHITE, ask)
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
    private fun canMove(b: LongArray, mover: Int, enPassant: Int): Boolean {
        val other = mover xor WHITE
        val white = mover == WHITE
        var pawns = b[mover or PAWN]
        val king = b[mover or KING]
        val occ = b[WHITE] or b[BLACK]
        val k = java.lang.Long.numberOfTrailingZeros(king)
        val steps = kingFrom[k] and b[mover].inv()
        if (steps != 0L && (steps and attacksOf(b, other, occ and king.inv()).inv()) != 0L) {
            return true
        }
        if (pawns == 0L) {
            return false
        }
        val bishops = b[other or BISHOP] or b[other or QUEEN]
        val rooks = b[other or ROOK] or b[other or QUEEN]
        val checking = (pawnHits(king, white) and b[other or PAWN]) or (knightFrom[k] and b[other or KNIGHT]) or slidersOn(k, occ, bishops, rooks)
        if (several(checking)) {
            return false
        }
        val evade = if (checking == 0L) ALL else squaresBetween(k, java.lang.Long.numberOfTrailingZeros(checking)) or checking
        var pinned = 0L
        var snipers = snipersOn(k, bishops, rooks)
        while (snipers != 0L) {
            val onLine = squaresBetween(k, java.lang.Long.numberOfTrailingZeros(snipers)) and occ
            snipers = snipers and (snipers - 1L)
            if (onLine != 0L && !several(onLine)) {
                pinned = pinned or (onLine and pawns)
            }
        }
        val passant = if (enPassant < 64) bit(enPassant) else 0L
        while (pawns != 0L) {
            val from = java.lang.Long.numberOfTrailingZeros(pawns)
            val pawn = bit(from)
            val one = ahead(pawn, white) and occ.inv()
            val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
            val hits = pawnHits(pawn, white)
            val line = if ((pinned and pawn) != 0L) lineThrough(k, from) else ALL
            val capture = hits and passant and line
            pawns = pawns and (pawns - 1L)
            if (((one or two or (hits and b[other])) and line and evade) != 0L) {
                return true
            }
            // an en passant capture answers the check of the pawn it takes too
            if (capture != 0L && (checking == 0L || ((ahead(capture, !white) and checking) or (evade and capture)) != 0L)) {
                return true
            }
        }
        return false
    }

    // After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
    // a legal move? With quiet, a move that gives check counts as one that leaves it a move.
    private fun leavesAMove(b: LongArray, side: Int, from: Int, to: Int, kind: Int, now: Int, two: Boolean, enPassant: Boolean, quiet: Boolean): Boolean {
        val mater = side xor WHITE
        val after = LongArray(16)
        val t = bit(to)
        val taken = if (enPassant) ahead(t, mater == WHITE) else t and b[mater]
        for (i in 0 until 16) {
            after[i] = b[i]
        }
        after[side or kind] = after[side or kind] xor bit(from)
        after[side] = after[side] xor (bit(from) or t)
        after[mater or PAWN] = after[mater or PAWN] and taken.inv()
        after[mater] = after[mater] and taken.inv()
        after[side or now] = after[side or now] or t
        if (canMove(after, mater, if (two) (from + to) shr 1 else 64)) {
            return true
        }
        return quiet && (attacksOf(after, side, after[WHITE] or after[BLACK]) and after[mater or KING]) != 0L
    }

    // Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
    // quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
    // (false) with a castling right of side's, or where no single move can mend what is open.
    private val PIECE_KINDS = byteArrayOf(
        KNIGHT.toByte(), BISHOP.toByte(), ROOK.toByte(), QUEEN.toByte()
    )
    private fun everyMoveSticks(b: LongArray, side: Int, castling: Int, enPassant: Int, quiet: Boolean, noneIsRight: Boolean): Boolean {
        val mater = side xor WHITE
        val white = side == WHITE
        val enemyPawns = b[mater or PAWN]
        val enemyKing = b[mater or KING]
        val own = b[side]
        val king = b[side or KING]
        val occ = b[WHITE] or b[BLACK]
        if (b[mater] != (enemyPawns or enemyKing)) {
            return false
        }
        if ((castling and (if (white) 3 else 12)) != 0) {
            return false
        }
        val enemyHits = pawnHits(enemyPawns, !white)
        if (!quiet && (several(ahead(enemyPawns, !white) and occ.inv()) || several(enemyHits and own))) {
            return false
        }
        val checking = pawnHits(king, white) and enemyPawns
        val check = checking != 0L
        val twice = several(checking)
        var any = false
        if (twice && !quiet) {
            return false
        }
        // in check: the king's steps, and taking the checking pawn
        val allowed = if (!check) ALL else if (twice) 0L else checking
        val k = java.lang.Long.numberOfTrailingZeros(king)
        var targets = kingFrom[k] and own.inv() and enemyHits.inv() and kingFrom[java.lang.Long.numberOfTrailingZeros(enemyKing)].inv()
        while (targets != 0L) {
            any = true
            if (leavesAMove(b, side, k, java.lang.Long.numberOfTrailingZeros(targets), KING, KING, false, false, quiet)) {
                return false
            }
            targets = targets and (targets - 1L)
        }
        for (i in 0 until 4) {
            val kind = PIECE_KINDS[i].toInt()
            var pieces = b[side or kind]
            while (pieces != 0L) {
                val from = java.lang.Long.numberOfTrailingZeros(pieces)
                pieces = pieces and (pieces - 1L)
                targets = 0L
                if (kind == KNIGHT) {
                    targets = knightFrom[from]
                }
                if (kind == BISHOP || kind == QUEEN) {
                    targets = targets or bishopFrom(from, occ)
                }
                if (kind == ROOK || kind == QUEEN) {
                    targets = targets or rookFrom(from, occ)
                }
                targets = targets and own.inv() and allowed
                while (targets != 0L) {
                    any = true
                    if (leavesAMove(b, side, from, java.lang.Long.numberOfTrailingZeros(targets), kind, kind, false, false, quiet)) {
                        return false
                    }
                    targets = targets and (targets - 1L)
                }
            }
        }
        var passant = if (enPassant == NO_SQUARE) 0L else bit(enPassant)
        var pawns = b[side or PAWN]
        if (check && (twice || (ahead(passant, !white) and checking) == 0L)) {
            passant = 0L
        }
        while (pawns != 0L) {
            val from = java.lang.Long.numberOfTrailingZeros(pawns)
            val hits = pawnHits(bit(from), white)
            val one = if (check) 0L else ahead(bit(from), white) and occ.inv()
            val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
            pawns = pawns and (pawns - 1L)
            targets = one or two or (hits and b[mater] and allowed) or (hits and passant)
            while (targets != 0L) {
                val to = java.lang.Long.numberOfTrailingZeros(targets)
                any = true
                targets = targets and (targets - 1L)
                if (to < 8 || to > 55) {
                    for (i in 0 until 4) {
                        if (leavesAMove(b, side, from, to, PAWN, PIECE_KINDS[i].toInt(), false, false, quiet)) {
                            return false
                        }
                    }
                } else if (leavesAMove(b, side, from, to, PAWN, PAWN, (two and bit(to)) != 0L, (hits and passant and bit(to)) != 0L, quiet)) {
                    return false
                }
            }
        }
        return any || (if (quiet) noneIsRight else !check)
    }

    // The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
    // has none or more than one.
    private fun onlyMove(b: LongArray, side: Int): Int {
        val other = side xor WHITE
        var move = -1
        val white = side == WHITE
        var pawns = b[side or PAWN]
        val king = b[side or KING]
        val occ = b[WHITE] or b[BLACK]
        val k = java.lang.Long.numberOfTrailingZeros(king)
        var steps = kingFrom[k] and b[side].inv()
        if (steps != 0L) {
            steps = steps and attacksOf(b, other, occ and king.inv()).inv()
        }
        if (several(steps)) {
            return -1
        }
        if (steps != 0L) {
            move = k or (java.lang.Long.numberOfTrailingZeros(steps) shl 6)
        }
        val bishops = b[other or BISHOP] or b[other or QUEEN]
        val rooks = b[other or ROOK] or b[other or QUEEN]
        val checking = (pawnHits(king, white) and b[other or PAWN]) or (knightFrom[k] and b[other or KNIGHT]) or slidersOn(k, occ, bishops, rooks)
        if (several(checking)) {
            return move
        }
        val evade = if (checking == 0L) ALL else squaresBetween(k, java.lang.Long.numberOfTrailingZeros(checking)) or checking
        var pinned = 0L
        var snipers = snipersOn(k, bishops, rooks)
        while (snipers != 0L) {
            val onLine = squaresBetween(k, java.lang.Long.numberOfTrailingZeros(snipers)) and occ
            snipers = snipers and (snipers - 1L)
            if (onLine != 0L && !several(onLine)) {
                pinned = pinned or (onLine and pawns)
            }
        }
        while (pawns != 0L) {
            val from = java.lang.Long.numberOfTrailingZeros(pawns)
            val pawn = bit(from)
            val one = ahead(pawn, white) and occ.inv()
            val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
            var targets = (one or two or (pawnHits(pawn, white) and b[other])) and evade
            pawns = pawns and (pawns - 1L)
            if ((pinned and pawn) != 0L) {
                targets = targets and lineThrough(k, from)
            }
            if (targets == 0L) {
                continue
            }
            if (move >= 0 || several(targets) || (targets and (RANK_1 or RANK_8)) != 0L) {
                return -1   // a promotion is four moves
            }
            move = from or (java.lang.Long.numberOfTrailingZeros(targets) shl 6)
        }
        return move
    }

    // The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
    // moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
    // en passant right.
    private fun stalematedOn(b: LongArray, side: Int, castling: Int, flagged: Int): Boolean {
        val mater = flagged xor WHITE
        if (b[flagged] != (b[flagged or PAWN] or b[flagged or KING])) {
            return false
        }
        if ((b[mater or KNIGHT] or b[mater or ROOK] or b[mater or QUEEN]) != 0L) {
            return false
        }
        if (side == mater) {
            return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false)
        }
        val move = onlyMove(b, flagged)
        if (move < 0) {
            return false
        }
        val from = move and 63
        val to = move shr 6
        val f = bit(from)
        val t = bit(to)
        val after = LongArray(16)
        for (i in 0 until 16) {
            after[i] = b[i]
        }
        after[mater or PAWN] = after[mater or PAWN] and t.inv()
        after[mater or BISHOP] = after[mater or BISHOP] and t.inv()
        after[mater] = after[mater] and t.inv()
        after[flagged or (if ((b[flagged or KING] and f) != 0L) KING else PAWN)] = after[flagged or (if ((b[flagged or KING] and f) != 0L) KING else PAWN)] xor (f or t)
        after[flagged] = after[flagged] xor (f or t)
        val two = (b[flagged or PAWN] and f) != 0L && (to == from + 16 || from == to + 16)
        return everyMoveSticks(after, mater, castling, if (two) (from + to) shr 1 else NO_SQUARE, true, true)
    }

    // ==== 7. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private fun kingsStand(p: Pieces): Boolean {
        if (p.whiteKing == 0L || p.blackKing == 0L || several(p.whiteKing) || several(p.blackKing)) {
            return false
        }
        return (zone(p.whiteKing) and p.blackKing) == 0L
    }

    // The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
    private fun writeBoards(p: Pieces, b: LongArray) {
        b[WHITE or PAWN] = p.whitePawns
        b[BLACK or PAWN] = p.blackPawns
        b[WHITE or KING] = p.whiteKing
        b[BLACK or KING] = p.blackKing
        b[WHITE or BISHOP] = p.whiteBishops
        b[BLACK or BISHOP] = p.blackBishops
        b[WHITE or KNIGHT] = p.whiteKnights
        b[BLACK or KNIGHT] = p.blackKnights
        b[WHITE or ROOK] = p.whiteRooks
        b[BLACK or ROOK] = p.blackRooks
        b[WHITE or QUEEN] = p.whiteQueens
        b[BLACK or QUEEN] = p.blackQueens
        b[WHITE] = p.whitePawns or p.whiteKing or p.whiteBishops or p.whiteKnights or p.whiteRooks or p.whiteQueens
        b[BLACK] = p.blackPawns or p.blackKing or p.blackBishops or p.blackKnights or p.blackRooks or p.blackQueens
    }

    // Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
    // stalemated flagged side.
    private fun provenSides(p: Pieces, ask: Int, locks: Boolean, stalemates: Boolean): Int {
        if (p.enPassant || !kingsStand(p)) {
            return 0
        }
        val b = LongArray(16)
        writeBoards(p, b)
        val side = if (p.whiteToMove) WHITE else BLACK
        val castling = (if (p.whiteCastles) 3 else 0) or (if (p.blackCastles) 12 else 0)
        var proven = if (locks) lockBoard(b, side, castling, ask) else 0
        if (stalemates) {
            if ((ask and proven.inv() and ASK_WHITE) != 0 && stalematedOn(b, side, castling, WHITE)) {
                proven = proven or ASK_WHITE
            }
            if ((ask and proven.inv() and ASK_BLACK) != 0 && stalematedOn(b, side, castling, BLACK)) {
                proven = proven or ASK_BLACK
            }
        }
        return proven
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    fun cannotBeMated(p: Pieces, white: Boolean): Boolean {
        return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, true, true) != 0
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    fun neverMated(p: Pieces): Int {
        return provenSides(p, ASK_BOTH, true, true)
    }

    // Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    // stalemated flagged side.
    fun locked(p: Pieces, white: Boolean): Boolean {
        return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, true, false) != 0
    }

    fun stalematedFlagged(p: Pieces, white: Boolean): Boolean {
        return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, false, true) != 0
    }

    // ==== 8. A FEN's pieces ====

    // The first byte of the text's next field from i on: past what is left of this one, and the spaces.
    private fun nextField(text: ByteArray, n: Int, i0: Int): Int {
        var i = i0
        while (i < n && text[i].toInt() != 32) {
            i++
        }
        while (i < n && text[i].toInt() == 32) {
            i++
        }
        return i
    }

    // A letter of the castling field: does it name a right whose king and rook stand in place?
    private fun rightStands(p: Pieces, c: Int, white: Boolean): Boolean {
        val king = if (white) p.whiteKing and RANK_1 else p.blackKing and RANK_8
        var rooks = if (white) p.whiteRooks and RANK_1 else p.blackRooks and RANK_8
        if (king == 0L) {
            return false
        }
        val up = if (white) c else c - 32
        val kingFile = java.lang.Long.numberOfTrailingZeros(king) and 7
        while (rooks != 0L) {
            val file = java.lang.Long.numberOfTrailingZeros(rooks) and 7
            rooks = rooks and (rooks - 1L)
            if (up == 75 && file > kingFile) {
                return true
            }
            if (up == 81 && file < kingFile) {
                return true
            }
            if (up != 75 && up != 81 && file == up - 65 && file != kingFile) {
                return true
            }
        }
        return false
    }

    // For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
    // 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
    private val FEN_MAN = byteArrayOf(
        11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
        11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76,
        92, 108, 124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10,
        8, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11,
        7, 11, 1, 11, 9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
    )
    // The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
    private fun readBoard(p: Pieces, text: ByteArray, n: Int): Int {
        val sets = LongArray(13)
        var i = 0
        var sq = 56
        var end = 64
        for (k in 0 until 13) {
            sets[k] = 0L
        }
        while (i < n && text[i].toInt() != 32) {
            val c = text[i].toInt()
            i++
            if (c == 47) {
                end -= 8
                sq = end - 8
                if (end == 0) {
                    break
                }
                continue
            }
            val man = if (c < 128) FEN_MAN[c].toInt() else 11
            if (sq < end) {
                sets[man and 15] = sets[man and 15] or bit(sq)
            }
            sq += (man shr 4) + 1
        }
        p.whitePawns = sets[0]
        p.blackPawns = sets[1]
        p.whiteKing = sets[2]
        p.blackKing = sets[3]
        p.whiteBishops = sets[4]
        p.blackBishops = sets[5]
        p.whiteKnights = sets[6]
        p.blackKnights = sets[7]
        p.whiteRooks = sets[8]
        p.blackRooks = sets[9]
        p.whiteQueens = sets[10]
        p.blackQueens = sets[11]
        return nextField(text, n, i)
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    private fun readFields(p: Pieces, text: ByteArray, n: Int, from: Int) {
        val white = from >= n || text[from].toInt() != 98
        var i = nextField(text, n, from)
        p.whiteToMove = white
        while (i < n && text[i].toInt() != 32) {
            val c = text[i].toInt()
            i++
            if (c >= 65 && c <= 90 && rightStands(p, c, true)) {
                p.whiteCastles = true
            }
            if (c >= 97 && c <= 122 && rightStands(p, c, false)) {
                p.blackCastles = true
            }
        }
        i = nextField(text, n, i)
        if (i + 1 >= n) {
            return
        }
        val targetFile = text[i].toInt() - 97
        val targetRank = text[i + 1].toInt() - 49
        if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
            return
        }
        val target = bit(8 * targetRank + targetFile)
        p.enPassant = (if (white) sideways(south(target)) and p.whitePawns else sideways(north(target)) and p.blackPawns) != 0L
    }

    private fun readPieces(p: Pieces, text: ByteArray, n: Int) {
        val from = readBoard(p, text, n)
        readFields(p, text, n, from)
    }

    /** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
    fun fromFen(fen: String): Pieces {
        val p = Pieces()
        readPieces(p, fen.toByteArray(Charsets.ISO_8859_1), fen.length)
        return p
    }
}
