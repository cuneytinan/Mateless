//! What a move rule leaves time for (`src/clock.js`, the second version): the region of one pawn
//! structure, and whether a mate or an exit can still come in it (in_time, for clock.rs).
//!
//! Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still
//! and the men stay the same. The bound asks whether the side asked about can be mated, or an exit (a
//! capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man
//! moves as if only the pawns stood on the board, and the king asked about helps. It counts with whole
//! sets of squares; src/clock.js explains it, and the functions carry the same names.

// The numbers of the board as i32, which everything here counts in.
use crate::board::{tables, Position};
const WHITE: i32 = 8;
const BLACK: i32 = 0;
const PAWN: i32 = 1;
const KING: i32 = 2;
const QUEEN: i32 = 3;
const KNIGHT: i32 = 4;
const ROOK: i32 = 5;
const BISHOP: i32 = 6;
const NO_SQUARE: i32 = -1;
const FILE_A: u64 = 0x0101_0101_0101_0101;
const FILE_H: u64 = FILE_A << 7;

/// How many bits a number below 512 has.
const BITS_IN: [u8; 512] = {
    let mut t = [0; 512];
    let mut i = 0;
    while i < 512 {
        t[i] = i.count_ones() as u8;
        i += 1;
    }
    t
};
#[inline(always)]
fn lsb(w: u64) -> i32 {
    w.trailing_zeros() as i32
}
#[inline(always)]
fn count(w: u64) -> i32 {
    w.count_ones() as i32
}

// The two squares beside every square of the set.
#[inline(always)]
fn sideways(w: u64) -> u64 {
    ((w << 1) & !FILE_A) | ((w >> 1) & !FILE_H)
}

#[inline(always)]
fn bit(sq: i32) -> u64 {
    1u64 << sq
}

#[inline(always)]
fn several(w: u64) -> bool {
    (w & w.wrapping_sub(1)) != 0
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

#[inline(always)]
fn men(p: &Position, man: i32) -> u64 {
    p.bb[man as usize]
}

#[inline(always)]
fn occupied(p: &Position) -> u64 {
    p.bb[WHITE as usize] | p.bb[BLACK as usize]
}

/// LEVELS: the tables go up to 75 moves of each side deep, the whole of the 75-move rule; FAR: more
/// moves than that. With more than EXACT_MEN men (a composed position) each square of a net is counted
/// alone, still a bound on the safe side.
pub(crate) const LEVELS: i32 = 76;
const FAR: i32 = 255;
const EXACT_MEN: i32 = 4;
const MAX_PLACES: i32 = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
const MATER_KING: i32 = 7;
const OTHER_KING: i32 = 0;

// The region of one pawn structure and one mater.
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
    let mater_hits: u64 = if mater == WHITE { pawn_hits(wp, true) } else { pawn_hits(bp, false) };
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
        let mut flights: u64 = tables().king[k as usize] & !own & !mater_hits;
        rest &= rest.wrapping_sub(1);
        r.net[k as usize] = flights | bit(k);
        r.slot[(k * 64 + k) as usize] = 0 as u8;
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
        let rook: u64 = tables().rook_attacks(sq as usize, wp | bp);
        let bishop: u64 = tables().bishop_attacks(sq as usize, wp | bp);
        r.attack[(OTHER_KING * 64 + sq) as usize] = tables().king[sq as usize];
        r.attack[(MATER_KING * 64 + sq) as usize] = tables().king[sq as usize];
        r.attack[(KNIGHT * 64 + sq) as usize] = tables().knight[sq as usize];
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
        open &= !(if white { pawn_hits(r.bp, false) } else { pawn_hits(r.wp, true) });
    }
    for to in 0..64 {
        r.moves[(from * 64 + to) as usize] = FAR as u8;
    }
    r.moves[(from * 64 + sq) as usize] = 0 as u8;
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
    let net: u64 = if index == MATER_KING { r.net[k as usize] & !bit(k) } else { r.net[k as usize] };
    let mut before: u64 = 0;
    let mut useful: u64 = 0; // the squares it covers something from
    let mut rest: u64 = net;
    while rest != 0 {
        useful |= r.attack[(index * 64 + lsb(rest)) as usize];
        rest &= rest.wrapping_sub(1);
    }
    useful &= if index == MATER_KING { !tables().king[k as usize] & !bit(k) } else { !bit(k) };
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
pub(crate) struct Clock {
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
    pub(crate) fn new() -> Clock {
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
            at =
                make_front(&mut c.regions[c.region as usize], c.mater_index[j as usize], c.mater_square[j as usize], k);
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
        c.regions[c.region as usize].gaps.resize((2 * c.regions[c.region as usize].gaps_size) as usize, 0);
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
    let mater_moves: bool = (p.side as i32) == c.regions[c.region as usize].mater;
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
    let us: i32 = (p.side as i32) >> 3;
    if p.ep != NO_SQUARE {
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
            let index: i32 = if mater { c.helper_index[j as usize] } else { c.mater_index[j as usize] };
            let sq: i32 = if mater { c.helper_square[j as usize] } else { c.mater_square[j as usize] };
            if index != MATER_KING && c.victim[((if by == 0 { WHITE } else { BLACK }) | index) as usize] {
                met |= c.regions[c.region as usize].reach[((index * 64 + sq) * LEVELS + other) as usize];
            }
        }
        if (met & c.pawns_hit[by as usize]) != 0 {
            return true;
        }
        for j in 0..men_taking {
            let index: i32 = if mater { c.mater_index[j as usize] } else { c.helper_index[j as usize] };
            let sq: i32 = if mater { c.mater_square[j as usize] } else { c.helper_square[j as usize] };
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
pub(crate) fn in_time(c: &mut Clock, p: &Position, left: i32) -> bool {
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
pub(crate) fn clock_open(c: &mut Clock, p: &Position, mater: i32, left: i32) {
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
