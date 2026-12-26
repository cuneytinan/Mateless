/// Mateless's clock bound, in its simplest form.
///
/// Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
/// Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
/// how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
/// first, and the search (Arbiter.swift) need not look at that position's moves.
///
/// The answer is a lower bound: it never says "too late" of something that can come in time. Every
/// man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
///
///   a mate       on some square the king can walk to, one man checks it and the men of the other side
///                together cover every flight the pawns leave open, or a man of its own stands
///                there. Each of them walks to the square it covers its share from.
///   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
///   a pawn move  at once, or once the man in front of the pawn has stepped aside.
///
/// The two sides move in turns and either may wait, so the plies follow from the moves each side
/// needs.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
final class Clock {
    /// The FEN letter of the man on each square, "." when empty.
    typealias Board = [Unicode.Scalar]

    /// A man on a square.
    private struct Man: Hashable {
        var letter: Unicode.Scalar
        var square: Int
    }

    /// A net round a king on a square, asked about for one man.
    private struct Question: Hashable {
        var man: Man
        var king: Int
    }

    /// A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of
    /// the net).
    private struct Help {
        var moves: Int
        var covers: Int
    }

    private static let far = 99         // the moves to a square a man never reaches
    private static let exactMen = 4     // with more men than this, the cover of a net is counted roughly

    private typealias Step = (file: Int, rank: Int)
    private static let knightSteps: [Step] = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let rookSteps: [Step] = [(1, 0), (0, 1), (-1, 0), (0, -1)]
    private static let bishopSteps: [Step] = [(1, 1), (-1, 1), (-1, -1), (1, -1)]
    private static let kingSteps: [Step] = rookSteps + bishopSteps

    private let white: Bool                             // the side asked about
    private let pawns: Board                            // the board with nothing but its pawns
    private let guardedByWhite, guardedByBlack: UInt64  // the squares each side's pawns attack
    private let counts: Set<Unicode.Scalar>             // the men whose capture may leave a mate possible
    private var distances: [Man: [Int]] = [:]           // what is worked out once, when asked
    private var helps: [Question: [Help]] = [:]

    /// The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
    /// these men.
    init(_ board: Board, white: Bool) {
        self.white = white
        let pawns = board.map { Clock.kind($0) == "p" ? $0 : "." }
        self.pawns = pawns
        func attacked(_ pawn: Unicode.Scalar, _ up: Int) -> UInt64 {
            var set: UInt64 = 0
            for sq in 0..<64 where pawns[sq] == pawn {
                for df in [-1, 1] { if let to = Clock.step(sq, (df, up)) { set |= 1 << UInt64(to) } }
            }
            return set
        }
        guardedByWhite = attacked("P", 1)
        guardedByBlack = attacked("p", -1)
        // A capture does not count when it leaves the other side a bare king, or one knight or bishop
        // against a bare king.
        counts = Set("PNBRQpnbrq".unicodeScalars.filter { taken in
            guard let place = board.firstIndex(of: taken) else { return false }
            let left = board.indices.filter { $0 != place && board[$0] != "." && Clock.kind(board[$0]) != "k" }.map { board[$0] }
            let others = left.filter { !Clock.isOwn($0, white) }
            let light = others.count == 1 && (Clock.kind(others[0]) == "n" || Clock.kind(others[0]) == "b")
            return others.count > 1 || (others.count == 1 && !(light && left.count == 1))
        })
    }

    private static func isWhite(_ man: Unicode.Scalar) -> Bool { man >= "A" && man <= "Z" }
    private static func isOwn(_ man: Unicode.Scalar, _ white: Bool) -> Bool { white ? isWhite(man) : man >= "a" && man <= "z" }
    private static func kind(_ man: Unicode.Scalar) -> Unicode.Scalar { isWhite(man) ? Unicode.Scalar(UInt8(man.value) + 32) : man }
    private static func has(_ set: UInt64, _ sq: Int) -> Bool { set >> UInt64(sq) & 1 != 0 }
    private func guarded(_ byWhite: Bool) -> UInt64 { byWhite ? guardedByWhite : guardedByBlack }

