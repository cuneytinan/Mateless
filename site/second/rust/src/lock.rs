//! Rung 2, the lock detector (`src/lock.js`), and the two static tests together: pawns, kings and
//! bishops form a structure that no series of legal moves can open. It reads the bitboards, the
//! side to move and the en passant square only; it generates no move and searches nothing.
//! This is the full (second) version: open pawn pairs, boxed knights, rooks and
//! queens, twin bishops, and the four rules of kings and pawns (the stalemate guard, the check
//! seed, the stuck mater, the forced step): src/lock.js says why each holds.

use crate::board::{BLACK, KING, NO_SQUARE, north, PAWN, Position, sideways, south, WHITE};
use crate::lock_core::lock_board;
use crate::material::material_test;
use crate::stuck::tempo_stalemate;

/// Bits naming the side that is to be proven unable to be mated (the flagged side), for the
/// functions that answer for both sides at once (cannot_mate2, Domino::run2, prove_both): a game's
/// two flags, and a dead position, need both answers.
pub const FLAGGED_WHITE: u8 = 1;
pub const FLAGGED_BLACK: u8 = 2;
/// The bit of `flagged` (WHITE or BLACK).
#[inline(always)]
pub fn flagged_bit(flagged: u8) -> u8 { if flagged == WHITE { FLAGGED_WHITE } else { FLAGGED_BLACK } }

/// The lock detector: kings, pawns and bishops that no series of legal moves can open. (lockTest)
///
/// A level grows or shrinks ten sets to a fixed point: the squares the pawns (cones), kings and bishops may still reach, the
/// pawns that can never move, the squares where a pawn may be taken. They do not all depend on each other. The cycle is walls
/// -> fixed pawns -> king reaches -> capture squares -> walls; the cones and the bishops' reaches are read only by the leak
/// tests. So the cycle runs alone, on six sets, and the cones and the bishops' reaches are computed once, from the final
/// walls and fixed pawns. That gives the same sets: the walls and the fixed pawns only shrink, so the masks the others are
/// flooded against only grow, and flooding step by step against growing masks ends where one flood against the last mask
/// ends. The cones against the first (largest) walls are a lower bound of the final cones, so a promotion or a capture they
/// already show is a leak at once. (lock_core.rs; `lock_reference::lock_test_reference` is the plain form, rule by rule.)
#[inline]
pub fn lock_test(pos: &Position, flagged: u8) -> bool { lock_test2(pos, flagged_bit(flagged)) != 0 }

/// The lock detector for both sides at once: of the sides in `ask` (FLAGGED_* bits), those it
/// proves unable to be mated, the same answers as lock_test with each side flagged. A level is
/// computed once for both sides; a side is proven at the first level that does not leak to it.
/// Kept out of line: inlined into the recursive Domino search it would bloat every level of it.
#[inline(never)]
pub fn lock_test2(pos: &Position, ask: u8) -> u8 {
    if pos.ep != NO_SQUARE { 0 } else { lock_board(&pos.bb, pos.side as i32, pos.castling as i32, ask as i32) as u8 }
}

/// The static tests for both sides at once: of the sides in `ask` (FLAGGED_* bits), those that
/// cannot be mated by the material test or the lock detector (cannot_mate with each side flagged).
pub fn cannot_mate2(pos: &Position, ask: u8) -> u8 { tempo2(pos, ask, static_tests2(pos, ask, TESTS_BOTH)) }

/// Of the sides in `ask` the static tests left open (not in `proven`), those the stalemated flagged
/// side proves: `proven` with them. Not part of the static tests inside the search (static_tests,
/// static_tests2): a quiet move can complete it, where the search does not ask them. (tempo2)
#[inline]
pub fn tempo2(pos: &Position, ask: u8, mut proven: u8) -> u8 {
    if ask & !proven & FLAGGED_WHITE != 0 && tempo_stalemate(pos, WHITE) { proven |= FLAGGED_WHITE; }
    if ask & !proven & FLAGGED_BLACK != 0 && tempo_stalemate(pos, BLACK) { proven |= FLAGGED_BLACK; }
    proven
}

