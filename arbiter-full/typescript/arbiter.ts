/* Mateless's arbiter, full version, in its simplest form.

   Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
   resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
   when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
   answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:

     1. the material test   the other side has too little material to mate at all;
     2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
                            side runs into a stalemate whatever is played (lock.ts);
     3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                            played in all, in a stalemate or in a position that a rung above proves.
     When the search ends without having met a mate:
     4. the stuck mater     whatever the side plays, the other side has no legal move;
     5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
     6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
                            can come before it does (clock.ts).

   Sound, not complete: what it proves is certain. What it does not prove stays open: the search
   met a mate (then the side can be mated), or it reached its last ply or its budget (then the
   answer is unknown, and the side's opponent is taken to be able to mate).

   A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
   since every later position is reached from this one by legal moves. The game also counts
   repetitions and ends at the move rule and the repetition rule.

   Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
   kept from one search to the next. This version leaves all of that out. The answers are the same,
   and so are the numbers of moves the searches play.

   Squares: a1 = 0, b1 = 1, ..., h8 = 63. */
import { Clock } from './clock.ts';
import { locked, stalematedFlagged } from './lock.ts';
import type { Pieces } from './lock.ts';

export const NONE = -1;   // no square

export interface Position {
  readonly board: string;              // the FEN letter of the man on each square, '.' when empty
  readonly whiteToMove: boolean;
  readonly rooks: readonly number[];   // the rooks that may still castle: White's king side and queen side, then Black's
  readonly enPassant: number;          // the en passant square, only while a legal capture onto it exists
  readonly halfmove: number;           // plies since the last capture or pawn move
}

export interface Move {
  readonly from: number;
  readonly to: number;                 // castling is the king's move onto its own rook
  readonly promotion: string;          // 'q', 'r', 'b', 'n', or ''
}

/* What a proof rests on (material, lock, domino, stuck, deep, rules), or why there is none: the search
   met a mate, its last ply (horizon), or ran out of nodes (budget). */
export type Reason = 'material' | 'lock' | 'domino' | 'stuck' | 'deep' | 'rules' | 'mate' | 'horizon' | 'budget';

export interface Proof {
  readonly proven: boolean;            // the side can never be mated
  readonly reason: Reason;
  readonly nodes: number;              // the moves the searches played
}

const DOMINO_PLIES = 3;
const DOMINO_NODES = 10;
const DEEP_PLIES = 9;
const DEEP_NODES = 5000;
const RULE_PLIES = 40;   // the move rule is asked about from so many plies before it on
const RULE_NODES = 200000;

type Step = readonly [number, number];
const KNIGHT_STEPS: Step[] = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
const ROOK_STEPS: Step[] = [[1, 0], [0, 1], [-1, 0], [0, -1]];
const BISHOP_STEPS: Step[] = [[1, 1], [-1, 1], [-1, -1], [1, -1]];
const KING_STEPS: Step[] = [...ROOK_STEPS, ...BISHOP_STEPS];
const STEPS: Record<string, Step[]> = {   // a rook, a bishop and a queen repeat theirs
  n: KNIGHT_STEPS, k: KING_STEPS, q: KING_STEPS, r: ROOK_STEPS, b: BISHOP_STEPS,
};

/* ---- The board ---- */

const manOf = (kind: string, white: boolean): string => white ? kind.toUpperCase() : kind;   // White's 'n' is 'N'
const isOwn = (man: string, white: boolean): boolean => white ? man >= 'A' && man <= 'Z' : man >= 'a' && man <= 'z';

/* The man on a file and rank: '.' when the square is empty, ' ' off the board. */
function at(board: string, file: number, rank: number): string {
  return file >= 0 && file < 8 && rank >= 0 && rank < 8 ? board[8 * rank + file] : ' ';
}

const count = (board: string, man: string): number => board.split(man).length - 1;

/* The men on dark squares only; a1 is dark. */
function countOnDark(board: string, man: string): number {
  let n = 0;
  for (let sq = 0; sq < 64; sq++) if (board[sq] === man && (sq % 8 + (sq >> 3)) % 2 === 0) n++;
  return n;
}

