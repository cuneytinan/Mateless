# Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
# pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
# integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
import std/bitops

{.push checks: off.}

# ==== 1. What the lock detector reads ====

# What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
type Pieces* = object
  whitePawns*: uint64
  blackPawns*: uint64
  whiteKing*: uint64
  blackKing*: uint64
  whiteBishops*: uint64
  blackBishops*: uint64
  whiteKnights*: uint64
  blackKnights*: uint64
  whiteRooks*: uint64
  blackRooks*: uint64
  whiteQueens*: uint64
  blackQueens*: uint64
  whiteToMove*: bool
  enPassant*: bool   # the side to move can capture en passant
  whiteCastles*: bool   # White has a castling right (its king and that rook in place)
  blackCastles*: bool

# ==== 2. Pieces, colours, squares ====

# A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const BLACK = 0
const WHITE = 8
const PAWN = 1
const KING = 2
const QUEEN = 3
const KNIGHT = 4
const ROOK = 5
const BISHOP = 6
const NO_SQUARE = -1

# ==== 3. Bitboards ====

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

# The squares a knight and a king step to.
const knightFrom: array[64, uint64] = [
  0x0000000000020400'u64, 0x0000000000050800'u64, 0x00000000000A1100'u64, 0x0000000000142200'u64,
  0x0000000000284400'u64, 0x0000000000508800'u64, 0x0000000000A01000'u64, 0x0000000000402000'u64,
  0x0000000002040004'u64, 0x0000000005080008'u64, 0x000000000A110011'u64, 0x0000000014220022'u64,
  0x0000000028440044'u64, 0x0000000050880088'u64, 0x00000000A0100010'u64, 0x0000000040200020'u64,
  0x0000000204000402'u64, 0x0000000508000805'u64, 0x0000000A1100110A'u64, 0x0000001422002214'u64,
  0x0000002844004428'u64, 0x0000005088008850'u64, 0x000000A0100010A0'u64, 0x0000004020002040'u64,
  0x0000020400040200'u64, 0x0000050800080500'u64, 0x00000A1100110A00'u64, 0x0000142200221400'u64,
  0x0000284400442800'u64, 0x0000508800885000'u64, 0x0000A0100010A000'u64, 0x0000402000204000'u64,
  0x0002040004020000'u64, 0x0005080008050000'u64, 0x000A1100110A0000'u64, 0x0014220022140000'u64,
  0x0028440044280000'u64, 0x0050880088500000'u64, 0x00A0100010A00000'u64, 0x0040200020400000'u64,
  0x0204000402000000'u64, 0x0508000805000000'u64, 0x0A1100110A000000'u64, 0x1422002214000000'u64,
  0x2844004428000000'u64, 0x5088008850000000'u64, 0xA0100010A0000000'u64, 0x4020002040000000'u64,
  0x0400040200000000'u64, 0x0800080500000000'u64, 0x1100110A00000000'u64, 0x2200221400000000'u64,
  0x4400442800000000'u64, 0x8800885000000000'u64, 0x100010A000000000'u64, 0x2000204000000000'u64,
  0x0004020000000000'u64, 0x0008050000000000'u64, 0x00110A0000000000'u64, 0x0022140000000000'u64,
  0x0044280000000000'u64, 0x0088500000000000'u64, 0x0010A00000000000'u64, 0x0020400000000000'u64
]
const kingFrom: array[64, uint64] = [
  0x0000000000000302'u64, 0x0000000000000705'u64, 0x0000000000000E0A'u64, 0x0000000000001C14'u64,
  0x0000000000003828'u64, 0x0000000000007050'u64, 0x000000000000E0A0'u64, 0x000000000000C040'u64,
  0x0000000000030203'u64, 0x0000000000070507'u64, 0x00000000000E0A0E'u64, 0x00000000001C141C'u64,
  0x0000000000382838'u64, 0x0000000000705070'u64, 0x0000000000E0A0E0'u64, 0x0000000000C040C0'u64,
  0x0000000003020300'u64, 0x0000000007050700'u64, 0x000000000E0A0E00'u64, 0x000000001C141C00'u64,
  0x0000000038283800'u64, 0x0000000070507000'u64, 0x00000000E0A0E000'u64, 0x00000000C040C000'u64,
  0x0000000302030000'u64, 0x0000000705070000'u64, 0x0000000E0A0E0000'u64, 0x0000001C141C0000'u64,
  0x0000003828380000'u64, 0x0000007050700000'u64, 0x000000E0A0E00000'u64, 0x000000C040C00000'u64,
  0x0000030203000000'u64, 0x0000070507000000'u64, 0x00000E0A0E000000'u64, 0x00001C141C000000'u64,
  0x0000382838000000'u64, 0x0000705070000000'u64, 0x0000E0A0E0000000'u64, 0x0000C040C0000000'u64,
  0x0003020300000000'u64, 0x0007050700000000'u64, 0x000E0A0E00000000'u64, 0x001C141C00000000'u64,
  0x0038283800000000'u64, 0x0070507000000000'u64, 0x00E0A0E000000000'u64, 0x00C040C000000000'u64,
  0x0302030000000000'u64, 0x0705070000000000'u64, 0x0E0A0E0000000000'u64, 0x1C141C0000000000'u64,
  0x3828380000000000'u64, 0x7050700000000000'u64, 0xE0A0E00000000000'u64, 0xC040C00000000000'u64,
  0x0203000000000000'u64, 0x0507000000000000'u64, 0x0A0E000000000000'u64, 0x141C000000000000'u64,
  0x2838000000000000'u64, 0x5070000000000000'u64, 0xA0E0000000000000'u64, 0x40C0000000000000'u64
]

# Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
proc bishopsSee(source: uint64, occ: uint64): uint64 =
  let open = not occ
  var seen = 0'u64
  var ne = source
  var nw = source
  var se = source
  var sw = source
  while (ne or nw or se or sw) != 0'u64:
    ne = (ne shl 9) and (not FILE_A)
    nw = (nw shl 7) and (not FILE_H)
    se = (se shr 7) and (not FILE_A)
    sw = (sw shr 9) and (not FILE_H)
    seen = seen or ne or nw or se or sw
    ne = ne and open
    nw = nw and open
    se = se and open
    sw = sw and open
  return seen

proc rooksSee(source: uint64, occ: uint64): uint64 =
  let open = not occ
  var seen = 0'u64
  var n = source
  var s = source
  var e = source
  var w = source
  while (n or s or e or w) != 0'u64:
    n = n shl 8
    s = s shr 8
    e = (e shl 1) and (not FILE_A)
    w = (w shr 1) and (not FILE_H)
    seen = seen or n or s or e or w
    n = n and open
    s = s and open
    e = e and open
    w = w and open
  return seen

