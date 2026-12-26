/**
 * Mateless's arbiter, full version, in its simplest form.
 *
 * Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
 * resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
 * when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
 * answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
 *
 *   1. the material test   the other side has too little material to mate at all;
 *   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
 *                          side runs into a stalemate whatever is played (Lock.kt);
 *   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
 *                          played in all, in a stalemate or in a position that a rung above proves.
 *   When the search ends without having met a mate:
 *   4. the stuck mater     whatever the side plays, the other side has no legal move;
 *   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
 *   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
 *                          can come before it does (Clock.kt).
 *
 * Sound, not complete: what it proves is certain. What it does not prove stays open: the search
 * met a mate (then the side can be mated), or it reached its last ply or its budget (then the
 * answer is unknown, and the side's opponent is taken to be able to mate).
 *
 * A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
 * since every later position is reached from this one by legal moves. The game also counts
 * repetitions and ends at the move rule and the repetition rule.
 *
 * Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
 * kept from one search to the next. This version leaves all of that out. The answers are the same,
 * and so are the numbers of moves the searches play.
 *
 * Squares: a1 = 0, b1 = 1, ..., h8 = 63.
 */
object Arbiter {
    const val NONE = -1   // no square

    data class Position(
        val board: String,           // the FEN letter of the man on each square, '.' when empty
        val whiteToMove: Boolean,
        val rooks: List<Int>,        // the rooks that may still castle: White's king side and queen side, then Black's
        val enPassant: Int,          // the en passant square, only while a legal capture onto it exists
        val halfmove: Int            // plies since the last capture or pawn move
    )

    data class Move(
        val from: Int,
        val to: Int,                 // castling is the king's move onto its own rook
        val promotion: Char? = null  // 'q', 'r', 'b' or 'n'
    )

    /** What a proof rests on, or why there is none. */
    enum class Reason(val words: String) {
        // proven: by the material test, the lock detector, the Domino search,
        MATERIAL("material"), LOCK("lock"), DOMINO("domino"),
        // the stuck mater, the deep search, the rules
        STUCK("stuck"), DEEP("deep"), RULES("rules"),
        // not proven: the search met a mate, its last ply, or ran out of nodes
        MATE("mate"), HORIZON("horizon"), BUDGET("budget")
    }

    data class Proof(
        val proven: Boolean,         // the side can never be mated
        val reason: Reason,
        val nodes: Int               // the moves the searches played
    )

    enum class Result(val words: String) {
        ONGOING("ongoing"), WHITE_MATES("white checkmates"), BLACK_MATES("black checkmates"), STALEMATE("stalemate"),
        SEVENTY_FIVE_MOVES("75-move rule"), FIVEFOLD("fivefold repetition"), DEAD_POSITION("dead position"),
        WHITE_ON_TIME("white wins on time"), BLACK_ON_TIME("black wins on time"),
        WHITE_BY_RESIGNATION("white wins by resignation"), BLACK_BY_RESIGNATION("black wins by resignation"),
        DRAW_ON_TIME("draw on time"), DRAW_ON_RESIGNATION("draw on resignation"),
        FIFTY_MOVES("50-move rule"), THREEFOLD("threefold repetition")
    }

    private const val DOMINO_PLIES = 3
    private const val DOMINO_NODES = 10
    private const val DEEP_PLIES = 9
    private const val DEEP_NODES = 5000
    private const val RULE_PLIES = 40   // the move rule is asked about from so many plies before it on
    private const val RULE_NODES = 200000

    private val KNIGHT_STEPS = listOf(1 to 2, 2 to 1, 2 to -1, 1 to -2, -1 to -2, -2 to -1, -2 to 1, -1 to 2)
    private val ROOK_STEPS = listOf(1 to 0, 0 to 1, -1 to 0, 0 to -1)
    private val BISHOP_STEPS = listOf(1 to 1, -1 to 1, -1 to -1, 1 to -1)
    private val KING_STEPS = ROOK_STEPS + BISHOP_STEPS

