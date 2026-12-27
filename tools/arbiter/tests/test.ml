(* Tests mateless.ml on ../positions.tsv, ../games.tsv and ../perft.tsv:
     ocamlopt -O3 -unsafe -inline 200 -o test mateless.mli mateless.ml test.ml && ./test [folder]
   The folder is that of the three files, .. if none is given. *)
open Mateless

let folder = if Array.length Sys.argv > 1 then Sys.argv.(1) else ".."
let wrong = ref 0
let search = start_search ()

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
  let letter i =
    let file = castling_rook p i in
    if file < 0 then "" else String.make 1 (if i < 2 then "ABCDEFGH" else "abcdefgh").[file mod 8] in
  let rooks = String.concat "" (List.init 4 letter) in
  let ep = match en_passant p with
    | -1 -> "-"
    | sq -> Printf.sprintf "%c%d" "abcdefgh".[sq mod 8] ((sq / 8) + 1) in
  Printf.sprintf "%s %s %d" (if rooks = "" then "-" else rooks) ep (halfmove p)

let proof_as proof =
  if proof.proven <> (proof.reason <= c_rules) then "proven and reason disagree"
  else Printf.sprintf "%s %d" reason_names.(proof.reason) proof.moves

(* Plays the move the file writes as e2e4 or e7e8q. *)
let play g m =
  let square i = Char.code m.[i] - Char.code 'a' + (8 * (Char.code m.[i + 1] - Char.code '1')) in
  let kind = if String.length m <= 4 then 0 else match m.[4] with
    | 'q' -> c_queen | 'r' -> c_rook | 'b' -> c_bishop | _ -> c_knight in
  game_play g (square 0) (square 2) kind

let test_position f =
  let mode = String.split_on_char ' ' f.(1) in@FULL@   (* "loose 150": asked under the 75-move rule *)
  let move_rule = match mode with [ _; plies ] -> int_of_string plies | _ -> 0 in@END@
  match read_fen ~strict:(List.hd mode = "strict") f.(0) with
  | exception Invalid_argument why -> check f.(0) "read" f.(2) why
  | p ->
    check f.(0) "read" f.(2) (read_as p);
    if Array.length f > 4 then begin
      check f.(0) "White" f.(3) (proof_as (cannot_be_mated search p true@RULE@));
      check f.(0) "Black" f.(4) (proof_as (cannot_be_mated search p false@RULE@))
    end

let test_game f =
  let check = check f.(0) in
  let g = new_game (read_fen f.(0)) ~fifty_moves:(String.sub f.(1) 0 2 = "50") ~threefold:(f.(1).[3] = '3') in
  if play g "a1a1" then check "a1a1" "refused" "played";
  let reps = Buffer.create 100 and claims = Buffer.create 100 in
  let note () =
    Buffer.add_string reps (string_of_int (repetitions g));
    Buffer.add_char claims (if game_can_claim g then '1' else '0') in
  note ();
  List.iter (fun m -> if play g m then note () else check "move" m "not legal")
    (if f.(2) = "-" then [] else String.split_on_char ' ' f.(2));
  let left = Array.make c_max_moves 0 in
  if result g <> c_ongoing && legal_moves (position g) left > 0 && game_play g (left.(0) land 63) ((left.(0) lsr 6) land 63) 0 then
    check "a move after the end" "refused" "played";
  check "repetitions" f.(3) (Buffer.contents reps);
  check "claims" f.(4) (Buffer.contents claims);
  check "result" f.(5) result_names.(result g);
  check "White down at" f.(6) (string_of_int (down_at g true));
  check "Black down at" f.(7) (string_of_int (down_at g false));
  check "White's flag falls" f.(8) result_names.(game_verdict g true false);
  check "Black resigns" f.(9) result_names.(game_verdict g false true)

let () =
  let positions = read_lines "positions.tsv" and games = read_lines "games.tsv" and perfts = read_lines "perft.tsv" in
  List.iter test_position positions;
  List.iter test_game games;
  List.iter (fun f ->
      check f.(0) "perft" f.(2) (Int64.to_string (perft (read_fen ~strict:false f.(0)) (int_of_string f.(1)))))
    perfts;
  Printf.printf "ocaml: %d positions, %d games, %d perfts, %d wrong\n"
    (List.length positions) (List.length games) (List.length perfts) !wrong;
  exit (if !wrong > 0 then 1 else 0)
