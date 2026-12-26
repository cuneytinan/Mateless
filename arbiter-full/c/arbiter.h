/* Mateless's arbiter, full version, in its simplest form. See arbiter.c and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. */
#ifndef MATELESS_ARBITER_FULL_H
#define MATELESS_ARBITER_FULL_H

#include <stdbool.h>

#define NONE (-1)       /* no square */
#define MAX_MOVES 256   /* more than any position has */

typedef struct {
    char board[64];       /* the FEN letter of the man on each square, '.' when empty */
    bool white_to_move;
    int rooks[4];         /* the rooks that may still castle: White's king side and queen side, then Black's */
    int en_passant;       /* the en passant square, only while a legal capture onto it exists */
    int halfmove;         /* plies since the last capture or pawn move */
} Position;

typedef struct {
    int from, to;         /* castling is the king's move onto its own rook */
    char promotion;       /* 'q', 'r', 'b', 'n', or 0 */
} Move;

/* What a proof rests on, or why there is none. */
typedef enum {
    MATERIAL, LOCK, DOMINO,      /* proven: by the material test, the lock detector, the Domino search */
    STUCK, DEEP, RULES,          /* by the stuck mater, the deep search, the rules */
    MATE, HORIZON, BUDGET        /* not proven: the search met a mate, its last ply, or ran out of nodes */
} Reason;
extern const char *const REASON_NAMES[];   /* "material", "lock", "domino", "stuck", "deep", "rules", ... */

typedef struct {
    bool proven;          /* the side can never be mated */
    Reason reason;
    int nodes;            /* the moves the searches played */
} Proof;

typedef enum {
    ONGOING, WHITE_MATES, BLACK_MATES, STALEMATE, SEVENTY_FIVE_MOVES, FIVEFOLD, DEAD_POSITION,
    WHITE_ON_TIME, BLACK_ON_TIME, WHITE_BY_RESIGNATION, BLACK_BY_RESIGNATION, DRAW_ON_TIME,
    DRAW_ON_RESIGNATION, FIFTY_MOVES, THREEFOLD
} Result;
extern const char *const RESULT_NAMES[];   /* each result in words */

typedef struct {
    Position position;
    Result result;                      /* ONGOING until the game ends */
    int ply;                            /* plies played */
    int repetitions;                    /* how many times the position has occurred */
    int white_down_at, black_down_at;   /* the ply at which each side was proven unable to mate, or NONE */
    bool fifty_moves, threefold;        /* the rules the game ends at by itself (game_start) */
    Position history[151];              /* the positions since the last capture or pawn move */
    int length;
} Game;

/* Reads a FEN. Returns NULL, or why it is refused: "syntax", "kings", "pawnrank", "oppcheck",
   "pawns", "pieces", "promo", "captures" or "checks" (the last five only when strict). */
const char *read_fen(const char *fen, bool strict, Position *p);

/* The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. */
int legal_moves(const Position *p, Move moves[MAX_MOVES]);

/* The position after a legal move. */
Position after_move(const Position *p, Move m);

/* The number of lines of `depth` legal moves. */
long long perft(const Position *p, int depth);

/* Can White (white = true) or Black never be mated, whatever legal moves are played? move_rule: 0, or
   the plies without a capture or a pawn move at which the game ends by itself (150 or 100). */
Proof cannot_be_mated(const Position *p, bool white, int move_rule);

/* A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
   fifty_moves; and at fivefold repetition, or at threefold with threefold. */
void game_start(Game *g, const Position *p, bool fifty_moves, bool threefold);

/* Plays a move and brings the result up to date; false when it is not legal or the game is over. */
bool game_play(Game *g, Move m);

/* May the player to move claim a draw (the 50-move rule or threefold repetition)? */
bool game_can_claim(const Game *g);

/* The result if the flag of White (white = true) or Black falls now, or that side resigns. */
Result game_verdict(const Game *g, bool white, bool resigns);

#endif