    /** The steps of a piece; a rook, a bishop and a queen repeat theirs. */
    private fun steps(kind: Char): List<Pair<Int, Int>> = when (kind) {
        'n' -> KNIGHT_STEPS
        'r' -> ROOK_STEPS
        'b' -> BISHOP_STEPS
        else -> KING_STEPS
    }

    // ---- The board ----

    private fun isOwn(man: Char, white: Boolean): Boolean = if (white) man in 'A'..'Z' else man in 'a'..'z'
    private fun kind(man: Char): Char = if (man in 'A'..'Z') man + 32 else man           // 'N' and 'n' are both 'n'
    private fun manOf(kind: Char, white: Boolean): Char = if (white) kind - 32 else kind   // White's 'n' is 'N'

    /** The man on a file and rank: '.' when the square is empty, ' ' off the board. */
    private fun at(board: String, file: Int, rank: Int): Char =
        if (file in 0..7 && rank in 0..7) board[8 * rank + file] else ' '

    private fun count(board: String, man: Char): Int = board.count { it == man }

    /** The men on dark squares only; a1 is dark. */
    private fun countOnDark(board: String, man: Char): Int =
        (0..63).count { sq -> board[sq] == man && (sq % 8 + sq / 8) % 2 == 0 }

    /** Does a man of White (byWhite = true) or Black attack the square? */
    private fun attacked(board: String, sq: Int, byWhite: Boolean): Boolean {
        val file = sq % 8
        val rank = sq / 8
        val behind = if (byWhite) rank - 1 else rank + 1   // a white pawn attacks from one rank below
        val pawn = manOf('p', byWhite)
        if (at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn) return true
        if (KNIGHT_STEPS.any { (df, dr) -> at(board, file + df, rank + dr) == manOf('n', byWhite) }) return true
        for ((df, dr) in KING_STEPS) {
            var f = file + df
            var r = rank + dr
            if (at(board, f, r) == manOf('k', byWhite)) return true
            while (at(board, f, r) == '.') { f += df; r += dr }
            val man = at(board, f, r)
            if (man == manOf('q', byWhite) || man == manOf(if (df != 0 && dr != 0) 'b' else 'r', byWhite)) return true
        }
        return false
    }

    private fun inCheck(board: String, white: Boolean): Boolean = attacked(board, board.indexOf(manOf('k', white)), !white)

    // ---- Moves ----

    /** The squares the man on `from` may move to, before asking whether its king is then in check, from
     * a1 to h8. */
    private fun targets(p: Position, from: Int): List<Int> {
        val board = p.board
        val white = p.whiteToMove
        val file = from % 8
        val rank = from / 8
        val kind = kind(board[from])
        val squares = mutableListOf<Int>()
        if (kind == 'p') {
            val up = if (white) 1 else -1
            if (at(board, file, rank + up) == '.') {
                squares += from + 8 * up
                if (rank == (if (white) 1 else 6) && at(board, file, rank + 2 * up) == '.') squares += from + 16 * up
            }
            for (df in listOf(-1, 1)) {
                val man = at(board, file + df, rank + up)
                val to = from + 8 * up + df
                if (isOwn(man, !white) || (man == '.' && to == p.enPassant)) squares += to
            }
        } else {
            for ((df, dr) in steps(kind)) {
                var f = file + df
                var r = rank + dr
                if (kind != 'n' && kind != 'k')
                    while (at(board, f, r) == '.') { squares += 8 * r + f; f += df; r += dr }
                val man = at(board, f, r)
                if (man == '.' || isOwn(man, !white)) squares += 8 * r + f
            }
            if (kind == 'k') squares += (if (white) p.rooks.take(2) else p.rooks.drop(2)).filter { it != NONE }
        }
        return squares.sorted()
    }

    private fun isCastling(p: Position, m: Move): Boolean = kind(p.board[m.from]) == 'k' && isOwn(p.board[m.to], p.whiteToMove)

