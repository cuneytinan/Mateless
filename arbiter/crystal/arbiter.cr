# Mateless's arbiter, in its simplest form.
#
# Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
# resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
# when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
# answers for one side of a position, "can it never be mated?", by three rungs, the cheapest first:
#
#   1. the material test   the other side has too little material to mate at all;
#   2. the lock detector   pawns, kings and bishops form a structure that no move can open (lock.cr);
#   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
#                          played in all, in a stalemate or in a position that a rung above proves.
#
# Sound, not complete: what it proves is certain. What it does not prove stays open: the search
# met a mate (then the side can be mated), or it reached its last ply or its budget (then the
# answer is unknown, and the side's opponent is taken to be able to mate).
#
# A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
# since every later position is reached from this one by legal moves. The game also counts
# repetitions and ends at the move rule and the repetition rule.
#
# Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, each
# static test asked only after a move that can change its answer. This version leaves all of that
# out. The answers are the same, and so are the numbers of moves the search plays.
#
# Squares: a1 = 0, b1 = 1, ..., h8 = 63.
require "./lock"

module Arbiter
  extend self

  # The FEN letter of the man on each square, '.' when empty.
  alias Board = StaticArray(Char, 64)

  record Position,
    board : Board,
    white_to_move : Bool,
    rooks : StaticArray(Int32?, 4), # the rooks that may still castle: White's king side and queen side, then Black's
    en_passant : Int32?,            # the en passant square, only while a legal capture onto it exists
    halfmove : Int32                # plies since the last capture or pawn move

  record Move,
    from : Int32,
    to : Int32,             # castling is the king's move onto its own rook
    promotion : Char? = nil # 'q', 'r', 'b' or 'n'

  # What a proof rests on, or why there is none.
  enum Reason
    Material # proven: by the material test,
    Lock     # the lock detector,
    Domino   # or the Domino search
    Mate     # not proven: the search met a mate,
    Horizon  # its last ply,
    Budget   # or ran out of nodes
  end

  record Proof,
    proven : Bool, # the side can never be mated
    reason : Reason,
    nodes : Int32 # the moves the search played

  # Why a FEN is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces, promo, captures or checks.

  class Refused < Exception
  end

  DOMINO_PLIES =  3
  DOMINO_NODES = 10

  KNIGHT_STEPS = [{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}]
  ROOK_STEPS   = [{1, 0}, {0, 1}, {-1, 0}, {0, -1}]
  BISHOP_STEPS = [{1, 1}, {-1, 1}, {-1, -1}, {1, -1}]
  KING_STEPS   = ROOK_STEPS + BISHOP_STEPS

  # The steps of a piece; a rook, a bishop and a queen repeat theirs.
  private def steps(kind : Char)
    case kind
    when 'n' then KNIGHT_STEPS
    when 'r' then ROOK_STEPS
    when 'b' then BISHOP_STEPS
    else          KING_STEPS
    end
  end

  # ---- The board ----

  private def own?(man : Char, white : Bool) : Bool
    white ? man.ascii_uppercase? : man.ascii_lowercase?
  end

  private def man_of(kind : Char, white : Bool) : Char # White's 'n' is 'N'
    white ? kind.upcase : kind
  end

  # The man on a file and rank: '.' when the square is empty, ' ' off the board.
  private def at(board : Board, file : Int32, rank : Int32) : Char
    0 <= file < 8 && 0 <= rank < 8 ? board[8 * rank + file] : ' '
  end

  # The men on dark squares only; a1 is dark.
  private def count_on_dark(board : Board, man : Char) : Int32
    (0...64).count { |sq| board[sq] == man && (sq % 8 + sq // 8).even? }
  end

  # Does a man of White (by_white = true) or Black attack the square?
  private def attacked?(board : Board, sq : Int32, by_white : Bool) : Bool
    rank, file = sq.divmod(8)
    behind = by_white ? rank - 1 : rank + 1 # a white pawn attacks from one rank below
    pawn = man_of('p', by_white)
    return true if at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn
    return true if KNIGHT_STEPS.any? { |df, dr| at(board, file + df, rank + dr) == man_of('n', by_white) }
    KING_STEPS.each do |df, dr|
      f, r = file + df, rank + dr
      return true if at(board, f, r) == man_of('k', by_white)
      while at(board, f, r) == '.'
        f += df
        r += dr
      end
      man = at(board, f, r)
      return true if man == man_of('q', by_white) || man == man_of(df != 0 && dr != 0 ? 'b' : 'r', by_white)
    end
    false
  end

  # :nodoc:
  def in_check?(board : Board, white : Bool) : Bool
    attacked?(board, board.index!(man_of('k', white)), !white)
  end

  # ---- Moves ----

  # The squares the man on `from` may move to, before asking whether its king is then in check, from
  # a1 to h8.
  private def targets(p : Position, from : Int32) : Array(Int32)
    board, white = p.board, p.white_to_move
    rank, file = from.divmod(8)
    kind = board[from].downcase
    squares = [] of Int32
    if kind == 'p'
      up = white ? 1 : -1
      if at(board, file, rank + up) == '.'
        squares << from + 8 * up
        squares << from + 16 * up if rank == (white ? 1 : 6) && at(board, file, rank + 2 * up) == '.'
      end
      {-1, 1}.each do |df|
        man, to = at(board, file + df, rank + up), from + 8 * up + df
        squares << to if own?(man, !white) || (man == '.' && to == p.en_passant)
      end
    else
      steps(kind).each do |df, dr|
        f, r = file + df, rank + dr
        while !kind.in?('n', 'k') && at(board, f, r) == '.'
          squares << 8 * r + f
          f += df
          r += dr
        end
        man = at(board, f, r)
        squares << 8 * r + f if man == '.' || own?(man, !white)
      end
      p.rooks.each_with_index { |rook, i| squares << rook if rook && kind == 'k' && (i < 2) == white }
    end
    squares.sort!
  end

  private def castling?(p : Position, m : Move) : Bool
    p.board[m.from].downcase == 'k' && own?(p.board[m.to], p.white_to_move)
  end

  # The board after a move.
  private def move_men(p : Position, m : Move) : Board
    board = p.board
    man = board[m.from]
    first = m.from - m.from % 8
    if castling?(p, m)
      rook, king_side = board[m.to], m.to > m.from
      board[m.from] = board[m.to] = '.'
      board[first + (king_side ? 6 : 2)] = man
      board[first + (king_side ? 5 : 3)] = rook
      return board
    end
    if man.downcase == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.'
      board[first + m.to % 8] = '.' # the pawn taken en passant
    end
    promotion = m.promotion
    board[m.from] = '.'
    board[m.to] = promotion ? man_of(promotion, p.white_to_move) : man
    board
  end

  # May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
  # else may stand, and the king may not start, pass or land on an attacked square.
  private def may_castle?(p : Position, king : Int32, rook : Int32) : Bool
    first = king - king % 8
    king_to, rook_to = rook > king ? {first + 6, first + 5} : {first + 2, first + 3}
    king_path = Math.min(king, king_to)..Math.max(king, king_to)
    rook_path = Math.min(rook, rook_to)..Math.max(rook, rook_to)
    (first..first + 7).each do |sq|
      on_a_path = king_path.includes?(sq) || rook_path.includes?(sq)
      return false if on_a_path && p.board[sq] != '.' && sq != king && sq != rook
      return false if king_path.includes?(sq) && attacked?(p.board, sq, !p.white_to_move)
    end
    true
  end

  private def legal?(p : Position, m : Move) : Bool
    return false if castling?(p, m) && !may_castle?(p, m.from, m.to)
    !in_check?(move_men(p, m), p.white_to_move)
  end

  # The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
  def legal_moves(p : Position) : Array(Move)
    moves = [] of Move
    64.times do |from|
      next unless own?(p.board[from], p.white_to_move)
      targets(p, from).each do |to|
        next unless legal?(p, Move.new(from, to))
        if p.board[from].downcase == 'p' && !to.in?(8..55)
          "qrbn".each_char { |promotion| moves << Move.new(from, to, promotion) }
        else
          moves << Move.new(from, to)
        end
      end
    end
    moves
  end

  # Can the side to move legally capture onto the en passant square?
  private def can_capture_en_passant?(p : Position, square : Int32) : Bool
    file, rank = square % 8, p.white_to_move ? 4 : 3 # the rank its pawns capture from
    {-1, 1}.any? do |df|
      at(p.board, file + df, rank) == man_of('p', p.white_to_move) && legal?(p, Move.new(8 * rank + file + df, square))
    end
  end

  # The position after a legal move.
  def after_move(p : Position, m : Move) : Position
    kind = p.board[m.from].downcase
    capture = p.board[m.to] != '.' && !castling?(p, m)
    # A castling right goes when its king moves, or its rook moves or is taken.
    rooks = p.rooks.map_with_index do |rook, i|
      king_moved = kind == 'k' && (i < 2) == p.white_to_move
      king_moved || rook == m.from || rook == m.to ? nil : rook
    end
    q = Position.new(move_men(p, m), !p.white_to_move, rooks, nil, kind == 'p' || capture ? 0 : p.halfmove + 1)
    passed = (m.from + m.to) // 2
    two_squares = kind == 'p' && (m.to - m.from).abs == 16
    two_squares && can_capture_en_passant?(q, passed) ? q.copy_with(en_passant: passed) : q
  end

  # The number of lines of `depth` legal moves.
  def perft(p : Position, depth : Int32) : Int64
    return 1_i64 if depth == 0
    moves = legal_moves(p)
    return moves.size.to_i64 if depth == 1
    moves.sum { |m| perft(after_move(p, m), depth - 1) }
  end

  # ---- Reading a FEN ----

  private def refuse(why : String) : NoReturn
    raise Refused.new(why)
  end

  # A field that must be a number or "-": its value (at most 9999), 0 for "-".
  private def number(field : String) : Int32
    return 0 if field == "-"
    refuse "syntax" unless field.each_char.all?(&.ascii_number?)
    field.each_char.reduce(0) { |n, digit| Math.min(10 * n + digit.to_i, 9999) }
  end

  # The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
  # rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
  # stands on another file than the rights before it have given: both colours start alike.
  private def read_castling(field : String, board : Board) : StaticArray(Int32?, 4)
    rooks = StaticArray(Int32?, 4).new(nil)
    king_file = nil
    rook_files = [nil, nil] of Int32? # king side, queen side
    field.delete('-').each_char do |c|
      letter, white = c.downcase, c.ascii_uppercase?
      first = white ? 0 : 56
      row = board.to_a[first, 8]
      rook = man_of('r', white)
      king = row.index(man_of('k', white))
      next unless king
      file = case letter
             when 'k' then row.rindex(rook)
             when 'q' then row.index(rook)
             else          letter - 'a'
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

  private def count_men(board : Board, white : Bool) : Int32
    board.count { |man| own?(man, white) }
  end

  # Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
  # missing pawns could have become (a bishop never changes colour); or pawns off their files by more
  # captures than the other side has lost men.
  private def check_material(board : Board) : Nil
    {true, false}.each do |white|
      pawns, queens, rooks, knights, bishops = {'p', 'q', 'r', 'n', 'b'}.map { |kind| board.count(man_of(kind, white)) }
      dark = count_on_dark(board, man_of('b', white))
      beyond = {queens - 1, rooks - 2, knights - 2, dark - 1, bishops - dark - 1}
      refuse "pawns" if pawns > 8
      refuse "pieces" if count_men(board, white) > 16
      refuse "promo" if beyond.sum { |n| Math.max(0, n) } > 8 - pawns
    end
    {true, false}.each do |white|
      # fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
      # h-file, from the first j starting files, one pawn from each.
      fewest = [0] * 9
      8.times do |file|
        (1..6).each do |rank|
          next if at(board, file, rank) != man_of('p', white)
          following = [99]
          (1..8).each { |j| following << Math.min(following[j - 1], fewest[j - 1] + (file - (j - 1)).abs) }
          fewest = following
        end
      end
      refuse "captures" if fewest[8] > 16 - count_men(board, !white)
    end
  end

  # With these men put on the board, is the king of White (white = true) or Black out of check?
  private def safe_with?(board : Board, white : Bool, *puts : {Int32, Char}) : Bool
    puts.each { |square, man| board[square] = man } # the board is a copy: static arrays are values
    !in_check?(board, white)
  end

  # Did the check on the side to move come from a last move? True when some move of the other side,
  # the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
  # advance it records; with quiet, only moves that leave the halfmove clock running.
  private def check_explained?(p : Position, en_passant : Int32? = nil, quiet = false) : Bool
    b, white, mover = p.board, p.white_to_move, !p.white_to_move
    pawn, up = man_of('p', mover), mover ? 8 : -8 # the way the mover's pawns go
    return safe_with?(b, white, {en_passant - up, pawn}, {en_passant + up, '.'}) if en_passant
    men = count_men(b, white)
    # What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    # passant, and a pawn that promoted: each only if a man or a pawn is missing.
    taken = men < 16 && !quiet ? man_of('n', white) : '.'
    passant = men < 16 && b.count(man_of('p', white)) < 8
    promoted = b.count(pawn) < 8
    64.times do |to|
      man = b[to]
      next unless own?(man, mover)
      kind = man.downcase
      rank, file = to.divmod(8)
      behind = to - up
      height = mover ? rank : 7 - rank # the rank, counted from the mover's side
      promotion = promoted && kind != 'k' && height == 7
      if !quiet && (kind == 'p' ? height >= 2 : promotion)
        # a pawn's advance, or its capture (promoting on the last rank)
        return true if b[behind] == '.' && safe_with?(b, white, {behind, pawn}, {to, '.'})
        return true if kind == 'p' && height == 3 && b[behind] == '.' && b[behind - up] == '.' &&
                       safe_with?(b, white, {behind - up, pawn}, {to, '.'})
        {-1, 1}.each do |df|
          next if at(b, file + df, behind // 8) != '.'
          return true if taken != '.' && safe_with?(b, white, {behind + df, pawn}, {to, taken})
          return true if kind == 'p' && passant && height == 5 && b[behind] == '.' &&
                         safe_with?(b, white, {behind + df, pawn}, {to, '.'}, {behind, man_of('p', white)})
        end
      end
      next if kind == 'p'
      steps(kind).each do |df, dr| # a piece's move
        f, r = file + df, rank + dr
        while at(b, f, r) == '.'
          return true if safe_with?(b, white, {8 * r + f, man}, {to, taken})
          break if kind.in?('n', 'k')
          f += df
          r += dr
        end
      end
      next unless kind == 'k' && height == 0 && file.in?(2, 6) # castling, from any files
      rook, first = file == 6 ? to - 1 : to + 1, 8 * rank
      next if b[rook] != man_of('r', mover)
      (1..6).each do |kf|
        (file == 6 ? (kf + 1..7) : (0..kf - 1)).each do |rf|
          next unless {first + kf, first + rf}.all? { |sq| b[sq] == '.' || sq == to || sq == rook }
          return true if safe_with?(b, white, {to, '.'}, {rook, '.'}, {first + kf, man}, {first + rf, b[rook]})
        end
      end
    end
    false
  end

  # Reads a FEN. Raises Refused, whose message says why: syntax, kings, pawnrank, oppcheck, pawns,
  # pieces, promo, captures or checks (the last five only when strict).
  def read_fen(fen : String, strict = true) : Position
    # the fields; those after the side to move may be missing
    fields = fen.split + ["-"] * 4
    refuse "syntax" if fields.size < 6
    side, castling, ep = fields[1], fields[2], fields[3]

    # the board
    board = Board.new('.')
    rank, file = 7, 0
    fields[0].each_char do |c|
      case c
      when '/'
        refuse "syntax" if file != 8 || rank == 0
        rank -= 1
        file = 0
      when '1'..'8'
        file += c.to_i
      when 'p', 'n', 'b', 'r', 'q', 'k', 'P', 'N', 'B', 'R', 'Q', 'K'
        refuse "syntax" if file > 7
        board[8 * rank + file] = c
        file += 1
      else
        refuse "syntax"
      end
    end
    refuse "syntax" if file != 8 || rank != 0

    # the other fields
    refuse "syntax" unless side.in?("w", "b")
    right = ->(c : Char) { c.in?('A'..'H') || c.in?('a'..'h') || c.in?('K', 'Q', 'k', 'q') }
    refuse "syntax" unless castling == "-" || castling.each_char.all?(&right)
    refuse "syntax" unless ep == "-" || (ep.size == 2 && ep[0].in?('a'..'h') && ep[1].in?('1'..'8'))
    halfmove = number(fields[4])
    number(fields[5])
    refuse "kings" if board.count('K') != 1 || board.count('k') != 1
    refuse "pawnrank" if (0..7).any? { |f| board[f].downcase == 'p' || board[56 + f].downcase == 'p' }
    white = side == "w"

    # The en passant square stands only behind a pawn that has just advanced two squares.
    square = nil
    if ep != "-" && ep[1] == (white ? '6' : '3') && halfmove == 0
      up, s = white ? 8 : -8, 8 * (ep[1] - '1') + (ep[0] - 'a')
      square = s if board[s] == '.' && board[s + up] == '.' && board[s - up] == man_of('p', !white)
    end

    p = Position.new(board, white, read_castling(castling, board), nil, halfmove)
    refuse "oppcheck" if in_check?(board, !white)
    if strict
      check_material(board)
      square = nil if square && !check_explained?(p, en_passant: square)
      if square.nil? && in_check?(board, white) && !(halfmove > 0 && check_explained?(p, quiet: true))
        refuse "checks" unless check_explained?(p)
        halfmove = 0 # only a capture or a pawn move gives this check: the clock starts again
      end
    end
    square = nil if square && !can_capture_en_passant?(p, square)
    p.copy_with(en_passant: square, halfmove: halfmove)
  end

  # ---- The three rungs ----

  # 1. The material test: has the side that would mate too little material to mate at all?
  private def material_test(p : Position, white : Bool) : Bool
    b = p.board
    queens, rooks, knights, bishops, pawns = {'q', 'r', 'n', 'b', 'p'}.map { |kind| b.count(man_of(kind, !white)) }
    return false if queens + rooks > 0
    return pawns == 0 if knights + bishops == 0 # a king, or a king and pawns
    return false if b.count('P') + b.count('p') > 0
    own_rooks, own_knights, own_bishops = {'r', 'n', 'b'}.map { |kind| b.count(man_of(kind, white)) }
    if knights > 0 # one knight: the king must have a bishop, a knight or a rook of its own in its way
      return knights == 1 && bishops == 0 && own_knights + own_bishops + own_rooks == 0
    end
    # bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    dark, own_dark = count_on_dark(b, man_of('b', !white)), count_on_dark(b, man_of('b', white))
    return false if 0 < dark < bishops
    own_knights == 0 && (dark > 0 ? own_bishops - own_dark : own_dark) == 0
  end

  # 2. The lock detector (lock.cr), on this position.
  private def lock_test(p : Position, white : Bool) : Bool
    set = ->(men : String) do
      p.board.each_with_index.sum(0_u64) { |man, sq| men.includes?(man) ? 1_u64 << sq : 0_u64 }
    end
    pieces = Lock::Pieces.new(set.call("P"), set.call("p"), set.call("K"), set.call("k"), set.call("B"), set.call("b"),
      set.call("NRQnrq"), !p.en_passant.nil?)
    Lock.cannot_be_mated(pieces, white)
  end

  # 3. The Domino search, named for the chains of forced moves it mostly follows. It remembers no
  # position: within 3 plies two lines can only meet at the last one.
  private class Search
    getter white : Bool              # the side asked about
    property nodes = 0               # the moves played so far
    property reason = Reason::Domino # why it fails, once it does

    def initialize(@white)
    end

    def fails(@reason) : Bool
      false
    end
  end

  # Does every line from this position end without a mate, within `depth` plies?
  private def domino?(s : Search, p : Position, depth : Int32) : Bool
    moves = legal_moves(p)
    if moves.empty? # a mate of the side asked about; if not, a stalemate or a mate of the other side
      return !in_check?(p.board, s.white) || s.fails(Reason::Mate)
    end
    return s.fails(Reason::Horizon) if depth == 0
    moves.each do |m|
      return s.fails(Reason::Budget) if s.nodes == DOMINO_NODES
      s.nodes += 1
      q = after_move(p, m)
      next if material_test(q, s.white) || lock_test(q, s.white)
      return false unless domino?(s, q, depth - 1)
    end
    true
  end

  # Can White (white = true) or Black never be mated, whatever legal moves are played?
  def cannot_be_mated(p : Position, white : Bool) : Proof
    return Proof.new(true, Reason::Material, 0) if material_test(p, white)
    return Proof.new(true, Reason::Lock, 0) if lock_test(p, white)
    search = Search.new(white)
    proven = domino?(search, p, DOMINO_PLIES)
    Proof.new(proven, search.reason, search.nodes)
  end

  # ---- A game ----

  # A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
  # fifty_moves; and at fivefold repetition, or at threefold with threefold.
  class Game
    getter position : Position
    getter result = "ongoing"           # until the game ends
    getter ply = 0                      # plies played
    getter repetitions = 1              # how many times the position has occurred
    getter white_down_at : Int32? = nil # the ply at which each side was proven unable to mate
    getter black_down_at : Int32? = nil
    @history : Array(Position) # the positions since the last capture or pawn move, their clocks left out

    def initialize(@position, @fifty_moves = false, @threefold = false)
      @history = [@position.copy_with(halfmove: 0)]
      judge
    end

    # Plays a move and brings the result up to date; false when it is not legal or the game is over.
    def play(move : Move) : Bool
      return false unless @result == "ongoing" && Arbiter.legal_moves(@position).includes?(move)
      @position = Arbiter.after_move(@position, move)
      @ply += 1
      # A position before a capture or a pawn move can never come back.
      @history.clear if @position.halfmove == 0
      now = @position.copy_with(halfmove: 0)
      @history << now
      @repetitions = @history.count(now)
      judge
      true
    end

    # How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
    # a dead position. Each side not yet proven unable to mate is asked about again.
    private def judge : Nil
      p = @position
      if Arbiter.legal_moves(p).empty?
        @result = if !Arbiter.in_check?(p.board, p.white_to_move)
                    "stalemate"
                  else
                    p.white_to_move ? "black checkmates" : "white checkmates"
                  end
        return
      end
      @white_down_at = @ply if @white_down_at.nil? && Arbiter.cannot_be_mated(p, false).proven
      @black_down_at = @ply if @black_down_at.nil? && Arbiter.cannot_be_mated(p, true).proven
      if p.halfmove >= (@fifty_moves ? 100 : 150)
        @result = @fifty_moves ? "50-move rule" : "75-move rule"
      elsif @repetitions >= (@threefold ? 3 : 5)
        @result = @threefold ? "threefold repetition" : "fivefold repetition"
      elsif @white_down_at && @black_down_at
        @result = "dead position"
      end
    end

    # May the player to move claim a draw (the 50-move rule or threefold repetition)?
    def can_claim? : Bool
      @result == "ongoing" && (@position.halfmove >= 100 || @repetitions >= 3)
    end

    # The result if the flag of White (white = true) or Black falls now, or that side resigns.
    def verdict(white : Bool, resigns = false) : String
      return @result if @result != "ongoing"
      if white ? @black_down_at : @white_down_at # the opponent can never mate
        return resigns ? "draw on resignation" : "draw on time"
      end
      (white ? "black wins " : "white wins ") + (resigns ? "by resignation" : "on time")
    end
  end
end
