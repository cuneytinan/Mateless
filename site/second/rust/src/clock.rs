//! The search under a move rule, bounded by the clock (`src/clock.js`, the second version).
//!
//! Under a move rule the question for one side is: can it be mated before the game ends by
//! itself? From a position with the clock at c, the lines that make no capture and no pawn move
//! stay in the region: there the pawns stand still and the material does not change, and a line
//! lasts at most move_rule - c plies. A capture or a pawn move (an exit) puts the clock back to 0,
//! and the ladder's searches without the rule judge what may follow. The search walks the region
//! depth first, closed by the clock rather than by a ply ceiling, and cuts a position when neither a
//! mate nor an exit that is not dead by material can come in the plies left (region.rs).
//! src/clock.js explains the bound; each item here names its JavaScript counterpart, and the
//! moves, the budget and the cuts are the same, so a search plays the same nodes.

use crate::board::{Ctx, FLAG_CASTLE, FLAG_EP, FLAG_PROMO, generate_legal_moves, has_legal_move, in_check, make, MOVE_STRIDE, PAWN,
    Position, PROMOTION_ORDER, rights_from_skeleton, STANDARD_SKELETON, unmake, WHITE, write_key};
use crate::domino::{Failure, PositionSet, SearchResult};
use crate::region::{Clock, clock_open, in_time, LEVELS};

/// The search under a move rule runs where the rule can end a line within this many plies (or the
/// caller's ply ceiling, if higher): 20 moves of each side. (REGION_REACH)
pub const REGION_REACH: u32 = 40;

/// The search under a move rule (ClockSearch). Keeps the last region of each mater for the searches
/// that follow.
pub struct ClockSearch {
    pos: Position, seen: PositionSet, dead: PositionSet, moves: Vec<[u32; MOVE_STRIDE]>, clock: Clock,
    flagged: u8, move_rule: u32, budget: i64, failure: Failure, bounded: bool,
}

impl Default for ClockSearch { fn default() -> Self { Self::new() } }

impl ClockSearch {
    pub fn new() -> ClockSearch {
        ClockSearch { pos: Position::empty(rights_from_skeleton(&STANDARD_SKELETON)), seen: PositionSet::new(), dead: PositionSet::new(),
                      moves: vec![[0; MOVE_STRIDE]; 160], clock: Clock::new(),
                      flagged: WHITE, move_rule: 0, budget: 0, failure: Failure::None, bounded: false }
    }

    /// Can `flagged` be mated before the move rule ends the game? (ClockSearch.run) `repeat`: the
    /// repetition set, or None; `exit_dead(pos, flagged)`: the ladder at an exit, (proven, nodes).
    pub fn run(&mut self, root: &Position, flagged: u8, move_rule: u32, budget: i64, repeat: Option<&PositionSet>,
               exit_dead: &mut dyn FnMut(&Position, u8) -> (bool, i64)) -> SearchResult {
        self.pos.copy_from(root);
        self.flagged = flagged; self.move_rule = move_rule; self.budget = budget; self.failure = Failure::None;
        self.seen.clear(); self.dead.clear();
        let repeat = repeat.filter(|r| r.count() > 0);
        let mut ctx = Ctx::default();
        if !has_legal_move(&self.pos, &mut ctx) {
            let mated = self.pos.side == flagged && ctx.checks > 0;
            return SearchResult { proven: !mated, failure: if mated { Failure::Mate } else { Failure::None }, budget_left: budget, ruled: false };
        }
        let left = (move_rule as i32).saturating_sub_unsigned(self.pos.halfmove);
        self.bounded = self.pos.castling == 0 && left > 0 && left <= 2 * (LEVELS - 1);   // castling would let a king or rook jump
        if self.bounded { clock_open(&mut self.clock, &self.pos, (flagged ^ WHITE) as i32, left); }
        let hit = self.node(0, repeat, exit_dead);
        let proven = !hit;
        SearchResult { proven, failure: if proven { Failure::None } else { self.failure }, budget_left: self.budget.max(0), ruled: proven }
    }

    fn node(&mut self, ply: usize, repeat: Option<&PositionSet>, exit_dead: &mut dyn FnMut(&Position, u8) -> (bool, i64)) -> bool {
        let k = write_key(&self.pos);
        if let Some(r) = repeat { if r.has(&k) { return false; } }          // the repetition rule ends the game: drawn
        if !self.seen.add_clock(k, self.pos.halfmove.min(0xfffe) as u16) { return false; }   // met before: covered there
        let rem = self.move_rule as i32 - self.pos.halfmove as i32;
        if rem <= 0 { return false; }                                      // the move rule ends the game
        if self.bounded && !in_time(&mut self.clock, &self.pos, rem) { return false; }   // nothing can come in time
        if ply >= self.moves.len() { self.moves.push([0; MOVE_STRIDE]); }
        let n = generate_legal_moves(&self.pos, &mut self.moves[ply]);
        let flagged = self.flagged;
        for pass in 0..2 {
            for i in 0..n {
                let mv = self.moves[ply][i];
                let (from, to, flags) = ((mv & 63) as usize, ((mv >> 6) & 63) as usize, mv >> 12);
                let exit = (self.pos.board[to] != 0 && flags & FLAG_CASTLE == 0) || flags & FLAG_EP != 0 || self.pos.board[from] & 7 == PAWN;
                if exit != (pass == 0) { continue; }
                let choices = if flags & FLAG_PROMO != 0 { 4 } else { 1 };
                for c in 0..choices {
                    let b = self.budget; self.budget = b - 1;
                    if b <= 0 { self.failure = Failure::Budget; return true; }
                    let u = make(&mut self.pos, mv, PROMOTION_ORDER[c]);
                    let mut ctx = Ctx::default();
                    let hit = if self.pos.side == flagged && in_check(&self.pos) && !has_legal_move(&self.pos, &mut ctx) {
                        self.failure = Failure::Mate; true
                    } else if exit {
                        if !self.exit_is_dead(exit_dead) { self.failure = Failure::Horizon; true } else { false }
                    } else { self.node(ply + 1, repeat, exit_dead) };
                    unmake(&mut self.pos, &u);
                    if hit { return true; }
                }
            }
        }
        false
    }

    /// Is the exit on the board dead? Its nodes are paid from the budget. (exitIsDead)
    fn exit_is_dead(&mut self, exit_dead: &mut dyn FnMut(&Position, u8) -> (bool, i64)) -> bool {
        let k = write_key(&self.pos);
        if self.dead.has(&k) { return true; }
        let (proven, nodes) = exit_dead(&self.pos, self.flagged);
        self.budget -= nodes;
        if proven { self.dead.add(k); }
        proven
    }
}
