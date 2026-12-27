//! The lock detector written out plainly: every set on every pass, as the fixed point is defined, with none of the
//! shortcuts of lock_core.rs. Nothing asks it but `examples/lockcheck.rs`, which checks that the two agree.

use crate::board::{BISHOP, BLACK, DARK_SQUARES, diagonal, KING, KNIGHT, NO_SQUARE, north, PAWN, Position, QUEEN,
    RANK_1, RANK_8, ROOK, sideways, south, WHITE, zone};

/// Two bishops of one side on squares of one colour? (twinBishops)
fn twin_bishops(b: u64) -> bool { (b & DARK_SQUARES).count_ones() > 1 || (b & !DARK_SQUARES).count_ones() > 1 }

struct Census { wp: u64, bp: u64, wk: u64, bk: u64, wb: u64, bb: u64 }

/// Does the structure leak to the flagged king? (All ten sets updated on every pass.)
fn leaks(c: &Census, flagged: u8) -> bool {
    let (wp, bp, wk, bk) = (c.wp, c.bp, c.wk, c.bk);
    let (mut w_cone, mut b_cone, mut w_fixed, mut b_fixed) = (wp, bp, wp, bp);
    let (mut w_king, mut b_king, mut w_bish, mut b_bish) = (wk, bk, c.wb, c.bb);
    let (mut b_take, mut w_take) = (bk, wk);
    loop {
        let w_wall = wp & !b_take;
        let b_wall = bp & !w_take;
        let nw_fixed = w_fixed & w_wall & south(b_wall | w_fixed);
        let nb_fixed = b_fixed & b_wall & north(w_wall | b_fixed);
        let mut nw_cone = w_cone;
        loop { let a = nw_cone | (north(nw_cone) & !b_wall); if a == nw_cone { break; } nw_cone = a; }
        let mut nb_cone = b_cone;
        loop { let a = nb_cone | (south(nb_cone) & !w_wall); if a == nb_cone { break; } nb_cone = a; }
        let b_hit = sideways(south(nb_fixed));
        let mut nw_king = w_king;
        { let m = !(nw_fixed | b_hit);
          loop { let a = nw_king | (zone(nw_king) & m); if a == nw_king { break; } nw_king = a; } }
        let w_hit = sideways(north(nw_fixed));
        let mut nb_king = b_king;
        { let m = !(nb_fixed | w_hit);
          loop { let a = nb_king | (zone(nb_king) & m); if a == nb_king { break; } nb_king = a; } }
        let (mut nw_bish, mut nb_bish) = (w_bish, b_bish);
        if nw_bish | nb_bish != 0 {
            let m = !(nw_fixed | nb_fixed);
            loop {
                let a = nw_bish | (diagonal(nw_bish) & m);
                let d = nb_bish | (diagonal(nb_bish) & m);
                if a == nw_bish && d == nb_bish { break; }
                nw_bish = a; nb_bish = d;
            }
        }
        let mut nb_take = b_take | nb_king;
        loop { let a = nb_take | south(nb_take & !b_wall); if a == nb_take { break; } nb_take = a; }
        let mut nw_take = w_take | nw_king;
        loop { let a = nw_take | north(nw_take & !w_wall); if a == nw_take { break; } nw_take = a; }
        let changed = (nw_cone ^ w_cone) | (nb_cone ^ b_cone) | (nw_fixed ^ w_fixed) | (nb_fixed ^ b_fixed)
            | (nw_king ^ w_king) | (nb_king ^ b_king) | (nw_bish ^ w_bish) | (nb_bish ^ b_bish)
            | (nb_take ^ b_take) | (nw_take ^ w_take);
        w_cone = nw_cone; b_cone = nb_cone; w_fixed = nw_fixed; b_fixed = nb_fixed;
        w_king = nw_king; b_king = nb_king; w_bish = nw_bish; b_bish = nb_bish;
        b_take = nb_take; w_take = nw_take;
        if changed == 0 { break; }
    }
    if (w_cone & RANK_8) | (b_cone & RANK_1) != 0 { return true; }                 // a pawn can promote
    if north(sideways(w_cone)) & b_cone != 0 { return true; }                       // a pawn can capture
    if diagonal(w_bish) & b_cone != 0 || diagonal(b_bish) & w_cone != 0 { return true; }   // a bishop meets a pawn's path
    // The mating net.
    let (attack, reach, free, spare);
    if flagged == WHITE {
        attack = diagonal(b_bish) | sideways(south(b_cone));
        reach = w_king;
        free = !(w_cone | zone(b_king) | attack);
        spare = free & !w_bish;
    } else {
        attack = diagonal(w_bish) | sideways(north(w_cone));
        reach = b_king;
        free = !(b_cone | zone(w_king) | attack);
        spare = free & !b_bish;
    }
    let flight = sideways(spare) | north(spare) | south(spare) | ((north(free) | south(free)) & sideways(free));
    attack & reach & !flight != 0
}

/// The lock detector: the same answers as `lock_test`.
pub fn lock_test_reference(pos: &Position, flagged: u8) -> bool {
    let b = &pos.bb;
    if b[(WHITE | KNIGHT) as usize] | b[(BLACK | KNIGHT) as usize] | b[(WHITE | ROOK) as usize] | b[(BLACK | ROOK) as usize]
        | b[(WHITE | QUEEN) as usize] | b[(BLACK | QUEEN) as usize] != 0 { return false; }
    if pos.ep != NO_SQUARE { return false; }
    if twin_bishops(b[(WHITE | BISHOP) as usize]) || twin_bishops(b[(BLACK | BISHOP) as usize]) { return false; }
    let c = Census { wp: b[(WHITE | PAWN) as usize], bp: b[(BLACK | PAWN) as usize], wk: b[(WHITE | KING) as usize],
                     bk: b[(BLACK | KING) as usize], wb: b[(WHITE | BISHOP) as usize], bb: b[(BLACK | BISHOP) as usize] };
    !leaks(&c, flagged)
}
