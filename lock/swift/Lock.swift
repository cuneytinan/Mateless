/// Mateless's lock detector, in its simplest form.
///
/// Can a side never be mated? The lock detector answers yes when pawns, kings and bishops form a
/// structure that no series of legal moves can open (FIDE 5.2.2 dead position, 6.9 flag fall). It
/// reads bitboards only: it generates no move and searches nothing.
///
/// Each king's reach (every square it may ever stand on) is grown from its square, never onto a
/// square that a pawn which can never move attacks. The pawns that can never move are those
/// blocked by a wall: a pawn the other side can never take. The squares where a side may take a
/// pawn grow from its king's reach, and so on, until nothing changes. The structure leaks if a
/// pawn can promote or capture, a bishop can reach a pawn's path, or the king of the side asked
/// about can reach a square the other side attacks where it has no sure flight.
///
/// A knight, rook or queen on the board, two bishops of one side on squares of one colour, or a
/// possible en passant capture fails it at once. Sound, not complete: a structure it passes can
/// never be opened; one it fails may still be dead.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63. A set of squares (a bitboard) is a `UInt64`.
public enum Lock {
    private static let fileA: UInt64 = 0x0101010101010101
    private static let fileH: UInt64 = 0x8080808080808080
    private static let rank1: UInt64 = 0x00000000000000FF
    private static let rank8: UInt64 = 0xFF00000000000000
    private static let dark: UInt64 = 0xAA55AA55AA55AA55  // the dark squares; a1 is dark

    private static func north(_ s: UInt64) -> UInt64 { s << 8 }
    private static func south(_ s: UInt64) -> UInt64 { s >> 8 }
    private static func sideways(_ s: UInt64) -> UInt64 { ((s << 1) & ~fileA) | ((s >> 1) & ~fileH) }

    /// s and every square next to it
    private static func zone(_ s: UInt64) -> UInt64 {
        let v = s | north(s) | south(s)
        return v | sideways(v)
    }

    /// the squares diagonally next to s
    private static func diagonal(_ s: UInt64) -> UInt64 { sideways(north(s) | south(s)) }

    private static func count(_ s: UInt64) -> Int { s.nonzeroBitCount }

    /// Every square reachable from g by steps north through squares of p.
    private static func fillNorth(_ from: UInt64, _ through: UInt64) -> UInt64 {
        var g = from, p = through
        g |= p & (g << 8)
        p &= p << 8
        g |= p & (g << 16)
        p &= p << 16
        return g | (p & (g << 32))
    }

    /// Every square reachable from g by steps south through squares of p.
    private static func fillSouth(_ from: UInt64, _ through: UInt64) -> UInt64 {
        var g = from, p = through
        g |= p & (g >> 8)
        p &= p >> 8
        g |= p & (g >> 16)
        p &= p >> 16
        return g | (p & (g >> 32))
    }

    /// What the lock detector reads from a position.
    public struct Pieces: Sendable {
        public var whitePawns: UInt64 = 0, blackPawns: UInt64 = 0
        public var whiteKing: UInt64 = 0, blackKing: UInt64 = 0
        public var whiteBishops: UInt64 = 0, blackBishops: UInt64 = 0
        public var others: UInt64 = 0  // knights, rooks and queens of both sides
        public var enPassant = false  // the side to move can capture en passant

        public init() {}
    }

    /// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
    public static func fromFen(_ fen: String) -> Pieces {
        let fields = fen.split(separator: " ")
        var p = Pieces()
        var rank = 7, file = 0
        for c in fields[0] {
            if c == "/" {
                rank -= 1
                file = 0
                continue
            }
            if let empty = c.wholeNumberValue {
                file += empty
                continue
            }
            let sq: UInt64 = 1 << UInt64(8 * rank + file)
            file += 1
            switch c {
            case "P": p.whitePawns |= sq
            case "p": p.blackPawns |= sq
            case "K": p.whiteKing |= sq
            case "k": p.blackKing |= sq
            case "B": p.whiteBishops |= sq
            case "b": p.blackBishops |= sq
            default: p.others |= sq  // N R Q n r q
            }
        }
        let whiteToMove = fields.count < 2 || fields[1] == "w"
        if fields.count > 3, fields[3] != "-" {
            let ep = Array(fields[3].utf8)  // a1 is the bytes 97 and 49
            let target: UInt64 = 1 << (UInt64(ep[0]) - 97 + 8 * (UInt64(ep[1]) - 49))
            p.enPassant = whiteToMove
                ? sideways(south(target)) & p.whitePawns != 0
                : sideways(north(target)) & p.blackPawns != 0
        }
        return p
    }

    /// Two bishops on squares of one colour (only a promotion makes them).
    private static func twinBishops(_ b: UInt64) -> Bool {
        count(b & dark) > 1 || count(b & ~dark) > 1
    }

