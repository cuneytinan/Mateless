/* ==== 8. The static tests: the sides that can never be mated ==== */

/* The side asked about is the one that is to be proven unable to be mated (the flagged side); the
   other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
   these bits. */
enum { ASK_WHITE = 1, ASK_BLACK = 2, ASK_BOTH = 3 };
INLINE int ask_bit(int colour) { return colour == WHITE ? ASK_WHITE : ASK_BLACK; }

/* The material test: has the mater of `flagged` too little material to mate at all? */
static bool material_test(const Position *p, int flagged) {
    int mater = flagged ^ WHITE;
    if ((men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0) return false;
    U64 knights = men(p, mater | KNIGHT), bishops = men(p, mater | BISHOP);
    if ((knights | bishops) == 0) return men(p, mater | PAWN) == 0;
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0) return false;
    U64 own_knights = men(p, flagged | KNIGHT), own_bishops = men(p, flagged | BISHOP);
    if (knights != 0) return bishops == 0 && !several(knights) && (own_knights | own_bishops | men(p, flagged | ROOK)) == 0;
    bool dark = (bishops & DARK_SQUARES) != 0, light = (bishops & ~DARK_SQUARES) != 0;
    if (dark && light) return false;
    return (own_knights | (own_bishops & (dark ? ~DARK_SQUARES : DARK_SQUARES))) == 0;
}

/* The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
   bitboards, the side to move and the en passant square; it plays no move. */

/* What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
   squares where its king's second flight rule does not count (its twin bishops may stand there). */
typedef struct {
    U64 wp, bp, wk, bk, wb, bb, w_twin, b_twin;
#if FULL
    int side;
#endif
} Census;

/* What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
   and the squares that boxed men hold. */
typedef struct { U64 w_cone, b_cone, w_king, b_king, w_bish, b_bish, boxed; } Reach;

/* Every square reachable from g by steps north (south) through squares of p, in three shifts. */
INLINE U64 fill_north(U64 g, U64 p) {
    U64 a = g | (p & (g << 8)), q = p & (p << 8);
    U64 b = a | (q & (a << 16)), r = q & (q << 16);
    return b | (r & (b << 32));
}
INLINE U64 fill_south(U64 g, U64 p) {
    U64 a = g | (p & (g >> 8)), q = p & (p >> 8);
    U64 b = a | (q & (a >> 16)), r = q & (q >> 16);
    return b | (r & (b >> 32));
}
#if APART
/* The king's reach from k through the squares of m. */
INLINE U64 fill_king(U64 k, U64 m) {
    U64 not_a = m & ~FILE_A, not_h = m & ~FILE_H, last = 0, w = k;
    while (w != last) {
        U64 v = w | (w << 8) | (w >> 8);
        last = w;
        w |= (v & m) | ((v << 1) & not_a) | ((v >> 1) & not_h);
    }
    return w;
}
/* The bishops' reach from b through the squares of m. */
INLINE U64 fill_bishops(U64 b, U64 m) {
    U64 not_a = m & ~FILE_A, not_h = m & ~FILE_H, last = 0, w = b;
    while (w != last) {
        U64 v = (w << 8) | (w >> 8);
        last = w;
        w |= ((v << 1) & not_a) | ((v >> 1) & not_h);
    }
    return w;
}
#define FILL_KINGS(w, b, w_open, b_open) \
    w = fill_king(w, w_open); \
    b = fill_king(b, b_open);
#define FILL_BISHOPS(w, b, open) \
    w = fill_bishops(w, open); \
    b = fill_bishops(b, open);
#else
#define FILL_KINGS(w, b, w_open, b_open) \
    /* both kings' reaches in one loop, two steps a round: a processor works on the two at once */ \
    U64 w_east = w_open & ~FILE_A, w_west = w_open & ~FILE_H, b_east = b_open & ~FILE_A, b_west = b_open & ~FILE_H; \
    U64 w_seen = 0, b_seen = 0; \
    while (((w ^ w_seen) | (b ^ b_seen)) != 0) { \
        U64 v = w | (w << 8) | (w >> 8), u = b | (b << 8) | (b >> 8); \
        w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west); \
        b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west); \
        v = w_seen | (w_seen << 8) | (w_seen >> 8); \
        u = b_seen | (b_seen << 8) | (b_seen >> 8); \
        w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west); \
        b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west); \
    }
