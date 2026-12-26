# Mateless's clock bound, in its simplest form.
#
# Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
# Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
# how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
# first, and the search (arbiter.cr) need not look at that position's moves.
#
# The answer is a lower bound: it never says "too late" of something that can come in time. Every
# man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
#
#   a mate       on some square the king can walk to, one man checks it and the men of the other side
#                together cover every flight the pawns leave open, or a man of its own stands
#                there. Each of them walks to the square it covers its share from.
#   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
#   a pawn move  at once, or once the man in front of the pawn has stepped aside.
#
# The two sides move in turns and either may wait, so the plies follow from the moves each side
# needs.
#
# Squares: a1 = 0, b1 = 1, ..., h8 = 63.
class Clock
  FAR       = 99 # the moves to a square a man never reaches
  EXACT_MEN =  4 # with more men than this, the cover of a net is counted roughly

  KNIGHT_STEPS = [{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}]
  ROOK_STEPS   = [{1, 0}, {0, 1}, {-1, 0}, {0, -1}]
  BISHOP_STEPS = [{1, 1}, {-1, 1}, {-1, -1}, {1, -1}]
  KING_STEPS   = ROOK_STEPS + BISHOP_STEPS

  # The FEN letter of the man on each square, '.' when empty.
  alias Board = StaticArray(Char, 64)

  # A man on a square.
  private record Man, letter : Char, square : Int32

  # A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the net).
  private record Help, moves : Int32, covers : Int32

  @pawns : Board                             # the board with nothing but its pawns
  @guarded = {true => 0_u64, false => 0_u64} # the squares White's pawns attack (true), and Black's
  @counts : Array(Char)                      # the men whose capture may leave a mate possible
  @distances = {} of Man => Array(Int32)     # what is worked out once, when asked
  @helps = {} of {Man, Int32} => Array(Help)

  # The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
  # these men.
  def initialize(board : Board, @white : Bool)
    @pawns = board.map { |man| man.in?('P', 'p') ? man : '.' }
    men = board.to_a
    @counts = [] of Char
    @counts = "PNBRQpnbrq".chars.select { |man| men.includes?(man) && leaves_a_mate?(men, man) }
    @pawns.each_with_index do |man, sq|
      next if man == '.'
      {-1, 1}.each { |df| step(sq, df, man == 'P' ? 1 : -1).try { |to| @guarded[man == 'P'] |= 1_u64 << to } }
    end
  end

  # Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
  # board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
  # passant capture stands near the move rule: the pawn has just moved.)
  def in_time?(board : Board, white_to_move : Bool, plies : Int32) : Bool
    men = (0...64).reject { |sq| board[sq].in?('.', 'P', 'p') }.map { |sq| Man.new(board[sq], sq) }
    exit_in_time?(board, men, white_to_move, plies) || mate_in_time?(men, white_to_move, plies)
  end

  private def own?(man : Char, white : Bool) : Bool
    white ? man.ascii_uppercase? : man.ascii_lowercase?
  end

  # A capture does not count when it leaves the other side a bare king, or one knight or bishop against
  # a bare king.
  private def leaves_a_mate?(men : Array(Char), taken : Char) : Bool
    left = men.reject(&.in?('.', 'K', 'k'))
    left.delete_at(left.index!(taken))
    others = left.reject { |man| own?(man, @white) }
    others.size > 1 || (others.size == 1 && !(others[0].downcase.in?('n', 'b') && left.size == 1))
  end

  private def has?(set : UInt64, sq : Int32) : Bool
    set.bit(sq) == 1
  end

  # The square a step away, or nil off the board.
  private def step(sq : Int32, df : Int32, dr : Int32) : Int32?
    file, rank = sq % 8 + df, sq // 8 + dr
    8 * rank + file if 0 <= file < 8 && 0 <= rank < 8
  end

  private def beside(sq : Int32) : Array(Int32)
    KING_STEPS.compact_map { |df, dr| step(sq, df, dr) }
  end

  # The squares a man attacks: up to the first pawn, which it attacks too.
  private def attacks(man : Char, from : Int32) : UInt64
    kind = man.downcase
    steps = case kind
            when 'n' then KNIGHT_STEPS
            when 'r' then ROOK_STEPS
            when 'b' then BISHOP_STEPS
            else          KING_STEPS
            end
    set = 0_u64
    steps.each do |df, dr|
      to = step(from, df, dr)
      while to
        set |= 1_u64 << to
        break if kind.in?('n', 'k') || @pawns[to] != '.'
        to = step(to, df, dr)
      end
    end
    set
  end

  # The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
  # attacks.
  private def distances(man : Man) : Array(Int32)
    @distances[man] ||= begin
      closed = man.letter.in?('K', 'k') ? @guarded[man.letter == 'k'] : 0_u64
      d = Array.new(64, FAR)
      d[man.square] = 0
      queue = Deque{man.square}
      while at = queue.shift?
        set = attacks(man.letter, at) & ~closed
        64.times do |to|
          next unless has?(set, to) && @pawns[to] == '.' && d[to] == FAR
          d[to] = d[at] + 1
          queue << to
        end
      end
      d
    end
  end

  # The plies until one side has made `moves` moves, the last of them ending the line, and the other
  # side `others` before it; first: the side that ends the line is to move.
  private def line(moves : Int32, others : Int32, first : Bool) : Int32
    first ? 2 * {moves, others + 1}.max - 1 : 2 * {moves, others}.max
  end

  # ---- A capture or a pawn move ----

  private def exit_in_time?(board : Board, men : Array(Man), white_to_move : Bool, plies : Int32) : Bool
    (0...64).any? do |sq|
      man = board[sq]
      next false if man.in?('.', 'K', 'k')
      by_white = man.ascii_lowercase? # the side that takes it
      first = white_to_move == by_white
      takers = men.select { |taker| own?(taker.letter, by_white) }
      if man.in?('P', 'p')
        next true if pawn_exit?(board, sq, first, plies)
        @counts.includes?(man) && takers.any? do |taker| # a man takes it
          distances(taker).each_with_index.any? do |moves, to|
            moves != FAR && line(moves + 1, 0, first) <= plies && has?(attacks(taker.letter, to), sq)
          end
        end
      else
        next false unless @counts.includes?(man)
        own = distances(Man.new(man, sq))
        next true if takers.any? do |taker| # a man takes it, on the way or on its square
                       distances(taker).each_with_index.any? do |moves, to|
                         to != taker.square && moves != FAR && own[to] != FAR && line(moves, own[to], first) <= plies
                       end
                     end
        own.each_with_index.any? do |moves, to| # a pawn takes it
          has?(@guarded[by_white], to) && moves != FAR && line(1, moves, first) <= plies
        end
      end
    end
  end

  # Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move.
  private def pawn_exit?(board : Board, sq : Int32, first : Bool, plies : Int32) : Bool
    white = board[sq] == 'P'
    up = white ? 1 : -1
    ahead = sq + 8 * up
    soonest = first ? 2 : 1
    return true if @pawns[ahead] == '.' && (board[ahead] == '.' ? soonest : 2) <= plies
    soonest <= plies && {step(sq, -1, up), step(sq, 1, up)}.any? do |to|
      to && own?(@pawns[to], !white) && @counts.includes?(@pawns[to])
    end
  end

  # ---- A mate ----

  # The squares of the net round a king on k: k itself, then the flights the pawns leave open.
  private def net(k : Int32) : Array(Int32)
    [k] + beside(k).reject { |to| own?(@pawns[to], @white) || has?(@guarded[!@white], to) }
  end

  # The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
  # nothing more than one before it is left out. A king covers nothing from beside the other king, so
  # it never gives the check.
  private def helps(man : Man, k : Int32) : Array(Help)
    @helps[{man, k}] ||= begin
      squares, d = net(k), distances(man)
      closed = man.letter.in?('K', 'k') ? [k] + beside(k) : [k]
      places = (0...64).select { |to| d[to] != FAR && !closed.includes?(to) }
      places.sort_by { |to| {d[to], to} }.each_with_object([] of Help) do |to, ways|
        set = attacks(man.letter, to)
        covers = squares.each_with_index.sum { |sq, i| has?(set, sq) ? 1 << i : 0 }
        ways << Help.new(d[to], covers) if covers != 0 && ways.all? { |way| covers & ~way.covers != 0 }
      end
    end
  end

  # Can the men from number `from` on cover the squares `need` of the net round a king on k in so many
  # moves in all? With more than EXACT_MEN men: can each square alone be covered by one of them?
  private def covered?(men : Array(Man), from : Int32, k : Int32, need : Int32, moves : Int32) : Bool
    return true if need == 0
    if men.size > EXACT_MEN
      ways = men.flat_map { |man| helps(man, k) }.select { |way| way.moves <= moves }
      return need & ~ways.reduce(0) { |bits, way| bits | way.covers } == 0
    end
    return false if from == men.size
    return true if covered?(men, from + 1, k, need, moves) # without the first man
    helps(men[from], k).any? do |way|
      way.moves <= moves && way.covers & need != 0 && covered?(men, from + 1, k, need & ~way.covers, moves - way.moves)
    end
  end

  # Can the net round a king on k close, `need` still open: men of the king's own side (own, from number
  # `from` on) may each stand on a flight, with king_moves moves left between them and the king; the
  # other side has `moves`.
  private def closes?(men : Array(Man), own : Array(Man), from : Int32, k : Int32, need : Int32,
                      king_moves : Int32, moves : Int32) : Bool
    return covered?(men, 0, k, need, moves) if from == own.size
    return true if closes?(men, own, from + 1, k, need, king_moves, moves)
    d = distances(own[from])
    net(k).each_with_index.any? do |sq, i|
      i > 0 && need.bit(i) == 1 && d[sq] <= king_moves &&
        closes?(men, own, from + 1, k, need & ~(1 << i), king_moves - d[sq], moves)
    end
  end

  private def mate_in_time?(men : Array(Man), white_to_move : Bool, plies : Int32) : Bool
    first = white_to_move != @white               # the side that mates is to move
    moves = first ? (plies + 1) // 2 : plies // 2 # the moves it has
    king_moves = first ? moves - 1 : moves        # and the other side
    return false if moves < 1
    ours, others = men.partition { |man| own?(man.letter, @white) }
    kings, own = ours.partition { |man| man.letter.in?('K', 'k') }
    distances(kings[0]).each_with_index.any? do |d, k|
      d <= king_moves && !has?(@guarded[!@white], k) &&
        closes?(others, own, 0, k, (1 << net(k).size) - 1, king_moves - d, moves)
    end
  end
end
