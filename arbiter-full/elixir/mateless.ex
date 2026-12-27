# Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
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
    {t131, t132} = if(by == @white, do: black_pawn_from(sq), else: white_pawn_from(sq))
    pawn_lo = t131
    pawn_hi = t132
    {t133, t134} = elem(position(p, :bb), by ||| @pawn)
    if ((pawn_lo &&& t133) ||| (pawn_hi &&& t134)) != 0 do
      true
    else
      {t135, t136} = knight_from(sq)
      {t137, t138} = elem(position(p, :bb), by ||| @knight)
      if ((t135 &&& t137) ||| (t136 &&& t138)) != 0 do
        true
      else
        {t139, t140} = king_from(sq)
        {t141, t142} = elem(position(p, :bb), by ||| @king)
        if ((t139 &&& t141) ||| (t140 &&& t142)) != 0 do
          true
        else
          {queens_lo, queens_hi} = elem(position(p, :bb), by ||| @queen)
          {t145, t146} = elem(position(p, :bb), by ||| @rook)
          rooks_lo = t145 ||| queens_lo
          rooks_hi = t146 ||| queens_hi
          {t147, t148} = elem(position(p, :bb), by ||| @bishop)
          bishops_lo = t147 ||| queens_lo
          bishops_hi = t148 ||| queens_hi
          {t149, t150} = rook_open(sq)
          if ((t149 &&& rooks_lo) ||| (t150 &&& rooks_hi)) != 0 and ({t151, t152} = rook_from(sq, occ_lo, occ_hi); ((t151 &&& rooks_lo) ||| (t152 &&& rooks_hi)) != 0) do
            true
          else
            {t153, t154} = bishop_open(sq)
            ((t153 &&& bishops_lo) ||| (t154 &&& bishops_hi)) != 0 and ({t155, t156} = bishop_from(sq, occ_lo, occ_hi); ((t155 &&& bishops_lo) ||| (t156 &&& bishops_hi)) != 0)
          end
        end
      end
    end
  end

  # Is the side to move in check?
  defp in_check(p) do
    {t157, t158} = elem(position(p, :bb), position(p, :side) ||| @king)
    {t159, t160} = elem(position(p, :bb), @white)
    {t161, t162} = elem(position(p, :bb), @black)
    attacked_by(p, lsb(t157, t158), bxor(position(p, :side), @white), t159 ||| t161, t160 ||| t162)
  end

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  defp attacks_of(bb, by, occ_lo, occ_hi) do
    {t167, t168} = if(by == @white, do: ({t163, t164} = elem(bb, by ||| @pawn); t6_lo = (t163 <<< 8) &&& 0xFFFFFFFF; t6_hi = ((t164 <<< 8) ||| (t163 >>> 24)) &&& 0xFFFFFFFF; {((t6_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t6_lo >>> 1) &&& 0x7F7F7F7F), ((t6_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t6_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t165, t166} = elem(bb, by ||| @pawn); t7_lo = ((t165 >>> 8) ||| (t166 <<< 24)) &&& 0xFFFFFFFF; t7_hi = t166 >>> 8; {((t7_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t7_lo >>> 1) &&& 0x7F7F7F7F), ((t7_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t7_hi >>> 1) &&& 0x7F7F7F7F)}))
    {t169, t170} = elem(bb, by ||| @king)
    {t171, t172} = king_from(lsb(t169, t170))
    a_lo = t167 ||| t171
    a_hi = t168 ||| t172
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
    {t175, t176} = elem(bb, by ||| @rook)
    {t177, t178} = elem(bb, by ||| @queen)
    r_lo = t175 ||| t177
    r_hi = t176 ||| t178
    {a_lo, a_hi} = attacks_of_loop1(occ_lo, occ_hi, a_lo, a_hi, r_lo, r_hi)
    {t181, t182} = elem(bb, by ||| @bishop)
    {t183, t184} = elem(bb, by ||| @queen)
    b_lo = t181 ||| t183
    b_hi = t182 ||| t184
    attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi)
  end

  defp attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi) do
    if (b_lo ||| b_hi) != 0 do
      {t185, t186} = bishop_from(lsb(b_lo, b_hi), occ_lo, occ_hi)
      a_lo = a_lo ||| t185
      a_hi = a_hi ||| t186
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
      {t179, t180} = rook_from(lsb(r_lo, r_hi), occ_lo, occ_hi)
      a_lo = a_lo ||| t179
      a_hi = a_hi ||| t180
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
    {t187, t188} = elem(position(p, :bb), us ||| @king)
    king = lsb(t187, t188)
    t189 = bxor(to, 8)
    captured_lo = bit_lo(t189)
    captured_hi = bit_hi(t189)
    {t190, t191} = elem(position(p, :bb), @white)
    {t192, t193} = elem(position(p, :bb), @black)
    occ_lo = ((t190 ||| t192) &&& bnot(bit_lo(from)) &&& bnot(captured_lo)) ||| bit_lo(to)
    occ_hi = ((t191 ||| t193) &&& bnot(bit_hi(from)) &&& bnot(captured_hi)) ||| bit_hi(to)
    {t198, t199} = if(us == @white, do: white_pawn_from(king), else: black_pawn_from(king))
    pawn_lo = t198
    pawn_hi = t199
    {t200, t201} = elem(position(p, :bb), them ||| @pawn)
    if ((pawn_lo &&& t200 &&& bnot(captured_lo)) ||| (pawn_hi &&& t201 &&& bnot(captured_hi))) != 0 do
      false
    else
      {t202, t203} = knight_from(king)
      {t204, t205} = elem(position(p, :bb), them ||| @knight)
      if ((t202 &&& t204) ||| (t203 &&& t205)) != 0 do
        false
      else
        {queens_lo, queens_hi} = elem(position(p, :bb), them ||| @queen)
        {t208, t209} = rook_from(king, occ_lo, occ_hi)
        {t210, t211} = elem(position(p, :bb), them ||| @rook)
        if ((t208 &&& (t210 ||| queens_lo)) ||| (t209 &&& (t211 ||| queens_hi))) != 0 do
          false
        else
          {t212, t213} = bishop_from(king, occ_lo, occ_hi)
          {t214, t215} = elem(position(p, :bb), them ||| @bishop)
          ((t212 &&& (t214 ||| queens_lo)) ||| (t213 &&& (t215 ||| queens_hi))) == 0
        end
      end
    end
  end

  # Can a pawn of the side to move legally capture onto sq en passant?
  defp can_capture_en_passant(p, sq) do
    {t220, t221} = if(position(p, :side) == @white, do: black_pawn_from(sq), else: white_pawn_from(sq))
    {t222, t223} = elem(position(p, :bb), position(p, :side) ||| @pawn)
    w_lo = t220 &&& t222
    w_hi = t221 &&& t223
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
    {t224, t225} = elem(position(p, :bb), us ||| @king)
    king = lsb(t224, t225)
    {t226, t227} = elem(position(p, :bb), @white)
    {t228, t229} = elem(position(p, :bb), @black)
    occ_lo = t226 ||| t228
    occ_hi = t227 ||| t229
    {queens_lo, queens_hi} = elem(position(p, :bb), them ||| @queen)
    {t232, t233} = elem(position(p, :bb), them ||| @rook)
    rooks_lo = t232 ||| queens_lo
    rooks_hi = t233 ||| queens_hi
    {t234, t235} = elem(position(p, :bb), them ||| @bishop)
    bishops_lo = t234 ||| queens_lo
    bishops_hi = t235 ||| queens_hi
    {t240, t241} = if(us == @white, do: white_pawn_from(king), else: black_pawn_from(king))
    pawn_lo = t240
    pawn_hi = t241
    {t242, t243} = knight_from(king)
    {t244, t245} = elem(position(p, :bb), them ||| @knight)
    {t246, t247} = elem(position(p, :bb), them ||| @pawn)
    check_lo = (t242 &&& t244) ||| (pawn_lo &&& t246)
    check_hi = (t243 &&& t245) ||| (pawn_hi &&& t247)
    pinned_lo = 0
    pinned_hi = 0
    {t248, t249} = rook_open(king)
    {t250, t251} = bishop_open(king)
    snipers_lo = (t248 &&& rooks_lo) ||| (t250 &&& bishops_lo)
    snipers_hi = (t249 &&& rooks_hi) ||| (t251 &&& bishops_hi)
    {check_lo, check_hi, pinned_lo, pinned_hi} = look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
    c = context(c, king: king, pinned_lo: pinned_lo, pinned_hi: pinned_hi, checks: if((check_lo ||| check_hi) == 0, do: 0, else: if(((check_lo &&& (check_lo - 1)) ||| if(check_lo != 0, do: check_hi, else: check_hi &&& (check_hi - 1))) != 0, do: 2, else: 1)))
    {t260, t261} = if((check_lo ||| check_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: if(((check_lo &&& (check_lo - 1)) ||| if(check_lo != 0, do: check_hi, else: check_hi &&& (check_hi - 1))) != 0, do: {0, 0}, else: ({t256, t257} = between((king <<< 6) ||| lsb(check_lo, check_hi)); {t256 ||| check_lo, t257 ||| check_hi})))
    context(c, evade_lo: t260, evade_hi: t261)
  end

  defp look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi) do
    if (snipers_lo ||| snipers_hi) != 0 do
      s = lsb(snipers_lo, snipers_hi)
      {t252, t253} = between((king <<< 6) ||| s)
      on_line_lo = t252 &&& occ_lo
      on_line_hi = t253 &&& occ_hi
      {snipers_lo, snipers_hi} = pop(snipers_lo, snipers_hi)
      if (on_line_lo ||| on_line_hi) == 0 do
        check_lo = check_lo ||| bit_lo(s)
        check_hi = check_hi ||| bit_hi(s)
        look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      else
        if not (((on_line_lo &&& (on_line_lo - 1)) ||| if(on_line_lo != 0, do: on_line_hi, else: on_line_hi &&& (on_line_hi - 1))) != 0) do
          {t254, t255} = elem(position(p, :bb), us)
          pinned_lo = pinned_lo ||| (on_line_lo &&& t254)
          pinned_hi = pinned_hi ||| (on_line_hi &&& t255)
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
    {t262, t263} = between((king <<< 6) ||| king_to)
    {t264, t265} = between((rook <<< 6) ||| rook_to)
    way_lo = t262 ||| t264 ||| bit_lo(king_to) ||| bit_lo(rook_to)
    way_hi = t263 ||| t265 ||| bit_hi(king_to) ||| bit_hi(rook_to)
    ((way_lo &&& occ_lo &&& bnot(bit_lo(king)) &&& bnot(bit_lo(rook))) ||| (way_hi &&& occ_hi &&& bnot(bit_hi(king)) &&& bnot(bit_hi(rook)))) == 0
  end

  # And safe? attacks: what the other side attacks, the king off the board; it gives no check.
  defp castling_safe(p, king, rook, attacks_lo, attacks_hi) do
    them = bxor(position(p, :side), @white)
    rank = king &&& 56
    king_to = rank ||| if(rook > king, do: 6, else: 2)
    rook_to = rank ||| if(rook > king, do: 5, else: 3)
    {t266, t267} = between((king <<< 6) ||| king_to)
    if (((t266 ||| bit_lo(king_to)) &&& attacks_lo) ||| ((t267 ||| bit_hi(king_to)) &&& attacks_hi)) != 0 do
      false
    else
      {t268, t269} = elem(position(p, :bb), @white)   # the rook may have stood in a rook's way
      {t270, t271} = elem(position(p, :bb), @black)
      after_lo = ((t268 ||| t270) &&& bnot(bit_lo(king)) &&& bnot(bit_lo(rook))) ||| bit_lo(king_to) ||| bit_lo(rook_to)
      after_hi = ((t269 ||| t271) &&& bnot(bit_hi(king)) &&& bnot(bit_hi(rook))) ||| bit_hi(king_to) ||| bit_hi(rook_to)
      {t272, t273} = rook_from(king_to, after_lo, after_hi)
      {t274, t275} = elem(position(p, :bb), them ||| @rook)
      {t276, t277} = elem(position(p, :bb), them ||| @queen)
      ((t272 &&& (t274 ||| t276)) ||| (t273 &&& (t275 ||| t277))) == 0
    end
  end

  # The legal targets of the king of the side to move: its steps and its castlings.
  defp king_targets(p, c) do
    us = position(p, :side)
    king = context(c, :king)
    {t278, t279} = elem(position(p, :bb), @white)
    {t280, t281} = elem(position(p, :bb), @black)
    occ_lo = t278 ||| t280
    occ_hi = t279 ||| t281
    {t282, t283} = king_from(king)
    {t284, t285} = elem(position(p, :bb), us)
    targets_lo = t282 &&& bnot(t284)
    targets_hi = t283 &&& bnot(t285)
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
        t286 = elem(position(p, :castling_rook), i)
        castles_lo = castles_lo ||| bit_lo(t286)
        castles_hi = castles_hi ||| bit_hi(t286)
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
          {t291, t292} = line_of((context(c, :king) <<< 6) ||| from)
          allowed_lo = allowed_lo &&& t291
          allowed_hi = allowed_hi &&& t292
          {allowed_lo, allowed_hi}
        else
          {allowed_lo, allowed_hi}
        end
      if kind == @pawn do
        white = us == @white
        {t293, t294} = elem(position(p, :bb), @white)
        {t295, t296} = elem(position(p, :bb), @black)
        empty_lo = bnot(t293 ||| t295) &&& 0xFFFFFFFF
        empty_hi = bnot(t294 ||| t296) &&& 0xFFFFFFFF
        {t299, t300} = if(white, do: (t297 = bit_lo(from); {(t297 <<< 8) &&& 0xFFFFFFFF, ((bit_hi(from) <<< 8) ||| (t297 >>> 24)) &&& 0xFFFFFFFF}), else: (t298 = bit_hi(from); {((bit_lo(from) >>> 8) ||| (t298 <<< 24)) &&& 0xFFFFFFFF, t298 >>> 8}))
        one_lo = t299 &&& empty_lo
        one_hi = t300 &&& empty_hi
        {t303, t304} = if(white, do: (t301 = one_lo &&& 0x00FF0000; {(t301 <<< 8) &&& 0xFFFFFFFF, t301 >>> 24}), else: (t302 = one_hi &&& 0x0000FF00; {(t302 <<< 24) &&& 0xFFFFFFFF, t302 >>> 8}))
        two_lo = t303 &&& empty_lo
        two_hi = t304 &&& empty_hi
        {t309, t310} = if(white, do: white_pawn_from(from), else: black_pawn_from(from))
        hits_lo = t309
        hits_hi = t310
        {t311, t312} = elem(position(p, :bb), bxor(us, @white))
        targets_lo = (one_lo ||| two_lo ||| (hits_lo &&& t311)) &&& allowed_lo
        targets_hi = (one_hi ||| two_hi ||| (hits_hi &&& t312)) &&& allowed_hi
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
        {t313, t314} = elem(position(p, :bb), us)
        allowed_lo = allowed_lo &&& bnot(t313)
        allowed_hi = allowed_hi &&& bnot(t314)
        if kind == @knight do
          {t315, t316} = knight_from(from)
          {t315 &&& allowed_lo, t316 &&& allowed_hi}
        else
          if kind == @bishop do
            {t317, t318} = elem(position(p, :bb), @white)
            {t319, t320} = elem(position(p, :bb), @black)
            {t321, t322} = bishop_from(from, t317 ||| t319, t318 ||| t320)
            {t321 &&& allowed_lo, t322 &&& allowed_hi}
          else
            if kind == @rook do
              {t323, t324} = elem(position(p, :bb), @white)
              {t325, t326} = elem(position(p, :bb), @black)
              {t327, t328} = rook_from(from, t323 ||| t325, t324 ||| t326)
              {t327 &&& allowed_lo, t328 &&& allowed_hi}
            else
              {t329, t330} = elem(position(p, :bb), @white)
              {t331, t332} = elem(position(p, :bb), @black)
              {t333, t334} = rook_from(from, t329 ||| t331, t330 ||| t332)
              {t335, t336} = elem(position(p, :bb), @white)
              {t337, t338} = elem(position(p, :bb), @black)
              {t339, t340} = bishop_from(from, t335 ||| t337, t336 ||| t338)
              {(t333 ||| t339) &&& allowed_lo, (t334 ||| t340) &&& allowed_hi}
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
      if kind == @king and ({t341, t342} = elem(position(p, :bb), position(p, :side)); ((t341 &&& bit_lo(to)) ||| (t342 &&& bit_hi(to))) != 0) do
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
      {t343, t344} = elem(position(p, :bb), @white)
      {t345, t346} = elem(position(p, :bb), @black)
      empty_lo = bnot(t343 ||| t345) &&& 0xFFFFFFFF
      empty_hi = bnot(t344 ||| t346) &&& 0xFFFFFFFF
      {enemies_lo, enemies_hi} = elem(position(p, :bb), bxor(position(p, :side), @white))
      {t349, t350} = if(position(p, :side) == @white, do: (t8_lo = ((enemies_lo >>> 8) ||| (enemies_hi <<< 24)) &&& 0xFFFFFFFF; t8_hi = enemies_hi >>> 8; {((empty_lo >>> 8) ||| (empty_hi <<< 24) ||| ((t8_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t8_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF, (empty_hi >>> 8) ||| ((t8_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t8_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t9_lo = (enemies_lo <<< 8) &&& 0xFFFFFFFF; t9_hi = ((enemies_hi <<< 8) ||| (enemies_lo >>> 24)) &&& 0xFFFFFFFF; {((empty_lo <<< 8) ||| ((t9_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t9_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF, ((empty_hi <<< 8) ||| (empty_lo >>> 24) ||| ((t9_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t9_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF}))
      free_lo = t349
      free_hi = t350
      {t351, t352} = elem(position(p, :bb), position(p, :side) ||| @pawn)
      {t351 &&& bnot(free_lo), t352 &&& bnot(free_hi)}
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
    {t355, t356} = elem(position(p, :bb), position(p, :side) ||| @pawn)
    pawns_lo = t355 &&& bnot(context(c, :pinned_lo))
    pawns_hi = t356 &&& bnot(context(c, :pinned_hi))
    {n, own_lo, own_hi} =
      if position(p, :en_passant) == @no_square do
        white = position(p, :side) == @white
        {t357, t358} = elem(position(p, :bb), @white)
        {t359, t360} = elem(position(p, :bb), @black)
        empty_lo = bnot(t357 ||| t359) &&& 0xFFFFFFFF
        empty_hi = bnot(t358 ||| t360) &&& 0xFFFFFFFF
        {enemies_lo, enemies_hi} = elem(position(p, :bb), bxor(position(p, :side), @white))
        last_lo = if(white, do: 0, else: 0x000000FF)
        last_hi = if(white, do: 0xFF000000, else: 0)
        {t363, t364} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
        one_lo = t363 &&& empty_lo
        one_hi = t364 &&& empty_hi
        {t367, t368} = if(white, do: (t365 = one_lo &&& 0x00FF0000; {(t365 <<< 8) &&& 0xFFFFFFFF, t365 >>> 24}), else: (t366 = one_hi &&& 0x0000FF00; {(t366 <<< 24) &&& 0xFFFFFFFF, t366 >>> 8}))
        two_lo = t367 &&& empty_lo &&& context(c, :evade_lo)
        two_hi = t368 &&& empty_hi &&& context(c, :evade_hi)
        {t369, t370} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
        up_lo = t369
        up_hi = t370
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
    {t375, t376} = elem(position(p, :bb), @white)
    {t377, t378} = elem(position(p, :bb), @black)
    occ_lo = t375 ||| t377
    occ_hi = t376 ||| t378
    if context(c, :checks) == 0 do
      free_lo = bnot(context(c, :pinned_lo)) &&& 0xFFFFFFFF
      free_hi = bnot(context(c, :pinned_hi)) &&& 0xFFFFFFFF
      {t379, t380} = elem(position(p, :bb), us ||| @pawn)
      pawns_lo = t379 &&& free_lo
      pawns_hi = t380 &&& free_hi
      {t381, t382} = if(us == @white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
      if ((t381 &&& bnot(occ_lo)) ||| (t382 &&& bnot(occ_hi))) != 0 do
        @playing
      else
        {t383, t384} = elem(position(p, :bb), us ||| @knight)
        w_lo = t383 &&& free_lo
        w_hi = t384 &&& free_hi
        standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
      end
    else
      standing_next1(p, c, own_lo, own_hi)
    end
  end

  defp standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t385, t386} = knight_from(lsb(w_lo, w_hi))
      if ((t385 &&& bnot(own_lo)) ||| (t386 &&& bnot(own_hi))) != 0 do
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
    {t387, t388} = elem(position(p, :bb), us ||| @bishop)
    {t389, t390} = elem(position(p, :bb), us ||| @queen)
    w_lo = (t387 ||| t389) &&& free_lo
    w_hi = (t388 ||| t390) &&& free_hi
    standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
  end

  defp standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t391, t392} = bishop_from(lsb(w_lo, w_hi), occ_lo, occ_hi)
      if ((t391 &&& bnot(own_lo)) ||| (t392 &&& bnot(own_hi))) != 0 do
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
    {t393, t394} = elem(position(p, :bb), us ||| @rook)
    {t395, t396} = elem(position(p, :bb), us ||| @queen)
    w_lo = (t393 ||| t395) &&& free_lo
    w_hi = (t394 ||| t396) &&& free_hi
    standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi)
  end

  defp standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t397, t398} = rook_from(lsb(w_lo, w_hi), occ_lo, occ_hi)
      if ((t397 &&& bnot(own_lo)) ||| (t398 &&& bnot(own_hi))) != 0 do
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
    {t399, t400} = king_targets(p, c)
    if (t399 ||| t400) != 0 do
      @playing
    else
      if context(c, :checks) == 2 and position(p, :en_passant) == @no_square do
        @mated
      else
        {t401, t402} = stuck_pawns(p)
        rest_lo = own_lo &&& bnot(t401) &&& bnot(bit_lo(context(c, :king)))
        rest_hi = own_hi &&& bnot(t402) &&& bnot(bit_hi(context(c, :king)))
        standing_loop1(p, c, rest_lo, rest_hi)
      end
    end
  end

  defp standing_loop1(p, c, rest_lo, rest_hi) do
    if (rest_lo ||| rest_hi) != 0 do
      {t403, t404} = targets_of(p, lsb(rest_lo, rest_hi), c)
      if (t403 ||| t404) != 0 do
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
        {t405, t406} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {bxor(t405, bxor(f_lo, bit_lo(king_to))), bxor(t406, bxor(f_hi, bit_hi(king_to)))}))
        {t407, t408} = elem(position(p, :bb), rook)
        p = position(p, bb: put_elem(position(p, :bb), rook, {bxor(t407, bxor(t_lo, bit_lo(rook_to))), bxor(t408, bxor(t_hi, bit_hi(rook_to)))}))
        {t409, t410} = elem(position(p, :bb), us)
        p = position(p, bb: put_elem(position(p, :bb), us, {bxor(t409, bxor(bxor(bxor(f_lo, t_lo), bit_lo(king_to)), bit_lo(rook_to))), bxor(t410, bxor(bxor(bxor(f_hi, t_hi), bit_hi(king_to)), bit_hi(rook_to)))}))
        p = position(p, board: put_elem(position(p, :board), from, 0))
        p = position(p, board: put_elem(position(p, :board), to, 0))
        p = position(p, board: put_elem(position(p, :board), king_to, man))
        p = position(p, board: put_elem(position(p, :board), rook_to, rook))
        position(p, halfmove: halfmove + 1)
      else
        captured = elem(position(p, :board), to)
        p =
          if captured != 0 do
            {t411, t412} = elem(position(p, :bb), captured)
            p = position(p, bb: put_elem(position(p, :bb), captured, {bxor(t411, t_lo), bxor(t412, t_hi)}))
            {t413, t414} = elem(position(p, :bb), them)
            position(p, bb: put_elem(position(p, :bb), them, {bxor(t413, t_lo), bxor(t414, t_hi)}))
          else
            if (flags &&& @flag_en_passant) != 0 do
              {t415, t416} = elem(position(p, :bb), them ||| @pawn)
              t417 = bxor(to, 8)
              p = position(p, bb: put_elem(position(p, :bb), them ||| @pawn, {bxor(t415, bit_lo(t417)), bxor(t416, bit_hi(t417))}))
              {t418, t419} = elem(position(p, :bb), them)
              t420 = bxor(to, 8)
              p = position(p, bb: put_elem(position(p, :bb), them, {bxor(t418, bit_lo(t420)), bxor(t419, bit_hi(t420))}))
              position(p, board: put_elem(position(p, :board), bxor(to, 8), 0))
            else
              p
            end
          end
        now = if((flags &&& @flag_promotion) != 0, do: us ||| promotion, else: man)
        {t421, t422} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {bxor(t421, f_lo), bxor(t422, f_hi)}))
        {t423, t424} = elem(position(p, :bb), now)
        p = position(p, bb: put_elem(position(p, :bb), now, {bxor(t423, t_lo), bxor(t424, t_hi)}))
        {t425, t426} = elem(position(p, :bb), us)
        p = position(p, bb: put_elem(position(p, :bb), us, {bxor(t425, f_lo ||| t_lo), bxor(t426, f_hi ||| t_hi)}))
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

  # Twice the slots: the positions move into the other table, under a new generation.
  defp set_has(s, code), do: is_map_key(position_set(s, :tags), code)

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
    {t427, t428} = elem(position(p, :bb), mater ||| @rook)
    {t429, t430} = elem(position(p, :bb), mater ||| @queen)
    if (t427 ||| t429 ||| t428 ||| t430) != 0 do
      false
    else
      {knights_lo, knights_hi} = elem(position(p, :bb), mater ||| @knight)
      {bishops_lo, bishops_hi} = elem(position(p, :bb), mater ||| @bishop)
      if (knights_lo ||| bishops_lo ||| knights_hi ||| bishops_hi) == 0 do
        {t435, t436} = elem(position(p, :bb), mater ||| @pawn)
        (t435 ||| t436) == 0
      else
        {t437, t438} = elem(position(p, :bb), @white ||| @pawn)
        {t439, t440} = elem(position(p, :bb), @black ||| @pawn)
        if (t437 ||| t439 ||| t438 ||| t440) != 0 do
          false
        else
          {own_knights_lo, own_knights_hi} = elem(position(p, :bb), flagged ||| @knight)
          {own_bishops_lo, own_bishops_hi} = elem(position(p, :bb), flagged ||| @bishop)
          if (knights_lo ||| knights_hi) != 0 do
            (bishops_lo ||| bishops_hi) == 0 and not (((knights_lo &&& (knights_lo - 1)) ||| if(knights_lo != 0, do: knights_hi, else: knights_hi &&& (knights_hi - 1))) != 0) and ({t445, t446} = elem(position(p, :bb), flagged ||| @rook); (own_knights_lo ||| own_bishops_lo ||| t445 ||| own_knights_hi ||| own_bishops_hi ||| t446) == 0)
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
    t451 = ((dark_lo &&& (dark_lo - 1)) ||| if(dark_lo != 0, do: dark_hi, else: dark_hi &&& (dark_hi - 1))) != 0
    t452 = ((light_lo &&& (light_lo - 1)) ||| if(light_lo != 0, do: light_hi, else: light_hi &&& (light_hi - 1))) != 0
    {if(t451, do: 0x55AA55AA, else: 0) ||| if(t452, do: 0xAA55AA55, else: 0), if(t451, do: 0x55AA55AA, else: 0) ||| if(t452, do: 0xAA55AA55, else: 0)}
  end

  defp take_census(b, side, c) do
    c = census(c, side: side)
    {t453, t454} = elem(b, @white ||| @pawn)
    c = census(c, wp_lo: t453, wp_hi: t454)
    {t455, t456} = elem(b, @black ||| @pawn)
    c = census(c, bp_lo: t455, bp_hi: t456)
    {t457, t458} = elem(b, @white ||| @king)
    c = census(c, wk_lo: t457, wk_hi: t458)
    {t459, t460} = elem(b, @black ||| @king)
    c = census(c, bk_lo: t459, bk_hi: t460)
    {t461, t462} = elem(b, @white ||| @bishop)
    c = census(c, wb_lo: t461, wb_hi: t462)
    {t463, t464} = elem(b, @black ||| @bishop)
    c = census(c, bb_lo: t463, bb_hi: t464)
    {t465, t466} = twin_squares(census(c, :wb_lo), census(c, :wb_hi))
    c = census(c, w_twin_lo: t465, w_twin_hi: t466)
    {t467, t468} = twin_squares(census(c, :bb_lo), census(c, :bb_hi))
    census(c, b_twin_lo: t467, b_twin_hi: t468)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  defp net_catches(hits_lo, hits_hi, king_lo, king_hi, bishops_lo, bishops_hi, cone_lo, cone_hi, mater_lo, mater_hi, boxed_lo, boxed_hi, twins_lo, twins_hi) do
    {t469, t470} = zone(mater_lo, mater_hi)
    free_lo = bnot(cone_lo ||| boxed_lo ||| t469 ||| hits_lo) &&& 0xFFFFFFFF
    free_hi = bnot(cone_hi ||| boxed_hi ||| t470 ||| hits_hi) &&& 0xFFFFFFFF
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

  # The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
  # ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
  # enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
  # `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
  # squares it can never step to; block: squares a bishop's line never crosses.
  defp diagonal_meets(from, block_lo, block_hi, squares_lo, squares_hi) do
    {t472, t473} = bishop_from(from, block_lo, block_hi)
    ((t472 &&& squares_lo) ||| (t473 &&& squares_hi)) != 0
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
      {t476, t477} = king_from(k)
      if ((t476 &&& bnot(closed_lo)) ||| (t477 &&& bnot(closed_hi))) != 0 do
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
      {t478, t479} = if(white, do: (t14_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t14_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t14_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t14_lo >>> 1) &&& 0x7F7F7F7F), ((t14_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t14_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t15_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t15_hi = king_hi >>> 8; {((t15_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t15_lo >>> 1) &&& 0x7F7F7F7F), ((t15_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t15_hi >>> 1) &&& 0x7F7F7F7F)}))
      checking_lo = t478 &&& pawns_lo
      checking_hi = t479 &&& pawns_hi
      if (checking_lo ||| checking_hi) == 0 do
        {king_lo, king_hi}
      else
        {t480, t481} = king_from(lsb(king_lo, king_hi))
        {t482, t483} = if(not white, do: (t16_lo = (pawns_lo <<< 8) &&& 0xFFFFFFFF; t16_hi = ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t16_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t16_lo >>> 1) &&& 0x7F7F7F7F), ((t16_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t16_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t17_lo = ((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF; t17_hi = pawns_hi >>> 8; {((t17_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t17_lo >>> 1) &&& 0x7F7F7F7F), ((t17_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t17_hi >>> 1) &&& 0x7F7F7F7F)}))
        {t484, t485} = king_from(lsb(enemy_lo, enemy_hi))
        steps_lo = t480 &&& bnot(own_lo) &&& bnot(t482) &&& bnot(t484)
        steps_hi = t481 &&& bnot(own_hi) &&& bnot(t483) &&& bnot(t485)
        if (steps_lo ||| steps_hi) == 0 or ({t486, t487} = if(not white, do: (t18_lo = (checking_lo <<< 8) &&& 0xFFFFFFFF; t18_hi = ((checking_hi <<< 8) ||| (checking_lo >>> 24)) &&& 0xFFFFFFFF; {((t18_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t18_lo >>> 1) &&& 0x7F7F7F7F), ((t18_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t18_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t19_lo = ((checking_lo >>> 8) ||| (checking_hi <<< 24)) &&& 0xFFFFFFFF; t19_hi = checking_hi >>> 8; {((t19_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t19_lo >>> 1) &&& 0x7F7F7F7F), ((t19_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t19_hi >>> 1) &&& 0x7F7F7F7F)})); ((t486 &&& own_lo) ||| (t487 &&& own_hi)) != 0) do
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
    {t488, t489} = fill_north(wp_lo, wp_hi, bnot((bp_lo &&& bnot(wk_lo)) ||| frozen_lo) &&& 0xFFFFFFFF, bnot((bp_hi &&& bnot(wk_hi)) ||| frozen_hi) &&& 0xFFFFFFFF)
    t20_lo = t488
    t20_hi = t489
    {t490, t491} = fill_south(bp_lo, bp_hi, bnot((wp_lo &&& bnot(bk_lo)) ||| frozen_lo) &&& 0xFFFFFFFF, bnot((wp_hi &&& bnot(bk_hi)) ||| frozen_hi) &&& 0xFFFFFFFF)
    t21_lo = t490
    t21_hi = t491
    t492 = ((t20_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t20_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t21_lo &&& 0x000000FF) ||| ((t492 <<< 8) &&& t21_lo) ||| (t20_hi &&& 0xFF000000) ||| ((((((t20_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t20_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t492 >>> 24)) &&& t21_hi)) != 0 do
      {false, out}
    else
      {t495, t496} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
      near_white_lo = t495
      near_white_hi = t496
      {t499, t500} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
      near_black_lo = t499
      near_black_hi = t500
      {t503, t504} = if((frozen_lo ||| frozen_hi) == 0 and census(c, :side) == @white, do: check_seed(c), else: {wk_lo, wk_hi})
      w_seed_lo = t503
      w_seed_hi = t504
      {t507, t508} = if((frozen_lo ||| frozen_hi) == 0 and census(c, :side) == @black, do: check_seed(c), else: {bk_lo, bk_hi})
      b_seed_lo = t507
      b_seed_hi = t508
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
      t509 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t509 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t509 >>> 8)
      t510 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t510 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t510 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        lock_level_next1(c, out, wp_lo, wp_hi, bp_lo, bp_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi)
      else
        t22_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t22_hi = bf_hi >>> 8
        b_hits_lo = ((t22_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t22_lo >>> 1) &&& 0x7F7F7F7F)
        b_hits_hi = ((t22_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t22_hi >>> 1) &&& 0x7F7F7F7F)
        t23_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t23_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
        w_hits_lo = ((t23_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t23_lo >>> 1) &&& 0x7F7F7F7F)
        w_hits_hi = ((t23_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t23_hi >>> 1) &&& 0x7F7F7F7F)
        w_lo = w_king_lo
        w_hi = w_king_hi
        b_lo = b_king_lo
        b_hi = b_king_hi
        w_open_lo = bnot(wf_lo ||| b_hits_lo ||| near_black_lo) &&& 0xFFFFFFFF
        w_open_hi = bnot(wf_hi ||| b_hits_hi ||| near_black_hi) &&& 0xFFFFFFFF
        b_open_lo = bnot(bf_lo ||| w_hits_lo ||| near_white_lo) &&& 0xFFFFFFFF
        b_open_hi = bnot(bf_hi ||| w_hits_hi ||| near_white_hi) &&& 0xFFFFFFFF
        {t511, t512} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
        w_lo = t511
        w_hi = t512
        {t513, t514} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
        b_lo = t513
        b_hi = t514
        if (white_frozen and (w_lo != wk_lo or w_hi != wk_hi)) or (black_frozen and (b_lo != bk_lo or b_hi != bk_hi)) do
          {false, out}   # the frozen king can move
        else
          t24_lo = b_take_lo ||| b_lo
          t24_hi = b_take_hi ||| b_hi
          {t515, t516} = fill_south(t24_lo &&& bnot(b_wall_lo), t24_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
          bt_lo = (t24_lo ||| (t515 >>> 8) ||| (t516 <<< 24)) &&& 0xFFFFFFFF
          bt_hi = t24_hi ||| (t516 >>> 8)
          t25_lo = w_take_lo ||| w_lo
          t25_hi = w_take_hi ||| w_hi
          {t517, t518} = fill_north(t25_lo &&& bnot(w_wall_lo), t25_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
          wt_lo = (t25_lo ||| (t517 <<< 8)) &&& 0xFFFFFFFF
          wt_hi = (t25_hi ||| (t518 <<< 8) ||| (t517 >>> 24)) &&& 0xFFFFFFFF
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
              {t519, t520} = stalemate_guard(w_taken_lo, w_taken_hi, w_lo, w_hi, wf_lo ||| b_hits_lo, wf_hi ||| b_hits_hi, b_lo, b_hi, (census(c, :bb_lo) ||| census(c, :bb_hi)) != 0, block_lo, block_hi)
              wg_lo = t519
              wg_hi = t520
              {wg_lo, wg_hi}
            else
              {wg_lo, wg_hi}
            end
          {bg_lo, bg_hi} =
            if (census(c, :bb_lo) ||| census(c, :bb_hi)) == 0 and (b_taken_lo ||| b_taken_hi) != 0 and bp_lo == bf_lo and bp_hi == bf_hi do
              {t521, t522} = stalemate_guard(b_taken_lo, b_taken_hi, b_lo, b_hi, bf_lo ||| w_hits_lo, bf_hi ||| w_hits_hi, w_lo, w_hi, (census(c, :wb_lo) ||| census(c, :wb_hi)) != 0, block_lo, block_hi)
              bg_lo = t521
              bg_hi = t522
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
        t26_lo = ((b_fixed_lo >>> 8) ||| (b_fixed_hi <<< 24)) &&& 0xFFFFFFFF
        t26_hi = b_fixed_hi >>> 8
        w_open_lo = bnot(w_fixed_lo ||| ((t26_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t26_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo ||| (bp_lo &&& b_guard_lo)) &&& 0xFFFFFFFF
        w_open_hi = bnot(w_fixed_hi ||| ((t26_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t26_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi ||| (bp_hi &&& b_guard_hi)) &&& 0xFFFFFFFF
        t27_lo = (w_fixed_lo <<< 8) &&& 0xFFFFFFFF
        t27_hi = ((w_fixed_hi <<< 8) ||| (w_fixed_lo >>> 24)) &&& 0xFFFFFFFF
        b_open_lo = bnot(b_fixed_lo ||| ((t27_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t27_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo ||| (wp_lo &&& w_guard_lo)) &&& 0xFFFFFFFF
        b_open_hi = bnot(b_fixed_hi ||| ((t27_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t27_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi ||| (wp_hi &&& w_guard_hi)) &&& 0xFFFFFFFF
        w_king_lo = w_seed_lo
        w_king_hi = w_seed_hi
        b_king_lo = b_seed_lo
        b_king_hi = b_seed_hi
        {t523, t524} = fill_king(w_king_lo, w_king_hi, w_open_lo, w_open_hi)
        w_king_lo = t523
        w_king_hi = t524
        {t525, t526} = fill_king(b_king_lo, b_king_hi, b_open_lo, b_open_hi)
        b_king_lo = t525
        b_king_hi = t526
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
    t531 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t531 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t531 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, out}
    else
      if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
        open_lo = bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF
        open_hi = bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF
        {t532, t533} = fill_bishops(w_bish_lo, w_bish_hi, open_lo, open_hi)
        w_bish_lo = t532
        w_bish_hi = t533
        {t534, t535} = fill_bishops(b_bish_lo, b_bish_hi, open_lo, open_hi)
        b_bish_lo = t534
        b_bish_hi = t535
        t28_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF   # a bishop meets a pawn's path
        t28_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
        t29_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t29_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
        if (((((t28_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t28_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t29_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t29_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t28_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t28_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t29_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t29_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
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
    {t538, t539} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
    near_white_lo = t538
    near_white_hi = t539
    {t542, t543} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
    near_black_lo = t542
    near_black_hi = t543
    {t544, t545} = fill_north(wp_lo, wp_hi, bnot((bp_lo &&& bnot(family(g, :w_take_lo))) ||| wall_lo) &&& 0xFFFFFFFF, bnot((bp_hi &&& bnot(family(g, :w_take_hi))) ||| wall_hi) &&& 0xFFFFFFFF)
    t30_lo = t544
    t30_hi = t545
    {t546, t547} = fill_south(bp_lo, bp_hi, bnot((wp_lo &&& bnot(family(g, :b_take_lo))) ||| wall_lo) &&& 0xFFFFFFFF, bnot((wp_hi &&& bnot(family(g, :b_take_hi))) ||| wall_hi) &&& 0xFFFFFFFF)
    t31_lo = t546
    t31_hi = t547
    t548 = ((t30_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t30_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t31_lo &&& 0x000000FF) ||| ((t548 <<< 8) &&& t31_lo) ||| (t30_hi &&& 0xFF000000) ||| ((((((t30_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t30_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t548 >>> 24)) &&& t31_hi)) != 0 do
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
      t549 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t549 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t549 >>> 8)
      t550 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t550 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t550 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        family_level_next1(g, wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi)
      else
        w_lo = w_king_lo
        w_hi = w_king_hi
        b_lo = b_king_lo
        b_hi = b_king_hi
        t32_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t32_hi = bf_hi >>> 8
        w_open_lo = bnot(wf_lo ||| ((t32_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t32_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo) &&& 0xFFFFFFFF
        w_open_hi = bnot(wf_hi ||| ((t32_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t32_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi) &&& 0xFFFFFFFF
        t33_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t33_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
        b_open_lo = bnot(bf_lo ||| ((t33_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t33_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo) &&& 0xFFFFFFFF
        b_open_hi = bnot(bf_hi ||| ((t33_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t33_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi) &&& 0xFFFFFFFF
        {t551, t552} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
        w_lo = t551
        w_hi = t552
        {t553, t554} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
        b_lo = t553
        b_hi = t554
        if (white_frozen and (w_lo != wk_lo or w_hi != wk_hi)) or (black_frozen and (b_lo != bk_lo or b_hi != bk_hi)) do
          {false, g}
        else
          t34_lo = b_take_lo ||| b_lo
          t34_hi = b_take_hi ||| b_hi
          {t555, t556} = fill_south(t34_lo &&& bnot(b_wall_lo), t34_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
          bt_lo = (t34_lo ||| (t555 >>> 8) ||| (t556 <<< 24)) &&& 0xFFFFFFFF
          bt_hi = t34_hi ||| (t556 >>> 8)
          t35_lo = w_take_lo ||| w_lo
          t35_hi = w_take_hi ||| w_hi
          {t557, t558} = fill_north(t35_lo &&& bnot(w_wall_lo), t35_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
          wt_lo = (t35_lo ||| (t557 <<< 8)) &&& 0xFFFFFFFF
          wt_hi = (t35_hi ||| (t558 <<< 8) ||| (t557 >>> 24)) &&& 0xFFFFFFFF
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
    t563 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t563 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t563 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, g}
    else
      if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
        open_lo = bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF
        open_hi = bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF
        {t564, t565} = fill_bishops(w_bish_lo, w_bish_hi, open_lo, open_hi)
        w_bish_lo = t564
        w_bish_hi = t565
        {t566, t567} = fill_bishops(b_bish_lo, b_bish_hi, open_lo, open_hi)
        b_bish_lo = t566
        b_bish_hi = t567
        t36_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t36_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
        t37_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t37_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
        if (((((t36_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t36_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t37_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t37_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t36_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t36_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t37_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t37_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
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
    {t1292, g} = family_level(c, g, frozen_lo, frozen_hi)
    if not t1292 do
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
        {t1294, g} = family_proves(c, g, frozen_lo, frozen_hi, held_lo, held_hi, ask)
        ask = t1294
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
      {t573, t574} = if(state == 1, do: ({t569, t570} = elem(gap, i); {((t569 >>> 8) ||| (t570 <<< 24)) &&& 0xFFFFFFFF, t570 >>> 8}), else: ({t571, t572} = elem(gap, i); {(t571 <<< 8) &&& 0xFFFFFFFF, ((t572 <<< 8) ||| (t571 >>> 24)) &&& 0xFFFFFFFF}))
      pawn_lo = t573
      pawn_hi = t574
      rest = div(rest, 3)
      if state == 0 do
        {t575, t576} = elem(gap, i)
        g = family(g, wall_lo: family(g, :wall_lo) ||| t575)
        g = family(g, wall_hi: family(g, :wall_hi) ||| t576)
        {t577, t578} = elem(gap, i)
        {t579, t580} = elem(gap, i)
        held_lo = (held_lo ||| (t577 >>> 8) ||| (t578 <<< 24) ||| (t579 <<< 8)) &&& 0xFFFFFFFF
        held_hi = (held_hi ||| (t578 >>> 8) ||| (t580 <<< 8) ||| (t579 >>> 24)) &&& 0xFFFFFFFF
        families_prove_loop3(i + 1, k, sets, gap, f, g, held_lo, held_hi, rest)
      else
        g =
          if state == 1 do
            {t581, t582} = elem(gap, i)
            family(g, wp_lo: (family(g, :wp_lo) &&& bnot(pawn_lo)) ||| t581, wp_hi: (family(g, :wp_hi) &&& bnot(pawn_hi)) ||| t582)
          else
            {t583, t584} = elem(gap, i)
            family(g, bp_lo: (family(g, :bp_lo) &&& bnot(pawn_lo)) ||| t583, bp_hi: (family(g, :bp_hi) &&& bnot(pawn_hi)) ||| t584)
          end
        from = 6 * (f - state * elem(@power_of_3, i))
        {t585, t586} = Map.fetch!(sets, from)
        {t587, t588} = elem(gap, i)
        g = family(g, w_king_lo: family(g, :w_king_lo) ||| (t585 &&& bnot(t587)))
        g = family(g, w_king_hi: family(g, :w_king_hi) ||| (t586 &&& bnot(t588)))
        {t589, t590} = Map.fetch!(sets, from + 1)
        {t591, t592} = elem(gap, i)
        g = family(g, b_king_lo: family(g, :b_king_lo) ||| (t589 &&& bnot(t591)))
        g = family(g, b_king_hi: family(g, :b_king_hi) ||| (t590 &&& bnot(t592)))
        {t593, t594} = Map.fetch!(sets, from + 2)
        g = family(g, w_take_lo: family(g, :w_take_lo) ||| t593)
        g = family(g, w_take_hi: family(g, :w_take_hi) ||| t594)
        {t595, t596} = Map.fetch!(sets, from + 3)
        g = family(g, b_take_lo: family(g, :b_take_lo) ||| t595)
        g = family(g, b_take_hi: family(g, :b_take_hi) ||| t596)
        {t597, t598} = Map.fetch!(sets, from + 4)
        {t599, t600} = elem(gap, i)
        g = family(g, w_bish_lo: family(g, :w_bish_lo) ||| (t597 &&& bnot(t599)))
        g = family(g, w_bish_hi: family(g, :w_bish_hi) ||| (t598 &&& bnot(t600)))
        {t601, t602} = Map.fetch!(sets, from + 5)
        {t603, t604} = elem(gap, i)
        g = family(g, b_bish_lo: family(g, :b_bish_lo) ||| (t601 &&& bnot(t603)))
        g = family(g, b_bish_hi: family(g, :b_bish_hi) ||| (t602 &&& bnot(t604)))
        families_prove_loop3(i + 1, k, sets, gap, f, g, held_lo, held_hi, rest)
      end
    else
      {g, held_lo, held_hi}
    end
  end

  defp families_prove_loop1(i, gaps_lo, gaps_hi, k, gap) do
    if i < k do
      t568 = lsb(gaps_lo, gaps_hi)
      gap = put_elem(gap, i, {bit_lo(t568), bit_hi(t568)})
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
      {t1296, g} = family_level(c, g, frozen_lo, frozen_hi)
      if not t1296 do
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
    t1275 = false
    {s, t1275} =
      if rest != 0 do
        {t1295, s} = lock_level(c, frozen_lo, frozen_hi)
        t1275 = t1295
        {s, t1275}
      else
        {s, t1275}
      end
    if t1275, do: proven ||| (rest &&& bnot(net_leaks_to(c, s, rest))), else: proven
  end

  # Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  # another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  # it only stands in the way.
  Record.defrecordp(:boxes, wx_lo: 0, wx_hi: 0, bx_lo: 0, bx_hi: 0, w_steps_lo: 0, w_steps_hi: 0, b_steps_lo: 0, b_steps_hi: 0, wk_holds: false, bk_holds: false)

  # The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  defp boxed_steps(knights_lo, knights_hi, rooks_lo, rooks_hi, queens_lo, queens_hi, own_lo, own_hi) do
    straight_lo = rooks_lo ||| queens_lo
    straight_hi = rooks_hi ||| queens_hi
    t38_lo = ((queens_lo <<< 8) ||| (queens_lo >>> 8) ||| (queens_hi <<< 24)) &&& 0xFFFFFFFF
    t38_hi = ((queens_hi <<< 8) ||| (queens_lo >>> 24) ||| (queens_hi >>> 8)) &&& 0xFFFFFFFF
    steps_lo = (((straight_lo <<< 1) &&& 0xFEFEFEFE) ||| ((straight_lo >>> 1) &&& 0x7F7F7F7F) ||| (straight_lo <<< 8) ||| (straight_lo >>> 8) ||| (straight_hi <<< 24) ||| ((t38_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t38_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
    steps_hi = (((straight_hi <<< 1) &&& 0xFEFEFEFE) ||| ((straight_hi >>> 1) &&& 0x7F7F7F7F) ||| (straight_hi <<< 8) ||| (straight_lo >>> 24) ||| (straight_hi >>> 8) ||| ((t38_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t38_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
    if ((steps_lo &&& bnot(own_lo)) ||| (steps_hi &&& bnot(own_hi))) != 0 do
      {0, 0}
    else
      {steps_lo, steps_hi} = boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi)
      t607 = ((steps_lo &&& bnot(own_lo)) ||| (steps_hi &&& bnot(own_hi))) != 0
      {if(t607, do: 0, else: steps_lo), if(t607, do: 0, else: steps_hi)}
    end
  end

  defp boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi) do
    if (knights_lo ||| knights_hi) != 0 do
      {t605, t606} = knight_from(lsb(knights_lo, knights_hi))
      steps_lo = steps_lo ||| t605
      steps_hi = steps_hi ||| t606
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
      t608 = lsb(m_lo, m_hi)
      one_lo = bit_lo(t608)
      one_hi = bit_hi(t608)
      {m_lo, m_hi} = pop(m_lo, m_hi)
      t39_lo = ((one_lo <<< 8) ||| (one_lo >>> 8) ||| (one_hi <<< 24)) &&& 0xFFFFFFFF
      t39_hi = ((one_hi <<< 8) ||| (one_lo >>> 24) ||| (one_hi >>> 8)) &&& 0xFFFFFFFF
      if (((((t39_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t39_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(held_lo ||| last_lo)) ||| ((((t39_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t39_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(held_hi ||| last_hi))) != 0 do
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
    {t611, t612} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
    near_white_lo = t611
    near_white_hi = t612
    {t615, t616} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
    near_black_lo = t615
    near_black_hi = t616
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
    t639 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t639 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t639 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, out}
    else
      t640 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)   # a pawn can take one
      t641 = ((b_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((b_cone_hi >>> 1) &&& 0x7F7F7F7F)
      if (((t640 <<< 8) &&& bx_lo) ||| ((((((b_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((b_cone_lo >>> 1) &&& 0x7F7F7F7F)) >>> 8) ||| (t641 <<< 24)) &&& wx_lo) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t640 >>> 24)) &&& bx_hi) ||| ((t641 >>> 8) &&& wx_hi)) != 0 do
        {false, out}
      else
        if (white_frozen and (w_king_lo != wk_lo or w_king_hi != wk_hi)) or (black_frozen and (b_king_lo != bk_lo or b_king_hi != bk_hi)) do
          {false, out}
        else
          t44_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t44_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
          t45_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t45_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
          if (((((t44_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t44_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t45_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t45_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t44_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t44_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t45_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t45_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
            {false, out}
          else
            # does every step square stay held?
            {t642, t643} = still_bishops(census(c, :wb_lo), census(c, :wb_hi), w_fixed_lo ||| w_last_lo, w_fixed_hi ||| w_last_hi, b_king_lo ||| b_bish_lo, b_king_hi ||| b_bish_hi)
            t644 = white_frozen and boxes(x, :wk_holds)
            w_held_lo = w_fixed_lo ||| w_last_lo ||| t642 ||| if(t644, do: wk_lo, else: 0)
            w_held_hi = w_fixed_hi ||| w_last_hi ||| t643 ||| if(t644, do: wk_hi, else: 0)
            {t645, t646} = still_bishops(census(c, :bb_lo), census(c, :bb_hi), b_fixed_lo ||| b_last_lo, b_fixed_hi ||| b_last_hi, w_king_lo ||| w_bish_lo, w_king_hi ||| w_bish_hi)
            t647 = black_frozen and boxes(x, :bk_holds)
            b_held_lo = b_fixed_lo ||| b_last_lo ||| t645 ||| if(t647, do: bk_lo, else: 0)
            b_held_hi = b_fixed_hi ||| b_last_hi ||| t646 ||| if(t647, do: bk_hi, else: 0)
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
      t617 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t617 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t617 >>> 8)
      t618 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t618 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t618 >>> 24))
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
      t40_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
      t40_hi = bf_hi >>> 8
      w_open_lo = bnot(wf_lo ||| ((t40_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t40_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo ||| w_boxed_lo ||| w_still_lo) &&& 0xFFFFFFFF
      w_open_hi = bnot(wf_hi ||| ((t40_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t40_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi ||| w_boxed_hi ||| w_still_hi) &&& 0xFFFFFFFF
      t41_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
      t41_hi = (wf_hi <<< 8) ||| (wf_lo >>> 24)
      b_open_lo = bnot(bf_lo ||| ((t41_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t41_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo ||| b_boxed_lo ||| b_still_lo) &&& 0xFFFFFFFF
      b_open_hi = bnot(bf_hi ||| ((t41_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t41_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi ||| b_boxed_hi ||| b_still_hi) &&& 0xFFFFFFFF
      {t627, t628} = fill_king(w_lo, w_hi, w_open_lo, w_open_hi)
      w_lo = t627
      w_hi = t628
      {t629, t630} = fill_king(b_lo, b_hi, b_open_lo, b_open_hi)
      b_lo = t629
      b_hi = t630
      {t631, t632} = fill_bishops(wb_lo, wb_hi, open_lo, open_hi)
      wb_lo = t631
      wb_hi = t632
      {t633, t634} = fill_bishops(bb_lo, bb_hi, open_lo, open_hi)
      bb_lo = t633
      bb_hi = t634
      t42_lo = b_take_lo ||| b_lo
      t42_hi = b_take_hi ||| b_hi
      {t635, t636} = fill_south(t42_lo &&& bnot(b_wall_lo), t42_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
      bt_lo = (t42_lo ||| (t635 >>> 8) ||| (t636 <<< 24)) &&& 0xFFFFFFFF
      bt_hi = t42_hi ||| (t636 >>> 8)
      t43_lo = w_take_lo ||| w_lo
      t43_hi = w_take_hi ||| w_hi
      {t637, t638} = fill_north(t43_lo &&& bnot(w_wall_lo), t43_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
      wt_lo = (t43_lo ||| (t637 <<< 8)) &&& 0xFFFFFFFF
      wt_hi = (t43_hi ||| (t638 <<< 8) ||| (t637 >>> 24)) &&& 0xFFFFFFFF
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
    {t648, t649} = elem(b, @white ||| @rook)
    {t650, t651} = elem(b, @white ||| @queen)
    w_lo = t648 ||| t650
    w_hi = t649 ||| t651
    {t652, t653} = elem(b, @black ||| @rook)
    {t654, t655} = elem(b, @black ||| @queen)
    v_lo = t652 ||| t654
    v_hi = t653 ||| t655
    {t656, t657} = elem(b, @white)
    {t658, t659} = elem(b, @black)
    (((((w_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t656)) ||| ((((v_lo <<< 1) &&& 0xFEFEFEFE) ||| ((v_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t658)) ||| ((((w_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t657)) ||| ((((v_hi <<< 1) &&& 0xFEFEFEFE) ||| ((v_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t659))) != 0
  end

  # The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  defp boxed_test(b, side, castling, ask) do
    {wk_lo, wk_hi} = elem(b, @white ||| @king)
    {bk_lo, bk_hi} = elem(b, @black ||| @king)
    none_lo = 0
    none_hi = 0
    x = boxes()
    {t664, t665} = elem(b, @white ||| @knight)
    {t666, t667} = elem(b, @white ||| @rook)
    {t668, t669} = elem(b, @white ||| @queen)
    x = boxes(x, wx_lo: t664 ||| t666 ||| t668, wx_hi: t665 ||| t667 ||| t669)
    {t670, t671} = elem(b, @black ||| @knight)
    {t672, t673} = elem(b, @black ||| @rook)
    {t674, t675} = elem(b, @black ||| @queen)
    x = boxes(x, bx_lo: t670 ||| t672 ||| t674, bx_hi: t671 ||| t673 ||| t675, wk_holds: (castling &&& 3) == 0 and ({t676, t677} = elem(b, @white ||| @rook); t678 = wk_lo &&& 4; ((t676 &&& (((wk_lo &&& 0x00000040) >>> 1) ||| (t678 <<< 1))) ||| (t677 &&& (t678 >>> 31))) == 0), bk_holds: (castling &&& 12) == 0 and ({t679, t680} = elem(b, @black ||| @rook); t681 = bk_hi &&& 0x40000000; ((t679 &&& ((t681 &&& 0x1) <<< 31)) ||| (t680 &&& ((t681 >>> 1) ||| ((bk_hi &&& 0x04000000) <<< 1)))) == 0))
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    {t682, t683} = elem(b, @white ||| @knight)
    {t684, t685} = elem(b, @white ||| @rook)
    {t686, t687} = elem(b, @white ||| @queen)
    {t688, t689} = elem(b, @white)
    {t690, t691} = boxed_steps(t682, t683, t684, t685, t686, t687, t688 &&& bnot(if(boxes(x, :wk_holds), do: none_lo, else: wk_lo)), t689 &&& bnot(if(boxes(x, :wk_holds), do: none_hi, else: wk_hi)))
    x = boxes(x, w_steps_lo: t690, w_steps_hi: t691)
    if (boxes(x, :wx_lo) ||| boxes(x, :wx_hi)) != 0 and (boxes(x, :w_steps_lo) ||| boxes(x, :w_steps_hi)) == 0 do
      0
    else
      {t692, t693} = elem(b, @black ||| @knight)
      {t694, t695} = elem(b, @black ||| @rook)
      {t696, t697} = elem(b, @black ||| @queen)
      {t698, t699} = elem(b, @black)
      {t700, t701} = boxed_steps(t692, t693, t694, t695, t696, t697, t698 &&& bnot(if(boxes(x, :bk_holds), do: none_lo, else: bk_lo)), t699 &&& bnot(if(boxes(x, :bk_holds), do: none_hi, else: bk_hi)))
      x = boxes(x, b_steps_lo: t700, b_steps_hi: t701)
      if (boxes(x, :bx_lo) ||| boxes(x, :bx_hi)) != 0 and (boxes(x, :b_steps_lo) ||| boxes(x, :b_steps_hi)) == 0 do
        0
      else
        c = census()
        c = take_census(b, side, c)
        t46_lo = ((census(c, :wp_lo) <<< 8) ||| (census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& 0xFFFFFFFF
        t46_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24) ||| (census(c, :bp_hi) >>> 8)) &&& 0xFFFFFFFF
        held_lo = census(c, :wp_lo) ||| census(c, :bp_lo) ||| ((t46_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t46_lo >>> 1) &&& 0x7F7F7F7F)
        held_hi = census(c, :wp_hi) ||| census(c, :bp_hi) ||| ((t46_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t46_hi >>> 1) &&& 0x7F7F7F7F)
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
        {t703, t704} = if(i == 0, do: {0, 0}, else: (t702 = i == 1; {if(t702, do: wk_lo, else: bk_lo), if(t702, do: wk_hi, else: bk_hi)}))
        frozen_lo = t703
        frozen_hi = t704
        {t705, t706} = if(i == 1, do: {boxes(x, :wx_lo) ||| census(c, :wb_lo), boxes(x, :wx_hi) ||| census(c, :wb_hi)}, else: {boxes(x, :bx_lo) ||| census(c, :bb_lo), boxes(x, :bx_hi) ||| census(c, :bb_hi)})
        own_lo = t705
        own_hi = t706
        if (frozen_lo ||| frozen_hi) != 0 and ({t707, t708} = king_from(lsb(frozen_lo, frozen_hi)); ((t707 &&& bnot(held_lo ||| own_lo)) ||| (t708 &&& bnot(held_hi ||| own_hi))) != 0) do
          boxed_test_loop1(i + 1, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open)
        else
          {t1297, s} = boxed_level(c, x, frozen_lo, frozen_hi)
          if t1297 do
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
    {t717, t718} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
    up_lo = t717
    up_hi = t718
    {t719, t720} = if(not white, do: {(enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF, ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF, enemy_pawns_hi >>> 8})
    enemy_up_lo = t719
    enemy_up_hi = t720
    if ((enemy_up_lo &&& bnot(occ_lo)) ||| (enemy_up_hi &&& bnot(occ_hi))) != 0 and ((up_lo &&& bnot(occ_lo)) ||| (up_hi &&& bnot(occ_hi))) != 0 do
      false
    else
      {t721, t722} = if(white, do: (t47_lo = (pawns_lo <<< 8) &&& 0xFFFFFFFF; t47_hi = ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t47_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t47_lo >>> 1) &&& 0x7F7F7F7F), ((t47_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t47_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t48_lo = ((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF; t48_hi = pawns_hi >>> 8; {((t48_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t48_lo >>> 1) &&& 0x7F7F7F7F), ((t48_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t48_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t721
      hits_hi = t722
      {t723, t724} = if(not white, do: (t49_lo = (enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF; t49_hi = ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t49_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t49_lo >>> 1) &&& 0x7F7F7F7F), ((t49_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t49_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t50_lo = ((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF; t50_hi = enemy_pawns_hi >>> 8; {((t50_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t50_lo >>> 1) &&& 0x7F7F7F7F), ((t50_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t50_hi >>> 1) &&& 0x7F7F7F7F)}))
      enemy_hits_lo = t723
      enemy_hits_hi = t724
      if ((hits_lo &&& (enemy_pawns_lo ||| enemy_king_lo)) ||| (hits_hi &&& (enemy_pawns_hi ||| enemy_king_hi))) != 0 do
        false   # a capture is left
      else
        one_lo = up_lo &&& bnot(occ_lo)
        one_hi = up_hi &&& bnot(occ_hi)
        {t727, t728} = if(white, do: (t725 = one_lo &&& 0x00FF0000; {(t725 <<< 8) &&& 0xFFFFFFFF, t725 >>> 24}), else: (t726 = one_hi &&& 0x0000FF00; {(t726 <<< 24) &&& 0xFFFFFFFF, t726 >>> 8}))
        two_lo = t727 &&& bnot(occ_lo)
        two_hi = t728 &&& bnot(occ_hi)
        pushes_lo = one_lo ||| two_lo
        pushes_hi = one_hi ||| two_hi
        {near_lo, near_hi} = king_from(lsb(enemy_king_lo, enemy_king_hi))
        {t731, t732} = king_from(lsb(king_lo, king_hi))
        steps_lo = t731 &&& bnot(pawns_lo) &&& bnot(enemy_hits_lo) &&& bnot(near_lo)
        steps_hi = t732 &&& bnot(pawns_hi) &&& bnot(enemy_hits_hi) &&& bnot(near_hi)
        check = ((king_lo &&& enemy_hits_lo) ||| (king_hi &&& enemy_hits_hi)) != 0
        if check and (steps_lo ||| steps_hi) == 0 do
          false   # mated now
        else
          stays = (pushes_lo ||| pushes_hi) != 0 and not check   # a pawn moves instead: the king stays
          if (steps_lo ||| steps_hi) == 0 and not stays do
            true   # stalemate now
          else
            # next to the king wherever it goes
            {t735, t736} = if(stays, do: king_from(lsb(king_lo, king_hi)), else: {0xFFFFFFFF, 0xFFFFFFFF})
            covered_lo = t735
            covered_hi = t736
            m_lo = steps_lo
            m_hi = steps_hi
            {covered_lo, covered_hi} = mater_stuck_loop1(covered_lo, covered_hi, m_lo, m_hi)
            t739 = (steps_lo ||| steps_hi) == 0   # a pawn may be freed
            if ((enemy_up_lo &&& bnot(pawns_lo ||| enemy_pawns_lo ||| enemy_king_lo ||| if(t739, do: king_lo, else: 0))) ||| (enemy_up_hi &&& bnot(pawns_hi ||| enemy_pawns_hi ||| enemy_king_hi ||| if(t739, do: king_hi, else: 0)))) != 0 do
              false
            else
              if ((enemy_hits_lo &&& pawns_lo) ||| (enemy_hits_hi &&& pawns_hi)) != 0 do
                false   # or take one
              else
                # these pawns keep their attacks
                {t742, t743} = if(not white, do: (t740 = up_lo &&& occ_lo; {(t740 <<< 8) &&& 0xFFFFFFFF, (((up_hi &&& occ_hi) <<< 8) ||| (t740 >>> 24)) &&& 0xFFFFFFFF}), else: (t741 = up_hi &&& occ_hi; {(((up_lo &&& occ_lo) >>> 8) ||| (t741 <<< 24)) &&& 0xFFFFFFFF, t741 >>> 8}))
                blocked_lo = pawns_lo &&& t742
                blocked_hi = pawns_hi &&& t743
                {t744, t745} = if(white, do: (t51_lo = (blocked_lo <<< 8) &&& 0xFFFFFFFF; t51_hi = ((blocked_hi <<< 8) ||| (blocked_lo >>> 24)) &&& 0xFFFFFFFF; {((t51_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t51_lo >>> 1) &&& 0x7F7F7F7F), ((t51_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t51_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t52_lo = ((blocked_lo >>> 8) ||| (blocked_hi <<< 24)) &&& 0xFFFFFFFF; t52_hi = blocked_hi >>> 8; {((t52_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t52_lo >>> 1) &&& 0x7F7F7F7F), ((t52_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t52_hi >>> 1) &&& 0x7F7F7F7F)}))
                if ((near_lo &&& bnot(enemy_pawns_lo ||| t744 ||| covered_lo)) ||| (near_hi &&& bnot(enemy_pawns_hi ||| t745 ||| covered_hi))) != 0 do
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
      {t737, t738} = king_from(lsb(m_lo, m_hi))
      covered_lo = covered_lo &&& t737
      covered_hi = covered_hi &&& t738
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
    {t752, t753} = if(white, do: (t53_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t53_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t53_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t53_lo >>> 1) &&& 0x7F7F7F7F), ((t53_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t53_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t54_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t54_hi = king_hi >>> 8; {((t54_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t54_lo >>> 1) &&& 0x7F7F7F7F), ((t54_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t54_hi >>> 1) &&& 0x7F7F7F7F)}))
    checking_lo = t752 &&& enemies_lo
    checking_hi = t753 &&& enemies_hi
    {t754, t755} = king_from(lsb(king_lo, king_hi))
    {t756, t757} = if(not white, do: (t55_lo = (enemies_lo <<< 8) &&& 0xFFFFFFFF; t55_hi = ((enemies_hi <<< 8) ||| (enemies_lo >>> 24)) &&& 0xFFFFFFFF; {((t55_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t55_lo >>> 1) &&& 0x7F7F7F7F), ((t55_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t55_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t56_lo = ((enemies_lo >>> 8) ||| (enemies_hi <<< 24)) &&& 0xFFFFFFFF; t56_hi = enemies_hi >>> 8; {((t56_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t56_lo >>> 1) &&& 0x7F7F7F7F), ((t56_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t56_hi >>> 1) &&& 0x7F7F7F7F)}))
    {t758, t759} = elem(b, them ||| @king)
    {t760, t761} = king_from(lsb(t758, t759))
    step_lo = t754 &&& bnot(own_lo) &&& bnot(t756) &&& bnot(t760)
    step_hi = t755 &&& bnot(own_hi) &&& bnot(t757) &&& bnot(t761)
    if (step_lo ||| step_hi) == 0 or ((step_lo &&& (step_lo - 1)) ||| if(step_lo != 0, do: step_hi, else: step_hi &&& (step_hi - 1))) != 0 or ({t762, t763} = if(not white, do: (t57_lo = (checking_lo <<< 8) &&& 0xFFFFFFFF; t57_hi = ((checking_hi <<< 8) ||| (checking_lo >>> 24)) &&& 0xFFFFFFFF; {((t57_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t57_lo >>> 1) &&& 0x7F7F7F7F), ((t57_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t57_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t58_lo = ((checking_lo >>> 8) ||| (checking_hi <<< 24)) &&& 0xFFFFFFFF; t58_hi = checking_hi >>> 8; {((t58_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t58_lo >>> 1) &&& 0x7F7F7F7F), ((t58_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t58_hi >>> 1) &&& 0x7F7F7F7F)})); ((t762 &&& own_lo) ||| (t763 &&& own_hi)) != 0) do
      {false, after_}
    else
      after_ = b
      after_ = put_elem(after_, side ||| @king, {step_lo, step_hi})
      {t764, t765} = elem(b, side)
      after_ = put_elem(after_, side, {(t764 &&& bnot(king_lo)) ||| step_lo, (t765 &&& bnot(king_hi)) ||| step_hi})
      after_ = put_elem(after_, them ||| @pawn, {enemies_lo &&& bnot(step_lo), enemies_hi &&& bnot(step_hi)})
      {t766, t767} = elem(b, them)
      after_ = put_elem(after_, them, {t766 &&& bnot(step_lo), t767 &&& bnot(step_hi)})
      {true, after_}
    end
  end

  # One level: of the sides in open, those it leaves open.
  defp one_level(c, gaps_lo, gaps_hi, frozen_lo, frozen_hi, open) do
    if (gaps_lo ||| gaps_hi) != 0 do
      open &&& bnot(pairs_level(c, gaps_lo, gaps_hi, count(gaps_lo, gaps_hi), frozen_lo, frozen_hi, open))
    else
      {t1298, s} = lock_level(c, frozen_lo, frozen_hi)
      if not t1298, do: open, else: net_leaks_to(c, s, open)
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
        t59_lo = ((census(c, :wp_lo) <<< 8) ||| (census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& 0xFFFFFFFF
        t59_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24) ||| (census(c, :bp_hi) >>> 8)) &&& 0xFFFFFFFF
        held_lo = census(c, :wp_lo) ||| census(c, :bp_lo) ||| ((t59_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t59_lo >>> 1) &&& 0x7F7F7F7F)
        held_hi = census(c, :wp_hi) ||| census(c, :bp_hi) ||| ((t59_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t59_hi >>> 1) &&& 0x7F7F7F7F)
        {t768, t769} = king_from(lsb(census(c, :wk_lo), census(c, :wk_hi)))
        open =
          if ((t768 &&& bnot(held_lo)) ||| (t769 &&& bnot(held_hi))) == 0 do
            one_level(c, gaps_lo, gaps_hi, census(c, :wk_lo), census(c, :wk_hi), open)
          else
            open
          end
        open =
          if open != 0 and ({t770, t771} = king_from(lsb(census(c, :bk_lo), census(c, :bk_hi))); ((t770 &&& bnot(held_lo)) ||| (t771 &&& bnot(held_hi))) == 0) do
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
    {t772, t773} = elem(b, @white ||| @bishop)
    {t774, t775} = elem(b, @black ||| @bishop)
    bishops_lo = t772 ||| t774
    bishops_hi = t773 ||| t775
    {t776, t777} = elem(b, @white ||| @pawn)
    {t778, t779} = elem(b, @black ||| @pawn)
    {t780, t781} = elem(b, @white ||| @king)
    {t782, t783} = elem(b, @black ||| @king)
    simple_lo = t776 ||| t778 ||| t780 ||| t782 ||| bishops_lo
    simple_hi = t777 ||| t779 ||| t781 ||| t783 ||| bishops_hi
    {t784, t785} = elem(b, @white)
    {t786, t787} = elem(b, @black)
    if (t784 ||| t786) != simple_lo or (t785 ||| t787) != simple_hi do
      if(rook_or_queen_free(b), do: 0, else: boxed_test(b, side, castling, ask))
    else
      if (bishops_lo ||| bishops_hi) == 0 and ({t792, t793} = if(side == @white, do: ({t788, t789} = elem(b, side ||| @king); t60_lo = (t788 <<< 8) &&& 0xFFFFFFFF; t60_hi = ((t789 <<< 8) ||| (t788 >>> 24)) &&& 0xFFFFFFFF; {((t60_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t60_lo >>> 1) &&& 0x7F7F7F7F), ((t60_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t60_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t790, t791} = elem(b, side ||| @king); t61_lo = ((t790 >>> 8) ||| (t791 <<< 24)) &&& 0xFFFFFFFF; t61_hi = t791 >>> 8; {((t61_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t61_lo >>> 1) &&& 0x7F7F7F7F), ((t61_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t61_hi >>> 1) &&& 0x7F7F7F7F)})); {t794, t795} = elem(b, bxor(side, @white) ||| @pawn); ((t792 &&& t794) ||| (t793 &&& t795)) != 0) do
        after_ = Tuple.duplicate({0, 0}, 16)
        {t1299, after_} = forced_step(b, side, after_)
        if t1299, do: simple_test(after_, bxor(side, @white), ask), else: lock_board_next1(b, side, ask)
      else
        lock_board_next1(b, side, ask)
      end
    end
  end

  defp lock_board_next1(b, side, ask) do
    simple_test(b, side, ask)
  end

  defp lock_test(p, ask) do
    if(position(p, :en_passant) != @no_square, do: 0, else: lock_board(position(p, :bb), position(p, :side), position(p, :castling), ask))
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

  # ==== 9. The stuck mater and the stalemated side, move by move ====

  # Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
  # behind a double step just made (64: none). An en passant capture counts even where a pin along
  # the rank forbids it, so "none" is always right.
  defp can_move(b, mover, en_passant) do
    other = bxor(mover, @white)
    white = mover == @white
    {pawns_lo, pawns_hi} = elem(b, mover ||| @pawn)
    {king_lo, king_hi} = elem(b, mover ||| @king)
    {t808, t809} = elem(b, @white)
    {t810, t811} = elem(b, @black)
    occ_lo = t808 ||| t810
    occ_hi = t809 ||| t811
    k = lsb(king_lo, king_hi)
    {t812, t813} = king_from(k)
    {t814, t815} = elem(b, mover)
    steps_lo = t812 &&& bnot(t814)
    steps_hi = t813 &&& bnot(t815)
    if (steps_lo ||| steps_hi) != 0 and ({t816, t817} = attacks_of(b, other, occ_lo &&& bnot(king_lo), occ_hi &&& bnot(king_hi)); ((steps_lo &&& bnot(t816)) ||| (steps_hi &&& bnot(t817))) != 0) do
      true
    else
      if (pawns_lo ||| pawns_hi) == 0 do
        false
      else
        {t818, t819} = elem(b, other ||| @bishop)
        {t820, t821} = elem(b, other ||| @queen)
        bishops_lo = t818 ||| t820
        bishops_hi = t819 ||| t821
        {t822, t823} = elem(b, other ||| @rook)
        {t824, t825} = elem(b, other ||| @queen)
        rooks_lo = t822 ||| t824
        rooks_hi = t823 ||| t825
        {t826, t827} = if(white, do: (t64_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t64_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t64_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t64_lo >>> 1) &&& 0x7F7F7F7F), ((t64_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t64_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t65_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t65_hi = king_hi >>> 8; {((t65_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t65_lo >>> 1) &&& 0x7F7F7F7F), ((t65_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t65_hi >>> 1) &&& 0x7F7F7F7F)}))
        {t828, t829} = elem(b, other ||| @pawn)
        {t830, t831} = knight_from(k)
        {t832, t833} = elem(b, other ||| @knight)
        {t834, t835} = bishop_from(k, occ_lo, occ_hi)
        {t836, t837} = rook_from(k, occ_lo, occ_hi)
        checking_lo = (t826 &&& t828) ||| (t830 &&& t832) ||| (t834 &&& bishops_lo) ||| (t836 &&& rooks_lo)
        checking_hi = (t827 &&& t829) ||| (t831 &&& t833) ||| (t835 &&& bishops_hi) ||| (t837 &&& rooks_hi)
        if ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0 do
          false
        else
          {t840, t841} = if((checking_lo ||| checking_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: ({t838, t839} = between((k <<< 6) ||| lsb(checking_lo, checking_hi)); {t838 ||| checking_lo, t839 ||| checking_hi}))
          evade_lo = t840
          evade_hi = t841
          pinned_lo = 0
          pinned_hi = 0
          {t842, t843} = bishop_open(k)
          {t844, t845} = rook_open(k)
          snipers_lo = (t842 &&& bishops_lo) ||| (t844 &&& rooks_lo)
          snipers_hi = (t843 &&& bishops_hi) ||| (t845 &&& rooks_hi)
          {pinned_lo, pinned_hi} = can_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
          {t848, t849} = if(en_passant < 64, do: {bit_lo(en_passant), bit_hi(en_passant)}, else: {0, 0})
          passant_lo = t848
          passant_hi = t849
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
      {t850, t851} = if(white, do: {(pawn_lo <<< 8) &&& 0xFFFFFFFF, ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF, pawn_hi >>> 8})
      one_lo = t850 &&& bnot(occ_lo)
      one_hi = t851 &&& bnot(occ_hi)
      {t854, t855} = if(white, do: (t852 = one_lo &&& 0x00FF0000; {(t852 <<< 8) &&& 0xFFFFFFFF, t852 >>> 24}), else: (t853 = one_hi &&& 0x0000FF00; {(t853 <<< 24) &&& 0xFFFFFFFF, t853 >>> 8}))
      two_lo = t854 &&& bnot(occ_lo)
      two_hi = t855 &&& bnot(occ_hi)
      {t856, t857} = if(white, do: (t66_lo = (pawn_lo <<< 8) &&& 0xFFFFFFFF; t66_hi = ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF; {((t66_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t66_lo >>> 1) &&& 0x7F7F7F7F), ((t66_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t66_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t67_lo = ((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF; t67_hi = pawn_hi >>> 8; {((t67_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t67_lo >>> 1) &&& 0x7F7F7F7F), ((t67_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t67_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t856
      hits_hi = t857
      {t860, t861} = if(((pinned_lo &&& pawn_lo) ||| (pinned_hi &&& pawn_hi)) != 0, do: line_of((k <<< 6) ||| from), else: {0xFFFFFFFF, 0xFFFFFFFF})
      line_lo = t860
      line_hi = t861
      capture_lo = hits_lo &&& passant_lo &&& line_lo
      capture_hi = hits_hi &&& passant_hi &&& line_hi
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {t862, t863} = elem(b, other)
      if (((one_lo ||| two_lo ||| (hits_lo &&& t862)) &&& line_lo &&& evade_lo) ||| ((one_hi ||| two_hi ||| (hits_hi &&& t863)) &&& line_hi &&& evade_hi)) != 0 do
        true
      else
        # an en passant capture answers the check of the pawn it takes too
        if (capture_lo ||| capture_hi) != 0 and ((checking_lo ||| checking_hi) == 0 or ({t864, t865} = if(not white, do: {(capture_lo <<< 8) &&& 0xFFFFFFFF, ((capture_hi <<< 8) ||| (capture_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((capture_lo >>> 8) ||| (capture_hi <<< 24)) &&& 0xFFFFFFFF, capture_hi >>> 8}); ((t864 &&& checking_lo) ||| (evade_lo &&& capture_lo) ||| (t865 &&& checking_hi) ||| (evade_hi &&& capture_hi)) != 0)) do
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
      {t846, t847} = between((k <<< 6) ||| lsb(snipers_lo, snipers_hi))
      on_line_lo = t846 &&& occ_lo
      on_line_hi = t847 &&& occ_hi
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
    {t870, t871} = if(en_passant, do: if(mater == @white, do: {(t_lo <<< 8) &&& 0xFFFFFFFF, ((t_hi <<< 8) ||| (t_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((t_lo >>> 8) ||| (t_hi <<< 24)) &&& 0xFFFFFFFF, t_hi >>> 8}), else: ({t868, t869} = elem(b, mater); {t_lo &&& t868, t_hi &&& t869}))
    taken_lo = t870
    taken_hi = t871
    after_ = b
    {t872, t873} = elem(after_, side ||| kind)
    after_ = put_elem(after_, side ||| kind, {bxor(t872, bit_lo(from)), bxor(t873, bit_hi(from))})
    {t874, t875} = elem(after_, side)
    after_ = put_elem(after_, side, {bxor(t874, bit_lo(from) ||| t_lo), bxor(t875, bit_hi(from) ||| t_hi)})
    {t876, t877} = elem(after_, mater ||| @pawn)
    after_ = put_elem(after_, mater ||| @pawn, {t876 &&& bnot(taken_lo), t877 &&& bnot(taken_hi)})
    {t878, t879} = elem(after_, mater)
    after_ = put_elem(after_, mater, {t878 &&& bnot(taken_lo), t879 &&& bnot(taken_hi)})
    {t880, t881} = elem(after_, side ||| now)
    after_ = put_elem(after_, side ||| now, {t880 ||| t_lo, t881 ||| t_hi})
    if can_move(after_, mater, if(two, do: (from + to) >>> 1, else: 64)) do
      true
    else
      quiet and ({t882, t883} = elem(after_, @white); {t884, t885} = elem(after_, @black); {t886, t887} = attacks_of(after_, side, t882 ||| t884, t883 ||| t885); {t888, t889} = elem(after_, mater ||| @king); ((t886 &&& t888) ||| (t887 &&& t889)) != 0)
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
    {t898, t899} = elem(b, @white)
    {t900, t901} = elem(b, @black)
    occ_lo = t898 ||| t900
    occ_hi = t899 ||| t901
    {t902, t903} = elem(b, mater)
    if t902 != (enemy_pawns_lo ||| enemy_king_lo) or t903 != (enemy_pawns_hi ||| enemy_king_hi) do
      false
    else
      if (castling &&& if(white, do: 3, else: 12)) != 0 do
        false
      else
        {t904, t905} = if(not white, do: (t68_lo = (enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF; t68_hi = ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t68_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t68_lo >>> 1) &&& 0x7F7F7F7F), ((t68_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t68_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t69_lo = ((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF; t69_hi = enemy_pawns_hi >>> 8; {((t69_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t69_lo >>> 1) &&& 0x7F7F7F7F), ((t69_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t69_hi >>> 1) &&& 0x7F7F7F7F)}))
        enemy_hits_lo = t904
        enemy_hits_hi = t905
        if not quiet and ({t906, t907} = if(not white, do: {(enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF, ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF, enemy_pawns_hi >>> 8}); t70_lo = t906 &&& bnot(occ_lo); t70_hi = t907 &&& bnot(occ_hi); ((t70_lo &&& (t70_lo - 1)) ||| if(t70_lo != 0, do: t70_hi, else: t70_hi &&& (t70_hi - 1))) != 0 or (t71_lo = enemy_hits_lo &&& own_lo; t71_hi = enemy_hits_hi &&& own_hi; ((t71_lo &&& (t71_lo - 1)) ||| if(t71_lo != 0, do: t71_hi, else: t71_hi &&& (t71_hi - 1))) != 0)) do
          false
        else
          {t908, t909} = if(white, do: (t72_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t72_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t72_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t72_lo >>> 1) &&& 0x7F7F7F7F), ((t72_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t72_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t73_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t73_hi = king_hi >>> 8; {((t73_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t73_lo >>> 1) &&& 0x7F7F7F7F), ((t73_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t73_hi >>> 1) &&& 0x7F7F7F7F)}))
          checking_lo = t908 &&& enemy_pawns_lo
          checking_hi = t909 &&& enemy_pawns_hi
          check = (checking_lo ||| checking_hi) != 0
          twice = ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0
          any = false
          if twice and not quiet do
            false
          else
            # in check: the king's steps, and taking the checking pawn
            {t910, t911} = if(not check, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: {if(twice, do: 0, else: checking_lo), if(twice, do: 0, else: checking_hi)})
            allowed_lo = t910
            allowed_hi = t911
            k = lsb(king_lo, king_hi)
            {t912, t913} = king_from(k)
            {t914, t915} = king_from(lsb(enemy_king_lo, enemy_king_hi))
            targets_lo = t912 &&& bnot(own_lo) &&& bnot(enemy_hits_lo) &&& bnot(t914)
            targets_hi = t913 &&& bnot(own_hi) &&& bnot(enemy_hits_hi) &&& bnot(t915)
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
          {t918, t919} = knight_from(from)
          targets_lo = t918
          targets_hi = t919
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      {targets_lo, targets_hi} =
        if kind == @bishop or kind == @queen do
          {t920, t921} = bishop_from(from, occ_lo, occ_hi)
          targets_lo = targets_lo ||| t920
          targets_hi = targets_hi ||| t921
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      {targets_lo, targets_hi} =
        if kind == @rook or kind == @queen do
          {t922, t923} = rook_from(from, occ_lo, occ_hi)
          targets_lo = targets_lo ||| t922
          targets_hi = targets_hi ||| t923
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
    {t924, t925} = if(en_passant == @no_square, do: {0, 0}, else: {bit_lo(en_passant), bit_hi(en_passant)})
    passant_lo = t924
    passant_hi = t925
    {pawns_lo, pawns_hi} = elem(b, side ||| @pawn)
    {passant_lo, passant_hi} =
      if check and (twice or ({t928, t929} = if(not white, do: {(passant_lo <<< 8) &&& 0xFFFFFFFF, ((passant_hi <<< 8) ||| (passant_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((passant_lo >>> 8) ||| (passant_hi <<< 24)) &&& 0xFFFFFFFF, passant_hi >>> 8}); ((t928 &&& checking_lo) ||| (t929 &&& checking_hi)) == 0)) do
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
      {t932, t933} = if(white, do: (t930 = bit_lo(from); t74_lo = (t930 <<< 8) &&& 0xFFFFFFFF; t74_hi = ((bit_hi(from) <<< 8) ||| (t930 >>> 24)) &&& 0xFFFFFFFF; {((t74_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t74_lo >>> 1) &&& 0x7F7F7F7F), ((t74_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t74_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t931 = bit_hi(from); t75_lo = ((bit_lo(from) >>> 8) ||| (t931 <<< 24)) &&& 0xFFFFFFFF; t75_hi = t931 >>> 8; {((t75_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t75_lo >>> 1) &&& 0x7F7F7F7F), ((t75_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t75_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t932
      hits_hi = t933
      {t938, t939} = if(check, do: {0, 0}, else: ({t936, t937} = if(white, do: (t934 = bit_lo(from); {(t934 <<< 8) &&& 0xFFFFFFFF, ((bit_hi(from) <<< 8) ||| (t934 >>> 24)) &&& 0xFFFFFFFF}), else: (t935 = bit_hi(from); {((bit_lo(from) >>> 8) ||| (t935 <<< 24)) &&& 0xFFFFFFFF, t935 >>> 8})); {t936 &&& bnot(occ_lo), t937 &&& bnot(occ_hi)}))
      one_lo = t938
      one_hi = t939
      {t942, t943} = if(white, do: (t940 = one_lo &&& 0x00FF0000; {(t940 <<< 8) &&& 0xFFFFFFFF, t940 >>> 24}), else: (t941 = one_hi &&& 0x0000FF00; {(t941 <<< 24) &&& 0xFFFFFFFF, t941 >>> 8}))
      two_lo = t942 &&& bnot(occ_lo)
      two_hi = t943 &&& bnot(occ_hi)
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {t944, t945} = elem(b, mater)
      targets_lo = one_lo ||| two_lo ||| (hits_lo &&& t944 &&& allowed_lo) ||| (hits_lo &&& passant_lo)
      targets_hi = one_hi ||| two_hi ||| (hits_hi &&& t945 &&& allowed_hi) ||| (hits_hi &&& passant_hi)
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

  # The stuck mater, for the side to move.
  defp stuck_mater(p, flagged) do
    position(p, :side) == flagged and every_move_sticks(position(p, :bb), flagged, position(p, :castling), position(p, :en_passant), false, true)
  end

  # The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  # has none or more than one.
  defp only_move(b, side) do
    other = bxor(side, @white)
    move = -1
    white = side == @white
    {pawns_lo, pawns_hi} = elem(b, side ||| @pawn)
    {king_lo, king_hi} = elem(b, side ||| @king)
    {t950, t951} = elem(b, @white)
    {t952, t953} = elem(b, @black)
    occ_lo = t950 ||| t952
    occ_hi = t951 ||| t953
    k = lsb(king_lo, king_hi)
    {t954, t955} = king_from(k)
    {t956, t957} = elem(b, side)
    steps_lo = t954 &&& bnot(t956)
    steps_hi = t955 &&& bnot(t957)
    {steps_lo, steps_hi} =
      if (steps_lo ||| steps_hi) != 0 do
        {t958, t959} = attacks_of(b, other, occ_lo &&& bnot(king_lo), occ_hi &&& bnot(king_hi))
        steps_lo = steps_lo &&& bnot(t958)
        steps_hi = steps_hi &&& bnot(t959)
        {steps_lo, steps_hi}
      else
        {steps_lo, steps_hi}
      end
    if ((steps_lo &&& (steps_lo - 1)) ||| if(steps_lo != 0, do: steps_hi, else: steps_hi &&& (steps_hi - 1))) != 0 do
      -1
    else
      move = if (steps_lo ||| steps_hi) != 0, do: k ||| (lsb(steps_lo, steps_hi) <<< 6), else: move
      {t960, t961} = elem(b, other ||| @bishop)
      {t962, t963} = elem(b, other ||| @queen)
      bishops_lo = t960 ||| t962
      bishops_hi = t961 ||| t963
      {t964, t965} = elem(b, other ||| @rook)
      {t966, t967} = elem(b, other ||| @queen)
      rooks_lo = t964 ||| t966
      rooks_hi = t965 ||| t967
      {t968, t969} = if(white, do: (t76_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t76_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t76_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t76_lo >>> 1) &&& 0x7F7F7F7F), ((t76_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t76_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t77_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t77_hi = king_hi >>> 8; {((t77_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t77_lo >>> 1) &&& 0x7F7F7F7F), ((t77_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t77_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t970, t971} = elem(b, other ||| @pawn)
      {t972, t973} = knight_from(k)
      {t974, t975} = elem(b, other ||| @knight)
      {t976, t977} = bishop_from(k, occ_lo, occ_hi)
      {t978, t979} = rook_from(k, occ_lo, occ_hi)
      checking_lo = (t968 &&& t970) ||| (t972 &&& t974) ||| (t976 &&& bishops_lo) ||| (t978 &&& rooks_lo)
      checking_hi = (t969 &&& t971) ||| (t973 &&& t975) ||| (t977 &&& bishops_hi) ||| (t979 &&& rooks_hi)
      if ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0 do
        move
      else
        {t982, t983} = if((checking_lo ||| checking_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: ({t980, t981} = between((k <<< 6) ||| lsb(checking_lo, checking_hi)); {t980 ||| checking_lo, t981 ||| checking_hi}))
        evade_lo = t982
        evade_hi = t983
        pinned_lo = 0
        pinned_hi = 0
        {t984, t985} = bishop_open(k)
        {t986, t987} = rook_open(k)
        snipers_lo = (t984 &&& bishops_lo) ||| (t986 &&& rooks_lo)
        snipers_hi = (t985 &&& bishops_hi) ||| (t987 &&& rooks_hi)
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
      {t990, t991} = if(white, do: {(pawn_lo <<< 8) &&& 0xFFFFFFFF, ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF, pawn_hi >>> 8})
      one_lo = t990 &&& bnot(occ_lo)
      one_hi = t991 &&& bnot(occ_hi)
      {t994, t995} = if(white, do: (t992 = one_lo &&& 0x00FF0000; {(t992 <<< 8) &&& 0xFFFFFFFF, t992 >>> 24}), else: (t993 = one_hi &&& 0x0000FF00; {(t993 <<< 24) &&& 0xFFFFFFFF, t993 >>> 8}))
      two_lo = t994 &&& bnot(occ_lo)
      two_hi = t995 &&& bnot(occ_hi)
      {t996, t997} = if(white, do: (t78_lo = (pawn_lo <<< 8) &&& 0xFFFFFFFF; t78_hi = ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF; {((t78_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t78_lo >>> 1) &&& 0x7F7F7F7F), ((t78_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t78_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t79_lo = ((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF; t79_hi = pawn_hi >>> 8; {((t79_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t79_lo >>> 1) &&& 0x7F7F7F7F), ((t79_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t79_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t998, t999} = elem(b, other)
      targets_lo = (one_lo ||| two_lo ||| (t996 &&& t998)) &&& evade_lo
      targets_hi = (one_hi ||| two_hi ||| (t997 &&& t999)) &&& evade_hi
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {targets_lo, targets_hi} =
        if ((pinned_lo &&& pawn_lo) ||| (pinned_hi &&& pawn_hi)) != 0 do
          {t1000, t1001} = line_of((k <<< 6) ||| from)
          targets_lo = targets_lo &&& t1000
          targets_hi = targets_hi &&& t1001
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
      {t988, t989} = between((k <<< 6) ||| lsb(snipers_lo, snipers_hi))
      on_line_lo = t988 &&& occ_lo
      on_line_hi = t989 &&& occ_hi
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
    {t1002, t1003} = elem(b, flagged)
    {t1004, t1005} = elem(b, flagged ||| @pawn)
    {t1006, t1007} = elem(b, flagged ||| @king)
    if t1002 != (t1004 ||| t1006) or t1003 != (t1005 ||| t1007) do
      false
    else
      {t1008, t1009} = elem(b, mater ||| @knight)
      {t1010, t1011} = elem(b, mater ||| @rook)
      {t1012, t1013} = elem(b, mater ||| @queen)
      if (t1008 ||| t1010 ||| t1012 ||| t1009 ||| t1011 ||| t1013) != 0 do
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
            {t1014, t1015} = elem(after_, mater ||| @pawn)
            after_ = put_elem(after_, mater ||| @pawn, {t1014 &&& bnot(t_lo), t1015 &&& bnot(t_hi)})
            {t1016, t1017} = elem(after_, mater ||| @bishop)
            after_ = put_elem(after_, mater ||| @bishop, {t1016 &&& bnot(t_lo), t1017 &&& bnot(t_hi)})
            {t1018, t1019} = elem(after_, mater)
            after_ = put_elem(after_, mater, {t1018 &&& bnot(t_lo), t1019 &&& bnot(t_hi)})
            {t1020, t1021} = elem(b, flagged ||| @king)
            {t1022, t1023} = elem(b, flagged ||| @king)
            {t1024, t1025} = elem(after_, flagged ||| if(((t1022 &&& f_lo) ||| (t1023 &&& f_hi)) != 0, do: @king, else: @pawn))
            after_ = put_elem(after_, flagged ||| if(((t1020 &&& f_lo) ||| (t1021 &&& f_hi)) != 0, do: @king, else: @pawn), {bxor(t1024, f_lo ||| t_lo), bxor(t1025, f_hi ||| t_hi)})
            {t1026, t1027} = elem(after_, flagged)
            after_ = put_elem(after_, flagged, {bxor(t1026, f_lo ||| t_lo), bxor(t1027, f_hi ||| t_hi)})
            {t1028, t1029} = elem(b, flagged ||| @pawn)
            two = ((t1028 &&& f_lo) ||| (t1029 &&& f_hi)) != 0 and (to == from + 16 or from == to + 16)
            every_move_sticks(after_, mater, castling, if(two, do: (from + to) >>> 1, else: @no_square), true, true)
          end
        end
      end
    end
  end

  defp stalemated_side(p, flagged) do
    position(p, :en_passant) == @no_square and stalemated_on(position(p, :bb), position(p, :side), position(p, :castling), flagged)
  end

  # Of the sides in ask not yet in proven, those it proves, with proven.
  defp stalemated_sides(p, ask, proven) do
    open = ask &&& bnot(proven)
    proven = if (open &&& @ask_white) != 0 and stalemated_side(p, @white), do: proven ||| @ask_white, else: proven
    if (open &&& @ask_black) != 0 and stalemated_side(p, @black), do: proven ||| @ask_black, else: proven
  end

  # ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

  # Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
  # men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
  # (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
  # as if only the pawns stood on the board, and the king asked about helps.
  @max_left 40
  @far 63
  @exact_men 4

  # The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
  # on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
  @mater_king 7
  @other_king 0

  # The region of one pawn structure and one mater.
  Record.defrecordp(:region, started: false, wp_lo: 0, wp_hi: 0, bp_lo: 0, bp_hi: 0, mater: -1, helpers: 0, kings_lo: 0, kings_hi: 0, depth: 0,
    nets: {}, reach: %{}, hits: %{}, moves: %{}, fronts: %{}, gaps: %{})

  defp region_start(_), do: region(started: true)
  defp forget_places(r), do: region(r, gaps: %{})

  # The region of the pawns wp and bp, with nothing in its tables yet.
  # The region of the pawns wp and bp, with nothing in its tables yet.
  defp region_open(_, wp_lo, wp_hi, bp_lo, bp_hi, mater, helpers, depth) do
    {hits_lo, hits_hi} = if mater == @white, do: pawn_hits(wp_lo, wp_hi, true), else: pawn_hits(bp_lo, bp_hi, false)
    {own_lo, own_hi} = if mater == @white, do: {bp_lo, bp_hi}, else: {wp_lo, wp_hi}
    shut_lo = own_lo ||| hits_lo
    shut_hi = own_hi ||| hits_hi

    nets =
      for k <- 0..63 do
        {lo, hi} = king_from(k)
        flights = [k | squares(lo &&& bnot(shut_lo), hi &&& bnot(shut_hi))]
        net_lo = lo &&& bnot(shut_lo) ||| bit_lo(k)
        net_hi = hi &&& bnot(shut_hi) ||| bit_hi(k)
        {net_lo, net_hi, (1 <<< length(flights)) - 1, List.to_tuple(flights), Map.new(Enum.with_index(flights))}
      end

    region(
      started: true, wp_lo: wp_lo, wp_hi: wp_hi, bp_lo: bp_lo, bp_hi: bp_hi, mater: mater, helpers: helpers, depth: depth,
      kings_lo: bxor(wp_lo ||| bp_lo ||| hits_lo, 0xFFFFFFFF), kings_hi: bxor(wp_hi ||| bp_hi ||| hits_hi, 0xFFFFFFFF),
      nets: List.to_tuple(nets)
    )
  end

  defp squares(0, 0), do: []

  defp squares(lo, hi) do
    {rest_lo, rest_hi} = pop(lo, hi)
    [lsb(lo, hi) | squares(rest_lo, rest_hi)]
  end

  defp pawn_hits(lo, hi, white) do
    {up_lo, up_hi} =
      if white, do: {lo <<< 8, hi <<< 8 ||| lo >>> 24}, else: {lo >>> 8 ||| hi <<< 24, hi >>> 8}

    {(up_lo <<< 1 &&& 0xFEFEFEFE) ||| (up_lo >>> 1 &&& 0x7F7F7F7F), (up_hi <<< 1 &&& 0xFEFEFEFE) ||| (up_hi >>> 1 &&& 0x7F7F7F7F)}
  end

  # What a man attacks from a square, the pawns alone on the board.
  defp attack(r, index, sq) do
    case index do
      @knight -> knight_from(sq)
      @rook -> rook_from(sq, region(r, :wp_lo) ||| region(r, :bp_lo), region(r, :wp_hi) ||| region(r, :bp_hi))
      @bishop -> bishop_from(sq, region(r, :wp_lo) ||| region(r, :bp_lo), region(r, :wp_hi) ||| region(r, :bp_hi))
      @queen -> join(attack(r, @rook, sq), attack(r, @bishop, sq))
      _ -> king_from(sq)
    end
  end

  defp join({a, b}, {c, d}), do: {a ||| c, b ||| d}
  defp rows_made(r, row), do: is_map_key(region(r, :reach), row)

  # The rows of the tables for one man (index, on sq): the walk from its square, move by move.
  # The rows of the tables for one man (index, on sq): the walk from its square, move by move. Where it may stand and what
  # it may attack after at most m moves, and the moves it needs to each square.
  defp make_rows(r, index, sq) do
    open_lo = bnot(region(r, :wp_lo) ||| region(r, :bp_lo))
    open_hi = bnot(region(r, :wp_hi) ||| region(r, :bp_hi))

    {shut_lo, shut_hi} =   # a king never steps where a pawn attacks
      cond do
        index != @mater_king and index != @other_king -> {0, 0}
        (index == @mater_king) == (region(r, :mater) == @white) -> pawn_hits(region(r, :bp_lo), region(r, :bp_hi), false)
        true -> pawn_hits(region(r, :wp_lo), region(r, :wp_hi), true)
      end

    start = {bit_lo(sq), bit_hi(sq)}
    first = attack(r, index, sq)

    {_, _, moves, reach, hits} =
      Enum.reduce(1..region(r, :depth)//1, {start, first, %{sq => 0}, [start], [first]}, fn m, {{lo, hi}, {hits_lo, hits_hi}, moves, reach, hits} ->
        fresh_lo = hits_lo &&& open_lo &&& bnot(shut_lo) &&& bnot(lo)
        fresh_hi = hits_hi &&& open_hi &&& bnot(shut_hi) &&& bnot(hi)
        seen = {lo ||| fresh_lo, hi ||| fresh_hi}

        {now, moves} =
          Enum.reduce(squares(fresh_lo, fresh_hi), {{hits_lo, hits_hi}, moves}, fn to, {now, moves} ->
            {join(now, attack(r, index, to)), Map.put(moves, to, m)}
          end)

        {seen, now, moves, [seen | reach], [now | hits]}
      end)

    row = index * 64 + sq

    region(r,
      reach: Map.put(region(r, :reach), row, List.to_tuple(Enum.reverse(reach))),
      hits: Map.put(region(r, :hits), row, List.to_tuple(Enum.reverse(hits))),
      moves: Map.put(region(r, :moves), row, moves)
    )
  end

  # The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
  # The ways of one man to cover squares of the net on k, none better than another: {all it can cover, [{moves, squares}]}, the
  # cheapest first. A set of squares of the net is a number with a bit for each.
  defp make_front(r, row, k) do
    {index, sq} = {row >>> 6, row &&& 63}
    {net_lo, net_hi, _, _, slots} = elem(region(r, :nets), k)
    king = index == @mater_king
    # a man never stands on k, and the mater's king neither gives the check nor stands next to k
    {net_lo, net_hi} = if king, do: {net_lo &&& bnot(bit_lo(k)), net_hi &&& bnot(bit_hi(k))}, else: {net_lo, net_hi}
    {near_lo, near_hi} = if king, do: king_from(k), else: {0, 0}
    {useful_lo, useful_hi} = Enum.reduce(squares(net_lo, net_hi), {0, 0}, &join(&2, attack(r, index, &1)))
    useful_lo = useful_lo &&& bnot(near_lo ||| bit_lo(k))
    useful_hi = useful_hi &&& bnot(near_hi ||| bit_hi(k))

    {_, all, ways} =
      Enum.reduce(Enum.with_index(Tuple.to_list(Map.fetch!(region(r, :reach), index * 64 + sq))), {{0, 0}, 0, []}, fn {{lo, hi}, m}, {{old_lo, old_hi}, all, ways} ->
        {all, ways} =
          Enum.reduce(squares(lo &&& bnot(old_lo) &&& useful_lo, hi &&& bnot(old_hi) &&& useful_hi), {all, ways}, fn at, {all, ways} ->
            {hits_lo, hits_hi} = attack(r, index, at)
            mask = Enum.reduce(squares(hits_lo &&& net_lo, hits_hi &&& net_hi), 0, &(&2 ||| 1 <<< Map.fetch!(slots, &1)))

            if Enum.any?(ways, fn {_, way} -> (way &&& mask) == mask end),
              do: {all, ways},
              else: {all ||| mask, [{m, mask} | Enum.reject(ways, fn {cost, way} -> cost == m and (way &&& bnot(mask)) == 0 end)]}
          end)

        {{lo, hi}, all, ways}
      end)

    {all, Enum.reverse(ways)}
  end

  # The searches under a move rule (section 11 has the others): one region at a time.
  Record.defrecordp(:clock, regions: nil, region: 0, mater_index: Tuple.duplicate(0, 16), mater_square: Tuple.duplicate(0, 16), mater_men: 0, helper_index: Tuple.duplicate(0, 16), helper_square: Tuple.duplicate(0, 16), helpers: 0, king: 0, pushes: Tuple.duplicate({0, 0}, 2), pawns_hit: Tuple.duplicate({0, 0}, 2), prey: Tuple.duplicate({0, 0}, 2), pawn_takes: Tuple.duplicate(false, 2), victim: Tuple.duplicate(false, 16), found: %{}, found_count: 0, limit: 0, front: Tuple.duplicate(0, 16), beyond: Tuple.duplicate(0, 17))

  # Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
  # Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
  defp may_leave(open, helpers), do: (open &&& 1) == 0 and count32(open) <= helpers

  # Adds to what was found: `cost` moves of the mater's leave the squares `open` of the net uncovered. No way of `limit` moves or
  # more can add to it.
  defp add_gap({found, limit}, cost, open, helpers) do
    if not may_leave(open, helpers) or known(found, cost, open) do
      {found, limit}
    else
      found = Enum.reject(found, fn {c, o} -> c >= cost and (open &&& bnot(o)) == 0 end)
      {[{cost, open} | found], if(open == 0, do: cost, else: limit)}
    end
  end

  defp known([], _, _), do: false
  defp known([{c, o} | _], cost, open) when c <= cost and (o &&& bnot(open)) == 0, do: true
  defp known([_ | rest], cost, open), do: known(rest, cost, open)

  # Every way of these men to cover the net, after `cost` moves that cover `covered`. With each man's ways: all that he and the
  # men after him can cover.
  defp cover_net([{ways, beyond} | rest], whole, helpers, cost, covered, {found, _} = so_far) do
    best = whole &&& bnot(covered ||| beyond)

    cond do
      not may_leave(best, helpers) or known(found, cost, best) -> so_far
      rest == [] -> last_man(ways, whole, helpers, cost, covered, add_gap(so_far, cost, whole &&& bnot(covered), helpers))
      true -> next_way(ways, rest, whole, helpers, cost, covered, cover_net(rest, whole, helpers, cost, covered, so_far))
    end
  end

  defp last_man([{m, way} | ways], whole, helpers, cost, covered, {_, limit} = so_far) when cost + m < limit,
    do: last_man(ways, whole, helpers, cost, covered, add_gap(so_far, cost + m, whole &&& bnot(covered ||| way), helpers))

  defp last_man(_, _, _, _, _, so_far), do: so_far

  defp next_way([{m, way} | ways], rest, whole, helpers, cost, covered, {_, limit} = so_far) when cost + m < limit,
    do: next_way(ways, rest, whole, helpers, cost, covered, cover_net(rest, whole, helpers, cost + m, covered ||| way, so_far))

  defp next_way(_, _, _, _, _, _, so_far), do: so_far

  # Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
  # Every way to mate on k with the mater's men on these squares: [{the mater's moves, the squares left open for the helpers to
  # stand on}], the cheapest first.
  defp make_gaps(r, men, helpers, k) do
    {fronts, r} =
      Enum.map_reduce(men, r, fn row, r ->
        key = row * 64 + k

        case region(r, :fronts) do
          %{^key => front} -> {front, r}
          fronts -> front = make_front(r, row, k); {front, region(r, fronts: Map.put(fronts, key, front))}
        end
      end)

    {_, _, whole, _, _} = elem(region(r, :nets), k)
    depth = region(r, :depth)

    {found, _} =
      if length(men) <= @exact_men do
        {with_beyond, _} = List.foldr(fronts, {[], 0}, fn {all, ways}, {list, beyond} -> {[{ways, all ||| beyond} | list], all ||| beyond} end)
        cover_net(with_beyond, whole, helpers, 0, 0, {[], depth + 1})
      else   # with more men each square is counted alone: covered once some man covers it
        Enum.reduce(0..depth, {[], depth + 1}, fn m, so_far ->
          covered = for {_, ways} <- fronts, {cost, way} <- ways, cost <= m, reduce: 0, do: (all -> all ||| way)
          add_gap(so_far, m, whole &&& bnot(covered), helpers)
        end)
      end

    {Enum.sort(found), r}
  end

  # Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
  # Can these helpers stand on the squares `open` of the net on k within `left` moves in all?
  defp helpers_stand(_, _, _, 0, _), do: true

  defp helpers_stand(r, helpers, flights, open, left) do
    sq = elem(flights, lsb32(open))

    Enum.any?(helpers, fn row ->
      need = Map.get(Map.fetch!(region(r, :moves), row), sq, @far)
      need <= left and helpers_stand(r, List.delete(helpers, row), flights, open &&& (open - 1), left - need)
    end)
  end

  # Can the side asked about be mated within `left` plies?
  # Can the side asked about be mated within `left` plies?
  defp mate_in_time(c, p, left) do
    r = elem(clock(c, :regions), clock(c, :region))
    mater_moves = position(p, :side) == region(r, :mater)
    most = if mater_moves, do: (left + 1) >>> 1, else: left >>> 1   # the moves each side has
    own = if mater_moves, do: most - 1, else: most

    if most < 1 do
      {false, c}
    else
      men = rows(clock(c, :mater_index), clock(c, :mater_square), clock(c, :mater_men))
      helpers = rows(clock(c, :helper_index), clock(c, :helper_square), clock(c, :helpers))
      {checks, covered} =   # the squares some man may attack by then: any but the king, any
        Enum.reduce(men, {{0, 0}, {0, 0}}, fn row, {checks, covered} ->
          hits = elem(Map.fetch!(region(r, :hits), row), most)
          {if(row >>> 6 == @mater_king, do: checks, else: join(checks, hits)), join(covered, hits)}
        end)

      king = clock(c, :king)
      {lo, hi} = elem(Map.fetch!(region(r, :reach), @other_king * 64 + king), own)
      {checks_lo, checks_hi} = checks
      kings = squares(lo &&& region(r, :kings_lo) &&& checks_lo, hi &&& region(r, :kings_hi) &&& checks_hi)

      if kings == [] do
        {false, c}
      else
        known = Map.get(region(r, :gaps), men, %{})
        {answer, known2, r} = mated_on(kings, r, men, helpers, king, covered, most, own, known)
        r = if known2 === known, do: r, else: region(r, gaps: Map.put(region(r, :gaps), men, known2))
        {answer, clock(c, regions: put_elem(clock(c, :regions), clock(c, :region), r))}
      end
    end
  end

  defp rows(index, square, n), do: for(j <- 0..(n - 1)//1, do: elem(index, j) * 64 + elem(square, j))

  # known: for each king's square met with the mater's men so, the ways to mate there.
  defp mated_on([], r, _, _, _, _, _, _, known), do: {false, known, r}

  defp mated_on([k | kings], r, men, helpers, king, {covered_lo, covered_hi} = covered, most, own, known) do
    {net_lo, net_hi, _, flights, _} = elem(region(r, :nets), k)
    open = count(net_lo &&& bnot(covered_lo), net_hi &&& bnot(covered_hi))

    if open > length(helpers) do
      mated_on(kings, r, men, helpers, king, covered, most, own, known)
    else
      {gaps, known, r} =
        case known do
          %{^k => gaps} -> {gaps, known, r}
          _ -> {gaps, r} = make_gaps(r, men, length(helpers), k); {gaps, Map.put(known, k, gaps), r}
        end

      spare = own - Map.fetch!(Map.fetch!(region(r, :moves), @other_king * 64 + king), k)

      if Enum.any?(gaps, fn {cost, open} -> cost <= most and helpers_stand(r, helpers, flights, open, spare) end),
        do: {true, known, r},
        else: mated_on(kings, r, men, helpers, king, covered, most, own, known)
    end
  end

  # Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
  defp exit_in_time(c, p, left) do
    r = elem(clock(c, :regions), clock(c, :region))
    us = position(p, :side) >>> 3
    if position(p, :en_passant) != @no_square do
      true
    else
      if left >= 2 and ({t1030, t1031} = elem(clock(c, :pushes), 0); {t1032, t1033} = elem(clock(c, :pushes), 1); (t1030 ||| t1032 ||| t1031 ||| t1033) != 0 or elem(clock(c, :pawn_takes), 0) or elem(clock(c, :pawn_takes), 1)) do
        true
      else
        {t1034, t1035} = elem(clock(c, :pushes), us)
        {t1036, t1037} = elem(position(p, :bb), @white)
        {t1038, t1039} = elem(position(p, :bb), @black)
        if ((t1034 &&& bnot(t1036 ||| t1038)) ||| (t1035 &&& bnot(t1037 ||| t1039))) != 0 or elem(clock(c, :pawn_takes), us) do
          true
        else
          exit_in_time_loop1(0, c, left, r, us)
        end
      end
    end
  end

  defp exit_in_time_loop1(by, c, left, r, us) do
    if by < 2 do
      # the moves of the side that takes, and those of the other one before the last of them
      most = if(by == us, do: (left + 1) >>> 1, else: left >>> 1)
      other = if(by == us, do: most - 1, else: most)
      if most < 1 do
        exit_in_time_loop1(by + 1, c, left, r, us)
      else
        mater = (by <<< 3) == region(r, :mater)
        met_lo = 0   # where a man worth taking may stand by then
        met_hi = 0
        men_taken = if(mater, do: clock(c, :helpers), else: clock(c, :mater_men))
        men_taking = if(mater, do: clock(c, :mater_men), else: clock(c, :helpers))
        {met_lo, met_hi} = exit_in_time_loop2(0, c, r, by, other, mater, met_lo, met_hi, men_taken)
        {t1042, t1043} = elem(clock(c, :pawns_hit), by)
        if ((met_lo &&& t1042) ||| (met_hi &&& t1043)) != 0 do
          true
        else
          exit_in_time_loop3(0, c, left, r, us, by, most, mater, met_lo, met_hi, men_taking)
        end
      end
    else
      false
    end
  end

  defp exit_in_time_loop3(j, c, left, r, us, by, most, mater, met_lo, met_hi, men_taking) do
    if j < men_taking do
      index = if(mater, do: elem(clock(c, :mater_index), j), else: elem(clock(c, :helper_index), j))
      sq = if(mater, do: elem(clock(c, :mater_square), j), else: elem(clock(c, :helper_square), j))
      row = index * 64 + sq
      {t1044, t1045} = elem(Map.fetch!(region(r, :reach), row), most)
      if ((t1044 &&& met_lo &&& bnot(bit_lo(sq))) ||| (t1045 &&& met_hi &&& bnot(bit_hi(sq)))) != 0 or ({t1046, t1047} = elem(Map.fetch!(region(r, :hits), row), most - 1); {t1048, t1049} = elem(clock(c, :prey), by); ((t1046 &&& t1048) ||| (t1047 &&& t1049)) != 0) do
        true
      else
        exit_in_time_loop3(j + 1, c, left, r, us, by, most, mater, met_lo, met_hi, men_taking)
      end
    else
      exit_in_time_next1(c, left, r, us, by, most, mater, met_lo, met_hi)
    end
  end

  defp exit_in_time_next1(c, left, r, us, by, most, mater, met_lo, met_hi) do
    if not mater do
      {t1050, t1051} = elem(Map.fetch!(region(r, :reach), clock(c, :king)), most)
      if ((t1050 &&& met_lo &&& bnot(bit_lo(clock(c, :king)))) ||| (t1051 &&& met_hi &&& bnot(bit_hi(clock(c, :king))))) != 0 or ({t1052, t1053} = elem(Map.fetch!(region(r, :hits), clock(c, :king)), most - 1); {t1054, t1055} = elem(clock(c, :prey), by); ((t1052 &&& t1054) ||| (t1053 &&& t1055)) != 0) do
        true
      else
        exit_in_time_loop1(by + 1, c, left, r, us)
      end
    else
      exit_in_time_loop1(by + 1, c, left, r, us)
    end
  end

  defp exit_in_time_loop2(j, c, r, by, other, mater, met_lo, met_hi, men_taken) do
    if j < men_taken do
      index = if(mater, do: elem(clock(c, :helper_index), j), else: elem(clock(c, :mater_index), j))
      sq = if(mater, do: elem(clock(c, :helper_square), j), else: elem(clock(c, :mater_square), j))
      if index != @mater_king and elem(clock(c, :victim), if(by == 0, do: @white, else: @black) ||| index) do
        {t1040, t1041} = elem(Map.fetch!(region(r, :reach), index * 64 + sq), other)
        met_lo = met_lo ||| t1040
        met_hi = met_hi ||| t1041
        exit_in_time_loop2(j + 1, c, r, by, other, mater, met_lo, met_hi, men_taken)
      else
        exit_in_time_loop2(j + 1, c, r, by, other, mater, met_lo, met_hi, men_taken)
      end
    else
      {met_lo, met_hi}
    end
  end

  # Can a mate or an exit still come in the `left` plies before the rule ends the game?
  defp in_time(c, p, left) do
    {t1056, t1057} = elem(position(p, :bb), region(elem(clock(c, :regions), clock(c, :region)), :mater))
    {t1058, t1059} = elem(position(p, :bb), region(elem(clock(c, :regions), clock(c, :region)), :mater) ||| @pawn)
    mater_lo = t1056 &&& bnot(t1058)
    mater_hi = t1057 &&& bnot(t1059)
    {t1060, t1061} = elem(position(p, :bb), bxor(region(elem(clock(c, :regions), clock(c, :region)), :mater), @white))
    {t1062, t1063} = elem(position(p, :bb), bxor(region(elem(clock(c, :regions), clock(c, :region)), :mater), @white) ||| @pawn)
    others_lo = t1060 &&& bnot(t1062)
    others_hi = t1061 &&& bnot(t1063)
    c = clock(c, mater_men: 0)
    c = in_time_loop1(c, p, mater_lo, mater_hi)
    c = clock(c, helpers: 0)
    c = in_time_loop2(c, p, others_lo, others_hi)
    t1276 = true
    {c, t1276} =
      if not exit_in_time(c, p, left) do
        {t1302, c} = mate_in_time(c, p, left)
        t1276 = t1302
        {c, t1276}
      else
        {c, t1276}
      end
    {t1276, c}
  end

  defp in_time_loop2(c, p, others_lo, others_hi) do
    if (others_lo ||| others_hi) != 0 do
      sq = lsb(others_lo, others_hi)
      kind = elem(position(p, :board), sq) &&& 7
      {others_lo, others_hi} = pop(others_lo, others_hi)
      kind = if kind == @king, do: @other_king, else: kind
      c =
        if not rows_made(elem(clock(c, :regions), clock(c, :region)), kind * 64 + sq) do
          t1301 = make_rows(elem(clock(c, :regions), clock(c, :region)), kind, sq)
          clock(c, regions: put_elem(clock(c, :regions), clock(c, :region), t1301))
        else
          c
        end
      if kind == @other_king do
        c = clock(c, king: sq)
        in_time_loop2(c, p, others_lo, others_hi)
      else
        c = clock(c, helper_index: put_elem(clock(c, :helper_index), clock(c, :helpers), kind))
        c = clock(c, helper_square: put_elem(clock(c, :helper_square), clock(c, :helpers), sq))
        c = clock(c, helpers: clock(c, :helpers) + 1)
        in_time_loop2(c, p, others_lo, others_hi)
      end
    else
      c
    end
  end

  defp in_time_loop1(c, p, mater_lo, mater_hi) do
    if (mater_lo ||| mater_hi) != 0 do
      sq = lsb(mater_lo, mater_hi)
      kind = elem(position(p, :board), sq) &&& 7
      {mater_lo, mater_hi} = pop(mater_lo, mater_hi)
      kind = if kind == @king, do: @mater_king, else: kind
      c =
        if not rows_made(elem(clock(c, :regions), clock(c, :region)), kind * 64 + sq) do
          t1300 = make_rows(elem(clock(c, :regions), clock(c, :region)), kind, sq)
          clock(c, regions: put_elem(clock(c, :regions), clock(c, :region), t1300))
        else
          c
        end
      c = clock(c, mater_index: put_elem(clock(c, :mater_index), clock(c, :mater_men), kind))
      c = clock(c, mater_square: put_elem(clock(c, :mater_square), clock(c, :mater_men), sq))
      c = clock(c, mater_men: clock(c, :mater_men) + 1)
      in_time_loop1(c, p, mater_lo, mater_hi)
    else
      c
    end
  end

  # Does taking this man leave the mater without the material to mate?
  defp dead_without(p, mater, man) do
    {t1064, t1065} = elem(position(p, :bb), mater ||| @queen)
    q = count(t1064, t1065)
    {t1066, t1067} = elem(position(p, :bb), mater ||| @rook)
    r = count(t1066, t1067)
    {t1068, t1069} = elem(position(p, :bb), mater ||| @bishop)
    b = count(t1068, t1069)
    {t1070, t1071} = elem(position(p, :bb), mater ||| @knight)
    n = count(t1070, t1071)
    {t1072, t1073} = elem(position(p, :bb), mater ||| @pawn)
    pawns = count(t1072, t1073)
    {t1074, t1075} = elem(position(p, :bb), bxor(mater, @white))
    others = count(t1074, t1075) - 1
    {q, r, b, n, pawns, others} =
      if (man &&& @white) != mater do
        others = others - 1
        {q, r, b, n, pawns, others}
      else
        if (man &&& 7) == @pawn do
          pawns = pawns - 1
          {q, r, b, n, pawns, others}
        else
          if (man &&& 7) == @knight do
            n = n - 1
            {q, r, b, n, pawns, others}
          else
            if (man &&& 7) == @bishop do
              b = b - 1
              {q, r, b, n, pawns, others}
            else
              if (man &&& 7) == @rook do
                r = r - 1
                {q, r, b, n, pawns, others}
              else
                q = q - 1
                {q, r, b, n, pawns, others}
              end
            end
          end
        end
      end
    if q + r + b + n + pawns == 0, do: true, else: pawns == 0 and q + r == 0 and b + n <= 1 and others == 0
  end

  # Gets the clock ready for a search from p.
  defp clock_open(c, p, mater, left) do
    {wp_lo, wp_hi} = elem(position(p, :bb), @white ||| @pawn)
    {bp_lo, bp_hi} = elem(position(p, :bb), @black ||| @pawn)
    pawns_lo = wp_lo ||| bp_lo
    pawns_hi = wp_hi ||| bp_hi
    other = bxor(mater, @white)
    {t1080, t1081} = elem(position(p, :bb), other)
    {t1082, t1083} = elem(position(p, :bb), other ||| @pawn)
    helpers = count(t1080 &&& bnot(t1082), t1081 &&& bnot(t1083)) - 1
    depth = (left + 1) >>> 1
    c =
      if not region(elem(clock(c, :regions), mater >>> 3), :started) do
        t1303 = region_start(elem(clock(c, :regions), mater >>> 3))
        clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, t1303))
      else
        c
      end
    c = clock(c, region: mater >>> 3)
    c =
      if region(elem(clock(c, :regions), mater >>> 3), :mater) != mater or region(elem(clock(c, :regions), mater >>> 3), :wp_lo) != wp_lo or region(elem(clock(c, :regions), mater >>> 3), :wp_hi) != wp_hi or region(elem(clock(c, :regions), mater >>> 3), :bp_lo) != bp_lo or region(elem(clock(c, :regions), mater >>> 3), :bp_hi) != bp_hi or region(elem(clock(c, :regions), mater >>> 3), :depth) < depth do
        t1304 = region_open(elem(clock(c, :regions), mater >>> 3), wp_lo, wp_hi, bp_lo, bp_hi, mater, helpers, depth)
        clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, t1304))
      else
        if region(elem(clock(c, :regions), mater >>> 3), :helpers) != helpers do
          c = clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, region(elem(clock(c, :regions), mater >>> 3), helpers: helpers)))
          t1305 = forget_places(elem(clock(c, :regions), mater >>> 3))
          clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, t1305))
        else
          c
        end
      end
    clock_open_loop1(0, c, p, mater, wp_lo, wp_hi, bp_lo, bp_hi, pawns_lo, pawns_hi)
  end

  defp clock_open_loop1(i, c, p, mater, wp_lo, wp_hi, bp_lo, bp_hi, pawns_lo, pawns_hi) do
    if i < 2 do
      white = i == 1
      own_lo = if(white, do: wp_lo, else: bp_lo)
      own_hi = if(white, do: wp_hi, else: bp_hi)
      enemies_lo = if(white, do: bp_lo, else: wp_lo)
      enemies_hi = if(white, do: bp_hi, else: wp_hi)
      enemy_pawn = if(white, do: @black ||| @pawn, else: @white ||| @pawn)
      worth = (enemies_lo ||| enemies_hi) != 0 and not dead_without(p, mater, enemy_pawn)
      {t1084, t1085} = if(white, do: {(own_lo <<< 8) &&& 0xFFFFFFFF, ((own_hi <<< 8) ||| (own_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((own_lo >>> 8) ||| (own_hi <<< 24)) &&& 0xFFFFFFFF, own_hi >>> 8})
      c = clock(c, pushes: put_elem(clock(c, :pushes), i, {t1084 &&& bnot(pawns_lo), t1085 &&& bnot(pawns_hi)}))
      {t1086, t1087} = if(white, do: (t88_lo = (own_lo <<< 8) &&& 0xFFFFFFFF; t88_hi = ((own_hi <<< 8) ||| (own_lo >>> 24)) &&& 0xFFFFFFFF; {((t88_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t88_lo >>> 1) &&& 0x7F7F7F7F), ((t88_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t88_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t89_lo = ((own_lo >>> 8) ||| (own_hi <<< 24)) &&& 0xFFFFFFFF; t89_hi = own_hi >>> 8; {((t89_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t89_lo >>> 1) &&& 0x7F7F7F7F), ((t89_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t89_hi >>> 1) &&& 0x7F7F7F7F)}))
      c = clock(c, pawns_hit: put_elem(clock(c, :pawns_hit), i, {t1086, t1087}))
      c = clock(c, prey: put_elem(clock(c, :prey), i, {if(worth, do: enemies_lo, else: 0), if(worth, do: enemies_hi, else: 0)}))
      {t1088, t1089} = elem(clock(c, :pawns_hit), i)
      {t1090, t1091} = elem(clock(c, :prey), i)
      c = clock(c, pawn_takes: put_elem(clock(c, :pawn_takes), i, ((t1088 &&& t1090) ||| (t1089 &&& t1091)) != 0))
      c = clock_open_loop2(@queen, c, p, mater, i)
      clock_open_loop1(i + 1, c, p, mater, wp_lo, wp_hi, bp_lo, bp_hi, pawns_lo, pawns_hi)
    else
      c
    end
  end

  defp clock_open_loop2(kind, c, p, mater, i) do
    if kind <= @bishop do
      man = (i <<< 3) ||| kind
      {t1092, t1093} = elem(position(p, :bb), man)
      c = clock(c, victim: put_elem(clock(c, :victim), man, (t1092 ||| t1093) != 0 and not dead_without(p, mater, man)))
      clock_open_loop2(kind + 1, c, p, mater, i)
    else
      c
    end
  end

  # ==== 11. The searches ====

  # The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  # to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  # met before, and where the static tests prove the side.
  @domino_plies 3
  @domino_moves 10
  @deep_plies 9
  @deep_moves 5000
  @rule_moves 200000

  # What a proof rests on, or why there is none.
  @material 0
  @lock 1
  @domino 2
  @stuck 3
  @deep 4
  @rules 5
  @mate 6
  @horizon 7
  @budget 8
  @nothing 9
  @reason_names {"material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""}

  # The memory of the searches; one is enough for any number of them, one after another.
  Record.defrecordp(:search, position: nil, code: {nil}, seen: nil, flagged: 0, budget: 0, failure: 0, budgets: Tuple.duplicate(0, 2), failures: Tuple.duplicate(0, 2), dead: 0, drawn: nil, use_drawn: false, heed_drawn: false, clock: nil, rule_position: nil, rule_seen: nil, rule_dead: nil, rule_targets: %{}, rule_from: %{}, rule_flagged: 0, rule_budget: 0, rule_failure: 0, move_rule: 0, bounded: false, moves: 0)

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
    if search(s, :heed_drawn) and set_has(search(s, :drawn), elem(search(s, :code), 0)) do
      {true, s}   # the repetition rule ends the game
    else
      {t1306, t1307} = set_put(search(s, :seen), elem(search(s, :code), 0), 0)
      s = search(s, seen: t1307)
      if t1306 >= 0 do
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
              {s, t1277} =
                if stands == @mated and position(search(s, :position), :side) == search(s, :flagged) do
                  {t1309, s} = fails(s, @mate)
                  t1277 = t1309
                  {s, t1277}
                else
                  t1277 = true
                  {s, t1277}
                end
              {t1277, s}
            end
          else
            c = look(search(s, :position))
            checked = context(c, :checks) > 0 and (t90 = search(s, :position); {t1098, t1099} = if(position(t90, :side) == @white, do: ({t1094, t1095} = elem(position(t90, :bb), position(t90, :side) ||| @king); t91_lo = (t1094 <<< 8) &&& 0xFFFFFFFF; t91_hi = ((t1095 <<< 8) ||| (t1094 >>> 24)) &&& 0xFFFFFFFF; {((t91_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t91_lo >>> 1) &&& 0x7F7F7F7F), ((t91_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t91_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t1096, t1097} = elem(position(t90, :bb), position(t90, :side) ||| @king); t92_lo = ((t1096 >>> 8) ||| (t1097 <<< 24)) &&& 0xFFFFFFFF; t92_hi = t1097 >>> 8; {((t92_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t92_lo >>> 1) &&& 0x7F7F7F7F), ((t92_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t92_hi >>> 1) &&& 0x7F7F7F7F)})); {t1100, t1101} = elem(position(t90, :bb), bxor(position(t90, :side), @white) ||| @pawn); ((t1098 &&& t1100) ||| (t1099 &&& t1101)) != 0)
            any = false
            {t1102, t1103} = elem(position(search(s, :position), :bb), position(search(s, :position), :side))
            {t1104, t1105} = stuck_pawns(search(s, :position))
            own_lo = t1102 &&& bnot(t1104)
            own_hi = t1103 &&& bnot(t1105)
            domino_loop1(s, depth, c, checked, any, own_lo, own_hi)
          end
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
        t1312 = make(search(s, :position), from ||| (to <<< 6) ||| (flags <<< 12), elem(@promotions, i))
        s = search(s, position: t1312)
        {t1313, s} = domino(s, depth - 1, if(position(search(s, :position), :en_passant) == @no_square, do: next, else: 0))
        ok = t1313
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
    {s, t1278} =
      if not any and position(search(s, :position), :side) == search(s, :flagged) and context(c, :checks) > 0 do
        {t1310, s} = fails(s, @mate)
        t1278 = t1310
        {s, t1278}
      else
        t1278 = true
        {s, t1278}
      end
    {t1278, s}
  end

  # The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
  # stands as before when it is done.
  defp run(s, flagged, plies, budget) do
    t1314 = set_clear(search(s, :seen))
    s = search(s, seen: t1314)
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
    {t1316, t1317} = set_put(search(s, :seen), elem(search(s, :code), 0), live)
    s = search(s, seen: t1317)
    met = t1316
    if met >= 0 do
      live = live &&& bnot(met)
      if live == 0 do
        s
      else
        t1320 = set_tag(search(s, :seen), elem(search(s, :code), 0), met ||| live)
        s = search(s, seen: t1320)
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
        checked = context(c, :checks) > 0 and (t93 = search(s, :position); {t1112, t1113} = if(position(t93, :side) == @white, do: ({t1108, t1109} = elem(position(t93, :bb), position(t93, :side) ||| @king); t94_lo = (t1108 <<< 8) &&& 0xFFFFFFFF; t94_hi = ((t1109 <<< 8) ||| (t1108 >>> 24)) &&& 0xFFFFFFFF; {((t94_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t94_lo >>> 1) &&& 0x7F7F7F7F), ((t94_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t94_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t1110, t1111} = elem(position(t93, :bb), position(t93, :side) ||| @king); t95_lo = ((t1110 >>> 8) ||| (t1111 <<< 24)) &&& 0xFFFFFFFF; t95_hi = t1111 >>> 8; {((t95_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t95_lo >>> 1) &&& 0x7F7F7F7F), ((t95_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t95_hi >>> 1) &&& 0x7F7F7F7F)})); {t1114, t1115} = elem(position(t93, :bb), bxor(position(t93, :side), @white) ||| @pawn); ((t1112 &&& t1114) ||| (t1113 &&& t1115)) != 0)
        any = false
        {t1116, t1117} = elem(position(search(s, :position), :bb), position(search(s, :position), :side))
        {t1118, t1119} = stuck_pawns(search(s, :position))
        own_lo = t1116 &&& bnot(t1118)
        own_hi = t1117 &&& bnot(t1119)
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
      {t1318, s} = pay(s, live)
      live = t1318
      if live == 0 do
        s
      else
        undo = search(s, :position)
        t1319 = make(search(s, :position), from ||| (to <<< 6) ||| (flags <<< 12), elem(@promotions, i))
        s = search(s, position: t1319)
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
      {t1321, s} = run(s, if(ask == @ask_white, do: @white, else: @black), plies, budget)
      proven = t1321
      s = search(s, failures: put_elem(search(s, :failures), ask >>> 1, search(s, :failure)))
      {if(proven, do: ask, else: 0), s}
    else
      t1322 = set_clear(search(s, :seen))
      s = search(s, seen: t1322)
      s = search(s, budgets: put_elem(search(s, :budgets), 0, budget))
      s = search(s, budgets: put_elem(search(s, :budgets), 1, budget))
      s = search(s, failures: put_elem(search(s, :failures), 0, @nothing))
      s = search(s, failures: put_elem(search(s, :failures), 1, @nothing))
      s = search(s, dead: 0)
      s = domino_both(s, plies, ask, 0)
      {ask &&& bnot(search(s, :dead)), s}
    end
  end

  # The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
  defp exit_is_dead(s) do
    p = search(s, :rule_position)
    flagged = search(s, :rule_flagged)
    s = search(s, code: put_elem(search(s, :code), 0, code_of(p)))
    if set_has(search(s, :rule_dead), elem(search(s, :code), 0)) do
      {true, s}
    else
      proven = static_tests(p, if(flagged == @white, do: @ask_white, else: @ask_black), @test_both) != 0 or stalemated_side(p, flagged)
      {s, proven} =
        if not proven do
          s = search(s, position: p)
          {t1323, s} = run(s, flagged, @domino_plies, @domino_moves)
          proven = t1323
          s = search(s, rule_budget: search(s, :rule_budget) - (@domino_moves - search(s, :budget)))
          if not proven and search(s, :failure) != @mate do
            proven = stuck_mater(p, flagged)
            if not proven do
              {t1324, s} = run(s, flagged, @deep_plies, @deep_moves)
              proven = t1324
              s = search(s, rule_budget: search(s, :rule_budget) - (@deep_moves - search(s, :budget)))
              {s, proven}
            else
              {s, proven}
            end
          else
            {s, proven}
          end
        else
          {s, proven}
        end
      if not proven do
        {false, s}
      else
        s = search(s, code: put_elem(search(s, :code), 0, code_of(p)))
        {_, t1326} = set_put(search(s, :rule_dead), elem(search(s, :code), 0), 0)
        s = search(s, rule_dead: t1326)
        {true, s}
      end
    end
  end

  # Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
  defp rule_move(s, ply, move, is_exit) do
    choices = if(((move >>> 12) &&& @flag_promotion) != 0, do: 4, else: 1)
    rule_move_loop1(0, s, ply, move, is_exit, choices)
  end

  defp rule_move_loop1(i, s, ply, move, is_exit, choices) do
    if i < choices do
      if search(s, :rule_budget) <= 0 do
        s = search(s, rule_failure: @budget)
        {true, s}
      else
        s = search(s, rule_budget: search(s, :rule_budget) - 1)
        undo = search(s, :rule_position)
        t1327 = make(search(s, :rule_position), move, elem(@promotions, i))
        s = search(s, rule_position: t1327)
        hit = false
        {s, hit} =
          if position(search(s, :rule_position), :side) == search(s, :rule_flagged) and in_check(search(s, :rule_position)) and standing(search(s, :rule_position)) == @mated do
            s = search(s, rule_failure: @mate)
            hit = true
            {s, hit}
          else
            if not is_exit do
              {t1328, s} = rule_hits(s, ply + 1)
              hit = t1328
              {s, hit}
            else
              {t1329, s} = exit_is_dead(s)
              if not t1329 do
                s = search(s, rule_failure: @horizon)
                hit = true
                {s, hit}
              else
                {s, hit}
              end
            end
          end
        s = search(s, rule_position: undo)
        if hit, do: {true, s}, else: rule_move_loop1(i + 1, s, ply, move, is_exit, choices)
      end
    else
      {false, s}
    end
  end

  # The search under a move rule: depth first through the region, the exits of each position first, cut where the
  # rule or repetition ends the game and where the clock's bound says that nothing can come in time.
  defp rule_hits(s, ply) do
    s = search(s, code: put_elem(search(s, :code), 0, code_of(search(s, :rule_position))))
    if search(s, :use_drawn) and set_has(search(s, :drawn), elem(search(s, :code), 0)) do
      {false, s}
    else
      {t1330, t1331} = set_put(search(s, :rule_seen), elem(search(s, :code), 0), position(search(s, :rule_position), :halfmove))
      s = search(s, rule_seen: t1331)
      met = t1330
      if met >= 0 do
        if met <= position(search(s, :rule_position), :halfmove) do
          {false, s}
        else
          t1336 = set_tag(search(s, :rule_seen), elem(search(s, :code), 0), position(search(s, :rule_position), :halfmove))
          s = search(s, rule_seen: t1336)
          rule_hits_next1(s, ply)
        end
      else
        rule_hits_next1(s, ply)
      end
    end
  end

  defp rule_hits_next1(s, ply) do
    left = search(s, :move_rule) - position(search(s, :rule_position), :halfmove)
    if left <= 0 do
      {false, s}
    else
      t1279 = false
      {s, t1279} =
        if search(s, :bounded) do
          {t1332, t1333} = in_time(search(s, :clock), search(s, :rule_position), left)
          s = search(s, clock: t1333)
          t1279 = not t1332
          {s, t1279}
        else
          {s, t1279}
        end
      if t1279 do
        {false, s}
      else
        c = look(search(s, :rule_position))
        n = 16 * ply
        {t1122, t1123} = elem(position(search(s, :rule_position), :bb), position(search(s, :rule_position), :side))
        {t1124, t1125} = stuck_pawns(search(s, :rule_position))
        own_lo = t1122 &&& bnot(t1124)
        own_hi = t1123 &&& bnot(t1125)
        {enemies_lo, enemies_hi} = elem(position(search(s, :rule_position), :bb), bxor(position(search(s, :rule_position), :side), @white))
        {s, n} = rule_hits_loop1(s, c, n, own_lo, own_hi)
        rule_hits_loop4(16 * ply, s, ply, n, enemies_lo, enemies_hi)
      end
    end
  end

  defp rule_hits_loop4(i, s, ply, n, enemies_lo, enemies_hi) do
    if i < n do
      from = Map.fetch!(search(s, :rule_from), i)
      kind = elem(position(search(s, :rule_position), :board), from) &&& 7
      {t1134, t1135} = if(kind == @pawn, do: Map.fetch!(search(s, :rule_targets), i), else: ({t1132, t1133} = Map.fetch!(search(s, :rule_targets), i); {t1132 &&& enemies_lo, t1133 &&& enemies_hi}))
      targets_lo = t1134
      targets_hi = t1135
      rule_hits_loop5(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi)
    else
      rule_hits_next2(s, ply, n, enemies_lo, enemies_hi)
    end
  end

  defp rule_hits_loop5(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      {t1335, s} = rule_move(s, ply, from ||| (to <<< 6) ||| (flags_of(search(s, :rule_position), kind, from, to) <<< 12), true)
      if t1335 do
        {true, s}
      else
        rule_hits_loop5(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi)
      end
    else
      rule_hits_loop4(i + 1, s, ply, n, enemies_lo, enemies_hi)
    end
  end

  defp rule_hits_next2(s, ply, n, enemies_lo, enemies_hi) do
    rule_hits_loop2(16 * ply, s, ply, n, enemies_lo, enemies_hi)
  end

  defp rule_hits_loop2(i, s, ply, n, enemies_lo, enemies_hi) do
    if i < n do
      from = Map.fetch!(search(s, :rule_from), i)
      kind = elem(position(search(s, :rule_position), :board), from) &&& 7
      {t1138, t1139} = if(kind == @pawn, do: {0, 0}, else: ({t1136, t1137} = Map.fetch!(search(s, :rule_targets), i); {t1136 &&& bnot(enemies_lo), t1137 &&& bnot(enemies_hi)}))
      targets_lo = t1138
      targets_hi = t1139
      rule_hits_loop3(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi)
    else
      {false, s}
    end
  end

  defp rule_hits_loop3(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      {t1334, s} = rule_move(s, ply, from ||| (to <<< 6) ||| (flags_of(search(s, :rule_position), kind, from, to) <<< 12), false)
      if t1334 do
        {true, s}
      else
        rule_hits_loop3(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi)
      end
    else
      rule_hits_loop2(i + 1, s, ply, n, enemies_lo, enemies_hi)
    end
  end

  defp rule_hits_loop1(s, c, n, own_lo, own_hi) do
    if (own_lo ||| own_hi) != 0 do
      from = lsb(own_lo, own_hi)
      {own_lo, own_hi} = pop(own_lo, own_hi)
      s = search(s, rule_from: Map.put(search(s, :rule_from), n, from))
      {t1128, t1129} = targets_of(search(s, :rule_position), from, c)
      s = search(s, rule_targets: Map.put(search(s, :rule_targets), n, {t1128, t1129}))
      n = n + 1
      rule_hits_loop1(s, c, n, own_lo, own_hi)
    else
      {s, n}
    end
  end

  # The searches again under the rules, for a side they left open without them (first: why the first one failed). True
  # when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
  defp run_rules(s, p, flagged, move_rule, first) do
    proven = false
    {s, proven} =
      if move_rule > 0 and position(p, :halfmove) + @max_left >= move_rule do
        stands = standing(p)
        s = search(s, rule_position: p)
        t1337 = set_clear(search(s, :rule_seen))
        s = search(s, rule_seen: t1337)
        t1338 = set_clear(search(s, :rule_dead))
        s = search(s, rule_dead: t1338)
        s = search(s, rule_flagged: flagged, rule_budget: @rule_moves, rule_failure: @nothing, move_rule: move_rule, bounded: position(p, :castling) == 0)
        {s, proven} =
          if stands != @playing do
            proven = position(p, :side) != flagged or stands == @stalemated
            if not proven do
              s = search(s, rule_failure: @mate)
              {s, proven}
            else
              {s, proven}
            end
          else
            t1339 = clock_open(search(s, :clock), p, bxor(flagged, @white), move_rule - position(p, :halfmove))
            s = search(s, clock: t1339)
            {t1340, s} = rule_hits(s, 0)
            proven = not t1340
            {s, proven}
          end
        s = search(s, moves: search(s, :moves) + (@rule_moves - if(search(s, :rule_budget) > 0, do: search(s, :rule_budget), else: 0)), failure: search(s, :rule_failure))
        {s, proven}
      else
        if search(s, :use_drawn) do
          budget = if(first == @mate, do: @domino_moves, else: @deep_moves)
          s = search(s, position: p, heed_drawn: true)
          {t1341, s} = run(s, flagged, @deep_plies, budget)
          proven = t1341
          s = search(s, heed_drawn: false)
          s = search(s, moves: search(s, :moves) + (budget - search(s, :budget)))
          {s, proven}
        else
          {s, proven}
        end
      end
    {proven, s}
  end

  # ==== 12. The ladder ====

  # An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
  Record.defrecordp(:proof, proven: false, reason: 0, moves: 0)

  defp answer(s, proven, reason) do
    a = proof()
    proof(a, proven: proven, reason: reason, moves: search(s, :moves))
  end

  # Can White (white = true) or Black never be mated from p, whatever legal moves are played?
  defp prove(s, p, white, move_rule) do
    flagged = if(white, do: @white, else: @black)
    s = search(s, moves: 0)
    if material_test(p, flagged) do
      {answer(s, true, @material), s}
    else
      if lock_test(p, if(flagged == @white, do: @ask_white, else: @ask_black)) != 0 do
        {answer(s, true, @lock), s}
      else
        if stalemated_side(p, flagged) do
          {answer(s, true, @lock), s}
        else
          s = search(s, position: p)
          {t1342, s} = run(s, flagged, @domino_plies, @domino_moves)
          proven = t1342
          s = search(s, moves: @domino_moves - search(s, :budget))
          if proven do
            {answer(s, true, @domino), s}
          else
            first = search(s, :failure)
            if first != @mate do
              if stuck_mater(p, flagged) do
                {answer(s, true, @stuck), s}
              else
                {t1344, s} = run(s, flagged, @deep_plies, @deep_moves)
                proven = t1344
                s = search(s, moves: search(s, :moves) + (@deep_moves - search(s, :budget)))
                if proven, do: {answer(s, true, @deep), s}, else: prove_next1(s, p, move_rule, flagged, first)
              end
            else
              prove_next1(s, p, move_rule, flagged, first)
            end
          end
        end
      end
    end
  end

  defp prove_next1(s, p, move_rule, flagged, first) do
    s = search(s, use_drawn: false)
    {t1343, s} = run_rules(s, p, flagged, move_rule, first)
    proven = t1343
    if proven, do: {answer(s, true, @rules), s}, else: {answer(s, false, search(s, :failure)), s}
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
        {t1140, t1141} = elem(position(p, :bb), before)
        p = position(p, bb: put_elem(position(p, :bb), before, {bxor(t1140, bit_lo(sq)), bxor(t1141, bit_hi(sq))}))
        {t1142, t1143} = elem(position(p, :bb), before &&& @white)
        position(p, bb: put_elem(position(p, :bb), before &&& @white, {bxor(t1142, bit_lo(sq)), bxor(t1143, bit_hi(sq))}))
      else
        p
      end
    p =
      if man != 0 do
        {t1144, t1145} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {t1144 ||| bit_lo(sq), t1145 ||| bit_hi(sq)}))
        {t1146, t1147} = elem(position(p, :bb), man &&& @white)
        position(p, bb: put_elem(position(p, :bb), man &&& @white, {t1146 ||| bit_lo(sq), t1147 ||| bit_hi(sq)}))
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
      {t1148, t1149} = elem(position(p, :bb), us ||| @pawn)
      pawns = count(t1148, t1149)
      {bishops_lo, bishops_hi} = elem(position(p, :bb), us ||| @bishop)
      {t1152, t1153} = elem(position(p, :bb), us ||| @queen)
      t96 = count(t1152, t1153)
      {t1154, t1155} = elem(position(p, :bb), us ||| @rook)
      t97 = count(t1154, t1155)
      {t1156, t1157} = elem(position(p, :bb), us ||| @knight)
      t98 = count(t1156, t1157)
      t99 = count(bishops_lo &&& 0xAA55AA55, bishops_hi &&& 0xAA55AA55)
      t100 = count(bishops_lo &&& 0x55AA55AA, bishops_hi &&& 0x55AA55AA)
      extra = if(t96 > 1, do: t96 - 1, else: 0) + if(t97 > 2, do: t97 - 2, else: 0) + if(t98 > 2, do: t98 - 2, else: 0) + if(t99 > 1, do: t99 - 1, else: 0) + if(t100 > 1, do: t100 - 1, else: 0)
      if pawns > 8 do
        @pawns
      else
        {t1158, t1159} = elem(position(p, :bb), us)
        if count(t1158, t1159) > 16 do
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
      {t1162, t1163} = fill_north(pawns_lo, pawns_hi, 0xFFFFFFFF, 0xFFFFFFFF)
      if (((t1162 <<< 8) &&& pawns_lo) ||| (((t1163 <<< 8) ||| (t1162 >>> 24)) &&& pawns_hi)) == 0 do
        material_problem_loop1(i + 1, p, fewest)
      else
        fewest = material_problem_loop2(0, fewest)
        fewest = material_problem_loop3(0, fewest, pawns_lo, pawns_hi, pawn_file_lo, pawn_file_hi)
        {t1164, t1165} = elem(position(p, :bb), bxor(us, @white))
        if elem(fewest, 8) > 16 - count(t1164, t1165), do: @captures, else: material_problem_loop1(i + 1, p, fewest)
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
    {t1166, t1167} = elem(position(p, :bb), @white)
    {t1168, t1169} = elem(position(p, :bb), @black)
    occ_lo = t1166 ||| t1168
    occ_hi = t1167 ||| t1169
    {queens_lo, queens_hi} = elem(position(p, :bb), by ||| @queen)
    {t1176, t1177} = if(by == @white, do: black_pawn_from(king), else: white_pawn_from(king))
    {t1178, t1179} = elem(position(p, :bb), by ||| @pawn)
    {t1180, t1181} = knight_from(king)
    {t1182, t1183} = elem(position(p, :bb), by ||| @knight)
    {t1184, t1185} = rook_from(king, occ_lo, occ_hi)
    {t1186, t1187} = elem(position(p, :bb), by ||| @rook)
    {t1188, t1189} = bishop_from(king, occ_lo, occ_hi)
    {t1190, t1191} = elem(position(p, :bb), by ||| @bishop)
    {(t1176 &&& t1178) ||| (t1180 &&& t1182) ||| (t1184 &&& (t1186 ||| queens_lo)) ||| (t1188 &&& (t1190 ||| queens_lo)), (t1177 &&& t1179) ||| (t1181 &&& t1183) ||| (t1185 &&& (t1187 ||| queens_hi)) ||| (t1189 &&& (t1191 ||| queens_hi))}
  end

  # Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
  defp safe_with(p, a, man_a, b, man_b, c, man_c) do
    {t1345, p} = put(p, a, man_a)
    old_a = t1345
    {t1346, p} = put(p, b, man_b)
    old_b = t1346
    {p, t1280} =
      if c >= 0 do
        {t1347, p} = put(p, c, man_c)
        t1280 = t1347
        {p, t1280}
      else
        t1280 = 0
        {p, t1280}
      end
    old_c = t1280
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
      {t1192, t1193} = between((king <<< 6) ||| lsb(rest_lo, rest_hi))
      if ((t1192 &&& filled_lo) ||| (t1193 &&& filled_hi)) == 0 do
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
    {t1194, t1195} = elem(position(p, :bb), side ||| @king)
    king = lsb(t1194, t1195)
    white = mover == @white
    up = if(white, do: 8, else: -8)
    first = if(white, do: 0, else: 7)
    if en_passant != @no_square do
      safe_with(p, en_passant - up, mover ||| @pawn, en_passant + up, 0, -1, 0)
    else
      {checking_lo, checking_hi} = checkers(p, king, mover)
      {all_lo, all_hi} = elem(position(p, :bb), mover)
      {t1200, t1201} = elem(position(p, :bb), @white)
      {t1202, t1203} = elem(position(p, :bb), @black)
      empty_lo = bnot(t1200 ||| t1202) &&& 0xFFFFFFFF
      empty_hi = bnot(t1201 ||| t1203) &&& 0xFFFFFFFF
      # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
      # pawn that promoted: each only if one is missing
      {t1204, t1205} = elem(position(p, :bb), side)
      missing = count(t1204, t1205) < 16
      passant = missing and ({t1206, t1207} = elem(position(p, :bb), side ||| @pawn); count(t1206, t1207) < 8)
      {t1208, t1209} = elem(position(p, :bb), mover ||| @pawn)
      promoted = count(t1208, t1209) < 8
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
        t1281 = false
        {p, t1281} =
          if free and answers_all(king, checking_lo, checking_hi, s, bit_lo(one), bit_hi(one)) do
            {t1361, p} = safe_with(p, one, mover ||| @pawn, s, 0, -1, 0)
            t1281 = t1361
            {p, t1281}
          else
            {p, t1281}
          end
        if t1281 do
          {true, p}
        else
          t1282 = false
          {p, t1282} =
            if free and kind == @pawn and rank == 3 and (t1210 = one - up; ((empty_lo &&& bit_lo(t1210)) ||| (empty_hi &&& bit_hi(t1210))) != 0) and (t1211 = one - up; answers_all(king, checking_lo, checking_hi, s, bit_lo(t1211), bit_hi(t1211))) do
              {t1362, p} = safe_with(p, one - up, mover ||| @pawn, s, 0, -1, 0)
              t1282 = t1362
              {p, t1282}
            else
              {p, t1282}
            end
          if t1282 do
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
        t1283 = false
        {p, t1283} =
          if taken != 0 and answers_all(king, checking_lo, checking_hi, s, bit_lo(x), bit_hi(x)) do
            {t1363, p} = safe_with(p, x, mover ||| @pawn, s, taken, -1, 0)
            t1283 = t1363
            {p, t1283}
          else
            {p, t1283}
          end
        if t1283 do
          {true, p}
        else
          t1284 = false
          {p, t1284} =
            if kind == @pawn and passant and rank == 5 and free and answers_all(king, checking_lo, checking_hi, s, bit_lo(x) ||| bit_lo(one), bit_hi(x) ||| bit_hi(one)) do
              {t1364, p} = safe_with(p, x, mover ||| @pawn, s, 0, one, side ||| @pawn)
              t1284 = t1364
              {p, t1284}
            else
              {p, t1284}
            end
          if t1284 do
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
          {t1214, t1215} = knight_from(s)
          from_lo = t1214
          from_hi = t1215
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @bishop do
          {t1216, t1217} = elem(position(p, :bb), @white)
          {t1218, t1219} = elem(position(p, :bb), @black)
          {t1220, t1221} = bishop_from(s, t1216 ||| t1218, t1217 ||| t1219)
          from_lo = t1220
          from_hi = t1221
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @rook do
          {t1222, t1223} = elem(position(p, :bb), @white)
          {t1224, t1225} = elem(position(p, :bb), @black)
          {t1226, t1227} = rook_from(s, t1222 ||| t1224, t1223 ||| t1225)
          from_lo = t1226
          from_hi = t1227
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @queen do
          {t1228, t1229} = elem(position(p, :bb), @white)
          {t1230, t1231} = elem(position(p, :bb), @black)
          {t1232, t1233} = rook_from(s, t1228 ||| t1230, t1229 ||| t1231)
          {t1234, t1235} = elem(position(p, :bb), @white)
          {t1236, t1237} = elem(position(p, :bb), @black)
          {t1238, t1239} = bishop_from(s, t1234 ||| t1236, t1235 ||| t1237)
          from_lo = t1232 ||| t1238
          from_hi = t1233 ||| t1239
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
      t1285 = false
      {p, t1285} =
        if answers_all(king, checking_lo, checking_hi, s, bit_lo(x), bit_hi(x)) do
          {t1360, p} = safe_with(p, x, man, s, taken, -1, 0)
          t1285 = t1360
          {p, t1285}
        else
          {p, t1285}
        end
      if t1285 do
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
      {t1240, t1241} = elem(position(p, :bb), us ||| @king)
      king = lsb(t1240, t1241) - first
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
              if letter >= ?a and letter <= ?h and (t1246 = first + letter - ?a; ((rooks_lo &&& bit_lo(t1246)) ||| (rooks_hi &&& bit_hi(t1246))) != 0) do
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
      t1245 = first + f
      if ((rooks_lo &&& bit_lo(t1245)) ||| (rooks_hi &&& bit_hi(t1245))) != 0 do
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
      t1244 = first + f
      if ((rooks_lo &&& bit_lo(t1244)) ||| (rooks_hi &&& bit_hi(t1244))) != 0 do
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
      {t1247, t1248} = elem(position(p, :bb), @white ||| @king)
      if count(t1247, t1248) != 1 or ({t1249, t1250} = elem(position(p, :bb), @black ||| @king); count(t1249, t1250) != 1) do
        {@kings, p}
      else
        {t1251, t1252} = elem(position(p, :bb), @white ||| @pawn)
        {t1253, t1254} = elem(position(p, :bb), @black ||| @pawn)
        if (((t1251 ||| t1253) &&& 0x000000FF) ||| ((t1252 ||| t1254) &&& 0xFF000000)) != 0 do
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
          {t1255, t1256} = elem(position(p, :bb), bxor(position(p, :side), @white) ||| @king)
          {t1257, t1258} = elem(position(p, :bb), @white)
          {t1259, t1260} = elem(position(p, :bb), @black)
          if attacked_by(p, lsb(t1255, t1256), position(p, :side), t1257 ||| t1259, t1258 ||| t1260) do
            {@opponent_in_check, p}
          else
            if strict do
              problem = material_problem(p)
              if problem != @read do
                {problem, p}
              else
                t1286 = false
                {p, t1286} =
                  if square != @no_square do
                    {t1366, p} = check_explained(p, square, false)
                    t1286 = not t1366
                    {p, t1286}
                  else
                    {p, t1286}
                  end
                square = if t1286, do: @no_square, else: square
                t1287 = false
                {p, t1287} =
                  if square == @no_square and in_check(p) do
                    t1288 = true
                    {p, t1288} =
                      if not (position(p, :halfmove) == 0) do
                        {t1367, p} = check_explained(p, @no_square, true)
                        t1288 = not t1367
                        {p, t1288}
                      else
                        {p, t1288}
                      end
                    t1287 = t1288
                    {p, t1287}
                  else
                    {p, t1287}
                  end
                if t1287 do
                  {t1368, p} = check_explained(p, @no_square, false)
                  if not t1368 do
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

  # The positions before this one that need to come only once more for the game to end.
  defp find_drawn(g, repetition) do
    n = game(g, :length) - 1
    g = game(g, search: search(game(g, :search), use_drawn: false))
    if n < 4 * (repetition - 2) + 1 do
      g   # a position comes back at the earliest 4 plies later
    else
      t1371 = set_clear(search(game(g, :search), :drawn))
      g = game(g, search: search(game(g, :search), drawn: t1371))
      find_drawn_loop1(0, g, repetition, n)
    end
  end

  defp find_drawn_loop1(i, g, repetition, n) do
    if i < n do
      times = 0
      times = find_drawn_loop2(i, g, n, i, times)
      t1289 = false
      {g, t1289} =
        if times >= repetition - 1 do
          {t1372, t1373} = set_put(search(game(g, :search), :drawn), Map.fetch!(game(g, :history), @words * i), 0)
          g = game(g, search: search(game(g, :search), drawn: t1373))
          t1289 = t1372 < 0
          {g, t1289}
        else
          {g, t1289}
        end
      if t1289 do
        g = game(g, search: search(game(g, :search), use_drawn: true))
        find_drawn_loop1(i + 1, g, repetition, n)
      else
        find_drawn_loop1(i + 1, g, repetition, n)
      end
    else
      g
    end
  end

  defp find_drawn_loop2(j, g, n, i, times) do
    if j < n do
      if Map.fetch!(game(g, :history), @words * i) == Map.fetch!(game(g, :history), @words * j) do
        times = times + 1
        find_drawn_loop2(j + 2, g, n, i, times)
      else
        find_drawn_loop2(j + 2, g, n, i, times)
      end
    else
      times
    end
  end

  # Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
  defp lower_flags(g, tests) do
    p = game(g, :position)
    ask = if(game(g, :black_down_at) < 0, do: @ask_white, else: 0) ||| if(game(g, :white_down_at) < 0, do: @ask_black, else: 0)
    if ask == 0 do
      g
    else
      proven = if(tests != 0, do: static_tests(p, ask, tests), else: 0)
      proven = stalemated_sides(p, ask, proven)
      {g, proven} =
        if (ask &&& bnot(proven)) != 0 do
          open = ask &&& bnot(proven)
          {t1374, t1375} = run_both(game(g, :search), p, open, @domino_plies, @domino_moves)
          g = game(g, search: t1375)
          proven = proven ||| t1374
          first = Tuple.duplicate(0, 2)
          deep = 0
          me = if(position(p, :side) == @white, do: @ask_white, else: @ask_black)
          {first, deep} = lower_flags_loop1(0, g, proven, open, first, deep)
          {proven, deep} =
            if (deep &&& me) != 0 and stuck_mater(p, position(p, :side)) do
              proven = proven ||| me
              deep = deep &&& bnot(me)
              {proven, deep}
            else
              {proven, deep}
            end
          {g, proven} =
            if deep != 0 do
              {t1376, t1377} = run_both(game(g, :search), p, deep, @deep_plies, @deep_moves)
              g = game(g, search: t1377)
              proven = proven ||| t1376
              {g, proven}
            else
              {g, proven}
            end
          if (ask &&& bnot(proven)) != 0 do
            g = find_drawn(g, if(game(g, :threefold), do: 3, else: 5))
            lower_flags_loop2(0, g, p, ask, proven, first)
          else
            {g, proven}
          end
        else
          {g, proven}
        end
      g = if (proven &&& @ask_black) != 0, do: game(g, white_down_at: game(g, :ply)), else: g
      if (proven &&& @ask_white) != 0, do: game(g, black_down_at: game(g, :ply)), else: g
    end
  end

  defp lower_flags_loop2(i, g, p, ask, proven, first) do
    if i < 2 do
      t1290 = false
      {g, t1290} =
        if (ask &&& bnot(proven) &&& (1 <<< i)) != 0 do
          {t1378, t1379} = run_rules(game(g, :search), p, if(i == 0, do: @white, else: @black), if(game(g, :fifty_moves), do: 100, else: 150), elem(first, i))
          g = game(g, search: t1379)
          t1290 = t1378
          {g, t1290}
        else
          {g, t1290}
        end
      if t1290 do
        proven = proven ||| (1 <<< i)
        lower_flags_loop2(i + 1, g, p, ask, proven, first)
      else
        lower_flags_loop2(i + 1, g, p, ask, proven, first)
      end
    else
      {g, proven}
    end
  end

  defp lower_flags_loop1(i, g, proven, open, first, deep) do
    if i < 2 do
      first = put_elem(first, i, elem(search(game(g, :search), :failures), i))
      if (open &&& bnot(proven) &&& (1 <<< i)) != 0 and elem(first, i) != @mate do
        deep = deep ||| (1 <<< i)
        lower_flags_loop1(i + 1, g, proven, open, first, deep)
      else
        lower_flags_loop1(i + 1, g, proven, open, first, deep)
      end
    else
      {first, deep}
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
      {t1265, t1266} = if(position(p, :side) == @white, do: ({t1261, t1262} = elem(position(p, :bb), position(p, :side) ||| @king); t101_lo = (t1261 <<< 8) &&& 0xFFFFFFFF; t101_hi = ((t1262 <<< 8) ||| (t1261 >>> 24)) &&& 0xFFFFFFFF; {((t101_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t101_lo >>> 1) &&& 0x7F7F7F7F), ((t101_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t101_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t1263, t1264} = elem(position(p, :bb), position(p, :side) ||| @king); t102_lo = ((t1263 >>> 8) ||| (t1264 <<< 24)) &&& 0xFFFFFFFF; t102_hi = t1264 >>> 8; {((t102_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t102_lo >>> 1) &&& 0x7F7F7F7F), ((t102_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t102_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t1267, t1268} = elem(position(p, :bb), bxor(position(p, :side), @white) ||| @pawn)
      game(g, check_before: ((t1265 &&& t1267) ||| (t1266 &&& t1268)) != 0)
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
      {t1269, t1270} = elem(position(game(g, :position), :bb), position(game(g, :position), :side))
      if ((t1269 &&& bit_lo(from)) ||| (t1270 &&& bit_hi(from))) == 0 do
        {false, g}
      else
        c = look(game(g, :position))
        {t1271, t1272} = targets_of(game(g, :position), from, c)
        if ((t1271 &&& bit_lo(to)) ||| (t1272 &&& bit_hi(to))) == 0 do
          {false, g}
        else
          flags = flags_of(game(g, :position), elem(position(game(g, :position), :board), from) &&& 7, from, to)
          promotes = (flags &&& @flag_promotion) != 0
          if promotes != (promotion != 0) or (promotes and promotion != @queen and promotion != @rook and promotion != @bishop and promotion != @knight) do
            {false, g}
          else
            t1380 = make(game(g, :position), from ||| (to <<< 6) ||| (flags <<< 12), promotion)
            g = game(g, position: t1380)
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
      {t1273, t1274} = Map.fetch!(game(g, :history), i)
      g = game(g, history: Map.put(game(g, :history), i - @words, {t1273, t1274}))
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
    search(position: position(), seen: position_set(), drawn: position_set(), clock: clock(regions: {region(), region()}), rule_position: position(), rule_seen: position_set(), rule_dead: position_set())
  end

  @doc """
  Can White (white = true) or Black never be mated from here, whatever legal moves are played? With a move rule
  (150 plies: the 75-move rule; 0: none) only mates before it count.
  Returns {{proven, reason, moves}, search}: what the answer rests on, and how many moves the searches made.
  """
  def cannot_be_mated(search, p, white, move_rule \\ 0) do
    {proof, search} = prove(search, p, white, move_rule)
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