/* Does a man of White (byWhite = true) or Black attack the square? */
function attacked(board: string, sq: number, byWhite: boolean): boolean {
  const file = sq % 8, rank = sq >> 3;
  const behind = byWhite ? rank - 1 : rank + 1;   // a white pawn attacks from one rank below
  const pawn = manOf('p', byWhite), knight = manOf('n', byWhite), king = manOf('k', byWhite), queen = manOf('q', byWhite);
  if (at(board, file - 1, behind) === pawn || at(board, file + 1, behind) === pawn) return true;
  if (KNIGHT_STEPS.some(([df, dr]) => at(board, file + df, rank + dr) === knight)) return true;
  for (const [df, dr] of KING_STEPS) {
    let f = file + df, r = rank + dr;
    if (at(board, f, r) === king) return true;
    while (at(board, f, r) === '.') { f += df; r += dr; }
    const man = at(board, f, r);
    if (man === queen || man === manOf(df && dr ? 'b' : 'r', byWhite)) return true;
  }
  return false;
}

const inCheck = (board: string, white: boolean): boolean => attacked(board, board.indexOf(manOf('k', white)), !white);

/* ---- Moves ---- */

/* The squares the man on `from` may move to, before asking whether its king is then in check, from
   a1 to h8. */
function targets(p: Position, from: number): number[] {
  const { board, whiteToMove: white } = p;
  const file = from % 8, rank = from >> 3, kind = board[from].toLowerCase();
  const squares: number[] = [];
  if (kind === 'p') {
    const up = white ? 1 : -1;
    if (at(board, file, rank + up) === '.') {
      squares.push(from + 8 * up);
      if (rank === (white ? 1 : 6) && at(board, file, rank + 2 * up) === '.') squares.push(from + 16 * up);
    }
    for (const df of [-1, 1]) {
      const man = at(board, file + df, rank + up), to = from + 8 * up + df;
      if (isOwn(man, !white) || (man === '.' && to === p.enPassant)) squares.push(to);
    }
  } else {
    for (const [df, dr] of STEPS[kind]) {
      let f = file + df, r = rank + dr;
      if (kind !== 'n' && kind !== 'k')
        while (at(board, f, r) === '.') { squares.push(8 * r + f); f += df; r += dr; }
      const man = at(board, f, r);
      if (man === '.' || isOwn(man, !white)) squares.push(8 * r + f);
    }
    if (kind === 'k') squares.push(...p.rooks.slice(white ? 0 : 2, white ? 2 : 4).filter(rook => rook !== NONE));
  }
  return squares.sort((a, b) => a - b);
}

function isCastling(p: Position, m: Move): boolean {
  return p.board[m.from].toLowerCase() === 'k' && isOwn(p.board[m.to], p.whiteToMove);
}

/* The board after a move. */
function moveMen(p: Position, m: Move): string {
  const board = [...p.board], man = board[m.from], first = m.from - m.from % 8;
  if (isCastling(p, m)) {
    const rook = board[m.to], kingSide = m.to > m.from;
    board[m.from] = board[m.to] = '.';
    board[first + (kingSide ? 6 : 2)] = man;
    board[first + (kingSide ? 5 : 3)] = rook;
    return board.join('');
  }
  if (man.toLowerCase() === 'p' && m.from % 8 !== m.to % 8 && board[m.to] === '.')
    board[first + m.to % 8] = '.';   // the pawn taken en passant
  board[m.from] = '.';
  board[m.to] = m.promotion ? manOf(m.promotion, p.whiteToMove) : man;
  return board.join('');
}

/* May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
   else may stand, and the king may not start, pass or land on an attacked square. */
