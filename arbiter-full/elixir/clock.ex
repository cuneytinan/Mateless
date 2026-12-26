defmodule Clock do
  @moduledoc """
  Mateless's clock bound, in its simplest form.

  Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
  Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
  how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
  first, and the search (arbiter.ex) need not look at that position's moves.

  The answer is a lower bound: it never says "too late" of something that can come in time. Every
  man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

    a mate       on some square the king can walk to, one man checks it and the men of the other side
                 together cover every flight the pawns leave open, or a man of its own stands
                 there. Each of them walks to the square it covers its share from.
    a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
    a pawn move  at once, or once the man in front of the pawn has stepped aside.

  The two sides move in turns and either may wait, so the plies follow from the moves each side
  needs.

  Squares: a1 = 0, b1 = 1, ..., h8 = 63.
  """

  import Bitwise, only: [<<<: 2, &&&: 2, |||: 2, bnot: 1]

  # white: the side asked about; pawns: the board with nothing but its pawns; guarded: the squares the
  # pawns of White (true) and Black attack; counts: the men whose capture may leave a mate possible;
  # known: an ETS table of what is worked out once, when asked
  defstruct [:white, :pawns, :guarded, :counts, :known]

  # the moves to a square a man never reaches
  @far 99
  # with more men than this, the cover of a net is counted roughly
  @exact_men 4

  @knight_steps [{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}]
  @rook_steps [{1, 0}, {0, 1}, {-1, 0}, {0, -1}]
  @bishop_steps [{1, 1}, {-1, 1}, {-1, -1}, {1, -1}]
  @king_steps @rook_steps ++ @bishop_steps

  @doc """
  The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
  these men. A board is a tuple of 64 characters, `?.` for an empty square. Give the clock back with
  `delete/1`.
  """
  def new(board, white) do
    men = for man <- Tuple.to_list(board), man not in ~c".Kk", do: man

    pawns =
      board |> Tuple.to_list() |> Enum.map(&if(&1 in ~c"Pp", do: &1, else: ?.)) |> List.to_tuple()

    guarded =
      for {side, pawn, up} <- [{true, ?P, 1}, {false, ?p, -1}], into: %{} do
        {side,
         for(
           sq <- 0..63,
           elem(pawns, sq) == pawn,
           df <- [-1, 1],
           to <- step(sq, {df, up}),
           do: to
         )}
      end

    counts = for man <- Enum.uniq(men), leaves_a_mate?(List.delete(men, man), white), do: man

    %Clock{
      white: white,
      pawns: pawns,
      guarded: guarded,
      counts: counts,
      known: :ets.new(:clock, [:private])
    }
  end

  @doc "Frees what the clock remembers."
  def delete(%Clock{} = c), do: :ets.delete(c.known)

  @doc """
  Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
  board? False is certain; true is only "perhaps". Asked only without castling rights. (No en passant
  capture stands near the move rule: the pawn has just moved.)
  """
  def in_time?(%Clock{} = c, board, white_to_move, plies) do
    men = for sq <- 0..63, man = elem(board, sq), man not in ~c".Pp", do: {man, sq}

    Enum.any?(0..63, &exit_in_time?(c, board, men, white_to_move, plies, &1)) or
      mate_in_time?(c, men, white_to_move, plies)
  end

  # The answer to a question, worked out by `fun` the first time.
  defp once(c, question, fun) do
    case :ets.lookup(c.known, question) do
      [{_, answer}] ->
        answer

      [] ->
        answer = fun.()
        :ets.insert(c.known, {question, answer})
        answer
    end
  end

  # A capture does not count when it leaves the other side a bare king, or one knight or bishop
  # against a bare king. The men: those left after it, kings apart.
  defp leaves_a_mate?(men, white) do
    case Enum.split_with(men, &own?(&1, white)) do
      {_, []} -> false
      {[], [one]} -> one not in ~c"NBnb"
      _ -> true
    end
  end

  defp own?(man, true), do: man in ?A..?Z
  defp own?(man, false), do: man in ?a..?z

  # The square a step away, in a list, which is empty off the board.
  defp step(sq, {df, dr}) do
    {file, rank} = {rem(sq, 8) + df, div(sq, 8) + dr}
    if file in 0..7 and rank in 0..7, do: [8 * rank + file], else: []
  end

  defp beside(sq), do: Enum.flat_map(@king_steps, &step(sq, &1))

  # The squares a man attacks: up to the first pawn, which it attacks too.
  defp attacks(c, man, from) do
    once(c, {:attacks, man, from}, fn ->
      case man do
        man when man in ~c"Kk" -> beside(from)
        man when man in ~c"Nn" -> Enum.flat_map(@knight_steps, &step(from, &1))
        man when man in ~c"Rr" -> Enum.flat_map(@rook_steps, &slide(c, from, &1))
        man when man in ~c"Bb" -> Enum.flat_map(@bishop_steps, &slide(c, from, &1))
        _ -> Enum.flat_map(@king_steps, &slide(c, from, &1))
      end
    end)
  end

  defp slide(c, from, one) do
    case step(from, one) do
      [to] when elem(c.pawns, to) == ?. -> [to | slide(c, to, one)]
      last -> last
    end
  end

  # The moves a man needs to every square, as a tuple: never onto a pawn, a king never onto a square an
  # enemy pawn attacks.
  defp distances(c, man, from) do
    once(c, {:distances, man, from}, fn ->
      closed = if man in ~c"Kk", do: c.guarded[man == ?k], else: []
      found = spread(c, man, closed, [from], 0, %{})
      List.to_tuple(for sq <- 0..63, do: Map.get(found, sq, @far))
    end)
  end

  defp spread(_c, _man, _closed, [], _moves, found), do: found

  defp spread(c, man, closed, reached, moves, found) do
    found = Enum.reduce(reached, found, &Map.put(&2, &1, moves))

    next =
      for from <- reached,
          to <- attacks(c, man, from),
          elem(c.pawns, to) == ?. and to not in closed and not is_map_key(found, to),
          uniq: true,
          do: to

    spread(c, man, closed, next, moves + 1, found)
  end

  # The plies until one side has made `moves` moves, the last of them ending the line, and the other
  # side `others` before it; first: the side that ends the line is to move.
  defp line(moves, others, true), do: 2 * max(moves, others + 1) - 1
  defp line(moves, others, false), do: 2 * max(moves, others)

  # ---- A capture or a pawn move ----

  # Can the man on `sq` be taken in time, or, if it is a pawn, move or take a pawn? men: those of both
  # sides, pawns apart.
  defp exit_in_time?(c, board, men, white_to_move, plies, sq) do
    man = elem(board, sq)
    # the side that takes it, and whether it is to move
    by_white = own?(man, false)
    first = white_to_move == by_white
    takers = for {taker, from} <- men, own?(taker, by_white), do: {taker, from}

    cond do
      man in ~c".Kk" ->
        false

      man in ~c"Pp" and pawn_exit?(c, board, sq, by_white, if(first, do: 2, else: 1), plies) ->
        true

      man not in c.counts ->
        false

      man in ~c"Pp" ->
        Enum.any?(takers, &takes_the_pawn?(c, &1, sq, first, plies))

      true ->
        taken?(c, man, sq, takers, by_white, first, plies)
    end
  end

  # Can the pawn on `sq` advance, or take a pawn, in time? soonest: the first ply at which it may move.
  defp pawn_exit?(c, board, sq, by_white, soonest, plies) do
    up = if by_white, do: -1, else: 1
    ahead = sq + 8 * up

    advances =
      elem(c.pawns, ahead) == ?. and if(elem(board, ahead) == ?., do: soonest, else: 2) <= plies

    takes =
      for df <- [-1, 1],
          to <- step(sq, {df, up}),
          pawn = elem(c.pawns, to),
          own?(pawn, by_white),
          pawn in c.counts,
          do: to

    advances or (takes != [] and soonest <= plies)
  end

  defp takes_the_pawn?(c, {taker, from}, sq, first, plies) do
    d = distances(c, taker, from)

    Enum.any?(0..63, fn to ->
      elem(d, to) != @far and line(elem(d, to) + 1, 0, first) <= plies and
        sq in attacks(c, taker, to)
    end)
  end

  # Is a man taken by another, on the way or on its square, or by a pawn?
  defp taken?(c, man, sq, takers, by_white, first, plies) do
    own = distances(c, man, sq)

    Enum.any?(takers, fn {taker, from} ->
      d = distances(c, taker, from)

      Enum.any?(0..63, fn to ->
        to != from and elem(d, to) != @far and elem(own, to) != @far and
          line(elem(d, to), elem(own, to), first) <= plies
      end)
    end) or
      Enum.any?(
        c.guarded[by_white],
        &(elem(own, &1) != @far and line(1, elem(own, &1), first) <= plies)
      )
  end

  # ---- A mate ----

  # The squares of the net round a king on k: k itself, then the flights the pawns leave open.
  defp net(c, k) do
    once(c, {:net, k}, fn ->
      [
        k
        | for(
            to <- beside(k),
            not own?(elem(c.pawns, to), c.white),
            to not in c.guarded[not c.white],
            do: to
          )
      ]
    end)
  end

  # The ways a man can help in the net round a king on k, the fewest moves first: `{the moves, the squares
  # of the net it then covers}`, those as bits; a way that covers nothing more than one before it is
  # left out. A king covers nothing from beside the other king, so it never gives the check.
  defp helps(c, man, from, k) do
    once(c, {:helps, man, from, k}, fn ->
      d = distances(c, man, from)
      closed = if man in ~c"Kk", do: [k | beside(k)], else: [k]
      places = for to <- 0..63, elem(d, to) != @far, to not in closed, do: {elem(d, to), to}

      Enum.sort(places)
      |> Enum.reduce([], fn {moves, to}, ways ->
        attacked = attacks(c, man, to)
        covers = Enum.sum(for {sq, i} <- Enum.with_index(net(c, k)), sq in attacked, do: 1 <<< i)

        more =
          covers != 0 and Enum.all?(ways, fn {_, earlier} -> (covers &&& bnot(earlier)) != 0 end)

        if more, do: [{moves, covers} | ways], else: ways
      end)
      |> Enum.reverse()
    end)
  end

  # Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
  # more than @exact_men men: can each square alone be covered by one of them?
  defp covered?(_c, _men, _k, 0, _moves), do: true
  defp covered?(_c, [], _k, _need, _moves), do: false

  defp covered?(c, men, k, need, moves) when length(men) > @exact_men do
    ways =
      for {man, from} <- men, {cost, covers} <- helps(c, man, from, k), cost <= moves, do: covers

    (need &&& bnot(Enum.reduce(ways, 0, &(&1 ||| &2)))) == 0
  end

  defp covered?(c, [{man, from} | others], k, need, moves) do
    # without the first man
    covered?(c, others, k, need, moves) or
      Enum.any?(helps(c, man, from, k), fn {cost, covers} ->
        cost <= moves and (covers &&& need) != 0 and
          covered?(c, others, k, need &&& bnot(covers), moves - cost)
      end)
  end

  # Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
  # stand on a flight, with king_moves moves left between them and the king; the other side has
  # `moves`.
  defp closes?(c, men, [], k, need, _king_moves, moves), do: covered?(c, men, k, need, moves)

  defp closes?(c, men, [{man, from} | others], k, need, king_moves, moves) do
    d = distances(c, man, from)

    closes?(c, men, others, k, need, king_moves, moves) or
      Enum.any?(Enum.with_index(net(c, k)), fn {sq, i} ->
        i > 0 and (need &&& 1 <<< i) != 0 and elem(d, sq) <= king_moves and
          closes?(c, men, others, k, need &&& bnot(1 <<< i), king_moves - elem(d, sq), moves)
      end)
  end

  defp mate_in_time?(c, men, white_to_move, plies) do
    # the moves the side that mates has, and the other side
    {moves, king_moves} =
      if white_to_move != c.white,
        do: {div(plies + 1, 2), div(plies + 1, 2) - 1},
        else: {div(plies, 2), div(plies, 2)}

    {ours, others} = Enum.split_with(men, fn {man, _} -> own?(man, c.white) end)
    {[{king, from}], own} = Enum.split_with(ours, fn {man, _} -> man in ~c"Kk" end)
    d = distances(c, king, from)

    moves >= 1 and
      Enum.any?(0..63, fn k ->
        elem(d, k) <= king_moves and k not in c.guarded[not c.white] and
          closes?(
            c,
            others,
            own,
            k,
            (1 <<< length(net(c, k))) - 1,
            king_moves - elem(d, k),
            moves
          )
      end)
  end
end
