(* Mateless's clock bound, in its simplest form.

   Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
   Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
   how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
   first, and the search (arbiter.ml) need not look at that position's moves.

   The answer is a lower bound: it never says "too late" of something that can come in time. Every
   man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

     a mate       on some square the king can walk to, one man checks it and the men of the other side
                  together cover every flight the pawns leave open, or a man of its own stands
                  there. Each of them walks to the square it covers its share from.
     a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
     a pawn move  at once, or once the man in front of the pawn has stepped aside.

   The two sides move in turns and either may wait, so the plies follow from the moves each side
   needs.

   Squares: a1 = 0, b1 = 1, ..., h8 = 63. *)

module Squares = Set.Make (Int)

(* A man is its FEN letter with its square; a way to help in a net, the moves it takes with the squares
   of the net it then covers. *)
type man = char * int
type help = int * Squares.t

type t = {
  white : bool;                                       (* the side asked about *)
  pawns : string;                                     (* the board with nothing but its pawns *)
  counts : char list;                                 (* the men whose capture may leave a mate possible *)
  (* What is worked out once, when asked. *)
  known_attacks : (man, Squares.t) Hashtbl.t;
  known_distances : (man, int array) Hashtbl.t;
  known_helps : (man * int, help list) Hashtbl.t;
}

let far = 99         (* the moves to a square a man never reaches *)
let exact_men = 4    (* with more men than this, the cover of a net is counted roughly *)

let knight_steps = [ 1, 2; 2, 1; 2, -1; 1, -2; -1, -2; -2, -1; -2, 1; -1, 2 ]
let rook_steps = [ 1, 0; 0, 1; -1, 0; 0, -1 ]
let bishop_steps = [ 1, 1; -1, 1; -1, -1; 1, -1 ]
let steps = function
  | 'n' -> knight_steps | 'r' -> rook_steps | 'b' -> bishop_steps | _ -> rook_steps @ bishop_steps

let squares = List.init 64 Fun.id
let is_white man = man >= 'A' && man <= 'Z'
let is_own man white = if white then is_white man else man >= 'a' && man <= 'z'
let kind = Char.lowercase_ascii

(* The square a step away, if it is on the board. *)
let step sq (df, dr) =
  let file = (sq mod 8) + df and rank = (sq / 8) + dr in
  if file >= 0 && file < 8 && rank >= 0 && rank < 8 then Some ((8 * rank) + file) else None

(* The answer to a question, worked out by [f] the first time. *)
let once known question f =
  match Hashtbl.find_opt known question with
  | Some answer -> answer
  | None -> let answer = f () in Hashtbl.add known question answer; answer

let make board white =
  (* A capture does not count when it leaves the other side a bare king, or one knight or bishop
     against a bare king. *)
  let men = List.filter (fun man -> man <> '.' && kind man <> 'k') (List.of_seq (String.to_seq board)) in
  let rec without man = function [] -> [] | m :: rest -> if m = man then rest else m :: without man rest in
  let leaves_a_mate man =
    let own, others = List.partition (fun m -> is_own m white) (without man men) in
    match others with [] -> false | [ one ] -> own <> [] || not (List.mem (kind one) [ 'n'; 'b' ]) | _ -> true in
  { white; pawns = String.map (fun man -> if kind man = 'p' then man else '.') board;
    counts = List.filter leaves_a_mate (List.sort_uniq compare men);
    known_attacks = Hashtbl.create 64; known_distances = Hashtbl.create 16; known_helps = Hashtbl.create 256 }

(* Do the pawns of White (by_white = true) or Black attack the square? *)
let guarded c by_white sq =
  let pawn = if by_white then 'P' else 'p' and behind = if by_white then -1 else 1 in
  List.exists (fun df -> match step sq (df, behind) with Some from -> c.pawns.[from] = pawn | None -> false) [ -1; 1 ]

(* The squares a man attacks: up to the first pawn, which it attacks too. *)
let attacks c ((man, from) as question) =
  let rec along sq s =
    match step sq s with
    | None -> []
    | Some target -> target :: (if List.mem (kind man) [ 'n'; 'k' ] || c.pawns.[target] <> '.' then [] else along target s) in
  once c.known_attacks question (fun () -> Squares.of_list (List.concat_map (along from) (steps (kind man))))

(* The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
   attacks. *)
let distances c ((man, from) as question) =
  once c.known_distances question (fun () ->
      let d = Array.make 64 far in
      let rec spread moves = function
        | [] -> ()
        | reached ->
          List.iter (fun sq -> d.(sq) <- moves) reached;
          let open_square sq =
            d.(sq) = far && c.pawns.[sq] = '.' && not (kind man = 'k' && guarded c (not (is_white man)) sq) in
          let next = List.fold_left (fun set sq -> Squares.union set (attacks c (man, sq))) Squares.empty reached in
          spread (moves + 1) (List.filter open_square (Squares.elements next)) in
      spread 0 [ from ];
      d)

(* The plies until one side has made [moves] moves, the last of them ending the line, and the other
   side [others] before it; first: the side that ends the line is to move. *)
let line moves others first = if first then (2 * max moves (others + 1)) - 1 else 2 * max moves others

(* ---- A capture or a pawn move ---- *)

(* Can the man on [sq] be taken in time, or, if it is a pawn, move or take a pawn? [men]: those of both
   sides, pawns apart. *)
