// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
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
        var others = 0L   // knights, rooks and queens of both sides
        var enPassant = false   // the side to move can capture en passant
    }

    // ==== 2. Bitboards ====

    private const val ALL = -1L
    private const val FILE_A = 0x0101010101010101L
    private const val FILE_H = -0x7F7F7F7F7F7F7F80L
    private const val RANK_1 = 0xFFL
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

    // ==== 3. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private const val ASK_WHITE = 1
    private const val ASK_BLACK = 2
    private const val ASK_BOTH = 3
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

    // One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private fun lockLevel(c: Census, out_: Reach): Boolean {
        val wp = c.wp
        val bp = c.bp
        if (pawnsBreak(fillNorth(wp, (bp and c.wk.inv()).inv()), fillSouth(bp, (wp and c.bk.inv()).inv()))) {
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
        while (changed) {
            val wWallBefore = wWall
            val bWallBefore = bWall
            wWall = wp and bTake.inv()
            bWall = bp and wTake.inv()
            val wf = wFixed and wWall and south(bWall or wFixed)
            val bf = bFixed and bWall and north(wWall or bFixed)
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break
            }
            var w = wKing
            var b = bKing
            val wOpen = (wf or sideways(south(bf))).inv()
            val bOpen = (bf or sideways(north(wf))).inv()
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

    // Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
    // bishops of one side on one colour.
    private fun lockCensus(c: Census, ask: Int): Int {
        if ((c.wTwin or c.bTwin) != 0L) {
            return 0
        }
        val s = Reach()
        if (!lockLevel(c, s)) {
            return 0
        }
        return ask and netLeaksTo(c, s, ask).inv()
    }

    // ==== 4. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private fun kingsStand(p: Pieces): Boolean {
        if (p.whiteKing == 0L || p.blackKing == 0L || several(p.whiteKing) || several(p.blackKing)) {
            return false
        }
        return (zone(p.whiteKing) and p.blackKing) == 0L
    }

    // Of the sides in ask, those the lock proves.
    private fun provenSides(p: Pieces, ask: Int): Int {
        if (p.others != 0L || p.enPassant || !kingsStand(p)) {
            return 0
        }
        val c = Census()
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
    fun cannotBeMated(p: Pieces, white: Boolean): Boolean {
        return provenSides(p, if (white) ASK_WHITE else ASK_BLACK) != 0
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    fun neverMated(p: Pieces): Int {
        return provenSides(p, ASK_BOTH)
    }

    // ==== 5. A FEN's pieces ====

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
        p.others = sets[6] or sets[7] or sets[8] or sets[9] or sets[10] or sets[11]
        return nextField(text, n, i)
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    private fun readFields(p: Pieces, text: ByteArray, n: Int, from: Int) {
        val white = from >= n || text[from].toInt() != 98
        var i = nextField(text, n, from)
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
