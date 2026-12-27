# Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
# and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0
# = a1, bit 1 = b1, ..., bit 63 = h8.
#
# Here a set is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): Erlang counts fast on numbers below 2^59, not
# on 64 bits. A loop is a function that calls itself (name_loop1).

defmodule Lock do
  @moduledoc "Which side can never be mated, whatever legal moves are played, because the pawns, kings and bishops are locked."
  import Bitwise
  require Record
  @compile {:inline, bit_lo: 1, bit_hi: 1}

  @bit_lo List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 1 <<< sq, else: 0))
  @bit_hi List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 0, else: 1 <<< (sq - 32)))
  defp bit_lo(sq), do: elem(@bit_lo, sq)
  defp bit_hi(sq), do: elem(@bit_hi, sq)

  # ==== 1. What the lock detector reads ====

  # What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
  Record.defrecordp(:pieces, white_pawns_lo: 0, white_pawns_hi: 0, black_pawns_lo: 0, black_pawns_hi: 0, white_king_lo: 0, white_king_hi: 0, black_king_lo: 0, black_king_hi: 0, white_bishops_lo: 0, white_bishops_hi: 0, black_bishops_lo: 0, black_bishops_hi: 0, others_lo: 0, others_hi: 0, en_passant: false)

  # ==== 2. Bitboards ====

  # Every square of the set and its eight neighbours.
  defp zone(w_lo, w_hi) do
    v_lo = (w_lo ||| (w_lo <<< 8) ||| (w_lo >>> 8) ||| (w_hi <<< 24)) &&& 0xFFFFFFFF
    v_hi = (w_hi ||| (w_hi <<< 8) ||| (w_lo >>> 24) ||| (w_hi >>> 8)) &&& 0xFFFFFFFF
    {v_lo ||| ((v_lo <<< 1) &&& 0xFEFEFEFE) ||| ((v_lo >>> 1) &&& 0x7F7F7F7F), v_hi ||| ((v_hi <<< 1) &&& 0xFEFEFEFE) ||| ((v_hi >>> 1) &&& 0x7F7F7F7F)}
  end

  # ==== 3. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  @ask_white 1
  @ask_black 2
  @ask_both 3

  # What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  # squares where its king's second flight rule does not count (its twin bishops may stand there).
  Record.defrecordp(:census, wp_lo: 0, wp_hi: 0, bp_lo: 0, bp_hi: 0, wk_lo: 0, wk_hi: 0, bk_lo: 0, bk_hi: 0, wb_lo: 0, wb_hi: 0, bb_lo: 0, bb_hi: 0, w_twin_lo: 0, w_twin_hi: 0, b_twin_lo: 0, b_twin_hi: 0)

  # What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  # and the squares that boxed men hold.
  Record.defrecordp(:reach, w_cone_lo: 0, w_cone_hi: 0, b_cone_lo: 0, b_cone_hi: 0, w_king_lo: 0, w_king_hi: 0, b_king_lo: 0, b_king_hi: 0, w_bish_lo: 0, w_bish_hi: 0, b_bish_lo: 0, b_bish_hi: 0, boxed_lo: 0, boxed_hi: 0)

  # Every square reachable from g by steps north (south) through squares of p, in three shifts.
  defp fill_north(g_lo, g_hi, p_lo, p_hi) do
    a_lo = g_lo ||| (p_lo &&& (g_lo <<< 8))
    a_hi = g_hi ||| (p_hi &&& ((g_hi <<< 8) ||| (g_lo >>> 24)))
    q_lo = p_lo &&& (p_lo <<< 8)
    q_hi = p_hi &&& ((p_hi <<< 8) ||| (p_lo >>> 24))
    b_lo = a_lo ||| (q_lo &&& (a_lo <<< 16))
    b_hi = a_hi ||| (q_hi &&& ((a_hi <<< 16) ||| (a_lo >>> 16)))
    r_hi = q_hi &&& ((q_hi <<< 16) ||| (q_lo >>> 16))
    {b_lo, b_hi ||| (r_hi &&& b_lo)}
  end

  defp fill_south(g_lo, g_hi, p_lo, p_hi) do
    a_lo = g_lo ||| (p_lo &&& ((g_lo >>> 8) ||| (g_hi <<< 24)))
    a_hi = g_hi ||| (p_hi &&& (g_hi >>> 8))
    q_lo = p_lo &&& ((p_lo >>> 8) ||| (p_hi <<< 24))
    q_hi = p_hi &&& (p_hi >>> 8)
    b_lo = a_lo ||| (q_lo &&& ((a_lo >>> 16) ||| (a_hi <<< 16)))
    b_hi = a_hi ||| (q_hi &&& (a_hi >>> 16))
    r_lo = q_lo &&& ((q_lo >>> 16) ||| (q_hi <<< 16))
    {b_lo ||| (r_lo &&& b_hi), b_hi}
  end

  # The king's reach from k through the squares of m.
  defp fill_king(k_lo, k_hi, m_lo, m_hi) do
    not_a_lo = m_lo &&& 0xFEFEFEFE
    not_a_hi = m_hi &&& 0xFEFEFEFE
    not_h_lo = m_lo &&& 0x7F7F7F7F
    not_h_hi = m_hi &&& 0x7F7F7F7F
    last_lo = 0
    last_hi = 0
    w_lo = k_lo
    w_hi = k_hi
    fill_king_loop1(m_lo, m_hi, not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi)
  end

  defp fill_king_loop1(m_lo, m_hi, not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi) do
    if w_lo != last_lo or w_hi != last_hi do
      v_lo = (w_lo ||| (w_lo <<< 8) ||| (w_lo >>> 8) ||| (w_hi <<< 24)) &&& 0xFFFFFFFF
      v_hi = (w_hi ||| (w_hi <<< 8) ||| (w_lo >>> 24) ||| (w_hi >>> 8)) &&& 0xFFFFFFFF
      last_lo = w_lo
      last_hi = w_hi
      w_lo = w_lo ||| (v_lo &&& m_lo) ||| ((v_lo <<< 1) &&& not_a_lo) ||| ((v_lo >>> 1) &&& not_h_lo)
      w_hi = w_hi ||| (v_hi &&& m_hi) ||| ((v_hi <<< 1) &&& not_a_hi) ||| ((v_hi >>> 1) &&& not_h_hi)
      fill_king_loop1(m_lo, m_hi, not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi)
    else
      {w_lo, w_hi}
    end
  end

  # The bishops' reach from b through the squares of m.
  defp fill_bishops(b_lo, b_hi, m_lo, m_hi) do
    not_a_lo = m_lo &&& 0xFEFEFEFE
    not_a_hi = m_hi &&& 0xFEFEFEFE
    not_h_lo = m_lo &&& 0x7F7F7F7F
    not_h_hi = m_hi &&& 0x7F7F7F7F
    last_lo = 0
    last_hi = 0
    w_lo = b_lo
    w_hi = b_hi
    fill_bishops_loop1(not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi)
  end

  defp fill_bishops_loop1(not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi) do
    if w_lo != last_lo or w_hi != last_hi do
      v_lo = ((w_lo <<< 8) ||| (w_lo >>> 8) ||| (w_hi <<< 24)) &&& 0xFFFFFFFF
      v_hi = ((w_hi <<< 8) ||| (w_lo >>> 24) ||| (w_hi >>> 8)) &&& 0xFFFFFFFF
      last_lo = w_lo
      last_hi = w_hi
      w_lo = w_lo ||| ((v_lo <<< 1) &&& not_a_lo) ||| ((v_lo >>> 1) &&& not_h_lo)
      w_hi = w_hi ||| ((v_hi <<< 1) &&& not_a_hi) ||| ((v_hi >>> 1) &&& not_h_hi)
      fill_bishops_loop1(not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi)
    else
      {w_lo, w_hi}
    end
  end

  # Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  # at most one; the king squares where it may not be used.
  defp twin_squares(b_lo, b_hi) do
    dark_lo = b_lo &&& 0xAA55AA55
    dark_hi = b_hi &&& 0xAA55AA55
    light_lo = b_lo &&& 0x55AA55AA
    light_hi = b_hi &&& 0x55AA55AA
    t20 = ((dark_lo &&& (dark_lo - 1)) ||| if(dark_lo != 0, do: dark_hi, else: dark_hi &&& (dark_hi - 1))) != 0
    t21 = ((light_lo &&& (light_lo - 1)) ||| if(light_lo != 0, do: light_hi, else: light_hi &&& (light_hi - 1))) != 0
    {if(t20, do: 0x55AA55AA, else: 0) ||| if(t21, do: 0xAA55AA55, else: 0), if(t20, do: 0x55AA55AA, else: 0) ||| if(t21, do: 0xAA55AA55, else: 0)}
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  defp net_catches(hits_lo, hits_hi, king_lo, king_hi, bishops_lo, bishops_hi, cone_lo, cone_hi, mater_lo, mater_hi, boxed_lo, boxed_hi, twins_lo, twins_hi) do
    {t22, t23} = zone(mater_lo, mater_hi)
    free_lo = bnot(cone_lo ||| boxed_lo ||| t22 ||| hits_lo) &&& 0xFFFFFFFF
    free_hi = bnot(cone_hi ||| boxed_hi ||| t23 ||| hits_hi) &&& 0xFFFFFFFF
    spare_lo = free_lo &&& bnot(bishops_lo)
    spare_hi = free_hi &&& bnot(bishops_hi)
    two_lo = ((free_lo <<< 8) ||| (free_lo >>> 8) ||| (free_hi <<< 24)) &&& (((free_lo <<< 1) &&& 0xFEFEFEFE) ||| ((free_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(twins_lo)
    two_hi = ((free_hi <<< 8) ||| (free_lo >>> 24) ||| (free_hi >>> 8)) &&& (((free_hi <<< 1) &&& 0xFEFEFEFE) ||| ((free_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(twins_hi)
    ((hits_lo &&& king_lo &&& bnot(((spare_lo <<< 1) &&& 0xFEFEFEFE) ||| ((spare_lo >>> 1) &&& 0x7F7F7F7F) ||| (spare_lo <<< 8) ||| (spare_lo >>> 8) ||| (spare_hi <<< 24) ||| two_lo)) ||| (hits_hi &&& king_hi &&& bnot(((spare_hi <<< 1) &&& 0xFEFEFEFE) ||| ((spare_hi >>> 1) &&& 0x7F7F7F7F) ||| (spare_hi <<< 8) ||| (spare_lo >>> 24) ||| (spare_hi >>> 8) ||| two_hi))) != 0
  end

  # Of the sides in ask, those whose king the net can catch.
  defp net_leaks_to(c, s, ask) do
    leaks = 0
    leaks =
      if (ask &&& @ask_white) != 0 do
        t2_lo = ((reach(s, :b_bish_lo) <<< 8) ||| (reach(s, :b_bish_lo) >>> 8) ||| (reach(s, :b_bish_hi) <<< 24)) &&& 0xFFFFFFFF
        t2_hi = ((reach(s, :b_bish_hi) <<< 8) ||| (reach(s, :b_bish_lo) >>> 24) ||| (reach(s, :b_bish_hi) >>> 8)) &&& 0xFFFFFFFF
        t3_lo = ((reach(s, :b_cone_lo) >>> 8) ||| (reach(s, :b_cone_hi) <<< 24)) &&& 0xFFFFFFFF
        t3_hi = reach(s, :b_cone_hi) >>> 8
        hits_lo = ((t2_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t2_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t3_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t3_lo >>> 1) &&& 0x7F7F7F7F)
        hits_hi = ((t2_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t2_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t3_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t3_hi >>> 1) &&& 0x7F7F7F7F)
        if net_catches(hits_lo, hits_hi, reach(s, :w_king_lo), reach(s, :w_king_hi), reach(s, :w_bish_lo), reach(s, :w_bish_hi), reach(s, :w_cone_lo), reach(s, :w_cone_hi), reach(s, :b_king_lo), reach(s, :b_king_hi), reach(s, :boxed_lo), reach(s, :boxed_hi), census(c, :w_twin_lo), census(c, :w_twin_hi)) do
          leaks ||| @ask_white
        else
          leaks
        end
      else
        leaks
      end
    leaks =
      if (ask &&& @ask_black) != 0 do
        t4_lo = ((reach(s, :w_bish_lo) <<< 8) ||| (reach(s, :w_bish_lo) >>> 8) ||| (reach(s, :w_bish_hi) <<< 24)) &&& 0xFFFFFFFF
        t4_hi = ((reach(s, :w_bish_hi) <<< 8) ||| (reach(s, :w_bish_lo) >>> 24) ||| (reach(s, :w_bish_hi) >>> 8)) &&& 0xFFFFFFFF
        t5_lo = (reach(s, :w_cone_lo) <<< 8) &&& 0xFFFFFFFF
        t5_hi = ((reach(s, :w_cone_hi) <<< 8) ||| (reach(s, :w_cone_lo) >>> 24)) &&& 0xFFFFFFFF
        hits_lo = ((t4_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t4_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t5_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t5_lo >>> 1) &&& 0x7F7F7F7F)
        hits_hi = ((t4_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t4_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t5_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t5_hi >>> 1) &&& 0x7F7F7F7F)
        if net_catches(hits_lo, hits_hi, reach(s, :b_king_lo), reach(s, :b_king_hi), reach(s, :b_bish_lo), reach(s, :b_bish_hi), reach(s, :b_cone_lo), reach(s, :b_cone_hi), reach(s, :w_king_lo), reach(s, :w_king_hi), reach(s, :boxed_lo), reach(s, :boxed_hi), census(c, :b_twin_lo), census(c, :b_twin_hi)) do
          leaks ||| @ask_black
        else
          leaks
        end
      else
        leaks
      end
    leaks
  end

  # One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  defp lock_level(c) do
    out = reach()
    wp_lo = census(c, :wp_lo)
    wp_hi = census(c, :wp_hi)
    bp_lo = census(c, :bp_lo)
    bp_hi = census(c, :bp_hi)
    {t25, t26} = fill_north(wp_lo, wp_hi, bnot(bp_lo &&& bnot(census(c, :wk_lo))) &&& 0xFFFFFFFF, bnot(bp_hi &&& bnot(census(c, :wk_hi))) &&& 0xFFFFFFFF)
    t6_lo = t25
    t6_hi = t26
    {t27, t28} = fill_south(bp_lo, bp_hi, bnot(wp_lo &&& bnot(census(c, :bk_lo))) &&& 0xFFFFFFFF, bnot(wp_hi &&& bnot(census(c, :bk_hi))) &&& 0xFFFFFFFF)
    t7_lo = t27
    t7_hi = t28
    t29 = ((t6_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t6_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t7_lo &&& 0x000000FF) ||| ((t29 <<< 8) &&& t7_lo) ||| (t6_hi &&& 0xFF000000) ||| ((((((t6_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t6_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t29 >>> 24)) &&& t7_hi)) != 0 do
      {false, out}
    else
      w_fixed_lo = wp_lo
      w_fixed_hi = wp_hi
      b_fixed_lo = bp_lo
      b_fixed_hi = bp_hi
      w_king_lo = census(c, :wk_lo)
      w_king_hi = census(c, :wk_hi)
      b_king_lo = census(c, :bk_lo)
      b_king_hi = census(c, :bk_hi)
      w_take_lo = census(c, :wk_lo)
      w_take_hi = census(c, :wk_hi)
      b_take_lo = census(c, :bk_lo)
      b_take_hi = census(c, :bk_hi)
      w_wall_lo = 0xFFFFFFFF
      w_wall_hi = 0xFFFFFFFF
      b_wall_lo = 0xFFFFFFFF
      b_wall_hi = 0xFFFFFFFF
      changed = true
      {w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi} = lock_level_loop1(wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, changed)
      {w_cone_lo, w_cone_hi} = fill_north(wp_lo, wp_hi, bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
      {b_cone_lo, b_cone_hi} = fill_south(bp_lo, bp_hi, bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
      w_bish_lo = census(c, :wb_lo)
      w_bish_hi = census(c, :wb_hi)
      b_bish_lo = census(c, :bb_lo)
      b_bish_hi = census(c, :bb_hi)
      t44 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
      if ((b_cone_lo &&& 0x000000FF) ||| ((t44 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t44 >>> 24)) &&& b_cone_hi)) != 0 do
        {false, out}
      else
        if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
          open_lo = bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF
          open_hi = bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF
          {t45, t46} = fill_bishops(w_bish_lo, w_bish_hi, open_lo, open_hi)
          w_bish_lo = t45
          w_bish_hi = t46
          {t47, t48} = fill_bishops(b_bish_lo, b_bish_hi, open_lo, open_hi)
          b_bish_lo = t47
          b_bish_hi = t48
          # a bishop meets a pawn's path
          t12_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t12_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
          t13_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t13_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
          if (((((t12_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t12_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t13_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t13_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t12_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t12_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t13_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t13_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
            {false, out}
          else
            lock_level_next1(out, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi)
          end
        else
          lock_level_next1(out, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi)
        end
      end
    end
  end

  defp lock_level_next1(out, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi) do
    out = reach(out, w_cone_lo: w_cone_lo, w_cone_hi: w_cone_hi, b_cone_lo: b_cone_lo, b_cone_hi: b_cone_hi, w_king_lo: w_king_lo, w_king_hi: w_king_hi, b_king_lo: b_king_lo, b_king_hi: b_king_hi, w_bish_lo: w_bish_lo, w_bish_hi: w_bish_hi, b_bish_lo: b_bish_lo, b_bish_hi: b_bish_hi, boxed_lo: 0, boxed_hi: 0)
    {true, out}
  end

  defp lock_level_loop1(wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, changed) do
    if changed do
      w_wall_before_lo = w_wall_lo
      w_wall_before_hi = w_wall_hi
      b_wall_before_lo = b_wall_lo
      b_wall_before_hi = b_wall_hi
      w_wall_lo = wp_lo &&& bnot(b_take_lo)
      w_wall_hi = wp_hi &&& bnot(b_take_hi)
      b_wall_lo = bp_lo &&& bnot(w_take_lo)
      b_wall_hi = bp_hi &&& bnot(w_take_hi)
      t30 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t30 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t30 >>> 8)
      t31 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t31 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t31 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        {w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi}
      else
        w_lo = w_king_lo
        w_hi = w_king_hi
        b_lo = b_king_lo
        b_hi = b_king_hi
        t8_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t8_hi = bf_hi >>> 8
        w_open_lo = bnot(wf_lo ||| ((t8_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t8_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        w_open_hi = bnot(wf_hi ||| ((t8_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t8_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        t9_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t9_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
        b_open_lo = bnot(bf_lo ||| ((t9_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t9_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        b_open_hi = bnot(bf_hi ||| ((t9_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t9_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        {t32, t33} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
        w_lo = t32
        w_hi = t33
        {t34, t35} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
        b_lo = t34
        b_hi = t35
        t10_lo = b_take_lo ||| b_lo
        t10_hi = b_take_hi ||| b_hi
        {t36, t37} = fill_south(t10_lo &&& bnot(b_wall_lo), t10_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
        bt_lo = (t10_lo ||| (t36 >>> 8) ||| (t37 <<< 24)) &&& 0xFFFFFFFF
        bt_hi = t10_hi ||| (t37 >>> 8)
        t11_lo = w_take_lo ||| w_lo
        t11_hi = w_take_hi ||| w_hi
        {t38, t39} = fill_north(t11_lo &&& bnot(w_wall_lo), t11_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
        wt_lo = (t11_lo ||| (t38 <<< 8)) &&& 0xFFFFFFFF
        wt_hi = (t11_hi ||| (t39 <<< 8) ||| (t38 >>> 24)) &&& 0xFFFFFFFF
        changed = wf_lo != w_fixed_lo or wf_hi != w_fixed_hi or bf_lo != b_fixed_lo or bf_hi != b_fixed_hi or w_lo != w_king_lo or w_hi != w_king_hi or b_lo != b_king_lo or b_hi != b_king_hi or bt_lo != b_take_lo or bt_hi != b_take_hi or wt_lo != w_take_lo or wt_hi != w_take_hi
        w_fixed_lo = wf_lo
        w_fixed_hi = wf_hi
        b_fixed_lo = bf_lo
        b_fixed_hi = bf_hi
        w_king_lo = w_lo
        w_king_hi = w_hi
        b_king_lo = b_lo
        b_king_hi = b_hi
        w_take_lo = wt_lo
        w_take_hi = wt_hi
        b_take_lo = bt_lo
        b_take_hi = bt_hi
        lock_level_loop1(wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, changed)
      end
    else
      {w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi}
    end
  end

  # Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  # bishops of one side on one colour.
  defp lock_census(c, ask) do
    if (census(c, :w_twin_lo) ||| census(c, :b_twin_lo) ||| census(c, :w_twin_hi) ||| census(c, :b_twin_hi)) != 0 do
      0
    else
      {t59, s} = lock_level(c)
      if not t59, do: 0, else: ask &&& bnot(net_leaks_to(c, s, ask))
    end
  end

  # ==== 4. The answers ====

  # No game reaches a board without both kings, or with the two side by side.
  defp kings_stand(p) do
    if (pieces(p, :white_king_lo) ||| pieces(p, :white_king_hi)) == 0 or (pieces(p, :black_king_lo) ||| pieces(p, :black_king_hi)) == 0 or ((pieces(p, :white_king_lo) &&& (pieces(p, :white_king_lo) - 1)) ||| if(pieces(p, :white_king_lo) != 0, do: pieces(p, :white_king_hi), else: pieces(p, :white_king_hi) &&& (pieces(p, :white_king_hi) - 1))) != 0 or ((pieces(p, :black_king_lo) &&& (pieces(p, :black_king_lo) - 1)) ||| if(pieces(p, :black_king_lo) != 0, do: pieces(p, :black_king_hi), else: pieces(p, :black_king_hi) &&& (pieces(p, :black_king_hi) - 1))) != 0 do
      false
    else
      {t49, t50} = zone(pieces(p, :white_king_lo), pieces(p, :white_king_hi))
      ((t49 &&& pieces(p, :black_king_lo)) ||| (t50 &&& pieces(p, :black_king_hi))) == 0
    end
  end

  # Of the sides in ask, those the lock proves.
  defp proven_sides(p, ask) do
    if (pieces(p, :others_lo) ||| pieces(p, :others_hi)) != 0 or pieces(p, :en_passant) or not kings_stand(p) do
      0
    else
      c = census()
      c = census(c, wp_lo: pieces(p, :white_pawns_lo), wp_hi: pieces(p, :white_pawns_hi), bp_lo: pieces(p, :black_pawns_lo), bp_hi: pieces(p, :black_pawns_hi), wk_lo: pieces(p, :white_king_lo), wk_hi: pieces(p, :white_king_hi), bk_lo: pieces(p, :black_king_lo), bk_hi: pieces(p, :black_king_hi), wb_lo: pieces(p, :white_bishops_lo), wb_hi: pieces(p, :white_bishops_hi), bb_lo: pieces(p, :black_bishops_lo), bb_hi: pieces(p, :black_bishops_hi))
      {t51, t52} = twin_squares(census(c, :wb_lo), census(c, :wb_hi))
      c = census(c, w_twin_lo: t51, w_twin_hi: t52)
      {t53, t54} = twin_squares(census(c, :bb_lo), census(c, :bb_hi))
      c = census(c, b_twin_lo: t53, b_twin_hi: t54)
      lock_census(c, ask)
    end
  end

  # Can White (white = true) or Black never be mated, by the lock detector?
  def cannot_be_mated?(p, white) do
    proven_sides(p, if(white, do: @ask_white, else: @ask_black)) != 0
  end

  # Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def never_mated(p) do
    proven_sides(p, @ask_both)
  end

  # ==== 5. A FEN's pieces ====

  # The first byte of the text's next field from i on: past what is left of this one, and the spaces.
  defp next_field(text, n, i) do
    i = next_field_loop1(text, n, i)
    next_field_loop2(text, n, i)
  end

  defp next_field_loop2(text, n, i) do
    if i < n and elem(text, i) == ?\s do
      i = i + 1
      next_field_loop2(text, n, i)
    else
      i
    end
  end

  defp next_field_loop1(text, n, i) do
    if i < n and elem(text, i) != ?\s do
      i = i + 1
      next_field_loop1(text, n, i)
    else
      i
    end
  end

  # One man of a FEN, on the squares sq.
  defp put_man(p, c, sq_lo, sq_hi) do
    if c == ?P do
      p = pieces(p, white_pawns_lo: pieces(p, :white_pawns_lo) ||| sq_lo)
      pieces(p, white_pawns_hi: pieces(p, :white_pawns_hi) ||| sq_hi)
    else
      if c == ?p do
        p = pieces(p, black_pawns_lo: pieces(p, :black_pawns_lo) ||| sq_lo)
        pieces(p, black_pawns_hi: pieces(p, :black_pawns_hi) ||| sq_hi)
      else
        if c == ?K do
          p = pieces(p, white_king_lo: pieces(p, :white_king_lo) ||| sq_lo)
          pieces(p, white_king_hi: pieces(p, :white_king_hi) ||| sq_hi)
        else
          if c == ?k do
            p = pieces(p, black_king_lo: pieces(p, :black_king_lo) ||| sq_lo)
            pieces(p, black_king_hi: pieces(p, :black_king_hi) ||| sq_hi)
          else
            if c == ?B do
              p = pieces(p, white_bishops_lo: pieces(p, :white_bishops_lo) ||| sq_lo)
              pieces(p, white_bishops_hi: pieces(p, :white_bishops_hi) ||| sq_hi)
            else
              if c == ?b do
                p = pieces(p, black_bishops_lo: pieces(p, :black_bishops_lo) ||| sq_lo)
                pieces(p, black_bishops_hi: pieces(p, :black_bishops_hi) ||| sq_hi)
              else
                p = pieces(p, others_lo: pieces(p, :others_lo) ||| sq_lo)
                pieces(p, others_hi: pieces(p, :others_hi) ||| sq_hi)
              end
            end
          end
        end
      end
    end
  end

  # The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
  defp read_board(p, text, n) do
    i = 0
    rank = 7
    file = 0
    {p, i} = read_board_loop1(p, text, n, i, rank, file)
    {next_field(text, n, i), p}
  end

  defp read_board_loop1(p, text, n, i, rank, file) do
    if i < n and elem(text, i) != ?\s do
      c = elem(text, i)
      i = i + 1
      if c == ?/ do
        rank = rank - 1
        file = 0
        read_board_loop1(p, text, n, i, rank, file)
      else
        if c >= ?1 and c <= ?8 do
          file = file + (c - ?0)
          read_board_loop1(p, text, n, i, rank, file)
        else
          p =
            if rank >= 0 and file < 8 do
              t55 = 8 * rank + file
              put_man(p, c, bit_lo(t55), bit_hi(t55))
            else
              p
            end
          file = file + 1
          read_board_loop1(p, text, n, i, rank, file)
        end
      end
    else
      {p, i}
    end
  end

  # The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  # a pawn can capture onto it.
  defp read_fields(p, text, n, from) do
    white = from >= n or elem(text, from) != ?b
    i = next_field(text, n, from)
    i = next_field(text, n, i)
    if i + 1 >= n do
      p
    else
      target_file = elem(text, i) - ?a
      target_rank = elem(text, i + 1) - ?1
      if target_file < 0 or target_file > 7 or target_rank < 0 or target_rank > 7 do
        p
      else
        t56 = 8 * target_rank + target_file
        target_lo = bit_lo(t56)
        target_hi = bit_hi(t56)
        {t57, t58} = if(white, do: (t14_lo = ((target_lo >>> 8) ||| (target_hi <<< 24)) &&& 0xFFFFFFFF; t14_hi = target_hi >>> 8; {(((t14_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t14_lo >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :white_pawns_lo), (((t14_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t14_hi >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :white_pawns_hi)}), else: (t15_lo = (target_lo <<< 8) &&& 0xFFFFFFFF; t15_hi = ((target_hi <<< 8) ||| (target_lo >>> 24)) &&& 0xFFFFFFFF; {(((t15_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t15_lo >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :black_pawns_lo), (((t15_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t15_hi >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :black_pawns_hi)}))
        pieces(p, en_passant: (t57 ||| t58) != 0)
      end
    end
  end

  defp read_pieces(p, text, n) do
    {t60, p} = read_board(p, text, n)
    from = t60
    read_fields(p, text, n, from)
  end

  @doc "The pieces of a FEN. The en passant square counts only if a pawn can capture onto it."
  def from_fen(fen), do: read_pieces(pieces(), List.to_tuple(:binary.bin_to_list(fen)), byte_size(fen))

  @doc """
  The same from your own bitboards, integers of 64 bits: `Lock.new(white_king: 1 <<< 4, black_king: 1 <<< 60, white_pawns: 0xFF00)`.
  The sets are white_pawns, black_pawns, white_king, black_king, white_bishops, black_bishops, others;
  true or false are en_passant.
  """
  def new(fields) do
    Enum.reduce(fields, pieces(), fn
      {:white_pawns, w}, p -> pieces(p, white_pawns_lo: w &&& 0xFFFFFFFF, white_pawns_hi: w >>> 32)
      {:black_pawns, w}, p -> pieces(p, black_pawns_lo: w &&& 0xFFFFFFFF, black_pawns_hi: w >>> 32)
      {:white_king, w}, p -> pieces(p, white_king_lo: w &&& 0xFFFFFFFF, white_king_hi: w >>> 32)
      {:black_king, w}, p -> pieces(p, black_king_lo: w &&& 0xFFFFFFFF, black_king_hi: w >>> 32)
      {:white_bishops, w}, p -> pieces(p, white_bishops_lo: w &&& 0xFFFFFFFF, white_bishops_hi: w >>> 32)
      {:black_bishops, w}, p -> pieces(p, black_bishops_lo: w &&& 0xFFFFFFFF, black_bishops_hi: w >>> 32)
      {:others, w}, p -> pieces(p, others_lo: w &&& 0xFFFFFFFF, others_hi: w >>> 32)
      {:en_passant, yes}, p -> pieces(p, en_passant: yes)
    end)
  end
end
