//! Mateless's arbiter, full version, in its simplest form.
//!
//! Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
//! resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
//! when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
//! answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
//!
//! ```text
//!   1. the material test   the other side has too little material to mate at all;
//!   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
//!                          side runs into a stalemate whatever is played (lock.rs);
//!   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
//!                          played in all, in a stalemate or in a position that a rung above proves.
//!   When the search ends without having met a mate:
//!   4. the stuck mater     whatever the side plays, the other side has no legal move;
//!   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
//!   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
//!                          can come before it does (clock.rs).
//! ```
//!
//! Sound, not complete: what it proves is certain. What it does not prove stays open: the search
//! met a mate (then the side can be mated), or it reached its last ply or its budget (then the
//! answer is unknown, and the side's opponent is taken to be able to mate).
//!
//! A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
//! since every later position is reached from this one by legal moves. The game also counts
//! repetitions and ends at the move rule and the repetition rule.
//!
//! Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
//! kept from one search to the next. This version leaves all of that out. The answers are the same,
//! and so are the numbers of moves the searches play.
//!
//! Squares: a1 = 0, b1 = 1, ..., h8 = 63.

mod clock;
pub mod lock;

use clock::Clock;
use std::collections::{HashMap, HashSet};

/// The FEN letter of the man on each square, `.` when empty.
pub type Board = [char; 64];

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub struct Position {
    pub board: Board,
    pub white_to_move: bool,
    /// The rooks that may still castle: White's king side and queen side, then Black's.
    pub rooks: [Option<usize>; 4],
    /// The en passant square, only while a legal capture onto it exists.
    pub en_passant: Option<usize>,
    /// Plies since the last capture or pawn move.
    pub halfmove: u32,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Move {
    pub from: usize,
    /// Castling is the king's move onto its own rook.
    pub to: usize,
    /// `q`, `r`, `b` or `n`.
    pub promotion: Option<char>,
}

/// What a proof rests on, or why there is none.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Reason {
    // proven: by the material test, the lock detector, the Domino search, the stuck mater, the deep
    // search, the rules
    Material,
    Lock,
    Domino,
    Stuck,
    Deep,
    Rules,
    // not proven: the search met a mate, its last ply, or ran out of nodes
    Mate,
    Horizon,
    Budget,
}

impl Reason {
    pub fn in_words(self) -> &'static str {
        match self {
            Reason::Material => "material",
            Reason::Lock => "lock",
            Reason::Domino => "domino",
            Reason::Stuck => "stuck",
            Reason::Deep => "deep",
            Reason::Rules => "rules",
            Reason::Mate => "mate",
            Reason::Horizon => "horizon",
            Reason::Budget => "budget",
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Proof {
    /// The side can never be mated.
    pub proven: bool,
    pub reason: Reason,
    /// The moves the searches played.
    pub nodes: u32,
}

/// How a game stands.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum GameResult {
    Ongoing,
    WhiteMates,
    BlackMates,
    Stalemate,
    SeventyFiveMoves,
    Fivefold,
    DeadPosition,
    WhiteOnTime,
    BlackOnTime,
    WhiteByResignation,
    BlackByResignation,
    DrawOnTime,
    DrawOnResignation,
    FiftyMoves,
    Threefold,
}

impl GameResult {
    pub fn in_words(self) -> &'static str {
        match self {
            GameResult::Ongoing => "ongoing",
            GameResult::WhiteMates => "white checkmates",
            GameResult::BlackMates => "black checkmates",
            GameResult::Stalemate => "stalemate",
            GameResult::SeventyFiveMoves => "75-move rule",
            GameResult::Fivefold => "fivefold repetition",
            GameResult::DeadPosition => "dead position",
            GameResult::WhiteOnTime => "white wins on time",
            GameResult::BlackOnTime => "black wins on time",
            GameResult::WhiteByResignation => "white wins by resignation",
            GameResult::BlackByResignation => "black wins by resignation",
            GameResult::DrawOnTime => "draw on time",
            GameResult::DrawOnResignation => "draw on resignation",
            GameResult::FiftyMoves => "50-move rule",
            GameResult::Threefold => "threefold repetition",
        }
    }
}

const DOMINO_PLIES: u32 = 3;
const DOMINO_NODES: u32 = 10;
const DEEP_PLIES: u32 = 9;
const DEEP_NODES: u32 = 5000;
const RULE_PLIES: u32 = 40; // the move rule is asked about from so many plies before it on
const RULE_NODES: u32 = 200_000;

type Step = (i32, i32);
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

/// The steps of a piece; a rook, a bishop and a queen repeat theirs.
fn steps(kind: char) -> &'static [Step] {
    match kind {
        'n' => &KNIGHT_STEPS,
        'r' => &ROOK_STEPS,
        'b' => &BISHOP_STEPS,
        _ => &KING_STEPS,
    }
}

// ---- The board ----

