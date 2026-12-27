//! Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
//! Bitboards, magic bitboards, moves made and taken back in place. A u64 is a set of squares, bit 0 = a1.
const std = @import("std");

/// Where the searches' memory comes from; set another one before the first call if you like.
pub var allocator: std.mem.Allocator = std.heap.smp_allocator;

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
inline fn by5(i: i32) u5 {
    return @intCast(i);
}
inline fn low(w: u64) i32 {
    return @intCast(w);
}
inline fn wide(i: i32) u64 {
    return @intCast(i);
}
fn allocate(comptime T: type, n: i32) []T {
    const a = allocator.alloc(T, at(n)) catch @panic("out of memory");
    @memset(a, 0);
    return a;
}
fn enlarge(comptime T: type, a: []T, n: i32) []T {
    const b = allocate(T, n);
    @memcpy(b[0..a.len], a);
    allocator.free(a);
    return b;
}

// ==== 1. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
pub const BLACK: i32 = 0;
pub const WHITE: i32 = 8;
pub const PAWN: i32 = 1;
pub const KING: i32 = 2;
pub const QUEEN: i32 = 3;
pub const KNIGHT: i32 = 4;
pub const ROOK: i32 = 5;
pub const BISHOP: i32 = 6;
pub const NO_SQUARE: i32 = -1;
pub const MAX_MOVES: i32 = 256;

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
pub const FLAG_CASTLE: i32 = 1;
pub const FLAG_EN_PASSANT: i32 = 2;
pub const FLAG_DOUBLE: i32 = 4;
pub const FLAG_PROMOTION: i32 = 8;
const PROMOTIONS = [_]u8{
    QUEEN, ROOK, BISHOP, KNIGHT,
};

// ==== 2. Bitboards ====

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

// The tables, filled once by buildTables.
var knight_from: [64]u64 = @splat(0);
var king_from: [64]u64 = @splat(0);
var white_pawn_from: [64]u64 = @splat(0);
var black_pawn_from: [64]u64 = @splat(0);
var between: [4096]u64 = @splat(0); // [a << 6 | b]: the squares strictly between a and b on one line
var line_of: [4096]u64 = @splat(0); // the whole line through a and b
var rook_mask: [64]u64 = @splat(0);
var bishop_mask: [64]u64 = @splat(0);
var rook_shift: [64]i32 = @splat(0);
var bishop_shift: [64]i32 = @splat(0);
var rook_at: [64]i32 = @splat(0);
var bishop_at: [64]i32 = @splat(0);
var slider_from: [107648]u64 = @splat(0); // the magic bitboards' attack sets, rooks and bishops
var rook_open: [64]u64 = @splat(0); // on an empty board
var bishop_open: [64]u64 = @splat(0);
var bits_in: [512]u8 = @splat(0); // how many bits a number below 512 has
var tables_built: bool = false;

// Magic numbers, found once by random search; building the tables checks every one of them.
const ROOK_MAGIC = [_]u64{
    0x1080004008801020, 0x0840092002C03000, 0x1900200010400900, 0x0880100008000480, 0x4200100420080200,
    0x8100020100080400, 0x0200040110886200, 0x0200008040220411, 0x0404800084400220, 0x0000401000402000,
    0x0086001081220440, 0x0408800800100280, 0x000A001201040820, 0x8848800200840080, 0x4001000100040200,
    0x0442000102105084, 0x9080010020804100, 0x0040404000201009, 0x0000808010002009, 0x2200090021D00100,
    0x0008008008040080, 0x0004004002010040, 0x0011040008015042, 0x00000A0001768104, 0x0000800080204009,
    0x2010004140002001, 0x9800200280100080, 0x1000100080080080, 0x0442000A00049020, 0x2100040080020080,
    0x0800120400900148, 0x0010040A00128541, 0x2800804000800030, 0x1010002000400041, 0x4000200011004100,
    0x0610008410800800, 0x0400802402800800, 0xC100020080800400, 0x0002000802000401, 0x0182085882000401,
    0x0220204000808000, 0x2860100040024022, 0x0001002004110040, 0x99101042000A0020, 0x0004080004008080,
    0x0010040002008080, 0x2012004881020004, 0x8300842444820011, 0x0088403882010200, 0x0820400080210100,
    0x0110910040A00300, 0x0801100280080480, 0x0242009008200600, 0x1002000489500200, 0x0040800200010080,
    0x0091800041000080, 0x0000209300488001, 0x04C1002414824001, 0x020020000B001041, 0x7000100004200901,
    0x8002002004100802, 0x30010002084C0007, 0x0888221800813004, 0x4000002840840112,
};
const BISHOP_MAGIC = [_]u64{
    0xA010041108003100, 0x006082020A002900, 0x6810010619200000, 0x08281A0520000408, 0x0001104001000400,
    0x0018901008048400, 0x00040A0210245280, 0x000200210808A402, 0x9140048410821200, 0x0800091010820041,
    0x20504804832202C0, 0x0100091401081000, 0x8021011140000012, 0x0810020804450400, 0x208B0542109008A2,
    0x0080084A08040204, 0x0040E2A80811244C, 0x2505022008008108, 0x0430220100420040, 0x010A040420220040,
    0x1105000290400000, 0x0093001200822120, 0x4000A62048043004, 0x280120048A015004, 0x006090002A020814,
    0x44042000240800D0, 0x01102800040A4400, 0x1004080080220040, 0x0001001011004024, 0x0010044000805040,
    0x0914041200820100, 0x0004821012821480, 0x0024040500C05021, 0x0088611002080200, 0x0116080A00040020,
    0x4000020080080080, 0x2450450140840040, 0x0000880201484100, 0x0222020404020092, 0x8081110600002E00,
    0x2842101105000801, 0x1100809008001025, 0x00020202221C0400, 0x0422014022009020, 0x0210046102100C00,
    0xC004008082029102, 0x00AA461801101200, 0x0404080080201108, 0x020542108C205002, 0x0410544804100100,
    0x0040910841100000, 0x0400200042021100, 0x00004204850400C0, 0x0200100410A42102, 0x1040020801210102,
    0x0805040410420000, 0x2884804130100200, 0x800C262201242000, 0x1058000194108800, 0x0014221054420204,
    0x0104000012A02200, 0x0200881003300100, 0x0140400202840100, 0x0402020801010201,
};
inline fn rookFrom(sq: i32, occ: u64) u64 {
    return slider_from[at(rook_at[at(sq)] + low(((occ & rook_mask[at(sq)]) *% ROOK_MAGIC[at(sq)]) >> by(rook_shift[at(sq)])))];
}

inline fn bishopFrom(sq: i32, occ: u64) u64 {
    return slider_from[at(bishop_at[at(sq)] + low(((occ & bishop_mask[at(sq)]) *% BISHOP_MAGIC[at(sq)]) >> by(bishop_shift[at(sq)])))];
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
inline fn slidersOn(sq: i32, occ: u64, bishops: u64, rooks: u64) u64 {
    return (bishopFrom(sq, occ) & bishops) | (rookFrom(sq, occ) & rooks);
}

inline fn snipersOn(sq: i32, bishops: u64, rooks: u64) u64 {
    return (bishop_open[at(sq)] & bishops) | (rook_open[at(sq)] & rooks);
}

inline fn squaresBetween(a: i32, b: i32) u64 {
    return between[at((a << 6) | b)];
}

inline fn lineThrough(a: i32, b: i32) u64 {
    return line_of[at((a << 6) | b)];
}

fn onBoard(file: i32, rank: i32) bool {
    return file >= 0 and file < 8 and rank >= 0 and rank < 8;
}

// The squares from sq on in one direction, up to and with the first one of occ.
fn ray(sq: i32, df: i32, dr: i32, occ: u64) u64 {
    var w: u64 = 0;
    var f: i32 = (sq & 7) + df;
    var r: i32 = (sq >> 3) + dr;
    while (onBoard(f, r)) {
        const b: u64 = bit(8 * r + f);
        w |= b;
        if ((occ & b) != 0) {
            break;
        }
        f += df;
        r += dr;
    }
    return w;
}

fn rookRays(sq: i32, occ: u64) u64 {
    return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ);
}

fn bishopRays(sq: i32, occ: u64) u64 {
    return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ);
}

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.
fn fillMagic(sq: i32, rook: bool, at_2: i32) i32 {
    const file_ends: u64 = RANK_1 | RANK_8;
    const rank_ends: u64 = FILE_A | FILE_H;
    const edges: u64 = (file_ends & ~(RANK_1 << by(sq & 56))) | (rank_ends & ~(FILE_A << by(sq & 7)));
    const mask: u64 = (if (rook) rookRays(sq, 0) else bishopRays(sq, 0)) & ~edges;
    const magic: u64 = if (rook) ROOK_MAGIC[at(sq)] else BISHOP_MAGIC[at(sq)];
    var occ: u64 = 0;
    const bits_2: i32 = count(mask);
    const size: i32 = @as(i32, 1) << by5(bits_2);
    var i: i32 = 0;
    while (i < size) : (i += 1) {
        const set: u64 = if (rook) rookRays(sq, occ) else bishopRays(sq, occ);
        const slot: i32 = at_2 + low((occ *% magic) >> by(64 - bits_2));
        if (slider_from[at(slot)] != 0 and slider_from[at(slot)] != set) {
            @panic("a magic number is wrong");
        }
        slider_from[at(slot)] = set;
        occ = (occ -% mask) & mask;
    }
    if (rook) {
        rook_mask[at(sq)] = mask;
        rook_shift[at(sq)] = 64 - bits_2;
        rook_at[at(sq)] = at_2;
    } else {
        bishop_mask[at(sq)] = mask;
        bishop_shift[at(sq)] = 64 - bits_2;
        bishop_at[at(sq)] = at_2;
    }
    return at_2 + size;
}

fn buildTables() void {
    if (tables_built) {
        return;
    }
    var at_2: i32 = 0;
    var i: i32 = 1;
    while (i < 512) : (i += 1) {
        bits_in[at(i)] = @intCast(@as(i32, bits_in[at(i >> 1)]) + (i & 1));
    }
    var sq: i32 = 0;
    while (sq < 64) : (sq += 1) {
        const b: u64 = bit(sq);
        const one: u64 = sideways(b);
        const two: u64 = sideways2(b);
        knight_from[at(sq)] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
        king_from[at(sq)] = zone(b) & ~b;
        white_pawn_from[at(sq)] = sideways(b << 8);
        black_pawn_from[at(sq)] = sideways(b >> 8);
    }
    var sq_2: i32 = 0;
    while (sq_2 < 64) : (sq_2 += 1) {
        at_2 = fillMagic(sq_2, true, at_2);
    }
    var sq_3: i32 = 0;
    while (sq_3 < 64) : (sq_3 += 1) {
        at_2 = fillMagic(sq_3, false, at_2);
    }
    var sq_4: i32 = 0;
    while (sq_4 < 64) : (sq_4 += 1) {
        rook_open[at(sq_4)] = rookFrom(sq_4, 0);
        bishop_open[at(sq_4)] = bishopFrom(sq_4, 0);
    }
    var a: i32 = 0;
    while (a < 64) : (a += 1) {
        var b_2: i32 = 0;
        while (b_2 < 64) : (b_2 += 1) {
            const ab: u64 = bit(a) | bit(b_2);
            if ((rook_open[at(a)] & bit(b_2)) != 0) {
                between[at((a << 6) | b_2)] = rookFrom(a, ab) & rookFrom(b_2, ab);
                line_of[at((a << 6) | b_2)] = (rook_open[at(a)] & rook_open[at(b_2)]) | ab;
            }
            if ((bishop_open[at(a)] & bit(b_2)) != 0) {
                between[at((a << 6) | b_2)] = bishopFrom(a, ab) & bishopFrom(b_2, ab);
                line_of[at((a << 6) | b_2)] = (bishop_open[at(a)] & bishop_open[at(b_2)]) | ab;
            }
        }
    }
    tables_built = true;
}

// ==== 3. The position ====

pub const Position = struct {
    bb: [16]u64 = @splat(0), // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    side: i32 = 0, // the side to move
    en_passant: i32 = 0, // the en passant square, only while a legal capture onto it exists
    halfmove: i32 = 0, // plies since the last capture or pawn move
    castling: i32 = 0, // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    board: [64]u8 = @splat(0), // the man on each square
    rights_at: [64]u8 = @splat(0), // the rights lost when a man leaves or lands on a square
    castling_rook: [4]u8 = @splat(0), // the square of each right's rook
};

inline fn men(p: *const Position, man: i32) u64 {
    return p.bb[at(man)];
}

inline fn occupied(p: *const Position) u64 {
    return p.bb[at(WHITE)] | p.bb[at(BLACK)];
}

inline fn kingSquare(p: *const Position, colour: i32) i32 {
    return lsb(p.bb[at(colour | KING)]);
}

