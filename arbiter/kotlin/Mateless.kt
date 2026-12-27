// Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A Long is a set of squares, bit 0 = a1.
package mateless

// ==== 1. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const val BLACK = 0
const val WHITE = 8
const val PAWN = 1
const val KING = 2
const val QUEEN = 3
const val KNIGHT = 4
const val ROOK = 5
const val BISHOP = 6
const val NO_SQUARE = -1
const val MAX_MOVES = 256

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
const val FLAG_CASTLE = 1
const val FLAG_EN_PASSANT = 2
const val FLAG_DOUBLE = 4
const val FLAG_PROMOTION = 8
private val PROMOTIONS = byteArrayOf(
    QUEEN.toByte(), ROOK.toByte(), BISHOP.toByte(), KNIGHT.toByte()
)

// ==== 2. Bitboards ====

private const val ALL = -1L
private const val FILE_A = 0x0101010101010101L
private const val FILE_H = -0x7F7F7F7F7F7F7F80L
private const val FILE_AB = 0x0303030303030303L
private const val FILE_GH = -0x3F3F3F3F3F3F3F40L
private const val RANK_1 = 0xFFL
private const val RANK_3 = 0x0000000000FF0000L
private const val RANK_6 = 0x0000FF0000000000L
private const val RANK_8 = -0x0100000000000000L
private const val DARK_SQUARES = -0x55AA55AA55AA55ABL   // a1 is dark
private fun bit(sq: Int): Long {
    return 1.toLong() shl sq
}

private fun several(w: Long): Boolean {
    return (w and (w - 1L)) != 0L
}

// The two squares beside every square of the set.
private fun sideways(w: Long): Long {
    return ((w shl 1) and FILE_A.inv()) or ((w ushr 1) and FILE_H.inv())
}

private fun sideways2(w: Long): Long {
    return ((w shl 2) and FILE_AB.inv()) or ((w ushr 2) and FILE_GH.inv())
}

private fun north(w: Long): Long {
    return w shl 8
}

private fun south(w: Long): Long {
    return w ushr 8
}

// Every square of the set and its eight neighbours.
private fun zone(w: Long): Long {
    val v = w or (w shl 8) or (w ushr 8)
    return v or sideways(v)
}

// The four diagonal neighbours of every square of the set.
private fun diagonal(w: Long): Long {
    return sideways((w shl 8) or (w ushr 8))
}

// What pawns attack: White's north, Black's south.
private fun pawnHits(p: Long, white: Boolean): Long {
    return if (white) sideways(p shl 8) else sideways(p ushr 8)
}

// One step the way a side's pawns go.
private fun ahead(p: Long, white: Boolean): Long {
    return if (white) p shl 8 else p ushr 8
}

// The tables, filled once by buildTables.
private val knightFrom = LongArray(64)
private val kingFrom = LongArray(64)
private val whitePawnFrom = LongArray(64)
private val blackPawnFrom = LongArray(64)
private val between = LongArray(4096)   // [a << 6 | b]: the squares strictly between a and b on one line
private val lineOf = LongArray(4096)   // the whole line through a and b
private val rookMask = LongArray(64)
private val bishopMask = LongArray(64)
private val rookShift = IntArray(64)
private val bishopShift = IntArray(64)
private val rookAt = IntArray(64)
private val bishopAt = IntArray(64)
private val sliderFrom = LongArray(107648)   // the magic bitboards' attack sets, rooks and bishops
private val rookOpen = LongArray(64)   // on an empty board
private val bishopOpen = LongArray(64)
private var tablesBuilt = false

// Magic numbers, found once by random search; building the tables checks every one of them.
private val ROOK_MAGIC = longArrayOf(
    0x1080004008801020L, 0x0840092002C03000L, 0x1900200010400900L, 0x0880100008000480L, 0x4200100420080200L,
    -0x7EFFFDFEFFF7FC00L, 0x0200040110886200L, 0x0200008040220411L, 0x0404800084400220L, 0x0000401000402000L,
    0x0086001081220440L, 0x0408800800100280L, 0x000A001201040820L, -0x77B77FFDFF7BFF80L, 0x4001000100040200L,
    0x0442000102105084L, -0x6F7FFEFFDF7FBF00L, 0x0040404000201009L, 0x0000808010002009L, 0x2200090021D00100L,
    0x0008008008040080L, 0x0004004002010040L, 0x0011040008015042L, 0x00000A0001768104L, 0x0000800080204009L,
    0x2010004140002001L, -0x67FFDFFD7FEFFF80L, 0x1000100080080080L, 0x0442000A00049020L, 0x2100040080020080L,
    0x0800120400900148L, 0x0010040A00128541L, 0x2800804000800030L, 0x1010002000400041L, 0x4000200011004100L,
    0x0610008410800800L, 0x0400802402800800L, -0x3EFFFDFF7F7FFC00L, 0x0002000802000401L, 0x0182085882000401L,
    0x0220204000808000L, 0x2860100040024022L, 0x0001002004110040L, -0x66EFEFBDFFF5FFE0L, 0x0004080004008080L,
    0x0010040002008080L, 0x2012004881020004L, -0x7CFF7BDBBB7DFFEFL, 0x0088403882010200L, 0x0820400080210100L,
    0x0110910040A00300L, 0x0801100280080480L, 0x0242009008200600L, 0x1002000489500200L, 0x0040800200010080L,
    0x0091800041000080L, 0x0000209300488001L, 0x04C1002414824001L, 0x020020000B001041L, 0x7000100004200901L,
    -0x7FFDFFDFFBEFF7FEL, 0x30010002084C0007L, 0x0888221800813004L, 0x4000002840840112L
)
private val BISHOP_MAGIC = longArrayOf(
    -0x5FEFFBEEF7FFCF00L, 0x006082020A002900L, 0x6810010619200000L, 0x08281A0520000408L, 0x0001104001000400L,
    0x0018901008048400L, 0x00040A0210245280L, 0x000200210808A402L, -0x6EBFFB7BEF7DEE00L, 0x0800091010820041L,
    0x20504804832202C0L, 0x0100091401081000L, -0x7FDEFEEEBFFFFFEEL, 0x0810020804450400L, 0x208B0542109008A2L,
    0x0080084A08040204L, 0x0040E2A80811244CL, 0x2505022008008108L, 0x0430220100420040L, 0x010A040420220040L,
    0x1105000290400000L, 0x0093001200822120L, 0x4000A62048043004L, 0x280120048A015004L, 0x006090002A020814L,
    0x44042000240800D0L, 0x01102800040A4400L, 0x1004080080220040L, 0x0001001011004024L, 0x0010044000805040L,
    0x0914041200820100L, 0x0004821012821480L, 0x0024040500C05021L, 0x0088611002080200L, 0x0116080A00040020L,
    0x4000020080080080L, 0x2450450140840040L, 0x0000880201484100L, 0x0222020404020092L, -0x7F7EEEF9FFFFD200L,
    0x2842101105000801L, 0x1100809008001025L, 0x00020202221C0400L, 0x0422014022009020L, 0x0210046102100C00L,
    -0x3FFBFF7F7DFD6EFEL, 0x00AA461801101200L, 0x0404080080201108L, 0x020542108C205002L, 0x0410544804100100L,
    0x0040910841100000L, 0x0400200042021100L, 0x00004204850400C0L, 0x0200100410A42102L, 0x1040020801210102L,
    0x0805040410420000L, 0x2884804130100200L, -0x7FF3D9DDFEDBE000L, 0x1058000194108800L, 0x0014221054420204L,
    0x0104000012A02200L, 0x0200881003300100L, 0x0140400202840100L, 0x0402020801010201L
)
private fun rookFrom(sq: Int, occ: Long): Long {
    return sliderFrom[rookAt[sq] + (((occ and rookMask[sq]) * ROOK_MAGIC[sq]) ushr rookShift[sq]).toInt()]
}

private fun bishopFrom(sq: Int, occ: Long): Long {
    return sliderFrom[bishopAt[sq] + (((occ and bishopMask[sq]) * BISHOP_MAGIC[sq]) ushr bishopShift[sq]).toInt()]
}

private fun onBoard(file: Int, rank: Int): Boolean {
    return file >= 0 && file < 8 && rank >= 0 && rank < 8
}

// The squares from sq on in one direction, up to and with the first one of occ.
private fun ray(sq: Int, df: Int, dr: Int, occ: Long): Long {
    var w = 0L
    var f = (sq and 7) + df
    var r = (sq shr 3) + dr
    while (onBoard(f, r)) {
        val b = bit(8 * r + f)
        w = w or b
        if ((occ and b) != 0L) {
            break
        }
        f += df
        r += dr
    }
    return w
}

private fun rookRays(sq: Int, occ: Long): Long {
    return ray(sq, 1, 0, occ) or ray(sq, -1, 0, occ) or ray(sq, 0, 1, occ) or ray(sq, 0, -1, occ)
}

