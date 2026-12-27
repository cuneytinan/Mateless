'use strict';
/* Writes arbiter/positions.tsv, arbiter/games.tsv and arbiter/perft.tsv: what every version of the
   arbiter (arbiter/) is tested on. Every answer in them is mateless.js's own.
     node tools/arbiter-tests.js            writes the three files (the same files every time)
     node tools/arbiter-tests.js --full     writes arbiter-full/'s: the full version's
                                            (site/second/mateless.js), and positions near a move rule
     node tools/arbiter-tests.js --check    says whether all of them are up to date
     node tools/arbiter-tests.js [--full] --out <folder> [--seed <n>] [--scale <n>]
                                            other files of the same kind, <scale> times as long
   positions.tsv    FEN, how it is read (strict or loose; in the full version's, "loose 150": asked
                    under the 75-move rule, "loose 100" under the 50-move rule), then either why it
                    is refused, or:
                    what was read (the files of the rooks that may castle, the en passant square,
                    the halfmove clock) and the proof for White and for Black: the rung that proves
                    it can never be mated or why none does, and the nodes the search played.
   games.tsv        FEN, the rules the game ends at (moves and repetition), the moves, the
                    repetitions of every position (a digit each), where a draw may be claimed (0 or
                    1 each), the result, the ply at which White and Black were proven unable to mate
                    (-1: never), the result if White's flag falls at the end, and if Black resigns.
   perft.tsv        FEN, depth, the number of lines of legal moves (standard chess and Chess960; read
                    loose: one of the Chess Programming Wiki's positions is composed). The counts others
                    published stand in it too, as far as 30,000 lines.
   arbiter/perft-published.tsv, the counts others published, is not written here; arbiter-full/'s is
   its copy. */
const fs = require('fs'), path = require('path'), zlib = require('zlib');
const FULL = process.argv.includes('--full'), NAME = FULL ? 'site/second/mateless.js' : 'mateless.js';
const E = require('../' + NAME);
const ROOT = path.join(__dirname, '..');
const arg = name => { const i = process.argv.indexOf(name); return i < 0 ? null : process.argv[i + 1]; };
const SCALE = +(arg('--scale') || 1), OUT = arg('--out') || path.join(ROOT, FULL ? 'arbiter-full' : 'arbiter');

let rng = +(arg('--seed') || 20261226);
const rand = () => { rng ^= rng << 13; rng ^= rng >>> 17; rng ^= rng << 5; return (rng >>> 0) / 4294967296; };
const ri = n => Math.floor(rand() * n);
const pick = a => a[ri(a.length)];
const shuffle = a => { for (let i = a.length - 1; i > 0; i--) { const j = ri(i + 1); [a[i], a[j]] = [a[j], a[i]]; } return a; };
const START = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

// ─── Labels ──────────────────────────────────────────────────────────────────────────────

const SHREDDER = { K: 'H', Q: 'A', k: 'h', q: 'a' };
function proofText(pos, flagged, moveRule) {
  const p = E.proveCannotBeMated(pos, flagged, FULL ? { moveRule } : {});
  const why = !p.proven ? p.failure : p.staticProof ? (E.materialCannotMate(pos, flagged) ? 'material' : 'lock')
    : p.stuck ? 'stuck' : p.ruled ? 'rules' : p.deep ? 'deep' : 'domino';
  return why + ' ' + p.nodes;
}
function label(fen, strict, moveRule = 0) {
  const r = E.fromFen(fen, { strict });
  if (r.error) return r.error;
  const f = E.toFen(r.position).split(' ');
  const read = f[2].replace(/[KQkq]/g, c => SHREDDER[c]) + ' ' + f[3] + ' ' + Math.min(9999, +f[4]);
  return read + '\t' + proofText(r.position, E.WHITE, moveRule) + '\t' + proofText(r.position, E.BLACK, moveRule);
}

// ─── Boards as 64 characters, a1 first; '.' is empty ─────────────────────────────────────────

function parse(fen) {
  const a = Array(64).fill('.');
  let sq = 56;
  for (const c of fen.split(' ')[0]) { if (c === '/') sq -= 16; else if (/\d/.test(c)) sq += +c; else a[sq++] = c; }
  return a;
}
function placement(a) {
  const rows = [];
  for (let r = 7; r >= 0; r--) rows.push(a.slice(8 * r, 8 * r + 8).join('').replace(/\.+/g, m => m.length));
  return rows.join('/');
}

// ─── Random games, standard and Chess960 ─────────────────────────────────────────────────

const PROMOTIONS = [[E.QUEEN, 'q'], [E.ROOK, 'r'], [E.BISHOP, 'b'], [E.KNIGHT, 'n']];
function start960() {
  const c = E.chess960Arrangement(ri(960)), back = typeof c === 'string' ? c.toLowerCase() : c.join('').toLowerCase();
  const rooks = [back.lastIndexOf('r'), back.indexOf('r')].map(f => 'abcdefgh'[f]).join('');
  return `${back}/pppppppp/8/8/8/8/PPPPPPPP/${back.toUpperCase()} w ${rooks.toUpperCase()}${rooks} - 0 1`;
}
/* One random move of a position; `lively` prefers captures, checks and castling now and then. */
function randomMove(pos, last) {
  const ms = E.legalMoves(pos);
  if (last && rand() < 0.45) {                       // back where the man came from: positions repeat
    const m = ms.find(x => x.from === last.to && x.to === last.from);
    if (m) return m;
  }
  if (rand() < 0.3) {
    const some = ms.filter(m => pos.board[m.to] || m.castle || m.promotion);
    if (some.length) return pick(some);
  }
  return pick(ms);
}
const uci = (m, letter) => E.squareName(m.from) + E.squareName(m.to) + (m.promotion ? letter : '');

/* The ways the last move can have given the check on the side to move (fen.js's checksExplained,
   the kinds of move told apart), and the ways it only seems to: with a man or a pawn too many for
   it, or from a rank it cannot come from. The positions of `checks` are picked by them, so that
   every kind of move is somewhere the only one that explains a check. */
