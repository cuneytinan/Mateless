/// Mateless's lock detector, full version, in its simplest form.
///
/// Can a side never be mated? The lock detector answers yes when pawns, kings and bishops (and
/// knights, rooks or queens boxed in by their own men) form a structure that no series of legal
/// moves can open (FIDE 5.2.2 dead position, 6.9 flag fall). It reads bitboards and the side to
/// move and searches nothing: only its last rule looks at moves, those of kings, pawns and bishops,
/// two plies at most.
///
/// The fast version (lock/swift/Lock.swift in Mateless's repository) grows each king's reach, the
/// pawns that can never move, and the squares where each side may take a pawn, until nothing
/// changes; the structure leaks if a pawn can promote or capture, a bishop can reach a pawn's path,
/// or the king asked about can reach a square the other side attacks without a sure flight. This
/// version keeps all of it, tries each king frozen on its square too (a wall for both sides), and
/// adds, each only where its situation is on the board:
///   - open pawn pairs: a white and a black pawn on one file with one empty square between them;
///     the reachable positions split into families by what the pair's pawns have done (neither
///     moved, the white one stepped into the gap, the black one did), up to 3 pairs;
///   - boxed knights, rooks and queens: a piece whose every step square holds one of its own men
///     that never moves, and that no enemy king or bishop reaches, never moves nor falls; such a man
///     is a fixed pawn, another boxed piece, a still bishop (every diagonal neighbour held so, and
///     out of the enemy king's and bishops' reach) or the piece's own frozen king (its side with no
///     castling right left and not standing where a castle leaves it beside its rook);
///   - twin bishops: two bishops of one side on one colour no longer fail it; the mating net leaves
///     out its second flight rule where they may hold both flights;
///   - the stalemate guard: a pawn the enemy king may take stays a wall if taking it always
///     stalemates its owner;
///   - the check seed: a king in a pawn's check starts its reach from the squares it can step to;
///   - the stuck mater: whatever the flagged side plays, the mater is left without a move;
///   - the forced step: a king in a pawn's check with one legal move, a step: the lock of the
///     position after it;
///   - the stalemated flagged side: a king and pawns that, whatever the mater (a king, pawns and
///     bishops) plays, is left without a legal move and out of check, now or after the one legal
///     move it has.
/// A possible en passant capture fails it at once. Sound, not complete: a structure it passes can
/// never be opened; one it fails may still be dead.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63. A set of squares (a bitboard) is a `UInt64`.
public enum Lock {
    typealias Set = UInt64

    private static let all = ~Set(0)  // every square
    private static let fileA: Set = 0x0101010101010101
    private static let fileH: Set = 0x8080808080808080
    private static let rank1: Set = 0x00000000000000FF
    private static let rank3: Set = 0x0000000000FF0000
    private static let rank6: Set = 0x0000FF0000000000
    private static let rank8: Set = 0xFF00000000000000
    private static let dark: Set = 0xAA55AA55AA55AA55  // the dark squares; a1 is dark
    private static let maxPairs = 3  // the most open pairs the families are split on (3^3 = 27)

    private static func north(_ s: Set) -> Set { s << 8 }
    private static func south(_ s: Set) -> Set { s >> 8 }
    private static func sideways(_ s: Set) -> Set { ((s << 1) & ~fileA) | ((s >> 1) & ~fileH) }

    /// s and every square next to it
    private static func zone(_ s: Set) -> Set {
        let v = s | north(s) | south(s)
        return v | sideways(v)
    }

    /// the squares next to s
    private static func steps(_ s: Set) -> Set { zone(s) & ~s }

    /// the squares diagonally next to s
    private static func diagonal(_ s: Set) -> Set { sideways(north(s) | south(s)) }

    /// the squares a knight on s goes to
    private static func knight(_ s: Set) -> Set {
        let one = sideways(s)
        let two = ((s << 2) & ~(fileA | (fileA << 1))) | ((s >> 2) & ~(fileH | (fileH >> 1)))
        return north(north(one)) | south(south(one)) | north(two) | south(two)
    }

    private static func count(_ s: Set) -> Int { s.nonzeroBitCount }

    /// Every square reachable from g by steps north through squares of p.
    private static func fillNorth(_ from: Set, _ through: Set) -> Set {
        var g = from, p = through
        g |= p & (g << 8)
        p &= p << 8
        g |= p & (g << 16)
        p &= p << 16
        return g | (p & (g << 32))
    }

    /// Every square reachable from g by steps south through squares of p.
    private static func fillSouth(_ from: Set, _ through: Set) -> Set {
        var g = from, p = through
        g |= p & (g >> 8)
        p &= p >> 8
        g |= p & (g >> 16)
        p &= p >> 16
        return g | (p & (g >> 32))
    }

    /// Every square a king may reach from k through squares of m.
    private static func flood(_ from: Set, _ m: Set) -> Set {
        var k = from
        while true {
            let a = k | (zone(k) & m)
            if a == k { return k }
            k = a
        }
    }

