//! Reading a FEN: a position some game can reach (fen.js). The outer layer every position from
//! outside comes in through; the ladder never calls it. from_fen reads the FEN (board::read_fen:
//! its syntax, one king a side, no pawn on an edge rank), puts right what can be read only one way
//! (castling rights, an en passant square, the move number: FenRead::fixed), and refuses a
//! position no game of chess or Chess960 can reach, by the known necessary conditions:
//! "oppcheck" (the side not to move is in check), "pawns", "pieces", "promo" (material, bishops
//! by the colour of their squares), "captures" (pawns off their files need more captures than
//! enemy men are missing) and "checks" (no last move of the other side, made back, leaves the
//! side to move out of check). from_fen_with(fen, false) keeps only the first four (the syntax,
//! the kings, the edge ranks, the side not to move out of check).

use crate::board::*;

#[inline(always)]
fn count(b: u64) -> u32 { b.count_ones() }
#[inline(always)]
fn men(pos: &Position, i: u8) -> u64 { pos.bb[i as usize] }

/// Material: at most 8 pawns and 16 men a side, the men beyond the starting set paid for by
/// missing pawns (bishops by the colour of their squares), and the captures the pawns' files need.
fn material_problem(pos: &Position) -> Option<&'static str> {
    for c in [WHITE, BLACK] {
        let (pawns, bishops) = (count(men(pos, c | PAWN)), men(pos, c | BISHOP));
        if pawns > 8 { return Some("pawns"); }
        if count(men(pos, c)) > 16 { return Some("pieces"); }
        let beyond = |b: u64, start: u32| count(b).saturating_sub(start);
        let extra = beyond(men(pos, c | QUEEN), 1) + beyond(men(pos, c | ROOK), 2) + beyond(men(pos, c | KNIGHT), 2)
            + beyond(bishops & DARK_SQUARES, 1) + beyond(bishops & !DARK_SQUARES, 1);
        if extra > 8 - pawns { return Some("promo"); }
    }
    for c in [WHITE, BLACK] {
        let pawns = men(pos, c | PAWN);
        let mut ahead = pawns << 8;
        ahead |= ahead << 8; ahead |= ahead << 16; ahead |= ahead << 32;
        if ahead & pawns == 0 { continue; }   // no two on one file: each can have stayed on its own
        // fewest[j]: the fewest file changes for the pawns so far, from the first j starting files
        let mut fewest = [0i32; 9];
        for file in 0..8i32 {
            for _ in 0..count(pawns & (FILE_A << file)) {
                let mut left = fewest[0];
                fewest[0] = 99;
                for j in 1..9 {
                    let here = left + (file - (j as i32 - 1)).abs();
                    left = fewest[j];
                    fewest[j] = here.min(fewest[j - 1]);
                }
            }
        }
        if fewest[8] > 16 - count(men(pos, c ^ WHITE)) as i32 { return Some("captures"); }
    }
    None
}

/// Is the king of the side to move out of check with these men on these squares?
fn safe_with(pos: &mut Position, set: &[(usize, u8)]) -> bool {
    let mut before = [0u8; 4];
    for (b, &(sq, man)) in before.iter_mut().zip(set) { *b = pos.replace(sq, man); }
    let safe = !in_check(pos);
    for (&b, &(sq, _)) in before.iter().zip(set).rev() { pos.replace(sq, b); }
    safe
}

