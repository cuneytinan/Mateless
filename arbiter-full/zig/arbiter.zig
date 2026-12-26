//! Mateless's arbiter, full version, in its simplest form.
//!
//! Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
//! resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
//! when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
//! answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
//!
//!   1. the material test   the other side has too little material to mate at all;
//!   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
//!                          side runs into a stalemate whatever is played (lock.zig);
//!   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
//!                          played in all, in a stalemate or in a position that a rung above proves.
//!   When the search ends without having met a mate:
//!   4. the stuck mater     whatever the side plays, the other side has no legal move;
//!   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
//!   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
//!                          can come before it does (clock.zig).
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
const std = @import("std");
const Allocator = std.mem.Allocator;
const Clock = @import("clock.zig").Clock;
const lock = @import("lock.zig");

/// The FEN letter of the man on each square, '.' when empty.
pub const Board = [64]u8;

pub const Position = struct {
    board: Board,
    white_to_move: bool,
    /// The rooks that may still castle: White's king side and queen side, then Black's.
    rooks: [4]?usize = .{ null, null, null, null },
    /// The en passant square, only while a legal capture onto it exists.
    en_passant: ?usize = null,
    /// Plies since the last capture or pawn move.
    halfmove: u32 = 0,
};

pub const Move = struct {
    from: usize,
    /// Castling is the king's move onto its own rook.
    to: usize,
    /// 'q', 'r', 'b' or 'n'.
    promotion: ?u8 = null,
};

/// A list of moves; no position has more than 256.
pub const Moves = struct {
    list: [256]Move = undefined,
    len: usize = 0,

    fn add(self: *Moves, m: Move) void {
        self.list[self.len] = m;
        self.len += 1;
    }

    pub fn slice(self: *const Moves) []const Move {
        return self.list[0..self.len];
    }
};

/// What a proof rests on, or why there is none.
pub const Reason = enum {
    // proven: by the material test, the lock detector, the Domino search, the stuck mater, the deep
    // search, the rules
    material,
    lock,
    domino,
    stuck,
    deep,
    rules,
    // not proven: the search met a mate, its last ply, or ran out of nodes
    mate,
    horizon,
    budget,
};

pub const Proof = struct {
    /// The side can never be mated.
    proven: bool,
    reason: Reason,
    /// The moves the searches played.
    nodes: u32,
};

/// How a game stands. @tagName gives a result in words.
pub const Result = enum {
    ongoing,
    @"white checkmates",
    @"black checkmates",
    stalemate,
    @"75-move rule",
    @"fivefold repetition",
    @"dead position",
    @"white wins on time",
    @"black wins on time",
    @"white wins by resignation",
    @"black wins by resignation",
    @"draw on time",
    @"draw on resignation",
    @"50-move rule",
    @"threefold repetition",
};

const domino_plies = 3;
const domino_nodes = 10;
const deep_plies = 9;
const deep_nodes = 5000;
const rule_plies = 40; // the move rule is asked about from so many plies before it on
const rule_nodes = 200_000;

const Step = struct { i32, i32 };
const knight_steps = [_]Step{ .{ 1, 2 }, .{ 2, 1 }, .{ 2, -1 }, .{ 1, -2 }, .{ -1, -2 }, .{ -2, -1 }, .{ -2, 1 }, .{ -1, 2 } };
const rook_steps = [_]Step{ .{ 1, 0 }, .{ 0, 1 }, .{ -1, 0 }, .{ 0, -1 } };
const bishop_steps = [_]Step{ .{ 1, 1 }, .{ -1, 1 }, .{ -1, -1 }, .{ 1, -1 } };
const king_steps = rook_steps ++ bishop_steps;

/// The steps of a piece; a rook, a bishop and a queen repeat theirs.
fn steps(kind: u8) []const Step {
    return switch (kind) {
        'n' => &knight_steps,
        'r' => &rook_steps,
        'b' => &bishop_steps,
        else => &king_steps,
    };
}

// ---- The board ----

fn isOwn(man: u8, white: bool) bool {
    return if (white) std.ascii.isUpper(man) else std.ascii.isLower(man);
}

/// 'N' and 'n' are both 'n'.
fn kindOf(man: u8) u8 {
    return std.ascii.toLower(man);
}

/// White's 'n' is 'N'.
fn manOf(kind: u8, white: bool) u8 {
    return if (white) std.ascii.toUpper(kind) else kind;
}

fn fileOf(sq: usize) i32 {
    return @intCast(sq % 8);
}

fn rankOf(sq: usize) i32 {
    return @intCast(sq / 8);
}

fn squareAt(file: i32, rank: i32) usize {
    return @intCast(8 * rank + file);
}

/// The set of this one square: bit 0 is a1.
fn bit(sq: usize) u64 {
    return @as(u64, 1) << @intCast(sq);
}

