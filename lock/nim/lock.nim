# Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
# and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
# a1, bit 1 = b1, ..., bit 63 = h8.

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
  others*: uint64   # knights, rooks and queens of both sides
  enPassant*: bool   # the side to move can capture en passant

# ==== 2. Bitboards ====

const ALL = 0xFFFFFFFFFFFFFFFF'u64
const FILE_A = 0x0101010101010101'u64
const FILE_H = 0x8080808080808080'u64
const RANK_1 = 0xFF'u64
const RANK_8 = 0xFF00000000000000'u64
const DARK_SQUARES = 0xAA55AA55AA55AA55'u64   # a1 is dark
proc bit(sq: int): uint64 {.inline.} =
  return uint64(1) shl sq

proc several(w: uint64): bool {.inline.} =
  return (w and (w - 1'u64)) != 0'u64

# The two squares beside every square of the set.
proc sideways(w: uint64): uint64 {.inline.} =
  return ((w shl 1) and (not FILE_A)) or ((w shr 1) and (not FILE_H))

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

# ==== 3. The static tests: the sides that can never be mated ====

# The side asked about is the one that is to be proven unable to be mated (the flagged side); the
# other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
# these bits.
const ASK_WHITE = 1
const ASK_BLACK = 2
const ASK_BOTH = 3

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

# ==== 4. The answers ====

# No game reaches a board without both kings, or with the two side by side.
proc kingsStand(p: Pieces): bool =
  if p.whiteKing == 0'u64 or p.blackKing == 0'u64 or several(p.whiteKing) or several(p.blackKing):
    return false
  return (zone(p.whiteKing) and p.blackKing) == 0'u64

# Of the sides in ask, those the lock proves.
proc provenSides(p: Pieces, ask: int): int =
  if p.others != 0'u64 or p.enPassant or not kingsStand(p):
    return 0
  var c: Census
  c.wp = p.whitePawns
  c.bp = p.blackPawns
  c.wk = p.whiteKing
  c.bk = p.blackKing
  c.wb = p.whiteBishops
  c.bb = p.blackBishops
  c.wTwin = twinSquares(c.wb)
  c.bTwin = twinSquares(c.bb)
  return lockCensus(c, ask)

# Can White (white = true) or Black never be mated, by the lock detector?
proc cannotBeMated*(p: Pieces, white: bool): bool =
  return provenSides(p, (if white: ASK_WHITE else: ASK_BLACK)) != 0

# Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
proc neverMated*(p: Pieces): int =
  return provenSides(p, ASK_BOTH)

# ==== 5. A FEN's pieces ====

# The first byte of the text's next field from i on: past what is left of this one, and the spaces.
proc nextField(text: openArray[uint8], n: int, i0: int): int =
  var i = i0
  while i < n and text[i].int != 32:
    inc i
  while i < n and text[i].int == 32:
    inc i
  return i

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
  p.others = sets[6] or sets[7] or sets[8] or sets[9] or sets[10] or sets[11]
  return nextField(text, n, i)

# The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
# a pawn can capture onto it.
proc readFields(p: var Pieces, text: openArray[uint8], n: int, source: int) =
  let white = source >= n or text[source].int != 98
  var i = nextField(text, n, source)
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
