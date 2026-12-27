#if LOCK
/* ==== 0. What the lock detector reads ==== */

/*<h>*/
/* What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. */
typedef struct {
    U64 white_pawns, black_pawns;
    U64 white_king, black_king;
    U64 white_bishops, black_bishops;
#if FULL
    U64 white_knights, black_knights;
    U64 white_rooks, black_rooks;
    U64 white_queens, black_queens;
    bool white_to_move;
#else
    U64 others;           /* knights, rooks and queens of both sides */
#endif
    bool en_passant;      /* the side to move can capture en passant */
#if FULL
    bool white_castles;   /* White has a castling right (its king and that rook in place) */
    bool black_castles;
#endif
} Pieces;
/*</h>*/

#endif
/* ==== 1. Pieces, colours, squares ==== */

#if !LOCK
/*<h>*/
#endif
/* A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square. */
enum { BLACK = 0, WHITE = 8 };
enum { PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6 };
enum { NO_SQUARE = -1 };
enum { MAX_MOVES = 256 };

/* A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook. */
enum { FLAG_CASTLE = 1, FLAG_EN_PASSANT = 2, FLAG_DOUBLE = 4, FLAG_PROMOTION = 8 };
#if !LOCK
/*</h>*/
#endif
static const U8 PROMOTIONS[4] = {QUEEN, ROOK, BISHOP, KNIGHT};

/* ==== 2. Bitboards ==== */

static const U64 ALL = 0xFFFFFFFFFFFFFFFFULL;
static const U64 FILE_A = 0x0101010101010101ULL;
static const U64 FILE_H = 0x8080808080808080ULL;
static const U64 FILE_AB = 0x0303030303030303ULL;
static const U64 FILE_GH = 0xC0C0C0C0C0C0C0C0ULL;
static const U64 RANK_1 = 0x00000000000000FFULL;
static const U64 RANK_3 = 0x0000000000FF0000ULL;
static const U64 RANK_6 = 0x0000FF0000000000ULL;
static const U64 RANK_8 = 0xFF00000000000000ULL;
static const U64 DARK_SQUARES = 0xAA55AA55AA55AA55ULL;   /* a1 is dark */

INLINE U64 bit(int sq) { return (U64)1 << sq; }
INLINE bool several(U64 w) { return (w & (w - 1)) != 0; }
/* The two squares beside every square of the set. */
INLINE U64 sideways(U64 w) { return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H); }
INLINE U64 sideways2(U64 w) { return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH); }
INLINE U64 north(U64 w) { return w << 8; }
INLINE U64 south(U64 w) { return w >> 8; }
/* Every square of the set and its eight neighbours. */
INLINE U64 zone(U64 w) {
    U64 v = w | (w << 8) | (w >> 8);
    return v | sideways(v);
}
/* The four diagonal neighbours of every square of the set. */
INLINE U64 diagonal(U64 w) { return sideways((w << 8) | (w >> 8)); }
/* What pawns attack: White's north, Black's south. */
INLINE U64 pawn_hits(U64 p, bool white) { return white ? sideways(p << 8) : sideways(p >> 8); }
/* One step the way a side's pawns go. */
INLINE U64 ahead(U64 p, bool white) { return white ? p << 8 : p >> 8; }

#if LOCK
/* The squares a knight and a king step to. */
static const U64 knight_from[64] = {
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
    0x0044280000000000ULL, 0x0088500000000000ULL, 0x0010A00000000000ULL, 0x0020400000000000ULL};
static const U64 king_from[64] = {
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
    0x2838000000000000ULL, 0x5070000000000000ULL, 0xA0E0000000000000ULL, 0x40C0000000000000ULL};

/* Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ. */
static U64 bishops_see(U64 from, U64 occ) {
    U64 open = ~occ, seen = 0, ne = from, nw = from, se = from, sw = from;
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
static U64 rooks_see(U64 from, U64 occ) {
    U64 open = ~occ, seen = 0, n = from, s = from, e = from, w = from;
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
static U64 bishop_from(int sq, U64 occ) { return bishops_see(bit(sq), occ); }
static U64 rook_from(int sq, U64 occ) { return rooks_see(bit(sq), occ); }

/* Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ. */
static U64 sliders_on(int sq, U64 occ, U64 bishops, U64 rooks) {
    U64 seen = 0;
    if (bishops != 0) seen = bishop_from(sq, occ) & bishops;
    if (rooks != 0) seen |= rook_from(sq, occ) & rooks;
    return seen;
}
static U64 snipers_on(int sq, U64 bishops, U64 rooks) { return sliders_on(sq, 0, bishops, rooks); }
/* The squares strictly between a and b on one line, and the whole line through them. */
static U64 squares_between(int a, int b) {
    U64 slant = bishop_from(a, bit(b));
    if ((slant & bit(b)) != 0) return slant & bishop_from(b, bit(a));
    return rook_from(a, bit(b)) & rook_from(b, bit(a));
}
static U64 line_through(int a, int b) {
    U64 slant = bishop_from(a, 0);
    return ((slant & bit(b)) != 0 ? slant & bishop_from(b, 0) : rook_from(a, 0) & rook_from(b, 0)) | bit(a) | bit(b);
}
#else
/* The tables, filled once by build_tables. */
static U64 knight_from[64], king_from[64];
static U64 white_pawn_from[64], black_pawn_from[64];
static U64 between[4096];        /* [a << 6 | b]: the squares strictly between a and b on one line */
static U64 line_of[4096];        /* the whole line through a and b */
static U64 rook_mask[64], bishop_mask[64];
static int rook_shift[64], bishop_shift[64], rook_at[64], bishop_at[64];
static U64 slider_from[107648];   /* the magic bitboards' attack sets, rooks and bishops */
static U64 rook_open[64], bishop_open[64];   /* on an empty board */
#if FULL
static U8 bits_in[512];           /* how many bits a number below 512 has */
#endif
static bool tables_built = false;

/* Magic numbers, found once by random search; building the tables checks every one of them. */
static const U64 ROOK_MAGIC[64] = {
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
    0x8002002004100802ULL, 0x30010002084C0007ULL, 0x0888221800813004ULL, 0x4000002840840112ULL};
static const U64 BISHOP_MAGIC[64] = {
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
    0x0104000012A02200ULL, 0x0200881003300100ULL, 0x0140400202840100ULL, 0x0402020801010201ULL};

INLINE U64 rook_from(int sq, U64 occ) {
    return slider_from[rook_at[sq] + (int)(multiply(occ & rook_mask[sq], ROOK_MAGIC[sq]) >> rook_shift[sq])];
}
INLINE U64 bishop_from(int sq, U64 occ) {
    return slider_from[bishop_at[sq] + (int)(multiply(occ & bishop_mask[sq], BISHOP_MAGIC[sq]) >> bishop_shift[sq])];
}

#if FULL
/* Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ. */
INLINE U64 sliders_on(int sq, U64 occ, U64 bishops, U64 rooks) { return (bishop_from(sq, occ) & bishops) | (rook_from(sq, occ) & rooks); }
INLINE U64 snipers_on(int sq, U64 bishops, U64 rooks) { return (bishop_open[sq] & bishops) | (rook_open[sq] & rooks); }
INLINE U64 squares_between(int a, int b) { return between[a << 6 | b]; }
INLINE U64 line_through(int a, int b) { return line_of[a << 6 | b]; }
#endif

static bool on_board(int file, int rank) { return file >= 0 && file < 8 && rank >= 0 && rank < 8; }

/* The squares from sq on in one direction, up to and with the first one of occ. */
static U64 ray(int sq, int df, int dr, U64 occ) {
    U64 w = 0;
    int f = (sq & 7) + df, r = (sq >> 3) + dr;
    while (on_board(f, r)) {
        U64 b = bit(8 * r + f);
        w |= b;
        if ((occ & b) != 0) break;
        f += df;
        r += dr;
    }
    return w;
}
static U64 rook_rays(int sq, U64 occ) { return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ); }
static U64 bishop_rays(int sq, U64 occ) { return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ); }

