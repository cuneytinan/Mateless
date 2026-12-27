#if FULL
/* ==== 9. The stuck mater and the stalemated side, move by move ==== */

/* With the side asked about to move and a mater of a king and pawns: does every legal move of that side
   leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
   mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
   whatever the mater plays, the side asked about (a king and pawns) is stalemated. */

/* Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
   behind a double step just made (64: none). An en passant capture counts even where a pin along
   the rank forbids it, so "none" is always right. */
static bool can_move(const U64 *b, int mover, int en_passant) {
    int other = mover ^ WHITE;
    bool white = mover == WHITE;
    U64 pawns = b[mover | PAWN], king = b[mover | KING], occ = b[WHITE] | b[BLACK];
    int k = lsb(king);
    U64 steps = king_from[k] & ~b[mover];
    if (steps != 0 && (steps & ~attacks_of(b, other, occ & ~king)) != 0) return true;
    if (pawns == 0) return false;
    U64 bishops = b[other | BISHOP] | b[other | QUEEN], rooks = b[other | ROOK] | b[other | QUEEN];
    U64 checking = (pawn_hits(king, white) & b[other | PAWN]) | (knight_from[k] & b[other | KNIGHT]) |
                   sliders_on(k, occ, bishops, rooks);
    if (several(checking)) return false;
    U64 evade = checking == 0 ? ALL : squares_between(k, lsb(checking)) | checking;
    U64 pinned = 0, snipers = snipers_on(k, bishops, rooks);
    while (snipers != 0) {
        U64 on_line = squares_between(k, lsb(snipers)) & occ;
        snipers &= snipers - 1;
        if (on_line != 0 && !several(on_line)) pinned |= on_line & pawns;
    }
    U64 passant = en_passant < 64 ? bit(en_passant) : 0;
    while (pawns != 0) {
        int from = lsb(pawns);
        U64 pawn = bit(from), one = ahead(pawn, white) & ~occ;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ, hits = pawn_hits(pawn, white);
        U64 line = (pinned & pawn) != 0 ? line_through(k, from) : ALL;
        U64 capture = hits & passant & line;
        pawns &= pawns - 1;
        if (((one | two | (hits & b[other])) & line & evade) != 0) return true;
        /* an en passant capture answers the check of the pawn it takes too */
        if (capture != 0 && (checking == 0 || ((ahead(capture, !white) & checking) | (evade & capture)) != 0)) return true;
    }
    return false;
}

/* After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
   a legal move? With quiet, a move that gives check counts as one that leaves it a move. */