let exit_in_time c board men white_to_move plies sq =
  let man = board.[sq] in
  let by_white = not (is_white man) in                  (* the side that takes it *)
  let first = white_to_move = by_white in               (* it is to move *)
  let soonest = if first then 2 else 1 in               (* the first ply at which the man may move *)
  let takers = List.filter (fun (taker, _) -> is_own taker by_white) men in
  if man = '.' || kind man = 'k' then false
  else if kind man = 'p' then
    let up = if by_white then -1 else 1 in
    let ahead = sq + (8 * up) in
    let advances = c.pawns.[ahead] = '.' && (if board.[ahead] = '.' then soonest else 2) <= plies in
    let takes_a_pawn df =
      match step sq (df, up) with
      | Some target -> is_own c.pawns.[target] by_white && List.mem c.pawns.[target] c.counts && soonest <= plies
      | None -> false in
    let is_taken (taker, from) =   (* by a man *)
      let d = distances c (taker, from) in
      List.exists (fun target ->
          d.(target) <> far && line (d.(target) + 1) 0 first <= plies && Squares.mem sq (attacks c (taker, target)))
        squares in
    advances || takes_a_pawn (-1) || takes_a_pawn 1 || (List.mem man c.counts && List.exists is_taken takers)
  else
    List.mem man c.counts &&
    let own = distances c (man, sq) in
    let is_taken (taker, from) =   (* by a man, on the way or on its square *)
      let d = distances c (taker, from) in
      List.exists (fun target ->
          target <> from && d.(target) <> far && own.(target) <> far && line d.(target) own.(target) first <= plies)
        squares in
    List.exists is_taken takers
    || List.exists (fun target ->   (* by a pawn *)
        own.(target) <> far && line 1 own.(target) first <= plies && guarded c by_white target)
      squares

(* ---- A mate ---- *)

let beside sq = Squares.of_list (List.filter_map (step sq) (steps 'k'))

(* The squares of the net round a king on [k]: k itself, then the flights the pawns leave open. *)
let net c k =
  Squares.add k (Squares.filter (fun sq -> not (is_own c.pawns.[sq] c.white || guarded c (not c.white) sq)) (beside k))

(* The ways a man can help in the net round a king on [k], the fewest moves first; a way that covers
   nothing more than one before it is left out. A king covers nothing from beside the other king, so
   it never gives the check. *)
let helps c ((man, _) as m) k =
  once c.known_helps (m, k) (fun () ->
      let d = distances c m in
      let closed = Squares.add k (if kind man = 'k' then beside k else Squares.empty) in
      let places = List.filter (fun sq -> d.(sq) <> far && not (Squares.mem sq closed)) squares in
      let nearer a b = compare (d.(a), a) (d.(b), b) in
      let add ways sq =
        let covers = Squares.inter (attacks c (man, sq)) (net c k) in
        if Squares.is_empty covers || List.exists (fun (_, earlier) -> Squares.subset covers earlier) ways then ways
        else (d.(sq), covers) :: ways in
      List.rev (List.fold_left add [] (List.sort nearer places)))

(* Can the men cover the squares [need] of the net round a king on [k] in so many moves in all? With
   more than [exact_men] men: can each square alone be covered by one of them? *)
let rec covered c men k need moves =
  let in_reach man = List.filter (fun (cost, _) -> cost <= moves) (helps c man k) in
  if Squares.is_empty need then true
  else if List.length men > exact_men then
    let open_squares = List.fold_left (fun need (_, covers) -> Squares.diff need covers) need (List.concat_map in_reach men) in
    Squares.is_empty open_squares
  else
    match men with
    | [] -> false
    | man :: others ->
      covered c others k need moves   (* without the first man *)
      || List.exists (fun (cost, covers) ->
          not (Squares.disjoint covers need) && covered c others k (Squares.diff need covers) (moves - cost))
        (in_reach man)

(* Can the net round a king on [k] close, [need] still open: men of the king's own side ([own]) may each
   stand on a flight, with [king_moves] moves left between them and the king; the other side has
   [moves]. *)
let rec closes c men own k need king_moves moves =
  match own with
  | [] -> covered c men k need moves
  | man :: others ->
    closes c men others k need king_moves moves
    || let d = distances c man in
    Squares.exists (fun sq ->
        d.(sq) <= king_moves && closes c men others k (Squares.remove sq need) (king_moves - d.(sq)) moves)
      (Squares.remove k need)

let mate_in_time c men white_to_move plies =
  let first = white_to_move <> c.white in                       (* the side that mates is to move *)
  let moves = (if first then plies + 1 else plies) / 2 in       (* the moves it has *)
  let king_moves = if first then moves - 1 else moves in        (* and the other side *)
  let ours, others = List.partition (fun (man, _) -> is_own man c.white) men in
  let king, own = List.partition (fun (man, _) -> kind man = 'k') ours in
  let d = distances c (List.hd king) in
  moves >= 1
  && List.exists (fun k ->
      d.(k) <= king_moves && not (guarded c (not c.white) k)
      && closes c others own k (net c k) (king_moves - d.(k)) moves)
    squares

let in_time c board white_to_move plies =
  let man sq = if List.mem board.[sq] [ '.'; 'P'; 'p' ] then None else Some (board.[sq], sq) in
  let men = List.filter_map man squares in
  List.exists (exit_in_time c board men white_to_move plies) squares || mate_in_time c men white_to_move plies