/// The man on a file and rank: '.' when the square is empty, ' ' off the board.
fn at(board: *const Board, file: i32, rank: i32) u8 {
    return if (file >= 0 and file < 8 and rank >= 0 and rank < 8) board[squareAt(file, rank)] else ' ';
}

fn squareOf(men: []const u8, man: u8) ?usize {
    for (men, 0..) |m, sq| if (m == man) return sq;
    return null;
}

fn contains(men: []const u8, man: u8) bool {
    return squareOf(men, man) != null;
}

fn count(board: *const Board, man: u8) u32 {
    var n: u32 = 0;
    for (board) |m| n += @intFromBool(m == man);
    return n;
}

/// The men on dark squares only; a1 is dark.
fn countOnDark(board: *const Board, man: u8) u32 {
    var n: u32 = 0;
    for (board, 0..) |m, sq| n += @intFromBool(m == man and (sq % 8 + sq / 8) % 2 == 0);
    return n;
}

/// Does a man of White (by_white = true) or Black attack the square?
fn attacked(board: *const Board, sq: usize, by_white: bool) bool {
    const file = fileOf(sq);
    const rank = rankOf(sq);
    const behind = if (by_white) rank - 1 else rank + 1; // a white pawn attacks from one rank below
    const pawn = manOf('p', by_white);
    if (at(board, file - 1, behind) == pawn or at(board, file + 1, behind) == pawn) return true;
    for (knight_steps) |step| {
        if (at(board, file + step[0], rank + step[1]) == manOf('n', by_white)) return true;
    }
    for (king_steps) |step| {
        var f = file + step[0];
        var r = rank + step[1];
        if (at(board, f, r) == manOf('k', by_white)) return true;
        while (at(board, f, r) == '.') {
            f += step[0];
            r += step[1];
        }
        const man = at(board, f, r);
        const slider: u8 = if (step[0] != 0 and step[1] != 0) 'b' else 'r';
        if (man == manOf('q', by_white) or man == manOf(slider, by_white)) return true;
    }
    return false;
}

fn inCheck(board: *const Board, white: bool) bool {
    return attacked(board, squareOf(board, manOf('k', white)).?, !white);
}

// ---- Moves ----

/// The squares the man on `from` may move to, before asking whether its king is then in check, as a
/// set.
fn targets(p: *const Position, from: usize) u64 {
    const board = &p.board;
    const white = p.white_to_move;
    const file = fileOf(from);
    const rank = rankOf(from);
    const kind = kindOf(board[from]);
    var set: u64 = 0;
    if (kind == 'p') {
        const up: i32 = if (white) 1 else -1;
        const start: i32 = if (white) 1 else 6;
        if (at(board, file, rank + up) == '.') {
            set |= bit(squareAt(file, rank + up));
            if (rank == start and at(board, file, rank + 2 * up) == '.') set |= bit(squareAt(file, rank + 2 * up));
        }
        for ([_]i32{ file - 1, file + 1 }) |f| {
            const man = at(board, f, rank + up);
            if (isOwn(man, !white) or (man == '.' and p.en_passant == squareAt(f, rank + up))) {
                set |= bit(squareAt(f, rank + up));
            }
        }
        return set;
    }
    for (steps(kind)) |step| {
        var f = file + step[0];
        var r = rank + step[1];
        while (kind != 'n' and kind != 'k' and at(board, f, r) == '.') {
            set |= bit(squareAt(f, r));
            f += step[0];
            r += step[1];
        }
        const man = at(board, f, r);
        if (man == '.' or isOwn(man, !white)) set |= bit(squareAt(f, r));
    }
    if (kind == 'k') {
        for (if (white) p.rooks[0..2] else p.rooks[2..4]) |rook| {
            if (rook) |sq| set |= bit(sq);
        }
    }
    return set;
}

fn isCastling(p: *const Position, m: Move) bool {
    return kindOf(p.board[m.from]) == 'k' and isOwn(p.board[m.to], p.white_to_move);
}

/// The board after a move.
fn moveMen(p: *const Position, m: Move) Board {
    var board = p.board;
    const man = board[m.from];
    const first = m.from - m.from % 8;
    if (isCastling(p, m)) {
        const rook = board[m.to];
        const king_side = m.to > m.from;
        board[m.from] = '.';
        board[m.to] = '.';
        board[first + @as(usize, if (king_side) 6 else 2)] = man;
        board[first + @as(usize, if (king_side) 5 else 3)] = rook;
        return board;
    }
    if (kindOf(man) == 'p' and m.from % 8 != m.to % 8 and board[m.to] == '.') {
        board[first + m.to % 8] = '.'; // the pawn taken en passant
    }
    board[m.from] = '.';
    board[m.to] = if (m.promotion) |kind| manOf(kind, p.white_to_move) else man;
    return board;
}

