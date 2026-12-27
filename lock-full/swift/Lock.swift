// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.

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
        public var whiteKnights: UInt64 = 0
        public var blackKnights: UInt64 = 0
        public var whiteRooks: UInt64 = 0
        public var blackRooks: UInt64 = 0
        public var whiteQueens: UInt64 = 0
        public var blackQueens: UInt64 = 0
        public var whiteToMove = false
        public var enPassant = false   // the side to move can capture en passant
        public var whiteCastles = false   // White has a castling right (its king and that rook in place)
        public var blackCastles = false

        public init() { }
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static func cannotBeMated(_ p: Pieces, white: Bool) -> Bool {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK, true, true) != 0
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static func neverMated(_ p: Pieces) -> Int {
        return provenSides(p, ASK_BOTH, true, true)
    }

    // Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    // stalemated flagged side.
    public static func locked(_ p: Pieces, white: Bool) -> Bool {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK, true, false) != 0
    }

    public static func stalematedFlagged(_ p: Pieces, white: Bool) -> Bool {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK, false, true) != 0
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

// ==== 2. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
private let BLACK = 0
private let WHITE = 8
private let PAWN = 1
private let KING = 2
private let QUEEN = 3
private let KNIGHT = 4
private let ROOK = 5
private let BISHOP = 6
private let NO_SQUARE = -1

// ==== 3. Bitboards ====

private let ALL: UInt64 = 0xFFFFFFFFFFFFFFFF
private let FILE_A: UInt64 = 0x0101010101010101
private let FILE_H: UInt64 = 0x8080808080808080
private let FILE_AB: UInt64 = 0x0303030303030303
private let FILE_GH: UInt64 = 0xC0C0C0C0C0C0C0C0
private let RANK_1: UInt64 = 0xFF
private let RANK_3: UInt64 = 0x0000000000FF0000
private let RANK_6: UInt64 = 0x0000FF0000000000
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
private func sideways2(_ w: UInt64) -> UInt64 {
    return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH)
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

// What pawns attack: White's north, Black's south.
@inline(__always)
private func pawnHits(_ p: UInt64, _ white: Bool) -> UInt64 {
    return white ? sideways(p << 8) : sideways(p >> 8)
}

// One step the way a side's pawns go.
@inline(__always)
private func ahead(_ p: UInt64, _ white: Bool) -> UInt64 {
    return white ? p << 8 : p >> 8
}

// The squares a knight and a king step to.
private let knightFrom: UnsafePointer<UInt64> = table([
    0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
    0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
    0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
    0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
    0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
    0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
    0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
    0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
    0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
    0x5088008850000000, 0xA0100010A0000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
    0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, 0x8800885000000000, 0x100010A000000000,
    0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
    0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000
])
private let kingFrom: UnsafePointer<UInt64> = table([
    0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
    0x0000000000007050, 0x000000000000E0A0, 0x000000000000C040, 0x0000000000030203, 0x0000000000070507,
    0x00000000000E0A0E, 0x00000000001C141C, 0x0000000000382838, 0x0000000000705070, 0x0000000000E0A0E0,
    0x0000000000C040C0, 0x0000000003020300, 0x0000000007050700, 0x000000000E0A0E00, 0x000000001C141C00,
    0x0000000038283800, 0x0000000070507000, 0x00000000E0A0E000, 0x00000000C040C000, 0x0000000302030000,
    0x0000000705070000, 0x0000000E0A0E0000, 0x0000001C141C0000, 0x0000003828380000, 0x0000007050700000,
    0x000000E0A0E00000, 0x000000C040C00000, 0x0000030203000000, 0x0000070507000000, 0x00000E0A0E000000,
    0x00001C141C000000, 0x0000382838000000, 0x0000705070000000, 0x0000E0A0E0000000, 0x0000C040C0000000,
    0x0003020300000000, 0x0007050700000000, 0x000E0A0E00000000, 0x001C141C00000000, 0x0038283800000000,
    0x0070507000000000, 0x00E0A0E000000000, 0x00C040C000000000, 0x0302030000000000, 0x0705070000000000,
    0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, 0xE0A0E00000000000,
    0xC040C00000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
    0x2838000000000000, 0x5070000000000000, 0xA0E0000000000000, 0x40C0000000000000
])

// Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
private func bishopsSee(_ from: UInt64, _ occ: UInt64) -> UInt64 {
    let open = ~occ
    var seen: UInt64 = 0
    var ne = from
    var nw = from
    var se = from
    var sw = from
    while (ne | nw | se | sw) != 0 {
        ne = (ne << 9) & ~FILE_A
        nw = (nw << 7) & ~FILE_H
        se = (se >> 7) & ~FILE_A
        sw = (sw >> 9) & ~FILE_H
        seen |= ne | nw | se | sw
        ne &= open
        nw &= open
        se &= open
        sw &= open
    }
    return seen
}

private func rooksSee(_ from: UInt64, _ occ: UInt64) -> UInt64 {
    let open = ~occ
    var seen: UInt64 = 0
    var n = from
    var s = from
    var e = from
    var w = from
    while (n | s | e | w) != 0 {
        n = n << 8
        s = s >> 8
        e = (e << 1) & ~FILE_A
        w = (w >> 1) & ~FILE_H
        seen |= n | s | e | w
        n &= open
        s &= open
        e &= open
        w &= open
    }
    return seen
}

private func bishopFrom(_ sq: Int, _ occ: UInt64) -> UInt64 {
    return bishopsSee(bit(sq), occ)
}