function mayCastle(p: Position, king: number, rook: number): boolean {
  const first = king - king % 8;
  const kingTo = first + (rook > king ? 6 : 2), rookTo = first + (rook > king ? 5 : 3);
  for (let sq = first; sq < first + 8; sq++) {
    const kingPath = sq >= Math.min(king, kingTo) && sq <= Math.max(king, kingTo);
    const rookPath = sq >= Math.min(rook, rookTo) && sq <= Math.max(rook, rookTo);
    if ((kingPath || rookPath) && p.board[sq] !== '.' && sq !== king && sq !== rook) return false;
    if (kingPath && attacked(p.board, sq, !p.whiteToMove)) return false;
  }
  return true;
}

function isLegal(p: Position, m: Move): boolean {
  if (isCastling(p, m) && !mayCastle(p, m.from, m.to)) return false;
  return !inCheck(moveMen(p, m), p.whiteToMove);
}

/* The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. They
   are found one by one, as they are asked for. */
export function* legalMoves(p: Position): Generator<Move> {
  for (let from = 0; from < 64; from++) {
    if (!isOwn(p.board[from], p.whiteToMove)) continue;
    for (const to of targets(p, from)) {
      const m = { from, to, promotion: '' };
      if (!isLegal(p, m)) continue;
      if (p.board[from].toLowerCase() === 'p' && (to < 8 || to >= 56))
        for (const promotion of 'qrbn') yield { from, to, promotion };
      else yield m;
    }
  }
}

const hasLegalMove = (p: Position): boolean => !legalMoves(p).next().done;

/* Can the side to move legally capture onto the en passant square? */
function canCaptureEnPassant(p: Position, square: number): boolean {
  const file = square % 8, rank = p.whiteToMove ? 4 : 3;   // the rank its pawns capture from
  return [-1, 1].some(df => at(p.board, file + df, rank) === manOf('p', p.whiteToMove)
    && isLegal(p, { from: 8 * rank + file + df, to: square, promotion: '' }));
}

/* The position after a legal move. */
export function afterMove(p: Position, m: Move): Position {
  const kind = p.board[m.from].toLowerCase();
  const capture = p.board[m.to] !== '.' && !isCastling(p, m);
  const q = {
    board: moveMen(p, m),
    whiteToMove: !p.whiteToMove,
    // A castling right goes when its king moves, or its rook moves or is taken.
    rooks: p.rooks.map((rook, i) => {
      const kingMoved = kind === 'k' && (i < 2) === p.whiteToMove;
      return kingMoved || rook === m.from || rook === m.to ? NONE : rook;
    }),
    enPassant: NONE,
    halfmove: kind === 'p' || capture ? 0 : p.halfmove + 1,
  };
  const passed = (m.from + m.to) / 2;
  if (kind === 'p' && Math.abs(m.to - m.from) === 16 && canCaptureEnPassant(q, passed)) q.enPassant = passed;
  return q;
}

/* The number of lines of `depth` legal moves. */
export function perft(p: Position, depth: number): number {
  if (depth === 0) return 1;
  let total = 0;
  for (const m of legalMoves(p)) total += depth === 1 ? 1 : perft(afterMove(p, m), depth - 1);
  return total;
}

/* Two positions are the same when their keys are: the halfmove clock does not count. */
const key = (p: Position): string => [p.board, p.whiteToMove, ...p.rooks, p.enPassant].join(' ');

/* ---- Reading a FEN ---- */

const allIn = (field: string, allowed: string): boolean => [...field].every(c => allowed.includes(c));

/* A field that must be a number or "-": its value (at most 9999), 0 for "-". */
function number(field: string): number {
  if (field === '-') return 0;
  if (!allIn(field, '0123456789')) throw new Error('syntax');
  return Math.min(Number(field), 9999);
}

/* The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
   rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
   stands on another file than the rights before it have given: both colours start alike. */