#define FILL_BISHOPS(w, b, open) \
    /* and both sides' bishops */ \
    U64 open_east = open & ~FILE_A, open_west = open & ~FILE_H, wb_seen = 0, bb_seen = 0; \
    while (((w ^ wb_seen) | (b ^ bb_seen)) != 0) { \
        U64 v = (w << 8) | (w >> 8), u = (b << 8) | (b >> 8); \
        wb_seen = w | ((v << 1) & open_east) | ((v >> 1) & open_west); \
        bb_seen = b | ((u << 1) & open_east) | ((u >> 1) & open_west); \
        v = (wb_seen << 8) | (wb_seen >> 8); \
        u = (bb_seen << 8) | (bb_seen >> 8); \
        w = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west); \
        b = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west); \
    }
#endif
/* The squares a man of either side can take on: its king's reach, and on along the pawns' files. */
INLINE U64 takes_south(U64 t, U64 wall) { return t | south(fill_south(t & ~wall, ~wall)); }
INLINE U64 takes_north(U64 t, U64 wall) { return t | north(fill_north(t & ~wall, ~wall)); }

/* Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
   at most one; the king squares where it may not be used. */
INLINE U64 twin_squares(U64 b) {
    U64 dark = b & DARK_SQUARES, light = b & ~DARK_SQUARES;
    return (several(dark) ? ~DARK_SQUARES : 0) | (several(light) ? DARK_SQUARES : 0);
}
#if FULL
INLINE void take_census(const U64 *b, int side, Census *c) {
    c->side = side;
#else
INLINE void take_census(const U64 *b, Census *c) {
#endif
    c->wp = b[WHITE | PAWN];
    c->bp = b[BLACK | PAWN];
    c->wk = b[WHITE | KING];
    c->bk = b[BLACK | KING];
    c->wb = b[WHITE | BISHOP];
    c->bb = b[BLACK | BISHOP];
    c->w_twin = twin_squares(c->wb);
    c->b_twin = twin_squares(c->bb);
}

/* The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
   ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
   where the mater's king can; twins: where the second flight rule does not count. */
INLINE bool net_catches(U64 hits, U64 king, U64 bishops, U64 cone, U64 mater, U64 boxed, U64 twins) {
    U64 free = ~(cone | boxed | zone(mater) | hits), spare = free & ~bishops;
    U64 two = (north(free) | south(free)) & sideways(free) & ~twins;
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0;
}
/* Of the sides in ask, those whose king the net can catch. */
INLINE int net_leaks_to(const Census *c, const Reach *s, int ask) {
    int leaks = 0;
    if ((ask & ASK_WHITE) != 0) {
        U64 hits = diagonal(s->b_bish) | sideways(south(s->b_cone));
        if (net_catches(hits, s->w_king, s->w_bish, s->w_cone, s->b_king, s->boxed, c->w_twin)) leaks |= ASK_WHITE;
    }
    if ((ask & ASK_BLACK) != 0) {
        U64 hits = diagonal(s->w_bish) | sideways(north(s->w_cone));
        if (net_catches(hits, s->b_king, s->b_bish, s->b_cone, s->w_king, s->boxed, c->b_twin)) leaks |= ASK_BLACK;
    }
    return leaks;
}

/* Can a pawn promote, or a pawn capture a pawn? */
INLINE bool pawns_break(U64 w_cone, U64 b_cone) {
    return ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0;
}

#if FULL
/* The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
   square (0: none), and the level fails if it can move after all. */

/* The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
   ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
   enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
   `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
   squares it can never step to; block: squares a bishop's line never crosses. */
static bool diagonal_meets(int from, U64 block, U64 squares) { return (bishop_from(from, block) & squares) != 0; }
static U64 stalemate_guard(U64 taken, U64 reach, U64 shut, U64 enemy_king, bool enemy_bishops, U64 block) {
    U64 guard = 0;
    while (taken != 0) {
        int sq = lsb(taken);
        U64 pawn = bit(sq), near = king_from[sq], from = near & enemy_king;
        U64 kings = reach & ~(near | pawn), closed = shut | near | pawn;
        bool held = true;
        taken &= taken - 1;
        while (kings != 0 && held) {
            int k = lsb(kings);
            kings &= kings - 1;
            if ((king_from[k] & ~closed) != 0) held = false;
            else if (enemy_bishops && diagonal_meets(k, block | pawn, from)) held = false;
        }
        if (held) guard |= pawn;
    }
    return guard;
}

/* The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
   squares it can step to: those, or its own square when the rule does not apply (no step at all, a
   pawn that can take the checking one, a bishop on the board). */
INLINE U64 check_seed(const Census *c) {
    bool white = c->side == WHITE;
    U64 king = white ? c->wk : c->bk, enemy = white ? c->bk : c->wk;
    U64 own = white ? c->wp : c->bp, pawns = white ? c->bp : c->wp;
    if ((c->wb | c->bb) != 0) return king;
    U64 checking = pawn_hits(king, white) & pawns;
    if (checking == 0) return king;
    U64 steps = king_from[lsb(king)] & ~own & ~pawn_hits(pawns, !white) & ~king_from[lsb(enemy)];
    if (steps == 0 || (pawn_hits(checking, !white) & own) != 0) return king;
    return steps;
}

/* One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
   -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
   structure leaks whichever side is asked about, otherwise the sets the net reads. */
static bool lock_level(const Census *c, U64 frozen, Reach *out) {
    U64 wp = c->wp, bp = c->bp, wk = c->wk, bk = c->bk;
    bool white_frozen = frozen == wk, black_frozen = frozen == bk;
    if (pawns_break(fill_north(wp, ~((bp & ~wk) | frozen)), fill_south(bp, ~((wp & ~bk) | frozen)))) return false;
    U64 near_white = white_frozen ? zone(wk) : 0, near_black = black_frozen ? zone(bk) : 0;
    U64 w_seed = frozen == 0 && c->side == WHITE ? check_seed(c) : wk, b_seed = frozen == 0 && c->side == BLACK ? check_seed(c) : bk;
    U64 w_fixed = wp, b_fixed = bp, w_king = w_seed, b_king = b_seed, w_take = w_seed, b_take = b_seed;
    U64 w_wall = ALL, b_wall = ALL, w_guard = ALL, b_guard = ALL;
    bool changed = true;
    while (changed) {
        U64 w_wall_before = w_wall, b_wall_before = b_wall;
        w_wall = (wp & ~(b_take & ~w_guard)) | frozen;
        b_wall = (bp & ~(w_take & ~b_guard)) | frozen;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed), bf = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed) break;
        U64 b_hits = sideways(south(bf)), w_hits = sideways(north(wf));
        U64 w = w_king, b = b_king, w_open = ~(wf | b_hits | near_black), b_open = ~(bf | w_hits | near_white);
        FILL_KINGS(w, b, w_open, b_open)
        if ((white_frozen && w != wk) || (black_frozen && b != bk)) return false;   /* the frozen king can move */
        U64 bt = takes_south(b_take | b, b_wall), wt = takes_north(w_take | w, w_wall), block = wf | bf;
        U64 w_taken = wp & bt & wf, b_taken = bp & wt & bf, wg = 0, bg = 0;
        if (c->wb == 0 && w_taken != 0 && wp == wf) wg = stalemate_guard(w_taken, w, wf | b_hits, b, c->bb != 0, block);
        if (c->bb == 0 && b_taken != 0 && bp == bf) bg = stalemate_guard(b_taken, b, bf | w_hits, w, c->wb != 0, block);
        changed = wg != w_guard || bg != b_guard || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
        w_guard = wg;
        b_guard = bg;
    }
    if ((w_guard | b_guard) != 0) {   /* a king that takes a guarded pawn ends the game: its reach stops there */
        U64 w_open = ~(w_fixed | sideways(south(b_fixed)) | near_black | (bp & b_guard));
        U64 b_open = ~(b_fixed | sideways(north(w_fixed)) | near_white | (wp & w_guard));
        w_king = w_seed;
        b_king = b_seed;
        FILL_KINGS(w_king, b_king, w_open, b_open)
    }
    U64 w_cone = fill_north(wp, ~b_wall), b_cone = fill_south(bp, ~w_wall), w_bish = c->wb, b_bish = c->bb;
    if (pawns_break(w_cone, b_cone)) return false;
    if ((w_bish | b_bish) != 0) {
        U64 open = ~(w_fixed | b_fixed);
        FILL_BISHOPS(w_bish, b_bish, open)
        if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) return false;   /* a bishop meets a pawn's path */
    }
    out->w_cone = w_cone;
    out->b_cone = b_cone;
    out->w_king = w_king;
    out->b_king = b_king;
    out->w_bish = w_bish;
    out->b_bish = b_bish;
    out->boxed = 0;
    return true;
}

/* Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
   them: the reachable positions fall into three families by what the pair has done: A, neither has
   moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
   one does. With k pairs there are 3^k families, each started from the ones a step before it. */
enum { MAX_PAIRS = 3 };

/* A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
   squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns. */
typedef struct { U64 wp, bp, wall, w_king, b_king, w_take, b_take, w_bish, b_bish, w_cone, b_cone, w_fixed, b_fixed; } Family;

/* lock_level on a family, in place. */
static bool family_level(const Census *c, Family *g, U64 frozen) {
    U64 wp = g->wp, bp = g->bp, wk = c->wk, bk = c->bk, wall = g->wall | frozen;
    bool white_frozen = frozen == wk, black_frozen = frozen == bk;
    U64 near_white = white_frozen ? zone(wk) : 0, near_black = black_frozen ? zone(bk) : 0;
    if (pawns_break(fill_north(wp, ~((bp & ~g->w_take) | wall)), fill_south(bp, ~((wp & ~g->b_take) | wall)))) return false;
    U64 w_fixed = wp, b_fixed = bp, w_king = g->w_king, b_king = g->b_king, w_take = g->w_take, b_take = g->b_take;
    U64 w_wall = ALL, b_wall = ALL;
    bool changed = true;
    while (changed) {
        U64 w_wall_before = w_wall, b_wall_before = b_wall;
        w_wall = (wp & ~b_take) | wall;
        b_wall = (bp & ~w_take) | wall;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed), bf = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed) break;
        U64 w = w_king, b = b_king, w_open = ~(wf | sideways(south(bf)) | near_black), b_open = ~(bf | sideways(north(wf)) | near_white);
        FILL_KINGS(w, b, w_open, b_open)
        if ((white_frozen && w != wk) || (black_frozen && b != bk)) return false;
        U64 bt = takes_south(b_take | b, b_wall), wt = takes_north(w_take | w, w_wall);
        changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
    }
    U64 w_cone = fill_north(wp, ~b_wall), b_cone = fill_south(bp, ~w_wall), w_bish = g->w_bish, b_bish = g->b_bish;
    if (pawns_break(w_cone, b_cone)) return false;
    if ((w_bish | b_bish) != 0) {
        U64 open = ~(w_fixed | b_fixed);
        FILL_BISHOPS(w_bish, b_bish, open)
        if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) return false;
    }
    g->w_king = w_king;
    g->b_king = b_king;
    g->w_take = w_take;
    g->b_take = b_take;
    g->w_bish = w_bish;
    g->b_bish = b_bish;
    g->w_cone = w_cone;
    g->b_cone = b_cone;
    g->w_fixed = w_fixed;
    g->b_fixed = b_fixed;
    return true;
}

