(* Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
   Bitboards, magic bitboards, moves made and taken back in place. An int64 is a set of squares, bit 0 = a1. *)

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
let[@inline] set_byte a i n = Bytes.unsafe_set a i (Char.unsafe_chr n)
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

(* ==== 1. Pieces, colours, squares ==== *)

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
let c_max_moves = 256

(* A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook. *)
let c_flag_castle = 1
let c_flag_en_passant = 2
let c_flag_double = 4
let c_flag_promotion = 8
let promotions = bytes_of [|
  c_queen; c_rook; c_bishop; c_knight
|]

(* ==== 2. Bitboards ==== *)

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

(* The tables, filled once by build_tables. *)
let knight_from = words 64
let king_from = words 64
let white_pawn_from = words 64
let black_pawn_from = words 64
let between = words 4096  (* [a << 6 | b]: the squares strictly between a and b on one line *)
let line_of = words 4096  (* the whole line through a and b *)
let rook_mask = words 64
let bishop_mask = words 64
let rook_shift = Array.make 64 0
let bishop_shift = Array.make 64 0
let rook_at = Array.make 64 0
let bishop_at = Array.make 64 0
let slider_from = words 107648  (* the magic bitboards' attack sets, rooks and bishops *)
let rook_open = words 64  (* on an empty board *)
let bishop_open = words 64
let tables_built = ref false

(* Magic numbers, found once by random search; building the tables checks every one of them. *)
let rook_magic_table = words_of [|
  0x1080004008801020L; 0x0840092002C03000L; 0x1900200010400900L; 0x0880100008000480L; 0x4200100420080200L;
  0x8100020100080400L; 0x0200040110886200L; 0x0200008040220411L; 0x0404800084400220L; 0x0000401000402000L;
  0x0086001081220440L; 0x0408800800100280L; 0x000A001201040820L; 0x8848800200840080L; 0x4001000100040200L;
  0x0442000102105084L; 0x9080010020804100L; 0x0040404000201009L; 0x0000808010002009L; 0x2200090021D00100L;
  0x0008008008040080L; 0x0004004002010040L; 0x0011040008015042L; 0x00000A0001768104L; 0x0000800080204009L;
  0x2010004140002001L; 0x9800200280100080L; 0x1000100080080080L; 0x0442000A00049020L; 0x2100040080020080L;
  0x0800120400900148L; 0x0010040A00128541L; 0x2800804000800030L; 0x1010002000400041L; 0x4000200011004100L;
  0x0610008410800800L; 0x0400802402800800L; 0xC100020080800400L; 0x0002000802000401L; 0x0182085882000401L;
  0x0220204000808000L; 0x2860100040024022L; 0x0001002004110040L; 0x99101042000A0020L; 0x0004080004008080L;
  0x0010040002008080L; 0x2012004881020004L; 0x8300842444820011L; 0x0088403882010200L; 0x0820400080210100L;
  0x0110910040A00300L; 0x0801100280080480L; 0x0242009008200600L; 0x1002000489500200L; 0x0040800200010080L;
  0x0091800041000080L; 0x0000209300488001L; 0x04C1002414824001L; 0x020020000B001041L; 0x7000100004200901L;
  0x8002002004100802L; 0x30010002084C0007L; 0x0888221800813004L; 0x4000002840840112L
|]
let bishop_magic = words_of [|
  0xA010041108003100L; 0x006082020A002900L; 0x6810010619200000L; 0x08281A0520000408L; 0x0001104001000400L;
  0x0018901008048400L; 0x00040A0210245280L; 0x000200210808A402L; 0x9140048410821200L; 0x0800091010820041L;
  0x20504804832202C0L; 0x0100091401081000L; 0x8021011140000012L; 0x0810020804450400L; 0x208B0542109008A2L;
  0x0080084A08040204L; 0x0040E2A80811244CL; 0x2505022008008108L; 0x0430220100420040L; 0x010A040420220040L;
  0x1105000290400000L; 0x0093001200822120L; 0x4000A62048043004L; 0x280120048A015004L; 0x006090002A020814L;
  0x44042000240800D0L; 0x01102800040A4400L; 0x1004080080220040L; 0x0001001011004024L; 0x0010044000805040L;
  0x0914041200820100L; 0x0004821012821480L; 0x0024040500C05021L; 0x0088611002080200L; 0x0116080A00040020L;
  0x4000020080080080L; 0x2450450140840040L; 0x0000880201484100L; 0x0222020404020092L; 0x8081110600002E00L;
  0x2842101105000801L; 0x1100809008001025L; 0x00020202221C0400L; 0x0422014022009020L; 0x0210046102100C00L;
  0xC004008082029102L; 0x00AA461801101200L; 0x0404080080201108L; 0x020542108C205002L; 0x0410544804100100L;
  0x0040910841100000L; 0x0400200042021100L; 0x00004204850400C0L; 0x0200100410A42102L; 0x1040020801210102L;
  0x0805040410420000L; 0x2884804130100200L; 0x800C262201242000L; 0x1058000194108800L; 0x0014221054420204L;
  0x0104000012A02200L; 0x0200881003300100L; 0x0140400202840100L; 0x0402020801010201L
|]
let[@inline] rook_from (sq : int) (occ : int64) : int64 =
  get slider_from (rook_at.(sq) + Int64.to_int (((occ &&& get rook_mask sq) *% (get rook_magic_table sq)) >>> rook_shift.(sq)))

let[@inline] bishop_from (sq : int) (occ : int64) : int64 =
  get slider_from (bishop_at.(sq) + Int64.to_int (((occ &&& get bishop_mask sq) *% (get bishop_magic sq)) >>> bishop_shift.(sq)))

let on_board (file : int) (rank : int) : bool =
  file >= 0 && file < 8 && rank >= 0 && rank < 8

(* The squares from sq on in one direction, up to and with the first one of occ. *)
let ray (sq : int) (df : int) (dr : int) (occ : int64) : int64 =
  let w = ref 0L in
  let f = ref ((sq land 7) + df) in
  let r = ref ((sq lsr 3) + dr) in
  let go1 = ref true in
  while !go1 && on_board !f !r do
    let b = bit (8 * !r + !f) in
    w := !w ||| b;
    if ne64 (occ &&& b) 0L then begin
      go1 := false
    end else begin
      f := !f + df;
      r := !r + dr
    end
  done;
  !w

let rook_rays (sq : int) (occ : int64) : int64 =
  ray sq 1 0 occ ||| ray sq ((-1)) 0 occ ||| ray sq 0 1 occ ||| ray sq 0 ((-1)) occ

let bishop_rays (sq : int) (occ : int64) : int64 =
  ray sq 1 1 occ ||| ray sq 1 ((-1)) occ ||| ray sq ((-1)) 1 occ ||| ray sq ((-1)) ((-1)) occ

(* The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on. *)
let fill_magic (sq : int) (rook : bool) (at_ : int) : int =
  let file_ends = rank_1 ||| rank_8 in
  let rank_ends = file_a ||| file_h in
  let edges = (file_ends &&& lnot64 (rank_1 <<< (sq land 56))) ||| (rank_ends &&& lnot64 (file_a <<< (sq land 7))) in
  let mask = (if rook then rook_rays sq 0L else bishop_rays sq 0L) &&& lnot64 edges in
  let magic = if rook then get rook_magic_table sq else get bishop_magic sq in
  let occ = ref 0L in
  let bits = count mask in
  let size = 1 lsl bits in
  for _i = 0 to size - 1 do
    let set_ = if rook then rook_rays sq !occ else bishop_rays sq !occ in
    let slot = at_ + Int64.to_int ((!occ *% magic) >>> (64 - bits)) in
    if ne64 (get slider_from slot) 0L && ne64 (get slider_from slot) set_ then begin
      failwith "a magic number is wrong"
    end;
    set slider_from slot (set_);
    occ := (!occ -% mask) &&& mask
  done;
  if rook then begin
    set rook_mask sq (mask);
    rook_shift.(sq) <- 64 - bits;
    rook_at.(sq) <- at_
  end else begin
    set bishop_mask sq (mask);
    bishop_shift.(sq) <- 64 - bits;
    bishop_at.(sq) <- at_
  end;
  at_ + size

let build_tables () : unit =
  if !tables_built then begin
    ()
  end else begin
    let at_ = ref 0 in
    for sq = 0 to 64 - 1 do
      let b = bit sq in
      let one = sideways b in
      let two = sideways2 b in
      set knight_from sq ((one <<< 16) ||| (one >>> 16) ||| (two <<< 8) ||| (two >>> 8));
      set king_from sq (zone b &&& lnot64 b);
      set white_pawn_from sq (sideways (b <<< 8));
      set black_pawn_from sq (sideways (b >>> 8))
    done;
    for sq = 0 to 64 - 1 do
      at_ := fill_magic sq true !at_
    done;
    for sq = 0 to 64 - 1 do
      at_ := fill_magic sq false !at_
    done;
    for sq = 0 to 64 - 1 do
      set rook_open sq (rook_from sq 0L);
      set bishop_open sq (bishop_from sq 0L)
    done;
    for a = 0 to 64 - 1 do
      for b = 0 to 64 - 1 do
        let ab = bit a ||| bit b in
        if ne64 (get rook_open a &&& bit b) 0L then begin
          set between ((a lsl 6) lor b) (rook_from a ab &&& rook_from b ab);
          set line_of ((a lsl 6) lor b) ((get rook_open a &&& get rook_open b) ||| ab)
        end;
        if ne64 (get bishop_open a &&& bit b) 0L then begin
          set between ((a lsl 6) lor b) (bishop_from a ab &&& bishop_from b ab);
          set line_of ((a lsl 6) lor b) ((get bishop_open a &&& get bishop_open b) ||| ab)
        end
      done
    done;
    tables_built := true;
    ()
  end

(* ==== 3. The position ==== *)

type position = {
  bb : words;  (* the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour *)
  mutable side : int;  (* the side to move *)
  mutable en_passant : int;  (* the en passant square, only while a legal capture onto it exists *)
  mutable halfmove : int;  (* plies since the last capture or pawn move *)
  mutable castling : int;  (* rights: 1 White's king side, 2 its queen side, 4 and 8 Black's *)
  board : Bytes.t;  (* the man on each square *)
  rights_at : Bytes.t;  (* the rights lost when a man leaves or lands on a square *)
  castling_rook : Bytes.t;  (* the square of each right's rook *)
}
let new_position () : position = {
  bb = words 16; side = 0; en_passant = 0; halfmove = 0; castling = 0; board = Bytes.make 64 '\000';
  rights_at = Bytes.make 64 '\000'; castling_rook = Bytes.make 4 '\000'
}

let[@inline] men (p : position) (man : int) : int64 =
  get p.bb man

let[@inline] occupied (p : position) : int64 =
  get p.bb c_white ||| get p.bb c_black

let[@inline] king_square (p : position) (colour : int) : int =
  lsb (get p.bb (colour lor c_king))

let copy_position (to_ : position) (from : position) : unit =
  to_.side <- from.side;
  to_.en_passant <- from.en_passant;
  to_.halfmove <- from.halfmove;
  to_.castling <- from.castling;
  for i = 0 to 16 - 1 do
    set to_.bb i (get from.bb i)
  done;
  for i = 0 to 64 - 1 do
    set_byte to_.board i (byte from.board i)
  done;
  for i = 0 to 64 - 1 do
    set_byte to_.rights_at i (byte from.rights_at i)
  done;
  for i = 0 to 4 - 1 do
    set_byte to_.castling_rook i (byte from.castling_rook i)
  done;
  ()

(* ==== 4. Attacks ==== *)

(* Does colour `by` attack sq, with the board occupied as occ? *)
let attacked_by (p : position) (sq : int) (by : int) (occ : int64) : bool =
  let pawn = if by = c_white then get black_pawn_from sq else get white_pawn_from sq in
  if ne64 (pawn &&& men p (by lor c_pawn)) 0L then begin
    true
  end else begin
    if ne64 (get knight_from sq &&& men p (by lor c_knight)) 0L then begin
      true
    end else begin
      if ne64 (get king_from sq &&& men p (by lor c_king)) 0L then begin
        true
      end else begin
        let queens = men p (by lor c_queen) in
        let rooks = men p (by lor c_rook) ||| queens in
        let bishops = men p (by lor c_bishop) ||| queens in
        if ne64 (get rook_open sq &&& rooks) 0L && ne64 (rook_from sq occ &&& rooks) 0L then begin
          true
        end else begin
          ne64 (get bishop_open sq &&& bishops) 0L && ne64 (bishop_from sq occ &&& bishops) 0L
        end
      end
    end
  end

(* Is the side to move in check? *)
let in_check (p : position) : bool =
  attacked_by p (king_square p p.side) (p.side lxor c_white) (occupied p)

(* Every square colour `by` attacks, or defends, with the board occupied as occ. *)
let attacks_of (bb : words) (by : int) (occ : int64) : int64 =
  let a = ref (pawn_hits (get bb (by lor c_pawn)) (by = c_white) ||| get king_from (lsb (get bb (by lor c_king)))) in
  let n = get bb (by lor c_knight) in
  if ne64 n 0L then begin
    let one = sideways n in
    let two = sideways2 n in
    a := !a ||| (one <<< 16) ||| (one >>> 16) ||| (two <<< 8) ||| (two >>> 8)
  end;
  let r = ref (get bb (by lor c_rook) ||| get bb (by lor c_queen)) in
  while ne64 !r 0L do
    a := !a ||| rook_from (lsb !r) occ;
    r := !r &&& (!r -% 1L)
  done;
  let b = ref (get bb (by lor c_bishop) ||| get bb (by lor c_queen)) in
  while ne64 !b 0L do
    a := !a ||| bishop_from (lsb !b) occ;
    b := !b &&& (!b -% 1L)
  done;
  !a

(* Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.) *)
let en_passant_legal (p : position) (from : int) (to_ : int) : bool =
  let us = p.side in
  let them = us lxor c_white in
  let king = king_square p us in
  let captured = bit (to_ lxor 8) in
  let occ = (occupied p &&& lnot64 (bit from) &&& lnot64 captured) ||| bit to_ in
  let pawn = if us = c_white then get white_pawn_from king else get black_pawn_from king in
  if ne64 (pawn &&& men p (them lor c_pawn) &&& lnot64 captured) 0L then begin
    false
  end else begin
    if ne64 (get knight_from king &&& men p (them lor c_knight)) 0L then begin
      false
    end else begin
      let queens = men p (them lor c_queen) in
      if ne64 (rook_from king occ &&& (men p (them lor c_rook) ||| queens)) 0L then begin
        false
      end else begin
        eq64 (bishop_from king occ &&& (men p (them lor c_bishop) ||| queens)) 0L
      end
    end
  end

(* Can a pawn of the side to move legally capture onto sq en passant? *)
let can_capture_en_passant (p : position) (sq : int) : bool =
  let exception Return of bool in
  try
    let w = ref ((if p.side = c_white then get black_pawn_from sq else get white_pawn_from sq) &&& men p (p.side lor c_pawn)) in
    while ne64 !w 0L do
      if en_passant_legal p (lsb !w) sq then begin
        raise_notrace (Return true)
      end;
      w := !w &&& (!w -% 1L)
    done;
    false
  with Return v -> v

(* ==== 5. Legal moves ==== *)

(* What the moves of a position have in common: the king to move, how many men check it (2: two or
   more), the squares that answer a check (all of them when there is none), and the pinned men. *)
type context = {
  mutable king : int;
  mutable checks : int;
  mutable evade : int64;
  mutable pinned : int64;
}
let new_context () : context = {
  king = 0; checks = 0; evade = 0L; pinned = 0L
}

let[@inline] look (p : position) (c : context) : unit =
  let us = p.side in
  let them = us lxor c_white in
  let king = king_square p us in
  let occ = occupied p in
  let queens = men p (them lor c_queen) in
  let rooks = men p (them lor c_rook) ||| queens in
  let bishops = men p (them lor c_bishop) ||| queens in
  let pawn = if us = c_white then get white_pawn_from king else get black_pawn_from king in
  let check = ref ((get knight_from king &&& men p (them lor c_knight)) ||| (pawn &&& men p (them lor c_pawn))) in
  let pinned = ref 0L in
  let snipers = ref ((get rook_open king &&& rooks) ||| (get bishop_open king &&& bishops)) in
  while ne64 !snipers 0L do  (* sliders on a line with the king: a check, or a pin when one man stands between *)
    let s = lsb !snipers in
    let on_line = get between ((king lsl 6) lor s) &&& occ in
    snipers := !snipers &&& (!snipers -% 1L);
    if eq64 on_line 0L then begin
      check := !check ||| bit s
    end else if not (several on_line) then begin
      pinned := !pinned ||| (on_line &&& men p us)
    end
  done;
  c.king <- king;
  c.pinned <- !pinned;
  c.checks <- if eq64 !check 0L then 0 else if several !check then 2 else 1;
  c.evade <- if eq64 !check 0L then all else if several !check then 0L else get between ((king lsl 6) lor lsb !check) ||| !check;
  ()

(* Is the way free for the king on `king` to castle with its rook on `rook`? *)
let castling_open (occ : int64) (king : int) (rook : int) : bool =
  let rank = king land 56 in
  let king_to = rank lor (if rook > king then 6 else 2) in
  let rook_to = rank lor (if rook > king then 5 else 3) in
  let way = get between ((king lsl 6) lor king_to) ||| get between ((rook lsl 6) lor rook_to) ||| bit king_to ||| bit rook_to in
  eq64 (way &&& occ &&& lnot64 (bit king) &&& lnot64 (bit rook)) 0L

(* And safe? attacks: what the other side attacks, the king off the board; it gives no check. *)
let castling_safe (p : position) (king : int) (rook : int) (attacks : int64) : bool =
  let them = p.side lxor c_white in
  let rank = king land 56 in
  let king_to = rank lor (if rook > king then 6 else 2) in
  let rook_to = rank lor (if rook > king then 5 else 3) in
  if ne64 ((get between ((king lsl 6) lor king_to) ||| bit king_to) &&& attacks) 0L then begin
    false
  end else begin
    (* the rook may have stood in a rook's way *)
    let after = (occupied p &&& lnot64 (bit king) &&& lnot64 (bit rook)) ||| bit king_to ||| bit rook_to in
    eq64 (rook_from king_to after &&& (men p (them lor c_rook) ||| men p (them lor c_queen))) 0L
  end

(* The legal targets of the king of the side to move: its steps and its castlings. *)
let king_targets (p : position) (c : context) : int64 =
  let us = p.side in
  let king = c.king in
  let occ = occupied p in
  let targets = ref (get king_from king &&& lnot64 (men p us)) in
  let castles = ref 0L in
  if p.castling <> 0 && c.checks = 0 then begin
    let first = if us = c_white then 0 else 2 in
    for i = first to first + 2 - 1 do
      if ((p.castling lsr i) land 1) <> 0 && castling_open occ king (byte p.castling_rook i) then begin
        castles := !castles ||| bit (byte p.castling_rook i)
      end
    done
  end;
  if eq64 (!targets ||| !castles) 0L then begin
    0L
  end else begin
    let attacks = attacks_of p.bb (us lxor c_white) (occ &&& lnot64 (bit king)) in
    targets := !targets &&& lnot64 attacks;
    while ne64 !castles 0L do
      let rook = lsb !castles in
      castles := !castles &&& (!castles -% 1L);
      if castling_safe p king rook attacks then begin
        targets := !targets ||| bit rook
      end
    done;
    !targets
  end

(* The legal targets of the man on from, a man of the side to move. *)
let[@inline] targets_of (p : position) (from : int) (c : context) : int64 =
  let kind = byte p.board from land 7 in
  let us = p.side in
  if kind = c_king then begin
    king_targets p c
  end else begin
    let allowed = ref c.evade in
    if ne64 (c.pinned &&& bit from) 0L then begin
      allowed := !allowed &&& get line_of ((c.king lsl 6) lor from)
    end;
    if kind = c_pawn then begin
      let white = us = c_white in
      let empty = lnot64 (occupied p) in
      let one = ahead (bit from) white &&& empty in
      let two = ahead (one &&& (if white then rank_3 else rank_6)) white &&& empty in
      let hits = if white then get white_pawn_from from else get black_pawn_from from in
      let targets = ref ((one ||| two ||| (hits &&& men p (us lxor c_white))) &&& !allowed) in
      if p.en_passant <> c_no_square && ne64 (hits &&& bit p.en_passant) 0L && en_passant_legal p from p.en_passant then begin
        targets := !targets ||| bit p.en_passant
      end;
      !targets
    end else begin
      allowed := !allowed &&& lnot64 (men p us);
      if kind = c_knight then begin
        get knight_from from &&& !allowed
      end else begin
        if kind = c_bishop then begin
          bishop_from from (occupied p) &&& !allowed
        end else begin
          if kind = c_rook then begin
            rook_from from (occupied p) &&& !allowed
          end else begin
            (rook_from from (occupied p) ||| bishop_from from (occupied p)) &&& !allowed
          end
        end
      end
    end
  end

(* The flags of the move from -> to of a man of this kind. *)
let[@inline] flags_of (p : position) (kind : int) (from : int) (to_ : int) : int =
  if kind = c_pawn then begin
    if to_ = p.en_passant then begin
      c_flag_en_passant
    end else begin
      if to_ = from + 16 || from = to_ + 16 then begin
        c_flag_double
      end else begin
        if to_ < 8 || to_ > 55 then c_flag_promotion else 0
      end
    end
  end else begin
    if kind = c_king && ne64 (men p p.side &&& bit to_) 0L then begin
      c_flag_castle
    end else begin
      0
    end
  end

(* The pawns of the side to move that no move is left to, pins and checks aside. *)
let[@inline] stuck_pawns (p : position) : int64 =
  if p.en_passant <> c_no_square then begin
    0L
  end else begin
    let empty = lnot64 (occupied p) in
    let enemies = men p (p.side lxor c_white) in
    let free = if p.side = c_white then (empty >>> 8) ||| sideways (enemies >>> 8) else (empty <<< 8) ||| sideways (enemies <<< 8) in
    men p (p.side lor c_pawn) &&& lnot64 free
  end

(* Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
   promotion once), and returns how many they are. *)
let write_moves (p : position) (out : int array) (at_ : int) : int =
  let c = new_context () in
  look p c;
  let n = ref at_ in
  let own = ref (men p p.side &&& lnot64 (stuck_pawns p)) in
  while ne64 !own 0L do
    let from = lsb !own in
    let kind = byte p.board from land 7 in
    let targets = ref (targets_of p from c) in
    own := !own &&& (!own -% 1L);
    while ne64 !targets 0L do
      let to_ = lsb !targets in
      targets := !targets &&& (!targets -% 1L);
      out.(!n) <- from lor (to_ lsl 6) lor ((flags_of p kind from to_) lsl 12);
      n := !n + 1
    done
  done;
  !n - at_

(* The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are. *)
let legal_moves (p : position) (out : int array) : int =
  write_moves p out 0

(* How many legal moves there are, each promotion counted. *)
let count_moves (p : position) : int =
  let c = new_context () in
  look p c;
  let n = ref 0 in
  let own = ref (men p p.side) in
  let pawns = men p (p.side lor c_pawn) &&& lnot64 c.pinned in
  if p.en_passant = c_no_square then begin  (* the pawns that are not pinned, all at once *)
    let white = p.side = c_white in
    let empty = lnot64 (occupied p) in
    let enemies = men p (p.side lxor c_white) in
    let last = if white then rank_8 else rank_1 in
    let one = ref (ahead pawns white &&& empty) in
    let two = ahead (!one &&& (if white then rank_3 else rank_6)) white &&& empty &&& c.evade in
    let up = ahead pawns white in
    let left = (up >>> 1) &&& lnot64 file_h &&& enemies &&& c.evade in
    let right = (up <<< 1) &&& lnot64 file_a &&& enemies &&& c.evade in
    one := !one &&& c.evade;
    n := count !one + count two + count left + count right;
    if ne64 ((!one ||| left ||| right) &&& last) 0L then begin
      n := !n + 3 * (count (!one &&& last) + count (left &&& last) + count (right &&& last))
    end;
    own := !own &&& lnot64 pawns
  end;
  while ne64 !own 0L do
    let from = lsb !own in
    let targets = targets_of p from c in
    own := !own &&& (!own -% 1L);
    n := !n + count targets;
    if (byte p.board from land 7) = c_pawn then begin
      n := !n + 3 * count (targets &&& (rank_1 ||| rank_8))
    end
  done;
  !n

(* How the side to move stands: PLAYING while it has a legal move. *)
let c_playing = 0
let c_stalemated = 1
let c_mated = 2
let standing (p : position) : int =
  let exception Return of int in
  try
    let c = new_context () in
    look p c;
    let us = p.side in
    let own = men p us in
    let occ = occupied p in
    if c.checks = 0 then begin  (* out of check, any move of a man that is not pinned will do: no attack map needed *)
      let free = lnot64 c.pinned in
      let pawns = men p (us lor c_pawn) &&& free in
      if ne64 (ahead pawns (us = c_white) &&& lnot64 occ) 0L then begin
        raise_notrace (Return c_playing)
      end;
      let w = ref (men p (us lor c_knight) &&& free) in
      while ne64 !w 0L do
        if ne64 (get knight_from (lsb !w) &&& lnot64 own) 0L then begin
          raise_notrace (Return c_playing)
        end;
        w := !w &&& (!w -% 1L)
      done;
      w := (men p (us lor c_bishop) ||| men p (us lor c_queen)) &&& free;
      while ne64 !w 0L do
        if ne64 (bishop_from (lsb !w) occ &&& lnot64 own) 0L then begin
          raise_notrace (Return c_playing)
        end;
        w := !w &&& (!w -% 1L)
      done;
      w := (men p (us lor c_rook) ||| men p (us lor c_queen)) &&& free;
      while ne64 !w 0L do
        if ne64 (rook_from (lsb !w) occ &&& lnot64 own) 0L then begin
          raise_notrace (Return c_playing)
        end;
        w := !w &&& (!w -% 1L)
      done
    end;
    if ne64 (king_targets p c) 0L then begin
      c_playing
    end else begin
      if c.checks = 2 && p.en_passant = c_no_square then begin
        c_mated
      end else begin
        let rest = ref (own &&& lnot64 (stuck_pawns p) &&& lnot64 (bit c.king)) in
        while ne64 !rest 0L do
          if ne64 (targets_of p (lsb !rest) c) 0L then begin
            raise_notrace (Return c_playing)
          end;
          rest := !rest &&& (!rest -% 1L)
        done;
        if c.checks > 0 then c_mated else c_stalemated
      end
    end
  with Return v -> v

(* ==== 6. Moves made and taken back ==== *)

(* Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
   unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35. *)
let[@inline] make (p : position) (move : int) (promotion : int) : int64 =
  let from = move land 63 in
  let to_ = (move lsr 6) land 63 in
  let flags = move lsr 12 in
  let us = p.side in
  let them = us lxor c_white in
  let man = byte p.board from in
  let captured = ref 0 in
  let castling = p.castling in
  let halfmove = p.halfmove in
  let en_passant = p.en_passant in
  let f = bit from in
  let t = bit to_ in
  if (flags land c_flag_castle) <> 0 then begin
    let rook = us lor c_rook in
    let rank = from land 56 in
    let king_to = rank lor (if to_ > from then 6 else 2) in
    let rook_to = rank lor (if to_ > from then 5 else 3) in
    set p.bb man (get p.bb man ^^^ f ^^^ bit king_to);
    set p.bb rook (get p.bb rook ^^^ t ^^^ bit rook_to);
    set p.bb us (get p.bb us ^^^ f ^^^ t ^^^ bit king_to ^^^ bit rook_to);
    set_byte p.board from (0);
    set_byte p.board to_ (0);
    set_byte p.board king_to (man);
    set_byte p.board rook_to (rook);
    p.halfmove <- halfmove + 1
  end else begin
    captured := byte p.board to_;
    if !captured <> 0 then begin
      set p.bb !captured (get p.bb !captured ^^^ t);
      set p.bb them (get p.bb them ^^^ t)
    end else if (flags land c_flag_en_passant) <> 0 then begin
      set p.bb (them lor c_pawn) (get p.bb (them lor c_pawn) ^^^ bit (to_ lxor 8));
      set p.bb them (get p.bb them ^^^ bit (to_ lxor 8));
      set_byte p.board (to_ lxor 8) (0)
    end;
    let now = if (flags land c_flag_promotion) <> 0 then us lor promotion else man in
    set p.bb man (get p.bb man ^^^ f);
    set p.bb now (get p.bb now ^^^ t);
    set p.bb us (get p.bb us ^^^ (f ||| t));
    set_byte p.board from (0);
    set_byte p.board to_ (now);
    p.halfmove <- if !captured <> 0 || (man land 7) = c_pawn then 0 else halfmove + 1
  end;
  if castling <> 0 then begin
    p.castling <- castling land lnot (byte p.rights_at from lor byte p.rights_at to_)
  end;
  p.side <- them;
  p.en_passant <- c_no_square;
  if (flags land c_flag_double) <> 0 && can_capture_en_passant p ((from + to_) lsr 1) then begin
    p.en_passant <- (from + to_) lsr 1
  end;
  Int64.of_int (move lor (man lsl 16) lor (!captured lsl 20) lor (castling lsl 24)) ||| ((Int64.of_int (en_passant + 1)) <<< 28) ||| ((Int64.of_int halfmove) <<< 35)

(* Takes back a move, from what make returned. *)
let[@inline] unmake (p : position) (undo : int64) : unit =
  let low = Int64.to_int (undo &&& 0x000000000FFFFFFFL) in
  let from = low land 63 in
  let to_ = (low lsr 6) land 63 in
  let flags = (low lsr 12) land 15 in
  let man = (low lsr 16) land 15 in
  let captured = (low lsr 20) land 15 in
  let them = p.side in
  let us = them lxor c_white in
  let f = bit from in
  let t = bit to_ in
  if (flags land c_flag_castle) <> 0 then begin
    let rook = us lor c_rook in
    let rank = from land 56 in
    let king_to = rank lor (if to_ > from then 6 else 2) in
    let rook_to = rank lor (if to_ > from then 5 else 3) in
    set p.bb man (get p.bb man ^^^ f ^^^ bit king_to);
    set p.bb rook (get p.bb rook ^^^ t ^^^ bit rook_to);
    set p.bb us (get p.bb us ^^^ f ^^^ t ^^^ bit king_to ^^^ bit rook_to);
    set_byte p.board king_to (0);
    set_byte p.board rook_to (0);
    set_byte p.board from (man);
    set_byte p.board to_ (rook)
  end else begin
    set p.bb (byte p.board to_) (get p.bb (byte p.board to_) ^^^ t);
    set p.bb man (get p.bb man ^^^ f);
    set p.bb us (get p.bb us ^^^ (f ||| t));
    set_byte p.board from (man);
    set_byte p.board to_ (captured);
    if captured <> 0 then begin
      set p.bb captured (get p.bb captured ^^^ t);
      set p.bb them (get p.bb them ^^^ t)
    end else if (flags land c_flag_en_passant) <> 0 then begin
      set p.bb (them lor c_pawn) (get p.bb (them lor c_pawn) ^^^ bit (to_ lxor 8));
      set p.bb them (get p.bb them ^^^ bit (to_ lxor 8));
      set_byte p.board (to_ lxor 8) (them lor c_pawn)
    end
  end;
  p.side <- us;
  p.castling <- (low lsr 24) land 15;
  p.en_passant <- Int64.to_int ((undo >>> 28) &&& 0x7FL) - 1;
  p.halfmove <- Int64.to_int (undo >>> 35);
  ()

(* The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on. *)
let rec lines_of (p : position) (depth : int) (moves : int array) (at_ : int) : int64 =
  if depth = 1 then begin
    Int64.of_int (count_moves p)
  end else begin
    let n = write_moves p moves at_ in
    let lines = ref 0L in
    for i = at_ to at_ + n - 1 do
      let choices = if ((moves.(i) lsr 12) land c_flag_promotion) <> 0 then 4 else 1 in
      for c = 0 to choices - 1 do
        let undo = make p moves.(i) (byte promotions c) in
        lines := !lines +% lines_of p (depth - 1) moves (at_ + c_max_moves);
        unmake p undo
      done
    done;
    !lines
  end

let perft (p : position) (depth : int) : int64 =
  if depth <= 0 then begin
    1L
  end else begin
    let moves = Array.make (c_max_moves * depth) 0 in
    let lines = lines_of p depth moves 0 in
    ();
    lines
  end

(* ==== 7. The code of a position, and sets of positions ==== *)

(* The exact code of a position, four words: three bit planes of the kinds and one of the white men.
   The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
   and with Black to move the last word is turned over. Equal codes are equal positions. *)
let c_words = 4
let[@inline] write_code (p : position) (out : words) (at_ : int) : unit =
  let b = p.bb in
  let pawns = get b 1 ||| get b 9 in
  let kings = get b 2 ||| get b 10 in
  let queens = get b 3 ||| get b 11 in
  let knights = get b 4 ||| get b 12 in
  let rooks = get b 5 ||| get b 13 in
  let bishops = get b 6 ||| get b 14 in
  let middle = ref (kings ||| queens ||| bishops) in
  let last = ref (get b c_white) in
  if p.castling <> 0 then begin
    for i = 0 to 4 - 1 do
      if ((p.castling lsr i) land 1) <> 0 then begin
        middle := !middle ||| bit (byte p.castling_rook i)
      end
    done
  end;
  if p.en_passant <> c_no_square then begin
    last := !last ||| bit p.en_passant
  end;
  set out at_ (pawns ||| queens ||| rooks);
  set out (at_ + 1) (!middle);
  set out (at_ + 2) (knights ||| rooks ||| bishops);
  set out (at_ + 3) (if p.side = c_white then !last else lnot64 !last);
  ()

(* A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
   a new generation. A slot is generation << 16 | tag and the four words of the code. *)
let c_slot = 5
let c_first_bits = 8
type position_set = {
  mutable slots : words;  (* 1 << bits slots, with room for 1 << room *)
  mutable spare : words;  (* the table before the last growth, for the next one *)
  mutable bits : int;
  mutable room : int;
  mutable spare_room : int;
  mutable generation : int;
  mutable used : int;
}
let new_position_set () : position_set = {
  slots = Bytes.empty; spare = Bytes.empty; bits = 0; room = 0; spare_room = 0; generation = 0; used = 0
}

let set_start (s : position_set) : unit =
  s.bits <- c_first_bits;
  s.room <- c_first_bits;
  s.generation <- 1;
  s.used <- 0;
  s.spare_room <- 0;
  s.slots <- words (c_slot lsl c_first_bits);
  s.spare <- words c_slot;
  ()

let set_clear (s : position_set) : unit =
  while s.bits > c_first_bits && 40 * s.used < (7 lsl s.bits) do
    s.bits <- s.bits - 1  (* as large as the last search needed *)
  done;
  if s.generation > 2147483392 then begin
    s.generation <- 0;
    for i = 0 to (c_slot lsl s.room) - 1 do
      set s.slots i (0L)
    done;
    for i = 0 to (c_slot lsl s.spare_room) - 1 do
      set s.spare i (0L)
    done
  end;
  s.generation <- s.generation + 1;
  s.used <- 0;
  ()

(* Where in a table of 1 << bits slots the search for a code begins. *)
let[@inline] code_hash (a : int64) (b : int64) (c : int64) (d : int64) (bits : int) : int =
  let mixed = a ^^^ ((b <<< 16) ||| (b >>> 48)) ^^^ ((c <<< 32) ||| (c >>> 32)) ^^^ ((d <<< 48) ||| (d >>> 16)) in
  Int64.to_int ((mixed *% 0x9E3779B97F4A7C15L) >>> (64 - bits))

(* The slot of the code k[at..]: its own, or the free one where it goes. *)
let[@inline] set_find (s : position_set) (k : words) (at_ : int) : int =
  let a = get k at_ in
  let b = get k (at_ + 1) in
  let c = get k (at_ + 2) in
  let d = get k (at_ + 3) in
  let slot = ref (code_hash a b c d s.bits) in
  let last = (1 lsl s.bits) - 1 in
  let i = ref (c_slot * !slot) in
  while Int64.to_int ((get s.slots !i) >>> 16) = s.generation && (ne64 (get s.slots (!i + 1)) a || ne64 (get s.slots (!i + 2)) b || ne64 (get s.slots (!i + 3)) c || ne64 (get s.slots (!i + 4)) d) do
    slot := (!slot + 1) land last;
    i := c_slot * !slot
  done;
  !i

(* Twice the slots: the positions move into the other table, under a new generation. *)
let set_grow (s : position_set) : unit =
  let old = s.slots in
  let size = 1 lsl s.bits in
  let before = s.generation in
  let room = s.room in
  s.bits <- s.bits + 1;
  if s.spare_room < s.bits then begin
    ();
    s.spare <- words (c_slot lsl s.bits);
    s.spare_room <- s.bits
  end;
  s.slots <- s.spare;
  s.room <- s.spare_room;
  s.spare <- old;
  s.spare_room <- room;
  s.generation <- s.generation + 1;
  let i_at = ref 0 in
  while !i_at < c_slot * size do
    let i = !i_at in
    i_at := !i_at + 5;
    if not (Int64.to_int ((get old i) >>> 16) <> before) then begin
      let to_ = set_find s old (i + 1) in
      set s.slots to_ (((Int64.of_int s.generation) <<< 16) ||| (get old i &&& 0x000000000000FFFFL));
      for j = 1 to c_slot - 1 do
        set s.slots (to_ + j) (get old (i + j))
      done
    end
  done;
  ()

(* The tag of the code, or -1 when it is not in the set; then it is added with `tag`. *)
let[@inline] set_put (s : position_set) (k : words) (at_ : int) (tag : int) : int =
  let i = set_find s k at_ in
  if Int64.to_int ((get s.slots i) >>> 16) = s.generation then begin
    Int64.to_int (get s.slots i &&& 0x000000000000FFFFL)
  end else begin
    set s.slots i (((Int64.of_int s.generation) <<< 16) ||| Int64.of_int tag);
    for j = 0 to c_words - 1 do
      set s.slots (i + 1 + j) (get k (at_ + j))
    done;
    s.used <- s.used + 1;
    if 10 * s.used > (7 lsl s.bits) then begin
      set_grow s
    end;
    (-1)
  end

(* A new tag for a code of the set. *)
let[@inline] set_tag (s : position_set) (k : words) (at_ : int) (tag : int) : unit =
  let i = set_find s k at_ in
  set s.slots i (((Int64.of_int s.generation) <<< 16) ||| Int64.of_int tag);
  ()

(* ==== 8. The static tests: the sides that can never be mated ==== *)

(* The side asked about is the one that is to be proven unable to be mated (the flagged side); the
   other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
   these bits. *)
let c_ask_white = 1
let c_ask_black = 2
let[@inline] ask_bit (colour : int) : int =
  if colour = c_white then c_ask_white else c_ask_black

(* The material test: has the mater of `flagged` too little material to mate at all? *)
let material_test (p : position) (flagged : int) : bool =
  let mater = flagged lxor c_white in
  if ne64 (men p (mater lor c_rook) ||| men p (mater lor c_queen)) 0L then begin
    false
  end else begin
    let knights = men p (mater lor c_knight) in
    let bishops = men p (mater lor c_bishop) in
    if eq64 (knights ||| bishops) 0L then begin
      eq64 (men p (mater lor c_pawn)) 0L
    end else begin
      if ne64 (men p (c_white lor c_pawn) ||| men p (c_black lor c_pawn)) 0L then begin
        false
      end else begin
        let own_knights = men p (flagged lor c_knight) in
        let own_bishops = men p (flagged lor c_bishop) in
        if ne64 knights 0L then begin
          eq64 bishops 0L && not (several knights) && eq64 (own_knights ||| own_bishops ||| men p (flagged lor c_rook)) 0L
        end else begin
          let dark = ne64 (bishops &&& dark_squares) 0L in
          let light = ne64 (bishops &&& lnot64 dark_squares) 0L in
          if dark && light then begin
            false
          end else begin
            eq64 (own_knights ||| (own_bishops &&& (if dark then lnot64 dark_squares else dark_squares))) 0L
          end
        end
      end
    end
  end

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
}
let new_census () : census = {
  wp = 0L; bp = 0L; wk = 0L; bk = 0L; wb = 0L; bb = 0L; w_twin = 0L; b_twin = 0L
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

let[@inline] take_census (b : words) (c : census) : unit =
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

(* One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
   -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
   structure leaks whichever side is asked about, otherwise the sets the net reads. *)
let lock_level (c : census) (out : reach) : bool =
  let exception Return of bool in
  try
    let wp = c.wp in
    let bp = c.bp in
    if pawns_break (fill_north wp (lnot64 (bp &&& lnot64 c.wk))) (fill_south bp (lnot64 (wp &&& lnot64 c.bk))) then begin
      false
    end else begin
      let w_fixed = ref wp in
      let b_fixed = ref bp in
      let w_king = ref c.wk in
      let b_king = ref c.bk in
      let w_take = ref c.wk in
      let b_take = ref c.bk in
      let w_wall = ref all in
      let b_wall = ref all in
      let changed = ref true in
      let go2 = ref true in
      while !go2 && !changed do
        let w_wall_before = !w_wall in
        let b_wall_before = !b_wall in
        w_wall := wp &&& lnot64 !b_take;
        b_wall := bp &&& lnot64 !w_take;
        let wf = !w_fixed &&& !w_wall &&& south (!b_wall ||| !w_fixed) in
        let bf = !b_fixed &&& !b_wall &&& north (!w_wall ||| !b_fixed) in
        if eq64 !w_wall w_wall_before && eq64 !b_wall b_wall_before && eq64 wf !w_fixed && eq64 bf !b_fixed then begin
          go2 := false
        end else begin
          let w = ref !w_king in
          let b = ref !b_king in
          let w_open = lnot64 (wf ||| sideways (south bf)) in
          let b_open = lnot64 (bf ||| sideways (north wf)) in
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

(* Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
   bishops of one side on one colour. *)
let lock_census (c : census) (ask : int) : int =
  if ne64 (c.w_twin ||| c.b_twin) 0L then begin
    0
  end else begin
    let s = new_reach () in
    if not (lock_level c s) then begin
      0
    end else begin
      ask land lnot (net_leaks_to c s ask)
    end
  end

(* The lock detector on bitboards with no en passant square: of the sides in ask, those it proves. *)
let lock_board (b : words) (ask : int) : int =
  let pieces = get b (c_white lor c_knight) ||| get b (c_white lor c_rook) ||| get b (c_white lor c_queen) ||| get b (c_black lor c_knight) ||| get b (c_black lor c_rook) ||| get b (c_black lor c_queen) in
  if ne64 pieces 0L then begin
    0
  end else begin
    let c = new_census () in
    take_census b c;
    lock_census c ask
  end

let lock_test (p : position) (ask : int) : int =
  if p.en_passant <> c_no_square then 0 else lock_board p.bb ask

(* Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
   detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check. *)
let c_test_material = 1
let c_test_lock = 2
let c_test_both = 3

(* Of the sides in ask, those the static tests in `tests` prove. *)
let static_tests (p : position) (ask : int) (tests : int) : int =
  let proven = ref 0 in
  if (tests land c_test_material) <> 0 then begin
    if (ask land c_ask_white) <> 0 && material_test p c_white then begin
      proven := !proven lor c_ask_white
    end;
    if (ask land c_ask_black) <> 0 && material_test p c_black then begin
      proven := !proven lor c_ask_black
    end
  end;
  if (tests land c_test_lock) <> 0 && (ask land lnot !proven) <> 0 then begin
    proven := !proven lor lock_test p (ask land lnot !proven)
  end;
  !proven

(* Is the side to move in a pawn's check? *)
let[@inline] pawn_check (p : position) : bool =
  ne64 (pawn_hits (men p (p.side lor c_king)) (p.side = c_white) &&& men p ((p.side lxor c_white) lor c_pawn)) 0L

(* ==== 11. The searches ==== *)

(* The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
   to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
   met before, and where the static tests prove the side. *)
let c_domino_plies = 3
let c_domino_moves = 10

(* What a proof rests on, or why there is none. *)
let c_material = 0
let c_lock = 1
let c_domino = 2
let c_rules = 5
let c_mate = 6
let c_horizon = 7
let c_budget = 8
let c_nothing = 9
let reason_names = [|
  "material"; "lock"; "domino"; "stuck"; "deep"; "rules"; "mate"; "horizon"; "budget"; ""
|]

(* The memory of the searches; one is enough for any number of them, one after another. *)
type search = {
  position : position;
  code : words;  (* of the position a search stands at *)
  seen : position_set;
  mutable flagged : int;  (* one side: the search's budget left and why it failed *)
  mutable budget : int;
  mutable failure : int;
  budgets : int array;  (* both sides at once: the same for each, and the sides whose search failed *)
  failures : int array;
  mutable dead : int;
  mutable moves : int;  (* the moves played for the last answer *)
}
let new_search () : search = {
  position = new_position (); code = words 4; seen = new_position_set (); flagged = 0; budget = 0; failure = 0;
  budgets = Array.make 2 0; failures = Array.make 2 0; dead = 0; moves = 0
}

(* The static tests that a move can change, asked after it while no en passant square stands. *)
let[@inline] tests_after (p : position) (checked : bool) (kind : int) (to_ : int) (flags : int) : int =
  let capture = (byte p.board to_ <> 0 && (flags land c_flag_castle) = 0) || (flags land c_flag_en_passant) <> 0 in
  let tests = ref (if capture || (flags land c_flag_promotion) <> 0 then c_test_material else 0) in
  if capture || kind = c_pawn || p.en_passant <> c_no_square || checked then begin
    tests := !tests lor c_test_lock
  end;
  !tests

let fails (s : search) (why : int) : bool =
  s.failure <- why;
  false

let rec domino (s : search) (depth : int) (tests : int) : bool =
  let exception Return of bool in
  try
    let p = s.position in
    write_code p s.code 0;
    if set_put s.seen s.code 0 0 >= 0 then begin
      true  (* met before: looked at there *)
    end else begin
      if tests <> 0 && static_tests p (ask_bit s.flagged) tests <> 0 then begin
        true
      end else begin
        if depth = 0 then begin
          let stands = standing p in
          if stands = c_playing then begin
            fails s c_horizon
          end else begin
            if stands = c_mated && p.side = s.flagged then fails s c_mate else true
          end
        end else begin
          let c = new_context () in
          look p c;
          let checked = c.checks > 0 && pawn_check p in
          let any = ref false in
          let own = ref (men p p.side &&& lnot64 (stuck_pawns p)) in
          while ne64 !own 0L do
            let from = lsb !own in
            let kind = byte p.board from land 7 in
            let targets = ref (targets_of p from c) in
            own := !own &&& (!own -% 1L);
            if ne64 !targets 0L then begin
              any := true
            end;
            while ne64 !targets 0L do
              let to_ = lsb !targets in
              let flags = flags_of p kind from to_ in
              let choices = if (flags land c_flag_promotion) <> 0 then 4 else 1 in
              let next = tests_after p checked kind to_ flags in
              targets := !targets &&& (!targets -% 1L);
              for i = 0 to choices - 1 do
                if s.budget <= 0 then begin
                  raise_notrace (Return (fails s c_budget))
                end;
                s.budget <- s.budget - 1;
                let undo = make p (from lor (to_ lsl 6) lor (flags lsl 12)) (byte promotions i) in
                let ok = domino s (depth - 1) (if p.en_passant = c_no_square then next else 0) in
                unmake p undo;
                if not ok then begin
                  raise_notrace (Return false)
                end
              done
            done
          done;
          if not !any && p.side = s.flagged && c.checks > 0 then fails s c_mate else true
        end
      end
    end
  with Return v -> v

(* The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
   stands as before when it is done. *)
let run (s : search) (flagged : int) (plies : int) (budget : int) : bool =
  set_clear s.seen;
  s.flagged <- flagged;
  s.budget <- budget;
  s.failure <- c_nothing;
  domino s plies 0

(* Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
   keeps its own record of the positions met (two bits of one tag), and stops where its own search would. *)
let fail_both (s : search) (sides : int) (why : int) : unit =
  let m = sides land lnot s.dead in
  if (m land c_ask_white) <> 0 then begin
    s.failures.(0) <- why
  end;
  if (m land c_ask_black) <> 0 then begin
    s.failures.(1) <- why
  end;
  s.dead <- s.dead lor m;
  ()

(* One more move for the sides in live: those that can pay for it. *)
let[@inline] pay (s : search) (live : int) : int =
  let spent = ref 0 in
  for i = 0 to 2 - 1 do
    if not (((live lsr i) land 1) = 0) then begin
      if s.budgets.(i) <= 0 then begin
        spent := !spent lor (1 lsl i)
      end else begin
        s.budgets.(i) <- s.budgets.(i) - 1
      end
    end
  done;
  if !spent <> 0 then begin
    fail_both s !spent c_budget
  end;
  live land lnot !spent

let rec domino_both (s : search) (depth : int) (live0 : int) (tests : int) : unit =
  let live = ref live0 in
  let exception Return in
  try
    let p = s.position in
    write_code p s.code 0;
    let met = set_put s.seen s.code 0 !live in
    if met >= 0 then begin
      live := !live land lnot met;
      if !live = 0 then begin
        raise_notrace Return
      end;
      set_tag s.seen s.code 0 (met lor !live)
    end;
    if tests <> 0 then begin
      live := !live land lnot (static_tests p !live tests)
    end;
    if !live = 0 then begin
      ()
    end else begin
      let mated = ask_bit p.side in
      if depth = 0 then begin
        let stands = standing p in
        if stands = c_playing then begin
          fail_both s !live c_horizon
        end else if stands = c_mated then begin
          fail_both s (!live land mated) c_mate
        end;
        ()
      end else begin
        let c = new_context () in
        look p c;
        let checked = c.checks > 0 && pawn_check p in
        let any = ref false in
        let own = ref (men p p.side &&& lnot64 (stuck_pawns p)) in
        while ne64 !own 0L do
          let from = lsb !own in
          let kind = byte p.board from land 7 in
          let targets = ref (targets_of p from c) in
          own := !own &&& (!own -% 1L);
          if ne64 !targets 0L then begin
            any := true
          end;
          while ne64 !targets 0L do
            let to_ = lsb !targets in
            let flags = flags_of p kind from to_ in
            let choices = if (flags land c_flag_promotion) <> 0 then 4 else 1 in
            let next = tests_after p checked kind to_ flags in
            targets := !targets &&& (!targets -% 1L);
            for i = 0 to choices - 1 do
              live := pay s !live;
              if !live = 0 then begin
                raise_notrace Return
              end;
              let undo = make p (from lor (to_ lsl 6) lor (flags lsl 12)) (byte promotions i) in
              domino_both s (depth - 1) !live (if p.en_passant = c_no_square then next else 0);
              unmake p undo;
              live := !live land lnot s.dead;
              if !live = 0 then begin
                raise_notrace Return
              end
            done
          done
        done;
        if not !any && c.checks > 0 then begin
          fail_both s (!live land mated) c_mate
        end;
        ()
      end
    end
  with Return -> ()

(* Of the sides in ask, those the searches from p prove. *)
let run_both (s : search) (p : position) (ask : int) (plies : int) (budget : int) : int =
  copy_position s.position p;
  if ask = c_ask_white || ask = c_ask_black then begin
    let proven = run s (if ask = c_ask_white then c_white else c_black) plies budget in
    s.failures.(ask lsr 1) <- s.failure;
    if proven then ask else 0
  end else begin
    set_clear s.seen;
    s.budgets.(0) <- budget;
    s.budgets.(1) <- budget;
    s.failures.(0) <- c_nothing;
    s.failures.(1) <- c_nothing;
    s.dead <- 0;
    domino_both s plies ask 0;
    ask land lnot s.dead
  end

(* ==== 12. The ladder ==== *)

(* An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played. *)
type proof = {
  mutable proven : bool;
  mutable reason : int;
  mutable moves : int;
}
let new_proof () : proof = {
  proven = false; reason = 0; moves = 0
}

let answer (s : search) (proven : bool) (reason : int) : proof =
  let a = new_proof () in
  a.proven <- proven;
  a.reason <- reason;
  a.moves <- s.moves;
  a

(* Can White (white = true) or Black never be mated from p, whatever legal moves are played? *)
let cannot_be_mated (s : search) (p : position) (white : bool) : proof =
  let flagged = if white then c_white else c_black in
  s.moves <- 0;
  if material_test p flagged then begin
    answer s true c_material
  end else begin
    if lock_test p (ask_bit flagged) <> 0 then begin
      answer s true c_lock
    end else begin
      copy_position s.position p;
      let proven = run s flagged c_domino_plies c_domino_moves in
      s.moves <- c_domino_moves - s.budget;
      if proven then begin
        answer s true c_domino
      end else begin
        answer s false s.failure
      end
    end
  end

(* ==== 13. Reading a FEN ==== *)

(* Why a FEN is refused; 0: it is read. *)
let c_read = 0
let c_syntax = 1
let c_kings = 2
let c_pawn_rank = 3
let c_opponent_in_check = 4
let c_pawns = 5
let c_pieces = 6
let c_promoted = 7
let c_captures = 8
let c_checks = 9
let fen_errors = [|
  ""; "syntax"; "kings"; "pawnrank"; "oppcheck"; "pawns"; "pieces"; "promo"; "captures"; "checks"
|]

(* Puts a man (or 0) on a square and returns the one that was there. *)
let put (p : position) (sq : int) (man : int) : int =
  let before = byte p.board sq in
  if before <> 0 then begin
    set p.bb before (get p.bb before ^^^ bit sq);
    set p.bb (before land c_white) (get p.bb (before land c_white) ^^^ bit sq)
  end;
  if man <> 0 then begin
    set p.bb man (get p.bb man ||| bit sq);
    set p.bb (man land c_white) (get p.bb (man land c_white) ||| bit sq)
  end;
  set_byte p.board sq (man);
  before

(* Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
   pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
   side has lost men. *)
let[@inline] beyond (n : int) (start_ : int) : int =
  if n > start_ then n - start_ else 0

let material_problem (p : position) : int =
  let exception Return of int in
  try
    for i = 0 to 2 - 1 do
      let us = if i = 0 then c_white else c_black in
      let pawns = count (men p (us lor c_pawn)) in
      let bishops = men p (us lor c_bishop) in
      let extra = beyond (count (men p (us lor c_queen))) 1 + beyond (count (men p (us lor c_rook))) 2 + beyond (count (men p (us lor c_knight))) 2 + beyond (count (bishops &&& dark_squares)) 1 + beyond (count (bishops &&& lnot64 dark_squares)) 1 in
      if pawns > 8 then begin
        raise_notrace (Return c_pawns)
      end;
      if count (men p us) > 16 then begin
        raise_notrace (Return c_pieces)
      end;
      if extra > 8 - pawns then begin
        raise_notrace (Return c_promoted)
      end
    done;
    let fewest = Array.make 9 0 in  (* [j]: the fewest file changes for the pawns so far, from the first j starting files *)
    for i = 0 to 2 - 1 do
      let us = if i = 0 then c_white else c_black in
      let pawns = men p (us lor c_pawn) in
      let pawn_file = ref file_a in
      (* no two on one file: each may have stayed on its own *)
      if not (eq64 (north (fill_north pawns all) &&& pawns) 0L) then begin
        for j = 0 to 9 - 1 do
          fewest.(j) <- 0
        done;
        for file = 0 to 8 - 1 do
          let n = count (pawns &&& !pawn_file) in
          pawn_file := !pawn_file <<< 1;
          for _one = 0 to n - 1 do
            let left = ref fewest.(0) in
            fewest.(0) <- 99;
            for j = 1 to 9 - 1 do
              let away = if file > j - 1 then file - (j - 1) else j - 1 - file in
              let here = !left + away in
              left := fewest.(j);
              fewest.(j) <- if here < fewest.(j - 1) then here else fewest.(j - 1)
            done
          done
        done;
        if fewest.(8) > 16 - count (men p (us lxor c_white)) then begin
          raise_notrace (Return c_captures)
        end
      end
    done;
    c_read
  with Return v -> v

(* The men that check the king on `king`, of colour by. *)
let checkers (p : position) (king : int) (by : int) : int64 =
  let occ = occupied p in
  let queens = men p (by lor c_queen) in
  ((if by = c_white then get black_pawn_from king else get white_pawn_from king) &&& men p (by lor c_pawn)) ||| (get knight_from king &&& men p (by lor c_knight)) ||| (rook_from king occ &&& (men p (by lor c_rook) ||| queens)) ||| (bishop_from king occ &&& (men p (by lor c_bishop) ||| queens))

(* Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c? *)
let safe_with (p : position) (a : int) (man_a : int) (b : int) (man_b : int) (c : int) (man_c : int) : bool =
  let old_a = put p a man_a in
  let old_b = put p b man_b in
  let old_c = if c >= 0 then put p c man_c else 0 in
  let safe = not (in_check p) in
  if c >= 0 then begin
    ignore (put p c old_c)
  end;
  ignore (put p b old_b);
  ignore (put p a old_a);
  safe

(* Would a move of the man on s that filled the squares `filled` take every check of `checking` away? *)
let answers_all (king : int) (checking : int64) (s : int) (filled : int64) : bool =
  let exception Return of bool in
  try
    let rest = ref (checking &&& lnot64 (bit s)) in
    while ne64 !rest 0L do
      if eq64 (get between ((king lsl 6) lor lsb !rest) &&& filled) 0L then begin
        raise_notrace (Return false)
      end;
      rest := !rest &&& (!rest -% 1L)
    done;
    true
  with Return v -> v

(* Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
   back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
   the halfmove clock running. *)
let check_explained (p : position) (en_passant : int) (quiet : bool) : bool =
  let exception Return of bool in
  try
    let side = p.side in
    let mover = side lxor c_white in
    let king = king_square p side in
    let white = mover = c_white in
    let up = if white then 8 else (-8) in
    let first = if white then 0 else 7 in
    if en_passant <> c_no_square then begin
      safe_with p (en_passant - up) (mover lor c_pawn) (en_passant + up) 0 ((-1)) 0
    end else begin
      let checking = checkers p king mover in
      let all = ref (men p mover) in
      let empty = lnot64 (occupied p) in
      (* what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
         pawn that promoted: each only if one is missing *)
      let missing = count (men p side) < 16 in
      let passant = missing && count (men p (side lor c_pawn)) < 8 in
      let promoted = count (men p (mover lor c_pawn)) < 8 in
      let taken = if missing && not quiet then side lor c_knight else 0 in
      while ne64 !all 0L do
        let s = lsb !all in
        let man = byte p.board s in
        let kind = man land 7 in
        let file = s land 7 in
        let rank = if white then s lsr 3 else 7 - (s lsr 3) in
        let one = s - up in
        all := !all &&& (!all -% 1L);
        (* a pawn's advance or capture *)
        if not quiet && (if kind = c_pawn then rank >= 2 else promoted && kind <> c_king && rank = 7) then begin
          let free = ne64 (empty &&& bit one) 0L in
          if free && answers_all king checking s (bit one) && safe_with p one (mover lor c_pawn) s 0 ((-1)) 0 then begin
            raise_notrace (Return true)
          end;
          if free && kind = c_pawn && rank = 3 && ne64 (empty &&& bit (one - up)) 0L && answers_all king checking s (bit (one - up)) && safe_with p (one - up) (mover lor c_pawn) s 0 ((-1)) 0 then begin
            raise_notrace (Return true)
          end;
          let side_step_at = ref ((-1)) in
          while !side_step_at <= 1 do
            let side_step = !side_step_at in
            side_step_at := !side_step_at + 2;
            let x = one + side_step in
            if not (file + side_step < 0 || file + side_step > 7 || eq64 (empty &&& bit x) 0L) then begin
              if taken <> 0 && answers_all king checking s (bit x) && safe_with p x (mover lor c_pawn) s taken ((-1)) 0 then begin
                raise_notrace (Return true)
              end;
              if kind = c_pawn && passant && rank = 5 && free && answers_all king checking s (bit x ||| bit one) && safe_with p x (mover lor c_pawn) s 0 one (side lor c_pawn) then begin
                raise_notrace (Return true)
              end
            end
          done
        end;
        if not (kind = c_pawn) then begin
          let from = ref (get king_from s) in  (* a piece's move *)
          if kind = c_knight then begin
            from := get knight_from s
          end;
          if kind = c_bishop then begin
            from := bishop_from s (occupied p)
          end;
          if kind = c_rook then begin
            from := rook_from s (occupied p)
          end;
          if kind = c_queen then begin
            from := rook_from s (occupied p) ||| bishop_from s (occupied p)
          end;
          from := !from &&& empty;
          while ne64 !from 0L do
            let x = lsb !from in
            from := !from &&& (!from -% 1L);
            if answers_all king checking s (bit x) && safe_with p x man s taken ((-1)) 0 then begin
              raise_notrace (Return true)
            end
          done;
          if kind = c_king && rank = 0 && (file = 2 || file = 6) then begin  (* castling, from any two files *)
            let rook = if file = 6 then s - 1 else s + 1 in
            if not (byte p.board rook <> (mover lor c_rook)) then begin
              for king_file = 1 to 7 - 1 do
                for rook_file = 0 to 8 - 1 do
                  let a = 8 * first + king_file in
                  let b = 8 * first + rook_file in
                  if not (rook_file = king_file || (file = 6) <> (rook_file > king_file)) then begin
                    if not (ne64 ((bit a ||| bit b) &&& lnot64 (empty ||| bit s ||| bit rook)) 0L) then begin
                      if not (not (answers_all king checking rook (bit a ||| bit b))) then begin
                        ignore (put p s 0);
                        ignore (put p rook 0);
                        ignore (put p a man);
                        ignore (put p b (mover lor c_rook));
                        let safe = not (in_check p) in
                        ignore (put p a 0);
                        ignore (put p b 0);
                        ignore (put p s man);
                        ignore (put p rook (mover lor c_rook));
                        if safe then begin
                          raise_notrace (Return true)
                        end
                      end
                    end
                  end
                done
              done
            end
          end
        end
      done;
      false
    end
  with Return v -> v

(* A letter of a FEN: the man it stands for, or 0. *)
let man_of (letter : int) : int =
  let small = letter lor 32 in
  let colour = if letter = small then c_black else c_white in
  if small = 112 then begin
    colour lor c_pawn
  end else begin
    if small = 110 then begin
      colour lor c_knight
    end else begin
      if small = 98 then begin
        colour lor c_bishop
      end else begin
        if small = 114 then begin
          colour lor c_rook
        end else begin
          if small = 113 then begin
            colour lor c_queen
          end else begin
            if small = 107 then begin
              colour lor c_king
            end else begin
              0
            end
          end
        end
      end
    end
  end

(* The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
   board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
   have given: both colours start alike. *)
let read_castling (p : position) (text : Bytes.t) (from : int) (to_ : int) : unit =
  let king_file = ref (-1) in
  let rook_files = Array.make 2 0 in
  rook_files.(0) <- (-1);
  rook_files.(1) <- (-1);
  p.castling <- 0;
  for i = from to to_ - 1 do
    let letter = byte text i lor 32 in
    let white = letter <> byte text i in
    let us = if white then c_white else c_black in
    let first = if white then 0 else 56 in
    let king = king_square p us - first in
    let file = ref (-1) in
    if not (byte text i = 45 || king < 0 || king > 7) then begin
      let rooks = men p (us lor c_rook) in
      if letter = 107 then begin
        for f = king + 1 to 8 - 1 do
          if ne64 (rooks &&& bit (first + f)) 0L then begin
            file := f
          end
        done
      end else if letter = 113 then begin
        for f = king - 1 downto 0 do
          if ne64 (rooks &&& bit (first + f)) 0L then begin
            file := f
          end
        done
      end else if letter >= 97 && letter <= 104 && ne64 (rooks &&& bit (first + letter - 97)) 0L then begin
        file := letter - 97
      end;
      if not (!file < 0) then begin
        let wing = if !file > king then 0 else 1 in
        if not ((!king_file >= 0 && !king_file <> king) || (rook_files.(wing) >= 0 && rook_files.(wing) <> !file)) then begin
          king_file := king;
          rook_files.(wing) <- !file;
          let right = (if white then 0 else 2) + wing in
          p.castling <- p.castling lor (1 lsl right);
          set_byte p.castling_rook right (first + !file)
        end
      end
    end
  done;
  for sq = 0 to 64 - 1 do
    set_byte p.rights_at sq (0)
  done;
  if !king_file >= 0 then begin
    set_byte p.rights_at !king_file (3);
    set_byte p.rights_at (56 + !king_file) (12)
  end;
  for wing = 0 to 2 - 1 do
    if not (rook_files.(wing) < 0) then begin
      set_byte p.rights_at rook_files.(wing) (1 lsl wing);
      set_byte p.rights_at (56 + rook_files.(wing)) (4 lsl wing)
    end
  done;
  ()

(* A number, at most 9999, or -1 when something else than a digit is in it. *)
let read_number (text : Bytes.t) (from : int) (to_ : int) : int =
  let exception Return of int in
  try
    let n = ref 0 in
    if to_ = from + 1 && byte text from = 45 then begin
      0
    end else begin
      for i = from to to_ - 1 do
        if byte text i < 48 || byte text i > 57 then begin
          raise_notrace (Return ((-1)))
        end;
        n := 10 * !n + (byte text i - 48);
        if !n > 9999 then begin
          n := 9999
        end
      done;
      !n
    end
  with Return v -> v

let castling_letter (letter : int) : bool =
  let small = letter lor 32 in
  (small >= 97 && small <= 104) || small = 107 || small = 113

(* Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused. *)
let read_fen_bytes (p : position) (text : Bytes.t) (n : int) (strict : bool) : int =
  let exception Return of int in
  try
    let start_ = Array.make 6 0 in
    let end_ = Array.make 6 0 in
    let fields = ref 0 in
    let i = ref 0 in
    build_tables ();
    for f = 0 to 6 - 1 do  (* the fields; those after the side to move may be missing *)
      start_.(f) <- 0;
      end_.(f) <- 0
    done;
    let go3 = ref true in
    while !go3 && !i < n && !fields < 6 do
      while !i < n && (byte text !i = 32 || (byte text !i >= 9 && byte text !i <= 13)) do
        i := !i + 1
      done;
      if !i = n then begin
        go3 := false
      end else begin
        start_.(!fields) <- !i;
        while !i < n && byte text !i <> 32 && (byte text !i < 9 || byte text !i > 13) do
          i := !i + 1
        done;
        end_.(!fields) <- !i;
        fields := !fields + 1
      end
    done;
    if !fields < 2 then begin
      c_syntax
    end else begin
      (* the board *)
      for k = 0 to 16 - 1 do
        set p.bb k (0L)
      done;
      for sq = 0 to 64 - 1 do
        set_byte p.board sq (0)
      done;
      let rank = ref 7 in
      let file = ref 0 in
      for k = start_.(0) to end_.(0) - 1 do
        let letter = byte text k in
        if letter = 47 then begin
          if !file <> 8 || !rank = 0 then begin
            raise_notrace (Return c_syntax)
          end;
          rank := !rank - 1;
          file := 0
        end else if letter >= 49 && letter <= 56 then begin
          file := !file + (letter - 48)
        end else begin
          let man = man_of letter in
          if man = 0 || !file > 7 then begin
            raise_notrace (Return c_syntax)
          end;
          ignore (put p (8 * !rank + !file) man);
          file := !file + 1
        end
      done;
      if !file <> 8 || !rank <> 0 then begin
        c_syntax
      end else begin
        (* the other fields *)
        if end_.(1) - start_.(1) <> 1 || (byte text start_.(1) <> 119 && byte text start_.(1) <> 98) then begin
          c_syntax
        end else begin
          let white = byte text start_.(1) = 119 in
          let rights = end_.(2) - start_.(2) > 1 || (!fields > 2 && byte text start_.(2) <> 45) in
          if rights then begin
            for k = start_.(2) to end_.(2) - 1 do
              if not (castling_letter (byte text k)) then begin
                raise_notrace (Return c_syntax)
              end
            done
          end;
          let square = ref c_no_square in
          if end_.(3) - start_.(3) = 2 then begin
            let f = byte text start_.(3) - 97 in
            let r = byte text (start_.(3) + 1) - 49 in
            if not (on_board f r) then begin
              raise_notrace (Return c_syntax)
            end;
            square := 8 * r + f
          end else if !fields > 3 && (end_.(3) - start_.(3) <> 1 || byte text start_.(3) <> 45) then begin
            raise_notrace (Return c_syntax)
          end;
          p.side <- if white then c_white else c_black;
          p.en_passant <- c_no_square;
          p.halfmove <- read_number text start_.(4) end_.(4);
          if p.halfmove < 0 || read_number text start_.(5) end_.(5) < 0 then begin
            c_syntax
          end else begin
            if count (men p (c_white lor c_king)) <> 1 || count (men p (c_black lor c_king)) <> 1 then begin
              c_kings
            end else begin
              if ne64 ((men p (c_white lor c_pawn) ||| men p (c_black lor c_pawn)) &&& (rank_1 ||| rank_8)) 0L then begin
                c_pawn_rank
              end else begin
                read_castling p text start_.(2) end_.(2);
                (* the en passant square stands only behind a pawn that has just advanced two squares *)
                let up = if white then 8 else (-8) in
                if !square <> c_no_square then begin
                  let stands = (!square lsr 3) = (if white then 5 else 2) && p.halfmove = 0 && byte p.board !square = 0 in
                  if not stands || byte p.board (!square + up) <> 0 || byte p.board (!square - up) <> ((p.side lxor c_white) lor c_pawn) then begin
                    square := c_no_square
                  end
                end;
                if attacked_by p (king_square p (p.side lxor c_white)) p.side (occupied p) then begin
                  c_opponent_in_check
                end else begin
                  if strict then begin
                    let problem = material_problem p in
                    if problem <> c_read then begin
                      raise_notrace (Return problem)
                    end;
                    if !square <> c_no_square && not (check_explained p !square false) then begin
                      square := c_no_square
                    end;
                    if !square = c_no_square && in_check p && (p.halfmove = 0 || not (check_explained p c_no_square true)) then begin
                      if not (check_explained p c_no_square false) then begin
                        raise_notrace (Return c_checks)
                      end;
                      p.halfmove <- 0  (* only a capture or a pawn move gives this check: the clock starts again *)
                    end
                  end;
                  if !square <> c_no_square && can_capture_en_passant p !square then begin
                    p.en_passant <- !square
                  end;
                  c_read
                end
              end
            end
          end
        end
      end
    end
  with Return v -> v

(* ==== 14. A game ==== *)

(* How a game stands. *)
let c_ongoing = 0
let c_white_mates = 1
let c_black_mates = 2
let c_stalemate = 3
let c_seventy_five_moves = 4
let c_fivefold = 5
let c_dead_position = 6
let c_white_on_time = 7
let c_black_on_time = 8
let c_white_by_resignation = 9
let c_black_by_resignation = 10
let c_draw_on_time = 11
let c_draw_on_resignation = 12
let c_fifty_moves = 13
let c_threefold = 14
let result_names = [|
  "ongoing"; "white checkmates"; "black checkmates"; "stalemate"; "75-move rule"; "fivefold repetition";
  "dead position"; "white wins on time"; "black wins on time"; "white wins by resignation";
  "black wins by resignation"; "draw on time"; "draw on resignation"; "50-move rule"; "threefold repetition"
|]
let c_max_history = 160

(* A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
   fifty_moves and at threefold repetition with threefold; and at a dead position. *)
type game = {
  position : position;
  mutable result : int;  (* ONGOING until the game ends *)
  mutable ply : int;  (* plies played *)
  mutable repetitions : int;  (* how many times the position has occurred *)
  mutable white_down_at : int;  (* the ply at which each side was proven unable to mate, or -1 *)
  mutable black_down_at : int;
  mutable fifty_moves : bool;  (* the rules it ends at by itself *)
  mutable threefold : bool;
  history : words;  (* the codes of the positions since the last capture or pawn move *)
  mutable length : int;
  mutable passant_before : bool;  (* of the position before: did an en passant capture stand, a pawn's check? *)
  mutable check_before : bool;
  search : search;
}
let new_game () : game = {
  position = new_position (); result = 0; ply = 0; repetitions = 0; white_down_at = 0; black_down_at = 0;
  fifty_moves = false; threefold = false; history = words 640; length = 0; passant_before = false;
  check_before = false; search = new_search ()
}

let[@inline] same_code (k : words) (i : int) (j : int) : bool =
  eq64 (get k i) (get k j) && eq64 (get k (i + 1)) (get k (j + 1)) && eq64 (get k (i + 2)) (get k (j + 2)) && eq64 (get k (i + 3)) (get k (j + 3))

(* Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new. *)
let lower_flags (g : game) (tests : int) : unit =
  let p = g.position in
  let s = g.search in
  let ask = (if g.black_down_at < 0 then c_ask_white else 0) lor (if g.white_down_at < 0 then c_ask_black else 0) in
  if ask = 0 then begin
    ()
  end else begin
    let proven = ref (if tests <> 0 then static_tests p ask tests else 0) in
    if (ask land lnot !proven) <> 0 then begin
      let open_ = ask land lnot !proven in
      proven := !proven lor run_both s p open_ c_domino_plies c_domino_moves
    end;
    if (!proven land c_ask_black) <> 0 then begin
      g.white_down_at <- g.ply
    end;
    if (!proven land c_ask_white) <> 0 then begin
      g.black_down_at <- g.ply
    end;
    ()
  end

(* How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position. *)
let judge (g : game) (tests : int) : unit =
  let p = g.position in
  let stands = standing p in
  if stands <> c_playing then begin
    g.result <- if stands = c_stalemated then c_stalemate else if p.side = c_white then c_black_mates else c_white_mates;
    ()
  end else begin
    lower_flags g tests;
    if p.halfmove >= (if g.fifty_moves then 100 else 150) then begin
      g.result <- if g.fifty_moves then c_fifty_moves else c_seventy_five_moves
    end else if g.repetitions >= (if g.threefold then 3 else 5) then begin
      g.result <- if g.threefold then c_threefold else c_fivefold
    end else if g.white_down_at >= 0 && g.black_down_at >= 0 then begin
      g.result <- c_dead_position
    end;
    g.passant_before <- p.en_passant <> c_no_square;
    g.check_before <- pawn_check p;
    ()
  end

let game_open (g : game) (p : position) (fifty_moves : bool) (threefold : bool) : unit =
  copy_position g.position p;
  g.result <- c_ongoing;
  g.ply <- 0;
  g.repetitions <- 1;
  g.white_down_at <- (-1);
  g.black_down_at <- (-1);
  g.fifty_moves <- fifty_moves;
  g.threefold <- threefold;
  g.length <- 1;
  write_code p g.history 0;
  judge g c_test_both;
  ()

(* Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
   false when it is not legal or the game is over. *)
let game_play (g : game) (from : int) (to_ : int) (promotion : int) : bool =
  let p = g.position in
  if g.result <> c_ongoing || from < 0 || from > 63 || to_ < 0 || to_ > 63 then begin
    false
  end else begin
    if eq64 (men p p.side &&& bit from) 0L then begin
      false
    end else begin
      let c = new_context () in
      look p c;
      if eq64 (targets_of p from c &&& bit to_) 0L then begin
        false
      end else begin
        let flags = flags_of p (byte p.board from land 7) from to_ in
        let promotes = (flags land c_flag_promotion) <> 0 in
        if promotes <> (promotion <> 0) || (promotes && promotion <> c_queen && promotion <> c_rook && promotion <> c_bishop && promotion <> c_knight) then begin
          false
        end else begin
          ignore (make p (from lor (to_ lsl 6) lor (flags lsl 12)) promotion);
          g.ply <- g.ply + 1;
          (* a position before a capture or a pawn move can never come back *)
          if p.halfmove = 0 then begin
            g.length <- 0
          end;
          if g.length = c_max_history then begin
            for i = c_words to c_max_history * c_words - 1 do
              set g.history (i - c_words) (get g.history i)
            done;
            g.length <- g.length - 1
          end;
          let now = c_words * g.length in
          write_code p g.history now;
          g.length <- g.length + 1;
          g.repetitions <- 1;
          let i_at = ref (now - 2 * c_words) in
          while !i_at >= 0 do
            let i = !i_at in
            i_at := !i_at + -8;
            if same_code g.history i now then begin
              g.repetitions <- g.repetitions + 1
            end
          done;
          let tests = if p.halfmove = 0 then c_test_both else if g.passant_before || g.check_before then c_test_lock else 0 in
          judge g (if p.en_passant <> c_no_square then 0 else tests);
          true
        end
      end
    end
  end

(* May the player to move claim a draw (the 50-move rule or threefold repetition)? *)
let game_can_claim (g : game) : bool =
  g.result = c_ongoing && (g.position.halfmove >= 100 || g.repetitions >= 3)

(* The result if the flag of White (white = true) or Black falls now, or that side resigns. *)
let game_verdict (g : game) (white : bool) (resigns : bool) : int =
  if g.result <> c_ongoing then begin
    g.result
  end else begin
    if (if white then g.black_down_at else g.white_down_at) >= 0 then begin
      if resigns then c_draw_on_resignation else c_draw_on_time
    end else begin
      if white then begin
        if resigns then c_black_by_resignation else c_black_on_time
      end else begin
        if resigns then c_white_by_resignation else c_white_on_time
      end
    end
  end

(* ==== 15. The rest of the interface ==== *)

let start_search () =
  let s = new_search () in
  set_start s.seen;
  s

let read_fen ?(strict = true) fen =
  let p = new_position () in
  let why = read_fen_bytes p (Bytes.of_string fen) (String.length fen) strict in
  if why <> c_read then invalid_arg fen_errors.(why);
  p

let new_game ?(fifty_moves = false) ?(threefold = false) p =
  let g = { (new_game ()) with search = start_search () } in
  game_open g p fifty_moves threefold;
  g

let castling_rook p i = if (p.castling lsr i) land 1 = 0 then -1 else byte p.castling_rook i
let en_passant p = p.en_passant
let halfmove p = p.halfmove
let position g = g.position
let result g = g.result
let repetitions g = g.repetitions
let down_at g white = if white then g.white_down_at else g.black_down_at
