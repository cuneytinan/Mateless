defmodule Arbiter do
  @moduledoc """
  Mateless's arbiter, in its simplest form.

  Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
  resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
  when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
  answers for one side of a position, "can it never be mated?", by three rungs, the cheapest first:

    1. the material test   the other side has too little material to mate at all;
    2. the lock detector   pawns, kings and bishops form a structure that no move can open (lock.ex);
    3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                           played in all, in a stalemate or in a position that a rung above proves.

  Sound, not complete: what it proves is certain. What it does not prove stays open: the search
  met a mate (then the side can be mated), or it reached its last ply or its budget (then the
  answer is unknown, and the side's opponent is taken to be able to mate).

  A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
  since every later position is reached from this one by legal moves. The game also counts
  repetitions and ends at the move rule and the repetition rule.

  Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, each
  static test asked only after a move that can change its answer. This version leaves all of that
  out. The answers are the same, and so are the numbers of moves the search plays.

  Squares: a1 = 0, b1 = 1, ..., h8 = 63.
  """

  defmodule Position do
    @moduledoc """
    A position. `board` is a tuple of 64 characters, the FEN letter of the man on each square, `?.`
    when empty; `rooks` the four rooks that may still castle (White's king side and queen side, then
    Black's), a square or nil; `en_passant` the en passant square, only while a legal capture onto it
    exists; `halfmove` the plies since the last capture or pawn move.
    """
    defstruct [:board, :white_to_move, :rooks, :en_passant, :halfmove]
  end

  defmodule Game do
    @moduledoc """
    A game. `result` is "ongoing" until it ends; `repetitions` is how many times the position has
    occurred; `white_down_at` and `black_down_at` are the plies at which each side was proven unable
    to mate, or nil; `history` holds the positions since the last capture or pawn move, their clocks
    left out.
    """
    defstruct [
      :position,
      :fifty_moves,
      :threefold,
      :history,
      :white_down_at,
      :black_down_at,
      result: "ongoing",
      ply: 0,
      repetitions: 1
    ]
  end

  import Bitwise, only: [<<<: 2]

  @domino_plies 3
  @domino_nodes 10

  @knight_steps [{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}]
  @rook_steps [{1, 0}, {0, 1}, {-1, 0}, {0, -1}]
  @bishop_steps [{1, 1}, {-1, 1}, {-1, -1}, {1, -1}]
  @king_steps @rook_steps ++ @bishop_steps

  # a rook, a bishop and a queen repeat theirs
  defp steps(?n), do: @knight_steps
  defp steps(?r), do: @rook_steps
  defp steps(?b), do: @bishop_steps
  defp steps(_), do: @king_steps

  # ---- The board ----

  defp own?(man, true), do: man in ?A..?Z
  defp own?(man, false), do: man in ?a..?z

  # ?N and ?n are both ?n
  defp kind_of(man) when man in ?A..?Z, do: man + 32
  defp kind_of(man), do: man

  # White's ?n is ?N
  defp man_of(kind, true), do: kind - 32
  defp man_of(kind, false), do: kind

  # The man on a file and rank: ?. when the square is empty, ?\s off the board.
  defp at(board, file, rank) when file in 0..7 and rank in 0..7, do: elem(board, 8 * rank + file)
  defp at(_board, _file, _rank), do: ?\s

  # The board with these men put on it, in turn.
  defp put(board, men), do: Enum.reduce(men, board, fn {sq, man}, b -> put_elem(b, sq, man) end)

  defp count(board, man), do: Enum.count(0..63, &(elem(board, &1) == man))

  # The men on dark squares only; a1 is dark.
  defp count_on_dark(board, man) do
    Enum.count(0..63, &(elem(board, &1) == man and rem(rem(&1, 8) + div(&1, 8), 2) == 0))
  end

  # Does a man of White (by_white = true) or Black attack the square?
  defp attacked?(board, sq, by_white) do
    {file, rank} = {rem(sq, 8), div(sq, 8)}
    # a white pawn attacks from one rank below
    behind = if by_white, do: rank - 1, else: rank + 1
    {pawn, knight, king} = {man_of(?p, by_white), man_of(?n, by_white), man_of(?k, by_white)}
    {queen, rook, bishop} = {man_of(?q, by_white), man_of(?r, by_white), man_of(?b, by_white)}

    at(board, file - 1, behind) == pawn or at(board, file + 1, behind) == pawn or
      Enum.any?(@knight_steps, fn {df, dr} -> at(board, file + df, rank + dr) == knight end) or
      Enum.any?(@king_steps, fn {df, dr} -> at(board, file + df, rank + dr) == king end) or
      Enum.any?(@king_steps, fn {df, dr} ->
        man = first_man(board, file + df, rank + dr, {df, dr})
        man == queen or man == if(df != 0 and dr != 0, do: bishop, else: rook)
      end)
  end

  # The first man from a square on, step by step.
  defp first_man(board, file, rank, {df, dr}) do
    case at(board, file, rank) do
      ?. -> first_man(board, file + df, rank + dr, {df, dr})
      man -> man
    end
  end

  defp in_check?(board, white) do
    king = man_of(?k, white)
    attacked?(board, Enum.find(0..63, &(elem(board, &1) == king)), not white)
  end

  # ---- Moves ----

  # The squares the man on `from` may move to, before asking whether its king is then in check, from
  # a1 to h8.
  defp targets(p, from) do
    kind = kind_of(elem(p.board, from))

    reached =
      case kind do
        ?p -> pawn_targets(p, from)
        ?k -> piece_targets(p, from, kind) ++ castling_rooks(p)
        _ -> piece_targets(p, from, kind)
      end

    Enum.sort(reached)
  end

  defp pawn_targets(p, from) do
    {file, rank} = {rem(from, 8), div(from, 8)}
    {up, start} = if p.white_to_move, do: {1, 1}, else: {-1, 6}
    one = at(p.board, file, rank + up) == ?.
    two = one and rank == start and at(p.board, file, rank + 2 * up) == ?.

    captures =
      for df <- [-1, 1],
          man = at(p.board, file + df, rank + up),
          to = from + 8 * up + df,
          own?(man, not p.white_to_move) or (man == ?. and to == p.en_passant),
          do: to

    if(one, do: [from + 8 * up], else: []) ++ if(two, do: [from + 16 * up], else: []) ++ captures
  end

  defp piece_targets(p, from, kind) do
    Enum.flat_map(steps(kind), fn {df, dr} ->
      slide(p, kind, rem(from, 8) + df, div(from, 8) + dr, {df, dr})
    end)
  end

  defp slide(p, kind, file, rank, {df, dr}) do
    man = at(p.board, file, rank)

    cond do
      man == ?. and kind in [?n, ?k] -> [8 * rank + file]
      man == ?. -> [8 * rank + file | slide(p, kind, file + df, rank + dr, {df, dr})]
      own?(man, not p.white_to_move) -> [8 * rank + file]
      true -> []
    end
  end

  defp castling_rooks(p) do
    p.rooks |> Enum.slice(if(p.white_to_move, do: 0, else: 2), 2) |> Enum.reject(&is_nil/1)
  end

  defp castling?(p, {from, to, _}) do
    kind_of(elem(p.board, from)) == ?k and own?(elem(p.board, to), p.white_to_move)
  end

  # The squares the king and the rook reach by castling.
  defp castled(king, rook) do
    first = king - rem(king, 8)
    if rook > king, do: {first + 6, first + 5}, else: {first + 2, first + 3}
  end

  # The board after a move.
  defp move_men(p, {from, to, promotion} = move) do
    {man, taken} = {elem(p.board, from), elem(p.board, to)}

    cond do
      castling?(p, move) ->
        {king_to, rook_to} = castled(from, to)
        put(p.board, [{from, ?.}, {to, ?.}, {king_to, man}, {rook_to, taken}])

      promotion != nil ->
        put(p.board, [{from, ?.}, {to, man_of(promotion, p.white_to_move)}])

      kind_of(man) == ?p and rem(from, 8) != rem(to, 8) and taken == ?. ->
        # en passant: the pawn taken stands beside
        put(p.board, [{from - rem(from, 8) + rem(to, 8), ?.}, {from, ?.}, {to, man}])

      true ->
        put(p.board, [{from, ?.}, {to, man}])
    end
  end

  # May the king castle with the rook? Between the squares the two leave and reach nothing else may
  # stand, and the king may not start, pass or land on an attacked square.
  defp may_castle?(p, king, rook) do
    {king_to, rook_to} = castled(king, rook)
    king_path = min(king, king_to)..max(king, king_to)
    rook_path = min(rook, rook_to)..max(rook, rook_to)
    free? = &(elem(p.board, &1) == ?. or &1 == king or &1 == rook)

    Enum.all?(king_path, free?) and Enum.all?(rook_path, free?) and
      not Enum.any?(king_path, &attacked?(p.board, &1, not p.white_to_move))
  end

  defp legal?(p, {from, to, _} = move) do
    (not castling?(p, move) or may_castle?(p, from, to)) and
      not in_check?(move_men(p, move), p.white_to_move)
  end

  @doc """
  The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. A move
  is `{from, to, promotion}`: `?q`, `?r`, `?b`, `?n` or nil; castling is the king's move onto its
  own rook.
  """
  def legal_moves(%Position{} = p) do
    for from <- 0..63,
        man = elem(p.board, from),
        own?(man, p.white_to_move),
        to <- targets(p, from),
        legal?(p, {from, to, nil}),
        promotion <- if(kind_of(man) == ?p and to not in 8..55, do: ~c"qrbn", else: [nil]),
        do: {from, to, promotion}
  end

  # Can the side to move legally capture onto the en passant square?
  defp can_capture_en_passant?(p, square) do
    # the rank its pawns capture from
    {file, rank} = {rem(square, 8), if(p.white_to_move, do: 4, else: 3)}

    Enum.any?([file - 1, file + 1], fn f ->
      at(p.board, f, rank) == man_of(?p, p.white_to_move) and
        legal?(p, {8 * rank + f, square, nil})
    end)
  end

  @doc "The position after a legal move."
  def after_move(%Position{} = p, {from, to, _} = move) do
    kind = kind_of(elem(p.board, from))
    capture = elem(p.board, to) != ?. and not castling?(p, move)

    # A castling right goes when its king moves, or its rook moves or is taken.
    rooks =
      for {rook, i} <- Enum.with_index(p.rooks) do
        king_moved = kind == ?k and i < 2 == p.white_to_move
        if king_moved or rook in [from, to], do: nil, else: rook
      end

    q = %Position{
      board: move_men(p, move),
      white_to_move: not p.white_to_move,
      rooks: rooks,
      halfmove: if(kind == ?p or capture, do: 0, else: p.halfmove + 1)
    }

    passed = div(from + to, 2)
    two_squares = kind == ?p and abs(to - from) == 16
    if two_squares and can_capture_en_passant?(q, passed), do: %{q | en_passant: passed}, else: q
  end

  @doc "The number of lines of `depth` legal moves."
  def perft(_p, 0), do: 1
  def perft(p, 1), do: length(legal_moves(p))

  def perft(p, depth),
    do: Enum.sum(for m <- legal_moves(p), do: perft(after_move(p, m), depth - 1))

  # ---- Reading a FEN ----

  @doc """
  Reads a FEN: `{:ok, position}`, or `{:error, reason}` when it is refused: syntax, kings, pawnrank,
  oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict).
  """
  def read_fen(fen, opts \\ []) do
    {:ok, read(fen, Keyword.get(opts, :strict, true))}
  catch
    {:refused, reason} -> {:error, reason}
  end

  defp refuse_if(true, reason), do: throw({:refused, reason})
  defp refuse_if(false, _reason), do: :ok

  defp read(fen, strict) do
    # the fields; those after the side to move may be missing
    fields = for field <- :re.split(fen, "[\\t-\\r ]+", return: :list), field != [], do: field
    fields = fields ++ List.duplicate(~c"-", 4)
    refuse_if(length(fields) < 6, "syntax")
    [placement, side, castling, ep, clock, full_moves | _] = fields
    board = read_board(placement)

    # the other fields
    refuse_if(side not in [~c"w", ~c"b"], "syntax")
    is_right = &(&1 in ?A..?H or &1 in ?a..?h or &1 in ~c"KQkq")
    refuse_if(castling != ~c"-" and not Enum.all?(castling, is_right), "syntax")
    ep_square = read_square(ep)
    halfmove = number(clock)
    number(full_moves)
    refuse_if(count(board, ?K) != 1 or count(board, ?k) != 1, "kings")
    refuse_if(Enum.any?(Enum.concat(0..7, 56..63), &(kind_of(elem(board, &1)) == ?p)), "pawnrank")
    white = side == ~c"w"

    p = %Position{
      board: board,
      white_to_move: white,
      rooks: read_castling(castling, board),
      halfmove: halfmove
    }

    refuse_if(in_check?(board, not white), "oppcheck")
    square = if just_passed?(p, ep_square), do: ep_square
    {square, halfmove} = if strict, do: check_strictly(p, square), else: {square, halfmove}
    square = if square != nil and can_capture_en_passant?(p, square), do: square
    %{p | en_passant: square, halfmove: halfmove}
  end

  # The en passant square stands only behind a pawn that has just advanced two squares.
  defp just_passed?(_p, nil), do: false

  defp just_passed?(p, square) do
    {rank, up} = if p.white_to_move, do: {5, 8}, else: {2, -8}

    div(square, 8) == rank and p.halfmove == 0 and elem(p.board, square) == ?. and
      elem(p.board, square + up) == ?. and
      elem(p.board, square - up) == man_of(?p, not p.white_to_move)
  end

  # Refuses what no game can reach. The en passant square and the halfmove clock, corrected.
  defp check_strictly(p, square) do
    check_material(p.board)

    cond do
      square != nil and check_explained?(p, square) -> {square, p.halfmove}
      not in_check?(p.board, p.white_to_move) -> {nil, p.halfmove}
      p.halfmove > 0 and check_explained?(p, :quiet) -> {nil, p.halfmove}
      # only a capture or a pawn move gives this check: the clock starts again
      check_explained?(p, :any) -> {nil, 0}
      true -> throw({:refused, "checks"})
    end
  end

  # A field that must be a number or "-": its value (at most 9999), 0 for "-".
  defp number(~c"-"), do: 0

  defp number(field) do
    refuse_if(not Enum.all?(field, &(&1 in ?0..?9)), "syntax")
    Enum.reduce(field, 0, &min(10 * &2 + &1 - ?0, 9999))
  end

  defp read_square(~c"-"), do: nil

  defp read_square([file, rank]) when file in ?a..?h and rank in ?1..?8,
    do: 8 * (rank - ?1) + file - ?a

  defp read_square(_), do: throw({:refused, "syntax"})

  # The board of a FEN's first field.
  defp read_board(field) do
    {rank, file, board} =
      Enum.reduce(field, {7, 0, Tuple.duplicate(?., 64)}, fn
        ?/, {rank, 8, board} when rank > 0 ->
          {rank - 1, 0, board}

        c, {rank, file, board} when c in ?1..?8 ->
          {rank, file + c - ?0, board}

        c, {rank, file, board} when c in ~c"pnbrqkPNBRQK" and file < 8 ->
          {rank, file + 1, put_elem(board, 8 * rank + file, c)}

        _, _ ->
          throw({:refused, "syntax"})
      end)

    refuse_if({rank, file} != {0, 8}, "syntax")
    board
  end

  # The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
  # rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
  # stands on another file than the rights before it have given: both colours start alike.
  defp read_castling(field, board) do
    # known: the king's file (:king), the rooks' files by side (0: king side, 1: queen side)
    {_known, rooks} =
      Enum.reduce(field -- ~c"-", {%{}, [nil, nil, nil, nil]}, fn c, {known, rooks} ->
        {letter, white} = {kind_of(c), own?(c, true)}
        first = if white, do: 0, else: 56
        king = Enum.find(0..7, &(elem(board, first + &1) == man_of(?k, white)))
        rook_files = Enum.filter(0..7, &(elem(board, first + &1) == man_of(?r, white)))

        file =
          case letter do
            ?k -> List.last(rook_files)
            ?q -> List.first(rook_files)
            _ -> Enum.find(rook_files, &(&1 == letter - ?a))
          end

        side = if king != nil and file != nil and file > king, do: 0, else: 1
        wrong_side = (letter == ?k and side == 1) or (letter == ?q and side == 0)
        agrees = Map.get(known, :king, king) == king and Map.get(known, side, file) == file

        if king == nil or file == nil or wrong_side or not agrees do
          {known, rooks}
        else
          right = if white, do: side, else: 2 + side

          {Map.merge(known, %{:king => king, side => file}),
           List.replace_at(rooks, right, first + file)}
        end
      end)

    rooks
  end

  defp count_men(board, white), do: Enum.count(0..63, &own?(elem(board, &1), white))

  # Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
  # missing pawns could have become (a bishop never changes colour); or pawns off their files by more
  # captures than the other side has lost men.
  defp check_material(board) do
    for white <- [true, false] do
      n = &count(board, man_of(&1, white))
      dark = count_on_dark(board, man_of(?b, white))
      beyond = [n.(?q) - 1, n.(?r) - 2, n.(?n) - 2, dark - 1, n.(?b) - dark - 1]
      refuse_if(n.(?p) > 8, "pawns")
      refuse_if(count_men(board, white) > 16, "pieces")
      refuse_if(Enum.sum(Enum.map(beyond, &max(0, &1))) > 8 - n.(?p), "promo")
    end

    for white <- [true, false] do
      pawn_files =
        for file <- 0..7, rank <- 1..6, at(board, file, rank) == man_of(?p, white), do: file

      # fewest: entry j is the fewest file changes that bring the pawns so far, taken from the a-file
      # to the h-file, from the first j starting files, one pawn from each.
      fewest =
        Enum.reduce(pawn_files, List.duplicate(0, 9), fn file, fewest ->
          changes =
            for {before, j} <- Enum.with_index(Enum.take(fewest, 8)), do: before + abs(file - j)

          [99 | Enum.scan(changes, 99, &min/2)]
        end)

      refuse_if(List.last(fewest) > 16 - count_men(board, not white), "captures")
    end
  end

  # Did the check on the side to move come from a last move? True when some move of the other side,
  # the mover, made back, leaves the king out of check. The last move is :any, :quiet (only moves that
  # leave the halfmove clock running), or an en passant square: only the two-square advance over it.
  defp check_explained?(p, last_move) do
    {b, white, mover} = {p.board, p.white_to_move, not p.white_to_move}
    # the way the mover's pawns go
    up = if mover, do: 8, else: -8
    {pawn, men, quiet} = {man_of(?p, mover), count_men(b, white), last_move == :quiet}

    if is_integer(last_move) do
      safe_with?(b, white, [{last_move - up, pawn}, {last_move + up, ?.}])
    else
      # What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
      # passant, and a pawn that promoted: each only if a man or a pawn is missing.
      missing = %{
        taken: if(men < 16 and not quiet, do: man_of(?n, white), else: ?.),
        passant: men < 16 and count(b, man_of(?p, white)) < 8,
        promoted: count(b, pawn) < 8
      }

      Enum.any?(0..63, fn to ->
        man = elem(b, to)
        kind = kind_of(man)
        # the rank, counted from the mover's side
        height = if mover, do: div(to, 8), else: 7 - div(to, 8)

        advanced =
          (kind == ?p and height >= 2) or
            (missing.promoted and kind not in [?p, ?k] and height == 7)

        own?(man, mover) and
          ((not quiet and advanced and pawn_move_back?(p, to, kind, height, up, missing)) or
             (kind != ?p and piece_move_back?(p, to, kind, missing.taken)) or
             (kind == ?k and height == 0 and rem(to, 8) in [2, 6] and castling_back?(p, to)))
      end)
    end
  end

  # With these men put on the board, is the king of White (white = true) or Black out of check?
  defp safe_with?(board, white, men), do: not in_check?(put(board, men), white)

  # A pawn's advance, or its capture (promoting on the last rank).
  defp pawn_move_back?(p, to, kind, height, up, missing) do
    {b, white, pawn, behind} =
      {p.board, p.white_to_move, man_of(?p, not p.white_to_move), to - up}

    empty = elem(b, behind) == ?.

    capture? = fn df ->
      from = behind + df

      at(b, rem(to, 8) + df, div(behind, 8)) == ?. and
        ((missing.taken != ?. and safe_with?(b, white, [{from, pawn}, {to, missing.taken}])) or
           (kind == ?p and missing.passant and height == 5 and empty and
              safe_with?(b, white, [{from, pawn}, {to, ?.}, {behind, man_of(?p, white)}])))
    end

    (empty and safe_with?(b, white, [{behind, pawn}, {to, ?.}])) or
      (kind == ?p and height == 3 and empty and elem(b, behind - up) == ?. and
         safe_with?(b, white, [{behind - up, pawn}, {to, ?.}])) or capture?.(-1) or capture?.(1)
  end

  defp piece_move_back?(p, to, kind, taken) do
    Enum.any?(steps(kind), fn {df, dr} ->
      slid_from?(p, to, kind, taken, rem(to, 8) + df, div(to, 8) + dr, {df, dr})
    end)
  end

  defp slid_from?(p, to, kind, taken, file, rank, {df, dr}) do
    at(p.board, file, rank) == ?. and
      (safe_with?(p.board, p.white_to_move, [{8 * rank + file, elem(p.board, to)}, {to, taken}]) or
         (kind not in [?n, ?k] and slid_from?(p, to, kind, taken, file + df, rank + dr, {df, dr})))
  end

  # Castling, from any files.
  defp castling_back?(p, to) do
    {b, king_side, first} = {p.board, rem(to, 8) == 6, to - rem(to, 8)}
    rook = if king_side, do: to - 1, else: to + 1
    was_free? = &(elem(b, &1) == ?. or &1 == to or &1 == rook)

    elem(b, rook) == man_of(?r, not p.white_to_move) and
      Enum.any?(first..(first + 7), fn from ->
        Enum.any?((first + 1)..(first + 6), fn king_from ->
          from != king_from and from > king_from == king_side and was_free?.(from) and
            was_free?.(king_from) and
            safe_with?(b, p.white_to_move, [
              {to, ?.},
              {rook, ?.},
              {king_from, elem(b, to)},
              {from, elem(b, rook)}
            ])
        end)
      end)
  end

  # ---- The three rungs ----

  # 1. The material test: has the side that would mate too little material to mate at all?
  defp material_test?(p, white) do
    theirs = &count(p.board, man_of(&1, not white))
    own = &count(p.board, man_of(&1, white))
    {knights, bishops} = {theirs.(?n), theirs.(?b)}

    cond do
      theirs.(?q) + theirs.(?r) > 0 ->
        false

      # a king, or a king and pawns
      knights + bishops == 0 ->
        theirs.(?p) == 0

      theirs.(?p) + own.(?p) > 0 ->
        false

      # one knight: the king must have a bishop, a knight or a rook of its own in its way
      knights > 0 ->
        knights == 1 and bishops == 0 and own.(?n) + own.(?b) + own.(?r) == 0

      # bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
      true ->
        dark = count_on_dark(p.board, man_of(?b, not white))
        own_dark = count_on_dark(p.board, man_of(?b, white))
        other = if dark > 0, do: own.(?b) - own_dark, else: own_dark
        dark in [0, bishops] and own.(?n) == 0 and other == 0
    end
  end

  # 2. The lock detector (lock.ex), on this position.
  defp lock_test?(p, white) do
    set = fn men -> Enum.sum(for sq <- 0..63, elem(p.board, sq) in men, do: 1 <<< sq) end

    Lock.cannot_be_mated?(
      %Lock.Pieces{
        white_pawns: set.(~c"P"),
        black_pawns: set.(~c"p"),
        white_king: set.(~c"K"),
        black_king: set.(~c"k"),
        white_bishops: set.(~c"B"),
        black_bishops: set.(~c"b"),
        others: set.(~c"NRQnrq"),
        en_passant: p.en_passant != nil
      },
      white
    )
  end

  # 3. The Domino search, named for the chains of forced moves it mostly follows. It remembers no
  # position: within 3 plies two lines can only meet at the last one.
  #
  # Does every line from this position end without a mate, within `depth` plies? Takes the number of
  # moves played before; gives {:ok, the number now}, or {why a line does not, the number then}.
  defp domino(p, white, depth, nodes) do
    case legal_moves(p) do
      # a mate of the side asked about; if not, a stalemate or a mate of the other side
      [] -> if in_check?(p.board, white), do: {:mate, nodes}, else: {:ok, nodes}
      _ when depth == 0 -> {:horizon, nodes}
      moves -> Enum.reduce_while(moves, {:ok, nodes}, &try_move(p, white, depth, &1, &2))
    end
  end

  defp try_move(_p, _white, _depth, _move, {:ok, @domino_nodes}),
    do: {:halt, {:budget, @domino_nodes}}

  defp try_move(p, white, depth, move, {:ok, nodes}) do
    q = after_move(p, move)

    if material_test?(q, white) or lock_test?(q, white) do
      {:cont, {:ok, nodes + 1}}
    else
      case domino(q, white, depth - 1, nodes + 1) do
        {:ok, nodes} -> {:cont, {:ok, nodes}}
        failed -> {:halt, failed}
      end
    end
  end

  @doc """
  Can White (white = true) or Black never be mated, whatever legal moves are played? Gives
  `{proven, reason, nodes}`, the moves the search played last. The reason of a proof is `:material`,
  `:lock` or `:domino`; without one, the search met a `:mate`, its last ply (`:horizon`), or ran out
  of nodes (`:budget`).
  """
  def cannot_be_mated(%Position{} = p, white) do
    cond do
      material_test?(p, white) ->
        {true, :material, 0}

      lock_test?(p, white) ->
        {true, :lock, 0}

      true ->
        case domino(p, white, @domino_plies, 0) do
          {:ok, nodes} -> {true, :domino, nodes}
          {reason, nodes} -> {false, reason, nodes}
        end
    end
  end

  # ---- A game ----

  @doc """
  A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
  `fifty_moves: true`; and at fivefold repetition, or at threefold with `threefold: true`.
  """
  def new_game(%Position{} = p, opts \\ []) do
    judge(%Game{
      position: p,
      fifty_moves: Keyword.get(opts, :fifty_moves, false),
      threefold: Keyword.get(opts, :threefold, false),
      history: [%{p | halfmove: 0}]
    })
  end

  # How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
  # a dead position. Each side not yet proven unable to mate is asked about again.
  defp judge(g) do
    p = g.position

    if legal_moves(p) == [] do
      mated = if p.white_to_move, do: "black checkmates", else: "white checkmates"
      %{g | result: if(in_check?(p.board, p.white_to_move), do: mated, else: "stalemate")}
    else
      white_down_at = g.white_down_at || if elem(cannot_be_mated(p, false), 0), do: g.ply
      black_down_at = g.black_down_at || if elem(cannot_be_mated(p, true), 0), do: g.ply

      result =
        cond do
          g.fifty_moves and p.halfmove >= 100 -> "50-move rule"
          p.halfmove >= 150 -> "75-move rule"
          g.threefold and g.repetitions >= 3 -> "threefold repetition"
          g.repetitions >= 5 -> "fivefold repetition"
          white_down_at != nil and black_down_at != nil -> "dead position"
          true -> "ongoing"
        end

      %{g | result: result, white_down_at: white_down_at, black_down_at: black_down_at}
    end
  end

  @doc "The game after a move: `{:ok, game}`, or `:error` when it is not legal or the game is over."
  def play(%Game{} = g, move) do
    if g.result == "ongoing" and move in legal_moves(g.position) do
      p = after_move(g.position, move)
      now = %{p | halfmove: 0}
      # A position before a capture or a pawn move can never come back.
      history = [now | if(p.halfmove == 0, do: [], else: g.history)]
      repetitions = Enum.count(history, &(&1 == now))
      {:ok, judge(%{g | position: p, ply: g.ply + 1, history: history, repetitions: repetitions})}
    else
      :error
    end
  end

  @doc "May the player to move claim a draw (the 50-move rule or threefold repetition)?"
  def can_claim?(%Game{} = g) do
    g.result == "ongoing" and (g.position.halfmove >= 100 or g.repetitions >= 3)
  end

  @doc """
  The result if the flag of White (white = true) or Black falls now, or, with `resigns: true`, that
  side resigns.
  """
  def verdict(%Game{} = g, white, opts \\ []) do
    resigns = Keyword.get(opts, :resigns, false)
    opponent_down_at = if white, do: g.black_down_at, else: g.white_down_at

    cond do
      g.result != "ongoing" ->
        g.result

      # the opponent can never mate
      opponent_down_at != nil ->
        if resigns, do: "draw on resignation", else: "draw on time"

      true ->
        if(white, do: "black wins ", else: "white wins ") <>
          if(resigns, do: "by resignation", else: "on time")
    end
  end
end
