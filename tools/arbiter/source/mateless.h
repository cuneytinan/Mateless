/* Mateless's arbiter@FULL@: can this side still be mated? See mateless.c and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. */
#ifndef MATELESS_H
#define MATELESS_H

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

typedef uint64_t U64;
typedef uint8_t U8;

@EARLY@

/* The memory of the searches: one for each thread, for any number of questions. */
typedef struct Search Search;
Search *search_new(void);
void search_free(Search *s);

/* Reads a FEN. Returns NULL, or why it is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces",
   "promo", "captures" or "checks" (the last five only when strict). The first call fills the tables: with threads,
   read one FEN before they start. */
const char *read_fen(const char *fen, bool strict, Position *p);

/* Writes the legal moves, each from | to << 6 | flags << 12 (a promotion once), into out[MAX_MOVES]; returns how many. */
int legal_moves(const Position *p, int *out);

/* The number of lines of `depth` legal moves. p is the same again at the end. */
U64 perft(Position *p, int depth);

@CAN@
extern const char *const REASON_NAMES[10];   /* "material", "lock", "domino", ... */

@LATE@
extern const char *const RESULT_NAMES[15];   /* each result in words */

/* Starts a game from p. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
   fifty_moves and at threefold repetition with threefold; and at a dead position. */
Game *game_new(const Position *p, bool fifty_moves, bool threefold);
void game_free(Game *g);

/* Plays a move (castling: the king onto its own rook; promotion: QUEEN, ROOK, BISHOP, KNIGHT or 0) and brings the result
   up to date; false when it is not legal or the game is over. */
bool game_play(Game *g, int from, int to, int promotion);

/* May the player to move claim a draw (the 50-move rule or threefold repetition)? */
bool game_can_claim(const Game *g);

/* The result if the flag of White (white = true) or Black falls now, or that side resigns. */
int game_verdict(const Game *g, bool white, bool resigns);

#endif
