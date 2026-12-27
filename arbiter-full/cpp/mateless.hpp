// Mateless's arbiter, full version: can this side still be mated? One header, C++17, the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A U64 is a set of squares, bit 0 = a1.
#pragma once
#include <cstdint>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>
#include <vector>
#ifdef _MSC_VER
#include <intrin.h>
#endif

namespace mateless {

using U64 = std::uint64_t;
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

// ==== 1. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
constexpr int BLACK = 0, WHITE = 8;
constexpr int PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6;
constexpr int NO_SQUARE = -1;
constexpr int MAX_MOVES = 256;

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
constexpr int FLAG_CASTLE = 1, FLAG_EN_PASSANT = 2, FLAG_DOUBLE = 4, FLAG_PROMOTION = 8;
inline constexpr U8 PROMOTIONS[4] = {
    QUEEN, ROOK, BISHOP, KNIGHT
};

// ==== 2. Bitboards ====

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

// The tables, filled once by build_tables.
inline U64 knight_from[64];
inline U64 king_from[64];
inline U64 white_pawn_from[64];
inline U64 black_pawn_from[64];
inline U64 between[4096];   // [a << 6 | b]: the squares strictly between a and b on one line
inline U64 line_of[4096];   // the whole line through a and b
inline U64 rook_mask[64];
inline U64 bishop_mask[64];
inline int rook_shift[64];
inline int bishop_shift[64];
inline int rook_at[64];
inline int bishop_at[64];
inline U64 slider_from[107648];   // the magic bitboards' attack sets, rooks and bishops
inline U64 rook_open[64];   // on an empty board
inline U64 bishop_open[64];
inline U8 bits_in[512];   // how many bits a number below 512 has
inline bool tables_built = false;

// Magic numbers, found once by random search; building the tables checks every one of them.
inline constexpr U64 ROOK_MAGIC[64] = {
    0x1080004008801020ULL, 0x0840092002C03000ULL, 0x1900200010400900ULL, 0x0880100008000480ULL,
    0x4200100420080200ULL, 0x8100020100080400ULL, 0x0200040110886200ULL, 0x0200008040220411ULL,
    0x0404800084400220ULL, 0x0000401000402000ULL, 0x0086001081220440ULL, 0x0408800800100280ULL,
    0x000A001201040820ULL, 0x8848800200840080ULL, 0x4001000100040200ULL, 0x0442000102105084ULL,
    0x9080010020804100ULL, 0x0040404000201009ULL, 0x0000808010002009ULL, 0x2200090021D00100ULL,
    0x0008008008040080ULL, 0x0004004002010040ULL, 0x0011040008015042ULL, 0x00000A0001768104ULL,
    0x0000800080204009ULL, 0x2010004140002001ULL, 0x9800200280100080ULL, 0x1000100080080080ULL,
    0x0442000A00049020ULL, 0x2100040080020080ULL, 0x0800120400900148ULL, 0x0010040A00128541ULL,
    0x2800804000800030ULL, 0x1010002000400041ULL, 0x4000200011004100ULL, 0x0610008410800800ULL,
    0x0400802402800800ULL, 0xC100020080800400ULL, 0x0002000802000401ULL, 0x0182085882000401ULL,
    0x0220204000808000ULL, 0x2860100040024022ULL, 0x0001002004110040ULL, 0x99101042000A0020ULL,
    0x0004080004008080ULL, 0x0010040002008080ULL, 0x2012004881020004ULL, 0x8300842444820011ULL,
    0x0088403882010200ULL, 0x0820400080210100ULL, 0x0110910040A00300ULL, 0x0801100280080480ULL,
    0x0242009008200600ULL, 0x1002000489500200ULL, 0x0040800200010080ULL, 0x0091800041000080ULL,
    0x0000209300488001ULL, 0x04C1002414824001ULL, 0x020020000B001041ULL, 0x7000100004200901ULL,
    0x8002002004100802ULL, 0x30010002084C0007ULL, 0x0888221800813004ULL, 0x4000002840840112ULL
};
inline constexpr U64 BISHOP_MAGIC[64] = {
    0xA010041108003100ULL, 0x006082020A002900ULL, 0x6810010619200000ULL, 0x08281A0520000408ULL,
    0x0001104001000400ULL, 0x0018901008048400ULL, 0x00040A0210245280ULL, 0x000200210808A402ULL,
    0x9140048410821200ULL, 0x0800091010820041ULL, 0x20504804832202C0ULL, 0x0100091401081000ULL,
    0x8021011140000012ULL, 0x0810020804450400ULL, 0x208B0542109008A2ULL, 0x0080084A08040204ULL,
    0x0040E2A80811244CULL, 0x2505022008008108ULL, 0x0430220100420040ULL, 0x010A040420220040ULL,
    0x1105000290400000ULL, 0x0093001200822120ULL, 0x4000A62048043004ULL, 0x280120048A015004ULL,
    0x006090002A020814ULL, 0x44042000240800D0ULL, 0x01102800040A4400ULL, 0x1004080080220040ULL,
    0x0001001011004024ULL, 0x0010044000805040ULL, 0x0914041200820100ULL, 0x0004821012821480ULL,
    0x0024040500C05021ULL, 0x0088611002080200ULL, 0x0116080A00040020ULL, 0x4000020080080080ULL,
    0x2450450140840040ULL, 0x0000880201484100ULL, 0x0222020404020092ULL, 0x8081110600002E00ULL,
    0x2842101105000801ULL, 0x1100809008001025ULL, 0x00020202221C0400ULL, 0x0422014022009020ULL,
    0x0210046102100C00ULL, 0xC004008082029102ULL, 0x00AA461801101200ULL, 0x0404080080201108ULL,
    0x020542108C205002ULL, 0x0410544804100100ULL, 0x0040910841100000ULL, 0x0400200042021100ULL,
    0x00004204850400C0ULL, 0x0200100410A42102ULL, 0x1040020801210102ULL, 0x0805040410420000ULL,
    0x2884804130100200ULL, 0x800C262201242000ULL, 0x1058000194108800ULL, 0x0014221054420204ULL,
    0x0104000012A02200ULL, 0x0200881003300100ULL, 0x0140400202840100ULL, 0x0402020801010201ULL
};
inline U64 rook_from(int sq, U64 occ) {
    return slider_from[rook_at[sq] + static_cast<int>(((occ & rook_mask[sq]) * ROOK_MAGIC[sq]) >> rook_shift[sq])];
}

inline U64 bishop_from(int sq, U64 occ) {
    return slider_from[bishop_at[sq] + static_cast<int>(((occ & bishop_mask[sq]) * BISHOP_MAGIC[sq]) >> bishop_shift[sq])];
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
inline U64 sliders_on(int sq, U64 occ, U64 bishops, U64 rooks) {
    return (bishop_from(sq, occ) & bishops) | (rook_from(sq, occ) & rooks);
}

inline U64 snipers_on(int sq, U64 bishops, U64 rooks) {
    return (bishop_open[sq] & bishops) | (rook_open[sq] & rooks);
}

inline U64 squares_between(int a, int b) {
    return between[(a << 6) | b];
}

inline U64 line_through(int a, int b) {
    return line_of[(a << 6) | b];
}

inline bool on_board(int file, int rank) {
    return file >= 0 && file < 8 && rank >= 0 && rank < 8;
}

// The squares from sq on in one direction, up to and with the first one of occ.
inline U64 ray(int sq, int df, int dr, U64 occ) {
    U64 w = 0;
    int f = (sq & 7) + df;
    int r = (sq >> 3) + dr;
    while (on_board(f, r)) {
        U64 b = bit(8 * r + f);
        w |= b;
        if ((occ & b) != 0) {
            break;
        }
        f += df;
        r += dr;
    }
    return w;
}

inline U64 rook_rays(int sq, U64 occ) {
    return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ);
}

inline U64 bishop_rays(int sq, U64 occ) {
    return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ);
}

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.
inline int fill_magic(int sq, bool rook, int at) {
    U64 file_ends = RANK_1 | RANK_8;
    U64 rank_ends = FILE_A | FILE_H;
    U64 edges = (file_ends & ~(RANK_1 << (sq & 56))) | (rank_ends & ~(FILE_A << (sq & 7)));
    U64 mask = (rook ? rook_rays(sq, 0) : bishop_rays(sq, 0)) & ~edges;
    U64 magic = rook ? ROOK_MAGIC[sq] : BISHOP_MAGIC[sq];
    U64 occ = 0;
    int bits = count(mask);
    int size = 1 << bits;
    for (int i = 0; i < size; i++) {
        U64 set = rook ? rook_rays(sq, occ) : bishop_rays(sq, occ);
        int slot = at + static_cast<int>((occ * magic) >> (64 - bits));
        if (slider_from[slot] != 0 && slider_from[slot] != set) {
            throw std::logic_error("a magic number is wrong");
        }
        slider_from[slot] = set;
        occ = (occ - mask) & mask;
    }
    if (rook) {
        rook_mask[sq] = mask;
        rook_shift[sq] = 64 - bits;
        rook_at[sq] = at;
    } else {
        bishop_mask[sq] = mask;
        bishop_shift[sq] = 64 - bits;
        bishop_at[sq] = at;
    }
    return at + size;
}

inline void build_tables() {
    if (tables_built) {
        return;
    }
    int at = 0;
    for (int i = 1; i < 512; i++) {
        bits_in[i] = static_cast<U8>(bits_in[i >> 1] + (i & 1));
    }
    for (int sq = 0; sq < 64; sq++) {
        U64 b = bit(sq);
        U64 one = sideways(b);
        U64 two = sideways2(b);
        knight_from[sq] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
        king_from[sq] = zone(b) & ~b;
        white_pawn_from[sq] = sideways(b << 8);
        black_pawn_from[sq] = sideways(b >> 8);
    }
    for (int sq = 0; sq < 64; sq++) {
        at = fill_magic(sq, true, at);
    }
    for (int sq = 0; sq < 64; sq++) {
        at = fill_magic(sq, false, at);
    }
    for (int sq = 0; sq < 64; sq++) {
        rook_open[sq] = rook_from(sq, 0);
        bishop_open[sq] = bishop_from(sq, 0);
    }
    for (int a = 0; a < 64; a++) {
        for (int b = 0; b < 64; b++) {
            U64 ab = bit(a) | bit(b);
            if ((rook_open[a] & bit(b)) != 0) {
                between[(a << 6) | b] = rook_from(a, ab) & rook_from(b, ab);
                line_of[(a << 6) | b] = (rook_open[a] & rook_open[b]) | ab;
            }
            if ((bishop_open[a] & bit(b)) != 0) {
                between[(a << 6) | b] = bishop_from(a, ab) & bishop_from(b, ab);
                line_of[(a << 6) | b] = (bishop_open[a] & bishop_open[b]) | ab;
            }
        }
    }
    tables_built = true;
}

// ==== 3. The position ====

struct Position {
    U64 bb[16]{};   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    int side = 0;   // the side to move
    int en_passant = 0;   // the en passant square, only while a legal capture onto it exists
    int halfmove = 0;   // plies since the last capture or pawn move
    int castling = 0;   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    U8 board[64]{};   // the man on each square
    U8 rights_at[64]{};   // the rights lost when a man leaves or lands on a square
    U8 castling_rook[4]{};   // the square of each right's rook
};

inline U64 men(const Position &p, int man) {
    return p.bb[man];
}

inline U64 occupied(const Position &p) {
    return p.bb[WHITE] | p.bb[BLACK];
}

inline int king_square(const Position &p, int colour) {
    return lsb(p.bb[colour | KING]);
}

