/* Mateless's clock bound, in its simplest form. See clock.c and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. */
#ifndef MATELESS_CLOCK_H
#define MATELESS_CLOCK_H

#include <stdbool.h>

typedef struct Clock Clock;

/* The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
   these men (64 letters, a1 first, '.' for an empty square). NULL when there is no memory. */
Clock *clock_new(const char board[64], bool white);
void clock_free(Clock *c);

/* Could a mate of that side, a capture or a pawn move come within `plies` plies of this board? False
   is certain; true is only "perhaps". A capture that leaves the other side unable to mate whatever
   the position does not count. Asked only without castling rights. (No en passant capture stands near
   the move rule: the pawn has just moved.) */
bool clock_in_time(Clock *c, const char board[64], bool white_to_move, int plies);

#endif
