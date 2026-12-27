// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
// Here a set is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): JavaScript counts fast in 32 bits, not in 64. A
// function that gives a set returns lo and leaves hi in high.

let high = 0;

/* The lowest square of a set that is not empty; how many squares a set has. */
function lsb(lo: number, hi: number): number { return lo !== 0 ? 31 - Math.clz32(lo & -lo) : 63 - Math.clz32(hi & -hi); }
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
  whiteKnightsLo: number;
  whiteKnightsHi: number;
  blackKnightsLo: number;
  blackKnightsHi: number;
  whiteRooksLo: number;
  whiteRooksHi: number;
  blackRooksLo: number;
  blackRooksHi: number;
  whiteQueensLo: number;
  whiteQueensHi: number;
  blackQueensLo: number;
  blackQueensHi: number;
  whiteToMove: boolean;
  enPassant: boolean;
  whiteCastles: boolean;
  blackCastles: boolean;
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
    this.whiteKnightsLo = 0;
    this.whiteKnightsHi = 0;
    this.blackKnightsLo = 0;
    this.blackKnightsHi = 0;
    this.whiteRooksLo = 0;
    this.whiteRooksHi = 0;
    this.blackRooksLo = 0;
    this.blackRooksHi = 0;
    this.whiteQueensLo = 0;
    this.whiteQueensHi = 0;
    this.blackQueensLo = 0;
    this.blackQueensHi = 0;
    this.whiteToMove = false;
    this.enPassant = false;   // the side to move can capture en passant
    this.whiteCastles = false;   // White has a castling right (its king and that rook in place)
    this.blackCastles = false;
  }
}

// ==== 2. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const BLACK = 0;
const WHITE = 8;
const PAWN = 1;
const KING = 2;
const QUEEN = 3;
const KNIGHT = 4;
const ROOK = 5;
const BISHOP = 6;
const NO_SQUARE = -1;

// ==== 3. Bitboards ====

