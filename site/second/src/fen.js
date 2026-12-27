/* ═══ Mateless · fen.js — reading a FEN: a position some game can reach ════════════════════

   The outer layer every position from outside comes in through. The ladder (material test, lock
   detector, Domino search) never calls it: those take a Position and answer for it, and a
   position reached by legal moves from one this layer let in needs no second look.

   fromFen reads the FEN (board.js's readFen: its syntax, one king a side, no pawn on the first or
   last rank), puts right what can be read only one way (castling rights the board does not
   allow, an en passant square no two-square advance left, a move number below what the halfmove
   clock needs, and, strict, a halfmove clock above 0 where only a capture or a pawn move can
   have given the checks: `fixed` names them), and refuses a position no game of chess or
   Chess960 can reach, by the known necessary conditions:

     oppcheck   the side not to move is in check (two kings side by side are this too);
     pawns      more than 8 pawns a side;
     pieces     more than 16 men a side;
     promo      more men than the starting set (one queen, two rooks, two knights, one bishop on
                each colour: a bishop never changes colour) than missing pawns could have become;
     captures   a pawn off its file has captured on the way: the side's pawns, each from a file
                of its own, need more captures than the enemy men missing;
     checks     the checks on the side to move did not come from a last move. Made back, some move
                of the other side (a move, a capture, a promotion, an en passant capture, castling)
                must leave a position in which the side to move was not in check (a man captured
                comes back only if its side has fewer than 16, a pawn taken en passant only if
                also fewer than 8 pawns, a promotion is made back only if the mover has fewer than
                8 pawns). That refuses
                three checks and more, every double check no single move gives (two knights, a
                knight and a pawn, two bishops, a bishop and a pawn, two rooks but by a capturing
                promotion, two pieces on one line through the king, a discovered check whose line
                the moved piece never stood on), a pawn checking from its starting rank, and, with
                an en passant square, any check the two-square advance it records cannot give
                (then the square is dropped instead, if the position stands without it).

   These are necessary conditions only: a position that passes them all may still be unreachable
   (that takes a retrograde analysis further back). { strict: false } keeps only what the engine
   needs to work (the syntax, the kings, no pawn on an edge rank, the side not to move out of
   check), for composed positions and test sets. */

import { attackersHi, attackersLo, BETWEEN, BISHOP, BISHOP_HI, BISHOP_LO, bishopIndex, BLACK, DARK_SQUARES, findAttackers, inCheck,
         isAttacked, KING, KING_STEPS, KNIGHT, KNIGHT_STEPS, lowestBit, NO_SQUARE, PAWN, popcount, QUEEN, readFen, ROOK,
         ROOK_HI, ROOK_LO, rookIndex, SQ_HI, SQ_LO, toFen, WHITE } from './board.js';

/** Material: at most 8 pawns and 16 men a side, the men beyond the starting set paid for by
    missing pawns (bishops counted by the colour of their squares), and captures: a pawn that left
    its file captured once for each file it moved; the side's pawns start on files of their own (a
    fewest-moves matching of their files to the eight starting files), and each capture took an
    enemy man, so they need no more captures than enemy men are missing. */
function materialProblem(pos) {
  const lo = pos.lo, hi = pos.hi;
  for (let i = 0; i < 2; i++) {
    const c = i ? BLACK : WHITE, pawns = popcount(lo[c | PAWN]) + popcount(hi[c | PAWN]), men = popcount(lo[c]) + popcount(hi[c]);
    if (pawns > 8) return { error: 'pawns', detail: [i ? 'b' : 'w', pawns] };
    if (men > 16) return { error: 'pieces', detail: [i ? 'b' : 'w', men] };
    const bLo = lo[c | BISHOP], bHi = hi[c | BISHOP];
    const extra = Math.max(0, popcount(lo[c | QUEEN]) + popcount(hi[c | QUEEN]) - 1) + Math.max(0, popcount(lo[c | ROOK]) + popcount(hi[c | ROOK]) - 2) +
                  Math.max(0, popcount(lo[c | KNIGHT]) + popcount(hi[c | KNIGHT]) - 2) +
                  Math.max(0, popcount(bLo & DARK_SQUARES) + popcount(bHi & DARK_SQUARES) - 1) +
                  Math.max(0, popcount(bLo & ~DARK_SQUARES) + popcount(bHi & ~DARK_SQUARES) - 1);
    if (extra > 8 - pawns) return { error: 'promo', detail: [i ? 'b' : 'w', extra, 8 - pawns] };
  }
  for (let i = 0; i < 2; i++) {
    const c = i ? BLACK : WHITE, pLo = lo[c | PAWN], pHi = hi[c | PAWN];
    // no two pawns on one file: each can have stayed on its own
    let ahead = pLo << 8; ahead |= ahead << 8; ahead |= ahead << 16;
    let above = pHi << 8; above |= above << 8; above |= above << 16;
    const files = pLo | (pLo << 8), below = (files | (files << 16)) >>> 24;
    if (!((ahead & pLo) | (above & pHi) | (Math.imul(below, 0x01010101) & pHi))) continue;
    // fewest[j]: the fewest file changes for the pawns so far, from the first j starting files
    const fewest = FEWEST;
    fewest.fill(0);
    for (let file = 0; file < 8; file++) {
      const mask = 0x01010101 << file;
      for (let k = popcount(pLo & mask) + popcount(pHi & mask); k > 0; k--) {
        let left = fewest[0];
        fewest[0] = 99;
        for (let j = 1; j < 9; j++) {
          const here = left + Math.abs(file - (j - 1));
          left = fewest[j];
          fewest[j] = Math.min(here, fewest[j - 1]);
        }
      }
    }
    const need = fewest[8], missing = 16 - popcount(lo[c ^ WHITE]) - popcount(hi[c ^ WHITE]);
    if (need > missing) return { error: 'captures', detail: [i ? 'b' : 'w', need, missing] };
  }
  return null;
}
const FEWEST = new Int32Array(9);