function explanations(a, side) {
  const white = side === 'w', mover = p => p !== '.' && (p === p.toUpperCase()) !== white, up = white ? -8 : 8;
  const letter = (k, w) => w ? k.toUpperCase() : k, king = a.indexOf(letter('k', white));
  const at = (f, r) => f >= 0 && f < 8 && r >= 0 && r < 8 ? a[8 * r + f] : ' ';
  const attacked = b => {
    const on = (f, r) => f >= 0 && f < 8 && r >= 0 && r < 8 ? b[8 * r + f] : ' ', f0 = king & 7, r0 = king >> 3, m = k => letter(k, !white);
    for (const df of [-1, 1]) if (on(f0 + df, r0 + (white ? 1 : -1)) === m('p')) return true;
    for (const [x, y] of KNIGHT) if (on(f0 + x, r0 + y) === m('n')) return true;
    for (const [x, y] of KING) {
      let f = f0 + x, r = r0 + y;
      if (on(f, r) === m('k')) return true;
      while (on(f, r) === '.') { f += x; r += y; }
      if (on(f, r) === m('q') || on(f, r) === m(x && y ? 'b' : 'r')) return true;
    }
    return false;
  };
  const kinds = new Set(), back = (kind, ...puts) => { const b = a.slice(); for (const [q, p] of puts) b[q] = p; if (!attacked(b)) kinds.add(kind); };
  const own = a.filter(p => p !== '.' && !mover(p)), full = own.length > 15, pawns = own.filter(p => /p/i.test(p)).length > 7;
  const all8 = a.filter(p => p === letter('p', !white)).length > 7, P = letter('p', !white), N = letter('n', white);
  for (let to = 0; to < 64; to++) {
    if (!mover(a[to])) continue;
    const k = a[to].toLowerCase(), file = to & 7, rank = to >> 3, behind = to - up, height = white ? 7 - rank : rank;
    if (k === 'p' || (k !== 'k' && height === 7)) {
      const how = k === 'p' ? (height < 2 ? 'first rank' : '') : all8 ? 'promotion, 8 pawns' : 'promotion';
      if (a[behind] === '.') back(how || 'advance', [behind, P], [to, '.']);
      if (k === 'p' && height > 2 && a[behind] === '.' && a[behind - up] === '.') back(height === 3 ? 'two squares' : 'two squares, wrong rank', [behind - up, P], [to, '.']);
      for (const df of [-1, 1]) if (at(file + df, behind >> 3) === '.') {
        back((how || 'pawn') + (full ? ' takes, 16 men' : ' takes'), [behind + df, P], [to, N]);
        if (k === 'p' && height === 5 && a[behind] === '.') back(full ? 'en passant, 16 men' : pawns ? 'en passant, 8 pawns' : 'en passant', [behind + df, P], [to, '.'], [behind, letter('p', white)]);
      }
    }
    if (k === 'p') continue;
    for (const [x, y] of k === 'n' ? KNIGHT : KING) {
      if ((k === 'r' && x && y) || (k === 'b' && !(x && y))) continue;
      for (let f = file + x, r = rank + y; at(f, r) === '.'; f += x, r += y) {
        back('piece', [8 * r + f, a[to]], [to, '.']);
        back(full ? 'piece takes, 16 men' : 'piece takes', [8 * r + f, a[to]], [to, N]);
        if ('nk'.includes(k)) break;
      }
    }
    if (k === 'k' && height === 0 && (file === 2 || file === 6)) {
      const rook = file === 6 ? to - 1 : to + 1, R = letter('r', !white), free = q => a[q] === '.' || q === to || q === rook;
      if (a[rook] === R) for (let kf = 1; kf < 7; kf++) for (let rf = 0; rf < 8; rf++)
        if ((file === 6 ? rf > kf : rf < kf) && free(8 * rank + kf) && free(8 * rank + rf))
          back(kf === 4 ? 'castling' : 'castling, 960', [to, '.'], [rook, '.'], [8 * rank + kf, a[to]], [8 * rank + rf, R]);
    }
  }
  if (kinds.has('piece')) kinds.delete('piece takes');       // the same move back; only the clock tells them apart
  return [...kinds].sort().join(', ');
}
const KNIGHT = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
const KING = [[1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1]];

// ─── Lines picked one by one ───────────────────────────────────────────────────────────────

/* tools/arbiter-picked.tsv: positions, games and perfts that notice a mistake the others let through.
   Mistakes were put into the C versions on purpose, thousands of them, one at a time (a sign, a
   number, a comparison); for each one that these files did not notice, and a large set of the same
   kind did, a line of that set stands there. */
const PICKED_LINES = fs.readFileSync(path.join(__dirname, 'arbiter-picked.tsv'), 'utf8').split('\n').filter(l => l && l[0] !== '#')
  .map(l => l.split('\t')).filter(f => f[0] === (FULL ? 'full' : 'fast'));
const picked = file => SCALE === 1 ? PICKED_LINES.filter(f => f[1] === file).map(f => f.slice(2)) : [];

// ─── positions.tsv ─────────────────────────────────────────────────────────────────────────

