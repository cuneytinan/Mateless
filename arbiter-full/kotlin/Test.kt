// Tests Arbiter.kt on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   kotlinc Lock.kt Clock.kt Arbiter.kt Test.kt -include-runtime -d arbiter.jar && java -jar arbiter.jar [the folder of the three files]
import java.io.File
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
fun readAs(p: Arbiter.Position): String {
    val rooks = p.rooks.mapIndexed { i, sq -> if (sq == Arbiter.NONE) "" else ((if (i < 2) 'A' else 'a') + sq % 8).toString() }
    val ep = if (p.enPassant == Arbiter.NONE) "-" else "${'a' + p.enPassant % 8}${p.enPassant / 8 + 1}"
    return "${rooks.joinToString("").ifEmpty { "-" }} $ep ${p.halfmove}"
}

fun proofAs(proof: Arbiter.Proof): String =
    if (proof.proven != (proof.reason <= Arbiter.Reason.RULES)) "proven and reason disagree"
    else "${proof.reason.words} ${proof.nodes}"

fun square(name: String): Int = (name[0] - 'a') + 8 * (name[1] - '1')

fun main(args: Array<String>) {
    val folder = if (args.isNotEmpty()) args[0] else ".."

    val positions = lines(folder, "positions.tsv")
    for (f in positions) {
        val fen = f[0]
        val p = try {
            Arbiter.readFen(fen, f[1].startsWith("strict"))
        } catch (error: IllegalArgumentException) {
            check(fen, "read", f[2], error.message ?: "")
            continue
        }
        check(fen, "read", f[2], readAs(p))
        if (f.size < 5) continue
        val moveRule = f[1].substringAfter(' ', "0").toInt()   // "loose 150": asked under the 75-move rule
        check(fen, "White", f[3], proofAs(Arbiter.cannotBeMated(p, true, moveRule)))
        check(fen, "Black", f[4], proofAs(Arbiter.cannotBeMated(p, false, moveRule)))
    }

    val games = lines(folder, "games.tsv")
    for (f in games) {
        val fen = f[0]
        val g = Arbiter.Game(Arbiter.readFen(fen), fiftyMoves = f[1].startsWith("50"), threefold = f[1].endsWith("3"))
        if (g.play(Arbiter.Move(0, 0))) check(fen, "a1a1", "refused", "played")
        var reps = "${g.repetitions}"
        var claims = if (g.canClaim()) "1" else "0"
        for (m in if (f[2] == "-") listOf() else f[2].split(" ")) {
            if (!g.play(Arbiter.Move(square(m), square(m.drop(2)), m.getOrNull(4)))) { check(fen, "move", m, "not legal"); break }
            reps += g.repetitions
            claims += if (g.canClaim()) "1" else "0"
        }
        val next = Arbiter.legalMoves(g.position).firstOrNull()
        if (g.result != Arbiter.Result.ONGOING && next != null && g.play(next)) check(fen, "a move after the end", "refused", "played")
        check(fen, "repetitions", f[3], reps)
        check(fen, "claims", f[4], claims)
        check(fen, "result", f[5], g.result.words)
        check(fen, "White down at", f[6], g.whiteDownAt)
        check(fen, "Black down at", f[7], g.blackDownAt)
        check(fen, "White's flag falls", f[8], g.verdict(true).words)
        check(fen, "Black resigns", f[9], g.verdict(false, resigns = true).words)
    }

    val perfts = lines(folder, "perft.tsv")
    for ((fen, depth, count) in perfts) check(fen, "perft", count, Arbiter.perft(Arbiter.readFen(fen, false), depth.toInt()))

    println("kotlin: ${positions.size} positions, ${games.size} games, ${perfts.size} perfts, $wrong wrong")
    exitProcess(if (wrong > 0) 1 else 0)
}
