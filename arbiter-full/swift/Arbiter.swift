/// Mateless's arbiter, full version, in its simplest form.
///
/// Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
/// resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
/// when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
/// answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
///
///   1. the material test   the other side has too little material to mate at all;
///   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
///                          side runs into a stalemate whatever is played (Lock.swift);
///   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
///                          played in all, in a stalemate or in a position that a rung above proves.
///   When the search ends without having met a mate:
///   4. the stuck mater     whatever the side plays, the other side has no legal move;
///   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
///   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
///                          can come before it does (Clock.swift).
///
/// Sound, not complete: what it proves is certain. What it does not prove stays open: the search
/// met a mate (then the side can be mated), or it reached its last ply or its budget (then the
/// answer is unknown, and the side's opponent is taken to be able to mate).
///
/// A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
/// since every later position is reached from this one by legal moves. The game also counts
/// repetitions and ends at the move rule and the repetition rule.
///
/// Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
/// kept from one search to the next. This version leaves all of that out. The answers are the same,
/// and so are the numbers of moves the searches play.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
public enum Arbiter {
    /// The FEN letter of the man on each square, "." when empty.
    public typealias Board = [Man]
    public typealias Man = Unicode.Scalar

    /// A position.
    public struct Position: Hashable, Sendable {
        public var board: Board
        public var whiteToMove: Bool
        public var rooks: [Int?]      // the rooks that may still castle: White's king side and queen side, then Black's
        public var enPassant: Int?    // the en passant square, only while a legal capture onto it exists
        public var halfmove: Int      // plies since the last capture or pawn move
    }

    /// A move. Castling is the king's move onto its own rook.
    public struct Move: Equatable, Sendable {
        public var from: Int
        public var to: Int
        public var promotion: Man?    // "q", "r", "b" or "n"

        public init(from: Int, to: Int, promotion: Man? = nil) {
            self.from = from
            self.to = to
            self.promotion = promotion
        }
    }

    /// What a proof rests on, or why there is none.
    public enum Reason: String, Sendable {
        case material, lock, domino      // proven: by the material test, the lock detector, the Domino search,
        case stuck, deep, rules          // the stuck mater, the deep search, the rules
        case mate, horizon, budget       // not proven: the search met a mate, its last ply, or ran out of nodes
    }

    /// An answer.
    public struct Proof: Equatable, Sendable {
        public var proven: Bool          // the side can never be mated
        public var reason: Reason
        public var nodes: Int            // the moves the searches played
    }

    /// Why a FEN is refused; the last five only when strict.
    public enum Refusal: String, Error {
        case syntax, kings, pawnrank, oppcheck, pawns, pieces, promo, captures, checks
    }

    static let dominoPlies = 3
    static let dominoNodes = 10
    static let deepPlies = 9
    static let deepNodes = 5000
    static let rulePlies = 40   // the move rule is asked about from so many plies before it on
    static let ruleNodes = 200_000

    typealias Step = (file: Int, rank: Int)
    static let knightSteps: [Step] = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    static let rookSteps: [Step] = [(1, 0), (0, 1), (-1, 0), (0, -1)]
    static let bishopSteps: [Step] = [(1, 1), (-1, 1), (-1, -1), (1, -1)]
    static let kingSteps: [Step] = rookSteps + bishopSteps

    /// The steps of a piece; a rook, a bishop and a queen repeat theirs.
    static func steps(_ kind: Man) -> [Step] {
        switch kind {
        case "n": return knightSteps
        case "r": return rookSteps
        case "b": return bishopSteps
        default: return kingSteps
        }
    }

    // ---- The board ----

    static func isOwn(_ man: Man, _ white: Bool) -> Bool { white ? man >= "A" && man <= "Z" : man >= "a" && man <= "z" }

    /// "N" and "n" are both "n".
    static func kindOf(_ man: Man) -> Man { isOwn(man, true) ? Man(UInt8(man.value) + 32) : man }

    /// White's "n" is "N".
    static func manOf(_ kind: Man, _ white: Bool) -> Man { white ? Man(UInt8(kind.value) - 32) : kind }