    /// The square a step away, if it is on the board.
    private static func step(_ sq: Int, _ s: Step) -> Int? {
        let file = sq % 8 + s.file, rank = sq / 8 + s.rank
        return file >= 0 && file < 8 && rank >= 0 && rank < 8 ? 8 * rank + file : nil
    }

    /// The squares a man attacks: up to the first pawn, which it attacks too.
    private func attacks(_ man: Unicode.Scalar, _ from: Int) -> UInt64 {
        let kind = Clock.kind(man)
        let steps = kind == "n" ? Clock.knightSteps : kind == "r" ? Clock.rookSteps : kind == "b" ? Clock.bishopSteps : Clock.kingSteps
        var set: UInt64 = 0
        for s in steps {
            var at = from
            while let to = Clock.step(at, s) {
                set |= 1 << UInt64(to)
                if kind == "n" || kind == "k" || pawns[to] != "." { break }
                at = to
            }
        }
        return set
    }

    /// The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
    /// attacks.
    private func distances(_ man: Man) -> [Int] {
        if let known = distances[man] { return known }
        let closed = Clock.kind(man.letter) == "k" ? guarded(!Clock.isWhite(man.letter)) : 0
        var d = [Int](repeating: Clock.far, count: 64), queue = [man.square], i = 0
        d[man.square] = 0
        while i < queue.count {
            let next = attacks(man.letter, queue[i]) & ~closed
            for to in 0..<64 where Clock.has(next, to) && pawns[to] == "." && d[to] == Clock.far {
                d[to] = d[queue[i]] + 1
                queue.append(to)
            }
            i += 1
        }
        distances[man] = d
        return d
    }

    /// The plies until one side has made `moves` moves, the last of them ending the line, and the other
    /// side `others` before it; first: the side that ends the line is to move.
    private static func line(_ moves: Int, _ others: Int, _ first: Bool) -> Int {
        first ? 2 * max(moves, others + 1) - 1 : 2 * max(moves, others)
    }

    /// Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
    /// board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
    /// passant capture stands near the move rule: the pawn has just moved.)
    func inTime(_ board: Board, whiteToMove: Bool, plies: Int) -> Bool {
        let men = (0..<64).filter { board[$0] != "." && Clock.kind(board[$0]) != "p" }.map { Man(letter: board[$0], square: $0) }
        return exitInTime(board, men, whiteToMove, plies) || mateInTime(men, whiteToMove, plies)
    }

    // ---- A capture or a pawn move ----

    private func exitInTime(_ board: Board, _ men: [Man], _ whiteToMove: Bool, _ plies: Int) -> Bool {
        let far = Clock.far
        for (sq, man) in board.enumerated() where man != "." && Clock.kind(man) != "k" {
            // the side that takes it, and whether it is to move
            let byWhite = !Clock.isWhite(man), first = whiteToMove == byWhite
            let takers = men.filter { Clock.isOwn($0.letter, byWhite) }
            if Clock.kind(man) == "p" {
                let up = byWhite ? -1 : 1, ahead = sq + 8 * up
                if pawns[ahead] == "." && (first || board[ahead] != "." ? 2 : 1) <= plies { return true }   // it advances
                for df in [-1, 1] {   // it takes a pawn
                    guard let to = Clock.step(sq, (df, up)), Clock.isOwn(pawns[to], byWhite) else { continue }
                    if counts.contains(pawns[to]) && (first ? 2 : 1) <= plies { return true }
                }
                if !counts.contains(man) { continue }
                for taker in takers {   // a man takes it
                    for (to, moves) in distances(taker).enumerated() where moves != far && Clock.line(moves + 1, 0, first) <= plies {
                        if Clock.has(attacks(taker.letter, to), sq) { return true }
                    }
                }
            } else if counts.contains(man) {
                let own = distances(Man(letter: man, square: sq))
                for taker in takers {   // a man takes it, on the way or on its square
                    for (to, moves) in distances(taker).enumerated() where to != taker.square && moves != far && own[to] != far {
                        if Clock.line(moves, own[to], first) <= plies { return true }
                    }
                }
                for to in 0..<64 where Clock.has(guarded(byWhite), to) && own[to] != far {   // a pawn takes it
                    if Clock.line(1, own[to], first) <= plies { return true }
                }
            }
        }
        return false
    }