function readCastling(field: string, board: string): number[] {
  const rooks = [NONE, NONE, NONE, NONE];
  let kingFile = NONE;
  const rookFiles = [NONE, NONE];   // king side, queen side
  for (const c of field === '-' ? '' : field) {
    const white = isOwn(c, true), letter = c.toLowerCase();
    const first = white ? 0 : 56, row = board.slice(first, first + 8), rook = manOf('r', white);
    const king = row.indexOf(manOf('k', white));
    if (king < 0) continue;
    const file = letter === 'k' ? row.lastIndexOf(rook) : letter === 'q' ? row.indexOf(rook) : 'abcdefgh'.indexOf(letter);
    if (row[file] !== rook || (letter === 'k' && file < king) || (letter === 'q' && file > king)) continue;
    const side = file > king ? 0 : 1;
    if (kingFile !== NONE && kingFile !== king) continue;
    if (rookFiles[side] !== NONE && rookFiles[side] !== file) continue;
    kingFile = king;
    rookFiles[side] = file;
    rooks[(white ? 0 : 2) + side] = first + file;
  }
  return rooks;
}

/* Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
   missing pawns could have become (a bishop never changes colour); or pawns off their files by more
   captures than the other side has lost men. Empty when there is nothing of the kind. */
function materialProblem(board: string): string {
  const men = (white: boolean): number => [...board].filter(man => isOwn(man, white)).length;
  for (const white of [true, false]) {
    const pawns = count(board, manOf('p', white));
    const dark = countOnDark(board, manOf('b', white)), light = count(board, manOf('b', white)) - dark;
    const beyond = [count(board, manOf('q', white)) - 1, count(board, manOf('r', white)) - 2,
      count(board, manOf('n', white)) - 2, dark - 1, light - 1];
    if (pawns > 8) return 'pawns';
    if (men(white) > 16) return 'pieces';
    if (beyond.reduce((sum, n) => sum + Math.max(0, n), 0) > 8 - pawns) return 'promo';
  }
  for (const white of [true, false]) {
    /* fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
       h-file, from the first j starting files, one pawn from each. */
    let fewest = [0, 0, 0, 0, 0, 0, 0, 0, 0];
    for (let file = 0; file < 8; file++)
      for (let rank = 1; rank < 7; rank++) {
        if (at(board, file, rank) !== manOf('p', white)) continue;
        const next = [99];
        for (let j = 1; j <= 8; j++) next.push(Math.min(next[j - 1], fewest[j - 1] + Math.abs(file - (j - 1))));
        fewest = next;
      }
    if (fewest[8] > 16 - men(!white)) return 'captures';
  }
  return '';
}

type Put = readonly [number, string];   // a man put on a square

/* With these men put on the board, is the king of White (white = true) or Black out of check? */
function safeWith(board: string, white: boolean, puts: Put[]): boolean {
  const changed = [...board];
  for (const [square, man] of puts) changed[square] = man;
  return !inCheck(changed.join(''), white);
}

/* Did the check on the side to move come from a last move? True when some move of the other side,
   the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
   advance it records; with quiet, only moves that leave the halfmove clock running. */
