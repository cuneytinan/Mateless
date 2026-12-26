//! Mateless's clock bound, in its simplest form.
//!
//! Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
//! Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
//! how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
//! first, and the search (lib.rs) need not look at that position's moves.
//!
//! The answer is a lower bound: it never says "too late" of something that can come in time. Every
//! man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
//!
//! ```text
//!   a mate       on some square the king can walk to, one man checks it and the men of the other side
//!                together cover every flight the pawns leave open, or a man of its own stands
//!                there. Each of them walks to the square it covers its share from.
//!   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
//!   a pawn move  at once, or once the man in front of the pawn has stepped aside.
//! ```
//!
//! The two sides move in turns and either may wait, so the plies follow from the moves each side
//! needs.
//!
//! Squares: a1 = 0, b1 = 1, ..., h8 = 63.

use std::collections::HashMap;
use std::rc::Rc;

/// The FEN letter of the man on each square, `.` when empty.
type Board = [char; 64];
type Step = (i32, i32);
/// A man and its square.
type Man = (char, usize);

const FAR: i32 = 99; // the moves to a square a man never reaches
const EXACT_MEN: usize = 4; // with more men than this, the cover of a net is counted roughly

const KNIGHT_STEPS: [Step; 8] = [
    (1, 2),
    (2, 1),
    (2, -1),
    (1, -2),
    (-1, -2),
    (-2, -1),
    (-2, 1),
    (-1, 2),
];
const ROOK_STEPS: [Step; 4] = [(1, 0), (0, 1), (-1, 0), (0, -1)];
const BISHOP_STEPS: [Step; 4] = [(1, 1), (-1, 1), (-1, -1), (1, -1)];
const KING_STEPS: [Step; 8] = [
    (1, 0),
    (0, 1),
    (-1, 0),
    (0, -1),
    (1, 1),
    (-1, 1),
    (-1, -1),
    (1, -1),
];

/// A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of
/// the net).
#[derive(Clone, Copy)]
struct Help {
    moves: i32,
    covers: u32,
}

fn is_own(man: char, white: bool) -> bool {
    if white {
        man.is_ascii_uppercase()
    } else {
        man.is_ascii_lowercase()
    }
}

fn is_white(man: char) -> bool {
    man.is_ascii_uppercase()
}

fn kind(man: char) -> char {
    man.to_ascii_lowercase()
}

/// The square a step away, if it is on the board.
fn step(sq: usize, (df, dr): Step) -> Option<usize> {
    let (file, rank) = (sq as i32 % 8 + df, sq as i32 / 8 + dr);
    ((0..8).contains(&file) && (0..8).contains(&rank)).then_some((8 * rank + file) as usize)
}

fn has(set: u64, sq: usize) -> bool {
    set >> sq & 1 != 0
}

/// The plies until one side has made `moves` moves, the last of them ending the line, and the other
/// side `others` before it; first: the side that ends the line is to move.
fn line(moves: i32, others: i32, first: bool) -> i32 {
    if first {
        2 * moves.max(others + 1) - 1
    } else {
        2 * moves.max(others)
    }
}

/// The bound for one side, on boards with these pawns and these men.
pub struct Clock {
    white: bool,       // the side asked about
    pawns: Board,      // the board with nothing but its pawns
    guarded: [u64; 2], // the squares each side's pawns attack: Black's, then White's
    counts: Vec<char>, // the men whose capture may leave a mate possible
    // what is worked out once, when asked
    distances: HashMap<Man, Rc<[i32; 64]>>,
    helps: HashMap<(Man, usize), Rc<Vec<Help>>>,
}

impl Clock {
    /// The bound for the side asked about, White (white = true) or Black.
    pub fn new(board: &Board, white: bool) -> Clock {
        let pawns = board.map(|man| if kind(man) == 'p' { man } else { '.' });
        let mut guarded = [0, 0];
        for (sq, &man) in pawns.iter().enumerate().filter(|(_, &man)| man != '.') {
            let up = if is_white(man) { 1 } else { -1 };
            for to in [-1, 1].into_iter().filter_map(|df| step(sq, (df, up))) {
                guarded[is_white(man) as usize] |= 1 << to;
            }
        }
        // A capture does not count when it leaves the other side a bare king, or one knight or bishop
        // against a bare king.
        let leaves_a_mate = |taken: &char| {
            let mut left: Vec<char> = board
                .iter()
                .copied()
                .filter(|&man| man != '.' && kind(man) != 'k')
                .collect();
            left.remove(left.iter().position(|man| man == taken).unwrap());
            let others: Vec<char> = left
                .iter()
                .copied()
                .filter(|&man| !is_own(man, white))
                .collect();
            others.len() > 1
                || (others.len() == 1 && !(matches!(kind(others[0]), 'n' | 'b') && left.len() == 1))
        };
        let counts = "PNBRQpnbrq"
            .chars()
            .filter(|man| board.contains(man))
            .filter(leaves_a_mate)
            .collect();
        Clock {
            white,
            pawns,
            guarded,
            counts,
            distances: HashMap::new(),
            helps: HashMap::new(),
        }
    }