/* A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
   that have not moved; they must be fixed. */
static int family_proves(const Census *c, Family *g, U64 frozen, U64 held, int ask) {
    if (!family_level(c, g, frozen)) return 0;
    if ((held & ~(g->w_fixed | g->b_fixed)) != 0) return 0;
    Reach s;
    s.w_cone = g->w_cone;
    s.b_cone = g->b_cone;
    s.w_king = g->w_king;
    s.b_king = g->b_king;
    s.w_bish = g->w_bish;
    s.b_bish = g->b_bish;
    s.boxed = 0;
    return ask & ~net_leaks_to(c, &s, ask);
}

/* The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end. */
static const U8 POWER_OF_3[4] = {1, 3, 9, 27};
static int families_prove(const Census *c, const Family *first, U64 gaps, int k, U64 frozen, int ask) {
    U64 sets[27 * 6];   /* of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches */
    U64 gap[MAX_PAIRS];
    for (int i = 0; i < k; i++) {
        gap[i] = bit(lsb(gaps));
        gaps &= gaps - 1;
    }
    sets[0] = first->w_king;
    sets[1] = first->b_king;
    sets[2] = first->w_take;
    sets[3] = first->b_take;
    sets[4] = first->w_bish;
    sets[5] = first->b_bish;
    for (int f = 1; f < POWER_OF_3[k]; f++) {
        if (ask == 0) return 0;
        Family g;
        g.wp = c->wp;
        g.bp = c->bp;
        g.wall = 0;
        g.w_king = 0;
        g.b_king = 0;
        g.w_take = 0;
        g.b_take = 0;
        g.w_bish = 0;
        g.b_bish = 0;
        U64 held = 0;
        int rest = f;
        for (int i = 0; i < k; i++) {
            int state = rest % 3;
            U64 pawn = state == 1 ? south(gap[i]) : north(gap[i]);
            rest /= 3;
            if (state == 0) {
                g.wall |= gap[i];
                held |= south(gap[i]) | north(gap[i]);
                continue;
            }
            if (state == 1) g.wp = (g.wp & ~pawn) | gap[i];
            else g.bp = (g.bp & ~pawn) | gap[i];
            int from = 6 * (f - state * POWER_OF_3[i]);
            g.w_king |= sets[from] & ~gap[i];
            g.b_king |= sets[from + 1] & ~gap[i];
            g.w_take |= sets[from + 2];
            g.b_take |= sets[from + 3];
            g.w_bish |= sets[from + 4] & ~gap[i];
            g.b_bish |= sets[from + 5] & ~gap[i];
        }
        ask = family_proves(c, &g, frozen, held, ask);
        sets[6 * f] = g.w_king;
        sets[6 * f + 1] = g.b_king;
        sets[6 * f + 2] = g.w_take;
        sets[6 * f + 3] = g.b_take;
        sets[6 * f + 4] = g.w_bish;
        sets[6 * f + 5] = g.b_bish;
    }
    return ask;
}

