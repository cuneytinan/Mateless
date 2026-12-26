// Tests Arbiter.swift on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   swiftc -O -o test Lock.swift Clock.swift Arbiter.swift Test.swift && ./test [the folder of the three files]
import Foundation

@main
struct Test {
    static func main() throws {
        let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".."
        var wrong = 0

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
        func readAs(_ p: Arbiter.Position) -> String {
            let upper = Array("ABCDEFGH"), lower = Array("abcdefgh")
            let rooks = p.rooks.enumerated().compactMap { i, sq in sq.map { (i < 2 ? upper : lower)[$0 % 8] } }
            let ep = p.enPassant.map { "\(lower[$0 % 8])\($0 / 8 + 1)" } ?? "-"
            return "\(rooks.isEmpty ? "-" : String(rooks)) \(ep) \(p.halfmove)"
        }

        func proofAs(_ proof: Arbiter.Proof) -> String {
            if proof.proven == [.mate, .horizon, .budget].contains(proof.reason) { return "proven and reason disagree" }
            return "\(proof.reason.rawValue) \(proof.nodes)"
        }

        func readMove(_ m: Substring) -> Arbiter.Move {
            let c = Array(m.unicodeScalars)
            let square = { (i: Int) in Int(c[i].value) - 97 + 8 * (Int(c[i + 1].value) - 49) }
            return Arbiter.Move(from: square(0), to: square(2), promotion: c.count > 4 ? c[4] : nil)
        }

        let positions = try lines("positions.tsv")
        for f in positions {
            do {
                let p = try Arbiter.readFen(f[0], strict: f[1].hasPrefix("strict"))
                check(f[0], "read", f[2], readAs(p))
                if f.count > 3 {
                    // "loose 150": asked under the 75-move rule
                    let moveRule = f[1].split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
                    check(f[0], "White", f[3], proofAs(Arbiter.cannotBeMated(p, white: true, moveRule: moveRule)))
                    check(f[0], "Black", f[4], proofAs(Arbiter.cannotBeMated(p, white: false, moveRule: moveRule)))
                }
            } catch let refusal as Arbiter.Refusal {
                check(f[0], "read", f[2], refusal.rawValue)
            }
        }

        let games = try lines("games.tsv")
        for f in games {
            var g = Arbiter.Game(try Arbiter.readFen(f[0]), fiftyMoves: f[1].hasPrefix("50"), threefold: f[1].hasSuffix("3"))
            if g.play(Arbiter.Move(from: 0, to: 0)) { check(f[0], "a1a1", "refused", "played") }
            var reps = "\(g.repetitions)", claims = g.canClaim ? "1" : "0"
            for m in f[2].split(separator: " ") where m != "-" {
                if !g.play(readMove(m)) { check(f[0], "move", String(m), "not legal"); break }
                reps += "\(g.repetitions)"
                claims += g.canClaim ? "1" : "0"
            }
            if g.result != .ongoing, let m = Arbiter.legalMoves(g.position).first, g.play(m) {
                check(f[0], "a move after the end", "refused", "played")
            }
            check(f[0], "repetitions", f[3], reps)
            check(f[0], "claims", f[4], claims)
            check(f[0], "result", f[5], g.result.rawValue)
            check(f[0], "White down at", f[6], "\(g.whiteDownAt ?? -1)")
            check(f[0], "Black down at", f[7], "\(g.blackDownAt ?? -1)")
            check(f[0], "White's flag falls", f[8], g.verdict(white: true).rawValue)
            check(f[0], "Black resigns", f[9], g.verdict(white: false, resigns: true).rawValue)
        }

        let perfts = try lines("perft.tsv")
        for f in perfts { check(f[0], "perft", f[2], "\(Arbiter.perft(try Arbiter.readFen(f[0], strict: false), depth: Int(f[1])!))") }

        print("swift: \(positions.count) positions, \(games.count) games, \(perfts.count) perfts, \(wrong) wrong")
        exit(wrong > 0 ? 1 : 0)
    }
}
