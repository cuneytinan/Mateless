// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A UInt64 is a set of squares, bit 0 = a1.

/// n numbers in a row, all `value`.
private func allocate<T>(_ n: Int, _ value: T) -> UnsafeMutablePointer<T> {
    let a = UnsafeMutablePointer<T>.allocate(capacity: n)
    a.initialize(repeating: value, count: n)
    return a
}

/// The same numbers with room for n.
private func enlarge<T>(_ a: UnsafeMutablePointer<T>, _ old: Int, _ n: Int, _ value: T) -> UnsafeMutablePointer<T> {
    let b = allocate(n, value)
    b.update(from: a, count: old)
    a.deallocate()
    return b
}

// ==== 1. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
public let BLACK = 0
public let WHITE = 8
public let PAWN = 1
public let KING = 2
public let QUEEN = 3
public let KNIGHT = 4
public let ROOK = 5
public let BISHOP = 6
public let NO_SQUARE = -1
public let MAX_MOVES = 256

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
public let FLAG_CASTLE = 1
public let FLAG_EN_PASSANT = 2
public let FLAG_DOUBLE = 4
public let FLAG_PROMOTION = 8
private let PROMOTIONS: [UInt8] = [
    UInt8(QUEEN), UInt8(ROOK), UInt8(BISHOP), UInt8(KNIGHT)
]

// ==== 2. Bitboards ====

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

// The tables, filled once by buildTables.
private var knightFrom: UnsafeMutablePointer<UInt64>! = nil
private var kingFrom: UnsafeMutablePointer<UInt64>! = nil
private var whitePawnFrom: UnsafeMutablePointer<UInt64>! = nil
private var blackPawnFrom: UnsafeMutablePointer<UInt64>! = nil
private var between: UnsafeMutablePointer<UInt64>! = nil   // [a << 6 | b]: the squares strictly between a and b on one line
private var lineOf: UnsafeMutablePointer<UInt64>! = nil   // the whole line through a and b
private var rookMask: UnsafeMutablePointer<UInt64>! = nil
private var bishopMask: UnsafeMutablePointer<UInt64>! = nil
private var rookShift: UnsafeMutablePointer<Int>! = nil
private var bishopShift: UnsafeMutablePointer<Int>! = nil
private var rookAt: UnsafeMutablePointer<Int>! = nil
private var bishopAt: UnsafeMutablePointer<Int>! = nil
private var sliderFrom: UnsafeMutablePointer<UInt64>! = nil   // the magic bitboards' attack sets, rooks and bishops
private var rookOpen: UnsafeMutablePointer<UInt64>! = nil   // on an empty board
private var bishopOpen: UnsafeMutablePointer<UInt64>! = nil
private var bitsIn: UnsafeMutablePointer<UInt8>! = nil   // how many bits a number below 512 has
private var tablesBuilt = false

// Magic numbers, found once by random search; building the tables checks every one of them.
private var ROOK_MAGIC: UnsafeMutablePointer<UInt64>! = nil
private let ROOK_MAGIC_VALUES: [UInt64] = [
    0x1080004008801020, 0x0840092002C03000, 0x1900200010400900, 0x0880100008000480, 0x4200100420080200,
    0x8100020100080400, 0x0200040110886200, 0x0200008040220411, 0x0404800084400220, 0x0000401000402000,
    0x0086001081220440, 0x0408800800100280, 0x000A001201040820, 0x8848800200840080, 0x4001000100040200,
    0x0442000102105084, 0x9080010020804100, 0x0040404000201009, 0x0000808010002009, 0x2200090021D00100,
    0x0008008008040080, 0x0004004002010040, 0x0011040008015042, 0x00000A0001768104, 0x0000800080204009,
    0x2010004140002001, 0x9800200280100080, 0x1000100080080080, 0x0442000A00049020, 0x2100040080020080,
    0x0800120400900148, 0x0010040A00128541, 0x2800804000800030, 0x1010002000400041, 0x4000200011004100,
    0x0610008410800800, 0x0400802402800800, 0xC100020080800400, 0x0002000802000401, 0x0182085882000401,
    0x0220204000808000, 0x2860100040024022, 0x0001002004110040, 0x99101042000A0020, 0x0004080004008080,
    0x0010040002008080, 0x2012004881020004, 0x8300842444820011, 0x0088403882010200, 0x0820400080210100,
    0x0110910040A00300, 0x0801100280080480, 0x0242009008200600, 0x1002000489500200, 0x0040800200010080,
    0x0091800041000080, 0x0000209300488001, 0x04C1002414824001, 0x020020000B001041, 0x7000100004200901,
    0x8002002004100802, 0x30010002084C0007, 0x0888221800813004, 0x4000002840840112
]
private var BISHOP_MAGIC: UnsafeMutablePointer<UInt64>! = nil
private let BISHOP_MAGIC_VALUES: [UInt64] = [
    0xA010041108003100, 0x006082020A002900, 0x6810010619200000, 0x08281A0520000408, 0x0001104001000400,
    0x0018901008048400, 0x00040A0210245280, 0x000200210808A402, 0x9140048410821200, 0x0800091010820041,
    0x20504804832202C0, 0x0100091401081000, 0x8021011140000012, 0x0810020804450400, 0x208B0542109008A2,
    0x0080084A08040204, 0x0040E2A80811244C, 0x2505022008008108, 0x0430220100420040, 0x010A040420220040,
    0x1105000290400000, 0x0093001200822120, 0x4000A62048043004, 0x280120048A015004, 0x006090002A020814,
    0x44042000240800D0, 0x01102800040A4400, 0x1004080080220040, 0x0001001011004024, 0x0010044000805040,
    0x0914041200820100, 0x0004821012821480, 0x0024040500C05021, 0x0088611002080200, 0x0116080A00040020,
    0x4000020080080080, 0x2450450140840040, 0x0000880201484100, 0x0222020404020092, 0x8081110600002E00,
    0x2842101105000801, 0x1100809008001025, 0x00020202221C0400, 0x0422014022009020, 0x0210046102100C00,
    0xC004008082029102, 0x00AA461801101200, 0x0404080080201108, 0x020542108C205002, 0x0410544804100100,
    0x0040910841100000, 0x0400200042021100, 0x00004204850400C0, 0x0200100410A42102, 0x1040020801210102,
    0x0805040410420000, 0x2884804130100200, 0x800C262201242000, 0x1058000194108800, 0x0014221054420204,
    0x0104000012A02200, 0x0200881003300100, 0x0140400202840100, 0x0402020801010201
]
@inline(__always)
private func rookFrom(_ sq: Int, _ occ: UInt64) -> UInt64 {
    return sliderFrom[rookAt[sq] + Int(truncatingIfNeeded: ((occ & rookMask[sq]) &* ROOK_MAGIC[sq]) &>> UInt64(truncatingIfNeeded: rookShift[sq]))]
}

@inline(__always)
private func bishopFrom(_ sq: Int, _ occ: UInt64) -> UInt64 {
    return sliderFrom[bishopAt[sq] + Int(truncatingIfNeeded: ((occ & bishopMask[sq]) &* BISHOP_MAGIC[sq]) &>> UInt64(truncatingIfNeeded: bishopShift[sq]))]
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
@inline(__always)
private func slidersOn(_ sq: Int, _ occ: UInt64, _ bishops: UInt64, _ rooks: UInt64) -> UInt64 {
    return (bishopFrom(sq, occ) & bishops) | (rookFrom(sq, occ) & rooks)
}

@inline(__always)
private func snipersOn(_ sq: Int, _ bishops: UInt64, _ rooks: UInt64) -> UInt64 {
    return (bishopOpen[sq] & bishops) | (rookOpen[sq] & rooks)
}

@inline(__always)
private func squaresBetween(_ a: Int, _ b: Int) -> UInt64 {
    return between[(a << 6) | b]
}

@inline(__always)
private func lineThrough(_ a: Int, _ b: Int) -> UInt64 {
    return lineOf[(a << 6) | b]
}

private func onBoard(_ file: Int, _ rank: Int) -> Bool {
    return file >= 0 && file < 8 && rank >= 0 && rank < 8
}

// The squares from sq on in one direction, up to and with the first one of occ.
private func ray(_ sq: Int, _ df: Int, _ dr: Int, _ occ: UInt64) -> UInt64 {
    var w: UInt64 = 0
    var f = (sq & 7) + df
    var r = (sq >> 3) + dr
    while onBoard(f, r) {
        let b = bit(8 * r + f)
        w |= b
        if (occ & b) != 0 {
            break
        }
        f += df
        r += dr
    }
    return w
}

private func rookRays(_ sq: Int, _ occ: UInt64) -> UInt64 {
    return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ)
}

private func bishopRays(_ sq: Int, _ occ: UInt64) -> UInt64 {
    return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ)
}

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
private func fillMagic(_ sq: Int, _ rook: Bool, _ at: Int) -> Int {
    let fileEnds = RANK_1 | RANK_8
    let rankEnds = FILE_A | FILE_H
    let edges = (fileEnds & ~(RANK_1 &<< UInt64(truncatingIfNeeded: sq & 56))) | (rankEnds & ~(FILE_A &<< UInt64(truncatingIfNeeded: sq & 7)))
    let mask = (rook ? rookRays(sq, 0) : bishopRays(sq, 0)) & ~edges
    let magic = rook ? ROOK_MAGIC[sq] : BISHOP_MAGIC[sq]
    var occ: UInt64 = 0
    let bits = mask.nonzeroBitCount
    let size = 1 << bits
    for _ in 0..<size {
        let set = rook ? rookRays(sq, occ) : bishopRays(sq, occ)
        let slot = at + Int(truncatingIfNeeded: (occ &* magic) &>> UInt64(truncatingIfNeeded: 64 - bits))
        if sliderFrom[slot] != 0 && sliderFrom[slot] != set {
            fatalError("a magic number is wrong")
        }
        sliderFrom[slot] = set
        occ = (occ &- mask) & mask
    }
    if rook {
        rookMask[sq] = mask
        rookShift[sq] = 64 - bits
        rookAt[sq] = at
    } else {
        bishopMask[sq] = mask
        bishopShift[sq] = 64 - bits
        bishopAt[sq] = at
    }
    return at + size
}

private func buildTables() {
    if tablesBuilt {
        return
    }
    knightFrom = allocate(64, UInt64(0))
    kingFrom = allocate(64, UInt64(0))
    whitePawnFrom = allocate(64, UInt64(0))
    blackPawnFrom = allocate(64, UInt64(0))
    between = allocate(4096, UInt64(0))
    lineOf = allocate(4096, UInt64(0))
    rookMask = allocate(64, UInt64(0))
    bishopMask = allocate(64, UInt64(0))
    rookShift = allocate(64, Int(0))
    bishopShift = allocate(64, Int(0))
    rookAt = allocate(64, Int(0))
    bishopAt = allocate(64, Int(0))
    sliderFrom = allocate(107648, UInt64(0))
    rookOpen = allocate(64, UInt64(0))
    bishopOpen = allocate(64, UInt64(0))
    bitsIn = allocate(512, UInt8(0))
    ROOK_MAGIC = allocate(64, UInt64(0))
    for i in 0..<64 { ROOK_MAGIC[i] = ROOK_MAGIC_VALUES[i] }
    BISHOP_MAGIC = allocate(64, UInt64(0))
    for i in 0..<64 { BISHOP_MAGIC[i] = BISHOP_MAGIC_VALUES[i] }
    var at = 0
    for i in 1..<512 {
        bitsIn[i] = UInt8(truncatingIfNeeded: Int(bitsIn[i >> 1]) + (i & 1))
    }
    for sq in 0..<64 {
        let b = bit(sq)
        let one = sideways(b)
        let two = sideways2(b)
        knightFrom[sq] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
        kingFrom[sq] = zone(b) & ~b
        whitePawnFrom[sq] = sideways(b << 8)
        blackPawnFrom[sq] = sideways(b >> 8)
    }
    for sq in 0..<64 {
        at = fillMagic(sq, true, at)
    }
    for sq in 0..<64 {
        at = fillMagic(sq, false, at)
    }
    for sq in 0..<64 {
        rookOpen[sq] = rookFrom(sq, 0)
        bishopOpen[sq] = bishopFrom(sq, 0)
    }
    for a in 0..<64 {
        for b in 0..<64 {
            let ab = bit(a) | bit(b)
            if (rookOpen[a] & bit(b)) != 0 {
                between[(a << 6) | b] = rookFrom(a, ab) & rookFrom(b, ab)
                lineOf[(a << 6) | b] = (rookOpen[a] & rookOpen[b]) | ab
            }
            if (bishopOpen[a] & bit(b)) != 0 {
                between[(a << 6) | b] = bishopFrom(a, ab) & bishopFrom(b, ab)
                lineOf[(a << 6) | b] = (bishopOpen[a] & bishopOpen[b]) | ab
            }
        }
    }
    tablesBuilt = true
}

// ==== 3. The position ====

