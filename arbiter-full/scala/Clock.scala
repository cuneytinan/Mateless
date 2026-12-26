import scala.collection.mutable

/**
 * Mateless's clock bound, in its simplest form.
 *
 * Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
 * Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
 * how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
 * first, and the search (Arbiter.scala) need not look at that position's moves.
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
final class Clock(board: String, white: Boolean) {   // white: the side asked about, White or Black
  import Clock._

  private val pawns: String = board.map(man => if (kind(man) == 'p') man else '.')   // the board with nothing but its pawns
  private val guardedByWhite = pawnAttacks('P', 1)      // the squares each side's pawns attack
  private val guardedByBlack = pawnAttacks('p', -1)
  // the men whose capture may leave a mate possible
  private val counts: Set[Char] =
    board.toSet.filter(man => man != '.' && kind(man) != 'k' && leavesAMate(board.patch(board.indexOf(man.toInt), "", 1)))
  private val distances = mutable.Map.empty[Man, Vector[Int]]         // what is worked out once, when asked
  private val helps = mutable.Map.empty[(Man, Int), Vector[Help]]

  private def pawnAttacks(pawn: Char, up: Int): Set[Int] =
    (for (sq <- 0 until 64 if pawns.charAt(sq) == pawn; df <- Seq(-1, 1) if onBoard(sq % 8 + df, sq / 8 + up)) yield sq + 8 * up + df).toSet

  /** A capture does not count when it leaves the other side a bare king, or one knight or bishop
   * against a bare king. men: those left after it. */
  private def leavesAMate(men: String): Boolean = {
    val left = men.filter(man => man != '.' && kind(man) != 'k')
    val others = left.filter(man => !isOwn(man, white))
    others.length > 1 || (others.length == 1 && !((kind(others.head) == 'n' || kind(others.head) == 'b') && left.length == 1))
  }

  private def guarded(byWhite: Boolean): Set[Int] = if (byWhite) guardedByWhite else guardedByBlack

  /** The squares a man attacks: up to the first pawn, which it attacks too. */
  private def attacks(man: Char, from: Int): Set[Int] = steps(kind(man)).flatMap { case (df, dr) =>
    val line = Iterator.iterate((from % 8 + df, from / 8 + dr)) { case (f, r) => (f + df, r + dr) }
      .takeWhile { case (f, r) => onBoard(f, r) }.map { case (f, r) => 8 * r + f }.toVector
    if (kind(man) == 'n' || kind(man) == 'k') line.take(1)
    else line.take(line.indexWhere(sq => pawns.charAt(sq) != '.') match { case -1 => line.size; case i => i + 1 })
  }.toSet

  /** The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
   * attacks. */
  private def distancesOf(m: Man): Vector[Int] = distances.getOrElseUpdate(m, {
    val d = Array.fill(64)(Far)
    val closed = if (kind(m.man) == 'k') guarded(!isWhite(m.man)) else Set.empty[Int]
    val queue = mutable.Queue(m.square)
    d(m.square) = 0
    while (queue.nonEmpty) {
      val at = queue.dequeue()
      for (to <- attacks(m.man, at) if pawns.charAt(to) == '.' && d(to) == Far && !closed(to)) {
        d(to) = d(at) + 1
        queue.enqueue(to)
      }
    }
    d.toVector
  })

  /** Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
   * board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
   * passant capture stands near the move rule: the pawn has just moved.) */
  def inTime(board: String, whiteToMove: Boolean, plies: Int): Boolean = {
    val men = board.zipWithIndex.collect { case (man, sq) if man != '.' && kind(man) != 'p' => Man(man, sq) }.toVector
    exitInTime(board, men, whiteToMove, plies) || mateInTime(men, whiteToMove, plies)
  }

  // ---- A capture or a pawn move ----

  private def exitInTime(board: String, men: Vector[Man], whiteToMove: Boolean, plies: Int): Boolean = (0 until 64).exists { sq =>
    val man = board.charAt(sq)
    val byWhite = !isWhite(man)
    val first = whiteToMove == byWhite   // the side that takes it is to move
    val takers = men.filter(m => isOwn(m.man, byWhite))
    if (man == '.' || kind(man) == 'k') false
    else if (kind(man) == 'p') {
      val ahead = sq + (if (byWhite) -8 else 8)
      (pawns.charAt(ahead) == '.' && (if (first || board.charAt(ahead) != '.') 2 else 1) <= plies) ||   // it advances
      Seq(-1, 1).exists(df => onBoard(sq % 8 + df, 0) && isOwn(pawns.charAt(ahead + df), byWhite) &&    // it takes a pawn
        counts(pawns.charAt(ahead + df)) && (if (first) 2 else 1) <= plies) ||
      (counts(man) && takers.exists { taker =>                                                          // a man takes it
        val d = distancesOf(taker)
        (0 until 64).exists(to => d(to) != Far && line(d(to) + 1, 0, first) <= plies && attacks(taker.man, to)(sq))
      })
    } else counts(man) && {
      val own = distancesOf(Man(man, sq))
      takers.exists { taker =>   // a man takes it, on the way or on its square
        val d = distancesOf(taker)
        (0 until 64).exists(to => to != taker.square && d(to) != Far && own(to) != Far && line(d(to), own(to), first) <= plies)
      } || guarded(byWhite).exists(to => own(to) != Far && line(1, own(to), first) <= plies)   // a pawn takes it
    }
  }

  // ---- A mate ----

  /** The squares of the net round a king on k: k itself, then the flights the pawns leave open. */
  private def net(k: Int): Vector[Int] =
    k +: neighbours(k).filter(to => !isOwn(pawns.charAt(to), white) && !guarded(!white)(to))

  /** The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
   * nothing more than one before it is left out. A king covers nothing from beside the other king, so
   * it never gives the check. */
  private def helpsOf(m: Man, k: Int): Vector[Help] = helps.getOrElseUpdate((m, k), {
    val squares = net(k)
    val d = distancesOf(m)
    val closed = if (kind(m.man) == 'k') k +: neighbours(k) else Vector(k)
    val places = (0 until 64).filter(to => d(to) != Far && !closed.contains(to)).sortBy(to => d(to))
    places.foldLeft(Vector.empty[Help]) { (ways, to) =>
      val set = attacks(m.man, to)
      val covers = squares.indices.filter(i => set(squares(i))).foldLeft(0)((bits, i) => bits | (1 << i))
      if (covers != 0 && ways.forall(way => (covers & ~way.covers) != 0)) ways :+ Help(d(to), covers) else ways
    }
  })

  /** Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
   * more than ExactMen men: can each square alone be covered by one of them? */
  private def covered(men: List[Man], k: Int, need: Int, moves: Int): Boolean =
    if (need == 0) true
    else if (men.size > ExactMen)
      (need & ~men.flatMap(m => helpsOf(m, k)).filter(_.moves <= moves).foldLeft(0)((bits, way) => bits | way.covers)) == 0
    else men match {
      case Nil => false
      case man :: others =>
        covered(others, k, need, moves) ||   // without the first man
        helpsOf(man, k).exists(way => way.moves <= moves && (way.covers & need) != 0 &&
          covered(others, k, need & ~way.covers, moves - way.moves))
    }

  /** Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
   * stand on a flight, with kingMoves moves left between them and the king; the other side has
   * `moves`. */
  private def closes(men: List[Man], own: List[Man], k: Int, need: Int, kingMoves: Int, moves: Int): Boolean = own match {
    case Nil => covered(men, k, need, moves)
    case man :: others =>
      closes(men, others, k, need, kingMoves, moves) || {
        val squares = net(k)
        val d = distancesOf(man)
        (1 until squares.size).exists(i => (need >> i & 1) != 0 && d(squares(i)) <= kingMoves &&
          closes(men, others, k, need & ~(1 << i), kingMoves - d(squares(i)), moves))
      }
  }

  private def mateInTime(men: Vector[Man], whiteToMove: Boolean, plies: Int): Boolean = {
    val first = whiteToMove != white                         // the side that mates is to move
    val moves = if (first) (plies + 1) / 2 else plies / 2    // the moves it has
    val kingMoves = if (first) moves - 1 else moves          // and the other side
    val (ours, others) = men.toList.partition(m => isOwn(m.man, white))
    val (kings, own) = ours.partition(m => kind(m.man) == 'k')
    val d = distancesOf(kings.head)
    moves >= 1 && (0 until 64).exists(k => d(k) <= kingMoves && !guarded(!white)(k) &&
      closes(others, own, k, (1 << net(k).size) - 1, kingMoves - d(k), moves))
  }
}

