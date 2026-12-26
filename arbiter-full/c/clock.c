/* Mateless's clock bound, in its simplest form.

   Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
   Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
   how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
   first, and the search (arbiter.c) need not look at that position's moves.

   The answer is a lower bound: it never says "too late" of something that can come in time. Every
   man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

     a mate       on some square the king can walk to, one man checks it and the men of the other side
                  together cover every flight the pawns leave open, or a man of its own stands
                  there. Each of them walks to the square it covers its share from.
     a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
     a pawn move  at once, or once the man in front of the pawn has stepped aside.

   The two sides move in turns and either may wait, so the plies follow from the moves each side
   needs. */
#include "clock.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define FAR 255        /* a square a man never reaches */
#define EXACT_MEN 4    /* with more men than this, the cover of a net is counted roughly */

static const int KNIGHT_STEPS[8][2] = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
static const int KING_STEPS[8][2] = {{1, 0}, {1, 1}, {0, 1}, {-1, 1}, {-1, 0}, {-1, -1}, {0, -1}, {1, -1}};   /* odd: diagonal */

/* A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of
   the net). */
typedef struct { int moves, covers; } Help;
typedef struct { int n; Help way[65]; } Helps;

struct Clock {
    char pawns[64];                     /* the board with nothing but its pawns */
    bool white;                         /* the side asked about */
    bool guarded[2][64];                /* the squares White's pawns attack (1), and Black's (0) */
    bool counts[12];                    /* by man (number): does taking such a man leave a mate possible? */
    unsigned char *distance[12][64];    /* by man and square: the moves to every square, once asked */
    Helps *helps[12][64][64];           /* by man, square and the king's square, once asked */
};

static const char MEN[] = "PNBRQKpnbrqk";
static int number(char man) { return (int)(strchr(MEN, man) - MEN); }

static bool is_white(char man) { return man >= 'A' && man <= 'Z'; }
static bool is_own(char man, bool white) { return man != '.' && is_white(man) == white; }
static char kind(char man) { return is_white(man) ? man + ('a' - 'A') : man; }
static bool on_board(int file, int rank) { return file >= 0 && file < 8 && rank >= 0 && rank < 8; }
static int larger(int a, int b) { return a > b ? a : b; }

/* The step i of a man, and whether it has one: a rook goes straight, a bishop diagonally. */
static bool step(char man, int i, int *df, int *dr) {
    char k = kind(man);
    *df = k == 'n' ? KNIGHT_STEPS[i][0] : KING_STEPS[i][0];
    *dr = k == 'n' ? KNIGHT_STEPS[i][1] : KING_STEPS[i][1];
    return !(k == 'r' && i % 2) && !(k == 'b' && i % 2 == 0);
}
static bool walks(char man) { return kind(man) == 'n' || kind(man) == 'k'; }   /* one step at a time */

/* The squares a man attacks: up to the first pawn, which it attacks too. */
static uint64_t attacks(const Clock *c, char man, int from) {
    uint64_t set = 0;
    for (int i = 0, df, dr; i < 8; i++) {
        if (!step(man, i, &df, &dr)) continue;
        for (int f = from % 8 + df, r = from / 8 + dr; on_board(f, r); f += df, r += dr) {
            set |= 1ULL << (8 * r + f);
            if (walks(man) || c->pawns[8 * r + f] != '.') break;
        }
    }
    return set;
}

/* The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
   attacks. */
static const unsigned char *distances(Clock *c, char man, int from) {
    unsigned char *d = c->distance[number(man)][from];
    if (d) return d;
    d = c->distance[number(man)][from] = malloc(64);
    if (!d) abort();
    memset(d, FAR, 64);
    int queue[64], n = 0;
    d[from] = 0;
    queue[n++] = from;
    for (int q = 0; q < n; q++) {
        uint64_t next = attacks(c, man, queue[q]);
        for (int to = 0; to < 64; to++) {
            if (!((next >> to) & 1) || c->pawns[to] != '.' || d[to] != FAR) continue;
            if (kind(man) == 'k' && c->guarded[!is_white(man)][to]) continue;
            d[to] = d[queue[q]] + 1;
            queue[n++] = to;
        }
    }
    return d;
}

/* The plies until one side has made `moves` moves, the last of them ending the line, and the other
   side `others` before it; first: the side that ends the line is to move. */
