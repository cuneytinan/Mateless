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
    {t118, t119} = if(by == @white, do: black_pawn_from(sq), else: white_pawn_from(sq))
    pawn_lo = t118
    pawn_hi = t119
    {t120, t121} = elem(position(p, :bb), by ||| @pawn)
    if ((pawn_lo &&& t120) ||| (pawn_hi &&& t121)) != 0 do
      true
    else
      {t122, t123} = knight_from(sq)
      {t124, t125} = elem(position(p, :bb), by ||| @knight)
      if ((t122 &&& t124) ||| (t123 &&& t125)) != 0 do
        true
      else
        {t126, t127} = king_from(sq)
        {t128, t129} = elem(position(p, :bb), by ||| @king)
        if ((t126 &&& t128) ||| (t127 &&& t129)) != 0 do
          true
        else
          {queens_lo, queens_hi} = elem(position(p, :bb), by ||| @queen)
          {t132, t133} = elem(position(p, :bb), by ||| @rook)
          rooks_lo = t132 ||| queens_lo
          rooks_hi = t133 ||| queens_hi
          {t134, t135} = elem(position(p, :bb), by ||| @bishop)
          bishops_lo = t134 ||| queens_lo
          bishops_hi = t135 ||| queens_hi
          {t136, t137} = rook_open(sq)
          if ((t136 &&& rooks_lo) ||| (t137 &&& rooks_hi)) != 0 and ({t138, t139} = rook_from(sq, occ_lo, occ_hi); ((t138 &&& rooks_lo) ||| (t139 &&& rooks_hi)) != 0) do
            true
          else
            {t140, t141} = bishop_open(sq)
            ((t140 &&& bishops_lo) ||| (t141 &&& bishops_hi)) != 0 and ({t142, t143} = bishop_from(sq, occ_lo, occ_hi); ((t142 &&& bishops_lo) ||| (t143 &&& bishops_hi)) != 0)
          end
        end
      end
    end
  end

  # Is the side to move in check?
  defp in_check(p) do
    {t144, t145} = elem(position(p, :bb), position(p, :side) ||| @king)
    {t146, t147} = elem(position(p, :bb), @white)
    {t148, t149} = elem(position(p, :bb), @black)
    attacked_by(p, lsb(t144, t145), bxor(position(p, :side), @white), t146 ||| t148, t147 ||| t149)
  end

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  defp attacks_of(bb, by, occ_lo, occ_hi) do
    {t154, t155} = if(by == @white, do: ({t150, t151} = elem(bb, by ||| @pawn); t6_lo = (t150 <<< 8) &&& 0xFFFFFFFF; t6_hi = ((t151 <<< 8) ||| (t150 >>> 24)) &&& 0xFFFFFFFF; {((t6_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t6_lo >>> 1) &&& 0x7F7F7F7F), ((t6_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t6_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t152, t153} = elem(bb, by ||| @pawn); t7_lo = ((t152 >>> 8) ||| (t153 <<< 24)) &&& 0xFFFFFFFF; t7_hi = t153 >>> 8; {((t7_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t7_lo >>> 1) &&& 0x7F7F7F7F), ((t7_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t7_hi >>> 1) &&& 0x7F7F7F7F)}))
    {t156, t157} = elem(bb, by ||| @king)
    {t158, t159} = king_from(lsb(t156, t157))
    a_lo = t154 ||| t158
    a_hi = t155 ||| t159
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
    {t162, t163} = elem(bb, by ||| @rook)
    {t164, t165} = elem(bb, by ||| @queen)
    r_lo = t162 ||| t164
    r_hi = t163 ||| t165
    {a_lo, a_hi} = attacks_of_loop1(occ_lo, occ_hi, a_lo, a_hi, r_lo, r_hi)
    {t168, t169} = elem(bb, by ||| @bishop)
    {t170, t171} = elem(bb, by ||| @queen)
    b_lo = t168 ||| t170
    b_hi = t169 ||| t171
    attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi)
  end

  defp attacks_of_loop2(occ_lo, occ_hi, a_lo, a_hi, b_lo, b_hi) do
    if (b_lo ||| b_hi) != 0 do
      {t172, t173} = bishop_from(lsb(b_lo, b_hi), occ_lo, occ_hi)
      a_lo = a_lo ||| t172
      a_hi = a_hi ||| t173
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
      {t166, t167} = rook_from(lsb(r_lo, r_hi), occ_lo, occ_hi)
      a_lo = a_lo ||| t166
      a_hi = a_hi ||| t167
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

  # Is the en passant capture from . to legal for the side to move? (The two pawns leave one rank at once.)
  defp en_passant_legal(p, from, to) do
    us = position(p, :side)
    them = bxor(us, @white)
    {t174, t175} = elem(position(p, :bb), us ||| @king)
    king = lsb(t174, t175)
    t176 = bxor(to, 8)
    captured_lo = bit_lo(t176)
    captured_hi = bit_hi(t176)
    {t177, t178} = elem(position(p, :bb), @white)
    {t179, t180} = elem(position(p, :bb), @black)
    occ_lo = ((t177 ||| t179) &&& bnot(bit_lo(from)) &&& bnot(captured_lo)) ||| bit_lo(to)
    occ_hi = ((t178 ||| t180) &&& bnot(bit_hi(from)) &&& bnot(captured_hi)) ||| bit_hi(to)
    {t185, t186} = if(us == @white, do: white_pawn_from(king), else: black_pawn_from(king))
    pawn_lo = t185
    pawn_hi = t186
    {t187, t188} = elem(position(p, :bb), them ||| @pawn)
    if ((pawn_lo &&& t187 &&& bnot(captured_lo)) ||| (pawn_hi &&& t188 &&& bnot(captured_hi))) != 0 do
      false
    else
      {t189, t190} = knight_from(king)
      {t191, t192} = elem(position(p, :bb), them ||| @knight)
      if ((t189 &&& t191) ||| (t190 &&& t192)) != 0 do
        false
      else
        {queens_lo, queens_hi} = elem(position(p, :bb), them ||| @queen)
        {t195, t196} = rook_from(king, occ_lo, occ_hi)
        {t197, t198} = elem(position(p, :bb), them ||| @rook)
        if ((t195 &&& (t197 ||| queens_lo)) ||| (t196 &&& (t198 ||| queens_hi))) != 0 do
          false
        else
          {t199, t200} = bishop_from(king, occ_lo, occ_hi)
          {t201, t202} = elem(position(p, :bb), them ||| @bishop)
          ((t199 &&& (t201 ||| queens_lo)) ||| (t200 &&& (t202 ||| queens_hi))) == 0
        end
      end
    end
  end

  # Can a pawn of the side to move legally capture onto sq en passant?
  defp can_capture_en_passant(p, sq) do
    {t207, t208} = if(position(p, :side) == @white, do: black_pawn_from(sq), else: white_pawn_from(sq))
    {t209, t210} = elem(position(p, :bb), position(p, :side) ||| @pawn)
    w_lo = t207 &&& t209
    w_hi = t208 &&& t210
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
    {t211, t212} = elem(position(p, :bb), us ||| @king)
    king = lsb(t211, t212)
    {t213, t214} = elem(position(p, :bb), @white)
    {t215, t216} = elem(position(p, :bb), @black)
    occ_lo = t213 ||| t215
    occ_hi = t214 ||| t216
    {queens_lo, queens_hi} = elem(position(p, :bb), them ||| @queen)
    {t219, t220} = elem(position(p, :bb), them ||| @rook)
    rooks_lo = t219 ||| queens_lo
    rooks_hi = t220 ||| queens_hi
    {t221, t222} = elem(position(p, :bb), them ||| @bishop)
    bishops_lo = t221 ||| queens_lo
    bishops_hi = t222 ||| queens_hi
    {t227, t228} = if(us == @white, do: white_pawn_from(king), else: black_pawn_from(king))
    pawn_lo = t227
    pawn_hi = t228
    {t229, t230} = knight_from(king)
    {t231, t232} = elem(position(p, :bb), them ||| @knight)
    {t233, t234} = elem(position(p, :bb), them ||| @pawn)
    check_lo = (t229 &&& t231) ||| (pawn_lo &&& t233)
    check_hi = (t230 &&& t232) ||| (pawn_hi &&& t234)
    pinned_lo = 0
    pinned_hi = 0
    {t235, t236} = rook_open(king)
    {t237, t238} = bishop_open(king)
    snipers_lo = (t235 &&& rooks_lo) ||| (t237 &&& bishops_lo)
    snipers_hi = (t236 &&& rooks_hi) ||| (t238 &&& bishops_hi)
    {check_lo, check_hi, pinned_lo, pinned_hi} = look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
    c = context(c, king: king, pinned_lo: pinned_lo, pinned_hi: pinned_hi, checks: if((check_lo ||| check_hi) == 0, do: 0, else: if(((check_lo &&& (check_lo - 1)) ||| if(check_lo != 0, do: check_hi, else: check_hi &&& (check_hi - 1))) != 0, do: 2, else: 1)))
    {t247, t248} = if((check_lo ||| check_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: if(((check_lo &&& (check_lo - 1)) ||| if(check_lo != 0, do: check_hi, else: check_hi &&& (check_hi - 1))) != 0, do: {0, 0}, else: ({t243, t244} = between((king <<< 6) ||| lsb(check_lo, check_hi)); {t243 ||| check_lo, t244 ||| check_hi})))
    context(c, evade_lo: t247, evade_hi: t248)
  end

  defp look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi) do
    if (snipers_lo ||| snipers_hi) != 0 do
      s = lsb(snipers_lo, snipers_hi)
      {t239, t240} = between((king <<< 6) ||| s)
      on_line_lo = t239 &&& occ_lo
      on_line_hi = t240 &&& occ_hi
      {snipers_lo, snipers_hi} = pop(snipers_lo, snipers_hi)
      if (on_line_lo ||| on_line_hi) == 0 do
        check_lo = check_lo ||| bit_lo(s)
        check_hi = check_hi ||| bit_hi(s)
        look_loop1(p, us, king, occ_lo, occ_hi, check_lo, check_hi, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
      else
        if not (((on_line_lo &&& (on_line_lo - 1)) ||| if(on_line_lo != 0, do: on_line_hi, else: on_line_hi &&& (on_line_hi - 1))) != 0) do
          {t241, t242} = elem(position(p, :bb), us)
          pinned_lo = pinned_lo ||| (on_line_lo &&& t241)
          pinned_hi = pinned_hi ||| (on_line_hi &&& t242)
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
    {t249, t250} = between((king <<< 6) ||| king_to)
    {t251, t252} = between((rook <<< 6) ||| rook_to)
    way_lo = t249 ||| t251 ||| bit_lo(king_to) ||| bit_lo(rook_to)
    way_hi = t250 ||| t252 ||| bit_hi(king_to) ||| bit_hi(rook_to)
    ((way_lo &&& occ_lo &&& bnot(bit_lo(king)) &&& bnot(bit_lo(rook))) ||| (way_hi &&& occ_hi &&& bnot(bit_hi(king)) &&& bnot(bit_hi(rook)))) == 0
  end

  # And safe? attacks: what the other side attacks, the king off the board; it gives no check.
  defp castling_safe(p, king, rook, attacks_lo, attacks_hi) do
    them = bxor(position(p, :side), @white)
    rank = king &&& 56
    king_to = rank ||| if(rook > king, do: 6, else: 2)
    rook_to = rank ||| if(rook > king, do: 5, else: 3)
    {t253, t254} = between((king <<< 6) ||| king_to)
    if (((t253 ||| bit_lo(king_to)) &&& attacks_lo) ||| ((t254 ||| bit_hi(king_to)) &&& attacks_hi)) != 0 do
      false
    else
      {t255, t256} = elem(position(p, :bb), @white)   # the rook may have stood in a rook's way
      {t257, t258} = elem(position(p, :bb), @black)
      after_lo = ((t255 ||| t257) &&& bnot(bit_lo(king)) &&& bnot(bit_lo(rook))) ||| bit_lo(king_to) ||| bit_lo(rook_to)
      after_hi = ((t256 ||| t258) &&& bnot(bit_hi(king)) &&& bnot(bit_hi(rook))) ||| bit_hi(king_to) ||| bit_hi(rook_to)
      {t259, t260} = rook_from(king_to, after_lo, after_hi)
      {t261, t262} = elem(position(p, :bb), them ||| @rook)
      {t263, t264} = elem(position(p, :bb), them ||| @queen)
      ((t259 &&& (t261 ||| t263)) ||| (t260 &&& (t262 ||| t264))) == 0
    end
  end

  # The legal targets of the king of the side to move: its steps and its castlings.
  defp king_targets(p, c) do
    us = position(p, :side)
    king = context(c, :king)
    {t265, t266} = elem(position(p, :bb), @white)
    {t267, t268} = elem(position(p, :bb), @black)
    occ_lo = t265 ||| t267
    occ_hi = t266 ||| t268
    {t269, t270} = king_from(king)
    {t271, t272} = elem(position(p, :bb), us)
    targets_lo = t269 &&& bnot(t271)
    targets_hi = t270 &&& bnot(t272)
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
        t273 = elem(position(p, :castling_rook), i)
        castles_lo = castles_lo ||| bit_lo(t273)
        castles_hi = castles_hi ||| bit_hi(t273)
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
          {t278, t279} = line_of((context(c, :king) <<< 6) ||| from)
          allowed_lo = allowed_lo &&& t278
          allowed_hi = allowed_hi &&& t279
          {allowed_lo, allowed_hi}
        else
          {allowed_lo, allowed_hi}
        end
      if kind == @pawn do
        white = us == @white
        {t280, t281} = elem(position(p, :bb), @white)
        {t282, t283} = elem(position(p, :bb), @black)
        empty_lo = bnot(t280 ||| t282) &&& 0xFFFFFFFF
        empty_hi = bnot(t281 ||| t283) &&& 0xFFFFFFFF
        {t286, t287} = if(white, do: (t284 = bit_lo(from); {(t284 <<< 8) &&& 0xFFFFFFFF, ((bit_hi(from) <<< 8) ||| (t284 >>> 24)) &&& 0xFFFFFFFF}), else: (t285 = bit_hi(from); {((bit_lo(from) >>> 8) ||| (t285 <<< 24)) &&& 0xFFFFFFFF, t285 >>> 8}))
        one_lo = t286 &&& empty_lo
        one_hi = t287 &&& empty_hi
        {t290, t291} = if(white, do: (t288 = one_lo &&& 0x00FF0000; {(t288 <<< 8) &&& 0xFFFFFFFF, t288 >>> 24}), else: (t289 = one_hi &&& 0x0000FF00; {(t289 <<< 24) &&& 0xFFFFFFFF, t289 >>> 8}))
        two_lo = t290 &&& empty_lo
        two_hi = t291 &&& empty_hi
        {t296, t297} = if(white, do: white_pawn_from(from), else: black_pawn_from(from))
        hits_lo = t296
        hits_hi = t297
        {t298, t299} = elem(position(p, :bb), bxor(us, @white))
        targets_lo = (one_lo ||| two_lo ||| (hits_lo &&& t298)) &&& allowed_lo
        targets_hi = (one_hi ||| two_hi ||| (hits_hi &&& t299)) &&& allowed_hi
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
        {t300, t301} = elem(position(p, :bb), us)
        allowed_lo = allowed_lo &&& bnot(t300)
        allowed_hi = allowed_hi &&& bnot(t301)
        if kind == @knight do
          {t302, t303} = knight_from(from)
          {t302 &&& allowed_lo, t303 &&& allowed_hi}
        else
          if kind == @bishop do
            {t304, t305} = elem(position(p, :bb), @white)
            {t306, t307} = elem(position(p, :bb), @black)
            {t308, t309} = bishop_from(from, t304 ||| t306, t305 ||| t307)
            {t308 &&& allowed_lo, t309 &&& allowed_hi}
          else
            if kind == @rook do
              {t310, t311} = elem(position(p, :bb), @white)
              {t312, t313} = elem(position(p, :bb), @black)
              {t314, t315} = rook_from(from, t310 ||| t312, t311 ||| t313)
              {t314 &&& allowed_lo, t315 &&& allowed_hi}
            else
              {t316, t317} = elem(position(p, :bb), @white)
              {t318, t319} = elem(position(p, :bb), @black)
              {t320, t321} = rook_from(from, t316 ||| t318, t317 ||| t319)
              {t322, t323} = elem(position(p, :bb), @white)
              {t324, t325} = elem(position(p, :bb), @black)
              {t326, t327} = bishop_from(from, t322 ||| t324, t323 ||| t325)
              {(t320 ||| t326) &&& allowed_lo, (t321 ||| t327) &&& allowed_hi}
            end
          end
        end
      end
    end
  end

  # The flags of the move from . to of a man of this kind.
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
      if kind == @king and ({t328, t329} = elem(position(p, :bb), position(p, :side)); ((t328 &&& bit_lo(to)) ||| (t329 &&& bit_hi(to))) != 0) do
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
      {t330, t331} = elem(position(p, :bb), @white)
      {t332, t333} = elem(position(p, :bb), @black)
      empty_lo = bnot(t330 ||| t332) &&& 0xFFFFFFFF
      empty_hi = bnot(t331 ||| t333) &&& 0xFFFFFFFF
      {enemies_lo, enemies_hi} = elem(position(p, :bb), bxor(position(p, :side), @white))
      {t336, t337} = if(position(p, :side) == @white, do: (t8_lo = ((enemies_lo >>> 8) ||| (enemies_hi <<< 24)) &&& 0xFFFFFFFF; t8_hi = enemies_hi >>> 8; {((empty_lo >>> 8) ||| (empty_hi <<< 24) ||| ((t8_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t8_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF, (empty_hi >>> 8) ||| ((t8_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t8_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t9_lo = (enemies_lo <<< 8) &&& 0xFFFFFFFF; t9_hi = ((enemies_hi <<< 8) ||| (enemies_lo >>> 24)) &&& 0xFFFFFFFF; {((empty_lo <<< 8) ||| ((t9_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t9_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF, ((empty_hi <<< 8) ||| (empty_lo >>> 24) ||| ((t9_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t9_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF}))
      free_lo = t336
      free_hi = t337
      {t338, t339} = elem(position(p, :bb), position(p, :side) ||| @pawn)
      {t338 &&& bnot(free_lo), t339 &&& bnot(free_hi)}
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
    {t342, t343} = elem(position(p, :bb), position(p, :side) ||| @pawn)
    pawns_lo = t342 &&& bnot(context(c, :pinned_lo))
    pawns_hi = t343 &&& bnot(context(c, :pinned_hi))
    {n, own_lo, own_hi} =
      if position(p, :en_passant) == @no_square do
        white = position(p, :side) == @white
        {t344, t345} = elem(position(p, :bb), @white)
        {t346, t347} = elem(position(p, :bb), @black)
        empty_lo = bnot(t344 ||| t346) &&& 0xFFFFFFFF
        empty_hi = bnot(t345 ||| t347) &&& 0xFFFFFFFF
        {enemies_lo, enemies_hi} = elem(position(p, :bb), bxor(position(p, :side), @white))
        last_lo = if(white, do: 0, else: 0x000000FF)
        last_hi = if(white, do: 0xFF000000, else: 0)
        {t350, t351} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
        one_lo = t350 &&& empty_lo
        one_hi = t351 &&& empty_hi
        {t354, t355} = if(white, do: (t352 = one_lo &&& 0x00FF0000; {(t352 <<< 8) &&& 0xFFFFFFFF, t352 >>> 24}), else: (t353 = one_hi &&& 0x0000FF00; {(t353 <<< 24) &&& 0xFFFFFFFF, t353 >>> 8}))
        two_lo = t354 &&& empty_lo &&& context(c, :evade_lo)
        two_hi = t355 &&& empty_hi &&& context(c, :evade_hi)
        {t356, t357} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
        up_lo = t356
        up_hi = t357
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
    {t362, t363} = elem(position(p, :bb), @white)
    {t364, t365} = elem(position(p, :bb), @black)
    occ_lo = t362 ||| t364
    occ_hi = t363 ||| t365
    if context(c, :checks) == 0 do
      free_lo = bnot(context(c, :pinned_lo)) &&& 0xFFFFFFFF
      free_hi = bnot(context(c, :pinned_hi)) &&& 0xFFFFFFFF
      {t366, t367} = elem(position(p, :bb), us ||| @pawn)
      pawns_lo = t366 &&& free_lo
      pawns_hi = t367 &&& free_hi
      {t368, t369} = if(us == @white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
      if ((t368 &&& bnot(occ_lo)) ||| (t369 &&& bnot(occ_hi))) != 0 do
        @playing
      else
        {t370, t371} = elem(position(p, :bb), us ||| @knight)
        w_lo = t370 &&& free_lo
        w_hi = t371 &&& free_hi
        standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
      end
    else
      standing_next1(p, c, own_lo, own_hi)
    end
  end

  defp standing_loop4(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t372, t373} = knight_from(lsb(w_lo, w_hi))
      if ((t372 &&& bnot(own_lo)) ||| (t373 &&& bnot(own_hi))) != 0 do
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
    {t374, t375} = elem(position(p, :bb), us ||| @bishop)
    {t376, t377} = elem(position(p, :bb), us ||| @queen)
    w_lo = (t374 ||| t376) &&& free_lo
    w_hi = (t375 ||| t377) &&& free_hi
    standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi)
  end

  defp standing_loop3(p, c, us, own_lo, own_hi, occ_lo, occ_hi, free_lo, free_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t378, t379} = bishop_from(lsb(w_lo, w_hi), occ_lo, occ_hi)
      if ((t378 &&& bnot(own_lo)) ||| (t379 &&& bnot(own_hi))) != 0 do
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
    {t380, t381} = elem(position(p, :bb), us ||| @rook)
    {t382, t383} = elem(position(p, :bb), us ||| @queen)
    w_lo = (t380 ||| t382) &&& free_lo
    w_hi = (t381 ||| t383) &&& free_hi
    standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi)
  end

  defp standing_loop2(p, c, own_lo, own_hi, occ_lo, occ_hi, w_lo, w_hi) do
    if (w_lo ||| w_hi) != 0 do
      {t384, t385} = rook_from(lsb(w_lo, w_hi), occ_lo, occ_hi)
      if ((t384 &&& bnot(own_lo)) ||| (t385 &&& bnot(own_hi))) != 0 do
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
    {t386, t387} = king_targets(p, c)
    if (t386 ||| t387) != 0 do
      @playing
    else
      if context(c, :checks) == 2 and position(p, :en_passant) == @no_square do
        @mated
      else
        {t388, t389} = stuck_pawns(p)
        rest_lo = own_lo &&& bnot(t388) &&& bnot(bit_lo(context(c, :king)))
        rest_hi = own_hi &&& bnot(t389) &&& bnot(bit_hi(context(c, :king)))
        standing_loop1(p, c, rest_lo, rest_hi)
      end
    end
  end

  defp standing_loop1(p, c, rest_lo, rest_hi) do
    if (rest_lo ||| rest_hi) != 0 do
      {t390, t391} = targets_of(p, lsb(rest_lo, rest_hi), c)
      if (t390 ||| t391) != 0 do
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
        {t392, t393} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {bxor(t392, bxor(f_lo, bit_lo(king_to))), bxor(t393, bxor(f_hi, bit_hi(king_to)))}))
        {t394, t395} = elem(position(p, :bb), rook)
        p = position(p, bb: put_elem(position(p, :bb), rook, {bxor(t394, bxor(t_lo, bit_lo(rook_to))), bxor(t395, bxor(t_hi, bit_hi(rook_to)))}))
        {t396, t397} = elem(position(p, :bb), us)
        p = position(p, bb: put_elem(position(p, :bb), us, {bxor(t396, bxor(bxor(bxor(f_lo, t_lo), bit_lo(king_to)), bit_lo(rook_to))), bxor(t397, bxor(bxor(bxor(f_hi, t_hi), bit_hi(king_to)), bit_hi(rook_to)))}))
        p = position(p, board: put_elem(position(p, :board), from, 0))
        p = position(p, board: put_elem(position(p, :board), to, 0))
        p = position(p, board: put_elem(position(p, :board), king_to, man))
        p = position(p, board: put_elem(position(p, :board), rook_to, rook))
        position(p, halfmove: halfmove + 1)
      else
        captured = elem(position(p, :board), to)
        p =
          if captured != 0 do
            {t398, t399} = elem(position(p, :bb), captured)
            p = position(p, bb: put_elem(position(p, :bb), captured, {bxor(t398, t_lo), bxor(t399, t_hi)}))
            {t400, t401} = elem(position(p, :bb), them)
            position(p, bb: put_elem(position(p, :bb), them, {bxor(t400, t_lo), bxor(t401, t_hi)}))
          else
            if (flags &&& @flag_en_passant) != 0 do
              {t402, t403} = elem(position(p, :bb), them ||| @pawn)
              t404 = bxor(to, 8)
              p = position(p, bb: put_elem(position(p, :bb), them ||| @pawn, {bxor(t402, bit_lo(t404)), bxor(t403, bit_hi(t404))}))
              {t405, t406} = elem(position(p, :bb), them)
              t407 = bxor(to, 8)
              p = position(p, bb: put_elem(position(p, :bb), them, {bxor(t405, bit_lo(t407)), bxor(t406, bit_hi(t407))}))
              position(p, board: put_elem(position(p, :board), bxor(to, 8), 0))
            else
              p
            end
          end
        now = if((flags &&& @flag_promotion) != 0, do: us ||| promotion, else: man)
        {t408, t409} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {bxor(t408, f_lo), bxor(t409, f_hi)}))
        {t410, t411} = elem(position(p, :bb), now)
        p = position(p, bb: put_elem(position(p, :bb), now, {bxor(t410, t_lo), bxor(t411, t_hi)}))
        {t412, t413} = elem(position(p, :bb), us)
        p = position(p, bb: put_elem(position(p, :bb), us, {bxor(t412, f_lo ||| t_lo), bxor(t413, f_hi ||| t_hi)}))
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
    {t414, t415} = elem(position(p, :bb), mater ||| @rook)
    {t416, t417} = elem(position(p, :bb), mater ||| @queen)
    if (t414 ||| t416 ||| t415 ||| t417) != 0 do
      false
    else
      {knights_lo, knights_hi} = elem(position(p, :bb), mater ||| @knight)
      {bishops_lo, bishops_hi} = elem(position(p, :bb), mater ||| @bishop)
      if (knights_lo ||| bishops_lo ||| knights_hi ||| bishops_hi) == 0 do
        {t422, t423} = elem(position(p, :bb), mater ||| @pawn)
        (t422 ||| t423) == 0
      else
        {t424, t425} = elem(position(p, :bb), @white ||| @pawn)
        {t426, t427} = elem(position(p, :bb), @black ||| @pawn)
        if (t424 ||| t426 ||| t425 ||| t427) != 0 do
          false
        else
          {own_knights_lo, own_knights_hi} = elem(position(p, :bb), flagged ||| @knight)
          {own_bishops_lo, own_bishops_hi} = elem(position(p, :bb), flagged ||| @bishop)
          if (knights_lo ||| knights_hi) != 0 do
            (bishops_lo ||| bishops_hi) == 0 and not (((knights_lo &&& (knights_lo - 1)) ||| if(knights_lo != 0, do: knights_hi, else: knights_hi &&& (knights_hi - 1))) != 0) and ({t432, t433} = elem(position(p, :bb), flagged ||| @rook); (own_knights_lo ||| own_bishops_lo ||| t432 ||| own_knights_hi ||| own_bishops_hi ||| t433) == 0)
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
      w_lo = w_lo ||| (v_lo &&& m_lo) ||| ((v_lo <<< 1) &&& not_a_lo) ||| (((v_lo >>> 1) ||| ((v_hi &&& 0x1) <<< 31)) &&& not_h_lo)
      w_hi = w_hi ||| (v_hi &&& m_hi) ||| (((v_hi <<< 1) ||| (v_lo >>> 31)) &&& not_a_hi) ||| ((v_hi >>> 1) &&& not_h_hi)
      fill_king_loop1(m_lo, m_hi, not_a_lo, not_a_hi, not_h_lo, not_h_hi, last_lo, last_hi, w_lo, w_hi)
    else
      {w_lo, w_hi}
    end
  end

  # The bishops' reach from b through the squares of m.
  defp fill_bishops(b_lo, b_hi, m_lo, m_hi) do
    last_lo = 0
    last_hi = 0
    w_lo = b_lo
    w_hi = b_hi
    fill_bishops_loop1(m_lo, m_hi, last_lo, last_hi, w_lo, w_hi)
  end

  defp fill_bishops_loop1(m_lo, m_hi, last_lo, last_hi, w_lo, w_hi) do
    if w_lo != last_lo or w_hi != last_hi do
      last_lo = w_lo
      last_hi = w_hi
      t10_lo = ((w_lo <<< 8) ||| (w_lo >>> 8) ||| (w_hi <<< 24)) &&& 0xFFFFFFFF
      t10_hi = ((w_hi <<< 8) ||| (w_lo >>> 24) ||| (w_hi >>> 8)) &&& 0xFFFFFFFF
      w_lo = w_lo ||| ((((t10_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t10_lo >>> 1) &&& 0x7F7F7F7F)) &&& m_lo)
      w_hi = w_hi ||| ((((t10_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t10_hi >>> 1) &&& 0x7F7F7F7F)) &&& m_hi)
      fill_bishops_loop1(m_lo, m_hi, last_lo, last_hi, w_lo, w_hi)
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
    t438 = ((dark_lo &&& (dark_lo - 1)) ||| if(dark_lo != 0, do: dark_hi, else: dark_hi &&& (dark_hi - 1))) != 0
    t439 = ((light_lo &&& (light_lo - 1)) ||| if(light_lo != 0, do: light_hi, else: light_hi &&& (light_hi - 1))) != 0
    {if(t438, do: 0x55AA55AA, else: 0) ||| if(t439, do: 0xAA55AA55, else: 0), if(t438, do: 0x55AA55AA, else: 0) ||| if(t439, do: 0xAA55AA55, else: 0)}
  end

  defp take_census(b, side, c) do
    c = census(c, side: side)
    {t440, t441} = elem(b, @white ||| @pawn)
    c = census(c, wp_lo: t440, wp_hi: t441)
    {t442, t443} = elem(b, @black ||| @pawn)
    c = census(c, bp_lo: t442, bp_hi: t443)
    {t444, t445} = elem(b, @white ||| @king)
    c = census(c, wk_lo: t444, wk_hi: t445)
    {t446, t447} = elem(b, @black ||| @king)
    c = census(c, bk_lo: t446, bk_hi: t447)
    {t448, t449} = elem(b, @white ||| @bishop)
    c = census(c, wb_lo: t448, wb_hi: t449)
    {t450, t451} = elem(b, @black ||| @bishop)
    c = census(c, bb_lo: t450, bb_hi: t451)
    {t452, t453} = twin_squares(census(c, :wb_lo), census(c, :wb_hi))
    c = census(c, w_twin_lo: t452, w_twin_hi: t453)
    {t454, t455} = twin_squares(census(c, :bb_lo), census(c, :bb_hi))
    census(c, b_twin_lo: t454, b_twin_hi: t455)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater?
  defp net_leaks(c, s, flagged) do
    white = flagged == @white
    {t456, t457} = if(white, do: (t11_lo = ((reach(s, :b_bish_lo) <<< 8) ||| (reach(s, :b_bish_lo) >>> 8) ||| (reach(s, :b_bish_hi) <<< 24)) &&& 0xFFFFFFFF; t11_hi = ((reach(s, :b_bish_hi) <<< 8) ||| (reach(s, :b_bish_lo) >>> 24) ||| (reach(s, :b_bish_hi) >>> 8)) &&& 0xFFFFFFFF; t12_lo = ((reach(s, :b_cone_lo) >>> 8) ||| (reach(s, :b_cone_hi) <<< 24)) &&& 0xFFFFFFFF; t12_hi = reach(s, :b_cone_hi) >>> 8; {((t11_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t11_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t12_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t12_lo >>> 1) &&& 0x7F7F7F7F), ((t11_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t11_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t12_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t12_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t13_lo = ((reach(s, :w_bish_lo) <<< 8) ||| (reach(s, :w_bish_lo) >>> 8) ||| (reach(s, :w_bish_hi) <<< 24)) &&& 0xFFFFFFFF; t13_hi = ((reach(s, :w_bish_hi) <<< 8) ||| (reach(s, :w_bish_lo) >>> 24) ||| (reach(s, :w_bish_hi) >>> 8)) &&& 0xFFFFFFFF; t14_lo = (reach(s, :w_cone_lo) <<< 8) &&& 0xFFFFFFFF; t14_hi = ((reach(s, :w_cone_hi) <<< 8) ||| (reach(s, :w_cone_lo) >>> 24)) &&& 0xFFFFFFFF; {((t13_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t13_lo >>> 1) &&& 0x7F7F7F7F) ||| ((t14_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t14_lo >>> 1) &&& 0x7F7F7F7F), ((t13_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t13_hi >>> 1) &&& 0x7F7F7F7F) ||| ((t14_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t14_hi >>> 1) &&& 0x7F7F7F7F)}))
    hits_lo = t456
    hits_hi = t457
    king_lo = if(white, do: reach(s, :w_king_lo), else: reach(s, :b_king_lo))
    king_hi = if(white, do: reach(s, :w_king_hi), else: reach(s, :b_king_hi))
    {t458, t459} = zone(if(white, do: reach(s, :b_king_lo), else: reach(s, :w_king_lo)), if(white, do: reach(s, :b_king_hi), else: reach(s, :w_king_hi)))
    free_lo = bnot(if(white, do: reach(s, :w_cone_lo), else: reach(s, :b_cone_lo)) ||| reach(s, :boxed_lo) ||| t458 ||| hits_lo) &&& 0xFFFFFFFF
    free_hi = bnot(if(white, do: reach(s, :w_cone_hi), else: reach(s, :b_cone_hi)) ||| reach(s, :boxed_hi) ||| t459 ||| hits_hi) &&& 0xFFFFFFFF
    spare_lo = free_lo &&& bnot(if(white, do: reach(s, :w_bish_lo), else: reach(s, :b_bish_lo)))
    spare_hi = free_hi &&& bnot(if(white, do: reach(s, :w_bish_hi), else: reach(s, :b_bish_hi)))
    two_lo = ((free_lo <<< 8) ||| (free_lo >>> 8) ||| (free_hi <<< 24)) &&& (((free_lo <<< 1) &&& 0xFEFEFEFE) ||| ((free_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(if(white, do: census(c, :w_twin_lo), else: census(c, :b_twin_lo)))
    two_hi = ((free_hi <<< 8) ||| (free_lo >>> 24) ||| (free_hi >>> 8)) &&& (((free_hi <<< 1) &&& 0xFEFEFEFE) ||| ((free_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(if(white, do: census(c, :w_twin_hi), else: census(c, :b_twin_hi)))
    ((hits_lo &&& king_lo &&& bnot(((spare_lo <<< 1) &&& 0xFEFEFEFE) ||| ((spare_lo >>> 1) &&& 0x7F7F7F7F) ||| (spare_lo <<< 8) ||| (spare_lo >>> 8) ||| (spare_hi <<< 24) ||| two_lo)) ||| (hits_hi &&& king_hi &&& bnot(((spare_hi <<< 1) &&& 0xFEFEFEFE) ||| ((spare_hi >>> 1) &&& 0x7F7F7F7F) ||| (spare_hi <<< 8) ||| (spare_lo >>> 24) ||| (spare_hi >>> 8) ||| two_hi))) != 0
  end

  # Of the sides in ask, those whose king the net can catch.
  defp net_leaks_to(c, s, ask) do
    leaks = 0
    leaks = if (ask &&& @ask_white) != 0 and net_leaks(c, s, @white), do: leaks ||| @ask_white, else: leaks
    if (ask &&& @ask_black) != 0 and net_leaks(c, s, @black), do: leaks ||| @ask_black, else: leaks
  end

  # The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
  # ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
  # enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
  # `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
  # squares it can never step to; block: squares a bishop's line never crosses.
  defp diagonal_meets(from, block_lo, block_hi, squares_lo, squares_hi) do
    {t461, t462} = bishop_from(from, block_lo, block_hi)
    ((t461 &&& squares_lo) ||| (t462 &&& squares_hi)) != 0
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
      {t465, t466} = king_from(k)
      if ((t465 &&& bnot(closed_lo)) ||| (t466 &&& bnot(closed_hi))) != 0 do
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
      {t467, t468} = if(white, do: (t15_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t15_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t15_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t15_lo >>> 1) &&& 0x7F7F7F7F), ((t15_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t15_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t16_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t16_hi = king_hi >>> 8; {((t16_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t16_lo >>> 1) &&& 0x7F7F7F7F), ((t16_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t16_hi >>> 1) &&& 0x7F7F7F7F)}))
      checking_lo = t467 &&& pawns_lo
      checking_hi = t468 &&& pawns_hi
      if (checking_lo ||| checking_hi) == 0 do
        {king_lo, king_hi}
      else
        {t469, t470} = king_from(lsb(king_lo, king_hi))
        {t471, t472} = if(not white, do: (t17_lo = (pawns_lo <<< 8) &&& 0xFFFFFFFF; t17_hi = ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t17_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t17_lo >>> 1) &&& 0x7F7F7F7F), ((t17_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t17_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t18_lo = ((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF; t18_hi = pawns_hi >>> 8; {((t18_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t18_lo >>> 1) &&& 0x7F7F7F7F), ((t18_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t18_hi >>> 1) &&& 0x7F7F7F7F)}))
        {t473, t474} = king_from(lsb(enemy_lo, enemy_hi))
        steps_lo = t469 &&& bnot(own_lo) &&& bnot(t471) &&& bnot(t473)
        steps_hi = t470 &&& bnot(own_hi) &&& bnot(t472) &&& bnot(t474)
        if (steps_lo ||| steps_hi) == 0 or ({t475, t476} = if(not white, do: (t19_lo = (checking_lo <<< 8) &&& 0xFFFFFFFF; t19_hi = ((checking_hi <<< 8) ||| (checking_lo >>> 24)) &&& 0xFFFFFFFF; {((t19_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t19_lo >>> 1) &&& 0x7F7F7F7F), ((t19_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t19_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t20_lo = ((checking_lo >>> 8) ||| (checking_hi <<< 24)) &&& 0xFFFFFFFF; t20_hi = checking_hi >>> 8; {((t20_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t20_lo >>> 1) &&& 0x7F7F7F7F), ((t20_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t20_hi >>> 1) &&& 0x7F7F7F7F)})); ((t475 &&& own_lo) ||| (t476 &&& own_hi)) != 0) do
          {king_lo, king_hi}
        else
          {steps_lo, steps_hi}
        end
      end
    end
  end

  # One level of the lock detector: walls . fixed pawns . the kings' reaches . the squares they take on
  # . walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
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
    {t477, t478} = fill_north(wp_lo, wp_hi, bnot((bp_lo &&& bnot(wk_lo)) ||| frozen_lo) &&& 0xFFFFFFFF, bnot((bp_hi &&& bnot(wk_hi)) ||| frozen_hi) &&& 0xFFFFFFFF)
    t21_lo = t477
    t21_hi = t478
    {t479, t480} = fill_south(bp_lo, bp_hi, bnot((wp_lo &&& bnot(bk_lo)) ||| frozen_lo) &&& 0xFFFFFFFF, bnot((wp_hi &&& bnot(bk_hi)) ||| frozen_hi) &&& 0xFFFFFFFF)
    t22_lo = t479
    t22_hi = t480
    t481 = ((t21_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t21_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t22_lo &&& 0x000000FF) ||| ((t481 <<< 8) &&& t22_lo) ||| (t21_hi &&& 0xFF000000) ||| ((((((t21_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t21_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t481 >>> 24)) &&& t22_hi)) != 0 do
      {false, out}
    else
      {t484, t485} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
      near_white_lo = t484
      near_white_hi = t485
      {t488, t489} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
      near_black_lo = t488
      near_black_hi = t489
      {t492, t493} = if((frozen_lo ||| frozen_hi) == 0 and census(c, :side) == @white, do: check_seed(c), else: {wk_lo, wk_hi})
      w_seed_lo = t492
      w_seed_hi = t493
      {t496, t497} = if((frozen_lo ||| frozen_hi) == 0 and census(c, :side) == @black, do: check_seed(c), else: {bk_lo, bk_hi})
      b_seed_lo = t496
      b_seed_hi = t497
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
      t498 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t498 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t498 >>> 8)
      t499 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t499 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t499 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        lock_level_next1(c, out, wp_lo, wp_hi, bp_lo, bp_hi, near_white_lo, near_white_hi, near_black_lo, near_black_hi, w_seed_lo, w_seed_hi, b_seed_lo, b_seed_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi, w_guard_lo, w_guard_hi, b_guard_lo, b_guard_hi)
      else
        t23_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t23_hi = bf_hi >>> 8
        b_hits_lo = ((t23_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t23_lo >>> 1) &&& 0x7F7F7F7F)
        b_hits_hi = ((t23_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t23_hi >>> 1) &&& 0x7F7F7F7F)
        t24_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t24_hi = ((wf_hi <<< 8) ||| (wf_lo >>> 24)) &&& 0xFFFFFFFF
        w_hits_lo = ((t24_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t24_lo >>> 1) &&& 0x7F7F7F7F)
        w_hits_hi = ((t24_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t24_hi >>> 1) &&& 0x7F7F7F7F)
        {w_lo, w_hi} = fill_king(w_king_lo, w_king_hi, bnot(wf_lo ||| b_hits_lo ||| near_black_lo) &&& 0xFFFFFFFF, bnot(wf_hi ||| b_hits_hi ||| near_black_hi) &&& 0xFFFFFFFF)
        {b_lo, b_hi} = fill_king(b_king_lo, b_king_hi, bnot(bf_lo ||| w_hits_lo ||| near_white_lo) &&& 0xFFFFFFFF, bnot(bf_hi ||| w_hits_hi ||| near_white_hi) &&& 0xFFFFFFFF)
        if (white_frozen and (w_lo != wk_lo or w_hi != wk_hi)) or (black_frozen and (b_lo != bk_lo or b_hi != bk_hi)) do
          {false, out}   # the frozen king can move
        else
          t25_lo = b_take_lo ||| b_lo
          t25_hi = b_take_hi ||| b_hi
          {t504, t505} = fill_south(t25_lo &&& bnot(b_wall_lo), t25_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
          bt_lo = (t25_lo ||| (t504 >>> 8) ||| (t505 <<< 24)) &&& 0xFFFFFFFF
          bt_hi = t25_hi ||| (t505 >>> 8)
          t26_lo = w_take_lo ||| w_lo
          t26_hi = w_take_hi ||| w_hi
          {t506, t507} = fill_north(t26_lo &&& bnot(w_wall_lo), t26_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
          wt_lo = (t26_lo ||| (t506 <<< 8)) &&& 0xFFFFFFFF
          wt_hi = (t26_hi ||| (t507 <<< 8) ||| (t506 >>> 24)) &&& 0xFFFFFFFF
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
              {t508, t509} = stalemate_guard(w_taken_lo, w_taken_hi, w_lo, w_hi, wf_lo ||| b_hits_lo, wf_hi ||| b_hits_hi, b_lo, b_hi, (census(c, :bb_lo) ||| census(c, :bb_hi)) != 0, block_lo, block_hi)
              wg_lo = t508
              wg_hi = t509
              {wg_lo, wg_hi}
            else
              {wg_lo, wg_hi}
            end
          {bg_lo, bg_hi} =
            if (census(c, :bb_lo) ||| census(c, :bb_hi)) == 0 and (b_taken_lo ||| b_taken_hi) != 0 and bp_lo == bf_lo and bp_hi == bf_hi do
              {t510, t511} = stalemate_guard(b_taken_lo, b_taken_hi, b_lo, b_hi, bf_lo ||| w_hits_lo, bf_hi ||| w_hits_hi, w_lo, w_hi, (census(c, :wb_lo) ||| census(c, :wb_hi)) != 0, block_lo, block_hi)
              bg_lo = t510
              bg_hi = t511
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
        t27_lo = ((b_fixed_lo >>> 8) ||| (b_fixed_hi <<< 24)) &&& 0xFFFFFFFF
        t27_hi = b_fixed_hi >>> 8
        {t512, t513} = fill_king(w_seed_lo, w_seed_hi, bnot(w_fixed_lo ||| ((t27_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t27_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo ||| (bp_lo &&& b_guard_lo)) &&& 0xFFFFFFFF, bnot(w_fixed_hi ||| ((t27_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t27_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi ||| (bp_hi &&& b_guard_hi)) &&& 0xFFFFFFFF)
        w_king_lo = t512
        w_king_hi = t513
        t28_lo = (w_fixed_lo <<< 8) &&& 0xFFFFFFFF
        t28_hi = ((w_fixed_hi <<< 8) ||| (w_fixed_lo >>> 24)) &&& 0xFFFFFFFF
        {t514, t515} = fill_king(b_seed_lo, b_seed_hi, bnot(b_fixed_lo ||| ((t28_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t28_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo ||| (wp_lo &&& w_guard_lo)) &&& 0xFFFFFFFF, bnot(b_fixed_hi ||| ((t28_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t28_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi ||| (wp_hi &&& w_guard_hi)) &&& 0xFFFFFFFF)
        b_king_lo = t514
        b_king_hi = t515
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
    t520 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t520 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t520 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, out}
    else
      if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
        {t521, t522} = fill_bishops(w_bish_lo, w_bish_hi, bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF, bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF)
        w_bish_lo = t521
        w_bish_hi = t522
        {t523, t524} = fill_bishops(b_bish_lo, b_bish_hi, bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF, bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF)
        b_bish_lo = t523
        b_bish_hi = t524
        t29_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF   # a bishop meets a pawn's path
        t29_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
        t30_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t30_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
        if (((((t29_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t29_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t30_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t30_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t29_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t29_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t30_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t30_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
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
    {t527, t528} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
    near_white_lo = t527
    near_white_hi = t528
    {t531, t532} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
    near_black_lo = t531
    near_black_hi = t532
    {t533, t534} = fill_north(wp_lo, wp_hi, bnot((bp_lo &&& bnot(family(g, :w_take_lo))) ||| wall_lo) &&& 0xFFFFFFFF, bnot((bp_hi &&& bnot(family(g, :w_take_hi))) ||| wall_hi) &&& 0xFFFFFFFF)
    t31_lo = t533
    t31_hi = t534
    {t535, t536} = fill_south(bp_lo, bp_hi, bnot((wp_lo &&& bnot(family(g, :b_take_lo))) ||| wall_lo) &&& 0xFFFFFFFF, bnot((wp_hi &&& bnot(family(g, :b_take_hi))) ||| wall_hi) &&& 0xFFFFFFFF)
    t32_lo = t535
    t32_hi = t536
    t537 = ((t31_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t31_lo >>> 1) &&& 0x7F7F7F7F)
    if ((t32_lo &&& 0x000000FF) ||| ((t537 <<< 8) &&& t32_lo) ||| (t31_hi &&& 0xFF000000) ||| ((((((t31_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t31_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t537 >>> 24)) &&& t32_hi)) != 0 do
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
      t538 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t538 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t538 >>> 8)
      t539 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t539 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t539 >>> 24))
      if w_wall_lo == w_wall_before_lo and w_wall_hi == w_wall_before_hi and b_wall_lo == b_wall_before_lo and b_wall_hi == b_wall_before_hi and wf_lo == w_fixed_lo and wf_hi == w_fixed_hi and bf_lo == b_fixed_lo and bf_hi == b_fixed_hi do
        family_level_next1(g, wp_lo, wp_hi, bp_lo, bp_hi, w_fixed_lo, w_fixed_hi, b_fixed_lo, b_fixed_hi, w_king_lo, w_king_hi, b_king_lo, b_king_hi, w_take_lo, w_take_hi, b_take_lo, b_take_hi, w_wall_lo, w_wall_hi, b_wall_lo, b_wall_hi)
      else
        t33_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
        t33_hi = bf_hi >>> 8
        {w_lo, w_hi} = fill_king(w_king_lo, w_king_hi, bnot(wf_lo ||| ((t33_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t33_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo) &&& 0xFFFFFFFF, bnot(wf_hi ||| ((t33_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t33_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi) &&& 0xFFFFFFFF)
        t34_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
        t34_hi = ((wf_hi <<< 8) ||| (wf_lo >>> 24)) &&& 0xFFFFFFFF
        {b_lo, b_hi} = fill_king(b_king_lo, b_king_hi, bnot(bf_lo ||| ((t34_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t34_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo) &&& 0xFFFFFFFF, bnot(bf_hi ||| ((t34_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t34_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi) &&& 0xFFFFFFFF)
        if (white_frozen and (w_lo != wk_lo or w_hi != wk_hi)) or (black_frozen and (b_lo != bk_lo or b_hi != bk_hi)) do
          {false, g}
        else
          t35_lo = b_take_lo ||| b_lo
          t35_hi = b_take_hi ||| b_hi
          {t544, t545} = fill_south(t35_lo &&& bnot(b_wall_lo), t35_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
          bt_lo = (t35_lo ||| (t544 >>> 8) ||| (t545 <<< 24)) &&& 0xFFFFFFFF
          bt_hi = t35_hi ||| (t545 >>> 8)
          t36_lo = w_take_lo ||| w_lo
          t36_hi = w_take_hi ||| w_hi
          {t546, t547} = fill_north(t36_lo &&& bnot(w_wall_lo), t36_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
          wt_lo = (t36_lo ||| (t546 <<< 8)) &&& 0xFFFFFFFF
          wt_hi = (t36_hi ||| (t547 <<< 8) ||| (t546 >>> 24)) &&& 0xFFFFFFFF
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
    t552 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t552 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t552 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, g}
    else
      if (w_bish_lo ||| b_bish_lo ||| w_bish_hi ||| b_bish_hi) != 0 do
        {t553, t554} = fill_bishops(w_bish_lo, w_bish_hi, bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF, bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF)
        w_bish_lo = t553
        w_bish_hi = t554
        {t555, t556} = fill_bishops(b_bish_lo, b_bish_hi, bnot(w_fixed_lo ||| b_fixed_lo) &&& 0xFFFFFFFF, bnot(w_fixed_hi ||| b_fixed_hi) &&& 0xFFFFFFFF)
        b_bish_lo = t555
        b_bish_hi = t556
        t37_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t37_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
        t38_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
        t38_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
        if (((((t37_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t37_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t38_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t38_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t37_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t37_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t38_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t38_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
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
    {t1272, g} = family_level(c, g, frozen_lo, frozen_hi)
    if not t1272 do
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
        {t1274, g} = family_proves(c, g, frozen_lo, frozen_hi, held_lo, held_hi, ask)
        ask = t1274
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
      {t562, t563} = if(state == 1, do: ({t558, t559} = elem(gap, i); {((t558 >>> 8) ||| (t559 <<< 24)) &&& 0xFFFFFFFF, t559 >>> 8}), else: ({t560, t561} = elem(gap, i); {(t560 <<< 8) &&& 0xFFFFFFFF, ((t561 <<< 8) ||| (t560 >>> 24)) &&& 0xFFFFFFFF}))
      pawn_lo = t562
      pawn_hi = t563
      rest = div(rest, 3)
      if state == 0 do
        {t564, t565} = elem(gap, i)
        g = family(g, wall_lo: family(g, :wall_lo) ||| t564)
        g = family(g, wall_hi: family(g, :wall_hi) ||| t565)
        {t566, t567} = elem(gap, i)
        {t568, t569} = elem(gap, i)
        held_lo = (held_lo ||| (t566 >>> 8) ||| (t567 <<< 24) ||| (t568 <<< 8)) &&& 0xFFFFFFFF
        held_hi = (held_hi ||| (t567 >>> 8) ||| (t569 <<< 8) ||| (t568 >>> 24)) &&& 0xFFFFFFFF
        families_prove_loop3(i + 1, k, sets, gap, f, g, held_lo, held_hi, rest)
      else
        g =
          if state == 1 do
            {t570, t571} = elem(gap, i)
            family(g, wp_lo: (family(g, :wp_lo) &&& bnot(pawn_lo)) ||| t570, wp_hi: (family(g, :wp_hi) &&& bnot(pawn_hi)) ||| t571)
          else
            {t572, t573} = elem(gap, i)
            family(g, bp_lo: (family(g, :bp_lo) &&& bnot(pawn_lo)) ||| t572, bp_hi: (family(g, :bp_hi) &&& bnot(pawn_hi)) ||| t573)
          end
        from = 6 * (f - state * elem(@power_of_3, i))
        {t574, t575} = Map.fetch!(sets, from)
        {t576, t577} = elem(gap, i)
        g = family(g, w_king_lo: family(g, :w_king_lo) ||| (t574 &&& bnot(t576)))
        g = family(g, w_king_hi: family(g, :w_king_hi) ||| (t575 &&& bnot(t577)))
        {t578, t579} = Map.fetch!(sets, from + 1)
        {t580, t581} = elem(gap, i)
        g = family(g, b_king_lo: family(g, :b_king_lo) ||| (t578 &&& bnot(t580)))
        g = family(g, b_king_hi: family(g, :b_king_hi) ||| (t579 &&& bnot(t581)))
        {t582, t583} = Map.fetch!(sets, from + 2)
        g = family(g, w_take_lo: family(g, :w_take_lo) ||| t582)
        g = family(g, w_take_hi: family(g, :w_take_hi) ||| t583)
        {t584, t585} = Map.fetch!(sets, from + 3)
        g = family(g, b_take_lo: family(g, :b_take_lo) ||| t584)
        g = family(g, b_take_hi: family(g, :b_take_hi) ||| t585)
        {t586, t587} = Map.fetch!(sets, from + 4)
        {t588, t589} = elem(gap, i)
        g = family(g, w_bish_lo: family(g, :w_bish_lo) ||| (t586 &&& bnot(t588)))
        g = family(g, w_bish_hi: family(g, :w_bish_hi) ||| (t587 &&& bnot(t589)))
        {t590, t591} = Map.fetch!(sets, from + 5)
        {t592, t593} = elem(gap, i)
        g = family(g, b_bish_lo: family(g, :b_bish_lo) ||| (t590 &&& bnot(t592)))
        g = family(g, b_bish_hi: family(g, :b_bish_hi) ||| (t591 &&& bnot(t593)))
        families_prove_loop3(i + 1, k, sets, gap, f, g, held_lo, held_hi, rest)
      end
    else
      {g, held_lo, held_hi}
    end
  end

  defp families_prove_loop1(i, gaps_lo, gaps_hi, k, gap) do
    if i < k do
      t557 = lsb(gaps_lo, gaps_hi)
      gap = put_elem(gap, i, {bit_lo(t557), bit_hi(t557)})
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
      {t1276, g} = family_level(c, g, frozen_lo, frozen_hi)
      if not t1276 do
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
    t1255 = false
    {s, t1255} =
      if rest != 0 do
        {t1275, s} = lock_level(c, frozen_lo, frozen_hi)
        t1255 = t1275
        {s, t1255}
      else
        {s, t1255}
      end
    if t1255, do: proven ||| (rest &&& bnot(net_leaks_to(c, s, rest))), else: proven
  end

  # Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  # another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  # it only stands in the way.
  Record.defrecordp(:boxes, wx_lo: 0, wx_hi: 0, bx_lo: 0, bx_hi: 0, w_steps_lo: 0, w_steps_hi: 0, b_steps_lo: 0, b_steps_hi: 0, wk_holds: false, bk_holds: false)

  # The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  defp boxed_steps(knights_lo, knights_hi, rooks_lo, rooks_hi, queens_lo, queens_hi, own_lo, own_hi) do
    straight_lo = rooks_lo ||| queens_lo
    straight_hi = rooks_hi ||| queens_hi
    t39_lo = ((queens_lo <<< 8) ||| (queens_lo >>> 8) ||| (queens_hi <<< 24)) &&& 0xFFFFFFFF
    t39_hi = ((queens_hi <<< 8) ||| (queens_lo >>> 24) ||| (queens_hi >>> 8)) &&& 0xFFFFFFFF
    steps_lo = (((straight_lo <<< 1) &&& 0xFEFEFEFE) ||| ((straight_lo >>> 1) &&& 0x7F7F7F7F) ||| (straight_lo <<< 8) ||| (straight_lo >>> 8) ||| (straight_hi <<< 24) ||| ((t39_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t39_lo >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
    steps_hi = (((straight_hi <<< 1) &&& 0xFEFEFEFE) ||| ((straight_hi >>> 1) &&& 0x7F7F7F7F) ||| (straight_hi <<< 8) ||| (straight_lo >>> 24) ||| (straight_hi >>> 8) ||| ((t39_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t39_hi >>> 1) &&& 0x7F7F7F7F)) &&& 0xFFFFFFFF
    if ((steps_lo &&& bnot(own_lo)) ||| (steps_hi &&& bnot(own_hi))) != 0 do
      {0, 0}
    else
      {steps_lo, steps_hi} = boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi)
      t596 = ((steps_lo &&& bnot(own_lo)) ||| (steps_hi &&& bnot(own_hi))) != 0
      {if(t596, do: 0, else: steps_lo), if(t596, do: 0, else: steps_hi)}
    end
  end

  defp boxed_steps_loop1(knights_lo, knights_hi, steps_lo, steps_hi) do
    if (knights_lo ||| knights_hi) != 0 do
      {t594, t595} = knight_from(lsb(knights_lo, knights_hi))
      steps_lo = steps_lo ||| t594
      steps_hi = steps_hi ||| t595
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
      t597 = lsb(m_lo, m_hi)
      one_lo = bit_lo(t597)
      one_hi = bit_hi(t597)
      {m_lo, m_hi} = pop(m_lo, m_hi)
      t40_lo = ((one_lo <<< 8) ||| (one_lo >>> 8) ||| (one_hi <<< 24)) &&& 0xFFFFFFFF
      t40_hi = ((one_hi <<< 8) ||| (one_lo >>> 24) ||| (one_hi >>> 8)) &&& 0xFFFFFFFF
      if (((((t40_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t40_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(held_lo ||| last_lo)) ||| ((((t40_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t40_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(held_hi ||| last_hi))) != 0 do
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
    {t600, t601} = if(white_frozen, do: zone(wk_lo, wk_hi), else: {0, 0})
    near_white_lo = t600
    near_white_hi = t601
    {t604, t605} = if(black_frozen, do: zone(bk_lo, bk_hi), else: {0, 0})
    near_black_lo = t604
    near_black_hi = t605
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
    t628 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)
    if ((b_cone_lo &&& 0x000000FF) ||| ((t628 <<< 8) &&& b_cone_lo) ||| (w_cone_hi &&& 0xFF000000) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t628 >>> 24)) &&& b_cone_hi)) != 0 do
      {false, out}
    else
      t629 = ((w_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_lo >>> 1) &&& 0x7F7F7F7F)   # a pawn can take one
      t630 = ((b_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((b_cone_hi >>> 1) &&& 0x7F7F7F7F)
      if (((t629 <<< 8) &&& bx_lo) ||| ((((((b_cone_lo <<< 1) &&& 0xFEFEFEFE) ||| ((b_cone_lo >>> 1) &&& 0x7F7F7F7F)) >>> 8) ||| (t630 <<< 24)) &&& wx_lo) ||| ((((((w_cone_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_cone_hi >>> 1) &&& 0x7F7F7F7F)) <<< 8) ||| (t629 >>> 24)) &&& bx_hi) ||| ((t630 >>> 8) &&& wx_hi)) != 0 do
        {false, out}
      else
        if (white_frozen and (w_king_lo != wk_lo or w_king_hi != wk_hi)) or (black_frozen and (b_king_lo != bk_lo or b_king_hi != bk_hi)) do
          {false, out}
        else
          t45_lo = ((w_bish_lo <<< 8) ||| (w_bish_lo >>> 8) ||| (w_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t45_hi = ((w_bish_hi <<< 8) ||| (w_bish_lo >>> 24) ||| (w_bish_hi >>> 8)) &&& 0xFFFFFFFF
          t46_lo = ((b_bish_lo <<< 8) ||| (b_bish_lo >>> 8) ||| (b_bish_hi <<< 24)) &&& 0xFFFFFFFF
          t46_hi = ((b_bish_hi <<< 8) ||| (b_bish_lo >>> 24) ||| (b_bish_hi >>> 8)) &&& 0xFFFFFFFF
          if (((((t45_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t45_lo >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_lo) ||| ((((t46_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t46_lo >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_lo) ||| ((((t45_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t45_hi >>> 1) &&& 0x7F7F7F7F)) &&& b_cone_hi) ||| ((((t46_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t46_hi >>> 1) &&& 0x7F7F7F7F)) &&& w_cone_hi)) != 0 do
            {false, out}
          else
            # does every step square stay held?
            {t631, t632} = still_bishops(census(c, :wb_lo), census(c, :wb_hi), w_fixed_lo ||| w_last_lo, w_fixed_hi ||| w_last_hi, b_king_lo ||| b_bish_lo, b_king_hi ||| b_bish_hi)
            t633 = white_frozen and boxes(x, :wk_holds)
            w_held_lo = w_fixed_lo ||| w_last_lo ||| t631 ||| if(t633, do: wk_lo, else: 0)
            w_held_hi = w_fixed_hi ||| w_last_hi ||| t632 ||| if(t633, do: wk_hi, else: 0)
            {t634, t635} = still_bishops(census(c, :bb_lo), census(c, :bb_hi), b_fixed_lo ||| b_last_lo, b_fixed_hi ||| b_last_hi, w_king_lo ||| w_bish_lo, w_king_hi ||| w_bish_hi)
            t636 = black_frozen and boxes(x, :bk_holds)
            b_held_lo = b_fixed_lo ||| b_last_lo ||| t634 ||| if(t636, do: bk_lo, else: 0)
            b_held_hi = b_fixed_hi ||| b_last_hi ||| t635 ||| if(t636, do: bk_hi, else: 0)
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
      t606 = b_wall_hi ||| w_fixed_hi
      wf_lo = w_fixed_lo &&& w_wall_lo &&& (((b_wall_lo ||| w_fixed_lo) >>> 8) ||| (t606 <<< 24))
      wf_hi = w_fixed_hi &&& w_wall_hi &&& (t606 >>> 8)
      t607 = w_wall_lo ||| b_fixed_lo
      bf_lo = b_fixed_lo &&& b_wall_lo &&& (t607 <<< 8)
      bf_hi = b_fixed_hi &&& b_wall_hi &&& (((w_wall_hi ||| b_fixed_hi) <<< 8) ||| (t607 >>> 24))
      {wc_lo, wc_hi} = fill_north(w_cone_lo, w_cone_hi, bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
      {bc_lo, bc_hi} = fill_south(b_cone_lo, b_cone_hi, bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
      {w_still_lo, w_still_hi} = still_bishops(census(c, :wb_lo), census(c, :wb_hi), wf_lo ||| w_boxed_lo, wf_hi ||| w_boxed_hi, b_king_lo ||| b_bish_lo, b_king_hi ||| b_bish_hi)
      {b_still_lo, b_still_hi} = still_bishops(census(c, :bb_lo), census(c, :bb_hi), bf_lo ||| b_boxed_lo, bf_hi ||| b_boxed_hi, w_king_lo ||| w_bish_lo, w_king_hi ||| w_bish_hi)
      t41_lo = ((bf_lo >>> 8) ||| (bf_hi <<< 24)) &&& 0xFFFFFFFF
      t41_hi = bf_hi >>> 8
      {w_lo, w_hi} = fill_king(w_king_lo, w_king_hi, bnot(wf_lo ||| ((t41_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t41_lo >>> 1) &&& 0x7F7F7F7F) ||| near_black_lo ||| w_boxed_lo ||| w_still_lo) &&& 0xFFFFFFFF, bnot(wf_hi ||| ((t41_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t41_hi >>> 1) &&& 0x7F7F7F7F) ||| near_black_hi ||| w_boxed_hi ||| w_still_hi) &&& 0xFFFFFFFF)
      t42_lo = (wf_lo <<< 8) &&& 0xFFFFFFFF
      t42_hi = ((wf_hi <<< 8) ||| (wf_lo >>> 24)) &&& 0xFFFFFFFF
      {b_lo, b_hi} = fill_king(b_king_lo, b_king_hi, bnot(bf_lo ||| ((t42_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t42_lo >>> 1) &&& 0x7F7F7F7F) ||| near_white_lo ||| b_boxed_lo ||| b_still_lo) &&& 0xFFFFFFFF, bnot(bf_hi ||| ((t42_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t42_hi >>> 1) &&& 0x7F7F7F7F) ||| near_white_hi ||| b_boxed_hi ||| b_still_hi) &&& 0xFFFFFFFF)
      {wb_lo, wb_hi} = fill_bishops(w_bish_lo, w_bish_hi, bnot(wf_lo ||| bf_lo) &&& 0xFFFFFFFF, bnot(wf_hi ||| bf_hi) &&& 0xFFFFFFFF)
      {bb_lo, bb_hi} = fill_bishops(b_bish_lo, b_bish_hi, bnot(wf_lo ||| bf_lo) &&& 0xFFFFFFFF, bnot(wf_hi ||| bf_hi) &&& 0xFFFFFFFF)
      t43_lo = b_take_lo ||| b_lo
      t43_hi = b_take_hi ||| b_hi
      {t624, t625} = fill_south(t43_lo &&& bnot(b_wall_lo), t43_hi &&& bnot(b_wall_hi), bnot(b_wall_lo) &&& 0xFFFFFFFF, bnot(b_wall_hi) &&& 0xFFFFFFFF)
      bt_lo = (t43_lo ||| (t624 >>> 8) ||| (t625 <<< 24)) &&& 0xFFFFFFFF
      bt_hi = t43_hi ||| (t625 >>> 8)
      t44_lo = w_take_lo ||| w_lo
      t44_hi = w_take_hi ||| w_hi
      {t626, t627} = fill_north(t44_lo &&& bnot(w_wall_lo), t44_hi &&& bnot(w_wall_hi), bnot(w_wall_lo) &&& 0xFFFFFFFF, bnot(w_wall_hi) &&& 0xFFFFFFFF)
      wt_lo = (t44_lo ||| (t626 <<< 8)) &&& 0xFFFFFFFF
      wt_hi = (t44_hi ||| (t627 <<< 8) ||| (t626 >>> 24)) &&& 0xFFFFFFFF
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
    {t637, t638} = elem(b, @white ||| @rook)
    {t639, t640} = elem(b, @white ||| @queen)
    w_lo = t637 ||| t639
    w_hi = t638 ||| t640
    {t641, t642} = elem(b, @black ||| @rook)
    {t643, t644} = elem(b, @black ||| @queen)
    v_lo = t641 ||| t643
    v_hi = t642 ||| t644
    {t645, t646} = elem(b, @white)
    {t647, t648} = elem(b, @black)
    (((((w_lo <<< 1) &&& 0xFEFEFEFE) ||| ((w_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t645)) ||| ((((v_lo <<< 1) &&& 0xFEFEFEFE) ||| ((v_lo >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t647)) ||| ((((w_hi <<< 1) &&& 0xFEFEFEFE) ||| ((w_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t646)) ||| ((((v_hi <<< 1) &&& 0xFEFEFEFE) ||| ((v_hi >>> 1) &&& 0x7F7F7F7F)) &&& bnot(t648))) != 0
  end

  # The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  defp boxed_test(b, side, castling, ask) do
    {wk_lo, wk_hi} = elem(b, @white ||| @king)
    {bk_lo, bk_hi} = elem(b, @black ||| @king)
    none_lo = 0
    none_hi = 0
    x = boxes()
    {t653, t654} = elem(b, @white ||| @knight)
    {t655, t656} = elem(b, @white ||| @rook)
    {t657, t658} = elem(b, @white ||| @queen)
    x = boxes(x, wx_lo: t653 ||| t655 ||| t657, wx_hi: t654 ||| t656 ||| t658)
    {t659, t660} = elem(b, @black ||| @knight)
    {t661, t662} = elem(b, @black ||| @rook)
    {t663, t664} = elem(b, @black ||| @queen)
    x = boxes(x, bx_lo: t659 ||| t661 ||| t663, bx_hi: t660 ||| t662 ||| t664, wk_holds: (castling &&& 3) == 0 and ({t665, t666} = elem(b, @white ||| @rook); t667 = wk_lo &&& 4; ((t665 &&& (((wk_lo &&& 0x00000040) >>> 1) ||| (t667 <<< 1))) ||| (t666 &&& (t667 >>> 31))) == 0), bk_holds: (castling &&& 12) == 0 and ({t668, t669} = elem(b, @black ||| @rook); t670 = bk_hi &&& 0x40000000; ((t668 &&& ((t670 &&& 0x1) <<< 31)) ||| (t669 &&& ((t670 >>> 1) ||| ((bk_hi &&& 0x04000000) <<< 1)))) == 0))
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    {t671, t672} = elem(b, @white ||| @knight)
    {t673, t674} = elem(b, @white ||| @rook)
    {t675, t676} = elem(b, @white ||| @queen)
    {t677, t678} = elem(b, @white)
    {t679, t680} = boxed_steps(t671, t672, t673, t674, t675, t676, t677 &&& bnot(if(boxes(x, :wk_holds), do: none_lo, else: wk_lo)), t678 &&& bnot(if(boxes(x, :wk_holds), do: none_hi, else: wk_hi)))
    x = boxes(x, w_steps_lo: t679, w_steps_hi: t680)
    if (boxes(x, :wx_lo) ||| boxes(x, :wx_hi)) != 0 and (boxes(x, :w_steps_lo) ||| boxes(x, :w_steps_hi)) == 0 do
      0
    else
      {t681, t682} = elem(b, @black ||| @knight)
      {t683, t684} = elem(b, @black ||| @rook)
      {t685, t686} = elem(b, @black ||| @queen)
      {t687, t688} = elem(b, @black)
      {t689, t690} = boxed_steps(t681, t682, t683, t684, t685, t686, t687 &&& bnot(if(boxes(x, :bk_holds), do: none_lo, else: bk_lo)), t688 &&& bnot(if(boxes(x, :bk_holds), do: none_hi, else: bk_hi)))
      x = boxes(x, b_steps_lo: t689, b_steps_hi: t690)
      if (boxes(x, :bx_lo) ||| boxes(x, :bx_hi)) != 0 and (boxes(x, :b_steps_lo) ||| boxes(x, :b_steps_hi)) == 0 do
        0
      else
        c = census()
        c = take_census(b, side, c)
        t47_lo = ((census(c, :wp_lo) <<< 8) ||| (census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& 0xFFFFFFFF
        t47_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24) ||| (census(c, :bp_hi) >>> 8)) &&& 0xFFFFFFFF
        held_lo = census(c, :wp_lo) ||| census(c, :bp_lo) ||| ((t47_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t47_lo >>> 1) &&& 0x7F7F7F7F)
        held_hi = census(c, :wp_hi) ||| census(c, :bp_hi) ||| ((t47_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t47_hi >>> 1) &&& 0x7F7F7F7F)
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
        {t692, t693} = if(i == 0, do: {0, 0}, else: (t691 = i == 1; {if(t691, do: wk_lo, else: bk_lo), if(t691, do: wk_hi, else: bk_hi)}))
        frozen_lo = t692
        frozen_hi = t693
        {t694, t695} = if(i == 1, do: {boxes(x, :wx_lo) ||| census(c, :wb_lo), boxes(x, :wx_hi) ||| census(c, :wb_hi)}, else: {boxes(x, :bx_lo) ||| census(c, :bb_lo), boxes(x, :bx_hi) ||| census(c, :bb_hi)})
        own_lo = t694
        own_hi = t695
        if (frozen_lo ||| frozen_hi) != 0 and ({t696, t697} = king_from(lsb(frozen_lo, frozen_hi)); ((t696 &&& bnot(held_lo ||| own_lo)) ||| (t697 &&& bnot(held_hi ||| own_hi))) != 0) do
          boxed_test_loop1(i + 1, wk_lo, wk_hi, bk_lo, bk_hi, x, c, held_lo, held_hi, open)
        else
          {t1277, s} = boxed_level(c, x, frozen_lo, frozen_hi)
          if t1277 do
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
    {t706, t707} = if(white, do: {(pawns_lo <<< 8) &&& 0xFFFFFFFF, ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF, pawns_hi >>> 8})
    up_lo = t706
    up_hi = t707
    {t708, t709} = if(not white, do: {(enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF, ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF, enemy_pawns_hi >>> 8})
    enemy_up_lo = t708
    enemy_up_hi = t709
    if ((enemy_up_lo &&& bnot(occ_lo)) ||| (enemy_up_hi &&& bnot(occ_hi))) != 0 and ((up_lo &&& bnot(occ_lo)) ||| (up_hi &&& bnot(occ_hi))) != 0 do
      false
    else
      {t710, t711} = if(white, do: (t48_lo = (pawns_lo <<< 8) &&& 0xFFFFFFFF; t48_hi = ((pawns_hi <<< 8) ||| (pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t48_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t48_lo >>> 1) &&& 0x7F7F7F7F), ((t48_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t48_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t49_lo = ((pawns_lo >>> 8) ||| (pawns_hi <<< 24)) &&& 0xFFFFFFFF; t49_hi = pawns_hi >>> 8; {((t49_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t49_lo >>> 1) &&& 0x7F7F7F7F), ((t49_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t49_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t710
      hits_hi = t711
      {t712, t713} = if(not white, do: (t50_lo = (enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF; t50_hi = ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t50_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t50_lo >>> 1) &&& 0x7F7F7F7F), ((t50_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t50_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t51_lo = ((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF; t51_hi = enemy_pawns_hi >>> 8; {((t51_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t51_lo >>> 1) &&& 0x7F7F7F7F), ((t51_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t51_hi >>> 1) &&& 0x7F7F7F7F)}))
      enemy_hits_lo = t712
      enemy_hits_hi = t713
      if ((hits_lo &&& (enemy_pawns_lo ||| enemy_king_lo)) ||| (hits_hi &&& (enemy_pawns_hi ||| enemy_king_hi))) != 0 do
        false   # a capture is left
      else
        one_lo = up_lo &&& bnot(occ_lo)
        one_hi = up_hi &&& bnot(occ_hi)
        {t716, t717} = if(white, do: (t714 = one_lo &&& 0x00FF0000; {(t714 <<< 8) &&& 0xFFFFFFFF, t714 >>> 24}), else: (t715 = one_hi &&& 0x0000FF00; {(t715 <<< 24) &&& 0xFFFFFFFF, t715 >>> 8}))
        two_lo = t716 &&& bnot(occ_lo)
        two_hi = t717 &&& bnot(occ_hi)
        pushes_lo = one_lo ||| two_lo
        pushes_hi = one_hi ||| two_hi
        {near_lo, near_hi} = king_from(lsb(enemy_king_lo, enemy_king_hi))
        {t720, t721} = king_from(lsb(king_lo, king_hi))
        steps_lo = t720 &&& bnot(pawns_lo) &&& bnot(enemy_hits_lo) &&& bnot(near_lo)
        steps_hi = t721 &&& bnot(pawns_hi) &&& bnot(enemy_hits_hi) &&& bnot(near_hi)
        check = ((king_lo &&& enemy_hits_lo) ||| (king_hi &&& enemy_hits_hi)) != 0
        if check and (steps_lo ||| steps_hi) == 0 do
          false   # mated now
        else
          stays = (pushes_lo ||| pushes_hi) != 0 and not check   # a pawn moves instead: the king stays
          if (steps_lo ||| steps_hi) == 0 and not stays do
            true   # stalemate now
          else
            # next to the king wherever it goes
            {t724, t725} = if(stays, do: king_from(lsb(king_lo, king_hi)), else: {0xFFFFFFFF, 0xFFFFFFFF})
            covered_lo = t724
            covered_hi = t725
            m_lo = steps_lo
            m_hi = steps_hi
            {covered_lo, covered_hi} = mater_stuck_loop1(covered_lo, covered_hi, m_lo, m_hi)
            t728 = (steps_lo ||| steps_hi) == 0   # a pawn may be freed
            if ((enemy_up_lo &&& bnot(pawns_lo ||| enemy_pawns_lo ||| enemy_king_lo ||| if(t728, do: king_lo, else: 0))) ||| (enemy_up_hi &&& bnot(pawns_hi ||| enemy_pawns_hi ||| enemy_king_hi ||| if(t728, do: king_hi, else: 0)))) != 0 do
              false
            else
              if ((enemy_hits_lo &&& pawns_lo) ||| (enemy_hits_hi &&& pawns_hi)) != 0 do
                false   # or take one
              else
                # these pawns keep their attacks
                {t731, t732} = if(not white, do: (t729 = up_lo &&& occ_lo; {(t729 <<< 8) &&& 0xFFFFFFFF, (((up_hi &&& occ_hi) <<< 8) ||| (t729 >>> 24)) &&& 0xFFFFFFFF}), else: (t730 = up_hi &&& occ_hi; {(((up_lo &&& occ_lo) >>> 8) ||| (t730 <<< 24)) &&& 0xFFFFFFFF, t730 >>> 8}))
                blocked_lo = pawns_lo &&& t731
                blocked_hi = pawns_hi &&& t732
                {t733, t734} = if(white, do: (t52_lo = (blocked_lo <<< 8) &&& 0xFFFFFFFF; t52_hi = ((blocked_hi <<< 8) ||| (blocked_lo >>> 24)) &&& 0xFFFFFFFF; {((t52_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t52_lo >>> 1) &&& 0x7F7F7F7F), ((t52_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t52_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t53_lo = ((blocked_lo >>> 8) ||| (blocked_hi <<< 24)) &&& 0xFFFFFFFF; t53_hi = blocked_hi >>> 8; {((t53_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t53_lo >>> 1) &&& 0x7F7F7F7F), ((t53_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t53_hi >>> 1) &&& 0x7F7F7F7F)}))
                if ((near_lo &&& bnot(enemy_pawns_lo ||| t733 ||| covered_lo)) ||| (near_hi &&& bnot(enemy_pawns_hi ||| t734 ||| covered_hi))) != 0 do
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
      {t726, t727} = king_from(lsb(m_lo, m_hi))
      covered_lo = covered_lo &&& t726
      covered_hi = covered_hi &&& t727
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

  # The forced step: kings and pawns only, the side to move in a pawn's check, and one legal move, its king's step.
  # Every line goes through it, so the lock of the position after it, written to `after`, proves this one.
  defp forced_step(b, side, after_) do
    them = bxor(side, @white)
    white = side == @white
    {king_lo, king_hi} = elem(b, side ||| @king)
    {own_lo, own_hi} = elem(b, side ||| @pawn)
    {enemies_lo, enemies_hi} = elem(b, them ||| @pawn)
    {t741, t742} = if(white, do: (t54_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t54_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t54_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t54_lo >>> 1) &&& 0x7F7F7F7F), ((t54_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t54_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t55_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t55_hi = king_hi >>> 8; {((t55_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t55_lo >>> 1) &&& 0x7F7F7F7F), ((t55_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t55_hi >>> 1) &&& 0x7F7F7F7F)}))
    checking_lo = t741 &&& enemies_lo
    checking_hi = t742 &&& enemies_hi
    if (checking_lo ||| checking_hi) == 0 do
      {false, after_}
    else
      {t743, t744} = king_from(lsb(king_lo, king_hi))
      {t745, t746} = if(not white, do: (t56_lo = (enemies_lo <<< 8) &&& 0xFFFFFFFF; t56_hi = ((enemies_hi <<< 8) ||| (enemies_lo >>> 24)) &&& 0xFFFFFFFF; {((t56_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t56_lo >>> 1) &&& 0x7F7F7F7F), ((t56_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t56_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t57_lo = ((enemies_lo >>> 8) ||| (enemies_hi <<< 24)) &&& 0xFFFFFFFF; t57_hi = enemies_hi >>> 8; {((t57_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t57_lo >>> 1) &&& 0x7F7F7F7F), ((t57_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t57_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t747, t748} = elem(b, them ||| @king)
      {t749, t750} = king_from(lsb(t747, t748))
      step_lo = t743 &&& bnot(own_lo) &&& bnot(t745) &&& bnot(t749)
      step_hi = t744 &&& bnot(own_hi) &&& bnot(t746) &&& bnot(t750)
      if (step_lo ||| step_hi) == 0 or ((step_lo &&& (step_lo - 1)) ||| if(step_lo != 0, do: step_hi, else: step_hi &&& (step_hi - 1))) != 0 or ({t751, t752} = if(not white, do: (t58_lo = (checking_lo <<< 8) &&& 0xFFFFFFFF; t58_hi = ((checking_hi <<< 8) ||| (checking_lo >>> 24)) &&& 0xFFFFFFFF; {((t58_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t58_lo >>> 1) &&& 0x7F7F7F7F), ((t58_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t58_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t59_lo = ((checking_lo >>> 8) ||| (checking_hi <<< 24)) &&& 0xFFFFFFFF; t59_hi = checking_hi >>> 8; {((t59_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t59_lo >>> 1) &&& 0x7F7F7F7F), ((t59_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t59_hi >>> 1) &&& 0x7F7F7F7F)})); ((t751 &&& own_lo) ||| (t752 &&& own_hi)) != 0) do
        {false, after_}
      else
        after_ = b
        after_ = put_elem(after_, side ||| @king, {step_lo, step_hi})
        {t753, t754} = elem(b, side)
        after_ = put_elem(after_, side, {(t753 &&& bnot(king_lo)) ||| step_lo, (t754 &&& bnot(king_hi)) ||| step_hi})
        after_ = put_elem(after_, them ||| @pawn, {enemies_lo &&& bnot(step_lo), enemies_hi &&& bnot(step_hi)})
        {t755, t756} = elem(b, them)
        after_ = put_elem(after_, them, {t755 &&& bnot(step_lo), t756 &&& bnot(step_hi)})
        {true, after_}
      end
    end
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  defp lock_board(b, side, castling, ask) do
    {t757, t758} = elem(b, @white ||| @bishop)
    {t759, t760} = elem(b, @black ||| @bishop)
    bishops_lo = t757 ||| t759
    bishops_hi = t758 ||| t760
    {t761, t762} = elem(b, @white ||| @pawn)
    {t763, t764} = elem(b, @black ||| @pawn)
    {t765, t766} = elem(b, @white ||| @king)
    {t767, t768} = elem(b, @black ||| @king)
    simple_lo = t761 ||| t763 ||| t765 ||| t767 ||| bishops_lo
    simple_hi = t762 ||| t764 ||| t766 ||| t768 ||| bishops_hi
    {t769, t770} = elem(b, @white)
    {t771, t772} = elem(b, @black)
    if (t769 ||| t771) != simple_lo or (t770 ||| t772) != simple_hi do
      if(rook_or_queen_free(b), do: 0, else: boxed_test(b, side, castling, ask))
    else
      if (bishops_lo ||| bishops_hi) == 0 do
        after_ = Tuple.duplicate({0, 0}, 16)
        {t1279, after_} = forced_step(b, side, after_)
        if t1279 do
          lock_board(after_, bxor(side, @white), 0, ask)
        else
          lock_board_next1(b, side, ask, bishops_lo, bishops_hi)
        end
      else
        lock_board_next1(b, side, ask, bishops_lo, bishops_hi)
      end
    end
  end

  defp lock_board_next1(b, side, ask, bishops_lo, bishops_hi) do
    c = census()
    c = take_census(b, side, c)
    t60_lo = ((census(c, :wp_lo) <<< 8) ||| (census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& 0xFFFFFFFF
    t60_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24) ||| (census(c, :bp_hi) >>> 8)) &&& 0xFFFFFFFF
    held_lo = census(c, :wp_lo) ||| census(c, :bp_lo) ||| ((t60_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t60_lo >>> 1) &&& 0x7F7F7F7F)
    held_hi = census(c, :wp_hi) ||| census(c, :bp_hi) ||| ((t60_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t60_hi >>> 1) &&& 0x7F7F7F7F)
    gaps_lo = (census(c, :wp_lo) <<< 8) &&& ((census(c, :bp_lo) >>> 8) ||| (census(c, :bp_hi) <<< 24)) &&& bnot(census(c, :wp_lo) ||| census(c, :bp_lo)) &&& 0xFFFFFFFF
    gaps_hi = ((census(c, :wp_hi) <<< 8) ||| (census(c, :wp_lo) >>> 24)) &&& (census(c, :bp_hi) >>> 8) &&& bnot(census(c, :wp_hi) ||| census(c, :bp_hi))
    pairs = if((gaps_lo ||| gaps_hi) == 0, do: 0, else: count(gaps_lo, gaps_hi))
    open = ask
    open = lock_board_loop1(0, c, held_lo, held_hi, gaps_lo, gaps_hi, pairs, open)
    open =
      if (open &&& if(side == @white, do: @ask_white, else: @ask_black)) != 0 and (bishops_lo ||| bishops_hi) == 0 and mater_stuck(b, side) do
        open &&& bnot(if(side == @white, do: @ask_white, else: @ask_black))
      else
        open
      end
    ask &&& bnot(open)
  end

  defp lock_board_loop1(i, c, held_lo, held_hi, gaps_lo, gaps_hi, pairs, open) do
    if i < 3 do
      if open == 0 do
        open
      else
        {t774, t775} = if(i == 0, do: {0, 0}, else: (t773 = i == 1; {if(t773, do: census(c, :wk_lo), else: census(c, :bk_lo)), if(t773, do: census(c, :wk_hi), else: census(c, :bk_hi))}))
        frozen_lo = t774
        frozen_hi = t775
        if (frozen_lo ||| frozen_hi) != 0 and ({t776, t777} = king_from(lsb(frozen_lo, frozen_hi)); ((t776 &&& bnot(held_lo)) ||| (t777 &&& bnot(held_hi))) != 0) do
          lock_board_loop1(i + 1, c, held_lo, held_hi, gaps_lo, gaps_hi, pairs, open)
        else
          if pairs > 0 do
            open = open &&& bnot(pairs_level(c, gaps_lo, gaps_hi, pairs, frozen_lo, frozen_hi, open))
            lock_board_loop1(i + 1, c, held_lo, held_hi, gaps_lo, gaps_hi, pairs, open)
          else
            {t1278, s} = lock_level(c, frozen_lo, frozen_hi)
            if t1278 do
              open = net_leaks_to(c, s, open)
              lock_board_loop1(i + 1, c, held_lo, held_hi, gaps_lo, gaps_hi, pairs, open)
            else
              lock_board_loop1(i + 1, c, held_lo, held_hi, gaps_lo, gaps_hi, pairs, open)
            end
          end
        end
      end
    else
      open
    end
  end

  defp lock_test(p, ask) do
    if position(p, :en_passant) != @no_square do
      0
    else
      lock_board(position(p, :bb), position(p, :side), position(p, :castling), ask)
    end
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
    {t790, t791} = elem(b, @white)
    {t792, t793} = elem(b, @black)
    occ_lo = t790 ||| t792
    occ_hi = t791 ||| t793
    k = lsb(king_lo, king_hi)
    {t794, t795} = king_from(k)
    {t796, t797} = elem(b, mover)
    steps_lo = t794 &&& bnot(t796)
    steps_hi = t795 &&& bnot(t797)
    if (steps_lo ||| steps_hi) != 0 and ({t798, t799} = attacks_of(b, other, occ_lo &&& bnot(king_lo), occ_hi &&& bnot(king_hi)); ((steps_lo &&& bnot(t798)) ||| (steps_hi &&& bnot(t799))) != 0) do
      true
    else
      if (pawns_lo ||| pawns_hi) == 0 do
        false
      else
        {t800, t801} = elem(b, other ||| @bishop)
        {t802, t803} = elem(b, other ||| @queen)
        bishops_lo = t800 ||| t802
        bishops_hi = t801 ||| t803
        {t804, t805} = elem(b, other ||| @rook)
        {t806, t807} = elem(b, other ||| @queen)
        rooks_lo = t804 ||| t806
        rooks_hi = t805 ||| t807
        {t808, t809} = if(white, do: (t63_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t63_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t63_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t63_lo >>> 1) &&& 0x7F7F7F7F), ((t63_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t63_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t64_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t64_hi = king_hi >>> 8; {((t64_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t64_lo >>> 1) &&& 0x7F7F7F7F), ((t64_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t64_hi >>> 1) &&& 0x7F7F7F7F)}))
        {t810, t811} = elem(b, other ||| @pawn)
        {t812, t813} = knight_from(k)
        {t814, t815} = elem(b, other ||| @knight)
        {t816, t817} = bishop_from(k, occ_lo, occ_hi)
        {t818, t819} = rook_from(k, occ_lo, occ_hi)
        checking_lo = (t808 &&& t810) ||| (t812 &&& t814) ||| (t816 &&& bishops_lo) ||| (t818 &&& rooks_lo)
        checking_hi = (t809 &&& t811) ||| (t813 &&& t815) ||| (t817 &&& bishops_hi) ||| (t819 &&& rooks_hi)
        if ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0 do
          false
        else
          {t822, t823} = if((checking_lo ||| checking_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: ({t820, t821} = between((k <<< 6) ||| lsb(checking_lo, checking_hi)); {t820 ||| checking_lo, t821 ||| checking_hi}))
          evade_lo = t822
          evade_hi = t823
          pinned_lo = 0
          pinned_hi = 0
          {t824, t825} = bishop_open(k)
          {t826, t827} = rook_open(k)
          snipers_lo = (t824 &&& bishops_lo) ||| (t826 &&& rooks_lo)
          snipers_hi = (t825 &&& bishops_hi) ||| (t827 &&& rooks_hi)
          {pinned_lo, pinned_hi} = can_move_loop1(pawns_lo, pawns_hi, occ_lo, occ_hi, k, pinned_lo, pinned_hi, snipers_lo, snipers_hi)
          {t830, t831} = if(en_passant < 64, do: {bit_lo(en_passant), bit_hi(en_passant)}, else: {0, 0})
          passant_lo = t830
          passant_hi = t831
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
      {t832, t833} = if(white, do: {(pawn_lo <<< 8) &&& 0xFFFFFFFF, ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF, pawn_hi >>> 8})
      one_lo = t832 &&& bnot(occ_lo)
      one_hi = t833 &&& bnot(occ_hi)
      {t836, t837} = if(white, do: (t834 = one_lo &&& 0x00FF0000; {(t834 <<< 8) &&& 0xFFFFFFFF, t834 >>> 24}), else: (t835 = one_hi &&& 0x0000FF00; {(t835 <<< 24) &&& 0xFFFFFFFF, t835 >>> 8}))
      two_lo = t836 &&& bnot(occ_lo)
      two_hi = t837 &&& bnot(occ_hi)
      {t838, t839} = if(white, do: (t65_lo = (pawn_lo <<< 8) &&& 0xFFFFFFFF; t65_hi = ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF; {((t65_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t65_lo >>> 1) &&& 0x7F7F7F7F), ((t65_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t65_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t66_lo = ((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF; t66_hi = pawn_hi >>> 8; {((t66_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t66_lo >>> 1) &&& 0x7F7F7F7F), ((t66_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t66_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t838
      hits_hi = t839
      {t842, t843} = if(((pinned_lo &&& pawn_lo) ||| (pinned_hi &&& pawn_hi)) != 0, do: line_of((k <<< 6) ||| from), else: {0xFFFFFFFF, 0xFFFFFFFF})
      line_lo = t842
      line_hi = t843
      capture_lo = hits_lo &&& passant_lo &&& line_lo
      capture_hi = hits_hi &&& passant_hi &&& line_hi
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {t844, t845} = elem(b, other)
      if (((one_lo ||| two_lo ||| (hits_lo &&& t844)) &&& line_lo &&& evade_lo) ||| ((one_hi ||| two_hi ||| (hits_hi &&& t845)) &&& line_hi &&& evade_hi)) != 0 do
        true
      else
        # an en passant capture answers the check of the pawn it takes too
        if (capture_lo ||| capture_hi) != 0 and ((checking_lo ||| checking_hi) == 0 or ({t846, t847} = if(not white, do: {(capture_lo <<< 8) &&& 0xFFFFFFFF, ((capture_hi <<< 8) ||| (capture_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((capture_lo >>> 8) ||| (capture_hi <<< 24)) &&& 0xFFFFFFFF, capture_hi >>> 8}); ((t846 &&& checking_lo) ||| (evade_lo &&& capture_lo) ||| (t847 &&& checking_hi) ||| (evade_hi &&& capture_hi)) != 0)) do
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
      {t828, t829} = between((k <<< 6) ||| lsb(snipers_lo, snipers_hi))
      on_line_lo = t828 &&& occ_lo
      on_line_hi = t829 &&& occ_hi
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

  # After the move from . to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  # a legal move? With quiet, a move that gives check counts as one that leaves it a move.
  defp leaves_a_move(b, side, from, to, kind, now, two, en_passant, quiet) do
    mater = bxor(side, @white)
    t_lo = bit_lo(to)
    t_hi = bit_hi(to)
    {t852, t853} = if(en_passant, do: if(mater == @white, do: {(t_lo <<< 8) &&& 0xFFFFFFFF, ((t_hi <<< 8) ||| (t_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((t_lo >>> 8) ||| (t_hi <<< 24)) &&& 0xFFFFFFFF, t_hi >>> 8}), else: ({t850, t851} = elem(b, mater); {t_lo &&& t850, t_hi &&& t851}))
    taken_lo = t852
    taken_hi = t853
    after_ = b
    {t854, t855} = elem(after_, side ||| kind)
    after_ = put_elem(after_, side ||| kind, {bxor(t854, bit_lo(from)), bxor(t855, bit_hi(from))})
    {t856, t857} = elem(after_, side)
    after_ = put_elem(after_, side, {bxor(t856, bit_lo(from) ||| t_lo), bxor(t857, bit_hi(from) ||| t_hi)})
    {t858, t859} = elem(after_, mater ||| @pawn)
    after_ = put_elem(after_, mater ||| @pawn, {t858 &&& bnot(taken_lo), t859 &&& bnot(taken_hi)})
    {t860, t861} = elem(after_, mater)
    after_ = put_elem(after_, mater, {t860 &&& bnot(taken_lo), t861 &&& bnot(taken_hi)})
    {t862, t863} = elem(after_, side ||| now)
    after_ = put_elem(after_, side ||| now, {t862 ||| t_lo, t863 ||| t_hi})
    if can_move(after_, mater, if(two, do: (from + to) >>> 1, else: 64)) do
      true
    else
      quiet and ({t864, t865} = elem(after_, @white); {t866, t867} = elem(after_, @black); {t868, t869} = attacks_of(after_, side, t864 ||| t866, t865 ||| t867); {t870, t871} = elem(after_, mater ||| @king); ((t868 &&& t870) ||| (t869 &&& t871)) != 0)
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
    {t880, t881} = elem(b, @white)
    {t882, t883} = elem(b, @black)
    occ_lo = t880 ||| t882
    occ_hi = t881 ||| t883
    {t884, t885} = elem(b, mater)
    if t884 != (enemy_pawns_lo ||| enemy_king_lo) or t885 != (enemy_pawns_hi ||| enemy_king_hi) do
      false
    else
      if (castling &&& if(white, do: 3, else: 12)) != 0 do
        false
      else
        {t886, t887} = if(not white, do: (t67_lo = (enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF; t67_hi = ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF; {((t67_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t67_lo >>> 1) &&& 0x7F7F7F7F), ((t67_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t67_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t68_lo = ((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF; t68_hi = enemy_pawns_hi >>> 8; {((t68_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t68_lo >>> 1) &&& 0x7F7F7F7F), ((t68_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t68_hi >>> 1) &&& 0x7F7F7F7F)}))
        enemy_hits_lo = t886
        enemy_hits_hi = t887
        if not quiet and ({t888, t889} = if(not white, do: {(enemy_pawns_lo <<< 8) &&& 0xFFFFFFFF, ((enemy_pawns_hi <<< 8) ||| (enemy_pawns_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((enemy_pawns_lo >>> 8) ||| (enemy_pawns_hi <<< 24)) &&& 0xFFFFFFFF, enemy_pawns_hi >>> 8}); t69_lo = t888 &&& bnot(occ_lo); t69_hi = t889 &&& bnot(occ_hi); ((t69_lo &&& (t69_lo - 1)) ||| if(t69_lo != 0, do: t69_hi, else: t69_hi &&& (t69_hi - 1))) != 0 or (t70_lo = enemy_hits_lo &&& own_lo; t70_hi = enemy_hits_hi &&& own_hi; ((t70_lo &&& (t70_lo - 1)) ||| if(t70_lo != 0, do: t70_hi, else: t70_hi &&& (t70_hi - 1))) != 0)) do
          false
        else
          {t890, t891} = if(white, do: (t71_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t71_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t71_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t71_lo >>> 1) &&& 0x7F7F7F7F), ((t71_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t71_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t72_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t72_hi = king_hi >>> 8; {((t72_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t72_lo >>> 1) &&& 0x7F7F7F7F), ((t72_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t72_hi >>> 1) &&& 0x7F7F7F7F)}))
          checking_lo = t890 &&& enemy_pawns_lo
          checking_hi = t891 &&& enemy_pawns_hi
          check = (checking_lo ||| checking_hi) != 0
          twice = ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0
          any = false
          if twice and not quiet do
            false
          else
            # in check: the king's steps, and taking the checking pawn
            {t892, t893} = if(not check, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: {if(twice, do: 0, else: checking_lo), if(twice, do: 0, else: checking_hi)})
            allowed_lo = t892
            allowed_hi = t893
            k = lsb(king_lo, king_hi)
            {t894, t895} = king_from(k)
            {t896, t897} = king_from(lsb(enemy_king_lo, enemy_king_hi))
            targets_lo = t894 &&& bnot(own_lo) &&& bnot(enemy_hits_lo) &&& bnot(t896)
            targets_hi = t895 &&& bnot(own_hi) &&& bnot(enemy_hits_hi) &&& bnot(t897)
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
          {t900, t901} = knight_from(from)
          targets_lo = t900
          targets_hi = t901
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      {targets_lo, targets_hi} =
        if kind == @bishop or kind == @queen do
          {t902, t903} = bishop_from(from, occ_lo, occ_hi)
          targets_lo = targets_lo ||| t902
          targets_hi = targets_hi ||| t903
          {targets_lo, targets_hi}
        else
          {targets_lo, targets_hi}
        end
      {targets_lo, targets_hi} =
        if kind == @rook or kind == @queen do
          {t904, t905} = rook_from(from, occ_lo, occ_hi)
          targets_lo = targets_lo ||| t904
          targets_hi = targets_hi ||| t905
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
    {t906, t907} = if(en_passant == @no_square, do: {0, 0}, else: {bit_lo(en_passant), bit_hi(en_passant)})
    passant_lo = t906
    passant_hi = t907
    {pawns_lo, pawns_hi} = elem(b, side ||| @pawn)
    {passant_lo, passant_hi} =
      if check and (twice or ({t910, t911} = if(not white, do: {(passant_lo <<< 8) &&& 0xFFFFFFFF, ((passant_hi <<< 8) ||| (passant_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((passant_lo >>> 8) ||| (passant_hi <<< 24)) &&& 0xFFFFFFFF, passant_hi >>> 8}); ((t910 &&& checking_lo) ||| (t911 &&& checking_hi)) == 0)) do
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
      {t914, t915} = if(white, do: (t912 = bit_lo(from); t73_lo = (t912 <<< 8) &&& 0xFFFFFFFF; t73_hi = ((bit_hi(from) <<< 8) ||| (t912 >>> 24)) &&& 0xFFFFFFFF; {((t73_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t73_lo >>> 1) &&& 0x7F7F7F7F), ((t73_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t73_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t913 = bit_hi(from); t74_lo = ((bit_lo(from) >>> 8) ||| (t913 <<< 24)) &&& 0xFFFFFFFF; t74_hi = t913 >>> 8; {((t74_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t74_lo >>> 1) &&& 0x7F7F7F7F), ((t74_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t74_hi >>> 1) &&& 0x7F7F7F7F)}))
      hits_lo = t914
      hits_hi = t915
      {t920, t921} = if(check, do: {0, 0}, else: ({t918, t919} = if(white, do: (t916 = bit_lo(from); {(t916 <<< 8) &&& 0xFFFFFFFF, ((bit_hi(from) <<< 8) ||| (t916 >>> 24)) &&& 0xFFFFFFFF}), else: (t917 = bit_hi(from); {((bit_lo(from) >>> 8) ||| (t917 <<< 24)) &&& 0xFFFFFFFF, t917 >>> 8})); {t918 &&& bnot(occ_lo), t919 &&& bnot(occ_hi)}))
      one_lo = t920
      one_hi = t921
      {t924, t925} = if(white, do: (t922 = one_lo &&& 0x00FF0000; {(t922 <<< 8) &&& 0xFFFFFFFF, t922 >>> 24}), else: (t923 = one_hi &&& 0x0000FF00; {(t923 <<< 24) &&& 0xFFFFFFFF, t923 >>> 8}))
      two_lo = t924 &&& bnot(occ_lo)
      two_hi = t925 &&& bnot(occ_hi)
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {t926, t927} = elem(b, mater)
      targets_lo = one_lo ||| two_lo ||| (hits_lo &&& t926 &&& allowed_lo) ||| (hits_lo &&& passant_lo)
      targets_hi = one_hi ||| two_hi ||| (hits_hi &&& t927 &&& allowed_hi) ||| (hits_hi &&& passant_hi)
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
    {t932, t933} = elem(b, @white)
    {t934, t935} = elem(b, @black)
    occ_lo = t932 ||| t934
    occ_hi = t933 ||| t935
    k = lsb(king_lo, king_hi)
    {t936, t937} = king_from(k)
    {t938, t939} = elem(b, side)
    steps_lo = t936 &&& bnot(t938)
    steps_hi = t937 &&& bnot(t939)
    {steps_lo, steps_hi} =
      if (steps_lo ||| steps_hi) != 0 do
        {t940, t941} = attacks_of(b, other, occ_lo &&& bnot(king_lo), occ_hi &&& bnot(king_hi))
        steps_lo = steps_lo &&& bnot(t940)
        steps_hi = steps_hi &&& bnot(t941)
        {steps_lo, steps_hi}
      else
        {steps_lo, steps_hi}
      end
    if ((steps_lo &&& (steps_lo - 1)) ||| if(steps_lo != 0, do: steps_hi, else: steps_hi &&& (steps_hi - 1))) != 0 do
      -1
    else
      move = if (steps_lo ||| steps_hi) != 0, do: k ||| (lsb(steps_lo, steps_hi) <<< 6), else: move
      {t942, t943} = elem(b, other ||| @bishop)
      {t944, t945} = elem(b, other ||| @queen)
      bishops_lo = t942 ||| t944
      bishops_hi = t943 ||| t945
      {t946, t947} = elem(b, other ||| @rook)
      {t948, t949} = elem(b, other ||| @queen)
      rooks_lo = t946 ||| t948
      rooks_hi = t947 ||| t949
      {t950, t951} = if(white, do: (t75_lo = (king_lo <<< 8) &&& 0xFFFFFFFF; t75_hi = ((king_hi <<< 8) ||| (king_lo >>> 24)) &&& 0xFFFFFFFF; {((t75_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t75_lo >>> 1) &&& 0x7F7F7F7F), ((t75_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t75_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t76_lo = ((king_lo >>> 8) ||| (king_hi <<< 24)) &&& 0xFFFFFFFF; t76_hi = king_hi >>> 8; {((t76_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t76_lo >>> 1) &&& 0x7F7F7F7F), ((t76_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t76_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t952, t953} = elem(b, other ||| @pawn)
      {t954, t955} = knight_from(k)
      {t956, t957} = elem(b, other ||| @knight)
      {t958, t959} = bishop_from(k, occ_lo, occ_hi)
      {t960, t961} = rook_from(k, occ_lo, occ_hi)
      checking_lo = (t950 &&& t952) ||| (t954 &&& t956) ||| (t958 &&& bishops_lo) ||| (t960 &&& rooks_lo)
      checking_hi = (t951 &&& t953) ||| (t955 &&& t957) ||| (t959 &&& bishops_hi) ||| (t961 &&& rooks_hi)
      if ((checking_lo &&& (checking_lo - 1)) ||| if(checking_lo != 0, do: checking_hi, else: checking_hi &&& (checking_hi - 1))) != 0 do
        move
      else
        {t964, t965} = if((checking_lo ||| checking_hi) == 0, do: {0xFFFFFFFF, 0xFFFFFFFF}, else: ({t962, t963} = between((k <<< 6) ||| lsb(checking_lo, checking_hi)); {t962 ||| checking_lo, t963 ||| checking_hi}))
        evade_lo = t964
        evade_hi = t965
        pinned_lo = 0
        pinned_hi = 0
        {t966, t967} = bishop_open(k)
        {t968, t969} = rook_open(k)
        snipers_lo = (t966 &&& bishops_lo) ||| (t968 &&& rooks_lo)
        snipers_hi = (t967 &&& bishops_hi) ||| (t969 &&& rooks_hi)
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
      {t972, t973} = if(white, do: {(pawn_lo <<< 8) &&& 0xFFFFFFFF, ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF, pawn_hi >>> 8})
      one_lo = t972 &&& bnot(occ_lo)
      one_hi = t973 &&& bnot(occ_hi)
      {t976, t977} = if(white, do: (t974 = one_lo &&& 0x00FF0000; {(t974 <<< 8) &&& 0xFFFFFFFF, t974 >>> 24}), else: (t975 = one_hi &&& 0x0000FF00; {(t975 <<< 24) &&& 0xFFFFFFFF, t975 >>> 8}))
      two_lo = t976 &&& bnot(occ_lo)
      two_hi = t977 &&& bnot(occ_hi)
      {t978, t979} = if(white, do: (t77_lo = (pawn_lo <<< 8) &&& 0xFFFFFFFF; t77_hi = ((pawn_hi <<< 8) ||| (pawn_lo >>> 24)) &&& 0xFFFFFFFF; {((t77_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t77_lo >>> 1) &&& 0x7F7F7F7F), ((t77_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t77_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t78_lo = ((pawn_lo >>> 8) ||| (pawn_hi <<< 24)) &&& 0xFFFFFFFF; t78_hi = pawn_hi >>> 8; {((t78_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t78_lo >>> 1) &&& 0x7F7F7F7F), ((t78_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t78_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t980, t981} = elem(b, other)
      targets_lo = (one_lo ||| two_lo ||| (t978 &&& t980)) &&& evade_lo
      targets_hi = (one_hi ||| two_hi ||| (t979 &&& t981)) &&& evade_hi
      {pawns_lo, pawns_hi} = pop(pawns_lo, pawns_hi)
      {targets_lo, targets_hi} =
        if ((pinned_lo &&& pawn_lo) ||| (pinned_hi &&& pawn_hi)) != 0 do
          {t982, t983} = line_of((k <<< 6) ||| from)
          targets_lo = targets_lo &&& t982
          targets_hi = targets_hi &&& t983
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
      {t970, t971} = between((k <<< 6) ||| lsb(snipers_lo, snipers_hi))
      on_line_lo = t970 &&& occ_lo
      on_line_hi = t971 &&& occ_hi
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
  # moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds?
  defp stalemated_side(p, flagged) do
    b = position(p, :bb)
    mater = bxor(flagged, @white)
    {t984, t985} = elem(b, flagged)
    {t986, t987} = elem(b, flagged ||| @pawn)
    {t988, t989} = elem(b, flagged ||| @king)
    if t984 != (t986 ||| t988) or t985 != (t987 ||| t989) do
      false
    else
      {t990, t991} = elem(b, mater ||| @knight)
      {t992, t993} = elem(b, mater ||| @rook)
      {t994, t995} = elem(b, mater ||| @queen)
      if (t990 ||| t992 ||| t994 ||| t991 ||| t993 ||| t995) != 0 do
        false
      else
        if position(p, :en_passant) != @no_square do
          false
        else
          if position(p, :side) == mater do
            every_move_sticks(b, mater, position(p, :castling), @no_square, true, false)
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
              {t996, t997} = elem(after_, mater ||| @pawn)
              after_ = put_elem(after_, mater ||| @pawn, {t996 &&& bnot(t_lo), t997 &&& bnot(t_hi)})
              {t998, t999} = elem(after_, mater ||| @bishop)
              after_ = put_elem(after_, mater ||| @bishop, {t998 &&& bnot(t_lo), t999 &&& bnot(t_hi)})
              {t1000, t1001} = elem(after_, mater)
              after_ = put_elem(after_, mater, {t1000 &&& bnot(t_lo), t1001 &&& bnot(t_hi)})
              {t1002, t1003} = elem(b, flagged ||| @king)
              {t1004, t1005} = elem(b, flagged ||| @king)
              {t1006, t1007} = elem(after_, flagged ||| if(((t1004 &&& f_lo) ||| (t1005 &&& f_hi)) != 0, do: @king, else: @pawn))
              after_ = put_elem(after_, flagged ||| if(((t1002 &&& f_lo) ||| (t1003 &&& f_hi)) != 0, do: @king, else: @pawn), {bxor(t1006, f_lo ||| t_lo), bxor(t1007, f_hi ||| t_hi)})
              {t1008, t1009} = elem(after_, flagged)
              after_ = put_elem(after_, flagged, {bxor(t1008, f_lo ||| t_lo), bxor(t1009, f_hi ||| t_hi)})
              {t1010, t1011} = elem(b, flagged ||| @pawn)
              two = ((t1010 &&& f_lo) ||| (t1011 &&& f_hi)) != 0 and (to == from + 16 or from == to + 16)
              every_move_sticks(after_, mater, position(p, :castling), if(two, do: (from + to) >>> 1, else: @no_square), true, true)
            end
          end
        end
      end
    end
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
      if left >= 2 and ({t1012, t1013} = elem(clock(c, :pushes), 0); {t1014, t1015} = elem(clock(c, :pushes), 1); (t1012 ||| t1014 ||| t1013 ||| t1015) != 0 or elem(clock(c, :pawn_takes), 0) or elem(clock(c, :pawn_takes), 1)) do
        true
      else
        {t1016, t1017} = elem(clock(c, :pushes), us)
        {t1018, t1019} = elem(position(p, :bb), @white)
        {t1020, t1021} = elem(position(p, :bb), @black)
        if ((t1016 &&& bnot(t1018 ||| t1020)) ||| (t1017 &&& bnot(t1019 ||| t1021))) != 0 or elem(clock(c, :pawn_takes), us) do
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
        {t1024, t1025} = elem(clock(c, :pawns_hit), by)
        if ((met_lo &&& t1024) ||| (met_hi &&& t1025)) != 0 do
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
      {t1026, t1027} = elem(Map.fetch!(region(r, :reach), row), most)
      if ((t1026 &&& met_lo &&& bnot(bit_lo(sq))) ||| (t1027 &&& met_hi &&& bnot(bit_hi(sq)))) != 0 or ({t1028, t1029} = elem(Map.fetch!(region(r, :hits), row), most - 1); {t1030, t1031} = elem(clock(c, :prey), by); ((t1028 &&& t1030) ||| (t1029 &&& t1031)) != 0) do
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
      {t1032, t1033} = elem(Map.fetch!(region(r, :reach), clock(c, :king)), most)
      if ((t1032 &&& met_lo &&& bnot(bit_lo(clock(c, :king)))) ||| (t1033 &&& met_hi &&& bnot(bit_hi(clock(c, :king))))) != 0 or ({t1034, t1035} = elem(Map.fetch!(region(r, :hits), clock(c, :king)), most - 1); {t1036, t1037} = elem(clock(c, :prey), by); ((t1034 &&& t1036) ||| (t1035 &&& t1037)) != 0) do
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
        {t1022, t1023} = elem(Map.fetch!(region(r, :reach), index * 64 + sq), other)
        met_lo = met_lo ||| t1022
        met_hi = met_hi ||| t1023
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
    {t1038, t1039} = elem(position(p, :bb), region(elem(clock(c, :regions), clock(c, :region)), :mater))
    {t1040, t1041} = elem(position(p, :bb), region(elem(clock(c, :regions), clock(c, :region)), :mater) ||| @pawn)
    mater_lo = t1038 &&& bnot(t1040)
    mater_hi = t1039 &&& bnot(t1041)
    {t1042, t1043} = elem(position(p, :bb), bxor(region(elem(clock(c, :regions), clock(c, :region)), :mater), @white))
    {t1044, t1045} = elem(position(p, :bb), bxor(region(elem(clock(c, :regions), clock(c, :region)), :mater), @white) ||| @pawn)
    others_lo = t1042 &&& bnot(t1044)
    others_hi = t1043 &&& bnot(t1045)
    c = clock(c, mater_men: 0)
    c = in_time_loop1(c, p, mater_lo, mater_hi)
    c = clock(c, helpers: 0)
    c = in_time_loop2(c, p, others_lo, others_hi)
    t1256 = true
    {c, t1256} =
      if not exit_in_time(c, p, left) do
        {t1282, c} = mate_in_time(c, p, left)
        t1256 = t1282
        {c, t1256}
      else
        {c, t1256}
      end
    {t1256, c}
  end

  defp in_time_loop2(c, p, others_lo, others_hi) do
    if (others_lo ||| others_hi) != 0 do
      sq = lsb(others_lo, others_hi)
      kind = elem(position(p, :board), sq) &&& 7
      {others_lo, others_hi} = pop(others_lo, others_hi)
      kind = if kind == @king, do: @other_king, else: kind
      c =
        if not rows_made(elem(clock(c, :regions), clock(c, :region)), kind * 64 + sq) do
          t1281 = make_rows(elem(clock(c, :regions), clock(c, :region)), kind, sq)
          clock(c, regions: put_elem(clock(c, :regions), clock(c, :region), t1281))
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
          t1280 = make_rows(elem(clock(c, :regions), clock(c, :region)), kind, sq)
          clock(c, regions: put_elem(clock(c, :regions), clock(c, :region), t1280))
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
    {t1046, t1047} = elem(position(p, :bb), mater ||| @queen)
    q = count(t1046, t1047)
    {t1048, t1049} = elem(position(p, :bb), mater ||| @rook)
    r = count(t1048, t1049)
    {t1050, t1051} = elem(position(p, :bb), mater ||| @bishop)
    b = count(t1050, t1051)
    {t1052, t1053} = elem(position(p, :bb), mater ||| @knight)
    n = count(t1052, t1053)
    {t1054, t1055} = elem(position(p, :bb), mater ||| @pawn)
    pawns = count(t1054, t1055)
    {t1056, t1057} = elem(position(p, :bb), bxor(mater, @white))
    others = count(t1056, t1057) - 1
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
    {t1062, t1063} = elem(position(p, :bb), other)
    {t1064, t1065} = elem(position(p, :bb), other ||| @pawn)
    helpers = count(t1062 &&& bnot(t1064), t1063 &&& bnot(t1065)) - 1
    depth = (left + 1) >>> 1
    c =
      if not region(elem(clock(c, :regions), mater >>> 3), :started) do
        t1283 = region_start(elem(clock(c, :regions), mater >>> 3))
        clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, t1283))
      else
        c
      end
    c = clock(c, region: mater >>> 3)
    c =
      if region(elem(clock(c, :regions), mater >>> 3), :mater) != mater or region(elem(clock(c, :regions), mater >>> 3), :wp_lo) != wp_lo or region(elem(clock(c, :regions), mater >>> 3), :wp_hi) != wp_hi or region(elem(clock(c, :regions), mater >>> 3), :bp_lo) != bp_lo or region(elem(clock(c, :regions), mater >>> 3), :bp_hi) != bp_hi or region(elem(clock(c, :regions), mater >>> 3), :depth) < depth do
        t1284 = region_open(elem(clock(c, :regions), mater >>> 3), wp_lo, wp_hi, bp_lo, bp_hi, mater, helpers, depth)
        clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, t1284))
      else
        if region(elem(clock(c, :regions), mater >>> 3), :helpers) != helpers do
          c = clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, region(elem(clock(c, :regions), mater >>> 3), helpers: helpers)))
          t1285 = forget_places(elem(clock(c, :regions), mater >>> 3))
          clock(c, regions: put_elem(clock(c, :regions), mater >>> 3, t1285))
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
      {t1066, t1067} = if(white, do: {(own_lo <<< 8) &&& 0xFFFFFFFF, ((own_hi <<< 8) ||| (own_lo >>> 24)) &&& 0xFFFFFFFF}, else: {((own_lo >>> 8) ||| (own_hi <<< 24)) &&& 0xFFFFFFFF, own_hi >>> 8})
      c = clock(c, pushes: put_elem(clock(c, :pushes), i, {t1066 &&& bnot(pawns_lo), t1067 &&& bnot(pawns_hi)}))
      {t1068, t1069} = if(white, do: (t87_lo = (own_lo <<< 8) &&& 0xFFFFFFFF; t87_hi = ((own_hi <<< 8) ||| (own_lo >>> 24)) &&& 0xFFFFFFFF; {((t87_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t87_lo >>> 1) &&& 0x7F7F7F7F), ((t87_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t87_hi >>> 1) &&& 0x7F7F7F7F)}), else: (t88_lo = ((own_lo >>> 8) ||| (own_hi <<< 24)) &&& 0xFFFFFFFF; t88_hi = own_hi >>> 8; {((t88_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t88_lo >>> 1) &&& 0x7F7F7F7F), ((t88_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t88_hi >>> 1) &&& 0x7F7F7F7F)}))
      c = clock(c, pawns_hit: put_elem(clock(c, :pawns_hit), i, {t1068, t1069}))
      c = clock(c, prey: put_elem(clock(c, :prey), i, {if(worth, do: enemies_lo, else: 0), if(worth, do: enemies_hi, else: 0)}))
      {t1070, t1071} = elem(clock(c, :pawns_hit), i)
      {t1072, t1073} = elem(clock(c, :prey), i)
      c = clock(c, pawn_takes: put_elem(clock(c, :pawn_takes), i, ((t1070 &&& t1072) ||| (t1071 &&& t1073)) != 0))
      c = clock_open_loop2(@queen, c, p, mater, i)
      clock_open_loop1(i + 1, c, p, mater, wp_lo, wp_hi, bp_lo, bp_hi, pawns_lo, pawns_hi)
    else
      c
    end
  end

  defp clock_open_loop2(kind, c, p, mater, i) do
    if kind <= @bishop do
      man = (i <<< 3) ||| kind
      {t1074, t1075} = elem(position(p, :bb), man)
      c = clock(c, victim: put_elem(clock(c, :victim), man, (t1074 ||| t1075) != 0 and not dead_without(p, mater, man)))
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
      {t1286, t1287} = set_put(search(s, :seen), elem(search(s, :code), 0), 0)
      s = search(s, seen: t1287)
      if t1286 >= 0 do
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
              {s, t1257} =
                if stands == @mated and position(search(s, :position), :side) == search(s, :flagged) do
                  {t1289, s} = fails(s, @mate)
                  t1257 = t1289
                  {s, t1257}
                else
                  t1257 = true
                  {s, t1257}
                end
              {t1257, s}
            end
          else
            c = look(search(s, :position))
            checked = context(c, :checks) > 0 and (t89 = search(s, :position); {t1080, t1081} = if(position(t89, :side) == @white, do: ({t1076, t1077} = elem(position(t89, :bb), position(t89, :side) ||| @king); t90_lo = (t1076 <<< 8) &&& 0xFFFFFFFF; t90_hi = ((t1077 <<< 8) ||| (t1076 >>> 24)) &&& 0xFFFFFFFF; {((t90_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t90_lo >>> 1) &&& 0x7F7F7F7F), ((t90_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t90_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t1078, t1079} = elem(position(t89, :bb), position(t89, :side) ||| @king); t91_lo = ((t1078 >>> 8) ||| (t1079 <<< 24)) &&& 0xFFFFFFFF; t91_hi = t1079 >>> 8; {((t91_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t91_lo >>> 1) &&& 0x7F7F7F7F), ((t91_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t91_hi >>> 1) &&& 0x7F7F7F7F)})); {t1082, t1083} = elem(position(t89, :bb), bxor(position(t89, :side), @white) ||| @pawn); ((t1080 &&& t1082) ||| (t1081 &&& t1083)) != 0)
            any = false
            {t1084, t1085} = elem(position(search(s, :position), :bb), position(search(s, :position), :side))
            {t1086, t1087} = stuck_pawns(search(s, :position))
            own_lo = t1084 &&& bnot(t1086)
            own_hi = t1085 &&& bnot(t1087)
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
        t1292 = make(search(s, :position), from ||| (to <<< 6) ||| (flags <<< 12), elem(@promotions, i))
        s = search(s, position: t1292)
        {t1293, s} = domino(s, depth - 1, if(position(search(s, :position), :en_passant) == @no_square, do: next, else: 0))
        ok = t1293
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
    {s, t1258} =
      if not any and position(search(s, :position), :side) == search(s, :flagged) and context(c, :checks) > 0 do
        {t1290, s} = fails(s, @mate)
        t1258 = t1290
        {s, t1258}
      else
        t1258 = true
        {s, t1258}
      end
    {t1258, s}
  end

  # The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
  # stands as before when it is done.
  defp run(s, flagged, plies, budget) do
    t1294 = set_clear(search(s, :seen))
    s = search(s, seen: t1294)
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
    {t1296, t1297} = set_put(search(s, :seen), elem(search(s, :code), 0), live)
    s = search(s, seen: t1297)
    met = t1296
    if met >= 0 do
      live = live &&& bnot(met)
      if live == 0 do
        s
      else
        t1300 = set_tag(search(s, :seen), elem(search(s, :code), 0), met ||| live)
        s = search(s, seen: t1300)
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
        checked = context(c, :checks) > 0 and (t92 = search(s, :position); {t1094, t1095} = if(position(t92, :side) == @white, do: ({t1090, t1091} = elem(position(t92, :bb), position(t92, :side) ||| @king); t93_lo = (t1090 <<< 8) &&& 0xFFFFFFFF; t93_hi = ((t1091 <<< 8) ||| (t1090 >>> 24)) &&& 0xFFFFFFFF; {((t93_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t93_lo >>> 1) &&& 0x7F7F7F7F), ((t93_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t93_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t1092, t1093} = elem(position(t92, :bb), position(t92, :side) ||| @king); t94_lo = ((t1092 >>> 8) ||| (t1093 <<< 24)) &&& 0xFFFFFFFF; t94_hi = t1093 >>> 8; {((t94_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t94_lo >>> 1) &&& 0x7F7F7F7F), ((t94_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t94_hi >>> 1) &&& 0x7F7F7F7F)})); {t1096, t1097} = elem(position(t92, :bb), bxor(position(t92, :side), @white) ||| @pawn); ((t1094 &&& t1096) ||| (t1095 &&& t1097)) != 0)
        any = false
        {t1098, t1099} = elem(position(search(s, :position), :bb), position(search(s, :position), :side))
        {t1100, t1101} = stuck_pawns(search(s, :position))
        own_lo = t1098 &&& bnot(t1100)
        own_hi = t1099 &&& bnot(t1101)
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
      {t1298, s} = pay(s, live)
      live = t1298
      if live == 0 do
        s
      else
        undo = search(s, :position)
        t1299 = make(search(s, :position), from ||| (to <<< 6) ||| (flags <<< 12), elem(@promotions, i))
        s = search(s, position: t1299)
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
      {t1301, s} = run(s, if(ask == @ask_white, do: @white, else: @black), plies, budget)
      proven = t1301
      s = search(s, failures: put_elem(search(s, :failures), ask >>> 1, search(s, :failure)))
      {if(proven, do: ask, else: 0), s}
    else
      t1302 = set_clear(search(s, :seen))
      s = search(s, seen: t1302)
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
          {t1303, s} = run(s, flagged, @domino_plies, @domino_moves)
          proven = t1303
          s = search(s, rule_budget: search(s, :rule_budget) - (@domino_moves - search(s, :budget)))
          if not proven and search(s, :failure) != @mate do
            proven = stuck_mater(p, flagged)
            if not proven do
              {t1304, s} = run(s, flagged, @deep_plies, @deep_moves)
              proven = t1304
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
        {_, t1306} = set_put(search(s, :rule_dead), elem(search(s, :code), 0), 0)
        s = search(s, rule_dead: t1306)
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
        t1307 = make(search(s, :rule_position), move, elem(@promotions, i))
        s = search(s, rule_position: t1307)
        hit = false
        {s, hit} =
          if position(search(s, :rule_position), :side) == search(s, :rule_flagged) and in_check(search(s, :rule_position)) and standing(search(s, :rule_position)) == @mated do
            s = search(s, rule_failure: @mate)
            hit = true
            {s, hit}
          else
            if not is_exit do
              {t1308, s} = rule_hits(s, ply + 1)
              hit = t1308
              {s, hit}
            else
              {t1309, s} = exit_is_dead(s)
              if not t1309 do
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
      {t1310, t1311} = set_put(search(s, :rule_seen), elem(search(s, :code), 0), position(search(s, :rule_position), :halfmove))
      s = search(s, rule_seen: t1311)
      met = t1310
      if met >= 0 do
        if met <= position(search(s, :rule_position), :halfmove) do
          {false, s}
        else
          t1316 = set_tag(search(s, :rule_seen), elem(search(s, :code), 0), position(search(s, :rule_position), :halfmove))
          s = search(s, rule_seen: t1316)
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
      t1259 = false
      {s, t1259} =
        if search(s, :bounded) do
          {t1312, t1313} = in_time(search(s, :clock), search(s, :rule_position), left)
          s = search(s, clock: t1313)
          t1259 = not t1312
          {s, t1259}
        else
          {s, t1259}
        end
      if t1259 do
        {false, s}
      else
        c = look(search(s, :rule_position))
        n = 16 * ply
        {t1104, t1105} = elem(position(search(s, :rule_position), :bb), position(search(s, :rule_position), :side))
        {t1106, t1107} = stuck_pawns(search(s, :rule_position))
        own_lo = t1104 &&& bnot(t1106)
        own_hi = t1105 &&& bnot(t1107)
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
      {t1116, t1117} = if(kind == @pawn, do: Map.fetch!(search(s, :rule_targets), i), else: ({t1114, t1115} = Map.fetch!(search(s, :rule_targets), i); {t1114 &&& enemies_lo, t1115 &&& enemies_hi}))
      targets_lo = t1116
      targets_hi = t1117
      rule_hits_loop5(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi)
    else
      rule_hits_next2(s, ply, n, enemies_lo, enemies_hi)
    end
  end

  defp rule_hits_loop5(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      {t1315, s} = rule_move(s, ply, from ||| (to <<< 6) ||| (flags_of(search(s, :rule_position), kind, from, to) <<< 12), true)
      if t1315 do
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
      {t1120, t1121} = if(kind == @pawn, do: {0, 0}, else: ({t1118, t1119} = Map.fetch!(search(s, :rule_targets), i); {t1118 &&& bnot(enemies_lo), t1119 &&& bnot(enemies_hi)}))
      targets_lo = t1120
      targets_hi = t1121
      rule_hits_loop3(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi)
    else
      {false, s}
    end
  end

  defp rule_hits_loop3(s, ply, n, enemies_lo, enemies_hi, i, from, kind, targets_lo, targets_hi) do
    if (targets_lo ||| targets_hi) != 0 do
      to = lsb(targets_lo, targets_hi)
      {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
      {t1314, s} = rule_move(s, ply, from ||| (to <<< 6) ||| (flags_of(search(s, :rule_position), kind, from, to) <<< 12), false)
      if t1314 do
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
      {t1110, t1111} = targets_of(search(s, :rule_position), from, c)
      s = search(s, rule_targets: Map.put(search(s, :rule_targets), n, {t1110, t1111}))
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
        t1317 = set_clear(search(s, :rule_seen))
        s = search(s, rule_seen: t1317)
        t1318 = set_clear(search(s, :rule_dead))
        s = search(s, rule_dead: t1318)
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
            t1319 = clock_open(search(s, :clock), p, bxor(flagged, @white), move_rule - position(p, :halfmove))
            s = search(s, clock: t1319)
            {t1320, s} = rule_hits(s, 0)
            proven = not t1320
            {s, proven}
          end
        s = search(s, moves: search(s, :moves) + (@rule_moves - if(search(s, :rule_budget) > 0, do: search(s, :rule_budget), else: 0)), failure: search(s, :rule_failure))
        {s, proven}
      else
        if search(s, :use_drawn) do
          budget = if(first == @mate, do: @domino_moves, else: @deep_moves)
          s = search(s, position: p, heed_drawn: true)
          {t1321, s} = run(s, flagged, @deep_plies, budget)
          proven = t1321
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
          {t1322, s} = run(s, flagged, @domino_plies, @domino_moves)
          proven = t1322
          s = search(s, moves: @domino_moves - search(s, :budget))
          if proven do
            {answer(s, true, @domino), s}
          else
            first = search(s, :failure)
            if first != @mate do
              if stuck_mater(p, flagged) do
                {answer(s, true, @stuck), s}
              else
                {t1324, s} = run(s, flagged, @deep_plies, @deep_moves)
                proven = t1324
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
    {t1323, s} = run_rules(s, p, flagged, move_rule, first)
    proven = t1323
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
        {t1122, t1123} = elem(position(p, :bb), before)
        p = position(p, bb: put_elem(position(p, :bb), before, {bxor(t1122, bit_lo(sq)), bxor(t1123, bit_hi(sq))}))
        {t1124, t1125} = elem(position(p, :bb), before &&& @white)
        position(p, bb: put_elem(position(p, :bb), before &&& @white, {bxor(t1124, bit_lo(sq)), bxor(t1125, bit_hi(sq))}))
      else
        p
      end
    p =
      if man != 0 do
        {t1126, t1127} = elem(position(p, :bb), man)
        p = position(p, bb: put_elem(position(p, :bb), man, {t1126 ||| bit_lo(sq), t1127 ||| bit_hi(sq)}))
        {t1128, t1129} = elem(position(p, :bb), man &&& @white)
        position(p, bb: put_elem(position(p, :bb), man &&& @white, {t1128 ||| bit_lo(sq), t1129 ||| bit_hi(sq)}))
      else
        p
      end
    p = position(p, board: put_elem(position(p, :board), sq, man))
    {before, p}
  end

  # Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
  # pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
  # side has lost men.
  defp material_problem(p) do
    material_problem_loop6(0, p)
  end

  defp material_problem_loop6(i, p) do
    if i < 2 do
      us = if(i == 0, do: @white, else: @black)
      {t1130, t1131} = elem(position(p, :bb), us ||| @pawn)
      pawns = count(t1130, t1131)
      {bishops_lo, bishops_hi} = elem(position(p, :bb), us ||| @bishop)
      {t1134, t1135} = elem(position(p, :bb), us ||| @queen)
      t95 = count(t1134, t1135)
      {t1136, t1137} = elem(position(p, :bb), us ||| @rook)
      t96 = count(t1136, t1137)
      {t1138, t1139} = elem(position(p, :bb), us ||| @knight)
      t97 = count(t1138, t1139)
      t98 = count(bishops_lo &&& 0xAA55AA55, bishops_hi &&& 0xAA55AA55)
      t99 = count(bishops_lo &&& 0x55AA55AA, bishops_hi &&& 0x55AA55AA)
      extra = if(t95 > 1, do: t95 - 1, else: 0) + if(t96 > 2, do: t96 - 2, else: 0) + if(t97 > 2, do: t97 - 2, else: 0) + if(t98 > 1, do: t98 - 1, else: 0) + if(t99 > 1, do: t99 - 1, else: 0)
      if pawns > 8 do
        @pawns
      else
        {t1140, t1141} = elem(position(p, :bb), us)
        if count(t1140, t1141) > 16 do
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
      pawn_file_lo = 0x01010101
      pawn_file_hi = 0x01010101
      fewest = material_problem_loop2(0, fewest)
      fewest = material_problem_loop3(0, p, fewest, us, pawn_file_lo, pawn_file_hi)
      {t1144, t1145} = elem(position(p, :bb), bxor(us, @white))
      if elem(fewest, 8) > 16 - count(t1144, t1145), do: @captures, else: material_problem_loop1(i + 1, p, fewest)
    else
      @read
    end
  end

  defp material_problem_loop3(file, p, fewest, us, pawn_file_lo, pawn_file_hi) do
    if file < 8 do
      {t1142, t1143} = elem(position(p, :bb), us ||| @pawn)
      n = count(t1142 &&& pawn_file_lo, t1143 &&& pawn_file_hi)
      pawn_file_hi = ((pawn_file_hi <<< 1) ||| (pawn_file_lo >>> 31)) &&& 0xFFFFFFFF
      pawn_file_lo = (pawn_file_lo <<< 1) &&& 0xFFFFFFFF
      fewest = material_problem_loop4(0, fewest, file, n)
      material_problem_loop3(file + 1, p, fewest, us, pawn_file_lo, pawn_file_hi)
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
    {t1146, t1147} = elem(position(p, :bb), @white)
    {t1148, t1149} = elem(position(p, :bb), @black)
    occ_lo = t1146 ||| t1148
    occ_hi = t1147 ||| t1149
    {queens_lo, queens_hi} = elem(position(p, :bb), by ||| @queen)
    {t1156, t1157} = if(by == @white, do: black_pawn_from(king), else: white_pawn_from(king))
    {t1158, t1159} = elem(position(p, :bb), by ||| @pawn)
    {t1160, t1161} = knight_from(king)
    {t1162, t1163} = elem(position(p, :bb), by ||| @knight)
    {t1164, t1165} = rook_from(king, occ_lo, occ_hi)
    {t1166, t1167} = elem(position(p, :bb), by ||| @rook)
    {t1168, t1169} = bishop_from(king, occ_lo, occ_hi)
    {t1170, t1171} = elem(position(p, :bb), by ||| @bishop)
    {(t1156 &&& t1158) ||| (t1160 &&& t1162) ||| (t1164 &&& (t1166 ||| queens_lo)) ||| (t1168 &&& (t1170 ||| queens_lo)), (t1157 &&& t1159) ||| (t1161 &&& t1163) ||| (t1165 &&& (t1167 ||| queens_hi)) ||| (t1169 &&& (t1171 ||| queens_hi))}
  end

  # Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
  defp safe_with(p, a, man_a, b, man_b, c, man_c) do
    {t1325, p} = put(p, a, man_a)
    old_a = t1325
    {t1326, p} = put(p, b, man_b)
    old_b = t1326
    {p, t1260} =
      if c >= 0 do
        {t1327, p} = put(p, c, man_c)
        t1260 = t1327
        {p, t1260}
      else
        t1260 = 0
        {p, t1260}
      end
    old_c = t1260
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
      {t1172, t1173} = between((king <<< 6) ||| lsb(rest_lo, rest_hi))
      if ((t1172 &&& filled_lo) ||| (t1173 &&& filled_hi)) == 0 do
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
    {t1174, t1175} = elem(position(p, :bb), side ||| @king)
    king = lsb(t1174, t1175)
    white = mover == @white
    up = if(white, do: 8, else: -8)
    first = if(white, do: 0, else: 7)
    if en_passant != @no_square do
      safe_with(p, en_passant - up, mover ||| @pawn, en_passant + up, 0, -1, 0)
    else
      {checking_lo, checking_hi} = checkers(p, king, mover)
      {all_lo, all_hi} = elem(position(p, :bb), mover)
      {t1180, t1181} = elem(position(p, :bb), @white)
      {t1182, t1183} = elem(position(p, :bb), @black)
      empty_lo = bnot(t1180 ||| t1182) &&& 0xFFFFFFFF
      empty_hi = bnot(t1181 ||| t1183) &&& 0xFFFFFFFF
      # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
      # pawn that promoted: each only if one is missing
      {t1184, t1185} = elem(position(p, :bb), side)
      missing = count(t1184, t1185) < 16
      passant = missing and ({t1186, t1187} = elem(position(p, :bb), side ||| @pawn); count(t1186, t1187) < 8)
      {t1188, t1189} = elem(position(p, :bb), mover ||| @pawn)
      promoted = count(t1188, t1189) < 8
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
        t1261 = false
        {p, t1261} =
          if free and answers_all(king, checking_lo, checking_hi, s, bit_lo(one), bit_hi(one)) do
            {t1341, p} = safe_with(p, one, mover ||| @pawn, s, 0, -1, 0)
            t1261 = t1341
            {p, t1261}
          else
            {p, t1261}
          end
        if t1261 do
          {true, p}
        else
          t1262 = false
          {p, t1262} =
            if free and kind == @pawn and rank == 3 and (t1190 = one - up; ((empty_lo &&& bit_lo(t1190)) ||| (empty_hi &&& bit_hi(t1190))) != 0) and (t1191 = one - up; answers_all(king, checking_lo, checking_hi, s, bit_lo(t1191), bit_hi(t1191))) do
              {t1342, p} = safe_with(p, one - up, mover ||| @pawn, s, 0, -1, 0)
              t1262 = t1342
              {p, t1262}
            else
              {p, t1262}
            end
          if t1262 do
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
        t1263 = false
        {p, t1263} =
          if taken != 0 and answers_all(king, checking_lo, checking_hi, s, bit_lo(x), bit_hi(x)) do
            {t1343, p} = safe_with(p, x, mover ||| @pawn, s, taken, -1, 0)
            t1263 = t1343
            {p, t1263}
          else
            {p, t1263}
          end
        if t1263 do
          {true, p}
        else
          t1264 = false
          {p, t1264} =
            if kind == @pawn and passant and rank == 5 and free and answers_all(king, checking_lo, checking_hi, s, bit_lo(x) ||| bit_lo(one), bit_hi(x) ||| bit_hi(one)) do
              {t1344, p} = safe_with(p, x, mover ||| @pawn, s, 0, one, side ||| @pawn)
              t1264 = t1344
              {p, t1264}
            else
              {p, t1264}
            end
          if t1264 do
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
          {t1194, t1195} = knight_from(s)
          from_lo = t1194
          from_hi = t1195
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @bishop do
          {t1196, t1197} = elem(position(p, :bb), @white)
          {t1198, t1199} = elem(position(p, :bb), @black)
          {t1200, t1201} = bishop_from(s, t1196 ||| t1198, t1197 ||| t1199)
          from_lo = t1200
          from_hi = t1201
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @rook do
          {t1202, t1203} = elem(position(p, :bb), @white)
          {t1204, t1205} = elem(position(p, :bb), @black)
          {t1206, t1207} = rook_from(s, t1202 ||| t1204, t1203 ||| t1205)
          from_lo = t1206
          from_hi = t1207
          {from_lo, from_hi}
        else
          {from_lo, from_hi}
        end
      {from_lo, from_hi} =
        if kind == @queen do
          {t1208, t1209} = elem(position(p, :bb), @white)
          {t1210, t1211} = elem(position(p, :bb), @black)
          {t1212, t1213} = rook_from(s, t1208 ||| t1210, t1209 ||| t1211)
          {t1214, t1215} = elem(position(p, :bb), @white)
          {t1216, t1217} = elem(position(p, :bb), @black)
          {t1218, t1219} = bishop_from(s, t1214 ||| t1216, t1215 ||| t1217)
          from_lo = t1212 ||| t1218
          from_hi = t1213 ||| t1219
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
      t1265 = false
      {p, t1265} =
        if answers_all(king, checking_lo, checking_hi, s, bit_lo(x), bit_hi(x)) do
          {t1340, p} = safe_with(p, x, man, s, taken, -1, 0)
          t1265 = t1340
          {p, t1265}
        else
          {p, t1265}
        end
      if t1265 do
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
      {t1220, t1221} = elem(position(p, :bb), us ||| @king)
      king = lsb(t1220, t1221) - first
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
              if letter >= ?a and letter <= ?h and (t1226 = first + letter - ?a; ((rooks_lo &&& bit_lo(t1226)) ||| (rooks_hi &&& bit_hi(t1226))) != 0) do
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
      t1225 = first + f
      if ((rooks_lo &&& bit_lo(t1225)) ||| (rooks_hi &&& bit_hi(t1225))) != 0 do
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
      t1224 = first + f
      if ((rooks_lo &&& bit_lo(t1224)) ||| (rooks_hi &&& bit_hi(t1224))) != 0 do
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
      {t1227, t1228} = elem(position(p, :bb), @white ||| @king)
      if count(t1227, t1228) != 1 or ({t1229, t1230} = elem(position(p, :bb), @black ||| @king); count(t1229, t1230) != 1) do
        {@kings, p}
      else
        {t1231, t1232} = elem(position(p, :bb), @white ||| @pawn)
        {t1233, t1234} = elem(position(p, :bb), @black ||| @pawn)
        if (((t1231 ||| t1233) &&& 0x000000FF) ||| ((t1232 ||| t1234) &&& 0xFF000000)) != 0 do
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
          {t1235, t1236} = elem(position(p, :bb), bxor(position(p, :side), @white) ||| @king)
          {t1237, t1238} = elem(position(p, :bb), @white)
          {t1239, t1240} = elem(position(p, :bb), @black)
          if attacked_by(p, lsb(t1235, t1236), position(p, :side), t1237 ||| t1239, t1238 ||| t1240) do
            {@opponent_in_check, p}
          else
            if strict do
              problem = material_problem(p)
              if problem != @read do
                {problem, p}
              else
                t1266 = false
                {p, t1266} =
                  if square != @no_square do
                    {t1346, p} = check_explained(p, square, false)
                    t1266 = not t1346
                    {p, t1266}
                  else
                    {p, t1266}
                  end
                square = if t1266, do: @no_square, else: square
                t1267 = false
                {p, t1267} =
                  if square == @no_square and in_check(p) do
                    t1268 = true
                    {p, t1268} =
                      if not (position(p, :halfmove) == 0) do
                        {t1347, p} = check_explained(p, @no_square, true)
                        t1268 = not t1347
                        {p, t1268}
                      else
                        {p, t1268}
                      end
                    t1267 = t1268
                    {p, t1267}
                  else
                    {p, t1267}
                  end
                if t1267 do
                  {t1348, p} = check_explained(p, @no_square, false)
                  if not t1348 do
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
      t1351 = set_clear(search(game(g, :search), :drawn))
      g = game(g, search: search(game(g, :search), drawn: t1351))
      find_drawn_loop1(0, g, repetition, n)
    end
  end

  defp find_drawn_loop1(i, g, repetition, n) do
    if i < n do
      times = 0
      times = find_drawn_loop2(i, g, n, i, times)
      t1269 = false
      {g, t1269} =
        if times >= repetition - 1 do
          {t1352, t1353} = set_put(search(game(g, :search), :drawn), Map.fetch!(game(g, :history), @words * i), 0)
          g = game(g, search: search(game(g, :search), drawn: t1353))
          t1269 = t1352 < 0
          {g, t1269}
        else
          {g, t1269}
        end
      if t1269 do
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
          {t1354, t1355} = run_both(game(g, :search), p, open, @domino_plies, @domino_moves)
          g = game(g, search: t1355)
          proven = proven ||| t1354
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
              {t1356, t1357} = run_both(game(g, :search), p, deep, @deep_plies, @deep_moves)
              g = game(g, search: t1357)
              proven = proven ||| t1356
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
      t1270 = false
      {g, t1270} =
        if (ask &&& bnot(proven) &&& (1 <<< i)) != 0 do
          {t1358, t1359} = run_rules(game(g, :search), p, if(i == 0, do: @white, else: @black), if(game(g, :fifty_moves), do: 100, else: 150), elem(first, i))
          g = game(g, search: t1359)
          t1270 = t1358
          {g, t1270}
        else
          {g, t1270}
        end
      if t1270 do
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
      {t1245, t1246} = if(position(p, :side) == @white, do: ({t1241, t1242} = elem(position(p, :bb), position(p, :side) ||| @king); t100_lo = (t1241 <<< 8) &&& 0xFFFFFFFF; t100_hi = ((t1242 <<< 8) ||| (t1241 >>> 24)) &&& 0xFFFFFFFF; {((t100_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t100_lo >>> 1) &&& 0x7F7F7F7F), ((t100_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t100_hi >>> 1) &&& 0x7F7F7F7F)}), else: ({t1243, t1244} = elem(position(p, :bb), position(p, :side) ||| @king); t101_lo = ((t1243 >>> 8) ||| (t1244 <<< 24)) &&& 0xFFFFFFFF; t101_hi = t1244 >>> 8; {((t101_lo <<< 1) &&& 0xFEFEFEFE) ||| ((t101_lo >>> 1) &&& 0x7F7F7F7F), ((t101_hi <<< 1) &&& 0xFEFEFEFE) ||| ((t101_hi >>> 1) &&& 0x7F7F7F7F)}))
      {t1247, t1248} = elem(position(p, :bb), bxor(position(p, :side), @white) ||| @pawn)
      game(g, check_before: ((t1245 &&& t1247) ||| (t1246 &&& t1248)) != 0)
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
      {t1249, t1250} = elem(position(game(g, :position), :bb), position(game(g, :position), :side))
      if ((t1249 &&& bit_lo(from)) ||| (t1250 &&& bit_hi(from))) == 0 do
        {false, g}
      else
        c = look(game(g, :position))
        {t1251, t1252} = targets_of(game(g, :position), from, c)
        if ((t1251 &&& bit_lo(to)) ||| (t1252 &&& bit_hi(to))) == 0 do
          {false, g}
        else
          flags = flags_of(game(g, :position), elem(position(game(g, :position), :board), from) &&& 7, from, to)
          promotes = (flags &&& @flag_promotion) != 0
          if promotes != (promotion != 0) or (promotes and promotion != @queen and promotion != @rook and promotion != @bishop and promotion != @knight) do
            {false, g}
          else
            t1360 = make(game(g, :position), from ||| (to <<< 6) ||| (flags <<< 12), promotion)
            g = game(g, position: t1360)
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
      {t1253, t1254} = Map.fetch!(game(g, :history), i)
      g = game(g, history: Map.put(game(g, :history), i - @words, {t1253, t1254}))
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