/* A level with open pairs: the families first, then the level itself for the sides family A did not leak
   to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven. */
static int pairs_level(const Census *c, U64 gaps, int k, U64 frozen, int ask) {
    int rest = ask, proven = 0;
    Reach s;
    if (k <= MAX_PAIRS) {
        Family g;
        g.wp = c->wp;
        g.bp = c->bp;
        g.wall = gaps;
        g.w_king = c->wk;
        g.b_king = c->bk;
        g.w_take = c->wk;
        g.b_take = c->bk;
        g.w_bish = c->wb;
        g.b_bish = c->bb;
        if (!family_level(c, &g, frozen)) return 0;
        s.w_cone = g.w_cone;
        s.b_cone = g.b_cone;
        s.w_king = g.w_king;
        s.b_king = g.b_king;
        s.w_bish = g.w_bish;
        s.b_bish = g.b_bish;
        s.boxed = 0;
        if (((south(gaps) | north(gaps)) & ~(g.w_fixed | g.b_fixed)) == 0) {
            rest = ask & ~net_leaks_to(c, &s, ask);
            if (rest != 0) proven = families_prove(c, &g, gaps, k, frozen, rest);
        }
        rest &= ~proven;
    }
    if (rest != 0 && lock_level(c, frozen, &s)) proven |= rest & ~net_leaks_to(c, &s, rest);
    return proven;
}

/* Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
   another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
   it only stands in the way. */
typedef struct { U64 wx, bx, w_steps, b_steps; bool wk_holds, bk_holds; } Boxes;

/* The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's. */
static U64 boxed_steps(U64 knights, U64 rooks, U64 queens, U64 own) {
    U64 straight = rooks | queens, steps = sideways(straight) | north(straight) | south(straight) | diagonal(queens);
    if ((steps & ~own) != 0) return 0;
    while (knights != 0) {
        steps |= knight_from[lsb(knights)];
        knights &= knights - 1;
    }
    return (steps & ~own) != 0 ? 0 : steps;
}

/* Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
   and out of the enemy king's and bishops' reach. */
static U64 still_bishops(U64 b, U64 held, U64 enemy_reach) {
    U64 still = b & ~enemy_reach, last = 0;
    while (still != last) {
        U64 m = still;
        last = still;
        while (m != 0) {
            U64 one = bit(lsb(m));
            m &= m - 1;
            if ((diagonal(one) & ~(held | last)) != 0) still &= ~one;
        }
    }
    return still;
}

