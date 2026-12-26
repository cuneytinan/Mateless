// Tests arbiter.zig on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   zig run test.zig -O ReleaseFast -- [the folder of the three files]
const std = @import("std");
const arbiter = @import("arbiter.zig");

const Test = struct {
    out: *std.Io.Writer,
    wrong: usize = 0,

    /// One answer against the file's.
    fn check(t: *Test, fen: []const u8, what: []const u8, expected: []const u8, comptime format: []const u8, args: anytype) !void {
        var buffer: [128]u8 = undefined;
        const got = try std.fmt.bufPrint(&buffer, format, args);
        if (std.mem.eql(u8, expected, got)) return;
        t.wrong += 1;
        if (t.wrong <= 10) try t.out.print("wrong: {s}: {s}: expected {s}, got {s}\n", .{ fen, what, expected, got });
    }

    /// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
    fn checkRead(t: *Test, fen: []const u8, expected: []const u8, p: *const arbiter.Position) !void {
        var rooks: [4]u8 = undefined;
        var n: usize = 0;
        for (p.rooks, 0..) |rook, i| if (rook) |sq| {
            rooks[n] = (if (i < 2) "ABCDEFGH" else "abcdefgh")[sq % 8];
            n += 1;
        };
        const castling = if (n == 0) "-" else rooks[0..n];
        if (p.en_passant) |sq| {
            try t.check(fen, "read", expected, "{s} {c}{d} {d}", .{ castling, "abcdefgh"[sq % 8], sq / 8 + 1, p.halfmove });
        } else {
            try t.check(fen, "read", expected, "{s} - {d}", .{ castling, p.halfmove });
        }
    }

    fn checkProof(t: *Test, fen: []const u8, what: []const u8, expected: []const u8, proof: arbiter.Proof) !void {
        if (proof.proven != (@backingInt(proof.reason) <= @backingInt(arbiter.Reason.rules))) {
            try t.check(fen, what, expected, "proven and reason disagree", .{});
        }
        try t.check(fen, what, expected, "{s} {d}", .{ @tagName(proof.reason), proof.nodes });
    }
};

fn square(name: []const u8) usize {
    return @as(usize, 8) * (name[1] - '1') + (name[0] - 'a');
}

fn downAt(ply: ?u32) i64 {
    return ply orelse -1;
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var folder = try std.Io.Dir.cwd().openDir(init.io, if (args.len > 1) args[1] else "..", .{});
    defer folder.close(init.io);
    var buffer: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    var t: Test = .{ .out = &stdout.interface };
    var positions: usize = 0;
    var games: usize = 0;
    var perfts: usize = 0;

    var lines = std.mem.tokenizeScalar(u8, try folder.readFileAlloc(init.io, "positions.tsv", arena, .unlimited), '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        positions += 1;
        var f = std.mem.splitScalar(u8, line, '\t');
        const fen = f.first();
        const mode = f.next().?;
        const strict = std.mem.startsWith(u8, mode, "strict");
        // "loose 150": asked under the 75-move rule
        const move_rule = if (std.mem.indexOfScalar(u8, mode, ' ')) |i| try std.fmt.parseInt(u32, mode[i + 1 ..], 10) else 0;
        const read = f.next().?;
        const p = arbiter.readFen(fen, strict) catch |err| {
            var lower: [16]u8 = undefined;
            try t.check(fen, "read", read, "{s}", .{std.ascii.lowerString(&lower, @errorName(err))});
            continue;
        };
        try t.checkRead(fen, read, &p);
        try t.checkProof(fen, "White", f.next() orelse "", try arbiter.cannotBeMated(init.gpa, &p, true, move_rule));
        try t.checkProof(fen, "Black", f.next() orelse "", try arbiter.cannotBeMated(init.gpa, &p, false, move_rule));
    }

    lines = std.mem.tokenizeScalar(u8, try folder.readFileAlloc(init.io, "games.tsv", arena, .unlimited), '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        games += 1;
        var f = std.mem.splitScalar(u8, line, '\t');
        const fen = f.first();
        const rules = f.next().?;
        var g: arbiter.Game = try .init(init.gpa, try arbiter.readFen(fen, true), std.mem.startsWith(u8, rules, "50"), std.mem.endsWith(u8, rules, "3"));
        if (try g.play(.{ .from = 0, .to = 0 })) try t.check(fen, "a1a1", "refused", "played", .{});
        var moves = std.mem.tokenizeAny(u8, f.next().?, " -");
        const reps = f.next().?;
        const claims = f.next().?;
        for (0..reps.len) |i| {
            if (i > 0) {
                const m = moves.next().?;
                const move: arbiter.Move = .{ .from = square(m), .to = square(m[2..]), .promotion = if (m.len > 4) m[4] else null };
                if (!try g.play(move)) {
                    try t.check(fen, "move", m, "not legal", .{});
                    break;
                }
            }
            try t.check(fen, "repetitions", reps[i .. i + 1], "{d}", .{g.repetitions});
            try t.check(fen, "claim", claims[i .. i + 1], "{d}", .{@intFromBool(g.canClaim())});
        }
        const left = arbiter.legalMoves(&g.position);
        if (g.result != .ongoing and left.len > 0 and try g.play(left.list[0])) try t.check(fen, "a move after the end", "refused", "played", .{});
        try t.check(fen, "result", f.next().?, "{s}", .{@tagName(g.result)});
        try t.check(fen, "White down at", f.next().?, "{d}", .{downAt(g.white_down_at)});
        try t.check(fen, "Black down at", f.next().?, "{d}", .{downAt(g.black_down_at)});
        try t.check(fen, "White's flag falls", f.next().?, "{s}", .{@tagName(g.verdict(true, false))});
        try t.check(fen, "Black resigns", f.next().?, "{s}", .{@tagName(g.verdict(false, true))});
    }

    lines = std.mem.tokenizeScalar(u8, try folder.readFileAlloc(init.io, "perft.tsv", arena, .unlimited), '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        perfts += 1;
        var f = std.mem.splitScalar(u8, line, '\t');
        const fen = f.first();
        const depth = try std.fmt.parseInt(u32, f.next().?, 10);
        const p = try arbiter.readFen(fen, false);
        try t.check(fen, "perft", f.next().?, "{d}", .{arbiter.perft(&p, depth)});
    }

    try t.out.print("zig: {d} positions, {d} games, {d} perfts, {d} wrong\n", .{ positions, games, perfts, t.wrong });
    try t.out.flush();
    std.process.exit(if (t.wrong > 0) 1 else 0);
}