fn is_own(man: char, white: bool) -> bool {
    if white {
        man.is_ascii_uppercase()
    } else {
        man.is_ascii_lowercase()
    }
}

/// `N` and `n` are both `n`.
fn kind_of(man: char) -> char {
    man.to_ascii_lowercase()
}

/// White's `n` is `N`.
fn man_of(kind: char, white: bool) -> char {
    if white {
        kind.to_ascii_uppercase()
    } else {
        kind
    }
}

/// The man on a file and rank: `.` when the square is empty, a space off the board.
fn at(board: &Board, file: i32, rank: i32) -> char {
    if (0..8).contains(&file) && (0..8).contains(&rank) {
        board[(8 * rank + file) as usize]
    } else {
        ' '
    }
}

fn count(board: &Board, man: char) -> usize {
    board.iter().filter(|&&m| m == man).count()
}

/// The men on dark squares only; a1 is dark.
fn count_on_dark(board: &Board, man: char) -> usize {
    (0..64)
        .filter(|sq| board[*sq] == man && (sq % 8 + sq / 8) % 2 == 0)
        .count()
}

/// Does a man of White (by_white = true) or Black attack the square?
fn attacked(board: &Board, sq: usize, by_white: bool) -> bool {
    let (file, rank) = ((sq % 8) as i32, (sq / 8) as i32);
    let behind = if by_white { rank - 1 } else { rank + 1 }; // a white pawn attacks from one rank below
    let pawn = man_of('p', by_white);
    if at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn {
        return true;
    }
    if KNIGHT_STEPS
        .iter()
        .any(|(df, dr)| at(board, file + df, rank + dr) == man_of('n', by_white))
    {
        return true;
    }
    for (df, dr) in KING_STEPS {
        let (mut f, mut r) = (file + df, rank + dr);
        if at(board, f, r) == man_of('k', by_white) {
            return true;
        }
        while at(board, f, r) == '.' {
            f += df;
            r += dr;
        }
        let man = at(board, f, r);
        let slider = if df != 0 && dr != 0 { 'b' } else { 'r' };
        if man == man_of('q', by_white) || man == man_of(slider, by_white) {
            return true;
        }
    }
    false
}

fn in_check(board: &Board, white: bool) -> bool {
    let king = board.iter().position(|&man| man == man_of('k', white));
    king.is_some_and(|sq| attacked(board, sq, !white))
}

// ---- Moves ----

fn is_castling(p: &Position, m: Move) -> bool {
    kind_of(p.board[m.from]) == 'k' && is_own(p.board[m.to], p.white_to_move)
}

/// The board after a move.
fn move_men(p: &Position, m: Move) -> Board {
    let mut board = p.board;
    let man = board[m.from];
    let first = m.from - m.from % 8;
    if is_castling(p, m) {
        let rook = board[m.to];
        let (king_to, rook_to) = if m.to > m.from {
            (first + 6, first + 5)
        } else {
            (first + 2, first + 3)
        };
        board[m.from] = '.';
        board[m.to] = '.';
        board[king_to] = man;
        board[rook_to] = rook;
        return board;
    }
    if kind_of(man) == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.' {
        board[first + m.to % 8] = '.'; // the pawn taken en passant
    }
    board[m.from] = '.';
    board[m.to] = m
        .promotion
        .map_or(man, |kind| man_of(kind, p.white_to_move));
    board
}

/// May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
/// else may stand, and the king may not start, pass or land on an attacked square.
fn may_castle(p: &Position, king: usize, rook: usize) -> bool {
    let first = king - king % 8;
    let (king_to, rook_to) = if rook > king {
        (first + 6, first + 5)
    } else {
        (first + 2, first + 3)
    };
    let king_path = king.min(king_to)..=king.max(king_to);
    let rook_path = rook.min(rook_to)..=rook.max(rook_to);
    for sq in first..first + 8 {
        let on_a_path = king_path.contains(&sq) || rook_path.contains(&sq);
        if on_a_path && p.board[sq] != '.' && sq != king && sq != rook {
            return false;
        }
        if king_path.contains(&sq) && attacked(&p.board, sq, !p.white_to_move) {
            return false;
        }
    }
    true
}

fn is_legal(p: &Position, m: Move) -> bool {
    if is_castling(p, m) && !may_castle(p, m.from, m.to) {
        return false;
    }
    !in_check(&move_men(p, m), p.white_to_move)
}

