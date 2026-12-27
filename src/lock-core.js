/* ═══ Mateless · lock-core.js — the lock detector ═══

   The lock detector itself, on bitboards: of the sides in ask (1 White, 2 Black), those that can never be mated because
   the pawns, kings and bishops are locked. Written by tools/arbiter/build.py from tools/arbiter/source, the one source of
   the arbiter and of the lock detector in every language: edit it there. lock.js says what it computes and when the
   ladder asks it; it keeps the same detector written out set by set, for the certificates (lockSets). */
export const lockBoard = (() => {
  let high = 0;   // a function that gives a set returns its lo and leaves its hi here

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
    const t18 = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
    const t19 = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
    high = (t18 ? 0x55aa55aa : 0) | (t19 ? -0x55aa55ab : 0);
    return (t18 ? 0x55aa55aa : 0) | (t19 ? -0x55aa55ab : 0);
  }

  function takeCensus(lo, hi, c) {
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
    const t20 = twinSquares(c.wbLo, c.wbHi), t21 = high;
    c.wTwinLo = t20;
    c.wTwinHi = t21;
    const t22 = twinSquares(c.bbLo, c.bbHi), t23 = high;
    c.bTwinLo = t22;
    c.bTwinHi = t23;
  }

  // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  // where the mater's king can; twins: where the second flight rule does not count.
  function netCatches(hitsLo, hitsHi, kingLo, kingHi, bishopsLo, bishopsHi, coneLo, coneHi, materLo, materHi, boxedLo, boxedHi, twinsLo, twinsHi) {
    const t24 = zone(materLo, materHi), t25 = high;
    const freeLo = ~(coneLo | boxedLo | t24 | hitsLo);
    const freeHi = ~(coneHi | boxedHi | t25 | hitsHi);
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
      const t2Lo = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
      const t2Hi = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
      const t3Lo = (s.bConeLo >>> 8) | (s.bConeHi << 24);
      const t3Hi = s.bConeHi >>> 8;
      const hitsLo = ((t2Lo << 1) & -0x01010102) | ((t2Lo >>> 1) & 0x7f7f7f7f) | ((t3Lo << 1) & -0x01010102) | ((t3Lo >>> 1) & 0x7f7f7f7f);
      const hitsHi = ((t2Hi << 1) & -0x01010102) | ((t2Hi >>> 1) & 0x7f7f7f7f) | ((t3Hi << 1) & -0x01010102) | ((t3Hi >>> 1) & 0x7f7f7f7f);
      if (netCatches(hitsLo, hitsHi, s.wKingLo, s.wKingHi, s.wBishLo, s.wBishHi, s.wConeLo, s.wConeHi, s.bKingLo, s.bKingHi, s.boxedLo, s.boxedHi, c.wTwinLo, c.wTwinHi)) {
        leaks |= ASK_WHITE;
      }
    }
    if ((ask & ASK_BLACK) !== 0) {
      const t4Lo = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
      const t4Hi = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
      const t5Lo = s.wConeLo << 8;
      const t5Hi = (s.wConeHi << 8) | (s.wConeLo >>> 24);
      const hitsLo = ((t4Lo << 1) & -0x01010102) | ((t4Lo >>> 1) & 0x7f7f7f7f) | ((t5Lo << 1) & -0x01010102) | ((t5Lo >>> 1) & 0x7f7f7f7f);
      const hitsHi = ((t4Hi << 1) & -0x01010102) | ((t4Hi >>> 1) & 0x7f7f7f7f) | ((t5Hi << 1) & -0x01010102) | ((t5Hi >>> 1) & 0x7f7f7f7f);
      if (netCatches(hitsLo, hitsHi, s.bKingLo, s.bKingHi, s.bBishLo, s.bBishHi, s.bConeLo, s.bConeHi, s.wKingLo, s.wKingHi, s.boxedLo, s.boxedHi, c.bTwinLo, c.bTwinHi)) {
        leaks |= ASK_BLACK;
      }
    }
    return leaks;
  }

  // One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  // structure leaks whichever side is asked about, otherwise the sets the net reads.
  function lockLevel(c, out) {
    const wpLo = c.wpLo;
    const wpHi = c.wpHi;
    const bpLo = c.bpLo;
    const bpHi = c.bpHi;
    const t27 = fillNorth(wpLo, wpHi, ~(bpLo & ~c.wkLo), ~(bpHi & ~c.wkHi)), t28 = high;
    const t6Lo = t27;
    const t6Hi = t28;
    const t29 = fillSouth(bpLo, bpHi, ~(wpLo & ~c.bkLo), ~(wpHi & ~c.bkHi)), t30 = high;
    const t7Lo = t29;
    const t7Hi = t30;
    const t31 = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f);
    if (((t7Lo & 0x000000ff) | ((t31 << 8) & t7Lo) | (t6Hi & -0x01000000) | ((((((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t31 >>> 24)) & t7Hi)) !== 0) {
      return false;
    }
    let wFixedLo = wpLo;
    let wFixedHi = wpHi;
    let bFixedLo = bpLo;
    let bFixedHi = bpHi;
    let wKingLo = c.wkLo;
    let wKingHi = c.wkHi;
    let bKingLo = c.bkLo;
    let bKingHi = c.bkHi;
    let wTakeLo = c.wkLo;
    let wTakeHi = c.wkHi;
    let bTakeLo = c.bkLo;
    let bTakeHi = c.bkHi;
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
      wWallLo = wpLo & ~bTakeLo;
      wWallHi = wpHi & ~bTakeHi;
      bWallLo = bpLo & ~wTakeLo;
      bWallHi = bpHi & ~wTakeHi;
      const t32 = bWallHi | wFixedHi;
      const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t32 << 24));
      const wfHi = wFixedHi & wWallHi & (t32 >>> 8);
      const t33 = wWallLo | bFixedLo;
      const bfLo = bFixedLo & bWallLo & (t33 << 8);
      const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t33 >>> 24));
      if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
        break;
      }
      let wLo = wKingLo;
      let wHi = wKingHi;
      let bLo = bKingLo;
      let bHi = bKingHi;
      const t8Lo = (bfLo >>> 8) | (bfHi << 24);
      const t8Hi = bfHi >>> 8;
      const wOpenLo = ~(wfLo | ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f));
      const wOpenHi = ~(wfHi | ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f));
      const t9Lo = wfLo << 8;
      const t9Hi = (wfHi << 8) | (wfLo >>> 24);
      const bOpenLo = ~(bfLo | ((t9Lo << 1) & -0x01010102) | ((t9Lo >>> 1) & 0x7f7f7f7f));
      const bOpenHi = ~(bfHi | ((t9Hi << 1) & -0x01010102) | ((t9Hi >>> 1) & 0x7f7f7f7f));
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
      const t10Lo = bTakeLo | bLo;
      const t10Hi = bTakeHi | bHi;
      const t34 = fillSouth(t10Lo & ~bWallLo, t10Hi & ~bWallHi, ~bWallLo, ~bWallHi), t35 = high;
      const btLo = t10Lo | (t34 >>> 8) | (t35 << 24);
      const btHi = t10Hi | (t35 >>> 8);
      const t11Lo = wTakeLo | wLo;
      const t11Hi = wTakeHi | wHi;
      const t36 = fillNorth(t11Lo & ~wWallLo, t11Hi & ~wWallHi, ~wWallLo, ~wWallHi), t37 = high;
      const wtLo = t11Lo | (t36 << 8);
      const wtHi = t11Hi | (t37 << 8) | (t36 >>> 24);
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
    let wBishLo = c.wbLo;
    let wBishHi = c.wbHi;
    let bBishLo = c.bbLo;
    let bBishHi = c.bbHi;
    const t42 = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
    if (((bConeLo & 0x000000ff) | ((t42 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t42 >>> 24)) & bConeHi)) !== 0) {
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
      const t12Lo = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
      const t12Hi = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
      const t13Lo = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
      const t13Hi = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
      if ((((((t12Lo << 1) & -0x01010102) | ((t12Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t13Lo << 1) & -0x01010102) | ((t13Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t12Hi << 1) & -0x01010102) | ((t12Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t13Hi << 1) & -0x01010102) | ((t13Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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

  // Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  // bishops of one side on one colour.
  const LOCK_CENSUS_S = new Reach();
  function lockCensus(c, ask) {
    if ((c.wTwinLo | c.bTwinLo | c.wTwinHi | c.bTwinHi) !== 0) {
      return 0;
    }
    if (!lockLevel(c, LOCK_CENSUS_S)) {
      return 0;
    }
    return ask & ~netLeaksTo(c, LOCK_CENSUS_S, ask);
  }

  // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  const LOCK_BOARD_C = new Census();
  function lockBoard(lo, hi, ask) {
    const piecesLo = lo[WHITE | KNIGHT] | lo[WHITE | ROOK] | lo[WHITE | QUEEN] | lo[BLACK | KNIGHT] | lo[BLACK | ROOK] | lo[BLACK | QUEEN];
    const piecesHi = hi[WHITE | KNIGHT] | hi[WHITE | ROOK] | hi[WHITE | QUEEN] | hi[BLACK | KNIGHT] | hi[BLACK | ROOK] | hi[BLACK | QUEEN];
    if ((piecesLo | piecesHi) !== 0) {
      return 0;
    }
    takeCensus(lo, hi, LOCK_BOARD_C);
    return lockCensus(LOCK_BOARD_C, ask);
  }
  return lockBoard;
})();
