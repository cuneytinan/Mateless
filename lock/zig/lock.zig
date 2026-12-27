//! Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
//! and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0
//! = a1, bit 1 = b1, ..., bit 63 = h8.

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
    others: u64 = 0, // knights, rooks and queens of both sides
    en_passant: bool = false, // the side to move can capture en passant
};

// ==== 2. Bitboards ====

const ALL: u64 = 0xFFFFFFFFFFFFFFFF;
const FILE_A: u64 = 0x0101010101010101;
const FILE_H: u64 = 0x8080808080808080;
const RANK_1: u64 = 0xFF;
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

// ==== 3. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE: i32 = 1;
const ASK_BLACK: i32 = 2;
const ASK_BOTH: i32 = 3;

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

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
fn lockLevel(c: *const Census, out: *Reach) bool {
    const wp: u64 = c.wp;
    const bp: u64 = c.bp;
    if (pawnsBreak(fillNorth(wp, ~(bp & ~c.wk)), fillSouth(bp, ~(wp & ~c.bk)))) {
        return false;
    }
    var w_fixed: u64 = wp;
    var b_fixed: u64 = bp;
    var w_king: u64 = c.wk;
    var b_king: u64 = c.bk;
    var w_take: u64 = c.wk;
    var b_take: u64 = c.bk;
    var w_wall: u64 = ALL;
    var b_wall: u64 = ALL;
    var changed: bool = true;
    while (changed) {
        const w_wall_before: u64 = w_wall;
        const b_wall_before: u64 = b_wall;
        w_wall = wp & ~b_take;
        b_wall = bp & ~w_take;
        const wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        const bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        if (w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed) {
            break;
        }
        var w: u64 = w_king;
        var b: u64 = b_king;
        const w_open: u64 = ~(wf | sideways(south(bf)));
        const b_open: u64 = ~(bf | sideways(north(wf)));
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

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
fn lockCensus(c: *const Census, ask: i32) i32 {
    if ((c.w_twin | c.b_twin) != 0) {
        return 0;
    }
    var s: Reach = undefined;
    if (!lockLevel(c, &s)) {
        return 0;
    }
    return ask & ~netLeaksTo(c, &s, ask);
}

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
fn kingsStand(p: Pieces) bool {
    if (p.white_king == 0 or p.black_king == 0 or several(p.white_king) or several(p.black_king)) {
        return false;
    }
    return (zone(p.white_king) & p.black_king) == 0;
}

// Of the sides in ask, those the lock proves.
fn provenSides(p: Pieces, ask: i32) i32 {
    if (p.others != 0 or p.en_passant or !kingsStand(p)) {
        return 0;
    }
    var c: Census = undefined;
    c.wp = p.white_pawns;
    c.bp = p.black_pawns;
    c.wk = p.white_king;
    c.bk = p.black_king;
    c.wb = p.white_bishops;
    c.bb = p.black_bishops;
    c.w_twin = twinSquares(c.wb);
    c.b_twin = twinSquares(c.bb);
    return lockCensus(&c, ask);
}

// Can White (white = true) or Black never be mated, by the lock detector?
pub fn cannotBeMated(p: Pieces, white: bool) bool {
    return provenSides(p, if (white) ASK_WHITE else ASK_BLACK) != 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
pub fn neverMated(p: Pieces) i32 {
    return provenSides(p, ASK_BOTH);
}

// ==== 5. A FEN's pieces ====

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
    p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
    return nextField(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
fn readFields(p: *Pieces, text: []const u8, n: i32, from: i32) void {
    const white: bool = from >= n or @as(i32, text[at(from)]) != 'b';
    var i: i32 = nextField(text, n, from);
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
