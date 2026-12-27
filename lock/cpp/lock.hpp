// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
#pragma once
#include <cstdint>
#include <string_view>

namespace mateless::lock {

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
    U64 others = 0;   // knights, rooks and queens of both sides
    bool en_passant = false;   // the side to move can capture en passant
};

namespace detail {

using U8 = std::uint8_t;

// ==== 2. Bitboards ====

constexpr U64 ALL = 0xFFFFFFFFFFFFFFFFULL;
constexpr U64 FILE_A = 0x0101010101010101ULL;
constexpr U64 FILE_H = 0x8080808080808080ULL;
constexpr U64 RANK_1 = 0xFFULL;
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

// ==== 3. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
constexpr int ASK_WHITE = 1, ASK_BLACK = 2, ASK_BOTH = 3;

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

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
inline bool lock_level(const Census &c, Reach &out) {
    U64 wp = c.wp;
    U64 bp = c.bp;
    if (pawns_break(fill_north(wp, ~(bp & ~c.wk)), fill_south(bp, ~(wp & ~c.bk)))) {
        return false;
    }
    U64 w_fixed = wp;
    U64 b_fixed = bp;
    U64 w_king = c.wk;
    U64 b_king = c.bk;
    U64 w_take = c.wk;
    U64 b_take = c.bk;
    U64 w_wall = ALL;
    U64 b_wall = ALL;
    bool changed = true;
    while (changed) {
        U64 w_wall_before = w_wall;
        U64 b_wall_before = b_wall;
        w_wall = wp & ~b_take;
        b_wall = bp & ~w_take;
        U64 wf = w_fixed & w_wall & south(b_wall | w_fixed);
        U64 bf = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed) {
            break;
        }
        U64 w = w_king;
        U64 b = b_king;
        U64 w_open = ~(wf | sideways(south(bf)));
        U64 b_open = ~(bf | sideways(north(wf)));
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

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
inline int lock_census(const Census &c, int ask) {
    if ((c.w_twin | c.b_twin) != 0) {
        return 0;
    }
    Reach s;
    if (!lock_level(c, s)) {
        return 0;
    }
    return ask & ~net_leaks_to(c, s, ask);
}

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
inline bool kings_stand(const Pieces &p) {
    if (p.white_king == 0 || p.black_king == 0 || several(p.white_king) || several(p.black_king)) {
        return false;
    }
    return (zone(p.white_king) & p.black_king) == 0;
}

// Of the sides in ask, those the lock proves.
inline int proven_sides(const Pieces &p, int ask) {
    if (p.others != 0 || p.en_passant || !kings_stand(p)) {
        return 0;
    }
    Census c;
    c.wp = p.white_pawns;
    c.bp = p.black_pawns;
    c.wk = p.white_king;
    c.bk = p.black_king;
    c.wb = p.white_bishops;
    c.bb = p.black_bishops;
    c.w_twin = twin_squares(c.wb);
    c.b_twin = twin_squares(c.bb);
    return lock_census(c, ask);
}

// ==== 5. A FEN's pieces ====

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
    p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
    return next_field(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
inline void read_fields(Pieces &p, const U8 *text, int n, int from) {
    bool white = from >= n || text[from] != 'b';
    int i = next_field(text, n, from);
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
    return detail::proven_sides(p, white ? detail::ASK_WHITE : detail::ASK_BLACK) != 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
inline int never_mated(const Pieces &p) {
    return detail::proven_sides(p, detail::ASK_BOTH);
}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
inline Pieces from_fen(std::string_view fen) {
    Pieces p;
    detail::read_pieces(p, reinterpret_cast<const detail::U8 *>(fen.data()), static_cast<int>(fen.size()));
    return p;
}

}  // namespace mateless::lock