/* One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed. */
static bool boxed_level(const Census *c, const Boxes *x, U64 frozen, Reach *out) {
    U64 wp = c->wp, bp = c->bp, wk = c->wk, bk = c->bk, wx = x->wx, bx = x->bx;
    bool white_frozen = frozen == wk, black_frozen = frozen == bk;
    U64 near_white = white_frozen ? zone(wk) : 0, near_black = black_frozen ? zone(bk) : 0;
    U64 w_cone = wp, b_cone = bp, w_fixed = wp, b_fixed = bp, w_king = wk, b_king = bk, w_bish = c->wb, b_bish = c->bb, w_take = wk, b_take = bk;
    bool changed = true;
    while (changed) {
        U64 w_boxed = wx & ~(b_king | b_bish), b_boxed = bx & ~(w_king | w_bish);
        U64 walls = frozen | w_boxed | b_boxed, w_wall = (wp & ~b_take) | walls, b_wall = (bp & ~w_take) | walls;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed), bf = b_fixed & b_wall & north(w_wall | b_fixed);
        U64 wc = fill_north(w_cone, ~b_wall), bc = fill_south(b_cone, ~w_wall);
        U64 w_still = still_bishops(c->wb, wf | w_boxed, b_king | b_bish), b_still = still_bishops(c->bb, bf | b_boxed, w_king | w_bish);
        U64 w = w_king, b = b_king, wb = w_bish, bb = b_bish, open = ~(wf | bf);
        U64 w_open = ~(wf | sideways(south(bf)) | near_black | w_boxed | w_still);
        U64 b_open = ~(bf | sideways(north(wf)) | near_white | b_boxed | b_still);
        FILL_KINGS(w, b, w_open, b_open)
        FILL_BISHOPS(wb, bb, open)
        U64 bt = takes_south(b_take | b, b_wall), wt = takes_north(w_take | w, w_wall);
        changed = wc != w_cone || bc != b_cone || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king ||
                  wb != w_bish || bb != b_bish || bt != b_take || wt != w_take;
        w_cone = wc;
        b_cone = bc;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_bish = wb;
        b_bish = bb;
        w_take = wt;
        b_take = bt;
    }
    U64 w_last = wx & ~(b_king | b_bish), b_last = bx & ~(w_king | w_bish);
    if (pawns_break(w_cone, b_cone)) return false;
    if (((north(sideways(w_cone)) & bx) | (south(sideways(b_cone)) & wx)) != 0) return false;   /* a pawn can take one */
    if ((white_frozen && w_king != wk) || (black_frozen && b_king != bk)) return false;
    if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) return false;
    /* does every step square stay held? */
    U64 w_held = w_fixed | w_last | still_bishops(c->wb, w_fixed | w_last, b_king | b_bish) | (white_frozen && x->wk_holds ? wk : 0);
    U64 b_held = b_fixed | b_last | still_bishops(c->bb, b_fixed | b_last, w_king | w_bish) | (black_frozen && x->bk_holds ? bk : 0);
    if (((x->w_steps & ~w_held) | (x->b_steps & ~b_held)) != 0) return false;
    out->w_cone = w_cone;
    out->b_cone = b_cone;
    out->w_king = w_king;
    out->b_king = b_king;
    out->w_bish = w_bish;
    out->b_bish = b_bish;
    out->boxed = wx | bx;
    return true;
}

/* A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always. */
static bool rook_or_queen_free(const U64 *b) {
    U64 w = b[WHITE | ROOK] | b[WHITE | QUEEN], v = b[BLACK | ROOK] | b[BLACK | QUEEN];
    return ((sideways(w) & ~b[WHITE]) | (sideways(v) & ~b[BLACK])) != 0;
}

/* The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves. */
static int boxed_test(const U64 *b, int side, int castling, int ask) {
    U64 wk = b[WHITE | KING], bk = b[BLACK | KING], none = 0;
    Boxes x;
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN];
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
    /* A frozen king may hold a step only without a castling right left, and not where a castling leaves
       it beside its rook (the tests are not asked after a castling). */
    x.wk_holds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & bit(6)) >> 1) | ((wk & bit(2)) << 1))) == 0;
    x.bk_holds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & bit(62)) >> 1) | ((bk & bit(58)) << 1))) == 0;
    x.w_steps = boxed_steps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wk_holds ? none : wk));
    if (x.wx != 0 && x.w_steps == 0) return 0;
    x.b_steps = boxed_steps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bk_holds ? none : bk));
    if (x.bx != 0 && x.b_steps == 0) return 0;
    Census c;
    take_census(b, side, &c);
    U64 held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
    int open = ask;
    Reach s;
    for (int i = 0; i < 3; i++) {
        if (open == 0) break;
        U64 frozen = i == 0 ? 0 : i == 1 ? wk : bk, own = i == 1 ? x.wx | c.wb : x.bx | c.bb;
        if (frozen != 0 && (king_from[lsb(frozen)] & ~(held | own)) != 0) continue;
        if (boxed_level(&c, &x, frozen, &s)) open = net_leaks_to(&c, &s, open);
    }
    return ask & ~open;
}

