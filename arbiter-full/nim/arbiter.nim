## Mateless's arbiter, full version, in its simplest form.
##
## Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
## resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
## when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
## answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
##
##   1. the material test   the other side has too little material to mate at all;
##   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
##                          side runs into a stalemate whatever is played (lock.nim);
##   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
##                          played in all, in a stalemate or in a position that a rung above proves.
##   When the search ends without having met a mate:
##   4. the stuck mater     whatever the side plays, the other side has no legal move;
##   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
##   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
##                          can come before it does (clock.nim).
##
## Sound, not complete: what it proves is certain. What it does not prove stays open: the search
## met a mate (then the side can be mated), or it reached its last ply or its budget (then the
## answer is unknown, and the side's opponent is taken to be able to mate).
##
## A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
## since every later position is reached from this one by legal moves. The game also counts
## repetitions and ends at the move rule and the repetition rule.
##
## Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
## kept from one search to the next. This version leaves all of that out. The answers are the same,
## and so are the numbers of moves the searches play.
##
## Squares: a1 = 0, b1 = 1, ..., h8 = 63.

import std/[algorithm, hashes, options, sequtils, sets, strutils, tables]
import clock, lock

const noSquare* = -1

type
  Board* = array[64, char]    ## the FEN letter of the man on each square, '.' when empty

  Position* = object
    board*: Board
    whiteToMove*: bool
    rooks*: array[4, int]     ## the rooks that may still castle: White's king side and queen side, then Black's
    enPassant*: int           ## the en passant square, only while a legal capture onto it exists
    halfmove*: int            ## plies since the last capture or pawn move

  Move* = object
    src*, dst*: int           ## castling is the king's move onto its own rook
    promotion*: char          ## 'q', 'r', 'b', 'n', or '\0'

  Reason* = enum              ## what a proof rests on, or why there is none
    # proven: by the material test, the lock detector, the Domino search, the stuck mater, the deep
    # search, the rules
    byMaterial = "material", byLock = "lock", byDomino = "domino",
    byStuckMater = "stuck", byDeepSearch = "deep", byRules = "rules",
    # not proven: the search met a mate, its last ply, or ran out of nodes
    metMate = "mate", atHorizon = "horizon", overBudget = "budget"

  Proof* = object
    proven*: bool             ## the side can never be mated
    reason*: Reason
    nodes*: int               ## the moves the searches played

  GameResult* = enum
    ongoing = "ongoing", whiteMates = "white checkmates", blackMates = "black checkmates", stalemate = "stalemate",
    seventyFiveMoves = "75-move rule", fivefold = "fivefold repetition", deadPosition = "dead position",
    whiteOnTime = "white wins on time", blackOnTime = "black wins on time",
    whiteByResignation = "white wins by resignation", blackByResignation = "black wins by resignation",
    drawOnTime = "draw on time", drawOnResignation = "draw on resignation",
    fiftyMoves = "50-move rule", threefold = "threefold repetition"

  Step = tuple[file, rank: int]

