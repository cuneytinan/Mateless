// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.

public enum Lock {
    // ==== 1. What the lock detector reads ====

    // What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
    public struct Pieces: Sendable {
        public var whitePawns: UInt64 = 0
        public var blackPawns: UInt64 = 0
        public var whiteKing: UInt64 = 0
        public var blackKing: UInt64 = 0
        public var whiteBishops: UInt64 = 0
        public var blackBishops: UInt64 = 0
        public var others: UInt64 = 0   // knights, rooks and queens of both sides
        public var enPassant = false   // the side to move can capture en passant

        public init() { }
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static func cannotBeMated(_ p: Pieces, white: Bool) -> Bool {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK) != 0
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static func neverMated(_ p: Pieces) -> Int {
        return provenSides(p, ASK_BOTH)
    }

    /// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
    public static func fromFen(_ fen: String) -> Pieces {
        var p = Pieces(), text = Array(fen.utf8)
        let n = text.count
        text.withUnsafeMutableBufferPointer { b in if let a = b.baseAddress { readPieces(&p, a, n) } }
        return p
    }
}

private typealias Pieces = Lock.Pieces

/// n numbers in a row, all `value`.
private func allocate<T>(_ n: Int, _ value: T) -> UnsafeMutablePointer<T> {
    let a = UnsafeMutablePointer<T>.allocate(capacity: n)
    a.initialize(repeating: value, count: n)
    return a
}

/// These numbers in a row, for good.
private func table<T>(_ values: [T]) -> UnsafePointer<T> {
    let a = allocate(values.count, values[0])
    for i in 0..<values.count { a[i] = values[i] }
    return UnsafePointer(a)
}

// ==== 2. Bitboards ====

private let ALL: UInt64 = 0xFFFFFFFFFFFFFFFF
private let FILE_A: UInt64 = 0x0101010101010101
private let FILE_H: UInt64 = 0x8080808080808080
private let RANK_1: UInt64 = 0xFF
private let RANK_8: UInt64 = 0xFF00000000000000
private let DARK_SQUARES: UInt64 = 0xAA55AA55AA55AA55   // a1 is dark
@inline(__always)
private func bit(_ sq: Int) -> UInt64 {
    return UInt64(truncatingIfNeeded: 1) &<< UInt64(truncatingIfNeeded: sq)
}

@inline(__always)
private func several(_ w: UInt64) -> Bool {
    return (w & (w &- 1)) != 0
}

// The two squares beside every square of the set.
@inline(__always)
private func sideways(_ w: UInt64) -> UInt64 {
    return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H)
}

@inline(__always)
private func north(_ w: UInt64) -> UInt64 {
    return w << 8
}

@inline(__always)
private func south(_ w: UInt64) -> UInt64 {
    return w >> 8
}

// Every square of the set and its eight neighbours.
@inline(__always)
private func zone(_ w: UInt64) -> UInt64 {
    let v = w | (w << 8) | (w >> 8)
    return v | sideways(v)
}

// The four diagonal neighbours of every square of the set.
@inline(__always)
private func diagonal(_ w: UInt64) -> UInt64 {
    return sideways((w << 8) | (w >> 8))
}