private object Clock {
  val Far = 99        // the moves to a square a man never reaches
  val ExactMen = 4    // with more men than this, the cover of a net is counted roughly

  /** A man on a square. */
  final case class Man(man: Char, square: Int)
  /** A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the net). */
  final case class Help(moves: Int, covers: Int)

  val KnightSteps = Vector((1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2))
  val RookSteps = Vector((1, 0), (0, 1), (-1, 0), (0, -1))
  val BishopSteps = Vector((1, 1), (-1, 1), (-1, -1), (1, -1))
  val KingSteps = RookSteps ++ BishopSteps

  def steps(kind: Char): Vector[(Int, Int)] = kind match {
    case 'n' => KnightSteps
    case 'r' => RookSteps
    case 'b' => BishopSteps
    case _ => KingSteps
  }

  def isWhite(man: Char): Boolean = man >= 'A' && man <= 'Z'
  def isOwn(man: Char, white: Boolean): Boolean = if (white) isWhite(man) else man >= 'a' && man <= 'z'
  def kind(man: Char): Char = man.toLower
  def onBoard(file: Int, rank: Int): Boolean = file >= 0 && file < 8 && rank >= 0 && rank < 8

  /** The squares a king's step from sq. */
  def neighbours(sq: Int): Vector[Int] =
    KingSteps.collect { case (df, dr) if onBoard(sq % 8 + df, sq / 8 + dr) => sq + 8 * dr + df }

  /** The plies until one side has made `moves` moves, the last of them ending the line, and the other
   * side `others` before it; first: the side that ends the line is to move. */
  def line(moves: Int, others: Int, first: Boolean): Int =
    if (first) 2 * math.max(moves, others + 1) - 1 else 2 * math.max(moves, others)
}