    /// What the lock detector reads from a position.
    public struct Pieces: Sendable {
        public var whitePawns: UInt64 = 0, blackPawns: UInt64 = 0
        public var whiteKing: UInt64 = 0, blackKing: UInt64 = 0
        public var whiteBishops: UInt64 = 0, blackBishops: UInt64 = 0
        public var whiteKnights: UInt64 = 0, blackKnights: UInt64 = 0
        public var whiteRooks: UInt64 = 0, blackRooks: UInt64 = 0
        public var whiteQueens: UInt64 = 0, blackQueens: UInt64 = 0
        public var whiteToMove = true
        public var enPassant = false  // the side to move can capture en passant
        public var whiteCastles = false  // White has a castling right (its king and that rook in place)
        public var blackCastles = false

        public init() {}

        /// Has the board a bishop, knight, rook or queen?
        fileprivate var hasPieces: Bool {
            let minor = whiteBishops | blackBishops | whiteKnights | blackKnights
            return minor | whiteRooks | blackRooks | whiteQueens | blackQueens != 0
        }
    }

    /// Where a family's kings' reaches, capture squares and bishops' reaches start.
    private struct Start {
        var wKing: Set = 0, bKing: Set = 0
        var wTake: Set = 0, bTake: Set = 0
        var wBish: Set = 0, bBish: Set = 0
    }

    /// What one level leaves for the mating net (and for the families after it).
    private struct Sets {
        var wCone: Set, bCone: Set
        var wFixed: Set, bFixed: Set
        var wGuard: Set, bGuard: Set
        var reach: Start  // the kings' reaches, the capture squares and the bishops' reaches

