/**
 * Mateless's clock bound, in its simplest form.
 *
 * Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
 * Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
 * how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
 * first, and the search (Arbiter.kt) need not look at that position's moves.
 *
 * The answer is a lower bound: it never says "too late" of something that can come in time. Every
 * man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
 *
 *   a mate       on some square the king can walk to, one man checks it and the men of the other side
 *                together cover every flight the pawns leave open, or a man of its own stands
 *                there. Each of them walks to the square it covers its share from.
 *   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
 *   a pawn move  at once, or once the man in front of the pawn has stepped aside.
 *
 * The two sides move in turns and either may wait, so the plies follow from the moves each side
 * needs.
 *
 * Squares: a1 = 0, b1 = 1, ..., h8 = 63.
 */
class Clock(board: String, private val white: Boolean) {   // the side asked about
    /** A man on a square. */
    private class Man(val man: Char, val square: Int)
    /** A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the net). */
    private class Help(val moves: Int, val covers: Int)

    private val pawns: String = board.map { if (kind(it) == 'p') it else '.' }.joinToString("")   // the board with nothing but its pawns
    private val guardedByWhite = pawnAttacks('P', 1)     // the squares each side's pawns attack
    private val guardedByBlack = pawnAttacks('p', -1)
    private val counts: Set<Char> = "PNBRQpnbrq".filter { leavesAMate(board.replaceFirst(it.toString(), "")) }.toSet()
    private val distances = HashMap<Pair<Char, Int>, IntArray>()              // what is worked out once, when asked
    private val helps = HashMap<Triple<Char, Int, Int>, List<Help>>()

    private fun pawnAttacks(pawn: Char, up: Int): Long =
        (0..63).filter { pawns[it] == pawn }.fold(0L) { all, sq ->
            listOf(-1, 1).filter { onBoard(sq % 8 + it, sq / 8 + up) }.fold(all) { set, df -> set or (1L shl (sq + 8 * up + df)) }
        }

    /** A capture does not count when it leaves the other side a bare king, or one knight or bishop
     * against a bare king. men: those left after it. */
    private fun leavesAMate(men: String): Boolean {
        val left = men.filter { it != '.' && kind(it) != 'k' }
        val others = left.filter { !isOwn(it, white) }
        return others.length > 1 || (others.length == 1 && !(kind(others[0]) in "nb" && left.length == 1))
    }

    private fun guarded(byWhite: Boolean): Long = if (byWhite) guardedByWhite else guardedByBlack

    /** The squares a man attacks: up to the first pawn, which it attacks too. */
    private fun attacks(man: Char, from: Int): Long {
        var set = 0L
        for ((df, dr) in steps(kind(man))) {
            var f = from % 8 + df
            var r = from / 8 + dr
            while (onBoard(f, r)) {
                set = set or (1L shl (8 * r + f))
                if (kind(man) in "nk" || pawns[8 * r + f] != '.') break
                f += df
                r += dr
            }
        }
        return set
    }

    /** The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
     * attacks. */
    private fun distances(man: Char, from: Int): IntArray = distances.getOrPut(man to from) {
        val d = IntArray(64) { FAR }
        val closed = if (kind(man) == 'k') guarded(!isWhite(man)) else 0L
        val queue = mutableListOf(from)
        d[from] = 0
        var q = 0
        while (q < queue.size) {
            val at = queue[q++]
            val next = attacks(man, at) and closed.inv()
            for (to in 0..63)
                if (has(next, to) && pawns[to] == '.' && d[to] == FAR) {
                    d[to] = d[at] + 1
                    queue += to
                }
        }
        d
    }

    /** Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
     * board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
     * passant capture stands near the move rule: the pawn has just moved.) */
    fun inTime(board: String, whiteToMove: Boolean, plies: Int): Boolean {
        val men = (0..63).filter { board[it] != '.' && kind(board[it]) != 'p' }.map { Man(board[it], it) }
        return exitInTime(board, men, whiteToMove, plies) || mateInTime(men, whiteToMove, plies)
    }

    // ---- A capture or a pawn move ----

    private fun exitInTime(board: String, men: List<Man>, whiteToMove: Boolean, plies: Int): Boolean = (0..63).any { sq ->
        val man = board[sq]
        val byWhite = !isWhite(man)
        val first = whiteToMove == byWhite   // the side that takes it is to move
        val takers = men.filter { isOwn(it.man, byWhite) }
        when {
            man == '.' || kind(man) == 'k' -> false
            kind(man) == 'p' -> {
                val ahead = sq + if (byWhite) -8 else 8
                (pawns[ahead] == '.' && (if (first || board[ahead] != '.') 2 else 1) <= plies) ||   // it advances
                    listOf(-1, 1).any {   // it takes a pawn
                        onBoard(sq % 8 + it, 0) && isOwn(pawns[ahead + it], byWhite) && pawns[ahead + it] in counts &&
                            (if (first) 2 else 1) <= plies
                    } ||
                    (man in counts && takers.any { taker ->   // a man takes it
                        val d = distances(taker.man, taker.square)
                        (0..63).any { d[it] != FAR && line(d[it] + 1, 0, first) <= plies && has(attacks(taker.man, it), sq) }
                    })
            }
            man !in counts -> false
            else -> {
                val own = distances(man, sq)
                takers.any { taker ->   // a man takes it, on the way or on its square
                    val d = distances(taker.man, taker.square)
                    (0..63).any { it != taker.square && d[it] != FAR && own[it] != FAR && line(d[it], own[it], first) <= plies }
                } || (0..63).any {   // a pawn takes it
                    has(guarded(byWhite), it) && own[it] != FAR && line(1, own[it], first) <= plies
                }
            }
        }
    }