static bool leaves_a_move(const U64 *b, int side, int from, int to, int kind, int now, bool two, bool en_passant, bool quiet) {
    int mater = side ^ WHITE;
    U64 after[16], t = bit(to), taken = en_passant ? ahead(t, mater == WHITE) : t & b[mater];
    for (int i = 0; i < 16; i++) after[i] = b[i];
    after[side | kind] ^= bit(from);
    after[side] ^= bit(from) | t;
    after[mater | PAWN] &= ~taken;
    after[mater] &= ~taken;
    after[side | now] |= t;
    if (can_move(after, mater, two ? (from + to) >> 1 : 64)) return true;
    return quiet && (attacks_of(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0;
}

/* Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
   quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
   (false) with a castling right of side's, or where no single move can mend what is open. */
static const U8 PIECE_KINDS[4] = {KNIGHT, BISHOP, ROOK, QUEEN};
static bool every_move_sticks(const U64 *b, int side, int castling, int en_passant, bool quiet, bool none_is_right) {
    int mater = side ^ WHITE;
    bool white = side == WHITE;
    U64 enemy_pawns = b[mater | PAWN], enemy_king = b[mater | KING], own = b[side], king = b[side | KING], occ = b[WHITE] | b[BLACK];
    if (b[mater] != (enemy_pawns | enemy_king)) return false;
    if ((castling & (white ? 3 : 12)) != 0) return false;
    U64 enemy_hits = pawn_hits(enemy_pawns, !white);
    if (!quiet && (several(ahead(enemy_pawns, !white) & ~occ) || several(enemy_hits & own))) return false;
    U64 checking = pawn_hits(king, white) & enemy_pawns;
    bool check = checking != 0, twice = several(checking), any = false;
    if (twice && !quiet) return false;
    U64 allowed = !check ? ALL : twice ? 0 : checking;   /* in check: the king's steps, and taking the checking pawn */
    int k = lsb(king);
    U64 targets = king_from[k] & ~own & ~enemy_hits & ~king_from[lsb(enemy_king)];
    while (targets != 0) {
        any = true;
        if (leaves_a_move(b, side, k, lsb(targets), KING, KING, false, false, quiet)) return false;
        targets &= targets - 1;
    }
    for (int i = 0; i < 4; i++) {
        int kind = PIECE_KINDS[i];
        U64 pieces = b[side | kind];
        while (pieces != 0) {
            int from = lsb(pieces);
            pieces &= pieces - 1;
            targets = 0;
            if (kind == KNIGHT) targets = knight_from[from];
            if (kind == BISHOP || kind == QUEEN) targets |= bishop_from(from, occ);
            if (kind == ROOK || kind == QUEEN) targets |= rook_from(from, occ);
            targets &= ~own & allowed;
            while (targets != 0) {
                any = true;
                if (leaves_a_move(b, side, from, lsb(targets), kind, kind, false, false, quiet)) return false;
                targets &= targets - 1;
            }
        }
    }
    U64 passant = en_passant == NO_SQUARE ? 0 : bit(en_passant), pawns = b[side | PAWN];
    if (check && (twice || (ahead(passant, !white) & checking) == 0)) passant = 0;
    while (pawns != 0) {
        int from = lsb(pawns);
        U64 hits = pawn_hits(bit(from), white), one = check ? 0 : ahead(bit(from), white) & ~occ;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        pawns &= pawns - 1;
        targets = one | two | (hits & b[mater] & allowed) | (hits & passant);
        while (targets != 0) {
            int to = lsb(targets);
            any = true;
            targets &= targets - 1;
            if (to < 8 || to > 55) {
                for (int i = 0; i < 4; i++) if (leaves_a_move(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)) return false;
            } else if (leaves_a_move(b, side, from, to, PAWN, PAWN, (two & bit(to)) != 0, (hits & passant & bit(to)) != 0, quiet)) {
                return false;
            }
        }
    }
    return any || (quiet ? none_is_right : !check);
}

/* The stuck mater, for the side to move. */
static bool stuck_mater(const Position *p, int flagged) {
    return p->side == flagged && every_move_sticks(p->bb, flagged, p->castling, p->en_passant, false, true);
}

/* The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
   has none or more than one. */
static int only_move(const U64 *b, int side) {
    int other = side ^ WHITE, move = -1;
    bool white = side == WHITE;
    U64 pawns = b[side | PAWN], king = b[side | KING], occ = b[WHITE] | b[BLACK];
    int k = lsb(king);
    U64 steps = king_from[k] & ~b[side];
    if (steps != 0) steps &= ~attacks_of(b, other, occ & ~king);
    if (several(steps)) return -1;
    if (steps != 0) move = k | lsb(steps) << 6;
    U64 bishops = b[other | BISHOP] | b[other | QUEEN], rooks = b[other | ROOK] | b[other | QUEEN];
    U64 checking = (pawn_hits(king, white) & b[other | PAWN]) | (knight_from[k] & b[other | KNIGHT]) |
                   sliders_on(k, occ, bishops, rooks);
    if (several(checking)) return move;
    U64 evade = checking == 0 ? ALL : squares_between(k, lsb(checking)) | checking;
    U64 pinned = 0, snipers = snipers_on(k, bishops, rooks);
    while (snipers != 0) {
        U64 on_line = squares_between(k, lsb(snipers)) & occ;
        snipers &= snipers - 1;
        if (on_line != 0 && !several(on_line)) pinned |= on_line & pawns;
    }
    while (pawns != 0) {
        int from = lsb(pawns);
        U64 pawn = bit(from), one = ahead(pawn, white) & ~occ;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        U64 targets = (one | two | (pawn_hits(pawn, white) & b[other])) & evade;
        pawns &= pawns - 1;
        if ((pinned & pawn) != 0) targets &= line_through(k, from);
        if (targets == 0) continue;
        if (move >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0) return -1;   /* a promotion is four moves */
        move = from | lsb(targets) << 6;
    }
    return move;
}

/* The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
   moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
   en passant right. */
static bool stalemated_on(const U64 *b, int side, int castling, int flagged) {
    int mater = flagged ^ WHITE;
    if (b[flagged] != (b[flagged | PAWN] | b[flagged | KING])) return false;
    if ((b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0) return false;
    if (side == mater) return every_move_sticks(b, mater, castling, NO_SQUARE, true, false);
    int move = only_move(b, flagged);
    if (move < 0) return false;
    int from = move & 63, to = move >> 6;
    U64 f = bit(from), t = bit(to), after[16];
    for (int i = 0; i < 16; i++) after[i] = b[i];
    after[mater | PAWN] &= ~t;
    after[mater | BISHOP] &= ~t;
    after[mater] &= ~t;
    after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t;
    after[flagged] ^= f | t;
    bool two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16);
    return every_move_sticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
}
static bool stalemated_side(const Position *p, int flagged) {
    return p->en_passant == NO_SQUARE && stalemated_on(p->bb, p->side, p->castling, flagged);
}
/* Of the sides in ask not yet in proven, those it proves, with proven. */
static int stalemated_sides(const Position *p, int ask, int proven) {
    int open = ask & ~proven;
    if ((open & ASK_WHITE) != 0 && stalemated_side(p, WHITE)) proven |= ASK_WHITE;
    if ((open & ASK_BLACK) != 0 && stalemated_side(p, BLACK)) proven |= ASK_BLACK;
    return proven;
}

/* ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ==== */

/* Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
   men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
   (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
   as if only the pawns stood on the board, and the king asked about helps. */
enum { MAX_LEFT = 40, LEVELS = 21, FAR = 63, EXACT_MEN = 4, MAX_PLACES = 8192 };

/* The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
   on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits. */
enum { MATER_KING = 7, OTHER_KING = 0 };

/* The region of one pawn structure and one mater. */
typedef struct {
    bool started;
    U64 wp, bp;             /* the pawns */
    int mater, helpers;     /* helpers: how many men besides the king the side asked about has */
    U64 kings;              /* where the king asked about may stand */
    int depth;              /* the tables go this many moves deep */
    int stamp;              /* what is stamped lower belongs to a region before this one */
    int *made;              /* [index * 64 + square]: the stamp of the man's rows of tables */
    U64 *reach;             /* [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves */
    U64 *hits;              /* and what it may then attack */
    U64 *attack;            /* [index * 64 + square]: what it attacks from there */
    U8 *moves;              /* [(index * 64 + from) * 64 + to]: the moves it needs, or FAR */
    U8 *slot;               /* [k * 64 + square]: the square's number in the net on k */
    U8 *flight;             /* [k * 9 + number]: the other way round */
    U64 *net;               /* [k]: the squares of the net on k */
    int *whole;             /* [k]: the mask of them all */
    int *front_at;          /* [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below first_front */
    int *fronts;            /* lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1 */
    int first_front, fronts_used, fronts_size;
    U64 *places;            /* the placements of the mater's men met so far, each PLACE words: its code, the kings' squares
                               looked at, and those where no mate can come */
    int *place_slots;       /* their hash table: first_place + number, or less for a free slot */
    int first_place, places_used, places_size;
    int *gap_at;            /* [placement * 64 + k]: where in gaps the list for a mate on k begins */
    int *gaps;              /* lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1 */
    int gaps_used, gaps_size;
} Region;
enum { PLACE = 5 };

static void region_start(Region *r) {
    r->started = true;
    r->mater = -1;
    r->stamp = 0;
    r->made = new_int(512);
    r->reach = new_u64(512 * LEVELS);
    r->hits = new_u64(512 * LEVELS);
    r->attack = new_u64(512);
    r->moves = new_u8(512 * 64);
    r->slot = new_u8(4096);
    r->flight = new_u8(64 * 9);
    r->net = new_u64(64);
    r->whole = new_int(64);
    r->front_at = new_int(512 * 64);
    r->fronts_used = 1;
    r->fronts_size = 4096;
    r->fronts = new_int(r->fronts_size);
    r->first_place = 1;
    r->places_used = 0;
    r->places_size = 256;
    r->places = new_u64(PLACE * r->places_size);
    r->place_slots = new_int(2 * r->places_size);
    r->gap_at = new_int(64 * r->places_size);
    r->gaps_size = 4096;
    r->gaps = new_int(r->gaps_size);
}

static void forget_places(Region *r) {
    r->first_place += r->places_used;
    r->places_used = 0;
    r->gaps_used = 0;
    if (r->first_place < 0x40000000) return;
    r->first_place = 1;
    for (int i = 0; i < 2 * r->places_size; i++) r->place_slots[i] = 0;
}

/* The region of the pawns wp and bp, with nothing in its tables yet. */
static void region_open(Region *r, U64 wp, U64 bp, int mater, int helpers, int depth) {
    U64 mater_hits = mater == WHITE ? pawn_hits(wp, true) : pawn_hits(bp, false), own = mater == WHITE ? bp : wp;
    r->wp = wp;
    r->bp = bp;
    r->mater = mater;
    r->helpers = helpers;
    r->depth = depth;
    r->kings = ~(wp | bp | mater_hits);
    r->stamp++;
    if (r->fronts_used > 1000000) {
        for (int i = 0; i < 512 * 64; i++) r->front_at[i] = 0;
        r->fronts_used = 1;
    }
    r->first_front = r->fronts_used;
    U64 rest = r->kings;
    while (rest != 0) {
        int k = lsb(rest), n = 1;
        U64 flights = king_from[k] & ~own & ~mater_hits;
        rest &= rest - 1;
        r->net[k] = flights | bit(k);
        r->slot[k * 64 + k] = 0;
        r->flight[k * 9] = (U8)k;
        while (flights != 0) {
            int sq = lsb(flights);
            flights &= flights - 1;
            r->slot[k * 64 + sq] = (U8)n;
            r->flight[k * 9 + n] = (U8)sq;
            n++;
        }
        r->whole[k] = (1 << n) - 1;
    }
    for (int sq = 0; sq < 64; sq++) {   /* what each man attacks, the pawns alone on the board */
        U64 rook = rook_from(sq, wp | bp), bishop = bishop_from(sq, wp | bp);
        r->attack[OTHER_KING * 64 + sq] = king_from[sq];
        r->attack[MATER_KING * 64 + sq] = king_from[sq];
        r->attack[KNIGHT * 64 + sq] = knight_from[sq];
        r->attack[BISHOP * 64 + sq] = bishop;
        r->attack[ROOK * 64 + sq] = rook;
        r->attack[QUEEN * 64 + sq] = rook | bishop;
    }
    forget_places(r);
}

INLINE bool rows_made(const Region *r, int row) { return r->made[row] == r->stamp; }
/* The rows of the tables for one man (index, on sq): the walk from its square, move by move. */
static void make_rows(Region *r, int index, int sq) {
    int from = index * 64 + sq;
    U64 open = ~(r->wp | r->bp), seen = bit(sq), hits = r->attack[from];
    r->made[from] = r->stamp;
    if (index == MATER_KING || index == OTHER_KING) {   /* a king never steps where a pawn attacks */
        bool white = (index == MATER_KING) == (r->mater == WHITE);
        open &= ~(white ? pawn_hits(r->bp, false) : pawn_hits(r->wp, true));
    }
    for (int to = 0; to < 64; to++) r->moves[from * 64 + to] = FAR;
    r->moves[from * 64 + sq] = 0;
    r->reach[from * LEVELS] = seen;
    r->hits[from * LEVELS] = hits;
    for (int m = 1; m <= r->depth; m++) {
        U64 fresh = hits & open & ~seen;
        seen |= fresh;
        while (fresh != 0) {
            int to = lsb(fresh);
            fresh &= fresh - 1;
            hits |= r->attack[index * 64 + to];
            r->moves[from * 64 + to] = (U8)m;
        }
        r->reach[from * LEVELS + m] = seen;
        r->hits[from * LEVELS + m] = hits;
    }
}

/* The ways of one man (index, on sq) to cover squares of the net on k, none better than another. */
static int make_front(Region *r, int index, int sq, int k) {
    if (r->fronts_used + 600 > r->fronts_size) {
        r->fronts = grow_int(r->fronts, r->fronts_size, 2 * r->fronts_size);
        r->fronts_size *= 2;
    }
    int at = r->fronts_used, end = at + 1, all = 0, from = (index * 64 + sq) * LEVELS;
    /* a man never stands on k, and the mater's king neither gives the check nor stands next to k */
    U64 net = index == MATER_KING ? r->net[k] & ~bit(k) : r->net[k], before = 0;
    U64 useful = 0, rest = net;   /* the squares it covers something from */
    while (rest != 0) {
        useful |= r->attack[index * 64 + lsb(rest)];
        rest &= rest - 1;
    }
    useful &= index == MATER_KING ? ~king_from[k] & ~bit(k) : ~bit(k);
    for (int m = 0; m <= r->depth; m++) {
        U64 squares = r->reach[from + m] & ~before & useful;
        before = r->reach[from + m];
        while (squares != 0) {
            U64 w = r->attack[index * 64 + lsb(squares)] & net;
            int mask = 0;
            squares &= squares - 1;
            while (w != 0) {
                mask |= 1 << r->slot[k * 64 + lsb(w)];
                w &= w - 1;
            }
            bool useless = false;
            for (int i = at + 1; i < end; i++) if ((r->fronts[i] & mask) == mask) useless = true;
            if (useless) continue;
            int kept = at + 1;   /* drop the ways of the same cost that cover less */
            for (int i = at + 1; i < end; i++) {
                int way = r->fronts[i];
                if (way >> 9 == m && (way & 511 & ~mask) == 0) continue;
                r->fronts[kept] = way;
                kept++;
            }
            r->fronts[kept] = m << 9 | mask;
            end = kept + 1;
            all |= mask;
        }
    }
    r->fronts[at] = all;
    r->fronts[end] = -1;
    r->fronts_used = end + 1;
    r->front_at[(index * 64 + sq) * 64 + k] = at;
    return at;
}

/* The searches under a move rule (section 11 has the others): one region at a time. */
typedef struct {
    Region regions[2];                 /* the last region of each mater: 0 Black, 1 White */
    Region *region;
    int mater_index[16], mater_square[16], mater_men;       /* the men on the board now, but the pawns */
    int helper_index[16], helper_square[16], helpers, king;
    U64 pushes[2], pawns_hit[2], prey[2];   /* by colour: where its pawns can step, what they attack, the pawns worth taking */
    bool pawn_takes[2], victim[16];         /* can one of its pawns take a pawn; is a man worth taking */
    int found[256], found_count, limit;     /* the list being made; no way of this many moves or more can add to it */
    int front[16], beyond[17];              /* the men's fronts, and all that the men from each on can cover */
} Clock;

/* Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered. */
static void add_gap(Clock *c, int cost, int open) {
    int n = 0;
    for (int i = 0; i < c->found_count; i++) if (c->found[i] >> 9 <= cost && (c->found[i] & 511 & ~open) == 0) return;
    for (int i = 0; i < c->found_count; i++) {
        int gap = c->found[i];
        if (gap >> 9 >= cost && (open & ~gap) == 0) continue;
        c->found[n] = gap;
        n++;
    }
    c->found[n] = cost << 9 | open;
    c->found_count = n + 1;
    if (open == 0) c->limit = cost;
}

/* Can `open` be left to the helpers? Not the king's own square, and one of them for each square. */
INLINE bool may_leave(const Clock *c, int open) { return (open & 1) == 0 && bits_in[open] <= c->helpers; }

/* Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`. */
static void cover_net(Clock *c, int whole, int j, int cost, int covered) {
    const int *fronts = c->region->fronts;
    int best = whole & ~(covered | c->beyond[j]), i = c->front[j] + 1;
    if (!may_leave(c, best)) return;
    for (int f = 0; f < c->found_count; f++) if (c->found[f] >> 9 <= cost && (c->found[f] & 511 & ~best) == 0) return;
    if (j == c->mater_men - 1) {
        if (may_leave(c, whole & ~covered)) add_gap(c, cost, whole & ~covered);
        while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c->limit) {
            int open = whole & ~(covered | fronts[i]);
            if (may_leave(c, open)) add_gap(c, cost + (fronts[i] >> 9), open);
            i++;
        }
        return;
    }
    cover_net(c, whole, j + 1, cost, covered);
    while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c->limit) {
        cover_net(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511));
        i++;
    }
}

