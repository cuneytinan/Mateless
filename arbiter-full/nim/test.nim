# Tests arbiter.nim on ../positions.tsv, ../games.tsv and ../perft.tsv:
#   nim c -d:release --hints:off -r test.nim [the folder of the three files]
import std/[os, strutils]
import arbiter

let folder = if paramCount() > 0: paramStr(1) else: ".."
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
  for i, sq in p.rooks:
    if sq != noSquare: result.add (if i < 2: "ABCDEFGH" else: "abcdefgh")[sq mod 8]
  if result == "": result = "-"
  let ep = if p.enPassant == noSquare: "-" else: "abcdefgh"[p.enPassant mod 8] & $(p.enPassant div 8 + 1)
  result.add " " & ep & " " & $p.halfmove

proc proofAs(proof: Proof): string =
  if proof.proven != (proof.reason <= byRules): return "proven and reason disagree"
  $proof.reason & " " & $proof.nodes

proc readMove(m: string): Move =
  proc square(i: int): int = ord(m[i]) - ord('a') + 8 * (ord(m[i + 1]) - ord('1'))
  Move(src: square(0), dst: square(2), promotion: if m.len > 4: m[4] else: '\0')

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
    # "loose 150": asked under the 75-move rule
    let moveRule = if ' ' in f[1]: parseInt(f[1].split(' ')[1]) else: 0
    check(f[0], "White", f[3], proofAs(cannotBeMated(p, true, moveRule)))
    check(f[0], "Black", f[4], proofAs(cannotBeMated(p, false, moveRule)))

let games = readLines("games.tsv")
for f in games:
  var g = newGame(readFen(f[0]), fiftyMoves = f[1].startsWith("50"), threefold = f[1].endsWith("3"))
  if g.play(Move(src: 0, dst: 0)): check(f[0], "a1a1", "refused", "played")
  var (reps, claims) = ($g.repetitions, $ord(g.canClaim))
  for m in f[2].splitWhitespace:
    if m == "-": break
    if not g.play(readMove(m)):
      check(f[0], "move", m, "not legal")
      break
    reps.add $g.repetitions
    claims.add $ord(g.canClaim)
  if g.result != ongoing:
    for m in legalMoves(g.position):
      if g.play(m): check(f[0], "a move after the end", "refused", "played")
  check(f[0], "repetitions", f[3], reps)
  check(f[0], "claims", f[4], claims)
  check(f[0], "result", f[5], $g.result)
  check(f[0], "White down at", f[6], $g.whiteDownAt)
  check(f[0], "Black down at", f[7], $g.blackDownAt)
  check(f[0], "White's flag falls", f[8], $g.verdict(true))
  check(f[0], "Black resigns", f[9], $g.verdict(false, resigns = true))

let perfts = readLines("perft.tsv")
for f in perfts: check(f[0], "perft", f[2], $perft(readFen(f[0], strict = false), parseInt(f[1])))

echo "nim: ", positions.len, " positions, ", games.len, " games, ", perfts.len, " perfts, ", wrong, " wrong"
quit(if wrong > 0: 1 else: 0)
