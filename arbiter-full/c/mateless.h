/* Mateless's arbiter, full version: can this side still be mated? See mateless.c and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. */
#ifndef MATELESS_H
#define MATELESS_H

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

typedef uint64_t U64;
typedef uint8_t U8;

/* A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square. */
enum { BLACK = 0, WHITE = 8 };
enum { PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6 };
enum { NO_SQUARE = -1 };
enum { MAX_MOVES = 256 };

/* A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook. */
enum { FLAG_CASTLE = 1, FLAG_EN_PASSANT = 2, FLAG_DOUBLE = 4, FLAG_PROMOTION = 8 };

typedef struct {
    U64 bb[16];           /* the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour */
    int side;             /* the side to move */
    int en_passant;       /* the en passant square, only while a legal capture onto it exists */
    int halfmove;         /* plies since the last capture or pawn move */
    int castling;         /* rights: 1 White's king side, 2 its queen side, 4 and 8 Black's */
    U8 board[64];         /* the man on each square */
    U8 rights_at[64];     /* the rights lost when a man leaves or lands on a square */
    U8 castling_rook[4];  /* the square of each right's rook */
} Position;

enum { WORDS = 4 };

/* What a proof rests on, or why there is none. */
enum { MATERIAL = 0, LOCK = 1, DOMINO = 2, STUCK = 3, DEEP = 4, RULES = 5, MATE = 6, HORIZON = 7, BUDGET = 8, NOTHING = 9 };

/* An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played. */
typedef struct { bool proven; int reason, moves; } Proof;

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

/* Can White (white = true) or Black never be mated from p, whatever legal moves are played? move_rule: 0, or the plies
   without a capture or a pawn move at which the game ends by itself (150 or 100). */
Proof cannot_be_mated(Search *s, const Position *p, bool white, int move_rule);
extern const char *const REASON_NAMES[10];   /* "material", "lock", "domino", ... */

/* How a game stands. */
enum {
    ONGOING = 0, WHITE_MATES = 1, BLACK_MATES = 2, STALEMATE = 3, SEVENTY_FIVE_MOVES = 4, FIVEFOLD = 5, DEAD_POSITION = 6,
    WHITE_ON_TIME = 7, BLACK_ON_TIME = 8, WHITE_BY_RESIGNATION = 9, BLACK_BY_RESIGNATION = 10, DRAW_ON_TIME = 11,
    DRAW_ON_RESIGNATION = 12, FIFTY_MOVES = 13, THREEFOLD = 14
};

enum { MAX_HISTORY = 160 };

typedef struct {
    Position position;
    int result;                         /* ONGOING until the game ends */
    int ply;                            /* plies played */
    int repetitions;                    /* how many times the position has occurred */
    int white_down_at, black_down_at;   /* the ply at which each side was proven unable to mate, or -1 */
    bool fifty_moves, threefold;        /* the rules it ends at by itself */
    U64 history[MAX_HISTORY * WORDS];   /* the codes of the positions since the last capture or pawn move */
    int length;
    bool passant_before, check_before;  /* of the position before: did an en passant capture stand, a pawn's check? */
    Search *search;
} Game;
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
