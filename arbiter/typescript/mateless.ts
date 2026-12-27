// Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A set of squares is two numbers of 32 bits, lo (bit 0 = a1)
// and hi (bit 0 = a5): JavaScript counts fast in 32 bits, not in 64. A function that gives a set returns lo and leaves hi in high.

let high = 0;

/* The lowest square of a set that is not empty; how many squares a set has. */
function lsb(lo: number, hi: number): number { return lo !== 0 ? 31 - Math.clz32(lo & -lo) : 63 - Math.clz32(hi & -hi); }
function count(lo: number, hi: number): number {
  lo -= (lo >>> 1) & 0x55555555;
  hi -= (hi >>> 1) & 0x55555555;
  lo = (lo & 0x33333333) + ((lo >>> 2) & 0x33333333) + (hi & 0x33333333) + ((hi >>> 2) & 0x33333333);
  return Math.imul((lo & 0x0f0f0f0f) + ((lo >>> 4) & 0x0f0f0f0f), 0x01010101) >>> 24;
}

// ==== 1. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
export const BLACK = 0;
export const WHITE = 8;
export const PAWN = 1;
export const KING = 2;
export const QUEEN = 3;
export const KNIGHT = 4;
export const ROOK = 5;
export const BISHOP = 6;
export const NO_SQUARE = -1;
export const MAX_MOVES = 256;

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
const FLAG_CASTLE = 1;
const FLAG_EN_PASSANT = 2;
const FLAG_DOUBLE = 4;
const FLAG_PROMOTION = 8;
const PROMOTIONS = Uint8Array.of(
  QUEEN, ROOK, BISHOP, KNIGHT
);

// ==== 2. Bitboards ====

// The two squares beside every square of the set.

// Every square of the set and its eight neighbours.
function zone(wLo: number, wHi: number): number {
  const vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
  const vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
  high = vHi | ((vHi << 1) & -0x01010102) | ((vHi >>> 1) & 0x7f7f7f7f);
  return vLo | ((vLo << 1) & -0x01010102) | ((vLo >>> 1) & 0x7f7f7f7f);
}

// The four diagonal neighbours of every square of the set.

// What pawns attack: White's north, Black's south.

// One step the way a side's pawns go.

// The tables, filled once by buildTables.

// Magic numbers, found once by random search; building the tables checks every one of them.

function onBoard(file: number, rank: number): boolean {
  return file >= 0 && file < 8 && rank >= 0 && rank < 8;
}

// The squares from sq on in one direction, up to and with the first one of occ.

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.

/* The tables: a set is a pair of numbers, lo at 2 * i and hi at 2 * i + 1. */
const knightFrom = new Int32Array(128), kingFrom = new Int32Array(128);
const whitePawnFrom = new Int32Array(128), blackPawnFrom = new Int32Array(128);
const between = new Int32Array(8192);   // [a << 6 | b]: the squares strictly between a and b on one line
const lineOf = new Int32Array(8192);    // the whole line through a and b
const rookOpen = new Int32Array(128), bishopOpen = new Int32Array(128);   // on an empty board

/* The magic bitboards. For each square: a number for each half of the men on its lines, and how many bits their product gives;
   found once by random search, and building the tables checks every one of them. */
const ROOK_MAGIC = [
  -1853865952, 4196480, 12,  -2143272928, 1074008064, 11,  2099236, 570437760, 11,  1141375108, 79757320, 11,
  1107299330, 1150459908, 11,  136318977, 655392, 11,  1350598738, 134254848, 11,  541066273, 536904768, 12,
  25182240, -2147432320, 11,  285483024, 541327659, 10,  92282884, 277610656, 10,  268444168, 302252064, 10,
  32788, 8521728, 10,  33570881, 402432, 10,  285344002, -2147415804, 10,  1073774593, 16512, 11,
  4554880, 4196385, 11,  1074790464, 12591186, 10,  553654304, 19399744, 10,  83918978, -1476356864, 10,
  1627523080, 272663808, 10,  524802, 1107824708, 10,  5634, 1761739080, 10,  18092545, 17409, 11,
  65666, 1375936840, 11,  33025, 2113600, 10,  134414357, 4726785, 10,  135690, 1107370050, 10,
  8389649, 604504352, 10,  1208090690, -1072692216, 10,  67174401, 33588226, 10,  -1878753214, -1862236671, 11,
  671159648, 1090551808, 11,  4292651, 1082146824, 10,  4718768, 807404547, 10,  1605904, 545261568, 10,
  269587464, 16778496, 10,  75778, -1577057260, 10,  304130, 100672777, 10,  153092161, 541087872, 11,
  25166112, 37765120, 11,  4325856, -2134867840, 10,  196640, 1078001745, 10,  201335816, 285221378, 10,
  525380, 33570820, 10,  67110919, 264224, 10,  75563014, 65540, 10,  536921089, 536903808, 11,
  143655202, 1078231104, 11,  1067537, 270565888, 10,  -2146955260, 27264032, 10,  131364, 1052704, 10,
  8390708, -1069456383, 10,  1314881, 159653904, 10,  34116097, 262400, 10,  33563201, 3309632, 11,
  -1870626558, 34883746, 12,  -2146843494, 145031234, 11,  65568, -2143143915, 11,  51445776, 270345, 11,
  536882182, 67637250, 11,  268599812, 589825, 11,  -2139060731, 696833, 11,  1082806359, 1358962817, 12,
];
const BISHOP_MAGIC = [
  537468936, 8396928, 6,  -2146815988, 138690560, 5,  19136788, 3211264, 5,  2230786, 570511872, 5,
  405015584, 134742016, 5,  117719304, 1103626240, 5,  33604136, 1145045028, 5,  16847169, 68173920, 6,
  4725776, -2125967104, 5,  -1342168060, 339771432, 5,  33558532, -796906624, 5,  150996100, 545292296, 5,
  1107297794, 1208484096, 5,  16649, 1480601600, 5,  88096904, 1212289024, 5,  2171140, 33720836, 5,
  807403593, -1996291808, 5,  163848, 673710512, 5,  268994628, -737132536, 7,  -2010906614, -1072680960, 7,
  570695714, -2107113454, 7,  536938498, 134415396, 7,  -2146824124, -2129065984, 5,  18892801, 83985408, 5,
  8536064, 537399808, 5,  5310466, 336068768, 5,  -2147220992, -2071911424, 7,  68232192, 16793988, 9,
  1077977121, 68427776, 9,  591880, 4460577, 7,  6326400, 352604416, 5,  33685632, 298058116, 5,
  1145247936, 537399364, 5,  67668036, 2106432, 5,  -905641724, -2145370048, 7,  1160, 1057344, 9,
  -2142224124, 278592, 9,  197649, 20465936, 7,  346194050, 263809, 5,  132113, 538984512, 5,
  33820692, -1877998520, 5,  49672, 571081928, 5,  -2130702196, 16786432, 7,  131138, 46137856, 7,
  25167897, 541066240, 7,  807404290, 33564808, 7,  1244659976, 813703491, 5,  -2137775934, 113247364, 5,
  411174416, -1970765696, 5,  98369, 77594752, 5,  1048658, 139526912, 5,  5382167, 167904256, 5,
  71958547, 167911552, 5,  4264976, 36046848, 5,  67375110, 402849920, 5,  202387457, -1781366528, 5,
  8454210, 33636368, 6,  19006084, 589369476, 5,  571738113, 1082282240, 5,  16, 1082393604, 5,
  277217792, 1074594568, 5,  -2140651000, 810877440, 5,  17831200, -1744492480, 5,  -1541111280, 571499072, 6,
];
const sliderFrom = new Int32Array(215296);   // the attack sets, rooks and bishops
const rookData = new Int32Array(512), bishopData = new Int32Array(512);   // [8 * sq]: mask, numbers, shift, where its sets begin
/* Where in sliderFrom the attacks of a rook or bishop on sq stand, the board occupied as lo, hi. */
function rookAt(sq: number, lo: number, hi: number): number {
  const i = sq << 3;
  return rookData[i + 5] + ((Math.imul(lo & rookData[i], rookData[i + 2]) ^ Math.imul(hi & rookData[i + 1], rookData[i + 3])) >>> rookData[i + 4] << 1);
}
function bishopAt(sq: number, lo: number, hi: number): number {
  const i = sq << 3;
  return bishopData[i + 5] + ((Math.imul(lo & bishopData[i], bishopData[i + 2]) ^ Math.imul(hi & bishopData[i + 1], bishopData[i + 3])) >>> bishopData[i + 4] << 1);
}

/* Fills the tables, square by square and step by step. */
function buildTables(): void {
  const ROOK_STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1]], BISHOP_STEPS = [[1, 1], [-1, -1], [1, -1], [-1, 1]];
  const on = (f: number, r: number): boolean => f >= 0 && f < 8 && r >= 0 && r < 8;
  const add = (table: Int32Array, i: number, sq: number): void => { table[2 * i + (sq >> 5)] |= 1 << sq; };
  const has = (lo: number, hi: number, sq: number): boolean => ((sq < 32 ? lo : hi) >>> sq & 1) !== 0;
  const hops = (table: Int32Array, steps: number[][]): void => {
    for (let sq = 0; sq < 64; sq++)
      for (const [df, dr] of steps) if (on((sq & 7) + df, (sq >> 3) + dr)) add(table, sq, sq + 8 * dr + df);
  };
  hops(knightFrom, [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]]);
  hops(kingFrom, ROOK_STEPS.concat(BISHOP_STEPS));
  hops(whitePawnFrom, [[1, 1], [-1, 1]]);
  hops(blackPawnFrom, [[1, -1], [-1, -1]]);
  const from = new Int32Array(2);
  const rays = (sq: number, steps: number[][], lo: number, hi: number): void => {   // the squares on from sq in each direction, up to and with the first man
    from[0] = from[1] = 0;
    for (const [df, dr] of steps) {
      for (let f = (sq & 7) + df, r = (sq >> 3) + dr; on(f, r); f += df, r += dr) {
        add(from, 0, 8 * r + f);
        if (has(lo, hi, 8 * r + f)) break;
      }
    }
  };
  let at = 0;
  for (const [data, magic, steps, open] of [[rookData, ROOK_MAGIC, ROOK_STEPS, rookOpen], [bishopData, BISHOP_MAGIC, BISHOP_STEPS, bishopOpen]] as const) {
    for (let sq = 0; sq < 64; sq++) {
      let maskLo = 0, maskHi = 0, lo = 0, hi = 0;
      for (const [df, dr] of steps)   // the squares whose men can stop it: all but the last on each side
        for (let f = (sq & 7) + df, r = (sq >> 3) + dr; on(f + df, r + dr); f += df, r += dr)
          if (r < 4) maskLo |= 1 << 8 * r + f; else maskHi |= 1 << 8 * r + f;
      rays(sq, steps, 0, 0);
      open[2 * sq] = from[0];
      open[2 * sq + 1] = from[1];
      const bits = magic[3 * sq + 2];
      data.set([maskLo, maskHi, magic[3 * sq], magic[3 * sq + 1], 32 - bits, at], 8 * sq);
      do {
        rays(sq, steps, lo, hi);
        const i = data === rookData ? rookAt(sq, lo, hi) : bishopAt(sq, lo, hi);
        if ((sliderFrom[i] | sliderFrom[i + 1]) !== 0 && (sliderFrom[i] !== from[0] || sliderFrom[i + 1] !== from[1])) throw new Error('a magic number is wrong');
        sliderFrom[i] = from[0];
        sliderFrom[i + 1] = from[1];
        lo = (lo - maskLo) & maskLo;   // the next set of men on the mask
        if (lo === 0) hi = (hi - maskHi) & maskHi;
      } while ((lo | hi) !== 0);
      at += 2 << bits;
    }
  }
  for (let a = 0; a < 64; a++) {
    for (let b = 0; b < 64; b++) {
      for (const [steps, open] of [[ROOK_STEPS, rookOpen], [BISHOP_STEPS, bishopOpen]] as const) {
        if (!has(open[2 * a], open[2 * a + 1], b)) continue;
        const i = 2 * (a << 6 | b), aLo = a < 32 ? 1 << a : 0, aHi = a < 32 ? 0 : 1 << a, bLo = b < 32 ? 1 << b : 0, bHi = b < 32 ? 0 : 1 << b;
        rays(a, steps, bLo, bHi);
        const [lo, hi] = from;
        rays(b, steps, aLo, aHi);
        between[i] = lo & from[0];
        between[i + 1] = hi & from[1];
        lineOf[i] = (open[2 * a] & open[2 * b]) | aLo | bLo;
        lineOf[i + 1] = (open[2 * a + 1] & open[2 * b + 1]) | aHi | bHi;
      }
    }
  }
}
buildTables();

// ==== 3. The position ====

export class Position {
  readonly bb: Int32Array;
  side: number;
  enPassant: number;
  halfmove: number;
  castling: number;
  readonly board: Uint8Array;
  readonly rightsAt: Uint8Array;
  readonly castlingRook: Uint8Array;
  constructor() {
    this.bb = new Int32Array(32);   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    this.side = 0;   // the side to move
    this.enPassant = 0;   // the en passant square, only while a legal capture onto it exists
    this.halfmove = 0;   // plies since the last capture or pawn move
    this.castling = 0;   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    this.board = new Uint8Array(64);   // the man on each square
    this.rightsAt = new Uint8Array(64);   // the rights lost when a man leaves or lands on a square
    this.castlingRook = new Uint8Array(4);   // the square of each right's rook
  }
}