function checkExplained(p: Position, enPassant: number, quiet: boolean): boolean {
  const b = p.board, white = p.whiteToMove, mover = !white;
  const pawn = manOf('p', mover), up = mover ? 8 : -8;   // the way the mover's pawns go
  const safe = (...puts: Put[]): boolean => safeWith(b, white, puts);
  if (enPassant !== NONE) return safe([enPassant - up, pawn], [enPassant + up, '.']);
  const men = [...b].filter(man => isOwn(man, white)).length;
  /* What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
     passant, and a pawn that promoted: each only if a man or a pawn is missing. */
  const taken = men < 16 && !quiet ? manOf('n', white) : '.';
  const passant = men < 16 && count(b, manOf('p', white)) < 8, promoted = count(b, pawn) < 8;
  for (let to = 0; to < 64; to++) {
    const man = b[to], kind = man.toLowerCase();
    if (!isOwn(man, mover)) continue;
    const file = to % 8, rank = to >> 3, behind = to - up;
    const height = mover ? rank : 7 - rank;   // the rank, counted from the mover's side
    const promotion = promoted && kind !== 'k' && height === 7;
    if (!quiet && (kind === 'p' ? height >= 2 : promotion)) {
      // a pawn's advance, or its capture (promoting on the last rank)
      if (b[behind] === '.' && safe([behind, pawn], [to, '.'])) return true;
      if (kind === 'p' && height === 3 && b[behind] === '.' && b[behind - up] === '.'
        && safe([behind - up, pawn], [to, '.'])) return true;
      for (const df of [-1, 1]) {
        if (at(b, file + df, behind >> 3) !== '.') continue;
        if (taken !== '.' && safe([behind + df, pawn], [to, taken])) return true;
        if (kind === 'p' && passant && height === 5 && b[behind] === '.'
          && safe([behind + df, pawn], [to, '.'], [behind, manOf('p', white)])) return true;
      }
    }
    if (kind === 'p') continue;
    for (const [df, dr] of STEPS[kind]) {   // a piece's move
      for (let f = file + df, r = rank + dr; at(b, f, r) === '.'; f += df, r += dr) {
        if (safe([8 * r + f, man], [to, taken])) return true;
        if (kind === 'n' || kind === 'k') break;
      }
    }
    if (kind === 'k' && height === 0 && (file === 2 || file === 6)) {   // castling, from any files
      const rook = file === 6 ? to - 1 : to + 1, first = 8 * rank;
      if (b[rook] !== manOf('r', mover)) continue;
      const free = (sq: number): boolean => b[sq] === '.' || sq === to || sq === rook;
      for (let kf = 1; kf <= 6; kf++)
        for (let rf = 0; rf <= 7; rf++) {
          if (file === 6 ? rf <= kf : rf >= kf) continue;
          if (!free(first + kf) || !free(first + rf)) continue;
          if (safe([to, '.'], [rook, '.'], [first + kf, man], [first + rf, b[rook]])) return true;
        }
    }
  }
  return false;
}

/* Reads a FEN. Throws an Error whose message says why it is refused: syntax, kings, pawnrank,
   oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict). */
export function readFen(fen: string, strict = true): Position {
  // the fields; those after the side to move may be missing
  const fields = fen.trim().split(/\s+/);
  if (fields.length < 2) throw new Error('syntax');
  const [placement, side, castling = '-', ep = '-', clock = '-', moves = '-'] = fields;

  // the board
  const rows = placement.split('/');
  if (rows.length !== 8) throw new Error('syntax');
  let board = '';
  for (const row of rows.reverse()) {
    if (!allIn(row, 'pnbrqkPNBRQK12345678')) throw new Error('syntax');
    const squares = row.replace(/\d/g, n => '.'.repeat(Number(n)));
    if (squares.length !== 8) throw new Error('syntax');
    board += squares;
  }

  // the other fields
  if (side !== 'w' && side !== 'b') throw new Error('syntax');
  if (castling !== '-' && !allIn(castling, 'KQkqABCDEFGHabcdefgh')) throw new Error('syntax');
  if (!/^(-|[a-h][1-8])$/.test(ep)) throw new Error('syntax');
  let halfmove = number(clock);
  number(moves);
  if (count(board, 'K') !== 1 || count(board, 'k') !== 1) throw new Error('kings');
  if (/p/i.test(board.slice(0, 8) + board.slice(56))) throw new Error('pawnrank');
  const white = side === 'w', rooks = readCastling(castling, board);

  // The en passant square stands only behind a pawn that has just advanced two squares.
  let square = NONE;
  if (ep !== '-' && ep[1] === (white ? '6' : '3') && halfmove === 0) {
    const up = white ? 8 : -8, s = 8 * (Number(ep[1]) - 1) + 'abcdefgh'.indexOf(ep[0]);
    if (board[s] === '.' && board[s + up] === '.' && board[s - up] === manOf('p', !white)) square = s;
  }

  const p = { board, whiteToMove: white, rooks, enPassant: NONE, halfmove };
  if (inCheck(board, !white)) throw new Error('oppcheck');
  if (strict) {
    const problem = materialProblem(board);
    if (problem) throw new Error(problem);
    if (square !== NONE && !checkExplained(p, square, false)) square = NONE;
    if (square === NONE && inCheck(board, white) && !(halfmove > 0 && checkExplained(p, NONE, true))) {
      if (!checkExplained(p, NONE, false)) throw new Error('checks');
      halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
    }
  }
  if (square !== NONE && !canCaptureEnPassant(p, square)) square = NONE;
  return { ...p, enPassant: square, halfmove };
}

