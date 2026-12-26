defmodule Lock do
  @moduledoc """
  Mateless's lock detector, in its simplest form.

  Can a side never be mated? The lock detector answers yes when pawns, kings and bishops form a
  structure that no series of legal moves can open (FIDE 5.2.2 dead position, 6.9 flag fall). It
  reads bitboards only: it generates no move and searches nothing.

  Each king's reach (every square it may ever stand on) is grown from its square, never onto a
  square that a pawn which can never move attacks. The pawns that can never move are those
  blocked by a wall: a pawn the other side can never take. The squares where a side may take a
  pawn grow from its king's reach, and so on, until nothing changes. The structure leaks if a
  pawn can promote or capture, a bishop can reach a pawn's path, or the king of the side asked
  about can reach a square the other side attacks where it has no sure flight.

  A knight, rook or queen on the board, two bishops of one side on squares of one colour, or a
  possible en passant capture fails it at once. Sound, not complete: a structure it passes can
  never be opened; one it fails may still be dead.

  Squares: a1 = 0, b1 = 1, ..., h8 = 63. A set of squares (a bitboard) is an integer kept to 64
  bits.
  """

  import Bitwise

  # integers have no size: every set is kept to 64 bits
  @all 0xFFFFFFFFFFFFFFFF
  @file_a 0x0101010101010101
  @file_h 0x8080808080808080
  @rank_1 0x00000000000000FF
  @rank_8 0xFF00000000000000
  # the dark squares; a1 is dark
  @dark 0xAA55AA55AA55AA55

  defmodule Pieces do
    @moduledoc """
    What the lock detector reads from a position. `others` holds the knights, rooks and queens of
    both sides; `en_passant` is true when the side to move can capture en passant.
    """
    defstruct white_pawns: 0,
              black_pawns: 0,
              white_king: 0,
              black_king: 0,
              white_bishops: 0,
              black_bishops: 0,
              others: 0,
              en_passant: false
  end

  # every square not in s
  defp no(s), do: bxor(s, @all)
  defp north(s), do: s <<< 8 &&& @all
  defp south(s), do: s >>> 8
  defp sideways(s), do: (s <<< 1 &&& no(@file_a)) ||| (s >>> 1 &&& no(@file_h))

  # s and every square next to it
  defp zone(s) do
    v = s ||| north(s) ||| south(s)
    v ||| sideways(v)
  end

  # the squares diagonally next to s
  defp diagonal(s), do: sideways(north(s) ||| south(s))

  defp count(0), do: 0
  defp count(s), do: 1 + count(s &&& s - 1)

  # Every square reachable from g by steps north through squares of p.
  defp fill_north(g, p) do
    g = g ||| (p &&& g <<< 8)
    p = p &&& p <<< 8
    g = g ||| (p &&& g <<< 16)
    p = p &&& p <<< 16
    g ||| (p &&& g <<< 32)
  end

  # Every square reachable from g by steps south through squares of p.
  defp fill_south(g, p) do
    g = g ||| (p &&& g >>> 8)
    p = p &&& p >>> 8
    g = g ||| (p &&& g >>> 16)
    p = p &&& p >>> 16
    g ||| (p &&& g >>> 32)
  end

  @doc "The pieces of a FEN. The en passant square counts only if a pawn can capture onto it."
  def from_fen(fen) do
    [board | fields] = String.split(fen)
    p = place(board, 56, %Pieces{})
    %{p | en_passant: en_passant?(fields, p)}
  end

  # The board of a FEN runs from a8 to h1: a slash after h8 (square 64 comes next) goes on at a7.
  defp place(<<>>, _square, p), do: p
  defp place(<<?/, rest::binary>>, square, p), do: place(rest, square - 16, p)
  defp place(<<c, rest::binary>>, square, p) when c in ?1..?8, do: place(rest, square + c - ?0, p)

  defp place(<<c, rest::binary>>, square, p) do
    set =
      case c do
        ?P -> :white_pawns
        ?p -> :black_pawns
        ?K -> :white_king
        ?k -> :black_king
        ?B -> :white_bishops
        ?b -> :black_bishops
        _ -> :others
      end

    place(rest, square + 1, Map.update!(p, set, &(&1 ||| 1 <<< square)))
  end

  defp en_passant?([to_move, _castling, <<file, rank>> | _], p) do
    target = 1 <<< (file - ?a + 8 * (rank - ?1))

    if to_move == "w",
      do: (sideways(south(target)) &&& p.white_pawns) != 0,
      else: (sideways(north(target)) &&& p.black_pawns) != 0
  end

  defp en_passant?(_fields, _p), do: false

  # Two bishops on squares of one colour (only a promotion makes them).
  defp twin_bishops?(b), do: count(b &&& @dark) > 1 or count(b &&& no(@dark)) > 1

  @doc "Can White (`white` = true) or Black never be mated, by the lock detector?"
  def cannot_be_mated?(p, white) do
    not (p.others != 0 or p.en_passant or twin_bishops?(p.white_bishops) or
           twin_bishops?(p.black_bishops) or leaks?(p, white))
  end

  # Does the structure leak to the king asked about?
  defp leaks?(p, white) do
    {wp, bp, wk, bk} = {p.white_pawns, p.black_pawns, p.white_king, p.black_king}

    # Quick: the pawns' paths against the first walls already show a promotion or a capture.
    w_cone = fill_north(wp, no(bp &&& no(wk)))
    b_cone = fill_south(bp, no(wp &&& no(bk)))

    promote_or_capture?(w_cone, b_cone) or
      opens?(p, white, cycle(wp, bp, {wp, bp, wk, bk, wk, bk}, {@all, @all}))
  end

  # Can a pawn promote, or two pawns' paths meet in a capture?
  defp promote_or_capture?(w_cone, b_cone) do
    (w_cone &&& @rank_8) != 0 or (b_cone &&& @rank_1) != 0 or
      (north(sideways(w_cone)) &&& b_cone) != 0
  end

  # The cycle: walls -> pawns that can never move -> king reaches -> capture squares -> walls. Its
  # state, for White and Black:
  #   fixed   pawns that can never move (shrink)
  #   king    squares each king may reach (grow)
  #   take    squares where a side may take an enemy pawn (grow)
  # and the walls are the pawns the other side can never take.
  defp cycle(wp, bp, {w_fixed, b_fixed, w_king, b_king, w_take, b_take} = state, last_walls) do
    w_wall = wp &&& no(b_take)
    b_wall = bp &&& no(w_take)
    walls = {w_wall, b_wall}
    new_w_fixed = w_fixed &&& w_wall &&& south(b_wall ||| w_fixed)
    new_b_fixed = b_fixed &&& b_wall &&& north(w_wall ||| b_fixed)

    if walls == last_walls and new_w_fixed == w_fixed and new_b_fixed == b_fixed do
      {state, walls}
    else
      # Both kings' reaches, flooded: never onto a fixed pawn or a square it attacks.
      new_w_king = flood(w_king, &zone/1, no(new_w_fixed ||| sideways(south(new_b_fixed))))
      new_b_king = flood(b_king, &zone/1, no(new_b_fixed ||| sideways(north(new_w_fixed))))
      # A side may take a pawn where its king goes, and on any square a pawn may walk into.
      t = b_take ||| new_b_king
      new_b_take = t ||| south(fill_south(t &&& no(b_wall), no(b_wall)))
      t = w_take ||| new_w_king
      new_w_take = t ||| north(fill_north(t &&& no(w_wall), no(w_wall)))

      case {new_w_fixed, new_b_fixed, new_w_king, new_b_king, new_w_take, new_b_take} do
        ^state -> {state, walls}
        new_state -> cycle(wp, bp, new_state, walls)
      end
    end
  end

  # Every square reachable from s by the given steps through squares of mask.
  defp flood(s, steps, mask) do
    case s ||| (steps.(s) &&& mask) do
      ^s -> s
      more -> flood(more, steps, mask)
    end
  end

  # When the cycle has come to rest: does a pawn, a bishop or a mating net still get through?
  defp opens?(p, white, {{w_fixed, b_fixed, w_king, b_king, _, _}, {w_wall, b_wall}}) do
    # The pawns' cones: every square they may still reach.
    w_cone = fill_north(p.white_pawns, no(b_wall))
    b_cone = fill_south(p.black_pawns, no(w_wall))
    # The bishops' reaches: every square they may reach, around the fixed pawns.
    open = no(w_fixed ||| b_fixed)
    w_bish = flood(p.white_bishops, &diagonal/1, open)
    b_bish = flood(p.black_bishops, &diagonal/1, open)

    # The mating net: can the other side's pawns and bishops catch the king asked about?
    {attack, reach, own_pawns, mater, own_bishops} =
      if white,
        do: {diagonal(b_bish) ||| sideways(south(b_cone)), w_king, w_cone, b_king, w_bish},
        else: {diagonal(w_bish) ||| sideways(north(w_cone)), b_king, b_cone, w_king, b_bish}

    # never occupied, attacked or next to the mater
    free = no(own_pawns ||| zone(mater) ||| attack)
    # ... nor reached by the king's own bishops
    spare = free &&& no(own_bishops)

    # A king next to a spare square, or with free squares beside it both ways, always has a flight.
    beside = sideways(spare) ||| north(spare) ||| south(spare)
    flight = beside ||| ((north(free) ||| south(free)) &&& sideways(free))

    # a pawn promotes or captures, a bishop meets a pawn's path, or the net closes
    promote_or_capture?(w_cone, b_cone) or
      (diagonal(w_bish) &&& b_cone) != 0 or (diagonal(b_bish) &&& w_cone) != 0 or
      (attack &&& reach &&& no(flight)) != 0
  end
end
