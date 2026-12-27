// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
// Here a set is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): JavaScript counts fast in 32 bits, not in 64. A
// function that gives a set returns lo and leaves hi in high.

let high = 0;

/* The lowest square of a set that is not empty; how many squares a set has. */
function count(lo: number, hi: number): number {
  lo -= (lo >>> 1) & 0x55555555;
  hi -= (hi >>> 1) & 0x55555555;
  lo = (lo & 0x33333333) + ((lo >>> 2) & 0x33333333) + (hi & 0x33333333) + ((hi >>> 2) & 0x33333333);
  return Math.imul((lo & 0x0f0f0f0f) + ((lo >>> 4) & 0x0f0f0f0f), 0x01010101) >>> 24;
}

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
export class Pieces {
  whitePawnsLo: number;
  whitePawnsHi: number;
  blackPawnsLo: number;
  blackPawnsHi: number;
  whiteKingLo: number;
  whiteKingHi: number;
  blackKingLo: number;
  blackKingHi: number;
  whiteBishopsLo: number;
  whiteBishopsHi: number;
  blackBishopsLo: number;
  blackBishopsHi: number;
  othersLo: number;
  othersHi: number;
  enPassant: boolean;
  constructor() {
    this.whitePawnsLo = 0;
    this.whitePawnsHi = 0;
    this.blackPawnsLo = 0;
    this.blackPawnsHi = 0;
    this.whiteKingLo = 0;
    this.whiteKingHi = 0;
    this.blackKingLo = 0;
    this.blackKingHi = 0;
    this.whiteBishopsLo = 0;
    this.whiteBishopsHi = 0;
    this.blackBishopsLo = 0;
    this.blackBishopsHi = 0;
    this.othersLo = 0;   // knights, rooks and queens of both sides
    this.othersHi = 0;
    this.enPassant = false;   // the side to move can capture en passant
  }
}

// ==== 2. Bitboards ====

