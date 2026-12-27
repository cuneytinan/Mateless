// Tests Mateless.scala on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   scalac Mateless.scala Test.scala && scala Test [the folder of the three files]
import scala.io.Source
import Mateless._

object Test {
  private var wrong = 0

  /** One answer against the file's. */
  private def check(fen: String, what: String, expected: String, got: Any): Unit =
    if (expected != got.toString) {
      wrong += 1
      if (wrong <= 10) println(s"wrong: $fen: $what: expected $expected, got $got")
    }

  /** The lines of a file that are not comments, cut at their tabs. */
  private def lines(folder: String, name: String): Vector[Array[String]] = {
    val source = Source.fromFile(s"$folder/$name", "UTF-8")
    try source.getLines().filter(line => line.nonEmpty && !line.startsWith("#")).map(_.split("\t", -1)).toVector
    finally source.close()
  }

  /** What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
  private def readAs(p: Position): String = {
    val rooks = for (i <- 0 to 3 if (p.castling >> i & 1) != 0) yield (if (i < 2) "ABCDEFGH" else "abcdefgh").charAt(p.castlingRook(i) % 8)
    val ep = if (p.enPassant == NO_SQUARE) "-" else s"${"abcdefgh".charAt(p.enPassant % 8)}${p.enPassant / 8 + 1}"
    s"${if (rooks.isEmpty) "-" else rooks.mkString} $ep ${p.halfmove}"
  }

  private def proofAs(proof: Proof): String =
    if (proof.proven != (proof.reason <= RULES)) "proven and reason disagree"
    else s"${REASON_NAMES(proof.reason)} ${proof.moves}"

  private def square(name: String): Int = (name.charAt(0) - 'a') + 8 * (name.charAt(1) - '1')

  private def promotion(m: String): Int = m.drop(4).headOption.fold(0)(c => Map('q' -> QUEEN, 'r' -> ROOK, 'b' -> BISHOP, 'n' -> KNIGHT)(c))

  private def digit(b: Boolean): String = if (b) "1" else "0"

  def main(args: Array[String]): Unit = {
    val folder = if (args.nonEmpty) args(0) else ".."
    val search = newSearch()

    val positions = lines(folder, "positions.tsv")
    for (f <- positions)
      (try Right(readFen(f(0), f(1).startsWith("strict"))) catch { case e: IllegalArgumentException => Left(e.getMessage) }) match {
        case Left(why) => check(f(0), "read", f(2), why)
        case Right(p) =>
          check(f(0), "read", f(2), readAs(p))
          if (f.length > 4) {
@FULL@            // "loose 150": asked under the 75-move rule
            val moveRule = f(1).split(" ").drop(1).headOption.fold(0)(_.toInt)
@END@            check(f(0), "White", f(3), proofAs(cannotBeMated(search, p, true@RULE@)))
            check(f(0), "Black", f(4), proofAs(cannotBeMated(search, p, false@RULE@)))
          }
      }

    val games = lines(folder, "games.tsv")
    for (f <- games) {
      val g = newGame(readFen(f(0)), fiftyMoves = f(1).startsWith("50"), threefold = f(1).endsWith("3"))
      if (gamePlay(g, 0, 0, 0)) check(f(0), "a1a1", "refused", "played")
      val reps = new StringBuilder(g.repetitions.toString)
      val claims = new StringBuilder(digit(gameCanClaim(g)))
      for (m <- if (f(2) == "-") Array[String]() else f(2).split(" ")) {
        if (!gamePlay(g, square(m), square(m.drop(2)), promotion(m))) check(f(0), "move", m, "not legal")
        reps.append(g.repetitions)
        claims.append(digit(gameCanClaim(g)))
      }
      val moves = new Array[Int](MAX_MOVES)
      if (g.result != ONGOING && legalMoves(g.position, moves) > 0 && gamePlay(g, moves(0) & 63, moves(0) >> 6 & 63, 0)) check(f(0), "a move after the end", "refused", "played")
      check(f(0), "repetitions", f(3), reps)
      check(f(0), "claims", f(4), claims)
      check(f(0), "result", f(5), RESULT_NAMES(g.result))
      check(f(0), "White down at", f(6), g.whiteDownAt)
      check(f(0), "Black down at", f(7), g.blackDownAt)
      check(f(0), "White's flag falls", f(8), RESULT_NAMES(gameVerdict(g, true, false)))
      check(f(0), "Black resigns", f(9), RESULT_NAMES(gameVerdict(g, false, true)))
    }

    val perfts = lines(folder, "perft.tsv")
    for (f <- perfts) check(f(0), "perft", f(2), perft(readFen(f(0), strict = false), f(1).toInt))

    println(s"scala: ${positions.size} positions, ${games.size} games, ${perfts.size} perfts, $wrong wrong")
    sys.exit(if (wrong > 0) 1 else 0)
  }
}
