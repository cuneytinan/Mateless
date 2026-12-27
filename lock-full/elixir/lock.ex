# Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
# pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
# integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
#
# Here a set is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): Erlang counts fast on numbers below 2^59, not
# on 64 bits. A loop is a function that calls itself (name_loop1).

defmodule Lock do
  @moduledoc "Which side can never be mated, whatever legal moves are played, because the pawns, kings and bishops are locked."
  import Bitwise
  require Record
  @compile {:inline, lsb32: 1, lsb: 2, pop: 2, count32: 1, bit_lo: 1, bit_hi: 1, knight_from: 1, king_from: 1}

  @bit_lo List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 1 <<< sq, else: 0))
  @bit_hi List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 0, else: 1 <<< (sq - 32)))
  defp bit_lo(sq), do: elem(@bit_lo, sq)
  defp bit_hi(sq), do: elem(@bit_hi, sq)

  @lsb_of List.to_tuple(for r <- 0..36, do: Enum.find(0..31, 0, &(rem(1 <<< &1, 37) == r)))
  # The lowest square of a set that is not empty; the set without it; how many squares a set has.
  defp lsb32(w), do: elem(@lsb_of, rem(w &&& -w, 37))
  defp lsb(lo, hi), do: if(lo != 0, do: lsb32(lo), else: 32 + lsb32(hi))
  defp pop(lo, hi), do: if(lo != 0, do: {lo &&& (lo - 1), hi}, else: {0, hi &&& (hi - 1)})

  defp count32(w) do
    w = w - ((w >>> 1) &&& 0x55555555)
    w = (w &&& 0x33333333) + ((w >>> 2) &&& 0x33333333)
    (((w + (w >>> 4)) &&& 0x0F0F0F0F) * 0x01010101) >>> 24 &&& 0xFF
  end

  defp count(lo, hi), do: count32(lo) + count32(hi)

  # ==== 1. What the lock detector reads ====

  # What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
  Record.defrecordp(:pieces, white_pawns_lo: 0, white_pawns_hi: 0, black_pawns_lo: 0, black_pawns_hi: 0, white_king_lo: 0, white_king_hi: 0, black_king_lo: 0, black_king_hi: 0, white_bishops_lo: 0, white_bishops_hi: 0, black_bishops_lo: 0, black_bishops_hi: 0, white_knights_lo: 0, white_knights_hi: 0, black_knights_lo: 0, black_knights_hi: 0, white_rooks_lo: 0, white_rooks_hi: 0, black_rooks_lo: 0, black_rooks_hi: 0, white_queens_lo: 0, white_queens_hi: 0, black_queens_lo: 0, black_queens_hi: 0, white_to_move: false, en_passant: false, white_castles: false, black_castles: false)

  # ==== 2. Pieces, colours, squares ====

  # A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  @black 0
  @white 8
  @pawn 1
  @king 2
  @queen 3
  @knight 4
  @rook 5
  @bishop 6
  @no_square -1

  # ==== 3. Bitboards ====

  # Every square of the set and its eight neighbours.
  defp zone(w_lo, w_hi) do
    v_lo = (w_lo ||| (w_lo <<< 8) ||| (w_lo >>> 8) ||| (w_hi <<< 24)) &&& 0xFFFFFFFF
    v_hi = (w_hi ||| (w_hi <<< 8) ||| (w_lo >>> 24) ||| (w_hi >>> 8)) &&& 0xFFFFFFFF
    {v_lo ||| ((v_lo <<< 1) &&& 0xFEFEFEFE) ||| ((v_lo >>> 1) &&& 0x7F7F7F7F), v_hi ||| ((v_hi <<< 1) &&& 0xFEFEFEFE) ||| ((v_hi >>> 1) &&& 0x7F7F7F7F)}
  end

  # The squares a knight and a king step to.
  @knight_from {
    {0x20400, 0x0}, {0x50800, 0x0}, {0xA1100, 0x0}, {0x142200, 0x0},
    {0x284400, 0x0}, {0x508800, 0x0}, {0xA01000, 0x0}, {0x402000, 0x0},
    {0x2040004, 0x0}, {0x5080008, 0x0}, {0xA110011, 0x0}, {0x14220022, 0x0},
    {0x28440044, 0x0}, {0x50880088, 0x0}, {0xA0100010, 0x0}, {0x40200020, 0x0},
    {0x4000402, 0x2}, {0x8000805, 0x5}, {0x1100110A, 0xA}, {0x22002214, 0x14},
    {0x44004428, 0x28}, {0x88008850, 0x50}, {0x100010A0, 0xA0}, {0x20002040, 0x40},
    {0x40200, 0x204}, {0x80500, 0x508}, {0x110A00, 0xA11}, {0x221400, 0x1422},
    {0x442800, 0x2844}, {0x885000, 0x5088}, {0x10A000, 0xA010}, {0x204000, 0x4020},
    {0x4020000, 0x20400}, {0x8050000, 0x50800}, {0x110A0000, 0xA1100}, {0x22140000, 0x142200},
    {0x44280000, 0x284400}, {0x88500000, 0x508800}, {0x10A00000, 0xA01000}, {0x20400000, 0x402000},
    {0x2000000, 0x2040004}, {0x5000000, 0x5080008}, {0xA000000, 0xA110011}, {0x14000000, 0x14220022},
    {0x28000000, 0x28440044}, {0x50000000, 0x50880088}, {0xA0000000, 0xA0100010}, {0x40000000, 0x40200020},
    {0x0, 0x4000402}, {0x0, 0x8000805}, {0x0, 0x1100110A}, {0x0, 0x22002214},
    {0x0, 0x44004428}, {0x0, 0x88008850}, {0x0, 0x100010A0}, {0x0, 0x20002040},
    {0x0, 0x40200}, {0x0, 0x80500}, {0x0, 0x110A00}, {0x0, 0x221400},
    {0x0, 0x442800}, {0x0, 0x885000}, {0x0, 0x10A000}, {0x0, 0x204000}
  }
  defp knight_from(sq), do: elem(@knight_from, sq)

  @king_from {
    {0x302, 0x0}, {0x705, 0x0}, {0xE0A, 0x0}, {0x1C14, 0x0},
    {0x3828, 0x0}, {0x7050, 0x0}, {0xE0A0, 0x0}, {0xC040, 0x0},
    {0x30203, 0x0}, {0x70507, 0x0}, {0xE0A0E, 0x0}, {0x1C141C, 0x0},
    {0x382838, 0x0}, {0x705070, 0x0}, {0xE0A0E0, 0x0}, {0xC040C0, 0x0},
    {0x3020300, 0x0}, {0x7050700, 0x0}, {0xE0A0E00, 0x0}, {0x1C141C00, 0x0},
    {0x38283800, 0x0}, {0x70507000, 0x0}, {0xE0A0E000, 0x0}, {0xC040C000, 0x0},
    {0x2030000, 0x3}, {0x5070000, 0x7}, {0xA0E0000, 0xE}, {0x141C0000, 0x1C},
    {0x28380000, 0x38}, {0x50700000, 0x70}, {0xA0E00000, 0xE0}, {0x40C00000, 0xC0},
    {0x3000000, 0x302}, {0x7000000, 0x705}, {0xE000000, 0xE0A}, {0x1C000000, 0x1C14},
    {0x38000000, 0x3828}, {0x70000000, 0x7050}, {0xE0000000, 0xE0A0}, {0xC0000000, 0xC040},
    {0x0, 0x30203}, {0x0, 0x70507}, {0x0, 0xE0A0E}, {0x0, 0x1C141C},
    {0x0, 0x382838}, {0x0, 0x705070}, {0x0, 0xE0A0E0}, {0x0, 0xC040C0},
    {0x0, 0x3020300}, {0x0, 0x7050700}, {0x0, 0xE0A0E00}, {0x0, 0x1C141C00},
    {0x0, 0x38283800}, {0x0, 0x70507000}, {0x0, 0xE0A0E000}, {0x0, 0xC040C000},
    {0x0, 0x2030000}, {0x0, 0x5070000}, {0x0, 0xA0E0000}, {0x0, 0x141C0000},
    {0x0, 0x28380000}, {0x0, 0x50700000}, {0x0, 0xA0E00000}, {0x0, 0x40C00000}
  }
  defp king_from(sq), do: elem(@king_from, sq)

  # Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
  defp bishops_see(from_lo, from_hi, occ_lo, occ_hi) do
    open_lo = bnot(occ_lo) &&& 0xFFFFFFFF
    open_hi = bnot(occ_hi) &&& 0xFFFFFFFF
    seen_lo = 0
    seen_hi = 0
    ne_lo = from_lo
    ne_hi = from_hi
    nw_lo = from_lo
    nw_hi = from_hi
    se_lo = from_lo
    se_hi = from_hi
    sw_lo = from_lo
    sw_hi = from_hi
    bishops_see_loop1(open_lo, open_hi, seen_lo, seen_hi, ne_lo, ne_hi, nw_lo, nw_hi, se_lo, se_hi, sw_lo, sw_hi)
  end

  defp bishops_see_loop1(open_lo, open_hi, seen_lo, seen_hi, ne_lo, ne_hi, nw_lo, nw_hi, se_lo, se_hi, sw_lo, sw_hi) do
    if (ne_lo ||| nw_lo ||| se_lo ||| sw_lo ||| ne_hi ||| nw_hi ||| se_hi ||| sw_hi) != 0 do
      ne_hi = ((ne_hi <<< 9) ||| (ne_lo >>> 23)) &&& 0xFEFEFEFE
      ne_lo = (ne_lo <<< 9) &&& 0xFEFEFEFE
      nw_hi = ((nw_hi <<< 7) ||| (nw_lo >>> 25)) &&& 0x7F7F7F7F
      nw_lo = (nw_lo <<< 7) &&& 0x7F7F7F7F
      se_lo = ((se_lo >>> 7) ||| (se_hi <<< 25)) &&& 0xFEFEFEFE
      se_hi = (se_hi >>> 7) &&& 0xFEFEFEFE
      sw_lo = ((sw_lo >>> 9) ||| (sw_hi <<< 23)) &&& 0x7F7F7F7F
      sw_hi = (sw_hi >>> 9) &&& 0x7F7F7F7F
      seen_lo = seen_lo ||| ne_lo ||| nw_lo ||| se_lo ||| sw_lo
      seen_hi = seen_hi ||| ne_hi ||| nw_hi ||| se_hi ||| sw_hi
      ne_lo = ne_lo &&& open_lo
      ne_hi = ne_hi &&& open_hi
      nw_lo = nw_lo &&& open_lo
      nw_hi = nw_hi &&& open_hi
      se_lo = se_lo &&& open_lo
      se_hi = se_hi &&& open_hi
      sw_lo = sw_lo &&& open_lo
      sw_hi = sw_hi &&& open_hi
      bishops_see_loop1(open_lo, open_hi, seen_lo, seen_hi, ne_lo, ne_hi, nw_lo, nw_hi, se_lo, se_hi, sw_lo, sw_hi)
    else
      {seen_lo, seen_hi}
    end
  end

  defp rooks_see(from_lo, from_hi, occ_lo, occ_hi) do
    open_lo = bnot(occ_lo) &&& 0xFFFFFFFF
    open_hi = bnot(occ_hi) &&& 0xFFFFFFFF
    seen_lo = 0
    seen_hi = 0
    n_lo = from_lo
    n_hi = from_hi
    s_lo = from_lo
    s_hi = from_hi
    e_lo = from_lo
    e_hi = from_hi
    w_lo = from_lo
    w_hi = from_hi
    rooks_see_loop1(open_lo, open_hi, seen_lo, seen_hi, n_lo, n_hi, s_lo, s_hi, e_lo, e_hi, w_lo, w_hi)
  end

  defp rooks_see_loop1(open_lo, open_hi, seen_lo, seen_hi, n_lo, n_hi, s_lo, s_hi, e_lo, e_hi, w_lo, w_hi) do
    if (n_lo ||| s_lo ||| e_lo ||| w_lo ||| n_hi ||| s_hi ||| e_hi ||| w_hi) != 0 do
      n_hi = ((n_hi <<< 8) ||| (n_lo >>> 24)) &&& 0xFFFFFFFF
      n_lo = (n_lo <<< 8) &&& 0xFFFFFFFF
      s_lo = ((s_lo >>> 8) ||| (s_hi <<< 24)) &&& 0xFFFFFFFF
      s_hi = s_hi >>> 8
      e_lo = (e_lo <<< 1) &&& 0xFEFEFEFE
      e_hi = (e_hi <<< 1) &&& 0xFEFEFEFE
      w_lo = (w_lo >>> 1) &&& 0x7F7F7F7F
      w_hi = (w_hi >>> 1) &&& 0x7F7F7F7F
      seen_lo = seen_lo ||| n_lo ||| s_lo ||| e_lo ||| w_lo
      seen_hi = seen_hi ||| n_hi ||| s_hi ||| e_hi ||| w_hi
      n_lo = n_lo &&& open_lo
      n_hi = n_hi &&& open_hi
      s_lo = s_lo &&& open_lo
      s_hi = s_hi &&& open_hi
      e_lo = e_lo &&& open_lo
      e_hi = e_hi &&& open_hi
      w_lo = w_lo &&& open_lo
      w_hi = w_hi &&& open_hi
      rooks_see_loop1(open_lo, open_hi, seen_lo, seen_hi, n_lo, n_hi, s_lo, s_hi, e_lo, e_hi, w_lo, w_hi)
    else
      {seen_lo, seen_hi}
    end
  end

  defp bishop_from(sq, occ_lo, occ_hi) do
    bishops_see(bit_lo(sq), bit_hi(sq), occ_lo, occ_hi)
  end

  defp rook_from(sq, occ_lo, occ_hi) do
    rooks_see(bit_lo(sq), bit_hi(sq), occ_lo, occ_hi)
  end

  # Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
  defp sliders_on(sq, occ_lo, occ_hi, bishops_lo, bishops_hi, rooks_lo, rooks_hi) do
    seen_lo = 0
    seen_hi = 0
    {seen_lo, seen_hi} =
      if (bishops_lo ||| bishops_hi) != 0 do
        {t84, t85} = bishop_from(sq, occ_lo, occ_hi)
        seen_lo = t84 &&& bishops_lo
        seen_hi = t85 &&& bishops_hi
        {seen_lo, seen_hi}
      else
        {seen_lo, seen_hi}
      end
    {seen_lo, seen_hi} =
      if (rooks_lo ||| rooks_hi) != 0 do
        {t86, t87} = rook_from(sq, occ_lo, occ_hi)
        seen_lo = seen_lo ||| (t86 &&& rooks_lo)
        seen_hi = seen_hi ||| (t87 &&& rooks_hi)
        {seen_lo, seen_hi}
      else
        {seen_lo, seen_hi}
      end
    {seen_lo, seen_hi}
  end

  defp snipers_on(sq, bishops_lo, bishops_hi, rooks_lo, rooks_hi) do
    sliders_on(sq, 0, 0, bishops_lo, bishops_hi, rooks_lo, rooks_hi)
  end

  # The squares strictly between a and b on one line, and the whole line through them.
  defp squares_between(a, b) do
    {slant_lo, slant_hi} = bishop_from(a, bit_lo(b), bit_hi(b))
    if ((slant_lo &&& bit_lo(b)) ||| (slant_hi &&& bit_hi(b))) != 0 do
      {t92, t93} = bishop_from(b, bit_lo(a), bit_hi(a))
      {slant_lo &&& t92, slant_hi &&& t93}
    else
      {t94, t95} = rook_from(a, bit_lo(b), bit_hi(b))
      {t96, t97} = rook_from(b, bit_lo(a), bit_hi(a))
      {t94 &&& t96, t95 &&& t97}
    end
  end

  defp line_through(a, b) do
    {slant_lo, slant_hi} = bishop_from(a, 0, 0)
    {t106, t107} = if(((slant_lo &&& bit_lo(b)) ||| (slant_hi &&& bit_hi(b))) != 0, do: ({t100, t101} = bishop_from(b, 0, 0); {slant_lo &&& t100, slant_hi &&& t101}), else: ({t102, t103} = rook_from(a, 0, 0); {t104, t105} = rook_from(b, 0, 0); {t102 &&& t104, t103 &&& t105}))
    {t106 ||| bit_lo(a) ||| bit_lo(b), t107 ||| bit_hi(a) ||| bit_hi(b)}
  end

  # ==== 4. Attacks ====

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  defp attacks_of(bb, by, occ_lo, occ_hi) do
    {t112, t113} = if(by == @white, do: ({t108, t109} = elem(bb, by ||| @pawn); t4_lo = (t108 <<< 8) &&& 0xFFFFFFFF; t4_hi = ((t109 <<< 8) ||| (t108 >>> 24)) &&& 0xFFFFFFFF; {((t4_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t4_lo >>> 1) &&& 0x7F7F7F7F), ((t4_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t4_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t110, t111} = elem(bb, by ||| @pawn); t5_lo = ((t110 >>> 8) ||| (t111 <<< 24)) &&& 0xFFFFFFFF; t5_hi = t111 >>> 8; {((t5_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t5_lo >>> 1) &&& 0x7F7F7F7F), ((t5_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t5_hi >>> 1) &&& 0x7F7F7F7F)}))
    {t114, t115} = elem(bb, by ||| @king)
    {t116, t117} = king_from(lsb(t114, t115))
    a_lo = t112 ||| t116
    a_hi = t113 ||| t117
    {n_lo, n_hi} = elem(bb, by ||| @knight)
    {a_lo, a_hi} =
      if (n_lo ||| n_hi) != 0 do
        one_lo = ((n_lo <<< 1) &&& 0xFEFEFEFE) ||| ((n_lo >>> 1) &&& 0x7F7F7F7F)
        one_hi = ((n_hi <<< 1) &&& 0xFEFEFEFE) ||| ((n_hi >>> 1) &&& 0x7F7F7F7F)
        two_lo = ((n_lo <<< 2) &&& 0xFCFCFCFC) ||| ((n_lo >>> 2) &&& 0x3F3F3F3F)
        two_hi = ((n_hi <<< 2) &&& 0xFCFCFCFC) ||| ((n_hi >>> 2) &&& 0x3F3F3F3F)
        a_lo = (a_lo ||| (one_lo <<< 16) ||| (one_lo >>> 16) ||| (one_hi <<< 16) ||| (two_lo <<< 8) ||| (two_lo >>> 8) ||| (two_hi <<< 24)) &&& 0xFFFFFFFF
        a_hi = (a_hi ||| (one_hi <<< 16) ||| (one_lo >>> 16) ||| (one_hi >>> 16) ||| (two_hi <<< 8) ||| (two_lo >>> 24) ||| (two_hi >>> 8)) &&& 0xFFFFFFFF
        {a_lo, a_hi}
      else
        {a_lo, a_hi}
      end
    {t120, t121} = elem(bb, by ||| @rook)
    {t122, t123} = elem(bb, by ||| @queen)
    r_lo = t120 ||| t122
    r_hi = t121 ||| t123
    {t124, t125} = elem(bb, by ||| @bishop)
    {t126, t127} = elem(bb, by ||| @queen)
    b_lo = t124 ||| t126
    b_hi = t125 ||| t127
    {a_lo, a_hi} =
      if (r_lo ||| r_hi) != 0 do
        {t128, t129} = rooks_see(r_lo, r_hi, occ_lo, occ_hi)
        a_lo = a_lo ||| t128
        a_hi = a_hi ||| t129
        {a_lo, a_hi}
      else
        {a_lo, a_hi}
      end
    {a_lo, a_hi} =
      if (b_lo ||| b_hi) != 0 do
        {t130, t131} = bishops_see(b_lo, b_hi, occ_lo, occ_hi)
        a_lo = a_lo ||| t130
        a_hi = a_hi ||| t131
        {a_lo, a_hi}
      else
        {a_lo, a_hi}
      end
    {a_lo, a_hi}
  end

  # ==== 5. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  @ask_white 1
  @ask_black 2
  @ask_both 3

  # What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  # squares where its king's second flight rule does not count (its twin bishops may stand there).
  Record.defrecordp(:census, wp_lo: 0, wp_hi: 0, bp_lo: 0, bp_hi: 0, wk_lo: 0, wk_hi: 0, bk_lo: 0, bk_hi: 0, wb_lo: 0, wb_hi: 0, bb_lo: 0, bb_hi: 0, w_twin_lo: 0, w_twin_hi: 0, b_twin_lo: 0, b_twin_hi: 0, side: 0)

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
    t136 = ((dark_lo &&& (dark_lo - 1)) ||| if(dark_lo != 0, do: dark_hi, else: dark_hi &&& (dark_hi - 1))) != 0
    t137 = ((light_lo &&& (light_lo - 1)) ||| if(light_lo != 0, do: light_hi, else: light_hi &&& (light_hi - 1))) != 0
    {if(t136, do: 0x55AA55AA, else: 0) ||| if(t137, do: 0xAA55AA55, else: 0), if(t136, do: 0x55AA55AA, else: 0) ||| if(t137, do: 0xAA55AA55, else: 0)}
  end

  defp take_census(b, side, c) do
    c = census(c, side: side)
    {t138, t139} = elem(b, @white ||| @pawn)
    c = census(c, wp_lo: t138, wp_hi: t139)
    {t140, t141} = elem(b, @black ||| @pawn)
    c = census(c, bp_lo: t140, bp_hi: t141)
    {t142, t143} = elem(b, @white ||| @king)
    c = census(c, wk_lo: t142, wk_hi: t143)
    {t144, t145} = elem(b, @black ||| @king)
    c = census(c, bk_lo: t144, bk_hi: t145)
    {t146, t147} = elem(b, @white ||| @bishop)
    c = census(c, wb_lo: t146, wb_hi: t147)
    {t148, t149} = elem(b, @black ||| @bishop)
    c = census(c, bb_lo: t148, bb_hi: t149)
    {t150, t151} = twin_squares(census(c, :wb_lo), census(c, :wb_hi))
    c = census(c, w_twin_lo: t150, w_twin_hi: t151)
    {t152, t153} = twin_squares(census(c, :bb_lo), census(c, :bb_hi))
    census(c, b_twin_lo: t152, b_twin_hi: t153)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  defp net_catches(hits_lo, hits_hi, king_lo, king_hi, bishops_lo, bishops_hi, cone_lo, cone_hi, mater_lo, mater_hi, boxed_lo, boxed_hi, twins_lo, twins_hi) do
    {t154, t155} = zone(mater_lo, mater_hi)
    free_lo = bnot(cone_lo ||| boxed_lo ||| t154 ||| hits_lo) &&& 0xFFFFFFFF
    free_hi = bnot(cone_hi ||| boxed_hi ||| t155 ||| hits_hi) &&& 0xFFFFFFFF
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
        t6_lo = ((reach(s, :b_bish_lo) <<< 8) ||| (reach(s, :b_bish_lo) >>> 8) ||| (reach(s, :b_bish_hi) <<< 24)) &&& 0xFFFFFFFF
        t6_hi = ((reach(s, :b_bish_hi) <<< 8) ||| (reach(s, :b_bish_lo) >>> 24) ||| (reach(s, :b_bish_hi) >>> 8)) &&& 0xFFFFFFFF
        t7_lo = ((reach(s, :b_cone_lo) >>> 8) ||| (reach(s, :b_cone_hi) <<< 24)) &&& 0xFFFFFFFF
        t7_hi = reach(s, :b_cone_hi) >>> 8
        hits_lo = ((t6_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t6_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t7_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t7_lo >>> 1) &&& 0x7F7F7F7F)
        hits_hi = ((t6_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t6_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t7_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t7_hi >>> 1) &&& 0x7F7F7F7F)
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
        t8_lo = ((reach(s, :w_bish_lo) <<< 8) ||| (reach(s, :w_bish_lo) >>> 8) ||| (reach(s, :w_bish_hi) <<< 24)) &&& 0xFFFFFFFF
        t8_hi = ((reach(s, :w_bish_hi) <<< 8) ||| (reach(s, :w_bish_lo) >>> 24) ||| (reach(s, :w_bish_hi) >>> 8)) &&& 0xFFFFFFFF
        t9_lo = (reach(s, :w_cone_lo) <<< 8) &&& 0xFFFFFFFF
        t9_hi = ((reach(s, :w_cone_hi) <<< 8) ||| (reach(s, :w_cone_lo) >>> 24)) &&& 0xFFFFFFFF
        hits_lo = ((t8_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t8_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t9_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t9_lo >>> 1) &&& 0x7F7F7F7F)
        hits_hi = ((t8_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t8_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t9_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t9_hi >>> 1) &&& 0x7F7F7F7F)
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

  # The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
  # ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
  # enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
  # `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
  # squares it can never step to; block: squares a bishop's line never crosses.
  defp diagonal_meets(from, block_lo, block_hi, squares_lo, squares_hi) do
    {t157, t158} = bishop_from(from, block_lo, block_hi)
    ((t157 &&& squares_lo) ||| (t158 &&& squares_hi)) != 0
  end

  defp stalemate_guard(taken_lo, taken_hi, reach_lo, reach_hi, shut_lo, shut_hi, enemy_king_lo, enemy_king_hi, enemy_bishops, block_lo, block_hi) do
    guard_lo = 0
    guard_hi = 0
    stalemate_guard_loop1(taken_lo, taken_hi, reach_lo, reach_hi, shut_lo, shut_hi, enemy_king_lo, enemy_king_hi, enemy_bishops, block_lo, block_hi, guard_lo, guard_hi)
  end

  defp stalemate_guard_loop1(taken_lo, taken_hi, reach_lo, reach_hi, shut_lo, shut_hi, enemy_king_lo, enemy_king_hi, enemy_bishops, block_lo, block_hi, guard_lo, guard_hi) do
    if (taken_lo ||| taken_hi) != 0 do
      sq = lsb(taken_lo, taken_hi)
      pawn_lo = bit_lo(sq)
      pawn_hi = bit_hi(sq)
      {near_lo, near_hi} = king_from(sq)
      from_lo = near_lo &&& enemy_king_lo
      from_hi = near_hi &&& enemy_king_hi
      kings_lo = reach_lo &&& bnot(near_lo ||| pawn_lo)
      kings_hi = reach_hi &&& bnot(near_hi ||| pawn_hi)
      closed_lo = shut_lo ||| near_lo ||| pawn_lo
      closed_hi = shut_hi ||| near_hi ||| pawn_hi
      held = true
      {taken_lo, taken_hi} = pop(taken_lo, taken_hi)
      held = stalemate_guard_loop2(enemy_bishops, block_lo, block_hi, pawn_lo, pawn_hi, from_lo, from_hi, kings_lo, kings_hi, closed_lo, closed_hi, held)
      if held do
        guard_lo = guard_lo ||| pawn_lo
        guard_hi = guard_hi ||| pawn_hi
        stalemate_guard_loop1(taken_lo, taken_hi, reach_lo, reach_hi, shut_lo, shut_hi, enemy_king_lo, enemy_king_hi, enemy_bishops, block_lo, block_hi, guard_lo, guard_hi)
      else
        stalemate_guard_loop1(taken_lo, taken_hi, reach_lo, reach_hi, shut_lo, shut_hi, enemy_king_lo, enemy_king_hi, enemy_bishops, block_lo, block_hi, guard_lo, guard_hi)
      end
    else
      {guard_lo, guard_hi}
    end
  end

  defp stalemate_guard_loop2(enemy_bishops, block_lo, block_hi, pawn_lo, pawn_hi, from_lo, from_hi, kings_lo, kings_hi, closed_lo, closed_hi, held) do
    if (kings_lo ||| kings_hi) != 0 and held do
      k = lsb(kings_lo, kings_hi)
      {kings_lo, kings_hi} = pop(kings_lo, kings_hi)
      {t161, t162} = king_from(k)
      if ((t161 &&& bnot(closed_lo)) ||| (t162 &&& bnot(closed_hi))) != 0 do
        held = false
        stalemate_guard_loop2(enemy_bishops, block_lo, block_hi, pawn_lo, pawn_hi, from_lo, from_hi, kings_lo, kings_hi, closed_lo, closed_hi, held)
      else
        if enemy_bishops and diagonal_meets(k, block_lo ||| pawn_lo, block_hi ||| pawn_hi, from_lo, from_hi) do
          held = false
          stalemate_guard_loop2(enemy_bishops, block_lo, block_hi, pawn_lo, pawn_hi, from_lo, from_hi, kings_lo, kings_hi, closed_lo, closed_hi, held)
        else
          stalemate_guard_loop2(enemy_bishops, block_lo, block_hi, pawn_lo, pawn_hi, from_lo, from_hi, kings_lo, kings_hi, closed_lo, closed_hi, held)
        end
      end
    else
      held
    end
  end

  # The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
  # squares it can step to: those, or its own square when the rule does not apply (no step at all, a
  # pawn that can take the checking one, a bishop on the board).
  defp check_seed(c) do
    white = census(c, :side) == @white
    king_lo = if(white, do: census(c, :wk_lo), else: census(c, :bk_lo))
    king_hi = if(white, do: census(c, :wk_hi), else: census(c, :bk_hi))
    enemy_lo = if(white, do: census(c, :bk_lo), else: census(c, :wk_lo))
    enemy_hi = if(white, do: census(c, :bk_hi), else: census(c, :wk_hi))
    own_lo = if(white, do: census(c, :wp_lo), else: census(c, :bp_lo))
    own_hi = if(white, do: census(c, :wp_hi), else: census(c, :bp_hi))
    pawns_lo = if(white, do: census(c, :bp_lo), else: census(c, :wp_lo))
    pawns_hi = if(white, do: census(c, :bp_hi), else: census(c, :wp_hi))
    if (census(c, :wb_lo) ||| census(c, :bb_lo) ||| census(c, :wb_hi) ||| census(c, :bb_hi)) != 0 do
      {king_lo, king_hi}
    else
      {t163, t164} = if(white, do: (t10_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t10_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t10_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t10_lo >>> 1) &&& 0x7F7F7F7F), ((t10_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t10_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t11_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t11_hi = king_hi >>> 8; {((t11_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t11_lo >>> 1) &&& 0x7F7F7F7F), ((t11_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t11_hi >>> 1) &&& 0x7F7F7F7F)}))
      checking_lo = t163 &&& pawns_lo
      checking_hi = t164 &&& pawns_hi
      if (checking_lo ||| checking_hi) == 0 do
        {king_lo, king_hi}
      else
        {t165, t166} = king_from(lsb(king_lo, king_hi))
        {t167, t168} = if(not white, do: (t12_lo = (pawns_lo <<< 8) &&& 0xFFFFFFFF; t12_hi = ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t12_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t12_lo >>> 1) &&& 0x7F7F7F7F), ((t12_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t12_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t13_lo = ((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF; t13_hi = pawns_hi >>> 8; {((t13_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t13_lo >>> 1) &&& 0x7F7F7F7F), ((t13_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t13_hi >>> 1) &&& 0x7F7F7F7F)}))
        {t169, t170} = king_from(lsb(enemy_lo, enemy_hi))
        steps_lo = t165 &&& bnot(own_lo) &&& bnot(t167) &&& bnot(t169)
        steps_hi = t166 &&& bnot(own_hi) &&& bnot(t168) &&& bnot(t170)
        if (steps_lo ||| steps_hi) == 0 or ({t171, t172} = if(not white, do: (t14_lo = (checking_lo <<< 8) &&& 0xFFFFFFFF; t14_hi = ((checking_hi <<< 8) ||| (checking_lo >>> 24)) &&& 0xFFFFFFFF; {((t14_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t14_lo >>> 1) &&& 0x7F7F7F7F), ((t14_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t14_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t15_lo = ((checking_lo >>> 8) ||| (checking_hi <<< 24)) &&& 0xFFFFFFFF; t15_hi = checking_hi >>> 8; {((t15_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t15_lo >>> 1) &&& 0x7F7F7F7F), ((t15_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t15_hi >>> 1) &&& 0x7F7F7F7F)})); ((t171 &&& own_lo) ||| (t172 &&& own_hi)) != 0) do
          {king_lo, king_hi}
        else
          {steps_lo, steps_hi}
        end
      end
    end
  end

  # One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  defp lock_level(c, frozen_lo, frozen_hi) do
    out = reach()
    wp_lo = census(c, :wp_lo)
    wp_hi = census(c, :wp_hi)
    bp_lo = census(c, :bp_lo)
    bp_hi = census(c, :bp_hi)
    wk_lo = census(c, :wk_lo)
    wk_hi = census(c, :wk_hi)
    bk_lo = census(c, :bk_lo)
    bk_hi = census(c, :bk_hi)
    white_frozen = frozen_lo == wk_lo and frozen_hi == wk_hi
    black_frozen = frozen_lo == bk_lo and frozen_hi == bk_hi
    {t173, t174} = fill_north(wp_lo, wp_hi, bnot((bp_lo &&& bnot(wk_lo)) ||| frozen_lo) &&& 0xFFFFFFFF, bnot((bp_hi &&& bnot(wk_hi)) ||| frozen_hi) &&& 0xFFFFFFFF)
    t16_lo = t173
    t16_hi = t174
    {t175, t176} = fill_south(bp_lo, bp_hi, bnot((wp_lo &&& bnot(bk_lo)) ||| frozen_lo) &&& 0xFFFFFFFF, bnot((wp_hi &&& bnot(bk_hi)) ||| frozen_hi) &&& 0xFFFFFFFF)
    t17_lo = t175
    t17_hi = t176
    t177 = ((t16_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t16_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t17_lo &&& 0x000000FF) ||| ((t177 <<< 8) &&& t17_lo) ||| (t16_hi &&& 0xFF000000) ||| ((((((t16_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t16_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t177 >>> 24)) &&& t17_hi)) != 0 do
      {false, out}
    else
      {t180, t181} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
      near_white_lo = t180
      near_white_hi = t181
      {t184, t185} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
      near_black_lo = t184
      near_black_hi = t185
      {t188, t189} = if((frozen_lo ||| frozen_hi) == 0 and census(c, :side) == @white, do: check_seed(c), else: {wk_lo, wk_hi})
      w_seed_lo = t188
      w_seed_hi = t189
      {t192, t193} = if((frozen_lo ||| frozen_hi) == 0 and census(c, :side) == @black, do: check_seed(c), else: {bk_lo, bk_hi})
      b_seed_lo = t192
      b_seed_hi = t193
      w_fixed_lo = wp_lo
      w_fixed_hi = wp_hi
      b_fixed_lo = bp_lo
      b_fixed_hi = bp_hi
      w_king_lo = w_seed_lo
      w_king_hi = w_seed_hi
      b_king_lo = b_seed_lo
      b_king_hi = b_seed_hi
      w_take_lo = w_seed_lo
      w_take_hi = w_seed_hi
      b_take_lo = b_seed_lo
      b_take_hi = b_seed_hi
      w_wall_lo = 0xFFFFFFFF
      w_wall_hi = 0xFFFFFFFF
      b_wall_lo = 0xFFFFFFFF
      b_wall_hi = 0xFFFFFFFF
      w_guard_lo = 0xFFFFFFFF
      w_guard_hi = 0xFFFFFFFF
      b_guard_lo = 0xFFFFFFFF
      b_guard_hi = 0xFFFFFFFF
      changed = true
      lock_level_loop1(c, frozen_lo, frozen_hi, out, wp_lo, wp_hi, bp_lo, bp_hi, wk_lo, wk_hi, bk_lo, bk_hi, white_frozen, black_frozen, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi, changed)
    end
  end

  defp lock_level_loop1(c, frozen_lo, frozen_hi, out, wp_lo, wp_hi, bp_lo, bp_hi, wk_lo, wk_hi, bk_lo, bk_hi, white_frozen, black_frozen, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi, changed) do
    if changed do
      w_wall_before_lo = w_wall_lo
      w_wall_before_hi = w_wall_hi
      b_wall_before_lo = b_wall_lo
      b_wall_before_hi = b_wall_hi
      w_wall_lo = (wp_lo &&& bnot(b_take_lo &&& bnot(w_guard_lo))) ||| frozen_lo
      w_wall_hi = (wp_hi &&& bnot(b_take_hi &&& bnot(w_guard_hi))) ||| frozen_hi
      b_wall_lo = (bp_lo &&& bnot(w_take_lo &&& bnot(b_guard_lo))) ||| frozen_lo
      b_wall_hi = (bp_hi &&& bnot(w_take_hi &&& bnot(b_guard_hi))) ||| frozen_hi
      t194 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t194 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t194 >>> 8)
      t195 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t195 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t195 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        lock_level_next1(c, out, wp_lo, wp_hi, bp_lo, bp_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi)
      else
        t18_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t18_hi = bf_hi >>> 8
        b_hits_lo = ((t18_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t18_lo >>> 1) &&& 0x7F7F7F7F)
        b_hits_hi = ((t18_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t18_hi >>> 1) &&& 0x7F7F7F7F)
        t19_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t19_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
        w_hits_lo = ((t19_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t19_lo >>> 1) &&& 0x7F7F7F7F)
        w_hits_hi = ((t19_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t19_hi >>> 1) &&& 0x7F7F7F7F)
        w_lo = w_king_lo
        w_hi = w_king_hi
        b_lo = b_king_lo
        b_hi = b_king_hi
        w_open_lo = bnot(wf_lo ||| b_hits_lo ||| near_black_lo) &&& 0xFFFFFFFF
        w_open_hi = bnot(wf_hi ||| b_hits_hi ||| near_black_hi) &&& 0xFFFFFFFF
        b_open_lo = bnot(bf_lo ||| w_hits_lo ||| near_white_lo) &&& 0xFFFFFFFF
        b_open_hi = bnot(bf_hi ||| w_hits_hi ||| near_white_hi) &&& 0xFFFFFFFF
        {t196, t197} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
        w_lo = t196
        w_hi = t197
        {t198, t199} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
        b_lo = t198
        b_hi = t199
        if (white_frozen and (w_lo != wk_lo or w_hi != wk_hi)) or (black_frozen and (b_lo != bk_lo or b_hi != bk_hi)) do
          {false, out}   # the frozen king can move
        else
          t20_lo = b_take_lo ||| b_lo
          t20_hi = b_take_hi ||| b_hi
          {t200, t201} = fill_south(t20_lo &&& bnot(b_wall_lo), t20_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
          bt_lo = (t20_lo ||| (t200 >>> 8) ||| (t201 <<< 24)) &&& 0xFFFFFFFF
          bt_hi = t20_hi ||| (t201 >>> 8)
          t21_lo = w_take_lo ||| w_lo
          t21_hi = w_take_hi ||| w_hi
          {t202, t203} = fill_north(t21_lo &&& bnot(w_wall_lo), t21_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
          wt_lo = (t21_lo ||| (t202 <<< 8)) &&& 0xFFFFFFFF
          wt_hi = (t21_hi ||| (t203 <<< 8) ||| (t202 >>> 24)) &&& 0xFFFFFFFF
          block_lo = wf_lo ||| bf_lo
          block_hi = wf_hi ||| bf_hi
          w_taken_lo = wp_lo &&& bt_lo &&& wf_lo
          w_taken_hi = wp_hi &&& bt_hi &&& wf_hi
          b_taken_lo = bp_lo &&& wt_lo &&& bf_lo
          b_taken_hi = bp_hi &&& wt_hi &&& bf_hi
          wg_lo = 0
          wg_hi = 0
          bg_lo = 0
          bg_hi = 0
          {wg_lo, wg_hi} =
            if (census(c, :wb_lo) ||| census(c, :wb_hi)) == 0 and (w_taken_lo ||| w_taken_hi) != 0 and wp_lo == wf_lo and wp_hi == wf_hi do
              {t204, t205} = stalemate_guard(w_taken_lo, w_taken_hi, w_lo, w_hi, wf_lo ||| b_hits_lo, wf_hi ||| b_hits_hi, b_lo, b_hi, (census(c, :bb_lo) ||| census(c, :bb_hi)) != 0, block_lo, block_hi)
              wg_lo = t204
              wg_hi = t205
              {wg_lo, wg_hi}
            else
              {wg_lo, wg_hi}
            end
          {bg_lo, bg_hi} =
            if (census(c, :bb_lo) ||| census(c, :bb_hi)) == 0 and (b_taken_lo ||| b_taken_hi) != 0 and bp_lo == bf_lo and bp_hi == bf_hi do
              {t206, t207} = stalemate_guard(b_taken_lo, b_taken_hi, b_lo, b_hi, bf_lo ||| w_hits_lo, bf_hi ||| w_hits_hi, w_lo, w_hi, (census(c, :wb_lo) ||| census(c, :wb_hi)) != 0, block_lo, block_hi)
              bg_lo = t206
              bg_hi = t207
              {bg_lo, bg_hi}
            else
              {bg_lo, bg_hi}
            end
          changed = wg_lo != w_guard_lo or wg_hi != w_guard_hi or bg_lo != b_guard_lo or bg_hi != b_guard_hi or wf_lo != w_fixed_lo or wf_hi != w_fixed_hi or bf_lo != b_fixed_lo or bf_hi != b_fixed_hi or w_lo != w_king_lo or w_hi != w_king_hi or b_lo != b_king_lo or b_hi != b_king_hi or bt_lo != b_take_lo or bt_hi != b_take_hi or wt_lo != w_take_lo or wt_hi != w_take_hi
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
          w_guard_lo = wg_lo
          w_guard_hi = wg_hi
          b_guard_lo = bg_lo
          b_guard_hi = bg_hi
          lock_level_loop1(c, frozen_lo, frozen_hi, out, wp_lo, wp_hi, bp_lo, bp_hi, wk_lo, wk_hi, bk_lo, bk_hi, white_frozen, black_frozen, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi, changed)
        end
      end
    else
      lock_level_next1(c, out, wp_lo, wp_hi, bp_lo, bp_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi)
    end
  end

  defp lock_level_next1(c, out, wp_lo, wp_hi, bp_lo, bp_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi) do
    {w_king_lo, w_king_hi, b_king_lo, b_king_hi} =
      if (w_guard_lo ||| b_guard_lo ||| w_guard_hi ||| b_guard_hi) != 0 do
        t22_lo = ((b_fixed_lo >>> 8) ||| (b_fixed_hi <<< 24)) &&& 0xFFFFFFFF
        t22_hi = b_fixed_hi >>> 8
        w_open_lo = bnot(w_fixed_lo ||| ((t22_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t22_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo ||| (bp_lo &&& b_guard_lo)) &&& 0xFFFFFFFF
        w_open_hi = bnot(w_fixed_hi ||| ((t22_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t22_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi ||| (bp_hi &&& b_guard_hi)) &&& 0xFFFFFFFF
        t23_lo = (w_fixed_lo <<< 8) &&& 0xFFFFFFFF
        t23_hi = ((w_fixed_hi <<< 8) ||| (w_fixed_lo >>> 24)) &&& 0xFFFFFFFF
        b_open_lo = bnot(b_fixed_lo ||| ((t23_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t23_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo ||| (wp_lo &&& w_guard_lo)) &&& 0xFFFFFFFF
        b_open_hi = bnot(b_fixed_hi ||| ((t23_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t23_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi ||| (wp_hi &&& w_guard_hi)) &&& 0xFFFFFFFF
        w_king_lo = w_seed_lo
        w_king_hi = w_seed_hi
        b_king_lo = b_seed_lo
        b_king_hi = b_seed_hi
        {t208, t209} = fill_king(w_king_lo, w_king_hi, w_open_lo, w_open_hi)
        w_king_lo = t208
        w_king_hi = t209
        {t210, t211} = fill_king(b_king_lo, b_king_hi, b_open_lo, b_open_hi)
        b_king_lo = t210
        b_king_hi = t211
        {w_king_lo, w_king_hi, b_king_lo, b_king_hi}
      else
        {w_king_lo, w_king_hi, b_king_lo, b_king_hi}
      end
    {w_cone_lo, w_cone_hi} = fill_north(wp_lo, wp_hi, bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
    {b_cone_lo, b_cone_hi} = fill_south(bp_lo, bp_hi, bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
    w_bish_lo = census(c, :wb_lo)
    w_bish_hi = census(c, :wb_hi)
    b_bish_lo = census(c, :bb_lo)
    b_bish_hi = census(c, :bb_hi)
    t216 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t216 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t216 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, out}
    else
      if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
        open_lo = bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF
        open_hi = bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF
        {t217, t218} = fill_bishops(w_bish_lo, w_bish_hi, open_lo, open_hi)
        w_bish_lo = t217
        w_bish_hi = t218
        {t219, t220} = fill_bishops(b_bish_lo, b_bish_hi, open_lo, open_hi)
        b_bish_lo = t219
        b_bish_hi = t220
        t24_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF   # a bishop meets a pawn's path
        t24_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
        t25_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t25_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
        if (((((t24_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t24_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t25_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t25_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t24_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t24_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t25_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t25_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
          {false, out}
        else
          lock_level_next2(out, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi)
        end
      else
        lock_level_next2(out, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi)
      end
    end
  end

  defp lock_level_next2(out, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi) do
    out = reach(out, w_cone_lo: w_cone_lo, w_cone_hi: w_cone_hi, b_cone_lo: b_cone_lo, b_cone_hi: b_cone_hi, w_king_lo: w_king_lo, w_king_hi: w_king_hi, b_king_lo: b_king_lo, b_king_hi: b_king_hi, w_bish_lo: w_bish_lo, w_bish_hi: w_bish_hi, b_bish_lo: b_bish_lo, b_bish_hi: b_bish_hi, boxed_lo: 0, boxed_hi: 0)
    {true, out}
  end

  # Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  # them: the reachable positions fall into three families by what the pair has done: A, neither has
  # moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  # one does. With k pairs there are 3^k families, each started from the ones a step before it.
  @max_pairs 3

  # A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  # squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  Record.defrecordp(:family, wp_lo: 0, wp_hi: 0, bp_lo: 0, bp_hi: 0, wall_lo: 0, wall_hi: 0, w_king_lo: 0, w_king_hi: 0, b_king_lo: 0, b_king_hi: 0, w_take_lo: 0, w_take_hi: 0, b_take_lo: 0, b_take_hi: 0, w_bish_lo: 0, w_bish_hi: 0, b_bish_lo: 0, b_bish_hi: 0, w_cone_lo: 0, w_cone_hi: 0, b_cone_lo: 0, b_cone_hi: 0, w_fixed_lo: 0, w_fixed_hi: 0, b_fixed_lo: 0, b_fixed_hi: 0)

  # lock_level on a family, in place.
  defp family_level(c, g, frozen_lo, frozen_hi) do
    wp_lo = family(g, :wp_lo)
    wp_hi = family(g, :wp_hi)
    bp_lo = family(g, :bp_lo)
    bp_hi = family(g, :bp_hi)
    wk_lo = census(c, :wk_lo)
    wk_hi = census(c, :wk_hi)
    bk_lo = census(c, :bk_lo)
    bk_hi = census(c, :bk_hi)
    wall_lo = family(g, :wall_lo) ||| frozen_lo
    wall_hi = family(g, :wall_hi) ||| frozen_hi
    white_frozen = frozen_lo == wk_lo and frozen_hi == wk_hi
    black_frozen = frozen_lo == bk_lo and frozen_hi == bk_hi
    {t223, t224} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
    near_white_lo = t223
    near_white_hi = t224
    {t227, t228} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
    near_black_lo = t227
    near_black_hi = t228
    {t229, t230} = fill_north(wp_lo, wp_hi, bnot((bp_lo &&& bnot(family(g, :w_take_lo))) ||| wall_lo) &&& 0xFFFFFFFF, bnot((bp_hi &&& bnot(family(g, :w_take_hi))) ||| wall_hi) &&& 0xFFFFFFFF)
    t26_lo = t229
    t26_hi = t230
    {t231, t232} = fill_south(bp_lo, bp_hi, bnot((wp_lo &&& bnot(family(g, :b_take_lo))) ||| wall_lo) &&& 0xFFFFFFFF, bnot((wp_hi &&& bnot(family(g, :b_take_hi))) ||| wall_hi) &&& 0xFFFFFFFF)
    t27_lo = t231
    t27_hi = t232
    t233 = ((t26_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t26_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t27_lo &&& 0x000000FF) ||| ((t233 <<< 8) &&& t27_lo) ||| (t26_hi &&& 0xFF000000) ||| ((((((t26_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t26_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t233 >>> 24)) &&& t27_hi)) != 0 do
      {false, g}
    else
      w_fixed_lo = wp_lo
      w_fixed_hi = wp_hi
      b_fixed_lo = bp_lo
      b_fixed_hi = bp_hi
      w_king_lo = family(g, :w_king_lo)
      w_king_hi = family(g, :w_king_hi)
      b_king_lo = family(g, :b_king_lo)
      b_king_hi = family(g, :b_king_hi)
      w_take_lo = family(g, :w_take_lo)
      w_take_hi = family(g, :w_take_hi)
      b_take_lo = family(g, :b_take_lo)
      b_take_hi = family(g, :b_take_hi)
      w_wall_lo = 0xFFFFFFFF
      w_wall_hi = 0xFFFFFFFF
      b_wall_lo = 0xFFFFFFFF
      b_wall_hi = 0xFFFFFFFF
      changed = true
      family_level_loop1(g, wp_lo, wp_hi, bp_lo, bp_hi, wk_lo, wk_hi, bk_lo, bk_hi, wall_lo, wall_hi, white_frozen, black_frozen, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, changed)
    end
  end

  defp family_level_loop1(g, wp_lo, wp_hi, bp_lo, bp_hi, wk_lo, wk_hi, bk_lo, bk_hi, wall_lo, wall_hi, white_frozen, black_frozen, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, changed) do
    if changed do
      w_wall_before_lo = w_wall_lo
      w_wall_before_hi = w_wall_hi
      b_wall_before_lo = b_wall_lo
      b_wall_before_hi = b_wall_hi
      w_wall_lo = (wp_lo &&& bnot(b_take_lo)) ||| wall_lo
      w_wall_hi = (wp_hi &&& bnot(b_take_hi)) ||| wall_hi
      b_wall_lo = (bp_lo &&& bnot(w_take_lo)) ||| wall_lo
      b_wall_hi = (bp_hi &&& bnot(w_take_hi)) ||| wall_hi
      t234 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t234 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t234 >>> 8)
      t235 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t235 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t235 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        family_level_next1(g, wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi)
      else
        w_lo = w_king_lo
        w_hi = w_king_hi
        b_lo = b_king_lo
        b_hi = b_king_hi
        t28_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t28_hi = bf_hi >>> 8
        w_open_lo = bnot(wf_lo ||| ((t28_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t28_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo) &&& 0xFFFFFFFF
        w_open_hi = bnot(wf_hi ||| ((t28_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t28_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi) &&& 0xFFFFFFFF
        t29_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t29_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
        b_open_lo = bnot(bf_lo ||| ((t29_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t29_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo) &&& 0xFFFFFFFF
        b_open_hi = bnot(bf_hi ||| ((t29_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t29_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi) &&& 0xFFFFFFFF
        {t236, t237} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
        w_lo = t236
        w_hi = t237
        {t238, t239} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
        b_lo = t238
        b_hi = t239
        if (white_frozen and (w_lo != wk_lo or w_hi != wk_hi)) or (black_frozen and (b_lo != bk_lo or b_hi != bk_hi)) do
          {false, g}
        else
          t30_lo = b_take_lo ||| b_lo
          t30_hi = b_take_hi ||| b_hi
          {t240, t241} = fill_south(t30_lo &&& bnot(b_wall_lo), t30_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
          bt_lo = (t30_lo ||| (t240 >>> 8) ||| (t241 <<< 24)) &&& 0xFFFFFFFF
          bt_hi = t30_hi ||| (t241 >>> 8)
          t31_lo = w_take_lo ||| w_lo
          t31_hi = w_take_hi ||| w_hi
          {t242, t243} = fill_north(t31_lo &&& bnot(w_wall_lo), t31_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
          wt_lo = (t31_lo ||| (t242 <<< 8)) &&& 0xFFFFFFFF
          wt_hi = (t31_hi ||| (t243 <<< 8) ||| (t242 >>> 24)) &&& 0xFFFFFFFF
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
          family_level_loop1(g, wp_lo, wp_hi, bp_lo, bp_hi, wk_lo, wk_hi, bk_lo, bk_hi, wall_lo, wall_hi, white_frozen, black_frozen, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, changed)
        end
      end
    else
      family_level_next1(g, wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi)
    end
  end

  defp family_level_next1(g, wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi) do
    {w_cone_lo, w_cone_hi} = fill_north(wp_lo, wp_hi, bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
    {b_cone_lo, b_cone_hi} = fill_south(bp_lo, bp_hi, bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
    w_bish_lo = family(g, :w_bish_lo)
    w_bish_hi = family(g, :w_bish_hi)
    b_bish_lo = family(g, :b_bish_lo)
    b_bish_hi = family(g, :b_bish_hi)
    t248 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t248 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t248 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, g}
    else
      if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
        open_lo = bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF
        open_hi = bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF
        {t249, t250} = fill_bishops(w_bish_lo, w_bish_hi, open_lo, open_hi)
        w_bish_lo = t249
        w_bish_hi = t250
        {t251, t252} = fill_bishops(b_bish_lo, b_bish_hi, open_lo, open_hi)
        b_bish_lo = t251
        b_bish_hi = t252
        t32_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t32_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
        t33_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t33_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
        if (((((t32_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t32_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t33_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t33_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t32_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t32_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t33_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t33_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
          {false, g}
        else
          family_level_next2(g, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi)
        end
      else
        family_level_next2(g, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi)
      end
    end
  end

  defp family_level_next2(g, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi) do
    g = family(g, w_king_lo: w_king_lo, w_king_hi: w_king_hi, b_king_lo: b_king_lo, b_king_hi: b_king_hi, w_take_lo: w_take_lo, w_take_hi: w_take_hi, b_take_lo: b_take_lo, b_take_hi: b_take_hi, w_bish_lo: w_bish_lo, w_bish_hi: w_bish_hi, b_bish_lo: b_bish_lo, b_bish_hi: b_bish_hi, w_cone_lo: w_cone_lo, w_cone_hi: w_cone_hi, b_cone_lo: b_cone_lo, b_cone_hi: b_cone_hi, w_fixed_lo: w_fixed_lo, w_fixed_hi: w_fixed_hi, b_fixed_lo: b_fixed_lo, b_fixed_hi: b_fixed_hi)
    {true, g}
  end

  # A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
  # that have not moved; they must be fixed.
  defp family_proves(c, g, frozen_lo, frozen_hi, held_lo, held_hi, ask) do
    {t710, g} = family_level(c, g, frozen_lo, frozen_hi)
    if not t710 do
      {0, g}
    else
      if ((held_lo &&& bnot(family(g, :w_fixed_lo) ||| family(g, :b_fixed_lo))) ||| (held_hi &&& bnot(family(g, :w_fixed_hi) ||| family(g, :b_fixed_hi)))) != 0 do
        {0, g}
      else
        s = reach()
        s = reach(s, w_cone_lo: family(g, :w_cone_lo), w_cone_hi: family(g, :w_cone_hi), b_cone_lo: family(g, :b_cone_lo), b_cone_hi: family(g, :b_cone_hi), w_king_lo: family(g, :w_king_lo), w_king_hi: family(g, :w_king_hi), b_king_lo: family(g, :b_king_lo), b_king_hi: family(g, :b_king_hi), w_bish_lo: family(g, :w_bish_lo), w_bish_hi: family(g, :w_bish_hi), b_bish_lo: family(g, :b_bish_lo), b_bish_hi: family(g, :b_bish_hi), boxed_lo: 0, boxed_hi: 0)
        {ask &&& bnot(net_leaks_to(c, s, ask)), g}
      end
    end
  end

  # The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
  @power_of_3 {1, 3, 9, 27}
  defp families_prove(c, first, gaps_lo, gaps_hi, k, frozen_lo, frozen_hi, ask) do
    sets = %{}
    gap = Tuple.duplicate({0, 0}, 3)
    gap = families_prove_loop1(0, gaps_lo, gaps_hi, k, gap)
    sets = Map.put(sets, 0, {family(first, :w_king_lo), family(first, :w_king_hi)})
    sets = Map.put(sets, 1, {family(first, :b_king_lo), family(first, :b_king_hi)})
    sets = Map.put(sets, 2, {family(first, :w_take_lo), family(first, :w_take_hi)})
    sets = Map.put(sets, 3, {family(first, :b_take_lo), family(first, :b_take_hi)})
    sets = Map.put(sets, 4, {family(first, :w_bish_lo), family(first, :w_bish_hi)})
    sets = Map.put(sets, 5, {family(first, :b_bish_lo), family(first, :b_bish_hi)})
    last2 = elem(@power_of_3, k)
    families_prove_loop2(1, c, k, frozen_lo, frozen_hi, ask, sets, gap, last2)
  end

  defp families_prove_loop2(f, c, k, frozen_lo, frozen_hi, ask, sets, gap, last2) do
    if f < last2 do
      if ask == 0 do
        0
      else
        g = family()
        g = family(g, wp_lo: census(c, :wp_lo), wp_hi: census(c, :wp_hi), bp_lo: census(c, :bp_lo), bp_hi: census(c, :bp_hi), wall_lo: 0, wall_hi: 0, w_king_lo: 0, w_king_hi: 0, b_king_lo: 0, b_king_hi: 0, w_take_lo: 0, w_take_hi: 0, b_take_lo: 0, b_take_hi: 0, w_bish_lo: 0, w_bish_hi: 0, b_bish_lo: 0, b_bish_hi: 0)
        held_lo = 0
        held_hi = 0
        rest = f
        {g, held_lo, held_hi} = families_prove_loop3(0, k, sets, gap, f, g, held_lo, held_hi, rest)
        {t712, g} = family_proves(c, g, frozen_lo, frozen_hi, held_lo, held_hi, ask)
        ask = t712
        sets = Map.put(sets, 6 * f, {family(g, :w_king_lo), family(g, :w_king_hi)})
        sets = Map.put(sets, 6 * f + 1, {family(g, :b_king_lo), family(g, :b_king_hi)})
        sets = Map.put(sets, 6 * f + 2, {family(g, :w_take_lo), family(g, :w_take_hi)})
        sets = Map.put(sets, 6 * f + 3, {family(g, :b_take_lo), family(g, :b_take_hi)})
        sets = Map.put(sets, 6 * f + 4, {family(g, :w_bish_lo), family(g, :w_bish_hi)})
        sets = Map.put(sets, 6 * f + 5, {family(g, :b_bish_lo), family(g, :b_bish_hi)})
        families_prove_loop2(f + 1, c, k, frozen_lo, frozen_hi, ask, sets, gap, last2)
      end
    else
      ask
    end
  end

  defp families_prove_loop3(i, k, sets, gap, f, g, held_lo, held_hi, rest) do
    if i < k do
      state = rem(rest, 3)
      {t258, t259} = if(state == 1, do: ({t254, t255} = elem(gap, i); {((t254 >>> 8) ||| (t255 <<< 24)) &&& 0xFFFFFFFF, t255 >>> 8}), else: ({t256, t257} = elem(gap, i); {(t256 <<< 8) &&& 0xFFFFFFFF, ((t257 <<< 8) ||| (t256 >>> 24)) &&& 0xFFFFFFFF}))
      pawn_lo = t258
      pawn_hi = t259
      rest = div(rest, 3)
      if state == 0 do
        {t260, t261} = elem(gap, i)
        g = family(g, wall_lo: family(g, :wall_lo) ||| t260)
        g = family(g, wall_hi: family(g, :wall_hi) ||| t261)
        {t262, t263} = elem(gap, i)
        {t264, t265} = elem(gap, i)
        held_lo = (held_lo ||| (t262 >>> 8) ||| (t263 <<< 24) ||| (t264 <<< 8)) &&& 0xFFFFFFFF
        held_hi = (held_hi ||| (t263 >>> 8) ||| (t265 <<< 8) ||| (t264 >>> 24)) &&& 0xFFFFFFFF
        families_prove_loop3(i + 1, k, sets, gap, f, g, held_lo, held_hi, rest)
      else
        g =
          if state == 1 do
            {t266, t267} = elem(gap, i)
            family(g, wp_lo: (family(g, :wp_lo) &&& bnot(pawn_lo)) ||| t266, wp_hi: (family(g, :wp_hi) &&& bnot(pawn_hi)) ||| t267)
          else
            {t268, t269} = elem(gap, i)
            family(g, bp_lo: (family(g, :bp_lo) &&& bnot(pawn_lo)) ||| t268, bp_hi: (family(g, :bp_hi) &&& bnot(pawn_hi)) ||| t269)
          end
        from = 6 * (f - state * elem(@power_of_3, i))
        {t270, t271} = Map.fetch!(sets, from)
        {t272, t273} = elem(gap, i)
        g = family(g, w_king_lo: family(g, :w_king_lo) ||| (t270 &&& bnot(t272)))
        g = family(g, w_king_hi: family(g, :w_king_hi) ||| (t271 &&& bnot(t273)))
        {t274, t275} = Map.fetch!(sets, from + 1)
        {t276, t277} = elem(gap, i)
        g = family(g, b_king_lo: family(g, :b_king_lo) ||| (t274 &&& bnot(t276)))
        g = family(g, b_king_hi: family(g, :b_king_hi) ||| (t275 &&& bnot(t277)))
        {t278, t279} = Map.fetch!(sets, from + 2)
        g = family(g, w_take_lo: family(g, :w_take_lo) ||| t278)
        g = family(g, w_take_hi: family(g, :w_take_hi) ||| t279)
        {t280, t281} = Map.fetch!(sets, from + 3)
        g = family(g, b_take_lo: family(g, :b_take_lo) ||| t280)
        g = family(g, b_take_hi: family(g, :b_take_hi) ||| t281)
        {t282, t283} = Map.fetch!(sets, from + 4)
        {t284, t285} = elem(gap, i)
        g = family(g, w_bish_lo: family(g, :w_bish_lo) ||| (t282 &&& bnot(t284)))
        g = family(g, w_bish_hi: family(g, :w_bish_hi) ||| (t283 &&& bnot(t285)))
        {t286, t287} = Map.fetch!(sets, from + 5)
        {t288, t289} = elem(gap, i)
        g = family(g, b_bish_lo: family(g, :b_bish_lo) ||| (t286 &&& bnot(t288)))
        g = family(g, b_bish_hi: family(g, :b_bish_hi) ||| (t287 &&& bnot(t289)))
        families_prove_loop3(i + 1, k, sets, gap, f, g, held_lo, held_hi, rest)
      end
    else
      {g, held_lo, held_hi}
    end
  end

  defp families_prove_loop1(i, gaps_lo, gaps_hi, k, gap) do
    if i < k do
      t253 = lsb(gaps_lo, gaps_hi)
      gap = put_elem(gap, i, {bit_lo(t253), bit_hi(t253)})
      if gaps_lo != 0 do
        gaps_lo = gaps_lo &&& (gaps_lo - 1)
        families_prove_loop1(i + 1, gaps_lo, gaps_hi, k, gap)
      else
        gaps_hi = gaps_hi &&& (gaps_hi - 1)
        families_prove_loop1(i + 1, gaps_lo, gaps_hi, k, gap)
      end
    else
      gap
    end
  end

  # A level with open pairs: the families first, then the level itself for the sides family A did not leak
  # to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
  defp pairs_level(c, gaps_lo, gaps_hi, k, frozen_lo, frozen_hi, ask) do
    rest = ask
    proven = 0
    s = reach()
    if k <= @max_pairs do
      g = family()
      g = family(g, wp_lo: census(c, :wp_lo), wp_hi: census(c, :wp_hi), bp_lo: census(c, :bp_lo), bp_hi: census(c, :bp_hi), wall_lo: gaps_lo, wall_hi: gaps_hi, w_king_lo: census(c, :wk_lo), w_king_hi: census(c, :wk_hi), b_king_lo: census(c, :bk_lo), b_king_hi: census(c, :bk_hi), w_take_lo: census(c, :wk_lo), w_take_hi: census(c, :wk_hi), b_take_lo: census(c, :bk_lo), b_take_hi: census(c, :bk_hi), w_bish_lo: census(c, :wb_lo), w_bish_hi: census(c, :wb_hi), b_bish_lo: census(c, :bb_lo), b_bish_hi: census(c, :bb_hi))
      {t714, g} = family_level(c, g, frozen_lo, frozen_hi)
      if not t714 do
        0
      else
        s = reach(s, w_cone_lo: family(g, :w_cone_lo), w_cone_hi: family(g, :w_cone_hi), b_cone_lo: family(g, :b_cone_lo), b_cone_hi: family(g, :b_cone_hi), w_king_lo: family(g, :w_king_lo), w_king_hi: family(g, :w_king_hi), b_king_lo: family(g, :b_king_lo), b_king_hi: family(g, :b_king_hi), w_bish_lo: family(g, :w_bish_lo), w_bish_hi: family(g, :w_bish_hi), b_bish_lo: family(g, :b_bish_lo), b_bish_hi: family(g, :b_bish_hi), boxed_lo: 0, boxed_hi: 0)
        {rest, proven} =
          if (((((gaps_lo >>> 8) ||| (gaps_hi <<< 24) ||| (gaps_lo <<< 8)) &&& bnot(family(g, :w_fixed_lo) ||| family(g, :b_fixed_lo))) ||| (((gaps_hi >>> 8) ||| (gaps_hi <<< 8) ||| (gaps_lo >>> 24)) &&& bnot(family(g, :w_fixed_hi) ||| family(g, :b_fixed_hi)))) &&& 0xFFFFFFFF) == 0 do
            rest = ask &&& bnot(net_leaks_to(c, s, ask))
            if rest != 0 do
              proven = families_prove(c, g, gaps_lo, gaps_hi, k, frozen_lo, frozen_hi, rest)
              {rest, proven}
            else
              {rest, proven}
            end
          else
            {rest, proven}
          end
        rest = rest &&& bnot(proven)
        pairs_level_next1(c, frozen_lo, frozen_hi, rest, proven, s)
      end
    else
      pairs_level_next1(c, frozen_lo, frozen_hi, rest, proven, s)
    end
  end

  defp pairs_level_next1(c, frozen_lo, frozen_hi, rest, proven, s) do
    t709 = false
    {s, t709} =
      if rest != 0 do
        {t713, s} = lock_level(c, frozen_lo, frozen_hi)
        t709 = t713
        {s, t709}
      else
        {s, t709}
      end
    if t709, do: proven ||| (rest &&& bnot(net_leaks_to(c, s, rest))), else: proven
  end

  # Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  # another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  # it only stands in the way.
  Record.defrecordp(:boxes, wx_lo: 0, wx_hi: 0, bx_lo: 0, bx_hi: 0, w_steps_lo: 0, w_steps_hi: 0, b_steps_lo: 0, b_steps_hi: 0, wk_holds: false, bk_holds: false)

  # The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  defp boxed_steps(knights_lo, knights_hi, rooks_lo, rooks_hi, queens_lo, queens_hi, own_lo, own_hi) do
    straight_lo = rooks_lo ||| queens_lo
    straight_hi = rooks_hi ||| queens_hi
    t34_lo = ((queens_lo <<< 8) ||| (queens_lo >>> 8) ||| (queens_hi <<< 24)) &&& 0xFFFFFFFF
    t34_hi = ((queens_hi <<< 8) ||| (queens_lo >>> 24) ||| (queens_hi >>> 8)) &&& 0xFFFFFFFF
    steps_lo = (((straight_lo <<< 1) &&& 0xFEFEFEFE) ||| ((straight_lo >>> 1) &&& 0x7F7F7F7F) ||| (straight_lo <<< 8) ||| (straight_lo >>> 8) ||| (straight_hi <<< 24) ||| ((t34_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t34_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
    steps_hi = (((straight_hi <<< 1) &&& 0xFEFEFEFE) ||| ((straight_hi >>> 1) &&& 0x7F7F7F7F) ||| (straight_hi <<< 8) ||| (straight_lo >>> 24) ||| (straight_hi >>> 8) ||| ((t34_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t34_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
    if ((steps_lo &&& bnot(own_lo)) ||| (steps_hi &&& bnot(own_hi))) != 0 do
      {0, 0}
    else
      {steps_lo, steps_hi} = boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi)
      t292 = ((steps_lo &&& bnot(own_lo)) ||| (steps_hi &&& bnot(own_hi))) != 0
      {if(t292, do: 0, else: steps_lo), if(t292, do: 0, else: steps_hi)}
    end
  end

  defp boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi) do
    if (knights_lo ||| knights_hi) != 0 do
      {t290, t291} = knight_from(lsb(knights_lo, knights_hi))
      steps_lo = steps_lo ||| t290
      steps_hi = steps_hi ||| t291
      if knights_lo != 0 do
        knights_lo = knights_lo &&& (knights_lo - 1)
        boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi)
      else
        knights_hi = knights_hi &&& (knights_hi - 1)
        boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi)
      end
    else
      {steps_lo, steps_hi}
    end
  end

  # Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  # and out of the enemy king's and bishops' reach.
  defp still_bishops(b_lo, b_hi, held_lo, held_hi, enemy_reach_lo, enemy_reach_hi) do
    still_lo = b_lo &&& bnot(enemy_reach_lo)
    still_hi = b_hi &&& bnot(enemy_reach_hi)
    last_lo = 0
    last_hi = 0
    still_bishops_loop1(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi)
  end

  defp still_bishops_loop1(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi) do
    if still_lo != last_lo or still_hi != last_hi do
      m_lo = still_lo
      m_hi = still_hi
      last_lo = still_lo
      last_hi = still_hi
      {still_lo, still_hi} = still_bishops_loop2(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi, m_lo, m_hi)
      still_bishops_loop1(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi)
    else
      {still_lo, still_hi}
    end
  end

  defp still_bishops_loop2(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi, m_lo, m_hi) do
    if (m_lo ||| m_hi) != 0 do
      t293 = lsb(m_lo, m_hi)
      one_lo = bit_lo(t293)
      one_hi = bit_hi(t293)
      {m_lo, m_hi} = pop(m_lo, m_hi)
      t35_lo = ((one_lo <<< 8) ||| (one_lo >>> 8) ||| (one_hi <<< 24)) &&& 0xFFFFFFFF
      t35_hi = ((one_hi <<< 8) ||| (one_lo >>> 24) ||| (one_hi >>> 8)) &&& 0xFFFFFFFF
      if (((((t35_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t35_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(held_lo ||| last_lo)) ||| ((((t35_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t35_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(held_hi ||| last_hi))) != 0 do
        still_lo = still_lo &&& bnot(one_lo)
        still_hi = still_hi &&& bnot(one_hi)
        still_bishops_loop2(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi, m_lo, m_hi)
      else
        still_bishops_loop2(held_lo, held_hi, still_lo, still_hi, last_lo, last_hi, m_lo, m_hi)
      end
    else
      {still_lo, still_hi}
    end
  end

  # One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
  defp boxed_level(c, x, frozen_lo, frozen_hi) do
    out = reach()
    wp_lo = census(c, :wp_lo)
    wp_hi = census(c, :wp_hi)
    bp_lo = census(c, :bp_lo)
    bp_hi = census(c, :bp_hi)
    wk_lo = census(c, :wk_lo)
    wk_hi = census(c, :wk_hi)
    bk_lo = census(c, :bk_lo)
    bk_hi = census(c, :bk_hi)
    wx_lo = boxes(x, :wx_lo)
    wx_hi = boxes(x, :wx_hi)
    bx_lo = boxes(x, :bx_lo)
    bx_hi = boxes(x, :bx_hi)
    white_frozen = frozen_lo == wk_lo and frozen_hi == wk_hi
    black_frozen = frozen_lo == bk_lo and frozen_hi == bk_hi
    {t296, t297} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
    near_white_lo = t296
    near_white_hi = t297
    {t300, t301} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
    near_black_lo = t300
    near_black_hi = t301
    w_cone_lo = wp_lo
    w_cone_hi = wp_hi
    b_cone_lo = bp_lo
    b_cone_hi = bp_hi
    w_fixed_lo = wp_lo
    w_fixed_hi = wp_hi
    b_fixed_lo = bp_lo
    b_fixed_hi = bp_hi
    w_king_lo = wk_lo
    w_king_hi = wk_hi
    b_king_lo = bk_lo
    b_king_hi = bk_hi
    w_bish_lo = census(c, :wb_lo)
    w_bish_hi = census(c, :wb_hi)
    b_bish_lo = census(c, :bb_lo)
    b_bish_hi = census(c, :bb_hi)
    w_take_lo = wk_lo
    w_take_hi = wk_hi
    b_take_lo = bk_lo
    b_take_hi = bk_hi
    changed = true
    {w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi} = boxed_level_loop1(c, frozen_lo, frozen_hi, wp_lo, wp_hi, bp_lo, bp_hi, wx_lo, wx_hi, bx_lo, bx_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, changed)
    w_last_lo = wx_lo &&& bnot(b_king_lo ||| b_bish_lo)
    w_last_hi = wx_hi &&& bnot(b_king_hi ||| b_bish_hi)
    b_last_lo = bx_lo &&& bnot(w_king_lo ||| w_bish_lo)
    b_last_hi = bx_hi &&& bnot(w_king_hi ||| w_bish_hi)
    t324 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t324 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t324 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, out}
    else
      t325 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)   # a pawn can take one
      t326 = ((b_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((b_cone_hi >>> 1) &&& 0x7F7F7F7F)
      if (((t325 <<< 8) &&& bx_lo) ||| ((((((b_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((b_cone_lo >>> 1) &&& 0x7F7F7F7F)) >>> 8) ||| (t326 <<< 24)) &&& wx_lo) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t325 >>> 24)) &&& bx_hi) ||| ((t326 >>> 8) &&& wx_hi)) != 0 do
        {false, out}
      else
        if (white_frozen and (w_king_lo != wk_lo or w_king_hi != wk_hi)) or (black_frozen and (b_king_lo != bk_lo or b_king_hi != bk_hi)) do
          {false, out}
        else
          t40_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t40_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
          t41_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t41_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
          if (((((t40_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t40_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t41_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t41_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t40_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t40_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t41_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t41_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
            {false, out}
          else
            # does every step square stay held?
            {t327, t328} = still_bishops(census(c, :wb_lo), census(c, :wb_hi), w_fixed_lo ||| w_last_lo, w_fixed_hi ||| w_last_hi, b_king_lo ||| b_bish_lo, b_king_hi ||| b_bish_hi)
            t329 = white_frozen and boxes(x, :wk_holds)
            w_held_lo = w_fixed_lo ||| w_last_lo ||| t327 ||| if(t329, do: wk_lo, else: 0)
            w_held_hi = w_fixed_hi ||| w_last_hi ||| t328 ||| if(t329, do: wk_hi, else: 0)
            {t330, t331} = still_bishops(census(c, :bb_lo), census(c, :bb_hi), b_fixed_lo ||| b_last_lo, b_fixed_hi ||| b_last_hi, w_king_lo ||| w_bish_lo, w_king_hi ||| w_bish_hi)
            t332 = black_frozen and boxes(x, :bk_holds)
            b_held_lo = b_fixed_lo ||| b_last_lo ||| t330 ||| if(t332, do: bk_lo, else: 0)
            b_held_hi = b_fixed_hi ||| b_last_hi ||| t331 ||| if(t332, do: bk_hi, else: 0)
            if ((boxes(x, :w_steps_lo) &&& bnot(w_held_lo)) ||| (boxes(x, :b_steps_lo) &&& bnot(b_held_lo)) ||| (boxes(x, :w_steps_hi) &&& bnot(w_held_hi)) ||| (boxes(x, :b_steps_hi) &&& bnot(b_held_hi))) != 0 do
              {false, out}
            else
              out = reach(out, w_cone_lo: w_cone_lo, w_cone_hi: w_cone_hi, b_cone_lo: b_cone_lo, b_cone_hi: b_cone_hi, w_king_lo: w_king_lo, w_king_hi: w_king_hi, b_king_lo: b_king_lo, b_king_hi: b_king_hi, w_bish_lo: w_bish_lo, w_bish_hi: w_bish_hi, b_bish_lo: b_bish_lo, b_bish_hi: b_bish_hi, boxed_lo: wx_lo ||| bx_lo, boxed_hi: wx_hi ||| bx_hi)
              {true, out}
            end
          end
        end
      end
    end
  end

  defp boxed_level_loop1(c, frozen_lo, frozen_hi, wp_lo, wp_hi, bp_lo, bp_hi, wx_lo, wx_hi, bx_lo, bx_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, changed) do
    if changed do
      w_boxed_lo = wx_lo &&& bnot(b_king_lo ||| b_bish_lo)
      w_boxed_hi = wx_hi &&& bnot(b_king_hi ||| b_bish_hi)
      b_boxed_lo = bx_lo &&& bnot(w_king_lo ||| w_bish_lo)
      b_boxed_hi = bx_hi &&& bnot(w_king_hi ||| w_bish_hi)
      walls_lo = frozen_lo ||| w_boxed_lo ||| b_boxed_lo
      walls_hi = frozen_hi ||| w_boxed_hi ||| b_boxed_hi
      w_wall_lo = (wp_lo &&& bnot(b_take_lo)) ||| walls_lo
      w_wall_hi = (wp_hi &&& bnot(b_take_hi)) ||| walls_hi
      b_wall_lo = (bp_lo &&& bnot(w_take_lo)) ||| walls_lo
      b_wall_hi = (bp_hi &&& bnot(w_take_hi)) ||| walls_hi
      t302 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t302 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t302 >>> 8)
      t303 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t303 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t303 >>> 24))
      {wc_lo, wc_hi} = fill_north(w_cone_lo, w_cone_hi, bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
      {bc_lo, bc_hi} = fill_south(b_cone_lo, b_cone_hi, bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
      {w_still_lo, w_still_hi} = still_bishops(census(c, :wb_lo), census(c, :wb_hi), wf_lo ||| w_boxed_lo, wf_hi ||| w_boxed_hi, b_king_lo ||| b_bish_lo, b_king_hi ||| b_bish_hi)
      {b_still_lo, b_still_hi} = still_bishops(census(c, :bb_lo), census(c, :bb_hi), bf_lo ||| b_boxed_lo, bf_hi ||| b_boxed_hi, w_king_lo ||| w_bish_lo, w_king_hi ||| w_bish_hi)
      w_lo = w_king_lo
      w_hi = w_king_hi
      b_lo = b_king_lo
      b_hi = b_king_hi
      wb_lo = w_bish_lo
      wb_hi = w_bish_hi
      bb_lo = b_bish_lo
      bb_hi = b_bish_hi
      open_lo = bnot(wf_lo ||| bf_lo) &&& 0xFFFFFFFF
      open_hi = bnot(wf_hi ||| bf_hi) &&& 0xFFFFFFFF
      t36_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
      t36_hi = bf_hi >>> 8
      w_open_lo = bnot(wf_lo ||| ((t36_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t36_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo ||| w_boxed_lo ||| w_still_lo) &&& 0xFFFFFFFF
      w_open_hi = bnot(wf_hi ||| ((t36_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t36_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi ||| w_boxed_hi ||| w_still_hi) &&& 0xFFFFFFFF
      t37_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
      t37_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
      b_open_lo = bnot(bf_lo ||| ((t37_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t37_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo ||| b_boxed_lo ||| b_still_lo) &&& 0xFFFFFFFF
      b_open_hi = bnot(bf_hi ||| ((t37_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t37_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi ||| b_boxed_hi ||| b_still_hi) &&& 0xFFFFFFFF
      {t312, t313} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
      w_lo = t312
      w_hi = t313
      {t314, t315} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
      b_lo = t314
      b_hi = t315
      {t316, t317} = fill_bishops(wb_lo, wb_hi, open_lo, open_hi)
      wb_lo = t316
      wb_hi = t317
      {t318, t319} = fill_bishops(bb_lo, bb_hi, open_lo, open_hi)
      bb_lo = t318
      bb_hi = t319
      t38_lo = b_take_lo ||| b_lo
      t38_hi = b_take_hi ||| b_hi
      {t320, t321} = fill_south(t38_lo &&& bnot(b_wall_lo), t38_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
      bt_lo = (t38_lo ||| (t320 >>> 8) ||| (t321 <<< 24)) &&& 0xFFFFFFFF
      bt_hi = t38_hi ||| (t321 >>> 8)
      t39_lo = w_take_lo ||| w_lo
      t39_hi = w_take_hi ||| w_hi
      {t322, t323} = fill_north(t39_lo &&& bnot(w_wall_lo), t39_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
      wt_lo = (t39_lo ||| (t322 <<< 8)) &&& 0xFFFFFFFF
      wt_hi = (t39_hi ||| (t323 <<< 8) ||| (t322 >>> 24)) &&& 0xFFFFFFFF
      changed = wc_lo != w_cone_lo or wc_hi != w_cone_hi or bc_lo != b_cone_lo or bc_hi != b_cone_hi or wf_lo != w_fixed_lo or wf_hi != w_fixed_hi or bf_lo != b_fixed_lo or bf_hi != b_fixed_hi or w_lo != w_king_lo or w_hi != w_king_hi or b_lo != b_king_lo or b_hi != b_king_hi or wb_lo != w_bish_lo or wb_hi != w_bish_hi or bb_lo != b_bish_lo or bb_hi != b_bish_hi or bt_lo != b_take_lo or bt_hi != b_take_hi or wt_lo != w_take_lo or wt_hi != w_take_hi
      w_cone_lo = wc_lo
      w_cone_hi = wc_hi
      b_cone_lo = bc_lo
      b_cone_hi = bc_hi
      w_fixed_lo = wf_lo
      w_fixed_hi = wf_hi
      b_fixed_lo = bf_lo
      b_fixed_hi = bf_hi
      w_king_lo = w_lo
      w_king_hi = w_hi
      b_king_lo = b_lo
      b_king_hi = b_hi
      w_bish_lo = wb_lo
      w_bish_hi = wb_hi
      b_bish_lo = bb_lo
      b_bish_hi = bb_hi
      w_take_lo = wt_lo
      w_take_hi = wt_hi
      b_take_lo = bt_lo
      b_take_hi = bt_hi
      boxed_level_loop1(c, frozen_lo, frozen_hi, wp_lo, wp_hi, bp_lo, bp_hi, wx_lo, wx_hi, bx_lo, bx_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, changed)
    else
      {w_cone_lo, w_cone_hi, b_cone_lo, b_cone_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_bish_lo, w_bish_hi, b_bish_lo, b_bish_hi}
    end
  end

  # A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
  defp rook_or_queen_free(b) do
    {t333, t334} = elem(b, @white ||| @rook)
    {t335, t336} = elem(b, @white ||| @queen)
    w_lo = t333 ||| t335
    w_hi = t334 ||| t336
    {t337, t338} = elem(b, @black ||| @rook)
    {t339, t340} = elem(b, @black ||| @queen)
    v_lo = t337 ||| t339
    v_hi = t338 ||| t340
    {t341, t342} = elem(b, @white)
    {t343, t344} = elem(b, @black)
    (((((w_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t341)) ||| ((((v_lo <<< 1) &&& 0xFEFEFEFE) ||| ((v_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t343)) ||| ((((w_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t342)) ||| ((((v_hi <<< 1) &&& 0xFEFEFEFE) ||| ((v_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t344))) != 0
  end

  # The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  defp boxed_test(b, side, castling, ask) do
    {wk_lo, wk_hi} = elem(b, @white ||| @king)
    {bk_lo, bk_hi} = elem(b, @black ||| @king)
    none_lo = 0
    none_hi = 0
    x = boxes()
    {t349, t350} = elem(b, @white ||| @knight)
    {t351, t352} = elem(b, @white ||| @rook)
    {t353, t354} = elem(b, @white ||| @queen)
    x = boxes(x, wx_lo: t349 ||| t351 ||| t353, wx_hi: t350 ||| t352 ||| t354)
    {t355, t356} = elem(b, @black ||| @knight)
    {t357, t358} = elem(b, @black ||| @rook)
    {t359, t360} = elem(b, @black ||| @queen)
    x = boxes(x, bx_lo: t355 ||| t357 ||| t359, bx_hi: t356 ||| t358 ||| t360, wk_holds: (castling &&& 3) == 0 and ({t361, t362} = elem(b, @white ||| @rook); t363 = wk_lo &&& 4; ((t361 &&& (((wk_lo &&& 0x00000040) >>> 1) ||| (t363 <<< 1))) ||| (t362 &&& (t363 >>> 31))) == 0), bk_holds: (castling &&& 12) == 0 and ({t364, t365} = elem(b, @black ||| @rook); t366 = bk_hi &&& 0x40000000; ((t364 &&& ((t366 &&& 0x1) <<< 31)) ||| (t365 &&& ((t366 >>> 1) ||| ((bk_hi &&& 0x04000000) <<< 1)))) == 0))
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    {t367, t368} = elem(b, @white ||| @knight)
    {t369, t370} = elem(b, @white ||| @rook)
    {t371, t372} = elem(b, @white ||| @queen)
    {t373, t374} = elem(b, @white)
    {t375, t376} = boxed_steps(t367, t368, t369, t370, t371, t372, t373 &&& bnot(if(boxes(x, :wk_holds), do: none_lo, else: wk_lo)), t374 &&& bnot(if(boxes(x, :wk_holds), do: none_hi, else: wk_hi)))
    x = boxes(x, w_steps_lo: t375, w_steps_hi: t376)
    if (boxes(x, :wx_lo) ||| boxes(x, :wx_hi)) != 0 and (boxes(x, :w_steps_lo) ||| boxes(x, :w_steps_hi)) == 0 do
      0
    else
      {t377, t378} = elem(b, @black ||| @knight)
      {t379, t380} = elem(b, @black ||| @rook)
      {t381, t382} = elem(b, @black ||| @queen)
      {t383, t384} = elem(b, @black)
      {t385, t386} = boxed_steps(t377, t378, t379, t380, t381, t382, t383 &&& bnot(if(boxes(x, :bk_holds), do: none_lo, else: bk_lo)), t384 &&& bnot(if(boxes(x, :bk_holds), do: none_hi, else: bk_hi)))
      x = boxes(x, b_steps_lo: t385, b_steps_hi: t386)
      if (boxes(x, :bx_lo) ||| boxes(x, :bx_hi)) != 0 and (boxes(x, :b_steps_lo) ||| boxes(x, :b_steps_hi)) == 0 do
        0
      else
        c = census()
        c = take_census(b, side, c)
        t42_lo = ((census(c, :wp_lo) <<< 8) ||| (census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& 0xFFFFFFFF
        t42_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24) ||| (census(c, :bp_hi) >>> 8)) &&& 0xFFFFFFFF
        held_lo = census(c, :wp_lo) ||| census(c, :bp_lo) ||| ((t42_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t42_lo >>> 1) &&& 0x7F7F7F7F)
        held_hi = census(c, :wp_hi) ||| census(c, :bp_hi) ||| ((t42_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t42_hi >>> 1) &&& 0x7F7F7F7F)
        open = ask
        open = boxed_test_loop1(0, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open)
        ask &&& bnot(open)
      end
    end
  end

  defp boxed_test_loop1(i, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open) do
    if i < 3 do
      if open == 0 do
        open
      else
        {t388, t389} = if(i == 0, do: {0, 0}, else: (t387 = i == 1; {if(t387, do: wk_lo, else: bk_lo), if(t387, do: wk_hi, else: bk_hi)}))
        frozen_lo = t388
        frozen_hi = t389
        {t390, t391} = if(i == 1, do: {boxes(x, :wx_lo) ||| census(c, :wb_lo), boxes(x, :wx_hi) ||| census(c, :wb_hi)}, else: {boxes(x, :bx_lo) ||| census(c, :bb_lo), boxes(x, :bx_hi) ||| census(c, :bb_hi)})
        own_lo = t390
        own_hi = t391
        if (frozen_lo ||| frozen_hi) != 0 and ({t392, t393} = king_from(lsb(frozen_lo, frozen_hi)); ((t392 &&& bnot(held_lo ||| own_lo)) ||| (t393 &&& bnot(held_hi ||| own_hi))) != 0) do
          boxed_test_loop1(i + 1, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open)
        else
          {t715, s} = boxed_level(c, x, frozen_lo, frozen_hi)
          if t715 do
            open = net_leaks_to(c, s, open)
            boxed_test_loop1(i + 1, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open)
          else
            boxed_test_loop1(i + 1, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open)
          end
        end
      end
    else
      open
    end
  end

  # The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  # no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
  defp mater_stuck(b, flagged) do
    mater = bxor(flagged, @white)
    white = flagged == @white
    {pawns_lo, pawns_hi} = elem(b, flagged ||| @pawn)
    {king_lo, king_hi} = elem(b, flagged ||| @king)
    {enemy_pawns_lo, enemy_pawns_hi} = elem(b, mater ||| @pawn)
    {enemy_king_lo, enemy_king_hi} = elem(b, mater ||| @king)
    occ_lo = pawns_lo ||| king_lo ||| enemy_pawns_lo ||| enemy_king_lo
    occ_hi = pawns_hi ||| king_hi ||| enemy_pawns_hi ||| enemy_king_hi
    {t402, t403} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
    up_lo = t402
    up_hi = t403
    {t404, t405} = if(not white, do: {(enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF, ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF, enemy_pawns_hi >>> 8})
    enemy_up_lo = t404
    enemy_up_hi = t405
    if ((enemy_up_lo &&& bnot(occ_lo)) ||| (enemy_up_hi &&& bnot(occ_hi))) != 0 and ((up_lo &&& bnot(occ_lo)) ||| (up_hi &&& bnot(occ_hi))) != 0 do
      false
    else
      {t406, t407} = if(white, do: (t43_lo = (pawns_lo <<< 8) &&& 0xFFFFFFFF; t43_hi = ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t43_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t43_lo >>> 1) &&& 0x7F7F7F7F), ((t43_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t43_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t44_lo = ((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF; t44_hi = pawns_hi >>> 8; {((t44_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t44_lo >>> 1) &&& 0x7F7F7F7F), ((t44_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t44_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t406
      hits_hi = t407
      {t408, t409} = if(not white, do: (t45_lo = (enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF; t45_hi = ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t45_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t45_lo >>> 1) &&& 0x7F7F7F7F), ((t45_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t45_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t46_lo = ((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF; t46_hi = enemy_pawns_hi >>> 8; {((t46_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t46_lo >>> 1) &&& 0x7F7F7F7F), ((t46_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t46_hi >>> 1) &&& 0x7F7F7F7F)}))
      enemy_hits_lo = t408
      enemy_hits_hi = t409
      if ((hits_lo &&& (enemy_pawns_lo ||| enemy_king_lo)) ||| (hits_hi &&& (enemy_pawns_hi ||| enemy_king_hi))) != 0 do
        false   # a capture is left
      else
        one_lo = up_lo &&& bnot(occ_lo)
        one_hi = up_hi &&& bnot(occ_hi)
        {t412, t413} = if(white, do: (t410 = one_lo &&& 0x00FF0000; {(t410 <<< 8) &&& 0xFFFFFFFF, t410 >>> 24}), else: (t411 = one_hi &&& 0x0000FF00; {(t411 <<< 24) &&& 0xFFFFFFFF, t411 >>> 8}))
        two_lo = t412 &&& bnot(occ_lo)
        two_hi = t413 &&& bnot(occ_hi)
        pushes_lo = one_lo ||| two_lo
        pushes_hi = one_hi ||| two_hi
        {near_lo, near_hi} = king_from(lsb(enemy_king_lo, enemy_king_hi))
        {t416, t417} = king_from(lsb(king_lo, king_hi))
        steps_lo = t416 &&& bnot(pawns_lo) &&& bnot(enemy_hits_lo) &&& bnot(near_lo)
        steps_hi = t417 &&& bnot(pawns_hi) &&& bnot(enemy_hits_hi) &&& bnot(near_hi)
        check = ((king_lo &&& enemy_hits_lo) ||| (king_hi &&& enemy_hits_hi)) != 0
        if check and (steps_lo ||| steps_hi) == 0 do
          false   # mated now
        else
          stays = (pushes_lo ||| pushes_hi) != 0 and not check   # a pawn moves instead: the king stays
          if (steps_lo ||| steps_hi) == 0 and not stays do
            true   # stalemate now
          else
            # next to the king wherever it goes
            {t420, t421} = if(stays, do: king_from(lsb(king_lo, king_hi)), else: {0xFFFFFFFF, 0xFFFFFFFF})
            covered_lo = t420
            covered_hi = t421
            m_lo = steps_lo
            m_hi = steps_hi
            {covered_lo, covered_hi} = mater_stuck_loop1(covered_lo, covered_hi, m_lo, m_hi)
            t424 = (steps_lo ||| steps_hi) == 0   # a pawn may be freed
            if ((enemy_up_lo &&& bnot(pawns_lo ||| enemy_pawns_lo ||| enemy_king_lo ||| if(t424, do: king_lo, else: 0))) ||| (enemy_up_hi &&& bnot(pawns_hi ||| enemy_pawns_hi ||| enemy_king_hi ||| if(t424, do: king_hi, else: 0)))) != 0 do
              false
            else
              if ((enemy_hits_lo &&& pawns_lo) ||| (enemy_hits_hi &&& pawns_hi)) != 0 do
                false   # or take one
              else
                # these pawns keep their attacks
                {t427, t428} = if(not white, do: (t425 = up_lo &&& occ_lo; {(t425 <<< 8) &&& 0xFFFFFFFF, (((up_hi &&& occ_hi) <<< 8) ||| (t425 >>> 24)) &&& 0xFFFFFFFF}), else: (t426 = up_hi &&& occ_hi; {(((up_lo &&& occ_lo) >>> 8) ||| (t426 <<< 24)) &&& 0xFFFFFFFF, t426 >>> 8}))
                blocked_lo = pawns_lo &&& t427
                blocked_hi = pawns_hi &&& t428
                {t429, t430} = if(white, do: (t47_lo = (blocked_lo <<< 8) &&& 0xFFFFFFFF; t47_hi = ((blocked_hi <<< 8) ||| (blocked_lo >>> 24)) &&& 0xFFFFFFFF; {((t47_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t47_lo >>> 1) &&& 0x7F7F7F7F), ((t47_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t47_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t48_lo = ((blocked_lo >>> 8) ||| (blocked_hi <<< 24)) &&& 0xFFFFFFFF; t48_hi = blocked_hi >>> 8; {((t48_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t48_lo >>> 1) &&& 0x7F7F7F7F), ((t48_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t48_hi >>> 1) &&& 0x7F7F7F7F)}))
                if ((near_lo &&& bnot(enemy_pawns_lo ||| t429 ||| covered_lo)) ||| (near_hi &&& bnot(enemy_pawns_hi ||| t430 ||| covered_hi))) != 0 do
                  false
                else
                  if ((pushes_lo &&& (enemy_hits_lo ||| near_lo)) ||| (pushes_hi &&& (enemy_hits_hi ||| near_hi))) != 0 do
                    false   # a push opens a capture
                  else
                    # no en passant
                    ((two_lo &&& (((enemy_pawns_lo <<< 1) &&& 0xFEFEFEFE) ||| ((enemy_pawns_lo >>> 1) &&& 0x7F7F7F7F))) ||| (two_hi &&& (((enemy_pawns_hi <<< 1) &&& 0xFEFEFEFE) ||| ((enemy_pawns_hi >>> 1) &&& 0x7F7F7F7F)))) == 0
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  defp mater_stuck_loop1(covered_lo, covered_hi, m_lo, m_hi) do
    if (m_lo ||| m_hi) != 0 do
      {t422, t423} = king_from(lsb(m_lo, m_hi))
      covered_lo = covered_lo &&& t422
      covered_hi = covered_hi &&& t423
      if m_lo != 0 do
        m_lo = m_lo &&& (m_lo - 1)
        mater_stuck_loop1(covered_lo, covered_hi, m_lo, m_hi)
      else
        m_hi = m_hi &&& (m_hi - 1)
        mater_stuck_loop1(covered_lo, covered_hi, m_lo, m_hi)
      end
    else
      {covered_lo, covered_hi}
    end
  end

  # The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  # move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  # this one.
  defp forced_step(b, side, after_) do
    them = bxor(side, @white)
    white = side == @white
    {king_lo, king_hi} = elem(b, side ||| @king)
    {own_lo, own_hi} = elem(b, side ||| @pawn)
    {enemies_lo, enemies_hi} = elem(b, them ||| @pawn)
    {t437, t438} = if(white, do: (t49_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t49_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t49_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t49_lo >>> 1) &&& 0x7F7F7F7F), ((t49_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t49_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t50_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t50_hi = king_hi >>> 8; {((t50_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t50_lo >>> 1) &&& 0x7F7F7F7F), ((t50_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t50_hi >>> 1) &&& 0x7F7F7F7F)}))
    checking_lo = t437 &&& enemies_lo
    checking_hi = t438 &&& enemies_hi
    {t439, t440} = king_from(lsb(king_lo, king_hi))
    {t441, t442} = if(not white, do: (t51_lo = (enemies_lo <<< 8) &&& 0xFFFFFFFF; t51_hi = ((enemies_hi <<< 8) ||| (enemies_lo >>> 24)) &&& 0xFFFFFFFF; {((t51_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t51_lo >>> 1) &&& 0x7F7F7F7F), ((t51_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t51_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t52_lo = ((enemies_lo >>> 8) ||| (enemies_hi <<< 24)) &&& 0xFFFFFFFF; t52_hi = enemies_hi >>> 8; {((t52_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t52_lo >>> 1) &&& 0x7F7F7F7F), ((t52_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t52_hi >>> 1) &&& 0x7F7F7F7F)}))
    {t443, t444} = elem(b, them ||| @king)
    {t445, t446} = king_from(lsb(t443, t444))
    step_lo = t439 &&& bnot(own_lo) &&& bnot(t441) &&& bnot(t445)
    step_hi = t440 &&& bnot(own_hi) &&& bnot(t442) &&& bnot(t446)
    if (step_lo ||| step_hi) == 0 or ((step_lo &&& (step_lo - 1)) ||| if(step_lo != 0, do: step_hi, else: step_hi &&& (step_hi - 1))) != 0 or ({t447, t448} = if(not white, do: (t53_lo = (checking_lo <<< 8) &&& 0xFFFFFFFF; t53_hi = ((checking_hi <<< 8) ||| (checking_lo >>> 24)) &&& 0xFFFFFFFF; {((t53_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t53_lo >>> 1) &&& 0x7F7F7F7F), ((t53_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t53_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t54_lo = ((checking_lo >>> 8) ||| (checking_hi <<< 24)) &&& 0xFFFFFFFF; t54_hi = checking_hi >>> 8; {((t54_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t54_lo >>> 1) &&& 0x7F7F7F7F), ((t54_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t54_hi >>> 1) &&& 0x7F7F7F7F)})); ((t447 &&& own_lo) ||| (t448 &&& own_hi)) != 0) do
      {false, after_}
    else
      after_ = b
      after_ = put_elem(after_, side ||| @king, {step_lo, step_hi})
      {t449, t450} = elem(b, side)
      after_ = put_elem(after_, side, {(t449 &&& bnot(king_lo)) ||| step_lo, (t450 &&& bnot(king_hi)) ||| step_hi})
      after_ = put_elem(after_, them ||| @pawn, {enemies_lo &&& bnot(step_lo), enemies_hi &&& bnot(step_hi)})
      {t451, t452} = elem(b, them)
      after_ = put_elem(after_, them, {t451 &&& bnot(step_lo), t452 &&& bnot(step_hi)})
      {true, after_}
    end
  end

  # One level: of the sides in open, those it leaves open.
  defp one_level(c, gaps_lo, gaps_hi, frozen_lo, frozen_hi, open) do
    if (gaps_lo ||| gaps_hi) != 0 do
      open &&& bnot(pairs_level(c, gaps_lo, gaps_hi, count(gaps_lo, gaps_hi), frozen_lo, frozen_hi, open))
    else
      {t716, s} = lock_level(c, frozen_lo, frozen_hi)
      if not t716, do: open, else: net_leaks_to(c, s, open)
    end
  end

  # The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  # frozen at first, then White's, then Black's.
  defp simple_test(b, side, ask) do
    c = census()
    c = take_census(b, side, c)
    gaps_lo = (census(c, :wp_lo) <<< 8) &&& ((census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& bnot(census(c, :wp_lo) ||| census(c, :bp_lo)) &&& 0xFFFFFFFF
    gaps_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24)) &&& (census(c, :bp_hi) >>> 8) &&& bnot(census(c, :wp_hi) ||| census(c, :bp_hi))
    open = one_level(c, gaps_lo, gaps_hi, 0, 0, ask)
    open =
      if open != 0 do
        t55_lo = ((census(c, :wp_lo) <<< 8) ||| (census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& 0xFFFFFFFF
        t55_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24) ||| (census(c, :bp_hi) >>> 8)) &&& 0xFFFFFFFF
        held_lo = census(c, :wp_lo) ||| census(c, :bp_lo) ||| ((t55_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t55_lo >>> 1) &&& 0x7F7F7F7F)
        held_hi = census(c, :wp_hi) ||| census(c, :bp_hi) ||| ((t55_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t55_hi >>> 1) &&& 0x7F7F7F7F)
        {t453, t454} = king_from(lsb(census(c, :wk_lo), census(c, :wk_hi)))
        open =
          if ((t453 &&& bnot(held_lo)) ||| (t454 &&& bnot(held_hi))) == 0 do
            one_level(c, gaps_lo, gaps_hi, census(c, :wk_lo), census(c, :wk_hi), open)
          else
            open
          end
        open =
          if open != 0 and ({t455, t456} = king_from(lsb(census(c, :bk_lo), census(c, :bk_hi))); ((t455 &&& bnot(held_lo)) ||| (t456 &&& bnot(held_hi))) == 0) do
            one_level(c, gaps_lo, gaps_hi, census(c, :bk_lo), census(c, :bk_hi), open)
          else
            open
          end
        if (open &&& if(side == @white, do: @ask_white, else: @ask_black)) != 0 and (census(c, :wb_lo) ||| census(c, :bb_lo) ||| census(c, :wb_hi) ||| census(c, :bb_hi)) == 0 and mater_stuck(b, side) do
          open &&& bnot(if(side == @white, do: @ask_white, else: @ask_black))
        else
          open
        end
      else
        open
      end
    ask &&& bnot(open)
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  defp lock_board(b, side, castling, ask) do
    {t457, t458} = elem(b, @white ||| @bishop)
    {t459, t460} = elem(b, @black ||| @bishop)
    bishops_lo = t457 ||| t459
    bishops_hi = t458 ||| t460
    {t461, t462} = elem(b, @white ||| @pawn)
    {t463, t464} = elem(b, @black ||| @pawn)
    {t465, t466} = elem(b, @white ||| @king)
    {t467, t468} = elem(b, @black ||| @king)
    simple_lo = t461 ||| t463 ||| t465 ||| t467 ||| bishops_lo
    simple_hi = t462 ||| t464 ||| t466 ||| t468 ||| bishops_hi
    {t469, t470} = elem(b, @white)
    {t471, t472} = elem(b, @black)
    if (t469 ||| t471) != simple_lo or (t470 ||| t472) != simple_hi do
      if(rook_or_queen_free(b), do: 0, else: boxed_test(b, side, castling, ask))
    else
      if (bishops_lo ||| bishops_hi) == 0 and ({t477, t478} = if(side == @white, do: ({t473, t474} = elem(b, side ||| @king); t56_lo = (t473 <<< 8) &&& 0xFFFFFFFF; t56_hi = ((t474 <<< 8) ||| (t473 >>> 24)) &&& 0xFFFFFFFF; {((t56_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t56_lo >>> 1) &&& 0x7F7F7F7F), ((t56_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t56_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t475, t476} = elem(b, side ||| @king); t57_lo = ((t475 >>> 8) ||| (t476 <<< 24)) &&& 0xFFFFFFFF; t57_hi = t476 >>> 8; {((t57_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t57_lo >>> 1) &&& 0x7F7F7F7F), ((t57_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t57_hi >>> 1) &&& 0x7F7F7F7F)})); {t479, t480} = elem(b, bxor(side, @white) ||| @pawn); ((t477 &&& t479) ||| (t478 &&& t480)) != 0) do
        after_ = Tuple.duplicate({0, 0}, 16)
        {t717, after_} = forced_step(b, side, after_)
        if t717, do: simple_test(after_, bxor(side, @white), ask), else: lock_board_next1(b, side, ask)
      else
        lock_board_next1(b, side, ask)
      end
    end
  end

  defp lock_board_next1(b, side, ask) do
    simple_test(b, side, ask)
  end

  # ==== 6. The stuck mater and the stalemated side, move by move ====

  # Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
  # behind a double step just made (64: none). An en passant capture counts even where a pin along
  # the rank forbids it, so "none" is always right.
  defp can_move(b, mover, en_passant) do
    other = bxor(mover, @white)
    white = mover == @white
    {pawns_lo, pawns_hi} = elem(b, mover ||| @pawn)
    {king_lo, king_hi} = elem(b, mover ||| @king)
    {t485, t486} = elem(b, @white)
    {t487, t488} = elem(b, @black)
    occ_lo = t485 ||| t487
    occ_hi = t486 ||| t488
    k = lsb(king_lo, king_hi)
    {t489, t490} = king_from(k)
    {t491, t492} = elem(b, mover)
    steps_lo = t489 &&& bnot(t491)
    steps_hi = t490 &&& bnot(t492)
    if (steps_lo ||| steps_hi) != 0 and ({t493, t494} = attacks_of(b, other, occ_lo &&& bnot(king_lo), occ_hi &&& bnot(king_hi)); ((steps_lo &&& bnot(t493)) ||| (steps_hi &&& bnot(t494))) != 0) do
      true
    else
      if (pawns_lo ||| pawns_hi) == 0 do
        false
      else
        {t495, t496} = elem(b, other ||| @bishop)
        {t497, t498} = elem(b, other ||| @queen)
        bishops_lo = t495 ||| t497
        bishops_hi = t496 ||| t498
        {t499, t500} = elem(b, other ||| @rook)
        {t501, t502} = elem(b, other ||| @queen)
        rooks_lo = t499 ||| t501
        rooks_hi = t500 ||| t502
        {t503, t504} = if(white, do: (t58_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t58_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t58_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t58_lo >>> 1) &&& 0x7F7F7F7F), ((t58_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t58_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t59_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t59_hi = king_hi >>> 8; {((t59_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t59_lo >>> 1) &&& 0x7F7F7F7F), ((t59_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t59_hi >>> 1) &&& 0x7F7F7F7F)}))
        {t505, t506} = elem(b, other ||| @pawn)
        {t507, t508} = knight_from(k)
        {t509, t510} = elem(b, other ||| @knight)
        {t511, t512} = sliders_on(k, occ_lo, occ_hi, bishops_lo, bishops_hi, rooks_lo, rooks_hi)
        checking_lo = (t503 &&& t505) ||| (t507 &&& t509) ||| t511
        checking_hi = (t504 &&& t506) ||| (t508 &&& t510) ||| t512
        if ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0 do
          false
        else
          {t515, t516} = if((checking_lo ||| checking_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: ({t513, t514} = squares_between(k, lsb(checking_lo, checking_hi)); {t513 ||| checking_lo, t514 ||| checking_hi}))
          evade_lo = t515
          evade_hi = t516
          pinned_lo = 0
          pinned_hi = 0
          {snipers_lo, snipers_hi} = snipers_on(k, bishops_lo, bishops_hi, rooks_lo, rooks_hi)
          {pinned_lo, pinned_hi} = can_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
          {t521, t522} = if(en_passant < 64, do: {bit_lo(en_passant), bit_hi(en_passant)}, else: {0, 0})
          passant_lo = t521
          passant_hi = t522
          can_move_loop2(b, other, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, checking_lo, checking_hi, evade_lo, evade_hi, pinned_lo, pinned_hi, passant_lo, passant_hi)
        end
      end
    end
  end

  defp can_move_loop2(b, other, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, checking_lo, checking_hi, evade_lo, evade_hi, pinned_lo, pinned_hi, passant_lo, passant_hi) do
    if (pawns_lo ||| pawns_hi) != 0 do
      from = lsb(pawns_lo, pawns_hi)
      pawn_lo = bit_lo(from)
      pawn_hi = bit_hi(from)
      {t523, t524} = if(white, do: {(pawn_lo <<< 8) &&& 0xFFFFFFFF, ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF, pawn_hi >>> 8})
      one_lo = t523 &&& bnot(occ_lo)
      one_hi = t524 &&& bnot(occ_hi)
      {t527, t528} = if(white, do: (t525 = one_lo &&& 0x00FF0000; {(t525 <<< 8) &&& 0xFFFFFFFF, t525 >>> 24}), else: (t526 = one_hi &&& 0x0000FF00; {(t526 <<< 24) &&& 0xFFFFFFFF, t526 >>> 8}))
      two_lo = t527 &&& bnot(occ_lo)
      two_hi = t528 &&& bnot(occ_hi)
      {t529, t530} = if(white, do: (t60_lo = (pawn_lo <<< 8) &&& 0xFFFFFFFF; t60_hi = ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF; {((t60_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t60_lo >>> 1) &&& 0x7F7F7F7F), ((t60_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t60_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t61_lo = ((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF; t61_hi = pawn_hi >>> 8; {((t61_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t61_lo >>> 1) &&& 0x7F7F7F7F), ((t61_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t61_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t529
      hits_hi = t530
      {t533, t534} = if(((pinned_lo &&& pawn_lo) ||| (pinned_hi &&& pawn_hi)) != 0, do: line_through(k, from), else: {0xFFFFFFFF, 0xFFFFFFFF})
      line_lo = t533
      line_hi = t534
      capture_lo = hits_lo &&& passant_lo &&& line_lo
      capture_hi = hits_hi &&& passant_hi &&& line_hi
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {t535, t536} = elem(b, other)
      if (((one_lo ||| two_lo ||| (hits_lo &&& t535)) &&& line_lo &&& evade_lo) ||| ((one_hi ||| two_hi ||| (hits_hi &&& t536)) &&& line_hi &&& evade_hi)) != 0 do
        true
      else
        # an en passant capture answers the check of the pawn it takes too
        if (capture_lo ||| capture_hi) != 0 and ((checking_lo ||| checking_hi) == 0 or ({t537, t538} = if(not white, do: {(capture_lo <<< 8) &&& 0xFFFFFFFF, ((capture_hi <<< 8) ||| (capture_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((capture_lo >>> 8) ||| (capture_hi <<< 24)) &&& 0xFFFFFFFF, capture_hi >>> 8}); ((t537 &&& checking_lo) ||| (evade_lo &&& capture_lo) ||| (t538 &&& checking_hi) ||| (evade_hi &&& capture_hi)) != 0)) do
          true
        else
          can_move_loop2(b, other, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, checking_lo, checking_hi, evade_lo, evade_hi, pinned_lo, pinned_hi, passant_lo, passant_hi)
        end
      end
    else
      false
    end
  end

  defp can_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi) do
    if (snipers_lo ||| snipers_hi) != 0 do
      {t519, t520} = squares_between(k, lsb(snipers_lo, snipers_hi))
      on_line_lo = t519 &&& occ_lo
      on_line_hi = t520 &&& occ_hi
      {snipers_lo, snipers_hi} = pop(snipers_lo, snipers_hi)
      if (on_line_lo ||| on_line_hi) != 0 and not (((on_line_lo &&& (on_line_lo - 1)) ||| if(on_line_lo != 0, do: on_line_hi, else: on_line_hi &&& (on_line_hi - 1))) != 0) do
        pinned_lo = pinned_lo ||| (on_line_lo &&& pawns_lo)
        pinned_hi = pinned_hi ||| (on_line_hi &&& pawns_hi)
        can_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      else
        can_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      end
    else
      {pinned_lo, pinned_hi}
    end
  end

  # After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  # a legal move? With quiet, a move that gives check counts as one that leaves it a move.
  defp leaves_a_move(b, side, from, to, kind, now, two, en_passant, quiet) do
    mater = bxor(side, @white)
    t_lo = bit_lo(to)
    t_hi = bit_hi(to)
    {t543, t544} = if(en_passant, do: if(mater == @white, do: {(t_lo <<< 8) &&& 0xFFFFFFFF, ((t_hi <<< 8) ||| (t_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((t_lo >>> 8) ||| (t_hi <<< 24)) &&& 0xFFFFFFFF, t_hi >>> 8}), else: ({t541, t542} = elem(b, mater); {t_lo &&& t541, t_hi &&& t542}))
    taken_lo = t543
    taken_hi = t544
    after_ = b
    {t545, t546} = elem(after_, side ||| kind)
    after_ = put_elem(after_, side ||| kind, {bxor(t545, bit_lo(from)), bxor(t546, bit_hi(from))})
    {t547, t548} = elem(after_, side)
    after_ = put_elem(after_, side, {bxor(t547, bit_lo(from) ||| t_lo), bxor(t548, bit_hi(from) ||| t_hi)})
    {t549, t550} = elem(after_, mater ||| @pawn)
    after_ = put_elem(after_, mater ||| @pawn, {t549 &&& bnot(taken_lo), t550 &&& bnot(taken_hi)})
    {t551, t552} = elem(after_, mater)
    after_ = put_elem(after_, mater, {t551 &&& bnot(taken_lo), t552 &&& bnot(taken_hi)})
    {t553, t554} = elem(after_, side ||| now)
    after_ = put_elem(after_, side ||| now, {t553 ||| t_lo, t554 ||| t_hi})
    if can_move(after_, mater, if(two, do: (from + to) >>> 1, else: 64)) do
      true
    else
      quiet and ({t555, t556} = elem(after_, @white); {t557, t558} = elem(after_, @black); {t559, t560} = attacks_of(after_, side, t555 ||| t557, t556 ||| t558); {t561, t562} = elem(after_, mater ||| @king); ((t559 &&& t561) ||| (t560 &&& t562)) != 0)
    end
  end

  # Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
  # quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
  # (false) with a castling right of side's, or where no single move can mend what is open.
  @piece_kinds {@knight, @bishop, @rook, @queen}
  defp every_move_sticks(b, side, castling, en_passant, quiet, none_is_right) do
    mater = bxor(side, @white)
    white = side == @white
    {enemy_pawns_lo, enemy_pawns_hi} = elem(b, mater ||| @pawn)
    {enemy_king_lo, enemy_king_hi} = elem(b, mater ||| @king)
    {own_lo, own_hi} = elem(b, side)
    {king_lo, king_hi} = elem(b, side ||| @king)
    {t571, t572} = elem(b, @white)
    {t573, t574} = elem(b, @black)
    occ_lo = t571 ||| t573
    occ_hi = t572 ||| t574
    {t575, t576} = elem(b, mater)
    if t575 != (enemy_pawns_lo ||| enemy_king_lo) or t576 != (enemy_pawns_hi ||| enemy_king_hi) do
      false
    else
      if (castling &&& if(white, do: 3, else: 12)) != 0 do
        false
      else
        {t577, t578} = if(not white, do: (t62_lo = (enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF; t62_hi = ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t62_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t62_lo >>> 1) &&& 0x7F7F7F7F), ((t62_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t62_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t63_lo = ((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF; t63_hi = enemy_pawns_hi >>> 8; {((t63_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t63_lo >>> 1) &&& 0x7F7F7F7F), ((t63_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t63_hi >>> 1) &&& 0x7F7F7F7F)}))
        enemy_hits_lo = t577
        enemy_hits_hi = t578
        if not quiet and ({t579, t580} = if(not white, do: {(enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF, ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF, enemy_pawns_hi >>> 8}); t64_lo = t579 &&& bnot(occ_lo); t64_hi = t580 &&& bnot(occ_hi); ((t64_lo &&& (t64_lo - 1)) ||| if(t64_lo != 0, do: t64_hi, else: t64_hi &&& (t64_hi - 1))) != 0 or (t65_lo = enemy_hits_lo &&& own_lo; t65_hi = enemy_hits_hi &&& own_hi; ((t65_lo &&& (t65_lo - 1)) ||| if(t65_lo != 0, do: t65_hi, else: t65_hi &&& (t65_hi - 1))) != 0)) do
          false
        else
          {t581, t582} = if(white, do: (t66_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t66_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t66_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t66_lo >>> 1) &&& 0x7F7F7F7F), ((t66_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t66_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t67_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t67_hi = king_hi >>> 8; {((t67_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t67_lo >>> 1) &&& 0x7F7F7F7F), ((t67_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t67_hi >>> 1) &&& 0x7F7F7F7F)}))
          checking_lo = t581 &&& enemy_pawns_lo
          checking_hi = t582 &&& enemy_pawns_hi
          check = (checking_lo ||| checking_hi) != 0
          twice = ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0
          any = false
          if twice and not quiet do
            false
          else
            # in check: the king's steps, and taking the checking pawn
            {t583, t584} = if(not check, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: {if(twice, do: 0, else: checking_lo), if(twice, do: 0, else: checking_hi)})
            allowed_lo = t583
            allowed_hi = t584
            k = lsb(king_lo, king_hi)
            {t585, t586} = king_from(k)
            {t587, t588} = king_from(lsb(enemy_king_lo, enemy_king_hi))
            targets_lo = t585 &&& bnot(own_lo) &&& bnot(enemy_hits_lo) &&& bnot(t587)
            targets_hi = t586 &&& bnot(own_hi) &&& bnot(enemy_hits_hi) &&& bnot(t588)
            every_move_sticks_loop7(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, k, targets_lo, targets_hi)
          end
        end
      end
    end
  end

  defp every_move_sticks_loop7(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, k, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      any = true
      if leaves_a_move(b, side, k, lsb(targets_lo, targets_hi), @king, @king, false, false, quiet) do
        false
      else
        if targets_lo != 0 do
          targets_lo = targets_lo &&& (targets_lo - 1)
          every_move_sticks_loop7(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, k, targets_lo, targets_hi)
        else
          targets_hi = targets_hi &&& (targets_hi - 1)
          every_move_sticks_loop7(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, k, targets_lo, targets_hi)
        end
      end
    else
      every_move_sticks_next1(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi)
    end
  end

  defp every_move_sticks_next1(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi) do
    every_move_sticks_loop4(0, b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi)
  end

  defp every_move_sticks_loop4(i, b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi) do
    if i < 4 do
      kind = elem(@piece_kinds, i)
      {pieces_lo, pieces_hi} = elem(b, side ||| kind)
      every_move_sticks_loop5(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, i, kind, pieces_lo, pieces_hi)
    else
      every_move_sticks_next2(b, side, en_passant, quiet, none_is_right, mater, white, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi)
    end
  end

  defp every_move_sticks_loop5(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, i, kind, pieces_lo, pieces_hi) do
    if (pieces_lo ||| pieces_hi) != 0 do
      from = lsb(pieces_lo, pieces_hi)
      {pieces_lo, pieces_hi} = pop(pieces_lo, pieces_hi)
      targets_lo = 0
      targets_hi = 0
      {targets_lo, targets_hi} =
        if kind == @knight do
          {t591, t592} = knight_from(from)
          targets_lo = t591
          targets_hi = t592
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      {targets_lo, targets_hi} =
        if kind == @bishop or kind == @queen do
          {t593, t594} = bishop_from(from, occ_lo, occ_hi)
          targets_lo = targets_lo ||| t593
          targets_hi = targets_hi ||| t594
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      {targets_lo, targets_hi} =
        if kind == @rook or kind == @queen do
          {t595, t596} = rook_from(from, occ_lo, occ_hi)
          targets_lo = targets_lo ||| t595
          targets_hi = targets_hi ||| t596
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      targets_lo = targets_lo &&& bnot(own_lo) &&& allowed_lo
      targets_hi = targets_hi &&& bnot(own_hi) &&& allowed_hi
      every_move_sticks_loop6(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, targets_lo, targets_hi, i, kind, pieces_lo, pieces_hi, from)
    else
      every_move_sticks_loop4(i + 1, b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi)
    end
  end

  defp every_move_sticks_loop6(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, targets_lo, targets_hi, i, kind, pieces_lo, pieces_hi, from) do
    if (targets_lo ||| targets_hi) != 0 do
      any = true
      if leaves_a_move(b, side, from, lsb(targets_lo, targets_hi), kind, kind, false, false, quiet) do
        false
      else
        if targets_lo != 0 do
          targets_lo = targets_lo &&& (targets_lo - 1)
          every_move_sticks_loop6(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, targets_lo, targets_hi, i, kind, pieces_lo, pieces_hi, from)
        else
          targets_hi = targets_hi &&& (targets_hi - 1)
          every_move_sticks_loop6(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, targets_lo, targets_hi, i, kind, pieces_lo, pieces_hi, from)
        end
      end
    else
      every_move_sticks_loop5(b, side, en_passant, quiet, none_is_right, mater, white, own_lo, own_hi, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi, i, kind, pieces_lo, pieces_hi)
    end
  end

  defp every_move_sticks_next2(b, side, en_passant, quiet, none_is_right, mater, white, occ_lo, occ_hi, checking_lo, checking_hi, check, twice, any, allowed_lo, allowed_hi) do
    {t597, t598} = if(en_passant == @no_square, do: {0, 0}, else: {bit_lo(en_passant), bit_hi(en_passant)})
    passant_lo = t597
    passant_hi = t598
    {pawns_lo, pawns_hi} = elem(b, side ||| @pawn)
    {passant_lo, passant_hi} =
      if check and (twice or ({t601, t602} = if(not white, do: {(passant_lo <<< 8) &&& 0xFFFFFFFF, ((passant_hi <<< 8) ||| (passant_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((passant_lo >>> 8) ||| (passant_hi <<< 24)) &&& 0xFFFFFFFF, passant_hi >>> 8}); ((t601 &&& checking_lo) ||| (t602 &&& checking_hi)) == 0)) do
        passant_lo = 0
        passant_hi = 0
        {passant_lo, passant_hi}
      else
        {passant_lo, passant_hi}
      end
    every_move_sticks_loop1(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, passant_lo, passant_hi, pawns_lo, pawns_hi)
  end

  defp every_move_sticks_loop1(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, passant_lo, passant_hi, pawns_lo, pawns_hi) do
    if (pawns_lo ||| pawns_hi) != 0 do
      from = lsb(pawns_lo, pawns_hi)
      {t605, t606} = if(white, do: (t603 = bit_lo(from); t68_lo = (t603 <<< 8) &&& 0xFFFFFFFF; t68_hi = ((bit_hi(from) <<< 8) ||| (t603 >>> 24)) &&& 0xFFFFFFFF; {((t68_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t68_lo >>> 1) &&& 0x7F7F7F7F), ((t68_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t68_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t604 = bit_hi(from); t69_lo = ((bit_lo(from) >>> 8) ||| (t604 <<< 24)) &&& 0xFFFFFFFF; t69_hi = t604 >>> 8; {((t69_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t69_lo >>> 1) &&& 0x7F7F7F7F), ((t69_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t69_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t605
      hits_hi = t606
      {t611, t612} = if(check, do: {0, 0}, else: ({t609, t610} = if(white, do: (t607 = bit_lo(from); {(t607 <<< 8) &&& 0xFFFFFFFF, ((bit_hi(from) <<< 8) ||| (t607 >>> 24)) &&& 0xFFFFFFFF}), else: (t608 = bit_hi(from); {((bit_lo(from) >>> 8) ||| (t608 <<< 24)) &&& 0xFFFFFFFF, t608 >>> 8})); {t609 &&& bnot(occ_lo), t610 &&& bnot(occ_hi)}))
      one_lo = t611
      one_hi = t612
      {t615, t616} = if(white, do: (t613 = one_lo &&& 0x00FF0000; {(t613 <<< 8) &&& 0xFFFFFFFF, t613 >>> 24}), else: (t614 = one_hi &&& 0x0000FF00; {(t614 <<< 24) &&& 0xFFFFFFFF, t614 >>> 8}))
      two_lo = t615 &&& bnot(occ_lo)
      two_hi = t616 &&& bnot(occ_hi)
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {t617, t618} = elem(b, mater)
      targets_lo = one_lo ||| two_lo ||| (hits_lo &&& t617 &&& allowed_lo) ||| (hits_lo &&& passant_lo)
      targets_hi = one_hi ||| two_hi ||| (hits_hi &&& t618 &&& allowed_hi) ||| (hits_hi &&& passant_hi)
      every_move_sticks_loop2(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi)
    else
      every_move_sticks_next3(quiet, none_is_right, check, any)
    end
  end

  defp every_move_sticks_loop2(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      any = true
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      if to < 8 or to > 55 do
        every_move_sticks_loop3(0, b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi, to)
      else
        if leaves_a_move(b, side, from, to, @pawn, @pawn, ((two_lo &&& bit_lo(to)) ||| (two_hi &&& bit_hi(to))) != 0, ((hits_lo &&& passant_lo &&& bit_lo(to)) ||| (hits_hi &&& passant_hi &&& bit_hi(to))) != 0, quiet) do
          false
        else
          every_move_sticks_loop2(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi)
        end
      end
    else
      every_move_sticks_loop1(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, passant_lo, passant_hi, pawns_lo, pawns_hi)
    end
  end

  defp every_move_sticks_loop3(i, b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi, to) do
    if i < 4 do
      if leaves_a_move(b, side, from, to, @pawn, elem(@piece_kinds, i), false, false, quiet) do
        false
      else
        every_move_sticks_loop3(i + 1, b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi, to)
      end
    else
      every_move_sticks_loop2(b, side, quiet, none_is_right, mater, white, occ_lo, occ_hi, check, any, allowed_lo, allowed_hi, targets_lo, targets_hi, passant_lo, passant_hi, pawns_lo, pawns_hi, from, hits_lo, hits_hi, two_lo, two_hi)
    end
  end

  defp every_move_sticks_next3(quiet, none_is_right, check, any) do
    any or if(quiet, do: none_is_right, else: not check)
  end

  # The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  # has none or more than one.
  defp only_move(b, side) do
    other = bxor(side, @white)
    move = -1
    white = side == @white
    {pawns_lo, pawns_hi} = elem(b, side ||| @pawn)
    {king_lo, king_hi} = elem(b, side ||| @king)
    {t623, t624} = elem(b, @white)
    {t625, t626} = elem(b, @black)
    occ_lo = t623 ||| t625
    occ_hi = t624 ||| t626
    k = lsb(king_lo, king_hi)
    {t627, t628} = king_from(k)
    {t629, t630} = elem(b, side)
    steps_lo = t627 &&& bnot(t629)
    steps_hi = t628 &&& bnot(t630)
    {steps_lo, steps_hi} =
      if (steps_lo ||| steps_hi) != 0 do
        {t631, t632} = attacks_of(b, other, occ_lo &&& bnot(king_lo), occ_hi &&& bnot(king_hi))
        steps_lo = steps_lo &&& bnot(t631)
        steps_hi = steps_hi &&& bnot(t632)
        {steps_lo, steps_hi}
      else
        {steps_lo, steps_hi}
      end
    if ((steps_lo &&& (steps_lo - 1)) ||| if(steps_lo != 0, do: steps_hi, else: steps_hi &&& (steps_hi - 1))) != 0 do
      -1
    else
      move = if (steps_lo ||| steps_hi) != 0, do: k ||| (lsb(steps_lo, steps_hi) <<< 6), else: move
      {t633, t634} = elem(b, other ||| @bishop)
      {t635, t636} = elem(b, other ||| @queen)
      bishops_lo = t633 ||| t635
      bishops_hi = t634 ||| t636
      {t637, t638} = elem(b, other ||| @rook)
      {t639, t640} = elem(b, other ||| @queen)
      rooks_lo = t637 ||| t639
      rooks_hi = t638 ||| t640
      {t641, t642} = if(white, do: (t70_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t70_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t70_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t70_lo >>> 1) &&& 0x7F7F7F7F), ((t70_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t70_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t71_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t71_hi = king_hi >>> 8; {((t71_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t71_lo >>> 1) &&& 0x7F7F7F7F), ((t71_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t71_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t643, t644} = elem(b, other ||| @pawn)
      {t645, t646} = knight_from(k)
      {t647, t648} = elem(b, other ||| @knight)
      {t649, t650} = sliders_on(k, occ_lo, occ_hi, bishops_lo, bishops_hi, rooks_lo, rooks_hi)
      checking_lo = (t641 &&& t643) ||| (t645 &&& t647) ||| t649
      checking_hi = (t642 &&& t644) ||| (t646 &&& t648) ||| t650
      if ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0 do
        move
      else
        {t653, t654} = if((checking_lo ||| checking_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: ({t651, t652} = squares_between(k, lsb(checking_lo, checking_hi)); {t651 ||| checking_lo, t652 ||| checking_hi}))
        evade_lo = t653
        evade_hi = t654
        pinned_lo = 0
        pinned_hi = 0
        {snipers_lo, snipers_hi} = snipers_on(k, bishops_lo, bishops_hi, rooks_lo, rooks_hi)
        {pinned_lo, pinned_hi} = only_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
        only_move_loop2(b, other, move, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, evade_lo, evade_hi, pinned_lo, pinned_hi)
      end
    end
  end

  defp only_move_loop2(b, other, move, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, evade_lo, evade_hi, pinned_lo, pinned_hi) do
    if (pawns_lo ||| pawns_hi) != 0 do
      from = lsb(pawns_lo, pawns_hi)
      pawn_lo = bit_lo(from)
      pawn_hi = bit_hi(from)
      {t659, t660} = if(white, do: {(pawn_lo <<< 8) &&& 0xFFFFFFFF, ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF, pawn_hi >>> 8})
      one_lo = t659 &&& bnot(occ_lo)
      one_hi = t660 &&& bnot(occ_hi)
      {t663, t664} = if(white, do: (t661 = one_lo &&& 0x00FF0000; {(t661 <<< 8) &&& 0xFFFFFFFF, t661 >>> 24}), else: (t662 = one_hi &&& 0x0000FF00; {(t662 <<< 24) &&& 0xFFFFFFFF, t662 >>> 8}))
      two_lo = t663 &&& bnot(occ_lo)
      two_hi = t664 &&& bnot(occ_hi)
      {t665, t666} = if(white, do: (t72_lo = (pawn_lo <<< 8) &&& 0xFFFFFFFF; t72_hi = ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF; {((t72_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t72_lo >>> 1) &&& 0x7F7F7F7F), ((t72_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t72_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t73_lo = ((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF; t73_hi = pawn_hi >>> 8; {((t73_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t73_lo >>> 1) &&& 0x7F7F7F7F), ((t73_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t73_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t667, t668} = elem(b, other)
      targets_lo = (one_lo ||| two_lo ||| (t665 &&& t667)) &&& evade_lo
      targets_hi = (one_hi ||| two_hi ||| (t666 &&& t668)) &&& evade_hi
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {targets_lo, targets_hi} =
        if ((pinned_lo &&& pawn_lo) ||| (pinned_hi &&& pawn_hi)) != 0 do
          {t669, t670} = line_through(k, from)
          targets_lo = targets_lo &&& t669
          targets_hi = targets_hi &&& t670
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      if (targets_lo ||| targets_hi) == 0 do
        only_move_loop2(b, other, move, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, evade_lo, evade_hi, pinned_lo, pinned_hi)
      else
        if move >= 0 or ((targets_lo &&& (targets_lo - 1)) ||| if(targets_lo != 0, do: targets_hi, else: targets_hi &&& (targets_hi - 1))) != 0 or ((targets_lo &&& 0x000000FF) ||| (targets_hi &&& 0xFF000000)) != 0 do
          -1   # a promotion is four moves
        else
          move = from ||| (lsb(targets_lo, targets_hi) <<< 6)
          only_move_loop2(b, other, move, white, pawns_lo, pawns_hi, occ_lo, occ_hi, k, evade_lo, evade_hi, pinned_lo, pinned_hi)
        end
      end
    else
      move
    end
  end

  defp only_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi) do
    if (snipers_lo ||| snipers_hi) != 0 do
      {t657, t658} = squares_between(k, lsb(snipers_lo, snipers_hi))
      on_line_lo = t657 &&& occ_lo
      on_line_hi = t658 &&& occ_hi
      {snipers_lo, snipers_hi} = pop(snipers_lo, snipers_hi)
      if (on_line_lo ||| on_line_hi) != 0 and not (((on_line_lo &&& (on_line_lo - 1)) ||| if(on_line_lo != 0, do: on_line_hi, else: on_line_hi &&& (on_line_hi - 1))) != 0) do
        pinned_lo = pinned_lo ||| (on_line_lo &&& pawns_lo)
        pinned_hi = pinned_hi ||| (on_line_hi &&& pawns_hi)
        only_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      else
        only_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      end
    else
      {pinned_lo, pinned_hi}
    end
  end

  # The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
  # moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
  # en passant right.
  defp stalemated_on(b, side, castling, flagged) do
    mater = bxor(flagged, @white)
    {t671, t672} = elem(b, flagged)
    {t673, t674} = elem(b, flagged ||| @pawn)
    {t675, t676} = elem(b, flagged ||| @king)
    if t671 != (t673 ||| t675) or t672 != (t674 ||| t676) do
      false
    else
      {t677, t678} = elem(b, mater ||| @knight)
      {t679, t680} = elem(b, mater ||| @rook)
      {t681, t682} = elem(b, mater ||| @queen)
      if (t677 ||| t679 ||| t681 ||| t678 ||| t680 ||| t682) != 0 do
        false
      else
        if side == mater do
          every_move_sticks(b, mater, castling, @no_square, true, false)
        else
          move = only_move(b, flagged)
          if move < 0 do
            false
          else
            from = move &&& 63
            to = move >>> 6
            f_lo = bit_lo(from)
            f_hi = bit_hi(from)
            t_lo = bit_lo(to)
            t_hi = bit_hi(to)
            after_ = b
            {t683, t684} = elem(after_, mater ||| @pawn)
            after_ = put_elem(after_, mater ||| @pawn, {t683 &&& bnot(t_lo), t684 &&& bnot(t_hi)})
            {t685, t686} = elem(after_, mater ||| @bishop)
            after_ = put_elem(after_, mater ||| @bishop, {t685 &&& bnot(t_lo), t686 &&& bnot(t_hi)})
            {t687, t688} = elem(after_, mater)
            after_ = put_elem(after_, mater, {t687 &&& bnot(t_lo), t688 &&& bnot(t_hi)})
            {t689, t690} = elem(b, flagged ||| @king)
            {t691, t692} = elem(b, flagged ||| @king)
            {t693, t694} = elem(after_, flagged ||| if(((t691 &&& f_lo) ||| (t692 &&& f_hi)) != 0, do: @king, else: @pawn))
            after_ = put_elem(after_, flagged ||| if(((t689 &&& f_lo) ||| (t690 &&& f_hi)) != 0, do: @king, else: @pawn), {bxor(t693, f_lo ||| t_lo), bxor(t694, f_hi ||| t_hi)})
            {t695, t696} = elem(after_, flagged)
            after_ = put_elem(after_, flagged, {bxor(t695, f_lo ||| t_lo), bxor(t696, f_hi ||| t_hi)})
            {t697, t698} = elem(b, flagged ||| @pawn)
            two = ((t697 &&& f_lo) ||| (t698 &&& f_hi)) != 0 and (to == from + 16 or from == to + 16)
            every_move_sticks(after_, mater, castling, if(two, do: (from + to) >>> 1, else: @no_square), true, true)
          end
        end
      end
    end
  end

  # ==== 7. The answers ====

  # No game reaches a board without both kings, or with the two side by side.
  defp kings_stand(p) do
    if (pieces(p, :white_king_lo) ||| pieces(p, :white_king_hi)) == 0 or (pieces(p, :black_king_lo) ||| pieces(p, :black_king_hi)) == 0 or ((pieces(p, :white_king_lo) &&& (pieces(p, :white_king_lo) - 1)) ||| if(pieces(p, :white_king_lo) != 0, do: pieces(p, :white_king_hi), else: pieces(p, :white_king_hi) &&& (pieces(p, :white_king_hi) - 1))) != 0 or ((pieces(p, :black_king_lo) &&& (pieces(p, :black_king_lo) - 1)) ||| if(pieces(p, :black_king_lo) != 0, do: pieces(p, :black_king_hi), else: pieces(p, :black_king_hi) &&& (pieces(p, :black_king_hi) - 1))) != 0 do
      false
    else
      {t699, t700} = zone(pieces(p, :white_king_lo), pieces(p, :white_king_hi))
      ((t699 &&& pieces(p, :black_king_lo)) ||| (t700 &&& pieces(p, :black_king_hi))) == 0
    end
  end

  # The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
  defp write_boards(p, b) do
    b = put_elem(b, @white ||| @pawn, {pieces(p, :white_pawns_lo), pieces(p, :white_pawns_hi)})
    b = put_elem(b, @black ||| @pawn, {pieces(p, :black_pawns_lo), pieces(p, :black_pawns_hi)})
    b = put_elem(b, @white ||| @king, {pieces(p, :white_king_lo), pieces(p, :white_king_hi)})
    b = put_elem(b, @black ||| @king, {pieces(p, :black_king_lo), pieces(p, :black_king_hi)})
    b = put_elem(b, @white ||| @bishop, {pieces(p, :white_bishops_lo), pieces(p, :white_bishops_hi)})
    b = put_elem(b, @black ||| @bishop, {pieces(p, :black_bishops_lo), pieces(p, :black_bishops_hi)})
    b = put_elem(b, @white ||| @knight, {pieces(p, :white_knights_lo), pieces(p, :white_knights_hi)})
    b = put_elem(b, @black ||| @knight, {pieces(p, :black_knights_lo), pieces(p, :black_knights_hi)})
    b = put_elem(b, @white ||| @rook, {pieces(p, :white_rooks_lo), pieces(p, :white_rooks_hi)})
    b = put_elem(b, @black ||| @rook, {pieces(p, :black_rooks_lo), pieces(p, :black_rooks_hi)})
    b = put_elem(b, @white ||| @queen, {pieces(p, :white_queens_lo), pieces(p, :white_queens_hi)})
    b = put_elem(b, @black ||| @queen, {pieces(p, :black_queens_lo), pieces(p, :black_queens_hi)})
    b = put_elem(b, @white, {pieces(p, :white_pawns_lo) ||| pieces(p, :white_king_lo) ||| pieces(p, :white_bishops_lo) ||| pieces(p, :white_knights_lo) ||| pieces(p, :white_rooks_lo) ||| pieces(p, :white_queens_lo), pieces(p, :white_pawns_hi) ||| pieces(p, :white_king_hi) ||| pieces(p, :white_bishops_hi) ||| pieces(p, :white_knights_hi) ||| pieces(p, :white_rooks_hi) ||| pieces(p, :white_queens_hi)})
    put_elem(b, @black, {pieces(p, :black_pawns_lo) ||| pieces(p, :black_king_lo) ||| pieces(p, :black_bishops_lo) ||| pieces(p, :black_knights_lo) ||| pieces(p, :black_rooks_lo) ||| pieces(p, :black_queens_lo), pieces(p, :black_pawns_hi) ||| pieces(p, :black_king_hi) ||| pieces(p, :black_bishops_hi) ||| pieces(p, :black_knights_hi) ||| pieces(p, :black_rooks_hi) ||| pieces(p, :black_queens_hi)})
  end

  # Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
  # stalemated flagged side.
  defp proven_sides(p, ask, locks, stalemates) do
    if pieces(p, :en_passant) or not kings_stand(p) do
      0
    else
      b = Tuple.duplicate({0, 0}, 16)
      b = write_boards(p, b)
      side = if(pieces(p, :white_to_move), do: @white, else: @black)
      castling = if(pieces(p, :white_castles), do: 3, else: 0) ||| if(pieces(p, :black_castles), do: 12, else: 0)
      proven = if(locks, do: lock_board(b, side, castling, ask), else: 0)
      proven =
        if stalemates do
          proven =
            if (ask &&& bnot(proven) &&& @ask_white) != 0 and stalemated_on(b, side, castling, @white) do
              proven ||| @ask_white
            else
              proven
            end
          if (ask &&& bnot(proven) &&& @ask_black) != 0 and stalemated_on(b, side, castling, @black) do
            proven ||| @ask_black
          else
            proven
          end
        else
          proven
        end
      proven
    end
  end

  # Can White (white = true) or Black never be mated, by the lock detector?
  def cannot_be_mated?(p, white) do
    proven_sides(p, if(white, do: @ask_white, else: @ask_black), true, true) != 0
  end

  # Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
  def never_mated(p) do
    proven_sides(p, @ask_both, true, true)
  end

  # Its two halves, for a program that asks them at different times: the lock, and the last rule, the
  # stalemated flagged side.
  def locked?(p, white) do
    proven_sides(p, if(white, do: @ask_white, else: @ask_black), true, false) != 0
  end

  def stalemated_flagged?(p, white) do
    proven_sides(p, if(white, do: @ask_white, else: @ask_black), false, true) != 0
  end

  # ==== 8. A FEN's pieces ====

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

  # A letter of the castling field: does it name a right whose king and rook stand in place?
  defp right_stands(p, c, white) do
    {t701, t702} = if(white, do: {pieces(p, :white_king_lo) &&& 0x000000FF, 0}, else: {0, pieces(p, :black_king_hi) &&& 0xFF000000})
    king_lo = t701
    king_hi = t702
    {t703, t704} = if(white, do: {pieces(p, :white_rooks_lo) &&& 0x000000FF, 0}, else: {0, pieces(p, :black_rooks_hi) &&& 0xFF000000})
    rooks_lo = t703
    rooks_hi = t704
    if (king_lo ||| king_hi) == 0 do
      false
    else
      up = if(white, do: c, else: c - 32)
      king_file = lsb(king_lo, king_hi) &&& 7
      right_stands_loop1(rooks_lo, rooks_hi, up, king_file)
    end
  end

  defp right_stands_loop1(rooks_lo, rooks_hi, up, king_file) do
    if (rooks_lo ||| rooks_hi) != 0 do
      file = lsb(rooks_lo, rooks_hi) &&& 7
      {rooks_lo, rooks_hi} = pop(rooks_lo, rooks_hi)
      if up == ?K and file > king_file do
        true
      else
        if up == ?Q and file < king_file do
          true
        else
          if up != ?K and up != ?Q and file == up - ?A and file != king_file do
            true
          else
            right_stands_loop1(rooks_lo, rooks_hi, up, king_file)
          end
        end
      end
    else
      false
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
                if c == ?N do
                  p = pieces(p, white_knights_lo: pieces(p, :white_knights_lo) ||| sq_lo)
                  pieces(p, white_knights_hi: pieces(p, :white_knights_hi) ||| sq_hi)
                else
                  if c == ?n do
                    p = pieces(p, black_knights_lo: pieces(p, :black_knights_lo) ||| sq_lo)
                    pieces(p, black_knights_hi: pieces(p, :black_knights_hi) ||| sq_hi)
                  else
                    if c == ?R do
                      p = pieces(p, white_rooks_lo: pieces(p, :white_rooks_lo) ||| sq_lo)
                      pieces(p, white_rooks_hi: pieces(p, :white_rooks_hi) ||| sq_hi)
                    else
                      if c == ?r do
                        p = pieces(p, black_rooks_lo: pieces(p, :black_rooks_lo) ||| sq_lo)
                        pieces(p, black_rooks_hi: pieces(p, :black_rooks_hi) ||| sq_hi)
                      else
                        if c == ?Q do
                          p = pieces(p, white_queens_lo: pieces(p, :white_queens_lo) ||| sq_lo)
                          pieces(p, white_queens_hi: pieces(p, :white_queens_hi) ||| sq_hi)
                        else
                          p = pieces(p, black_queens_lo: pieces(p, :black_queens_lo) ||| sq_lo)
                          pieces(p, black_queens_hi: pieces(p, :black_queens_hi) ||| sq_hi)
                        end
                      end
                    end
                  end
                end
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
              t705 = 8 * rank + file
              put_man(p, c, bit_lo(t705), bit_hi(t705))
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
    p = pieces(p, white_to_move: white)
    {p, i} = read_fields_loop1(p, text, n, i)
    i = next_field(text, n, i)
    if i + 1 >= n do
      p
    else
      target_file = elem(text, i) - ?a
      target_rank = elem(text, i + 1) - ?1
      if target_file < 0 or target_file > 7 or target_rank < 0 or target_rank > 7 do
        p
      else
        t706 = 8 * target_rank + target_file
        target_lo = bit_lo(t706)
        target_hi = bit_hi(t706)
        {t707, t708} = if(white, do: (t74_lo = ((target_lo >>> 8) ||| (target_hi <<< 24)) &&& 0xFFFFFFFF; t74_hi = target_hi >>> 8; {(((t74_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t74_lo >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :white_pawns_lo), (((t74_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t74_hi >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :white_pawns_hi)}), else: (t75_lo = (target_lo <<< 8) &&& 0xFFFFFFFF; t75_hi = ((target_hi <<< 8) ||| (target_lo >>> 24)) &&& 0xFFFFFFFF; {(((t75_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t75_lo >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :black_pawns_lo), (((t75_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t75_hi >>> 1) &&& 0x7F7F7F7F)) &&& pieces(p, :black_pawns_hi)}))
        pieces(p, en_passant: (t707 ||| t708) != 0)
      end
    end
  end

  defp read_fields_loop1(p, text, n, i) do
    if i < n and elem(text, i) != ?\s do
      c = elem(text, i)
      i = i + 1
      p = if c >= ?A and c <= ?Z and right_stands(p, c, true), do: pieces(p, white_castles: true), else: p
      if c >= ?a and c <= ?z and right_stands(p, c, false) do
        p = pieces(p, black_castles: true)
        read_fields_loop1(p, text, n, i)
      else
        read_fields_loop1(p, text, n, i)
      end
    else
      {p, i}
    end
  end

  defp read_pieces(p, text, n) do
    {t718, p} = read_board(p, text, n)
    from = t718
    read_fields(p, text, n, from)
  end

  @doc "The pieces of a FEN. The en passant square counts only if a pawn can capture onto it."
  def from_fen(fen), do: read_pieces(pieces(), List.to_tuple(:binary.bin_to_list(fen)), byte_size(fen))

  @doc """
  The same from your own bitboards, integers of 64 bits: `Lock.new(white_king: 1 <<< 4, black_king: 1 <<< 60, white_pawns: 0xFF00)`.
  The sets are white_pawns, black_pawns, white_king, black_king, white_bishops, black_bishops, white_knights, black_knights, white_rooks, black_rooks, white_queens, black_queens;
  true or false are white_to_move, en_passant, white_castles, black_castles.
  """
  def new(fields) do
    Enum.reduce(fields, pieces(), fn
      {:white_pawns, w}, p -> pieces(p, white_pawns_lo: w &&& 0xFFFFFFFF, white_pawns_hi: w >>> 32)
      {:black_pawns, w}, p -> pieces(p, black_pawns_lo: w &&& 0xFFFFFFFF, black_pawns_hi: w >>> 32)
      {:white_king, w}, p -> pieces(p, white_king_lo: w &&& 0xFFFFFFFF, white_king_hi: w >>> 32)
      {:black_king, w}, p -> pieces(p, black_king_lo: w &&& 0xFFFFFFFF, black_king_hi: w >>> 32)
      {:white_bishops, w}, p -> pieces(p, white_bishops_lo: w &&& 0xFFFFFFFF, white_bishops_hi: w >>> 32)
      {:black_bishops, w}, p -> pieces(p, black_bishops_lo: w &&& 0xFFFFFFFF, black_bishops_hi: w >>> 32)
      {:white_knights, w}, p -> pieces(p, white_knights_lo: w &&& 0xFFFFFFFF, white_knights_hi: w >>> 32)
      {:black_knights, w}, p -> pieces(p, black_knights_lo: w &&& 0xFFFFFFFF, black_knights_hi: w >>> 32)
      {:white_rooks, w}, p -> pieces(p, white_rooks_lo: w &&& 0xFFFFFFFF, white_rooks_hi: w >>> 32)
      {:black_rooks, w}, p -> pieces(p, black_rooks_lo: w &&& 0xFFFFFFFF, black_rooks_hi: w >>> 32)
      {:white_queens, w}, p -> pieces(p, white_queens_lo: w &&& 0xFFFFFFFF, white_queens_hi: w >>> 32)
      {:black_queens, w}, p -> pieces(p, black_queens_lo: w &&& 0xFFFFFFFF, black_queens_hi: w >>> 32)
      {:white_to_move, yes}, p -> pieces(p, white_to_move: yes)
      {:en_passant, yes}, p -> pieces(p, en_passant: yes)
      {:white_castles, yes}, p -> pieces(p, white_castles: yes)
      {:black_castles, yes}, p -> pieces(p, black_castles: yes)
    end)
  end
end