function positionPool() {
  const pool = [];                                   // [fen, strict]
  pool.checks = new Set();                           // those kept whatever their kind (positions)
  const add = (fen, strict = true) => pool.push([fen, strict]);
  // real games: the Lichess timeouts (locks, forced lines, bare material) and chasolver's positions
  const rows = zlib.gunzipSync(fs.readFileSync(path.join(ROOT, 'data', 'chasolver_unfair_games_2026-11-19.csv.gz'))).toString().split('\n').slice(1);
  for (let i = 0; i < 6000 * SCALE; i++) { const fen = pick(rows).split(',')[4]; if (fen) add(fen.trim()); }
  const labelled = f => fs.readFileSync(path.join(ROOT, 'test', 'chasolver', f), 'utf8').split('\n').filter(l => /^(WB|W-|-B|--) /.test(l)).map(l => l.slice(3).trim());
  const lichess = labelled('lichess.txt'), composed = labelled('positions.txt');
  for (let i = 0; i < 3000 * SCALE; i++) add(pick(lichess));
  for (const fen of composed) { add(fen, false); add(fen, true); }
  // the lock detector's own test positions: locks and near misses, and every kind of small change to them
  // the lock detector's own positions, the first 36,291: what is added at their end does not change these files
  const locks = fs.readFileSync(path.join(ROOT, 'lock', 'positions.tsv'), 'utf8').split('\n').filter(l => l && l[0] !== '#').slice(0, 36291).map(l => l.split('\t')[0]);
  const withEp = locks.filter(f => / [a-h][36] /.test(f));
  for (let i = 0; i < 500 * SCALE; i++) { const fen = pick(withEp), f = fen.split(' '); add(fen); f[3] = '-'; add(f.join(' ')); }
  for (let i = 0; i < 5000 * SCALE; i++) {
    const a = parse(pick(locks)), t = ri(5), sq = ri(64), side = pick('wb');
    if (t === 1) { const empty = [...a.keys()].filter(q => a[q] === '.'); a[pick(empty)] = pick('nNrRqQbB'); }   // a piece to take
    else if (t === 2 && 'pPbB'.includes(a[sq])) a[sq] = '.';
    else if (t === 3 && a[sq] === '.' && sq > 7 && sq < 56) a[sq] = pick('pP');
    else if (t === 4) { const k = a.indexOf(pick('Kk')), to = k + pick([-9, -8, -7, -1, 1, 7, 8, 9]); if (a[to] === '.' && Math.abs((to & 7) - (k & 7)) < 2) { a[to] = a[k]; a[k] = '.'; } }
    add(placement(a) + ' ' + side + ' - - ' + pick([0, 0, 1, 12]) + ' 60', rand() < 0.5);
  }
  // games: every fourth position or so, standard and Chess960; en passant, castling, checks, promotions
  for (let g = 0; g < 400 * SCALE; g++) {
    let pos = E.fromFen(g % 2 ? start960() : START).position;
    for (let ply = 0, n = 40 + ri(160); ply < n && E.hasLegalMove(pos) && pos.halfmove < 150; ply++) {
      const m = randomMove(pos, null), p = pick(PROMOTIONS);
      pos = E.makeMove(pos, pos.clone(), m.from, m.to, p[0]);
      const special = pos.ep !== E.NO_SQUARE || E.inCheck(pos) || m.castle;
      if (rand() < (special ? 0.35 : 0.04)) {
        const fen = E.toFen(pos, 1 + (ply >> 1)), f = fen.split(' ');
        add(fen);
        if (rand() < 0.2) { f[2] = pick(['KQkq', 'Kq', 'HAha', 'GBgb', 'Q', 'k', 'KK', 'aAhH', 'BGbg', 'FCfc', '-']); add(f.join(' ')); }
        if (rand() < 0.2) { f[3] = pick('abcdefgh') + pick('36'); add(f.join(' ')); }
        if (pos.ep !== E.NO_SQUARE) {                 // an en passant square, and what makes it none
          const up = pos.side === E.WHITE ? 8 : -8, a = parse(fen), t = ri(6);
          if (t === 0) a[pos.ep + up] = pick('nNbB'); else if (t === 1) a[pos.ep] = pick('nN'); else if (t === 2) a[pos.ep - up] = pick('.nN');
          else if (t === 3) f[4] = String(pick([1, 2, 30])); else if (t === 4) f[1] = f[1] === 'w' ? 'b' : 'w'; else f[3] = f[3][0] + (f[3][1] === '3' ? '6' : '3');
          f[0] = placement(a); add(f.join(' '));
        }
        if (rand() < 0.2) { f[4] = String(pick([1, 7, 99, 100, 149, 150, 12345678901234])); add(f.join(' ')); }
      }
    }
  }
  // few men: the material test, forced captures, stalemates and mates close by
  const few = ['', 'P', 'p', 'N', 'n', 'B', 'b', 'R', 'r', 'Q', 'q'];
  for (let i = 0; i < 30000 * SCALE; i++) {
    const a = Array(64).fill('.'), put = c => { for (;;) { const q = ri(64); if (a[q] === '.' && !(/p/i.test(c) && (q < 8 || q > 55))) { a[q] = c; return; } } };
    put('K'); put('k');
    for (let j = 1 + ri(4); j > 0; j--) { const c = pick(few); if (c) put(c); }
    add(placement(a) + ' ' + pick('wb') + ' - - 0 80', rand() < 0.7);
  }
  // crowded random boards, most of them impossible: material, pawns' captures, checks no move gives
  for (let i = 0; i < 12000 * SCALE; i++) {
    const a = Array(64).fill('.'), n = 4 + ri(rand() < 0.2 ? 30 : 12), king = pick(['K', 'k']);
    for (let j = 0; j < n; j++) { const q = ri(64), c = pick('PPPpppNnBbRrQq'); if (!(/p/i.test(c) && (q < 8 || q > 55) && rand() < 0.99)) a[q] = c; }
    const s = ri(64); a[s] = king;
    let o; do o = ri(64); while (o === s); a[o] = king === 'K' ? 'k' : 'K';
    if (rand() < 0.01) a[o] = '.';
    if (rand() < 0.01) a[ri(64)] = pick('Kk');
    add(placement(a) + ' ' + pick('wb') + ' ' + pick(['-', '-', 'KQkq', 'a', 'Hh']) + ' ' + pick(['-', '-', '-', 'e3', 'd6']) + ' ' + pick([0, 0, 5]) + ' 30', rand() < 0.9);
  }
  // castling fields: a king and two to four rooks of a side on its first rank, every kind of letter
  for (let i = 0; i < 1500 * SCALE; i++) {
    const a = Array(64).fill('.');
    for (const [base, k, r] of [[0, 'K', 'R'], [56, 'k', 'r']]) {
      const files = shuffle([0, 1, 2, 3, 4, 5, 6, 7]);
      if (rand() < 0.4 && base) { const king = a.indexOf('K'); if (king < 8) files.splice(0, 8, king, ...shuffle([...a.keys()].filter(q => q < 8 && a[q] === 'R')), ...files.filter(f => a[f] === '.')); }
      a[base + files[0]] = k;
      for (let j = 1 + ri(4); j > 0; j--) a[base + files[j]] = rand() < 0.85 ? r : pick(k === 'K' ? 'QNB' : 'qnb');
      if (rand() < 0.06) { a[base + files[0]] = '.'; a[base ? 40 + ri(8) : 16 + ri(8)] = k; }
    }
    for (let q = 8; q < 16; q++) { if (a[q] === '.' && rand() < 0.8) a[q] = 'P'; if (rand() < 0.8) a[q + 40] = 'p'; }
    let field = '';
    for (let j = 1 + ri(4); j > 0; j--) field += rand() < 0.5 ? pick('KQkq') : pick('ABCDEFGHabcdefgh');
    add(placement(a) + ' ' + pick('wb') + ' ' + pick([field, field, 'KQkq', 'QKqk']) + ' - 0 9', false);
  }
  // checks: one or two men round a king, a few boards crowded or with all the pawns, kings that have just castled
  const checks = new Map();
  for (let i = 0; i < 400000 * SCALE; i++) {
    const a = Array(64).fill('.'), side = pick('wb'), white = side === 'w', own = white ? x => x.toUpperCase() : x => x, mine = white ? x => x : x => x.toUpperCase();
    const put = (c, from = 0, n = 64) => { for (let j = 0; j < 40; j++) { const q = from + ri(n); if (a[q] === '.' && !(/p/i.test(c) && (q < 8 || q > 55))) { a[q] = c; return q; } } };
    const shape = rand(), castled = shape < 0.15, first = white ? 56 : 0, last = 56 - first;
    let k;
    if (castled) { const s2 = pick([2, 6]), r = s2 === 6 ? 5 : 3; a[first + s2] = mine('k'); a[first + r] = mine('r'); k = white ? r + 8 * ri(6) : r + 8 * (2 + ri(6)); a[k] = own('k'); for (let j = ri(6); j > 0; j--) put(mine(pick('nbrq')), first, 8); }
    else if (shape < 0.18) {
      // an en passant capture that opened two lines, one through each pawn's square: no other move does
      const up = white ? -8 : 8, f = ri(8), g = f + pick([-1, 1]), rank = white ? 3 : 4, v = pick([-8, 8]);
      if (g < 0 || g > 7) continue;
      const from = 8 * rank + f, taken = 8 * rank + g;
      a[k = from + v] = own('k'); a[taken + up] = mine('p');
      const line = (s1, d) => { const out = []; for (let q = s1 + d, l = s1; q >= 0 && q < 64 && Math.abs((q & 7) - (l & 7)) < 2; l = q, q += d) out.push(q); return out; };
      const file = line(from, -v), diagonal = line(taken, taken - k);
      if (!file.length || !diagonal.length) continue;
      a[pick(file)] = mine(pick('rq')); a[pick(diagonal)] = mine(pick('bq'));
      put(mine('k'));
    } else if (shape < 0.24) {
      // a pawn's advance of two squares that opened a rank, the rook on it shut in
      const up = white ? -8 : 8, h = pick([3, 3, 4, 5]), rank = 8 * (white ? 7 - h + 2 : h - 2), f = 1 + ri(6), d = pick([-1, 1]);
      a[rank + f + 2 * up] = mine('p'); a[k = rank + (d > 0 ? ri(f) : f + 1 + ri(7 - f))] = own('k');
      const r = rank + (d > 0 ? f + 1 + ri(7 - f) : ri(f));
      a[r] = mine(pick('rrq'));
      for (const q of KING.map(([x, y]) => [(r & 7) + x, (r >> 3) + y])) if (q[0] >= 0 && q[0] < 8 && q[1] >= 0 && q[1] < 8 && q[1] !== r >> 3 && a[8 * q[1] + q[0]] === '.') a[8 * q[1] + q[0]] = mine(pick('nnb'));
      if ((r & 7) + d >= 0 && (r & 7) + d < 8) a[r + d] = mine(pick('nb'));
      put(mine('k'));
    } else { k = put(own('k')); put(mine('k')); }
    for (let j = ri(3); j > 0; j--) put(mine(pick('nbrqp')), last, 8);
    if (rand() < 0.3) for (let j = 8; j > 0; j--) put(mine('p'), white ? 8 : 16, 40);
    for (let j = 1 + ri(3); j > 0; j--) put(mine(pick('ppnbrq')));
    if (rand() < 0.35) { for (let j = 8; j > 0; j--) put(own('p')); for (const c of 'qrrbbnn') if (rand() < 0.9) put(own(c)); }
    else for (let j = ri(6); j > 0; j--) put(own(pick('ppnbrq')));
    if (rand() < 0.4) for (const [x, y] of KING) { const f = (k & 7) + x, r = (k >> 3) + y; if (f >= 0 && f < 8 && r > 0 && r < 7 && a[8 * r + f] === '.' && rand() < 0.5) a[8 * r + f] = own('p'); }
    const fen = placement(a) + ' ' + side + ' - - ' + pick([0, 0, 0, 9]) + ' 40', r = E.fromFen(fen);
    if ((r.error && r.error !== 'checks') || (!r.error && !E.inCheck(r.position))) continue;
    const kind = (r.error || 'read') + (/ 9 /.test(fen) ? ' clock' : '') + ': ' + explanations(a, side);
    if (!checks.has(kind)) checks.set(kind, []);
    if (checks.get(kind).length < 12 * SCALE) checks.get(kind).push(fen);
  }
  // an en passant square with a capture onto it, and a check that the two-square advance cannot have given
  for (let i = 0, n = 0; i < 60000 * SCALE && n < 40 * SCALE; i++) {
    const a = Array(64).fill('.'), white = rand() < 0.5, up = white ? 8 : -8, own = white ? x => x.toUpperCase() : x => x, mine = white ? x => x : x => x.toUpperCase();
    const f = ri(8), g = f + pick([-1, 1]), ep = (white ? 40 : 16) + f;
    if (g < 0 || g > 7) continue;
    a[ep - up] = mine('p'); a[ep - up + g - f] = own('p');
    const put = c => { for (;;) { const q = ri(64); if (a[q] === '.' && q !== ep && q !== ep + up && !(/p/i.test(c) && (q < 8 || q > 55))) { a[q] = c; return; } } };
    const beside = ep + pick([-1, 1]);
    if (rand() < 0.4 && beside >> 3 === ep >> 3) a[beside] = own('k'); else put(own('k'));   // beside: the pawn attacked it from its start
    put(mine('k')); put(mine(pick('rbq')));
    for (let j = ri(4); j > 0; j--) put(pick('pPnNbBrRqQ'));
    const fen = placement(a) + (white ? ' w' : ' b') + ' - ' + E.squareName(ep) + ' 0 30', strict = E.fromFen(fen), loose = E.fromFen(fen, { strict: false });
    if (strict.error || strict.position.ep !== E.NO_SQUARE || loose.position.ep === E.NO_SQUARE) continue;
    n++; add(fen); pool.checks.add(fen); add(fen, false);
  }
  // the checks with one explanation, or one that only seems to be, all of them; of the others a few
  for (const [kind, fens] of checks) for (const fen of fens.slice(0, (kind.match(/,/g) || []).length < 2 ? 12 * SCALE : SCALE)) { add(fen); pool.checks.add(fen); }
  if (process.argv.includes('--count')) console.log([...checks].filter(([k]) => (k.match(/,/g) || []).length < 2).map(([k, v]) => k + ' x' + v.length).sort().join('\n'));
  // pawns off their files, and full boards with a man too many
  for (let i = 0; i < 1500 * SCALE; i++) {
    const a = parse(START), moves = 1 + ri(9);
    for (let j = 0; j < moves; j++) {
      const c = pick('Pp'), from = [...a.keys()].filter(q => a[q] === c), q = pick(from), to = 8 * (2 + ri(4)) + ri(8);
      if (a[to] === '.') { a[to] = c; if (rand() < 0.95) a[q] = '.'; }
    }
    for (let j = ri(4); j > 0; j--) { const q = ri(64); if (!/[kK.]/.test(a[q])) a[q] = '.'; }
    if (rand() < 0.3) { const q = 16 + ri(32); if (a[q] === '.') a[q] = pick('NBRQnbrq'); }
    add(placement(a) + ' ' + pick('wb') + ' KQkq - 0 20');
  }
  // FENs that are not FENs
  const good = [START, 'r3k2r/8/8/3pP3/8/8/8/R3K2R w KQkq d6 0 9', '8/8/4k3/3p2p1/1p1P1pP1/1P3P2/8/3K4 b - - 47 92'];
  const wrong = ['', 'x', 'w', '/', '9', '0', 'ş', '8/8/8/8/8/8/8/8', '-', '--', 'e4', 'i3', 'a9', '-1', '1.5', 'KQkqX', 'W', 'K', '/////////', '44444444/8/8/8/8/8/8/8'];
  for (const fen of good) {
    add(fen + ' and more'); add('  ' + fen.replace(/ /g, '   ') + ' ');
    const f = fen.split(' ');
    for (let i = 0; i <= 6; i++) add(f.slice(0, i).join(' ') || '-');
    for (let i = 0; i < 6; i++) for (const w of wrong) { const g = f.slice(); g[i] = w; add(g.join(' ').trim() || '-'); }
    for (let i = 0; i < 200 * SCALE; i++) {          // one character changed, dropped or put in
      const s = [...fen], q = ri(s.length), c = pick('pPkKqQnNrRbB12345678/ -wbx09');
      const t = ri(3); if (t === 0) s[q] = c; else if (t === 1) s.splice(q, 1); else s.splice(q, 0, c);
      add(s.join('').trim());
    }
  }
  return pool;
}
/* The full version's own: its lock detector's test positions, and positions near a move rule: few
   men, locks and near misses, and real games with some of the men gone. [fen, strict, move rule] */