    /// The man on a file and rank: "." when the square is empty, " " off the board.
    static func at(_ board: Board, _ file: Int, _ rank: Int) -> Man {
        file >= 0 && file < 8 && rank >= 0 && rank < 8 ? board[8 * rank + file] : " "
    }

    static func count(_ board: Board, _ man: Man) -> Int { board.reduce(0) { $1 == man ? $0 + 1 : $0 } }

    /// The men on dark squares only; a1 is dark.
    static func countOnDark(_ board: Board, _ man: Man) -> Int {
        (0..<64).filter { board[$0] == man && ($0 % 8 + $0 / 8) % 2 == 0 }.count
    }

    /// Does a man of White (byWhite = true) or Black attack the square?
    static func attacked(_ board: Board, _ sq: Int, byWhite: Bool) -> Bool {
        let file = sq % 8, rank = sq / 8
        let behind = byWhite ? rank - 1 : rank + 1   // a white pawn attacks from one rank below
        let pawn = manOf("p", byWhite), knight = manOf("n", byWhite), king = manOf("k", byWhite), queen = manOf("q", byWhite)
        if at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn { return true }
        for (df, dr) in knightSteps where at(board, file + df, rank + dr) == knight { return true }
        for (df, dr) in kingSteps {
            var f = file + df, r = rank + dr
            if at(board, f, r) == king { return true }
            while at(board, f, r) == "." { f += df; r += dr }
            let man = at(board, f, r)
            if man == queen || man == manOf(df != 0 && dr != 0 ? "b" : "r", byWhite) { return true }
        }
        return false
    }

    static func inCheck(_ board: Board, _ white: Bool) -> Bool {
        attacked(board, board.firstIndex(of: manOf("k", white))!, byWhite: !white)
    }

    // ---- Moves ----

    /// The squares the man on `from` may move to, before asking whether its king is then in check,
    /// from a1 to h8.
    static func targets(_ p: Position, _ from: Int) -> [Int] {
        let board = p.board, white = p.whiteToMove
        let file = from % 8, rank = from / 8, kind = kindOf(board[from])
        var squares: [Int] = []
        if kind == "p" {
            let up = white ? 1 : -1
            if at(board, file, rank + up) == "." {
                squares.append(from + 8 * up)
                if rank == (white ? 1 : 6) && at(board, file, rank + 2 * up) == "." { squares.append(from + 16 * up) }
            }
            for df in [-1, 1] {
                let man = at(board, file + df, rank + up), to = from + 8 * up + df
                if isOwn(man, !white) || (man == "." && to == p.enPassant) { squares.append(to) }
            }
        } else {
            for (df, dr) in steps(kind) {
                var f = file + df, r = rank + dr
                while kind != "n" && kind != "k" && at(board, f, r) == "." {
                    squares.append(8 * r + f)
                    f += df
                    r += dr
                }
                let man = at(board, f, r)
                if man == "." || isOwn(man, !white) { squares.append(8 * r + f) }
            }
            if kind == "k" { squares += p.rooks[white ? 0..<2 : 2..<4].compactMap { $0 } }
        }
        return squares.sorted()
    }

    static func isCastling(_ p: Position, _ m: Move) -> Bool {
        kindOf(p.board[m.from]) == "k" && isOwn(p.board[m.to], p.whiteToMove)
    }

    /// The board after a move.
    static func moveMen(_ p: Position, _ m: Move) -> Board {
        var board = p.board
        let man = board[m.from], first = m.from - m.from % 8
        if isCastling(p, m) {
            let rook = board[m.to], kingSide = m.to > m.from
            board[m.from] = "."
            board[m.to] = "."
            board[first + (kingSide ? 6 : 2)] = man
            board[first + (kingSide ? 5 : 3)] = rook
            return board
        }
        if kindOf(man) == "p" && m.from % 8 != m.to % 8 && board[m.to] == "." {
            board[first + m.to % 8] = "."   // the pawn taken en passant
        }
        board[m.from] = "."
        board[m.to] = m.promotion.map { manOf($0, p.whiteToMove) } ?? man
        return board
    }