public final class Position {
    public let bb = allocate(16, UInt64(0))   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    public var side = 0   // the side to move
    public var enPassant = 0   // the en passant square, only while a legal capture onto it exists
    public var halfmove = 0   // plies since the last capture or pawn move
    public var castling = 0   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    public let board = allocate(64, UInt8(0))   // the man on each square
    public let rightsAt = allocate(64, UInt8(0))   // the rights lost when a man leaves or lands on a square
    public let castlingRook = allocate(4, UInt8(0))   // the square of each right's rook

    public init() { }
    deinit {
        bb.deallocate()
        board.deallocate()
        rightsAt.deallocate()
        castlingRook.deallocate()
    }
}

@inline(__always)
private func men(_ p: Position, _ man: Int) -> UInt64 {
    return p.bb[man]
}

@inline(__always)
private func occupied(_ p: Position) -> UInt64 {
    return p.bb[WHITE] | p.bb[BLACK]
}

@inline(__always)
private func kingSquare(_ p: Position, _ colour: Int) -> Int {
    return p.bb[colour | KING].trailingZeroBitCount
}

private func copyPosition(_ to: Position, _ from: Position) {
    to.side = from.side
    to.enPassant = from.enPassant
    to.halfmove = from.halfmove
    to.castling = from.castling
    for i in 0..<16 {
        to.bb[i] = from.bb[i]
    }
    for i in 0..<64 {
        to.board[i] = from.board[i]
    }
    for i in 0..<64 {
        to.rightsAt[i] = from.rightsAt[i]
    }
    for i in 0..<4 {
        to.castlingRook[i] = from.castlingRook[i]
    }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
private func attackedBy(_ p: Position, _ sq: Int, _ by: Int, _ occ: UInt64) -> Bool {
    let pawn = by == WHITE ? blackPawnFrom[sq] : whitePawnFrom[sq]
    if (pawn & men(p, by | PAWN)) != 0 {
        return true
    }
    if (knightFrom[sq] & men(p, by | KNIGHT)) != 0 {
        return true
    }
    if (kingFrom[sq] & men(p, by | KING)) != 0 {
        return true
    }
    let queens = men(p, by | QUEEN)
    let rooks = men(p, by | ROOK) | queens
    let bishops = men(p, by | BISHOP) | queens
    if (rookOpen[sq] & rooks) != 0 && (rookFrom(sq, occ) & rooks) != 0 {
        return true
    }
    return (bishopOpen[sq] & bishops) != 0 && (bishopFrom(sq, occ) & bishops) != 0
}

// Is the side to move in check?
private func inCheck(_ p: Position) -> Bool {
    return attackedBy(p, kingSquare(p, p.side), p.side ^ WHITE, occupied(p))
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
private func attacksOf(_ bb: UnsafeMutablePointer<UInt64>, _ by: Int, _ occ: UInt64) -> UInt64 {
    var a = pawnHits(bb[by | PAWN], by == WHITE) | kingFrom[bb[by | KING].trailingZeroBitCount]
    let n = bb[by | KNIGHT]
    if n != 0 {
        let one = sideways(n)
        let two = sideways2(n)
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
    }
    var r = bb[by | ROOK] | bb[by | QUEEN]
    while r != 0 {
        a |= rookFrom(r.trailingZeroBitCount, occ)
        r &= r &- 1
    }
    var b = bb[by | BISHOP] | bb[by | QUEEN]
    while b != 0 {
        a |= bishopFrom(b.trailingZeroBitCount, occ)
        b &= b &- 1
    }
    return a
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
private func enPassantLegal(_ p: Position, _ from: Int, _ to: Int) -> Bool {
    let us = p.side
    let them = us ^ WHITE
    let king = kingSquare(p, us)
    let captured = bit(to ^ 8)
    let occ = (occupied(p) & ~bit(from) & ~captured) | bit(to)
    let pawn = us == WHITE ? whitePawnFrom[king] : blackPawnFrom[king]
    if (pawn & men(p, them | PAWN) & ~captured) != 0 {
        return false
    }
    if (knightFrom[king] & men(p, them | KNIGHT)) != 0 {
        return false
    }
    let queens = men(p, them | QUEEN)
    if (rookFrom(king, occ) & (men(p, them | ROOK) | queens)) != 0 {
        return false
    }
    return (bishopFrom(king, occ) & (men(p, them | BISHOP) | queens)) == 0
}

// Can a pawn of the side to move legally capture onto sq en passant?
private func canCaptureEnPassant(_ p: Position, _ sq: Int) -> Bool {
    var w = (p.side == WHITE ? blackPawnFrom[sq] : whitePawnFrom[sq]) & men(p, p.side | PAWN)
    while w != 0 {
        if enPassantLegal(p, w.trailingZeroBitCount, sq) {
            return true
        }
        w &= w &- 1
    }
    return false
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
public struct Context {
    public var king = 0
    public var checks = 0
    public var evade: UInt64 = 0
    public var pinned: UInt64 = 0
}

@inline(__always)
private func look(_ p: Position, _ c: inout Context) {
    let us = p.side
    let them = us ^ WHITE
    let king = kingSquare(p, us)
    let occ = occupied(p)
    let queens = men(p, them | QUEEN)
    let rooks = men(p, them | ROOK) | queens
    let bishops = men(p, them | BISHOP) | queens
    let pawn = us == WHITE ? whitePawnFrom[king] : blackPawnFrom[king]
    var check = (knightFrom[king] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN))
    var pinned: UInt64 = 0
    var snipers = (rookOpen[king] & rooks) | (bishopOpen[king] & bishops)
    while snipers != 0 {   // sliders on a line with the king: a check, or a pin when one man stands between
        let s = snipers.trailingZeroBitCount
        let onLine = between[(king << 6) | s] & occ
        snipers &= snipers &- 1
        if onLine == 0 {
            check |= bit(s)
        } else if !several(onLine) {
            pinned |= onLine & men(p, us)
        }
    }
    c.king = king
    c.pinned = pinned
    c.checks = check == 0 ? 0 : several(check) ? 2 : 1
    c.evade = check == 0 ? ALL : several(check) ? 0 : between[(king << 6) | check.trailingZeroBitCount] | check
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
private func castlingOpen(_ occ: UInt64, _ king: Int, _ rook: Int) -> Bool {
    let rank = king & 56
    let kingTo = rank | (rook > king ? 6 : 2)
    let rookTo = rank | (rook > king ? 5 : 3)
    let way = between[(king << 6) | kingTo] | between[(rook << 6) | rookTo] | bit(kingTo) | bit(rookTo)
    return (way & occ & ~bit(king) & ~bit(rook)) == 0
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
private func castlingSafe(_ p: Position, _ king: Int, _ rook: Int, _ attacks: UInt64) -> Bool {
    let them = p.side ^ WHITE
    let rank = king & 56
    let kingTo = rank | (rook > king ? 6 : 2)
    let rookTo = rank | (rook > king ? 5 : 3)
    if ((between[(king << 6) | kingTo] | bit(kingTo)) & attacks) != 0 {
        return false
    }
    let after = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(kingTo) | bit(rookTo)   // the rook may have stood in a rook's way
    return (rookFrom(kingTo, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0
}

// The legal targets of the king of the side to move: its steps and its castlings.
private func kingTargets(_ p: Position, _ c: inout Context) -> UInt64 {
    let us = p.side
    let king = c.king
    let occ = occupied(p)
    var targets = kingFrom[king] & ~men(p, us)
    var castles: UInt64 = 0
    if p.castling != 0 && c.checks == 0 {
        let first = us == WHITE ? 0 : 2
        for i in first..<first + 2 {
            if ((p.castling >> i) & 1) != 0 && castlingOpen(occ, king, Int(p.castlingRook[i])) {
                castles |= bit(Int(p.castlingRook[i]))
            }
        }
    }
    if (targets | castles) == 0 {
        return 0
    }
    let attacks = attacksOf(p.bb, us ^ WHITE, occ & ~bit(king))
    targets &= ~attacks
    while castles != 0 {
        let rook = castles.trailingZeroBitCount
        castles &= castles &- 1
        if castlingSafe(p, king, rook, attacks) {
            targets |= bit(rook)
        }
    }
    return targets
}

// The legal targets of the man on from, a man of the side to move.
@inline(__always)
private func targetsOf(_ p: Position, _ from: Int, _ c: inout Context) -> UInt64 {
    let kind = Int(p.board[from]) & 7
    let us = p.side
    if kind == KING {
        return kingTargets(p, &c)
    }
    var allowed = c.evade
    if (c.pinned & bit(from)) != 0 {
        allowed &= lineOf[(c.king << 6) | from]
    }
    if kind == PAWN {
        let white = us == WHITE
        let empty = ~occupied(p)
        let one = ahead(bit(from), white) & empty
        let two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty
        let hits = white ? whitePawnFrom[from] : blackPawnFrom[from]
        var targets = (one | two | (hits & men(p, us ^ WHITE))) & allowed
        if p.enPassant != NO_SQUARE && (hits & bit(p.enPassant)) != 0 && enPassantLegal(p, from, p.enPassant) {
            targets |= bit(p.enPassant)
        }
        return targets
    }
    allowed &= ~men(p, us)
    if kind == KNIGHT {
        return knightFrom[from] & allowed
    }
    if kind == BISHOP {
        return bishopFrom(from, occupied(p)) & allowed
    }
    if kind == ROOK {
        return rookFrom(from, occupied(p)) & allowed
    }
    return (rookFrom(from, occupied(p)) | bishopFrom(from, occupied(p))) & allowed
}

// The flags of the move from -> to of a man of this kind.
@inline(__always)
private func flagsOf(_ p: Position, _ kind: Int, _ from: Int, _ to: Int) -> Int {
    if kind == PAWN {
        if to == p.enPassant {
            return FLAG_EN_PASSANT
        }
        if to == from + 16 || from == to + 16 {
            return FLAG_DOUBLE
        }
        return to < 8 || to > 55 ? FLAG_PROMOTION : 0
    }
    if kind == KING && (men(p, p.side) & bit(to)) != 0 {
        return FLAG_CASTLE
    }
    return 0
}

// The pawns of the side to move that no move is left to, pins and checks aside.
@inline(__always)
private func stuckPawns(_ p: Position) -> UInt64 {
    if p.enPassant != NO_SQUARE {
        return 0
    }
    let empty = ~occupied(p)
    let enemies = men(p, p.side ^ WHITE)
    let free = p.side == WHITE ? (empty >> 8) | sideways(enemies >> 8) : (empty << 8) | sideways(enemies << 8)
    return men(p, p.side | PAWN) & ~free
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
private func writeMoves(_ p: Position, _ out_: UnsafeMutablePointer<Int>, _ at: Int) -> Int {
    var c = Context()
    look(p, &c)
    var n = at
    var own = men(p, p.side) & ~stuckPawns(p)
    while own != 0 {
        let from = own.trailingZeroBitCount
        let kind = Int(p.board[from]) & 7
        var targets = targetsOf(p, from, &c)
        own &= own &- 1
        while targets != 0 {
            let to = targets.trailingZeroBitCount
            targets &= targets &- 1
            out_[n] = from | (to << 6) | (flagsOf(p, kind, from, to) << 12)
            n += 1
        }
    }
    return n - at
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
public func legalMoves(_ p: Position, _ out_: UnsafeMutablePointer<Int>) -> Int {
    return writeMoves(p, out_, 0)
}

// How many legal moves there are, each promotion counted.
private func countMoves(_ p: Position) -> Int {
    var c = Context()
    look(p, &c)
    var n = 0
    var own = men(p, p.side)
    let pawns = men(p, p.side | PAWN) & ~c.pinned
    if p.enPassant == NO_SQUARE {   // the pawns that are not pinned, all at once
        let white = p.side == WHITE
        let empty = ~occupied(p)
        let enemies = men(p, p.side ^ WHITE)
        let last = white ? RANK_8 : RANK_1
        var one = ahead(pawns, white) & empty
        let two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty & c.evade
        let up = ahead(pawns, white)
        let left = (up >> 1) & ~FILE_H & enemies & c.evade
        let right = (up << 1) & ~FILE_A & enemies & c.evade
        one &= c.evade
        n = one.nonzeroBitCount + two.nonzeroBitCount + left.nonzeroBitCount + right.nonzeroBitCount
        if ((one | left | right) & last) != 0 {
            n += 3 * ((one & last).nonzeroBitCount + (left & last).nonzeroBitCount + (right & last).nonzeroBitCount)
        }
        own &= ~pawns
    }
    while own != 0 {
        let from = own.trailingZeroBitCount
        let targets = targetsOf(p, from, &c)
        own &= own &- 1
        n += targets.nonzeroBitCount
        if (Int(p.board[from]) & 7) == PAWN {
            n += 3 * (targets & (RANK_1 | RANK_8)).nonzeroBitCount
        }
    }
    return n
}

// How the side to move stands: PLAYING while it has a legal move.
public let PLAYING = 0
public let STALEMATED = 1
public let MATED = 2
private func standing(_ p: Position) -> Int {
    var c = Context()
    look(p, &c)
    let us = p.side
    let own = men(p, us)
    let occ = occupied(p)
    if c.checks == 0 {   // out of check, any move of a man that is not pinned will do: no attack map needed
        let free = ~c.pinned
        let pawns = men(p, us | PAWN) & free
        if (ahead(pawns, us == WHITE) & ~occ) != 0 {
            return PLAYING
        }
        var w = men(p, us | KNIGHT) & free
        while w != 0 {
            if (knightFrom[w.trailingZeroBitCount] & ~own) != 0 {
                return PLAYING
            }
            w &= w &- 1
        }
        w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free
        while w != 0 {
            if (bishopFrom(w.trailingZeroBitCount, occ) & ~own) != 0 {
                return PLAYING
            }
            w &= w &- 1
        }
        w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free
        while w != 0 {
            if (rookFrom(w.trailingZeroBitCount, occ) & ~own) != 0 {
                return PLAYING
            }
            w &= w &- 1
        }
    }
    if kingTargets(p, &c) != 0 {
        return PLAYING
    }
    if c.checks == 2 && p.enPassant == NO_SQUARE {
        return MATED
    }
    var rest = own & ~stuckPawns(p) & ~bit(c.king)
    while rest != 0 {
        if targetsOf(p, rest.trailingZeroBitCount, &c) != 0 {
            return PLAYING
        }
        rest &= rest &- 1
    }
    return c.checks > 0 ? MATED : STALEMATED
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
@discardableResult
@inline(__always)
private func make(_ p: Position, _ move: Int, _ promotion: Int) -> UInt64 {
    let from = move & 63
    let to = (move >> 6) & 63
    let flags = move >> 12
    let us = p.side
    let them = us ^ WHITE
    let man = Int(p.board[from])
    var captured = 0
    let castling = p.castling
    let halfmove = p.halfmove
    let enPassant = p.enPassant
    let f = bit(from)
    let t = bit(to)
    if (flags & FLAG_CASTLE) != 0 {
        let rook = us | ROOK
        let rank = from & 56
        let kingTo = rank | (to > from ? 6 : 2)
        let rookTo = rank | (to > from ? 5 : 3)
        p.bb[man] ^= f ^ bit(kingTo)
        p.bb[rook] ^= t ^ bit(rookTo)
        p.bb[us] ^= f ^ t ^ bit(kingTo) ^ bit(rookTo)
        p.board[from] = 0
        p.board[to] = 0
        p.board[kingTo] = UInt8(truncatingIfNeeded: man)
        p.board[rookTo] = UInt8(truncatingIfNeeded: rook)
        p.halfmove = halfmove + 1
    } else {
        captured = Int(p.board[to])
        if captured != 0 {
            p.bb[captured] ^= t
            p.bb[them] ^= t
        } else if (flags & FLAG_EN_PASSANT) != 0 {
            p.bb[them | PAWN] ^= bit(to ^ 8)
            p.bb[them] ^= bit(to ^ 8)
            p.board[to ^ 8] = 0
        }
        let now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man
        p.bb[man] ^= f
        p.bb[now] ^= t
        p.bb[us] ^= f | t
        p.board[from] = 0
        p.board[to] = UInt8(truncatingIfNeeded: now)
        p.halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1
    }
    if castling != 0 {
        p.castling = castling & ~(Int(p.rightsAt[from]) | Int(p.rightsAt[to]))
    }
    p.side = them
    p.enPassant = NO_SQUARE
    if (flags & FLAG_DOUBLE) != 0 && canCaptureEnPassant(p, (from + to) >> 1) {
        p.enPassant = (from + to) >> 1
    }
    return UInt64(truncatingIfNeeded: move | (man << 16) | (captured << 20) | (castling << 24)) | (UInt64(truncatingIfNeeded: enPassant + 1) << 28) | (UInt64(truncatingIfNeeded: halfmove) << 35)
}

// Takes back a move, from what make returned.
@inline(__always)
private func unmake(_ p: Position, _ undo: UInt64) {
    let low = Int(truncatingIfNeeded: undo & 0x000000000FFFFFFF)
    let from = low & 63
    let to = (low >> 6) & 63
    let flags = (low >> 12) & 15
    let man = (low >> 16) & 15
    let captured = (low >> 20) & 15
    let them = p.side
    let us = them ^ WHITE
    let f = bit(from)
    let t = bit(to)
    if (flags & FLAG_CASTLE) != 0 {
        let rook = us | ROOK
        let rank = from & 56
        let kingTo = rank | (to > from ? 6 : 2)
        let rookTo = rank | (to > from ? 5 : 3)
        p.bb[man] ^= f ^ bit(kingTo)
        p.bb[rook] ^= t ^ bit(rookTo)
        p.bb[us] ^= f ^ t ^ bit(kingTo) ^ bit(rookTo)
        p.board[kingTo] = 0
        p.board[rookTo] = 0
        p.board[from] = UInt8(truncatingIfNeeded: man)
        p.board[to] = UInt8(truncatingIfNeeded: rook)
    } else {
        p.bb[Int(p.board[to])] ^= t
        p.bb[man] ^= f
        p.bb[us] ^= f | t
        p.board[from] = UInt8(truncatingIfNeeded: man)
        p.board[to] = UInt8(truncatingIfNeeded: captured)
        if captured != 0 {
            p.bb[captured] ^= t
            p.bb[them] ^= t
        } else if (flags & FLAG_EN_PASSANT) != 0 {
            p.bb[them | PAWN] ^= bit(to ^ 8)
            p.bb[them] ^= bit(to ^ 8)
            p.board[to ^ 8] = UInt8(truncatingIfNeeded: them | PAWN)
        }
    }
    p.side = us
    p.castling = (low >> 24) & 15
    p.enPassant = Int(truncatingIfNeeded: (undo >> 28) & 0x7F) - 1
    p.halfmove = Int(truncatingIfNeeded: undo >> 35)
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
private func linesOf(_ p: Position, _ depth: Int, _ moves: UnsafeMutablePointer<Int>, _ at: Int) -> UInt64 {
    if depth == 1 {
        return UInt64(truncatingIfNeeded: countMoves(p))
    }
    let n = writeMoves(p, moves, at)
    var lines: UInt64 = 0
    for i in at..<at + n {
        let choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1
        for c in 0..<choices {
            let undo = make(p, moves[i], Int(PROMOTIONS[c]))
            lines &+= linesOf(p, depth - 1, moves, at + MAX_MOVES)
            unmake(p, undo)
        }
    }
    return lines
}

public func perft(_ p: Position, _ depth: Int) -> UInt64 {
    if depth <= 0 {
        return 1
    }
    let moves = allocate(MAX_MOVES * depth, Int(0))
    let lines = linesOf(p, depth, moves, 0)
    moves.deallocate()
    return lines
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
public let WORDS = 4
@inline(__always)
private func writeCode(_ p: Position, _ out_: UnsafeMutablePointer<UInt64>, _ at: Int) {
    let b = p.bb
    let pawns = b[1] | b[9]
    let kings = b[2] | b[10]
    let queens = b[3] | b[11]
    let knights = b[4] | b[12]
    let rooks = b[5] | b[13]
    let bishops = b[6] | b[14]
    var middle = kings | queens | bishops
    var last = b[WHITE]
    if p.castling != 0 {
        for i in 0..<4 {
            if ((p.castling >> i) & 1) != 0 {
                middle |= bit(Int(p.castlingRook[i]))
            }
        }
    }
    if p.enPassant != NO_SQUARE {
        last |= bit(p.enPassant)
    }
    out_[at] = pawns | queens | rooks
    out_[at + 1] = middle
    out_[at + 2] = knights | rooks | bishops
    out_[at + 3] = p.side == WHITE ? last : ~last
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
public let SLOT = 5
public let FIRST_BITS = 8
public final class PositionSet {
    var slots = allocate(1, UInt64(0))   // 1 << bits slots, with room for 1 << room
    var spare = allocate(1, UInt64(0))   // the table before the last growth, for the next one
    public var bits = 0
    public var room = 0
    public var spareRoom = 0
    public var generation = 0
    public var used = 0

    public init() { }
    deinit {
        slots.deallocate()
        spare.deallocate()
    }
}

private func setStart(_ s: PositionSet) {
    s.bits = FIRST_BITS
    s.room = FIRST_BITS
    s.generation = 1
    s.used = 0
    s.spareRoom = 0
    s.slots = allocate(SLOT << FIRST_BITS, UInt64(0))
    s.spare = allocate(SLOT, UInt64(0))
}

private func setClear(_ s: PositionSet) {
    while s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits) {
        s.bits -= 1   // as large as the last search needed
    }
    if s.generation > 2147483392 {
        s.generation = 0
        for i in 0..<(SLOT << s.room) {
            s.slots[i] = 0
        }
        for i in 0..<(SLOT << s.spareRoom) {
            s.spare[i] = 0
        }
    }
    s.generation += 1
    s.used = 0
}

// Where in a table of 1 << bits slots the search for a code begins.
@inline(__always)
private func codeHash(_ a: UInt64, _ b: UInt64, _ c: UInt64, _ d: UInt64, _ bits: Int) -> Int {
    let mixed = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16))
    return Int(truncatingIfNeeded: (mixed &* 0x9E3779B97F4A7C15) &>> UInt64(truncatingIfNeeded: 64 - bits))
}

// The slot of the code k[at..]: its own, or the free one where it goes.
@inline(__always)
private func setFind(_ s: PositionSet, _ k: UnsafeMutablePointer<UInt64>, _ at: Int) -> Int {
    let a = k[at]
    let b = k[at + 1]
    let c = k[at + 2]
    let d = k[at + 3]
    var slot = codeHash(a, b, c, d, s.bits)
    let last = (1 << s.bits) - 1
    var i = SLOT * slot
    while Int(truncatingIfNeeded: s.slots[i] >> 16) == s.generation && (s.slots[i + 1] != a || s.slots[i + 2] != b || s.slots[i + 3] != c || s.slots[i + 4] != d) {
        slot = (slot + 1) & last
        i = SLOT * slot
    }
    return i
}

// Twice the slots: the positions move into the other table, under a new generation.
private func setGrow(_ s: PositionSet) {
    let old = s.slots
    let size = 1 << s.bits
    let before = s.generation
    let room = s.room
    s.bits += 1
    if s.spareRoom < s.bits {
        s.spare.deallocate()
        s.spare = allocate(SLOT << s.bits, UInt64(0))
        s.spareRoom = s.bits
    }
    s.slots = s.spare
    s.room = s.spareRoom
    s.spare = old
    s.spareRoom = room
    s.generation += 1
    for i in stride(from: 0, to: SLOT * size, by: 5) {
        if Int(truncatingIfNeeded: old[i] >> 16) != before {
            continue
        }
        let to = setFind(s, old, i + 1)
        s.slots[to] = (UInt64(truncatingIfNeeded: s.generation) << 16) | (old[i] & 0x000000000000FFFF)
        for j in 1..<SLOT {
            s.slots[to + j] = old[i + j]
        }
    }
}

@inline(__always)
private func setHas(_ s: PositionSet, _ k: UnsafeMutablePointer<UInt64>, _ at: Int) -> Bool {
    return Int(truncatingIfNeeded: s.slots[setFind(s, k, at)] >> 16) == s.generation
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
@discardableResult
@inline(__always)
private func setPut(_ s: PositionSet, _ k: UnsafeMutablePointer<UInt64>, _ at: Int, _ tag: Int) -> Int {
    let i = setFind(s, k, at)
    if Int(truncatingIfNeeded: s.slots[i] >> 16) == s.generation {
        return Int(truncatingIfNeeded: s.slots[i] & 0x000000000000FFFF)
    }
    s.slots[i] = (UInt64(truncatingIfNeeded: s.generation) << 16) | UInt64(truncatingIfNeeded: tag)
    for j in 0..<WORDS {
        s.slots[i + 1 + j] = k[at + j]
    }
    s.used += 1
    if 10 * s.used > (7 << s.bits) {
        setGrow(s)
    }
    return -1
}

// A new tag for a code of the set.
@inline(__always)
private func setTag(_ s: PositionSet, _ k: UnsafeMutablePointer<UInt64>, _ at: Int, _ tag: Int) {
    let i = setFind(s, k, at)
    s.slots[i] = (UInt64(truncatingIfNeeded: s.generation) << 16) | UInt64(truncatingIfNeeded: tag)
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
public let ASK_WHITE = 1
public let ASK_BLACK = 2
public let ASK_BOTH = 3
@inline(__always)
private func askBit(_ colour: Int) -> Int {
    return colour == WHITE ? ASK_WHITE : ASK_BLACK
}

// The material test: has the mater of `flagged` too little material to mate at all?
private func materialTest(_ p: Position, _ flagged: Int) -> Bool {
    let mater = flagged ^ WHITE
    if (men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0 {
        return false
    }
    let knights = men(p, mater | KNIGHT)
    let bishops = men(p, mater | BISHOP)
    if (knights | bishops) == 0 {
        return men(p, mater | PAWN) == 0
    }
    if (men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0 {
        return false
    }
    let ownKnights = men(p, flagged | KNIGHT)
    let ownBishops = men(p, flagged | BISHOP)
    if knights != 0 {
        return bishops == 0 && !several(knights) && (ownKnights | ownBishops | men(p, flagged | ROOK)) == 0
    }
    let dark = (bishops & DARK_SQUARES) != 0
    let light = (bishops & ~DARK_SQUARES) != 0
    if dark && light {
        return false
    }
    return (ownKnights | (ownBishops & (dark ? ~DARK_SQUARES : DARK_SQUARES))) == 0
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
public struct Census {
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
public struct Reach {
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
public let MAX_PAIRS = 3

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
public struct Family {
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
public struct Boxes {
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

private func lockTest(_ p: Position, _ ask: Int) -> Int {
    return p.enPassant != NO_SQUARE ? 0 : lockBoard(p.bb, p.side, p.castling, ask)
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
public let TEST_MATERIAL = 1
public let TEST_LOCK = 2
public let TEST_BOTH = 3

// Of the sides in ask, those the static tests in `tests` prove.
private func staticTests(_ p: Position, _ ask: Int, _ tests: Int) -> Int {
    var proven = 0
    if (tests & TEST_MATERIAL) != 0 {
        if (ask & ASK_WHITE) != 0 && materialTest(p, WHITE) {
            proven |= ASK_WHITE
        }
        if (ask & ASK_BLACK) != 0 && materialTest(p, BLACK) {
            proven |= ASK_BLACK
        }
    }
    if (tests & TEST_LOCK) != 0 && (ask & ~proven) != 0 {
        proven |= lockTest(p, ask & ~proven)
    }
    return proven
}

// Is the side to move in a pawn's check?
@inline(__always)
private func pawnCheck(_ p: Position) -> Bool {
    return (pawnHits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0
}

// ==== 9. The stuck mater and the stalemated side, move by move ====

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

// The stuck mater, for the side to move.
private func stuckMater(_ p: Position, _ flagged: Int) -> Bool {
    return p.side == flagged && everyMoveSticks(p.bb, flagged, p.castling, p.enPassant, false, true)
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

private func stalematedSide(_ p: Position, _ flagged: Int) -> Bool {
    return p.enPassant == NO_SQUARE && stalematedOn(p.bb, p.side, p.castling, flagged)
}

// Of the sides in ask not yet in proven, those it proves, with proven.
private func stalematedSides(_ p: Position, _ ask: Int, _ proven0: Int) -> Int {
    var proven = proven0
    let open = ask & ~proven
    if (open & ASK_WHITE) != 0 && stalematedSide(p, WHITE) {
        proven |= ASK_WHITE
    }
    if (open & ASK_BLACK) != 0 && stalematedSide(p, BLACK) {
        proven |= ASK_BLACK
    }
    return proven
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
public let MAX_LEFT = 40
public let LEVELS = 21
public let FAR = 63
public let EXACT_MEN = 4
public let MAX_PLACES = 8192

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
public let MATER_KING = 7
public let OTHER_KING = 0

// The region of one pawn structure and one mater.
public final class Region {
    public var started = false
    public var wp: UInt64 = 0   // the pawns
    public var bp: UInt64 = 0
    public var mater = 0   // helpers: how many men besides the king the side asked about has
    public var helpers = 0
    public var kings: UInt64 = 0   // where the king asked about may stand
    public var depth = 0   // the tables go this many moves deep
    public var stamp = 0   // what is stamped lower belongs to a region before this one
    var made = allocate(1, Int(0))   // [index * 64 + square]: the stamp of the man's rows of tables
    var reach = allocate(1, UInt64(0))   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    var hits = allocate(1, UInt64(0))   // and what it may then attack
    var attack = allocate(1, UInt64(0))   // [index * 64 + square]: what it attacks from there
    var moves = allocate(1, UInt8(0))   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    var slot = allocate(1, UInt8(0))   // [k * 64 + square]: the square's number in the net on k
    var flight = allocate(1, UInt8(0))   // [k * 9 + number]: the other way round
    var net = allocate(1, UInt64(0))   // [k]: the squares of the net on k
    var whole = allocate(1, Int(0))   // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
    var frontAt = allocate(1, Int(0))
    // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    var fronts = allocate(1, Int(0))
    public var firstFront = 0
    public var frontsUsed = 0
    public var frontsSize = 0
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    var places = allocate(1, UInt64(0))
    var placeSlots = allocate(1, Int(0))   // their hash table: firstPlace + number, or less for a free slot
    public var firstPlace = 0
    public var placesUsed = 0
    public var placesSize = 0
    var gapAt = allocate(1, Int(0))   // [placement * 64 + k]: where in gaps the list for a mate on k begins
    // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    var gaps = allocate(1, Int(0))
    public var gapsUsed = 0
    public var gapsSize = 0

    public init() { }
    deinit {
        made.deallocate()
        reach.deallocate()
        hits.deallocate()
        attack.deallocate()
        moves.deallocate()
        slot.deallocate()
        flight.deallocate()
        net.deallocate()
        whole.deallocate()
        frontAt.deallocate()
        fronts.deallocate()
        places.deallocate()
        placeSlots.deallocate()
        gapAt.deallocate()
        gaps.deallocate()
    }
}

public let PLACE = 5
private func regionStart(_ r: Region) {
    r.started = true
    r.mater = -1
    r.stamp = 0
    r.made = allocate(512, Int(0))
    r.reach = allocate(512 * LEVELS, UInt64(0))
    r.hits = allocate(512 * LEVELS, UInt64(0))
    r.attack = allocate(512, UInt64(0))
    r.moves = allocate(512 * 64, UInt8(0))
    r.slot = allocate(4096, UInt8(0))
    r.flight = allocate(64 * 9, UInt8(0))
    r.net = allocate(64, UInt64(0))
    r.whole = allocate(64, Int(0))
    r.frontAt = allocate(512 * 64, Int(0))
    r.frontsUsed = 1
    r.frontsSize = 4096
    r.fronts = allocate(r.frontsSize, Int(0))
    r.firstPlace = 1
    r.placesUsed = 0
    r.placesSize = 256
    r.places = allocate(PLACE * r.placesSize, UInt64(0))
    r.placeSlots = allocate(2 * r.placesSize, Int(0))
    r.gapAt = allocate(64 * r.placesSize, Int(0))
    r.gapsSize = 4096
    r.gaps = allocate(r.gapsSize, Int(0))
}

private func forgetPlaces(_ r: Region) {
    r.firstPlace += r.placesUsed
    r.placesUsed = 0
    r.gapsUsed = 0
    if r.firstPlace < 1073741824 {
        return
    }
    r.firstPlace = 1
    for i in 0..<2 * r.placesSize {
        r.placeSlots[i] = 0
    }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
private func regionOpen(_ r: Region, _ wp: UInt64, _ bp: UInt64, _ mater: Int, _ helpers: Int, _ depth: Int) {
    let materHits = mater == WHITE ? pawnHits(wp, true) : pawnHits(bp, false)
    let own = mater == WHITE ? bp : wp
    r.wp = wp
    r.bp = bp
    r.mater = mater
    r.helpers = helpers
    r.depth = depth
    r.kings = ~(wp | bp | materHits)
    r.stamp += 1
    if r.frontsUsed > 1000000 {
        for i in 0..<512 * 64 {
            r.frontAt[i] = 0
        }
        r.frontsUsed = 1
    }
    r.firstFront = r.frontsUsed
    var rest = r.kings
    while rest != 0 {
        let k = rest.trailingZeroBitCount
        var n = 1
        var flights = kingFrom[k] & ~own & ~materHits
        rest &= rest &- 1
        r.net[k] = flights | bit(k)
        r.slot[k * 64 + k] = 0
        r.flight[k * 9] = UInt8(truncatingIfNeeded: k)
        while flights != 0 {
            let sq = flights.trailingZeroBitCount
            flights &= flights &- 1
            r.slot[k * 64 + sq] = UInt8(truncatingIfNeeded: n)
            r.flight[k * 9 + n] = UInt8(truncatingIfNeeded: sq)
            n += 1
        }
        r.whole[k] = (1 << n) - 1
    }
    for sq in 0..<64 {   // what each man attacks, the pawns alone on the board
        let rook = rookFrom(sq, wp | bp)
        let bishop = bishopFrom(sq, wp | bp)
        r.attack[OTHER_KING * 64 + sq] = kingFrom[sq]
        r.attack[MATER_KING * 64 + sq] = kingFrom[sq]
        r.attack[KNIGHT * 64 + sq] = knightFrom[sq]
        r.attack[BISHOP * 64 + sq] = bishop
        r.attack[ROOK * 64 + sq] = rook
        r.attack[QUEEN * 64 + sq] = rook | bishop
    }
    forgetPlaces(r)
}

@inline(__always)
private func rowsMade(_ r: Region, _ row: Int) -> Bool {
    return r.made[row] == r.stamp
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
private func makeRows(_ r: Region, _ index: Int, _ sq: Int) {
    let from = index * 64 + sq
    var open = ~(r.wp | r.bp)
    var seen = bit(sq)
    var hits = r.attack[from]
    r.made[from] = r.stamp
    if index == MATER_KING || index == OTHER_KING {   // a king never steps where a pawn attacks
        let white = (index == MATER_KING) == (r.mater == WHITE)
        open &= ~(white ? pawnHits(r.bp, false) : pawnHits(r.wp, true))
    }
    for to in 0..<64 {
        r.moves[from * 64 + to] = UInt8(FAR)
    }
    r.moves[from * 64 + sq] = 0
    r.reach[from * LEVELS] = seen
    r.hits[from * LEVELS] = hits
    for m in 1...r.depth {
        var fresh = hits & open & ~seen
        seen |= fresh
        while fresh != 0 {
            let to = fresh.trailingZeroBitCount
            fresh &= fresh &- 1
            hits |= r.attack[index * 64 + to]
            r.moves[from * 64 + to] = UInt8(truncatingIfNeeded: m)
        }
        r.reach[from * LEVELS + m] = seen
        r.hits[from * LEVELS + m] = hits
    }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
private func makeFront(_ r: Region, _ index: Int, _ sq: Int, _ k: Int) -> Int {
    if r.frontsUsed + 600 > r.frontsSize {
        r.fronts = enlarge(r.fronts, r.frontsSize, 2 * r.frontsSize, 0)
        r.frontsSize *= 2
    }
    let at = r.frontsUsed
    var end = at + 1
    var all = 0
    let from = (index * 64 + sq) * LEVELS
    // a man never stands on k, and the mater's king neither gives the check nor stands next to k
    let net = index == MATER_KING ? r.net[k] & ~bit(k) : r.net[k]
    var before: UInt64 = 0
    var useful: UInt64 = 0   // the squares it covers something from
    var rest = net
    while rest != 0 {
        useful |= r.attack[index * 64 + rest.trailingZeroBitCount]
        rest &= rest &- 1
    }
    useful &= index == MATER_KING ? ~kingFrom[k] & ~bit(k) : ~bit(k)
    for m in 0...r.depth {
        var squares = r.reach[from + m] & ~before & useful
        before = r.reach[from + m]
        while squares != 0 {
            var w = r.attack[index * 64 + squares.trailingZeroBitCount] & net
            var mask = 0
            squares &= squares &- 1
            while w != 0 {
                mask |= 1 << Int(r.slot[k * 64 + w.trailingZeroBitCount])
                w &= w &- 1
            }
            var useless = false
            for i in at + 1..<end {
                if (r.fronts[i] & mask) == mask {
                    useless = true
                }
            }
            if useless {
                continue
            }
            var kept = at + 1   // drop the ways of the same cost that cover less
            for i in at + 1..<end {
                let way = r.fronts[i]
                if (way >> 9) == m && (way & 511 & ~mask) == 0 {
                    continue
                }
                r.fronts[kept] = way
                kept += 1
            }
            r.fronts[kept] = (m << 9) | mask
            end = kept + 1
            all |= mask
        }
    }
    r.fronts[at] = all
    r.fronts[end] = -1
    r.frontsUsed = end + 1
    r.frontAt[(index * 64 + sq) * 64 + k] = at
    return at
}

// The searches under a move rule (section 11 has the others): one region at a time.
public final class Clock {
    let regions = [Region(), Region()]   // the last region of each mater: 0 Black, 1 White
    lazy var region = regions[0]
    public let materIndex = allocate(16, Int(0))   // the men on the board now, but the pawns
    public let materSquare = allocate(16, Int(0))
    public var materMen = 0
    public let helperIndex = allocate(16, Int(0))
    public let helperSquare = allocate(16, Int(0))
    public var helpers = 0
    public var king = 0
    public let pushes = allocate(2, UInt64(0))   // by colour: where its pawns can step, what they attack, the pawns worth taking
    public let pawnsHit = allocate(2, UInt64(0))
    public let prey = allocate(2, UInt64(0))
    public let pawnTakes = allocate(2, false)   // can one of its pawns take a pawn; is a man worth taking
    public let victim = allocate(16, false)
    public let found = allocate(256, Int(0))   // the list being made; no way of this many moves or more can add to it
    public var foundCount = 0
    public var limit = 0
    public let front = allocate(16, Int(0))   // the men's fronts, and all that the men from each on can cover
    public let beyond = allocate(17, Int(0))

    public init() { }
    deinit {
        materIndex.deallocate()
        materSquare.deallocate()
        helperIndex.deallocate()
        helperSquare.deallocate()
        pushes.deallocate()
        pawnsHit.deallocate()
        prey.deallocate()
        pawnTakes.deallocate()
        victim.deallocate()
        found.deallocate()
        front.deallocate()
        beyond.deallocate()
    }
}

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
private func addGap(_ c: Clock, _ cost: Int, _ open: Int) {
    var n = 0
    for i in 0..<c.foundCount {
        if (c.found[i] >> 9) <= cost && (c.found[i] & 511 & ~open) == 0 {
            return
        }
    }
    for i in 0..<c.foundCount {
        let gap = c.found[i]
        if (gap >> 9) >= cost && (open & ~gap) == 0 {
            continue
        }
        c.found[n] = gap
        n += 1
    }
    c.found[n] = (cost << 9) | open
    c.foundCount = n + 1
    if open == 0 {
        c.limit = cost
    }
}

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
@inline(__always)
private func mayLeave(_ c: Clock, _ open: Int) -> Bool {
    return (open & 1) == 0 && Int(bitsIn[open]) <= c.helpers
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
private func coverNet(_ c: Clock, _ whole: Int, _ j: Int, _ cost: Int, _ covered: Int) {
    let fronts = c.region.fronts
    let best = whole & ~(covered | c.beyond[j])
    var i = c.front[j] + 1
    if !mayLeave(c, best) {
        return
    }
    for f in 0..<c.foundCount {
        if (c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) == 0 {
            return
        }
    }
    if j == c.materMen - 1 {
        if mayLeave(c, whole & ~covered) {
            addGap(c, cost, whole & ~covered)
        }
        while fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit {
            let open = whole & ~(covered | fronts[i])
            if mayLeave(c, open) {
                addGap(c, cost + (fronts[i] >> 9), open)
            }
            i += 1
        }
        return
    }
    coverNet(c, whole, j + 1, cost, covered)
    while fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit {
        coverNet(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511))
        i += 1
    }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
private func makeGaps(_ c: Clock, _ place: Int, _ k: Int) -> Bool {
    let r = c.region
    let whole = r.whole[k]
    c.foundCount = 0
    c.limit = r.depth + 1
    c.beyond[c.materMen] = 0
    for j in stride(from: c.materMen - 1, through: 0, by: -1) {
        var at = r.frontAt[(c.materIndex[j] * 64 + c.materSquare[j]) * 64 + k]
        if at < r.firstFront {
            at = makeFront(r, c.materIndex[j], c.materSquare[j], k)
        }
        c.front[j] = at
        c.beyond[j] = c.beyond[j + 1] | r.fronts[at]
    }
    if c.materMen <= EXACT_MEN {
        coverNet(c, whole, 0, 0, 0)
    } else {
        for m in 0...r.depth {
            var open = whole
            for j in 0..<c.materMen {
                var i = c.front[j] + 1
                while r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m {
                    open &= ~r.fronts[i]
                    i += 1
                }
            }
            if mayLeave(c, open) {
                addGap(c, m, open)
            }
        }
    }
    if c.foundCount == 0 {
        return false
    }
    if r.gapsUsed + 257 > r.gapsSize {
        r.gaps = enlarge(r.gaps, r.gapsSize, 2 * r.gapsSize, 0)
        r.gapsSize *= 2
    }
    r.gapAt[place * 64 + k] = r.gapsUsed
    for i in 0..<c.foundCount {   // the cheapest first
        let gap = c.found[i]
        var j = r.gapsUsed + i
        while j > r.gapsUsed && r.gaps[j - 1] > gap {
            r.gaps[j] = r.gaps[j - 1]
            j -= 1
        }
        r.gaps[j] = gap
    }
    r.gapsUsed += c.foundCount
    r.gaps[r.gapsUsed] = -1
    r.gapsUsed += 1
    return true
}

@inline(__always)
private func placeHash(_ a: UInt64, _ b: UInt64, _ c: UInt64) -> Int {
    return Int(truncatingIfNeeded: ((a ^ ((b << 21) | (b >> 43)) ^ ((c << 42) | (c >> 22))) &* 0x9E3779B97F4A7C15) >> 33)
}

// The number of the placement of the mater's men.
private func findPlace(_ r: Region, _ a: UInt64, _ b: UInt64, _ c: UInt64) -> Int {
    var last = 2 * r.placesSize - 1
    var slot = placeHash(a, b, c) & last
    while r.placeSlots[slot] >= r.firstPlace {
        let number = r.placeSlots[slot] - r.firstPlace
        let i = PLACE * number
        if r.places[i] == a && r.places[i + 1] == b && r.places[i + 2] == c {
            return number
        }
        slot = (slot + 1) & last
    }
    if r.placesUsed == r.placesSize {
        if r.placesSize == MAX_PLACES {
            forgetPlaces(r)
        } else {
            let size = r.placesSize
            r.placeSlots.deallocate()
            r.placesSize = 2 * size
            r.places = enlarge(r.places, PLACE * size, 2 * PLACE * size, 0)
            r.gapAt = enlarge(r.gapAt, 64 * size, 128 * size, 0)
            r.placeSlots = allocate(4 * size, Int(0))
            last = 4 * size - 1
            for i in 0..<size {
                let x = r.places[PLACE * i]
                let y = r.places[PLACE * i + 1]
                let z = r.places[PLACE * i + 2]
                slot = placeHash(x, y, z) & last
                while r.placeSlots[slot] != 0 {
                    slot = (slot + 1) & last
                }
                r.placeSlots[slot] = r.firstPlace + i
            }
        }
        return findPlace(r, a, b, c)
    }
    let place = r.placesUsed
    let at = PLACE * place
    r.places[at] = a
    r.places[at + 1] = b
    r.places[at + 2] = c
    r.places[at + 3] = 0
    r.places[at + 4] = 0
    r.placeSlots[slot] = r.firstPlace + place
    r.placesUsed += 1
    return place
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
private func helpersStand(_ c: Clock, _ k: Int, _ open: Int, _ used: Int, _ moves: Int) -> Bool {
    if open == 0 {
        return true
    }
    let r = c.region
    let number = UInt64(truncatingIfNeeded: open).trailingZeroBitCount
    let sq = Int(r.flight[k * 9 + number])
    for j in 0..<c.helpers {
        let need = Int(r.moves[(c.helperIndex[j] * 64 + c.helperSquare[j]) * 64 + sq])
        if ((used >> j) & 1) == 0 && need <= moves && helpersStand(c, k, open & (open - 1), used | (1 << j), moves - need) {
            return true
        }
    }
    return false
}

// Can the side asked about be mated within `left` plies?
private func mateInTime(_ c: Clock, _ p: Position, _ left: Int) -> Bool {
    let r = c.region
    let materMoves = p.side == r.mater
    let most = materMoves ? (left + 1) >> 1 : left >> 1   // the moves each side has
    let own = materMoves ? most - 1 : most
    if most < 1 {
        return false
    }
    var checks: UInt64 = 0   // the squares some man may attack by then: any but the king, any
    var covered: UInt64 = 0
    for j in 0..<c.materMen {
        let hits = r.hits[(c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most]
        if c.materIndex[j] != MATER_KING {
            checks |= hits
        }
        covered |= hits
    }
    var squares = r.reach[c.king * LEVELS + own] & r.kings & checks
    if squares == 0 {
        return false
    }
    let b = p.bb
    let m = r.mater
    let queens = b[m | QUEEN]
    let rooks = b[m | ROOK]
    let bishops = b[m | BISHOP]
    let knights = b[m | KNIGHT]
    let king = b[m | KING]
    let place = findPlace(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king)
    let at = PLACE * place
    squares &= ~r.places[at + 4]
    while squares != 0 {
        let k = squares.trailingZeroBitCount
        let open = r.net[k] & ~covered
        squares &= squares &- 1
        if open != 0 && (c.helpers == 0 || (several(open) && open.nonzeroBitCount > c.helpers)) {
            continue
        }
        if (r.places[at + 3] & bit(k)) == 0 {
            r.places[at + 3] |= bit(k)
            if !makeGaps(c, place, k) {
                r.places[at + 4] |= bit(k)
            }
        }
        if (r.places[at + 4] & bit(k)) != 0 {
            continue
        }
        var i = r.gapAt[place * 64 + k]
        let spare = own - Int(r.moves[c.king * 64 + k])
        while r.gaps[i] >= 0 && (r.gaps[i] >> 9) <= most {
            if helpersStand(c, k, r.gaps[i] & 511, 0, spare) {
                return true
            }
            i += 1
        }
    }
    return false
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
private func exitInTime(_ c: Clock, _ p: Position, _ left: Int) -> Bool {
    let r = c.region
    let us = p.side >> 3
    if p.enPassant != NO_SQUARE {
        return true
    }
    if left >= 2 && ((c.pushes[0] | c.pushes[1]) != 0 || c.pawnTakes[0] || c.pawnTakes[1]) {
        return true
    }
    if (c.pushes[us] & ~occupied(p)) != 0 || c.pawnTakes[us] {
        return true
    }
    for by in 0..<2 {
        // the moves of the side that takes, and those of the other one before the last of them
        let most = by == us ? (left + 1) >> 1 : left >> 1
        let other = by == us ? most - 1 : most
        if most < 1 {
            continue
        }
        let mater = (by << 3) == r.mater
        var met: UInt64 = 0   // where a man worth taking may stand by then
        let menTaken = mater ? c.helpers : c.materMen
        let menTaking = mater ? c.materMen : c.helpers
        for j in 0..<menTaken {
            let index = mater ? c.helperIndex[j] : c.materIndex[j]
            let sq = mater ? c.helperSquare[j] : c.materSquare[j]
            if index != MATER_KING && c.victim[(by == 0 ? WHITE : BLACK) | index] {
                met |= r.reach[(index * 64 + sq) * LEVELS + other]
            }
        }
        if (met & c.pawnsHit[by]) != 0 {
            return true
        }
        for j in 0..<menTaking {
            let index = mater ? c.materIndex[j] : c.helperIndex[j]
            let sq = mater ? c.materSquare[j] : c.helperSquare[j]
            let row = index * 64 + sq
            if (r.reach[row * LEVELS + most] & met & ~bit(sq)) != 0 || (r.hits[row * LEVELS + most - 1] & c.prey[by]) != 0 {
                return true
            }
        }
        if !mater {
            if (r.reach[c.king * LEVELS + most] & met & ~bit(c.king)) != 0 || (r.hits[c.king * LEVELS + most - 1] & c.prey[by]) != 0 {
                return true
            }
        }
    }
    return false
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
private func inTime(_ c: Clock, _ p: Position, _ left: Int) -> Bool {
    let r = c.region
    var mater = men(p, r.mater) & ~men(p, r.mater | PAWN)
    var others = men(p, r.mater ^ WHITE) & ~men(p, (r.mater ^ WHITE) | PAWN)
    c.materMen = 0
    while mater != 0 {
        let sq = mater.trailingZeroBitCount
        var kind = Int(p.board[sq]) & 7
        mater &= mater &- 1
        if kind == KING {
            kind = MATER_KING
        }
        if !rowsMade(r, kind * 64 + sq) {
            makeRows(r, kind, sq)
        }
        c.materIndex[c.materMen] = kind
        c.materSquare[c.materMen] = sq
        c.materMen += 1
    }
    c.helpers = 0
    while others != 0 {
        let sq = others.trailingZeroBitCount
        var kind = Int(p.board[sq]) & 7
        others &= others &- 1
        if kind == KING {
            kind = OTHER_KING
        }
        if !rowsMade(r, kind * 64 + sq) {
            makeRows(r, kind, sq)
        }
        if kind == OTHER_KING {
            c.king = sq
            continue
        }
        c.helperIndex[c.helpers] = kind
        c.helperSquare[c.helpers] = sq
        c.helpers += 1
    }
    return exitInTime(c, p, left) || mateInTime(c, p, left)
}

// Does taking this man leave the mater without the material to mate?
private func deadWithout(_ p: Position, _ mater: Int, _ man: Int) -> Bool {
    var q = men(p, mater | QUEEN).nonzeroBitCount
    var r = men(p, mater | ROOK).nonzeroBitCount
    var b = men(p, mater | BISHOP).nonzeroBitCount
    var n = men(p, mater | KNIGHT).nonzeroBitCount
    var pawns = men(p, mater | PAWN).nonzeroBitCount
    var others = men(p, mater ^ WHITE).nonzeroBitCount - 1
    if (man & WHITE) != mater {
        others -= 1
    } else if (man & 7) == PAWN {
        pawns -= 1
    } else if (man & 7) == KNIGHT {
        n -= 1
    } else if (man & 7) == BISHOP {
        b -= 1
    } else if (man & 7) == ROOK {
        r -= 1
    } else {
        q -= 1
    }
    if q + r + b + n + pawns == 0 {
        return true
    }
    return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0
}

// Gets the clock ready for a search from p.
private func clockOpen(_ c: Clock, _ p: Position, _ mater: Int, _ left: Int) {
    let wp = men(p, WHITE | PAWN)
    let bp = men(p, BLACK | PAWN)
    let pawns = wp | bp
    let other = mater ^ WHITE
    let helpers = (men(p, other) & ~men(p, other | PAWN)).nonzeroBitCount - 1
    let depth = (left + 1) >> 1
    let r = c.regions[mater >> 3]
    if !r.started {
        regionStart(r)
    }
    c.region = r
    if r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth {
        regionOpen(r, wp, bp, mater, helpers, depth)
    } else if r.helpers != helpers {
        r.helpers = helpers
        forgetPlaces(r)
    }
    for i in 0..<2 {
        let white = i == 1
        let own = white ? wp : bp
        let enemies = white ? bp : wp
        let enemyPawn = white ? BLACK | PAWN : WHITE | PAWN
        let worth = enemies != 0 && !deadWithout(p, mater, enemyPawn)
        c.pushes[i] = ahead(own, white) & ~pawns
        c.pawnsHit[i] = pawnHits(own, white)
        c.prey[i] = worth ? enemies : 0
        c.pawnTakes[i] = (c.pawnsHit[i] & c.prey[i]) != 0
        for kind in QUEEN...BISHOP {
            let man = (i << 3) | kind
            c.victim[man] = men(p, man) != 0 && !deadWithout(p, mater, man)
        }
    }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
public let DOMINO_PLIES = 3
public let DOMINO_MOVES = 10
public let DEEP_PLIES = 9
public let DEEP_MOVES = 5000
public let RULE_MOVES = 200000
public let MAX_DEPTH = 48

// What a proof rests on, or why there is none.
public let MATERIAL = 0
public let LOCK = 1
public let DOMINO = 2
public let STUCK = 3
public let DEEP = 4
public let RULES = 5
public let MATE = 6
public let HORIZON = 7
public let BUDGET = 8
public let NOTHING = 9
public let REASON_NAMES: [String] = [
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
]

// The memory of the searches; one is enough for any number of them, one after another.
public final class Search {
    let position = Position()
    public let code = allocate(4, UInt64(0))   // of the position a search stands at
    let seen = PositionSet()
    public var flagged = 0   // one side: the search's budget left and why it failed
    public var budget = 0
    public var failure = 0
    public let budgets = allocate(2, Int(0))   // both sides at once: the same for each, and the sides whose search failed
    public let failures = allocate(2, Int(0))
    public var dead = 0
    let drawn = PositionSet()   // the positions where the repetition rule ends the game
    public var useDrawn = false   // are there any; does the search running now stop at them
    public var heedDrawn = false
    let clock = Clock()
    let rulePosition = Position()   // the search under a move rule
    let ruleSeen = PositionSet()   // positions met, with their clocks; exits proven
    let ruleDead = PositionSet()
    public let ruleTargets = allocate(768, UInt64(0))
    public let ruleFrom = allocate(768, Int(0))
    public var ruleFlagged = 0
    public var ruleBudget = 0
    public var ruleFailure = 0
    public var moveRule = 0
    public var bounded = false   // no castling rights left
    public var moves = 0   // the moves played for the last answer

    public init() { }
    deinit {
        code.deallocate()
        budgets.deallocate()
        failures.deallocate()
        ruleTargets.deallocate()
        ruleFrom.deallocate()
    }
}

// The static tests that a move can change, asked after it while no en passant square stands.
@inline(__always)
private func testsAfter(_ p: Position, _ checked: Bool, _ kind: Int, _ to: Int, _ flags: Int) -> Int {
    let capture = (Int(p.board[to]) != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0
    var tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0
    if capture || kind == PAWN || p.enPassant != NO_SQUARE || checked {
        tests |= TEST_LOCK
    }
    return tests
}

private func fails(_ s: Search, _ why: Int) -> Bool {
    s.failure = why
    return false
}

private func domino(_ s: Search, _ depth: Int, _ tests: Int) -> Bool {
    let p = s.position
    writeCode(p, s.code, 0)
    if s.heedDrawn && setHas(s.drawn, s.code, 0) {
        return true   // the repetition rule ends the game
    }
    if setPut(s.seen, s.code, 0, 0) >= 0 {
        return true   // met before: looked at there
    }
    if tests != 0 && staticTests(p, askBit(s.flagged), tests) != 0 {
        return true
    }
    if depth == 0 {
        let stands = standing(p)
        if stands == PLAYING {
            return fails(s, HORIZON)
        }
        return stands == MATED && p.side == s.flagged ? fails(s, MATE) : true
    }
    var c = Context()
    look(p, &c)
    let checked = c.checks > 0 && pawnCheck(p)
    var any = false
    var own = men(p, p.side) & ~stuckPawns(p)
    while own != 0 {
        let from = own.trailingZeroBitCount
        let kind = Int(p.board[from]) & 7
        var targets = targetsOf(p, from, &c)
        own &= own &- 1
        if targets != 0 {
            any = true
        }
        while targets != 0 {
            let to = targets.trailingZeroBitCount
            let flags = flagsOf(p, kind, from, to)
            let choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1
            let next = testsAfter(p, checked, kind, to, flags)
            targets &= targets &- 1
            for i in 0..<choices {
                if s.budget <= 0 {
                    return fails(s, BUDGET)
                }
                s.budget -= 1
                let undo = make(p, from | (to << 6) | (flags << 12), Int(PROMOTIONS[i]))
                let ok = domino(s, depth - 1, p.enPassant == NO_SQUARE ? next : 0)
                unmake(p, undo)
                if !ok {
                    return false
                }
            }
        }
    }
    return !any && p.side == s.flagged && c.checks > 0 ? fails(s, MATE) : true
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
private func run(_ s: Search, _ flagged: Int, _ plies: Int, _ budget: Int) -> Bool {
    setClear(s.seen)
    s.flagged = flagged
    s.budget = budget
    s.failure = NOTHING
    return domino(s, plies, 0)
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
private func failBoth(_ s: Search, _ sides: Int, _ why: Int) {
    let m = sides & ~s.dead
    if (m & ASK_WHITE) != 0 {
        s.failures[0] = why
    }
    if (m & ASK_BLACK) != 0 {
        s.failures[1] = why
    }
    s.dead |= m
}

// One more move for the sides in live: those that can pay for it.
@inline(__always)
private func pay(_ s: Search, _ live: Int) -> Int {
    var spent = 0
    for i in 0..<2 {
        if ((live >> i) & 1) == 0 {
            continue
        }
        if s.budgets[i] <= 0 {
            spent |= 1 << i
        } else {
            s.budgets[i] -= 1
        }
    }
    if spent != 0 {
        failBoth(s, spent, BUDGET)
    }
    return live & ~spent
}

private func dominoBoth(_ s: Search, _ depth: Int, _ live0: Int, _ tests: Int) {
    var live = live0
    let p = s.position
    writeCode(p, s.code, 0)
    let met = setPut(s.seen, s.code, 0, live)
    if met >= 0 {
        live &= ~met
        if live == 0 {
            return
        }
        setTag(s.seen, s.code, 0, met | live)
    }
    if tests != 0 {
        live &= ~staticTests(p, live, tests)
    }
    if live == 0 {
        return
    }
    let mated = askBit(p.side)
    if depth == 0 {
        let stands = standing(p)
        if stands == PLAYING {
            failBoth(s, live, HORIZON)
        } else if stands == MATED {
            failBoth(s, live & mated, MATE)
        }
        return
    }
    var c = Context()
    look(p, &c)
    let checked = c.checks > 0 && pawnCheck(p)
    var any = false
    var own = men(p, p.side) & ~stuckPawns(p)
    while own != 0 {
        let from = own.trailingZeroBitCount
        let kind = Int(p.board[from]) & 7
        var targets = targetsOf(p, from, &c)
        own &= own &- 1
        if targets != 0 {
            any = true
        }
        while targets != 0 {
            let to = targets.trailingZeroBitCount
            let flags = flagsOf(p, kind, from, to)
            let choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1
            let next = testsAfter(p, checked, kind, to, flags)
            targets &= targets &- 1
            for i in 0..<choices {
                live = pay(s, live)
                if live == 0 {
                    return
                }
                let undo = make(p, from | (to << 6) | (flags << 12), Int(PROMOTIONS[i]))
                dominoBoth(s, depth - 1, live, p.enPassant == NO_SQUARE ? next : 0)
                unmake(p, undo)
                live &= ~s.dead
                if live == 0 {
                    return
                }
            }
        }
    }
    if !any && c.checks > 0 {
        failBoth(s, live & mated, MATE)
    }
}

// Of the sides in ask, those the searches from p prove.
private func runBoth(_ s: Search, _ p: Position, _ ask: Int, _ plies: Int, _ budget: Int) -> Int {
    copyPosition(s.position, p)
    if ask == ASK_WHITE || ask == ASK_BLACK {
        let proven = run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget)
        s.failures[ask >> 1] = s.failure
        return proven ? ask : 0
    }
    setClear(s.seen)
    s.budgets[0] = budget
    s.budgets[1] = budget
    s.failures[0] = NOTHING
    s.failures[1] = NOTHING
    s.dead = 0
    dominoBoth(s, plies, ask, 0)
    return ask & ~s.dead
}

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
private func exitIsDead(_ s: Search) -> Bool {
    let p = s.rulePosition
    let flagged = s.ruleFlagged
    writeCode(p, s.code, 0)
    if setHas(s.ruleDead, s.code, 0) {
        return true
    }
    var proven = staticTests(p, askBit(flagged), TEST_BOTH) != 0 || stalematedSide(p, flagged)
    if !proven {
        copyPosition(s.position, p)
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
        s.ruleBudget -= DOMINO_MOVES - s.budget
        if !proven && s.failure != MATE {
            proven = stuckMater(p, flagged)
            if !proven {
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
                s.ruleBudget -= DEEP_MOVES - s.budget
            }
        }
    }
    if !proven {
        return false
    }
    writeCode(p, s.code, 0)
    setPut(s.ruleDead, s.code, 0, 0)
    return true
}

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
private func ruleMove(_ s: Search, _ ply: Int, _ move: Int, _ isExit: Bool) -> Bool {
    let p = s.rulePosition
    let choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1
    for i in 0..<choices {
        if s.ruleBudget <= 0 {
            s.ruleFailure = BUDGET
            return true
        }
        s.ruleBudget -= 1
        let undo = make(p, move, Int(PROMOTIONS[i]))
        var hit = false
        if p.side == s.ruleFlagged && inCheck(p) && standing(p) == MATED {
            s.ruleFailure = MATE
            hit = true
        } else if !isExit {
            hit = ruleHits(s, ply + 1)
        } else if !exitIsDead(s) {
            s.ruleFailure = HORIZON
            hit = true
        }
        unmake(p, undo)
        if hit {
            return true
        }
    }
    return false
}

// The search under a move rule: depth first through the region, the exits of each position first, cut where the
// rule or repetition ends the game and where the clock's bound says that nothing can come in time.
private func ruleHits(_ s: Search, _ ply: Int) -> Bool {
    let p = s.rulePosition
    writeCode(p, s.code, 0)
    if s.useDrawn && setHas(s.drawn, s.code, 0) {
        return false
    }
    let met = setPut(s.ruleSeen, s.code, 0, p.halfmove)
    if met >= 0 {   // met before: again only with a lower clock
        if met <= p.halfmove {
            return false
        }
        setTag(s.ruleSeen, s.code, 0, p.halfmove)
    }
    let left = s.moveRule - p.halfmove
    if left <= 0 {
        return false
    }
    if s.bounded && !inTime(s.clock, p, left) {
        return false
    }
    var c = Context()
    look(p, &c)
    var n = 16 * ply
    var own = men(p, p.side) & ~stuckPawns(p)
    let enemies = men(p, p.side ^ WHITE)
    while own != 0 {
        let from = own.trailingZeroBitCount
        own &= own &- 1
        s.ruleFrom[n] = from
        s.ruleTargets[n] = targetsOf(p, from, &c)
        n += 1
    }
    for i in 16 * ply..<n {
        let from = s.ruleFrom[i]
        let kind = Int(p.board[from]) & 7
        var targets = kind == PAWN ? s.ruleTargets[i] : s.ruleTargets[i] & enemies
        while targets != 0 {
            let to = targets.trailingZeroBitCount
            targets &= targets &- 1
            if ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), true) {
                return true
            }
        }
    }
    for i in 16 * ply..<n {
        let from = s.ruleFrom[i]
        let kind = Int(p.board[from]) & 7
        var targets = kind == PAWN ? 0 : s.ruleTargets[i] & ~enemies
        while targets != 0 {
            let to = targets.trailingZeroBitCount
            targets &= targets &- 1
            if ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), false) {
                return true
            }
        }
    }
    return false
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
private func runRules(_ s: Search, _ p: Position, _ flagged: Int, _ moveRule: Int, _ first: Int) -> Bool {
    var proven = false
    if moveRule > 0 && p.halfmove + MAX_LEFT >= moveRule {
        let stands = standing(p)
        copyPosition(s.rulePosition, p)
        setClear(s.ruleSeen)
        setClear(s.ruleDead)
        s.ruleFlagged = flagged
        s.ruleBudget = RULE_MOVES
        s.ruleFailure = NOTHING
        s.moveRule = moveRule
        s.bounded = p.castling == 0
        if stands != PLAYING {
            proven = p.side != flagged || stands == STALEMATED
            if !proven {
                s.ruleFailure = MATE
            }
        } else {
            clockOpen(s.clock, p, flagged ^ WHITE, moveRule - p.halfmove)
            proven = !ruleHits(s, 0)
        }
        s.moves += RULE_MOVES - (s.ruleBudget > 0 ? s.ruleBudget : 0)
        s.failure = s.ruleFailure
    } else if s.useDrawn {
        let budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES
        copyPosition(s.position, p)
        s.heedDrawn = true
        proven = run(s, flagged, DEEP_PLIES, budget)
        s.heedDrawn = false
        s.moves += budget - s.budget
    }
    return proven
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
public struct Proof {
    public var proven = false
    public var reason = 0
    public var moves = 0
}

private func answer(_ s: Search, _ proven: Bool, _ reason: Int) -> Proof {
    var a = Proof()
    a.proven = proven
    a.reason = reason
    a.moves = s.moves
    return a
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
public func cannotBeMated(_ s: Search, _ p: Position, _ white: Bool, _ moveRule: Int) -> Proof {
    let flagged = white ? WHITE : BLACK
    s.moves = 0
    if materialTest(p, flagged) {
        return answer(s, true, MATERIAL)
    }
    if lockTest(p, askBit(flagged)) != 0 {
        return answer(s, true, LOCK)
    }
    if stalematedSide(p, flagged) {
        return answer(s, true, LOCK)
    }
    copyPosition(s.position, p)
    var proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if proven {
        return answer(s, true, DOMINO)
    }
    let first = s.failure
    if first != MATE {
        if stuckMater(p, flagged) {
            return answer(s, true, STUCK)
        }
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
        s.moves += DEEP_MOVES - s.budget
        if proven {
            return answer(s, true, DEEP)
        }
    }
    s.useDrawn = false
    proven = runRules(s, p, flagged, moveRule, first)
    if proven {
        return answer(s, true, RULES)
    }
    return answer(s, false, s.failure)
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
public let READ = 0
public let SYNTAX = 1
public let KINGS = 2
public let PAWN_RANK = 3
public let OPPONENT_IN_CHECK = 4
public let PAWNS = 5
public let PIECES = 6
public let PROMOTED = 7
public let CAPTURES = 8
public let CHECKS = 9
private let FEN_ERRORS: [String] = [
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
]

// Puts a man (or 0) on a square and returns the one that was there.
@discardableResult
private func put(_ p: Position, _ sq: Int, _ man: Int) -> Int {
    let before = Int(p.board[sq])
    if before != 0 {
        p.bb[before] ^= bit(sq)
        p.bb[before & WHITE] ^= bit(sq)
    }
    if man != 0 {
        p.bb[man] |= bit(sq)
        p.bb[man & WHITE] |= bit(sq)
    }
    p.board[sq] = UInt8(truncatingIfNeeded: man)
    return before
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
@inline(__always)
private func beyond(_ n: Int, _ start: Int) -> Int {
    return n > start ? n - start : 0
}

private func materialProblem(_ p: Position) -> Int {
    for i in 0..<2 {
        let us = i == 0 ? WHITE : BLACK
        let pawns = men(p, us | PAWN).nonzeroBitCount
        let bishops = men(p, us | BISHOP)
        let extra = beyond(men(p, us | QUEEN).nonzeroBitCount, 1) + beyond(men(p, us | ROOK).nonzeroBitCount, 2) + beyond(men(p, us | KNIGHT).nonzeroBitCount, 2) + beyond((bishops & DARK_SQUARES).nonzeroBitCount, 1) + beyond((bishops & ~DARK_SQUARES).nonzeroBitCount, 1)
        if pawns > 8 {
            return PAWNS
        }
        if men(p, us).nonzeroBitCount > 16 {
            return PIECES
        }
        if extra > 8 - pawns {
            return PROMOTED
        }
    }
    let fewest = allocate(9, Int(0))   // [j]: the fewest file changes for the pawns so far, from the first j starting files
    defer { fewest.deallocate() }
    for i in 0..<2 {
        let us = i == 0 ? WHITE : BLACK
        let pawns = men(p, us | PAWN)
        var pawnFile = FILE_A
        if (north(fillNorth(pawns, ALL)) & pawns) == 0 {
            continue   // no two on one file: each may have stayed on its own
        }
        for j in 0..<9 {
            fewest[j] = 0
        }
        for file in 0..<8 {
            let n = (pawns & pawnFile).nonzeroBitCount
            pawnFile = pawnFile << 1
            for _ in 0..<n {
                var left = fewest[0]
                fewest[0] = 99
                for j in 1..<9 {
                    let away = file > j - 1 ? file - (j - 1) : j - 1 - file
                    let here = left + away
                    left = fewest[j]
                    fewest[j] = here < fewest[j - 1] ? here : fewest[j - 1]
                }
            }
        }
        if fewest[8] > 16 - men(p, us ^ WHITE).nonzeroBitCount {
            return CAPTURES
        }
    }
    return READ
}

// The men that check the king on `king`, of colour by.
private func checkers(_ p: Position, _ king: Int, _ by: Int) -> UInt64 {
    let occ = occupied(p)
    let queens = men(p, by | QUEEN)
    return ((by == WHITE ? blackPawnFrom[king] : whitePawnFrom[king]) & men(p, by | PAWN)) | (knightFrom[king] & men(p, by | KNIGHT)) | (rookFrom(king, occ) & (men(p, by | ROOK) | queens)) | (bishopFrom(king, occ) & (men(p, by | BISHOP) | queens))
}

// Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
private func safeWith(_ p: Position, _ a: Int, _ manA: Int, _ b: Int, _ manB: Int, _ c: Int, _ manC: Int) -> Bool {
    let oldA = put(p, a, manA)
    let oldB = put(p, b, manB)
    let oldC = c >= 0 ? put(p, c, manC) : 0
    let safe = !inCheck(p)
    if c >= 0 {
        put(p, c, oldC)
    }
    put(p, b, oldB)
    put(p, a, oldA)
    return safe
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
private func answersAll(_ king: Int, _ checking: UInt64, _ s: Int, _ filled: UInt64) -> Bool {
    var rest = checking & ~bit(s)
    while rest != 0 {
        if (between[(king << 6) | rest.trailingZeroBitCount] & filled) == 0 {
            return false
        }
        rest &= rest &- 1
    }
    return true
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
private func checkExplained(_ p: Position, _ enPassant: Int, _ quiet: Bool) -> Bool {
    let side = p.side
    let mover = side ^ WHITE
    let king = kingSquare(p, side)
    let white = mover == WHITE
    let up = white ? 8 : -8
    let first = white ? 0 : 7
    if enPassant != NO_SQUARE {
        return safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0)
    }
    let checking = checkers(p, king, mover)
    var all = men(p, mover)
    let empty = ~occupied(p)
    // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    // pawn that promoted: each only if one is missing
    let missing = men(p, side).nonzeroBitCount < 16
    let passant = missing && men(p, side | PAWN).nonzeroBitCount < 8
    let promoted = men(p, mover | PAWN).nonzeroBitCount < 8
    let taken = missing && !quiet ? side | KNIGHT : 0
    while all != 0 {
        let s = all.trailingZeroBitCount
        let man = Int(p.board[s])
        let kind = man & 7
        let file = s & 7
        let rank = white ? s >> 3 : 7 - (s >> 3)
        let one = s - up
        all &= all &- 1
        if !quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7) {   // a pawn's advance or capture
            let free = (empty & bit(one)) != 0
            if free && answersAll(king, checking, s, bit(one)) && safeWith(p, one, mover | PAWN, s, 0, -1, 0) {
                return true
            }
            if free && kind == PAWN && rank == 3 && (empty & bit(one - up)) != 0 && answersAll(king, checking, s, bit(one - up)) && safeWith(p, one - up, mover | PAWN, s, 0, -1, 0) {
                return true
            }
            for sideStep in stride(from: -1, through: 1, by: 2) {
                let x = one + sideStep
                if file + sideStep < 0 || file + sideStep > 7 || (empty & bit(x)) == 0 {
                    continue
                }
                if taken != 0 && answersAll(king, checking, s, bit(x)) && safeWith(p, x, mover | PAWN, s, taken, -1, 0) {
                    return true
                }
                if kind == PAWN && passant && rank == 5 && free && answersAll(king, checking, s, bit(x) | bit(one)) && safeWith(p, x, mover | PAWN, s, 0, one, side | PAWN) {
                    return true
                }
            }
        }
        if kind == PAWN {
            continue
        }
        var from = kingFrom[s]   // a piece's move
        if kind == KNIGHT {
            from = knightFrom[s]
        }
        if kind == BISHOP {
            from = bishopFrom(s, occupied(p))
        }
        if kind == ROOK {
            from = rookFrom(s, occupied(p))
        }
        if kind == QUEEN {
            from = rookFrom(s, occupied(p)) | bishopFrom(s, occupied(p))
        }
        from &= empty
        while from != 0 {
            let x = from.trailingZeroBitCount
            from &= from &- 1
            if answersAll(king, checking, s, bit(x)) && safeWith(p, x, man, s, taken, -1, 0) {
                return true
            }
        }
        if kind == KING && rank == 0 && (file == 2 || file == 6) {   // castling, from any two files
            let rook = file == 6 ? s - 1 : s + 1
            if Int(p.board[rook]) != (mover | ROOK) {
                continue
            }
            for kingFile in 1..<7 {
                for rookFile in 0..<8 {
                    let a = 8 * first + kingFile
                    let b = 8 * first + rookFile
                    if rookFile == kingFile || (file == 6) != (rookFile > kingFile) {
                        continue
                    }
                    if ((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0 {
                        continue
                    }
                    if !answersAll(king, checking, rook, bit(a) | bit(b)) {
                        continue
                    }
                    put(p, s, 0)
                    put(p, rook, 0)
                    put(p, a, man)
                    put(p, b, mover | ROOK)
                    let safe = !inCheck(p)
                    put(p, a, 0)
                    put(p, b, 0)
                    put(p, s, man)
                    put(p, rook, mover | ROOK)
                    if safe {
                        return true
                    }
                }
            }
        }
    }
    return false
}

// A letter of a FEN: the man it stands for, or 0.
private func manOf(_ letter: Int) -> Int {
    let small = letter | 32
    let colour = letter == small ? BLACK : WHITE
    if small == 112 {
        return colour | PAWN
    }
    if small == 110 {
        return colour | KNIGHT
    }
    if small == 98 {
        return colour | BISHOP
    }
    if small == 114 {
        return colour | ROOK
    }
    if small == 113 {
        return colour | QUEEN
    }
    if small == 107 {
        return colour | KING
    }
    return 0
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
private func readCastling(_ p: Position, _ text: UnsafeMutablePointer<UInt8>, _ from: Int, _ to: Int) {
    var kingFile = -1
    let rookFiles = allocate(2, Int(0))
    defer { rookFiles.deallocate() }
    rookFiles[0] = -1
    rookFiles[1] = -1
    p.castling = 0
    for i in from..<to {
        let letter = Int(text[i]) | 32
        let white = letter != Int(text[i])
        let us = white ? WHITE : BLACK
        let first = white ? 0 : 56
        let king = kingSquare(p, us) - first
        var file = -1
        if Int(text[i]) == 45 || king < 0 || king > 7 {
            continue
        }
        let rooks = men(p, us | ROOK)
        if letter == 107 {
            for f in king + 1..<8 {
                if (rooks & bit(first + f)) != 0 {
                    file = f
                }
            }
        } else if letter == 113 {
            for f in stride(from: king - 1, through: 0, by: -1) {
                if (rooks & bit(first + f)) != 0 {
                    file = f
                }
            }
        } else if letter >= 97 && letter <= 104 && (rooks & bit(first + letter - 97)) != 0 {
            file = letter - 97
        }
        if file < 0 {
            continue
        }
        let wing = file > king ? 0 : 1
        if (kingFile >= 0 && kingFile != king) || (rookFiles[wing] >= 0 && rookFiles[wing] != file) {
            continue
        }
        kingFile = king
        rookFiles[wing] = file
        let right = (white ? 0 : 2) + wing
        p.castling |= 1 << right
        p.castlingRook[right] = UInt8(truncatingIfNeeded: first + file)
    }
    for sq in 0..<64 {
        p.rightsAt[sq] = 0
    }
    if kingFile >= 0 {
        p.rightsAt[kingFile] = 3
        p.rightsAt[56 + kingFile] = 12
    }
    for wing in 0..<2 {
        if rookFiles[wing] < 0 {
            continue
        }
        p.rightsAt[rookFiles[wing]] = UInt8(truncatingIfNeeded: 1 << wing)
        p.rightsAt[56 + rookFiles[wing]] = UInt8(truncatingIfNeeded: 4 << wing)
    }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
private func readNumber(_ text: UnsafeMutablePointer<UInt8>, _ from: Int, _ to: Int) -> Int {
    var n = 0
    if to == from + 1 && Int(text[from]) == 45 {
        return 0
    }
    for i in from..<to {
        if Int(text[i]) < 48 || Int(text[i]) > 57 {
            return -1
        }
        n = 10 * n + (Int(text[i]) - 48)
        if n > 9999 {
            n = 9999
        }
    }
    return n
}

private func castlingLetter(_ letter: Int) -> Bool {
    let small = letter | 32
    return (small >= 97 && small <= 104) || small == 107 || small == 113
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
private func readFenBytes(_ p: Position, _ text: UnsafeMutablePointer<UInt8>, _ n: Int, _ strict: Bool) -> Int {
    let start = allocate(6, Int(0))
    defer { start.deallocate() }
    let end = allocate(6, Int(0))
    defer { end.deallocate() }
    var fields = 0
    var i = 0
    buildTables()
    for f in 0..<6 {   // the fields; those after the side to move may be missing
        start[f] = 0
        end[f] = 0
    }
    while i < n && fields < 6 {
        while i < n && (Int(text[i]) == 32 || (Int(text[i]) >= 9 && Int(text[i]) <= 13)) {
            i += 1
        }
        if i == n {
            break
        }
        start[fields] = i
        while i < n && Int(text[i]) != 32 && (Int(text[i]) < 9 || Int(text[i]) > 13) {
            i += 1
        }
        end[fields] = i
        fields += 1
    }
    if fields < 2 {
        return SYNTAX
    }
    // the board
    for k in 0..<16 {
        p.bb[k] = 0
    }
    for sq in 0..<64 {
        p.board[sq] = 0
    }
    var rank = 7
    var file = 0
    for k in start[0]..<end[0] {
        let letter = Int(text[k])
        if letter == 47 {
            if file != 8 || rank == 0 {
                return SYNTAX
            }
            rank -= 1
            file = 0
        } else if letter >= 49 && letter <= 56 {
            file += letter - 48
        } else {
            let man = manOf(letter)
            if man == 0 || file > 7 {
                return SYNTAX
            }
            put(p, 8 * rank + file, man)
            file += 1
        }
    }
    if file != 8 || rank != 0 {
        return SYNTAX
    }
    // the other fields
    if end[1] - start[1] != 1 || (Int(text[start[1]]) != 119 && Int(text[start[1]]) != 98) {
        return SYNTAX
    }
    let white = Int(text[start[1]]) == 119
    let rights = end[2] - start[2] > 1 || (fields > 2 && Int(text[start[2]]) != 45)
    if rights {
        for k in start[2]..<end[2] {
            if !castlingLetter(Int(text[k])) {
                return SYNTAX
            }
        }
    }
    var square = NO_SQUARE
    if end[3] - start[3] == 2 {
        let f = Int(text[start[3]]) - 97
        let r = Int(text[start[3] + 1]) - 49
        if !onBoard(f, r) {
            return SYNTAX
        }
        square = 8 * r + f
    } else if fields > 3 && (end[3] - start[3] != 1 || Int(text[start[3]]) != 45) {
        return SYNTAX
    }
    p.side = white ? WHITE : BLACK
    p.enPassant = NO_SQUARE
    p.halfmove = readNumber(text, start[4], end[4])
    if p.halfmove < 0 || readNumber(text, start[5], end[5]) < 0 {
        return SYNTAX
    }
    if men(p, WHITE | KING).nonzeroBitCount != 1 || men(p, BLACK | KING).nonzeroBitCount != 1 {
        return KINGS
    }
    if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0 {
        return PAWN_RANK
    }
    readCastling(p, text, start[2], end[2])
    // the en passant square stands only behind a pawn that has just advanced two squares
    let up = white ? 8 : -8
    if square != NO_SQUARE {
        let stands = (square >> 3) == (white ? 5 : 2) && p.halfmove == 0 && Int(p.board[square]) == 0
        if !stands || Int(p.board[square + up]) != 0 || Int(p.board[square - up]) != ((p.side ^ WHITE) | PAWN) {
            square = NO_SQUARE
        }
    }
    if attackedBy(p, kingSquare(p, p.side ^ WHITE), p.side, occupied(p)) {
        return OPPONENT_IN_CHECK
    }
    if strict {
        let problem = materialProblem(p)
        if problem != READ {
            return problem
        }
        if square != NO_SQUARE && !checkExplained(p, square, false) {
            square = NO_SQUARE
        }
        if square == NO_SQUARE && inCheck(p) && (p.halfmove == 0 || !checkExplained(p, NO_SQUARE, true)) {
            if !checkExplained(p, NO_SQUARE, false) {
                return CHECKS
            }
            p.halfmove = 0   // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if square != NO_SQUARE && canCaptureEnPassant(p, square) {
        p.enPassant = square
    }
    return READ
}

// ==== 14. A game ====

// How a game stands.
public let ONGOING = 0
public let WHITE_MATES = 1
public let BLACK_MATES = 2
public let STALEMATE = 3
public let SEVENTY_FIVE_MOVES = 4
public let FIVEFOLD = 5
public let DEAD_POSITION = 6
public let WHITE_ON_TIME = 7
public let BLACK_ON_TIME = 8
public let WHITE_BY_RESIGNATION = 9
public let BLACK_BY_RESIGNATION = 10
public let DRAW_ON_TIME = 11
public let DRAW_ON_RESIGNATION = 12
public let FIFTY_MOVES = 13
public let THREEFOLD = 14
public let RESULT_NAMES: [String] = [
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
]
public let MAX_HISTORY = 160

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
public final class Game {
    let position = Position()
    public var result = 0   // ONGOING until the game ends
    public var ply = 0   // plies played
    public var repetitions = 0   // how many times the position has occurred
    public var whiteDownAt = 0   // the ply at which each side was proven unable to mate, or -1
    public var blackDownAt = 0
    public var fiftyMoves = false   // the rules it ends at by itself
    public var threefold = false
    public let history = allocate(640, UInt64(0))   // the codes of the positions since the last capture or pawn move
    public var length = 0
    public var passantBefore = false   // of the position before: did an en passant capture stand, a pawn's check?
    public var checkBefore = false
    let search = newSearch()

    public init() { }
    deinit {
        history.deallocate()
    }
}

@inline(__always)
private func sameCode(_ k: UnsafeMutablePointer<UInt64>, _ i: Int, _ j: Int) -> Bool {
    return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3]
}

// The positions before this one that need to come only once more for the game to end.
private func findDrawn(_ g: Game, _ repetition: Int) {
    let s = g.search
    let n = g.length - 1
    s.useDrawn = false
    if n < 4 * (repetition - 2) + 1 {
        return   // a position comes back at the earliest 4 plies later
    }
    setClear(s.drawn)
    for i in 0..<n {
        var times = 0
        for j in stride(from: i, to: n, by: 2) {
            if sameCode(g.history, WORDS * i, WORDS * j) {
                times += 1
            }
        }
        if times >= repetition - 1 && setPut(s.drawn, g.history, WORDS * i, 0) < 0 {
            s.useDrawn = true
        }
    }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
private func lowerFlags(_ g: Game, _ tests: Int) {
    let p = g.position
    let s = g.search
    let ask = (g.blackDownAt < 0 ? ASK_WHITE : 0) | (g.whiteDownAt < 0 ? ASK_BLACK : 0)
    if ask == 0 {
        return
    }
    var proven = tests != 0 ? staticTests(p, ask, tests) : 0
    proven = stalematedSides(p, ask, proven)
    if (ask & ~proven) != 0 {
        let open = ask & ~proven
        proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
        let first = allocate(2, Int(0))
        defer { first.deallocate() }
        var deep = 0
        let me = askBit(p.side)
        for i in 0..<2 {
            first[i] = s.failures[i]
            if (open & ~proven & (1 << i)) != 0 && first[i] != MATE {
                deep |= 1 << i
            }
        }
        if (deep & me) != 0 && stuckMater(p, p.side) {
            proven |= me
            deep &= ~me
        }
        if deep != 0 {
            proven |= runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES)
        }
        if (ask & ~proven) != 0 {
            findDrawn(g, g.threefold ? 3 : 5)
            for i in 0..<2 {
                if (ask & ~proven & (1 << i)) != 0 && runRules(s, p, i == 0 ? WHITE : BLACK, g.fiftyMoves ? 100 : 150, first[i]) {
                    proven |= 1 << i
                }
            }
        }
    }
    if (proven & ASK_BLACK) != 0 {
        g.whiteDownAt = g.ply
    }
    if (proven & ASK_WHITE) != 0 {
        g.blackDownAt = g.ply
    }
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
private func judge(_ g: Game, _ tests: Int) {
    let p = g.position
    let stands = standing(p)
    if stands != PLAYING {
        g.result = stands == STALEMATED ? STALEMATE : p.side == WHITE ? BLACK_MATES : WHITE_MATES
        return
    }
    lowerFlags(g, tests)
    if p.halfmove >= (g.fiftyMoves ? 100 : 150) {
        g.result = g.fiftyMoves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES
    } else if g.repetitions >= (g.threefold ? 3 : 5) {
        g.result = g.threefold ? THREEFOLD : FIVEFOLD
    } else if g.whiteDownAt >= 0 && g.blackDownAt >= 0 {
        g.result = DEAD_POSITION
    }
    g.passantBefore = p.enPassant != NO_SQUARE
    g.checkBefore = pawnCheck(p)
}

private func gameOpen(_ g: Game, _ p: Position, _ fiftyMoves: Bool, _ threefold: Bool) {
    copyPosition(g.position, p)
    g.result = ONGOING
    g.ply = 0
    g.repetitions = 1
    g.whiteDownAt = -1
    g.blackDownAt = -1
    g.fiftyMoves = fiftyMoves
    g.threefold = threefold
    g.length = 1
    writeCode(p, g.history, 0)
    judge(g, TEST_BOTH)
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
@discardableResult
public func gamePlay(_ g: Game, _ from: Int, _ to: Int, _ promotion: Int) -> Bool {
    let p = g.position
    if g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63 {
        return false
    }
    if (men(p, p.side) & bit(from)) == 0 {
        return false
    }
    var c = Context()
    look(p, &c)
    if (targetsOf(p, from, &c) & bit(to)) == 0 {
        return false
    }
    let flags = flagsOf(p, Int(p.board[from]) & 7, from, to)
    let promotes = (flags & FLAG_PROMOTION) != 0
    if promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT) {
        return false
    }
    make(p, from | (to << 6) | (flags << 12), promotion)
    g.ply += 1
    // a position before a capture or a pawn move can never come back
    if p.halfmove == 0 {
        g.length = 0
    }
    if g.length == MAX_HISTORY {
        for i in WORDS..<MAX_HISTORY * WORDS {
            g.history[i - WORDS] = g.history[i]
        }
        g.length -= 1
    }
    let now = WORDS * g.length
    writeCode(p, g.history, now)
    g.length += 1
    g.repetitions = 1
    for i in stride(from: now - 2 * WORDS, through: 0, by: -8) {
        if sameCode(g.history, i, now) {
            g.repetitions += 1
        }
    }
    let tests = p.halfmove == 0 ? TEST_BOTH : g.passantBefore || g.checkBefore ? TEST_LOCK : 0
    judge(g, p.enPassant != NO_SQUARE ? 0 : tests)
    return true
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
public func gameCanClaim(_ g: Game) -> Bool {
    return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3)
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
public func gameVerdict(_ g: Game, _ white: Bool, _ resigns: Bool) -> Int {
    if g.result != ONGOING {
        return g.result
    }
    if (white ? g.blackDownAt : g.whiteDownAt) >= 0 {
        return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME
    }
    if white {
        return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME
    }
    return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME
}

// ==== 15. The rest of the interface ====

/// Why a FEN is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or
/// "checks" (the last five only when strict).
public struct FenError: Error, CustomStringConvertible { public let description: String }

/// Reads a FEN, or throws a FenError. The first call fills the tables: with threads, read one FEN before they start.
public func readFen(_ fen: String, strict: Bool = true) throws -> Position {
    var text = Array(fen.utf8)
    let p = Position(), n = text.count
    let why = text.withUnsafeMutableBufferPointer { b in b.baseAddress.map { readFenBytes(p, $0, n, strict) } ?? SYNTAX }
    if why != READ { throw FenError(description: FEN_ERRORS[why]) }
    return p
}

/// The memory of the searches: one for each thread, for any number of questions.
public func newSearch() -> Search {
    let s = Search()
    setStart(s.seen)
    setStart(s.drawn)
    setStart(s.ruleSeen)
    setStart(s.ruleDead)
    return s
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fiftyMoves and at threefold repetition with threefold; and at a dead position.
public func newGame(_ p: Position, fiftyMoves: Bool = false, threefold: Bool = false) -> Game {
    let g = Game()
    gameOpen(g, p, fiftyMoves, threefold)
    return g
}