/* The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
   no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about. */
static bool mater_stuck(const U64 *b, int flagged) {
    int mater = flagged ^ WHITE;
    bool white = flagged == WHITE;
    U64 pawns = b[flagged | PAWN], king = b[flagged | KING], enemy_pawns = b[mater | PAWN], enemy_king = b[mater | KING];
    U64 occ = pawns | king | enemy_pawns | enemy_king;
    U64 up = ahead(pawns, white), enemy_up = ahead(enemy_pawns, !white);
    if ((enemy_up & ~occ) != 0 && (up & ~occ) != 0) return false;
    U64 hits = pawn_hits(pawns, white), enemy_hits = pawn_hits(enemy_pawns, !white);
    if ((hits & (enemy_pawns | enemy_king)) != 0) return false;             /* a capture is left */
    U64 one = up & ~occ, two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ, pushes = one | two;
    U64 near = king_from[lsb(enemy_king)], steps = king_from[lsb(king)] & ~pawns & ~enemy_hits & ~near;
    bool check = (king & enemy_hits) != 0;
    if (check && steps == 0) return false;                                  /* mated now */
    bool stays = pushes != 0 && !check;                                     /* a pawn moves instead: the king stays */
    if (steps == 0 && !stays) return true;                                  /* stalemate now */
    U64 covered = stays ? king_from[lsb(king)] : ALL, m = steps;            /* next to the king wherever it goes */
    while (m != 0) {
        covered &= king_from[lsb(m)];
        m &= m - 1;
    }
    if ((enemy_up & ~(pawns | enemy_pawns | enemy_king | (steps == 0 ? king : 0))) != 0) return false;   /* a pawn may be freed */
    if ((enemy_hits & pawns) != 0) return false;                            /* or take one */
    U64 blocked = pawns & ahead(up & occ, !white);                          /* these pawns keep their attacks */
    if ((near & ~(enemy_pawns | pawn_hits(blocked, white) | covered)) != 0) return false;
    if ((pushes & (enemy_hits | near)) != 0) return false;                  /* a push opens a capture */
    return (two & sideways(enemy_pawns)) == 0;                              /* no en passant */
}

/* The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
   move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
   this one. */
static bool forced_step(const U64 *b, int side, U64 *after) {
    int them = side ^ WHITE;
    bool white = side == WHITE;
    U64 king = b[side | KING], own = b[side | PAWN], enemies = b[them | PAWN], checking = pawn_hits(king, white) & enemies;
    U64 step = king_from[lsb(king)] & ~own & ~pawn_hits(enemies, !white) & ~king_from[lsb(b[them | KING])];
    if (step == 0 || several(step) || (pawn_hits(checking, !white) & own) != 0) return false;
    for (int i = 0; i < 16; i++) after[i] = b[i];
    after[side | KING] = step;
    after[side] = (b[side] & ~king) | step;
    after[them | PAWN] = enemies & ~step;
    after[them] = b[them] & ~step;
    return true;
}

/* One level: of the sides in open, those it leaves open. */
INLINE int one_level(const Census *c, U64 gaps, U64 frozen, int open) {
    if (gaps != 0) return open & ~pairs_level(c, gaps, count(gaps), frozen, open);
    Reach s;
    if (!lock_level(c, frozen, &s)) return open;
    return net_leaks_to(c, &s, open);
}
/* The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
   frozen at first, then White's, then Black's. */
static int simple_test(const U64 *b, int side, int ask) {
    Census c;
    take_census(b, side, &c);
    U64 gaps = north(c.wp) & south(c.bp) & ~(c.wp | c.bp);
    int open = one_level(&c, gaps, 0, ask);
    if (open != 0) {
        U64 held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
        if ((king_from[lsb(c.wk)] & ~held) == 0) open = one_level(&c, gaps, c.wk, open);
        if (open != 0 && (king_from[lsb(c.bk)] & ~held) == 0) open = one_level(&c, gaps, c.bk, open);
        if ((open & ask_bit(side)) != 0 && (c.wb | c.bb) == 0 && mater_stuck(b, side)) open &= ~ask_bit(side);
    }
    return ask & ~open;
}

