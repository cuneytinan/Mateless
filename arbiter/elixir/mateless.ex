# Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
#
# Bitboards and magic bitboards. A set of squares is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): Erlang
# counts fast on numbers below 2^59, not on 64 bits. Nothing changes in place: a function gives back what it has changed,
# and to take a move back is to go on with the position before it. A loop is a function that calls itself (name_loop1).

defmodule Mateless.Tables do
  @moduledoc false
  # The tables of Mateless, made while it is compiled. A set of squares is a pair of numbers of 32 bits.
  import Bitwise
  @rook_steps [{1, 0}, {-1, 0}, {0, 1}, {0, -1}]
  @bishop_steps [{1, 1}, {-1, -1}, {1, -1}, {-1, 1}]

  # Magic numbers: for each square one for each half of the men on its lines, then how far to shift the sum of the products
  # and how many bits to keep. No product leaves the numbers that fit in a word, on which Erlang is fast. Found once by
  # random search; making the tables checks every one of them.
  @rook_magic [
    {0x2000886, 0x3000844, 22, 12}, {0x3800360, 0x844001, 22, 11}, {0x2001140, 0x2008020, 22, 11}, {0x2001140, 0x200201, 23, 11},
    {0x2009002, 0x2200078, 23, 11}, {0x2001008, 0xCEA00, 22, 11}, {0x200A10C, 0x2000208, 22, 11}, {0x2003AC2, 0x4C0003, 22, 12},
    {0x1A0002, 0x850016, 23, 11}, {0x80104, 0x2082884, 24, 10}, {0x80100, 0x20028A0, 26, 10}, {0x2500090, 0x4B0612, 25, 10},
    {0x10A0022, 0x1B69016, 22, 10}, {0x600280, 0x3200250, 27, 10}, {0x8002C2, 0x2870120, 27, 10}, {0x2000A00, 0x18C0500, 30, 11},
    {0x2509600, 0x2010021, 23, 11}, {0x2808480, 0x402002, 23, 10}, {0x2000802, 0x3000882, 26, 10}, {0x2002004, 0x1200A22, 27, 10},
    {0x75001, 0x801008, 26, 10}, {0x230022, 0x8C0804, 27, 10}, {0x2FB0004, 0x5B8202, 28, 10}, {0x48001, 0xA031C0, 27, 11},
    {0x99000E, 0x2004084, 23, 11}, {0x2D412C, 0x2008404, 23, 10}, {0x810019, 0xC42000, 22, 10}, {0x20C4118, 0x800800, 25, 10},
    {0xA00220, 0x10C80D0, 26, 10}, {0x30400CC, 0x9001A0, 24, 10}, {0x3250104, 0x886210, 22, 10}, {0xB11490, 0x1482033, 24, 11},
    {0x349700, 0x2000610, 23, 11}, {0x8104C0, 0x1002484, 22, 10}, {0xEB241, 0x1006000, 22, 10}, {0x4940A2, 0x2005018, 22, 10},
    {0x1810168, 0x3001000, 23, 10}, {0x352101A, 0x200184C, 22, 10}, {0x26C82A, 0x2000400, 23, 10}, {0x11140C6, 0x1000500, 22, 11},
    {0x2842A00, 0x1840006, 24, 11}, {0xBE010, 0x404001, 22, 10}, {0x480300, 0x2880220, 25, 10}, {0x30A00E0, 0x420038, 23, 10},
    {0x110020, 0x22000A0, 27, 10}, {0x9008, 0x2020035, 23, 10}, {0x2808011, 0xC00168, 26, 10}, {0x808002, 0x2090100, 22, 11},
    {0x740866, 0x1088400, 22, 11}, {0x1820514, 0x844C00, 23, 10}, {0x802140, 0x8A0600, 23, 10}, {0x385842, 0xA01200, 22, 10},
    {0x328E03A, 0x1120A00, 22, 10}, {0x1A80A2, 0x1024009, 25, 10}, {0x1420034, 0x886200, 23, 10}, {0x231D504, 0x820001, 29, 11},
    {0x218411, 0xCE0014, 22, 12}, {0x900118, 0x1920410, 24, 11}, {0x25440, 0x200802A, 22, 11}, {0x411001, 0x1A0006B, 22, 11},
    {0x17100D0, 0x188002F, 22, 11}, {0x803A0, 0x744008, 24, 11}, {0x1920008, 0x1840082, 23, 11}, {0xFD4119, 0x3D02080, 26, 12}
  ]
  @bishop_magic [
    {0xA25202, 0x200104C, 24, 6}, {0x644111, 0x2101888, 30, 5}, {0x2602630, 0x2580262, 29, 5}, {0x2A0E134, 0x28888, 29, 5},
    {0x3430B08, 0x10C20, 24, 5}, {0x802025, 0x1420120, 23, 5}, {0x3202A41, 0x210802, 23, 5}, {0x54801D, 0x420201, 24, 6},
    {0x3202202, 0x2102208, 23, 5}, {0x20319, 0x105A849, 24, 5}, {0x110424, 0x813208, 26, 5}, {0x10B0886, 0x420420, 26, 5},
    {0x1807845, 0x2904120, 25, 6}, {0x2905D01, 0x110000E, 26, 5}, {0x240CC44, 0x2184600, 26, 5}, {0x4CFE41, 0x4D1000, 26, 5},
    {0x1C4E809, 0x208410, 22, 5}, {0x1098823, 0x599004, 22, 5}, {0x1160101, 0x2043504, 23, 7}, {0xA0301, 0x3500412, 23, 7},
    {0x488164, 0x2A00331, 25, 7}, {0x20B0012, 0xC202B2, 25, 7}, {0x811402, 0x1105A01, 27, 5}, {0x8E1804, 0x2404169, 30, 5},
    {0x2010901, 0x1803300, 23, 5}, {0x1808021, 0x822026, 22, 5}, {0x88B104, 0x2020064, 23, 7}, {0x200800, 0x300C208, 23, 9},
    {0xA8CA00, 0x1401002, 22, 9}, {0x32140, 0x22008A0, 22, 7}, {0x1B0108, 0x1A08802, 26, 5}, {0xE10D20, 0x440426, 27, 5},
    {0xA6086, 0x864210, 23, 5}, {0x1621203, 0x428258, 31, 5}, {0x20C5311, 0x160048, 22, 7}, {0x3400401, 0x2B00901, 23, 9},
    {0x820086, 0x150034, 22, 9}, {0x300E02, 0x2A1CB08, 25, 7}, {0x2C03014, 0x28B8470, 29, 5}, {0x21C05, 0x7242E2, 27, 5},
    {0x8040A4, 0x3080C05, 24, 5}, {0x15D0402, 0x20B2061, 27, 5}, {0x108A032, 0x908201, 23, 7}, {0x23A4203, 0x2410401, 25, 7},
    {0x1190801, 0x585100, 24, 7}, {0x1190905, 0x3026A00, 25, 7}, {0x1308021, 0xC20021, 24, 5}, {0x81109, 0x203416C, 27, 5},
    {0x8E8084, 0x1110004, 25, 5}, {0x2891309, 0x14202E2, 24, 5}, {0x1943482, 0x3030A62, 26, 5}, {0x8231, 0x2820022, 26, 5},
    {0x2400B01, 0x20625B, 23, 5}, {0x2282AE8, 0x1150021, 26, 5}, {0x14180A0, 0x34A1242, 29, 5}, {0x2D03092, 0x840150, 28, 5},
    {0x2011101, 0x110014C, 25, 6}, {0x361, 0x1018280, 25, 5}, {0x1412948, 0x188203A, 29, 5}, {0x18C48A2, 0x108080A, 29, 5},
    {0x60101B, 0x1CC5040, 23, 5}, {0x1709194, 0x2862740, 24, 5}, {0x902321, 0x10328A8, 23, 5}, {0x823004, 0x1114600, 26, 6}
  ]

  def split(w), do: {w &&& 0xFFFFFFFF, w >>> 32}
  def by_square(f), do: List.to_tuple(for sq <- 0..63, do: split(f.(sq)))
  def bit_lo, do: List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 1 <<< sq, else: 0))
  def bit_hi, do: List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 0, else: 1 <<< (sq - 32)))
  # The number of a word's only bit, by its rest after a division by 37.
  def lsb_of, do: List.to_tuple(for i <- 0..36, do: Enum.find(0..31, 0, &(rem(1 <<< &1, 37) == i)))

  defp on_board(f, r), do: f in 0..7 and r in 0..7

  defp hops(sq, steps) do
    for {df, dr} <- steps, on_board((sq &&& 7) + df, (sq >>> 3) + dr), reduce: 0 do
      w -> w ||| 1 <<< (sq + 8 * dr + df)
    end
  end

  def knight_from, do: by_square(&hops(&1, [{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}]))
  def king_from, do: by_square(&hops(&1, @rook_steps ++ @bishop_steps))
  def white_pawn_from, do: by_square(&hops(&1, [{1, 1}, {-1, 1}]))
  def black_pawn_from, do: by_square(&hops(&1, [{1, -1}, {-1, -1}]))
  def rook_open, do: by_square(&rays(&1, @rook_steps, 0))
  def bishop_open, do: by_square(&rays(&1, @bishop_steps, 0))

  # The squares on from sq in each direction, up to and with the first man of occ.
  defp rays(sq, steps, occ), do: Enum.reduce(steps, 0, fn {df, dr}, w -> ray(w, (sq &&& 7) + df, (sq >>> 3) + dr, df, dr, occ) end)

  defp ray(w, f, r, df, dr, occ) do
    b = if on_board(f, r), do: 1 <<< (8 * r + f), else: 0
    if b == 0 or (occ &&& b) != 0, do: w ||| b, else: ray(w ||| b, f + df, r + dr, df, dr, occ)
  end

  # [a <<< 6 ||| b]: the squares strictly between a and b on one line, and the whole line through them.
  def between, do: lines(fn steps, a, b -> rays(a, steps, 1 <<< b) &&& rays(b, steps, 1 <<< a) end)
  def line_of, do: lines(fn steps, a, b -> (rays(a, steps, 0) &&& rays(b, steps, 0)) ||| 1 <<< a ||| 1 <<< b end)

  defp lines(f) do
    List.to_tuple(
      for a <- 0..63, b <- 0..63 do
        steps = Enum.find([@rook_steps, @bishop_steps], &((rays(a, &1, 0) >>> b &&& 1) == 1))
        split(if steps, do: f.(steps, a, b), else: 0)
      end
    )
  end

  # For each square: the masks of both halves, the magic numbers, the shift, the bits to keep, and the attack sets.
  def rooks, do: magic(@rook_steps, @rook_magic)
  def bishops, do: magic(@bishop_steps, @bishop_magic)

  defp magic(steps, numbers) do
    List.to_tuple(
      for {{a, b, shift, bits}, sq} <- Enum.with_index(numbers) do
        mask = Enum.reduce(steps, 0, fn {df, dr}, w -> inner(w, (sq &&& 7) + df, (sq >>> 3) + dr, df, dr) end)
        {mask_lo, mask_hi} = split(mask)
        keep = (1 <<< bits) - 1

        sets =
          for occ <- subsets(mask), reduce: %{} do
            sets ->
              {lo, hi} = split(occ)
              set = split(rays(sq, steps, occ))
              Map.update(sets, (lo * a + hi * b) >>> shift &&& keep, set, fn ^set -> set end)
          end

        {mask_lo, mask_hi, a, b, shift, keep, List.to_tuple(for(i <- 0..keep, do: Map.get(sets, i, {0, 0})))}
      end
    )
  end

  # The squares whose men can stop a slider: all but the last of each line.
  defp inner(w, f, r, df, dr) do
    if on_board(f + df, r + dr), do: inner(w ||| 1 <<< (8 * r + f), f + df, r + dr, df, dr), else: w
  end

  defp subsets(mask), do: Stream.iterate(0, &((&1 - mask) &&& mask)) |> Enum.take(1 <<< length(for <<1::1 <- <<mask::64>> >>, do: 1))
end

