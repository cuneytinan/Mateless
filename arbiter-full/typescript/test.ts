// Tests arbiter.ts on ../positions.tsv, ../games.tsv and ../perft.tsv:  node test.ts [the folder of the three files]
// Node 22.18+ runs .ts files by stripping their types; all files use only erasable syntax, hence the
// './arbiter.ts' import. To type-check (with @types/node installed for node:fs and process):
//   tsc --strict --noEmit --target es2022 --module nodenext --allowImportingTsExtensions --types node test.ts
import { readFileSync } from 'node:fs';
import { Game, NONE, cannotBeMated, legalMoves, perft, readFen } from './arbiter.ts';
import type { Position, Proof } from './arbiter.ts';

const folder = process.argv[2] ?? '..';
let wrong = 0;

/* One answer against the file's. */
function check(fen: string, what: string, expected: string, got: string | number): void {
  if (String(got) === expected) return;
  if (++wrong <= 10) console.log(`wrong: ${fen}: ${what}: expected ${expected}, got ${got}`);
}

/* The lines of a file that are not comments, cut at their tabs. */
const lines = (name: string): string[][] => readFileSync(`${folder}/${name}`, 'utf8').split('\n')
  .filter(line => line !== '' && !line.startsWith('#')).map(line => line.split('\t'));

/* What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
function readAs(p: Position): string {
  const rooks = p.rooks.map((sq, i) => sq === NONE ? '' : (i < 2 ? 'ABCDEFGH' : 'abcdefgh')[sq % 8]).join('');
  const ep = p.enPassant === NONE ? '-' : 'abcdefgh'[p.enPassant % 8] + (Math.floor(p.enPassant / 8) + 1);
  return `${rooks || '-'} ${ep} ${p.halfmove}`;
}

function proofAs(proof: Proof): string {
  if (proof.proven === ['mate', 'horizon', 'budget'].includes(proof.reason)) return 'proven and reason disagree';
  return `${proof.reason} ${proof.nodes}`;
}

const square = (name: string): number => 'abcdefgh'.indexOf(name[0]) + 8 * (Number(name[1]) - 1);

const positions = lines('positions.tsv');
for (const [fen, mode, read, white, black] of positions) {
  let p: Position;
  try {
    p = readFen(fen, mode.startsWith('strict'));
  } catch (error) {
    check(fen, 'read', read, (error as Error).message);
    continue;
  }
  check(fen, 'read', read, readAs(p));
  const moveRule = Number(mode.split(' ')[1] ?? 0);   // 'loose 150': asked under the 75-move rule
  check(fen, 'White', white, proofAs(cannotBeMated(p, true, moveRule)));
  check(fen, 'Black', black, proofAs(cannotBeMated(p, false, moveRule)));
}

const games = lines('games.tsv');
for (const [fen, rules, moves, reps, claims, result, whiteDown, blackDown, onTime, resigned] of games) {
  const g = new Game(readFen(fen), { fiftyMoves: rules.startsWith('50'), threefold: rules.endsWith('3') });
  if (g.play(0, 0)) check(fen, 'a1a1', 'refused', 'played');
  let gotReps = String(g.repetitions), gotClaims = String(Number(g.canClaim()));
  for (const m of moves === '-' ? [] : moves.split(' ')) {
    if (!g.play(square(m.slice(0, 2)), square(m.slice(2, 4)), m.slice(4))) { check(fen, 'move', m, 'not legal'); break; }
    gotReps += g.repetitions;
    gotClaims += Number(g.canClaim());
  }
  const [next] = legalMoves(g.position);
  if (g.result !== 'ongoing' && next && g.play(next.from, next.to, next.promotion)) check(fen, 'a move after the end', 'refused', 'played');
  check(fen, 'repetitions', reps, gotReps);
  check(fen, 'claims', claims, gotClaims);
  check(fen, 'result', result, g.result);
  check(fen, 'White down at', whiteDown, g.whiteDownAt);
  check(fen, 'Black down at', blackDown, g.blackDownAt);
  check(fen, "White's flag falls", onTime, g.verdict(true));
  check(fen, 'Black resigns', resigned, g.verdict(false, true));
}

const perfts = lines('perft.tsv');
for (const [fen, depth, count] of perfts) check(fen, 'perft', count, perft(readFen(fen, false), Number(depth)));

console.log(`typescript: ${positions.length} positions, ${games.length} games, ${perfts.length} perfts, ${wrong} wrong`);
process.exitCode = wrong ? 1 : 0;
