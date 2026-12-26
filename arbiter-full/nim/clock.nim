## Mateless's clock bound, in its simplest form.
##
## Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
## Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
## how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
## first, and the search (arbiter.nim) need not look at that position's moves.
##
## The answer is a lower bound: it never says "too late" of something that can come in time. Every
## man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
##
##   a mate       on some square the king can walk to, one man checks it and the men of the other side
##                together cover every flight the pawns leave open, or a man of its own stands
##                there. Each of them walks to the square it covers its share from.
##   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
##   a pawn move  at once, or once the man in front of the pawn has stepped aside.
##
## The two sides move in turns and either may wait, so the plies follow from the moves each side
## needs.
##
## Squares: a1 = 0, b1 = 1, ..., h8 = 63.

import std/[algorithm, sequtils, strutils, tables]

type
  Square = range[0..63]
  Squares = set[Square]
  Man = tuple[letter: char, square: int]
  Help = tuple[moves: int, covers: set[0..8]]   # a way for a man to help in a net: the moves it takes, and the squares
                                                # of the net it then covers, by number
  Step = tuple[file, rank: int]

  Clock* = object
    ## The clock bound for one side, on boards with these pawns and these men.
    white: bool                                 # the side asked about
    pawns: array[64, char]                      # the board with nothing but its pawns
    guarded: array[bool, Squares]               # the squares the pawns of White (true) and Black attack
    counts: set[char]                           # the men whose capture may leave a mate possible
    distances: Table[Man, array[64, int]]       # what is worked out once, when asked
    helps: Table[(Man, int), seq[Help]]

