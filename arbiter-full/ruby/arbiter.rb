# Mateless's arbiter, full version, in its simplest form.
#
# Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
# resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
# when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
# answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
#
#   1. the material test   the other side has too little material to mate at all;
#   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
#                          side runs into a stalemate whatever is played (lock.rb);
#   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
#                          played in all, in a stalemate or in a position that a rung above proves.
#   When the search ends without having met a mate:
#   4. the stuck mater     whatever the side plays, the other side has no legal move;
#   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
#   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
#                          can come before it does (clock.rb).
#
# Sound, not complete: what it proves is certain. What it does not prove stays open: the search
# met a mate (then the side can be mated), or it reached its last ply or its budget (then the
# answer is unknown, and the side's opponent is taken to be able to mate).
#
# A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
# since every later position is reached from this one by legal moves. The game also counts
# repetitions and ends at the move rule and the repetition rule.
#
# Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
# kept from one search to the next. This version leaves all of that out. The answers are the same,
# and so are the numbers of moves the searches play.
#
# Squares: a1 = 0, b1 = 1, ..., h8 = 63.
require 'set'
require_relative 'clock'
require_relative 'lock'

module Arbiter
  Position = Struct.new(
    :board,         # the FEN letter of the man on each square, '.' when empty
    :white_to_move,
    :rooks,         # the rooks that may still castle: White's king side and queen side, then Black's
    :en_passant,    # the en passant square, only while a legal capture onto it exists
    :halfmove       # plies since the last capture or pawn move
  ) do
    # Two positions are the same when their keys are: the halfmove clock does not count.
    def key = [board, white_to_move, rooks, en_passant]
  end

  Move = Struct.new(
    :from,
    :to,            # castling is the king's move onto its own rook
    :promotion      # 'q', 'r', 'b', 'n', or nil
  )

  Proof = Struct.new(
    :proven,        # the side can never be mated
    :reason,        # proven by :material, :lock, :domino, :stuck, :deep or :rules; not proven because the
                    # search met a :mate, its last ply (:horizon), or ran out of nodes (:budget)
    :nodes          # the moves the searches played
  )

  DOMINO_PLIES = 3
  DOMINO_NODES = 10
  DEEP_PLIES = 9
  DEEP_NODES = 5000
  RULE_PLIES = 40 # the move rule is asked about from so many plies before it on
  RULE_NODES = 200_000

  ROOK_STEPS = [[1, 0], [0, 1], [-1, 0], [0, -1]].freeze
  BISHOP_STEPS = [[1, 1], [-1, 1], [-1, -1], [1, -1]].freeze
  KING_STEPS = (ROOK_STEPS + BISHOP_STEPS).freeze
  KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]].freeze
  # The steps of each piece; a rook, a bishop and a queen repeat theirs.
  STEPS = { 'n' => KNIGHT_STEPS, 'k' => KING_STEPS, 'q' => KING_STEPS, 'r' => ROOK_STEPS, 'b' => BISHOP_STEPS }.freeze

  # ---- The board ----

  def self.man_of(kind, white) = white ? kind.upcase : kind # White's 'n' is 'N'
  def self.own?(man, white) = (white ? 'PNBRQK' : 'pnbrqk').include?(man)

  # The man on a file and rank: '.' when the square is empty, ' ' off the board.
  def self.at(board, file, rank)
    file.between?(0, 7) && rank.between?(0, 7) ? board[8 * rank + file] : ' '
  end

  # The men on dark squares only; a1 is dark.
  def self.count_on_dark(board, man)
    (0...64).count { |sq| board[sq] == man && (sq % 8 + sq / 8).even? }
  end

  # Does a man of White (by_white = true) or Black attack the square?
  def self.attacked?(board, sq, by_white)
    rank, file = sq.divmod(8)
    behind = by_white ? rank - 1 : rank + 1 # a white pawn attacks from one rank below
    pawn, knight, king, queen = %w[p n k q].map { |kind| man_of(kind, by_white) }
    return true if at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn
    return true if KNIGHT_STEPS.any? { |df, dr| at(board, file + df, rank + dr) == knight }

    KING_STEPS.any? do |df, dr|
      f = file + df
      r = rank + dr
      next true if at(board, f, r) == king

      while at(board, f, r) == '.'
        f += df
        r += dr
      end
      man = at(board, f, r)
      man == queen || man == man_of(df != 0 && dr != 0 ? 'b' : 'r', by_white)
    end
  end

  def self.in_check?(board, white) = attacked?(board, board.index(man_of('k', white)), !white)

  # ---- Moves ----

  # The squares the man on `from` may move to, before asking whether its king is then in check, from
  # a1 to h8.
  def self.targets(p, from)
    board = p.board
    white = p.white_to_move
    rank, file = from.divmod(8)
    kind = board[from].downcase
    squares = []
    if kind == 'p'
      up = white ? 1 : -1
      if at(board, file, rank + up) == '.'
        squares << from + 8 * up
        squares << from + 16 * up if rank == (white ? 1 : 6) && at(board, file, rank + 2 * up) == '.'
      end
      [-1, 1].each do |df|
        man = at(board, file + df, rank + up)
        to = from + 8 * up + df
        squares << to if own?(man, !white) || (man == '.' && to == p.en_passant)
      end
    else
      STEPS[kind].each do |df, dr|
        f = file + df
        r = rank + dr
        while !'nk'.include?(kind) && at(board, f, r) == '.'
          squares << 8 * r + f
          f += df
          r += dr
        end
        man = at(board, f, r)
        squares << 8 * r + f if man == '.' || own?(man, !white)
      end
      squares.concat(p.rooks[white ? 0 : 2, 2].compact) if kind == 'k'
    end
    squares.sort
  end

  def self.castling?(p, m) = p.board[m.from].downcase == 'k' && own?(p.board[m.to], p.white_to_move)

  # The board after a move.
  def self.move_men(p, m)
    board = p.board.dup
    man = board[m.from]
    first = m.from - m.from % 8
    if castling?(p, m)
      rook = board[m.to]
      king_side = m.to > m.from
      board[m.from] = board[m.to] = '.'
      board[first + (king_side ? 6 : 2)] = man
      board[first + (king_side ? 5 : 3)] = rook
      return board
    end
    if man.downcase == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.'
      board[first + m.to % 8] = '.' # the pawn taken en passant
    end
    board[m.from] = '.'
    board[m.to] = m.promotion ? man_of(m.promotion, p.white_to_move) : man
    board
  end

  # May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
  # else may stand, and the king may not start, pass or land on an attacked square.
  def self.may_castle?(p, king, rook)
    first = king - king % 8
    king_to, rook_to = rook > king ? [first + 6, first + 5] : [first + 2, first + 3]
    king_path = Range.new(*[king, king_to].minmax)
    rook_path = Range.new(*[rook, rook_to].minmax)
    [*king_path, *rook_path].all? { |sq| p.board[sq] == '.' || sq == king || sq == rook } &&
      king_path.none? { |sq| attacked?(p.board, sq, !p.white_to_move) }
  end

  def self.legal?(p, m)
    return false if castling?(p, m) && !may_castle?(p, m.from, m.to)

    !in_check?(move_men(p, m), p.white_to_move)
  end

  # The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. They
  # are found one by one, as they are asked for.
  def self.legal_moves(p)
    return enum_for(:legal_moves, p) unless block_given?

    64.times do |from|
      next unless own?(p.board[from], p.white_to_move)

      targets(p, from).each do |to|
        next unless legal?(p, Move.new(from, to))

        if p.board[from].downcase == 'p' && !to.between?(8, 55)
          %w[q r b n].each { |promotion| yield Move.new(from, to, promotion) }
        else
          yield Move.new(from, to)
        end
      end
    end
  end

  def self.no_legal_move?(p) = legal_moves(p).first.nil?

  # Can the side to move legally capture onto the en passant square?
  def self.can_capture_en_passant?(p, square)
    file = square % 8
    rank = p.white_to_move ? 4 : 3 # the rank its pawns capture from
    [-1, 1].any? do |df|
      at(p.board, file + df, rank) == man_of('p', p.white_to_move) && legal?(p, Move.new(8 * rank + file + df, square))
    end
  end

  # The position after a legal move.
  def self.after_move(p, m)
    kind = p.board[m.from].downcase
    capture = p.board[m.to] != '.' && !castling?(p, m)
    # A castling right goes when its king moves, or its rook moves or is taken.
    rooks = p.rooks.each_with_index.map do |rook, i|
      king_moved = kind == 'k' && (i < 2) == p.white_to_move
      king_moved || rook == m.from || rook == m.to ? nil : rook
    end
    q = Position.new(move_men(p, m), !p.white_to_move, rooks, nil, kind == 'p' || capture ? 0 : p.halfmove + 1)
    passed = (m.from + m.to) / 2
    q.en_passant = passed if kind == 'p' && (m.to - m.from).abs == 16 && can_capture_en_passant?(q, passed)
    q
  end

  # The number of lines of `depth` legal moves.
  def self.perft(p, depth)
    return 1 if depth.zero?
    return legal_moves(p).count if depth == 1

    legal_moves(p).sum { |m| perft(after_move(p, m), depth - 1) }
  end

  # ---- Reading a FEN ----

  # A field that must be a number or "-": its value (at most 9999), 0 for "-".
  def self.number(field)
    return 0 if field == '-'
    raise ArgumentError, 'syntax' unless field.match?(/\A[0-9]+\z/)

    [field.to_i, 9999].min
  end

  # The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
  # rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
  # stands on another file than the rights before it have given: both colours start alike.
  def self.read_castling(field, board)
    rooks = [nil] * 4
    king_file = nil
    rook_files = [nil, nil] # king side, queen side
    field.delete('-').each_char do |c|
      letter = c.downcase
      white = c != letter
      first = white ? 0 : 56
      row = board[first, 8]
      king = row.index(man_of('k', white))
      rook = man_of('r', white)
      next unless king

      file = case letter
             when 'k' then row.rindex(rook)
             when 'q' then row.index(rook)
             else 'abcdefgh'.index(letter)
             end
      next if file.nil? || row[file] != rook
      next if (letter == 'k' && file < king) || (letter == 'q' && file > king)

      side = file > king ? 0 : 1
      next if king_file && king_file != king
      next if rook_files[side] && rook_files[side] != file

      king_file = king
      rook_files[side] = file
      rooks[(white ? 0 : 2) + side] = first + file
    end
    rooks
  end

  def self.count_men(board, white) = board.count(white ? 'A-Z' : 'a-z')

  # Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
  # missing pawns could have become (a bishop never changes colour); or pawns off their files by more
  # captures than the other side has lost men. Nil when there is nothing of the kind.
  def self.material_problem(board)
    [true, false].each do |white|
      pawns, queens, rooks, knights, bishops = %w[p q r n b].map { |kind| board.count(man_of(kind, white)) }
      dark = count_on_dark(board, man_of('b', white))
      beyond = [queens - 1, rooks - 2, knights - 2, dark - 1, bishops - dark - 1]
      return 'pawns' if pawns > 8
      return 'pieces' if count_men(board, white) > 16
      return 'promo' if beyond.select(&:positive?).sum > 8 - pawns
    end
    [true, false].each do |white|
      # fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
      # h-file, from the first j starting files, one pawn from each.
      fewest = [0] * 9
      8.times do |file|
        (1..6).count { |rank| at(board, file, rank) == man_of('p', white) }.times do
          following = [99]
          (1..8).each { |j| following << [following[j - 1], fewest[j - 1] + (file - (j - 1)).abs].min }
          fewest = following
        end
      end
      return 'captures' if fewest[8] > 16 - count_men(board, !white)
    end
    nil
  end

  # With these men put on the board, is the king of White (white = true) or Black out of check?
  def self.safe_with?(board, white, puts)
    changed = board.dup
    puts.each { |square, man| changed[square] = man }
    !in_check?(changed, white)
  end

  # Did the check on the side to move come from a last move? True when some move of the other side,
  # the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
  # advance it records; with quiet, only moves that leave the halfmove clock running.
  def self.check_explained?(p, en_passant: nil, quiet: false)
    b = p.board
    white = p.white_to_move
    mover = !white
    pawn = man_of('p', mover)
    up = mover ? 8 : -8 # the way the mover's pawns go
    safe = ->(*puts) { safe_with?(b, white, puts) }
    return safe.([en_passant - up, pawn], [en_passant + up, '.']) if en_passant

    men = count_men(b, white)
    # What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    # passant, and a pawn that promoted: each only if a man or a pawn is missing.
    taken = men < 16 && !quiet ? man_of('n', white) : '.'
    passant = men < 16 && b.count(man_of('p', white)) < 8
    promoted = b.count(pawn) < 8
    64.times do |to|
      man = b[to]
      kind = man.downcase
      next unless own?(man, mover)

      rank, file = to.divmod(8)
      behind = to - up
      height = mover ? rank : 7 - rank # the rank, counted from the mover's side
      promotion = promoted && kind != 'k' && height == 7
      if !quiet && (kind == 'p' ? height >= 2 : promotion)
        # a pawn's advance, or its capture (promoting on the last rank)
        return true if b[behind] == '.' && safe.([behind, pawn], [to, '.'])
        return true if kind == 'p' && height == 3 && b[behind] == '.' && b[behind - up] == '.' &&
                       safe.([behind - up, pawn], [to, '.'])

        [-1, 1].each do |df|
          next if at(b, file + df, behind / 8) != '.'
          return true if taken != '.' && safe.([behind + df, pawn], [to, taken])
          return true if kind == 'p' && passant && height == 5 && b[behind] == '.' &&
                         safe.([behind + df, pawn], [to, '.'], [behind, man_of('p', white)])
        end
      end
      next if kind == 'p'

      STEPS[kind].each do |df, dr| # a piece's move
        f = file + df
        r = rank + dr
        while at(b, f, r) == '.'
          return true if safe.([8 * r + f, man], [to, taken])
          break if 'nk'.include?(kind)

          f += df
          r += dr
        end
      end
      next unless kind == 'k' && height.zero? && [2, 6].include?(file) # castling, from any files

      rook = file == 6 ? to - 1 : to + 1
      first = 8 * rank
      next if b[rook] != man_of('r', mover)

      (1..6).each do |kf|
        (file == 6 ? kf + 1..7 : 0...kf).each do |rf|
          next unless [first + kf, first + rf].all? { |sq| b[sq] == '.' || sq == to || sq == rook }
          return true if safe.([to, '.'], [rook, '.'], [first + kf, man], [first + rf, b[rook]])
        end
      end
    end
    false
  end

  # Reads a FEN. Raises an ArgumentError whose message says why it is refused: syntax, kings, pawnrank,
  # oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict).
  def self.read_fen(fen, strict: true)
    refuse = ->(why) { raise ArgumentError, why }
    # the fields; those after the side to move may be missing
    fields = fen.split
    refuse.('syntax') if fields.size < 2
    placement, side, castling, ep, halfmove, moves = fields + ['-'] * 4

    # the board
    rows = placement.split('/', -1)
    refuse.('syntax') if rows.size != 8
    board = rows.reverse.map do |row|
      squares = row.gsub(/[1-8]/) { |n| '.' * n.to_i }
      refuse.('syntax') unless row.match?(/\A[pnbrqkPNBRQK1-8]+\z/) && squares.size == 8
      squares
    end.join

    # the other fields
    refuse.('syntax') unless %w[w b].include?(side)
    refuse.('syntax') unless castling.match?(/\A(-|[KQkqA-Ha-h]+)\z/)
    refuse.('syntax') unless ep.match?(/\A(-|[a-h][1-8])\z/)
    halfmove = number(halfmove)
    number(moves)
    refuse.('kings') if board.count('K') != 1 || board.count('k') != 1
    refuse.('pawnrank') if (board[0, 8] + board[56, 8]).match?(/p/i)
    white = side == 'w'
    rooks = read_castling(castling, board)

    # The en passant square stands only behind a pawn that has just advanced two squares.
    square = nil
    if ep != '-' && ep[1] == (white ? '6' : '3') && halfmove.zero?
      up = white ? 8 : -8
      s = 8 * (ep[1].to_i - 1) + 'abcdefgh'.index(ep[0])
      square = s if board[s] == '.' && board[s + up] == '.' && board[s - up] == man_of('p', !white)
    end

    p = Position.new(board, white, rooks, nil, halfmove)
    refuse.('oppcheck') if in_check?(board, !white)
    if strict
      problem = material_problem(board)
      refuse.(problem) if problem
      square = nil if square && !check_explained?(p, en_passant: square)
      if square.nil? && in_check?(board, white) && !(halfmove.positive? && check_explained?(p, quiet: true))
        refuse.('checks') unless check_explained?(p)
        p.halfmove = 0 # only a capture or a pawn move gives this check: the clock starts again
      end
    end
    p.en_passant = square if square && can_capture_en_passant?(p, square)
    p
  end

  # ---- The static tests ----

  # 1. The material test: has the side that would mate too little material to mate at all?
  def self.material_test(p, white)
    b = p.board
    queens, rooks, knights, bishops, pawns = %w[q r n b p].map { |kind| b.count(man_of(kind, !white)) }
    return false if queens + rooks > 0
    return pawns.zero? if knights + bishops == 0 # a king, or a king and pawns
    return false if b.count('Pp') > 0

    own_rooks, own_knights, own_bishops = %w[r n b].map { |kind| b.count(man_of(kind, white)) }
    if knights > 0 # one knight: the king must have a bishop, a knight or a rook of its own in its way
      return knights == 1 && bishops == 0 && own_knights + own_bishops + own_rooks == 0
    end

    # bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    dark = count_on_dark(b, man_of('b', !white))
    own_dark = count_on_dark(b, man_of('b', white))
    return false if dark > 0 && dark < bishops

    own_knights == 0 && (dark > 0 ? own_bishops - own_dark : own_dark) == 0
  end

  # 2. What the lock detector (lock.rb) reads from this position.
  def self.pieces_of(p)
    set = ->(man) { (0...64).sum { |sq| p.board[sq] == man ? 1 << sq : 0 } }
    Lock::Pieces.new(
      white_pawns: set['P'], black_pawns: set['p'], white_king: set['K'], black_king: set['k'],
      white_bishops: set['B'], black_bishops: set['b'], white_knights: set['N'], black_knights: set['n'],
      white_rooks: set['R'], black_rooks: set['r'], white_queens: set['Q'], black_queens: set['q'],
      white_to_move: p.white_to_move, en_passant: !p.en_passant.nil?,
      white_castles: p.rooks[0, 2].any?, black_castles: p.rooks[2, 2].any?
    )
  end

  # Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
  # move while an en passant capture stood, and a step out of a pawn's check. While an en passant
  # capture stands they are not asked.
  def self.tests_change?(p, q)
    return false if q.en_passant

    rank, file = p.board.index(man_of('k', p.white_to_move)).divmod(8)
    ahead = p.white_to_move ? rank + 1 : rank - 1
    pawn_check = [file - 1, file + 1].any? { |f| at(p.board, f, ahead) == man_of('p', !p.white_to_move) }
    q.halfmove.zero? || !p.en_passant.nil? || pawn_check
  end

  # ---- The searches ----

  class Search
    attr_reader :nodes, :reason

    def initialize(white, budget, drawn = [])
      @white = white    # the side asked about
      @budget = budget  # the moves it may play
      @drawn = drawn    # the keys of the positions where the repetition rule ends the game
      @nodes = 0        # the moves played so far
      @reason = :budget # why it fails, once it does
      @seen = {}        # the positions met, with their halfmove clocks
    end

    # 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
    # from this position end without a mate, within `depth` plies? changed: can the static tests say
    # something new here?
    def domino?(p, depth, changed: false)
      key = p.key
      return true if @drawn.include?(key) || @seen.key?(key)

      @seen[key] = p.halfmove
      return true if changed && (Arbiter.material_test(p, @white) || Lock.locked(Arbiter.pieces_of(p), @white))

      if Arbiter.no_legal_move?(p) # a mate of the side asked about; if not, a stalemate or a mate of the other side
        return !Arbiter.in_check?(p.board, @white) || fails(:mate)
      end
      return fails(:horizon) if depth.zero?

      Arbiter.legal_moves(p) do |m|
        return fails(:budget) if @nodes == @budget

        @nodes += 1
        q = Arbiter.after_move(p, m)
        return false unless domino?(q, depth - 1, changed: Arbiter.tests_change?(p, q))
      end
      true
    end

    # 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
    # move starts the clock again; what can follow that move the ladder says. Does every line from
    # this position end without a mate, and with every such move leading where no mate can follow?
    # clock: the bound (clock.rb), or nil; dead: the positions after such moves where none can.
    def outlasts?(p, move_rule, clock, dead)
      key = p.key
      # met with as many plies left, or more
      return true if @drawn.include?(key) || @seen.fetch(key, move_rule) <= p.halfmove

      @seen[key] = p.halfmove
      return true if clock && !clock.in_time?(p.board, p.white_to_move, move_rule - p.halfmove)

      exits, quiet = Arbiter.legal_moves(p).map { |m| Arbiter.after_move(p, m) }.partition { |q| q.halfmove.zero? }
      (exits + quiet).each do |q| # the captures and pawn moves first
        return fails(:budget) if @nodes >= @budget

        @nodes += 1
        return fails(:mate) if q.white_to_move == @white && Arbiter.in_check?(q.board, @white) && Arbiter.no_legal_move?(q)

        if q.halfmove > 0
          return false unless outlasts?(q, move_rule, clock, dead)
        elsif !dead.include?(q.key)
          proof = Arbiter.cannot_be_mated(q, @white)
          @nodes += proof.nodes
          return fails(:horizon) unless proof.proven

          dead << q.key
        end
      end
      true
    end

    private

    def fails(reason)
      @reason = reason
      false
    end
  end

  # 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
  # of them a move after any move of the side asked about. Not asked while that side may castle, nor
  # where the game is over.
  def self.stuck_mater?(p, white)
    p.white_to_move == white && p.rooks[white ? 0 : 2, 2].none? && !p.board.match?(white ? /[nbrq]/ : /[NBRQ]/) &&
      legal_moves(p).all? { |m| no_legal_move?(after_move(p, m)) }
  end

  # Can White (white = true) or Black never be mated, whatever legal moves are played? move_rule: the
  # plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
  def self.cannot_be_mated(p, white, move_rule: 0) = prove(p, white, move_rule, [], true)

  # The same in a game: drawn are the keys of the positions where the repetition rule ends it, and
  # changed says whether the static tests can say something new here.
  def self.prove(p, white, move_rule, drawn, changed)
    return Proof.new(true, :material, 0) if changed && material_test(p, white)

    pieces = pieces_of(p)
    return Proof.new(true, :lock, 0) if (changed && Lock.locked(pieces, white)) || Lock.stalemated_flagged(pieces, white)

    first = last = Search.new(white, DOMINO_NODES)
    return Proof.new(true, :domino, first.nodes) if first.domino?(p, DOMINO_PLIES)

    nodes = first.nodes
    proven = false
    if first.reason != :mate
      return Proof.new(true, :stuck, nodes) if stuck_mater?(p, white)

      last = Search.new(white, DEEP_NODES)
      proven = last.domino?(p, DEEP_PLIES)
      nodes += last.nodes
      return Proof.new(true, :deep, nodes) if proven
    elsif nodes.zero?
      return Proof.new(false, :mate, 0) # mated already
    end
    if move_rule > 0 && p.halfmove + RULE_PLIES >= move_rule
      last = Search.new(white, RULE_NODES, drawn)
      clock = Clock.new(p.board, white) if p.rooks.none?
      proven = p.halfmove >= move_rule || last.outlasts?(p, move_rule, clock, Set.new)
      nodes += [last.nodes, RULE_NODES].min
    elsif drawn.any?
      last = Search.new(white, first.reason == :mate ? DOMINO_NODES : DEEP_NODES, drawn)
      proven = last.domino?(p, DEEP_PLIES)
      nodes += last.nodes
    end
    Proof.new(proven, proven ? :rules : last.reason, nodes)
  end

  # ---- A game ----

  # A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
  # fifty_moves; and at fivefold repetition, or at threefold with threefold.
  class Game
    attr_reader :position,
                :result,        # 'ongoing' until the game ends
                :ply,           # plies played
                :repetitions,   # how many times the position has occurred
                :white_down_at, # the ply at which each side was proven unable to mate
                :black_down_at

    def initialize(position, fifty_moves: false, threefold: false)
      @position = position
      @fifty_moves = fifty_moves
      @threefold = threefold
      @result = 'ongoing'
      @ply = 0
      @repetitions = 1
      @white_down_at = @black_down_at = nil
      @history = [position.key] # the positions since the last capture or pawn move
      judge(true)
    end

    # Plays a move and brings the result up to date; false when it is not legal or the game is over.
    def play(move)
      return false unless @result == 'ongoing' && Arbiter.legal_moves(@position).include?(move)

      before = @position
      @position = Arbiter.after_move(before, move)
      @ply += 1
      # A position before a capture or a pawn move can never come back.
      @history.clear if @position.halfmove.zero?
      @history << @position.key
      @repetitions = @history.count(@position.key)
      judge(Arbiter.tests_change?(before, @position))
      true
    end

    # May the player to move claim a draw (the 50-move rule or threefold repetition)?
    def can_claim? = @result == 'ongoing' && (@position.halfmove >= 100 || @repetitions >= 3)

    # The result if the flag of White (white = true) or Black falls now, or that side resigns.
    def verdict(white, resigns: false)
      return @result if @result != 'ongoing'
      return resigns ? 'draw on resignation' : 'draw on time' if white ? @black_down_at : @white_down_at # it can never mate

      (white ? 'black wins ' : 'white wins ') + (resigns ? 'by resignation' : 'on time')
    end

    private

    # How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
    # a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
    # the game. changed: can the static tests say something new?
    def judge(changed)
      p = @position
      if Arbiter.no_legal_move?(p)
        @result = if !Arbiter.in_check?(p.board, p.white_to_move) then 'stalemate'
                  else p.white_to_move ? 'black checkmates' : 'white checkmates'
                  end
        return
      end
      move_rule = @fifty_moves ? 100 : 150
      repetition = @threefold ? 3 : 5
      # the positions before this one that need to occur only once more
      drawn = @history[0...-1].tally.select { |_, times| times >= repetition - 1 }.keys
      @white_down_at = @ply if @white_down_at.nil? && Arbiter.prove(p, false, move_rule, drawn, changed).proven
      @black_down_at = @ply if @black_down_at.nil? && Arbiter.prove(p, true, move_rule, drawn, changed).proven
      if p.halfmove >= move_rule
        @result = @fifty_moves ? '50-move rule' : '75-move rule'
      elsif @repetitions >= repetition
        @result = @threefold ? 'threefold repetition' : 'fivefold repetition'
      elsif @white_down_at && @black_down_at
        @result = 'dead position'
      end
    end
  end
end