/* The lock detector on bitboards with no en passant square: of the sides in ask, those it proves. */
static int lock_board(const U64 *b, int side, int castling, int ask) {
    U64 bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP];
    U64 simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops;
    if ((b[WHITE] | b[BLACK]) != simple) return rook_or_queen_free(b) ? 0 : boxed_test(b, side, castling, ask);
    if (bishops == 0 && (pawn_hits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0) {
        U64 after[16];
        if (forced_step(b, side, after)) return simple_test(after, side ^ WHITE, ask);
    }
    return simple_test(b, side, ask);
}
static int lock_test(const Position *p, int ask) { return p->en_passant != NO_SQUARE ? 0 : lock_board(p->bb, p->side, p->castling, ask); }
#else
/* One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
   -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
   structure leaks whichever side is asked about, otherwise the sets the net reads. */
static bool lock_level(const Census *c, Reach *out) {
    U64 wp = c->wp, bp = c->bp;
    if (pawns_break(fill_north(wp, ~(bp & ~c->wk)), fill_south(bp, ~(wp & ~c->bk)))) return false;
    U64 w_fixed = wp, b_fixed = bp, w_king = c->wk, b_king = c->bk, w_take = c->wk, b_take = c->bk, w_wall = ALL, b_wall = ALL;
    bool changed = true;
    while (changed) {
        U64 w_wall_before = w_wall, b_wall_before = b_wall;
        w_wall = wp & ~b_take;
        b_wall = bp & ~w_take;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed), bf = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed) break;
        U64 w = w_king, b = b_king, w_open = ~(wf | sideways(south(bf))), b_open = ~(bf | sideways(north(wf)));
        FILL_KINGS(w, b, w_open, b_open)
        U64 bt = takes_south(b_take | b, b_wall), wt = takes_north(w_take | w, w_wall);
        changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
    }
    U64 w_cone = fill_north(wp, ~b_wall), b_cone = fill_south(bp, ~w_wall), w_bish = c->wb, b_bish = c->bb;
    if (pawns_break(w_cone, b_cone)) return false;
    if ((w_bish | b_bish) != 0) {
        U64 open = ~(w_fixed | b_fixed);
        FILL_BISHOPS(w_bish, b_bish, open)
        if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) return false;   /* a bishop meets a pawn's path */
    }
    out->w_cone = w_cone;
    out->b_cone = b_cone;
    out->w_king = w_king;
    out->b_king = b_king;
    out->w_bish = w_bish;
    out->b_bish = b_bish;
    out->boxed = 0;
    return true;
}

/* Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
   bishops of one side on one colour. */
static int lock_census(const Census *c, int ask) {
    if ((c->w_twin | c->b_twin) != 0) return 0;
    Reach s;
    if (!lock_level(c, &s)) return 0;
    return ask & ~net_leaks_to(c, &s, ask);
}
/* The lock detector on bitboards with no en passant square: of the sides in ask, those it proves. */
static int lock_board(const U64 *b, int ask) {
    U64 pieces = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN] | b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
    if (pieces != 0) return 0;
    Census c;
    take_census(b, &c);
    return lock_census(&c, ask);
}
static int lock_test(const Position *p, int ask) { return p->en_passant != NO_SQUARE ? 0 : lock_board(p->bb, ask); }
#endif

/* Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
   detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check. */
enum { TEST_MATERIAL = 1, TEST_LOCK = 2, TEST_BOTH = 3 };

/* Of the sides in ask, those the static tests in `tests` prove. */
static int static_tests(const Position *p, int ask, int tests) {
    int proven = 0;
    if ((tests & TEST_MATERIAL) != 0) {
        if ((ask & ASK_WHITE) != 0 && material_test(p, WHITE)) proven |= ASK_WHITE;
        if ((ask & ASK_BLACK) != 0 && material_test(p, BLACK)) proven |= ASK_BLACK;
    }
    if ((tests & TEST_LOCK) != 0 && (ask & ~proven) != 0) proven |= lock_test(p, ask & ~proven);
    return proven;
}

/* Is the side to move in a pawn's check? */
INLINE bool pawn_check(const Position *p) {
    return (pawn_hits(men(p, p->side | KING), p->side == WHITE) & men(p, (p->side ^ WHITE) | PAWN)) != 0;
}