    /// May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
    /// else may stand, and the king may not start, pass or land on an attacked square.
    static func mayCastle(_ p: Position, king: Int, rook: Int) -> Bool {
        let first = king - king % 8
        let kingTo = first + (rook > king ? 6 : 2), rookTo = first + (rook > king ? 5 : 3)
        let kingPath = min(king, kingTo)...max(king, kingTo), rookPath = min(rook, rookTo)...max(rook, rookTo)
        for sq in first..<first + 8 {
            let onAPath = kingPath.contains(sq) || rookPath.contains(sq)
            if onAPath && p.board[sq] != "." && sq != king && sq != rook { return false }
            if kingPath.contains(sq) && attacked(p.board, sq, byWhite: !p.whiteToMove) { return false }
        }
        return true
    }

    static func isLegal(_ p: Position, _ m: Move) -> Bool {
        if isCastling(p, m) && !mayCastle(p, king: m.from, rook: m.to) { return false }
        return !inCheck(moveMen(p, m), p.whiteToMove)
    }

    /// The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
    public static func legalMoves(_ p: Position) -> [Move] {
        var moves: [Move] = []
        for from in 0..<64 where isOwn(p.board[from], p.whiteToMove) {
            for to in targets(p, from) where isLegal(p, Move(from: from, to: to)) {
                if kindOf(p.board[from]) == "p" && (to < 8 || to >= 56) {
                    for promotion in "qrbn".unicodeScalars { moves.append(Move(from: from, to: to, promotion: promotion)) }
                } else {
                    moves.append(Move(from: from, to: to))
                }
            }
        }
        return moves
    }

    /// Can the side to move legally capture onto the en passant square?
    static func canCaptureEnPassant(_ p: Position, _ square: Int) -> Bool {
        let file = square % 8, rank = p.whiteToMove ? 4 : 3   // the rank its pawns capture from
        return [-1, 1].contains { df in
            at(p.board, file + df, rank) == manOf("p", p.whiteToMove)
                && isLegal(p, Move(from: 8 * rank + file + df, to: square))
        }
    }

    /// The position after a legal move.
    public static func afterMove(_ p: Position, _ m: Move) -> Position {
        let kind = kindOf(p.board[m.from])
        let capture = p.board[m.to] != "." && !isCastling(p, m)
        var q = Position(board: moveMen(p, m), whiteToMove: !p.whiteToMove, rooks: p.rooks, enPassant: nil,
                         halfmove: kind == "p" || capture ? 0 : p.halfmove + 1)
        // A castling right goes when its king moves, or its rook moves or is taken.
        for i in 0..<4 {
            let kingMoved = kind == "k" && (i < 2) == p.whiteToMove
            if kingMoved || q.rooks[i] == m.from || q.rooks[i] == m.to { q.rooks[i] = nil }
        }
        let passed = (m.from + m.to) / 2
        if kind == "p" && abs(m.to - m.from) == 16 && canCaptureEnPassant(q, passed) { q.enPassant = passed }
        return q
    }

    /// The number of lines of `depth` legal moves.
    public static func perft(_ p: Position, depth: Int) -> Int {
        if depth == 0 { return 1 }
        let moves = legalMoves(p)
        if depth == 1 { return moves.count }
        return moves.reduce(0) { $0 + perft(afterMove(p, $1), depth: depth - 1) }
    }

    /// The position without its halfmove clock: what makes two positions the same.
    static func key(_ p: Position) -> Position {
        var same = p
        same.halfmove = 0
        return same
    }

    // ---- Reading a FEN ----

    static func allIn(_ field: String, _ allowed: String) -> Bool {
        field.unicodeScalars.allSatisfy { allowed.unicodeScalars.contains($0) }
    }

    /// A field that must be a number or "-": its value (at most 9999), 0 for "-".
    static func number(_ field: String) throws -> Int {
        if field == "-" { return 0 }
        guard allIn(field, "0123456789") else { throw Refusal.syntax }
        return field.utf8.reduce(0) { min(10 * $0 + Int($1) - 48, 9999) }
    }

