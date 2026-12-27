//! Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
//! pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
//! integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
// The same steps in every language, whatever Rust would call them.
#![allow(
    clippy::assign_op_pattern,
    clippy::if_same_then_else,
    clippy::manual_range_contains,
    clippy::too_many_arguments
)]

#[inline(always)]
fn lsb(w: u64) -> i32 {
    w.trailing_zeros() as i32
}
#[inline(always)]
fn count(w: u64) -> i32 {
    w.count_ones() as i32
}

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Pieces {
    pub white_pawns: u64,
    pub black_pawns: u64,
    pub white_king: u64,
    pub black_king: u64,
    pub white_bishops: u64,
    pub black_bishops: u64,
    pub white_knights: u64,
    pub black_knights: u64,
    pub white_rooks: u64,
    pub black_rooks: u64,
    pub white_queens: u64,
    pub black_queens: u64,
    pub white_to_move: bool,
    pub en_passant: bool,    // the side to move can capture en passant
    pub white_castles: bool, // White has a castling right (its king and that rook in place)
    pub black_castles: bool,
}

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

// The squares a knight and a king step to.
static KNIGHT_FROM: [u64; 64] = [
    0x0000000000020400,
    0x0000000000050800,
    0x00000000000A1100,
    0x0000000000142200,
    0x0000000000284400,
    0x0000000000508800,
    0x0000000000A01000,
    0x0000000000402000,
    0x0000000002040004,
    0x0000000005080008,
    0x000000000A110011,
    0x0000000014220022,
    0x0000000028440044,
    0x0000000050880088,
    0x00000000A0100010,
    0x0000000040200020,
    0x0000000204000402,
    0x0000000508000805,
    0x0000000A1100110A,
    0x0000001422002214,
    0x0000002844004428,
    0x0000005088008850,
    0x000000A0100010A0,
    0x0000004020002040,
    0x0000020400040200,
    0x0000050800080500,
    0x00000A1100110A00,
    0x0000142200221400,
    0x0000284400442800,
    0x0000508800885000,
    0x0000A0100010A000,
    0x0000402000204000,
    0x0002040004020000,
    0x0005080008050000,
    0x000A1100110A0000,
    0x0014220022140000,
    0x0028440044280000,
    0x0050880088500000,
    0x00A0100010A00000,
    0x0040200020400000,
    0x0204000402000000,
    0x0508000805000000,
    0x0A1100110A000000,
    0x1422002214000000,
    0x2844004428000000,
    0x5088008850000000,
    0xA0100010A0000000,
    0x4020002040000000,
    0x0400040200000000,
    0x0800080500000000,
    0x1100110A00000000,
    0x2200221400000000,
    0x4400442800000000,
    0x8800885000000000,
    0x100010A000000000,
    0x2000204000000000,
    0x0004020000000000,
    0x0008050000000000,
    0x00110A0000000000,
    0x0022140000000000,
    0x0044280000000000,
    0x0088500000000000,
    0x0010A00000000000,
    0x0020400000000000,
];
static KING_FROM: [u64; 64] = [
    0x0000000000000302,
    0x0000000000000705,
    0x0000000000000E0A,
    0x0000000000001C14,
    0x0000000000003828,
    0x0000000000007050,
    0x000000000000E0A0,
    0x000000000000C040,
    0x0000000000030203,
    0x0000000000070507,
    0x00000000000E0A0E,
    0x00000000001C141C,
    0x0000000000382838,
    0x0000000000705070,
    0x0000000000E0A0E0,
    0x0000000000C040C0,
    0x0000000003020300,
    0x0000000007050700,
    0x000000000E0A0E00,
    0x000000001C141C00,
    0x0000000038283800,
    0x0000000070507000,
    0x00000000E0A0E000,
    0x00000000C040C000,
    0x0000000302030000,
    0x0000000705070000,
    0x0000000E0A0E0000,
    0x0000001C141C0000,
    0x0000003828380000,
    0x0000007050700000,
    0x000000E0A0E00000,
    0x000000C040C00000,
    0x0000030203000000,
    0x0000070507000000,
    0x00000E0A0E000000,
    0x00001C141C000000,
    0x0000382838000000,
    0x0000705070000000,
    0x0000E0A0E0000000,
    0x0000C040C0000000,
    0x0003020300000000,
    0x0007050700000000,
    0x000E0A0E00000000,
    0x001C141C00000000,
    0x0038283800000000,
    0x0070507000000000,
    0x00E0A0E000000000,
    0x00C040C000000000,
    0x0302030000000000,
    0x0705070000000000,
    0x0E0A0E0000000000,
    0x1C141C0000000000,
    0x3828380000000000,
    0x7050700000000000,
    0xE0A0E00000000000,
    0xC040C00000000000,
    0x0203000000000000,
    0x0507000000000000,
    0x0A0E000000000000,
    0x141C000000000000,
    0x2838000000000000,
    0x5070000000000000,
    0xA0E0000000000000,
    0x40C0000000000000,
];

// Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
fn bishops_see(from: u64, occ: u64) -> u64 {
    let open: u64 = !occ;
    let mut seen: u64 = 0;
    let mut ne: u64 = from;
    let mut nw: u64 = from;
    let mut se: u64 = from;
    let mut sw: u64 = from;
    while (ne | nw | se | sw) != 0 {
        ne = (ne << 9) & !FILE_A;
        nw = (nw << 7) & !FILE_H;
        se = (se >> 7) & !FILE_A;
        sw = (sw >> 9) & !FILE_H;
        seen |= ne | nw | se | sw;
        ne &= open;
        nw &= open;
        se &= open;
        sw &= open;
    }
    seen
}

fn rooks_see(from: u64, occ: u64) -> u64 {
    let open: u64 = !occ;
    let mut seen: u64 = 0;
    let mut n: u64 = from;
    let mut s: u64 = from;
    let mut e: u64 = from;
    let mut w: u64 = from;
    while (n | s | e | w) != 0 {
        n = n << 8;
        s = s >> 8;
        e = (e << 1) & !FILE_A;
        w = (w >> 1) & !FILE_H;
        seen |= n | s | e | w;
        n &= open;
        s &= open;
        e &= open;
        w &= open;
    }
    seen
}

fn bishop_from(sq: i32, occ: u64) -> u64 {
    bishops_see(bit(sq), occ)
}

fn rook_from(sq: i32, occ: u64) -> u64 {
    rooks_see(bit(sq), occ)
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
fn sliders_on(sq: i32, occ: u64, bishops: u64, rooks: u64) -> u64 {
    let mut seen: u64 = 0;
    if bishops != 0 {
        seen = bishop_from(sq, occ) & bishops;
    }
    if rooks != 0 {
        seen |= rook_from(sq, occ) & rooks;
    }
    seen
}

fn snipers_on(sq: i32, bishops: u64, rooks: u64) -> u64 {
    sliders_on(sq, 0, bishops, rooks)
}

// The squares strictly between a and b on one line, and the whole line through them.
fn squares_between(a: i32, b: i32) -> u64 {
    let slant: u64 = bishop_from(a, bit(b));
    if (slant & bit(b)) != 0 {
        return slant & bishop_from(b, bit(a));
    }
    rook_from(a, bit(b)) & rook_from(b, bit(a))
}

fn line_through(a: i32, b: i32) -> u64 {
    let slant: u64 = bishop_from(a, 0);
    (if (slant & bit(b)) != 0 {
        slant & bishop_from(b, 0)
    } else {
        rook_from(a, 0) & rook_from(b, 0)
    }) | bit(a)
        | bit(b)
}

// ==== 4. Attacks ====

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
    let r: u64 = bb[(by | ROOK) as usize] | bb[(by | QUEEN) as usize];
    let b: u64 = bb[(by | BISHOP) as usize] | bb[(by | QUEEN) as usize];
    if r != 0 {
        a |= rooks_see(r, occ);
    }
    if b != 0 {
        a |= bishops_see(b, occ);
    }
    a
}