/// The flagged side cannot be mated: the lock detector certifies it, or the stalemated flagged side. (lockCannotMate)
#[inline]
pub fn lock_cannot_mate(pos: &Position, flagged: u8) -> bool { lock_test(pos, flagged) || tempo_stalemate(pos, flagged) }

/// The static tests: either of the two (the lock with the stalemated flagged side). (cannotMate)
#[inline]
pub fn cannot_mate(pos: &Position, flagged: u8) -> bool { material_test(pos, flagged) || lock_test(pos, flagged) || tempo_stalemate(pos, flagged) }

// ─── When the static tests can change ────────────────────────────────────────────────────

/// Bits naming static tests, for the callers that ask only those whose answer can have changed.
pub const TEST_MATERIAL: u8 = 1;
pub const TEST_LOCK: u8 = 2;
pub const TESTS_BOTH: u8 = TEST_MATERIAL | TEST_LOCK;

/// The static tests whose answer a move can change (testsAfter). The material test reads the
/// pieces only, so only a capture or a promotion changes it. The lock detector reads the pawns,
/// the kings' and bishops' squares and the en passant square: a capture or a pawn move changes the
/// structure; a move after a double step can let the en passant right lapse (the detector fails
/// while it stands); and a king in a pawn's check stands on a square its reach would leave out, so
/// its step out of the check can complete a lock (pawn_check: the mover was in a pawn's check). Any
/// other king or bishop move stays inside its reach and leaves the fixed point as it was (the
/// reaches do not look at bishops, so a bishop's check changes nothing). A knight, rook or queen
/// fails the first version whatever it does; in the second, one that has just moved quietly has an
/// empty step square, so the boxed rule fails after it too. Asking only then proves the
/// same positions with the same node counts as asking after every capture or pawn move and one ply
/// later (the clock rule, halfmove <= 1, which needs no memory of the move before); a
/// pawn's check comes only from the move just played, so that rule covers the step out of it. A
/// test not asked can only cost a proof, never make a false one.
#[inline(always)]
pub fn tests_after(capture: bool, promotion: bool, pawn: bool, ep_before: bool, pawn_check: bool) -> u8 {
    (if capture || promotion { TEST_MATERIAL } else { 0 }) | (if capture || pawn || ep_before || pawn_check { TEST_LOCK } else { 0 })
}

/// Is the side to move in check by a pawn? (pawnCheck)
#[inline]
pub fn pawn_check(pos: &Position) -> bool {
    if pos.side == WHITE { sideways(north(pos.bb[(WHITE | KING) as usize])) & pos.bb[(BLACK | PAWN) as usize] != 0 }
    else { sideways(south(pos.bb[(BLACK | KING) as usize])) & pos.bb[(WHITE | PAWN) as usize] != 0 }
}

/// The static tests in `tests` for `flagged`.
#[inline]
pub fn static_tests(pos: &Position, flagged: u8, tests: u8) -> bool {
    (tests & TEST_MATERIAL != 0 && material_test(pos, flagged)) || (tests & TEST_LOCK != 0 && lock_test(pos, flagged))
}

/// The static tests in `tests` for the sides in `ask`: the sides proven.
pub fn static_tests2(pos: &Position, ask: u8, tests: u8) -> u8 {
    let mut proven = 0;
    if tests & TEST_MATERIAL != 0 {
        if ask & FLAGGED_WHITE != 0 && material_test(pos, WHITE) { proven |= FLAGGED_WHITE; }
        if ask & FLAGGED_BLACK != 0 && material_test(pos, BLACK) { proven |= FLAGGED_BLACK; }
    }
    let rest = ask & !proven;
    if rest != 0 && tests & TEST_LOCK != 0 { proven |= lock_test2(pos, rest); }
    proven
}
