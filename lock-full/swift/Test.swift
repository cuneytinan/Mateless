// Tests Lock.swift on ../positions.tsv: swiftc -O -o test Lock.swift Test.swift && ./test [positions.tsv]
import Foundation

@main
struct Test {
    static func main() throws {
        let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "../positions.tsv"
        var n = 0, bad = 0
        for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
            if line.hasPrefix("#") { continue }
            let fields = line.split(separator: "\t")
            let p = Lock.fromFen(String(fields[0]))
            let w = Lock.cannotBeMated(p, white: true), b = Lock.cannotBeMated(p, white: false)
            if w != (fields[1] == "1") || b != (fields[2] == "1") {
                bad += 1
                if bad <= 10 {
                    print("wrong: \(fields[0]) expected \(fields[1]) \(fields[2]) got \(w ? 1 : 0) \(b ? 1 : 0)")
                }
            }
            n += 1
        }
        print("swift: \(n) positions, \(bad) wrong")
        exit(bad > 0 ? 1 : 0)
    }
}