    /// Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
    /// board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
    /// passant capture stands near the move rule: the pawn has just moved.)
    pub fn in_time(&mut self, board: &Board, white_to_move: bool, plies: i32) -> bool {
        let men: Vec<Man> = (0..64)
            .filter(|&sq| board[sq] != '.' && kind(board[sq]) != 'p')
            .map(|sq| (board[sq], sq))
            .collect();
        self.exit_in_time(board, &men, white_to_move, plies)
            || self.mate_in_time(&men, white_to_move, plies)
    }

    /// The squares the pawns of White (by_white = true) or Black attack.
    fn guarded(&self, by_white: bool) -> u64 {
        self.guarded[by_white as usize]
    }

    /// The squares a man attacks: up to the first pawn, which it attacks too.
    fn attacks(&self, man: char, from: usize) -> u64 {
        let (steps, once): (&[Step], bool) = match kind(man) {
            'n' => (&KNIGHT_STEPS, true),
            'k' => (&KING_STEPS, true),
            'r' => (&ROOK_STEPS, false),
            'b' => (&BISHOP_STEPS, false),
            _ => (&KING_STEPS, false),
        };
        let mut set = 0;
        for &s in steps {
            let mut at = from;
            while let Some(to) = step(at, s) {
                set |= 1 << to;
                if once || self.pawns[to] != '.' {
                    break;
                }
                at = to;
            }
        }
        set
    }

    /// The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy
    /// pawn attacks.
    fn distances(&mut self, man: Man) -> Rc<[i32; 64]> {
        if let Some(known) = self.distances.get(&man) {
            return known.clone();
        }
        let closed = if kind(man.0) == 'k' {
            self.guarded(!is_white(man.0))
        } else {
            0
        };
        let mut d = [FAR; 64];
        d[man.1] = 0;
        let mut queue = vec![man.1];
        let mut i = 0;
        while i < queue.len() {
            let next = self.attacks(man.0, queue[i]) & !closed;
            for to in 0..64 {
                if has(next, to) && self.pawns[to] == '.' && d[to] == FAR {
                    d[to] = d[queue[i]] + 1;
                    queue.push(to);
                }
            }
            i += 1;
        }
        self.distances.entry(man).or_insert(Rc::new(d)).clone()
    }

    // ---- A capture or a pawn move ----

    fn exit_in_time(
        &mut self,
        board: &Board,
        men: &[Man],
        white_to_move: bool,
        plies: i32,
    ) -> bool {
        for (sq, &man) in board
            .iter()
            .enumerate()
            .filter(|(_, &man)| man != '.' && kind(man) != 'k')
        {
            let by_white = !is_white(man); // the side that takes it
            let first = white_to_move == by_white;
            if kind(man) == 'p' {
                let up = if by_white { -1 } else { 1 };
                let ahead = step(sq, (0, up)).unwrap();
                let soonest = if first { 2 } else { 1 };
                if self.pawns[ahead] == '.'
                    && (if board[ahead] == '.' { soonest } else { 2 }) <= plies
                {
                    return true; // it advances
                }
                let mut beside = [-1, 1]
                    .into_iter()
                    .filter_map(|df| step(sq, (df, up)))
                    .map(|to| self.pawns[to]);
                if soonest <= plies
                    && beside.any(|pawn| is_own(pawn, by_white) && self.counts.contains(&pawn))
                {
                    return true; // it takes a pawn
                }
            }
            if !self.counts.contains(&man) {
                continue;
            }
            let own = if kind(man) == 'p' {
                None
            } else {
                Some(self.distances((man, sq)))
            };
            for &taker in men.iter().filter(|taker| is_own(taker.0, by_white)) {
                // a man takes it, on the way or on its square
                let d = self.distances(taker);
                let takes = |to: usize| match &own {
                    None => {
                        line(d[to] + 1, 0, first) <= plies && has(self.attacks(taker.0, to), sq)
                    }
                    Some(own) => {
                        to != taker.1 && own[to] != FAR && line(d[to], own[to], first) <= plies
                    }
                };
                if (0..64).any(|to| d[to] != FAR && takes(to)) {
                    return true;
                }
            }
            if let Some(own) = own {
                // a pawn takes it
                if (0..64).any(|to| {
                    has(self.guarded(by_white), to)
                        && own[to] != FAR
                        && line(1, own[to], first) <= plies
                }) {
                    return true;
                }
            }
        }
        false
    }