impl Position {
    /// The squares the man on `from` may move to, before asking whether its king is then in check,
    /// from a1 to h8.
    fn targets(&self, from: usize) -> Vec<usize> {
        let (board, white) = (&self.board, self.white_to_move);
        let (file, rank) = ((from % 8) as i32, (from / 8) as i32);
        let square = |f: i32, r: i32| (8 * r + f) as usize;
        let kind = kind_of(board[from]);
        let mut squares = Vec::new();
        if kind == 'p' {
            let (up, start) = if white { (1, 1) } else { (-1, 6) };
            if at(board, file, rank + up) == '.' {
                squares.push(square(file, rank + up));
                if rank == start && at(board, file, rank + 2 * up) == '.' {
                    squares.push(square(file, rank + 2 * up));
                }
            }
            for f in [file - 1, file + 1] {
                let man = at(board, f, rank + up);
                if is_own(man, !white)
                    || (man == '.' && Some(square(f, rank + up)) == self.en_passant)
                {
                    squares.push(square(f, rank + up));
                }
            }
        } else {
            for (df, dr) in steps(kind) {
                let (mut f, mut r) = (file + df, rank + dr);
                while kind != 'n' && kind != 'k' && at(board, f, r) == '.' {
                    squares.push(square(f, r));
                    f += df;
                    r += dr;
                }
                let man = at(board, f, r);
                if man == '.' || is_own(man, !white) {
                    squares.push(square(f, r));
                }
            }
            if kind == 'k' {
                let own = if white {
                    &self.rooks[..2]
                } else {
                    &self.rooks[2..]
                };
                squares.extend(own.iter().flatten());
            }
        }
        squares.sort_unstable();
        squares
    }

    /// The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
    pub fn legal_moves(&self) -> Vec<Move> {
        let mut moves = Vec::new();
        for from in (0..64).filter(|&sq| is_own(self.board[sq], self.white_to_move)) {
            for to in self.targets(from) {
                let m = Move {
                    from,
                    to,
                    promotion: None,
                };
                if !is_legal(self, m) {
                    continue;
                }
                if kind_of(self.board[from]) == 'p' && !(8..56).contains(&to) {
                    moves.extend("qrbn".chars().map(|kind| Move {
                        promotion: Some(kind),
                        ..m
                    }));
                } else {
                    moves.push(m);
                }
            }
        }
        moves
    }

    /// Can the side to move legally capture onto the en passant square?
    fn can_capture_en_passant(&self, square: usize) -> bool {
        let (file, rank) = ((square % 8) as i32, if self.white_to_move { 4 } else { 3 }); // the rank its pawns capture from
        [file - 1, file + 1].into_iter().any(|f| {
            at(&self.board, f, rank) == man_of('p', self.white_to_move)
                && is_legal(
                    self,
                    Move {
                        from: (8 * rank + f) as usize,
                        to: square,
                        promotion: None,
                    },
                )
        })
    }

    /// The position after a legal move.
    pub fn after_move(&self, m: Move) -> Position {
        let kind = kind_of(self.board[m.from]);
        let capture = self.board[m.to] != '.' && !is_castling(self, m);
        let mut q = Position {
            board: move_men(self, m),
            white_to_move: !self.white_to_move,
            rooks: self.rooks,
            en_passant: None,
            halfmove: if kind == 'p' || capture {
                0
            } else {
                self.halfmove + 1
            },
        };
        // A castling right goes when its king moves, or its rook moves or is taken.
        for (i, rook) in q.rooks.iter_mut().enumerate() {
            let king_moved = kind == 'k' && (i < 2) == self.white_to_move;
            if king_moved || *rook == Some(m.from) || *rook == Some(m.to) {
                *rook = None;
            }
        }
        let passed = (m.from + m.to) / 2;
        if kind == 'p' && m.from.abs_diff(m.to) == 16 && q.can_capture_en_passant(passed) {
            q.en_passant = Some(passed);
        }
        q
    }

    /// The number of lines of `depth` legal moves.
    pub fn perft(&self, depth: u32) -> u64 {
        match depth {
            0 => 1,
            1 => self.legal_moves().len() as u64,
            _ => self
                .legal_moves()
                .into_iter()
                .map(|m| self.after_move(m).perft(depth - 1))
                .sum(),
        }
    }

    /// The position without its halfmove clock: what makes two positions the same.
    fn key(&self) -> Position {
        Position {
            halfmove: 0,
            ..*self
        }
    }
}

// ---- Reading a FEN ----

/// Why a FEN is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces, promo, captures or checks.
pub type Refusal = &'static str;

fn all_in(field: &str, allowed: &str) -> bool {
    field.chars().all(|c| allowed.contains(c))
}

/// A field that must be a number or "-": its value (at most 9999), 0 for "-".
fn number(field: &str) -> Result<u32, Refusal> {
    if field == "-" {
        return Ok(0);
    }
    field.chars().try_fold(0, |n: u32, c| {
        let digit = c.to_digit(10).ok_or("syntax")?;
        Ok((10 * n + digit).min(9999))
    })
}

/// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
/// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
/// stands on another file than the rights before it have given: both colours start alike.
fn read_castling(field: &str, board: &Board) -> [Option<usize>; 4] {
    let mut rooks = [None; 4];
    let mut king_file = None;
    let mut rook_files = [None; 2]; // king side, queen side
    for c in field.chars().filter(|&c| c != '-') {
        let (white, letter) = (is_own(c, true), kind_of(c));
        let first = if white { 0 } else { 56 };
        let row = &board[first..first + 8];
        let rook = man_of('r', white);
        let Some(king) = row.iter().position(|&man| man == man_of('k', white)) else {
            continue;
        };
        let file = match letter {
            'k' => row
                .iter()
                .rposition(|&man| man == rook)
                .filter(|&f| f > king),
            'q' => row
                .iter()
                .position(|&man| man == rook)
                .filter(|&f| f < king),
            _ => "abcdefgh".find(letter).filter(|&f| row[f] == rook),
        };
        let Some(file) = file else { continue };
        let side = if file > king { 0 } else { 1 };
        if king_file.is_some_and(|k| k != king) || rook_files[side].is_some_and(|f| f != file) {
            continue;
        }
        king_file = Some(king);
        rook_files[side] = Some(file);
        rooks[if white { side } else { 2 + side }] = Some(first + file);
    }
    rooks
}

fn count_men(board: &Board, white: bool) -> usize {
    board.iter().filter(|&&man| is_own(man, white)).count()
}

/// Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
/// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
/// captures than the other side has lost men.
fn check_material(board: &Board) -> Result<(), Refusal> {
    for white in [true, false] {
        let count_own = |kind| count(board, man_of(kind, white));
        let pawns = count_own('p');
        let dark = count_on_dark(board, man_of('b', white));
        let light = count_own('b') - dark;
        let start = [
            (count_own('q'), 1),
            (count_own('r'), 2),
            (count_own('n'), 2),
            (dark, 1),
            (light, 1),
        ];
        let extra: usize = start
            .iter()
            .map(|(men, at_start)| men.saturating_sub(*at_start))
            .sum();
        if pawns > 8 {
            return Err("pawns");
        }
        if count_men(board, white) > 16 {
            return Err("pieces");
        }
        if extra > 8 - pawns {
            return Err("promo");
        }
    }
    for white in [true, false] {
        // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
        // the h-file, from the first j starting files, one pawn from each.
        let mut fewest = [0; 9];
        for file in 0..8 {
            for rank in 1..7 {
                if board[8 * rank + file] != man_of('p', white) {
                    continue;
                }
                let mut next = [99; 9];
                for j in 1..=8 {
                    next[j] = next[j - 1].min(fewest[j - 1] + file.abs_diff(j - 1));
                }
                fewest = next;
            }
        }
        if fewest[8] > 16 - count_men(board, !white) {
            return Err("captures");
        }
    }
    Ok(())
}

/// With these men put on the board, is the king of White (white = true) or Black out of check?
fn safe_with(board: &Board, white: bool, puts: &[(usize, char)]) -> bool {
    let mut changed = *board;
    for &(square, man) in puts {
        changed[square] = man;
    }
    !in_check(&changed, white)
}

/// Did the check on the side to move come from a last move? True when some move of the other side,
/// the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
/// advance it records; with quiet, only moves that leave the halfmove clock running.
fn check_explained(p: &Position, en_passant: Option<usize>, quiet: bool) -> bool {
    let (b, white, mover) = (&p.board, p.white_to_move, !p.white_to_move);
    let pawn = man_of('p', mover);
    let back = |sq: usize| if mover { sq - 8 } else { sq + 8 }; // one rank back, for the mover's pawns
    let safe = |puts: &[(usize, char)]| safe_with(b, white, puts);
    if let Some(sq) = en_passant {
        let to = if mover { sq + 8 } else { sq - 8 };
        return safe(&[(back(sq), pawn), (to, '.')]);
    }
    let men = count_men(b, white);
    // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    // passant, and a pawn that promoted: each only if a man or a pawn is missing.
    let taken = if men < 16 && !quiet {
        man_of('n', white)
    } else {
        '.'
    };
    let passant = men < 16 && count(b, man_of('p', white)) < 8;
    let promoted = count(b, pawn) < 8;
    for to in (0..64).filter(|&sq| is_own(b[sq], mover)) {
        let (man, kind) = (b[to], kind_of(b[to]));
        let (file, rank) = ((to % 8) as i32, (to / 8) as i32);
        let height = if mover { rank } else { 7 - rank }; // the rank, counted from the mover's side
        let is_pawn = kind == 'p';
        let promotion = promoted && kind != 'k' && height == 7;
        if !quiet && (if is_pawn { height >= 2 } else { promotion }) {
            // a pawn's advance, or its capture (promoting on the last rank)
            let behind = back(to);
            if b[behind] == '.' && safe(&[(behind, pawn), (to, '.')]) {
                return true;
            }
            if is_pawn
                && height == 3
                && b[behind] == '.'
                && b[back(behind)] == '.'
                && safe(&[(back(behind), pawn), (to, '.')])
            {
                return true;
            }
            for f in [file - 1, file + 1] {
                if at(b, f, (behind / 8) as i32) != '.' {
                    continue;
                }
                let from = behind - behind % 8 + f as usize;
                if taken != '.' && safe(&[(from, pawn), (to, taken)]) {
                    return true;
                }
                if is_pawn
                    && passant
                    && height == 5
                    && b[behind] == '.'
                    && safe(&[(from, pawn), (to, '.'), (behind, man_of('p', white))])
                {
                    return true;
                }
            }
        }
        if is_pawn {
            continue;
        }
        for (df, dr) in steps(kind) {
            // a piece's move
            let (mut f, mut r) = (file + df, rank + dr);
            while at(b, f, r) == '.' {
                if safe(&[((8 * r + f) as usize, man), (to, taken)]) {
                    return true;
                }
                if kind == 'n' || kind == 'k' {
                    break;
                }
                f += df;
                r += dr;
            }
        }
        if kind == 'k' && height == 0 && (file == 2 || file == 6) {
            // castling, from any files
            let king_side = file == 6;
            let rook = if king_side { to - 1 } else { to + 1 };
            let first = to - to % 8;
            let free = |sq: usize| b[sq] == '.' || sq == to || sq == rook;
            if b[rook] != man_of('r', mover) {
                continue;
            }
            for king_from in first + 1..first + 7 {
                let rooks_from = if king_side {
                    king_from + 1..first + 8
                } else {
                    first..king_from
                };
                for rook_from in rooks_from {
                    if free(king_from)
                        && free(rook_from)
                        && safe(&[
                            (to, '.'),
                            (rook, '.'),
                            (king_from, man),
                            (rook_from, b[rook]),
                        ])
                    {
                        return true;
                    }
                }
            }
        }
    }
    false
}

