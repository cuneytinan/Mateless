(* Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because
   the pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a
   64-bit integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. *)

(** What the lock detector reads from a position. *)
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

(** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. *)
val from_fen : string -> pieces

(** Can White ([white] = true) or Black never be mated, by the lock detector? *)
val cannot_be_mated : pieces -> bool -> bool

(** Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). *)
val never_mated : pieces -> int

(** Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    stalemated flagged side. *)
val locked : pieces -> bool -> bool
val stalemated_flagged : pieces -> bool -> bool