/* The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on. */
static int fill_magic(int sq, bool rook, int at) {
    U64 file_ends = RANK_1 | RANK_8, rank_ends = FILE_A | FILE_H;
    U64 edges = (file_ends & ~(RANK_1 << (sq & 56))) | (rank_ends & ~(FILE_A << (sq & 7)));
    U64 mask = (rook ? rook_rays(sq, 0) : bishop_rays(sq, 0)) & ~edges;
    U64 magic = rook ? ROOK_MAGIC[sq] : BISHOP_MAGIC[sq], occ = 0;
    int bits = count(mask), size = 1 << bits;
    for (int i = 0; i < size; i++) {
        U64 set = rook ? rook_rays(sq, occ) : bishop_rays(sq, occ);
        int slot = at + (int)(multiply(occ, magic) >> (64 - bits));
        if (slider_from[slot] != 0 && slider_from[slot] != set) stop("a magic number is wrong");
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

static void build_tables(void) {
    if (tables_built) return;
    int at = 0;
#if FULL
    for (int i = 1; i < 512; i++) bits_in[i] = (U8)(bits_in[i >> 1] + (i & 1));
#endif
    for (int sq = 0; sq < 64; sq++) {
        U64 b = bit(sq), one = sideways(b), two = sideways2(b);
        knight_from[sq] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
        king_from[sq] = zone(b) & ~b;
        white_pawn_from[sq] = sideways(b << 8);
        black_pawn_from[sq] = sideways(b >> 8);
    }
    for (int sq = 0; sq < 64; sq++) at = fill_magic(sq, true, at);
    for (int sq = 0; sq < 64; sq++) at = fill_magic(sq, false, at);
    for (int sq = 0; sq < 64; sq++) {
        rook_open[sq] = rook_from(sq, 0);
        bishop_open[sq] = bishop_from(sq, 0);
    }
    for (int a = 0; a < 64; a++) {
        for (int b = 0; b < 64; b++) {
            U64 ab = bit(a) | bit(b);
            if ((rook_open[a] & bit(b)) != 0) {
                between[a << 6 | b] = rook_from(a, ab) & rook_from(b, ab);
                line_of[a << 6 | b] = (rook_open[a] & rook_open[b]) | ab;
            }
            if ((bishop_open[a] & bit(b)) != 0) {
                between[a << 6 | b] = bishop_from(a, ab) & bishop_from(b, ab);
                line_of[a << 6 | b] = (bishop_open[a] & bishop_open[b]) | ab;
            }
        }
    }
    tables_built = true;
}
#endif

/* ==== 3. The position ==== */

/*<h>*/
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
/*</h>*/

INLINE U64 men(const Position *p, int man) { return p->bb[man]; }
INLINE U64 occupied(const Position *p) { return p->bb[WHITE] | p->bb[BLACK]; }
INLINE int king_square(const Position *p, int colour) { return lsb(p->bb[colour | KING]); }

static void copy_position(Position *to, const Position *from) {
    to->side = from->side;
    to->en_passant = from->en_passant;
    to->halfmove = from->halfmove;
    to->castling = from->castling;
    for (int i = 0; i < 16; i++) to->bb[i] = from->bb[i];
    for (int i = 0; i < 64; i++) to->board[i] = from->board[i];
    for (int i = 0; i < 64; i++) to->rights_at[i] = from->rights_at[i];
    for (int i = 0; i < 4; i++) to->castling_rook[i] = from->castling_rook[i];
}

/* ==== 4. Attacks ==== */

/* Does colour `by` attack sq, with the board occupied as occ? */
static bool attacked_by(const Position *p, int sq, int by, U64 occ) {
    U64 pawn = by == WHITE ? black_pawn_from[sq] : white_pawn_from[sq];
    if ((pawn & men(p, by | PAWN)) != 0) return true;
    if ((knight_from[sq] & men(p, by | KNIGHT)) != 0) return true;
    if ((king_from[sq] & men(p, by | KING)) != 0) return true;
    U64 queens = men(p, by | QUEEN), rooks = men(p, by | ROOK) | queens, bishops = men(p, by | BISHOP) | queens;
    if ((rook_open[sq] & rooks) != 0 && (rook_from(sq, occ) & rooks) != 0) return true;
    return (bishop_open[sq] & bishops) != 0 && (bishop_from(sq, occ) & bishops) != 0;
}

/* Is the side to move in check? */
static bool in_check(const Position *p) { return attacked_by(p, king_square(p, p->side), p->side ^ WHITE, occupied(p)); }

/* Every square colour `by` attacks, or defends, with the board occupied as occ. */
static U64 attacks_of(const U64 *bb, int by, U64 occ) {
    U64 a = pawn_hits(bb[by | PAWN], by == WHITE) | king_from[lsb(bb[by | KING])];
    U64 n = bb[by | KNIGHT];
    if (n != 0) {
        U64 one = sideways(n), two = sideways2(n);
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
    }
#if LOCK
    U64 r = bb[by | ROOK] | bb[by | QUEEN], b = bb[by | BISHOP] | bb[by | QUEEN];
    if (r != 0) a |= rooks_see(r, occ);
    if (b != 0) a |= bishops_see(b, occ);
#else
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
#endif
    return a;
}

/* Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.) */
static bool en_passant_legal(const Position *p, int from, int to) {
    int us = p->side, them = us ^ WHITE, king = king_square(p, us);
    U64 captured = bit(to ^ 8), occ = (occupied(p) & ~bit(from) & ~captured) | bit(to);
    U64 pawn = us == WHITE ? white_pawn_from[king] : black_pawn_from[king];
    if ((pawn & men(p, them | PAWN) & ~captured) != 0) return false;
    if ((knight_from[king] & men(p, them | KNIGHT)) != 0) return false;
    U64 queens = men(p, them | QUEEN);
    if ((rook_from(king, occ) & (men(p, them | ROOK) | queens)) != 0) return false;
    return (bishop_from(king, occ) & (men(p, them | BISHOP) | queens)) == 0;
}

/* Can a pawn of the side to move legally capture onto sq en passant? */
static bool can_capture_en_passant(const Position *p, int sq) {
    U64 w = (p->side == WHITE ? black_pawn_from[sq] : white_pawn_from[sq]) & men(p, p->side | PAWN);
    while (w != 0) {
        if (en_passant_legal(p, lsb(w), sq)) return true;
        w &= w - 1;
    }
    return false;
}

/* ==== 5. Legal moves ==== */

/* What the moves of a position have in common: the king to move, how many men check it (2: two or
   more), the squares that answer a check (all of them when there is none), and the pinned men. */
typedef struct { int king, checks; U64 evade, pinned; } Context;

INLINE void look(const Position *p, Context *c) {
    int us = p->side, them = us ^ WHITE, king = king_square(p, us);
    U64 occ = occupied(p), queens = men(p, them | QUEEN);
    U64 rooks = men(p, them | ROOK) | queens, bishops = men(p, them | BISHOP) | queens;
    U64 pawn = us == WHITE ? white_pawn_from[king] : black_pawn_from[king];
    U64 check = (knight_from[king] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN));
    U64 pinned = 0, snipers = (rook_open[king] & rooks) | (bishop_open[king] & bishops);
    while (snipers != 0) {   /* sliders on a line with the king: a check, or a pin when one man stands between */
        int s = lsb(snipers);
        U64 on_line = between[king << 6 | s] & occ;
        snipers &= snipers - 1;
        if (on_line == 0) check |= bit(s);
        else if (!several(on_line)) pinned |= on_line & men(p, us);
    }
    c->king = king;
    c->pinned = pinned;
    c->checks = check == 0 ? 0 : several(check) ? 2 : 1;
    c->evade = check == 0 ? ALL : several(check) ? 0 : between[king << 6 | lsb(check)] | check;
}

/* Is the way free for the king on `king` to castle with its rook on `rook`? */
static bool castling_open(U64 occ, int king, int rook) {
    int rank = king & 56, king_to = rank | (rook > king ? 6 : 2), rook_to = rank | (rook > king ? 5 : 3);
    U64 way = between[king << 6 | king_to] | between[rook << 6 | rook_to] | bit(king_to) | bit(rook_to);
    return (way & occ & ~bit(king) & ~bit(rook)) == 0;
}
/* And safe? attacks: what the other side attacks, the king off the board; it gives no check. */
static bool castling_safe(const Position *p, int king, int rook, U64 attacks) {
    int them = p->side ^ WHITE, rank = king & 56, king_to = rank | (rook > king ? 6 : 2), rook_to = rank | (rook > king ? 5 : 3);
    if (((between[king << 6 | king_to] | bit(king_to)) & attacks) != 0) return false;
    U64 after = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(king_to) | bit(rook_to);   /* the rook may have stood in a rook's way */
    return (rook_from(king_to, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0;
}

/* The legal targets of the king of the side to move: its steps and its castlings. */
static U64 king_targets(const Position *p, const Context *c) {
    int us = p->side, king = c->king;
    U64 occ = occupied(p), targets = king_from[king] & ~men(p, us), castles = 0;
    if (p->castling != 0 && c->checks == 0) {
        int first = us == WHITE ? 0 : 2;
        for (int i = first; i < first + 2; i++) {
            if (((p->castling >> i) & 1) != 0 && castling_open(occ, king, p->castling_rook[i])) castles |= bit(p->castling_rook[i]);
        }
    }
    if ((targets | castles) == 0) return 0;
    U64 attacks = attacks_of(p->bb, us ^ WHITE, occ & ~bit(king));
    targets &= ~attacks;
    while (castles != 0) {
        int rook = lsb(castles);
        castles &= castles - 1;
        if (castling_safe(p, king, rook, attacks)) targets |= bit(rook);
    }
    return targets;
}

/* The legal targets of the man on from, a man of the side to move. */
INLINE U64 targets_of(const Position *p, int from, const Context *c) {
    int kind = p->board[from] & 7, us = p->side;
    if (kind == KING) return king_targets(p, c);
    U64 allowed = c->evade;
    if ((c->pinned & bit(from)) != 0) allowed &= line_of[c->king << 6 | from];
    if (kind == PAWN) {
        bool white = us == WHITE;
        U64 empty = ~occupied(p), one = ahead(bit(from), white) & empty;
        U64 two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty;
        U64 hits = white ? white_pawn_from[from] : black_pawn_from[from];
        U64 targets = (one | two | (hits & men(p, us ^ WHITE))) & allowed;
        if (p->en_passant != NO_SQUARE && (hits & bit(p->en_passant)) != 0 && en_passant_legal(p, from, p->en_passant))
            targets |= bit(p->en_passant);
        return targets;
    }
    allowed &= ~men(p, us);
    if (kind == KNIGHT) return knight_from[from] & allowed;
    if (kind == BISHOP) return bishop_from(from, occupied(p)) & allowed;
    if (kind == ROOK) return rook_from(from, occupied(p)) & allowed;
    return (rook_from(from, occupied(p)) | bishop_from(from, occupied(p))) & allowed;
}

/* The flags of the move from -> to of a man of this kind. */
INLINE int flags_of(const Position *p, int kind, int from, int to) {
    if (kind == PAWN) {
        if (to == p->en_passant) return FLAG_EN_PASSANT;
        if (to == from + 16 || from == to + 16) return FLAG_DOUBLE;
        return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
    }
    if (kind == KING && (men(p, p->side) & bit(to)) != 0) return FLAG_CASTLE;
    return 0;
}

/* The pawns of the side to move that no move is left to, pins and checks aside. */
INLINE U64 stuck_pawns(const Position *p) {
    if (p->en_passant != NO_SQUARE) return 0;
    U64 empty = ~occupied(p), enemies = men(p, p->side ^ WHITE);
    U64 free = p->side == WHITE ? (empty >> 8) | sideways(enemies >> 8) : (empty << 8) | sideways(enemies << 8);
    return men(p, p->side | PAWN) & ~free;
}

/* Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
   promotion once), and returns how many they are. */
static int write_moves(const Position *p, int *out, int at) {
    Context c;
    look(p, &c);
    int n = at;
    U64 own = men(p, p->side) & ~stuck_pawns(p);
    while (own != 0) {
        int from = lsb(own), kind = p->board[from] & 7;
        U64 targets = targets_of(p, from, &c);
        own &= own - 1;
        while (targets != 0) {
            int to = lsb(targets);
            targets &= targets - 1;
            out[n] = from | to << 6 | flags_of(p, kind, from, to) << 12;
            n++;
        }
    }
    return n - at;
}
/* The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are. */
int legal_moves(const Position *p, int *out) { return write_moves(p, out, 0); }

/* How many legal moves there are, each promotion counted. */
static int count_moves(const Position *p) {
    Context c;
    look(p, &c);
    int n = 0;
    U64 own = men(p, p->side), pawns = men(p, p->side | PAWN) & ~c.pinned;
    if (p->en_passant == NO_SQUARE) {   /* the pawns that are not pinned, all at once */
        bool white = p->side == WHITE;
        U64 empty = ~occupied(p), enemies = men(p, p->side ^ WHITE), last = white ? RANK_8 : RANK_1;
        U64 one = ahead(pawns, white) & empty, two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty & c.evade;
        U64 up = ahead(pawns, white), left = (up >> 1) & ~FILE_H & enemies & c.evade, right = (up << 1) & ~FILE_A & enemies & c.evade;
        one &= c.evade;
        n = count(one) + count(two) + count(left) + count(right);
        if (((one | left | right) & last) != 0) n += 3 * (count(one & last) + count(left & last) + count(right & last));
        own &= ~pawns;
    }
    while (own != 0) {
        int from = lsb(own);
        U64 targets = targets_of(p, from, &c);
        own &= own - 1;
        n += count(targets);
        if ((p->board[from] & 7) == PAWN) n += 3 * count(targets & (RANK_1 | RANK_8));
    }
    return n;
}

/* How the side to move stands: PLAYING while it has a legal move. */
enum { PLAYING = 0, STALEMATED = 1, MATED = 2 };
static int standing(const Position *p) {
    Context c;
    look(p, &c);
    int us = p->side;
    U64 own = men(p, us), occ = occupied(p);
    if (c.checks == 0) {   /* out of check, any move of a man that is not pinned will do: no attack map needed */
        U64 free = ~c.pinned, pawns = men(p, us | PAWN) & free;
        if ((ahead(pawns, us == WHITE) & ~occ) != 0) return PLAYING;
        U64 w = men(p, us | KNIGHT) & free;
        while (w != 0) {
            if ((knight_from[lsb(w)] & ~own) != 0) return PLAYING;
            w &= w - 1;
        }
        w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free;
        while (w != 0) {
            if ((bishop_from(lsb(w), occ) & ~own) != 0) return PLAYING;
            w &= w - 1;
        }
        w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free;
        while (w != 0) {
            if ((rook_from(lsb(w), occ) & ~own) != 0) return PLAYING;
            w &= w - 1;
        }
    }
    if (king_targets(p, &c) != 0) return PLAYING;
    if (c.checks == 2 && p->en_passant == NO_SQUARE) return MATED;
    U64 rest = own & ~stuck_pawns(p) & ~bit(c.king);
    while (rest != 0) {
        if (targets_of(p, lsb(rest), &c) != 0) return PLAYING;
        rest &= rest - 1;
    }
    return c.checks > 0 ? MATED : STALEMATED;
}

/* ==== 6. Moves made and taken back ==== */

/* Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
   unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35. */
INLINE U64 make(Position *p, int move, int promotion) {
    int from = move & 63, to = (move >> 6) & 63, flags = move >> 12;
    int us = p->side, them = us ^ WHITE, man = p->board[from], captured = 0;
    int castling = p->castling, halfmove = p->halfmove, en_passant = p->en_passant;
    U64 f = bit(from), t = bit(to);
    if ((flags & FLAG_CASTLE) != 0) {
        int rook = us | ROOK, rank = from & 56;
        int king_to = rank | (to > from ? 6 : 2), rook_to = rank | (to > from ? 5 : 3);
        p->bb[man] ^= f ^ bit(king_to);
        p->bb[rook] ^= t ^ bit(rook_to);
        p->bb[us] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p->board[from] = 0;
        p->board[to] = 0;
        p->board[king_to] = (U8)man;
        p->board[rook_to] = (U8)rook;
        p->halfmove = halfmove + 1;
    } else {
        captured = p->board[to];
        if (captured != 0) {
            p->bb[captured] ^= t;
            p->bb[them] ^= t;
        } else if ((flags & FLAG_EN_PASSANT) != 0) {
            p->bb[them | PAWN] ^= bit(to ^ 8);
            p->bb[them] ^= bit(to ^ 8);
            p->board[to ^ 8] = 0;
        }
        int now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man;
        p->bb[man] ^= f;
        p->bb[now] ^= t;
        p->bb[us] ^= f | t;
        p->board[from] = 0;
        p->board[to] = (U8)now;
        p->halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1;
    }
    if (castling != 0) p->castling = castling & ~(p->rights_at[from] | p->rights_at[to]);
    p->side = them;
    p->en_passant = NO_SQUARE;
    if ((flags & FLAG_DOUBLE) != 0 && can_capture_en_passant(p, (from + to) >> 1)) p->en_passant = (from + to) >> 1;
    return (U64)(move | man << 16 | captured << 20 | castling << 24) | (U64)(en_passant + 1) << 28 | (U64)halfmove << 35;
}

/* Takes back a move, from what make returned. */
INLINE void unmake(Position *p, U64 undo) {
    int low = (int)(undo & 0xFFFFFFF), from = low & 63, to = (low >> 6) & 63, flags = (low >> 12) & 15;
    int man = (low >> 16) & 15, captured = (low >> 20) & 15, them = p->side, us = them ^ WHITE;
    U64 f = bit(from), t = bit(to);
    if ((flags & FLAG_CASTLE) != 0) {
        int rook = us | ROOK, rank = from & 56;
        int king_to = rank | (to > from ? 6 : 2), rook_to = rank | (to > from ? 5 : 3);
        p->bb[man] ^= f ^ bit(king_to);
        p->bb[rook] ^= t ^ bit(rook_to);
        p->bb[us] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p->board[king_to] = 0;
        p->board[rook_to] = 0;
        p->board[from] = (U8)man;
        p->board[to] = (U8)rook;
    } else {
        p->bb[p->board[to]] ^= t;
        p->bb[man] ^= f;
        p->bb[us] ^= f | t;
        p->board[from] = (U8)man;
        p->board[to] = (U8)captured;
        if (captured != 0) {
            p->bb[captured] ^= t;
            p->bb[them] ^= t;
        } else if ((flags & FLAG_EN_PASSANT) != 0) {
            p->bb[them | PAWN] ^= bit(to ^ 8);
            p->bb[them] ^= bit(to ^ 8);
            p->board[to ^ 8] = (U8)(them | PAWN);
        }
    }
    p->side = us;
    p->castling = (low >> 24) & 15;
    p->en_passant = (int)((undo >> 28) & 127) - 1;
    p->halfmove = (int)(undo >> 35);
}

/* The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on. */
static U64 lines_of(Position *p, int depth, int *moves, int at) {
    if (depth == 1) return (U64)count_moves(p);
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
U64 perft(Position *p, int depth) {
    if (depth <= 0) return 1;
    int *moves = new_int(MAX_MOVES * depth);
    U64 lines = lines_of(p, depth, moves, 0);
    drop_int(moves);
    return lines;
}

/* ==== 7. The code of a position, and sets of positions ==== */

/* The exact code of a position, four words: three bit planes of the kinds and one of the white men.
   The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
   and with Black to move the last word is turned over. Equal codes are equal positions. */
/*<h>*/
enum { WORDS = 4 };
/*</h>*/
INLINE void write_code(const Position *p, U64 *out, int at) {
    const U64 *b = p->bb;
    U64 pawns = b[1] | b[9], kings = b[2] | b[10], queens = b[3] | b[11], knights = b[4] | b[12], rooks = b[5] | b[13], bishops = b[6] | b[14];
    U64 middle = kings | queens | bishops, last = b[WHITE];
    if (p->castling != 0) for (int i = 0; i < 4; i++) if (((p->castling >> i) & 1) != 0) middle |= bit(p->castling_rook[i]);
    if (p->en_passant != NO_SQUARE) last |= bit(p->en_passant);
    out[at] = pawns | queens | rooks;
    out[at + 1] = middle;
    out[at + 2] = knights | rooks | bishops;
    out[at + 3] = p->side == WHITE ? last : ~last;
}

/* A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
   a new generation. A slot is generation << 16 | tag and the four words of the code. */
enum { SLOT = 5, FIRST_BITS = 8 };
typedef struct {
    U64 *slots;            /* 1 << bits slots, with room for 1 << room */
    U64 *spare;            /* the table before the last growth, for the next one */
    int bits, room, spare_room, generation, used;
} PositionSet;

static void set_start(PositionSet *s) {
    s->bits = FIRST_BITS;
    s->room = FIRST_BITS;
    s->generation = 1;
    s->used = 0;
    s->spare_room = 0;
    s->slots = new_u64(SLOT << FIRST_BITS);
    s->spare = new_u64(SLOT);
}
static void set_clear(PositionSet *s) {
    while (s->bits > FIRST_BITS && 40 * s->used < 7 << s->bits) s->bits--;   /* as large as the last search needed */
    if (s->generation > 0x7FFFFF00) {
        s->generation = 0;
        for (int i = 0; i < SLOT << s->room; i++) s->slots[i] = 0;
        for (int i = 0; i < SLOT << s->spare_room; i++) s->spare[i] = 0;
    }
    s->generation++;
    s->used = 0;
}

/* Where in a table of 1 << bits slots the search for a code begins. */
INLINE int code_hash(U64 a, U64 b, U64 c, U64 d, int bits) {
    U64 mixed = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16));
    return (int)(multiply(mixed, 0x9E3779B97F4A7C15ULL) >> (64 - bits));
}

/* The slot of the code k[at..]: its own, or the free one where it goes. */
INLINE int set_find(const PositionSet *s, const U64 *k, int at) {
    U64 a = k[at], b = k[at + 1], c = k[at + 2], d = k[at + 3];
    int slot = code_hash(a, b, c, d, s->bits), last = (1 << s->bits) - 1;
    int i = SLOT * slot;
    while ((int)(s->slots[i] >> 16) == s->generation &&
           (s->slots[i + 1] != a || s->slots[i + 2] != b || s->slots[i + 3] != c || s->slots[i + 4] != d)) {
        slot = (slot + 1) & last;
        i = SLOT * slot;
    }
    return i;
}

/* Twice the slots: the positions move into the other table, under a new generation. */
static void set_grow(PositionSet *s) {
    U64 *old = s->slots;
    int size = 1 << s->bits, before = s->generation, room = s->room;
    s->bits++;
    if (s->spare_room < s->bits) {
        drop_u64(s->spare);
        s->spare = new_u64(SLOT << s->bits);
        s->spare_room = s->bits;
    }
    s->slots = s->spare;
    s->room = s->spare_room;
    s->spare = old;
    s->spare_room = room;
    s->generation++;
    for (int i = 0; i < SLOT * size; i += SLOT) {
        if ((int)(old[i] >> 16) != before) continue;
        int to = set_find(s, old, i + 1);
        s->slots[to] = (U64)s->generation << 16 | (old[i] & 0xFFFF);
        for (int j = 1; j < SLOT; j++) s->slots[to + j] = old[i + j];
    }
}

#if FULL
INLINE bool set_has(const PositionSet *s, const U64 *k, int at) { return (int)(s->slots[set_find(s, k, at)] >> 16) == s->generation; }
#endif

/* The tag of the code, or -1 when it is not in the set; then it is added with `tag`. */
INLINE int set_put(PositionSet *s, const U64 *k, int at, int tag) {
    int i = set_find(s, k, at);
    if ((int)(s->slots[i] >> 16) == s->generation) return (int)(s->slots[i] & 0xFFFF);
    s->slots[i] = (U64)s->generation << 16 | (U64)tag;
    for (int j = 0; j < WORDS; j++) s->slots[i + 1 + j] = k[at + j];
    s->used++;
    if (10 * s->used > 7 << s->bits) set_grow(s);
    return -1;
}
/* A new tag for a code of the set. */
INLINE void set_tag(PositionSet *s, const U64 *k, int at, int tag) {
    int i = set_find(s, k, at);
    s->slots[i] = (U64)s->generation << 16 | (U64)tag;
}

