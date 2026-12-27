/* Mateless's lock detector, full version. See lock.c and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. A set of squares (a bitboard) is a uint64_t. */
#ifndef MATELESS_LOCK_FULL_H
#define MATELESS_LOCK_FULL_H

#include <stdbool.h>
#include <stdint.h>

/* What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. */
typedef struct {
    uint64_t white_pawns, black_pawns;
    uint64_t white_king, black_king;
    uint64_t white_bishops, black_bishops;
    uint64_t white_knights, black_knights;
    uint64_t white_rooks, black_rooks;
    uint64_t white_queens, black_queens;
    bool white_to_move;
    bool en_passant;      /* the side to move can capture en passant */
    bool white_castles;   /* White has a castling right (its king and that rook in place) */
    bool black_castles;
} Pieces;

/* The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
Pieces lock_from_fen(const char *fen);

/* Can White (white = true) or Black never be mated, by the lock detector? */
bool lock_cannot_be_mated(const Pieces *p, bool white);

/* Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). */
int lock_never_mated(const Pieces *p);

/* Its two halves, for a program that asks them at different times: the lock, and the last rule, the
   stalemated flagged side. */
bool lock_locked(const Pieces *p, bool white);
bool lock_stalemated_flagged(const Pieces *p, bool white);

#endif
