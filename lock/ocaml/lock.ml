(* Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
   and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit
   0 = a1, bit 1 = b1, ..., bit 63 = h8. *)

(* Sets of squares: the operations of int64, unsigned where it matters. *)
external ( &&& ) : int64 -> int64 -> int64 = "%int64_and"
external ( ||| ) : int64 -> int64 -> int64 = "%int64_or"
external ( ^^^ ) : int64 -> int64 -> int64 = "%int64_xor"
external ( <<< ) : int64 -> int -> int64 = "%int64_lsl"
external ( >>> ) : int64 -> int -> int64 = "%int64_lsr"
external ( -% ) : int64 -> int64 -> int64 = "%int64_sub"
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
let bytes_of a = Bytes.init (Array.length a) (fun i -> Char.chr a.(i))

(* ==== 1. What the lock detector reads ==== *)

(* What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. *)
type pieces = {
  mutable white_pawns : int64;
  mutable black_pawns : int64;
  mutable white_king : int64;
  mutable black_king : int64;
  mutable white_bishops : int64;
  mutable black_bishops : int64;
  mutable others : int64;  (* knights, rooks and queens of both sides *)
  mutable en_passant : bool;  (* the side to move can capture en passant *)
}
let new_pieces () : pieces = {
  white_pawns = 0L; black_pawns = 0L; white_king = 0L; black_king = 0L; white_bishops = 0L; black_bishops = 0L;
  others = 0L; en_passant = false
}

(* ==== 2. Bitboards ==== *)

let all = 0xFFFFFFFFFFFFFFFFL
let file_a = 0x0101010101010101L
let file_h = 0x8080808080808080L
let rank_1 = 0xFFL
let rank_8 = 0xFF00000000000000L
let dark_squares = 0xAA55AA55AA55AA55L  (* a1 is dark *)
let[@inline] bit (sq : int) : int64 =
  (Int64.of_int 1) <<< sq

let[@inline] several (w : int64) : bool =
  ne64 (w &&& (w -% 1L)) 0L

(* The two squares beside every square of the set. *)
let[@inline] sideways (w : int64) : int64 =
  ((w <<< 1) &&& lnot64 file_a) ||| ((w >>> 1) &&& lnot64 file_h)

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

(* ==== 3. The static tests: the sides that can never be mated ==== *)

(* The side asked about is the one that is to be proven unable to be mated (the flagged side); the
   other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
   these bits. *)
let c_ask_white = 1
let c_ask_black = 2
let c_ask_both = 3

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
      let go1 = ref true in
      while !go1 && !changed do
        let w_wall_before = !w_wall in
        let b_wall_before = !b_wall in
        w_wall := wp &&& lnot64 !b_take;
        b_wall := bp &&& lnot64 !w_take;
        let wf = !w_fixed &&& !w_wall &&& south (!b_wall ||| !w_fixed) in
        let bf = !b_fixed &&& !b_wall &&& north (!w_wall ||| !b_fixed) in
        if eq64 !w_wall w_wall_before && eq64 !b_wall b_wall_before && eq64 wf !w_fixed && eq64 bf !b_fixed then begin
          go1 := false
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

(* ==== 4. The answers ==== *)

(* No game reaches a board without both kings, or with the two side by side. *)
let kings_stand (p : pieces) : bool =
  if eq64 p.white_king 0L || eq64 p.black_king 0L || several p.white_king || several p.black_king then begin
    false
  end else begin
    eq64 (zone p.white_king &&& p.black_king) 0L
  end

(* Of the sides in ask, those the lock proves. *)
let proven_sides (p : pieces) (ask : int) : int =
  if ne64 p.others 0L || p.en_passant || not (kings_stand p) then begin
    0
  end else begin
    let c = new_census () in
    c.wp <- p.white_pawns;
    c.bp <- p.black_pawns;
    c.wk <- p.white_king;
    c.bk <- p.black_king;
    c.wb <- p.white_bishops;
    c.bb <- p.black_bishops;
    c.w_twin <- twin_squares c.wb;
    c.b_twin <- twin_squares c.bb;
    lock_census c ask
  end

(* Can White (white = true) or Black never be mated, by the lock detector? *)
let cannot_be_mated (p : pieces) (white : bool) : bool =
  proven_sides p (if white then c_ask_white else c_ask_black) <> 0

(* Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). *)
let never_mated (p : pieces) : int =
  proven_sides p c_ask_both

(* ==== 5. A FEN's pieces ==== *)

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
  let go2 = ref true in
  while !go2 && !i < n && byte text !i <> 32 do
    let c = byte text !i in
    i := !i + 1;
    if c = 47 then begin
      end_ := !end_ - 8;
      sq := !end_ - 8;
      if !end_ = 0 then begin
        go2 := false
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
  p.others <- get sets 6 ||| get sets 7 ||| get sets 8 ||| get sets 9 ||| get sets 10 ||| get sets 11;
  next_field text n !i

(* The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
   a pawn can capture onto it. *)
let read_fields (p : pieces) (text : Bytes.t) (n : int) (from : int) : unit =
  let white = from >= n || byte text from <> 98 in
  let i = ref (next_field text n from) in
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
