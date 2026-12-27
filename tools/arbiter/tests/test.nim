# Tests mateless.nim on ../positions.tsv, ../games.tsv and ../perft.tsv:
#   nim c -d:release --hints:off -r test.nim [the folder of the three files]
import std/[os, strutils]
import mateless

let folder = if paramCount() > 0: paramStr(1) else: ".."
let search = newSearch()
var wrong = 0

proc check(fen, what, expected, got: string) =
  ## One answer against the file's.
  if expected == got: return
  inc wrong
  if wrong <= 10: echo "wrong: ", fen, ": ", what, ": expected ", expected, ", got ", got

proc readLines(name: string): seq[seq[string]] =
  ## The lines of a file that are not comments, cut at their tabs.
  for line in lines(folder / name):
    if line != "" and line[0] != '#': result.add line.split('\t')

proc readAs(p: Position): string =
  ## What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
  for i, sq in p.castlingRook:
    if (p.castling shr i and 1) != 0: result.add (if i < 2: "ABCDEFGH" else: "abcdefgh")[int(sq) mod 8]
  if result == "": result = "-"
  let ep = if p.enPassant == NO_SQUARE: "-" else: "abcdefgh"[p.enPassant mod 8] & $(p.enPassant div 8 + 1)
  result.add " " & ep & " " & $p.halfmove

proc proofAs(proof: Proof): string =
  if proof.proven != (proof.reason <= RULES): return "proven and reason disagree"
  REASON_NAMES[proof.reason] & " " & $proof.moves

proc play(g: Game, m: string): bool =
  ## Plays the move the file writes as e2e4 or e7e8q.
  proc square(i: int): int = ord(m[i]) - ord('a') + 8 * (ord(m[i + 1]) - ord('1'))
  let promotion = if m.len < 5: 0 else: [QUEEN, ROOK, BISHOP, KNIGHT]["qrbn".find(m[4])]
  gamePlay(g, square(0), square(2), promotion)

let positions = readLines("positions.tsv")
for f in positions:
  var p: Position
  try:
    p = readFen(f[0], strict = f[1].startsWith("strict"))
  except ValueError as error:
    check(f[0], "read", f[2], error.msg)
    continue
  check(f[0], "read", f[2], readAs(p))
  if f.len > 3:
@FULL@    # "loose 150": asked under the 75-move rule
    let moveRule = if ' ' in f[1]: parseInt(f[1].split(' ')[1]) else: 0
@END@    check(f[0], "White", f[3], proofAs(cannotBeMated(search, p, true@RULE@)))
    check(f[0], "Black", f[4], proofAs(cannotBeMated(search, p, false@RULE@)))

let games = readLines("games.tsv")
for f in games:
  let g = newGame(readFen(f[0]), fiftyMoves = f[1].startsWith("50"), threefold = f[1].endsWith("3"))
  if gamePlay(g, 0, 0, 0): check(f[0], "a1a1", "refused", "played")
  var (reps, claims) = ($g.repetitions, $ord(gameCanClaim(g)))
  for m in f[2].splitWhitespace:
    if m == "-": break
    if not g.play(m):
      check(f[0], "move", m, "not legal")
      break
    reps.add $g.repetitions
    claims.add $ord(gameCanClaim(g))
  var moves: array[MAX_MOVES, int]
  if g.result0 != ONGOING and legalMoves(g.position, moves) > 0 and gamePlay(g, moves[0] and 63, moves[0] shr 6 and 63, 0):
      check(f[0], "a move after the end", "refused", "played")
  check(f[0], "repetitions", f[3], reps)
  check(f[0], "claims", f[4], claims)
  check(f[0], "result", f[5], RESULT_NAMES[g.result0])
  check(f[0], "White down at", f[6], $g.whiteDownAt)
  check(f[0], "Black down at", f[7], $g.blackDownAt)
  check(f[0], "White's flag falls", f[8], RESULT_NAMES[gameVerdict(g, true, false)])
  check(f[0], "Black resigns", f[9], RESULT_NAMES[gameVerdict(g, false, true)])

let perfts = readLines("perft.tsv")
for f in perfts: check(f[0], "perft", f[2], $perft(readFen(f[0], strict = false), parseInt(f[1])))

echo "nim: ", positions.len, " positions, ", games.len, " games, ", perfts.len, " perfts, ", wrong, " wrong"
quit(if wrong > 0: 1 else: 0)