defmodule Mateless do
  @moduledoc "Can this side still be mated?"
  import Bitwise
  require Record
  @compile {:inline, lsb32: 1, lsb: 2, pop: 2, count32: 1, rook_from: 3, bishop_from: 3, bit_lo: 1, bit_hi: 1}
  @compile {:inline, knight_from: 1, king_from: 1, white_pawn_from: 1, black_pawn_from: 1, rook_open: 1, bishop_open: 1}

  # ==== 1. Pieces, colours, squares ====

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

  # A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
  @flag_castle 1
  @flag_en_passant 2
  @flag_double 4
  @flag_promotion 8
  @promotions {@queen, @rook, @bishop, @knight}

  # ==== 2. Bitboards ====

  # Every square of the set and its eight neighbours.
  defp zone(w_lo, w_hi) do
    v_lo = (w_lo ||| (w_lo <<< 8) ||| (w_lo >>> 8) ||| (w_hi <<< 24)) &&& 0xFFFFFFFF
    v_hi = (w_hi ||| (w_hi <<< 8) ||| (w_lo >>> 24) ||| (w_hi >>> 8)) &&& 0xFFFFFFFF
    {v_lo ||| ((v_lo <<< 1) &&& 0xFEFEFEFE) ||| ((v_lo >>> 1) &&& 0x7F7F7F7F), v_hi ||| ((v_hi <<< 1) &&& 0xFEFEFEFE) ||| ((v_hi >>> 1) &&& 0x7F7F7F7F)}
  end

  # Magic numbers, found once by random search; building the tables checks every one of them.
  defp on_board(file, rank) do
    file >= 0 and file < 8 and rank >= 0 and rank < 8
  end

  @bit_lo Mateless.Tables.bit_lo()
  @bit_hi Mateless.Tables.bit_hi()
  @lsb_of Mateless.Tables.lsb_of()
  @knight_from Mateless.Tables.knight_from()
  @king_from Mateless.Tables.king_from()
  @white_pawn_from Mateless.Tables.white_pawn_from()
  @black_pawn_from Mateless.Tables.black_pawn_from()
  @between Mateless.Tables.between()
  @line_of Mateless.Tables.line_of()
  @rook_open Mateless.Tables.rook_open()
  @bishop_open Mateless.Tables.bishop_open()
  @rooks Mateless.Tables.rooks()
  @bishops Mateless.Tables.bishops()

  defp bit_lo(sq), do: elem(@bit_lo, sq)
  defp bit_hi(sq), do: elem(@bit_hi, sq)
  defp knight_from(sq), do: elem(@knight_from, sq)
  defp king_from(sq), do: elem(@king_from, sq)
  defp white_pawn_from(sq), do: elem(@white_pawn_from, sq)
  defp black_pawn_from(sq), do: elem(@black_pawn_from, sq)
  defp rook_open(sq), do: elem(@rook_open, sq)
  defp bishop_open(sq), do: elem(@bishop_open, sq)
  defp between(ab), do: elem(@between, ab)
  defp line_of(ab), do: elem(@line_of, ab)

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

  # The attacks of a rook or a bishop on sq, the board occupied as lo, hi. (The large tables each stand in one function that is not
  # written out where it is called: the compiler would look through them every time.)
  defp rook_data(sq), do: elem(@rooks, sq)
  defp bishop_data(sq), do: elem(@bishops, sq)

  defp rook_from(sq, lo, hi) do
    {mask_lo, mask_hi, a, b, shift, keep, sets} = rook_data(sq)
    elem(sets, (((lo &&& mask_lo) * a + (hi &&& mask_hi) * b) >>> shift) &&& keep)
  end

  defp bishop_from(sq, lo, hi) do
    {mask_lo, mask_hi, a, b, shift, keep, sets} = bishop_data(sq)
    elem(sets, (((lo &&& mask_lo) * a + (hi &&& mask_hi) * b) >>> shift) &&& keep)
  end

  # ==== 3. The position ====

  Record.defrecordp(:position, bb: Tuple.duplicate({0, 0}, 16), side: 0, en_passant: 0, halfmove: 0, castling: 0, board: Tuple.duplicate(0, 64), rights_at: Tuple.duplicate(0, 64), castling_rook: Tuple.duplicate(0, 4))

  # ==== 4. Attacks ====

  # Does colour `by` attack sq, with the board occupied as occ?
  defp attacked_by(p, sq, by, occ_lo, occ_hi) do
    {t53, t54} = if(by == @white, do: black_pawn_from(sq), else: white_pawn_from(sq))
    pawn_lo = t53
    pawn_hi = t54
    {t55, t56} = elem(position(p, :bb), by ||| @pawn)
    if ((pawn_lo &&& t55) ||| (pawn_hi &&& t56)) != 0 do
      true
    else
      {t57, t58} = knight_from(sq)
      {t59, t60} = elem(position(p, :bb), by ||| @knight)
      if ((t57 &&& t59) ||| (t58 &&& t60)) != 0 do
        true
      else
        {t61, t62} = king_from(sq)
        {t63, t64} = elem(position(p, :bb), by ||| @king)
        if ((t61 &&& t63) ||| (t62 &&& t64)) != 0 do
          true
        else
          {queens_lo, queens_hi} = elem(position(p, :bb), by ||| @queen)
          {t67, t68} = elem(position(p, :bb), by ||| @rook)
          rooks_lo = t67 ||| queens_lo
          rooks_hi = t68 ||| queens_hi
          {t69, t70} = elem(position(p, :bb), by ||| @bishop)
          bishops_lo = t69 ||| queens_lo
          bishops_hi = t70 ||| queens_hi
          {t71, t72} = rook_open(sq)
          if ((t71 &&& rooks_lo) ||| (t72 &&& rooks_hi)) != 0 and ({t73, t74} = rook_from(sq, occ_lo, occ_hi); ((t73 &&& rooks_lo) ||| (t74 &&& rooks_hi)) != 0) do
            true
          else
            {t75, t76} = bishop_open(sq)
            ((t75 &&& bishops_lo) ||| (t76 &&& bishops_hi)) != 0 and ({t77, t78} = bishop_from(sq, occ_lo, occ_hi); ((t77 &&& bishops_lo) ||| (t78 &&& bishops_hi)) != 0)
          end
        end
      end
    end
  end

  # Is the side to move in check?
  defp in_check(p) do
    {t79, t80} = elem(position(p, :bb), position(p, :side) ||| @king)
    {t81, t82} = elem(position(p, :bb), @white)
    {t83, t84} = elem(position(p, :bb), @black)
    attacked_by(p, lsb(t79, t80), bxor(position(p, :side), @white), t81 ||| t83, t82 ||| t84)
  end

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  defp attacks_of(bb, by, occ_lo, occ_hi) do
    {t89, t90} = if(by == @white, do: ({t85, t86} = elem(bb, by ||| @pawn); t6_lo = (t85 <<< 8) &&& 0xFFFFFFFF; t6_hi = ((t86 <<< 8) ||| (t85 >>> 24)) &&& 0xFFFFFFFF; {((t6_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t6_lo >>> 1) &&& 0x7F7F7F7F), ((t6_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t6_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t87, t88} = elem(bb, by ||| @pawn); t7_lo = ((t87 >>> 8) ||| (t88 <<< 24)) &&& 0xFFFFFFFF; t7_hi = t88 >>> 8; {((t7_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t7_lo >>> 1) &&& 0x7F7F7F7F), ((t7_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t7_hi >>> 1) &&& 0x7F7F7F7F)}))
    {t91, t92} = elem(bb, by ||| @king)
    {t93, t94} = king_from(lsb(t91, t92))
    a_lo = t89 ||| t93
    a_hi = t90 ||| t94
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
    {t97, t98} = elem(bb, by ||| @rook)
    {t99, t100} = elem(bb, by ||| @queen)
    r_lo = t97 ||| t99
    r_hi = t98 ||| t100
    {a_lo, a_hi} = attacks_of_loop1(occ_lo, occ_hi, a_lo, a_hi, r_lo, r_hi)
    {t103, t104} = elem(bb, by ||| @bishop)
    {t105, t106} = elem(bb, by ||| @queen)
    b_lo = t103 ||| t105
    b_hi = t104 ||| t106
    attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi)
  end

  defp attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi) do
    if (b_lo ||| b_hi) != 0 do
      {t107, t108} = bishop_from(lsb(b_lo, b_hi), occ_lo, occ_hi)
      a_lo = a_lo ||| t107
      a_hi = a_hi ||| t108
      if b_lo != 0 do
        b_lo = b_lo &&& (b_lo - 1)
        attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi)
      else
        b_hi = b_hi &&& (b_hi - 1)
        attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi)
      end
    else
      {a_lo, a_hi}
    end
  end

  defp attacks_of_loop1(occ_lo, occ_hi, a_lo, a_hi, r_lo, r_hi) do
    if (r_lo ||| r_hi) != 0 do
      {t101, t102} = rook_from(lsb(r_lo, r_hi), occ_lo, occ_hi)
      a_lo = a_lo ||| t101
      a_hi = a_hi ||| t102
      if r_lo != 0 do
        r_lo = r_lo &&& (r_lo - 1)
        attacks_of_loop1(occ_lo, occ_hi, a_lo, a_hi, r_lo, r_hi)
      else
        r_hi = r_hi &&& (r_hi - 1)
        attacks_of_loop1(occ_lo, occ_hi, a_lo, a_hi, r_lo, r_hi)
      end
    else
      {a_lo, a_hi}
    end
  end

  # Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
  defp en_passant_legal(p, from, to) do
    us = position(p, :side)
    them = bxor(us, @white)
    {t109, t110} = elem(position(p, :bb), us ||| @king)
    king = lsb(t109, t110)
    t111 = bxor(to, 8)
    captured_lo = bit_lo(t111)
    captured_hi = bit_hi(t111)
    {t112, t113} = elem(position(p, :bb), @white)
    {t114, t115} = elem(position(p, :bb), @black)
    occ_lo = ((t112 ||| t114) &&& bnot(bit_lo(from)) &&& bnot(captured_lo)) ||| bit_lo(to)
    occ_hi = ((t113 ||| t115) &&& bnot(bit_hi(from)) &&& bnot(captured_hi)) ||| bit_hi(to)
    {t120, t121} = if(us == @white, do: white_pawn_from(king), else: black_pawn_from(king))
    pawn_lo = t120
    pawn_hi = t121
    {t122, t123} = elem(position(p, :bb), them ||| @pawn)
    if ((pawn_lo &&& t122 &&& bnot(captured_lo)) ||| (pawn_hi &&& t123 &&& bnot(captured_hi))) != 0 do
      false
    else
      {t124, t125} = knight_from(king)
      {t126, t127} = elem(position(p, :bb), them ||| @knight)
      if ((t124 &&& t126) ||| (t125 &&& t127)) != 0 do
        false
      else
        {queens_lo, queens_hi} = elem(position(p, :bb), them ||| @queen)
        {t130, t131} = rook_from(king, occ_lo, occ_hi)
        {t132, t133} = elem(position(p, :bb), them ||| @rook)
        if ((t130 &&& (t132 ||| queens_lo)) ||| (t131 &&& (t133 ||| queens_hi))) != 0 do
          false
        else
          {t134, t135} = bishop_from(king, occ_lo, occ_hi)
          {t136, t137} = elem(position(p, :bb), them ||| @bishop)
          ((t134 &&& (t136 ||| queens_lo)) ||| (t135 &&& (t137 ||| queens_hi))) == 0
        end
      end
    end
  end

  # Can a pawn of the side to move legally capture onto sq en passant?
  defp can_capture_en_passant(p, sq) do
    {t142, t143} = if(position(p, :side) == @white, do: black_pawn_from(sq), else: white_pawn_from(sq))
    {t144, t145} = elem(position(p, :bb), position(p, :side) ||| @pawn)
    w_lo = t142 &&& t144
    w_hi = t143 &&& t145
    can_capture_en_passant_loop1(p, sq, w_lo, w_hi)
  end

  defp can_capture_en_passant_loop1(p, sq, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      if en_passant_legal(p, lsb(w_lo, w_hi), sq) do
        true
      else
        if w_lo != 0 do
          w_lo = w_lo &&& (w_lo - 1)
          can_capture_en_passant_loop1(p, sq, w_lo, w_hi)
        else
          w_hi = w_hi &&& (w_hi - 1)
          can_capture_en_passant_loop1(p, sq, w_lo, w_hi)
        end
      end
    else
      false
    end
  end

  # ==== 5. Legal moves ====

  # What the moves of a position have in common: the king to move, how many men check it (2: two or
  # more), the squares that answer a check (all of them when there is none), and the pinned men.
  Record.defrecordp(:context, king: 0, checks: 0, evade_lo: 0, evade_hi: 0, pinned_lo: 0, pinned_hi: 0)

  defp look(p) do
    c = context()
    us = position(p, :side)
    them = bxor(us, @white)
    {t146, t147} = elem(position(p, :bb), us ||| @king)
    king = lsb(t146, t147)
    {t148, t149} = elem(position(p, :bb), @white)
    {t150, t151} = elem(position(p, :bb), @black)
    occ_lo = t148 ||| t150
    occ_hi = t149 ||| t151
    {queens_lo, queens_hi} = elem(position(p, :bb), them ||| @queen)
    {t154, t155} = elem(position(p, :bb), them ||| @rook)
    rooks_lo = t154 ||| queens_lo
    rooks_hi = t155 ||| queens_hi
    {t156, t157} = elem(position(p, :bb), them ||| @bishop)
    bishops_lo = t156 ||| queens_lo
    bishops_hi = t157 ||| queens_hi
    {t162, t163} = if(us == @white, do: white_pawn_from(king), else: black_pawn_from(king))
    pawn_lo = t162
    pawn_hi = t163
    {t164, t165} = knight_from(king)
    {t166, t167} = elem(position(p, :bb), them ||| @knight)
    {t168, t169} = elem(position(p, :bb), them ||| @pawn)
    check_lo = (t164 &&& t166) ||| (pawn_lo &&& t168)
    check_hi = (t165 &&& t167) ||| (pawn_hi &&& t169)
    pinned_lo = 0
    pinned_hi = 0
    {t170, t171} = rook_open(king)
    {t172, t173} = bishop_open(king)
    snipers_lo = (t170 &&& rooks_lo) ||| (t172 &&& bishops_lo)
    snipers_hi = (t171 &&& rooks_hi) ||| (t173 &&& bishops_hi)
    {check_lo, check_hi, pinned_lo, pinned_hi} = look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
    c = context(c, king: king, pinned_lo: pinned_lo, pinned_hi: pinned_hi, checks: if((check_lo ||| check_hi) == 0, do: 0, else: if(((check_lo &&& (check_lo - 1)) ||| if(check_lo != 0, do: check_hi, else: check_hi &&& (check_hi - 1))) != 0, do: 2, else: 1)))
    {t182, t183} = if((check_lo ||| check_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: if(((check_lo &&& (check_lo - 1)) ||| if(check_lo != 0, do: check_hi, else: check_hi &&& (check_hi - 1))) != 0, do: {0, 0}, else: ({t178, t179} = between((king <<< 6) ||| lsb(check_lo, check_hi)); {t178 ||| check_lo, t179 ||| check_hi})))
    context(c, evade_lo: t182, evade_hi: t183)
  end

  defp look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi) do
    if (snipers_lo ||| snipers_hi) != 0 do
      s = lsb(snipers_lo, snipers_hi)
      {t174, t175} = between((king <<< 6) ||| s)
      on_line_lo = t174 &&& occ_lo
      on_line_hi = t175 &&& occ_hi
      {snipers_lo, snipers_hi} = pop(snipers_lo, snipers_hi)
      if (on_line_lo ||| on_line_hi) == 0 do
        check_lo = check_lo ||| bit_lo(s)
        check_hi = check_hi ||| bit_hi(s)
        look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      else
        if not (((on_line_lo &&& (on_line_lo - 1)) ||| if(on_line_lo != 0, do: on_line_hi, else: on_line_hi &&& (on_line_hi - 1))) != 0) do
          {t176, t177} = elem(position(p, :bb), us)
          pinned_lo = pinned_lo ||| (on_line_lo &&& t176)
          pinned_hi = pinned_hi ||| (on_line_hi &&& t177)
          look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
        else
          look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
        end
      end
    else
      {check_lo, check_hi, pinned_lo, pinned_hi}
    end
  end

  # Is the way free for the king on `king` to castle with its rook on `rook`?
  defp castling_open(occ_lo, occ_hi, king, rook) do
    rank = king &&& 56
    king_to = rank ||| if(rook > king, do: 6, else: 2)
    rook_to = rank ||| if(rook > king, do: 5, else: 3)
    {t184, t185} = between((king <<< 6) ||| king_to)
    {t186, t187} = between((rook <<< 6) ||| rook_to)
    way_lo = t184 ||| t186 ||| bit_lo(king_to) ||| bit_lo(rook_to)
    way_hi = t185 ||| t187 ||| bit_hi(king_to) ||| bit_hi(rook_to)
    ((way_lo &&& occ_lo &&& bnot(bit_lo(king)) &&& bnot(bit_lo(rook))) ||| (way_hi &&& occ_hi &&& bnot(bit_hi(king)) &&& bnot(bit_hi(rook)))) == 0
  end

  # And safe? attacks: what the other side attacks, the king off the board; it gives no check.
  defp castling_safe(p, king, rook, attacks_lo, attacks_hi) do
    them = bxor(position(p, :side), @white)
    rank = king &&& 56
    king_to = rank ||| if(rook > king, do: 6, else: 2)
    rook_to = rank ||| if(rook > king, do: 5, else: 3)
    {t188, t189} = between((king <<< 6) ||| king_to)
    if (((t188 ||| bit_lo(king_to)) &&& attacks_lo) ||| ((t189 ||| bit_hi(king_to)) &&& attacks_hi)) != 0 do
      false
    else
      {t190, t191} = elem(position(p, :bb), @white)   # the rook may have stood in a rook's way
      {t192, t193} = elem(position(p, :bb), @black)
      after_lo = ((t190 ||| t192) &&& bnot(bit_lo(king)) &&& bnot(bit_lo(rook))) ||| bit_lo(king_to) ||| bit_lo(rook_to)
      after_hi = ((t191 ||| t193) &&& bnot(bit_hi(king)) &&& bnot(bit_hi(rook))) ||| bit_hi(king_to) ||| bit_hi(rook_to)
      {t194, t195} = rook_from(king_to, after_lo, after_hi)
      {t196, t197} = elem(position(p, :bb), them ||| @rook)
      {t198, t199} = elem(position(p, :bb), them ||| @queen)
      ((t194 &&& (t196 ||| t198)) ||| (t195 &&& (t197 ||| t199))) == 0
    end
  end

  # The legal targets of the king of the side to move: its steps and its castlings.
  defp king_targets(p, c) do
    us = position(p, :side)
    king = context(c, :king)
    {t200, t201} = elem(position(p, :bb), @white)
    {t202, t203} = elem(position(p, :bb), @black)
    occ_lo = t200 ||| t202
    occ_hi = t201 ||| t203
    {t204, t205} = king_from(king)
    {t206, t207} = elem(position(p, :bb), us)
    targets_lo = t204 &&& bnot(t206)
    targets_hi = t205 &&& bnot(t207)
    castles_lo = 0
    castles_hi = 0
    {castles_lo, castles_hi} =
      if position(p, :castling) != 0 and context(c, :checks) == 0 do
        first = if(us == @white, do: 0, else: 2)
        last1 = first + 2
        king_targets_loop1(first, p, king, occ_lo, occ_hi, castles_lo, castles_hi, last1)
      else
        {castles_lo, castles_hi}
      end
    if (targets_lo ||| castles_lo ||| targets_hi ||| castles_hi) == 0 do
      {0, 0}
    else
      {attacks_lo, attacks_hi} = attacks_of(position(p, :bb), bxor(us, @white), occ_lo &&& bnot(bit_lo(king)), occ_hi &&& bnot(bit_hi(king)))
      targets_lo = targets_lo &&& bnot(attacks_lo)
      targets_hi = targets_hi &&& bnot(attacks_hi)
      king_targets_loop2(p, king, targets_lo, targets_hi, castles_lo, castles_hi, attacks_lo, attacks_hi)
    end
  end

  defp king_targets_loop2(p, king, targets_lo, targets_hi, castles_lo, castles_hi, attacks_lo, attacks_hi) do
    if (castles_lo ||| castles_hi) != 0 do
      rook = lsb(castles_lo, castles_hi)
      {castles_lo, castles_hi} = pop(castles_lo, castles_hi)
      if castling_safe(p, king, rook, attacks_lo, attacks_hi) do
        targets_lo = targets_lo ||| bit_lo(rook)
        targets_hi = targets_hi ||| bit_hi(rook)
        king_targets_loop2(p, king, targets_lo, targets_hi, castles_lo, castles_hi, attacks_lo, attacks_hi)
      else
        king_targets_loop2(p, king, targets_lo, targets_hi, castles_lo, castles_hi, attacks_lo, attacks_hi)
      end
    else
      {targets_lo, targets_hi}
    end
  end

  defp king_targets_loop1(i, p, king, occ_lo, occ_hi, castles_lo, castles_hi, last1) do
    if i < last1 do
      if ((position(p, :castling) >>> i) &&& 1) != 0 and castling_open(occ_lo, occ_hi, king, elem(position(p, :castling_rook), i)) do
        t208 = elem(position(p, :castling_rook), i)
        castles_lo = castles_lo ||| bit_lo(t208)
        castles_hi = castles_hi ||| bit_hi(t208)
        king_targets_loop1(i + 1, p, king, occ_lo, occ_hi, castles_lo, castles_hi, last1)
      else
        king_targets_loop1(i + 1, p, king, occ_lo, occ_hi, castles_lo, castles_hi, last1)
      end
    else
      {castles_lo, castles_hi}
    end
  end

  # The legal targets of the man on from, a man of the side to move.
  defp targets_of(p, from, c) do
    kind = elem(position(p, :board), from) &&& 7
    us = position(p, :side)
    if kind == @king do
      king_targets(p, c)
    else
      allowed_lo = context(c, :evade_lo)
      allowed_hi = context(c, :evade_hi)
      {allowed_lo, allowed_hi} =
        if ((context(c, :pinned_lo) &&& bit_lo(from)) ||| (context(c, :pinned_hi) &&& bit_hi(from))) != 0 do
          {t213, t214} = line_of((context(c, :king) <<< 6) ||| from)
          allowed_lo = allowed_lo &&& t213
          allowed_hi = allowed_hi &&& t214
          {allowed_lo, allowed_hi}
        else
          {allowed_lo, allowed_hi}
        end
      if kind == @pawn do
        white = us == @white
        {t215, t216} = elem(position(p, :bb), @white)
        {t217, t218} = elem(position(p, :bb), @black)
        empty_lo = bnot(t215 ||| t217) &&& 0xFFFFFFFF
        empty_hi = bnot(t216 ||| t218) &&& 0xFFFFFFFF
        {t221, t222} = if(white, do: (t219 = bit_lo(from); {(t219 <<< 8) &&& 0xFFFFFFFF, ((bit_hi(from) <<< 8) ||| (t219 >>> 24)) &&& 0xFFFFFFFF}), else: (t220 = bit_hi(from); {((bit_lo(from) >>> 8) ||| (t220 <<< 24)) &&& 0xFFFFFFFF, t220 >>> 8}))
        one_lo = t221 &&& empty_lo
        one_hi = t222 &&& empty_hi
        {t225, t226} = if(white, do: (t223 = one_lo &&& 0x00FF0000; {(t223 <<< 8) &&& 0xFFFFFFFF, t223 >>> 24}), else: (t224 = one_hi &&& 0x0000FF00; {(t224 <<< 24) &&& 0xFFFFFFFF, t224 >>> 8}))
        two_lo = t225 &&& empty_lo
        two_hi = t226 &&& empty_hi
        {t231, t232} = if(white, do: white_pawn_from(from), else: black_pawn_from(from))
        hits_lo = t231
        hits_hi = t232
        {t233, t234} = elem(position(p, :bb), bxor(us, @white))
        targets_lo = (one_lo ||| two_lo ||| (hits_lo &&& t233)) &&& allowed_lo
        targets_hi = (one_hi ||| two_hi ||| (hits_hi &&& t234)) &&& allowed_hi
        {targets_lo, targets_hi} =
          if position(p, :en_passant) != @no_square and ((hits_lo &&& bit_lo(position(p, :en_passant))) ||| (hits_hi &&& bit_hi(position(p, :en_passant)))) != 0 and en_passant_legal(p, from, position(p, :en_passant)) do
            targets_lo = targets_lo ||| bit_lo(position(p, :en_passant))
            targets_hi = targets_hi ||| bit_hi(position(p, :en_passant))
            {targets_lo, targets_hi}
          else
            {targets_lo, targets_hi}
          end
        {targets_lo, targets_hi}
      else
        {t235, t236} = elem(position(p, :bb), us)
        allowed_lo = allowed_lo &&& bnot(t235)
        allowed_hi = allowed_hi &&& bnot(t236)
        if kind == @knight do
          {t237, t238} = knight_from(from)
          {t237 &&& allowed_lo, t238 &&& allowed_hi}
        else
          if kind == @bishop do
            {t239, t240} = elem(position(p, :bb), @white)
            {t241, t242} = elem(position(p, :bb), @black)
            {t243, t244} = bishop_from(from, t239 ||| t241, t240 ||| t242)
            {t243 &&& allowed_lo, t244 &&& allowed_hi}
          else
            if kind == @rook do
              {t245, t246} = elem(position(p, :bb), @white)
              {t247, t248} = elem(position(p, :bb), @black)
              {t249, t250} = rook_from(from, t245 ||| t247, t246 ||| t248)
              {t249 &&& allowed_lo, t250 &&& allowed_hi}
            else
              {t251, t252} = elem(position(p, :bb), @white)
              {t253, t254} = elem(position(p, :bb), @black)
              {t255, t256} = rook_from(from, t251 ||| t253, t252 ||| t254)
              {t257, t258} = elem(position(p, :bb), @white)
              {t259, t260} = elem(position(p, :bb), @black)
              {t261, t262} = bishop_from(from, t257 ||| t259, t258 ||| t260)
              {(t255 ||| t261) &&& allowed_lo, (t256 ||| t262) &&& allowed_hi}
            end
          end
        end
      end
    end
  end

  # The flags of the move from -> to of a man of this kind.
  defp flags_of(p, kind, from, to) do
    if kind == @pawn do
      if to == position(p, :en_passant) do
        @flag_en_passant
      else
        if to == from + 16 or from == to + 16 do
          @flag_double
        else
          if(to < 8 or to > 55, do: @flag_promotion, else: 0)
        end
      end
    else
      if kind == @king and ({t263, t264} = elem(position(p, :bb), position(p, :side)); ((t263 &&& bit_lo(to)) ||| (t264 &&& bit_hi(to))) != 0) do
        @flag_castle
      else
        0
      end
    end
  end

  # The pawns of the side to move that no move is left to, pins and checks aside.
  defp stuck_pawns(p) do
    if position(p, :en_passant) != @no_square do
      {0, 0}
    else
      {t265, t266} = elem(position(p, :bb), @white)
      {t267, t268} = elem(position(p, :bb), @black)
      empty_lo = bnot(t265 ||| t267) &&& 0xFFFFFFFF
      empty_hi = bnot(t266 ||| t268) &&& 0xFFFFFFFF
      {enemies_lo, enemies_hi} = elem(position(p, :bb), bxor(position(p, :side), @white))
      {t271, t272} = if(position(p, :side) == @white, do: (t8_lo = ((enemies_lo >>> 8) ||| (enemies_hi <<< 24)) &&& 0xFFFFFFFF; t8_hi = enemies_hi >>> 8; {((empty_lo >>> 8) ||| (empty_hi <<< 24) ||| ((t8_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t8_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF, (empty_hi >>> 8) ||| ((t8_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t8_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t9_lo = (enemies_lo <<< 8) &&& 0xFFFFFFFF; t9_hi = ((enemies_hi <<< 8) ||| (enemies_lo >>> 24)) &&& 0xFFFFFFFF; {((empty_lo <<< 8) ||| ((t9_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t9_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF, ((empty_hi <<< 8) ||| (empty_lo >>> 24) ||| ((t9_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t9_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF}))
      free_lo = t271
      free_hi = t272
      {t273, t274} = elem(position(p, :bb), position(p, :side) ||| @pawn)
      {t273 &&& bnot(free_lo), t274 &&& bnot(free_hi)}
    end
  end

  # The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
  # The legal moves, by the square moved from, then by the square moved to (a promotion once).
  defp moves(p) do
    {own_lo, own_hi} = elem(position(p, :bb), position(p, :side))
    Enum.reverse(moves_of(p, look(p), own_lo, own_hi, []))
  end

  defp moves_of(_, _, 0, 0, list), do: list

  defp moves_of(p, c, own_lo, own_hi, list) do
    from = lsb(own_lo, own_hi)
    {targets_lo, targets_hi} = targets_of(p, from, c)
    {own_lo, own_hi} = pop(own_lo, own_hi)
    moves_of(p, c, own_lo, own_hi, moves_to(p, elem(position(p, :board), from) &&& 7, from, targets_lo, targets_hi, list))
  end

  defp moves_to(_, _, _, 0, 0, list), do: list

  defp moves_to(p, kind, from, targets_lo, targets_hi, list) do
    to = lsb(targets_lo, targets_hi)
    {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
    moves_to(p, kind, from, targets_lo, targets_hi, [from ||| to <<< 6 ||| flags_of(p, kind, from, to) <<< 12 | list])
  end

  # How many legal moves there are, each promotion counted.
  defp count_moves(p) do
    c = look(p)
    n = 0
    {own_lo, own_hi} = elem(position(p, :bb), position(p, :side))
    {t277, t278} = elem(position(p, :bb), position(p, :side) ||| @pawn)
    pawns_lo = t277 &&& bnot(context(c, :pinned_lo))
    pawns_hi = t278 &&& bnot(context(c, :pinned_hi))
    {n, own_lo, own_hi} =
      if position(p, :en_passant) == @no_square do
        white = position(p, :side) == @white
        {t279, t280} = elem(position(p, :bb), @white)
        {t281, t282} = elem(position(p, :bb), @black)
        empty_lo = bnot(t279 ||| t281) &&& 0xFFFFFFFF
        empty_hi = bnot(t280 ||| t282) &&& 0xFFFFFFFF
        {enemies_lo, enemies_hi} = elem(position(p, :bb), bxor(position(p, :side), @white))
        last_lo = if(white, do: 0, else: 0x000000FF)
        last_hi = if(white, do: 0xFF000000, else: 0)
        {t285, t286} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
        one_lo = t285 &&& empty_lo
        one_hi = t286 &&& empty_hi
        {t289, t290} = if(white, do: (t287 = one_lo &&& 0x00FF0000; {(t287 <<< 8) &&& 0xFFFFFFFF, t287 >>> 24}), else: (t288 = one_hi &&& 0x0000FF00; {(t288 <<< 24) &&& 0xFFFFFFFF, t288 >>> 8}))
        two_lo = t289 &&& empty_lo &&& context(c, :evade_lo)
        two_hi = t290 &&& empty_hi &&& context(c, :evade_hi)
        {t291, t292} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
        up_lo = t291
        up_hi = t292
        left_lo = (up_lo >>> 1) &&& 0x7F7F7F7F &&& enemies_lo &&& context(c, :evade_lo)
        left_hi = (up_hi >>> 1) &&& 0x7F7F7F7F &&& enemies_hi &&& context(c, :evade_hi)
        right_lo = (up_lo <<< 1) &&& 0xFEFEFEFE &&& enemies_lo &&& context(c, :evade_lo)
        right_hi = (up_hi <<< 1) &&& 0xFEFEFEFE &&& enemies_hi &&& context(c, :evade_hi)
        one_lo = one_lo &&& context(c, :evade_lo)
        one_hi = one_hi &&& context(c, :evade_hi)
        n = count(one_lo, one_hi) + count(two_lo, two_hi) + count(left_lo, left_hi) + count(right_lo, right_hi)
        n =
          if (((one_lo ||| left_lo ||| right_lo) &&& last_lo) ||| ((one_hi ||| left_hi ||| right_hi) &&& last_hi)) != 0 do
            n + 3 * (count(one_lo &&& last_lo, one_hi &&& last_hi) + count(left_lo &&& last_lo, left_hi &&& last_hi) + count(right_lo &&& last_lo, right_hi &&& last_hi))
          else
            n
          end
        own_lo = own_lo &&& bnot(pawns_lo)
        own_hi = own_hi &&& bnot(pawns_hi)
        {n, own_lo, own_hi}
      else
        {n, own_lo, own_hi}
      end
    count_moves_loop1(p, c, n, own_lo, own_hi)
  end

  defp count_moves_loop1(p, c, n, own_lo, own_hi) do
    if (own_lo ||| own_hi) != 0 do
      from = lsb(own_lo, own_hi)
      {targets_lo, targets_hi} = targets_of(p, from, c)
      {own_lo, own_hi} = pop(own_lo, own_hi)
      n = n + count(targets_lo, targets_hi)
      if (elem(position(p, :board), from) &&& 7) == @pawn do
        n = n + 3 * count(targets_lo &&& 0x000000FF, targets_hi &&& 0xFF000000)
        count_moves_loop1(p, c, n, own_lo, own_hi)
      else
        count_moves_loop1(p, c, n, own_lo, own_hi)
      end
    else
      n
    end
  end

  # How the side to move stands: PLAYING while it has a legal move.
  @playing 0
  @stalemated 1
  @mated 2
  defp standing(p) do
    c = look(p)
    us = position(p, :side)
    {own_lo, own_hi} = elem(position(p, :bb), us)
    {t297, t298} = elem(position(p, :bb), @white)
    {t299, t300} = elem(position(p, :bb), @black)
    occ_lo = t297 ||| t299
    occ_hi = t298 ||| t300
    if context(c, :checks) == 0 do
      free_lo = bnot(context(c, :pinned_lo)) &&& 0xFFFFFFFF
      free_hi = bnot(context(c, :pinned_hi)) &&& 0xFFFFFFFF
      {t301, t302} = elem(position(p, :bb), us ||| @pawn)
      pawns_lo = t301 &&& free_lo
      pawns_hi = t302 &&& free_hi
      {t303, t304} = if(us == @white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
      if ((t303 &&& bnot(occ_lo)) ||| (t304 &&& bnot(occ_hi))) != 0 do
        @playing
      else
        {t305, t306} = elem(position(p, :bb), us ||| @knight)
        w_lo = t305 &&& free_lo
        w_hi = t306 &&& free_hi
        standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
      end
    else
      standing_next1(p, c, own_lo, own_hi)
    end
  end

  defp standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t307, t308} = knight_from(lsb(w_lo, w_hi))
      if ((t307 &&& bnot(own_lo)) ||| (t308 &&& bnot(own_hi))) != 0 do
        @playing
      else
        if w_lo != 0 do
          w_lo = w_lo &&& (w_lo - 1)
          standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
        else
          w_hi = w_hi &&& (w_hi - 1)
          standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
        end
      end
    else
      standing_next3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi)
    end
  end

  defp standing_next3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi) do
    {t309, t310} = elem(position(p, :bb), us ||| @bishop)
    {t311, t312} = elem(position(p, :bb), us ||| @queen)
    w_lo = (t309 ||| t311) &&& free_lo
    w_hi = (t310 ||| t312) &&& free_hi
    standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
  end

  defp standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t313, t314} = bishop_from(lsb(w_lo, w_hi), occ_lo, occ_hi)
      if ((t313 &&& bnot(own_lo)) ||| (t314 &&& bnot(own_hi))) != 0 do
        @playing
      else
        if w_lo != 0 do
          w_lo = w_lo &&& (w_lo - 1)
          standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
        else
          w_hi = w_hi &&& (w_hi - 1)
          standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
        end
      end
    else
      standing_next4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi)
    end
  end

  defp standing_next4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi) do
    {t315, t316} = elem(position(p, :bb), us ||| @rook)
    {t317, t318} = elem(position(p, :bb), us ||| @queen)
    w_lo = (t315 ||| t317) &&& free_lo
    w_hi = (t316 ||| t318) &&& free_hi
    standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi)
  end

  defp standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t319, t320} = rook_from(lsb(w_lo, w_hi), occ_lo, occ_hi)
      if ((t319 &&& bnot(own_lo)) ||| (t320 &&& bnot(own_hi))) != 0 do
        @playing
      else
        if w_lo != 0 do
          w_lo = w_lo &&& (w_lo - 1)
          standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi)
        else
          w_hi = w_hi &&& (w_hi - 1)
          standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi)
        end
      end
    else
      standing_next1(p, c, own_lo, own_hi)
    end
  end

  defp standing_next1(p, c, own_lo, own_hi) do
    {t321, t322} = king_targets(p, c)
    if (t321 ||| t322) != 0 do
      @playing
    else
      if context(c, :checks) == 2 and position(p, :en_passant) == @no_square do
        @mated
      else
        {t323, t324} = stuck_pawns(p)
        rest_lo = own_lo &&& bnot(t323) &&& bnot(bit_lo(context(c, :king)))
        rest_hi = own_hi &&& bnot(t324) &&& bnot(bit_hi(context(c, :king)))
        standing_loop1(p, c, rest_lo, rest_hi)
      end
    end
  end

  defp standing_loop1(p, c, rest_lo, rest_hi) do
    if (rest_lo ||| rest_hi) != 0 do
      {t325, t326} = targets_of(p, lsb(rest_lo, rest_hi), c)
      if (t325 ||| t326) != 0 do
        @playing
      else
        if rest_lo != 0 do
          rest_lo = rest_lo &&& (rest_lo - 1)
          standing_loop1(p, c, rest_lo, rest_hi)
        else
          rest_hi = rest_hi &&& (rest_hi - 1)
          standing_loop1(p, c, rest_lo, rest_hi)
        end
      end
    else
      standing_next2(c)
    end
  end

  defp standing_next2(c) do
    if(context(c, :checks) > 0, do: @mated, else: @stalemated)
  end

  # ==== 6. Moves made and taken back ====

  # Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
  # unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
  defp make(p, move, promotion) do
    from = move &&& 63
    to = (move >>> 6) &&& 63
    flags = move >>> 12
    us = position(p, :side)
    them = bxor(us, @white)
    man = elem(position(p, :board), from)
    castling = position(p, :castling)
    halfmove = position(p, :halfmove)
    f_lo = bit_lo(from)
    f_hi = bit_hi(from)
    t_lo = bit_lo(to)
    t_hi = bit_hi(to)
    p =
      if (flags &&& @flag_castle) != 0 do
        rook = us ||| @rook
        rank = from &&& 56
        king_to = rank ||| if(to > from, do: 6, else: 2)
        rook_to = rank ||| if(to > from, do: 5, else: 3)
        {t327, t328} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {bxor(t327, bxor(f_lo, bit_lo(king_to))), bxor(t328, bxor(f_hi, bit_hi(king_to)))}))
        {t329, t330} = elem(position(p, :bb), rook)
        p = position(p, bb: put_elem(position(p, :bb), rook, {bxor(t329, bxor(t_lo, bit_lo(rook_to))), bxor(t330, bxor(t_hi, bit_hi(rook_to)))}))
        {t331, t332} = elem(position(p, :bb), us)
        p = position(p, bb: put_elem(position(p, :bb), us, {bxor(t331, bxor(bxor(bxor(f_lo, t_lo), bit_lo(king_to)), bit_lo(rook_to))), bxor(t332, bxor(bxor(bxor(f_hi, t_hi), bit_hi(king_to)), bit_hi(rook_to)))}))
        p = position(p, board: put_elem(position(p, :board), from, 0))
        p = position(p, board: put_elem(position(p, :board), to, 0))
        p = position(p, board: put_elem(position(p, :board), king_to, man))
        p = position(p, board: put_elem(position(p, :board), rook_to, rook))
        position(p, halfmove: halfmove + 1)
      else
        captured = elem(position(p, :board), to)
        p =
          if captured != 0 do
            {t333, t334} = elem(position(p, :bb), captured)
            p = position(p, bb: put_elem(position(p, :bb), captured, {bxor(t333, t_lo), bxor(t334, t_hi)}))
            {t335, t336} = elem(position(p, :bb), them)
            position(p, bb: put_elem(position(p, :bb), them, {bxor(t335, t_lo), bxor(t336, t_hi)}))
          else
            if (flags &&& @flag_en_passant) != 0 do
              {t337, t338} = elem(position(p, :bb), them ||| @pawn)
              t339 = bxor(to, 8)
              p = position(p, bb: put_elem(position(p, :bb), them ||| @pawn, {bxor(t337, bit_lo(t339)), bxor(t338, bit_hi(t339))}))
              {t340, t341} = elem(position(p, :bb), them)
              t342 = bxor(to, 8)
              p = position(p, bb: put_elem(position(p, :bb), them, {bxor(t340, bit_lo(t342)), bxor(t341, bit_hi(t342))}))
              position(p, board: put_elem(position(p, :board), bxor(to, 8), 0))
            else
              p
            end
          end
        now = if((flags &&& @flag_promotion) != 0, do: us ||| promotion, else: man)
        {t343, t344} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {bxor(t343, f_lo), bxor(t344, f_hi)}))
        {t345, t346} = elem(position(p, :bb), now)
        p = position(p, bb: put_elem(position(p, :bb), now, {bxor(t345, t_lo), bxor(t346, t_hi)}))
        {t347, t348} = elem(position(p, :bb), us)
        p = position(p, bb: put_elem(position(p, :bb), us, {bxor(t347, f_lo ||| t_lo), bxor(t348, f_hi ||| t_hi)}))
        p = position(p, board: put_elem(position(p, :board), from, 0))
        p = position(p, board: put_elem(position(p, :board), to, now))
        position(p, halfmove: if(captured != 0 or (man &&& 7) == @pawn, do: 0, else: halfmove + 1))
      end
    p =
      if castling != 0 do
        position(p, castling: castling &&& bnot(elem(position(p, :rights_at), from) ||| elem(position(p, :rights_at), to)))
      else
        p
      end
    p = position(p, side: them, en_passant: @no_square)
    if (flags &&& @flag_double) != 0 and can_capture_en_passant(p, (from + to) >>> 1) do
      position(p, en_passant: (from + to) >>> 1)
    else
      p
    end
  end

  # The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
  # The number of lines of `depth` legal moves.
  defp lines_from(_, 0), do: 1
  defp lines_from(p, 1), do: count_moves(p)

  defp lines_from(p, depth) do
    Enum.reduce(moves(p), 0, fn move, n ->
      if (move >>> 12 &&& @flag_promotion) == 0,
        do: n + lines_from(make(p, move, 0), depth - 1),
        else: Enum.reduce([@queen, @rook, @bishop, @knight], n, &(&2 + lines_from(make(p, move, &1), depth - 1)))
    end)
  end

  # ==== 7. The code of a position, and sets of positions ====

  # The exact code of a position, four words: three bit planes of the kinds and one of the white men.
  # The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
  # and with Black to move the last word is turned over. Equal codes are equal positions.
  @words 4
  # The exact code of a position, four words of 64 bits: three bit planes of the kinds and one of the white men.
  # The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
  # and with Black to move the last word is turned over. Equal codes are equal positions.
  defp code_of(p) do
    {_, {a1, a2}, {b1, b2}, {c1, c2}, {d1, d2}, {e1, e2}, {f1, f2}, _, {w1, w2}, {g1, g2}, {h1, h2}, {i1, i2}, {j1, j2}, {k1, k2}, {l1, l2}, _} =
      position(p, :bb)

    {queens_lo, queens_hi} = {c1 ||| i1, c2 ||| i2}
    {rooks_lo, rooks_hi} = {e1 ||| k1, e2 ||| k2}
    {bishops_lo, bishops_hi} = {f1 ||| l1, f2 ||| l2}
    {middle_lo, middle_hi} = {b1 ||| h1 ||| queens_lo ||| bishops_lo, b2 ||| h2 ||| queens_hi ||| bishops_hi}

    {middle_lo, middle_hi} =
      if position(p, :castling) == 0, do: {middle_lo, middle_hi}, else: castling_rooks(p, 0, middle_lo, middle_hi)

    passant = position(p, :en_passant)
    {w1, w2} = if passant < 0, do: {w1, w2}, else: {w1 ||| bit_lo(passant), w2 ||| bit_hi(passant)}
    {w1, w2} = if position(p, :side) == @white, do: {w1, w2}, else: {bxor(w1, 0xFFFFFFFF), bxor(w2, 0xFFFFFFFF)}

    <<a1 ||| g1 ||| queens_lo ||| rooks_lo::32, a2 ||| g2 ||| queens_hi ||| rooks_hi::32, middle_lo::32, middle_hi::32,
      d1 ||| j1 ||| rooks_lo ||| bishops_lo::32, d2 ||| j2 ||| rooks_hi ||| bishops_hi::32, w1::32, w2::32>>
  end

  defp castling_rooks(_, 4, lo, hi), do: {lo, hi}

  defp castling_rooks(p, i, lo, hi) do
    if (position(p, :castling) >>> i &&& 1) == 0 do
      castling_rooks(p, i + 1, lo, hi)
    else
      sq = elem(position(p, :castling_rook), i)
      castling_rooks(p, i + 1, lo ||| bit_lo(sq), hi ||| bit_hi(sq))
    end
  end

  # A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
  # a new generation. A slot is generation << 16 | tag and the four words of the code.
  Record.defrecordp(:position_set, tags: %{})

  defp set_clear(_), do: position_set()

  # The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
  # The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
  defp set_put(s, code, tag) do
    tags = position_set(s, :tags)

    case tags do
      %{^code => before} -> {before, s}
      _ -> {-1, position_set(s, tags: Map.put(tags, code, tag))}
    end
  end

  # A new tag for a code of the set.
  defp set_tag(s, code, tag), do: position_set(s, tags: Map.put(position_set(s, :tags), code, tag))

  # ==== 8. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  @ask_white 1
  @ask_black 2

  # The material test: has the mater of `flagged` too little material to mate at all?
  defp material_test(p, flagged) do
    mater = bxor(flagged, @white)
    {t349, t350} = elem(position(p, :bb), mater ||| @rook)
    {t351, t352} = elem(position(p, :bb), mater ||| @queen)
    if (t349 ||| t351 ||| t350 ||| t352) != 0 do
      false
    else
      {knights_lo, knights_hi} = elem(position(p, :bb), mater ||| @knight)
      {bishops_lo, bishops_hi} = elem(position(p, :bb), mater ||| @bishop)
      if (knights_lo ||| bishops_lo ||| knights_hi ||| bishops_hi) == 0 do
        {t357, t358} = elem(position(p, :bb), mater ||| @pawn)
        (t357 ||| t358) == 0
      else
        {t359, t360} = elem(position(p, :bb), @white ||| @pawn)
        {t361, t362} = elem(position(p, :bb), @black ||| @pawn)
        if (t359 ||| t361 ||| t360 ||| t362) != 0 do
          false
        else
          {own_knights_lo, own_knights_hi} = elem(position(p, :bb), flagged ||| @knight)
          {own_bishops_lo, own_bishops_hi} = elem(position(p, :bb), flagged ||| @bishop)
          if (knights_lo ||| knights_hi) != 0 do
            (bishops_lo ||| bishops_hi) == 0 and not (((knights_lo &&& (knights_lo - 1)) ||| if(knights_lo != 0, do: knights_hi, else: knights_hi &&& (knights_hi - 1))) != 0) and ({t367, t368} = elem(position(p, :bb), flagged ||| @rook); (own_knights_lo ||| own_bishops_lo ||| t367 ||| own_knights_hi ||| own_bishops_hi ||| t368) == 0)
          else
            dark = ((bishops_lo &&& 0xAA55AA55) ||| (bishops_hi &&& 0xAA55AA55)) != 0
            light = ((bishops_lo &&& 0x55AA55AA) ||| (bishops_hi &&& 0x55AA55AA)) != 0
            if dark and light do
              false
            else
              (own_knights_lo ||| (own_bishops_lo &&& if(dark, do: 0x55AA55AA, else: 0xAA55AA55)) ||| own_knights_hi ||| (own_bishops_hi &&& if(dark, do: 0x55AA55AA, else: 0xAA55AA55))) == 0
            end
          end
        end
      end
    end
  end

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
    t373 = ((dark_lo &&& (dark_lo - 1)) ||| if(dark_lo != 0, do: dark_hi, else: dark_hi &&& (dark_hi - 1))) != 0
    t374 = ((light_lo &&& (light_lo - 1)) ||| if(light_lo != 0, do: light_hi, else: light_hi &&& (light_hi - 1))) != 0
    {if(t373, do: 0x55AA55AA, else: 0) ||| if(t374, do: 0xAA55AA55, else: 0), if(t373, do: 0x55AA55AA, else: 0) ||| if(t374, do: 0xAA55AA55, else: 0)}
  end

  defp take_census(b, c) do
    {t375, t376} = elem(b, @white ||| @pawn)
    c = census(c, wp_lo: t375, wp_hi: t376)
    {t377, t378} = elem(b, @black ||| @pawn)
    c = census(c, bp_lo: t377, bp_hi: t378)
    {t379, t380} = elem(b, @white ||| @king)
    c = census(c, wk_lo: t379, wk_hi: t380)
    {t381, t382} = elem(b, @black ||| @king)
    c = census(c, bk_lo: t381, bk_hi: t382)
    {t383, t384} = elem(b, @white ||| @bishop)
    c = census(c, wb_lo: t383, wb_hi: t384)
    {t385, t386} = elem(b, @black ||| @bishop)
    c = census(c, bb_lo: t385, bb_hi: t386)
    {t387, t388} = twin_squares(census(c, :wb_lo), census(c, :wb_hi))
    c = census(c, w_twin_lo: t387, w_twin_hi: t388)
    {t389, t390} = twin_squares(census(c, :bb_lo), census(c, :bb_hi))
    census(c, b_twin_lo: t389, b_twin_hi: t390)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  defp net_catches(hits_lo, hits_hi, king_lo, king_hi, bishops_lo, bishops_hi, cone_lo, cone_hi, mater_lo, mater_hi, boxed_lo, boxed_hi, twins_lo, twins_hi) do
    {t391, t392} = zone(mater_lo, mater_hi)
    free_lo = bnot(cone_lo ||| boxed_lo ||| t391 ||| hits_lo) &&& 0xFFFFFFFF
    free_hi = bnot(cone_hi ||| boxed_hi ||| t392 ||| hits_hi) &&& 0xFFFFFFFF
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
        t10_lo = ((reach(s, :b_bish_lo) <<< 8) ||| (reach(s, :b_bish_lo) >>> 8) ||| (reach(s, :b_bish_hi) <<< 24)) &&& 0xFFFFFFFF
        t10_hi = ((reach(s, :b_bish_hi) <<< 8) ||| (reach(s, :b_bish_lo) >>> 24) ||| (reach(s, :b_bish_hi) >>> 8)) &&& 0xFFFFFFFF
        t11_lo = ((reach(s, :b_cone_lo) >>> 8) ||| (reach(s, :b_cone_hi) <<< 24)) &&& 0xFFFFFFFF
        t11_hi = reach(s, :b_cone_hi) >>> 8
        hits_lo = ((t10_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t10_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t11_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t11_lo >>> 1) &&& 0x7F7F7F7F)
        hits_hi = ((t10_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t10_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t11_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t11_hi >>> 1) &&& 0x7F7F7F7F)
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
        t12_lo = ((reach(s, :w_bish_lo) <<< 8) ||| (reach(s, :w_bish_lo) >>> 8) ||| (reach(s, :w_bish_hi) <<< 24)) &&& 0xFFFFFFFF
        t12_hi = ((reach(s, :w_bish_hi) <<< 8) ||| (reach(s, :w_bish_lo) >>> 24) ||| (reach(s, :w_bish_hi) >>> 8)) &&& 0xFFFFFFFF
        t13_lo = (reach(s, :w_cone_lo) <<< 8) &&& 0xFFFFFFFF
        t13_hi = ((reach(s, :w_cone_hi) <<< 8) ||| (reach(s, :w_cone_lo) >>> 24)) &&& 0xFFFFFFFF
        hits_lo = ((t12_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t12_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t13_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t13_lo >>> 1) &&& 0x7F7F7F7F)
        hits_hi = ((t12_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t12_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t13_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t13_hi >>> 1) &&& 0x7F7F7F7F)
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
    {t394, t395} = fill_north(wp_lo, wp_hi, bnot(bp_lo &&& bnot(census(c, :wk_lo))) &&& 0xFFFFFFFF, bnot(bp_hi &&& bnot(census(c, :wk_hi))) &&& 0xFFFFFFFF)
    t14_lo = t394
    t14_hi = t395
    {t396, t397} = fill_south(bp_lo, bp_hi, bnot(wp_lo &&& bnot(census(c, :bk_lo))) &&& 0xFFFFFFFF, bnot(wp_hi &&& bnot(census(c, :bk_hi))) &&& 0xFFFFFFFF)
    t15_lo = t396
    t15_hi = t397
    t398 = ((t14_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t14_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t15_lo &&& 0x000000FF) ||| ((t398 <<< 8) &&& t15_lo) ||| (t14_hi &&& 0xFF000000) ||| ((((((t14_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t14_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t398 >>> 24)) &&& t15_hi)) != 0 do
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
      t413 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
      if ((b_cone_lo &&& 0x000000FF) ||| ((t413 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t413 >>> 24)) &&& b_cone_hi)) != 0 do
        {false, out}
      else
        if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
          open_lo = bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF
          open_hi = bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF
          {t414, t415} = fill_bishops(w_bish_lo, w_bish_hi, open_lo, open_hi)
          w_bish_lo = t414
          w_bish_hi = t415
          {t416, t417} = fill_bishops(b_bish_lo, b_bish_hi, open_lo, open_hi)
          b_bish_lo = t416
          b_bish_hi = t417
          # a bishop meets a pawn's path
          t20_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t20_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
          t21_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t21_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
          if (((((t20_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t20_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t21_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t21_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t20_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t20_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t21_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t21_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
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
      t399 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t399 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t399 >>> 8)
      t400 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t400 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t400 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        {w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi}
      else
        w_lo = w_king_lo
        w_hi = w_king_hi
        b_lo = b_king_lo
        b_hi = b_king_hi
        t16_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t16_hi = bf_hi >>> 8
        w_open_lo = bnot(wf_lo ||| ((t16_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t16_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        w_open_hi = bnot(wf_hi ||| ((t16_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t16_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        t17_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t17_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
        b_open_lo = bnot(bf_lo ||| ((t17_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t17_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        b_open_hi = bnot(bf_hi ||| ((t17_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t17_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
        {t401, t402} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
        w_lo = t401
        w_hi = t402
        {t403, t404} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
        b_lo = t403
        b_hi = t404
        t18_lo = b_take_lo ||| b_lo
        t18_hi = b_take_hi ||| b_hi
        {t405, t406} = fill_south(t18_lo &&& bnot(b_wall_lo), t18_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
        bt_lo = (t18_lo ||| (t405 >>> 8) ||| (t406 <<< 24)) &&& 0xFFFFFFFF
        bt_hi = t18_hi ||| (t406 >>> 8)
        t19_lo = w_take_lo ||| w_lo
        t19_hi = w_take_hi ||| w_hi
        {t407, t408} = fill_north(t19_lo &&& bnot(w_wall_lo), t19_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
        wt_lo = (t19_lo ||| (t407 <<< 8)) &&& 0xFFFFFFFF
        wt_hi = (t19_hi ||| (t408 <<< 8) ||| (t407 >>> 24)) &&& 0xFFFFFFFF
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
      {t613, s} = lock_level(c)
      if not t613, do: 0, else: ask &&& bnot(net_leaks_to(c, s, ask))
    end
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  defp lock_board(b, ask) do
    {t418, t419} = elem(b, @white ||| @knight)
    {t420, t421} = elem(b, @white ||| @rook)
    {t422, t423} = elem(b, @white ||| @queen)
    {t424, t425} = elem(b, @black ||| @knight)
    {t426, t427} = elem(b, @black ||| @rook)
    {t428, t429} = elem(b, @black ||| @queen)
    pieces_lo = t418 ||| t420 ||| t422 ||| t424 ||| t426 ||| t428
    pieces_hi = t419 ||| t421 ||| t423 ||| t425 ||| t427 ||| t429
    if (pieces_lo ||| pieces_hi) != 0 do
      0
    else
      c = census()
      c = take_census(b, c)
      lock_census(c, ask)
    end
  end

  defp lock_test(p, ask) do
    if(position(p, :en_passant) != @no_square, do: 0, else: lock_board(position(p, :bb), ask))
  end

  # Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
  # detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
  @test_material 1
  @test_lock 2
  @test_both 3

  # Of the sides in ask, those the static tests in `tests` prove.
  defp static_tests(p, ask, tests) do
    proven = 0
    proven =
      if (tests &&& @test_material) != 0 do
        proven = if (ask &&& @ask_white) != 0 and material_test(p, @white), do: proven ||| @ask_white, else: proven
        if (ask &&& @ask_black) != 0 and material_test(p, @black), do: proven ||| @ask_black, else: proven
      else
        proven
      end
    proven =
      if (tests &&& @test_lock) != 0 and (ask &&& bnot(proven)) != 0 do
        proven ||| lock_test(p, ask &&& bnot(proven))
      else
        proven
      end
    proven
  end

  # ==== 11. The searches ====

  # The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  # to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  # met before, and where the static tests prove the side.
  @domino_plies 3
  @domino_moves 10

  # What a proof rests on, or why there is none.
  @material 0
  @lock 1
  @domino 2
  @mate 6
  @horizon 7
  @budget 8
  @nothing 9
  @reason_names {"material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""}

  # The memory of the searches; one is enough for any number of them, one after another.
  Record.defrecordp(:search, position: nil, code: {nil}, seen: nil, flagged: 0, budget: 0, failure: 0, budgets: Tuple.duplicate(0, 2), failures: Tuple.duplicate(0, 2), dead: 0, moves: 0)

  # The static tests that a move can change, asked after it while no en passant square stands.
  defp tests_after(p, checked, kind, to, flags) do
    capture = (elem(position(p, :board), to) != 0 and (flags &&& @flag_castle) == 0) or (flags &&& @flag_en_passant) != 0
    tests = if(capture or (flags &&& @flag_promotion) != 0, do: @test_material, else: 0)
    tests =
      if capture or kind == @pawn or position(p, :en_passant) != @no_square or checked do
        tests ||| @test_lock
      else
        tests
      end
    tests
  end

  defp fails(s, why) do
    s = search(s, failure: why)
    {false, s}
  end

  defp domino(s, depth, tests) do
    s = search(s, code: put_elem(search(s, :code), 0, code_of(search(s, :position))))
    {t614, t615} = set_put(search(s, :seen), elem(search(s, :code), 0), 0)
    s = search(s, seen: t615)
    if t614 >= 0 do
      {true, s}   # met before: looked at there
    else
      if tests != 0 and static_tests(search(s, :position), if(search(s, :flagged) == @white, do: @ask_white, else: @ask_black), tests) != 0 do
        {true, s}
      else
        if depth == 0 do
          stands = standing(search(s, :position))
          if stands == @playing do
            fails(s, @horizon)
          else
            {s, t601} =
              if stands == @mated and position(search(s, :position), :side) == search(s, :flagged) do
                {t617, s} = fails(s, @mate)
                t601 = t617
                {s, t601}
              else
                t601 = true
                {s, t601}
              end
            {t601, s}
          end
        else
          c = look(search(s, :position))
          checked = context(c, :checks) > 0 and (t24 = search(s, :position); {t442, t443} = if(position(t24, :side) == @white, do: ({t438, t439} = elem(position(t24, :bb), position(t24, :side) ||| @king); t25_lo = (t438 <<< 8) &&& 0xFFFFFFFF; t25_hi = ((t439 <<< 8) ||| (t438 >>> 24)) &&& 0xFFFFFFFF; {((t25_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t25_lo >>> 1) &&& 0x7F7F7F7F), ((t25_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t25_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t440, t441} = elem(position(t24, :bb), position(t24, :side) ||| @king); t26_lo = ((t440 >>> 8) ||| (t441 <<< 24)) &&& 0xFFFFFFFF; t26_hi = t441 >>> 8; {((t26_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t26_lo >>> 1) &&& 0x7F7F7F7F), ((t26_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t26_hi >>> 1) &&& 0x7F7F7F7F)})); {t444, t445} = elem(position(t24, :bb), bxor(position(t24, :side), @white) ||| @pawn); ((t442 &&& t444) ||| (t443 &&& t445)) != 0)
          any = false
          {t446, t447} = elem(position(search(s, :position), :bb), position(search(s, :position), :side))
          {t448, t449} = stuck_pawns(search(s, :position))
          own_lo = t446 &&& bnot(t448)
          own_hi = t447 &&& bnot(t449)
          domino_loop1(s, depth, c, checked, any, own_lo, own_hi)
        end
      end
    end
  end

  defp domino_loop1(s, depth, c, checked, any, own_lo, own_hi) do
    if (own_lo ||| own_hi) != 0 do
      from = lsb(own_lo, own_hi)
      kind = elem(position(search(s, :position), :board), from) &&& 7
      {targets_lo, targets_hi} = targets_of(search(s, :position), from, c)
      {own_lo, own_hi} = pop(own_lo, own_hi)
      any = if (targets_lo ||| targets_hi) != 0, do: true, else: any
      domino_loop2(s, depth, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi)
    else
      domino_next1(s, c, any)
    end
  end

  defp domino_loop2(s, depth, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      flags = flags_of(search(s, :position), kind, from, to)
      choices = if((flags &&& @flag_promotion) != 0, do: 4, else: 1)
      next = tests_after(search(s, :position), checked, kind, to, flags)
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      domino_loop3(0, s, depth, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi, to, flags, choices, next)
    else
      domino_loop1(s, depth, c, checked, any, own_lo, own_hi)
    end
  end

  defp domino_loop3(i, s, depth, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi, to, flags, choices, next) do
    if i < choices do
      if search(s, :budget) <= 0 do
        fails(s, @budget)
      else
        s = search(s, budget: search(s, :budget) - 1)
        undo = search(s, :position)
        t620 = make(search(s, :position), from ||| (to <<< 6) ||| (flags <<< 12), elem(@promotions, i))
        s = search(s, position: t620)
        {t621, s} = domino(s, depth - 1, if(position(search(s, :position), :en_passant) == @no_square, do: next, else: 0))
        ok = t621
        s = search(s, position: undo)
        if not ok do
          {false, s}
        else
          domino_loop3(i + 1, s, depth, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi, to, flags, choices, next)
        end
      end
    else
      domino_loop2(s, depth, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi)
    end
  end

  defp domino_next1(s, c, any) do
    {s, t602} =
      if not any and position(search(s, :position), :side) == search(s, :flagged) and context(c, :checks) > 0 do
        {t618, s} = fails(s, @mate)
        t602 = t618
        {s, t602}
      else
        t602 = true
        {s, t602}
      end
    {t602, s}
  end

  # The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
  # stands as before when it is done.
  defp run(s, flagged, plies, budget) do
    t622 = set_clear(search(s, :seen))
    s = search(s, seen: t622)
    s = search(s, flagged: flagged, budget: budget, failure: @nothing)
    domino(s, plies, 0)
  end

  # Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
  # keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
  defp fail_both(s, sides, why) do
    m = sides &&& bnot(search(s, :dead))
    s = if (m &&& @ask_white) != 0, do: search(s, failures: put_elem(search(s, :failures), 0, why)), else: s
    s = if (m &&& @ask_black) != 0, do: search(s, failures: put_elem(search(s, :failures), 1, why)), else: s
    search(s, dead: search(s, :dead) ||| m)
  end

  # One more move for the sides in live: those that can pay for it.
  defp pay(s, live) do
    spent = 0
    {s, spent} = pay_loop1(0, s, live, spent)
    s = if spent != 0, do: fail_both(s, spent, @budget), else: s
    {live &&& bnot(spent), s}
  end

  defp pay_loop1(i, s, live, spent) do
    if i < 2 do
      if ((live >>> i) &&& 1) == 0 do
        pay_loop1(i + 1, s, live, spent)
      else
        if elem(search(s, :budgets), i) <= 0 do
          spent = spent ||| (1 <<< i)
          pay_loop1(i + 1, s, live, spent)
        else
          s = search(s, budgets: put_elem(search(s, :budgets), i, elem(search(s, :budgets), i) - 1))
          pay_loop1(i + 1, s, live, spent)
        end
      end
    else
      {s, spent}
    end
  end

  defp domino_both(s, depth, live, tests) do
    s = search(s, code: put_elem(search(s, :code), 0, code_of(search(s, :position))))
    {t624, t625} = set_put(search(s, :seen), elem(search(s, :code), 0), live)
    s = search(s, seen: t625)
    met = t624
    if met >= 0 do
      live = live &&& bnot(met)
      if live == 0 do
        s
      else
        t628 = set_tag(search(s, :seen), elem(search(s, :code), 0), met ||| live)
        s = search(s, seen: t628)
        domino_both_next1(s, depth, live, tests)
      end
    else
      domino_both_next1(s, depth, live, tests)
    end
  end

  defp domino_both_next1(s, depth, live, tests) do
    live = if tests != 0, do: live &&& bnot(static_tests(search(s, :position), live, tests)), else: live
    if live == 0 do
      s
    else
      mated = if(position(search(s, :position), :side) == @white, do: @ask_white, else: @ask_black)
      if depth == 0 do
        stands = standing(search(s, :position))
        s =
          if stands == @playing do
            fail_both(s, live, @horizon)
          else
            if stands == @mated, do: fail_both(s, live &&& mated, @mate), else: s
          end
        s
      else
        c = look(search(s, :position))
        checked = context(c, :checks) > 0 and (t27 = search(s, :position); {t456, t457} = if(position(t27, :side) == @white, do: ({t452, t453} = elem(position(t27, :bb), position(t27, :side) ||| @king); t28_lo = (t452 <<< 8) &&& 0xFFFFFFFF; t28_hi = ((t453 <<< 8) ||| (t452 >>> 24)) &&& 0xFFFFFFFF; {((t28_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t28_lo >>> 1) &&& 0x7F7F7F7F), ((t28_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t28_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t454, t455} = elem(position(t27, :bb), position(t27, :side) ||| @king); t29_lo = ((t454 >>> 8) ||| (t455 <<< 24)) &&& 0xFFFFFFFF; t29_hi = t455 >>> 8; {((t29_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t29_lo >>> 1) &&& 0x7F7F7F7F), ((t29_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t29_hi >>> 1) &&& 0x7F7F7F7F)})); {t458, t459} = elem(position(t27, :bb), bxor(position(t27, :side), @white) ||| @pawn); ((t456 &&& t458) ||| (t457 &&& t459)) != 0)
        any = false
        {t460, t461} = elem(position(search(s, :position), :bb), position(search(s, :position), :side))
        {t462, t463} = stuck_pawns(search(s, :position))
        own_lo = t460 &&& bnot(t462)
        own_hi = t461 &&& bnot(t463)
        domino_both_loop1(s, depth, live, mated, c, checked, any, own_lo, own_hi)
      end
    end
  end

  defp domino_both_loop1(s, depth, live, mated, c, checked, any, own_lo, own_hi) do
    if (own_lo ||| own_hi) != 0 do
      from = lsb(own_lo, own_hi)
      kind = elem(position(search(s, :position), :board), from) &&& 7
      {targets_lo, targets_hi} = targets_of(search(s, :position), from, c)
      {own_lo, own_hi} = pop(own_lo, own_hi)
      any = if (targets_lo ||| targets_hi) != 0, do: true, else: any
      domino_both_loop2(s, depth, live, mated, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi)
    else
      domino_both_next2(s, live, mated, c, any)
    end
  end

  defp domino_both_loop2(s, depth, live, mated, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      flags = flags_of(search(s, :position), kind, from, to)
      choices = if((flags &&& @flag_promotion) != 0, do: 4, else: 1)
      next = tests_after(search(s, :position), checked, kind, to, flags)
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      domino_both_loop3(0, s, depth, live, mated, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi, to, flags, choices, next)
    else
      domino_both_loop1(s, depth, live, mated, c, checked, any, own_lo, own_hi)
    end
  end

  defp domino_both_loop3(i, s, depth, live, mated, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi, to, flags, choices, next) do
    if i < choices do
      {t626, s} = pay(s, live)
      live = t626
      if live == 0 do
        s
      else
        undo = search(s, :position)
        t627 = make(search(s, :position), from ||| (to <<< 6) ||| (flags <<< 12), elem(@promotions, i))
        s = search(s, position: t627)
        s = domino_both(s, depth - 1, live, if(position(search(s, :position), :en_passant) == @no_square, do: next, else: 0))
        s = search(s, position: undo)
        live = live &&& bnot(search(s, :dead))
        if live == 0 do
          s
        else
          domino_both_loop3(i + 1, s, depth, live, mated, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi, to, flags, choices, next)
        end
      end
    else
      domino_both_loop2(s, depth, live, mated, c, checked, any, own_lo, own_hi, from, kind, targets_lo, targets_hi)
    end
  end

  defp domino_both_next2(s, live, mated, c, any) do
    if not any and context(c, :checks) > 0, do: fail_both(s, live &&& mated, @mate), else: s
  end

  # Of the sides in ask, those the searches from p prove.
  defp run_both(s, p, ask, plies, budget) do
    s = search(s, position: p)
    if ask == @ask_white or ask == @ask_black do
      {t629, s} = run(s, if(ask == @ask_white, do: @white, else: @black), plies, budget)
      proven = t629
      s = search(s, failures: put_elem(search(s, :failures), ask >>> 1, search(s, :failure)))
      {if(proven, do: ask, else: 0), s}
    else
      t630 = set_clear(search(s, :seen))
      s = search(s, seen: t630)
      s = search(s, budgets: put_elem(search(s, :budgets), 0, budget))
      s = search(s, budgets: put_elem(search(s, :budgets), 1, budget))
      s = search(s, failures: put_elem(search(s, :failures), 0, @nothing))
      s = search(s, failures: put_elem(search(s, :failures), 1, @nothing))
      s = search(s, dead: 0)
      s = domino_both(s, plies, ask, 0)
      {ask &&& bnot(search(s, :dead)), s}
    end
  end

  # ==== 12. The ladder ====

  # An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
  Record.defrecordp(:proof, proven: false, reason: 0, moves: 0)

  defp answer(s, proven, reason) do
    a = proof()
    proof(a, proven: proven, reason: reason, moves: search(s, :moves))
  end

  # Can White (white = true) or Black never be mated from p, whatever legal moves are played?
  defp prove(s, p, white) do
    flagged = if(white, do: @white, else: @black)
    s = search(s, moves: 0)
    if material_test(p, flagged) do
      {answer(s, true, @material), s}
    else
      if lock_test(p, if(flagged == @white, do: @ask_white, else: @ask_black)) != 0 do
        {answer(s, true, @lock), s}
      else
        s = search(s, position: p)
        {t631, s} = run(s, flagged, @domino_plies, @domino_moves)
        proven = t631
        s = search(s, moves: @domino_moves - search(s, :budget))
        if proven, do: {answer(s, true, @domino), s}, else: {answer(s, false, search(s, :failure)), s}
      end
    end
  end

  # ==== 13. Reading a FEN ====

  # Why a FEN is refused; 0: it is read.
  @read 0
  @syntax 1
  @kings 2
  @pawn_rank 3
  @opponent_in_check 4
  @pawns 5
  @pieces 6
  @promoted 7
  @captures 8
  @checks 9
  @fen_errors {"", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"}

  # Puts a man (or 0) on a square and returns the one that was there.
  defp put(p, sq, man) do
    before = elem(position(p, :board), sq)
    p =
      if before != 0 do
        {t466, t467} = elem(position(p, :bb), before)
        p = position(p, bb: put_elem(position(p, :bb), before, {bxor(t466, bit_lo(sq)), bxor(t467, bit_hi(sq))}))
        {t468, t469} = elem(position(p, :bb), before &&& @white)
        position(p, bb: put_elem(position(p, :bb), before &&& @white, {bxor(t468, bit_lo(sq)), bxor(t469, bit_hi(sq))}))
      else
        p
      end
    p =
      if man != 0 do
        {t470, t471} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {t470 ||| bit_lo(sq), t471 ||| bit_hi(sq)}))
        {t472, t473} = elem(position(p, :bb), man &&& @white)
        position(p, bb: put_elem(position(p, :bb), man &&& @white, {t472 ||| bit_lo(sq), t473 ||| bit_hi(sq)}))
      else
        p
      end
    p = position(p, board: put_elem(position(p, :board), sq, man))
    {before, p}
  end

  defp material_problem(p) do
    material_problem_loop6(0, p)
  end

  defp material_problem_loop6(i, p) do
    if i < 2 do
      us = if(i == 0, do: @white, else: @black)
      {t474, t475} = elem(position(p, :bb), us ||| @pawn)
      pawns = count(t474, t475)
      {bishops_lo, bishops_hi} = elem(position(p, :bb), us ||| @bishop)
      {t478, t479} = elem(position(p, :bb), us ||| @queen)
      t30 = count(t478, t479)
      {t480, t481} = elem(position(p, :bb), us ||| @rook)
      t31 = count(t480, t481)
      {t482, t483} = elem(position(p, :bb), us ||| @knight)
      t32 = count(t482, t483)
      t33 = count(bishops_lo &&& 0xAA55AA55, bishops_hi &&& 0xAA55AA55)
      t34 = count(bishops_lo &&& 0x55AA55AA, bishops_hi &&& 0x55AA55AA)
      extra = if(t30 > 1, do: t30 - 1, else: 0) + if(t31 > 2, do: t31 - 2, else: 0) + if(t32 > 2, do: t32 - 2, else: 0) + if(t33 > 1, do: t33 - 1, else: 0) + if(t34 > 1, do: t34 - 1, else: 0)
      if pawns > 8 do
        @pawns
      else
        {t484, t485} = elem(position(p, :bb), us)
        if count(t484, t485) > 16 do
          @pieces
        else
          if extra > 8 - pawns, do: @promoted, else: material_problem_loop6(i + 1, p)
        end
      end
    else
      material_problem_next1(p)
    end
  end

  defp material_problem_next1(p) do
    fewest = Tuple.duplicate(0, 9)
    material_problem_loop1(0, p, fewest)
  end

  defp material_problem_loop1(i, p, fewest) do
    if i < 2 do
      us = if(i == 0, do: @white, else: @black)
      {pawns_lo, pawns_hi} = elem(position(p, :bb), us ||| @pawn)
      pawn_file_lo = 0x01010101
      pawn_file_hi = 0x01010101
      # no two on one file: each may have stayed on its own
      {t488, t489} = fill_north(pawns_lo, pawns_hi, 0xFFFFFFFF, 0xFFFFFFFF)
      if (((t488 <<< 8) &&& pawns_lo) ||| (((t489 <<< 8) ||| (t488 >>> 24)) &&& pawns_hi)) == 0 do
        material_problem_loop1(i + 1, p, fewest)
      else
        fewest = material_problem_loop2(0, fewest)
        fewest = material_problem_loop3(0, fewest, pawns_lo, pawns_hi, pawn_file_lo, pawn_file_hi)
        {t490, t491} = elem(position(p, :bb), bxor(us, @white))
        if elem(fewest, 8) > 16 - count(t490, t491), do: @captures, else: material_problem_loop1(i + 1, p, fewest)
      end
    else
      @read
    end
  end

  defp material_problem_loop3(file, fewest, pawns_lo, pawns_hi, pawn_file_lo, pawn_file_hi) do
    if file < 8 do
      n = count(pawns_lo &&& pawn_file_lo, pawns_hi &&& pawn_file_hi)
      pawn_file_hi = ((pawn_file_hi <<< 1) ||| (pawn_file_lo >>> 31)) &&& 0xFFFFFFFF
      pawn_file_lo = (pawn_file_lo <<< 1) &&& 0xFFFFFFFF
      fewest = material_problem_loop4(0, fewest, file, n)
      material_problem_loop3(file + 1, fewest, pawns_lo, pawns_hi, pawn_file_lo, pawn_file_hi)
    else
      fewest
    end
  end

  defp material_problem_loop4(one, fewest, file, n) do
    if one < n do
      left = elem(fewest, 0)
      fewest = put_elem(fewest, 0, 99)
      fewest = material_problem_loop5(1, fewest, file, left)
      material_problem_loop4(one + 1, fewest, file, n)
    else
      fewest
    end
  end

  defp material_problem_loop5(j, fewest, file, left) do
    if j < 9 do
      away = if(file > j - 1, do: file - (j - 1), else: j - 1 - file)
      here = left + away
      left = elem(fewest, j)
      fewest = put_elem(fewest, j, if(here < elem(fewest, j - 1), do: here, else: elem(fewest, j - 1)))
      material_problem_loop5(j + 1, fewest, file, left)
    else
      fewest
    end
  end

  defp material_problem_loop2(j, fewest) do
    if j < 9 do
      fewest = put_elem(fewest, j, 0)
      material_problem_loop2(j + 1, fewest)
    else
      fewest
    end
  end

  # The men that check the king on `king`, of colour by.
  defp checkers(p, king, by) do
    {t492, t493} = elem(position(p, :bb), @white)
    {t494, t495} = elem(position(p, :bb), @black)
    occ_lo = t492 ||| t494
    occ_hi = t493 ||| t495
    {queens_lo, queens_hi} = elem(position(p, :bb), by ||| @queen)
    {t502, t503} = if(by == @white, do: black_pawn_from(king), else: white_pawn_from(king))
    {t504, t505} = elem(position(p, :bb), by ||| @pawn)
    {t506, t507} = knight_from(king)
    {t508, t509} = elem(position(p, :bb), by ||| @knight)
    {t510, t511} = rook_from(king, occ_lo, occ_hi)
    {t512, t513} = elem(position(p, :bb), by ||| @rook)
    {t514, t515} = bishop_from(king, occ_lo, occ_hi)
    {t516, t517} = elem(position(p, :bb), by ||| @bishop)
    {(t502 &&& t504) ||| (t506 &&& t508) ||| (t510 &&& (t512 ||| queens_lo)) ||| (t514 &&& (t516 ||| queens_lo)), (t503 &&& t505) ||| (t507 &&& t509) ||| (t511 &&& (t513 ||| queens_hi)) ||| (t515 &&& (t517 ||| queens_hi))}
  end

  # Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
  defp safe_with(p, a, man_a, b, man_b, c, man_c) do
    {t632, p} = put(p, a, man_a)
    old_a = t632
    {t633, p} = put(p, b, man_b)
    old_b = t633
    {p, t603} =
      if c >= 0 do
        {t634, p} = put(p, c, man_c)
        t603 = t634
        {p, t603}
      else
        t603 = 0
        {p, t603}
      end
    old_c = t603
    safe = not in_check(p)
    p =
      if c >= 0 do
        {_, p} = put(p, c, old_c)
        p
      else
        p
      end
    {_, p} = put(p, b, old_b)
    {_, p} = put(p, a, old_a)
    {safe, p}
  end

  # Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
  defp answers_all(king, checking_lo, checking_hi, s, filled_lo, filled_hi) do
    rest_lo = checking_lo &&& bnot(bit_lo(s))
    rest_hi = checking_hi &&& bnot(bit_hi(s))
    answers_all_loop1(king, filled_lo, filled_hi, rest_lo, rest_hi)
  end

  defp answers_all_loop1(king, filled_lo, filled_hi, rest_lo, rest_hi) do
    if (rest_lo ||| rest_hi) != 0 do
      {t518, t519} = between((king <<< 6) ||| lsb(rest_lo, rest_hi))
      if ((t518 &&& filled_lo) ||| (t519 &&& filled_hi)) == 0 do
        false
      else
        if rest_lo != 0 do
          rest_lo = rest_lo &&& (rest_lo - 1)
          answers_all_loop1(king, filled_lo, filled_hi, rest_lo, rest_hi)
        else
          rest_hi = rest_hi &&& (rest_hi - 1)
          answers_all_loop1(king, filled_lo, filled_hi, rest_lo, rest_hi)
        end
      end
    else
      true
    end
  end

  # Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
  # back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
  # the halfmove clock running.
  defp check_explained(p, en_passant, quiet) do
    side = position(p, :side)
    mover = bxor(side, @white)
    {t520, t521} = elem(position(p, :bb), side ||| @king)
    king = lsb(t520, t521)
    white = mover == @white
    up = if(white, do: 8, else: -8)
    first = if(white, do: 0, else: 7)
    if en_passant != @no_square do
      safe_with(p, en_passant - up, mover ||| @pawn, en_passant + up, 0, -1, 0)
    else
      {checking_lo, checking_hi} = checkers(p, king, mover)
      {all_lo, all_hi} = elem(position(p, :bb), mover)
      {t526, t527} = elem(position(p, :bb), @white)
      {t528, t529} = elem(position(p, :bb), @black)
      empty_lo = bnot(t526 ||| t528) &&& 0xFFFFFFFF
      empty_hi = bnot(t527 ||| t529) &&& 0xFFFFFFFF
      # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
      # pawn that promoted: each only if one is missing
      {t530, t531} = elem(position(p, :bb), side)
      missing = count(t530, t531) < 16
      passant = missing and ({t532, t533} = elem(position(p, :bb), side ||| @pawn); count(t532, t533) < 8)
      {t534, t535} = elem(position(p, :bb), mover ||| @pawn)
      promoted = count(t534, t535) < 8
      taken = if(missing and not quiet, do: side ||| @knight, else: 0)
      check_explained_loop1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken)
    end
  end

  defp check_explained_loop1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken) do
    if (all_lo ||| all_hi) != 0 do
      s = lsb(all_lo, all_hi)
      man = elem(position(p, :board), s)
      kind = man &&& 7
      file = s &&& 7
      rank = if(white, do: s >>> 3, else: 7 - (s >>> 3))
      one = s - up
      {all_lo, all_hi} = pop(all_lo, all_hi)
      if not quiet and if(kind == @pawn, do: rank >= 2, else: promoted and kind != @king and rank == 7) do
        free = ((empty_lo &&& bit_lo(one)) ||| (empty_hi &&& bit_hi(one))) != 0
        t604 = false
        {p, t604} =
          if free and answers_all(king, checking_lo, checking_hi, s, bit_lo(one), bit_hi(one)) do
            {t648, p} = safe_with(p, one, mover ||| @pawn, s, 0, -1, 0)
            t604 = t648
            {p, t604}
          else
            {p, t604}
          end
        if t604 do
          {true, p}
        else
          t605 = false
          {p, t605} =
            if free and kind == @pawn and rank == 3 and (t536 = one - up; ((empty_lo &&& bit_lo(t536)) ||| (empty_hi &&& bit_hi(t536))) != 0) and (t537 = one - up; answers_all(king, checking_lo, checking_hi, s, bit_lo(t537), bit_hi(t537))) do
              {t649, p} = safe_with(p, one - up, mover ||| @pawn, s, 0, -1, 0)
              t605 = t649
              {p, t605}
            else
              {p, t605}
            end
          if t605 do
            {true, p}
          else
            check_explained_loop5(-1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, one, free)
          end
        end
      else
        check_explained_next1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank)
      end
    else
      {false, p}
    end
  end

  defp check_explained_loop5(side_step, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, one, free) do
    if side_step <= 1 do
      x = one + side_step
      if file + side_step < 0 or file + side_step > 7 or ((empty_lo &&& bit_lo(x)) ||| (empty_hi &&& bit_hi(x))) == 0 do
        check_explained_loop5(side_step + 2, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, one, free)
      else
        t606 = false
        {p, t606} =
          if taken != 0 and answers_all(king, checking_lo, checking_hi, s, bit_lo(x), bit_hi(x)) do
            {t650, p} = safe_with(p, x, mover ||| @pawn, s, taken, -1, 0)
            t606 = t650
            {p, t606}
          else
            {p, t606}
          end
        if t606 do
          {true, p}
        else
          t607 = false
          {p, t607} =
            if kind == @pawn and passant and rank == 5 and free and answers_all(king, checking_lo, checking_hi, s, bit_lo(x) ||| bit_lo(one), bit_hi(x) ||| bit_hi(one)) do
              {t651, p} = safe_with(p, x, mover ||| @pawn, s, 0, one, side ||| @pawn)
              t607 = t651
              {p, t607}
            else
              {p, t607}
            end
          if t607 do
            {true, p}
          else
            check_explained_loop5(side_step + 2, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, one, free)
          end
        end
      end
    else
      check_explained_next1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank)
    end
  end

  defp check_explained_next1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank) do
    if kind == @pawn do
      check_explained_loop1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken)
    else
      {from_lo, from_hi} = king_from(s)   # a piece's move
      {from_lo, from_hi} =
        if kind == @knight do
          {t540, t541} = knight_from(s)
          from_lo = t540
          from_hi = t541
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @bishop do
          {t542, t543} = elem(position(p, :bb), @white)
          {t544, t545} = elem(position(p, :bb), @black)
          {t546, t547} = bishop_from(s, t542 ||| t544, t543 ||| t545)
          from_lo = t546
          from_hi = t547
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @rook do
          {t548, t549} = elem(position(p, :bb), @white)
          {t550, t551} = elem(position(p, :bb), @black)
          {t552, t553} = rook_from(s, t548 ||| t550, t549 ||| t551)
          from_lo = t552
          from_hi = t553
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @queen do
          {t554, t555} = elem(position(p, :bb), @white)
          {t556, t557} = elem(position(p, :bb), @black)
          {t558, t559} = rook_from(s, t554 ||| t556, t555 ||| t557)
          {t560, t561} = elem(position(p, :bb), @white)
          {t562, t563} = elem(position(p, :bb), @black)
          {t564, t565} = bishop_from(s, t560 ||| t562, t561 ||| t563)
          from_lo = t558 ||| t564
          from_hi = t559 ||| t565
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      from_lo = from_lo &&& empty_lo
      from_hi = from_hi &&& empty_hi
      check_explained_loop4(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, from_lo, from_hi)
    end
  end

  defp check_explained_loop4(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, from_lo, from_hi) do
    if (from_lo ||| from_hi) != 0 do
      x = lsb(from_lo, from_hi)
      {from_lo, from_hi} = pop(from_lo, from_hi)
      t608 = false
      {p, t608} =
        if answers_all(king, checking_lo, checking_hi, s, bit_lo(x), bit_hi(x)) do
          {t647, p} = safe_with(p, x, man, s, taken, -1, 0)
          t608 = t647
          {p, t608}
        else
          {p, t608}
        end
      if t608 do
        {true, p}
      else
        check_explained_loop4(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank, from_lo, from_hi)
      end
    else
      check_explained_next2(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank)
    end
  end

  defp check_explained_next2(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, kind, file, rank) do
    if kind == @king and rank == 0 and (file == 2 or file == 6) do
      rook = if(file == 6, do: s - 1, else: s + 1)
      if elem(position(p, :board), rook) != (mover ||| @rook) do
        check_explained_loop1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken)
      else
        check_explained_loop2(1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook)
      end
    else
      check_explained_loop1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken)
    end
  end

  defp check_explained_loop2(king_file, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook) do
    if king_file < 7 do
      check_explained_loop3(0, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook, king_file)
    else
      check_explained_loop1(p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken)
    end
  end

  defp check_explained_loop3(rook_file, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook, king_file) do
    if rook_file < 8 do
      a = 8 * first + king_file
      b = 8 * first + rook_file
      if rook_file == king_file or (file == 6) != (rook_file > king_file) do
        check_explained_loop3(rook_file + 1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook, king_file)
      else
        if (((bit_lo(a) ||| bit_lo(b)) &&& bnot(empty_lo ||| bit_lo(s) ||| bit_lo(rook))) ||| ((bit_hi(a) ||| bit_hi(b)) &&& bnot(empty_hi ||| bit_hi(s) ||| bit_hi(rook)))) != 0 do
          check_explained_loop3(rook_file + 1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook, king_file)
        else
          if not answers_all(king, checking_lo, checking_hi, rook, bit_lo(a) ||| bit_lo(b), bit_hi(a) ||| bit_hi(b)) do
            check_explained_loop3(rook_file + 1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook, king_file)
          else
            {_, p} = put(p, s, 0)
            {_, p} = put(p, rook, 0)
            {_, p} = put(p, a, man)
            {_, p} = put(p, b, mover ||| @rook)
            safe = not in_check(p)
            {_, p} = put(p, a, 0)
            {_, p} = put(p, b, 0)
            {_, p} = put(p, s, man)
            {_, p} = put(p, rook, mover ||| @rook)
            if safe do
              {true, p}
            else
              check_explained_loop3(rook_file + 1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook, king_file)
            end
          end
        end
      end
    else
      check_explained_loop2(king_file + 1, p, quiet, side, mover, king, white, up, first, checking_lo, checking_hi, all_lo, all_hi, empty_lo, empty_hi, passant, promoted, taken, s, man, file, rook)
    end
  end

  # A letter of a FEN: the man it stands for, or 0.
  defp man_of(letter) do
    small = letter ||| 32
    colour = if(letter == small, do: @black, else: @white)
    if small == ?p do
      colour ||| @pawn
    else
      if small == ?n do
        colour ||| @knight
      else
        if small == ?b do
          colour ||| @bishop
        else
          if small == ?r do
            colour ||| @rook
          else
            if small == ?q, do: colour ||| @queen, else: if small == ?k, do: colour ||| @king, else: 0
          end
        end
      end
    end
  end

  # The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
  # board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
  # have given: both colours start alike.
  defp read_castling(p, text, from, to) do
    king_file = -1
    rook_files = Tuple.duplicate(0, 2)
    rook_files = put_elem(rook_files, 0, -1)
    rook_files = put_elem(rook_files, 1, -1)
    p = position(p, castling: 0)
    {p, king_file, rook_files} = read_castling_loop1(from, p, text, to, king_file, rook_files)
    p = read_castling_loop4(0, p)
    p =
      if king_file >= 0 do
        p = position(p, rights_at: put_elem(position(p, :rights_at), king_file, 3))
        position(p, rights_at: put_elem(position(p, :rights_at), 56 + king_file, 12))
      else
        p
      end
    read_castling_loop5(0, p, rook_files)
  end

  defp read_castling_loop5(wing, p, rook_files) do
    if wing < 2 do
      if elem(rook_files, wing) < 0 do
        read_castling_loop5(wing + 1, p, rook_files)
      else
        p = position(p, rights_at: put_elem(position(p, :rights_at), elem(rook_files, wing), 1 <<< wing))
        p = position(p, rights_at: put_elem(position(p, :rights_at), 56 + elem(rook_files, wing), 4 <<< wing))
        read_castling_loop5(wing + 1, p, rook_files)
      end
    else
      p
    end
  end

  defp read_castling_loop4(sq, p) do
    if sq < 64 do
      p = position(p, rights_at: put_elem(position(p, :rights_at), sq, 0))
      read_castling_loop4(sq + 1, p)
    else
      p
    end
  end

  defp read_castling_loop1(i, p, text, to, king_file, rook_files) do
    if i < to do
      letter = elem(text, i) ||| 32
      white = letter != elem(text, i)
      us = if(white, do: @white, else: @black)
      first = if(white, do: 0, else: 56)
      {t566, t567} = elem(position(p, :bb), us ||| @king)
      king = lsb(t566, t567) - first
      file = -1
      if elem(text, i) == ?- or king < 0 or king > 7 do
        read_castling_loop1(i + 1, p, text, to, king_file, rook_files)
      else
        {rooks_lo, rooks_hi} = elem(position(p, :bb), us ||| @rook)
        file =
          if letter == ?k do
            read_castling_loop2(king + 1, first, file, rooks_lo, rooks_hi)
          else
            if letter == ?q do
              read_castling_loop3(king - 1, first, file, rooks_lo, rooks_hi)
            else
              if letter >= ?a and letter <= ?h and (t572 = first + letter - ?a; ((rooks_lo &&& bit_lo(t572)) ||| (rooks_hi &&& bit_hi(t572))) != 0) do
                letter - ?a
              else
                file
              end
            end
          end
        if file < 0 do
          read_castling_loop1(i + 1, p, text, to, king_file, rook_files)
        else
          wing = if(file > king, do: 0, else: 1)
          if (king_file >= 0 and king_file != king) or (elem(rook_files, wing) >= 0 and elem(rook_files, wing) != file) do
            read_castling_loop1(i + 1, p, text, to, king_file, rook_files)
          else
            king_file = king
            rook_files = put_elem(rook_files, wing, file)
            right = if(white, do: 0, else: 2) + wing
            p = position(p, castling: position(p, :castling) ||| (1 <<< right))
            p = position(p, castling_rook: put_elem(position(p, :castling_rook), right, first + file))
            read_castling_loop1(i + 1, p, text, to, king_file, rook_files)
          end
        end
      end
    else
      {p, king_file, rook_files}
    end
  end

  defp read_castling_loop3(f, first, file, rooks_lo, rooks_hi) do
    if f >= 0 do
      t571 = first + f
      if ((rooks_lo &&& bit_lo(t571)) ||| (rooks_hi &&& bit_hi(t571))) != 0 do
        file = f
        read_castling_loop3(f - 1, first, file, rooks_lo, rooks_hi)
      else
        read_castling_loop3(f - 1, first, file, rooks_lo, rooks_hi)
      end
    else
      file
    end
  end

  defp read_castling_loop2(f, first, file, rooks_lo, rooks_hi) do
    if f < 8 do
      t570 = first + f
      if ((rooks_lo &&& bit_lo(t570)) ||| (rooks_hi &&& bit_hi(t570))) != 0 do
        file = f
        read_castling_loop2(f + 1, first, file, rooks_lo, rooks_hi)
      else
        read_castling_loop2(f + 1, first, file, rooks_lo, rooks_hi)
      end
    else
      file
    end
  end

  # A number, at most 9999, or -1 when something else than a digit is in it.
  defp read_number(text, from, to) do
    n = 0
    if to == from + 1 and elem(text, from) == ?-, do: 0, else: read_number_loop1(from, text, to, n)
  end

  defp read_number_loop1(i, text, to, n) do
    if i < to do
      if elem(text, i) < ?0 or elem(text, i) > ?9 do
        -1
      else
        n = 10 * n + (elem(text, i) - ?0)
        if n > 9999 do
          n = 9999
          read_number_loop1(i + 1, text, to, n)
        else
          read_number_loop1(i + 1, text, to, n)
        end
      end
    else
      n
    end
  end

  defp castling_letter(letter) do
    small = letter ||| 32
    (small >= ?a and small <= ?h) or small == ?k or small == ?q
  end

  # Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
  defp read_fen_bytes(p, text, n, strict) do
    start = Tuple.duplicate(0, 6)
    end_ = Tuple.duplicate(0, 6)
    fields = 0
    i = 0
    {start, end_} = read_fen_bytes_loop1(0, start, end_)
    {start, end_, fields} = read_fen_bytes_loop2(text, n, start, end_, fields, i)
    if fields < 2 do
      {@syntax, p}
    else
      # the board
      p = read_fen_bytes_loop5(0, p)
      p = read_fen_bytes_loop6(0, p)
      rank = 7
      file = 0
      last7 = elem(end_, 0)
      read_fen_bytes_loop8(elem(start, 0), p, text, strict, start, end_, fields, rank, file, last7)
    end
  end

  defp read_fen_bytes_loop8(k, p, text, strict, start, end_, fields, rank, file, last7) do
    if k < last7 do
      letter = elem(text, k)
      if letter == ?/ do
        if file != 8 or rank == 0 do
          {@syntax, p}
        else
          rank = rank - 1
          file = 0
          read_fen_bytes_loop8(k + 1, p, text, strict, start, end_, fields, rank, file, last7)
        end
      else
        if letter >= ?1 and letter <= ?8 do
          file = file + (letter - ?0)
          read_fen_bytes_loop8(k + 1, p, text, strict, start, end_, fields, rank, file, last7)
        else
          man = man_of(letter)
          if man == 0 or file > 7 do
            {@syntax, p}
          else
            {_, p} = put(p, 8 * rank + file, man)
            file = file + 1
            read_fen_bytes_loop8(k + 1, p, text, strict, start, end_, fields, rank, file, last7)
          end
        end
      end
    else
      read_fen_bytes_next1(p, text, strict, start, end_, fields, rank, file)
    end
  end

  defp read_fen_bytes_next1(p, text, strict, start, end_, fields, rank, file) do
    if file != 8 or rank != 0 do
      {@syntax, p}
    else
      # the other fields
      if elem(end_, 1) - elem(start, 1) != 1 or (elem(text, elem(start, 1)) != ?w and elem(text, elem(start, 1)) != ?b) do
        {@syntax, p}
      else
        white = elem(text, elem(start, 1)) == ?w
        rights = elem(end_, 2) - elem(start, 2) > 1 or (fields > 2 and elem(text, elem(start, 2)) != ?-)
        if rights do
          last7 = elem(end_, 2)
          read_fen_bytes_loop7(elem(start, 2), p, text, strict, start, end_, fields, white, last7)
        else
          read_fen_bytes_next2(p, text, strict, start, end_, fields, white)
        end
      end
    end
  end

  defp read_fen_bytes_loop7(k, p, text, strict, start, end_, fields, white, last7) do
    if k < last7 do
      if not castling_letter(elem(text, k)) do
        {@syntax, p}
      else
        read_fen_bytes_loop7(k + 1, p, text, strict, start, end_, fields, white, last7)
      end
    else
      read_fen_bytes_next2(p, text, strict, start, end_, fields, white)
    end
  end

  defp read_fen_bytes_next2(p, text, strict, start, end_, fields, white) do
    square = @no_square
    if elem(end_, 3) - elem(start, 3) == 2 do
      f = elem(text, elem(start, 3)) - ?a
      r = elem(text, elem(start, 3) + 1) - ?1
      if not on_board(f, r) do
        {@syntax, p}
      else
        square = 8 * r + f
        read_fen_bytes_next3(p, text, strict, start, end_, white, square)
      end
    else
      if fields > 3 and (elem(end_, 3) - elem(start, 3) != 1 or elem(text, elem(start, 3)) != ?-) do
        {@syntax, p}
      else
        read_fen_bytes_next3(p, text, strict, start, end_, white, square)
      end
    end
  end

  defp read_fen_bytes_next3(p, text, strict, start, end_, white, square) do
    p = position(p, side: if(white, do: @white, else: @black), en_passant: @no_square, halfmove: read_number(text, elem(start, 4), elem(end_, 4)))
    if position(p, :halfmove) < 0 or read_number(text, elem(start, 5), elem(end_, 5)) < 0 do
      {@syntax, p}
    else
      {t573, t574} = elem(position(p, :bb), @white ||| @king)
      if count(t573, t574) != 1 or ({t575, t576} = elem(position(p, :bb), @black ||| @king); count(t575, t576) != 1) do
        {@kings, p}
      else
        {t577, t578} = elem(position(p, :bb), @white ||| @pawn)
        {t579, t580} = elem(position(p, :bb), @black ||| @pawn)
        if (((t577 ||| t579) &&& 0x000000FF) ||| ((t578 ||| t580) &&& 0xFF000000)) != 0 do
          {@pawn_rank, p}
        else
          p = read_castling(p, text, elem(start, 2), elem(end_, 2))
          # the en passant square stands only behind a pawn that has just advanced two squares
          up = if(white, do: 8, else: -8)
          square =
            if square != @no_square do
              stands = (square >>> 3) == if(white, do: 5, else: 2) and position(p, :halfmove) == 0 and elem(position(p, :board), square) == 0
              if not stands or elem(position(p, :board), square + up) != 0 or elem(position(p, :board), square - up) != (bxor(position(p, :side), @white) ||| @pawn) do
                @no_square
              else
                square
              end
            else
              square
            end
          {t581, t582} = elem(position(p, :bb), bxor(position(p, :side), @white) ||| @king)
          {t583, t584} = elem(position(p, :bb), @white)
          {t585, t586} = elem(position(p, :bb), @black)
          if attacked_by(p, lsb(t581, t582), position(p, :side), t583 ||| t585, t584 ||| t586) do
            {@opponent_in_check, p}
          else
            if strict do
              problem = material_problem(p)
              if problem != @read do
                {problem, p}
              else
                t609 = false
                {p, t609} =
                  if square != @no_square do
                    {t653, p} = check_explained(p, square, false)
                    t609 = not t653
                    {p, t609}
                  else
                    {p, t609}
                  end
                square = if t609, do: @no_square, else: square
                t610 = false
                {p, t610} =
                  if square == @no_square and in_check(p) do
                    t611 = true
                    {p, t611} =
                      if not (position(p, :halfmove) == 0) do
                        {t654, p} = check_explained(p, @no_square, true)
                        t611 = not t654
                        {p, t611}
                      else
                        {p, t611}
                      end
                    t610 = t611
                    {p, t610}
                  else
                    {p, t610}
                  end
                if t610 do
                  {t655, p} = check_explained(p, @no_square, false)
                  if not t655 do
                    {@checks, p}
                  else
                    p = position(p, halfmove: 0)   # only a capture or a pawn move gives this check: the clock starts again
                    read_fen_bytes_next4(p, square)
                  end
                else
                  read_fen_bytes_next4(p, square)
                end
              end
            else
              read_fen_bytes_next4(p, square)
            end
          end
        end
      end
    end
  end

  defp read_fen_bytes_next4(p, square) do
    p = if square != @no_square and can_capture_en_passant(p, square), do: position(p, en_passant: square), else: p
    {@read, p}
  end

  defp read_fen_bytes_loop6(sq, p) do
    if sq < 64 do
      p = position(p, board: put_elem(position(p, :board), sq, 0))
      read_fen_bytes_loop6(sq + 1, p)
    else
      p
    end
  end

  defp read_fen_bytes_loop5(k, p) do
    if k < 16 do
      p = position(p, bb: put_elem(position(p, :bb), k, {0, 0}))
      read_fen_bytes_loop5(k + 1, p)
    else
      p
    end
  end

  defp read_fen_bytes_loop2(text, n, start, end_, fields, i) do
    if i < n and fields < 6 do
      i = read_fen_bytes_loop3(text, n, i)
      if i == n do
        {start, end_, fields}
      else
        start = put_elem(start, fields, i)
        i = read_fen_bytes_loop4(text, n, i)
        end_ = put_elem(end_, fields, i)
        fields = fields + 1
        read_fen_bytes_loop2(text, n, start, end_, fields, i)
      end
    else
      {start, end_, fields}
    end
  end

  defp read_fen_bytes_loop4(text, n, i) do
    if i < n and elem(text, i) != ?\s and (elem(text, i) < 9 or elem(text, i) > 13) do
      i = i + 1
      read_fen_bytes_loop4(text, n, i)
    else
      i
    end
  end

  defp read_fen_bytes_loop3(text, n, i) do
    if i < n and (elem(text, i) == ?\s or (elem(text, i) >= 9 and elem(text, i) <= 13)) do
      i = i + 1
      read_fen_bytes_loop3(text, n, i)
    else
      i
    end
  end

  defp read_fen_bytes_loop1(f, start, end_) do
    if f < 6 do
      start = put_elem(start, f, 0)
      end_ = put_elem(end_, f, 0)
      read_fen_bytes_loop1(f + 1, start, end_)
    else
      {start, end_}
    end
  end

  # ==== 14. A game ====

  # How a game stands.
  @ongoing 0
  @white_mates 1
  @black_mates 2
  @stalemate 3
  @seventy_five_moves 4
  @fivefold 5
  @dead_position 6
  @white_on_time 7
  @black_on_time 8
  @white_by_resignation 9
  @black_by_resignation 10
  @draw_on_time 11
  @draw_on_resignation 12
  @fifty_moves 13
  @threefold 14
  @result_names {"ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition", "dead position", "white wins on time", "black wins on time", "white wins by resignation", "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"}
  @max_history 160

  # A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  Record.defrecordp(:game, position: nil, result: 0, ply: 0, repetitions: 0, white_down_at: 0, black_down_at: 0, fifty_moves: false, threefold: false, history: %{}, length: 0, passant_before: false, check_before: false, search: nil)

  # Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
  defp lower_flags(g, tests) do
    p = game(g, :position)
    ask = if(game(g, :black_down_at) < 0, do: @ask_white, else: 0) ||| if(game(g, :white_down_at) < 0, do: @ask_black, else: 0)
    if ask == 0 do
      g
    else
      proven = if(tests != 0, do: static_tests(p, ask, tests), else: 0)
      {g, proven} =
        if (ask &&& bnot(proven)) != 0 do
          open = ask &&& bnot(proven)
          {t658, t659} = run_both(game(g, :search), p, open, @domino_plies, @domino_moves)
          g = game(g, search: t659)
          proven = proven ||| t658
          {g, proven}
        else
          {g, proven}
        end
      g = if (proven &&& @ask_black) != 0, do: game(g, white_down_at: game(g, :ply)), else: g
      if (proven &&& @ask_white) != 0, do: game(g, black_down_at: game(g, :ply)), else: g
    end
  end

  # How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
  defp judge(g, tests) do
    p = game(g, :position)
    stands = standing(p)
    if stands != @playing do
      game(g, result: if(stands == @stalemated, do: @stalemate, else: if(position(p, :side) == @white, do: @black_mates, else: @white_mates)))
    else
      g = lower_flags(g, tests)
      g =
        if position(p, :halfmove) >= if(game(g, :fifty_moves), do: 100, else: 150) do
          game(g, result: if(game(g, :fifty_moves), do: @fifty_moves, else: @seventy_five_moves))
        else
          if game(g, :repetitions) >= if(game(g, :threefold), do: 3, else: 5) do
            game(g, result: if(game(g, :threefold), do: @threefold, else: @fivefold))
          else
            if game(g, :white_down_at) >= 0 and game(g, :black_down_at) >= 0 do
              game(g, result: @dead_position)
            else
              g
            end
          end
        end
      g = game(g, passant_before: position(p, :en_passant) != @no_square)
      {t591, t592} = if(position(p, :side) == @white, do: ({t587, t588} = elem(position(p, :bb), position(p, :side) ||| @king); t35_lo = (t587 <<< 8) &&& 0xFFFFFFFF; t35_hi = ((t588 <<< 8) ||| (t587 >>> 24)) &&& 0xFFFFFFFF; {((t35_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t35_lo >>> 1) &&& 0x7F7F7F7F), ((t35_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t35_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t589, t590} = elem(position(p, :bb), position(p, :side) ||| @king); t36_lo = ((t589 >>> 8) ||| (t590 <<< 24)) &&& 0xFFFFFFFF; t36_hi = t590 >>> 8; {((t36_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t36_lo >>> 1) &&& 0x7F7F7F7F), ((t36_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t36_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t593, t594} = elem(position(p, :bb), bxor(position(p, :side), @white) ||| @pawn)
      game(g, check_before: ((t591 &&& t593) ||| (t592 &&& t594)) != 0)
    end
  end

  defp game_open(g, p, fifty_moves, threefold) do
    g = game(g, position: p, result: @ongoing, ply: 0, repetitions: 1, white_down_at: -1, black_down_at: -1, fifty_moves: fifty_moves, threefold: threefold, length: 1)
    g = game(g, history: Map.put(game(g, :history), 0, code_of(p)))
    judge(g, @test_both)
  end

  # Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
  # false when it is not legal or the game is over.
  defp play_move(g, from, to, promotion) do
    if game(g, :result) != @ongoing or from < 0 or from > 63 or to < 0 or to > 63 do
      {false, g}
    else
      {t595, t596} = elem(position(game(g, :position), :bb), position(game(g, :position), :side))
      if ((t595 &&& bit_lo(from)) ||| (t596 &&& bit_hi(from))) == 0 do
        {false, g}
      else
        c = look(game(g, :position))
        {t597, t598} = targets_of(game(g, :position), from, c)
        if ((t597 &&& bit_lo(to)) ||| (t598 &&& bit_hi(to))) == 0 do
          {false, g}
        else
          flags = flags_of(game(g, :position), elem(position(game(g, :position), :board), from) &&& 7, from, to)
          promotes = (flags &&& @flag_promotion) != 0
          if promotes != (promotion != 0) or (promotes and promotion != @queen and promotion != @rook and promotion != @bishop and promotion != @knight) do
            {false, g}
          else
            t660 = make(game(g, :position), from ||| (to <<< 6) ||| (flags <<< 12), promotion)
            g = game(g, position: t660)
            g = game(g, ply: game(g, :ply) + 1)
            # a position before a capture or a pawn move can never come back
            g = if position(game(g, :position), :halfmove) == 0, do: game(g, length: 0), else: g
            g =
              if game(g, :length) == @max_history do
                g = play_move_loop1(@words, g)
                game(g, length: game(g, :length) - 1)
              else
                g
              end
            now = @words * game(g, :length)
            g = game(g, history: Map.put(game(g, :history), now, code_of(game(g, :position))))
            g = game(g, length: game(g, :length) + 1, repetitions: 1)
            g = play_move_loop2(now - 2 * @words, g, now)
            tests = if(position(game(g, :position), :halfmove) == 0, do: @test_both, else: if(game(g, :passant_before) or game(g, :check_before), do: @test_lock, else: 0))
            g = judge(g, if(position(game(g, :position), :en_passant) != @no_square, do: 0, else: tests))
            {true, g}
          end
        end
      end
    end
  end

  defp play_move_loop2(i, g, now) do
    if i >= 0 do
      if Map.fetch!(game(g, :history), i) == Map.fetch!(game(g, :history), now) do
        g = game(g, repetitions: game(g, :repetitions) + 1)
        play_move_loop2(i - 8, g, now)
      else
        play_move_loop2(i - 8, g, now)
      end
    else
      g
    end
  end

  defp play_move_loop1(i, g) do
    if i < @max_history * @words do
      {t599, t600} = Map.fetch!(game(g, :history), i)
      g = game(g, history: Map.put(game(g, :history), i - @words, {t599, t600}))
      play_move_loop1(i + 1, g)
    else
      g
    end
  end

  # May the player to move claim a draw (the 50-move rule or threefold repetition)?
  defp may_claim(g) do
    game(g, :result) == @ongoing and (position(game(g, :position), :halfmove) >= 100 or game(g, :repetitions) >= 3)
  end

  # The result if the flag of White (white = true) or Black falls now, or that side resigns.
  defp verdict_of(g, white, resigns) do
    if game(g, :result) != @ongoing do
      game(g, :result)
    else
      if if(white, do: game(g, :black_down_at), else: game(g, :white_down_at)) >= 0 do
        if(resigns, do: @draw_on_resignation, else: @draw_on_time)
      else
        if white do
          if(resigns, do: @black_by_resignation, else: @black_on_time)
        else
          if(resigns, do: @white_by_resignation, else: @white_on_time)
        end
      end
    end
  end

  # ==== 15. The interface ====

  @doc """
  Reads a FEN: {:ok, position}, or {:error, why} with "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo",
  "captures" or "checks" (the last five only when strict, which it is unless told otherwise).
  """
  def read_fen(fen, strict \\ true) do
    text = List.to_tuple(:binary.bin_to_list(fen))

    case read_fen_bytes(position(), text, tuple_size(text), strict) do
      {@read, p} -> {:ok, p}
      {why, _} -> {:error, elem(@fen_errors, why)}
    end
  end

  @doc "The squares (a1 = 0) of the rooks that may still castle, or nil: White's on the king's side, on the queen's side, Black's the same."
  def rooks(p), do: for(i <- 0..3, do: if((position(p, :castling) >>> i &&& 1) == 1, do: elem(position(p, :castling_rook), i)))

  @doc "The en passant square, while a legal capture onto it exists, or nil."
  def en_passant(p), do: if(position(p, :en_passant) >= 0, do: position(p, :en_passant))

  @doc "Plies since the last capture or pawn move."
  def halfmove(p), do: position(p, :halfmove)

  @doc "The legal moves, each from ||| to <<< 6 ||| flags <<< 12."
  def legal_moves(p), do: moves(p)

  @doc "The number of lines of this many legal moves."
  def perft(p, depth), do: lines_from(p, depth)

  @doc "The memory of the searches: give it to the first question, and what comes back to the next one."
  def new_search do
    search(position: position(), seen: position_set())
  end

  @doc """
  Can White (white = true) or Black never be mated from here, whatever legal moves are played?
  Returns {{proven, reason, moves}, search}: what the answer rests on, and how many moves the searches made.
  """
  def cannot_be_mated(search, p, white) do
    {proof, search} = prove(search, p, white)
    {{proof(proof, :proven), elem(@reason_names, proof(proof, :reason)), proof(proof, :moves)}, search}
  end

  @doc """
  Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves: true
  and at threefold repetition with threefold: true; and at a dead position.
  """
  def new_game(p, options \\ []) do
    game_open(game(search: new_search()), p, Keyword.get(options, :fifty_moves, false), Keyword.get(options, :threefold, false))
  end

  @doc "Plays a move; promotion is nil, ?q, ?r, ?b or ?n. {:ok, game}, or :error when it is not legal or the game is over."
  def play(g, from, to, promotion \\ nil) do
    kind = %{nil => 0, ?q => @queen, ?r => @rook, ?b => @bishop, ?n => @knight}[promotion]
    {played, g} = play_move(g, from, to, kind)
    if played, do: {:ok, g}, else: :error
  end

  @doc "May the side to move claim a draw?"
  def can_claim?(g), do: may_claim(g)

  def position_of(g), do: game(g, :position)
  @doc "\"ongoing\" until the game ends."
  def result(g), do: elem(@result_names, game(g, :result))
  @doc "How many times the position has occurred."
  def repetitions(g), do: game(g, :repetitions)
  @doc "The ply at which White (true) or Black was proven unable to mate, or -1."
  def down_at(g, white), do: if(white, do: game(g, :white_down_at), else: game(g, :black_down_at))
  @doc "The result when the flag of White (true) or Black falls, or with resigns when that side resigns."
  def verdict(g, white, resigns \\ false), do: elem(@result_names, verdict_of(g, white, resigns))
end