    /// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
    /// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
    /// stands on another file than the rights before it have given: both colours start alike.
    static func readCastling(_ field: String, _ board: Board) -> [Int?] {
        var rooks: [Int?] = [nil, nil, nil, nil]
        var kingFile: Int?
        var rookFiles: [Int?] = [nil, nil]   // king side, queen side
        for c in field.unicodeScalars where c != "-" {
            let white = isOwn(c, true), letter = kindOf(c), rook = manOf("r", white)
            let first = white ? 0 : 56, row = Array(board[first..<first + 8])
            guard let king = row.firstIndex(of: manOf("k", white)) else { continue }
            let found: Int?
            switch letter {
            case "k": found = row.lastIndex(of: rook)
            case "q": found = row.firstIndex(of: rook)
            default: found = Int(letter.value) - 97
            }
            guard let file = found, row[file] == rook else { continue }
            if (letter == "k" && file < king) || (letter == "q" && file > king) { continue }
            let side = file > king ? 0 : 1
            if kingFile != nil && kingFile != king { continue }
            if rookFiles[side] != nil && rookFiles[side] != file { continue }
            kingFile = king
            rookFiles[side] = file
            rooks[(white ? 0 : 2) + side] = first + file
        }
        return rooks
    }

    static func countMen(_ board: Board, _ white: Bool) -> Int { board.reduce(0) { isOwn($1, white) ? $0 + 1 : $0 } }

    /// Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
    /// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
    /// captures than the other side has lost men.
    static func checkMaterial(_ board: Board) throws {
        for white in [true, false] {
            let pawns = count(board, manOf("p", white))
            let dark = countOnDark(board, manOf("b", white)), light = count(board, manOf("b", white)) - dark
            let beyond = [count(board, manOf("q", white)) - 1, count(board, manOf("r", white)) - 2,
                          count(board, manOf("n", white)) - 2, dark - 1, light - 1]
            if pawns > 8 { throw Refusal.pawns }
            if countMen(board, white) > 16 { throw Refusal.pieces }
            if beyond.reduce(0, { $0 + max(0, $1) }) > 8 - pawns { throw Refusal.promo }
        }
        for white in [true, false] {
            // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
            // the h-file, from the first j starting files, one pawn from each.
            var fewest = [Int](repeating: 0, count: 9)
            for file in 0..<8 {
                for rank in 1..<7 where at(board, file, rank) == manOf("p", white) {
                    var next = [99]
                    for j in 1...8 { next.append(min(next[j - 1], fewest[j - 1] + abs(file - (j - 1)))) }
                    fewest = next
                }
            }
            if fewest[8] > 16 - countMen(board, !white) { throw Refusal.captures }
        }
    }

    /// Did the check on the side to move come from a last move? True when some move of the other side,
    /// the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
    /// advance it records; with quiet, only moves that leave the halfmove clock running.
    static func checkExplained(_ p: Position, enPassant: Int? = nil, quiet: Bool = false) -> Bool {
        let b = p.board, white = p.whiteToMove, mover = !white
        let pawn = manOf("p", mover), up = mover ? 8 : -8   // the way the mover's pawns go

        /// With these men put on the board, is the king out of check?
        func safe(_ puts: (square: Int, man: Man)...) -> Bool {
            var changed = b
            for put in puts { changed[put.square] = put.man }
            return !inCheck(changed, white)
        }

        if let sq = enPassant { return safe((sq - up, pawn), (sq + up, ".")) }
        let men = countMen(b, white)
        // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
        // passant, and a pawn that promoted: each only if a man or a pawn is missing.
        let taken: Man = men < 16 && !quiet ? manOf("n", white) : "."
        let passant = men < 16 && count(b, manOf("p", white)) < 8, promoted = count(b, pawn) < 8
        for to in 0..<64 where isOwn(b[to], mover) {
            let man = b[to], kind = kindOf(man)
            let file = to % 8, rank = to / 8, behind = to - up
            let height = mover ? rank : 7 - rank   // the rank, counted from the mover's side
            let promotion = promoted && kind != "k" && height == 7
            if !quiet && (kind == "p" ? height >= 2 : promotion) {
                // a pawn's advance, or its capture (promoting on the last rank)
                if b[behind] == "." && safe((behind, pawn), (to, ".")) { return true }
                if kind == "p" && height == 3 && b[behind] == "." && b[behind - up] == "."
                    && safe((behind - up, pawn), (to, ".")) { return true }
                for df in [-1, 1] where at(b, file + df, behind / 8) == "." {
                    if taken != "." && safe((behind + df, pawn), (to, taken)) { return true }
                    if kind == "p" && passant && height == 5 && b[behind] == "."
                        && safe((behind + df, pawn), (to, "."), (behind, manOf("p", white))) { return true }
                }
            }
            if kind == "p" { continue }
            for (df, dr) in steps(kind) {   // a piece's move
                var f = file + df, r = rank + dr
                while at(b, f, r) == "." {
                    if safe((8 * r + f, man), (to, taken)) { return true }
                    if kind == "n" || kind == "k" { break }
                    f += df
                    r += dr
                }
            }
            if kind == "k" && height == 0 && (file == 2 || file == 6) {   // castling, from any files
                let rook = file == 6 ? to - 1 : to + 1, first = 8 * rank
                if b[rook] != manOf("r", mover) { continue }
                let free = { (sq: Int) in b[sq] == "." || sq == to || sq == rook }
                for kf in 1...6 {
                    for rf in file == 6 ? kf + 1..<8 : 0..<kf where free(first + kf) && free(first + rf) {
                        if safe((to, "."), (rook, "."), (first + kf, man), (first + rf, b[rook])) { return true }
                    }
                }
            }
        }
        return false
    }