    // ---- A mate ----

    /// The squares of the net round a king on k: k itself, then the flights the pawns leave open.
    fn net(&self, k: usize) -> Vec<usize> {
        let mut squares = vec![k];
        squares.extend(
            KING_STEPS
                .into_iter()
                .filter_map(|s| step(k, s))
                .filter(|&to| {
                    !is_own(self.pawns[to], self.white) && !has(self.guarded(!self.white), to)
                }),
        );
        squares
    }

    /// The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
    /// nothing more than one before it is left out. A king covers nothing from beside the other king,
    /// so it never gives the check.
    fn helps(&mut self, man: Man, k: usize) -> Rc<Vec<Help>> {
        if let Some(known) = self.helps.get(&(man, k)) {
            return known.clone();
        }
        let squares = self.net(k);
        let d = self.distances(man);
        let beside = |to: usize| {
            kind(man.0) == 'k' && KING_STEPS.into_iter().any(|s| step(k, s) == Some(to))
        };
        let mut places: Vec<usize> = (0..64)
            .filter(|&to| d[to] != FAR && to != k && !beside(to))
            .collect();
        places.sort_by_key(|&to| d[to]);
        let mut ways: Vec<Help> = Vec::new();
        for to in places {
            let set = self.attacks(man.0, to);
            let covers = (0..squares.len())
                .filter(|&i| has(set, squares[i]))
                .fold(0, |bits, i| bits | 1 << i);
            if covers != 0 && ways.iter().all(|way| covers & !way.covers != 0) {
                ways.push(Help {
                    moves: d[to],
                    covers,
                });
            }
        }
        self.helps.entry((man, k)).or_insert(Rc::new(ways)).clone()
    }

    /// Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
    /// more than EXACT_MEN men: can each square alone be covered by one of them?
    fn covered(&mut self, men: &[Man], k: usize, need: u32, moves: i32) -> bool {
        if need == 0 {
            return true;
        }
        if men.len() > EXACT_MEN {
            let mut found = 0;
            for &man in men {
                found |= self
                    .helps(man, k)
                    .iter()
                    .filter(|way| way.moves <= moves)
                    .fold(0, |bits, way| bits | way.covers);
            }
            return need & !found == 0;
        }
        let Some((&man, others)) = men.split_first() else {
            return false;
        };
        self.covered(others, k, need, moves) // without the first man
            || self.helps(man, k).iter().any(|way| {
                way.moves <= moves
                    && way.covers & need != 0
                    && self.covered(others, k, need & !way.covers, moves - way.moves)
            })
    }

    /// Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
    /// stand on a flight, with king_moves moves left between them and the king; the other side has
    /// `moves`.
    fn closes(
        &mut self,
        men: &[Man],
        own: &[Man],
        k: usize,
        need: u32,
        king_moves: i32,
        moves: i32,
    ) -> bool {
        let Some((&man, rest)) = own.split_first() else {
            return self.covered(men, k, need, moves);
        };
        if self.closes(men, rest, k, need, king_moves, moves) {
            return true;
        }
        let d = self.distances(man);
        self.net(k).into_iter().enumerate().skip(1).any(|(i, sq)| {
            need >> i & 1 != 0
                && d[sq] <= king_moves
                && self.closes(men, rest, k, need & !(1 << i), king_moves - d[sq], moves)
        })
    }

    fn mate_in_time(&mut self, men: &[Man], white_to_move: bool, plies: i32) -> bool {
        let first = white_to_move != self.white; // the side that mates is to move
        let moves = if first { (plies + 1) / 2 } else { plies / 2 }; // the moves it has
        let king_moves = if first { moves - 1 } else { moves }; // and the other side
        if moves < 1 {
            return false;
        }
        let (mut own, others): (Vec<Man>, Vec<Man>) =
            men.iter().partition(|man| is_own(man.0, self.white));
        let king = own.remove(own.iter().position(|man| kind(man.0) == 'k').unwrap());
        let d = self.distances(king);
        (0..64).any(|k| {
            d[k] <= king_moves && !has(self.guarded(!self.white), k) && {
                let need = (1 << self.net(k).len()) - 1;
                self.closes(&others, &own, k, need, king_moves - d[k], moves)
            }
        })
    }
}