/* Makes the list for a mate on k with the mater's men where they stand: false when it is empty. */
static bool make_gaps(Clock *c, int place, int k) {
    Region *r = c->region;
    int whole = r->whole[k];
    c->found_count = 0;
    c->limit = r->depth + 1;
    c->beyond[c->mater_men] = 0;
    for (int j = c->mater_men - 1; j >= 0; j--) {
        int at = r->front_at[(c->mater_index[j] * 64 + c->mater_square[j]) * 64 + k];
        if (at < r->first_front) at = make_front(r, c->mater_index[j], c->mater_square[j], k);
        c->front[j] = at;
        c->beyond[j] = c->beyond[j + 1] | r->fronts[at];
    }
    if (c->mater_men <= EXACT_MEN) {
        cover_net(c, whole, 0, 0, 0);
    } else {   /* with more men each square is counted alone: covered once some man covers it */
        for (int m = 0; m <= r->depth; m++) {
            int open = whole;
            for (int j = 0; j < c->mater_men; j++) {
                int i = c->front[j] + 1;
                while (r->fronts[i] >= 0 && r->fronts[i] >> 9 <= m) {
                    open &= ~r->fronts[i];
                    i++;
                }
            }
            if (may_leave(c, open)) add_gap(c, m, open);
        }
    }
    if (c->found_count == 0) return false;
    if (r->gaps_used + 257 > r->gaps_size) {
        r->gaps = grow_int(r->gaps, r->gaps_size, 2 * r->gaps_size);
        r->gaps_size *= 2;
    }
    r->gap_at[place * 64 + k] = r->gaps_used;
    for (int i = 0; i < c->found_count; i++) {   /* the cheapest first */
        int gap = c->found[i], j = r->gaps_used + i;
        while (j > r->gaps_used && r->gaps[j - 1] > gap) {
            r->gaps[j] = r->gaps[j - 1];
            j--;
        }
        r->gaps[j] = gap;
    }
    r->gaps_used += c->found_count;
    r->gaps[r->gaps_used] = -1;
    r->gaps_used++;
    return true;
}