function fullPool() {
  const pool = [], read = f => fs.readFileSync(path.join(ROOT, f), 'utf8').split('\n');
  // (its first 66,903: what is added at its end does not change these files)
  const locks = read('lock-full/positions.tsv').filter(l => l && l[0] !== '#').slice(0, 66903).map(l => l.split('\t')[0]);
  const lichess = read('test/chasolver/lichess.txt').filter(l => /^(WB|W-|-B|--) /.test(l)).map(l => l.slice(3).trim());
  const rows = zlib.gunzipSync(fs.readFileSync(path.join(ROOT, 'data', 'chasolver_unfair_games_2026-11-19.csv.gz'))).toString().split('\n').slice(1);
  for (let i = 0; i < 6000 * SCALE; i++) pool.push([pick(locks), rand() < 0.3, 0]);
  for (const row of rows) {                          // every game that ends with a king and pawns against a side in a stalemate or close to it
    const fen = (row.split(',')[4] || '').trim(), men = fen.split(' ')[0];
    if (rand() < 0.04 * SCALE || !/[nbrq].*[NBRQ]|[NBRQ].*[nbrq]/.test(men) && rand() < 0.2 * SCALE) if (fen) pool.push([fen, true, 0]);
  }
  for (let i = 0; i < 12000 * SCALE; i++) {
    const rule = pick([100, 150]), clock = rule - (rand() < 0.7 ? 1 + ri(14) : 1 + ri(42)), t = rand();
    let a, side = pick('wb'), castling = '-';
    if (t < 0.4) {
      a = Array(64).fill('.');
      const put = c => { for (;;) { const q = ri(64); if (a[q] === '.' && !(/p/i.test(c) && (q < 8 || q > 55))) { a[q] = c; return; } } };
      put('K'); put('k'); for (let j = 1 + ri(4); j > 0; j--) put(pick('QRBNqrbnPpPp'));
    } else if (t < 0.6) {
      a = parse(pick(locks));
      const q = ri(64);
      if (rand() < 0.5 && !/k/i.test(a[q])) a[q] = /p/i.test(a[q]) ? '.' : q > 7 && q < 56 ? pick('pPnNbB') : '.';
    } else {
      const fen = t < 0.8 ? (pick(rows).split(',')[4] || START).trim() : pick(lichess);
      a = parse(fen); side = fen.split(' ')[1];
      if (t > 0.9) for (let q = 0; q < 64; q++) if (!/k/i.test(a[q]) && rand() < 0.6) a[q] = '.';
      if (rand() < 0.2) castling = 'KQkq';
    }
    pool.push([placement(a) + ' ' + side + ' ' + castling + ' - ' + clock + ' 120', false, rule]);
  }
  return pool;
}
/* Positions picked by hand, each the kind on which one part of the full version's rules decides the
   answer: a castling right beside a stuck mater, a boxed rook or a move rule; a mate already on the
   board; nets of four and five men, one with a flight nobody reaches in time; flights that pawns
   close; bishops that meet; a deep search and a search under the move rule that run out of nodes.
   [fen, move rule] */
