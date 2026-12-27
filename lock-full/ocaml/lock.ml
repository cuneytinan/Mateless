(* Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because
   the pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a
   64-bit integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. *)

(* Sets of squares: the operations of int64, unsigned where it matters. *)
external ( &&& ) : int64 -> int64 -> int64 = "%int64_and"
external ( ||| ) : int64 -> int64 -> int64 = "%int64_or"
external ( ^^^ ) : int64 -> int64 -> int64 = "%int64_xor"
external ( <<< ) : int64 -> int -> int64 = "%int64_lsl"
external ( >>> ) : int64 -> int -> int64 = "%int64_lsr"
external ( +% ) : int64 -> int64 -> int64 = "%int64_add"
external ( -% ) : int64 -> int64 -> int64 = "%int64_sub"
external ( *% ) : int64 -> int64 -> int64 = "%int64_mul"
let[@inline] lnot64 (w : int64) = w ^^^ -1L
let[@inline] eq64 (a : int64) (b : int64) = a = b
let[@inline] ne64 (a : int64) (b : int64) = a <> b

(* Rows of sets of squares, of small numbers and of numbers. *)
type words = Bytes.t
external get64 : Bytes.t -> int -> int64 = "%caml_bytes_get64u"
external set64 : Bytes.t -> int -> int64 -> unit = "%caml_bytes_set64u"
let words n : words = Bytes.make (8 * n) '\000'
let[@inline] get (a : words) i = get64 a (i lsl 3)
let[@inline] set (a : words) i w = set64 a (i lsl 3) w
let[@inline] byte a i = Char.code (Bytes.unsafe_get a i)
let words_of a = let w = words (Array.length a) in Array.iteri (set w) a; w
let bytes_of a = Bytes.init (Array.length a) (fun i -> Char.chr a.(i))

let lsb_of = bytes_of [|
  0; 1; 2; 53; 3; 7; 54; 27; 4; 38; 41; 8; 34; 55; 48; 28; 62; 5; 39; 46; 44; 42; 22; 9; 24; 35; 59; 56; 49; 18; 29; 11;
  63; 52; 6; 26; 37; 40; 33; 47; 61; 45; 43; 21; 23; 58; 17; 10; 51; 25; 36; 32; 60; 20; 57; 16; 50; 31; 19; 15; 30; 14; 13; 12 |]
(* The lowest square of a set that is not empty; how many squares a set has. *)
let[@inline] lsb w = byte lsb_of (Int64.to_int (((w &&& (0L -% w)) *% 0x022FDD63CC95386DL) >>> 58))
let count w =
  let w = w -% ((w >>> 1) &&& 0x5555555555555555L) in
  let w = (w &&& 0x3333333333333333L) +% ((w >>> 2) &&& 0x3333333333333333L) in
  Int64.to_int ((((w +% (w >>> 4)) &&& 0x0F0F0F0F0F0F0F0FL) *% 0x0101010101010101L) >>> 56)

(* ==== 1. What the lock detector reads ==== *)

(* What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. *)
type pieces = {
  mutable white_pawns : int64;
  mutable black_pawns : int64;
  mutable white_king : int64;
  mutable black_king : int64;
  mutable white_bishops : int64;
  mutable black_bishops : int64;
  mutable white_knights : int64;
  mutable black_knights : int64;
  mutable white_rooks : int64;
  mutable black_rooks : int64;
  mutable white_queens : int64;
  mutable black_queens : int64;
  mutable white_to_move : bool;
  mutable en_passant : bool;  (* the side to move can capture en passant *)
  mutable white_castles : bool;  (* White has a castling right (its king and that rook in place) *)
  mutable black_castles : bool;
}
let new_pieces () : pieces = {
  white_pawns = 0L; black_pawns = 0L; white_king = 0L; black_king = 0L; white_bishops = 0L; black_bishops = 0L;
  white_knights = 0L; black_knights = 0L; white_rooks = 0L; black_rooks = 0L; white_queens = 0L; black_queens = 0L;
  white_to_move = false; en_passant = false; white_castles = false; black_castles = false
}

(* ==== 2. Pieces, colours, squares ==== *)

(* A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square. *)
let c_black = 0
let c_white = 8
let c_pawn = 1
let c_king = 2
let c_queen = 3
let c_knight = 4
let c_rook = 5
let c_bishop = 6
let c_no_square = (-1)

(* ==== 3. Bitboards ==== *)

let all = 0xFFFFFFFFFFFFFFFFL
let file_a = 0x0101010101010101L
let file_h = 0x8080808080808080L
let file_ab = 0x0303030303030303L
let file_gh = 0xC0C0C0C0C0C0C0C0L
let rank_1 = 0xFFL
let rank_3 = 0x0000000000FF0000L
let rank_6 = 0x0000FF0000000000L
let rank_8 = 0xFF00000000000000L
let dark_squares = 0xAA55AA55AA55AA55L  (* a1 is dark *)
let[@inline] bit (sq : int) : int64 =
  (Int64.of_int 1) <<< sq

let[@inline] several (w : int64) : bool =
  ne64 (w &&& (w -% 1L)) 0L

(* The two squares beside every square of the set. *)
let[@inline] sideways (w : int64) : int64 =
  ((w <<< 1) &&& lnot64 file_a) ||| ((w >>> 1) &&& lnot64 file_h)

let[@inline] sideways2 (w : int64) : int64 =
  ((w <<< 2) &&& lnot64 file_ab) ||| ((w >>> 2) &&& lnot64 file_gh)

let[@inline] north (w : int64) : int64 =
  w <<< 8

let[@inline] south (w : int64) : int64 =
  w >>> 8

(* Every square of the set and its eight neighbours. *)
let[@inline] zone (w : int64) : int64 =
  let v = w ||| (w <<< 8) ||| (w >>> 8) in
  v ||| sideways v

(* The four diagonal neighbours of every square of the set. *)
let[@inline] diagonal (w : int64) : int64 =
  sideways ((w <<< 8) ||| (w >>> 8))

(* What pawns attack: White's north, Black's south. *)
let[@inline] pawn_hits (p : int64) (white : bool) : int64 =
  if white then sideways (p <<< 8) else sideways (p >>> 8)

