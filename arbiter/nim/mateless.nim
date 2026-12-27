# Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
# Bitboards, magic bitboards, moves made and taken back in place. A uint64 is a set of squares, bit 0 = a1.
import std/bitops

{.push checks: off.}

# ==== 1. Pieces, colours, squares ====

# A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const BLACK* = 0
const WHITE* = 8
const PAWN* = 1
const KING* = 2
const QUEEN* = 3
const KNIGHT* = 4
const ROOK* = 5
const BISHOP* = 6
const NO_SQUARE* = -1
const MAX_MOVES* = 256

# A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
const FLAG_CASTLE* = 1
const FLAG_EN_PASSANT* = 2
const FLAG_DOUBLE* = 4
const FLAG_PROMOTION* = 8
const PROMOTIONS: array[4, uint8] = [
  QUEEN.uint8, ROOK.uint8, BISHOP.uint8, KNIGHT.uint8
]

# ==== 2. Bitboards ====

const ALL = 0xFFFFFFFFFFFFFFFF'u64
const FILE_A = 0x0101010101010101'u64
const FILE_H = 0x8080808080808080'u64
const FILE_AB = 0x0303030303030303'u64
const FILE_GH = 0xC0C0C0C0C0C0C0C0'u64
const RANK_1 = 0xFF'u64
const RANK_3 = 0x0000000000FF0000'u64
const RANK_6 = 0x0000FF0000000000'u64
const RANK_8 = 0xFF00000000000000'u64
const DARK_SQUARES = 0xAA55AA55AA55AA55'u64   # a1 is dark
proc bit(sq: int): uint64 {.inline.} =
  return uint64(1) shl sq