const PICKED = [
  ['4k2r/8/7p/5p1P/5PpK/6P1/3r4/8 b KQkq - 0 40', 0],
  ['4k2r/p4p1p/4pPpP/6K1/1rr5/1q6/8/8 b KQkq - 0 40', 0],
  ['k4B2/Pp6/1P6/3R4/7p/4B2P/8/3NK2R w KQkq - 0 40', 0],
  ['8/8/3B2P1/2Q3R1/k7/p1P5/P7/4K2R w KQkq - 0 40', 0],
  ['8/2B5/6p1/5pPk/p4P1p/P6P/8/4K2R w KQkq - 0 40', 0],
  ['krb5/1p1p1p1p/1P1P1P1P/8/8/8/8/4K3 w b - 0 1', 0],
  ['4k3/8/8/8/1p1p1p1p/1P1P1P1P/8/KRB5 b B - 0 1', 0],
  ['4k3/8/8/8/8/1p1p1p1p/1P1P1P1P/KRB5 b B - 0 1', 0],
  ['2r4k/5p2/2K2P2/8/8/8/8/8 w KQkq - 149 120', 150],
  ['8/K6Q/8/8/8/2q5/8/k7 b - - 127 120', 150],
  ['8/k7/8/8/8/8/3q4/1r3K2 w - - 143 120', 150],
  ['6B1/8/2N5/8/4R3/8/8/1K2N1k1 b - - 115 120', 150],
  ['7n/8/6q1/8/r3b3/k7/8/5K2 b - - 146 120', 150],
  ['5R2/7k/8/8/8/K1B1B3/8/8 w - - 124 120', 150],
  ['8/3b4/8/8/8/7R/K6k/8 b - - 138 120', 150],
  ['3k1b2/2pBp3/1pPpPp1N/pP1P1Pp1/P5Pp/7P/6K1/8 b - - 146 120', 150],
  ['6k1/1p5p/pPp3pP/PKPp1pPb/1B1PpP2/4P3/8/4B3 w - - 94 120', 100],
  ['6k1/1p5p/pPp3pP/PKPp1pPb/1B1PpP2/4P3/8/4B3 w - - 94 120', 150],
  ['6k1/1p3b1p/pPpB2pP/P1Pp1pP1/3P1P2/8/K7/8 b - - 142 120', 150],
  ['6kB/R1PP2P1/P4PPp/1p6/5P1P/1K6/1P6/8 w - - 0 1', 0],
  ['5r1k/K7/8/8/8/8/8/8 w KQkq - 83 120', 100],
  ['4n3/1k6/n5n1/4p3/4P2p/2p4P/2P4b/1K6 w - - 94 120', 100],
];
/* Of each kind of answer an even share: the kinds are the reason for each side with its nodes,
   or why the FEN is refused. The rare kinds are all kept. (The full version's searches are longer:
   their nodes are told apart by size only, and few of the long ones are kept.) */
