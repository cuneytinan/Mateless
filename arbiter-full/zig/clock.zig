//! Mateless's clock bound, in its simplest form.
//!
//! Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
//! Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
//! how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
//! first, and the search (arbiter.zig) need not look at that position's moves.
//!
//! The answer is a lower bound: it never says "too late" of something that can come in time. Every
//! man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
//!
//!   a mate       on some square the king can walk to, one man checks it and the men of the other side
//!                together cover every flight the pawns leave open, or a man of its own stands
//!                there. Each of them walks to the square it covers its share from.
//!   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
//!   a pawn move  at once, or once the man in front of the pawn has stepped aside.
//!
//! The two sides move in turns and either may wait, so the plies follow from the moves each side
//! needs.
//!
//! Squares: a1 = 0, b1 = 1, ..., h8 = 63.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// The FEN letter of the man on each square, '.' when empty.
const Board = [64]u8;
/// A man and its square.
const Man = struct { letter: u8, square: usize };
/// A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the
/// net).
const Help = struct { moves: i32, covers: u32 };
/// A net round a king on a square, asked about for one man.
const Question = struct { man: Man, king: usize };

/// The moves to a square a man never reaches.
const far = 99;
/// With more men than this, the cover of a net is counted roughly.
const exact_men = 4;

const Step = struct { i32, i32 };
const knight_steps = [_]Step{ .{ 1, 2 }, .{ 2, 1 }, .{ 2, -1 }, .{ 1, -2 }, .{ -1, -2 }, .{ -2, -1 }, .{ -2, 1 }, .{ -1, 2 } };
const rook_steps = [_]Step{ .{ 1, 0 }, .{ 0, 1 }, .{ -1, 0 }, .{ 0, -1 } };
const bishop_steps = [_]Step{ .{ 1, 1 }, .{ -1, 1 }, .{ -1, -1 }, .{ 1, -1 } };
const king_steps = rook_steps ++ bishop_steps;

fn steps(kind: u8) []const Step {
    return switch (kind) {
        'n' => &knight_steps,
        'r' => &rook_steps,
        'b' => &bishop_steps,
        else => &king_steps,
    };
}

fn isWhite(man: u8) bool {
    return std.ascii.isUpper(man);
}

fn isOwn(man: u8, white: bool) bool {
    return if (white) std.ascii.isUpper(man) else std.ascii.isLower(man);
}

fn kindOf(man: u8) u8 {
    return std.ascii.toLower(man);
}

fn bit(sq: usize) u64 {
    return @as(u64, 1) << @intCast(sq);
}

fn has(set: u64, sq: usize) bool {
    return set & bit(sq) != 0;
}

/// The square a step away, if it is on the board.
fn stepFrom(sq: usize, step: Step) ?usize {
    const file = @as(i32, @intCast(sq % 8)) + step[0];
    const rank = @as(i32, @intCast(sq / 8)) + step[1];
    return if (file >= 0 and file < 8 and rank >= 0 and rank < 8) @intCast(8 * rank + file) else null;
}

/// The plies until one side has made `moves` moves, the last of them ending the line, and the other side
/// `others` before it; first: the side that ends the line is to move.
fn line(moves: i32, others: i32, first: bool) i32 {
    return if (first) 2 * @max(moves, others + 1) - 1 else 2 * @max(moves, others);
}