// Every square of the set and its eight neighbours.
function zone(wLo: number, wHi: number): number {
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
const ASK_BOTH = 3;

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
class Census {
  wpLo: number;
  wpHi: number;
  bpLo: number;
  bpHi: number;
  wkLo: number;
  wkHi: number;
  bkLo: number;
  bkHi: number;
  wbLo: number;
  wbHi: number;
  bbLo: number;
  bbHi: number;
  wTwinLo: number;
  wTwinHi: number;
  bTwinLo: number;
  bTwinHi: number;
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
  wConeLo: number;
  wConeHi: number;
  bConeLo: number;
  bConeHi: number;
  wKingLo: number;
  wKingHi: number;
  bKingLo: number;
  bKingHi: number;
  wBishLo: number;
  wBishHi: number;
  bBishLo: number;
  bBishHi: number;
  boxedLo: number;
  boxedHi: number;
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
function fillNorth(gLo: number, gHi: number, pLo: number, pHi: number): number {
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

function fillSouth(gLo: number, gHi: number, pLo: number, pHi: number): number {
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
function twinSquares(bLo: number, bHi: number): number {
  const darkLo = bLo & -0x55aa55ab;
  const darkHi = bHi & -0x55aa55ab;
  const lightLo = bLo & 0x55aa55aa;
  const lightHi = bHi & 0x55aa55aa;
  const t20: boolean = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
  const t21: boolean = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
  high = (t20 ? 0x55aa55aa : 0) | (t21 ? -0x55aa55ab : 0);
  return (t20 ? 0x55aa55aa : 0) | (t21 ? -0x55aa55ab : 0);
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
function netCatches(hitsLo: number, hitsHi: number, kingLo: number, kingHi: number, bishopsLo: number, bishopsHi: number, coneLo: number, coneHi: number, materLo: number, materHi: number, boxedLo: number, boxedHi: number, twinsLo: number, twinsHi: number): boolean {
  const t22 = zone(materLo, materHi), t23 = high;
  const freeLo = ~(coneLo | boxedLo | t22 | hitsLo);
  const freeHi = ~(coneHi | boxedHi | t23 | hitsHi);
  const spareLo = freeLo & ~bishopsLo;
  const spareHi = freeHi & ~bishopsHi;
  const twoLo = ((freeLo << 8) | (freeLo >>> 8) | (freeHi << 24)) & (((freeLo << 1) & -0x01010102) | ((freeLo >>> 1) & 0x7f7f7f7f)) & ~twinsLo;
  const twoHi = ((freeHi << 8) | (freeLo >>> 24) | (freeHi >>> 8)) & (((freeHi << 1) & -0x01010102) | ((freeHi >>> 1) & 0x7f7f7f7f)) & ~twinsHi;
  return ((hitsLo & kingLo & ~(((spareLo << 1) & -0x01010102) | ((spareLo >>> 1) & 0x7f7f7f7f) | (spareLo << 8) | (spareLo >>> 8) | (spareHi << 24) | twoLo)) | (hitsHi & kingHi & ~(((spareHi << 1) & -0x01010102) | ((spareHi >>> 1) & 0x7f7f7f7f) | (spareHi << 8) | (spareLo >>> 24) | (spareHi >>> 8) | twoHi))) !== 0;
}

// Of the sides in ask, those whose king the net can catch.
function netLeaksTo(c: Census, s: Reach, ask: number): number {
  let leaks: number = 0;
  if ((ask & ASK_WHITE) !== 0) {
    const t2Lo: number = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
    const t2Hi: number = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
    const t3Lo: number = (s.bConeLo >>> 8) | (s.bConeHi << 24);
    const t3Hi: number = s.bConeHi >>> 8;
    const hitsLo = ((t2Lo << 1) & -0x01010102) | ((t2Lo >>> 1) & 0x7f7f7f7f) | ((t3Lo << 1) & -0x01010102) | ((t3Lo >>> 1) & 0x7f7f7f7f);
    const hitsHi = ((t2Hi << 1) & -0x01010102) | ((t2Hi >>> 1) & 0x7f7f7f7f) | ((t3Hi << 1) & -0x01010102) | ((t3Hi >>> 1) & 0x7f7f7f7f);
    if (netCatches(hitsLo, hitsHi, s.wKingLo, s.wKingHi, s.wBishLo, s.wBishHi, s.wConeLo, s.wConeHi, s.bKingLo, s.bKingHi, s.boxedLo, s.boxedHi, c.wTwinLo, c.wTwinHi)) {
      leaks |= ASK_WHITE;
    }
  }
  if ((ask & ASK_BLACK) !== 0) {
    const t4Lo: number = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
    const t4Hi: number = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
    const t5Lo: number = s.wConeLo << 8;
    const t5Hi: number = (s.wConeHi << 8) | (s.wConeLo >>> 24);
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
function lockLevel(c: Census, out: Reach): boolean {
  const wpLo = c.wpLo;
  const wpHi = c.wpHi;
  const bpLo = c.bpLo;
  const bpHi = c.bpHi;
  const t25 = fillNorth(wpLo, wpHi, ~(bpLo & ~c.wkLo), ~(bpHi & ~c.wkHi)), t26 = high;
  const t6Lo: number = t25;
  const t6Hi: number = t26;
  const t27 = fillSouth(bpLo, bpHi, ~(wpLo & ~c.bkLo), ~(wpHi & ~c.bkHi)), t28 = high;
  const t7Lo: number = t27;
  const t7Hi: number = t28;
  const t29: number = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f);
  if (((t7Lo & 0x000000ff) | ((t29 << 8) & t7Lo) | (t6Hi & -0x01000000) | ((((((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t29 >>> 24)) & t7Hi)) !== 0) {
    return false;
  }
  let wFixedLo: number = wpLo;
  let wFixedHi: number = wpHi;
  let bFixedLo: number = bpLo;
  let bFixedHi: number = bpHi;
  let wKingLo: number = c.wkLo;
  let wKingHi: number = c.wkHi;
  let bKingLo: number = c.bkLo;
  let bKingHi: number = c.bkHi;
  let wTakeLo: number = c.wkLo;
  let wTakeHi: number = c.wkHi;
  let bTakeLo: number = c.bkLo;
  let bTakeHi: number = c.bkHi;
  let wWallLo: number = -1;
  let wWallHi: number = -1;
  let bWallLo: number = -1;
  let bWallHi: number = -1;
  let changed: boolean = true;
  while (changed) {
    const wWallBeforeLo = wWallLo;
    const wWallBeforeHi = wWallHi;
    const bWallBeforeLo = bWallLo;
    const bWallBeforeHi = bWallHi;
    wWallLo = wpLo & ~bTakeLo;
    wWallHi = wpHi & ~bTakeHi;
    bWallLo = bpLo & ~wTakeLo;
    bWallHi = bpHi & ~wTakeHi;
    const t30: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t30 << 24));
    const wfHi = wFixedHi & wWallHi & (t30 >>> 8);
    const t31: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t31 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t31 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    let wLo: number = wKingLo;
    let wHi: number = wKingHi;
    let bLo: number = bKingLo;
    let bHi: number = bKingHi;
    const t8Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t8Hi: number = bfHi >>> 8;
    const wOpenLo = ~(wfLo | ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f));
    const wOpenHi = ~(wfHi | ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f));
    const t9Lo: number = wfLo << 8;
    const t9Hi: number = (wfHi << 8) | (wfLo >>> 24);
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
    let wSeenLo: number = 0;
    let wSeenHi: number = 0;
    let bSeenLo: number = 0;
    let bSeenHi: number = 0;
    while (((wLo ^ wSeenLo) | (bLo ^ bSeenLo) | (wHi ^ wSeenHi) | (bHi ^ bSeenHi)) !== 0) {
      let vLo: number = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
      let vHi: number = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
      let uLo: number = bLo | (bLo << 8) | (bLo >>> 8) | (bHi << 24);
      let uHi: number = bHi | (bHi << 8) | (bLo >>> 24) | (bHi >>> 8);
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
    const t10Lo: number = bTakeLo | bLo;
    const t10Hi: number = bTakeHi | bHi;
    const t32 = fillSouth(t10Lo & ~bWallLo, t10Hi & ~bWallHi, ~bWallLo, ~bWallHi), t33 = high;
    const btLo = t10Lo | (t32 >>> 8) | (t33 << 24);
    const btHi = t10Hi | (t33 >>> 8);
    const t11Lo: number = wTakeLo | wLo;
    const t11Hi: number = wTakeHi | wHi;
    const t34 = fillNorth(t11Lo & ~wWallLo, t11Hi & ~wWallHi, ~wWallLo, ~wWallHi), t35 = high;
    const wtLo = t11Lo | (t34 << 8);
    const wtHi = t11Hi | (t35 << 8) | (t34 >>> 24);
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
  let wBishLo: number = c.wbLo;
  let wBishHi: number = c.wbHi;
  let bBishLo: number = c.bbLo;
  let bBishHi: number = c.bbHi;
  const t40: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t40 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t40 >>> 24)) & bConeHi)) !== 0) {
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
    let wbSeenLo: number = 0;
    let wbSeenHi: number = 0;
    let bbSeenLo: number = 0;
    let bbSeenHi: number = 0;
    while (((wBishLo ^ wbSeenLo) | (bBishLo ^ bbSeenLo) | (wBishHi ^ wbSeenHi) | (bBishHi ^ bbSeenHi)) !== 0) {
      let vLo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
      let vHi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
      let uLo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
      let uHi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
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
    const t12Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
    const t12Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t13Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t13Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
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
function lockCensus(c: Census, ask: number): number {
  if ((c.wTwinLo | c.bTwinLo | c.wTwinHi | c.bTwinHi) !== 0) {
    return 0;
  }
  if (!lockLevel(c, LOCK_CENSUS_S)) {
    return 0;
  }
  return ask & ~netLeaksTo(c, LOCK_CENSUS_S, ask);
}

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
function kingsStand(p: Pieces): boolean {
  if ((p.whiteKingLo | p.whiteKingHi) === 0 || (p.blackKingLo | p.blackKingHi) === 0 || ((p.whiteKingLo & (p.whiteKingLo - 1)) | (p.whiteKingLo !== 0 ? p.whiteKingHi : p.whiteKingHi & (p.whiteKingHi - 1))) !== 0 || ((p.blackKingLo & (p.blackKingLo - 1)) | (p.blackKingLo !== 0 ? p.blackKingHi : p.blackKingHi & (p.blackKingHi - 1))) !== 0) {
    return false;
  }
  const t41 = zone(p.whiteKingLo, p.whiteKingHi), t42 = high;
  return ((t41 & p.blackKingLo) | (t42 & p.blackKingHi)) === 0;
}

// Of the sides in ask, those the lock proves.
const PROVEN_SIDES_C = new Census();
function provenSides(p: Pieces, ask: number): number {
  if ((p.othersLo | p.othersHi) !== 0 || p.enPassant || !kingsStand(p)) {
    return 0;
  }
  PROVEN_SIDES_C.wpLo = p.whitePawnsLo;
  PROVEN_SIDES_C.wpHi = p.whitePawnsHi;
  PROVEN_SIDES_C.bpLo = p.blackPawnsLo;
  PROVEN_SIDES_C.bpHi = p.blackPawnsHi;
  PROVEN_SIDES_C.wkLo = p.whiteKingLo;
  PROVEN_SIDES_C.wkHi = p.whiteKingHi;
  PROVEN_SIDES_C.bkLo = p.blackKingLo;
  PROVEN_SIDES_C.bkHi = p.blackKingHi;
  PROVEN_SIDES_C.wbLo = p.whiteBishopsLo;
  PROVEN_SIDES_C.wbHi = p.whiteBishopsHi;
  PROVEN_SIDES_C.bbLo = p.blackBishopsLo;
  PROVEN_SIDES_C.bbHi = p.blackBishopsHi;
  const t43 = twinSquares(PROVEN_SIDES_C.wbLo, PROVEN_SIDES_C.wbHi), t44 = high;
  PROVEN_SIDES_C.wTwinLo = t43;
  PROVEN_SIDES_C.wTwinHi = t44;
  const t45 = twinSquares(PROVEN_SIDES_C.bbLo, PROVEN_SIDES_C.bbHi), t46 = high;
  PROVEN_SIDES_C.bTwinLo = t45;
  PROVEN_SIDES_C.bTwinHi = t46;
  return lockCensus(PROVEN_SIDES_C, ask);
}

// Can White (white = true) or Black never be mated, by the lock detector?
export function cannotBeMated(p: Pieces, white: boolean): boolean {
  return provenSides(p, white ? ASK_WHITE : ASK_BLACK) !== 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
export function neverMated(p: Pieces): number {
  return provenSides(p, ASK_BOTH);
}

// ==== 5. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
function nextField(text: Uint8Array, n: number, i: number): number {
  while (i < n && text[i] !== 32) {
    i++;
  }
  while (i < n && text[i] === 32) {
    i++;
  }
  return i;
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
const FEN_MAN = Uint8Array.of(
  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108,
  124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11,
  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11,
  9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
);

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
const READ_BOARD_SETS = new Int32Array(26);
function readBoard(p: Pieces, text: Uint8Array, n: number): number {
  let i: number = 0;
  let sq: number = 56;
  let end: number = 64;
  for (let k = 0; k < 13; k++) {
    const t47: number = k << 1;
    READ_BOARD_SETS[t47] = 0;
    READ_BOARD_SETS[t47 | 1] = 0;
  }
  while (i < n && text[i] !== 32) {
    const c = text[i];
    i++;
    if (c === 47) {
      end -= 8;
      sq = end - 8;
      if (end === 0) {
        break;
      }
      continue;
    }
    const man = c < 128 ? FEN_MAN[c] : 11;
    if (sq < end) {
      const t48: number = (man & 15) << 1;
      READ_BOARD_SETS[t48] |= (1 << sq) & ((sq >> 5) - 1);
      READ_BOARD_SETS[t48 | 1] |= (1 << sq) & -(sq >> 5);
    }
    sq += (man >> 4) + 1;
  }
  p.whitePawnsLo = READ_BOARD_SETS[0];
  p.whitePawnsHi = READ_BOARD_SETS[1];
  p.blackPawnsLo = READ_BOARD_SETS[2];
  p.blackPawnsHi = READ_BOARD_SETS[3];
  p.whiteKingLo = READ_BOARD_SETS[4];
  p.whiteKingHi = READ_BOARD_SETS[5];
  p.blackKingLo = READ_BOARD_SETS[6];
  p.blackKingHi = READ_BOARD_SETS[7];
  p.whiteBishopsLo = READ_BOARD_SETS[8];
  p.whiteBishopsHi = READ_BOARD_SETS[9];
  p.blackBishopsLo = READ_BOARD_SETS[10];
  p.blackBishopsHi = READ_BOARD_SETS[11];
  p.othersLo = READ_BOARD_SETS[12] | READ_BOARD_SETS[14] | READ_BOARD_SETS[16] | READ_BOARD_SETS[18] | READ_BOARD_SETS[20] | READ_BOARD_SETS[22];
  p.othersHi = READ_BOARD_SETS[13] | READ_BOARD_SETS[15] | READ_BOARD_SETS[17] | READ_BOARD_SETS[19] | READ_BOARD_SETS[21] | READ_BOARD_SETS[23];
  return nextField(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
function readFields(p: Pieces, text: Uint8Array, n: number, from: number): void {
  let t50: number, t51: number;
  const white = from >= n || text[from] !== 98;
  let i: number = nextField(text, n, from);
  i = nextField(text, n, i);
  if (i + 1 >= n) {
    return;
  }
  const targetFile = text[i] - 97;
  const targetRank = text[i + 1] - 49;
  if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
    return;
  }
  const t49: number = 8 * targetRank + targetFile;
  const targetLo = (1 << t49) & ((t49 >> 5) - 1);
  const targetHi = (1 << t49) & -(t49 >> 5);
  if (white) {
    const t14Lo: number = (targetLo >>> 8) | (targetHi << 24);
    const t14Hi: number = targetHi >>> 8;
    t50 = (((t14Lo << 1) & -0x01010102) | ((t14Lo >>> 1) & 0x7f7f7f7f)) & p.whitePawnsLo;
    t51 = (((t14Hi << 1) & -0x01010102) | ((t14Hi >>> 1) & 0x7f7f7f7f)) & p.whitePawnsHi;
  } else {
    const t15Lo: number = targetLo << 8;
    const t15Hi: number = (targetHi << 8) | (targetLo >>> 24);
    t50 = (((t15Lo << 1) & -0x01010102) | ((t15Lo >>> 1) & 0x7f7f7f7f)) & p.blackPawnsLo;
    t51 = (((t15Hi << 1) & -0x01010102) | ((t15Hi >>> 1) & 0x7f7f7f7f)) & p.blackPawnsHi;
  }
  p.enPassant = (t50 | t51) !== 0;
}

function readPieces(p: Pieces, text: Uint8Array, n: number): void {
  const from = readBoard(p, text, n);
  readFields(p, text, n, from);
}

/* The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
export function fromFen(fen: string): Pieces {
  const n = fen.length, text = new Uint8Array(n), p = new Pieces();
  for (let i = 0; i < n; i++) text[i] = fen.charCodeAt(i);
  readPieces(p, text, n);
  return p;
}