/* Would the king of the side to move be out of check with man a on square A, b on B and (C >= 0) c on C? The position
   is put back as it was. */
function safeWith(pos, A, a, B, b, C = -1, c = 0) {
  const oldA = pos.replace(A, a), oldB = pos.replace(B, b), oldC = C >= 0 ? pos.replace(C, c) : 0;
  const safe = !inCheck(pos);
  if (C >= 0) pos.replace(C, oldC);
  pos.replace(B, oldB); pos.replace(A, oldA);
  return safe;
}

/** Did the checks on the side to move come from a last move? True when some move of the other
    side (the mover), made back, leaves a position where the side to move's king was not attacked.
    ep: the en passant square the FEN keeps (NO_SQUARE: none); then the last move is the two-square
    advance it records, and only that move is made back. A move made back can only help when every
    checking man is the man that moved, or attacks along a line that a square the move fills again
    lies on; the others are not tried. quietOnly: only moves that leave the halfmove clock running
    (no pawn move, no capture: a piece's move or castling). The position is put back as it was. */
function checksExplained(pos, ep, quietOnly = false) {
  const side = pos.side, mover = side ^ WHITE, king = pos.kingSquare(side), white = mover === WHITE, up = white ? 8 : -8;
  const pawn = mover | PAWN, lo = pos.lo, hi = pos.hi, board = pos.board;
  if (ep !== NO_SQUARE) return safeWith(pos, ep - up, pawn, ep + up, 0);
  findAttackers(pos, king, mover);
  const checkLo = attackersLo, checkHi = attackersHi;
  // could the move from s, filling the squares (fLo, fHi), take every check away?
  const helps = (s, fLo, fHi) => {
    let cLo = checkLo & ~SQ_LO[s], cHi = checkHi & ~SQ_HI[s];
    while (cLo | cHi) {
      let c;
      if (cLo) { c = lowestBit(cLo); cLo &= cLo - 1; } else { c = 32 + lowestBit(cHi); cHi &= cHi - 1; }
      const line = 2 * (64 * king + c);
      if (!((BETWEEN[line] & fLo) | (BETWEEN[line + 1] & fHi))) return false;
    }
    return true;
  };
  const missing = popcount(lo[side]) + popcount(hi[side]) < 16;
  const captured = missing && !quietOnly ? side | KNIGHT : 0;   // a man captured by the last move, put back (any man blocks)
  // the pawn taken en passant; the pawn that promoted
  const passant = missing && popcount(lo[side | PAWN]) + popcount(hi[side | PAWN]) < 8, promotion = popcount(lo[pawn]) + popcount(hi[pawn]) < 8;
  // the man that came to s stood on x, and s held `taken` (0: nothing)
  const back = (s, x, stood, taken) => !board[x] && helps(s, SQ_LO[x], SQ_HI[x]) && safeWith(pos, x, stood, s, taken);
  let mLo = lo[mover], mHi = hi[mover];
  while (mLo | mHi) {
    let s;
    if (mLo) { s = lowestBit(mLo); mLo &= mLo - 1; } else { s = 32 + lowestBit(mHi); mHi &= mHi - 1; }
    const man = board[s], type = man & 7, file = s & 7, rank = white ? s >> 3 : 7 - (s >> 3);   // rank: from the mover's side
    if (!quietOnly && (type === PAWN ? rank >= 2 : promotion && type !== KING && rank === 7)) {   // a pawn's advance or capture
      const one = s - up;
      if (back(s, one, pawn, 0)) return true;
      if (type === PAWN && rank === 3 && !board[one] && back(s, one - up, pawn, 0)) return true;
      for (let df = -1; df <= 1; df += 2) {
        if (file + df < 0 || file + df > 7) continue;
        const x = one + df;
        if (captured && back(s, x, pawn, captured)) return true;
        if (type === PAWN && passant && rank === 5 && !board[one] && !board[x] &&
            helps(s, SQ_LO[x] | SQ_LO[one], SQ_HI[x] | SQ_HI[one]) && safeWith(pos, x, pawn, s, 0, one, side | PAWN)) return true;
      }
    }
    if (type === PAWN) continue;
    const occLo = lo[0] | lo[8], occHi = hi[0] | hi[8];
    let tLo, tHi;
    if (type === KNIGHT) { tLo = KNIGHT_STEPS[2 * s]; tHi = KNIGHT_STEPS[2 * s + 1]; }
    else if (type === KING) { tLo = KING_STEPS[2 * s]; tHi = KING_STEPS[2 * s + 1]; }
    else {
      tLo = 0; tHi = 0;
      if (type !== ROOK) { const b = bishopIndex(s, occLo, occHi); tLo |= BISHOP_LO[b]; tHi |= BISHOP_HI[b]; }
      if (type !== BISHOP) { const r = rookIndex(s, occLo, occHi); tLo |= ROOK_LO[r]; tHi |= ROOK_HI[r]; }
    }
    tLo &= ~occLo; tHi &= ~occHi;
    while (tLo | tHi) {
      let x;
      if (tLo) { x = lowestBit(tLo); tLo &= tLo - 1; } else { x = 32 + lowestBit(tHi); tHi &= tHi - 1; }
      if (back(s, x, man, captured)) return true;
    }
    if (type === KING && rank === 0 && (file === 2 || file === 6)) {        // castling: the king beside its rook
      const kingSide = file === 6, rookSq = kingSide ? s - 1 : s + 1, base = s & 56;
      if (board[rookSq] !== (mover | ROOK)) continue;
      for (let kx = 1; kx < 7; kx++) for (let rx = 0; rx < 8; rx++) {
        if (rx === kx || kingSide !== rx > kx) continue;   // the rook started beyond the king, on its side
        const kSq = base + kx, rSq = base + rx;
        if ((board[kSq] && kSq !== s && kSq !== rookSq) || (board[rSq] && rSq !== s && rSq !== rookSq)) continue;
        if (!helps(rookSq, SQ_LO[kSq] | SQ_LO[rSq], SQ_HI[kSq] | SQ_HI[rSq])) continue;
        pos.replace(s, 0); pos.replace(rookSq, 0);
        pos.replace(kSq, man); pos.replace(rSq, mover | ROOK);
        const safe = !inCheck(pos);
        pos.replace(kSq, 0); pos.replace(rSq, 0);
        pos.replace(s, man); pos.replace(rookSq, mover | ROOK);
        if (safe) return true;
      }
    }
  }
  return false;
}