/// The bound for one side, on boards with these pawns and these men.
pub const Clock = struct {
    /// Holds what is worked out once, when asked; an arena, freed by its owner.
    arena: Allocator,
    /// The side asked about.
    white: bool,
    /// The board with nothing but its pawns.
    pawns: Board,
    /// The squares each side's pawns attack: Black's, then White's.
    guarded_by: [2]u64 = .{ 0, 0 },
    /// Whether the capture of a man, by its letter, may leave a mate possible.
    counts: [128]bool = @splat(false),
    distances: std.AutoHashMapUnmanaged(Man, *const [64]i32) = .empty,
    helps: std.AutoHashMapUnmanaged(Question, []const Help) = .empty,

    /// The bound for the side asked about, White (white = true) or Black.
    pub fn init(arena: Allocator, board: *const Board, white: bool) Clock {
        var c: Clock = .{ .arena = arena, .white = white, .pawns = board.* };
        for (&c.pawns, 0..) |*man, sq| {
            if (kindOf(man.*) != 'p') {
                man.* = '.';
                continue;
            }
            const up: i32 = if (isWhite(man.*)) 1 else -1;
            for ([_]i32{ -1, 1 }) |df| if (stepFrom(sq, .{ df, up })) |to| {
                c.guarded_by[@intFromBool(isWhite(man.*))] |= bit(to);
            };
        }
        for ("PNBRQpnbrq") |man| c.counts[man] = std.mem.indexOfScalar(u8, board, man) != null and c.leavesAMate(board, man);
        return c;
    }

    /// A capture does not count when it leaves the other side a bare king, or one knight or bishop against
    /// a bare king.
    fn leavesAMate(c: *const Clock, board: *const Board, taken: u8) bool {
        var own: i32 = 0; // the men left, kings apart
        var other: i32 = 0;
        var light: i32 = 0; // the knights and bishops of the other side
        for (board) |man| {
            if (man == '.' or kindOf(man) == 'k') continue;
            if (isOwn(man, c.white)) {
                own += 1;
            } else {
                other += 1;
                light += @intFromBool(kindOf(man) == 'n' or kindOf(man) == 'b');
            }
        }
        if (isOwn(taken, c.white)) {
            own -= 1;
        } else {
            other -= 1;
            light -= @intFromBool(kindOf(taken) == 'n' or kindOf(taken) == 'b');
        }
        return other > 1 or (other == 1 and !(light == 1 and own == 0));
    }

    fn guarded(c: *const Clock, by_white: bool) u64 {
        return c.guarded_by[@intFromBool(by_white)];
    }

    /// The squares a man attacks: up to the first pawn, which it attacks too.
    fn attacks(c: *const Clock, man: u8, from: usize) u64 {
        const kind = kindOf(man);
        var set: u64 = 0;
        for (steps(kind)) |step| {
            var sq = from;
            while (stepFrom(sq, step)) |to| : (sq = to) {
                set |= bit(to);
                if (kind == 'n' or kind == 'k' or c.pawns[to] != '.') break;
            }
        }
        return set;
    }

    /// The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
    /// attacks.
    fn distancesOf(c: *Clock, man: Man) Allocator.Error!*const [64]i32 {
        if (c.distances.get(man)) |known| return known;
        const closed = if (kindOf(man.letter) == 'k') c.guarded(!isWhite(man.letter)) else 0;
        const d = try c.arena.create([64]i32);
        d.* = @splat(far);
        d[man.square] = 0;
        var queue: [64]usize = undefined;
        queue[0] = man.square;
        var size: usize = 1;
        var i: usize = 0;
        while (i < size) : (i += 1) {
            const next = c.attacks(man.letter, queue[i]) & ~closed;
            for (d, 0..) |*moves, to| {
                if (!has(next, to) or c.pawns[to] != '.' or moves.* != far) continue;
                moves.* = d[queue[i]] + 1;
                queue[size] = to;
                size += 1;
            }
        }
        try c.distances.put(c.arena, man, d);
        return d;
    }

    /// Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
    /// board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
    /// passant capture stands near the move rule: the pawn has just moved.)
    pub fn inTime(c: *Clock, board: *const Board, white_to_move: bool, plies: i32) Allocator.Error!bool {
        var men: [64]Man = undefined;
        var n: usize = 0;
        for (board, 0..) |man, sq| if (man != '.' and kindOf(man) != 'p') {
            men[n] = .{ .letter = man, .square = sq };
            n += 1;
        };
        return try c.exitInTime(board, men[0..n], white_to_move, plies) or try c.mateInTime(men[0..n], white_to_move, plies);
    }

    // ---- A capture or a pawn move ----

    fn exitInTime(c: *Clock, board: *const Board, men: []const Man, white_to_move: bool, plies: i32) Allocator.Error!bool {
        for (board, 0..) |man, sq| {
            if (man == '.' or kindOf(man) == 'k') continue;
            const by_white = !isWhite(man); // the side that takes it
            const first = white_to_move == by_white;
            if (kindOf(man) == 'p' and c.pawnExit(board, sq, first, plies)) return true;
            if (!c.counts[man]) continue;
            const own = if (kindOf(man) == 'p') null else try c.distancesOf(.{ .letter = man, .square = sq });
            if (own) |o| for (o, 0..) |moves, to| { // a pawn takes it
                if (has(c.guarded(by_white), to) and moves != far and line(1, moves, first) <= plies) return true;
            };
            for (men) |taker| { // a man takes it, on the way or on its square
                if (!isOwn(taker.letter, by_white)) continue;
                for (try c.distancesOf(taker), 0..) |moves, to| {
                    if (moves == far) continue;
                    if (own) |o| {
                        if (to != taker.square and o[to] != far and line(moves, o[to], first) <= plies) return true;
                    } else if (line(moves + 1, 0, first) <= plies and has(c.attacks(taker.letter, to), sq)) return true;
                }
            }
        }
        return false;
    }

    /// Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move.
    fn pawnExit(c: *const Clock, board: *const Board, sq: usize, first: bool, plies: i32) bool {
        const white = isWhite(board[sq]);
        const up: i32 = if (white) 1 else -1;
        const ahead = stepFrom(sq, .{ 0, up }).?;
        const soonest: i32 = if (first) 2 else 1;
        if (c.pawns[ahead] == '.' and (if (board[ahead] == '.') soonest else 2) <= plies) return true;
        for ([_]i32{ -1, 1 }) |df| if (stepFrom(sq, .{ df, up })) |to| {
            if (isOwn(c.pawns[to], !white) and c.counts[c.pawns[to]] and soonest <= plies) return true;
        };
        return false;
    }

    // ---- A mate ----

    /// The squares of a net.
    const Net = struct {
        squares: [9]usize = undefined,
        size: usize = 0,

        fn add(net: *Net, sq: usize) void {
            net.squares[net.size] = sq;
            net.size += 1;
        }

        fn all(net: *const Net) u32 {
            return (@as(u32, 1) << @intCast(net.size)) - 1;
        }
    };

    /// The net round a king on k: k itself, then the flights the pawns leave open.
    fn netOf(c: *const Clock, k: usize) Net {
        var net: Net = .{};
        net.add(k);
        for (king_steps) |step| if (stepFrom(k, step)) |to| {
            if (!isOwn(c.pawns[to], c.white) and !has(c.guarded(!c.white), to)) net.add(to);
        };
        return net;
    }

    /// The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
    /// nothing more than one before it is left out. A king covers nothing from beside the other king, so
    /// it never gives the check.
    fn helpsOf(c: *Clock, man: Man, k: usize) Allocator.Error![]const Help {
        const question: Question = .{ .man = man, .king = k };
        if (c.helps.get(question)) |known| return known;
        const net = c.netOf(k);
        const d = try c.distancesOf(man);
        var closed = bit(k);
        if (kindOf(man.letter) == 'k') for (king_steps) |step| if (stepFrom(k, step)) |to| {
            closed |= bit(to);
        };
        var ways: std.ArrayList(Help) = .empty;
        for (0..64) |moves| for (d, 0..) |needed, to| {
            if (needed != moves or has(closed, to)) continue;
            const set = c.attacks(man.letter, to);
            var covers: u32 = 0;
            for (net.squares[0..net.size], 0..) |sq, i| if (has(set, sq)) {
                covers |= @as(u32, 1) << @intCast(i);
            };
            const more = for (ways.items) |way| {
                if (covers & ~way.covers == 0) break false;
            } else covers != 0;
            if (more) try ways.append(c.arena, .{ .moves = needed, .covers = covers });
        };
        try c.helps.put(c.arena, question, ways.items);
        return ways.items;
    }

    /// Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
    /// more than exact_men men: can each square alone be covered by one of them?
    fn covered(c: *Clock, men: []const Man, k: usize, need: u32, moves: i32) Allocator.Error!bool {
        if (need == 0) return true;
        if (men.len > exact_men) {
            var open = need;
            for (men) |man| for (try c.helpsOf(man, k)) |way| if (way.moves <= moves) {
                open &= ~way.covers;
            };
            return open == 0;
        }
        if (men.len == 0) return false;
        if (try c.covered(men[1..], k, need, moves)) return true; // without the first man
        for (try c.helpsOf(men[0], k)) |way| {
            if (way.moves > moves or way.covers & need == 0) continue;
            if (try c.covered(men[1..], k, need & ~way.covers, moves - way.moves)) return true;
        }
        return false;
    }

    /// Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
    /// stand on a flight, with king_moves moves left between them and the king; the other side has
    /// `moves`.
    fn closes(c: *Clock, men: []const Man, own: []const Man, k: usize, need: u32, king_moves: i32, moves: i32) Allocator.Error!bool {
        if (own.len == 0) return c.covered(men, k, need, moves);
        if (try c.closes(men, own[1..], k, need, king_moves, moves)) return true;
        const net = c.netOf(k);
        const d = try c.distancesOf(own[0]);
        for (net.squares[1..net.size], 1..) |sq, i| {
            const square = @as(u32, 1) << @intCast(i);
            if (need & square == 0 or d[sq] > king_moves) continue;
            if (try c.closes(men, own[1..], k, need & ~square, king_moves - d[sq], moves)) return true;
        }
        return false;
    }

    fn mateInTime(c: *Clock, men: []const Man, white_to_move: bool, plies: i32) Allocator.Error!bool {
        const first = white_to_move != c.white; // the side that mates is to move
        const moves = @divFloor(if (first) plies + 1 else plies, 2); // the moves it has
        const king_moves = if (first) moves - 1 else moves; // and the other side
        if (moves < 1) return false;
        var king: Man = undefined;
        var own: [64]Man = undefined;
        var own_n: usize = 0;
        var others: [64]Man = undefined;
        var others_n: usize = 0;
        for (men) |man| {
            if (!isOwn(man.letter, c.white)) {
                others[others_n] = man;
                others_n += 1;
            } else if (kindOf(man.letter) == 'k') {
                king = man;
            } else {
                own[own_n] = man;
                own_n += 1;
            }
        }
        for (try c.distancesOf(king), 0..) |d, k| {
            if (d > king_moves or has(c.guarded(!c.white), k)) continue;
            if (try c.closes(others[0..others_n], own[0..own_n], k, c.netOf(k).all(), king_moves - d, moves)) return true;
        }
        return false;
    }
};