function positions() {
  const kinds = new Map(), seen = new Set(), pool = positionPool(), kept = [];
  const size = text => text.replace(/\d+/, n => !FULL || n < 14 ? n : '2^' + Math.round(Math.log2(n))), dear = [];
  for (const [fen, strict, rule] of FULL ? pool.concat(fullPool()) : pool) {
    const line = fen + '\t' + (strict ? 'strict' : 'loose') + (rule ? ' ' + rule : '');
    if (seen.has(line) || /[\t\r\n]/.test(fen)) continue;
    seen.add(line);
    const l = label(fen, strict, rule), cut = l.split('\t');
    if (strict && !FULL && pool.checks.has(fen)) { kept.push(line + '\t' + l); continue; }
    if (FULL && cut.length > 1 && +cut[1].split(' ')[1] + +cut[2].split(' ')[1] > 120) { dear.push(line + '\t' + l); continue; }
    // also apart: a castling right or an en passant square on the board, and a clock put right
    const castles = /^[A-H]/i.test(cut[0]);
    const kind = cut.length === 1 ? l : castles ? 'castling ' + cut[0].split(' ')[0] : size(cut[1]) + ' ' + size(cut[2]) + (/^- - /.test(cut[0]) ? '' : ' +') + (cut[0].split(' ')[2] === (fen.split(' ')[4] || '0') ? '' : ' !');
    if (!kinds.has(kind)) kinds.set(kind, []);
    kinds.get(kind).push(line + '\t' + l);
  }
  const out = kept, share = FULL ? 16 : 90;
  for (const lines of kinds.values()) out.push(...shuffle(lines).slice(0, (/^[a-z]+$/.test(lines[0].split('\t')[2]) ? (FULL ? 25 : 300) : share) * SCALE));
  if (FULL) out.push(...PICKED.map(([fen, rule]) => fen + '\tloose' + (rule ? ' ' + rule : '') + '\t' + label(fen, false, rule)));
  if (FULL) out.push(...shuffle(dear.filter(l => !/ [3-9]\d{3}| \d{5}/.test(l.split('\t').slice(3).join('\t')))).slice(0, 30 * SCALE));
  return shuffle(out).concat(picked('position').map(([fen, mode]) => fen + '\t' + mode + '\t' + label(fen, mode.startsWith('strict'), +(mode.split(' ')[1] || 0))));
}

