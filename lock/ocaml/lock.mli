(* Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
   and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit
   0 = a1, bit 1 = b1, ..., bit 63 = h8. *)

(** What the lock detector reads from a position. *)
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

(** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. *)
val from_fen : string -> pieces

(** Can White ([white] = true) or Black never be mated, by the lock detector? *)
val cannot_be_mated : pieces -> bool -> bool

(** Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). *)
val never_mated : pieces -> int