INLINE int place_hash(U64 a, U64 b, U64 c) {
    return (int)(multiply(a ^ ((b << 21) | (b >> 43)) ^ ((c << 42) | (c >> 22)), 0x9E3779B97F4A7C15ULL) >> 33);
}

/* The number of the placement of the mater's men. */
static int find_place(Region *r, U64 a, U64 b, U64 c) {
    int last = 2 * r->places_size - 1;
    int slot = place_hash(a, b, c) & last;
    while (r->place_slots[slot] >= r->first_place) {
        int number = r->place_slots[slot] - r->first_place, i = PLACE * number;
        if (r->places[i] == a && r->places[i + 1] == b && r->places[i + 2] == c) return number;
        slot = (slot + 1) & last;
    }
    if (r->places_used == r->places_size) {
        if (r->places_size == MAX_PLACES) {
            forget_places(r);
        } else {
            int size = r->places_size;
            drop_int(r->place_slots);
            r->places_size = 2 * size;
            r->places = grow_u64(r->places, PLACE * size, 2 * PLACE * size);
            r->gap_at = grow_int(r->gap_at, 64 * size, 128 * size);
            r->place_slots = new_int(4 * size);
            last = 4 * size - 1;
            for (int i = 0; i < size; i++) {
                U64 x = r->places[PLACE * i], y = r->places[PLACE * i + 1], z = r->places[PLACE * i + 2];
                slot = place_hash(x, y, z) & last;
                while (r->place_slots[slot] != 0) slot = (slot + 1) & last;
                r->place_slots[slot] = r->first_place + i;
            }
        }
        return find_place(r, a, b, c);
    }
    int place = r->places_used, at = PLACE * place;
    r->places[at] = a;
    r->places[at + 1] = b;
    r->places[at + 2] = c;
    r->places[at + 3] = 0;
    r->places[at + 4] = 0;
    r->place_slots[slot] = r->first_place + place;
    r->places_used++;
    return place;
}

/* Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all? */
static bool helpers_stand(const Clock *c, int k, int open, int used, int moves) {
    if (open == 0) return true;
    const Region *r = c->region;
    int number = lsb((U64)open), sq = r->flight[k * 9 + number];
    for (int j = 0; j < c->helpers; j++) {
        int need = r->moves[(c->helper_index[j] * 64 + c->helper_square[j]) * 64 + sq];
        if (((used >> j) & 1) == 0 && need <= moves && helpers_stand(c, k, open & (open - 1), used | 1 << j, moves - need)) return true;
    }
    return false;
}

/* Can the side asked about be mated within `left` plies? */
static bool mate_in_time(Clock *c, const Position *p, int left) {
    Region *r = c->region;
    bool mater_moves = p->side == r->mater;
    int most = mater_moves ? (left + 1) >> 1 : left >> 1, own = mater_moves ? most - 1 : most;   /* the moves each side has */
    if (most < 1) return false;
    U64 checks = 0, covered = 0;   /* the squares some man may attack by then: any but the king, any */
    for (int j = 0; j < c->mater_men; j++) {
        U64 hits = r->hits[(c->mater_index[j] * 64 + c->mater_square[j]) * LEVELS + most];
        if (c->mater_index[j] != MATER_KING) checks |= hits;
        covered |= hits;
    }
    U64 squares = r->reach[c->king * LEVELS + own] & r->kings & checks;
    if (squares == 0) return false;
    const U64 *b = p->bb;
    int m = r->mater;
    U64 queens = b[m | QUEEN], rooks = b[m | ROOK], bishops = b[m | BISHOP], knights = b[m | KNIGHT], king = b[m | KING];
    int place = find_place(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king), at = PLACE * place;
    squares &= ~r->places[at + 4];
    while (squares != 0) {
        int k = lsb(squares);
        U64 open = r->net[k] & ~covered;
        squares &= squares - 1;
        if (open != 0 && (c->helpers == 0 || (several(open) && count(open) > c->helpers))) continue;
        if ((r->places[at + 3] & bit(k)) == 0) {
            r->places[at + 3] |= bit(k);
            if (!make_gaps(c, place, k)) r->places[at + 4] |= bit(k);
        }
        if ((r->places[at + 4] & bit(k)) != 0) continue;
        int i = r->gap_at[place * 64 + k], spare = own - r->moves[c->king * 64 + k];
        while (r->gaps[i] >= 0 && r->gaps[i] >> 9 <= most) {
            if (helpers_stand(c, k, r->gaps[i] & 511, 0, spare)) return true;
            i++;
        }
    }
    return false;
}

/* Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies? */
static bool exit_in_time(const Clock *c, const Position *p, int left) {
    const Region *r = c->region;
    int us = p->side >> 3;
    if (p->en_passant != NO_SQUARE) return true;
    if (left >= 2 && ((c->pushes[0] | c->pushes[1]) != 0 || c->pawn_takes[0] || c->pawn_takes[1])) return true;
    if ((c->pushes[us] & ~occupied(p)) != 0 || c->pawn_takes[us]) return true;
    for (int by = 0; by < 2; by++) {
        /* the moves of the side that takes, and those of the other one before the last of them */
        int most = by == us ? (left + 1) >> 1 : left >> 1, other = by == us ? most - 1 : most;
        if (most < 1) continue;
        bool mater = by << 3 == r->mater;
        U64 met = 0;   /* where a man worth taking may stand by then */
        int men_taken = mater ? c->helpers : c->mater_men, men_taking = mater ? c->mater_men : c->helpers;
        for (int j = 0; j < men_taken; j++) {
            int index = mater ? c->helper_index[j] : c->mater_index[j], sq = mater ? c->helper_square[j] : c->mater_square[j];
            if (index != MATER_KING && c->victim[(by == 0 ? WHITE : BLACK) | index]) met |= r->reach[(index * 64 + sq) * LEVELS + other];
        }
        if ((met & c->pawns_hit[by]) != 0) return true;
        for (int j = 0; j < men_taking; j++) {
            int index = mater ? c->mater_index[j] : c->helper_index[j], sq = mater ? c->mater_square[j] : c->helper_square[j];
            int row = index * 64 + sq;
            if ((r->reach[row * LEVELS + most] & met & ~bit(sq)) != 0 || (r->hits[row * LEVELS + most - 1] & c->prey[by]) != 0) return true;
        }
        if (!mater) {
            if ((r->reach[c->king * LEVELS + most] & met & ~bit(c->king)) != 0 || (r->hits[c->king * LEVELS + most - 1] & c->prey[by]) != 0) return true;
        }
    }
    return false;
}