// ─── games.tsv ─────────────────────────────────────────────────────────────────────────────

/* A move that goes back where the man came from, or one that can: no pawn, no capture. Or castling. */
function shuttleMove(pos, last) {
  const all = E.legalMoves(pos), castle = all.find(m => m.castle);
  if (castle && rand() < 0.3) return castle;
  const ms = all.filter(m => !pos.board[m.to] && (pos.board[m.from] & 7) !== E.PAWN);
  return (last && ms.find(x => x.from === last.to && x.to === last.from)) || (ms.length ? pick(ms) : null);
}
/* A position with an en passant capture or castling rights: neither comes back with the men. */
function shuttleStart() {
  for (;;) {
    let pos = E.fromFen(rand() < 0.5 ? start960() : START).position;
    for (let ply = 0; ply < 60 && E.hasLegalMove(pos); ply++) {
      const m = randomMove(pos, null);
      pos = E.makeMove(pos, pos.clone(), m.from, m.to, E.QUEEN);
      if (pos.ep !== E.NO_SQUARE || (ply > 20 && pos.castling)) return E.toFen(pos, 1 + (ply >> 1));
    }
  }
}
/* A line of games.tsv for moves already chosen. */
function replay(fen, rules, moves) {
  const g = new E.Game(E.fromFen(fen).position, { moveRule: rules.startsWith('50') ? 100 : 150, repetition: +rules.split(' ')[1] });
  const square = s => s.charCodeAt(0) - 97 + 8 * (+s[1] - 1);
  let status = g.status(), reps = '1', claims = !status && g.claimable() ? '1' : '0';
  for (const m of moves === '-' ? [] : moves.split(' ')) {
    status = g.play(square(m), square(m.slice(2)), m[4] ? PROMOTIONS.find(p => p[1] === m[4])[0] : E.QUEEN);
    reps += g.repetitions;
    claims += !status && g.claimable() ? '1' : '0';
  }
  const verdict = (side, resigned) => E.RESULT_NAMES[status > 0 ? status : g.flagVerdict(side, { resigned })];
  return [fen, rules, moves, reps, claims, E.RESULT_NAMES[status], g.whiteDownAt, g.blackDownAt, verdict(E.WHITE, false), verdict(E.BLACK, true)].join('\t');
}
function games() {
  const lichess = fs.readFileSync(path.join(ROOT, 'test', 'chasolver', 'lichess.txt'), 'utf8').split('\n').filter(l => /^(WB|W-|-B|--) /.test(l)).map(l => l.slice(3).trim());
  const rows = zlib.gunzipSync(fs.readFileSync(path.join(ROOT, 'data', 'chasolver_unfair_games_2026-11-19.csv.gz'))).toString().split('\n').slice(1);
  const out = [], ends = {}, wanted = FULL ? 250 : 700;
  for (let tries = 0; out.length < wanted * SCALE; tries++) {
    const t = ri(10);
    let fen = t < 1 ? START : t < 2 ? start960() : t < 6 ? pick(lichess) : (pick(rows).split(',')[4] || START).trim();
    const f = fen.split(' ');
    if (rand() < 0.3) { f[4] = String(pick([90, 95, 97, 99, 100, 140, 147, 149])); f[5] = '99'; fen = f.join(' '); }
    const fifty = rand() < 0.4, threefold = rand() < 0.4, shuttle = rand() < 0.25;
    if (shuttle) {   // men going back and forth, some to a repetition just as the clock runs out
      if (rand() < 0.4) fen = shuttleStart();
      const g2 = fen.split(' ');
      if (g2[3] === '-') { g2[4] = String((fifty ? 100 : 150) - 4 * ((threefold ? 3 : 5) - 1) + pick([-1, 0, 0, 0, 1])); g2[5] = '99'; fen = g2.join(' '); }
    }
    const s = E.fromFen(fen);
    if (s.error) continue;
    const g = new E.Game(s.position, { moveRule: fifty ? 100 : 150, repetition: threefold ? 3 : 5 });
    /* the full version's searches near a rule can be long: a game whose searches are is left out */
    let nodes = 0;
    const cost = () => { if (FULL && E.hasLegalMove(g.position)) for (const p of E.proveBoth(g.position, { moveRule: g.moveRule, repetition: g.repetition, history: g.repetitionHistory() })) nodes += p.nodes; };
    cost();
    if (nodes > 100) continue;
    let status = g.status(), last = [null, null], reps = '1', claims = '';
    const claim = () => status ? '0' : g.claimable() ? '1' : '0';
    claims += claim();
    const moves = [], n = 5 + ri(60);
    while (!status && moves.length < n) {
      const m = (shuttle && shuttleMove(g.position, last[0])) || randomMove(g.position, last[0]), p = pick(PROMOTIONS);
      status = g.play(m.from, m.to, p[0]);
      last = [last[1], m];
      moves.push(uci(m, p[1]));
      reps += g.repetitions;
      claims += claim();
      cost();
      if (nodes > 500) break;
    }
    if (nodes > 500) continue;
    const end = E.RESULT_NAMES[status];
    // enough of every ending, and not only games cut short
    if ((ends[end] || 0) >= (status ? 110 : 260) * wanted / 700 * SCALE && tries < 200000 * SCALE) continue;
    ends[end] = (ends[end] || 0) + 1;
    const over = status > 0, verdict = (side, resigned) => E.RESULT_NAMES[over ? status : g.flagVerdict(side, { resigned })];
    out.push([fen, (fifty ? 50 : 75) + ' ' + (threefold ? 3 : 5), moves.join(' ') || '-', reps, claims, end, g.whiteDownAt, g.blackDownAt,
              verdict(E.WHITE, false), verdict(E.BLACK, true)].join('\t'));
  }
  for (const [fen, rules, moves] of picked('game')) out.push(replay(fen, rules, moves));
  games.ends = ends;
  return out;
}