const
  dominoPlies = 3
  dominoNodes = 10
  deepPlies = 9
  deepNodes = 5000
  rulePlies = 40   # the move rule is asked about from so many plies before it on
  ruleNodes = 200_000

  knightSteps: seq[Step] = @[(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
  rookSteps: seq[Step] = @[(1, 0), (0, 1), (-1, 0), (0, -1)]
  bishopSteps: seq[Step] = @[(1, 1), (-1, 1), (-1, -1), (1, -1)]
  kingSteps: seq[Step] = rookSteps & bishopSteps

proc steps(kind: char): seq[Step] =   # a rook, a bishop and a queen repeat theirs
  case kind
  of 'n': knightSteps
  of 'r': rookSteps
  of 'b': bishopSteps
  else: kingSteps

# ---- The board ----

proc isOwn(man: char, white: bool): bool = (if white: man in 'A'..'Z' else: man in 'a'..'z')
proc kindOf(man: char): char = toLowerAscii(man)                                       # 'N' and 'n' are both 'n'
proc manOf(kind: char, white: bool): char = (if white: toUpperAscii(kind) else: kind)   # White's 'n' is 'N'

proc at(board: Board, file, rank: int): char =
  ## The man on a file and rank: '.' when the square is empty, ' ' off the board.
  if file in 0..7 and rank in 0..7: board[8 * rank + file] else: ' '

proc countOnDark(board: Board, man: char): int =
  ## The men on dark squares only; a1 is dark.
  for sq in 0..63:
    if board[sq] == man and (sq mod 8 + sq div 8) mod 2 == 0: inc result

proc attacked(board: Board, sq: int, byWhite: bool): bool =
  ## Does a man of White (byWhite = true) or Black attack the square?
  let (file, rank) = (sq mod 8, sq div 8)
  let behind = if byWhite: rank - 1 else: rank + 1   # a white pawn attacks from one rank below
  let pawn = manOf('p', byWhite)
  if board.at(file - 1, behind) == pawn or board.at(file + 1, behind) == pawn: return true
  for (df, dr) in knightSteps:
    if board.at(file + df, rank + dr) == manOf('n', byWhite): return true
  for (df, dr) in kingSteps:
    var (f, r) = (file + df, rank + dr)
    if board.at(f, r) == manOf('k', byWhite): return true
    while board.at(f, r) == '.':
      f += df
      r += dr
    let slider = if df != 0 and dr != 0: 'b' else: 'r'
    if board.at(f, r) in {manOf('q', byWhite), manOf(slider, byWhite)}: return true

proc inCheck(board: Board, white: bool): bool = attacked(board, board.find(manOf('k', white)), not white)

# ---- Moves ----

proc targets(p: Position, src: int): seq[int] =
  ## The squares the man on `src` may move to, before asking whether its king is then in check, from
  ## a1 to h8.
  let (board, white) = (p.board, p.whiteToMove)
  let (file, rank, kind) = (src mod 8, src div 8, kindOf(p.board[src]))
  if kind == 'p':
    let (up, start) = if white: (1, 1) else: (-1, 6)
    if board.at(file, rank + up) == '.':
      result.add src + 8 * up
      if rank == start and board.at(file, rank + 2 * up) == '.': result.add src + 16 * up
    for df in [-1, 1]:
      let (man, dst) = (board.at(file + df, rank + up), src + 8 * up + df)
      if isOwn(man, not white) or (man == '.' and dst == p.enPassant): result.add dst
  else:
    for (df, dr) in steps(kind):
      var (f, r) = (file + df, rank + dr)
      while kind notin {'n', 'k'} and board.at(f, r) == '.':
        result.add 8 * r + f
        f += df
        r += dr
      let man = board.at(f, r)
      if man == '.' or isOwn(man, not white): result.add 8 * r + f
    if kind == 'k':
      for rook in (if white: p.rooks[0..1] else: p.rooks[2..3]):
        if rook != noSquare: result.add rook
  sort result

proc isCastling(p: Position, m: Move): bool =
  kindOf(p.board[m.src]) == 'k' and isOwn(p.board[m.dst], p.whiteToMove)

proc moveMen(p: Position, m: Move): Board =
  ## The board after a move.
  result = p.board
  let (man, first) = (result[m.src], m.src - m.src mod 8)
  if isCastling(p, m):
    let (rook, kingSide) = (result[m.dst], m.dst > m.src)
    result[m.src] = '.'
    result[m.dst] = '.'
    result[first + (if kingSide: 6 else: 2)] = man
    result[first + (if kingSide: 5 else: 3)] = rook
    return
  if kindOf(man) == 'p' and m.src mod 8 != m.dst mod 8 and result[m.dst] == '.':
    result[first + m.dst mod 8] = '.'   # the pawn taken en passant
  result[m.src] = '.'
  result[m.dst] = if m.promotion != '\0': manOf(m.promotion, p.whiteToMove) else: man

proc mayCastle(p: Position, king, rook: int): bool =
  ## May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
  ## else may stand, and the king may not start, pass or land on an attacked square.
  let first = king - king mod 8
  let (kingTo, rookTo) = if rook > king: (first + 6, first + 5) else: (first + 2, first + 3)
  for sq in first..first + 7:
    let kingPath = sq in min(king, kingTo)..max(king, kingTo)
    let rookPath = sq in min(rook, rookTo)..max(rook, rookTo)
    if (kingPath or rookPath) and p.board[sq] != '.' and sq != king and sq != rook: return false
    if kingPath and attacked(p.board, sq, not p.whiteToMove): return false
  true

proc isLegal(p: Position, m: Move): bool =
  if isCastling(p, m) and not mayCastle(p, m.src, m.dst): return false
  not inCheck(moveMen(p, m), p.whiteToMove)

proc legalMoves*(p: Position): seq[Move] =
  ## The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
  for src in 0..63:
    if not isOwn(p.board[src], p.whiteToMove): continue
    for dst in targets(p, src):
      if not isLegal(p, Move(src: src, dst: dst)): continue
      if kindOf(p.board[src]) == 'p' and dst notin 8..55:
        for promotion in "qrbn": result.add Move(src: src, dst: dst, promotion: promotion)
      else:
        result.add Move(src: src, dst: dst)

proc canCaptureEnPassant(p: Position, square: int): bool =
  ## Can the side to move legally capture onto the en passant square?
  let (file, rank) = (square mod 8, if p.whiteToMove: 4 else: 3)   # the rank its pawns capture from
  for df in [-1, 1]:
    if p.board.at(file + df, rank) == manOf('p', p.whiteToMove) and
        isLegal(p, Move(src: 8 * rank + file + df, dst: square)): return true

proc afterMove*(p: Position, m: Move): Position =
  ## The position after a legal move.
  let kind = kindOf(p.board[m.src])
  let capture = p.board[m.dst] != '.' and not isCastling(p, m)
  result = Position(board: moveMen(p, m), whiteToMove: not p.whiteToMove, rooks: p.rooks, enPassant: noSquare,
                    halfmove: if kind == 'p' or capture: 0 else: p.halfmove + 1)
  # A castling right goes when its king moves, or its rook moves or is taken.
  for i, rook in result.rooks.mpairs:
    let kingMoved = kind == 'k' and (i < 2) == p.whiteToMove
    if kingMoved or rook == m.src or rook == m.dst: rook = noSquare
  let passed = (m.src + m.dst) div 2
  if kind == 'p' and abs(m.dst - m.src) == 16 and canCaptureEnPassant(result, passed): result.enPassant = passed

proc perft*(p: Position, depth: int): int =
  ## The number of lines of `depth` legal moves.
  if depth == 0: return 1
  let moves = legalMoves(p)
  if depth == 1: return moves.len
  for m in moves: result += perft(afterMove(p, m), depth - 1)

proc key(p: Position): Position =
  ## The position without its halfmove clock: what makes two positions the same.
  result = p
  result.halfmove = 0

# ---- Reading a FEN ----

proc refuse(why: string) = raise newException(ValueError, why)

proc number(field: string): int =
  ## A field that must be a number or "-": its value (at most 9999), 0 for "-".
  if field == "-": return 0
  if not field.allCharsInSet(Digits): refuse "syntax"
  for c in field: result = min(10 * result + ord(c) - ord('0'), 9999)

proc readCastling(field: string, board: Board): array[4, int] =
  ## The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
  ## rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
  ## stands on another file than the rights before it have given: both colours start alike.
  result = [noSquare, noSquare, noSquare, noSquare]
  var kingFile = noSquare
  var rookFiles = [noSquare, noSquare]   # king side, queen side
  if field == "-": return
  for c in field:
    let (white, letter) = (c.isUpperAscii, kindOf(c))
    let first = if white: 0 else: 56
    let row = board[first..first + 7].join
    let (king, rook) = (row.find(manOf('k', white)), manOf('r', white))
    if king < 0: continue
    let file = case letter
      of 'k': row.rfind(rook)
      of 'q': row.find(rook)
      else: ord(letter) - ord('a')
    if file < 0 or row[file] != rook: continue
    if (letter == 'k' and file < king) or (letter == 'q' and file > king): continue
    let side = if file > king: 0 else: 1
    if kingFile != noSquare and kingFile != king: continue
    if rookFiles[side] != noSquare and rookFiles[side] != file: continue
    kingFile = king
    rookFiles[side] = file
    result[(if white: 0 else: 2) + side] = first + file

proc countMen(board: Board, white: bool): int = board.countIt(isOwn(it, white))

proc materialProblem(board: Board): string =
  ## Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
  ## missing pawns could have become (a bishop never changes colour); or pawns off their files by more
  ## captures than the other side has lost men. Empty when there is nothing of the kind.
  for white in [true, false]:
    let pawns = board.count(manOf('p', white))
    let dark = countOnDark(board, manOf('b', white))
    let light = board.count(manOf('b', white)) - dark
    var extra = 0
    for beyond in [board.count(manOf('q', white)) - 1, board.count(manOf('r', white)) - 2,
                   board.count(manOf('n', white)) - 2, dark - 1, light - 1]: extra += max(0, beyond)
    if pawns > 8: return "pawns"
    if countMen(board, white) > 16: return "pieces"
    if extra > 8 - pawns: return "promo"
  for white in [true, false]:
    # fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
    # h-file, from the first j starting files, one pawn from each.
    var fewest: array[9, int]
    for file in 0..7:
      for rank in 1..6:
        if board.at(file, rank) != manOf('p', white): continue
        var next: array[9, int]
        next[0] = 99
        for j in 1..8: next[j] = min(next[j - 1], fewest[j - 1] + abs(file - (j - 1)))
        fewest = next
    if fewest[8] > 16 - countMen(board, not white): return "captures"

type Put = (int, char)   # a man put on a square

proc safeWith(board: Board, white: bool, puts: varargs[Put]): bool =
  ## With these men put on the board, is the king of White (white = true) or Black out of check?
  var changed = board
  for (square, man) in puts: changed[square] = man
  not inCheck(changed, white)

proc checkExplained(p: Position, enPassant = noSquare, quiet = false): bool =
  ## Did the check on the side to move come from a last move? True when some move of the other side,
  ## the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
  ## advance it records; with quiet, only moves that leave the halfmove clock running.
  let (b, white, mover) = (p.board, p.whiteToMove, not p.whiteToMove)
  let pawn = manOf('p', mover)
  let up = if mover: 8 else: -8   # the way the mover's pawns go
  if enPassant != noSquare: return safeWith(b, white, (enPassant - up, pawn), (enPassant + up, '.'))
  let men = countMen(b, white)
  # What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
  # passant, and a pawn that promoted: each only if a man or a pawn is missing.
  let taken = if men < 16 and not quiet: manOf('n', white) else: '.'
  let passant = men < 16 and b.count(manOf('p', white)) < 8
  let promoted = b.count(pawn) < 8
  for to in 0..63:
    let (man, kind) = (b[to], kindOf(b[to]))
    if not isOwn(man, mover): continue
    let (file, rank, behind) = (to mod 8, to div 8, to - up)
    let height = if mover: rank else: 7 - rank   # the rank, counted from the mover's side
    let promotion = promoted and kind != 'k' and height == 7
    if not quiet and (if kind == 'p': height >= 2 else: promotion):
      # a pawn's advance, or its capture (promoting on the last rank)
      if b[behind] == '.' and safeWith(b, white, (behind, pawn), (to, '.')): return true
      if kind == 'p' and height == 3 and b[behind] == '.' and b[behind - up] == '.' and
          safeWith(b, white, (behind - up, pawn), (to, '.')): return true
      for df in [-1, 1]:
        if b.at(file + df, behind div 8) != '.': continue
        if taken != '.' and safeWith(b, white, (behind + df, pawn), (to, taken)): return true
        if kind == 'p' and passant and height == 5 and b[behind] == '.' and
            safeWith(b, white, (behind + df, pawn), (to, '.'), (behind, manOf('p', white))): return true
    if kind == 'p': continue
    for (df, dr) in steps(kind):   # a piece's move
      var (f, r) = (file + df, rank + dr)
      while b.at(f, r) == '.':
        if safeWith(b, white, (8 * r + f, man), (to, taken)): return true
        if kind in {'n', 'k'}: break
        f += df
        r += dr
    if kind == 'k' and height == 0 and file in {2, 6}:   # castling, from any files
      let (rook, first) = ((if file == 6: to - 1 else: to + 1), 8 * rank)
      if b[rook] != manOf('r', mover): continue
      for kf in 1..6:
        for rf in 0..7:
          if (if file == 6: rf <= kf else: rf >= kf): continue
          let (kingFrom, rookFrom) = (first + kf, first + rf)
          if b[kingFrom] != '.' and kingFrom != to and kingFrom != rook: continue
          if b[rookFrom] != '.' and rookFrom != to and rookFrom != rook: continue
          if safeWith(b, white, (to, '.'), (rook, '.'), (kingFrom, man), (rookFrom, b[rook])): return true

proc readFen*(fen: string, strict = true): Position =
  ## Reads a FEN. Raises a ValueError whose message says why it is refused: syntax, kings, pawnrank,
  ## oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict).
  # the fields; those after the side to move may be missing
  let fields = fen.splitWhitespace & @["-", "-", "-", "-"]
  if fields.len < 6: refuse "syntax"
  let (side, castling, ep) = (fields[1], fields[2], fields[3])

  # the board
  var (board, rank, file) = (default(Board), 7, 0)
  board.fill('.')
  for c in fields[0]:
    case c
    of '/':
      if file != 8 or rank == 0: refuse "syntax"
      dec rank
      file = 0
    of '1'..'8':
      file += ord(c) - ord('0')
    of 'p', 'n', 'b', 'r', 'q', 'k', 'P', 'N', 'B', 'R', 'Q', 'K':
      if file > 7: refuse "syntax"
      board[8 * rank + file] = c
      inc file
    else: refuse "syntax"
  if file != 8 or rank != 0: refuse "syntax"

  # the other fields
  if side notin ["w", "b"]: refuse "syntax"
  if castling != "-" and not castling.allCharsInSet({'K', 'Q', 'k', 'q', 'A'..'H', 'a'..'h'}): refuse "syntax"
  if ep != "-" and not (ep.len == 2 and ep[0] in 'a'..'h' and ep[1] in '1'..'8'): refuse "syntax"
  var halfmove = number(fields[4])
  discard number(fields[5])
  if board.count('K') != 1 or board.count('k') != 1: refuse "kings"
  for f in 0..7:
    if kindOf(board[f]) == 'p' or kindOf(board[56 + f]) == 'p': refuse "pawnrank"
  let white = side == "w"

  # The en passant square stands only behind a pawn that has just advanced two squares.
  var square = noSquare
  if ep != "-" and ep[1] == (if white: '6' else: '3') and halfmove == 0:
    let (up, s) = ((if white: 8 else: -8), 8 * (ord(ep[1]) - ord('1')) + ord(ep[0]) - ord('a'))
    if board[s] == '.' and board[s + up] == '.' and board[s - up] == manOf('p', not white): square = s

  result = Position(board: board, whiteToMove: white, rooks: readCastling(castling, board), enPassant: noSquare,
                    halfmove: halfmove)
  if inCheck(board, not white): refuse "oppcheck"
  if strict:
    let problem = materialProblem(board)
    if problem != "": refuse problem
    if square != noSquare and not checkExplained(result, enPassant = square): square = noSquare
    if square == noSquare and inCheck(board, white) and not (halfmove > 0 and checkExplained(result, quiet = true)):
      if not checkExplained(result): refuse "checks"
      result.halfmove = 0   # only a capture or a pawn move gives this check: the clock starts again
  if square != noSquare and canCaptureEnPassant(result, square): result.enPassant = square

# ---- The static tests ----

proc materialTest(p: Position, white: bool): bool =
  ## 1. The material test: has the side that would mate too little material to mate at all?
  let b = p.board
  let mater = not white
  if b.count(manOf('q', mater)) + b.count(manOf('r', mater)) > 0: return false
  let (knights, bishops) = (b.count(manOf('n', mater)), b.count(manOf('b', mater)))
  if knights + bishops == 0: return b.count(manOf('p', mater)) == 0   # a king, or a king and pawns
  if b.count('P') + b.count('p') > 0: return false
  let (ownKnights, ownBishops) = (b.count(manOf('n', white)), b.count(manOf('b', white)))
  if knights > 0:   # one knight: the king must have a bishop, a knight or a rook of its own in its way
    return knights == 1 and bishops == 0 and ownKnights + ownBishops + b.count(manOf('r', white)) == 0
  # bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
  let (dark, ownDark) = (countOnDark(b, manOf('b', mater)), countOnDark(b, manOf('b', white)))
  if dark > 0 and dark < bishops: return false
  ownKnights == 0 and (if dark > 0: ownBishops - ownDark else: ownDark) == 0

proc piecesOf(p: Position): Pieces =
  ## 2. What the lock detector (lock.nim) reads from this position.
  proc set(man: char): uint64 =
    for sq in 0..63:
      if p.board[sq] == man: result = result or 1'u64 shl sq
  Pieces(whitePawns: set('P'), blackPawns: set('p'), whiteKing: set('K'), blackKing: set('k'),
         whiteBishops: set('B'), blackBishops: set('b'), whiteKnights: set('N'), blackKnights: set('n'),
         whiteRooks: set('R'), blackRooks: set('r'), whiteQueens: set('Q'), blackQueens: set('q'),
         whiteToMove: p.whiteToMove, enPassant: p.enPassant != noSquare,
         whiteCastles: p.rooks[0] != noSquare or p.rooks[1] != noSquare,
         blackCastles: p.rooks[2] != noSquare or p.rooks[3] != noSquare)

proc testsChange(p, q: Position): bool =
  ## Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a move
  ## while an en passant capture stood, and a step out of a pawn's check. While an en passant capture
  ## stands they are not asked.
  if q.enPassant != noSquare: return false
  let king = p.board.find(manOf('k', p.whiteToMove))
  let ahead = king div 8 + (if p.whiteToMove: 1 else: -1)
  let pawnCheck = manOf('p', not p.whiteToMove) in [p.board.at(king mod 8 - 1, ahead), p.board.at(king mod 8 + 1, ahead)]
  q.halfmove == 0 or p.enPassant != noSquare or pawnCheck

# ---- The searches ----

type
  Search = object
    white: bool                    # the side asked about
    budget: int                    # the moves it may play
    drawn: HashSet[Position]       # where the repetition rule ends the game
    nodes: int                     # the moves played so far
    reason: Reason                 # why it fails, once it does
    seen: Table[Position, int]     # the positions met, with their halfmove clocks

proc newSearch(white: bool, budget: int, drawn = initHashSet[Position]()): Search =
  Search(white: white, budget: budget, drawn: drawn, reason: overBudget)

proc fails(s: var Search, reason: Reason): bool =
  s.reason = reason
  false

proc domino(s: var Search, p: Position, depth: int, changed = false): bool =
  ## 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
  ## from this position end without a mate, within `depth` plies? changed: can the static tests say
  ## something new here?
  if p.key in s.drawn or s.seen.hasKeyOrPut(p.key, p.halfmove): return true
  if changed and (materialTest(p, s.white) or lock.locked(p.piecesOf, s.white)): return true
  let moves = legalMoves(p)
  if moves.len == 0:   # a mate of the side asked about; if not, a stalemate or a mate of the other side
    return not inCheck(p.board, s.white) or s.fails(metMate)
  if depth == 0: return s.fails(atHorizon)
  for m in moves:
    if s.nodes == s.budget: return s.fails(overBudget)
    inc s.nodes
    let q = afterMove(p, m)
    if not s.domino(q, depth - 1, testsChange(p, q)): return false
  true

proc cannotBeMated*(p: Position, white: bool, moveRule = 0): Proof

proc outlasts(s: var Search, p: Position, moveRule: int, clock: var Option[Clock], dead: var HashSet[Position]): bool =
  ## 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
  ## move starts the clock again; what can follow that move the ladder says. Does every line from this
  ## position end without a mate, and with every such move leading where no mate can follow? clock: the
  ## bound (clock.nim), if any; dead: the positions after such moves where none can.
  # met with as many plies left, or more
  if p.key in s.drawn or s.seen.getOrDefault(p.key, moveRule) <= p.halfmove: return true
  s.seen[p.key] = p.halfmove
  if clock.isSome and not clock.get.inTime(p.board, p.whiteToMove, moveRule - p.halfmove): return true
  let after = legalMoves(p).mapIt(afterMove(p, it))
  for q in after.filterIt(it.halfmove == 0) & after.filterIt(it.halfmove > 0):   # the captures and pawn moves first
    if s.nodes >= s.budget: return s.fails(overBudget)
    inc s.nodes
    if q.whiteToMove == s.white and inCheck(q.board, s.white) and legalMoves(q).len == 0: return s.fails(metMate)
    if q.halfmove > 0:
      if not s.outlasts(q, moveRule, clock, dead): return false
    elif q notin dead:
      let proof = cannotBeMated(q, s.white)
      s.nodes += proof.nodes
      if not proof.proven: return s.fails(atHorizon)
      dead.incl q
  true

proc stuckMater(p: Position, white: bool): bool =
  ## 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none of
  ## them a move after any move of the side asked about. Not asked while that side may castle, nor where
  ## the game is over.
  let rooks = if white: p.rooks[0..1] else: p.rooks[2..3]
  p.whiteToMove == white and rooks == @[noSquare, noSquare] and "nbrq".allIt(manOf(it, not white) notin p.board) and
    legalMoves(p).allIt(legalMoves(afterMove(p, it)).len == 0)

proc prove(p: Position, white: bool, moveRule: int, drawn: HashSet[Position], changed: bool): Proof =
  ## The ladder. drawn: where the repetition rule ends the game; changed: can the static tests say
  ## something new here?
  if changed and materialTest(p, white): return Proof(proven: true, reason: byMaterial)
  let pieces = p.piecesOf
  if (changed and lock.locked(pieces, white)) or lock.stalematedFlagged(pieces, white):
    return Proof(proven: true, reason: byLock)
  var first = newSearch(white, dominoNodes)
  if first.domino(p, dominoPlies): return Proof(proven: true, reason: byDomino, nodes: first.nodes)
  var (reason, nodes) = (first.reason, first.nodes)
  if reason != metMate:
    if stuckMater(p, white): return Proof(proven: true, reason: byStuckMater, nodes: nodes)
    var deep = newSearch(white, deepNodes)
    let proven = deep.domino(p, deepPlies)
    nodes += deep.nodes
    if proven: return Proof(proven: true, reason: byDeepSearch, nodes: nodes)
    reason = deep.reason
  elif nodes == 0:
    return Proof(proven: false, reason: metMate)   # mated already
  if moveRule > 0 and p.halfmove + rulePlies >= moveRule:
    var search = newSearch(white, ruleNodes, drawn)
    var clock = if p.rooks.allIt(it == noSquare): some(newClock(p.board, white)) else: none(Clock)
    var dead: HashSet[Position]
    let proven = p.halfmove >= moveRule or search.outlasts(p, moveRule, clock, dead)
    return Proof(proven: proven, reason: if proven: byRules else: search.reason, nodes: nodes + min(search.nodes, ruleNodes))
  if drawn.len > 0:
    var search = newSearch(white, if first.reason == metMate: dominoNodes else: deepNodes, drawn)
    let proven = search.domino(p, deepPlies)
    return Proof(proven: proven, reason: if proven: byRules else: search.reason, nodes: nodes + search.nodes)
  Proof(proven: false, reason: reason, nodes: nodes)

proc cannotBeMated*(p: Position, white: bool, moveRule = 0): Proof =
  ## Can White (white = true) or Black never be mated, whatever legal moves are played? moveRule: the
  ## plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
  prove(p, white, moveRule, initHashSet[Position](), true)

# ---- A game ----

type
  Game* = object
    position*: Position
    result*: GameResult               ## ongoing until the game ends
    ply*: int                         ## plies played
    repetitions*: int                 ## how many times the position has occurred
    whiteDownAt*, blackDownAt*: int   ## the ply at which each side was proven unable to mate, or noSquare
    fiftyMoves, threefold: bool
    history: seq[Position]            # the positions since the last capture or pawn move

proc judge(g: var Game, changed: bool) =
  ## How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
  ## a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
  ## the game. changed: can the static tests say something new?
  let p = g.position
  if legalMoves(p).len == 0:
    g.result =
      if not inCheck(p.board, p.whiteToMove): stalemate
      elif p.whiteToMove: blackMates
      else: whiteMates
    return
  let moveRule = if g.fiftyMoves: 100 else: 150
  let repetition = if g.threefold: 3 else: 5
  let before = g.history[0..^2]   # the positions before this one, and those that need to occur only once more
  let drawn = before.filterIt(before.count(it) >= repetition - 1).toHashSet
  if g.whiteDownAt == noSquare and prove(p, false, moveRule, drawn, changed).proven: g.whiteDownAt = g.ply
  if g.blackDownAt == noSquare and prove(p, true, moveRule, drawn, changed).proven: g.blackDownAt = g.ply
  if p.halfmove >= moveRule:
    g.result = if g.fiftyMoves: fiftyMoves else: seventyFiveMoves
  elif g.repetitions >= repetition:
    g.result = if g.threefold: threefold else: fivefold
  elif g.whiteDownAt != noSquare and g.blackDownAt != noSquare:
    g.result = deadPosition

proc newGame*(position: Position, fiftyMoves = false, threefold = false): Game =
  ## A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
  ## fiftyMoves; and at fivefold repetition, or at threefold with threefold.
  result = Game(position: position, repetitions: 1, whiteDownAt: noSquare, blackDownAt: noSquare,
                fiftyMoves: fiftyMoves, threefold: threefold, history: @[position.key])
  result.judge(changed = true)

proc play*(g: var Game, move: Move): bool =
  ## Plays a move and brings the result up to date; false when it is not legal or the game is over.
  if g.result != ongoing or move notin legalMoves(g.position): return false
  let before = g.position
  g.position = afterMove(before, move)
  inc g.ply
  # A position before a capture or a pawn move can never come back.
  if g.position.halfmove == 0: g.history.setLen 0
  g.history.add g.position.key
  g.repetitions = g.history.count(g.position.key)
  g.judge(testsChange(before, g.position))
  true

proc canClaim*(g: Game): bool =
  ## May the player to move claim a draw (the 50-move rule or threefold repetition)?
  g.result == ongoing and (g.position.halfmove >= 100 or g.repetitions >= 3)

proc verdict*(g: Game, white: bool, resigns = false): GameResult =
  ## The result if the flag of White (white = true) or Black falls now, or that side resigns.
  if g.result != ongoing: return g.result
  if (if white: g.blackDownAt else: g.whiteDownAt) != noSquare:   # the opponent can never mate
    return if resigns: drawOnResignation else: drawOnTime
  if white: return if resigns: blackByResignation else: blackOnTime
  if resigns: whiteByResignation else: whiteOnTime