// ==== 3. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
private let ASK_WHITE = 1
private let ASK_BLACK = 2
private let ASK_BOTH = 3

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
private struct Census {
    public var wp: UInt64 = 0
    public var bp: UInt64 = 0
    public var wk: UInt64 = 0
    public var bk: UInt64 = 0
    public var wb: UInt64 = 0
    public var bb: UInt64 = 0
    public var wTwin: UInt64 = 0
    public var bTwin: UInt64 = 0
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
private struct Reach {
    public var wCone: UInt64 = 0
    public var bCone: UInt64 = 0
    public var wKing: UInt64 = 0
    public var bKing: UInt64 = 0
    public var wBish: UInt64 = 0
    public var bBish: UInt64 = 0
    public var boxed: UInt64 = 0
}

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
@inline(__always)
private func fillNorth(_ g: UInt64, _ p: UInt64) -> UInt64 {
    let a = g | (p & (g << 8))
    let q = p & (p << 8)
    let b = a | (q & (a << 16))
    let r = q & (q << 16)
    return b | (r & (b << 32))
}

@inline(__always)
private func fillSouth(_ g: UInt64, _ p: UInt64) -> UInt64 {
    let a = g | (p & (g >> 8))
    let q = p & (p >> 8)
    let b = a | (q & (a >> 16))
    let r = q & (q >> 16)
    return b | (r & (b >> 32))
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
@inline(__always)
private func takesSouth(_ t: UInt64, _ wall: UInt64) -> UInt64 {
    return t | south(fillSouth(t & ~wall, ~wall))
}

@inline(__always)
private func takesNorth(_ t: UInt64, _ wall: UInt64) -> UInt64 {
    return t | north(fillNorth(t & ~wall, ~wall))
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
@inline(__always)
private func twinSquares(_ b: UInt64) -> UInt64 {
    let dark = b & DARK_SQUARES
    let light = b & ~DARK_SQUARES
    return (several(dark) ? ~DARK_SQUARES : 0) | (several(light) ? DARK_SQUARES : 0)
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
@inline(__always)
private func netCatches(_ hits: UInt64, _ king: UInt64, _ bishops: UInt64, _ cone: UInt64, _ mater: UInt64, _ boxed: UInt64, _ twins: UInt64) -> Bool {
    let free = ~(cone | boxed | zone(mater) | hits)
    let spare = free & ~bishops
    let two = (north(free) | south(free)) & sideways(free) & ~twins
    return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0
}

// Of the sides in ask, those whose king the net can catch.
@inline(__always)
private func netLeaksTo(_ c: inout Census, _ s: inout Reach, _ ask: Int) -> Int {
    var leaks = 0
    if (ask & ASK_WHITE) != 0 {
        let hits = diagonal(s.bBish) | sideways(south(s.bCone))
        if netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin) {
            leaks |= ASK_WHITE
        }
    }
    if (ask & ASK_BLACK) != 0 {
        let hits = diagonal(s.wBish) | sideways(north(s.wCone))
        if netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin) {
            leaks |= ASK_BLACK
        }
    }
    return leaks
}

// Can a pawn promote, or a pawn capture a pawn?
@inline(__always)
private func pawnsBreak(_ wCone: UInt64, _ bCone: UInt64) -> Bool {
    return ((wCone & RANK_8) | (bCone & RANK_1) | (north(sideways(wCone)) & bCone)) != 0
}

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
private func lockLevel(_ c: inout Census, _ out_: inout Reach) -> Bool {
    let wp = c.wp
    let bp = c.bp
    if pawnsBreak(fillNorth(wp, ~(bp & ~c.wk)), fillSouth(bp, ~(wp & ~c.bk))) {
        return false
    }
    var wFixed = wp
    var bFixed = bp
    var wKing = c.wk
    var bKing = c.bk
    var wTake = c.wk
    var bTake = c.bk
    var wWall = ALL
    var bWall = ALL
    var changed = true
    while changed {
        let wWallBefore = wWall
        let bWallBefore = bWall
        wWall = wp & ~bTake
        bWall = bp & ~wTake
        let wf = wFixed & wWall & south(bWall | wFixed)
        let bf = bFixed & bWall & north(wWall | bFixed)
        if wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed {
            break
        }
        var w = wKing
        var b = bKing
        let wOpen = ~(wf | sideways(south(bf)))
        let bOpen = ~(bf | sideways(north(wf)))
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        let wEast = wOpen & ~FILE_A
        let wWest = wOpen & ~FILE_H
        let bEast = bOpen & ~FILE_A
        let bWest = bOpen & ~FILE_H
        var wSeen: UInt64 = 0
        var bSeen: UInt64 = 0
        while ((w ^ wSeen) | (b ^ bSeen)) != 0 {
            var v = w | (w << 8) | (w >> 8)
            var u = b | (b << 8) | (b >> 8)
            wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
            bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
            v = wSeen | (wSeen << 8) | (wSeen >> 8)
            u = bSeen | (bSeen << 8) | (bSeen >> 8)
            w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
            b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
        }
        let bt = takesSouth(bTake | b, bWall)
        let wt = takesNorth(wTake | w, wWall)
        changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
        wFixed = wf
        bFixed = bf
        wKing = w
        bKing = b
        wTake = wt
        bTake = bt
    }
    let wCone = fillNorth(wp, ~bWall)
    let bCone = fillSouth(bp, ~wWall)
    var wBish = c.wb
    var bBish = c.bb
    if pawnsBreak(wCone, bCone) {
        return false
    }
    if (wBish | bBish) != 0 {
        let open = ~(wFixed | bFixed)
        // and both sides' bishops
        let openEast = open & ~FILE_A
        let openWest = open & ~FILE_H
        var wbSeen: UInt64 = 0
        var bbSeen: UInt64 = 0
        while ((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0 {
            var v = (wBish << 8) | (wBish >> 8)
            var u = (bBish << 8) | (bBish >> 8)
            wbSeen = wBish | ((v << 1) & openEast) | ((v >> 1) & openWest)
            bbSeen = bBish | ((u << 1) & openEast) | ((u >> 1) & openWest)
            v = (wbSeen << 8) | (wbSeen >> 8)
            u = (bbSeen << 8) | (bbSeen >> 8)
            wBish = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest)
            bBish = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest)
        }
        if ((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0 {
            return false   // a bishop meets a pawn's path
        }
    }
    out_.wCone = wCone
    out_.bCone = bCone
    out_.wKing = wKing
    out_.bKing = bKing
    out_.wBish = wBish
    out_.bBish = bBish
    out_.boxed = 0
    return true
}

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
private func lockCensus(_ c: inout Census, _ ask: Int) -> Int {
    if (c.wTwin | c.bTwin) != 0 {
        return 0
    }
    var s = Reach()
    if !lockLevel(&c, &s) {
        return 0
    }
    return ask & ~netLeaksTo(&c, &s, ask)
}

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
private func kingsStand(_ p: Pieces) -> Bool {
    if p.whiteKing == 0 || p.blackKing == 0 || several(p.whiteKing) || several(p.blackKing) {
        return false
    }
    return (zone(p.whiteKing) & p.blackKing) == 0
}

// Of the sides in ask, those the lock proves.
private func provenSides(_ p: Pieces, _ ask: Int) -> Int {
    if p.others != 0 || p.enPassant || !kingsStand(p) {
        return 0
    }
    var c = Census()
    c.wp = p.whitePawns
    c.bp = p.blackPawns
    c.wk = p.whiteKing
    c.bk = p.blackKing
    c.wb = p.whiteBishops
    c.bb = p.blackBishops
    c.wTwin = twinSquares(c.wb)
    c.bTwin = twinSquares(c.bb)
    return lockCensus(&c, ask)
}

// ==== 5. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
private func nextField(_ text: UnsafeMutablePointer<UInt8>, _ n: Int, _ i0: Int) -> Int {
    var i = i0
    while i < n && Int(text[i]) != 32 {
        i += 1
    }
    while i < n && Int(text[i]) == 32 {
        i += 1
    }
    return i
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
private let FEN_MAN: UnsafePointer<UInt8> = table([
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108,
    124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11,
    9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
])

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
private func readBoard(_ p: inout Pieces, _ text: UnsafeMutablePointer<UInt8>, _ n: Int) -> Int {
    let sets = allocate(13, UInt64(0))
    defer { sets.deallocate() }
    var i = 0
    var sq = 56
    var end = 64
    for k in 0..<13 {
        sets[k] = 0
    }
    while i < n && Int(text[i]) != 32 {
        let c = Int(text[i])
        i += 1
        if c == 47 {
            end -= 8
            sq = end - 8
            if end == 0 {
                break
            }
            continue
        }
        let man = c < 128 ? Int(FEN_MAN[c]) : 11
        if sq < end {
            sets[man & 15] |= bit(sq)
        }
        sq += (man >> 4) + 1
    }
    p.whitePawns = sets[0]
    p.blackPawns = sets[1]
    p.whiteKing = sets[2]
    p.blackKing = sets[3]
    p.whiteBishops = sets[4]
    p.blackBishops = sets[5]
    p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11]
    return nextField(text, n, i)
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
private func readFields(_ p: inout Pieces, _ text: UnsafeMutablePointer<UInt8>, _ n: Int, _ from: Int) {
    let white = from >= n || Int(text[from]) != 98
    var i = nextField(text, n, from)
    i = nextField(text, n, i)
    if i + 1 >= n {
        return
    }
    let targetFile = Int(text[i]) - 97
    let targetRank = Int(text[i + 1]) - 49
    if targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7 {
        return
    }
    let target = bit(8 * targetRank + targetFile)
    p.enPassant = (white ? sideways(south(target)) & p.whitePawns : sideways(north(target)) & p.blackPawns) != 0
}

private func readPieces(_ p: inout Pieces, _ text: UnsafeMutablePointer<UInt8>, _ n: Int) {
    let from = readBoard(&p, text, n)
    readFields(&p, text, n, from)
}
