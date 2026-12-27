// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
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
private val bitsIn = ByteArray(512)   // how many bits a number below 512 has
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

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
private fun slidersOn(sq: Int, occ: Long, bishops: Long, rooks: Long): Long {
    return (bishopFrom(sq, occ) and bishops) or (rookFrom(sq, occ) and rooks)
}

private fun snipersOn(sq: Int, bishops: Long, rooks: Long): Long {
    return (bishopOpen[sq] and bishops) or (rookOpen[sq] and rooks)
}

private fun squaresBetween(a: Int, b: Int): Long {
    return between[(a shl 6) or b]
}

private fun lineThrough(a: Int, b: Int): Long {
    return lineOf[(a shl 6) or b]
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
    for (i in 1 until 512) {
        bitsIn[i] = (bitsIn[i shr 1].toInt() + (i and 1)).toByte()
    }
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

private fun setHas(s: PositionSet, k: LongArray, at: Int): Boolean {
    return (s.slots[setFind(s, k, at)] ushr 16).toInt() == s.generation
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
    var side = 0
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

private fun takeCensus(b: LongArray, side: Int, c: Census) {
    c.side = side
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

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
private fun diagonalMeets(from: Int, block: Long, squares: Long): Boolean {
    return (bishopFrom(from, block) and squares) != 0L
}

private fun stalemateGuard(taken0: Long, reach: Long, shut: Long, enemyKing: Long, enemyBishops: Boolean, block: Long): Long {
    var taken = taken0
    var guard = 0L
    while (taken != 0L) {
        val sq = java.lang.Long.numberOfTrailingZeros(taken)
        val pawn = bit(sq)
        val near = kingFrom[sq]
        val from = near and enemyKing
        var kings = reach and (near or pawn).inv()
        val closed = shut or near or pawn
        var held = true
        taken = taken and (taken - 1L)
        while (kings != 0L && held) {
            val k = java.lang.Long.numberOfTrailingZeros(kings)
            kings = kings and (kings - 1L)
            if ((kingFrom[k] and closed.inv()) != 0L) {
                held = false
            } else if (enemyBishops && diagonalMeets(k, block or pawn, from)) {
                held = false
            }
        }
        if (held) {
            guard = guard or pawn
        }
    }
    return guard
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
private fun checkSeed(c: Census): Long {
    val white = c.side == WHITE
    val king = if (white) c.wk else c.bk
    val enemy = if (white) c.bk else c.wk
    val own = if (white) c.wp else c.bp
    val pawns = if (white) c.bp else c.wp
    if ((c.wb or c.bb) != 0L) {
        return king
    }
    val checking = pawnHits(king, white) and pawns
    if (checking == 0L) {
        return king
    }
    val steps = kingFrom[java.lang.Long.numberOfTrailingZeros(king)] and own.inv() and pawnHits(pawns, !white).inv() and kingFrom[java.lang.Long.numberOfTrailingZeros(enemy)].inv()
    if (steps == 0L || (pawnHits(checking, !white) and own) != 0L) {
        return king
    }
    return steps
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
private fun lockLevel(c: Census, frozen: Long, out_: Reach): Boolean {
    val wp = c.wp
    val bp = c.bp
    val wk = c.wk
    val bk = c.bk
    val whiteFrozen = frozen == wk
    val blackFrozen = frozen == bk
    if (pawnsBreak(fillNorth(wp, ((bp and wk.inv()) or frozen).inv()), fillSouth(bp, ((wp and bk.inv()) or frozen).inv()))) {
        return false
    }
    val nearWhite = if (whiteFrozen) zone(wk) else 0L
    val nearBlack = if (blackFrozen) zone(bk) else 0L
    val wSeed = if (frozen == 0L && c.side == WHITE) checkSeed(c) else wk
    val bSeed = if (frozen == 0L && c.side == BLACK) checkSeed(c) else bk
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
    while (changed) {
        val wWallBefore = wWall
        val bWallBefore = bWall
        wWall = (wp and (bTake and wGuard.inv()).inv()) or frozen
        bWall = (bp and (wTake and bGuard.inv()).inv()) or frozen
        val wf = wFixed and wWall and south(bWall or wFixed)
        val bf = bFixed and bWall and north(wWall or bFixed)
        if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
            break
        }
        val bHits = sideways(south(bf))
        val wHits = sideways(north(wf))
        var w = wKing
        var b = bKing
        val wOpen = (wf or bHits or nearBlack).inv()
        val bOpen = (bf or wHits or nearWhite).inv()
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
        if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
            return false   // the frozen king can move
        }
        val bt = takesSouth(bTake or b, bWall)
        val wt = takesNorth(wTake or w, wWall)
        val block = wf or bf
        val wTaken = wp and bt and wf
        val bTaken = bp and wt and bf
        var wg = 0L
        var bg = 0L
        if (c.wb == 0L && wTaken != 0L && wp == wf) {
            wg = stalemateGuard(wTaken, w, wf or bHits, b, c.bb != 0L, block)
        }
        if (c.bb == 0L && bTaken != 0L && bp == bf) {
            bg = stalemateGuard(bTaken, b, bf or wHits, w, c.wb != 0L, block)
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
    if ((wGuard or bGuard) != 0L) {   // a king that takes a guarded pawn ends the game: its reach stops there
        val wOpen = (wFixed or sideways(south(bFixed)) or nearBlack or (bp and bGuard)).inv()
        val bOpen = (bFixed or sideways(north(wFixed)) or nearWhite or (wp and wGuard)).inv()
        wKing = wSeed
        bKing = bSeed
        // both kings' reaches in one loop, two steps a round: a processor works on the two at once
        val wEast = wOpen and FILE_A.inv()
        val wWest = wOpen and FILE_H.inv()
        val bEast = bOpen and FILE_A.inv()
        val bWest = bOpen and FILE_H.inv()
        var wSeen = 0L
        var bSeen = 0L
        while (((wKing xor wSeen) or (bKing xor bSeen)) != 0L) {
            var v = wKing or (wKing shl 8) or (wKing ushr 8)
            var u = bKing or (bKing shl 8) or (bKing ushr 8)
            wSeen = wKing or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
            bSeen = bKing or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
            v = wSeen or (wSeen shl 8) or (wSeen ushr 8)
            u = bSeen or (bSeen shl 8) or (bSeen ushr 8)
            wKing = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v ushr 1) and wWest)
            bKing = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u ushr 1) and bWest)
        }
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

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
const val MAX_PAIRS = 3

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
class Family {
    var wp = 0L
    var bp = 0L
    var wall = 0L
    var wKing = 0L
    var bKing = 0L
    var wTake = 0L
    var bTake = 0L
    var wBish = 0L
    var bBish = 0L
    var wCone = 0L
    var bCone = 0L
    var wFixed = 0L
    var bFixed = 0L
}

// lockLevel on a family, in place.
private fun familyLevel(c: Census, g: Family, frozen: Long): Boolean {
    val wp = g.wp
    val bp = g.bp
    val wk = c.wk
    val bk = c.bk
    val wall = g.wall or frozen
    val whiteFrozen = frozen == wk
    val blackFrozen = frozen == bk
    val nearWhite = if (whiteFrozen) zone(wk) else 0L
    val nearBlack = if (blackFrozen) zone(bk) else 0L
    if (pawnsBreak(fillNorth(wp, ((bp and g.wTake.inv()) or wall).inv()), fillSouth(bp, ((wp and g.bTake.inv()) or wall).inv()))) {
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
    while (changed) {
        val wWallBefore = wWall
        val bWallBefore = bWall
        wWall = (wp and bTake.inv()) or wall
        bWall = (bp and wTake.inv()) or wall
        val wf = wFixed and wWall and south(bWall or wFixed)
        val bf = bFixed and bWall and north(wWall or bFixed)
        if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
            break
        }
        var w = wKing
        var b = bKing
        val wOpen = (wf or sideways(south(bf)) or nearBlack).inv()
        val bOpen = (bf or sideways(north(wf)) or nearWhite).inv()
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
        if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
            return false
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
    var wBish = g.wBish
    var bBish = g.bBish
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
private fun familyProves(c: Census, g: Family, frozen: Long, held: Long, ask: Int): Int {
    if (!familyLevel(c, g, frozen)) {
        return 0
    }
    if ((held and (g.wFixed or g.bFixed).inv()) != 0L) {
        return 0
    }
    val s = Reach()
    s.wCone = g.wCone
    s.bCone = g.bCone
    s.wKing = g.wKing
    s.bKing = g.bKing
    s.wBish = g.wBish
    s.bBish = g.bBish
    s.boxed = 0L
    return ask and netLeaksTo(c, s, ask).inv()
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
private val POWER_OF_3 = byteArrayOf(
    1, 3, 9, 27
)
private fun familiesProve(c: Census, first: Family, gaps0: Long, k: Int, frozen: Long, ask0: Int): Int {
    var gaps = gaps0
    var ask = ask0
    val sets = LongArray(162)   // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    val gap = LongArray(3)
    for (i in 0 until k) {
        gap[i] = bit(java.lang.Long.numberOfTrailingZeros(gaps))
        gaps = gaps and (gaps - 1L)
    }
    sets[0] = first.wKing
    sets[1] = first.bKing
    sets[2] = first.wTake
    sets[3] = first.bTake
    sets[4] = first.wBish
    sets[5] = first.bBish
    for (f in 1 until POWER_OF_3[k].toInt()) {
        if (ask == 0) {
            return 0
        }
        val g = Family()
        g.wp = c.wp
        g.bp = c.bp
        g.wall = 0L
        g.wKing = 0L
        g.bKing = 0L
        g.wTake = 0L
        g.bTake = 0L
        g.wBish = 0L
        g.bBish = 0L
        var held = 0L
        var rest = f
        for (i in 0 until k) {
            val state = rest % 3
            val pawn = if (state == 1) south(gap[i]) else north(gap[i])
            rest /= 3
            if (state == 0) {
                g.wall = g.wall or gap[i]
                held = held or south(gap[i]) or north(gap[i])
                continue
            }
            if (state == 1) {
                g.wp = (g.wp and pawn.inv()) or gap[i]
            } else {
                g.bp = (g.bp and pawn.inv()) or gap[i]
            }
            val from = 6 * (f - state * POWER_OF_3[i].toInt())
            g.wKing = g.wKing or (sets[from] and gap[i].inv())
            g.bKing = g.bKing or (sets[from + 1] and gap[i].inv())
            g.wTake = g.wTake or sets[from + 2]
            g.bTake = g.bTake or sets[from + 3]
            g.wBish = g.wBish or (sets[from + 4] and gap[i].inv())
            g.bBish = g.bBish or (sets[from + 5] and gap[i].inv())
        }
        ask = familyProves(c, g, frozen, held, ask)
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
private fun pairsLevel(c: Census, gaps: Long, k: Int, frozen: Long, ask: Int): Int {
    var rest = ask
    var proven = 0
    val s = Reach()
    if (k <= MAX_PAIRS) {
        val g = Family()
        g.wp = c.wp
        g.bp = c.bp
        g.wall = gaps
        g.wKing = c.wk
        g.bKing = c.bk
        g.wTake = c.wk
        g.bTake = c.bk
        g.wBish = c.wb
        g.bBish = c.bb
        if (!familyLevel(c, g, frozen)) {
            return 0
        }
        s.wCone = g.wCone
        s.bCone = g.bCone
        s.wKing = g.wKing
        s.bKing = g.bKing
        s.wBish = g.wBish
        s.bBish = g.bBish
        s.boxed = 0L
        if (((south(gaps) or north(gaps)) and (g.wFixed or g.bFixed).inv()) == 0L) {
            rest = ask and netLeaksTo(c, s, ask).inv()
            if (rest != 0) {
                proven = familiesProve(c, g, gaps, k, frozen, rest)
            }
        }
        rest = rest and proven.inv()
    }
    if (rest != 0 && lockLevel(c, frozen, s)) {
        proven = proven or (rest and netLeaksTo(c, s, rest).inv())
    }
    return proven
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
class Boxes {
    var wx = 0L
    var bx = 0L
    var wSteps = 0L
    var bSteps = 0L
    var wkHolds = false
    var bkHolds = false
}

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
private fun boxedSteps(knights0: Long, rooks: Long, queens: Long, own: Long): Long {
    var knights = knights0
    val straight = rooks or queens
    var steps = sideways(straight) or north(straight) or south(straight) or diagonal(queens)
    if ((steps and own.inv()) != 0L) {
        return 0L
    }
    while (knights != 0L) {
        steps = steps or knightFrom[java.lang.Long.numberOfTrailingZeros(knights)]
        knights = knights and (knights - 1L)
    }
    return if ((steps and own.inv()) != 0L) 0L else steps
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
private fun stillBishops(b: Long, held: Long, enemyReach: Long): Long {
    var still = b and enemyReach.inv()
    var last = 0L
    while (still != last) {
        var m = still
        last = still
        while (m != 0L) {
            val one = bit(java.lang.Long.numberOfTrailingZeros(m))
            m = m and (m - 1L)
            if ((diagonal(one) and (held or last).inv()) != 0L) {
                still = still and one.inv()
            }
        }
    }
    return still
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
private fun boxedLevel(c: Census, x: Boxes, frozen: Long, out_: Reach): Boolean {
    val wp = c.wp
    val bp = c.bp
    val wk = c.wk
    val bk = c.bk
    val wx = x.wx
    val bx = x.bx
    val whiteFrozen = frozen == wk
    val blackFrozen = frozen == bk
    val nearWhite = if (whiteFrozen) zone(wk) else 0L
    val nearBlack = if (blackFrozen) zone(bk) else 0L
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
    while (changed) {
        val wBoxed = wx and (bKing or bBish).inv()
        val bBoxed = bx and (wKing or wBish).inv()
        val walls = frozen or wBoxed or bBoxed
        val wWall = (wp and bTake.inv()) or walls
        val bWall = (bp and wTake.inv()) or walls
        val wf = wFixed and wWall and south(bWall or wFixed)
        val bf = bFixed and bWall and north(wWall or bFixed)
        val wc = fillNorth(wCone, bWall.inv())
        val bc = fillSouth(bCone, wWall.inv())
        val wStill = stillBishops(c.wb, wf or wBoxed, bKing or bBish)
        val bStill = stillBishops(c.bb, bf or bBoxed, wKing or wBish)
        var w = wKing
        var b = bKing
        var wb = wBish
        var bb = bBish
        val open_ = (wf or bf).inv()
        val wOpen = (wf or sideways(south(bf)) or nearBlack or wBoxed or wStill).inv()
        val bOpen = (bf or sideways(north(wf)) or nearWhite or bBoxed or bStill).inv()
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
        // and both sides' bishops
        val openEast = open_ and FILE_A.inv()
        val openWest = open_ and FILE_H.inv()
        var wbSeen = 0L
        var bbSeen = 0L
        while (((wb xor wbSeen) or (bb xor bbSeen)) != 0L) {
            var v = (wb shl 8) or (wb ushr 8)
            var u = (bb shl 8) or (bb ushr 8)
            wbSeen = wb or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
            bbSeen = bb or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
            v = (wbSeen shl 8) or (wbSeen ushr 8)
            u = (bbSeen shl 8) or (bbSeen ushr 8)
            wb = wbSeen or ((v shl 1) and openEast) or ((v ushr 1) and openWest)
            bb = bbSeen or ((u shl 1) and openEast) or ((u ushr 1) and openWest)
        }
        val bt = takesSouth(bTake or b, bWall)
        val wt = takesNorth(wTake or w, wWall)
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
    val wLast = wx and (bKing or bBish).inv()
    val bLast = bx and (wKing or wBish).inv()
    if (pawnsBreak(wCone, bCone)) {
        return false
    }
    if (((north(sideways(wCone)) and bx) or (south(sideways(bCone)) and wx)) != 0L) {
        return false   // a pawn can take one
    }
    if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
        return false
    }
    if (((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0L) {
        return false
    }
    // does every step square stay held?
    val wHeld = wFixed or wLast or stillBishops(c.wb, wFixed or wLast, bKing or bBish) or (if (whiteFrozen && x.wkHolds) wk else 0L)
    val bHeld = bFixed or bLast or stillBishops(c.bb, bFixed or bLast, wKing or wBish) or (if (blackFrozen && x.bkHolds) bk else 0L)
    if (((x.wSteps and wHeld.inv()) or (x.bSteps and bHeld.inv())) != 0L) {
        return false
    }
    out_.wCone = wCone
    out_.bCone = bCone
    out_.wKing = wKing
    out_.bKing = bKing
    out_.wBish = wBish
    out_.bBish = bBish
    out_.boxed = wx or bx
    return true
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
private fun rookOrQueenFree(b: LongArray): Boolean {
    val w = b[WHITE or ROOK] or b[WHITE or QUEEN]
    val v = b[BLACK or ROOK] or b[BLACK or QUEEN]
    return ((sideways(w) and b[WHITE].inv()) or (sideways(v) and b[BLACK].inv())) != 0L
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
private fun boxedTest(b: LongArray, side: Int, castling: Int, ask: Int): Int {
    val wk = b[WHITE or KING]
    val bk = b[BLACK or KING]
    val none = 0L
    val x = Boxes()
    x.wx = b[WHITE or KNIGHT] or b[WHITE or ROOK] or b[WHITE or QUEEN]
    x.bx = b[BLACK or KNIGHT] or b[BLACK or ROOK] or b[BLACK or QUEEN]
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    x.wkHolds = (castling and 3) == 0 && (b[WHITE or ROOK] and (((wk and bit(6)) ushr 1) or ((wk and bit(2)) shl 1))) == 0L
    x.bkHolds = (castling and 12) == 0 && (b[BLACK or ROOK] and (((bk and bit(62)) ushr 1) or ((bk and bit(58)) shl 1))) == 0L
    x.wSteps = boxedSteps(b[WHITE or KNIGHT], b[WHITE or ROOK], b[WHITE or QUEEN], b[WHITE] and (if (x.wkHolds) none else wk).inv())
    if (x.wx != 0L && x.wSteps == 0L) {
        return 0
    }
    x.bSteps = boxedSteps(b[BLACK or KNIGHT], b[BLACK or ROOK], b[BLACK or QUEEN], b[BLACK] and (if (x.bkHolds) none else bk).inv())
    if (x.bx != 0L && x.bSteps == 0L) {
        return 0
    }
    val c = Census()
    takeCensus(b, side, c)
    val held = c.wp or c.bp or sideways(north(c.wp) or south(c.bp))
    var open_ = ask
    val s = Reach()
    for (i in 0 until 3) {
        if (open_ == 0) {
            break
        }
        val frozen = if (i == 0) 0L else if (i == 1) wk else bk
        val own = if (i == 1) x.wx or c.wb else x.bx or c.bb
        if (frozen != 0L && (kingFrom[java.lang.Long.numberOfTrailingZeros(frozen)] and (held or own).inv()) != 0L) {
            continue
        }
        if (boxedLevel(c, x, frozen, s)) {
            open_ = netLeaksTo(c, s, open_)
        }
    }
    return ask and open_.inv()
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
private fun materStuck(b: LongArray, flagged: Int): Boolean {
    val mater = flagged xor WHITE
    val white = flagged == WHITE
    val pawns = b[flagged or PAWN]
    val king = b[flagged or KING]
    val enemyPawns = b[mater or PAWN]
    val enemyKing = b[mater or KING]
    val occ = pawns or king or enemyPawns or enemyKing
    val up = ahead(pawns, white)
    val enemyUp = ahead(enemyPawns, !white)
    if ((enemyUp and occ.inv()) != 0L && (up and occ.inv()) != 0L) {
        return false
    }
    val hits = pawnHits(pawns, white)
    val enemyHits = pawnHits(enemyPawns, !white)
    if ((hits and (enemyPawns or enemyKing)) != 0L) {
        return false   // a capture is left
    }
    val one = up and occ.inv()
    val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
    val pushes = one or two
    val near = kingFrom[java.lang.Long.numberOfTrailingZeros(enemyKing)]
    val steps = kingFrom[java.lang.Long.numberOfTrailingZeros(king)] and pawns.inv() and enemyHits.inv() and near.inv()
    val check = (king and enemyHits) != 0L
    if (check && steps == 0L) {
        return false   // mated now
    }
    val stays = pushes != 0L && !check   // a pawn moves instead: the king stays
    if (steps == 0L && !stays) {
        return true   // stalemate now
    }
    var covered = if (stays) kingFrom[java.lang.Long.numberOfTrailingZeros(king)] else ALL   // next to the king wherever it goes
    var m = steps
    while (m != 0L) {
        covered = covered and kingFrom[java.lang.Long.numberOfTrailingZeros(m)]
        m = m and (m - 1L)
    }
    if ((enemyUp and (pawns or enemyPawns or enemyKing or (if (steps == 0L) king else 0L)).inv()) != 0L) {
        return false   // a pawn may be freed
    }
    if ((enemyHits and pawns) != 0L) {
        return false   // or take one
    }
    val blocked = pawns and ahead(up and occ, !white)   // these pawns keep their attacks
    if ((near and (enemyPawns or pawnHits(blocked, white) or covered).inv()) != 0L) {
        return false
    }
    if ((pushes and (enemyHits or near)) != 0L) {
        return false   // a push opens a capture
    }
    return (two and sideways(enemyPawns)) == 0L   // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
private fun forcedStep(b: LongArray, side: Int, after: LongArray): Boolean {
    val them = side xor WHITE
    val white = side == WHITE
    val king = b[side or KING]
    val own = b[side or PAWN]
    val enemies = b[them or PAWN]
    val checking = pawnHits(king, white) and enemies
    val step = kingFrom[java.lang.Long.numberOfTrailingZeros(king)] and own.inv() and pawnHits(enemies, !white).inv() and kingFrom[java.lang.Long.numberOfTrailingZeros(b[them or KING])].inv()
    if (step == 0L || several(step) || (pawnHits(checking, !white) and own) != 0L) {
        return false
    }
    for (i in 0 until 16) {
        after[i] = b[i]
    }
    after[side or KING] = step
    after[side] = (b[side] and king.inv()) or step
    after[them or PAWN] = enemies and step.inv()
    after[them] = b[them] and step.inv()
    return true
}

// One level: of the sides in open, those it leaves open.
private fun oneLevel(c: Census, gaps: Long, frozen: Long, open_: Int): Int {
    if (gaps != 0L) {
        return open_ and pairsLevel(c, gaps, java.lang.Long.bitCount(gaps), frozen, open_).inv()
    }
    val s = Reach()
    if (!lockLevel(c, frozen, s)) {
        return open_
    }
    return netLeaksTo(c, s, open_)
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
private fun simpleTest(b: LongArray, side: Int, ask: Int): Int {
    val c = Census()
    takeCensus(b, side, c)
    val gaps = north(c.wp) and south(c.bp) and (c.wp or c.bp).inv()
    var open_ = oneLevel(c, gaps, 0L, ask)
    if (open_ != 0) {
        val held = c.wp or c.bp or sideways(north(c.wp) or south(c.bp))
        if ((kingFrom[java.lang.Long.numberOfTrailingZeros(c.wk)] and held.inv()) == 0L) {
            open_ = oneLevel(c, gaps, c.wk, open_)
        }
        if (open_ != 0 && (kingFrom[java.lang.Long.numberOfTrailingZeros(c.bk)] and held.inv()) == 0L) {
            open_ = oneLevel(c, gaps, c.bk, open_)
        }
        if ((open_ and askBit(side)) != 0 && (c.wb or c.bb) == 0L && materStuck(b, side)) {
            open_ = open_ and askBit(side).inv()
        }
    }
    return ask and open_.inv()
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
private fun lockBoard(b: LongArray, side: Int, castling: Int, ask: Int): Int {
    val bishops = b[WHITE or BISHOP] or b[BLACK or BISHOP]
    val simple = b[WHITE or PAWN] or b[BLACK or PAWN] or b[WHITE or KING] or b[BLACK or KING] or bishops
    if ((b[WHITE] or b[BLACK]) != simple) {
        return if (rookOrQueenFree(b)) 0 else boxedTest(b, side, castling, ask)
    }
    if (bishops == 0L && (pawnHits(b[side or KING], side == WHITE) and b[(side xor WHITE) or PAWN]) != 0L) {
        val after = LongArray(16)
        if (forcedStep(b, side, after)) {
            return simpleTest(after, side xor WHITE, ask)
        }
    }
    return simpleTest(b, side, ask)
}

private fun lockTest(p: Position, ask: Int): Int {
    return if (p.enPassant != NO_SQUARE) 0 else lockBoard(p.bb, p.side, p.castling, ask)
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

// ==== 9. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
private fun canMove(b: LongArray, mover: Int, enPassant: Int): Boolean {
    val other = mover xor WHITE
    val white = mover == WHITE
    var pawns = b[mover or PAWN]
    val king = b[mover or KING]
    val occ = b[WHITE] or b[BLACK]
    val k = java.lang.Long.numberOfTrailingZeros(king)
    val steps = kingFrom[k] and b[mover].inv()
    if (steps != 0L && (steps and attacksOf(b, other, occ and king.inv()).inv()) != 0L) {
        return true
    }
    if (pawns == 0L) {
        return false
    }
    val bishops = b[other or BISHOP] or b[other or QUEEN]
    val rooks = b[other or ROOK] or b[other or QUEEN]
    val checking = (pawnHits(king, white) and b[other or PAWN]) or (knightFrom[k] and b[other or KNIGHT]) or slidersOn(k, occ, bishops, rooks)
    if (several(checking)) {
        return false
    }
    val evade = if (checking == 0L) ALL else squaresBetween(k, java.lang.Long.numberOfTrailingZeros(checking)) or checking
    var pinned = 0L
    var snipers = snipersOn(k, bishops, rooks)
    while (snipers != 0L) {
        val onLine = squaresBetween(k, java.lang.Long.numberOfTrailingZeros(snipers)) and occ
        snipers = snipers and (snipers - 1L)
        if (onLine != 0L && !several(onLine)) {
            pinned = pinned or (onLine and pawns)
        }
    }
    val passant = if (enPassant < 64) bit(enPassant) else 0L
    while (pawns != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(pawns)
        val pawn = bit(from)
        val one = ahead(pawn, white) and occ.inv()
        val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
        val hits = pawnHits(pawn, white)
        val line = if ((pinned and pawn) != 0L) lineThrough(k, from) else ALL
        val capture = hits and passant and line
        pawns = pawns and (pawns - 1L)
        if (((one or two or (hits and b[other])) and line and evade) != 0L) {
            return true
        }
        // an en passant capture answers the check of the pawn it takes too
        if (capture != 0L && (checking == 0L || ((ahead(capture, !white) and checking) or (evade and capture)) != 0L)) {
            return true
        }
    }
    return false
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
private fun leavesAMove(b: LongArray, side: Int, from: Int, to: Int, kind: Int, now: Int, two: Boolean, enPassant: Boolean, quiet: Boolean): Boolean {
    val mater = side xor WHITE
    val after = LongArray(16)
    val t = bit(to)
    val taken = if (enPassant) ahead(t, mater == WHITE) else t and b[mater]
    for (i in 0 until 16) {
        after[i] = b[i]
    }
    after[side or kind] = after[side or kind] xor bit(from)
    after[side] = after[side] xor (bit(from) or t)
    after[mater or PAWN] = after[mater or PAWN] and taken.inv()
    after[mater] = after[mater] and taken.inv()
    after[side or now] = after[side or now] or t
    if (canMove(after, mater, if (two) (from + to) shr 1 else 64)) {
        return true
    }
    return quiet && (attacksOf(after, side, after[WHITE] or after[BLACK]) and after[mater or KING]) != 0L
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
private val PIECE_KINDS = byteArrayOf(
    KNIGHT.toByte(), BISHOP.toByte(), ROOK.toByte(), QUEEN.toByte()
)
private fun everyMoveSticks(b: LongArray, side: Int, castling: Int, enPassant: Int, quiet: Boolean, noneIsRight: Boolean): Boolean {
    val mater = side xor WHITE
    val white = side == WHITE
    val enemyPawns = b[mater or PAWN]
    val enemyKing = b[mater or KING]
    val own = b[side]
    val king = b[side or KING]
    val occ = b[WHITE] or b[BLACK]
    if (b[mater] != (enemyPawns or enemyKing)) {
        return false
    }
    if ((castling and (if (white) 3 else 12)) != 0) {
        return false
    }
    val enemyHits = pawnHits(enemyPawns, !white)
    if (!quiet && (several(ahead(enemyPawns, !white) and occ.inv()) || several(enemyHits and own))) {
        return false
    }
    val checking = pawnHits(king, white) and enemyPawns
    val check = checking != 0L
    val twice = several(checking)
    var any = false
    if (twice && !quiet) {
        return false
    }
    val allowed = if (!check) ALL else if (twice) 0L else checking   // in check: the king's steps, and taking the checking pawn
    val k = java.lang.Long.numberOfTrailingZeros(king)
    var targets = kingFrom[k] and own.inv() and enemyHits.inv() and kingFrom[java.lang.Long.numberOfTrailingZeros(enemyKing)].inv()
    while (targets != 0L) {
        any = true
        if (leavesAMove(b, side, k, java.lang.Long.numberOfTrailingZeros(targets), KING, KING, false, false, quiet)) {
            return false
        }
        targets = targets and (targets - 1L)
    }
    for (i in 0 until 4) {
        val kind = PIECE_KINDS[i].toInt()
        var pieces = b[side or kind]
        while (pieces != 0L) {
            val from = java.lang.Long.numberOfTrailingZeros(pieces)
            pieces = pieces and (pieces - 1L)
            targets = 0L
            if (kind == KNIGHT) {
                targets = knightFrom[from]
            }
            if (kind == BISHOP || kind == QUEEN) {
                targets = targets or bishopFrom(from, occ)
            }
            if (kind == ROOK || kind == QUEEN) {
                targets = targets or rookFrom(from, occ)
            }
            targets = targets and own.inv() and allowed
            while (targets != 0L) {
                any = true
                if (leavesAMove(b, side, from, java.lang.Long.numberOfTrailingZeros(targets), kind, kind, false, false, quiet)) {
                    return false
                }
                targets = targets and (targets - 1L)
            }
        }
    }
    var passant = if (enPassant == NO_SQUARE) 0L else bit(enPassant)
    var pawns = b[side or PAWN]
    if (check && (twice || (ahead(passant, !white) and checking) == 0L)) {
        passant = 0L
    }
    while (pawns != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(pawns)
        val hits = pawnHits(bit(from), white)
        val one = if (check) 0L else ahead(bit(from), white) and occ.inv()
        val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
        pawns = pawns and (pawns - 1L)
        targets = one or two or (hits and b[mater] and allowed) or (hits and passant)
        while (targets != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(targets)
            any = true
            targets = targets and (targets - 1L)
            if (to < 8 || to > 55) {
                for (i in 0 until 4) {
                    if (leavesAMove(b, side, from, to, PAWN, PIECE_KINDS[i].toInt(), false, false, quiet)) {
                        return false
                    }
                }
            } else if (leavesAMove(b, side, from, to, PAWN, PAWN, (two and bit(to)) != 0L, (hits and passant and bit(to)) != 0L, quiet)) {
                return false
            }
        }
    }
    return any || (if (quiet) noneIsRight else !check)
}

// The stuck mater, for the side to move.
private fun stuckMater(p: Position, flagged: Int): Boolean {
    return p.side == flagged && everyMoveSticks(p.bb, flagged, p.castling, p.enPassant, false, true)
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
private fun onlyMove(b: LongArray, side: Int): Int {
    val other = side xor WHITE
    var move = -1
    val white = side == WHITE
    var pawns = b[side or PAWN]
    val king = b[side or KING]
    val occ = b[WHITE] or b[BLACK]
    val k = java.lang.Long.numberOfTrailingZeros(king)
    var steps = kingFrom[k] and b[side].inv()
    if (steps != 0L) {
        steps = steps and attacksOf(b, other, occ and king.inv()).inv()
    }
    if (several(steps)) {
        return -1
    }
    if (steps != 0L) {
        move = k or (java.lang.Long.numberOfTrailingZeros(steps) shl 6)
    }
    val bishops = b[other or BISHOP] or b[other or QUEEN]
    val rooks = b[other or ROOK] or b[other or QUEEN]
    val checking = (pawnHits(king, white) and b[other or PAWN]) or (knightFrom[k] and b[other or KNIGHT]) or slidersOn(k, occ, bishops, rooks)
    if (several(checking)) {
        return move
    }
    val evade = if (checking == 0L) ALL else squaresBetween(k, java.lang.Long.numberOfTrailingZeros(checking)) or checking
    var pinned = 0L
    var snipers = snipersOn(k, bishops, rooks)
    while (snipers != 0L) {
        val onLine = squaresBetween(k, java.lang.Long.numberOfTrailingZeros(snipers)) and occ
        snipers = snipers and (snipers - 1L)
        if (onLine != 0L && !several(onLine)) {
            pinned = pinned or (onLine and pawns)
        }
    }
    while (pawns != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(pawns)
        val pawn = bit(from)
        val one = ahead(pawn, white) and occ.inv()
        val two = ahead(one and (if (white) RANK_3 else RANK_6), white) and occ.inv()
        var targets = (one or two or (pawnHits(pawn, white) and b[other])) and evade
        pawns = pawns and (pawns - 1L)
        if ((pinned and pawn) != 0L) {
            targets = targets and lineThrough(k, from)
        }
        if (targets == 0L) {
            continue
        }
        if (move >= 0 || several(targets) || (targets and (RANK_1 or RANK_8)) != 0L) {
            return -1   // a promotion is four moves
        }
        move = from or (java.lang.Long.numberOfTrailingZeros(targets) shl 6)
    }
    return move
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
private fun stalematedOn(b: LongArray, side: Int, castling: Int, flagged: Int): Boolean {
    val mater = flagged xor WHITE
    if (b[flagged] != (b[flagged or PAWN] or b[flagged or KING])) {
        return false
    }
    if ((b[mater or KNIGHT] or b[mater or ROOK] or b[mater or QUEEN]) != 0L) {
        return false
    }
    if (side == mater) {
        return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false)
    }
    val move = onlyMove(b, flagged)
    if (move < 0) {
        return false
    }
    val from = move and 63
    val to = move shr 6
    val f = bit(from)
    val t = bit(to)
    val after = LongArray(16)
    for (i in 0 until 16) {
        after[i] = b[i]
    }
    after[mater or PAWN] = after[mater or PAWN] and t.inv()
    after[mater or BISHOP] = after[mater or BISHOP] and t.inv()
    after[mater] = after[mater] and t.inv()
    after[flagged or (if ((b[flagged or KING] and f) != 0L) KING else PAWN)] = after[flagged or (if ((b[flagged or KING] and f) != 0L) KING else PAWN)] xor (f or t)
    after[flagged] = after[flagged] xor (f or t)
    val two = (b[flagged or PAWN] and f) != 0L && (to == from + 16 || from == to + 16)
    return everyMoveSticks(after, mater, castling, if (two) (from + to) shr 1 else NO_SQUARE, true, true)
}

private fun stalematedSide(p: Position, flagged: Int): Boolean {
    return p.enPassant == NO_SQUARE && stalematedOn(p.bb, p.side, p.castling, flagged)
}

// Of the sides in ask not yet in proven, those it proves, with proven.
private fun stalematedSides(p: Position, ask: Int, proven0: Int): Int {
    var proven = proven0
    val open_ = ask and proven.inv()
    if ((open_ and ASK_WHITE) != 0 && stalematedSide(p, WHITE)) {
        proven = proven or ASK_WHITE
    }
    if ((open_ and ASK_BLACK) != 0 && stalematedSide(p, BLACK)) {
        proven = proven or ASK_BLACK
    }
    return proven
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
const val MAX_LEFT = 40
const val LEVELS = 21
const val FAR = 63
const val EXACT_MEN = 4
const val MAX_PLACES = 8192

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
const val MATER_KING = 7
const val OTHER_KING = 0

// The region of one pawn structure and one mater.
class Region {
    var started = false
    var wp = 0L   // the pawns
    var bp = 0L
    var mater = 0   // helpers: how many men besides the king the side asked about has
    var helpers = 0
    var kings = 0L   // where the king asked about may stand
    var depth = 0   // the tables go this many moves deep
    var stamp = 0   // what is stamped lower belongs to a region before this one
    var made = IntArray(0)   // [index * 64 + square]: the stamp of the man's rows of tables
    var reach = LongArray(0)   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    var hits = LongArray(0)   // and what it may then attack
    var attack = LongArray(0)   // [index * 64 + square]: what it attacks from there
    var moves = ByteArray(0)   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    var slot = ByteArray(0)   // [k * 64 + square]: the square's number in the net on k
    var flight = ByteArray(0)   // [k * 9 + number]: the other way round
    var net = LongArray(0)   // [k]: the squares of the net on k
    var whole = IntArray(0)   // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
    var frontAt = IntArray(0)
    var fronts = IntArray(0)   // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    var firstFront = 0
    var frontsUsed = 0
    var frontsSize = 0
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    var places = LongArray(0)
    var placeSlots = IntArray(0)   // their hash table: firstPlace + number, or less for a free slot
    var firstPlace = 0
    var placesUsed = 0
    var placesSize = 0
    var gapAt = IntArray(0)   // [placement * 64 + k]: where in gaps the list for a mate on k begins
    var gaps = IntArray(0)   // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    var gapsUsed = 0
    var gapsSize = 0
}

const val PLACE = 5
private fun regionStart(r: Region) {
    r.started = true
    r.mater = -1
    r.stamp = 0
    r.made = IntArray(512)
    r.reach = LongArray(512 * LEVELS)
    r.hits = LongArray(512 * LEVELS)
    r.attack = LongArray(512)
    r.moves = ByteArray(512 * 64)
    r.slot = ByteArray(4096)
    r.flight = ByteArray(64 * 9)
    r.net = LongArray(64)
    r.whole = IntArray(64)
    r.frontAt = IntArray(512 * 64)
    r.frontsUsed = 1
    r.frontsSize = 4096
    r.fronts = IntArray(r.frontsSize)
    r.firstPlace = 1
    r.placesUsed = 0
    r.placesSize = 256
    r.places = LongArray(PLACE * r.placesSize)
    r.placeSlots = IntArray(2 * r.placesSize)
    r.gapAt = IntArray(64 * r.placesSize)
    r.gapsSize = 4096
    r.gaps = IntArray(r.gapsSize)
}

private fun forgetPlaces(r: Region) {
    r.firstPlace += r.placesUsed
    r.placesUsed = 0
    r.gapsUsed = 0
    if (r.firstPlace < 1073741824) {
        return
    }
    r.firstPlace = 1
    for (i in 0 until 2 * r.placesSize) {
        r.placeSlots[i] = 0
    }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
private fun regionOpen(r: Region, wp: Long, bp: Long, mater: Int, helpers: Int, depth: Int) {
    val materHits = if (mater == WHITE) pawnHits(wp, true) else pawnHits(bp, false)
    val own = if (mater == WHITE) bp else wp
    r.wp = wp
    r.bp = bp
    r.mater = mater
    r.helpers = helpers
    r.depth = depth
    r.kings = (wp or bp or materHits).inv()
    r.stamp++
    if (r.frontsUsed > 1000000) {
        for (i in 0 until 512 * 64) {
            r.frontAt[i] = 0
        }
        r.frontsUsed = 1
    }
    r.firstFront = r.frontsUsed
    var rest = r.kings
    while (rest != 0L) {
        val k = java.lang.Long.numberOfTrailingZeros(rest)
        var n = 1
        var flights = kingFrom[k] and own.inv() and materHits.inv()
        rest = rest and (rest - 1L)
        r.net[k] = flights or bit(k)
        r.slot[k * 64 + k] = 0
        r.flight[k * 9] = k.toByte()
        while (flights != 0L) {
            val sq = java.lang.Long.numberOfTrailingZeros(flights)
            flights = flights and (flights - 1L)
            r.slot[k * 64 + sq] = n.toByte()
            r.flight[k * 9 + n] = sq.toByte()
            n++
        }
        r.whole[k] = (1 shl n) - 1
    }
    for (sq in 0 until 64) {   // what each man attacks, the pawns alone on the board
        val rook = rookFrom(sq, wp or bp)
        val bishop = bishopFrom(sq, wp or bp)
        r.attack[OTHER_KING * 64 + sq] = kingFrom[sq]
        r.attack[MATER_KING * 64 + sq] = kingFrom[sq]
        r.attack[KNIGHT * 64 + sq] = knightFrom[sq]
        r.attack[BISHOP * 64 + sq] = bishop
        r.attack[ROOK * 64 + sq] = rook
        r.attack[QUEEN * 64 + sq] = rook or bishop
    }
    forgetPlaces(r)
}

private fun rowsMade(r: Region, row: Int): Boolean {
    return r.made[row] == r.stamp
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
private fun makeRows(r: Region, index: Int, sq: Int) {
    val from = index * 64 + sq
    var open_ = (r.wp or r.bp).inv()
    var seen = bit(sq)
    var hits = r.attack[from]
    r.made[from] = r.stamp
    if (index == MATER_KING || index == OTHER_KING) {   // a king never steps where a pawn attacks
        val white = (index == MATER_KING) == (r.mater == WHITE)
        open_ = open_ and (if (white) pawnHits(r.bp, false) else pawnHits(r.wp, true)).inv()
    }
    for (to in 0 until 64) {
        r.moves[from * 64 + to] = FAR.toByte()
    }
    r.moves[from * 64 + sq] = 0
    r.reach[from * LEVELS] = seen
    r.hits[from * LEVELS] = hits
    for (m in 1..r.depth) {
        var fresh = hits and open_ and seen.inv()
        seen = seen or fresh
        while (fresh != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(fresh)
            fresh = fresh and (fresh - 1L)
            hits = hits or r.attack[index * 64 + to]
            r.moves[from * 64 + to] = m.toByte()
        }
        r.reach[from * LEVELS + m] = seen
        r.hits[from * LEVELS + m] = hits
    }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
private fun makeFront(r: Region, index: Int, sq: Int, k: Int): Int {
    if (r.frontsUsed + 600 > r.frontsSize) {
        r.fronts = r.fronts.copyOf(2 * r.frontsSize)
        r.frontsSize *= 2
    }
    val at = r.frontsUsed
    var end = at + 1
    var all = 0
    val from = (index * 64 + sq) * LEVELS
    // a man never stands on k, and the mater's king neither gives the check nor stands next to k
    val net = if (index == MATER_KING) r.net[k] and bit(k).inv() else r.net[k]
    var before = 0L
    var useful = 0L   // the squares it covers something from
    var rest = net
    while (rest != 0L) {
        useful = useful or r.attack[index * 64 + java.lang.Long.numberOfTrailingZeros(rest)]
        rest = rest and (rest - 1L)
    }
    useful = useful and (if (index == MATER_KING) kingFrom[k].inv() and bit(k).inv() else bit(k).inv())
    for (m in 0..r.depth) {
        var squares = r.reach[from + m] and before.inv() and useful
        before = r.reach[from + m]
        while (squares != 0L) {
            var w = r.attack[index * 64 + java.lang.Long.numberOfTrailingZeros(squares)] and net
            var mask = 0
            squares = squares and (squares - 1L)
            while (w != 0L) {
                mask = mask or (1 shl r.slot[k * 64 + java.lang.Long.numberOfTrailingZeros(w)].toInt())
                w = w and (w - 1L)
            }
            var useless = false
            for (i in at + 1 until end) {
                if ((r.fronts[i] and mask) == mask) {
                    useless = true
                }
            }
            if (useless) {
                continue
            }
            var kept = at + 1   // drop the ways of the same cost that cover less
            for (i in at + 1 until end) {
                val way = r.fronts[i]
                if ((way shr 9) == m && (way and 511 and mask.inv()) == 0) {
                    continue
                }
                r.fronts[kept] = way
                kept++
            }
            r.fronts[kept] = (m shl 9) or mask
            end = kept + 1
            all = all or mask
        }
    }
    r.fronts[at] = all
    r.fronts[end] = -1
    r.frontsUsed = end + 1
    r.frontAt[(index * 64 + sq) * 64 + k] = at
    return at
}

// The searches under a move rule (section 11 has the others): one region at a time.
class Clock {
    val regions = arrayOf(Region(), Region())   // the last region of each mater: 0 Black, 1 White
    var region = regions[0]
    val materIndex = IntArray(16)   // the men on the board now, but the pawns
    val materSquare = IntArray(16)
    var materMen = 0
    val helperIndex = IntArray(16)
    val helperSquare = IntArray(16)
    var helpers = 0
    var king = 0
    val pushes = LongArray(2)   // by colour: where its pawns can step, what they attack, the pawns worth taking
    val pawnsHit = LongArray(2)
    val prey = LongArray(2)
    val pawnTakes = BooleanArray(2)   // can one of its pawns take a pawn; is a man worth taking
    val victim = BooleanArray(16)
    val found = IntArray(256)   // the list being made; no way of this many moves or more can add to it
    var foundCount = 0
    var limit = 0
    val front = IntArray(16)   // the men's fronts, and all that the men from each on can cover
    val beyond = IntArray(17)
}

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
private fun addGap(c: Clock, cost: Int, open_: Int) {
    var n = 0
    for (i in 0 until c.foundCount) {
        if ((c.found[i] shr 9) <= cost && (c.found[i] and 511 and open_.inv()) == 0) {
            return
        }
    }
    for (i in 0 until c.foundCount) {
        val gap = c.found[i]
        if ((gap shr 9) >= cost && (open_ and gap.inv()) == 0) {
            continue
        }
        c.found[n] = gap
        n++
    }
    c.found[n] = (cost shl 9) or open_
    c.foundCount = n + 1
    if (open_ == 0) {
        c.limit = cost
    }
}

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
private fun mayLeave(c: Clock, open_: Int): Boolean {
    return (open_ and 1) == 0 && bitsIn[open_].toInt() <= c.helpers
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
private fun coverNet(c: Clock, whole: Int, j: Int, cost: Int, covered: Int) {
    val fronts = c.region.fronts
    val best = whole and (covered or c.beyond[j]).inv()
    var i = c.front[j] + 1
    if (!mayLeave(c, best)) {
        return
    }
    for (f in 0 until c.foundCount) {
        if ((c.found[f] shr 9) <= cost && (c.found[f] and 511 and best.inv()) == 0) {
            return
        }
    }
    if (j == c.materMen - 1) {
        if (mayLeave(c, whole and covered.inv())) {
            addGap(c, cost, whole and covered.inv())
        }
        while (fronts[i] >= 0 && cost + (fronts[i] shr 9) < c.limit) {
            val open_ = whole and (covered or fronts[i]).inv()
            if (mayLeave(c, open_)) {
                addGap(c, cost + (fronts[i] shr 9), open_)
            }
            i++
        }
        return
    }
    coverNet(c, whole, j + 1, cost, covered)
    while (fronts[i] >= 0 && cost + (fronts[i] shr 9) < c.limit) {
        coverNet(c, whole, j + 1, cost + (fronts[i] shr 9), covered or (fronts[i] and 511))
        i++
    }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
private fun makeGaps(c: Clock, place: Int, k: Int): Boolean {
    val r = c.region
    val whole = r.whole[k]
    c.foundCount = 0
    c.limit = r.depth + 1
    c.beyond[c.materMen] = 0
    for (j in c.materMen - 1 downTo 0) {
        var at = r.frontAt[(c.materIndex[j] * 64 + c.materSquare[j]) * 64 + k]
        if (at < r.firstFront) {
            at = makeFront(r, c.materIndex[j], c.materSquare[j], k)
        }
        c.front[j] = at
        c.beyond[j] = c.beyond[j + 1] or r.fronts[at]
    }
    if (c.materMen <= EXACT_MEN) {
        coverNet(c, whole, 0, 0, 0)
    } else {
        for (m in 0..r.depth) {
            var open_ = whole
            for (j in 0 until c.materMen) {
                var i = c.front[j] + 1
                while (r.fronts[i] >= 0 && (r.fronts[i] shr 9) <= m) {
                    open_ = open_ and r.fronts[i].inv()
                    i++
                }
            }
            if (mayLeave(c, open_)) {
                addGap(c, m, open_)
            }
        }
    }
    if (c.foundCount == 0) {
        return false
    }
    if (r.gapsUsed + 257 > r.gapsSize) {
        r.gaps = r.gaps.copyOf(2 * r.gapsSize)
        r.gapsSize *= 2
    }
    r.gapAt[place * 64 + k] = r.gapsUsed
    for (i in 0 until c.foundCount) {   // the cheapest first
        val gap = c.found[i]
        var j = r.gapsUsed + i
        while (j > r.gapsUsed && r.gaps[j - 1] > gap) {
            r.gaps[j] = r.gaps[j - 1]
            j--
        }
        r.gaps[j] = gap
    }
    r.gapsUsed += c.foundCount
    r.gaps[r.gapsUsed] = -1
    r.gapsUsed++
    return true
}

private fun placeHash(a: Long, b: Long, c: Long): Int {
    return (((a xor ((b shl 21) or (b ushr 43)) xor ((c shl 42) or (c ushr 22))) * -0x61C8864680B583EBL) ushr 33).toInt()
}

// The number of the placement of the mater's men.
private fun findPlace(r: Region, a: Long, b: Long, c: Long): Int {
    var last = 2 * r.placesSize - 1
    var slot = placeHash(a, b, c) and last
    while (r.placeSlots[slot] >= r.firstPlace) {
        val number = r.placeSlots[slot] - r.firstPlace
        val i = PLACE * number
        if (r.places[i] == a && r.places[i + 1] == b && r.places[i + 2] == c) {
            return number
        }
        slot = (slot + 1) and last
    }
    if (r.placesUsed == r.placesSize) {
        if (r.placesSize == MAX_PLACES) {
            forgetPlaces(r)
        } else {
            val size = r.placesSize
            r.placesSize = 2 * size
            r.places = r.places.copyOf(2 * PLACE * size)
            r.gapAt = r.gapAt.copyOf(128 * size)
            r.placeSlots = IntArray(4 * size)
            last = 4 * size - 1
            for (i in 0 until size) {
                val x = r.places[PLACE * i]
                val y = r.places[PLACE * i + 1]
                val z = r.places[PLACE * i + 2]
                slot = placeHash(x, y, z) and last
                while (r.placeSlots[slot] != 0) {
                    slot = (slot + 1) and last
                }
                r.placeSlots[slot] = r.firstPlace + i
            }
        }
        return findPlace(r, a, b, c)
    }
    val place = r.placesUsed
    val at = PLACE * place
    r.places[at] = a
    r.places[at + 1] = b
    r.places[at + 2] = c
    r.places[at + 3] = 0L
    r.places[at + 4] = 0L
    r.placeSlots[slot] = r.firstPlace + place
    r.placesUsed++
    return place
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
private fun helpersStand(c: Clock, k: Int, open_: Int, used: Int, moves: Int): Boolean {
    if (open_ == 0) {
        return true
    }
    val r = c.region
    val number = java.lang.Long.numberOfTrailingZeros(open_.toLong())
    val sq = r.flight[k * 9 + number].toInt()
    for (j in 0 until c.helpers) {
        val need = r.moves[(c.helperIndex[j] * 64 + c.helperSquare[j]) * 64 + sq].toInt()
        if (((used shr j) and 1) == 0 && need <= moves && helpersStand(c, k, open_ and (open_ - 1), used or (1 shl j), moves - need)) {
            return true
        }
    }
    return false
}

// Can the side asked about be mated within `left` plies?
private fun mateInTime(c: Clock, p: Position, left: Int): Boolean {
    val r = c.region
    val materMoves = p.side == r.mater
    val most = if (materMoves) (left + 1) shr 1 else left shr 1   // the moves each side has
    val own = if (materMoves) most - 1 else most
    if (most < 1) {
        return false
    }
    var checks = 0L   // the squares some man may attack by then: any but the king, any
    var covered = 0L
    for (j in 0 until c.materMen) {
        val hits = r.hits[(c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most]
        if (c.materIndex[j] != MATER_KING) {
            checks = checks or hits
        }
        covered = covered or hits
    }
    var squares = r.reach[c.king * LEVELS + own] and r.kings and checks
    if (squares == 0L) {
        return false
    }
    val b = p.bb
    val m = r.mater
    val queens = b[m or QUEEN]
    val rooks = b[m or ROOK]
    val bishops = b[m or BISHOP]
    val knights = b[m or KNIGHT]
    val king = b[m or KING]
    val place = findPlace(r, queens or rooks or king, queens or bishops or king, knights or rooks or bishops or king)
    val at = PLACE * place
    squares = squares and r.places[at + 4].inv()
    while (squares != 0L) {
        val k = java.lang.Long.numberOfTrailingZeros(squares)
        val open_ = r.net[k] and covered.inv()
        squares = squares and (squares - 1L)
        if (open_ != 0L && (c.helpers == 0 || (several(open_) && java.lang.Long.bitCount(open_) > c.helpers))) {
            continue
        }
        if ((r.places[at + 3] and bit(k)) == 0L) {
            r.places[at + 3] = r.places[at + 3] or bit(k)
            if (!makeGaps(c, place, k)) {
                r.places[at + 4] = r.places[at + 4] or bit(k)
            }
        }
        if ((r.places[at + 4] and bit(k)) != 0L) {
            continue
        }
        var i = r.gapAt[place * 64 + k]
        val spare = own - r.moves[c.king * 64 + k].toInt()
        while (r.gaps[i] >= 0 && (r.gaps[i] shr 9) <= most) {
            if (helpersStand(c, k, r.gaps[i] and 511, 0, spare)) {
                return true
            }
            i++
        }
    }
    return false
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
private fun exitInTime(c: Clock, p: Position, left: Int): Boolean {
    val r = c.region
    val us = p.side shr 3
    if (p.enPassant != NO_SQUARE) {
        return true
    }
    if (left >= 2 && ((c.pushes[0] or c.pushes[1]) != 0L || c.pawnTakes[0] || c.pawnTakes[1])) {
        return true
    }
    if ((c.pushes[us] and occupied(p).inv()) != 0L || c.pawnTakes[us]) {
        return true
    }
    for (by_ in 0 until 2) {
        // the moves of the side that takes, and those of the other one before the last of them
        val most = if (by_ == us) (left + 1) shr 1 else left shr 1
        val other = if (by_ == us) most - 1 else most
        if (most < 1) {
            continue
        }
        val mater = (by_ shl 3) == r.mater
        var met = 0L   // where a man worth taking may stand by then
        val menTaken = if (mater) c.helpers else c.materMen
        val menTaking = if (mater) c.materMen else c.helpers
        for (j in 0 until menTaken) {
            val index = if (mater) c.helperIndex[j] else c.materIndex[j]
            val sq = if (mater) c.helperSquare[j] else c.materSquare[j]
            if (index != MATER_KING && c.victim[(if (by_ == 0) WHITE else BLACK) or index]) {
                met = met or r.reach[(index * 64 + sq) * LEVELS + other]
            }
        }
        if ((met and c.pawnsHit[by_]) != 0L) {
            return true
        }
        for (j in 0 until menTaking) {
            val index = if (mater) c.materIndex[j] else c.helperIndex[j]
            val sq = if (mater) c.materSquare[j] else c.helperSquare[j]
            val row = index * 64 + sq
            if ((r.reach[row * LEVELS + most] and met and bit(sq).inv()) != 0L || (r.hits[row * LEVELS + most - 1] and c.prey[by_]) != 0L) {
                return true
            }
        }
        if (!mater) {
            if ((r.reach[c.king * LEVELS + most] and met and bit(c.king).inv()) != 0L || (r.hits[c.king * LEVELS + most - 1] and c.prey[by_]) != 0L) {
                return true
            }
        }
    }
    return false
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
private fun inTime(c: Clock, p: Position, left: Int): Boolean {
    val r = c.region
    var mater = men(p, r.mater) and men(p, r.mater or PAWN).inv()
    var others = men(p, r.mater xor WHITE) and men(p, (r.mater xor WHITE) or PAWN).inv()
    c.materMen = 0
    while (mater != 0L) {
        val sq = java.lang.Long.numberOfTrailingZeros(mater)
        var kind = p.board[sq].toInt() and 7
        mater = mater and (mater - 1L)
        if (kind == KING) {
            kind = MATER_KING
        }
        if (!rowsMade(r, kind * 64 + sq)) {
            makeRows(r, kind, sq)
        }
        c.materIndex[c.materMen] = kind
        c.materSquare[c.materMen] = sq
        c.materMen++
    }
    c.helpers = 0
    while (others != 0L) {
        val sq = java.lang.Long.numberOfTrailingZeros(others)
        var kind = p.board[sq].toInt() and 7
        others = others and (others - 1L)
        if (kind == KING) {
            kind = OTHER_KING
        }
        if (!rowsMade(r, kind * 64 + sq)) {
            makeRows(r, kind, sq)
        }
        if (kind == OTHER_KING) {
            c.king = sq
            continue
        }
        c.helperIndex[c.helpers] = kind
        c.helperSquare[c.helpers] = sq
        c.helpers++
    }
    return exitInTime(c, p, left) || mateInTime(c, p, left)
}

// Does taking this man leave the mater without the material to mate?
private fun deadWithout(p: Position, mater: Int, man: Int): Boolean {
    var q = java.lang.Long.bitCount(men(p, mater or QUEEN))
    var r = java.lang.Long.bitCount(men(p, mater or ROOK))
    var b = java.lang.Long.bitCount(men(p, mater or BISHOP))
    var n = java.lang.Long.bitCount(men(p, mater or KNIGHT))
    var pawns = java.lang.Long.bitCount(men(p, mater or PAWN))
    var others = java.lang.Long.bitCount(men(p, mater xor WHITE)) - 1
    if ((man and WHITE) != mater) {
        others--
    } else if ((man and 7) == PAWN) {
        pawns--
    } else if ((man and 7) == KNIGHT) {
        n--
    } else if ((man and 7) == BISHOP) {
        b--
    } else if ((man and 7) == ROOK) {
        r--
    } else {
        q--
    }
    if (q + r + b + n + pawns == 0) {
        return true
    }
    return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0
}

// Gets the clock ready for a search from p.
private fun clockOpen(c: Clock, p: Position, mater: Int, left: Int) {
    val wp = men(p, WHITE or PAWN)
    val bp = men(p, BLACK or PAWN)
    val pawns = wp or bp
    val other = mater xor WHITE
    val helpers = java.lang.Long.bitCount(men(p, other) and men(p, other or PAWN).inv()) - 1
    val depth = (left + 1) shr 1
    val r = c.regions[mater shr 3]
    if (!r.started) {
        regionStart(r)
    }
    c.region = r
    if (r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth) {
        regionOpen(r, wp, bp, mater, helpers, depth)
    } else if (r.helpers != helpers) {
        r.helpers = helpers
        forgetPlaces(r)
    }
    for (i in 0 until 2) {
        val white = i == 1
        val own = if (white) wp else bp
        val enemies = if (white) bp else wp
        val enemyPawn = if (white) BLACK or PAWN else WHITE or PAWN
        val worth = enemies != 0L && !deadWithout(p, mater, enemyPawn)
        c.pushes[i] = ahead(own, white) and pawns.inv()
        c.pawnsHit[i] = pawnHits(own, white)
        c.prey[i] = if (worth) enemies else 0L
        c.pawnTakes[i] = (c.pawnsHit[i] and c.prey[i]) != 0L
        for (kind in QUEEN..BISHOP) {
            val man = (i shl 3) or kind
            c.victim[man] = men(p, man) != 0L && !deadWithout(p, mater, man)
        }
    }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const val DOMINO_PLIES = 3
const val DOMINO_MOVES = 10
const val DEEP_PLIES = 9
const val DEEP_MOVES = 5000
const val RULE_MOVES = 200000
const val MAX_DEPTH = 48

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
    val drawn = PositionSet()   // the positions where the repetition rule ends the game
    var useDrawn = false   // are there any; does the search running now stop at them
    var heedDrawn = false
    val clock = Clock()
    val rulePosition = Position()   // the search under a move rule
    val ruleSeen = PositionSet()   // positions met, with their clocks; exits proven
    val ruleDead = PositionSet()
    val ruleTargets = LongArray(768)
    val ruleFrom = IntArray(768)
    var ruleFlagged = 0
    var ruleBudget = 0
    var ruleFailure = 0
    var moveRule = 0
    var bounded = false   // no castling rights left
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
    if (s.heedDrawn && setHas(s.drawn, s.code, 0)) {
        return true   // the repetition rule ends the game
    }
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

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
private fun exitIsDead(s: Search): Boolean {
    val p = s.rulePosition
    val flagged = s.ruleFlagged
    writeCode(p, s.code, 0)
    if (setHas(s.ruleDead, s.code, 0)) {
        return true
    }
    var proven = staticTests(p, askBit(flagged), TEST_BOTH) != 0 || stalematedSide(p, flagged)
    if (!proven) {
        copyPosition(s.position, p)
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
        s.ruleBudget -= DOMINO_MOVES - s.budget
        if (!proven && s.failure != MATE) {
            proven = stuckMater(p, flagged)
            if (!proven) {
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
                s.ruleBudget -= DEEP_MOVES - s.budget
            }
        }
    }
    if (!proven) {
        return false
    }
    writeCode(p, s.code, 0)
    setPut(s.ruleDead, s.code, 0, 0)
    return true
}

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
private fun ruleMove(s: Search, ply: Int, move: Int, isExit: Boolean): Boolean {
    val p = s.rulePosition
    val choices = if (((move shr 12) and FLAG_PROMOTION) != 0) 4 else 1
    for (i in 0 until choices) {
        if (s.ruleBudget <= 0) {
            s.ruleFailure = BUDGET
            return true
        }
        s.ruleBudget--
        val undo = make(p, move, PROMOTIONS[i].toInt())
        var hit = false
        if (p.side == s.ruleFlagged && inCheck(p) && standing(p) == MATED) {
            s.ruleFailure = MATE
            hit = true
        } else if (!isExit) {
            hit = ruleHits(s, ply + 1)
        } else if (!exitIsDead(s)) {
            s.ruleFailure = HORIZON
            hit = true
        }
        unmake(p, undo)
        if (hit) {
            return true
        }
    }
    return false
}

// The search under a move rule: depth first through the region, the exits of each position first, cut where the
// rule or repetition ends the game and where the clock's bound says that nothing can come in time.
private fun ruleHits(s: Search, ply: Int): Boolean {
    val p = s.rulePosition
    writeCode(p, s.code, 0)
    if (s.useDrawn && setHas(s.drawn, s.code, 0)) {
        return false
    }
    val met = setPut(s.ruleSeen, s.code, 0, p.halfmove)
    if (met >= 0) {   // met before: again only with a lower clock
        if (met <= p.halfmove) {
            return false
        }
        setTag(s.ruleSeen, s.code, 0, p.halfmove)
    }
    val left = s.moveRule - p.halfmove
    if (left <= 0) {
        return false
    }
    if (s.bounded && !inTime(s.clock, p, left)) {
        return false
    }
    val c = Context()
    look(p, c)
    var n = 16 * ply
    var own = men(p, p.side) and stuckPawns(p).inv()
    val enemies = men(p, p.side xor WHITE)
    while (own != 0L) {
        val from = java.lang.Long.numberOfTrailingZeros(own)
        own = own and (own - 1L)
        s.ruleFrom[n] = from
        s.ruleTargets[n] = targetsOf(p, from, c)
        n++
    }
    for (i in 16 * ply until n) {
        val from = s.ruleFrom[i]
        val kind = p.board[from].toInt() and 7
        var targets = if (kind == PAWN) s.ruleTargets[i] else s.ruleTargets[i] and enemies
        while (targets != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(targets)
            targets = targets and (targets - 1L)
            if (ruleMove(s, ply, from or (to shl 6) or (flagsOf(p, kind, from, to) shl 12), true)) {
                return true
            }
        }
    }
    for (i in 16 * ply until n) {
        val from = s.ruleFrom[i]
        val kind = p.board[from].toInt() and 7
        var targets = if (kind == PAWN) 0L else s.ruleTargets[i] and enemies.inv()
        while (targets != 0L) {
            val to = java.lang.Long.numberOfTrailingZeros(targets)
            targets = targets and (targets - 1L)
            if (ruleMove(s, ply, from or (to shl 6) or (flagsOf(p, kind, from, to) shl 12), false)) {
                return true
            }
        }
    }
    return false
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
private fun runRules(s: Search, p: Position, flagged: Int, moveRule: Int, first: Int): Boolean {
    var proven = false
    if (moveRule > 0 && p.halfmove + MAX_LEFT >= moveRule) {
        val stands = standing(p)
        copyPosition(s.rulePosition, p)
        setClear(s.ruleSeen)
        setClear(s.ruleDead)
        s.ruleFlagged = flagged
        s.ruleBudget = RULE_MOVES
        s.ruleFailure = NOTHING
        s.moveRule = moveRule
        s.bounded = p.castling == 0
        if (stands != PLAYING) {
            proven = p.side != flagged || stands == STALEMATED
            if (!proven) {
                s.ruleFailure = MATE
            }
        } else {
            clockOpen(s.clock, p, flagged xor WHITE, moveRule - p.halfmove)
            proven = !ruleHits(s, 0)
        }
        s.moves += RULE_MOVES - (if (s.ruleBudget > 0) s.ruleBudget else 0)
        s.failure = s.ruleFailure
    } else if (s.useDrawn) {
        val budget = if (first == MATE) DOMINO_MOVES else DEEP_MOVES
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
fun cannotBeMated(s: Search, p: Position, white: Boolean, moveRule: Int): Proof {
    val flagged = if (white) WHITE else BLACK
    s.moves = 0
    if (materialTest(p, flagged)) {
        return answer(s, true, MATERIAL)
    }
    if (lockTest(p, askBit(flagged)) != 0) {
        return answer(s, true, LOCK)
    }
    if (stalematedSide(p, flagged)) {
        return answer(s, true, LOCK)
    }
    copyPosition(s.position, p)
    var proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if (proven) {
        return answer(s, true, DOMINO)
    }
    val first = s.failure
    if (first != MATE) {
        if (stuckMater(p, flagged)) {
            return answer(s, true, STUCK)
        }
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
        s.moves += DEEP_MOVES - s.budget
        if (proven) {
            return answer(s, true, DEEP)
        }
    }
    s.useDrawn = false
    proven = runRules(s, p, flagged, moveRule, first)
    if (proven) {
        return answer(s, true, RULES)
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

// The positions before this one that need to come only once more for the game to end.
private fun findDrawn(g: Game, repetition: Int) {
    val s = g.search
    val n = g.length - 1
    s.useDrawn = false
    if (n < 4 * (repetition - 2) + 1) {
        return   // a position comes back at the earliest 4 plies later
    }
    setClear(s.drawn)
    for (i in 0 until n) {
        var times = 0
        for (j in i until n step 2) {
            if (sameCode(g.history, WORDS * i, WORDS * j)) {
                times++
            }
        }
        if (times >= repetition - 1 && setPut(s.drawn, g.history, WORDS * i, 0) < 0) {
            s.useDrawn = true
        }
    }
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
    proven = stalematedSides(p, ask, proven)
    if ((ask and proven.inv()) != 0) {
        val open_ = ask and proven.inv()
        proven = proven or runBoth(s, p, open_, DOMINO_PLIES, DOMINO_MOVES)
        val first = IntArray(2)
        var deep = 0
        val me = askBit(p.side)
        for (i in 0 until 2) {
            first[i] = s.failures[i]
            if ((open_ and proven.inv() and (1 shl i)) != 0 && first[i] != MATE) {
                deep = deep or (1 shl i)
            }
        }
        if ((deep and me) != 0 && stuckMater(p, p.side)) {
            proven = proven or me
            deep = deep and me.inv()
        }
        if (deep != 0) {
            proven = proven or runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES)
        }
        if ((ask and proven.inv()) != 0) {
            findDrawn(g, if (g.threefold) 3 else 5)
            for (i in 0 until 2) {
                if ((ask and proven.inv() and (1 shl i)) != 0 && runRules(s, p, if (i == 0) WHITE else BLACK, if (g.fiftyMoves) 100 else 150, first[i])) {
                    proven = proven or (1 shl i)
                }
            }
        }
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
    setStart(s.drawn)
    setStart(s.ruleSeen)
    setStart(s.ruleDead)
    return s
}

/** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    fiftyMoves and at threefold repetition with threefold; and at a dead position. */
fun newGame(p: Position, fiftyMoves: Boolean = false, threefold: Boolean = false): Game {
    val g = Game()
    gameOpen(g, p, fiftyMoves, threefold)
    return g
}
