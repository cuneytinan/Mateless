//! Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
//! and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0
//! = a1, bit 1 = b1, ..., bit 63 = h8.
// The same steps in every language, whatever Rust would call them.
#![allow(clippy::manual_range_contains)]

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
    pub others: u64,      // knights, rooks and queens of both sides
    pub en_passant: bool, // the side to move can capture en passant
}

// ==== 2. Bitboards ====

const ALL: u64 = 0xFFFFFFFFFFFFFFFF;
const FILE_A: u64 = 0x0101010101010101;
const FILE_H: u64 = 0x8080808080808080;
const RANK_1: u64 = 0xFF;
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

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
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

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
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

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
fn kings_stand(p: &Pieces) -> bool {
    if p.white_king == 0 || p.black_king == 0 || several(p.white_king) || several(p.black_king) {
        return false;
    }
    (zone(p.white_king) & p.black_king) == 0
}

// Of the sides in ask, those the lock proves.
fn proven_sides(p: &Pieces, ask: i32) -> i32 {
    if p.others != 0 || p.en_passant || !kings_stand(p) {
        return 0;
    }
    let mut c = Census::new();
    c.wp = p.white_pawns;
    c.bp = p.black_pawns;
    c.wk = p.white_king;
    c.bk = p.black_king;
    c.wb = p.white_bishops;
    c.bb = p.black_bishops;
    c.w_twin = twin_squares(c.wb);
    c.b_twin = twin_squares(c.bb);
    lock_census(&c, ask)
}

// Can White (white = true) or Black never be mated, by the lock detector?
pub fn cannot_be_mated(p: &Pieces, white: bool) -> bool {
    proven_sides(p, if white { ASK_WHITE } else { ASK_BLACK }) != 0
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
pub fn never_mated(p: &Pieces) -> i32 {
    proven_sides(p, ASK_BOTH)
}

// ==== 5. A FEN's pieces ====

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
    p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
    next_field(text, n, i)
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
fn read_fields(p: &mut Pieces, text: &[u8], n: i32, from: i32) {
    let white: bool = from >= n || (text[from as usize] as i32) != (b'b' as i32);
    let mut i: i32 = next_field(text, n, from);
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