static int line(int moves, int others, bool first) {
    return first ? 2 * larger(moves, others + 1) - 1 : 2 * larger(moves, others);
}

Clock *clock_new(const char board[64], bool white) {
    Clock *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->white = white;
    int men[12] = {0}, own = 0;   /* the men of each kind; those of the side asked about, its king apart */
    for (int sq = 0; sq < 64; sq++) {
        char man = board[sq];
        if (man != '.') men[number(man)]++;
        if (is_own(man, white) && kind(man) != 'k') own++;
        c->pawns[sq] = kind(man) == 'p' ? man : '.';
        if (kind(man) != 'p') continue;
        int rank = sq / 8 + (is_white(man) ? 1 : -1);
        for (int df = -1; df <= 1; df += 2)
            if (on_board(sq % 8 + df, rank)) c->guarded[is_white(man)][8 * rank + sq % 8 + df] = true;
    }
    /* A capture counts unless it leaves the other side a bare king, or one knight or bishop against
       a bare king. */
    int other = white ? 6 : 0;   /* the first number of the other side's men: pawn, knight, bishop, rook, queen */
    for (int m = 0; m < 12; m++) {
        int left = 0, light = 0;   /* its men left, a king apart, and the knights and bishops of them */
        for (int i = 0; i < 5; i++) {
            int n = men[other + i] - (other + i == m);
            left += n;
            if (i == 1 || i == 2) light += n;
        }
        bool bare = own - is_own(MEN[m], white) == 0;
        c->counts[m] = left > 1 || (left == 1 && !(light == 1 && bare));
    }
    return c;
}

void clock_free(Clock *c) {
    if (!c) return;
    for (int man = 0; man < 12; man++)
        for (int sq = 0; sq < 64; sq++) {
            free(c->distance[man][sq]);
            for (int k = 0; k < 64; k++) free(c->helps[man][sq][k]);
        }
    free(c);
}

/* ---- A capture or a pawn move ---- */

static bool exit_in_time(Clock *c, const char board[64], bool white_to_move, int plies) {
    for (int sq = 0; sq < 64; sq++) {
        char man = board[sq];
        if (man == '.' || kind(man) == 'k') continue;
        bool white = is_white(man), first = white_to_move != white;   /* first: the side that takes it is to move */
        if (kind(man) == 'p') {
            int up = white ? 1 : -1, ahead = sq + 8 * up;
            if (c->pawns[ahead] == '.' && (board[ahead] != '.' || first ? 2 : 1) <= plies) return true;   /* it advances */
            for (int df = -1; df <= 1; df += 2)   /* it takes a pawn */
                if (on_board(sq % 8 + df, 0) && is_own(c->pawns[ahead + df], !white) &&
                    c->counts[number(c->pawns[ahead + df])] && (first ? 2 : 1) <= plies) return true;
        }
        if (!c->counts[number(man)]) continue;
        const unsigned char *own = kind(man) == 'p' ? NULL : distances(c, man, sq);
        for (int from = 0; from < 64; from++) {   /* a man takes it, on the way or on its square */
            if (!is_own(board[from], !white) || kind(board[from]) == 'p') continue;
            const unsigned char *d = distances(c, board[from], from);
            for (int to = 0; to < 64; to++) {
                if (d[to] == FAR) continue;
                if (own && to != from && own[to] != FAR && line(d[to], own[to], first) <= plies) return true;
                if (!own && line(d[to] + 1, 0, first) <= plies && ((attacks(c, board[from], to) >> sq) & 1)) return true;
            }
        }
        for (int to = 0; own && to < 64; to++)   /* a pawn takes it */
            if (c->guarded[!white][to] && own[to] != FAR && line(1, own[to], first) <= plies) return true;
    }
    return false;
}

/* ---- A mate ---- */

/* The squares of the net round a king on k: k itself, then the flights the pawns leave open. */
static int net(const Clock *c, int k, int squares[9]) {
    int n = 0;
    squares[n++] = k;
    for (int i = 0; i < 8; i++) {
        int f = k % 8 + KING_STEPS[i][0], r = k / 8 + KING_STEPS[i][1], to = 8 * r + f;
        if (on_board(f, r) && !is_own(c->pawns[to], c->white) && !c->guarded[!c->white][to]) squares[n++] = to;
    }
    return n;
}

/* The ways a man on `from` can help in the net round a king on k, the fewest moves first; a way that
   covers nothing more than one before it is left out. A king covers nothing from beside the
   other king, so it never gives the check. */
