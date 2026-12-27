// Tests Mateless.kt on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   kotlinc Mateless.kt Test.kt -include-runtime -d mateless.jar && java -jar mateless.jar [the folder of the three files]
import java.io.File
import mateless.*
import kotlin.system.exitProcess

var wrong = 0

/** One answer against the file's. */
fun check(fen: String, what: String, expected: String, got: Any) {
    if (expected == got.toString()) return
    if (++wrong <= 10) println("wrong: $fen: $what: expected $expected, got $got")
}

/** The lines of a file that are not comments, cut at their tabs. */
fun lines(folder: String, name: String): List<List<String>> =
    File(folder, name).readLines().filter { !it.startsWith("#") && it.isNotBlank() }.map { it.split("\t") }

/** What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
fun readAs(p: Position): String {
    val rooks = p.castlingRook.mapIndexed { i, sq -> if (p.castling shr i and 1 == 0) "" else ((if (i < 2) 'A' else 'a') + sq % 8).toString() }
    val ep = if (p.enPassant == NO_SQUARE) "-" else "${'a' + p.enPassant % 8}${p.enPassant / 8 + 1}"
    return "${rooks.joinToString("").ifEmpty { "-" }} $ep ${p.halfmove}"
}

fun proofAs(proof: Proof): String =
    if (proof.proven != (proof.reason <= RULES)) "proven and reason disagree"
    else "${REASON_NAMES[proof.reason]} ${proof.moves}"

fun square(name: String): Int = (name[0] - 'a') + 8 * (name[1] - '1')

fun promotion(m: String): Int = when (m.getOrNull(4)) {
    null -> 0
    'q' -> QUEEN
    'r' -> ROOK
    'b' -> BISHOP
    else -> KNIGHT
}

fun main(args: Array<String>) {
    val folder = if (args.isNotEmpty()) args[0] else ".."
    val search = newSearch()

    val positions = lines(folder, "positions.tsv")
    for (f in positions) {
        val fen = f[0]
        val p = try {
            readFen(fen, f[1].startsWith("strict"))
        } catch (error: IllegalArgumentException) {
            check(fen, "read", f[2], error.message ?: "")
            continue
        }
        check(fen, "read", f[2], readAs(p))
        if (f.size < 5) continue
@FULL@        val moveRule = f[1].substringAfter(' ', "0").toInt()   // "loose 150": asked under the 75-move rule
@END@        check(fen, "White", f[3], proofAs(cannotBeMated(search, p, true@RULE@)))
        check(fen, "Black", f[4], proofAs(cannotBeMated(search, p, false@RULE@)))
    }

    val games = lines(folder, "games.tsv")
    for (f in games) {
        val fen = f[0]
        val g = newGame(readFen(fen), fiftyMoves = f[1].startsWith("50"), threefold = f[1].endsWith("3"))
        if (gamePlay(g, 0, 0, 0)) check(fen, "a1a1", "refused", "played")
        var reps = "${g.repetitions}"
        var claims = if (gameCanClaim(g)) "1" else "0"
        for (m in if (f[2] == "-") listOf() else f[2].split(" ")) {
            if (!gamePlay(g, square(m), square(m.drop(2)), promotion(m))) { check(fen, "move", m, "not legal"); break }
            reps += g.repetitions
            claims += if (gameCanClaim(g)) "1" else "0"
        }
        val moves = IntArray(MAX_MOVES)
        if (g.result != ONGOING && legalMoves(g.position, moves) > 0 && gamePlay(g, moves[0] and 63, moves[0] shr 6 and 63, 0)) check(fen, "a move after the end", "refused", "played")
        check(fen, "repetitions", f[3], reps)
        check(fen, "claims", f[4], claims)
        check(fen, "result", f[5], RESULT_NAMES[g.result])
        check(fen, "White down at", f[6], g.whiteDownAt)
        check(fen, "Black down at", f[7], g.blackDownAt)
        check(fen, "White's flag falls", f[8], RESULT_NAMES[gameVerdict(g, true, false)])
        check(fen, "Black resigns", f[9], RESULT_NAMES[gameVerdict(g, false, true)])
    }

    val perfts = lines(folder, "perft.tsv")
    for ((fen, depth, count) in perfts) check(fen, "perft", count, perft(readFen(fen, false), depth.toInt()))

    println("kotlin: ${positions.size} positions, ${games.size} games, ${perfts.size} perfts, $wrong wrong")
    exitProcess(if (wrong > 0) 1 else 0)
}
