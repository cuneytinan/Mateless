/* ═══ Mateless · lock-core.js — the lock detector, full version ═══

   The lock detector itself, on bitboards: of the sides in ask (1 White, 2 Black), those that can never be mated because
   the pawns, kings and bishops are locked. Written by tools/arbiter/build.py from tools/arbiter/source, the one source of
   the arbiter and of the lock detector in every language: edit it there. lock.js says what it computes and when the
   ladder asks it; it keeps the same detector written out set by set, for the certificates (lockSets). */
export const lockBoard = (() => {
  let high = 0;   // a function that gives a set returns its lo and leaves its hi here

  /* The lowest square of a set that is not empty; how many squares a set has. */
  function lsb32(w) { return 31 - Math.clz32(w & -w); }
  function lsb(lo, hi) { return lo !== 0 ? 31 - Math.clz32(lo & -lo) : 63 - Math.clz32(hi & -hi); }
  function count32(w) {
    w -= (w >>> 1) & 0x55555555;
    w = (w & 0x33333333) + ((w >>> 2) & 0x33333333);
    return Math.imul((w + (w >>> 4)) & 0x0f0f0f0f, 0x01010101) >>> 24;
  }
  function count(lo, hi) {
    lo -= (lo >>> 1) & 0x55555555;
    hi -= (hi >>> 1) & 0x55555555;
    lo = (lo & 0x33333333) + ((lo >>> 2) & 0x33333333) + (hi & 0x33333333) + ((hi >>> 2) & 0x33333333);
    return Math.imul((lo & 0x0f0f0f0f) + ((lo >>> 4) & 0x0f0f0f0f), 0x01010101) >>> 24;
  }
  // ==== 1. Pieces, colours, squares ====

  // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  const BLACK = 0;
  const WHITE = 8;
  const PAWN = 1;
  const KING = 2;
  const QUEEN = 3;
  const KNIGHT = 4;
  const ROOK = 5;
  const BISHOP = 6;

  // ==== 2. Bitboards ====

  // Every square of the set and its eight neighbours.
  function zone(wLo, wHi) {
    const vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
    const vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
    high = vHi | ((vHi << 1) & -0x01010102) | ((vHi >>> 1) & 0x7f7f7f7f);
    return vLo | ((vLo << 1) & -0x01010102) | ((vLo >>> 1) & 0x7f7f7f7f);
  }

  // The squares a knight and a king step to.
  const knightFrom = Int32Array.of(
    0x00020400, 0, 0x00050800, 0, 0x000a1100, 0, 0x00142200, 0, 0x00284400, 0, 0x00508800, 0, 0x00a01000, 0,
    0x00402000, 0, 0x02040004, 0, 0x05080008, 0, 0x0a110011, 0, 0x14220022, 0, 0x28440044, 0, 0x50880088, 0,
    -0x5feffff0, 0, 0x40200020, 0, 0x04000402, 2, 0x08000805, 5, 0x1100110a, 0x0000000a, 0x22002214, 0x00000014,
    0x44004428, 0x00000028, -0x77ff77b0, 0x00000050, 0x100010a0, 0x000000a0, 0x20002040, 0x00000040, 0x00040200,
    0x00000204, 0x00080500, 0x00000508, 0x00110a00, 0x00000a11, 0x00221400, 0x00001422, 0x00442800, 0x00002844,
    0x00885000, 0x00005088, 0x0010a000, 0x0000a010, 0x00204000, 0x00004020, 0x04020000, 0x00020400, 0x08050000,
    0x00050800, 0x110a0000, 0x000a1100, 0x22140000, 0x00142200, 0x44280000, 0x00284400, -0x77b00000, 0x00508800,
    0x10a00000, 0x00a01000, 0x20400000, 0x00402000, 0x02000000, 0x02040004, 0x05000000, 0x05080008, 0x0a000000,
    0x0a110011, 0x14000000, 0x14220022, 0x28000000, 0x28440044, 0x50000000, 0x50880088, -0x60000000, -0x5feffff0,
    0x40000000, 0x40200020, 0, 0x04000402, 0, 0x08000805, 0, 0x1100110a, 0, 0x22002214, 0, 0x44004428, 0,
    -0x77ff77b0, 0, 0x100010a0, 0, 0x20002040, 0, 0x00040200, 0, 0x00080500, 0, 0x00110a00, 0, 0x00221400, 0,
    0x00442800, 0, 0x00885000, 0, 0x0010a000, 0, 0x00204000
  );
  const kingFrom = Int32Array.of(
    0x00000302, 0, 0x00000705, 0, 0x00000e0a, 0, 0x00001c14, 0, 0x00003828, 0, 0x00007050, 0, 0x0000e0a0, 0,
    0x0000c040, 0, 0x00030203, 0, 0x00070507, 0, 0x000e0a0e, 0, 0x001c141c, 0, 0x00382838, 0, 0x00705070, 0,
    0x00e0a0e0, 0, 0x00c040c0, 0, 0x03020300, 0, 0x07050700, 0, 0x0e0a0e00, 0, 0x1c141c00, 0, 0x38283800, 0,
    0x70507000, 0, -0x1f5f2000, 0, -0x3fbf4000, 0, 0x02030000, 3, 0x05070000, 7, 0x0a0e0000, 0x0000000e, 0x141c0000,
    0x0000001c, 0x28380000, 0x00000038, 0x50700000, 0x00000070, -0x5f200000, 0x000000e0, 0x40c00000, 0x000000c0,
    0x03000000, 0x00000302, 0x07000000, 0x00000705, 0x0e000000, 0x00000e0a, 0x1c000000, 0x00001c14, 0x38000000,
    0x00003828, 0x70000000, 0x00007050, -0x20000000, 0x0000e0a0, -0x40000000, 0x0000c040, 0, 0x00030203, 0,
    0x00070507, 0, 0x000e0a0e, 0, 0x001c141c, 0, 0x00382838, 0, 0x00705070, 0, 0x00e0a0e0, 0, 0x00c040c0, 0,
    0x03020300, 0, 0x07050700, 0, 0x0e0a0e00, 0, 0x1c141c00, 0, 0x38283800, 0, 0x70507000, 0, -0x1f5f2000, 0,
    -0x3fbf4000, 0, 0x02030000, 0, 0x05070000, 0, 0x0a0e0000, 0, 0x141c0000, 0, 0x28380000, 0, 0x50700000, 0,
    -0x5f200000, 0, 0x40c00000
  );

  // Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
  function bishopsSee(fromLo, fromHi, occLo, occHi) {
    const openLo = ~occLo;
    const openHi = ~occHi;
    let seenLo = 0;
    let seenHi = 0;
    let neLo = fromLo;
    let neHi = fromHi;
    let nwLo = fromLo;
    let nwHi = fromHi;
    let seLo = fromLo;
    let seHi = fromHi;
    let swLo = fromLo;
    let swHi = fromHi;
    while ((neLo | nwLo | seLo | swLo | neHi | nwHi | seHi | swHi) !== 0) {
      neHi = ((neHi << 9) | (neLo >>> 23)) & -0x01010102;
      neLo = (neLo << 9) & -0x01010102;
      nwHi = ((nwHi << 7) | (nwLo >>> 25)) & 0x7f7f7f7f;
      nwLo = (nwLo << 7) & 0x7f7f7f7f;
      seLo = ((seLo >>> 7) | (seHi << 25)) & -0x01010102;
      seHi = (seHi >>> 7) & -0x01010102;
      swLo = ((swLo >>> 9) | (swHi << 23)) & 0x7f7f7f7f;
      swHi = (swHi >>> 9) & 0x7f7f7f7f;
      seenLo |= neLo | nwLo | seLo | swLo;
      seenHi |= neHi | nwHi | seHi | swHi;
      neLo &= openLo;
      neHi &= openHi;
      nwLo &= openLo;
      nwHi &= openHi;
      seLo &= openLo;
      seHi &= openHi;
      swLo &= openLo;
      swHi &= openHi;
    }
    high = seenHi;
    return seenLo;
  }

  function bishopFrom(sq, occLo, occHi) {
    const t60 = bishopsSee((1 << sq) & ((sq >> 5) - 1), (1 << sq) & -(sq >> 5), occLo, occHi), t61 = high;
    high = t61;
    return t60;
  }

  // ==== 3. The static tests: the sides that can never be mated ====

  // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  // these bits.
  const ASK_WHITE = 1;
  const ASK_BLACK = 2;

  // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  // bitboards, the side to move and the en passant square; it plays no move.

  // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  // squares where its king's second flight rule does not count (its twin bishops may stand there).
  class Census {
    constructor() {
      this.wpLo = 0;
      this.wpHi = 0;
      this.bpLo = 0;
      this.bpHi = 0;
      this.wkLo = 0;
      this.wkHi = 0;
      this.bkLo = 0;
      this.bkHi = 0;
      this.wbLo = 0;
      this.wbHi = 0;
      this.bbLo = 0;
      this.bbHi = 0;
      this.wTwinLo = 0;
      this.wTwinHi = 0;
      this.bTwinLo = 0;
      this.bTwinHi = 0;
      this.side = 0;
    }
  }

  // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  // and the squares that boxed men hold.
  class Reach {
    constructor() {
      this.wConeLo = 0;
      this.wConeHi = 0;
      this.bConeLo = 0;
      this.bConeHi = 0;
      this.wKingLo = 0;
      this.wKingHi = 0;
      this.bKingLo = 0;
      this.bKingHi = 0;
      this.wBishLo = 0;
      this.wBishHi = 0;
      this.bBishLo = 0;
      this.bBishHi = 0;
      this.boxedLo = 0;
      this.boxedHi = 0;
    }
  }

  // Every square reachable from g by steps north (south) through squares of p, in three shifts.
  function fillNorth(gLo, gHi, pLo, pHi) {
    const aLo = gLo | (pLo & (gLo << 8));
    const aHi = gHi | (pHi & ((gHi << 8) | (gLo >>> 24)));
    const qLo = pLo & (pLo << 8);
    const qHi = pHi & ((pHi << 8) | (pLo >>> 24));
    const bLo = aLo | (qLo & (aLo << 16));
    const bHi = aHi | (qHi & ((aHi << 16) | (aLo >>> 16)));
    const rHi = qHi & ((qHi << 16) | (qLo >>> 16));
    high = bHi | (rHi & bLo);
    return bLo;
  }

  function fillSouth(gLo, gHi, pLo, pHi) {
    const aLo = gLo | (pLo & ((gLo >>> 8) | (gHi << 24)));
    const aHi = gHi | (pHi & (gHi >>> 8));
    const qLo = pLo & ((pLo >>> 8) | (pHi << 24));
    const qHi = pHi & (pHi >>> 8);
    const bLo = aLo | (qLo & ((aLo >>> 16) | (aHi << 16)));
    const bHi = aHi | (qHi & (aHi >>> 16));
    const rLo = qLo & ((qLo >>> 16) | (qHi << 16));
    high = bHi;
    return bLo | (rLo & bHi);
  }

  // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  // at most one; the king squares where it may not be used.
  function twinSquares(bLo, bHi) {
    const darkLo = bLo & -0x55aa55ab;
    const darkHi = bHi & -0x55aa55ab;
    const lightLo = bLo & 0x55aa55aa;
    const lightHi = bHi & 0x55aa55aa;
    const t66 = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
    const t67 = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
    high = (t66 ? 0x55aa55aa : 0) | (t67 ? -0x55aa55ab : 0);
    return (t66 ? 0x55aa55aa : 0) | (t67 ? -0x55aa55ab : 0);
  }

  function takeCensus(lo, hi, side, c) {
    c.side = side;
    c.wpLo = lo[WHITE | PAWN];
    c.wpHi = hi[WHITE | PAWN];
    c.bpLo = lo[BLACK | PAWN];
    c.bpHi = hi[BLACK | PAWN];
    c.wkLo = lo[WHITE | KING];
    c.wkHi = hi[WHITE | KING];
    c.bkLo = lo[BLACK | KING];
    c.bkHi = hi[BLACK | KING];
    c.wbLo = lo[WHITE | BISHOP];
    c.wbHi = hi[WHITE | BISHOP];
    c.bbLo = lo[BLACK | BISHOP];
    c.bbHi = hi[BLACK | BISHOP];
    const t68 = twinSquares(c.wbLo, c.wbHi), t69 = high;
    c.wTwinLo = t68;
    c.wTwinHi = t69;
    const t70 = twinSquares(c.bbLo, c.bbHi), t71 = high;
    c.bTwinLo = t70;
    c.bTwinHi = t71;
  }

  // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  // where the mater's king can; twins: where the second flight rule does not count.
  function netCatches(hitsLo, hitsHi, kingLo, kingHi, bishopsLo, bishopsHi, coneLo, coneHi, materLo, materHi, boxedLo, boxedHi, twinsLo, twinsHi) {
    const t72 = zone(materLo, materHi), t73 = high;
    const freeLo = ~(coneLo | boxedLo | t72 | hitsLo);
    const freeHi = ~(coneHi | boxedHi | t73 | hitsHi);
    const spareLo = freeLo & ~bishopsLo;
    const spareHi = freeHi & ~bishopsHi;
    const twoLo = ((freeLo << 8) | (freeLo >>> 8) | (freeHi << 24)) & (((freeLo << 1) & -0x01010102) | ((freeLo >>> 1) & 0x7f7f7f7f)) & ~twinsLo;
    const twoHi = ((freeHi << 8) | (freeLo >>> 24) | (freeHi >>> 8)) & (((freeHi << 1) & -0x01010102) | ((freeHi >>> 1) & 0x7f7f7f7f)) & ~twinsHi;
    return ((hitsLo & kingLo & ~(((spareLo << 1) & -0x01010102) | ((spareLo >>> 1) & 0x7f7f7f7f) | (spareLo << 8) | (spareLo >>> 8) | (spareHi << 24) | twoLo)) | (hitsHi & kingHi & ~(((spareHi << 1) & -0x01010102) | ((spareHi >>> 1) & 0x7f7f7f7f) | (spareHi << 8) | (spareLo >>> 24) | (spareHi >>> 8) | twoHi))) !== 0;
  }

  // Of the sides in ask, those whose king the net can catch.
  function netLeaksTo(c, s, ask) {
    let leaks = 0;
    if ((ask & ASK_WHITE) !== 0) {
      const t4Lo = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
      const t4Hi = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
      const t5Lo = (s.bConeLo >>> 8) | (s.bConeHi << 24);
      const t5Hi = s.bConeHi >>> 8;
      const hitsLo = ((t4Lo << 1) & -0x01010102) | ((t4Lo >>> 1) & 0x7f7f7f7f) | ((t5Lo << 1) & -0x01010102) | ((t5Lo >>> 1) & 0x7f7f7f7f);
      const hitsHi = ((t4Hi << 1) & -0x01010102) | ((t4Hi >>> 1) & 0x7f7f7f7f) | ((t5Hi << 1) & -0x01010102) | ((t5Hi >>> 1) & 0x7f7f7f7f);
      if (netCatches(hitsLo, hitsHi, s.wKingLo, s.wKingHi, s.wBishLo, s.wBishHi, s.wConeLo, s.wConeHi, s.bKingLo, s.bKingHi, s.boxedLo, s.boxedHi, c.wTwinLo, c.wTwinHi)) {
        leaks |= ASK_WHITE;
      }
    }
    if ((ask & ASK_BLACK) !== 0) {
      const t6Lo = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
      const t6Hi = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
      const t7Lo = s.wConeLo << 8;
      const t7Hi = (s.wConeHi << 8) | (s.wConeLo >>> 24);
      const hitsLo = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f) | ((t7Lo << 1) & -0x01010102) | ((t7Lo >>> 1) & 0x7f7f7f7f);
      const hitsHi = ((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f) | ((t7Hi << 1) & -0x01010102) | ((t7Hi >>> 1) & 0x7f7f7f7f);
      if (netCatches(hitsLo, hitsHi, s.bKingLo, s.bKingHi, s.bBishLo, s.bBishHi, s.bConeLo, s.bConeHi, s.wKingLo, s.wKingHi, s.boxedLo, s.boxedHi, c.bTwinLo, c.bTwinHi)) {
        leaks |= ASK_BLACK;
      }
    }
    return leaks;
  }

  // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
  // square (0: none), and the level fails if it can move after all.

  // The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
  // ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
  // enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
  // `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
  // squares it can never step to; block: squares a bishop's line never crosses.
  function diagonalMeets(from, blockLo, blockHi, squaresLo, squaresHi) {
    const t75 = bishopFrom(from, blockLo, blockHi), t76 = high;
    return ((t75 & squaresLo) | (t76 & squaresHi)) !== 0;
  }

  function stalemateGuard(takenLo, takenHi, reachLo, reachHi, shutLo, shutHi, enemyKingLo, enemyKingHi, enemyBishops, blockLo, blockHi) {
    let guardLo = 0;
    let guardHi = 0;
    while ((takenLo | takenHi) !== 0) {
      const sq = lsb(takenLo, takenHi);
      const pawnLo = (1 << sq) & ((sq >> 5) - 1);
      const pawnHi = (1 << sq) & -(sq >> 5);
      const t77 = sq << 1;
      const nearLo = kingFrom[t77];
      const nearHi = kingFrom[t77 | 1];
      const fromLo = nearLo & enemyKingLo;
      const fromHi = nearHi & enemyKingHi;
      let kingsLo = reachLo & ~(nearLo | pawnLo);
      let kingsHi = reachHi & ~(nearHi | pawnHi);
      const closedLo = shutLo | nearLo | pawnLo;
      const closedHi = shutHi | nearHi | pawnHi;
      let held = true;
      if (takenLo !== 0) takenLo &= takenLo - 1; else takenHi &= takenHi - 1;
      while ((kingsLo | kingsHi) !== 0 && held) {
        const k = lsb(kingsLo, kingsHi);
        if (kingsLo !== 0) kingsLo &= kingsLo - 1; else kingsHi &= kingsHi - 1;
        const t78 = k << 1;
        if (((kingFrom[t78] & ~closedLo) | (kingFrom[t78 | 1] & ~closedHi)) !== 0) {
          held = false;
        } else if (enemyBishops && diagonalMeets(k, blockLo | pawnLo, blockHi | pawnHi, fromLo, fromHi)) {
          held = false;
        }
      }
      if (held) {
        guardLo |= pawnLo;
        guardHi |= pawnHi;
      }
    }
    high = guardHi;
    return guardLo;
  }

  // The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
  // squares it can step to: those, or its own square when the rule does not apply (no step at all, a
  // pawn that can take the checking one, a bishop on the board).
  function checkSeed(c) {
    let t79, t80, t82, t83, t85, t86, t12Lo, t12Hi, t13Lo, t13Hi;
    const white = c.side === WHITE;
    const kingLo = white ? c.wkLo : c.bkLo;
    const kingHi = white ? c.wkHi : c.bkHi;
    const enemyLo = white ? c.bkLo : c.wkLo;
    const enemyHi = white ? c.bkHi : c.wkHi;
    const ownLo = white ? c.wpLo : c.bpLo;
    const ownHi = white ? c.wpHi : c.bpHi;
    const pawnsLo = white ? c.bpLo : c.wpLo;
    const pawnsHi = white ? c.bpHi : c.wpHi;
    if ((c.wbLo | c.bbLo | c.wbHi | c.bbHi) !== 0) {
      high = kingHi;
      return kingLo;
    }
    if (white) {
      const t8Lo = kingLo << 8;
      const t8Hi = (kingHi << 8) | (kingLo >>> 24);
      t79 = ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f);
      t80 = ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t9Lo = (kingLo >>> 8) | (kingHi << 24);
      const t9Hi = kingHi >>> 8;
      t79 = ((t9Lo << 1) & -0x01010102) | ((t9Lo >>> 1) & 0x7f7f7f7f);
      t80 = ((t9Hi << 1) & -0x01010102) | ((t9Hi >>> 1) & 0x7f7f7f7f);
    }
    const checkingLo = t79 & pawnsLo;
    const checkingHi = t80 & pawnsHi;
    if ((checkingLo | checkingHi) === 0) {
      high = kingHi;
      return kingLo;
    }
    const t81 = lsb(kingLo, kingHi) << 1;
    if (!white) {
      const t10Lo = pawnsLo << 8;
      const t10Hi = (pawnsHi << 8) | (pawnsLo >>> 24);
      t82 = ((t10Lo << 1) & -0x01010102) | ((t10Lo >>> 1) & 0x7f7f7f7f);
      t83 = ((t10Hi << 1) & -0x01010102) | ((t10Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t11Lo = (pawnsLo >>> 8) | (pawnsHi << 24);
      const t11Hi = pawnsHi >>> 8;
      t82 = ((t11Lo << 1) & -0x01010102) | ((t11Lo >>> 1) & 0x7f7f7f7f);
      t83 = ((t11Hi << 1) & -0x01010102) | ((t11Hi >>> 1) & 0x7f7f7f7f);
    }
    const t84 = lsb(enemyLo, enemyHi) << 1;
    const stepsLo = kingFrom[t81] & ~ownLo & ~t82 & ~kingFrom[t84];
    const stepsHi = kingFrom[t81 | 1] & ~ownHi & ~t83 & ~kingFrom[t84 | 1];
    if ((stepsLo | stepsHi) === 0 || ((!white ? (t12Lo = checkingLo << 8, t12Hi = (checkingHi << 8) | (checkingLo >>> 24), t85 = ((t12Lo << 1) & -0x01010102) | ((t12Lo >>> 1) & 0x7f7f7f7f), t86 = ((t12Hi << 1) & -0x01010102) | ((t12Hi >>> 1) & 0x7f7f7f7f)) : (t13Lo = (checkingLo >>> 8) | (checkingHi << 24), t13Hi = checkingHi >>> 8, t85 = ((t13Lo << 1) & -0x01010102) | ((t13Lo >>> 1) & 0x7f7f7f7f), t86 = ((t13Hi << 1) & -0x01010102) | ((t13Hi >>> 1) & 0x7f7f7f7f))), ((t85 & ownLo) | (t86 & ownHi)) !== 0)) {
      high = kingHi;
      return kingLo;
    }
    high = stepsHi;
    return stepsLo;
  }

  // One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  // structure leaks whichever side is asked about, otherwise the sets the net reads.
  function lockLevel(c, frozenLo, frozenHi, out) {
    let t94, t95, t98, t99, t102, t103, t106, t107;
    const wpLo = c.wpLo;
    const wpHi = c.wpHi;
    const bpLo = c.bpLo;
    const bpHi = c.bpHi;
    const wkLo = c.wkLo;
    const wkHi = c.wkHi;
    const bkLo = c.bkLo;
    const bkHi = c.bkHi;
    const whiteFrozen = frozenLo === wkLo && frozenHi === wkHi;
    const blackFrozen = frozenLo === bkLo && frozenHi === bkHi;
    const t87 = fillNorth(wpLo, wpHi, ~((bpLo & ~wkLo) | frozenLo), ~((bpHi & ~wkHi) | frozenHi)), t88 = high;
    const t14Lo = t87;
    const t14Hi = t88;
    const t89 = fillSouth(bpLo, bpHi, ~((wpLo & ~bkLo) | frozenLo), ~((wpHi & ~bkHi) | frozenHi)), t90 = high;
    const t15Lo = t89;
    const t15Hi = t90;
    const t91 = ((t14Lo << 1) & -0x01010102) | ((t14Lo >>> 1) & 0x7f7f7f7f);
    if (((t15Lo & 0x000000ff) | ((t91 << 8) & t15Lo) | (t14Hi & -0x01000000) | ((((((t14Hi << 1) & -0x01010102) | ((t14Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t91 >>> 24)) & t15Hi)) !== 0) {
      return false;
    }
    if (whiteFrozen) {
      const t92 = zone(wkLo, wkHi), t93 = high;
      t94 = t92;
      t95 = t93;
    } else {
      t94 = 0;
      t95 = 0;
    }
    const nearWhiteLo = t94;
    const nearWhiteHi = t95;
    if (blackFrozen) {
      const t96 = zone(bkLo, bkHi), t97 = high;
      t98 = t96;
      t99 = t97;
    } else {
      t98 = 0;
      t99 = 0;
    }
    const nearBlackLo = t98;
    const nearBlackHi = t99;
    if ((frozenLo | frozenHi) === 0 && c.side === WHITE) {
      const t100 = checkSeed(c), t101 = high;
      t102 = t100;
      t103 = t101;
    } else {
      t102 = wkLo;
      t103 = wkHi;
    }
    const wSeedLo = t102;
    const wSeedHi = t103;
    if ((frozenLo | frozenHi) === 0 && c.side === BLACK) {
      const t104 = checkSeed(c), t105 = high;
      t106 = t104;
      t107 = t105;
    } else {
      t106 = bkLo;
      t107 = bkHi;
    }
    const bSeedLo = t106;
    const bSeedHi = t107;
    let wFixedLo = wpLo;
    let wFixedHi = wpHi;
    let bFixedLo = bpLo;
    let bFixedHi = bpHi;
    let wKingLo = wSeedLo;
    let wKingHi = wSeedHi;
    let bKingLo = bSeedLo;
    let bKingHi = bSeedHi;
    let wTakeLo = wSeedLo;
    let wTakeHi = wSeedHi;
    let bTakeLo = bSeedLo;
    let bTakeHi = bSeedHi;
    let wWallLo = -1;
    let wWallHi = -1;
    let bWallLo = -1;
    let bWallHi = -1;
    let wGuardLo = -1;
    let wGuardHi = -1;
    let bGuardLo = -1;
    let bGuardHi = -1;
    let changed = true;
    while (changed) {
      const wWallBeforeLo = wWallLo;
      const wWallBeforeHi = wWallHi;
      const bWallBeforeLo = bWallLo;
      const bWallBeforeHi = bWallHi;
      wWallLo = (wpLo & ~(bTakeLo & ~wGuardLo)) | frozenLo;
      wWallHi = (wpHi & ~(bTakeHi & ~wGuardHi)) | frozenHi;
      bWallLo = (bpLo & ~(wTakeLo & ~bGuardLo)) | frozenLo;
      bWallHi = (bpHi & ~(wTakeHi & ~bGuardHi)) | frozenHi;
      const t108 = bWallHi | wFixedHi;
      const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t108 << 24));
      const wfHi = wFixedHi & wWallHi & (t108 >>> 8);
      const t109 = wWallLo | bFixedLo;
      const bfLo = bFixedLo & bWallLo & (t109 << 8);
      const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t109 >>> 24));
      if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
        break;
      }
      const t16Lo = (bfLo >>> 8) | (bfHi << 24);
      const t16Hi = bfHi >>> 8;
      const bHitsLo = ((t16Lo << 1) & -0x01010102) | ((t16Lo >>> 1) & 0x7f7f7f7f);
      const bHitsHi = ((t16Hi << 1) & -0x01010102) | ((t16Hi >>> 1) & 0x7f7f7f7f);
      const t17Lo = wfLo << 8;
      const t17Hi = (wfHi << 8) | (wfLo >>> 24);
      const wHitsLo = ((t17Lo << 1) & -0x01010102) | ((t17Lo >>> 1) & 0x7f7f7f7f);
      const wHitsHi = ((t17Hi << 1) & -0x01010102) | ((t17Hi >>> 1) & 0x7f7f7f7f);
      let wLo = wKingLo;
      let wHi = wKingHi;
      let bLo = bKingLo;
      let bHi = bKingHi;
      const wOpenLo = ~(wfLo | bHitsLo | nearBlackLo);
      const wOpenHi = ~(wfHi | bHitsHi | nearBlackHi);
      const bOpenLo = ~(bfLo | wHitsLo | nearWhiteLo);
      const bOpenHi = ~(bfHi | wHitsHi | nearWhiteHi);
      // both kings' reaches in one loop, two steps a round: a processor works on the two at once
      const wEastLo = wOpenLo & -0x01010102;
      const wEastHi = wOpenHi & -0x01010102;
      const wWestLo = wOpenLo & 0x7f7f7f7f;
      const wWestHi = wOpenHi & 0x7f7f7f7f;
      const bEastLo = bOpenLo & -0x01010102;
      const bEastHi = bOpenHi & -0x01010102;
      const bWestLo = bOpenLo & 0x7f7f7f7f;
      const bWestHi = bOpenHi & 0x7f7f7f7f;
      let wSeenLo = 0;
      let wSeenHi = 0;
      let bSeenLo = 0;
      let bSeenHi = 0;
      while (((wLo ^ wSeenLo) | (bLo ^ bSeenLo) | (wHi ^ wSeenHi) | (bHi ^ bSeenHi)) !== 0) {
        let vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
        let vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
        let uLo = bLo | (bLo << 8) | (bLo >>> 8) | (bHi << 24);
        let uHi = bHi | (bHi << 8) | (bLo >>> 24) | (bHi >>> 8);
        wSeenLo = wLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wSeenHi = wHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bSeenLo = bLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bSeenHi = bHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
        vLo = wSeenLo | (wSeenLo << 8) | (wSeenLo >>> 8) | (wSeenHi << 24);
        vHi = wSeenHi | (wSeenHi << 8) | (wSeenLo >>> 24) | (wSeenHi >>> 8);
        uLo = bSeenLo | (bSeenLo << 8) | (bSeenLo >>> 8) | (bSeenHi << 24);
        uHi = bSeenHi | (bSeenHi << 8) | (bSeenLo >>> 24) | (bSeenHi >>> 8);
        wLo = wSeenLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wHi = wSeenHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bLo = bSeenLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bHi = bSeenHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
      }
      if ((whiteFrozen && (wLo !== wkLo || wHi !== wkHi)) || (blackFrozen && (bLo !== bkLo || bHi !== bkHi))) {
        return false;   // the frozen king can move
      }
      const t18Lo = bTakeLo | bLo;
      const t18Hi = bTakeHi | bHi;
      const t110 = fillSouth(t18Lo & ~bWallLo, t18Hi & ~bWallHi, ~bWallLo, ~bWallHi), t111 = high;
      const btLo = t18Lo | (t110 >>> 8) | (t111 << 24);
      const btHi = t18Hi | (t111 >>> 8);
      const t19Lo = wTakeLo | wLo;
      const t19Hi = wTakeHi | wHi;
      const t112 = fillNorth(t19Lo & ~wWallLo, t19Hi & ~wWallHi, ~wWallLo, ~wWallHi), t113 = high;
      const wtLo = t19Lo | (t112 << 8);
      const wtHi = t19Hi | (t113 << 8) | (t112 >>> 24);
      const blockLo = wfLo | bfLo;
      const blockHi = wfHi | bfHi;
      const wTakenLo = wpLo & btLo & wfLo;
      const wTakenHi = wpHi & btHi & wfHi;
      const bTakenLo = bpLo & wtLo & bfLo;
      const bTakenHi = bpHi & wtHi & bfHi;
      let wgLo = 0;
      let wgHi = 0;
      let bgLo = 0;
      let bgHi = 0;
      if ((c.wbLo | c.wbHi) === 0 && (wTakenLo | wTakenHi) !== 0 && wpLo === wfLo && wpHi === wfHi) {
        const t114 = stalemateGuard(wTakenLo, wTakenHi, wLo, wHi, wfLo | bHitsLo, wfHi | bHitsHi, bLo, bHi, (c.bbLo | c.bbHi) !== 0, blockLo, blockHi), t115 = high;
        wgLo = t114;
        wgHi = t115;
      }
      if ((c.bbLo | c.bbHi) === 0 && (bTakenLo | bTakenHi) !== 0 && bpLo === bfLo && bpHi === bfHi) {
        const t116 = stalemateGuard(bTakenLo, bTakenHi, bLo, bHi, bfLo | wHitsLo, bfHi | wHitsHi, wLo, wHi, (c.wbLo | c.wbHi) !== 0, blockLo, blockHi), t117 = high;
        bgLo = t116;
        bgHi = t117;
      }
      changed = wgLo !== wGuardLo || wgHi !== wGuardHi || bgLo !== bGuardLo || bgHi !== bGuardHi || wfLo !== wFixedLo || wfHi !== wFixedHi || bfLo !== bFixedLo || bfHi !== bFixedHi || wLo !== wKingLo || wHi !== wKingHi || bLo !== bKingLo || bHi !== bKingHi || btLo !== bTakeLo || btHi !== bTakeHi || wtLo !== wTakeLo || wtHi !== wTakeHi;
      wFixedLo = wfLo;
      wFixedHi = wfHi;
      bFixedLo = bfLo;
      bFixedHi = bfHi;
      wKingLo = wLo;
      wKingHi = wHi;
      bKingLo = bLo;
      bKingHi = bHi;
      wTakeLo = wtLo;
      wTakeHi = wtHi;
      bTakeLo = btLo;
      bTakeHi = btHi;
      wGuardLo = wgLo;
      wGuardHi = wgHi;
      bGuardLo = bgLo;
      bGuardHi = bgHi;
    }
    // a king that takes a guarded pawn ends the game: its reach stops there
    if ((wGuardLo | bGuardLo | wGuardHi | bGuardHi) !== 0) {
      const t20Lo = (bFixedLo >>> 8) | (bFixedHi << 24);
      const t20Hi = bFixedHi >>> 8;
      const wOpenLo = ~(wFixedLo | ((t20Lo << 1) & -0x01010102) | ((t20Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | (bpLo & bGuardLo));
      const wOpenHi = ~(wFixedHi | ((t20Hi << 1) & -0x01010102) | ((t20Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | (bpHi & bGuardHi));
      const t21Lo = wFixedLo << 8;
      const t21Hi = (wFixedHi << 8) | (wFixedLo >>> 24);
      const bOpenLo = ~(bFixedLo | ((t21Lo << 1) & -0x01010102) | ((t21Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | (wpLo & wGuardLo));
      const bOpenHi = ~(bFixedHi | ((t21Hi << 1) & -0x01010102) | ((t21Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | (wpHi & wGuardHi));
      wKingLo = wSeedLo;
      wKingHi = wSeedHi;
      bKingLo = bSeedLo;
      bKingHi = bSeedHi;
      // both kings' reaches in one loop, two steps a round: a processor works on the two at once
      const wEastLo = wOpenLo & -0x01010102;
      const wEastHi = wOpenHi & -0x01010102;
      const wWestLo = wOpenLo & 0x7f7f7f7f;
      const wWestHi = wOpenHi & 0x7f7f7f7f;
      const bEastLo = bOpenLo & -0x01010102;
      const bEastHi = bOpenHi & -0x01010102;
      const bWestLo = bOpenLo & 0x7f7f7f7f;
      const bWestHi = bOpenHi & 0x7f7f7f7f;
      let wSeenLo = 0;
      let wSeenHi = 0;
      let bSeenLo = 0;
      let bSeenHi = 0;
      while (((wKingLo ^ wSeenLo) | (bKingLo ^ bSeenLo) | (wKingHi ^ wSeenHi) | (bKingHi ^ bSeenHi)) !== 0) {
        let vLo = wKingLo | (wKingLo << 8) | (wKingLo >>> 8) | (wKingHi << 24);
        let vHi = wKingHi | (wKingHi << 8) | (wKingLo >>> 24) | (wKingHi >>> 8);
        let uLo = bKingLo | (bKingLo << 8) | (bKingLo >>> 8) | (bKingHi << 24);
        let uHi = bKingHi | (bKingHi << 8) | (bKingLo >>> 24) | (bKingHi >>> 8);
        wSeenLo = wKingLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wSeenHi = wKingHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bSeenLo = bKingLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bSeenHi = bKingHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
        vLo = wSeenLo | (wSeenLo << 8) | (wSeenLo >>> 8) | (wSeenHi << 24);
        vHi = wSeenHi | (wSeenHi << 8) | (wSeenLo >>> 24) | (wSeenHi >>> 8);
        uLo = bSeenLo | (bSeenLo << 8) | (bSeenLo >>> 8) | (bSeenHi << 24);
        uHi = bSeenHi | (bSeenHi << 8) | (bSeenLo >>> 24) | (bSeenHi >>> 8);
        wKingLo = wSeenLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wKingHi = wSeenHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bKingLo = bSeenLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bKingHi = bSeenHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
      }
    }
    const wConeLo = fillNorth(wpLo, wpHi, ~bWallLo, ~bWallHi), wConeHi = high;
    const bConeLo = fillSouth(bpLo, bpHi, ~wWallLo, ~wWallHi), bConeHi = high;
    let wBishLo = c.wbLo;
    let wBishHi = c.wbHi;
    let bBishLo = c.bbLo;
    let bBishHi = c.bbHi;
    const t122 = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
    if (((bConeLo & 0x000000ff) | ((t122 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t122 >>> 24)) & bConeHi)) !== 0) {
      return false;
    }
    if ((wBishLo | bBishLo | wBishHi | bBishHi) !== 0) {
      const openLo = ~(wFixedLo | bFixedLo);
      const openHi = ~(wFixedHi | bFixedHi);
      // and both sides' bishops
      const openEastLo = openLo & -0x01010102;
      const openEastHi = openHi & -0x01010102;
      const openWestLo = openLo & 0x7f7f7f7f;
      const openWestHi = openHi & 0x7f7f7f7f;
      let wbSeenLo = 0;
      let wbSeenHi = 0;
      let bbSeenLo = 0;
      let bbSeenHi = 0;
      while (((wBishLo ^ wbSeenLo) | (bBishLo ^ bbSeenLo) | (wBishHi ^ wbSeenHi) | (bBishHi ^ bbSeenHi)) !== 0) {
        let vLo = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
        let vHi = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
        let uLo = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
        let uHi = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
        wbSeenLo = wBishLo | ((vLo << 1) & openEastLo) | ((vLo >>> 1) & openWestLo);
        wbSeenHi = wBishHi | ((vHi << 1) & openEastHi) | ((vHi >>> 1) & openWestHi);
        bbSeenLo = bBishLo | ((uLo << 1) & openEastLo) | ((uLo >>> 1) & openWestLo);
        bbSeenHi = bBishHi | ((uHi << 1) & openEastHi) | ((uHi >>> 1) & openWestHi);
        vLo = (wbSeenLo << 8) | (wbSeenLo >>> 8) | (wbSeenHi << 24);
        vHi = (wbSeenHi << 8) | (wbSeenLo >>> 24) | (wbSeenHi >>> 8);
        uLo = (bbSeenLo << 8) | (bbSeenLo >>> 8) | (bbSeenHi << 24);
        uHi = (bbSeenHi << 8) | (bbSeenLo >>> 24) | (bbSeenHi >>> 8);
        wBishLo = wbSeenLo | ((vLo << 1) & openEastLo) | ((vLo >>> 1) & openWestLo);
        wBishHi = wbSeenHi | ((vHi << 1) & openEastHi) | ((vHi >>> 1) & openWestHi);
        bBishLo = bbSeenLo | ((uLo << 1) & openEastLo) | ((uLo >>> 1) & openWestLo);
        bBishHi = bbSeenHi | ((uHi << 1) & openEastHi) | ((uHi >>> 1) & openWestHi);
      }
      const t22Lo = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
      const t22Hi = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
      const t23Lo = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
      const t23Hi = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
      if ((((((t22Lo << 1) & -0x01010102) | ((t22Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t23Lo << 1) & -0x01010102) | ((t23Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t22Hi << 1) & -0x01010102) | ((t22Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t23Hi << 1) & -0x01010102) | ((t23Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
        return false;
      }
    }
    out.wConeLo = wConeLo;
    out.wConeHi = wConeHi;
    out.bConeLo = bConeLo;
    out.bConeHi = bConeHi;
    out.wKingLo = wKingLo;
    out.wKingHi = wKingHi;
    out.bKingLo = bKingLo;
    out.bKingHi = bKingHi;
    out.wBishLo = wBishLo;
    out.wBishHi = wBishHi;
    out.bBishLo = bBishLo;
    out.bBishHi = bBishHi;
    out.boxedLo = 0;
    out.boxedHi = 0;
    return true;
  }

  // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  // them: the reachable positions fall into three families by what the pair has done: A, neither has
  // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  // one does. With k pairs there are 3^k families, each started from the ones a step before it.
  const MAX_PAIRS = 3;

  // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  class Family {
    constructor() {
      this.wpLo = 0;
      this.wpHi = 0;
      this.bpLo = 0;
      this.bpHi = 0;
      this.wallLo = 0;
      this.wallHi = 0;
      this.wKingLo = 0;
      this.wKingHi = 0;
      this.bKingLo = 0;
      this.bKingHi = 0;
      this.wTakeLo = 0;
      this.wTakeHi = 0;
      this.bTakeLo = 0;
      this.bTakeHi = 0;
      this.wBishLo = 0;
      this.wBishHi = 0;
      this.bBishLo = 0;
      this.bBishHi = 0;
      this.wConeLo = 0;
      this.wConeHi = 0;
      this.bConeLo = 0;
      this.bConeHi = 0;
      this.wFixedLo = 0;
      this.wFixedHi = 0;
      this.bFixedLo = 0;
      this.bFixedHi = 0;
    }
  }

  // lockLevel on a family, in place.
  function familyLevel(c, g, frozenLo, frozenHi) {
    let t125, t126, t129, t130;
    const wpLo = g.wpLo;
    const wpHi = g.wpHi;
    const bpLo = g.bpLo;
    const bpHi = g.bpHi;
    const wkLo = c.wkLo;
    const wkHi = c.wkHi;
    const bkLo = c.bkLo;
    const bkHi = c.bkHi;
    const wallLo = g.wallLo | frozenLo;
    const wallHi = g.wallHi | frozenHi;
    const whiteFrozen = frozenLo === wkLo && frozenHi === wkHi;
    const blackFrozen = frozenLo === bkLo && frozenHi === bkHi;
    if (whiteFrozen) {
      const t123 = zone(wkLo, wkHi), t124 = high;
      t125 = t123;
      t126 = t124;
    } else {
      t125 = 0;
      t126 = 0;
    }
    const nearWhiteLo = t125;
    const nearWhiteHi = t126;
    if (blackFrozen) {
      const t127 = zone(bkLo, bkHi), t128 = high;
      t129 = t127;
      t130 = t128;
    } else {
      t129 = 0;
      t130 = 0;
    }
    const nearBlackLo = t129;
    const nearBlackHi = t130;
    const t131 = fillNorth(wpLo, wpHi, ~((bpLo & ~g.wTakeLo) | wallLo), ~((bpHi & ~g.wTakeHi) | wallHi)), t132 = high;
    const t24Lo = t131;
    const t24Hi = t132;
    const t133 = fillSouth(bpLo, bpHi, ~((wpLo & ~g.bTakeLo) | wallLo), ~((wpHi & ~g.bTakeHi) | wallHi)), t134 = high;
    const t25Lo = t133;
    const t25Hi = t134;
    const t135 = ((t24Lo << 1) & -0x01010102) | ((t24Lo >>> 1) & 0x7f7f7f7f);
    if (((t25Lo & 0x000000ff) | ((t135 << 8) & t25Lo) | (t24Hi & -0x01000000) | ((((((t24Hi << 1) & -0x01010102) | ((t24Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t135 >>> 24)) & t25Hi)) !== 0) {
      return false;
    }
    let wFixedLo = wpLo;
    let wFixedHi = wpHi;
    let bFixedLo = bpLo;
    let bFixedHi = bpHi;
    let wKingLo = g.wKingLo;
    let wKingHi = g.wKingHi;
    let bKingLo = g.bKingLo;
    let bKingHi = g.bKingHi;
    let wTakeLo = g.wTakeLo;
    let wTakeHi = g.wTakeHi;
    let bTakeLo = g.bTakeLo;
    let bTakeHi = g.bTakeHi;
    let wWallLo = -1;
    let wWallHi = -1;
    let bWallLo = -1;
    let bWallHi = -1;
    let changed = true;
    while (changed) {
      const wWallBeforeLo = wWallLo;
      const wWallBeforeHi = wWallHi;
      const bWallBeforeLo = bWallLo;
      const bWallBeforeHi = bWallHi;
      wWallLo = (wpLo & ~bTakeLo) | wallLo;
      wWallHi = (wpHi & ~bTakeHi) | wallHi;
      bWallLo = (bpLo & ~wTakeLo) | wallLo;
      bWallHi = (bpHi & ~wTakeHi) | wallHi;
      const t136 = bWallHi | wFixedHi;
      const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t136 << 24));
      const wfHi = wFixedHi & wWallHi & (t136 >>> 8);
      const t137 = wWallLo | bFixedLo;
      const bfLo = bFixedLo & bWallLo & (t137 << 8);
      const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t137 >>> 24));
      if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
        break;
      }
      let wLo = wKingLo;
      let wHi = wKingHi;
      let bLo = bKingLo;
      let bHi = bKingHi;
      const t26Lo = (bfLo >>> 8) | (bfHi << 24);
      const t26Hi = bfHi >>> 8;
      const wOpenLo = ~(wfLo | ((t26Lo << 1) & -0x01010102) | ((t26Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo);
      const wOpenHi = ~(wfHi | ((t26Hi << 1) & -0x01010102) | ((t26Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi);
      const t27Lo = wfLo << 8;
      const t27Hi = (wfHi << 8) | (wfLo >>> 24);
      const bOpenLo = ~(bfLo | ((t27Lo << 1) & -0x01010102) | ((t27Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo);
      const bOpenHi = ~(bfHi | ((t27Hi << 1) & -0x01010102) | ((t27Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi);
      // both kings' reaches in one loop, two steps a round: a processor works on the two at once
      const wEastLo = wOpenLo & -0x01010102;
      const wEastHi = wOpenHi & -0x01010102;
      const wWestLo = wOpenLo & 0x7f7f7f7f;
      const wWestHi = wOpenHi & 0x7f7f7f7f;
      const bEastLo = bOpenLo & -0x01010102;
      const bEastHi = bOpenHi & -0x01010102;
      const bWestLo = bOpenLo & 0x7f7f7f7f;
      const bWestHi = bOpenHi & 0x7f7f7f7f;
      let wSeenLo = 0;
      let wSeenHi = 0;
      let bSeenLo = 0;
      let bSeenHi = 0;
      while (((wLo ^ wSeenLo) | (bLo ^ bSeenLo) | (wHi ^ wSeenHi) | (bHi ^ bSeenHi)) !== 0) {
        let vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
        let vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
        let uLo = bLo | (bLo << 8) | (bLo >>> 8) | (bHi << 24);
        let uHi = bHi | (bHi << 8) | (bLo >>> 24) | (bHi >>> 8);
        wSeenLo = wLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wSeenHi = wHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bSeenLo = bLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bSeenHi = bHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
        vLo = wSeenLo | (wSeenLo << 8) | (wSeenLo >>> 8) | (wSeenHi << 24);
        vHi = wSeenHi | (wSeenHi << 8) | (wSeenLo >>> 24) | (wSeenHi >>> 8);
        uLo = bSeenLo | (bSeenLo << 8) | (bSeenLo >>> 8) | (bSeenHi << 24);
        uHi = bSeenHi | (bSeenHi << 8) | (bSeenLo >>> 24) | (bSeenHi >>> 8);
        wLo = wSeenLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wHi = wSeenHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bLo = bSeenLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bHi = bSeenHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
      }
      if ((whiteFrozen && (wLo !== wkLo || wHi !== wkHi)) || (blackFrozen && (bLo !== bkLo || bHi !== bkHi))) {
        return false;
      }
      const t28Lo = bTakeLo | bLo;
      const t28Hi = bTakeHi | bHi;
      const t138 = fillSouth(t28Lo & ~bWallLo, t28Hi & ~bWallHi, ~bWallLo, ~bWallHi), t139 = high;
      const btLo = t28Lo | (t138 >>> 8) | (t139 << 24);
      const btHi = t28Hi | (t139 >>> 8);
      const t29Lo = wTakeLo | wLo;
      const t29Hi = wTakeHi | wHi;
      const t140 = fillNorth(t29Lo & ~wWallLo, t29Hi & ~wWallHi, ~wWallLo, ~wWallHi), t141 = high;
      const wtLo = t29Lo | (t140 << 8);
      const wtHi = t29Hi | (t141 << 8) | (t140 >>> 24);
      changed = wfLo !== wFixedLo || wfHi !== wFixedHi || bfLo !== bFixedLo || bfHi !== bFixedHi || wLo !== wKingLo || wHi !== wKingHi || bLo !== bKingLo || bHi !== bKingHi || btLo !== bTakeLo || btHi !== bTakeHi || wtLo !== wTakeLo || wtHi !== wTakeHi;
      wFixedLo = wfLo;
      wFixedHi = wfHi;
      bFixedLo = bfLo;
      bFixedHi = bfHi;
      wKingLo = wLo;
      wKingHi = wHi;
      bKingLo = bLo;
      bKingHi = bHi;
      wTakeLo = wtLo;
      wTakeHi = wtHi;
      bTakeLo = btLo;
      bTakeHi = btHi;
    }
    const wConeLo = fillNorth(wpLo, wpHi, ~bWallLo, ~bWallHi), wConeHi = high;
    const bConeLo = fillSouth(bpLo, bpHi, ~wWallLo, ~wWallHi), bConeHi = high;
    let wBishLo = g.wBishLo;
    let wBishHi = g.wBishHi;
    let bBishLo = g.bBishLo;
    let bBishHi = g.bBishHi;
    const t146 = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
    if (((bConeLo & 0x000000ff) | ((t146 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t146 >>> 24)) & bConeHi)) !== 0) {
      return false;
    }
    if ((wBishLo | bBishLo | wBishHi | bBishHi) !== 0) {
      const openLo = ~(wFixedLo | bFixedLo);
      const openHi = ~(wFixedHi | bFixedHi);
      // and both sides' bishops
      const openEastLo = openLo & -0x01010102;
      const openEastHi = openHi & -0x01010102;
      const openWestLo = openLo & 0x7f7f7f7f;
      const openWestHi = openHi & 0x7f7f7f7f;
      let wbSeenLo = 0;
      let wbSeenHi = 0;
      let bbSeenLo = 0;
      let bbSeenHi = 0;
      while (((wBishLo ^ wbSeenLo) | (bBishLo ^ bbSeenLo) | (wBishHi ^ wbSeenHi) | (bBishHi ^ bbSeenHi)) !== 0) {
        let vLo = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
        let vHi = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
        let uLo = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
        let uHi = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
        wbSeenLo = wBishLo | ((vLo << 1) & openEastLo) | ((vLo >>> 1) & openWestLo);
        wbSeenHi = wBishHi | ((vHi << 1) & openEastHi) | ((vHi >>> 1) & openWestHi);
        bbSeenLo = bBishLo | ((uLo << 1) & openEastLo) | ((uLo >>> 1) & openWestLo);
        bbSeenHi = bBishHi | ((uHi << 1) & openEastHi) | ((uHi >>> 1) & openWestHi);
        vLo = (wbSeenLo << 8) | (wbSeenLo >>> 8) | (wbSeenHi << 24);
        vHi = (wbSeenHi << 8) | (wbSeenLo >>> 24) | (wbSeenHi >>> 8);
        uLo = (bbSeenLo << 8) | (bbSeenLo >>> 8) | (bbSeenHi << 24);
        uHi = (bbSeenHi << 8) | (bbSeenLo >>> 24) | (bbSeenHi >>> 8);
        wBishLo = wbSeenLo | ((vLo << 1) & openEastLo) | ((vLo >>> 1) & openWestLo);
        wBishHi = wbSeenHi | ((vHi << 1) & openEastHi) | ((vHi >>> 1) & openWestHi);
        bBishLo = bbSeenLo | ((uLo << 1) & openEastLo) | ((uLo >>> 1) & openWestLo);
        bBishHi = bbSeenHi | ((uHi << 1) & openEastHi) | ((uHi >>> 1) & openWestHi);
      }
      const t30Lo = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
      const t30Hi = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
      const t31Lo = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
      const t31Hi = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
      if ((((((t30Lo << 1) & -0x01010102) | ((t30Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t31Lo << 1) & -0x01010102) | ((t31Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t30Hi << 1) & -0x01010102) | ((t30Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t31Hi << 1) & -0x01010102) | ((t31Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
        return false;
      }
    }
    g.wKingLo = wKingLo;
    g.wKingHi = wKingHi;
    g.bKingLo = bKingLo;
    g.bKingHi = bKingHi;
    g.wTakeLo = wTakeLo;
    g.wTakeHi = wTakeHi;
    g.bTakeLo = bTakeLo;
    g.bTakeHi = bTakeHi;
    g.wBishLo = wBishLo;
    g.wBishHi = wBishHi;
    g.bBishLo = bBishLo;
    g.bBishHi = bBishHi;
    g.wConeLo = wConeLo;
    g.wConeHi = wConeHi;
    g.bConeLo = bConeLo;
    g.bConeHi = bConeHi;
    g.wFixedLo = wFixedLo;
    g.wFixedHi = wFixedHi;
    g.bFixedLo = bFixedLo;
    g.bFixedHi = bFixedHi;
    return true;
  }

  // A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
  // that have not moved; they must be fixed.
  const FAMILY_PROVES_S = new Reach();
  function familyProves(c, g, frozenLo, frozenHi, heldLo, heldHi, ask) {
    if (!familyLevel(c, g, frozenLo, frozenHi)) {
      return 0;
    }
    if (((heldLo & ~(g.wFixedLo | g.bFixedLo)) | (heldHi & ~(g.wFixedHi | g.bFixedHi))) !== 0) {
      return 0;
    }
    FAMILY_PROVES_S.wConeLo = g.wConeLo;
    FAMILY_PROVES_S.wConeHi = g.wConeHi;
    FAMILY_PROVES_S.bConeLo = g.bConeLo;
    FAMILY_PROVES_S.bConeHi = g.bConeHi;
    FAMILY_PROVES_S.wKingLo = g.wKingLo;
    FAMILY_PROVES_S.wKingHi = g.wKingHi;
    FAMILY_PROVES_S.bKingLo = g.bKingLo;
    FAMILY_PROVES_S.bKingHi = g.bKingHi;
    FAMILY_PROVES_S.wBishLo = g.wBishLo;
    FAMILY_PROVES_S.wBishHi = g.wBishHi;
    FAMILY_PROVES_S.bBishLo = g.bBishLo;
    FAMILY_PROVES_S.bBishHi = g.bBishHi;
    FAMILY_PROVES_S.boxedLo = 0;
    FAMILY_PROVES_S.boxedHi = 0;
    return ask & ~netLeaksTo(c, FAMILY_PROVES_S, ask);
  }

  // The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
  const POWER_OF_3 = Uint8Array.of(
    1, 3, 9, 27
  );
  const FAMILIES_PROVE_SETS = new Int32Array(324);
  const FAMILIES_PROVE_GAP = new Int32Array(6);
  const FAMILIES_PROVE_G = new Family();
  function familiesProve(c, first, gapsLo, gapsHi, k, frozenLo, frozenHi, ask) {
    let t153, t154;
    for (let i = 0; i < k; i++) {
      const t147 = i << 1;
      const t148 = lsb(gapsLo, gapsHi);
      FAMILIES_PROVE_GAP[t147] = (1 << t148) & ((t148 >> 5) - 1);
      FAMILIES_PROVE_GAP[t147 | 1] = (1 << t148) & -(t148 >> 5);
      if (gapsLo !== 0) gapsLo &= gapsLo - 1; else gapsHi &= gapsHi - 1;
    }
    FAMILIES_PROVE_SETS[0] = first.wKingLo;
    FAMILIES_PROVE_SETS[1] = first.wKingHi;
    FAMILIES_PROVE_SETS[2] = first.bKingLo;
    FAMILIES_PROVE_SETS[3] = first.bKingHi;
    FAMILIES_PROVE_SETS[4] = first.wTakeLo;
    FAMILIES_PROVE_SETS[5] = first.wTakeHi;
    FAMILIES_PROVE_SETS[6] = first.bTakeLo;
    FAMILIES_PROVE_SETS[7] = first.bTakeHi;
    FAMILIES_PROVE_SETS[8] = first.wBishLo;
    FAMILIES_PROVE_SETS[9] = first.wBishHi;
    FAMILIES_PROVE_SETS[10] = first.bBishLo;
    FAMILIES_PROVE_SETS[11] = first.bBishHi;
    for (let f = 1; f < POWER_OF_3[k]; f++) {
      if (ask === 0) {
        return 0;
      }
      FAMILIES_PROVE_G.wpLo = c.wpLo;
      FAMILIES_PROVE_G.wpHi = c.wpHi;
      FAMILIES_PROVE_G.bpLo = c.bpLo;
      FAMILIES_PROVE_G.bpHi = c.bpHi;
      FAMILIES_PROVE_G.wallLo = 0;
      FAMILIES_PROVE_G.wallHi = 0;
      FAMILIES_PROVE_G.wKingLo = 0;
      FAMILIES_PROVE_G.wKingHi = 0;
      FAMILIES_PROVE_G.bKingLo = 0;
      FAMILIES_PROVE_G.bKingHi = 0;
      FAMILIES_PROVE_G.wTakeLo = 0;
      FAMILIES_PROVE_G.wTakeHi = 0;
      FAMILIES_PROVE_G.bTakeLo = 0;
      FAMILIES_PROVE_G.bTakeHi = 0;
      FAMILIES_PROVE_G.wBishLo = 0;
      FAMILIES_PROVE_G.wBishHi = 0;
      FAMILIES_PROVE_G.bBishLo = 0;
      FAMILIES_PROVE_G.bBishHi = 0;
      let heldLo = 0;
      let heldHi = 0;
      let rest = f;
      for (let i = 0; i < k; i++) {
        const state = rest % 3;
        if (state === 1) {
          const t149 = i << 1;
          const t150 = FAMILIES_PROVE_GAP[t149 | 1];
          t153 = (FAMILIES_PROVE_GAP[t149] >>> 8) | (t150 << 24);
          t154 = t150 >>> 8;
        } else {
          const t151 = i << 1;
          const t152 = FAMILIES_PROVE_GAP[t151];
          t153 = t152 << 8;
          t154 = (FAMILIES_PROVE_GAP[t151 | 1] << 8) | (t152 >>> 24);
        }
        const pawnLo = t153;
        const pawnHi = t154;
        rest = Math.trunc(rest / 3);
        if (state === 0) {
          const t155 = i << 1;
          FAMILIES_PROVE_G.wallLo |= FAMILIES_PROVE_GAP[t155];
          FAMILIES_PROVE_G.wallHi |= FAMILIES_PROVE_GAP[t155 | 1];
          const t156 = i << 1;
          const t157 = FAMILIES_PROVE_GAP[t156 | 1];
          const t158 = i << 1;
          const t159 = FAMILIES_PROVE_GAP[t158];
          heldLo |= (FAMILIES_PROVE_GAP[t156] >>> 8) | (t157 << 24) | (t159 << 8);
          heldHi |= (t157 >>> 8) | (FAMILIES_PROVE_GAP[t158 | 1] << 8) | (t159 >>> 24);
          continue;
        }
        if (state === 1) {
          const t160 = i << 1;
          FAMILIES_PROVE_G.wpLo = (FAMILIES_PROVE_G.wpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t160];
          FAMILIES_PROVE_G.wpHi = (FAMILIES_PROVE_G.wpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t160 | 1];
        } else {
          const t161 = i << 1;
          FAMILIES_PROVE_G.bpLo = (FAMILIES_PROVE_G.bpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t161];
          FAMILIES_PROVE_G.bpHi = (FAMILIES_PROVE_G.bpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t161 | 1];
        }
        const from = 6 * (f - state * POWER_OF_3[i]);
        const t162 = from << 1;
        const t163 = i << 1;
        FAMILIES_PROVE_G.wKingLo |= FAMILIES_PROVE_SETS[t162] & ~FAMILIES_PROVE_GAP[t163];
        FAMILIES_PROVE_G.wKingHi |= FAMILIES_PROVE_SETS[t162 | 1] & ~FAMILIES_PROVE_GAP[t163 | 1];
        const t164 = (from + 1) << 1;
        const t165 = i << 1;
        FAMILIES_PROVE_G.bKingLo |= FAMILIES_PROVE_SETS[t164] & ~FAMILIES_PROVE_GAP[t165];
        FAMILIES_PROVE_G.bKingHi |= FAMILIES_PROVE_SETS[t164 | 1] & ~FAMILIES_PROVE_GAP[t165 | 1];
        const t166 = (from + 2) << 1;
        FAMILIES_PROVE_G.wTakeLo |= FAMILIES_PROVE_SETS[t166];
        FAMILIES_PROVE_G.wTakeHi |= FAMILIES_PROVE_SETS[t166 | 1];
        const t167 = (from + 3) << 1;
        FAMILIES_PROVE_G.bTakeLo |= FAMILIES_PROVE_SETS[t167];
        FAMILIES_PROVE_G.bTakeHi |= FAMILIES_PROVE_SETS[t167 | 1];
        const t168 = (from + 4) << 1;
        const t169 = i << 1;
        FAMILIES_PROVE_G.wBishLo |= FAMILIES_PROVE_SETS[t168] & ~FAMILIES_PROVE_GAP[t169];
        FAMILIES_PROVE_G.wBishHi |= FAMILIES_PROVE_SETS[t168 | 1] & ~FAMILIES_PROVE_GAP[t169 | 1];
        const t170 = (from + 5) << 1;
        const t171 = i << 1;
        FAMILIES_PROVE_G.bBishLo |= FAMILIES_PROVE_SETS[t170] & ~FAMILIES_PROVE_GAP[t171];
        FAMILIES_PROVE_G.bBishHi |= FAMILIES_PROVE_SETS[t170 | 1] & ~FAMILIES_PROVE_GAP[t171 | 1];
      }
      ask = familyProves(c, FAMILIES_PROVE_G, frozenLo, frozenHi, heldLo, heldHi, ask);
      const t172 = (6 * f) << 1;
      FAMILIES_PROVE_SETS[t172] = FAMILIES_PROVE_G.wKingLo;
      FAMILIES_PROVE_SETS[t172 | 1] = FAMILIES_PROVE_G.wKingHi;
      const t173 = (6 * f + 1) << 1;
      FAMILIES_PROVE_SETS[t173] = FAMILIES_PROVE_G.bKingLo;
      FAMILIES_PROVE_SETS[t173 | 1] = FAMILIES_PROVE_G.bKingHi;
      const t174 = (6 * f + 2) << 1;
      FAMILIES_PROVE_SETS[t174] = FAMILIES_PROVE_G.wTakeLo;
      FAMILIES_PROVE_SETS[t174 | 1] = FAMILIES_PROVE_G.wTakeHi;
      const t175 = (6 * f + 3) << 1;
      FAMILIES_PROVE_SETS[t175] = FAMILIES_PROVE_G.bTakeLo;
      FAMILIES_PROVE_SETS[t175 | 1] = FAMILIES_PROVE_G.bTakeHi;
      const t176 = (6 * f + 4) << 1;
      FAMILIES_PROVE_SETS[t176] = FAMILIES_PROVE_G.wBishLo;
      FAMILIES_PROVE_SETS[t176 | 1] = FAMILIES_PROVE_G.wBishHi;
      const t177 = (6 * f + 5) << 1;
      FAMILIES_PROVE_SETS[t177] = FAMILIES_PROVE_G.bBishLo;
      FAMILIES_PROVE_SETS[t177 | 1] = FAMILIES_PROVE_G.bBishHi;
    }
    return ask;
  }

  // A level with open pairs: the families first, then the level itself for the sides family A did not leak
  // to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
  const PAIRS_LEVEL_S = new Reach();
  const PAIRS_LEVEL_G = new Family();
  function pairsLevel(c, gapsLo, gapsHi, k, frozenLo, frozenHi, ask) {
    let rest = ask;
    let proven = 0;
    if (k <= MAX_PAIRS) {
      PAIRS_LEVEL_G.wpLo = c.wpLo;
      PAIRS_LEVEL_G.wpHi = c.wpHi;
      PAIRS_LEVEL_G.bpLo = c.bpLo;
      PAIRS_LEVEL_G.bpHi = c.bpHi;
      PAIRS_LEVEL_G.wallLo = gapsLo;
      PAIRS_LEVEL_G.wallHi = gapsHi;
      PAIRS_LEVEL_G.wKingLo = c.wkLo;
      PAIRS_LEVEL_G.wKingHi = c.wkHi;
      PAIRS_LEVEL_G.bKingLo = c.bkLo;
      PAIRS_LEVEL_G.bKingHi = c.bkHi;
      PAIRS_LEVEL_G.wTakeLo = c.wkLo;
      PAIRS_LEVEL_G.wTakeHi = c.wkHi;
      PAIRS_LEVEL_G.bTakeLo = c.bkLo;
      PAIRS_LEVEL_G.bTakeHi = c.bkHi;
      PAIRS_LEVEL_G.wBishLo = c.wbLo;
      PAIRS_LEVEL_G.wBishHi = c.wbHi;
      PAIRS_LEVEL_G.bBishLo = c.bbLo;
      PAIRS_LEVEL_G.bBishHi = c.bbHi;
      if (!familyLevel(c, PAIRS_LEVEL_G, frozenLo, frozenHi)) {
        return 0;
      }
      PAIRS_LEVEL_S.wConeLo = PAIRS_LEVEL_G.wConeLo;
      PAIRS_LEVEL_S.wConeHi = PAIRS_LEVEL_G.wConeHi;
      PAIRS_LEVEL_S.bConeLo = PAIRS_LEVEL_G.bConeLo;
      PAIRS_LEVEL_S.bConeHi = PAIRS_LEVEL_G.bConeHi;
      PAIRS_LEVEL_S.wKingLo = PAIRS_LEVEL_G.wKingLo;
      PAIRS_LEVEL_S.wKingHi = PAIRS_LEVEL_G.wKingHi;
      PAIRS_LEVEL_S.bKingLo = PAIRS_LEVEL_G.bKingLo;
      PAIRS_LEVEL_S.bKingHi = PAIRS_LEVEL_G.bKingHi;
      PAIRS_LEVEL_S.wBishLo = PAIRS_LEVEL_G.wBishLo;
      PAIRS_LEVEL_S.wBishHi = PAIRS_LEVEL_G.wBishHi;
      PAIRS_LEVEL_S.bBishLo = PAIRS_LEVEL_G.bBishLo;
      PAIRS_LEVEL_S.bBishHi = PAIRS_LEVEL_G.bBishHi;
      PAIRS_LEVEL_S.boxedLo = 0;
      PAIRS_LEVEL_S.boxedHi = 0;
      if (((((gapsLo >>> 8) | (gapsHi << 24) | (gapsLo << 8)) & ~(PAIRS_LEVEL_G.wFixedLo | PAIRS_LEVEL_G.bFixedLo)) | (((gapsHi >>> 8) | (gapsHi << 8) | (gapsLo >>> 24)) & ~(PAIRS_LEVEL_G.wFixedHi | PAIRS_LEVEL_G.bFixedHi))) === 0) {
        rest = ask & ~netLeaksTo(c, PAIRS_LEVEL_S, ask);
        if (rest !== 0) {
          proven = familiesProve(c, PAIRS_LEVEL_G, gapsLo, gapsHi, k, frozenLo, frozenHi, rest);
        }
      }
      rest &= ~proven;
    }
    if (rest !== 0 && lockLevel(c, frozenLo, frozenHi, PAIRS_LEVEL_S)) {
      proven |= rest & ~netLeaksTo(c, PAIRS_LEVEL_S, rest);
    }
    return proven;
  }

  // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  // it only stands in the way.
  class Boxes {
    constructor() {
      this.wxLo = 0;
      this.wxHi = 0;
      this.bxLo = 0;
      this.bxHi = 0;
      this.wStepsLo = 0;
      this.wStepsHi = 0;
      this.bStepsLo = 0;
      this.bStepsHi = 0;
      this.wkHolds = false;
      this.bkHolds = false;
    }
  }

  // The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  function boxedSteps(knightsLo, knightsHi, rooksLo, rooksHi, queensLo, queensHi, ownLo, ownHi) {
    const straightLo = rooksLo | queensLo;
    const straightHi = rooksHi | queensHi;
    const t32Lo = (queensLo << 8) | (queensLo >>> 8) | (queensHi << 24);
    const t32Hi = (queensHi << 8) | (queensLo >>> 24) | (queensHi >>> 8);
    let stepsLo = ((straightLo << 1) & -0x01010102) | ((straightLo >>> 1) & 0x7f7f7f7f) | (straightLo << 8) | (straightLo >>> 8) | (straightHi << 24) | ((t32Lo << 1) & -0x01010102) | ((t32Lo >>> 1) & 0x7f7f7f7f);
    let stepsHi = ((straightHi << 1) & -0x01010102) | ((straightHi >>> 1) & 0x7f7f7f7f) | (straightHi << 8) | (straightLo >>> 24) | (straightHi >>> 8) | ((t32Hi << 1) & -0x01010102) | ((t32Hi >>> 1) & 0x7f7f7f7f);
    if (((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0) {
      high = 0;
      return 0;
    }
    while ((knightsLo | knightsHi) !== 0) {
      const t178 = lsb(knightsLo, knightsHi) << 1;
      stepsLo |= knightFrom[t178];
      stepsHi |= knightFrom[t178 | 1];
      if (knightsLo !== 0) knightsLo &= knightsLo - 1; else knightsHi &= knightsHi - 1;
    }
    const t179 = ((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0;
    high = t179 ? 0 : stepsHi;
    return t179 ? 0 : stepsLo;
  }

  // Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  // and out of the enemy king's and bishops' reach.
  function stillBishops(bLo, bHi, heldLo, heldHi, enemyReachLo, enemyReachHi) {
    let stillLo = bLo & ~enemyReachLo;
    let stillHi = bHi & ~enemyReachHi;
    let lastLo = 0;
    let lastHi = 0;
    while (stillLo !== lastLo || stillHi !== lastHi) {
      let mLo = stillLo;
      let mHi = stillHi;
      lastLo = stillLo;
      lastHi = stillHi;
      while ((mLo | mHi) !== 0) {
        const t180 = lsb(mLo, mHi);
        const oneLo = (1 << t180) & ((t180 >> 5) - 1);
        const oneHi = (1 << t180) & -(t180 >> 5);
        if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
        const t33Lo = (oneLo << 8) | (oneLo >>> 8) | (oneHi << 24);
        const t33Hi = (oneHi << 8) | (oneLo >>> 24) | (oneHi >>> 8);
        if ((((((t33Lo << 1) & -0x01010102) | ((t33Lo >>> 1) & 0x7f7f7f7f)) & ~(heldLo | lastLo)) | ((((t33Hi << 1) & -0x01010102) | ((t33Hi >>> 1) & 0x7f7f7f7f)) & ~(heldHi | lastHi))) !== 0) {
          stillLo &= ~oneLo;
          stillHi &= ~oneHi;
        }
      }
    }
    high = stillHi;
    return stillLo;
  }

  // One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
  function boxedLevel(c, x, frozenLo, frozenHi, out) {
    let t183, t184, t187, t188;
    const wpLo = c.wpLo;
    const wpHi = c.wpHi;
    const bpLo = c.bpLo;
    const bpHi = c.bpHi;
    const wkLo = c.wkLo;
    const wkHi = c.wkHi;
    const bkLo = c.bkLo;
    const bkHi = c.bkHi;
    const wxLo = x.wxLo;
    const wxHi = x.wxHi;
    const bxLo = x.bxLo;
    const bxHi = x.bxHi;
    const whiteFrozen = frozenLo === wkLo && frozenHi === wkHi;
    const blackFrozen = frozenLo === bkLo && frozenHi === bkHi;
    if (whiteFrozen) {
      const t181 = zone(wkLo, wkHi), t182 = high;
      t183 = t181;
      t184 = t182;
    } else {
      t183 = 0;
      t184 = 0;
    }
    const nearWhiteLo = t183;
    const nearWhiteHi = t184;
    if (blackFrozen) {
      const t185 = zone(bkLo, bkHi), t186 = high;
      t187 = t185;
      t188 = t186;
    } else {
      t187 = 0;
      t188 = 0;
    }
    const nearBlackLo = t187;
    const nearBlackHi = t188;
    let wConeLo = wpLo;
    let wConeHi = wpHi;
    let bConeLo = bpLo;
    let bConeHi = bpHi;
    let wFixedLo = wpLo;
    let wFixedHi = wpHi;
    let bFixedLo = bpLo;
    let bFixedHi = bpHi;
    let wKingLo = wkLo;
    let wKingHi = wkHi;
    let bKingLo = bkLo;
    let bKingHi = bkHi;
    let wBishLo = c.wbLo;
    let wBishHi = c.wbHi;
    let bBishLo = c.bbLo;
    let bBishHi = c.bbHi;
    let wTakeLo = wkLo;
    let wTakeHi = wkHi;
    let bTakeLo = bkLo;
    let bTakeHi = bkHi;
    let changed = true;
    while (changed) {
      const wBoxedLo = wxLo & ~(bKingLo | bBishLo);
      const wBoxedHi = wxHi & ~(bKingHi | bBishHi);
      const bBoxedLo = bxLo & ~(wKingLo | wBishLo);
      const bBoxedHi = bxHi & ~(wKingHi | wBishHi);
      const wallsLo = frozenLo | wBoxedLo | bBoxedLo;
      const wallsHi = frozenHi | wBoxedHi | bBoxedHi;
      const wWallLo = (wpLo & ~bTakeLo) | wallsLo;
      const wWallHi = (wpHi & ~bTakeHi) | wallsHi;
      const bWallLo = (bpLo & ~wTakeLo) | wallsLo;
      const bWallHi = (bpHi & ~wTakeHi) | wallsHi;
      const t189 = bWallHi | wFixedHi;
      const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t189 << 24));
      const wfHi = wFixedHi & wWallHi & (t189 >>> 8);
      const t190 = wWallLo | bFixedLo;
      const bfLo = bFixedLo & bWallLo & (t190 << 8);
      const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t190 >>> 24));
      const wcLo = fillNorth(wConeLo, wConeHi, ~bWallLo, ~bWallHi), wcHi = high;
      const bcLo = fillSouth(bConeLo, bConeHi, ~wWallLo, ~wWallHi), bcHi = high;
      const wStillLo = stillBishops(c.wbLo, c.wbHi, wfLo | wBoxedLo, wfHi | wBoxedHi, bKingLo | bBishLo, bKingHi | bBishHi), wStillHi = high;
      const bStillLo = stillBishops(c.bbLo, c.bbHi, bfLo | bBoxedLo, bfHi | bBoxedHi, wKingLo | wBishLo, wKingHi | wBishHi), bStillHi = high;
      let wLo = wKingLo;
      let wHi = wKingHi;
      let bLo = bKingLo;
      let bHi = bKingHi;
      let wbLo = wBishLo;
      let wbHi = wBishHi;
      let bbLo = bBishLo;
      let bbHi = bBishHi;
      const openLo = ~(wfLo | bfLo);
      const openHi = ~(wfHi | bfHi);
      const t34Lo = (bfLo >>> 8) | (bfHi << 24);
      const t34Hi = bfHi >>> 8;
      const wOpenLo = ~(wfLo | ((t34Lo << 1) & -0x01010102) | ((t34Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | wBoxedLo | wStillLo);
      const wOpenHi = ~(wfHi | ((t34Hi << 1) & -0x01010102) | ((t34Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | wBoxedHi | wStillHi);
      const t35Lo = wfLo << 8;
      const t35Hi = (wfHi << 8) | (wfLo >>> 24);
      const bOpenLo = ~(bfLo | ((t35Lo << 1) & -0x01010102) | ((t35Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | bBoxedLo | bStillLo);
      const bOpenHi = ~(bfHi | ((t35Hi << 1) & -0x01010102) | ((t35Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | bBoxedHi | bStillHi);
      // both kings' reaches in one loop, two steps a round: a processor works on the two at once
      const wEastLo = wOpenLo & -0x01010102;
      const wEastHi = wOpenHi & -0x01010102;
      const wWestLo = wOpenLo & 0x7f7f7f7f;
      const wWestHi = wOpenHi & 0x7f7f7f7f;
      const bEastLo = bOpenLo & -0x01010102;
      const bEastHi = bOpenHi & -0x01010102;
      const bWestLo = bOpenLo & 0x7f7f7f7f;
      const bWestHi = bOpenHi & 0x7f7f7f7f;
      let wSeenLo = 0;
      let wSeenHi = 0;
      let bSeenLo = 0;
      let bSeenHi = 0;
      while (((wLo ^ wSeenLo) | (bLo ^ bSeenLo) | (wHi ^ wSeenHi) | (bHi ^ bSeenHi)) !== 0) {
        let vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
        let vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
        let uLo = bLo | (bLo << 8) | (bLo >>> 8) | (bHi << 24);
        let uHi = bHi | (bHi << 8) | (bLo >>> 24) | (bHi >>> 8);
        wSeenLo = wLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wSeenHi = wHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bSeenLo = bLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bSeenHi = bHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
        vLo = wSeenLo | (wSeenLo << 8) | (wSeenLo >>> 8) | (wSeenHi << 24);
        vHi = wSeenHi | (wSeenHi << 8) | (wSeenLo >>> 24) | (wSeenHi >>> 8);
        uLo = bSeenLo | (bSeenLo << 8) | (bSeenLo >>> 8) | (bSeenHi << 24);
        uHi = bSeenHi | (bSeenHi << 8) | (bSeenLo >>> 24) | (bSeenHi >>> 8);
        wLo = wSeenLo | (vLo & wOpenLo) | ((vLo << 1) & wEastLo) | ((vLo >>> 1) & wWestLo);
        wHi = wSeenHi | (vHi & wOpenHi) | ((vHi << 1) & wEastHi) | ((vHi >>> 1) & wWestHi);
        bLo = bSeenLo | (uLo & bOpenLo) | ((uLo << 1) & bEastLo) | ((uLo >>> 1) & bWestLo);
        bHi = bSeenHi | (uHi & bOpenHi) | ((uHi << 1) & bEastHi) | ((uHi >>> 1) & bWestHi);
      }
      // and both sides' bishops
      const openEastLo = openLo & -0x01010102;
      const openEastHi = openHi & -0x01010102;
      const openWestLo = openLo & 0x7f7f7f7f;
      const openWestHi = openHi & 0x7f7f7f7f;
      let wbSeenLo = 0;
      let wbSeenHi = 0;
      let bbSeenLo = 0;
      let bbSeenHi = 0;
      while (((wbLo ^ wbSeenLo) | (bbLo ^ bbSeenLo) | (wbHi ^ wbSeenHi) | (bbHi ^ bbSeenHi)) !== 0) {
        let vLo = (wbLo << 8) | (wbLo >>> 8) | (wbHi << 24);
        let vHi = (wbHi << 8) | (wbLo >>> 24) | (wbHi >>> 8);
        let uLo = (bbLo << 8) | (bbLo >>> 8) | (bbHi << 24);
        let uHi = (bbHi << 8) | (bbLo >>> 24) | (bbHi >>> 8);
        wbSeenLo = wbLo | ((vLo << 1) & openEastLo) | ((vLo >>> 1) & openWestLo);
        wbSeenHi = wbHi | ((vHi << 1) & openEastHi) | ((vHi >>> 1) & openWestHi);
        bbSeenLo = bbLo | ((uLo << 1) & openEastLo) | ((uLo >>> 1) & openWestLo);
        bbSeenHi = bbHi | ((uHi << 1) & openEastHi) | ((uHi >>> 1) & openWestHi);
        vLo = (wbSeenLo << 8) | (wbSeenLo >>> 8) | (wbSeenHi << 24);
        vHi = (wbSeenHi << 8) | (wbSeenLo >>> 24) | (wbSeenHi >>> 8);
        uLo = (bbSeenLo << 8) | (bbSeenLo >>> 8) | (bbSeenHi << 24);
        uHi = (bbSeenHi << 8) | (bbSeenLo >>> 24) | (bbSeenHi >>> 8);
        wbLo = wbSeenLo | ((vLo << 1) & openEastLo) | ((vLo >>> 1) & openWestLo);
        wbHi = wbSeenHi | ((vHi << 1) & openEastHi) | ((vHi >>> 1) & openWestHi);
        bbLo = bbSeenLo | ((uLo << 1) & openEastLo) | ((uLo >>> 1) & openWestLo);
        bbHi = bbSeenHi | ((uHi << 1) & openEastHi) | ((uHi >>> 1) & openWestHi);
      }
      const t36Lo = bTakeLo | bLo;
      const t36Hi = bTakeHi | bHi;
      const t199 = fillSouth(t36Lo & ~bWallLo, t36Hi & ~bWallHi, ~bWallLo, ~bWallHi), t200 = high;
      const btLo = t36Lo | (t199 >>> 8) | (t200 << 24);
      const btHi = t36Hi | (t200 >>> 8);
      const t37Lo = wTakeLo | wLo;
      const t37Hi = wTakeHi | wHi;
      const t201 = fillNorth(t37Lo & ~wWallLo, t37Hi & ~wWallHi, ~wWallLo, ~wWallHi), t202 = high;
      const wtLo = t37Lo | (t201 << 8);
      const wtHi = t37Hi | (t202 << 8) | (t201 >>> 24);
      changed = wcLo !== wConeLo || wcHi !== wConeHi || bcLo !== bConeLo || bcHi !== bConeHi || wfLo !== wFixedLo || wfHi !== wFixedHi || bfLo !== bFixedLo || bfHi !== bFixedHi || wLo !== wKingLo || wHi !== wKingHi || bLo !== bKingLo || bHi !== bKingHi || wbLo !== wBishLo || wbHi !== wBishHi || bbLo !== bBishLo || bbHi !== bBishHi || btLo !== bTakeLo || btHi !== bTakeHi || wtLo !== wTakeLo || wtHi !== wTakeHi;
      wConeLo = wcLo;
      wConeHi = wcHi;
      bConeLo = bcLo;
      bConeHi = bcHi;
      wFixedLo = wfLo;
      wFixedHi = wfHi;
      bFixedLo = bfLo;
      bFixedHi = bfHi;
      wKingLo = wLo;
      wKingHi = wHi;
      bKingLo = bLo;
      bKingHi = bHi;
      wBishLo = wbLo;
      wBishHi = wbHi;
      bBishLo = bbLo;
      bBishHi = bbHi;
      wTakeLo = wtLo;
      wTakeHi = wtHi;
      bTakeLo = btLo;
      bTakeHi = btHi;
    }
    const wLastLo = wxLo & ~(bKingLo | bBishLo);
    const wLastHi = wxHi & ~(bKingHi | bBishHi);
    const bLastLo = bxLo & ~(wKingLo | wBishLo);
    const bLastHi = bxHi & ~(wKingHi | wBishHi);
    const t203 = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
    if (((bConeLo & 0x000000ff) | ((t203 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t203 >>> 24)) & bConeHi)) !== 0) {
      return false;
    }
    const t204 = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);   // a pawn can take one
    const t205 = ((bConeHi << 1) & -0x01010102) | ((bConeHi >>> 1) & 0x7f7f7f7f);
    if ((((t204 << 8) & bxLo) | ((((((bConeLo << 1) & -0x01010102) | ((bConeLo >>> 1) & 0x7f7f7f7f)) >>> 8) | (t205 << 24)) & wxLo) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t204 >>> 24)) & bxHi) | ((t205 >>> 8) & wxHi)) !== 0) {
      return false;
    }
    if ((whiteFrozen && (wKingLo !== wkLo || wKingHi !== wkHi)) || (blackFrozen && (bKingLo !== bkLo || bKingHi !== bkHi))) {
      return false;
    }
    const t38Lo = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
    const t38Hi = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t39Lo = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t39Hi = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t38Lo << 1) & -0x01010102) | ((t38Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t39Lo << 1) & -0x01010102) | ((t39Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t38Hi << 1) & -0x01010102) | ((t38Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t39Hi << 1) & -0x01010102) | ((t39Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
      return false;
    }
    // does every step square stay held?
    const t206 = stillBishops(c.wbLo, c.wbHi, wFixedLo | wLastLo, wFixedHi | wLastHi, bKingLo | bBishLo, bKingHi | bBishHi), t207 = high;
    const t208 = whiteFrozen && x.wkHolds;
    const wHeldLo = wFixedLo | wLastLo | t206 | (t208 ? wkLo : 0);
    const wHeldHi = wFixedHi | wLastHi | t207 | (t208 ? wkHi : 0);
    const t209 = stillBishops(c.bbLo, c.bbHi, bFixedLo | bLastLo, bFixedHi | bLastHi, wKingLo | wBishLo, wKingHi | wBishHi), t210 = high;
    const t211 = blackFrozen && x.bkHolds;
    const bHeldLo = bFixedLo | bLastLo | t209 | (t211 ? bkLo : 0);
    const bHeldHi = bFixedHi | bLastHi | t210 | (t211 ? bkHi : 0);
    if (((x.wStepsLo & ~wHeldLo) | (x.bStepsLo & ~bHeldLo) | (x.wStepsHi & ~wHeldHi) | (x.bStepsHi & ~bHeldHi)) !== 0) {
      return false;
    }
    out.wConeLo = wConeLo;
    out.wConeHi = wConeHi;
    out.bConeLo = bConeLo;
    out.bConeHi = bConeHi;
    out.wKingLo = wKingLo;
    out.wKingHi = wKingHi;
    out.bKingLo = bKingLo;
    out.bKingHi = bKingHi;
    out.wBishLo = wBishLo;
    out.wBishHi = wBishHi;
    out.bBishLo = bBishLo;
    out.bBishHi = bBishHi;
    out.boxedLo = wxLo | bxLo;
    out.boxedHi = wxHi | bxHi;
    return true;
  }

  // A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
  function rookOrQueenFree(lo, hi) {
    const wLo = lo[WHITE | ROOK] | lo[WHITE | QUEEN];
    const wHi = hi[WHITE | ROOK] | hi[WHITE | QUEEN];
    const vLo = lo[BLACK | ROOK] | lo[BLACK | QUEEN];
    const vHi = hi[BLACK | ROOK] | hi[BLACK | QUEEN];
    return (((((wLo << 1) & -0x01010102) | ((wLo >>> 1) & 0x7f7f7f7f)) & ~lo[WHITE]) | ((((vLo << 1) & -0x01010102) | ((vLo >>> 1) & 0x7f7f7f7f)) & ~lo[BLACK]) | ((((wHi << 1) & -0x01010102) | ((wHi >>> 1) & 0x7f7f7f7f)) & ~hi[WHITE]) | ((((vHi << 1) & -0x01010102) | ((vHi >>> 1) & 0x7f7f7f7f)) & ~hi[BLACK])) !== 0;
  }

  // The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  const BOXED_TEST_X = new Boxes();
  const BOXED_TEST_C = new Census();
  const BOXED_TEST_S = new Reach();
  function boxedTest(lo, hi, side, castling, ask) {
    let t212, t213, t219, t220, t221, t222, t223;
    const wkLo = lo[WHITE | KING];
    const wkHi = hi[WHITE | KING];
    const bkLo = lo[BLACK | KING];
    const bkHi = hi[BLACK | KING];
    const noneLo = 0;
    const noneHi = 0;
    BOXED_TEST_X.wxLo = lo[WHITE | KNIGHT] | lo[WHITE | ROOK] | lo[WHITE | QUEEN];
    BOXED_TEST_X.wxHi = hi[WHITE | KNIGHT] | hi[WHITE | ROOK] | hi[WHITE | QUEEN];
    BOXED_TEST_X.bxLo = lo[BLACK | KNIGHT] | lo[BLACK | ROOK] | lo[BLACK | QUEEN];
    BOXED_TEST_X.bxHi = hi[BLACK | KNIGHT] | hi[BLACK | ROOK] | hi[BLACK | QUEEN];
    // A frozen king may hold a step only without a castling right left, and not where a castling leaves
    // it beside its rook (the tests are not asked after a castling).
    BOXED_TEST_X.wkHolds = (castling & 3) === 0 && (t212 = wkLo & 4, ((lo[WHITE | ROOK] & (((wkLo & 0x00000040) >>> 1) | (t212 << 1))) | (hi[WHITE | ROOK] & (t212 >>> 31))) === 0);
    BOXED_TEST_X.bkHolds = (castling & 12) === 0 && (t213 = bkHi & 0x40000000, ((lo[BLACK | ROOK] & (t213 << 31)) | (hi[BLACK | ROOK] & ((t213 >>> 1) | ((bkHi & 0x04000000) << 1)))) === 0);
    const t214 = boxedSteps(lo[WHITE | KNIGHT], hi[WHITE | KNIGHT], lo[WHITE | ROOK], hi[WHITE | ROOK], lo[WHITE | QUEEN], hi[WHITE | QUEEN], lo[WHITE] & ~(BOXED_TEST_X.wkHolds ? noneLo : wkLo), hi[WHITE] & ~(BOXED_TEST_X.wkHolds ? noneHi : wkHi)), t215 = high;
    BOXED_TEST_X.wStepsLo = t214;
    BOXED_TEST_X.wStepsHi = t215;
    if ((BOXED_TEST_X.wxLo | BOXED_TEST_X.wxHi) !== 0 && (BOXED_TEST_X.wStepsLo | BOXED_TEST_X.wStepsHi) === 0) {
      return 0;
    }
    const t216 = boxedSteps(lo[BLACK | KNIGHT], hi[BLACK | KNIGHT], lo[BLACK | ROOK], hi[BLACK | ROOK], lo[BLACK | QUEEN], hi[BLACK | QUEEN], lo[BLACK] & ~(BOXED_TEST_X.bkHolds ? noneLo : bkLo), hi[BLACK] & ~(BOXED_TEST_X.bkHolds ? noneHi : bkHi)), t217 = high;
    BOXED_TEST_X.bStepsLo = t216;
    BOXED_TEST_X.bStepsHi = t217;
    if ((BOXED_TEST_X.bxLo | BOXED_TEST_X.bxHi) !== 0 && (BOXED_TEST_X.bStepsLo | BOXED_TEST_X.bStepsHi) === 0) {
      return 0;
    }
    takeCensus(lo, hi, side, BOXED_TEST_C);
    const t40Lo = (BOXED_TEST_C.wpLo << 8) | (BOXED_TEST_C.bpLo >>> 8) | (BOXED_TEST_C.bpHi << 24);
    const t40Hi = (BOXED_TEST_C.wpHi << 8) | (BOXED_TEST_C.wpLo >>> 24) | (BOXED_TEST_C.bpHi >>> 8);
    const heldLo = BOXED_TEST_C.wpLo | BOXED_TEST_C.bpLo | ((t40Lo << 1) & -0x01010102) | ((t40Lo >>> 1) & 0x7f7f7f7f);
    const heldHi = BOXED_TEST_C.wpHi | BOXED_TEST_C.bpHi | ((t40Hi << 1) & -0x01010102) | ((t40Hi >>> 1) & 0x7f7f7f7f);
    let open = ask;
    for (let i = 0; i < 3; i++) {
      if (open === 0) {
        break;
      }
      if (i === 0) {
        t219 = 0;
        t220 = 0;
      } else {
        const t218 = i === 1;
        t219 = t218 ? wkLo : bkLo;
        t220 = t218 ? wkHi : bkHi;
      }
      const frozenLo = t219;
      const frozenHi = t220;
      if (i === 1) {
        t221 = BOXED_TEST_X.wxLo | BOXED_TEST_C.wbLo;
        t222 = BOXED_TEST_X.wxHi | BOXED_TEST_C.wbHi;
      } else {
        t221 = BOXED_TEST_X.bxLo | BOXED_TEST_C.bbLo;
        t222 = BOXED_TEST_X.bxHi | BOXED_TEST_C.bbHi;
      }
      const ownLo = t221;
      const ownHi = t222;
      if ((frozenLo | frozenHi) !== 0 && (t223 = lsb(frozenLo, frozenHi) << 1, ((kingFrom[t223] & ~(heldLo | ownLo)) | (kingFrom[t223 | 1] & ~(heldHi | ownHi))) !== 0)) {
        continue;
      }
      if (boxedLevel(BOXED_TEST_C, BOXED_TEST_X, frozenLo, frozenHi, BOXED_TEST_S)) {
        open = netLeaksTo(BOXED_TEST_C, BOXED_TEST_S, open);
      }
    }
    return ask & ~open;
  }

  // The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  // no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
  function materStuck(lo, hi, flagged) {
    let t228, t229, t230, t231, t232, t233, t234, t235, t238, t239, t243, t244, t249, t250, t251, t252;
    const mater = flagged ^ WHITE;
    const white = flagged === WHITE;
    const t224 = flagged | PAWN;
    const pawnsLo = lo[t224];
    const pawnsHi = hi[t224];
    const t225 = flagged | KING;
    const kingLo = lo[t225];
    const kingHi = hi[t225];
    const t226 = mater | PAWN;
    const enemyPawnsLo = lo[t226];
    const enemyPawnsHi = hi[t226];
    const t227 = mater | KING;
    const enemyKingLo = lo[t227];
    const enemyKingHi = hi[t227];
    const occLo = pawnsLo | kingLo | enemyPawnsLo | enemyKingLo;
    const occHi = pawnsHi | kingHi | enemyPawnsHi | enemyKingHi;
    if (white) {
      t228 = pawnsLo << 8;
      t229 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t228 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t229 = pawnsHi >>> 8;
    }
    const upLo = t228;
    const upHi = t229;
    if (!white) {
      t230 = enemyPawnsLo << 8;
      t231 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    } else {
      t230 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
      t231 = enemyPawnsHi >>> 8;
    }
    const enemyUpLo = t230;
    const enemyUpHi = t231;
    if (((enemyUpLo & ~occLo) | (enemyUpHi & ~occHi)) !== 0 && ((upLo & ~occLo) | (upHi & ~occHi)) !== 0) {
      return false;
    }
    if (white) {
      const t41Lo = pawnsLo << 8;
      const t41Hi = (pawnsHi << 8) | (pawnsLo >>> 24);
      t232 = ((t41Lo << 1) & -0x01010102) | ((t41Lo >>> 1) & 0x7f7f7f7f);
      t233 = ((t41Hi << 1) & -0x01010102) | ((t41Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t42Lo = (pawnsLo >>> 8) | (pawnsHi << 24);
      const t42Hi = pawnsHi >>> 8;
      t232 = ((t42Lo << 1) & -0x01010102) | ((t42Lo >>> 1) & 0x7f7f7f7f);
      t233 = ((t42Hi << 1) & -0x01010102) | ((t42Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t232;
    const hitsHi = t233;
    if (!white) {
      const t43Lo = enemyPawnsLo << 8;
      const t43Hi = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
      t234 = ((t43Lo << 1) & -0x01010102) | ((t43Lo >>> 1) & 0x7f7f7f7f);
      t235 = ((t43Hi << 1) & -0x01010102) | ((t43Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t44Lo = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
      const t44Hi = enemyPawnsHi >>> 8;
      t234 = ((t44Lo << 1) & -0x01010102) | ((t44Lo >>> 1) & 0x7f7f7f7f);
      t235 = ((t44Hi << 1) & -0x01010102) | ((t44Hi >>> 1) & 0x7f7f7f7f);
    }
    const enemyHitsLo = t234;
    const enemyHitsHi = t235;
    if (((hitsLo & (enemyPawnsLo | enemyKingLo)) | (hitsHi & (enemyPawnsHi | enemyKingHi))) !== 0) {
      return false;   // a capture is left
    }
    const oneLo = upLo & ~occLo;
    const oneHi = upHi & ~occHi;
    if (white) {
      const t236 = oneLo & 0x00ff0000;
      t238 = t236 << 8;
      t239 = t236 >>> 24;
    } else {
      const t237 = oneHi & 0x0000ff00;
      t238 = t237 << 24;
      t239 = t237 >>> 8;
    }
    const twoLo = t238 & ~occLo;
    const twoHi = t239 & ~occHi;
    const pushesLo = oneLo | twoLo;
    const pushesHi = oneHi | twoHi;
    const t240 = lsb(enemyKingLo, enemyKingHi) << 1;
    const nearLo = kingFrom[t240];
    const nearHi = kingFrom[t240 | 1];
    const t241 = lsb(kingLo, kingHi) << 1;
    const stepsLo = kingFrom[t241] & ~pawnsLo & ~enemyHitsLo & ~nearLo;
    const stepsHi = kingFrom[t241 | 1] & ~pawnsHi & ~enemyHitsHi & ~nearHi;
    const check = ((kingLo & enemyHitsLo) | (kingHi & enemyHitsHi)) !== 0;
    if (check && (stepsLo | stepsHi) === 0) {
      return false;   // mated now
    }
    const stays = (pushesLo | pushesHi) !== 0 && !check;   // a pawn moves instead: the king stays
    if ((stepsLo | stepsHi) === 0 && !stays) {
      return true;   // stalemate now
    }
    if (stays) {   // next to the king wherever it goes
      const t242 = lsb(kingLo, kingHi) << 1;
      t243 = kingFrom[t242];
      t244 = kingFrom[t242 | 1];
    } else {
      t243 = -1;
      t244 = -1;
    }
    let coveredLo = t243;
    let coveredHi = t244;
    let mLo = stepsLo;
    let mHi = stepsHi;
    while ((mLo | mHi) !== 0) {
      const t245 = lsb(mLo, mHi) << 1;
      coveredLo &= kingFrom[t245];
      coveredHi &= kingFrom[t245 | 1];
      if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
    }
    const t246 = (stepsLo | stepsHi) === 0;   // a pawn may be freed
    if (((enemyUpLo & ~(pawnsLo | enemyPawnsLo | enemyKingLo | (t246 ? kingLo : 0))) | (enemyUpHi & ~(pawnsHi | enemyPawnsHi | enemyKingHi | (t246 ? kingHi : 0)))) !== 0) {
      return false;
    }
    if (((enemyHitsLo & pawnsLo) | (enemyHitsHi & pawnsHi)) !== 0) {
      return false;   // or take one
    }
    if (!white) {   // these pawns keep their attacks
      const t247 = upLo & occLo;
      t249 = t247 << 8;
      t250 = ((upHi & occHi) << 8) | (t247 >>> 24);
    } else {
      const t248 = upHi & occHi;
      t249 = ((upLo & occLo) >>> 8) | (t248 << 24);
      t250 = t248 >>> 8;
    }
    const blockedLo = pawnsLo & t249;
    const blockedHi = pawnsHi & t250;
    if (white) {
      const t45Lo = blockedLo << 8;
      const t45Hi = (blockedHi << 8) | (blockedLo >>> 24);
      t251 = ((t45Lo << 1) & -0x01010102) | ((t45Lo >>> 1) & 0x7f7f7f7f);
      t252 = ((t45Hi << 1) & -0x01010102) | ((t45Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t46Lo = (blockedLo >>> 8) | (blockedHi << 24);
      const t46Hi = blockedHi >>> 8;
      t251 = ((t46Lo << 1) & -0x01010102) | ((t46Lo >>> 1) & 0x7f7f7f7f);
      t252 = ((t46Hi << 1) & -0x01010102) | ((t46Hi >>> 1) & 0x7f7f7f7f);
    }
    if (((nearLo & ~(enemyPawnsLo | t251 | coveredLo)) | (nearHi & ~(enemyPawnsHi | t252 | coveredHi))) !== 0) {
      return false;
    }
    if (((pushesLo & (enemyHitsLo | nearLo)) | (pushesHi & (enemyHitsHi | nearHi))) !== 0) {
      return false;   // a push opens a capture
    }
    // no en passant
    return ((twoLo & (((enemyPawnsLo << 1) & -0x01010102) | ((enemyPawnsLo >>> 1) & 0x7f7f7f7f))) | (twoHi & (((enemyPawnsHi << 1) & -0x01010102) | ((enemyPawnsHi >>> 1) & 0x7f7f7f7f)))) === 0;
  }

  // The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  // move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  // this one.
  function forcedStep(lo, hi, side, afterLo, afterHi) {
    let t256, t257, t259, t260, t263, t264, t51Lo, t51Hi, t52Lo, t52Hi;
    const them = side ^ WHITE;
    const white = side === WHITE;
    const t253 = side | KING;
    const kingLo = lo[t253];
    const kingHi = hi[t253];
    const t254 = side | PAWN;
    const ownLo = lo[t254];
    const ownHi = hi[t254];
    const t255 = them | PAWN;
    const enemiesLo = lo[t255];
    const enemiesHi = hi[t255];
    if (white) {
      const t47Lo = kingLo << 8;
      const t47Hi = (kingHi << 8) | (kingLo >>> 24);
      t256 = ((t47Lo << 1) & -0x01010102) | ((t47Lo >>> 1) & 0x7f7f7f7f);
      t257 = ((t47Hi << 1) & -0x01010102) | ((t47Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t48Lo = (kingLo >>> 8) | (kingHi << 24);
      const t48Hi = kingHi >>> 8;
      t256 = ((t48Lo << 1) & -0x01010102) | ((t48Lo >>> 1) & 0x7f7f7f7f);
      t257 = ((t48Hi << 1) & -0x01010102) | ((t48Hi >>> 1) & 0x7f7f7f7f);
    }
    const checkingLo = t256 & enemiesLo;
    const checkingHi = t257 & enemiesHi;
    const t258 = lsb(kingLo, kingHi) << 1;
    if (!white) {
      const t49Lo = enemiesLo << 8;
      const t49Hi = (enemiesHi << 8) | (enemiesLo >>> 24);
      t259 = ((t49Lo << 1) & -0x01010102) | ((t49Lo >>> 1) & 0x7f7f7f7f);
      t260 = ((t49Hi << 1) & -0x01010102) | ((t49Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t50Lo = (enemiesLo >>> 8) | (enemiesHi << 24);
      const t50Hi = enemiesHi >>> 8;
      t259 = ((t50Lo << 1) & -0x01010102) | ((t50Lo >>> 1) & 0x7f7f7f7f);
      t260 = ((t50Hi << 1) & -0x01010102) | ((t50Hi >>> 1) & 0x7f7f7f7f);
    }
    const t261 = them | KING;
    const t262 = lsb(lo[t261], hi[t261]) << 1;
    const stepLo = kingFrom[t258] & ~ownLo & ~t259 & ~kingFrom[t262];
    const stepHi = kingFrom[t258 | 1] & ~ownHi & ~t260 & ~kingFrom[t262 | 1];
    if ((stepLo | stepHi) === 0 || ((stepLo & (stepLo - 1)) | (stepLo !== 0 ? stepHi : stepHi & (stepHi - 1))) !== 0 || ((!white ? (t51Lo = checkingLo << 8, t51Hi = (checkingHi << 8) | (checkingLo >>> 24), t263 = ((t51Lo << 1) & -0x01010102) | ((t51Lo >>> 1) & 0x7f7f7f7f), t264 = ((t51Hi << 1) & -0x01010102) | ((t51Hi >>> 1) & 0x7f7f7f7f)) : (t52Lo = (checkingLo >>> 8) | (checkingHi << 24), t52Hi = checkingHi >>> 8, t263 = ((t52Lo << 1) & -0x01010102) | ((t52Lo >>> 1) & 0x7f7f7f7f), t264 = ((t52Hi << 1) & -0x01010102) | ((t52Hi >>> 1) & 0x7f7f7f7f))), ((t263 & ownLo) | (t264 & ownHi)) !== 0)) {
      return false;
    }
    for (let i = 0; i < 16; i++) {
      afterLo[i] = lo[i];
      afterHi[i] = hi[i];
    }
    const t265 = side | KING;
    afterLo[t265] = stepLo;
    afterHi[t265] = stepHi;
    afterLo[side] = (lo[side] & ~kingLo) | stepLo;
    afterHi[side] = (hi[side] & ~kingHi) | stepHi;
    const t266 = them | PAWN;
    afterLo[t266] = enemiesLo & ~stepLo;
    afterHi[t266] = enemiesHi & ~stepHi;
    afterLo[them] = lo[them] & ~stepLo;
    afterHi[them] = hi[them] & ~stepHi;
    return true;
  }

  // One level: of the sides in open, those it leaves open.
  const ONE_LEVEL_S = new Reach();
  function oneLevel(c, gapsLo, gapsHi, frozenLo, frozenHi, open) {
    if ((gapsLo | gapsHi) !== 0) {
      return open & ~pairsLevel(c, gapsLo, gapsHi, count(gapsLo, gapsHi), frozenLo, frozenHi, open);
    }
    if (!lockLevel(c, frozenLo, frozenHi, ONE_LEVEL_S)) {
      return open;
    }
    return netLeaksTo(c, ONE_LEVEL_S, open);
  }

  // The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  // frozen at first, then White's, then Black's.
  const SIMPLE_TEST_C = new Census();
  function simpleTest(lo, hi, side, ask) {
    let t268;
    takeCensus(lo, hi, side, SIMPLE_TEST_C);
    const gapsLo = (SIMPLE_TEST_C.wpLo << 8) & ((SIMPLE_TEST_C.bpLo >>> 8) | (SIMPLE_TEST_C.bpHi << 24)) & ~(SIMPLE_TEST_C.wpLo | SIMPLE_TEST_C.bpLo);
    const gapsHi = ((SIMPLE_TEST_C.wpHi << 8) | (SIMPLE_TEST_C.wpLo >>> 24)) & (SIMPLE_TEST_C.bpHi >>> 8) & ~(SIMPLE_TEST_C.wpHi | SIMPLE_TEST_C.bpHi);
    let open = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, 0, 0, ask);
    if (open !== 0) {
      const t53Lo = (SIMPLE_TEST_C.wpLo << 8) | (SIMPLE_TEST_C.bpLo >>> 8) | (SIMPLE_TEST_C.bpHi << 24);
      const t53Hi = (SIMPLE_TEST_C.wpHi << 8) | (SIMPLE_TEST_C.wpLo >>> 24) | (SIMPLE_TEST_C.bpHi >>> 8);
      const heldLo = SIMPLE_TEST_C.wpLo | SIMPLE_TEST_C.bpLo | ((t53Lo << 1) & -0x01010102) | ((t53Lo >>> 1) & 0x7f7f7f7f);
      const heldHi = SIMPLE_TEST_C.wpHi | SIMPLE_TEST_C.bpHi | ((t53Hi << 1) & -0x01010102) | ((t53Hi >>> 1) & 0x7f7f7f7f);
      const t267 = lsb(SIMPLE_TEST_C.wkLo, SIMPLE_TEST_C.wkHi) << 1;
      if (((kingFrom[t267] & ~heldLo) | (kingFrom[t267 | 1] & ~heldHi)) === 0) {
        open = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, SIMPLE_TEST_C.wkLo, SIMPLE_TEST_C.wkHi, open);
      }
      if (open !== 0 && (t268 = lsb(SIMPLE_TEST_C.bkLo, SIMPLE_TEST_C.bkHi) << 1, ((kingFrom[t268] & ~heldLo) | (kingFrom[t268 | 1] & ~heldHi)) === 0)) {
        open = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, SIMPLE_TEST_C.bkLo, SIMPLE_TEST_C.bkHi, open);
      }
      if ((open & (side === WHITE ? ASK_WHITE : ASK_BLACK)) !== 0 && (SIMPLE_TEST_C.wbLo | SIMPLE_TEST_C.bbLo | SIMPLE_TEST_C.wbHi | SIMPLE_TEST_C.bbHi) === 0 && materStuck(lo, hi, side)) {
        open &= ~(side === WHITE ? ASK_WHITE : ASK_BLACK);
      }
    }
    return ask & ~open;
  }

  // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  const LOCK_BOARD_AFTER_LO = new Int32Array(16);
  const LOCK_BOARD_AFTER_HI = new Int32Array(16);
  function lockBoard(lo, hi, side, castling, ask) {
    let t273, t274, t269, t270, t54Lo, t54Hi, t271, t272, t55Lo, t55Hi, t275;
    const bishopsLo = lo[WHITE | BISHOP] | lo[BLACK | BISHOP];
    const bishopsHi = hi[WHITE | BISHOP] | hi[BLACK | BISHOP];
    const simpleLo = lo[WHITE | PAWN] | lo[BLACK | PAWN] | lo[WHITE | KING] | lo[BLACK | KING] | bishopsLo;
    const simpleHi = hi[WHITE | PAWN] | hi[BLACK | PAWN] | hi[WHITE | KING] | hi[BLACK | KING] | bishopsHi;
    if ((lo[WHITE] | lo[BLACK]) !== simpleLo || (hi[WHITE] | hi[BLACK]) !== simpleHi) {
      return rookOrQueenFree(lo, hi) ? 0 : boxedTest(lo, hi, side, castling, ask);
    }
    if ((bishopsLo | bishopsHi) === 0 && ((side === WHITE ? (t269 = side | KING, t270 = lo[t269], t54Lo = t270 << 8, t54Hi = (hi[t269] << 8) | (t270 >>> 24), t273 = ((t54Lo << 1) & -0x01010102) | ((t54Lo >>> 1) & 0x7f7f7f7f), t274 = ((t54Hi << 1) & -0x01010102) | ((t54Hi >>> 1) & 0x7f7f7f7f)) : (t271 = side | KING, t272 = hi[t271], t55Lo = (lo[t271] >>> 8) | (t272 << 24), t55Hi = t272 >>> 8, t273 = ((t55Lo << 1) & -0x01010102) | ((t55Lo >>> 1) & 0x7f7f7f7f), t274 = ((t55Hi << 1) & -0x01010102) | ((t55Hi >>> 1) & 0x7f7f7f7f))), t275 = (side ^ WHITE) | PAWN, ((t273 & lo[t275]) | (t274 & hi[t275])) !== 0)) {
      if (forcedStep(lo, hi, side, LOCK_BOARD_AFTER_LO, LOCK_BOARD_AFTER_HI)) {
        return simpleTest(LOCK_BOARD_AFTER_LO, LOCK_BOARD_AFTER_HI, side ^ WHITE, ask);
      }
    }
    return simpleTest(lo, hi, side, ask);
  }
  return lockBoard;
})();
