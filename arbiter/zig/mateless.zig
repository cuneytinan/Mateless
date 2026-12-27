//! Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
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

inline fn takeCensus(b: []const u64, c: *Census) void {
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

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
fn lockBoard(b: []const u64, ask: i32) i32 {
    const pieces: u64 = b[at(WHITE | KNIGHT)] | b[at(WHITE | ROOK)] | b[at(WHITE | QUEEN)] | b[at(BLACK | KNIGHT)] | b[at(BLACK | ROOK)] | b[at(BLACK | QUEEN)];
    if (pieces != 0) {
        return 0;
    }
    var c: Census = undefined;
    takeCensus(b, &c);
    return lockCensus(&c, ask);
}

fn lockTest(p: *const Position, ask: i32) i32 {
    return if (p.en_passant != NO_SQUARE) 0 else lockBoard(&p.bb, ask);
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

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
pub const DOMINO_PLIES: i32 = 3;
pub const DOMINO_MOVES: i32 = 10;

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
pub fn cannotBeMated(s: *Search, p: *const Position, white: bool) Proof {
    const flagged: i32 = if (white) WHITE else BLACK;
    s.moves = 0;
    if (materialTest(p, flagged)) {
        return answer(s, true, MATERIAL);
    }
    if (lockTest(p, askBit(flagged)) != 0) {
        return answer(s, true, LOCK);
    }
    copyPosition(&s.position, p);
    const proven: bool = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s.moves = DOMINO_MOVES - s.budget;
    if (proven) {
        return answer(s, true, DOMINO);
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

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
fn lowerFlags(g: *Game, tests: i32) void {
    const p = &g.position;
    const s = g.search;
    const ask: i32 = (if (g.black_down_at < 0) ASK_WHITE else 0) | (if (g.white_down_at < 0) ASK_BLACK else 0);
    if (ask == 0) {
        return;
    }
    var proven: i32 = if (tests != 0) staticTests(p, ask, tests) else 0;
    if ((ask & ~proven) != 0) {
        const open: i32 = ask & ~proven;
        proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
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
    return s;
}

pub fn freeSearch(s: *Search) void {
    allocator.free(s.seen.slots);
    allocator.destroy(s);
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves
/// and at threefold repetition with threefold; and at a dead position. freeSearch(g.search) when it is over.
pub fn newGame(p: *const Position, fifty_moves: bool, threefold: bool) Game {
    var g: Game = .{ .search = newSearch() };
    gameOpen(&g, p, fifty_moves, threefold);
    return g;
}
