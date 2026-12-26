(* Mateless's arbiter, in its simplest form. See arbiter.ml and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. A side is a bool: true is White. *)

type position = {
  board : string;            (** 64 letters, a1 first: the FEN letter of each man, '.' for an empty square *)
  white_to_move : bool;
  rooks : int option list;   (** the rooks that may still castle: White's king side and queen side, then Black's *)
  en_passant : int option;   (** the en passant square, only while a legal capture onto it exists *)
  halfmove : int;            (** plies since the last capture or pawn move *)
}

type move = {
  source : int;
  target : int;              (** castling is the king's move onto its own rook *)
  promotion : char option;   (** 'q', 'r', 'b' or 'n' *)
}

(** What a proof rests on, or why there is none. *)
type reason =
  | Material | Lock | Domino   (** proven: by the material test, the lock detector, the Domino search, *)
  | Stuck | Deep | Rules       (** the stuck mater, the deep search, the rules *)
  | Mate | Horizon | Budget    (** not proven: the search met a mate, its last ply, or ran out of nodes *)

type proof = {
  proven : bool;             (** the side can never be mated *)
  reason : reason;
  nodes : int;               (** the moves the searches played *)
}

(** Why a FEN is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces, promo, captures or
    checks. *)
exception Refused of string

(** Reads a FEN. Raises [Refused]; the last five reasons only when [strict] (the default). *)
val read_fen : ?strict:bool -> string -> position

(** The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. *)
val legal_moves : position -> move list

(** The position after a legal move. *)
val after_move : position -> move -> position

(** The number of lines of that many legal moves. *)
val perft : position -> int -> int

(** Can White (true) or Black never be mated, whatever legal moves are played? [move_rule]: the plies
    without a capture or a pawn move at which the game ends by itself (150 or 100; 0, the default: it
    does not). *)
val cannot_be_mated : ?move_rule:int -> position -> bool -> proof

type game

(** A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
    [fifty_moves]; and at fivefold repetition, or at threefold with [threefold]. *)
val new_game : ?fifty_moves:bool -> ?threefold:bool -> position -> game

(** The game after a move; [None] when the move is not legal or the game is over. *)
val play : game -> move -> game option

val position : game -> position

(** "ongoing", or how the game ended. *)
val result : game -> string

(** How many times the position has occurred. *)
val repetitions : game -> int

(** The ply at which White (true) or Black was proven unable to mate. *)
val down_at : game -> bool -> int option

(** May the player to move claim a draw (the 50-move rule or threefold repetition)? *)
val can_claim : game -> bool

(** The result if the flag of White (true) or Black falls now, or that side [resigns]. *)
val verdict : ?resigns:bool -> game -> bool -> string
