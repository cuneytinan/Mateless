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

/* All the ways of one man in one net. Asked for over and over, so kept, in a chain for clock_free. */
typedef struct Helps {
    struct Helps *before;       /* the one made before it */
    int n;
    Help way[64];               /* the fewest moves first */
    unsigned char cost[512];    /* by set of squares (bits, as in covers): the fewest moves to cover it */
} Helps;

struct Clock {
    char pawns[64];                     /* the board with nothing but its pawns */
    bool white;                         /* the side asked about */
    bool guarded[2][64];                /* the squares White's pawns attack (1), and Black's (0) */
    bool counts[12];                    /* by man (number): does taking such a man leave a mate possible? */
    unsigned char *distance[12][64];    /* by man and square: the moves to every square, once asked */
    uint64_t attacks[12][64];           /* by man and square: the squares it attacks, once asked */
    Helps *helps[12][64][64];           /* by man, square and the king's square, once asked */
    Helps *latest;                      /* the last of them made */
    unsigned char take[12][64][12][64][2];   /* by taker, taken and who is to move: plies_to_take, once asked */
    int net[64][9], size[64];           /* the squares of the net round a king on each square, and how many */
};

/* The men, and the place of each in them. */
static const char MEN[] = "PNBRQKpnbrqk";
static int number(char man) {
    static const unsigned char NUMBER['r' + 1] = {['P'] = 0, ['N'] = 1, ['B'] = 2, ['R'] = 3, ['Q'] = 4, ['K'] = 5,
                                                ['p'] = 6, ['n'] = 7, ['b'] = 8, ['r'] = 9, ['q'] = 10, ['k'] = 11};
    return NUMBER[(int)man];
}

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
static uint64_t attacks(Clock *c, char man, int from) {
    uint64_t set = c->attacks[number(man)][from];
    if (set) return set;
    for (int i = 0, df, dr; i < 8; i++) {
        if (!step(man, i, &df, &dr)) continue;
        for (int f = from % 8 + df, r = from / 8 + dr; on_board(f, r); f += df, r += dr) {
            set |= 1ULL << (8 * r + f);
            if (walks(man) || c->pawns[8 * r + f] != '.') break;
        }
    }
    return c->attacks[number(man)][from] = set;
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

/* The squares of the net round a king on k: k itself, then the flights the pawns leave open. */
static void make_net(Clock *c, int k) {
    int n = 0;
    c->net[k][n++] = k;
    for (int i = 0; i < 8; i++) {
        int f = k % 8 + KING_STEPS[i][0], r = k / 8 + KING_STEPS[i][1], to = 8 * r + f;
        if (on_board(f, r) && !is_own(c->pawns[to], c->white) && !c->guarded[!c->white][to]) c->net[k][n++] = to;
    }
    c->size[k] = n;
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
    for (int k = 0; k < 64; k++) make_net(c, k);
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
        for (int sq = 0; sq < 64; sq++) free(c->distance[man][sq]);
    for (Helps *h = c->latest, *before; h; h = before) {
        before = h->before;
        free(h);
    }
    free(c);
}

/* ---- A capture or a pawn move ---- */

/* The fewest plies until a man on `from` takes the man on sq; first: the taker is to move. A pawn stands
   still; another man may come to meet the taker, on any square but the one it starts from. */
static int plies_to_take(Clock *c, char taker, int from, char man, int sq, bool first) {
    unsigned char *known = &c->take[number(taker)][from][number(man)][sq][first];
    if (*known) return *known;
    const unsigned char *d = distances(c, taker, from), *own = kind(man) == 'p' ? NULL : distances(c, man, sq);
    int fewest = FAR;
    for (int to = 0; to < 64; to++) {
        int plies = FAR;
        if (d[to] == FAR) continue;
        if (!own && ((attacks(c, taker, to) >> sq) & 1)) plies = line(d[to] + 1, 0, first);
        if (own && to != from && own[to] != FAR) plies = line(d[to], own[to], first);
        if (plies < fewest) fewest = plies;
    }
    return *known = (unsigned char)fewest;
}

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
        for (int from = 0; from < 64; from++)   /* a man takes it */
            if (is_own(board[from], !white) && kind(board[from]) != 'p' &&
                plies_to_take(c, board[from], from, man, sq, first) <= plies) return true;
        if (kind(man) == 'p') continue;
        const unsigned char *own = distances(c, man, sq);
        for (int to = 0; to < 64; to++)   /* a pawn takes it */
            if (c->guarded[!white][to] && own[to] != FAR && line(1, own[to], first) <= plies) return true;
    }
    return false;
}

/* ---- A mate ---- */

/* The ways a man on `from` can help in the net round a king on k, the fewest moves first; a way that
   covers nothing more than one before it is left out. A king covers nothing from beside the
   other king, so it never gives the check. */
