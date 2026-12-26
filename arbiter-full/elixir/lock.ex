defmodule Lock do
  @moduledoc """
  Mateless's lock detector, full version, in its simplest form.

  Can a side never be mated? The lock detector answers yes when pawns, kings and bishops (and
  knights, rooks or queens boxed in by their own men) form a structure that no series of legal
  moves can open (FIDE 5.2.2 dead position, 6.9 flag fall). It reads bitboards and the side to
  move and searches nothing: only its last rule looks at moves, those of kings, pawns and bishops,
  two plies at most.

  The fast version (lock/elixir/lock.ex in Mateless's repository) grows each king's reach, the pawns
  that can never move, and the squares where each side may take a pawn, until nothing changes; the
  structure leaks if a pawn can promote or capture, a bishop can reach a pawn's path, or the king
  asked about can reach a square the other side attacks without a sure flight. This version keeps
  all of it, tries each king frozen on its square too (a wall for both sides), and adds, each only
  where its situation is on the board:
    - open pawn pairs: a white and a black pawn on one file with one empty square between them;
      the reachable positions split into families by what the pair's pawns have done (neither
      moved, the white one stepped into the gap, the black one did), up to 3 pairs;
    - boxed knights, rooks and queens: a piece whose every step square holds one of its own men
      that never moves, and that no enemy king or bishop reaches, never moves nor falls; such a man
      is a fixed pawn, another boxed piece, a still bishop (every diagonal neighbour held so, and
      out of the enemy king's and bishops' reach) or the piece's own frozen king (its side with no
      castling right left and not standing where a castle leaves it beside its rook);
    - twin bishops: two bishops of one side on one colour no longer fail it; the mating net leaves
      out its second flight rule where they may hold both flights;
    - the stalemate guard: a pawn the enemy king may take stays a wall if taking it always
      stalemates its owner;
    - the check seed: a king in a pawn's check starts its reach from the squares it can step to;
    - the stuck mater: whatever the flagged side plays, the mater is left without a move;
    - the forced step: a king in a pawn's check with one legal move, a step: the lock of the
      position after it;
    - the stalemated flagged side: a king and pawns that, whatever the mater (a king, pawns and
      bishops) plays, is left without a legal move and out of check, now or after the one legal
      move it has.
  A possible en passant capture fails it at once. Sound, not complete: a structure it passes can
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
  @rank_3 0x0000000000FF0000
  @rank_6 0x0000FF0000000000
  @rank_8 0xFF00000000000000
  # the dark squares; a1 is dark
  @dark 0xAA55AA55AA55AA55
  # the most open pairs the families are split on (3^3 = 27)
  @max_pairs 3

  defmodule Pieces do
    @moduledoc """
    What the lock detector reads from a position. `en_passant` is true when the side to move can
    capture en passant, `white_castles` when White has a castling right (its king and that rook in
    place), `black_castles` the same for Black.
    """
    defstruct white_pawns: 0,
              black_pawns: 0,
              white_king: 0,
              black_king: 0,
              white_bishops: 0,
              black_bishops: 0,
              white_knights: 0,
              black_knights: 0,
              white_rooks: 0,
              black_rooks: 0,
              white_queens: 0,
              black_queens: 0,
              white_to_move: true,
              en_passant: false,
              white_castles: false,
              black_castles: false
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

  # the squares next to s
  defp steps(s), do: zone(s) &&& no(s)

  # the squares diagonally next to s
  defp diagonal(s), do: sideways(north(s) ||| south(s))

  # the squares a knight on s goes to
  defp knight(s) do
    one = sideways(s)

    two =
      (s <<< 2 &&& no(@file_a ||| @file_a <<< 1)) ||| (s >>> 2 &&& no(@file_h ||| @file_h >>> 1))

    north(north(one)) ||| south(south(one)) ||| north(two) ||| south(two)
  end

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

  # Every square reachable from s by the given steps through squares of m.
  defp flood(s, near, m) do
    case s ||| (near.(s) &&& m) do
      ^s -> s
      more -> flood(more, near, m)
    end
  end

  # The one-square sets of s.
  defp squares(0), do: []
  defp squares(s), do: [s &&& -s | squares(s &&& s - 1)]

  # The square of a one-square set.
  defp square_of(b), do: count(b - 1)

  @doc "The pieces of a FEN. The en passant square counts only if a pawn can capture onto it."
  def from_fen(fen) do
    [board | fields] = String.split(fen)
    p = %{place(board, 56, %Pieces{}) | white_to_move: Enum.at(fields, 0, "w") == "w"}
    rights = Enum.at(fields, 1, "-")

    %{
      p
      | en_passant: en_passant?(Enum.at(fields, 2, "-"), p),
        white_castles:
          castles?(rights, ?A..?Z, p.white_king &&& @rank_1, p.white_rooks &&& @rank_1),
        black_castles:
          castles?(rights, ?a..?z, p.black_king &&& @rank_8, p.black_rooks &&& @rank_8)
    }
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
        ?N -> :white_knights
        ?n -> :black_knights
        ?R -> :white_rooks
        ?r -> :black_rooks
        ?Q -> :white_queens
        ?q -> :black_queens
      end

    place(rest, square + 1, Map.update!(p, set, &(&1 ||| 1 <<< square)))
  end

  defp en_passant?(<<file, rank>>, p) do
    target = 1 <<< (file - ?a + 8 * (rank - ?1))

    if p.white_to_move,
      do: (sideways(south(target)) &&& p.white_pawns) != 0,
      else: (sideways(north(target)) &&& p.black_pawns) != 0
  end

  defp en_passant?(_none, _p), do: false

  # Has the side whose letters are these a castling right? king and rooks: on its first rank. A
  # right without its king in place does not count.
  defp castles?(_rights, _letters, 0, _rooks), do: false

  defp castles?(rights, letters, king, rooks) do
    kf = rem(square_of(king), 8)
    files = for r <- squares(rooks), do: rem(square_of(r), 8)
    asked = for <<c <- rights>>, c in letters, do: c - letters.first

    Enum.any?(asked, fn
      # K, Q: a rook on that side of the king
      10 -> Enum.any?(files, &(&1 > kf))
      16 -> Enum.any?(files, &(&1 < kf))
      # a file's letter: a rook there
      file -> file != kf and file in files
    end)
  end

  @doc "Can White (`white` = true) or Black never be mated, by the lock detector?"
  def cannot_be_mated?(p, white), do: locked?(p, white) or stalemated_flagged?(p, white)

  @doc "The lock: no series of legal moves opens the structure for the side asked about."
  def locked?(p, white) do
    wx = p.white_knights ||| p.white_rooks ||| p.white_queens
    bx = p.black_knights ||| p.black_rooks ||| p.black_queens

    cond do
      after_step = forced_step(p) -> locked?(after_step, white)
      (wx ||| bx) != 0 -> boxed_lock?(p, white, wx, bx)
      p.en_passant -> false
      true -> Enum.any?(levels(p, 0, 0), &level_locks?(p, &1, white)) or mater_stuck?(p, white)
    end
  end

  defp level_locks?(p, frozen, white) do
    gaps = north(p.white_pawns) &&& south(p.black_pawns) &&& no(p.white_pawns ||| p.black_pawns)

    case if(gaps == 0, do: :none, else: families(p, gaps, frozen, white)) do
      :lock -> true
      # family A, the level with more walls, leaked: the level leaks too
      :refuted -> false
      :none -> holds?(p, level(p, frozen, %{guard: true}), white, 0)
    end
  end

  # A level's sets, if it left any, with no leak in the mating net.
  defp holds?(_p, nil, _white, _occ), do: false
  defp holds?(p, s, white, occ), do: not net_leaks?(p, s, white, occ)

  # The levels: both kings free (0), then each king frozen on its square (a wall for both sides)
  # when every square around it is held or attacked by a pawn (or holds one of its own pieces, w_own
  # or b_own, where boxed pieces are on the board).
  defp levels(p, w_own, b_own) do
    held =
      p.white_pawns ||| p.black_pawns ||| sideways(north(p.white_pawns) ||| south(p.black_pawns))

    frozen =
      for {king, own} <- [{p.white_king, w_own}, {p.black_king, b_own}],
          (steps(king) &&& no(held ||| own)) == 0,
          do: king

    [0 | frozen]
  end

  # May this side's king hold a boxed piece's step square (when frozen)? Not with a castling right
  # left (a castling rook may stand beside its king, in Chess960, and castling moves it), and not
  # where a castle leaves it beside its rook (g1 with a rook on f1, c1 with one on d1; g8, f8, c8,
  # d8): a castle leaves the halfmove clock as it is, so the lock is not asked after one.
  defp king_wall?(p, white) do
    {king, rooks, castles, g, c} =
      if white,
        do: {p.white_king, p.white_rooks, p.white_castles, 1 <<< 6, 1 <<< 2},
        else: {p.black_king, p.black_rooks, p.black_castles, 1 <<< 62, 1 <<< 58}

    not castles and (rooks &&& ((king &&& g) >>> 1 ||| (king &&& c) <<< 1)) == 0
  end

  # The still bishops among b: every diagonal neighbour held for good (held: fixed pawns and boxed
  # pieces of their colour) or by another still bishop, and out of the enemy king's and bishops'
  # reach. Such a bishop never moves and is never taken (a pawn taking it fails the bishop contact
  # test). The largest such set.
  defp still_bishops(b, held, reach) do
    s = b &&& no(reach)

    case union(for q <- squares(s), (diagonal(q) &&& no(held ||| s)) == 0, do: q) do
      ^s -> s
      fewer -> still_bishops(fewer, held, reach)
    end
  end

  defp union(sets), do: Enum.reduce(sets, 0, &|||/2)

  # One level: the fixed point of the walls, the pawns that can never move, the kings' reaches, the
  # squares where each side may take a pawn, the pawns' cones and the bishops' reaches. Returns the
  # sets the mating net reads, or nil when the structure leaks whichever side is asked about.
  # inputs, beyond the position:
  #   wp, bp          the pawns (a family has a pair's pawn moved into its gap)
  #   v               walls for both sides (the gaps of a family's pairs that stay)
  #   start           where the kings' reaches, capture squares and bishops' reaches start (a family's)
  #   wx, bx, ws, bs  the boxed pieces' candidates and their step squares
  #   guard           the stalemate guard and the check seed (plain levels only)
  defp level(p, frozen, inputs) do
    {wk, bk} = {p.white_king, p.black_king}
    none = %{v: 0, start: %{}, wx: 0, bx: 0, ws: 0, bs: 0, guard: false}
    o = %{wp: p.white_pawns, bp: p.black_pawns} |> Map.merge(none) |> Map.merge(inputs)
    frozen_white = (frozen &&& wk) != 0
    frozen_black = not frozen_white and frozen != 0

    o =
      Map.merge(o, %{
        v: o.v ||| frozen,
        near_frozen_black: if(frozen_black, do: zone(bk), else: 0),
        near_frozen_white: if(frozen_white, do: zone(wk), else: 0)
      })

    {w_seed, b_seed} = if o.guard and frozen == 0, do: check_seed(p), else: {wk, bk}
    # nothing is taken yet
    guard = if o.guard, do: @all, else: 0

    s =
      %{w_cone: o.wp, b_cone: o.bp, w_fixed: o.wp, b_fixed: o.bp, w_guard: guard, b_guard: guard}
      |> Map.merge(start(p, w_seed, b_seed))
      |> Map.merge(o.start)

    s = cycle(p, o, s)

    cond do
      # a pawn can promote
      (s.w_cone &&& @rank_8) != 0 or (s.b_cone &&& @rank_1) != 0 ->
        nil

      # a pawn can capture
      (north(sideways(s.w_cone)) &&& (s.b_cone ||| o.bx)) != 0 or
          (south(sideways(s.b_cone)) &&& o.wx) != 0 ->
        nil

      # the frozen king can move
      (frozen_white and s.w_king != wk) or (frozen_black and s.b_king != bk) ->
        nil

      # a bishop meets a pawn's path
      (diagonal(s.w_bish) &&& s.b_cone) != 0 or (diagonal(s.b_bish) &&& s.w_cone) != 0 ->
        nil

      (o.wx ||| o.bx) != 0 and piece_steps?(p, o, s, frozen_white, frozen_black) ->
        nil

      (s.w_guard ||| s.b_guard) != 0 ->
        # A king that takes a guarded pawn ends the game: for the mating net, the kings' reaches
        # again, now stopping at the enemy's guarded pawns.
        w_shut = s.w_fixed ||| sideways(south(s.b_fixed)) ||| o.near_frozen_black
        b_shut = s.b_fixed ||| sideways(north(s.w_fixed)) ||| o.near_frozen_white

        %{
          s
          | w_king: flood(w_seed, &zone/1, no(w_shut ||| (o.bp &&& s.b_guard))),
            b_king: flood(b_seed, &zone/1, no(b_shut ||| (o.wp &&& s.w_guard)))
        }

      true ->
        s
    end
  end

  # Where the kings' reaches, capture squares and bishops' reaches start.
  defp start(p, wk, bk) do
    %{
      w_king: wk,
      b_king: bk,
      w_take: wk,
      b_take: bk,
      w_bish: p.white_bishops,
      b_bish: p.black_bishops
    }
  end

  # The boxed pieces of each side: those no enemy king or bishop reaches.
  defp boxed(o, s) do
    {o.wx &&& no(s.b_king ||| s.b_bish), o.bx &&& no(s.w_king ||| s.w_bish)}
  end

  # A level's sets s, once around and again until nothing changes.
  defp cycle(p, o, s) do
    # Walls: pawns the other side can never take (or whose capture stalemates their owner), the
    # frozen king, the gaps, boxed pieces.
    {w_boxed, b_boxed} = boxed(o, s)
    w_wall = (o.wp &&& no(s.b_take &&& no(s.w_guard))) ||| o.v ||| w_boxed ||| b_boxed
    b_wall = (o.bp &&& no(s.w_take &&& no(s.b_guard))) ||| o.v ||| w_boxed ||| b_boxed
    w_fixed = s.w_fixed &&& w_wall &&& south(b_wall ||| s.w_fixed)
    b_fixed = s.b_fixed &&& b_wall &&& north(w_wall ||| s.b_fixed)
    # The kings: never onto a fixed pawn, a square it attacks, or next to the frozen king; with
    # boxed pieces on the board, never onto its own boxed pieces and still bishops either.
    b_hit = sideways(south(b_fixed))
    w_hit = sideways(north(w_fixed))
    {w_still, b_still} = still(p, o, s, w_fixed ||| w_boxed, b_fixed ||| b_boxed)
    w_shut = w_fixed ||| b_hit ||| o.near_frozen_black ||| w_boxed ||| w_still
    b_shut = b_fixed ||| w_hit ||| o.near_frozen_white ||| b_boxed ||| b_still
    w_king = flood(s.w_king, &zone/1, no(w_shut))
    b_king = flood(s.b_king, &zone/1, no(b_shut))
    # A side may take a pawn where its king goes, and on any square a pawn may walk into.
    t = s.b_take ||| b_king
    b_take = t ||| south(fill_south(t &&& no(b_wall), no(b_wall)))
    t = s.w_take ||| w_king
    w_take = t ||| north(fill_north(t &&& no(w_wall), no(w_wall)))
    block = w_fixed ||| b_fixed

    w_guard =
      if o.guard and p.white_bishops == 0,
        do:
          stalemate_guard(o.wp &&& b_take &&& w_fixed, %{
            own: o.wp,
            own_fixed: w_fixed,
            reach: w_king,
            shut: w_fixed ||| b_hit,
            enemy_king: b_king,
            enemy_bishops: p.black_bishops != 0,
            block: block
          }),
        else: 0

    b_guard =
      if o.guard and p.black_bishops == 0,
        do:
          stalemate_guard(o.bp &&& w_take &&& b_fixed, %{
            own: o.bp,
            own_fixed: b_fixed,
            reach: b_king,
            shut: b_fixed ||| w_hit,
            enemy_king: w_king,
            enemy_bishops: p.white_bishops != 0,
            block: block
          }),
        else: 0

    new = %{
      w_cone: fill_north(s.w_cone, no(b_wall)),
      b_cone: fill_south(s.b_cone, no(w_wall)),
      w_fixed: w_fixed,
      b_fixed: b_fixed,
      w_king: w_king,
      b_king: b_king,
      w_bish: flood(s.w_bish, &diagonal/1, no(block)),
      b_bish: flood(s.b_bish, &diagonal/1, no(block)),
      w_take: w_take,
      b_take: b_take,
      w_guard: w_guard,
      b_guard: b_guard
    }

    if new == s, do: s, else: cycle(p, o, new)
  end

  # Both sides' still bishops, with boxed pieces on the board only.
  defp still(_p, %{wx: 0, bx: 0}, _s, _w_held, _b_held), do: {0, 0}

  defp still(p, _o, s, w_held, b_held) do
    {still_bishops(p.white_bishops, w_held, s.b_king ||| s.b_bish),
     still_bishops(p.black_bishops, b_held, s.w_king ||| s.w_bish)}
  end

  # A piece may step: a step square not held by a fixed pawn, a boxed piece or a still bishop of its
  # colour, or by its frozen king (where the king may be a wall).
  defp piece_steps?(p, o, s, frozen_white, frozen_black) do
    {w_boxed, b_boxed} = boxed(o, s)
    {w_held, b_held} = {s.w_fixed ||| w_boxed, s.b_fixed ||| b_boxed}
    {w_still, b_still} = still(p, o, s, w_held, b_held)
    w_king = if frozen_white and king_wall?(p, true), do: p.white_king, else: 0
    b_king = if frozen_black and king_wall?(p, false), do: p.black_king, else: 0

    (o.ws &&& no(w_held ||| w_still ||| w_king)) != 0 or
      (o.bs &&& no(b_held ||| b_still ||| b_king)) != 0
  end

  # The mating net: can the other side's pawns and bishops catch the king asked about? occ: squares
  # that stand occupied for good besides (the boxed pieces').
  defp net_leaks?(p, s, white, occ) do
    {attack, reach, own_cone, mater, own_bish, twins} =
      if white,
        do:
          {diagonal(s.b_bish) ||| sideways(south(s.b_cone)), s.w_king, s.w_cone, s.b_king,
           s.w_bish, p.white_bishops},
        else:
          {diagonal(s.w_bish) ||| sideways(north(s.w_cone)), s.b_king, s.b_cone, s.w_king,
           s.b_bish, p.black_bishops}

    # never occupied, attacked or next to the mater
    free = no(own_cone ||| occ ||| zone(mater) ||| attack)
    # ... nor reached by the king's own bishops
    spare = free &&& no(own_bish)

    # A king next to a spare square, or with free squares beside it both ways, always has a flight.
    # The second rule counts on at most one of the king's own bishops on the colour of those two
    # squares (the colour opposite the king's): not on the king squares where it has two or more.
    no_pair =
      if(count(twins &&& @dark) > 1, do: no(@dark), else: 0) |||
        if count(twins &&& no(@dark)) > 1, do: @dark, else: 0

    beside = sideways(spare) ||| north(spare) ||| south(spare)
    both_ways = (north(free) ||| south(free)) &&& sideways(free) &&& no(no_pair)
    (attack &&& reach &&& no(beside ||| both_ways)) != 0
  end

  # The check seed: the side to move is in a pawn's check, so its king must step now, to a square it
  # can step to (not its own pawn, not a square an enemy pawn attacks, not next to the enemy king);
  # its reach starts there. Not when it has no such square (that may be a mate now), when one of its
  # pawns can take a checking pawn, or with a bishop on the board. The kings' starting sets.
  defp check_seed(p) do
    {to, takers, checkers} = check_steps(p)

    cond do
      (p.white_bishops ||| p.black_bishops) != 0 or checkers == 0 -> {p.white_king, p.black_king}
      to == 0 or takers != 0 -> {p.white_king, p.black_king}
      p.white_to_move -> {to, p.black_king}
      true -> {p.white_king, to}
    end
  end

  # For the side to move: the squares its king can step to, its pawns that can take a pawn that gives
  # check, and those pawns.
  defp check_steps(p) do
    {k, ek, own, enemy, fwd, back} =
      if p.white_to_move,
        do: {p.white_king, p.black_king, p.white_pawns, p.black_pawns, &north/1, &south/1},
        else: {p.black_king, p.white_king, p.black_pawns, p.white_pawns, &south/1, &north/1}

    checkers = sideways(fwd.(k)) &&& enemy
    to = steps(k) &&& no(own) &&& no(sideways(back.(enemy))) &&& no(steps(ek))
    {to, sideways(back.(checkers)) &&& own, checkers}
  end

  # The stalemate guard: of the owner's fixed pawns `candidates` (which the enemy king may take),
  # those whose capture always stalemates the owner. The owner must have nothing else that moves
  # (every other pawn fixed; no bishop, which the caller sees to). reach: where the owner's king may
  # stand; shut: squares it can never step to (own fixed pawns, squares the enemy's fixed pawns
  # attack); enemy_king: the enemy king's reach; block: squares a bishop's line never crosses.
  defp stalemate_guard(candidates, g) do
    if (g.own &&& no(g.own_fixed)) != 0,
      do: 0,
      else: union(for pawn <- squares(candidates), guarded?(pawn, g), do: pawn)
  end

  defp guarded?(pawn, g) do
    near = steps(pawn)
    # where the enemy king takes from
    from = near &&& g.enemy_king
    # after the capture, the owner's king may not step there
    x = g.shut ||| near ||| pawn

    # the owner's king, not defending the pawn: it has no square to step to, and the capture uncovers
    # no check
    Enum.all?(squares(g.reach &&& no(near ||| pawn)), fn king ->
      (steps(king) &&& no(x)) == 0 and
        not (g.enemy_bishops and ray_meets?(king, g.block ||| pawn, from))
    end)
  end

  # Does a diagonal line from the square `king`, stopped by `block`, meet a square of `o`?
  defp ray_meets?(king, block, o) do
    (rays(king, diagonals(), block &&& no(o)) &&& o) != 0
  end

  # The families of the open pairs at one level: :lock when none of them leaks to the king asked
  # about, :refuted when family A (no pair's pawn has moved) does, :none otherwise.
  defp families(p, gaps, frozen, white) do
    # per pair: the gap, the white pawn below it, the black pawn above it
    pairs = for gap <- squares(gaps), do: {gap, south(gap), north(gap)}

    if length(pairs) > @max_pairs,
      do: :none,
      else: families(p, pairs, frozen, white, 0, 3 ** length(pairs), %{})
  end

  # Family f, then the ones after it; sets: what the families before it left, by number.
  defp families(_p, _pairs, _frozen, _white, last, last, _sets), do: :lock

  defp families(p, pairs, frozen, white, f, last, sets) do
    {inputs, stay} = family(p, pairs, f, sets)
    s = level(p, frozen, inputs)

    cond do
      s == nil ->
        if f == 0, do: :refuted, else: :none

      # The pairs that stay: both pawns must never move.
      Enum.any?(stay, fn {w, b} -> (w &&& s.w_fixed) == 0 or (b &&& s.b_fixed) == 0 end) ->
        :none

      net_leaks?(p, s, white, 0) ->
        if f == 0, do: :refuted, else: :none

      true ->
        families(p, pairs, frozen, white, f + 1, last, Map.put(sets, f, s))
    end
  end

  # Family f: digit i (base 3) says what pair i's pawns have done: 0 neither, 1 the white one stepped
  # into the gap, 2 the black one did. Its sets start from those of the family it is reached from (the
  # same with pair i's pawns in place), minus the gap. The level's inputs, and the pairs that stay.
  defp family(p, pairs, f, sets) do
    empty = %{w_king: 0, b_king: 0, w_take: 0, b_take: 0, w_bish: 0, b_bish: 0}
    first = if f == 0, do: start(p, p.white_king, p.black_king), else: empty
    inputs = %{wp: p.white_pawns, bp: p.black_pawns, v: 0, start: first}

    pairs
    |> Enum.with_index()
    |> Enum.reduce({inputs, []}, fn {{gap, w, b}, i}, {o, stay} ->
      case rem(div(f, 3 ** i), 3) do
        # the gap stays: a wall for both sides' pawns
        0 ->
          {%{o | v: o.v ||| gap}, [{w, b} | stay]}

        1 ->
          start = join(o.start, sets[f - 3 ** i], gap)
          {%{o | wp: (o.wp &&& no(w)) ||| gap, start: start}, stay}

        2 ->
          start = join(o.start, sets[f - 2 * 3 ** i], gap)
          {%{o | bp: (o.bp &&& no(b)) ||| gap, start: start}, stay}
      end
    end)
  end

  defp join(start, r, gap) do
    %{
      w_king: start.w_king ||| (r.w_king &&& no(gap)),
      b_king: start.b_king ||| (r.b_king &&& no(gap)),
      w_take: start.w_take ||| r.w_take,
      b_take: start.b_take ||| r.b_take,
      w_bish: start.w_bish ||| (r.w_bish &&& no(gap)),
      b_bish: start.b_bish ||| (r.b_bish &&& no(gap))
    }
  end

  # With knights, rooks or queens on the board: every one of them must be boxed in by its own pawns
  # and pieces (bishops and the king among them: the level checks that they never move); then the
  # levels, with the boxed pieces as walls and no flight onto their squares.
  defp boxed_lock?(p, white, wx, bx) do
    w_king = if king_wall?(p, true), do: p.white_king, else: 0
    b_king = if king_wall?(p, false), do: p.black_king, else: 0
    w_own = p.white_pawns ||| wx ||| p.white_bishops ||| w_king
    b_own = p.black_pawns ||| bx ||| p.black_bishops ||| b_king
    ws = box_steps(p.white_knights, p.white_rooks ||| p.white_queens, p.white_queens)
    bs = box_steps(p.black_knights, p.black_rooks ||| p.black_queens, p.black_queens)
    inputs = %{wx: wx, bx: bx, ws: ws, bs: bs}

    (ws &&& no(w_own)) == 0 and (bs &&& no(b_own)) == 0 and not p.en_passant and
      Enum.any?(levels(p, wx ||| p.white_bishops, bx ||| p.black_bishops), fn frozen ->
        holds?(p, level(p, frozen, inputs), white, wx ||| bx)
      end)
  end

  # The step squares of one side's knights, rooks (and queens: o) and queens.
  defp box_steps(knights, o, queens) do
    sideways(o) ||| north(o) ||| south(o) ||| diagonal(queens) ||| knight(knights)
  end

  # Has the board a bishop, knight, rook or queen?
  defp pieces?(p) do
    union([
      p.white_bishops ||| p.white_knights ||| p.white_rooks ||| p.white_queens,
      p.black_bishops ||| p.black_knights ||| p.black_rooks ||| p.black_queens
    ]) != 0
  end

  # The stuck mater: the flagged side is to move and, whatever it plays, the mater has no legal move
  # left (kings and pawns only): the game ends at the mater's turn.
  defp mater_stuck?(p, white) do
    if p.white_to_move != white or p.en_passant or pieces?(p) do
      false
    else
      # fwd, back: the flagged side's ahead, behind
      if white,
        do:
          mater_stuck?(
            p.white_pawns,
            p.black_pawns,
            p.white_king,
            p.black_king,
            &north/1,
            &south/1,
            @rank_3
          ),
        else:
          mater_stuck?(
            p.black_pawns,
            p.white_pawns,
            p.black_king,
            p.white_king,
            &south/1,
            &north/1,
            @rank_6
          )
    end
  end

  defp mater_stuck?(fp, mp, fk, mk, fwd, back, third) do
    occ = fp ||| mp ||| fk ||| mk
    f_attack = sideways(fwd.(fp))
    m_attack = sideways(back.(mp))
    single = fwd.(fp) &&& no(occ)
    double = fwd.(single &&& third) &&& no(occ)
    pushes = single ||| double
    near = steps(mk)
    # the flagged king's steps now
    king_to = steps(fk) &&& no(fp) &&& no(m_attack) &&& no(near)
    in_check = (fk &&& m_attack) != 0
    # a pawn may move instead of the king
    stays = pushes != 0 and not in_check

    cond do
      # A mater's pawn with an empty square ahead is never stuck; then only a stalemate now is left
      # to find, which a flagged pawn's push rules out.
      (back.(mp) &&& no(occ)) != 0 and single != 0 -> false
      # 1. the flagged side has no capture
      (f_attack &&& (mp ||| mk)) != 0 -> false
      # mated now
      in_check and king_to == 0 -> false
      # no move, no check: stalemate now
      king_to == 0 and not stays -> true
      true -> no_answer?(fp, mp, fk, mk, fwd, back, m_attack, pushes, double, king_to, stays)
    end
  end

  # Whatever the flagged side plays, has the mater no legal move?
  defp no_answer?(fp, mp, fk, mk, fwd, back, m_attack, pushes, double, king_to, stays) do
    near = steps(mk)
    # The squares next to every square the flagged king may stand on after its move.
    first = if stays, do: steps(fk), else: @all
    cover = Enum.reduce(squares(king_to), first, &(steps(&1) &&& &2))
    blockers = fp ||| mp ||| mk ||| if king_to != 0, do: 0, else: fk
    still = fp &&& back.(fwd.(fp) &&& (fp ||| mp ||| fk ||| mk))

    # 2. the mater's pawns are blocked by men that stay, and attack no flagged pawn
    # 3. every square next to the mater's king: its own pawn, attacked by a flagged pawn that cannot
    #    move now, or next to the flagged king wherever it goes
    # 4. no push lands where a mater's pawn attacks or next to its king, nor lets it take en passant
    (back.(mp) &&& no(blockers)) == 0 and (m_attack &&& fp) == 0 and
      (near &&& no(mp ||| sideways(fwd.(still)) ||| cover)) == 0 and
      (pushes &&& (m_attack ||| near)) == 0 and (double &&& sideways(mp)) == 0
  end

  # The forced step: the side to move is in a pawn's check, with kings and pawns only, and its one
  # legal move is a step of its king. The position after it, or nil.
  defp forced_step(p) do
    {to, takers, checkers} = check_steps(p)

    cond do
      p.en_passant or pieces?(p) or checkers == 0 ->
        nil

      # a pawn may take instead
      count(to) != 1 or takers != 0 ->
        nil

      p.white_to_move ->
        %{p | white_king: to, black_pawns: p.black_pawns &&& no(to), white_to_move: false}

      true ->
        %{p | black_king: to, white_pawns: p.white_pawns &&& no(to), white_to_move: true}
    end
  end

  # --- The stalemated flagged side ---------------------------------------------------------------
  # Men as a tuple of 12 sets: White's pawns, knights, bishops, rooks, queens and king, then Black's.

  defp diagonals, do: [{1, 1}, {-1, 1}, {1, -1}, {-1, -1}]
  defp lines, do: [{1, 0}, {-1, 0}, {0, 1}, {0, -1}]

  # The squares from the square s in the direction (df, dr), up to the first man (included).
  defp ray(s, {df, dr}, occ) do
    square = square_of(s)
    ray(rem(square, 8) + df, div(square, 8) + dr, df, dr, occ)
  end

  defp ray(f, r, df, dr, occ) when f in 0..7 and r in 0..7 do
    t = 1 <<< (8 * r + f)
    if (occ &&& t) != 0, do: t, else: t ||| ray(f + df, r + dr, df, dr, occ)
  end

  defp ray(_f, _r, _df, _dr, _occ), do: 0

  # The squares from each square of s in each of the directions, up to the first man (included).
  defp rays(s, directions, occ) do
    union(for b <- squares(s), direction <- directions, do: ray(b, direction, occ))
  end

  # The men of side (0 White, 1 Black) of a kind, 0 to 5: pawn, knight, bishop, rook, queen, king.
  defp men(m, side, kind), do: elem(m, 6 * side + kind)

  # Every man of side.
  defp men(m, side), do: union(for kind <- 0..5, do: men(m, side, kind))

  # Every square the men of side attack, the board occupied as occ.
  defp attacks(m, side, occ) do
    pawns = if side == 0, do: north(men(m, 0, 0)), else: south(men(m, 1, 0))

    sideways(pawns) ||| knight(men(m, side, 1)) ||| steps(men(m, side, 5)) |||
      rays(men(m, side, 2) ||| men(m, side, 4), diagonals(), occ) |||
      rays(men(m, side, 3) ||| men(m, side, 4), lines(), occ)
  end

  # The legal moves of side, to move, which has a king, pawns and bishops only; a promotion is four
  # moves. ep: the square behind the other side's double step (0: none). A move: from, to, kind, kind
  # after it, a pawn taken en passant, the square a double step passes.
  defp legal_moves(m, side, ep) do
    {own, occ, k} = {men(m, side), men(m, 0) ||| men(m, 1), men(m, side, 5)}
    king_to = steps(k) &&& no(own) &&& no(attacks(m, 1 - side, occ &&& no(k)))
    king_moves = for t <- squares(king_to), do: {k, t, 5, 5, 0, 0}
    {checkers, block, pins} = checks(m, side, own, occ, k)

    evade =
      cond do
        checkers == 0 -> @all
        block != @all -> block
        true -> checkers
      end

    if count(checkers) >= 2,
      do: king_moves,
      else:
        king_moves ++
          bishop_moves(m, side, own, occ, evade, pins) ++
          pawn_moves(m, side, occ, ep, checkers, evade, pins)
  end

  # The checks on the king k of side, the line of the last one from a bishop, rook or queen (every
  # square: none), and the men pinned to the king, each with the line it may move along.
  defp checks(m, side, own, occ, k) do
    o = 1 - side
    ahead = if side == 0, do: north(k), else: south(k)
    near = (sideways(ahead) &&& men(m, o, 0)) ||| (knight(k) &&& men(m, o, 1))

    lines =
      for {directions, kind} <- [{diagonals(), 2}, {lines(), 3}],
          direction <- directions,
          do: {direction, men(m, o, kind) ||| men(m, o, 4)}

    Enum.reduce(lines, {near, @all, %{}}, fn {direction, sliders}, {checkers, block, pins} ->
      r = ray(k, direction, occ)
      first = r &&& occ
      beyond = if (first &&& own) != 0, do: ray(first, direction, occ), else: 0

      cond do
        (first &&& sliders) != 0 -> {checkers ||| first, r, pins}
        (beyond &&& occ &&& sliders) != 0 -> {checkers, block, Map.put(pins, first, r ||| beyond)}
        true -> {checkers, block, pins}
      end
    end)
  end

  defp bishop_moves(m, side, own, occ, evade, pins) do
    for s <- squares(men(m, side, 2)),
        to = rays(s, diagonals(), occ) &&& no(own ||| men(m, 1 - side, 5)) &&& evade,
        t <- squares(to &&& Map.get(pins, s, @all)),
        do: {s, t, 2, 2, 0, 0}
  end

  defp pawn_moves(m, side, occ, ep, checkers, evade, pins) do
    them = men(m, 1 - side) &&& no(men(m, 1 - side, 5))

    {fwd, back, third} =
      if side == 0, do: {&north/1, &south/1, @rank_3}, else: {&south/1, &north/1, @rank_6}

    Enum.flat_map(squares(men(m, side, 0)), fn s ->
      line = Map.get(pins, s, @all)
      one = fwd.(s) &&& no(occ)
      two = fwd.(one &&& third) &&& no(occ) &&& evade &&& line
      hit = sideways(fwd.(s))
      e = hit &&& ep &&& line
      victim = back.(e)

      single =
        for t <- squares((one ||| (hit &&& them)) &&& evade &&& line),
            now <- if((t &&& (@rank_1 ||| @rank_8)) != 0, do: [4, 3, 2, 1], else: [0]),
            do: {s, t, 0, now, 0, 0}

      double = if two != 0, do: [{s, two, 0, 0, 0, one}], else: []

      takes = checkers == 0 or (checkers &&& victim) != 0 or (e &&& evade) != 0
      en_passant = if e != 0 and takes, do: [{s, e, 0, 0, victim, 0}], else: []
      single ++ double ++ en_passant
    end)
  end

  # The men after side plays a move.
  defp play(m, side, {s, t, kind, now, victim, _passed}) do
    m
    |> Tuple.to_list()
    |> Enum.with_index(fn set, i ->
      set = if div(i, 6) == side, do: set, else: set &&& no(t ||| victim)
      set = if i == 6 * side + kind, do: set &&& no(s), else: set
      if i == 6 * side + now, do: set ||| t, else: set
    end)
    |> List.to_tuple()
  end

  # After side plays a move: has the other one no legal move, its king in no check?
  defp stalemates?(m, side, {_, _, _, _, _, passed} = move) do
    q = play(m, side, move)
    other = 1 - side

    (attacks(q, side, men(q, 0) ||| men(q, 1)) &&& men(q, other, 5)) == 0 and
      legal_moves(q, other, passed) == []
  end

  @doc """
  The stalemated flagged side: a king and pawns that, whatever the mater (a king, pawns and
  bishops) plays, is left without a legal move and out of check, a stalemate. With the mater to
  move: it has a legal move, and each one does that. With the flagged side to move: it has
  exactly one legal move (a promotion is four), after which every move of the mater's, if it has
  any, does that (with none, that one move ended the game). Not with an en passant right.
  """
  def stalemated_flagged?(p, white) do
    m =
      {p.white_pawns, p.white_knights, p.white_bishops, p.white_rooks, p.white_queens,
       p.white_king, p.black_pawns, p.black_knights, p.black_bishops, p.black_rooks,
       p.black_queens, p.black_king}

    f = if white, do: 0, else: 1
    o = 1 - f

    others =
      for({side, kinds} <- [{f, 1..4}, {o, [1, 3, 4]}], kind <- kinds, do: men(m, side, kind))

    cond do
      # no game reaches a board without a king, or with the two side by side
      p.white_king == 0 or p.black_king == 0 or (steps(p.white_king) &&& p.black_king) != 0 ->
        false

      p.en_passant or union(others) != 0 ->
        false

      p.white_to_move != white ->
        moves = legal_moves(m, o, 0)
        moves != [] and Enum.all?(moves, &stalemates?(m, o, &1))

      true ->
        case legal_moves(m, f, 0) do
          [{_, _, _, _, _, passed} = move] ->
            q = play(m, f, move)
            Enum.all?(legal_moves(q, o, passed), &stalemates?(q, o, &1))

          _ ->
            false
        end
    end
  end
end
