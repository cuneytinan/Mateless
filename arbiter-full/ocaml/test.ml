(* Tests arbiter.ml on ../positions.tsv, ../games.tsv and ../perft.tsv:
     ocamlopt -o test lock.mli lock.ml clock.mli clock.ml arbiter.mli arbiter.ml test.ml && ./test [folder]
   The folder is that of the three files, .. if none is given. *)
open Arbiter

let folder = if Array.length Sys.argv > 1 then Sys.argv.(1) else ".."
let wrong = ref 0

(* One answer against the file's. *)
let check fen what expected got =
  if expected <> got then begin
    incr wrong;
    if !wrong <= 10 then Printf.printf "wrong: %s: %s: expected %s, got %s\n" fen what expected got
  end

(* The lines of a file that are not comments, cut at their tabs. *)
let read_lines name =
  let channel = open_in (Filename.concat folder name) in
  let rec read lines =
    match input_line channel with
    | "" -> read lines
    | line when line.[0] = '#' -> read lines
    | line -> read (Array.of_list (String.split_on_char '\t' line) :: lines)
    | exception End_of_file -> close_in channel; List.rev lines in
  read []

(* What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. *)
let read_as p =
  let letter i = Option.map (fun sq -> String.make 1 (if i < 2 then "ABCDEFGH" else "abcdefgh").[sq mod 8]) in
  let rooks = String.concat "" (List.filter_map Fun.id (List.mapi letter p.rooks)) in
  let ep = match p.en_passant with
    | None -> "-"
    | Some sq -> Printf.sprintf "%c%d" "abcdefgh".[sq mod 8] ((sq / 8) + 1) in
  Printf.sprintf "%s %s %d" (if rooks = "" then "-" else rooks) ep p.halfmove

let proof_as proof =
  let word, proven = match proof.reason with
    | Material -> "material", true
    | Lock -> "lock", true
    | Domino -> "domino", true
    | Stuck -> "stuck", true
    | Deep -> "deep", true
    | Rules -> "rules", true
    | Mate -> "mate", false
    | Horizon -> "horizon", false
    | Budget -> "budget", false in
  if proven <> proof.proven then "proven and reason disagree" else Printf.sprintf "%s %d" word proof.nodes

let read_move m =
  let square i = Char.code m.[i] - Char.code 'a' + (8 * (Char.code m.[i + 1] - Char.code '1')) in
  { source = square 0; target = square 2; promotion = (if String.length m > 4 then Some m.[4] else None) }

let test_position f =
  let mode = String.split_on_char ' ' f.(1) in   (* "loose 150": asked under the 75-move rule *)
  let move_rule = match mode with [ _; plies ] -> int_of_string plies | _ -> 0 in
  match read_fen ~strict:(List.hd mode = "strict") f.(0) with
  | exception Refused why -> check f.(0) "read" f.(2) why
  | p ->
    check f.(0) "read" f.(2) (read_as p);
    if Array.length f > 4 then begin
      check f.(0) "White" f.(3) (proof_as (cannot_be_mated p true ~move_rule));
      check f.(0) "Black" f.(4) (proof_as (cannot_be_mated p false ~move_rule))
    end

let test_game f =
  let check = check f.(0) in
  let start = new_game (read_fen f.(0)) ~fifty_moves:(String.sub f.(1) 0 2 = "50") ~threefold:(f.(1).[3] = '3') in
  if play start (read_move "a1a1") <> None then check "a1a1" "refused" "played";
  let digits g = string_of_int (repetitions g), if can_claim g then "1" else "0" in
  let next (g, reps, claims) m =
    match play g (read_move m) with
    | None -> check "move" m "not legal"; g, reps, claims
    | Some g -> let rep, claim = digits g in g, reps ^ rep, claims ^ claim in
  let moves = if f.(2) = "-" then [] else String.split_on_char ' ' f.(2) in
  let rep, claim = digits start in
  let g, reps, claims = List.fold_left next (start, rep, claim) moves in
  if result g <> "ongoing" && List.exists (fun m -> play g m <> None) (legal_moves (position g)) then
    check "a move after the end" "refused" "played";
  let down white = string_of_int (Option.value (down_at g white) ~default:(-1)) in
  check "repetitions" f.(3) reps;
  check "claims" f.(4) claims;
  check "result" f.(5) (result g);
  check "White down at" f.(6) (down true);
  check "Black down at" f.(7) (down false);
  check "White's flag falls" f.(8) (verdict g true);
  check "Black resigns" f.(9) (verdict g false ~resigns:true)

let () =
  let positions = read_lines "positions.tsv" and games = read_lines "games.tsv" and perfts = read_lines "perft.tsv" in
  List.iter test_position positions;
  List.iter test_game games;
  List.iter (fun f ->
      check f.(0) "perft" f.(2) (string_of_int (perft (read_fen ~strict:false f.(0)) (int_of_string f.(1)))))
    perfts;
  Printf.printf "ocaml: %d positions, %d games, %d perfts, %d wrong\n"
    (List.length positions) (List.length games) (List.length perfts) !wrong;
  exit (if !wrong > 0 then 1 else 0)