(* One step the way a side's pawns go. *)
let[@inline] ahead (p : int64) (white : bool) : int64 =
  if white then p <<< 8 else p >>> 8

(* The squares a knight and a king step to. *)
let knight_from = words_of [|
  0x0000000000020400L; 0x0000000000050800L; 0x00000000000A1100L; 0x0000000000142200L; 0x0000000000284400L;
  0x0000000000508800L; 0x0000000000A01000L; 0x0000000000402000L; 0x0000000002040004L; 0x0000000005080008L;
  0x000000000A110011L; 0x0000000014220022L; 0x0000000028440044L; 0x0000000050880088L; 0x00000000A0100010L;
  0x0000000040200020L; 0x0000000204000402L; 0x0000000508000805L; 0x0000000A1100110AL; 0x0000001422002214L;
  0x0000002844004428L; 0x0000005088008850L; 0x000000A0100010A0L; 0x0000004020002040L; 0x0000020400040200L;
  0x0000050800080500L; 0x00000A1100110A00L; 0x0000142200221400L; 0x0000284400442800L; 0x0000508800885000L;
  0x0000A0100010A000L; 0x0000402000204000L; 0x0002040004020000L; 0x0005080008050000L; 0x000A1100110A0000L;
  0x0014220022140000L; 0x0028440044280000L; 0x0050880088500000L; 0x00A0100010A00000L; 0x0040200020400000L;
  0x0204000402000000L; 0x0508000805000000L; 0x0A1100110A000000L; 0x1422002214000000L; 0x2844004428000000L;
  0x5088008850000000L; 0xA0100010A0000000L; 0x4020002040000000L; 0x0400040200000000L; 0x0800080500000000L;
  0x1100110A00000000L; 0x2200221400000000L; 0x4400442800000000L; 0x8800885000000000L; 0x100010A000000000L;
  0x2000204000000000L; 0x0004020000000000L; 0x0008050000000000L; 0x00110A0000000000L; 0x0022140000000000L;
  0x0044280000000000L; 0x0088500000000000L; 0x0010A00000000000L; 0x0020400000000000L
|]
let king_from = words_of [|
  0x0000000000000302L; 0x0000000000000705L; 0x0000000000000E0AL; 0x0000000000001C14L; 0x0000000000003828L;
  0x0000000000007050L; 0x000000000000E0A0L; 0x000000000000C040L; 0x0000000000030203L; 0x0000000000070507L;
  0x00000000000E0A0EL; 0x00000000001C141CL; 0x0000000000382838L; 0x0000000000705070L; 0x0000000000E0A0E0L;
  0x0000000000C040C0L; 0x0000000003020300L; 0x0000000007050700L; 0x000000000E0A0E00L; 0x000000001C141C00L;
  0x0000000038283800L; 0x0000000070507000L; 0x00000000E0A0E000L; 0x00000000C040C000L; 0x0000000302030000L;
  0x0000000705070000L; 0x0000000E0A0E0000L; 0x0000001C141C0000L; 0x0000003828380000L; 0x0000007050700000L;
  0x000000E0A0E00000L; 0x000000C040C00000L; 0x0000030203000000L; 0x0000070507000000L; 0x00000E0A0E000000L;
  0x00001C141C000000L; 0x0000382838000000L; 0x0000705070000000L; 0x0000E0A0E0000000L; 0x0000C040C0000000L;
  0x0003020300000000L; 0x0007050700000000L; 0x000E0A0E00000000L; 0x001C141C00000000L; 0x0038283800000000L;
  0x0070507000000000L; 0x00E0A0E000000000L; 0x00C040C000000000L; 0x0302030000000000L; 0x0705070000000000L;
  0x0E0A0E0000000000L; 0x1C141C0000000000L; 0x3828380000000000L; 0x7050700000000000L; 0xE0A0E00000000000L;
  0xC040C00000000000L; 0x0203000000000000L; 0x0507000000000000L; 0x0A0E000000000000L; 0x141C000000000000L;
  0x2838000000000000L; 0x5070000000000000L; 0xA0E0000000000000L; 0x40C0000000000000L
|]

(* Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ. *)
let bishops_see (from : int64) (occ : int64) : int64 =
  let open_ = lnot64 occ in
  let seen = ref 0L in
  let ne = ref from in
  let nw = ref from in
  let se = ref from in
  let sw = ref from in
  while ne64 (!ne ||| !nw ||| !se ||| !sw) 0L do
    ne := (!ne <<< 9) &&& lnot64 file_a;
    nw := (!nw <<< 7) &&& lnot64 file_h;
    se := (!se >>> 7) &&& lnot64 file_a;
    sw := (!sw >>> 9) &&& lnot64 file_h;
    seen := !seen ||| !ne ||| !nw ||| !se ||| !sw;
    ne := !ne &&& open_;
    nw := !nw &&& open_;
    se := !se &&& open_;
    sw := !sw &&& open_
  done;
  !seen

let rooks_see (from : int64) (occ : int64) : int64 =
  let open_ = lnot64 occ in
  let seen = ref 0L in
  let n = ref from in
  let s = ref from in
  let e = ref from in
  let w = ref from in
  while ne64 (!n ||| !s ||| !e ||| !w) 0L do
    n := !n <<< 8;
    s := !s >>> 8;
    e := (!e <<< 1) &&& lnot64 file_a;
    w := (!w >>> 1) &&& lnot64 file_h;
    seen := !seen ||| !n ||| !s ||| !e ||| !w;
    n := !n &&& open_;
    s := !s &&& open_;
    e := !e &&& open_;
    w := !w &&& open_
  done;
  !seen

let bishop_from (sq : int) (occ : int64) : int64 =
  bishops_see (bit sq) occ

let rook_from (sq : int) (occ : int64) : int64 =
  rooks_see (bit sq) occ

(* Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ. *)
let sliders_on (sq : int) (occ : int64) (bishops : int64) (rooks : int64) : int64 =
  let seen = ref 0L in
  if ne64 bishops 0L then begin
    seen := bishop_from sq occ &&& bishops
  end;
  if ne64 rooks 0L then begin
    seen := !seen ||| (rook_from sq occ &&& rooks)
  end;
  !seen

let snipers_on (sq : int) (bishops : int64) (rooks : int64) : int64 =
  sliders_on sq 0L bishops rooks

(* The squares strictly between a and b on one line, and the whole line through them. *)
let squares_between (a : int) (b : int) : int64 =
  let slant = bishop_from a (bit b) in
  if ne64 (slant &&& bit b) 0L then begin
    slant &&& bishop_from b (bit a)
  end else begin
    rook_from a (bit b) &&& rook_from b (bit a)
  end

let line_through (a : int) (b : int) : int64 =
  let slant = bishop_from a 0L in
  (if ne64 (slant &&& bit b) 0L then slant &&& bishop_from b 0L else rook_from a 0L &&& rook_from b 0L) ||| bit a ||| bit b

(* ==== 4. Attacks ==== *)

(* Every square colour `by` attacks, or defends, with the board occupied as occ. *)
let attacks_of (bb : words) (by : int) (occ : int64) : int64 =
  let a = ref (pawn_hits (get bb (by lor c_pawn)) (by = c_white) ||| get king_from (lsb (get bb (by lor c_king)))) in
  let n = get bb (by lor c_knight) in
  if ne64 n 0L then begin
    let one = sideways n in
    let two = sideways2 n in
    a := !a ||| (one <<< 16) ||| (one >>> 16) ||| (two <<< 8) ||| (two >>> 8)
  end;
  let r = get bb (by lor c_rook) ||| get bb (by lor c_queen) in
  let b = get bb (by lor c_bishop) ||| get bb (by lor c_queen) in
  if ne64 r 0L then begin
    a := !a ||| rooks_see r occ
  end;
  if ne64 b 0L then begin
    a := !a ||| bishops_see b occ
  end;
  !a

(* ==== 5. The static tests: the sides that can never be mated ==== *)

(* The side asked about is the one that is to be proven unable to be mated (the flagged side); the
   other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
   these bits. *)
let c_ask_white = 1
let c_ask_black = 2
let c_ask_both = 3
let[@inline] ask_bit (colour : int) : int =
  if colour = c_white then c_ask_white else c_ask_black

(* The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
   bitboards, the side to move and the en passant square; it plays no move. *)

(* What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
   squares where its king's second flight rule does not count (its twin bishops may stand there). *)
type census = {
  mutable wp : int64;
  mutable bp : int64;
  mutable wk : int64;
  mutable bk : int64;
  mutable wb : int64;
  mutable bb : int64;
  mutable w_twin : int64;
  mutable b_twin : int64;
  mutable side : int;
}
let new_census () : census = {
  wp = 0L; bp = 0L; wk = 0L; bk = 0L; wb = 0L; bb = 0L; w_twin = 0L; b_twin = 0L; side = 0
}

(* What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
   and the squares that boxed men hold. *)
type reach = {
  mutable w_cone : int64;
  mutable b_cone : int64;
  mutable w_king : int64;
  mutable b_king : int64;
  mutable w_bish : int64;
  mutable b_bish : int64;
  mutable boxed : int64;
}
let new_reach () : reach = {
  w_cone = 0L; b_cone = 0L; w_king = 0L; b_king = 0L; w_bish = 0L; b_bish = 0L; boxed = 0L
}

(* Every square reachable from g by steps north (south) through squares of p, in three shifts. *)
let[@inline] fill_north (g : int64) (p : int64) : int64 =
  let a = g ||| (p &&& (g <<< 8)) in
  let q = p &&& (p <<< 8) in
  let b = a ||| (q &&& (a <<< 16)) in
  let r = q &&& (q <<< 16) in
  b ||| (r &&& (b <<< 32))

let[@inline] fill_south (g : int64) (p : int64) : int64 =
  let a = g ||| (p &&& (g >>> 8)) in
  let q = p &&& (p >>> 8) in
  let b = a ||| (q &&& (a >>> 16)) in
  let r = q &&& (q >>> 16) in
  b ||| (r &&& (b >>> 32))

(* The squares a man of either side can take on: its king's reach, and on along the pawns' files. *)
let[@inline] takes_south (t : int64) (wall : int64) : int64 =
  t ||| south (fill_south (t &&& lnot64 wall) (lnot64 wall))

let[@inline] takes_north (t : int64) (wall : int64) : int64 =
  t ||| north (fill_north (t &&& lnot64 wall) (lnot64 wall))

(* Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
   at most one; the king squares where it may not be used. *)
let[@inline] twin_squares (b : int64) : int64 =
  let dark = b &&& dark_squares in
  let light = b &&& lnot64 dark_squares in
  (if several dark then lnot64 dark_squares else 0L) ||| (if several light then dark_squares else 0L)

let[@inline] take_census (b : words) (side : int) (c : census) : unit =
  c.side <- side;
  c.wp <- get b (c_white lor c_pawn);
  c.bp <- get b (c_black lor c_pawn);
  c.wk <- get b (c_white lor c_king);
  c.bk <- get b (c_black lor c_king);
  c.wb <- get b (c_white lor c_bishop);
  c.bb <- get b (c_black lor c_bishop);
  c.w_twin <- twin_squares c.wb;
  c.b_twin <- twin_squares c.bb;
  ()

(* The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
   ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
   where the mater's king can; twins: where the second flight rule does not count. *)
let[@inline] net_catches (hits : int64) (king : int64) (bishops : int64) (cone : int64) (mater : int64) (boxed : int64) (twins : int64) : bool =
  let free = lnot64 (cone ||| boxed ||| zone mater ||| hits) in
  let spare = free &&& lnot64 bishops in
  let two = (north free ||| south free) &&& sideways free &&& lnot64 twins in
  ne64 (hits &&& king &&& lnot64 (sideways spare ||| north spare ||| south spare ||| two)) 0L

(* Of the sides in ask, those whose king the net can catch. *)
let[@inline] net_leaks_to (c : census) (s : reach) (ask : int) : int =
  let leaks = ref 0 in
  if (ask land c_ask_white) <> 0 then begin
    let hits = diagonal s.b_bish ||| sideways (south s.b_cone) in
    if net_catches hits s.w_king s.w_bish s.w_cone s.b_king s.boxed c.w_twin then begin
      leaks := !leaks lor c_ask_white
    end
  end;
  if (ask land c_ask_black) <> 0 then begin
    let hits = diagonal s.w_bish ||| sideways (north s.w_cone) in
    if net_catches hits s.b_king s.b_bish s.b_cone s.w_king s.boxed c.b_twin then begin
      leaks := !leaks lor c_ask_black
    end
  end;
  !leaks

(* Can a pawn promote, or a pawn capture a pawn? *)
let[@inline] pawns_break (w_cone : int64) (b_cone : int64) : bool =
  ne64 ((w_cone &&& rank_8) ||| (b_cone &&& rank_1) ||| (north (sideways w_cone) &&& b_cone)) 0L

(* The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
   square (0: none), and the level fails if it can move after all. *)

(* The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
   ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
   enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
   `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
   squares it can never step to; block: squares a bishop's line never crosses. *)
let diagonal_meets (from : int) (block : int64) (squares : int64) : bool =
  ne64 (bishop_from from block &&& squares) 0L

let stalemate_guard (taken0 : int64) (reach : int64) (shut : int64) (enemy_king : int64) (enemy_bishops : bool) (block : int64) : int64 =
  let taken = ref taken0 in
  let guard = ref 0L in
  while ne64 !taken 0L do
    let sq = lsb !taken in
    let pawn = bit sq in
    let near = get king_from sq in
    let from = near &&& enemy_king in
    let kings = ref (reach &&& lnot64 (near ||| pawn)) in
    let closed = shut ||| near ||| pawn in
    let held = ref true in
    taken := !taken &&& (!taken -% 1L);
    while ne64 !kings 0L && !held do
      let k = lsb !kings in
      kings := !kings &&& (!kings -% 1L);
      if ne64 (get king_from k &&& lnot64 closed) 0L then begin
        held := false
      end else if enemy_bishops && diagonal_meets k (block ||| pawn) from then begin
        held := false
      end
    done;
    if !held then begin
      guard := !guard ||| pawn
    end
  done;
  !guard

(* The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
   squares it can step to: those, or its own square when the rule does not apply (no step at all, a
   pawn that can take the checking one, a bishop on the board). *)
let[@inline] check_seed (c : census) : int64 =
  let white = c.side = c_white in
  let king = if white then c.wk else c.bk in
  let enemy = if white then c.bk else c.wk in
  let own = if white then c.wp else c.bp in
  let pawns = if white then c.bp else c.wp in
  if ne64 (c.wb ||| c.bb) 0L then begin
    king
  end else begin
    let checking = pawn_hits king white &&& pawns in
    if eq64 checking 0L then begin
      king
    end else begin
      let steps = get king_from (lsb king) &&& lnot64 own &&& lnot64 (pawn_hits pawns (not white)) &&& lnot64 (get king_from (lsb enemy)) in
      if eq64 steps 0L || ne64 (pawn_hits checking (not white) &&& own) 0L then begin
        king
      end else begin
        steps
      end
    end
  end

(* One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
   -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
   structure leaks whichever side is asked about, otherwise the sets the net reads. *)
let lock_level (c : census) (frozen : int64) (out : reach) : bool =
  let exception Return of bool in
  try
    let wp = c.wp in
    let bp = c.bp in
    let wk = c.wk in
    let bk = c.bk in
    let white_frozen = eq64 frozen wk in
    let black_frozen = eq64 frozen bk in
    if pawns_break (fill_north wp (lnot64 ((bp &&& lnot64 wk) ||| frozen))) (fill_south bp (lnot64 ((wp &&& lnot64 bk) ||| frozen))) then begin
      false
    end else begin
      let near_white = if white_frozen then zone wk else 0L in
      let near_black = if black_frozen then zone bk else 0L in
      let w_seed = if eq64 frozen 0L && c.side = c_white then check_seed c else wk in
      let b_seed = if eq64 frozen 0L && c.side = c_black then check_seed c else bk in
      let w_fixed = ref wp in
      let b_fixed = ref bp in
      let w_king = ref w_seed in
      let b_king = ref b_seed in
      let w_take = ref w_seed in
      let b_take = ref b_seed in
      let w_wall = ref all in
      let b_wall = ref all in
      let w_guard = ref all in
      let b_guard = ref all in
      let changed = ref true in
      let go1 = ref true in
      while !go1 && !changed do
        let w_wall_before = !w_wall in
        let b_wall_before = !b_wall in
        w_wall := (wp &&& lnot64 (!b_take &&& lnot64 !w_guard)) ||| frozen;
        b_wall := (bp &&& lnot64 (!w_take &&& lnot64 !b_guard)) ||| frozen;
        let wf = !w_fixed &&& !w_wall &&& south (!b_wall ||| !w_fixed) in
        let bf = !b_fixed &&& !b_wall &&& north (!w_wall ||| !b_fixed) in
        if eq64 !w_wall w_wall_before && eq64 !b_wall b_wall_before && eq64 wf !w_fixed && eq64 bf !b_fixed then begin
          go1 := false
        end else begin
          let b_hits = sideways (south bf) in
          let w_hits = sideways (north wf) in
          let w = ref !w_king in
          let b = ref !b_king in
          let w_open = lnot64 (wf ||| b_hits ||| near_black) in
          let b_open = lnot64 (bf ||| w_hits ||| near_white) in
          (* both kings' reaches in one loop, two steps a round: a processor works on the two at once *)
          let w_east = w_open &&& lnot64 file_a in
          let w_west = w_open &&& lnot64 file_h in
          let b_east = b_open &&& lnot64 file_a in
          let b_west = b_open &&& lnot64 file_h in
          let w_seen = ref 0L in
          let b_seen = ref 0L in
          while ne64 ((!w ^^^ !w_seen) ||| (!b ^^^ !b_seen)) 0L do
            let v = ref (!w ||| (!w <<< 8) ||| (!w >>> 8)) in
            let u = ref (!b ||| (!b <<< 8) ||| (!b >>> 8)) in
            w_seen := !w ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
            b_seen := !b ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west);
            v := !w_seen ||| (!w_seen <<< 8) ||| (!w_seen >>> 8);
            u := !b_seen ||| (!b_seen <<< 8) ||| (!b_seen >>> 8);
            w := !w_seen ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
            b := !b_seen ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west)
          done;
          if (white_frozen && ne64 !w wk) || (black_frozen && ne64 !b bk) then begin
            raise_notrace (Return false)  (* the frozen king can move *)
          end;
          let bt = takes_south (!b_take ||| !b) !b_wall in
          let wt = takes_north (!w_take ||| !w) !w_wall in
          let block = wf ||| bf in
          let w_taken = wp &&& bt &&& wf in
          let b_taken = bp &&& wt &&& bf in
          let wg = ref 0L in
          let bg = ref 0L in
          if eq64 c.wb 0L && ne64 w_taken 0L && eq64 wp wf then begin
            wg := stalemate_guard w_taken !w (wf ||| b_hits) !b (ne64 c.bb 0L) block
          end;
          if eq64 c.bb 0L && ne64 b_taken 0L && eq64 bp bf then begin
            bg := stalemate_guard b_taken !b (bf ||| w_hits) !w (ne64 c.wb 0L) block
          end;
          changed := ne64 !wg !w_guard || ne64 !bg !b_guard || ne64 wf !w_fixed || ne64 bf !b_fixed || ne64 !w !w_king || ne64 !b !b_king || ne64 bt !b_take || ne64 wt !w_take;
          w_fixed := wf;
          b_fixed := bf;
          w_king := !w;
          b_king := !b;
          w_take := wt;
          b_take := bt;
          w_guard := !wg;
          b_guard := !bg
        end
      done;
      if ne64 (!w_guard ||| !b_guard) 0L then begin  (* a king that takes a guarded pawn ends the game: its reach stops there *)
        let w_open = lnot64 (!w_fixed ||| sideways (south !b_fixed) ||| near_black ||| (bp &&& !b_guard)) in
        let b_open = lnot64 (!b_fixed ||| sideways (north !w_fixed) ||| near_white ||| (wp &&& !w_guard)) in
        w_king := w_seed;
        b_king := b_seed;
        (* both kings' reaches in one loop, two steps a round: a processor works on the two at once *)
        let w_east = w_open &&& lnot64 file_a in
        let w_west = w_open &&& lnot64 file_h in
        let b_east = b_open &&& lnot64 file_a in
        let b_west = b_open &&& lnot64 file_h in
        let w_seen = ref 0L in
        let b_seen = ref 0L in
        while ne64 ((!w_king ^^^ !w_seen) ||| (!b_king ^^^ !b_seen)) 0L do
          let v = ref (!w_king ||| (!w_king <<< 8) ||| (!w_king >>> 8)) in
          let u = ref (!b_king ||| (!b_king <<< 8) ||| (!b_king >>> 8)) in
          w_seen := !w_king ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
          b_seen := !b_king ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west);
          v := !w_seen ||| (!w_seen <<< 8) ||| (!w_seen >>> 8);
          u := !b_seen ||| (!b_seen <<< 8) ||| (!b_seen >>> 8);
          w_king := !w_seen ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
          b_king := !b_seen ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west)
        done
      end;
      let w_cone = fill_north wp (lnot64 !b_wall) in
      let b_cone = fill_south bp (lnot64 !w_wall) in
      let w_bish = ref c.wb in
      let b_bish = ref c.bb in
      if pawns_break w_cone b_cone then begin
        false
      end else begin
        if ne64 (!w_bish ||| !b_bish) 0L then begin
          let open_ = lnot64 (!w_fixed ||| !b_fixed) in
          (* and both sides' bishops *)
          let open_east = open_ &&& lnot64 file_a in
          let open_west = open_ &&& lnot64 file_h in
          let wb_seen = ref 0L in
          let bb_seen = ref 0L in
          while ne64 ((!w_bish ^^^ !wb_seen) ||| (!b_bish ^^^ !bb_seen)) 0L do
            let v = ref ((!w_bish <<< 8) ||| (!w_bish >>> 8)) in
            let u = ref ((!b_bish <<< 8) ||| (!b_bish >>> 8)) in
            wb_seen := !w_bish ||| ((!v <<< 1) &&& open_east) ||| ((!v >>> 1) &&& open_west);
            bb_seen := !b_bish ||| ((!u <<< 1) &&& open_east) ||| ((!u >>> 1) &&& open_west);
            v := (!wb_seen <<< 8) ||| (!wb_seen >>> 8);
            u := (!bb_seen <<< 8) ||| (!bb_seen >>> 8);
            w_bish := !wb_seen ||| ((!v <<< 1) &&& open_east) ||| ((!v >>> 1) &&& open_west);
            b_bish := !bb_seen ||| ((!u <<< 1) &&& open_east) ||| ((!u >>> 1) &&& open_west)
          done;
          if ne64 ((diagonal !w_bish &&& b_cone) ||| (diagonal !b_bish &&& w_cone)) 0L then begin
            raise_notrace (Return false)  (* a bishop meets a pawn's path *)
          end
        end;
        out.w_cone <- w_cone;
        out.b_cone <- b_cone;
        out.w_king <- !w_king;
        out.b_king <- !b_king;
        out.w_bish <- !w_bish;
        out.b_bish <- !b_bish;
        out.boxed <- 0L;
        true
      end
    end
  with Return v -> v

(* Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
   them: the reachable positions fall into three families by what the pair has done: A, neither has
   moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
   one does. With k pairs there are 3^k families, each started from the ones a step before it. *)
let c_max_pairs = 3

(* A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
   squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns. *)
type family = {
  mutable wp : int64;
  mutable bp : int64;
  mutable wall : int64;
  mutable w_king : int64;
  mutable b_king : int64;
  mutable w_take : int64;
  mutable b_take : int64;
  mutable w_bish : int64;
  mutable b_bish : int64;
  mutable w_cone : int64;
  mutable b_cone : int64;
  mutable w_fixed : int64;
  mutable b_fixed : int64;
}
let new_family () : family = {
  wp = 0L; bp = 0L; wall = 0L; w_king = 0L; b_king = 0L; w_take = 0L; b_take = 0L; w_bish = 0L; b_bish = 0L;
  w_cone = 0L; b_cone = 0L; w_fixed = 0L; b_fixed = 0L
}

(* lock_level on a family, in place. *)
let family_level (c : census) (g : family) (frozen : int64) : bool =
  let exception Return of bool in
  try
    let wp = g.wp in
    let bp = g.bp in
    let wk = c.wk in
    let bk = c.bk in
    let wall = g.wall ||| frozen in
    let white_frozen = eq64 frozen wk in
    let black_frozen = eq64 frozen bk in
    let near_white = if white_frozen then zone wk else 0L in
    let near_black = if black_frozen then zone bk else 0L in
    if pawns_break (fill_north wp (lnot64 ((bp &&& lnot64 g.w_take) ||| wall))) (fill_south bp (lnot64 ((wp &&& lnot64 g.b_take) ||| wall))) then begin
      false
    end else begin
      let w_fixed = ref wp in
      let b_fixed = ref bp in
      let w_king = ref g.w_king in
      let b_king = ref g.b_king in
      let w_take = ref g.w_take in
      let b_take = ref g.b_take in
      let w_wall = ref all in
      let b_wall = ref all in
      let changed = ref true in
      let go2 = ref true in
      while !go2 && !changed do
        let w_wall_before = !w_wall in
        let b_wall_before = !b_wall in
        w_wall := (wp &&& lnot64 !b_take) ||| wall;
        b_wall := (bp &&& lnot64 !w_take) ||| wall;
        let wf = !w_fixed &&& !w_wall &&& south (!b_wall ||| !w_fixed) in
        let bf = !b_fixed &&& !b_wall &&& north (!w_wall ||| !b_fixed) in
        if eq64 !w_wall w_wall_before && eq64 !b_wall b_wall_before && eq64 wf !w_fixed && eq64 bf !b_fixed then begin
          go2 := false
        end else begin
          let w = ref !w_king in
          let b = ref !b_king in
          let w_open = lnot64 (wf ||| sideways (south bf) ||| near_black) in
          let b_open = lnot64 (bf ||| sideways (north wf) ||| near_white) in
          (* both kings' reaches in one loop, two steps a round: a processor works on the two at once *)
          let w_east = w_open &&& lnot64 file_a in
          let w_west = w_open &&& lnot64 file_h in
          let b_east = b_open &&& lnot64 file_a in
          let b_west = b_open &&& lnot64 file_h in
          let w_seen = ref 0L in
          let b_seen = ref 0L in
          while ne64 ((!w ^^^ !w_seen) ||| (!b ^^^ !b_seen)) 0L do
            let v = ref (!w ||| (!w <<< 8) ||| (!w >>> 8)) in
            let u = ref (!b ||| (!b <<< 8) ||| (!b >>> 8)) in
            w_seen := !w ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
            b_seen := !b ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west);
            v := !w_seen ||| (!w_seen <<< 8) ||| (!w_seen >>> 8);
            u := !b_seen ||| (!b_seen <<< 8) ||| (!b_seen >>> 8);
            w := !w_seen ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
            b := !b_seen ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west)
          done;
          if (white_frozen && ne64 !w wk) || (black_frozen && ne64 !b bk) then begin
            raise_notrace (Return false)
          end;
          let bt = takes_south (!b_take ||| !b) !b_wall in
          let wt = takes_north (!w_take ||| !w) !w_wall in
          changed := ne64 wf !w_fixed || ne64 bf !b_fixed || ne64 !w !w_king || ne64 !b !b_king || ne64 bt !b_take || ne64 wt !w_take;
          w_fixed := wf;
          b_fixed := bf;
          w_king := !w;
          b_king := !b;
          w_take := wt;
          b_take := bt
        end
      done;
      let w_cone = fill_north wp (lnot64 !b_wall) in
      let b_cone = fill_south bp (lnot64 !w_wall) in
      let w_bish = ref g.w_bish in
      let b_bish = ref g.b_bish in
      if pawns_break w_cone b_cone then begin
        false
      end else begin
        if ne64 (!w_bish ||| !b_bish) 0L then begin
          let open_ = lnot64 (!w_fixed ||| !b_fixed) in
          (* and both sides' bishops *)
          let open_east = open_ &&& lnot64 file_a in
          let open_west = open_ &&& lnot64 file_h in
          let wb_seen = ref 0L in
          let bb_seen = ref 0L in
          while ne64 ((!w_bish ^^^ !wb_seen) ||| (!b_bish ^^^ !bb_seen)) 0L do
            let v = ref ((!w_bish <<< 8) ||| (!w_bish >>> 8)) in
            let u = ref ((!b_bish <<< 8) ||| (!b_bish >>> 8)) in
            wb_seen := !w_bish ||| ((!v <<< 1) &&& open_east) ||| ((!v >>> 1) &&& open_west);
            bb_seen := !b_bish ||| ((!u <<< 1) &&& open_east) ||| ((!u >>> 1) &&& open_west);
            v := (!wb_seen <<< 8) ||| (!wb_seen >>> 8);
            u := (!bb_seen <<< 8) ||| (!bb_seen >>> 8);
            w_bish := !wb_seen ||| ((!v <<< 1) &&& open_east) ||| ((!v >>> 1) &&& open_west);
            b_bish := !bb_seen ||| ((!u <<< 1) &&& open_east) ||| ((!u >>> 1) &&& open_west)
          done;
          if ne64 ((diagonal !w_bish &&& b_cone) ||| (diagonal !b_bish &&& w_cone)) 0L then begin
            raise_notrace (Return false)
          end
        end;
        g.w_king <- !w_king;
        g.b_king <- !b_king;
        g.w_take <- !w_take;
        g.b_take <- !b_take;
        g.w_bish <- !w_bish;
        g.b_bish <- !b_bish;
        g.w_cone <- w_cone;
        g.b_cone <- b_cone;
        g.w_fixed <- !w_fixed;
        g.b_fixed <- !b_fixed;
        true
      end
    end
  with Return v -> v

(* A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
   that have not moved; they must be fixed. *)
let family_proves (c : census) (g : family) (frozen : int64) (held : int64) (ask : int) : int =
  if not (family_level c g frozen) then begin
    0
  end else begin
    if ne64 (held &&& lnot64 (g.w_fixed ||| g.b_fixed)) 0L then begin
      0
    end else begin
      let s = new_reach () in
      s.w_cone <- g.w_cone;
      s.b_cone <- g.b_cone;
      s.w_king <- g.w_king;
      s.b_king <- g.b_king;
      s.w_bish <- g.w_bish;
      s.b_bish <- g.b_bish;
      s.boxed <- 0L;
      ask land lnot (net_leaks_to c s ask)
    end
  end

(* The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end. *)
let power_of_3 = bytes_of [|
  1; 3; 9; 27
|]
let families_prove (c : census) (first : family) (gaps0 : int64) (k : int) (frozen : int64) (ask0 : int) : int =
  let gaps = ref gaps0 in
  let ask = ref ask0 in
  let exception Return of int in
  try
    let sets = words 162 in  (* of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches *)
    let gap = words 3 in
    for i = 0 to k - 1 do
      set gap i (bit (lsb !gaps));
      gaps := !gaps &&& (!gaps -% 1L)
    done;
    set sets 0 (first.w_king);
    set sets 1 (first.b_king);
    set sets 2 (first.w_take);
    set sets 3 (first.b_take);
    set sets 4 (first.w_bish);
    set sets 5 (first.b_bish);
    for f = 1 to byte power_of_3 k - 1 do
      if !ask = 0 then begin
        raise_notrace (Return 0)
      end;
      let g = new_family () in
      g.wp <- c.wp;
      g.bp <- c.bp;
      g.wall <- 0L;
      g.w_king <- 0L;
      g.b_king <- 0L;
      g.w_take <- 0L;
      g.b_take <- 0L;
      g.w_bish <- 0L;
      g.b_bish <- 0L;
      let held = ref 0L in
      let rest = ref f in
      for i = 0 to k - 1 do
        let state = !rest mod 3 in
        let pawn = if state = 1 then south (get gap i) else north (get gap i) in
        rest := !rest / 3;
        if state = 0 then begin
          g.wall <- g.wall ||| get gap i;
          held := !held ||| south (get gap i) ||| north (get gap i)
        end else begin
          if state = 1 then begin
            g.wp <- (g.wp &&& lnot64 pawn) ||| get gap i
          end else begin
            g.bp <- (g.bp &&& lnot64 pawn) ||| get gap i
          end;
          let from = 6 * (f - state * byte power_of_3 i) in
          g.w_king <- g.w_king ||| (get sets from &&& lnot64 (get gap i));
          g.b_king <- g.b_king ||| (get sets (from + 1) &&& lnot64 (get gap i));
          g.w_take <- g.w_take ||| get sets (from + 2);
          g.b_take <- g.b_take ||| get sets (from + 3);
          g.w_bish <- g.w_bish ||| (get sets (from + 4) &&& lnot64 (get gap i));
          g.b_bish <- g.b_bish ||| (get sets (from + 5) &&& lnot64 (get gap i))
        end
      done;
      ask := family_proves c g frozen !held !ask;
      set sets (6 * f) (g.w_king);
      set sets (6 * f + 1) (g.b_king);
      set sets (6 * f + 2) (g.w_take);
      set sets (6 * f + 3) (g.b_take);
      set sets (6 * f + 4) (g.w_bish);
      set sets (6 * f + 5) (g.b_bish)
    done;
    !ask
  with Return v -> v

(* A level with open pairs: the families first, then the level itself for the sides family A did not leak
   to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven. *)
let pairs_level (c : census) (gaps : int64) (k : int) (frozen : int64) (ask : int) : int =
  let exception Return of int in
  try
    let rest = ref ask in
    let proven = ref 0 in
    let s = new_reach () in
    if k <= c_max_pairs then begin
      let g = new_family () in
      g.wp <- c.wp;
      g.bp <- c.bp;
      g.wall <- gaps;
      g.w_king <- c.wk;
      g.b_king <- c.bk;
      g.w_take <- c.wk;
      g.b_take <- c.bk;
      g.w_bish <- c.wb;
      g.b_bish <- c.bb;
      if not (family_level c g frozen) then begin
        raise_notrace (Return 0)
      end;
      s.w_cone <- g.w_cone;
      s.b_cone <- g.b_cone;
      s.w_king <- g.w_king;
      s.b_king <- g.b_king;
      s.w_bish <- g.w_bish;
      s.b_bish <- g.b_bish;
      s.boxed <- 0L;
      if eq64 ((south gaps ||| north gaps) &&& lnot64 (g.w_fixed ||| g.b_fixed)) 0L then begin
        rest := ask land lnot (net_leaks_to c s ask);
        if !rest <> 0 then begin
          proven := families_prove c g gaps k frozen !rest
        end
      end;
      rest := !rest land lnot !proven
    end;
    if !rest <> 0 && lock_level c frozen s then begin
      proven := !proven lor (!rest land lnot (net_leaks_to c s !rest))
    end;
    !proven
  with Return v -> v

(* Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
   another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
   it only stands in the way. *)
type boxes = {
  mutable wx : int64;
  mutable bx : int64;
  mutable w_steps : int64;
  mutable b_steps : int64;
  mutable wk_holds : bool;
  mutable bk_holds : bool;
}
let new_boxes () : boxes = {
  wx = 0L; bx = 0L; w_steps = 0L; b_steps = 0L; wk_holds = false; bk_holds = false
}

(* The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's. *)
let boxed_steps (knights0 : int64) (rooks : int64) (queens : int64) (own : int64) : int64 =
  let knights = ref knights0 in
  let straight = rooks ||| queens in
  let steps = ref (sideways straight ||| north straight ||| south straight ||| diagonal queens) in
  if ne64 (!steps &&& lnot64 own) 0L then begin
    0L
  end else begin
    while ne64 !knights 0L do
      steps := !steps ||| get knight_from (lsb !knights);
      knights := !knights &&& (!knights -% 1L)
    done;
    if ne64 (!steps &&& lnot64 own) 0L then 0L else !steps
  end

(* Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
   and out of the enemy king's and bishops' reach. *)
let still_bishops (b : int64) (held : int64) (enemy_reach : int64) : int64 =
  let still = ref (b &&& lnot64 enemy_reach) in
  let last = ref 0L in
  while ne64 !still !last do
    let m = ref !still in
    last := !still;
    while ne64 !m 0L do
      let one = bit (lsb !m) in
      m := !m &&& (!m -% 1L);
      if ne64 (diagonal one &&& lnot64 (held ||| !last)) 0L then begin
        still := !still &&& lnot64 one
      end
    done
  done;
  !still

(* One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed. *)
let boxed_level (c : census) (x : boxes) (frozen : int64) (out : reach) : bool =
  let wp = c.wp in
  let bp = c.bp in
  let wk = c.wk in
  let bk = c.bk in
  let wx = x.wx in
  let bx = x.bx in
  let white_frozen = eq64 frozen wk in
  let black_frozen = eq64 frozen bk in
  let near_white = if white_frozen then zone wk else 0L in
  let near_black = if black_frozen then zone bk else 0L in
  let w_cone = ref wp in
  let b_cone = ref bp in
  let w_fixed = ref wp in
  let b_fixed = ref bp in
  let w_king = ref wk in
  let b_king = ref bk in
  let w_bish = ref c.wb in
  let b_bish = ref c.bb in
  let w_take = ref wk in
  let b_take = ref bk in
  let changed = ref true in
  while !changed do
    let w_boxed = wx &&& lnot64 (!b_king ||| !b_bish) in
    let b_boxed = bx &&& lnot64 (!w_king ||| !w_bish) in
    let walls = frozen ||| w_boxed ||| b_boxed in
    let w_wall = (wp &&& lnot64 !b_take) ||| walls in
    let b_wall = (bp &&& lnot64 !w_take) ||| walls in
    let wf = !w_fixed &&& w_wall &&& south (b_wall ||| !w_fixed) in
    let bf = !b_fixed &&& b_wall &&& north (w_wall ||| !b_fixed) in
    let wc = fill_north !w_cone (lnot64 b_wall) in
    let bc = fill_south !b_cone (lnot64 w_wall) in
    let w_still = still_bishops c.wb (wf ||| w_boxed) (!b_king ||| !b_bish) in
    let b_still = still_bishops c.bb (bf ||| b_boxed) (!w_king ||| !w_bish) in
    let w = ref !w_king in
    let b = ref !b_king in
    let wb = ref !w_bish in
    let bb = ref !b_bish in
    let open_ = lnot64 (wf ||| bf) in
    let w_open = lnot64 (wf ||| sideways (south bf) ||| near_black ||| w_boxed ||| w_still) in
    let b_open = lnot64 (bf ||| sideways (north wf) ||| near_white ||| b_boxed ||| b_still) in
    (* both kings' reaches in one loop, two steps a round: a processor works on the two at once *)
    let w_east = w_open &&& lnot64 file_a in
    let w_west = w_open &&& lnot64 file_h in
    let b_east = b_open &&& lnot64 file_a in
    let b_west = b_open &&& lnot64 file_h in
    let w_seen = ref 0L in
    let b_seen = ref 0L in
    while ne64 ((!w ^^^ !w_seen) ||| (!b ^^^ !b_seen)) 0L do
      let v = ref (!w ||| (!w <<< 8) ||| (!w >>> 8)) in
      let u = ref (!b ||| (!b <<< 8) ||| (!b >>> 8)) in
      w_seen := !w ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
      b_seen := !b ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west);
      v := !w_seen ||| (!w_seen <<< 8) ||| (!w_seen >>> 8);
      u := !b_seen ||| (!b_seen <<< 8) ||| (!b_seen >>> 8);
      w := !w_seen ||| (!v &&& w_open) ||| ((!v <<< 1) &&& w_east) ||| ((!v >>> 1) &&& w_west);
      b := !b_seen ||| (!u &&& b_open) ||| ((!u <<< 1) &&& b_east) ||| ((!u >>> 1) &&& b_west)
    done;
    (* and both sides' bishops *)
    let open_east = open_ &&& lnot64 file_a in
    let open_west = open_ &&& lnot64 file_h in
    let wb_seen = ref 0L in
    let bb_seen = ref 0L in
    while ne64 ((!wb ^^^ !wb_seen) ||| (!bb ^^^ !bb_seen)) 0L do
      let v = ref ((!wb <<< 8) ||| (!wb >>> 8)) in
      let u = ref ((!bb <<< 8) ||| (!bb >>> 8)) in
      wb_seen := !wb ||| ((!v <<< 1) &&& open_east) ||| ((!v >>> 1) &&& open_west);
      bb_seen := !bb ||| ((!u <<< 1) &&& open_east) ||| ((!u >>> 1) &&& open_west);
      v := (!wb_seen <<< 8) ||| (!wb_seen >>> 8);
      u := (!bb_seen <<< 8) ||| (!bb_seen >>> 8);
      wb := !wb_seen ||| ((!v <<< 1) &&& open_east) ||| ((!v >>> 1) &&& open_west);
      bb := !bb_seen ||| ((!u <<< 1) &&& open_east) ||| ((!u >>> 1) &&& open_west)
    done;
    let bt = takes_south (!b_take ||| !b) b_wall in
    let wt = takes_north (!w_take ||| !w) w_wall in
    changed := ne64 wc !w_cone || ne64 bc !b_cone || ne64 wf !w_fixed || ne64 bf !b_fixed || ne64 !w !w_king || ne64 !b !b_king || ne64 !wb !w_bish || ne64 !bb !b_bish || ne64 bt !b_take || ne64 wt !w_take;
    w_cone := wc;
    b_cone := bc;
    w_fixed := wf;
    b_fixed := bf;
    w_king := !w;
    b_king := !b;
    w_bish := !wb;
    b_bish := !bb;
    w_take := wt;
    b_take := bt
  done;
  let w_last = wx &&& lnot64 (!b_king ||| !b_bish) in
  let b_last = bx &&& lnot64 (!w_king ||| !w_bish) in
  if pawns_break !w_cone !b_cone then begin
    false
  end else begin
    if ne64 ((north (sideways !w_cone) &&& bx) ||| (south (sideways !b_cone) &&& wx)) 0L then begin
      false  (* a pawn can take one *)
    end else begin
      if (white_frozen && ne64 !w_king wk) || (black_frozen && ne64 !b_king bk) then begin
        false
      end else begin
        if ne64 ((diagonal !w_bish &&& !b_cone) ||| (diagonal !b_bish &&& !w_cone)) 0L then begin
          false
        end else begin
          (* does every step square stay held? *)
          let w_held = !w_fixed ||| w_last ||| still_bishops c.wb (!w_fixed ||| w_last) (!b_king ||| !b_bish) ||| (if white_frozen && x.wk_holds then wk else 0L) in
          let b_held = !b_fixed ||| b_last ||| still_bishops c.bb (!b_fixed ||| b_last) (!w_king ||| !w_bish) ||| (if black_frozen && x.bk_holds then bk else 0L) in
          if ne64 ((x.w_steps &&& lnot64 w_held) ||| (x.b_steps &&& lnot64 b_held)) 0L then begin
            false
          end else begin
            out.w_cone <- !w_cone;
            out.b_cone <- !b_cone;
            out.w_king <- !w_king;
            out.b_king <- !b_king;
            out.w_bish <- !w_bish;
            out.b_bish <- !b_bish;
            out.boxed <- wx ||| bx;
            true
          end
        end
      end
    end
  end

(* A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always. *)
let rook_or_queen_free (b : words) : bool =
  let w = get b (c_white lor c_rook) ||| get b (c_white lor c_queen) in
  let v = get b (c_black lor c_rook) ||| get b (c_black lor c_queen) in
  ne64 ((sideways w &&& lnot64 (get b c_white)) ||| (sideways v &&& lnot64 (get b c_black))) 0L

(* The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves. *)
let boxed_test (b : words) (side : int) (castling : int) (ask : int) : int =
  let wk = get b (c_white lor c_king) in
  let bk = get b (c_black lor c_king) in
  let none = 0L in
  let x = new_boxes () in
  x.wx <- get b (c_white lor c_knight) ||| get b (c_white lor c_rook) ||| get b (c_white lor c_queen);
  x.bx <- get b (c_black lor c_knight) ||| get b (c_black lor c_rook) ||| get b (c_black lor c_queen);
  (* A frozen king may hold a step only without a castling right left, and not where a castling leaves
     it beside its rook (the tests are not asked after a castling). *)
  x.wk_holds <- (castling land 3) = 0 && eq64 (get b (c_white lor c_rook) &&& (((wk &&& bit 6) >>> 1) ||| ((wk &&& bit 2) <<< 1))) 0L;
  x.bk_holds <- (castling land 12) = 0 && eq64 (get b (c_black lor c_rook) &&& (((bk &&& bit 62) >>> 1) ||| ((bk &&& bit 58) <<< 1))) 0L;
  x.w_steps <- boxed_steps (get b (c_white lor c_knight)) (get b (c_white lor c_rook)) (get b (c_white lor c_queen)) (get b c_white &&& lnot64 (if x.wk_holds then none else wk));
  if ne64 x.wx 0L && eq64 x.w_steps 0L then begin
    0
  end else begin
    x.b_steps <- boxed_steps (get b (c_black lor c_knight)) (get b (c_black lor c_rook)) (get b (c_black lor c_queen)) (get b c_black &&& lnot64 (if x.bk_holds then none else bk));
    if ne64 x.bx 0L && eq64 x.b_steps 0L then begin
      0
    end else begin
      let c = new_census () in
      take_census b side c;
      let held = c.wp ||| c.bp ||| sideways (north c.wp ||| south c.bp) in
      let open_ = ref ask in
      let s = new_reach () in
      let i_at = ref 0 in
      let go3 = ref true in
      while !go3 && !i_at < 3 do
        let i = !i_at in
        i_at := !i_at + 1;
        if !open_ = 0 then begin
          go3 := false
        end else begin
          let frozen = if i = 0 then 0L else if i = 1 then wk else bk in
          let own = if i = 1 then x.wx ||| c.wb else x.bx ||| c.bb in
          if not (ne64 frozen 0L && ne64 (get king_from (lsb frozen) &&& lnot64 (held ||| own)) 0L) then begin
            if boxed_level c x frozen s then begin
              open_ := net_leaks_to c s !open_
            end
          end
        end
      done;
      ask land lnot !open_
    end
  end

(* The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
   no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about. *)
let mater_stuck (b : words) (flagged : int) : bool =
  let mater = flagged lxor c_white in
  let white = flagged = c_white in
  let pawns = get b (flagged lor c_pawn) in
  let king = get b (flagged lor c_king) in
  let enemy_pawns = get b (mater lor c_pawn) in
  let enemy_king = get b (mater lor c_king) in
  let occ = pawns ||| king ||| enemy_pawns ||| enemy_king in
  let up = ahead pawns white in
  let enemy_up = ahead enemy_pawns (not white) in
  if ne64 (enemy_up &&& lnot64 occ) 0L && ne64 (up &&& lnot64 occ) 0L then begin
    false
  end else begin
    let hits = pawn_hits pawns white in
    let enemy_hits = pawn_hits enemy_pawns (not white) in
    if ne64 (hits &&& (enemy_pawns ||| enemy_king)) 0L then begin
      false  (* a capture is left *)
    end else begin
      let one = up &&& lnot64 occ in
      let two = ahead (one &&& (if white then rank_3 else rank_6)) white &&& lnot64 occ in
      let pushes = one ||| two in
      let near = get king_from (lsb enemy_king) in
      let steps = get king_from (lsb king) &&& lnot64 pawns &&& lnot64 enemy_hits &&& lnot64 near in
      let check = ne64 (king &&& enemy_hits) 0L in
      if check && eq64 steps 0L then begin
        false  (* mated now *)
      end else begin
        let stays = ne64 pushes 0L && not check in  (* a pawn moves instead: the king stays *)
        if eq64 steps 0L && not stays then begin
          true  (* stalemate now *)
        end else begin
          let covered = ref (if stays then get king_from (lsb king) else all) in  (* next to the king wherever it goes *)
          let m = ref steps in
          while ne64 !m 0L do
            covered := !covered &&& get king_from (lsb !m);
            m := !m &&& (!m -% 1L)
          done;
          if ne64 (enemy_up &&& lnot64 (pawns ||| enemy_pawns ||| enemy_king ||| (if eq64 steps 0L then king else 0L))) 0L then begin
            false  (* a pawn may be freed *)
          end else begin
            if ne64 (enemy_hits &&& pawns) 0L then begin
              false  (* or take one *)
            end else begin
              let blocked = pawns &&& ahead (up &&& occ) (not white) in  (* these pawns keep their attacks *)
              if ne64 (near &&& lnot64 (enemy_pawns ||| pawn_hits blocked white ||| !covered)) 0L then begin
                false
              end else begin
                if ne64 (pushes &&& (enemy_hits ||| near)) 0L then begin
                  false  (* a push opens a capture *)
                end else begin
                  eq64 (two &&& sideways enemy_pawns) 0L  (* no en passant *)
                end
              end
            end
          end
        end
      end
    end
  end

(* The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
   move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
   this one. *)
let forced_step (b : words) (side : int) (after : words) : bool =
  let them = side lxor c_white in
  let white = side = c_white in
  let king = get b (side lor c_king) in
  let own = get b (side lor c_pawn) in
  let enemies = get b (them lor c_pawn) in
  let checking = pawn_hits king white &&& enemies in
  let step = get king_from (lsb king) &&& lnot64 own &&& lnot64 (pawn_hits enemies (not white)) &&& lnot64 (get king_from (lsb (get b (them lor c_king)))) in
  if eq64 step 0L || several step || ne64 (pawn_hits checking (not white) &&& own) 0L then begin
    false
  end else begin
    for i = 0 to 16 - 1 do
      set after i (get b i)
    done;
    set after (side lor c_king) (step);
    set after side ((get b side &&& lnot64 king) ||| step);
    set after (them lor c_pawn) (enemies &&& lnot64 step);
    set after them (get b them &&& lnot64 step);
    true
  end

(* One level: of the sides in open, those it leaves open. *)
let[@inline] one_level (c : census) (gaps : int64) (frozen : int64) (open_ : int) : int =
  if ne64 gaps 0L then begin
    open_ land lnot (pairs_level c gaps (count gaps) frozen open_)
  end else begin
    let s = new_reach () in
    if not (lock_level c frozen s) then begin
      open_
    end else begin
      net_leaks_to c s open_
    end
  end

(* The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
   frozen at first, then White's, then Black's. *)
let simple_test (b : words) (side : int) (ask : int) : int =
  let c = new_census () in
  take_census b side c;
  let gaps = north c.wp &&& south c.bp &&& lnot64 (c.wp ||| c.bp) in
  let open_ = ref (one_level c gaps 0L ask) in
  if !open_ <> 0 then begin
    let held = c.wp ||| c.bp ||| sideways (north c.wp ||| south c.bp) in
    if eq64 (get king_from (lsb c.wk) &&& lnot64 held) 0L then begin
      open_ := one_level c gaps c.wk !open_
    end;
    if !open_ <> 0 && eq64 (get king_from (lsb c.bk) &&& lnot64 held) 0L then begin
      open_ := one_level c gaps c.bk !open_
    end;
    if (!open_ land ask_bit side) <> 0 && eq64 (c.wb ||| c.bb) 0L && mater_stuck b side then begin
      open_ := !open_ land lnot (ask_bit side)
    end
  end;
  ask land lnot !open_

(* The lock detector on bitboards with no en passant square: of the sides in ask, those it proves. *)
let lock_board (b : words) (side : int) (castling : int) (ask : int) : int =
  let exception Return of int in
  try
    let bishops = get b (c_white lor c_bishop) ||| get b (c_black lor c_bishop) in
    let simple = get b (c_white lor c_pawn) ||| get b (c_black lor c_pawn) ||| get b (c_white lor c_king) ||| get b (c_black lor c_king) ||| bishops in
    if ne64 (get b c_white ||| get b c_black) simple then begin
      if rook_or_queen_free b then 0 else boxed_test b side castling ask
    end else begin
      if eq64 bishops 0L && ne64 (pawn_hits (get b (side lor c_king)) (side = c_white) &&& get b ((side lxor c_white) lor c_pawn)) 0L then begin
        let after = words 16 in
        if forced_step b side after then begin
          raise_notrace (Return (simple_test after (side lxor c_white) ask))
        end
      end;
      simple_test b side ask
    end
  with Return v -> v

(* ==== 6. The stuck mater and the stalemated side, move by move ==== *)

(* With the side asked about to move and a mater of a king and pawns: does every legal move of that side
   leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
   mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
   whatever the mater plays, the side asked about (a king and pawns) is stalemated. *)

(* Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
   behind a double step just made (64: none). An en passant capture counts even where a pin along
   the rank forbids it, so ''none'' is always right. *)
let can_move (b : words) (mover : int) (en_passant : int) : bool =
  let exception Return of bool in
  try
    let other = mover lxor c_white in
    let white = mover = c_white in
    let pawns = ref (get b (mover lor c_pawn)) in
    let king = get b (mover lor c_king) in
    let occ = get b c_white ||| get b c_black in
    let k = lsb king in
    let steps = get king_from k &&& lnot64 (get b mover) in
    if ne64 steps 0L && ne64 (steps &&& lnot64 (attacks_of b other (occ &&& lnot64 king))) 0L then begin
      true
    end else begin
      if eq64 !pawns 0L then begin
        false
      end else begin
        let bishops = get b (other lor c_bishop) ||| get b (other lor c_queen) in
        let rooks = get b (other lor c_rook) ||| get b (other lor c_queen) in
        let checking = (pawn_hits king white &&& get b (other lor c_pawn)) ||| (get knight_from k &&& get b (other lor c_knight)) ||| sliders_on k occ bishops rooks in
        if several checking then begin
          false
        end else begin
          let evade = if eq64 checking 0L then all else squares_between k (lsb checking) ||| checking in
          let pinned = ref 0L in
          let snipers = ref (snipers_on k bishops rooks) in
          while ne64 !snipers 0L do
            let on_line = squares_between k (lsb !snipers) &&& occ in
            snipers := !snipers &&& (!snipers -% 1L);
            if ne64 on_line 0L && not (several on_line) then begin
              pinned := !pinned ||| (on_line &&& !pawns)
            end
          done;
          let passant = if en_passant < 64 then bit en_passant else 0L in
          while ne64 !pawns 0L do
            let from = lsb !pawns in
            let pawn = bit from in
            let one = ahead pawn white &&& lnot64 occ in
            let two = ahead (one &&& (if white then rank_3 else rank_6)) white &&& lnot64 occ in
            let hits = pawn_hits pawn white in
            let line = if ne64 (!pinned &&& pawn) 0L then line_through k from else all in
            let capture = hits &&& passant &&& line in
            pawns := !pawns &&& (!pawns -% 1L);
            if ne64 ((one ||| two ||| (hits &&& get b other)) &&& line &&& evade) 0L then begin
              raise_notrace (Return true)
            end;
            (* an en passant capture answers the check of the pawn it takes too *)
            if ne64 capture 0L && (eq64 checking 0L || ne64 ((ahead capture (not white) &&& checking) ||| (evade &&& capture)) 0L) then begin
              raise_notrace (Return true)
            end
          done;
          false
        end
      end
    end
  with Return v -> v

(* After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
   a legal move? With quiet, a move that gives check counts as one that leaves it a move. *)
let leaves_a_move (b : words) (side : int) (from : int) (to_ : int) (kind : int) (now : int) (two : bool) (en_passant : bool) (quiet : bool) : bool =
  let mater = side lxor c_white in
  let after = words 16 in
  let t = bit to_ in
  let taken = if en_passant then ahead t (mater = c_white) else t &&& get b mater in
  for i = 0 to 16 - 1 do
    set after i (get b i)
  done;
  set after (side lor kind) (get after (side lor kind) ^^^ bit from);
  set after side (get after side ^^^ (bit from ||| t));
  set after (mater lor c_pawn) (get after (mater lor c_pawn) &&& lnot64 taken);
  set after mater (get after mater &&& lnot64 taken);
  set after (side lor now) (get after (side lor now) ||| t);
  if can_move after mater (if two then (from + to_) lsr 1 else 64) then begin
    true
  end else begin
    quiet && ne64 (attacks_of after side (get after c_white ||| get after c_black) &&& get after (mater lor c_king)) 0L
  end

(* Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
   quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
   (false) with a castling right of side's, or where no single move can mend what is open. *)
let piece_kinds = bytes_of [|
  c_knight; c_bishop; c_rook; c_queen
|]
let every_move_sticks (b : words) (side : int) (castling : int) (en_passant : int) (quiet : bool) (none_is_right : bool) : bool =
  let exception Return of bool in
  try
    let mater = side lxor c_white in
    let white = side = c_white in
    let enemy_pawns = get b (mater lor c_pawn) in
    let enemy_king = get b (mater lor c_king) in
    let own = get b side in
    let king = get b (side lor c_king) in
    let occ = get b c_white ||| get b c_black in
    if ne64 (get b mater) (enemy_pawns ||| enemy_king) then begin
      false
    end else begin
      if (castling land (if white then 3 else 12)) <> 0 then begin
        false
      end else begin
        let enemy_hits = pawn_hits enemy_pawns (not white) in
        if not quiet && (several (ahead enemy_pawns (not white) &&& lnot64 occ) || several (enemy_hits &&& own)) then begin
          false
        end else begin
          let checking = pawn_hits king white &&& enemy_pawns in
          let check = ne64 checking 0L in
          let twice = several checking in
          let any = ref false in
          if twice && not quiet then begin
            false
          end else begin
            (* in check: the king's steps, and taking the checking pawn *)
            let allowed = if not check then all else if twice then 0L else checking in
            let k = lsb king in
            let targets = ref (get king_from k &&& lnot64 own &&& lnot64 enemy_hits &&& lnot64 (get king_from (lsb enemy_king))) in
            while ne64 !targets 0L do
              any := true;
              if leaves_a_move b side k (lsb !targets) c_king c_king false false quiet then begin
                raise_notrace (Return false)
              end;
              targets := !targets &&& (!targets -% 1L)
            done;
            for i = 0 to 4 - 1 do
              let kind = byte piece_kinds i in
              let pieces = ref (get b (side lor kind)) in
              while ne64 !pieces 0L do
                let from = lsb !pieces in
                pieces := !pieces &&& (!pieces -% 1L);
                targets := 0L;
                if kind = c_knight then begin
                  targets := get knight_from from
                end;
                if kind = c_bishop || kind = c_queen then begin
                  targets := !targets ||| bishop_from from occ
                end;
                if kind = c_rook || kind = c_queen then begin
                  targets := !targets ||| rook_from from occ
                end;
                targets := !targets &&& lnot64 own &&& allowed;
                while ne64 !targets 0L do
                  any := true;
                  if leaves_a_move b side from (lsb !targets) kind kind false false quiet then begin
                    raise_notrace (Return false)
                  end;
                  targets := !targets &&& (!targets -% 1L)
                done
              done
            done;
            let passant = ref (if en_passant = c_no_square then 0L else bit en_passant) in
            let pawns = ref (get b (side lor c_pawn)) in
            if check && (twice || eq64 (ahead !passant (not white) &&& checking) 0L) then begin
              passant := 0L
            end;
            while ne64 !pawns 0L do
              let from = lsb !pawns in
              let hits = pawn_hits (bit from) white in
              let one = if check then 0L else ahead (bit from) white &&& lnot64 occ in
              let two = ahead (one &&& (if white then rank_3 else rank_6)) white &&& lnot64 occ in
              pawns := !pawns &&& (!pawns -% 1L);
              targets := one ||| two ||| (hits &&& get b mater &&& allowed) ||| (hits &&& !passant);
              while ne64 !targets 0L do
                let to_ = lsb !targets in
                any := true;
                targets := !targets &&& (!targets -% 1L);
                if to_ < 8 || to_ > 55 then begin
                  for i = 0 to 4 - 1 do
                    if leaves_a_move b side from to_ c_pawn (byte piece_kinds i) false false quiet then begin
                      raise_notrace (Return false)
                    end
                  done
                end else if leaves_a_move b side from to_ c_pawn c_pawn (ne64 (two &&& bit to_) 0L) (ne64 (hits &&& !passant &&& bit to_) 0L) quiet then begin
                  raise_notrace (Return false)
                end
              done
            done;
            !any || (if quiet then none_is_right else not check)
          end
        end
      end
    end
  with Return v -> v

(* The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
   has none or more than one. *)
let only_move (b : words) (side : int) : int =
  let exception Return of int in
  try
    let other = side lxor c_white in
    let move = ref (-1) in
    let white = side = c_white in
    let pawns = ref (get b (side lor c_pawn)) in
    let king = get b (side lor c_king) in
    let occ = get b c_white ||| get b c_black in
    let k = lsb king in
    let steps = ref (get king_from k &&& lnot64 (get b side)) in
    if ne64 !steps 0L then begin
      steps := !steps &&& lnot64 (attacks_of b other (occ &&& lnot64 king))
    end;
    if several !steps then begin
      (-1)
    end else begin
      if ne64 !steps 0L then begin
        move := k lor ((lsb !steps) lsl 6)
      end;
      let bishops = get b (other lor c_bishop) ||| get b (other lor c_queen) in
      let rooks = get b (other lor c_rook) ||| get b (other lor c_queen) in
      let checking = (pawn_hits king white &&& get b (other lor c_pawn)) ||| (get knight_from k &&& get b (other lor c_knight)) ||| sliders_on k occ bishops rooks in
      if several checking then begin
        !move
      end else begin
        let evade = if eq64 checking 0L then all else squares_between k (lsb checking) ||| checking in
        let pinned = ref 0L in
        let snipers = ref (snipers_on k bishops rooks) in
        while ne64 !snipers 0L do
          let on_line = squares_between k (lsb !snipers) &&& occ in
          snipers := !snipers &&& (!snipers -% 1L);
          if ne64 on_line 0L && not (several on_line) then begin
            pinned := !pinned ||| (on_line &&& !pawns)
          end
        done;
        while ne64 !pawns 0L do
          let from = lsb !pawns in
          let pawn = bit from in
          let one = ahead pawn white &&& lnot64 occ in
          let two = ahead (one &&& (if white then rank_3 else rank_6)) white &&& lnot64 occ in
          let targets = ref ((one ||| two ||| (pawn_hits pawn white &&& get b other)) &&& evade) in
          pawns := !pawns &&& (!pawns -% 1L);
          if ne64 (!pinned &&& pawn) 0L then begin
            targets := !targets &&& line_through k from
          end;
          if not (eq64 !targets 0L) then begin
            if !move >= 0 || several !targets || ne64 (!targets &&& (rank_1 ||| rank_8)) 0L then begin
              raise_notrace (Return ((-1)))  (* a promotion is four moves *)
            end;
            move := from lor ((lsb !targets) lsl 6)
          end
        done;
        !move
      end
    end
  with Return v -> v

(* The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
   moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
   en passant right. *)
let stalemated_on (b : words) (side : int) (castling : int) (flagged : int) : bool =
  let mater = flagged lxor c_white in
  if ne64 (get b flagged) (get b (flagged lor c_pawn) ||| get b (flagged lor c_king)) then begin
    false
  end else begin
    if ne64 (get b (mater lor c_knight) ||| get b (mater lor c_rook) ||| get b (mater lor c_queen)) 0L then begin
      false
    end else begin
      if side = mater then begin
        every_move_sticks b mater castling c_no_square true false
      end else begin
        let move = only_move b flagged in
        if move < 0 then begin
          false
        end else begin
          let from = move land 63 in
          let to_ = move lsr 6 in
          let f = bit from in
          let t = bit to_ in
          let after = words 16 in
          for i = 0 to 16 - 1 do
            set after i (get b i)
          done;
          set after (mater lor c_pawn) (get after (mater lor c_pawn) &&& lnot64 t);
          set after (mater lor c_bishop) (get after (mater lor c_bishop) &&& lnot64 t);
          set after mater (get after mater &&& lnot64 t);
          set after (flagged lor (if ne64 (get b (flagged lor c_king) &&& f) 0L then c_king else c_pawn)) (get after (flagged lor (if ne64 (get b (flagged lor c_king) &&& f) 0L then c_king else c_pawn)) ^^^ (f ||| t));
          set after flagged (get after flagged ^^^ (f ||| t));
          let two = ne64 (get b (flagged lor c_pawn) &&& f) 0L && (to_ = from + 16 || from = to_ + 16) in
          every_move_sticks after mater castling (if two then (from + to_) lsr 1 else c_no_square) true true
        end
      end
    end
  end

(* ==== 7. The answers ==== *)

(* No game reaches a board without both kings, or with the two side by side. *)
let kings_stand (p : pieces) : bool =
  if eq64 p.white_king 0L || eq64 p.black_king 0L || several p.white_king || several p.black_king then begin
    false
  end else begin
    eq64 (zone p.white_king &&& p.black_king) 0L
  end

(* The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side. *)
let write_boards (p : pieces) (b : words) : unit =
  set b (c_white lor c_pawn) (p.white_pawns);
  set b (c_black lor c_pawn) (p.black_pawns);
  set b (c_white lor c_king) (p.white_king);
  set b (c_black lor c_king) (p.black_king);
  set b (c_white lor c_bishop) (p.white_bishops);
  set b (c_black lor c_bishop) (p.black_bishops);
  set b (c_white lor c_knight) (p.white_knights);
  set b (c_black lor c_knight) (p.black_knights);
  set b (c_white lor c_rook) (p.white_rooks);
  set b (c_black lor c_rook) (p.black_rooks);
  set b (c_white lor c_queen) (p.white_queens);
  set b (c_black lor c_queen) (p.black_queens);
  set b c_white (p.white_pawns ||| p.white_king ||| p.white_bishops ||| p.white_knights ||| p.white_rooks ||| p.white_queens);
  set b c_black (p.black_pawns ||| p.black_king ||| p.black_bishops ||| p.black_knights ||| p.black_rooks ||| p.black_queens);
  ()

(* Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
   stalemated flagged side. *)
let proven_sides (p : pieces) (ask : int) (locks : bool) (stalemates : bool) : int =
  if p.en_passant || not (kings_stand p) then begin
    0
  end else begin
    let b = words 16 in
    write_boards p b;
    let side = if p.white_to_move then c_white else c_black in
    let castling = (if p.white_castles then 3 else 0) lor (if p.black_castles then 12 else 0) in
    let proven = ref (if locks then lock_board b side castling ask else 0) in
    if stalemates then begin
      if (ask land lnot !proven land c_ask_white) <> 0 && stalemated_on b side castling c_white then begin
        proven := !proven lor c_ask_white
      end;
      if (ask land lnot !proven land c_ask_black) <> 0 && stalemated_on b side castling c_black then begin
        proven := !proven lor c_ask_black
      end
    end;
    !proven
  end

(* Can White (white = true) or Black never be mated, by the lock detector? *)
let cannot_be_mated (p : pieces) (white : bool) : bool =
  proven_sides p (if white then c_ask_white else c_ask_black) true true <> 0

(* Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). *)
let never_mated (p : pieces) : int =
  proven_sides p c_ask_both true true

(* Its two halves, for a program that asks them at different times: the lock, and the last rule, the
   stalemated flagged side. *)
let locked (p : pieces) (white : bool) : bool =
  proven_sides p (if white then c_ask_white else c_ask_black) true false <> 0

let stalemated_flagged (p : pieces) (white : bool) : bool =
  proven_sides p (if white then c_ask_white else c_ask_black) false true <> 0

(* ==== 8. A FEN's pieces ==== *)

(* The first byte of the text's next field from i on: past what is left of this one, and the spaces. *)
let next_field (text : Bytes.t) (n : int) (i0 : int) : int =
  let i = ref i0 in
  while !i < n && byte text !i <> 32 do
    i := !i + 1
  done;
  while !i < n && byte text !i = 32 do
    i := !i + 1
  done;
  !i

(* A letter of the castling field: does it name a right whose king and rook stand in place? *)
let right_stands (p : pieces) (c : int) (white : bool) : bool =
  let exception Return of bool in
  try
    let king = if white then p.white_king &&& rank_1 else p.black_king &&& rank_8 in
    let rooks = ref (if white then p.white_rooks &&& rank_1 else p.black_rooks &&& rank_8) in
    if eq64 king 0L then begin
      false
    end else begin
      let up = if white then c else c - 32 in
      let king_file = lsb king land 7 in
      while ne64 !rooks 0L do
        let file = lsb !rooks land 7 in
        rooks := !rooks &&& (!rooks -% 1L);
        if up = 75 && file > king_file then begin
          raise_notrace (Return true)
        end;
        if up = 81 && file < king_file then begin
          raise_notrace (Return true)
        end;
        if up <> 75 && up <> 81 && file = up - 65 && file <> king_file then begin
          raise_notrace (Return true)
        end
      done;
      false
    end
  with Return v -> v

(* For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
   11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one. *)
let fen_man = bytes_of [|
  11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11;
  11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 12; 28; 44; 60; 76; 92; 108;
  124; 11; 11; 11; 11; 11; 11; 11; 11; 11; 4; 11; 11; 11; 11; 11; 11; 11; 11; 2; 11; 11; 6; 11; 0; 10; 8; 11; 11;
  11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 5; 11; 11; 11; 11; 11; 11; 11; 11; 3; 11; 11; 7; 11; 1; 11; 9;
  11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11; 11
|]

(* The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins. *)
let read_board (p : pieces) (text : Bytes.t) (n : int) : int =
  let sets = words 13 in
  let i = ref 0 in
  let sq = ref 56 in
  let end_ = ref 64 in
  for k = 0 to 13 - 1 do
    set sets k (0L)
  done;
  let go4 = ref true in
  while !go4 && !i < n && byte text !i <> 32 do
    let c = byte text !i in
    i := !i + 1;
    if c = 47 then begin
      end_ := !end_ - 8;
      sq := !end_ - 8;
      if !end_ = 0 then begin
        go4 := false
      end
    end else begin
      let man = if c < 128 then byte fen_man c else 11 in
      if !sq < !end_ then begin
        set sets (man land 15) (get sets (man land 15) ||| bit !sq)
      end;
      sq := !sq + ((man lsr 4) + 1)
    end
  done;
  p.white_pawns <- get sets 0;
  p.black_pawns <- get sets 1;
  p.white_king <- get sets 2;
  p.black_king <- get sets 3;
  p.white_bishops <- get sets 4;
  p.black_bishops <- get sets 5;
  p.white_knights <- get sets 6;
  p.black_knights <- get sets 7;
  p.white_rooks <- get sets 8;
  p.black_rooks <- get sets 9;
  p.white_queens <- get sets 10;
  p.black_queens <- get sets 11;
  next_field text n !i

(* The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
   a pawn can capture onto it. *)
let read_fields (p : pieces) (text : Bytes.t) (n : int) (from : int) : unit =
  let white = from >= n || byte text from <> 98 in
  let i = ref (next_field text n from) in
  p.white_to_move <- white;
  while !i < n && byte text !i <> 32 do
    let c = byte text !i in
    i := !i + 1;
    if c >= 65 && c <= 90 && right_stands p c true then begin
      p.white_castles <- true
    end;
    if c >= 97 && c <= 122 && right_stands p c false then begin
      p.black_castles <- true
    end
  done;
  i := next_field text n !i;
  if !i + 1 >= n then begin
    ()
  end else begin
    let target_file = byte text !i - 97 in
    let target_rank = byte text (!i + 1) - 49 in
    if target_file < 0 || target_file > 7 || target_rank < 0 || target_rank > 7 then begin
      ()
    end else begin
      let target = bit (8 * target_rank + target_file) in
      p.en_passant <- ne64 (if white then sideways (south target) &&& p.white_pawns else sideways (north target) &&& p.black_pawns) 0L;
      ()
    end
  end

let read_pieces (p : pieces) (text : Bytes.t) (n : int) : unit =
  let from = read_board p text n in
  read_fields p text n from;
  ()

let from_fen fen =
  let p = new_pieces () in
  read_pieces p (Bytes.of_string fen) (String.length fen);
  p