// ─── perft.tsv ─────────────────────────────────────────────────────────────────────────────

/* The positions others published counts for (arbiter/perft-published.tsv), those picked one by one:
   castling, en passant, promotion, pins, checks, stalemate. [fen, depth, count], each as deep as `most`
   lines go; the engine must agree. */
const PUBLISHED = path.join(ROOT, 'arbiter', 'perft-published.tsv');
function published(most) {
  const out = [];
  for (const l of fs.readFileSync(PUBLISHED, 'utf8').split('\n').filter(l => l && l[0] !== '#')) {
    const [fen, list, ...counts] = l.split('\t');
    if (list === 'random' || list === 'chess960') continue;
    let depth = 1; while (depth < counts.length && +counts[depth] <= most) depth++;
    const n = E.perft(E.fromFen(fen, { strict: false }).position, depth);
    if (n !== +counts[depth - 1]) throw new Error(`${fen}: ${n} lines at depth ${depth}, ${counts[depth - 1]} published`);
    out.push(fen + '\t' + depth + '\t' + n);
  }
  return out;
}
function perfts() {
  const out = [];
  const add = (fen, depth) => out.push(fen + '\t' + depth + '\t' + E.perft(E.fromFen(fen, { strict: false }).position, depth));
  if (FULL) { add(START, 2); add('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1', 2); for (const [fen, depth] of picked('perft')) add(fen, +depth); return SCALE === 1 ? [...new Set(out.concat(published(30000)))] : out; }   // the Chess960 ones are arbiter/'s
  add(START, 3);
  add('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1', 3);     // the Chess Programming Wiki's positions
  add('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1', 4);
  add('r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1', 3);
  add('rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8', 3);
  add('r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10', 3);
  // Chess960: starts, and middlegames that keep a castling right
  for (let i = 0; i < 40 * SCALE; i++) add(start960(), 2);
  for (let i = 0; i < 260 * SCALE;) {
    let pos = E.fromFen(i % 4 ? start960() : START).position;
    const n = 6 + ri(40);
    let ply = 0;
    for (; ply < n && E.hasLegalMove(pos); ply++) {
      const ms = E.legalMoves(pos), calm = ms.filter(m => (pos.board[m.from] & 7) !== E.KING && (pos.board[m.from] & 7) !== E.ROOK);
      const castle = ms.filter(m => m.castle);
      const m = castle.length && rand() < 0.05 ? pick(castle) : pick(calm.length ? calm : ms);
      pos = E.makeMove(pos, pos.clone(), m.from, m.to, pick(PROMOTIONS)[0]);
    }
    if (ply < n || !pos.castling) continue;
    add(E.toFen(pos, 1 + (ply >> 1)), 2);
    i++;
  }
  for (const [fen, depth] of picked('perft')) add(fen, +depth);
  return SCALE === 1 ? [...new Set(out.concat(published(30000)))] : out;
}

// ─── The files ─────────────────────────────────────────────────────────────────────────────

const HEADS = {
  'positions.tsv': '# FEN, strict or loose' + (FULL ? ' (and the move rule it is asked under)' : '') + ', then why it is refused, or: what was read, the proof for White, the proof for Black.\n',
  'games.tsv': '# FEN, rules, moves, repetitions, claims, result, White and Black proven unable to mate at ply, result if White\'s flag falls, if Black resigns.\n',
  'perft.tsv': '# FEN, depth, lines of legal moves.\n',
};
let stale = false;
for (const [name, make] of [['positions.tsv', positions], ['games.tsv', games], ['perft.tsv', perfts]]) {
  const lines = make(), text = HEADS[name] + '# Written by tools/arbiter-tests.js in Mateless\'s repository; every answer is ' + NAME + '\'s.\n' + lines.join('\n') + '\n';
  const file = path.join(OUT, name);
  if (process.argv.includes('--check')) {
    if (fs.existsSync(file) && fs.readFileSync(file, 'utf8') === text) console.log(name + ' is up to date');
    else { console.log(name + ' is out of date: run node tools/arbiter-tests.js' + (FULL ? ' --full' : '')); stale = true; }
  } else {
    fs.writeFileSync(file, text);
    console.log(name + ': ' + lines.length + ' lines, ' + text.length + ' bytes');
    if (process.argv.includes('--count')) {
      const n = {};
      if (name === 'positions.tsv') for (const l of lines) { const c = l.split('\t'); if (c.length === 3) n[c[2]] = (n[c[2]] || 0) + 1; else for (const x of c.slice(3)) n[x] = (n[x] || 0) + 1; }
      if (name === 'games.tsv') { Object.assign(n, games.ends); n.plies = lines.reduce((s, l) => s + l.split('\t')[3].length, 0); }
      if (name === 'perft.tsv') n.lines = lines.reduce((s, l) => s + +l.split('\t')[2], 0);
      console.log(n);
    }
  }
}
if (FULL && !arg('--out')) {                                      // the published counts: arbiter/'s file, copied
  const copy = path.join(OUT, 'perft-published.tsv');
  if (!process.argv.includes('--check')) fs.copyFileSync(PUBLISHED, copy);
  else if (!fs.existsSync(copy) || !fs.readFileSync(copy).equals(fs.readFileSync(PUBLISHED))) { console.log('arbiter-full/perft-published.tsv is not arbiter/\'s: run node tools/arbiter-tests.js --full'); stale = true; }
}
if (process.argv.includes('--check') && !FULL && !arg('--out'))   // and the full version's
  if (require('child_process').spawnSync(process.execPath, [__filename, '--full', '--check'], { stdio: 'inherit' }).status) stale = true;
if (stale) process.exit(1);