    // ---- A mate ----

    /** The squares of the net round a king on k: k itself, then the flights the pawns leave open. */
    private fun net(k: Int): List<Int> = listOf(k) + steps('k')
        .filter { (df, dr) -> onBoard(k % 8 + df, k / 8 + dr) }.map { (df, dr) -> k + 8 * dr + df }
        .filter { !isOwn(pawns[it], white) && !has(guarded(!white), it) }

    /** The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
     * nothing more than one before it is left out. A king covers nothing from beside the other king, so
     * it never gives the check. */
    private fun helps(m: Man, k: Int): List<Help> = helps.getOrPut(Triple(m.man, m.square, k)) {
        val squares = net(k)
        val d = distances(m.man, m.square)
        val ways = mutableListOf<Help>()
        for (to in (0..63).filter { d[it] != FAR && it != k }.sortedBy { d[it] }) {
            if (kind(m.man) == 'k' && Math.abs(to % 8 - k % 8) <= 1 && Math.abs(to / 8 - k / 8) <= 1) continue
            val set = attacks(m.man, to)
            val covers = squares.foldIndexed(0) { i, bits, sq -> if (has(set, sq)) bits or (1 shl i) else bits }
            if (covers != 0 && ways.all { covers and it.covers.inv() != 0 }) ways += Help(d[to], covers)
        }
        ways
    }

    /** Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
     * more than EXACT_MEN men: can each square alone be covered by one of them? */
    private fun covered(men: List<Man>, k: Int, need: Int, moves: Int): Boolean {
        if (need == 0) return true
        if (men.size > EXACT_MEN) {
            val found = men.flatMap { helps(it, k) }.filter { it.moves <= moves }.fold(0) { bits, way -> bits or way.covers }
            return need and found.inv() == 0
        }
        if (men.isEmpty()) return false
        val others = men.drop(1)
        return covered(others, k, need, moves) ||   // without the first man
            helps(men[0], k).any {
                it.moves <= moves && it.covers and need != 0 && covered(others, k, need and it.covers.inv(), moves - it.moves)
            }
    }

    /** Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
     * stand on a flight, with kingMoves moves left between them and the king; the other side has
     * `moves`. */
    private fun closes(men: List<Man>, own: List<Man>, k: Int, need: Int, kingMoves: Int, moves: Int): Boolean {
        if (own.isEmpty()) return covered(men, k, need, moves)
        val others = own.drop(1)
        if (closes(men, others, k, need, kingMoves, moves)) return true
        val squares = net(k)
        val d = distances(own[0].man, own[0].square)
        return (1 until squares.size).any {
            (need shr it) and 1 != 0 && d[squares[it]] <= kingMoves &&
                closes(men, others, k, need and (1 shl it).inv(), kingMoves - d[squares[it]], moves)
        }
    }

    private fun mateInTime(men: List<Man>, whiteToMove: Boolean, plies: Int): Boolean {
        val first = whiteToMove != white                          // the side that mates is to move
        val moves = if (first) (plies + 1) / 2 else plies / 2     // the moves it has
        val kingMoves = if (first) moves - 1 else moves           // and the other side
        if (moves < 1) return false
        val (own, others) = men.partition { isOwn(it.man, white) }
        val king = own.first { kind(it.man) == 'k' }
        val d = distances(king.man, king.square)
        return (0..63).any { k ->
            d[k] <= kingMoves && !has(guarded(!white), k) &&
                closes(others, own.filter { it !== king }, k, (1 shl net(k).size) - 1, kingMoves - d[k], moves)
        }
    }

    private companion object {
        const val FAR = 99        // the moves to a square a man never reaches
        const val EXACT_MEN = 4   // with more men than this, the cover of a net is counted roughly

        val KNIGHT_STEPS = listOf(1 to 2, 2 to 1, 2 to -1, 1 to -2, -1 to -2, -2 to -1, -2 to 1, -1 to 2)
        val ROOK_STEPS = listOf(1 to 0, 0 to 1, -1 to 0, 0 to -1)
        val BISHOP_STEPS = listOf(1 to 1, -1 to 1, -1 to -1, 1 to -1)
        val KING_STEPS = ROOK_STEPS + BISHOP_STEPS

        fun steps(kind: Char): List<Pair<Int, Int>> = when (kind) {
            'n' -> KNIGHT_STEPS
            'r' -> ROOK_STEPS
            'b' -> BISHOP_STEPS
            else -> KING_STEPS
        }

        fun isWhite(man: Char): Boolean = man in 'A'..'Z'
        fun isOwn(man: Char, white: Boolean): Boolean = if (white) isWhite(man) else man in 'a'..'z'
        fun kind(man: Char): Char = if (isWhite(man)) man + 32 else man
        fun onBoard(file: Int, rank: Int): Boolean = file in 0..7 && rank in 0..7
        fun has(set: Long, sq: Int): Boolean = (set shr sq) and 1L != 0L

        /** The plies until one side has made `moves` moves, the last of them ending the line, and the other
         * side `others` before it; first: the side that ends the line is to move. */
        fun line(moves: Int, others: Int, first: Boolean): Int =
            if (first) 2 * maxOf(moves, others + 1) - 1 else 2 * maxOf(moves, others)
    }
}