fn copyPosition(to: *Position, from: *const Position) void {
    to.side = from.side;
    to.en_passant = from.en_passant;
    to.halfmove = from.halfmove;
    to.castling = from.castling;
    var i: i32 = 0;
    while (i < 16) : (i += 1) {
        to.bb[at(i)] = from.bb[at(i)];
    }
    var i_2: i32 = 0;
    while (i_2 < 64) : (i_2 += 1) {
        to.board[at(i_2)] = from.board[at(i_2)];
    }
    var i_3: i32 = 0;
    while (i_3 < 64) : (i_3 += 1) {
        to.rights_at[at(i_3)] = from.rights_at[at(i_3)];
    }
    var i_4: i32 = 0;
    while (i_4 < 4) : (i_4 += 1) {
        to.castling_rook[at(i_4)] = from.castling_rook[at(i_4)];
    }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
fn attackedBy(p: *const Position, sq: i32, by_2: i32, occ: u64) bool {
    const pawn: u64 = if (by_2 == WHITE) black_pawn_from[at(sq)] else white_pawn_from[at(sq)];
    if ((pawn & men(p, by_2 | PAWN)) != 0) {
        return true;
    }
    if ((knight_from[at(sq)] & men(p, by_2 | KNIGHT)) != 0) {
        return true;
    }
    if ((king_from[at(sq)] & men(p, by_2 | KING)) != 0) {
        return true;
    }
    const queens: u64 = men(p, by_2 | QUEEN);
    const rooks: u64 = men(p, by_2 | ROOK) | queens;
    const bishops: u64 = men(p, by_2 | BISHOP) | queens;
    if ((rook_open[at(sq)] & rooks) != 0 and (rookFrom(sq, occ) & rooks) != 0) {
        return true;
    }
    return (bishop_open[at(sq)] & bishops) != 0 and (bishopFrom(sq, occ) & bishops) != 0;
}

// Is the side to move in check?
fn inCheck(p: *const Position) bool {
    return attackedBy(p, kingSquare(p, p.side), p.side ^ WHITE, occupied(p));
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
fn attacksOf(bb: []const u64, by_2: i32, occ: u64) u64 {
    var a: u64 = pawnHits(bb[at(by_2 | PAWN)], by_2 == WHITE) | king_from[at(lsb(bb[at(by_2 | KING)]))];
    const n: u64 = bb[at(by_2 | KNIGHT)];
    if (n != 0) {
        const one: u64 = sideways(n);
        const two: u64 = sideways2(n);
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
    }
    var r: u64 = bb[at(by_2 | ROOK)] | bb[at(by_2 | QUEEN)];
    while (r != 0) {
        a |= rookFrom(lsb(r), occ);
        r &= r -% 1;
    }
    var b: u64 = bb[at(by_2 | BISHOP)] | bb[at(by_2 | QUEEN)];
    while (b != 0) {
        a |= bishopFrom(lsb(b), occ);
        b &= b -% 1;
    }
    return a;
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
fn enPassantLegal(p: *const Position, from: i32, to: i32) bool {
    const us: i32 = p.side;
    const them: i32 = us ^ WHITE;
    const king: i32 = kingSquare(p, us);
    const captured: u64 = bit(to ^ 8);
    const occ: u64 = (occupied(p) & ~bit(from) & ~captured) | bit(to);
    const pawn: u64 = if (us == WHITE) white_pawn_from[at(king)] else black_pawn_from[at(king)];
    if ((pawn & men(p, them | PAWN) & ~captured) != 0) {
        return false;
    }
    if ((knight_from[at(king)] & men(p, them | KNIGHT)) != 0) {
        return false;
    }
    const queens: u64 = men(p, them | QUEEN);
    if ((rookFrom(king, occ) & (men(p, them | ROOK) | queens)) != 0) {
        return false;
    }
    return (bishopFrom(king, occ) & (men(p, them | BISHOP) | queens)) == 0;
}

// Can a pawn of the side to move legally capture onto sq en passant?
fn canCaptureEnPassant(p: *const Position, sq: i32) bool {
    var w: u64 = (if (p.side == WHITE) black_pawn_from[at(sq)] else white_pawn_from[at(sq)]) & men(p, p.side | PAWN);
    while (w != 0) {
        if (enPassantLegal(p, lsb(w), sq)) {
            return true;
        }
        w &= w -% 1;
    }
    return false;
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
pub const Context = struct {
    king: i32,
    checks: i32,
    evade: u64,
    pinned: u64,
};

inline fn look(p: *const Position, c: *Context) void {
    const us: i32 = p.side;
    const them: i32 = us ^ WHITE;
    const king: i32 = kingSquare(p, us);
    const occ: u64 = occupied(p);
    const queens: u64 = men(p, them | QUEEN);
    const rooks: u64 = men(p, them | ROOK) | queens;
    const bishops: u64 = men(p, them | BISHOP) | queens;
    const pawn: u64 = if (us == WHITE) white_pawn_from[at(king)] else black_pawn_from[at(king)];
    var check: u64 = (knight_from[at(king)] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN));
    var pinned: u64 = 0;
    var snipers: u64 = (rook_open[at(king)] & rooks) | (bishop_open[at(king)] & bishops);
    while (snipers != 0) { // sliders on a line with the king: a check, or a pin when one man stands between
        const s: i32 = lsb(snipers);
        const on_line: u64 = between[at((king << 6) | s)] & occ;
        snipers &= snipers -% 1;
        if (on_line == 0) {
            check |= bit(s);
        } else if (!several(on_line)) {
            pinned |= on_line & men(p, us);
        }
    }
    c.king = king;
    c.pinned = pinned;
    c.checks = if (check == 0) 0 else @as(i32, if (several(check)) 2 else 1);
    c.evade = if (check == 0) ALL else if (several(check)) 0 else between[at((king << 6) | lsb(check))] | check;
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
fn castlingOpen(occ: u64, king: i32, rook: i32) bool {
    const rank: i32 = king & 56;
    const king_to: i32 = rank | @as(i32, if (rook > king) 6 else 2);
    const rook_to: i32 = rank | @as(i32, if (rook > king) 5 else 3);
    const way: u64 = between[at((king << 6) | king_to)] | between[at((rook << 6) | rook_to)] | bit(king_to) | bit(rook_to);
    return (way & occ & ~bit(king) & ~bit(rook)) == 0;
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
fn castlingSafe(p: *const Position, king: i32, rook: i32, attacks: u64) bool {
    const them: i32 = p.side ^ WHITE;
    const rank: i32 = king & 56;
    const king_to: i32 = rank | @as(i32, if (rook > king) 6 else 2);
    const rook_to: i32 = rank | @as(i32, if (rook > king) 5 else 3);
    if (((between[at((king << 6) | king_to)] | bit(king_to)) & attacks) != 0) {
        return false;
    }
    // the rook may have stood in a rook's way
    const after: u64 = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(king_to) | bit(rook_to);
    return (rookFrom(king_to, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0;
}

// The legal targets of the king of the side to move: its steps and its castlings.
fn kingTargets(p: *const Position, c: *const Context) u64 {
    const us: i32 = p.side;
    const king: i32 = c.king;
    const occ: u64 = occupied(p);
    var targets: u64 = king_from[at(king)] & ~men(p, us);
    var castles: u64 = 0;
    if (p.castling != 0 and c.checks == 0) {
        const first: i32 = @as(i32, if (us == WHITE) 0 else 2);
        var i: i32 = first;
        while (i < first + 2) : (i += 1) {
            if (((p.castling >> by5(i)) & 1) != 0 and castlingOpen(occ, king, @as(i32, p.castling_rook[at(i)]))) {
                castles |= bit(@as(i32, p.castling_rook[at(i)]));
            }
        }
    }
    if ((targets | castles) == 0) {
        return 0;
    }
    const attacks: u64 = attacksOf(&p.bb, us ^ WHITE, occ & ~bit(king));
    targets &= ~attacks;
    while (castles != 0) {
        const rook: i32 = lsb(castles);
        castles &= castles -% 1;
        if (castlingSafe(p, king, rook, attacks)) {
            targets |= bit(rook);
        }
    }
    return targets;
}

// The legal targets of the man on from, a man of the side to move.
inline fn targetsOf(p: *const Position, from: i32, c: *const Context) u64 {
    const kind: i32 = @as(i32, p.board[at(from)]) & 7;
    const us: i32 = p.side;
    if (kind == KING) {
        return kingTargets(p, c);
    }
    var allowed: u64 = c.evade;
    if ((c.pinned & bit(from)) != 0) {
        allowed &= line_of[at((c.king << 6) | from)];
    }
    if (kind == PAWN) {
        const white: bool = us == WHITE;
        const empty: u64 = ~occupied(p);
        const one: u64 = ahead(bit(from), white) & empty;
        const two: u64 = ahead(one & (if (white) RANK_3 else RANK_6), white) & empty;
        const hits: u64 = if (white) white_pawn_from[at(from)] else black_pawn_from[at(from)];
        var targets: u64 = (one | two | (hits & men(p, us ^ WHITE))) & allowed;
        if (p.en_passant != NO_SQUARE and (hits & bit(p.en_passant)) != 0 and enPassantLegal(p, from, p.en_passant)) {
            targets |= bit(p.en_passant);
        }
        return targets;
    }
    allowed &= ~men(p, us);
    if (kind == KNIGHT) {
        return knight_from[at(from)] & allowed;
    }
    if (kind == BISHOP) {
        return bishopFrom(from, occupied(p)) & allowed;
    }
    if (kind == ROOK) {
        return rookFrom(from, occupied(p)) & allowed;
    }
    return (rookFrom(from, occupied(p)) | bishopFrom(from, occupied(p))) & allowed;
}

// The flags of the move from -> to of a man of this kind.
inline fn flagsOf(p: *const Position, kind: i32, from: i32, to: i32) i32 {
    if (kind == PAWN) {
        if (to == p.en_passant) {
            return FLAG_EN_PASSANT;
        }
        if (to == from + 16 or from == to + 16) {
            return FLAG_DOUBLE;
        }
        return if (to < 8 or to > 55) FLAG_PROMOTION else 0;
    }
    if (kind == KING and (men(p, p.side) & bit(to)) != 0) {
        return FLAG_CASTLE;
    }
    return 0;
}

// The pawns of the side to move that no move is left to, pins and checks aside.
inline fn stuckPawns(p: *const Position) u64 {
    if (p.en_passant != NO_SQUARE) {
        return 0;
    }
    const empty: u64 = ~occupied(p);
    const enemies: u64 = men(p, p.side ^ WHITE);
    const free: u64 = if (p.side == WHITE) (empty >> 8) | sideways(enemies >> 8) else (empty << 8) | sideways(enemies << 8);
    return men(p, p.side | PAWN) & ~free;
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
fn writeMoves(p: *const Position, out: []i32, at_2: i32) i32 {
    var c: Context = undefined;
    look(p, &c);
    var n: i32 = at_2;
    var own: u64 = men(p, p.side) & ~stuckPawns(p);
    while (own != 0) {
        const from: i32 = lsb(own);
        const kind: i32 = @as(i32, p.board[at(from)]) & 7;
        var targets: u64 = targetsOf(p, from, &c);
        own &= own -% 1;
        while (targets != 0) {
            const to: i32 = lsb(targets);
            targets &= targets -% 1;
            out[at(n)] = from | (to << 6) | (flagsOf(p, kind, from, to) << 12);
            n += 1;
        }
    }
    return n - at_2;
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
pub fn legalMoves(p: *const Position, out: []i32) i32 {
    return writeMoves(p, out, 0);
}

// How many legal moves there are, each promotion counted.
fn countMoves(p: *const Position) i32 {
    var c: Context = undefined;
    look(p, &c);
    var n: i32 = 0;
    var own: u64 = men(p, p.side);
    const pawns: u64 = men(p, p.side | PAWN) & ~c.pinned;
    if (p.en_passant == NO_SQUARE) { // the pawns that are not pinned, all at once
        const white: bool = p.side == WHITE;
        const empty: u64 = ~occupied(p);
        const enemies: u64 = men(p, p.side ^ WHITE);
        const last: u64 = if (white) RANK_8 else RANK_1;
        var one: u64 = ahead(pawns, white) & empty;
        const two: u64 = ahead(one & (if (white) RANK_3 else RANK_6), white) & empty & c.evade;
        const up: u64 = ahead(pawns, white);
        const left: u64 = (up >> 1) & ~FILE_H & enemies & c.evade;
        const right: u64 = (up << 1) & ~FILE_A & enemies & c.evade;
        one &= c.evade;
        n = count(one) + count(two) + count(left) + count(right);
        if (((one | left | right) & last) != 0) {
            n += 3 * (count(one & last) + count(left & last) + count(right & last));
        }
        own &= ~pawns;
    }
    while (own != 0) {
        const from: i32 = lsb(own);
        const targets: u64 = targetsOf(p, from, &c);
        own &= own -% 1;
        n += count(targets);
        if ((@as(i32, p.board[at(from)]) & 7) == PAWN) {
            n += 3 * count(targets & (RANK_1 | RANK_8));
        }
    }
    return n;
}

// How the side to move stands: PLAYING while it has a legal move.
pub const PLAYING: i32 = 0;
pub const STALEMATED: i32 = 1;
pub const MATED: i32 = 2;
fn standing(p: *const Position) i32 {
    var c: Context = undefined;
    look(p, &c);
    const us: i32 = p.side;
    const own: u64 = men(p, us);
    const occ: u64 = occupied(p);
    if (c.checks == 0) { // out of check, any move of a man that is not pinned will do: no attack map needed
        const free: u64 = ~c.pinned;
        const pawns: u64 = men(p, us | PAWN) & free;
        if ((ahead(pawns, us == WHITE) & ~occ) != 0) {
            return PLAYING;
        }
        var w: u64 = men(p, us | KNIGHT) & free;
        while (w != 0) {
            if ((knight_from[at(lsb(w))] & ~own) != 0) {
                return PLAYING;
            }
            w &= w -% 1;
        }
        w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free;
        while (w != 0) {
            if ((bishopFrom(lsb(w), occ) & ~own) != 0) {
                return PLAYING;
            }
            w &= w -% 1;
        }
        w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free;
        while (w != 0) {
            if ((rookFrom(lsb(w), occ) & ~own) != 0) {
                return PLAYING;
            }
            w &= w -% 1;
        }
    }
    if (kingTargets(p, &c) != 0) {
        return PLAYING;
    }
    if (c.checks == 2 and p.en_passant == NO_SQUARE) {
        return MATED;
    }
    var rest: u64 = own & ~stuckPawns(p) & ~bit(c.king);
    while (rest != 0) {
        if (targetsOf(p, lsb(rest), &c) != 0) {
            return PLAYING;
        }
        rest &= rest -% 1;
    }
    return if (c.checks > 0) MATED else STALEMATED;
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
inline fn make(p: *Position, move: i32, promotion: i32) u64 {
    const from: i32 = move & 63;
    const to: i32 = (move >> 6) & 63;
    const flags: i32 = move >> 12;
    const us: i32 = p.side;
    const them: i32 = us ^ WHITE;
    const man: i32 = @as(i32, p.board[at(from)]);
    var captured: i32 = 0;
    const castling: i32 = p.castling;
    const halfmove: i32 = p.halfmove;
    const en_passant: i32 = p.en_passant;
    const f: u64 = bit(from);
    const t: u64 = bit(to);
    if ((flags & FLAG_CASTLE) != 0) {
        const rook: i32 = us | ROOK;
        const rank: i32 = from & 56;
        const king_to: i32 = rank | @as(i32, if (to > from) 6 else 2);
        const rook_to: i32 = rank | @as(i32, if (to > from) 5 else 3);
        p.bb[at(man)] ^= f ^ bit(king_to);
        p.bb[at(rook)] ^= t ^ bit(rook_to);
        p.bb[at(us)] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p.board[at(from)] = 0;
        p.board[at(to)] = 0;
        p.board[at(king_to)] = @intCast(man);
        p.board[at(rook_to)] = @intCast(rook);
        p.halfmove = halfmove + 1;
    } else {
        captured = @as(i32, p.board[at(to)]);
        if (captured != 0) {
            p.bb[at(captured)] ^= t;
            p.bb[at(them)] ^= t;
        } else if ((flags & FLAG_EN_PASSANT) != 0) {
            p.bb[at(them | PAWN)] ^= bit(to ^ 8);
            p.bb[at(them)] ^= bit(to ^ 8);
            p.board[at(to ^ 8)] = 0;
        }
        const now: i32 = if ((flags & FLAG_PROMOTION) != 0) us | promotion else man;
        p.bb[at(man)] ^= f;
        p.bb[at(now)] ^= t;
        p.bb[at(us)] ^= f | t;
        p.board[at(from)] = 0;
        p.board[at(to)] = @intCast(now);
        p.halfmove = if (captured != 0 or (man & 7) == PAWN) 0 else halfmove + 1;
    }
    if (castling != 0) {
        p.castling = castling & ~(@as(i32, p.rights_at[at(from)]) | @as(i32, p.rights_at[at(to)]));
    }
    p.side = them;
    p.en_passant = NO_SQUARE;
    if ((flags & FLAG_DOUBLE) != 0 and canCaptureEnPassant(p, (from + to) >> 1)) {
        p.en_passant = (from + to) >> 1;
    }
    return wide(move | (man << 16) | (captured << 20) | (castling << 24)) | (wide(en_passant + 1) << 28) | (wide(halfmove) << 35);
}

// Takes back a move, from what make returned.
inline fn unmake(p: *Position, undo: u64) void {
    const low_2: i32 = low(undo & 0x000000000FFFFFFF);
    const from: i32 = low_2 & 63;
    const to: i32 = (low_2 >> 6) & 63;
    const flags: i32 = (low_2 >> 12) & 15;
    const man: i32 = (low_2 >> 16) & 15;
    const captured: i32 = (low_2 >> 20) & 15;
    const them: i32 = p.side;
    const us: i32 = them ^ WHITE;
    const f: u64 = bit(from);
    const t: u64 = bit(to);
    if ((flags & FLAG_CASTLE) != 0) {
        const rook: i32 = us | ROOK;
        const rank: i32 = from & 56;
        const king_to: i32 = rank | @as(i32, if (to > from) 6 else 2);
        const rook_to: i32 = rank | @as(i32, if (to > from) 5 else 3);
        p.bb[at(man)] ^= f ^ bit(king_to);
        p.bb[at(rook)] ^= t ^ bit(rook_to);
        p.bb[at(us)] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p.board[at(king_to)] = 0;
        p.board[at(rook_to)] = 0;
        p.board[at(from)] = @intCast(man);
        p.board[at(to)] = @intCast(rook);
    } else {
        p.bb[at(@as(i32, p.board[at(to)]))] ^= t;
        p.bb[at(man)] ^= f;
        p.bb[at(us)] ^= f | t;
        p.board[at(from)] = @intCast(man);
        p.board[at(to)] = @intCast(captured);
        if (captured != 0) {
            p.bb[at(captured)] ^= t;
            p.bb[at(them)] ^= t;
        } else if ((flags & FLAG_EN_PASSANT) != 0) {
            p.bb[at(them | PAWN)] ^= bit(to ^ 8);
            p.bb[at(them)] ^= bit(to ^ 8);
            p.board[at(to ^ 8)] = @intCast(them | PAWN);
        }
    }
    p.side = us;
    p.castling = (low_2 >> 24) & 15;
    p.en_passant = low((undo >> 28) & 0x7F) - 1;
    p.halfmove = low(undo >> 35);
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
fn linesOf(p: *Position, depth: i32, moves: []i32, at_2: i32) u64 {
    if (depth == 1) {
        return wide(countMoves(p));
    }
    const n: i32 = writeMoves(p, moves, at_2);
    var lines: u64 = 0;
    var i: i32 = at_2;
    while (i < at_2 + n) : (i += 1) {
        const choices: i32 = @as(i32, if (((moves[at(i)] >> 12) & FLAG_PROMOTION) != 0) 4 else 1);
        var c: i32 = 0;
        while (c < choices) : (c += 1) {
            const undo: u64 = make(p, moves[at(i)], @as(i32, PROMOTIONS[at(c)]));
            lines +%= linesOf(p, depth - 1, moves, at_2 + MAX_MOVES);
            unmake(p, undo);
        }
    }
    return lines;
}

pub fn perft(p: *Position, depth: i32) u64 {
    if (depth <= 0) {
        return 1;
    }
    const moves = allocate(i32, MAX_MOVES * depth);
    const lines: u64 = linesOf(p, depth, moves, 0);
    allocator.free(moves);
    return lines;
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
pub const WORDS: i32 = 4;
inline fn writeCode(p: *const Position, out: []u64, at_2: i32) void {
    const b = &p.bb;
    const pawns: u64 = b[1] | b[9];
    const kings: u64 = b[2] | b[10];
    const queens: u64 = b[3] | b[11];
    const knights: u64 = b[4] | b[12];
    const rooks: u64 = b[5] | b[13];
    const bishops: u64 = b[6] | b[14];
    var middle: u64 = kings | queens | bishops;
    var last: u64 = b[at(WHITE)];
    if (p.castling != 0) {
        var i: i32 = 0;
        while (i < 4) : (i += 1) {
            if (((p.castling >> by5(i)) & 1) != 0) {
                middle |= bit(@as(i32, p.castling_rook[at(i)]));
            }
        }
    }
    if (p.en_passant != NO_SQUARE) {
        last |= bit(p.en_passant);
    }
    out[at(at_2)] = pawns | queens | rooks;
    out[at(at_2 + 1)] = middle;
    out[at(at_2 + 2)] = knights | rooks | bishops;
    out[at(at_2 + 3)] = if (p.side == WHITE) last else ~last;
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
pub const SLOT: i32 = 5;
pub const FIRST_BITS: i32 = 8;
pub const PositionSet = struct {
    slots: []u64 = &.{}, // 1 << bits slots, with room for 1 << room
    spare: []u64 = &.{}, // the table before the last growth, for the next one
    bits: i32 = 0,
    room: i32 = 0,
    spare_room: i32 = 0,
    generation: i32 = 0,
    used: i32 = 0,
};

fn setStart(s: *PositionSet) void {
    s.bits = FIRST_BITS;
    s.room = FIRST_BITS;
    s.generation = 1;
    s.used = 0;
    s.spare_room = 0;
    s.slots = allocate(u64, SLOT << by5(FIRST_BITS));
    s.spare = allocate(u64, SLOT);
}

fn setClear(s: *PositionSet) void {
    while (s.bits > FIRST_BITS and 40 * s.used < (@as(i32, 7) << by5(s.bits))) {
        s.bits -= 1; // as large as the last search needed
    }
    if (s.generation > 2147483392) {
        s.generation = 0;
        var i: i32 = 0;
        while (i < (SLOT << by5(s.room))) : (i += 1) {
            s.slots[at(i)] = 0;
        }
        var i_2: i32 = 0;
        while (i_2 < (SLOT << by5(s.spare_room))) : (i_2 += 1) {
            s.spare[at(i_2)] = 0;
        }
    }
    s.generation += 1;
    s.used = 0;
}

// Where in a table of 1 << bits slots the search for a code begins.
inline fn codeHash(a: u64, b: u64, c: u64, d: u64, bits_2: i32) i32 {
    const mixed: u64 = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16));
    return low((mixed *% 0x9E3779B97F4A7C15) >> by(64 - bits_2));
}

// The slot of the code k[at..]: its own, or the free one where it goes.
inline fn setFind(s: *const PositionSet, k: []const u64, at_2: i32) i32 {
    const a: u64 = k[at(at_2)];
    const b: u64 = k[at(at_2 + 1)];
    const c: u64 = k[at(at_2 + 2)];
    const d: u64 = k[at(at_2 + 3)];
    var slot: i32 = codeHash(a, b, c, d, s.bits);
    const last: i32 = (@as(i32, 1) << by5(s.bits)) - 1;
    var i: i32 = SLOT * slot;
    while (low(s.slots[at(i)] >> 16) == s.generation and (s.slots[at(i + 1)] != a or s.slots[at(i + 2)] != b or s.slots[at(i + 3)] != c or s.slots[at(i + 4)] != d)) {
        slot = (slot + 1) & last;
        i = SLOT * slot;
    }
    return i;
}

// Twice the slots: the positions move into the other table, under a new generation.
fn setGrow(s: *PositionSet) void {
    const old = s.slots;
    const size: i32 = @as(i32, 1) << by5(s.bits);
    const before: i32 = s.generation;
    const room: i32 = s.room;
    s.bits += 1;
    if (s.spare_room < s.bits) {
        allocator.free(s.spare);
        s.spare = allocate(u64, SLOT << by5(s.bits));
        s.spare_room = s.bits;
    }
    s.slots = s.spare;
    s.room = s.spare_room;
    s.spare = old;
    s.spare_room = room;
    s.generation += 1;
    var i: i32 = 0;
    while (i < SLOT * size) : (i += 5) {
        if (low(old[at(i)] >> 16) != before) {
            continue;
        }
        const to: i32 = setFind(s, old, i + 1);
        s.slots[at(to)] = (wide(s.generation) << 16) | (old[at(i)] & 0x000000000000FFFF);
        var j: i32 = 1;
        while (j < SLOT) : (j += 1) {
            s.slots[at(to + j)] = old[at(i + j)];
        }
    }
}

inline fn setHas(s: *const PositionSet, k: []const u64, at_2: i32) bool {
    return low(s.slots[at(setFind(s, k, at_2))] >> 16) == s.generation;
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
inline fn setPut(s: *PositionSet, k: []const u64, at_2: i32, tag: i32) i32 {
    const i: i32 = setFind(s, k, at_2);
    if (low(s.slots[at(i)] >> 16) == s.generation) {
        return low(s.slots[at(i)] & 0x000000000000FFFF);
    }
    s.slots[at(i)] = (wide(s.generation) << 16) | wide(tag);
    var j: i32 = 0;
    while (j < WORDS) : (j += 1) {
        s.slots[at(i + 1 + j)] = k[at(at_2 + j)];
    }
    s.used += 1;
    if (10 * s.used > (@as(i32, 7) << by5(s.bits))) {
        setGrow(s);
    }
    return -1;
}

// A new tag for a code of the set.
inline fn setTag(s: *PositionSet, k: []const u64, at_2: i32, tag: i32) void {
    const i: i32 = setFind(s, k, at_2);
    s.slots[at(i)] = (wide(s.generation) << 16) | wide(tag);
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
pub const ASK_WHITE: i32 = 1;
pub const ASK_BLACK: i32 = 2;
pub const ASK_BOTH: i32 = 3;
inline fn askBit(colour: i32) i32 {
    return if (colour == WHITE) ASK_WHITE else ASK_BLACK;
}

// The material test: has the mater of `flagged` too little material to mate at all?
fn materialTest(p: *const Position, flagged: i32) bool {
    const mater: i32 = flagged ^ WHITE;
    if ((men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0) {
        return false;
    }
    const knights: u64 = men(p, mater | KNIGHT);
    const bishops: u64 = men(p, mater | BISHOP);
    if ((knights | bishops) == 0) {
        return men(p, mater | PAWN) == 0;
    }
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0) {
        return false;
    }
    const own_knights: u64 = men(p, flagged | KNIGHT);
    const own_bishops: u64 = men(p, flagged | BISHOP);
    if (knights != 0) {
        return bishops == 0 and !several(knights) and (own_knights | own_bishops | men(p, flagged | ROOK)) == 0;
    }
    const dark: bool = (bishops & DARK_SQUARES) != 0;
    const light: bool = (bishops & ~DARK_SQUARES) != 0;
    if (dark and light) {
        return false;
    }
    return (own_knights | (own_bishops & (if (dark) ~DARK_SQUARES else DARK_SQUARES))) == 0;
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
pub const Census = struct {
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
pub const Reach = struct {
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
pub const MAX_PAIRS: i32 = 3;

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
pub const Family = struct {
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
pub const Boxes = struct {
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

fn lockTest(p: *const Position, ask: i32) i32 {
    return if (p.en_passant != NO_SQUARE) 0 else lockBoard(&p.bb, p.side, p.castling, ask);
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
pub const TEST_MATERIAL: i32 = 1;
pub const TEST_LOCK: i32 = 2;
pub const TEST_BOTH: i32 = 3;

// Of the sides in ask, those the static tests in `tests` prove.
fn staticTests(p: *const Position, ask: i32, tests: i32) i32 {
    var proven: i32 = 0;
    if ((tests & TEST_MATERIAL) != 0) {
        if ((ask & ASK_WHITE) != 0 and materialTest(p, WHITE)) {
            proven |= ASK_WHITE;
        }
        if ((ask & ASK_BLACK) != 0 and materialTest(p, BLACK)) {
            proven |= ASK_BLACK;
        }
    }
    if ((tests & TEST_LOCK) != 0 and (ask & ~proven) != 0) {
        proven |= lockTest(p, ask & ~proven);
    }
    return proven;
}

// Is the side to move in a pawn's check?
inline fn pawnCheck(p: *const Position) bool {
    return (pawnHits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0;
}

// ==== 9. The stuck mater and the stalemated side, move by move ====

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

// The stuck mater, for the side to move.
fn stuckMater(p: *const Position, flagged: i32) bool {
    return p.side == flagged and everyMoveSticks(&p.bb, flagged, p.castling, p.en_passant, false, true);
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

fn stalematedSide(p: *const Position, flagged: i32) bool {
    return p.en_passant == NO_SQUARE and stalematedOn(&p.bb, p.side, p.castling, flagged);
}

// Of the sides in ask not yet in proven, those it proves, with proven.
fn stalematedSides(p: *const Position, ask: i32, proven_in: i32) i32 {
    var proven = proven_in;
    const open: i32 = ask & ~proven;
    if ((open & ASK_WHITE) != 0 and stalematedSide(p, WHITE)) {
        proven |= ASK_WHITE;
    }
    if ((open & ASK_BLACK) != 0 and stalematedSide(p, BLACK)) {
        proven |= ASK_BLACK;
    }
    return proven;
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
pub const MAX_LEFT: i32 = 40;
pub const LEVELS: i32 = 21;
pub const FAR: i32 = 63;
pub const EXACT_MEN: i32 = 4;
pub const MAX_PLACES: i32 = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
pub const MATER_KING: i32 = 7;
pub const OTHER_KING: i32 = 0;

// The region of one pawn structure and one mater.
pub const Region = struct {
    started: bool = false,
    wp: u64 = 0, // the pawns
    bp: u64 = 0,
    mater: i32 = 0, // helpers: how many men besides the king the side asked about has
    helpers: i32 = 0,
    kings: u64 = 0, // where the king asked about may stand
    depth: i32 = 0, // the tables go this many moves deep
    stamp: i32 = 0, // what is stamped lower belongs to a region before this one
    made: []i32 = &.{}, // [index * 64 + square]: the stamp of the man's rows of tables
    reach: []u64 = &.{}, // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    hits: []u64 = &.{}, // and what it may then attack
    attack: []u64 = &.{}, // [index * 64 + square]: what it attacks from there
    moves: []u8 = &.{}, // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    slot: []u8 = &.{}, // [k * 64 + square]: the square's number in the net on k
    flight: []u8 = &.{}, // [k * 9 + number]: the other way round
    net: []u64 = &.{}, // [k]: the squares of the net on k
    whole: []i32 = &.{}, // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below first_front
    front_at: []i32 = &.{},
    fronts: []i32 = &.{}, // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    first_front: i32 = 0,
    fronts_used: i32 = 0,
    fronts_size: i32 = 0,
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    places: []u64 = &.{},
    place_slots: []i32 = &.{}, // their hash table: first_place + number, or less for a free slot
    first_place: i32 = 0,
    places_used: i32 = 0,
    places_size: i32 = 0,
    gap_at: []i32 = &.{}, // [placement * 64 + k]: where in gaps the list for a mate on k begins
    gaps: []i32 = &.{}, // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    gaps_used: i32 = 0,
    gaps_size: i32 = 0,
};

pub const PLACE: i32 = 5;
fn regionStart(r: *Region) void {
    r.started = true;
    r.mater = -1;
    r.stamp = 0;
    r.made = allocate(i32, 512);
    r.reach = allocate(u64, 512 * LEVELS);
    r.hits = allocate(u64, 512 * LEVELS);
    r.attack = allocate(u64, 512);
    r.moves = allocate(u8, 512 * 64);
    r.slot = allocate(u8, 4096);
    r.flight = allocate(u8, 64 * 9);
    r.net = allocate(u64, 64);
    r.whole = allocate(i32, 64);
    r.front_at = allocate(i32, 512 * 64);
    r.fronts_used = 1;
    r.fronts_size = 4096;
    r.fronts = allocate(i32, r.fronts_size);
    r.first_place = 1;
    r.places_used = 0;
    r.places_size = 256;
    r.places = allocate(u64, PLACE * r.places_size);
    r.place_slots = allocate(i32, 2 * r.places_size);
    r.gap_at = allocate(i32, 64 * r.places_size);
    r.gaps_size = 4096;
    r.gaps = allocate(i32, r.gaps_size);
}

fn forgetPlaces(r: *Region) void {
    r.first_place += r.places_used;
    r.places_used = 0;
    r.gaps_used = 0;
    if (r.first_place < 1073741824) {
        return;
    }
    r.first_place = 1;
    var i: i32 = 0;
    while (i < 2 * r.places_size) : (i += 1) {
        r.place_slots[at(i)] = 0;
    }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
fn regionOpen(r: *Region, wp: u64, bp: u64, mater: i32, helpers: i32, depth: i32) void {
    const mater_hits: u64 = if (mater == WHITE) pawnHits(wp, true) else pawnHits(bp, false);
    const own: u64 = if (mater == WHITE) bp else wp;
    r.wp = wp;
    r.bp = bp;
    r.mater = mater;
    r.helpers = helpers;
    r.depth = depth;
    r.kings = ~(wp | bp | mater_hits);
    r.stamp += 1;
    if (r.fronts_used > 1000000) {
        var i: i32 = 0;
        while (i < 512 * 64) : (i += 1) {
            r.front_at[at(i)] = 0;
        }
        r.fronts_used = 1;
    }
    r.first_front = r.fronts_used;
    var rest: u64 = r.kings;
    while (rest != 0) {
        const k: i32 = lsb(rest);
        var n: i32 = 1;
        var flights: u64 = king_from[at(k)] & ~own & ~mater_hits;
        rest &= rest -% 1;
        r.net[at(k)] = flights | bit(k);
        r.slot[at(k * 64 + k)] = 0;
        r.flight[at(k * 9)] = @intCast(k);
        while (flights != 0) {
            const sq: i32 = lsb(flights);
            flights &= flights -% 1;
            r.slot[at(k * 64 + sq)] = @intCast(n);
            r.flight[at(k * 9 + n)] = @intCast(sq);
            n += 1;
        }
        r.whole[at(k)] = (@as(i32, 1) << by5(n)) - 1;
    }
    var sq_2: i32 = 0; // what each man attacks, the pawns alone on the board
    while (sq_2 < 64) : (sq_2 += 1) {
        const rook: u64 = rookFrom(sq_2, wp | bp);
        const bishop: u64 = bishopFrom(sq_2, wp | bp);
        r.attack[at(OTHER_KING * 64 + sq_2)] = king_from[at(sq_2)];
        r.attack[at(MATER_KING * 64 + sq_2)] = king_from[at(sq_2)];
        r.attack[at(KNIGHT * 64 + sq_2)] = knight_from[at(sq_2)];
        r.attack[at(BISHOP * 64 + sq_2)] = bishop;
        r.attack[at(ROOK * 64 + sq_2)] = rook;
        r.attack[at(QUEEN * 64 + sq_2)] = rook | bishop;
    }
    forgetPlaces(r);
}

inline fn rowsMade(r: *const Region, row: i32) bool {
    return r.made[at(row)] == r.stamp;
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
fn makeRows(r: *Region, index: i32, sq: i32) void {
    const from: i32 = index * 64 + sq;
    var open: u64 = ~(r.wp | r.bp);
    var seen: u64 = bit(sq);
    var hits: u64 = r.attack[at(from)];
    r.made[at(from)] = r.stamp;
    if (index == MATER_KING or index == OTHER_KING) { // a king never steps where a pawn attacks
        const white: bool = (index == MATER_KING) == (r.mater == WHITE);
        open &= ~(if (white) pawnHits(r.bp, false) else pawnHits(r.wp, true));
    }
    var to: i32 = 0;
    while (to < 64) : (to += 1) {
        r.moves[at(from * 64 + to)] = FAR;
    }
    r.moves[at(from * 64 + sq)] = 0;
    r.reach[at(from * LEVELS)] = seen;
    r.hits[at(from * LEVELS)] = hits;
    var m: i32 = 1;
    while (m <= r.depth) : (m += 1) {
        var fresh: u64 = hits & open & ~seen;
        seen |= fresh;
        while (fresh != 0) {
            const to_2: i32 = lsb(fresh);
            fresh &= fresh -% 1;
            hits |= r.attack[at(index * 64 + to_2)];
            r.moves[at(from * 64 + to_2)] = @intCast(m);
        }
        r.reach[at(from * LEVELS + m)] = seen;
        r.hits[at(from * LEVELS + m)] = hits;
    }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
fn makeFront(r: *Region, index: i32, sq: i32, k: i32) i32 {
    if (r.fronts_used + 600 > r.fronts_size) {
        r.fronts = enlarge(i32, r.fronts, 2 * r.fronts_size);
        r.fronts_size *= 2;
    }
    const at_2: i32 = r.fronts_used;
    var end: i32 = at_2 + 1;
    var all: i32 = 0;
    const from: i32 = (index * 64 + sq) * LEVELS;
    // a man never stands on k, and the mater's king neither gives the check nor stands next to k
    const net: u64 = if (index == MATER_KING) r.net[at(k)] & ~bit(k) else r.net[at(k)];
    var before: u64 = 0;
    var useful: u64 = 0; // the squares it covers something from
    var rest: u64 = net;
    while (rest != 0) {
        useful |= r.attack[at(index * 64 + lsb(rest))];
        rest &= rest -% 1;
    }
    useful &= if (index == MATER_KING) ~king_from[at(k)] & ~bit(k) else ~bit(k);
    var m: i32 = 0;
    while (m <= r.depth) : (m += 1) {
        var squares: u64 = r.reach[at(from + m)] & ~before & useful;
        before = r.reach[at(from + m)];
        while (squares != 0) {
            var w: u64 = r.attack[at(index * 64 + lsb(squares))] & net;
            var mask: i32 = 0;
            squares &= squares -% 1;
            while (w != 0) {
                mask |= @as(i32, 1) << by5(@as(i32, r.slot[at(k * 64 + lsb(w))]));
                w &= w -% 1;
            }
            var useless: bool = false;
            var i: i32 = at_2 + 1;
            while (i < end) : (i += 1) {
                if ((r.fronts[at(i)] & mask) == mask) {
                    useless = true;
                }
            }
            if (useless) {
                continue;
            }
            var kept: i32 = at_2 + 1; // drop the ways of the same cost that cover less
            var i_2: i32 = at_2 + 1;
            while (i_2 < end) : (i_2 += 1) {
                const way: i32 = r.fronts[at(i_2)];
                if ((way >> 9) == m and (way & 511 & ~mask) == 0) {
                    continue;
                }
                r.fronts[at(kept)] = way;
                kept += 1;
            }
            r.fronts[at(kept)] = (m << 9) | mask;
            end = kept + 1;
            all |= mask;
        }
    }
    r.fronts[at(at_2)] = all;
    r.fronts[at(end)] = -1;
    r.fronts_used = end + 1;
    r.front_at[at((index * 64 + sq) * 64 + k)] = at_2;
    return at_2;
}

// The searches under a move rule (section 11 has the others): one region at a time.
pub const Clock = struct {
    regions: [2]Region = @splat(.{}), // the last region of each mater: 0 Black, 1 White
    region: *Region = undefined,
    mater_index: [16]i32 = @splat(0), // the men on the board now, but the pawns
    mater_square: [16]i32 = @splat(0),
    mater_men: i32 = 0,
    helper_index: [16]i32 = @splat(0),
    helper_square: [16]i32 = @splat(0),
    helpers: i32 = 0,
    king: i32 = 0,
    pushes: [2]u64 = @splat(0), // by colour: where its pawns can step, what they attack, the pawns worth taking
    pawns_hit: [2]u64 = @splat(0),
    prey: [2]u64 = @splat(0),
    pawn_takes: [2]bool = @splat(false), // can one of its pawns take a pawn; is a man worth taking
    victim: [16]bool = @splat(false),
    found: [256]i32 = @splat(0), // the list being made; no way of this many moves or more can add to it
    found_count: i32 = 0,
    limit: i32 = 0,
    front: [16]i32 = @splat(0), // the men's fronts, and all that the men from each on can cover
    beyond: [17]i32 = @splat(0),
};

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
fn addGap(c: *Clock, cost: i32, open: i32) void {
    var n: i32 = 0;
    var i: i32 = 0;
    while (i < c.found_count) : (i += 1) {
        if ((c.found[at(i)] >> 9) <= cost and (c.found[at(i)] & 511 & ~open) == 0) {
            return;
        }
    }
    var i_2: i32 = 0;
    while (i_2 < c.found_count) : (i_2 += 1) {
        const gap: i32 = c.found[at(i_2)];
        if ((gap >> 9) >= cost and (open & ~gap) == 0) {
            continue;
        }
        c.found[at(n)] = gap;
        n += 1;
    }
    c.found[at(n)] = (cost << 9) | open;
    c.found_count = n + 1;
    if (open == 0) {
        c.limit = cost;
    }
}

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
inline fn mayLeave(c: *const Clock, open: i32) bool {
    return (open & 1) == 0 and @as(i32, bits_in[at(open)]) <= c.helpers;
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
fn coverNet(c: *Clock, whole: i32, j: i32, cost: i32, covered: i32) void {
    const fronts = c.region.fronts;
    const best: i32 = whole & ~(covered | c.beyond[at(j)]);
    var i: i32 = c.front[at(j)] + 1;
    if (!mayLeave(c, best)) {
        return;
    }
    var f: i32 = 0;
    while (f < c.found_count) : (f += 1) {
        if ((c.found[at(f)] >> 9) <= cost and (c.found[at(f)] & 511 & ~best) == 0) {
            return;
        }
    }
    if (j == c.mater_men - 1) {
        if (mayLeave(c, whole & ~covered)) {
            addGap(c, cost, whole & ~covered);
        }
        while (fronts[at(i)] >= 0 and cost + (fronts[at(i)] >> 9) < c.limit) {
            const open: i32 = whole & ~(covered | fronts[at(i)]);
            if (mayLeave(c, open)) {
                addGap(c, cost + (fronts[at(i)] >> 9), open);
            }
            i += 1;
        }
        return;
    }
    coverNet(c, whole, j + 1, cost, covered);
    while (fronts[at(i)] >= 0 and cost + (fronts[at(i)] >> 9) < c.limit) {
        coverNet(c, whole, j + 1, cost + (fronts[at(i)] >> 9), covered | (fronts[at(i)] & 511));
        i += 1;
    }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
fn makeGaps(c: *Clock, place: i32, k: i32) bool {
    const r = c.region;
    const whole: i32 = r.whole[at(k)];
    c.found_count = 0;
    c.limit = r.depth + 1;
    c.beyond[at(c.mater_men)] = 0;
    var j: i32 = c.mater_men - 1;
    while (j >= 0) : (j -= 1) {
        var at_2: i32 = r.front_at[at((c.mater_index[at(j)] * 64 + c.mater_square[at(j)]) * 64 + k)];
        if (at_2 < r.first_front) {
            at_2 = makeFront(r, c.mater_index[at(j)], c.mater_square[at(j)], k);
        }
        c.front[at(j)] = at_2;
        c.beyond[at(j)] = c.beyond[at(j + 1)] | r.fronts[at(at_2)];
    }
    if (c.mater_men <= EXACT_MEN) {
        coverNet(c, whole, 0, 0, 0);
    } else {
        var m: i32 = 0;
        while (m <= r.depth) : (m += 1) {
            var open: i32 = whole;
            var j_2: i32 = 0;
            while (j_2 < c.mater_men) : (j_2 += 1) {
                var i: i32 = c.front[at(j_2)] + 1;
                while (r.fronts[at(i)] >= 0 and (r.fronts[at(i)] >> 9) <= m) {
                    open &= ~r.fronts[at(i)];
                    i += 1;
                }
            }
            if (mayLeave(c, open)) {
                addGap(c, m, open);
            }
        }
    }
    if (c.found_count == 0) {
        return false;
    }
    if (r.gaps_used + 257 > r.gaps_size) {
        r.gaps = enlarge(i32, r.gaps, 2 * r.gaps_size);
        r.gaps_size *= 2;
    }
    r.gap_at[at(place * 64 + k)] = r.gaps_used;
    var i_2: i32 = 0; // the cheapest first
    while (i_2 < c.found_count) : (i_2 += 1) {
        const gap: i32 = c.found[at(i_2)];
        var j_3: i32 = r.gaps_used + i_2;
        while (j_3 > r.gaps_used and r.gaps[at(j_3 - 1)] > gap) {
            r.gaps[at(j_3)] = r.gaps[at(j_3 - 1)];
            j_3 -= 1;
        }
        r.gaps[at(j_3)] = gap;
    }
    r.gaps_used += c.found_count;
    r.gaps[at(r.gaps_used)] = -1;
    r.gaps_used += 1;
    return true;
}

inline fn placeHash(a: u64, b: u64, c: u64) i32 {
    return low(((a ^ ((b << 21) | (b >> 43)) ^ ((c << 42) | (c >> 22))) *% 0x9E3779B97F4A7C15) >> 33);
}

// The number of the placement of the mater's men.
fn findPlace(r: *Region, a: u64, b: u64, c: u64) i32 {
    var last: i32 = 2 * r.places_size - 1;
    var slot: i32 = placeHash(a, b, c) & last;
    while (r.place_slots[at(slot)] >= r.first_place) {
        const number: i32 = r.place_slots[at(slot)] - r.first_place;
        const i: i32 = PLACE * number;
        if (r.places[at(i)] == a and r.places[at(i + 1)] == b and r.places[at(i + 2)] == c) {
            return number;
        }
        slot = (slot + 1) & last;
    }
    if (r.places_used == r.places_size) {
        if (r.places_size == MAX_PLACES) {
            forgetPlaces(r);
        } else {
            const size: i32 = r.places_size;
            allocator.free(r.place_slots);
            r.places_size = 2 * size;
            r.places = enlarge(u64, r.places, 2 * PLACE * size);
            r.gap_at = enlarge(i32, r.gap_at, 128 * size);
            r.place_slots = allocate(i32, 4 * size);
            last = 4 * size - 1;
            var i_2: i32 = 0;
            while (i_2 < size) : (i_2 += 1) {
                const x: u64 = r.places[at(PLACE * i_2)];
                const y: u64 = r.places[at(PLACE * i_2 + 1)];
                const z: u64 = r.places[at(PLACE * i_2 + 2)];
                slot = placeHash(x, y, z) & last;
                while (r.place_slots[at(slot)] != 0) {
                    slot = (slot + 1) & last;
                }
                r.place_slots[at(slot)] = r.first_place + i_2;
            }
        }
        return findPlace(r, a, b, c);
    }
    const place: i32 = r.places_used;
    const at_2: i32 = PLACE * place;
    r.places[at(at_2)] = a;
    r.places[at(at_2 + 1)] = b;
    r.places[at(at_2 + 2)] = c;
    r.places[at(at_2 + 3)] = 0;
    r.places[at(at_2 + 4)] = 0;
    r.place_slots[at(slot)] = r.first_place + place;
    r.places_used += 1;
    return place;
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
fn helpersStand(c: *const Clock, k: i32, open: i32, used: i32, moves: i32) bool {
    if (open == 0) {
        return true;
    }
    const r = c.region;
    const number: i32 = lsb(wide(open));
    const sq: i32 = @as(i32, r.flight[at(k * 9 + number)]);
    var j: i32 = 0;
    while (j < c.helpers) : (j += 1) {
        const need: i32 = @as(i32, r.moves[at((c.helper_index[at(j)] * 64 + c.helper_square[at(j)]) * 64 + sq)]);
        if (((used >> by5(j)) & 1) == 0 and need <= moves and helpersStand(c, k, open & (open - 1), used | (@as(i32, 1) << by5(j)), moves - need)) {
            return true;
        }
    }
    return false;
}

// Can the side asked about be mated within `left` plies?
fn mateInTime(c: *Clock, p: *const Position, left: i32) bool {
    const r = c.region;
    const mater_moves: bool = p.side == r.mater;
    const most: i32 = if (mater_moves) (left + 1) >> 1 else left >> 1; // the moves each side has
    const own: i32 = if (mater_moves) most - 1 else most;
    if (most < 1) {
        return false;
    }
    var checks: u64 = 0; // the squares some man may attack by then: any but the king, any
    var covered: u64 = 0;
    var j: i32 = 0;
    while (j < c.mater_men) : (j += 1) {
        const hits: u64 = r.hits[at((c.mater_index[at(j)] * 64 + c.mater_square[at(j)]) * LEVELS + most)];
        if (c.mater_index[at(j)] != MATER_KING) {
            checks |= hits;
        }
        covered |= hits;
    }
    var squares: u64 = r.reach[at(c.king * LEVELS + own)] & r.kings & checks;
    if (squares == 0) {
        return false;
    }
    const b = &p.bb;
    const m: i32 = r.mater;
    const queens: u64 = b[at(m | QUEEN)];
    const rooks: u64 = b[at(m | ROOK)];
    const bishops: u64 = b[at(m | BISHOP)];
    const knights: u64 = b[at(m | KNIGHT)];
    const king: u64 = b[at(m | KING)];
    const place: i32 = findPlace(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king);
    const at_2: i32 = PLACE * place;
    squares &= ~r.places[at(at_2 + 4)];
    while (squares != 0) {
        const k: i32 = lsb(squares);
        const open: u64 = r.net[at(k)] & ~covered;
        squares &= squares -% 1;
        if (open != 0 and (c.helpers == 0 or (several(open) and count(open) > c.helpers))) {
            continue;
        }
        if ((r.places[at(at_2 + 3)] & bit(k)) == 0) {
            r.places[at(at_2 + 3)] |= bit(k);
            if (!makeGaps(c, place, k)) {
                r.places[at(at_2 + 4)] |= bit(k);
            }
        }
        if ((r.places[at(at_2 + 4)] & bit(k)) != 0) {
            continue;
        }
        var i: i32 = r.gap_at[at(place * 64 + k)];
        const spare: i32 = own - @as(i32, r.moves[at(c.king * 64 + k)]);
        while (r.gaps[at(i)] >= 0 and (r.gaps[at(i)] >> 9) <= most) {
            if (helpersStand(c, k, r.gaps[at(i)] & 511, 0, spare)) {
                return true;
            }
            i += 1;
        }
    }
    return false;
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
fn exitInTime(c: *const Clock, p: *const Position, left: i32) bool {
    const r = c.region;
    const us: i32 = p.side >> 3;
    if (p.en_passant != NO_SQUARE) {
        return true;
    }
    if (left >= 2 and ((c.pushes[0] | c.pushes[1]) != 0 or c.pawn_takes[0] or c.pawn_takes[1])) {
        return true;
    }
    if ((c.pushes[at(us)] & ~occupied(p)) != 0 or c.pawn_takes[at(us)]) {
        return true;
    }
    var by_2: i32 = 0;
    while (by_2 < 2) : (by_2 += 1) {
        // the moves of the side that takes, and those of the other one before the last of them
        const most: i32 = if (by_2 == us) (left + 1) >> 1 else left >> 1;
        const other: i32 = if (by_2 == us) most - 1 else most;
        if (most < 1) {
            continue;
        }
        const mater: bool = (by_2 << 3) == r.mater;
        var met: u64 = 0; // where a man worth taking may stand by then
        const men_taken: i32 = if (mater) c.helpers else c.mater_men;
        const men_taking: i32 = if (mater) c.mater_men else c.helpers;
        var j: i32 = 0;
        while (j < men_taken) : (j += 1) {
            const index: i32 = if (mater) c.helper_index[at(j)] else c.mater_index[at(j)];
            const sq: i32 = if (mater) c.helper_square[at(j)] else c.mater_square[at(j)];
            if (index != MATER_KING and c.victim[at((if (by_2 == 0) WHITE else BLACK) | index)]) {
                met |= r.reach[at((index * 64 + sq) * LEVELS + other)];
            }
        }
        if ((met & c.pawns_hit[at(by_2)]) != 0) {
            return true;
        }
        var j_2: i32 = 0;
        while (j_2 < men_taking) : (j_2 += 1) {
            const index_2: i32 = if (mater) c.mater_index[at(j_2)] else c.helper_index[at(j_2)];
            const sq_2: i32 = if (mater) c.mater_square[at(j_2)] else c.helper_square[at(j_2)];
            const row: i32 = index_2 * 64 + sq_2;
            if ((r.reach[at(row * LEVELS + most)] & met & ~bit(sq_2)) != 0 or (r.hits[at(row * LEVELS + most - 1)] & c.prey[at(by_2)]) != 0) {
                return true;
            }
        }
        if (!mater) {
            if ((r.reach[at(c.king * LEVELS + most)] & met & ~bit(c.king)) != 0 or (r.hits[at(c.king * LEVELS + most - 1)] & c.prey[at(by_2)]) != 0) {
                return true;
            }
        }
    }
    return false;
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
fn inTime(c: *Clock, p: *const Position, left: i32) bool {
    const r = c.region;
    var mater: u64 = men(p, r.mater) & ~men(p, r.mater | PAWN);
    var others: u64 = men(p, r.mater ^ WHITE) & ~men(p, (r.mater ^ WHITE) | PAWN);
    c.mater_men = 0;
    while (mater != 0) {
        const sq: i32 = lsb(mater);
        var kind: i32 = @as(i32, p.board[at(sq)]) & 7;
        mater &= mater -% 1;
        if (kind == KING) {
            kind = MATER_KING;
        }
        if (!rowsMade(r, kind * 64 + sq)) {
            makeRows(r, kind, sq);
        }
        c.mater_index[at(c.mater_men)] = kind;
        c.mater_square[at(c.mater_men)] = sq;
        c.mater_men += 1;
    }
    c.helpers = 0;
    while (others != 0) {
        const sq_2: i32 = lsb(others);
        var kind_2: i32 = @as(i32, p.board[at(sq_2)]) & 7;
        others &= others -% 1;
        if (kind_2 == KING) {
            kind_2 = OTHER_KING;
        }
        if (!rowsMade(r, kind_2 * 64 + sq_2)) {
            makeRows(r, kind_2, sq_2);
        }
        if (kind_2 == OTHER_KING) {
            c.king = sq_2;
            continue;
        }
        c.helper_index[at(c.helpers)] = kind_2;
        c.helper_square[at(c.helpers)] = sq_2;
        c.helpers += 1;
    }
    return exitInTime(c, p, left) or mateInTime(c, p, left);
}

// Does taking this man leave the mater without the material to mate?
fn deadWithout(p: *const Position, mater: i32, man: i32) bool {
    var q: i32 = count(men(p, mater | QUEEN));
    var r: i32 = count(men(p, mater | ROOK));
    var b: i32 = count(men(p, mater | BISHOP));
    var n: i32 = count(men(p, mater | KNIGHT));
    var pawns: i32 = count(men(p, mater | PAWN));
    var others: i32 = count(men(p, mater ^ WHITE)) - 1;
    if ((man & WHITE) != mater) {
        others -= 1;
    } else if ((man & 7) == PAWN) {
        pawns -= 1;
    } else if ((man & 7) == KNIGHT) {
        n -= 1;
    } else if ((man & 7) == BISHOP) {
        b -= 1;
    } else if ((man & 7) == ROOK) {
        r -= 1;
    } else {
        q -= 1;
    }
    if (q + r + b + n + pawns == 0) {
        return true;
    }
    return pawns == 0 and q + r == 0 and b + n <= 1 and others == 0;
}

// Gets the clock ready for a search from p.
fn clockOpen(c: *Clock, p: *const Position, mater: i32, left: i32) void {
    const wp: u64 = men(p, WHITE | PAWN);
    const bp: u64 = men(p, BLACK | PAWN);
    const pawns: u64 = wp | bp;
    const other: i32 = mater ^ WHITE;
    const helpers: i32 = count(men(p, other) & ~men(p, other | PAWN)) - 1;
    const depth: i32 = (left + 1) >> 1;
    const r = &c.regions[at(mater >> 3)];
    if (!r.started) {
        regionStart(r);
    }
    c.region = r;
    if (r.mater != mater or r.wp != wp or r.bp != bp or r.depth < depth) {
        regionOpen(r, wp, bp, mater, helpers, depth);
    } else if (r.helpers != helpers) {
        r.helpers = helpers;
        forgetPlaces(r);
    }
    var i: i32 = 0;
    while (i < 2) : (i += 1) {
        const white: bool = i == 1;
        const own: u64 = if (white) wp else bp;
        const enemies: u64 = if (white) bp else wp;
        const enemy_pawn: i32 = if (white) BLACK | PAWN else WHITE | PAWN;
        const worth: bool = enemies != 0 and !deadWithout(p, mater, enemy_pawn);
        c.pushes[at(i)] = ahead(own, white) & ~pawns;
        c.pawns_hit[at(i)] = pawnHits(own, white);
        c.prey[at(i)] = if (worth) enemies else 0;
        c.pawn_takes[at(i)] = (c.pawns_hit[at(i)] & c.prey[at(i)]) != 0;
        var kind: i32 = QUEEN;
        while (kind <= BISHOP) : (kind += 1) {
            const man: i32 = (i << 3) | kind;
            c.victim[at(man)] = men(p, man) != 0 and !deadWithout(p, mater, man);
        }
    }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
pub const DOMINO_PLIES: i32 = 3;
pub const DOMINO_MOVES: i32 = 10;
pub const DEEP_PLIES: i32 = 9;
pub const DEEP_MOVES: i32 = 5000;
pub const RULE_MOVES: i32 = 200000;
pub const MAX_DEPTH: i32 = 48;

// What a proof rests on, or why there is none.
pub const MATERIAL: i32 = 0;
pub const LOCK: i32 = 1;
pub const DOMINO: i32 = 2;
pub const STUCK: i32 = 3;
pub const DEEP: i32 = 4;
pub const RULES: i32 = 5;
pub const MATE: i32 = 6;
pub const HORIZON: i32 = 7;
pub const BUDGET: i32 = 8;
pub const NOTHING: i32 = 9;
pub const REASON_NAMES = [_][]const u8{
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", "",
};

// The memory of the searches; one is enough for any number of them, one after another.
pub const Search = struct {
    position: Position = .{},
    code: [4]u64 = @splat(0), // of the position a search stands at
    seen: PositionSet = .{},
    flagged: i32 = 0, // one side: the search's budget left and why it failed
    budget: i32 = 0,
    failure: i32 = 0,
    budgets: [2]i32 = @splat(0), // both sides at once: the same for each, and the sides whose search failed
    failures: [2]i32 = @splat(0),
    dead: i32 = 0,
    drawn: PositionSet = .{}, // the positions where the repetition rule ends the game
    use_drawn: bool = false, // are there any; does the search running now stop at them
    heed_drawn: bool = false,
    clock: Clock = .{},
    rule_position: Position = .{}, // the search under a move rule
    rule_seen: PositionSet = .{}, // positions met, with their clocks; exits proven
    rule_dead: PositionSet = .{},
    rule_targets: [768]u64 = @splat(0),
    rule_from: [768]i32 = @splat(0),
    rule_flagged: i32 = 0,
    rule_budget: i32 = 0,
    rule_failure: i32 = 0,
    move_rule: i32 = 0,
    bounded: bool = false, // no castling rights left
    moves: i32 = 0, // the moves played for the last answer
};

// The static tests that a move can change, asked after it while no en passant square stands.
inline fn testsAfter(p: *const Position, checked: bool, kind: i32, to: i32, flags: i32) i32 {
    const capture: bool = (@as(i32, p.board[at(to)]) != 0 and (flags & FLAG_CASTLE) == 0) or (flags & FLAG_EN_PASSANT) != 0;
    var tests: i32 = if (capture or (flags & FLAG_PROMOTION) != 0) TEST_MATERIAL else 0;
    if (capture or kind == PAWN or p.en_passant != NO_SQUARE or checked) {
        tests |= TEST_LOCK;
    }
    return tests;
}

fn fails(s: *Search, why: i32) bool {
    s.failure = why;
    return false;
}

fn domino(s: *Search, depth: i32, tests: i32) bool {
    const p = &s.position;
    writeCode(p, &s.code, 0);
    if (s.heed_drawn and setHas(&s.drawn, &s.code, 0)) {
        return true; // the repetition rule ends the game
    }
    if (setPut(&s.seen, &s.code, 0, 0) >= 0) {
        return true; // met before: looked at there
    }
    if (tests != 0 and staticTests(p, askBit(s.flagged), tests) != 0) {
        return true;
    }
    if (depth == 0) {
        const stands: i32 = standing(p);
        if (stands == PLAYING) {
            return fails(s, HORIZON);
        }
        return if (stands == MATED and p.side == s.flagged) fails(s, MATE) else true;
    }
    var c: Context = undefined;
    look(p, &c);
    const checked: bool = c.checks > 0 and pawnCheck(p);
    var any: bool = false;
    var own: u64 = men(p, p.side) & ~stuckPawns(p);
    while (own != 0) {
        const from: i32 = lsb(own);
        const kind: i32 = @as(i32, p.board[at(from)]) & 7;
        var targets: u64 = targetsOf(p, from, &c);
        own &= own -% 1;
        if (targets != 0) {
            any = true;
        }
        while (targets != 0) {
            const to: i32 = lsb(targets);
            const flags: i32 = flagsOf(p, kind, from, to);
            const choices: i32 = @as(i32, if ((flags & FLAG_PROMOTION) != 0) 4 else 1);
            const next: i32 = testsAfter(p, checked, kind, to, flags);
            targets &= targets -% 1;
            var i: i32 = 0;
            while (i < choices) : (i += 1) {
                if (s.budget <= 0) {
                    return fails(s, BUDGET);
                }
                s.budget -= 1;
                const undo: u64 = make(p, from | (to << 6) | (flags << 12), @as(i32, PROMOTIONS[at(i)]));
                const ok: bool = domino(s, depth - 1, if (p.en_passant == NO_SQUARE) next else 0);
                unmake(p, undo);
                if (!ok) {
                    return false;
                }
            }
        }
    }
    return if (!any and p.side == s.flagged and c.checks > 0) fails(s, MATE) else true;
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
fn run(s: *Search, flagged: i32, plies: i32, budget: i32) bool {
    setClear(&s.seen);
    s.flagged = flagged;
    s.budget = budget;
    s.failure = NOTHING;
    return domino(s, plies, 0);
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
fn failBoth(s: *Search, sides: i32, why: i32) void {
    const m: i32 = sides & ~s.dead;
    if ((m & ASK_WHITE) != 0) {
        s.failures[0] = why;
    }
    if ((m & ASK_BLACK) != 0) {
        s.failures[1] = why;
    }
    s.dead |= m;
}

// One more move for the sides in live: those that can pay for it.
inline fn pay(s: *Search, live: i32) i32 {
    var spent: i32 = 0;
    var i: i32 = 0;
    while (i < 2) : (i += 1) {
        if (((live >> by5(i)) & 1) == 0) {
            continue;
        }
        if (s.budgets[at(i)] <= 0) {
            spent |= @as(i32, 1) << by5(i);
        } else {
            s.budgets[at(i)] -= 1;
        }
    }
    if (spent != 0) {
        failBoth(s, spent, BUDGET);
    }
    return live & ~spent;
}

fn dominoBoth(s: *Search, depth: i32, live_in: i32, tests: i32) void {
    var live = live_in;
    const p = &s.position;
    writeCode(p, &s.code, 0);
    const met: i32 = setPut(&s.seen, &s.code, 0, live);
    if (met >= 0) {
        live &= ~met;
        if (live == 0) {
            return;
        }
        setTag(&s.seen, &s.code, 0, met | live);
    }
    if (tests != 0) {
        live &= ~staticTests(p, live, tests);
    }
    if (live == 0) {
        return;
    }
    const mated: i32 = askBit(p.side);
    if (depth == 0) {
        const stands: i32 = standing(p);
        if (stands == PLAYING) {
            failBoth(s, live, HORIZON);
        } else if (stands == MATED) {
            failBoth(s, live & mated, MATE);
        }
        return;
    }
    var c: Context = undefined;
    look(p, &c);
    const checked: bool = c.checks > 0 and pawnCheck(p);
    var any: bool = false;
    var own: u64 = men(p, p.side) & ~stuckPawns(p);
    while (own != 0) {
        const from: i32 = lsb(own);
        const kind: i32 = @as(i32, p.board[at(from)]) & 7;
        var targets: u64 = targetsOf(p, from, &c);
        own &= own -% 1;
        if (targets != 0) {
            any = true;
        }
        while (targets != 0) {
            const to: i32 = lsb(targets);
            const flags: i32 = flagsOf(p, kind, from, to);
            const choices: i32 = @as(i32, if ((flags & FLAG_PROMOTION) != 0) 4 else 1);
            const next: i32 = testsAfter(p, checked, kind, to, flags);
            targets &= targets -% 1;
            var i: i32 = 0;
            while (i < choices) : (i += 1) {
                live = pay(s, live);
                if (live == 0) {
                    return;
                }
                const undo: u64 = make(p, from | (to << 6) | (flags << 12), @as(i32, PROMOTIONS[at(i)]));
                dominoBoth(s, depth - 1, live, if (p.en_passant == NO_SQUARE) next else 0);
                unmake(p, undo);
                live &= ~s.dead;
                if (live == 0) {
                    return;
                }
            }
        }
    }
    if (!any and c.checks > 0) {
        failBoth(s, live & mated, MATE);
    }
}

// Of the sides in ask, those the searches from p prove.
fn runBoth(s: *Search, p: *const Position, ask: i32, plies: i32, budget: i32) i32 {
    copyPosition(&s.position, p);
    if (ask == ASK_WHITE or ask == ASK_BLACK) {
        const proven: bool = run(s, if (ask == ASK_WHITE) WHITE else BLACK, plies, budget);
        s.failures[at(ask >> 1)] = s.failure;
        return if (proven) ask else 0;
    }
    setClear(&s.seen);
    s.budgets[0] = budget;
    s.budgets[1] = budget;
    s.failures[0] = NOTHING;
    s.failures[1] = NOTHING;
    s.dead = 0;
    dominoBoth(s, plies, ask, 0);
    return ask & ~s.dead;
}

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
fn exitIsDead(s: *Search) bool {
    const p = &s.rule_position;
    const flagged: i32 = s.rule_flagged;
    writeCode(p, &s.code, 0);
    if (setHas(&s.rule_dead, &s.code, 0)) {
        return true;
    }
    var proven: bool = staticTests(p, askBit(flagged), TEST_BOTH) != 0 or stalematedSide(p, flagged);
    if (!proven) {
        copyPosition(&s.position, p);
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
        s.rule_budget -= DOMINO_MOVES - s.budget;
        if (!proven and s.failure != MATE) {
            proven = stuckMater(p, flagged);
            if (!proven) {
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
                s.rule_budget -= DEEP_MOVES - s.budget;
            }
        }
    }
    if (!proven) {
        return false;
    }
    writeCode(p, &s.code, 0);
    _ = setPut(&s.rule_dead, &s.code, 0, 0);
    return true;
}

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
fn ruleMove(s: *Search, ply: i32, move: i32, is_exit: bool) bool {
    const p = &s.rule_position;
    const choices: i32 = @as(i32, if (((move >> 12) & FLAG_PROMOTION) != 0) 4 else 1);
    var i: i32 = 0;
    while (i < choices) : (i += 1) {
        if (s.rule_budget <= 0) {
            s.rule_failure = BUDGET;
            return true;
        }
        s.rule_budget -= 1;
        const undo: u64 = make(p, move, @as(i32, PROMOTIONS[at(i)]));
        var hit: bool = false;
        if (p.side == s.rule_flagged and inCheck(p) and standing(p) == MATED) {
            s.rule_failure = MATE;
            hit = true;
        } else if (!is_exit) {
            hit = ruleHits(s, ply + 1);
        } else if (!exitIsDead(s)) {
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
fn ruleHits(s: *Search, ply: i32) bool {
    const p = &s.rule_position;
    writeCode(p, &s.code, 0);
    if (s.use_drawn and setHas(&s.drawn, &s.code, 0)) {
        return false;
    }
    const met: i32 = setPut(&s.rule_seen, &s.code, 0, p.halfmove);
    if (met >= 0) { // met before: again only with a lower clock
        if (met <= p.halfmove) {
            return false;
        }
        setTag(&s.rule_seen, &s.code, 0, p.halfmove);
    }
    const left: i32 = s.move_rule - p.halfmove;
    if (left <= 0) {
        return false;
    }
    if (s.bounded and !inTime(&s.clock, p, left)) {
        return false;
    }
    var c: Context = undefined;
    look(p, &c);
    var n: i32 = 16 * ply;
    var own: u64 = men(p, p.side) & ~stuckPawns(p);
    const enemies: u64 = men(p, p.side ^ WHITE);
    while (own != 0) {
        const from: i32 = lsb(own);
        own &= own -% 1;
        s.rule_from[at(n)] = from;
        s.rule_targets[at(n)] = targetsOf(p, from, &c);
        n += 1;
    }
    var i: i32 = 16 * ply;
    while (i < n) : (i += 1) {
        const from_2: i32 = s.rule_from[at(i)];
        const kind: i32 = @as(i32, p.board[at(from_2)]) & 7;
        var targets: u64 = if (kind == PAWN) s.rule_targets[at(i)] else s.rule_targets[at(i)] & enemies;
        while (targets != 0) {
            const to: i32 = lsb(targets);
            targets &= targets -% 1;
            if (ruleMove(s, ply, from_2 | (to << 6) | (flagsOf(p, kind, from_2, to) << 12), true)) {
                return true;
            }
        }
    }
    var i_2: i32 = 16 * ply;
    while (i_2 < n) : (i_2 += 1) {
        const from_3: i32 = s.rule_from[at(i_2)];
        const kind_2: i32 = @as(i32, p.board[at(from_3)]) & 7;
        var targets_2: u64 = if (kind_2 == PAWN) 0 else s.rule_targets[at(i_2)] & ~enemies;
        while (targets_2 != 0) {
            const to_2: i32 = lsb(targets_2);
            targets_2 &= targets_2 -% 1;
            if (ruleMove(s, ply, from_3 | (to_2 << 6) | (flagsOf(p, kind_2, from_3, to_2) << 12), false)) {
                return true;
            }
        }
    }
    return false;
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
fn runRules(s: *Search, p: *const Position, flagged: i32, move_rule: i32, first: i32) bool {
    var proven: bool = false;
    if (move_rule > 0 and p.halfmove + MAX_LEFT >= move_rule) {
        const stands: i32 = standing(p);
        copyPosition(&s.rule_position, p);
        setClear(&s.rule_seen);
        setClear(&s.rule_dead);
        s.rule_flagged = flagged;
        s.rule_budget = RULE_MOVES;
        s.rule_failure = NOTHING;
        s.move_rule = move_rule;
        s.bounded = p.castling == 0;
        if (stands != PLAYING) {
            proven = p.side != flagged or stands == STALEMATED;
            if (!proven) {
                s.rule_failure = MATE;
            }
        } else {
            clockOpen(&s.clock, p, flagged ^ WHITE, move_rule - p.halfmove);
            proven = !ruleHits(s, 0);
        }
        s.moves += RULE_MOVES - (if (s.rule_budget > 0) s.rule_budget else 0);
        s.failure = s.rule_failure;
    } else if (s.use_drawn) {
        const budget: i32 = if (first == MATE) DOMINO_MOVES else DEEP_MOVES;
        copyPosition(&s.position, p);
        s.heed_drawn = true;
        proven = run(s, flagged, DEEP_PLIES, budget);
        s.heed_drawn = false;
        s.moves += budget - s.budget;
    }
    return proven;
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
pub const Proof = struct {
    proven: bool,
    reason: i32,
    moves: i32,
};

fn answer(s: *const Search, proven: bool, reason: i32) Proof {
    var a: Proof = undefined;
    a.proven = proven;
    a.reason = reason;
    a.moves = s.moves;
    return a;
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
pub fn cannotBeMated(s: *Search, p: *const Position, white: bool, move_rule: i32) Proof {
    const flagged: i32 = if (white) WHITE else BLACK;
    s.moves = 0;
    if (materialTest(p, flagged)) {
        return answer(s, true, MATERIAL);
    }
    if (lockTest(p, askBit(flagged)) != 0) {
        return answer(s, true, LOCK);
    }
    if (stalematedSide(p, flagged)) {
        return answer(s, true, LOCK);
    }
    copyPosition(&s.position, p);
    var proven: bool = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s.moves = DOMINO_MOVES - s.budget;
    if (proven) {
        return answer(s, true, DOMINO);
    }
    const first: i32 = s.failure;
    if (first != MATE) {
        if (stuckMater(p, flagged)) {
            return answer(s, true, STUCK);
        }
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
        s.moves += DEEP_MOVES - s.budget;
        if (proven) {
            return answer(s, true, DEEP);
        }
    }
    s.use_drawn = false;
    proven = runRules(s, p, flagged, move_rule, first);
    if (proven) {
        return answer(s, true, RULES);
    }
    return answer(s, false, s.failure);
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
pub const READ: i32 = 0;
pub const SYNTAX: i32 = 1;
pub const KINGS: i32 = 2;
pub const PAWN_RANK: i32 = 3;
pub const OPPONENT_IN_CHECK: i32 = 4;
pub const PAWNS: i32 = 5;
pub const PIECES: i32 = 6;
pub const PROMOTED: i32 = 7;
pub const CAPTURES: i32 = 8;
pub const CHECKS: i32 = 9;
const FEN_ERRORS = [_][]const u8{
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks",
};

// Puts a man (or 0) on a square and returns the one that was there.
fn put(p: *Position, sq: i32, man: i32) i32 {
    const before: i32 = @as(i32, p.board[at(sq)]);
    if (before != 0) {
        p.bb[at(before)] ^= bit(sq);
        p.bb[at(before & WHITE)] ^= bit(sq);
    }
    if (man != 0) {
        p.bb[at(man)] |= bit(sq);
        p.bb[at(man & WHITE)] |= bit(sq);
    }
    p.board[at(sq)] = @intCast(man);
    return before;
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
inline fn beyond(n: i32, start: i32) i32 {
    return if (n > start) n - start else 0;
}

fn materialProblem(p: *const Position) i32 {
    var i: i32 = 0;
    while (i < 2) : (i += 1) {
        const us: i32 = if (i == 0) WHITE else BLACK;
        const pawns: i32 = count(men(p, us | PAWN));
        const bishops: u64 = men(p, us | BISHOP);
        const extra: i32 = beyond(count(men(p, us | QUEEN)), 1) + beyond(count(men(p, us | ROOK)), 2) + beyond(count(men(p, us | KNIGHT)), 2) + beyond(count(bishops & DARK_SQUARES), 1) + beyond(count(bishops & ~DARK_SQUARES), 1);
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
    var fewest: [9]i32 = undefined; // [j]: the fewest file changes for the pawns so far, from the first j starting files
    var i_2: i32 = 0;
    while (i_2 < 2) : (i_2 += 1) {
        const us_2: i32 = if (i_2 == 0) WHITE else BLACK;
        const pawns_2: u64 = men(p, us_2 | PAWN);
        var pawn_file: u64 = FILE_A;
        if ((north(fillNorth(pawns_2, ALL)) & pawns_2) == 0) {
            continue; // no two on one file: each may have stayed on its own
        }
        var j: i32 = 0;
        while (j < 9) : (j += 1) {
            fewest[at(j)] = 0;
        }
        var file: i32 = 0;
        while (file < 8) : (file += 1) {
            const n: i32 = count(pawns_2 & pawn_file);
            pawn_file = pawn_file << 1;
            var one: i32 = 0;
            while (one < n) : (one += 1) {
                var left: i32 = fewest[0];
                fewest[0] = 99;
                var j_2: i32 = 1;
                while (j_2 < 9) : (j_2 += 1) {
                    const away: i32 = if (file > j_2 - 1) file - (j_2 - 1) else j_2 - 1 - file;
                    const here: i32 = left + away;
                    left = fewest[at(j_2)];
                    fewest[at(j_2)] = if (here < fewest[at(j_2 - 1)]) here else fewest[at(j_2 - 1)];
                }
            }
        }
        if (fewest[8] > 16 - count(men(p, us_2 ^ WHITE))) {
            return CAPTURES;
        }
    }
    return READ;
}

// The men that check the king on `king`, of colour by.
fn checkers(p: *const Position, king: i32, by_2: i32) u64 {
    const occ: u64 = occupied(p);
    const queens: u64 = men(p, by_2 | QUEEN);
    return ((if (by_2 == WHITE) black_pawn_from[at(king)] else white_pawn_from[at(king)]) & men(p, by_2 | PAWN)) | (knight_from[at(king)] & men(p, by_2 | KNIGHT)) | (rookFrom(king, occ) & (men(p, by_2 | ROOK) | queens)) | (bishopFrom(king, occ) & (men(p, by_2 | BISHOP) | queens));
}

// Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
fn safeWith(p: *Position, a: i32, man_a: i32, b: i32, man_b: i32, c: i32, man_c: i32) bool {
    const old_a: i32 = put(p, a, man_a);
    const old_b: i32 = put(p, b, man_b);
    const old_c: i32 = if (c >= 0) put(p, c, man_c) else 0;
    const safe: bool = !inCheck(p);
    if (c >= 0) {
        _ = put(p, c, old_c);
    }
    _ = put(p, b, old_b);
    _ = put(p, a, old_a);
    return safe;
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
fn answersAll(king: i32, checking: u64, s: i32, filled: u64) bool {
    var rest: u64 = checking & ~bit(s);
    while (rest != 0) {
        if ((between[at((king << 6) | lsb(rest))] & filled) == 0) {
            return false;
        }
        rest &= rest -% 1;
    }
    return true;
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
fn checkExplained(p: *Position, en_passant: i32, quiet: bool) bool {
    const side: i32 = p.side;
    const mover: i32 = side ^ WHITE;
    const king: i32 = kingSquare(p, side);
    const white: bool = mover == WHITE;
    const up: i32 = @as(i32, if (white) 8 else -8);
    const first: i32 = @as(i32, if (white) 0 else 7);
    if (en_passant != NO_SQUARE) {
        return safeWith(p, en_passant - up, mover | PAWN, en_passant + up, 0, -1, 0);
    }
    const checking: u64 = checkers(p, king, mover);
    var all: u64 = men(p, mover);
    const empty: u64 = ~occupied(p);
    // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    // pawn that promoted: each only if one is missing
    const missing: bool = count(men(p, side)) < 16;
    const passant: bool = missing and count(men(p, side | PAWN)) < 8;
    const promoted: bool = count(men(p, mover | PAWN)) < 8;
    const taken: i32 = if (missing and !quiet) side | KNIGHT else 0;
    while (all != 0) {
        const s: i32 = lsb(all);
        const man: i32 = @as(i32, p.board[at(s)]);
        const kind: i32 = man & 7;
        const file: i32 = s & 7;
        const rank: i32 = if (white) s >> 3 else 7 - (s >> 3);
        const one: i32 = s - up;
        all &= all -% 1;
        // a pawn's advance or capture
        if (!quiet and (if (kind == PAWN) rank >= 2 else promoted and kind != KING and rank == 7)) {
            const free: bool = (empty & bit(one)) != 0;
            if (free and answersAll(king, checking, s, bit(one)) and safeWith(p, one, mover | PAWN, s, 0, -1, 0)) {
                return true;
            }
            if (free and kind == PAWN and rank == 3 and (empty & bit(one - up)) != 0 and answersAll(king, checking, s, bit(one - up)) and safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
                return true;
            }
            var side_step: i32 = -1;
            while (side_step <= 1) : (side_step += 2) {
                const x: i32 = one + side_step;
                if (file + side_step < 0 or file + side_step > 7 or (empty & bit(x)) == 0) {
                    continue;
                }
                if (taken != 0 and answersAll(king, checking, s, bit(x)) and safeWith(p, x, mover | PAWN, s, taken, -1, 0)) {
                    return true;
                }
                if (kind == PAWN and passant and rank == 5 and free and answersAll(king, checking, s, bit(x) | bit(one)) and safeWith(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
                    return true;
                }
            }
        }
        if (kind == PAWN) {
            continue;
        }
        var from: u64 = king_from[at(s)]; // a piece's move
        if (kind == KNIGHT) {
            from = knight_from[at(s)];
        }
        if (kind == BISHOP) {
            from = bishopFrom(s, occupied(p));
        }
        if (kind == ROOK) {
            from = rookFrom(s, occupied(p));
        }
        if (kind == QUEEN) {
            from = rookFrom(s, occupied(p)) | bishopFrom(s, occupied(p));
        }
        from &= empty;
        while (from != 0) {
            const x_2: i32 = lsb(from);
            from &= from -% 1;
            if (answersAll(king, checking, s, bit(x_2)) and safeWith(p, x_2, man, s, taken, -1, 0)) {
                return true;
            }
        }
        if (kind == KING and rank == 0 and (file == 2 or file == 6)) { // castling, from any two files
            const rook: i32 = if (file == 6) s - 1 else s + 1;
            if (@as(i32, p.board[at(rook)]) != (mover | ROOK)) {
                continue;
            }
            var king_file: i32 = 1;
            while (king_file < 7) : (king_file += 1) {
                var rook_file: i32 = 0;
                while (rook_file < 8) : (rook_file += 1) {
                    const a: i32 = 8 * first + king_file;
                    const b: i32 = 8 * first + rook_file;
                    if (rook_file == king_file or (file == 6) != (rook_file > king_file)) {
                        continue;
                    }
                    if (((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0) {
                        continue;
                    }
                    if (!answersAll(king, checking, rook, bit(a) | bit(b))) {
                        continue;
                    }
                    _ = put(p, s, 0);
                    _ = put(p, rook, 0);
                    _ = put(p, a, man);
                    _ = put(p, b, mover | ROOK);
                    const safe: bool = !inCheck(p);
                    _ = put(p, a, 0);
                    _ = put(p, b, 0);
                    _ = put(p, s, man);
                    _ = put(p, rook, mover | ROOK);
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
fn manOf(letter: i32) i32 {
    const small: i32 = letter | 32;
    const colour: i32 = if (letter == small) BLACK else WHITE;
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
fn readCastling(p: *Position, text: []const u8, from: i32, to: i32) void {
    var king_file: i32 = -1;
    var rook_files: [2]i32 = undefined;
    rook_files[0] = -1;
    rook_files[1] = -1;
    p.castling = 0;
    var i: i32 = from;
    while (i < to) : (i += 1) {
        const letter: i32 = @as(i32, text[at(i)]) | 32;
        const white: bool = letter != @as(i32, text[at(i)]);
        const us: i32 = if (white) WHITE else BLACK;
        const first: i32 = @as(i32, if (white) 0 else 56);
        const king: i32 = kingSquare(p, us) - first;
        var file: i32 = -1;
        if (@as(i32, text[at(i)]) == '-' or king < 0 or king > 7) {
            continue;
        }
        const rooks: u64 = men(p, us | ROOK);
        if (letter == 'k') {
            var f: i32 = king + 1;
            while (f < 8) : (f += 1) {
                if ((rooks & bit(first + f)) != 0) {
                    file = f;
                }
            }
        } else if (letter == 'q') {
            var f_2: i32 = king - 1;
            while (f_2 >= 0) : (f_2 -= 1) {
                if ((rooks & bit(first + f_2)) != 0) {
                    file = f_2;
                }
            }
        } else if (letter >= 'a' and letter <= 'h' and (rooks & bit(first + letter - 'a')) != 0) {
            file = letter - 'a';
        }
        if (file < 0) {
            continue;
        }
        const wing: i32 = @as(i32, if (file > king) 0 else 1);
        if ((king_file >= 0 and king_file != king) or (rook_files[at(wing)] >= 0 and rook_files[at(wing)] != file)) {
            continue;
        }
        king_file = king;
        rook_files[at(wing)] = file;
        const right: i32 = @as(i32, if (white) 0 else 2) + wing;
        p.castling |= @as(i32, 1) << by5(right);
        p.castling_rook[at(right)] = @intCast(first + file);
    }
    var sq: i32 = 0;
    while (sq < 64) : (sq += 1) {
        p.rights_at[at(sq)] = 0;
    }
    if (king_file >= 0) {
        p.rights_at[at(king_file)] = 3;
        p.rights_at[at(56 + king_file)] = 12;
    }
    var wing_2: i32 = 0;
    while (wing_2 < 2) : (wing_2 += 1) {
        if (rook_files[at(wing_2)] < 0) {
            continue;
        }
        p.rights_at[at(rook_files[at(wing_2)])] = @intCast(@as(i32, 1) << by5(wing_2));
        p.rights_at[at(56 + rook_files[at(wing_2)])] = @intCast(@as(i32, 4) << by5(wing_2));
    }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
fn readNumber(text: []const u8, from: i32, to: i32) i32 {
    var n: i32 = 0;
    if (to == from + 1 and @as(i32, text[at(from)]) == '-') {
        return 0;
    }
    var i: i32 = from;
    while (i < to) : (i += 1) {
        if (@as(i32, text[at(i)]) < '0' or @as(i32, text[at(i)]) > '9') {
            return -1;
        }
        n = 10 * n + (@as(i32, text[at(i)]) - '0');
        if (n > 9999) {
            n = 9999;
        }
    }
    return n;
}

fn castlingLetter(letter: i32) bool {
    const small: i32 = letter | 32;
    return (small >= 'a' and small <= 'h') or small == 'k' or small == 'q';
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
fn readFenBytes(p: *Position, text: []const u8, n: i32, strict: bool) i32 {
    var start: [6]i32 = undefined;
    var end: [6]i32 = undefined;
    var fields: i32 = 0;
    var i: i32 = 0;
    buildTables();
    var f: i32 = 0; // the fields; those after the side to move may be missing
    while (f < 6) : (f += 1) {
        start[at(f)] = 0;
        end[at(f)] = 0;
    }
    while (i < n and fields < 6) {
        while (i < n and (@as(i32, text[at(i)]) == ' ' or (@as(i32, text[at(i)]) >= 9 and @as(i32, text[at(i)]) <= 13))) {
            i += 1;
        }
        if (i == n) {
            break;
        }
        start[at(fields)] = i;
        while (i < n and @as(i32, text[at(i)]) != ' ' and (@as(i32, text[at(i)]) < 9 or @as(i32, text[at(i)]) > 13)) {
            i += 1;
        }
        end[at(fields)] = i;
        fields += 1;
    }
    if (fields < 2) {
        return SYNTAX;
    }
    // the board
    var k: i32 = 0;
    while (k < 16) : (k += 1) {
        p.bb[at(k)] = 0;
    }
    var sq: i32 = 0;
    while (sq < 64) : (sq += 1) {
        p.board[at(sq)] = 0;
    }
    var rank: i32 = 7;
    var file: i32 = 0;
    var k_2: i32 = start[0];
    while (k_2 < end[0]) : (k_2 += 1) {
        const letter: i32 = @as(i32, text[at(k_2)]);
        if (letter == '/') {
            if (file != 8 or rank == 0) {
                return SYNTAX;
            }
            rank -= 1;
            file = 0;
        } else if (letter >= '1' and letter <= '8') {
            file += letter - '0';
        } else {
            const man: i32 = manOf(letter);
            if (man == 0 or file > 7) {
                return SYNTAX;
            }
            _ = put(p, 8 * rank + file, man);
            file += 1;
        }
    }
    if (file != 8 or rank != 0) {
        return SYNTAX;
    }
    // the other fields
    if (end[1] - start[1] != 1 or (@as(i32, text[at(start[1])]) != 'w' and @as(i32, text[at(start[1])]) != 'b')) {
        return SYNTAX;
    }
    const white: bool = @as(i32, text[at(start[1])]) == 'w';
    const rights: bool = end[2] - start[2] > 1 or (fields > 2 and @as(i32, text[at(start[2])]) != '-');
    if (rights) {
        var k_3: i32 = start[2];
        while (k_3 < end[2]) : (k_3 += 1) {
            if (!castlingLetter(@as(i32, text[at(k_3)]))) {
                return SYNTAX;
            }
        }
    }
    var square: i32 = NO_SQUARE;
    if (end[3] - start[3] == 2) {
        const f_2: i32 = @as(i32, text[at(start[3])]) - 'a';
        const r: i32 = @as(i32, text[at(start[3] + 1)]) - '1';
        if (!onBoard(f_2, r)) {
            return SYNTAX;
        }
        square = 8 * r + f_2;
    } else if (fields > 3 and (end[3] - start[3] != 1 or @as(i32, text[at(start[3])]) != '-')) {
        return SYNTAX;
    }
    p.side = if (white) WHITE else BLACK;
    p.en_passant = NO_SQUARE;
    p.halfmove = readNumber(text, start[4], end[4]);
    if (p.halfmove < 0 or readNumber(text, start[5], end[5]) < 0) {
        return SYNTAX;
    }
    if (count(men(p, WHITE | KING)) != 1 or count(men(p, BLACK | KING)) != 1) {
        return KINGS;
    }
    if (((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0) {
        return PAWN_RANK;
    }
    readCastling(p, text, start[2], end[2]);
    // the en passant square stands only behind a pawn that has just advanced two squares
    const up: i32 = @as(i32, if (white) 8 else -8);
    if (square != NO_SQUARE) {
        const stands: bool = (square >> 3) == @as(i32, if (white) 5 else 2) and p.halfmove == 0 and @as(i32, p.board[at(square)]) == 0;
        if (!stands or @as(i32, p.board[at(square + up)]) != 0 or @as(i32, p.board[at(square - up)]) != ((p.side ^ WHITE) | PAWN)) {
            square = NO_SQUARE;
        }
    }
    if (attackedBy(p, kingSquare(p, p.side ^ WHITE), p.side, occupied(p))) {
        return OPPONENT_IN_CHECK;
    }
    if (strict) {
        const problem: i32 = materialProblem(p);
        if (problem != READ) {
            return problem;
        }
        if (square != NO_SQUARE and !checkExplained(p, square, false)) {
            square = NO_SQUARE;
        }
        if (square == NO_SQUARE and inCheck(p) and (p.halfmove == 0 or !checkExplained(p, NO_SQUARE, true))) {
            if (!checkExplained(p, NO_SQUARE, false)) {
                return CHECKS;
            }
            p.halfmove = 0; // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if (square != NO_SQUARE and canCaptureEnPassant(p, square)) {
        p.en_passant = square;
    }
    return READ;
}

// ==== 14. A game ====

// How a game stands.
pub const ONGOING: i32 = 0;
pub const WHITE_MATES: i32 = 1;
pub const BLACK_MATES: i32 = 2;
pub const STALEMATE: i32 = 3;
pub const SEVENTY_FIVE_MOVES: i32 = 4;
pub const FIVEFOLD: i32 = 5;
pub const DEAD_POSITION: i32 = 6;
pub const WHITE_ON_TIME: i32 = 7;
pub const BLACK_ON_TIME: i32 = 8;
pub const WHITE_BY_RESIGNATION: i32 = 9;
pub const BLACK_BY_RESIGNATION: i32 = 10;
pub const DRAW_ON_TIME: i32 = 11;
pub const DRAW_ON_RESIGNATION: i32 = 12;
pub const FIFTY_MOVES: i32 = 13;
pub const THREEFOLD: i32 = 14;
pub const RESULT_NAMES = [_][]const u8{
    "ongoing",             "white checkmates",   "black checkmates",     "stalemate",                 "75-move rule",              "fivefold repetition",
    "dead position",       "white wins on time", "black wins on time",   "white wins by resignation", "black wins by resignation", "draw on time",
    "draw on resignation", "50-move rule",       "threefold repetition",
};
pub const MAX_HISTORY: i32 = 160;

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fifty_moves and at threefold repetition with threefold; and at a dead position.
pub const Game = struct {
    position: Position = .{},
    result: i32 = 0, // ONGOING until the game ends
    ply: i32 = 0, // plies played
    repetitions: i32 = 0, // how many times the position has occurred
    white_down_at: i32 = 0, // the ply at which each side was proven unable to mate, or -1
    black_down_at: i32 = 0,
    fifty_moves: bool = false, // the rules it ends at by itself
    threefold: bool = false,
    history: [640]u64 = @splat(0), // the codes of the positions since the last capture or pawn move
    length: i32 = 0,
    passant_before: bool = false, // of the position before: did an en passant capture stand, a pawn's check?
    check_before: bool = false,
    search: *Search,
};

inline fn sameCode(k: []const u64, i: i32, j: i32) bool {
    return k[at(i)] == k[at(j)] and k[at(i + 1)] == k[at(j + 1)] and k[at(i + 2)] == k[at(j + 2)] and k[at(i + 3)] == k[at(j + 3)];
}

// The positions before this one that need to come only once more for the game to end.
fn findDrawn(g: *Game, repetition: i32) void {
    const s = g.search;
    const n: i32 = g.length - 1;
    s.use_drawn = false;
    if (n < 4 * (repetition - 2) + 1) {
        return; // a position comes back at the earliest 4 plies later
    }
    setClear(&s.drawn);
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        var times: i32 = 0;
        var j: i32 = i;
        while (j < n) : (j += 2) {
            if (sameCode(&g.history, WORDS * i, WORDS * j)) {
                times += 1;
            }
        }
        if (times >= repetition - 1 and setPut(&s.drawn, &g.history, WORDS * i, 0) < 0) {
            s.use_drawn = true;
        }
    }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
fn lowerFlags(g: *Game, tests: i32) void {
    const p = &g.position;
    const s = g.search;
    const ask: i32 = (if (g.black_down_at < 0) ASK_WHITE else 0) | (if (g.white_down_at < 0) ASK_BLACK else 0);
    if (ask == 0) {
        return;
    }
    var proven: i32 = if (tests != 0) staticTests(p, ask, tests) else 0;
    proven = stalematedSides(p, ask, proven);
    if ((ask & ~proven) != 0) {
        const open: i32 = ask & ~proven;
        proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
        var first: [2]i32 = undefined;
        var deep: i32 = 0;
        const me: i32 = askBit(p.side);
        var i: i32 = 0;
        while (i < 2) : (i += 1) {
            first[at(i)] = s.failures[at(i)];
            if ((open & ~proven & (@as(i32, 1) << by5(i))) != 0 and first[at(i)] != MATE) {
                deep |= @as(i32, 1) << by5(i);
            }
        }
        if ((deep & me) != 0 and stuckMater(p, p.side)) {
            proven |= me;
            deep &= ~me;
        }
        if (deep != 0) {
            proven |= runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES);
        }
        if ((ask & ~proven) != 0) {
            findDrawn(g, @as(i32, if (g.threefold) 3 else 5));
            var i_2: i32 = 0;
            while (i_2 < 2) : (i_2 += 1) {
                if ((ask & ~proven & (@as(i32, 1) << by5(i_2))) != 0 and runRules(s, p, if (i_2 == 0) WHITE else BLACK, @as(i32, if (g.fifty_moves) 100 else 150), first[at(i_2)])) {
                    proven |= @as(i32, 1) << by5(i_2);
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
fn judge(g: *Game, tests: i32) void {
    const p = &g.position;
    const stands: i32 = standing(p);
    if (stands != PLAYING) {
        g.result = if (stands == STALEMATED) STALEMATE else if (p.side == WHITE) BLACK_MATES else WHITE_MATES;
        return;
    }
    lowerFlags(g, tests);
    if (p.halfmove >= @as(i32, if (g.fifty_moves) 100 else 150)) {
        g.result = if (g.fifty_moves) FIFTY_MOVES else SEVENTY_FIVE_MOVES;
    } else if (g.repetitions >= @as(i32, if (g.threefold) 3 else 5)) {
        g.result = if (g.threefold) THREEFOLD else FIVEFOLD;
    } else if (g.white_down_at >= 0 and g.black_down_at >= 0) {
        g.result = DEAD_POSITION;
    }
    g.passant_before = p.en_passant != NO_SQUARE;
    g.check_before = pawnCheck(p);
}

fn gameOpen(g: *Game, p: *const Position, fifty_moves: bool, threefold: bool) void {
    copyPosition(&g.position, p);
    g.result = ONGOING;
    g.ply = 0;
    g.repetitions = 1;
    g.white_down_at = -1;
    g.black_down_at = -1;
    g.fifty_moves = fifty_moves;
    g.threefold = threefold;
    g.length = 1;
    writeCode(p, &g.history, 0);
    judge(g, TEST_BOTH);
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
pub fn gamePlay(g: *Game, from: i32, to: i32, promotion: i32) bool {
    const p = &g.position;
    if (g.result != ONGOING or from < 0 or from > 63 or to < 0 or to > 63) {
        return false;
    }
    if ((men(p, p.side) & bit(from)) == 0) {
        return false;
    }
    var c: Context = undefined;
    look(p, &c);
    if ((targetsOf(p, from, &c) & bit(to)) == 0) {
        return false;
    }
    const flags: i32 = flagsOf(p, @as(i32, p.board[at(from)]) & 7, from, to);
    const promotes: bool = (flags & FLAG_PROMOTION) != 0;
    if (promotes != (promotion != 0) or (promotes and promotion != QUEEN and promotion != ROOK and promotion != BISHOP and promotion != KNIGHT)) {
        return false;
    }
    _ = make(p, from | (to << 6) | (flags << 12), promotion);
    g.ply += 1;
    // a position before a capture or a pawn move can never come back
    if (p.halfmove == 0) {
        g.length = 0;
    }
    if (g.length == MAX_HISTORY) {
        var i: i32 = WORDS;
        while (i < MAX_HISTORY * WORDS) : (i += 1) {
            g.history[at(i - WORDS)] = g.history[at(i)];
        }
        g.length -= 1;
    }
    const now: i32 = WORDS * g.length;
    writeCode(p, &g.history, now);
    g.length += 1;
    g.repetitions = 1;
    var i_2: i32 = now - 2 * WORDS;
    while (i_2 >= 0) : (i_2 -= 8) {
        if (sameCode(&g.history, i_2, now)) {
            g.repetitions += 1;
        }
    }
    const tests: i32 = if (p.halfmove == 0) TEST_BOTH else if (g.passant_before or g.check_before) TEST_LOCK else 0;
    judge(g, if (p.en_passant != NO_SQUARE) 0 else tests);
    return true;
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
pub fn gameCanClaim(g: *const Game) bool {
    return g.result == ONGOING and (g.position.halfmove >= 100 or g.repetitions >= 3);
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
pub fn gameVerdict(g: *const Game, white: bool, resigns: bool) i32 {
    if (g.result != ONGOING) {
        return g.result;
    }
    if ((if (white) g.black_down_at else g.white_down_at) >= 0) {
        return if (resigns) DRAW_ON_RESIGNATION else DRAW_ON_TIME;
    }
    if (white) {
        return if (resigns) BLACK_BY_RESIGNATION else BLACK_ON_TIME;
    }
    return if (resigns) WHITE_BY_RESIGNATION else WHITE_ON_TIME;
}

// ==== 15. The rest of the interface ====

/// Why a FEN is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or "checks"
/// (the last five only when strict).
pub const FenError = error{ Syntax, Kings, Pawnrank, Oppcheck, Pawns, Pieces, Promo, Captures, Checks };

/// Reads a FEN. The first call fills the tables: with threads, read one FEN before they start.
pub fn readFen(fen: []const u8, strict: bool) FenError!Position {
    var p: Position = .{};
    if (fen.len > 1000000) return error.Syntax;
    return switch (readFenBytes(&p, fen, @intCast(fen.len), strict)) {
        READ => p,
        SYNTAX => error.Syntax,
        KINGS => error.Kings,
        PAWN_RANK => error.Pawnrank,
        OPPONENT_IN_CHECK => error.Oppcheck,
        PAWNS => error.Pawns,
        PIECES => error.Pieces,
        PROMOTED => error.Promo,
        CAPTURES => error.Captures,
        else => error.Checks,
    };
}

/// The memory of the searches: one for each thread, for any number of questions.
pub fn newSearch() *Search {
    const s = allocator.create(Search) catch @panic("out of memory");
    s.* = .{};
    setStart(&s.seen);
    setStart(&s.drawn);
    setStart(&s.rule_seen);
    setStart(&s.rule_dead);
    return s;
}

pub fn freeSearch(s: *Search) void {
    allocator.free(s.seen.slots);
    allocator.free(s.drawn.slots);
    allocator.free(s.rule_seen.slots);
    allocator.free(s.rule_dead.slots);
    for (&s.clock.regions) |*r| if (r.started) {
        allocator.free(r.made);
        allocator.free(r.reach);
        allocator.free(r.hits);
        allocator.free(r.attack);
        allocator.free(r.moves);
        allocator.free(r.slot);
        allocator.free(r.flight);
        allocator.free(r.net);
        allocator.free(r.whole);
        allocator.free(r.front_at);
        allocator.free(r.fronts);
        allocator.free(r.places);
        allocator.free(r.place_slots);
        allocator.free(r.gap_at);
        allocator.free(r.gaps);
    };
    allocator.destroy(s);
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves
/// and at threefold repetition with threefold; and at a dead position. freeSearch(g.search) when it is over.
pub fn newGame(p: *const Position, fifty_moves: bool, threefold: bool) Game {
    var g: Game = .{ .search = newSearch() };
    gameOpen(&g, p, fifty_moves, threefold);
    return g;
}
