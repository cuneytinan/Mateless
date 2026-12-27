//! Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
//! Bitboards, magic bitboards, moves made and taken back in place. A u64 is a set of squares, bit 0 = a1. The tables are
//! made while the program is compiled.
#![allow(long_running_const_eval)]
// The same steps in every language, whatever Rust would call them.
#![allow(
    clippy::blocks_in_conditions,
    clippy::collapsible_if,
    clippy::if_same_then_else,
    clippy::manual_range_contains
)]
#![allow(clippy::assign_op_pattern, clippy::manual_rotate, clippy::too_many_arguments)]

#[inline(always)]
fn lsb(w: u64) -> i32 {
    w.trailing_zeros() as i32
}
#[inline(always)]
fn count(w: u64) -> i32 {
    w.count_ones() as i32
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
static PROMOTIONS: [u8; 4] = [QUEEN as u8, ROOK as u8, BISHOP as u8, KNIGHT as u8];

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
#[inline(always)]
fn bit(sq: i32) -> u64 {
    1u64 << sq
}

#[inline(always)]
fn several(w: u64) -> bool {
    (w & w.wrapping_sub(1)) != 0
}

// The two squares beside every square of the set.
#[inline(always)]
fn sideways(w: u64) -> u64 {
    ((w << 1) & !FILE_A) | ((w >> 1) & !FILE_H)
}

#[inline(always)]
fn sideways2(w: u64) -> u64 {
    ((w << 2) & !FILE_AB) | ((w >> 2) & !FILE_GH)
}

#[inline(always)]
fn north(w: u64) -> u64 {
    w << 8
}

#[inline(always)]
fn south(w: u64) -> u64 {
    w >> 8
}

// Every square of the set and its eight neighbours.
#[inline(always)]
fn zone(w: u64) -> u64 {
    let v: u64 = w | (w << 8) | (w >> 8);
    v | sideways(v)
}

// The four diagonal neighbours of every square of the set.
#[inline(always)]
fn diagonal(w: u64) -> u64 {
    sideways((w << 8) | (w >> 8))
}

// What pawns attack: White's north, Black's south.
#[inline(always)]
fn pawn_hits(p: u64, white: bool) -> u64 {
    if white {
        sideways(p << 8)
    } else {
        sideways(p >> 8)
    }
}

// One step the way a side's pawns go.
#[inline(always)]
fn ahead(p: u64, white: bool) -> u64 {
    if white {
        p << 8
    } else {
        p >> 8
    }
}

// The tables, filled once by build_tables.

// Magic numbers, found once by random search; building the tables checks every one of them.

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
#[inline(always)]
fn sliders_on(sq: i32, occ: u64, bishops: u64, rooks: u64) -> u64 {
    (bishop_from(sq, occ) & bishops) | (rook_from(sq, occ) & rooks)
}

#[inline(always)]
fn snipers_on(sq: i32, bishops: u64, rooks: u64) -> u64 {
    (BISHOP_OPEN[sq as usize] & bishops) | (ROOK_OPEN[sq as usize] & rooks)
}

#[inline(always)]
fn squares_between(a: i32, b: i32) -> u64 {
    BETWEEN[((a << 6) | b) as usize]
}

#[inline(always)]
fn line_through(a: i32, b: i32) -> u64 {
    LINE_OF[((a << 6) | b) as usize]
}

// The squares from sq on in one direction, up to and with the first one of occ.

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.

/// The attack sets of the magic bitboards, and where each square's begin.
struct Magics {
    mask: [u64; 64],
    shift: [u32; 64],
    at: [usize; 64],
}

const fn on_board(file: i32, rank: i32) -> bool {
    file >= 0 && file < 8 && rank >= 0 && rank < 8
}

/// The squares from sq on in one direction, up to and with the first one of occ.
const fn ray(sq: usize, df: i32, dr: i32, occ: u64) -> u64 {
    let (mut w, mut f, mut r) = (0, (sq & 7) as i32 + df, (sq >> 3) as i32 + dr);
    while on_board(f, r) {
        let b = 1u64 << (8 * r + f);
        w |= b;
        if occ & b != 0 {
            break;
        }
        f += df;
        r += dr;
    }
    w
}
const fn rook_rays(sq: usize, occ: u64) -> u64 {
    ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ)
}
const fn bishop_rays(sq: usize, occ: u64) -> u64 {
    ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ)
}

/// The squares one of these steps away from each square.
const fn hops(steps: [(i32, i32); 8], n: usize) -> [u64; 64] {
    let mut table = [0; 64];
    let mut sq = 0;
    while sq < 64 {
        let mut i = 0;
        while i < n {
            let (f, r) = ((sq & 7) as i32 + steps[i].0, (sq >> 3) as i32 + steps[i].1);
            if on_board(f, r) {
                table[sq] |= 1 << (8 * r + f);
            }
            i += 1;
        }
        sq += 1;
    }
    table
}
static KNIGHT_FROM: [u64; 64] = hops(
    [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)],
    8,
);
static KING_FROM: [u64; 64] = hops(
    [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)],
    8,
);
static WHITE_PAWN_FROM: [u64; 64] = hops([(1, 1), (-1, 1), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0)], 2);
static BLACK_PAWN_FROM: [u64; 64] = hops([(1, -1), (-1, -1), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0)], 2);

/// The attacks of a rook or a bishop on an empty board.
const fn open(rook: bool) -> [u64; 64] {
    let mut table = [0; 64];
    let mut sq = 0;
    while sq < 64 {
        table[sq] = if rook { rook_rays(sq, 0) } else { bishop_rays(sq, 0) };
        sq += 1;
    }
    table
}
static ROOK_OPEN: [u64; 64] = open(true);
static BISHOP_OPEN: [u64; 64] = open(false);

/// [a << 6 | b]: the squares strictly between a and b on one line, or the whole line through them.
const fn lines(whole: bool) -> [u64; 4096] {
    let (mut table, rooks, bishops) = ([0; 4096], open(true), open(false));
    let mut i = 0;
    while i < 4096 {
        let (a, b) = (i >> 6, i & 63);
        let (bit_a, bit_b) = (1u64 << a, 1u64 << b);
        if rooks[a] & bit_b != 0 {
            table[i] = if whole {
                (rooks[a] & rooks[b]) | bit_a | bit_b
            } else {
                rook_rays(a, bit_b) & rook_rays(b, bit_a)
            };
        } else if bishops[a] & bit_b != 0 {
            table[i] = if whole {
                (bishops[a] & bishops[b]) | bit_a | bit_b
            } else {
                bishop_rays(a, bit_b) & bishop_rays(b, bit_a)
            };
        }
        i += 1;
    }
    table
}
static BETWEEN: [u64; 4096] = lines(false);
static LINE_OF: [u64; 4096] = lines(true);

/// How many bits a number below 512 has.
const fn small_counts() -> [u8; 512] {
    let mut table = [0; 512];
    let mut i = 0;
    while i < 512 {
        table[i] = i.count_ones() as u8;
        i += 1;
    }
    table
}
static BITS_IN: [u8; 512] = small_counts();

/// Magic numbers, found once by random search; building the tables checks every one of them.
const ROOK_MAGIC: [u64; 64] = [
    0x1080004008801020,
    0x0840092002C03000,
    0x1900200010400900,
    0x0880100008000480,
    0x4200100420080200,
    0x8100020100080400,
    0x0200040110886200,
    0x0200008040220411,
    0x0404800084400220,
    0x0000401000402000,
    0x0086001081220440,
    0x0408800800100280,
    0x000A001201040820,
    0x8848800200840080,
    0x4001000100040200,
    0x0442000102105084,
    0x9080010020804100,
    0x0040404000201009,
    0x0000808010002009,
    0x2200090021D00100,
    0x0008008008040080,
    0x0004004002010040,
    0x0011040008015042,
    0x00000A0001768104,
    0x0000800080204009,
    0x2010004140002001,
    0x9800200280100080,
    0x1000100080080080,
    0x0442000A00049020,
    0x2100040080020080,
    0x0800120400900148,
    0x0010040A00128541,
    0x2800804000800030,
    0x1010002000400041,
    0x4000200011004100,
    0x0610008410800800,
    0x0400802402800800,
    0xC100020080800400,
    0x0002000802000401,
    0x0182085882000401,
    0x0220204000808000,
    0x2860100040024022,
    0x0001002004110040,
    0x99101042000A0020,
    0x0004080004008080,
    0x0010040002008080,
    0x2012004881020004,
    0x8300842444820011,
    0x0088403882010200,
    0x0820400080210100,
    0x0110910040A00300,
    0x0801100280080480,
    0x0242009008200600,
    0x1002000489500200,
    0x0040800200010080,
    0x0091800041000080,
    0x0000209300488001,
    0x04C1002414824001,
    0x020020000B001041,
    0x7000100004200901,
    0x8002002004100802,
    0x30010002084C0007,
    0x0888221800813004,
    0x4000002840840112,
];
const BISHOP_MAGIC: [u64; 64] = [
    0xA010041108003100,
    0x006082020A002900,
    0x6810010619200000,
    0x08281A0520000408,
    0x0001104001000400,
    0x0018901008048400,
    0x00040A0210245280,
    0x000200210808A402,
    0x9140048410821200,
    0x0800091010820041,
    0x20504804832202C0,
    0x0100091401081000,
    0x8021011140000012,
    0x0810020804450400,
    0x208B0542109008A2,
    0x0080084A08040204,
    0x0040E2A80811244C,
    0x2505022008008108,
    0x0430220100420040,
    0x010A040420220040,
    0x1105000290400000,
    0x0093001200822120,
    0x4000A62048043004,
    0x280120048A015004,
    0x006090002A020814,
    0x44042000240800D0,
    0x01102800040A4400,
    0x1004080080220040,
    0x0001001011004024,
    0x0010044000805040,
    0x0914041200820100,
    0x0004821012821480,
    0x0024040500C05021,
    0x0088611002080200,
    0x0116080A00040020,
    0x4000020080080080,
    0x2450450140840040,
    0x0000880201484100,
    0x0222020404020092,
    0x8081110600002E00,
    0x2842101105000801,
    0x1100809008001025,
    0x00020202221C0400,
    0x0422014022009020,
    0x0210046102100C00,
    0xC004008082029102,
    0x00AA461801101200,
    0x0404080080201108,
    0x020542108C205002,
    0x0410544804100100,
    0x0040910841100000,
    0x0400200042021100,
    0x00004204850400C0,
    0x0200100410A42102,
    0x1040020801210102,
    0x0805040410420000,
    0x2884804130100200,
    0x800C262201242000,
    0x1058000194108800,
    0x0014221054420204,
    0x0104000012A02200,
    0x0200881003300100,
    0x0140400202840100,
    0x0402020801010201,
];

const fn magics(rook: bool, first: usize) -> Magics {
    let mut m = Magics {
        mask: [0; 64],
        shift: [0; 64],
        at: [0; 64],
    };
    let (mut sq, mut at) = (0, first);
    while sq < 64 {
        let edges = ((RANK_1 | RANK_8) & !(RANK_1 << (sq & 56))) | ((FILE_A | FILE_H) & !(FILE_A << (sq & 7)));
        m.mask[sq] = (if rook { rook_rays(sq, 0) } else { bishop_rays(sq, 0) }) & !edges;
        m.shift[sq] = 64 - m.mask[sq].count_ones();
        m.at[sq] = at;
        at += 1 << m.mask[sq].count_ones();
        sq += 1;
    }
    m
}
static ROOKS: Magics = magics(true, 0);
static BISHOPS: Magics = magics(false, 102400);

const fn sliders() -> [u64; 107648] {
    let mut table = [0; 107648];
    let (rooks, bishops) = (magics(true, 0), magics(false, 102400));
    let mut i = 0;
    while i < 128 {
        let (sq, rook) = (i & 63, i < 64);
        let (m, magic) = if rook {
            (&rooks, ROOK_MAGIC[sq])
        } else {
            (&bishops, BISHOP_MAGIC[sq])
        };
        let mut occ = 0u64;
        loop {
            let set = if rook { rook_rays(sq, occ) } else { bishop_rays(sq, occ) };
            let slot = m.at[sq] + (occ.wrapping_mul(magic) >> m.shift[sq]) as usize;
            assert!(table[slot] == 0 || table[slot] == set, "a magic number is wrong");
            table[slot] = set;
            occ = occ.wrapping_sub(m.mask[sq]) & m.mask[sq];
            if occ == 0 {
                break;
            }
        }
        i += 1;
    }
    table
}
static SLIDER_FROM: [u64; 107648] = sliders();

#[inline(always)]
fn rook_from(sq: i32, occ: u64) -> u64 {
    let sq = sq as usize;
    SLIDER_FROM[ROOKS.at[sq] + ((occ & ROOKS.mask[sq]).wrapping_mul(ROOK_MAGIC[sq]) >> ROOKS.shift[sq]) as usize]
}
#[inline(always)]
fn bishop_from(sq: i32, occ: u64) -> u64 {
    let sq = sq as usize;
    SLIDER_FROM
        [BISHOPS.at[sq] + ((occ & BISHOPS.mask[sq]).wrapping_mul(BISHOP_MAGIC[sq]) >> BISHOPS.shift[sq]) as usize]
}

// ==== 3. The position ====

#[derive(Clone)]
pub struct Position {
    pub bb: [u64; 16],          // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    pub side: i32,              // the side to move
    pub en_passant: i32,        // the en passant square, only while a legal capture onto it exists
    pub halfmove: i32,          // plies since the last capture or pawn move
    pub castling: i32,          // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    pub board: [u8; 64],        // the man on each square
    pub rights_at: [u8; 64],    // the rights lost when a man leaves or lands on a square
    pub castling_rook: [u8; 4], // the square of each right's rook
}
impl Position {
    fn new() -> Position {
        Position {
            bb: [0; 16],
            side: 0,
            en_passant: 0,
            halfmove: 0,
            castling: 0,
            board: [0; 64],
            rights_at: [0; 64],
            castling_rook: [0; 4],
        }
    }
}

#[inline(always)]
fn men(p: &Position, man: i32) -> u64 {
    p.bb[man as usize]
}

#[inline(always)]
fn occupied(p: &Position) -> u64 {
    p.bb[WHITE as usize] | p.bb[BLACK as usize]
}

#[inline(always)]
fn king_square(p: &Position, colour: i32) -> i32 {
    lsb(p.bb[(colour | KING) as usize])
}