/** Reads a FEN into a position some game can reach. Returns { position, halfmoveGiven, fullmove,
    fixed, fen } (fixed: 'castling', 'en passant', 'halfmove', 'fullmove', in this order, those put right; fen:
    the FEN as read, with what was put right) or { error, detail }: error is
    'syntax', 'kings', 'pawnrank' (from readFen), or 'oppcheck', 'pawns', 'pieces', 'promo',
    'captures', 'checks' (see above). strict: false keeps the first four only. */
export function fromFen(fen, { strict = true } = {}) {
  const r = readFen(fen);
  if (r.error) return r;
  const pos = r.position, side = pos.side;
  let fixed = r.fixed, fullmove = r.fullmove;
  if (isAttacked(pos, pos.kingSquare(side ^ WHITE), side)) return { error: 'oppcheck', detail: [] };
  if (strict) {
    const m = materialProblem(pos);
    if (m) return m;
    let ep = r.epDeclared;
    if (ep !== NO_SQUARE && !checksExplained(pos, ep)) { ep = NO_SQUARE; pos.ep = NO_SQUARE; fixed.push('en passant'); }
    if (ep === NO_SQUARE && inCheck(pos) && !(pos.halfmove > 0 && checksExplained(pos, NO_SQUARE, true))) {
      if (!checksExplained(pos, NO_SQUARE)) {
        findAttackers(pos, pos.kingSquare(side), side ^ WHITE);
        return { error: 'checks', detail: [popcount(attackersLo) + popcount(attackersHi)] };
      }
      if (pos.halfmove > 0) {   // only a capture or a pawn move gives these checks: the clock starts again
        pos.halfmove = 0;
        fixed = fixed.filter(f => f !== 'fullmove');   // the move number that clock needed is needed no more
        fixed.push('halfmove');
        fullmove = Math.max(1, r.fullmoveRead);
        if (r.fullmoveRead < 1) fixed.push('fullmove');
      }
    }
  }
  return { position: pos, halfmoveGiven: r.halfmoveGiven, fullmove,
           fixed: fixed.length > 1 ? FIXED_ORDER.filter(f => fixed.includes(f)) : fixed, fen: toFen(pos, fullmove) };
}
const FIXED_ORDER = ['castling', 'en passant', 'halfmove', 'fullmove'];