/* ---- The static tests ---- */

/* 1. The material test: has the side that would mate too little material to mate at all? */
function materialTest(p: Position, white: boolean): boolean {
  const b = p.board, mater = !white;
  if (count(b, manOf('q', mater)) + count(b, manOf('r', mater)) > 0) return false;
  const knights = count(b, manOf('n', mater)), bishops = count(b, manOf('b', mater));
  if (knights + bishops === 0) return count(b, manOf('p', mater)) === 0;   // a king, or a king and pawns
  if (count(b, 'P') + count(b, 'p') > 0) return false;
  const ownKnights = count(b, manOf('n', white)), ownBishops = count(b, manOf('b', white));
  if (knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
    return knights === 1 && bishops === 0 && ownKnights + ownBishops + count(b, manOf('r', white)) === 0;
  // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
  const dark = countOnDark(b, manOf('b', mater)), ownDark = countOnDark(b, manOf('b', white));
  if (dark > 0 && dark < bishops) return false;
  return ownKnights === 0 && (dark > 0 ? ownBishops - ownDark : ownDark) === 0;
}

/* 2. What the lock detector (lock.ts) reads from this position. */
function piecesOf(p: Position): Pieces {
  const set = (man: string): bigint => [...p.board].reduce((s, m, sq) => m === man ? s | 1n << BigInt(sq) : s, 0n);
  return {
    whitePawns: set('P'), blackPawns: set('p'), whiteKing: set('K'), blackKing: set('k'),
    whiteBishops: set('B'), blackBishops: set('b'), whiteKnights: set('N'), blackKnights: set('n'),
    whiteRooks: set('R'), blackRooks: set('r'), whiteQueens: set('Q'), blackQueens: set('q'),
    whiteToMove: p.whiteToMove, enPassant: p.enPassant !== NONE,
    whiteCastles: p.rooks[0] !== NONE || p.rooks[1] !== NONE, blackCastles: p.rooks[2] !== NONE || p.rooks[3] !== NONE,
  };
}

/* Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
   move while an en passant capture stood, and a step out of a pawn's check. While an en passant
   capture stands they are not asked. */
function testsChange(p: Position, q: Position): boolean {
  if (q.enPassant !== NONE) return false;
  const king = p.board.indexOf(manOf('k', p.whiteToMove)), ahead = (king >> 3) + (p.whiteToMove ? 1 : -1);
  const pawnCheck = [-1, 1].some(df => at(p.board, king % 8 + df, ahead) === manOf('p', !p.whiteToMove));
  return q.halfmove === 0 || p.enPassant !== NONE || pawnCheck;
}

/* ---- The searches ---- */

const NOWHERE: ReadonlySet<string> = new Set();

/* What a search keeps. */
class Search {
  readonly white: boolean;                 // the side asked about
  readonly budget: number;                 // the moves it may play
  readonly drawn: ReadonlySet<string>;     // where the repetition rule ends the game
  nodes = 0;                               // the moves played so far
  reason: Reason = 'budget';               // why it fails, once it does
  readonly seen = new Map<string, number>();   // the positions met, with their halfmove clocks

  constructor(white: boolean, budget: number, drawn: ReadonlySet<string> = NOWHERE) {
    this.white = white;
    this.budget = budget;
    this.drawn = drawn;
  }

  fails(reason: Reason): boolean {
    this.reason = reason;
    return false;
  }

  /* 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every
     line from this position end without a mate, within `depth` plies? changed: can the static tests
     say something new here? */
  domino(p: Position, depth: number, changed = false): boolean {
    const now = key(p);
    if (this.drawn.has(now) || this.seen.has(now)) return true;
    this.seen.set(now, p.halfmove);
    if (changed && (materialTest(p, this.white) || locked(piecesOf(p), this.white))) return true;
    if (!hasLegalMove(p))   // a mate of the side asked about; if not, a stalemate or a mate of the other side
      return !inCheck(p.board, this.white) || this.fails('mate');
    if (depth === 0) return this.fails('horizon');
    for (const m of legalMoves(p)) {
      if (this.nodes === this.budget) return this.fails('budget');
      this.nodes++;
      const q = afterMove(p, m);
      if (!this.domino(q, depth - 1, testsChange(p, q))) return false;
    }
    return true;
  }

  /* 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
     move starts the clock again; what can follow that move the ladder says. Does every line from
     this position end without a mate, and with every such move leading where no mate can follow?
     clock: the bound (clock.ts), or null; dead: the positions after such moves where none can. */
  outlasts(p: Position, moveRule: number, clock: Clock | null, dead: Set<string>): boolean {
    const now = key(p), met = this.seen.get(now);
    // met with as many plies left, or more
    if (this.drawn.has(now) || (met !== undefined && met <= p.halfmove)) return true;
    this.seen.set(now, p.halfmove);
    const left = moveRule - p.halfmove;
    if (left <= 0 || (clock && !clock.inTime(p.board, p.whiteToMove, left))) return true;
    const after = [...legalMoves(p)].map(m => afterMove(p, m));
    for (const quiet of [false, true])   // the captures and pawn moves first
      for (const q of after) {
        if (q.halfmove > 0 !== quiet) continue;
        if (this.nodes >= this.budget) return this.fails('budget');
        this.nodes++;
        if (q.whiteToMove === this.white && inCheck(q.board, this.white) && !hasLegalMove(q)) return this.fails('mate');
        if (quiet) {
          if (!this.outlasts(q, moveRule, clock, dead)) return false;
        } else if (!dead.has(key(q))) {
          const proof = cannotBeMated(q, this.white);
          this.nodes += proof.nodes;
          if (!proof.proven) return this.fails('horizon');
          dead.add(key(q));
        }
      }
    return true;
  }
}

/* 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
   of them a move after any move of the side asked about. Not asked while that side may castle, nor
   where the game is over. */
function stuckMater(p: Position, white: boolean): boolean {
  if (p.whiteToMove !== white || (white ? p.rooks.slice(0, 2) : p.rooks.slice(2)).some(rook => rook !== NONE)) return false;
  if ([...'nbrq'].some(kind => p.board.includes(manOf(kind, !white)))) return false;
  for (const m of legalMoves(p)) if (hasLegalMove(afterMove(p, m))) return false;
  return true;
}

/* Can White (white = true) or Black never be mated, whatever legal moves are played?
   moveRule: the plies without a capture or a pawn move at which the game ends by itself (150 or 100;
   0: it does not). For a Game: drawn, the positions where the repetition rule ends it, and changed,
   whether the static tests can say something new here. */
export function cannotBeMated(p: Position, white: boolean, moveRule = 0, drawn = NOWHERE, changed = true): Proof {
  if (changed && materialTest(p, white)) return { proven: true, reason: 'material', nodes: 0 };
  const pieces = piecesOf(p);
  if ((changed && locked(pieces, white)) || stalematedFlagged(pieces, white)) return { proven: true, reason: 'lock', nodes: 0 };
  const first = new Search(white, DOMINO_NODES);
  if (first.domino(p, DOMINO_PLIES)) return { proven: true, reason: 'domino', nodes: first.nodes };
  let last = first, nodes = first.nodes, proven = false;
  if (first.reason !== 'mate') {
    if (stuckMater(p, white)) return { proven: true, reason: 'stuck', nodes };
    last = new Search(white, DEEP_NODES);
    proven = last.domino(p, DEEP_PLIES);
    nodes += last.nodes;
    if (proven) return { proven, reason: 'deep', nodes };
  } else if (nodes === 0) {
    return { proven: false, reason: 'mate', nodes };   // mated already
  }
  if (moveRule && p.halfmove + RULE_PLIES >= moveRule) {
    last = new Search(white, RULE_NODES, drawn);
    proven = last.outlasts(p, moveRule, p.rooks.some(rook => rook !== NONE) ? null : new Clock(p.board, white), new Set());
    nodes += Math.min(last.nodes, RULE_NODES);
  } else if (drawn.size > 0) {
    last = new Search(white, first.reason === 'mate' ? DOMINO_NODES : DEEP_NODES, drawn);
    proven = last.domino(p, DEEP_PLIES);
    nodes += last.nodes;
  }
  return { proven, reason: proven ? 'rules' : last.reason, nodes };
}

/* ---- A game ---- */

/* A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
   fiftyMoves; and at fivefold repetition, or at threefold with threefold. */
export class Game {
  position: Position;
  readonly fiftyMoves: boolean;
  readonly threefold: boolean;
  result = 'ongoing';   // until the game ends
  ply = 0;              // plies played
  repetitions = 1;      // how many times the position has occurred
  whiteDownAt = NONE;   // the ply at which each side was proven unable to mate
  blackDownAt = NONE;
  #history: string[];   // the positions since the last capture or pawn move

  constructor(position: Position, { fiftyMoves = false, threefold = false } = {}) {
    this.position = position;
    this.fiftyMoves = fiftyMoves;
    this.threefold = threefold;
    this.#history = [key(position)];
    this.#judge(true);
  }

  /* Plays a move and brings the result up to date; false when it is not legal or the game is over. */
  play(from: number, to: number, promotion = ''): boolean {
    if (this.result !== 'ongoing') return false;
    const move = [...legalMoves(this.position)].find(m => m.from === from && m.to === to && m.promotion === promotion);
    if (!move) return false;
    const before = this.position;
    this.position = afterMove(before, move);
    this.ply++;
    // A position before a capture or a pawn move can never come back.
    if (this.position.halfmove === 0) this.#history = [];
    const now = key(this.position);
    this.#history.push(now);
    this.repetitions = this.#history.filter(k => k === now).length;
    this.#judge(testsChange(before, this.position));
    return true;
  }

  /* How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
     a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
     the game. changed: can the static tests say something new? */
  #judge(changed: boolean): void {
    const p = this.position;
    if (!hasLegalMove(p)) {
      if (!inCheck(p.board, p.whiteToMove)) this.result = 'stalemate';
      else this.result = p.whiteToMove ? 'black checkmates' : 'white checkmates';
      return;
    }
    const moveRule = this.fiftyMoves ? 100 : 150, repetition = this.threefold ? 3 : 5;
    const before = this.#history.slice(0, -1);   // the positions before this one, and those that need to occur only once more
    const drawn = new Set(before.filter(k => before.filter(other => other === k).length >= repetition - 1));
    if (this.whiteDownAt === NONE && cannotBeMated(p, false, moveRule, drawn, changed).proven) this.whiteDownAt = this.ply;
    if (this.blackDownAt === NONE && cannotBeMated(p, true, moveRule, drawn, changed).proven) this.blackDownAt = this.ply;
    if (p.halfmove >= moveRule) this.result = this.fiftyMoves ? '50-move rule' : '75-move rule';
    else if (this.repetitions >= repetition) this.result = this.threefold ? 'threefold repetition' : 'fivefold repetition';
    else if (this.whiteDownAt !== NONE && this.blackDownAt !== NONE) this.result = 'dead position';
  }

  /* May the player to move claim a draw (the 50-move rule or threefold repetition)? */
  canClaim(): boolean {
    return this.result === 'ongoing' && (this.position.halfmove >= 100 || this.repetitions >= 3);
  }

  /* The result if the flag of White (white = true) or Black falls now, or that side resigns. */
  verdict(white: boolean, resigns = false): string {
    if (this.result !== 'ongoing') return this.result;
    const opponentDownAt = white ? this.blackDownAt : this.whiteDownAt;
    if (opponentDownAt !== NONE) return resigns ? 'draw on resignation' : 'draw on time';   // it can never mate
    return (white ? 'black wins ' : 'white wins ') + (resigns ? 'by resignation' : 'on time');
  }
}