function copyPosition(to: Position, from: Position): void {
  to.side = from.side;
  to.enPassant = from.enPassant;
  to.halfmove = from.halfmove;
  to.castling = from.castling;
  for (let i = 0; i < 16; i++) {
    const t43: number = i << 1;
    const t44: number = i << 1;
    to.bb[t43] = from.bb[t44];
    to.bb[t43 | 1] = from.bb[t44 | 1];
  }
  for (let i = 0; i < 64; i++) {
    to.board[i] = from.board[i];
  }
  for (let i = 0; i < 64; i++) {
    to.rightsAt[i] = from.rightsAt[i];
  }
  for (let i = 0; i < 4; i++) {
    to.castlingRook[i] = from.castlingRook[i];
  }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
function attackedBy(p: Position, sq: number, by: number, occLo: number, occHi: number): boolean {
  let t47: number, t48: number, t58: number, t60: number;
  if (by === WHITE) {
    const t45: number = sq << 1;
    t47 = blackPawnFrom[t45];
    t48 = blackPawnFrom[t45 | 1];
  } else {
    const t46: number = sq << 1;
    t47 = whitePawnFrom[t46];
    t48 = whitePawnFrom[t46 | 1];
  }
  const pawnLo = t47;
  const pawnHi = t48;
  const t49: number = (by | PAWN) << 1;
  if (((pawnLo & p.bb[t49]) | (pawnHi & p.bb[t49 | 1])) !== 0) {
    return true;
  }
  const t50: number = sq << 1;
  const t51: number = (by | KNIGHT) << 1;
  if (((knightFrom[t50] & p.bb[t51]) | (knightFrom[t50 | 1] & p.bb[t51 | 1])) !== 0) {
    return true;
  }
  const t52: number = sq << 1;
  const t53: number = (by | KING) << 1;
  if (((kingFrom[t52] & p.bb[t53]) | (kingFrom[t52 | 1] & p.bb[t53 | 1])) !== 0) {
    return true;
  }
  const t54: number = (by | QUEEN) << 1;
  const queensLo = p.bb[t54];
  const queensHi = p.bb[t54 | 1];
  const t55: number = (by | ROOK) << 1;
  const rooksLo = p.bb[t55] | queensLo;
  const rooksHi = p.bb[t55 | 1] | queensHi;
  const t56: number = (by | BISHOP) << 1;
  const bishopsLo = p.bb[t56] | queensLo;
  const bishopsHi = p.bb[t56 | 1] | queensHi;
  const t57: number = sq << 1;
  if (((rookOpen[t57] & rooksLo) | (rookOpen[t57 | 1] & rooksHi)) !== 0 && (t58 = rookAt(sq, occLo, occHi), ((sliderFrom[t58] & rooksLo) | (sliderFrom[t58 + 1] & rooksHi)) !== 0)) {
    return true;
  }
  const t59: number = sq << 1;
  return ((bishopOpen[t59] & bishopsLo) | (bishopOpen[t59 | 1] & bishopsHi)) !== 0 && (t60 = bishopAt(sq, occLo, occHi), ((sliderFrom[t60] & bishopsLo) | (sliderFrom[t60 + 1] & bishopsHi)) !== 0);
}

// Is the side to move in check?
function inCheck(p: Position): boolean {
  const t61: number = (p.side | KING) << 1;
  return attackedBy(p, lsb(p.bb[t61], p.bb[t61 | 1]), p.side ^ WHITE, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
function attacksOf(bb: Int32Array, by: number, occLo: number, occHi: number): number {
  let t66: number, t67: number;
  if (by === WHITE) {
    const t62: number = (by | PAWN) << 1;
    const t63: number = bb[t62];
    const t6Lo: number = t63 << 8;
    const t6Hi: number = (bb[t62 | 1] << 8) | (t63 >>> 24);
    t66 = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f);
    t67 = ((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t64: number = (by | PAWN) << 1;
    const t65: number = bb[t64 | 1];
    const t7Lo: number = (bb[t64] >>> 8) | (t65 << 24);
    const t7Hi: number = t65 >>> 8;
    t66 = ((t7Lo << 1) & -0x01010102) | ((t7Lo >>> 1) & 0x7f7f7f7f);
    t67 = ((t7Hi << 1) & -0x01010102) | ((t7Hi >>> 1) & 0x7f7f7f7f);
  }
  const t68: number = (by | KING) << 1;
  const t69: number = lsb(bb[t68], bb[t68 | 1]) << 1;
  let aLo: number = t66 | kingFrom[t69];
  let aHi: number = t67 | kingFrom[t69 | 1];
  const t70: number = (by | KNIGHT) << 1;
  const nLo = bb[t70];
  const nHi = bb[t70 | 1];
  if ((nLo | nHi) !== 0) {
    const oneLo = ((nLo << 1) & -0x01010102) | ((nLo >>> 1) & 0x7f7f7f7f);
    const oneHi = ((nHi << 1) & -0x01010102) | ((nHi >>> 1) & 0x7f7f7f7f);
    const twoLo = ((nLo << 2) & -0x03030304) | ((nLo >>> 2) & 0x3f3f3f3f);
    const twoHi = ((nHi << 2) & -0x03030304) | ((nHi >>> 2) & 0x3f3f3f3f);
    aLo |= (oneLo << 16) | (oneLo >>> 16) | (oneHi << 16) | (twoLo << 8) | (twoLo >>> 8) | (twoHi << 24);
    aHi |= (oneHi << 16) | (oneLo >>> 16) | (oneHi >>> 16) | (twoHi << 8) | (twoLo >>> 24) | (twoHi >>> 8);
  }
  const t71: number = (by | ROOK) << 1;
  const t72: number = (by | QUEEN) << 1;
  let rLo: number = bb[t71] | bb[t72];
  let rHi: number = bb[t71 | 1] | bb[t72 | 1];
  while ((rLo | rHi) !== 0) {
    const t73: number = rookAt(lsb(rLo, rHi), occLo, occHi);
    aLo |= sliderFrom[t73];
    aHi |= sliderFrom[t73 + 1];
    if (rLo !== 0) rLo &= rLo - 1; else rHi &= rHi - 1;
  }
  const t74: number = (by | BISHOP) << 1;
  const t75: number = (by | QUEEN) << 1;
  let bLo: number = bb[t74] | bb[t75];
  let bHi: number = bb[t74 | 1] | bb[t75 | 1];
  while ((bLo | bHi) !== 0) {
    const t76: number = bishopAt(lsb(bLo, bHi), occLo, occHi);
    aLo |= sliderFrom[t76];
    aHi |= sliderFrom[t76 + 1];
    if (bLo !== 0) bLo &= bLo - 1; else bHi &= bHi - 1;
  }
  high = aHi;
  return aLo;
}

// Is the en passant capture from . to legal for the side to move? (The two pawns leave one rank at once.)
function enPassantLegal(p: Position, from: number, to: number): boolean {
  let t81: number, t82: number;
  const us = p.side;
  const them = us ^ WHITE;
  const t77: number = (us | KING) << 1;
  const king = lsb(p.bb[t77], p.bb[t77 | 1]);
  const t78: number = to ^ 8;
  const capturedLo = (1 << t78) & ((t78 >> 5) - 1);
  const capturedHi = (1 << t78) & -(t78 >> 5);
  const occLo = ((p.bb[16] | p.bb[0]) & ~((1 << from) & ((from >> 5) - 1)) & ~capturedLo) | ((1 << to) & ((to >> 5) - 1));
  const occHi = ((p.bb[17] | p.bb[1]) & ~((1 << from) & -(from >> 5)) & ~capturedHi) | ((1 << to) & -(to >> 5));
  if (us === WHITE) {
    const t79: number = king << 1;
    t81 = whitePawnFrom[t79];
    t82 = whitePawnFrom[t79 | 1];
  } else {
    const t80: number = king << 1;
    t81 = blackPawnFrom[t80];
    t82 = blackPawnFrom[t80 | 1];
  }
  const pawnLo = t81;
  const pawnHi = t82;
  const t83: number = (them | PAWN) << 1;
  if (((pawnLo & p.bb[t83] & ~capturedLo) | (pawnHi & p.bb[t83 | 1] & ~capturedHi)) !== 0) {
    return false;
  }
  const t84: number = king << 1;
  const t85: number = (them | KNIGHT) << 1;
  if (((knightFrom[t84] & p.bb[t85]) | (knightFrom[t84 | 1] & p.bb[t85 | 1])) !== 0) {
    return false;
  }
  const t86: number = (them | QUEEN) << 1;
  const queensLo = p.bb[t86];
  const queensHi = p.bb[t86 | 1];
  const t87: number = rookAt(king, occLo, occHi);
  const t88: number = (them | ROOK) << 1;
  if (((sliderFrom[t87] & (p.bb[t88] | queensLo)) | (sliderFrom[t87 + 1] & (p.bb[t88 | 1] | queensHi))) !== 0) {
    return false;
  }
  const t89: number = bishopAt(king, occLo, occHi);
  const t90: number = (them | BISHOP) << 1;
  return ((sliderFrom[t89] & (p.bb[t90] | queensLo)) | (sliderFrom[t89 + 1] & (p.bb[t90 | 1] | queensHi))) === 0;
}

// Can a pawn of the side to move legally capture onto sq en passant?
function canCaptureEnPassant(p: Position, sq: number): boolean {
  let t93: number, t94: number;
  if (p.side === WHITE) {
    const t91: number = sq << 1;
    t93 = blackPawnFrom[t91];
    t94 = blackPawnFrom[t91 | 1];
  } else {
    const t92: number = sq << 1;
    t93 = whitePawnFrom[t92];
    t94 = whitePawnFrom[t92 | 1];
  }
  const t95: number = (p.side | PAWN) << 1;
  let wLo: number = t93 & p.bb[t95];
  let wHi: number = t94 & p.bb[t95 | 1];
  while ((wLo | wHi) !== 0) {
    if (enPassantLegal(p, lsb(wLo, wHi), sq)) {
      return true;
    }
    if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
  }
  return false;
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
class Context {
  king: number;
  checks: number;
  evadeLo: number;
  evadeHi: number;
  pinnedLo: number;
  pinnedHi: number;
  constructor() {
    this.king = 0;
    this.checks = 0;
    this.evadeLo = 0;
    this.evadeHi = 0;
    this.pinnedLo = 0;
    this.pinnedHi = 0;
  }
}

function look(p: Position, c: Context): void {
  let t102: number, t103: number, t112: number, t113: number, t114: number, t115: number;
  const us = p.side;
  const them = us ^ WHITE;
  const t96: number = (us | KING) << 1;
  const king = lsb(p.bb[t96], p.bb[t96 | 1]);
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t97: number = (them | QUEEN) << 1;
  const queensLo = p.bb[t97];
  const queensHi = p.bb[t97 | 1];
  const t98: number = (them | ROOK) << 1;
  const rooksLo = p.bb[t98] | queensLo;
  const rooksHi = p.bb[t98 | 1] | queensHi;
  const t99: number = (them | BISHOP) << 1;
  const bishopsLo = p.bb[t99] | queensLo;
  const bishopsHi = p.bb[t99 | 1] | queensHi;
  if (us === WHITE) {
    const t100: number = king << 1;
    t102 = whitePawnFrom[t100];
    t103 = whitePawnFrom[t100 | 1];
  } else {
    const t101: number = king << 1;
    t102 = blackPawnFrom[t101];
    t103 = blackPawnFrom[t101 | 1];
  }
  const pawnLo = t102;
  const pawnHi = t103;
  const t104: number = king << 1;
  const t105: number = (them | KNIGHT) << 1;
  const t106: number = (them | PAWN) << 1;
  let checkLo: number = (knightFrom[t104] & p.bb[t105]) | (pawnLo & p.bb[t106]);
  let checkHi: number = (knightFrom[t104 | 1] & p.bb[t105 | 1]) | (pawnHi & p.bb[t106 | 1]);
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t107: number = king << 1;
  const t108: number = king << 1;
  let snipersLo: number = (rookOpen[t107] & rooksLo) | (bishopOpen[t108] & bishopsLo);
  let snipersHi: number = (rookOpen[t107 | 1] & rooksHi) | (bishopOpen[t108 | 1] & bishopsHi);
  while ((snipersLo | snipersHi) !== 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
    const s = lsb(snipersLo, snipersHi);
    const t109: number = ((king << 6) | s) << 1;
    const onLineLo = between[t109] & occLo;
    const onLineHi = between[t109 | 1] & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) === 0) {
      checkLo |= (1 << s) & ((s >> 5) - 1);
      checkHi |= (1 << s) & -(s >> 5);
    } else if (!(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      const t110: number = us << 1;
      pinnedLo |= onLineLo & p.bb[t110];
      pinnedHi |= onLineHi & p.bb[t110 | 1];
    }
  }
  c.king = king;
  c.pinnedLo = pinnedLo;
  c.pinnedHi = pinnedHi;
  c.checks = (checkLo | checkHi) === 0 ? 0 : ((checkLo & (checkLo - 1)) | (checkLo !== 0 ? checkHi : checkHi & (checkHi - 1))) !== 0 ? 2 : 1;
  if ((checkLo | checkHi) === 0) {
    t114 = -1;
    t115 = -1;
  } else {
    if (((checkLo & (checkLo - 1)) | (checkLo !== 0 ? checkHi : checkHi & (checkHi - 1))) !== 0) {
      t112 = 0;
      t113 = 0;
    } else {
      const t111: number = ((king << 6) | lsb(checkLo, checkHi)) << 1;
      t112 = between[t111] | checkLo;
      t113 = between[t111 | 1] | checkHi;
    }
    t114 = t112;
    t115 = t113;
  }
  c.evadeLo = t114;
  c.evadeHi = t115;
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
function castlingOpen(occLo: number, occHi: number, king: number, rook: number): boolean {
  const rank = king & 56;
  const kingTo = rank | (rook > king ? 6 : 2);
  const rookTo = rank | (rook > king ? 5 : 3);
  const t116: number = ((king << 6) | kingTo) << 1;
  const t117: number = ((rook << 6) | rookTo) << 1;
  const wayLo = between[t116] | between[t117] | ((1 << kingTo) & ((kingTo >> 5) - 1)) | ((1 << rookTo) & ((rookTo >> 5) - 1));
  const wayHi = between[t116 | 1] | between[t117 | 1] | ((1 << kingTo) & -(kingTo >> 5)) | ((1 << rookTo) & -(rookTo >> 5));
  return ((wayLo & occLo & ~((1 << king) & ((king >> 5) - 1)) & ~((1 << rook) & ((rook >> 5) - 1))) | (wayHi & occHi & ~((1 << king) & -(king >> 5)) & ~((1 << rook) & -(rook >> 5)))) === 0;
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
function castlingSafe(p: Position, king: number, rook: number, attacksLo: number, attacksHi: number): boolean {
  const them = p.side ^ WHITE;
  const rank = king & 56;
  const kingTo = rank | (rook > king ? 6 : 2);
  const rookTo = rank | (rook > king ? 5 : 3);
  const t118: number = ((king << 6) | kingTo) << 1;
  if ((((between[t118] | ((1 << kingTo) & ((kingTo >> 5) - 1))) & attacksLo) | ((between[t118 | 1] | ((1 << kingTo) & -(kingTo >> 5))) & attacksHi)) !== 0) {
    return false;
  }
  // the rook may have stood in a rook's way
  const afterLo = ((p.bb[16] | p.bb[0]) & ~((1 << king) & ((king >> 5) - 1)) & ~((1 << rook) & ((rook >> 5) - 1))) | ((1 << kingTo) & ((kingTo >> 5) - 1)) | ((1 << rookTo) & ((rookTo >> 5) - 1));
  const afterHi = ((p.bb[17] | p.bb[1]) & ~((1 << king) & -(king >> 5)) & ~((1 << rook) & -(rook >> 5))) | ((1 << kingTo) & -(kingTo >> 5)) | ((1 << rookTo) & -(rookTo >> 5));
  const t119: number = rookAt(kingTo, afterLo, afterHi);
  const t120: number = (them | ROOK) << 1;
  const t121: number = (them | QUEEN) << 1;
  return ((sliderFrom[t119] & (p.bb[t120] | p.bb[t121])) | (sliderFrom[t119 + 1] & (p.bb[t120 | 1] | p.bb[t121 | 1]))) === 0;
}

// The legal targets of the king of the side to move: its steps and its castlings.
function kingTargets(p: Position, c: Context): number {
  const us = p.side;
  const king = c.king;
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t122: number = king << 1;
  const t123: number = us << 1;
  let targetsLo: number = kingFrom[t122] & ~p.bb[t123];
  let targetsHi: number = kingFrom[t122 | 1] & ~p.bb[t123 | 1];
  let castlesLo: number = 0;
  let castlesHi: number = 0;
  if (p.castling !== 0 && c.checks === 0) {
    const first = us === WHITE ? 0 : 2;
    for (let i = first; i < first + 2; i++) {
      if (((p.castling >> i) & 1) !== 0 && castlingOpen(occLo, occHi, king, p.castlingRook[i])) {
        const t124: number = p.castlingRook[i];
        castlesLo |= (1 << t124) & ((t124 >> 5) - 1);
        castlesHi |= (1 << t124) & -(t124 >> 5);
      }
    }
  }
  if ((targetsLo | castlesLo | targetsHi | castlesHi) === 0) {
    high = 0;
    return 0;
  }
  const attacksLo = attacksOf(p.bb, us ^ WHITE, occLo & ~((1 << king) & ((king >> 5) - 1)), occHi & ~((1 << king) & -(king >> 5))), attacksHi = high;
  targetsLo &= ~attacksLo;
  targetsHi &= ~attacksHi;
  while ((castlesLo | castlesHi) !== 0) {
    const rook = lsb(castlesLo, castlesHi);
    if (castlesLo !== 0) castlesLo &= castlesLo - 1; else castlesHi &= castlesHi - 1;
    if (castlingSafe(p, king, rook, attacksLo, attacksHi)) {
      targetsLo |= (1 << rook) & ((rook >> 5) - 1);
      targetsHi |= (1 << rook) & -(rook >> 5);
    }
  }
  high = targetsHi;
  return targetsLo;
}

// The legal targets of the man on from, a man of the side to move.
function targetsOf(p: Position, from: number, c: Context): number {
  let t132: number, t133: number, t136: number, t137: number, t140: number, t141: number;
  const kind = p.board[from] & 7;
  const us = p.side;
  if (kind === KING) {
    const t127 = kingTargets(p, c), t128 = high;
    high = t128;
    return t127;
  }
  let allowedLo: number = c.evadeLo;
  let allowedHi: number = c.evadeHi;
  if (((c.pinnedLo & (1 << from) & ((from >> 5) - 1)) | (c.pinnedHi & (1 << from) & -(from >> 5))) !== 0) {
    const t129: number = ((c.king << 6) | from) << 1;
    allowedLo &= lineOf[t129];
    allowedHi &= lineOf[t129 | 1];
  }
  if (kind === PAWN) {
    const white = us === WHITE;
    const emptyLo = ~(p.bb[16] | p.bb[0]);
    const emptyHi = ~(p.bb[17] | p.bb[1]);
    if (white) {
      const t130: number = (1 << from) & ((from >> 5) - 1);
      t132 = t130 << 8;
      t133 = (((1 << from) & -(from >> 5)) << 8) | (t130 >>> 24);
    } else {
      const t131: number = (1 << from) & -(from >> 5);
      t132 = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t131 << 24);
      t133 = t131 >>> 8;
    }
    const oneLo = t132 & emptyLo;
    const oneHi = t133 & emptyHi;
    if (white) {
      const t134: number = oneLo & 0x00ff0000;
      t136 = t134 << 8;
      t137 = t134 >>> 24;
    } else {
      const t135: number = oneHi & 0x0000ff00;
      t136 = t135 << 24;
      t137 = t135 >>> 8;
    }
    const twoLo = t136 & emptyLo;
    const twoHi = t137 & emptyHi;
    if (white) {
      const t138: number = from << 1;
      t140 = whitePawnFrom[t138];
      t141 = whitePawnFrom[t138 | 1];
    } else {
      const t139: number = from << 1;
      t140 = blackPawnFrom[t139];
      t141 = blackPawnFrom[t139 | 1];
    }
    const hitsLo = t140;
    const hitsHi = t141;
    const t142: number = (us ^ WHITE) << 1;
    let targetsLo: number = (oneLo | twoLo | (hitsLo & p.bb[t142])) & allowedLo;
    let targetsHi: number = (oneHi | twoHi | (hitsHi & p.bb[t142 | 1])) & allowedHi;
    if (p.enPassant !== NO_SQUARE && ((hitsLo & (1 << p.enPassant) & ((p.enPassant >> 5) - 1)) | (hitsHi & (1 << p.enPassant) & -(p.enPassant >> 5))) !== 0 && enPassantLegal(p, from, p.enPassant)) {
      targetsLo |= (1 << p.enPassant) & ((p.enPassant >> 5) - 1);
      targetsHi |= (1 << p.enPassant) & -(p.enPassant >> 5);
    }
    high = targetsHi;
    return targetsLo;
  }
  const t143: number = us << 1;
  allowedLo &= ~p.bb[t143];
  allowedHi &= ~p.bb[t143 | 1];
  if (kind === KNIGHT) {
    const t144: number = from << 1;
    high = knightFrom[t144 | 1] & allowedHi;
    return knightFrom[t144] & allowedLo;
  }
  if (kind === BISHOP) {
    const t145: number = bishopAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
    high = sliderFrom[t145 + 1] & allowedHi;
    return sliderFrom[t145] & allowedLo;
  }
  if (kind === ROOK) {
    const t146: number = rookAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
    high = sliderFrom[t146 + 1] & allowedHi;
    return sliderFrom[t146] & allowedLo;
  }
  const t147: number = rookAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
  const t148: number = bishopAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
  high = (sliderFrom[t147 + 1] | sliderFrom[t148 + 1]) & allowedHi;
  return (sliderFrom[t147] | sliderFrom[t148]) & allowedLo;
}

// The flags of the move from . to of a man of this kind.
function flagsOf(p: Position, kind: number, from: number, to: number): number {
  let t149: number;
  if (kind === PAWN) {
    if (to === p.enPassant) {
      return FLAG_EN_PASSANT;
    }
    if (to === from + 16 || from === to + 16) {
      return FLAG_DOUBLE;
    }
    return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
  }
  if (kind === KING && (t149 = p.side << 1, ((p.bb[t149] & (1 << to) & ((to >> 5) - 1)) | (p.bb[t149 | 1] & (1 << to) & -(to >> 5))) !== 0)) {
    return FLAG_CASTLE;
  }
  return 0;
}

// The pawns of the side to move that no move is left to, pins and checks aside.
function stuckPawns(p: Position): number {
  let t151: number, t152: number;
  if (p.enPassant !== NO_SQUARE) {
    high = 0;
    return 0;
  }
  const emptyLo = ~(p.bb[16] | p.bb[0]);
  const emptyHi = ~(p.bb[17] | p.bb[1]);
  const t150: number = (p.side ^ WHITE) << 1;
  const enemiesLo = p.bb[t150];
  const enemiesHi = p.bb[t150 | 1];
  if (p.side === WHITE) {
    const t8Lo: number = (enemiesLo >>> 8) | (enemiesHi << 24);
    const t8Hi: number = enemiesHi >>> 8;
    t151 = (emptyLo >>> 8) | (emptyHi << 24) | ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f);
    t152 = (emptyHi >>> 8) | ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t9Lo: number = enemiesLo << 8;
    const t9Hi: number = (enemiesHi << 8) | (enemiesLo >>> 24);
    t151 = (emptyLo << 8) | ((t9Lo << 1) & -0x01010102) | ((t9Lo >>> 1) & 0x7f7f7f7f);
    t152 = (emptyHi << 8) | (emptyLo >>> 24) | ((t9Hi << 1) & -0x01010102) | ((t9Hi >>> 1) & 0x7f7f7f7f);
  }
  const freeLo = t151;
  const freeHi = t152;
  const t153: number = (p.side | PAWN) << 1;
  high = p.bb[t153 | 1] & ~freeHi;
  return p.bb[t153] & ~freeLo;
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
const WRITE_MOVES_C = new Context();
function writeMoves(p: Position, out: Int32Array, at: number): number {
  look(p, WRITE_MOVES_C);
  let n: number = at;
  const t154: number = p.side << 1;
  const t155 = stuckPawns(p), t156 = high;
  let ownLo: number = p.bb[t154] & ~t155;
  let ownHi: number = p.bb[t154 | 1] & ~t156;
  while ((ownLo | ownHi) !== 0) {
    const from = lsb(ownLo, ownHi);
    const kind = p.board[from] & 7;
    let targetsLo = targetsOf(p, from, WRITE_MOVES_C), targetsHi = high;
    if (ownLo !== 0) ownLo &= ownLo - 1; else ownHi &= ownHi - 1;
    while ((targetsLo | targetsHi) !== 0) {
      const to = lsb(targetsLo, targetsHi);
      if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      out[n] = from | (to << 6) | (flagsOf(p, kind, from, to) << 12);
      n++;
    }
  }
  return n - at;
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
export function legalMoves(p: Position, out: Int32Array): number {
  return writeMoves(p, out, 0);
}

// How many legal moves there are, each promotion counted.
const COUNT_MOVES_C = new Context();
function countMoves(p: Position): number {
  let t162: number, t163: number, t166: number, t167: number, t168: number, t169: number;
  look(p, COUNT_MOVES_C);
  let n: number = 0;
  const t159: number = p.side << 1;
  let ownLo: number = p.bb[t159];
  let ownHi: number = p.bb[t159 | 1];
  const t160: number = (p.side | PAWN) << 1;
  const pawnsLo = p.bb[t160] & ~COUNT_MOVES_C.pinnedLo;
  const pawnsHi = p.bb[t160 | 1] & ~COUNT_MOVES_C.pinnedHi;
  if (p.enPassant === NO_SQUARE) {   // the pawns that are not pinned, all at once
    const white = p.side === WHITE;
    const emptyLo = ~(p.bb[16] | p.bb[0]);
    const emptyHi = ~(p.bb[17] | p.bb[1]);
    const t161: number = (p.side ^ WHITE) << 1;
    const enemiesLo = p.bb[t161];
    const enemiesHi = p.bb[t161 | 1];
    const lastLo = white ? 0 : 0x000000ff;
    const lastHi = white ? -0x01000000 : 0;
    if (white) {
      t162 = pawnsLo << 8;
      t163 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t162 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t163 = pawnsHi >>> 8;
    }
    let oneLo: number = t162 & emptyLo;
    let oneHi: number = t163 & emptyHi;
    if (white) {
      const t164: number = oneLo & 0x00ff0000;
      t166 = t164 << 8;
      t167 = t164 >>> 24;
    } else {
      const t165: number = oneHi & 0x0000ff00;
      t166 = t165 << 24;
      t167 = t165 >>> 8;
    }
    const twoLo = t166 & emptyLo & COUNT_MOVES_C.evadeLo;
    const twoHi = t167 & emptyHi & COUNT_MOVES_C.evadeHi;
    if (white) {
      t168 = pawnsLo << 8;
      t169 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t168 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t169 = pawnsHi >>> 8;
    }
    const upLo = t168;
    const upHi = t169;
    const leftLo = (upLo >>> 1) & 0x7f7f7f7f & enemiesLo & COUNT_MOVES_C.evadeLo;
    const leftHi = (upHi >>> 1) & 0x7f7f7f7f & enemiesHi & COUNT_MOVES_C.evadeHi;
    const rightLo = (upLo << 1) & -0x01010102 & enemiesLo & COUNT_MOVES_C.evadeLo;
    const rightHi = (upHi << 1) & -0x01010102 & enemiesHi & COUNT_MOVES_C.evadeHi;
    oneLo &= COUNT_MOVES_C.evadeLo;
    oneHi &= COUNT_MOVES_C.evadeHi;
    n = count(oneLo, oneHi) + count(twoLo, twoHi) + count(leftLo, leftHi) + count(rightLo, rightHi);
    if ((((oneLo | leftLo | rightLo) & lastLo) | ((oneHi | leftHi | rightHi) & lastHi)) !== 0) {
      n += 3 * (count(oneLo & lastLo, oneHi & lastHi) + count(leftLo & lastLo, leftHi & lastHi) + count(rightLo & lastLo, rightHi & lastHi));
    }
    ownLo &= ~pawnsLo;
    ownHi &= ~pawnsHi;
  }
  while ((ownLo | ownHi) !== 0) {
    const from = lsb(ownLo, ownHi);
    const targetsLo = targetsOf(p, from, COUNT_MOVES_C), targetsHi = high;
    if (ownLo !== 0) ownLo &= ownLo - 1; else ownHi &= ownHi - 1;
    n += count(targetsLo, targetsHi);
    if ((p.board[from] & 7) === PAWN) {
      n += 3 * count(targetsLo & 0x000000ff, targetsHi & -0x01000000);
    }
  }
  return n;
}

// How the side to move stands: PLAYING while it has a legal move.
const PLAYING = 0;
const STALEMATED = 1;
const MATED = 2;
const STANDING_C = new Context();
function standing(p: Position): number {
  let t174: number, t175: number;
  look(p, STANDING_C);
  const us = p.side;
  const t172: number = us << 1;
  const ownLo = p.bb[t172];
  const ownHi = p.bb[t172 | 1];
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  if (STANDING_C.checks === 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
    const freeLo = ~STANDING_C.pinnedLo;
    const freeHi = ~STANDING_C.pinnedHi;
    const t173: number = (us | PAWN) << 1;
    const pawnsLo = p.bb[t173] & freeLo;
    const pawnsHi = p.bb[t173 | 1] & freeHi;
    if (us === WHITE) {
      t174 = pawnsLo << 8;
      t175 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t174 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t175 = pawnsHi >>> 8;
    }
    if (((t174 & ~occLo) | (t175 & ~occHi)) !== 0) {
      return PLAYING;
    }
    const t176: number = (us | KNIGHT) << 1;
    let wLo: number = p.bb[t176] & freeLo;
    let wHi: number = p.bb[t176 | 1] & freeHi;
    while ((wLo | wHi) !== 0) {
      const t177: number = lsb(wLo, wHi) << 1;
      if (((knightFrom[t177] & ~ownLo) | (knightFrom[t177 | 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
    const t178: number = (us | BISHOP) << 1;
    const t179: number = (us | QUEEN) << 1;
    wLo = (p.bb[t178] | p.bb[t179]) & freeLo;
    wHi = (p.bb[t178 | 1] | p.bb[t179 | 1]) & freeHi;
    while ((wLo | wHi) !== 0) {
      const t180: number = bishopAt(lsb(wLo, wHi), occLo, occHi);
      if (((sliderFrom[t180] & ~ownLo) | (sliderFrom[t180 + 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
    const t181: number = (us | ROOK) << 1;
    const t182: number = (us | QUEEN) << 1;
    wLo = (p.bb[t181] | p.bb[t182]) & freeLo;
    wHi = (p.bb[t181 | 1] | p.bb[t182 | 1]) & freeHi;
    while ((wLo | wHi) !== 0) {
      const t183: number = rookAt(lsb(wLo, wHi), occLo, occHi);
      if (((sliderFrom[t183] & ~ownLo) | (sliderFrom[t183 + 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
  }
  const t184 = kingTargets(p, STANDING_C), t185 = high;
  if ((t184 | t185) !== 0) {
    return PLAYING;
  }
  if (STANDING_C.checks === 2 && p.enPassant === NO_SQUARE) {
    return MATED;
  }
  const t186 = stuckPawns(p), t187 = high;
  let restLo: number = ownLo & ~t186 & ~((1 << STANDING_C.king) & ((STANDING_C.king >> 5) - 1));
  let restHi: number = ownHi & ~t187 & ~((1 << STANDING_C.king) & -(STANDING_C.king >> 5));
  while ((restLo | restHi) !== 0) {
    const t188 = targetsOf(p, lsb(restLo, restHi), STANDING_C), t189 = high;
    if ((t188 | t189) !== 0) {
      return PLAYING;
    }
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
  }
  return STANDING_C.checks > 0 ? MATED : STALEMATED;
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
function make(p: Position, move: number, promotion: number): number {
  const from = move & 63;
  const to = (move >> 6) & 63;
  const flags = move >> 12;
  const us = p.side;
  const them = us ^ WHITE;
  const man = p.board[from];
  let captured: number = 0;
  const castling = p.castling;
  const halfmove = p.halfmove;
  const enPassant = p.enPassant;
  const fLo = (1 << from) & ((from >> 5) - 1);
  const fHi = (1 << from) & -(from >> 5);
  const tLo = (1 << to) & ((to >> 5) - 1);
  const tHi = (1 << to) & -(to >> 5);
  if ((flags & FLAG_CASTLE) !== 0) {
    const rook = us | ROOK;
    const rank = from & 56;
    const kingTo = rank | (to > from ? 6 : 2);
    const rookTo = rank | (to > from ? 5 : 3);
    const t190: number = man << 1;
    p.bb[t190] ^= fLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1));
    p.bb[t190 | 1] ^= fHi ^ ((1 << kingTo) & -(kingTo >> 5));
    const t191: number = rook << 1;
    p.bb[t191] ^= tLo ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t191 | 1] ^= tHi ^ ((1 << rookTo) & -(rookTo >> 5));
    const t192: number = us << 1;
    p.bb[t192] ^= fLo ^ tLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1)) ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t192 | 1] ^= fHi ^ tHi ^ ((1 << kingTo) & -(kingTo >> 5)) ^ ((1 << rookTo) & -(rookTo >> 5));
    p.board[from] = 0;
    p.board[to] = 0;
    p.board[kingTo] = man;
    p.board[rookTo] = rook;
    p.halfmove = halfmove + 1;
  } else {
    captured = p.board[to];
    if (captured !== 0) {
      const t193: number = captured << 1;
      p.bb[t193] ^= tLo;
      p.bb[t193 | 1] ^= tHi;
      const t194: number = them << 1;
      p.bb[t194] ^= tLo;
      p.bb[t194 | 1] ^= tHi;
    } else if ((flags & FLAG_EN_PASSANT) !== 0) {
      const t195: number = (them | PAWN) << 1;
      const t196: number = to ^ 8;
      p.bb[t195] ^= (1 << t196) & ((t196 >> 5) - 1);
      p.bb[t195 | 1] ^= (1 << t196) & -(t196 >> 5);
      const t197: number = them << 1;
      const t198: number = to ^ 8;
      p.bb[t197] ^= (1 << t198) & ((t198 >> 5) - 1);
      p.bb[t197 | 1] ^= (1 << t198) & -(t198 >> 5);
      p.board[to ^ 8] = 0;
    }
    const now = (flags & FLAG_PROMOTION) !== 0 ? us | promotion : man;
    const t199: number = man << 1;
    p.bb[t199] ^= fLo;
    p.bb[t199 | 1] ^= fHi;
    const t200: number = now << 1;
    p.bb[t200] ^= tLo;
    p.bb[t200 | 1] ^= tHi;
    const t201: number = us << 1;
    p.bb[t201] ^= fLo | tLo;
    p.bb[t201 | 1] ^= fHi | tHi;
    p.board[from] = 0;
    p.board[to] = now;
    p.halfmove = captured !== 0 || (man & 7) === PAWN ? 0 : halfmove + 1;
  }
  if (castling !== 0) {
    p.castling = castling & ~(p.rightsAt[from] | p.rightsAt[to]);
  }
  p.side = them;
  p.enPassant = NO_SQUARE;
  if ((flags & FLAG_DOUBLE) !== 0 && canCaptureEnPassant(p, (from + to) >> 1)) {
    p.enPassant = (from + to) >> 1;
  }
  const t202: number = enPassant + 1;
  high = (t202 >>> 4) | (halfmove << 3);
  return move | (man << 16) | (captured << 20) | (castling << 24) | (t202 << 28);
}

// Takes back a move, from what make returned.
function unmake(p: Position, undoLo: number, undoHi: number): void {
  const low = undoLo & 0x0fffffff;
  const from = low & 63;
  const to = (low >> 6) & 63;
  const flags = (low >> 12) & 15;
  const man = (low >> 16) & 15;
  const captured = (low >> 20) & 15;
  const them = p.side;
  const us = them ^ WHITE;
  const fLo = (1 << from) & ((from >> 5) - 1);
  const fHi = (1 << from) & -(from >> 5);
  const tLo = (1 << to) & ((to >> 5) - 1);
  const tHi = (1 << to) & -(to >> 5);
  if ((flags & FLAG_CASTLE) !== 0) {
    const rook = us | ROOK;
    const rank = from & 56;
    const kingTo = rank | (to > from ? 6 : 2);
    const rookTo = rank | (to > from ? 5 : 3);
    const t203: number = man << 1;
    p.bb[t203] ^= fLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1));
    p.bb[t203 | 1] ^= fHi ^ ((1 << kingTo) & -(kingTo >> 5));
    const t204: number = rook << 1;
    p.bb[t204] ^= tLo ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t204 | 1] ^= tHi ^ ((1 << rookTo) & -(rookTo >> 5));
    const t205: number = us << 1;
    p.bb[t205] ^= fLo ^ tLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1)) ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t205 | 1] ^= fHi ^ tHi ^ ((1 << kingTo) & -(kingTo >> 5)) ^ ((1 << rookTo) & -(rookTo >> 5));
    p.board[kingTo] = 0;
    p.board[rookTo] = 0;
    p.board[from] = man;
    p.board[to] = rook;
  } else {
    const t206: number = p.board[to] << 1;
    p.bb[t206] ^= tLo;
    p.bb[t206 | 1] ^= tHi;
    const t207: number = man << 1;
    p.bb[t207] ^= fLo;
    p.bb[t207 | 1] ^= fHi;
    const t208: number = us << 1;
    p.bb[t208] ^= fLo | tLo;
    p.bb[t208 | 1] ^= fHi | tHi;
    p.board[from] = man;
    p.board[to] = captured;
    if (captured !== 0) {
      const t209: number = captured << 1;
      p.bb[t209] ^= tLo;
      p.bb[t209 | 1] ^= tHi;
      const t210: number = them << 1;
      p.bb[t210] ^= tLo;
      p.bb[t210 | 1] ^= tHi;
    } else if ((flags & FLAG_EN_PASSANT) !== 0) {
      const t211: number = (them | PAWN) << 1;
      const t212: number = to ^ 8;
      p.bb[t211] ^= (1 << t212) & ((t212 >> 5) - 1);
      p.bb[t211 | 1] ^= (1 << t212) & -(t212 >> 5);
      const t213: number = them << 1;
      const t214: number = to ^ 8;
      p.bb[t213] ^= (1 << t214) & ((t214 >> 5) - 1);
      p.bb[t213 | 1] ^= (1 << t214) & -(t214 >> 5);
      p.board[to ^ 8] = them | PAWN;
    }
  }
  p.side = us;
  p.castling = (low >> 24) & 15;
  p.enPassant = (((undoLo >>> 28) | (undoHi << 4)) & 0x0000007f) - 1;
  p.halfmove = undoHi >>> 3;
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
/* The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on. */
function linesOf(p: Position, depth: number, moves: Int32Array, at: number): number {
  if (depth === 1) return countMoves(p);
  const end = at + writeMoves(p, moves, at);
  let lines = 0;
  for (let i = at; i < end; i++) {
    const choices = (moves[i] >> 12 & FLAG_PROMOTION) !== 0 ? 4 : 1;
    for (let c = 0; c < choices; c++) {
      const undoLo = make(p, moves[i], PROMOTIONS[c]), undoHi = high;
      lines += linesOf(p, depth - 1, moves, at + MAX_MOVES);
      unmake(p, undoLo, undoHi);
    }
  }
  return lines;
}

export function perft(p: Position, depth: number): number { return depth <= 0 ? 1 : linesOf(p, depth, new Int32Array(MAX_MOVES * depth), 0); }

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
const WORDS = 4;
function writeCode(p: Position, out: Int32Array, at: number): void {
  let t220: number, t221: number;
  const b = p.bb;
  const pawnsLo = b[2] | b[18];
  const pawnsHi = b[3] | b[19];
  const kingsLo = b[4] | b[20];
  const kingsHi = b[5] | b[21];
  const queensLo = b[6] | b[22];
  const queensHi = b[7] | b[23];
  const knightsLo = b[8] | b[24];
  const knightsHi = b[9] | b[25];
  const rooksLo = b[10] | b[26];
  const rooksHi = b[11] | b[27];
  const bishopsLo = b[12] | b[28];
  const bishopsHi = b[13] | b[29];
  let middleLo: number = kingsLo | queensLo | bishopsLo;
  let middleHi: number = kingsHi | queensHi | bishopsHi;
  let lastLo: number = b[16];
  let lastHi: number = b[17];
  if (p.castling !== 0) {
    for (let i = 0; i < 4; i++) {
      if (((p.castling >> i) & 1) !== 0) {
        const t215: number = p.castlingRook[i];
        middleLo |= (1 << t215) & ((t215 >> 5) - 1);
        middleHi |= (1 << t215) & -(t215 >> 5);
      }
    }
  }
  if (p.enPassant !== NO_SQUARE) {
    lastLo |= (1 << p.enPassant) & ((p.enPassant >> 5) - 1);
    lastHi |= (1 << p.enPassant) & -(p.enPassant >> 5);
  }
  const t216: number = at << 1;
  out[t216] = pawnsLo | queensLo | rooksLo;
  out[t216 | 1] = pawnsHi | queensHi | rooksHi;
  const t217: number = (at + 1) << 1;
  out[t217] = middleLo;
  out[t217 | 1] = middleHi;
  const t218: number = (at + 2) << 1;
  out[t218] = knightsLo | rooksLo | bishopsLo;
  out[t218 | 1] = knightsHi | rooksHi | bishopsHi;
  const t219: number = (at + 3) << 1;
  if (p.side === WHITE) {
    t220 = lastLo;
    t221 = lastHi;
  } else {
    t220 = ~lastLo;
    t221 = ~lastHi;
  }
  out[t219] = t220;
  out[t219 | 1] = t221;
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
const SLOT = 5;
const FIRST_BITS = 8;
export class PositionSet {
  slots: Int32Array;
  spare: Int32Array;
  bits: number;
  room: number;
  spareRoom: number;
  generation: number;
  used: number;
  constructor() {
    this.slots = new Int32Array(0);   // 1 << bits slots, with room for 1 << room
    this.spare = new Int32Array(0);   // the table before the last growth, for the next one
    this.bits = 0;
    this.room = 0;
    this.spareRoom = 0;
    this.generation = 0;
    this.used = 0;
  }
}

function setStart(s: PositionSet): void {
  s.bits = FIRST_BITS;
  s.room = FIRST_BITS;
  s.generation = 1;
  s.used = 0;
  s.spareRoom = 0;
  s.slots = new Int32Array(2 * SLOT << FIRST_BITS);
  s.spare = new Int32Array(2 * SLOT);
}
function setClear(s: PositionSet): void {
  while (s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits)) {
    s.bits--;   // as large as the last search needed
  }
  if (s.generation > 2147483392) {
    s.generation = 0;
    for (let i = 0; i < (SLOT << s.room); i++) {
      const t222: number = i << 1;
      s.slots[t222] = 0;
      s.slots[t222 | 1] = 0;
    }
    for (let i = 0; i < (SLOT << s.spareRoom); i++) {
      const t223: number = i << 1;
      s.spare[t223] = 0;
      s.spare[t223 | 1] = 0;
    }
  }
  s.generation++;
  s.used = 0;
}

// Where in a table of 1 << bits slots the search for a code begins.
function codeHash(aLo: number, aHi: number, bLo: number, bHi: number, cLo: number, cHi: number, dLo: number, dHi: number, bits: number): number {
  let h = Math.imul(aLo, 0x9e3779b1) ^ Math.imul(aHi, 0x85ebca77) ^ Math.imul(bLo, 0xc2b2ae3d) ^ Math.imul(bHi, 0x27d4eb2f) ^
          Math.imul(cLo, 0x165667b1) ^ Math.imul(cHi, 0xd3a2646d) ^ Math.imul(dLo, 0xfd7046c5) ^ Math.imul(dHi, 0xb55a4f09);
  h ^= h >>> 15;
  return Math.imul(h, 0x85ebca6b) >>> (32 - bits);
}

// The slot of the code k[at..]: its own, or the free one where it goes.
function setFind(s: PositionSet, k: Int32Array, at: number): number {
  let t231: number, t232: number, t233: number, t230: number, t228: number, t229: number;
  const t224: number = at << 1;
  const aLo = k[t224];
  const aHi = k[t224 | 1];
  const t225: number = (at + 1) << 1;
  const bLo = k[t225];
  const bHi = k[t225 | 1];
  const t226: number = (at + 2) << 1;
  const cLo = k[t226];
  const cHi = k[t226 | 1];
  const t227: number = (at + 3) << 1;
  const dLo = k[t227];
  const dHi = k[t227 | 1];
  let slot: number = codeHash(aLo, aHi, bLo, bHi, cLo, cHi, dLo, dHi, s.bits);
  const last = (1 << s.bits) - 1;
  let i: number = SLOT * slot;
  while ((t228 = i << 1, t229 = s.slots[t228 | 1], ((s.slots[t228] >>> 16) | (t229 << 16)) === s.generation && (t230 = (i + 1) << 1, s.slots[t230] !== aLo || s.slots[t230 | 1] !== aHi || (t231 = (i + 2) << 1, s.slots[t231] !== bLo || s.slots[t231 | 1] !== bHi) || (t232 = (i + 3) << 1, s.slots[t232] !== cLo || s.slots[t232 | 1] !== cHi) || (t233 = (i + 4) << 1, s.slots[t233] !== dLo || s.slots[t233 | 1] !== dHi)))) {
    slot = (slot + 1) & last;
    i = SLOT * slot;
  }
  return i;
}

// Twice the slots: the positions move into the other table, under a new generation.
function setGrow(s: PositionSet): void {
  const old = s.slots;
  const size = 1 << s.bits;
  const before = s.generation;
  const room = s.room;
  s.bits++;
  if (s.spareRoom < s.bits) {
    s.spare = new Int32Array(2 * (SLOT << s.bits));
    s.spareRoom = s.bits;
  }
  s.slots = s.spare;
  s.room = s.spareRoom;
  s.spare = old;
  s.spareRoom = room;
  s.generation++;
  for (let i = 0; i < SLOT * size; i += 5) {
    const t234: number = i << 1;
    const t235: number = old[t234 | 1];
    if (((old[t234] >>> 16) | (t235 << 16)) !== before) {
      continue;
    }
    const to = setFind(s, old, i + 1);
    const t236: number = to << 1;
    const t237: number = s.generation;
    const t238: number = i << 1;
    s.slots[t236] = (t237 << 16) | (old[t238] & 0x0000ffff);
    s.slots[t236 | 1] = t237 >>> 16;
    for (let j = 1; j < SLOT; j++) {
      const t239: number = (to + j) << 1;
      const t240: number = (i + j) << 1;
      s.slots[t239] = old[t240];
      s.slots[t239 | 1] = old[t240 | 1];
    }
  }
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
function setPut(s: PositionSet, k: Int32Array, at: number, tag: number): number {
  const i = setFind(s, k, at);
  const t241: number = i << 1;
  const t242: number = s.slots[t241 | 1];
  if (((s.slots[t241] >>> 16) | (t242 << 16)) === s.generation) {
    const t243: number = i << 1;
    return s.slots[t243] & 0x0000ffff;
  }
  const t244: number = i << 1;
  const t245: number = s.generation;
  s.slots[t244] = (t245 << 16) | tag;
  s.slots[t244 | 1] = t245 >>> 16;
  for (let j = 0; j < WORDS; j++) {
    const t246: number = (i + 1 + j) << 1;
    const t247: number = (at + j) << 1;
    s.slots[t246] = k[t247];
    s.slots[t246 | 1] = k[t247 | 1];
  }
  s.used++;
  if (10 * s.used > (7 << s.bits)) {
    setGrow(s);
  }
  return -1;
}

// A new tag for a code of the set.
function setTag(s: PositionSet, k: Int32Array, at: number, tag: number): void {
  const i = setFind(s, k, at);
  const t248: number = i << 1;
  const t249: number = s.generation;
  s.slots[t248] = (t249 << 16) | tag;
  s.slots[t248 | 1] = t249 >>> 16;
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE = 1;
const ASK_BLACK = 2;

// The material test: has the mater of `flagged` too little material to mate at all?
function materialTest(p: Position, flagged: number): boolean {
  let t257: number;
  const mater = flagged ^ WHITE;
  const t250: number = (mater | ROOK) << 1;
  const t251: number = (mater | QUEEN) << 1;
  if ((p.bb[t250] | p.bb[t251] | p.bb[t250 | 1] | p.bb[t251 | 1]) !== 0) {
    return false;
  }
  const t252: number = (mater | KNIGHT) << 1;
  const knightsLo = p.bb[t252];
  const knightsHi = p.bb[t252 | 1];
  const t253: number = (mater | BISHOP) << 1;
  const bishopsLo = p.bb[t253];
  const bishopsHi = p.bb[t253 | 1];
  if ((knightsLo | bishopsLo | knightsHi | bishopsHi) === 0) {
    const t254: number = (mater | PAWN) << 1;
    return (p.bb[t254] | p.bb[t254 | 1]) === 0;
  }
  if ((p.bb[18] | p.bb[2] | p.bb[19] | p.bb[3]) !== 0) {
    return false;
  }
  const t255: number = (flagged | KNIGHT) << 1;
  const ownKnightsLo = p.bb[t255];
  const ownKnightsHi = p.bb[t255 | 1];
  const t256: number = (flagged | BISHOP) << 1;
  const ownBishopsLo = p.bb[t256];
  const ownBishopsHi = p.bb[t256 | 1];
  if ((knightsLo | knightsHi) !== 0) {
    return (bishopsLo | bishopsHi) === 0 && !(((knightsLo & (knightsLo - 1)) | (knightsLo !== 0 ? knightsHi : knightsHi & (knightsHi - 1))) !== 0) && (t257 = (flagged | ROOK) << 1, (ownKnightsLo | ownBishopsLo | p.bb[t257] | ownKnightsHi | ownBishopsHi | p.bb[t257 | 1]) === 0);
  }
  const dark = ((bishopsLo & -0x55aa55ab) | (bishopsHi & -0x55aa55ab)) !== 0;
  const light = ((bishopsLo & 0x55aa55aa) | (bishopsHi & 0x55aa55aa)) !== 0;
  if (dark && light) {
    return false;
  }
  return (ownKnightsLo | (ownBishopsLo & (dark ? 0x55aa55aa : -0x55aa55ab)) | ownKnightsHi | (ownBishopsHi & (dark ? 0x55aa55aa : -0x55aa55ab))) === 0;
}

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

// The king's reach from k through the squares of m.
function fillKing(kLo: number, kHi: number, mLo: number, mHi: number): number {
  const notALo = mLo & -0x01010102;
  const notAHi = mHi & -0x01010102;
  const notHLo = mLo & 0x7f7f7f7f;
  const notHHi = mHi & 0x7f7f7f7f;
  let lastLo: number = 0;
  let lastHi: number = 0;
  let wLo: number = kLo;
  let wHi: number = kHi;
  while (wLo !== lastLo || wHi !== lastHi) {
    const vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
    const vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
    lastLo = wLo;
    lastHi = wHi;
    wLo |= (vLo & mLo) | ((vLo << 1) & notALo) | (((vLo >>> 1) | (vHi << 31)) & notHLo);
    wHi |= (vHi & mHi) | (((vHi << 1) | (vLo >>> 31)) & notAHi) | ((vHi >>> 1) & notHHi);
  }
  high = wHi;
  return wLo;
}

// The bishops' reach from b through the squares of m.
function fillBishops(bLo: number, bHi: number, mLo: number, mHi: number): number {
  let lastLo: number = 0;
  let lastHi: number = 0;
  let wLo: number = bLo;
  let wHi: number = bHi;
  while (wLo !== lastLo || wHi !== lastHi) {
    lastLo = wLo;
    lastHi = wHi;
    const t10Lo: number = (wLo << 8) | (wLo >>> 8) | (wHi << 24);
    const t10Hi: number = (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
    wLo |= (((t10Lo << 1) & -0x01010102) | ((t10Lo >>> 1) & 0x7f7f7f7f)) & mLo;
    wHi |= (((t10Hi << 1) & -0x01010102) | ((t10Hi >>> 1) & 0x7f7f7f7f)) & mHi;
  }
  high = wHi;
  return wLo;
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
function twinSquares(bLo: number, bHi: number): number {
  const darkLo = bLo & -0x55aa55ab;
  const darkHi = bHi & -0x55aa55ab;
  const lightLo = bLo & 0x55aa55aa;
  const lightHi = bHi & 0x55aa55aa;
  const t262: boolean = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
  const t263: boolean = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
  high = (t262 ? 0x55aa55aa : 0) | (t263 ? -0x55aa55ab : 0);
  return (t262 ? 0x55aa55aa : 0) | (t263 ? -0x55aa55ab : 0);
}

function takeCensus(b: Int32Array, c: Census): void {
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
  const t264 = twinSquares(c.wbLo, c.wbHi), t265 = high;
  c.wTwinLo = t264;
  c.wTwinHi = t265;
  const t266 = twinSquares(c.bbLo, c.bbHi), t267 = high;
  c.bTwinLo = t266;
  c.bTwinHi = t267;
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater?
function netLeaks(c: Census, s: Reach, flagged: number): boolean {
  let t268: number, t269: number;
  const white = flagged === WHITE;
  if (white) {
    const t11Lo: number = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
    const t11Hi: number = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
    const t12Lo: number = (s.bConeLo >>> 8) | (s.bConeHi << 24);
    const t12Hi: number = s.bConeHi >>> 8;
    t268 = ((t11Lo << 1) & -0x01010102) | ((t11Lo >>> 1) & 0x7f7f7f7f) | ((t12Lo << 1) & -0x01010102) | ((t12Lo >>> 1) & 0x7f7f7f7f);
    t269 = ((t11Hi << 1) & -0x01010102) | ((t11Hi >>> 1) & 0x7f7f7f7f) | ((t12Hi << 1) & -0x01010102) | ((t12Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t13Lo: number = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
    const t13Hi: number = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
    const t14Lo: number = s.wConeLo << 8;
    const t14Hi: number = (s.wConeHi << 8) | (s.wConeLo >>> 24);
    t268 = ((t13Lo << 1) & -0x01010102) | ((t13Lo >>> 1) & 0x7f7f7f7f) | ((t14Lo << 1) & -0x01010102) | ((t14Lo >>> 1) & 0x7f7f7f7f);
    t269 = ((t13Hi << 1) & -0x01010102) | ((t13Hi >>> 1) & 0x7f7f7f7f) | ((t14Hi << 1) & -0x01010102) | ((t14Hi >>> 1) & 0x7f7f7f7f);
  }
  const hitsLo = t268;
  const hitsHi = t269;
  const kingLo = white ? s.wKingLo : s.bKingLo;
  const kingHi = white ? s.wKingHi : s.bKingHi;
  const t270 = zone(white ? s.bKingLo : s.wKingLo, white ? s.bKingHi : s.wKingHi), t271 = high;
  const freeLo = ~((white ? s.wConeLo : s.bConeLo) | s.boxedLo | t270 | hitsLo);
  const freeHi = ~((white ? s.wConeHi : s.bConeHi) | s.boxedHi | t271 | hitsHi);
  const spareLo = freeLo & ~(white ? s.wBishLo : s.bBishLo);
  const spareHi = freeHi & ~(white ? s.wBishHi : s.bBishHi);
  const twoLo = ((freeLo << 8) | (freeLo >>> 8) | (freeHi << 24)) & (((freeLo << 1) & -0x01010102) | ((freeLo >>> 1) & 0x7f7f7f7f)) & ~(white ? c.wTwinLo : c.bTwinLo);
  const twoHi = ((freeHi << 8) | (freeLo >>> 24) | (freeHi >>> 8)) & (((freeHi << 1) & -0x01010102) | ((freeHi >>> 1) & 0x7f7f7f7f)) & ~(white ? c.wTwinHi : c.bTwinHi);
  return ((hitsLo & kingLo & ~(((spareLo << 1) & -0x01010102) | ((spareLo >>> 1) & 0x7f7f7f7f) | (spareLo << 8) | (spareLo >>> 8) | (spareHi << 24) | twoLo)) | (hitsHi & kingHi & ~(((spareHi << 1) & -0x01010102) | ((spareHi >>> 1) & 0x7f7f7f7f) | (spareHi << 8) | (spareLo >>> 24) | (spareHi >>> 8) | twoHi))) !== 0;
}

// Of the sides in ask, those whose king the net can catch.
function netLeaksTo(c: Census, s: Reach, ask: number): number {
  let leaks: number = 0;
  if ((ask & ASK_WHITE) !== 0 && netLeaks(c, s, WHITE)) {
    leaks |= ASK_WHITE;
  }
  if ((ask & ASK_BLACK) !== 0 && netLeaks(c, s, BLACK)) {
    leaks |= ASK_BLACK;
  }
  return leaks;
}

// Can a pawn promote, or a pawn capture a pawn?

// One pass of the lock detector: walls . fixed pawns . the kings' reaches . the squares they take on
// . walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
function lockLevel(c: Census, out: Reach): boolean {
  const wpLo = c.wpLo;
  const wpHi = c.wpHi;
  const bpLo = c.bpLo;
  const bpHi = c.bpHi;
  const t273 = fillNorth(wpLo, wpHi, ~(bpLo & ~c.wkLo), ~(bpHi & ~c.wkHi)), t274 = high;
  const t15Lo: number = t273;
  const t15Hi: number = t274;
  const t275 = fillSouth(bpLo, bpHi, ~(wpLo & ~c.bkLo), ~(wpHi & ~c.bkHi)), t276 = high;
  const t16Lo: number = t275;
  const t16Hi: number = t276;
  const t277: number = ((t15Lo << 1) & -0x01010102) | ((t15Lo >>> 1) & 0x7f7f7f7f);
  if (((t16Lo & 0x000000ff) | ((t277 << 8) & t16Lo) | (t15Hi & -0x01000000) | ((((((t15Hi << 1) & -0x01010102) | ((t15Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t277 >>> 24)) & t16Hi)) !== 0) {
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
    const t278: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t278 << 24));
    const wfHi = wFixedHi & wWallHi & (t278 >>> 8);
    const t279: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t279 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t279 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    const t17Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t17Hi: number = bfHi >>> 8;
    const wLo = fillKing(wKingLo, wKingHi, ~(wfLo | ((t17Lo << 1) & -0x01010102) | ((t17Lo >>> 1) & 0x7f7f7f7f)), ~(wfHi | ((t17Hi << 1) & -0x01010102) | ((t17Hi >>> 1) & 0x7f7f7f7f))), wHi = high;
    const t18Lo: number = wfLo << 8;
    const t18Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bLo = fillKing(bKingLo, bKingHi, ~(bfLo | ((t18Lo << 1) & -0x01010102) | ((t18Lo >>> 1) & 0x7f7f7f7f)), ~(bfHi | ((t18Hi << 1) & -0x01010102) | ((t18Hi >>> 1) & 0x7f7f7f7f))), bHi = high;
    const t19Lo: number = bTakeLo | bLo;
    const t19Hi: number = bTakeHi | bHi;
    const t284 = fillSouth(t19Lo & ~bWallLo, t19Hi & ~bWallHi, ~bWallLo, ~bWallHi), t285 = high;
    const btLo = t19Lo | (t284 >>> 8) | (t285 << 24);
    const btHi = t19Hi | (t285 >>> 8);
    const t20Lo: number = wTakeLo | wLo;
    const t20Hi: number = wTakeHi | wHi;
    const t286 = fillNorth(t20Lo & ~wWallLo, t20Hi & ~wWallHi, ~wWallLo, ~wWallHi), t287 = high;
    const wtLo = t20Lo | (t286 << 8);
    const wtHi = t20Hi | (t287 << 8) | (t286 >>> 24);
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
  const t292: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t292 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t292 >>> 24)) & bConeHi)) !== 0) {
    return false;
  }
  if ((wBishLo | bBishLo | wBishHi | bBishHi) !== 0) {
    const t293 = fillBishops(wBishLo, wBishHi, ~(wFixedLo | bFixedLo), ~(wFixedHi | bFixedHi)), t294 = high;
    wBishLo = t293;
    wBishHi = t294;
    const t295 = fillBishops(bBishLo, bBishHi, ~(wFixedLo | bFixedLo), ~(wFixedHi | bFixedHi)), t296 = high;
    bBishLo = t295;
    bBishHi = t296;
    const t21Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
    const t21Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t22Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t22Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t21Lo << 1) & -0x01010102) | ((t21Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t22Lo << 1) & -0x01010102) | ((t22Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t21Hi << 1) & -0x01010102) | ((t21Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t22Hi << 1) & -0x01010102) | ((t22Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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

// Of the sides in ask, those the lock detector proves. Kings, pawns and bishops only, no en passant
// square, no two bishops of one side on one colour.
const LOCK_TEST_C = new Census();
const LOCK_TEST_S = new Reach();
function lockTest(p: Position, ask: number): number {
  if (p.enPassant !== NO_SQUARE) {
    return 0;
  }
  const piecesLo = p.bb[24] | p.bb[26] | p.bb[22] | p.bb[8] | p.bb[10] | p.bb[6];
  const piecesHi = p.bb[25] | p.bb[27] | p.bb[23] | p.bb[9] | p.bb[11] | p.bb[7];
  if ((piecesLo | piecesHi) !== 0) {
    return 0;
  }
  takeCensus(p.bb, LOCK_TEST_C);
  if ((LOCK_TEST_C.wTwinLo | LOCK_TEST_C.bTwinLo | LOCK_TEST_C.wTwinHi | LOCK_TEST_C.bTwinHi) !== 0) {
    return 0;
  }
  if (!lockLevel(LOCK_TEST_C, LOCK_TEST_S)) {
    return 0;
  }
  return ask & ~netLeaksTo(LOCK_TEST_C, LOCK_TEST_S, ask);
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
const TEST_MATERIAL = 1;
const TEST_LOCK = 2;
const TEST_BOTH = 3;

// Of the sides in ask, those the static tests in `tests` prove.
function staticTests(p: Position, ask: number, tests: number): number {
  let proven: number = 0;
  if ((tests & TEST_MATERIAL) !== 0) {
    if ((ask & ASK_WHITE) !== 0 && materialTest(p, WHITE)) {
      proven |= ASK_WHITE;
    }
    if ((ask & ASK_BLACK) !== 0 && materialTest(p, BLACK)) {
      proven |= ASK_BLACK;
    }
  }
  if ((tests & TEST_LOCK) !== 0 && (ask & ~proven) !== 0) {
    proven |= lockTest(p, ask & ~proven);
  }
  return proven;
}

// Is the side to move in a pawn's check?

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const DOMINO_PLIES = 3;
const DOMINO_MOVES = 10;

// What a proof rests on, or why there is none.
export const MATERIAL = 0;
export const LOCK = 1;
export const DOMINO = 2;
export const STUCK = 3;
export const DEEP = 4;
export const RULES = 5;
export const MATE = 6;
export const HORIZON = 7;
export const BUDGET = 8;
export const NOTHING = 9;
export const REASON_NAMES: string[] = [
  "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
];

// The memory of the searches; one is enough for any number of them, one after another.
export class Search {
  position: Position;
  readonly code: Int32Array;
  seen: PositionSet;
  flagged: number;
  budget: number;
  failure: number;
  readonly budgets: Int32Array;
  readonly failures: Int32Array;
  dead: number;
  moves: number;
  constructor() {
    this.position = new Position();
    this.code = new Int32Array(8);   // of the position a search stands at
    this.seen = new PositionSet();
    this.flagged = 0;   // one side: the search's budget left and why it failed
    this.budget = 0;
    this.failure = 0;
    this.budgets = new Int32Array(2);   // both sides at once: the same for each, and the sides whose search failed
    this.failures = new Int32Array(2);
    this.dead = 0;
    this.moves = 0;   // the moves played for the last answer
  }
}

// The static tests that a move can change, asked after it while no en passant square stands.
function testsAfter(p: Position, checked: boolean, kind: number, to: number, flags: number): number {
  const capture = (p.board[to] !== 0 && (flags & FLAG_CASTLE) === 0) || (flags & FLAG_EN_PASSANT) !== 0;
  let tests: number = capture || (flags & FLAG_PROMOTION) !== 0 ? TEST_MATERIAL : 0;
  if (capture || kind === PAWN || p.enPassant !== NO_SQUARE || checked) {
    tests |= TEST_LOCK;
  }
  return tests;
}

function fails(s: Search, why: number): boolean {
  s.failure = why;
  return false;
}

function domino(s: Search, depth: number, tests: number): boolean {
  let t308: number, t309: number, t304: number, t305: number, t25Lo: number, t25Hi: number, t306: number;
  let t307: number, t26Lo: number, t26Hi: number, t310: number;
  const p = s.position;
  writeCode(p, s.code, 0);
  if (setPut(s.seen, s.code, 0, 0) >= 0) {
    return true;   // met before: looked at there
  }
  if (tests !== 0 && staticTests(p, s.flagged === WHITE ? ASK_WHITE : ASK_BLACK, tests) !== 0) {
    return true;
  }
  if (depth === 0) {
    const stands = standing(p);
    if (stands === PLAYING) {
      return fails(s, HORIZON);
    }
    return stands === MATED && p.side === s.flagged ? fails(s, MATE) : true;
  }
  const c = new Context();
  look(p, c);
  const checked = c.checks > 0 && ((p.side === WHITE ? (t304 = (p.side | KING) << 1, t305 = p.bb[t304], t25Lo = t305 << 8, t25Hi = (p.bb[t304 | 1] << 8) | (t305 >>> 24), t308 = ((t25Lo << 1) & -0x01010102) | ((t25Lo >>> 1) & 0x7f7f7f7f), t309 = ((t25Hi << 1) & -0x01010102) | ((t25Hi >>> 1) & 0x7f7f7f7f)) : (t306 = (p.side | KING) << 1, t307 = p.bb[t306 | 1], t26Lo = (p.bb[t306] >>> 8) | (t307 << 24), t26Hi = t307 >>> 8, t308 = ((t26Lo << 1) & -0x01010102) | ((t26Lo >>> 1) & 0x7f7f7f7f), t309 = ((t26Hi << 1) & -0x01010102) | ((t26Hi >>> 1) & 0x7f7f7f7f))), t310 = ((p.side ^ WHITE) | PAWN) << 1, ((t308 & p.bb[t310]) | (t309 & p.bb[t310 | 1])) !== 0);
  let any: boolean = false;
  const t311: number = p.side << 1;
  const t312 = stuckPawns(p), t313 = high;
  let ownLo: number = p.bb[t311] & ~t312;
  let ownHi: number = p.bb[t311 | 1] & ~t313;
  while ((ownLo | ownHi) !== 0) {
    const from = lsb(ownLo, ownHi);
    const kind = p.board[from] & 7;
    let targetsLo = targetsOf(p, from, c), targetsHi = high;
    if (ownLo !== 0) ownLo &= ownLo - 1; else ownHi &= ownHi - 1;
    if ((targetsLo | targetsHi) !== 0) {
      any = true;
    }
    while ((targetsLo | targetsHi) !== 0) {
      const to = lsb(targetsLo, targetsHi);
      const flags = flagsOf(p, kind, from, to);
      const choices = (flags & FLAG_PROMOTION) !== 0 ? 4 : 1;
      const next = testsAfter(p, checked, kind, to, flags);
      if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      for (let i = 0; i < choices; i++) {
        if (s.budget <= 0) {
          return fails(s, BUDGET);
        }
        s.budget--;
        const undoLo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]), undoHi = high;
        const ok = domino(s, depth - 1, p.enPassant === NO_SQUARE ? next : 0);
        unmake(p, undoLo, undoHi);
        if (!ok) {
          return false;
        }
      }
    }
  }
  return !any && p.side === s.flagged && c.checks > 0 ? fails(s, MATE) : true;
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
function run(s: Search, flagged: number, plies: number, budget: number): boolean {
  setClear(s.seen);
  s.flagged = flagged;
  s.budget = budget;
  s.failure = NOTHING;
  return domino(s, plies, 0);
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
function failBoth(s: Search, sides: number, why: number): void {
  const m = sides & ~s.dead;
  if ((m & ASK_WHITE) !== 0) {
    s.failures[0] = why;
  }
  if ((m & ASK_BLACK) !== 0) {
    s.failures[1] = why;
  }
  s.dead |= m;
}

// One more move for the sides in live: those that can pay for it.
function pay(s: Search, live: number): number {
  let spent: number = 0;
  for (let i = 0; i < 2; i++) {
    if (((live >> i) & 1) === 0) {
      continue;
    }
    if (s.budgets[i] <= 0) {
      spent |= 1 << i;
    } else {
      s.budgets[i]--;
    }
  }
  if (spent !== 0) {
    failBoth(s, spent, BUDGET);
  }
  return live & ~spent;
}

function dominoBoth(s: Search, depth: number, live: number, tests: number): void {
  let t322: number, t323: number, t318: number, t319: number, t27Lo: number, t27Hi: number, t320: number;
  let t321: number, t28Lo: number, t28Hi: number, t324: number;
  const p = s.position;
  writeCode(p, s.code, 0);
  const met = setPut(s.seen, s.code, 0, live);
  if (met >= 0) {
    live &= ~met;
    if (live === 0) {
      return;
    }
    setTag(s.seen, s.code, 0, met | live);
  }
  if (tests !== 0) {
    live &= ~staticTests(p, live, tests);
  }
  if (live === 0) {
    return;
  }
  const mated = p.side === WHITE ? ASK_WHITE : ASK_BLACK;
  if (depth === 0) {
    const stands = standing(p);
    if (stands === PLAYING) {
      failBoth(s, live, HORIZON);
    } else if (stands === MATED) {
      failBoth(s, live & mated, MATE);
    }
    return;
  }
  const c = new Context();
  look(p, c);
  const checked = c.checks > 0 && ((p.side === WHITE ? (t318 = (p.side | KING) << 1, t319 = p.bb[t318], t27Lo = t319 << 8, t27Hi = (p.bb[t318 | 1] << 8) | (t319 >>> 24), t322 = ((t27Lo << 1) & -0x01010102) | ((t27Lo >>> 1) & 0x7f7f7f7f), t323 = ((t27Hi << 1) & -0x01010102) | ((t27Hi >>> 1) & 0x7f7f7f7f)) : (t320 = (p.side | KING) << 1, t321 = p.bb[t320 | 1], t28Lo = (p.bb[t320] >>> 8) | (t321 << 24), t28Hi = t321 >>> 8, t322 = ((t28Lo << 1) & -0x01010102) | ((t28Lo >>> 1) & 0x7f7f7f7f), t323 = ((t28Hi << 1) & -0x01010102) | ((t28Hi >>> 1) & 0x7f7f7f7f))), t324 = ((p.side ^ WHITE) | PAWN) << 1, ((t322 & p.bb[t324]) | (t323 & p.bb[t324 | 1])) !== 0);
  let any: boolean = false;
  const t325: number = p.side << 1;
  const t326 = stuckPawns(p), t327 = high;
  let ownLo: number = p.bb[t325] & ~t326;
  let ownHi: number = p.bb[t325 | 1] & ~t327;
  while ((ownLo | ownHi) !== 0) {
    const from = lsb(ownLo, ownHi);
    const kind = p.board[from] & 7;
    let targetsLo = targetsOf(p, from, c), targetsHi = high;
    if (ownLo !== 0) ownLo &= ownLo - 1; else ownHi &= ownHi - 1;
    if ((targetsLo | targetsHi) !== 0) {
      any = true;
    }
    while ((targetsLo | targetsHi) !== 0) {
      const to = lsb(targetsLo, targetsHi);
      const flags = flagsOf(p, kind, from, to);
      const choices = (flags & FLAG_PROMOTION) !== 0 ? 4 : 1;
      const next = testsAfter(p, checked, kind, to, flags);
      if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      for (let i = 0; i < choices; i++) {
        live = pay(s, live);
        if (live === 0) {
          return;
        }
        const undoLo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]), undoHi = high;
        dominoBoth(s, depth - 1, live, p.enPassant === NO_SQUARE ? next : 0);
        unmake(p, undoLo, undoHi);
        live &= ~s.dead;
        if (live === 0) {
          return;
        }
      }
    }
  }
  if (!any && c.checks > 0) {
    failBoth(s, live & mated, MATE);
  }
}

// Of the sides in ask, those the searches from p prove.
function runBoth(s: Search, p: Position, ask: number, plies: number, budget: number): number {
  copyPosition(s.position, p);
  if (ask === ASK_WHITE || ask === ASK_BLACK) {
    const proven = run(s, ask === ASK_WHITE ? WHITE : BLACK, plies, budget);
    s.failures[ask >> 1] = s.failure;
    return proven ? ask : 0;
  }
  setClear(s.seen);
  s.budgets[0] = budget;
  s.budgets[1] = budget;
  s.failures[0] = NOTHING;
  s.failures[1] = NOTHING;
  s.dead = 0;
  dominoBoth(s, plies, ask, 0);
  return ask & ~s.dead;
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
export class Proof {
  proven: boolean;
  reason: number;
  moves: number;
  constructor() {
    this.proven = false;
    this.reason = 0;
    this.moves = 0;
  }
}

const ANSWER_A = new Proof();
function answer(s: Search, proven: boolean, reason: number): Proof {
  ANSWER_A.proven = proven;
  ANSWER_A.reason = reason;
  ANSWER_A.moves = s.moves;
  return ANSWER_A;
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
export function cannotBeMated(s: Search, p: Position, white: boolean): Proof {
  const flagged = white ? WHITE : BLACK;
  s.moves = 0;
  if (materialTest(p, flagged)) {
    return answer(s, true, MATERIAL);
  }
  if (lockTest(p, flagged === WHITE ? ASK_WHITE : ASK_BLACK) !== 0) {
    return answer(s, true, LOCK);
  }
  copyPosition(s.position, p);
  const proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
  s.moves = DOMINO_MOVES - s.budget;
  if (proven) {
    return answer(s, true, DOMINO);
  }
  return answer(s, false, s.failure);
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
const READ = 0;
const SYNTAX = 1;
const KINGS = 2;
const PAWN_RANK = 3;
const OPPONENT_IN_CHECK = 4;
const PAWNS = 5;
const PIECES = 6;
const PROMOTED = 7;
const CAPTURES = 8;
const CHECKS = 9;
const FEN_ERRORS: string[] = [
  "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
];

// Puts a man (or 0) on a square and returns the one that was there.
function put(p: Position, sq: number, man: number): number {
  const before = p.board[sq];
  if (before !== 0) {
    const t332: number = before << 1;
    p.bb[t332] ^= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t332 | 1] ^= (1 << sq) & -(sq >> 5);
    const t333: number = (before & WHITE) << 1;
    p.bb[t333] ^= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t333 | 1] ^= (1 << sq) & -(sq >> 5);
  }
  if (man !== 0) {
    const t334: number = man << 1;
    p.bb[t334] |= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t334 | 1] |= (1 << sq) & -(sq >> 5);
    const t335: number = (man & WHITE) << 1;
    p.bb[t335] |= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t335 | 1] |= (1 << sq) & -(sq >> 5);
  }
  p.board[sq] = man;
  return before;
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
const MATERIAL_PROBLEM_FEWEST = new Int32Array(9);
function materialProblem(p: Position): number {
  for (let i = 0; i < 2; i++) {
    const us = i === 0 ? WHITE : BLACK;
    const t336: number = (us | PAWN) << 1;
    const pawns = count(p.bb[t336], p.bb[t336 | 1]);
    const t337: number = (us | BISHOP) << 1;
    const bishopsLo = p.bb[t337];
    const bishopsHi = p.bb[t337 | 1];
    const t338: number = (us | QUEEN) << 1;
    const t29: number = count(p.bb[t338], p.bb[t338 | 1]);
    const t339: number = (us | ROOK) << 1;
    const t30: number = count(p.bb[t339], p.bb[t339 | 1]);
    const t340: number = (us | KNIGHT) << 1;
    const t31: number = count(p.bb[t340], p.bb[t340 | 1]);
    const t32: number = count(bishopsLo & -0x55aa55ab, bishopsHi & -0x55aa55ab);
    const t33: number = count(bishopsLo & 0x55aa55aa, bishopsHi & 0x55aa55aa);
    const extra = (t29 > 1 ? t29 - 1 : 0) + (t30 > 2 ? t30 - 2 : 0) + (t31 > 2 ? t31 - 2 : 0) + (t32 > 1 ? t32 - 1 : 0) + (t33 > 1 ? t33 - 1 : 0);
    if (pawns > 8) {
      return PAWNS;
    }
    const t341: number = us << 1;
    if (count(p.bb[t341], p.bb[t341 | 1]) > 16) {
      return PIECES;
    }
    if (extra > 8 - pawns) {
      return PROMOTED;
    }
  }
  for (let i = 0; i < 2; i++) {
    const us = i === 0 ? WHITE : BLACK;
    let pawnFileLo: number = 0x01010101;
    let pawnFileHi: number = 0x01010101;
    for (let j = 0; j < 9; j++) {
      MATERIAL_PROBLEM_FEWEST[j] = 0;
    }
    for (let file = 0; file < 8; file++) {
      const t342: number = (us | PAWN) << 1;
      const n = count(p.bb[t342] & pawnFileLo, p.bb[t342 | 1] & pawnFileHi);
      pawnFileHi = (pawnFileHi << 1) | (pawnFileLo >>> 31);
      pawnFileLo = pawnFileLo << 1;
      for (let one = 0; one < n; one++) {
        let left: number = MATERIAL_PROBLEM_FEWEST[0];
        MATERIAL_PROBLEM_FEWEST[0] = 99;
        for (let j = 1; j < 9; j++) {
          const away = file > j - 1 ? file - (j - 1) : j - 1 - file;
          const here = left + away;
          left = MATERIAL_PROBLEM_FEWEST[j];
          MATERIAL_PROBLEM_FEWEST[j] = here < MATERIAL_PROBLEM_FEWEST[j - 1] ? here : MATERIAL_PROBLEM_FEWEST[j - 1];
        }
      }
    }
    const t343: number = (us ^ WHITE) << 1;
    if (MATERIAL_PROBLEM_FEWEST[8] > 16 - count(p.bb[t343], p.bb[t343 | 1])) {
      return CAPTURES;
    }
  }
  return READ;
}

// The men that check the king on `king`, of colour by.
function checkers(p: Position, king: number, by: number): number {
  let t347: number, t348: number;
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t344: number = (by | QUEEN) << 1;
  const queensLo = p.bb[t344];
  const queensHi = p.bb[t344 | 1];
  if (by === WHITE) {
    const t345: number = king << 1;
    t347 = blackPawnFrom[t345];
    t348 = blackPawnFrom[t345 | 1];
  } else {
    const t346: number = king << 1;
    t347 = whitePawnFrom[t346];
    t348 = whitePawnFrom[t346 | 1];
  }
  const t349: number = (by | PAWN) << 1;
  const t350: number = king << 1;
  const t351: number = (by | KNIGHT) << 1;
  const t352: number = rookAt(king, occLo, occHi);
  const t353: number = (by | ROOK) << 1;
  const t354: number = bishopAt(king, occLo, occHi);
  const t355: number = (by | BISHOP) << 1;
  high = (t348 & p.bb[t349 | 1]) | (knightFrom[t350 | 1] & p.bb[t351 | 1]) | (sliderFrom[t352 + 1] & (p.bb[t353 | 1] | queensHi)) | (sliderFrom[t354 + 1] & (p.bb[t355 | 1] | queensHi));
  return (t347 & p.bb[t349]) | (knightFrom[t350] & p.bb[t351]) | (sliderFrom[t352] & (p.bb[t353] | queensLo)) | (sliderFrom[t354] & (p.bb[t355] | queensLo));
}

// Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
function safeWith(p: Position, a: number, manA: number, b: number, manB: number, c: number, manC: number): boolean {
  const oldA = put(p, a, manA);
  const oldB = put(p, b, manB);
  const oldC = c >= 0 ? put(p, c, manC) : 0;
  const safe = !inCheck(p);
  if (c >= 0) {
    put(p, c, oldC);
  }
  put(p, b, oldB);
  put(p, a, oldA);
  return safe;
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
function answersAll(king: number, checkingLo: number, checkingHi: number, s: number, filledLo: number, filledHi: number): boolean {
  let restLo: number = checkingLo & ~((1 << s) & ((s >> 5) - 1));
  let restHi: number = checkingHi & ~((1 << s) & -(s >> 5));
  while ((restLo | restHi) !== 0) {
    const t356: number = ((king << 6) | lsb(restLo, restHi)) << 1;
    if (((between[t356] & filledLo) | (between[t356 | 1] & filledHi)) === 0) {
      return false;
    }
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
  }
  return true;
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
function checkExplained(p: Position, enPassant: number, quiet: boolean): boolean {
  let t362: number, t364: number, t365: number;
  const side = p.side;
  const mover = side ^ WHITE;
  const t357: number = (side | KING) << 1;
  const king = lsb(p.bb[t357], p.bb[t357 | 1]);
  const white = mover === WHITE;
  const up = white ? 8 : -8;
  const first = white ? 0 : 7;
  if (enPassant !== NO_SQUARE) {
    return safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0);
  }
  const checkingLo = checkers(p, king, mover), checkingHi = high;
  const t360: number = mover << 1;
  let allLo: number = p.bb[t360];
  let allHi: number = p.bb[t360 | 1];
  const emptyLo = ~(p.bb[16] | p.bb[0]);
  const emptyHi = ~(p.bb[17] | p.bb[1]);
  // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  // pawn that promoted: each only if one is missing
  const t361: number = side << 1;
  const missing = count(p.bb[t361], p.bb[t361 | 1]) < 16;
  const passant = missing && (t362 = (side | PAWN) << 1, count(p.bb[t362], p.bb[t362 | 1]) < 8);
  const t363: number = (mover | PAWN) << 1;
  const promoted = count(p.bb[t363], p.bb[t363 | 1]) < 8;
  const taken = missing && !quiet ? side | KNIGHT : 0;
  while ((allLo | allHi) !== 0) {
    const s = lsb(allLo, allHi);
    const man = p.board[s];
    const kind = man & 7;
    const file = s & 7;
    const rank = white ? s >> 3 : 7 - (s >> 3);
    const one = s - up;
    if (allLo !== 0) allLo &= allLo - 1; else allHi &= allHi - 1;
    if (!quiet && (kind === PAWN ? rank >= 2 : promoted && kind !== KING && rank === 7)) {   // a pawn's advance or capture
      const free = ((emptyLo & (1 << one) & ((one >> 5) - 1)) | (emptyHi & (1 << one) & -(one >> 5))) !== 0;
      if (free && answersAll(king, checkingLo, checkingHi, s, (1 << one) & ((one >> 5) - 1), (1 << one) & -(one >> 5)) && safeWith(p, one, mover | PAWN, s, 0, -1, 0)) {
        return true;
      }
      if (free && kind === PAWN && rank === 3 && (t364 = one - up, ((emptyLo & (1 << t364) & ((t364 >> 5) - 1)) | (emptyHi & (1 << t364) & -(t364 >> 5))) !== 0) && (t365 = one - up, answersAll(king, checkingLo, checkingHi, s, (1 << t365) & ((t365 >> 5) - 1), (1 << t365) & -(t365 >> 5))) && safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
        return true;
      }
      for (let sideStep = -1; sideStep <= 1; sideStep += 2) {
        const x = one + sideStep;
        if (file + sideStep < 0 || file + sideStep > 7 || ((emptyLo & (1 << x) & ((x >> 5) - 1)) | (emptyHi & (1 << x) & -(x >> 5))) === 0) {
          continue;
        }
        if (taken !== 0 && answersAll(king, checkingLo, checkingHi, s, (1 << x) & ((x >> 5) - 1), (1 << x) & -(x >> 5)) && safeWith(p, x, mover | PAWN, s, taken, -1, 0)) {
          return true;
        }
        if (kind === PAWN && passant && rank === 5 && free && answersAll(king, checkingLo, checkingHi, s, ((1 << x) & ((x >> 5) - 1)) | ((1 << one) & ((one >> 5) - 1)), ((1 << x) & -(x >> 5)) | ((1 << one) & -(one >> 5))) && safeWith(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
          return true;
        }
      }
    }
    if (kind === PAWN) {
      continue;
    }
    const t366: number = s << 1;   // a piece's move
    let fromLo: number = kingFrom[t366];
    let fromHi: number = kingFrom[t366 | 1];
    if (kind === KNIGHT) {
      const t367: number = s << 1;
      fromLo = knightFrom[t367];
      fromHi = knightFrom[t367 | 1];
    }
    if (kind === BISHOP) {
      const t368: number = bishopAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t368];
      fromHi = sliderFrom[t368 + 1];
    }
    if (kind === ROOK) {
      const t369: number = rookAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t369];
      fromHi = sliderFrom[t369 + 1];
    }
    if (kind === QUEEN) {
      const t370: number = rookAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      const t371: number = bishopAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t370] | sliderFrom[t371];
      fromHi = sliderFrom[t370 + 1] | sliderFrom[t371 + 1];
    }
    fromLo &= emptyLo;
    fromHi &= emptyHi;
    while ((fromLo | fromHi) !== 0) {
      const x = lsb(fromLo, fromHi);
      if (fromLo !== 0) fromLo &= fromLo - 1; else fromHi &= fromHi - 1;
      if (answersAll(king, checkingLo, checkingHi, s, (1 << x) & ((x >> 5) - 1), (1 << x) & -(x >> 5)) && safeWith(p, x, man, s, taken, -1, 0)) {
        return true;
      }
    }
    if (kind === KING && rank === 0 && (file === 2 || file === 6)) {   // castling, from any two files
      const rook = file === 6 ? s - 1 : s + 1;
      if (p.board[rook] !== (mover | ROOK)) {
        continue;
      }
      for (let kingFile = 1; kingFile < 7; kingFile++) {
        for (let rookFile = 0; rookFile < 8; rookFile++) {
          const a = 8 * first + kingFile;
          const b = 8 * first + rookFile;
          if (rookFile === kingFile || (file === 6) !== (rookFile > kingFile)) {
            continue;
          }
          if ((((((1 << a) & ((a >> 5) - 1)) | ((1 << b) & ((b >> 5) - 1))) & ~(emptyLo | ((1 << s) & ((s >> 5) - 1)) | ((1 << rook) & ((rook >> 5) - 1)))) | ((((1 << a) & -(a >> 5)) | ((1 << b) & -(b >> 5))) & ~(emptyHi | ((1 << s) & -(s >> 5)) | ((1 << rook) & -(rook >> 5))))) !== 0) {
            continue;
          }
          if (!answersAll(king, checkingLo, checkingHi, rook, ((1 << a) & ((a >> 5) - 1)) | ((1 << b) & ((b >> 5) - 1)), ((1 << a) & -(a >> 5)) | ((1 << b) & -(b >> 5)))) {
            continue;
          }
          put(p, s, 0);
          put(p, rook, 0);
          put(p, a, man);
          put(p, b, mover | ROOK);
          const safe = !inCheck(p);
          put(p, a, 0);
          put(p, b, 0);
          put(p, s, man);
          put(p, rook, mover | ROOK);
          if (safe) {
            return true;
          }
        }
      }
    }
  }
  return false;
}

// A letter of a FEN: the man it stands for, or 0.
function manOf(letter: number): number {
  const small = letter | 32;
  const colour = letter === small ? BLACK : WHITE;
  if (small === 112) {
    return colour | PAWN;
  }
  if (small === 110) {
    return colour | KNIGHT;
  }
  if (small === 98) {
    return colour | BISHOP;
  }
  if (small === 114) {
    return colour | ROOK;
  }
  if (small === 113) {
    return colour | QUEEN;
  }
  if (small === 107) {
    return colour | KING;
  }
  return 0;
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
const READ_CASTLING_ROOK_FILES = new Int32Array(2);
function readCastling(p: Position, text: Uint8Array, from: number, to: number): void {
  let t376: number;
  let kingFile: number = -1;
  READ_CASTLING_ROOK_FILES[0] = -1;
  READ_CASTLING_ROOK_FILES[1] = -1;
  p.castling = 0;
  for (let i = from; i < to; i++) {
    const letter = text[i] | 32;
    const white = letter !== text[i];
    const us = white ? WHITE : BLACK;
    const first = white ? 0 : 56;
    const t372: number = (us | KING) << 1;
    const king = lsb(p.bb[t372], p.bb[t372 | 1]) - first;
    let file: number = -1;
    if (text[i] === 45 || king < 0 || king > 7) {
      continue;
    }
    const t373: number = (us | ROOK) << 1;
    const rooksLo = p.bb[t373];
    const rooksHi = p.bb[t373 | 1];
    if (letter === 107) {
      for (let f = king + 1; f < 8; f++) {
        const t374: number = first + f;
        if (((rooksLo & (1 << t374) & ((t374 >> 5) - 1)) | (rooksHi & (1 << t374) & -(t374 >> 5))) !== 0) {
          file = f;
        }
      }
    } else if (letter === 113) {
      for (let f = king - 1; f >= 0; f--) {
        const t375: number = first + f;
        if (((rooksLo & (1 << t375) & ((t375 >> 5) - 1)) | (rooksHi & (1 << t375) & -(t375 >> 5))) !== 0) {
          file = f;
        }
      }
    } else if (letter >= 97 && letter <= 104 && (t376 = first + letter - 97, ((rooksLo & (1 << t376) & ((t376 >> 5) - 1)) | (rooksHi & (1 << t376) & -(t376 >> 5))) !== 0)) {
      file = letter - 97;
    }
    if (file < 0) {
      continue;
    }
    const wing = file > king ? 0 : 1;
    if ((kingFile >= 0 && kingFile !== king) || (READ_CASTLING_ROOK_FILES[wing] >= 0 && READ_CASTLING_ROOK_FILES[wing] !== file)) {
      continue;
    }
    kingFile = king;
    READ_CASTLING_ROOK_FILES[wing] = file;
    const right = (white ? 0 : 2) + wing;
    p.castling |= 1 << right;
    p.castlingRook[right] = first + file;
  }
  for (let sq = 0; sq < 64; sq++) {
    p.rightsAt[sq] = 0;
  }
  if (kingFile >= 0) {
    p.rightsAt[kingFile] = 3;
    p.rightsAt[56 + kingFile] = 12;
  }
  for (let wing = 0; wing < 2; wing++) {
    if (READ_CASTLING_ROOK_FILES[wing] < 0) {
      continue;
    }
    p.rightsAt[READ_CASTLING_ROOK_FILES[wing]] = 1 << wing;
    p.rightsAt[56 + READ_CASTLING_ROOK_FILES[wing]] = 4 << wing;
  }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
function readNumber(text: Uint8Array, from: number, to: number): number {
  let n: number = 0;
  if (to === from + 1 && text[from] === 45) {
    return 0;
  }
  for (let i = from; i < to; i++) {
    if (text[i] < 48 || text[i] > 57) {
      return -1;
    }
    n = 10 * n + (text[i] - 48);
    if (n > 9999) {
      n = 9999;
    }
  }
  return n;
}

function castlingLetter(letter: number): boolean {
  const small = letter | 32;
  return (small >= 97 && small <= 104) || small === 107 || small === 113;
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
const READ_FEN_BYTES_START = new Int32Array(6);
const READ_FEN_BYTES_END = new Int32Array(6);
function readFenBytes(p: Position, text: Uint8Array, n: number, strict: boolean): number {
  let fields: number = 0;
  let i: number = 0;
  for (let f = 0; f < 6; f++) {   // the fields; those after the side to move may be missing
    READ_FEN_BYTES_START[f] = 0;
    READ_FEN_BYTES_END[f] = 0;
  }
  while (i < n && fields < 6) {
    while (i < n && (text[i] === 32 || (text[i] >= 9 && text[i] <= 13))) {
      i++;
    }
    if (i === n) {
      break;
    }
    READ_FEN_BYTES_START[fields] = i;
    while (i < n && text[i] !== 32 && (text[i] < 9 || text[i] > 13)) {
      i++;
    }
    READ_FEN_BYTES_END[fields] = i;
    fields++;
  }
  if (fields < 2) {
    return SYNTAX;
  }
  // the board
  for (let k = 0; k < 16; k++) {
    const t377: number = k << 1;
    p.bb[t377] = 0;
    p.bb[t377 | 1] = 0;
  }
  for (let sq = 0; sq < 64; sq++) {
    p.board[sq] = 0;
  }
  let rank: number = 7;
  let file: number = 0;
  for (let k = READ_FEN_BYTES_START[0]; k < READ_FEN_BYTES_END[0]; k++) {
    const letter = text[k];
    if (letter === 47) {
      if (file !== 8 || rank === 0) {
        return SYNTAX;
      }
      rank--;
      file = 0;
    } else if (letter >= 49 && letter <= 56) {
      file += letter - 48;
    } else {
      const man = manOf(letter);
      if (man === 0 || file > 7) {
        return SYNTAX;
      }
      put(p, 8 * rank + file, man);
      file++;
    }
  }
  if (file !== 8 || rank !== 0) {
    return SYNTAX;
  }
  // the other fields
  if (READ_FEN_BYTES_END[1] - READ_FEN_BYTES_START[1] !== 1 || (text[READ_FEN_BYTES_START[1]] !== 119 && text[READ_FEN_BYTES_START[1]] !== 98)) {
    return SYNTAX;
  }
  const white = text[READ_FEN_BYTES_START[1]] === 119;
  const rights = READ_FEN_BYTES_END[2] - READ_FEN_BYTES_START[2] > 1 || (fields > 2 && text[READ_FEN_BYTES_START[2]] !== 45);
  if (rights) {
    for (let k = READ_FEN_BYTES_START[2]; k < READ_FEN_BYTES_END[2]; k++) {
      if (!castlingLetter(text[k])) {
        return SYNTAX;
      }
    }
  }
  let square: number = NO_SQUARE;
  if (READ_FEN_BYTES_END[3] - READ_FEN_BYTES_START[3] === 2) {
    const f = text[READ_FEN_BYTES_START[3]] - 97;
    const r = text[READ_FEN_BYTES_START[3] + 1] - 49;
    if (!onBoard(f, r)) {
      return SYNTAX;
    }
    square = 8 * r + f;
  } else if (fields > 3 && (READ_FEN_BYTES_END[3] - READ_FEN_BYTES_START[3] !== 1 || text[READ_FEN_BYTES_START[3]] !== 45)) {
    return SYNTAX;
  }
  p.side = white ? WHITE : BLACK;
  p.enPassant = NO_SQUARE;
  p.halfmove = readNumber(text, READ_FEN_BYTES_START[4], READ_FEN_BYTES_END[4]);
  if (p.halfmove < 0 || readNumber(text, READ_FEN_BYTES_START[5], READ_FEN_BYTES_END[5]) < 0) {
    return SYNTAX;
  }
  if (count(p.bb[20], p.bb[21]) !== 1 || count(p.bb[4], p.bb[5]) !== 1) {
    return KINGS;
  }
  if ((((p.bb[18] | p.bb[2]) & 0x000000ff) | ((p.bb[19] | p.bb[3]) & -0x01000000)) !== 0) {
    return PAWN_RANK;
  }
  readCastling(p, text, READ_FEN_BYTES_START[2], READ_FEN_BYTES_END[2]);
  // the en passant square stands only behind a pawn that has just advanced two squares
  const up = white ? 8 : -8;
  if (square !== NO_SQUARE) {
    const stands = (square >> 3) === (white ? 5 : 2) && p.halfmove === 0 && p.board[square] === 0;
    if (!stands || p.board[square + up] !== 0 || p.board[square - up] !== ((p.side ^ WHITE) | PAWN)) {
      square = NO_SQUARE;
    }
  }
  const t378: number = ((p.side ^ WHITE) | KING) << 1;
  if (attackedBy(p, lsb(p.bb[t378], p.bb[t378 | 1]), p.side, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1])) {
    return OPPONENT_IN_CHECK;
  }
  if (strict) {
    const problem = materialProblem(p);
    if (problem !== READ) {
      return problem;
    }
    if (square !== NO_SQUARE && !checkExplained(p, square, false)) {
      square = NO_SQUARE;
    }
    if (square === NO_SQUARE && inCheck(p) && (p.halfmove === 0 || !checkExplained(p, NO_SQUARE, true))) {
      if (!checkExplained(p, NO_SQUARE, false)) {
        return CHECKS;
      }
      p.halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
    }
  }
  if (square !== NO_SQUARE && canCaptureEnPassant(p, square)) {
    p.enPassant = square;
  }
  return READ;
}

// ==== 14. A game ====

// How a game stands.
export const ONGOING = 0;
const WHITE_MATES = 1;
const BLACK_MATES = 2;
const STALEMATE = 3;
const SEVENTY_FIVE_MOVES = 4;
const FIVEFOLD = 5;
const DEAD_POSITION = 6;
const WHITE_ON_TIME = 7;
const BLACK_ON_TIME = 8;
const WHITE_BY_RESIGNATION = 9;
const BLACK_BY_RESIGNATION = 10;
const DRAW_ON_TIME = 11;
const DRAW_ON_RESIGNATION = 12;
const FIFTY_MOVES = 13;
const THREEFOLD = 14;
export const RESULT_NAMES: string[] = [
  "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
  "dead position", "white wins on time", "black wins on time", "white wins by resignation",
  "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
];
const MAX_HISTORY = 160;

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
export class Game {
  position: Position;
  result: number;
  ply: number;
  repetitions: number;
  whiteDownAt: number;
  blackDownAt: number;
  fiftyMoves: boolean;
  threefold: boolean;
  readonly history: Int32Array;
  length: number;
  passantBefore: boolean;
  checkBefore: boolean;
  search: Search;
  constructor() {
    this.position = new Position();
    this.result = 0;   // ONGOING until the game ends
    this.ply = 0;   // plies played
    this.repetitions = 0;   // how many times the position has occurred
    this.whiteDownAt = 0;   // the ply at which each side was proven unable to mate, or -1
    this.blackDownAt = 0;
    this.fiftyMoves = false;   // the rules it ends at by itself
    this.threefold = false;
    this.history = new Int32Array(1280);   // the codes of the positions since the last capture or pawn move
    this.length = 0;
    this.passantBefore = false;   // of the position before: did an en passant capture stand, a pawn's check?
    this.checkBefore = false;
    this.search = newSearch();
  }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
function lowerFlags(g: Game, tests: number): void {
  const p = g.position;
  const s = g.search;
  const ask = (g.blackDownAt < 0 ? ASK_WHITE : 0) | (g.whiteDownAt < 0 ? ASK_BLACK : 0);
  if (ask === 0) {
    return;
  }
  let proven: number = tests !== 0 ? staticTests(p, ask, tests) : 0;
  if ((ask & ~proven) !== 0) {
    const open = ask & ~proven;
    proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
  }
  if ((proven & ASK_BLACK) !== 0) {
    g.whiteDownAt = g.ply;
  }
  if ((proven & ASK_WHITE) !== 0) {
    g.blackDownAt = g.ply;
  }
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
function judge(g: Game, tests: number): void {
  let t391: number, t392: number;
  const p = g.position;
  const stands = standing(p);
  if (stands !== PLAYING) {
    g.result = stands === STALEMATED ? STALEMATE : p.side === WHITE ? BLACK_MATES : WHITE_MATES;
    return;
  }
  lowerFlags(g, tests);
  if (p.halfmove >= (g.fiftyMoves ? 100 : 150)) {
    g.result = g.fiftyMoves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
  } else if (g.repetitions >= (g.threefold ? 3 : 5)) {
    g.result = g.threefold ? THREEFOLD : FIVEFOLD;
  } else if (g.whiteDownAt >= 0 && g.blackDownAt >= 0) {
    g.result = DEAD_POSITION;
  }
  g.passantBefore = p.enPassant !== NO_SQUARE;
  if (p.side === WHITE) {
    const t387: number = (p.side | KING) << 1;
    const t388: number = p.bb[t387];
    const t34Lo: number = t388 << 8;
    const t34Hi: number = (p.bb[t387 | 1] << 8) | (t388 >>> 24);
    t391 = ((t34Lo << 1) & -0x01010102) | ((t34Lo >>> 1) & 0x7f7f7f7f);
    t392 = ((t34Hi << 1) & -0x01010102) | ((t34Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t389: number = (p.side | KING) << 1;
    const t390: number = p.bb[t389 | 1];
    const t35Lo: number = (p.bb[t389] >>> 8) | (t390 << 24);
    const t35Hi: number = t390 >>> 8;
    t391 = ((t35Lo << 1) & -0x01010102) | ((t35Lo >>> 1) & 0x7f7f7f7f);
    t392 = ((t35Hi << 1) & -0x01010102) | ((t35Hi >>> 1) & 0x7f7f7f7f);
  }
  const t393: number = ((p.side ^ WHITE) | PAWN) << 1;
  g.checkBefore = ((t391 & p.bb[t393]) | (t392 & p.bb[t393 | 1])) !== 0;
}

function gameOpen(g: Game, p: Position, fiftyMoves: boolean, threefold: boolean): void {
  copyPosition(g.position, p);
  g.result = ONGOING;
  g.ply = 0;
  g.repetitions = 1;
  g.whiteDownAt = -1;
  g.blackDownAt = -1;
  g.fiftyMoves = fiftyMoves;
  g.threefold = threefold;
  g.length = 1;
  writeCode(p, g.history, 0);
  judge(g, TEST_BOTH);
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
const GAME_PLAY_C = new Context();
export function gamePlay(g: Game, from: number, to: number, promotion: number): boolean {
  let t401: number, t402: number, t403: number, t404: number, t405: number, t406: number;
  const p = g.position;
  if (g.result !== ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
    return false;
  }
  const t394: number = p.side << 1;
  if (((p.bb[t394] & (1 << from) & ((from >> 5) - 1)) | (p.bb[t394 | 1] & (1 << from) & -(from >> 5))) === 0) {
    return false;
  }
  look(p, GAME_PLAY_C);
  const t395 = targetsOf(p, from, GAME_PLAY_C), t396 = high;
  if (((t395 & (1 << to) & ((to >> 5) - 1)) | (t396 & (1 << to) & -(to >> 5))) === 0) {
    return false;
  }
  const flags = flagsOf(p, p.board[from] & 7, from, to);
  const promotes = (flags & FLAG_PROMOTION) !== 0;
  if (promotes !== (promotion !== 0) || (promotes && promotion !== QUEEN && promotion !== ROOK && promotion !== BISHOP && promotion !== KNIGHT)) {
    return false;
  }
  make(p, from | (to << 6) | (flags << 12), promotion);
  g.ply++;
  // a position before a capture or a pawn move can never come back
  if (p.halfmove === 0) {
    g.length = 0;
  }
  if (g.length === MAX_HISTORY) {
    for (let i = WORDS; i < MAX_HISTORY * WORDS; i++) {
      const t397: number = (i - WORDS) << 1;
      const t398: number = i << 1;
      g.history[t397] = g.history[t398];
      g.history[t397 | 1] = g.history[t398 | 1];
    }
    g.length--;
  }
  const now = WORDS * g.length;
  writeCode(p, g.history, now);
  g.length++;
  g.repetitions = 1;
  for (let i = now - 2 * WORDS; i >= 0; i -= 8) {
    const t36: Int32Array = g.history;
    const t399: number = i << 1;
    const t400: number = now << 1;
    if (t36[t399] === t36[t400] && t36[t399 | 1] === t36[t400 | 1] && (t401 = (i + 1) << 1, t402 = (now + 1) << 1, t36[t401] === t36[t402] && t36[t401 | 1] === t36[t402 | 1]) && (t403 = (i + 2) << 1, t404 = (now + 2) << 1, t36[t403] === t36[t404] && t36[t403 | 1] === t36[t404 | 1]) && (t405 = (i + 3) << 1, t406 = (now + 3) << 1, t36[t405] === t36[t406] && t36[t405 | 1] === t36[t406 | 1])) {
      g.repetitions++;
    }
  }
  const tests = p.halfmove === 0 ? TEST_BOTH : g.passantBefore || g.checkBefore ? TEST_LOCK : 0;
  judge(g, p.enPassant !== NO_SQUARE ? 0 : tests);
  return true;
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
export function gameCanClaim(g: Game): boolean {
  return g.result === ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3);
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
export function gameVerdict(g: Game, white: boolean, resigns: boolean): number {
  if (g.result !== ONGOING) {
    return g.result;
  }
  if ((white ? g.blackDownAt : g.whiteDownAt) >= 0) {
    return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
  }
  if (white) {
    return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
  }
  return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
}

// ==== 15. The rest of the interface ====

/* Reads a FEN. Throws an Error whose message is the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
   "pieces", "promo", "captures" or "checks" (the last five only when strict). */
export function readFen(fen: string, strict = true): Position {
  const text = Uint8Array.from(fen, c => c.charCodeAt(0) < 128 ? c.charCodeAt(0) : 1), p = new Position();
  const why = readFenBytes(p, text, text.length, strict);
  if (why !== READ) throw new Error(FEN_ERRORS[why]);
  return p;
}

/* The memory of the searches: make one and keep it, for any number of questions. */
export function newSearch(): Search {
  const s = new Search();
  setStart(s.seen);
  return s;
}

/* Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
   fiftyMoves and at threefold repetition with threefold; and at a dead position. */
export function newGame(p: Position, { fiftyMoves = false, threefold = false }: { fiftyMoves?: boolean; threefold?: boolean } = {}): Game {
  const g = new Game();
  gameOpen(g, p, fiftyMoves, threefold);
  return g;
}