static const Helps *helps(Clock *c, char man, int from, int k) {
    Helps **known = &c->helps[number(man)][from][k];
    if (*known) return *known;
    Helps *h = *known = malloc(sizeof *h);
    if (!h) abort();
    const unsigned char *d = distances(c, man, from);
    int squares[9], size = net(c, k, squares);
    h->n = 0;
    for (int moves = 0; moves < 64; moves++)
        for (int to = 0; to < 64; to++) {
            if (d[to] != moves || to == k) continue;
            if (kind(man) == 'k' && abs(to % 8 - k % 8) <= 1 && abs(to / 8 - k / 8) <= 1) continue;
            uint64_t set = attacks(c, man, to);
            int covers = 0;
            for (int i = 0; i < size; i++) if ((set >> squares[i]) & 1) covers |= 1 << i;
            bool more = true;
            for (int i = 0; i < h->n; i++) if ((covers & ~h->way[i].covers) == 0) more = false;
            if (more && covers) h->way[h->n++] = (Help){moves, covers};
        }
    return h;
}

typedef struct { char man; int square; } Man;

/* Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
   more than EXACT_MEN men: can each square alone be covered by one of them? */
static bool covered(Clock *c, const Man *men, int n, int k, int need, int moves) {
    if (!need) return true;
    if (n > EXACT_MEN) {
        int found = 0;
        for (int j = 0; j < n; j++) {
            const Helps *h = helps(c, men[j].man, men[j].square, k);
            for (int i = 0; i < h->n && h->way[i].moves <= moves; i++) found |= h->way[i].covers;
        }
        return (need & ~found) == 0;
    }
    if (n == 0) return false;
    if (covered(c, men + 1, n - 1, k, need, moves)) return true;   /* without the first man */
    const Helps *h = helps(c, men[0].man, men[0].square, k);
    for (int i = 0; i < h->n && h->way[i].moves <= moves; i++)
        if ((h->way[i].covers & need) && covered(c, men + 1, n - 1, k, need & ~h->way[i].covers, moves - h->way[i].moves)) return true;
    return false;
}

/* Can the net round a king on k close, `need` still open: men of the king's own side may each stand
   on a flight, with king_moves moves left between them and the king; the other side has `moves`. */
static bool closes(Clock *c, const Man *men, int n, const Man *own, int own_n, int k, int need, int king_moves, int moves) {
    if (own_n == 0) return covered(c, men, n, k, need, moves);
    if (closes(c, men, n, own + 1, own_n - 1, k, need, king_moves, moves)) return true;
    const unsigned char *d = distances(c, own->man, own->square);
    int squares[9], size = net(c, k, squares);
    for (int i = 1; i < size; i++)
        if (((need >> i) & 1) && d[squares[i]] <= king_moves &&
            closes(c, men, n, own + 1, own_n - 1, k, need & ~(1 << i), king_moves - d[squares[i]], moves)) return true;
    return false;
}

static bool mate_in_time(Clock *c, const char board[64], bool white_to_move, int plies) {
    bool first = white_to_move != c->white;                   /* the side that mates is to move */
    int moves = first ? (plies + 1) / 2 : plies / 2;          /* the moves it has */
    int king_moves = first ? moves - 1 : moves;               /* and the other side */
    if (moves < 1) return false;
    Man men[64], own[64];
    int n = 0, own_n = 0, king = 0;
    for (int sq = 0; sq < 64; sq++) {
        char man = board[sq];
        if (man == '.' || kind(man) == 'p') continue;
        if (is_own(man, !c->white)) men[n++] = (Man){man, sq};
        else if (kind(man) == 'k') king = sq;
        else own[own_n++] = (Man){man, sq};
    }
    const unsigned char *d = distances(c, c->white ? 'K' : 'k', king);
    for (int k = 0; k < 64; k++) {
        if (d[k] > king_moves || c->guarded[!c->white][k]) continue;
        int squares[9], size = net(c, k, squares);
        if (closes(c, men, n, own, own_n, k, (1 << size) - 1, king_moves - d[k], moves)) return true;
    }
    return false;
}

bool clock_in_time(Clock *c, const char board[64], bool white_to_move, int plies) {
    return exit_in_time(c, board, white_to_move, plies) || mate_in_time(c, board, white_to_move, plies);
}