    /** The board after a move. */
    private fun moveMen(p: Position, m: Move): String {
        val board = p.board.toCharArray()
        val man = board[m.from]
        val first = m.from - m.from % 8
        if (isCastling(p, m)) {
            val rook = board[m.to]
            val kingSide = m.to > m.from
            board[m.from] = '.'
            board[m.to] = '.'
            board[first + (if (kingSide) 6 else 2)] = man
            board[first + (if (kingSide) 5 else 3)] = rook
            return String(board)
        }
        if (kind(man) == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.')
            board[first + m.to % 8] = '.'   // the pawn taken en passant
        board[m.from] = '.'
        board[m.to] = if (m.promotion != null) manOf(m.promotion, p.whiteToMove) else man
        return String(board)
    }

    /** May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
     * else may stand, and the king may not start, pass or land on an attacked square. */
    private fun mayCastle(p: Position, king: Int, rook: Int): Boolean {
        val first = king - king % 8
        val kingTo = first + (if (rook > king) 6 else 2)
        val rookTo = first + (if (rook > king) 5 else 3)
        val kingPath = minOf(king, kingTo)..maxOf(king, kingTo)
        val rookPath = minOf(rook, rookTo)..maxOf(rook, rookTo)
        for (sq in first..first + 7) {
            if ((sq in kingPath || sq in rookPath) && p.board[sq] != '.' && sq != king && sq != rook) return false
            if (sq in kingPath && attacked(p.board, sq, !p.whiteToMove)) return false
        }
        return true
    }

    private fun isLegal(p: Position, m: Move): Boolean {
        if (isCastling(p, m) && !mayCastle(p, m.from, m.to)) return false
        return !inCheck(moveMen(p, m), p.whiteToMove)
    }

    /** The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. */
    fun legalMoves(p: Position): List<Move> {
        val moves = mutableListOf<Move>()
        for (from in 0..63) {
            if (!isOwn(p.board[from], p.whiteToMove)) continue
            for (to in targets(p, from)) {
                if (!isLegal(p, Move(from, to))) continue
                if (kind(p.board[from]) == 'p' && (to < 8 || to >= 56))
                    for (promotion in "qrbn") moves += Move(from, to, promotion)
                else
                    moves += Move(from, to)
            }
        }
        return moves
    }

    /** Can the side to move legally capture onto the en passant square? */
    private fun canCaptureEnPassant(p: Position, square: Int): Boolean {
        val file = square % 8
        val rank = if (p.whiteToMove) 4 else 3   // the rank its pawns capture from
        return listOf(-1, 1).any { df ->
            at(p.board, file + df, rank) == manOf('p', p.whiteToMove) && isLegal(p, Move(8 * rank + file + df, square))
        }
    }

    /** The position after a legal move. */
    fun afterMove(p: Position, m: Move): Position {
        val kind = kind(p.board[m.from])
        val capture = p.board[m.to] != '.' && !isCastling(p, m)
        // A castling right goes when its king moves, or its rook moves or is taken.
        val rooks = p.rooks.mapIndexed { i, rook ->
            val kingMoved = kind == 'k' && (i < 2) == p.whiteToMove
            if (kingMoved || rook == m.from || rook == m.to) NONE else rook
        }
        val q = Position(moveMen(p, m), !p.whiteToMove, rooks, NONE, if (kind == 'p' || capture) 0 else p.halfmove + 1)
        val passed = (m.from + m.to) / 2
        val twoSquares = kind == 'p' && (m.to - m.from == 16 || m.from - m.to == 16)
        return if (twoSquares && canCaptureEnPassant(q, passed)) q.copy(enPassant = passed) else q
    }

    /** The number of lines of `depth` legal moves. */
    fun perft(p: Position, depth: Int): Long {
        if (depth == 0) return 1
        val moves = legalMoves(p)
        if (depth == 1) return moves.size.toLong()
        return moves.map { perft(afterMove(p, it), depth - 1) }.sum()
    }

    /** The position without its halfmove clock: what makes two positions the same. */
    private fun key(p: Position): Position = p.copy(halfmove = 0)

    // ---- Reading a FEN ----

    private fun refused(why: String): Nothing = throw IllegalArgumentException(why)

    /** A field that must be a number or "-": its value (at most 9999), 0 for "-". */
    private fun number(field: String): Int {
        if (field == "-") return 0
        if (!field.all { it in '0'..'9' }) refused("syntax")
        return field.fold(0) { n, c -> minOf(10 * n + (c - '0'), 9999) }
    }

    /** The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
     * rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
     * stands on another file than the rights before it have given: both colours start alike. */
    private fun readCastling(field: String, board: String): List<Int> {
        val rooks = mutableListOf(NONE, NONE, NONE, NONE)
        var kingFile = NONE
        val rookFiles = mutableListOf(NONE, NONE)   // king side, queen side
        for (c in field.replace("-", "")) {
            val white = isOwn(c, true)
            val letter = kind(c)
            val rook = manOf('r', white)
            val first = if (white) 0 else 56
            val row = board.substring(first, first + 8)
            val king = row.indexOf(manOf('k', white))
            if (king < 0) continue
            val file = when (letter) {
                'k' -> row.lastIndexOf(rook)
                'q' -> row.indexOf(rook)
                else -> letter - 'a'
            }
            if (file < 0 || row[file] != rook) continue
            if ((letter == 'k' && file < king) || (letter == 'q' && file > king)) continue
            val side = if (file > king) 0 else 1
            if (kingFile != NONE && kingFile != king) continue
            if (rookFiles[side] != NONE && rookFiles[side] != file) continue
            kingFile = king
            rookFiles[side] = file
            rooks[(if (white) 0 else 2) + side] = first + file
        }
        return rooks
    }

    private fun countMen(board: String, white: Boolean): Int = board.count { isOwn(it, white) }

    /** Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
     * missing pawns could have become (a bishop never changes colour); or pawns off their files by more
     * captures than the other side has lost men. Null when there is nothing of the kind. */
    private fun materialProblem(board: String): String? {
        for (white in listOf(true, false)) {
            val pawns = count(board, manOf('p', white))
            val dark = countOnDark(board, manOf('b', white))
            val light = count(board, manOf('b', white)) - dark
            val beyond = listOf(count(board, manOf('q', white)) - 1, count(board, manOf('r', white)) - 2,
                                count(board, manOf('n', white)) - 2, dark - 1, light - 1)
            if (pawns > 8) return "pawns"
            if (countMen(board, white) > 16) return "pieces"
            if (beyond.filter { it > 0 }.sum() > 8 - pawns) return "promo"
        }
        for (white in listOf(true, false)) {
            // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
            // the h-file, from the first j starting files, one pawn from each.
            var fewest = List(9) { 0 }
            for (file in 0..7) for (rank in 1..6) {
                if (at(board, file, rank) != manOf('p', white)) continue
                val next = mutableListOf(99)
                for (j in 1..8) next += minOf(next[j - 1], fewest[j - 1] + Math.abs(file - (j - 1)))
                fewest = next
            }
            if (fewest[8] > 16 - countMen(board, !white)) return "captures"
        }
        return null
    }

    /** With these men put on the board, is the king of White (white = true) or Black out of check? */
    private fun safeWith(board: String, white: Boolean, vararg puts: Pair<Int, Char>): Boolean {
        val changed = board.toCharArray()
        for ((square, man) in puts) changed[square] = man
        return !inCheck(String(changed), white)
    }

    /** Did the check on the side to move come from a last move? True when some move of the other side,
     * the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
     * advance it records; with quiet, only moves that leave the halfmove clock running. */
    private fun checkExplained(p: Position, enPassant: Int, quiet: Boolean): Boolean {
        val b = p.board
        val white = p.whiteToMove
        val mover = !white
        val pawn = manOf('p', mover)
        val up = if (mover) 8 else -8   // the way the mover's pawns go
        if (enPassant != NONE) return safeWith(b, white, enPassant - up to pawn, enPassant + up to '.')
        val men = countMen(b, white)
        // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
        // passant, and a pawn that promoted: each only if a man or a pawn is missing.
        val taken = if (men < 16 && !quiet) manOf('n', white) else '.'
        val passant = men < 16 && count(b, manOf('p', white)) < 8
        val promoted = count(b, pawn) < 8
        for (to in 0..63) {
            val man = b[to]
            val kind = kind(man)
            if (!isOwn(man, mover)) continue
            val file = to % 8
            val rank = to / 8
            val behind = to - up
            val height = if (mover) rank else 7 - rank   // the rank, counted from the mover's side
            val promotion = promoted && kind != 'k' && height == 7
            if (!quiet && (if (kind == 'p') height >= 2 else promotion)) {
                // a pawn's advance, or its capture (promoting on the last rank)
                if (b[behind] == '.' && safeWith(b, white, behind to pawn, to to '.')) return true
                if (kind == 'p' && height == 3 && b[behind] == '.' && b[behind - up] == '.' &&
                    safeWith(b, white, behind - up to pawn, to to '.')) return true
                for (df in listOf(-1, 1)) {
                    if (at(b, file + df, behind / 8) != '.') continue
                    if (taken != '.' && safeWith(b, white, behind + df to pawn, to to taken)) return true
                    if (kind == 'p' && passant && height == 5 && b[behind] == '.' &&
                        safeWith(b, white, behind + df to pawn, to to '.', behind to manOf('p', white))) return true
                }
            }
            if (kind == 'p') continue
            for ((df, dr) in steps(kind)) {   // a piece's move
                var f = file + df
                var r = rank + dr
                while (at(b, f, r) == '.') {
                    if (safeWith(b, white, 8 * r + f to man, to to taken)) return true
                    if (kind == 'n' || kind == 'k') break
                    f += df
                    r += dr
                }
            }
            if (kind == 'k' && height == 0 && (file == 2 || file == 6)) {   // castling, from any files
                val rook = if (file == 6) to - 1 else to + 1
                val first = 8 * rank
                if (b[rook] != manOf('r', mover)) continue
                for (kf in 1..6) for (rf in if (file == 6) kf + 1..7 else 0 until kf) {
                    val kingFrom = first + kf
                    val rookFrom = first + rf
                    if (b[kingFrom] != '.' && kingFrom != to && kingFrom != rook) continue
                    if (b[rookFrom] != '.' && rookFrom != to && rookFrom != rook) continue
                    if (safeWith(b, white, to to '.', rook to '.', kingFrom to man, rookFrom to b[rook])) return true
                }
            }
        }
        return false
    }

    /**
     * Reads a FEN. Throws IllegalArgumentException when it is refused; its message says why: syntax,
     * kings, pawnrank, oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict).
     */
    fun readFen(fen: String, strict: Boolean = true): Position {
        // the fields; those after the side to move may be missing
        val given = fen.trim().split(Regex("\\s+"))
        if (given.size < 2) refused("syntax")
        val (placement, side, castling, ep, clock) = given + List(4) { "-" }
        val moves = given.getOrElse(5) { "-" }

        // the board
        val rows = placement.split("/")
        if (rows.size != 8) refused("syntax")
        val board = rows.asReversed().joinToString("") { row ->
            if (!row.all { it in "pnbrqkPNBRQK12345678" }) refused("syntax")
            val squares = row.map { if (it in '1'..'8') ".".repeat(it - '0') else it.toString() }.joinToString("")
            if (squares.length != 8) refused("syntax")
            squares
        }

        // the other fields
        if (side != "w" && side != "b") refused("syntax")
        if (castling != "-" && !castling.all { it in "KQkqABCDEFGHabcdefgh" }) refused("syntax")
        if (!ep.matches(Regex("-|[a-h][1-8]"))) refused("syntax")
        var halfmove = number(clock)
        number(moves)
        if (count(board, 'K') != 1 || count(board, 'k') != 1) refused("kings")
        if ((board.take(8) + board.drop(56)).any { kind(it) == 'p' }) refused("pawnrank")
        val white = side == "w"
        val rooks = readCastling(castling, board)

        // The en passant square stands only behind a pawn that has just advanced two squares.
        var square = NONE
        if (ep != "-" && ep[1] == (if (white) '6' else '3') && halfmove == 0) {
            val up = if (white) 8 else -8
            val s = 8 * (ep[1] - '1') + (ep[0] - 'a')
            if (board[s] == '.' && board[s + up] == '.' && board[s - up] == manOf('p', !white)) square = s
        }

        val p = Position(board, white, rooks, NONE, halfmove)
        if (inCheck(board, !white)) refused("oppcheck")
        if (strict) {
            val problem = materialProblem(board)
            if (problem != null) refused(problem)
            if (square != NONE && !checkExplained(p, square, false)) square = NONE
            if (square == NONE && inCheck(board, white) && !(halfmove > 0 && checkExplained(p, NONE, true))) {
                if (!checkExplained(p, NONE, false)) refused("checks")
                halfmove = 0   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if (square != NONE && !canCaptureEnPassant(p, square)) square = NONE
        return p.copy(enPassant = square, halfmove = halfmove)
    }

    // ---- The static tests ----

    /** 1. The material test: has the side that would mate too little material to mate at all? */
    private fun materialTest(p: Position, white: Boolean): Boolean {
        val b = p.board
        val mater = !white
        if (count(b, manOf('q', mater)) + count(b, manOf('r', mater)) > 0) return false
        val knights = count(b, manOf('n', mater))
        val bishops = count(b, manOf('b', mater))
        if (knights + bishops == 0) return count(b, manOf('p', mater)) == 0   // a king, or a king and pawns
        if (count(b, 'P') + count(b, 'p') > 0) return false
        val ownKnights = count(b, manOf('n', white))
        val ownBishops = count(b, manOf('b', white))
        if (knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
            return knights == 1 && bishops == 0 && ownKnights + ownBishops + count(b, manOf('r', white)) == 0
        // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
        val dark = countOnDark(b, manOf('b', mater))
        val ownDark = countOnDark(b, manOf('b', white))
        if (dark in 1 until bishops) return false
        return ownKnights == 0 && (if (dark > 0) ownBishops - ownDark else ownDark) == 0
    }

    /** 2. What the lock detector (Lock.kt) reads from this position. */
    private fun piecesOf(p: Position): Lock.Pieces {
        fun set(men: Char): Long = p.board.foldIndexed(0L) { sq, s, man -> if (man == men) s or (1L shl sq) else s }
        return Lock.Pieces(
            set('P'), set('p'), set('K'), set('k'), set('B'), set('b'), set('N'), set('n'), set('R'), set('r'), set('Q'), set('q'),
            p.whiteToMove, p.enPassant != NONE,
            whiteCastles = p.rooks.take(2).any { it != NONE }, blackCastles = p.rooks.drop(2).any { it != NONE }
        )
    }

    /** Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
     * move while an en passant capture stood, and a step out of a pawn's check. While an en passant
     * capture stands they are not asked. */
    private fun testsChange(p: Position, q: Position): Boolean {
        if (q.enPassant != NONE) return false
        val king = p.board.indexOf(manOf('k', p.whiteToMove))
        val ahead = king / 8 + if (p.whiteToMove) 1 else -1
        val pawnCheck = listOf(-1, 1).any { at(p.board, king % 8 + it, ahead) == manOf('p', !p.whiteToMove) }
        return q.halfmove == 0 || p.enPassant != NONE || pawnCheck
    }

    // ---- The searches ----

    /** What a search keeps: the side asked about, the moves it may play, and where the repetition rule ends
     * the game. */
    private class Search(val white: Boolean, val budget: Int, val drawn: Set<Position> = emptySet()) {
        var nodes = 0                                // the moves played so far
        var reason = Reason.BUDGET                   // why it fails, once it does
        val seen = HashMap<Position, Int>()          // the positions met, with their halfmove clocks

        private fun fails(why: Reason): Boolean {
            reason = why
            return false
        }

        /** 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every
         * line from this position end without a mate, within `depth` plies? changed: can the static tests
         * say something new here? */
        fun domino(p: Position, depth: Int, changed: Boolean = false): Boolean {
            val now = key(p)
            if (now in drawn || now in seen) return true
            seen[now] = p.halfmove
            if (changed && (materialTest(p, white) || Lock.locked(piecesOf(p), white))) return true
            val moves = legalMoves(p)
            if (moves.isEmpty())   // a mate of the side asked about; if not, a stalemate or a mate of the other side
                return !inCheck(p.board, white) || fails(Reason.MATE)
            if (depth == 0) return fails(Reason.HORIZON)
            for (m in moves) {
                if (nodes == budget) return fails(Reason.BUDGET)
                nodes++
                val q = afterMove(p, m)
                if (!domino(q, depth - 1, testsChange(p, q))) return false
            }
            return true
        }

        /** 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a
         * pawn move starts the clock again; what can follow that move the ladder says. Does every line
         * from this position end without a mate, and with every such move leading where no mate can
         * follow? clock: the bound (Clock.kt), or null; dead: the positions after such moves where none
         * can. */
        fun outlasts(p: Position, moveRule: Int, clock: Clock?, dead: MutableSet<Position>): Boolean {
            val now = key(p)
            if (now in drawn || seen[now] ?: moveRule <= p.halfmove) return true   // met with as many plies left, or more
            seen[now] = p.halfmove
            if (clock != null && !clock.inTime(p.board, p.whiteToMove, moveRule - p.halfmove)) return true
            val (exits, quiet) = legalMoves(p).map { afterMove(p, it) }.partition { it.halfmove == 0 }
            for (q in exits + quiet) {   // the captures and pawn moves first
                if (nodes >= budget) return fails(Reason.BUDGET)
                nodes++
                if (q.whiteToMove == white && inCheck(q.board, white) && legalMoves(q).isEmpty()) return fails(Reason.MATE)
                if (q.halfmove > 0) {
                    if (!outlasts(q, moveRule, clock, dead)) return false
                } else if (q !in dead) {
                    val proof = cannotBeMated(q, white)
                    nodes += proof.nodes
                    if (!proof.proven) return fails(Reason.HORIZON)
                    dead += q
                }
            }
            return true
        }
    }

    /** 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
     * of them a move after any move of the side asked about. Not asked while that side may castle, nor
     * where the game is over. */
    private fun stuckMater(p: Position, white: Boolean): Boolean =
        p.whiteToMove == white && (if (white) p.rooks.take(2) else p.rooks.drop(2)).all { it == NONE } &&
            "nbrq".none { manOf(it, !white) in p.board } && legalMoves(p).all { legalMoves(afterMove(p, it)).isEmpty() }

    /** Can White (white = true) or Black never be mated, whatever legal moves are played? moveRule: the
     * plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not). */
    fun cannotBeMated(p: Position, white: Boolean, moveRule: Int = 0): Proof = prove(p, white, moveRule, emptySet(), true)

    /** The same in a game: drawn are the positions where the repetition rule ends it, and changed says
     * whether the static tests can say something new here. */
    private fun prove(p: Position, white: Boolean, moveRule: Int, drawn: Set<Position>, changed: Boolean): Proof {
        if (changed && materialTest(p, white)) return Proof(true, Reason.MATERIAL, 0)
        val pieces = piecesOf(p)
        if ((changed && Lock.locked(pieces, white)) || Lock.stalematedFlagged(pieces, white)) return Proof(true, Reason.LOCK, 0)
        val first = Search(white, DOMINO_NODES)
        if (first.domino(p, DOMINO_PLIES)) return Proof(true, Reason.DOMINO, first.nodes)
        var last = first
        var nodes = first.nodes
        var proven = false
        if (first.reason != Reason.MATE) {
            if (stuckMater(p, white)) return Proof(true, Reason.STUCK, nodes)
            last = Search(white, DEEP_NODES)
            proven = last.domino(p, DEEP_PLIES)
            nodes += last.nodes
            if (proven) return Proof(true, Reason.DEEP, nodes)
        } else if (nodes == 0) {
            return Proof(false, Reason.MATE, 0)   // mated already
        }
        if (moveRule > 0 && p.halfmove + RULE_PLIES >= moveRule) {
            last = Search(white, RULE_NODES, drawn)
            val clock = if (p.rooks.all { it == NONE }) Clock(p.board, white) else null
            proven = p.halfmove >= moveRule || last.outlasts(p, moveRule, clock, mutableSetOf())
            nodes += minOf(last.nodes, RULE_NODES)
        } else if (drawn.isNotEmpty()) {
            last = Search(white, if (first.reason == Reason.MATE) DOMINO_NODES else DEEP_NODES, drawn)
            proven = last.domino(p, DEEP_PLIES)
            nodes += last.nodes
        }
        return Proof(proven, if (proven) Reason.RULES else last.reason, nodes)
    }

    // ---- A game ----

    /** A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
     * fiftyMoves; and at fivefold repetition, or at threefold with threefold. */
    class Game(position: Position, private val fiftyMoves: Boolean = false, private val threefold: Boolean = false) {
        var position = position
            private set
        var result = Result.ONGOING   // until the game ends
            private set
        var ply = 0                   // plies played
            private set
        var repetitions = 1           // how many times the position has occurred
            private set
        var whiteDownAt = NONE        // the ply at which each side was proven unable to mate
            private set
        var blackDownAt = NONE
            private set
        private val history = mutableListOf(key(position))   // the positions since the last capture or pawn move

        init { judge(true) }

        /** Plays a move and brings the result up to date; false when it is not legal or the game is over. */
        fun play(move: Move): Boolean {
            if (result != Result.ONGOING || move !in legalMoves(position)) return false
            val before = position
            position = afterMove(before, move)
            ply++
            // A position before a capture or a pawn move can never come back.
            if (position.halfmove == 0) history.clear()
            history += key(position)
            repetitions = history.count { it == key(position) }
            judge(testsChange(before, position))
            return true
        }

        /** How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
         * a dead position. Each side not yet proven unable to mate is asked about again, under the rules
         * of the game. changed: can the static tests say something new? */
        private fun judge(changed: Boolean) {
            val p = position
            if (legalMoves(p).isEmpty()) {
                result = when {
                    !inCheck(p.board, p.whiteToMove) -> Result.STALEMATE
                    p.whiteToMove -> Result.BLACK_MATES
                    else -> Result.WHITE_MATES
                }
                return
            }
            val moveRule = if (fiftyMoves) 100 else 150
            val repetition = if (threefold) 3 else 5
            // the positions before this one, and those that need to occur only once more
            val before = history.dropLast(1)
            val drawn = before.filter { q -> before.count { it == q } >= repetition - 1 }.toSet()
            if (whiteDownAt == NONE && prove(p, false, moveRule, drawn, changed).proven) whiteDownAt = ply
            if (blackDownAt == NONE && prove(p, true, moveRule, drawn, changed).proven) blackDownAt = ply
            if (p.halfmove >= moveRule)
                result = if (fiftyMoves) Result.FIFTY_MOVES else Result.SEVENTY_FIVE_MOVES
            else if (repetitions >= repetition)
                result = if (threefold) Result.THREEFOLD else Result.FIVEFOLD
            else if (whiteDownAt != NONE && blackDownAt != NONE)
                result = Result.DEAD_POSITION
        }

        /** May the player to move claim a draw (the 50-move rule or threefold repetition)? */
        fun canClaim(): Boolean = result == Result.ONGOING && (position.halfmove >= 100 || repetitions >= 3)

        /** The result if the flag of White (white = true) or Black falls now, or that side resigns. */
        fun verdict(white: Boolean, resigns: Boolean = false): Result = when {
            result != Result.ONGOING -> result
            // the opponent can never mate
            (if (white) blackDownAt else whiteDownAt) != NONE -> if (resigns) Result.DRAW_ON_RESIGNATION else Result.DRAW_ON_TIME
            white -> if (resigns) Result.BLACK_BY_RESIGNATION else Result.BLACK_ON_TIME
            else -> if (resigns) Result.WHITE_BY_RESIGNATION else Result.WHITE_ON_TIME
        }
    }
}