proc several(w: uint64): bool {.inline.} =
  return (w and (w - 1'u64)) != 0'u64

# The two squares beside every square of the set.
proc sideways(w: uint64): uint64 {.inline.} =
  return ((w shl 1) and (not FILE_A)) or ((w shr 1) and (not FILE_H))

proc sideways2(w: uint64): uint64 {.inline.} =
  return ((w shl 2) and (not FILE_AB)) or ((w shr 2) and (not FILE_GH))

proc north(w: uint64): uint64 {.inline.} =
  return w shl 8

proc south(w: uint64): uint64 {.inline.} =
  return w shr 8

# Every square of the set and its eight neighbours.
proc zone(w: uint64): uint64 {.inline.} =
  let v = w or (w shl 8) or (w shr 8)
  return v or sideways(v)

# The four diagonal neighbours of every square of the set.
proc diagonal(w: uint64): uint64 {.inline.} =
  return sideways((w shl 8) or (w shr 8))

# What pawns attack: White's north, Black's south.
proc pawnHits(p: uint64, white: bool): uint64 {.inline.} =
  return (if white: sideways(p shl 8) else: sideways(p shr 8))

# One step the way a side's pawns go.
proc ahead(p: uint64, white: bool): uint64 {.inline.} =
  return (if white: p shl 8 else: p shr 8)

# The tables, filled once by buildTables.
var knightFrom: array[64, uint64]
var kingFrom: array[64, uint64]
var whitePawnFrom: array[64, uint64]
var blackPawnFrom: array[64, uint64]
var between: array[4096, uint64]   # [a << 6 | b]: the squares strictly between a and b on one line
var lineOf: array[4096, uint64]   # the whole line through a and b
var rookMask: array[64, uint64]
var bishopMask: array[64, uint64]
var rookShift: array[64, int]
var bishopShift: array[64, int]
var rookAt: array[64, int]
var bishopAt: array[64, int]
var sliderFrom: array[107648, uint64]   # the magic bitboards' attack sets, rooks and bishops
var rookOpen: array[64, uint64]   # on an empty board
var bishopOpen: array[64, uint64]
var tablesBuilt = false

# Magic numbers, found once by random search; building the tables checks every one of them.
const ROOK_MAGIC: array[64, uint64] = [
  0x1080004008801020'u64, 0x0840092002C03000'u64, 0x1900200010400900'u64, 0x0880100008000480'u64,
  0x4200100420080200'u64, 0x8100020100080400'u64, 0x0200040110886200'u64, 0x0200008040220411'u64,
  0x0404800084400220'u64, 0x0000401000402000'u64, 0x0086001081220440'u64, 0x0408800800100280'u64,
  0x000A001201040820'u64, 0x8848800200840080'u64, 0x4001000100040200'u64, 0x0442000102105084'u64,
  0x9080010020804100'u64, 0x0040404000201009'u64, 0x0000808010002009'u64, 0x2200090021D00100'u64,
  0x0008008008040080'u64, 0x0004004002010040'u64, 0x0011040008015042'u64, 0x00000A0001768104'u64,
  0x0000800080204009'u64, 0x2010004140002001'u64, 0x9800200280100080'u64, 0x1000100080080080'u64,
  0x0442000A00049020'u64, 0x2100040080020080'u64, 0x0800120400900148'u64, 0x0010040A00128541'u64,
  0x2800804000800030'u64, 0x1010002000400041'u64, 0x4000200011004100'u64, 0x0610008410800800'u64,
  0x0400802402800800'u64, 0xC100020080800400'u64, 0x0002000802000401'u64, 0x0182085882000401'u64,
  0x0220204000808000'u64, 0x2860100040024022'u64, 0x0001002004110040'u64, 0x99101042000A0020'u64,
  0x0004080004008080'u64, 0x0010040002008080'u64, 0x2012004881020004'u64, 0x8300842444820011'u64,
  0x0088403882010200'u64, 0x0820400080210100'u64, 0x0110910040A00300'u64, 0x0801100280080480'u64,
  0x0242009008200600'u64, 0x1002000489500200'u64, 0x0040800200010080'u64, 0x0091800041000080'u64,
  0x0000209300488001'u64, 0x04C1002414824001'u64, 0x020020000B001041'u64, 0x7000100004200901'u64,
  0x8002002004100802'u64, 0x30010002084C0007'u64, 0x0888221800813004'u64, 0x4000002840840112'u64
]
const BISHOP_MAGIC: array[64, uint64] = [
  0xA010041108003100'u64, 0x006082020A002900'u64, 0x6810010619200000'u64, 0x08281A0520000408'u64,
  0x0001104001000400'u64, 0x0018901008048400'u64, 0x00040A0210245280'u64, 0x000200210808A402'u64,
  0x9140048410821200'u64, 0x0800091010820041'u64, 0x20504804832202C0'u64, 0x0100091401081000'u64,
  0x8021011140000012'u64, 0x0810020804450400'u64, 0x208B0542109008A2'u64, 0x0080084A08040204'u64,
  0x0040E2A80811244C'u64, 0x2505022008008108'u64, 0x0430220100420040'u64, 0x010A040420220040'u64,
  0x1105000290400000'u64, 0x0093001200822120'u64, 0x4000A62048043004'u64, 0x280120048A015004'u64,
  0x006090002A020814'u64, 0x44042000240800D0'u64, 0x01102800040A4400'u64, 0x1004080080220040'u64,
  0x0001001011004024'u64, 0x0010044000805040'u64, 0x0914041200820100'u64, 0x0004821012821480'u64,
  0x0024040500C05021'u64, 0x0088611002080200'u64, 0x0116080A00040020'u64, 0x4000020080080080'u64,
  0x2450450140840040'u64, 0x0000880201484100'u64, 0x0222020404020092'u64, 0x8081110600002E00'u64,
  0x2842101105000801'u64, 0x1100809008001025'u64, 0x00020202221C0400'u64, 0x0422014022009020'u64,
  0x0210046102100C00'u64, 0xC004008082029102'u64, 0x00AA461801101200'u64, 0x0404080080201108'u64,
  0x020542108C205002'u64, 0x0410544804100100'u64, 0x0040910841100000'u64, 0x0400200042021100'u64,
  0x00004204850400C0'u64, 0x0200100410A42102'u64, 0x1040020801210102'u64, 0x0805040410420000'u64,
  0x2884804130100200'u64, 0x800C262201242000'u64, 0x1058000194108800'u64, 0x0014221054420204'u64,
  0x0104000012A02200'u64, 0x0200881003300100'u64, 0x0140400202840100'u64, 0x0402020801010201'u64
]
proc rookFrom(sq: int, occ: uint64): uint64 {.inline.} =
  return sliderFrom[rookAt[sq] + int(((occ and rookMask[sq]) * ROOK_MAGIC[sq]) shr rookShift[sq])]

proc bishopFrom(sq: int, occ: uint64): uint64 {.inline.} =
  return sliderFrom[bishopAt[sq] + int(((occ and bishopMask[sq]) * BISHOP_MAGIC[sq]) shr bishopShift[sq])]

proc onBoard(file: int, rank: int): bool =
  return file >= 0 and file < 8 and rank >= 0 and rank < 8

# The squares from sq on in one direction, up to and with the first one of occ.
proc ray(sq: int, df: int, dr: int, occ: uint64): uint64 =
  var w = 0'u64
  var f = (sq and 7) + df
  var r = (sq shr 3) + dr
  while onBoard(f, r):
    let b = bit(8 * r + f)
    w = w or b
    if (occ and b) != 0'u64:
      break
    f += df
    r += dr
  return w

proc rookRays(sq: int, occ: uint64): uint64 =
  return ray(sq, 1, 0, occ) or ray(sq, -1, 0, occ) or ray(sq, 0, 1, occ) or ray(sq, 0, -1, occ)

proc bishopRays(sq: int, occ: uint64): uint64 =
  return ray(sq, 1, 1, occ) or ray(sq, 1, -1, occ) or ray(sq, -1, 1, occ) or ray(sq, -1, -1, occ)

# The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
proc fillMagic(sq: int, rook: bool, at: int): int =
  let fileEnds = RANK_1 or RANK_8
  let rankEnds = FILE_A or FILE_H
  let edges = (fileEnds and (not (RANK_1 shl (sq and 56)))) or (rankEnds and (not (FILE_A shl (sq and 7))))
  let mask = (if rook: rookRays(sq, 0'u64) else: bishopRays(sq, 0'u64)) and (not edges)
  let magic = (if rook: ROOK_MAGIC[sq] else: BISHOP_MAGIC[sq])
  var occ = 0'u64
  let bits = countSetBits(mask)
  let size = 1 shl bits
  for i in 0 ..< size:
    let set = (if rook: rookRays(sq, occ) else: bishopRays(sq, occ))
    let slot = at + int((occ * magic) shr (64 - bits))
    if sliderFrom[slot] != 0'u64 and sliderFrom[slot] != set:
      raise newException(Defect, "a magic number is wrong")
    sliderFrom[slot] = set
    occ = (occ - mask) and mask
  if rook:
    rookMask[sq] = mask
    rookShift[sq] = 64 - bits
    rookAt[sq] = at
  else:
    bishopMask[sq] = mask
    bishopShift[sq] = 64 - bits
    bishopAt[sq] = at
  return at + size

proc buildTables() =
  if tablesBuilt:
    return
  var at = 0
  for sq in 0 ..< 64:
    let b = bit(sq)
    let one = sideways(b)
    let two = sideways2(b)
    knightFrom[sq] = (one shl 16) or (one shr 16) or (two shl 8) or (two shr 8)
    kingFrom[sq] = zone(b) and (not b)
    whitePawnFrom[sq] = sideways(b shl 8)
    blackPawnFrom[sq] = sideways(b shr 8)
  for sq2 in 0 ..< 64:
    at = fillMagic(sq2, true, at)
  for sq3 in 0 ..< 64:
    at = fillMagic(sq3, false, at)
  for sq4 in 0 ..< 64:
    rookOpen[sq4] = rookFrom(sq4, 0'u64)
    bishopOpen[sq4] = bishopFrom(sq4, 0'u64)
  for a in 0 ..< 64:
    for b2 in 0 ..< 64:
      let ab = bit(a) or bit(b2)
      if (rookOpen[a] and bit(b2)) != 0'u64:
        between[(a shl 6) or b2] = rookFrom(a, ab) and rookFrom(b2, ab)
        lineOf[(a shl 6) or b2] = (rookOpen[a] and rookOpen[b2]) or ab
      if (bishopOpen[a] and bit(b2)) != 0'u64:
        between[(a shl 6) or b2] = bishopFrom(a, ab) and bishopFrom(b2, ab)
        lineOf[(a shl 6) or b2] = (bishopOpen[a] and bishopOpen[b2]) or ab
  tablesBuilt = true

# ==== 3. The position ====

type Position* = ref object
  bb*: array[16, uint64]   # the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
  side*: int   # the side to move
  enPassant*: int   # the en passant square, only while a legal capture onto it exists
  halfmove*: int   # plies since the last capture or pawn move
  castling*: int   # rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
  board*: array[64, uint8]   # the man on each square
  rightsAt*: array[64, uint8]   # the rights lost when a man leaves or lands on a square
  castlingRook*: array[4, uint8]   # the square of each right's rook

proc men(p: Position, man: int): uint64 {.inline.} =
  return p.bb[man]

proc occupied(p: Position): uint64 {.inline.} =
  return p.bb[WHITE] or p.bb[BLACK]

proc kingSquare(p: Position, colour: int): int {.inline.} =
  return countTrailingZeroBits(p.bb[colour or KING])

proc copyPosition(to: Position, source: Position) =
  to.side = source.side
  to.enPassant = source.enPassant
  to.halfmove = source.halfmove
  to.castling = source.castling
  for i in 0 ..< 16:
    to.bb[i] = source.bb[i]
  for i2 in 0 ..< 64:
    to.board[i2] = source.board[i2]
  for i3 in 0 ..< 64:
    to.rightsAt[i3] = source.rightsAt[i3]
  for i4 in 0 ..< 4:
    to.castlingRook[i4] = source.castlingRook[i4]

# ==== 4. Attacks ====

# Does colour `by` attack sq, with the board occupied as occ?
proc attackedBy(p: Position, sq: int, by: int, occ: uint64): bool =
  let pawn = (if by == WHITE: blackPawnFrom[sq] else: whitePawnFrom[sq])
  if (pawn and men(p, by or PAWN)) != 0'u64:
    return true
  if (knightFrom[sq] and men(p, by or KNIGHT)) != 0'u64:
    return true
  if (kingFrom[sq] and men(p, by or KING)) != 0'u64:
    return true
  let queens = men(p, by or QUEEN)
  let rooks = men(p, by or ROOK) or queens
  let bishops = men(p, by or BISHOP) or queens
  if (rookOpen[sq] and rooks) != 0'u64 and (rookFrom(sq, occ) and rooks) != 0'u64:
    return true
  return (bishopOpen[sq] and bishops) != 0'u64 and (bishopFrom(sq, occ) and bishops) != 0'u64

# Is the side to move in check?
proc inCheck(p: Position): bool =
  return attackedBy(p, kingSquare(p, p.side), p.side xor WHITE, occupied(p))

# Every square colour `by` attacks, or defends, with the board occupied as occ.
proc attacksOf(bb: openArray[uint64], by: int, occ: uint64): uint64 =
  var a = pawnHits(bb[by or PAWN], by == WHITE) or kingFrom[countTrailingZeroBits(bb[by or KING])]
  let n = bb[by or KNIGHT]
  if n != 0'u64:
    let one = sideways(n)
    let two = sideways2(n)
    a = a or (one shl 16) or (one shr 16) or (two shl 8) or (two shr 8)
  var r = bb[by or ROOK] or bb[by or QUEEN]
  while r != 0'u64:
    a = a or rookFrom(countTrailingZeroBits(r), occ)
    r = r and (r - 1'u64)
  var b = bb[by or BISHOP] or bb[by or QUEEN]
  while b != 0'u64:
    a = a or bishopFrom(countTrailingZeroBits(b), occ)
    b = b and (b - 1'u64)
  return a

# Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
proc enPassantLegal(p: Position, source: int, to: int): bool =
  let us = p.side
  let them = us xor WHITE
  let king = kingSquare(p, us)
  let captured = bit(to xor 8)
  let occ = (occupied(p) and (not bit(source)) and (not captured)) or bit(to)
  let pawn = (if us == WHITE: whitePawnFrom[king] else: blackPawnFrom[king])
  if (pawn and men(p, them or PAWN) and (not captured)) != 0'u64:
    return false
  if (knightFrom[king] and men(p, them or KNIGHT)) != 0'u64:
    return false
  let queens = men(p, them or QUEEN)
  if (rookFrom(king, occ) and (men(p, them or ROOK) or queens)) != 0'u64:
    return false
  return (bishopFrom(king, occ) and (men(p, them or BISHOP) or queens)) == 0'u64

# Can a pawn of the side to move legally capture onto sq en passant?
proc canCaptureEnPassant(p: Position, sq: int): bool =
  var w = (if p.side == WHITE: blackPawnFrom[sq] else: whitePawnFrom[sq]) and men(p, p.side or PAWN)
  while w != 0'u64:
    if enPassantLegal(p, countTrailingZeroBits(w), sq):
      return true
    w = w and (w - 1'u64)
  return false

# ==== 5. Legal moves ====

# What the moves of a position have in common: the king to move, how many men check it (2: two or
# more), the squares that answer a check (all of them when there is none), and the pinned men.
type Context* = object
  king*: int
  checks*: int
  evade*: uint64
  pinned*: uint64

proc look(p: Position, c: var Context) {.inline.} =
  let us = p.side
  let them = us xor WHITE
  let king = kingSquare(p, us)
  let occ = occupied(p)
  let queens = men(p, them or QUEEN)
  let rooks = men(p, them or ROOK) or queens
  let bishops = men(p, them or BISHOP) or queens
  let pawn = (if us == WHITE: whitePawnFrom[king] else: blackPawnFrom[king])
  var check = (knightFrom[king] and men(p, them or KNIGHT)) or (pawn and men(p, them or PAWN))
  var pinned = 0'u64
  var snipers = (rookOpen[king] and rooks) or (bishopOpen[king] and bishops)
  while snipers != 0'u64:   # sliders on a line with the king: a check, or a pin when one man stands between
    let s = countTrailingZeroBits(snipers)
    let onLine = between[(king shl 6) or s] and occ
    snipers = snipers and (snipers - 1'u64)
    if onLine == 0'u64:
      check = check or bit(s)
    elif not several(onLine):
      pinned = pinned or (onLine and men(p, us))
  c.king = king
  c.pinned = pinned
  c.checks = (if check == 0'u64: 0 elif several(check): 2 else: 1)
  c.evade = (if check == 0'u64: ALL elif several(check): 0'u64 else: between[(king shl 6) or countTrailingZeroBits(check)] or check)

# Is the way free for the king on `king` to castle with its rook on `rook`?
proc castlingOpen(occ: uint64, king: int, rook: int): bool =
  let rank = king and 56
  let kingTo = rank or (if rook > king: 6 else: 2)
  let rookTo = rank or (if rook > king: 5 else: 3)
  let way = between[(king shl 6) or kingTo] or between[(rook shl 6) or rookTo] or bit(kingTo) or bit(rookTo)
  return (way and occ and (not bit(king)) and (not bit(rook))) == 0'u64

# And safe? attacks: what the other side attacks, the king off the board; it gives no check.
proc castlingSafe(p: Position, king: int, rook: int, attacks: uint64): bool =
  let them = p.side xor WHITE
  let rank = king and 56
  let kingTo = rank or (if rook > king: 6 else: 2)
  let rookTo = rank or (if rook > king: 5 else: 3)
  if ((between[(king shl 6) or kingTo] or bit(kingTo)) and attacks) != 0'u64:
    return false
  # the rook may have stood in a rook's way
  let after = (occupied(p) and (not bit(king)) and (not bit(rook))) or bit(kingTo) or bit(rookTo)
  return (rookFrom(kingTo, after) and (men(p, them or ROOK) or men(p, them or QUEEN))) == 0'u64

# The legal targets of the king of the side to move: its steps and its castlings.
proc kingTargets(p: Position, c: Context): uint64 =
  let us = p.side
  let king = c.king
  let occ = occupied(p)
  var targets = kingFrom[king] and (not men(p, us))
  var castles = 0'u64
  if p.castling != 0 and c.checks == 0:
    let first = (if us == WHITE: 0 else: 2)
    for i in first ..< first + 2:
      if ((p.castling shr i) and 1) != 0 and castlingOpen(occ, king, p.castlingRook[i].int):
        castles = castles or bit(p.castlingRook[i].int)
  if (targets or castles) == 0'u64:
    return 0'u64
  let attacks = attacksOf(p.bb, us xor WHITE, occ and (not bit(king)))
  targets = targets and (not attacks)
  while castles != 0'u64:
    let rook = countTrailingZeroBits(castles)
    castles = castles and (castles - 1'u64)
    if castlingSafe(p, king, rook, attacks):
      targets = targets or bit(rook)
  return targets

# The legal targets of the man on from, a man of the side to move.
proc targetsOf(p: Position, source: int, c: Context): uint64 {.inline.} =
  let kind = p.board[source].int and 7
  let us = p.side
  if kind == KING:
    return kingTargets(p, c)
  var allowed = c.evade
  if (c.pinned and bit(source)) != 0'u64:
    allowed = allowed and lineOf[(c.king shl 6) or source]
  if kind == PAWN:
    let white = us == WHITE
    let empty = not occupied(p)
    let one = ahead(bit(source), white) and empty
    let two = ahead(one and (if white: RANK_3 else: RANK_6), white) and empty
    let hits = (if white: whitePawnFrom[source] else: blackPawnFrom[source])
    var targets = (one or two or (hits and men(p, us xor WHITE))) and allowed
    if p.enPassant != NO_SQUARE and (hits and bit(p.enPassant)) != 0'u64 and enPassantLegal(p, source, p.enPassant):
      targets = targets or bit(p.enPassant)
    return targets
  allowed = allowed and (not men(p, us))
  if kind == KNIGHT:
    return knightFrom[source] and allowed
  if kind == BISHOP:
    return bishopFrom(source, occupied(p)) and allowed
  if kind == ROOK:
    return rookFrom(source, occupied(p)) and allowed
  return (rookFrom(source, occupied(p)) or bishopFrom(source, occupied(p))) and allowed

# The flags of the move from -> to of a man of this kind.
proc flagsOf(p: Position, kind: int, source: int, to: int): int {.inline.} =
  if kind == PAWN:
    if to == p.enPassant:
      return FLAG_EN_PASSANT
    if to == source + 16 or source == to + 16:
      return FLAG_DOUBLE
    return (if to < 8 or to > 55: FLAG_PROMOTION else: 0)
  if kind == KING and (men(p, p.side) and bit(to)) != 0'u64:
    return FLAG_CASTLE
  return 0

# The pawns of the side to move that no move is left to, pins and checks aside.
proc stuckPawns(p: Position): uint64 {.inline.} =
  if p.enPassant != NO_SQUARE:
    return 0'u64
  let empty = not occupied(p)
  let enemies = men(p, p.side xor WHITE)
  let free = (if p.side == WHITE: (empty shr 8) or sideways(enemies shr 8) else: (empty shl 8) or sideways(enemies shl 8))
  return men(p, p.side or PAWN) and (not free)

# Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
# promotion once), and returns how many they are.
proc writeMoves(p: Position, into: var openArray[int], at: int): int =
  var c: Context
  look(p, c)
  var n = at
  var own = men(p, p.side) and (not stuckPawns(p))
  while own != 0'u64:
    let source = countTrailingZeroBits(own)
    let kind = p.board[source].int and 7
    var targets = targetsOf(p, source, c)
    own = own and (own - 1'u64)
    while targets != 0'u64:
      let to = countTrailingZeroBits(targets)
      targets = targets and (targets - 1'u64)
      into[n] = source or (to shl 6) or (flagsOf(p, kind, source, to) shl 12)
      inc n
  return n - at

# The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
proc legalMoves*(p: Position, into: var openArray[int]): int =
  return writeMoves(p, into, 0)

# How many legal moves there are, each promotion counted.
proc countMoves(p: Position): int =
  var c: Context
  look(p, c)
  var n = 0
  var own = men(p, p.side)
  let pawns = men(p, p.side or PAWN) and (not c.pinned)
  if p.enPassant == NO_SQUARE:   # the pawns that are not pinned, all at once
    let white = p.side == WHITE
    let empty = not occupied(p)
    let enemies = men(p, p.side xor WHITE)
    let last = (if white: RANK_8 else: RANK_1)
    var one = ahead(pawns, white) and empty
    let two = ahead(one and (if white: RANK_3 else: RANK_6), white) and empty and c.evade
    let up = ahead(pawns, white)
    let left = (up shr 1) and (not FILE_H) and enemies and c.evade
    let right = (up shl 1) and (not FILE_A) and enemies and c.evade
    one = one and c.evade
    n = countSetBits(one) + countSetBits(two) + countSetBits(left) + countSetBits(right)
    if ((one or left or right) and last) != 0'u64:
      n += 3 * (countSetBits(one and last) + countSetBits(left and last) + countSetBits(right and last))
    own = own and (not pawns)
  while own != 0'u64:
    let source = countTrailingZeroBits(own)
    let targets = targetsOf(p, source, c)
    own = own and (own - 1'u64)
    n += countSetBits(targets)
    if (p.board[source].int and 7) == PAWN:
      n += 3 * countSetBits(targets and (RANK_1 or RANK_8))
  return n

# How the side to move stands: PLAYING while it has a legal move.
const PLAYING* = 0
const STALEMATED* = 1
const MATED* = 2
proc standing(p: Position): int =
  var c: Context
  look(p, c)
  let us = p.side
  let own = men(p, us)
  let occ = occupied(p)
  if c.checks == 0:   # out of check, any move of a man that is not pinned will do: no attack map needed
    let free = not c.pinned
    let pawns = men(p, us or PAWN) and free
    if (ahead(pawns, us == WHITE) and (not occ)) != 0'u64:
      return PLAYING
    var w = men(p, us or KNIGHT) and free
    while w != 0'u64:
      if (knightFrom[countTrailingZeroBits(w)] and (not own)) != 0'u64:
        return PLAYING
      w = w and (w - 1'u64)
    w = (men(p, us or BISHOP) or men(p, us or QUEEN)) and free
    while w != 0'u64:
      if (bishopFrom(countTrailingZeroBits(w), occ) and (not own)) != 0'u64:
        return PLAYING
      w = w and (w - 1'u64)
    w = (men(p, us or ROOK) or men(p, us or QUEEN)) and free
    while w != 0'u64:
      if (rookFrom(countTrailingZeroBits(w), occ) and (not own)) != 0'u64:
        return PLAYING
      w = w and (w - 1'u64)
  if kingTargets(p, c) != 0'u64:
    return PLAYING
  if c.checks == 2 and p.enPassant == NO_SQUARE:
    return MATED
  var rest = own and (not stuckPawns(p)) and (not bit(c.king))
  while rest != 0'u64:
    if targetsOf(p, countTrailingZeroBits(rest), c) != 0'u64:
      return PLAYING
    rest = rest and (rest - 1'u64)
  return (if c.checks > 0: MATED else: STALEMATED)

# ==== 6. Moves made and taken back ====

# Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
# unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
proc make(p: Position, move: int, promotion: int): uint64 {.inline.} =
  let source = move and 63
  let to = (move shr 6) and 63
  let flags = move shr 12
  let us = p.side
  let them = us xor WHITE
  let man = p.board[source].int
  var captured = 0
  let castling = p.castling
  let halfmove = p.halfmove
  let enPassant = p.enPassant
  let f = bit(source)
  let t = bit(to)
  if (flags and FLAG_CASTLE) != 0:
    let rook = us or ROOK
    let rank = source and 56
    let kingTo = rank or (if to > source: 6 else: 2)
    let rookTo = rank or (if to > source: 5 else: 3)
    p.bb[man] = p.bb[man] xor f xor bit(kingTo)
    p.bb[rook] = p.bb[rook] xor t xor bit(rookTo)
    p.bb[us] = p.bb[us] xor f xor t xor bit(kingTo) xor bit(rookTo)
    p.board[source] = 0
    p.board[to] = 0
    p.board[kingTo] = uint8(man)
    p.board[rookTo] = uint8(rook)
    p.halfmove = halfmove + 1
  else:
    captured = p.board[to].int
    if captured != 0:
      p.bb[captured] = p.bb[captured] xor t
      p.bb[them] = p.bb[them] xor t
    elif (flags and FLAG_EN_PASSANT) != 0:
      p.bb[them or PAWN] = p.bb[them or PAWN] xor bit(to xor 8)
      p.bb[them] = p.bb[them] xor bit(to xor 8)
      p.board[to xor 8] = 0
    let now = (if (flags and FLAG_PROMOTION) != 0: us or promotion else: man)
    p.bb[man] = p.bb[man] xor f
    p.bb[now] = p.bb[now] xor t
    p.bb[us] = p.bb[us] xor (f or t)
    p.board[source] = 0
    p.board[to] = uint8(now)
    p.halfmove = (if captured != 0 or (man and 7) == PAWN: 0 else: halfmove + 1)
  if castling != 0:
    p.castling = castling and (not (p.rightsAt[source].int or p.rightsAt[to].int))
  p.side = them
  p.enPassant = NO_SQUARE
  if (flags and FLAG_DOUBLE) != 0 and canCaptureEnPassant(p, (source + to) shr 1):
    p.enPassant = (source + to) shr 1
  return uint64(move or (man shl 16) or (captured shl 20) or (castling shl 24)) or (uint64(enPassant + 1) shl 28) or (uint64(halfmove) shl 35)

# Takes back a move, from what make returned.
proc unmake(p: Position, undo: uint64) {.inline.} =
  let low = int(undo and 0x000000000FFFFFFF'u64)
  let source = low and 63
  let to = (low shr 6) and 63
  let flags = (low shr 12) and 15
  let man = (low shr 16) and 15
  let captured = (low shr 20) and 15
  let them = p.side
  let us = them xor WHITE
  let f = bit(source)
  let t = bit(to)
  if (flags and FLAG_CASTLE) != 0:
    let rook = us or ROOK
    let rank = source and 56
    let kingTo = rank or (if to > source: 6 else: 2)
    let rookTo = rank or (if to > source: 5 else: 3)
    p.bb[man] = p.bb[man] xor f xor bit(kingTo)
    p.bb[rook] = p.bb[rook] xor t xor bit(rookTo)
    p.bb[us] = p.bb[us] xor f xor t xor bit(kingTo) xor bit(rookTo)
    p.board[kingTo] = 0
    p.board[rookTo] = 0
    p.board[source] = uint8(man)
    p.board[to] = uint8(rook)
  else:
    p.bb[p.board[to].int] = p.bb[p.board[to].int] xor t
    p.bb[man] = p.bb[man] xor f
    p.bb[us] = p.bb[us] xor (f or t)
    p.board[source] = uint8(man)
    p.board[to] = uint8(captured)
    if captured != 0:
      p.bb[captured] = p.bb[captured] xor t
      p.bb[them] = p.bb[them] xor t
    elif (flags and FLAG_EN_PASSANT) != 0:
      p.bb[them or PAWN] = p.bb[them or PAWN] xor bit(to xor 8)
      p.bb[them] = p.bb[them] xor bit(to xor 8)
      p.board[to xor 8] = uint8(them or PAWN)
  p.side = us
  p.castling = (low shr 24) and 15
  p.enPassant = int((undo shr 28) and 0x7F'u64) - 1
  p.halfmove = int(undo shr 35)

# The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
proc linesOf(p: Position, depth: int, moves: var openArray[int], at: int): uint64 =
  if depth == 1:
    return uint64(countMoves(p))
  let n = writeMoves(p, moves, at)
  var lines = 0'u64
  for i in at ..< at + n:
    let choices = (if ((moves[i] shr 12) and FLAG_PROMOTION) != 0: 4 else: 1)
    for c in 0 ..< choices:
      let undo = make(p, moves[i], PROMOTIONS[c].int)
      lines += linesOf(p, depth - 1, moves, at + MAX_MOVES)
      unmake(p, undo)
  return lines

proc perft*(p: Position, depth: int): uint64 =
  if depth <= 0:
    return 1'u64
  var moves = newSeq[int](MAX_MOVES * depth)
  let lines = linesOf(p, depth, moves, 0)
  return lines

# ==== 7. The code of a position, and sets of positions ====

# The exact code of a position, four words: three bit planes of the kinds and one of the white men.
# The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
# and with Black to move the last word is turned over. Equal codes are equal positions.
const WORDS* = 4
proc writeCode(p: Position, into: var openArray[uint64], at: int) {.inline.} =
  template b: untyped = p.bb
  let pawns = b[1] or b[9]
  let kings = b[2] or b[10]
  let queens = b[3] or b[11]
  let knights = b[4] or b[12]
  let rooks = b[5] or b[13]
  let bishops = b[6] or b[14]
  var middle = kings or queens or bishops
  var last = b[WHITE]
  if p.castling != 0:
    for i in 0 ..< 4:
      if ((p.castling shr i) and 1) != 0:
        middle = middle or bit(p.castlingRook[i].int)
  if p.enPassant != NO_SQUARE:
    last = last or bit(p.enPassant)
  into[at] = pawns or queens or rooks
  into[at + 1] = middle
  into[at + 2] = knights or rooks or bishops
  into[at + 3] = (if p.side == WHITE: last else: not last)

# A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
# a new generation. A slot is generation << 16 | tag and the four words of the code.
const SLOT* = 5
const FIRST_BITS* = 8
type PositionSet* = ref object
  slots*: seq[uint64]   # 1 << bits slots, with room for 1 << room
  spare*: seq[uint64]   # the table before the last growth, for the next one
  bits*: int
  room*: int
  spareRoom*: int
  generation*: int
  used*: int

proc setStart(s: PositionSet) =
  s.bits = FIRST_BITS
  s.room = FIRST_BITS
  s.generation = 1
  s.used = 0
  s.spareRoom = 0
  s.slots = newSeq[uint64](SLOT shl FIRST_BITS)
  s.spare = newSeq[uint64](SLOT)

proc setClear(s: PositionSet) =
  while s.bits > FIRST_BITS and 40 * s.used < (7 shl s.bits):
    dec s.bits   # as large as the last search needed
  if s.generation > 2147483392:
    s.generation = 0
    for i in 0 ..< (SLOT shl s.room):
      s.slots[i] = 0'u64
    for i2 in 0 ..< (SLOT shl s.spareRoom):
      s.spare[i2] = 0'u64
  inc s.generation
  s.used = 0

# Where in a table of 1 << bits slots the search for a code begins.
proc codeHash(a: uint64, b: uint64, c: uint64, d: uint64, bits: int): int {.inline.} =
  let mixed = a xor ((b shl 16) or (b shr 48)) xor ((c shl 32) or (c shr 32)) xor ((d shl 48) or (d shr 16))
  return int((mixed * 0x9E3779B97F4A7C15'u64) shr (64 - bits))

# The slot of the code k[at..]: its own, or the free one where it goes.
proc setFind(s: PositionSet, k: openArray[uint64], at: int): int {.inline.} =
  let a = k[at]
  let b = k[at + 1]
  let c = k[at + 2]
  let d = k[at + 3]
  var slot = codeHash(a, b, c, d, s.bits)
  let last = (1 shl s.bits) - 1
  var i = SLOT * slot
  while int(s.slots[i] shr 16) == s.generation and (s.slots[i + 1] != a or s.slots[i + 2] != b or s.slots[i + 3] != c or s.slots[i + 4] != d):
    slot = (slot + 1) and last
    i = SLOT * slot
  return i

# Twice the slots: the positions move into the other table, under a new generation.
proc setGrow(s: PositionSet) =
  let old = move(s.slots)
  let size = 1 shl s.bits
  let before = s.generation
  let room = s.room
  inc s.bits
  if s.spareRoom < s.bits:
    s.spare = newSeq[uint64](SLOT shl s.bits)
    s.spareRoom = s.bits
  s.slots = s.spare
  s.room = s.spareRoom
  s.spare = old
  s.spareRoom = room
  inc s.generation
  for i in countup(0, SLOT * size - 1, 5):
    if int(old[i] shr 16) != before:
      continue
    let to = setFind(s, old, i + 1)
    s.slots[to] = (uint64(s.generation) shl 16) or (old[i] and 0x000000000000FFFF'u64)
    for j in 1 ..< SLOT:
      s.slots[to + j] = old[i + j]

# The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
proc setPut(s: PositionSet, k: openArray[uint64], at: int, tag: int): int {.inline.} =
  let i = setFind(s, k, at)
  if int(s.slots[i] shr 16) == s.generation:
    return int(s.slots[i] and 0x000000000000FFFF'u64)
  s.slots[i] = (uint64(s.generation) shl 16) or uint64(tag)
  for j in 0 ..< WORDS:
    s.slots[i + 1 + j] = k[at + j]
  inc s.used
  if 10 * s.used > (7 shl s.bits):
    setGrow(s)
  return -1

# A new tag for a code of the set.
proc setTag(s: PositionSet, k: openArray[uint64], at: int, tag: int) {.inline.} =
  let i = setFind(s, k, at)
  s.slots[i] = (uint64(s.generation) shl 16) or uint64(tag)

# ==== 8. The static tests: the sides that can never be mated ====

# The side asked about is the one that is to be proven unable to be mated (the flagged side); the
# other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
# these bits.
const ASK_WHITE* = 1
const ASK_BLACK* = 2
const ASK_BOTH* = 3
proc askBit(colour: int): int {.inline.} =
  return (if colour == WHITE: ASK_WHITE else: ASK_BLACK)

# The material test: has the mater of `flagged` too little material to mate at all?
proc materialTest(p: Position, flagged: int): bool =
  let mater = flagged xor WHITE
  if (men(p, mater or ROOK) or men(p, mater or QUEEN)) != 0'u64:
    return false
  let knights = men(p, mater or KNIGHT)
  let bishops = men(p, mater or BISHOP)
  if (knights or bishops) == 0'u64:
    return men(p, mater or PAWN) == 0'u64
  if (men(p, WHITE or PAWN) or men(p, BLACK or PAWN)) != 0'u64:
    return false
  let ownKnights = men(p, flagged or KNIGHT)
  let ownBishops = men(p, flagged or BISHOP)
  if knights != 0'u64:
    return bishops == 0'u64 and not several(knights) and (ownKnights or ownBishops or men(p, flagged or ROOK)) == 0'u64
  let dark = (bishops and DARK_SQUARES) != 0'u64
  let light = (bishops and (not DARK_SQUARES)) != 0'u64
  if dark and light:
    return false
  return (ownKnights or (ownBishops and (if dark: not DARK_SQUARES else: DARK_SQUARES))) == 0'u64

# The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
# bitboards, the side to move and the en passant square; it plays no move.

# What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
# squares where its king's second flight rule does not count (its twin bishops may stand there).
type Census* = object
  wp*: uint64
  bp*: uint64
  wk*: uint64
  bk*: uint64
  wb*: uint64
  bb*: uint64
  wTwin*: uint64
  bTwin*: uint64

# What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
# and the squares that boxed men hold.
type Reach* = object
  wCone*: uint64
  bCone*: uint64
  wKing*: uint64
  bKing*: uint64
  wBish*: uint64
  bBish*: uint64
  boxed*: uint64

# Every square reachable from g by steps north (south) through squares of p, in three shifts.
proc fillNorth(g: uint64, p: uint64): uint64 {.inline.} =
  let a = g or (p and (g shl 8))
  let q = p and (p shl 8)
  let b = a or (q and (a shl 16))
  let r = q and (q shl 16)
  return b or (r and (b shl 32))

proc fillSouth(g: uint64, p: uint64): uint64 {.inline.} =
  let a = g or (p and (g shr 8))
  let q = p and (p shr 8)
  let b = a or (q and (a shr 16))
  let r = q and (q shr 16)
  return b or (r and (b shr 32))

# The squares a man of either side can take on: its king's reach, and on along the pawns' files.
proc takesSouth(t: uint64, wall: uint64): uint64 {.inline.} =
  return t or south(fillSouth(t and (not wall), not wall))

proc takesNorth(t: uint64, wall: uint64): uint64 {.inline.} =
  return t or north(fillNorth(t and (not wall), not wall))

# Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
# at most one; the king squares where it may not be used.
proc twinSquares(b: uint64): uint64 {.inline.} =
  let dark = b and DARK_SQUARES
  let light = b and (not DARK_SQUARES)
  return (if several(dark): not DARK_SQUARES else: 0'u64) or (if several(light): DARK_SQUARES else: 0'u64)

proc takeCensus(b: openArray[uint64], c: var Census) {.inline.} =
  c.wp = b[WHITE or PAWN]
  c.bp = b[BLACK or PAWN]
  c.wk = b[WHITE or KING]
  c.bk = b[BLACK or KING]
  c.wb = b[WHITE or BISHOP]
  c.bb = b[BLACK or BISHOP]
  c.wTwin = twinSquares(c.wb)
  c.bTwin = twinSquares(c.bb)

# The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
# ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
# where the mater's king can; twins: where the second flight rule does not count.
proc netCatches(hits: uint64, king: uint64, bishops: uint64, cone: uint64, mater: uint64, boxed: uint64, twins: uint64): bool {.inline.} =
  let free = not (cone or boxed or zone(mater) or hits)
  let spare = free and (not bishops)
  let two = (north(free) or south(free)) and sideways(free) and (not twins)
  return (hits and king and (not (sideways(spare) or north(spare) or south(spare) or two))) != 0'u64

# Of the sides in ask, those whose king the net can catch.
proc netLeaksTo(c: Census, s: Reach, ask: int): int {.inline.} =
  var leaks = 0
  if (ask and ASK_WHITE) != 0:
    let hits = diagonal(s.bBish) or sideways(south(s.bCone))
    if netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin):
      leaks = leaks or ASK_WHITE
  if (ask and ASK_BLACK) != 0:
    let hits = diagonal(s.wBish) or sideways(north(s.wCone))
    if netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin):
      leaks = leaks or ASK_BLACK
  return leaks

# Can a pawn promote, or a pawn capture a pawn?
proc pawnsBreak(wCone: uint64, bCone: uint64): bool {.inline.} =
  return ((wCone and RANK_8) or (bCone and RANK_1) or (north(sideways(wCone)) and bCone)) != 0'u64

# One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
# -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
# structure leaks whichever side is asked about, otherwise the sets the net reads.
proc lockLevel(c: Census, into: var Reach): bool =
  let wp = c.wp
  let bp = c.bp
  if pawnsBreak(fillNorth(wp, not (bp and (not c.wk))), fillSouth(bp, not (wp and (not c.bk)))):
    return false
  var wFixed = wp
  var bFixed = bp
  var wKing = c.wk
  var bKing = c.bk
  var wTake = c.wk
  var bTake = c.bk
  var wWall = ALL
  var bWall = ALL
  var changed = true
  while changed:
    let wWallBefore = wWall
    let bWallBefore = bWall
    wWall = wp and (not bTake)
    bWall = bp and (not wTake)
    let wf = wFixed and wWall and south(bWall or wFixed)
    let bf = bFixed and bWall and north(wWall or bFixed)
    if wWall == wWallBefore and bWall == bWallBefore and wf == wFixed and bf == bFixed:
      break
    var w = wKing
    var b = bKing
    let wOpen = not (wf or sideways(south(bf)))
    let bOpen = not (bf or sideways(north(wf)))
    # both kings' reaches in one loop, two steps a round: a processor works on the two at once
    let wEast = wOpen and (not FILE_A)
    let wWest = wOpen and (not FILE_H)
    let bEast = bOpen and (not FILE_A)
    let bWest = bOpen and (not FILE_H)
    var wSeen = 0'u64
    var bSeen = 0'u64
    while ((w xor wSeen) or (b xor bSeen)) != 0'u64:
      var v = w or (w shl 8) or (w shr 8)
      var u = b or (b shl 8) or (b shr 8)
      wSeen = w or (v and wOpen) or ((v shl 1) and wEast) or ((v shr 1) and wWest)
      bSeen = b or (u and bOpen) or ((u shl 1) and bEast) or ((u shr 1) and bWest)
      v = wSeen or (wSeen shl 8) or (wSeen shr 8)
      u = bSeen or (bSeen shl 8) or (bSeen shr 8)
      w = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v shr 1) and wWest)
      b = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u shr 1) and bWest)
    let bt = takesSouth(bTake or b, bWall)
    let wt = takesNorth(wTake or w, wWall)
    changed = wf != wFixed or bf != bFixed or w != wKing or b != bKing or bt != bTake or wt != wTake
    wFixed = wf
    bFixed = bf
    wKing = w
    bKing = b
    wTake = wt
    bTake = bt
  let wCone = fillNorth(wp, not bWall)
  let bCone = fillSouth(bp, not wWall)
  var wBish = c.wb
  var bBish = c.bb
  if pawnsBreak(wCone, bCone):
    return false
  if (wBish or bBish) != 0'u64:
    let open = not (wFixed or bFixed)
    # and both sides' bishops
    let openEast = open and (not FILE_A)
    let openWest = open and (not FILE_H)
    var wbSeen = 0'u64
    var bbSeen = 0'u64
    while ((wBish xor wbSeen) or (bBish xor bbSeen)) != 0'u64:
      var v = (wBish shl 8) or (wBish shr 8)
      var u = (bBish shl 8) or (bBish shr 8)
      wbSeen = wBish or ((v shl 1) and openEast) or ((v shr 1) and openWest)
      bbSeen = bBish or ((u shl 1) and openEast) or ((u shr 1) and openWest)
      v = (wbSeen shl 8) or (wbSeen shr 8)
      u = (bbSeen shl 8) or (bbSeen shr 8)
      wBish = wbSeen or ((v shl 1) and openEast) or ((v shr 1) and openWest)
      bBish = bbSeen or ((u shl 1) and openEast) or ((u shr 1) and openWest)
    if ((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0'u64:
      return false   # a bishop meets a pawn's path
  into.wCone = wCone
  into.bCone = bCone
  into.wKing = wKing
  into.bKing = bKing
  into.wBish = wBish
  into.bBish = bBish
  into.boxed = 0'u64
  return true

# Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
# bishops of one side on one colour.
proc lockCensus(c: Census, ask: int): int =
  if (c.wTwin or c.bTwin) != 0'u64:
    return 0
  var s: Reach
  if not lockLevel(c, s):
    return 0
  return ask and (not netLeaksTo(c, s, ask))

# The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
proc lockBoard(b: openArray[uint64], ask: int): int =
  let pieces = b[WHITE or KNIGHT] or b[WHITE or ROOK] or b[WHITE or QUEEN] or b[BLACK or KNIGHT] or b[BLACK or ROOK] or b[BLACK or QUEEN]
  if pieces != 0'u64:
    return 0
  var c: Census
  takeCensus(b, c)
  return lockCensus(c, ask)

proc lockTest(p: Position, ask: int): int =
  return (if p.enPassant != NO_SQUARE: 0 else: lockBoard(p.bb, ask))

# Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
# detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
const TEST_MATERIAL* = 1
const TEST_LOCK* = 2
const TEST_BOTH* = 3

# Of the sides in ask, those the static tests in `tests` prove.
proc staticTests(p: Position, ask: int, tests: int): int =
  var proven = 0
  if (tests and TEST_MATERIAL) != 0:
    if (ask and ASK_WHITE) != 0 and materialTest(p, WHITE):
      proven = proven or ASK_WHITE
    if (ask and ASK_BLACK) != 0 and materialTest(p, BLACK):
      proven = proven or ASK_BLACK
  if (tests and TEST_LOCK) != 0 and (ask and (not proven)) != 0:
    proven = proven or lockTest(p, ask and (not proven))
  return proven

# Is the side to move in a pawn's check?
proc pawnCheck(p: Position): bool {.inline.} =
  return (pawnHits(men(p, p.side or KING), p.side == WHITE) and men(p, (p.side xor WHITE) or PAWN)) != 0'u64

# ==== 11. The searches ====

# The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
# to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
# met before, and where the static tests prove the side.
const DOMINO_PLIES* = 3
const DOMINO_MOVES* = 10

# What a proof rests on, or why there is none.
const MATERIAL* = 0
const LOCK* = 1
const DOMINO* = 2
const STUCK* = 3
const DEEP* = 4
const RULES* = 5
const MATE* = 6
const HORIZON* = 7
const BUDGET* = 8
const NOTHING* = 9
const REASON_NAMES*: array[10, string] = [
  "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
]

# The memory of the searches; one is enough for any number of them, one after another.
type Search* = ref object
  position*: Position
  code*: array[4, uint64]   # of the position a search stands at
  seen*: PositionSet
  flagged*: int   # one side: the search's budget left and why it failed
  budget*: int
  failure*: int
  budgets*: array[2, int]   # both sides at once: the same for each, and the sides whose search failed
  failures*: array[2, int]
  dead*: int
  moves*: int   # the moves played for the last answer

# The static tests that a move can change, asked after it while no en passant square stands.
proc testsAfter(p: Position, checked: bool, kind: int, to: int, flags: int): int {.inline.} =
  let capture = (p.board[to].int != 0 and (flags and FLAG_CASTLE) == 0) or (flags and FLAG_EN_PASSANT) != 0
  var tests = (if capture or (flags and FLAG_PROMOTION) != 0: TEST_MATERIAL else: 0)
  if capture or kind == PAWN or p.enPassant != NO_SQUARE or checked:
    tests = tests or TEST_LOCK
  return tests

proc fails(s: Search, why: int): bool =
  s.failure = why
  return false

proc domino(s: Search, depth: int, tests: int): bool =
  let p = s.position
  writeCode(p, s.code, 0)
  if setPut(s.seen, s.code, 0, 0) >= 0:
    return true   # met before: looked at there
  if tests != 0 and staticTests(p, askBit(s.flagged), tests) != 0:
    return true
  if depth == 0:
    let stands = standing(p)
    if stands == PLAYING:
      return fails(s, HORIZON)
    return (if stands == MATED and p.side == s.flagged: fails(s, MATE) else: true)
  var c: Context
  look(p, c)
  let checked = c.checks > 0 and pawnCheck(p)
  var any = false
  var own = men(p, p.side) and (not stuckPawns(p))
  while own != 0'u64:
    let source = countTrailingZeroBits(own)
    let kind = p.board[source].int and 7
    var targets = targetsOf(p, source, c)
    own = own and (own - 1'u64)
    if targets != 0'u64:
      any = true
    while targets != 0'u64:
      let to = countTrailingZeroBits(targets)
      let flags = flagsOf(p, kind, source, to)
      let choices = (if (flags and FLAG_PROMOTION) != 0: 4 else: 1)
      let next = testsAfter(p, checked, kind, to, flags)
      targets = targets and (targets - 1'u64)
      for i in 0 ..< choices:
        if s.budget <= 0:
          return fails(s, BUDGET)
        dec s.budget
        let undo = make(p, source or (to shl 6) or (flags shl 12), PROMOTIONS[i].int)
        let ok = domino(s, depth - 1, (if p.enPassant == NO_SQUARE: next else: 0))
        unmake(p, undo)
        if not ok:
          return false
  return (if not any and p.side == s.flagged and c.checks > 0: fails(s, MATE) else: true)

# The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
# stands as before when it is done.
proc run(s: Search, flagged: int, plies: int, budget: int): bool =
  setClear(s.seen)
  s.flagged = flagged
  s.budget = budget
  s.failure = NOTHING
  return domino(s, plies, 0)

# Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
# keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
proc failBoth(s: Search, sides: int, why: int) =
  let m = sides and (not s.dead)
  if (m and ASK_WHITE) != 0:
    s.failures[0] = why
  if (m and ASK_BLACK) != 0:
    s.failures[1] = why
  s.dead = s.dead or m

# One more move for the sides in live: those that can pay for it.
proc pay(s: Search, live: int): int {.inline.} =
  var spent = 0
  for i in 0 ..< 2:
    if ((live shr i) and 1) == 0:
      continue
    if s.budgets[i] <= 0:
      spent = spent or (1 shl i)
    else:
      dec s.budgets[i]
  if spent != 0:
    failBoth(s, spent, BUDGET)
  return live and (not spent)

proc dominoBoth(s: Search, depth: int, live0: int, tests: int) =
  var live = live0
  let p = s.position
  writeCode(p, s.code, 0)
  let met = setPut(s.seen, s.code, 0, live)
  if met >= 0:
    live = live and (not met)
    if live == 0:
      return
    setTag(s.seen, s.code, 0, met or live)
  if tests != 0:
    live = live and (not staticTests(p, live, tests))
  if live == 0:
    return
  let mated = askBit(p.side)
  if depth == 0:
    let stands = standing(p)
    if stands == PLAYING:
      failBoth(s, live, HORIZON)
    elif stands == MATED:
      failBoth(s, live and mated, MATE)
    return
  var c: Context
  look(p, c)
  let checked = c.checks > 0 and pawnCheck(p)
  var any = false
  var own = men(p, p.side) and (not stuckPawns(p))
  while own != 0'u64:
    let source = countTrailingZeroBits(own)
    let kind = p.board[source].int and 7
    var targets = targetsOf(p, source, c)
    own = own and (own - 1'u64)
    if targets != 0'u64:
      any = true
    while targets != 0'u64:
      let to = countTrailingZeroBits(targets)
      let flags = flagsOf(p, kind, source, to)
      let choices = (if (flags and FLAG_PROMOTION) != 0: 4 else: 1)
      let next = testsAfter(p, checked, kind, to, flags)
      targets = targets and (targets - 1'u64)
      for i in 0 ..< choices:
        live = pay(s, live)
        if live == 0:
          return
        let undo = make(p, source or (to shl 6) or (flags shl 12), PROMOTIONS[i].int)
        dominoBoth(s, depth - 1, live, (if p.enPassant == NO_SQUARE: next else: 0))
        unmake(p, undo)
        live = live and (not s.dead)
        if live == 0:
          return
  if not any and c.checks > 0:
    failBoth(s, live and mated, MATE)

# Of the sides in ask, those the searches from p prove.
proc runBoth(s: Search, p: Position, ask: int, plies: int, budget: int): int =
  copyPosition(s.position, p)
  if ask == ASK_WHITE or ask == ASK_BLACK:
    let proven = run(s, (if ask == ASK_WHITE: WHITE else: BLACK), plies, budget)
    s.failures[ask shr 1] = s.failure
    return (if proven: ask else: 0)
  setClear(s.seen)
  s.budgets[0] = budget
  s.budgets[1] = budget
  s.failures[0] = NOTHING
  s.failures[1] = NOTHING
  s.dead = 0
  dominoBoth(s, plies, ask, 0)
  return ask and (not s.dead)

# ==== 12. The ladder ====

# An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
type Proof* = object
  proven*: bool
  reason*: int
  moves*: int

proc answer(s: Search, proven: bool, reason: int): Proof =
  var a: Proof
  a.proven = proven
  a.reason = reason
  a.moves = s.moves
  return a

# Can White (white = true) or Black never be mated from p, whatever legal moves are played?
proc cannotBeMated*(s: Search, p: Position, white: bool): Proof =
  let flagged = (if white: WHITE else: BLACK)
  s.moves = 0
  if materialTest(p, flagged):
    return answer(s, true, MATERIAL)
  if lockTest(p, askBit(flagged)) != 0:
    return answer(s, true, LOCK)
  copyPosition(s.position, p)
  let proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
  s.moves = DOMINO_MOVES - s.budget
  if proven:
    return answer(s, true, DOMINO)
  return answer(s, false, s.failure)

# ==== 13. Reading a FEN ====

# Why a FEN is refused; 0: it is read.
const READ* = 0
const SYNTAX* = 1
const KINGS* = 2
const PAWN_RANK* = 3
const OPPONENT_IN_CHECK* = 4
const PAWNS* = 5
const PIECES* = 6
const PROMOTED* = 7
const CAPTURES* = 8
const CHECKS* = 9
const FEN_ERRORS: array[10, string] = [
  "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
]

# Puts a man (or 0) on a square and returns the one that was there.
proc put(p: Position, sq: int, man: int): int =
  let before = p.board[sq].int
  if before != 0:
    p.bb[before] = p.bb[before] xor bit(sq)
    p.bb[before and WHITE] = p.bb[before and WHITE] xor bit(sq)
  if man != 0:
    p.bb[man] = p.bb[man] or bit(sq)
    p.bb[man and WHITE] = p.bb[man and WHITE] or bit(sq)
  p.board[sq] = uint8(man)
  return before

# Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
# pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
# side has lost men.
proc beyond(n: int, start: int): int {.inline.} =
  return (if n > start: n - start else: 0)

proc materialProblem(p: Position): int =
  for i in 0 ..< 2:
    let us = (if i == 0: WHITE else: BLACK)
    let pawns = countSetBits(men(p, us or PAWN))
    let bishops = men(p, us or BISHOP)
    let extra = beyond(countSetBits(men(p, us or QUEEN)), 1) + beyond(countSetBits(men(p, us or ROOK)), 2) + beyond(countSetBits(men(p, us or KNIGHT)), 2) + beyond(countSetBits(bishops and DARK_SQUARES), 1) + beyond(countSetBits(bishops and (not DARK_SQUARES)), 1)
    if pawns > 8:
      return PAWNS
    if countSetBits(men(p, us)) > 16:
      return PIECES
    if extra > 8 - pawns:
      return PROMOTED
  var fewest: array[9, int]   # [j]: the fewest file changes for the pawns so far, from the first j starting files
  for i2 in 0 ..< 2:
    let us = (if i2 == 0: WHITE else: BLACK)
    let pawns = men(p, us or PAWN)
    var pawnFile = FILE_A
    if (north(fillNorth(pawns, ALL)) and pawns) == 0'u64:
      continue   # no two on one file: each may have stayed on its own
    for j in 0 ..< 9:
      fewest[j] = 0
    for file in 0 ..< 8:
      let n = countSetBits(pawns and pawnFile)
      pawnFile = pawnFile shl 1
      for one in 0 ..< n:
        var left = fewest[0]
        fewest[0] = 99
        for j2 in 1 ..< 9:
          let away = (if file > j2 - 1: file - (j2 - 1) else: j2 - 1 - file)
          let here = left + away
          left = fewest[j2]
          fewest[j2] = (if here < fewest[j2 - 1]: here else: fewest[j2 - 1])
    if fewest[8] > 16 - countSetBits(men(p, us xor WHITE)):
      return CAPTURES
  return READ

# The men that check the king on `king`, of colour by.
proc checkers(p: Position, king: int, by: int): uint64 =
  let occ = occupied(p)
  let queens = men(p, by or QUEEN)
  return ((if by == WHITE: blackPawnFrom[king] else: whitePawnFrom[king]) and men(p, by or PAWN)) or (knightFrom[king] and men(p, by or KNIGHT)) or (rookFrom(king, occ) and (men(p, by or ROOK) or queens)) or (bishopFrom(king, occ) and (men(p, by or BISHOP) or queens))

# Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
proc safeWith(p: Position, a: int, manA: int, b: int, manB: int, c: int, manC: int): bool =
  let oldA = put(p, a, manA)
  let oldB = put(p, b, manB)
  let oldC = (if c >= 0: put(p, c, manC) else: 0)
  let safe = not inCheck(p)
  if c >= 0:
    discard put(p, c, oldC)
  discard put(p, b, oldB)
  discard put(p, a, oldA)
  return safe

# Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
proc answersAll(king: int, checking: uint64, s: int, filled: uint64): bool =
  var rest = checking and (not bit(s))
  while rest != 0'u64:
    if (between[(king shl 6) or countTrailingZeroBits(rest)] and filled) == 0'u64:
      return false
    rest = rest and (rest - 1'u64)
  return true

# Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
# back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
# the halfmove clock running.
proc checkExplained(p: Position, enPassant: int, quiet: bool): bool =
  let side = p.side
  let mover = side xor WHITE
  let king = kingSquare(p, side)
  let white = mover == WHITE
  let up = (if white: 8 else: -8)
  let first = (if white: 0 else: 7)
  if enPassant != NO_SQUARE:
    return safeWith(p, enPassant - up, mover or PAWN, enPassant + up, 0, -1, 0)
  let checking = checkers(p, king, mover)
  var all = men(p, mover)
  let empty = not occupied(p)
  # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  # pawn that promoted: each only if one is missing
  let missing = countSetBits(men(p, side)) < 16
  let passant = missing and countSetBits(men(p, side or PAWN)) < 8
  let promoted = countSetBits(men(p, mover or PAWN)) < 8
  let taken = (if missing and not quiet: side or KNIGHT else: 0)
  while all != 0'u64:
    let s = countTrailingZeroBits(all)
    let man = p.board[s].int
    let kind = man and 7
    let file = s and 7
    let rank = (if white: s shr 3 else: 7 - (s shr 3))
    let one = s - up
    all = all and (all - 1'u64)
    if not quiet and (if kind == PAWN: rank >= 2 else: promoted and kind != KING and rank == 7):   # a pawn's advance or capture
      let free = (empty and bit(one)) != 0'u64
      if free and answersAll(king, checking, s, bit(one)) and safeWith(p, one, mover or PAWN, s, 0, -1, 0):
        return true
      if free and kind == PAWN and rank == 3 and (empty and bit(one - up)) != 0'u64 and answersAll(king, checking, s, bit(one - up)) and safeWith(p, one - up, mover or PAWN, s, 0, -1, 0):
        return true
      for sideStep in countup(-1, 1, 2):
        let x = one + sideStep
        if file + sideStep < 0 or file + sideStep > 7 or (empty and bit(x)) == 0'u64:
          continue
        if taken != 0 and answersAll(king, checking, s, bit(x)) and safeWith(p, x, mover or PAWN, s, taken, -1, 0):
          return true
        if kind == PAWN and passant and rank == 5 and free and answersAll(king, checking, s, bit(x) or bit(one)) and safeWith(p, x, mover or PAWN, s, 0, one, side or PAWN):
          return true
    if kind == PAWN:
      continue
    var source = kingFrom[s]   # a piece's move
    if kind == KNIGHT:
      source = knightFrom[s]
    if kind == BISHOP:
      source = bishopFrom(s, occupied(p))
    if kind == ROOK:
      source = rookFrom(s, occupied(p))
    if kind == QUEEN:
      source = rookFrom(s, occupied(p)) or bishopFrom(s, occupied(p))
    source = source and empty
    while source != 0'u64:
      let x = countTrailingZeroBits(source)
      source = source and (source - 1'u64)
      if answersAll(king, checking, s, bit(x)) and safeWith(p, x, man, s, taken, -1, 0):
        return true
    if kind == KING and rank == 0 and (file == 2 or file == 6):   # castling, from any two files
      let rook = (if file == 6: s - 1 else: s + 1)
      if p.board[rook].int != (mover or ROOK):
        continue
      for kingFile in 1 ..< 7:
        for rookFile in 0 ..< 8:
          let a = 8 * first + kingFile
          let b = 8 * first + rookFile
          if rookFile == kingFile or (file == 6) != (rookFile > kingFile):
            continue
          if ((bit(a) or bit(b)) and (not (empty or bit(s) or bit(rook)))) != 0'u64:
            continue
          if not answersAll(king, checking, rook, bit(a) or bit(b)):
            continue
          discard put(p, s, 0)
          discard put(p, rook, 0)
          discard put(p, a, man)
          discard put(p, b, mover or ROOK)
          let safe = not inCheck(p)
          discard put(p, a, 0)
          discard put(p, b, 0)
          discard put(p, s, man)
          discard put(p, rook, mover or ROOK)
          if safe:
            return true
  return false

# A letter of a FEN: the man it stands for, or 0.
proc manOf(letter: int): int =
  let small = letter or 32
  let colour = (if letter == small: BLACK else: WHITE)
  if small == 112:
    return colour or PAWN
  if small == 110:
    return colour or KNIGHT
  if small == 98:
    return colour or BISHOP
  if small == 114:
    return colour or ROOK
  if small == 113:
    return colour or QUEEN
  if small == 107:
    return colour or KING
  return 0

# The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
# board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
# have given: both colours start alike.
proc readCastling(p: Position, text: openArray[uint8], source: int, to: int) =
  var kingFile = -1
  var rookFiles: array[2, int]
  rookFiles[0] = -1
  rookFiles[1] = -1
  p.castling = 0
  for i in source ..< to:
    let letter = text[i].int or 32
    let white = letter != text[i].int
    let us = (if white: WHITE else: BLACK)
    let first = (if white: 0 else: 56)
    let king = kingSquare(p, us) - first
    var file = -1
    if text[i].int == 45 or king < 0 or king > 7:
      continue
    let rooks = men(p, us or ROOK)
    if letter == 107:
      for f in king + 1 ..< 8:
        if (rooks and bit(first + f)) != 0'u64:
          file = f
    elif letter == 113:
      for f2 in countdown(king - 1, 0, 1):
        if (rooks and bit(first + f2)) != 0'u64:
          file = f2
    elif letter >= 97 and letter <= 104 and (rooks and bit(first + letter - 97)) != 0'u64:
      file = letter - 97
    if file < 0:
      continue
    let wing = (if file > king: 0 else: 1)
    if (kingFile >= 0 and kingFile != king) or (rookFiles[wing] >= 0 and rookFiles[wing] != file):
      continue
    kingFile = king
    rookFiles[wing] = file
    let right = (if white: 0 else: 2) + wing
    p.castling = p.castling or (1 shl right)
    p.castlingRook[right] = uint8(first + file)
  for sq in 0 ..< 64:
    p.rightsAt[sq] = 0
  if kingFile >= 0:
    p.rightsAt[kingFile] = 3
    p.rightsAt[56 + kingFile] = 12
  for wing2 in 0 ..< 2:
    if rookFiles[wing2] < 0:
      continue
    p.rightsAt[rookFiles[wing2]] = uint8(1 shl wing2)
    p.rightsAt[56 + rookFiles[wing2]] = uint8(4 shl wing2)

# A number, at most 9999, or -1 when something else than a digit is in it.
proc readNumber(text: openArray[uint8], source: int, to: int): int =
  var n = 0
  if to == source + 1 and text[source].int == 45:
    return 0
  for i in source ..< to:
    if text[i].int < 48 or text[i].int > 57:
      return -1
    n = 10 * n + (text[i].int - 48)
    if n > 9999:
      n = 9999
  return n

proc castlingLetter(letter: int): bool =
  let small = letter or 32
  return (small >= 97 and small <= 104) or small == 107 or small == 113

# Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
proc readFenBytes(p: Position, text: openArray[uint8], n: int, strict: bool): int =
  var start: array[6, int]
  var finish: array[6, int]
  var fields = 0
  var i = 0
  buildTables()
  for f2 in 0 ..< 6:   # the fields; those after the side to move may be missing
    start[f2] = 0
    finish[f2] = 0
  while i < n and fields < 6:
    while i < n and (text[i].int == 32 or (text[i].int >= 9 and text[i].int <= 13)):
      inc i
    if i == n:
      break
    start[fields] = i
    while i < n and text[i].int != 32 and (text[i].int < 9 or text[i].int > 13):
      inc i
    finish[fields] = i
    inc fields
  if fields < 2:
    return SYNTAX
  # the board
  for k in 0 ..< 16:
    p.bb[k] = 0'u64
  for sq in 0 ..< 64:
    p.board[sq] = 0
  var rank = 7
  var file = 0
  for k2 in start[0] ..< finish[0]:
    let letter = text[k2].int
    if letter == 47:
      if file != 8 or rank == 0:
        return SYNTAX
      dec rank
      file = 0
    elif letter >= 49 and letter <= 56:
      file += letter - 48
    else:
      let man = manOf(letter)
      if man == 0 or file > 7:
        return SYNTAX
      discard put(p, 8 * rank + file, man)
      inc file
  if file != 8 or rank != 0:
    return SYNTAX
  # the other fields
  if finish[1] - start[1] != 1 or (text[start[1]].int != 119 and text[start[1]].int != 98):
    return SYNTAX
  let white = text[start[1]].int == 119
  let rights = finish[2] - start[2] > 1 or (fields > 2 and text[start[2]].int != 45)
  if rights:
    for k3 in start[2] ..< finish[2]:
      if not castlingLetter(text[k3].int):
        return SYNTAX
  var square = NO_SQUARE
  if finish[3] - start[3] == 2:
    let f = text[start[3]].int - 97
    let r = text[start[3] + 1].int - 49
    if not onBoard(f, r):
      return SYNTAX
    square = 8 * r + f
  elif fields > 3 and (finish[3] - start[3] != 1 or text[start[3]].int != 45):
    return SYNTAX
  p.side = (if white: WHITE else: BLACK)
  p.enPassant = NO_SQUARE
  p.halfmove = readNumber(text, start[4], finish[4])
  if p.halfmove < 0 or readNumber(text, start[5], finish[5]) < 0:
    return SYNTAX
  if countSetBits(men(p, WHITE or KING)) != 1 or countSetBits(men(p, BLACK or KING)) != 1:
    return KINGS
  if ((men(p, WHITE or PAWN) or men(p, BLACK or PAWN)) and (RANK_1 or RANK_8)) != 0'u64:
    return PAWN_RANK
  readCastling(p, text, start[2], finish[2])
  # the en passant square stands only behind a pawn that has just advanced two squares
  let up = (if white: 8 else: -8)
  if square != NO_SQUARE:
    let stands = (square shr 3) == (if white: 5 else: 2) and p.halfmove == 0 and p.board[square].int == 0
    if not stands or p.board[square + up].int != 0 or p.board[square - up].int != ((p.side xor WHITE) or PAWN):
      square = NO_SQUARE
  if attackedBy(p, kingSquare(p, p.side xor WHITE), p.side, occupied(p)):
    return OPPONENT_IN_CHECK
  if strict:
    let problem = materialProblem(p)
    if problem != READ:
      return problem
    if square != NO_SQUARE and not checkExplained(p, square, false):
      square = NO_SQUARE
    if square == NO_SQUARE and inCheck(p) and (p.halfmove == 0 or not checkExplained(p, NO_SQUARE, true)):
      if not checkExplained(p, NO_SQUARE, false):
        return CHECKS
      p.halfmove = 0   # only a capture or a pawn move gives this check: the clock starts again
  if square != NO_SQUARE and canCaptureEnPassant(p, square):
    p.enPassant = square
  return READ

# ==== 14. A game ====

# How a game stands.
const ONGOING* = 0
const WHITE_MATES* = 1
const BLACK_MATES* = 2
const STALEMATE* = 3
const SEVENTY_FIVE_MOVES* = 4
const FIVEFOLD* = 5
const DEAD_POSITION* = 6
const WHITE_ON_TIME* = 7
const BLACK_ON_TIME* = 8
const WHITE_BY_RESIGNATION* = 9
const BLACK_BY_RESIGNATION* = 10
const DRAW_ON_TIME* = 11
const DRAW_ON_RESIGNATION* = 12
const FIFTY_MOVES* = 13
const THREEFOLD* = 14
const RESULT_NAMES*: array[15, string] = [
  "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
  "dead position", "white wins on time", "black wins on time", "white wins by resignation",
  "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
]
const MAX_HISTORY* = 160

# A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
# fiftyMoves and at threefold repetition with threefold; and at a dead position.
type Game* = ref object
  position*: Position
  result0*: int   # ONGOING until the game ends
  ply*: int   # plies played
  repetitions*: int   # how many times the position has occurred
  whiteDownAt*: int   # the ply at which each side was proven unable to mate, or -1
  blackDownAt*: int
  fiftyMoves*: bool   # the rules it ends at by itself
  threefold*: bool
  history*: array[640, uint64]   # the codes of the positions since the last capture or pawn move
  length*: int
  passantBefore*: bool   # of the position before: did an en passant capture stand, a pawn's check?
  checkBefore*: bool
  search*: Search

proc sameCode(k: openArray[uint64], i: int, j: int): bool {.inline.} =
  return k[i] == k[j] and k[i + 1] == k[j + 1] and k[i + 2] == k[j + 2] and k[i + 3] == k[j + 3]

# Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
proc lowerFlags(g: Game, tests: int) =
  let p = g.position
  let s = g.search
  let ask = (if g.blackDownAt < 0: ASK_WHITE else: 0) or (if g.whiteDownAt < 0: ASK_BLACK else: 0)
  if ask == 0:
    return
  var proven = (if tests != 0: staticTests(p, ask, tests) else: 0)
  if (ask and (not proven)) != 0:
    let open = ask and (not proven)
    proven = proven or runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
  if (proven and ASK_BLACK) != 0:
    g.whiteDownAt = g.ply
  if (proven and ASK_WHITE) != 0:
    g.blackDownAt = g.ply

# How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
proc judge(g: Game, tests: int) =
  let p = g.position
  let stands = standing(p)
  if stands != PLAYING:
    g.result0 = (if stands == STALEMATED: STALEMATE elif p.side == WHITE: BLACK_MATES else: WHITE_MATES)
    return
  lowerFlags(g, tests)
  if p.halfmove >= (if g.fiftyMoves: 100 else: 150):
    g.result0 = (if g.fiftyMoves: FIFTY_MOVES else: SEVENTY_FIVE_MOVES)
  elif g.repetitions >= (if g.threefold: 3 else: 5):
    g.result0 = (if g.threefold: THREEFOLD else: FIVEFOLD)
  elif g.whiteDownAt >= 0 and g.blackDownAt >= 0:
    g.result0 = DEAD_POSITION
  g.passantBefore = p.enPassant != NO_SQUARE
  g.checkBefore = pawnCheck(p)

proc gameOpen(g: Game, p: Position, fiftyMoves: bool, threefold: bool) =
  copyPosition(g.position, p)
  g.result0 = ONGOING
  g.ply = 0
  g.repetitions = 1
  g.whiteDownAt = -1
  g.blackDownAt = -1
  g.fiftyMoves = fiftyMoves
  g.threefold = threefold
  g.length = 1
  writeCode(p, g.history, 0)
  judge(g, TEST_BOTH)

# Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
# false when it is not legal or the game is over.
proc gamePlay*(g: Game, source: int, to: int, promotion: int): bool =
  let p = g.position
  if g.result0 != ONGOING or source < 0 or source > 63 or to < 0 or to > 63:
    return false
  if (men(p, p.side) and bit(source)) == 0'u64:
    return false
  var c: Context
  look(p, c)
  if (targetsOf(p, source, c) and bit(to)) == 0'u64:
    return false
  let flags = flagsOf(p, p.board[source].int and 7, source, to)
  let promotes = (flags and FLAG_PROMOTION) != 0
  if promotes != (promotion != 0) or (promotes and promotion != QUEEN and promotion != ROOK and promotion != BISHOP and promotion != KNIGHT):
    return false
  discard make(p, source or (to shl 6) or (flags shl 12), promotion)
  inc g.ply
  # a position before a capture or a pawn move can never come back
  if p.halfmove == 0:
    g.length = 0
  if g.length == MAX_HISTORY:
    for i in WORDS ..< MAX_HISTORY * WORDS:
      g.history[i - WORDS] = g.history[i]
    dec g.length
  let now = WORDS * g.length
  writeCode(p, g.history, now)
  inc g.length
  g.repetitions = 1
  for i2 in countdown(now - 2 * WORDS, 0, 8):
    if sameCode(g.history, i2, now):
      inc g.repetitions
  let tests = (if p.halfmove == 0: TEST_BOTH elif g.passantBefore or g.checkBefore: TEST_LOCK else: 0)
  judge(g, (if p.enPassant != NO_SQUARE: 0 else: tests))
  return true

# May the player to move claim a draw (the 50-move rule or threefold repetition)?
proc gameCanClaim*(g: Game): bool =
  return g.result0 == ONGOING and (g.position.halfmove >= 100 or g.repetitions >= 3)

# The result if the flag of White (white = true) or Black falls now, or that side resigns.
proc gameVerdict*(g: Game, white: bool, resigns: bool): int =
  if g.result0 != ONGOING:
    return g.result0
  if (if white: g.blackDownAt else: g.whiteDownAt) >= 0:
    return (if resigns: DRAW_ON_RESIGNATION else: DRAW_ON_TIME)
  if white:
    return (if resigns: BLACK_BY_RESIGNATION else: BLACK_ON_TIME)
  return (if resigns: WHITE_BY_RESIGNATION else: WHITE_ON_TIME)

# ==== 15. The rest of the interface ====

proc newSearch*(): Search =
  ## The memory of the searches: one for each thread, for any number of questions.
  result = Search(position: Position(), seen: PositionSet())
  setStart(result.seen)

proc readFen*(fen: string, strict = true): Position =
  ## Reads a FEN. Raises ValueError with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces",
  ## "promo", "captures" or "checks" (the last five only when strict).
  result = Position()
  let why = readFenBytes(result, fen.toOpenArrayByte(0, fen.high), fen.len, strict)
  if why != READ: raise newException(ValueError, FEN_ERRORS[why])

proc newGame*(p: Position, fiftyMoves = false, threefold = false): Game =
  ## Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  ## fiftyMoves and at threefold repetition with threefold; and at a dead position.
  result = Game(position: Position(), search: newSearch())
  gameOpen(result, p, fiftyMoves, threefold)
