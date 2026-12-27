// Tests mateless.mjs on ../positions.tsv, ../games.tsv and ../perft.tsv:  node test.mjs [the folder of the three files]
import { readFileSync } from 'node:fs';
import {
  BISHOP, KNIGHT, NO_SQUARE, ONGOING, QUEEN, REASON_NAMES, RESULT_NAMES, ROOK, RULES, cannotBeMated, gameCanClaim, gamePlay, gameVerdict,
  legalMoves, newGame, newSearch, perft, readFen,
} from './mateless.mjs';

const folder = process.argv[2] ?? '..';
const search = newSearch();
let wrong = 0;

/* One answer against the file's. */
function check(fen, what, expected, got) {
  if (String(got) === expected) return;
  if (++wrong <= 10) console.log(`wrong: ${fen}: ${what}: expected ${expected}, got ${got}`);
}

/* The lines of a file that are not comments, cut at their tabs. */
const lines = name => readFileSync(`${folder}/${name}`, 'utf8').split('\n')
  .filter(line => line !== '' && !line.startsWith('#')).map(line => line.split('\t'));

/* What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
function readAs(p) {
  let rooks = '';
  for (let i = 0; i < 4; i++) if (p.castling >> i & 1) rooks += (i < 2 ? 'ABCDEFGH' : 'abcdefgh')[p.castlingRook[i] % 8];
  const ep = p.enPassant === NO_SQUARE ? '-' : 'abcdefgh'[p.enPassant % 8] + (Math.floor(p.enPassant / 8) + 1);
  return `${rooks || '-'} ${ep} ${p.halfmove}`;
}

function proofAs(proof) {
  if (proof.proven !== (proof.reason <= RULES)) return 'proven and reason disagree';
  return `${REASON_NAMES[proof.reason]} ${proof.moves}`;
}

/* Plays the move the file writes as e2e4 or e7e8q. */
function play(g, m) {
  const square = i => 'abcdefgh'.indexOf(m[i]) + 8 * (Number(m[i + 1]) - 1);
  return gamePlay(g, square(0), square(2), { q: QUEEN, r: ROOK, b: BISHOP, n: KNIGHT }[m[4]] ?? 0);
}

const positions = lines('positions.tsv');
for (const [fen, mode, read, white, black] of positions) {
  let p;
  try {
    p = readFen(fen, mode.startsWith('strict'));
  } catch (error) {
    check(fen, 'read', read, error.message);
    continue;
  }
  check(fen, 'read', read, readAs(p));
@FULL@  const moveRule = Number(mode.split(' ')[1] ?? 0);   // 'loose 150': asked under the 75-move rule
@END@  check(fen, 'White', white, proofAs(cannotBeMated(search, p, true@RULE@)));
  check(fen, 'Black', black, proofAs(cannotBeMated(search, p, false@RULE@)));
}

const games = lines('games.tsv');
for (const [fen, rules, moves, reps, claims, result, whiteDown, blackDown, onTime, resigned] of games) {
  const g = newGame(readFen(fen), { fiftyMoves: rules.startsWith('50'), threefold: rules.endsWith('3') });
  if (gamePlay(g, 0, 0, 0)) check(fen, 'a1a1', 'refused', 'played');
  let gotReps = String(g.repetitions), gotClaims = String(Number(gameCanClaim(g)));
  for (const m of moves === '-' ? [] : moves.split(' ')) {
    if (!play(g, m)) { check(fen, 'move', m, 'not legal'); break; }
    gotReps += g.repetitions;
    gotClaims += Number(gameCanClaim(g));
  }
  const left = new Int32Array(256);
  if (g.result !== ONGOING && legalMoves(g.position, left) > 0 && gamePlay(g, left[0] & 63, left[0] >> 6 & 63, 0))
    check(fen, 'a move after the end', 'refused', 'played');
  check(fen, 'repetitions', reps, gotReps);
  check(fen, 'claims', claims, gotClaims);
  check(fen, 'result', result, RESULT_NAMES[g.result]);
  check(fen, 'White down at', whiteDown, g.whiteDownAt);
  check(fen, 'Black down at', blackDown, g.blackDownAt);
  check(fen, "White's flag falls", onTime, RESULT_NAMES[gameVerdict(g, true, false)]);
  check(fen, 'Black resigns', resigned, RESULT_NAMES[gameVerdict(g, false, true)]);
}

const perfts = lines('perft.tsv');
for (const [fen, depth, count] of perfts) check(fen, 'perft', count, perft(readFen(fen, false), Number(depth)));

console.log(`javascript: ${positions.length} positions, ${games.length} games, ${perfts.length} perfts, ${wrong} wrong`);
process.exitCode = wrong ? 1 : 0;