proc bishopFrom(sq: int, occ: uint64): uint64 =
  return bishopsSee(bit(sq), occ)

proc rookFrom(sq: int, occ: uint64): uint64 =
  return rooksSee(bit(sq), occ)

# Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
proc slidersOn(sq: int, occ: uint64, bishops: uint64, rooks: uint64): uint64 =
  var seen = 0'u64
  if bishops != 0'u64:
    seen = bishopFrom(sq, occ) and bishops
  if rooks != 0'u64:
    seen = seen or (rookFrom(sq, occ) and rooks)
  return seen

proc snipersOn(sq: int, bishops: uint64, rooks: uint64): uint64 =
  return slidersOn(sq, 0'u64, bishops, rooks)

# The squares strictly between a and b on one line, and the whole line through them.
proc squaresBetween(a: int, b: int): uint64 =
  let slant = bishopFrom(a, bit(b))
  if (slant and bit(b)) != 0'u64:
    return slant and bishopFrom(b, bit(a))
  return rookFrom(a, bit(b)) and rookFrom(b, bit(a))

proc lineThrough(a: int, b: int): uint64 =
  let slant = bishopFrom(a, 0'u64)
  return (if (slant and bit(b)) != 0'u64: slant and bishopFrom(b, 0'u64) else: rookFrom(a, 0'u64) and rookFrom(b, 0'u64)) or bit(a) or bit(b)

# ==== 4. Attacks ====

# Every square colour `by` attacks, or defends, with the board occupied as occ.
proc attacksOf(bb: openArray[uint64], by: int, occ: uint64): uint64 =
  var a = pawnHits(bb[by or PAWN], by == WHITE) or kingFrom[countTrailingZeroBits(bb[by or KING])]
  let n = bb[by or KNIGHT]
  if n != 0'u64:
    let one = sideways(n)
    let two = sideways2(n)
    a = a or (one shl 16) or (one shr 16) or (two shl 8) or (two shr 8)
  let r = bb[by or ROOK] or bb[by or QUEEN]
  let b = bb[by or BISHOP] or bb[by or QUEEN]
  if r != 0'u64:
    a = a or rooksSee(r, occ)
  if b != 0'u64:
    a = a or bishopsSee(b, occ)
  return a

# ==== 5. The static tests: the sides that can never be mated ====

# The side asked about is the one that is to be proven unable to be mated (the flagged side); the
# other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
# these bits.
const ASK_WHITE = 1
const ASK_BLACK = 2
const ASK_BOTH = 3
proc askBit(colour: int): int {.inline.} =
  return (if colour == WHITE: ASK_WHITE else: ASK_BLACK)

# The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
# bitboards, the side to move and the en passant square; it plays no move.

# What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
# squares where its king's second flight rule does not count (its twin bishops may stand there).
type Census = object
  wp: uint64
  bp: uint64
  wk: uint64
  bk: uint64
  wb: uint64
  bb: uint64
  wTwin: uint64
  bTwin: uint64
  side: int

# What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
# and the squares that boxed men hold.
type Reach = object
  wCone: uint64
  bCone: uint64
  wKing: uint64
  bKing: uint64
  wBish: uint64
  bBish: uint64
  boxed: uint64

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

proc takeCensus(b: openArray[uint64], side: int, c: var Census) {.inline.} =
  c.side = side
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

# The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
# square (0: none), and the level fails if it can move after all.

# The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
# ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
# enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
# `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
# squares it can never step to; block: squares a bishop's line never crosses.
proc diagonalMeets(source: int, block0: uint64, squares: uint64): bool =
  return (bishopFrom(source, block0) and squares) != 0'u64

proc stalemateGuard(taken0: uint64, reach: uint64, shut: uint64, enemyKing: uint64, enemyBishops: bool, block0: uint64): uint64 =
  var taken = taken0
  var guard = 0'u64
  while taken != 0'u64:
    let sq = countTrailingZeroBits(taken)
    let pawn = bit(sq)
    let near = kingFrom[sq]
    let source = near and enemyKing
    var kings = reach and (not (near or pawn))
    let closed = shut or near or pawn
    var held = true
    taken = taken and (taken - 1'u64)
    while kings != 0'u64 and held:
      let k = countTrailingZeroBits(kings)
      kings = kings and (kings - 1'u64)
      if (kingFrom[k] and (not closed)) != 0'u64:
        held = false
      elif enemyBishops and diagonalMeets(k, block0 or pawn, source):
        held = false
    if held:
      guard = guard or pawn
  return guard

# The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
# squares it can step to: those, or its own square when the rule does not apply (no step at all, a
# pawn that can take the checking one, a bishop on the board).
proc checkSeed(c: Census): uint64 {.inline.} =
  let white = c.side == WHITE
  let king = (if white: c.wk else: c.bk)
  let enemy = (if white: c.bk else: c.wk)
  let own = (if white: c.wp else: c.bp)
  let pawns = (if white: c.bp else: c.wp)
  if (c.wb or c.bb) != 0'u64:
    return king
  let checking = pawnHits(king, white) and pawns
  if checking == 0'u64:
    return king
  let steps = kingFrom[countTrailingZeroBits(king)] and (not own) and (not pawnHits(pawns, not white)) and (not kingFrom[countTrailingZeroBits(enemy)])
  if steps == 0'u64 or (pawnHits(checking, not white) and own) != 0'u64:
    return king
  return steps

# One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
# -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
# structure leaks whichever side is asked about, otherwise the sets the net reads.
proc lockLevel(c: Census, frozen: uint64, into: var Reach): bool =
  let wp = c.wp
  let bp = c.bp
  let wk = c.wk
  let bk = c.bk
  let whiteFrozen = frozen == wk
  let blackFrozen = frozen == bk
  if pawnsBreak(fillNorth(wp, not ((bp and (not wk)) or frozen)), fillSouth(bp, not ((wp and (not bk)) or frozen))):
    return false
  let nearWhite = (if whiteFrozen: zone(wk) else: 0'u64)
  let nearBlack = (if blackFrozen: zone(bk) else: 0'u64)
  let wSeed = (if frozen == 0'u64 and c.side == WHITE: checkSeed(c) else: wk)
  let bSeed = (if frozen == 0'u64 and c.side == BLACK: checkSeed(c) else: bk)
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
  while changed:
    let wWallBefore = wWall
    let bWallBefore = bWall
    wWall = (wp and (not (bTake and (not wGuard)))) or frozen
    bWall = (bp and (not (wTake and (not bGuard)))) or frozen
    let wf = wFixed and wWall and south(bWall or wFixed)
    let bf = bFixed and bWall and north(wWall or bFixed)
    if wWall == wWallBefore and bWall == bWallBefore and wf == wFixed and bf == bFixed:
      break
    let bHits = sideways(south(bf))
    let wHits = sideways(north(wf))
    var w = wKing
    var b = bKing
    let wOpen = not (wf or bHits or nearBlack)
    let bOpen = not (bf or wHits or nearWhite)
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
    if (whiteFrozen and w != wk) or (blackFrozen and b != bk):
      return false   # the frozen king can move
    let bt = takesSouth(bTake or b, bWall)
    let wt = takesNorth(wTake or w, wWall)
    let block0 = wf or bf
    let wTaken = wp and bt and wf
    let bTaken = bp and wt and bf
    var wg = 0'u64
    var bg = 0'u64
    if c.wb == 0'u64 and wTaken != 0'u64 and wp == wf:
      wg = stalemateGuard(wTaken, w, wf or bHits, b, c.bb != 0'u64, block0)
    if c.bb == 0'u64 and bTaken != 0'u64 and bp == bf:
      bg = stalemateGuard(bTaken, b, bf or wHits, w, c.wb != 0'u64, block0)
    changed = wg != wGuard or bg != bGuard or wf != wFixed or bf != bFixed or w != wKing or b != bKing or bt != bTake or wt != wTake
    wFixed = wf
    bFixed = bf
    wKing = w
    bKing = b
    wTake = wt
    bTake = bt
    wGuard = wg
    bGuard = bg
  if (wGuard or bGuard) != 0'u64:   # a king that takes a guarded pawn ends the game: its reach stops there
    let wOpen = not (wFixed or sideways(south(bFixed)) or nearBlack or (bp and bGuard))
    let bOpen = not (bFixed or sideways(north(wFixed)) or nearWhite or (wp and wGuard))
    wKing = wSeed
    bKing = bSeed
    # both kings' reaches in one loop, two steps a round: a processor works on the two at once
    let wEast = wOpen and (not FILE_A)
    let wWest = wOpen and (not FILE_H)
    let bEast = bOpen and (not FILE_A)
    let bWest = bOpen and (not FILE_H)
    var wSeen = 0'u64
    var bSeen = 0'u64
    while ((wKing xor wSeen) or (bKing xor bSeen)) != 0'u64:
      var v = wKing or (wKing shl 8) or (wKing shr 8)
      var u = bKing or (bKing shl 8) or (bKing shr 8)
      wSeen = wKing or (v and wOpen) or ((v shl 1) and wEast) or ((v shr 1) and wWest)
      bSeen = bKing or (u and bOpen) or ((u shl 1) and bEast) or ((u shr 1) and bWest)
      v = wSeen or (wSeen shl 8) or (wSeen shr 8)
      u = bSeen or (bSeen shl 8) or (bSeen shr 8)
      wKing = wSeen or (v and wOpen) or ((v shl 1) and wEast) or ((v shr 1) and wWest)
      bKing = bSeen or (u and bOpen) or ((u shl 1) and bEast) or ((u shr 1) and bWest)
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

# Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
# them: the reachable positions fall into three families by what the pair has done: A, neither has
# moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
# one does. With k pairs there are 3^k families, each started from the ones a step before it.
const MAX_PAIRS = 3

# A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
# squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
type Family = object
  wp: uint64
  bp: uint64
  wall: uint64
  wKing: uint64
  bKing: uint64
  wTake: uint64
  bTake: uint64
  wBish: uint64
  bBish: uint64
  wCone: uint64
  bCone: uint64
  wFixed: uint64
  bFixed: uint64

# lockLevel on a family, in place.
proc familyLevel(c: Census, g: var Family, frozen: uint64): bool =
  let wp = g.wp
  let bp = g.bp
  let wk = c.wk
  let bk = c.bk
  let wall = g.wall or frozen
  let whiteFrozen = frozen == wk
  let blackFrozen = frozen == bk
  let nearWhite = (if whiteFrozen: zone(wk) else: 0'u64)
  let nearBlack = (if blackFrozen: zone(bk) else: 0'u64)
  if pawnsBreak(fillNorth(wp, not ((bp and (not g.wTake)) or wall)), fillSouth(bp, not ((wp and (not g.bTake)) or wall))):
    return false
  var wFixed = wp
  var bFixed = bp
  var wKing = g.wKing
  var bKing = g.bKing
  var wTake = g.wTake
  var bTake = g.bTake
  var wWall = ALL
  var bWall = ALL
  var changed = true
  while changed:
    let wWallBefore = wWall
    let bWallBefore = bWall
    wWall = (wp and (not bTake)) or wall
    bWall = (bp and (not wTake)) or wall
    let wf = wFixed and wWall and south(bWall or wFixed)
    let bf = bFixed and bWall and north(wWall or bFixed)
    if wWall == wWallBefore and bWall == bWallBefore and wf == wFixed and bf == bFixed:
      break
    var w = wKing
    var b = bKing
    let wOpen = not (wf or sideways(south(bf)) or nearBlack)
    let bOpen = not (bf or sideways(north(wf)) or nearWhite)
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
    if (whiteFrozen and w != wk) or (blackFrozen and b != bk):
      return false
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
  var wBish = g.wBish
  var bBish = g.bBish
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
      return false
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

# A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
# that have not moved; they must be fixed.
proc familyProves(c: Census, g: var Family, frozen: uint64, held: uint64, ask: int): int =
  if not familyLevel(c, g, frozen):
    return 0
  if (held and (not (g.wFixed or g.bFixed))) != 0'u64:
    return 0
  var s: Reach
  s.wCone = g.wCone
  s.bCone = g.bCone
  s.wKing = g.wKing
  s.bKing = g.bKing
  s.wBish = g.wBish
  s.bBish = g.bBish
  s.boxed = 0'u64
  return ask and (not netLeaksTo(c, s, ask))

# The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
const POWER_OF_3: array[4, uint8] = [
  1'u8, 3'u8, 9'u8, 27'u8
]
proc familiesProve(c: Census, first: Family, gaps0: uint64, k: int, frozen: uint64, ask0: int): int =
  var gaps = gaps0
  var ask = ask0
  var sets: array[162, uint64]   # of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
  var gap: array[3, uint64]
  for i in 0 ..< k:
    gap[i] = bit(countTrailingZeroBits(gaps))
    gaps = gaps and (gaps - 1'u64)
  sets[0] = first.wKing
  sets[1] = first.bKing
  sets[2] = first.wTake
  sets[3] = first.bTake
  sets[4] = first.wBish
  sets[5] = first.bBish
  for f in 1 ..< POWER_OF_3[k].int:
    if ask == 0:
      return 0
    var g: Family
    g.wp = c.wp
    g.bp = c.bp
    g.wall = 0'u64
    g.wKing = 0'u64
    g.bKing = 0'u64
    g.wTake = 0'u64
    g.bTake = 0'u64
    g.wBish = 0'u64
    g.bBish = 0'u64
    var held = 0'u64
    var rest = f
    for i2 in 0 ..< k:
      let state = rest mod 3
      let pawn = (if state == 1: south(gap[i2]) else: north(gap[i2]))
      rest = rest div 3
      if state == 0:
        g.wall = g.wall or gap[i2]
        held = held or south(gap[i2]) or north(gap[i2])
        continue
      if state == 1:
        g.wp = (g.wp and (not pawn)) or gap[i2]
      else:
        g.bp = (g.bp and (not pawn)) or gap[i2]
      let source = 6 * (f - state * POWER_OF_3[i2].int)
      g.wKing = g.wKing or (sets[source] and (not gap[i2]))
      g.bKing = g.bKing or (sets[source + 1] and (not gap[i2]))
      g.wTake = g.wTake or sets[source + 2]
      g.bTake = g.bTake or sets[source + 3]
      g.wBish = g.wBish or (sets[source + 4] and (not gap[i2]))
      g.bBish = g.bBish or (sets[source + 5] and (not gap[i2]))
    ask = familyProves(c, g, frozen, held, ask)
    sets[6 * f] = g.wKing
    sets[6 * f + 1] = g.bKing
    sets[6 * f + 2] = g.wTake
    sets[6 * f + 3] = g.bTake
    sets[6 * f + 4] = g.wBish
    sets[6 * f + 5] = g.bBish
  return ask

# A level with open pairs: the families first, then the level itself for the sides family A did not leak
# to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
proc pairsLevel(c: Census, gaps: uint64, k: int, frozen: uint64, ask: int): int =
  var rest = ask
  var proven = 0
  var s: Reach
  if k <= MAX_PAIRS:
    var g: Family
    g.wp = c.wp
    g.bp = c.bp
    g.wall = gaps
    g.wKing = c.wk
    g.bKing = c.bk
    g.wTake = c.wk
    g.bTake = c.bk
    g.wBish = c.wb
    g.bBish = c.bb
    if not familyLevel(c, g, frozen):
      return 0
    s.wCone = g.wCone
    s.bCone = g.bCone
    s.wKing = g.wKing
    s.bKing = g.bKing
    s.wBish = g.wBish
    s.bBish = g.bBish
    s.boxed = 0'u64
    if ((south(gaps) or north(gaps)) and (not (g.wFixed or g.bFixed))) == 0'u64:
      rest = ask and (not netLeaksTo(c, s, ask))
      if rest != 0:
        proven = familiesProve(c, g, gaps, k, frozen, rest)
    rest = rest and (not proven)
  if rest != 0 and lockLevel(c, frozen, s):
    proven = proven or (rest and (not netLeaksTo(c, s, rest)))
  return proven

# Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
# another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
# it only stands in the way.
type Boxes = object
  wx: uint64
  bx: uint64
  wSteps: uint64
  bSteps: uint64
  wkHolds: bool
  bkHolds: bool

# The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
proc boxedSteps(knights0: uint64, rooks: uint64, queens: uint64, own: uint64): uint64 =
  var knights = knights0
  let straight = rooks or queens
  var steps = sideways(straight) or north(straight) or south(straight) or diagonal(queens)
  if (steps and (not own)) != 0'u64:
    return 0'u64
  while knights != 0'u64:
    steps = steps or knightFrom[countTrailingZeroBits(knights)]
    knights = knights and (knights - 1'u64)
  return (if (steps and (not own)) != 0'u64: 0'u64 else: steps)

# Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
# and out of the enemy king's and bishops' reach.
proc stillBishops(b: uint64, held: uint64, enemyReach: uint64): uint64 =
  var still = b and (not enemyReach)
  var last = 0'u64
  while still != last:
    var m = still
    last = still
    while m != 0'u64:
      let one = bit(countTrailingZeroBits(m))
      m = m and (m - 1'u64)
      if (diagonal(one) and (not (held or last))) != 0'u64:
        still = still and (not one)
  return still

# One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
proc boxedLevel(c: Census, x: Boxes, frozen: uint64, into: var Reach): bool =
  let wp = c.wp
  let bp = c.bp
  let wk = c.wk
  let bk = c.bk
  let wx = x.wx
  let bx = x.bx
  let whiteFrozen = frozen == wk
  let blackFrozen = frozen == bk
  let nearWhite = (if whiteFrozen: zone(wk) else: 0'u64)
  let nearBlack = (if blackFrozen: zone(bk) else: 0'u64)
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
  while changed:
    let wBoxed = wx and (not (bKing or bBish))
    let bBoxed = bx and (not (wKing or wBish))
    let walls = frozen or wBoxed or bBoxed
    let wWall = (wp and (not bTake)) or walls
    let bWall = (bp and (not wTake)) or walls
    let wf = wFixed and wWall and south(bWall or wFixed)
    let bf = bFixed and bWall and north(wWall or bFixed)
    let wc = fillNorth(wCone, not bWall)
    let bc = fillSouth(bCone, not wWall)
    let wStill = stillBishops(c.wb, wf or wBoxed, bKing or bBish)
    let bStill = stillBishops(c.bb, bf or bBoxed, wKing or wBish)
    var w = wKing
    var b = bKing
    var wb = wBish
    var bb = bBish
    let open = not (wf or bf)
    let wOpen = not (wf or sideways(south(bf)) or nearBlack or wBoxed or wStill)
    let bOpen = not (bf or sideways(north(wf)) or nearWhite or bBoxed or bStill)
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
    # and both sides' bishops
    let openEast = open and (not FILE_A)
    let openWest = open and (not FILE_H)
    var wbSeen = 0'u64
    var bbSeen = 0'u64
    while ((wb xor wbSeen) or (bb xor bbSeen)) != 0'u64:
      var v = (wb shl 8) or (wb shr 8)
      var u = (bb shl 8) or (bb shr 8)
      wbSeen = wb or ((v shl 1) and openEast) or ((v shr 1) and openWest)
      bbSeen = bb or ((u shl 1) and openEast) or ((u shr 1) and openWest)
      v = (wbSeen shl 8) or (wbSeen shr 8)
      u = (bbSeen shl 8) or (bbSeen shr 8)
      wb = wbSeen or ((v shl 1) and openEast) or ((v shr 1) and openWest)
      bb = bbSeen or ((u shl 1) and openEast) or ((u shr 1) and openWest)
    let bt = takesSouth(bTake or b, bWall)
    let wt = takesNorth(wTake or w, wWall)
    changed = wc != wCone or bc != bCone or wf != wFixed or bf != bFixed or w != wKing or b != bKing or wb != wBish or bb != bBish or bt != bTake or wt != wTake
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
  let wLast = wx and (not (bKing or bBish))
  let bLast = bx and (not (wKing or wBish))
  if pawnsBreak(wCone, bCone):
    return false
  if ((north(sideways(wCone)) and bx) or (south(sideways(bCone)) and wx)) != 0'u64:
    return false   # a pawn can take one
  if (whiteFrozen and wKing != wk) or (blackFrozen and bKing != bk):
    return false
  if ((diagonal(wBish) and bCone) or (diagonal(bBish) and wCone)) != 0'u64:
    return false
  # does every step square stay held?
  let wHeld = wFixed or wLast or stillBishops(c.wb, wFixed or wLast, bKing or bBish) or (if whiteFrozen and x.wkHolds: wk else: 0'u64)
  let bHeld = bFixed or bLast or stillBishops(c.bb, bFixed or bLast, wKing or wBish) or (if blackFrozen and x.bkHolds: bk else: 0'u64)
  if ((x.wSteps and (not wHeld)) or (x.bSteps and (not bHeld))) != 0'u64:
    return false
  into.wCone = wCone
  into.bCone = bCone
  into.wKing = wKing
  into.bKing = bKing
  into.wBish = wBish
  into.bBish = bBish
  into.boxed = wx or bx
  return true

# A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
proc rookOrQueenFree(b: openArray[uint64]): bool =
  let w = b[WHITE or ROOK] or b[WHITE or QUEEN]
  let v = b[BLACK or ROOK] or b[BLACK or QUEEN]
  return ((sideways(w) and (not b[WHITE])) or (sideways(v) and (not b[BLACK]))) != 0'u64

# The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
proc boxedTest(b: openArray[uint64], side: int, castling: int, ask: int): int =
  let wk = b[WHITE or KING]
  let bk = b[BLACK or KING]
  let none = 0'u64
  var x: Boxes
  x.wx = b[WHITE or KNIGHT] or b[WHITE or ROOK] or b[WHITE or QUEEN]
  x.bx = b[BLACK or KNIGHT] or b[BLACK or ROOK] or b[BLACK or QUEEN]
  # A frozen king may hold a step only without a castling right left, and not where a castling leaves
  # it beside its rook (the tests are not asked after a castling).
  x.wkHolds = (castling and 3) == 0 and (b[WHITE or ROOK] and (((wk and bit(6)) shr 1) or ((wk and bit(2)) shl 1))) == 0'u64
  x.bkHolds = (castling and 12) == 0 and (b[BLACK or ROOK] and (((bk and bit(62)) shr 1) or ((bk and bit(58)) shl 1))) == 0'u64
  x.wSteps = boxedSteps(b[WHITE or KNIGHT], b[WHITE or ROOK], b[WHITE or QUEEN], b[WHITE] and (not (if x.wkHolds: none else: wk)))
  if x.wx != 0'u64 and x.wSteps == 0'u64:
    return 0
  x.bSteps = boxedSteps(b[BLACK or KNIGHT], b[BLACK or ROOK], b[BLACK or QUEEN], b[BLACK] and (not (if x.bkHolds: none else: bk)))
  if x.bx != 0'u64 and x.bSteps == 0'u64:
    return 0
  var c: Census
  takeCensus(b, side, c)
  let held = c.wp or c.bp or sideways(north(c.wp) or south(c.bp))
  var open = ask
  var s: Reach
  for i in 0 ..< 3:
    if open == 0:
      break
    let frozen = (if i == 0: 0'u64 elif i == 1: wk else: bk)
    let own = (if i == 1: x.wx or c.wb else: x.bx or c.bb)
    if frozen != 0'u64 and (kingFrom[countTrailingZeroBits(frozen)] and (not (held or own))) != 0'u64:
      continue
    if boxedLevel(c, x, frozen, s):
      open = netLeaksTo(c, s, open)
  return ask and (not open)

# The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
# no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
proc materStuck(b: openArray[uint64], flagged: int): bool =
  let mater = flagged xor WHITE
  let white = flagged == WHITE
  let pawns = b[flagged or PAWN]
  let king = b[flagged or KING]
  let enemyPawns = b[mater or PAWN]
  let enemyKing = b[mater or KING]
  let occ = pawns or king or enemyPawns or enemyKing
  let up = ahead(pawns, white)
  let enemyUp = ahead(enemyPawns, not white)
  if (enemyUp and (not occ)) != 0'u64 and (up and (not occ)) != 0'u64:
    return false
  let hits = pawnHits(pawns, white)
  let enemyHits = pawnHits(enemyPawns, not white)
  if (hits and (enemyPawns or enemyKing)) != 0'u64:
    return false   # a capture is left
  let one = up and (not occ)
  let two = ahead(one and (if white: RANK_3 else: RANK_6), white) and (not occ)
  let pushes = one or two
  let near = kingFrom[countTrailingZeroBits(enemyKing)]
  let steps = kingFrom[countTrailingZeroBits(king)] and (not pawns) and (not enemyHits) and (not near)
  let check = (king and enemyHits) != 0'u64
  if check and steps == 0'u64:
    return false   # mated now
  let stays = pushes != 0'u64 and not check   # a pawn moves instead: the king stays
  if steps == 0'u64 and not stays:
    return true   # stalemate now
  var covered = (if stays: kingFrom[countTrailingZeroBits(king)] else: ALL)   # next to the king wherever it goes
  var m = steps
  while m != 0'u64:
    covered = covered and kingFrom[countTrailingZeroBits(m)]
    m = m and (m - 1'u64)
  if (enemyUp and (not (pawns or enemyPawns or enemyKing or (if steps == 0'u64: king else: 0'u64)))) != 0'u64:
    return false   # a pawn may be freed
  if (enemyHits and pawns) != 0'u64:
    return false   # or take one
  let blocked = pawns and ahead(up and occ, not white)   # these pawns keep their attacks
  if (near and (not (enemyPawns or pawnHits(blocked, white) or covered))) != 0'u64:
    return false
  if (pushes and (enemyHits or near)) != 0'u64:
    return false   # a push opens a capture
  return (two and sideways(enemyPawns)) == 0'u64   # no en passant

# The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
# move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
# this one.
proc forcedStep(b: openArray[uint64], side: int, after: var openArray[uint64]): bool =
  let them = side xor WHITE
  let white = side == WHITE
  let king = b[side or KING]
  let own = b[side or PAWN]
  let enemies = b[them or PAWN]
  let checking = pawnHits(king, white) and enemies
  let step = kingFrom[countTrailingZeroBits(king)] and (not own) and (not pawnHits(enemies, not white)) and (not kingFrom[countTrailingZeroBits(b[them or KING])])
  if step == 0'u64 or several(step) or (pawnHits(checking, not white) and own) != 0'u64:
    return false
  for i in 0 ..< 16:
    after[i] = b[i]
  after[side or KING] = step
  after[side] = (b[side] and (not king)) or step
  after[them or PAWN] = enemies and (not step)
  after[them] = b[them] and (not step)
  return true

# One level: of the sides in open, those it leaves open.
proc oneLevel(c: Census, gaps: uint64, frozen: uint64, open: int): int {.inline.} =
  if gaps != 0'u64:
    return open and (not pairsLevel(c, gaps, countSetBits(gaps), frozen, open))
  var s: Reach
  if not lockLevel(c, frozen, s):
    return open
  return netLeaksTo(c, s, open)

# The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
# frozen at first, then White's, then Black's.
proc simpleTest(b: openArray[uint64], side: int, ask: int): int =
  var c: Census
  takeCensus(b, side, c)
  let gaps = north(c.wp) and south(c.bp) and (not (c.wp or c.bp))
  var open = oneLevel(c, gaps, 0'u64, ask)
  if open != 0:
    let held = c.wp or c.bp or sideways(north(c.wp) or south(c.bp))
    if (kingFrom[countTrailingZeroBits(c.wk)] and (not held)) == 0'u64:
      open = oneLevel(c, gaps, c.wk, open)
    if open != 0 and (kingFrom[countTrailingZeroBits(c.bk)] and (not held)) == 0'u64:
      open = oneLevel(c, gaps, c.bk, open)
    if (open and askBit(side)) != 0 and (c.wb or c.bb) == 0'u64 and materStuck(b, side):
      open = open and (not askBit(side))
  return ask and (not open)

# The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
proc lockBoard(b: openArray[uint64], side: int, castling: int, ask: int): int =
  let bishops = b[WHITE or BISHOP] or b[BLACK or BISHOP]
  let simple = b[WHITE or PAWN] or b[BLACK or PAWN] or b[WHITE or KING] or b[BLACK or KING] or bishops
  if (b[WHITE] or b[BLACK]) != simple:
    return (if rookOrQueenFree(b): 0 else: boxedTest(b, side, castling, ask))
  if bishops == 0'u64 and (pawnHits(b[side or KING], side == WHITE) and b[(side xor WHITE) or PAWN]) != 0'u64:
    var after: array[16, uint64]
    if forcedStep(b, side, after):
      return simpleTest(after, side xor WHITE, ask)
  return simpleTest(b, side, ask)

# ==== 6. The stuck mater and the stalemated side, move by move ====

# With the side asked about to move and a mater of a king and pawns: does every legal move of that side
# leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
# mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
# whatever the mater plays, the side asked about (a king and pawns) is stalemated.

# Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
# behind a double step just made (64: none). An en passant capture counts even where a pin along
# the rank forbids it, so "none" is always right.
proc canMove(b: openArray[uint64], mover: int, enPassant: int): bool =
  let other = mover xor WHITE
  let white = mover == WHITE
  var pawns = b[mover or PAWN]
  let king = b[mover or KING]
  let occ = b[WHITE] or b[BLACK]
  let k = countTrailingZeroBits(king)
  let steps = kingFrom[k] and (not b[mover])
  if steps != 0'u64 and (steps and (not attacksOf(b, other, occ and (not king)))) != 0'u64:
    return true
  if pawns == 0'u64:
    return false
  let bishops = b[other or BISHOP] or b[other or QUEEN]
  let rooks = b[other or ROOK] or b[other or QUEEN]
  let checking = (pawnHits(king, white) and b[other or PAWN]) or (knightFrom[k] and b[other or KNIGHT]) or slidersOn(k, occ, bishops, rooks)
  if several(checking):
    return false
  let evade = (if checking == 0'u64: ALL else: squaresBetween(k, countTrailingZeroBits(checking)) or checking)
  var pinned = 0'u64
  var snipers = snipersOn(k, bishops, rooks)
  while snipers != 0'u64:
    let onLine = squaresBetween(k, countTrailingZeroBits(snipers)) and occ
    snipers = snipers and (snipers - 1'u64)
    if onLine != 0'u64 and not several(onLine):
      pinned = pinned or (onLine and pawns)
  let passant = (if enPassant < 64: bit(enPassant) else: 0'u64)
  while pawns != 0'u64:
    let source = countTrailingZeroBits(pawns)
    let pawn = bit(source)
    let one = ahead(pawn, white) and (not occ)
    let two = ahead(one and (if white: RANK_3 else: RANK_6), white) and (not occ)
    let hits = pawnHits(pawn, white)
    let line = (if (pinned and pawn) != 0'u64: lineThrough(k, source) else: ALL)
    let capture = hits and passant and line
    pawns = pawns and (pawns - 1'u64)
    if ((one or two or (hits and b[other])) and line and evade) != 0'u64:
      return true
    # an en passant capture answers the check of the pawn it takes too
    if capture != 0'u64 and (checking == 0'u64 or ((ahead(capture, not white) and checking) or (evade and capture)) != 0'u64):
      return true
  return false

# After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
# a legal move? With quiet, a move that gives check counts as one that leaves it a move.
proc leavesAMove(b: openArray[uint64], side: int, source: int, to: int, kind: int, now: int, two: bool, enPassant: bool, quiet: bool): bool =
  let mater = side xor WHITE
  var after: array[16, uint64]
  let t = bit(to)
  let taken = (if enPassant: ahead(t, mater == WHITE) else: t and b[mater])
  for i in 0 ..< 16:
    after[i] = b[i]
  after[side or kind] = after[side or kind] xor bit(source)
  after[side] = after[side] xor (bit(source) or t)
  after[mater or PAWN] = after[mater or PAWN] and (not taken)
  after[mater] = after[mater] and (not taken)
  after[side or now] = after[side or now] or t
  if canMove(after, mater, (if two: (source + to) shr 1 else: 64)):
    return true
  return quiet and (attacksOf(after, side, after[WHITE] or after[BLACK]) and after[mater or KING]) != 0'u64

# Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
# quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
# (false) with a castling right of side's, or where no single move can mend what is open.
const PIECE_KINDS: array[4, uint8] = [
  KNIGHT.uint8, BISHOP.uint8, ROOK.uint8, QUEEN.uint8
]
proc everyMoveSticks(b: openArray[uint64], side: int, castling: int, enPassant: int, quiet: bool, noneIsRight: bool): bool =
  let mater = side xor WHITE
  let white = side == WHITE
  let enemyPawns = b[mater or PAWN]
  let enemyKing = b[mater or KING]
  let own = b[side]
  let king = b[side or KING]
  let occ = b[WHITE] or b[BLACK]
  if b[mater] != (enemyPawns or enemyKing):
    return false
  if (castling and (if white: 3 else: 12)) != 0:
    return false
  let enemyHits = pawnHits(enemyPawns, not white)
  if not quiet and (several(ahead(enemyPawns, not white) and (not occ)) or several(enemyHits and own)):
    return false
  let checking = pawnHits(king, white) and enemyPawns
  let check = checking != 0'u64
  let twice = several(checking)
  var any = false
  if twice and not quiet:
    return false
  let allowed = (if not check: ALL elif twice: 0'u64 else: checking)   # in check: the king's steps, and taking the checking pawn
  let k = countTrailingZeroBits(king)
  var targets = kingFrom[k] and (not own) and (not enemyHits) and (not kingFrom[countTrailingZeroBits(enemyKing)])
  while targets != 0'u64:
    any = true
    if leavesAMove(b, side, k, countTrailingZeroBits(targets), KING, KING, false, false, quiet):
      return false
    targets = targets and (targets - 1'u64)
  for i in 0 ..< 4:
    let kind = PIECE_KINDS[i].int
    var pieces = b[side or kind]
    while pieces != 0'u64:
      let source = countTrailingZeroBits(pieces)
      pieces = pieces and (pieces - 1'u64)
      targets = 0'u64
      if kind == KNIGHT:
        targets = knightFrom[source]
      if kind == BISHOP or kind == QUEEN:
        targets = targets or bishopFrom(source, occ)
      if kind == ROOK or kind == QUEEN:
        targets = targets or rookFrom(source, occ)
      targets = targets and (not own) and allowed
      while targets != 0'u64:
        any = true
        if leavesAMove(b, side, source, countTrailingZeroBits(targets), kind, kind, false, false, quiet):
          return false
        targets = targets and (targets - 1'u64)
  var passant = (if enPassant == NO_SQUARE: 0'u64 else: bit(enPassant))
  var pawns = b[side or PAWN]
  if check and (twice or (ahead(passant, not white) and checking) == 0'u64):
    passant = 0'u64
  while pawns != 0'u64:
    let source = countTrailingZeroBits(pawns)
    let hits = pawnHits(bit(source), white)
    let one = (if check: 0'u64 else: ahead(bit(source), white) and (not occ))
    let two = ahead(one and (if white: RANK_3 else: RANK_6), white) and (not occ)
    pawns = pawns and (pawns - 1'u64)
    targets = one or two or (hits and b[mater] and allowed) or (hits and passant)
    while targets != 0'u64:
      let to = countTrailingZeroBits(targets)
      any = true
      targets = targets and (targets - 1'u64)
      if to < 8 or to > 55:
        for i2 in 0 ..< 4:
          if leavesAMove(b, side, source, to, PAWN, PIECE_KINDS[i2].int, false, false, quiet):
            return false
      elif leavesAMove(b, side, source, to, PAWN, PAWN, (two and bit(to)) != 0'u64, (hits and passant and bit(to)) != 0'u64, quiet):
        return false
  return any or (if quiet: noneIsRight else: not check)

# The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
# has none or more than one.
proc onlyMove(b: openArray[uint64], side: int): int =
  let other = side xor WHITE
  var move = -1
  let white = side == WHITE
  var pawns = b[side or PAWN]
  let king = b[side or KING]
  let occ = b[WHITE] or b[BLACK]
  let k = countTrailingZeroBits(king)
  var steps = kingFrom[k] and (not b[side])
  if steps != 0'u64:
    steps = steps and (not attacksOf(b, other, occ and (not king)))
  if several(steps):
    return -1
  if steps != 0'u64:
    move = k or (countTrailingZeroBits(steps) shl 6)
  let bishops = b[other or BISHOP] or b[other or QUEEN]
  let rooks = b[other or ROOK] or b[other or QUEEN]
  let checking = (pawnHits(king, white) and b[other or PAWN]) or (knightFrom[k] and b[other or KNIGHT]) or slidersOn(k, occ, bishops, rooks)
  if several(checking):
    return move
  let evade = (if checking == 0'u64: ALL else: squaresBetween(k, countTrailingZeroBits(checking)) or checking)
  var pinned = 0'u64
  var snipers = snipersOn(k, bishops, rooks)
  while snipers != 0'u64:
    let onLine = squaresBetween(k, countTrailingZeroBits(snipers)) and occ
    snipers = snipers and (snipers - 1'u64)
    if onLine != 0'u64 and not several(onLine):
      pinned = pinned or (onLine and pawns)
  while pawns != 0'u64:
    let source = countTrailingZeroBits(pawns)
    let pawn = bit(source)
    let one = ahead(pawn, white) and (not occ)
    let two = ahead(one and (if white: RANK_3 else: RANK_6), white) and (not occ)
    var targets = (one or two or (pawnHits(pawn, white) and b[other])) and evade
    pawns = pawns and (pawns - 1'u64)
    if (pinned and pawn) != 0'u64:
      targets = targets and lineThrough(k, source)
    if targets == 0'u64:
      continue
    if move >= 0 or several(targets) or (targets and (RANK_1 or RANK_8)) != 0'u64:
      return -1   # a promotion is four moves
    move = source or (countTrailingZeroBits(targets) shl 6)
  return move

# The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
# moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
# en passant right.
proc stalematedOn(b: openArray[uint64], side: int, castling: int, flagged: int): bool =
  let mater = flagged xor WHITE
  if b[flagged] != (b[flagged or PAWN] or b[flagged or KING]):
    return false
  if (b[mater or KNIGHT] or b[mater or ROOK] or b[mater or QUEEN]) != 0'u64:
    return false
  if side == mater:
    return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false)
  let move = onlyMove(b, flagged)
  if move < 0:
    return false
  let source = move and 63
  let to = move shr 6
  let f = bit(source)
  let t = bit(to)
  var after: array[16, uint64]
  for i in 0 ..< 16:
    after[i] = b[i]
  after[mater or PAWN] = after[mater or PAWN] and (not t)
  after[mater or BISHOP] = after[mater or BISHOP] and (not t)
  after[mater] = after[mater] and (not t)
  after[flagged or (if (b[flagged or KING] and f) != 0'u64: KING else: PAWN)] = after[flagged or (if (b[flagged or KING] and f) != 0'u64: KING else: PAWN)] xor (f or t)
  after[flagged] = after[flagged] xor (f or t)
  let two = (b[flagged or PAWN] and f) != 0'u64 and (to == source + 16 or source == to + 16)
  return everyMoveSticks(after, mater, castling, (if two: (source + to) shr 1 else: NO_SQUARE), true, true)

# ==== 7. The answers ====

# No game reaches a board without both kings, or with the two side by side.
proc kingsStand(p: Pieces): bool =
  if p.whiteKing == 0'u64 or p.blackKing == 0'u64 or several(p.whiteKing) or several(p.blackKing):
    return false
  return (zone(p.whiteKing) and p.blackKing) == 0'u64

# The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
proc writeBoards(p: Pieces, b: var openArray[uint64]) =
  b[WHITE or PAWN] = p.whitePawns
  b[BLACK or PAWN] = p.blackPawns
  b[WHITE or KING] = p.whiteKing
  b[BLACK or KING] = p.blackKing
  b[WHITE or BISHOP] = p.whiteBishops
  b[BLACK or BISHOP] = p.blackBishops
  b[WHITE or KNIGHT] = p.whiteKnights
  b[BLACK or KNIGHT] = p.blackKnights
  b[WHITE or ROOK] = p.whiteRooks
  b[BLACK or ROOK] = p.blackRooks
  b[WHITE or QUEEN] = p.whiteQueens
  b[BLACK or QUEEN] = p.blackQueens
  b[WHITE] = p.whitePawns or p.whiteKing or p.whiteBishops or p.whiteKnights or p.whiteRooks or p.whiteQueens
  b[BLACK] = p.blackPawns or p.blackKing or p.blackBishops or p.blackKnights or p.blackRooks or p.blackQueens

# Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
# stalemated flagged side.
proc provenSides(p: Pieces, ask: int, locks: bool, stalemates: bool): int =
  if p.enPassant or not kingsStand(p):
    return 0
  var b: array[16, uint64]
  writeBoards(p, b)
  let side = (if p.whiteToMove: WHITE else: BLACK)
  let castling = (if p.whiteCastles: 3 else: 0) or (if p.blackCastles: 12 else: 0)
  var proven = (if locks: lockBoard(b, side, castling, ask) else: 0)
  if stalemates:
    if (ask and (not proven) and ASK_WHITE) != 0 and stalematedOn(b, side, castling, WHITE):
      proven = proven or ASK_WHITE
    if (ask and (not proven) and ASK_BLACK) != 0 and stalematedOn(b, side, castling, BLACK):
      proven = proven or ASK_BLACK
  return proven

# Can White (white = true) or Black never be mated, by the lock detector?
proc cannotBeMated*(p: Pieces, white: bool): bool =
  return provenSides(p, (if white: ASK_WHITE else: ASK_BLACK), true, true) != 0

# Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
proc neverMated*(p: Pieces): int =
  return provenSides(p, ASK_BOTH, true, true)

# Its two halves, for a program that asks them at different times: the lock, and the last rule, the
# stalemated flagged side.
proc locked*(p: Pieces, white: bool): bool =
  return provenSides(p, (if white: ASK_WHITE else: ASK_BLACK), true, false) != 0

proc stalematedFlagged*(p: Pieces, white: bool): bool =
  return provenSides(p, (if white: ASK_WHITE else: ASK_BLACK), false, true) != 0

# ==== 8. A FEN's pieces ====

# The first byte of the text's next field from i on: past what is left of this one, and the spaces.
proc nextField(text: openArray[uint8], n: int, i0: int): int =
  var i = i0
  while i < n and text[i].int != 32:
    inc i
  while i < n and text[i].int == 32:
    inc i
  return i

# A letter of the castling field: does it name a right whose king and rook stand in place?
proc rightStands(p: Pieces, c: int, white: bool): bool =
  let king = (if white: p.whiteKing and RANK_1 else: p.blackKing and RANK_8)
  var rooks = (if white: p.whiteRooks and RANK_1 else: p.blackRooks and RANK_8)
  if king == 0'u64:
    return false
  let up = (if white: c else: c - 32)
  let kingFile = countTrailingZeroBits(king) and 7
  while rooks != 0'u64:
    let file = countTrailingZeroBits(rooks) and 7
    rooks = rooks and (rooks - 1'u64)
    if up == 75 and file > kingFile:
      return true
    if up == 81 and file < kingFile:
      return true
    if up != 75 and up != 81 and file == up - 65 and file != kingFile:
      return true
  return false

# For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
# 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
const FEN_MAN: array[128, uint8] = [
  11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8,
  11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8,
  11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8,
  11'u8, 12'u8, 28'u8, 44'u8, 60'u8, 76'u8, 92'u8, 108'u8, 124'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8,
  11'u8, 11'u8, 4'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 2'u8, 11'u8, 11'u8, 6'u8, 11'u8,
  0'u8, 10'u8, 8'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8,
  11'u8, 11'u8, 5'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 3'u8, 11'u8, 11'u8, 7'u8, 11'u8,
  1'u8, 11'u8, 9'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8, 11'u8
]

# The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
proc readBoard(p: var Pieces, text: openArray[uint8], n: int): int =
  var sets: array[13, uint64]
  var i = 0
  var sq = 56
  var finish = 64
  for k in 0 ..< 13:
    sets[k] = 0'u64
  while i < n and text[i].int != 32:
    let c = text[i].int
    inc i
    if c == 47:
      finish -= 8
      sq = finish - 8
      if finish == 0:
        break
      continue
    let man = (if c < 128: FEN_MAN[c].int else: 11)
    if sq < finish:
      sets[man and 15] = sets[man and 15] or bit(sq)
    sq += (man shr 4) + 1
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

# The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
# a pawn can capture onto it.
proc readFields(p: var Pieces, text: openArray[uint8], n: int, source: int) =
  let white = source >= n or text[source].int != 98
  var i = nextField(text, n, source)
  p.whiteToMove = white
  while i < n and text[i].int != 32:
    let c = text[i].int
    inc i
    if c >= 65 and c <= 90 and rightStands(p, c, true):
      p.whiteCastles = true
    if c >= 97 and c <= 122 and rightStands(p, c, false):
      p.blackCastles = true
  i = nextField(text, n, i)
  if i + 1 >= n:
    return
  let targetFile = text[i].int - 97
  let targetRank = text[i + 1].int - 49
  if targetFile < 0 or targetFile > 7 or targetRank < 0 or targetRank > 7:
    return
  let target = bit(8 * targetRank + targetFile)
  p.enPassant = (if white: sideways(south(target)) and p.whitePawns else: sideways(north(target)) and p.blackPawns) != 0'u64

proc readPieces(p: var Pieces, text: openArray[uint8], n: int) =
  let source = readBoard(p, text, n)
  readFields(p, text, n, source)

proc fromFen*(fen: string): Pieces =
  ## The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
  readPieces(result, fen.toOpenArrayByte(0, fen.high), fen.len)