/// Did the checks on the side to move come from a last move (checksExplained in fen.js)? ep: the
/// en passant square kept (NO_SQUARE: none); then only the two-square advance it records.
/// quiet_only: only moves that leave the halfmove clock running (a piece's move or castling). The
/// position is put back as it was.
fn checks_explained(pos: &mut Position, ep: i32, quiet_only: bool) -> bool {
    let t = tables();
    let (side, mover) = (pos.side, pos.side ^ WHITE);
    let (king, white) = (pos.king_square(side), mover == WHITE);
    let (up, first) = if white { (8, 0) } else { (-8, 7) };
    let pawn = mover | PAWN;
    if ep != NO_SQUARE { return safe_with(pos, &[((ep - up) as usize, pawn), ((ep + up) as usize, 0)]); }
    let checkers = attackers(pos, king, mover);
    // could the move from s, filling the squares filled, take every check away?
    let helps = |s: usize, filled: u64| {
        let mut rest = checkers & !bit(s);
        while rest != 0 {
            if t.between[king][lsb(rest)] & filled == 0 { return false; }
            rest &= rest - 1;
        }
        true
    };
    let occ = men(pos, WHITE) | men(pos, BLACK);
    let missing = count(men(pos, side)) < 16;
    let captured = if missing && !quiet_only { side | KNIGHT } else { 0 };   // a man captured by the last move, put back (any man blocks)
    let (passant, promotion) = (missing && count(men(pos, side | PAWN)) < 8, count(men(pos, pawn)) < 8);   // the pawn taken en passant; the pawn that promoted
    let mut movers = men(pos, mover);
    while movers != 0 {
        let s = lsb(movers); movers &= movers - 1;
        let man = pos.board[s];
        let (kind, file, rank) = (man & 7, (s & 7) as i32, if white { s >> 3 } else { 7 - (s >> 3) });
        // the man that came to s stood on x, and s held `taken` (0: nothing)
        let back = |pos: &mut Position, x: i32, stood: u8, taken: u8| occ & bit(x as usize) == 0 && helps(s, bit(x as usize)) && safe_with(pos, &[(x as usize, stood), (s, taken)]);
        if !quiet_only && (if kind == PAWN { rank >= 2 } else { promotion && kind != KING && rank == 7 }) {   // a pawn's advance or capture
            let one = s as i32 - up;
            if back(pos, one, pawn, 0) { return true; }
            let free = occ & bit(one as usize) == 0;
            if kind == PAWN && rank == 3 && free && back(pos, one - up, pawn, 0) { return true; }
            for df in [-1i32, 1] {
                if !(0..8).contains(&(file + df)) { continue; }
                let x = one + df;
                if captured != 0 && back(pos, x, pawn, captured) { return true; }
                if kind == PAWN && passant && rank == 5 && free && occ & bit(x as usize) == 0 && helps(s, bit(x as usize) | bit(one as usize))
                    && safe_with(pos, &[(x as usize, pawn), (s, 0), (one as usize, side | PAWN)]) { return true; }
            }
        }
        if kind == PAWN { continue; }
        let mut from = !occ & match kind {
            KNIGHT => t.knight[s],
            KING => t.king[s],
            BISHOP => t.bishop_attacks(s, occ),
            ROOK => t.rook_attacks(s, occ),
            _ => t.rook_attacks(s, occ) | t.bishop_attacks(s, occ),
        };
        while from != 0 {
            let x = lsb(from) as i32; from &= from - 1;
            if helps(s, bit(x as usize)) && safe_with(pos, &[(x as usize, man), (s, captured)]) { return true; }
        }
        if kind == KING && rank == 0 && (file == 2 || file == 6) {             // castling: the king beside its rook
            let king_side = file == 6;
            let rook_sq = if king_side { s - 1 } else { s + 1 };
            if pos.board[rook_sq] != mover | ROOK { continue; }
            for kx in 1..7usize { for rx in 0..8usize {
                if rx == kx || king_side != (rx > kx) { continue; }
                let (k_sq, r_sq) = (8 * first + kx, 8 * first + rx);
                let filled = bit(k_sq) | bit(r_sq);
                if filled & occ & !bit(s) & !bit(rook_sq) != 0 || !helps(rook_sq, filled) { continue; }
                if safe_with(pos, &[(s, 0), (rook_sq, 0), (k_sq, man), (r_sq, mover | ROOK)]) { return true; }
            } }
        }
    }
    false
}

/// Reads a FEN into a position some game can reach (fromFen in mateless.js); strict: false keeps
/// only the syntax, the kings, the edge ranks and the side not to move out of check.
pub fn from_fen_with(fen: &str, strict: bool) -> Result<FenRead, &'static str> {
    let mut r = read_fen(fen)?;
    let side = r.pos.side;
    if is_attacked(&r.pos, r.pos.king_square(side ^ WHITE), side) { return Err("oppcheck"); }
    if strict {
        if let Some(e) = material_problem(&r.pos) { return Err(e); }
        let mut ep = r.ep_declared;
        if ep != NO_SQUARE && !checks_explained(&mut r.pos, ep, false) { ep = NO_SQUARE; r.pos.ep = NO_SQUARE; r.ep_declared = NO_SQUARE; r.fixed |= FIXED_EN_PASSANT; }
        if ep == NO_SQUARE && in_check(&r.pos) && !(r.pos.halfmove > 0 && checks_explained(&mut r.pos, NO_SQUARE, true)) {
            if !checks_explained(&mut r.pos, NO_SQUARE, false) { return Err("checks"); }
            if r.pos.halfmove > 0 {   // only a capture or a pawn move gives these checks: the clock starts again
                r.pos.halfmove = 0;
                r.fixed = (r.fixed & !FIXED_FULLMOVE) | FIXED_HALFMOVE;
                r.fullmove = r.fullmove_read.max(1);
                if r.fullmove_read < 1 { r.fixed |= FIXED_FULLMOVE; }
            }
        }
    }
    Ok(r)
}

/// Reads a FEN into a position some game can reach (fromFen in mateless.js).
pub fn from_fen(fen: &str) -> Result<Position, &'static str> { from_fen_with(fen, true).map(|r| r.pos) }
