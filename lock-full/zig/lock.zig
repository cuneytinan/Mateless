//! Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
//! pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
//! integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.

inline fn lsb(w: u64) i32 {
    return @ctz(w);
}
inline fn count(w: u64) i32 {
    return @popCount(w);
}
/// A square as an index, and as a shift.
inline fn at(i: i32) usize {
    return @intCast(i);
}
inline fn by(i: i32) u6 {
    return @intCast(i);
}
inline fn wide(i: i32) u64 {
    return @intCast(i);
}

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
pub const Pieces = struct {
    white_pawns: u64 = 0,
    black_pawns: u64 = 0,
    white_king: u64 = 0,
    black_king: u64 = 0,
    white_bishops: u64 = 0,
    black_bishops: u64 = 0,
    white_knights: u64 = 0,
    black_knights: u64 = 0,
    white_rooks: u64 = 0,
    black_rooks: u64 = 0,
    white_queens: u64 = 0,
    black_queens: u64 = 0,
    white_to_move: bool = true,
    en_passant: bool = false, // the side to move can capture en passant
    white_castles: bool = false, // White has a castling right (its king and that rook in place)
    black_castles: bool = false,
};

// ==== 2. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const BLACK: i32 = 0;
const WHITE: i32 = 8;
const PAWN: i32 = 1;
const KING: i32 = 2;
const QUEEN: i32 = 3;
const KNIGHT: i32 = 4;
const ROOK: i32 = 5;
const BISHOP: i32 = 6;
const NO_SQUARE: i32 = -1;

// ==== 3. Bitboards ====

const ALL: u64 = 0xFFFFFFFFFFFFFFFF;
const FILE_A: u64 = 0x0101010101010101;
const FILE_H: u64 = 0x8080808080808080;
const FILE_AB: u64 = 0x0303030303030303;
const FILE_GH: u64 = 0xC0C0C0C0C0C0C0C0;
const RANK_1: u64 = 0xFF;
const RANK_3: u64 = 0x0000000000FF0000;
const RANK_6: u64 = 0x0000FF0000000000;
const RANK_8: u64 = 0xFF00000000000000;
const DARK_SQUARES: u64 = 0xAA55AA55AA55AA55; // a1 is dark
inline fn bit(sq: i32) u64 {
    return wide(1) << by(sq);
}

inline fn several(w: u64) bool {
    return (w & (w -% 1)) != 0;
}

// The two squares beside every square of the set.
inline fn sideways(w: u64) u64 {
    return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H);
}

inline fn sideways2(w: u64) u64 {
    return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH);
}

inline fn north(w: u64) u64 {
    return w << 8;
}

inline fn south(w: u64) u64 {
    return w >> 8;
}

// Every square of the set and its eight neighbours.
inline fn zone(w: u64) u64 {
    const v: u64 = w | (w << 8) | (w >> 8);
    return v | sideways(v);
}

// The four diagonal neighbours of every square of the set.
inline fn diagonal(w: u64) u64 {
    return sideways((w << 8) | (w >> 8));
}

// What pawns attack: White's north, Black's south.
inline fn pawnHits(p: u64, white: bool) u64 {
    return if (white) sideways(p << 8) else sideways(p >> 8);
}

// One step the way a side's pawns go.
inline fn ahead(p: u64, white: bool) u64 {
    return if (white) p << 8 else p >> 8;
}

// The squares a knight and a king step to.
const knight_from = [_]u64{
    0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
    0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
    0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
    0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
    0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
    0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
    0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
    0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
    0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
    0x5088008850000000, 0xA0100010A0000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
    0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, 0x8800885000000000, 0x100010A000000000,
    0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
    0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000,
};
const king_from = [_]u64{
    0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
    0x0000000000007050, 0x000000000000E0A0, 0x000000000000C040, 0x0000000000030203, 0x0000000000070507,
    0x00000000000E0A0E, 0x00000000001C141C, 0x0000000000382838, 0x0000000000705070, 0x0000000000E0A0E0,
    0x0000000000C040C0, 0x0000000003020300, 0x0000000007050700, 0x000000000E0A0E00, 0x000000001C141C00,
    0x0000000038283800, 0x0000000070507000, 0x00000000E0A0E000, 0x00000000C040C000, 0x0000000302030000,
    0x0000000705070000, 0x0000000E0A0E0000, 0x0000001C141C0000, 0x0000003828380000, 0x0000007050700000,
    0x000000E0A0E00000, 0x000000C040C00000, 0x0000030203000000, 0x0000070507000000, 0x00000E0A0E000000,
    0x00001C141C000000, 0x0000382838000000, 0x0000705070000000, 0x0000E0A0E0000000, 0x0000C040C0000000,
    0x0003020300000000, 0x0007050700000000, 0x000E0A0E00000000, 0x001C141C00000000, 0x0038283800000000,
    0x0070507000000000, 0x00E0A0E000000000, 0x00C040C000000000, 0x0302030000000000, 0x0705070000000000,
    0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, 0xE0A0E00000000000,
    0xC040C00000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
    0x2838000000000000, 0x5070000000000000, 0xA0E0000000000000, 0x40C0000000000000,
};

// Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
fn bishopsSee(from: u64, occ: u64) u64 {
    const open: u64 = ~occ;
    var seen: u64 = 0;
    var ne: u64 = from;
    var nw: u64 = from;
    var se: u64 = from;
    var sw: u64 = from;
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

fn rooksSee(from: u64, occ: u64) u64 {
    const open: u64 = ~occ;
    var seen: u64 = 0;
    var n: u64 = from;
    var s: u64 = from;
    var e: u64 = from;
    var w: u64 = from;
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

fn bishopFrom(sq: i32, occ: u64) u64 {
    return bishopsSee(bit(sq), occ);
}

fn rookFrom(sq: i32, occ: u64) u64 {
    return rooksSee(bit(sq), occ);
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
fn slidersOn(sq: i32, occ: u64, bishops: u64, rooks: u64) u64 {
    var seen: u64 = 0;
    if (bishops != 0) {
        seen = bishopFrom(sq, occ) & bishops;
    }
    if (rooks != 0) {
        seen |= rookFrom(sq, occ) & rooks;
    }
    return seen;
}

fn snipersOn(sq: i32, bishops: u64, rooks: u64) u64 {
    return slidersOn(sq, 0, bishops, rooks);
}

// The squares strictly between a and b on one line, and the whole line through them.
fn squaresBetween(a: i32, b: i32) u64 {
    const slant: u64 = bishopFrom(a, bit(b));
    if ((slant & bit(b)) != 0) {
        return slant & bishopFrom(b, bit(a));
    }
    return rookFrom(a, bit(b)) & rookFrom(b, bit(a));
}

fn lineThrough(a: i32, b: i32) u64 {
    const slant: u64 = bishopFrom(a, 0);
    return (if ((slant & bit(b)) != 0) slant & bishopFrom(b, 0) else rookFrom(a, 0) & rookFrom(b, 0)) | bit(a) | bit(b);
}

// ==== 4. Attacks ====

// Every square colour `by` attacks, or defends, with the board occupied as occ.
fn attacksOf(bb: []const u64, by_2: i32, occ: u64) u64 {
    var a: u64 = pawnHits(bb[at(by_2 | PAWN)], by_2 == WHITE) | king_from[at(lsb(bb[at(by_2 | KING)]))];
    const n: u64 = bb[at(by_2 | KNIGHT)];
    if (n != 0) {
        const one: u64 = sideways(n);
        const two: u64 = sideways2(n);
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
    }
    const r: u64 = bb[at(by_2 | ROOK)] | bb[at(by_2 | QUEEN)];
    const b: u64 = bb[at(by_2 | BISHOP)] | bb[at(by_2 | QUEEN)];
    if (r != 0) {
        a |= rooksSee(r, occ);
    }
    if (b != 0) {
        a |= bishopsSee(b, occ);
    }
    return a;
}

// ==== 5. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE: i32 = 1;
const ASK_BLACK: i32 = 2;
const ASK_BOTH: i32 = 3;
inline fn askBit(colour: i32) i32 {
    return if (colour == WHITE) ASK_WHITE else ASK_BLACK;
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
const Census = struct {
    wp: u64,
    bp: u64,
    wk: u64,
    bk: u64,
    wb: u64,
    bb: u64,
    w_twin: u64,
    b_twin: u64,
    side: i32,
};

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
const Reach = struct {
    w_cone: u64,
    b_cone: u64,
    w_king: u64,
    b_king: u64,
    w_bish: u64,
    b_bish: u64,
    boxed: u64,
};

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
inline fn fillNorth(g: u64, p: u64) u64 {
    const a: u64 = g | (p & (g << 8));
    const q: u64 = p & (p << 8);
    const b: u64 = a | (q & (a << 16));
    const r: u64 = q & (q << 16);
    return b | (r & (b << 32));
}

inline fn fillSouth(g: u64, p: u64) u64 {
    const a: u64 = g | (p & (g >> 8));
    const q: u64 = p & (p >> 8);
    const b: u64 = a | (q & (a >> 16));
    const r: u64 = q & (q >> 16);
    return b | (r & (b >> 32));
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
inline fn takesSouth(t: u64, wall: u64) u64 {
    return t | south(fillSouth(t & ~wall, ~wall));
}

inline fn takesNorth(t: u64, wall: u64) u64 {
    return t | north(fillNorth(t & ~wall, ~wall));
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
inline fn twinSquares(b: u64) u64 {
    const dark: u64 = b & DARK_SQUARES;
    const light: u64 = b & ~DARK_SQUARES;
    return (if (several(dark)) ~DARK_SQUARES else 0) | (if (several(light)) DARK_SQUARES else 0);
}

inline fn takeCensus(b: []const u64, side: i32, c: *Census) void {
    c.side = side;
    c.wp = b[at(WHITE | PAWN)];
    c.bp = b[at(BLACK | PAWN)];
    c.wk = b[at(WHITE | KING)];
    c.bk = b[at(BLACK | KING)];
    c.wb = b[at(WHITE | BISHOP)];
    c.bb = b[at(BLACK | BISHOP)];
    c.w_twin = twinSquares(c.wb);
    c.b_twin = twinSquares(c.bb);
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
inline fn netCatches(hits: u64, king: u64, bishops: u64, cone: u64, mater: u64, boxed: u64, twins: u64) bool {
    const free: u64 = ~(cone | boxed | zone(mater) | hits);
    const spare: u64 = free & ~bishops;
    const two: u64 = (north(free) | south(free)) & sideways(free) & ~twins;
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0;
}

// Of the sides in ask, those whose king the net can catch.
inline fn netLeaksTo(c: *const Census, s: *const Reach, ask: i32) i32 {
    var leaks: i32 = 0;
    if ((ask & ASK_WHITE) != 0) {
        const hits: u64 = diagonal(s.b_bish) | sideways(south(s.b_cone));
        if (netCatches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin)) {
            leaks |= ASK_WHITE;
        }
    }
    if ((ask & ASK_BLACK) != 0) {
        const hits_2: u64 = diagonal(s.w_bish) | sideways(north(s.w_cone));
        if (netCatches(hits_2, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin)) {
            leaks |= ASK_BLACK;
        }
    }
    return leaks;
}

// Can a pawn promote, or a pawn capture a pawn?
inline fn pawnsBreak(w_cone: u64, b_cone: u64) bool {
    return ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0;
}

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
fn diagonalMeets(from: i32, block: u64, squares: u64) bool {
    return (bishopFrom(from, block) & squares) != 0;
}

fn stalemateGuard(taken_in: u64, reach: u64, shut: u64, enemy_king: u64, enemy_bishops: bool, block: u64) u64 {
    var taken = taken_in;
    var guard: u64 = 0;
    while (taken != 0) {
        const sq: i32 = lsb(taken);
        const pawn: u64 = bit(sq);
        const near: u64 = king_from[at(sq)];
        const from: u64 = near & enemy_king;
        var kings: u64 = reach & ~(near | pawn);
        const closed: u64 = shut | near | pawn;
        var held: bool = true;
        taken &= taken -% 1;
        while (kings != 0 and held) {
            const k: i32 = lsb(kings);
            kings &= kings -% 1;
            if ((king_from[at(k)] & ~closed) != 0) {
                held = false;
            } else if (enemy_bishops and diagonalMeets(k, block | pawn, from)) {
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
inline fn checkSeed(c: *const Census) u64 {
    const white: bool = c.side == WHITE;
    const king: u64 = if (white) c.wk else c.bk;
    const enemy: u64 = if (white) c.bk else c.wk;
    const own: u64 = if (white) c.wp else c.bp;
    const pawns: u64 = if (white) c.bp else c.wp;
    if ((c.wb | c.bb) != 0) {
        return king;
    }
    const checking: u64 = pawnHits(king, white) & pawns;
    if (checking == 0) {
        return king;
    }
    const steps: u64 = king_from[at(lsb(king))] & ~own & ~pawnHits(pawns, !white) & ~king_from[at(lsb(enemy))];
    if (steps == 0 or (pawnHits(checking, !white) & own) != 0) {
        return king;
    }
    return steps;
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
fn lockLevel(c: *const Census, frozen: u64, out: *Reach) bool {
    const wp: u64 = c.wp;
    const bp: u64 = c.bp;
    const wk: u64 = c.wk;
    const bk: u64 = c.bk;
    const white_frozen: bool = frozen == wk;
    const black_frozen: bool = frozen == bk;
    if (pawnsBreak(fillNorth(wp, ~((bp & ~wk) | frozen)), fillSouth(bp, ~((wp & ~bk) | frozen)))) {
        return false;
    }
    const near_white: u64 = if (white_frozen) zone(wk) else 0;
    const near_black: u64 = if (black_frozen) zone(bk) else 0;
    const w_seed: u64 = if (frozen == 0 and c.side == WHITE) checkSeed(c) else wk;
    const b_seed: u64 = if (frozen == 0 and c.side == BLACK) checkSeed(c) else bk;
    var w_fixed: u64 = wp;
    var b_fixed: u64 = bp;
    var w_king: u64 = w_seed;
    var b_king: u64 = b_seed;
    var w_take: u64 = w_seed;
    var b_take: u64 = b_seed;
    var w_wall: u64 = ALL;
    var b_wall: u64 = ALL;
    var w_guard: u64 = ALL;
    var b_guard: u64 = ALL;
    var changed: bool = true;
    while (changed) {
        const w_wall_before: u64 = w_wall;
        const b_wall_before: u64 = b_wall;
        w_wall = (wp & ~(b_take & ~w_guard)) | frozen;
        b_wall = (bp & ~(w_take & ~b_guard)) | frozen;
        const wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        const bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed) {
            break;
        }
        const b_hits: u64 = sideways(south(bf));
        const w_hits: u64 = sideways(north(wf));
        var w: u64 = w_king;
        var b: u64 = b_king;
        const w_open: u64 = ~(wf | b_hits | near_black);
        const b_open: u64 = ~(bf | w_hits | near_white);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        const w_east: u64 = w_open & ~FILE_A;
        const w_west: u64 = w_open & ~FILE_H;
        const b_east: u64 = b_open & ~FILE_A;
        const b_west: u64 = b_open & ~FILE_H;
        var w_seen: u64 = 0;
        var b_seen: u64 = 0;
        while (((w ^ w_seen) | (b ^ b_seen)) != 0) {
            var v: u64 = w | (w << 8) | (w >> 8);
            var u: u64 = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        if ((white_frozen and w != wk) or (black_frozen and b != bk)) {
            return false; // the frozen king can move
        }
        const bt: u64 = takesSouth(b_take | b, b_wall);
        const wt: u64 = takesNorth(w_take | w, w_wall);
        const block: u64 = wf | bf;
        const w_taken: u64 = wp & bt & wf;
        const b_taken: u64 = bp & wt & bf;
        var wg: u64 = 0;
        var bg: u64 = 0;
        if (c.wb == 0 and w_taken != 0 and wp == wf) {
            wg = stalemateGuard(w_taken, w, wf | b_hits, b, c.bb != 0, block);
        }
        if (c.bb == 0 and b_taken != 0 and bp == bf) {
            bg = stalemateGuard(b_taken, b, bf | w_hits, w, c.wb != 0, block);
        }
        changed = wg != w_guard or bg != b_guard or wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or bt != b_take or wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
        w_guard = wg;
        b_guard = bg;
    }
    if ((w_guard | b_guard) != 0) { // a king that takes a guarded pawn ends the game: its reach stops there
        const w_open_2: u64 = ~(w_fixed | sideways(south(b_fixed)) | near_black | (bp & b_guard));
        const b_open_2: u64 = ~(b_fixed | sideways(north(w_fixed)) | near_white | (wp & w_guard));
        w_king = w_seed;
        b_king = b_seed;
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        const w_east_2: u64 = w_open_2 & ~FILE_A;
        const w_west_2: u64 = w_open_2 & ~FILE_H;
        const b_east_2: u64 = b_open_2 & ~FILE_A;
        const b_west_2: u64 = b_open_2 & ~FILE_H;
        var w_seen_2: u64 = 0;
        var b_seen_2: u64 = 0;
        while (((w_king ^ w_seen_2) | (b_king ^ b_seen_2)) != 0) {
            var v_2: u64 = w_king | (w_king << 8) | (w_king >> 8);
            var u_2: u64 = b_king | (b_king << 8) | (b_king >> 8);
            w_seen_2 = w_king | (v_2 & w_open_2) | ((v_2 << 1) & w_east_2) | ((v_2 >> 1) & w_west_2);
            b_seen_2 = b_king | (u_2 & b_open_2) | ((u_2 << 1) & b_east_2) | ((u_2 >> 1) & b_west_2);
            v_2 = w_seen_2 | (w_seen_2 << 8) | (w_seen_2 >> 8);
            u_2 = b_seen_2 | (b_seen_2 << 8) | (b_seen_2 >> 8);
            w_king = w_seen_2 | (v_2 & w_open_2) | ((v_2 << 1) & w_east_2) | ((v_2 >> 1) & w_west_2);
            b_king = b_seen_2 | (u_2 & b_open_2) | ((u_2 << 1) & b_east_2) | ((u_2 >> 1) & b_west_2);
        }
    }
    const w_cone: u64 = fillNorth(wp, ~b_wall);
    const b_cone: u64 = fillSouth(bp, ~w_wall);
    var w_bish: u64 = c.wb;
    var b_bish: u64 = c.bb;
    if (pawnsBreak(w_cone, b_cone)) {
        return false;
    }
    if ((w_bish | b_bish) != 0) {
        const open: u64 = ~(w_fixed | b_fixed);
        // and both sides' bishops
        const open_east: u64 = open & ~FILE_A;
        const open_west: u64 = open & ~FILE_H;
        var wb_seen: u64 = 0;
        var bb_seen: u64 = 0;
        while (((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0) {
            var v_3: u64 = (w_bish << 8) | (w_bish >> 8);
            var u_3: u64 = (b_bish << 8) | (b_bish >> 8);
            wb_seen = w_bish | ((v_3 << 1) & open_east) | ((v_3 >> 1) & open_west);
            bb_seen = b_bish | ((u_3 << 1) & open_east) | ((u_3 >> 1) & open_west);
            v_3 = (wb_seen << 8) | (wb_seen >> 8);
            u_3 = (bb_seen << 8) | (bb_seen >> 8);
            w_bish = wb_seen | ((v_3 << 1) & open_east) | ((v_3 >> 1) & open_west);
            b_bish = bb_seen | ((u_3 << 1) & open_east) | ((u_3 >> 1) & open_west);
        }
        if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) {
            return false; // a bishop meets a pawn's path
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
const MAX_PAIRS: i32 = 3;

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
const Family = struct {
    wp: u64,
    bp: u64,
    wall: u64,
    w_king: u64,
    b_king: u64,
    w_take: u64,
    b_take: u64,
    w_bish: u64,
    b_bish: u64,
    w_cone: u64,
    b_cone: u64,
    w_fixed: u64,
    b_fixed: u64,
};

// lockLevel on a family, in place.
fn familyLevel(c: *const Census, g: *Family, frozen: u64) bool {
    const wp: u64 = g.wp;
    const bp: u64 = g.bp;
    const wk: u64 = c.wk;
    const bk: u64 = c.bk;
    const wall: u64 = g.wall | frozen;
    const white_frozen: bool = frozen == wk;
    const black_frozen: bool = frozen == bk;
    const near_white: u64 = if (white_frozen) zone(wk) else 0;
    const near_black: u64 = if (black_frozen) zone(bk) else 0;
    if (pawnsBreak(fillNorth(wp, ~((bp & ~g.w_take) | wall)), fillSouth(bp, ~((wp & ~g.b_take) | wall)))) {
        return false;
    }
    var w_fixed: u64 = wp;
    var b_fixed: u64 = bp;
    var w_king: u64 = g.w_king;
    var b_king: u64 = g.b_king;
    var w_take: u64 = g.w_take;
    var b_take: u64 = g.b_take;
    var w_wall: u64 = ALL;
    var b_wall: u64 = ALL;
    var changed: bool = true;
    while (changed) {
        const w_wall_before: u64 = w_wall;
        const b_wall_before: u64 = b_wall;
        w_wall = (wp & ~b_take) | wall;
        b_wall = (bp & ~w_take) | wall;
        const wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        const bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed) {
            break;
        }
        var w: u64 = w_king;
        var b: u64 = b_king;
        const w_open: u64 = ~(wf | sideways(south(bf)) | near_black);
        const b_open: u64 = ~(bf | sideways(north(wf)) | near_white);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        const w_east: u64 = w_open & ~FILE_A;
        const w_west: u64 = w_open & ~FILE_H;
        const b_east: u64 = b_open & ~FILE_A;
        const b_west: u64 = b_open & ~FILE_H;
        var w_seen: u64 = 0;
        var b_seen: u64 = 0;
        while (((w ^ w_seen) | (b ^ b_seen)) != 0) {
            var v: u64 = w | (w << 8) | (w >> 8);
            var u: u64 = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        if ((white_frozen and w != wk) or (black_frozen and b != bk)) {
            return false;
        }
        const bt: u64 = takesSouth(b_take | b, b_wall);
        const wt: u64 = takesNorth(w_take | w, w_wall);
        changed = wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or bt != b_take or wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
    }
    const w_cone: u64 = fillNorth(wp, ~b_wall);
    const b_cone: u64 = fillSouth(bp, ~w_wall);
    var w_bish: u64 = g.w_bish;
    var b_bish: u64 = g.b_bish;
    if (pawnsBreak(w_cone, b_cone)) {
        return false;
    }
    if ((w_bish | b_bish) != 0) {
        const open: u64 = ~(w_fixed | b_fixed);
        // and both sides' bishops
        const open_east: u64 = open & ~FILE_A;
        const open_west: u64 = open & ~FILE_H;
        var wb_seen: u64 = 0;
        var bb_seen: u64 = 0;
        while (((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0) {
            var v_2: u64 = (w_bish << 8) | (w_bish >> 8);
            var u_2: u64 = (b_bish << 8) | (b_bish >> 8);
            wb_seen = w_bish | ((v_2 << 1) & open_east) | ((v_2 >> 1) & open_west);
            bb_seen = b_bish | ((u_2 << 1) & open_east) | ((u_2 >> 1) & open_west);
            v_2 = (wb_seen << 8) | (wb_seen >> 8);
            u_2 = (bb_seen << 8) | (bb_seen >> 8);
            w_bish = wb_seen | ((v_2 << 1) & open_east) | ((v_2 >> 1) & open_west);
            b_bish = bb_seen | ((u_2 << 1) & open_east) | ((u_2 >> 1) & open_west);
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
fn familyProves(c: *const Census, g: *Family, frozen: u64, held: u64, ask: i32) i32 {
    if (!familyLevel(c, g, frozen)) {
        return 0;
    }
    if ((held & ~(g.w_fixed | g.b_fixed)) != 0) {
        return 0;
    }
    var s: Reach = undefined;
    s.w_cone = g.w_cone;
    s.b_cone = g.b_cone;
    s.w_king = g.w_king;
    s.b_king = g.b_king;
    s.w_bish = g.w_bish;
    s.b_bish = g.b_bish;
    s.boxed = 0;
    return ask & ~netLeaksTo(c, &s, ask);
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
const POWER_OF_3 = [_]u8{
    1, 3, 9, 27,
};
fn familiesProve(c: *const Census, first: *const Family, gaps_in: u64, k: i32, frozen: u64, ask_in: i32) i32 {
    var gaps = gaps_in;
    var ask = ask_in;
    var sets: [162]u64 = undefined; // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    var gap: [3]u64 = undefined;
    var i: i32 = 0;
    while (i < k) : (i += 1) {
        gap[at(i)] = bit(lsb(gaps));
        gaps &= gaps -% 1;
    }
    sets[0] = first.w_king;
    sets[1] = first.b_king;
    sets[2] = first.w_take;
    sets[3] = first.b_take;
    sets[4] = first.w_bish;
    sets[5] = first.b_bish;
    var f: i32 = 1;
    while (f < @as(i32, POWER_OF_3[at(k)])) : (f += 1) {
        if (ask == 0) {
            return 0;
        }
        var g: Family = undefined;
        g.wp = c.wp;
        g.bp = c.bp;
        g.wall = 0;
        g.w_king = 0;
        g.b_king = 0;
        g.w_take = 0;
        g.b_take = 0;
        g.w_bish = 0;
        g.b_bish = 0;
        var held: u64 = 0;
        var rest: i32 = f;
        var i_2: i32 = 0;
        while (i_2 < k) : (i_2 += 1) {
            const state: i32 = @rem(rest, 3);
            const pawn: u64 = if (state == 1) south(gap[at(i_2)]) else north(gap[at(i_2)]);
            rest = @divTrunc(rest, 3);
            if (state == 0) {
                g.wall |= gap[at(i_2)];
                held |= south(gap[at(i_2)]) | north(gap[at(i_2)]);
                continue;
            }
            if (state == 1) {
                g.wp = (g.wp & ~pawn) | gap[at(i_2)];
            } else {
                g.bp = (g.bp & ~pawn) | gap[at(i_2)];
            }
            const from: i32 = 6 * (f - state * @as(i32, POWER_OF_3[at(i_2)]));
            g.w_king |= sets[at(from)] & ~gap[at(i_2)];
            g.b_king |= sets[at(from + 1)] & ~gap[at(i_2)];
            g.w_take |= sets[at(from + 2)];
            g.b_take |= sets[at(from + 3)];
            g.w_bish |= sets[at(from + 4)] & ~gap[at(i_2)];
            g.b_bish |= sets[at(from + 5)] & ~gap[at(i_2)];
        }
        ask = familyProves(c, &g, frozen, held, ask);
        sets[at(6 * f)] = g.w_king;
        sets[at(6 * f + 1)] = g.b_king;
        sets[at(6 * f + 2)] = g.w_take;
        sets[at(6 * f + 3)] = g.b_take;
        sets[at(6 * f + 4)] = g.w_bish;
        sets[at(6 * f + 5)] = g.b_bish;
    }
    return ask;
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
fn pairsLevel(c: *const Census, gaps: u64, k: i32, frozen: u64, ask: i32) i32 {
    var rest: i32 = ask;
    var proven: i32 = 0;
    var s: Reach = undefined;
    if (k <= MAX_PAIRS) {
        var g: Family = undefined;
        g.wp = c.wp;
        g.bp = c.bp;
        g.wall = gaps;
        g.w_king = c.wk;
        g.b_king = c.bk;
        g.w_take = c.wk;
        g.b_take = c.bk;
        g.w_bish = c.wb;
        g.b_bish = c.bb;
        if (!familyLevel(c, &g, frozen)) {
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
            rest = ask & ~netLeaksTo(c, &s, ask);
            if (rest != 0) {
                proven = familiesProve(c, &g, gaps, k, frozen, rest);
            }
        }
        rest &= ~proven;
    }
    if (rest != 0 and lockLevel(c, frozen, &s)) {
        proven |= rest & ~netLeaksTo(c, &s, rest);
    }
    return proven;
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
const Boxes = struct {
    wx: u64,
    bx: u64,
    w_steps: u64,
    b_steps: u64,
    wk_holds: bool,
    bk_holds: bool,
};

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
fn boxedSteps(knights_in: u64, rooks: u64, queens: u64, own: u64) u64 {
    var knights = knights_in;
    const straight: u64 = rooks | queens;
    var steps: u64 = sideways(straight) | north(straight) | south(straight) | diagonal(queens);
    if ((steps & ~own) != 0) {
        return 0;
    }
    while (knights != 0) {
        steps |= knight_from[at(lsb(knights))];
        knights &= knights -% 1;
    }
    return if ((steps & ~own) != 0) 0 else steps;
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
fn stillBishops(b: u64, held: u64, enemy_reach: u64) u64 {
    var still: u64 = b & ~enemy_reach;
    var last: u64 = 0;
    while (still != last) {
        var m: u64 = still;
        last = still;
        while (m != 0) {
            const one: u64 = bit(lsb(m));
            m &= m -% 1;
            if ((diagonal(one) & ~(held | last)) != 0) {
                still &= ~one;
            }
        }
    }
    return still;
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
fn boxedLevel(c: *const Census, x: *const Boxes, frozen: u64, out: *Reach) bool {
    const wp: u64 = c.wp;
    const bp: u64 = c.bp;
    const wk: u64 = c.wk;
    const bk: u64 = c.bk;
    const wx: u64 = x.wx;
    const bx: u64 = x.bx;
    const white_frozen: bool = frozen == wk;
    const black_frozen: bool = frozen == bk;
    const near_white: u64 = if (white_frozen) zone(wk) else 0;
    const near_black: u64 = if (black_frozen) zone(bk) else 0;
    var w_cone: u64 = wp;
    var b_cone: u64 = bp;
    var w_fixed: u64 = wp;
    var b_fixed: u64 = bp;
    var w_king: u64 = wk;
    var b_king: u64 = bk;
    var w_bish: u64 = c.wb;
    var b_bish: u64 = c.bb;
    var w_take: u64 = wk;
    var b_take: u64 = bk;
    var changed: bool = true;
    while (changed) {
        const w_boxed: u64 = wx & ~(b_king | b_bish);
        const b_boxed: u64 = bx & ~(w_king | w_bish);
        const walls: u64 = frozen | w_boxed | b_boxed;
        const w_wall: u64 = (wp & ~b_take) | walls;
        const b_wall: u64 = (bp & ~w_take) | walls;
        const wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        const bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        const wc: u64 = fillNorth(w_cone, ~b_wall);
        const bc: u64 = fillSouth(b_cone, ~w_wall);
        const w_still: u64 = stillBishops(c.wb, wf | w_boxed, b_king | b_bish);
        const b_still: u64 = stillBishops(c.bb, bf | b_boxed, w_king | w_bish);
        var w: u64 = w_king;
        var b: u64 = b_king;
        var wb: u64 = w_bish;
        var bb: u64 = b_bish;
        const open: u64 = ~(wf | bf);
        const w_open: u64 = ~(wf | sideways(south(bf)) | near_black | w_boxed | w_still);
        const b_open: u64 = ~(bf | sideways(north(wf)) | near_white | b_boxed | b_still);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        const w_east: u64 = w_open & ~FILE_A;
        const w_west: u64 = w_open & ~FILE_H;
        const b_east: u64 = b_open & ~FILE_A;
        const b_west: u64 = b_open & ~FILE_H;
        var w_seen: u64 = 0;
        var b_seen: u64 = 0;
        while (((w ^ w_seen) | (b ^ b_seen)) != 0) {
            var v: u64 = w | (w << 8) | (w >> 8);
            var u: u64 = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        // and both sides' bishops
        const open_east: u64 = open & ~FILE_A;
        const open_west: u64 = open & ~FILE_H;
        var wb_seen: u64 = 0;
        var bb_seen: u64 = 0;
        while (((wb ^ wb_seen) | (bb ^ bb_seen)) != 0) {
            var v_2: u64 = (wb << 8) | (wb >> 8);
            var u_2: u64 = (bb << 8) | (bb >> 8);
            wb_seen = wb | ((v_2 << 1) & open_east) | ((v_2 >> 1) & open_west);
            bb_seen = bb | ((u_2 << 1) & open_east) | ((u_2 >> 1) & open_west);
            v_2 = (wb_seen << 8) | (wb_seen >> 8);
            u_2 = (bb_seen << 8) | (bb_seen >> 8);
            wb = wb_seen | ((v_2 << 1) & open_east) | ((v_2 >> 1) & open_west);
            bb = bb_seen | ((u_2 << 1) & open_east) | ((u_2 >> 1) & open_west);
        }
        const bt: u64 = takesSouth(b_take | b, b_wall);
        const wt: u64 = takesNorth(w_take | w, w_wall);
        changed = wc != w_cone or bc != b_cone or wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or wb != w_bish or bb != b_bish or bt != b_take or wt != w_take;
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
    const w_last: u64 = wx & ~(b_king | b_bish);
    const b_last: u64 = bx & ~(w_king | w_bish);
    if (pawnsBreak(w_cone, b_cone)) {
        return false;
    }
    if (((north(sideways(w_cone)) & bx) | (south(sideways(b_cone)) & wx)) != 0) {
        return false; // a pawn can take one
    }
    if ((white_frozen and w_king != wk) or (black_frozen and b_king != bk)) {
        return false;
    }
    if (((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0) {
        return false;
    }
    // does every step square stay held?
    const w_held: u64 = w_fixed | w_last | stillBishops(c.wb, w_fixed | w_last, b_king | b_bish) | (if (white_frozen and x.wk_holds) wk else 0);
    const b_held: u64 = b_fixed | b_last | stillBishops(c.bb, b_fixed | b_last, w_king | w_bish) | (if (black_frozen and x.bk_holds) bk else 0);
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
fn rookOrQueenFree(b: []const u64) bool {
    const w: u64 = b[at(WHITE | ROOK)] | b[at(WHITE | QUEEN)];
    const v: u64 = b[at(BLACK | ROOK)] | b[at(BLACK | QUEEN)];
    return ((sideways(w) & ~b[at(WHITE)]) | (sideways(v) & ~b[at(BLACK)])) != 0;
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
fn boxedTest(b: []const u64, side: i32, castling: i32, ask: i32) i32 {
    const wk: u64 = b[at(WHITE | KING)];
    const bk: u64 = b[at(BLACK | KING)];
    const none: u64 = 0;
    var x: Boxes = undefined;
    x.wx = b[at(WHITE | KNIGHT)] | b[at(WHITE | ROOK)] | b[at(WHITE | QUEEN)];
    x.bx = b[at(BLACK | KNIGHT)] | b[at(BLACK | ROOK)] | b[at(BLACK | QUEEN)];
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    x.wk_holds = (castling & 3) == 0 and (b[at(WHITE | ROOK)] & (((wk & bit(6)) >> 1) | ((wk & bit(2)) << 1))) == 0;
    x.bk_holds = (castling & 12) == 0 and (b[at(BLACK | ROOK)] & (((bk & bit(62)) >> 1) | ((bk & bit(58)) << 1))) == 0;
    x.w_steps = boxedSteps(b[at(WHITE | KNIGHT)], b[at(WHITE | ROOK)], b[at(WHITE | QUEEN)], b[at(WHITE)] & ~(if (x.wk_holds) none else wk));
    if (x.wx != 0 and x.w_steps == 0) {
        return 0;
    }
    x.b_steps = boxedSteps(b[at(BLACK | KNIGHT)], b[at(BLACK | ROOK)], b[at(BLACK | QUEEN)], b[at(BLACK)] & ~(if (x.bk_holds) none else bk));
    if (x.bx != 0 and x.b_steps == 0) {
        return 0;
    }
    var c: Census = undefined;
    takeCensus(b, side, &c);
    const held: u64 = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
    var open: i32 = ask;
    var s: Reach = undefined;
    var i: i32 = 0;
    while (i < 3) : (i += 1) {
        if (open == 0) {
            break;
        }
        const frozen: u64 = if (i == 0) 0 else if (i == 1) wk else bk;
        const own: u64 = if (i == 1) x.wx | c.wb else x.bx | c.bb;
        if (frozen != 0 and (king_from[at(lsb(frozen))] & ~(held | own)) != 0) {
            continue;
        }
        if (boxedLevel(&c, &x, frozen, &s)) {
            open = netLeaksTo(&c, &s, open);
        }
    }
    return ask & ~open;
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
fn materStuck(b: []const u64, flagged: i32) bool {
    const mater: i32 = flagged ^ WHITE;
    const white: bool = flagged == WHITE;
    const pawns: u64 = b[at(flagged | PAWN)];
    const king: u64 = b[at(flagged | KING)];
    const enemy_pawns: u64 = b[at(mater | PAWN)];
    const enemy_king: u64 = b[at(mater | KING)];
    const occ: u64 = pawns | king | enemy_pawns | enemy_king;
    const up: u64 = ahead(pawns, white);
    const enemy_up: u64 = ahead(enemy_pawns, !white);
    if ((enemy_up & ~occ) != 0 and (up & ~occ) != 0) {
        return false;
    }
    const hits: u64 = pawnHits(pawns, white);
    const enemy_hits: u64 = pawnHits(enemy_pawns, !white);
    if ((hits & (enemy_pawns | enemy_king)) != 0) {
        return false; // a capture is left
    }
    const one: u64 = up & ~occ;
    const two: u64 = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ;
    const pushes: u64 = one | two;
    const near: u64 = king_from[at(lsb(enemy_king))];
    const steps: u64 = king_from[at(lsb(king))] & ~pawns & ~enemy_hits & ~near;
    const check: bool = (king & enemy_hits) != 0;
    if (check and steps == 0) {
        return false; // mated now
    }
    const stays: bool = pushes != 0 and !check; // a pawn moves instead: the king stays
    if (steps == 0 and !stays) {
        return true; // stalemate now
    }
    var covered: u64 = if (stays) king_from[at(lsb(king))] else ALL; // next to the king wherever it goes
    var m: u64 = steps;
    while (m != 0) {
        covered &= king_from[at(lsb(m))];
        m &= m -% 1;
    }
    if ((enemy_up & ~(pawns | enemy_pawns | enemy_king | (if (steps == 0) king else 0))) != 0) {
        return false; // a pawn may be freed
    }
    if ((enemy_hits & pawns) != 0) {
        return false; // or take one
    }
    const blocked: u64 = pawns & ahead(up & occ, !white); // these pawns keep their attacks
    if ((near & ~(enemy_pawns | pawnHits(blocked, white) | covered)) != 0) {
        return false;
    }
    if ((pushes & (enemy_hits | near)) != 0) {
        return false; // a push opens a capture
    }
    return (two & sideways(enemy_pawns)) == 0; // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
fn forcedStep(b: []const u64, side: i32, after: []u64) bool {
    const them: i32 = side ^ WHITE;
    const white: bool = side == WHITE;
    const king: u64 = b[at(side | KING)];
    const own: u64 = b[at(side | PAWN)];
    const enemies: u64 = b[at(them | PAWN)];
    const checking: u64 = pawnHits(king, white) & enemies;
    const step: u64 = king_from[at(lsb(king))] & ~own & ~pawnHits(enemies, !white) & ~king_from[at(lsb(b[at(them | KING)]))];
    if (step == 0 or several(step) or (pawnHits(checking, !white) & own) != 0) {
        return false;
    }
    var i: i32 = 0;
    while (i < 16) : (i += 1) {
        after[at(i)] = b[at(i)];
    }
    after[at(side | KING)] = step;
    after[at(side)] = (b[at(side)] & ~king) | step;
    after[at(them | PAWN)] = enemies & ~step;
    after[at(them)] = b[at(them)] & ~step;
    return true;
}

// One level: of the sides in open, those it leaves open.
inline fn oneLevel(c: *const Census, gaps: u64, frozen: u64, open: i32) i32 {
    if (gaps != 0) {
        return open & ~pairsLevel(c, gaps, count(gaps), frozen, open);
    }
    var s: Reach = undefined;
    if (!lockLevel(c, frozen, &s)) {
        return open;
    }
    return netLeaksTo(c, &s, open);
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
fn simpleTest(b: []const u64, side: i32, ask: i32) i32 {
    var c: Census = undefined;
    takeCensus(b, side, &c);
    const gaps: u64 = north(c.wp) & south(c.bp) & ~(c.wp | c.bp);
    var open: i32 = oneLevel(&c, gaps, 0, ask);
    if (open != 0) {
        const held: u64 = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
        if ((king_from[at(lsb(c.wk))] & ~held) == 0) {
            open = oneLevel(&c, gaps, c.wk, open);
        }
        if (open != 0 and (king_from[at(lsb(c.bk))] & ~held) == 0) {
            open = oneLevel(&c, gaps, c.bk, open);
        }
        if ((open & askBit(side)) != 0 and (c.wb | c.bb) == 0 and materStuck(b, side)) {
            open &= ~askBit(side);
        }
    }
    return ask & ~open;
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
fn lockBoard(b: []const u64, side: i32, castling: i32, ask: i32) i32 {
    const bishops: u64 = b[at(WHITE | BISHOP)] | b[at(BLACK | BISHOP)];
    const simple: u64 = b[at(WHITE | PAWN)] | b[at(BLACK | PAWN)] | b[at(WHITE | KING)] | b[at(BLACK | KING)] | bishops;
    if ((b[at(WHITE)] | b[at(BLACK)]) != simple) {
        return if (rookOrQueenFree(b)) 0 else boxedTest(b, side, castling, ask);
    }
    if (bishops == 0 and (pawnHits(b[at(side | KING)], side == WHITE) & b[at((side ^ WHITE) | PAWN)]) != 0) {
        var after: [16]u64 = undefined;
        if (forcedStep(b, side, &after)) {
            return simpleTest(&after, side ^ WHITE, ask);
        }
    }
    return simpleTest(b, side, ask);
}

// ==== 6. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
fn canMove(b: []const u64, mover: i32, en_passant: i32) bool {
    const other: i32 = mover ^ WHITE;
    const white: bool = mover == WHITE;
    var pawns: u64 = b[at(mover | PAWN)];
    const king: u64 = b[at(mover | KING)];
    const occ: u64 = b[at(WHITE)] | b[at(BLACK)];
    const k: i32 = lsb(king);
    const steps: u64 = king_from[at(k)] & ~b[at(mover)];
    if (steps != 0 and (steps & ~attacksOf(b, other, occ & ~king)) != 0) {
        return true;
    }
    if (pawns == 0) {
        return false;
    }
    const bishops: u64 = b[at(other | BISHOP)] | b[at(other | QUEEN)];
    const rooks: u64 = b[at(other | ROOK)] | b[at(other | QUEEN)];
    const checking: u64 = (pawnHits(king, white) & b[at(other | PAWN)]) | (knight_from[at(k)] & b[at(other | KNIGHT)]) | slidersOn(k, occ, bishops, rooks);
    if (several(checking)) {
        return false;
    }
    const evade: u64 = if (checking == 0) ALL else squaresBetween(k, lsb(checking)) | checking;
    var pinned: u64 = 0;
    var snipers: u64 = snipersOn(k, bishops, rooks);
    while (snipers != 0) {
        const on_line: u64 = squaresBetween(k, lsb(snipers)) & occ;
        snipers &= snipers -% 1;
        if (on_line != 0 and !several(on_line)) {
            pinned |= on_line & pawns;
        }
    }
    const passant: u64 = if (en_passant < 64) bit(en_passant) else 0;
    while (pawns != 0) {
        const from: i32 = lsb(pawns);
        const pawn: u64 = bit(from);
        const one: u64 = ahead(pawn, white) & ~occ;
        const two: u64 = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ;
        const hits: u64 = pawnHits(pawn, white);
        const line: u64 = if ((pinned & pawn) != 0) lineThrough(k, from) else ALL;
        const capture: u64 = hits & passant & line;
        pawns &= pawns -% 1;
        if (((one | two | (hits & b[at(other)])) & line & evade) != 0) {
            return true;
        }
        // an en passant capture answers the check of the pawn it takes too
        if (capture != 0 and (checking == 0 or ((ahead(capture, !white) & checking) | (evade & capture)) != 0)) {
            return true;
        }
    }
    return false;
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
fn leavesAMove(b: []const u64, side: i32, from: i32, to: i32, kind: i32, now: i32, two: bool, en_passant: bool, quiet: bool) bool {
    const mater: i32 = side ^ WHITE;
    var after: [16]u64 = undefined;
    const t: u64 = bit(to);
    const taken: u64 = if (en_passant) ahead(t, mater == WHITE) else t & b[at(mater)];
    var i: i32 = 0;
    while (i < 16) : (i += 1) {
        after[at(i)] = b[at(i)];
    }
    after[at(side | kind)] ^= bit(from);
    after[at(side)] ^= bit(from) | t;
    after[at(mater | PAWN)] &= ~taken;
    after[at(mater)] &= ~taken;
    after[at(side | now)] |= t;
    if (canMove(&after, mater, if (two) (from + to) >> 1 else 64)) {
        return true;
    }
    return quiet and (attacksOf(&after, side, after[at(WHITE)] | after[at(BLACK)]) & after[at(mater | KING)]) != 0;
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
const PIECE_KINDS = [_]u8{
    KNIGHT, BISHOP, ROOK, QUEEN,
};
fn everyMoveSticks(b: []const u64, side: i32, castling: i32, en_passant: i32, quiet: bool, none_is_right: bool) bool {
    const mater: i32 = side ^ WHITE;
    const white: bool = side == WHITE;
    const enemy_pawns: u64 = b[at(mater | PAWN)];
    const enemy_king: u64 = b[at(mater | KING)];
    const own: u64 = b[at(side)];
    const king: u64 = b[at(side | KING)];
    const occ: u64 = b[at(WHITE)] | b[at(BLACK)];
    if (b[at(mater)] != (enemy_pawns | enemy_king)) {
        return false;
    }
    if ((castling & @as(i32, if (white) 3 else 12)) != 0) {
        return false;
    }
    const enemy_hits: u64 = pawnHits(enemy_pawns, !white);
    if (!quiet and (several(ahead(enemy_pawns, !white) & ~occ) or several(enemy_hits & own))) {
        return false;
    }
    const checking: u64 = pawnHits(king, white) & enemy_pawns;
    const check: bool = checking != 0;
    const twice: bool = several(checking);
    var any: bool = false;
    if (twice and !quiet) {
        return false;
    }
    // in check: the king's steps, and taking the checking pawn
    const allowed: u64 = if (!check) ALL else if (twice) 0 else checking;
    const k: i32 = lsb(king);
    var targets: u64 = king_from[at(k)] & ~own & ~enemy_hits & ~king_from[at(lsb(enemy_king))];
    while (targets != 0) {
        any = true;
        if (leavesAMove(b, side, k, lsb(targets), KING, KING, false, false, quiet)) {
            return false;
        }
        targets &= targets -% 1;
    }
    var i: i32 = 0;
    while (i < 4) : (i += 1) {
        const kind: i32 = @as(i32, PIECE_KINDS[at(i)]);
        var pieces: u64 = b[at(side | kind)];
        while (pieces != 0) {
            const from: i32 = lsb(pieces);
            pieces &= pieces -% 1;
            targets = 0;
            if (kind == KNIGHT) {
                targets = knight_from[at(from)];
            }
            if (kind == BISHOP or kind == QUEEN) {
                targets |= bishopFrom(from, occ);
            }
            if (kind == ROOK or kind == QUEEN) {
                targets |= rookFrom(from, occ);
            }
            targets &= ~own & allowed;
            while (targets != 0) {
                any = true;
                if (leavesAMove(b, side, from, lsb(targets), kind, kind, false, false, quiet)) {
                    return false;
                }
                targets &= targets -% 1;
            }
        }
    }
    var passant: u64 = if (en_passant == NO_SQUARE) 0 else bit(en_passant);
    var pawns: u64 = b[at(side | PAWN)];
    if (check and (twice or (ahead(passant, !white) & checking) == 0)) {
        passant = 0;
    }
    while (pawns != 0) {
        const from_2: i32 = lsb(pawns);
        const hits: u64 = pawnHits(bit(from_2), white);
        const one: u64 = if (check) 0 else ahead(bit(from_2), white) & ~occ;
        const two: u64 = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ;
        pawns &= pawns -% 1;
        targets = one | two | (hits & b[at(mater)] & allowed) | (hits & passant);
        while (targets != 0) {
            const to: i32 = lsb(targets);
            any = true;
            targets &= targets -% 1;
            if (to < 8 or to > 55) {
                var i_2: i32 = 0;
                while (i_2 < 4) : (i_2 += 1) {
                    if (leavesAMove(b, side, from_2, to, PAWN, @as(i32, PIECE_KINDS[at(i_2)]), false, false, quiet)) {
                        return false;
                    }
                }
            } else if (leavesAMove(b, side, from_2, to, PAWN, PAWN, (two & bit(to)) != 0, (hits & passant & bit(to)) != 0, quiet)) {
                return false;
            }
        }
    }
    return any or (if (quiet) none_is_right else !check);
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
fn onlyMove(b: []const u64, side: i32) i32 {
    const other: i32 = side ^ WHITE;
    var move: i32 = -1;
    const white: bool = side == WHITE;
    var pawns: u64 = b[at(side | PAWN)];
    const king: u64 = b[at(side | KING)];
    const occ: u64 = b[at(WHITE)] | b[at(BLACK)];
    const k: i32 = lsb(king);
    var steps: u64 = king_from[at(k)] & ~b[at(side)];
    if (steps != 0) {
        steps &= ~attacksOf(b, other, occ & ~king);
    }
    if (several(steps)) {
        return -1;
    }
    if (steps != 0) {
        move = k | (lsb(steps) << 6);
    }
    const bishops: u64 = b[at(other | BISHOP)] | b[at(other | QUEEN)];
    const rooks: u64 = b[at(other | ROOK)] | b[at(other | QUEEN)];
    const checking: u64 = (pawnHits(king, white) & b[at(other | PAWN)]) | (knight_from[at(k)] & b[at(other | KNIGHT)]) | slidersOn(k, occ, bishops, rooks);
    if (several(checking)) {
        return move;
    }
    const evade: u64 = if (checking == 0) ALL else squaresBetween(k, lsb(checking)) | checking;
    var pinned: u64 = 0;
    var snipers: u64 = snipersOn(k, bishops, rooks);
    while (snipers != 0) {
        const on_line: u64 = squaresBetween(k, lsb(snipers)) & occ;
        snipers &= snipers -% 1;
        if (on_line != 0 and !several(on_line)) {
            pinned |= on_line & pawns;
        }
    }
    while (pawns != 0) {
        const from: i32 = lsb(pawns);
        const pawn: u64 = bit(from);
        const one: u64 = ahead(pawn, white) & ~occ;
        const two: u64 = ahead(one & (if (white) RANK_3 else RANK_6), white) & ~occ;
        var targets: u64 = (one | two | (pawnHits(pawn, white) & b[at(other)])) & evade;
        pawns &= pawns -% 1;
        if ((pinned & pawn) != 0) {
            targets &= lineThrough(k, from);
        }
        if (targets == 0) {
            continue;
        }
        if (move >= 0 or several(targets) or (targets & (RANK_1 | RANK_8)) != 0) {
            return -1; // a promotion is four moves
        }
        move = from | (lsb(targets) << 6);
    }
    return move;
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
fn stalematedOn(b: []const u64, side: i32, castling: i32, flagged: i32) bool {
    const mater: i32 = flagged ^ WHITE;
    if (b[at(flagged)] != (b[at(flagged | PAWN)] | b[at(flagged | KING)])) {
        return false;
    }
    if ((b[at(mater | KNIGHT)] | b[at(mater | ROOK)] | b[at(mater | QUEEN)]) != 0) {
        return false;
    }
    if (side == mater) {
        return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false);
    }
    const move: i32 = onlyMove(b, flagged);
    if (move < 0) {
        return false;
    }
    const from: i32 = move & 63;
    const to: i32 = move >> 6;
    const f: u64 = bit(from);
    const t: u64 = bit(to);
    var after: [16]u64 = undefined;
    var i: i32 = 0;
    while (i < 16) : (i += 1) {
        after[at(i)] = b[at(i)];
    }
    after[at(mater | PAWN)] &= ~t;
    after[at(mater | BISHOP)] &= ~t;
    after[at(mater)] &= ~t;
    after[at(flagged | (if ((b[at(flagged | KING)] & f) != 0) KING else PAWN))] ^= f | t;
    after[at(flagged)] ^= f | t;
    const two: bool = (b[at(flagged | PAWN)] & f) != 0 and (to == from + 16 or from == to + 16);
    return everyMoveSticks(&after, mater, castling, if (two) (from + to) >> 1 else NO_SQUARE, true, true);
}

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
fn kingsStand(p: Pieces) bool {
    if (p.white_king == 0 or p.black_king == 0 or several(p.white_king) or several(p.black_king)) {
        return false;
    }
    return (zone(p.white_king) & p.black_king) == 0;
}

// The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
fn writeBoards(p: Pieces, b: []u64) void {
    b[at(WHITE | PAWN)] = p.white_pawns;
    b[at(BLACK | PAWN)] = p.black_pawns;
    b[at(WHITE | KING)] = p.white_king;
    b[at(BLACK | KING)] = p.black_king;
    b[at(WHITE | BISHOP)] = p.white_bishops;
    b[at(BLACK | BISHOP)] = p.black_bishops;
    b[at(WHITE | KNIGHT)] = p.white_knights;
    b[at(BLACK | KNIGHT)] = p.black_knights;
    b[at(WHITE | ROOK)] = p.white_rooks;
    b[at(BLACK | ROOK)] = p.black_rooks;
    b[at(WHITE | QUEEN)] = p.white_queens;
    b[at(BLACK | QUEEN)] = p.black_queens;
    b[at(WHITE)] = p.white_pawns | p.white_king | p.white_bishops | p.white_knights | p.white_rooks | p.white_queens;
    b[at(BLACK)] = p.black_pawns | p.black_king | p.black_bishops | p.black_knights | p.black_rooks | p.black_queens;
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
fn provenSides(p: Pieces, ask: i32, locks: bool, stalemates: bool) i32 {
    if (p.en_passant or !kingsStand(p)) {
        return 0;
    }
    var b: [16]u64 = undefined;
    writeBoards(p, &b);
    const side: i32 = if (p.white_to_move) WHITE else BLACK;
    const castling: i32 = @as(i32, if (p.white_castles) 3 else 0) | @as(i32, if (p.black_castles) 12 else 0);
    var proven: i32 = if (locks) lockBoard(&b, side, castling, ask) else 0;
    if (stalemates) {
        if ((ask & ~proven & ASK_WHITE) != 0 and stalematedOn(&b, side, castling, WHITE)) {
            proven |= ASK_WHITE;
        }
        if ((ask & ~proven & ASK_BLACK) != 0 and stalematedOn(&b, side, castling, BLACK)) {
            proven |= ASK_BLACK;
        }
    }
    return proven;
}

// Can White (white = true) or Black never be mated, by the lock detector?
pub fn cannotBeMated(p: Pieces, white: bool) bool {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, true, true) != 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
pub fn neverMated(p: Pieces) i32 {
    return provenSides(p, ASK_BOTH, true, true);
}

// Its two halves, for a program that asks them at different times: the lock, and the last rule, the
// stalemated flagged side.
pub fn locked(p: Pieces, white: bool) bool {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, true, false) != 0;
}

pub fn stalematedFlagged(p: Pieces, white: bool) bool {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK, false, true) != 0;
}

// ==== 8. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
fn nextField(text: []const u8, n: i32, i_in: i32) i32 {
    var i = i_in;
    while (i < n and @as(i32, text[at(i)]) != ' ') {
        i += 1;
    }
    while (i < n and @as(i32, text[at(i)]) == ' ') {
        i += 1;
    }
    return i;
}

// A letter of the castling field: does it name a right whose king and rook stand in place?
fn rightStands(p: Pieces, c: i32, white: bool) bool {
    const king: u64 = if (white) p.white_king & RANK_1 else p.black_king & RANK_8;
    var rooks: u64 = if (white) p.white_rooks & RANK_1 else p.black_rooks & RANK_8;
    if (king == 0) {
        return false;
    }
    const up: i32 = if (white) c else c - 32;
    const king_file: i32 = lsb(king) & 7;
    while (rooks != 0) {
        const file: i32 = lsb(rooks) & 7;
        rooks &= rooks -% 1;
        if (up == 'K' and file > king_file) {
            return true;
        }
        if (up == 'Q' and file < king_file) {
            return true;
        }
        if (up != 'K' and up != 'Q' and file == up - 'A' and file != king_file) {
            return true;
        }
    }
    return false;
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
const FEN_MAN = [_]u8{
    11,  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11,  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108,
    124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4,  11, 11, 11, 11, 11, 11, 11, 11, 2,  11, 11, 6,  11, 0,  10, 8,  11,
    11,  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5,  11, 11, 11, 11, 11, 11, 11, 11, 3,  11, 11, 7,  11,
    1,   11, 9,  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
};

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
fn readBoard(p: *Pieces, text: []const u8, n: i32) i32 {
    var sets: [13]u64 = undefined;
    var i: i32 = 0;
    var sq: i32 = 56;
    var end: i32 = 64;
    var k: i32 = 0;
    while (k < 13) : (k += 1) {
        sets[at(k)] = 0;
    }
    while (i < n and @as(i32, text[at(i)]) != ' ') {
        const c: i32 = @as(i32, text[at(i)]);
        i += 1;
        if (c == '/') {
            end -= 8;
            sq = end - 8;
            if (end == 0) {
                break;
            }
            continue;
        }
        const man: i32 = if (c < 128) @as(i32, FEN_MAN[at(c)]) else 11;
        if (sq < end) {
            sets[at(man & 15)] |= bit(sq);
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
    return nextField(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
fn readFields(p: *Pieces, text: []const u8, n: i32, from: i32) void {
    const white: bool = from >= n or @as(i32, text[at(from)]) != 'b';
    var i: i32 = nextField(text, n, from);
    p.white_to_move = white;
    while (i < n and @as(i32, text[at(i)]) != ' ') {
        const c: i32 = @as(i32, text[at(i)]);
        i += 1;
        if (c >= 'A' and c <= 'Z' and rightStands(p.*, c, true)) {
            p.white_castles = true;
        }
        if (c >= 'a' and c <= 'z' and rightStands(p.*, c, false)) {
            p.black_castles = true;
        }
    }
    i = nextField(text, n, i);
    if (i + 1 >= n) {
        return;
    }
    const target_file: i32 = @as(i32, text[at(i)]) - 'a';
    const target_rank: i32 = @as(i32, text[at(i + 1)]) - '1';
    if (target_file < 0 or target_file > 7 or target_rank < 0 or target_rank > 7) {
        return;
    }
    const target: u64 = bit(8 * target_rank + target_file);
    p.en_passant = (if (white) sideways(south(target)) & p.white_pawns else sideways(north(target)) & p.black_pawns) != 0;
}

fn readPieces(p: *Pieces, text: []const u8, n: i32) void {
    const from: i32 = readBoard(p, text, n);
    readFields(p, text, n, from);
}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
pub fn fromFen(fen: []const u8) Pieces {
    var p: Pieces = .{};
    readPieces(&p, fen, @intCast(@min(fen.len, 1000)));
    return p;
}