// ==== 5. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE: i32 = 1;
const ASK_BLACK: i32 = 2;
const ASK_BOTH: i32 = 3;
#[inline(always)]
fn ask_bit(colour: i32) -> i32 {
    if colour == WHITE {
        ASK_WHITE
    } else {
        ASK_BLACK
    }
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

// ==== 6. The stuck mater and the stalemated side, move by move ====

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

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
fn kings_stand(p: &Pieces) -> bool {
    if p.white_king == 0 || p.black_king == 0 || several(p.white_king) || several(p.black_king) {
        return false;
    }
    (zone(p.white_king) & p.black_king) == 0
}

// The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
fn write_boards(p: &Pieces, b: &mut [u64]) {
    b[(WHITE | PAWN) as usize] = p.white_pawns;
    b[(BLACK | PAWN) as usize] = p.black_pawns;
    b[(WHITE | KING) as usize] = p.white_king;
    b[(BLACK | KING) as usize] = p.black_king;
    b[(WHITE | BISHOP) as usize] = p.white_bishops;
    b[(BLACK | BISHOP) as usize] = p.black_bishops;
    b[(WHITE | KNIGHT) as usize] = p.white_knights;
    b[(BLACK | KNIGHT) as usize] = p.black_knights;
    b[(WHITE | ROOK) as usize] = p.white_rooks;
    b[(BLACK | ROOK) as usize] = p.black_rooks;
    b[(WHITE | QUEEN) as usize] = p.white_queens;
    b[(BLACK | QUEEN) as usize] = p.black_queens;
    b[WHITE as usize] =
        p.white_pawns | p.white_king | p.white_bishops | p.white_knights | p.white_rooks | p.white_queens;
    b[BLACK as usize] =
        p.black_pawns | p.black_king | p.black_bishops | p.black_knights | p.black_rooks | p.black_queens;
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
fn proven_sides(p: &Pieces, ask: i32, locks: bool, stalemates: bool) -> i32 {
    if p.en_passant || !kings_stand(p) {
        return 0;
    }
    let mut b = [0u64; 16];
    write_boards(p, &mut b);
    let side: i32 = if p.white_to_move { WHITE } else { BLACK };
    let castling: i32 = (if p.white_castles { 3 } else { 0 }) | (if p.black_castles { 12 } else { 0 });
    let mut proven: i32 = if locks { lock_board(&b, side, castling, ask) } else { 0 };
    if stalemates {
        if (ask & !proven & ASK_WHITE) != 0 && stalemated_on(&b, side, castling, WHITE) {
            proven |= ASK_WHITE;
        }
        if (ask & !proven & ASK_BLACK) != 0 && stalemated_on(&b, side, castling, BLACK) {
            proven |= ASK_BLACK;
        }
    }
    proven
}

// Can White (white = true) or Black never be mated, by the lock detector?
pub fn cannot_be_mated(p: &Pieces, white: bool) -> bool {
    proven_sides(p, if white { ASK_WHITE } else { ASK_BLACK }, true, true) != 0
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
pub fn never_mated(p: &Pieces) -> i32 {
    proven_sides(p, ASK_BOTH, true, true)
}

// Its two halves, for a program that asks them at different times: the lock, and the last rule, the
// stalemated flagged side.
pub fn locked(p: &Pieces, white: bool) -> bool {
    proven_sides(p, if white { ASK_WHITE } else { ASK_BLACK }, true, false) != 0
}

pub fn stalemated_flagged(p: &Pieces, white: bool) -> bool {
    proven_sides(p, if white { ASK_WHITE } else { ASK_BLACK }, false, true) != 0
}

// ==== 8. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
fn next_field(text: &[u8], n: i32, mut i: i32) -> i32 {
    while i < n && (text[i as usize] as i32) != (b' ' as i32) {
        i += 1;
    }
    while i < n && (text[i as usize] as i32) == (b' ' as i32) {
        i += 1;
    }
    i
}

// A letter of the castling field: does it name a right whose king and rook stand in place?
fn right_stands(p: &Pieces, c: i32, white: bool) -> bool {
    let king: u64 = if white {
        p.white_king & RANK_1
    } else {
        p.black_king & RANK_8
    };
    let mut rooks: u64 = if white {
        p.white_rooks & RANK_1
    } else {
        p.black_rooks & RANK_8
    };
    if king == 0 {
        return false;
    }
    let up: i32 = if white { c } else { c - 32 };
    let king_file: i32 = lsb(king) & 7;
    while rooks != 0 {
        let file: i32 = lsb(rooks) & 7;
        rooks &= rooks.wrapping_sub(1);
        if up == (b'K' as i32) && file > king_file {
            return true;
        }
        if up == (b'Q' as i32) && file < king_file {
            return true;
        }
        if up != (b'K' as i32) && up != (b'Q' as i32) && file == up - (b'A' as i32) && file != king_file {
            return true;
        }
    }
    false
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
static FEN_MAN: [u8; 128] = [
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108, 124,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11, 9, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
];

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
fn read_board(p: &mut Pieces, text: &[u8], n: i32) -> i32 {
    let mut sets = [0u64; 13];
    let mut i: i32 = 0;
    let mut sq: i32 = 56;
    let mut end: i32 = 64;
    for k in 0..13 {
        sets[k as usize] = 0;
    }
    while i < n && (text[i as usize] as i32) != (b' ' as i32) {
        let c: i32 = text[i as usize] as i32;
        i += 1;
        if c == (b'/' as i32) {
            end -= 8;
            sq = end - 8;
            if end == 0 {
                break;
            }
            continue;
        }
        let man: i32 = if c < 128 { FEN_MAN[c as usize] as i32 } else { 11 };
        if sq < end {
            sets[(man & 15) as usize] |= bit(sq);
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
    next_field(text, n, i)
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
fn read_fields(p: &mut Pieces, text: &[u8], n: i32, from: i32) {
    let white: bool = from >= n || (text[from as usize] as i32) != (b'b' as i32);
    let mut i: i32 = next_field(text, n, from);
    p.white_to_move = white;
    while i < n && (text[i as usize] as i32) != (b' ' as i32) {
        let c: i32 = text[i as usize] as i32;
        i += 1;
        if c >= (b'A' as i32) && c <= (b'Z' as i32) && right_stands(p, c, true) {
            p.white_castles = true;
        }
        if c >= (b'a' as i32) && c <= (b'z' as i32) && right_stands(p, c, false) {
            p.black_castles = true;
        }
    }
    i = next_field(text, n, i);
    if i + 1 >= n {
        return;
    }
    let target_file: i32 = (text[i as usize] as i32) - (b'a' as i32);
    let target_rank: i32 = (text[(i + 1) as usize] as i32) - (b'1' as i32);
    if target_file < 0 || target_file > 7 || target_rank < 0 || target_rank > 7 {
        return;
    }
    let target: u64 = bit(8 * target_rank + target_file);
    p.en_passant = (if white {
        sideways(south(target)) & p.white_pawns
    } else {
        sideways(north(target)) & p.black_pawns
    }) != 0;
}

fn read_pieces(p: &mut Pieces, text: &[u8], n: i32) {
    let from: i32 = read_board(p, text, n);
    read_fields(p, text, n, from);
}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
pub fn from_fen(fen: &str) -> Pieces {
    let mut p = Pieces::default();
    read_pieces(&mut p, fen.as_bytes(), fen.len() as i32);
    p
}