/* Can a mate or an exit still come in the `left` plies before the rule ends the game? */
static bool in_time(Clock *c, const Position *p, int left) {
    Region *r = c->region;
    U64 mater = men(p, r->mater) & ~men(p, r->mater | PAWN), others = men(p, r->mater ^ WHITE) & ~men(p, (r->mater ^ WHITE) | PAWN);
    c->mater_men = 0;
    while (mater != 0) {
        int sq = lsb(mater), kind = p->board[sq] & 7;
        mater &= mater - 1;
        if (kind == KING) kind = MATER_KING;
        if (!rows_made(r, kind * 64 + sq)) make_rows(r, kind, sq);
        c->mater_index[c->mater_men] = kind;
        c->mater_square[c->mater_men] = sq;
        c->mater_men++;
    }
    c->helpers = 0;
    while (others != 0) {
        int sq = lsb(others), kind = p->board[sq] & 7;
        others &= others - 1;
        if (kind == KING) kind = OTHER_KING;
        if (!rows_made(r, kind * 64 + sq)) make_rows(r, kind, sq);
        if (kind == OTHER_KING) {
            c->king = sq;
            continue;
        }
        c->helper_index[c->helpers] = kind;
        c->helper_square[c->helpers] = sq;
        c->helpers++;
    }
    return exit_in_time(c, p, left) || mate_in_time(c, p, left);
}

/* Does taking this man leave the mater without the material to mate? */
static bool dead_without(const Position *p, int mater, int man) {
    int q = count(men(p, mater | QUEEN)), r = count(men(p, mater | ROOK)), b = count(men(p, mater | BISHOP));
    int n = count(men(p, mater | KNIGHT)), pawns = count(men(p, mater | PAWN)), others = count(men(p, mater ^ WHITE)) - 1;
    if ((man & WHITE) != mater) others--;
    else if ((man & 7) == PAWN) pawns--;
    else if ((man & 7) == KNIGHT) n--;
    else if ((man & 7) == BISHOP) b--;
    else if ((man & 7) == ROOK) r--;
    else q--;
    if (q + r + b + n + pawns == 0) return true;
    return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0;
}

/* Gets the clock ready for a search from p. */
static void clock_open(Clock *c, const Position *p, int mater, int left) {
    U64 wp = men(p, WHITE | PAWN), bp = men(p, BLACK | PAWN), pawns = wp | bp;
    int other = mater ^ WHITE, helpers = count(men(p, other) & ~men(p, other | PAWN)) - 1, depth = (left + 1) >> 1;
    Region *r = &c->regions[mater >> 3];
    if (!r->started) region_start(r);
    c->region = r;
    if (r->mater != mater || r->wp != wp || r->bp != bp || r->depth < depth) {
        region_open(r, wp, bp, mater, helpers, depth);
    } else if (r->helpers != helpers) {
        r->helpers = helpers;
        forget_places(r);
    }
    for (int i = 0; i < 2; i++) {
        bool white = i == 1;
        U64 own = white ? wp : bp, enemies = white ? bp : wp;
        int enemy_pawn = white ? BLACK | PAWN : WHITE | PAWN;
        bool worth = enemies != 0 && !dead_without(p, mater, enemy_pawn);
        c->pushes[i] = ahead(own, white) & ~pawns;
        c->pawns_hit[i] = pawn_hits(own, white);
        c->prey[i] = worth ? enemies : 0;
        c->pawn_takes[i] = (c->pawns_hit[i] & c->prey[i]) != 0;
        for (int kind = QUEEN; kind <= BISHOP; kind++) {
            int man = i << 3 | kind;
            c->victim[man] = men(p, man) != 0 && !dead_without(p, mater, man);
        }
    }
}
#endif

/* ==== 11. The searches ==== */

/* The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
   to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
   met before, and where the static tests prove the side. */
enum { DOMINO_PLIES = 3, DOMINO_MOVES = 10 };
#if FULL
enum { DEEP_PLIES = 9, DEEP_MOVES = 5000, RULE_MOVES = 200000, MAX_DEPTH = 48 };
#endif