    // ---- A mate ----

    /// The squares of the net round a king on k: k itself, then the flights the pawns leave open.
    private func net(_ k: Int) -> [Int] {
        [k] + Clock.kingSteps.compactMap { Clock.step(k, $0) }
            .filter { !Clock.isOwn(pawns[$0], white) && !Clock.has(guarded(!white), $0) }
    }

    /// The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
    /// nothing more than one before it is left out. A king covers nothing from beside the other king, so
    /// it never gives the check.
    private func helps(_ man: Man, _ k: Int) -> [Help] {
        let question = Question(man: man, king: k)
        if let known = helps[question] { return known }
        let squares = net(k), d = distances(man)
        let beside = Clock.kind(man.letter) == "k" ? Clock.kingSteps.compactMap { Clock.step(k, $0) } : []
        let places = (0..<64).filter { d[$0] != Clock.far && $0 != k && !beside.contains($0) }
        var ways: [Help] = []
        for to in places.sorted(by: { (d[$0], $0) < (d[$1], $1) }) {
            let set = attacks(man.letter, to)
            var covers = 0
            for (i, sq) in squares.enumerated() where Clock.has(set, sq) { covers |= 1 << i }
            if covers != 0 && ways.allSatisfy({ covers & ~$0.covers != 0 }) { ways.append(Help(moves: d[to], covers: covers)) }
        }
        helps[question] = ways
        return ways
    }

    /// Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
    /// more than exactMen men: can each square alone be covered by one of them?
    private func covered(_ men: ArraySlice<Man>, _ k: Int, _ need: Int, _ moves: Int) -> Bool {
        if need == 0 { return true }
        if men.count > Clock.exactMen {
            let ways = men.flatMap { helps($0, k) }.filter { $0.moves <= moves }
            return need & ~ways.reduce(0) { $0 | $1.covers } == 0
        }
        guard let man = men.first else { return false }
        let others = men.dropFirst()
        if covered(others, k, need, moves) { return true }   // without the first man
        return helps(man, k).contains { way in
            way.moves <= moves && way.covers & need != 0 && covered(others, k, need & ~way.covers, moves - way.moves)
        }
    }

    /// Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
    /// stand on a flight, with kingMoves moves left between them and the king; the other side has
    /// `moves`.
    private func closes(_ men: [Man], _ own: ArraySlice<Man>, _ k: Int, _ need: Int, _ kingMoves: Int, _ moves: Int) -> Bool {
        guard let man = own.first else { return covered(men[...], k, need, moves) }
        let others = own.dropFirst()
        if closes(men, others, k, need, kingMoves, moves) { return true }
        let d = distances(man)
        return net(k).enumerated().dropFirst().contains { i, sq in
            need >> i & 1 != 0 && d[sq] <= kingMoves && closes(men, others, k, need & ~(1 << i), kingMoves - d[sq], moves)
        }
    }

    private func mateInTime(_ men: [Man], _ whiteToMove: Bool, _ plies: Int) -> Bool {
        let first = whiteToMove != white                    // the side that mates is to move
        let moves = first ? (plies + 1) / 2 : plies / 2     // the moves it has
        let kingMoves = first ? moves - 1 : moves           // and the other side
        let others = men.filter { !Clock.isOwn($0.letter, white) }
        let own = men.filter { Clock.isOwn($0.letter, white) && Clock.kind($0.letter) != "k" }
        guard moves >= 1, let king = men.first(where: { $0.letter == (white ? "K" : "k") }) else { return false }
        let d = distances(king)
        return (0..<64).contains { k in
            d[k] <= kingMoves && !Clock.has(guarded(!white), k) &&
                closes(others, own[...], k, (1 << net(k).count) - 1, kingMoves - d[k], moves)
        }
    }
}