    /// Reads a FEN. Throws a Refusal that says why it is refused.
    public static func readFen(_ fen: String, strict: Bool = true) throws -> Position {
        // the fields; those after the side to move may be missing
        let fields = fen.unicodeScalars.split(whereSeparator: \.properties.isWhitespace).map { String($0) } + ["-", "-", "-", "-"]
        guard fields.count >= 6 else { throw Refusal.syntax }
        let side = fields[1], castling = fields[2], ep = Array(fields[3].unicodeScalars)

        // the board
        var board: Board = []
        let rows = fields[0].split(separator: "/", omittingEmptySubsequences: false)
        guard rows.count == 8 else { throw Refusal.syntax }
        for (rank, row) in rows.reversed().enumerated() {
            for c in row.unicodeScalars {
                if c >= "1" && c <= "8" {
                    board += Board(repeating: ".", count: Int(c.value) - 48)
                } else if "pnbrqkPNBRQK".unicodeScalars.contains(c) {
                    board.append(c)
                } else {
                    throw Refusal.syntax
                }
            }
            guard board.count == 8 * (rank + 1) else { throw Refusal.syntax }
        }

        // the other fields
        guard side == "w" || side == "b" else { throw Refusal.syntax }
        guard castling == "-" || allIn(castling, "KQkqABCDEFGHabcdefgh") else { throw Refusal.syntax }
        var epSquare: Int?
        if ep != ["-"] {
            guard ep.count == 2, ep[0] >= "a", ep[0] <= "h", ep[1] >= "1", ep[1] <= "8" else { throw Refusal.syntax }
            epSquare = 8 * (Int(ep[1].value) - 49) + Int(ep[0].value) - 97
        }
        var halfmove = try number(fields[4])
        _ = try number(fields[5])
        guard count(board, "K") == 1 && count(board, "k") == 1 else { throw Refusal.kings }
        if (board[..<8] + board[56...]).contains(where: { kindOf($0) == "p" }) { throw Refusal.pawnrank }
        let white = side == "w"
        var p = Position(board: board, whiteToMove: white, rooks: readCastling(castling, board), enPassant: nil, halfmove: halfmove)

        // The en passant square stands only behind a pawn that has just advanced two squares.
        var square: Int?
        if let s = epSquare, s / 8 == (white ? 5 : 2), halfmove == 0 {
            let up = white ? 8 : -8
            if board[s] == "." && board[s + up] == "." && board[s - up] == manOf("p", !white) { square = s }
        }

        if inCheck(board, !white) { throw Refusal.oppcheck }
        if strict {
            try checkMaterial(board)
            if square != nil && !checkExplained(p, enPassant: square) { square = nil }
            if square == nil && inCheck(board, white) && !(halfmove > 0 && checkExplained(p, quiet: true)) {
                guard checkExplained(p) else { throw Refusal.checks }
                halfmove = 0   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if let s = square, canCaptureEnPassant(p, s) { p.enPassant = s }
        p.halfmove = halfmove
        return p
    }

    // ---- The static tests ----

    /// 1. The material test: has the side that would mate too little material to mate at all?
    static func materialTest(_ p: Position, _ white: Bool) -> Bool {
        let b = p.board, mater = !white
        if count(b, manOf("q", mater)) + count(b, manOf("r", mater)) > 0 { return false }
        let knights = count(b, manOf("n", mater)), bishops = count(b, manOf("b", mater))
        if knights + bishops == 0 { return count(b, manOf("p", mater)) == 0 }   // a king, or a king and pawns
        if count(b, "P") + count(b, "p") > 0 { return false }
        let ownKnights = count(b, manOf("n", white)), ownBishops = count(b, manOf("b", white))
        if knights > 0 {   // one knight: the king must have a bishop, a knight or a rook of its own in its way
            return knights == 1 && bishops == 0 && ownKnights + ownBishops + count(b, manOf("r", white)) == 0
        }
        // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
        let dark = countOnDark(b, manOf("b", mater)), ownDark = countOnDark(b, manOf("b", white))
        if dark > 0 && dark < bishops { return false }
        return ownKnights == 0 && (dark > 0 ? ownBishops - ownDark : ownDark) == 0
    }

    /// 2. What the lock detector (Lock.swift) reads from this position.
    static func piecesOf(_ p: Position) -> Lock.Pieces {
        func set(_ man: Man) -> UInt64 { p.board.enumerated().reduce(0) { $1.element == man ? $0 | 1 << UInt64($1.offset) : $0 } }
        var s = Lock.Pieces()
        s.whitePawns = set("P")
        s.blackPawns = set("p")
        s.whiteKing = set("K")
        s.blackKing = set("k")
        s.whiteBishops = set("B")
        s.blackBishops = set("b")
        s.whiteKnights = set("N")
        s.blackKnights = set("n")
        s.whiteRooks = set("R")
        s.blackRooks = set("r")
        s.whiteQueens = set("Q")
        s.blackQueens = set("q")
        s.whiteToMove = p.whiteToMove
        s.enPassant = p.enPassant != nil
        s.whiteCastles = p.rooks[0] != nil || p.rooks[1] != nil
        s.blackCastles = p.rooks[2] != nil || p.rooks[3] != nil
        return s
    }

    /// Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
    /// move while an en passant capture stood, and a step out of a pawn's check. While an en passant
    /// capture stands they are not asked.
    static func testsChange(_ p: Position, _ q: Position) -> Bool {
        if q.enPassant != nil { return false }
        let king = p.board.firstIndex(of: manOf("k", p.whiteToMove))!, ahead = king / 8 + (p.whiteToMove ? 1 : -1)
        let pawnCheck = [-1, 1].contains { at(p.board, king % 8 + $0, ahead) == manOf("p", !p.whiteToMove) }
        return q.halfmove == 0 || p.enPassant != nil || pawnCheck
    }

    // ---- The searches ----

    struct Search {
        let white: Bool                      // the side asked about
        let budget: Int                      // the moves it may play
        var drawn: Set<Position> = []        // where the repetition rule ends the game
        var nodes = 0                        // the moves played so far
        var reason = Reason.budget           // why it fails, once it does
        var seen: [Position: Int] = [:]      // the positions met, with their halfmove clocks

        mutating func fails(_ why: Reason) -> Bool {
            reason = why
            return false
        }

        /// 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every
        /// line from this position end without a mate, within `depth` plies? changed: can the static tests
        /// say something new here?
        mutating func domino(_ p: Position, depth: Int, changed: Bool = false) -> Bool {
            let now = key(p)
            if drawn.contains(now) || seen.updateValue(p.halfmove, forKey: now) != nil { return true }
            if changed && (materialTest(p, white) || Lock.locked(piecesOf(p), white)) { return true }
            let moves = legalMoves(p)
            if moves.isEmpty {   // a mate of the side asked about; if not, a stalemate or a mate of the other side
                return !inCheck(p.board, white) || fails(.mate)
            }
            if depth == 0 { return fails(.horizon) }
            for m in moves {
                if nodes == budget { return fails(.budget) }
                nodes += 1
                let q = afterMove(p, m)
                if !domino(q, depth: depth - 1, changed: testsChange(p, q)) { return false }
            }
            return true
        }

        /// 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a
        /// pawn move starts the clock again; what can follow that move the ladder says. Does every line
        /// from this position end without a mate, and with every such move leading where no mate can
        /// follow? clock: the bound (Clock.swift), if any; dead: the positions after such moves where none
        /// can.
        mutating func outlasts(_ p: Position, moveRule: Int, clock: Clock?, dead: inout Set<Position>) -> Bool {
            let now = key(p)
            // met with as many plies left, or more
            if drawn.contains(now) || seen[now, default: moveRule] <= p.halfmove { return true }
            seen[now] = p.halfmove
            if let clock, !clock.inTime(p.board, whiteToMove: p.whiteToMove, plies: moveRule - p.halfmove) { return true }
            let after = legalMoves(p).map { afterMove(p, $0) }
            // the captures and pawn moves first
            for q in after.filter({ $0.halfmove == 0 }) + after.filter({ $0.halfmove > 0 }) {
                if nodes >= budget { return fails(.budget) }
                nodes += 1
                if q.whiteToMove == white && inCheck(q.board, white) && legalMoves(q).isEmpty { return fails(.mate) }
                if q.halfmove > 0 {
                    if !outlasts(q, moveRule: moveRule, clock: clock, dead: &dead) { return false }
                } else if !dead.contains(q) {
                    let proof = cannotBeMated(q, white: white)
                    nodes += proof.nodes
                    if !proof.proven { return fails(.horizon) }
                    dead.insert(q)
                }
            }
            return true
        }
    }

    /// 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
    /// of them a move after any move of the side asked about. Not asked while that side may castle, nor
    /// where the game is over.
    static func stuckMater(_ p: Position, _ white: Bool) -> Bool {
        if p.whiteToMove != white || p.rooks[white ? 0 : 2] != nil || p.rooks[white ? 1 : 3] != nil { return false }
        for kind: Man in ["n", "b", "r", "q"] where p.board.contains(manOf(kind, !white)) { return false }
        return legalMoves(p).allSatisfy { legalMoves(afterMove(p, $0)).isEmpty }
    }

    /// Can White (white = true) or Black never be mated, whatever legal moves are played? moveRule: the
    /// plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
    public static func cannotBeMated(_ p: Position, white: Bool, moveRule: Int = 0) -> Proof {
        prove(p, white, moveRule, drawn: [], changed: true)
    }

    /// The same in a game: drawn are the positions where the repetition rule ends it, and changed says
    /// whether the static tests can say something new here.
    static func prove(_ p: Position, _ white: Bool, _ moveRule: Int, drawn: Set<Position>, changed: Bool) -> Proof {
        if changed && materialTest(p, white) { return Proof(proven: true, reason: .material, nodes: 0) }
        let pieces = piecesOf(p)
        if (changed && Lock.locked(pieces, white)) || Lock.stalematedFlagged(pieces, white) {
            return Proof(proven: true, reason: .lock, nodes: 0)
        }
        var first = Search(white: white, budget: dominoNodes)
        if first.domino(p, depth: dominoPlies) { return Proof(proven: true, reason: .domino, nodes: first.nodes) }
        var last = first, nodes = first.nodes, proven = false
        if first.reason != .mate {
            if stuckMater(p, white) { return Proof(proven: true, reason: .stuck, nodes: nodes) }
            last = Search(white: white, budget: deepNodes)
            proven = last.domino(p, depth: deepPlies)
            nodes += last.nodes
            if proven { return Proof(proven: true, reason: .deep, nodes: nodes) }
        } else if nodes == 0 {
            return Proof(proven: false, reason: .mate, nodes: 0)   // mated already
        }
        if moveRule > 0 && p.halfmove + rulePlies >= moveRule {
            last = Search(white: white, budget: ruleNodes, drawn: drawn)
            let clock = p.rooks.allSatisfy { $0 == nil } ? Clock(p.board, white: white) : nil
            var dead: Set<Position> = []
            proven = p.halfmove >= moveRule || last.outlasts(p, moveRule: moveRule, clock: clock, dead: &dead)
            nodes += min(last.nodes, ruleNodes)
        } else if !drawn.isEmpty {
            last = Search(white: white, budget: first.reason == .mate ? dominoNodes : deepNodes, drawn: drawn)
            proven = last.domino(p, depth: deepPlies)
            nodes += last.nodes
        }
        return Proof(proven: proven, reason: proven ? .rules : last.reason, nodes: nodes)
    }

    // ---- A game ----

    /// How a game stands; rawValue gives it in words.
    public enum Result: String, Sendable {
        case ongoing
        case whiteMates = "white checkmates"
        case blackMates = "black checkmates"
        case stalemate
        case seventyFiveMoves = "75-move rule"
        case fivefold = "fivefold repetition"
        case deadPosition = "dead position"
        case whiteOnTime = "white wins on time"
        case blackOnTime = "black wins on time"
        case whiteByResignation = "white wins by resignation"
        case blackByResignation = "black wins by resignation"
        case drawOnTime = "draw on time"
        case drawOnResignation = "draw on resignation"
        case fiftyMoves = "50-move rule"
        case threefold = "threefold repetition"
    }

    /// A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
    /// fiftyMoves; and at fivefold repetition, or at threefold with threefold.
    public struct Game: Sendable {
        public private(set) var position: Position
        public private(set) var result = Result.ongoing   // until the game ends
        public private(set) var ply = 0                   // plies played
        public private(set) var repetitions = 1           // how many times the position has occurred
        public private(set) var whiteDownAt: Int?         // the ply at which each side was proven unable to mate
        public private(set) var blackDownAt: Int?
        let fiftyMoves: Bool, threefold: Bool
        var history: [Position]                           // the positions since the last capture or pawn move

        public init(_ position: Position, fiftyMoves: Bool = false, threefold: Bool = false) {
            self.position = position
            self.fiftyMoves = fiftyMoves
            self.threefold = threefold
            history = [key(position)]
            judge(changed: true)
        }

        /// Plays a move and brings the result up to date; false when it is not legal or the game is over.
        public mutating func play(_ move: Move) -> Bool {
            guard result == .ongoing, legalMoves(position).contains(move) else { return false }
            let before = position, now = afterMove(before, move)
            position = now
            ply += 1
            // A position before a capture or a pawn move can never come back.
            if now.halfmove == 0 { history = [] }
            history.append(key(now))
            repetitions = history.filter { $0 == key(now) }.count
            judge(changed: testsChange(before, now))
            return true
        }

        /// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
        /// a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
        /// the game. changed: can the static tests say something new?
        mutating func judge(changed: Bool) {
            let p = position
            if legalMoves(p).isEmpty {
                if !inCheck(p.board, p.whiteToMove) { result = .stalemate }
                else { result = p.whiteToMove ? .blackMates : .whiteMates }
                return
            }
            let moveRule = fiftyMoves ? 100 : 150, repetition = threefold ? 3 : 5
            // the positions before this one, and those that need to occur only once more
            let before = history.dropLast()
            let drawn = Set(before.filter { key in before.filter { $0 == key }.count >= repetition - 1 })
            if whiteDownAt == nil && prove(p, false, moveRule, drawn: drawn, changed: changed).proven { whiteDownAt = ply }
            if blackDownAt == nil && prove(p, true, moveRule, drawn: drawn, changed: changed).proven { blackDownAt = ply }
            if p.halfmove >= moveRule { result = fiftyMoves ? .fiftyMoves : .seventyFiveMoves }
            else if repetitions >= repetition { result = threefold ? .threefold : .fivefold }
            else if whiteDownAt != nil && blackDownAt != nil { result = .deadPosition }
        }

        /// May the player to move claim a draw (the 50-move rule or threefold repetition)?
        public var canClaim: Bool { result == .ongoing && (position.halfmove >= 100 || repetitions >= 3) }

        /// The result if the flag of White (white = true) or Black falls now, or that side resigns.
        public func verdict(white: Bool, resigns: Bool = false) -> Result {
            if result != .ongoing { return result }
            let draw = (white ? blackDownAt : whiteDownAt) != nil   // the opponent can never mate
            if draw { return resigns ? .drawOnResignation : .drawOnTime }
            if white { return resigns ? .blackByResignation : .blackOnTime }
            return resigns ? .whiteByResignation : .whiteOnTime
        }
    }
}
