# Mateless's clock bound, in its simplest form.
#
# Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
# Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
# how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
# first, and the search (arbiter.rb) need not look at that position's moves.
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
  FAR = 99      # the moves to a square a man never reaches
  EXACT_MEN = 4 # with more men than this, the cover of a net is counted roughly

  ROOK_STEPS = [[1, 0], [0, 1], [-1, 0], [0, -1]].freeze
  BISHOP_STEPS = [[1, 1], [-1, 1], [-1, -1], [1, -1]].freeze
  KING_STEPS = (ROOK_STEPS + BISHOP_STEPS).freeze
  KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]].freeze
  STEPS = { 'n' => KNIGHT_STEPS, 'k' => KING_STEPS, 'q' => KING_STEPS, 'r' => ROOK_STEPS, 'b' => BISHOP_STEPS }.freeze

  # The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
  # these men. board: 64 letters, a1 first, '.' for an empty square.
  def initialize(board, white)
    @white = white
    @pawns = board.gsub(/[^Pp]/, '.') # the board with nothing but its pawns
    # the squares White's pawns attack (true), and Black's
    @guarded = { true => ['P', 1], false => ['p', -1] }.transform_values do |pawn, up|
      (0...64).select { |sq| @pawns[sq] == pawn }.flat_map { |sq| [step(sq, -1, up), step(sq, 1, up)] }.compact.uniq
    end
    # the men whose capture may leave a mate possible
    @counts = 'PNBRQpnbrq'.chars.select { |man| board.include?(man) && leaves_a_mate?(board.sub(man, '')) }
    @attacks = {} # what is worked out once, when asked
    @distances = {}
    @helps = {}
  end

  # Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
  # board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
  # passant capture stands near the move rule: the pawn has just moved.)
  def in_time?(board, white_to_move, plies)
    men = (0...64).reject { |sq| '.Pp'.include?(board[sq]) }.map { |sq| [board[sq], sq] }
    exit_in_time?(board, men, white_to_move, plies) || mate_in_time?(men, white_to_move, plies)
  end

  private

  def white?(man) = man.between?('A', 'Z')
  def own?(man, white) = (white ? 'PNBRQK' : 'pnbrqk').include?(man)

  # A capture does not count when it leaves the other side a bare king, or one knight or bishop
  # against a bare king. men: those left after it.
  def leaves_a_mate?(men)
    left = men.delete('.Kk').chars
    others = left.reject { |man| own?(man, @white) }
    others.size > 1 || (others.size == 1 && !('NBnb'.include?(others[0]) && left.size == 1))
  end

  # The square a step away, or nil off the board.
  def step(sq, df, dr)
    file = sq % 8 + df
    rank = sq / 8 + dr
    8 * rank + file if file.between?(0, 7) && rank.between?(0, 7)
  end

  def beside(sq) = KING_STEPS.map { |df, dr| step(sq, df, dr) }.compact

  # The squares a man attacks: up to the first pawn, which it attacks too.
  def attacks(man, from)
    once = 'NKnk'.include?(man)
    @attacks[[man, from]] ||= STEPS[man.downcase].flat_map do |df, dr|
      squares = []
      at = from
      while (at = step(at, df, dr))
        squares << at
        break if once || @pawns[at] != '.'
      end
      squares
    end
  end

  # The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
  # attacks.
  def distances(man, from)
    @distances[[man, from]] ||= begin
      closed = 'Kk'.include?(man) ? @guarded[!white?(man)] : []
      d = Array.new(64, FAR)
      d[from] = 0
      queue = [from]
      queue.each do |at| # it grows as it goes
        attacks(man, at).each do |to|
          next if @pawns[to] != '.' || d[to] != FAR || closed.include?(to)

          d[to] = d[at] + 1
          queue << to
        end
      end
      d
    end
  end

  # The plies until one side has made `moves` moves, the last of them ending the line, and the other
  # side `others` before it; first: the side that ends the line is to move.
  def line(moves, others, first) = first ? 2 * [moves, others + 1].max - 1 : 2 * [moves, others].max

  # ---- A capture or a pawn move ----

  def exit_in_time?(board, men, white_to_move, plies)
    (0...64).any? do |sq|
      man = board[sq]
      next false if '.Kk'.include?(man)

      by_white = !white?(man) # the side that takes it
      first = white_to_move == by_white
      next true if 'Pp'.include?(man) && pawn_exit?(board, sq, first, plies)
      next false unless @counts.include?(man)

      takers = men.select { |taker, _| own?(taker, by_white) }
      if 'Pp'.include?(man) # a man takes it
        takers.any? do |taker, from|
          distances(taker, from).each_with_index.any? do |moves, to|
            moves != FAR && line(moves + 1, 0, first) <= plies && attacks(taker, to).include?(sq)
          end
        end
      else # a man takes it, on the way or on its square; or a pawn does
        own = distances(man, sq)
        takers.any? do |taker, from|
          distances(taker, from).each_with_index.any? do |moves, to|
            to != from && moves != FAR && own[to] != FAR && line(moves, own[to], first) <= plies
          end
        end || @guarded[by_white].any? { |to| own[to] != FAR && line(1, own[to], first) <= plies }
      end
    end
  end

  # Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move.
  def pawn_exit?(board, sq, first, plies)
    white = board[sq] == 'P'
    up = white ? 1 : -1
    ahead = sq + 8 * up
    return true if @pawns[ahead] == '.' && (first || board[ahead] != '.' ? 2 : 1) <= plies

    (first ? 2 : 1) <= plies && [step(sq, -1, up), step(sq, 1, up)].compact.any? do |to|
      own?(@pawns[to], !white) && @counts.include?(@pawns[to])
    end
  end

  # ---- A mate ----

  # The squares of the net round a king on k: k itself, then the flights the pawns leave open.
  def net(k) = [k] + beside(k).reject { |to| own?(@pawns[to], @white) || @guarded[!@white].include?(to) }

  # The ways a man can help in the net round a king on k, the fewest moves first: the moves, and the
  # squares of the net it then covers, as bits; a way that covers nothing more than one before it is
  # left out. A king covers nothing from beside the other king, so it never gives the check.
  def helps(man, from, k)
    @helps[[man, from, k]] ||= begin
      squares = net(k)
      d = distances(man, from)
      places = (0...64).select { |to| d[to] != FAR } - [k]
      places -= beside(k) if 'Kk'.include?(man)
      places.sort_by { |to| [d[to], to] }.each_with_object([]) do |to, ways|
        attacked = attacks(man, to)
        covers = squares.each_with_index.sum { |sq, i| attacked.include?(sq) ? 1 << i : 0 }
        ways << [d[to], covers] if covers != 0 && ways.all? { |_, earlier| covers & ~earlier != 0 }
      end
    end
  end

  # Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
  # more than EXACT_MEN men: can each square alone be covered by one of them?
  def covered?(men, k, need, moves)
    return true if need.zero?

    if men.size > EXACT_MEN
      ways = men.flat_map { |man, from| helps(man, from, k) }.select { |cost, _| cost <= moves }
      return (need & ~ways.reduce(0) { |bits, (_, covers)| bits | covers }).zero?
    end
    return false if men.empty?

    others = men.drop(1)
    covered?(others, k, need, moves) || # without the first man
      helps(*men[0], k).any? do |cost, covers|
        cost <= moves && covers & need != 0 && covered?(others, k, need & ~covers, moves - cost)
      end
  end

  # Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
  # stand on a flight, with king_moves moves left between them and the king; the other side has
  # `moves`.
  def closes?(men, own, k, need, king_moves, moves)
    return covered?(men, k, need, moves) if own.empty?

    others = own.drop(1)
    return true if closes?(men, others, k, need, king_moves, moves)

    d = distances(*own[0])
    net(k).each_with_index.drop(1).any? do |sq, i|
      need[i] == 1 && d[sq] <= king_moves && closes?(men, others, k, need & ~(1 << i), king_moves - d[sq], moves)
    end
  end

  def mate_in_time?(men, white_to_move, plies)
    first = white_to_move != @white                 # the side that mates is to move
    moves = first ? (plies + 1) / 2 : plies / 2     # the moves it has
    king_moves = first ? moves - 1 : moves          # and the other side
    return false if moves < 1

    ours, others = men.partition { |man, _| own?(man, @white) }
    kings, own = ours.partition { |man, _| 'Kk'.include?(man) }
    d = distances(*kings[0])
    (0...64).any? do |k|
      d[k] <= king_moves && !@guarded[!@white].include?(k) &&
        closes?(others, own, k, (1 << net(k).size) - 1, king_moves - d[k], moves)
    end
  end
end
