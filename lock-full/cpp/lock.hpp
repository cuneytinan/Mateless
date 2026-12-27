// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
#pragma once
#include <cstdint>
#include <string_view>
#ifdef _MSC_VER
#include <intrin.h>
#endif

namespace mateless::lock_full {

using U64 = std::uint64_t;

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
struct Pieces {
    U64 white_pawns = 0;
    U64 black_pawns = 0;
    U64 white_king = 0;
    U64 black_king = 0;
    U64 white_bishops = 0;
    U64 black_bishops = 0;
    U64 white_knights = 0;
    U64 black_knights = 0;
    U64 white_rooks = 0;
    U64 black_rooks = 0;
    U64 white_queens = 0;
    U64 black_queens = 0;
    bool white_to_move = true;
    bool en_passant = false;   // the side to move can capture en passant
    bool white_castles = false;   // White has a castling right (its king and that rook in place)
    bool black_castles = false;
};

namespace detail {

using U8 = std::uint8_t;

#ifdef _MSC_VER
inline int lsb(U64 w) { unsigned long i; _BitScanForward64(&i, w); return static_cast<int>(i); }
#else
inline int lsb(U64 w) { return __builtin_ctzll(w); }
#endif
inline int count(U64 w) {
#if defined(__POPCNT__) || defined(__aarch64__)
    return __builtin_popcountll(w);
#else
    w -= (w >> 1) & 0x5555555555555555ULL;
    w = (w & 0x3333333333333333ULL) + ((w >> 2) & 0x3333333333333333ULL);
    return static_cast<int>((((w + (w >> 4)) & 0x0F0F0F0F0F0F0F0FULL) * 0x0101010101010101ULL) >> 56);
#endif
}

// ==== 2. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
constexpr int BLACK = 0, WHITE = 8;
constexpr int PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6;
constexpr int NO_SQUARE = -1;

// ==== 3. Bitboards ====

constexpr U64 ALL = 0xFFFFFFFFFFFFFFFFULL;
constexpr U64 FILE_A = 0x0101010101010101ULL;
constexpr U64 FILE_H = 0x8080808080808080ULL;
constexpr U64 FILE_AB = 0x0303030303030303ULL;
constexpr U64 FILE_GH = 0xC0C0C0C0C0C0C0C0ULL;
constexpr U64 RANK_1 = 0xFFULL;
constexpr U64 RANK_3 = 0x0000000000FF0000ULL;
constexpr U64 RANK_6 = 0x0000FF0000000000ULL;
constexpr U64 RANK_8 = 0xFF00000000000000ULL;
constexpr U64 DARK_SQUARES = 0xAA55AA55AA55AA55ULL;   // a1 is dark
inline U64 bit(int sq) {
    return static_cast<U64>(1) << sq;
}

inline bool several(U64 w) {
    return (w & (w - 1)) != 0;
}

// The two squares beside every square of the set.
inline U64 sideways(U64 w) {
    return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H);
}

inline U64 sideways2(U64 w) {
    return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH);
}

inline U64 north(U64 w) {
    return w << 8;
}

inline U64 south(U64 w) {
    return w >> 8;
}

// Every square of the set and its eight neighbours.
inline U64 zone(U64 w) {
    U64 v = w | (w << 8) | (w >> 8);
    return v | sideways(v);
}

// The four diagonal neighbours of every square of the set.
inline U64 diagonal(U64 w) {
    return sideways((w << 8) | (w >> 8));
}

// What pawns attack: White's north, Black's south.
inline U64 pawn_hits(U64 p, bool white) {
    return white ? sideways(p << 8) : sideways(p >> 8);
}

// One step the way a side's pawns go.
inline U64 ahead(U64 p, bool white) {
    return white ? p << 8 : p >> 8;
}

// The squares a knight and a king step to.
inline constexpr U64 knight_from[64] = {
    0x0000000000020400ULL, 0x0000000000050800ULL, 0x00000000000A1100ULL, 0x0000000000142200ULL,
    0x0000000000284400ULL, 0x0000000000508800ULL, 0x0000000000A01000ULL, 0x0000000000402000ULL,
    0x0000000002040004ULL, 0x0000000005080008ULL, 0x000000000A110011ULL, 0x0000000014220022ULL,
    0x0000000028440044ULL, 0x0000000050880088ULL, 0x00000000A0100010ULL, 0x0000000040200020ULL,
    0x0000000204000402ULL, 0x0000000508000805ULL, 0x0000000A1100110AULL, 0x0000001422002214ULL,
    0x0000002844004428ULL, 0x0000005088008850ULL, 0x000000A0100010A0ULL, 0x0000004020002040ULL,
    0x0000020400040200ULL, 0x0000050800080500ULL, 0x00000A1100110A00ULL, 0x0000142200221400ULL,
    0x0000284400442800ULL, 0x0000508800885000ULL, 0x0000A0100010A000ULL, 0x0000402000204000ULL,
    0x0002040004020000ULL, 0x0005080008050000ULL, 0x000A1100110A0000ULL, 0x0014220022140000ULL,
    0x0028440044280000ULL, 0x0050880088500000ULL, 0x00A0100010A00000ULL, 0x0040200020400000ULL,
    0x0204000402000000ULL, 0x0508000805000000ULL, 0x0A1100110A000000ULL, 0x1422002214000000ULL,
    0x2844004428000000ULL, 0x5088008850000000ULL, 0xA0100010A0000000ULL, 0x4020002040000000ULL,
    0x0400040200000000ULL, 0x0800080500000000ULL, 0x1100110A00000000ULL, 0x2200221400000000ULL,
    0x4400442800000000ULL, 0x8800885000000000ULL, 0x100010A000000000ULL, 0x2000204000000000ULL,
    0x0004020000000000ULL, 0x0008050000000000ULL, 0x00110A0000000000ULL, 0x0022140000000000ULL,
    0x0044280000000000ULL, 0x0088500000000000ULL, 0x0010A00000000000ULL, 0x0020400000000000ULL
};
inline constexpr U64 king_from[64] = {
    0x0000000000000302ULL, 0x0000000000000705ULL, 0x0000000000000E0AULL, 0x0000000000001C14ULL,
    0x0000000000003828ULL, 0x0000000000007050ULL, 0x000000000000E0A0ULL, 0x000000000000C040ULL,
    0x0000000000030203ULL, 0x0000000000070507ULL, 0x00000000000E0A0EULL, 0x00000000001C141CULL,
    0x0000000000382838ULL, 0x0000000000705070ULL, 0x0000000000E0A0E0ULL, 0x0000000000C040C0ULL,
    0x0000000003020300ULL, 0x0000000007050700ULL, 0x000000000E0A0E00ULL, 0x000000001C141C00ULL,
    0x0000000038283800ULL, 0x0000000070507000ULL, 0x00000000E0A0E000ULL, 0x00000000C040C000ULL,
    0x0000000302030000ULL, 0x0000000705070000ULL, 0x0000000E0A0E0000ULL, 0x0000001C141C0000ULL,
    0x0000003828380000ULL, 0x0000007050700000ULL, 0x000000E0A0E00000ULL, 0x000000C040C00000ULL,
    0x0000030203000000ULL, 0x0000070507000000ULL, 0x00000E0A0E000000ULL, 0x00001C141C000000ULL,
    0x0000382838000000ULL, 0x0000705070000000ULL, 0x0000E0A0E0000000ULL, 0x0000C040C0000000ULL,
    0x0003020300000000ULL, 0x0007050700000000ULL, 0x000E0A0E00000000ULL, 0x001C141C00000000ULL,
    0x0038283800000000ULL, 0x0070507000000000ULL, 0x00E0A0E000000000ULL, 0x00C040C000000000ULL,
    0x0302030000000000ULL, 0x0705070000000000ULL, 0x0E0A0E0000000000ULL, 0x1C141C0000000000ULL,
    0x3828380000000000ULL, 0x7050700000000000ULL, 0xE0A0E00000000000ULL, 0xC040C00000000000ULL,
    0x0203000000000000ULL, 0x0507000000000000ULL, 0x0A0E000000000000ULL, 0x141C000000000000ULL,
    0x2838000000000000ULL, 0x5070000000000000ULL, 0xA0E0000000000000ULL, 0x40C0000000000000ULL
};

// Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
inline U64 bishops_see(U64 from, U64 occ) {
    U64 open = ~occ;
    U64 seen = 0;
    U64 ne = from;
    U64 nw = from;
    U64 se = from;
    U64 sw = from;
    while ((ne | nw | se | sw) != 0) {
        ne = (ne << 9) & ~FILE_A;
        nw = (nw << 7) & ~FILE_H;
        se = (se >> 7) & ~FILE_A;
        sw = (sw >> 9) & ~FILE_H;
        seen |= ne | nw | se | sw;
        ne &= open;
        nw &= open;
        se &= open;
        sw &= open;
    }
    return seen;
}

inline U64 rooks_see(U64 from, U64 occ) {
    U64 open = ~occ;
    U64 seen = 0;
    U64 n = from;
    U64 s = from;
    U64 e = from;
    U64 w = from;
    while ((n | s | e | w) != 0) {
        n = n << 8;
        s = s >> 8;
        e = (e << 1) & ~FILE_A;
        w = (w >> 1) & ~FILE_H;
        seen |= n | s | e | w;
        n &= open;
        s &= open;
        e &= open;
        w &= open;
    }
    return seen;
}

inline U64 bishop_from(int sq, U64 occ) {
    return bishops_see(bit(sq), occ);
}

inline U64 rook_from(int sq, U64 occ) {
    return rooks_see(bit(sq), occ);
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
inline U64 sliders_on(int sq, U64 occ, U64 bishops, U64 rooks) {
    U64 seen = 0;
    if (bishops != 0) {
        seen = bishop_from(sq, occ) & bishops;
    }
    if (rooks != 0) {
        seen |= rook_from(sq, occ) & rooks;
    }
    return seen;
}

inline U64 snipers_on(int sq, U64 bishops, U64 rooks) {
    return sliders_on(sq, 0, bishops, rooks);
}

// The squares strictly between a and b on one line, and the whole line through them.
inline U64 squares_between(int a, int b) {
    U64 slant = bishop_from(a, bit(b));
    if ((slant & bit(b)) != 0) {
        return slant & bishop_from(b, bit(a));
    }
    return rook_from(a, bit(b)) & rook_from(b, bit(a));
}

inline U64 line_through(int a, int b) {
    U64 slant = bishop_from(a, 0);
    return ((slant & bit(b)) != 0 ? slant & bishop_from(b, 0) : rook_from(a, 0) & rook_from(b, 0)) | bit(a) | bit(b);
}

// ==== 4. Attacks ====

// Every square colour `by` attacks, or defends, with the board occupied as occ.
inline U64 attacks_of(const U64 *bb, int by, U64 occ) {
    U64 a = pawn_hits(bb[by | PAWN], by == WHITE) | king_from[lsb(bb[by | KING])];
    U64 n = bb[by | KNIGHT];
    if (n != 0) {
        U64 one = sideways(n);
        U64 two = sideways2(n);
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
    }
    U64 r = bb[by | ROOK] | bb[by | QUEEN];
    U64 b = bb[by | BISHOP] | bb[by | QUEEN];
    if (r != 0) {
        a |= rooks_see(r, occ);
    }
    if (b != 0) {
        a |= bishops_see(b, occ);
    }
    return a;
}

// ==== 5. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
constexpr int ASK_WHITE = 1, ASK_BLACK = 2, ASK_BOTH = 3;
inline int ask_bit(int colour) {
    return colour == WHITE ? ASK_WHITE : ASK_BLACK;
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
struct Census {
    U64 wp;
    U64 bp;
    U64 wk;
    U64 bk;
    U64 wb;
    U64 bb;
    U64 w_twin;
    U64 b_twin;
    int side;
};

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
struct Reach {
    U64 w_cone;
    U64 b_cone;
    U64 w_king;
    U64 b_king;
    U64 w_bish;
    U64 b_bish;
    U64 boxed;
};

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
inline U64 fill_north(U64 g, U64 p) {
    U64 a = g | (p & (g << 8));
    U64 q = p & (p << 8);
    U64 b = a | (q & (a << 16));
    U64 r = q & (q << 16);
    return b | (r & (b << 32));
}

inline U64 fill_south(U64 g, U64 p) {
    U64 a = g | (p & (g >> 8));
    U64 q = p & (p >> 8);
    U64 b = a | (q & (a >> 16));
    U64 r = q & (q >> 16);
    return b | (r & (b >> 32));
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
inline U64 takes_south(U64 t, U64 wall) {
    return t | south(fill_south(t & ~wall, ~wall));
}

inline U64 takes_north(U64 t, U64 wall) {
    return t | north(fill_north(t & ~wall, ~wall));
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
inline U64 twin_squares(U64 b) {
    U64 dark = b & DARK_SQUARES;
    U64 light = b & ~DARK_SQUARES;
    return (several(dark) ? ~DARK_SQUARES : 0) | (several(light) ? DARK_SQUARES : 0);
}

inline void take_census(const U64 *b, int side, Census &c) {
    c.side = side;
    c.wp = b[WHITE | PAWN];
    c.bp = b[BLACK | PAWN];
    c.wk = b[WHITE | KING];
    c.bk = b[BLACK | KING];
    c.wb = b[WHITE | BISHOP];
    c.bb = b[BLACK | BISHOP];
    c.w_twin = twin_squares(c.wb);
    c.b_twin = twin_squares(c.bb);
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
inline bool net_catches(U64 hits, U64 king, U64 bishops, U64 cone, U64 mater, U64 boxed, U64 twins) {
    U64 free = ~(cone | boxed | zone(mater) | hits);
    U64 spare = free & ~bishops;
    U64 two = (north(free) | south(free)) & sideways(free) & ~twins;
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0;
}

// Of the sides in ask, those whose king the net can catch.
inline int net_leaks_to(const Census &c, const Reach &s, int ask) {
    int leaks = 0;
    if ((ask & ASK_WHITE) != 0) {
        U64 hits = diagonal(s.b_bish) | sideways(south(s.b_cone));
        if (net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin)) {
            leaks |= ASK_WHITE;
        }
    }
    if ((ask & ASK_BLACK) != 0) {
        U64 hits = diagonal(s.w_bish) | sideways(north(s.w_cone));
        if (net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin)) {
            leaks |= ASK_BLACK;
        }
    }
    return leaks;
}

// Can a pawn promote, or a pawn capture a pawn?
inline bool pawns_break(U64 w_cone, U64 b_cone) {
    return ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0;
}

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
inline bool diagonal_meets(int from, U64 block, U64 squares) {
    return (bishop_from(from, block) & squares) != 0;
}

inline U64 stalemate_guard(U64 taken, U64 reach, U64 shut, U64 enemy_king, bool enemy_bishops, U64 block) {
    U64 guard = 0;
    while (taken != 0) {
        int sq = lsb(taken);
        U64 pawn = bit(sq);
        U64 near = king_from[sq];
        U64 from = near & enemy_king;
        U64 kings = reach & ~(near | pawn);
        U64 closed = shut | near | pawn;
        bool held = true;
        taken &= taken - 1;
        while (kings != 0 && held) {
            int k = lsb(kings);
            kings &= kings - 1;
            if ((king_from[k] & ~closed) != 0) {
                held = false;
            } else if (enemy_bishops && diagonal_meets(k, block | pawn, from)) {
                held = false;
            }
        }
        if (held) {
            guard |= pawn;
        }
    }
    return guard;
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
inline U64 check_seed(const Census &c) {
    bool white = c.side == WHITE;
    U64 king = white ? c.wk : c.bk;
    U64 enemy = white ? c.bk : c.wk;
    U64 own = white ? c.wp : c.bp;
    U64 pawns = white ? c.bp : c.wp;
    if ((c.wb | c.bb) != 0) {
        return king;
    }
    U64 checking = pawn_hits(king, white) & pawns;
    if (checking == 0) {
        return king;
    }
    U64 steps = king_from[lsb(king)] & ~own & ~pawn_hits(pawns, !white) & ~king_from[lsb(enemy)];
    if (steps == 0 || (pawn_hits(checking, !white) & own) != 0) {
        return king;
    }
    return steps;
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
inline bool lock_level(const Census &c, U64 frozen, Reach &out) {
    U64 wp = c.wp;
    U64 bp = c.bp;
    U64 wk = c.wk;
    U64 bk = c.bk;
    bool white_frozen = frozen == wk;
    bool black_frozen = frozen == bk;
    if (pawns_break(fill_north(wp, ~((bp & ~wk) | frozen)), fill_south(bp, ~((wp & ~bk) | frozen)))) {
        return false;
    }
    U64 near_white = white_frozen ? zone(wk) : 0;
    U64 near_black = black_frozen ? zone(bk) : 0;
    U64 w_seed = frozen == 0 && c.side == WHITE ? check_seed(c) : wk;
    U64 b_seed = frozen == 0 && c.side == BLACK ? check_seed(c) : bk;
    U64 w_fixed = wp;
    U64 b_fixed = bp;
    U64 w_king = w_seed;
    U64 b_king = b_seed;
    U64 w_take = w_seed;
    U64 b_take = b_seed;
    U64 w_wall = ALL;
    U64 b_wall = ALL;
    U64 w_guard = ALL;
    U64 b_guard = ALL;
    bool changed = true;
    while (changed) {
        U64 w_wall_before = w_wall;
        U64 b_wall_before = b_wall;
        w_wall = (wp & ~(b_take & ~w_guard)) | frozen;
        b_wall = (bp & ~(w_take & ~b_guard)) | frozen;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed);
        U64 bf = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed) {
            break;
        }
        U64 b_hits = sideways(south(bf));
        U64 w_hits = sideways(north(wf));
        U64 w = w_king;
        U64 b = b_king;
        U64 w_open = ~(wf | b_hits | near_black);
        U64 b_open = ~(bf | w_hits | near_white);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        U64 w_east = w_open & ~FILE_A;
        U64 w_west = w_open & ~FILE_H;
        U64 b_east = b_open & ~FILE_A;
        U64 b_west = b_open & ~FILE_H;
        U64 w_seen = 0;
        U64 b_seen = 0;
        while (((w ^ w_seen) | (b ^ b_seen)) != 0) {
            U64 v = w | (w << 8) | (w >> 8);
            U64 u = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        if ((white_frozen && w != wk) || (black_frozen && b != bk)) {
            return false;   // the frozen king can move
        }
        U64 bt = takes_south(b_take | b, b_wall);
        U64 wt = takes_north(w_take | w, w_wall);
        U64 block = wf | bf;
        U64 w_taken = wp & bt & wf;
        U64 b_taken = bp & wt & bf;
        U64 wg = 0;
        U64 bg = 0;
        if (c.wb == 0 && w_taken != 0 && wp == wf) {
            wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.bb != 0, block);
        }
        if (c.bb == 0 && b_taken != 0 && bp == bf) {
            bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.wb != 0, block);
        }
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
    if ((w_guard | b_guard) != 0) {   // a king that takes a guarded pawn ends the game: its reach stops there
        U64 w_open = ~(w_fixed | sideways(south(b_fixed)) | near_black | (bp & b_guard));
        U64 b_open = ~(b_fixed | sideways(north(w_fixed)) | near_white | (wp & w_guard));
        w_king = w_seed;
        b_king = b_seed;
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        U64 w_east = w_open & ~FILE_A;
        U64 w_west = w_open & ~FILE_H;
        U64 b_east = b_open & ~FILE_A;
        U64 b_west = b_open & ~FILE_H;
        U64 w_seen = 0;
        U64 b_seen = 0;
        while (((w_king ^ w_seen) | (b_king ^ b_seen)) != 0) {
            U64 v = w_king | (w_king << 8) | (w_king >> 8);
            U64 u = b_king | (b_king << 8) | (b_king >> 8);
            w_seen = w_king | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b_king | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w_king = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_king = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
    }
    U64 w_cone = fill_north(wp, ~b_wall);
    U64 b_cone = fill_south(bp, ~w_wall);
    U64 w_bish = c.wb;
    U64 b_bish = c.bb;
    if (pawns_break(w_cone, b_cone)) {
        return false;
    }
    if ((w_bish | b_bish) != 0) {
        U64 open = ~(w_fixed | b_fixed);
        // and both sides' bishops
        U64 open_east = open & ~FILE_A;
        U64 open_west = open & ~FILE_H;
        U64 wb_seen = 0;
        U64 bb_seen = 0;
        while (((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0) {
            U64 v = (w_bish << 8) | (w_bish >> 8);
            U64 u = (b_bish << 8) | (b_bish >> 8);
            wb_seen = w_bish | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb_seen = b_bish | ((u << 1) & open_east) | ((u >> 1) & open_west);
            v = (wb_seen << 8) | (wb_seen >> 8);
            u = (bb_seen << 8) | (bb_seen >> 8);
            w_bish = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west);
            b_bish = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west);
        }
        if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) {
            return false;   // a bishop meets a pawn's path
        }
    }
    out.w_cone = w_cone;
    out.b_cone = b_cone;
    out.w_king = w_king;
    out.b_king = b_king;
    out.w_bish = w_bish;
    out.b_bish = b_bish;
    out.boxed = 0;
    return true;
}

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
constexpr int MAX_PAIRS = 3;

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
struct Family {
    U64 wp;
    U64 bp;
    U64 wall;
    U64 w_king;
    U64 b_king;
    U64 w_take;
    U64 b_take;
    U64 w_bish;
    U64 b_bish;
    U64 w_cone;
    U64 b_cone;
    U64 w_fixed;
    U64 b_fixed;
};

// lock_level on a family, in place.
inline bool family_level(const Census &c, Family &g, U64 frozen) {
    U64 wp = g.wp;
    U64 bp = g.bp;
    U64 wk = c.wk;
    U64 bk = c.bk;
    U64 wall = g.wall | frozen;
    bool white_frozen = frozen == wk;
    bool black_frozen = frozen == bk;
    U64 near_white = white_frozen ? zone(wk) : 0;
    U64 near_black = black_frozen ? zone(bk) : 0;
    if (pawns_break(fill_north(wp, ~((bp & ~g.w_take) | wall)), fill_south(bp, ~((wp & ~g.b_take) | wall)))) {
        return false;
    }
    U64 w_fixed = wp;
    U64 b_fixed = bp;
    U64 w_king = g.w_king;
    U64 b_king = g.b_king;
    U64 w_take = g.w_take;
    U64 b_take = g.b_take;
    U64 w_wall = ALL;
    U64 b_wall = ALL;
    bool changed = true;
    while (changed) {
        U64 w_wall_before = w_wall;
        U64 b_wall_before = b_wall;
        w_wall = (wp & ~b_take) | wall;
        b_wall = (bp & ~w_take) | wall;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed);
        U64 bf = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed) {
            break;
        }
        U64 w = w_king;
        U64 b = b_king;
        U64 w_open = ~(wf | sideways(south(bf)) | near_black);
        U64 b_open = ~(bf | sideways(north(wf)) | near_white);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        U64 w_east = w_open & ~FILE_A;
        U64 w_west = w_open & ~FILE_H;
        U64 b_east = b_open & ~FILE_A;
        U64 b_west = b_open & ~FILE_H;
        U64 w_seen = 0;
        U64 b_seen = 0;
        while (((w ^ w_seen) | (b ^ b_seen)) != 0) {
            U64 v = w | (w << 8) | (w >> 8);
            U64 u = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        if ((white_frozen && w != wk) || (black_frozen && b != bk)) {
            return false;
        }
        U64 bt = takes_south(b_take | b, b_wall);
        U64 wt = takes_north(w_take | w, w_wall);
        changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
    }
    U64 w_cone = fill_north(wp, ~b_wall);
    U64 b_cone = fill_south(bp, ~w_wall);
    U64 w_bish = g.w_bish;
    U64 b_bish = g.b_bish;
    if (pawns_break(w_cone, b_cone)) {
        return false;
    }
    if ((w_bish | b_bish) != 0) {
        U64 open = ~(w_fixed | b_fixed);
        // and both sides' bishops
        U64 open_east = open & ~FILE_A;
        U64 open_west = open & ~FILE_H;
        U64 wb_seen = 0;
        U64 bb_seen = 0;
        while (((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0) {
            U64 v = (w_bish << 8) | (w_bish >> 8);
            U64 u = (b_bish << 8) | (b_bish >> 8);
            wb_seen = w_bish | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb_seen = b_bish | ((u << 1) & open_east) | ((u >> 1) & open_west);
            v = (wb_seen << 8) | (wb_seen >> 8);
            u = (bb_seen << 8) | (bb_seen >> 8);
            w_bish = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west);
            b_bish = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west);
        }
        if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) {
            return false;
        }
    }
    g.w_king = w_king;
    g.b_king = b_king;
    g.w_take = w_take;
    g.b_take = b_take;
    g.w_bish = w_bish;
    g.b_bish = b_bish;
    g.w_cone = w_cone;
    g.b_cone = b_cone;
    g.w_fixed = w_fixed;
    g.b_fixed = b_fixed;
    return true;
}

// A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
// that have not moved; they must be fixed.
inline int family_proves(const Census &c, Family &g, U64 frozen, U64 held, int ask) {
    if (!family_level(c, g, frozen)) {
        return 0;
    }
    if ((held & ~(g.w_fixed | g.b_fixed)) != 0) {
        return 0;
    }
    Reach s;
    s.w_cone = g.w_cone;
    s.b_cone = g.b_cone;
    s.w_king = g.w_king;
    s.b_king = g.b_king;
    s.w_bish = g.w_bish;
    s.b_bish = g.b_bish;
    s.boxed = 0;
    return ask & ~net_leaks_to(c, s, ask);
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
inline constexpr U8 POWER_OF_3[4] = {
    1, 3, 9, 27
};
inline int families_prove(const Census &c, const Family &first, U64 gaps, int k, U64 frozen, int ask) {
    U64 sets[162];   // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    U64 gap[3];
    for (int i = 0; i < k; i++) {
        gap[i] = bit(lsb(gaps));
        gaps &= gaps - 1;
    }
    sets[0] = first.w_king;
    sets[1] = first.b_king;
    sets[2] = first.w_take;
    sets[3] = first.b_take;
    sets[4] = first.w_bish;
    sets[5] = first.b_bish;
    for (int f = 1; f < POWER_OF_3[k]; f++) {
        if (ask == 0) {
            return 0;
        }
        Family g;
        g.wp = c.wp;
        g.bp = c.bp;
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
            if (state == 1) {
                g.wp = (g.wp & ~pawn) | gap[i];
            } else {
                g.bp = (g.bp & ~pawn) | gap[i];
            }
            int from = 6 * (f - state * POWER_OF_3[i]);
            g.w_king |= sets[from] & ~gap[i];
            g.b_king |= sets[from + 1] & ~gap[i];
            g.w_take |= sets[from + 2];
            g.b_take |= sets[from + 3];
            g.w_bish |= sets[from + 4] & ~gap[i];
            g.b_bish |= sets[from + 5] & ~gap[i];
        }
        ask = family_proves(c, g, frozen, held, ask);
        sets[6 * f] = g.w_king;
        sets[6 * f + 1] = g.b_king;
        sets[6 * f + 2] = g.w_take;
        sets[6 * f + 3] = g.b_take;
        sets[6 * f + 4] = g.w_bish;
        sets[6 * f + 5] = g.b_bish;
    }
    return ask;
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
inline int pairs_level(const Census &c, U64 gaps, int k, U64 frozen, int ask) {
    int rest = ask;
    int proven = 0;
    Reach s;
    if (k <= MAX_PAIRS) {
        Family g;
        g.wp = c.wp;
        g.bp = c.bp;
        g.wall = gaps;
        g.w_king = c.wk;
        g.b_king = c.bk;
        g.w_take = c.wk;
        g.b_take = c.bk;
        g.w_bish = c.wb;
        g.b_bish = c.bb;
        if (!family_level(c, g, frozen)) {
            return 0;
        }
        s.w_cone = g.w_cone;
        s.b_cone = g.b_cone;
        s.w_king = g.w_king;
        s.b_king = g.b_king;
        s.w_bish = g.w_bish;
        s.b_bish = g.b_bish;
        s.boxed = 0;
        if (((south(gaps) | north(gaps)) & ~(g.w_fixed | g.b_fixed)) == 0) {
            rest = ask & ~net_leaks_to(c, s, ask);
            if (rest != 0) {
                proven = families_prove(c, g, gaps, k, frozen, rest);
            }
        }
        rest &= ~proven;
    }
    if (rest != 0 && lock_level(c, frozen, s)) {
        proven |= rest & ~net_leaks_to(c, s, rest);
    }
    return proven;
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
struct Boxes {
    U64 wx;
    U64 bx;
    U64 w_steps;
    U64 b_steps;
    bool wk_holds;
    bool bk_holds;
};

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
inline U64 boxed_steps(U64 knights, U64 rooks, U64 queens, U64 own) {
    U64 straight = rooks | queens;
    U64 steps = sideways(straight) | north(straight) | south(straight) | diagonal(queens);
    if ((steps & ~own) != 0) {
        return 0;
    }
    while (knights != 0) {
        steps |= knight_from[lsb(knights)];
        knights &= knights - 1;
    }
    return (steps & ~own) != 0 ? 0 : steps;
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
inline U64 still_bishops(U64 b, U64 held, U64 enemy_reach) {
    U64 still = b & ~enemy_reach;
    U64 last = 0;
    while (still != last) {
        U64 m = still;
        last = still;
        while (m != 0) {
            U64 one = bit(lsb(m));
            m &= m - 1;
            if ((diagonal(one) & ~(held | last)) != 0) {
                still &= ~one;
            }
        }
    }
    return still;
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
inline bool boxed_level(const Census &c, const Boxes &x, U64 frozen, Reach &out) {
    U64 wp = c.wp;
    U64 bp = c.bp;
    U64 wk = c.wk;
    U64 bk = c.bk;
    U64 wx = x.wx;
    U64 bx = x.bx;
    bool white_frozen = frozen == wk;
    bool black_frozen = frozen == bk;
    U64 near_white = white_frozen ? zone(wk) : 0;
    U64 near_black = black_frozen ? zone(bk) : 0;
    U64 w_cone = wp;
    U64 b_cone = bp;
    U64 w_fixed = wp;
    U64 b_fixed = bp;
    U64 w_king = wk;
    U64 b_king = bk;
    U64 w_bish = c.wb;
    U64 b_bish = c.bb;
    U64 w_take = wk;
    U64 b_take = bk;
    bool changed = true;
    while (changed) {
        U64 w_boxed = wx & ~(b_king | b_bish);
        U64 b_boxed = bx & ~(w_king | w_bish);
        U64 walls = frozen | w_boxed | b_boxed;
        U64 w_wall = (wp & ~b_take) | walls;
        U64 b_wall = (bp & ~w_take) | walls;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed);
        U64 bf = b_fixed & b_wall & north(w_wall | b_fixed);
        U64 wc = fill_north(w_cone, ~b_wall);
        U64 bc = fill_south(b_cone, ~w_wall);
        U64 w_still = still_bishops(c.wb, wf | w_boxed, b_king | b_bish);
        U64 b_still = still_bishops(c.bb, bf | b_boxed, w_king | w_bish);
        U64 w = w_king;
        U64 b = b_king;
        U64 wb = w_bish;
        U64 bb = b_bish;
        U64 open = ~(wf | bf);
        U64 w_open = ~(wf | sideways(south(bf)) | near_black | w_boxed | w_still);
        U64 b_open = ~(bf | sideways(north(wf)) | near_white | b_boxed | b_still);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        U64 w_east = w_open & ~FILE_A;
        U64 w_west = w_open & ~FILE_H;
        U64 b_east = b_open & ~FILE_A;
        U64 b_west = b_open & ~FILE_H;
        U64 w_seen = 0;
        U64 b_seen = 0;
        while (((w ^ w_seen) | (b ^ b_seen)) != 0) {
            U64 v = w | (w << 8) | (w >> 8);
            U64 u = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        // and both sides' bishops
        U64 open_east = open & ~FILE_A;
        U64 open_west = open & ~FILE_H;
        U64 wb_seen = 0;
        U64 bb_seen = 0;
        while (((wb ^ wb_seen) | (bb ^ bb_seen)) != 0) {
            U64 v = (wb << 8) | (wb >> 8);
            U64 u = (bb << 8) | (bb >> 8);
            wb_seen = wb | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb_seen = bb | ((u << 1) & open_east) | ((u >> 1) & open_west);
            v = (wb_seen << 8) | (wb_seen >> 8);
            u = (bb_seen << 8) | (bb_seen >> 8);
            wb = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west);
        }
        U64 bt = takes_south(b_take | b, b_wall);
        U64 wt = takes_north(w_take | w, w_wall);
        changed = wc != w_cone || bc != b_cone || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || wb != w_bish || bb != b_bish || bt != b_take || wt != w_take;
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
    U64 w_last = wx & ~(b_king | b_bish);
    U64 b_last = bx & ~(w_king | w_bish);
    if (pawns_break(w_cone, b_cone)) {
        return false;
    }
    if (((north(sideways(w_cone)) & bx) | (south(sideways(b_cone)) & wx)) != 0) {
        return false;   // a pawn can take one
    }
    if ((white_frozen && w_king != wk) || (black_frozen && b_king != bk)) {
        return false;
    }
    if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) {
        return false;
    }
    // does every step square stay held?
    U64 w_held = w_fixed | w_last | still_bishops(c.wb, w_fixed | w_last, b_king | b_bish) | (white_frozen && x.wk_holds ? wk : 0);
    U64 b_held = b_fixed | b_last | still_bishops(c.bb, b_fixed | b_last, w_king | w_bish) | (black_frozen && x.bk_holds ? bk : 0);
    if (((x.w_steps & ~w_held) | (x.b_steps & ~b_held)) != 0) {
        return false;
    }
    out.w_cone = w_cone;
    out.b_cone = b_cone;
    out.w_king = w_king;
    out.b_king = b_king;
    out.w_bish = w_bish;
    out.b_bish = b_bish;
    out.boxed = wx | bx;
    return true;
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
inline bool rook_or_queen_free(const U64 *b) {
    U64 w = b[WHITE | ROOK] | b[WHITE | QUEEN];
    U64 v = b[BLACK | ROOK] | b[BLACK | QUEEN];
    return ((sideways(w) & ~b[WHITE]) | (sideways(v) & ~b[BLACK])) != 0;
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
inline int boxed_test(const U64 *b, int side, int castling, int ask) {
    U64 wk = b[WHITE | KING];
    U64 bk = b[BLACK | KING];
    U64 none = 0;
    Boxes x;
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN];
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    x.wk_holds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & bit(6)) >> 1) | ((wk & bit(2)) << 1))) == 0;
    x.bk_holds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & bit(62)) >> 1) | ((bk & bit(58)) << 1))) == 0;
    x.w_steps = boxed_steps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wk_holds ? none : wk));
    if (x.wx != 0 && x.w_steps == 0) {
        return 0;
    }
    x.b_steps = boxed_steps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bk_holds ? none : bk));
    if (x.bx != 0 && x.b_steps == 0) {
        return 0;
    }
    Census c;
    take_census(b, side, c);
    U64 held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
    int open = ask;
    Reach s;
    for (int i = 0; i < 3; i++) {
        if (open == 0) {
            break;
        }
        U64 frozen = i == 0 ? 0 : i == 1 ? wk : bk;
        U64 own = i == 1 ? x.wx | c.wb : x.bx | c.bb;
        if (frozen != 0 && (king_from[lsb(frozen)] & ~(held | own)) != 0) {
            continue;
        }
        if (boxed_level(c, x, frozen, s)) {
            open = net_leaks_to(c, s, open);
        }
    }
    return ask & ~open;
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
inline bool mater_stuck(const U64 *b, int flagged) {
    int mater = flagged ^ WHITE;
    bool white = flagged == WHITE;
    U64 pawns = b[flagged | PAWN];
    U64 king = b[flagged | KING];
    U64 enemy_pawns = b[mater | PAWN];
    U64 enemy_king = b[mater | KING];
    U64 occ = pawns | king | enemy_pawns | enemy_king;
    U64 up = ahead(pawns, white);
    U64 enemy_up = ahead(enemy_pawns, !white);
    if ((enemy_up & ~occ) != 0 && (up & ~occ) != 0) {
        return false;
    }
    U64 hits = pawn_hits(pawns, white);
    U64 enemy_hits = pawn_hits(enemy_pawns, !white);
    if ((hits & (enemy_pawns | enemy_king)) != 0) {
        return false;   // a capture is left
    }
    U64 one = up & ~occ;
    U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
    U64 pushes = one | two;
    U64 near = king_from[lsb(enemy_king)];
    U64 steps = king_from[lsb(king)] & ~pawns & ~enemy_hits & ~near;
    bool check = (king & enemy_hits) != 0;
    if (check && steps == 0) {
        return false;   // mated now
    }
    bool stays = pushes != 0 && !check;   // a pawn moves instead: the king stays
    if (steps == 0 && !stays) {
        return true;   // stalemate now
    }
    U64 covered = stays ? king_from[lsb(king)] : ALL;   // next to the king wherever it goes
    U64 m = steps;
    while (m != 0) {
        covered &= king_from[lsb(m)];
        m &= m - 1;
    }
    if ((enemy_up & ~(pawns | enemy_pawns | enemy_king | (steps == 0 ? king : 0))) != 0) {
        return false;   // a pawn may be freed
    }
    if ((enemy_hits & pawns) != 0) {
        return false;   // or take one
    }
    U64 blocked = pawns & ahead(up & occ, !white);   // these pawns keep their attacks
    if ((near & ~(enemy_pawns | pawn_hits(blocked, white) | covered)) != 0) {
        return false;
    }
    if ((pushes & (enemy_hits | near)) != 0) {
        return false;   // a push opens a capture
    }
    return (two & sideways(enemy_pawns)) == 0;   // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
inline bool forced_step(const U64 *b, int side, U64 *after) {
    int them = side ^ WHITE;
    bool white = side == WHITE;
    U64 king = b[side | KING];
    U64 own = b[side | PAWN];
    U64 enemies = b[them | PAWN];
    U64 checking = pawn_hits(king, white) & enemies;
    U64 step = king_from[lsb(king)] & ~own & ~pawn_hits(enemies, !white) & ~king_from[lsb(b[them | KING])];
    if (step == 0 || several(step) || (pawn_hits(checking, !white) & own) != 0) {
        return false;
    }
    for (int i = 0; i < 16; i++) {
        after[i] = b[i];
    }
    after[side | KING] = step;
    after[side] = (b[side] & ~king) | step;
    after[them | PAWN] = enemies & ~step;
    after[them] = b[them] & ~step;
    return true;
}

// One level: of the sides in open, those it leaves open.
inline int one_level(const Census &c, U64 gaps, U64 frozen, int open) {
    if (gaps != 0) {
        return open & ~pairs_level(c, gaps, count(gaps), frozen, open);
    }
    Reach s;
    if (!lock_level(c, frozen, s)) {
        return open;
    }
    return net_leaks_to(c, s, open);
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
inline int simple_test(const U64 *b, int side, int ask) {
    Census c;
    take_census(b, side, c);
    U64 gaps = north(c.wp) & south(c.bp) & ~(c.wp | c.bp);
    int open = one_level(c, gaps, 0, ask);
    if (open != 0) {
        U64 held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
        if ((king_from[lsb(c.wk)] & ~held) == 0) {
            open = one_level(c, gaps, c.wk, open);
        }
        if (open != 0 && (king_from[lsb(c.bk)] & ~held) == 0) {
            open = one_level(c, gaps, c.bk, open);
        }
        if ((open & ask_bit(side)) != 0 && (c.wb | c.bb) == 0 && mater_stuck(b, side)) {
            open &= ~ask_bit(side);
        }
    }
    return ask & ~open;
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
inline int lock_board(const U64 *b, int side, int castling, int ask) {
    U64 bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP];
    U64 simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops;
    if ((b[WHITE] | b[BLACK]) != simple) {
        return rook_or_queen_free(b) ? 0 : boxed_test(b, side, castling, ask);
    }
    if (bishops == 0 && (pawn_hits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0) {
        U64 after[16];
        if (forced_step(b, side, after)) {
            return simple_test(after, side ^ WHITE, ask);
        }
    }
    return simple_test(b, side, ask);
}

// ==== 6. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
inline bool can_move(const U64 *b, int mover, int en_passant) {
    int other = mover ^ WHITE;
    bool white = mover == WHITE;
    U64 pawns = b[mover | PAWN];
    U64 king = b[mover | KING];
    U64 occ = b[WHITE] | b[BLACK];
    int k = lsb(king);
    U64 steps = king_from[k] & ~b[mover];
    if (steps != 0 && (steps & ~attacks_of(b, other, occ & ~king)) != 0) {
        return true;
    }
    if (pawns == 0) {
        return false;
    }
    U64 bishops = b[other | BISHOP] | b[other | QUEEN];
    U64 rooks = b[other | ROOK] | b[other | QUEEN];
    U64 checking = (pawn_hits(king, white) & b[other | PAWN]) | (knight_from[k] & b[other | KNIGHT]) | sliders_on(k, occ, bishops, rooks);
    if (several(checking)) {
        return false;
    }
    U64 evade = checking == 0 ? ALL : squares_between(k, lsb(checking)) | checking;
    U64 pinned = 0;
    U64 snipers = snipers_on(k, bishops, rooks);
    while (snipers != 0) {
        U64 on_line = squares_between(k, lsb(snipers)) & occ;
        snipers &= snipers - 1;
        if (on_line != 0 && !several(on_line)) {
            pinned |= on_line & pawns;
        }
    }
    U64 passant = en_passant < 64 ? bit(en_passant) : 0;
    while (pawns != 0) {
        int from = lsb(pawns);
        U64 pawn = bit(from);
        U64 one = ahead(pawn, white) & ~occ;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        U64 hits = pawn_hits(pawn, white);
        U64 line = (pinned & pawn) != 0 ? line_through(k, from) : ALL;
        U64 capture = hits & passant & line;
        pawns &= pawns - 1;
        if (((one | two | (hits & b[other])) & line & evade) != 0) {
            return true;
        }
        // an en passant capture answers the check of the pawn it takes too
        if (capture != 0 && (checking == 0 || ((ahead(capture, !white) & checking) | (evade & capture)) != 0)) {
            return true;
        }
    }
    return false;
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
inline bool leaves_a_move(const U64 *b, int side, int from, int to, int kind, int now, bool two, bool en_passant, bool quiet) {
    int mater = side ^ WHITE;
    U64 after[16];
    U64 t = bit(to);
    U64 taken = en_passant ? ahead(t, mater == WHITE) : t & b[mater];
    for (int i = 0; i < 16; i++) {
        after[i] = b[i];
    }
    after[side | kind] ^= bit(from);
    after[side] ^= bit(from) | t;
    after[mater | PAWN] &= ~taken;
    after[mater] &= ~taken;
    after[side | now] |= t;
    if (can_move(after, mater, two ? (from + to) >> 1 : 64)) {
        return true;
    }
    return quiet && (attacks_of(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0;
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
inline constexpr U8 PIECE_KINDS[4] = {
    KNIGHT, BISHOP, ROOK, QUEEN
};
inline bool every_move_sticks(const U64 *b, int side, int castling, int en_passant, bool quiet, bool none_is_right) {
    int mater = side ^ WHITE;
    bool white = side == WHITE;
    U64 enemy_pawns = b[mater | PAWN];
    U64 enemy_king = b[mater | KING];
    U64 own = b[side];
    U64 king = b[side | KING];
    U64 occ = b[WHITE] | b[BLACK];
    if (b[mater] != (enemy_pawns | enemy_king)) {
        return false;
    }
    if ((castling & (white ? 3 : 12)) != 0) {
        return false;
    }
    U64 enemy_hits = pawn_hits(enemy_pawns, !white);
    if (!quiet && (several(ahead(enemy_pawns, !white) & ~occ) || several(enemy_hits & own))) {
        return false;
    }
    U64 checking = pawn_hits(king, white) & enemy_pawns;
    bool check = checking != 0;
    bool twice = several(checking);
    bool any = false;
    if (twice && !quiet) {
        return false;
    }
    U64 allowed = !check ? ALL : twice ? 0 : checking;   // in check: the king's steps, and taking the checking pawn
    int k = lsb(king);
    U64 targets = king_from[k] & ~own & ~enemy_hits & ~king_from[lsb(enemy_king)];
    while (targets != 0) {
        any = true;
        if (leaves_a_move(b, side, k, lsb(targets), KING, KING, false, false, quiet)) {
            return false;
        }
        targets &= targets - 1;
    }
    for (int i = 0; i < 4; i++) {
        int kind = PIECE_KINDS[i];
        U64 pieces = b[side | kind];
        while (pieces != 0) {
            int from = lsb(pieces);
            pieces &= pieces - 1;
            targets = 0;
            if (kind == KNIGHT) {
                targets = knight_from[from];
            }
            if (kind == BISHOP || kind == QUEEN) {
                targets |= bishop_from(from, occ);
            }
            if (kind == ROOK || kind == QUEEN) {
                targets |= rook_from(from, occ);
            }
            targets &= ~own & allowed;
            while (targets != 0) {
                any = true;
                if (leaves_a_move(b, side, from, lsb(targets), kind, kind, false, false, quiet)) {
                    return false;
                }
                targets &= targets - 1;
            }
        }
    }
    U64 passant = en_passant == NO_SQUARE ? 0 : bit(en_passant);
    U64 pawns = b[side | PAWN];
    if (check && (twice || (ahead(passant, !white) & checking) == 0)) {
        passant = 0;
    }
    while (pawns != 0) {
        int from = lsb(pawns);
        U64 hits = pawn_hits(bit(from), white);
        U64 one = check ? 0 : ahead(bit(from), white) & ~occ;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        pawns &= pawns - 1;
        targets = one | two | (hits & b[mater] & allowed) | (hits & passant);
        while (targets != 0) {
            int to = lsb(targets);
            any = true;
            targets &= targets - 1;
            if (to < 8 || to > 55) {
                for (int i = 0; i < 4; i++) {
                    if (leaves_a_move(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)) {
                        return false;
                    }
                }
            } else if (leaves_a_move(b, side, from, to, PAWN, PAWN, (two & bit(to)) != 0, (hits & passant & bit(to)) != 0, quiet)) {
                return false;
            }
        }
    }
    return any || (quiet ? none_is_right : !check);
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
inline int only_move(const U64 *b, int side) {
    int other = side ^ WHITE;
    int move = -1;
    bool white = side == WHITE;
    U64 pawns = b[side | PAWN];
    U64 king = b[side | KING];
    U64 occ = b[WHITE] | b[BLACK];
    int k = lsb(king);
    U64 steps = king_from[k] & ~b[side];
    if (steps != 0) {
        steps &= ~attacks_of(b, other, occ & ~king);
    }
    if (several(steps)) {
        return -1;
    }
    if (steps != 0) {
        move = k | (lsb(steps) << 6);
    }
    U64 bishops = b[other | BISHOP] | b[other | QUEEN];
    U64 rooks = b[other | ROOK] | b[other | QUEEN];
    U64 checking = (pawn_hits(king, white) & b[other | PAWN]) | (knight_from[k] & b[other | KNIGHT]) | sliders_on(k, occ, bishops, rooks);
    if (several(checking)) {
        return move;
    }
    U64 evade = checking == 0 ? ALL : squares_between(k, lsb(checking)) | checking;
    U64 pinned = 0;
    U64 snipers = snipers_on(k, bishops, rooks);
    while (snipers != 0) {
        U64 on_line = squares_between(k, lsb(snipers)) & occ;
        snipers &= snipers - 1;
        if (on_line != 0 && !several(on_line)) {
            pinned |= on_line & pawns;
        }
    }
    while (pawns != 0) {
        int from = lsb(pawns);
        U64 pawn = bit(from);
        U64 one = ahead(pawn, white) & ~occ;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        U64 targets = (one | two | (pawn_hits(pawn, white) & b[other])) & evade;
        pawns &= pawns - 1;
        if ((pinned & pawn) != 0) {
            targets &= line_through(k, from);
        }
        if (targets == 0) {
            continue;
        }
        if (move >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0) {
            return -1;   // a promotion is four moves
        }
        move = from | (lsb(targets) << 6);
    }
    return move;
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
inline bool stalemated_on(const U64 *b, int side, int castling, int flagged) {
    int mater = flagged ^ WHITE;
    if (b[flagged] != (b[flagged | PAWN] | b[flagged | KING])) {
        return false;
    }
    if ((b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0) {
        return false;
    }
    if (side == mater) {
        return every_move_sticks(b, mater, castling, NO_SQUARE, true, false);
    }
    int move = only_move(b, flagged);
    if (move < 0) {
        return false;
    }
    int from = move & 63;
    int to = move >> 6;
    U64 f = bit(from);
    U64 t = bit(to);
    U64 after[16];
    for (int i = 0; i < 16; i++) {
        after[i] = b[i];
    }
    after[mater | PAWN] &= ~t;
    after[mater | BISHOP] &= ~t;
    after[mater] &= ~t;
    after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t;
    after[flagged] ^= f | t;
    bool two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16);
    return every_move_sticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
}

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
inline bool kings_stand(const Pieces &p) {
    if (p.white_king == 0 || p.black_king == 0 || several(p.white_king) || several(p.black_king)) {
        return false;
    }
    return (zone(p.white_king) & p.black_king) == 0;
}

// The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
inline void write_boards(const Pieces &p, U64 *b) {
    b[WHITE | PAWN] = p.white_pawns;
    b[BLACK | PAWN] = p.black_pawns;
    b[WHITE | KING] = p.white_king;
    b[BLACK | KING] = p.black_king;
    b[WHITE | BISHOP] = p.white_bishops;
    b[BLACK | BISHOP] = p.black_bishops;
    b[WHITE | KNIGHT] = p.white_knights;
    b[BLACK | KNIGHT] = p.black_knights;
    b[WHITE | ROOK] = p.white_rooks;
    b[BLACK | ROOK] = p.black_rooks;
    b[WHITE | QUEEN] = p.white_queens;
    b[BLACK | QUEEN] = p.black_queens;
    b[WHITE] = p.white_pawns | p.white_king | p.white_bishops | p.white_knights | p.white_rooks | p.white_queens;
    b[BLACK] = p.black_pawns | p.black_king | p.black_bishops | p.black_knights | p.black_rooks | p.black_queens;
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
inline int proven_sides(const Pieces &p, int ask, bool locks, bool stalemates) {
    if (p.en_passant || !kings_stand(p)) {
        return 0;
    }
    U64 b[16];
    write_boards(p, b);
    int side = p.white_to_move ? WHITE : BLACK;
    int castling = (p.white_castles ? 3 : 0) | (p.black_castles ? 12 : 0);
    int proven = locks ? lock_board(b, side, castling, ask) : 0;
    if (stalemates) {
        if ((ask & ~proven & ASK_WHITE) != 0 && stalemated_on(b, side, castling, WHITE)) {
            proven |= ASK_WHITE;
        }
        if ((ask & ~proven & ASK_BLACK) != 0 && stalemated_on(b, side, castling, BLACK)) {
            proven |= ASK_BLACK;
        }
    }
    return proven;
}

// ==== 8. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
inline int next_field(const U8 *text, int n, int i) {
    while (i < n && text[i] != ' ') {
        i++;
    }
    while (i < n && text[i] == ' ') {
        i++;
    }
    return i;
}

// A letter of the castling field: does it name a right whose king and rook stand in place?
inline bool right_stands(const Pieces &p, int c, bool white) {
    U64 king = white ? p.white_king & RANK_1 : p.black_king & RANK_8;
    U64 rooks = white ? p.white_rooks & RANK_1 : p.black_rooks & RANK_8;
    if (king == 0) {
        return false;
    }
    int up = white ? c : c - 32;
    int king_file = lsb(king) & 7;
    while (rooks != 0) {
        int file = lsb(rooks) & 7;
        rooks &= rooks - 1;
        if (up == 'K' && file > king_file) {
            return true;
        }
        if (up == 'Q' && file < king_file) {
            return true;
        }
        if (up != 'K' && up != 'Q' && file == up - 'A' && file != king_file) {
            return true;
        }
    }
    return false;
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
inline constexpr U8 FEN_MAN[128] = {
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108,
    124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11,
    9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
};

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
inline int read_board(Pieces &p, const U8 *text, int n) {
    U64 sets[13];
    int i = 0;
    int sq = 56;
    int end = 64;
    for (int k = 0; k < 13; k++) {
        sets[k] = 0;
    }
    while (i < n && text[i] != ' ') {
        int c = text[i];
        i++;
        if (c == '/') {
            end -= 8;
            sq = end - 8;
            if (end == 0) {
                break;
            }
            continue;
        }
        int man = c < 128 ? FEN_MAN[c] : 11;
        if (sq < end) {
            sets[man & 15] |= bit(sq);
        }
        sq += (man >> 4) + 1;
    }
    p.white_pawns = sets[0];
    p.black_pawns = sets[1];
    p.white_king = sets[2];
    p.black_king = sets[3];
    p.white_bishops = sets[4];
    p.black_bishops = sets[5];
    p.white_knights = sets[6];
    p.black_knights = sets[7];
    p.white_rooks = sets[8];
    p.black_rooks = sets[9];
    p.white_queens = sets[10];
    p.black_queens = sets[11];
    return next_field(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
inline void read_fields(Pieces &p, const U8 *text, int n, int from) {
    bool white = from >= n || text[from] != 'b';
    int i = next_field(text, n, from);
    p.white_to_move = white;
    while (i < n && text[i] != ' ') {
        int c = text[i];
        i++;
        if (c >= 'A' && c <= 'Z' && right_stands(p, c, true)) {
            p.white_castles = true;
        }
        if (c >= 'a' && c <= 'z' && right_stands(p, c, false)) {
            p.black_castles = true;
        }
    }
    i = next_field(text, n, i);
    if (i + 1 >= n) {
        return;
    }
    int target_file = text[i] - 'a';
    int target_rank = text[i + 1] - '1';
    if (target_file < 0 || target_file > 7 || target_rank < 0 || target_rank > 7) {
        return;
    }
    U64 target = bit(8 * target_rank + target_file);
    p.en_passant = (white ? sideways(south(target)) & p.white_pawns : sideways(north(target)) & p.black_pawns) != 0;
}

inline void read_pieces(Pieces &p, const U8 *text, int n) {
    int from = read_board(p, text, n);
    read_fields(p, text, n, from);
}

}  // namespace detail

// Can White (white = true) or Black never be mated, by the lock detector?
inline bool cannot_be_mated(const Pieces &p, bool white) {
    return detail::proven_sides(p, white ? detail::ASK_WHITE : detail::ASK_BLACK, true, true) != 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
inline int never_mated(const Pieces &p) {
    return detail::proven_sides(p, detail::ASK_BOTH, true, true);
}

// Its two halves, for a program that asks them at different times: the lock, and the last rule, the
// stalemated flagged side.
inline bool locked(const Pieces &p, bool white) {
    return detail::proven_sides(p, white ? detail::ASK_WHITE : detail::ASK_BLACK, true, false) != 0;
}

inline bool stalemated_flagged(const Pieces &p, bool white) {
    return detail::proven_sides(p, white ? detail::ASK_WHITE : detail::ASK_BLACK, false, true) != 0;
}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
inline Pieces from_fen(std::string_view fen) {
    Pieces p;
    detail::read_pieces(p, reinterpret_cast<const detail::U8 *>(fen.data()), static_cast<int>(fen.size()));
    return p;
}

}  // namespace mateless::lock_full
