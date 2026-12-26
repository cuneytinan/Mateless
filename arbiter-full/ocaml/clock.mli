(* Mateless's clock bound, in its simplest form. See clock.ml.
   A board is 64 letters, a1 first: the FEN letter of each man, '.' for an empty square. *)

type t

(** The bound for the side asked about, White (true) or Black, on boards with these pawns and these
    men. *)
val make : string -> bool -> t

(** [in_time clock board white_to_move plies]: could a mate of the side asked about, a capture or a pawn
    move come within [plies] plies of this board? False is certain; true is only "perhaps". Asked only
    without castling rights. (No en passant capture stands near the move rule: the pawn has just
    moved.) *)
val in_time : t -> string -> bool -> int -> bool