private func rookFrom(_ sq: Int, _ occ: UInt64) -> UInt64 {
    return rooksSee(bit(sq), occ)
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
private func slidersOn(_ sq: Int, _ occ: UInt64, _ bishops: UInt64, _ rooks: UInt64) -> UInt64 {
    var seen: UInt64 = 0
    if bishops != 0 {
        seen = bishopFrom(sq, occ) & bishops
    }
    if rooks != 0 {
        seen |= rookFrom(sq, occ) & rooks
    }
    return seen
}

private func snipersOn(_ sq: Int, _ bishops: UInt64, _ rooks: UInt64) -> UInt64 {
    return slidersOn(sq, 0, bishops, rooks)
}

// The squares strictly between a and b on one line, and the whole line through them.
private func squaresBetween(_ a: Int, _ b: Int) -> UInt64 {
    let slant = bishopFrom(a, bit(b))
    if (slant & bit(b)) != 0 {
        return slant & bishopFrom(b, bit(a))
    }
    return rookFrom(a, bit(b)) & rookFrom(b, bit(a))
}

private func lineThrough(_ a: Int, _ b: Int) -> UInt64 {
    let slant = bishopFrom(a, 0)
    return ((slant & bit(b)) != 0 ? slant & bishopFrom(b, 0) : rookFrom(a, 0) & rookFrom(b, 0)) | bit(a) | bit(b)
}

// ==== 4. Attacks ====

// Every square colour `by` attacks, or defends, with the board occupied as occ.
private func attacksOf(_ bb: UnsafeMutablePointer<UInt64>, _ by: Int, _ occ: UInt64) -> UInt64 {
    var a = pawnHits(bb[by | PAWN], by == WHITE) | kingFrom[bb[by | KING].trailingZeroBitCount]
    let n = bb[by | KNIGHT]
    if n != 0 {
        let one = sideways(n)
        let two = sideways2(n)
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
    }
    let r = bb[by | ROOK] | bb[by | QUEEN]
    let b = bb[by | BISHOP] | bb[by | QUEEN]
    if r != 0 {
        a |= rooksSee(r, occ)
    }
    if b != 0 {
        a |= bishopsSee(b, occ)
    }
    return a
}

// ==== 5. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
private let ASK_WHITE = 1
private let ASK_BLACK = 2
private let ASK_BOTH = 3
@inline(__always)
private func askBit(_ colour: Int) -> Int {
    return colour == WHITE ? ASK_WHITE : ASK_BLACK
}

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
    public var side = 0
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

@inline(__always)
private func takeCensus(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ c: inout Census) {
    c.side = side
    c.wp = b[WHITE | PAWN]
    c.bp = b[BLACK | PAWN]
    c.wk = b[WHITE | KING]
    c.bk = b[BLACK | KING]
    c.wb = b[WHITE | BISHOP]
    c.bb = b[BLACK | BISHOP]
    c.wTwin = twinSquares(c.wb)
    c.bTwin = twinSquares(c.bb)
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

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
private func diagonalMeets(_ from: Int, _ block: UInt64, _ squares: UInt64) -> Bool {
    return (bishopFrom(from, block) & squares) != 0
}

private func stalemateGuard(_ taken0: UInt64, _ reach: UInt64, _ shut: UInt64, _ enemyKing: UInt64, _ enemyBishops: Bool, _ block: UInt64) -> UInt64 {
    var taken = taken0
    var guard_: UInt64 = 0
    while taken != 0 {
        let sq = taken.trailingZeroBitCount
        let pawn = bit(sq)
        let near = kingFrom[sq]
        let from = near & enemyKing
        var kings = reach & ~(near | pawn)
        let closed = shut | near | pawn
        var held = true
        taken &= taken &- 1
        while kings != 0 && held {
            let k = kings.trailingZeroBitCount
            kings &= kings &- 1
            if (kingFrom[k] & ~closed) != 0 {
                held = false
            } else if enemyBishops && diagonalMeets(k, block | pawn, from) {
                held = false
            }
        }
        if held {
            guard_ |= pawn
        }
    }
    return guard_
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
@inline(__always)
private func checkSeed(_ c: inout Census) -> UInt64 {
    let white = c.side == WHITE
    let king = white ? c.wk : c.bk
    let enemy = white ? c.bk : c.wk
    let own = white ? c.wp : c.bp
    let pawns = white ? c.bp : c.wp
    if (c.wb | c.bb) != 0 {
        return king
    }
    let checking = pawnHits(king, white) & pawns
    if checking == 0 {
        return king
    }
    let steps = kingFrom[king.trailingZeroBitCount] & ~own & ~pawnHits(pawns, !white) & ~kingFrom[enemy.trailingZeroBitCount]
    if steps == 0 || (pawnHits(checking, !white) & own) != 0 {
        return king
    }
    return steps
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
private func lockLevel(_ c: inout Census, _ frozen: UInt64, _ out_: inout Reach) -> Bool {
    let wp = c.wp
    let bp = c.bp
    let wk = c.wk
    let bk = c.bk
    let whiteFrozen = frozen == wk
    let blackFrozen = frozen == bk
    if pawnsBreak(fillNorth(wp, ~((bp & ~wk) | frozen)), fillSouth(bp, ~((wp & ~bk) | frozen))) {
        return false
    }
    let nearWhite = whiteFrozen ? zone(wk) : 0
    let nearBlack = blackFrozen ? zone(bk) : 0
    let wSeed = frozen == 0 && c.side == WHITE ? checkSeed(&c) : wk
    let bSeed = frozen == 0 && c.side == BLACK ? checkSeed(&c) : bk
    var wFixed = wp
    var bFixed = bp
    var wKing = wSeed
    var bKing = bSeed
    var wTake = wSeed
    var bTake = bSeed
    var wWall = ALL
    var bWall = ALL
    var wGuard = ALL
    var bGuard = ALL
    var changed = true
    while changed {
        let wWallBefore = wWall
        let bWallBefore = bWall
        wWall = (wp & ~(bTake & ~wGuard)) | frozen
        bWall = (bp & ~(wTake & ~bGuard)) | frozen
        let wf = wFixed & wWall & south(bWall | wFixed)
        let bf = bFixed & bWall & north(wWall | bFixed)
        if wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed {
            break
        }
        let bHits = sideways(south(bf))
        let wHits = sideways(north(wf))
        var w = wKing
        var b = bKing
        let wOpen = ~(wf | bHits | nearBlack)
        let bOpen = ~(bf | wHits | nearWhite)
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
        if (whiteFrozen && w != wk) || (blackFrozen && b != bk) {
            return false   // the frozen king can move
        }
        let bt = takesSouth(bTake | b, bWall)
        let wt = takesNorth(wTake | w, wWall)
        let block = wf | bf
        let wTaken = wp & bt & wf
        let bTaken = bp & wt & bf
        var wg: UInt64 = 0
        var bg: UInt64 = 0
        if c.wb == 0 && wTaken != 0 && wp == wf {
            wg = stalemateGuard(wTaken, w, wf | bHits, b, c.bb != 0, block)
        }
        if c.bb == 0 && bTaken != 0 && bp == bf {
            bg = stalemateGuard(bTaken, b, bf | wHits, w, c.wb != 0, block)
        }
        changed = wg != wGuard || bg != bGuard || wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
        wFixed = wf
        bFixed = bf
        wKing = w
        bKing = b
        wTake = wt
        bTake = bt
        wGuard = wg
        bGuard = bg
    }
    if (wGuard | bGuard) != 0 {   // a king that takes a guarded pawn ends the game: its reach stops there
        let wOpen = ~(wFixed | sideways(south(bFixed)) | nearBlack | (bp & bGuard))
        let bOpen = ~(bFixed | sideways(north(wFixed)) | nearWhite | (wp & wGuard))
        wKing = wSeed
        bKing = bSeed
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        let wEast = wOpen & ~FILE_A
        let wWest = wOpen & ~FILE_H
        let bEast = bOpen & ~FILE_A
        let bWest = bOpen & ~FILE_H
        var wSeen: UInt64 = 0
        var bSeen: UInt64 = 0
        while ((wKing ^ wSeen) | (bKing ^ bSeen)) != 0 {
            var v = wKing | (wKing << 8) | (wKing >> 8)
            var u = bKing | (bKing << 8) | (bKing >> 8)
            wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
            bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
            v = wSeen | (wSeen << 8) | (wSeen >> 8)
            u = bSeen | (bSeen << 8) | (bSeen >> 8)
            wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
            bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
        }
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

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
private let MAX_PAIRS = 3

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
private struct Family {
    public var wp: UInt64 = 0
    public var bp: UInt64 = 0
    public var wall: UInt64 = 0
    public var wKing: UInt64 = 0
    public var bKing: UInt64 = 0
    public var wTake: UInt64 = 0
    public var bTake: UInt64 = 0
    public var wBish: UInt64 = 0
    public var bBish: UInt64 = 0
    public var wCone: UInt64 = 0
    public var bCone: UInt64 = 0
    public var wFixed: UInt64 = 0
    public var bFixed: UInt64 = 0
}

// lockLevel on a family, in place.
private func familyLevel(_ c: inout Census, _ g: inout Family, _ frozen: UInt64) -> Bool {
    let wp = g.wp
    let bp = g.bp
    let wk = c.wk
    let bk = c.bk
    let wall = g.wall | frozen
    let whiteFrozen = frozen == wk
    let blackFrozen = frozen == bk
    let nearWhite = whiteFrozen ? zone(wk) : 0
    let nearBlack = blackFrozen ? zone(bk) : 0
    if pawnsBreak(fillNorth(wp, ~((bp & ~g.wTake) | wall)), fillSouth(bp, ~((wp & ~g.bTake) | wall))) {
        return false
    }
    var wFixed = wp
    var bFixed = bp
    var wKing = g.wKing
    var bKing = g.bKing
    var wTake = g.wTake
    var bTake = g.bTake
    var wWall = ALL
    var bWall = ALL
    var changed = true
    while changed {
        let wWallBefore = wWall
        let bWallBefore = bWall
        wWall = (wp & ~bTake) | wall
        bWall = (bp & ~wTake) | wall
        let wf = wFixed & wWall & south(bWall | wFixed)
        let bf = bFixed & bWall & north(wWall | bFixed)
        if wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed {
            break
        }
        var w = wKing
        var b = bKing
        let wOpen = ~(wf | sideways(south(bf)) | nearBlack)
        let bOpen = ~(bf | sideways(north(wf)) | nearWhite)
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
        if (whiteFrozen && w != wk) || (blackFrozen && b != bk) {
            return false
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
    var wBish = g.wBish
    var bBish = g.bBish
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
            return false
        }
    }
    g.wKing = wKing
    g.bKing = bKing
    g.wTake = wTake
    g.bTake = bTake
    g.wBish = wBish
    g.bBish = bBish
    g.wCone = wCone
    g.bCone = bCone
    g.wFixed = wFixed
    g.bFixed = bFixed
    return true
}

// A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
// that have not moved; they must be fixed.
private func familyProves(_ c: inout Census, _ g: inout Family, _ frozen: UInt64, _ held: UInt64, _ ask: Int) -> Int {
    if !familyLevel(&c, &g, frozen) {
        return 0
    }
    if (held & ~(g.wFixed | g.bFixed)) != 0 {
        return 0
    }
    var s = Reach()
    s.wCone = g.wCone
    s.bCone = g.bCone
    s.wKing = g.wKing
    s.bKing = g.bKing
    s.wBish = g.wBish
    s.bBish = g.bBish
    s.boxed = 0
    return ask & ~netLeaksTo(&c, &s, ask)
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
private let POWER_OF_3: [UInt8] = [
    1, 3, 9, 27
]
private func familiesProve(_ c: inout Census, _ first: inout Family, _ gaps0: UInt64, _ k: Int, _ frozen: UInt64, _ ask0: Int) -> Int {
    var gaps = gaps0
    var ask = ask0
    // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    let sets = allocate(162, UInt64(0))
    defer { sets.deallocate() }
    let gap = allocate(3, UInt64(0))
    defer { gap.deallocate() }
    for i in 0..<k {
        gap[i] = bit(gaps.trailingZeroBitCount)
        gaps &= gaps &- 1
    }
    sets[0] = first.wKing
    sets[1] = first.bKing
    sets[2] = first.wTake
    sets[3] = first.bTake
    sets[4] = first.wBish
    sets[5] = first.bBish
    for f in 1..<Int(POWER_OF_3[k]) {
        if ask == 0 {
            return 0
        }
        var g = Family()
        g.wp = c.wp
        g.bp = c.bp
        g.wall = 0
        g.wKing = 0
        g.bKing = 0
        g.wTake = 0
        g.bTake = 0
        g.wBish = 0
        g.bBish = 0
        var held: UInt64 = 0
        var rest = f
        for i in 0..<k {
            let state = rest % 3
            let pawn = state == 1 ? south(gap[i]) : north(gap[i])
            rest /= 3
            if state == 0 {
                g.wall |= gap[i]
                held |= south(gap[i]) | north(gap[i])
                continue
            }
            if state == 1 {
                g.wp = (g.wp & ~pawn) | gap[i]
            } else {
                g.bp = (g.bp & ~pawn) | gap[i]
            }
            let from = 6 * (f - state * Int(POWER_OF_3[i]))
            g.wKing |= sets[from] & ~gap[i]
            g.bKing |= sets[from + 1] & ~gap[i]
            g.wTake |= sets[from + 2]
            g.bTake |= sets[from + 3]
            g.wBish |= sets[from + 4] & ~gap[i]
            g.bBish |= sets[from + 5] & ~gap[i]
        }
        ask = familyProves(&c, &g, frozen, held, ask)
        sets[6 * f] = g.wKing
        sets[6 * f + 1] = g.bKing
        sets[6 * f + 2] = g.wTake
        sets[6 * f + 3] = g.bTake
        sets[6 * f + 4] = g.wBish
        sets[6 * f + 5] = g.bBish
    }
    return ask
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
private func pairsLevel(_ c: inout Census, _ gaps: UInt64, _ k: Int, _ frozen: UInt64, _ ask: Int) -> Int {
    var rest = ask
    var proven = 0
    var s = Reach()
    if k <= MAX_PAIRS {
        var g = Family()
        g.wp = c.wp
        g.bp = c.bp
        g.wall = gaps
        g.wKing = c.wk
        g.bKing = c.bk
        g.wTake = c.wk
        g.bTake = c.bk
        g.wBish = c.wb
        g.bBish = c.bb
        if !familyLevel(&c, &g, frozen) {
            return 0
        }
        s.wCone = g.wCone
        s.bCone = g.bCone
        s.wKing = g.wKing
        s.bKing = g.bKing
        s.wBish = g.wBish
        s.bBish = g.bBish
        s.boxed = 0
        if ((south(gaps) | north(gaps)) & ~(g.wFixed | g.bFixed)) == 0 {
            rest = ask & ~netLeaksTo(&c, &s, ask)
            if rest != 0 {
                proven = familiesProve(&c, &g, gaps, k, frozen, rest)
            }
        }
        rest &= ~proven
    }
    if rest != 0 && lockLevel(&c, frozen, &s) {
        proven |= rest & ~netLeaksTo(&c, &s, rest)
    }
    return proven
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
private struct Boxes {
    public var wx: UInt64 = 0
    public var bx: UInt64 = 0
    public var wSteps: UInt64 = 0
    public var bSteps: UInt64 = 0
    public var wkHolds = false
    public var bkHolds = false
}

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
private func boxedSteps(_ knights0: UInt64, _ rooks: UInt64, _ queens: UInt64, _ own: UInt64) -> UInt64 {
    var knights = knights0
    let straight = rooks | queens
    var steps = sideways(straight) | north(straight) | south(straight) | diagonal(queens)
    if (steps & ~own) != 0 {
        return 0
    }
    while knights != 0 {
        steps |= knightFrom[knights.trailingZeroBitCount]
        knights &= knights &- 1
    }
    return (steps & ~own) != 0 ? 0 : steps
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
private func stillBishops(_ b: UInt64, _ held: UInt64, _ enemyReach: UInt64) -> UInt64 {
    var still = b & ~enemyReach
    var last: UInt64 = 0
    while still != last {
        var m = still
        last = still
        while m != 0 {
            let one = bit(m.trailingZeroBitCount)
            m &= m &- 1
            if (diagonal(one) & ~(held | last)) != 0 {
                still &= ~one
            }
        }
    }
    return still
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
private func boxedLevel(_ c: inout Census, _ x: inout Boxes, _ frozen: UInt64, _ out_: inout Reach) -> Bool {
    let wp = c.wp
    let bp = c.bp
    let wk = c.wk
    let bk = c.bk
    let wx = x.wx
    let bx = x.bx
    let whiteFrozen = frozen == wk
    let blackFrozen = frozen == bk
    let nearWhite = whiteFrozen ? zone(wk) : 0
    let nearBlack = blackFrozen ? zone(bk) : 0
    var wCone = wp
    var bCone = bp
    var wFixed = wp
    var bFixed = bp
    var wKing = wk
    var bKing = bk
    var wBish = c.wb
    var bBish = c.bb
    var wTake = wk
    var bTake = bk
    var changed = true
    while changed {
        let wBoxed = wx & ~(bKing | bBish)
        let bBoxed = bx & ~(wKing | wBish)
        let walls = frozen | wBoxed | bBoxed
        let wWall = (wp & ~bTake) | walls
        let bWall = (bp & ~wTake) | walls
        let wf = wFixed & wWall & south(bWall | wFixed)
        let bf = bFixed & bWall & north(wWall | bFixed)
        let wc = fillNorth(wCone, ~bWall)
        let bc = fillSouth(bCone, ~wWall)
        let wStill = stillBishops(c.wb, wf | wBoxed, bKing | bBish)
        let bStill = stillBishops(c.bb, bf | bBoxed, wKing | wBish)
        var w = wKing
        var b = bKing
        var wb = wBish
        var bb = bBish
        let open = ~(wf | bf)
        let wOpen = ~(wf | sideways(south(bf)) | nearBlack | wBoxed | wStill)
        let bOpen = ~(bf | sideways(north(wf)) | nearWhite | bBoxed | bStill)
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
        // and both sides' bishops
        let openEast = open & ~FILE_A
        let openWest = open & ~FILE_H
        var wbSeen: UInt64 = 0
        var bbSeen: UInt64 = 0
        while ((wb ^ wbSeen) | (bb ^ bbSeen)) != 0 {
            var v = (wb << 8) | (wb >> 8)
            var u = (bb << 8) | (bb >> 8)
            wbSeen = wb | ((v << 1) & openEast) | ((v >> 1) & openWest)
            bbSeen = bb | ((u << 1) & openEast) | ((u >> 1) & openWest)
            v = (wbSeen << 8) | (wbSeen >> 8)
            u = (bbSeen << 8) | (bbSeen >> 8)
            wb = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest)
            bb = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest)
        }
        let bt = takesSouth(bTake | b, bWall)
        let wt = takesNorth(wTake | w, wWall)
        changed = wc != wCone || bc != bCone || wf != wFixed || bf != bFixed || w != wKing || b != bKing || wb != wBish || bb != bBish || bt != bTake || wt != wTake
        wCone = wc
        bCone = bc
        wFixed = wf
        bFixed = bf
        wKing = w
        bKing = b
        wBish = wb
        bBish = bb
        wTake = wt
        bTake = bt
    }
    let wLast = wx & ~(bKing | bBish)
    let bLast = bx & ~(wKing | wBish)
    if pawnsBreak(wCone, bCone) {
        return false
    }
    if ((north(sideways(wCone)) & bx) | (south(sideways(bCone)) & wx)) != 0 {
        return false   // a pawn can take one
    }
    if (whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk) {
        return false
    }
    if ((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0 {
        return false
    }
    // does every step square stay held?
    let wHeld = wFixed | wLast | stillBishops(c.wb, wFixed | wLast, bKing | bBish) | (whiteFrozen && x.wkHolds ? wk : 0)
    let bHeld = bFixed | bLast | stillBishops(c.bb, bFixed | bLast, wKing | wBish) | (blackFrozen && x.bkHolds ? bk : 0)
    if ((x.wSteps & ~wHeld) | (x.bSteps & ~bHeld)) != 0 {
        return false
    }
    out_.wCone = wCone
    out_.bCone = bCone
    out_.wKing = wKing
    out_.bKing = bKing
    out_.wBish = wBish
    out_.bBish = bBish
    out_.boxed = wx | bx
    return true
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
private func rookOrQueenFree(_ b: UnsafeMutablePointer<UInt64>) -> Bool {
    let w = b[WHITE | ROOK] | b[WHITE | QUEEN]
    let v = b[BLACK | ROOK] | b[BLACK | QUEEN]
    return ((sideways(w) & ~b[WHITE]) | (sideways(v) & ~b[BLACK])) != 0
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
private func boxedTest(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ castling: Int, _ ask: Int) -> Int {
    let wk = b[WHITE | KING]
    let bk = b[BLACK | KING]
    let none: UInt64 = 0
    var x = Boxes()
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN]
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    x.wkHolds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & bit(6)) >> 1) | ((wk & bit(2)) << 1))) == 0
    x.bkHolds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & bit(62)) >> 1) | ((bk & bit(58)) << 1))) == 0
    x.wSteps = boxedSteps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wkHolds ? none : wk))
    if x.wx != 0 && x.wSteps == 0 {
        return 0
    }
    x.bSteps = boxedSteps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bkHolds ? none : bk))
    if x.bx != 0 && x.bSteps == 0 {
        return 0
    }
    var c = Census()
    takeCensus(b, side, &c)
    let held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp))
    var open = ask
    var s = Reach()
    for i in 0..<3 {
        if open == 0 {
            break
        }
        let frozen = i == 0 ? 0 : i == 1 ? wk : bk
        let own = i == 1 ? x.wx | c.wb : x.bx | c.bb
        if frozen != 0 && (kingFrom[frozen.trailingZeroBitCount] & ~(held | own)) != 0 {
            continue
        }
        if boxedLevel(&c, &x, frozen, &s) {
            open = netLeaksTo(&c, &s, open)
        }
    }
    return ask & ~open
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
private func materStuck(_ b: UnsafeMutablePointer<UInt64>, _ flagged: Int) -> Bool {
    let mater = flagged ^ WHITE
    let white = flagged == WHITE
    let pawns = b[flagged | PAWN]
    let king = b[flagged | KING]
    let enemyPawns = b[mater | PAWN]
    let enemyKing = b[mater | KING]
    let occ = pawns | king | enemyPawns | enemyKing
    let up = ahead(pawns, white)
    let enemyUp = ahead(enemyPawns, !white)
    if (enemyUp & ~occ) != 0 && (up & ~occ) != 0 {
        return false
    }
    let hits = pawnHits(pawns, white)
    let enemyHits = pawnHits(enemyPawns, !white)
    if (hits & (enemyPawns | enemyKing)) != 0 {
        return false   // a capture is left
    }
    let one = up & ~occ
    let two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
    let pushes = one | two
    let near = kingFrom[enemyKing.trailingZeroBitCount]
    let steps = kingFrom[king.trailingZeroBitCount] & ~pawns & ~enemyHits & ~near
    let check = (king & enemyHits) != 0
    if check && steps == 0 {
        return false   // mated now
    }
    let stays = pushes != 0 && !check   // a pawn moves instead: the king stays
    if steps == 0 && !stays {
        return true   // stalemate now
    }
    var covered = stays ? kingFrom[king.trailingZeroBitCount] : ALL   // next to the king wherever it goes
    var m = steps
    while m != 0 {
        covered &= kingFrom[m.trailingZeroBitCount]
        m &= m &- 1
    }
    if (enemyUp & ~(pawns | enemyPawns | enemyKing | (steps == 0 ? king : 0))) != 0 {
        return false   // a pawn may be freed
    }
    if (enemyHits & pawns) != 0 {
        return false   // or take one
    }
    let blocked = pawns & ahead(up & occ, !white)   // these pawns keep their attacks
    if (near & ~(enemyPawns | pawnHits(blocked, white) | covered)) != 0 {
        return false
    }
    if (pushes & (enemyHits | near)) != 0 {
        return false   // a push opens a capture
    }
    return (two & sideways(enemyPawns)) == 0   // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
private func forcedStep(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ after: UnsafeMutablePointer<UInt64>) -> Bool {
    let them = side ^ WHITE
    let white = side == WHITE
    let king = b[side | KING]
    let own = b[side | PAWN]
    let enemies = b[them | PAWN]
    let checking = pawnHits(king, white) & enemies
    let step = kingFrom[king.trailingZeroBitCount] & ~own & ~pawnHits(enemies, !white) & ~kingFrom[b[them | KING].trailingZeroBitCount]
    if step == 0 || several(step) || (pawnHits(checking, !white) & own) != 0 {
        return false
    }
    for i in 0..<16 {
        after[i] = b[i]
    }
    after[side | KING] = step
    after[side] = (b[side] & ~king) | step
    after[them | PAWN] = enemies & ~step
    after[them] = b[them] & ~step
    return true
}

// One level: of the sides in open, those it leaves open.
@inline(__always)
private func oneLevel(_ c: inout Census, _ gaps: UInt64, _ frozen: UInt64, _ open: Int) -> Int {
    if gaps != 0 {
        return open & ~pairsLevel(&c, gaps, gaps.nonzeroBitCount, frozen, open)
    }
    var s = Reach()
    if !lockLevel(&c, frozen, &s) {
        return open
    }
    return netLeaksTo(&c, &s, open)
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
private func simpleTest(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ ask: Int) -> Int {
    var c = Census()
    takeCensus(b, side, &c)
    let gaps = north(c.wp) & south(c.bp) & ~(c.wp | c.bp)
    var open = oneLevel(&c, gaps, 0, ask)
    if open != 0 {
        let held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp))
        if (kingFrom[c.wk.trailingZeroBitCount] & ~held) == 0 {
            open = oneLevel(&c, gaps, c.wk, open)
        }
        if open != 0 && (kingFrom[c.bk.trailingZeroBitCount] & ~held) == 0 {
            open = oneLevel(&c, gaps, c.bk, open)
        }
        if (open & askBit(side)) != 0 && (c.wb | c.bb) == 0 && materStuck(b, side) {
            open &= ~askBit(side)
        }
    }
    return ask & ~open
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
private func lockBoard(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ castling: Int, _ ask: Int) -> Int {
    let bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP]
    let simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops
    if (b[WHITE] | b[BLACK]) != simple {
        return rookOrQueenFree(b) ? 0 : boxedTest(b, side, castling, ask)
    }
    if bishops == 0 && (pawnHits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0 {
        let after = allocate(16, UInt64(0))
        defer { after.deallocate() }
        if forcedStep(b, side, after) {
            return simpleTest(after, side ^ WHITE, ask)
        }
    }
    return simpleTest(b, side, ask)
}

// ==== 6. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
private func canMove(_ b: UnsafeMutablePointer<UInt64>, _ mover: Int, _ enPassant: Int) -> Bool {
    let other = mover ^ WHITE
    let white = mover == WHITE
    var pawns = b[mover | PAWN]
    let king = b[mover | KING]
    let occ = b[WHITE] | b[BLACK]
    let k = king.trailingZeroBitCount
    let steps = kingFrom[k] & ~b[mover]
    if steps != 0 && (steps & ~attacksOf(b, other, occ & ~king)) != 0 {
        return true
    }
    if pawns == 0 {
        return false
    }
    let bishops = b[other | BISHOP] | b[other | QUEEN]
    let rooks = b[other | ROOK] | b[other | QUEEN]
    let checking = (pawnHits(king, white) & b[other | PAWN]) | (knightFrom[k] & b[other | KNIGHT]) | slidersOn(k, occ, bishops, rooks)
    if several(checking) {
        return false
    }
    let evade = checking == 0 ? ALL : squaresBetween(k, checking.trailingZeroBitCount) | checking
    var pinned: UInt64 = 0
    var snipers = snipersOn(k, bishops, rooks)
    while snipers != 0 {
        let onLine = squaresBetween(k, snipers.trailingZeroBitCount) & occ
        snipers &= snipers &- 1
        if onLine != 0 && !several(onLine) {
            pinned |= onLine & pawns
        }
    }
    let passant = enPassant < 64 ? bit(enPassant) : 0
    while pawns != 0 {
        let from = pawns.trailingZeroBitCount
        let pawn = bit(from)
        let one = ahead(pawn, white) & ~occ
        let two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
        let hits = pawnHits(pawn, white)
        let line = (pinned & pawn) != 0 ? lineThrough(k, from) : ALL
        let capture = hits & passant & line
        pawns &= pawns &- 1
        if ((one | two | (hits & b[other])) & line & evade) != 0 {
            return true
        }
        // an en passant capture answers the check of the pawn it takes too
        if capture != 0 && (checking == 0 || ((ahead(capture, !white) & checking) | (evade & capture)) != 0) {
            return true
        }
    }
    return false
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
private func leavesAMove(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ from: Int, _ to: Int, _ kind: Int, _ now: Int, _ two: Bool, _ enPassant: Bool, _ quiet: Bool) -> Bool {
    let mater = side ^ WHITE
    let after = allocate(16, UInt64(0))
    defer { after.deallocate() }
    let t = bit(to)
    let taken = enPassant ? ahead(t, mater == WHITE) : t & b[mater]
    for i in 0..<16 {
        after[i] = b[i]
    }
    after[side | kind] ^= bit(from)
    after[side] ^= bit(from) | t
    after[mater | PAWN] &= ~taken
    after[mater] &= ~taken
    after[side | now] |= t
    if canMove(after, mater, two ? (from + to) >> 1 : 64) {
        return true
    }
    return quiet && (attacksOf(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
private let PIECE_KINDS: [UInt8] = [
    UInt8(KNIGHT), UInt8(BISHOP), UInt8(ROOK), UInt8(QUEEN)
]
private func everyMoveSticks(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ castling: Int, _ enPassant: Int, _ quiet: Bool, _ noneIsRight: Bool) -> Bool {
    let mater = side ^ WHITE
    let white = side == WHITE
    let enemyPawns = b[mater | PAWN]
    let enemyKing = b[mater | KING]
    let own = b[side]
    let king = b[side | KING]
    let occ = b[WHITE] | b[BLACK]
    if b[mater] != (enemyPawns | enemyKing) {
        return false
    }
    if (castling & (white ? 3 : 12)) != 0 {
        return false
    }
    let enemyHits = pawnHits(enemyPawns, !white)
    if !quiet && (several(ahead(enemyPawns, !white) & ~occ) || several(enemyHits & own)) {
        return false
    }
    let checking = pawnHits(king, white) & enemyPawns
    let check = checking != 0
    let twice = several(checking)
    var any = false
    if twice && !quiet {
        return false
    }
    let allowed = !check ? ALL : twice ? 0 : checking   // in check: the king's steps, and taking the checking pawn
    let k = king.trailingZeroBitCount
    var targets = kingFrom[k] & ~own & ~enemyHits & ~kingFrom[enemyKing.trailingZeroBitCount]
    while targets != 0 {
        any = true
        if leavesAMove(b, side, k, targets.trailingZeroBitCount, KING, KING, false, false, quiet) {
            return false
        }
        targets &= targets &- 1
    }
    for i in 0..<4 {
        let kind = Int(PIECE_KINDS[i])
        var pieces = b[side | kind]
        while pieces != 0 {
            let from = pieces.trailingZeroBitCount
            pieces &= pieces &- 1
            targets = 0
            if kind == KNIGHT {
                targets = knightFrom[from]
            }
            if kind == BISHOP || kind == QUEEN {
                targets |= bishopFrom(from, occ)
            }
            if kind == ROOK || kind == QUEEN {
                targets |= rookFrom(from, occ)
            }
            targets &= ~own & allowed
            while targets != 0 {
                any = true
                if leavesAMove(b, side, from, targets.trailingZeroBitCount, kind, kind, false, false, quiet) {
                    return false
                }
                targets &= targets &- 1
            }
        }
    }
    var passant = enPassant == NO_SQUARE ? 0 : bit(enPassant)
    var pawns = b[side | PAWN]
    if check && (twice || (ahead(passant, !white) & checking) == 0) {
        passant = 0
    }
    while pawns != 0 {
        let from = pawns.trailingZeroBitCount
        let hits = pawnHits(bit(from), white)
        let one = check ? 0 : ahead(bit(from), white) & ~occ
        let two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
        pawns &= pawns &- 1
        targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
        while targets != 0 {
            let to = targets.trailingZeroBitCount
            any = true
            targets &= targets &- 1
            if to < 8 || to > 55 {
                for i in 0..<4 {
                    if leavesAMove(b, side, from, to, PAWN, Int(PIECE_KINDS[i]), false, false, quiet) {
                        return false
                    }
                }
            } else if leavesAMove(b, side, from, to, PAWN, PAWN, (two & bit(to)) != 0, (hits & passant & bit(to)) != 0, quiet) {
                return false
            }
        }
    }
    return any || (quiet ? noneIsRight : !check)
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
private func onlyMove(_ b: UnsafeMutablePointer<UInt64>, _ side: Int) -> Int {
    let other = side ^ WHITE
    var move = -1
    let white = side == WHITE
    var pawns = b[side | PAWN]
    let king = b[side | KING]
    let occ = b[WHITE] | b[BLACK]
    let k = king.trailingZeroBitCount
    var steps = kingFrom[k] & ~b[side]
    if steps != 0 {
        steps &= ~attacksOf(b, other, occ & ~king)
    }
    if several(steps) {
        return -1
    }
    if steps != 0 {
        move = k | (steps.trailingZeroBitCount << 6)
    }
    let bishops = b[other | BISHOP] | b[other | QUEEN]
    let rooks = b[other | ROOK] | b[other | QUEEN]
    let checking = (pawnHits(king, white) & b[other | PAWN]) | (knightFrom[k] & b[other | KNIGHT]) | slidersOn(k, occ, bishops, rooks)
    if several(checking) {
        return move
    }
    let evade = checking == 0 ? ALL : squaresBetween(k, checking.trailingZeroBitCount) | checking
    var pinned: UInt64 = 0
    var snipers = snipersOn(k, bishops, rooks)
    while snipers != 0 {
        let onLine = squaresBetween(k, snipers.trailingZeroBitCount) & occ
        snipers &= snipers &- 1
        if onLine != 0 && !several(onLine) {
            pinned |= onLine & pawns
        }
    }
    while pawns != 0 {
        let from = pawns.trailingZeroBitCount
        let pawn = bit(from)
        let one = ahead(pawn, white) & ~occ
        let two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ
        var targets = (one | two | (pawnHits(pawn, white) & b[other])) & evade
        pawns &= pawns &- 1
        if (pinned & pawn) != 0 {
            targets &= lineThrough(k, from)
        }
        if targets == 0 {
            continue
        }
        if move >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0 {
            return -1   // a promotion is four moves
        }
        move = from | (targets.trailingZeroBitCount << 6)
    }
    return move
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
private func stalematedOn(_ b: UnsafeMutablePointer<UInt64>, _ side: Int, _ castling: Int, _ flagged: Int) -> Bool {
    let mater = flagged ^ WHITE
    if b[flagged] != (b[flagged | PAWN] | b[flagged | KING]) {
        return false
    }
    if (b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0 {
        return false
    }
    if side == mater {
        return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false)
    }
    let move = onlyMove(b, flagged)
    if move < 0 {
        return false
    }
    let from = move & 63
    let to = move >> 6
    let f = bit(from)
    let t = bit(to)
    let after = allocate(16, UInt64(0))
    defer { after.deallocate() }
    for i in 0..<16 {
        after[i] = b[i]
    }
    after[mater | PAWN] &= ~t
    after[mater | BISHOP] &= ~t
    after[mater] &= ~t
    after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t
    after[flagged] ^= f | t
    let two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16)
    return everyMoveSticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true)
}

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
private func kingsStand(_ p: Pieces) -> Bool {
    if p.whiteKing == 0 || p.blackKing == 0 || several(p.whiteKing) || several(p.blackKing) {
        return false
    }
    return (zone(p.whiteKing) & p.blackKing) == 0
}

// The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
private func writeBoards(_ p: Pieces, _ b: UnsafeMutablePointer<UInt64>) {
    b[WHITE | PAWN] = p.whitePawns
    b[BLACK | PAWN] = p.blackPawns
    b[WHITE | KING] = p.whiteKing
    b[BLACK | KING] = p.blackKing
    b[WHITE | BISHOP] = p.whiteBishops
    b[BLACK | BISHOP] = p.blackBishops
    b[WHITE | KNIGHT] = p.whiteKnights
    b[BLACK | KNIGHT] = p.blackKnights
    b[WHITE | ROOK] = p.whiteRooks
    b[BLACK | ROOK] = p.blackRooks
    b[WHITE | QUEEN] = p.whiteQueens
    b[BLACK | QUEEN] = p.blackQueens
    b[WHITE] = p.whitePawns | p.whiteKing | p.whiteBishops | p.whiteKnights | p.whiteRooks | p.whiteQueens
    b[BLACK] = p.blackPawns | p.blackKing | p.blackBishops | p.blackKnights | p.blackRooks | p.blackQueens
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
private func provenSides(_ p: Pieces, _ ask: Int, _ locks: Bool, _ stalemates: Bool) -> Int {
    if p.enPassant || !kingsStand(p) {
        return 0
    }
    let b = allocate(16, UInt64(0))
    defer { b.deallocate() }
    writeBoards(p, b)
    let side = p.whiteToMove ? WHITE : BLACK
    let castling = (p.whiteCastles ? 3 : 0) | (p.blackCastles ? 12 : 0)
    var proven = locks ? lockBoard(b, side, castling, ask) : 0
    if stalemates {
        if (ask & ~proven & ASK_WHITE) != 0 && stalematedOn(b, side, castling, WHITE) {
            proven |= ASK_WHITE
        }
        if (ask & ~proven & ASK_BLACK) != 0 && stalematedOn(b, side, castling, BLACK) {
            proven |= ASK_BLACK
        }
    }
    return proven
}

// ==== 8. A FEN's pieces ====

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

// A letter of the castling field: does it name a right whose king and rook stand in place?
private func rightStands(_ p: Pieces, _ c: Int, _ white: Bool) -> Bool {
    let king = white ? p.whiteKing & RANK_1 : p.blackKing & RANK_8
    var rooks = white ? p.whiteRooks & RANK_1 : p.blackRooks & RANK_8
    if king == 0 {
        return false
    }
    let up = white ? c : c - 32
    let kingFile = king.trailingZeroBitCount & 7
    while rooks != 0 {
        let file = rooks.trailingZeroBitCount & 7
        rooks &= rooks &- 1
        if up == 75 && file > kingFile {
            return true
        }
        if up == 81 && file < kingFile {
            return true
        }
        if up != 75 && up != 81 && file == up - 65 && file != kingFile {
            return true
        }
    }
    return false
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
    p.whiteKnights = sets[6]
    p.blackKnights = sets[7]
    p.whiteRooks = sets[8]
    p.blackRooks = sets[9]
    p.whiteQueens = sets[10]
    p.blackQueens = sets[11]
    return nextField(text, n, i)
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
private func readFields(_ p: inout Pieces, _ text: UnsafeMutablePointer<UInt8>, _ n: Int, _ from: Int) {
    let white = from >= n || Int(text[from]) != 98
    var i = nextField(text, n, from)
    p.whiteToMove = white
    while i < n && Int(text[i]) != 32 {
        let c = Int(text[i])
        i += 1
        if c >= 65 && c <= 90 && rightStands(p, c, true) {
            p.whiteCastles = true
        }
        if c >= 97 && c <= 122 && rightStands(p, c, false) {
            p.blackCastles = true
        }
    }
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