static const Helps *helps(Clock *c, char man, int from, int k) {
    Helps **known = &c->helps[number(man)][from][k];
    if (*known) return *known;
    Helps *h = *known = malloc(sizeof *h);
    if (!h) abort();
    const unsigned char *d = distances(c, man, from);
    const int *squares = c->net[k], size = c->size[k];
    h->n = 0;
    h->before = c->latest;
    c->latest = h;
    bool any = true;
    for (int moves = 0; any; moves++) {   /* until no square is so many moves away */
        any = false;
        for (int to = 0; to < 64; to++) {
            if (d[to] != moves) continue;
            any = true;
            if (to == k) continue;
            if (kind(man) == 'k' && abs(to % 8 - k % 8) <= 1 && abs(to / 8 - k / 8) <= 1) continue;
            uint64_t set = attacks(c, man, to);
            int covers = 0;
            for (int i = 0; i < size; i++) if ((set >> squares[i]) & 1) covers |= 1 << i;
            bool more = true;
            for (int i = 0; i < h->n; i++) if ((covers & ~h->way[i].covers) == 0) more = false;
            if (more && covers) h->way[h->n++] = (Help){moves, covers};
        }
    }
    /* who covers a set covers all its subsets: from the largest set down, each hands its cost to
       those with one square less */
    memset(h->cost, FAR, sizeof h->cost);
    h->cost[0] = 0;
    for (int i = 0; i < h->n; i++) h->cost[h->way[i].covers] = (unsigned char)h->way[i].moves;
    for (int set = (1 << size) - 1; set > 0; set--)
        for (int i = 0; i < size && h->cost[set] != FAR; i++)
            if (((set >> i) & 1) && h->cost[set] < h->cost[set & ~(1 << i)]) h->cost[set & ~(1 << i)] = h->cost[set];
    return h;
}

typedef struct { char man; int square; } Man;

/* The squares of the net round a king on k that one of the men can cover in so many moves. */
static int in_reach(Clock *c, const Man *men, int n, int k, int moves) {
    int found = 0;
    for (int j = 0; j < n; j++) {
        const Helps *h = helps(c, men[j].man, men[j].square, k);
        for (int i = 0; i < h->n && h->way[i].moves <= moves; i++) found |= h->way[i].covers;
    }
    return found;
}

/* Can the men together cover the squares `need` of the net round a king on k in so many moves in all? */
static bool covered(Clock *c, const Man *men, int n, int k, int need, int moves) {
    if (!need) return true;
    if (n == 0) return false;
    const Helps *h = helps(c, men[0].man, men[0].square, k);
    if (n == 1) return h->cost[need] <= moves;
    if (covered(c, men + 1, n - 1, k, need, moves)) return true;   /* without the first man */
    for (int i = 0; i < h->n && h->way[i].moves <= moves; i++)
        if ((h->way[i].covers & need) &&
            covered(c, men + 1, n - 1, k, need & ~h->way[i].covers, moves - h->way[i].moves)) return true;
    return false;
}

/* Can the net round a king on k close, `need` still open: men of the king's own side may each stand
   on a flight, with king_moves moves left between them and the king; the other side has `moves`,
   and in them each of the squares `found` is in reach of some man. With more than EXACT_MEN men
   that is all that is asked of them. */
static bool closes(Clock *c, const Man *men, int n, const Man *own, int own_n, int k, int need, int king_moves, int moves,
                   int found) {
    if (own_n == 0) return (need & ~found) == 0 && (n > EXACT_MEN || covered(c, men, n, k, need, moves));
    if (closes(c, men, n, own + 1, own_n - 1, k, need, king_moves, moves, found)) return true;
    const unsigned char *d = distances(c, own->man, own->square);
    const int *squares = c->net[k];
    for (int i = 1; i < c->size[k]; i++)
        if (((need >> i) & 1) && d[squares[i]] <= king_moves &&
            closes(c, men, n, own + 1, own_n - 1, k, need & ~(1 << i), king_moves - d[squares[i]], moves, found)) return true;
    return false;
}

/* The more a man reaches, the more ways it has to help. */
static int worth(char man) { return (int)(strchr("knbrq", kind(man)) - "knbrq"); }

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
        if (is_own(man, !c->white)) {   /* the one with the most ways last: covered never goes through the last one's */
            int i = n++;
            for (; i > 0 && worth(men[i - 1].man) > worth(man); i--) men[i] = men[i - 1];
            men[i] = (Man){man, sq};
        } else if (kind(man) == 'k') king = sq;
        else own[own_n++] = (Man){man, sq};
    }
    const unsigned char *d = distances(c, c->white ? 'K' : 'k', king);
    for (int k = 0; k < 64; k++) {
        if (d[k] > king_moves || c->guarded[!c->white][k]) continue;
        int all = (1 << c->size[k]) - 1, found = in_reach(c, men, n, k, moves);
        if (!(found & 1)) continue;   /* no man gives the check */
        if (closes(c, men, n, own, own_n, k, all, king_moves - d[k], moves, found)) return true;
    }
    return false;
}

bool clock_in_time(Clock *c, const char board[64], bool white_to_move, int plies) {
    return exit_in_time(c, board, white_to_move, plies) || mate_in_time(c, board, white_to_move, plies);
}