inline void copy_position(Position &to, const Position &from) {
    to.side = from.side;
    to.en_passant = from.en_passant;
    to.halfmove = from.halfmove;
    to.castling = from.castling;
    for (int i = 0; i < 16; i++) {
        to.bb[i] = from.bb[i];
    }
    for (int i = 0; i < 64; i++) {
        to.board[i] = from.board[i];
    }
    for (int i = 0; i < 64; i++) {
        to.rights_at[i] = from.rights_at[i];
    }
    for (int i = 0; i < 4; i++) {
        to.castling_rook[i] = from.castling_rook[i];
    }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
inline bool attacked_by(const Position &p, int sq, int by, U64 occ) {
    U64 pawn = by == WHITE ? black_pawn_from[sq] : white_pawn_from[sq];
    if ((pawn & men(p, by | PAWN)) != 0) {
        return true;
    }
    if ((knight_from[sq] & men(p, by | KNIGHT)) != 0) {
        return true;
    }
    if ((king_from[sq] & men(p, by | KING)) != 0) {
        return true;
    }
    U64 queens = men(p, by | QUEEN);
    U64 rooks = men(p, by | ROOK) | queens;
    U64 bishops = men(p, by | BISHOP) | queens;
    if ((rook_open[sq] & rooks) != 0 && (rook_from(sq, occ) & rooks) != 0) {
        return true;
    }
    return (bishop_open[sq] & bishops) != 0 && (bishop_from(sq, occ) & bishops) != 0;
}

// Is the side to move in check?
inline bool in_check(const Position &p) {
    return attacked_by(p, king_square(p, p.side), p.side ^ WHITE, occupied(p));
}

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
    while (r != 0) {
        a |= rook_from(lsb(r), occ);
        r &= r - 1;
    }
    U64 b = bb[by | BISHOP] | bb[by | QUEEN];
    while (b != 0) {
        a |= bishop_from(lsb(b), occ);
        b &= b - 1;
    }
    return a;
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
inline bool en_passant_legal(const Position &p, int from, int to) {
    int us = p.side;
    int them = us ^ WHITE;
    int king = king_square(p, us);
    U64 captured = bit(to ^ 8);
    U64 occ = (occupied(p) & ~bit(from) & ~captured) | bit(to);
    U64 pawn = us == WHITE ? white_pawn_from[king] : black_pawn_from[king];
    if ((pawn & men(p, them | PAWN) & ~captured) != 0) {
        return false;
    }
    if ((knight_from[king] & men(p, them | KNIGHT)) != 0) {
        return false;
    }
    U64 queens = men(p, them | QUEEN);
    if ((rook_from(king, occ) & (men(p, them | ROOK) | queens)) != 0) {
        return false;
    }
    return (bishop_from(king, occ) & (men(p, them | BISHOP) | queens)) == 0;
}

// Can a pawn of the side to move legally capture onto sq en passant?
inline bool can_capture_en_passant(const Position &p, int sq) {
    U64 w = (p.side == WHITE ? black_pawn_from[sq] : white_pawn_from[sq]) & men(p, p.side | PAWN);
    while (w != 0) {
        if (en_passant_legal(p, lsb(w), sq)) {
            return true;
        }
        w &= w - 1;
    }
    return false;
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
struct Context {
    int king;
    int checks;
    U64 evade;
    U64 pinned;
};

inline void look(const Position &p, Context &c) {
    int us = p.side;
    int them = us ^ WHITE;
    int king = king_square(p, us);
    U64 occ = occupied(p);
    U64 queens = men(p, them | QUEEN);
    U64 rooks = men(p, them | ROOK) | queens;
    U64 bishops = men(p, them | BISHOP) | queens;
    U64 pawn = us == WHITE ? white_pawn_from[king] : black_pawn_from[king];
    U64 check = (knight_from[king] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN));
    U64 pinned = 0;
    U64 snipers = (rook_open[king] & rooks) | (bishop_open[king] & bishops);
    while (snipers != 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
        int s = lsb(snipers);
        U64 on_line = between[(king << 6) | s] & occ;
        snipers &= snipers - 1;
        if (on_line == 0) {
            check |= bit(s);
        } else if (!several(on_line)) {
            pinned |= on_line & men(p, us);
        }
    }
    c.king = king;
    c.pinned = pinned;
    c.checks = check == 0 ? 0 : several(check) ? 2 : 1;
    c.evade = check == 0 ? ALL : several(check) ? 0 : between[(king << 6) | lsb(check)] | check;
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
inline bool castling_open(U64 occ, int king, int rook) {
    int rank = king & 56;
    int king_to = rank | (rook > king ? 6 : 2);
    int rook_to = rank | (rook > king ? 5 : 3);
    U64 way = between[(king << 6) | king_to] | between[(rook << 6) | rook_to] | bit(king_to) | bit(rook_to);
    return (way & occ & ~bit(king) & ~bit(rook)) == 0;
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
inline bool castling_safe(const Position &p, int king, int rook, U64 attacks) {
    int them = p.side ^ WHITE;
    int rank = king & 56;
    int king_to = rank | (rook > king ? 6 : 2);
    int rook_to = rank | (rook > king ? 5 : 3);
    if (((between[(king << 6) | king_to] | bit(king_to)) & attacks) != 0) {
        return false;
    }
    // the rook may have stood in a rook's way
    U64 after = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(king_to) | bit(rook_to);
    return (rook_from(king_to, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0;
}

// The legal targets of the king of the side to move: its steps and its castlings.
inline U64 king_targets(const Position &p, const Context &c) {
    int us = p.side;
    int king = c.king;
    U64 occ = occupied(p);
    U64 targets = king_from[king] & ~men(p, us);
    U64 castles = 0;
    if (p.castling != 0 && c.checks == 0) {
        int first = us == WHITE ? 0 : 2;
        for (int i = first; i < first + 2; i++) {
            if (((p.castling >> i) & 1) != 0 && castling_open(occ, king, p.castling_rook[i])) {
                castles |= bit(p.castling_rook[i]);
            }
        }
    }
    if ((targets | castles) == 0) {
        return 0;
    }
    U64 attacks = attacks_of(p.bb, us ^ WHITE, occ & ~bit(king));
    targets &= ~attacks;
    while (castles != 0) {
        int rook = lsb(castles);
        castles &= castles - 1;
        if (castling_safe(p, king, rook, attacks)) {
            targets |= bit(rook);
        }
    }
    return targets;
}

// The legal targets of the man on from, a man of the side to move.
inline U64 targets_of(const Position &p, int from, const Context &c) {
    int kind = p.board[from] & 7;
    int us = p.side;
    if (kind == KING) {
        return king_targets(p, c);
    }
    U64 allowed = c.evade;
    if ((c.pinned & bit(from)) != 0) {
        allowed &= line_of[(c.king << 6) | from];
    }
    if (kind == PAWN) {
        bool white = us == WHITE;
        U64 empty = ~occupied(p);
        U64 one = ahead(bit(from), white) & empty;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty;
        U64 hits = white ? white_pawn_from[from] : black_pawn_from[from];
        U64 targets = (one | two | (hits & men(p, us ^ WHITE))) & allowed;
        if (p.en_passant != NO_SQUARE && (hits & bit(p.en_passant)) != 0 && en_passant_legal(p, from, p.en_passant)) {
            targets |= bit(p.en_passant);
        }
        return targets;
    }
    allowed &= ~men(p, us);
    if (kind == KNIGHT) {
        return knight_from[from] & allowed;
    }
    if (kind == BISHOP) {
        return bishop_from(from, occupied(p)) & allowed;
    }
    if (kind == ROOK) {
        return rook_from(from, occupied(p)) & allowed;
    }
    return (rook_from(from, occupied(p)) | bishop_from(from, occupied(p))) & allowed;
}

// The flags of the move from -> to of a man of this kind.
inline int flags_of(const Position &p, int kind, int from, int to) {
    if (kind == PAWN) {
        if (to == p.en_passant) {
            return FLAG_EN_PASSANT;
        }
        if (to == from + 16 || from == to + 16) {
            return FLAG_DOUBLE;
        }
        return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
    }
    if (kind == KING && (men(p, p.side) & bit(to)) != 0) {
        return FLAG_CASTLE;
    }
    return 0;
}

// The pawns of the side to move that no move is left to, pins and checks aside.
inline U64 stuck_pawns(const Position &p) {
    if (p.en_passant != NO_SQUARE) {
        return 0;
    }
    U64 empty = ~occupied(p);
    U64 enemies = men(p, p.side ^ WHITE);
    U64 free = p.side == WHITE ? (empty >> 8) | sideways(enemies >> 8) : (empty << 8) | sideways(enemies << 8);
    return men(p, p.side | PAWN) & ~free;
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
inline int write_moves(const Position &p, int *out, int at) {
    Context c;
    look(p, c);
    int n = at;
    U64 own = men(p, p.side) & ~stuck_pawns(p);
    while (own != 0) {
        int from = lsb(own);
        int kind = p.board[from] & 7;
        U64 targets = targets_of(p, from, c);
        own &= own - 1;
        while (targets != 0) {
            int to = lsb(targets);
            targets &= targets - 1;
            out[n] = from | (to << 6) | (flags_of(p, kind, from, to) << 12);
            n++;
        }
    }
    return n - at;
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
inline int legal_moves(const Position &p, int *out) {
    return write_moves(p, out, 0);
}

// How many legal moves there are, each promotion counted.
inline int count_moves(const Position &p) {
    Context c;
    look(p, c);
    int n = 0;
    U64 own = men(p, p.side);
    U64 pawns = men(p, p.side | PAWN) & ~c.pinned;
    if (p.en_passant == NO_SQUARE) {   // the pawns that are not pinned, all at once
        bool white = p.side == WHITE;
        U64 empty = ~occupied(p);
        U64 enemies = men(p, p.side ^ WHITE);
        U64 last = white ? RANK_8 : RANK_1;
        U64 one = ahead(pawns, white) & empty;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty & c.evade;
        U64 up = ahead(pawns, white);
        U64 left = (up >> 1) & ~FILE_H & enemies & c.evade;
        U64 right = (up << 1) & ~FILE_A & enemies & c.evade;
        one &= c.evade;
        n = count(one) + count(two) + count(left) + count(right);
        if (((one | left | right) & last) != 0) {
            n += 3 * (count(one & last) + count(left & last) + count(right & last));
        }
        own &= ~pawns;
    }
    while (own != 0) {
        int from = lsb(own);
        U64 targets = targets_of(p, from, c);
        own &= own - 1;
        n += count(targets);
        if ((p.board[from] & 7) == PAWN) {
            n += 3 * count(targets & (RANK_1 | RANK_8));
        }
    }
    return n;
}

// How the side to move stands: PLAYING while it has a legal move.
constexpr int PLAYING = 0, STALEMATED = 1, MATED = 2;
inline int standing(const Position &p) {
    Context c;
    look(p, c);
    int us = p.side;
    U64 own = men(p, us);
    U64 occ = occupied(p);
    if (c.checks == 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
        U64 free = ~c.pinned;
        U64 pawns = men(p, us | PAWN) & free;
        if ((ahead(pawns, us == WHITE) & ~occ) != 0) {
            return PLAYING;
        }
        U64 w = men(p, us | KNIGHT) & free;
        while (w != 0) {
            if ((knight_from[lsb(w)] & ~own) != 0) {
                return PLAYING;
            }
            w &= w - 1;
        }
        w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free;
        while (w != 0) {
            if ((bishop_from(lsb(w), occ) & ~own) != 0) {
                return PLAYING;
            }
            w &= w - 1;
        }
        w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free;
        while (w != 0) {
            if ((rook_from(lsb(w), occ) & ~own) != 0) {
                return PLAYING;
            }
            w &= w - 1;
        }
    }
    if (king_targets(p, c) != 0) {
        return PLAYING;
    }
    if (c.checks == 2 && p.en_passant == NO_SQUARE) {
        return MATED;
    }
    U64 rest = own & ~stuck_pawns(p) & ~bit(c.king);
    while (rest != 0) {
        if (targets_of(p, lsb(rest), c) != 0) {
            return PLAYING;
        }
        rest &= rest - 1;
    }
    return c.checks > 0 ? MATED : STALEMATED;
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
inline U64 make(Position &p, int move, int promotion) {
    int from = move & 63;
    int to = (move >> 6) & 63;
    int flags = move >> 12;
    int us = p.side;
    int them = us ^ WHITE;
    int man = p.board[from];
    int captured = 0;
    int castling = p.castling;
    int halfmove = p.halfmove;
    int en_passant = p.en_passant;
    U64 f = bit(from);
    U64 t = bit(to);
    if ((flags & FLAG_CASTLE) != 0) {
        int rook = us | ROOK;
        int rank = from & 56;
        int king_to = rank | (to > from ? 6 : 2);
        int rook_to = rank | (to > from ? 5 : 3);
        p.bb[man] ^= f ^ bit(king_to);
        p.bb[rook] ^= t ^ bit(rook_to);
        p.bb[us] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p.board[from] = 0;
        p.board[to] = 0;
        p.board[king_to] = static_cast<U8>(man);
        p.board[rook_to] = static_cast<U8>(rook);
        p.halfmove = halfmove + 1;
    } else {
        captured = p.board[to];
        if (captured != 0) {
            p.bb[captured] ^= t;
            p.bb[them] ^= t;
        } else if ((flags & FLAG_EN_PASSANT) != 0) {
            p.bb[them | PAWN] ^= bit(to ^ 8);
            p.bb[them] ^= bit(to ^ 8);
            p.board[to ^ 8] = 0;
        }
        int now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man;
        p.bb[man] ^= f;
        p.bb[now] ^= t;
        p.bb[us] ^= f | t;
        p.board[from] = 0;
        p.board[to] = static_cast<U8>(now);
        p.halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1;
    }
    if (castling != 0) {
        p.castling = castling & ~(p.rights_at[from] | p.rights_at[to]);
    }
    p.side = them;
    p.en_passant = NO_SQUARE;
    if ((flags & FLAG_DOUBLE) != 0 && can_capture_en_passant(p, (from + to) >> 1)) {
        p.en_passant = (from + to) >> 1;
    }
    return static_cast<U64>(move | (man << 16) | (captured << 20) | (castling << 24)) | (static_cast<U64>(en_passant + 1) << 28) | (static_cast<U64>(halfmove) << 35);
}

// Takes back a move, from what make returned.
inline void unmake(Position &p, U64 undo) {
    int low = static_cast<int>(undo & 0x000000000FFFFFFFULL);
    int from = low & 63;
    int to = (low >> 6) & 63;
    int flags = (low >> 12) & 15;
    int man = (low >> 16) & 15;
    int captured = (low >> 20) & 15;
    int them = p.side;
    int us = them ^ WHITE;
    U64 f = bit(from);
    U64 t = bit(to);
    if ((flags & FLAG_CASTLE) != 0) {
        int rook = us | ROOK;
        int rank = from & 56;
        int king_to = rank | (to > from ? 6 : 2);
        int rook_to = rank | (to > from ? 5 : 3);
        p.bb[man] ^= f ^ bit(king_to);
        p.bb[rook] ^= t ^ bit(rook_to);
        p.bb[us] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p.board[king_to] = 0;
        p.board[rook_to] = 0;
        p.board[from] = static_cast<U8>(man);
        p.board[to] = static_cast<U8>(rook);
    } else {
        p.bb[p.board[to]] ^= t;
        p.bb[man] ^= f;
        p.bb[us] ^= f | t;
        p.board[from] = static_cast<U8>(man);
        p.board[to] = static_cast<U8>(captured);
        if (captured != 0) {
            p.bb[captured] ^= t;
            p.bb[them] ^= t;
        } else if ((flags & FLAG_EN_PASSANT) != 0) {
            p.bb[them | PAWN] ^= bit(to ^ 8);
            p.bb[them] ^= bit(to ^ 8);
            p.board[to ^ 8] = static_cast<U8>(them | PAWN);
        }
    }
    p.side = us;
    p.castling = (low >> 24) & 15;
    p.en_passant = static_cast<int>((undo >> 28) & 0x7FULL) - 1;
    p.halfmove = static_cast<int>(undo >> 35);
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
inline U64 lines_of(Position &p, int depth, int *moves, int at) {
    if (depth == 1) {
        return static_cast<U64>(count_moves(p));
    }
    int n = write_moves(p, moves, at);
    U64 lines = 0;
    for (int i = at; i < at + n; i++) {
        int choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
        for (int c = 0; c < choices; c++) {
            U64 undo = make(p, moves[i], PROMOTIONS[c]);
            lines += lines_of(p, depth - 1, moves, at + MAX_MOVES);
            unmake(p, undo);
        }
    }
    return lines;
}

inline U64 perft(Position &p, int depth) {
    if (depth <= 0) {
        return 1;
    }
    std::vector<int> moves(static_cast<std::size_t>(MAX_MOVES * depth));
    U64 lines = lines_of(p, depth, moves.data(), 0);
    return lines;
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
constexpr int WORDS = 4;
inline void write_code(const Position &p, U64 *out, int at) {
    const U64 *b = p.bb;
    U64 pawns = b[1] | b[9];
    U64 kings = b[2] | b[10];
    U64 queens = b[3] | b[11];
    U64 knights = b[4] | b[12];
    U64 rooks = b[5] | b[13];
    U64 bishops = b[6] | b[14];
    U64 middle = kings | queens | bishops;
    U64 last = b[WHITE];
    if (p.castling != 0) {
        for (int i = 0; i < 4; i++) {
            if (((p.castling >> i) & 1) != 0) {
                middle |= bit(p.castling_rook[i]);
            }
        }
    }
    if (p.en_passant != NO_SQUARE) {
        last |= bit(p.en_passant);
    }
    out[at] = pawns | queens | rooks;
    out[at + 1] = middle;
    out[at + 2] = knights | rooks | bishops;
    out[at + 3] = p.side == WHITE ? last : ~last;
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
constexpr int SLOT = 5, FIRST_BITS = 8;
struct PositionSet {
    std::vector<U64> slots;   // 1 << bits slots, with room for 1 << room
    std::vector<U64> spare;   // the table before the last growth, for the next one
    int bits = 0;
    int room = 0;
    int spare_room = 0;
    int generation = 0;
    int used = 0;
};

inline void set_start(PositionSet &s) {
    s.bits = FIRST_BITS;
    s.room = FIRST_BITS;
    s.generation = 1;
    s.used = 0;
    s.spare_room = 0;
    s.slots = std::vector<U64>(static_cast<std::size_t>(SLOT << FIRST_BITS));
    s.spare = std::vector<U64>(static_cast<std::size_t>(SLOT));
}

inline void set_clear(PositionSet &s) {
    while (s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits)) {
        s.bits--;   // as large as the last search needed
    }
    if (s.generation > 2147483392) {
        s.generation = 0;
        for (int i = 0; i < (SLOT << s.room); i++) {
            s.slots[i] = 0;
        }
        for (int i = 0; i < (SLOT << s.spare_room); i++) {
            s.spare[i] = 0;
        }
    }
    s.generation++;
    s.used = 0;
}

// Where in a table of 1 << bits slots the search for a code begins.
inline int code_hash(U64 a, U64 b, U64 c, U64 d, int bits) {
    U64 mixed = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16));
    return static_cast<int>((mixed * 0x9E3779B97F4A7C15ULL) >> (64 - bits));
}

// The slot of the code k[at..]: its own, or the free one where it goes.
inline int set_find(const PositionSet &s, const U64 *k, int at) {
    U64 a = k[at];
    U64 b = k[at + 1];
    U64 c = k[at + 2];
    U64 d = k[at + 3];
    int slot = code_hash(a, b, c, d, s.bits);
    int last = (1 << s.bits) - 1;
    int i = SLOT * slot;
    while (static_cast<int>(s.slots[i] >> 16) == s.generation && (s.slots[i + 1] != a || s.slots[i + 2] != b || s.slots[i + 3] != c || s.slots[i + 4] != d)) {
        slot = (slot + 1) & last;
        i = SLOT * slot;
    }
    return i;
}

// Twice the slots: the positions move into the other table, under a new generation.
inline void set_grow(PositionSet &s) {
    std::vector<U64> old = std::move(s.slots);
    int size = 1 << s.bits;
    int before = s.generation;
    int room = s.room;
    s.bits++;
    if (s.spare_room < s.bits) {
        s.spare = std::vector<U64>(static_cast<std::size_t>(SLOT << s.bits));
        s.spare_room = s.bits;
    }
    s.slots = s.spare;
    s.room = s.spare_room;
    s.spare = old;
    s.spare_room = room;
    s.generation++;
    for (int i = 0; i < SLOT * size; i += 5) {
        if (static_cast<int>(old[i] >> 16) != before) {
            continue;
        }
        int to = set_find(s, old.data(), i + 1);
        s.slots[to] = (static_cast<U64>(s.generation) << 16) | (old[i] & 0x000000000000FFFFULL);
        for (int j = 1; j < SLOT; j++) {
            s.slots[to + j] = old[i + j];
        }
    }
}

inline bool set_has(const PositionSet &s, const U64 *k, int at) {
    return static_cast<int>(s.slots[set_find(s, k, at)] >> 16) == s.generation;
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
inline int set_put(PositionSet &s, const U64 *k, int at, int tag) {
    int i = set_find(s, k, at);
    if (static_cast<int>(s.slots[i] >> 16) == s.generation) {
        return static_cast<int>(s.slots[i] & 0x000000000000FFFFULL);
    }
    s.slots[i] = (static_cast<U64>(s.generation) << 16) | static_cast<U64>(tag);
    for (int j = 0; j < WORDS; j++) {
        s.slots[i + 1 + j] = k[at + j];
    }
    s.used++;
    if (10 * s.used > (7 << s.bits)) {
        set_grow(s);
    }
    return -1;
}

// A new tag for a code of the set.
inline void set_tag(PositionSet &s, const U64 *k, int at, int tag) {
    int i = set_find(s, k, at);
    s.slots[i] = (static_cast<U64>(s.generation) << 16) | static_cast<U64>(tag);
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
constexpr int ASK_WHITE = 1, ASK_BLACK = 2, ASK_BOTH = 3;
inline int ask_bit(int colour) {
    return colour == WHITE ? ASK_WHITE : ASK_BLACK;
}

// The material test: has the mater of `flagged` too little material to mate at all?
inline bool material_test(const Position &p, int flagged) {
    int mater = flagged ^ WHITE;
    if ((men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0) {
        return false;
    }
    U64 knights = men(p, mater | KNIGHT);
    U64 bishops = men(p, mater | BISHOP);
    if ((knights | bishops) == 0) {
        return men(p, mater | PAWN) == 0;
    }
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0) {
        return false;
    }
    U64 own_knights = men(p, flagged | KNIGHT);
    U64 own_bishops = men(p, flagged | BISHOP);
    if (knights != 0) {
        return bishops == 0 && !several(knights) && (own_knights | own_bishops | men(p, flagged | ROOK)) == 0;
    }
    bool dark = (bishops & DARK_SQUARES) != 0;
    bool light = (bishops & ~DARK_SQUARES) != 0;
    if (dark && light) {
        return false;
    }
    return (own_knights | (own_bishops & (dark ? ~DARK_SQUARES : DARK_SQUARES))) == 0;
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

inline int lock_test(const Position &p, int ask) {
    return p.en_passant != NO_SQUARE ? 0 : lock_board(p.bb, p.side, p.castling, ask);
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
constexpr int TEST_MATERIAL = 1, TEST_LOCK = 2, TEST_BOTH = 3;

// Of the sides in ask, those the static tests in `tests` prove.
inline int static_tests(const Position &p, int ask, int tests) {
    int proven = 0;
    if ((tests & TEST_MATERIAL) != 0) {
        if ((ask & ASK_WHITE) != 0 && material_test(p, WHITE)) {
            proven |= ASK_WHITE;
        }
        if ((ask & ASK_BLACK) != 0 && material_test(p, BLACK)) {
            proven |= ASK_BLACK;
        }
    }
    if ((tests & TEST_LOCK) != 0 && (ask & ~proven) != 0) {
        proven |= lock_test(p, ask & ~proven);
    }
    return proven;
}

// Is the side to move in a pawn's check?
inline bool pawn_check(const Position &p) {
    return (pawn_hits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0;
}

// ==== 9. The stuck mater and the stalemated side, move by move ====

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

// The stuck mater, for the side to move.
inline bool stuck_mater(const Position &p, int flagged) {
    return p.side == flagged && every_move_sticks(p.bb, flagged, p.castling, p.en_passant, false, true);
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

inline bool stalemated_side(const Position &p, int flagged) {
    return p.en_passant == NO_SQUARE && stalemated_on(p.bb, p.side, p.castling, flagged);
}

// Of the sides in ask not yet in proven, those it proves, with proven.
inline int stalemated_sides(const Position &p, int ask, int proven) {
    int open = ask & ~proven;
    if ((open & ASK_WHITE) != 0 && stalemated_side(p, WHITE)) {
        proven |= ASK_WHITE;
    }
    if ((open & ASK_BLACK) != 0 && stalemated_side(p, BLACK)) {
        proven |= ASK_BLACK;
    }
    return proven;
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
constexpr int MAX_LEFT = 40, LEVELS = 21, FAR = 63, EXACT_MEN = 4, MAX_PLACES = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
constexpr int MATER_KING = 7, OTHER_KING = 0;

// The region of one pawn structure and one mater.
struct Region {
    bool started = false;
    U64 wp = 0;   // the pawns
    U64 bp = 0;
    int mater = 0;   // helpers: how many men besides the king the side asked about has
    int helpers = 0;
    U64 kings = 0;   // where the king asked about may stand
    int depth = 0;   // the tables go this many moves deep
    int stamp = 0;   // what is stamped lower belongs to a region before this one
    std::vector<int> made;   // [index * 64 + square]: the stamp of the man's rows of tables
    std::vector<U64> reach;   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    std::vector<U64> hits;   // and what it may then attack
    std::vector<U64> attack;   // [index * 64 + square]: what it attacks from there
    std::vector<U8> moves;   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    std::vector<U8> slot;   // [k * 64 + square]: the square's number in the net on k
    std::vector<U8> flight;   // [k * 9 + number]: the other way round
    std::vector<U64> net;   // [k]: the squares of the net on k
    std::vector<int> whole;   // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below first_front
    std::vector<int> front_at;
    std::vector<int> fronts;   // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    int first_front = 0;
    int fronts_used = 0;
    int fronts_size = 0;
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    std::vector<U64> places;
    std::vector<int> place_slots;   // their hash table: first_place + number, or less for a free slot
    int first_place = 0;
    int places_used = 0;
    int places_size = 0;
    std::vector<int> gap_at;   // [placement * 64 + k]: where in gaps the list for a mate on k begins
    std::vector<int> gaps;   // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    int gaps_used = 0;
    int gaps_size = 0;
};

constexpr int PLACE = 5;
inline void region_start(Region &r) {
    r.started = true;
    r.mater = -1;
    r.stamp = 0;
    r.made = std::vector<int>(static_cast<std::size_t>(512));
    r.reach = std::vector<U64>(static_cast<std::size_t>(512 * LEVELS));
    r.hits = std::vector<U64>(static_cast<std::size_t>(512 * LEVELS));
    r.attack = std::vector<U64>(static_cast<std::size_t>(512));
    r.moves = std::vector<U8>(static_cast<std::size_t>(512 * 64));
    r.slot = std::vector<U8>(static_cast<std::size_t>(4096));
    r.flight = std::vector<U8>(static_cast<std::size_t>(64 * 9));
    r.net = std::vector<U64>(static_cast<std::size_t>(64));
    r.whole = std::vector<int>(static_cast<std::size_t>(64));
    r.front_at = std::vector<int>(static_cast<std::size_t>(512 * 64));
    r.fronts_used = 1;
    r.fronts_size = 4096;
    r.fronts = std::vector<int>(static_cast<std::size_t>(r.fronts_size));
    r.first_place = 1;
    r.places_used = 0;
    r.places_size = 256;
    r.places = std::vector<U64>(static_cast<std::size_t>(PLACE * r.places_size));
    r.place_slots = std::vector<int>(static_cast<std::size_t>(2 * r.places_size));
    r.gap_at = std::vector<int>(static_cast<std::size_t>(64 * r.places_size));
    r.gaps_size = 4096;
    r.gaps = std::vector<int>(static_cast<std::size_t>(r.gaps_size));
}

inline void forget_places(Region &r) {
    r.first_place += r.places_used;
    r.places_used = 0;
    r.gaps_used = 0;
    if (r.first_place < 1073741824) {
        return;
    }
    r.first_place = 1;
    for (int i = 0; i < 2 * r.places_size; i++) {
        r.place_slots[i] = 0;
    }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
inline void region_open(Region &r, U64 wp, U64 bp, int mater, int helpers, int depth) {
    U64 mater_hits = mater == WHITE ? pawn_hits(wp, true) : pawn_hits(bp, false);
    U64 own = mater == WHITE ? bp : wp;
    r.wp = wp;
    r.bp = bp;
    r.mater = mater;
    r.helpers = helpers;
    r.depth = depth;
    r.kings = ~(wp | bp | mater_hits);
    r.stamp++;
    if (r.fronts_used > 1000000) {
        for (int i = 0; i < 512 * 64; i++) {
            r.front_at[i] = 0;
        }
        r.fronts_used = 1;
    }
    r.first_front = r.fronts_used;
    U64 rest = r.kings;
    while (rest != 0) {
        int k = lsb(rest);
        int n = 1;
        U64 flights = king_from[k] & ~own & ~mater_hits;
        rest &= rest - 1;
        r.net[k] = flights | bit(k);
        r.slot[k * 64 + k] = 0;
        r.flight[k * 9] = static_cast<U8>(k);
        while (flights != 0) {
            int sq = lsb(flights);
            flights &= flights - 1;
            r.slot[k * 64 + sq] = static_cast<U8>(n);
            r.flight[k * 9 + n] = static_cast<U8>(sq);
            n++;
        }
        r.whole[k] = (1 << n) - 1;
    }
    for (int sq = 0; sq < 64; sq++) {   // what each man attacks, the pawns alone on the board
        U64 rook = rook_from(sq, wp | bp);
        U64 bishop = bishop_from(sq, wp | bp);
        r.attack[OTHER_KING * 64 + sq] = king_from[sq];
        r.attack[MATER_KING * 64 + sq] = king_from[sq];
        r.attack[KNIGHT * 64 + sq] = knight_from[sq];
        r.attack[BISHOP * 64 + sq] = bishop;
        r.attack[ROOK * 64 + sq] = rook;
        r.attack[QUEEN * 64 + sq] = rook | bishop;
    }
    forget_places(r);
}

inline bool rows_made(const Region &r, int row) {
    return r.made[row] == r.stamp;
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
inline void make_rows(Region &r, int index, int sq) {
    int from = index * 64 + sq;
    U64 open = ~(r.wp | r.bp);
    U64 seen = bit(sq);
    U64 hits = r.attack[from];
    r.made[from] = r.stamp;
    if (index == MATER_KING || index == OTHER_KING) {   // a king never steps where a pawn attacks
        bool white = (index == MATER_KING) == (r.mater == WHITE);
        open &= ~(white ? pawn_hits(r.bp, false) : pawn_hits(r.wp, true));
    }
    for (int to = 0; to < 64; to++) {
        r.moves[from * 64 + to] = FAR;
    }
    r.moves[from * 64 + sq] = 0;
    r.reach[from * LEVELS] = seen;
    r.hits[from * LEVELS] = hits;
    for (int m = 1; m <= r.depth; m++) {
        U64 fresh = hits & open & ~seen;
        seen |= fresh;
        while (fresh != 0) {
            int to = lsb(fresh);
            fresh &= fresh - 1;
            hits |= r.attack[index * 64 + to];
            r.moves[from * 64 + to] = static_cast<U8>(m);
        }
        r.reach[from * LEVELS + m] = seen;
        r.hits[from * LEVELS + m] = hits;
    }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
inline int make_front(Region &r, int index, int sq, int k) {
    if (r.fronts_used + 600 > r.fronts_size) {
        r.fronts.resize(static_cast<std::size_t>(2 * r.fronts_size));
        r.fronts_size *= 2;
    }
    int at = r.fronts_used;
    int end = at + 1;
    int all = 0;
    int from = (index * 64 + sq) * LEVELS;
    // a man never stands on k, and the mater's king neither gives the check nor stands next to k
    U64 net = index == MATER_KING ? r.net[k] & ~bit(k) : r.net[k];
    U64 before = 0;
    U64 useful = 0;   // the squares it covers something from
    U64 rest = net;
    while (rest != 0) {
        useful |= r.attack[index * 64 + lsb(rest)];
        rest &= rest - 1;
    }
    useful &= index == MATER_KING ? ~king_from[k] & ~bit(k) : ~bit(k);
    for (int m = 0; m <= r.depth; m++) {
        U64 squares = r.reach[from + m] & ~before & useful;
        before = r.reach[from + m];
        while (squares != 0) {
            U64 w = r.attack[index * 64 + lsb(squares)] & net;
            int mask = 0;
            squares &= squares - 1;
            while (w != 0) {
                mask |= 1 << r.slot[k * 64 + lsb(w)];
                w &= w - 1;
            }
            bool useless = false;
            for (int i = at + 1; i < end; i++) {
                if ((r.fronts[i] & mask) == mask) {
                    useless = true;
                }
            }
            if (useless) {
                continue;
            }
            int kept = at + 1;   // drop the ways of the same cost that cover less
            for (int i = at + 1; i < end; i++) {
                int way = r.fronts[i];
                if ((way >> 9) == m && (way & 511 & ~mask) == 0) {
                    continue;
                }
                r.fronts[kept] = way;
                kept++;
            }
            r.fronts[kept] = (m << 9) | mask;
            end = kept + 1;
            all |= mask;
        }
    }
    r.fronts[at] = all;
    r.fronts[end] = -1;
    r.fronts_used = end + 1;
    r.front_at[(index * 64 + sq) * 64 + k] = at;
    return at;
}

// The searches under a move rule (section 11 has the others): one region at a time.
struct Clock {
    Region regions[2]{};   // the last region of each mater: 0 Black, 1 White
    Region *region = nullptr;
    int mater_index[16]{};   // the men on the board now, but the pawns
    int mater_square[16]{};
    int mater_men = 0;
    int helper_index[16]{};
    int helper_square[16]{};
    int helpers = 0;
    int king = 0;
    U64 pushes[2]{};   // by colour: where its pawns can step, what they attack, the pawns worth taking
    U64 pawns_hit[2]{};
    U64 prey[2]{};
    bool pawn_takes[2]{};   // can one of its pawns take a pawn; is a man worth taking
    bool victim[16]{};
    int found[256]{};   // the list being made; no way of this many moves or more can add to it
    int found_count = 0;
    int limit = 0;
    int front[16]{};   // the men's fronts, and all that the men from each on can cover
    int beyond[17]{};
};

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
inline void add_gap(Clock &c, int cost, int open) {
    int n = 0;
    for (int i = 0; i < c.found_count; i++) {
        if ((c.found[i] >> 9) <= cost && (c.found[i] & 511 & ~open) == 0) {
            return;
        }
    }
    for (int i = 0; i < c.found_count; i++) {
        int gap = c.found[i];
        if ((gap >> 9) >= cost && (open & ~gap) == 0) {
            continue;
        }
        c.found[n] = gap;
        n++;
    }
    c.found[n] = (cost << 9) | open;
    c.found_count = n + 1;
    if (open == 0) {
        c.limit = cost;
    }
}

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
inline bool may_leave(const Clock &c, int open) {
    return (open & 1) == 0 && bits_in[open] <= c.helpers;
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
inline void cover_net(Clock &c, int whole, int j, int cost, int covered) {
    const int *fronts = c.region->fronts.data();
    int best = whole & ~(covered | c.beyond[j]);
    int i = c.front[j] + 1;
    if (!may_leave(c, best)) {
        return;
    }
    for (int f = 0; f < c.found_count; f++) {
        if ((c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) == 0) {
            return;
        }
    }
    if (j == c.mater_men - 1) {
        if (may_leave(c, whole & ~covered)) {
            add_gap(c, cost, whole & ~covered);
        }
        while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
            int open = whole & ~(covered | fronts[i]);
            if (may_leave(c, open)) {
                add_gap(c, cost + (fronts[i] >> 9), open);
            }
            i++;
        }
        return;
    }
    cover_net(c, whole, j + 1, cost, covered);
    while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
        cover_net(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511));
        i++;
    }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
inline bool make_gaps(Clock &c, int place, int k) {
    Region &r = (*c.region);
    int whole = r.whole[k];
    c.found_count = 0;
    c.limit = r.depth + 1;
    c.beyond[c.mater_men] = 0;
    for (int j = c.mater_men - 1; j >= 0; j--) {
        int at = r.front_at[(c.mater_index[j] * 64 + c.mater_square[j]) * 64 + k];
        if (at < r.first_front) {
            at = make_front(r, c.mater_index[j], c.mater_square[j], k);
        }
        c.front[j] = at;
        c.beyond[j] = c.beyond[j + 1] | r.fronts[at];
    }
    if (c.mater_men <= EXACT_MEN) {
        cover_net(c, whole, 0, 0, 0);
    } else {
        for (int m = 0; m <= r.depth; m++) {
            int open = whole;
            for (int j = 0; j < c.mater_men; j++) {
                int i = c.front[j] + 1;
                while (r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m) {
                    open &= ~r.fronts[i];
                    i++;
                }
            }
            if (may_leave(c, open)) {
                add_gap(c, m, open);
            }
        }
    }
    if (c.found_count == 0) {
        return false;
    }
    if (r.gaps_used + 257 > r.gaps_size) {
        r.gaps.resize(static_cast<std::size_t>(2 * r.gaps_size));
        r.gaps_size *= 2;
    }
    r.gap_at[place * 64 + k] = r.gaps_used;
    for (int i = 0; i < c.found_count; i++) {   // the cheapest first
        int gap = c.found[i];
        int j = r.gaps_used + i;
        while (j > r.gaps_used && r.gaps[j - 1] > gap) {
            r.gaps[j] = r.gaps[j - 1];
            j--;
        }
        r.gaps[j] = gap;
    }
    r.gaps_used += c.found_count;
    r.gaps[r.gaps_used] = -1;
    r.gaps_used++;
    return true;
}

inline int place_hash(U64 a, U64 b, U64 c) {
    return static_cast<int>(((a ^ ((b << 21) | (b >> 43)) ^ ((c << 42) | (c >> 22))) * 0x9E3779B97F4A7C15ULL) >> 33);
}

// The number of the placement of the mater's men.
inline int find_place(Region &r, U64 a, U64 b, U64 c) {
    int last = 2 * r.places_size - 1;
    int slot = place_hash(a, b, c) & last;
    while (r.place_slots[slot] >= r.first_place) {
        int number = r.place_slots[slot] - r.first_place;
        int i = PLACE * number;
        if (r.places[i] == a && r.places[i + 1] == b && r.places[i + 2] == c) {
            return number;
        }
        slot = (slot + 1) & last;
    }
    if (r.places_used == r.places_size) {
        if (r.places_size == MAX_PLACES) {
            forget_places(r);
        } else {
            int size = r.places_size;
            r.places_size = 2 * size;
            r.places.resize(static_cast<std::size_t>(2 * PLACE * size));
            r.gap_at.resize(static_cast<std::size_t>(128 * size));
            r.place_slots = std::vector<int>(static_cast<std::size_t>(4 * size));
            last = 4 * size - 1;
            for (int i = 0; i < size; i++) {
                U64 x = r.places[PLACE * i];
                U64 y = r.places[PLACE * i + 1];
                U64 z = r.places[PLACE * i + 2];
                slot = place_hash(x, y, z) & last;
                while (r.place_slots[slot] != 0) {
                    slot = (slot + 1) & last;
                }
                r.place_slots[slot] = r.first_place + i;
            }
        }
        return find_place(r, a, b, c);
    }
    int place = r.places_used;
    int at = PLACE * place;
    r.places[at] = a;
    r.places[at + 1] = b;
    r.places[at + 2] = c;
    r.places[at + 3] = 0;
    r.places[at + 4] = 0;
    r.place_slots[slot] = r.first_place + place;
    r.places_used++;
    return place;
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
inline bool helpers_stand(const Clock &c, int k, int open, int used, int moves) {
    if (open == 0) {
        return true;
    }
    const Region &r = (*c.region);
    int number = lsb(static_cast<U64>(open));
    int sq = r.flight[k * 9 + number];
    for (int j = 0; j < c.helpers; j++) {
        int need = r.moves[(c.helper_index[j] * 64 + c.helper_square[j]) * 64 + sq];
        if (((used >> j) & 1) == 0 && need <= moves && helpers_stand(c, k, open & (open - 1), used | (1 << j), moves - need)) {
            return true;
        }
    }
    return false;
}

// Can the side asked about be mated within `left` plies?
inline bool mate_in_time(Clock &c, const Position &p, int left) {
    Region &r = (*c.region);
    bool mater_moves = p.side == r.mater;
    int most = mater_moves ? (left + 1) >> 1 : left >> 1;   // the moves each side has
    int own = mater_moves ? most - 1 : most;
    if (most < 1) {
        return false;
    }
    U64 checks = 0;   // the squares some man may attack by then: any but the king, any
    U64 covered = 0;
    for (int j = 0; j < c.mater_men; j++) {
        U64 hits = r.hits[(c.mater_index[j] * 64 + c.mater_square[j]) * LEVELS + most];
        if (c.mater_index[j] != MATER_KING) {
            checks |= hits;
        }
        covered |= hits;
    }
    U64 squares = r.reach[c.king * LEVELS + own] & r.kings & checks;
    if (squares == 0) {
        return false;
    }
    const U64 *b = p.bb;
    int m = r.mater;
    U64 queens = b[m | QUEEN];
    U64 rooks = b[m | ROOK];
    U64 bishops = b[m | BISHOP];
    U64 knights = b[m | KNIGHT];
    U64 king = b[m | KING];
    int place = find_place(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king);
    int at = PLACE * place;
    squares &= ~r.places[at + 4];
    while (squares != 0) {
        int k = lsb(squares);
        U64 open = r.net[k] & ~covered;
        squares &= squares - 1;
        if (open != 0 && (c.helpers == 0 || (several(open) && count(open) > c.helpers))) {
            continue;
        }
        if ((r.places[at + 3] & bit(k)) == 0) {
            r.places[at + 3] |= bit(k);
            if (!make_gaps(c, place, k)) {
                r.places[at + 4] |= bit(k);
            }
        }
        if ((r.places[at + 4] & bit(k)) != 0) {
            continue;
        }
        int i = r.gap_at[place * 64 + k];
        int spare = own - r.moves[c.king * 64 + k];
        while (r.gaps[i] >= 0 && (r.gaps[i] >> 9) <= most) {
            if (helpers_stand(c, k, r.gaps[i] & 511, 0, spare)) {
                return true;
            }
            i++;
        }
    }
    return false;
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
inline bool exit_in_time(const Clock &c, const Position &p, int left) {
    const Region &r = (*c.region);
    int us = p.side >> 3;
    if (p.en_passant != NO_SQUARE) {
        return true;
    }
    if (left >= 2 && ((c.pushes[0] | c.pushes[1]) != 0 || c.pawn_takes[0] || c.pawn_takes[1])) {
        return true;
    }
    if ((c.pushes[us] & ~occupied(p)) != 0 || c.pawn_takes[us]) {
        return true;
    }
    for (int by = 0; by < 2; by++) {
        // the moves of the side that takes, and those of the other one before the last of them
        int most = by == us ? (left + 1) >> 1 : left >> 1;
        int other = by == us ? most - 1 : most;
        if (most < 1) {
            continue;
        }
        bool mater = (by << 3) == r.mater;
        U64 met = 0;   // where a man worth taking may stand by then
        int men_taken = mater ? c.helpers : c.mater_men;
        int men_taking = mater ? c.mater_men : c.helpers;
        for (int j = 0; j < men_taken; j++) {
            int index = mater ? c.helper_index[j] : c.mater_index[j];
            int sq = mater ? c.helper_square[j] : c.mater_square[j];
            if (index != MATER_KING && c.victim[(by == 0 ? WHITE : BLACK) | index]) {
                met |= r.reach[(index * 64 + sq) * LEVELS + other];
            }
        }
        if ((met & c.pawns_hit[by]) != 0) {
            return true;
        }
        for (int j = 0; j < men_taking; j++) {
            int index = mater ? c.mater_index[j] : c.helper_index[j];
            int sq = mater ? c.mater_square[j] : c.helper_square[j];
            int row = index * 64 + sq;
            if ((r.reach[row * LEVELS + most] & met & ~bit(sq)) != 0 || (r.hits[row * LEVELS + most - 1] & c.prey[by]) != 0) {
                return true;
            }
        }
        if (!mater) {
            if ((r.reach[c.king * LEVELS + most] & met & ~bit(c.king)) != 0 || (r.hits[c.king * LEVELS + most - 1] & c.prey[by]) != 0) {
                return true;
            }
        }
    }
    return false;
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
inline bool in_time(Clock &c, const Position &p, int left) {
    Region &r = (*c.region);
    U64 mater = men(p, r.mater) & ~men(p, r.mater | PAWN);
    U64 others = men(p, r.mater ^ WHITE) & ~men(p, (r.mater ^ WHITE) | PAWN);
    c.mater_men = 0;
    while (mater != 0) {
        int sq = lsb(mater);
        int kind = p.board[sq] & 7;
        mater &= mater - 1;
        if (kind == KING) {
            kind = MATER_KING;
        }
        if (!rows_made(r, kind * 64 + sq)) {
            make_rows(r, kind, sq);
        }
        c.mater_index[c.mater_men] = kind;
        c.mater_square[c.mater_men] = sq;
        c.mater_men++;
    }
    c.helpers = 0;
    while (others != 0) {
        int sq = lsb(others);
        int kind = p.board[sq] & 7;
        others &= others - 1;
        if (kind == KING) {
            kind = OTHER_KING;
        }
        if (!rows_made(r, kind * 64 + sq)) {
            make_rows(r, kind, sq);
        }
        if (kind == OTHER_KING) {
            c.king = sq;
            continue;
        }
        c.helper_index[c.helpers] = kind;
        c.helper_square[c.helpers] = sq;
        c.helpers++;
    }
    return exit_in_time(c, p, left) || mate_in_time(c, p, left);
}

// Does taking this man leave the mater without the material to mate?
inline bool dead_without(const Position &p, int mater, int man) {
    int q = count(men(p, mater | QUEEN));
    int r = count(men(p, mater | ROOK));
    int b = count(men(p, mater | BISHOP));
    int n = count(men(p, mater | KNIGHT));
    int pawns = count(men(p, mater | PAWN));
    int others = count(men(p, mater ^ WHITE)) - 1;
    if ((man & WHITE) != mater) {
        others--;
    } else if ((man & 7) == PAWN) {
        pawns--;
    } else if ((man & 7) == KNIGHT) {
        n--;
    } else if ((man & 7) == BISHOP) {
        b--;
    } else if ((man & 7) == ROOK) {
        r--;
    } else {
        q--;
    }
    if (q + r + b + n + pawns == 0) {
        return true;
    }
    return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0;
}

// Gets the clock ready for a search from p.
inline void clock_open(Clock &c, const Position &p, int mater, int left) {
    U64 wp = men(p, WHITE | PAWN);
    U64 bp = men(p, BLACK | PAWN);
    U64 pawns = wp | bp;
    int other = mater ^ WHITE;
    int helpers = count(men(p, other) & ~men(p, other | PAWN)) - 1;
    int depth = (left + 1) >> 1;
    Region &r = c.regions[mater >> 3];
    if (!r.started) {
        region_start(r);
    }
    c.region = &r;
    if (r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth) {
        region_open(r, wp, bp, mater, helpers, depth);
    } else if (r.helpers != helpers) {
        r.helpers = helpers;
        forget_places(r);
    }
    for (int i = 0; i < 2; i++) {
        bool white = i == 1;
        U64 own = white ? wp : bp;
        U64 enemies = white ? bp : wp;
        int enemy_pawn = white ? BLACK | PAWN : WHITE | PAWN;
        bool worth = enemies != 0 && !dead_without(p, mater, enemy_pawn);
        c.pushes[i] = ahead(own, white) & ~pawns;
        c.pawns_hit[i] = pawn_hits(own, white);
        c.prey[i] = worth ? enemies : 0;
        c.pawn_takes[i] = (c.pawns_hit[i] & c.prey[i]) != 0;
        for (int kind = QUEEN; kind <= BISHOP; kind++) {
            int man = (i << 3) | kind;
            c.victim[man] = men(p, man) != 0 && !dead_without(p, mater, man);
        }
    }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
constexpr int DOMINO_PLIES = 3, DOMINO_MOVES = 10;
constexpr int DEEP_PLIES = 9, DEEP_MOVES = 5000, RULE_MOVES = 200000, MAX_DEPTH = 48;

// What a proof rests on, or why there is none.
constexpr int MATERIAL = 0, LOCK = 1, DOMINO = 2, STUCK = 3, DEEP = 4, RULES = 5, MATE = 6, HORIZON = 7, BUDGET = 8,
    NOTHING = 9;
inline constexpr const char *REASON_NAMES[10] = {
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
};

// The memory of the searches; one is enough for any number of them, one after another.
struct Search {
    Position position;
    U64 code[4]{};   // of the position a search stands at
    PositionSet seen;
    int flagged = 0;   // one side: the search's budget left and why it failed
    int budget = 0;
    int failure = 0;
    int budgets[2]{};   // both sides at once: the same for each, and the sides whose search failed
    int failures[2]{};
    int dead = 0;
    PositionSet drawn;   // the positions where the repetition rule ends the game
    bool use_drawn = false;   // are there any; does the search running now stop at them
    bool heed_drawn = false;
    Clock clock;
    Position rule_position;   // the search under a move rule
    PositionSet rule_seen;   // positions met, with their clocks; exits proven
    PositionSet rule_dead;
    U64 rule_targets[768]{};
    int rule_from[768]{};
    int rule_flagged = 0;
    int rule_budget = 0;
    int rule_failure = 0;
    int move_rule = 0;
    bool bounded = false;   // no castling rights left
    int moves = 0;   // the moves played for the last answer
};

// The static tests that a move can change, asked after it while no en passant square stands.
inline int tests_after(const Position &p, bool checked, int kind, int to, int flags) {
    bool capture = (p.board[to] != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0;
    int tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0;
    if (capture || kind == PAWN || p.en_passant != NO_SQUARE || checked) {
        tests |= TEST_LOCK;
    }
    return tests;
}

inline bool fails(Search &s, int why) {
    s.failure = why;
    return false;
}

inline bool domino(Search &s, int depth, int tests) {
    Position &p = s.position;
    write_code(p, s.code, 0);
    if (s.heed_drawn && set_has(s.drawn, s.code, 0)) {
        return true;   // the repetition rule ends the game
    }
    if (set_put(s.seen, s.code, 0, 0) >= 0) {
        return true;   // met before: looked at there
    }
    if (tests != 0 && static_tests(p, ask_bit(s.flagged), tests) != 0) {
        return true;
    }
    if (depth == 0) {
        int stands = standing(p);
        if (stands == PLAYING) {
            return fails(s, HORIZON);
        }
        return stands == MATED && p.side == s.flagged ? fails(s, MATE) : true;
    }
    Context c;
    look(p, c);
    bool checked = c.checks > 0 && pawn_check(p);
    bool any = false;
    U64 own = men(p, p.side) & ~stuck_pawns(p);
    while (own != 0) {
        int from = lsb(own);
        int kind = p.board[from] & 7;
        U64 targets = targets_of(p, from, c);
        own &= own - 1;
        if (targets != 0) {
            any = true;
        }
        while (targets != 0) {
            int to = lsb(targets);
            int flags = flags_of(p, kind, from, to);
            int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
            int next = tests_after(p, checked, kind, to, flags);
            targets &= targets - 1;
            for (int i = 0; i < choices; i++) {
                if (s.budget <= 0) {
                    return fails(s, BUDGET);
                }
                s.budget--;
                U64 undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]);
                bool ok = domino(s, depth - 1, p.en_passant == NO_SQUARE ? next : 0);
                unmake(p, undo);
                if (!ok) {
                    return false;
                }
            }
        }
    }
    return !any && p.side == s.flagged && c.checks > 0 ? fails(s, MATE) : true;
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
inline bool run(Search &s, int flagged, int plies, int budget) {
    set_clear(s.seen);
    s.flagged = flagged;
    s.budget = budget;
    s.failure = NOTHING;
    return domino(s, plies, 0);
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
inline void fail_both(Search &s, int sides, int why) {
    int m = sides & ~s.dead;
    if ((m & ASK_WHITE) != 0) {
        s.failures[0] = why;
    }
    if ((m & ASK_BLACK) != 0) {
        s.failures[1] = why;
    }
    s.dead |= m;
}

// One more move for the sides in live: those that can pay for it.
inline int pay(Search &s, int live) {
    int spent = 0;
    for (int i = 0; i < 2; i++) {
        if (((live >> i) & 1) == 0) {
            continue;
        }
        if (s.budgets[i] <= 0) {
            spent |= 1 << i;
        } else {
            s.budgets[i]--;
        }
    }
    if (spent != 0) {
        fail_both(s, spent, BUDGET);
    }
    return live & ~spent;
}

inline void domino_both(Search &s, int depth, int live, int tests) {
    Position &p = s.position;
    write_code(p, s.code, 0);
    int met = set_put(s.seen, s.code, 0, live);
    if (met >= 0) {
        live &= ~met;
        if (live == 0) {
            return;
        }
        set_tag(s.seen, s.code, 0, met | live);
    }
    if (tests != 0) {
        live &= ~static_tests(p, live, tests);
    }
    if (live == 0) {
        return;
    }
    int mated = ask_bit(p.side);
    if (depth == 0) {
        int stands = standing(p);
        if (stands == PLAYING) {
            fail_both(s, live, HORIZON);
        } else if (stands == MATED) {
            fail_both(s, live & mated, MATE);
        }
        return;
    }
    Context c;
    look(p, c);
    bool checked = c.checks > 0 && pawn_check(p);
    bool any = false;
    U64 own = men(p, p.side) & ~stuck_pawns(p);
    while (own != 0) {
        int from = lsb(own);
        int kind = p.board[from] & 7;
        U64 targets = targets_of(p, from, c);
        own &= own - 1;
        if (targets != 0) {
            any = true;
        }
        while (targets != 0) {
            int to = lsb(targets);
            int flags = flags_of(p, kind, from, to);
            int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
            int next = tests_after(p, checked, kind, to, flags);
            targets &= targets - 1;
            for (int i = 0; i < choices; i++) {
                live = pay(s, live);
                if (live == 0) {
                    return;
                }
                U64 undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]);
                domino_both(s, depth - 1, live, p.en_passant == NO_SQUARE ? next : 0);
                unmake(p, undo);
                live &= ~s.dead;
                if (live == 0) {
                    return;
                }
            }
        }
    }
    if (!any && c.checks > 0) {
        fail_both(s, live & mated, MATE);
    }
}

// Of the sides in ask, those the searches from p prove.
inline int run_both(Search &s, const Position &p, int ask, int plies, int budget) {
    copy_position(s.position, p);
    if (ask == ASK_WHITE || ask == ASK_BLACK) {
        bool proven = run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget);
        s.failures[ask >> 1] = s.failure;
        return proven ? ask : 0;
    }
    set_clear(s.seen);
    s.budgets[0] = budget;
    s.budgets[1] = budget;
    s.failures[0] = NOTHING;
    s.failures[1] = NOTHING;
    s.dead = 0;
    domino_both(s, plies, ask, 0);
    return ask & ~s.dead;
}

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
inline bool exit_is_dead(Search &s) {
    const Position &p = s.rule_position;
    int flagged = s.rule_flagged;
    write_code(p, s.code, 0);
    if (set_has(s.rule_dead, s.code, 0)) {
        return true;
    }
    bool proven = static_tests(p, ask_bit(flagged), TEST_BOTH) != 0 || stalemated_side(p, flagged);
    if (!proven) {
        copy_position(s.position, p);
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
        s.rule_budget -= DOMINO_MOVES - s.budget;
        if (!proven && s.failure != MATE) {
            proven = stuck_mater(p, flagged);
            if (!proven) {
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
                s.rule_budget -= DEEP_MOVES - s.budget;
            }
        }
    }
    if (!proven) {
        return false;
    }
    write_code(p, s.code, 0);
    set_put(s.rule_dead, s.code, 0, 0);
    return true;
}

inline bool rule_hits(Search &s, int ply);

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
inline bool rule_move(Search &s, int ply, int move, bool is_exit) {
    Position &p = s.rule_position;
    int choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
    for (int i = 0; i < choices; i++) {
        if (s.rule_budget <= 0) {
            s.rule_failure = BUDGET;
            return true;
        }
        s.rule_budget--;
        U64 undo = make(p, move, PROMOTIONS[i]);
        bool hit = false;
        if (p.side == s.rule_flagged && in_check(p) && standing(p) == MATED) {
            s.rule_failure = MATE;
            hit = true;
        } else if (!is_exit) {
            hit = rule_hits(s, ply + 1);
        } else if (!exit_is_dead(s)) {
            s.rule_failure = HORIZON;
            hit = true;
        }
        unmake(p, undo);
        if (hit) {
            return true;
        }
    }
    return false;
}

// The search under a move rule: depth first through the region, the exits of each position first, cut where the
// rule or repetition ends the game and where the clock's bound says that nothing can come in time.
inline bool rule_hits(Search &s, int ply) {
    Position &p = s.rule_position;
    write_code(p, s.code, 0);
    if (s.use_drawn && set_has(s.drawn, s.code, 0)) {
        return false;
    }
    int met = set_put(s.rule_seen, s.code, 0, p.halfmove);
    if (met >= 0) {   // met before: again only with a lower clock
        if (met <= p.halfmove) {
            return false;
        }
        set_tag(s.rule_seen, s.code, 0, p.halfmove);
    }
    int left = s.move_rule - p.halfmove;
    if (left <= 0) {
        return false;
    }
    if (s.bounded && !in_time(s.clock, p, left)) {
        return false;
    }
    Context c;
    look(p, c);
    int n = 16 * ply;
    U64 own = men(p, p.side) & ~stuck_pawns(p);
    U64 enemies = men(p, p.side ^ WHITE);
    while (own != 0) {
        int from = lsb(own);
        own &= own - 1;
        s.rule_from[n] = from;
        s.rule_targets[n] = targets_of(p, from, c);
        n++;
    }
    for (int i = 16 * ply; i < n; i++) {
        int from = s.rule_from[i];
        int kind = p.board[from] & 7;
        U64 targets = kind == PAWN ? s.rule_targets[i] : s.rule_targets[i] & enemies;
        while (targets != 0) {
            int to = lsb(targets);
            targets &= targets - 1;
            if (rule_move(s, ply, from | (to << 6) | (flags_of(p, kind, from, to) << 12), true)) {
                return true;
            }
        }
    }
    for (int i = 16 * ply; i < n; i++) {
        int from = s.rule_from[i];
        int kind = p.board[from] & 7;
        U64 targets = kind == PAWN ? 0 : s.rule_targets[i] & ~enemies;
        while (targets != 0) {
            int to = lsb(targets);
            targets &= targets - 1;
            if (rule_move(s, ply, from | (to << 6) | (flags_of(p, kind, from, to) << 12), false)) {
                return true;
            }
        }
    }
    return false;
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
inline bool run_rules(Search &s, const Position &p, int flagged, int move_rule, int first) {
    bool proven = false;
    if (move_rule > 0 && p.halfmove + MAX_LEFT >= move_rule) {
        int stands = standing(p);
        copy_position(s.rule_position, p);
        set_clear(s.rule_seen);
        set_clear(s.rule_dead);
        s.rule_flagged = flagged;
        s.rule_budget = RULE_MOVES;
        s.rule_failure = NOTHING;
        s.move_rule = move_rule;
        s.bounded = p.castling == 0;
        if (stands != PLAYING) {
            proven = p.side != flagged || stands == STALEMATED;
            if (!proven) {
                s.rule_failure = MATE;
            }
        } else {
            clock_open(s.clock, p, flagged ^ WHITE, move_rule - p.halfmove);
            proven = !rule_hits(s, 0);
        }
        s.moves += RULE_MOVES - (s.rule_budget > 0 ? s.rule_budget : 0);
        s.failure = s.rule_failure;
    } else if (s.use_drawn) {
        int budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES;
        copy_position(s.position, p);
        s.heed_drawn = true;
        proven = run(s, flagged, DEEP_PLIES, budget);
        s.heed_drawn = false;
        s.moves += budget - s.budget;
    }
    return proven;
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
struct Proof {
    bool proven;
    int reason;
    int moves;
};

inline Proof answer(const Search &s, bool proven, int reason) {
    Proof a;
    a.proven = proven;
    a.reason = reason;
    a.moves = s.moves;
    return a;
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
inline Proof cannot_be_mated(Search &s, const Position &p, bool white, int move_rule) {
    int flagged = white ? WHITE : BLACK;
    s.moves = 0;
    if (material_test(p, flagged)) {
        return answer(s, true, MATERIAL);
    }
    if (lock_test(p, ask_bit(flagged)) != 0) {
        return answer(s, true, LOCK);
    }
    if (stalemated_side(p, flagged)) {
        return answer(s, true, LOCK);
    }
    copy_position(s.position, p);
    bool proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s.moves = DOMINO_MOVES - s.budget;
    if (proven) {
        return answer(s, true, DOMINO);
    }
    int first = s.failure;
    if (first != MATE) {
        if (stuck_mater(p, flagged)) {
            return answer(s, true, STUCK);
        }
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
        s.moves += DEEP_MOVES - s.budget;
        if (proven) {
            return answer(s, true, DEEP);
        }
    }
    s.use_drawn = false;
    proven = run_rules(s, p, flagged, move_rule, first);
    if (proven) {
        return answer(s, true, RULES);
    }
    return answer(s, false, s.failure);
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
constexpr int READ = 0, SYNTAX = 1, KINGS = 2, PAWN_RANK = 3, OPPONENT_IN_CHECK = 4, PAWNS = 5, PIECES = 6,
    PROMOTED = 7, CAPTURES = 8, CHECKS = 9;
inline constexpr const char *FEN_ERRORS[10] = {
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
};

// Puts a man (or 0) on a square and returns the one that was there.
inline int put(Position &p, int sq, int man) {
    int before = p.board[sq];
    if (before != 0) {
        p.bb[before] ^= bit(sq);
        p.bb[before & WHITE] ^= bit(sq);
    }
    if (man != 0) {
        p.bb[man] |= bit(sq);
        p.bb[man & WHITE] |= bit(sq);
    }
    p.board[sq] = static_cast<U8>(man);
    return before;
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
inline int beyond(int n, int start) {
    return n > start ? n - start : 0;
}

inline int material_problem(const Position &p) {
    for (int i = 0; i < 2; i++) {
        int us = i == 0 ? WHITE : BLACK;
        int pawns = count(men(p, us | PAWN));
        U64 bishops = men(p, us | BISHOP);
        int extra = beyond(count(men(p, us | QUEEN)), 1) + beyond(count(men(p, us | ROOK)), 2) + beyond(count(men(p, us | KNIGHT)), 2) + beyond(count(bishops & DARK_SQUARES), 1) + beyond(count(bishops & ~DARK_SQUARES), 1);
        if (pawns > 8) {
            return PAWNS;
        }
        if (count(men(p, us)) > 16) {
            return PIECES;
        }
        if (extra > 8 - pawns) {
            return PROMOTED;
        }
    }
    int fewest[9];   // [j]: the fewest file changes for the pawns so far, from the first j starting files
    for (int i = 0; i < 2; i++) {
        int us = i == 0 ? WHITE : BLACK;
        U64 pawns = men(p, us | PAWN);
        U64 pawn_file = FILE_A;
        if ((north(fill_north(pawns, ALL)) & pawns) == 0) {
            continue;   // no two on one file: each may have stayed on its own
        }
        for (int j = 0; j < 9; j++) {
            fewest[j] = 0;
        }
        for (int file = 0; file < 8; file++) {
            int n = count(pawns & pawn_file);
            pawn_file = pawn_file << 1;
            for (int one = 0; one < n; one++) {
                int left = fewest[0];
                fewest[0] = 99;
                for (int j = 1; j < 9; j++) {
                    int away = file > j - 1 ? file - (j - 1) : j - 1 - file;
                    int here = left + away;
                    left = fewest[j];
                    fewest[j] = here < fewest[j - 1] ? here : fewest[j - 1];
                }
            }
        }
        if (fewest[8] > 16 - count(men(p, us ^ WHITE))) {
            return CAPTURES;
        }
    }
    return READ;
}

// The men that check the king on `king`, of colour by.
inline U64 checkers(const Position &p, int king, int by) {
    U64 occ = occupied(p);
    U64 queens = men(p, by | QUEEN);
    return ((by == WHITE ? black_pawn_from[king] : white_pawn_from[king]) & men(p, by | PAWN)) | (knight_from[king] & men(p, by | KNIGHT)) | (rook_from(king, occ) & (men(p, by | ROOK) | queens)) | (bishop_from(king, occ) & (men(p, by | BISHOP) | queens));
}

// Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
inline bool safe_with(Position &p, int a, int man_a, int b, int man_b, int c, int man_c) {
    int old_a = put(p, a, man_a);
    int old_b = put(p, b, man_b);
    int old_c = c >= 0 ? put(p, c, man_c) : 0;
    bool safe = !in_check(p);
    if (c >= 0) {
        put(p, c, old_c);
    }
    put(p, b, old_b);
    put(p, a, old_a);
    return safe;
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
inline bool answers_all(int king, U64 checking, int s, U64 filled) {
    U64 rest = checking & ~bit(s);
    while (rest != 0) {
        if ((between[(king << 6) | lsb(rest)] & filled) == 0) {
            return false;
        }
        rest &= rest - 1;
    }
    return true;
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
inline bool check_explained(Position &p, int en_passant, bool quiet) {
    int side = p.side;
    int mover = side ^ WHITE;
    int king = king_square(p, side);
    bool white = mover == WHITE;
    int up = white ? 8 : -8;
    int first = white ? 0 : 7;
    if (en_passant != NO_SQUARE) {
        return safe_with(p, en_passant - up, mover | PAWN, en_passant + up, 0, -1, 0);
    }
    U64 checking = checkers(p, king, mover);
    U64 all = men(p, mover);
    U64 empty = ~occupied(p);
    // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    // pawn that promoted: each only if one is missing
    bool missing = count(men(p, side)) < 16;
    bool passant = missing && count(men(p, side | PAWN)) < 8;
    bool promoted = count(men(p, mover | PAWN)) < 8;
    int taken = missing && !quiet ? side | KNIGHT : 0;
    while (all != 0) {
        int s = lsb(all);
        int man = p.board[s];
        int kind = man & 7;
        int file = s & 7;
        int rank = white ? s >> 3 : 7 - (s >> 3);
        int one = s - up;
        all &= all - 1;
        if (!quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7)) {   // a pawn's advance or capture
            bool free = (empty & bit(one)) != 0;
            if (free && answers_all(king, checking, s, bit(one)) && safe_with(p, one, mover | PAWN, s, 0, -1, 0)) {
                return true;
            }
            if (free && kind == PAWN && rank == 3 && (empty & bit(one - up)) != 0 && answers_all(king, checking, s, bit(one - up)) && safe_with(p, one - up, mover | PAWN, s, 0, -1, 0)) {
                return true;
            }
            for (int side_step = -1; side_step <= 1; side_step += 2) {
                int x = one + side_step;
                if (file + side_step < 0 || file + side_step > 7 || (empty & bit(x)) == 0) {
                    continue;
                }
                if (taken != 0 && answers_all(king, checking, s, bit(x)) && safe_with(p, x, mover | PAWN, s, taken, -1, 0)) {
                    return true;
                }
                if (kind == PAWN && passant && rank == 5 && free && answers_all(king, checking, s, bit(x) | bit(one)) && safe_with(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
                    return true;
                }
            }
        }
        if (kind == PAWN) {
            continue;
        }
        U64 from = king_from[s];   // a piece's move
        if (kind == KNIGHT) {
            from = knight_from[s];
        }
        if (kind == BISHOP) {
            from = bishop_from(s, occupied(p));
        }
        if (kind == ROOK) {
            from = rook_from(s, occupied(p));
        }
        if (kind == QUEEN) {
            from = rook_from(s, occupied(p)) | bishop_from(s, occupied(p));
        }
        from &= empty;
        while (from != 0) {
            int x = lsb(from);
            from &= from - 1;
            if (answers_all(king, checking, s, bit(x)) && safe_with(p, x, man, s, taken, -1, 0)) {
                return true;
            }
        }
        if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   // castling, from any two files
            int rook = file == 6 ? s - 1 : s + 1;
            if (p.board[rook] != (mover | ROOK)) {
                continue;
            }
            for (int king_file = 1; king_file < 7; king_file++) {
                for (int rook_file = 0; rook_file < 8; rook_file++) {
                    int a = 8 * first + king_file;
                    int b = 8 * first + rook_file;
                    if (rook_file == king_file || (file == 6) != (rook_file > king_file)) {
                        continue;
                    }
                    if (((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0) {
                        continue;
                    }
                    if (!answers_all(king, checking, rook, bit(a) | bit(b))) {
                        continue;
                    }
                    put(p, s, 0);
                    put(p, rook, 0);
                    put(p, a, man);
                    put(p, b, mover | ROOK);
                    bool safe = !in_check(p);
                    put(p, a, 0);
                    put(p, b, 0);
                    put(p, s, man);
                    put(p, rook, mover | ROOK);
                    if (safe) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

// A letter of a FEN: the man it stands for, or 0.
inline int man_of(int letter) {
    int small = letter | 32;
    int colour = letter == small ? BLACK : WHITE;
    if (small == 'p') {
        return colour | PAWN;
    }
    if (small == 'n') {
        return colour | KNIGHT;
    }
    if (small == 'b') {
        return colour | BISHOP;
    }
    if (small == 'r') {
        return colour | ROOK;
    }
    if (small == 'q') {
        return colour | QUEEN;
    }
    if (small == 'k') {
        return colour | KING;
    }
    return 0;
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
inline void read_castling(Position &p, const U8 *text, int from, int to) {
    int king_file = -1;
    int rook_files[2];
    rook_files[0] = -1;
    rook_files[1] = -1;
    p.castling = 0;
    for (int i = from; i < to; i++) {
        int letter = text[i] | 32;
        bool white = letter != text[i];
        int us = white ? WHITE : BLACK;
        int first = white ? 0 : 56;
        int king = king_square(p, us) - first;
        int file = -1;
        if (text[i] == '-' || king < 0 || king > 7) {
            continue;
        }
        U64 rooks = men(p, us | ROOK);
        if (letter == 'k') {
            for (int f = king + 1; f < 8; f++) {
                if ((rooks & bit(first + f)) != 0) {
                    file = f;
                }
            }
        } else if (letter == 'q') {
            for (int f = king - 1; f >= 0; f--) {
                if ((rooks & bit(first + f)) != 0) {
                    file = f;
                }
            }
        } else if (letter >= 'a' && letter <= 'h' && (rooks & bit(first + letter - 'a')) != 0) {
            file = letter - 'a';
        }
        if (file < 0) {
            continue;
        }
        int wing = file > king ? 0 : 1;
        if ((king_file >= 0 && king_file != king) || (rook_files[wing] >= 0 && rook_files[wing] != file)) {
            continue;
        }
        king_file = king;
        rook_files[wing] = file;
        int right = (white ? 0 : 2) + wing;
        p.castling |= 1 << right;
        p.castling_rook[right] = static_cast<U8>(first + file);
    }
    for (int sq = 0; sq < 64; sq++) {
        p.rights_at[sq] = 0;
    }
    if (king_file >= 0) {
        p.rights_at[king_file] = 3;
        p.rights_at[56 + king_file] = 12;
    }
    for (int wing = 0; wing < 2; wing++) {
        if (rook_files[wing] < 0) {
            continue;
        }
        p.rights_at[rook_files[wing]] = static_cast<U8>(1 << wing);
        p.rights_at[56 + rook_files[wing]] = static_cast<U8>(4 << wing);
    }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
inline int read_number(const U8 *text, int from, int to) {
    int n = 0;
    if (to == from + 1 && text[from] == '-') {
        return 0;
    }
    for (int i = from; i < to; i++) {
        if (text[i] < '0' || text[i] > '9') {
            return -1;
        }
        n = 10 * n + (text[i] - '0');
        if (n > 9999) {
            n = 9999;
        }
    }
    return n;
}

inline bool castling_letter(int letter) {
    int small = letter | 32;
    return (small >= 'a' && small <= 'h') || small == 'k' || small == 'q';
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
inline int read_fen_bytes(Position &p, const U8 *text, int n, bool strict) {
    int start[6];
    int end[6];
    int fields = 0;
    int i = 0;
    build_tables();
    for (int f = 0; f < 6; f++) {   // the fields; those after the side to move may be missing
        start[f] = 0;
        end[f] = 0;
    }
    while (i < n && fields < 6) {
        while (i < n && (text[i] == ' ' || (text[i] >= 9 && text[i] <= 13))) {
            i++;
        }
        if (i == n) {
            break;
        }
        start[fields] = i;
        while (i < n && text[i] != ' ' && (text[i] < 9 || text[i] > 13)) {
            i++;
        }
        end[fields] = i;
        fields++;
    }
    if (fields < 2) {
        return SYNTAX;
    }
    // the board
    for (int k = 0; k < 16; k++) {
        p.bb[k] = 0;
    }
    for (int sq = 0; sq < 64; sq++) {
        p.board[sq] = 0;
    }
    int rank = 7;
    int file = 0;
    for (int k = start[0]; k < end[0]; k++) {
        int letter = text[k];
        if (letter == '/') {
            if (file != 8 || rank == 0) {
                return SYNTAX;
            }
            rank--;
            file = 0;
        } else if (letter >= '1' && letter <= '8') {
            file += letter - '0';
        } else {
            int man = man_of(letter);
            if (man == 0 || file > 7) {
                return SYNTAX;
            }
            put(p, 8 * rank + file, man);
            file++;
        }
    }
    if (file != 8 || rank != 0) {
        return SYNTAX;
    }
    // the other fields
    if (end[1] - start[1] != 1 || (text[start[1]] != 'w' && text[start[1]] != 'b')) {
        return SYNTAX;
    }
    bool white = text[start[1]] == 'w';
    bool rights = end[2] - start[2] > 1 || (fields > 2 && text[start[2]] != '-');
    if (rights) {
        for (int k = start[2]; k < end[2]; k++) {
            if (!castling_letter(text[k])) {
                return SYNTAX;
            }
        }
    }
    int square = NO_SQUARE;
    if (end[3] - start[3] == 2) {
        int f = text[start[3]] - 'a';
        int r = text[start[3] + 1] - '1';
        if (!on_board(f, r)) {
            return SYNTAX;
        }
        square = 8 * r + f;
    } else if (fields > 3 && (end[3] - start[3] != 1 || text[start[3]] != '-')) {
        return SYNTAX;
    }
    p.side = white ? WHITE : BLACK;
    p.en_passant = NO_SQUARE;
    p.halfmove = read_number(text, start[4], end[4]);
    if (p.halfmove < 0 || read_number(text, start[5], end[5]) < 0) {
        return SYNTAX;
    }
    if (count(men(p, WHITE | KING)) != 1 || count(men(p, BLACK | KING)) != 1) {
        return KINGS;
    }
    if (((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0) {
        return PAWN_RANK;
    }
    read_castling(p, text, start[2], end[2]);
    // the en passant square stands only behind a pawn that has just advanced two squares
    int up = white ? 8 : -8;
    if (square != NO_SQUARE) {
        bool stands = (square >> 3) == (white ? 5 : 2) && p.halfmove == 0 && p.board[square] == 0;
        if (!stands || p.board[square + up] != 0 || p.board[square - up] != ((p.side ^ WHITE) | PAWN)) {
            square = NO_SQUARE;
        }
    }
    if (attacked_by(p, king_square(p, p.side ^ WHITE), p.side, occupied(p))) {
        return OPPONENT_IN_CHECK;
    }
    if (strict) {
        int problem = material_problem(p);
        if (problem != READ) {
            return problem;
        }
        if (square != NO_SQUARE && !check_explained(p, square, false)) {
            square = NO_SQUARE;
        }
        if (square == NO_SQUARE && in_check(p) && (p.halfmove == 0 || !check_explained(p, NO_SQUARE, true))) {
            if (!check_explained(p, NO_SQUARE, false)) {
                return CHECKS;
            }
            p.halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if (square != NO_SQUARE && can_capture_en_passant(p, square)) {
        p.en_passant = square;
    }
    return READ;
}

// ==== 14. A game ====

// How a game stands.
constexpr int ONGOING = 0, WHITE_MATES = 1, BLACK_MATES = 2, STALEMATE = 3, SEVENTY_FIVE_MOVES = 4, FIVEFOLD = 5,
    DEAD_POSITION = 6, WHITE_ON_TIME = 7, BLACK_ON_TIME = 8, WHITE_BY_RESIGNATION = 9, BLACK_BY_RESIGNATION = 10,
    DRAW_ON_TIME = 11, DRAW_ON_RESIGNATION = 12, FIFTY_MOVES = 13, THREEFOLD = 14;
inline constexpr const char *RESULT_NAMES[15] = {
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
};
constexpr int MAX_HISTORY = 160;

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fifty_moves and at threefold repetition with threefold; and at a dead position.
struct Game {
    Position position;
    int result = 0;   // ONGOING until the game ends
    int ply = 0;   // plies played
    int repetitions = 0;   // how many times the position has occurred
    int white_down_at = 0;   // the ply at which each side was proven unable to mate, or -1
    int black_down_at = 0;
    bool fifty_moves = false;   // the rules it ends at by itself
    bool threefold = false;
    U64 history[640]{};   // the codes of the positions since the last capture or pawn move
    int length = 0;
    bool passant_before = false;   // of the position before: did an en passant capture stand, a pawn's check?
    bool check_before = false;
    std::unique_ptr<Search> search;
};

inline bool same_code(const U64 *k, int i, int j) {
    return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3];
}

// The positions before this one that need to come only once more for the game to end.
inline void find_drawn(Game &g, int repetition) {
    Search &s = (*g.search);
    int n = g.length - 1;
    s.use_drawn = false;
    if (n < 4 * (repetition - 2) + 1) {
        return;   // a position comes back at the earliest 4 plies later
    }
    set_clear(s.drawn);
    for (int i = 0; i < n; i++) {
        int times = 0;
        for (int j = i; j < n; j += 2) {
            if (same_code(g.history, WORDS * i, WORDS * j)) {
                times++;
            }
        }
        if (times >= repetition - 1 && set_put(s.drawn, g.history, WORDS * i, 0) < 0) {
            s.use_drawn = true;
        }
    }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
inline void lower_flags(Game &g, int tests) {
    const Position &p = g.position;
    Search &s = (*g.search);
    int ask = (g.black_down_at < 0 ? ASK_WHITE : 0) | (g.white_down_at < 0 ? ASK_BLACK : 0);
    if (ask == 0) {
        return;
    }
    int proven = tests != 0 ? static_tests(p, ask, tests) : 0;
    proven = stalemated_sides(p, ask, proven);
    if ((ask & ~proven) != 0) {
        int open = ask & ~proven;
        proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
        int first[2];
        int deep = 0;
        int me = ask_bit(p.side);
        for (int i = 0; i < 2; i++) {
            first[i] = s.failures[i];
            if ((open & ~proven & (1 << i)) != 0 && first[i] != MATE) {
                deep |= 1 << i;
            }
        }
        if ((deep & me) != 0 && stuck_mater(p, p.side)) {
            proven |= me;
            deep &= ~me;
        }
        if (deep != 0) {
            proven |= run_both(s, p, deep, DEEP_PLIES, DEEP_MOVES);
        }
        if ((ask & ~proven) != 0) {
            find_drawn(g, g.threefold ? 3 : 5);
            for (int i = 0; i < 2; i++) {
                if ((ask & ~proven & (1 << i)) != 0 && run_rules(s, p, i == 0 ? WHITE : BLACK, g.fifty_moves ? 100 : 150, first[i])) {
                    proven |= 1 << i;
                }
            }
        }
    }
    if ((proven & ASK_BLACK) != 0) {
        g.white_down_at = g.ply;
    }
    if ((proven & ASK_WHITE) != 0) {
        g.black_down_at = g.ply;
    }
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
inline void judge(Game &g, int tests) {
    const Position &p = g.position;
    int stands = standing(p);
    if (stands != PLAYING) {
        g.result = stands == STALEMATED ? STALEMATE : p.side == WHITE ? BLACK_MATES : WHITE_MATES;
        return;
    }
    lower_flags(g, tests);
    if (p.halfmove >= (g.fifty_moves ? 100 : 150)) {
        g.result = g.fifty_moves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
    } else if (g.repetitions >= (g.threefold ? 3 : 5)) {
        g.result = g.threefold ? THREEFOLD : FIVEFOLD;
    } else if (g.white_down_at >= 0 && g.black_down_at >= 0) {
        g.result = DEAD_POSITION;
    }
    g.passant_before = p.en_passant != NO_SQUARE;
    g.check_before = pawn_check(p);
}

inline void game_open(Game &g, const Position &p, bool fifty_moves, bool threefold) {
    copy_position(g.position, p);
    g.result = ONGOING;
    g.ply = 0;
    g.repetitions = 1;
    g.white_down_at = -1;
    g.black_down_at = -1;
    g.fifty_moves = fifty_moves;
    g.threefold = threefold;
    g.length = 1;
    write_code(p, g.history, 0);
    judge(g, TEST_BOTH);
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
inline bool game_play(Game &g, int from, int to, int promotion) {
    Position &p = g.position;
    if (g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
        return false;
    }
    if ((men(p, p.side) & bit(from)) == 0) {
        return false;
    }
    Context c;
    look(p, c);
    if ((targets_of(p, from, c) & bit(to)) == 0) {
        return false;
    }
    int flags = flags_of(p, p.board[from] & 7, from, to);
    bool promotes = (flags & FLAG_PROMOTION) != 0;
    if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) {
        return false;
    }
    make(p, from | (to << 6) | (flags << 12), promotion);
    g.ply++;
    // a position before a capture or a pawn move can never come back
    if (p.halfmove == 0) {
        g.length = 0;
    }
    if (g.length == MAX_HISTORY) {
        for (int i = WORDS; i < MAX_HISTORY * WORDS; i++) {
            g.history[i - WORDS] = g.history[i];
        }
        g.length--;
    }
    int now = WORDS * g.length;
    write_code(p, g.history, now);
    g.length++;
    g.repetitions = 1;
    for (int i = now - 2 * WORDS; i >= 0; i -= 8) {
        if (same_code(g.history, i, now)) {
            g.repetitions++;
        }
    }
    int tests = p.halfmove == 0 ? TEST_BOTH : g.passant_before || g.check_before ? TEST_LOCK : 0;
    judge(g, p.en_passant != NO_SQUARE ? 0 : tests);
    return true;
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
inline bool game_can_claim(const Game &g) {
    return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3);
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
inline int game_verdict(const Game &g, bool white, bool resigns) {
    if (g.result != ONGOING) {
        return g.result;
    }
    if ((white ? g.black_down_at : g.white_down_at) >= 0) {
        return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
    }
    if (white) {
        return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
    }
    return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
}

// ==== 15. The rest of the interface ====

/// Reads a FEN. Throws std::invalid_argument with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
/// "pieces", "promo", "captures" or "checks" (the last five only when strict).
inline Position read_fen(std::string_view fen, bool strict = true) {
    std::vector<U8> text(fen.begin(), fen.end());
    Position p;
    int why = read_fen_bytes(p, text.data(), static_cast<int>(text.size()), strict);
    if (why != READ) throw std::invalid_argument(FEN_ERRORS[why]);
    return p;
}

/// The memory of the searches: one for each thread, for any number of questions.
inline std::unique_ptr<Search> new_search() {
    auto s = std::make_unique<Search>();
    set_start(s->seen);
    set_start(s->drawn);
    set_start(s->rule_seen);
    set_start(s->rule_dead);
    return s;
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fifty_moves and at threefold repetition with threefold; and at a dead position.
inline Game new_game(const Position &p, bool fifty_moves = false, bool threefold = false) {
    Game g;
    g.search = new_search();
    game_open(g, p, fifty_moves, threefold);
    return g;
}

}  // namespace mateless