    /// Can White (`white` = true) or Black never be mated, by the lock detector?
    public static func cannotBeMated(_ p: Pieces, white: Bool) -> Bool {
        if p.others != 0 || p.enPassant { return false }
        if twinBishops(p.whiteBishops) || twinBishops(p.blackBishops) { return false }
        return !leaks(p, white)
    }

    /// Does the structure leak to the king asked about?
    private static func leaks(_ p: Pieces, _ white: Bool) -> Bool {
        let wp = p.whitePawns, bp = p.blackPawns, wk = p.whiteKing, bk = p.blackKing

        // Quick: the pawns' paths against the first walls already show a promotion or a capture.
        var wCone = fillNorth(wp, ~(bp & ~wk))
        var bCone = fillSouth(bp, ~(wp & ~bk))
        if (wCone & rank8) | (bCone & rank1) | (north(sideways(wCone)) & bCone) != 0 { return true }

        // The cycle: walls -> pawns that can never move -> king reaches -> capture squares -> walls.
        var wFixed = wp, bFixed = bp  // pawns that can never move      (shrink)
        var wKing = wk, bKing = bk  // squares each king may reach    (grow)
        var wTake = wk, bTake = bk  // squares where a side may take an enemy pawn (grow)
        var wWall = ~UInt64(0), bWall = ~UInt64(0)  // pawns the other side can never take
        while true {
            let lastWWall = wWall, lastBWall = bWall
            wWall = wp & ~bTake
            bWall = bp & ~wTake
            let newWFixed = wFixed & wWall & south(bWall | wFixed)
            let newBFixed = bFixed & bWall & north(wWall | bFixed)
            if wWall == lastWWall && bWall == lastBWall && newWFixed == wFixed && newBFixed == bFixed {
                break
            }
            // Both kings' reaches, flooded: never onto a fixed pawn or a square it attacks.
            let wMask = ~(newWFixed | sideways(south(newBFixed)))
            let bMask = ~(newBFixed | sideways(north(newWFixed)))
            var newWKing = wKing, newBKing = bKing
            while true {
                let a = newWKing | (zone(newWKing) & wMask)
                let d = newBKing | (zone(newBKing) & bMask)
                if a == newWKing && d == newBKing { break }
                newWKing = a
                newBKing = d
            }
            // A side may take a pawn where its king goes, and on any square a pawn may walk into.
            var t = bTake | newBKing
            let newBTake = t | south(fillSouth(t & ~bWall, ~bWall))
            t = wTake | newWKing
            let newWTake = t | north(fillNorth(t & ~wWall, ~wWall))
            let changed =
                newWFixed != wFixed || newBFixed != bFixed || newWKing != wKing
                || newBKing != bKing || newWTake != wTake || newBTake != bTake
            wFixed = newWFixed
            bFixed = newBFixed
            wKing = newWKing
            bKing = newBKing
            wTake = newWTake
            bTake = newBTake
            if !changed { break }
        }

        // The pawns' cones: every square they may still reach.
        wCone = fillNorth(wp, ~bWall)
        bCone = fillSouth(bp, ~wWall)
        if (wCone & rank8) | (bCone & rank1) != 0 { return true }  // a pawn can promote
        if north(sideways(wCone)) & bCone != 0 { return true }  // a pawn can capture
        // The bishops' reaches: every square they may reach, around the fixed pawns.
        var wBish = p.whiteBishops, bBish = p.blackBishops
        let open = ~(wFixed | bFixed)
        while true {
            let a = wBish | (diagonal(wBish) & open)
            let d = bBish | (diagonal(bBish) & open)
            if a == wBish && d == bBish { break }
            wBish = a
            bBish = d
        }
        // a bishop meets a pawn's path
        if (diagonal(wBish) & bCone) | (diagonal(bBish) & wCone) != 0 { return true }

        // The mating net: can the other side's pawns and bishops catch the king asked about?
        let attack: UInt64, reach: UInt64, free: UInt64, spare: UInt64
        if white {
            attack = diagonal(bBish) | sideways(south(bCone))
            reach = wKing
            free = ~(wCone | zone(bKing) | attack)  // never occupied, attacked or next to the mater
            spare = free & ~wBish  // ... nor reached by the king's own bishops
        } else {
            attack = diagonal(wBish) | sideways(north(wCone))
            reach = bKing
            free = ~(bCone | zone(wKing) | attack)
            spare = free & ~bBish
        }
        // A king next to a spare square, or with free squares beside it both ways, always has a flight.
        let beside = sideways(spare) | north(spare) | south(spare)
        let flight = beside | ((north(free) | south(free)) & sideways(free))
        return attack & reach & ~flight != 0
    }
}
