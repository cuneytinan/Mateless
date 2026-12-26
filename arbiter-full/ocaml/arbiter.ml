(* Mateless's arbiter, full version, in its simplest form.

   Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
   resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
   when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
   answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:

     1. the material test   the other side has too little material to mate at all;
     2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
                            side runs into a stalemate whatever is played (lock.ml);
     3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                            played in all, in a stalemate or in a position that a rung above proves.
     When the search ends without having met a mate:
     4. the stuck mater     whatever the side plays, the other side has no legal move;
     5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
     6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
                            can come before it does (clock.ml).

   Sound, not complete: what it proves is certain. What it does not prove stays open: the search
   met a mate (then the side can be mated), or it reached its last ply or its budget (then the
   answer is unknown, and the side's opponent is taken to be able to mate).

   A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
   since every later position is reached from this one by legal moves. The game also counts
   repetitions and ends at the move rule and the repetition rule.

   Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
   kept from one search to the next. This version leaves all of that out. The answers are the same,
   and so are the numbers of moves the searches play.

   Squares: a1 = 0, b1 = 1, ..., h8 = 63. *)

type position = {
  board : string;
  white_to_move : bool;
  rooks : int option list;
  en_passant : int option;
  halfmove : int;
}

type move = { source : int; target : int; promotion : char option }

type reason = Material | Lock | Domino | Stuck | Deep | Rules | Mate | Horizon | Budget
type proof = { proven : bool; reason : reason; nodes : int }

exception Refused of string

let domino_plies = 3
let domino_nodes = 10
let deep_plies = 9
let deep_nodes = 5000
let rule_plies = 40   (* the move rule is asked about from so many plies before it on *)
let rule_nodes = 200000

let knight_steps = [ 1, 2; 2, 1; 2, -1; 1, -2; -1, -2; -2, -1; -2, 1; -1, 2 ]
let rook_steps = [ 1, 0; 0, 1; -1, 0; 0, -1 ]
let bishop_steps = [ 1, 1; -1, 1; -1, -1; 1, -1 ]
let king_steps = rook_steps @ bishop_steps

(* The steps of a piece; a rook, a bishop and a queen repeat theirs. *)
let steps = function 'n' -> knight_steps | 'r' -> rook_steps | 'b' -> bishop_steps | _ -> king_steps

let squares = List.init 64 Fun.id
let files = List.init 8 Fun.id

(* ---- The board ---- *)

let is_own man white = if white then man >= 'A' && man <= 'Z' else man >= 'a' && man <= 'z'
let kind_of = Char.lowercase_ascii                                           (* 'N' and 'n' are both 'n' *)
let man_of kind white = if white then Char.uppercase_ascii kind else kind   (* White's 'n' is 'N' *)

(* The man on a file and rank: '.' when the square is empty, ' ' off the board. *)
let at board file rank =
  if file >= 0 && file < 8 && rank >= 0 && rank < 8 then board.[(8 * rank) + file] else ' '

(* The board with these men put on it, in turn. *)
let put board men =
  let b = Bytes.of_string board in
  List.iter (fun (square, man) -> Bytes.set b square man) men;
  Bytes.to_string b

let count_if test = List.fold_left (fun n x -> if test x then n + 1 else n) 0
let count board man = count_if (fun sq -> board.[sq] = man) squares

(* The men on dark squares only; a1 is dark. *)
let count_on_dark board man =
  count_if (fun sq -> board.[sq] = man && ((sq mod 8) + (sq / 8)) mod 2 = 0) squares

(* Does a man of White (by_white = true) or Black attack the square? *)
let attacked board sq by_white =
  let file = sq mod 8 and rank = sq / 8 in
  let behind = if by_white then rank - 1 else rank + 1 in   (* a white pawn attacks from one rank below *)
  let on kind (df, dr) = at board (file + df) (rank + dr) = man_of kind by_white in
  let rec first_man f r (df, dr) =   (* the first man that way *)
    let man = at board f r in
    if man = '.' then first_man (f + df) (r + dr) (df, dr) else man in
  let slides (df, dr) =
    let man = first_man (file + df) (rank + dr) (df, dr) in
    man = man_of 'q' by_white || man = man_of (if df <> 0 && dr <> 0 then 'b' else 'r') by_white in
  on 'p' (-1, behind - rank) || on 'p' (1, behind - rank)
  || List.exists (on 'n') knight_steps || List.exists (on 'k') king_steps || List.exists slides king_steps

let in_check board white = attacked board (String.index board (man_of 'k' white)) (not white)

(* ---- Moves ---- *)

(* The squares the man on [source] may move to, before asking whether its king is then in check, from
   a1 to h8. *)
let targets p source =
  let white = p.white_to_move and file = source mod 8 and rank = source / 8 in
  let kind = kind_of p.board.[source] in
  let reached =
    if kind = 'p' then
      let up = if white then 1 else -1 in
      let is_empty r = at p.board file r = '.' in
      let captures df =
        let man = at p.board (file + df) (rank + up) and target = source + (8 * up) + df in
        if is_own man (not white) || (man = '.' && p.en_passant = Some target) then [ target ] else [] in
      (if not (is_empty (rank + up)) then []
       else if rank = (if white then 1 else 6) && is_empty (rank + (2 * up)) then
         [ source + (8 * up); source + (16 * up) ]
       else [ source + (8 * up) ])
      @ captures (-1) @ captures 1
    else
      let rec slide f r (df, dr) =
        let man = at p.board f r and sq = (8 * r) + f in
        if man = '.' then sq :: (if kind = 'n' || kind = 'k' then [] else slide (f + df) (r + dr) (df, dr))
        else if is_own man (not white) then [ sq ]
        else [] in
      let castling =
        if kind = 'k' then List.filteri (fun i _ -> (i < 2) = white) p.rooks |> List.filter_map Fun.id else [] in
      List.concat_map (fun (df, dr) -> slide (file + df) (rank + dr) (df, dr)) (steps kind) @ castling in
  List.sort compare reached

let is_castling p m = kind_of p.board.[m.source] = 'k' && is_own p.board.[m.target] p.white_to_move

(* The squares the king and the rook reach by castling. *)
let castled king rook =
  let first = king - (king mod 8) in
  if rook > king then first + 6, first + 5 else first + 2, first + 3

(* The board after a move. *)
let move_men p m =
  let man = p.board.[m.source] in
  if is_castling p m then
    let king_to, rook_to = castled m.source m.target in
    put p.board [ m.source, '.'; m.target, '.'; king_to, man; rook_to, p.board.[m.target] ]
  else
    let passant = kind_of man = 'p' && m.source mod 8 <> m.target mod 8 && p.board.[m.target] = '.' in
    let passed = m.source - (m.source mod 8) + (m.target mod 8) in   (* the pawn taken en passant *)
    let placed = match m.promotion with Some kind -> man_of kind p.white_to_move | None -> man in
    put p.board ((if passant then [ passed, '.' ] else []) @ [ m.source, '.'; m.target, placed ])

(* May the king castle with the rook on [rook]? Between the squares the two leave and reach nothing
   else may stand, and the king may not start, pass or land on an attacked square. *)
let may_castle p king rook =
  let king_to, rook_to = castled king rook in
  let between sq a b = sq >= min a b && sq <= max a b in
  List.for_all (fun file ->
      let sq = king - (king mod 8) + file in
      let on_king_path = between sq king king_to in
      let free = p.board.[sq] = '.' || sq = king || sq = rook in
      (free || not (on_king_path || between sq rook rook_to))
      && not (on_king_path && attacked p.board sq (not p.white_to_move)))
    files

let is_legal p m =
  (not (is_castling p m) || may_castle p m.source m.target) && not (in_check (move_men p m) p.white_to_move)

let legal_moves p =
  let moves_from source =
    let promotions target =
      if kind_of p.board.[source] = 'p' && (target < 8 || target >= 56) then [ Some 'q'; Some 'r'; Some 'b'; Some 'n' ]
      else [ None ] in
    if not (is_own p.board.[source] p.white_to_move) then []
    else
      targets p source
      |> List.filter (fun target -> is_legal p { source; target; promotion = None })
      |> List.concat_map (fun target -> List.map (fun promotion -> { source; target; promotion }) (promotions target)) in
  List.concat_map moves_from squares

(* Can the side to move legally capture onto the en passant square? *)
let can_capture_en_passant p square =
  let file = square mod 8 and rank = if p.white_to_move then 4 else 3 in   (* the rank its pawns capture from *)
  List.exists (fun df ->
      at p.board (file + df) rank = man_of 'p' p.white_to_move
      && is_legal p { source = (8 * rank) + file + df; target = square; promotion = None })
    [ -1; 1 ]

let after_move p m =
  let kind = kind_of p.board.[m.source] in
  let capture = p.board.[m.target] <> '.' && not (is_castling p m) in
  (* A castling right goes when its king moves, or its rook moves or is taken. *)
  let keeps i rook =
    let king_moved = kind = 'k' && (i < 2) = p.white_to_move in
    if king_moved || rook = Some m.source || rook = Some m.target then None else rook in
  let q = { board = move_men p m; white_to_move = not p.white_to_move; rooks = List.mapi keeps p.rooks;
            en_passant = None; halfmove = (if kind = 'p' || capture then 0 else p.halfmove + 1) } in
  let passed = (m.source + m.target) / 2 in
  if kind = 'p' && abs (m.target - m.source) = 16 && can_capture_en_passant q passed then
    { q with en_passant = Some passed }
  else q

let rec perft p depth =
  if depth = 0 then 1
  else
    let moves = legal_moves p in
    if depth = 1 then List.length moves
    else List.fold_left (fun n m -> n + perft (after_move p m) (depth - 1)) 0 moves

(* ---- Reading a FEN ---- *)

let refuse why = raise (Refused why)
let all_in test text = String.for_all test text
let is_digit c = c >= '0' && c <= '9'

(* A field that must be a number or "-": its value (at most 9999), 0 for "-". *)
let number field =
  if field = "-" then 0
  else if not (all_in is_digit field) then refuse "syntax"
  else String.fold_left (fun n c -> min ((10 * n) + Char.code c - Char.code '0') 9999) 0 field

(* The board of a FEN's first field. *)
let read_board field =
  let board = Bytes.make 64 '.' in
  let read (rank, file) c =
    match c with
    | '/' when file = 8 && rank > 0 -> rank - 1, 0
    | '1' .. '8' -> rank, file + Char.code c - Char.code '0'
    | 'p' | 'n' | 'b' | 'r' | 'q' | 'k' | 'P' | 'N' | 'B' | 'R' | 'Q' | 'K' when file < 8 ->
      Bytes.set board ((8 * rank) + file) c;
      rank, file + 1
    | _ -> refuse "syntax" in
  if String.fold_left read (7, 0) field <> (0, 8) then refuse "syntax";
  Bytes.to_string board

(* The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
   rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
   stands on another file than the rights before it have given: both colours start alike. *)
let read_castling field board =
  let rooks = Array.make 4 None in
  let king_file = ref None and rook_files = [| None; None |] in   (* king side, queen side *)
  let agrees known file = known = None || known = Some file in
  let read c =
    let letter = kind_of c and white = is_own c true in
    let first = if white then 0 else 56 in
    let row = String.sub board first 8 and rook = man_of 'r' white in
    let file = match letter with
      | 'k' -> String.rindex_opt row rook
      | 'q' -> String.index_opt row rook
      | _ -> Some (Char.code letter - Char.code 'a') in
    match String.index_opt row (man_of 'k' white), file with
    | Some king, Some file
      when row.[file] = rook && not (letter = 'k' && file < king) && not (letter = 'q' && file > king) ->
      let side = if file > king then 0 else 1 in
      if agrees !king_file king && agrees rook_files.(side) file then begin
        king_file := Some king;
        rook_files.(side) <- Some file;
        rooks.((if white then 0 else 2) + side) <- Some (first + file)
      end
    | _ -> () in
  if field <> "-" then String.iter read field;
  Array.to_list rooks

let count_men board white = count_if (fun sq -> is_own board.[sq] white) squares

(* Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
   missing pawns could have become (a bishop never changes colour); or pawns off their files by more
   captures than the other side has lost men. *)
let check_material board =
  let check_men white =
    let n kind = count board (man_of kind white) in
    let dark = count_on_dark board (man_of 'b' white) in
    let extra = List.fold_left (fun sum beyond -> sum + max 0 beyond) 0
        [ n 'q' - 1; n 'r' - 2; n 'n' - 2; dark - 1; n 'b' - dark - 1 ] in
    if n 'p' > 8 then refuse "pawns";
    if count_men board white > 16 then refuse "pieces";
    if extra > 8 - n 'p' then refuse "promo" in
  let check_captures white =
    (* fewest.(j): the fewest file changes that bring the pawns so far, taken from the a-file to the
       h-file, from the first j starting files, one pawn from each. *)
    let add_pawn fewest file =
      let next = Array.make 9 99 in
      for j = 1 to 8 do next.(j) <- min next.(j - 1) (fewest.(j - 1) + abs (file - (j - 1))) done;
      next in
    let pawns file = List.filter (fun rank -> at board file rank = man_of 'p' white) files in
    let pawn_files = List.concat_map (fun file -> List.map (fun _ -> file) (pawns file)) files in
    let fewest = List.fold_left add_pawn (Array.make 9 0) pawn_files in
    if fewest.(8) > 16 - count_men board (not white) then refuse "captures" in
  List.iter check_men [ true; false ];
  List.iter check_captures [ true; false ]

(* Did the check on the side to move come from a last move? True when some move of the other side,
   the mover, made back, leaves the king out of check. With [en_passant] (a square), only the
   two-square advance it records; with [quiet], only moves that leave the halfmove clock running. *)
let check_explained ?en_passant ?(quiet = false) p =
  let b = p.board and white = p.white_to_move in
  let mover = not white in
  let pawn = man_of 'p' mover and up = if mover then 8 else -8 in   (* the way the mover's pawns go *)
  let safe_with men = not (in_check (put b men) white) in
  let is_empty sq = b.[sq] = '.' in
  let men = count_men b white in
  (* What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
     passant, and a pawn that promoted: each only if a man or a pawn is missing. *)
  let taken = if men < 16 && not quiet then man_of 'n' white else '.' in
  let passant = men < 16 && count b (man_of 'p' white) < 8 in
  let promoted = count b pawn < 8 in
  let made_back target =
    let man = b.[target] in
    let kind = kind_of man and file = target mod 8 and rank = target / 8 in
    let behind = target - up in
    let height = if mover then rank else 7 - rank in   (* the rank, counted from the mover's side *)
    (* a pawn's advance, or its capture (promoting on the last rank) *)
    let pawn_move () =
      let capture df =
        at b (file + df) (behind / 8) = '.'
        && ((taken <> '.' && safe_with [ behind + df, pawn; target, taken ])
            || (kind = 'p' && passant && height = 5 && is_empty behind
                && safe_with [ behind + df, pawn; target, '.'; behind, man_of 'p' white ])) in
      (is_empty behind && safe_with [ behind, pawn; target, '.' ])
      || (kind = 'p' && height = 3 && is_empty behind && is_empty (behind - up)
          && safe_with [ behind - up, pawn; target, '.' ])
      || capture (-1) || capture 1 in
    let piece_move (df, dr) =
      let rec from f r =
        at b f r = '.'
        && (safe_with [ (8 * r) + f, man; target, taken ]
            || (kind <> 'n' && kind <> 'k' && from (f + df) (r + dr))) in
      from (file + df) (rank + dr) in
    let castling () =   (* from any files *)
      let rook = if file = 6 then target - 1 else target + 1 and first = 8 * rank in
      let was_free sq = is_empty sq || sq = target || sq = rook in
      let from king_from rook_from =
        king_from <> rook_from && (rook_from > king_from) = (file = 6) && was_free king_from && was_free rook_from
        && safe_with [ target, '.'; rook, '.'; king_from, man; rook_from, b.[rook] ] in
      b.[rook] = man_of 'r' mover
      && List.exists (fun kf -> List.exists (fun rf -> from (first + kf) (first + rf)) files) [ 1; 2; 3; 4; 5; 6 ] in
    is_own man mover
    && (((not quiet) && (if kind = 'p' then height >= 2 else promoted && kind <> 'k' && height = 7) && pawn_move ())
        || (kind <> 'p' && List.exists piece_move (steps kind))
        || (kind = 'k' && height = 0 && (file = 2 || file = 6) && castling ())) in
  match en_passant with
  | Some square -> safe_with [ square - up, pawn; square + up, '.' ]
  | None -> List.exists made_back squares

let read_fen ?(strict = true) fen =
  (* the fields; those after the side to move may be missing *)
  let is_space c = c = ' ' || (c >= '\t' && c <= '\r') in
  let fields = String.map (fun c -> if is_space c then ' ' else c) fen
               |> String.split_on_char ' ' |> List.filter (( <> ) "") in
  let placement, side, castling, ep, clock, full_moves = match fields @ [ "-"; "-"; "-"; "-" ] with
    | a :: b :: c :: d :: e :: f :: _ -> a, b, c, d, e, f
    | _ -> refuse "syntax" in
  let board = read_board placement in

  (* the other fields *)
  let is_right = function 'K' | 'Q' | 'k' | 'q' | 'A' .. 'H' | 'a' .. 'h' -> true | _ -> false in
  let is_square s = String.length s = 2 && s.[0] >= 'a' && s.[0] <= 'h' && s.[1] >= '1' && s.[1] <= '8' in
  if side <> "w" && side <> "b" then refuse "syntax";
  if castling <> "-" && not (all_in is_right castling) then refuse "syntax";
  if ep <> "-" && not (is_square ep) then refuse "syntax";
  let halfmove = number clock in
  ignore (number full_moves);
  if count board 'K' <> 1 || count board 'k' <> 1 then refuse "kings";
  if List.exists (fun f -> kind_of board.[f] = 'p' || kind_of board.[56 + f] = 'p') files then refuse "pawnrank";
  let white = side = "w" in

  (* The en passant square stands only behind a pawn that has just advanced two squares. *)
  let square =
    if ep = "-" || ep.[1] <> (if white then '6' else '3') || halfmove <> 0 then None
    else
      let up = if white then 8 else -8 in
      let s = (8 * (Char.code ep.[1] - Char.code '1')) + Char.code ep.[0] - Char.code 'a' in
      if board.[s] = '.' && board.[s + up] = '.' && board.[s - up] = man_of 'p' (not white) then Some s else None in

  let p = { board; white_to_move = white; rooks = read_castling castling board; en_passant = None; halfmove } in
  if in_check board (not white) then refuse "oppcheck";
  let square, halfmove =
    if not strict then square, halfmove
    else begin
      check_material board;
      match square with
      | Some s when check_explained p ~en_passant:s -> square, halfmove
      | _ when not (in_check board white) || (halfmove > 0 && check_explained p ~quiet:true) -> None, halfmove
      (* only a capture or a pawn move gives this check: the clock starts again *)
      | _ -> if check_explained p then None, 0 else refuse "checks"
    end in
  match square with
  | Some s when can_capture_en_passant p s -> { p with halfmove; en_passant = square }
  | _ -> { p with halfmove }

(* ---- The static tests ---- *)

(* 1. The material test: has the side that would mate too little material to mate at all? *)
let material_test p white =
  let theirs kind = count p.board (man_of kind (not white)) and own kind = count p.board (man_of kind white) in
  let knights = theirs 'n' and bishops = theirs 'b' in
  if theirs 'q' + theirs 'r' > 0 then false
  else if knights + bishops = 0 then theirs 'p' = 0   (* a king, or a king and pawns *)
  else if theirs 'p' + own 'p' > 0 then false
  else if knights > 0 then   (* one knight: the king must have a bishop, a knight or a rook of its own in its way *)
    knights = 1 && bishops = 0 && own 'n' + own 'b' + own 'r' = 0
  else
    (* bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way *)
    let dark = count_on_dark p.board (man_of 'b' (not white)) in
    let own_dark = count_on_dark p.board (man_of 'b' white) in
    (dark = 0 || dark = bishops) && own 'n' = 0 && (if dark > 0 then own 'b' - own_dark else own_dark) = 0

(* May White (true) or Black still castle? *)
let castles p white = List.exists Fun.id (List.mapi (fun i rook -> (i < 2) = white && rook <> None) p.rooks)

(* 2. What the lock detector (lock.ml) reads from this position. *)
let pieces_of p =
  let set man =
    let add s sq = if p.board.[sq] = man then Int64.logor s (Int64.shift_left 1L sq) else s in
    List.fold_left add 0L squares in
  { Lock.white_pawns = set 'P'; black_pawns = set 'p'; white_king = set 'K'; black_king = set 'k';
    white_bishops = set 'B'; black_bishops = set 'b'; white_knights = set 'N'; black_knights = set 'n';
    white_rooks = set 'R'; black_rooks = set 'r'; white_queens = set 'Q'; black_queens = set 'q';
    white_to_move = p.white_to_move; en_passant = p.en_passant <> None;
    white_castles = castles p true; black_castles = castles p false }

(* Can the move from [p] to [q] have changed what the static tests say? A capture or a pawn move can, a
   move while an en passant capture stood, and a step out of a pawn's check. While an en passant
   capture stands they are not asked. *)
let tests_change p q =
  let king = String.index p.board (man_of 'k' p.white_to_move) in
  let ahead = (king / 8) + if p.white_to_move then 1 else -1 in
  let pawn_check = List.exists (fun df -> at p.board ((king mod 8) + df) ahead = man_of 'p' (not p.white_to_move)) [ -1; 1 ] in
  q.en_passant = None && (q.halfmove = 0 || p.en_passant <> None || pawn_check)

(* ---- The searches ---- *)

(* The position without its halfmove clock: what makes two positions the same. *)
let key p = { p with halfmove = 0 }

type search = {
  white : bool;                          (* the side asked about *)
  budget : int;                          (* the moves it may play *)
  drawn : position list;                 (* where the repetition rule ends the game *)
  seen : (position, int) Hashtbl.t;      (* the positions met, with their halfmove clocks *)
  mutable nodes : int;                   (* the moves played so far *)
}

let search ?(drawn = []) white budget = { white; budget; drawn; seen = Hashtbl.create 64; nodes = 0 }

(* What a search raises when it fails, with why. *)
exception Fails of reason

(* 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
   from this position end without a mate, within [depth] plies? If not, it raises [Fails].
   [changed]: can the static tests say something new here? *)
let rec domino ?(changed = false) s p depth =
  let met = List.mem (key p) s.drawn || Hashtbl.mem s.seen (key p) in
  if not met then Hashtbl.add s.seen (key p) p.halfmove;
  if not (met || (changed && (material_test p s.white || Lock.locked (pieces_of p) s.white))) then
    let moves = legal_moves p in
    if moves = [] then begin   (* a mate of the side asked about; if not, a stalemate or a mate of the other side *)
      if in_check p.board s.white then raise (Fails Mate)
    end
    else if depth = 0 then raise (Fails Horizon)
    else
      List.iter (fun m ->
          if s.nodes = s.budget then raise (Fails Budget);
          s.nodes <- s.nodes + 1;
          let q = after_move p m in
          domino s q (depth - 1) ~changed:(tests_change p q))
        moves

(* 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none of
   them a move after any move of the side asked about. Not asked while that side may castle, nor
   where the game is over. *)
let stuck_mater p white =
  p.white_to_move = white && not (castles p white)
  && List.for_all (fun kind -> count p.board (man_of kind (not white)) = 0) [ 'n'; 'b'; 'r'; 'q' ]
  && List.for_all (fun m -> legal_moves (after_move p m) = []) (legal_moves p)

(* 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
   move starts the clock again; what can follow that move the ladder says. Does every line from this
   position end without a mate, and with every such move leading where no mate can follow? If not, it
   raises [Fails]. [clock]: the bound (clock.ml), if any; [dead]: the positions after such moves
   where none can. *)
let rec outlasts s p move_rule clock dead =
  let met = Option.value (Hashtbl.find_opt s.seen (key p)) ~default:move_rule in
  let in_time c = Clock.in_time c p.board p.white_to_move (move_rule - p.halfmove) in
  if not (List.mem (key p) s.drawn || met <= p.halfmove) then begin   (* met with as many plies left, or more *)
    Hashtbl.replace s.seen (key p) p.halfmove;
    if Option.fold clock ~none:true ~some:in_time then
      let exits, quiet = List.partition (fun q -> q.halfmove = 0) (List.map (after_move p) (legal_moves p)) in
      List.iter (fun q ->   (* the captures and pawn moves first *)
          if s.nodes >= s.budget then raise (Fails Budget);
          s.nodes <- s.nodes + 1;
          if q.white_to_move = s.white && in_check q.board s.white && legal_moves q = [] then raise (Fails Mate);
          if q.halfmove > 0 then outlasts s q move_rule clock dead
          else if not (Hashtbl.mem dead q) then begin
            let proof : proof = cannot_be_mated q s.white in
            s.nodes <- s.nodes + proof.nodes;
            if not proof.proven then raise (Fails Horizon);
            Hashtbl.add dead q ()
          end)
        (exits @ quiet)
  end

(* The ladder. [drawn]: where the repetition rule ends the game; [changed]: can the static tests say
   something new here? *)
and prove p white move_rule drawn changed =
  let pieces = pieces_of p in
  (* the answer of a search, [before] moves played before it; [success]: what a proof by it rests on *)
  let answer s before success run =
    let proven, reason = match run s with () -> true, success | exception Fails why -> false, why in
    { proven; reason; nodes = before + min s.nodes rule_nodes } in
  (* the last rung, where a rule can end a line; [failed]: the answer without the rules *)
  let under_the_rules (failed : proof) budget =
    if move_rule > 0 && p.halfmove + rule_plies >= move_rule then
      let clock = if castles p true || castles p false then None else Some (Clock.make p.board white) in
      answer (search white rule_nodes ~drawn) failed.nodes Rules (fun s -> outlasts s p move_rule clock (Hashtbl.create 64))
    else if drawn <> [] then answer (search white budget ~drawn) failed.nodes Rules (fun s -> domino s p deep_plies)
    else failed in
  if changed && material_test p white then { proven = true; reason = Material; nodes = 0 }
  else if (changed && Lock.locked pieces white) || Lock.stalemated_flagged pieces white then
    { proven = true; reason = Lock; nodes = 0 }
  else
    let first = answer (search white domino_nodes) 0 Domino (fun s -> domino s p domino_plies) in
    if first.proven || first = { proven = false; reason = Mate; nodes = 0 } then first   (* proven, or mated already *)
    else if first.reason = Mate then under_the_rules first domino_nodes
    else if stuck_mater p white then { first with proven = true; reason = Stuck }
    else
      let deep = answer (search white deep_nodes) first.nodes Deep (fun s -> domino s p deep_plies) in
      if deep.proven then deep else under_the_rules deep deep_nodes

and cannot_be_mated ?(move_rule = 0) p white = prove p white move_rule [] true

(* ---- A game ---- *)

type game = {
  position : position;
  result : string;
  ply : int;                (* plies played *)
  repetitions : int;
  white_down_at : int option;
  black_down_at : int option;
  fifty_moves : bool;
  threefold : bool;
  history : position list;  (* the positions since the last capture or pawn move, their clocks left out *)
}

(* How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
   a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
   the game. [changed]: can the static tests say something new? *)
let judge g changed =
  let p = g.position in
  if legal_moves p = [] then
    let result =
      if not (in_check p.board p.white_to_move) then "stalemate"
      else if p.white_to_move then "black checkmates"
      else "white checkmates" in
    { g with result }
  else
    let move_rule = if g.fifty_moves then 100 else 150 and repetition = if g.threefold then 3 else 5 in
    let before = List.tl g.history in   (* the positions before this one, and those that need to occur only once more *)
    let drawn = List.filter (fun q -> count_if (( = ) q) before >= repetition - 1) before in
    let ask down_at opponent =
      if down_at = None && (prove p opponent move_rule drawn changed).proven then Some g.ply else down_at in
    let white_down_at = ask g.white_down_at false and black_down_at = ask g.black_down_at true in
    let result =
      if p.halfmove >= move_rule then
        if g.fifty_moves then "50-move rule" else "75-move rule"
      else if g.repetitions >= repetition then
        if g.threefold then "threefold repetition" else "fivefold repetition"
      else if white_down_at <> None && black_down_at <> None then "dead position"
      else "ongoing" in
    { g with result; white_down_at; black_down_at }

let new_game ?(fifty_moves = false) ?(threefold = false) position =
  judge { position; result = "ongoing"; ply = 0; repetitions = 1; white_down_at = None; black_down_at = None;
          fifty_moves; threefold; history = [ key position ] } true

let play g move =
  if g.result <> "ongoing" || not (List.mem move (legal_moves g.position)) then None
  else
    let position = after_move g.position move in
    let now = key position in
    (* A position before a capture or a pawn move can never come back. *)
    let history = now :: (if position.halfmove = 0 then [] else g.history) in
    let g_after = { g with position; ply = g.ply + 1; history; repetitions = count_if (( = ) now) history } in
    Some (judge g_after (tests_change g.position position))

let position g = g.position
let result g = g.result
let repetitions g = g.repetitions
let down_at g white = if white then g.white_down_at else g.black_down_at
let can_claim g = g.result = "ongoing" && (g.position.halfmove >= 100 || g.repetitions >= 3)

let verdict ?(resigns = false) g white =
  if g.result <> "ongoing" then g.result
  else if down_at g (not white) <> None then   (* the opponent can never mate *)
    if resigns then "draw on resignation" else "draw on time"
  else (if white then "black wins " else "white wins ") ^ if resigns then "by resignation" else "on time"