fn copy_position(to: &mut Position, from: &Position) {
    to.side = from.side;
    to.en_passant = from.en_passant;
    to.halfmove = from.halfmove;
    to.castling = from.castling;
    for i in 0..16 {
        to.bb[i as usize] = from.bb[i as usize];
    }
    for i in 0..64 {
        to.board[i as usize] = from.board[i as usize];
    }
    for i in 0..64 {
        to.rights_at[i as usize] = from.rights_at[i as usize];
    }
    for i in 0..4 {
        to.castling_rook[i as usize] = from.castling_rook[i as usize];
    }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
fn attacked_by(p: &Position, sq: i32, by: i32, occ: u64) -> bool {
    let pawn: u64 = if by == WHITE {
        BLACK_PAWN_FROM[sq as usize]
    } else {
        WHITE_PAWN_FROM[sq as usize]
    };
    if (pawn & men(p, by | PAWN)) != 0 {
        return true;
    }
    if (KNIGHT_FROM[sq as usize] & men(p, by | KNIGHT)) != 0 {
        return true;
    }
    if (KING_FROM[sq as usize] & men(p, by | KING)) != 0 {
        return true;
    }
    let queens: u64 = men(p, by | QUEEN);
    let rooks: u64 = men(p, by | ROOK) | queens;
    let bishops: u64 = men(p, by | BISHOP) | queens;
    if (ROOK_OPEN[sq as usize] & rooks) != 0 && (rook_from(sq, occ) & rooks) != 0 {
        return true;
    }
    (BISHOP_OPEN[sq as usize] & bishops) != 0 && (bishop_from(sq, occ) & bishops) != 0
}

// Is the side to move in check?
fn in_check(p: &Position) -> bool {
    attacked_by(p, king_square(p, p.side), p.side ^ WHITE, occupied(p))
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
fn attacks_of(bb: &[u64], by: i32, occ: u64) -> u64 {
    let mut a: u64 =
        pawn_hits(bb[(by | PAWN) as usize], by == WHITE) | KING_FROM[lsb(bb[(by | KING) as usize]) as usize];
    let n: u64 = bb[(by | KNIGHT) as usize];
    if n != 0 {
        let one: u64 = sideways(n);
        let two: u64 = sideways2(n);
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
    }
    let mut r: u64 = bb[(by | ROOK) as usize] | bb[(by | QUEEN) as usize];
    while r != 0 {
        a |= rook_from(lsb(r), occ);
        r &= r.wrapping_sub(1);
    }
    let mut b: u64 = bb[(by | BISHOP) as usize] | bb[(by | QUEEN) as usize];
    while b != 0 {
        a |= bishop_from(lsb(b), occ);
        b &= b.wrapping_sub(1);
    }
    a
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
fn en_passant_legal(p: &Position, from: i32, to: i32) -> bool {
    let us: i32 = p.side;
    let them: i32 = us ^ WHITE;
    let king: i32 = king_square(p, us);
    let captured: u64 = bit(to ^ 8);
    let occ: u64 = (occupied(p) & !bit(from) & !captured) | bit(to);
    let pawn: u64 = if us == WHITE {
        WHITE_PAWN_FROM[king as usize]
    } else {
        BLACK_PAWN_FROM[king as usize]
    };
    if (pawn & men(p, them | PAWN) & !captured) != 0 {
        return false;
    }
    if (KNIGHT_FROM[king as usize] & men(p, them | KNIGHT)) != 0 {
        return false;
    }
    let queens: u64 = men(p, them | QUEEN);
    if (rook_from(king, occ) & (men(p, them | ROOK) | queens)) != 0 {
        return false;
    }
    (bishop_from(king, occ) & (men(p, them | BISHOP) | queens)) == 0
}

// Can a pawn of the side to move legally capture onto sq en passant?
fn can_capture_en_passant(p: &Position, sq: i32) -> bool {
    let mut w: u64 = (if p.side == WHITE {
        BLACK_PAWN_FROM[sq as usize]
    } else {
        WHITE_PAWN_FROM[sq as usize]
    }) & men(p, p.side | PAWN);
    while w != 0 {
        if en_passant_legal(p, lsb(w), sq) {
            return true;
        }
        w &= w.wrapping_sub(1);
    }
    false
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
#[derive(Clone)]
struct Context {
    king: i32,
    checks: i32,
    evade: u64,
    pinned: u64,
}
impl Context {
    fn new() -> Context {
        Context {
            king: 0,
            checks: 0,
            evade: 0,
            pinned: 0,
        }
    }
}

#[inline(always)]
fn look(p: &Position, c: &mut Context) {
    let us: i32 = p.side;
    let them: i32 = us ^ WHITE;
    let king: i32 = king_square(p, us);
    let occ: u64 = occupied(p);
    let queens: u64 = men(p, them | QUEEN);
    let rooks: u64 = men(p, them | ROOK) | queens;
    let bishops: u64 = men(p, them | BISHOP) | queens;
    let pawn: u64 = if us == WHITE {
        WHITE_PAWN_FROM[king as usize]
    } else {
        BLACK_PAWN_FROM[king as usize]
    };
    let mut check: u64 = (KNIGHT_FROM[king as usize] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN));
    let mut pinned: u64 = 0;
    let mut snipers: u64 = (ROOK_OPEN[king as usize] & rooks) | (BISHOP_OPEN[king as usize] & bishops);
    while snipers != 0 {
        // sliders on a line with the king: a check, or a pin when one man stands between
        let s: i32 = lsb(snipers);
        let on_line: u64 = BETWEEN[((king << 6) | s) as usize] & occ;
        snipers &= snipers.wrapping_sub(1);
        if on_line == 0 {
            check |= bit(s);
        } else if !several(on_line) {
            pinned |= on_line & men(p, us);
        }
    }
    c.king = king;
    c.pinned = pinned;
    c.checks = if check == 0 {
        0
    } else {
        if several(check) {
            2
        } else {
            1
        }
    };
    c.evade = if check == 0 {
        ALL
    } else {
        if several(check) {
            0
        } else {
            BETWEEN[((king << 6) | lsb(check)) as usize] | check
        }
    };
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
fn castling_open(occ: u64, king: i32, rook: i32) -> bool {
    let rank: i32 = king & 56;
    let king_to: i32 = rank | (if rook > king { 6 } else { 2 });
    let rook_to: i32 = rank | (if rook > king { 5 } else { 3 });
    let way: u64 = BETWEEN[((king << 6) | king_to) as usize]
        | BETWEEN[((rook << 6) | rook_to) as usize]
        | bit(king_to)
        | bit(rook_to);
    (way & occ & !bit(king) & !bit(rook)) == 0
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
fn castling_safe(p: &Position, king: i32, rook: i32, attacks: u64) -> bool {
    let them: i32 = p.side ^ WHITE;
    let rank: i32 = king & 56;
    let king_to: i32 = rank | (if rook > king { 6 } else { 2 });
    let rook_to: i32 = rank | (if rook > king { 5 } else { 3 });
    if ((BETWEEN[((king << 6) | king_to) as usize] | bit(king_to)) & attacks) != 0 {
        return false;
    }
    // the rook may have stood in a rook's way
    let after: u64 = (occupied(p) & !bit(king) & !bit(rook)) | bit(king_to) | bit(rook_to);
    (rook_from(king_to, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0
}

// The legal targets of the king of the side to move: its steps and its castlings.
fn king_targets(p: &Position, c: &Context) -> u64 {
    let us: i32 = p.side;
    let king: i32 = c.king;
    let occ: u64 = occupied(p);
    let mut targets: u64 = KING_FROM[king as usize] & !men(p, us);
    let mut castles: u64 = 0;
    if p.castling != 0 && c.checks == 0 {
        let first: i32 = if us == WHITE { 0 } else { 2 };
        for i in first..(first + 2) {
            if ((p.castling >> i) & 1) != 0 && castling_open(occ, king, p.castling_rook[i as usize] as i32) {
                castles |= bit(p.castling_rook[i as usize] as i32);
            }
        }
    }
    if (targets | castles) == 0 {
        return 0;
    }
    let attacks: u64 = attacks_of(&p.bb, us ^ WHITE, occ & !bit(king));
    targets &= !attacks;
    while castles != 0 {
        let rook: i32 = lsb(castles);
        castles &= castles.wrapping_sub(1);
        if castling_safe(p, king, rook, attacks) {
            targets |= bit(rook);
        }
    }
    targets
}

// The legal targets of the man on from, a man of the side to move.
#[inline(always)]
fn targets_of(p: &Position, from: i32, c: &Context) -> u64 {
    let kind: i32 = (p.board[from as usize] as i32) & 7;
    let us: i32 = p.side;
    if kind == KING {
        return king_targets(p, c);
    }
    let mut allowed: u64 = c.evade;
    if (c.pinned & bit(from)) != 0 {
        allowed &= LINE_OF[((c.king << 6) | from) as usize];
    }
    if kind == PAWN {
        let white: bool = us == WHITE;
        let empty: u64 = !occupied(p);
        let one: u64 = ahead(bit(from), white) & empty;
        let two: u64 = ahead(one & (if white { RANK_3 } else { RANK_6 }), white) & empty;
        let hits: u64 = if white {
            WHITE_PAWN_FROM[from as usize]
        } else {
            BLACK_PAWN_FROM[from as usize]
        };
        let mut targets: u64 = (one | two | (hits & men(p, us ^ WHITE))) & allowed;
        if p.en_passant != NO_SQUARE && (hits & bit(p.en_passant)) != 0 && en_passant_legal(p, from, p.en_passant) {
            targets |= bit(p.en_passant);
        }
        return targets;
    }
    allowed &= !men(p, us);
    if kind == KNIGHT {
        return KNIGHT_FROM[from as usize] & allowed;
    }
    if kind == BISHOP {
        return bishop_from(from, occupied(p)) & allowed;
    }
    if kind == ROOK {
        return rook_from(from, occupied(p)) & allowed;
    }
    (rook_from(from, occupied(p)) | bishop_from(from, occupied(p))) & allowed
}

// The flags of the move from -> to of a man of this kind.
#[inline(always)]
fn flags_of(p: &Position, kind: i32, from: i32, to: i32) -> i32 {
    if kind == PAWN {
        if to == p.en_passant {
            return FLAG_EN_PASSANT;
        }
        if to == from + 16 || from == to + 16 {
            return FLAG_DOUBLE;
        }
        return if to < 8 || to > 55 { FLAG_PROMOTION } else { 0 };
    }
    if kind == KING && (men(p, p.side) & bit(to)) != 0 {
        return FLAG_CASTLE;
    }
    0
}

// The pawns of the side to move that no move is left to, pins and checks aside.
#[inline(always)]
fn stuck_pawns(p: &Position) -> u64 {
    if p.en_passant != NO_SQUARE {
        return 0;
    }
    let empty: u64 = !occupied(p);
    let enemies: u64 = men(p, p.side ^ WHITE);
    let free: u64 = if p.side == WHITE {
        (empty >> 8) | sideways(enemies >> 8)
    } else {
        (empty << 8) | sideways(enemies << 8)
    };
    men(p, p.side | PAWN) & !free
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
fn write_moves(p: &Position, out: &mut [i32], at: i32) -> i32 {
    let mut c = Context::new();
    look(p, &mut c);
    let mut n: i32 = at;
    let mut own: u64 = men(p, p.side) & !stuck_pawns(p);
    while own != 0 {
        let from: i32 = lsb(own);
        let kind: i32 = (p.board[from as usize] as i32) & 7;
        let mut targets: u64 = targets_of(p, from, &c);
        own &= own.wrapping_sub(1);
        while targets != 0 {
            let to: i32 = lsb(targets);
            targets &= targets.wrapping_sub(1);
            out[n as usize] = from | (to << 6) | (flags_of(p, kind, from, to) << 12);
            n += 1;
        }
    }
    n - at
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
pub fn legal_moves(p: &Position, out: &mut [i32]) -> i32 {
    write_moves(p, out, 0)
}

// How many legal moves there are, each promotion counted.
fn count_moves(p: &Position) -> i32 {
    let mut c = Context::new();
    look(p, &mut c);
    let mut n: i32 = 0;
    let mut own: u64 = men(p, p.side);
    let pawns: u64 = men(p, p.side | PAWN) & !c.pinned;
    if p.en_passant == NO_SQUARE {
        // the pawns that are not pinned, all at once
        let white: bool = p.side == WHITE;
        let empty: u64 = !occupied(p);
        let enemies: u64 = men(p, p.side ^ WHITE);
        let last: u64 = if white { RANK_8 } else { RANK_1 };
        let mut one: u64 = ahead(pawns, white) & empty;
        let two: u64 = ahead(one & (if white { RANK_3 } else { RANK_6 }), white) & empty & c.evade;
        let up: u64 = ahead(pawns, white);
        let left: u64 = (up >> 1) & !FILE_H & enemies & c.evade;
        let right: u64 = (up << 1) & !FILE_A & enemies & c.evade;
        one &= c.evade;
        n = count(one) + count(two) + count(left) + count(right);
        if ((one | left | right) & last) != 0 {
            n += 3 * (count(one & last) + count(left & last) + count(right & last));
        }
        own &= !pawns;
    }
    while own != 0 {
        let from: i32 = lsb(own);
        let targets: u64 = targets_of(p, from, &c);
        own &= own.wrapping_sub(1);
        n += count(targets);
        if ((p.board[from as usize] as i32) & 7) == PAWN {
            n += 3 * count(targets & (RANK_1 | RANK_8));
        }
    }
    n
}

// How the side to move stands: PLAYING while it has a legal move.
const PLAYING: i32 = 0;
const STALEMATED: i32 = 1;
const MATED: i32 = 2;
fn standing(p: &Position) -> i32 {
    let mut c = Context::new();
    look(p, &mut c);
    let us: i32 = p.side;
    let own: u64 = men(p, us);
    let occ: u64 = occupied(p);
    if c.checks == 0 {
        // out of check, any move of a man that is not pinned will do: no attack map needed
        let free: u64 = !c.pinned;
        let pawns: u64 = men(p, us | PAWN) & free;
        if (ahead(pawns, us == WHITE) & !occ) != 0 {
            return PLAYING;
        }
        let mut w: u64 = men(p, us | KNIGHT) & free;
        while w != 0 {
            if (KNIGHT_FROM[lsb(w) as usize] & !own) != 0 {
                return PLAYING;
            }
            w &= w.wrapping_sub(1);
        }
        w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free;
        while w != 0 {
            if (bishop_from(lsb(w), occ) & !own) != 0 {
                return PLAYING;
            }
            w &= w.wrapping_sub(1);
        }
        w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free;
        while w != 0 {
            if (rook_from(lsb(w), occ) & !own) != 0 {
                return PLAYING;
            }
            w &= w.wrapping_sub(1);
        }
    }
    if king_targets(p, &c) != 0 {
        return PLAYING;
    }
    if c.checks == 2 && p.en_passant == NO_SQUARE {
        return MATED;
    }
    let mut rest: u64 = own & !stuck_pawns(p) & !bit(c.king);
    while rest != 0 {
        if targets_of(p, lsb(rest), &c) != 0 {
            return PLAYING;
        }
        rest &= rest.wrapping_sub(1);
    }
    if c.checks > 0 {
        MATED
    } else {
        STALEMATED
    }
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
#[inline(always)]
fn make(p: &mut Position, move_: i32, promotion: i32) -> u64 {
    let from: i32 = move_ & 63;
    let to: i32 = (move_ >> 6) & 63;
    let flags: i32 = move_ >> 12;
    let us: i32 = p.side;
    let them: i32 = us ^ WHITE;
    let man: i32 = p.board[from as usize] as i32;
    let mut captured: i32 = 0;
    let castling: i32 = p.castling;
    let halfmove: i32 = p.halfmove;
    let en_passant: i32 = p.en_passant;
    let f: u64 = bit(from);
    let t: u64 = bit(to);
    if (flags & FLAG_CASTLE) != 0 {
        let rook: i32 = us | ROOK;
        let rank: i32 = from & 56;
        let king_to: i32 = rank | (if to > from { 6 } else { 2 });
        let rook_to: i32 = rank | (if to > from { 5 } else { 3 });
        p.bb[man as usize] ^= f ^ bit(king_to);
        p.bb[rook as usize] ^= t ^ bit(rook_to);
        p.bb[us as usize] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p.board[from as usize] = 0;
        p.board[to as usize] = 0;
        p.board[king_to as usize] = man as u8;
        p.board[rook_to as usize] = rook as u8;
        p.halfmove = halfmove + 1;
    } else {
        captured = p.board[to as usize] as i32;
        if captured != 0 {
            p.bb[captured as usize] ^= t;
            p.bb[them as usize] ^= t;
        } else if (flags & FLAG_EN_PASSANT) != 0 {
            p.bb[(them | PAWN) as usize] ^= bit(to ^ 8);
            p.bb[them as usize] ^= bit(to ^ 8);
            p.board[(to ^ 8) as usize] = 0;
        }
        let now: i32 = if (flags & FLAG_PROMOTION) != 0 {
            us | promotion
        } else {
            man
        };
        p.bb[man as usize] ^= f;
        p.bb[now as usize] ^= t;
        p.bb[us as usize] ^= f | t;
        p.board[from as usize] = 0;
        p.board[to as usize] = now as u8;
        p.halfmove = if captured != 0 || (man & 7) == PAWN {
            0
        } else {
            halfmove + 1
        };
    }
    if castling != 0 {
        p.castling = castling & !((p.rights_at[from as usize] as i32) | (p.rights_at[to as usize] as i32));
    }
    p.side = them;
    p.en_passant = NO_SQUARE;
    if (flags & FLAG_DOUBLE) != 0 && can_capture_en_passant(p, (from + to) >> 1) {
        p.en_passant = (from + to) >> 1;
    }
    ((move_ | (man << 16) | (captured << 20) | (castling << 24)) as u64)
        | (((en_passant + 1) as u64) << 28)
        | ((halfmove as u64) << 35)
}

// Takes back a move, from what make returned.
#[inline(always)]
fn unmake(p: &mut Position, undo: u64) {
    let low: i32 = (undo & 0x000000000FFFFFFF) as i32;
    let from: i32 = low & 63;
    let to: i32 = (low >> 6) & 63;
    let flags: i32 = (low >> 12) & 15;
    let man: i32 = (low >> 16) & 15;
    let captured: i32 = (low >> 20) & 15;
    let them: i32 = p.side;
    let us: i32 = them ^ WHITE;
    let f: u64 = bit(from);
    let t: u64 = bit(to);
    if (flags & FLAG_CASTLE) != 0 {
        let rook: i32 = us | ROOK;
        let rank: i32 = from & 56;
        let king_to: i32 = rank | (if to > from { 6 } else { 2 });
        let rook_to: i32 = rank | (if to > from { 5 } else { 3 });
        p.bb[man as usize] ^= f ^ bit(king_to);
        p.bb[rook as usize] ^= t ^ bit(rook_to);
        p.bb[us as usize] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        p.board[king_to as usize] = 0;
        p.board[rook_to as usize] = 0;
        p.board[from as usize] = man as u8;
        p.board[to as usize] = rook as u8;
    } else {
        p.bb[(p.board[to as usize] as i32) as usize] ^= t;
        p.bb[man as usize] ^= f;
        p.bb[us as usize] ^= f | t;
        p.board[from as usize] = man as u8;
        p.board[to as usize] = captured as u8;
        if captured != 0 {
            p.bb[captured as usize] ^= t;
            p.bb[them as usize] ^= t;
        } else if (flags & FLAG_EN_PASSANT) != 0 {
            p.bb[(them | PAWN) as usize] ^= bit(to ^ 8);
            p.bb[them as usize] ^= bit(to ^ 8);
            p.board[(to ^ 8) as usize] = (them | PAWN) as u8;
        }
    }
    p.side = us;
    p.castling = (low >> 24) & 15;
    p.en_passant = (((undo >> 28) & 0x7F) as i32) - 1;
    p.halfmove = (undo >> 35) as i32;
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
fn lines_of(p: &mut Position, depth: i32, moves: &mut [i32], at: i32) -> u64 {
    if depth == 1 {
        return count_moves(p) as u64;
    }
    let n: i32 = write_moves(p, moves, at);
    let mut lines: u64 = 0;
    for i in at..(at + n) {
        let choices: i32 = if ((moves[i as usize] >> 12) & FLAG_PROMOTION) != 0 {
            4
        } else {
            1
        };
        for c in 0..choices {
            let undo: u64 = make(p, moves[i as usize], PROMOTIONS[c as usize] as i32);
            lines += lines_of(p, depth - 1, moves, at + MAX_MOVES);
            unmake(p, undo);
        }
    }
    lines
}

pub fn perft(p: &mut Position, depth: i32) -> u64 {
    if depth <= 0 {
        return 1;
    }
    let mut moves = vec![0; (MAX_MOVES * depth) as usize];
    let lines: u64 = lines_of(p, depth, &mut moves, 0);
    lines
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
const WORDS: i32 = 4;
#[inline(always)]
fn write_code(p: &Position, out: &mut [u64], at: i32) {
    let pawns: u64 = p.bb[1] | p.bb[9];
    let kings: u64 = p.bb[2] | p.bb[10];
    let queens: u64 = p.bb[3] | p.bb[11];
    let knights: u64 = p.bb[4] | p.bb[12];
    let rooks: u64 = p.bb[5] | p.bb[13];
    let bishops: u64 = p.bb[6] | p.bb[14];
    let mut middle: u64 = kings | queens | bishops;
    let mut last: u64 = p.bb[WHITE as usize];
    if p.castling != 0 {
        for i in 0..4 {
            if ((p.castling >> i) & 1) != 0 {
                middle |= bit(p.castling_rook[i as usize] as i32);
            }
        }
    }
    if p.en_passant != NO_SQUARE {
        last |= bit(p.en_passant);
    }
    out[at as usize] = pawns | queens | rooks;
    out[(at + 1) as usize] = middle;
    out[(at + 2) as usize] = knights | rooks | bishops;
    out[(at + 3) as usize] = if p.side == WHITE { last } else { !last };
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
const SLOT: i32 = 5;
const FIRST_BITS: i32 = 8;
#[derive(Clone)]
struct PositionSet {
    slots: Vec<u64>, // 1 << bits slots, with room for 1 << room
    spare: Vec<u64>, // the table before the last growth, for the next one
    bits: i32,
    room: i32,
    spare_room: i32,
    generation: i32,
    used: i32,
}
impl PositionSet {
    fn new() -> PositionSet {
        PositionSet {
            slots: Vec::new(),
            spare: Vec::new(),
            bits: 0,
            room: 0,
            spare_room: 0,
            generation: 0,
            used: 0,
        }
    }
}

fn set_start(s: &mut PositionSet) {
    s.bits = FIRST_BITS;
    s.room = FIRST_BITS;
    s.generation = 1;
    s.slots = vec![0; (SLOT << FIRST_BITS) as usize];
}
fn set_clear(s: &mut PositionSet) {
    while s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits) {
        s.bits -= 1; // as large as the last search needed
    }
    if s.generation > 2147483392 {
        s.generation = 0;
        for i in 0..(SLOT << s.room) {
            s.slots[i as usize] = 0;
        }
        for i in 0..(SLOT << s.spare_room) {
            s.spare[i as usize] = 0;
        }
    }
    s.generation += 1;
    s.used = 0;
}

// Where in a table of 1 << bits slots the search for a code begins.
#[inline(always)]
fn code_hash(a: u64, b: u64, c: u64, d: u64, bits: i32) -> i32 {
    let mixed: u64 = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16));
    (mixed.wrapping_mul(0x9E3779B97F4A7C15) >> (64 - bits)) as i32
}

// The slot of the code k[at..]: its own, or the free one where it goes.
#[inline(always)]
fn set_find(s: &PositionSet, k: &[u64], at: i32) -> i32 {
    let a: u64 = k[at as usize];
    let b: u64 = k[(at + 1) as usize];
    let c: u64 = k[(at + 2) as usize];
    let d: u64 = k[(at + 3) as usize];
    let mut slot: i32 = code_hash(a, b, c, d, s.bits);
    let last: i32 = (1 << s.bits) - 1;
    let mut i: i32 = SLOT * slot;
    while ((s.slots[i as usize] >> 16) as i32) == s.generation
        && (s.slots[(i + 1) as usize] != a
            || s.slots[(i + 2) as usize] != b
            || s.slots[(i + 3) as usize] != c
            || s.slots[(i + 4) as usize] != d)
    {
        slot = (slot + 1) & last;
        i = SLOT * slot;
    }
    i
}

// Twice the slots: the positions move into the other table, under a new generation.
/// Twice the slots: the positions move into the other table, under a new generation.
#[cold]
fn set_grow(s: &mut PositionSet) {
    let (size, before) = (SLOT << s.bits, s.generation);
    std::mem::swap(&mut s.slots, &mut s.spare);
    std::mem::swap(&mut s.room, &mut s.spare_room);
    s.bits += 1;
    if s.room < s.bits {
        s.slots = vec![0; (SLOT << s.bits) as usize];
        s.room = s.bits;
    }
    s.generation += 1;
    for i in (0..size as usize).step_by(SLOT as usize) {
        if (s.spare[i] >> 16) as i32 != before {
            continue;
        }
        let to = set_find(s, &s.spare, i as i32 + 1) as usize;
        s.slots[to] = (s.generation as u64) << 16 | (s.spare[i] & 0xFFFF);
        for j in 1..SLOT as usize {
            s.slots[to + j] = s.spare[i + j];
        }
    }
}

#[inline(always)]
fn set_has(s: &PositionSet, k: &[u64], at: i32) -> bool {
    ((s.slots[set_find(s, k, at) as usize] >> 16) as i32) == s.generation
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
#[inline(always)]
fn set_put(s: &mut PositionSet, k: &[u64], at: i32, tag: i32) -> i32 {
    let i: i32 = set_find(s, k, at);
    if ((s.slots[i as usize] >> 16) as i32) == s.generation {
        return (s.slots[i as usize] & 0x000000000000FFFF) as i32;
    }
    s.slots[i as usize] = ((s.generation as u64) << 16) | (tag as u64);
    for j in 0..WORDS {
        s.slots[(i + 1 + j) as usize] = k[(at + j) as usize];
    }
    s.used += 1;
    if 10 * s.used > (7 << s.bits) {
        set_grow(s);
    }
    -1
}

// A new tag for a code of the set.
#[inline(always)]
fn set_tag(s: &mut PositionSet, k: &[u64], at: i32, tag: i32) {
    let i: i32 = set_find(s, k, at);
    s.slots[i as usize] = ((s.generation as u64) << 16) | (tag as u64);
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE: i32 = 1;
const ASK_BLACK: i32 = 2;
#[inline(always)]
fn ask_bit(colour: i32) -> i32 {
    if colour == WHITE {
        ASK_WHITE
    } else {
        ASK_BLACK
    }
}

// The material test: has the mater of `flagged` too little material to mate at all?
fn material_test(p: &Position, flagged: i32) -> bool {
    let mater: i32 = flagged ^ WHITE;
    if (men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0 {
        return false;
    }
    let knights: u64 = men(p, mater | KNIGHT);
    let bishops: u64 = men(p, mater | BISHOP);
    if (knights | bishops) == 0 {
        return men(p, mater | PAWN) == 0;
    }
    if (men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0 {
        return false;
    }
    let own_knights: u64 = men(p, flagged | KNIGHT);
    let own_bishops: u64 = men(p, flagged | BISHOP);
    if knights != 0 {
        return bishops == 0 && !several(knights) && (own_knights | own_bishops | men(p, flagged | ROOK)) == 0;
    }
    let dark: bool = (bishops & DARK_SQUARES) != 0;
    let light: bool = (bishops & !DARK_SQUARES) != 0;
    if dark && light {
        return false;
    }
    (own_knights | (own_bishops & (if dark { !DARK_SQUARES } else { DARK_SQUARES }))) == 0
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
#[derive(Clone)]
struct Census {
    wp: u64,
    bp: u64,
    wk: u64,
    bk: u64,
    wb: u64,
    bb: u64,
    w_twin: u64,
    b_twin: u64,
    side: i32,
}
impl Census {
    fn new() -> Census {
        Census {
            wp: 0,
            bp: 0,
            wk: 0,
            bk: 0,
            wb: 0,
            bb: 0,
            w_twin: 0,
            b_twin: 0,
            side: 0,
        }
    }
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
#[derive(Clone)]
struct Reach {
    w_cone: u64,
    b_cone: u64,
    w_king: u64,
    b_king: u64,
    w_bish: u64,
    b_bish: u64,
    boxed: u64,
}
impl Reach {
    fn new() -> Reach {
        Reach {
            w_cone: 0,
            b_cone: 0,
            w_king: 0,
            b_king: 0,
            w_bish: 0,
            b_bish: 0,
            boxed: 0,
        }
    }
}

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
#[inline(always)]
fn fill_north(g: u64, p: u64) -> u64 {
    let a: u64 = g | (p & (g << 8));
    let q: u64 = p & (p << 8);
    let b: u64 = a | (q & (a << 16));
    let r: u64 = q & (q << 16);
    b | (r & (b << 32))
}

#[inline(always)]
fn fill_south(g: u64, p: u64) -> u64 {
    let a: u64 = g | (p & (g >> 8));
    let q: u64 = p & (p >> 8);
    let b: u64 = a | (q & (a >> 16));
    let r: u64 = q & (q >> 16);
    b | (r & (b >> 32))
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
#[inline(always)]
fn takes_south(t: u64, wall: u64) -> u64 {
    t | south(fill_south(t & !wall, !wall))
}

#[inline(always)]
fn takes_north(t: u64, wall: u64) -> u64 {
    t | north(fill_north(t & !wall, !wall))
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
#[inline(always)]
fn twin_squares(b: u64) -> u64 {
    let dark: u64 = b & DARK_SQUARES;
    let light: u64 = b & !DARK_SQUARES;
    (if several(dark) { !DARK_SQUARES } else { 0 }) | (if several(light) { DARK_SQUARES } else { 0 })
}

#[inline(always)]
fn take_census(b: &[u64], side: i32, c: &mut Census) {
    c.side = side;
    c.wp = b[(WHITE | PAWN) as usize];
    c.bp = b[(BLACK | PAWN) as usize];
    c.wk = b[(WHITE | KING) as usize];
    c.bk = b[(BLACK | KING) as usize];
    c.wb = b[(WHITE | BISHOP) as usize];
    c.bb = b[(BLACK | BISHOP) as usize];
    c.w_twin = twin_squares(c.wb);
    c.b_twin = twin_squares(c.bb);
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
#[inline(always)]
fn net_catches(hits: u64, king: u64, bishops: u64, cone: u64, mater: u64, boxed: u64, twins: u64) -> bool {
    let free: u64 = !(cone | boxed | zone(mater) | hits);
    let spare: u64 = free & !bishops;
    let two: u64 = (north(free) | south(free)) & sideways(free) & !twins;
    (hits & king & !(sideways(spare) | north(spare) | south(spare) | two)) != 0
}

// Of the sides in ask, those whose king the net can catch.
#[inline(always)]
fn net_leaks_to(c: &Census, s: &Reach, ask: i32) -> i32 {
    let mut leaks: i32 = 0;
    if (ask & ASK_WHITE) != 0 {
        let hits: u64 = diagonal(s.b_bish) | sideways(south(s.b_cone));
        if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin) {
            leaks |= ASK_WHITE;
        }
    }
    if (ask & ASK_BLACK) != 0 {
        let hits: u64 = diagonal(s.w_bish) | sideways(north(s.w_cone));
        if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin) {
            leaks |= ASK_BLACK;
        }
    }
    leaks
}

// Can a pawn promote, or a pawn capture a pawn?
#[inline(always)]
fn pawns_break(w_cone: u64, b_cone: u64) -> bool {
    ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0
}

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
fn diagonal_meets(from: i32, block: u64, squares: u64) -> bool {
    (bishop_from(from, block) & squares) != 0
}

fn stalemate_guard(mut taken: u64, reach: u64, shut: u64, enemy_king: u64, enemy_bishops: bool, block: u64) -> u64 {
    let mut guard: u64 = 0;
    while taken != 0 {
        let sq: i32 = lsb(taken);
        let pawn: u64 = bit(sq);
        let near: u64 = KING_FROM[sq as usize];
        let from: u64 = near & enemy_king;
        let mut kings: u64 = reach & !(near | pawn);
        let closed: u64 = shut | near | pawn;
        let mut held: bool = true;
        taken &= taken.wrapping_sub(1);
        while kings != 0 && held {
            let k: i32 = lsb(kings);
            kings &= kings.wrapping_sub(1);
            if (KING_FROM[k as usize] & !closed) != 0 {
                held = false;
            } else if enemy_bishops && diagonal_meets(k, block | pawn, from) {
                held = false;
            }
        }
        if held {
            guard |= pawn;
        }
    }
    guard
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
#[inline(always)]
fn check_seed(c: &Census) -> u64 {
    let white: bool = c.side == WHITE;
    let king: u64 = if white { c.wk } else { c.bk };
    let enemy: u64 = if white { c.bk } else { c.wk };
    let own: u64 = if white { c.wp } else { c.bp };
    let pawns: u64 = if white { c.bp } else { c.wp };
    if (c.wb | c.bb) != 0 {
        return king;
    }
    let checking: u64 = pawn_hits(king, white) & pawns;
    if checking == 0 {
        return king;
    }
    let steps: u64 = KING_FROM[lsb(king) as usize] & !own & !pawn_hits(pawns, !white) & !KING_FROM[lsb(enemy) as usize];
    if steps == 0 || (pawn_hits(checking, !white) & own) != 0 {
        return king;
    }
    steps
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
fn lock_level(c: &Census, frozen: u64, out: &mut Reach) -> bool {
    let wp: u64 = c.wp;
    let bp: u64 = c.bp;
    let wk: u64 = c.wk;
    let bk: u64 = c.bk;
    let white_frozen: bool = frozen == wk;
    let black_frozen: bool = frozen == bk;
    if pawns_break(
        fill_north(wp, !((bp & !wk) | frozen)),
        fill_south(bp, !((wp & !bk) | frozen)),
    ) {
        return false;
    }
    let near_white: u64 = if white_frozen { zone(wk) } else { 0 };
    let near_black: u64 = if black_frozen { zone(bk) } else { 0 };
    let w_seed: u64 = if frozen == 0 && c.side == WHITE {
        check_seed(c)
    } else {
        wk
    };
    let b_seed: u64 = if frozen == 0 && c.side == BLACK {
        check_seed(c)
    } else {
        bk
    };
    let mut w_fixed: u64 = wp;
    let mut b_fixed: u64 = bp;
    let mut w_king: u64 = w_seed;
    let mut b_king: u64 = b_seed;
    let mut w_take: u64 = w_seed;
    let mut b_take: u64 = b_seed;
    let mut w_wall: u64 = ALL;
    let mut b_wall: u64 = ALL;
    let mut w_guard: u64 = ALL;
    let mut b_guard: u64 = ALL;
    let mut changed: bool = true;
    while changed {
        let w_wall_before: u64 = w_wall;
        let b_wall_before: u64 = b_wall;
        w_wall = (wp & !(b_take & !w_guard)) | frozen;
        b_wall = (bp & !(w_take & !b_guard)) | frozen;
        let wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        let bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed {
            break;
        }
        let b_hits: u64 = sideways(south(bf));
        let w_hits: u64 = sideways(north(wf));
        let mut w: u64 = w_king;
        let mut b: u64 = b_king;
        let w_open: u64 = !(wf | b_hits | near_black);
        let b_open: u64 = !(bf | w_hits | near_white);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        let w_east: u64 = w_open & !FILE_A;
        let w_west: u64 = w_open & !FILE_H;
        let b_east: u64 = b_open & !FILE_A;
        let b_west: u64 = b_open & !FILE_H;
        let mut w_seen: u64 = 0;
        let mut b_seen: u64 = 0;
        while ((w ^ w_seen) | (b ^ b_seen)) != 0 {
            let mut v: u64 = w | (w << 8) | (w >> 8);
            let mut u: u64 = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        if (white_frozen && w != wk) || (black_frozen && b != bk) {
            return false; // the frozen king can move
        }
        let bt: u64 = takes_south(b_take | b, b_wall);
        let wt: u64 = takes_north(w_take | w, w_wall);
        let block: u64 = wf | bf;
        let w_taken: u64 = wp & bt & wf;
        let b_taken: u64 = bp & wt & bf;
        let mut wg: u64 = 0;
        let mut bg: u64 = 0;
        if c.wb == 0 && w_taken != 0 && wp == wf {
            wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.bb != 0, block);
        }
        if c.bb == 0 && b_taken != 0 && bp == bf {
            bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.wb != 0, block);
        }
        changed = wg != w_guard
            || bg != b_guard
            || wf != w_fixed
            || bf != b_fixed
            || w != w_king
            || b != b_king
            || bt != b_take
            || wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
        w_guard = wg;
        b_guard = bg;
    }
    if (w_guard | b_guard) != 0 {
        // a king that takes a guarded pawn ends the game: its reach stops there
        let w_open: u64 = !(w_fixed | sideways(south(b_fixed)) | near_black | (bp & b_guard));
        let b_open: u64 = !(b_fixed | sideways(north(w_fixed)) | near_white | (wp & w_guard));
        w_king = w_seed;
        b_king = b_seed;
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        let w_east: u64 = w_open & !FILE_A;
        let w_west: u64 = w_open & !FILE_H;
        let b_east: u64 = b_open & !FILE_A;
        let b_west: u64 = b_open & !FILE_H;
        let mut w_seen: u64 = 0;
        let mut b_seen: u64 = 0;
        while ((w_king ^ w_seen) | (b_king ^ b_seen)) != 0 {
            let mut v: u64 = w_king | (w_king << 8) | (w_king >> 8);
            let mut u: u64 = b_king | (b_king << 8) | (b_king >> 8);
            w_seen = w_king | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b_king | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w_king = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_king = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
    }
    let w_cone: u64 = fill_north(wp, !b_wall);
    let b_cone: u64 = fill_south(bp, !w_wall);
    let mut w_bish: u64 = c.wb;
    let mut b_bish: u64 = c.bb;
    if pawns_break(w_cone, b_cone) {
        return false;
    }
    if (w_bish | b_bish) != 0 {
        let open: u64 = !(w_fixed | b_fixed);
        // and both sides' bishops
        let open_east: u64 = open & !FILE_A;
        let open_west: u64 = open & !FILE_H;
        let mut wb_seen: u64 = 0;
        let mut bb_seen: u64 = 0;
        while ((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0 {
            let mut v: u64 = (w_bish << 8) | (w_bish >> 8);
            let mut u: u64 = (b_bish << 8) | (b_bish >> 8);
            wb_seen = w_bish | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb_seen = b_bish | ((u << 1) & open_east) | ((u >> 1) & open_west);
            v = (wb_seen << 8) | (wb_seen >> 8);
            u = (bb_seen << 8) | (bb_seen >> 8);
            w_bish = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west);
            b_bish = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west);
        }
        if ((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0 {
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
    true
}

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
const MAX_PAIRS: i32 = 3;

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
#[derive(Clone)]
struct Family {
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
}
impl Family {
    fn new() -> Family {
        Family {
            wp: 0,
            bp: 0,
            wall: 0,
            w_king: 0,
            b_king: 0,
            w_take: 0,
            b_take: 0,
            w_bish: 0,
            b_bish: 0,
            w_cone: 0,
            b_cone: 0,
            w_fixed: 0,
            b_fixed: 0,
        }
    }
}

// lock_level on a family, in place.
fn family_level(c: &Census, g: &mut Family, frozen: u64) -> bool {
    let wp: u64 = g.wp;
    let bp: u64 = g.bp;
    let wk: u64 = c.wk;
    let bk: u64 = c.bk;
    let wall: u64 = g.wall | frozen;
    let white_frozen: bool = frozen == wk;
    let black_frozen: bool = frozen == bk;
    let near_white: u64 = if white_frozen { zone(wk) } else { 0 };
    let near_black: u64 = if black_frozen { zone(bk) } else { 0 };
    if pawns_break(
        fill_north(wp, !((bp & !g.w_take) | wall)),
        fill_south(bp, !((wp & !g.b_take) | wall)),
    ) {
        return false;
    }
    let mut w_fixed: u64 = wp;
    let mut b_fixed: u64 = bp;
    let mut w_king: u64 = g.w_king;
    let mut b_king: u64 = g.b_king;
    let mut w_take: u64 = g.w_take;
    let mut b_take: u64 = g.b_take;
    let mut w_wall: u64 = ALL;
    let mut b_wall: u64 = ALL;
    let mut changed: bool = true;
    while changed {
        let w_wall_before: u64 = w_wall;
        let b_wall_before: u64 = b_wall;
        w_wall = (wp & !b_take) | wall;
        b_wall = (bp & !w_take) | wall;
        let wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        let bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed {
            break;
        }
        let mut w: u64 = w_king;
        let mut b: u64 = b_king;
        let w_open: u64 = !(wf | sideways(south(bf)) | near_black);
        let b_open: u64 = !(bf | sideways(north(wf)) | near_white);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        let w_east: u64 = w_open & !FILE_A;
        let w_west: u64 = w_open & !FILE_H;
        let b_east: u64 = b_open & !FILE_A;
        let b_west: u64 = b_open & !FILE_H;
        let mut w_seen: u64 = 0;
        let mut b_seen: u64 = 0;
        while ((w ^ w_seen) | (b ^ b_seen)) != 0 {
            let mut v: u64 = w | (w << 8) | (w >> 8);
            let mut u: u64 = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        if (white_frozen && w != wk) || (black_frozen && b != bk) {
            return false;
        }
        let bt: u64 = takes_south(b_take | b, b_wall);
        let wt: u64 = takes_north(w_take | w, w_wall);
        changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take;
        w_fixed = wf;
        b_fixed = bf;
        w_king = w;
        b_king = b;
        w_take = wt;
        b_take = bt;
    }
    let w_cone: u64 = fill_north(wp, !b_wall);
    let b_cone: u64 = fill_south(bp, !w_wall);
    let mut w_bish: u64 = g.w_bish;
    let mut b_bish: u64 = g.b_bish;
    if pawns_break(w_cone, b_cone) {
        return false;
    }
    if (w_bish | b_bish) != 0 {
        let open: u64 = !(w_fixed | b_fixed);
        // and both sides' bishops
        let open_east: u64 = open & !FILE_A;
        let open_west: u64 = open & !FILE_H;
        let mut wb_seen: u64 = 0;
        let mut bb_seen: u64 = 0;
        while ((w_bish ^ wb_seen) | (b_bish ^ bb_seen)) != 0 {
            let mut v: u64 = (w_bish << 8) | (w_bish >> 8);
            let mut u: u64 = (b_bish << 8) | (b_bish >> 8);
            wb_seen = w_bish | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb_seen = b_bish | ((u << 1) & open_east) | ((u >> 1) & open_west);
            v = (wb_seen << 8) | (wb_seen >> 8);
            u = (bb_seen << 8) | (bb_seen >> 8);
            w_bish = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west);
            b_bish = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west);
        }
        if ((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0 {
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
    true
}

// A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
// that have not moved; they must be fixed.
fn family_proves(c: &Census, g: &mut Family, frozen: u64, held: u64, ask: i32) -> i32 {
    if !family_level(c, g, frozen) {
        return 0;
    }
    if (held & !(g.w_fixed | g.b_fixed)) != 0 {
        return 0;
    }
    let mut s = Reach::new();
    s.w_cone = g.w_cone;
    s.b_cone = g.b_cone;
    s.w_king = g.w_king;
    s.b_king = g.b_king;
    s.w_bish = g.w_bish;
    s.b_bish = g.b_bish;
    s.boxed = 0;
    ask & !net_leaks_to(c, &s, ask)
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
static POWER_OF_3: [u8; 4] = [1, 3, 9, 27];
fn families_prove(c: &Census, first: &Family, mut gaps: u64, k: i32, frozen: u64, mut ask: i32) -> i32 {
    let mut sets = [0u64; 162]; // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    let mut gap = [0u64; 3];
    for i in 0..k {
        gap[i as usize] = bit(lsb(gaps));
        gaps &= gaps.wrapping_sub(1);
    }
    sets[0] = first.w_king;
    sets[1] = first.b_king;
    sets[2] = first.w_take;
    sets[3] = first.b_take;
    sets[4] = first.w_bish;
    sets[5] = first.b_bish;
    for f in 1..(POWER_OF_3[k as usize] as i32) {
        if ask == 0 {
            return 0;
        }
        let mut g = Family::new();
        g.wp = c.wp;
        g.bp = c.bp;
        g.wall = 0;
        g.w_king = 0;
        g.b_king = 0;
        g.w_take = 0;
        g.b_take = 0;
        g.w_bish = 0;
        g.b_bish = 0;
        let mut held: u64 = 0;
        let mut rest: i32 = f;
        for i in 0..k {
            let state: i32 = rest % 3;
            let pawn: u64 = if state == 1 {
                south(gap[i as usize])
            } else {
                north(gap[i as usize])
            };
            rest /= 3;
            if state == 0 {
                g.wall |= gap[i as usize];
                held |= south(gap[i as usize]) | north(gap[i as usize]);
                continue;
            }
            if state == 1 {
                g.wp = (g.wp & !pawn) | gap[i as usize];
            } else {
                g.bp = (g.bp & !pawn) | gap[i as usize];
            }
            let from: i32 = 6 * (f - state * (POWER_OF_3[i as usize] as i32));
            g.w_king |= sets[from as usize] & !gap[i as usize];
            g.b_king |= sets[(from + 1) as usize] & !gap[i as usize];
            g.w_take |= sets[(from + 2) as usize];
            g.b_take |= sets[(from + 3) as usize];
            g.w_bish |= sets[(from + 4) as usize] & !gap[i as usize];
            g.b_bish |= sets[(from + 5) as usize] & !gap[i as usize];
        }
        ask = family_proves(c, &mut g, frozen, held, ask);
        sets[(6 * f) as usize] = g.w_king;
        sets[(6 * f + 1) as usize] = g.b_king;
        sets[(6 * f + 2) as usize] = g.w_take;
        sets[(6 * f + 3) as usize] = g.b_take;
        sets[(6 * f + 4) as usize] = g.w_bish;
        sets[(6 * f + 5) as usize] = g.b_bish;
    }
    ask
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
fn pairs_level(c: &Census, gaps: u64, k: i32, frozen: u64, ask: i32) -> i32 {
    let mut rest: i32 = ask;
    let mut proven: i32 = 0;
    let mut s = Reach::new();
    if k <= MAX_PAIRS {
        let mut g = Family::new();
        g.wp = c.wp;
        g.bp = c.bp;
        g.wall = gaps;
        g.w_king = c.wk;
        g.b_king = c.bk;
        g.w_take = c.wk;
        g.b_take = c.bk;
        g.w_bish = c.wb;
        g.b_bish = c.bb;
        if !family_level(c, &mut g, frozen) {
            return 0;
        }
        s.w_cone = g.w_cone;
        s.b_cone = g.b_cone;
        s.w_king = g.w_king;
        s.b_king = g.b_king;
        s.w_bish = g.w_bish;
        s.b_bish = g.b_bish;
        s.boxed = 0;
        if ((south(gaps) | north(gaps)) & !(g.w_fixed | g.b_fixed)) == 0 {
            rest = ask & !net_leaks_to(c, &s, ask);
            if rest != 0 {
                proven = families_prove(c, &g, gaps, k, frozen, rest);
            }
        }
        rest &= !proven;
    }
    if rest != 0 && lock_level(c, frozen, &mut s) {
        proven |= rest & !net_leaks_to(c, &s, rest);
    }
    proven
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
#[derive(Clone)]
struct Boxes {
    wx: u64,
    bx: u64,
    w_steps: u64,
    b_steps: u64,
    wk_holds: bool,
    bk_holds: bool,
}
impl Boxes {
    fn new() -> Boxes {
        Boxes {
            wx: 0,
            bx: 0,
            w_steps: 0,
            b_steps: 0,
            wk_holds: false,
            bk_holds: false,
        }
    }
}

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
fn boxed_steps(mut knights: u64, rooks: u64, queens: u64, own: u64) -> u64 {
    let straight: u64 = rooks | queens;
    let mut steps: u64 = sideways(straight) | north(straight) | south(straight) | diagonal(queens);
    if (steps & !own) != 0 {
        return 0;
    }
    while knights != 0 {
        steps |= KNIGHT_FROM[lsb(knights) as usize];
        knights &= knights.wrapping_sub(1);
    }
    if (steps & !own) != 0 {
        0
    } else {
        steps
    }
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
fn still_bishops(b: u64, held: u64, enemy_reach: u64) -> u64 {
    let mut still: u64 = b & !enemy_reach;
    let mut last: u64 = 0;
    while still != last {
        let mut m: u64 = still;
        last = still;
        while m != 0 {
            let one: u64 = bit(lsb(m));
            m &= m.wrapping_sub(1);
            if (diagonal(one) & !(held | last)) != 0 {
                still &= !one;
            }
        }
    }
    still
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
fn boxed_level(c: &Census, x: &Boxes, frozen: u64, out: &mut Reach) -> bool {
    let wp: u64 = c.wp;
    let bp: u64 = c.bp;
    let wk: u64 = c.wk;
    let bk: u64 = c.bk;
    let wx: u64 = x.wx;
    let bx: u64 = x.bx;
    let white_frozen: bool = frozen == wk;
    let black_frozen: bool = frozen == bk;
    let near_white: u64 = if white_frozen { zone(wk) } else { 0 };
    let near_black: u64 = if black_frozen { zone(bk) } else { 0 };
    let mut w_cone: u64 = wp;
    let mut b_cone: u64 = bp;
    let mut w_fixed: u64 = wp;
    let mut b_fixed: u64 = bp;
    let mut w_king: u64 = wk;
    let mut b_king: u64 = bk;
    let mut w_bish: u64 = c.wb;
    let mut b_bish: u64 = c.bb;
    let mut w_take: u64 = wk;
    let mut b_take: u64 = bk;
    let mut changed: bool = true;
    while changed {
        let w_boxed: u64 = wx & !(b_king | b_bish);
        let b_boxed: u64 = bx & !(w_king | w_bish);
        let walls: u64 = frozen | w_boxed | b_boxed;
        let w_wall: u64 = (wp & !b_take) | walls;
        let b_wall: u64 = (bp & !w_take) | walls;
        let wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        let bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        let wc: u64 = fill_north(w_cone, !b_wall);
        let bc: u64 = fill_south(b_cone, !w_wall);
        let w_still: u64 = still_bishops(c.wb, wf | w_boxed, b_king | b_bish);
        let b_still: u64 = still_bishops(c.bb, bf | b_boxed, w_king | w_bish);
        let mut w: u64 = w_king;
        let mut b: u64 = b_king;
        let mut wb: u64 = w_bish;
        let mut bb: u64 = b_bish;
        let open: u64 = !(wf | bf);
        let w_open: u64 = !(wf | sideways(south(bf)) | near_black | w_boxed | w_still);
        let b_open: u64 = !(bf | sideways(north(wf)) | near_white | b_boxed | b_still);
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        let w_east: u64 = w_open & !FILE_A;
        let w_west: u64 = w_open & !FILE_H;
        let b_east: u64 = b_open & !FILE_A;
        let b_west: u64 = b_open & !FILE_H;
        let mut w_seen: u64 = 0;
        let mut b_seen: u64 = 0;
        while ((w ^ w_seen) | (b ^ b_seen)) != 0 {
            let mut v: u64 = w | (w << 8) | (w >> 8);
            let mut u: u64 = b | (b << 8) | (b >> 8);
            w_seen = w | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b_seen = b | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
            v = w_seen | (w_seen << 8) | (w_seen >> 8);
            u = b_seen | (b_seen << 8) | (b_seen >> 8);
            w = w_seen | (v & w_open) | ((v << 1) & w_east) | ((v >> 1) & w_west);
            b = b_seen | (u & b_open) | ((u << 1) & b_east) | ((u >> 1) & b_west);
        }
        // and both sides' bishops
        let open_east: u64 = open & !FILE_A;
        let open_west: u64 = open & !FILE_H;
        let mut wb_seen: u64 = 0;
        let mut bb_seen: u64 = 0;
        while ((wb ^ wb_seen) | (bb ^ bb_seen)) != 0 {
            let mut v: u64 = (wb << 8) | (wb >> 8);
            let mut u: u64 = (bb << 8) | (bb >> 8);
            wb_seen = wb | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb_seen = bb | ((u << 1) & open_east) | ((u >> 1) & open_west);
            v = (wb_seen << 8) | (wb_seen >> 8);
            u = (bb_seen << 8) | (bb_seen >> 8);
            wb = wb_seen | ((v << 1) & open_east) | ((v >> 1) & open_west);
            bb = bb_seen | ((u << 1) & open_east) | ((u >> 1) & open_west);
        }
        let bt: u64 = takes_south(b_take | b, b_wall);
        let wt: u64 = takes_north(w_take | w, w_wall);
        changed = wc != w_cone
            || bc != b_cone
            || wf != w_fixed
            || bf != b_fixed
            || w != w_king
            || b != b_king
            || wb != w_bish
            || bb != b_bish
            || bt != b_take
            || wt != w_take;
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
    let w_last: u64 = wx & !(b_king | b_bish);
    let b_last: u64 = bx & !(w_king | w_bish);
    if pawns_break(w_cone, b_cone) {
        return false;
    }
    if ((north(sideways(w_cone)) & bx) | (south(sideways(b_cone)) & wx)) != 0 {
        return false; // a pawn can take one
    }
    if (white_frozen && w_king != wk) || (black_frozen && b_king != bk) {
        return false;
    }
    if ((diagonal(w_bish) & b_cone) | (diagonal(b_bish) & w_cone)) != 0 {
        return false;
    }
    // does every step square stay held?
    let w_held: u64 = w_fixed
        | w_last
        | still_bishops(c.wb, w_fixed | w_last, b_king | b_bish)
        | (if white_frozen && x.wk_holds { wk } else { 0 });
    let b_held: u64 = b_fixed
        | b_last
        | still_bishops(c.bb, b_fixed | b_last, w_king | w_bish)
        | (if black_frozen && x.bk_holds { bk } else { 0 });
    if ((x.w_steps & !w_held) | (x.b_steps & !b_held)) != 0 {
        return false;
    }
    out.w_cone = w_cone;
    out.b_cone = b_cone;
    out.w_king = w_king;
    out.b_king = b_king;
    out.w_bish = w_bish;
    out.b_bish = b_bish;
    out.boxed = wx | bx;
    true
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
fn rook_or_queen_free(b: &[u64]) -> bool {
    let w: u64 = b[(WHITE | ROOK) as usize] | b[(WHITE | QUEEN) as usize];
    let v: u64 = b[(BLACK | ROOK) as usize] | b[(BLACK | QUEEN) as usize];
    ((sideways(w) & !b[WHITE as usize]) | (sideways(v) & !b[BLACK as usize])) != 0
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
fn boxed_test(b: &[u64], side: i32, castling: i32, ask: i32) -> i32 {
    let wk: u64 = b[(WHITE | KING) as usize];
    let bk: u64 = b[(BLACK | KING) as usize];
    let none: u64 = 0;
    let mut x = Boxes::new();
    x.wx = b[(WHITE | KNIGHT) as usize] | b[(WHITE | ROOK) as usize] | b[(WHITE | QUEEN) as usize];
    x.bx = b[(BLACK | KNIGHT) as usize] | b[(BLACK | ROOK) as usize] | b[(BLACK | QUEEN) as usize];
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    x.wk_holds =
        (castling & 3) == 0 && (b[(WHITE | ROOK) as usize] & (((wk & bit(6)) >> 1) | ((wk & bit(2)) << 1))) == 0;
    x.bk_holds =
        (castling & 12) == 0 && (b[(BLACK | ROOK) as usize] & (((bk & bit(62)) >> 1) | ((bk & bit(58)) << 1))) == 0;
    x.w_steps = boxed_steps(
        b[(WHITE | KNIGHT) as usize],
        b[(WHITE | ROOK) as usize],
        b[(WHITE | QUEEN) as usize],
        b[WHITE as usize] & !(if x.wk_holds { none } else { wk }),
    );
    if x.wx != 0 && x.w_steps == 0 {
        return 0;
    }
    x.b_steps = boxed_steps(
        b[(BLACK | KNIGHT) as usize],
        b[(BLACK | ROOK) as usize],
        b[(BLACK | QUEEN) as usize],
        b[BLACK as usize] & !(if x.bk_holds { none } else { bk }),
    );
    if x.bx != 0 && x.b_steps == 0 {
        return 0;
    }
    let mut c = Census::new();
    take_census(b, side, &mut c);
    let held: u64 = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
    let mut open: i32 = ask;
    let mut s = Reach::new();
    for i in 0..3 {
        if open == 0 {
            break;
        }
        let frozen: u64 = if i == 0 {
            0
        } else {
            if i == 1 {
                wk
            } else {
                bk
            }
        };
        let own: u64 = if i == 1 { x.wx | c.wb } else { x.bx | c.bb };
        if frozen != 0 && (KING_FROM[lsb(frozen) as usize] & !(held | own)) != 0 {
            continue;
        }
        if boxed_level(&c, &x, frozen, &mut s) {
            open = net_leaks_to(&c, &s, open);
        }
    }
    ask & !open
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
fn mater_stuck(b: &[u64], flagged: i32) -> bool {
    let mater: i32 = flagged ^ WHITE;
    let white: bool = flagged == WHITE;
    let pawns: u64 = b[(flagged | PAWN) as usize];
    let king: u64 = b[(flagged | KING) as usize];
    let enemy_pawns: u64 = b[(mater | PAWN) as usize];
    let enemy_king: u64 = b[(mater | KING) as usize];
    let occ: u64 = pawns | king | enemy_pawns | enemy_king;
    let up: u64 = ahead(pawns, white);
    let enemy_up: u64 = ahead(enemy_pawns, !white);
    if (enemy_up & !occ) != 0 && (up & !occ) != 0 {
        return false;
    }
    let hits: u64 = pawn_hits(pawns, white);
    let enemy_hits: u64 = pawn_hits(enemy_pawns, !white);
    if (hits & (enemy_pawns | enemy_king)) != 0 {
        return false; // a capture is left
    }
    let one: u64 = up & !occ;
    let two: u64 = ahead(one & (if white { RANK_3 } else { RANK_6 }), white) & !occ;
    let pushes: u64 = one | two;
    let near: u64 = KING_FROM[lsb(enemy_king) as usize];
    let steps: u64 = KING_FROM[lsb(king) as usize] & !pawns & !enemy_hits & !near;
    let check: bool = (king & enemy_hits) != 0;
    if check && steps == 0 {
        return false; // mated now
    }
    let stays: bool = pushes != 0 && !check; // a pawn moves instead: the king stays
    if steps == 0 && !stays {
        return true; // stalemate now
    }
    let mut covered: u64 = if stays { KING_FROM[lsb(king) as usize] } else { ALL }; // next to the king wherever it goes
    let mut m: u64 = steps;
    while m != 0 {
        covered &= KING_FROM[lsb(m) as usize];
        m &= m.wrapping_sub(1);
    }
    if (enemy_up & !(pawns | enemy_pawns | enemy_king | (if steps == 0 { king } else { 0 }))) != 0 {
        return false; // a pawn may be freed
    }
    if (enemy_hits & pawns) != 0 {
        return false; // or take one
    }
    let blocked: u64 = pawns & ahead(up & occ, !white); // these pawns keep their attacks
    if (near & !(enemy_pawns | pawn_hits(blocked, white) | covered)) != 0 {
        return false;
    }
    if (pushes & (enemy_hits | near)) != 0 {
        return false; // a push opens a capture
    }
    (two & sideways(enemy_pawns)) == 0 // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
fn forced_step(b: &[u64], side: i32, after: &mut [u64]) -> bool {
    let them: i32 = side ^ WHITE;
    let white: bool = side == WHITE;
    let king: u64 = b[(side | KING) as usize];
    let own: u64 = b[(side | PAWN) as usize];
    let enemies: u64 = b[(them | PAWN) as usize];
    let checking: u64 = pawn_hits(king, white) & enemies;
    let step: u64 = KING_FROM[lsb(king) as usize]
        & !own
        & !pawn_hits(enemies, !white)
        & !KING_FROM[lsb(b[(them | KING) as usize]) as usize];
    if step == 0 || several(step) || (pawn_hits(checking, !white) & own) != 0 {
        return false;
    }
    for i in 0..16 {
        after[i as usize] = b[i as usize];
    }
    after[(side | KING) as usize] = step;
    after[side as usize] = (b[side as usize] & !king) | step;
    after[(them | PAWN) as usize] = enemies & !step;
    after[them as usize] = b[them as usize] & !step;
    true
}

// One level: of the sides in open, those it leaves open.
#[inline(always)]
fn one_level(c: &Census, gaps: u64, frozen: u64, open: i32) -> i32 {
    if gaps != 0 {
        return open & !pairs_level(c, gaps, count(gaps), frozen, open);
    }
    let mut s = Reach::new();
    if !lock_level(c, frozen, &mut s) {
        return open;
    }
    net_leaks_to(c, &s, open)
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
fn simple_test(b: &[u64], side: i32, ask: i32) -> i32 {
    let mut c = Census::new();
    take_census(b, side, &mut c);
    let gaps: u64 = north(c.wp) & south(c.bp) & !(c.wp | c.bp);
    let mut open: i32 = one_level(&c, gaps, 0, ask);
    if open != 0 {
        let held: u64 = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
        if (KING_FROM[lsb(c.wk) as usize] & !held) == 0 {
            open = one_level(&c, gaps, c.wk, open);
        }
        if open != 0 && (KING_FROM[lsb(c.bk) as usize] & !held) == 0 {
            open = one_level(&c, gaps, c.bk, open);
        }
        if (open & ask_bit(side)) != 0 && (c.wb | c.bb) == 0 && mater_stuck(b, side) {
            open &= !ask_bit(side);
        }
    }
    ask & !open
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
fn lock_board(b: &[u64], side: i32, castling: i32, ask: i32) -> i32 {
    let bishops: u64 = b[(WHITE | BISHOP) as usize] | b[(BLACK | BISHOP) as usize];
    let simple: u64 = b[(WHITE | PAWN) as usize]
        | b[(BLACK | PAWN) as usize]
        | b[(WHITE | KING) as usize]
        | b[(BLACK | KING) as usize]
        | bishops;
    if (b[WHITE as usize] | b[BLACK as usize]) != simple {
        return if rook_or_queen_free(b) {
            0
        } else {
            boxed_test(b, side, castling, ask)
        };
    }
    if bishops == 0 && (pawn_hits(b[(side | KING) as usize], side == WHITE) & b[((side ^ WHITE) | PAWN) as usize]) != 0
    {
        let mut after = [0u64; 16];
        if forced_step(b, side, &mut after) {
            return simple_test(&after, side ^ WHITE, ask);
        }
    }
    simple_test(b, side, ask)
}

fn lock_test(p: &Position, ask: i32) -> i32 {
    if p.en_passant != NO_SQUARE {
        0
    } else {
        lock_board(&p.bb, p.side, p.castling, ask)
    }
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
const TEST_MATERIAL: i32 = 1;
const TEST_LOCK: i32 = 2;
const TEST_BOTH: i32 = 3;

// Of the sides in ask, those the static tests in `tests` prove.
fn static_tests(p: &Position, ask: i32, tests: i32) -> i32 {
    let mut proven: i32 = 0;
    if (tests & TEST_MATERIAL) != 0 {
        if (ask & ASK_WHITE) != 0 && material_test(p, WHITE) {
            proven |= ASK_WHITE;
        }
        if (ask & ASK_BLACK) != 0 && material_test(p, BLACK) {
            proven |= ASK_BLACK;
        }
    }
    if (tests & TEST_LOCK) != 0 && (ask & !proven) != 0 {
        proven |= lock_test(p, ask & !proven);
    }
    proven
}

// Is the side to move in a pawn's check?
#[inline(always)]
fn pawn_check(p: &Position) -> bool {
    (pawn_hits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0
}

// ==== 9. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
fn can_move(b: &[u64], mover: i32, en_passant: i32) -> bool {
    let other: i32 = mover ^ WHITE;
    let white: bool = mover == WHITE;
    let mut pawns: u64 = b[(mover | PAWN) as usize];
    let king: u64 = b[(mover | KING) as usize];
    let occ: u64 = b[WHITE as usize] | b[BLACK as usize];
    let k: i32 = lsb(king);
    let steps: u64 = KING_FROM[k as usize] & !b[mover as usize];
    if steps != 0 && (steps & !attacks_of(b, other, occ & !king)) != 0 {
        return true;
    }
    if pawns == 0 {
        return false;
    }
    let bishops: u64 = b[(other | BISHOP) as usize] | b[(other | QUEEN) as usize];
    let rooks: u64 = b[(other | ROOK) as usize] | b[(other | QUEEN) as usize];
    let checking: u64 = (pawn_hits(king, white) & b[(other | PAWN) as usize])
        | (KNIGHT_FROM[k as usize] & b[(other | KNIGHT) as usize])
        | sliders_on(k, occ, bishops, rooks);
    if several(checking) {
        return false;
    }
    let evade: u64 = if checking == 0 {
        ALL
    } else {
        squares_between(k, lsb(checking)) | checking
    };
    let mut pinned: u64 = 0;
    let mut snipers: u64 = snipers_on(k, bishops, rooks);
    while snipers != 0 {
        let on_line: u64 = squares_between(k, lsb(snipers)) & occ;
        snipers &= snipers.wrapping_sub(1);
        if on_line != 0 && !several(on_line) {
            pinned |= on_line & pawns;
        }
    }
    let passant: u64 = if en_passant < 64 { bit(en_passant) } else { 0 };
    while pawns != 0 {
        let from: i32 = lsb(pawns);
        let pawn: u64 = bit(from);
        let one: u64 = ahead(pawn, white) & !occ;
        let two: u64 = ahead(one & (if white { RANK_3 } else { RANK_6 }), white) & !occ;
        let hits: u64 = pawn_hits(pawn, white);
        let line: u64 = if (pinned & pawn) != 0 {
            line_through(k, from)
        } else {
            ALL
        };
        let capture: u64 = hits & passant & line;
        pawns &= pawns.wrapping_sub(1);
        if ((one | two | (hits & b[other as usize])) & line & evade) != 0 {
            return true;
        }
        // an en passant capture answers the check of the pawn it takes too
        if capture != 0 && (checking == 0 || ((ahead(capture, !white) & checking) | (evade & capture)) != 0) {
            return true;
        }
    }
    false
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
fn leaves_a_move(
    b: &[u64],
    side: i32,
    from: i32,
    to: i32,
    kind: i32,
    now: i32,
    two: bool,
    en_passant: bool,
    quiet: bool,
) -> bool {
    let mater: i32 = side ^ WHITE;
    let mut after = [0u64; 16];
    let t: u64 = bit(to);
    let taken: u64 = if en_passant {
        ahead(t, mater == WHITE)
    } else {
        t & b[mater as usize]
    };
    for i in 0..16 {
        after[i as usize] = b[i as usize];
    }
    after[(side | kind) as usize] ^= bit(from);
    after[side as usize] ^= bit(from) | t;
    after[(mater | PAWN) as usize] &= !taken;
    after[mater as usize] &= !taken;
    after[(side | now) as usize] |= t;
    if can_move(&after, mater, if two { (from + to) >> 1 } else { 64 }) {
        return true;
    }
    quiet
        && (attacks_of(&after, side, after[WHITE as usize] | after[BLACK as usize]) & after[(mater | KING) as usize])
            != 0
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
static PIECE_KINDS: [u8; 4] = [KNIGHT as u8, BISHOP as u8, ROOK as u8, QUEEN as u8];
fn every_move_sticks(b: &[u64], side: i32, castling: i32, en_passant: i32, quiet: bool, none_is_right: bool) -> bool {
    let mater: i32 = side ^ WHITE;
    let white: bool = side == WHITE;
    let enemy_pawns: u64 = b[(mater | PAWN) as usize];
    let enemy_king: u64 = b[(mater | KING) as usize];
    let own: u64 = b[side as usize];
    let king: u64 = b[(side | KING) as usize];
    let occ: u64 = b[WHITE as usize] | b[BLACK as usize];
    if b[mater as usize] != (enemy_pawns | enemy_king) {
        return false;
    }
    if (castling & (if white { 3 } else { 12 })) != 0 {
        return false;
    }
    let enemy_hits: u64 = pawn_hits(enemy_pawns, !white);
    if !quiet && (several(ahead(enemy_pawns, !white) & !occ) || several(enemy_hits & own)) {
        return false;
    }
    let checking: u64 = pawn_hits(king, white) & enemy_pawns;
    let check: bool = checking != 0;
    let twice: bool = several(checking);
    let mut any: bool = false;
    if twice && !quiet {
        return false;
    }
    // in check: the king's steps, and taking the checking pawn
    let allowed: u64 = if !check {
        ALL
    } else {
        if twice {
            0
        } else {
            checking
        }
    };
    let k: i32 = lsb(king);
    let mut targets: u64 = KING_FROM[k as usize] & !own & !enemy_hits & !KING_FROM[lsb(enemy_king) as usize];
    while targets != 0 {
        any = true;
        if leaves_a_move(b, side, k, lsb(targets), KING, KING, false, false, quiet) {
            return false;
        }
        targets &= targets.wrapping_sub(1);
    }
    for i in 0..4 {
        let kind: i32 = PIECE_KINDS[i as usize] as i32;
        let mut pieces: u64 = b[(side | kind) as usize];
        while pieces != 0 {
            let from: i32 = lsb(pieces);
            pieces &= pieces.wrapping_sub(1);
            targets = 0;
            if kind == KNIGHT {
                targets = KNIGHT_FROM[from as usize];
            }
            if kind == BISHOP || kind == QUEEN {
                targets |= bishop_from(from, occ);
            }
            if kind == ROOK || kind == QUEEN {
                targets |= rook_from(from, occ);
            }
            targets &= !own & allowed;
            while targets != 0 {
                any = true;
                if leaves_a_move(b, side, from, lsb(targets), kind, kind, false, false, quiet) {
                    return false;
                }
                targets &= targets.wrapping_sub(1);
            }
        }
    }
    let mut passant: u64 = if en_passant == NO_SQUARE { 0 } else { bit(en_passant) };
    let mut pawns: u64 = b[(side | PAWN) as usize];
    if check && (twice || (ahead(passant, !white) & checking) == 0) {
        passant = 0;
    }
    while pawns != 0 {
        let from: i32 = lsb(pawns);
        let hits: u64 = pawn_hits(bit(from), white);
        let one: u64 = if check { 0 } else { ahead(bit(from), white) & !occ };
        let two: u64 = ahead(one & (if white { RANK_3 } else { RANK_6 }), white) & !occ;
        pawns &= pawns.wrapping_sub(1);
        targets = one | two | (hits & b[mater as usize] & allowed) | (hits & passant);
        while targets != 0 {
            let to: i32 = lsb(targets);
            any = true;
            targets &= targets.wrapping_sub(1);
            if to < 8 || to > 55 {
                for i in 0..4 {
                    if leaves_a_move(
                        b,
                        side,
                        from,
                        to,
                        PAWN,
                        PIECE_KINDS[i as usize] as i32,
                        false,
                        false,
                        quiet,
                    ) {
                        return false;
                    }
                }
            } else if leaves_a_move(
                b,
                side,
                from,
                to,
                PAWN,
                PAWN,
                (two & bit(to)) != 0,
                (hits & passant & bit(to)) != 0,
                quiet,
            ) {
                return false;
            }
        }
    }
    any || (if quiet { none_is_right } else { !check })
}

// The stuck mater, for the side to move.
fn stuck_mater(p: &Position, flagged: i32) -> bool {
    p.side == flagged && every_move_sticks(&p.bb, flagged, p.castling, p.en_passant, false, true)
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
fn only_move(b: &[u64], side: i32) -> i32 {
    let other: i32 = side ^ WHITE;
    let mut move_: i32 = -1;
    let white: bool = side == WHITE;
    let mut pawns: u64 = b[(side | PAWN) as usize];
    let king: u64 = b[(side | KING) as usize];
    let occ: u64 = b[WHITE as usize] | b[BLACK as usize];
    let k: i32 = lsb(king);
    let mut steps: u64 = KING_FROM[k as usize] & !b[side as usize];
    if steps != 0 {
        steps &= !attacks_of(b, other, occ & !king);
    }
    if several(steps) {
        return -1;
    }
    if steps != 0 {
        move_ = k | (lsb(steps) << 6);
    }
    let bishops: u64 = b[(other | BISHOP) as usize] | b[(other | QUEEN) as usize];
    let rooks: u64 = b[(other | ROOK) as usize] | b[(other | QUEEN) as usize];
    let checking: u64 = (pawn_hits(king, white) & b[(other | PAWN) as usize])
        | (KNIGHT_FROM[k as usize] & b[(other | KNIGHT) as usize])
        | sliders_on(k, occ, bishops, rooks);
    if several(checking) {
        return move_;
    }
    let evade: u64 = if checking == 0 {
        ALL
    } else {
        squares_between(k, lsb(checking)) | checking
    };
    let mut pinned: u64 = 0;
    let mut snipers: u64 = snipers_on(k, bishops, rooks);
    while snipers != 0 {
        let on_line: u64 = squares_between(k, lsb(snipers)) & occ;
        snipers &= snipers.wrapping_sub(1);
        if on_line != 0 && !several(on_line) {
            pinned |= on_line & pawns;
        }
    }
    while pawns != 0 {
        let from: i32 = lsb(pawns);
        let pawn: u64 = bit(from);
        let one: u64 = ahead(pawn, white) & !occ;
        let two: u64 = ahead(one & (if white { RANK_3 } else { RANK_6 }), white) & !occ;
        let mut targets: u64 = (one | two | (pawn_hits(pawn, white) & b[other as usize])) & evade;
        pawns &= pawns.wrapping_sub(1);
        if (pinned & pawn) != 0 {
            targets &= line_through(k, from);
        }
        if targets == 0 {
            continue;
        }
        if move_ >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0 {
            return -1; // a promotion is four moves
        }
        move_ = from | (lsb(targets) << 6);
    }
    move_
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
fn stalemated_on(b: &[u64], side: i32, castling: i32, flagged: i32) -> bool {
    let mater: i32 = flagged ^ WHITE;
    if b[flagged as usize] != (b[(flagged | PAWN) as usize] | b[(flagged | KING) as usize]) {
        return false;
    }
    if (b[(mater | KNIGHT) as usize] | b[(mater | ROOK) as usize] | b[(mater | QUEEN) as usize]) != 0 {
        return false;
    }
    if side == mater {
        return every_move_sticks(b, mater, castling, NO_SQUARE, true, false);
    }
    let move_: i32 = only_move(b, flagged);
    if move_ < 0 {
        return false;
    }
    let from: i32 = move_ & 63;
    let to: i32 = move_ >> 6;
    let f: u64 = bit(from);
    let t: u64 = bit(to);
    let mut after = [0u64; 16];
    for i in 0..16 {
        after[i as usize] = b[i as usize];
    }
    after[(mater | PAWN) as usize] &= !t;
    after[(mater | BISHOP) as usize] &= !t;
    after[mater as usize] &= !t;
    after[(flagged
        | (if (b[(flagged | KING) as usize] & f) != 0 {
            KING
        } else {
            PAWN
        })) as usize] ^= f | t;
    after[flagged as usize] ^= f | t;
    let two: bool = (b[(flagged | PAWN) as usize] & f) != 0 && (to == from + 16 || from == to + 16);
    every_move_sticks(
        &after,
        mater,
        castling,
        if two { (from + to) >> 1 } else { NO_SQUARE },
        true,
        true,
    )
}

fn stalemated_side(p: &Position, flagged: i32) -> bool {
    p.en_passant == NO_SQUARE && stalemated_on(&p.bb, p.side, p.castling, flagged)
}

// Of the sides in ask not yet in proven, those it proves, with proven.
fn stalemated_sides(p: &Position, ask: i32, mut proven: i32) -> i32 {
    let open: i32 = ask & !proven;
    if (open & ASK_WHITE) != 0 && stalemated_side(p, WHITE) {
        proven |= ASK_WHITE;
    }
    if (open & ASK_BLACK) != 0 && stalemated_side(p, BLACK) {
        proven |= ASK_BLACK;
    }
    proven
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
const MAX_LEFT: i32 = 40;
const LEVELS: i32 = 21;
const FAR: i32 = 63;
const EXACT_MEN: i32 = 4;
const MAX_PLACES: i32 = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
const MATER_KING: i32 = 7;
const OTHER_KING: i32 = 0;

// The region of one pawn structure and one mater.
#[derive(Clone)]
struct Region {
    started: bool,
    wp: u64, // the pawns
    bp: u64,
    mater: i32, // helpers: how many men besides the king the side asked about has
    helpers: i32,
    kings: u64,       // where the king asked about may stand
    depth: i32,       // the tables go this many moves deep
    stamp: i32,       // what is stamped lower belongs to a region before this one
    made: Vec<i32>,   // [index * 64 + square]: the stamp of the man's rows of tables
    reach: Vec<u64>,  // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    hits: Vec<u64>,   // and what it may then attack
    attack: Vec<u64>, // [index * 64 + square]: what it attacks from there
    moves: Vec<u8>,   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    slot: Vec<u8>,    // [k * 64 + square]: the square's number in the net on k
    flight: Vec<u8>,  // [k * 9 + number]: the other way round
    net: Vec<u64>,    // [k]: the squares of the net on k
    whole: Vec<i32>,  // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below first_front
    front_at: Vec<i32>,
    fronts: Vec<i32>, // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    first_front: i32,
    fronts_used: i32,
    fronts_size: i32,
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    places: Vec<u64>,
    place_slots: Vec<i32>, // their hash table: first_place + number, or less for a free slot
    first_place: i32,
    places_used: i32,
    places_size: i32,
    gap_at: Vec<i32>, // [placement * 64 + k]: where in gaps the list for a mate on k begins
    gaps: Vec<i32>,   // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    gaps_used: i32,
    gaps_size: i32,
}
impl Region {
    fn new() -> Region {
        Region {
            started: false,
            wp: 0,
            bp: 0,
            mater: 0,
            helpers: 0,
            kings: 0,
            depth: 0,
            stamp: 0,
            made: Vec::new(),
            reach: Vec::new(),
            hits: Vec::new(),
            attack: Vec::new(),
            moves: Vec::new(),
            slot: Vec::new(),
            flight: Vec::new(),
            net: Vec::new(),
            whole: Vec::new(),
            front_at: Vec::new(),
            fronts: Vec::new(),
            first_front: 0,
            fronts_used: 0,
            fronts_size: 0,
            places: Vec::new(),
            place_slots: Vec::new(),
            first_place: 0,
            places_used: 0,
            places_size: 0,
            gap_at: Vec::new(),
            gaps: Vec::new(),
            gaps_used: 0,
            gaps_size: 0,
        }
    }
}

const PLACE: i32 = 5;
fn region_start(r: &mut Region) {
    r.started = true;
    r.mater = -1;
    r.stamp = 0;
    r.made = vec![0; 512];
    r.reach = vec![0; (512 * LEVELS) as usize];
    r.hits = vec![0; (512 * LEVELS) as usize];
    r.attack = vec![0; 512];
    r.moves = vec![0; (512 * 64) as usize];
    r.slot = vec![0; 4096];
    r.flight = vec![0; (64 * 9) as usize];
    r.net = vec![0; 64];
    r.whole = vec![0; 64];
    r.front_at = vec![0; (512 * 64) as usize];
    r.fronts_used = 1;
    r.fronts_size = 4096;
    r.fronts = vec![0; r.fronts_size as usize];
    r.first_place = 1;
    r.places_used = 0;
    r.places_size = 256;
    r.places = vec![0; (PLACE * r.places_size) as usize];
    r.place_slots = vec![0; (2 * r.places_size) as usize];
    r.gap_at = vec![0; (64 * r.places_size) as usize];
    r.gaps_size = 4096;
    r.gaps = vec![0; r.gaps_size as usize];
}

fn forget_places(r: &mut Region) {
    r.first_place += r.places_used;
    r.places_used = 0;
    r.gaps_used = 0;
    if r.first_place < 1073741824 {
        return;
    }
    r.first_place = 1;
    for i in 0..(2 * r.places_size) {
        r.place_slots[i as usize] = 0;
    }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
fn region_open(r: &mut Region, wp: u64, bp: u64, mater: i32, helpers: i32, depth: i32) {
    let mater_hits: u64 = if mater == WHITE {
        pawn_hits(wp, true)
    } else {
        pawn_hits(bp, false)
    };
    let own: u64 = if mater == WHITE { bp } else { wp };
    r.wp = wp;
    r.bp = bp;
    r.mater = mater;
    r.helpers = helpers;
    r.depth = depth;
    r.kings = !(wp | bp | mater_hits);
    r.stamp += 1;
    if r.fronts_used > 1000000 {
        for i in 0..(512 * 64) {
            r.front_at[i as usize] = 0;
        }
        r.fronts_used = 1;
    }
    r.first_front = r.fronts_used;
    let mut rest: u64 = r.kings;
    while rest != 0 {
        let k: i32 = lsb(rest);
        let mut n: i32 = 1;
        let mut flights: u64 = KING_FROM[k as usize] & !own & !mater_hits;
        rest &= rest.wrapping_sub(1);
        r.net[k as usize] = flights | bit(k);
        r.slot[(k * 64 + k) as usize] = 0;
        r.flight[(k * 9) as usize] = k as u8;
        while flights != 0 {
            let sq: i32 = lsb(flights);
            flights &= flights.wrapping_sub(1);
            r.slot[(k * 64 + sq) as usize] = n as u8;
            r.flight[(k * 9 + n) as usize] = sq as u8;
            n += 1;
        }
        r.whole[k as usize] = (1 << n) - 1;
    }
    for sq in 0..64 {
        // what each man attacks, the pawns alone on the board
        let rook: u64 = rook_from(sq, wp | bp);
        let bishop: u64 = bishop_from(sq, wp | bp);
        r.attack[(OTHER_KING * 64 + sq) as usize] = KING_FROM[sq as usize];
        r.attack[(MATER_KING * 64 + sq) as usize] = KING_FROM[sq as usize];
        r.attack[(KNIGHT * 64 + sq) as usize] = KNIGHT_FROM[sq as usize];
        r.attack[(BISHOP * 64 + sq) as usize] = bishop;
        r.attack[(ROOK * 64 + sq) as usize] = rook;
        r.attack[(QUEEN * 64 + sq) as usize] = rook | bishop;
    }
    forget_places(r);
}

#[inline(always)]
fn rows_made(r: &Region, row: i32) -> bool {
    r.made[row as usize] == r.stamp
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
fn make_rows(r: &mut Region, index: i32, sq: i32) {
    let from: i32 = index * 64 + sq;
    let mut open: u64 = !(r.wp | r.bp);
    let mut seen: u64 = bit(sq);
    let mut hits: u64 = r.attack[from as usize];
    r.made[from as usize] = r.stamp;
    if index == MATER_KING || index == OTHER_KING {
        // a king never steps where a pawn attacks
        let white: bool = (index == MATER_KING) == (r.mater == WHITE);
        open &= !(if white {
            pawn_hits(r.bp, false)
        } else {
            pawn_hits(r.wp, true)
        });
    }
    for to in 0..64 {
        r.moves[(from * 64 + to) as usize] = FAR as u8;
    }
    r.moves[(from * 64 + sq) as usize] = 0;
    r.reach[(from * LEVELS) as usize] = seen;
    r.hits[(from * LEVELS) as usize] = hits;
    for m in 1..=r.depth {
        let mut fresh: u64 = hits & open & !seen;
        seen |= fresh;
        while fresh != 0 {
            let to: i32 = lsb(fresh);
            fresh &= fresh.wrapping_sub(1);
            hits |= r.attack[(index * 64 + to) as usize];
            r.moves[(from * 64 + to) as usize] = m as u8;
        }
        r.reach[(from * LEVELS + m) as usize] = seen;
        r.hits[(from * LEVELS + m) as usize] = hits;
    }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
fn make_front(r: &mut Region, index: i32, sq: i32, k: i32) -> i32 {
    if r.fronts_used + 600 > r.fronts_size {
        r.fronts.resize((2 * r.fronts_size) as usize, 0);
        r.fronts_size *= 2;
    }
    let at: i32 = r.fronts_used;
    let mut end: i32 = at + 1;
    let mut all: i32 = 0;
    let from: i32 = (index * 64 + sq) * LEVELS;
    // a man never stands on k, and the mater's king neither gives the check nor stands next to k
    let net: u64 = if index == MATER_KING {
        r.net[k as usize] & !bit(k)
    } else {
        r.net[k as usize]
    };
    let mut before: u64 = 0;
    let mut useful: u64 = 0; // the squares it covers something from
    let mut rest: u64 = net;
    while rest != 0 {
        useful |= r.attack[(index * 64 + lsb(rest)) as usize];
        rest &= rest.wrapping_sub(1);
    }
    useful &= if index == MATER_KING {
        !KING_FROM[k as usize] & !bit(k)
    } else {
        !bit(k)
    };
    for m in 0..=r.depth {
        let mut squares: u64 = r.reach[(from + m) as usize] & !before & useful;
        before = r.reach[(from + m) as usize];
        while squares != 0 {
            let mut w: u64 = r.attack[(index * 64 + lsb(squares)) as usize] & net;
            let mut mask: i32 = 0;
            squares &= squares.wrapping_sub(1);
            while w != 0 {
                mask |= 1 << (r.slot[(k * 64 + lsb(w)) as usize] as i32);
                w &= w.wrapping_sub(1);
            }
            let mut useless: bool = false;
            for i in (at + 1)..end {
                if (r.fronts[i as usize] & mask) == mask {
                    useless = true;
                }
            }
            if useless {
                continue;
            }
            let mut kept: i32 = at + 1; // drop the ways of the same cost that cover less
            for i in (at + 1)..end {
                let way: i32 = r.fronts[i as usize];
                if (way >> 9) == m && (way & 511 & !mask) == 0 {
                    continue;
                }
                r.fronts[kept as usize] = way;
                kept += 1;
            }
            r.fronts[kept as usize] = (m << 9) | mask;
            end = kept + 1;
            all |= mask;
        }
    }
    r.fronts[at as usize] = all;
    r.fronts[end as usize] = -1;
    r.fronts_used = end + 1;
    r.front_at[((index * 64 + sq) * 64 + k) as usize] = at;
    at
}

// The searches under a move rule (section 11 has the others): one region at a time.
#[derive(Clone)]
struct Clock {
    regions: [Region; 2], // the last region of each mater: 0 Black, 1 White
    region: i32,
    mater_index: [i32; 16], // the men on the board now, but the pawns
    mater_square: [i32; 16],
    mater_men: i32,
    helper_index: [i32; 16],
    helper_square: [i32; 16],
    helpers: i32,
    king: i32,
    pushes: [u64; 2], // by colour: where its pawns can step, what they attack, the pawns worth taking
    pawns_hit: [u64; 2],
    prey: [u64; 2],
    pawn_takes: [bool; 2], // can one of its pawns take a pawn; is a man worth taking
    victim: [bool; 16],
    found: [i32; 256], // the list being made; no way of this many moves or more can add to it
    found_count: i32,
    limit: i32,
    front: [i32; 16], // the men's fronts, and all that the men from each on can cover
    beyond: [i32; 17],
}
impl Clock {
    fn new() -> Clock {
        Clock {
            regions: [Region::new(), Region::new()],
            region: 0,
            mater_index: [0; 16],
            mater_square: [0; 16],
            mater_men: 0,
            helper_index: [0; 16],
            helper_square: [0; 16],
            helpers: 0,
            king: 0,
            pushes: [0; 2],
            pawns_hit: [0; 2],
            prey: [0; 2],
            pawn_takes: [false; 2],
            victim: [false; 16],
            found: [0; 256],
            found_count: 0,
            limit: 0,
            front: [0; 16],
            beyond: [0; 17],
        }
    }
}

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
fn add_gap(c: &mut Clock, cost: i32, open: i32) {
    let mut n: i32 = 0;
    for i in 0..c.found_count {
        if (c.found[i as usize] >> 9) <= cost && (c.found[i as usize] & 511 & !open) == 0 {
            return;
        }
    }
    for i in 0..c.found_count {
        let gap: i32 = c.found[i as usize];
        if (gap >> 9) >= cost && (open & !gap) == 0 {
            continue;
        }
        c.found[n as usize] = gap;
        n += 1;
    }
    c.found[n as usize] = (cost << 9) | open;
    c.found_count = n + 1;
    if open == 0 {
        c.limit = cost;
    }
}

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
#[inline(always)]
fn may_leave(c: &Clock, open: i32) -> bool {
    (open & 1) == 0 && (BITS_IN[open as usize] as i32) <= c.helpers
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
fn cover_net(c: &mut Clock, whole: i32, j: i32, cost: i32, covered: i32) {
    let best: i32 = whole & !(covered | c.beyond[j as usize]);
    let mut i: i32 = c.front[j as usize] + 1;
    if !may_leave(c, best) {
        return;
    }
    for f in 0..c.found_count {
        if (c.found[f as usize] >> 9) <= cost && (c.found[f as usize] & 511 & !best) == 0 {
            return;
        }
    }
    if j == c.mater_men - 1 {
        if may_leave(c, whole & !covered) {
            add_gap(c, cost, whole & !covered);
        }
        while c.regions[c.region as usize].fronts[i as usize] >= 0
            && cost + (c.regions[c.region as usize].fronts[i as usize] >> 9) < c.limit
        {
            let open: i32 = whole & !(covered | c.regions[c.region as usize].fronts[i as usize]);
            if may_leave(c, open) {
                {
                    let a1 = cost + (c.regions[c.region as usize].fronts[i as usize] >> 9);
                    add_gap(c, a1, open)
                };
            }
            i += 1;
        }
        return;
    }
    cover_net(c, whole, j + 1, cost, covered);
    while c.regions[c.region as usize].fronts[i as usize] >= 0
        && cost + (c.regions[c.region as usize].fronts[i as usize] >> 9) < c.limit
    {
        {
            let a1 = cost + (c.regions[c.region as usize].fronts[i as usize] >> 9);
            let a2 = covered | (c.regions[c.region as usize].fronts[i as usize] & 511);
            cover_net(c, whole, j + 1, a1, a2)
        };
        i += 1;
    }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
fn make_gaps(c: &mut Clock, place: i32, k: i32) -> bool {
    let whole: i32 = c.regions[c.region as usize].whole[k as usize];
    c.found_count = 0;
    c.limit = c.regions[c.region as usize].depth + 1;
    c.beyond[c.mater_men as usize] = 0;
    for j in (0..=(c.mater_men - 1)).rev() {
        let mut at: i32 = c.regions[c.region as usize].front_at
            [((c.mater_index[j as usize] * 64 + c.mater_square[j as usize]) * 64 + k) as usize];
        if at < c.regions[c.region as usize].first_front {
            at = make_front(
                &mut c.regions[c.region as usize],
                c.mater_index[j as usize],
                c.mater_square[j as usize],
                k,
            );
        }
        c.front[j as usize] = at;
        c.beyond[j as usize] = c.beyond[(j + 1) as usize] | c.regions[c.region as usize].fronts[at as usize];
    }
    if c.mater_men <= EXACT_MEN {
        cover_net(c, whole, 0, 0, 0);
    } else {
        for m in 0..=c.regions[c.region as usize].depth {
            let mut open: i32 = whole;
            for j in 0..c.mater_men {
                let mut i: i32 = c.front[j as usize] + 1;
                while c.regions[c.region as usize].fronts[i as usize] >= 0
                    && (c.regions[c.region as usize].fronts[i as usize] >> 9) <= m
                {
                    open &= !c.regions[c.region as usize].fronts[i as usize];
                    i += 1;
                }
            }
            if may_leave(c, open) {
                add_gap(c, m, open);
            }
        }
    }
    if c.found_count == 0 {
        return false;
    }
    if c.regions[c.region as usize].gaps_used + 257 > c.regions[c.region as usize].gaps_size {
        c.regions[c.region as usize]
            .gaps
            .resize((2 * c.regions[c.region as usize].gaps_size) as usize, 0);
        c.regions[c.region as usize].gaps_size *= 2;
    }
    c.regions[c.region as usize].gap_at[(place * 64 + k) as usize] = c.regions[c.region as usize].gaps_used;
    for i in 0..c.found_count {
        // the cheapest first
        let gap: i32 = c.found[i as usize];
        let mut j: i32 = c.regions[c.region as usize].gaps_used + i;
        while j > c.regions[c.region as usize].gaps_used && c.regions[c.region as usize].gaps[(j - 1) as usize] > gap {
            c.regions[c.region as usize].gaps[j as usize] = c.regions[c.region as usize].gaps[(j - 1) as usize];
            j -= 1;
        }
        c.regions[c.region as usize].gaps[j as usize] = gap;
    }
    c.regions[c.region as usize].gaps_used += c.found_count;
    c.regions[c.region as usize].gaps[c.regions[c.region as usize].gaps_used as usize] = -1;
    c.regions[c.region as usize].gaps_used += 1;
    true
}

#[inline(always)]
fn place_hash(a: u64, b: u64, c: u64) -> i32 {
    ((a ^ ((b << 21) | (b >> 43)) ^ ((c << 42) | (c >> 22))).wrapping_mul(0x9E3779B97F4A7C15) >> 33) as i32
}

// The number of the placement of the mater's men.
fn find_place(r: &mut Region, a: u64, b: u64, c: u64) -> i32 {
    let mut last: i32 = 2 * r.places_size - 1;
    let mut slot: i32 = place_hash(a, b, c) & last;
    while r.place_slots[slot as usize] >= r.first_place {
        let number: i32 = r.place_slots[slot as usize] - r.first_place;
        let i: i32 = PLACE * number;
        if r.places[i as usize] == a && r.places[(i + 1) as usize] == b && r.places[(i + 2) as usize] == c {
            return number;
        }
        slot = (slot + 1) & last;
    }
    if r.places_used == r.places_size {
        if r.places_size == MAX_PLACES {
            forget_places(r);
        } else {
            let size: i32 = r.places_size;
            r.places_size = 2 * size;
            r.places.resize((2 * PLACE * size) as usize, 0);
            r.gap_at.resize((128 * size) as usize, 0);
            r.place_slots = vec![0; (4 * size) as usize];
            last = 4 * size - 1;
            for i in 0..size {
                let x: u64 = r.places[(PLACE * i) as usize];
                let y: u64 = r.places[(PLACE * i + 1) as usize];
                let z: u64 = r.places[(PLACE * i + 2) as usize];
                slot = place_hash(x, y, z) & last;
                while r.place_slots[slot as usize] != 0 {
                    slot = (slot + 1) & last;
                }
                r.place_slots[slot as usize] = r.first_place + i;
            }
        }
        return find_place(r, a, b, c);
    }
    let place: i32 = r.places_used;
    let at: i32 = PLACE * place;
    r.places[at as usize] = a;
    r.places[(at + 1) as usize] = b;
    r.places[(at + 2) as usize] = c;
    r.places[(at + 3) as usize] = 0;
    r.places[(at + 4) as usize] = 0;
    r.place_slots[slot as usize] = r.first_place + place;
    r.places_used += 1;
    place
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
fn helpers_stand(c: &Clock, k: i32, open: i32, used: i32, moves: i32) -> bool {
    if open == 0 {
        return true;
    }
    let number: i32 = lsb(open as u64);
    let sq: i32 = c.regions[c.region as usize].flight[(k * 9 + number) as usize] as i32;
    for j in 0..c.helpers {
        let need: i32 = c.regions[c.region as usize].moves
            [((c.helper_index[j as usize] * 64 + c.helper_square[j as usize]) * 64 + sq) as usize]
            as i32;
        if ((used >> j) & 1) == 0
            && need <= moves
            && helpers_stand(c, k, open & (open - 1), used | (1 << j), moves - need)
        {
            return true;
        }
    }
    false
}

// Can the side asked about be mated within `left` plies?
fn mate_in_time(c: &mut Clock, p: &Position, left: i32) -> bool {
    let mater_moves: bool = p.side == c.regions[c.region as usize].mater;
    let most: i32 = if mater_moves { (left + 1) >> 1 } else { left >> 1 }; // the moves each side has
    let own: i32 = if mater_moves { most - 1 } else { most };
    if most < 1 {
        return false;
    }
    let mut checks: u64 = 0; // the squares some man may attack by then: any but the king, any
    let mut covered: u64 = 0;
    for j in 0..c.mater_men {
        let hits: u64 = c.regions[c.region as usize].hits
            [((c.mater_index[j as usize] * 64 + c.mater_square[j as usize]) * LEVELS + most) as usize];
        if c.mater_index[j as usize] != MATER_KING {
            checks |= hits;
        }
        covered |= hits;
    }
    let mut squares: u64 = c.regions[c.region as usize].reach[(c.king * LEVELS + own) as usize]
        & c.regions[c.region as usize].kings
        & checks;
    if squares == 0 {
        return false;
    }
    let m: i32 = c.regions[c.region as usize].mater;
    let queens: u64 = p.bb[(m | QUEEN) as usize];
    let rooks: u64 = p.bb[(m | ROOK) as usize];
    let bishops: u64 = p.bb[(m | BISHOP) as usize];
    let knights: u64 = p.bb[(m | KNIGHT) as usize];
    let king: u64 = p.bb[(m | KING) as usize];
    let place: i32 = find_place(
        &mut c.regions[c.region as usize],
        queens | rooks | king,
        queens | bishops | king,
        knights | rooks | bishops | king,
    );
    let at: i32 = PLACE * place;
    squares &= !c.regions[c.region as usize].places[(at + 4) as usize];
    while squares != 0 {
        let k: i32 = lsb(squares);
        let open: u64 = c.regions[c.region as usize].net[k as usize] & !covered;
        squares &= squares.wrapping_sub(1);
        if open != 0 && (c.helpers == 0 || (several(open) && count(open) > c.helpers)) {
            continue;
        }
        if (c.regions[c.region as usize].places[(at + 3) as usize] & bit(k)) == 0 {
            c.regions[c.region as usize].places[(at + 3) as usize] |= bit(k);
            if !make_gaps(c, place, k) {
                c.regions[c.region as usize].places[(at + 4) as usize] |= bit(k);
            }
        }
        if (c.regions[c.region as usize].places[(at + 4) as usize] & bit(k)) != 0 {
            continue;
        }
        let mut i: i32 = c.regions[c.region as usize].gap_at[(place * 64 + k) as usize];
        let spare: i32 = own - (c.regions[c.region as usize].moves[(c.king * 64 + k) as usize] as i32);
        while c.regions[c.region as usize].gaps[i as usize] >= 0
            && (c.regions[c.region as usize].gaps[i as usize] >> 9) <= most
        {
            if helpers_stand(c, k, c.regions[c.region as usize].gaps[i as usize] & 511, 0, spare) {
                return true;
            }
            i += 1;
        }
    }
    false
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
fn exit_in_time(c: &Clock, p: &Position, left: i32) -> bool {
    let us: i32 = p.side >> 3;
    if p.en_passant != NO_SQUARE {
        return true;
    }
    if left >= 2 && ((c.pushes[0] | c.pushes[1]) != 0 || c.pawn_takes[0] || c.pawn_takes[1]) {
        return true;
    }
    if (c.pushes[us as usize] & !occupied(p)) != 0 || c.pawn_takes[us as usize] {
        return true;
    }
    for by in 0..2 {
        // the moves of the side that takes, and those of the other one before the last of them
        let most: i32 = if by == us { (left + 1) >> 1 } else { left >> 1 };
        let other: i32 = if by == us { most - 1 } else { most };
        if most < 1 {
            continue;
        }
        let mater: bool = (by << 3) == c.regions[c.region as usize].mater;
        let mut met: u64 = 0; // where a man worth taking may stand by then
        let men_taken: i32 = if mater { c.helpers } else { c.mater_men };
        let men_taking: i32 = if mater { c.mater_men } else { c.helpers };
        for j in 0..men_taken {
            let index: i32 = if mater {
                c.helper_index[j as usize]
            } else {
                c.mater_index[j as usize]
            };
            let sq: i32 = if mater {
                c.helper_square[j as usize]
            } else {
                c.mater_square[j as usize]
            };
            if index != MATER_KING && c.victim[((if by == 0 { WHITE } else { BLACK }) | index) as usize] {
                met |= c.regions[c.region as usize].reach[((index * 64 + sq) * LEVELS + other) as usize];
            }
        }
        if (met & c.pawns_hit[by as usize]) != 0 {
            return true;
        }
        for j in 0..men_taking {
            let index: i32 = if mater {
                c.mater_index[j as usize]
            } else {
                c.helper_index[j as usize]
            };
            let sq: i32 = if mater {
                c.mater_square[j as usize]
            } else {
                c.helper_square[j as usize]
            };
            let row: i32 = index * 64 + sq;
            if (c.regions[c.region as usize].reach[(row * LEVELS + most) as usize] & met & !bit(sq)) != 0
                || (c.regions[c.region as usize].hits[(row * LEVELS + most - 1) as usize] & c.prey[by as usize]) != 0
            {
                return true;
            }
        }
        if !mater {
            if (c.regions[c.region as usize].reach[(c.king * LEVELS + most) as usize] & met & !bit(c.king)) != 0
                || (c.regions[c.region as usize].hits[(c.king * LEVELS + most - 1) as usize] & c.prey[by as usize]) != 0
            {
                return true;
            }
        }
    }
    false
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
fn in_time(c: &mut Clock, p: &Position, left: i32) -> bool {
    let mut mater: u64 =
        men(p, c.regions[c.region as usize].mater) & !men(p, c.regions[c.region as usize].mater | PAWN);
    let mut others: u64 = men(p, c.regions[c.region as usize].mater ^ WHITE)
        & !men(p, (c.regions[c.region as usize].mater ^ WHITE) | PAWN);
    c.mater_men = 0;
    while mater != 0 {
        let sq: i32 = lsb(mater);
        let mut kind: i32 = (p.board[sq as usize] as i32) & 7;
        mater &= mater.wrapping_sub(1);
        if kind == KING {
            kind = MATER_KING;
        }
        if !rows_made(&c.regions[c.region as usize], kind * 64 + sq) {
            make_rows(&mut c.regions[c.region as usize], kind, sq);
        }
        c.mater_index[c.mater_men as usize] = kind;
        c.mater_square[c.mater_men as usize] = sq;
        c.mater_men += 1;
    }
    c.helpers = 0;
    while others != 0 {
        let sq: i32 = lsb(others);
        let mut kind: i32 = (p.board[sq as usize] as i32) & 7;
        others &= others.wrapping_sub(1);
        if kind == KING {
            kind = OTHER_KING;
        }
        if !rows_made(&c.regions[c.region as usize], kind * 64 + sq) {
            make_rows(&mut c.regions[c.region as usize], kind, sq);
        }
        if kind == OTHER_KING {
            c.king = sq;
            continue;
        }
        c.helper_index[c.helpers as usize] = kind;
        c.helper_square[c.helpers as usize] = sq;
        c.helpers += 1;
    }
    exit_in_time(c, p, left) || mate_in_time(c, p, left)
}

// Does taking this man leave the mater without the material to mate?
fn dead_without(p: &Position, mater: i32, man: i32) -> bool {
    let mut q: i32 = count(men(p, mater | QUEEN));
    let mut r: i32 = count(men(p, mater | ROOK));
    let mut b: i32 = count(men(p, mater | BISHOP));
    let mut n: i32 = count(men(p, mater | KNIGHT));
    let mut pawns: i32 = count(men(p, mater | PAWN));
    let mut others: i32 = count(men(p, mater ^ WHITE)) - 1;
    if (man & WHITE) != mater {
        others -= 1;
    } else if (man & 7) == PAWN {
        pawns -= 1;
    } else if (man & 7) == KNIGHT {
        n -= 1;
    } else if (man & 7) == BISHOP {
        b -= 1;
    } else if (man & 7) == ROOK {
        r -= 1;
    } else {
        q -= 1;
    }
    if q + r + b + n + pawns == 0 {
        return true;
    }
    pawns == 0 && q + r == 0 && b + n <= 1 && others == 0
}

// Gets the clock ready for a search from p.
fn clock_open(c: &mut Clock, p: &Position, mater: i32, left: i32) {
    let wp: u64 = men(p, WHITE | PAWN);
    let bp: u64 = men(p, BLACK | PAWN);
    let pawns: u64 = wp | bp;
    let other: i32 = mater ^ WHITE;
    let helpers: i32 = count(men(p, other) & !men(p, other | PAWN)) - 1;
    let depth: i32 = (left + 1) >> 1;
    if !c.regions[(mater >> 3) as usize].started {
        region_start(&mut c.regions[(mater >> 3) as usize]);
    }
    c.region = mater >> 3;
    if c.regions[(mater >> 3) as usize].mater != mater
        || c.regions[(mater >> 3) as usize].wp != wp
        || c.regions[(mater >> 3) as usize].bp != bp
        || c.regions[(mater >> 3) as usize].depth < depth
    {
        region_open(&mut c.regions[(mater >> 3) as usize], wp, bp, mater, helpers, depth);
    } else if c.regions[(mater >> 3) as usize].helpers != helpers {
        c.regions[(mater >> 3) as usize].helpers = helpers;
        forget_places(&mut c.regions[(mater >> 3) as usize]);
    }
    for i in 0..2 {
        let white: bool = i == 1;
        let own: u64 = if white { wp } else { bp };
        let enemies: u64 = if white { bp } else { wp };
        let enemy_pawn: i32 = if white { BLACK | PAWN } else { WHITE | PAWN };
        let worth: bool = enemies != 0 && !dead_without(p, mater, enemy_pawn);
        c.pushes[i as usize] = ahead(own, white) & !pawns;
        c.pawns_hit[i as usize] = pawn_hits(own, white);
        c.prey[i as usize] = if worth { enemies } else { 0 };
        c.pawn_takes[i as usize] = (c.pawns_hit[i as usize] & c.prey[i as usize]) != 0;
        for kind in QUEEN..=BISHOP {
            let man: i32 = (i << 3) | kind;
            c.victim[man as usize] = men(p, man) != 0 && !dead_without(p, mater, man);
        }
    }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const DOMINO_PLIES: i32 = 3;
const DOMINO_MOVES: i32 = 10;
const DEEP_PLIES: i32 = 9;
const DEEP_MOVES: i32 = 5000;
const RULE_MOVES: i32 = 200000;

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
pub static REASON_NAMES: [&str; 10] = [
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", "",
];

// The memory of the searches; one is enough for any number of them, one after another.
#[derive(Clone)]
pub struct Search {
    position: Position,
    code: [u64; 4], // of the position a search stands at
    seen: PositionSet,
    flagged: i32, // one side: the search's budget left and why it failed
    budget: i32,
    failure: i32,
    budgets: [i32; 2], // both sides at once: the same for each, and the sides whose search failed
    failures: [i32; 2],
    dead: i32,
    drawn: PositionSet, // the positions where the repetition rule ends the game
    use_drawn: bool,    // are there any; does the search running now stop at them
    heed_drawn: bool,
    clock: Clock,
    rule_position: Position, // the search under a move rule
    rule_seen: PositionSet,  // positions met, with their clocks; exits proven
    rule_dead: PositionSet,
    rule_targets: [u64; 768],
    rule_from: [i32; 768],
    rule_flagged: i32,
    rule_budget: i32,
    rule_failure: i32,
    move_rule: i32,
    bounded: bool, // no castling rights left
    moves: i32,    // the moves played for the last answer
}
impl Search {
    fn new() -> Search {
        Search {
            position: Position::new(),
            code: [0; 4],
            seen: PositionSet::new(),
            flagged: 0,
            budget: 0,
            failure: 0,
            budgets: [0; 2],
            failures: [0; 2],
            dead: 0,
            drawn: PositionSet::new(),
            use_drawn: false,
            heed_drawn: false,
            clock: Clock::new(),
            rule_position: Position::new(),
            rule_seen: PositionSet::new(),
            rule_dead: PositionSet::new(),
            rule_targets: [0; 768],
            rule_from: [0; 768],
            rule_flagged: 0,
            rule_budget: 0,
            rule_failure: 0,
            move_rule: 0,
            bounded: false,
            moves: 0,
        }
    }
}

// The static tests that a move can change, asked after it while no en passant square stands.
#[inline(always)]
fn tests_after(p: &Position, checked: bool, kind: i32, to: i32, flags: i32) -> i32 {
    let capture: bool =
        ((p.board[to as usize] as i32) != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0;
    let mut tests: i32 = if capture || (flags & FLAG_PROMOTION) != 0 {
        TEST_MATERIAL
    } else {
        0
    };
    if capture || kind == PAWN || p.en_passant != NO_SQUARE || checked {
        tests |= TEST_LOCK;
    }
    tests
}

fn fails(s: &mut Search, why: i32) -> bool {
    s.failure = why;
    false
}

fn domino(s: &mut Search, depth: i32, tests: i32) -> bool {
    write_code(&s.position, &mut s.code, 0);
    if s.heed_drawn && set_has(&s.drawn, &s.code, 0) {
        return true; // the repetition rule ends the game
    }
    if set_put(&mut s.seen, &s.code, 0, 0) >= 0 {
        return true; // met before: looked at there
    }
    if tests != 0 && static_tests(&s.position, ask_bit(s.flagged), tests) != 0 {
        return true;
    }
    if depth == 0 {
        let stands: i32 = standing(&s.position);
        if stands == PLAYING {
            return fails(s, HORIZON);
        }
        return if stands == MATED && s.position.side == s.flagged {
            fails(s, MATE)
        } else {
            true
        };
    }
    let mut c = Context::new();
    look(&s.position, &mut c);
    let checked: bool = c.checks > 0 && pawn_check(&s.position);
    let mut any: bool = false;
    let mut own: u64 = men(&s.position, s.position.side) & !stuck_pawns(&s.position);
    while own != 0 {
        let from: i32 = lsb(own);
        let kind: i32 = (s.position.board[from as usize] as i32) & 7;
        let mut targets: u64 = targets_of(&s.position, from, &c);
        own &= own.wrapping_sub(1);
        if targets != 0 {
            any = true;
        }
        while targets != 0 {
            let to: i32 = lsb(targets);
            let flags: i32 = flags_of(&s.position, kind, from, to);
            let choices: i32 = if (flags & FLAG_PROMOTION) != 0 { 4 } else { 1 };
            let next: i32 = tests_after(&s.position, checked, kind, to, flags);
            targets &= targets.wrapping_sub(1);
            for i in 0..choices {
                if s.budget <= 0 {
                    return fails(s, BUDGET);
                }
                s.budget -= 1;
                let undo: u64 = make(
                    &mut s.position,
                    from | (to << 6) | (flags << 12),
                    PROMOTIONS[i as usize] as i32,
                );
                let ok: bool = {
                    let a1 = if s.position.en_passant == NO_SQUARE { next } else { 0 };
                    domino(s, depth - 1, a1)
                };
                unmake(&mut s.position, undo);
                if !ok {
                    return false;
                }
            }
        }
    }
    if !any && s.position.side == s.flagged && c.checks > 0 {
        fails(s, MATE)
    } else {
        true
    }
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
fn run(s: &mut Search, flagged: i32, plies: i32, budget: i32) -> bool {
    set_clear(&mut s.seen);
    s.flagged = flagged;
    s.budget = budget;
    s.failure = NOTHING;
    domino(s, plies, 0)
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
fn fail_both(s: &mut Search, sides: i32, why: i32) {
    let m: i32 = sides & !s.dead;
    if (m & ASK_WHITE) != 0 {
        s.failures[0] = why;
    }
    if (m & ASK_BLACK) != 0 {
        s.failures[1] = why;
    }
    s.dead |= m;
}

// One more move for the sides in live: those that can pay for it.
#[inline(always)]
fn pay(s: &mut Search, live: i32) -> i32 {
    let mut spent: i32 = 0;
    for i in 0..2 {
        if ((live >> i) & 1) == 0 {
            continue;
        }
        if s.budgets[i as usize] <= 0 {
            spent |= 1 << i;
        } else {
            s.budgets[i as usize] -= 1;
        }
    }
    if spent != 0 {
        fail_both(s, spent, BUDGET);
    }
    live & !spent
}

fn domino_both(s: &mut Search, depth: i32, mut live: i32, tests: i32) {
    write_code(&s.position, &mut s.code, 0);
    let met: i32 = set_put(&mut s.seen, &s.code, 0, live);
    if met >= 0 {
        live &= !met;
        if live == 0 {
            return;
        }
        set_tag(&mut s.seen, &s.code, 0, met | live);
    }
    if tests != 0 {
        live &= !static_tests(&s.position, live, tests);
    }
    if live == 0 {
        return;
    }
    let mated: i32 = ask_bit(s.position.side);
    if depth == 0 {
        let stands: i32 = standing(&s.position);
        if stands == PLAYING {
            fail_both(s, live, HORIZON);
        } else if stands == MATED {
            fail_both(s, live & mated, MATE);
        }
        return;
    }
    let mut c = Context::new();
    look(&s.position, &mut c);
    let checked: bool = c.checks > 0 && pawn_check(&s.position);
    let mut any: bool = false;
    let mut own: u64 = men(&s.position, s.position.side) & !stuck_pawns(&s.position);
    while own != 0 {
        let from: i32 = lsb(own);
        let kind: i32 = (s.position.board[from as usize] as i32) & 7;
        let mut targets: u64 = targets_of(&s.position, from, &c);
        own &= own.wrapping_sub(1);
        if targets != 0 {
            any = true;
        }
        while targets != 0 {
            let to: i32 = lsb(targets);
            let flags: i32 = flags_of(&s.position, kind, from, to);
            let choices: i32 = if (flags & FLAG_PROMOTION) != 0 { 4 } else { 1 };
            let next: i32 = tests_after(&s.position, checked, kind, to, flags);
            targets &= targets.wrapping_sub(1);
            for i in 0..choices {
                live = pay(s, live);
                if live == 0 {
                    return;
                }
                let undo: u64 = make(
                    &mut s.position,
                    from | (to << 6) | (flags << 12),
                    PROMOTIONS[i as usize] as i32,
                );
                {
                    let a1 = if s.position.en_passant == NO_SQUARE { next } else { 0 };
                    domino_both(s, depth - 1, live, a1)
                };
                unmake(&mut s.position, undo);
                live &= !s.dead;
                if live == 0 {
                    return;
                }
            }
        }
    }
    if !any && c.checks > 0 {
        fail_both(s, live & mated, MATE);
    }
}

// Of the sides in ask, those the searches from p prove.
fn run_both(s: &mut Search, p: &Position, ask: i32, plies: i32, budget: i32) -> i32 {
    copy_position(&mut s.position, p);
    if ask == ASK_WHITE || ask == ASK_BLACK {
        let proven: bool = run(s, if ask == ASK_WHITE { WHITE } else { BLACK }, plies, budget);
        s.failures[(ask >> 1) as usize] = s.failure;
        return if proven { ask } else { 0 };
    }
    set_clear(&mut s.seen);
    s.budgets[0] = budget;
    s.budgets[1] = budget;
    s.failures[0] = NOTHING;
    s.failures[1] = NOTHING;
    s.dead = 0;
    domino_both(s, plies, ask, 0);
    ask & !s.dead
}

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
fn exit_is_dead(s: &mut Search) -> bool {
    let flagged: i32 = s.rule_flagged;
    write_code(&s.rule_position, &mut s.code, 0);
    if set_has(&s.rule_dead, &s.code, 0) {
        return true;
    }
    let mut proven: bool =
        static_tests(&s.rule_position, ask_bit(flagged), TEST_BOTH) != 0 || stalemated_side(&s.rule_position, flagged);
    if !proven {
        copy_position(&mut s.position, &s.rule_position);
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
        s.rule_budget -= DOMINO_MOVES - s.budget;
        if !proven && s.failure != MATE {
            proven = stuck_mater(&s.rule_position, flagged);
            if !proven {
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
                s.rule_budget -= DEEP_MOVES - s.budget;
            }
        }
    }
    if !proven {
        return false;
    }
    write_code(&s.rule_position, &mut s.code, 0);
    set_put(&mut s.rule_dead, &s.code, 0, 0);
    true
}

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
fn rule_move(s: &mut Search, ply: i32, move_: i32, is_exit: bool) -> bool {
    let choices: i32 = if ((move_ >> 12) & FLAG_PROMOTION) != 0 { 4 } else { 1 };
    for i in 0..choices {
        if s.rule_budget <= 0 {
            s.rule_failure = BUDGET;
            return true;
        }
        s.rule_budget -= 1;
        let undo: u64 = make(&mut s.rule_position, move_, PROMOTIONS[i as usize] as i32);
        let mut hit: bool = false;
        if s.rule_position.side == s.rule_flagged && in_check(&s.rule_position) && standing(&s.rule_position) == MATED {
            s.rule_failure = MATE;
            hit = true;
        } else if !is_exit {
            hit = rule_hits(s, ply + 1);
        } else if !exit_is_dead(s) {
            s.rule_failure = HORIZON;
            hit = true;
        }
        unmake(&mut s.rule_position, undo);
        if hit {
            return true;
        }
    }
    false
}

// The search under a move rule: depth first through the region, the exits of each position first, cut where the
// rule or repetition ends the game and where the clock's bound says that nothing can come in time.
fn rule_hits(s: &mut Search, ply: i32) -> bool {
    write_code(&s.rule_position, &mut s.code, 0);
    if s.use_drawn && set_has(&s.drawn, &s.code, 0) {
        return false;
    }
    let met: i32 = set_put(&mut s.rule_seen, &s.code, 0, s.rule_position.halfmove);
    if met >= 0 {
        // met before: again only with a lower clock
        if met <= s.rule_position.halfmove {
            return false;
        }
        set_tag(&mut s.rule_seen, &s.code, 0, s.rule_position.halfmove);
    }
    let left: i32 = s.move_rule - s.rule_position.halfmove;
    if left <= 0 {
        return false;
    }
    if s.bounded && !in_time(&mut s.clock, &s.rule_position, left) {
        return false;
    }
    let mut c = Context::new();
    look(&s.rule_position, &mut c);
    let mut n: i32 = 16 * ply;
    let mut own: u64 = men(&s.rule_position, s.rule_position.side) & !stuck_pawns(&s.rule_position);
    let enemies: u64 = men(&s.rule_position, s.rule_position.side ^ WHITE);
    while own != 0 {
        let from: i32 = lsb(own);
        own &= own.wrapping_sub(1);
        s.rule_from[n as usize] = from;
        s.rule_targets[n as usize] = targets_of(&s.rule_position, from, &c);
        n += 1;
    }
    for i in (16 * ply)..n {
        let from: i32 = s.rule_from[i as usize];
        let kind: i32 = (s.rule_position.board[from as usize] as i32) & 7;
        let mut targets: u64 = if kind == PAWN {
            s.rule_targets[i as usize]
        } else {
            s.rule_targets[i as usize] & enemies
        };
        while targets != 0 {
            let to: i32 = lsb(targets);
            targets &= targets.wrapping_sub(1);
            if {
                let a1 = from | (to << 6) | (flags_of(&s.rule_position, kind, from, to) << 12);
                rule_move(s, ply, a1, true)
            } {
                return true;
            }
        }
    }
    for i in (16 * ply)..n {
        let from: i32 = s.rule_from[i as usize];
        let kind: i32 = (s.rule_position.board[from as usize] as i32) & 7;
        let mut targets: u64 = if kind == PAWN {
            0
        } else {
            s.rule_targets[i as usize] & !enemies
        };
        while targets != 0 {
            let to: i32 = lsb(targets);
            targets &= targets.wrapping_sub(1);
            if {
                let a1 = from | (to << 6) | (flags_of(&s.rule_position, kind, from, to) << 12);
                rule_move(s, ply, a1, false)
            } {
                return true;
            }
        }
    }
    false
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
fn run_rules(s: &mut Search, p: &Position, flagged: i32, move_rule: i32, first: i32) -> bool {
    let mut proven: bool = false;
    if move_rule > 0 && p.halfmove + MAX_LEFT >= move_rule {
        let stands: i32 = standing(p);
        copy_position(&mut s.rule_position, p);
        set_clear(&mut s.rule_seen);
        set_clear(&mut s.rule_dead);
        s.rule_flagged = flagged;
        s.rule_budget = RULE_MOVES;
        s.rule_failure = NOTHING;
        s.move_rule = move_rule;
        s.bounded = p.castling == 0;
        if stands != PLAYING {
            proven = p.side != flagged || stands == STALEMATED;
            if !proven {
                s.rule_failure = MATE;
            }
        } else {
            clock_open(&mut s.clock, p, flagged ^ WHITE, move_rule - p.halfmove);
            proven = !rule_hits(s, 0);
        }
        s.moves += RULE_MOVES - (if s.rule_budget > 0 { s.rule_budget } else { 0 });
        s.failure = s.rule_failure;
    } else if s.use_drawn {
        let budget: i32 = if first == MATE { DOMINO_MOVES } else { DEEP_MOVES };
        copy_position(&mut s.position, p);
        s.heed_drawn = true;
        proven = run(s, flagged, DEEP_PLIES, budget);
        s.heed_drawn = false;
        s.moves += budget - s.budget;
    }
    proven
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Proof {
    pub proven: bool,
    pub reason: i32,
    pub moves: i32,
}
impl Proof {
    fn new() -> Proof {
        Proof {
            proven: false,
            reason: 0,
            moves: 0,
        }
    }
}

fn answer(s: &Search, proven: bool, reason: i32) -> Proof {
    let mut a = Proof::new();
    a.proven = proven;
    a.reason = reason;
    a.moves = s.moves;
    a
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
pub fn cannot_be_mated(s: &mut Search, p: &Position, white: bool, move_rule: i32) -> Proof {
    let flagged: i32 = if white { WHITE } else { BLACK };
    s.moves = 0;
    if material_test(p, flagged) {
        return answer(s, true, MATERIAL);
    }
    if lock_test(p, ask_bit(flagged)) != 0 {
        return answer(s, true, LOCK);
    }
    if stalemated_side(p, flagged) {
        return answer(s, true, LOCK);
    }
    copy_position(&mut s.position, p);
    let mut proven: bool = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s.moves = DOMINO_MOVES - s.budget;
    if proven {
        return answer(s, true, DOMINO);
    }
    let first: i32 = s.failure;
    if first != MATE {
        if stuck_mater(p, flagged) {
            return answer(s, true, STUCK);
        }
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
        s.moves += DEEP_MOVES - s.budget;
        if proven {
            return answer(s, true, DEEP);
        }
    }
    s.use_drawn = false;
    proven = run_rules(s, p, flagged, move_rule, first);
    if proven {
        return answer(s, true, RULES);
    }
    answer(s, false, s.failure)
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
const READ: i32 = 0;
const SYNTAX: i32 = 1;
const KINGS: i32 = 2;
const PAWN_RANK: i32 = 3;
const OPPONENT_IN_CHECK: i32 = 4;
const PAWNS: i32 = 5;
const PIECES: i32 = 6;
const PROMOTED: i32 = 7;
const CAPTURES: i32 = 8;
const CHECKS: i32 = 9;
static FEN_ERRORS: [&str; 10] = [
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks",
];

// Puts a man (or 0) on a square and returns the one that was there.
fn put(p: &mut Position, sq: i32, man: i32) -> i32 {
    let before: i32 = p.board[sq as usize] as i32;
    if before != 0 {
        p.bb[before as usize] ^= bit(sq);
        p.bb[(before & WHITE) as usize] ^= bit(sq);
    }
    if man != 0 {
        p.bb[man as usize] |= bit(sq);
        p.bb[(man & WHITE) as usize] |= bit(sq);
    }
    p.board[sq as usize] = man as u8;
    before
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
#[inline(always)]
fn beyond(n: i32, start: i32) -> i32 {
    if n > start {
        n - start
    } else {
        0
    }
}

fn material_problem(p: &Position) -> i32 {
    for i in 0..2 {
        let us: i32 = if i == 0 { WHITE } else { BLACK };
        let pawns: i32 = count(men(p, us | PAWN));
        let bishops: u64 = men(p, us | BISHOP);
        let extra: i32 = beyond(count(men(p, us | QUEEN)), 1)
            + beyond(count(men(p, us | ROOK)), 2)
            + beyond(count(men(p, us | KNIGHT)), 2)
            + beyond(count(bishops & DARK_SQUARES), 1)
            + beyond(count(bishops & !DARK_SQUARES), 1);
        if pawns > 8 {
            return PAWNS;
        }
        if count(men(p, us)) > 16 {
            return PIECES;
        }
        if extra > 8 - pawns {
            return PROMOTED;
        }
    }
    let mut fewest = [0i32; 9]; // [j]: the fewest file changes for the pawns so far, from the first j starting files
    for i in 0..2 {
        let us: i32 = if i == 0 { WHITE } else { BLACK };
        let pawns: u64 = men(p, us | PAWN);
        let mut pawn_file: u64 = FILE_A;
        if (north(fill_north(pawns, ALL)) & pawns) == 0 {
            continue; // no two on one file: each may have stayed on its own
        }
        for j in 0..9 {
            fewest[j as usize] = 0;
        }
        for file in 0..8 {
            let n: i32 = count(pawns & pawn_file);
            pawn_file = pawn_file << 1;
            for _ in 0..n {
                let mut left: i32 = fewest[0];
                fewest[0] = 99;
                for j in 1..9 {
                    let away: i32 = if file > j - 1 { file - (j - 1) } else { j - 1 - file };
                    let here: i32 = left + away;
                    left = fewest[j as usize];
                    fewest[j as usize] = if here < fewest[(j - 1) as usize] {
                        here
                    } else {
                        fewest[(j - 1) as usize]
                    };
                }
            }
        }
        if fewest[8] > 16 - count(men(p, us ^ WHITE)) {
            return CAPTURES;
        }
    }
    READ
}

// The men that check the king on `king`, of colour by.
fn checkers(p: &Position, king: i32, by: i32) -> u64 {
    let occ: u64 = occupied(p);
    let queens: u64 = men(p, by | QUEEN);
    ((if by == WHITE {
        BLACK_PAWN_FROM[king as usize]
    } else {
        WHITE_PAWN_FROM[king as usize]
    }) & men(p, by | PAWN))
        | (KNIGHT_FROM[king as usize] & men(p, by | KNIGHT))
        | (rook_from(king, occ) & (men(p, by | ROOK) | queens))
        | (bishop_from(king, occ) & (men(p, by | BISHOP) | queens))
}

// Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
fn safe_with(p: &mut Position, a: i32, man_a: i32, b: i32, man_b: i32, c: i32, man_c: i32) -> bool {
    let old_a: i32 = put(p, a, man_a);
    let old_b: i32 = put(p, b, man_b);
    let old_c: i32 = if c >= 0 { put(p, c, man_c) } else { 0 };
    let safe: bool = !in_check(p);
    if c >= 0 {
        put(p, c, old_c);
    }
    put(p, b, old_b);
    put(p, a, old_a);
    safe
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
fn answers_all(king: i32, checking: u64, s: i32, filled: u64) -> bool {
    let mut rest: u64 = checking & !bit(s);
    while rest != 0 {
        if (BETWEEN[((king << 6) | lsb(rest)) as usize] & filled) == 0 {
            return false;
        }
        rest &= rest.wrapping_sub(1);
    }
    true
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
fn check_explained(p: &mut Position, en_passant: i32, quiet: bool) -> bool {
    let side: i32 = p.side;
    let mover: i32 = side ^ WHITE;
    let king: i32 = king_square(p, side);
    let white: bool = mover == WHITE;
    let up: i32 = if white { 8 } else { -8 };
    let first: i32 = if white { 0 } else { 7 };
    if en_passant != NO_SQUARE {
        return safe_with(p, en_passant - up, mover | PAWN, en_passant + up, 0, -1, 0);
    }
    let checking: u64 = checkers(p, king, mover);
    let mut all: u64 = men(p, mover);
    let empty: u64 = !occupied(p);
    // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    // pawn that promoted: each only if one is missing
    let missing: bool = count(men(p, side)) < 16;
    let passant: bool = missing && count(men(p, side | PAWN)) < 8;
    let promoted: bool = count(men(p, mover | PAWN)) < 8;
    let taken: i32 = if missing && !quiet { side | KNIGHT } else { 0 };
    while all != 0 {
        let s: i32 = lsb(all);
        let man: i32 = p.board[s as usize] as i32;
        let kind: i32 = man & 7;
        let file: i32 = s & 7;
        let rank: i32 = if white { s >> 3 } else { 7 - (s >> 3) };
        let one: i32 = s - up;
        all &= all.wrapping_sub(1);
        // a pawn's advance or capture
        if !quiet
            && (if kind == PAWN {
                rank >= 2
            } else {
                promoted && kind != KING && rank == 7
            })
        {
            let free: bool = (empty & bit(one)) != 0;
            if free && answers_all(king, checking, s, bit(one)) && safe_with(p, one, mover | PAWN, s, 0, -1, 0) {
                return true;
            }
            if free
                && kind == PAWN
                && rank == 3
                && (empty & bit(one - up)) != 0
                && answers_all(king, checking, s, bit(one - up))
                && safe_with(p, one - up, mover | PAWN, s, 0, -1, 0)
            {
                return true;
            }
            for side_step in ((-1)..=1).step_by(2) {
                let x: i32 = one + side_step;
                if file + side_step < 0 || file + side_step > 7 || (empty & bit(x)) == 0 {
                    continue;
                }
                if taken != 0
                    && answers_all(king, checking, s, bit(x))
                    && safe_with(p, x, mover | PAWN, s, taken, -1, 0)
                {
                    return true;
                }
                if kind == PAWN
                    && passant
                    && rank == 5
                    && free
                    && answers_all(king, checking, s, bit(x) | bit(one))
                    && safe_with(p, x, mover | PAWN, s, 0, one, side | PAWN)
                {
                    return true;
                }
            }
        }
        if kind == PAWN {
            continue;
        }
        let mut from: u64 = KING_FROM[s as usize]; // a piece's move
        if kind == KNIGHT {
            from = KNIGHT_FROM[s as usize];
        }
        if kind == BISHOP {
            from = bishop_from(s, occupied(p));
        }
        if kind == ROOK {
            from = rook_from(s, occupied(p));
        }
        if kind == QUEEN {
            from = rook_from(s, occupied(p)) | bishop_from(s, occupied(p));
        }
        from &= empty;
        while from != 0 {
            let x: i32 = lsb(from);
            from &= from.wrapping_sub(1);
            if answers_all(king, checking, s, bit(x)) && safe_with(p, x, man, s, taken, -1, 0) {
                return true;
            }
        }
        if kind == KING && rank == 0 && (file == 2 || file == 6) {
            // castling, from any two files
            let rook: i32 = if file == 6 { s - 1 } else { s + 1 };
            if (p.board[rook as usize] as i32) != (mover | ROOK) {
                continue;
            }
            for king_file in 1..7 {
                for rook_file in 0..8 {
                    let a: i32 = 8 * first + king_file;
                    let b: i32 = 8 * first + rook_file;
                    if rook_file == king_file || (file == 6) != (rook_file > king_file) {
                        continue;
                    }
                    if ((bit(a) | bit(b)) & !(empty | bit(s) | bit(rook))) != 0 {
                        continue;
                    }
                    if !answers_all(king, checking, rook, bit(a) | bit(b)) {
                        continue;
                    }
                    put(p, s, 0);
                    put(p, rook, 0);
                    put(p, a, man);
                    put(p, b, mover | ROOK);
                    let safe: bool = !in_check(p);
                    put(p, a, 0);
                    put(p, b, 0);
                    put(p, s, man);
                    put(p, rook, mover | ROOK);
                    if safe {
                        return true;
                    }
                }
            }
        }
    }
    false
}

// A letter of a FEN: the man it stands for, or 0.
fn man_of(letter: i32) -> i32 {
    let small: i32 = letter | 32;
    let colour: i32 = if letter == small { BLACK } else { WHITE };
    if small == (b'p' as i32) {
        return colour | PAWN;
    }
    if small == (b'n' as i32) {
        return colour | KNIGHT;
    }
    if small == (b'b' as i32) {
        return colour | BISHOP;
    }
    if small == (b'r' as i32) {
        return colour | ROOK;
    }
    if small == (b'q' as i32) {
        return colour | QUEEN;
    }
    if small == (b'k' as i32) {
        return colour | KING;
    }
    0
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
fn read_castling(p: &mut Position, text: &[u8], from: i32, to: i32) {
    let mut king_file: i32 = -1;
    let mut rook_files = [0i32; 2];
    rook_files[0] = -1;
    rook_files[1] = -1;
    p.castling = 0;
    for i in from..to {
        let letter: i32 = (text[i as usize] as i32) | 32;
        let white: bool = letter != (text[i as usize] as i32);
        let us: i32 = if white { WHITE } else { BLACK };
        let first: i32 = if white { 0 } else { 56 };
        let king: i32 = king_square(p, us) - first;
        let mut file: i32 = -1;
        if (text[i as usize] as i32) == (b'-' as i32) || king < 0 || king > 7 {
            continue;
        }
        let rooks: u64 = men(p, us | ROOK);
        if letter == (b'k' as i32) {
            for f in (king + 1)..8 {
                if (rooks & bit(first + f)) != 0 {
                    file = f;
                }
            }
        } else if letter == (b'q' as i32) {
            for f in (0..=(king - 1)).rev() {
                if (rooks & bit(first + f)) != 0 {
                    file = f;
                }
            }
        } else if letter >= (b'a' as i32)
            && letter <= (b'h' as i32)
            && (rooks & bit(first + letter - (b'a' as i32))) != 0
        {
            file = letter - (b'a' as i32);
        }
        if file < 0 {
            continue;
        }
        let wing: i32 = if file > king { 0 } else { 1 };
        if (king_file >= 0 && king_file != king)
            || (rook_files[wing as usize] >= 0 && rook_files[wing as usize] != file)
        {
            continue;
        }
        king_file = king;
        rook_files[wing as usize] = file;
        let right: i32 = (if white { 0 } else { 2 }) + wing;
        p.castling |= 1 << right;
        p.castling_rook[right as usize] = (first + file) as u8;
    }
    for sq in 0..64 {
        p.rights_at[sq as usize] = 0;
    }
    if king_file >= 0 {
        p.rights_at[king_file as usize] = 3;
        p.rights_at[(56 + king_file) as usize] = 12;
    }
    for wing in 0..2 {
        if rook_files[wing as usize] < 0 {
            continue;
        }
        p.rights_at[rook_files[wing as usize] as usize] = (1 << wing) as u8;
        p.rights_at[(56 + rook_files[wing as usize]) as usize] = (4 << wing) as u8;
    }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
fn read_number(text: &[u8], from: i32, to: i32) -> i32 {
    let mut n: i32 = 0;
    if to == from + 1 && (text[from as usize] as i32) == (b'-' as i32) {
        return 0;
    }
    for i in from..to {
        if (text[i as usize] as i32) < (b'0' as i32) || (text[i as usize] as i32) > (b'9' as i32) {
            return -1;
        }
        n = 10 * n + ((text[i as usize] as i32) - (b'0' as i32));
        if n > 9999 {
            n = 9999;
        }
    }
    n
}

fn castling_letter(letter: i32) -> bool {
    let small: i32 = letter | 32;
    (small >= (b'a' as i32) && small <= (b'h' as i32)) || small == (b'k' as i32) || small == (b'q' as i32)
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
fn read_fen_bytes(p: &mut Position, text: &[u8], n: i32, strict: bool) -> i32 {
    let mut start = [0i32; 6];
    let mut end = [0i32; 6];
    let mut fields: i32 = 0;
    let mut i: i32 = 0;
    for f in 0..6 {
        // the fields; those after the side to move may be missing
        start[f as usize] = 0;
        end[f as usize] = 0;
    }
    while i < n && fields < 6 {
        while i < n
            && ((text[i as usize] as i32) == (b' ' as i32)
                || ((text[i as usize] as i32) >= 9 && (text[i as usize] as i32) <= 13))
        {
            i += 1;
        }
        if i == n {
            break;
        }
        start[fields as usize] = i;
        while i < n
            && (text[i as usize] as i32) != (b' ' as i32)
            && ((text[i as usize] as i32) < 9 || (text[i as usize] as i32) > 13)
        {
            i += 1;
        }
        end[fields as usize] = i;
        fields += 1;
    }
    if fields < 2 {
        return SYNTAX;
    }
    // the board
    for k in 0..16 {
        p.bb[k as usize] = 0;
    }
    for sq in 0..64 {
        p.board[sq as usize] = 0;
    }
    let mut rank: i32 = 7;
    let mut file: i32 = 0;
    for k in start[0]..end[0] {
        let letter: i32 = text[k as usize] as i32;
        if letter == (b'/' as i32) {
            if file != 8 || rank == 0 {
                return SYNTAX;
            }
            rank -= 1;
            file = 0;
        } else if letter >= (b'1' as i32) && letter <= (b'8' as i32) {
            file += letter - (b'0' as i32);
        } else {
            let man: i32 = man_of(letter);
            if man == 0 || file > 7 {
                return SYNTAX;
            }
            put(p, 8 * rank + file, man);
            file += 1;
        }
    }
    if file != 8 || rank != 0 {
        return SYNTAX;
    }
    // the other fields
    if end[1] - start[1] != 1
        || ((text[start[1] as usize] as i32) != (b'w' as i32) && (text[start[1] as usize] as i32) != (b'b' as i32))
    {
        return SYNTAX;
    }
    let white: bool = (text[start[1] as usize] as i32) == (b'w' as i32);
    let rights: bool = end[2] - start[2] > 1 || (fields > 2 && (text[start[2] as usize] as i32) != (b'-' as i32));
    if rights {
        for k in start[2]..end[2] {
            if !castling_letter(text[k as usize] as i32) {
                return SYNTAX;
            }
        }
    }
    let mut square: i32 = NO_SQUARE;
    if end[3] - start[3] == 2 {
        let f: i32 = (text[start[3] as usize] as i32) - (b'a' as i32);
        let r: i32 = (text[(start[3] + 1) as usize] as i32) - (b'1' as i32);
        if !on_board(f, r) {
            return SYNTAX;
        }
        square = 8 * r + f;
    } else if fields > 3 && (end[3] - start[3] != 1 || (text[start[3] as usize] as i32) != (b'-' as i32)) {
        return SYNTAX;
    }
    p.side = if white { WHITE } else { BLACK };
    p.en_passant = NO_SQUARE;
    p.halfmove = read_number(text, start[4], end[4]);
    if p.halfmove < 0 || read_number(text, start[5], end[5]) < 0 {
        return SYNTAX;
    }
    if count(men(p, WHITE | KING)) != 1 || count(men(p, BLACK | KING)) != 1 {
        return KINGS;
    }
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0 {
        return PAWN_RANK;
    }
    read_castling(p, text, start[2], end[2]);
    // the en passant square stands only behind a pawn that has just advanced two squares
    let up: i32 = if white { 8 } else { -8 };
    if square != NO_SQUARE {
        let stands: bool =
            (square >> 3) == (if white { 5 } else { 2 }) && p.halfmove == 0 && (p.board[square as usize] as i32) == 0;
        if !stands
            || (p.board[(square + up) as usize] as i32) != 0
            || (p.board[(square - up) as usize] as i32) != ((p.side ^ WHITE) | PAWN)
        {
            square = NO_SQUARE;
        }
    }
    if attacked_by(p, king_square(p, p.side ^ WHITE), p.side, occupied(p)) {
        return OPPONENT_IN_CHECK;
    }
    if strict {
        let problem: i32 = material_problem(p);
        if problem != READ {
            return problem;
        }
        if square != NO_SQUARE && !check_explained(p, square, false) {
            square = NO_SQUARE;
        }
        if square == NO_SQUARE && in_check(p) && (p.halfmove == 0 || !check_explained(p, NO_SQUARE, true)) {
            if !check_explained(p, NO_SQUARE, false) {
                return CHECKS;
            }
            p.halfmove = 0; // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if square != NO_SQUARE && can_capture_en_passant(p, square) {
        p.en_passant = square;
    }
    READ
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
pub static RESULT_NAMES: [&str; 15] = [
    "ongoing",
    "white checkmates",
    "black checkmates",
    "stalemate",
    "75-move rule",
    "fivefold repetition",
    "dead position",
    "white wins on time",
    "black wins on time",
    "white wins by resignation",
    "black wins by resignation",
    "draw on time",
    "draw on resignation",
    "50-move rule",
    "threefold repetition",
];
const MAX_HISTORY: i32 = 160;

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fifty_moves and at threefold repetition with threefold; and at a dead position.
#[derive(Clone)]
pub struct Game {
    pub position: Position,
    pub result: i32,        // ONGOING until the game ends
    pub ply: i32,           // plies played
    pub repetitions: i32,   // how many times the position has occurred
    pub white_down_at: i32, // the ply at which each side was proven unable to mate, or -1
    pub black_down_at: i32,
    pub fifty_moves: bool, // the rules it ends at by itself
    pub threefold: bool,
    history: [u64; 640], // the codes of the positions since the last capture or pawn move
    length: i32,
    passant_before: bool, // of the position before: did an en passant capture stand, a pawn's check?
    check_before: bool,
    search: Search,
}
impl Game {
    fn new() -> Game {
        Game {
            position: Position::new(),
            result: 0,
            ply: 0,
            repetitions: 0,
            white_down_at: 0,
            black_down_at: 0,
            fifty_moves: false,
            threefold: false,
            history: [0; 640],
            length: 0,
            passant_before: false,
            check_before: false,
            search: Search::new(),
        }
    }
}

#[inline(always)]
fn same_code(k: &[u64], i: i32, j: i32) -> bool {
    k[i as usize] == k[j as usize]
        && k[(i + 1) as usize] == k[(j + 1) as usize]
        && k[(i + 2) as usize] == k[(j + 2) as usize]
        && k[(i + 3) as usize] == k[(j + 3) as usize]
}

// The positions before this one that need to come only once more for the game to end.
fn find_drawn(g: &mut Game, repetition: i32) {
    let n: i32 = g.length - 1;
    g.search.use_drawn = false;
    if n < 4 * (repetition - 2) + 1 {
        return; // a position comes back at the earliest 4 plies later
    }
    set_clear(&mut g.search.drawn);
    for i in 0..n {
        let mut times: i32 = 0;
        for j in (i..n).step_by(2) {
            if same_code(&g.history, WORDS * i, WORDS * j) {
                times += 1;
            }
        }
        if times >= repetition - 1 && set_put(&mut g.search.drawn, &g.history, WORDS * i, 0) < 0 {
            g.search.use_drawn = true;
        }
    }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
fn lower_flags(g: &mut Game, tests: i32) {
    let ask: i32 =
        (if g.black_down_at < 0 { ASK_WHITE } else { 0 }) | (if g.white_down_at < 0 { ASK_BLACK } else { 0 });
    if ask == 0 {
        return;
    }
    let mut proven: i32 = if tests != 0 {
        static_tests(&g.position, ask, tests)
    } else {
        0
    };
    proven = stalemated_sides(&g.position, ask, proven);
    if (ask & !proven) != 0 {
        let open: i32 = ask & !proven;
        proven |= run_both(&mut g.search, &g.position, open, DOMINO_PLIES, DOMINO_MOVES);
        let mut first = [0i32; 2];
        let mut deep: i32 = 0;
        let me: i32 = ask_bit(g.position.side);
        for i in 0..2 {
            first[i as usize] = g.search.failures[i as usize];
            if (open & !proven & (1 << i)) != 0 && first[i as usize] != MATE {
                deep |= 1 << i;
            }
        }
        if (deep & me) != 0 && stuck_mater(&g.position, g.position.side) {
            proven |= me;
            deep &= !me;
        }
        if deep != 0 {
            proven |= run_both(&mut g.search, &g.position, deep, DEEP_PLIES, DEEP_MOVES);
        }
        if (ask & !proven) != 0 {
            {
                let a1 = if g.threefold { 3 } else { 5 };
                find_drawn(g, a1)
            };
            for i in 0..2 {
                if (ask & !proven & (1 << i)) != 0
                    && run_rules(
                        &mut g.search,
                        &g.position,
                        if i == 0 { WHITE } else { BLACK },
                        if g.fifty_moves { 100 } else { 150 },
                        first[i as usize],
                    )
                {
                    proven |= 1 << i;
                }
            }
        }
    }
    if (proven & ASK_BLACK) != 0 {
        g.white_down_at = g.ply;
    }
    if (proven & ASK_WHITE) != 0 {
        g.black_down_at = g.ply;
    }
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
fn judge(g: &mut Game, tests: i32) {
    let stands: i32 = standing(&g.position);
    if stands != PLAYING {
        g.result = if stands == STALEMATED {
            STALEMATE
        } else {
            if g.position.side == WHITE {
                BLACK_MATES
            } else {
                WHITE_MATES
            }
        };
        return;
    }
    lower_flags(g, tests);
    if g.position.halfmove >= (if g.fifty_moves { 100 } else { 150 }) {
        g.result = if g.fifty_moves { FIFTY_MOVES } else { SEVENTY_FIVE_MOVES };
    } else if g.repetitions >= (if g.threefold { 3 } else { 5 }) {
        g.result = if g.threefold { THREEFOLD } else { FIVEFOLD };
    } else if g.white_down_at >= 0 && g.black_down_at >= 0 {
        g.result = DEAD_POSITION;
    }
    g.passant_before = g.position.en_passant != NO_SQUARE;
    g.check_before = pawn_check(&g.position);
}

fn game_open(g: &mut Game, p: &Position, fifty_moves: bool, threefold: bool) {
    copy_position(&mut g.position, p);
    g.result = ONGOING;
    g.ply = 0;
    g.repetitions = 1;
    g.white_down_at = -1;
    g.black_down_at = -1;
    g.fifty_moves = fifty_moves;
    g.threefold = threefold;
    g.length = 1;
    write_code(p, &mut g.history, 0);
    judge(g, TEST_BOTH);
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
pub fn game_play(g: &mut Game, from: i32, to: i32, promotion: i32) -> bool {
    if g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63 {
        return false;
    }
    if (men(&g.position, g.position.side) & bit(from)) == 0 {
        return false;
    }
    let mut c = Context::new();
    look(&g.position, &mut c);
    if (targets_of(&g.position, from, &c) & bit(to)) == 0 {
        return false;
    }
    let flags: i32 = flags_of(&g.position, (g.position.board[from as usize] as i32) & 7, from, to);
    let promotes: bool = (flags & FLAG_PROMOTION) != 0;
    if promotes != (promotion != 0)
        || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)
    {
        return false;
    }
    make(&mut g.position, from | (to << 6) | (flags << 12), promotion);
    g.ply += 1;
    // a position before a capture or a pawn move can never come back
    if g.position.halfmove == 0 {
        g.length = 0;
    }
    if g.length == MAX_HISTORY {
        for i in WORDS..(MAX_HISTORY * WORDS) {
            g.history[(i - WORDS) as usize] = g.history[i as usize];
        }
        g.length -= 1;
    }
    let now: i32 = WORDS * g.length;
    write_code(&g.position, &mut g.history, now);
    g.length += 1;
    g.repetitions = 1;
    for i in (0..=(now - 2 * WORDS)).rev().step_by(8) {
        if same_code(&g.history, i, now) {
            g.repetitions += 1;
        }
    }
    let tests: i32 = if g.position.halfmove == 0 {
        TEST_BOTH
    } else {
        if g.passant_before || g.check_before {
            TEST_LOCK
        } else {
            0
        }
    };
    {
        let a1 = if g.position.en_passant != NO_SQUARE { 0 } else { tests };
        judge(g, a1)
    };
    true
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
pub fn game_can_claim(g: &Game) -> bool {
    g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3)
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
pub fn game_verdict(g: &Game, white: bool, resigns: bool) -> i32 {
    if g.result != ONGOING {
        return g.result;
    }
    if (if white { g.black_down_at } else { g.white_down_at }) >= 0 {
        return if resigns { DRAW_ON_RESIGNATION } else { DRAW_ON_TIME };
    }
    if white {
        return if resigns { BLACK_BY_RESIGNATION } else { BLACK_ON_TIME };
    }
    if resigns {
        WHITE_BY_RESIGNATION
    } else {
        WHITE_ON_TIME
    }
}

// ==== 15. The rest of the interface ====

impl Position {
    /// Reads a FEN, or says why not: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or
    /// "checks" (the last five only when strict).
    pub fn read_fen(fen: &str, strict: bool) -> Result<Position, &'static str> {
        let mut p = Position::new();
        match read_fen_bytes(&mut p, fen.as_bytes(), fen.len() as i32, strict) {
            READ => Ok(p),
            why => Err(FEN_ERRORS[why as usize]),
        }
    }
}

impl Search {
    /// The memory of the searches: one for each thread, for any number of questions.
    pub fn memory() -> Search {
        let mut s = Search::new();
        set_start(&mut s.seen);
        set_start(&mut s.drawn);
        set_start(&mut s.rule_seen);
        set_start(&mut s.rule_dead);
        s
    }
}

impl Game {
    /// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    /// fifty_moves and at threefold repetition with threefold; and at a dead position.
    pub fn from(p: &Position, fifty_moves: bool, threefold: bool) -> Game {
        let mut g = Game::new();
        g.search = Search::memory();
        game_open(&mut g, p, fifty_moves, threefold);
        g
    }
}