private fun bishopRays(sq: Int, occ: Long): Long {
    return ray(sq, 1, 1, occ) or ray(sq, 1, -1, occ) or ray(sq, -1, 1, occ) or ray(sq, -1, -1, occ)
}

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
private fun fillMagic(sq: Int, rook: Boolean, at: Int): Int {
    val fileEnds = RANK_1 or RANK_8
    val rankEnds = FILE_A or FILE_H
    val edges = (fileEnds and (RANK_1 shl (sq and 56)).inv()) or (rankEnds and (FILE_A shl (sq and 7)).inv())
    val mask = (if (rook) rookRays(sq, 0L) else bishopRays(sq, 0L)) and edges.inv()
    val magic = if (rook) ROOK_MAGIC[sq] else BISHOP_MAGIC[sq]
    var occ = 0L
    val bits = java.lang.Long.bitCount(mask)
    val size = 1 shl bits
    for (i in 0 until size) {
        val set = if (rook) rookRays(sq, occ) else bishopRays(sq, occ)
        val slot = at + ((occ * magic) ushr (64 - bits)).toInt()
        if (sliderFrom[slot] != 0L && sliderFrom[slot] != set) {
            throw IllegalStateException("a magic number is wrong")
        }
        sliderFrom[slot] = set
        occ = (occ - mask) and mask
    }
    if (rook) {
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

private fun buildTables() {
    if (tablesBuilt) {
        return
    }
    var at = 0
    for (sq in 0 until 64) {
        val b = bit(sq)
        val one = sideways(b)
        val two = sideways2(b)
        knightFrom[sq] = (one shl 16) or (one ushr 16) or (two shl 8) or (two ushr 8)
        kingFrom[sq] = zone(b) and b.inv()
        whitePawnFrom[sq] = sideways(b shl 8)
        blackPawnFrom[sq] = sideways(b ushr 8)
    }
    for (sq in 0 until 64) {
        at = fillMagic(sq, true, at)
    }
    for (sq in 0 until 64) {
        at = fillMagic(sq, false, at)
    }
    for (sq in 0 until 64) {
        rookOpen[sq] = rookFrom(sq, 0L)
        bishopOpen[sq] = bishopFrom(sq, 0L)
    }
    for (a in 0 until 64) {
        for (b in 0 until 64) {
            val ab = bit(a) or bit(b)
            if ((rookOpen[a] and bit(b)) != 0L) {
                between[(a shl 6) or b] = rookFrom(a, ab) and rookFrom(b, ab)
                lineOf[(a shl 6) or b] = (rookOpen[a] and rookOpen[b]) or ab
            }
            if ((bishopOpen[a] and bit(b)) != 0L) {
                between[(a shl 6) or b] = bishopFrom(a, ab) and bishopFrom(b, ab)
                lineOf[(a shl 6) or b] = (bishopOpen[a] and bishopOpen[b]) or ab
            }
        }
    }
    tablesBuilt = true
}

// ==== 3. The position ====

class Position {
    val bb = LongArray(16)   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    var side = 0   // the side to move
    var enPassant = 0   // the en passant square, only while a legal capture onto it exists
    var halfmove = 0   // plies since the last capture or pawn move
    var castling = 0   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    val board = ByteArray(64)   // the man on each square
    val rightsAt = ByteArray(64)   // the rights lost when a man leaves or lands on a square
    val castlingRook = ByteArray(4)   // the square of each right's rook
}

private fun men(p: Position, man: Int): Long {
    return p.bb[man]
}

private fun occupied(p: Position): Long {
    return p.bb[WHITE] or p.bb[BLACK]
}

private fun kingSquare(p: Position, colour: Int): Int {
    return java.lang.Long.numberOfTrailingZeros(p.bb[colour or KING])
}

private fun copyPosition(to: Position, from: Position) {
    to.side = from.side
    to.enPassant = from.enPassant
    to.halfmove = from.halfmove
    to.castling = from.castling
    for (i in 0 until 16) {
        to.bb[i] = from.bb[i]
    }
    for (i in 0 until 64) {
        to.board[i] = from.board[i]
    }
    for (i in 0 until 64) {
        to.rightsAt[i] = from.rightsAt[i]
    }
    for (i in 0 until 4) {
        to.castlingRook[i] = from.castlingRook[i]
    }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
private fun attackedBy(p: Position, sq: Int, by_: Int, occ: Long): Boolean {
    val pawn = if (by_ == WHITE) blackPawnFrom[sq] else whitePawnFrom[sq]
    if ((pawn and men(p, by_ or PAWN)) != 0L) {
        return true
    }
    if ((knightFrom[sq] and men(p, by_ or KNIGHT)) != 0L) {
        return true
    }
    if ((kingFrom[sq] and men(p, by_ or KING)) != 0L) {
        return true
    }
    val queens = men(p, by_ or QUEEN)
    val rooks = men(p, by_ or ROOK) or queens
    val bishops = men(p, by_ or BISHOP) or queens
    if ((rookOpen[sq] and rooks) != 0L && (rookFrom(sq, occ) and rooks) != 0L) {
        return true
    }
    return (bishopOpen[sq] and bishops) != 0L && (bishopFrom(sq, occ) and bishops) != 0L
}

// Is the side to move in check?
private fun inCheck(p: Position): Boolean {
    return attackedBy(p, kingSquare(p, p.side), p.side xor WHITE, occupied(p))
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
private fun attacksOf(bb: LongArray, by_: Int, occ: Long): Long {
    var a = pawnHits(bb[by_ or PAWN], by_ == WHITE) or kingFrom[java.lang.Long.numberOfTrailingZeros(bb[by_ or KING])]
    val n = bb[by_ or KNIGHT]
    if (n != 0L) {
        val one = sideways(n)
        val two = sideways2(n)
        a = a or (one shl 16) or (one ushr 16) or (two shl 8) or (two ushr 8)
    }
    var r = bb[by_ or ROOK] or bb[by_ or QUEEN]
    while (r != 0L) {
        a = a or rookFrom(java.lang.Long.numberOfTrailingZeros(r), occ)
        r = r and (r - 1L)
    }
    var b = bb[by_ or BISHOP] or bb[by_ or QUEEN]
    while (b != 0L) {
        a = a or bishopFrom(java.lang.Long.numberOfTrailingZeros(b), occ)
        b = b and (b - 1L)
    }
    return a
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
private fun enPassantLegal(p: Position, from: Int, to: Int): Boolean {
    val us = p.side
    val them = us xor WHITE
    val king = kingSquare(p, us)
    val captured = bit(to xor 8)
    val occ = (occupied(p) and bit(from).inv() and captured.inv()) or bit(to)
    val pawn = if (us == WHITE) whitePawnFrom[king] else blackPawnFrom[king]
    if ((pawn and men(p, them or PAWN) and captured.inv()) != 0L) {
        return false
    }
    if ((knightFrom[king] and men(p, them or KNIGHT)) != 0L) {
        return false
    }
    val queens = men(p, them or QUEEN)
    if ((rookFrom(king, occ) and (men(p, them or ROOK) or queens)) != 0L) {
        return false
    }
    return (bishopFrom(king, occ) and (men(p, them or BISHOP) or queens)) == 0L
}

// Can a pawn of the side to move legally capture onto sq en passant?
private fun canCaptureEnPassant(p: Position, sq: Int): Boolean {
    var w = (if (p.side == WHITE) blackPawnFrom[sq] else whitePawnFrom[sq]) and men(p, p.side or PAWN)
    while (w != 0L) {
        if (enPassantLegal(p, java.lang.Long.numberOfTrailingZeros(w), sq)) {
            return true
        }
        w = w and (w - 1L)
    }
    return false
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
class Context {
    var king = 0
    var checks = 0
    var evade = 0L
    var pinned = 0L
}

private fun look(p: Position, c: Context) {
    val us = p.side
    val them = us xor WHITE
    val king = kingSquare(p, us)
    val occ = occupied(p)
    val queens = men(p, them or QUEEN)
    val rooks = men(p, them or ROOK) or queens
    val bishops = men(p, them or BISHOP) or queens
    val pawn = if (us == WHITE) whitePawnFrom[king] else blackPawnFrom[king]
    var check = (knightFrom[king] and men(p, them or KNIGHT)) or (pawn and men(p, them or PAWN))
    var pinned = 0L
    var snipers = (rookOpen[king] and rooks) or (bishopOpen[king] and bishops)
    while (snipers != 0L) {   // sliders on a line with the king: a check, or a pin when one man stands between
        val s = java.lang.Long.numberOfTrailingZeros(snipers)
        val onLine = between[(king shl 6) or s] and occ
        snipers = snipers and (snipers - 1L)
        if (onLine == 0L) {
            check = check or bit(s)
        } else if (!several(onLine)) {
            pinned = pinned or (onLine and men(p, us))
        }
    }
    c.king = king
    c.pinned = pinned
    c.checks = if (check == 0L) 0 else if (several(check)) 2 else 1
    c.evade = if (check == 0L) ALL else if (several(check)) 0L else between[(king shl 6) or java.lang.Long.numberOfTrailingZeros(check)] or check
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
private fun castlingOpen(occ: Long, king: Int, rook: Int): Boolean {
    val rank = king and 56
    val kingTo = rank or (if (rook > king) 6 else 2)
    val rookTo = rank or (if (rook > king) 5 else 3)
    val way = between[(king shl 6) or kingTo] or between[(rook shl 6) or rookTo] or bit(kingTo) or bit(rookTo)
    return (way and occ and bit(king).inv() and bit(rook).inv()) == 0L
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
private fun castlingSafe(p: Position, king: Int, rook: Int, attacks: Long): Boolean {
    val them = p.side xor WHITE
    val rank = king and 56
    val kingTo = rank or (if (rook > king) 6 else 2)
    val rookTo = rank or (if (rook > king) 5 else 3)
    if (((between[(king shl 6) or kingTo] or bit(kingTo)) and attacks) != 0L) {
        return false
    }
    // the rook may have stood in a rook's way
    val after = (occupied(p) and bit(king).inv() and bit(rook).inv()) or bit(kingTo) or bit(rookTo)
    return (rookFrom(kingTo, after) and (men(p, them or ROOK) or men(p, them or QUEEN))) == 0L
}

// The legal targets of the king of the side to move: its steps and its castlings.
private fun kingTargets(p: Position, c: Context): Long {
    val us = p.side
    val king = c.king
    val occ = occupied(p)
    var targets = kingFrom[king] and men(p, us).inv()
    var castles = 0L
    if (p.castling != 0 && c.checks == 0) {
        val first = if (us == WHITE) 0 else 2
        for (i in first until first + 2) {
            if (((p.castling shr i) and 1) != 0 && castlingOpen(occ, king, p.castlingRook[i].toInt())) {
                castles = castles or bit(p.castlingRook[i].toInt())
            }
        }
    }
    if ((targets or castles) == 0L) {
        return 0L
    }
    val attacks = attacksOf(p.bb, us xor WHITE, occ and bit(king).inv())
    targets = targets and attacks.inv()
    while (castles != 0L) {
        val rook = java.lang.Long.numberOfTrailingZeros(castles)
        castles = castles and (castles - 1L)
        if (castlingSafe(p, king, rook, attacks)) {
            targets = targets or bit(rook)
        }
    }
    return targets
}

// The legal targets of the man on from, a man of the side to move.
private fun targetsOf(p: Position, from: Int, c: Context): Long {
    val kind = p.board[from].toInt() and 7
    val us = p.side
    if (kind == KING) {
        return kingTargets(p, c)
    }
    var allowed = c.evade
    if ((c.pinned and bit(from)) != 0L) {
        allowed = allowed and lineOf[(c.king shl 6) or from]
    }
    if (kind == PAWN) {
        val white = us == WHITE
        val empty = occupied(p).inv()
        val one = ahead(bit(from), white) and empty
        val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and empty
        val hits = if (white) whitePawnFrom[from] else blackPawnFrom[from]
        var targets = (one or two or (hits and men(p, us xor WHITE))) and allowed
        if (p.enPassant != NO_SQUARE && (hits and bit(p.enPassant)) != 0L && enPassantLegal(p, from, p.enPassant)) {
            targets = targets or bit(p.enPassant)
        }
        return targets
    }
    allowed = allowed and men(p, us).inv()
    if (kind == KNIGHT) {
        return knightFrom[from] and allowed
    }
    if (kind == BISHOP) {
        return bishopFrom(from, occupied(p)) and allowed
    }
    if (kind == ROOK) {
        return rookFrom(from, occupied(p)) and allowed
    }
    return (rookFrom(from, occupied(p)) or bishopFrom(from, occupied(p))) and allowed
}

// The flags of the move from -> to of a man of this kind.
private fun flagsOf(p: Position, kind: Int, from: Int, to: Int): Int {
    if (kind == PAWN) {
        if (to == p.enPassant) {
            return FLAG_EN_PASSANT
        }
        if (to == from + 16 || from == to + 16) {
            return FLAG_DOUBLE
        }
        return if (to < 8 || to > 55) FLAG_PROMOTION else 0
    }
    if (kind == KING && (men(p, p.side) and bit(to)) != 0L) {
        return FLAG_CASTLE
    }
    return 0
}

// The pawns of the side to move that no move is left to, pins and checks aside.
private fun stuckPawns(p: Position): Long {
    if (p.enPassant != NO_SQUARE) {
        return 0L
    }
    val empty = occupied(p).inv()
    val enemies = men(p, p.side xor WHITE)
    val free = if (p.side == WHITE) (empty ushr 8) or sideways(enemies ushr 8) else (empty shl 8) or sideways(enemies shl 8)
    return men(p, p.side or PAWN) and free.inv()
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
private fun writeMoves(p: Position, out_: IntArray, at: Int): Int {
    val c = Context()
    look(p, c)
    var n = at
    var own = men(p, p.side) and stuckPawns(p).inv()
    while (own != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(own)
        val kind = p.board[from].toInt() and 7
        var targets = targetsOf(p, from, c)
        own = own and (own - 1L)
        while (targets != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(targets)
            targets = targets and (targets - 1L)
            out_[n] = from or (to shl 6) or (flagsOf(p, kind, from, to) shl 12)
            n++
        }
    }
    return n - at
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
fun legalMoves(p: Position, out_: IntArray): Int {
    return writeMoves(p, out_, 0)
}

// How many legal moves there are, each promotion counted.
private fun countMoves(p: Position): Int {
    val c = Context()
    look(p, c)
    var n = 0
    var own = men(p, p.side)
    val pawns = men(p, p.side or PAWN) and c.pinned.inv()
    if (p.enPassant == NO_SQUARE) {   // the pawns that are not pinned, all at once
        val white = p.side == WHITE
        val empty = occupied(p).inv()
        val enemies = men(p, p.side xor WHITE)
        val last = if (white) RANK_8 else RANK_1
        var one = ahead(pawns, white) and empty
        val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and empty and c.evade
        val up = ahead(pawns, white)
        val left = (up ushr 1) and FILE_H.inv() and enemies and c.evade
        val right = (up shl 1) and FILE_A.inv() and enemies and c.evade
        one = one and c.evade
        n = java.lang.Long.bitCount(one) + java.lang.Long.bitCount(two) + java.lang.Long.bitCount(left) + java.lang.Long.bitCount(right)
        if (((one or left or right) and last) != 0L) {
            n += 3 * (java.lang.Long.bitCount(one and last) + java.lang.Long.bitCount(left and last) + java.lang.Long.bitCount(right and last))
        }
        own = own and pawns.inv()
    }
    while (own != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(own)
        val targets = targetsOf(p, from, c)
        own = own and (own - 1L)
        n += java.lang.Long.bitCount(targets)
        if ((p.board[from].toInt() and 7) == PAWN) {
            n += 3 * java.lang.Long.bitCount(targets and (RANK_1 or RANK_8))
        }
    }
    return n
}

// How the side to move stands: PLAYING while it has a legal move.
const val PLAYING = 0
const val STALEMATED = 1
const val MATED = 2
private fun standing(p: Position): Int {
    val c = Context()
    look(p, c)
    val us = p.side
    val own = men(p, us)
    val occ = occupied(p)
    if (c.checks == 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
        val free = c.pinned.inv()
        val pawns = men(p, us or PAWN) and free
        if ((ahead(pawns, us == WHITE) and occ.inv()) != 0L) {
            return PLAYING
        }
        var w = men(p, us or KNIGHT) and free
        while (w != 0L) {
            if ((knightFrom[java.lang.Long.numberOfTrailingZeros(w)] and own.inv()) != 0L) {
                return PLAYING
            }
            w = w and (w - 1L)
        }
        w = (men(p, us or BISHOP) or men(p, us or QUEEN)) and free
        while (w != 0L) {
            if ((bishopFrom(java.lang.Long.numberOfTrailingZeros(w), occ) and own.inv()) != 0L) {
                return PLAYING
            }
            w = w and (w - 1L)
        }
        w = (men(p, us or ROOK) or men(p, us or QUEEN)) and free
        while (w != 0L) {
            if ((rookFrom(java.lang.Long.numberOfTrailingZeros(w), occ) and own.inv()) != 0L) {
                return PLAYING
            }
            w = w and (w - 1L)
        }
    }
    if (kingTargets(p, c) != 0L) {
        return PLAYING
    }
    if (c.checks == 2 && p.enPassant == NO_SQUARE) {
        return MATED
    }
    var rest = own and stuckPawns(p).inv() and bit(c.king).inv()
    while (rest != 0L) {
        if (targetsOf(p, java.lang.Long.numberOfTrailingZeros(rest), c) != 0L) {
            return PLAYING
        }
        rest = rest and (rest - 1L)
    }
    return if (c.checks > 0) MATED else STALEMATED
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
private fun make(p: Position, move: Int, promotion: Int): Long {
    val from = move and 63
    val to = (move shr 6) and 63
    val flags = move shr 12
    val us = p.side
    val them = us xor WHITE
    val man = p.board[from].toInt()
    var captured = 0
    val castling = p.castling
    val halfmove = p.halfmove
    val enPassant = p.enPassant
    val f = bit(from)
    val t = bit(to)
    if ((flags and FLAG_CASTLE) != 0) {
        val rook = us or ROOK
        val rank = from and 56
        val kingTo = rank or (if (to > from) 6 else 2)
        val rookTo = rank or (if (to > from) 5 else 3)
        p.bb[man] = p.bb[man] xor f xor bit(kingTo)
        p.bb[rook] = p.bb[rook] xor t xor bit(rookTo)
        p.bb[us] = p.bb[us] xor f xor t xor bit(kingTo) xor bit(rookTo)
        p.board[from] = 0
        p.board[to] = 0
        p.board[kingTo] = man.toByte()
        p.board[rookTo] = rook.toByte()
        p.halfmove = halfmove + 1
    } else {
        captured = p.board[to].toInt()
        if (captured != 0) {
            p.bb[captured] = p.bb[captured] xor t
            p.bb[them] = p.bb[them] xor t
        } else if ((flags and FLAG_EN_PASSANT) != 0) {
            p.bb[them or PAWN] = p.bb[them or PAWN] xor bit(to xor 8)
            p.bb[them] = p.bb[them] xor bit(to xor 8)
            p.board[to xor 8] = 0
        }
        val now = if ((flags and FLAG_PROMOTION) != 0) us or promotion else man
        p.bb[man] = p.bb[man] xor f
        p.bb[now] = p.bb[now] xor t
        p.bb[us] = p.bb[us] xor (f or t)
        p.board[from] = 0
        p.board[to] = now.toByte()
        p.halfmove = if (captured != 0 || (man and 7) == PAWN) 0 else halfmove + 1
    }
    if (castling != 0) {
        p.castling = castling and (p.rightsAt[from].toInt() or p.rightsAt[to].toInt()).inv()
    }
    p.side = them
    p.enPassant = NO_SQUARE
    if ((flags and FLAG_DOUBLE) != 0 && canCaptureEnPassant(p, (from + to) shr 1)) {
        p.enPassant = (from + to) shr 1
    }
    return (move or (man shl 16) or (captured shl 20) or (castling shl 24)).toLong() or ((enPassant + 1).toLong() shl 28) or (halfmove.toLong() shl 35)
}

// Takes back a move, from what make returned.
private fun unmake(p: Position, undo: Long) {
    val low = (undo and 0x000000000FFFFFFFL).toInt()
    val from = low and 63
    val to = (low shr 6) and 63
    val flags = (low shr 12) and 15
    val man = (low shr 16) and 15
    val captured = (low shr 20) and 15
    val them = p.side
    val us = them xor WHITE
    val f = bit(from)
    val t = bit(to)
    if ((flags and FLAG_CASTLE) != 0) {
        val rook = us or ROOK
        val rank = from and 56
        val kingTo = rank or (if (to > from) 6 else 2)
        val rookTo = rank or (if (to > from) 5 else 3)
        p.bb[man] = p.bb[man] xor f xor bit(kingTo)
        p.bb[rook] = p.bb[rook] xor t xor bit(rookTo)
        p.bb[us] = p.bb[us] xor f xor t xor bit(kingTo) xor bit(rookTo)
        p.board[kingTo] = 0
        p.board[rookTo] = 0
        p.board[from] = man.toByte()
        p.board[to] = rook.toByte()
    } else {
        p.bb[p.board[to].toInt()] = p.bb[p.board[to].toInt()] xor t
        p.bb[man] = p.bb[man] xor f
        p.bb[us] = p.bb[us] xor (f or t)
        p.board[from] = man.toByte()
        p.board[to] = captured.toByte()
        if (captured != 0) {
            p.bb[captured] = p.bb[captured] xor t
            p.bb[them] = p.bb[them] xor t
        } else if ((flags and FLAG_EN_PASSANT) != 0) {
            p.bb[them or PAWN] = p.bb[them or PAWN] xor bit(to xor 8)
            p.bb[them] = p.bb[them] xor bit(to xor 8)
            p.board[to xor 8] = (them or PAWN).toByte()
        }
    }
    p.side = us
    p.castling = (low shr 24) and 15
    p.enPassant = ((undo ushr 28) and 0x7FL).toInt() - 1
    p.halfmove = (undo ushr 35).toInt()
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
private fun linesOf(p: Position, depth: Int, moves: IntArray, at: Int): Long {
    if (depth == 1) {
        return countMoves(p).toLong()
    }
    val n = writeMoves(p, moves, at)
    var lines = 0L
    for (i in at until at + n) {
        val choices = if (((moves[i] shr 12) and FLAG_PROMOTION) != 0) 4 else 1
        for (c in 0 until choices) {
            val undo = make(p, moves[i], PROMOTIONS[c].toInt())
            lines += linesOf(p, depth - 1, moves, at + MAX_MOVES)
            unmake(p, undo)
        }
    }
    return lines
}

fun perft(p: Position, depth: Int): Long {
    if (depth <= 0) {
        return 1L
    }
    val moves = IntArray(MAX_MOVES * depth)
    val lines = linesOf(p, depth, moves, 0)
    return lines
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
const val WORDS = 4
private fun writeCode(p: Position, out_: LongArray, at: Int) {
    val b = p.bb
    val pawns = b[1] or b[9]
    val kings = b[2] or b[10]
    val queens = b[3] or b[11]
    val knights = b[4] or b[12]
    val rooks = b[5] or b[13]
    val bishops = b[6] or b[14]
    var middle = kings or queens or bishops
    var last = b[WHITE]
    if (p.castling != 0) {
        for (i in 0 until 4) {
            if (((p.castling shr i) and 1) != 0) {
                middle = middle or bit(p.castlingRook[i].toInt())
            }
        }
    }
    if (p.enPassant != NO_SQUARE) {
        last = last or bit(p.enPassant)
    }
    out_[at] = pawns or queens or rooks
    out_[at + 1] = middle
    out_[at + 2] = knights or rooks or bishops
    out_[at + 3] = if (p.side == WHITE) last else last.inv()
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
const val SLOT = 5
const val FIRST_BITS = 8
class PositionSet {
    var slots = LongArray(0)   // 1 << bits slots, with room for 1 << room
    var spare = LongArray(0)   // the table before the last growth, for the next one
    var bits = 0
    var room = 0
    var spareRoom = 0
    var generation = 0
    var used = 0
}

private fun setStart(s: PositionSet) {
    s.bits = FIRST_BITS
    s.room = FIRST_BITS
    s.generation = 1
    s.used = 0
    s.spareRoom = 0
    s.slots = LongArray(SLOT shl FIRST_BITS)
    s.spare = LongArray(SLOT)
}

private fun setClear(s: PositionSet) {
    while (s.bits > FIRST_BITS && 40 * s.used < (7 shl s.bits)) {
        s.bits--   // as large as the last search needed
    }
    if (s.generation > 2147483392) {
        s.generation = 0
        for (i in 0 until (SLOT shl s.room)) {
            s.slots[i] = 0L
        }
        for (i in 0 until (SLOT shl s.spareRoom)) {
            s.spare[i] = 0L
        }
    }
    s.generation++
    s.used = 0
}

// Where in a table of 1 << bits slots the search for a code begins.
private fun codeHash(a: Long, b: Long, c: Long, d: Long, bits: Int): Int {
    val mixed = a xor ((b shl 16) or (b ushr 48)) xor ((c shl 32) or (c ushr 32)) xor ((d shl 48) or (d ushr 16))
    return ((mixed * -0x61C8864680B583EBL) ushr (64 - bits)).toInt()
}

// The slot of the code k[at..]: its own, or the free one where it goes.
private fun setFind(s: PositionSet, k: LongArray, at: Int): Int {
    val a = k[at]
    val b = k[at + 1]
    val c = k[at + 2]
    val d = k[at + 3]
    var slot = codeHash(a, b, c, d, s.bits)
    val last = (1 shl s.bits) - 1
    var i = SLOT * slot
    while ((s.slots[i] ushr 16).toInt() == s.generation && (s.slots[i + 1] != a || s.slots[i + 2] != b || s.slots[i + 3] != c || s.slots[i + 4] != d)) {
        slot = (slot + 1) and last
        i = SLOT * slot
    }
    return i
}

// Twice the slots: the positions move into the other table, under a new generation.
private fun setGrow(s: PositionSet) {
    val old = s.slots
    val size = 1 shl s.bits
    val before = s.generation
    val room = s.room
    s.bits++
    if (s.spareRoom < s.bits) {
        s.spare = LongArray(SLOT shl s.bits)
        s.spareRoom = s.bits
    }
    s.slots = s.spare
    s.room = s.spareRoom
    s.spare = old
    s.spareRoom = room
    s.generation++
    for (i in 0 until SLOT * size step 5) {
        if ((old[i] ushr 16).toInt() != before) {
            continue
        }
        val to = setFind(s, old, i + 1)
        s.slots[to] = (s.generation.toLong() shl 16) or (old[i] and 0x000000000000FFFFL)
        for (j in 1 until SLOT) {
            s.slots[to + j] = old[i + j]
        }
    }
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
private fun setPut(s: PositionSet, k: LongArray, at: Int, tag: Int): Int {
    val i = setFind(s, k, at)
    if ((s.slots[i] ushr 16).toInt() == s.generation) {
        return (s.slots[i] and 0x000000000000FFFFL).toInt()
    }
    s.slots[i] = (s.generation.toLong() shl 16) or tag.toLong()
    for (j in 0 until WORDS) {
        s.slots[i + 1 + j] = k[at + j]
    }
    s.used++
    if (10 * s.used > (7 shl s.bits)) {
        setGrow(s)
    }
    return -1
}

// A new tag for a code of the set.
private fun setTag(s: PositionSet, k: LongArray, at: Int, tag: Int) {
    val i = setFind(s, k, at)
    s.slots[i] = (s.generation.toLong() shl 16) or tag.toLong()
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const val ASK_WHITE = 1
const val ASK_BLACK = 2
const val ASK_BOTH = 3
private fun askBit(colour: Int): Int {
    return if (colour == WHITE) ASK_WHITE else ASK_BLACK
}

// The material test: has the mater of `flagged` too little material to mate at all?
private fun materialTest(p: Position, flagged: Int): Boolean {
    val mater = flagged xor WHITE
    if ((men(p, mater or ROOK) or men(p, mater or QUEEN)) != 0L) {
        return false
    }
    val knights = men(p, mater or KNIGHT)
    val bishops = men(p, mater or BISHOP)
    if ((knights or bishops) == 0L) {
        return men(p, mater or PAWN) == 0L
    }
    if ((men(p, WHITE or PAWN) or men(p, BLACK or PAWN)) != 0L) {
        return false
    }
    val ownKnights = men(p, flagged or KNIGHT)
    val ownBishops = men(p, flagged or BISHOP)
    if (knights != 0L) {
        return bishops == 0L && !several(knights) && (ownKnights or ownBishops or men(p, flagged or ROOK)) == 0L
    }
    val dark = (bishops and DARK_SQUARES) != 0L
    val light = (bishops and DARK_SQUARES.inv()) != 0L
    if (dark && light) {
        return false
    }
    return (ownKnights or (ownBishops and (if (dark) DARK_SQUARES.inv() else DARK_SQUARES))) == 0L
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
class Census {
    var wp = 0L
    var bp = 0L
    var wk = 0L
    var bk = 0L
    var wb = 0L
    var bb = 0L
    var wTwin = 0L
    var bTwin = 0L
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
class Reach {
    var wCone = 0L
    var bCone = 0L
    var wKing = 0L
    var bKing = 0L
    var wBish = 0L
    var bBish = 0L
    var boxed = 0L
}

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
private fun fillNorth(g: Long, p: Long): Long {
    val a = g or (p and (g shl 8))
    val q = p and (p shl 8)
    val b = a or (q and (a shl 16))
    val r = q and (q shl 16)
    return b or (r and (b shl 32))
}

private fun fillSouth(g: Long, p: Long): Long {
    val a = g or (p and (g ushr 8))
    val q = p and (p ushr 8)
    val b = a or (q and (a ushr 16))
    val r = q and (q ushr 16)
    return b or (r and (b ushr 32))
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
private fun takesSouth(t: Long, wall: Long): Long {
    return t or south(fillSouth(t and wall.inv(), wall.inv()))
}

private fun takesNorth(t: Long, wall: Long): Long {
    return t or north(fillNorth(t and wall.inv(), wall.inv()))
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
private fun twinSquares(b: Long): Long {
    val dark = b and DARK_SQUARES
    val light = b and DARK_SQUARES.inv()
    return (if (several(dark)) DARK_SQUARES.inv() else 0L) or (if (several(light)) DARK_SQUARES else 0L)
}

private fun takeCensus(b: LongArray, c: Census) {
    c.wp = b[WHITE or PAWN]
    c.bp = b[BLACK or PAWN]
    c.wk = b[WHITE or KING]
    c.bk = b[BLACK or KING]
    c.wb = b[WHITE or BISHOP]
    c.bb = b[BLACK or BISHOP]
    c.wTwin = twinSquares(c.wb)
    c.bTwin = twinSquares(c.bb)
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
private fun netCatches(hits: Long, king: Long, bishops: Long, cone: Long, mater: Long, boxed: Long, twins: Long): Boolean {
    val free = (cone or boxed or zone(mater) or hits).inv()
    val spare = free and bishops.inv()
    val two = (north(free) or south(free)) and sideways(free) and twins.inv()
    return (hits and king and (sideways(spare) or north(spare) or south(spare) or two).inv()) != 0L
}

// Of the sides in ask, those whose king the net can catch.
private fun netLeaksTo(c: Census, s: Reach, ask: Int): Int {
    var leaks = 0
    if ((ask and ASK_WHITE) != 0) {
        val hits = diagonal(s.bBish) or sideways(south(s.bCone))
        if (netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin)) {
            leaks = leaks or ASK_WHITE
        }
    }
    if ((ask and ASK_BLACK) != 0) {
        val hits = diagonal(s.wBish) or sideways(north(s.wCone))
        if (netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin)) {
            leaks = leaks or ASK_BLACK
        }
    }
    return leaks
}

// Can a pawn promote, or a pawn capture a pawn?
private fun pawnsBreak(wCone: Long, bCone: Long): Boolean {
    return ((wCone and RANK_8) or (bCone and RANK_1) or (north(sideways(wCone)) and bCone)) != 0L
}

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
private fun lockLevel(c: Census, out_: Reach): Boolean {
    val wp = c.wp
    val bp = c.bp
    if (pawnsBreak(fillNorth(wp, (bp and c.wk.inv()).inv()), fillSouth(bp, (wp and c.bk.inv()).inv()))) {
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
    while (changed) {
        val wWallBefore = wWall
        val bWallBefore = bWall
        wWall = wp and bTake.inv()
        bWall = bp and wTake.inv()
        val wf = wFixed and wWall and south(bWall or wFixed)
        val bf = bFixed and bWall and north(wWall or bFixed)
        if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
            break
        }
        var w = wKing
        var b = bKing
        val wOpen = (wf or sideways(south(bf))).inv()
        val bOpen = (bf or sideways(north(wf))).inv()
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        val wEast = wOpen and FILE_A.inv()
        val wWest = wOpen and FILE_H.inv()
        val bEast = bOpen and FILE_A.inv()
        val bWest = bOpen and FILE_H.inv()
        var wSeen = 0L
        var bSeen = 0L
        while (((w xor wSeen) or (b xor bSeen)) != 0L) {
            var v = w or (w shl 8) or (w ushr 8)
            var u = b or (b shl 8) or (b ushr 8)
            wSeen = w or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
            bSeen = b or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
            v = wSeen or (wSeen shl 8) or (wSeen ushr 8)
            u = bSeen or (bSeen shl 8) or (bSeen ushr 8)
            w = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
            b = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
        }
        val bt = takesSouth(bTake or b, bWall)
        val wt = takesNorth(wTake or w, wWall)
        changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
        wFixed = wf
        bFixed = bf
        wKing = w
        bKing = b
        wTake = wt
        bTake = bt
    }
    val wCone = fillNorth(wp, bWall.inv())
    val bCone = fillSouth(bp, wWall.inv())
    var wBish = c.wb
    var bBish = c.bb
    if (pawnsBreak(wCone, bCone)) {
        return false
    }
    if ((wBish or bBish) != 0L) {
        val open_ = (wFixed or bFixed).inv()
        // and both sides' bishops
        val openEast = open_ and FILE_A.inv()
        val openWest = open_ and FILE_H.inv()
        var wbSeen = 0L
        var bbSeen = 0L
        while (((wBish xor wbSeen) or (bBish xor bbSeen)) != 0L) {
            var v = (wBish shl 8) or (wBish ushr 8)
            var u = (bBish shl 8) or (bBish ushr 8)
            wbSeen = wBish or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
            bbSeen = bBish or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
            v = (wbSeen shl 8) or (wbSeen ushr 8)
            u = (bbSeen shl 8) or (bbSeen ushr 8)
            wBish = wbSeen or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
            bBish = bbSeen or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
        }
        if (((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0L) {
            return false   // a bishop meets a pawn's path
        }
    }
    out_.wCone = wCone
    out_.bCone = bCone
    out_.wKing = wKing
    out_.bKing = bKing
    out_.wBish = wBish
    out_.bBish = bBish
    out_.boxed = 0L
    return true
}

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
private fun lockCensus(c: Census, ask: Int): Int {
    if ((c.wTwin or c.bTwin) != 0L) {
        return 0
    }
    val s = Reach()
    if (!lockLevel(c, s)) {
        return 0
    }
    return ask and netLeaksTo(c, s, ask).inv()
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
private fun lockBoard(b: LongArray, ask: Int): Int {
    val pieces = b[WHITE or KNIGHT] or b[WHITE or ROOK] or b[WHITE or QUEEN] or b[BLACK or KNIGHT] or b[BLACK or ROOK] or b[BLACK or QUEEN]
    if (pieces != 0L) {
        return 0
    }
    val c = Census()
    takeCensus(b, c)
    return lockCensus(c, ask)
}

private fun lockTest(p: Position, ask: Int): Int {
    return if (p.enPassant != NO_SQUARE) 0 else lockBoard(p.bb, ask)
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
const val TEST_MATERIAL = 1
const val TEST_LOCK = 2
const val TEST_BOTH = 3

// Of the sides in ask, those the static tests in `tests` prove.
private fun staticTests(p: Position, ask: Int, tests: Int): Int {
    var proven = 0
    if ((tests and TEST_MATERIAL) != 0) {
        if ((ask and ASK_WHITE) != 0 && materialTest(p, WHITE)) {
            proven = proven or ASK_WHITE
        }
        if ((ask and ASK_BLACK) != 0 && materialTest(p, BLACK)) {
            proven = proven or ASK_BLACK
        }
    }
    if ((tests and TEST_LOCK) != 0 && (ask and proven.inv()) != 0) {
        proven = proven or lockTest(p, ask and proven.inv())
    }
    return proven
}

// Is the side to move in a pawn's check?
private fun pawnCheck(p: Position): Boolean {
    return (pawnHits(men(p, p.side or KING), p.side == WHITE) and men(p, (p.side xor WHITE) or PAWN)) != 0L
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const val DOMINO_PLIES = 3
const val DOMINO_MOVES = 10

// What a proof rests on, or why there is none.
const val MATERIAL = 0
const val LOCK = 1
const val DOMINO = 2
const val STUCK = 3
const val DEEP = 4
const val RULES = 5
const val MATE = 6
const val HORIZON = 7
const val BUDGET = 8
const val NOTHING = 9
val REASON_NAMES = arrayOf(
    "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
)

// The memory of the searches; one is enough for any number of them, one after another.
class Search {
    val position = Position()
    val code = LongArray(4)   // of the position a search stands at
    val seen = PositionSet()
    var flagged = 0   // one side: the search's budget left and why it failed
    var budget = 0
    var failure = 0
    val budgets = IntArray(2)   // both sides at once: the same for each, and the sides whose search failed
    val failures = IntArray(2)
    var dead = 0
    var moves = 0   // the moves played for the last answer
}

// The static tests that a move can change, asked after it while no en passant square stands.
private fun testsAfter(p: Position, checked: Boolean, kind: Int, to: Int, flags: Int): Int {
    val capture = (p.board[to].toInt() != 0 && (flags and FLAG_CASTLE) == 0) || (flags and FLAG_EN_PASSANT) != 0
    var tests = if (capture || (flags and FLAG_PROMOTION) != 0) TEST_MATERIAL else 0
    if (capture || kind == PAWN || p.enPassant != NO_SQUARE || checked) {
        tests = tests or TEST_LOCK
    }
    return tests
}

private fun fails(s: Search, why: Int): Boolean {
    s.failure = why
    return false
}

private fun domino(s: Search, depth: Int, tests: Int): Boolean {
    val p = s.position
    writeCode(p, s.code, 0)
    if (setPut(s.seen, s.code, 0, 0) >= 0) {
        return true   // met before: looked at there
    }
    if (tests != 0 && staticTests(p, askBit(s.flagged), tests) != 0) {
        return true
    }
    if (depth == 0) {
        val stands = standing(p)
        if (stands == PLAYING) {
            return fails(s, HORIZON)
        }
        return if (stands == MATED && p.side == s.flagged) fails(s, MATE) else true
    }
    val c = Context()
    look(p, c)
    val checked = c.checks > 0 && pawnCheck(p)
    var any = false
    var own = men(p, p.side) and stuckPawns(p).inv()
    while (own != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(own)
        val kind = p.board[from].toInt() and 7
        var targets = targetsOf(p, from, c)
        own = own and (own - 1L)
        if (targets != 0L) {
            any = true
        }
        while (targets != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(targets)
            val flags = flagsOf(p, kind, from, to)
            val choices = if ((flags and FLAG_PROMOTION) != 0) 4 else 1
            val next = testsAfter(p, checked, kind, to, flags)
            targets = targets and (targets - 1L)
            for (i in 0 until choices) {
                if (s.budget <= 0) {
                    return fails(s, BUDGET)
                }
                s.budget--
                val undo = make(p, from or (to shl 6) or (flags shl 12), PROMOTIONS[i].toInt())
                val ok = domino(s, depth - 1, if (p.enPassant == NO_SQUARE) next else 0)
                unmake(p, undo)
                if (!ok) {
                    return false
                }
            }
        }
    }
    return if (!any && p.side == s.flagged && c.checks > 0) fails(s, MATE) else true
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
private fun run(s: Search, flagged: Int, plies: Int, budget: Int): Boolean {
    setClear(s.seen)
    s.flagged = flagged
    s.budget = budget
    s.failure = NOTHING
    return domino(s, plies, 0)
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
private fun failBoth(s: Search, sides: Int, why: Int) {
    val m = sides and s.dead.inv()
    if ((m and ASK_WHITE) != 0) {
        s.failures[0] = why
    }
    if ((m and ASK_BLACK) != 0) {
        s.failures[1] = why
    }
    s.dead = s.dead or m
}

// One more move for the sides in live: those that can pay for it.
private fun pay(s: Search, live: Int): Int {
    var spent = 0
    for (i in 0 until 2) {
        if (((live shr i) and 1) == 0) {
            continue
        }
        if (s.budgets[i] <= 0) {
            spent = spent or (1 shl i)
        } else {
            s.budgets[i]--
        }
    }
    if (spent != 0) {
        failBoth(s, spent, BUDGET)
    }
    return live and spent.inv()
}

private fun dominoBoth(s: Search, depth: Int, live0: Int, tests: Int) {
    var live = live0
    val p = s.position
    writeCode(p, s.code, 0)
    val met = setPut(s.seen, s.code, 0, live)
    if (met >= 0) {
        live = live and met.inv()
        if (live == 0) {
            return
        }
        setTag(s.seen, s.code, 0, met or live)
    }
    if (tests != 0) {
        live = live and staticTests(p, live, tests).inv()
    }
    if (live == 0) {
        return
    }
    val mated = askBit(p.side)
    if (depth == 0) {
        val stands = standing(p)
        if (stands == PLAYING) {
            failBoth(s, live, HORIZON)
        } else if (stands == MATED) {
            failBoth(s, live and mated, MATE)
        }
        return
    }
    val c = Context()
    look(p, c)
    val checked = c.checks > 0 && pawnCheck(p)
    var any = false
    var own = men(p, p.side) and stuckPawns(p).inv()
    while (own != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(own)
        val kind = p.board[from].toInt() and 7
        var targets = targetsOf(p, from, c)
        own = own and (own - 1L)
        if (targets != 0L) {
            any = true
        }
        while (targets != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(targets)
            val flags = flagsOf(p, kind, from, to)
            val choices = if ((flags and FLAG_PROMOTION) != 0) 4 else 1
            val next = testsAfter(p, checked, kind, to, flags)
            targets = targets and (targets - 1L)
            for (i in 0 until choices) {
                live = pay(s, live)
                if (live == 0) {
                    return
                }
                val undo = make(p, from or (to shl 6) or (flags shl 12), PROMOTIONS[i].toInt())
                dominoBoth(s, depth - 1, live, if (p.enPassant == NO_SQUARE) next else 0)
                unmake(p, undo)
                live = live and s.dead.inv()
                if (live == 0) {
                    return
                }
            }
        }
    }
    if (!any && c.checks > 0) {
        failBoth(s, live and mated, MATE)
    }
}

// Of the sides in ask, those the searches from p prove.
private fun runBoth(s: Search, p: Position, ask: Int, plies: Int, budget: Int): Int {
    copyPosition(s.position, p)
    if (ask == ASK_WHITE || ask == ASK_BLACK) {
        val proven = run(s, if (ask == ASK_WHITE) WHITE else BLACK, plies, budget)
        s.failures[ask shr 1] = s.failure
        return if (proven) ask else 0
    }
    setClear(s.seen)
    s.budgets[0] = budget
    s.budgets[1] = budget
    s.failures[0] = NOTHING
    s.failures[1] = NOTHING
    s.dead = 0
    dominoBoth(s, plies, ask, 0)
    return ask and s.dead.inv()
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
class Proof {
    var proven = false
    var reason = 0
    var moves = 0
}

private fun answer(s: Search, proven: Boolean, reason: Int): Proof {
    val a = Proof()
    a.proven = proven
    a.reason = reason
    a.moves = s.moves
    return a
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
fun cannotBeMated(s: Search, p: Position, white: Boolean): Proof {
    val flagged = if (white) WHITE else BLACK
    s.moves = 0
    if (materialTest(p, flagged)) {
        return answer(s, true, MATERIAL)
    }
    if (lockTest(p, askBit(flagged)) != 0) {
        return answer(s, true, LOCK)
    }
    copyPosition(s.position, p)
    val proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if (proven) {
        return answer(s, true, DOMINO)
    }
    return answer(s, false, s.failure)
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
const val READ = 0
const val SYNTAX = 1
const val KINGS = 2
const val PAWN_RANK = 3
const val OPPONENT_IN_CHECK = 4
const val PAWNS = 5
const val PIECES = 6
const val PROMOTED = 7
const val CAPTURES = 8
const val CHECKS = 9
private val FEN_ERRORS = arrayOf(
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
)

// Puts a man (or 0) on a square and returns the one that was there.
private fun put(p: Position, sq: Int, man: Int): Int {
    val before = p.board[sq].toInt()
    if (before != 0) {
        p.bb[before] = p.bb[before] xor bit(sq)
        p.bb[before and WHITE] = p.bb[before and WHITE] xor bit(sq)
    }
    if (man != 0) {
        p.bb[man] = p.bb[man] or bit(sq)
        p.bb[man and WHITE] = p.bb[man and WHITE] or bit(sq)
    }
    p.board[sq] = man.toByte()
    return before
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
private fun beyond(n: Int, start: Int): Int {
    return if (n > start) n - start else 0
}

private fun materialProblem(p: Position): Int {
    for (i in 0 until 2) {
        val us = if (i == 0) WHITE else BLACK
        val pawns = java.lang.Long.bitCount(men(p, us or PAWN))
        val bishops = men(p, us or BISHOP)
        val extra = beyond(java.lang.Long.bitCount(men(p, us or QUEEN)), 1) + beyond(java.lang.Long.bitCount(men(p, us or ROOK)), 2) + beyond(java.lang.Long.bitCount(men(p, us or KNIGHT)), 2) + beyond(java.lang.Long.bitCount(bishops and DARK_SQUARES), 1) + beyond(java.lang.Long.bitCount(bishops and DARK_SQUARES.inv()), 1)
        if (pawns > 8) {
            return PAWNS
        }
        if (java.lang.Long.bitCount(men(p, us)) > 16) {
            return PIECES
        }
        if (extra > 8 - pawns) {
            return PROMOTED
        }
    }
    val fewest = IntArray(9)   // [j]: the fewest file changes for the pawns so far, from the first j starting files
    for (i in 0 until 2) {
        val us = if (i == 0) WHITE else BLACK
        val pawns = men(p, us or PAWN)
        var pawnFile = FILE_A
        if ((north(fillNorth(pawns, ALL)) and pawns) == 0L) {
            continue   // no two on one file: each may have stayed on its own
        }
        for (j in 0 until 9) {
            fewest[j] = 0
        }
        for (file in 0 until 8) {
            val n = java.lang.Long.bitCount(pawns and pawnFile)
            pawnFile = pawnFile shl 1
            for (one in 0 until n) {
                var left = fewest[0]
                fewest[0] = 99
                for (j in 1 until 9) {
                    val away = if (file > j - 1) file - (j - 1) else j - 1 - file
                    val here = left + away
                    left = fewest[j]
                    fewest[j] = if (here < fewest[j - 1]) here else fewest[j - 1]
                }
            }
        }
        if (fewest[8] > 16 - java.lang.Long.bitCount(men(p, us xor WHITE))) {
            return CAPTURES
        }
    }
    return READ
}

// The men that check the king on `king`, of colour by.
private fun checkers(p: Position, king: Int, by_: Int): Long {
    val occ = occupied(p)
    val queens = men(p, by_ or QUEEN)
    return ((if (by_ == WHITE) blackPawnFrom[king] else whitePawnFrom[king]) and men(p, by_ or PAWN)) or (knightFrom[king] and men(p, by_ or KNIGHT)) or (rookFrom(king, occ) and (men(p, by_ or ROOK) or queens)) or (bishopFrom(king, occ) and (men(p, by_ or BISHOP) or queens))
}

// Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
private fun safeWith(p: Position, a: Int, manA: Int, b: Int, manB: Int, c: Int, manC: Int): Boolean {
    val oldA = put(p, a, manA)
    val oldB = put(p, b, manB)
    val oldC = if (c >= 0) put(p, c, manC) else 0
    val safe = !inCheck(p)
    if (c >= 0) {
        put(p, c, oldC)
    }
    put(p, b, oldB)
    put(p, a, oldA)
    return safe
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
private fun answersAll(king: Int, checking: Long, s: Int, filled: Long): Boolean {
    var rest = checking and bit(s).inv()
    while (rest != 0L) {
        if ((between[(king shl 6) or java.lang.Long.numberOfTrailingZeros(rest)] and filled) == 0L) {
            return false
        }
        rest = rest and (rest - 1L)
    }
    return true
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
private fun checkExplained(p: Position, enPassant: Int, quiet: Boolean): Boolean {
    val side = p.side
    val mover = side xor WHITE
    val king = kingSquare(p, side)
    val white = mover == WHITE
    val up = if (white) 8 else -8
    val first = if (white) 0 else 7
    if (enPassant != NO_SQUARE) {
        return safeWith(p, enPassant - up, mover or PAWN, enPassant + up, 0, -1, 0)
    }
    val checking = checkers(p, king, mover)
    var all = men(p, mover)
    val empty = occupied(p).inv()
    // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    // pawn that promoted: each only if one is missing
    val missing = java.lang.Long.bitCount(men(p, side)) < 16
    val passant = missing && java.lang.Long.bitCount(men(p, side or PAWN)) < 8
    val promoted = java.lang.Long.bitCount(men(p, mover or PAWN)) < 8
    val taken = if (missing && !quiet) side or KNIGHT else 0
    while (all != 0L) {
        val s = java.lang.Long.numberOfTrailingZeros(all)
        val man = p.board[s].toInt()
        val kind = man and 7
        val file = s and 7
        val rank = if (white) s shr 3 else 7 - (s shr 3)
        val one = s - up
        all = all and (all - 1L)
        if (!quiet && (if (kind == PAWN) rank >= 2 else promoted && kind != KING && rank == 7)) {   // a pawn's advance or capture
            val free = (empty and bit(one)) != 0L
            if (free && answersAll(king, checking, s, bit(one)) && safeWith(p, one, mover or PAWN, s, 0, -1, 0)) {
                return true
            }
            if (free && kind == PAWN && rank == 3 && (empty and bit(one - up)) != 0L && answersAll(king, checking, s, bit(one - up)) && safeWith(p, one - up, mover or PAWN, s, 0, -1, 0)) {
                return true
            }
            for (sideStep in (-1)..1 step 2) {
                val x = one + sideStep
                if (file + sideStep < 0 || file + sideStep > 7 || (empty and bit(x)) == 0L) {
                    continue
                }
                if (taken != 0 && answersAll(king, checking, s, bit(x)) && safeWith(p, x, mover or PAWN, s, taken, -1, 0)) {
                    return true
                }
                if (kind == PAWN && passant && rank == 5 && free && answersAll(king, checking, s, bit(x) or bit(one)) && safeWith(p, x, mover or PAWN, s, 0, one, side or PAWN)) {
                    return true
                }
            }
        }
        if (kind == PAWN) {
            continue
        }
        var from = kingFrom[s]   // a piece's move
        if (kind == KNIGHT) {
            from = knightFrom[s]
        }
        if (kind == BISHOP) {
            from = bishopFrom(s, occupied(p))
        }
        if (kind == ROOK) {
            from = rookFrom(s, occupied(p))
        }
        if (kind == QUEEN) {
            from = rookFrom(s, occupied(p)) or bishopFrom(s, occupied(p))
        }
        from = from and empty
        while (from != 0L) {
            val x = java.lang.Long.numberOfTrailingZeros(from)
            from = from and (from - 1L)
            if (answersAll(king, checking, s, bit(x)) && safeWith(p, x, man, s, taken, -1, 0)) {
                return true
            }
        }
        if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   // castling, from any two files
            val rook = if (file == 6) s - 1 else s + 1
            if (p.board[rook].toInt() != (mover or ROOK)) {
                continue
            }
            for (kingFile in 1 until 7) {
                for (rookFile in 0 until 8) {
                    val a = 8 * first + kingFile
                    val b = 8 * first + rookFile
                    if (rookFile == kingFile || (file == 6) != (rookFile > kingFile)) {
                        continue
                    }
                    if (((bit(a) or bit(b)) and (empty or bit(s) or bit(rook)).inv()) != 0L) {
                        continue
                    }
                    if (!answersAll(king, checking, rook, bit(a) or bit(b))) {
                        continue
                    }
                    put(p, s, 0)
                    put(p, rook, 0)
                    put(p, a, man)
                    put(p, b, mover or ROOK)
                    val safe = !inCheck(p)
                    put(p, a, 0)
                    put(p, b, 0)
                    put(p, s, man)
                    put(p, rook, mover or ROOK)
                    if (safe) {
                        return true
                    }
                }
            }
        }
    }
    return false
}

// A letter of a FEN: the man it stands for, or 0.
private fun manOf(letter: Int): Int {
    val small = letter or 32
    val colour = if (letter == small) BLACK else WHITE
    if (small == 112) {
        return colour or PAWN
    }
    if (small == 110) {
        return colour or KNIGHT
    }
    if (small == 98) {
        return colour or BISHOP
    }
    if (small == 114) {
        return colour or ROOK
    }
    if (small == 113) {
        return colour or QUEEN
    }
    if (small == 107) {
        return colour or KING
    }
    return 0
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
private fun readCastling(p: Position, text: ByteArray, from: Int, to: Int) {
    var kingFile = -1
    val rookFiles = IntArray(2)
    rookFiles[0] = -1
    rookFiles[1] = -1
    p.castling = 0
    for (i in from until to) {
        val letter = text[i].toInt() or 32
        val white = letter != text[i].toInt()
        val us = if (white) WHITE else BLACK
        val first = if (white) 0 else 56
        val king = kingSquare(p, us) - first
        var file = -1
        if (text[i].toInt() == 45 || king < 0 || king > 7) {
            continue
        }
        val rooks = men(p, us or ROOK)
        if (letter == 107) {
            for (f in king + 1 until 8) {
                if ((rooks and bit(first + f)) != 0L) {
                    file = f
                }
            }
        } else if (letter == 113) {
            for (f in king - 1 downTo 0) {
                if ((rooks and bit(first + f)) != 0L) {
                    file = f
                }
            }
        } else if (letter >= 97 && letter <= 104 && (rooks and bit(first + letter - 97)) != 0L) {
            file = letter - 97
        }
        if (file < 0) {
            continue
        }
        val wing = if (file > king) 0 else 1
        if ((kingFile >= 0 && kingFile != king) || (rookFiles[wing] >= 0 && rookFiles[wing] != file)) {
            continue
        }
        kingFile = king
        rookFiles[wing] = file
        val right = (if (white) 0 else 2) + wing
        p.castling = p.castling or (1 shl right)
        p.castlingRook[right] = (first + file).toByte()
    }
    for (sq in 0 until 64) {
        p.rightsAt[sq] = 0
    }
    if (kingFile >= 0) {
        p.rightsAt[kingFile] = 3
        p.rightsAt[56 + kingFile] = 12
    }
    for (wing in 0 until 2) {
        if (rookFiles[wing] < 0) {
            continue
        }
        p.rightsAt[rookFiles[wing]] = (1 shl wing).toByte()
        p.rightsAt[56 + rookFiles[wing]] = (4 shl wing).toByte()
    }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
private fun readNumber(text: ByteArray, from: Int, to: Int): Int {
    var n = 0
    if (to == from + 1 && text[from].toInt() == 45) {
        return 0
    }
    for (i in from until to) {
        if (text[i].toInt() < 48 || text[i].toInt() > 57) {
            return -1
        }
        n = 10 * n + (text[i].toInt() - 48)
        if (n > 9999) {
            n = 9999
        }
    }
    return n
}

private fun castlingLetter(letter: Int): Boolean {
    val small = letter or 32
    return (small >= 97 && small <= 104) || small == 107 || small == 113
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
private fun readFenBytes(p: Position, text: ByteArray, n: Int, strict: Boolean): Int {
    val start = IntArray(6)
    val end = IntArray(6)
    var fields = 0
    var i = 0
    buildTables()
    for (f in 0 until 6) {   // the fields; those after the side to move may be missing
        start[f] = 0
        end[f] = 0
    }
    while (i < n && fields < 6) {
        while (i < n && (text[i].toInt() == 32 || (text[i].toInt() >= 9 && text[i].toInt() <= 13))) {
            i++
        }
        if (i == n) {
            break
        }
        start[fields] = i
        while (i < n && text[i].toInt() != 32 && (text[i].toInt() < 9 || text[i].toInt() > 13)) {
            i++
        }
        end[fields] = i
        fields++
    }
    if (fields < 2) {
        return SYNTAX
    }
    // the board
    for (k in 0 until 16) {
        p.bb[k] = 0L
    }
    for (sq in 0 until 64) {
        p.board[sq] = 0
    }
    var rank = 7
    var file = 0
    for (k in start[0] until end[0]) {
        val letter = text[k].toInt()
        if (letter == 47) {
            if (file != 8 || rank == 0) {
                return SYNTAX
            }
            rank--
            file = 0
        } else if (letter >= 49 && letter <= 56) {
            file += letter - 48
        } else {
            val man = manOf(letter)
            if (man == 0 || file > 7) {
                return SYNTAX
            }
            put(p, 8 * rank + file, man)
            file++
        }
    }
    if (file != 8 || rank != 0) {
        return SYNTAX
    }
    // the other fields
    if (end[1] - start[1] != 1 || (text[start[1]].toInt() != 119 && text[start[1]].toInt() != 98)) {
        return SYNTAX
    }
    val white = text[start[1]].toInt() == 119
    val rights = end[2] - start[2] > 1 || (fields > 2 && text[start[2]].toInt() != 45)
    if (rights) {
        for (k in start[2] until end[2]) {
            if (!castlingLetter(text[k].toInt())) {
                return SYNTAX
            }
        }
    }
    var square = NO_SQUARE
    if (end[3] - start[3] == 2) {
        val f = text[start[3]].toInt() - 97
        val r = text[start[3] + 1].toInt() - 49
        if (!onBoard(f, r)) {
            return SYNTAX
        }
        square = 8 * r + f
    } else if (fields > 3 && (end[3] - start[3] != 1 || text[start[3]].toInt() != 45)) {
        return SYNTAX
    }
    p.side = if (white) WHITE else BLACK
    p.enPassant = NO_SQUARE
    p.halfmove = readNumber(text, start[4], end[4])
    if (p.halfmove < 0 || readNumber(text, start[5], end[5]) < 0) {
        return SYNTAX
    }
    if (java.lang.Long.bitCount(men(p, WHITE or KING)) != 1 || java.lang.Long.bitCount(men(p, BLACK or KING)) != 1) {
        return KINGS
    }
    if (((men(p, WHITE or PAWN) or men(p, BLACK or PAWN)) and (RANK_1 or RANK_8)) != 0L) {
        return PAWN_RANK
    }
    readCastling(p, text, start[2], end[2])
    // the en passant square stands only behind a pawn that has just advanced two squares
    val up = if (white) 8 else -8
    if (square != NO_SQUARE) {
        val stands = (square shr 3) == (if (white) 5 else 2) && p.halfmove == 0 && p.board[square].toInt() == 0
        if (!stands || p.board[square + up].toInt() != 0 || p.board[square - up].toInt() != ((p.side xor WHITE) or PAWN)) {
            square = NO_SQUARE
        }
    }
    if (attackedBy(p, kingSquare(p, p.side xor WHITE), p.side, occupied(p))) {
        return OPPONENT_IN_CHECK
    }
    if (strict) {
        val problem = materialProblem(p)
        if (problem != READ) {
            return problem
        }
        if (square != NO_SQUARE && !checkExplained(p, square, false)) {
            square = NO_SQUARE
        }
        if (square == NO_SQUARE && inCheck(p) && (p.halfmove == 0 || !checkExplained(p, NO_SQUARE, true))) {
            if (!checkExplained(p, NO_SQUARE, false)) {
                return CHECKS
            }
            p.halfmove = 0   // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if (square != NO_SQUARE && canCaptureEnPassant(p, square)) {
        p.enPassant = square
    }
    return READ
}

// ==== 14. A game ====

// How a game stands.
const val ONGOING = 0
const val WHITE_MATES = 1
const val BLACK_MATES = 2
const val STALEMATE = 3
const val SEVENTY_FIVE_MOVES = 4
const val FIVEFOLD = 5
const val DEAD_POSITION = 6
const val WHITE_ON_TIME = 7
const val BLACK_ON_TIME = 8
const val WHITE_BY_RESIGNATION = 9
const val BLACK_BY_RESIGNATION = 10
const val DRAW_ON_TIME = 11
const val DRAW_ON_RESIGNATION = 12
const val FIFTY_MOVES = 13
const val THREEFOLD = 14
val RESULT_NAMES = arrayOf(
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
)
const val MAX_HISTORY = 160

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
class Game {
    val position = Position()
    var result = 0   // ONGOING until the game ends
    var ply = 0   // plies played
    var repetitions = 0   // how many times the position has occurred
    var whiteDownAt = 0   // the ply at which each side was proven unable to mate, or -1
    var blackDownAt = 0
    var fiftyMoves = false   // the rules it ends at by itself
    var threefold = false
    val history = LongArray(640)   // the codes of the positions since the last capture or pawn move
    var length = 0
    var passantBefore = false   // of the position before: did an en passant capture stand, a pawn's check?
    var checkBefore = false
    val search = newSearch()
}

private fun sameCode(k: LongArray, i: Int, j: Int): Boolean {
    return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3]
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
private fun lowerFlags(g: Game, tests: Int) {
    val p = g.position
    val s = g.search
    val ask = (if (g.blackDownAt < 0) ASK_WHITE else 0) or (if (g.whiteDownAt < 0) ASK_BLACK else 0)
    if (ask == 0) {
        return
    }
    var proven = if (tests != 0) staticTests(p, ask, tests) else 0
    if ((ask and proven.inv()) != 0) {
        val open_ = ask and proven.inv()
        proven = proven or runBoth(s, p, open_, DOMINO_PLIES, DOMINO_MOVES)
    }
    if ((proven and ASK_BLACK) != 0) {
        g.whiteDownAt = g.ply
    }
    if ((proven and ASK_WHITE) != 0) {
        g.blackDownAt = g.ply
    }
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
private fun judge(g: Game, tests: Int) {
    val p = g.position
    val stands = standing(p)
    if (stands != PLAYING) {
        g.result = if (stands == STALEMATED) STALEMATE else if (p.side == WHITE) BLACK_MATES else WHITE_MATES
        return
    }
    lowerFlags(g, tests)
    if (p.halfmove >= (if (g.fiftyMoves) 100 else 150)) {
        g.result = if (g.fiftyMoves) FIFTY_MOVES else SEVENTY_FIVE_MOVES
    } else if (g.repetitions >= (if (g.threefold) 3 else 5)) {
        g.result = if (g.threefold) THREEFOLD else FIVEFOLD
    } else if (g.whiteDownAt >= 0 && g.blackDownAt >= 0) {
        g.result = DEAD_POSITION
    }
    g.passantBefore = p.enPassant != NO_SQUARE
    g.checkBefore = pawnCheck(p)
}

private fun gameOpen(g: Game, p: Position, fiftyMoves: Boolean, threefold: Boolean) {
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
fun gamePlay(g: Game, from: Int, to: Int, promotion: Int): Boolean {
    val p = g.position
    if (g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
        return false
    }
    if ((men(p, p.side) and bit(from)) == 0L) {
        return false
    }
    val c = Context()
    look(p, c)
    if ((targetsOf(p, from, c) and bit(to)) == 0L) {
        return false
    }
    val flags = flagsOf(p, p.board[from].toInt() and 7, from, to)
    val promotes = (flags and FLAG_PROMOTION) != 0
    if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) {
        return false
    }
    make(p, from or (to shl 6) or (flags shl 12), promotion)
    g.ply++
    // a position before a capture or a pawn move can never come back
    if (p.halfmove == 0) {
        g.length = 0
    }
    if (g.length == MAX_HISTORY) {
        for (i in WORDS until MAX_HISTORY * WORDS) {
            g.history[i - WORDS] = g.history[i]
        }
        g.length--
    }
    val now = WORDS * g.length
    writeCode(p, g.history, now)
    g.length++
    g.repetitions = 1
    for (i in now - 2 * WORDS downTo 0 step 8) {
        if (sameCode(g.history, i, now)) {
            g.repetitions++
        }
    }
    val tests = if (p.halfmove == 0) TEST_BOTH else if (g.passantBefore || g.checkBefore) TEST_LOCK else 0
    judge(g, if (p.enPassant != NO_SQUARE) 0 else tests)
    return true
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
fun gameCanClaim(g: Game): Boolean {
    return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3)
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
fun gameVerdict(g: Game, white: Boolean, resigns: Boolean): Int {
    if (g.result != ONGOING) {
        return g.result
    }
    if ((if (white) g.blackDownAt else g.whiteDownAt) >= 0) {
        return if (resigns) DRAW_ON_RESIGNATION else DRAW_ON_TIME
    }
    if (white) {
        return if (resigns) BLACK_BY_RESIGNATION else BLACK_ON_TIME
    }
    return if (resigns) WHITE_BY_RESIGNATION else WHITE_ON_TIME
}

// ==== 15. The rest of the interface ====

/** Reads a FEN. Throws IllegalArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
    "pieces", "promo", "captures" or "checks" (the last five only when strict). */
fun readFen(fen: String, strict: Boolean = true): Position {
    val text = ByteArray(fen.length) { if (fen[it].toInt() < 128) fen[it].toByte() else 1 }
    val p = Position()
    val why = readFenBytes(p, text, text.size, strict)
    if (why != READ) throw IllegalArgumentException(FEN_ERRORS[why])
    return p
}

/** The memory of the searches: one for each thread, for any number of questions. */
fun newSearch(): Search {
    val s = Search()
    setStart(s.seen)
    return s
}

/** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    fiftyMoves and at threefold repetition with threefold; and at a dead position. */
fun newGame(p: Position, fiftyMoves: Boolean = false, threefold: Boolean = false): Game {
    val g = Game()
    gameOpen(g, p, fiftyMoves, threefold)
    return g
}