/// May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
/// else may stand, and the king may not start, pass or land on an attacked square.
fn mayCastle(p: *const Position, king: usize, rook: usize) bool {
    const first = king - king % 8;
    const king_to = first + @as(usize, if (rook > king) 6 else 2);
    const rook_to = first + @as(usize, if (rook > king) 5 else 3);
    for (first..first + 8) |sq| {
        const king_path = sq >= @min(king, king_to) and sq <= @max(king, king_to);
        const rook_path = sq >= @min(rook, rook_to) and sq <= @max(rook, rook_to);
        if ((king_path or rook_path) and p.board[sq] != '.' and sq != king and sq != rook) return false;
        if (king_path and attacked(&p.board, sq, !p.white_to_move)) return false;
    }
    return true;
}

fn isLegal(p: *const Position, m: Move) bool {
    if (isCastling(p, m) and !mayCastle(p, m.from, m.to)) return false;
    return !inCheck(&moveMen(p, m), p.white_to_move);
}

/// The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
pub fn legalMoves(p: *const Position) Moves {
    var moves: Moves = .{};
    for (p.board, 0..) |man, from| {
        if (!isOwn(man, p.white_to_move)) continue;
        const set = targets(p, from);
        for (0..64) |to| {
            if (set & bit(to) == 0 or !isLegal(p, .{ .from = from, .to = to })) continue;
            if (kindOf(man) == 'p' and (to < 8 or to >= 56)) {
                for ("qrbn") |kind| moves.add(.{ .from = from, .to = to, .promotion = kind });
            } else {
                moves.add(.{ .from = from, .to = to });
            }
        }
    }
    return moves;
}

/// Can the side to move legally capture onto the en passant square?
fn canCaptureEnPassant(p: *const Position, square: usize) bool {
    const file = fileOf(square);
    const rank: i32 = if (p.white_to_move) 4 else 3; // the rank its pawns capture from
    for ([_]i32{ file - 1, file + 1 }) |f| {
        if (at(&p.board, f, rank) == manOf('p', p.white_to_move) and
            isLegal(p, .{ .from = squareAt(f, rank), .to = square })) return true;
    }
    return false;
}

/// The position after a legal move.
pub fn afterMove(p: *const Position, m: Move) Position {
    const kind = kindOf(p.board[m.from]);
    const capture = p.board[m.to] != '.' and !isCastling(p, m);
    var q: Position = .{
        .board = moveMen(p, m),
        .white_to_move = !p.white_to_move,
        .rooks = p.rooks,
        .halfmove = if (kind == 'p' or capture) 0 else p.halfmove + 1,
    };
    // A castling right goes when its king moves, or its rook moves or is taken.
    for (&q.rooks, 0..) |*rook, i| {
        const king_moved = kind == 'k' and (i < 2) == p.white_to_move;
        if (king_moved or rook.* == m.from or rook.* == m.to) rook.* = null;
    }
    const passed = (m.from + m.to) / 2;
    const two_squares = kind == 'p' and @max(m.from, m.to) - @min(m.from, m.to) == 16;
    if (two_squares and canCaptureEnPassant(&q, passed)) q.en_passant = passed;
    return q;
}

/// The number of lines of `depth` legal moves.
pub fn perft(p: *const Position, depth: u32) u64 {
    if (depth == 0) return 1;
    const moves = legalMoves(p);
    if (depth == 1) return moves.len;
    var total: u64 = 0;
    for (moves.slice()) |m| total += perft(&afterMove(p, m), depth - 1);
    return total;
}

// ---- Reading a FEN ----

/// Why a FEN is refused; the last five only when strict.
pub const Refusal = error{ Syntax, Kings, PawnRank, OppCheck, Pawns, Pieces, Promo, Captures, Checks };

fn allIn(field: []const u8, allowed: []const u8) bool {
    for (field) |c| if (!contains(allowed, c)) return false;
    return true;
}

/// A field that must be a number or "-": its value (at most 9999), 0 for "-".
fn number(field: []const u8) Refusal!u32 {
    if (std.mem.eql(u8, field, "-")) return 0;
    var n: u32 = 0;
    for (field) |c| {
        if (!std.ascii.isDigit(c)) return error.Syntax;
        n = @min(10 * n + (c - '0'), 9999);
    }
    return n;
}

/// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
/// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
/// stands on another file than the rights before it have given: both colours start alike.
fn readCastling(field: []const u8, board: *const Board) [4]?usize {
    var rooks: [4]?usize = .{ null, null, null, null };
    var king_file: ?usize = null;
    var rook_files: [2]?usize = .{ null, null }; // king side, queen side
    if (std.mem.eql(u8, field, "-")) return rooks;
    for (field) |c| {
        const white = isOwn(c, true);
        const letter = kindOf(c);
        const row = if (white) board[0..8] else board[56..64];
        const king = squareOf(row, manOf('k', white)) orelse continue;
        var found: ?usize = null;
        for (row, 0..) |man, f| {
            if (man != manOf('r', white)) continue;
            if (letter == 'k' and f > king) found = f; // the last one
            if (letter == 'q' and f < king and found == null) found = f; // the first one
            if (letter == 'a' + f) found = f;
        }
        const file = found orelse continue;
        const side: usize = if (file > king) 0 else 1;
        if (king_file != null and king_file != king) continue;
        if (rook_files[side] != null and rook_files[side] != file) continue;
        king_file = king;
        rook_files[side] = file;
        rooks[if (white) side else 2 + side] = if (white) file else 56 + file;
    }
    return rooks;
}

fn countMen(board: *const Board, white: bool) u32 {
    var n: u32 = 0;
    for (board) |man| n += @intFromBool(isOwn(man, white));
    return n;
}

/// Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
/// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
/// captures than the other side has lost men.
fn checkMaterial(board: *const Board) Refusal!void {
    for ([_]bool{ true, false }) |white| {
        const pawns = count(board, manOf('p', white));
        const dark = countOnDark(board, manOf('b', white));
        const light = count(board, manOf('b', white)) - dark;
        var extra: u32 = 0;
        extra += count(board, manOf('q', white)) -| 1; // -| stops at 0
        extra += count(board, manOf('r', white)) -| 2;
        extra += count(board, manOf('n', white)) -| 2;
        extra += dark -| 1;
        extra += light -| 1;
        if (pawns > 8) return error.Pawns;
        if (countMen(board, white) > 16) return error.Pieces;
        if (extra > 8 - pawns) return error.Promo;
    }
    for ([_]bool{ true, false }) |white| {
        // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
        // the h-file, from the first j starting files, one pawn from each.
        var fewest: [9]usize = @splat(0);
        for (0..8) |file| for (1..7) |rank| {
            if (board[8 * rank + file] != manOf('p', white)) continue;
            var next: [9]usize = @splat(99);
            for (1..9) |j| {
                const changes = @max(file, j - 1) - @min(file, j - 1);
                next[j] = @min(next[j - 1], fewest[j - 1] + changes);
            }
            fewest = next;
        };
        if (fewest[8] > 16 - countMen(board, !white)) return error.Captures;
    }
}

/// A man put on a square.
const Put = struct { usize, u8 };

/// With these men put on the board, is the king of White (white = true) or Black out of check?
fn safeWith(board: *const Board, white: bool, puts: []const Put) bool {
    var changed = board.*;
    for (puts) |put| changed[put[0]] = put[1];
    return !inCheck(&changed, white);
}

/// Did the check on the side to move come from a last move? True when some move of the other side,
/// the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
/// advance it records; with quiet, only moves that leave the halfmove clock running.
fn checkExplained(p: *const Position, en_passant: ?usize, quiet: bool) bool {
    const b = &p.board;
    const white = p.white_to_move;
    const mover = !white;
    const pawn = manOf('p', mover);
    if (en_passant) |sq| {
        const from = if (mover) sq - 8 else sq + 8;
        const to = if (mover) sq + 8 else sq - 8;
        return safeWith(b, white, &.{ .{ from, pawn }, .{ to, '.' } });
    }
    const men = countMen(b, white);
    // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    // passant, and a pawn that promoted: each only if a man or a pawn is missing.
    const taken: u8 = if (men < 16 and !quiet) manOf('n', white) else '.';
    const passant = men < 16 and count(b, manOf('p', white)) < 8;
    const promoted = count(b, pawn) < 8;
    for (b, 0..) |man, to| {
        if (!isOwn(man, mover)) continue;
        const kind = kindOf(man);
        const file = fileOf(to);
        const rank = rankOf(to);
        const height = if (mover) rank else 7 - rank; // the rank, counted from the mover's side
        const promotion = promoted and kind != 'k' and height == 7;
        if (!quiet and (if (kind == 'p') height >= 2 else promotion)) {
            // a pawn's advance, or its capture (promoting on the last rank)
            const behind = if (mover) to - 8 else to + 8;
            if (b[behind] == '.' and safeWith(b, white, &.{ .{ behind, pawn }, .{ to, '.' } })) return true;
            if (kind == 'p' and height == 3 and b[behind] == '.') {
                const start = if (mover) behind - 8 else behind + 8;
                if (b[start] == '.' and safeWith(b, white, &.{ .{ start, pawn }, .{ to, '.' } })) return true;
            }
            for ([_]i32{ file - 1, file + 1 }) |f| {
                if (at(b, f, rankOf(behind)) != '.') continue;
                const from = squareAt(f, rankOf(behind));
                if (taken != '.' and safeWith(b, white, &.{ .{ from, pawn }, .{ to, taken } })) return true;
                if (kind == 'p' and passant and height == 5 and b[behind] == '.' and
                    safeWith(b, white, &.{ .{ from, pawn }, .{ to, '.' }, .{ behind, manOf('p', white) } })) return true;
            }
        }
        if (kind == 'p') continue;
        for (steps(kind)) |step| { // a piece's move
            var f = file + step[0];
            var r = rank + step[1];
            while (at(b, f, r) == '.') {
                if (safeWith(b, white, &.{ .{ squareAt(f, r), man }, .{ to, taken } })) return true;
                if (kind == 'n' or kind == 'k') break;
                f += step[0];
                r += step[1];
            }
        }
        if (kind == 'k' and height == 0 and (file == 2 or file == 6)) { // castling, from any files
            const rook = if (file == 6) to - 1 else to + 1;
            const first = to - to % 8;
            if (b[rook] != manOf('r', mover)) continue;
            for (first + 1..first + 7) |king_from| for (first..first + 8) |rook_from| {
                if (king_from == rook_from or (rook_from > king_from) != (file == 6)) continue;
                if (b[king_from] != '.' and king_from != to and king_from != rook) continue;
                if (b[rook_from] != '.' and rook_from != to and rook_from != rook) continue;
                if (safeWith(b, white, &.{ .{ to, '.' }, .{ rook, '.' }, .{ king_from, man }, .{ rook_from, b[rook] } })) return true;
            };
        }
    }
    return false;
}

