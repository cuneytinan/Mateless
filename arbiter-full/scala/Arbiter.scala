import scala.collection.mutable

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
 *                          side runs into a stalemate whatever is played (Lock.scala);
 *   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
 *                          played in all, in a stalemate or in a position that a rung above proves.
 *   When the search ends without having met a mate:
 *   4. the stuck mater     whatever the side plays, the other side has no legal move;
 *   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
 *   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
 *                          can come before it does (Clock.scala).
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
  val NoSquare = -1

  /** A position.
   *
   * @param board the FEN letter of the man on each square, '.' when empty
   * @param rooks the rooks that may still castle: White's king side and queen side, then Black's
   * @param enPassant the en passant square, only while a legal capture onto it exists
   * @param halfmove plies since the last capture or pawn move
   */
  final case class Position(board: String, whiteToMove: Boolean, rooks: Vector[Int], enPassant: Int, halfmove: Int)

  /** A move. Castling is the king's move onto its own rook; promotion is 'q', 'r', 'b' or 'n'. */
  final case class Move(from: Int, to: Int, promotion: Option[Char] = None)

  /** What a proof rests on, or why there is none. */
  sealed abstract class Reason(val words: String)
  object Reason {
    // proven: by the material test, the lock detector, the Domino search,
    case object Material extends Reason("material")
    case object Lock extends Reason("lock")
    case object Domino extends Reason("domino")
    // the stuck mater, the deep search, the rules
    case object Stuck extends Reason("stuck")
    case object Deep extends Reason("deep")
    case object Rules extends Reason("rules")
    // not proven: the search met a mate, its last ply, or ran out of nodes
    case object Mate extends Reason("mate")
    case object Horizon extends Reason("horizon")
    case object Budget extends Reason("budget")
  }

  /** An answer.
   *
   * @param proven the side can never be mated
   * @param nodes the moves the searches played
   */
  final case class Proof(proven: Boolean, reason: Reason, nodes: Int)

  sealed abstract class Result(val words: String)
  object Result {
    case object Ongoing extends Result("ongoing")
    case object WhiteMates extends Result("white checkmates")
    case object BlackMates extends Result("black checkmates")
    case object Stalemate extends Result("stalemate")
    case object SeventyFiveMoves extends Result("75-move rule")
    case object Fivefold extends Result("fivefold repetition")
    case object DeadPosition extends Result("dead position")
    case object WhiteOnTime extends Result("white wins on time")
    case object BlackOnTime extends Result("black wins on time")
    case object WhiteByResignation extends Result("white wins by resignation")
    case object BlackByResignation extends Result("black wins by resignation")
    case object DrawOnTime extends Result("draw on time")
    case object DrawOnResignation extends Result("draw on resignation")
    case object FiftyMoves extends Result("50-move rule")
    case object Threefold extends Result("threefold repetition")
  }

  private val DominoPlies = 3
  private val DominoNodes = 10
  private val DeepPlies = 9
  private val DeepNodes = 5000
  private val RulePlies = 40   // the move rule is asked about from so many plies before it on
  private val RuleNodes = 200000

  private val KnightSteps = Vector((1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2))
  private val RookSteps = Vector((1, 0), (0, 1), (-1, 0), (0, -1))
  private val BishopSteps = Vector((1, 1), (-1, 1), (-1, -1), (1, -1))
  private val KingSteps = RookSteps ++ BishopSteps

  /** The steps of a piece; a rook, a bishop and a queen repeat theirs. */
  private def steps(kind: Char): Vector[(Int, Int)] = kind match {
    case 'n' => KnightSteps
    case 'r' => RookSteps
    case 'b' => BishopSteps
    case _ => KingSteps
  }

  // ---- The board ----

  private def isOwn(man: Char, white: Boolean): Boolean = if (white) man >= 'A' && man <= 'Z' else man >= 'a' && man <= 'z'
  private def kind(man: Char): Char = man.toLower                                       // 'N' and 'n' are both 'n'
  private def manOf(kind: Char, white: Boolean): Char = if (white) kind.toUpper else kind   // White's 'n' is 'N'

  /** The man on a file and rank: '.' when the square is empty, ' ' off the board. */
  private def at(board: String, file: Int, rank: Int): Char =
    if (file >= 0 && file < 8 && rank >= 0 && rank < 8) board.charAt(8 * rank + file) else ' '

  private def count(board: String, man: Char): Int = board.count(_ == man)

  /** The men on dark squares only; a1 is dark. */
  private def countOnDark(board: String, man: Char): Int =
    (0 until 64).count(sq => board.charAt(sq) == man && (sq % 8 + sq / 8) % 2 == 0)

  /** Does a man of White (byWhite = true) or Black attack the square? */
  private def attacked(board: String, sq: Int, byWhite: Boolean): Boolean = {
    val file = sq % 8
    val rank = sq / 8
    val behind = if (byWhite) rank - 1 else rank + 1   // a white pawn attacks from one rank below
    val pawn = manOf('p', byWhite)
    at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn ||
    KnightSteps.exists { case (df, dr) => at(board, file + df, rank + dr) == manOf('n', byWhite) } ||
    KingSteps.exists { case (df, dr) =>
      var f = file + df
      var r = rank + dr
      val king = at(board, f, r) == manOf('k', byWhite)
      while (at(board, f, r) == '.') { f += df; r += dr }
      val man = at(board, f, r)
      king || man == manOf('q', byWhite) || man == manOf(if (df != 0 && dr != 0) 'b' else 'r', byWhite)
    }
  }

  private def inCheck(board: String, white: Boolean): Boolean = attacked(board, board.indexOf(manOf('k', white).toInt), !white)

  // ---- Moves ----

  /** The squares the man on `from` may move to, before asking whether its king is then in check, from
   * a1 to h8. */
  private def targets(p: Position, from: Int): Vector[Int] = {
    val board = p.board
    val white = p.whiteToMove
    val file = from % 8
    val rank = from / 8
    val man = kind(board.charAt(from))
    val squares = Vector.newBuilder[Int]
    if (man == 'p') {
      val up = if (white) 1 else -1
      if (at(board, file, rank + up) == '.') {
        squares += from + 8 * up
        if (rank == (if (white) 1 else 6) && at(board, file, rank + 2 * up) == '.') squares += from + 16 * up
      }
      for (df <- Vector(-1, 1)) {
        val there = at(board, file + df, rank + up)
        val to = from + 8 * up + df
        if (isOwn(there, !white) || (there == '.' && to == p.enPassant)) squares += to
      }
    } else {
      for ((df, dr) <- steps(man)) {
        var f = file + df
        var r = rank + dr
        if (man != 'n' && man != 'k')
          while (at(board, f, r) == '.') { squares += 8 * r + f; f += df; r += dr }
        val there = at(board, f, r)
        if (there == '.' || isOwn(there, !white)) squares += 8 * r + f
      }
      if (man == 'k') squares ++= (if (white) p.rooks.take(2) else p.rooks.drop(2)).filter(_ != NoSquare)
    }
    squares.result().sorted
  }

  private def isCastling(p: Position, m: Move): Boolean =
    kind(p.board.charAt(m.from)) == 'k' && isOwn(p.board.charAt(m.to), p.whiteToMove)

  /** The board after a move. */
  private def moveMen(p: Position, m: Move): String = {
    val board = p.board.toCharArray
    val man = board(m.from)
    val first = m.from - m.from % 8
    if (isCastling(p, m)) {
      val rook = board(m.to)
      val kingSide = m.to > m.from
      board(m.from) = '.'
      board(m.to) = '.'
      board(first + (if (kingSide) 6 else 2)) = man
      board(first + (if (kingSide) 5 else 3)) = rook
    } else {
      if (kind(man) == 'p' && m.from % 8 != m.to % 8 && board(m.to) == '.')
        board(first + m.to % 8) = '.'   // the pawn taken en passant
      board(m.from) = '.'
      board(m.to) = m.promotion match {
        case Some(piece) => manOf(piece, p.whiteToMove)
        case None => man
      }
    }
    new String(board)
  }

  /** May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
   * else may stand, and the king may not start, pass or land on an attacked square. */
  private def mayCastle(p: Position, king: Int, rook: Int): Boolean = {
    val first = king - king % 8
    val kingTo = first + (if (rook > king) 6 else 2)
    val rookTo = first + (if (rook > king) 5 else 3)
    val kingPath = math.min(king, kingTo) to math.max(king, kingTo)
    val rookPath = math.min(rook, rookTo) to math.max(rook, rookTo)
    (kingPath ++ rookPath).forall(sq => p.board.charAt(sq) == '.' || sq == king || sq == rook) &&
    !kingPath.exists(sq => attacked(p.board, sq, !p.whiteToMove))
  }

  private def isLegal(p: Position, m: Move): Boolean =
    (!isCastling(p, m) || mayCastle(p, m.from, m.to)) && !inCheck(moveMen(p, m), p.whiteToMove)

  /** The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. */
  def legalMoves(p: Position): Vector[Move] =
    for {
      from <- (0 until 64).toVector
      if isOwn(p.board.charAt(from), p.whiteToMove)
      to <- targets(p, from)
      if isLegal(p, Move(from, to))
      promotes = kind(p.board.charAt(from)) == 'p' && (to < 8 || to >= 56)
      promotion <- if (promotes) Vector(Some('q'), Some('r'), Some('b'), Some('n')) else Vector(None)
    } yield Move(from, to, promotion)

  /** Can the side to move legally capture onto the en passant square? */
  private def canCaptureEnPassant(p: Position, square: Int): Boolean = {
    val file = square % 8
    val rank = if (p.whiteToMove) 4 else 3   // the rank its pawns capture from
    Vector(-1, 1).exists(df =>
      at(p.board, file + df, rank) == manOf('p', p.whiteToMove) && isLegal(p, Move(8 * rank + file + df, square)))
  }

  /** The position after a legal move. */
  def afterMove(p: Position, m: Move): Position = {
    val man = kind(p.board.charAt(m.from))
    val capture = p.board.charAt(m.to) != '.' && !isCastling(p, m)
    // A castling right goes when its king moves, or its rook moves or is taken.
    val rooks = p.rooks.zipWithIndex.map { case (rook, i) =>
      val kingMoved = man == 'k' && (i < 2) == p.whiteToMove
      if (kingMoved || rook == m.from || rook == m.to) NoSquare else rook
    }
    val q = Position(moveMen(p, m), !p.whiteToMove, rooks, NoSquare, if (man == 'p' || capture) 0 else p.halfmove + 1)
    val passed = (m.from + m.to) / 2
    val twoSquares = man == 'p' && math.abs(m.to - m.from) == 16
    if (twoSquares && canCaptureEnPassant(q, passed)) q.copy(enPassant = passed) else q
  }

  /** The number of lines of `depth` legal moves. */
  def perft(p: Position, depth: Int): Long =
    if (depth == 0) 1L
    else {
      val moves = legalMoves(p)
      if (depth == 1) moves.size.toLong else moves.map(m => perft(afterMove(p, m), depth - 1)).sum
    }

  /** The position without its halfmove clock: what makes two positions the same. */
  private def key(p: Position): Position = p.copy(halfmove = 0)

  // ---- Reading a FEN ----

  private def refused(why: String): Nothing = throw new IllegalArgumentException(why)

  private def allIn(field: String, allowed: String): Boolean = field.forall(c => allowed.indexOf(c.toInt) >= 0)

  /** A field that must be a number or "-": its value (at most 9999), 0 for "-". */
  private def number(field: String): Int =
    if (field == "-") 0
    else if (!allIn(field, "0123456789")) refused("syntax")
    else field.foldLeft(0)((n, c) => math.min(10 * n + (c - '0'), 9999))

  /** The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
   * rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
   * stands on another file than the rights before it have given: both colours start alike. */
  private def readCastling(field: String, board: String): Vector[Int] = {
    var rooks = Vector(NoSquare, NoSquare, NoSquare, NoSquare)
    var kingFile = NoSquare
    var rookFiles = Vector(NoSquare, NoSquare)   // king side, queen side
    for (c <- field if c != '-') {
      val white = isOwn(c, true)
      val letter = kind(c)
      val rook = manOf('r', white)
      val first = if (white) 0 else 56
      val row = board.substring(first, first + 8)
      val king = row.indexOf(manOf('k', white).toInt)
      val file = letter match {
        case 'k' => row.lastIndexOf(rook.toInt)
        case 'q' => row.indexOf(rook.toInt)
        case _ => letter - 'a'
      }
      val side = if (file > king) 0 else 1
      val allowed = king >= 0 && file >= 0 && row.charAt(file) == rook &&
        !(letter == 'k' && side == 1) && !(letter == 'q' && side == 0)
      val alike = (kingFile == NoSquare || kingFile == king) && (rookFiles(side) == NoSquare || rookFiles(side) == file)
      if (allowed && alike) {
        kingFile = king
        rookFiles = rookFiles.updated(side, file)
        rooks = rooks.updated((if (white) 0 else 2) + side, first + file)
      }
    }
    rooks
  }

  private def countMen(board: String, white: Boolean): Int = board.count(man => isOwn(man, white))

  /** Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
   * missing pawns could have become (a bishop never changes colour); or pawns off their files by more
   * captures than the other side has lost men. None when there is nothing of the kind. */
  private def materialProblem(board: String): Option[String] = {
    def tooMany(white: Boolean): Option[String] = {
      val pawns = count(board, manOf('p', white))
      val dark = countOnDark(board, manOf('b', white))
      val light = count(board, manOf('b', white)) - dark
      val beyond = Vector(count(board, manOf('q', white)) - 1, count(board, manOf('r', white)) - 2,
                          count(board, manOf('n', white)) - 2, dark - 1, light - 1)
      if (pawns > 8) Some("pawns")
      else if (countMen(board, white) > 16) Some("pieces")
      else if (beyond.filter(_ > 0).sum > 8 - pawns) Some("promo")
      else None
    }
    def tooManyCaptures(white: Boolean): Option[String] = {
      // fewest(j): the fewest file changes that bring the pawns so far, taken from the a-file to the
      // h-file, from the first j starting files, one pawn from each.
      var fewest = Vector.fill(9)(0)
      for (file <- 0 until 8; rank <- 1 until 7 if at(board, file, rank) == manOf('p', white))
        fewest = (1 to 8).foldLeft(Vector(99))((next, j) =>
          next :+ math.min(next(j - 1), fewest(j - 1) + math.abs(file - (j - 1))))
      if (fewest(8) > 16 - countMen(board, !white)) Some("captures") else None
    }
    tooMany(true).orElse(tooMany(false)).orElse(tooManyCaptures(true)).orElse(tooManyCaptures(false))
  }

  /** With these men put on the board, is the king of White (white = true) or Black out of check? */
  private def safeWith(board: String, white: Boolean, puts: (Int, Char)*): Boolean = {
    val changed = board.toCharArray
    for ((square, man) <- puts) changed(square) = man
    !inCheck(new String(changed), white)
  }

  /** Did the check on the side to move come from a last move? True when some move of the other side,
   * the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
   * advance it records; with quiet, only moves that leave the halfmove clock running. */
  private def checkExplained(p: Position, enPassant: Int, quiet: Boolean): Boolean = {
    val b = p.board
    val white = p.whiteToMove
    val mover = !white
    val pawn = manOf('p', mover)
    val up = if (mover) 8 else -8   // the way the mover's pawns go
    val men = countMen(b, white)
    // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    // passant, and a pawn that promoted: each only if a man or a pawn is missing.
    val taken = if (men < 16 && !quiet) manOf('n', white) else '.'
    val passant = men < 16 && count(b, manOf('p', white)) < 8
    val promoted = count(b, pawn) < 8

    /* a pawn's advance, or its capture (promoting on the last rank) */
    def pawnMove(to: Int, isPawn: Boolean, height: Int): Boolean = {
      val behind = to - up
      val clear = b.charAt(behind) == '.'
      (clear && safeWith(b, white, (behind, pawn), (to, '.'))) ||
      (isPawn && height == 3 && clear && b.charAt(behind - up) == '.' &&
        safeWith(b, white, (behind - up, pawn), (to, '.'))) ||
      Vector(-1, 1).exists(df => at(b, to % 8 + df, behind / 8) == '.' && (
        (taken != '.' && safeWith(b, white, (behind + df, pawn), (to, taken))) ||
        (isPawn && passant && height == 5 && clear &&
          safeWith(b, white, (behind + df, pawn), (to, '.'), (behind, manOf('p', white))))))
    }

    /* a piece's move */
    def pieceMove(to: Int, man: Char): Boolean = {
      val once = kind(man) == 'n' || kind(man) == 'k'
      steps(kind(man)).exists { case (df, dr) =>
        val line = Iterator.from(1).map(i => (to % 8 + i * df, to / 8 + i * dr)).takeWhile { case (f, r) => at(b, f, r) == '.' }
        (if (once) line.take(1) else line).exists { case (f, r) => safeWith(b, white, (8 * r + f, man), (to, taken)) }
      }
    }

    /* castling, from any files */
    def castling(to: Int, man: Char): Boolean = {
      val kingSide = to % 8 == 6
      val rook = if (kingSide) to - 1 else to + 1
      val first = to - to % 8
      def free(sq: Int): Boolean = b.charAt(sq) == '.' || sq == to || sq == rook
      b.charAt(rook) == manOf('r', mover) && (1 to 6).exists(kf =>
        (if (kingSide) kf + 1 to 7 else 0 until kf).exists(rf => free(first + kf) && free(first + rf) &&
          safeWith(b, white, (to, '.'), (rook, '.'), (first + kf, man), (first + rf, b.charAt(rook)))))
    }

    if (enPassant != NoSquare) safeWith(b, white, (enPassant - up, pawn), (enPassant + up, '.'))
    else (0 until 64).filter(to => isOwn(b.charAt(to), mover)).exists { to =>
      val man = b.charAt(to)
      val isPawn = kind(man) == 'p'
      val isKing = kind(man) == 'k'
      val height = if (mover) to / 8 else 7 - to / 8   // the rank, counted from the mover's side
      val byPawn = !quiet && (if (isPawn) height >= 2 else promoted && !isKing && height == 7)
      (byPawn && pawnMove(to, isPawn, height)) ||
      (!isPawn && pieceMove(to, man)) ||
      (isKing && height == 0 && (to % 8 == 2 || to % 8 == 6) && castling(to, man))
    }
  }

  /** Reads a FEN. Throws an IllegalArgumentException when it is refused; its message says why: syntax,
   * kings, pawnrank, oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict). */
  def readFen(fen: String, strict: Boolean = true): Position = {
    // the fields; those after the side to move may be missing
    val words = fen.split("\\s+").toVector.filter(_.nonEmpty)
    if (words.size < 2) refused("syntax")
    val fields = words.padTo(6, "-")
    val side = fields(1)
    val castling = fields(2)
    val ep = fields(3)

    // the board
    val rows = fields(0).split("/", -1).toVector
    if (rows.size != 8) refused("syntax")
    val board = rows.reverse.map { row =>
      if (!allIn(row, "pnbrqkPNBRQK12345678")) refused("syntax")
      val squares = row.map(c => if (c >= '1' && c <= '8') "." * (c - '0') else c.toString).mkString
      if (squares.length != 8) refused("syntax")
      squares
    }.mkString

    // the other fields
    if (side != "w" && side != "b") refused("syntax")
    if (castling != "-" && !allIn(castling, "KQkqABCDEFGHabcdefgh")) refused("syntax")
    if (!ep.matches("-|[a-h][1-8]")) refused("syntax")
    val clock = number(fields(4))
    number(fields(5))
    if (count(board, 'K') != 1 || count(board, 'k') != 1) refused("kings")
    if ((board.take(8) + board.drop(56)).exists(man => kind(man) == 'p')) refused("pawnrank")
    val white = side == "w"

    // The en passant square stands only behind a pawn that has just advanced two squares.
    val declared =
      if (ep == "-" || ep.charAt(1) != (if (white) '6' else '3') || clock != 0) NoSquare
      else {
        val up = if (white) 8 else -8
        val s = 8 * (ep.charAt(1) - '1') + (ep.charAt(0) - 'a')
        if (board.charAt(s) == '.' && board.charAt(s + up) == '.' && board.charAt(s - up) == manOf('p', !white)) s else NoSquare
      }

    val p = Position(board, white, readCastling(castling, board), NoSquare, clock)
    if (inCheck(board, !white)) refused("oppcheck")
    if (strict) materialProblem(board).foreach(problem => refused(problem))
    val square = if (strict && declared != NoSquare && !checkExplained(p, declared, false)) NoSquare else declared
    val halfmove =
      if (strict && square == NoSquare && inCheck(board, white) && !(clock > 0 && checkExplained(p, NoSquare, true))) {
        if (!checkExplained(p, NoSquare, false)) refused("checks")
        0   // only a capture or a pawn move gives this check: the clock starts again
      } else clock
    p.copy(enPassant = if (square != NoSquare && canCaptureEnPassant(p, square)) square else NoSquare, halfmove = halfmove)
  }

  // ---- The static tests ----

  /** 1. The material test: has the side that would mate too little material to mate at all? */
  private def materialTest(p: Position, white: Boolean): Boolean = {
    val b = p.board
    val mater = !white
    val knights = count(b, manOf('n', mater))
    val bishops = count(b, manOf('b', mater))
    if (count(b, manOf('q', mater)) + count(b, manOf('r', mater)) > 0) false
    else if (knights + bishops == 0) count(b, manOf('p', mater)) == 0   // a king, or a king and pawns
    else if (count(b, 'P') + count(b, 'p') > 0) false
    else {
      val ownKnights = count(b, manOf('n', white))
      val ownBishops = count(b, manOf('b', white))
      if (knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
        knights == 1 && bishops == 0 && ownKnights + ownBishops + count(b, manOf('r', white)) == 0
      else {
        // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
        val dark = countOnDark(b, manOf('b', mater))
        val ownDark = countOnDark(b, manOf('b', white))
        (dark == 0 || dark == bishops) && ownKnights == 0 && (if (dark > 0) ownBishops - ownDark else ownDark) == 0
      }
    }
  }

  /** 2. What the lock detector (Lock.scala) reads from this position. */
  private def piecesOf(p: Position): Lock.Pieces = {
    def set(man: Char): Long = (0 until 64).filter(sq => p.board.charAt(sq) == man).foldLeft(0L)((s, sq) => s | (1L << sq))
    Lock.Pieces(set('P'), set('p'), set('K'), set('k'), set('B'), set('b'), set('N'), set('n'), set('R'), set('r'), set('Q'), set('q'),
                p.whiteToMove, p.enPassant != NoSquare,
                whiteCastles = p.rooks.take(2).exists(_ != NoSquare), blackCastles = p.rooks.drop(2).exists(_ != NoSquare))
  }

  /** Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
   * move while an en passant capture stood, and a step out of a pawn's check. While an en passant
   * capture stands they are not asked. */
  private def testsChange(p: Position, q: Position): Boolean = {
    val king = p.board.indexOf(manOf('k', p.whiteToMove).toInt)
    val ahead = king / 8 + (if (p.whiteToMove) 1 else -1)
    val pawnCheck = Seq(-1, 1).exists(df => at(p.board, king % 8 + df, ahead) == manOf('p', !p.whiteToMove))
    q.enPassant == NoSquare && (q.halfmove == 0 || p.enPassant != NoSquare || pawnCheck)
  }

  // ---- The searches ----

  /** What a search keeps: the side asked about (white), the moves it may play, and where the repetition
   * rule ends the game. */
  private class Search(white: Boolean, budget: Int, drawn: Set[Position]) {
    var nodes = 0                          // the moves played so far
    var reason: Reason = Reason.Budget     // why it fails, once it does
    private val seen = mutable.Map.empty[Position, Int]   // the positions met, with their halfmove clocks

    private def fails(why: Reason): Boolean = { reason = why; false }

    /** 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
     * from this position end without a mate, within `depth` plies? changed: can the static tests say
     * something new here? */
    def domino(p: Position, depth: Int, changed: Boolean = false): Boolean = {
      val now = key(p)
      if (drawn(now) || seen.contains(now)) true
      else {
        seen(now) = p.halfmove
        if (changed && (materialTest(p, white) || Lock.locked(piecesOf(p), white))) true
        else {
          val moves = legalMoves(p)
          if (moves.isEmpty)   // a mate of the side asked about; if not, a stalemate or a mate of the other side
            !inCheck(p.board, white) || fails(Reason.Mate)
          else if (depth == 0) fails(Reason.Horizon)
          else moves.forall { m =>
            if (nodes == budget) fails(Reason.Budget)
            else {
              nodes += 1
              val q = afterMove(p, m)
              domino(q, depth - 1, testsChange(p, q))
            }
          }
        }
      }
    }

    /** 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
     * move starts the clock again; what can follow that move the ladder says. Does every line from
     * this position end without a mate, and with every such move leading where no mate can follow?
     * clock: the bound (Clock.scala), if any; dead: the positions after such moves where none can. */
    def outlasts(p: Position, moveRule: Int, clock: Option[Clock], dead: mutable.Set[Position]): Boolean = {
      val now = key(p)
      if (drawn(now) || seen.getOrElse(now, moveRule) <= p.halfmove) true   // met with as many plies left, or more
      else {
        seen(now) = p.halfmove
        if (clock.exists(c => !c.inTime(p.board, p.whiteToMove, moveRule - p.halfmove))) true
        else {
          val (exits, quiet) = legalMoves(p).map(m => afterMove(p, m)).partition(_.halfmove == 0)
          (exits ++ quiet).forall { q =>   // the captures and pawn moves first
            if (nodes >= budget) fails(Reason.Budget)
            else {
              nodes += 1
              if (q.whiteToMove == white && inCheck(q.board, white) && legalMoves(q).isEmpty) fails(Reason.Mate)
              else if (q.halfmove > 0) outlasts(q, moveRule, clock, dead)
              else dead(q) || {
                val proof = cannotBeMated(q, white)
                nodes += proof.nodes
                if (proof.proven) dead += q
                proof.proven || fails(Reason.Horizon)
              }
            }
          }
        }
      }
    }
  }

  /** 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
   * of them a move after any move of the side asked about. Not asked while that side may castle, nor
   * where the game is over. */
  private def stuckMater(p: Position, white: Boolean): Boolean =
    p.whiteToMove == white && (if (white) p.rooks.take(2) else p.rooks.drop(2)).forall(_ == NoSquare) &&
    "nbrq".forall(kind => p.board.indexOf(manOf(kind, !white).toInt) < 0) && legalMoves(p).forall(m => legalMoves(afterMove(p, m)).isEmpty)

  /** Can White (white = true) or Black never be mated, whatever legal moves are played? moveRule: the
   * plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not). */
  def cannotBeMated(p: Position, white: Boolean, moveRule: Int = 0): Proof = prove(p, white, moveRule, Set.empty, changed = true)

  /** The same in a game: drawn are the positions where the repetition rule ends it, and changed says
   * whether the static tests can say something new here. */
  private def prove(p: Position, white: Boolean, moveRule: Int, drawn: Set[Position], changed: Boolean): Proof = {
    val pieces = piecesOf(p)
    if (changed && materialTest(p, white)) Proof(true, Reason.Material, 0)
    else if ((changed && Lock.locked(pieces, white)) || Lock.stalematedFlagged(pieces, white)) Proof(true, Reason.Lock, 0)
    else {
      val first = new Search(white, DominoNodes, Set.empty)
      if (first.domino(p, DominoPlies)) Proof(true, Reason.Domino, first.nodes)
      else if (first.reason == Reason.Mate)
        if (first.nodes == 0) Proof(false, Reason.Mate, 0)   // mated already
        else underTheRules(p, white, moveRule, drawn, DominoNodes, Proof(false, Reason.Mate, first.nodes))
      else if (stuckMater(p, white)) Proof(true, Reason.Stuck, first.nodes)
      else {
        val deep = new Search(white, DeepNodes, Set.empty)
        val proven = deep.domino(p, DeepPlies)
        val nodes = first.nodes + deep.nodes
        if (proven) Proof(true, Reason.Deep, nodes)
        else underTheRules(p, white, moveRule, drawn, DeepNodes, Proof(false, deep.reason, nodes))
      }
    }
  }

  /** The last rung, where a rule can end a line: the search under the move rule, or the Domino search with
   * the repetition rule and so many nodes. before: the answer without the rules. */
  private def underTheRules(p: Position, white: Boolean, moveRule: Int, drawn: Set[Position], budget: Int, before: Proof): Proof = {
    def answer(s: Search, proven: Boolean): Proof =
      Proof(proven, if (proven) Reason.Rules else s.reason, before.nodes + math.min(s.nodes, RuleNodes))
    if (moveRule > 0 && p.halfmove + RulePlies >= moveRule) {
      val search = new Search(white, RuleNodes, drawn)
      val clock = if (p.rooks.forall(_ == NoSquare)) Some(new Clock(p.board, white)) else None
      answer(search, p.halfmove >= moveRule || search.outlasts(p, moveRule, clock, mutable.Set.empty))
    } else if (drawn.nonEmpty) {
      val search = new Search(white, budget, drawn)
      answer(search, search.domino(p, DeepPlies))
    } else before
  }

  // ---- A game ----

  /** A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
   * fiftyMoves; and at fivefold repetition, or at threefold with threefold. */
  final class Game(start: Position, fiftyMoves: Boolean = false, threefold: Boolean = false) {
    private var now = start
    private var state: Result = Result.Ongoing
    private var played = 0
    private var history = Vector(key(start))   // the positions since the last capture or pawn move
    private var whiteDown = NoSquare
    private var blackDown = NoSquare
    judge(changed = true)

    def position: Position = now
    /** Ongoing until the game ends. */
    def result: Result = state
    /** Plies played. */
    def ply: Int = played
    /** How many times the position has occurred. */
    def repetitions: Int = history.count(_ == key(now))
    /** The ply at which White was proven unable to mate, or -1. */
    def whiteDownAt: Int = whiteDown
    /** The ply at which Black was proven unable to mate, or -1. */
    def blackDownAt: Int = blackDown

    /** Plays a move and brings the result up to date; false when it is not legal or the game is over. */
    def play(move: Move): Boolean = {
      val legal = state == Result.Ongoing && legalMoves(now).contains(move)
      if (legal) {
        val before = now
        now = afterMove(before, move)
        played += 1
        // A position before a capture or a pawn move can never come back.
        history = if (now.halfmove == 0) Vector(key(now)) else history :+ key(now)
        judge(testsChange(before, now))
      }
      legal
    }

    /** How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
     * a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
     * the game. changed: can the static tests say something new? */
    private def judge(changed: Boolean): Unit =
      if (legalMoves(now).isEmpty) {
        state =
          if (!inCheck(now.board, now.whiteToMove)) Result.Stalemate
          else if (now.whiteToMove) Result.BlackMates
          else Result.WhiteMates
      } else {
        val moveRule = if (fiftyMoves) 100 else 150
        val repetition = if (threefold) 3 else 5
        val before = history.init   // the positions before this one, and those that need to occur only once more
        val drawn = before.filter(q => before.count(_ == q) >= repetition - 1).toSet
        if (whiteDown == NoSquare && prove(now, false, moveRule, drawn, changed).proven) whiteDown = played
        if (blackDown == NoSquare && prove(now, true, moveRule, drawn, changed).proven) blackDown = played
        if (now.halfmove >= moveRule)
          state = if (fiftyMoves) Result.FiftyMoves else Result.SeventyFiveMoves
        else if (repetitions >= repetition)
          state = if (threefold) Result.Threefold else Result.Fivefold
        else if (whiteDown != NoSquare && blackDown != NoSquare)
          state = Result.DeadPosition
      }

    /** May the player to move claim a draw (the 50-move rule or threefold repetition)? */
    def canClaim: Boolean = state == Result.Ongoing && (now.halfmove >= 100 || repetitions >= 3)

    /** The result if the flag of White (white = true) or Black falls now, or that side resigns. */
    def verdict(white: Boolean, resigns: Boolean = false): Result =
      if (state != Result.Ongoing) state
      else if ((if (white) blackDown else whiteDown) != NoSquare)   // the opponent can never mate
        if (resigns) Result.DrawOnResignation else Result.DrawOnTime
      else if (white) { if (resigns) Result.BlackByResignation else Result.BlackOnTime }
      else { if (resigns) Result.WhiteByResignation else Result.WhiteOnTime }
  }
}
