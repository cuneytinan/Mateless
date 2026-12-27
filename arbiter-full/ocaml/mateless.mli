(* Mateless's arbiter, full version: can this side still be mated? See ../README.md. *)

type position

(* Reads a FEN. Raises Invalid_argument with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo",
   "captures" or "checks" (the last five only when strict, which it is unless told otherwise). *)
val read_fen : ?strict:bool -> string -> position

(* The square of the rook of a castling right (0 to 3: White's king side, its queen side, Black's the same), or -1 without the
   right; the en passant square, or -1; the plies since the last capture or pawn move. Squares are numbered from a1 = 0. *)
val castling_rook : position -> int -> int
val en_passant : position -> int
val halfmove : position -> int

(* The kinds of men, for a promotion. *)
val c_queen : int
val c_knight : int
val c_rook : int
val c_bishop : int

(* Writes the legal moves into an array of at least c_max_moves and returns how many there are. A move is
   from | to << 6 | special << 12, special being the kind promoted to. Castling is written as the king onto its rook. *)
val c_max_moves : int
val legal_moves : position -> int array -> int
val perft : position -> int -> int64

type proof = {
  mutable proven : bool;   (* this side cannot be mated any more *)
  mutable reason : int;    (* the test that decided; the reasons up to c_rules are proofs *)
  mutable moves : int;     (* how many moves the searches made *)
}
val c_rules : int
val reason_names : string array

(* The memory of the searches: make one and keep it, it is large. *)
type search
val start_search : unit -> search

(* Can this side still be mated? With a move rule (150 plies: the 75-move rule), only mates before it count. *)
val cannot_be_mated : search -> position -> bool -> int -> proof

(* A game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves and at
   threefold repetition with threefold; and at a dead position. *)
type game
val new_game : ?fifty_moves:bool -> ?threefold:bool -> position -> game
(* Plays a move, promotion being the kind or 0. False when it is not legal or the game is over. *)
val game_play : game -> int -> int -> int -> bool
(* May the side to move claim a draw? *)
val game_can_claim : game -> bool
(* The result when this side's flag falls, or when it resigns. *)
val game_verdict : game -> bool -> bool -> int
val position : game -> position
val c_ongoing : int
val result : game -> int
val result_names : string array
(* How many times the position has occurred; the ply at which a side was proven unable to mate, or -1. *)
val repetitions : game -> int
val down_at : game -> bool -> int