/// Reads a FEN, or says why it is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces, promo,
/// captures or checks (the last five only when strict).
pub fn read_fen(fen: &str, strict: bool) -> Result<Position, Refusal> {
    // the fields; those after the side to move may be missing
    let mut fields: Vec<&str> = fen.split_whitespace().collect();
    if fields.len() < 2 {
        return Err("syntax");
    }
    fields.extend(["-"; 4]);
    let (side, castling, ep) = (fields[1], fields[2], fields[3]);

    // the board
    let mut board = ['.'; 64];
    let rows: Vec<&str> = fields[0].split('/').collect();
    if rows.len() != 8 {
        return Err("syntax");
    }
    for (row, first) in rows.iter().rev().zip((0..64).step_by(8)) {
        let mut file = 0;
        for c in row.chars() {
            if ('1'..='8').contains(&c) {
                file += c as usize - '0' as usize;
            } else if "pnbrqkPNBRQK".contains(c) && file < 8 {
                board[first + file] = c;
                file += 1;
            } else {
                return Err("syntax");
            }
        }
        if file != 8 {
            return Err("syntax");
        }
    }

    // the other fields
    if side != "w" && side != "b" {
        return Err("syntax");
    }
    if castling != "-" && !all_in(castling, "KQkqABCDEFGHabcdefgh") {
        return Err("syntax");
    }
    let ep_square = match ep.as_bytes() {
        b"-" => None,
        &[file @ b'a'..=b'h', rank @ b'1'..=b'8'] => {
            Some((file - b'a') as usize + 8 * (rank - b'1') as usize)
        }
        _ => return Err("syntax"),
    };
    let halfmove = number(fields[4])?;
    number(fields[5])?;
    if count(&board, 'K') != 1 || count(&board, 'k') != 1 {
        return Err("kings");
    }
    if board[..8]
        .iter()
        .chain(&board[56..])
        .any(|&man| kind_of(man) == 'p')
    {
        return Err("pawnrank");
    }
    let white = side == "w";
    let rooks = read_castling(castling, &board);
    let mut p = Position {
        board,
        white_to_move: white,
        rooks,
        en_passant: None,
        halfmove,
    };

    // The en passant square stands only behind a pawn that has just advanced two squares.
    let mut square = ep_square.filter(|&sq| {
        let (rank, start, pawn) = if white {
            (5, sq + 8, sq.wrapping_sub(8))
        } else {
            (2, sq.wrapping_sub(8), sq + 8)
        };
        sq / 8 == rank
            && halfmove == 0
            && board[sq] == '.'
            && board[start] == '.'
            && board[pawn] == man_of('p', !white)
    });

    if in_check(&board, !white) {
        return Err("oppcheck");
    }
    if strict {
        check_material(&board)?;
        if square.is_some() && !check_explained(&p, square, false) {
            square = None;
        }
        if square.is_none()
            && in_check(&board, white)
            && !(halfmove > 0 && check_explained(&p, None, true))
        {
            if !check_explained(&p, None, false) {
                return Err("checks");
            }
            p.halfmove = 0; // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    p.en_passant = square.filter(|&sq| p.can_capture_en_passant(sq));
    Ok(p)
}

// ---- The static tests ----

/// 1. The material test: has the side that would mate too little material to mate at all?
fn material_test(p: &Position, white: bool) -> bool {
    let b = &p.board;
    let mater = |kind| count(b, man_of(kind, !white));
    let own = |kind| count(b, man_of(kind, white));
    if mater('q') + mater('r') > 0 {
        return false;
    }
    let (knights, bishops) = (mater('n'), mater('b'));
    if knights + bishops == 0 {
        return mater('p') == 0; // a king, or a king and pawns
    }
    if mater('p') + own('p') > 0 {
        return false;
    }
    if knights > 0 {
        // one knight: the king must have a bishop, a knight or a rook of its own in its way
        return knights == 1 && bishops == 0 && own('n') + own('b') + own('r') == 0;
    }
    // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    let dark = count_on_dark(b, man_of('b', !white));
    let own_dark = count_on_dark(b, man_of('b', white));
    if dark > 0 && dark < bishops {
        return false;
    }
    own('n') == 0
        && (if dark > 0 {
            own('b') - own_dark
        } else {
            own_dark
        }) == 0
}

/// 2. What the lock detector (lock.rs) reads from this position.
fn pieces_of(p: &Position) -> lock::Pieces {
    let set = |man: char| {
        (0..64)
            .filter(|&sq| p.board[sq] == man)
            .fold(0, |s, sq| s | 1u64 << sq)
    };
    lock::Pieces {
        white_pawns: set('P'),
        black_pawns: set('p'),
        white_king: set('K'),
        black_king: set('k'),
        white_bishops: set('B'),
        black_bishops: set('b'),
        white_knights: set('N'),
        black_knights: set('n'),
        white_rooks: set('R'),
        black_rooks: set('r'),
        white_queens: set('Q'),
        black_queens: set('q'),
        white_to_move: p.white_to_move,
        en_passant: p.en_passant.is_some(),
        white_castles: p.rooks[..2] != [None, None],
        black_castles: p.rooks[2..] != [None, None],
    }
}

/// Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
/// move while an en passant capture stood, and a step out of a pawn's check. While an en passant
/// capture stands they are not asked.
fn tests_change(p: &Position, q: &Position) -> bool {
    let king = p
        .board
        .iter()
        .position(|&man| man == man_of('k', p.white_to_move))
        .unwrap() as i32;
    let ahead = king / 8 + if p.white_to_move { 1 } else { -1 };
    let pawn = man_of('p', !p.white_to_move);
    let pawn_check = [-1, 1]
        .iter()
        .any(|df| at(&p.board, king % 8 + df, ahead) == pawn);
    q.en_passant.is_none() && (q.halfmove == 0 || p.en_passant.is_some() || pawn_check)
}

// ---- The searches ----

/// What a search keeps.
struct Search<'a> {
    white: bool,                  // the side asked about
    budget: u32,                  // the moves it may play
    drawn: &'a HashSet<Position>, // where the repetition rule ends the game
    nodes: u32,                   // the moves played so far
    seen: HashMap<Position, u32>, // the positions met, with their halfmove clocks
}

impl<'a> Search<'a> {
    fn new(white: bool, budget: u32, drawn: &'a HashSet<Position>) -> Search<'a> {
        Search {
            white,
            budget,
            drawn,
            nodes: 0,
            seen: HashMap::new(),
        }
    }

    /// 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every
    ///   line from this position end without a mate, within `depth` plies? If not, why not. changed:
    ///   can the static tests say something new here?
    fn domino(&mut self, p: &Position, depth: u32, changed: bool) -> Result<(), Reason> {
        if self.drawn.contains(&p.key()) || self.seen.insert(p.key(), p.halfmove).is_some() {
            return Ok(());
        }
        if changed && (material_test(p, self.white) || lock::locked(&pieces_of(p), self.white)) {
            return Ok(());
        }
        let moves = p.legal_moves();
        if moves.is_empty() {
            // a mate of the side asked about; if not, a stalemate or a mate of the other side
            return if in_check(&p.board, self.white) {
                Err(Reason::Mate)
            } else {
                Ok(())
            };
        }
        if depth == 0 {
            return Err(Reason::Horizon);
        }
        for m in moves {
            if self.nodes == self.budget {
                return Err(Reason::Budget);
            }
            self.nodes += 1;
            let q = p.after_move(m);
            self.domino(&q, depth - 1, tests_change(p, &q))?;
        }
        Ok(())
    }

    /// 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a
    ///    pawn move starts the clock again; what can follow that move the ladder says. Does every line
    ///    from this position end without a mate, and with every such move leading where no mate can
    ///    follow? clock: the bound (clock.rs), if any; dead: the positions after such moves where none
    ///    can.
    fn outlasts(
        &mut self,
        p: &Position,
        move_rule: u32,
        clock: &mut Option<Clock>,
        dead: &mut HashSet<Position>,
    ) -> Result<(), Reason> {
        let met = self.seen.get(&p.key()).copied().unwrap_or(move_rule);
        if self.drawn.contains(&p.key()) || met <= p.halfmove {
            return Ok(()); // met with as many plies left, or more
        }
        self.seen.insert(p.key(), p.halfmove);
        let left = (move_rule - p.halfmove) as i32;
        if clock
            .as_mut()
            .is_some_and(|clock| !clock.in_time(&p.board, p.white_to_move, left))
        {
            return Ok(());
        }
        let mut after: Vec<Position> = p
            .legal_moves()
            .into_iter()
            .map(|m| p.after_move(m))
            .collect();
        after.sort_by_key(|q| q.halfmove > 0); // the captures and pawn moves first
        for q in after {
            if self.nodes >= self.budget {
                return Err(Reason::Budget);
            }
            self.nodes += 1;
            if q.white_to_move == self.white
                && in_check(&q.board, self.white)
                && q.legal_moves().is_empty()
            {
                return Err(Reason::Mate);
            }
            if q.halfmove > 0 {
                self.outlasts(&q, move_rule, clock, dead)?;
            } else if !dead.contains(&q) {
                let proof = cannot_be_mated(&q, self.white, 0);
                self.nodes += proof.nodes;
                if !proof.proven {
                    return Err(Reason::Horizon);
                }
                dead.insert(q);
            }
        }
        Ok(())
    }
}

/// 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
///    of them a move after any move of the side asked about. Not asked while that side may castle, nor
///    where the game is over.
fn stuck_mater(p: &Position, white: bool) -> bool {
    let rooks = if white { &p.rooks[..2] } else { &p.rooks[2..] };
    p.white_to_move == white
        && rooks == [None, None]
        && "nbrq"
            .chars()
            .all(|kind| !p.board.contains(&man_of(kind, !white)))
        && p.legal_moves()
            .into_iter()
            .all(|m| p.after_move(m).legal_moves().is_empty())
}

/// Can White (white = true) or Black never be mated, whatever legal moves are played? move_rule: the
/// plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
pub fn cannot_be_mated(p: &Position, white: bool, move_rule: u32) -> Proof {
    prove(p, white, move_rule, &HashSet::new(), true)
}

/// The same in a game: drawn are the positions where the repetition rule ends it, and changed says
/// whether the static tests can say something new here.
fn prove(
    p: &Position,
    white: bool,
    move_rule: u32,
    drawn: &HashSet<Position>,
    changed: bool,
) -> Proof {
    let proven = |reason, nodes| Proof {
        proven: true,
        reason,
        nodes,
    };
    if changed && material_test(p, white) {
        return proven(Reason::Material, 0);
    }
    let pieces = pieces_of(p);
    if (changed && lock::locked(&pieces, white)) || lock::stalemated_flagged(&pieces, white) {
        return proven(Reason::Lock, 0);
    }
    let nowhere = HashSet::new();
    let mut first = Search::new(white, DOMINO_NODES, &nowhere);
    let Err(why) = first.domino(p, DOMINO_PLIES, false) else {
        return proven(Reason::Domino, first.nodes);
    };
    let (mut reason, mut nodes) = (why, first.nodes);
    if why != Reason::Mate {
        if stuck_mater(p, white) {
            return proven(Reason::Stuck, nodes);
        }
        let mut deep = Search::new(white, DEEP_NODES, &nowhere);
        let found = deep.domino(p, DEEP_PLIES, false);
        nodes += deep.nodes;
        let Err(why) = found else {
            return proven(Reason::Deep, nodes);
        };
        reason = why;
    } else if nodes == 0 {
        return Proof {
            proven: false,
            reason,
            nodes,
        }; // mated already
    }
    let found = if move_rule > 0 && p.halfmove + RULE_PLIES >= move_rule {
        let mut search = Search::new(white, RULE_NODES, drawn);
        let mut clock = (p.rooks == [None; 4]).then(|| Clock::new(&p.board, white));
        let found = search.outlasts(p, move_rule, &mut clock, &mut HashSet::new());
        nodes += search.nodes.min(RULE_NODES);
        found
    } else if !drawn.is_empty() {
        let budget = if why == Reason::Mate {
            DOMINO_NODES
        } else {
            DEEP_NODES
        };
        let mut search = Search::new(white, budget, drawn);
        let found = search.domino(p, DEEP_PLIES, false);
        nodes += search.nodes;
        found
    } else {
        Err(reason)
    };
    Proof {
        proven: found.is_ok(),
        reason: found.err().unwrap_or(Reason::Rules),
        nodes,
    }
}

// ---- A game ----

/// A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
/// fifty_moves; and at fivefold repetition, or at threefold with threefold.
#[derive(Clone, Debug)]
pub struct Game {
    position: Position,
    fifty_moves: bool,
    threefold: bool,
    result: GameResult,
    ply: u32,
    repetitions: usize,
    white_down_at: Option<u32>,
    black_down_at: Option<u32>,
    history: Vec<Position>, // the positions since the last capture or pawn move
}

impl Game {
    pub fn new(position: Position, fifty_moves: bool, threefold: bool) -> Game {
        let mut game = Game {
            position,
            fifty_moves,
            threefold,
            result: GameResult::Ongoing,
            ply: 0,
            repetitions: 1,
            white_down_at: None,
            black_down_at: None,
            history: vec![position.key()],
        };
        game.judge(true);
        game
    }

    pub fn position(&self) -> &Position {
        &self.position
    }

    /// Ongoing until the game ends.
    pub fn result(&self) -> GameResult {
        self.result
    }

    /// Plies played.
    pub fn ply(&self) -> u32 {
        self.ply
    }

    /// How many times the position has occurred.
    pub fn repetitions(&self) -> usize {
        self.repetitions
    }

    /// The ply at which White was proven unable to mate.
    pub fn white_down_at(&self) -> Option<u32> {
        self.white_down_at
    }

    /// The ply at which Black was proven unable to mate.
    pub fn black_down_at(&self) -> Option<u32> {
        self.black_down_at
    }

    /// Plays a move and brings the result up to date; false when it is not legal or the game is over.
    pub fn play(&mut self, m: Move) -> bool {
        if self.result != GameResult::Ongoing || !self.position.legal_moves().contains(&m) {
            return false;
        }
        let before = self.position;
        self.position = before.after_move(m);
        self.ply += 1;
        // A position before a capture or a pawn move can never come back.
        if self.position.halfmove == 0 {
            self.history.clear();
        }
        let now = self.position.key();
        self.history.push(now);
        self.repetitions = self
            .history
            .iter()
            .filter(|&&earlier| earlier == now)
            .count();
        self.judge(tests_change(&before, &self.position));
        true
    }

    /// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and
    /// last a dead position. Each side not yet proven unable to mate is asked about again, under the
    /// rules of the game. changed: can the static tests say something new?
    fn judge(&mut self, changed: bool) {
        let p = &self.position;
        if p.legal_moves().is_empty() {
            self.result = match (in_check(&p.board, p.white_to_move), p.white_to_move) {
                (false, _) => GameResult::Stalemate,
                (true, true) => GameResult::BlackMates,
                (true, false) => GameResult::WhiteMates,
            };
            return;
        }
        let move_rule = if self.fifty_moves { 100 } else { 150 };
        let repetition = if self.threefold { 3 } else { 5 };
        // the positions before this one, and those that need to occur only once more
        let before = &self.history[..self.history.len() - 1];
        let often = |&q: &Position| {
            before.iter().filter(|&&earlier| earlier == q).count() >= repetition - 1
        };
        let drawn: HashSet<Position> = before.iter().copied().filter(often).collect();
        if self.white_down_at.is_none() && prove(p, false, move_rule, &drawn, changed).proven {
            self.white_down_at = Some(self.ply);
        }
        if self.black_down_at.is_none() && prove(p, true, move_rule, &drawn, changed).proven {
            self.black_down_at = Some(self.ply);
        }
        if p.halfmove >= move_rule {
            self.result = if self.fifty_moves {
                GameResult::FiftyMoves
            } else {
                GameResult::SeventyFiveMoves
            };
        } else if self.repetitions >= repetition {
            self.result = if self.threefold {
                GameResult::Threefold
            } else {
                GameResult::Fivefold
            };
        } else if self.white_down_at.is_some() && self.black_down_at.is_some() {
            self.result = GameResult::DeadPosition;
        }
    }

    /// May the player to move claim a draw (the 50-move rule or threefold repetition)?
    pub fn can_claim(&self) -> bool {
        self.result == GameResult::Ongoing
            && (self.position.halfmove >= 100 || self.repetitions >= 3)
    }

    /// The result if the flag of White (white = true) or Black falls now, or that side resigns.
    pub fn verdict(&self, white: bool, resigns: bool) -> GameResult {
        if self.result != GameResult::Ongoing {
            return self.result;
        }
        let opponent_down_at = if white {
            self.black_down_at
        } else {
            self.white_down_at
        };
        match (opponent_down_at, white, resigns) {
            // the opponent can never mate
            (Some(_), _, false) => GameResult::DrawOnTime,
            (Some(_), _, true) => GameResult::DrawOnResignation,
            (None, true, false) => GameResult::BlackOnTime,
            (None, true, true) => GameResult::BlackByResignation,
            (None, false, false) => GameResult::WhiteOnTime,
            (None, false, true) => GameResult::WhiteByResignation,
        }
    }
}