const
  far = 99         # the moves to a square a man never reaches
  exactMen = 4     # with more men than this, the cover of a net is counted roughly

  knightSteps: seq[Step] = @[(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
  rookSteps: seq[Step] = @[(1, 0), (0, 1), (-1, 0), (0, -1)]
  bishopSteps: seq[Step] = @[(1, 1), (-1, 1), (-1, -1), (1, -1)]
  kingSteps: seq[Step] = rookSteps & bishopSteps

proc isWhite(man: char): bool = man in 'A'..'Z'
proc isOwn(man: char, white: bool): bool = (if white: man.isWhite else: man in 'a'..'z')
proc kind(man: char): char = toLowerAscii(man)
proc onBoard(file, rank: int): bool = file in 0..7 and rank in 0..7

proc beside(sq: int): Squares =
  ## The squares a king's step from sq.
  for (df, dr) in kingSteps:
    if onBoard(sq mod 8 + df, sq div 8 + dr): result.incl Square(sq + 8 * dr + df)

proc leavesAMate(men: openArray[char], white: bool): bool =
  ## A capture does not count when it leaves the other side a bare king, or one knight or bishop
  ## against a bare king. men: those left after it.
  let left = men.filterIt(it notin {'.', 'K', 'k'})
  let others = left.filterIt(not it.isOwn(white))
  others.len > 1 or (others.len == 1 and not (others[0].kind in {'n', 'b'} and left.len == 1))

proc newClock*(board: array[64, char], white: bool): Clock =
  ## The bound for the side asked about, White (white = true) or Black.
  result.white = white
  for sq, man in board:
    result.pawns[sq] = if man.kind == 'p': man else: '.'
    if man.kind != 'p': continue
    let rank = sq div 8 + (if man.isWhite: 1 else: -1)
    for file in [sq mod 8 - 1, sq mod 8 + 1]:
      if onBoard(file, rank): result.guarded[man.isWhite].incl Square(8 * rank + file)
  for man in "PNBRQpnbrq":
    var men = @board
    if man notin men: continue
    men.del men.find(man)
    if leavesAMate(men, white): result.counts.incl man

proc attacks(c: Clock, man: char, src: int): Squares =
  ## The squares a man attacks: up to the first pawn, which it attacks too.
  let steps = case man.kind
    of 'n': knightSteps
    of 'r': rookSteps
    of 'b': bishopSteps
    else: kingSteps
  for (df, dr) in steps:
    var (f, r) = (src mod 8 + df, src div 8 + dr)
    while onBoard(f, r):
      result.incl Square(8 * r + f)
      if man.kind in {'n', 'k'} or c.pawns[8 * r + f] != '.': break
      f += df
      r += dr

proc distancesOf(c: var Clock, man: Man): array[64, int] =
  ## The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
  ## attacks.
  if man in c.distances: return c.distances[man]
  let closed = if man.letter.kind == 'k': c.guarded[not man.letter.isWhite] else: {}
  for d in result.mitems: d = far
  result[man.square] = 0
  var queue = @[man.square]
  var i = 0
  while i < queue.len:
    for to in c.attacks(man.letter, queue[i]) - closed:
      if c.pawns[to] == '.' and result[to] == far:
        result[to] = result[queue[i]] + 1
        queue.add to
    inc i
  c.distances[man] = result

proc line(moves, others: int, first: bool): int =
  ## The plies until one side has made `moves` moves, the last of them ending the line, and the other
  ## side `others` before it; first: the side that ends the line is to move.
  if first: 2 * max(moves, others + 1) - 1 else: 2 * max(moves, others)

# ---- A capture or a pawn move ----

proc pawnExit(c: Clock, board: array[64, char], sq: int, first: bool, plies: int): bool =
  ## Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move.
  let white = board[sq].isWhite
  let ahead = if white: sq + 8 else: sq - 8
  let soonest = if first: 2 else: 1
  if c.pawns[ahead] == '.' and (if board[ahead] == '.': soonest else: 2) <= plies: return true
  for df in [-1, 1]:
    if not onBoard(sq mod 8 + df, 0): continue
    let taken = c.pawns[ahead + df]
    if taken.isOwn(not white) and taken in c.counts and soonest <= plies: return true

proc exitInTime(c: var Clock, board: array[64, char], men: seq[Man], whiteToMove: bool, plies: int): bool =
  for sq, man in board:
    if man in {'.', 'K', 'k'}: continue
    let byWhite = not man.isWhite   # the side that takes it
    let first = whiteToMove == byWhite
    if man.kind == 'p' and c.pawnExit(board, sq, first, plies): return true
    if man notin c.counts: continue
    let takers = men.filterIt(it.letter.isOwn(byWhite))
    if man.kind == 'p':   # a man takes it
      for taker in takers:
        for to, moves in c.distancesOf(taker):
          if moves != far and line(moves + 1, 0, first) <= plies and Square(sq) in c.attacks(taker.letter, to): return true
      continue
    let own = c.distancesOf((man, sq))
    for taker in takers:   # a man takes it, on the way or on its square
      for to, moves in c.distancesOf(taker):
        if to != taker.square and moves != far and own[to] != far and line(moves, own[to], first) <= plies: return true
    for to in c.guarded[byWhite]:   # a pawn takes it
      if own[to] != far and line(1, own[to], first) <= plies: return true

# ---- A mate ----

proc net(c: Clock, k: int): seq[int] =
  ## The squares of the net round a king on k: k itself, then the flights the pawns leave open.
  result = @[k]
  for to in beside(k) - c.guarded[not c.white]:
    if not c.pawns[to].isOwn(c.white): result.add to

proc helpsOf(c: var Clock, man: Man, k: int): seq[Help] =
  ## The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
  ## nothing more than one before it is left out. A king covers nothing from beside the other king, so
  ## it never gives the check.
  if (man, k) in c.helps: return c.helps[(man, k)]
  let squares = c.net(k)
  let d = c.distancesOf(man)
  let closed = {Square(k)} + (if man.letter.kind == 'k': beside(k) else: {})
  var places = toSeq(0..63).filterIt(d[it] != far and Square(it) notin closed)
  places.sort proc (a, b: int): int = cmp((d[a], a), (d[b], b))
  for to in places:
    let attacked = c.attacks(man.letter, to)
    var covers: set[0..8]
    for i, sq in squares:
      if Square(sq) in attacked: covers.incl range[0..8](i)
    if covers != {} and result.allIt(not (covers <= it.covers)): result.add (d[to], covers)
  c.helps[(man, k)] = result

proc covered(c: var Clock, men: seq[Man], first, k: int, need: set[0..8], moves: int): bool =
  ## Can the men from number `first` on cover the squares `need` of the net round a king on k in so many
  ## moves in all? With more than exactMen men: can each square alone be covered by one of them?
  if need == {}: return true
  if men.len > exactMen:
    var open = need
    for man in men:
      for way in c.helpsOf(man, k):
        if way.moves <= moves: open = open - way.covers
    return open == {}
  if first == men.len: return false
  if c.covered(men, first + 1, k, need, moves): return true   # without the first man
  for way in c.helpsOf(men[first], k):
    if way.moves <= moves and way.covers * need != {} and
        c.covered(men, first + 1, k, need - way.covers, moves - way.moves): return true

proc closes(c: var Clock, men, own: seq[Man], first, k: int, need: set[0..8], kingMoves, moves: int): bool =
  ## Can the net round a king on k close, `need` still open: men of the king's own side (own, from number
  ## `first` on) may each stand on a flight, with kingMoves moves left between them and the king; the
  ## other side has `moves`.
  if first == own.len: return c.covered(men, 0, k, need, moves)
  if c.closes(men, own, first + 1, k, need, kingMoves, moves): return true
  let d = c.distancesOf(own[first])
  let squares = c.net(k)
  for i in need - {range[0..8](0)}:
    let moved = d[squares[i]]
    if moved <= kingMoves and c.closes(men, own, first + 1, k, need - {i}, kingMoves - moved, moves): return true

proc mateInTime(c: var Clock, men: seq[Man], whiteToMove: bool, plies: int): bool =
  let first = whiteToMove != c.white                        # the side that mates is to move
  let moves = (if first: plies + 1 else: plies) div 2       # the moves it has
  let kingMoves = if first: moves - 1 else: moves           # and the other side
  if moves < 1: return false
  let others = men.filterIt(not it.letter.isOwn(c.white))
  let own = men.filterIt(it.letter.isOwn(c.white) and it.letter.kind != 'k')
  let king = men.filterIt(it.letter == (if c.white: 'K' else: 'k'))[0]
  for k, d in c.distancesOf(king):
    if d > kingMoves or Square(k) in c.guarded[not c.white]: continue
    var need: set[0..8]
    for i in 0..c.net(k).high: need.incl range[0..8](i)
    if c.closes(others, own, 0, k, need, kingMoves - d, moves): return true

proc inTime*(c: var Clock, board: array[64, char], whiteToMove: bool, plies: int): bool =
  ## Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
  ## board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
  ## passant capture stands near the move rule: the pawn has just moved.)
  var men: seq[Man]
  for sq, man in board:
    if man notin {'.', 'P', 'p'}: men.add (man, sq)
  c.exitInTime(board, men, whiteToMove, plies) or c.mateInTime(men, whiteToMove, plies)
