//! The lock detector itself, on bitboards: of the sides in `ask` (1 White, 2 Black), those that can
//! never be mated because the pawns, kings and bishops are locked. Written by tools/arbiter/build.py from
//! tools/arbiter/source, the one source of the arbiter and of the lock detector in every language: edit it there.
//! lock.rs says when the ladder asks it; lock_reference.rs is the same detector written out set by set, to check it.
// The same steps in every language, whatever Rust would call them.
#![allow(clippy::manual_range_contains)]

// ==== 1. Pieces, colours, squares ====

/// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const BLACK: i32 = 0;
const WHITE: i32 = 8;
const PAWN: i32 = 1;
const KING: i32 = 2;
const QUEEN: i32 = 3;
const KNIGHT: i32 = 4;
const ROOK: i32 = 5;
const BISHOP: i32 = 6;

// ==== 2. Bitboards ====

const ALL: u64 = 0xFFFFFFFFFFFFFFFF;
const FILE_A: u64 = 0x0101010101010101;
const FILE_H: u64 = 0x8080808080808080;
const RANK_1: u64 = 0xFF;
const RANK_8: u64 = 0xFF00000000000000;
const DARK_SQUARES: u64 = 0xAA55AA55AA55AA55; // a1 is dark
#[inline(always)]
fn several(w: u64) -> bool {
    (w & w.wrapping_sub(1)) != 0
}

/// The two squares beside every square of the set.
#[inline(always)]
fn sideways(w: u64) -> u64 {
    ((w << 1) & !FILE_A) | ((w >> 1) & !FILE_H)
}

#[inline(always)]
fn north(w: u64) -> u64 {
    w << 8
}

#[inline(always)]
fn south(w: u64) -> u64 {
    w >> 8
}

/// Every square of the set and its eight neighbours.
#[inline(always)]
fn zone(w: u64) -> u64 {
    let v: u64 = w | (w << 8) | (w >> 8);
    v | sideways(v)
}

/// The four diagonal neighbours of every square of the set.
#[inline(always)]
fn diagonal(w: u64) -> u64 {
    sideways((w << 8) | (w >> 8))
}

// ==== 3. The static tests: the sides that can never be mated ====

/// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
/// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
/// these bits.
const ASK_WHITE: i32 = 1;
const ASK_BLACK: i32 = 2;

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

/// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
/// squares where its king's second flight rule does not count (its twin bishops may stand there).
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
        }
    }
}

/// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
/// and the squares that boxed men hold.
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

/// Every square reachable from g by steps north (south) through squares of p, in three shifts.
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

/// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
#[inline(always)]
fn takes_south(t: u64, wall: u64) -> u64 {
    t | south(fill_south(t & !wall, !wall))
}

#[inline(always)]
fn takes_north(t: u64, wall: u64) -> u64 {
    t | north(fill_north(t & !wall, !wall))
}

/// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
/// at most one; the king squares where it may not be used.
#[inline(always)]
fn twin_squares(b: u64) -> u64 {
    let dark: u64 = b & DARK_SQUARES;
    let light: u64 = b & !DARK_SQUARES;
    (if several(dark) { !DARK_SQUARES } else { 0 }) | (if several(light) { DARK_SQUARES } else { 0 })
}

#[inline(always)]
fn take_census(b: &[u64; 16], c: &mut Census) {
    c.wp = b[(WHITE | PAWN) as usize];
    c.bp = b[(BLACK | PAWN) as usize];
    c.wk = b[(WHITE | KING) as usize];
    c.bk = b[(BLACK | KING) as usize];
    c.wb = b[(WHITE | BISHOP) as usize];
    c.bb = b[(BLACK | BISHOP) as usize];
    c.w_twin = twin_squares(c.wb);
    c.b_twin = twin_squares(c.bb);
}

/// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
/// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
/// where the mater's king can; twins: where the second flight rule does not count.
#[inline(always)]
fn net_catches(hits: u64, king: u64, bishops: u64, cone: u64, mater: u64, boxed: u64, twins: u64) -> bool {
    let free: u64 = !(cone | boxed | zone(mater) | hits);
    let spare: u64 = free & !bishops;
    let two: u64 = (north(free) | south(free)) & sideways(free) & !twins;
    (hits & king & !(sideways(spare) | north(spare) | south(spare) | two)) != 0
}

/// Of the sides in ask, those whose king the net can catch.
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

/// Can a pawn promote, or a pawn capture a pawn?
#[inline(always)]
fn pawns_break(w_cone: u64, b_cone: u64) -> bool {
    ((w_cone & RANK_8) | (b_cone & RANK_1) | (north(sideways(w_cone)) & b_cone)) != 0
}

/// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
/// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
/// structure leaks whichever side is asked about, otherwise the sets the net reads.
fn lock_level(c: &Census, out: &mut Reach) -> bool {
    let wp: u64 = c.wp;
    let bp: u64 = c.bp;
    if pawns_break(fill_north(wp, !(bp & !c.wk)), fill_south(bp, !(wp & !c.bk))) {
        return false;
    }
    let mut w_fixed: u64 = wp;
    let mut b_fixed: u64 = bp;
    let mut w_king: u64 = c.wk;
    let mut b_king: u64 = c.bk;
    let mut w_take: u64 = c.wk;
    let mut b_take: u64 = c.bk;
    let mut w_wall: u64 = ALL;
    let mut b_wall: u64 = ALL;
    let mut changed: bool = true;
    while changed {
        let w_wall_before: u64 = w_wall;
        let b_wall_before: u64 = b_wall;
        w_wall = wp & !b_take;
        b_wall = bp & !w_take;
        let wf: u64 = w_fixed & w_wall & south(b_wall | w_fixed);
        let bf: u64 = b_fixed & b_wall & north(w_wall | b_fixed);
        if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed {
            break;
        }
        let mut w: u64 = w_king;
        let mut b: u64 = b_king;
        let w_open: u64 = !(wf | sideways(south(bf)));
        let b_open: u64 = !(bf | sideways(north(wf)));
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

/// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
/// bishops of one side on one colour.
fn lock_census(c: &Census, ask: i32) -> i32 {
    if (c.w_twin | c.b_twin) != 0 {
        return 0;
    }
    let mut s = Reach::new();
    if !lock_level(c, &mut s) {
        return 0;
    }
    ask & !net_leaks_to(c, &s, ask)
}

/// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
pub(crate) fn lock_board(b: &[u64; 16], ask: i32) -> i32 {
    let pieces: u64 = b[(WHITE | KNIGHT) as usize]
        | b[(WHITE | ROOK) as usize]
        | b[(WHITE | QUEEN) as usize]
        | b[(BLACK | KNIGHT) as usize]
        | b[(BLACK | ROOK) as usize]
        | b[(BLACK | QUEEN) as usize];
    if pieces != 0 {
        return 0;
    }
    let mut c = Census::new();
    take_census(b, &mut c);
    lock_census(&c, ask)
}