/*<h>*/
/* What a proof rests on, or why there is none. */
enum { MATERIAL = 0, LOCK = 1, DOMINO = 2, STUCK = 3, DEEP = 4, RULES = 5, MATE = 6, HORIZON = 7, BUDGET = 8, NOTHING = 9 };
/*</h>*/
const char *const REASON_NAMES[10] = {"material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""};

/* The memory of the searches; one is enough for any number of them, one after another. */
struct Search {
    Position position;
    U64 code[WORDS];                    /* of the position a search stands at */
    PositionSet seen;
    int flagged, budget, failure;       /* one side: the search's budget left and why it failed */
    int budgets[2], failures[2], dead;  /* both sides at once: the same for each, and the sides whose search failed */
#if FULL
    PositionSet drawn;                  /* the positions where the repetition rule ends the game */
    bool use_drawn, heed_drawn;         /* are there any; does the search running now stop at them */
    Clock clock;
    Position rule_position;             /* the search under a move rule */
    PositionSet rule_seen, rule_dead;   /* positions met, with their clocks; exits proven */
    U64 rule_targets[MAX_DEPTH * 16];
    int rule_from[MAX_DEPTH * 16];
    int rule_flagged, rule_budget, rule_failure, move_rule;
    bool bounded;                       /* no castling rights left */
#endif
    int moves;                          /* the moves played for the last answer */
};

/* The static tests that a move can change, asked after it while no en passant square stands. */
INLINE int tests_after(const Position *p, bool checked, int kind, int to, int flags) {
    bool capture = (p->board[to] != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0;
    int tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0;
    if (capture || kind == PAWN || p->en_passant != NO_SQUARE || checked) tests |= TEST_LOCK;
    return tests;
}

static bool fails(Search *s, int why) {
    s->failure = why;
    return false;
}

static bool domino(Search *s, int depth, int tests) {
    Position *p = &s->position;
    write_code(p, s->code, 0);
#if FULL
    if (s->heed_drawn && set_has(&s->drawn, s->code, 0)) return true;   /* the repetition rule ends the game */
#endif
    if (set_put(&s->seen, s->code, 0, 0) >= 0) return true;            /* met before: looked at there */
    if (tests != 0 && static_tests(p, ask_bit(s->flagged), tests) != 0) return true;
    if (depth == 0) {
        int stands = standing(p);
        if (stands == PLAYING) return fails(s, HORIZON);
        return stands == MATED && p->side == s->flagged ? fails(s, MATE) : true;
    }
    Context c;
    look(p, &c);
    bool checked = c.checks > 0 && pawn_check(p), any = false;
    U64 own = men(p, p->side) & ~stuck_pawns(p);
    while (own != 0) {
        int from = lsb(own), kind = p->board[from] & 7;
        U64 targets = targets_of(p, from, &c);
        own &= own - 1;
        if (targets != 0) any = true;
        while (targets != 0) {
            int to = lsb(targets), flags = flags_of(p, kind, from, to), choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
            int next = tests_after(p, checked, kind, to, flags);
            targets &= targets - 1;
            for (int i = 0; i < choices; i++) {
                if (s->budget <= 0) return fails(s, BUDGET);
                s->budget--;
                U64 undo = make(p, from | to << 6 | flags << 12, PROMOTIONS[i]);
                bool ok = domino(s, depth - 1, p->en_passant == NO_SQUARE ? next : 0);
                unmake(p, undo);
                if (!ok) return false;
            }
        }
    }
    return !any && p->side == s->flagged && c.checks > 0 ? fails(s, MATE) : true;
}

/* The search from s->position for one side; the static tests have been asked there. True when it is proven. The position
   stands as before when it is done. */
static bool run(Search *s, int flagged, int plies, int budget) {
    set_clear(&s->seen);
    s->flagged = flagged;
    s->budget = budget;
    s->failure = NOTHING;
    return domino(s, plies, 0);
}

/* Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
   keeps its own record of the positions met (two bits of one tag), and stops where its own search would. */
static void fail_both(Search *s, int sides, int why) {
    int m = sides & ~s->dead;
    if ((m & ASK_WHITE) != 0) s->failures[0] = why;
    if ((m & ASK_BLACK) != 0) s->failures[1] = why;
    s->dead |= m;
}
/* One more move for the sides in live: those that can pay for it. */
INLINE int pay(Search *s, int live) {
    int spent = 0;
    for (int i = 0; i < 2; i++) {
        if (((live >> i) & 1) == 0) continue;
        if (s->budgets[i] <= 0) spent |= 1 << i;
        else s->budgets[i]--;
    }
    if (spent != 0) fail_both(s, spent, BUDGET);
    return live & ~spent;
}
static void domino_both(Search *s, int depth, int live, int tests) {
    Position *p = &s->position;
    write_code(p, s->code, 0);
    int met = set_put(&s->seen, s->code, 0, live);
    if (met >= 0) {
        live &= ~met;
        if (live == 0) return;
        set_tag(&s->seen, s->code, 0, met | live);
    }
    if (tests != 0) live &= ~static_tests(p, live, tests);
    if (live == 0) return;
    int mated = ask_bit(p->side);
    if (depth == 0) {
        int stands = standing(p);
        if (stands == PLAYING) fail_both(s, live, HORIZON);
        else if (stands == MATED) fail_both(s, live & mated, MATE);
        return;
    }
    Context c;
    look(p, &c);
    bool checked = c.checks > 0 && pawn_check(p), any = false;
    U64 own = men(p, p->side) & ~stuck_pawns(p);
    while (own != 0) {
        int from = lsb(own), kind = p->board[from] & 7;
        U64 targets = targets_of(p, from, &c);
        own &= own - 1;
        if (targets != 0) any = true;
        while (targets != 0) {
            int to = lsb(targets), flags = flags_of(p, kind, from, to), choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
            int next = tests_after(p, checked, kind, to, flags);
            targets &= targets - 1;
            for (int i = 0; i < choices; i++) {
                live = pay(s, live);
                if (live == 0) return;
                U64 undo = make(p, from | to << 6 | flags << 12, PROMOTIONS[i]);
                domino_both(s, depth - 1, live, p->en_passant == NO_SQUARE ? next : 0);
                unmake(p, undo);
                live &= ~s->dead;
                if (live == 0) return;
            }
        }
    }
    if (!any && c.checks > 0) fail_both(s, live & mated, MATE);
}
/* Of the sides in ask, those the searches from p prove. */
static int run_both(Search *s, const Position *p, int ask, int plies, int budget) {
    copy_position(&s->position, p);
    if (ask == ASK_WHITE || ask == ASK_BLACK) {
        bool proven = run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget);
        s->failures[ask >> 1] = s->failure;
        return proven ? ask : 0;
    }
    set_clear(&s->seen);
    s->budgets[0] = budget;
    s->budgets[1] = budget;
    s->failures[0] = NOTHING;
    s->failures[1] = NOTHING;
    s->dead = 0;
    domino_both(s, plies, ask, 0);
    return ask & ~s->dead;
}

#if FULL
/* The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget. */
static bool exit_is_dead(Search *s) {
    const Position *p = &s->rule_position;
    int flagged = s->rule_flagged;
    write_code(p, s->code, 0);
    if (set_has(&s->rule_dead, s->code, 0)) return true;
    bool proven = static_tests(p, ask_bit(flagged), TEST_BOTH) != 0 || stalemated_side(p, flagged);
    if (!proven) {
        copy_position(&s->position, p);
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
        s->rule_budget -= DOMINO_MOVES - s->budget;
        if (!proven && s->failure != MATE) {
            proven = stuck_mater(p, flagged);
            if (!proven) {
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
                s->rule_budget -= DEEP_MOVES - s->budget;
            }
        }
    }
    if (!proven) return false;
    write_code(p, s->code, 0);
    set_put(&s->rule_dead, s->code, 0, 0);
    return true;
}

static bool rule_hits(Search *s, int ply);

/* Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget? */
static bool rule_move(Search *s, int ply, int move, bool is_exit) {
    Position *p = &s->rule_position;
    int choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
    for (int i = 0; i < choices; i++) {
        if (s->rule_budget <= 0) {
            s->rule_failure = BUDGET;
            return true;
        }
        s->rule_budget--;
        U64 undo = make(p, move, PROMOTIONS[i]);
        bool hit = false;
        if (p->side == s->rule_flagged && in_check(p) && standing(p) == MATED) {
            s->rule_failure = MATE;
            hit = true;
        } else if (!is_exit) {
            hit = rule_hits(s, ply + 1);
        } else if (!exit_is_dead(s)) {
            s->rule_failure = HORIZON;
            hit = true;
        }
        unmake(p, undo);
        if (hit) return true;
    }
    return false;
}

/* The search under a move rule: depth first through the region, the exits of each position first, cut where the
   rule or repetition ends the game and where the clock's bound says that nothing can come in time. */
static bool rule_hits(Search *s, int ply) {
    Position *p = &s->rule_position;
    write_code(p, s->code, 0);
    if (s->use_drawn && set_has(&s->drawn, s->code, 0)) return false;
    int met = set_put(&s->rule_seen, s->code, 0, p->halfmove);
    if (met >= 0) {   /* met before: again only with a lower clock */
        if (met <= p->halfmove) return false;
        set_tag(&s->rule_seen, s->code, 0, p->halfmove);
    }
    int left = s->move_rule - p->halfmove;
    if (left <= 0) return false;
    if (s->bounded && !in_time(&s->clock, p, left)) return false;
    Context c;
    look(p, &c);
    int n = 16 * ply;
    U64 own = men(p, p->side) & ~stuck_pawns(p), enemies = men(p, p->side ^ WHITE);
    while (own != 0) {
        int from = lsb(own);
        own &= own - 1;
        s->rule_from[n] = from;
        s->rule_targets[n] = targets_of(p, from, &c);
        n++;
    }
    for (int i = 16 * ply; i < n; i++) {
        int from = s->rule_from[i], kind = p->board[from] & 7;
        U64 targets = kind == PAWN ? s->rule_targets[i] : s->rule_targets[i] & enemies;
        while (targets != 0) {
            int to = lsb(targets);
            targets &= targets - 1;
            if (rule_move(s, ply, from | to << 6 | flags_of(p, kind, from, to) << 12, true)) return true;
        }
    }
    for (int i = 16 * ply; i < n; i++) {
        int from = s->rule_from[i], kind = p->board[from] & 7;
        U64 targets = kind == PAWN ? 0 : s->rule_targets[i] & ~enemies;
        while (targets != 0) {
            int to = lsb(targets);
            targets &= targets - 1;
            if (rule_move(s, ply, from | to << 6 | flags_of(p, kind, from, to) << 12, false)) return true;
        }
    }
    return false;
}

/* The searches again under the rules, for a side they left open without them (first: why the first one failed). True
   when it is proven; otherwise s->failure says why. Their moves are added to s->moves. */
static bool run_rules(Search *s, const Position *p, int flagged, int move_rule, int first) {
    bool proven = false;
    if (move_rule > 0 && p->halfmove + MAX_LEFT >= move_rule) {
        int stands = standing(p);
        copy_position(&s->rule_position, p);
        set_clear(&s->rule_seen);
        set_clear(&s->rule_dead);
        s->rule_flagged = flagged;
        s->rule_budget = RULE_MOVES;
        s->rule_failure = NOTHING;
        s->move_rule = move_rule;
        s->bounded = p->castling == 0;
        if (stands != PLAYING) {
            proven = p->side != flagged || stands == STALEMATED;
            if (!proven) s->rule_failure = MATE;
        } else {
            clock_open(&s->clock, p, flagged ^ WHITE, move_rule - p->halfmove);
            proven = !rule_hits(s, 0);
        }
        s->moves += RULE_MOVES - (s->rule_budget > 0 ? s->rule_budget : 0);
        s->failure = s->rule_failure;
    } else if (s->use_drawn) {
        int budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES;
        copy_position(&s->position, p);
        s->heed_drawn = true;
        proven = run(s, flagged, DEEP_PLIES, budget);
        s->heed_drawn = false;
        s->moves += budget - s->budget;
    }
    return proven;
}
#endif