// Every square of the set and its eight neighbours.
function zone(wLo: number, wHi: number): number {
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
function bishopsSee(fromLo: number, fromHi: number, occLo: number, occHi: number): number {
  const openLo = ~occLo;
  const openHi = ~occHi;
  let seenLo: number = 0;
  let seenHi: number = 0;
  let neLo: number = fromLo;
  let neHi: number = fromHi;
  let nwLo: number = fromLo;
  let nwHi: number = fromHi;
  let seLo: number = fromLo;
  let seHi: number = fromHi;
  let swLo: number = fromLo;
  let swHi: number = fromHi;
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

function rooksSee(fromLo: number, fromHi: number, occLo: number, occHi: number): number {
  const openLo = ~occLo;
  const openHi = ~occHi;
  let seenLo: number = 0;
  let seenHi: number = 0;
  let nLo: number = fromLo;
  let nHi: number = fromHi;
  let sLo: number = fromLo;
  let sHi: number = fromHi;
  let eLo: number = fromLo;
  let eHi: number = fromHi;
  let wLo: number = fromLo;
  let wHi: number = fromHi;
  while ((nLo | sLo | eLo | wLo | nHi | sHi | eHi | wHi) !== 0) {
    nHi = (nHi << 8) | (nLo >>> 24);
    nLo = nLo << 8;
    sLo = (sLo >>> 8) | (sHi << 24);
    sHi = sHi >>> 8;
    eLo = (eLo << 1) & -0x01010102;
    eHi = (eHi << 1) & -0x01010102;
    wLo = (wLo >>> 1) & 0x7f7f7f7f;
    wHi = (wHi >>> 1) & 0x7f7f7f7f;
    seenLo |= nLo | sLo | eLo | wLo;
    seenHi |= nHi | sHi | eHi | wHi;
    nLo &= openLo;
    nHi &= openHi;
    sLo &= openLo;
    sHi &= openHi;
    eLo &= openLo;
    eHi &= openHi;
    wLo &= openLo;
    wHi &= openHi;
  }
  high = seenHi;
  return seenLo;
}

function bishopFrom(sq: number, occLo: number, occHi: number): number {
  const t80 = bishopsSee((1 << sq) & ((sq >> 5) - 1), (1 << sq) & -(sq >> 5), occLo, occHi), t81 = high;
  high = t81;
  return t80;
}

function rookFrom(sq: number, occLo: number, occHi: number): number {
  const t82 = rooksSee((1 << sq) & ((sq >> 5) - 1), (1 << sq) & -(sq >> 5), occLo, occHi), t83 = high;
  high = t83;
  return t82;
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
function slidersOn(sq: number, occLo: number, occHi: number, bishopsLo: number, bishopsHi: number, rooksLo: number, rooksHi: number): number {
  let seenLo: number = 0;
  let seenHi: number = 0;
  if ((bishopsLo | bishopsHi) !== 0) {
    const t84 = bishopFrom(sq, occLo, occHi), t85 = high;
    seenLo = t84 & bishopsLo;
    seenHi = t85 & bishopsHi;
  }
  if ((rooksLo | rooksHi) !== 0) {
    const t86 = rookFrom(sq, occLo, occHi), t87 = high;
    seenLo |= t86 & rooksLo;
    seenHi |= t87 & rooksHi;
  }
  high = seenHi;
  return seenLo;
}

function snipersOn(sq: number, bishopsLo: number, bishopsHi: number, rooksLo: number, rooksHi: number): number {
  const t88 = slidersOn(sq, 0, 0, bishopsLo, bishopsHi, rooksLo, rooksHi), t89 = high;
  high = t89;
  return t88;
}

// The squares strictly between a and b on one line, and the whole line through them.
function squaresBetween(a: number, b: number): number {
  const slantLo = bishopFrom(a, (1 << b) & ((b >> 5) - 1), (1 << b) & -(b >> 5)), slantHi = high;
  if (((slantLo & (1 << b) & ((b >> 5) - 1)) | (slantHi & (1 << b) & -(b >> 5))) !== 0) {
    const t92 = bishopFrom(b, (1 << a) & ((a >> 5) - 1), (1 << a) & -(a >> 5)), t93 = high;
    high = slantHi & t93;
    return slantLo & t92;
  }
  const t94 = rookFrom(a, (1 << b) & ((b >> 5) - 1), (1 << b) & -(b >> 5)), t95 = high;
  const t96 = rookFrom(b, (1 << a) & ((a >> 5) - 1), (1 << a) & -(a >> 5)), t97 = high;
  high = t95 & t97;
  return t94 & t96;
}

function lineThrough(a: number, b: number): number {
  let t106: number, t107: number;
  const slantLo = bishopFrom(a, 0, 0), slantHi = high;
  if (((slantLo & (1 << b) & ((b >> 5) - 1)) | (slantHi & (1 << b) & -(b >> 5))) !== 0) {
    const t100 = bishopFrom(b, 0, 0), t101 = high;
    t106 = slantLo & t100;
    t107 = slantHi & t101;
  } else {
    const t102 = rookFrom(a, 0, 0), t103 = high;
    const t104 = rookFrom(b, 0, 0), t105 = high;
    t106 = t102 & t104;
    t107 = t103 & t105;
  }
  high = t107 | ((1 << a) & -(a >> 5)) | ((1 << b) & -(b >> 5));
  return t106 | ((1 << a) & ((a >> 5) - 1)) | ((1 << b) & ((b >> 5) - 1));
}

// ==== 4. Attacks ====

// Every square colour `by` attacks, or defends, with the board occupied as occ.
function attacksOf(bb: Int32Array, by: number, occLo: number, occHi: number): number {
  let t112: number, t113: number;
  if (by === WHITE) {
    const t108: number = (by | PAWN) << 1;
    const t109: number = bb[t108];
    const t4Lo: number = t109 << 8;
    const t4Hi: number = (bb[t108 | 1] << 8) | (t109 >>> 24);
    t112 = ((t4Lo << 1) & -0x01010102) | ((t4Lo >>> 1) & 0x7f7f7f7f);
    t113 = ((t4Hi << 1) & -0x01010102) | ((t4Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t110: number = (by | PAWN) << 1;
    const t111: number = bb[t110 | 1];
    const t5Lo: number = (bb[t110] >>> 8) | (t111 << 24);
    const t5Hi: number = t111 >>> 8;
    t112 = ((t5Lo << 1) & -0x01010102) | ((t5Lo >>> 1) & 0x7f7f7f7f);
    t113 = ((t5Hi << 1) & -0x01010102) | ((t5Hi >>> 1) & 0x7f7f7f7f);
  }
  const t114: number = (by | KING) << 1;
  const t115: number = lsb(bb[t114], bb[t114 | 1]) << 1;
  let aLo: number = t112 | kingFrom[t115];
  let aHi: number = t113 | kingFrom[t115 | 1];
  const t116: number = (by | KNIGHT) << 1;
  const nLo = bb[t116];
  const nHi = bb[t116 | 1];
  if ((nLo | nHi) !== 0) {
    const oneLo = ((nLo << 1) & -0x01010102) | ((nLo >>> 1) & 0x7f7f7f7f);
    const oneHi = ((nHi << 1) & -0x01010102) | ((nHi >>> 1) & 0x7f7f7f7f);
    const twoLo = ((nLo << 2) & -0x03030304) | ((nLo >>> 2) & 0x3f3f3f3f);
    const twoHi = ((nHi << 2) & -0x03030304) | ((nHi >>> 2) & 0x3f3f3f3f);
    aLo |= (oneLo << 16) | (oneLo >>> 16) | (oneHi << 16) | (twoLo << 8) | (twoLo >>> 8) | (twoHi << 24);
    aHi |= (oneHi << 16) | (oneLo >>> 16) | (oneHi >>> 16) | (twoHi << 8) | (twoLo >>> 24) | (twoHi >>> 8);
  }
  const t117: number = (by | ROOK) << 1;
  const t118: number = (by | QUEEN) << 1;
  const rLo = bb[t117] | bb[t118];
  const rHi = bb[t117 | 1] | bb[t118 | 1];
  const t119: number = (by | BISHOP) << 1;
  const t120: number = (by | QUEEN) << 1;
  const bLo = bb[t119] | bb[t120];
  const bHi = bb[t119 | 1] | bb[t120 | 1];
  if ((rLo | rHi) !== 0) {
    const t121 = rooksSee(rLo, rHi, occLo, occHi), t122 = high;
    aLo |= t121;
    aHi |= t122;
  }
  if ((bLo | bHi) !== 0) {
    const t123 = bishopsSee(bLo, bHi, occLo, occHi), t124 = high;
    aLo |= t123;
    aHi |= t124;
  }
  high = aHi;
  return aLo;
}

// ==== 5. The static tests: the sides that can never be mated ====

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
  side: number;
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
  const t129: boolean = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
  const t130: boolean = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
  high = (t129 ? 0x55aa55aa : 0) | (t130 ? -0x55aa55ab : 0);
  return (t129 ? 0x55aa55aa : 0) | (t130 ? -0x55aa55ab : 0);
}

function takeCensus(b: Int32Array, side: number, c: Census): void {
  c.side = side;
  c.wpLo = b[18];
  c.wpHi = b[19];
  c.bpLo = b[2];
  c.bpHi = b[3];
  c.wkLo = b[20];
  c.wkHi = b[21];
  c.bkLo = b[4];
  c.bkHi = b[5];
  c.wbLo = b[28];
  c.wbHi = b[29];
  c.bbLo = b[12];
  c.bbHi = b[13];
  const t131 = twinSquares(c.wbLo, c.wbHi), t132 = high;
  c.wTwinLo = t131;
  c.wTwinHi = t132;
  const t133 = twinSquares(c.bbLo, c.bbHi), t134 = high;
  c.bTwinLo = t133;
  c.bTwinHi = t134;
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
function netCatches(hitsLo: number, hitsHi: number, kingLo: number, kingHi: number, bishopsLo: number, bishopsHi: number, coneLo: number, coneHi: number, materLo: number, materHi: number, boxedLo: number, boxedHi: number, twinsLo: number, twinsHi: number): boolean {
  const t135 = zone(materLo, materHi), t136 = high;
  const freeLo = ~(coneLo | boxedLo | t135 | hitsLo);
  const freeHi = ~(coneHi | boxedHi | t136 | hitsHi);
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
    const t6Lo: number = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
    const t6Hi: number = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
    const t7Lo: number = (s.bConeLo >>> 8) | (s.bConeHi << 24);
    const t7Hi: number = s.bConeHi >>> 8;
    const hitsLo = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f) | ((t7Lo << 1) & -0x01010102) | ((t7Lo >>> 1) & 0x7f7f7f7f);
    const hitsHi = ((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f) | ((t7Hi << 1) & -0x01010102) | ((t7Hi >>> 1) & 0x7f7f7f7f);
    if (netCatches(hitsLo, hitsHi, s.wKingLo, s.wKingHi, s.wBishLo, s.wBishHi, s.wConeLo, s.wConeHi, s.bKingLo, s.bKingHi, s.boxedLo, s.boxedHi, c.wTwinLo, c.wTwinHi)) {
      leaks |= ASK_WHITE;
    }
  }
  if ((ask & ASK_BLACK) !== 0) {
    const t8Lo: number = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
    const t8Hi: number = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
    const t9Lo: number = s.wConeLo << 8;
    const t9Hi: number = (s.wConeHi << 8) | (s.wConeLo >>> 24);
    const hitsLo = ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f) | ((t9Lo << 1) & -0x01010102) | ((t9Lo >>> 1) & 0x7f7f7f7f);
    const hitsHi = ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f) | ((t9Hi << 1) & -0x01010102) | ((t9Hi >>> 1) & 0x7f7f7f7f);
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
function diagonalMeets(from: number, blockLo: number, blockHi: number, squaresLo: number, squaresHi: number): boolean {
  const t138 = bishopFrom(from, blockLo, blockHi), t139 = high;
  return ((t138 & squaresLo) | (t139 & squaresHi)) !== 0;
}

function stalemateGuard(takenLo: number, takenHi: number, reachLo: number, reachHi: number, shutLo: number, shutHi: number, enemyKingLo: number, enemyKingHi: number, enemyBishops: boolean, blockLo: number, blockHi: number): number {
  let guardLo: number = 0;
  let guardHi: number = 0;
  while ((takenLo | takenHi) !== 0) {
    const sq = lsb(takenLo, takenHi);
    const pawnLo = (1 << sq) & ((sq >> 5) - 1);
    const pawnHi = (1 << sq) & -(sq >> 5);
    const t140: number = sq << 1;
    const nearLo = kingFrom[t140];
    const nearHi = kingFrom[t140 | 1];
    const fromLo = nearLo & enemyKingLo;
    const fromHi = nearHi & enemyKingHi;
    let kingsLo: number = reachLo & ~(nearLo | pawnLo);
    let kingsHi: number = reachHi & ~(nearHi | pawnHi);
    const closedLo = shutLo | nearLo | pawnLo;
    const closedHi = shutHi | nearHi | pawnHi;
    let held: boolean = true;
    if (takenLo !== 0) takenLo &= takenLo - 1; else takenHi &= takenHi - 1;
    while ((kingsLo | kingsHi) !== 0 && held) {
      const k = lsb(kingsLo, kingsHi);
      if (kingsLo !== 0) kingsLo &= kingsLo - 1; else kingsHi &= kingsHi - 1;
      const t141: number = k << 1;
      if (((kingFrom[t141] & ~closedLo) | (kingFrom[t141 | 1] & ~closedHi)) !== 0) {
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
function checkSeed(c: Census): number {
  let t142: number, t143: number, t145: number, t146: number, t148: number, t149: number, t14Lo: number;
  let t14Hi: number, t15Lo: number, t15Hi: number;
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
    const t10Lo: number = kingLo << 8;
    const t10Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t142 = ((t10Lo << 1) & -0x01010102) | ((t10Lo >>> 1) & 0x7f7f7f7f);
    t143 = ((t10Hi << 1) & -0x01010102) | ((t10Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t11Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t11Hi: number = kingHi >>> 8;
    t142 = ((t11Lo << 1) & -0x01010102) | ((t11Lo >>> 1) & 0x7f7f7f7f);
    t143 = ((t11Hi << 1) & -0x01010102) | ((t11Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t142 & pawnsLo;
  const checkingHi = t143 & pawnsHi;
  if ((checkingLo | checkingHi) === 0) {
    high = kingHi;
    return kingLo;
  }
  const t144: number = lsb(kingLo, kingHi) << 1;
  if (!white) {
    const t12Lo: number = pawnsLo << 8;
    const t12Hi: number = (pawnsHi << 8) | (pawnsLo >>> 24);
    t145 = ((t12Lo << 1) & -0x01010102) | ((t12Lo >>> 1) & 0x7f7f7f7f);
    t146 = ((t12Hi << 1) & -0x01010102) | ((t12Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t13Lo: number = (pawnsLo >>> 8) | (pawnsHi << 24);
    const t13Hi: number = pawnsHi >>> 8;
    t145 = ((t13Lo << 1) & -0x01010102) | ((t13Lo >>> 1) & 0x7f7f7f7f);
    t146 = ((t13Hi << 1) & -0x01010102) | ((t13Hi >>> 1) & 0x7f7f7f7f);
  }
  const t147: number = lsb(enemyLo, enemyHi) << 1;
  const stepsLo = kingFrom[t144] & ~ownLo & ~t145 & ~kingFrom[t147];
  const stepsHi = kingFrom[t144 | 1] & ~ownHi & ~t146 & ~kingFrom[t147 | 1];
  if ((stepsLo | stepsHi) === 0 || ((!white ? (t14Lo = checkingLo << 8, t14Hi = (checkingHi << 8) | (checkingLo >>> 24), t148 = ((t14Lo << 1) & -0x01010102) | ((t14Lo >>> 1) & 0x7f7f7f7f), t149 = ((t14Hi << 1) & -0x01010102) | ((t14Hi >>> 1) & 0x7f7f7f7f)) : (t15Lo = (checkingLo >>> 8) | (checkingHi << 24), t15Hi = checkingHi >>> 8, t148 = ((t15Lo << 1) & -0x01010102) | ((t15Lo >>> 1) & 0x7f7f7f7f), t149 = ((t15Hi << 1) & -0x01010102) | ((t15Hi >>> 1) & 0x7f7f7f7f))), ((t148 & ownLo) | (t149 & ownHi)) !== 0)) {
    high = kingHi;
    return kingLo;
  }
  high = stepsHi;
  return stepsLo;
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
function lockLevel(c: Census, frozenLo: number, frozenHi: number, out: Reach): boolean {
  let t157: number, t158: number, t161: number, t162: number, t165: number, t166: number, t169: number;
  let t170: number;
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
  const t150 = fillNorth(wpLo, wpHi, ~((bpLo & ~wkLo) | frozenLo), ~((bpHi & ~wkHi) | frozenHi)), t151 = high;
  const t16Lo: number = t150;
  const t16Hi: number = t151;
  const t152 = fillSouth(bpLo, bpHi, ~((wpLo & ~bkLo) | frozenLo), ~((wpHi & ~bkHi) | frozenHi)), t153 = high;
  const t17Lo: number = t152;
  const t17Hi: number = t153;
  const t154: number = ((t16Lo << 1) & -0x01010102) | ((t16Lo >>> 1) & 0x7f7f7f7f);
  if (((t17Lo & 0x000000ff) | ((t154 << 8) & t17Lo) | (t16Hi & -0x01000000) | ((((((t16Hi << 1) & -0x01010102) | ((t16Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t154 >>> 24)) & t17Hi)) !== 0) {
    return false;
  }
  if (whiteFrozen) {
    const t155 = zone(wkLo, wkHi), t156 = high;
    t157 = t155;
    t158 = t156;
  } else {
    t157 = 0;
    t158 = 0;
  }
  const nearWhiteLo = t157;
  const nearWhiteHi = t158;
  if (blackFrozen) {
    const t159 = zone(bkLo, bkHi), t160 = high;
    t161 = t159;
    t162 = t160;
  } else {
    t161 = 0;
    t162 = 0;
  }
  const nearBlackLo = t161;
  const nearBlackHi = t162;
  if ((frozenLo | frozenHi) === 0 && c.side === WHITE) {
    const t163 = checkSeed(c), t164 = high;
    t165 = t163;
    t166 = t164;
  } else {
    t165 = wkLo;
    t166 = wkHi;
  }
  const wSeedLo = t165;
  const wSeedHi = t166;
  if ((frozenLo | frozenHi) === 0 && c.side === BLACK) {
    const t167 = checkSeed(c), t168 = high;
    t169 = t167;
    t170 = t168;
  } else {
    t169 = bkLo;
    t170 = bkHi;
  }
  const bSeedLo = t169;
  const bSeedHi = t170;
  let wFixedLo: number = wpLo;
  let wFixedHi: number = wpHi;
  let bFixedLo: number = bpLo;
  let bFixedHi: number = bpHi;
  let wKingLo: number = wSeedLo;
  let wKingHi: number = wSeedHi;
  let bKingLo: number = bSeedLo;
  let bKingHi: number = bSeedHi;
  let wTakeLo: number = wSeedLo;
  let wTakeHi: number = wSeedHi;
  let bTakeLo: number = bSeedLo;
  let bTakeHi: number = bSeedHi;
  let wWallLo: number = -1;
  let wWallHi: number = -1;
  let bWallLo: number = -1;
  let bWallHi: number = -1;
  let wGuardLo: number = -1;
  let wGuardHi: number = -1;
  let bGuardLo: number = -1;
  let bGuardHi: number = -1;
  let changed: boolean = true;
  while (changed) {
    const wWallBeforeLo = wWallLo;
    const wWallBeforeHi = wWallHi;
    const bWallBeforeLo = bWallLo;
    const bWallBeforeHi = bWallHi;
    wWallLo = (wpLo & ~(bTakeLo & ~wGuardLo)) | frozenLo;
    wWallHi = (wpHi & ~(bTakeHi & ~wGuardHi)) | frozenHi;
    bWallLo = (bpLo & ~(wTakeLo & ~bGuardLo)) | frozenLo;
    bWallHi = (bpHi & ~(wTakeHi & ~bGuardHi)) | frozenHi;
    const t171: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t171 << 24));
    const wfHi = wFixedHi & wWallHi & (t171 >>> 8);
    const t172: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t172 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t172 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    const t18Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t18Hi: number = bfHi >>> 8;
    const bHitsLo = ((t18Lo << 1) & -0x01010102) | ((t18Lo >>> 1) & 0x7f7f7f7f);
    const bHitsHi = ((t18Hi << 1) & -0x01010102) | ((t18Hi >>> 1) & 0x7f7f7f7f);
    const t19Lo: number = wfLo << 8;
    const t19Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const wHitsLo = ((t19Lo << 1) & -0x01010102) | ((t19Lo >>> 1) & 0x7f7f7f7f);
    const wHitsHi = ((t19Hi << 1) & -0x01010102) | ((t19Hi >>> 1) & 0x7f7f7f7f);
    let wLo: number = wKingLo;
    let wHi: number = wKingHi;
    let bLo: number = bKingLo;
    let bHi: number = bKingHi;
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
    if ((whiteFrozen && (wLo !== wkLo || wHi !== wkHi)) || (blackFrozen && (bLo !== bkLo || bHi !== bkHi))) {
      return false;   // the frozen king can move
    }
    const t20Lo: number = bTakeLo | bLo;
    const t20Hi: number = bTakeHi | bHi;
    const t173 = fillSouth(t20Lo & ~bWallLo, t20Hi & ~bWallHi, ~bWallLo, ~bWallHi), t174 = high;
    const btLo = t20Lo | (t173 >>> 8) | (t174 << 24);
    const btHi = t20Hi | (t174 >>> 8);
    const t21Lo: number = wTakeLo | wLo;
    const t21Hi: number = wTakeHi | wHi;
    const t175 = fillNorth(t21Lo & ~wWallLo, t21Hi & ~wWallHi, ~wWallLo, ~wWallHi), t176 = high;
    const wtLo = t21Lo | (t175 << 8);
    const wtHi = t21Hi | (t176 << 8) | (t175 >>> 24);
    const blockLo = wfLo | bfLo;
    const blockHi = wfHi | bfHi;
    const wTakenLo = wpLo & btLo & wfLo;
    const wTakenHi = wpHi & btHi & wfHi;
    const bTakenLo = bpLo & wtLo & bfLo;
    const bTakenHi = bpHi & wtHi & bfHi;
    let wgLo: number = 0;
    let wgHi: number = 0;
    let bgLo: number = 0;
    let bgHi: number = 0;
    if ((c.wbLo | c.wbHi) === 0 && (wTakenLo | wTakenHi) !== 0 && wpLo === wfLo && wpHi === wfHi) {
      const t177 = stalemateGuard(wTakenLo, wTakenHi, wLo, wHi, wfLo | bHitsLo, wfHi | bHitsHi, bLo, bHi, (c.bbLo | c.bbHi) !== 0, blockLo, blockHi), t178 = high;
      wgLo = t177;
      wgHi = t178;
    }
    if ((c.bbLo | c.bbHi) === 0 && (bTakenLo | bTakenHi) !== 0 && bpLo === bfLo && bpHi === bfHi) {
      const t179 = stalemateGuard(bTakenLo, bTakenHi, bLo, bHi, bfLo | wHitsLo, bfHi | wHitsHi, wLo, wHi, (c.wbLo | c.wbHi) !== 0, blockLo, blockHi), t180 = high;
      bgLo = t179;
      bgHi = t180;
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
    const t22Lo: number = (bFixedLo >>> 8) | (bFixedHi << 24);
    const t22Hi: number = bFixedHi >>> 8;
    const wOpenLo = ~(wFixedLo | ((t22Lo << 1) & -0x01010102) | ((t22Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | (bpLo & bGuardLo));
    const wOpenHi = ~(wFixedHi | ((t22Hi << 1) & -0x01010102) | ((t22Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | (bpHi & bGuardHi));
    const t23Lo: number = wFixedLo << 8;
    const t23Hi: number = (wFixedHi << 8) | (wFixedLo >>> 24);
    const bOpenLo = ~(bFixedLo | ((t23Lo << 1) & -0x01010102) | ((t23Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | (wpLo & wGuardLo));
    const bOpenHi = ~(bFixedHi | ((t23Hi << 1) & -0x01010102) | ((t23Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | (wpHi & wGuardHi));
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
    let wSeenLo: number = 0;
    let wSeenHi: number = 0;
    let bSeenLo: number = 0;
    let bSeenHi: number = 0;
    while (((wKingLo ^ wSeenLo) | (bKingLo ^ bSeenLo) | (wKingHi ^ wSeenHi) | (bKingHi ^ bSeenHi)) !== 0) {
      let vLo: number = wKingLo | (wKingLo << 8) | (wKingLo >>> 8) | (wKingHi << 24);
      let vHi: number = wKingHi | (wKingHi << 8) | (wKingLo >>> 24) | (wKingHi >>> 8);
      let uLo: number = bKingLo | (bKingLo << 8) | (bKingLo >>> 8) | (bKingHi << 24);
      let uHi: number = bKingHi | (bKingHi << 8) | (bKingLo >>> 24) | (bKingHi >>> 8);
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
  let wBishLo: number = c.wbLo;
  let wBishHi: number = c.wbHi;
  let bBishLo: number = c.bbLo;
  let bBishHi: number = c.bbHi;
  const t185: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t185 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t185 >>> 24)) & bConeHi)) !== 0) {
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
    const t24Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
    const t24Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t25Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t25Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t24Lo << 1) & -0x01010102) | ((t24Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t25Lo << 1) & -0x01010102) | ((t25Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t24Hi << 1) & -0x01010102) | ((t24Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t25Hi << 1) & -0x01010102) | ((t25Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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
  wpLo: number;
  wpHi: number;
  bpLo: number;
  bpHi: number;
  wallLo: number;
  wallHi: number;
  wKingLo: number;
  wKingHi: number;
  bKingLo: number;
  bKingHi: number;
  wTakeLo: number;
  wTakeHi: number;
  bTakeLo: number;
  bTakeHi: number;
  wBishLo: number;
  wBishHi: number;
  bBishLo: number;
  bBishHi: number;
  wConeLo: number;
  wConeHi: number;
  bConeLo: number;
  bConeHi: number;
  wFixedLo: number;
  wFixedHi: number;
  bFixedLo: number;
  bFixedHi: number;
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
function familyLevel(c: Census, g: Family, frozenLo: number, frozenHi: number): boolean {
  let t188: number, t189: number, t192: number, t193: number;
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
    const t186 = zone(wkLo, wkHi), t187 = high;
    t188 = t186;
    t189 = t187;
  } else {
    t188 = 0;
    t189 = 0;
  }
  const nearWhiteLo = t188;
  const nearWhiteHi = t189;
  if (blackFrozen) {
    const t190 = zone(bkLo, bkHi), t191 = high;
    t192 = t190;
    t193 = t191;
  } else {
    t192 = 0;
    t193 = 0;
  }
  const nearBlackLo = t192;
  const nearBlackHi = t193;
  const t194 = fillNorth(wpLo, wpHi, ~((bpLo & ~g.wTakeLo) | wallLo), ~((bpHi & ~g.wTakeHi) | wallHi)), t195 = high;
  const t26Lo: number = t194;
  const t26Hi: number = t195;
  const t196 = fillSouth(bpLo, bpHi, ~((wpLo & ~g.bTakeLo) | wallLo), ~((wpHi & ~g.bTakeHi) | wallHi)), t197 = high;
  const t27Lo: number = t196;
  const t27Hi: number = t197;
  const t198: number = ((t26Lo << 1) & -0x01010102) | ((t26Lo >>> 1) & 0x7f7f7f7f);
  if (((t27Lo & 0x000000ff) | ((t198 << 8) & t27Lo) | (t26Hi & -0x01000000) | ((((((t26Hi << 1) & -0x01010102) | ((t26Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t198 >>> 24)) & t27Hi)) !== 0) {
    return false;
  }
  let wFixedLo: number = wpLo;
  let wFixedHi: number = wpHi;
  let bFixedLo: number = bpLo;
  let bFixedHi: number = bpHi;
  let wKingLo: number = g.wKingLo;
  let wKingHi: number = g.wKingHi;
  let bKingLo: number = g.bKingLo;
  let bKingHi: number = g.bKingHi;
  let wTakeLo: number = g.wTakeLo;
  let wTakeHi: number = g.wTakeHi;
  let bTakeLo: number = g.bTakeLo;
  let bTakeHi: number = g.bTakeHi;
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
    wWallLo = (wpLo & ~bTakeLo) | wallLo;
    wWallHi = (wpHi & ~bTakeHi) | wallHi;
    bWallLo = (bpLo & ~wTakeLo) | wallLo;
    bWallHi = (bpHi & ~wTakeHi) | wallHi;
    const t199: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t199 << 24));
    const wfHi = wFixedHi & wWallHi & (t199 >>> 8);
    const t200: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t200 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t200 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    let wLo: number = wKingLo;
    let wHi: number = wKingHi;
    let bLo: number = bKingLo;
    let bHi: number = bKingHi;
    const t28Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t28Hi: number = bfHi >>> 8;
    const wOpenLo = ~(wfLo | ((t28Lo << 1) & -0x01010102) | ((t28Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo);
    const wOpenHi = ~(wfHi | ((t28Hi << 1) & -0x01010102) | ((t28Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi);
    const t29Lo: number = wfLo << 8;
    const t29Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bOpenLo = ~(bfLo | ((t29Lo << 1) & -0x01010102) | ((t29Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo);
    const bOpenHi = ~(bfHi | ((t29Hi << 1) & -0x01010102) | ((t29Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi);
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
    if ((whiteFrozen && (wLo !== wkLo || wHi !== wkHi)) || (blackFrozen && (bLo !== bkLo || bHi !== bkHi))) {
      return false;
    }
    const t30Lo: number = bTakeLo | bLo;
    const t30Hi: number = bTakeHi | bHi;
    const t201 = fillSouth(t30Lo & ~bWallLo, t30Hi & ~bWallHi, ~bWallLo, ~bWallHi), t202 = high;
    const btLo = t30Lo | (t201 >>> 8) | (t202 << 24);
    const btHi = t30Hi | (t202 >>> 8);
    const t31Lo: number = wTakeLo | wLo;
    const t31Hi: number = wTakeHi | wHi;
    const t203 = fillNorth(t31Lo & ~wWallLo, t31Hi & ~wWallHi, ~wWallLo, ~wWallHi), t204 = high;
    const wtLo = t31Lo | (t203 << 8);
    const wtHi = t31Hi | (t204 << 8) | (t203 >>> 24);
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
  let wBishLo: number = g.wBishLo;
  let wBishHi: number = g.wBishHi;
  let bBishLo: number = g.bBishLo;
  let bBishHi: number = g.bBishHi;
  const t209: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t209 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t209 >>> 24)) & bConeHi)) !== 0) {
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
    const t32Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
    const t32Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t33Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t33Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t32Lo << 1) & -0x01010102) | ((t32Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t33Lo << 1) & -0x01010102) | ((t33Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t32Hi << 1) & -0x01010102) | ((t32Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t33Hi << 1) & -0x01010102) | ((t33Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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
function familyProves(c: Census, g: Family, frozenLo: number, frozenHi: number, heldLo: number, heldHi: number, ask: number): number {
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
function familiesProve(c: Census, first: Family, gapsLo: number, gapsHi: number, k: number, frozenLo: number, frozenHi: number, ask: number): number {
  let t216: number, t217: number;
  for (let i = 0; i < k; i++) {
    const t210: number = i << 1;
    const t211: number = lsb(gapsLo, gapsHi);
    FAMILIES_PROVE_GAP[t210] = (1 << t211) & ((t211 >> 5) - 1);
    FAMILIES_PROVE_GAP[t210 | 1] = (1 << t211) & -(t211 >> 5);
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
    let heldLo: number = 0;
    let heldHi: number = 0;
    let rest: number = f;
    for (let i = 0; i < k; i++) {
      const state = rest % 3;
      if (state === 1) {
        const t212: number = i << 1;
        const t213: number = FAMILIES_PROVE_GAP[t212 | 1];
        t216 = (FAMILIES_PROVE_GAP[t212] >>> 8) | (t213 << 24);
        t217 = t213 >>> 8;
      } else {
        const t214: number = i << 1;
        const t215: number = FAMILIES_PROVE_GAP[t214];
        t216 = t215 << 8;
        t217 = (FAMILIES_PROVE_GAP[t214 | 1] << 8) | (t215 >>> 24);
      }
      const pawnLo = t216;
      const pawnHi = t217;
      rest = Math.trunc(rest / 3);
      if (state === 0) {
        const t218: number = i << 1;
        FAMILIES_PROVE_G.wallLo |= FAMILIES_PROVE_GAP[t218];
        FAMILIES_PROVE_G.wallHi |= FAMILIES_PROVE_GAP[t218 | 1];
        const t219: number = i << 1;
        const t220: number = FAMILIES_PROVE_GAP[t219 | 1];
        const t221: number = i << 1;
        const t222: number = FAMILIES_PROVE_GAP[t221];
        heldLo |= (FAMILIES_PROVE_GAP[t219] >>> 8) | (t220 << 24) | (t222 << 8);
        heldHi |= (t220 >>> 8) | (FAMILIES_PROVE_GAP[t221 | 1] << 8) | (t222 >>> 24);
        continue;
      }
      if (state === 1) {
        const t223: number = i << 1;
        FAMILIES_PROVE_G.wpLo = (FAMILIES_PROVE_G.wpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t223];
        FAMILIES_PROVE_G.wpHi = (FAMILIES_PROVE_G.wpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t223 | 1];
      } else {
        const t224: number = i << 1;
        FAMILIES_PROVE_G.bpLo = (FAMILIES_PROVE_G.bpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t224];
        FAMILIES_PROVE_G.bpHi = (FAMILIES_PROVE_G.bpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t224 | 1];
      }
      const from = 6 * (f - state * POWER_OF_3[i]);
      const t225: number = from << 1;
      const t226: number = i << 1;
      FAMILIES_PROVE_G.wKingLo |= FAMILIES_PROVE_SETS[t225] & ~FAMILIES_PROVE_GAP[t226];
      FAMILIES_PROVE_G.wKingHi |= FAMILIES_PROVE_SETS[t225 | 1] & ~FAMILIES_PROVE_GAP[t226 | 1];
      const t227: number = (from + 1) << 1;
      const t228: number = i << 1;
      FAMILIES_PROVE_G.bKingLo |= FAMILIES_PROVE_SETS[t227] & ~FAMILIES_PROVE_GAP[t228];
      FAMILIES_PROVE_G.bKingHi |= FAMILIES_PROVE_SETS[t227 | 1] & ~FAMILIES_PROVE_GAP[t228 | 1];
      const t229: number = (from + 2) << 1;
      FAMILIES_PROVE_G.wTakeLo |= FAMILIES_PROVE_SETS[t229];
      FAMILIES_PROVE_G.wTakeHi |= FAMILIES_PROVE_SETS[t229 | 1];
      const t230: number = (from + 3) << 1;
      FAMILIES_PROVE_G.bTakeLo |= FAMILIES_PROVE_SETS[t230];
      FAMILIES_PROVE_G.bTakeHi |= FAMILIES_PROVE_SETS[t230 | 1];
      const t231: number = (from + 4) << 1;
      const t232: number = i << 1;
      FAMILIES_PROVE_G.wBishLo |= FAMILIES_PROVE_SETS[t231] & ~FAMILIES_PROVE_GAP[t232];
      FAMILIES_PROVE_G.wBishHi |= FAMILIES_PROVE_SETS[t231 | 1] & ~FAMILIES_PROVE_GAP[t232 | 1];
      const t233: number = (from + 5) << 1;
      const t234: number = i << 1;
      FAMILIES_PROVE_G.bBishLo |= FAMILIES_PROVE_SETS[t233] & ~FAMILIES_PROVE_GAP[t234];
      FAMILIES_PROVE_G.bBishHi |= FAMILIES_PROVE_SETS[t233 | 1] & ~FAMILIES_PROVE_GAP[t234 | 1];
    }
    ask = familyProves(c, FAMILIES_PROVE_G, frozenLo, frozenHi, heldLo, heldHi, ask);
    const t235: number = (6 * f) << 1;
    FAMILIES_PROVE_SETS[t235] = FAMILIES_PROVE_G.wKingLo;
    FAMILIES_PROVE_SETS[t235 | 1] = FAMILIES_PROVE_G.wKingHi;
    const t236: number = (6 * f + 1) << 1;
    FAMILIES_PROVE_SETS[t236] = FAMILIES_PROVE_G.bKingLo;
    FAMILIES_PROVE_SETS[t236 | 1] = FAMILIES_PROVE_G.bKingHi;
    const t237: number = (6 * f + 2) << 1;
    FAMILIES_PROVE_SETS[t237] = FAMILIES_PROVE_G.wTakeLo;
    FAMILIES_PROVE_SETS[t237 | 1] = FAMILIES_PROVE_G.wTakeHi;
    const t238: number = (6 * f + 3) << 1;
    FAMILIES_PROVE_SETS[t238] = FAMILIES_PROVE_G.bTakeLo;
    FAMILIES_PROVE_SETS[t238 | 1] = FAMILIES_PROVE_G.bTakeHi;
    const t239: number = (6 * f + 4) << 1;
    FAMILIES_PROVE_SETS[t239] = FAMILIES_PROVE_G.wBishLo;
    FAMILIES_PROVE_SETS[t239 | 1] = FAMILIES_PROVE_G.wBishHi;
    const t240: number = (6 * f + 5) << 1;
    FAMILIES_PROVE_SETS[t240] = FAMILIES_PROVE_G.bBishLo;
    FAMILIES_PROVE_SETS[t240 | 1] = FAMILIES_PROVE_G.bBishHi;
  }
  return ask;
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
const PAIRS_LEVEL_S = new Reach();
const PAIRS_LEVEL_G = new Family();
function pairsLevel(c: Census, gapsLo: number, gapsHi: number, k: number, frozenLo: number, frozenHi: number, ask: number): number {
  let rest: number = ask;
  let proven: number = 0;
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
  wxLo: number;
  wxHi: number;
  bxLo: number;
  bxHi: number;
  wStepsLo: number;
  wStepsHi: number;
  bStepsLo: number;
  bStepsHi: number;
  wkHolds: boolean;
  bkHolds: boolean;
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
function boxedSteps(knightsLo: number, knightsHi: number, rooksLo: number, rooksHi: number, queensLo: number, queensHi: number, ownLo: number, ownHi: number): number {
  const straightLo = rooksLo | queensLo;
  const straightHi = rooksHi | queensHi;
  const t34Lo: number = (queensLo << 8) | (queensLo >>> 8) | (queensHi << 24);
  const t34Hi: number = (queensHi << 8) | (queensLo >>> 24) | (queensHi >>> 8);
  let stepsLo: number = ((straightLo << 1) & -0x01010102) | ((straightLo >>> 1) & 0x7f7f7f7f) | (straightLo << 8) | (straightLo >>> 8) | (straightHi << 24) | ((t34Lo << 1) & -0x01010102) | ((t34Lo >>> 1) & 0x7f7f7f7f);
  let stepsHi: number = ((straightHi << 1) & -0x01010102) | ((straightHi >>> 1) & 0x7f7f7f7f) | (straightHi << 8) | (straightLo >>> 24) | (straightHi >>> 8) | ((t34Hi << 1) & -0x01010102) | ((t34Hi >>> 1) & 0x7f7f7f7f);
  if (((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0) {
    high = 0;
    return 0;
  }
  while ((knightsLo | knightsHi) !== 0) {
    const t241: number = lsb(knightsLo, knightsHi) << 1;
    stepsLo |= knightFrom[t241];
    stepsHi |= knightFrom[t241 | 1];
    if (knightsLo !== 0) knightsLo &= knightsLo - 1; else knightsHi &= knightsHi - 1;
  }
  const t242: boolean = ((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0;
  high = t242 ? 0 : stepsHi;
  return t242 ? 0 : stepsLo;
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
function stillBishops(bLo: number, bHi: number, heldLo: number, heldHi: number, enemyReachLo: number, enemyReachHi: number): number {
  let stillLo: number = bLo & ~enemyReachLo;
  let stillHi: number = bHi & ~enemyReachHi;
  let lastLo: number = 0;
  let lastHi: number = 0;
  while (stillLo !== lastLo || stillHi !== lastHi) {
    let mLo: number = stillLo;
    let mHi: number = stillHi;
    lastLo = stillLo;
    lastHi = stillHi;
    while ((mLo | mHi) !== 0) {
      const t243: number = lsb(mLo, mHi);
      const oneLo = (1 << t243) & ((t243 >> 5) - 1);
      const oneHi = (1 << t243) & -(t243 >> 5);
      if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
      const t35Lo: number = (oneLo << 8) | (oneLo >>> 8) | (oneHi << 24);
      const t35Hi: number = (oneHi << 8) | (oneLo >>> 24) | (oneHi >>> 8);
      if ((((((t35Lo << 1) & -0x01010102) | ((t35Lo >>> 1) & 0x7f7f7f7f)) & ~(heldLo | lastLo)) | ((((t35Hi << 1) & -0x01010102) | ((t35Hi >>> 1) & 0x7f7f7f7f)) & ~(heldHi | lastHi))) !== 0) {
        stillLo &= ~oneLo;
        stillHi &= ~oneHi;
      }
    }
  }
  high = stillHi;
  return stillLo;
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
function boxedLevel(c: Census, x: Boxes, frozenLo: number, frozenHi: number, out: Reach): boolean {
  let t246: number, t247: number, t250: number, t251: number;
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
    const t244 = zone(wkLo, wkHi), t245 = high;
    t246 = t244;
    t247 = t245;
  } else {
    t246 = 0;
    t247 = 0;
  }
  const nearWhiteLo = t246;
  const nearWhiteHi = t247;
  if (blackFrozen) {
    const t248 = zone(bkLo, bkHi), t249 = high;
    t250 = t248;
    t251 = t249;
  } else {
    t250 = 0;
    t251 = 0;
  }
  const nearBlackLo = t250;
  const nearBlackHi = t251;
  let wConeLo: number = wpLo;
  let wConeHi: number = wpHi;
  let bConeLo: number = bpLo;
  let bConeHi: number = bpHi;
  let wFixedLo: number = wpLo;
  let wFixedHi: number = wpHi;
  let bFixedLo: number = bpLo;
  let bFixedHi: number = bpHi;
  let wKingLo: number = wkLo;
  let wKingHi: number = wkHi;
  let bKingLo: number = bkLo;
  let bKingHi: number = bkHi;
  let wBishLo: number = c.wbLo;
  let wBishHi: number = c.wbHi;
  let bBishLo: number = c.bbLo;
  let bBishHi: number = c.bbHi;
  let wTakeLo: number = wkLo;
  let wTakeHi: number = wkHi;
  let bTakeLo: number = bkLo;
  let bTakeHi: number = bkHi;
  let changed: boolean = true;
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
    const t252: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t252 << 24));
    const wfHi = wFixedHi & wWallHi & (t252 >>> 8);
    const t253: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t253 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t253 >>> 24));
    const wcLo = fillNorth(wConeLo, wConeHi, ~bWallLo, ~bWallHi), wcHi = high;
    const bcLo = fillSouth(bConeLo, bConeHi, ~wWallLo, ~wWallHi), bcHi = high;
    const wStillLo = stillBishops(c.wbLo, c.wbHi, wfLo | wBoxedLo, wfHi | wBoxedHi, bKingLo | bBishLo, bKingHi | bBishHi), wStillHi = high;
    const bStillLo = stillBishops(c.bbLo, c.bbHi, bfLo | bBoxedLo, bfHi | bBoxedHi, wKingLo | wBishLo, wKingHi | wBishHi), bStillHi = high;
    let wLo: number = wKingLo;
    let wHi: number = wKingHi;
    let bLo: number = bKingLo;
    let bHi: number = bKingHi;
    let wbLo: number = wBishLo;
    let wbHi: number = wBishHi;
    let bbLo: number = bBishLo;
    let bbHi: number = bBishHi;
    const openLo = ~(wfLo | bfLo);
    const openHi = ~(wfHi | bfHi);
    const t36Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t36Hi: number = bfHi >>> 8;
    const wOpenLo = ~(wfLo | ((t36Lo << 1) & -0x01010102) | ((t36Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | wBoxedLo | wStillLo);
    const wOpenHi = ~(wfHi | ((t36Hi << 1) & -0x01010102) | ((t36Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | wBoxedHi | wStillHi);
    const t37Lo: number = wfLo << 8;
    const t37Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bOpenLo = ~(bfLo | ((t37Lo << 1) & -0x01010102) | ((t37Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | bBoxedLo | bStillLo);
    const bOpenHi = ~(bfHi | ((t37Hi << 1) & -0x01010102) | ((t37Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | bBoxedHi | bStillHi);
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
    // and both sides' bishops
    const openEastLo = openLo & -0x01010102;
    const openEastHi = openHi & -0x01010102;
    const openWestLo = openLo & 0x7f7f7f7f;
    const openWestHi = openHi & 0x7f7f7f7f;
    let wbSeenLo: number = 0;
    let wbSeenHi: number = 0;
    let bbSeenLo: number = 0;
    let bbSeenHi: number = 0;
    while (((wbLo ^ wbSeenLo) | (bbLo ^ bbSeenLo) | (wbHi ^ wbSeenHi) | (bbHi ^ bbSeenHi)) !== 0) {
      let vLo: number = (wbLo << 8) | (wbLo >>> 8) | (wbHi << 24);
      let vHi: number = (wbHi << 8) | (wbLo >>> 24) | (wbHi >>> 8);
      let uLo: number = (bbLo << 8) | (bbLo >>> 8) | (bbHi << 24);
      let uHi: number = (bbHi << 8) | (bbLo >>> 24) | (bbHi >>> 8);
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
    const t38Lo: number = bTakeLo | bLo;
    const t38Hi: number = bTakeHi | bHi;
    const t262 = fillSouth(t38Lo & ~bWallLo, t38Hi & ~bWallHi, ~bWallLo, ~bWallHi), t263 = high;
    const btLo = t38Lo | (t262 >>> 8) | (t263 << 24);
    const btHi = t38Hi | (t263 >>> 8);
    const t39Lo: number = wTakeLo | wLo;
    const t39Hi: number = wTakeHi | wHi;
    const t264 = fillNorth(t39Lo & ~wWallLo, t39Hi & ~wWallHi, ~wWallLo, ~wWallHi), t265 = high;
    const wtLo = t39Lo | (t264 << 8);
    const wtHi = t39Hi | (t265 << 8) | (t264 >>> 24);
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
  const t266: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t266 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t266 >>> 24)) & bConeHi)) !== 0) {
    return false;
  }
  const t267: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);   // a pawn can take one
  const t268: number = ((bConeHi << 1) & -0x01010102) | ((bConeHi >>> 1) & 0x7f7f7f7f);
  if ((((t267 << 8) & bxLo) | ((((((bConeLo << 1) & -0x01010102) | ((bConeLo >>> 1) & 0x7f7f7f7f)) >>> 8) | (t268 << 24)) & wxLo) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t267 >>> 24)) & bxHi) | ((t268 >>> 8) & wxHi)) !== 0) {
    return false;
  }
  if ((whiteFrozen && (wKingLo !== wkLo || wKingHi !== wkHi)) || (blackFrozen && (bKingLo !== bkLo || bKingHi !== bkHi))) {
    return false;
  }
  const t40Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
  const t40Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
  const t41Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
  const t41Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
  if ((((((t40Lo << 1) & -0x01010102) | ((t40Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t41Lo << 1) & -0x01010102) | ((t41Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t40Hi << 1) & -0x01010102) | ((t40Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t41Hi << 1) & -0x01010102) | ((t41Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
    return false;
  }
  // does every step square stay held?
  const t269 = stillBishops(c.wbLo, c.wbHi, wFixedLo | wLastLo, wFixedHi | wLastHi, bKingLo | bBishLo, bKingHi | bBishHi), t270 = high;
  const t271: boolean = whiteFrozen && x.wkHolds;
  const wHeldLo = wFixedLo | wLastLo | t269 | (t271 ? wkLo : 0);
  const wHeldHi = wFixedHi | wLastHi | t270 | (t271 ? wkHi : 0);
  const t272 = stillBishops(c.bbLo, c.bbHi, bFixedLo | bLastLo, bFixedHi | bLastHi, wKingLo | wBishLo, wKingHi | wBishHi), t273 = high;
  const t274: boolean = blackFrozen && x.bkHolds;
  const bHeldLo = bFixedLo | bLastLo | t272 | (t274 ? bkLo : 0);
  const bHeldHi = bFixedHi | bLastHi | t273 | (t274 ? bkHi : 0);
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
function rookOrQueenFree(b: Int32Array): boolean {
  const wLo = b[26] | b[22];
  const wHi = b[27] | b[23];
  const vLo = b[10] | b[6];
  const vHi = b[11] | b[7];
  return (((((wLo << 1) & -0x01010102) | ((wLo >>> 1) & 0x7f7f7f7f)) & ~b[16]) | ((((vLo << 1) & -0x01010102) | ((vLo >>> 1) & 0x7f7f7f7f)) & ~b[0]) | ((((wHi << 1) & -0x01010102) | ((wHi >>> 1) & 0x7f7f7f7f)) & ~b[17]) | ((((vHi << 1) & -0x01010102) | ((vHi >>> 1) & 0x7f7f7f7f)) & ~b[1])) !== 0;
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
const BOXED_TEST_X = new Boxes();
const BOXED_TEST_C = new Census();
const BOXED_TEST_S = new Reach();
function boxedTest(b: Int32Array, side: number, castling: number, ask: number): number {
  let t275: number, t276: number, t282: number, t283: number, t284: number, t285: number, t286: number;
  const wkLo = b[20];
  const wkHi = b[21];
  const bkLo = b[4];
  const bkHi = b[5];
  const noneLo = 0;
  const noneHi = 0;
  BOXED_TEST_X.wxLo = b[24] | b[26] | b[22];
  BOXED_TEST_X.wxHi = b[25] | b[27] | b[23];
  BOXED_TEST_X.bxLo = b[8] | b[10] | b[6];
  BOXED_TEST_X.bxHi = b[9] | b[11] | b[7];
  // A frozen king may hold a step only without a castling right left, and not where a castling leaves
  // it beside its rook (the tests are not asked after a castling).
  BOXED_TEST_X.wkHolds = (castling & 3) === 0 && (t275 = wkLo & 4, ((b[26] & (((wkLo & 0x00000040) >>> 1) | (t275 << 1))) | (b[27] & (t275 >>> 31))) === 0);
  BOXED_TEST_X.bkHolds = (castling & 12) === 0 && (t276 = bkHi & 0x40000000, ((b[10] & (t276 << 31)) | (b[11] & ((t276 >>> 1) | ((bkHi & 0x04000000) << 1)))) === 0);
  const t277 = boxedSteps(b[24], b[25], b[26], b[27], b[22], b[23], b[16] & ~(BOXED_TEST_X.wkHolds ? noneLo : wkLo), b[17] & ~(BOXED_TEST_X.wkHolds ? noneHi : wkHi)), t278 = high;
  BOXED_TEST_X.wStepsLo = t277;
  BOXED_TEST_X.wStepsHi = t278;
  if ((BOXED_TEST_X.wxLo | BOXED_TEST_X.wxHi) !== 0 && (BOXED_TEST_X.wStepsLo | BOXED_TEST_X.wStepsHi) === 0) {
    return 0;
  }
  const t279 = boxedSteps(b[8], b[9], b[10], b[11], b[6], b[7], b[0] & ~(BOXED_TEST_X.bkHolds ? noneLo : bkLo), b[1] & ~(BOXED_TEST_X.bkHolds ? noneHi : bkHi)), t280 = high;
  BOXED_TEST_X.bStepsLo = t279;
  BOXED_TEST_X.bStepsHi = t280;
  if ((BOXED_TEST_X.bxLo | BOXED_TEST_X.bxHi) !== 0 && (BOXED_TEST_X.bStepsLo | BOXED_TEST_X.bStepsHi) === 0) {
    return 0;
  }
  takeCensus(b, side, BOXED_TEST_C);
  const t42Lo: number = (BOXED_TEST_C.wpLo << 8) | (BOXED_TEST_C.bpLo >>> 8) | (BOXED_TEST_C.bpHi << 24);
  const t42Hi: number = (BOXED_TEST_C.wpHi << 8) | (BOXED_TEST_C.wpLo >>> 24) | (BOXED_TEST_C.bpHi >>> 8);
  const heldLo = BOXED_TEST_C.wpLo | BOXED_TEST_C.bpLo | ((t42Lo << 1) & -0x01010102) | ((t42Lo >>> 1) & 0x7f7f7f7f);
  const heldHi = BOXED_TEST_C.wpHi | BOXED_TEST_C.bpHi | ((t42Hi << 1) & -0x01010102) | ((t42Hi >>> 1) & 0x7f7f7f7f);
  let open: number = ask;
  for (let i = 0; i < 3; i++) {
    if (open === 0) {
      break;
    }
    if (i === 0) {
      t282 = 0;
      t283 = 0;
    } else {
      const t281: boolean = i === 1;
      t282 = t281 ? wkLo : bkLo;
      t283 = t281 ? wkHi : bkHi;
    }
    const frozenLo = t282;
    const frozenHi = t283;
    if (i === 1) {
      t284 = BOXED_TEST_X.wxLo | BOXED_TEST_C.wbLo;
      t285 = BOXED_TEST_X.wxHi | BOXED_TEST_C.wbHi;
    } else {
      t284 = BOXED_TEST_X.bxLo | BOXED_TEST_C.bbLo;
      t285 = BOXED_TEST_X.bxHi | BOXED_TEST_C.bbHi;
    }
    const ownLo = t284;
    const ownHi = t285;
    if ((frozenLo | frozenHi) !== 0 && (t286 = lsb(frozenLo, frozenHi) << 1, ((kingFrom[t286] & ~(heldLo | ownLo)) | (kingFrom[t286 | 1] & ~(heldHi | ownHi))) !== 0)) {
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
function materStuck(b: Int32Array, flagged: number): boolean {
  let t291: number, t292: number, t293: number, t294: number, t295: number, t296: number, t297: number;
  let t298: number, t301: number, t302: number, t306: number, t307: number, t312: number, t313: number;
  let t314: number, t315: number;
  const mater = flagged ^ WHITE;
  const white = flagged === WHITE;
  const t287: number = (flagged | PAWN) << 1;
  const pawnsLo = b[t287];
  const pawnsHi = b[t287 | 1];
  const t288: number = (flagged | KING) << 1;
  const kingLo = b[t288];
  const kingHi = b[t288 | 1];
  const t289: number = (mater | PAWN) << 1;
  const enemyPawnsLo = b[t289];
  const enemyPawnsHi = b[t289 | 1];
  const t290: number = (mater | KING) << 1;
  const enemyKingLo = b[t290];
  const enemyKingHi = b[t290 | 1];
  const occLo = pawnsLo | kingLo | enemyPawnsLo | enemyKingLo;
  const occHi = pawnsHi | kingHi | enemyPawnsHi | enemyKingHi;
  if (white) {
    t291 = pawnsLo << 8;
    t292 = (pawnsHi << 8) | (pawnsLo >>> 24);
  } else {
    t291 = (pawnsLo >>> 8) | (pawnsHi << 24);
    t292 = pawnsHi >>> 8;
  }
  const upLo = t291;
  const upHi = t292;
  if (!white) {
    t293 = enemyPawnsLo << 8;
    t294 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
  } else {
    t293 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    t294 = enemyPawnsHi >>> 8;
  }
  const enemyUpLo = t293;
  const enemyUpHi = t294;
  if (((enemyUpLo & ~occLo) | (enemyUpHi & ~occHi)) !== 0 && ((upLo & ~occLo) | (upHi & ~occHi)) !== 0) {
    return false;
  }
  if (white) {
    const t43Lo: number = pawnsLo << 8;
    const t43Hi: number = (pawnsHi << 8) | (pawnsLo >>> 24);
    t295 = ((t43Lo << 1) & -0x01010102) | ((t43Lo >>> 1) & 0x7f7f7f7f);
    t296 = ((t43Hi << 1) & -0x01010102) | ((t43Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t44Lo: number = (pawnsLo >>> 8) | (pawnsHi << 24);
    const t44Hi: number = pawnsHi >>> 8;
    t295 = ((t44Lo << 1) & -0x01010102) | ((t44Lo >>> 1) & 0x7f7f7f7f);
    t296 = ((t44Hi << 1) & -0x01010102) | ((t44Hi >>> 1) & 0x7f7f7f7f);
  }
  const hitsLo = t295;
  const hitsHi = t296;
  if (!white) {
    const t45Lo: number = enemyPawnsLo << 8;
    const t45Hi: number = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    t297 = ((t45Lo << 1) & -0x01010102) | ((t45Lo >>> 1) & 0x7f7f7f7f);
    t298 = ((t45Hi << 1) & -0x01010102) | ((t45Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t46Lo: number = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    const t46Hi: number = enemyPawnsHi >>> 8;
    t297 = ((t46Lo << 1) & -0x01010102) | ((t46Lo >>> 1) & 0x7f7f7f7f);
    t298 = ((t46Hi << 1) & -0x01010102) | ((t46Hi >>> 1) & 0x7f7f7f7f);
  }
  const enemyHitsLo = t297;
  const enemyHitsHi = t298;
  if (((hitsLo & (enemyPawnsLo | enemyKingLo)) | (hitsHi & (enemyPawnsHi | enemyKingHi))) !== 0) {
    return false;   // a capture is left
  }
  const oneLo = upLo & ~occLo;
  const oneHi = upHi & ~occHi;
  if (white) {
    const t299: number = oneLo & 0x00ff0000;
    t301 = t299 << 8;
    t302 = t299 >>> 24;
  } else {
    const t300: number = oneHi & 0x0000ff00;
    t301 = t300 << 24;
    t302 = t300 >>> 8;
  }
  const twoLo = t301 & ~occLo;
  const twoHi = t302 & ~occHi;
  const pushesLo = oneLo | twoLo;
  const pushesHi = oneHi | twoHi;
  const t303: number = lsb(enemyKingLo, enemyKingHi) << 1;
  const nearLo = kingFrom[t303];
  const nearHi = kingFrom[t303 | 1];
  const t304: number = lsb(kingLo, kingHi) << 1;
  const stepsLo = kingFrom[t304] & ~pawnsLo & ~enemyHitsLo & ~nearLo;
  const stepsHi = kingFrom[t304 | 1] & ~pawnsHi & ~enemyHitsHi & ~nearHi;
  const check = ((kingLo & enemyHitsLo) | (kingHi & enemyHitsHi)) !== 0;
  if (check && (stepsLo | stepsHi) === 0) {
    return false;   // mated now
  }
  const stays = (pushesLo | pushesHi) !== 0 && !check;   // a pawn moves instead: the king stays
  if ((stepsLo | stepsHi) === 0 && !stays) {
    return true;   // stalemate now
  }
  if (stays) {   // next to the king wherever it goes
    const t305: number = lsb(kingLo, kingHi) << 1;
    t306 = kingFrom[t305];
    t307 = kingFrom[t305 | 1];
  } else {
    t306 = -1;
    t307 = -1;
  }
  let coveredLo: number = t306;
  let coveredHi: number = t307;
  let mLo: number = stepsLo;
  let mHi: number = stepsHi;
  while ((mLo | mHi) !== 0) {
    const t308: number = lsb(mLo, mHi) << 1;
    coveredLo &= kingFrom[t308];
    coveredHi &= kingFrom[t308 | 1];
    if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
  }
  const t309: boolean = (stepsLo | stepsHi) === 0;   // a pawn may be freed
  if (((enemyUpLo & ~(pawnsLo | enemyPawnsLo | enemyKingLo | (t309 ? kingLo : 0))) | (enemyUpHi & ~(pawnsHi | enemyPawnsHi | enemyKingHi | (t309 ? kingHi : 0)))) !== 0) {
    return false;
  }
  if (((enemyHitsLo & pawnsLo) | (enemyHitsHi & pawnsHi)) !== 0) {
    return false;   // or take one
  }
  if (!white) {   // these pawns keep their attacks
    const t310: number = upLo & occLo;
    t312 = t310 << 8;
    t313 = ((upHi & occHi) << 8) | (t310 >>> 24);
  } else {
    const t311: number = upHi & occHi;
    t312 = ((upLo & occLo) >>> 8) | (t311 << 24);
    t313 = t311 >>> 8;
  }
  const blockedLo = pawnsLo & t312;
  const blockedHi = pawnsHi & t313;
  if (white) {
    const t47Lo: number = blockedLo << 8;
    const t47Hi: number = (blockedHi << 8) | (blockedLo >>> 24);
    t314 = ((t47Lo << 1) & -0x01010102) | ((t47Lo >>> 1) & 0x7f7f7f7f);
    t315 = ((t47Hi << 1) & -0x01010102) | ((t47Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t48Lo: number = (blockedLo >>> 8) | (blockedHi << 24);
    const t48Hi: number = blockedHi >>> 8;
    t314 = ((t48Lo << 1) & -0x01010102) | ((t48Lo >>> 1) & 0x7f7f7f7f);
    t315 = ((t48Hi << 1) & -0x01010102) | ((t48Hi >>> 1) & 0x7f7f7f7f);
  }
  if (((nearLo & ~(enemyPawnsLo | t314 | coveredLo)) | (nearHi & ~(enemyPawnsHi | t315 | coveredHi))) !== 0) {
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
function forcedStep(b: Int32Array, side: number, after: Int32Array): boolean {
  let t319: number, t320: number, t322: number, t323: number, t326: number, t327: number, t53Lo: number;
  let t53Hi: number, t54Lo: number, t54Hi: number;
  const them = side ^ WHITE;
  const white = side === WHITE;
  const t316: number = (side | KING) << 1;
  const kingLo = b[t316];
  const kingHi = b[t316 | 1];
  const t317: number = (side | PAWN) << 1;
  const ownLo = b[t317];
  const ownHi = b[t317 | 1];
  const t318: number = (them | PAWN) << 1;
  const enemiesLo = b[t318];
  const enemiesHi = b[t318 | 1];
  if (white) {
    const t49Lo: number = kingLo << 8;
    const t49Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t319 = ((t49Lo << 1) & -0x01010102) | ((t49Lo >>> 1) & 0x7f7f7f7f);
    t320 = ((t49Hi << 1) & -0x01010102) | ((t49Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t50Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t50Hi: number = kingHi >>> 8;
    t319 = ((t50Lo << 1) & -0x01010102) | ((t50Lo >>> 1) & 0x7f7f7f7f);
    t320 = ((t50Hi << 1) & -0x01010102) | ((t50Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t319 & enemiesLo;
  const checkingHi = t320 & enemiesHi;
  const t321: number = lsb(kingLo, kingHi) << 1;
  if (!white) {
    const t51Lo: number = enemiesLo << 8;
    const t51Hi: number = (enemiesHi << 8) | (enemiesLo >>> 24);
    t322 = ((t51Lo << 1) & -0x01010102) | ((t51Lo >>> 1) & 0x7f7f7f7f);
    t323 = ((t51Hi << 1) & -0x01010102) | ((t51Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t52Lo: number = (enemiesLo >>> 8) | (enemiesHi << 24);
    const t52Hi: number = enemiesHi >>> 8;
    t322 = ((t52Lo << 1) & -0x01010102) | ((t52Lo >>> 1) & 0x7f7f7f7f);
    t323 = ((t52Hi << 1) & -0x01010102) | ((t52Hi >>> 1) & 0x7f7f7f7f);
  }
  const t324: number = (them | KING) << 1;
  const t325: number = lsb(b[t324], b[t324 | 1]) << 1;
  const stepLo = kingFrom[t321] & ~ownLo & ~t322 & ~kingFrom[t325];
  const stepHi = kingFrom[t321 | 1] & ~ownHi & ~t323 & ~kingFrom[t325 | 1];
  if ((stepLo | stepHi) === 0 || ((stepLo & (stepLo - 1)) | (stepLo !== 0 ? stepHi : stepHi & (stepHi - 1))) !== 0 || ((!white ? (t53Lo = checkingLo << 8, t53Hi = (checkingHi << 8) | (checkingLo >>> 24), t326 = ((t53Lo << 1) & -0x01010102) | ((t53Lo >>> 1) & 0x7f7f7f7f), t327 = ((t53Hi << 1) & -0x01010102) | ((t53Hi >>> 1) & 0x7f7f7f7f)) : (t54Lo = (checkingLo >>> 8) | (checkingHi << 24), t54Hi = checkingHi >>> 8, t326 = ((t54Lo << 1) & -0x01010102) | ((t54Lo >>> 1) & 0x7f7f7f7f), t327 = ((t54Hi << 1) & -0x01010102) | ((t54Hi >>> 1) & 0x7f7f7f7f))), ((t326 & ownLo) | (t327 & ownHi)) !== 0)) {
    return false;
  }
  for (let i = 0; i < 16; i++) {
    const t328: number = i << 1;
    const t329: number = i << 1;
    after[t328] = b[t329];
    after[t328 | 1] = b[t329 | 1];
  }
  const t330: number = (side | KING) << 1;
  after[t330] = stepLo;
  after[t330 | 1] = stepHi;
  const t331: number = side << 1;
  const t332: number = side << 1;
  after[t331] = (b[t332] & ~kingLo) | stepLo;
  after[t331 | 1] = (b[t332 | 1] & ~kingHi) | stepHi;
  const t333: number = (them | PAWN) << 1;
  after[t333] = enemiesLo & ~stepLo;
  after[t333 | 1] = enemiesHi & ~stepHi;
  const t334: number = them << 1;
  const t335: number = them << 1;
  after[t334] = b[t335] & ~stepLo;
  after[t334 | 1] = b[t335 | 1] & ~stepHi;
  return true;
}

// One level: of the sides in open, those it leaves open.
const ONE_LEVEL_S = new Reach();
function oneLevel(c: Census, gapsLo: number, gapsHi: number, frozenLo: number, frozenHi: number, open: number): number {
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
function simpleTest(b: Int32Array, side: number, ask: number): number {
  let t337: number;
  takeCensus(b, side, SIMPLE_TEST_C);
  const gapsLo = (SIMPLE_TEST_C.wpLo << 8) & ((SIMPLE_TEST_C.bpLo >>> 8) | (SIMPLE_TEST_C.bpHi << 24)) & ~(SIMPLE_TEST_C.wpLo | SIMPLE_TEST_C.bpLo);
  const gapsHi = ((SIMPLE_TEST_C.wpHi << 8) | (SIMPLE_TEST_C.wpLo >>> 24)) & (SIMPLE_TEST_C.bpHi >>> 8) & ~(SIMPLE_TEST_C.wpHi | SIMPLE_TEST_C.bpHi);
  let open: number = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, 0, 0, ask);
  if (open !== 0) {
    const t55Lo: number = (SIMPLE_TEST_C.wpLo << 8) | (SIMPLE_TEST_C.bpLo >>> 8) | (SIMPLE_TEST_C.bpHi << 24);
    const t55Hi: number = (SIMPLE_TEST_C.wpHi << 8) | (SIMPLE_TEST_C.wpLo >>> 24) | (SIMPLE_TEST_C.bpHi >>> 8);
    const heldLo = SIMPLE_TEST_C.wpLo | SIMPLE_TEST_C.bpLo | ((t55Lo << 1) & -0x01010102) | ((t55Lo >>> 1) & 0x7f7f7f7f);
    const heldHi = SIMPLE_TEST_C.wpHi | SIMPLE_TEST_C.bpHi | ((t55Hi << 1) & -0x01010102) | ((t55Hi >>> 1) & 0x7f7f7f7f);
    const t336: number = lsb(SIMPLE_TEST_C.wkLo, SIMPLE_TEST_C.wkHi) << 1;
    if (((kingFrom[t336] & ~heldLo) | (kingFrom[t336 | 1] & ~heldHi)) === 0) {
      open = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, SIMPLE_TEST_C.wkLo, SIMPLE_TEST_C.wkHi, open);
    }
    if (open !== 0 && (t337 = lsb(SIMPLE_TEST_C.bkLo, SIMPLE_TEST_C.bkHi) << 1, ((kingFrom[t337] & ~heldLo) | (kingFrom[t337 | 1] & ~heldHi)) === 0)) {
      open = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, SIMPLE_TEST_C.bkLo, SIMPLE_TEST_C.bkHi, open);
    }
    if ((open & (side === WHITE ? ASK_WHITE : ASK_BLACK)) !== 0 && (SIMPLE_TEST_C.wbLo | SIMPLE_TEST_C.bbLo | SIMPLE_TEST_C.wbHi | SIMPLE_TEST_C.bbHi) === 0 && materStuck(b, side)) {
      open &= ~(side === WHITE ? ASK_WHITE : ASK_BLACK);
    }
  }
  return ask & ~open;
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
const LOCK_BOARD_AFTER = new Int32Array(32);
function lockBoard(b: Int32Array, side: number, castling: number, ask: number): number {
  let t342: number, t343: number, t338: number, t339: number, t56Lo: number, t56Hi: number, t340: number;
  let t341: number, t57Lo: number, t57Hi: number, t344: number;
  const bishopsLo = b[28] | b[12];
  const bishopsHi = b[29] | b[13];
  const simpleLo = b[18] | b[2] | b[20] | b[4] | bishopsLo;
  const simpleHi = b[19] | b[3] | b[21] | b[5] | bishopsHi;
  if ((b[16] | b[0]) !== simpleLo || (b[17] | b[1]) !== simpleHi) {
    return rookOrQueenFree(b) ? 0 : boxedTest(b, side, castling, ask);
  }
  if ((bishopsLo | bishopsHi) === 0 && ((side === WHITE ? (t338 = (side | KING) << 1, t339 = b[t338], t56Lo = t339 << 8, t56Hi = (b[t338 | 1] << 8) | (t339 >>> 24), t342 = ((t56Lo << 1) & -0x01010102) | ((t56Lo >>> 1) & 0x7f7f7f7f), t343 = ((t56Hi << 1) & -0x01010102) | ((t56Hi >>> 1) & 0x7f7f7f7f)) : (t340 = (side | KING) << 1, t341 = b[t340 | 1], t57Lo = (b[t340] >>> 8) | (t341 << 24), t57Hi = t341 >>> 8, t342 = ((t57Lo << 1) & -0x01010102) | ((t57Lo >>> 1) & 0x7f7f7f7f), t343 = ((t57Hi << 1) & -0x01010102) | ((t57Hi >>> 1) & 0x7f7f7f7f))), t344 = ((side ^ WHITE) | PAWN) << 1, ((t342 & b[t344]) | (t343 & b[t344 | 1])) !== 0)) {
    if (forcedStep(b, side, LOCK_BOARD_AFTER)) {
      return simpleTest(LOCK_BOARD_AFTER, side ^ WHITE, ask);
    }
  }
  return simpleTest(b, side, ask);
}

// ==== 6. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
function canMove(b: Int32Array, mover: number, enPassant: number): boolean {
  let t349: number, t350: number, t355: number, t356: number, t364: number, t365: number, t370: number;
  let t371: number, t372: number, t373: number, t376: number, t377: number, t378: number, t379: number;
  let t382: number, t383: number, t385: number, t386: number;
  const other = mover ^ WHITE;
  const white = mover === WHITE;
  const t345: number = (mover | PAWN) << 1;
  let pawnsLo: number = b[t345];
  let pawnsHi: number = b[t345 | 1];
  const t346: number = (mover | KING) << 1;
  const kingLo = b[t346];
  const kingHi = b[t346 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const k = lsb(kingLo, kingHi);
  const t347: number = k << 1;
  const t348: number = mover << 1;
  const stepsLo = kingFrom[t347] & ~b[t348];
  const stepsHi = kingFrom[t347 | 1] & ~b[t348 | 1];
  if ((stepsLo | stepsHi) !== 0 && (t349 = attacksOf(b, other, occLo & ~kingLo, occHi & ~kingHi), t350 = high, ((stepsLo & ~t349) | (stepsHi & ~t350)) !== 0)) {
    return true;
  }
  if ((pawnsLo | pawnsHi) === 0) {
    return false;
  }
  const t351: number = (other | BISHOP) << 1;
  const t352: number = (other | QUEEN) << 1;
  const bishopsLo = b[t351] | b[t352];
  const bishopsHi = b[t351 | 1] | b[t352 | 1];
  const t353: number = (other | ROOK) << 1;
  const t354: number = (other | QUEEN) << 1;
  const rooksLo = b[t353] | b[t354];
  const rooksHi = b[t353 | 1] | b[t354 | 1];
  if (white) {
    const t58Lo: number = kingLo << 8;
    const t58Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t355 = ((t58Lo << 1) & -0x01010102) | ((t58Lo >>> 1) & 0x7f7f7f7f);
    t356 = ((t58Hi << 1) & -0x01010102) | ((t58Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t59Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t59Hi: number = kingHi >>> 8;
    t355 = ((t59Lo << 1) & -0x01010102) | ((t59Lo >>> 1) & 0x7f7f7f7f);
    t356 = ((t59Hi << 1) & -0x01010102) | ((t59Hi >>> 1) & 0x7f7f7f7f);
  }
  const t357: number = (other | PAWN) << 1;
  const t358: number = k << 1;
  const t359: number = (other | KNIGHT) << 1;
  const t360 = slidersOn(k, occLo, occHi, bishopsLo, bishopsHi, rooksLo, rooksHi), t361 = high;
  const checkingLo = (t355 & b[t357]) | (knightFrom[t358] & b[t359]) | t360;
  const checkingHi = (t356 & b[t357 | 1]) | (knightFrom[t358 | 1] & b[t359 | 1]) | t361;
  if (((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0) {
    return false;
  }
  if ((checkingLo | checkingHi) === 0) {
    t364 = -1;
    t365 = -1;
  } else {
    const t362 = squaresBetween(k, lsb(checkingLo, checkingHi)), t363 = high;
    t364 = t362 | checkingLo;
    t365 = t363 | checkingHi;
  }
  const evadeLo = t364;
  const evadeHi = t365;
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  let snipersLo = snipersOn(k, bishopsLo, bishopsHi, rooksLo, rooksHi), snipersHi = high;
  while ((snipersLo | snipersHi) !== 0) {
    const t368 = squaresBetween(k, lsb(snipersLo, snipersHi)), t369 = high;
    const onLineLo = t368 & occLo;
    const onLineHi = t369 & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) !== 0 && !(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      pinnedLo |= onLineLo & pawnsLo;
      pinnedHi |= onLineHi & pawnsHi;
    }
  }
  if (enPassant < 64) {
    t370 = (1 << enPassant) & ((enPassant >> 5) - 1);
    t371 = (1 << enPassant) & -(enPassant >> 5);
  } else {
    t370 = 0;
    t371 = 0;
  }
  const passantLo = t370;
  const passantHi = t371;
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    const pawnLo = (1 << from) & ((from >> 5) - 1);
    const pawnHi = (1 << from) & -(from >> 5);
    if (white) {
      t372 = pawnLo << 8;
      t373 = (pawnHi << 8) | (pawnLo >>> 24);
    } else {
      t372 = (pawnLo >>> 8) | (pawnHi << 24);
      t373 = pawnHi >>> 8;
    }
    const oneLo = t372 & ~occLo;
    const oneHi = t373 & ~occHi;
    if (white) {
      const t374: number = oneLo & 0x00ff0000;
      t376 = t374 << 8;
      t377 = t374 >>> 24;
    } else {
      const t375: number = oneHi & 0x0000ff00;
      t376 = t375 << 24;
      t377 = t375 >>> 8;
    }
    const twoLo = t376 & ~occLo;
    const twoHi = t377 & ~occHi;
    if (white) {
      const t60Lo: number = pawnLo << 8;
      const t60Hi: number = (pawnHi << 8) | (pawnLo >>> 24);
      t378 = ((t60Lo << 1) & -0x01010102) | ((t60Lo >>> 1) & 0x7f7f7f7f);
      t379 = ((t60Hi << 1) & -0x01010102) | ((t60Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t61Lo: number = (pawnLo >>> 8) | (pawnHi << 24);
      const t61Hi: number = pawnHi >>> 8;
      t378 = ((t61Lo << 1) & -0x01010102) | ((t61Lo >>> 1) & 0x7f7f7f7f);
      t379 = ((t61Hi << 1) & -0x01010102) | ((t61Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t378;
    const hitsHi = t379;
    if (((pinnedLo & pawnLo) | (pinnedHi & pawnHi)) !== 0) {
      const t380 = lineThrough(k, from), t381 = high;
      t382 = t380;
      t383 = t381;
    } else {
      t382 = -1;
      t383 = -1;
    }
    const lineLo = t382;
    const lineHi = t383;
    const captureLo = hitsLo & passantLo & lineLo;
    const captureHi = hitsHi & passantHi & lineHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    const t384: number = other << 1;
    if ((((oneLo | twoLo | (hitsLo & b[t384])) & lineLo & evadeLo) | ((oneHi | twoHi | (hitsHi & b[t384 | 1])) & lineHi & evadeHi)) !== 0) {
      return true;
    }
    // an en passant capture answers the check of the pawn it takes too
    if ((captureLo | captureHi) !== 0 && ((checkingLo | checkingHi) === 0 || ((!white ? (t385 = captureLo << 8, t386 = (captureHi << 8) | (captureLo >>> 24)) : (t385 = (captureLo >>> 8) | (captureHi << 24), t386 = captureHi >>> 8)), ((t385 & checkingLo) | (evadeLo & captureLo) | (t386 & checkingHi) | (evadeHi & captureHi)) !== 0))) {
      return true;
    }
  }
  return false;
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
const LEAVES_A_MOVE_AFTER = new Int32Array(32);
function leavesAMove(b: Int32Array, side: number, from: number, to: number, kind: number, now: number, two: boolean, enPassant: boolean, quiet: boolean): boolean {
  let t387: number, t388: number, t390: number, t391: number, t399: number, t400: number, t401: number;
  const mater = side ^ WHITE;
  const tLo = (1 << to) & ((to >> 5) - 1);
  const tHi = (1 << to) & -(to >> 5);
  if (enPassant) {
    if (mater === WHITE) {
      t387 = tLo << 8;
      t388 = (tHi << 8) | (tLo >>> 24);
    } else {
      t387 = (tLo >>> 8) | (tHi << 24);
      t388 = tHi >>> 8;
    }
    t390 = t387;
    t391 = t388;
  } else {
    const t389: number = mater << 1;
    t390 = tLo & b[t389];
    t391 = tHi & b[t389 | 1];
  }
  const takenLo = t390;
  const takenHi = t391;
  for (let i = 0; i < 16; i++) {
    const t392: number = i << 1;
    const t393: number = i << 1;
    LEAVES_A_MOVE_AFTER[t392] = b[t393];
    LEAVES_A_MOVE_AFTER[t392 | 1] = b[t393 | 1];
  }
  const t394: number = (side | kind) << 1;
  LEAVES_A_MOVE_AFTER[t394] ^= (1 << from) & ((from >> 5) - 1);
  LEAVES_A_MOVE_AFTER[t394 | 1] ^= (1 << from) & -(from >> 5);
  const t395: number = side << 1;
  LEAVES_A_MOVE_AFTER[t395] ^= ((1 << from) & ((from >> 5) - 1)) | tLo;
  LEAVES_A_MOVE_AFTER[t395 | 1] ^= ((1 << from) & -(from >> 5)) | tHi;
  const t396: number = (mater | PAWN) << 1;
  LEAVES_A_MOVE_AFTER[t396] &= ~takenLo;
  LEAVES_A_MOVE_AFTER[t396 | 1] &= ~takenHi;
  const t397: number = mater << 1;
  LEAVES_A_MOVE_AFTER[t397] &= ~takenLo;
  LEAVES_A_MOVE_AFTER[t397 | 1] &= ~takenHi;
  const t398: number = (side | now) << 1;
  LEAVES_A_MOVE_AFTER[t398] |= tLo;
  LEAVES_A_MOVE_AFTER[t398 | 1] |= tHi;
  if (canMove(LEAVES_A_MOVE_AFTER, mater, two ? (from + to) >> 1 : 64)) {
    return true;
  }
  return quiet && (t399 = attacksOf(LEAVES_A_MOVE_AFTER, side, LEAVES_A_MOVE_AFTER[16] | LEAVES_A_MOVE_AFTER[0], LEAVES_A_MOVE_AFTER[17] | LEAVES_A_MOVE_AFTER[1]), t400 = high, t401 = (mater | KING) << 1, ((t399 & LEAVES_A_MOVE_AFTER[t401]) | (t400 & LEAVES_A_MOVE_AFTER[t401 | 1])) !== 0);
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
const PIECE_KINDS = Uint8Array.of(
  KNIGHT, BISHOP, ROOK, QUEEN
);
function everyMoveSticks(b: Int32Array, side: number, castling: number, enPassant: number, quiet: boolean, noneIsRight: boolean): boolean {
  let t407: number, t408: number, t409: number, t410: number, t65Lo: number, t65Hi: number, t64Lo: number;
  let t64Hi: number, t411: number, t412: number, t413: number, t414: number, t423: number, t424: number;
  let t426: number, t427: number, t430: number, t431: number, t434: number, t435: number, t436: number;
  let t437: number, t440: number, t441: number;
  const mater = side ^ WHITE;
  const white = side === WHITE;
  const t402: number = (mater | PAWN) << 1;
  const enemyPawnsLo = b[t402];
  const enemyPawnsHi = b[t402 | 1];
  const t403: number = (mater | KING) << 1;
  const enemyKingLo = b[t403];
  const enemyKingHi = b[t403 | 1];
  const t404: number = side << 1;
  const ownLo = b[t404];
  const ownHi = b[t404 | 1];
  const t405: number = (side | KING) << 1;
  const kingLo = b[t405];
  const kingHi = b[t405 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const t406: number = mater << 1;
  if (b[t406] !== (enemyPawnsLo | enemyKingLo) || b[t406 | 1] !== (enemyPawnsHi | enemyKingHi)) {
    return false;
  }
  if ((castling & (white ? 3 : 12)) !== 0) {
    return false;
  }
  if (!white) {
    const t62Lo: number = enemyPawnsLo << 8;
    const t62Hi: number = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    t407 = ((t62Lo << 1) & -0x01010102) | ((t62Lo >>> 1) & 0x7f7f7f7f);
    t408 = ((t62Hi << 1) & -0x01010102) | ((t62Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t63Lo: number = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    const t63Hi: number = enemyPawnsHi >>> 8;
    t407 = ((t63Lo << 1) & -0x01010102) | ((t63Lo >>> 1) & 0x7f7f7f7f);
    t408 = ((t63Hi << 1) & -0x01010102) | ((t63Hi >>> 1) & 0x7f7f7f7f);
  }
  const enemyHitsLo = t407;
  const enemyHitsHi = t408;
  if (!quiet && ((!white ? (t409 = enemyPawnsLo << 8, t410 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24)) : (t409 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24), t410 = enemyPawnsHi >>> 8)), t64Lo = t409 & ~occLo, t64Hi = t410 & ~occHi, ((t64Lo & (t64Lo - 1)) | (t64Lo !== 0 ? t64Hi : t64Hi & (t64Hi - 1))) !== 0 || (t65Lo = enemyHitsLo & ownLo, t65Hi = enemyHitsHi & ownHi, ((t65Lo & (t65Lo - 1)) | (t65Lo !== 0 ? t65Hi : t65Hi & (t65Hi - 1))) !== 0))) {
    return false;
  }
  if (white) {
    const t66Lo: number = kingLo << 8;
    const t66Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t411 = ((t66Lo << 1) & -0x01010102) | ((t66Lo >>> 1) & 0x7f7f7f7f);
    t412 = ((t66Hi << 1) & -0x01010102) | ((t66Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t67Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t67Hi: number = kingHi >>> 8;
    t411 = ((t67Lo << 1) & -0x01010102) | ((t67Lo >>> 1) & 0x7f7f7f7f);
    t412 = ((t67Hi << 1) & -0x01010102) | ((t67Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t411 & enemyPawnsLo;
  const checkingHi = t412 & enemyPawnsHi;
  const check = (checkingLo | checkingHi) !== 0;
  const twice = ((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0;
  let any: boolean = false;
  if (twice && !quiet) {
    return false;
  }
  if (!check) {   // in check: the king's steps, and taking the checking pawn
    t413 = -1;
    t414 = -1;
  } else {
    t413 = twice ? 0 : checkingLo;
    t414 = twice ? 0 : checkingHi;
  }
  const allowedLo = t413;
  const allowedHi = t414;
  const k = lsb(kingLo, kingHi);
  const t415: number = k << 1;
  const t416: number = lsb(enemyKingLo, enemyKingHi) << 1;
  let targetsLo: number = kingFrom[t415] & ~ownLo & ~enemyHitsLo & ~kingFrom[t416];
  let targetsHi: number = kingFrom[t415 | 1] & ~ownHi & ~enemyHitsHi & ~kingFrom[t416 | 1];
  while ((targetsLo | targetsHi) !== 0) {
    any = true;
    if (leavesAMove(b, side, k, lsb(targetsLo, targetsHi), KING, KING, false, false, quiet)) {
      return false;
    }
    if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
  }
  for (let i = 0; i < 4; i++) {
    const kind = PIECE_KINDS[i];
    const t417: number = (side | kind) << 1;
    let piecesLo: number = b[t417];
    let piecesHi: number = b[t417 | 1];
    while ((piecesLo | piecesHi) !== 0) {
      const from = lsb(piecesLo, piecesHi);
      if (piecesLo !== 0) piecesLo &= piecesLo - 1; else piecesHi &= piecesHi - 1;
      targetsLo = 0;
      targetsHi = 0;
      if (kind === KNIGHT) {
        const t418: number = from << 1;
        targetsLo = knightFrom[t418];
        targetsHi = knightFrom[t418 | 1];
      }
      if (kind === BISHOP || kind === QUEEN) {
        const t419 = bishopFrom(from, occLo, occHi), t420 = high;
        targetsLo |= t419;
        targetsHi |= t420;
      }
      if (kind === ROOK || kind === QUEEN) {
        const t421 = rookFrom(from, occLo, occHi), t422 = high;
        targetsLo |= t421;
        targetsHi |= t422;
      }
      targetsLo &= ~ownLo & allowedLo;
      targetsHi &= ~ownHi & allowedHi;
      while ((targetsLo | targetsHi) !== 0) {
        any = true;
        if (leavesAMove(b, side, from, lsb(targetsLo, targetsHi), kind, kind, false, false, quiet)) {
          return false;
        }
        if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      }
    }
  }
  if (enPassant === NO_SQUARE) {
    t423 = 0;
    t424 = 0;
  } else {
    t423 = (1 << enPassant) & ((enPassant >> 5) - 1);
    t424 = (1 << enPassant) & -(enPassant >> 5);
  }
  let passantLo: number = t423;
  let passantHi: number = t424;
  const t425: number = (side | PAWN) << 1;
  let pawnsLo: number = b[t425];
  let pawnsHi: number = b[t425 | 1];
  if (check && (twice || ((!white ? (t426 = passantLo << 8, t427 = (passantHi << 8) | (passantLo >>> 24)) : (t426 = (passantLo >>> 8) | (passantHi << 24), t427 = passantHi >>> 8)), ((t426 & checkingLo) | (t427 & checkingHi)) === 0))) {
    passantLo = 0;
    passantHi = 0;
  }
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    if (white) {
      const t428: number = (1 << from) & ((from >> 5) - 1);
      const t68Lo: number = t428 << 8;
      const t68Hi: number = (((1 << from) & -(from >> 5)) << 8) | (t428 >>> 24);
      t430 = ((t68Lo << 1) & -0x01010102) | ((t68Lo >>> 1) & 0x7f7f7f7f);
      t431 = ((t68Hi << 1) & -0x01010102) | ((t68Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t429: number = (1 << from) & -(from >> 5);
      const t69Lo: number = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t429 << 24);
      const t69Hi: number = t429 >>> 8;
      t430 = ((t69Lo << 1) & -0x01010102) | ((t69Lo >>> 1) & 0x7f7f7f7f);
      t431 = ((t69Hi << 1) & -0x01010102) | ((t69Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t430;
    const hitsHi = t431;
    if (check) {
      t436 = 0;
      t437 = 0;
    } else {
      if (white) {
        const t432: number = (1 << from) & ((from >> 5) - 1);
        t434 = t432 << 8;
        t435 = (((1 << from) & -(from >> 5)) << 8) | (t432 >>> 24);
      } else {
        const t433: number = (1 << from) & -(from >> 5);
        t434 = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t433 << 24);
        t435 = t433 >>> 8;
      }
      t436 = t434 & ~occLo;
      t437 = t435 & ~occHi;
    }
    const oneLo = t436;
    const oneHi = t437;
    if (white) {
      const t438: number = oneLo & 0x00ff0000;
      t440 = t438 << 8;
      t441 = t438 >>> 24;
    } else {
      const t439: number = oneHi & 0x0000ff00;
      t440 = t439 << 24;
      t441 = t439 >>> 8;
    }
    const twoLo = t440 & ~occLo;
    const twoHi = t441 & ~occHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    const t442: number = mater << 1;
    targetsLo = oneLo | twoLo | (hitsLo & b[t442] & allowedLo) | (hitsLo & passantLo);
    targetsHi = oneHi | twoHi | (hitsHi & b[t442 | 1] & allowedHi) | (hitsHi & passantHi);
    while ((targetsLo | targetsHi) !== 0) {
      const to = lsb(targetsLo, targetsHi);
      any = true;
      if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      if (to < 8 || to > 55) {
        for (let i = 0; i < 4; i++) {
          if (leavesAMove(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)) {
            return false;
          }
        }
      } else if (leavesAMove(b, side, from, to, PAWN, PAWN, ((twoLo & (1 << to) & ((to >> 5) - 1)) | (twoHi & (1 << to) & -(to >> 5))) !== 0, ((hitsLo & passantLo & (1 << to) & ((to >> 5) - 1)) | (hitsHi & passantHi & (1 << to) & -(to >> 5))) !== 0, quiet)) {
        return false;
      }
    }
  }
  return any || (quiet ? noneIsRight : !check);
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
function onlyMove(b: Int32Array, side: number): number {
  let t453: number, t454: number, t462: number, t463: number, t468: number, t469: number, t472: number;
  let t473: number, t474: number, t475: number;
  const other = side ^ WHITE;
  let move: number = -1;
  const white = side === WHITE;
  const t443: number = (side | PAWN) << 1;
  let pawnsLo: number = b[t443];
  let pawnsHi: number = b[t443 | 1];
  const t444: number = (side | KING) << 1;
  const kingLo = b[t444];
  const kingHi = b[t444 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const k = lsb(kingLo, kingHi);
  const t445: number = k << 1;
  const t446: number = side << 1;
  let stepsLo: number = kingFrom[t445] & ~b[t446];
  let stepsHi: number = kingFrom[t445 | 1] & ~b[t446 | 1];
  if ((stepsLo | stepsHi) !== 0) {
    const t447 = attacksOf(b, other, occLo & ~kingLo, occHi & ~kingHi), t448 = high;
    stepsLo &= ~t447;
    stepsHi &= ~t448;
  }
  if (((stepsLo & (stepsLo - 1)) | (stepsLo !== 0 ? stepsHi : stepsHi & (stepsHi - 1))) !== 0) {
    return -1;
  }
  if ((stepsLo | stepsHi) !== 0) {
    move = k | (lsb(stepsLo, stepsHi) << 6);
  }
  const t449: number = (other | BISHOP) << 1;
  const t450: number = (other | QUEEN) << 1;
  const bishopsLo = b[t449] | b[t450];
  const bishopsHi = b[t449 | 1] | b[t450 | 1];
  const t451: number = (other | ROOK) << 1;
  const t452: number = (other | QUEEN) << 1;
  const rooksLo = b[t451] | b[t452];
  const rooksHi = b[t451 | 1] | b[t452 | 1];
  if (white) {
    const t70Lo: number = kingLo << 8;
    const t70Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t453 = ((t70Lo << 1) & -0x01010102) | ((t70Lo >>> 1) & 0x7f7f7f7f);
    t454 = ((t70Hi << 1) & -0x01010102) | ((t70Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t71Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t71Hi: number = kingHi >>> 8;
    t453 = ((t71Lo << 1) & -0x01010102) | ((t71Lo >>> 1) & 0x7f7f7f7f);
    t454 = ((t71Hi << 1) & -0x01010102) | ((t71Hi >>> 1) & 0x7f7f7f7f);
  }
  const t455: number = (other | PAWN) << 1;
  const t456: number = k << 1;
  const t457: number = (other | KNIGHT) << 1;
  const t458 = slidersOn(k, occLo, occHi, bishopsLo, bishopsHi, rooksLo, rooksHi), t459 = high;
  const checkingLo = (t453 & b[t455]) | (knightFrom[t456] & b[t457]) | t458;
  const checkingHi = (t454 & b[t455 | 1]) | (knightFrom[t456 | 1] & b[t457 | 1]) | t459;
  if (((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0) {
    return move;
  }
  if ((checkingLo | checkingHi) === 0) {
    t462 = -1;
    t463 = -1;
  } else {
    const t460 = squaresBetween(k, lsb(checkingLo, checkingHi)), t461 = high;
    t462 = t460 | checkingLo;
    t463 = t461 | checkingHi;
  }
  const evadeLo = t462;
  const evadeHi = t463;
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  let snipersLo = snipersOn(k, bishopsLo, bishopsHi, rooksLo, rooksHi), snipersHi = high;
  while ((snipersLo | snipersHi) !== 0) {
    const t466 = squaresBetween(k, lsb(snipersLo, snipersHi)), t467 = high;
    const onLineLo = t466 & occLo;
    const onLineHi = t467 & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) !== 0 && !(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      pinnedLo |= onLineLo & pawnsLo;
      pinnedHi |= onLineHi & pawnsHi;
    }
  }
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    const pawnLo = (1 << from) & ((from >> 5) - 1);
    const pawnHi = (1 << from) & -(from >> 5);
    if (white) {
      t468 = pawnLo << 8;
      t469 = (pawnHi << 8) | (pawnLo >>> 24);
    } else {
      t468 = (pawnLo >>> 8) | (pawnHi << 24);
      t469 = pawnHi >>> 8;
    }
    const oneLo = t468 & ~occLo;
    const oneHi = t469 & ~occHi;
    if (white) {
      const t470: number = oneLo & 0x00ff0000;
      t472 = t470 << 8;
      t473 = t470 >>> 24;
    } else {
      const t471: number = oneHi & 0x0000ff00;
      t472 = t471 << 24;
      t473 = t471 >>> 8;
    }
    const twoLo = t472 & ~occLo;
    const twoHi = t473 & ~occHi;
    if (white) {
      const t72Lo: number = pawnLo << 8;
      const t72Hi: number = (pawnHi << 8) | (pawnLo >>> 24);
      t474 = ((t72Lo << 1) & -0x01010102) | ((t72Lo >>> 1) & 0x7f7f7f7f);
      t475 = ((t72Hi << 1) & -0x01010102) | ((t72Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t73Lo: number = (pawnLo >>> 8) | (pawnHi << 24);
      const t73Hi: number = pawnHi >>> 8;
      t474 = ((t73Lo << 1) & -0x01010102) | ((t73Lo >>> 1) & 0x7f7f7f7f);
      t475 = ((t73Hi << 1) & -0x01010102) | ((t73Hi >>> 1) & 0x7f7f7f7f);
    }
    const t476: number = other << 1;
    let targetsLo: number = (oneLo | twoLo | (t474 & b[t476])) & evadeLo;
    let targetsHi: number = (oneHi | twoHi | (t475 & b[t476 | 1])) & evadeHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    if (((pinnedLo & pawnLo) | (pinnedHi & pawnHi)) !== 0) {
      const t477 = lineThrough(k, from), t478 = high;
      targetsLo &= t477;
      targetsHi &= t478;
    }
    if ((targetsLo | targetsHi) === 0) {
      continue;
    }
    if (move >= 0 || ((targetsLo & (targetsLo - 1)) | (targetsLo !== 0 ? targetsHi : targetsHi & (targetsHi - 1))) !== 0 || ((targetsLo & 0x000000ff) | (targetsHi & -0x01000000)) !== 0) {
      return -1;   // a promotion is four moves
    }
    move = from | (lsb(targetsLo, targetsHi) << 6);
  }
  return move;
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
const STALEMATED_ON_AFTER = new Int32Array(32);
function stalematedOn(b: Int32Array, side: number, castling: number, flagged: number): boolean {
  const mater = flagged ^ WHITE;
  const t479: number = flagged << 1;
  const t480: number = (flagged | PAWN) << 1;
  const t481: number = (flagged | KING) << 1;
  if (b[t479] !== (b[t480] | b[t481]) || b[t479 | 1] !== (b[t480 | 1] | b[t481 | 1])) {
    return false;
  }
  const t482: number = (mater | KNIGHT) << 1;
  const t483: number = (mater | ROOK) << 1;
  const t484: number = (mater | QUEEN) << 1;
  if ((b[t482] | b[t483] | b[t484] | b[t482 | 1] | b[t483 | 1] | b[t484 | 1]) !== 0) {
    return false;
  }
  if (side === mater) {
    return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false);
  }
  const move = onlyMove(b, flagged);
  if (move < 0) {
    return false;
  }
  const from = move & 63;
  const to = move >> 6;
  const fLo = (1 << from) & ((from >> 5) - 1);
  const fHi = (1 << from) & -(from >> 5);
  const tLo = (1 << to) & ((to >> 5) - 1);
  const tHi = (1 << to) & -(to >> 5);
  for (let i = 0; i < 16; i++) {
    const t485: number = i << 1;
    const t486: number = i << 1;
    STALEMATED_ON_AFTER[t485] = b[t486];
    STALEMATED_ON_AFTER[t485 | 1] = b[t486 | 1];
  }
  const t487: number = (mater | PAWN) << 1;
  STALEMATED_ON_AFTER[t487] &= ~tLo;
  STALEMATED_ON_AFTER[t487 | 1] &= ~tHi;
  const t488: number = (mater | BISHOP) << 1;
  STALEMATED_ON_AFTER[t488] &= ~tLo;
  STALEMATED_ON_AFTER[t488 | 1] &= ~tHi;
  const t489: number = mater << 1;
  STALEMATED_ON_AFTER[t489] &= ~tLo;
  STALEMATED_ON_AFTER[t489 | 1] &= ~tHi;
  const t490: number = (flagged | KING) << 1;
  const t491: number = (flagged | (((b[t490] & fLo) | (b[t490 | 1] & fHi)) !== 0 ? KING : PAWN)) << 1;
  STALEMATED_ON_AFTER[t491] ^= fLo | tLo;
  STALEMATED_ON_AFTER[t491 | 1] ^= fHi | tHi;
  const t492: number = flagged << 1;
  STALEMATED_ON_AFTER[t492] ^= fLo | tLo;
  STALEMATED_ON_AFTER[t492 | 1] ^= fHi | tHi;
  const t493: number = (flagged | PAWN) << 1;
  const two = ((b[t493] & fLo) | (b[t493 | 1] & fHi)) !== 0 && (to === from + 16 || from === to + 16);
  return everyMoveSticks(STALEMATED_ON_AFTER, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
}

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
function kingsStand(p: Pieces): boolean {
  if ((p.whiteKingLo | p.whiteKingHi) === 0 || (p.blackKingLo | p.blackKingHi) === 0 || ((p.whiteKingLo & (p.whiteKingLo - 1)) | (p.whiteKingLo !== 0 ? p.whiteKingHi : p.whiteKingHi & (p.whiteKingHi - 1))) !== 0 || ((p.blackKingLo & (p.blackKingLo - 1)) | (p.blackKingLo !== 0 ? p.blackKingHi : p.blackKingHi & (p.blackKingHi - 1))) !== 0) {
    return false;
  }
  const t494 = zone(p.whiteKingLo, p.whiteKingHi), t495 = high;
  return ((t494 & p.blackKingLo) | (t495 & p.blackKingHi)) === 0;
}

// The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
function writeBoards(p: Pieces, b: Int32Array): void {
  b[18] = p.whitePawnsLo;
  b[19] = p.whitePawnsHi;
  b[2] = p.blackPawnsLo;
  b[3] = p.blackPawnsHi;
  b[20] = p.whiteKingLo;
  b[21] = p.whiteKingHi;
  b[4] = p.blackKingLo;
  b[5] = p.blackKingHi;
  b[28] = p.whiteBishopsLo;
  b[29] = p.whiteBishopsHi;
  b[12] = p.blackBishopsLo;
  b[13] = p.blackBishopsHi;
  b[24] = p.whiteKnightsLo;
  b[25] = p.whiteKnightsHi;
  b[8] = p.blackKnightsLo;
  b[9] = p.blackKnightsHi;
  b[26] = p.whiteRooksLo;
  b[27] = p.whiteRooksHi;
  b[10] = p.blackRooksLo;
  b[11] = p.blackRooksHi;
  b[22] = p.whiteQueensLo;
  b[23] = p.whiteQueensHi;
  b[6] = p.blackQueensLo;
  b[7] = p.blackQueensHi;
  b[16] = p.whitePawnsLo | p.whiteKingLo | p.whiteBishopsLo | p.whiteKnightsLo | p.whiteRooksLo | p.whiteQueensLo;
  b[17] = p.whitePawnsHi | p.whiteKingHi | p.whiteBishopsHi | p.whiteKnightsHi | p.whiteRooksHi | p.whiteQueensHi;
  b[0] = p.blackPawnsLo | p.blackKingLo | p.blackBishopsLo | p.blackKnightsLo | p.blackRooksLo | p.blackQueensLo;
  b[1] = p.blackPawnsHi | p.blackKingHi | p.blackBishopsHi | p.blackKnightsHi | p.blackRooksHi | p.blackQueensHi;
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
const PROVEN_SIDES_B = new Int32Array(32);
function provenSides(p: Pieces, ask: number, locks: boolean, stalemates: boolean): number {
  if (p.enPassant || !kingsStand(p)) {
    return 0;
  }
  writeBoards(p, PROVEN_SIDES_B);
  const side = p.whiteToMove ? WHITE : BLACK;
  const castling = (p.whiteCastles ? 3 : 0) | (p.blackCastles ? 12 : 0);
  let proven: number = locks ? lockBoard(PROVEN_SIDES_B, side, castling, ask) : 0;
  if (stalemates) {
    if ((ask & ~proven & ASK_WHITE) !== 0 && stalematedOn(PROVEN_SIDES_B, side, castling, WHITE)) {
      proven |= ASK_WHITE;
    }
    if ((ask & ~proven & ASK_BLACK) !== 0 && stalematedOn(PROVEN_SIDES_B, side, castling, BLACK)) {
      proven |= ASK_BLACK;
    }
  }
  return proven;
}

// Can White (white = true) or Black never be mated, by the lock detector?
export function cannotBeMated(p: Pieces, white: boolean): boolean {
  return provenSides(p, white ? ASK_WHITE : ASK_BLACK, true, true) !== 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
export function neverMated(p: Pieces): number {
  return provenSides(p, ASK_BOTH, true, true);
}

// Its two halves, for a program that asks them at different times: the lock, and the last rule, the
// stalemated flagged side.
export function locked(p: Pieces, white: boolean): boolean {
  return provenSides(p, white ? ASK_WHITE : ASK_BLACK, true, false) !== 0;
}

export function stalematedFlagged(p: Pieces, white: boolean): boolean {
  return provenSides(p, white ? ASK_WHITE : ASK_BLACK, false, true) !== 0;
}

// ==== 8. A FEN's pieces ====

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

// A letter of the castling field: does it name a right whose king and rook stand in place?
function rightStands(p: Pieces, c: number, white: boolean): boolean {
  let t496: number, t497: number, t498: number, t499: number;
  if (white) {
    t496 = p.whiteKingLo & 0x000000ff;
    t497 = 0;
  } else {
    t496 = 0;
    t497 = p.blackKingHi & -0x01000000;
  }
  const kingLo = t496;
  const kingHi = t497;
  if (white) {
    t498 = p.whiteRooksLo & 0x000000ff;
    t499 = 0;
  } else {
    t498 = 0;
    t499 = p.blackRooksHi & -0x01000000;
  }
  let rooksLo: number = t498;
  let rooksHi: number = t499;
  if ((kingLo | kingHi) === 0) {
    return false;
  }
  const up = white ? c : c - 32;
  const kingFile = lsb(kingLo, kingHi) & 7;
  while ((rooksLo | rooksHi) !== 0) {
    const file = lsb(rooksLo, rooksHi) & 7;
    if (rooksLo !== 0) rooksLo &= rooksLo - 1; else rooksHi &= rooksHi - 1;
    if (up === 75 && file > kingFile) {
      return true;
    }
    if (up === 81 && file < kingFile) {
      return true;
    }
    if (up !== 75 && up !== 81 && file === up - 65 && file !== kingFile) {
      return true;
    }
  }
  return false;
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
    const t500: number = k << 1;
    READ_BOARD_SETS[t500] = 0;
    READ_BOARD_SETS[t500 | 1] = 0;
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
      const t501: number = (man & 15) << 1;
      READ_BOARD_SETS[t501] |= (1 << sq) & ((sq >> 5) - 1);
      READ_BOARD_SETS[t501 | 1] |= (1 << sq) & -(sq >> 5);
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
  p.whiteKnightsLo = READ_BOARD_SETS[12];
  p.whiteKnightsHi = READ_BOARD_SETS[13];
  p.blackKnightsLo = READ_BOARD_SETS[14];
  p.blackKnightsHi = READ_BOARD_SETS[15];
  p.whiteRooksLo = READ_BOARD_SETS[16];
  p.whiteRooksHi = READ_BOARD_SETS[17];
  p.blackRooksLo = READ_BOARD_SETS[18];
  p.blackRooksHi = READ_BOARD_SETS[19];
  p.whiteQueensLo = READ_BOARD_SETS[20];
  p.whiteQueensHi = READ_BOARD_SETS[21];
  p.blackQueensLo = READ_BOARD_SETS[22];
  p.blackQueensHi = READ_BOARD_SETS[23];
  return nextField(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
function readFields(p: Pieces, text: Uint8Array, n: number, from: number): void {
  let t503: number, t504: number;
  const white = from >= n || text[from] !== 98;
  let i: number = nextField(text, n, from);
  p.whiteToMove = white;
  while (i < n && text[i] !== 32) {
    const c = text[i];
    i++;
    if (c >= 65 && c <= 90 && rightStands(p, c, true)) {
      p.whiteCastles = true;
    }
    if (c >= 97 && c <= 122 && rightStands(p, c, false)) {
      p.blackCastles = true;
    }
  }
  i = nextField(text, n, i);
  if (i + 1 >= n) {
    return;
  }
  const targetFile = text[i] - 97;
  const targetRank = text[i + 1] - 49;
  if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
    return;
  }
  const t502: number = 8 * targetRank + targetFile;
  const targetLo = (1 << t502) & ((t502 >> 5) - 1);
  const targetHi = (1 << t502) & -(t502 >> 5);
  if (white) {
    const t74Lo: number = (targetLo >>> 8) | (targetHi << 24);
    const t74Hi: number = targetHi >>> 8;
    t503 = (((t74Lo << 1) & -0x01010102) | ((t74Lo >>> 1) & 0x7f7f7f7f)) & p.whitePawnsLo;
    t504 = (((t74Hi << 1) & -0x01010102) | ((t74Hi >>> 1) & 0x7f7f7f7f)) & p.whitePawnsHi;
  } else {
    const t75Lo: number = targetLo << 8;
    const t75Hi: number = (targetHi << 8) | (targetLo >>> 24);
    t503 = (((t75Lo << 1) & -0x01010102) | ((t75Lo >>> 1) & 0x7f7f7f7f)) & p.blackPawnsLo;
    t504 = (((t75Hi << 1) & -0x01010102) | ((t75Hi >>> 1) & 0x7f7f7f7f)) & p.blackPawnsHi;
  }
  p.enPassant = (t503 | t504) !== 0;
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