        /// Has anything changed since then?
        func differs(from s: Sets) -> Bool {
            if wCone != s.wCone || bCone != s.bCone || wFixed != s.wFixed || bFixed != s.bFixed { return true }
            if wGuard != s.wGuard || bGuard != s.bGuard { return true }
            let a = reach, b = s.reach
            if a.wKing != b.wKing || a.bKing != b.bKing || a.wTake != b.wTake { return true }
            return a.bTake != b.bTake || a.wBish != b.wBish || a.bBish != b.bBish
        }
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
            let sq: Set = 1 << Set(8 * rank + file)
            file += 1
            switch c {
            case "P": p.whitePawns |= sq
            case "p": p.blackPawns |= sq
            case "K": p.whiteKing |= sq
            case "k": p.blackKing |= sq
            case "B": p.whiteBishops |= sq
            case "b": p.blackBishops |= sq
            case "N": p.whiteKnights |= sq
            case "n": p.blackKnights |= sq
            case "R": p.whiteRooks |= sq
            case "r": p.blackRooks |= sq
            case "Q": p.whiteQueens |= sq
            default: p.blackQueens |= sq
            }
        }
        p.whiteToMove = fields.count < 2 || fields[1] == "w"
        if fields.count > 3, fields[3] != "-" {
            let ep = Array(fields[3].utf8)  // a1 is the bytes 97 and 49
            let target: Set = 1 << (Set(ep[0]) - 97 + 8 * (Set(ep[1]) - 49))
            p.enPassant = p.whiteToMove
                ? sideways(south(target)) & p.whitePawns != 0
                : sideways(north(target)) & p.blackPawns != 0
        }
        guard fields.count > 2, fields[2] != "-" else { return p }
        for c in fields[2].utf8 {
            let white = c < 97, back = white ? rank1 : rank8  // capital letters are White's
            let king = (white ? p.whiteKing : p.blackKing) & back
            let rooks = (white ? p.whiteRooks : p.blackRooks) & back
            if king == 0 { continue }  // a right without its king in place does not count
            let kf = squareOf(king) % 8, files = squares(rooks).map { squareOf($0) % 8 }
            let letter = Int(white ? c : c - 32) - 65  // A is 0; K is 10, Q is 16
            let ok: Bool
            switch letter {
            case 10: ok = files.contains { $0 > kf }
            case 16: ok = files.contains { $0 < kf }
            default: ok = letter != kf && files.contains(letter)
            }
            if ok && white { p.whiteCastles = true }
            if ok && !white { p.blackCastles = true }
        }
        return p
    }

    /// The one-square sets of s.
    private static func squares(_ s: Set) -> [Set] {
        var rest = s, out: [Set] = []
        while rest != 0 {
            let b = rest & (0 &- rest)
            out.append(b)
            rest ^= b
        }
        return out
    }

    /// The square of a one-square set.
    private static func squareOf(_ b: Set) -> Int { b.trailingZeroBitCount }

    /// Can White (`white` = true) or Black never be mated, by the lock detector?
    public static func cannotBeMated(_ p: Pieces, white: Bool) -> Bool {
        locked(p, white) || stalematedFlagged(p, white)
    }

    /// The lock: no series of legal moves opens the structure for the side asked about.
    private static func locked(_ p: Pieces, _ white: Bool) -> Bool {
        if let after = forcedStep(p) { return locked(after, white) }
        let wx = p.whiteKnights | p.whiteRooks | p.whiteQueens
        let bx = p.blackKnights | p.blackRooks | p.blackQueens
        if wx | bx != 0 { return boxedLock(p, white, wx, bx) }
        if p.enPassant { return false }
        let gaps = north(p.whitePawns) & south(p.blackPawns) & ~(p.whitePawns | p.blackPawns)
        for frozen in levels(p, 0, 0) {
            if gaps != 0 {
                let f = families(p, gaps, frozen, white)
                if f == .lock { return true }
                // family A, the level with more walls, leaked: the level leaks too
                if f == .refuted { continue }
            }
            if let s = level(p, frozen, LevelIn(p, guarded: true)), !netLeaks(p, s, white, 0) { return true }
        }
        return materStuck(p, white)
    }

    /// The levels: both kings free (0), then each king frozen on its square (a wall for both sides)
    /// when every square around it is held or attacked by a pawn (or holds one of its own pieces, wOwn
    /// or bOwn, where boxed pieces are on the board).
    private static func levels(_ p: Pieces, _ wOwn: Set, _ bOwn: Set) -> [Set] {
        let attacked = sideways(north(p.whitePawns) | south(p.blackPawns))
        let held = p.whitePawns | p.blackPawns | attacked
        var out: [Set] = [0]
        if steps(p.whiteKing) & ~(held | wOwn) == 0 { out.append(p.whiteKing) }
        if steps(p.blackKing) & ~(held | bOwn) == 0 { out.append(p.blackKing) }
        return out
    }

    /// May this side's king hold a boxed piece's step square (when frozen)? Not with a castling right
    /// left (a castling rook may stand beside its king, in Chess960, and castling moves it), and not
    /// where a castle leaves it beside its rook (g1 with a rook on f1, c1 with one on d1; g8, f8, c8,
    /// d8): a castle leaves the halfmove clock as it is, so the lock is not asked after one.
    private static func kingWall(_ p: Pieces, _ white: Bool) -> Bool {
        let king = white ? p.whiteKing : p.blackKing, rooks = white ? p.whiteRooks : p.blackRooks
        let g: Set = 1 << (white ? 6 : 62), c: Set = 1 << (white ? 2 : 58)
        let castled = ((king & g) >> 1) | ((king & c) << 1)
        return !(white ? p.whiteCastles : p.blackCastles) && rooks & castled == 0
    }

    /// The still bishops among b: every diagonal neighbour held for good (held: fixed pawns and boxed
    /// pieces of their colour) or by another still bishop, and out of the enemy king's and bishops'
    /// reach. Such a bishop never moves and is never taken (a pawn taking it fails the bishop contact
    /// test). The largest such set.
    private static func stillBishops(_ b: Set, _ held: Set, _ reach: Set) -> Set {
        var s = b & ~reach
        while true {
            var n: Set = 0
            for q in squares(s) where diagonal(q) & ~(held | s) == 0 { n |= q }
            if n == s { return s }
            s = n
        }
    }

    /// The inputs of a level beyond the position: the pawns (a family has a pair's pawn moved into
    /// its gap); v: walls for both sides (the gaps of a family's pairs that stay); start: where the
    /// kings' reaches, capture squares and bishops' reaches start (a family's); wx, bx, ws, bs: the
    /// boxed pieces' candidates and their step squares; guarded: the stalemate guard and the check seed
    /// (plain levels only).
    private struct LevelIn {
        var wp: Set, bp: Set
        var v: Set = 0
        var start: Start?
        var wx: Set = 0, bx: Set = 0
        var ws: Set = 0, bs: Set = 0
        var guarded: Bool

        init(_ p: Pieces, guarded: Bool = false) {
            wp = p.whitePawns
            bp = p.blackPawns
            self.guarded = guarded
        }
    }

    /// One level: the fixed point of the walls, the pawns that can never move, the kings' reaches, the
    /// squares where each side may take a pawn, the pawns' cones and the bishops' reaches. Returns the
    /// sets the mating net reads, or nil when the structure leaks whichever side is asked about.
    private static func level(_ p: Pieces, _ frozen: Set, _ o: LevelIn) -> Sets? {
        let wp = o.wp, bp = o.bp, wk = p.whiteKing, bk = p.blackKing, wx = o.wx, bx = o.bx
        let v = o.v | frozen
        let frozenWhite = frozen & wk != 0
        let frozenBlack = !frozenWhite && frozen != 0
        let nearFrozenBlack = frozenBlack ? zone(bk) : 0
        let nearFrozenWhite = frozenWhite ? zone(wk) : 0
        let (wSeed, bSeed) = o.guarded && frozen == 0 ? checkSeed(p) : (wk, bk)
        let start = o.start ?? Start(
            wKing: wSeed, bKing: bSeed, wTake: wSeed, bTake: bSeed, wBish: p.whiteBishops, bBish: p.blackBishops)
        let guards = o.guarded ? all : 0  // nothing is taken yet
        var s = Sets(wCone: wp, bCone: bp, wFixed: wp, bFixed: bp, wGuard: guards, bGuard: guards, reach: start)
        while true {
            let r = s.reach
            var n = s
            // Boxed: the pieces no enemy king or bishop reaches. Walls: pawns the other side can never
            // take (or whose capture stalemates their owner), the frozen king, the gaps, boxed pieces.
            let boxed = (wx & ~(r.bKing | r.bBish)) | (bx & ~(r.wKing | r.wBish))
            let wWall = (wp & ~(r.bTake & ~s.wGuard)) | v | boxed
            let bWall = (bp & ~(r.wTake & ~s.bGuard)) | v | boxed
            n.wFixed = s.wFixed & wWall & south(bWall | s.wFixed)
            n.bFixed = s.bFixed & bWall & north(wWall | s.bFixed)
            n.wCone = fillNorth(s.wCone, ~bWall)
            n.bCone = fillSouth(s.bCone, ~wWall)
            // The kings: never onto a fixed pawn, a square it attacks, or next to the frozen king; with
            // boxed pieces on the board, never onto its own boxed pieces and still bishops either.
            let bHit = sideways(south(n.bFixed)), wHit = sideways(north(n.wFixed))
            var wOwn: Set = 0, bOwn: Set = 0
            if wx | bx != 0 {
                let w = wx & boxed, b = bx & boxed
                wOwn = w | stillBishops(p.whiteBishops, n.wFixed | w, r.bKing | r.bBish)
                bOwn = b | stillBishops(p.blackBishops, n.bFixed | b, r.wKing | r.wBish)
            }
            n.reach.wKing = flood(r.wKing, ~(n.wFixed | bHit | nearFrozenBlack | wOwn))
            n.reach.bKing = flood(r.bKing, ~(n.bFixed | wHit | nearFrozenWhite | bOwn))
            let open = ~(n.wFixed | n.bFixed)
            while true {
                let a = n.reach.wBish | (diagonal(n.reach.wBish) & open)
                let d = n.reach.bBish | (diagonal(n.reach.bBish) & open)
                if a == n.reach.wBish && d == n.reach.bBish { break }
                n.reach.wBish = a
                n.reach.bBish = d
            }
            // A side may take a pawn where its king goes, and on any square a pawn may walk into.
            var t = r.bTake | n.reach.bKing
            n.reach.bTake = t | south(fillSouth(t & ~bWall, ~bWall))
            t = r.wTake | n.reach.wKing
            n.reach.wTake = t | north(fillNorth(t & ~wWall, ~wWall))
            if o.guarded {
                let block = n.wFixed | n.bFixed
                let wHasB = p.whiteBishops != 0, bHasB = p.blackBishops != 0
                n.wGuard = wHasB ? 0 : stalemateGuard(
                    wp & n.reach.bTake & n.wFixed, own: wp, ownFixed: n.wFixed, reach: n.reach.wKing,
                    shut: n.wFixed | bHit, enemyKing: n.reach.bKing, enemyBishops: bHasB, block: block)
                n.bGuard = bHasB ? 0 : stalemateGuard(
                    bp & n.reach.wTake & n.bFixed, own: bp, ownFixed: n.bFixed, reach: n.reach.bKing,
                    shut: n.bFixed | wHit, enemyKing: n.reach.wKing, enemyBishops: wHasB, block: block)
            }
            let changed = n.differs(from: s)
            s = n
            if !changed { break }
        }
        let r = s.reach
        if (s.wCone & rank8) | (s.bCone & rank1) != 0 { return nil }  // a pawn can promote
        let wHits = north(sideways(s.wCone)), bHits = south(sideways(s.bCone))
        if (wHits & (s.bCone | bx)) | (bHits & wx) != 0 { return nil }  // a pawn can capture
        if (frozenWhite && r.wKing != wk) || (frozenBlack && r.bKing != bk) { return nil }  // the frozen king can move
        // a bishop meets a pawn's path
        if (diagonal(r.wBish) & s.bCone) | (diagonal(r.bBish) & s.wCone) != 0 { return nil }
        // A piece may step: a step square not held by a fixed pawn, a boxed piece or a still bishop of
        // its colour, or by its frozen king (where the king may be a wall).
        if wx | bx != 0 {
            let w = s.wFixed | (wx & ~(r.bKing | r.bBish)), b = s.bFixed | (bx & ~(r.wKing | r.wBish))
            let wStill = stillBishops(p.whiteBishops, w, r.bKing | r.bBish)
            let bStill = stillBishops(p.blackBishops, b, r.wKing | r.wBish)
            let wKw = frozenWhite && kingWall(p, true) ? wk : 0
            let bKw = frozenBlack && kingWall(p, false) ? bk : 0
            if (o.ws & ~(w | wStill | wKw)) | (o.bs & ~(b | bStill | bKw)) != 0 { return nil }
        }
        if s.wGuard | s.bGuard != 0 {
            // A king that takes a guarded pawn ends the game: for the mating net, the kings' reaches
            // again, now stopping at the enemy's guarded pawns.
            let bHit = sideways(south(s.bFixed)), wHit = sideways(north(s.wFixed))
            s.reach.wKing = flood(wSeed, ~(s.wFixed | bHit | nearFrozenBlack | (bp & s.bGuard)))
            s.reach.bKing = flood(bSeed, ~(s.bFixed | wHit | nearFrozenWhite | (wp & s.wGuard)))
        }
        return s
    }

    /// The mating net: can the other side's pawns and bishops catch the king asked about? occ: squares
    /// that stand occupied for good besides (the boxed pieces').
    private static func netLeaks(_ p: Pieces, _ s: Sets, _ white: Bool, _ occ: Set) -> Bool {
        let r = s.reach
        let attack: Set, reach: Set, free: Set, spare: Set, twins: Set
        if white {
            attack = diagonal(r.bBish) | sideways(south(s.bCone))
            reach = r.wKing
            free = ~(s.wCone | occ | zone(r.bKing) | attack)  // never occupied, attacked or next to the mater
            spare = free & ~r.wBish  // ... nor reached by the king's own bishops
            twins = p.whiteBishops
        } else {
            attack = diagonal(r.wBish) | sideways(north(s.wCone))
            reach = r.bKing
            free = ~(s.bCone | occ | zone(r.wKing) | attack)
            spare = free & ~r.bBish
            twins = p.blackBishops
        }
        // A king next to a spare square, or with free squares beside it both ways, always has a flight.
        // The second rule counts on at most one of the king's own bishops on the colour of those two
        // squares (the colour opposite the king's): not on the king squares where it has two or more.
        let noPair = (count(twins & dark) > 1 ? ~dark : 0) | (count(twins & ~dark) > 1 ? dark : 0)
        let beside = sideways(spare) | north(spare) | south(spare)
        let flight = beside | ((north(free) | south(free)) & sideways(free) & ~noPair)
        return attack & reach & ~flight != 0
    }

    /// The check seed: the side to move is in a pawn's check, so its king must step now, to a square it
    /// can step to (not its own pawn, not a square an enemy pawn attacks, not next to the enemy king);
    /// its reach starts there. Not when it has no such square (that may be a mate now), when one of its
    /// pawns can take a checking pawn, or with a bishop on the board. The kings' starting sets.
    private static func checkSeed(_ p: Pieces) -> (Set, Set) {
        let wp = p.whitePawns, bp = p.blackPawns, wk = p.whiteKing, bk = p.blackKing, white = p.whiteToMove
        if p.whiteBishops | p.blackBishops != 0 { return (wk, bk) }
        let k = white ? wk : bk, own = white ? wp : bp
        let checkers = white ? sideways(north(k)) & bp : sideways(south(k)) & wp
        if checkers == 0 { return (wk, bk) }
        let attacked = white ? sideways(south(bp)) : sideways(north(wp))
        let to = steps(k) & ~own & ~attacked & ~steps(white ? bk : wk)
        let takers = sideways(white ? south(checkers) : north(checkers)) & own
        if to == 0 || takers != 0 { return (wk, bk) }
        return white ? (to, bk) : (wk, to)
    }

    /// The stalemate guard: of the owner's fixed pawns `cand` (which the enemy king may take), those
    /// whose capture always stalemates the owner. The owner must have nothing else that moves (every
    /// other pawn fixed; no bishop, which the caller sees to). reach: where the owner's king may stand;
    /// shut: squares it can never step to (own fixed pawns, squares the enemy's fixed pawns attack);
    /// enemyKing: the enemy king's reach; block: squares a bishop's line never crosses.
    private static func stalemateGuard(
        _ cand: Set, own: Set, ownFixed: Set, reach: Set, shut: Set, enemyKing: Set, enemyBishops: Bool, block: Set
    ) -> Set {
        if own & ~ownFixed != 0 { return 0 }
        var guarded: Set = 0
        for pawn in squares(cand) {
            let near = steps(pawn)
            let from = near & enemyKing  // where the enemy king takes from
            let x = shut | near | pawn  // after the capture, the owner's king may not step there
            // the owner's king, not defending the pawn: it has a square to step to, or the capture
            // uncovers a check
            let free = squares(reach & ~(near | pawn)).contains { king in
                steps(king) & ~x != 0 || enemyBishops && rayMeets(king, block | pawn, from)
            }
            if !free { guarded |= pawn }
        }
        return guarded
    }

    /// Does a diagonal line from the square `king`, stopped by `block`, meet a square of `o`?
    private static func rayMeets(_ king: Set, _ block: Set, _ o: Set) -> Bool {
        let sq = squareOf(king)
        for (df, dr) in diagonals {
            var f = sq % 8 + df, r = sq / 8 + dr
            while f >= 0 && f < 8 && r >= 0 && r < 8 {
                let s: Set = 1 << Set(8 * r + f)
                if o & s != 0 { return true }
                if block & s != 0 { break }
                f += df
                r += dr
            }
        }
        return false
    }

    /// What the families say: `lock` none of them leaks to the king asked about, `refuted` family A (no
    /// pair's pawn has moved) does, `none` otherwise.
    private enum Family { case lock, refuted, none }

    /// The families of the open pairs at one level.
    private static func families(_ p: Pieces, _ gaps: Set, _ frozen: Set, _ white: Bool) -> Family {
        // per pair: the gap, the white pawn below it, the black pawn above it
        let pairs = squares(gaps).map { gap in (gap, south(gap), north(gap)) }
        if pairs.count > maxPairs { return .none }
        var sets: [Sets] = []
        for f in 0..<[1, 3, 9, 27][pairs.count] {
            // Family f: digit i (base 3) says what pair i's pawns have done: 0 neither, 1 the white one
            // stepped into the gap, 2 the black one did. Its sets start from those of the family it is
            // reached from (the same with pair i's pawns in place), minus the gap.
            var o = LevelIn(p)
            var start = Start()
            if f == 0 {
                start = Start(
                    wKing: p.whiteKing, bKing: p.blackKing, wTake: p.whiteKing, bTake: p.blackKing,
                    wBish: p.whiteBishops, bBish: p.blackBishops)
            }
            var stay: [(Set, Set)] = []
            var q = f, three = 1  // three: 3^i
            for (gap, w, b) in pairs {
                let d = q % 3
                if d == 0 {
                    o.v |= gap  // the gap stays: a wall for both sides' pawns
                    stay.append((w, b))
                } else {
                    if d == 1 { o.wp = (o.wp & ~w) | gap } else { o.bp = (o.bp & ~b) | gap }
                    let r = sets[f - d * three].reach
                    start.wKing |= r.wKing & ~gap
                    start.bKing |= r.bKing & ~gap
                    start.wTake |= r.wTake
                    start.bTake |= r.bTake
                    start.wBish |= r.wBish & ~gap
                    start.bBish |= r.bBish & ~gap
                }
                q /= 3
                three *= 3
            }
            o.start = start
            guard let s = level(p, frozen, o) else { return f == 0 ? .refuted : .none }
            // The pairs that stay: both pawns must never move.
            for (w, b) in stay where (w & ~s.wFixed) | (b & ~s.bFixed) != 0 { return .none }
            if netLeaks(p, s, white, 0) { return f == 0 ? .refuted : .none }
            sets.append(s)
        }
        return .lock
    }

    /// With knights, rooks or queens on the board: every one of them must be boxed in by its own pawns
    /// and pieces (bishops and the king among them: the level checks that they never move); then the
    /// levels, with the boxed pieces as walls and no flight onto their squares.
    private static func boxedLock(_ p: Pieces, _ white: Bool, _ wx: Set, _ bx: Set) -> Bool {
        let wOwn = p.whitePawns | wx | p.whiteBishops | (kingWall(p, true) ? p.whiteKing : 0)
        let bOwn = p.blackPawns | bx | p.blackBishops | (kingWall(p, false) ? p.blackKing : 0)
        var o = LevelIn(p)
        o.wx = wx
        o.bx = bx
        o.ws = boxSteps(p.whiteKnights, p.whiteRooks | p.whiteQueens, p.whiteQueens)
        o.bs = boxSteps(p.blackKnights, p.blackRooks | p.blackQueens, p.blackQueens)
        if (o.ws & ~wOwn) | (o.bs & ~bOwn) != 0 || p.enPassant { return false }
        for frozen in levels(p, wx | p.whiteBishops, bx | p.blackBishops) {
            if let s = level(p, frozen, o), !netLeaks(p, s, white, wx | bx) { return true }
        }
        return false
    }

    /// The step squares of one side's knights, rooks (and queens: o) and queens.
    private static func boxSteps(_ knights: Set, _ o: Set, _ queens: Set) -> Set {
        sideways(o) | north(o) | south(o) | diagonal(queens) | knight(knights)
    }

    /// The stuck mater: the flagged side is to move and, whatever it plays, the mater has no legal move
    /// left (kings and pawns only): the game ends at the mater's turn.
    private static func materStuck(_ p: Pieces, _ white: Bool) -> Bool {
        if p.whiteToMove != white || p.enPassant || p.hasPieces { return false }
        let fp = white ? p.whitePawns : p.blackPawns, mp = white ? p.blackPawns : p.whitePawns
        let fk = white ? p.whiteKing : p.blackKing, mk = white ? p.blackKing : p.whiteKing
        let occ = fp | mp | fk | mk
        func fwd(_ s: Set) -> Set { white ? north(s) : south(s) }  // the flagged side's ahead
        func back(_ s: Set) -> Set { white ? south(s) : north(s) }  // ... and behind
        // A mater's pawn with an empty square ahead is never stuck; then only a stalemate now is left to
        // find, which a flagged pawn's push rules out.
        if back(mp) & ~occ != 0 && fwd(fp) & ~occ != 0 { return false }
        let fAttack = sideways(fwd(fp)), mAttack = sideways(back(mp))
        if fAttack & (mp | mk) != 0 { return false }  // 1. the flagged side has no capture
        let single = fwd(fp) & ~occ
        let double = fwd(single & (white ? rank3 : rank6)) & ~occ
        let pushes = single | double
        let near = steps(mk)
        let kingTo = steps(fk) & ~fp & ~mAttack & ~near  // the flagged king's steps now
        let inCheck = fk & mAttack != 0
        if inCheck && kingTo == 0 { return false }  // mated now
        let stays = pushes != 0 && !inCheck  // a pawn may move instead of the king
        if kingTo == 0 && !stays { return true }  // no move, no check: stalemate now
        // The squares next to every square the flagged king may stand on after its move.
        var cover = stays ? steps(fk) : all
        for k in squares(kingTo) { cover &= steps(k) }
        // 2. the mater's pawns are blocked by men that stay, and attack no flagged pawn
        let blockers = fp | mp | mk | (kingTo != 0 ? 0 : fk)
        if (back(mp) & ~blockers) | (mAttack & fp) != 0 { return false }
        // 3. every square next to the mater's king: its own pawn, attacked by a flagged pawn that cannot
        //    move now, or next to the flagged king wherever it goes
        let still = fp & back(fwd(fp) & occ)
        if near & ~(mp | sideways(fwd(still)) | cover) != 0 { return false }
        // 4. no push lands where a mater's pawn attacks or next to its king, nor lets it take en passant
        return (pushes & (mAttack | near)) | (double & sideways(mp)) == 0
    }

    /// The forced step: the side to move is in a pawn's check, with kings and pawns only, and its one
    /// legal move is a step of its king. The position after it, or nil.
    private static func forcedStep(_ p: Pieces) -> Pieces? {
        if p.enPassant || p.hasPieces { return nil }
        let white = p.whiteToMove
        let k = white ? p.whiteKing : p.blackKing, ek = white ? p.blackKing : p.whiteKing
        let own = white ? p.whitePawns : p.blackPawns, enemy = white ? p.blackPawns : p.whitePawns
        let checkers = sideways(white ? north(k) : south(k)) & enemy
        if checkers == 0 { return nil }
        let attacked = sideways(white ? south(enemy) : north(enemy))
        let to = steps(k) & ~own & ~attacked & ~steps(ek)
        if count(to) != 1 { return nil }
        // a pawn may take instead
        if sideways(white ? south(checkers) : north(checkers)) & own != 0 { return nil }
        var q = p
        q.whiteToMove = !white
        if white {
            q.whiteKing = to
            q.blackPawns &= ~to
        } else {
            q.blackKing = to
            q.whitePawns &= ~to
        }
        return q
    }

    // MARK: The stalemated flagged side
    // Men as an array of 12 sets: White's pawns, knights, bishops, rooks, queens and king, then Black's.

    private static let diagonals = [(1, 1), (-1, 1), (1, -1), (-1, -1)]
    private static let lines = [(1, 0), (-1, 0), (0, 1), (0, -1)]

    /// A move: from, to, kind, kind after it, a pawn taken en passant, the square a double step passes.
    private struct Move {
        var from: Set, to: Set
        var kind: Int, now: Int
        var victim: Set = 0, passed: Set = 0
    }

    /// The squares from the square s in the direction (df, dr), up to the first man (included).
    private static func ray(_ s: Set, _ df: Int, _ dr: Int, _ occ: Set) -> Set {
        let sq = squareOf(s)
        var f = sq % 8 + df, r = sq / 8 + dr, out: Set = 0
        while f >= 0 && f < 8 && r >= 0 && r < 8 {
            let t: Set = 1 << Set(8 * r + f)
            out |= t
            if occ & t != 0 { break }
            f += df
            r += dr
        }
        return out
    }

    /// The squares from each square of s in each of the directions, up to the first man (included).
    private static func rays(_ s: Set, _ directions: [(Int, Int)], _ occ: Set) -> Set {
        var a: Set = 0
        for b in squares(s) {
            for (df, dr) in directions { a |= ray(b, df, dr, occ) }
        }
        return a
    }

    /// Every man of side (0 White, 1 Black).
    private static func men(_ m: [Set], _ side: Int) -> Set { m[6 * side..<6 * side + 6].reduce(0, |) }

    /// Every square the men of side attack, the board occupied as occ.
    private static func attacks(_ m: [Set], _ side: Int, _ occ: Set) -> Set {
        let b = 6 * side
        let near = sideways(side == 0 ? north(m[b]) : south(m[b])) | knight(m[b + 1]) | steps(m[b + 5])
        return near | rays(m[b + 2] | m[b + 4], diagonals, occ) | rays(m[b + 3] | m[b + 4], lines, occ)
    }

    /// The legal moves of side, to move, which has a king, pawns and bishops only, the kinds 0 to 5
    /// (pawn, knight, bishop, rook, queen, king); a promotion is four moves. ep: the square behind the
    /// other side's double step (0: none).
    private static func legalMoves(_ m: [Set], _ side: Int, _ ep: Set) -> [Move] {
        let b = 6 * side, o = 6 * (1 - side)
        let own = men(m, side), occ = men(m, 0) | men(m, 1), k = m[b + 5]
        let them = men(m, 1 - side) & ~m[o + 5]
        let fwd = side == 0 ? north : south
        let kingTo = steps(k) & ~own & ~attacks(m, 1 - side, occ & ~k)
        var moves = squares(kingTo).map { Move(from: k, to: $0, kind: 5, now: 5) }
        // checks on the king, and the men pinned to it (each may move along its line only)
        var checkers = (sideways(fwd(k)) & m[o]) | (knight(k) & m[o + 1]), block = all
        var pins: [Set: Set] = [:]
        for (directions, sliders) in [(diagonals, m[o + 2] | m[o + 4]), (lines, m[o + 3] | m[o + 4])] {
            for (df, dr) in directions {
                let r = ray(k, df, dr, occ), first = r & occ
                if first & sliders != 0 {
                    checkers |= first
                    block = r
                } else if first & own != 0 {
                    let beyond = ray(first, df, dr, occ)
                    if beyond & occ & sliders != 0 { pins[first] = r | beyond }
                }
            }
        }
        if count(checkers) >= 2 { return moves }
        let evade = checkers == 0 ? all : block != all ? block : checkers
        for s in squares(m[b + 2]) {
            let to = rays(s, diagonals, occ) & ~own & ~m[o + 5] & evade & (pins[s] ?? all)
            moves += squares(to).map { Move(from: s, to: $0, kind: 2, now: 2) }
        }
        for s in squares(m[b]) {
            let line = pins[s] ?? all
            let one = fwd(s) & ~occ, hit = sideways(fwd(s))
            let two = fwd(one & (side == 0 ? rank3 : rank6)) & ~occ
            for t in squares((one | (hit & them)) & evade & line) {
                for now in t & (rank1 | rank8) != 0 ? [4, 3, 2, 1] : [0] {
                    moves.append(Move(from: s, to: t, kind: 0, now: now))
                }
            }
            if two & evade & line != 0 { moves.append(Move(from: s, to: two, kind: 0, now: 0, passed: one)) }
            let e = hit & ep & line
            if e != 0 {
                let victim = side == 0 ? south(e) : north(e)
                if checkers == 0 || (checkers & victim) | (e & evade) != 0 {
                    moves.append(Move(from: s, to: e, kind: 0, now: 0, victim: victim))
                }
            }
        }
        return moves
    }

    /// The men after side plays move.
    private static func play(_ m: [Set], _ side: Int, _ move: Move) -> [Set] {
        var r = m
        let o = 6 * (1 - side)
        for i in o..<o + 6 { r[i] &= ~(move.to | move.victim) }
        r[6 * side + move.kind] &= ~move.from
        r[6 * side + move.now] |= move.to
        return r
    }

    /// Has side, to move, no legal move, its king in no check?
    private static func stalemated(_ m: [Set], _ side: Int, _ ep: Set) -> Bool {
        attacks(m, 1 - side, men(m, 0) | men(m, 1)) & m[6 * side + 5] == 0 && legalMoves(m, side, ep).isEmpty
    }

    /// The stalemated flagged side: a king and pawns that, whatever the mater (a king, pawns and
    /// bishops) plays, is left without a legal move and out of check, a stalemate. With the mater to
    /// move: it has a legal move, and each one does that. With the flagged side to move: it has
    /// exactly one legal move (a promotion is four), after which every move of the mater's, if it has
    /// any, does that (with none, that one move ended the game). Not with an en passant right.
    private static func stalematedFlagged(_ p: Pieces, _ white: Bool) -> Bool {
        let m = [
            p.whitePawns, p.whiteKnights, p.whiteBishops, p.whiteRooks, p.whiteQueens, p.whiteKing,
            p.blackPawns, p.blackKnights, p.blackBishops, p.blackRooks, p.blackQueens, p.blackKing,
        ]
        let f = white ? 0 : 1, b = 6 * f, o = 6 * (1 - f)
        // no game reaches a board without a king, or with the two side by side
        if m[5] == 0 || m[11] == 0 || steps(m[5]) & m[11] != 0 { return false }
        if p.enPassant || m[b + 1] | m[b + 2] | m[b + 3] | m[b + 4] != 0 { return false }
        if m[o + 1] | m[o + 3] | m[o + 4] != 0 { return false }
        if p.whiteToMove != white {
            let moves = legalMoves(m, 1 - f, 0)
            return !moves.isEmpty && moves.allSatisfy { stalemated(play(m, 1 - f, $0), f, $0.passed) }
        }
        let moves = legalMoves(m, f, 0)
        if moves.count != 1 { return false }
        let q = play(m, f, moves[0])
        return legalMoves(q, 1 - f, moves[0].passed).allSatisfy { stalemated(play(q, 1 - f, $0), f, $0.passed) }
    }
}