/// Reads a FEN, or says why it is refused.
pub fn readFen(fen: []const u8, strict: bool) Refusal!Position {
    // the fields; those after the side to move may be missing
    var fields: [6][]const u8 = .{ "", "", "-", "-", "-", "-" };
    var words = std.mem.tokenizeAny(u8, fen, &std.ascii.whitespace);
    var given: usize = 0;
    while (given < 6) : (given += 1) fields[given] = words.next() orelse break;
    if (given < 2) return error.Syntax;
    const placement, const side, const castling, const ep, const clock, const full_moves = fields;

    // the board
    var board: Board = @splat('.');
    var rank: usize = 7;
    var file: usize = 0;
    for (placement) |c| {
        if (c == '/') {
            if (file != 8 or rank == 0) return error.Syntax;
            rank -= 1;
            file = 0;
        } else if (c >= '1' and c <= '8') {
            file += c - '0';
        } else {
            if (!contains("pnbrqkPNBRQK", c) or file > 7) return error.Syntax;
            board[8 * rank + file] = c;
            file += 1;
        }
    }
    if (file != 8 or rank != 0) return error.Syntax;

    // the other fields
    const white = std.mem.eql(u8, side, "w");
    if (!white and !std.mem.eql(u8, side, "b")) return error.Syntax;
    if (!std.mem.eql(u8, castling, "-") and !allIn(castling, "KQkqABCDEFGHabcdefgh")) return error.Syntax;
    var square: ?usize = null;
    if (!std.mem.eql(u8, ep, "-")) {
        if (ep.len != 2 or !contains("abcdefgh", ep[0]) or !contains("12345678", ep[1])) return error.Syntax;
        square = @as(usize, 8) * (ep[1] - '1') + (ep[0] - 'a');
    }
    const halfmove = try number(clock);
    _ = try number(full_moves);
    if (count(&board, 'K') != 1 or count(&board, 'k') != 1) return error.Kings;
    for (0..8) |f| if (kindOf(board[f]) == 'p' or kindOf(board[56 + f]) == 'p') return error.PawnRank;
    var p: Position = .{
        .board = board,
        .white_to_move = white,
        .rooks = readCastling(castling, &board),
        .halfmove = halfmove,
    };

    // The en passant square stands only behind a pawn that has just advanced two squares.
    if (square) |sq| {
        const ranks = sq / 8 == @as(usize, if (white) 5 else 2) and halfmove == 0;
        if (!ranks or board[sq] != '.' or board[if (white) sq + 8 else sq - 8] != '.' or
            board[if (white) sq - 8 else sq + 8] != manOf('p', !white)) square = null;
    }

    if (inCheck(&board, !white)) return error.OppCheck;
    if (strict) {
        try checkMaterial(&board);
        if (square != null and !checkExplained(&p, square, false)) square = null;
        if (square == null and inCheck(&board, white) and !(halfmove > 0 and checkExplained(&p, null, true))) {
            if (!checkExplained(&p, null, false)) return error.Checks;
            p.halfmove = 0; // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if (square) |sq| {
        if (canCaptureEnPassant(&p, sq)) p.en_passant = sq;
    }
    return p;
}

// ---- The static tests ----

/// 1. The material test: has the side that would mate too little material to mate at all?
fn materialTest(p: *const Position, white: bool) bool {
    const b = &p.board;
    const mater = !white;
    if (count(b, manOf('q', mater)) + count(b, manOf('r', mater)) > 0) return false;
    const knights = count(b, manOf('n', mater));
    const bishops = count(b, manOf('b', mater));
    if (knights + bishops == 0) return count(b, manOf('p', mater)) == 0; // a king, or a king and pawns
    if (count(b, 'P') + count(b, 'p') > 0) return false;
    const own_knights = count(b, manOf('n', white));
    const own_bishops = count(b, manOf('b', white));
    if (knights > 0) // one knight: the king must have a bishop, a knight or a rook of its own in its way
        return knights == 1 and bishops == 0 and own_knights + own_bishops + count(b, manOf('r', white)) == 0;
    // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    const dark = countOnDark(b, manOf('b', mater));
    const own_dark = countOnDark(b, manOf('b', white));
    if (dark > 0 and dark < bishops) return false;
    return own_knights == 0 and (if (dark > 0) own_bishops - own_dark else own_dark) == 0;
}

/// The squares of a man, as a set.
fn setOf(board: *const Board, man: u8) u64 {
    var set: u64 = 0;
    for (board, 0..) |m, sq| if (m == man) {
        set |= bit(sq);
    };
    return set;
}

/// 2. What the lock detector (lock.zig) reads from this position.
fn piecesOf(p: *const Position) lock.Pieces {
    const b = &p.board;
    return .{
        .white_pawns = setOf(b, 'P'),
        .black_pawns = setOf(b, 'p'),
        .white_king = setOf(b, 'K'),
        .black_king = setOf(b, 'k'),
        .white_bishops = setOf(b, 'B'),
        .black_bishops = setOf(b, 'b'),
        .white_knights = setOf(b, 'N'),
        .black_knights = setOf(b, 'n'),
        .white_rooks = setOf(b, 'R'),
        .black_rooks = setOf(b, 'r'),
        .white_queens = setOf(b, 'Q'),
        .black_queens = setOf(b, 'q'),
        .white_to_move = p.white_to_move,
        .en_passant = p.en_passant != null,
        .white_castles = p.rooks[0] != null or p.rooks[1] != null,
        .black_castles = p.rooks[2] != null or p.rooks[3] != null,
    };
}

/// Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a move
/// while an en passant capture stood, and a step out of a pawn's check. While an en passant capture
/// stands they are not asked.
fn testsChange(p: *const Position, q: *const Position) bool {
    if (q.en_passant != null) return false;
    const king = squareOf(&p.board, manOf('k', p.white_to_move)).?;
    const ahead = if (p.white_to_move) rankOf(king) + 1 else rankOf(king) - 1;
    const pawn = manOf('p', !p.white_to_move);
    const pawn_check = at(&p.board, fileOf(king) - 1, ahead) == pawn or at(&p.board, fileOf(king) + 1, ahead) == pawn;
    return q.halfmove == 0 or p.en_passant != null or pawn_check;
}

// ---- The searches ----

/// The position without its halfmove clock: what makes two positions the same.
fn keyOf(p: *const Position) Position {
    var key = p.*;
    key.halfmove = 0;
    return key;
}

/// A set of positions, without their halfmove clocks.
const Positions = std.AutoHashMapUnmanaged(Position, void);

const Search = struct {
    /// Holds what the search remembers.
    arena: Allocator,
    /// The side asked about.
    white: bool,
    /// The moves it may play.
    budget: u32,
    /// Where the repetition rule ends the game.
    drawn: *const Positions,
    /// The moves played so far.
    nodes: u32 = 0,
    /// Why it fails, once it does.
    reason: Reason = .budget,
    /// The positions met, with their halfmove clocks.
    seen: std.AutoHashMapUnmanaged(Position, u32) = .empty,

    fn fails(self: *Search, reason: Reason) bool {
        self.reason = reason;
        return false;
    }

    /// 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
    /// from this position end without a mate, within `depth` plies? changed: can the static tests say
    /// something new here?
    fn domino(self: *Search, p: *const Position, depth: u32, changed: bool) Allocator.Error!bool {
        const key = keyOf(p);
        if (self.drawn.contains(key) or try self.seen.fetchPut(self.arena, key, p.halfmove) != null) return true;
        if (changed and (materialTest(p, self.white) or lock.locked(piecesOf(p), self.white))) return true;
        const moves = legalMoves(p);
        if (moves.len == 0) { // a mate of the side asked about; if not, a stalemate or a mate of the other side
            return !inCheck(&p.board, self.white) or self.fails(.mate);
        }
        if (depth == 0) return self.fails(.horizon);
        for (moves.slice()) |m| {
            if (self.nodes == self.budget) return self.fails(.budget);
            self.nodes += 1;
            const q = afterMove(p, m);
            if (!try self.domino(&q, depth - 1, testsChange(p, &q))) return false;
        }
        return true;
    }

    /// 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
    /// move starts the clock again; what can follow that move the ladder says. Does every line from this
    /// position end without a mate, and with every such move leading where no mate can follow? clock: the
    /// bound (clock.zig), or null; dead: the positions after such moves where none can.
    fn outlasts(self: *Search, p: *const Position, move_rule: u32, clock: ?*Clock, dead: *Positions) Allocator.Error!bool {
        const key = keyOf(p);
        const met = self.seen.get(key) orelse move_rule;
        if (self.drawn.contains(key) or met <= p.halfmove) return true; // met with as many plies left, or more
        try self.seen.put(self.arena, key, p.halfmove);
        const left: i32 = @intCast(move_rule - p.halfmove);
        if (clock) |c| if (!try c.inTime(&p.board, p.white_to_move, left)) return true;
        const moves = legalMoves(p);
        for ([_]bool{ false, true }) |quiet| for (moves.slice()) |m| { // the captures and pawn moves first
            const q = afterMove(p, m);
            if ((q.halfmove > 0) != quiet) continue;
            if (self.nodes >= self.budget) return self.fails(.budget);
            self.nodes += 1;
            if (q.white_to_move == self.white and inCheck(&q.board, self.white) and legalMoves(&q).len == 0) return self.fails(.mate);
            if (quiet) {
                if (!try self.outlasts(&q, move_rule, clock, dead)) return false;
            } else if (!dead.contains(q)) {
                const proof = try cannotBeMated(self.arena, &q, self.white, 0);
                self.nodes += proof.nodes;
                if (!proof.proven) return self.fails(.horizon);
                try dead.put(self.arena, q, {});
            }
        };
        return true;
    }
};

/// 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none of
/// them a move after any move of the side asked about. Not asked while that side may castle, nor where
/// the game is over.
fn stuckMater(p: *const Position, white: bool) bool {
    const rooks: []const ?usize = if (white) p.rooks[0..2] else p.rooks[2..4];
    if (p.white_to_move != white or rooks[0] != null or rooks[1] != null) return false;
    for ("nbrq") |kind| if (contains(&p.board, manOf(kind, !white))) return false;
    const moves = legalMoves(p);
    return for (moves.slice()) |m| {
        if (legalMoves(&afterMove(p, m)).len > 0) break false;
    } else true;
}

/// Can White (white = true) or Black never be mated, whatever legal moves are played? move_rule: the
/// plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
/// The searches remember positions, in memory from gpa, which is freed before the answer.
pub fn cannotBeMated(gpa: Allocator, p: *const Position, white: bool, move_rule: u32) Allocator.Error!Proof {
    return prove(gpa, p, white, move_rule, &.empty, true);
}

/// The same in a game: drawn are the positions where the repetition rule ends it, and changed says
/// whether the static tests can say something new here.
fn prove(gpa: Allocator, p: *const Position, white: bool, move_rule: u32, drawn: *const Positions, changed: bool) Allocator.Error!Proof {
    if (changed and materialTest(p, white)) return .{ .proven = true, .reason = .material, .nodes = 0 };
    const pieces = piecesOf(p);
    if ((changed and lock.locked(pieces, white)) or lock.stalematedFlagged(pieces, white)) {
        return .{ .proven = true, .reason = .lock, .nodes = 0 };
    }
    var memory: std.heap.ArenaAllocator = .init(gpa);
    defer memory.deinit();
    const arena = memory.allocator();
    var first: Search = .{ .arena = arena, .white = white, .budget = domino_nodes, .drawn = &.empty };
    if (try first.domino(p, domino_plies, false)) return .{ .proven = true, .reason = .domino, .nodes = first.nodes };
    var reason = first.reason;
    var nodes = first.nodes;
    if (reason != .mate) {
        if (stuckMater(p, white)) return .{ .proven = true, .reason = .stuck, .nodes = nodes };
        var deep: Search = .{ .arena = arena, .white = white, .budget = deep_nodes, .drawn = &.empty };
        const proven = try deep.domino(p, deep_plies, false);
        nodes += deep.nodes;
        if (proven) return .{ .proven = true, .reason = .deep, .nodes = nodes };
        reason = deep.reason;
    } else if (nodes == 0) return .{ .proven = false, .reason = .mate, .nodes = 0 }; // mated already
    if (move_rule > 0 and p.halfmove + rule_plies >= move_rule) {
        var search: Search = .{ .arena = arena, .white = white, .budget = rule_nodes, .drawn = drawn };
        var clock: Clock = .init(arena, &p.board, white);
        var dead: Positions = .empty;
        const castling = for (p.rooks) |rook| {
            if (rook != null) break true;
        } else false;
        const proven = try search.outlasts(p, move_rule, if (castling) null else &clock, &dead);
        return .{ .proven = proven, .reason = if (proven) .rules else search.reason, .nodes = nodes + @min(search.nodes, rule_nodes) };
    }
    if (drawn.count() > 0) {
        const budget: u32 = if (first.reason == .mate) domino_nodes else deep_nodes;
        var search: Search = .{ .arena = arena, .white = white, .budget = budget, .drawn = drawn };
        const proven = try search.domino(p, deep_plies, false);
        return .{ .proven = proven, .reason = if (proven) .rules else search.reason, .nodes = nodes + search.nodes };
    }
    return .{ .proven = false, .reason = reason, .nodes = nodes };
}

// ---- A game ----

/// A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
/// fifty_moves; and at fivefold repetition, or at threefold with threefold. The searches use memory from
/// gpa for a while; the game keeps none, so there is nothing to free.
pub const Game = struct {
    gpa: Allocator,
    position: Position,
    fifty_moves: bool,
    threefold: bool,
    /// Ongoing until the game ends.
    result: Result = .ongoing,
    /// Plies played.
    ply: u32 = 0,
    /// How many times the position has occurred.
    repetitions: u32 = 1,
    /// The ply at which each side was proven unable to mate.
    white_down_at: ?u32 = null,
    black_down_at: ?u32 = null,
    /// The positions since the last capture or pawn move.
    history: [151]Position = undefined,
    length: usize = 1,

    pub fn init(gpa: Allocator, position: Position, fifty_moves: bool, threefold: bool) Allocator.Error!Game {
        var g: Game = .{ .gpa = gpa, .position = position, .fifty_moves = fifty_moves, .threefold = threefold };
        g.history[0] = keyOf(&position);
        try g.judge(true);
        return g;
    }

    /// Plays a move and brings the result up to date; false when it is not legal or the game is over.
    pub fn play(g: *Game, move: Move) Allocator.Error!bool {
        if (g.result != .ongoing) return false;
        const moves = legalMoves(&g.position);
        for (moves.slice()) |m| {
            if (std.meta.eql(m, move)) break;
        } else return false;
        const before = g.position;
        g.position = afterMove(&before, move);
        g.ply += 1;
        // A position before a capture or a pawn move can never come back.
        if (g.position.halfmove == 0) g.length = 0;
        g.history[g.length] = keyOf(&g.position);
        g.length += 1;
        g.repetitions = occurs(g.history[0..g.length], keyOf(&g.position));
        try g.judge(testsChange(&before, &g.position));
        return true;
    }

    fn occurs(positions: []const Position, key: Position) u32 {
        var n: u32 = 0;
        for (positions) |earlier| n += @intFromBool(std.meta.eql(earlier, key));
        return n;
    }

    /// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
    /// a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
    /// the game. changed: can the static tests say something new?
    fn judge(g: *Game, changed: bool) Allocator.Error!void {
        const p = &g.position;
        if (legalMoves(p).len == 0) {
            if (!inCheck(&p.board, p.white_to_move)) {
                g.result = .stalemate;
            } else {
                g.result = if (p.white_to_move) .@"black checkmates" else .@"white checkmates";
            }
            return;
        }
        const move_rule: u32 = if (g.fifty_moves) 100 else 150;
        const repetition: u32 = if (g.threefold) 3 else 5;
        var drawn: Positions = .empty; // the positions before this one that need to occur only once more
        defer drawn.deinit(g.gpa);
        const before = g.history[0 .. g.length - 1];
        for (before) |key| if (occurs(before, key) >= repetition - 1) try drawn.put(g.gpa, key, {});
        if (g.white_down_at == null and (try prove(g.gpa, p, false, move_rule, &drawn, changed)).proven) g.white_down_at = g.ply;
        if (g.black_down_at == null and (try prove(g.gpa, p, true, move_rule, &drawn, changed)).proven) g.black_down_at = g.ply;
        if (p.halfmove >= move_rule) {
            g.result = if (g.fifty_moves) .@"50-move rule" else .@"75-move rule";
        } else if (g.repetitions >= repetition) {
            g.result = if (g.threefold) .@"threefold repetition" else .@"fivefold repetition";
        } else if (g.white_down_at != null and g.black_down_at != null) {
            g.result = .@"dead position";
        }
    }

    /// May the player to move claim a draw (the 50-move rule or threefold repetition)?
    pub fn canClaim(g: *const Game) bool {
        return g.result == .ongoing and (g.position.halfmove >= 100 or g.repetitions >= 3);
    }

    /// The result if the flag of White (white = true) or Black falls now, or that side resigns.
    pub fn verdict(g: *const Game, white: bool, resigns: bool) Result {
        if (g.result != .ongoing) return g.result;
        const draw = (if (white) g.black_down_at else g.white_down_at) != null; // the opponent can never mate
        if (draw) return if (resigns) .@"draw on resignation" else .@"draw on time";
        if (white) return if (resigns) .@"black wins by resignation" else .@"black wins on time";
        return if (resigns) .@"white wins by resignation" else .@"white wins on time";
    }
};
