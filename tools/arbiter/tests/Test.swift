// Tests Mateless.swift on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   swiftc -O -o test Mateless.swift Test.swift && ./test [the folder of the three files]
import Foundation

@main
struct Test {
    static func main() throws {
        let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".."
        var wrong = 0
        let search = newSearch()

        /// One answer against the file's.
        func check(_ fen: String, _ what: String, _ expected: String, _ got: String) {
            if expected == got { return }
            wrong += 1
            if wrong <= 10 { print("wrong: \(fen): \(what): expected \(expected), got \(got)") }
        }

        /// The lines of a file that are not comments, cut at their tabs.
        func lines(_ name: String) throws -> [[String]] {
            try String(contentsOfFile: folder + "/" + name, encoding: .utf8).split(separator: "\n")
                .filter { !$0.hasPrefix("#") }
                .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        }

        /// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
        func readAs(_ p: Position) -> String {
            let upper = Array("ABCDEFGH"), lower = Array("abcdefgh")
            let rooks = (0..<4).filter { p.castling >> $0 & 1 != 0 }.map { ($0 < 2 ? upper : lower)[Int(p.castlingRook[$0]) % 8] }
            let ep = p.enPassant == NO_SQUARE ? "-" : "\(lower[p.enPassant % 8])\(p.enPassant / 8 + 1)"
            return "\(rooks.isEmpty ? "-" : String(rooks)) \(ep) \(p.halfmove)"
        }

        func proofAs(_ proof: Proof) -> String {
            if proof.proven != (proof.reason <= RULES) { return "proven and reason disagree" }
            return "\(REASON_NAMES[proof.reason]) \(proof.moves)"
        }

        /// Plays the move the file writes as e2e4 or e7e8q.
        func play(_ g: Game, _ m: Substring) -> Bool {
            let c = Array(m.unicodeScalars)
            let square = { (i: Int) in Int(c[i].value) - 97 + 8 * (Int(c[i + 1].value) - 49) }
            let promotion = c.count < 5 ? 0 : ["q": QUEEN, "r": ROOK, "b": BISHOP, "n": KNIGHT][c[4]]!
            return gamePlay(g, square(0), square(2), promotion)
        }

        let positions = try lines("positions.tsv")
        for f in positions {
            do {
                let p = try readFen(f[0], strict: f[1].hasPrefix("strict"))
                check(f[0], "read", f[2], readAs(p))
                if f.count > 3 {
@FULL@                    // "loose 150": asked under the 75-move rule
                    let moveRule = f[1].split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
@END@                    check(f[0], "White", f[3], proofAs(cannotBeMated(search, p, true@RULE@)))
                    check(f[0], "Black", f[4], proofAs(cannotBeMated(search, p, false@RULE@)))
                }
            } catch let refusal as FenError {
                check(f[0], "read", f[2], refusal.description)
            }
        }

        let games = try lines("games.tsv")
        for f in games {
            let g = newGame(try readFen(f[0]), fiftyMoves: f[1].hasPrefix("50"), threefold: f[1].hasSuffix("3"))
            if gamePlay(g, 0, 0, 0) { check(f[0], "a1a1", "refused", "played") }
            var reps = "\(g.repetitions)", claims = gameCanClaim(g) ? "1" : "0"
            for m in f[2].split(separator: " ") where m != "-" {
                if !play(g, m) { check(f[0], "move", String(m), "not legal"); break }
                reps += "\(g.repetitions)"
                claims += gameCanClaim(g) ? "1" : "0"
            }
            let moves = UnsafeMutablePointer<Int>.allocate(capacity: MAX_MOVES)
            defer { moves.deallocate() }
            if g.result != ONGOING, legalMoves(g.position, moves) > 0, gamePlay(g, moves[0] & 63, moves[0] >> 6 & 63, 0) {
                check(f[0], "a move after the end", "refused", "played")
            }
            check(f[0], "repetitions", f[3], reps)
            check(f[0], "claims", f[4], claims)
            check(f[0], "result", f[5], RESULT_NAMES[g.result])
            check(f[0], "White down at", f[6], "\(g.whiteDownAt)")
            check(f[0], "Black down at", f[7], "\(g.blackDownAt)")
            check(f[0], "White's flag falls", f[8], RESULT_NAMES[gameVerdict(g, true, false)])
            check(f[0], "Black resigns", f[9], RESULT_NAMES[gameVerdict(g, false, true)])
        }

        let perfts = try lines("perft.tsv")
        for f in perfts { check(f[0], "perft", f[2], "\(perft(try readFen(f[0], strict: false), Int(f[1])!))") }

        print("swift: \(positions.count) positions, \(games.count) games, \(perfts.count) perfts, \(wrong) wrong")
        exit(wrong > 0 ? 1 : 0)
    }
}
