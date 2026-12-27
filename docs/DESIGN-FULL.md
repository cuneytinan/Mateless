# The full version

What the full version adds to the fast one ([DESIGN.md](DESIGN.md); "section" below is a section of
it), rule by rule: why each is right, when it is asked, and how it was checked. The engine is in
[`site/second/`](../site/second/) (JavaScript, its source in `site/second/src/`; Rust, WebAssembly),
the lock detector alone in [`lock-full/`](../lock-full/). These notes were written while it was built,
in November 2026, on a branch of its own. The JavaScript test programs they name are in
[`test/`](../test/) and take this engine with `ENGINE=../site/second/mateless.js`; the comparisons with
Rust and WebAssembly ran on the branch.

The fast version is what a game server needs: the material test, the lock detector, a 6-ply
search. The full version adds what is known to see more, toward completeness, without making
the first slower where its rules do not apply. Every rule here keeps three properties: it never
makes a false proof (each is checked like the fast version's rules, below); it runs only when its
own situation is on the board, so any other position takes the fast version's path through the
same code; and JS, Rust and WebAssembly give the same answers, node counts included (the four rules
of November and twin bishops too, since 21 November).
`lockCannotMate` runs the full version's detector and labels `lock-full/positions.tsv`, on which the
detector alone in 23 languages ([`lock-full/`](../lock-full/)) gives the same answers. All of them, and
the detector inside the engine (`lockBoard`; `lock_core.rs`), are written from one source,
[`tools/arbiter/`](../tools/arbiter/).

## Open pawn pairs

As in section 7: the families A (neither pawn of the pair has moved; the gap is a wall for both
sides' pawns but not for the kings), B (the white pawn stepped into the gap) and C (the black one).
A pawn of the pair can only ever move into the gap, and once one has the other is blocked, so every
reachable position is in A, or reached B or C from A by that step: B's and C's kings, capture
squares and bishops start from A's final sets. The pair's pawns must be walls in A (taken, they
would let the other through). k pairs give 3^k families, up to 3 pairs.

*When:* the census tells in two shifts and three ANDs whether the pawns hold a gap. Without one the
levels run as before. With one, each level tries the families first and itself after them, but not
for the sides family A leaked to: A is the level with more walls, every set it grows is a subset
of the level's and every leak grows with those sets, so a leak in A is a leak of the level. The
answers are those of trying every level and then the families; only the work differs.

## Boxed knights, rooks and queens

A piece whose every step square holds one of its own men that never moves (a fixed pawn, another
boxed piece, a still bishop or its own frozen king, below) never moves; it attacks only those
squares, which its own men hold for good, so it never gives check and takes no part in a mate. The
rule is the golfed engine's, kept in the history (`[boxed]`): the boxed pieces are those no enemy
king or bishop reaches, recomputed on every pass, so the bishops join the cycle; they are walls for
both sides' pawns; two more leaks (a pawn can capture on a piece's square; a piece has a step
square not held by its own men as above); and the mating net counts no flight onto a piece's
square. A piece whose steps are all held but that an enemy king or bishop reaches is no wall: it
may be taken, and until then it stands still.

*The walls that are not pawns* (27 November). A rook shut in by its pawn and a bishop of its own
(`rb2k3/p1p1p1p1/P1P1P1P1/8/8/1K6/8/8`) never moves either, if the bishop never does. A **still
bishop** is one whose every diagonal neighbour is held for good (a fixed pawn of its colour, a
boxed piece of its colour or another still bishop) and that no enemy king or bishop reaches: the
largest such set, found by dropping bishops until none is left with an open neighbour. It never
moves, and nothing takes it: a pawn that could would fail the bishop contact test, and no king or
bishop of the enemy reaches it. **The king** holds a step square when its level freezes it (the
level then shows that it never moves) and its side has no castling right left: castling moves a
rook that stands beside its king (Chess960), so while a right stands the king holds nothing. Nor
does it where a castle leaves it beside its rook (g1 and f1, c1 and d1; g8, f8, c8, d8): a castle
is a quiet move, after which the static tests are not asked (below), and there it could complete a
box (`4bkrr/1p1p1p1p/1P1P1P1P/8/8/8/8/K7 b g`: after the castle, `4brkr`, the king frozen between
its rooks; dead, and not proven). Its own knights, rooks, queens and bishops may hold its
neighbours for the frozen level's first look, which the level then checks. With boxed pieces on the board the kings never step onto their own
boxed pieces and still bishops. Each pass computes the still bishops from that pass's fixed pawns
and boxed pieces and from the last pass's reaches, and the final check from the final sets: the
sets only shrink as the reaches grow, so the fixed point is the same.

*When:* only with a knight, rook or queen on the board (the fast version stops there). A first
look at the squares beside each rook and queen, east and west, against the side's own pawns and
pieces, ends 96% of game positions at a few operations; then all step squares; only a position
that passes them all gets a level, the plain loop.

*The trigger stays as it is.* The static tests are asked after a capture, a pawn move, the lapse of
an en passant right or a step out of a pawn's check (section 6). A knight, rook or queen that has
just moved quietly has an empty step square: the square it came from, for a knight; for a rook or
queen, the neighbour on the side it came from, which it came from or slid over; a rook that has
castled stands next to its king. So after such a move the boxed rule fails, and no other quiet
move changes what it reads (a king or bishop stays inside its reach). Checked: after 2,436,600
quiet knight, rook and queen moves from boxed and chasolver positions, no lock; `trigger_check.js`
with boxed and open-pair positions, 57,000 games: no difference from the clock rule. The walls that
are not pawns keep it so: a bishop that has just moved has the square it came from or slid over
empty beside it, so it is no still bishop; a king that has just stepped can step back (an enemy
pawn attacking that square would have been a check, after which the lock is asked), so its frozen
level fails; and a castle leaves king and rook on the squares where the king holds nothing, so the
rook is not boxed. Checked on 844,533 positions (the test files, the castling positions, the new
locks): of 11.6 million quiet moves of kings, bishops, knights, rooks and queens, castles among
them, none gives a lock the position before did not have, but the 90 that the engine of 26 November
gives as well (kings and pawns only, where the stuck mater and the forced step read the side to
move).

## After the first search: the stuck mater move by move, then the second tier

Where the first search (3 plies, 10 nodes, the fast version's) fails without a mate (on its budget
or its horizon), two things follow, each position on its own, the moment the search fails. A
failure on a mate proves nothing can be proven, so nothing runs after one.

**The stuck mater, move by move** (`stuckEvery`; Rust `stuck::stuck_every`). The flagged side is to
move and the mater has only its king and pawns. If after every legal move of the flagged side the
mater has no legal move, the game ends at the mater's turn, by stalemate or with the mater mated,
and the mater never mates. It reads the bitboards only and counts no node:
- quick refusals: the flagged side has a castling right (then `false`: its moves are not read
  here); two or more mater pawns have an empty square ahead (one flagged move cannot block both);
  two or more flagged men stand where mater pawns can take them;
- the flagged side's moves come from the bitboards. No pin against the flagged side is possible
  (the mater has no slider), so every pseudo-legal move but a king's is legal; the king's steps
  avoid the mater pawns' attacks and the mater king's zone. In a pawn's check only king steps and
  captures of the checker (en passant too, when the pawn taken is the checker);
- for each move the position after it is built on the bitboards, and the mater's moves are read:
  a king step to a square no flagged man attacks or defends (the sliders see through the mater
  king's square), and a pawn's push, double push, capture or en passant, with its pins (`BETWEEN`,
  `LINE`) and, in check, only what answers it (two checks leave no pawn move). An en passant
  capture is counted as a move even when it is pinned along the rank: an answer on the safe side;
- with no flagged move at all, stalemate proves it and mate does not.

On chasolver's list of 19 November (204,484 rows) the full version's first search leaves 645 rows
without a mate; the stuck mater proves 345 of them. Group D of the 331 lock-like rows (the mater
stalemated whatever the flagged side plays): 175 of 183. A variant that also ran the static tests
on the positions up to two moves on took 181, but at a cost on every position it is asked for,
nearly all of which it does not prove; the pure one was kept. Checked against a brute force (the
moves made, the mater's legal moves counted): no wrong answer in ~430,000 positions and 2,000,000
mutations of group D (Rust), nor on the 331 rows, the 204,484, chasolver's positions and 300 games
(JS); the JS and Rust engines and the WebAssembly build agree on `stuck` in every proof their comparisons make.

**The second tier.** Where the stuck mater does not hold, the same search runs again at 9 plies and
5,000 nodes. A budget is a ceiling: a search ends when its lines do. Of the 300 rows left on the
list it proves all but 2, bKHPqNEw and RwnQJq1k, with the 75-move rule or without it.

Until 26 November 2026 there was one more tier, of 9 plies and 10,000 nodes after a first search of
6 plies and 100, and it ran only after a failure on the budget, or on the horizon on a board with no
knight, rook or queen where some king had no square to step to. In the positions of real games the
first search almost always fails on its horizon at its first line, and the deeper one would fail on
its horizon too after ~9 nodes, so that condition kept the cost down. With a first search of 3 plies
it no longer fits: a search of 3 plies fails on its horizon where one of 6 proved, and of
chasolver's list the condition left 14 unproven. So every failure without a mate goes on.

**No third tier in the engine.** For one day (26 November 2026, `bee3e0c`) the engine had a third
tier, 150 plies and 5,000,000 nodes after a second that failed without a mate, for a single
position's verdict. It proved bKHPqNEw, and under the 75-move rule RwnQJq1k. It came out the same
day: with it the rules' search widens its window to 150 plies, and in real game positions the
engine took 2.78 ms a position under the rules (0.05 without the rule, 0.01 without the third tier; Rust
894 µs), and a search of 150 plies belongs to the analysis after a game, not to the game. It is now
the arbiter page's own: a box, off by default, and when ticked one more call after a ladder that
fails without a mate, `proveCannotBeMated(pos, side, { maxPly: 150, budget: 5000000, deepBudget: 0 })`
under the same rules. With it and the 75-move rule the full version proves the whole list. In play
even the full version may, very rarely, leave a position unproven that cannot be mated; the analysis
after the game, with the third tier and if need be a larger budget, catches it.

A game's flags (`Flags`) run the same ladder as a single position's verdict: the stuck mater for the
side to move whose search failed, and the second tier, one more walk of `Domino.run2` for the sides
it is asked for (Rust: `second_tier`, out of line, so that the first search stays the one inlined
into `Flags::update`). isDeadPosition and the arbiter page's dead-position check, for the other
side, use the engine's defaults.

## The four rules of November

Four rules for the ways a game of kings and pawns runs into a stalemate or a lock. They read the
bitboards only (no move is generated or made); each is asked only where its situation is on the
board.

- **The stalemate guard** (in the cycle of a level). A pawn the enemy king may take leaves the wall,
  as before, unless taking it always ends the game: it is a fixed pawn; its owner has no bishop
  and every other pawn of the owner's is fixed; wherever the owner's king may stand (its reach) it
  either defends the pawn or, with the enemy king on the pawn's square, has no square to step to
  (its own fixed pawns, squares the enemy's fixed pawns attack, squares next to the enemy king);
  and the capture uncovers no check (no diagonal from such a king square, stopped by fixed pawns and
  the pawn's square, meets a square the enemy king may take from, when the enemy has a bishop). The
  owner is then stalemated by the capture, so no line of play continues through it, and the pawn
  stays in the wall. The guard is computed from each pass's reaches and fixed pawns and only shrinks
  as they grow and shrink, so the cycle stays monotone. For the mating net the kings' reaches are
  then taken again without the enemy's guarded pawns (a king standing there has ended the game).
- **The check seed.** The side to move is in a pawn's check: its king must step now, to a square
  it can step to (exact without bishops: not its own pawns, not a square an enemy pawn attacks, not
  next to the enemy king), and the square it leaves stays attacked as long as the checking pawn is
  fixed. Its reach starts from those squares. Not when it has none (that may be mate now), when one of
  its pawns can take a checking pawn, or at a frozen level.
- **The stuck mater** (after the levels, when they found no lock). The flagged side is to move;
  whatever it plays, the mater has no legal move, so the game ends at the mater's turn. Proven from
  the bitboards: the flagged side has no capture; each of the mater's pawns is blocked by a man that
  stays and attacks no flagged pawn; each square next to the mater's king holds a pawn of its own, is
  attacked by a flagged pawn that cannot move this turn, or is next to every square the flagged king
  may stand on after its move; no flagged push lands where a mater's pawn attacks or next to its king,
  or allows an en passant capture; and the flagged side is not mated now. Kings and pawns only.
- **The forced step.** The side to move is in a pawn's check and has exactly one legal move, a step
  of its king (exact as above, and no pawn of its own can take a checking pawn): every line goes
  through it, so the lock of the position after it (the king moved on the bitboards, a pawn on its
  square taken) proves this one. Kings and pawns only: with a bishop, knight, rook or queen on the
  board the steps counted from the pawns would not be exact (a piece may hold a square, stand on it,
  or take the checking pawn). It is tried first, before the test for knights, rooks and queens; on
  21 November it was narrowed from "no bishop" to "kings and pawns only", which changes no answer on
  255,742 positions (the 204,060 rows, chasolver's files, `lock/positions.tsv`) but leaves no room
  for a board where a boxed piece stands on, or holds, the one square the pawns leave.

- **Twin bishops.** Two or more bishops of one side on one colour come only from a promotion; the
  fast version refuses them. The detector counts a side's bishops through their reach, whatever
  their number, with one exception: the mating net's second flight rule. A king with a free square
  vertically and one horizontally next to it has a flight because those two squares are of one
  colour (the colour opposite its own) and the flagged side was assumed to have at most one bishop
  there, which closes at most one of them. With two or more flagged bishops on that colour both may
  be closed; a mater's piece on the other colour then mates (Black's dark bishops on a7 and b8, a
  king on a8, White's light bishop checking from c6). So the second rule is not counted on the king
  squares of the colour opposite a colour where the flagged side has twins (the light squares for
  dark twins); the first rule (a spare square, one its own bishops never reach) still is.

`lockSets` gives their certificates: the levels' sets (the guard and the seed live inside a level),
`{ stuck: true }`, `{ forced: <the certificate after the step> }`. `test/lock_invariant.js` checks
them as they claim: the stuck mater move by move, the forced step from the position after it, and a
position without a legal move (where a guarded pawn falls) for I7 only.

## The stalemated flagged side

The stuck mater's other side (28 November 2026): whatever the mater plays, the flagged side is left
without a legal move and out of check, a stalemate, so it is never mated (`tempoStalemate`; Rust
`stuck::tempo_stalemate`; the certificate `{ tempo: true }`). The flagged side has its king and
pawns only, the mater no knight, rook or queen (a king, pawns and bishops), and no en passant right
stands.
- **The mater to move.** It has a legal move, and after each one the flagged side has none and
  stands in no check. This is `stuckEvery` with the roles swapped and `quiet`: every move must also
  give no check (a check with no answer would be a mate); the quick refusals are left out and a
  double check (composed positions only) is answered exactly, so the answer is exact.
- **The flagged side to move.** It has exactly one legal move (`kpMoves`; a promotion counts four):
  a king or a pawn with one move left, the tempo. After it every move of the mater's leaves the
  flagged side so. If the mater has none, that one move ended the game (a stalemate, or the mater
  mated), and the flagged side was not mated either. At the root the mater must have a move: a game
  already over needs no proof.

It is exact for these men. The flagged side pins nothing and checks only with a pawn, so the mater's
moves are counted exactly; the mater's bishops, and whatever it promotes to, pin and check along
their lines, and the flagged side's moves are counted with them. An en passant capture comes only
after a double step of the two moves looked at, and no rook is on the board to pin it along a rank.
A brute force with the engine's own move generator (the moves made, every promotion) agrees on every
one of 1.34 million sides of 670,236 positions: chasolver's two files, `lock-full/positions.tsv`,
the list of 19 November, and positions one and two moves on; the rule proves 832 of them, and the
brute force no other.

**Not in the search.** A quiet move can complete it (a king's step that leaves its opponent one
move), and the search asks its static tests only after a capture, a pawn move, a lapse of an en
passant right or a pawn's check (section 6), with the clock rule as the reference the trigger is
held to. Inside the static tests the two parted (40 problems in `trigger_check.js`). So it stands
beside them: `lockCannotMate`, `cannotMate` and `cannotMate2` ask it after the lock (and with them
`proveCannotBeMated` and `proveBoth` at the root, and the ladder at a clock search's exits), and a
game's flags ask it at every ply, whatever the last move was: a rule with no memory, so the two
triggers still agree. `lockTest`, `lockTest2` and `staticTests2`, the search's, leave it out; the
search proves those positions anyway, a ply or two later.

In `lock-full/`, the detector alone in every language, it is the only rule that looks at moves: a small generator
of the legal moves of kings, pawns and bishops (against any men, for the positions after a
promotion), the flagged side's one move, then each of the mater's answers. It is exact there too, so
every language gives the engine's answers without copying its shortcuts (848,240 positions of kings,
pawns and bishops, 785 sides proven by the rule: the same in the first 20 languages).

## What it costs

Measured on the shared machine of section 1 (±5% between runs): a game's two flags per move,
1,000 games from chasolver's Lichess positions, each engine in its own process, pinned to one core:

| | fast version | full version |
|---|---|---|
| Rust, per move (fastest of 12 runs) | ~422 ns | ~439 ns |
| JS, per move (fastest of 12 runs) | ~2,060 ns | ~2,170 ns |

Most of the difference is the quick look for boxed pieces: ~1.8 lock tests per move meet a knight,
rook or queen, each ~2 ns longer in Rust (3.5 → 5.5 ns) and ~10 ns in JS (22 → 33 ns). The second
tier's gate is under 1%. The open-pair rule costs nothing measurable without a pair; with a pair
and no lock (rare in games: 1,169 lock tests in those 1,000 games) ~30 ns in Rust and ~100 ns in JS.
Against chasolver the full version's ratios are the fast one's within the noise.
