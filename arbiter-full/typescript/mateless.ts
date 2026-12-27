// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A set of squares is two numbers of 32 bits, lo (bit 0 = a1)
// and hi (bit 0 = a5): JavaScript counts fast in 32 bits, not in 64. A function that gives a set returns lo and leaves hi in high.

let high = 0;

/* The lowest square of a set that is not empty; how many squares a set has. */
function lsb32(w: number): number { return 31 - Math.clz32(w & -w); }
function lsb(lo: number, hi: number): number { return lo !== 0 ? 31 - Math.clz32(lo & -lo) : 63 - Math.clz32(hi & -hi); }
function count(lo: number, hi: number): number {
  lo -= (lo >>> 1) & 0x55555555;
  hi -= (hi >>> 1) & 0x55555555;
  lo = (lo & 0x33333333) + ((lo >>> 2) & 0x33333333) + (hi & 0x33333333) + ((hi >>> 2) & 0x33333333);
  return Math.imul((lo & 0x0f0f0f0f) + ((lo >>> 4) & 0x0f0f0f0f), 0x01010101) >>> 24;
}
/* The same numbers with room for n. */
function grown(a: Int32Array, n: number): Int32Array {
  const b = new Int32Array(n);
  b.set(a);
  return b;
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

// Every square of the set and its eight neighbours.
function zone(wLo: number, wHi: number): number {
  const vLo = wLo | (wLo << 8) | (wLo >>> 8) | (wHi << 24);
  const vHi = wHi | (wHi << 8) | (wLo >>> 24) | (wHi >>> 8);
  high = vHi | ((vHi << 1) & -0x01010102) | ((vHi >>> 1) & 0x7f7f7f7f);
  return vLo | ((vLo << 1) & -0x01010102) | ((vLo >>> 1) & 0x7f7f7f7f);
}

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
const bitsIn = new Uint8Array(512);       // how many bits a number below 512 has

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
  for (let i = 1; i < 512; i++) bitsIn[i] = bitsIn[i >> 1] + (i & 1);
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
  to.bb.set(from.bb);
  to.board.set(from.board);
  to.rightsAt.set(from.rightsAt);
  for (let i = 0; i < 4; i++) to.castlingRook[i] = from.castlingRook[i];
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
function attackedBy(p: Position, sq: number, by: number, occLo: number, occHi: number): boolean {
  let t123: number, t124: number, t134: number, t136: number;
  if (by === WHITE) {
    const t121: number = sq << 1;
    t123 = blackPawnFrom[t121];
    t124 = blackPawnFrom[t121 | 1];
  } else {
    const t122: number = sq << 1;
    t123 = whitePawnFrom[t122];
    t124 = whitePawnFrom[t122 | 1];
  }
  const pawnLo = t123;
  const pawnHi = t124;
  const t125: number = (by | PAWN) << 1;
  if (((pawnLo & p.bb[t125]) | (pawnHi & p.bb[t125 | 1])) !== 0) {
    return true;
  }
  const t126: number = sq << 1;
  const t127: number = (by | KNIGHT) << 1;
  if (((knightFrom[t126] & p.bb[t127]) | (knightFrom[t126 | 1] & p.bb[t127 | 1])) !== 0) {
    return true;
  }
  const t128: number = sq << 1;
  const t129: number = (by | KING) << 1;
  if (((kingFrom[t128] & p.bb[t129]) | (kingFrom[t128 | 1] & p.bb[t129 | 1])) !== 0) {
    return true;
  }
  const t130: number = (by | QUEEN) << 1;
  const queensLo = p.bb[t130];
  const queensHi = p.bb[t130 | 1];
  const t131: number = (by | ROOK) << 1;
  const rooksLo = p.bb[t131] | queensLo;
  const rooksHi = p.bb[t131 | 1] | queensHi;
  const t132: number = (by | BISHOP) << 1;
  const bishopsLo = p.bb[t132] | queensLo;
  const bishopsHi = p.bb[t132 | 1] | queensHi;
  const t133: number = sq << 1;
  if (((rookOpen[t133] & rooksLo) | (rookOpen[t133 | 1] & rooksHi)) !== 0 && (t134 = rookAt(sq, occLo, occHi), ((sliderFrom[t134] & rooksLo) | (sliderFrom[t134 + 1] & rooksHi)) !== 0)) {
    return true;
  }
  const t135: number = sq << 1;
  return ((bishopOpen[t135] & bishopsLo) | (bishopOpen[t135 | 1] & bishopsHi)) !== 0 && (t136 = bishopAt(sq, occLo, occHi), ((sliderFrom[t136] & bishopsLo) | (sliderFrom[t136 + 1] & bishopsHi)) !== 0);
}

// Is the side to move in check?
function inCheck(p: Position): boolean {
  const t137: number = (p.side | KING) << 1;
  return attackedBy(p, lsb(p.bb[t137], p.bb[t137 | 1]), p.side ^ WHITE, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
function attacksOf(bb: Int32Array, by: number, occLo: number, occHi: number): number {
  let t142: number, t143: number;
  if (by === WHITE) {
    const t138: number = (by | PAWN) << 1;
    const t139: number = bb[t138];
    const t6Lo: number = t139 << 8;
    const t6Hi: number = (bb[t138 | 1] << 8) | (t139 >>> 24);
    t142 = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f);
    t143 = ((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t140: number = (by | PAWN) << 1;
    const t141: number = bb[t140 | 1];
    const t7Lo: number = (bb[t140] >>> 8) | (t141 << 24);
    const t7Hi: number = t141 >>> 8;
    t142 = ((t7Lo << 1) & -0x01010102) | ((t7Lo >>> 1) & 0x7f7f7f7f);
    t143 = ((t7Hi << 1) & -0x01010102) | ((t7Hi >>> 1) & 0x7f7f7f7f);
  }
  const t144: number = (by | KING) << 1;
  const t145: number = lsb(bb[t144], bb[t144 | 1]) << 1;
  let aLo: number = t142 | kingFrom[t145];
  let aHi: number = t143 | kingFrom[t145 | 1];
  const t146: number = (by | KNIGHT) << 1;
  const nLo = bb[t146];
  const nHi = bb[t146 | 1];
  if ((nLo | nHi) !== 0) {
    const oneLo = ((nLo << 1) & -0x01010102) | ((nLo >>> 1) & 0x7f7f7f7f);
    const oneHi = ((nHi << 1) & -0x01010102) | ((nHi >>> 1) & 0x7f7f7f7f);
    const twoLo = ((nLo << 2) & -0x03030304) | ((nLo >>> 2) & 0x3f3f3f3f);
    const twoHi = ((nHi << 2) & -0x03030304) | ((nHi >>> 2) & 0x3f3f3f3f);
    aLo |= (oneLo << 16) | (oneLo >>> 16) | (oneHi << 16) | (twoLo << 8) | (twoLo >>> 8) | (twoHi << 24);
    aHi |= (oneHi << 16) | (oneLo >>> 16) | (oneHi >>> 16) | (twoHi << 8) | (twoLo >>> 24) | (twoHi >>> 8);
  }
  const t147: number = (by | ROOK) << 1;
  const t148: number = (by | QUEEN) << 1;
  let rLo: number = bb[t147] | bb[t148];
  let rHi: number = bb[t147 | 1] | bb[t148 | 1];
  while ((rLo | rHi) !== 0) {
    const t149: number = rookAt(lsb(rLo, rHi), occLo, occHi);
    aLo |= sliderFrom[t149];
    aHi |= sliderFrom[t149 + 1];
    if (rLo !== 0) rLo &= rLo - 1; else rHi &= rHi - 1;
  }
  const t150: number = (by | BISHOP) << 1;
  const t151: number = (by | QUEEN) << 1;
  let bLo: number = bb[t150] | bb[t151];
  let bHi: number = bb[t150 | 1] | bb[t151 | 1];
  while ((bLo | bHi) !== 0) {
    const t152: number = bishopAt(lsb(bLo, bHi), occLo, occHi);
    aLo |= sliderFrom[t152];
    aHi |= sliderFrom[t152 + 1];
    if (bLo !== 0) bLo &= bLo - 1; else bHi &= bHi - 1;
  }
  high = aHi;
  return aLo;
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
function enPassantLegal(p: Position, from: number, to: number): boolean {
  let t157: number, t158: number;
  const us = p.side;
  const them = us ^ WHITE;
  const t153: number = (us | KING) << 1;
  const king = lsb(p.bb[t153], p.bb[t153 | 1]);
  const t154: number = to ^ 8;
  const capturedLo = (1 << t154) & ((t154 >> 5) - 1);
  const capturedHi = (1 << t154) & -(t154 >> 5);
  const occLo = ((p.bb[16] | p.bb[0]) & ~((1 << from) & ((from >> 5) - 1)) & ~capturedLo) | ((1 << to) & ((to >> 5) - 1));
  const occHi = ((p.bb[17] | p.bb[1]) & ~((1 << from) & -(from >> 5)) & ~capturedHi) | ((1 << to) & -(to >> 5));
  if (us === WHITE) {
    const t155: number = king << 1;
    t157 = whitePawnFrom[t155];
    t158 = whitePawnFrom[t155 | 1];
  } else {
    const t156: number = king << 1;
    t157 = blackPawnFrom[t156];
    t158 = blackPawnFrom[t156 | 1];
  }
  const pawnLo = t157;
  const pawnHi = t158;
  const t159: number = (them | PAWN) << 1;
  if (((pawnLo & p.bb[t159] & ~capturedLo) | (pawnHi & p.bb[t159 | 1] & ~capturedHi)) !== 0) {
    return false;
  }
  const t160: number = king << 1;
  const t161: number = (them | KNIGHT) << 1;
  if (((knightFrom[t160] & p.bb[t161]) | (knightFrom[t160 | 1] & p.bb[t161 | 1])) !== 0) {
    return false;
  }
  const t162: number = (them | QUEEN) << 1;
  const queensLo = p.bb[t162];
  const queensHi = p.bb[t162 | 1];
  const t163: number = rookAt(king, occLo, occHi);
  const t164: number = (them | ROOK) << 1;
  if (((sliderFrom[t163] & (p.bb[t164] | queensLo)) | (sliderFrom[t163 + 1] & (p.bb[t164 | 1] | queensHi))) !== 0) {
    return false;
  }
  const t165: number = bishopAt(king, occLo, occHi);
  const t166: number = (them | BISHOP) << 1;
  return ((sliderFrom[t165] & (p.bb[t166] | queensLo)) | (sliderFrom[t165 + 1] & (p.bb[t166 | 1] | queensHi))) === 0;
}

// Can a pawn of the side to move legally capture onto sq en passant?
function canCaptureEnPassant(p: Position, sq: number): boolean {
  let t169: number, t170: number;
  if (p.side === WHITE) {
    const t167: number = sq << 1;
    t169 = blackPawnFrom[t167];
    t170 = blackPawnFrom[t167 | 1];
  } else {
    const t168: number = sq << 1;
    t169 = whitePawnFrom[t168];
    t170 = whitePawnFrom[t168 | 1];
  }
  const t171: number = (p.side | PAWN) << 1;
  let wLo: number = t169 & p.bb[t171];
  let wHi: number = t170 & p.bb[t171 | 1];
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
  let t178: number, t179: number, t188: number, t189: number, t190: number, t191: number;
  const us = p.side;
  const them = us ^ WHITE;
  const t172: number = (us | KING) << 1;
  const king = lsb(p.bb[t172], p.bb[t172 | 1]);
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t173: number = (them | QUEEN) << 1;
  const queensLo = p.bb[t173];
  const queensHi = p.bb[t173 | 1];
  const t174: number = (them | ROOK) << 1;
  const rooksLo = p.bb[t174] | queensLo;
  const rooksHi = p.bb[t174 | 1] | queensHi;
  const t175: number = (them | BISHOP) << 1;
  const bishopsLo = p.bb[t175] | queensLo;
  const bishopsHi = p.bb[t175 | 1] | queensHi;
  if (us === WHITE) {
    const t176: number = king << 1;
    t178 = whitePawnFrom[t176];
    t179 = whitePawnFrom[t176 | 1];
  } else {
    const t177: number = king << 1;
    t178 = blackPawnFrom[t177];
    t179 = blackPawnFrom[t177 | 1];
  }
  const pawnLo = t178;
  const pawnHi = t179;
  const t180: number = king << 1;
  const t181: number = (them | KNIGHT) << 1;
  const t182: number = (them | PAWN) << 1;
  let checkLo: number = (knightFrom[t180] & p.bb[t181]) | (pawnLo & p.bb[t182]);
  let checkHi: number = (knightFrom[t180 | 1] & p.bb[t181 | 1]) | (pawnHi & p.bb[t182 | 1]);
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t183: number = king << 1;
  const t184: number = king << 1;
  let snipersLo: number = (rookOpen[t183] & rooksLo) | (bishopOpen[t184] & bishopsLo);
  let snipersHi: number = (rookOpen[t183 | 1] & rooksHi) | (bishopOpen[t184 | 1] & bishopsHi);
  while ((snipersLo | snipersHi) !== 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
    const s = lsb(snipersLo, snipersHi);
    const t185: number = ((king << 6) | s) << 1;
    const onLineLo = between[t185] & occLo;
    const onLineHi = between[t185 | 1] & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) === 0) {
      checkLo |= (1 << s) & ((s >> 5) - 1);
      checkHi |= (1 << s) & -(s >> 5);
    } else if (!(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      const t186: number = us << 1;
      pinnedLo |= onLineLo & p.bb[t186];
      pinnedHi |= onLineHi & p.bb[t186 | 1];
    }
  }
  c.king = king;
  c.pinnedLo = pinnedLo;
  c.pinnedHi = pinnedHi;
  c.checks = (checkLo | checkHi) === 0 ? 0 : ((checkLo & (checkLo - 1)) | (checkLo !== 0 ? checkHi : checkHi & (checkHi - 1))) !== 0 ? 2 : 1;
  if ((checkLo | checkHi) === 0) {
    t190 = -1;
    t191 = -1;
  } else {
    if (((checkLo & (checkLo - 1)) | (checkLo !== 0 ? checkHi : checkHi & (checkHi - 1))) !== 0) {
      t188 = 0;
      t189 = 0;
    } else {
      const t187: number = ((king << 6) | lsb(checkLo, checkHi)) << 1;
      t188 = between[t187] | checkLo;
      t189 = between[t187 | 1] | checkHi;
    }
    t190 = t188;
    t191 = t189;
  }
  c.evadeLo = t190;
  c.evadeHi = t191;
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
function castlingOpen(occLo: number, occHi: number, king: number, rook: number): boolean {
  const rank = king & 56;
  const kingTo = rank | (rook > king ? 6 : 2);
  const rookTo = rank | (rook > king ? 5 : 3);
  const t192: number = ((king << 6) | kingTo) << 1;
  const t193: number = ((rook << 6) | rookTo) << 1;
  const wayLo = between[t192] | between[t193] | ((1 << kingTo) & ((kingTo >> 5) - 1)) | ((1 << rookTo) & ((rookTo >> 5) - 1));
  const wayHi = between[t192 | 1] | between[t193 | 1] | ((1 << kingTo) & -(kingTo >> 5)) | ((1 << rookTo) & -(rookTo >> 5));
  return ((wayLo & occLo & ~((1 << king) & ((king >> 5) - 1)) & ~((1 << rook) & ((rook >> 5) - 1))) | (wayHi & occHi & ~((1 << king) & -(king >> 5)) & ~((1 << rook) & -(rook >> 5)))) === 0;
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
function castlingSafe(p: Position, king: number, rook: number, attacksLo: number, attacksHi: number): boolean {
  const them = p.side ^ WHITE;
  const rank = king & 56;
  const kingTo = rank | (rook > king ? 6 : 2);
  const rookTo = rank | (rook > king ? 5 : 3);
  const t194: number = ((king << 6) | kingTo) << 1;
  if ((((between[t194] | ((1 << kingTo) & ((kingTo >> 5) - 1))) & attacksLo) | ((between[t194 | 1] | ((1 << kingTo) & -(kingTo >> 5))) & attacksHi)) !== 0) {
    return false;
  }
  // the rook may have stood in a rook's way
  const afterLo = ((p.bb[16] | p.bb[0]) & ~((1 << king) & ((king >> 5) - 1)) & ~((1 << rook) & ((rook >> 5) - 1))) | ((1 << kingTo) & ((kingTo >> 5) - 1)) | ((1 << rookTo) & ((rookTo >> 5) - 1));
  const afterHi = ((p.bb[17] | p.bb[1]) & ~((1 << king) & -(king >> 5)) & ~((1 << rook) & -(rook >> 5))) | ((1 << kingTo) & -(kingTo >> 5)) | ((1 << rookTo) & -(rookTo >> 5));
  const t195: number = rookAt(kingTo, afterLo, afterHi);
  const t196: number = (them | ROOK) << 1;
  const t197: number = (them | QUEEN) << 1;
  return ((sliderFrom[t195] & (p.bb[t196] | p.bb[t197])) | (sliderFrom[t195 + 1] & (p.bb[t196 | 1] | p.bb[t197 | 1]))) === 0;
}

// The legal targets of the king of the side to move: its steps and its castlings.
function kingTargets(p: Position, c: Context): number {
  const us = p.side;
  const king = c.king;
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t198: number = king << 1;
  const t199: number = us << 1;
  let targetsLo: number = kingFrom[t198] & ~p.bb[t199];
  let targetsHi: number = kingFrom[t198 | 1] & ~p.bb[t199 | 1];
  let castlesLo: number = 0;
  let castlesHi: number = 0;
  if (p.castling !== 0 && c.checks === 0) {
    const first = us === WHITE ? 0 : 2;
    for (let i = first; i < first + 2; i++) {
      if (((p.castling >> i) & 1) !== 0 && castlingOpen(occLo, occHi, king, p.castlingRook[i])) {
        const t200: number = p.castlingRook[i];
        castlesLo |= (1 << t200) & ((t200 >> 5) - 1);
        castlesHi |= (1 << t200) & -(t200 >> 5);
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
  let t208: number, t209: number, t212: number, t213: number, t216: number, t217: number;
  const kind = p.board[from] & 7;
  const us = p.side;
  if (kind === KING) {
    const t203 = kingTargets(p, c), t204 = high;
    high = t204;
    return t203;
  }
  let allowedLo: number = c.evadeLo;
  let allowedHi: number = c.evadeHi;
  if (((c.pinnedLo & (1 << from) & ((from >> 5) - 1)) | (c.pinnedHi & (1 << from) & -(from >> 5))) !== 0) {
    const t205: number = ((c.king << 6) | from) << 1;
    allowedLo &= lineOf[t205];
    allowedHi &= lineOf[t205 | 1];
  }
  if (kind === PAWN) {
    const white = us === WHITE;
    const emptyLo = ~(p.bb[16] | p.bb[0]);
    const emptyHi = ~(p.bb[17] | p.bb[1]);
    if (white) {
      const t206: number = (1 << from) & ((from >> 5) - 1);
      t208 = t206 << 8;
      t209 = (((1 << from) & -(from >> 5)) << 8) | (t206 >>> 24);
    } else {
      const t207: number = (1 << from) & -(from >> 5);
      t208 = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t207 << 24);
      t209 = t207 >>> 8;
    }
    const oneLo = t208 & emptyLo;
    const oneHi = t209 & emptyHi;
    if (white) {
      const t210: number = oneLo & 0x00ff0000;
      t212 = t210 << 8;
      t213 = t210 >>> 24;
    } else {
      const t211: number = oneHi & 0x0000ff00;
      t212 = t211 << 24;
      t213 = t211 >>> 8;
    }
    const twoLo = t212 & emptyLo;
    const twoHi = t213 & emptyHi;
    if (white) {
      const t214: number = from << 1;
      t216 = whitePawnFrom[t214];
      t217 = whitePawnFrom[t214 | 1];
    } else {
      const t215: number = from << 1;
      t216 = blackPawnFrom[t215];
      t217 = blackPawnFrom[t215 | 1];
    }
    const hitsLo = t216;
    const hitsHi = t217;
    const t218: number = (us ^ WHITE) << 1;
    let targetsLo: number = (oneLo | twoLo | (hitsLo & p.bb[t218])) & allowedLo;
    let targetsHi: number = (oneHi | twoHi | (hitsHi & p.bb[t218 | 1])) & allowedHi;
    if (p.enPassant !== NO_SQUARE && ((hitsLo & (1 << p.enPassant) & ((p.enPassant >> 5) - 1)) | (hitsHi & (1 << p.enPassant) & -(p.enPassant >> 5))) !== 0 && enPassantLegal(p, from, p.enPassant)) {
      targetsLo |= (1 << p.enPassant) & ((p.enPassant >> 5) - 1);
      targetsHi |= (1 << p.enPassant) & -(p.enPassant >> 5);
    }
    high = targetsHi;
    return targetsLo;
  }
  const t219: number = us << 1;
  allowedLo &= ~p.bb[t219];
  allowedHi &= ~p.bb[t219 | 1];
  if (kind === KNIGHT) {
    const t220: number = from << 1;
    high = knightFrom[t220 | 1] & allowedHi;
    return knightFrom[t220] & allowedLo;
  }
  if (kind === BISHOP) {
    const t221: number = bishopAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
    high = sliderFrom[t221 + 1] & allowedHi;
    return sliderFrom[t221] & allowedLo;
  }
  if (kind === ROOK) {
    const t222: number = rookAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
    high = sliderFrom[t222 + 1] & allowedHi;
    return sliderFrom[t222] & allowedLo;
  }
  const t223: number = rookAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
  const t224: number = bishopAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
  high = (sliderFrom[t223 + 1] | sliderFrom[t224 + 1]) & allowedHi;
  return (sliderFrom[t223] | sliderFrom[t224]) & allowedLo;
}

// The flags of the move from -> to of a man of this kind.
function flagsOf(p: Position, kind: number, from: number, to: number): number {
  let t225: number;
  if (kind === PAWN) {
    if (to === p.enPassant) {
      return FLAG_EN_PASSANT;
    }
    if (to === from + 16 || from === to + 16) {
      return FLAG_DOUBLE;
    }
    return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
  }
  if (kind === KING && (t225 = p.side << 1, ((p.bb[t225] & (1 << to) & ((to >> 5) - 1)) | (p.bb[t225 | 1] & (1 << to) & -(to >> 5))) !== 0)) {
    return FLAG_CASTLE;
  }
  return 0;
}

// The pawns of the side to move that no move is left to, pins and checks aside.
function stuckPawns(p: Position): number {
  let t227: number, t228: number;
  if (p.enPassant !== NO_SQUARE) {
    high = 0;
    return 0;
  }
  const emptyLo = ~(p.bb[16] | p.bb[0]);
  const emptyHi = ~(p.bb[17] | p.bb[1]);
  const t226: number = (p.side ^ WHITE) << 1;
  const enemiesLo = p.bb[t226];
  const enemiesHi = p.bb[t226 | 1];
  if (p.side === WHITE) {
    const t8Lo: number = (enemiesLo >>> 8) | (enemiesHi << 24);
    const t8Hi: number = enemiesHi >>> 8;
    t227 = (emptyLo >>> 8) | (emptyHi << 24) | ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f);
    t228 = (emptyHi >>> 8) | ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t9Lo: number = enemiesLo << 8;
    const t9Hi: number = (enemiesHi << 8) | (enemiesLo >>> 24);
    t227 = (emptyLo << 8) | ((t9Lo << 1) & -0x01010102) | ((t9Lo >>> 1) & 0x7f7f7f7f);
    t228 = (emptyHi << 8) | (emptyLo >>> 24) | ((t9Hi << 1) & -0x01010102) | ((t9Hi >>> 1) & 0x7f7f7f7f);
  }
  const freeLo = t227;
  const freeHi = t228;
  const t229: number = (p.side | PAWN) << 1;
  high = p.bb[t229 | 1] & ~freeHi;
  return p.bb[t229] & ~freeLo;
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
const WRITE_MOVES_C = new Context();
function writeMoves(p: Position, out: Int32Array, at: number): number {
  look(p, WRITE_MOVES_C);
  let n: number = at;
  const t230: number = p.side << 1;
  const t231 = stuckPawns(p), t232 = high;
  let ownLo: number = p.bb[t230] & ~t231;
  let ownHi: number = p.bb[t230 | 1] & ~t232;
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
  let t238: number, t239: number, t242: number, t243: number, t244: number, t245: number;
  look(p, COUNT_MOVES_C);
  let n: number = 0;
  const t235: number = p.side << 1;
  let ownLo: number = p.bb[t235];
  let ownHi: number = p.bb[t235 | 1];
  const t236: number = (p.side | PAWN) << 1;
  const pawnsLo = p.bb[t236] & ~COUNT_MOVES_C.pinnedLo;
  const pawnsHi = p.bb[t236 | 1] & ~COUNT_MOVES_C.pinnedHi;
  if (p.enPassant === NO_SQUARE) {   // the pawns that are not pinned, all at once
    const white = p.side === WHITE;
    const emptyLo = ~(p.bb[16] | p.bb[0]);
    const emptyHi = ~(p.bb[17] | p.bb[1]);
    const t237: number = (p.side ^ WHITE) << 1;
    const enemiesLo = p.bb[t237];
    const enemiesHi = p.bb[t237 | 1];
    const lastLo = white ? 0 : 0x000000ff;
    const lastHi = white ? -0x01000000 : 0;
    if (white) {
      t238 = pawnsLo << 8;
      t239 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t238 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t239 = pawnsHi >>> 8;
    }
    let oneLo: number = t238 & emptyLo;
    let oneHi: number = t239 & emptyHi;
    if (white) {
      const t240: number = oneLo & 0x00ff0000;
      t242 = t240 << 8;
      t243 = t240 >>> 24;
    } else {
      const t241: number = oneHi & 0x0000ff00;
      t242 = t241 << 24;
      t243 = t241 >>> 8;
    }
    const twoLo = t242 & emptyLo & COUNT_MOVES_C.evadeLo;
    const twoHi = t243 & emptyHi & COUNT_MOVES_C.evadeHi;
    if (white) {
      t244 = pawnsLo << 8;
      t245 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t244 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t245 = pawnsHi >>> 8;
    }
    const upLo = t244;
    const upHi = t245;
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
  let t250: number, t251: number;
  look(p, STANDING_C);
  const us = p.side;
  const t248: number = us << 1;
  const ownLo = p.bb[t248];
  const ownHi = p.bb[t248 | 1];
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  if (STANDING_C.checks === 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
    const freeLo = ~STANDING_C.pinnedLo;
    const freeHi = ~STANDING_C.pinnedHi;
    const t249: number = (us | PAWN) << 1;
    const pawnsLo = p.bb[t249] & freeLo;
    const pawnsHi = p.bb[t249 | 1] & freeHi;
    if (us === WHITE) {
      t250 = pawnsLo << 8;
      t251 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t250 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t251 = pawnsHi >>> 8;
    }
    if (((t250 & ~occLo) | (t251 & ~occHi)) !== 0) {
      return PLAYING;
    }
    const t252: number = (us | KNIGHT) << 1;
    let wLo: number = p.bb[t252] & freeLo;
    let wHi: number = p.bb[t252 | 1] & freeHi;
    while ((wLo | wHi) !== 0) {
      const t253: number = lsb(wLo, wHi) << 1;
      if (((knightFrom[t253] & ~ownLo) | (knightFrom[t253 | 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
    const t254: number = (us | BISHOP) << 1;
    const t255: number = (us | QUEEN) << 1;
    wLo = (p.bb[t254] | p.bb[t255]) & freeLo;
    wHi = (p.bb[t254 | 1] | p.bb[t255 | 1]) & freeHi;
    while ((wLo | wHi) !== 0) {
      const t256: number = bishopAt(lsb(wLo, wHi), occLo, occHi);
      if (((sliderFrom[t256] & ~ownLo) | (sliderFrom[t256 + 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
    const t257: number = (us | ROOK) << 1;
    const t258: number = (us | QUEEN) << 1;
    wLo = (p.bb[t257] | p.bb[t258]) & freeLo;
    wHi = (p.bb[t257 | 1] | p.bb[t258 | 1]) & freeHi;
    while ((wLo | wHi) !== 0) {
      const t259: number = rookAt(lsb(wLo, wHi), occLo, occHi);
      if (((sliderFrom[t259] & ~ownLo) | (sliderFrom[t259 + 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
  }
  const t260 = kingTargets(p, STANDING_C), t261 = high;
  if ((t260 | t261) !== 0) {
    return PLAYING;
  }
  if (STANDING_C.checks === 2 && p.enPassant === NO_SQUARE) {
    return MATED;
  }
  const t262 = stuckPawns(p), t263 = high;
  let restLo: number = ownLo & ~t262 & ~((1 << STANDING_C.king) & ((STANDING_C.king >> 5) - 1));
  let restHi: number = ownHi & ~t263 & ~((1 << STANDING_C.king) & -(STANDING_C.king >> 5));
  while ((restLo | restHi) !== 0) {
    const t264 = targetsOf(p, lsb(restLo, restHi), STANDING_C), t265 = high;
    if ((t264 | t265) !== 0) {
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
    const t266: number = man << 1;
    p.bb[t266] ^= fLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1));
    p.bb[t266 | 1] ^= fHi ^ ((1 << kingTo) & -(kingTo >> 5));
    const t267: number = rook << 1;
    p.bb[t267] ^= tLo ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t267 | 1] ^= tHi ^ ((1 << rookTo) & -(rookTo >> 5));
    const t268: number = us << 1;
    p.bb[t268] ^= fLo ^ tLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1)) ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t268 | 1] ^= fHi ^ tHi ^ ((1 << kingTo) & -(kingTo >> 5)) ^ ((1 << rookTo) & -(rookTo >> 5));
    p.board[from] = 0;
    p.board[to] = 0;
    p.board[kingTo] = man;
    p.board[rookTo] = rook;
    p.halfmove = halfmove + 1;
  } else {
    captured = p.board[to];
    if (captured !== 0) {
      const t269: number = captured << 1;
      p.bb[t269] ^= tLo;
      p.bb[t269 | 1] ^= tHi;
      const t270: number = them << 1;
      p.bb[t270] ^= tLo;
      p.bb[t270 | 1] ^= tHi;
    } else if ((flags & FLAG_EN_PASSANT) !== 0) {
      const t271: number = (them | PAWN) << 1;
      const t272: number = to ^ 8;
      p.bb[t271] ^= (1 << t272) & ((t272 >> 5) - 1);
      p.bb[t271 | 1] ^= (1 << t272) & -(t272 >> 5);
      const t273: number = them << 1;
      const t274: number = to ^ 8;
      p.bb[t273] ^= (1 << t274) & ((t274 >> 5) - 1);
      p.bb[t273 | 1] ^= (1 << t274) & -(t274 >> 5);
      p.board[to ^ 8] = 0;
    }
    const now = (flags & FLAG_PROMOTION) !== 0 ? us | promotion : man;
    const t275: number = man << 1;
    p.bb[t275] ^= fLo;
    p.bb[t275 | 1] ^= fHi;
    const t276: number = now << 1;
    p.bb[t276] ^= tLo;
    p.bb[t276 | 1] ^= tHi;
    const t277: number = us << 1;
    p.bb[t277] ^= fLo | tLo;
    p.bb[t277 | 1] ^= fHi | tHi;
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
  const t278: number = enPassant + 1;
  high = (t278 >>> 4) | (halfmove << 3);
  return move | (man << 16) | (captured << 20) | (castling << 24) | (t278 << 28);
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
    const t279: number = man << 1;
    p.bb[t279] ^= fLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1));
    p.bb[t279 | 1] ^= fHi ^ ((1 << kingTo) & -(kingTo >> 5));
    const t280: number = rook << 1;
    p.bb[t280] ^= tLo ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t280 | 1] ^= tHi ^ ((1 << rookTo) & -(rookTo >> 5));
    const t281: number = us << 1;
    p.bb[t281] ^= fLo ^ tLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1)) ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t281 | 1] ^= fHi ^ tHi ^ ((1 << kingTo) & -(kingTo >> 5)) ^ ((1 << rookTo) & -(rookTo >> 5));
    p.board[kingTo] = 0;
    p.board[rookTo] = 0;
    p.board[from] = man;
    p.board[to] = rook;
  } else {
    const t282: number = p.board[to] << 1;
    p.bb[t282] ^= tLo;
    p.bb[t282 | 1] ^= tHi;
    const t283: number = man << 1;
    p.bb[t283] ^= fLo;
    p.bb[t283 | 1] ^= fHi;
    const t284: number = us << 1;
    p.bb[t284] ^= fLo | tLo;
    p.bb[t284 | 1] ^= fHi | tHi;
    p.board[from] = man;
    p.board[to] = captured;
    if (captured !== 0) {
      const t285: number = captured << 1;
      p.bb[t285] ^= tLo;
      p.bb[t285 | 1] ^= tHi;
      const t286: number = them << 1;
      p.bb[t286] ^= tLo;
      p.bb[t286 | 1] ^= tHi;
    } else if ((flags & FLAG_EN_PASSANT) !== 0) {
      const t287: number = (them | PAWN) << 1;
      const t288: number = to ^ 8;
      p.bb[t287] ^= (1 << t288) & ((t288 >> 5) - 1);
      p.bb[t287 | 1] ^= (1 << t288) & -(t288 >> 5);
      const t289: number = them << 1;
      const t290: number = to ^ 8;
      p.bb[t289] ^= (1 << t290) & ((t290 >> 5) - 1);
      p.bb[t289 | 1] ^= (1 << t290) & -(t290 >> 5);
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
  let t296: number, t297: number;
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
        const t291: number = p.castlingRook[i];
        middleLo |= (1 << t291) & ((t291 >> 5) - 1);
        middleHi |= (1 << t291) & -(t291 >> 5);
      }
    }
  }
  if (p.enPassant !== NO_SQUARE) {
    lastLo |= (1 << p.enPassant) & ((p.enPassant >> 5) - 1);
    lastHi |= (1 << p.enPassant) & -(p.enPassant >> 5);
  }
  const t292: number = at << 1;
  out[t292] = pawnsLo | queensLo | rooksLo;
  out[t292 | 1] = pawnsHi | queensHi | rooksHi;
  const t293: number = (at + 1) << 1;
  out[t293] = middleLo;
  out[t293 | 1] = middleHi;
  const t294: number = (at + 2) << 1;
  out[t294] = knightsLo | rooksLo | bishopsLo;
  out[t294 | 1] = knightsHi | rooksHi | bishopsHi;
  const t295: number = (at + 3) << 1;
  if (p.side === WHITE) {
    t296 = lastLo;
    t297 = lastHi;
  } else {
    t296 = ~lastLo;
    t297 = ~lastHi;
  }
  out[t295] = t296;
  out[t295 | 1] = t297;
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
      const t298: number = i << 1;
      s.slots[t298] = 0;
      s.slots[t298 | 1] = 0;
    }
    for (let i = 0; i < (SLOT << s.spareRoom); i++) {
      const t299: number = i << 1;
      s.spare[t299] = 0;
      s.spare[t299 | 1] = 0;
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
  let t307: number, t308: number, t309: number, t306: number, t304: number, t305: number;
  const t300: number = at << 1;
  const aLo = k[t300];
  const aHi = k[t300 | 1];
  const t301: number = (at + 1) << 1;
  const bLo = k[t301];
  const bHi = k[t301 | 1];
  const t302: number = (at + 2) << 1;
  const cLo = k[t302];
  const cHi = k[t302 | 1];
  const t303: number = (at + 3) << 1;
  const dLo = k[t303];
  const dHi = k[t303 | 1];
  let slot: number = codeHash(aLo, aHi, bLo, bHi, cLo, cHi, dLo, dHi, s.bits);
  const last = (1 << s.bits) - 1;
  let i: number = SLOT * slot;
  while ((t304 = i << 1, t305 = s.slots[t304 | 1], ((s.slots[t304] >>> 16) | (t305 << 16)) === s.generation && (t306 = (i + 1) << 1, s.slots[t306] !== aLo || s.slots[t306 | 1] !== aHi || (t307 = (i + 2) << 1, s.slots[t307] !== bLo || s.slots[t307 | 1] !== bHi) || (t308 = (i + 3) << 1, s.slots[t308] !== cLo || s.slots[t308 | 1] !== cHi) || (t309 = (i + 4) << 1, s.slots[t309] !== dLo || s.slots[t309 | 1] !== dHi)))) {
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
    const t310: number = i << 1;
    const t311: number = old[t310 | 1];
    if (((old[t310] >>> 16) | (t311 << 16)) !== before) {
      continue;
    }
    const to = setFind(s, old, i + 1);
    const t312: number = to << 1;
    const t313: number = s.generation;
    const t314: number = i << 1;
    s.slots[t312] = (t313 << 16) | (old[t314] & 0x0000ffff);
    s.slots[t312 | 1] = t313 >>> 16;
    for (let j = 1; j < SLOT; j++) {
      const t315: number = (to + j) << 1;
      const t316: number = (i + j) << 1;
      s.slots[t315] = old[t316];
      s.slots[t315 | 1] = old[t316 | 1];
    }
  }
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
function setPut(s: PositionSet, k: Int32Array, at: number, tag: number): number {
  const i = setFind(s, k, at);
  const t319: number = i << 1;
  const t320: number = s.slots[t319 | 1];
  if (((s.slots[t319] >>> 16) | (t320 << 16)) === s.generation) {
    const t321: number = i << 1;
    return s.slots[t321] & 0x0000ffff;
  }
  const t322: number = i << 1;
  const t323: number = s.generation;
  s.slots[t322] = (t323 << 16) | tag;
  s.slots[t322 | 1] = t323 >>> 16;
  for (let j = 0; j < WORDS; j++) {
    const t324: number = (i + 1 + j) << 1;
    const t325: number = (at + j) << 1;
    s.slots[t324] = k[t325];
    s.slots[t324 | 1] = k[t325 | 1];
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
  const t326: number = i << 1;
  const t327: number = s.generation;
  s.slots[t326] = (t327 << 16) | tag;
  s.slots[t326 | 1] = t327 >>> 16;
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE = 1;
const ASK_BLACK = 2;

// The material test: has the mater of `flagged` too little material to mate at all?
function materialTest(p: Position, flagged: number): boolean {
  let t335: number;
  const mater = flagged ^ WHITE;
  const t328: number = (mater | ROOK) << 1;
  const t329: number = (mater | QUEEN) << 1;
  if ((p.bb[t328] | p.bb[t329] | p.bb[t328 | 1] | p.bb[t329 | 1]) !== 0) {
    return false;
  }
  const t330: number = (mater | KNIGHT) << 1;
  const knightsLo = p.bb[t330];
  const knightsHi = p.bb[t330 | 1];
  const t331: number = (mater | BISHOP) << 1;
  const bishopsLo = p.bb[t331];
  const bishopsHi = p.bb[t331 | 1];
  if ((knightsLo | bishopsLo | knightsHi | bishopsHi) === 0) {
    const t332: number = (mater | PAWN) << 1;
    return (p.bb[t332] | p.bb[t332 | 1]) === 0;
  }
  if ((p.bb[18] | p.bb[2] | p.bb[19] | p.bb[3]) !== 0) {
    return false;
  }
  const t333: number = (flagged | KNIGHT) << 1;
  const ownKnightsLo = p.bb[t333];
  const ownKnightsHi = p.bb[t333 | 1];
  const t334: number = (flagged | BISHOP) << 1;
  const ownBishopsLo = p.bb[t334];
  const ownBishopsHi = p.bb[t334 | 1];
  if ((knightsLo | knightsHi) !== 0) {
    return (bishopsLo | bishopsHi) === 0 && !(((knightsLo & (knightsLo - 1)) | (knightsLo !== 0 ? knightsHi : knightsHi & (knightsHi - 1))) !== 0) && (t335 = (flagged | ROOK) << 1, (ownKnightsLo | ownBishopsLo | p.bb[t335] | ownKnightsHi | ownBishopsHi | p.bb[t335 | 1]) === 0);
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
  const t340: boolean = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
  const t341: boolean = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
  high = (t340 ? 0x55aa55aa : 0) | (t341 ? -0x55aa55ab : 0);
  return (t340 ? 0x55aa55aa : 0) | (t341 ? -0x55aa55ab : 0);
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
  const t342 = twinSquares(c.wbLo, c.wbHi), t343 = high;
  c.wTwinLo = t342;
  c.wTwinHi = t343;
  const t344 = twinSquares(c.bbLo, c.bbHi), t345 = high;
  c.bTwinLo = t344;
  c.bTwinHi = t345;
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
function netCatches(hitsLo: number, hitsHi: number, kingLo: number, kingHi: number, bishopsLo: number, bishopsHi: number, coneLo: number, coneHi: number, materLo: number, materHi: number, boxedLo: number, boxedHi: number, twinsLo: number, twinsHi: number): boolean {
  const t346 = zone(materLo, materHi), t347 = high;
  const freeLo = ~(coneLo | boxedLo | t346 | hitsLo);
  const freeHi = ~(coneHi | boxedHi | t347 | hitsHi);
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
    const t10Lo: number = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
    const t10Hi: number = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
    const t11Lo: number = (s.bConeLo >>> 8) | (s.bConeHi << 24);
    const t11Hi: number = s.bConeHi >>> 8;
    const hitsLo = ((t10Lo << 1) & -0x01010102) | ((t10Lo >>> 1) & 0x7f7f7f7f) | ((t11Lo << 1) & -0x01010102) | ((t11Lo >>> 1) & 0x7f7f7f7f);
    const hitsHi = ((t10Hi << 1) & -0x01010102) | ((t10Hi >>> 1) & 0x7f7f7f7f) | ((t11Hi << 1) & -0x01010102) | ((t11Hi >>> 1) & 0x7f7f7f7f);
    if (netCatches(hitsLo, hitsHi, s.wKingLo, s.wKingHi, s.wBishLo, s.wBishHi, s.wConeLo, s.wConeHi, s.bKingLo, s.bKingHi, s.boxedLo, s.boxedHi, c.wTwinLo, c.wTwinHi)) {
      leaks |= ASK_WHITE;
    }
  }
  if ((ask & ASK_BLACK) !== 0) {
    const t12Lo: number = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
    const t12Hi: number = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
    const t13Lo: number = s.wConeLo << 8;
    const t13Hi: number = (s.wConeHi << 8) | (s.wConeLo >>> 24);
    const hitsLo = ((t12Lo << 1) & -0x01010102) | ((t12Lo >>> 1) & 0x7f7f7f7f) | ((t13Lo << 1) & -0x01010102) | ((t13Lo >>> 1) & 0x7f7f7f7f);
    const hitsHi = ((t12Hi << 1) & -0x01010102) | ((t12Hi >>> 1) & 0x7f7f7f7f) | ((t13Hi << 1) & -0x01010102) | ((t13Hi >>> 1) & 0x7f7f7f7f);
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
  const t349: number = bishopAt(from, blockLo, blockHi);
  return ((sliderFrom[t349] & squaresLo) | (sliderFrom[t349 + 1] & squaresHi)) !== 0;
}

function stalemateGuard(takenLo: number, takenHi: number, reachLo: number, reachHi: number, shutLo: number, shutHi: number, enemyKingLo: number, enemyKingHi: number, enemyBishops: boolean, blockLo: number, blockHi: number): number {
  let guardLo: number = 0;
  let guardHi: number = 0;
  while ((takenLo | takenHi) !== 0) {
    const sq = lsb(takenLo, takenHi);
    const pawnLo = (1 << sq) & ((sq >> 5) - 1);
    const pawnHi = (1 << sq) & -(sq >> 5);
    const t350: number = sq << 1;
    const nearLo = kingFrom[t350];
    const nearHi = kingFrom[t350 | 1];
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
      const t351: number = k << 1;
      if (((kingFrom[t351] & ~closedLo) | (kingFrom[t351 | 1] & ~closedHi)) !== 0) {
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
  let t352: number, t353: number, t355: number, t356: number, t358: number, t359: number, t18Lo: number;
  let t18Hi: number, t19Lo: number, t19Hi: number;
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
    const t14Lo: number = kingLo << 8;
    const t14Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t352 = ((t14Lo << 1) & -0x01010102) | ((t14Lo >>> 1) & 0x7f7f7f7f);
    t353 = ((t14Hi << 1) & -0x01010102) | ((t14Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t15Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t15Hi: number = kingHi >>> 8;
    t352 = ((t15Lo << 1) & -0x01010102) | ((t15Lo >>> 1) & 0x7f7f7f7f);
    t353 = ((t15Hi << 1) & -0x01010102) | ((t15Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t352 & pawnsLo;
  const checkingHi = t353 & pawnsHi;
  if ((checkingLo | checkingHi) === 0) {
    high = kingHi;
    return kingLo;
  }
  const t354: number = lsb(kingLo, kingHi) << 1;
  if (!white) {
    const t16Lo: number = pawnsLo << 8;
    const t16Hi: number = (pawnsHi << 8) | (pawnsLo >>> 24);
    t355 = ((t16Lo << 1) & -0x01010102) | ((t16Lo >>> 1) & 0x7f7f7f7f);
    t356 = ((t16Hi << 1) & -0x01010102) | ((t16Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t17Lo: number = (pawnsLo >>> 8) | (pawnsHi << 24);
    const t17Hi: number = pawnsHi >>> 8;
    t355 = ((t17Lo << 1) & -0x01010102) | ((t17Lo >>> 1) & 0x7f7f7f7f);
    t356 = ((t17Hi << 1) & -0x01010102) | ((t17Hi >>> 1) & 0x7f7f7f7f);
  }
  const t357: number = lsb(enemyLo, enemyHi) << 1;
  const stepsLo = kingFrom[t354] & ~ownLo & ~t355 & ~kingFrom[t357];
  const stepsHi = kingFrom[t354 | 1] & ~ownHi & ~t356 & ~kingFrom[t357 | 1];
  if ((stepsLo | stepsHi) === 0 || ((!white ? (t18Lo = checkingLo << 8, t18Hi = (checkingHi << 8) | (checkingLo >>> 24), t358 = ((t18Lo << 1) & -0x01010102) | ((t18Lo >>> 1) & 0x7f7f7f7f), t359 = ((t18Hi << 1) & -0x01010102) | ((t18Hi >>> 1) & 0x7f7f7f7f)) : (t19Lo = (checkingLo >>> 8) | (checkingHi << 24), t19Hi = checkingHi >>> 8, t358 = ((t19Lo << 1) & -0x01010102) | ((t19Lo >>> 1) & 0x7f7f7f7f), t359 = ((t19Hi << 1) & -0x01010102) | ((t19Hi >>> 1) & 0x7f7f7f7f))), ((t358 & ownLo) | (t359 & ownHi)) !== 0)) {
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
  let t367: number, t368: number, t371: number, t372: number, t375: number, t376: number, t379: number;
  let t380: number;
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
  const t360 = fillNorth(wpLo, wpHi, ~((bpLo & ~wkLo) | frozenLo), ~((bpHi & ~wkHi) | frozenHi)), t361 = high;
  const t20Lo: number = t360;
  const t20Hi: number = t361;
  const t362 = fillSouth(bpLo, bpHi, ~((wpLo & ~bkLo) | frozenLo), ~((wpHi & ~bkHi) | frozenHi)), t363 = high;
  const t21Lo: number = t362;
  const t21Hi: number = t363;
  const t364: number = ((t20Lo << 1) & -0x01010102) | ((t20Lo >>> 1) & 0x7f7f7f7f);
  if (((t21Lo & 0x000000ff) | ((t364 << 8) & t21Lo) | (t20Hi & -0x01000000) | ((((((t20Hi << 1) & -0x01010102) | ((t20Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t364 >>> 24)) & t21Hi)) !== 0) {
    return false;
  }
  if (whiteFrozen) {
    const t365 = zone(wkLo, wkHi), t366 = high;
    t367 = t365;
    t368 = t366;
  } else {
    t367 = 0;
    t368 = 0;
  }
  const nearWhiteLo = t367;
  const nearWhiteHi = t368;
  if (blackFrozen) {
    const t369 = zone(bkLo, bkHi), t370 = high;
    t371 = t369;
    t372 = t370;
  } else {
    t371 = 0;
    t372 = 0;
  }
  const nearBlackLo = t371;
  const nearBlackHi = t372;
  if ((frozenLo | frozenHi) === 0 && c.side === WHITE) {
    const t373 = checkSeed(c), t374 = high;
    t375 = t373;
    t376 = t374;
  } else {
    t375 = wkLo;
    t376 = wkHi;
  }
  const wSeedLo = t375;
  const wSeedHi = t376;
  if ((frozenLo | frozenHi) === 0 && c.side === BLACK) {
    const t377 = checkSeed(c), t378 = high;
    t379 = t377;
    t380 = t378;
  } else {
    t379 = bkLo;
    t380 = bkHi;
  }
  const bSeedLo = t379;
  const bSeedHi = t380;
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
    const t381: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t381 << 24));
    const wfHi = wFixedHi & wWallHi & (t381 >>> 8);
    const t382: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t382 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t382 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    const t22Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t22Hi: number = bfHi >>> 8;
    const bHitsLo = ((t22Lo << 1) & -0x01010102) | ((t22Lo >>> 1) & 0x7f7f7f7f);
    const bHitsHi = ((t22Hi << 1) & -0x01010102) | ((t22Hi >>> 1) & 0x7f7f7f7f);
    const t23Lo: number = wfLo << 8;
    const t23Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const wHitsLo = ((t23Lo << 1) & -0x01010102) | ((t23Lo >>> 1) & 0x7f7f7f7f);
    const wHitsHi = ((t23Hi << 1) & -0x01010102) | ((t23Hi >>> 1) & 0x7f7f7f7f);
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
    const t24Lo: number = bTakeLo | bLo;
    const t24Hi: number = bTakeHi | bHi;
    const t383 = fillSouth(t24Lo & ~bWallLo, t24Hi & ~bWallHi, ~bWallLo, ~bWallHi), t384 = high;
    const btLo = t24Lo | (t383 >>> 8) | (t384 << 24);
    const btHi = t24Hi | (t384 >>> 8);
    const t25Lo: number = wTakeLo | wLo;
    const t25Hi: number = wTakeHi | wHi;
    const t385 = fillNorth(t25Lo & ~wWallLo, t25Hi & ~wWallHi, ~wWallLo, ~wWallHi), t386 = high;
    const wtLo = t25Lo | (t385 << 8);
    const wtHi = t25Hi | (t386 << 8) | (t385 >>> 24);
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
      const t387 = stalemateGuard(wTakenLo, wTakenHi, wLo, wHi, wfLo | bHitsLo, wfHi | bHitsHi, bLo, bHi, (c.bbLo | c.bbHi) !== 0, blockLo, blockHi), t388 = high;
      wgLo = t387;
      wgHi = t388;
    }
    if ((c.bbLo | c.bbHi) === 0 && (bTakenLo | bTakenHi) !== 0 && bpLo === bfLo && bpHi === bfHi) {
      const t389 = stalemateGuard(bTakenLo, bTakenHi, bLo, bHi, bfLo | wHitsLo, bfHi | wHitsHi, wLo, wHi, (c.wbLo | c.wbHi) !== 0, blockLo, blockHi), t390 = high;
      bgLo = t389;
      bgHi = t390;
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
    const t26Lo: number = (bFixedLo >>> 8) | (bFixedHi << 24);
    const t26Hi: number = bFixedHi >>> 8;
    const wOpenLo = ~(wFixedLo | ((t26Lo << 1) & -0x01010102) | ((t26Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | (bpLo & bGuardLo));
    const wOpenHi = ~(wFixedHi | ((t26Hi << 1) & -0x01010102) | ((t26Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | (bpHi & bGuardHi));
    const t27Lo: number = wFixedLo << 8;
    const t27Hi: number = (wFixedHi << 8) | (wFixedLo >>> 24);
    const bOpenLo = ~(bFixedLo | ((t27Lo << 1) & -0x01010102) | ((t27Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | (wpLo & wGuardLo));
    const bOpenHi = ~(bFixedHi | ((t27Hi << 1) & -0x01010102) | ((t27Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | (wpHi & wGuardHi));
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
  const t395: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t395 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t395 >>> 24)) & bConeHi)) !== 0) {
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
    const t28Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
    const t28Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t29Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t29Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t28Lo << 1) & -0x01010102) | ((t28Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t29Lo << 1) & -0x01010102) | ((t29Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t28Hi << 1) & -0x01010102) | ((t28Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t29Hi << 1) & -0x01010102) | ((t29Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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
  let t398: number, t399: number, t402: number, t403: number;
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
    const t396 = zone(wkLo, wkHi), t397 = high;
    t398 = t396;
    t399 = t397;
  } else {
    t398 = 0;
    t399 = 0;
  }
  const nearWhiteLo = t398;
  const nearWhiteHi = t399;
  if (blackFrozen) {
    const t400 = zone(bkLo, bkHi), t401 = high;
    t402 = t400;
    t403 = t401;
  } else {
    t402 = 0;
    t403 = 0;
  }
  const nearBlackLo = t402;
  const nearBlackHi = t403;
  const t404 = fillNorth(wpLo, wpHi, ~((bpLo & ~g.wTakeLo) | wallLo), ~((bpHi & ~g.wTakeHi) | wallHi)), t405 = high;
  const t30Lo: number = t404;
  const t30Hi: number = t405;
  const t406 = fillSouth(bpLo, bpHi, ~((wpLo & ~g.bTakeLo) | wallLo), ~((wpHi & ~g.bTakeHi) | wallHi)), t407 = high;
  const t31Lo: number = t406;
  const t31Hi: number = t407;
  const t408: number = ((t30Lo << 1) & -0x01010102) | ((t30Lo >>> 1) & 0x7f7f7f7f);
  if (((t31Lo & 0x000000ff) | ((t408 << 8) & t31Lo) | (t30Hi & -0x01000000) | ((((((t30Hi << 1) & -0x01010102) | ((t30Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t408 >>> 24)) & t31Hi)) !== 0) {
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
    const t409: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t409 << 24));
    const wfHi = wFixedHi & wWallHi & (t409 >>> 8);
    const t410: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t410 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t410 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    let wLo: number = wKingLo;
    let wHi: number = wKingHi;
    let bLo: number = bKingLo;
    let bHi: number = bKingHi;
    const t32Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t32Hi: number = bfHi >>> 8;
    const wOpenLo = ~(wfLo | ((t32Lo << 1) & -0x01010102) | ((t32Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo);
    const wOpenHi = ~(wfHi | ((t32Hi << 1) & -0x01010102) | ((t32Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi);
    const t33Lo: number = wfLo << 8;
    const t33Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bOpenLo = ~(bfLo | ((t33Lo << 1) & -0x01010102) | ((t33Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo);
    const bOpenHi = ~(bfHi | ((t33Hi << 1) & -0x01010102) | ((t33Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi);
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
    const t34Lo: number = bTakeLo | bLo;
    const t34Hi: number = bTakeHi | bHi;
    const t411 = fillSouth(t34Lo & ~bWallLo, t34Hi & ~bWallHi, ~bWallLo, ~bWallHi), t412 = high;
    const btLo = t34Lo | (t411 >>> 8) | (t412 << 24);
    const btHi = t34Hi | (t412 >>> 8);
    const t35Lo: number = wTakeLo | wLo;
    const t35Hi: number = wTakeHi | wHi;
    const t413 = fillNorth(t35Lo & ~wWallLo, t35Hi & ~wWallHi, ~wWallLo, ~wWallHi), t414 = high;
    const wtLo = t35Lo | (t413 << 8);
    const wtHi = t35Hi | (t414 << 8) | (t413 >>> 24);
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
  const t419: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t419 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t419 >>> 24)) & bConeHi)) !== 0) {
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
    const t36Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
    const t36Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t37Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t37Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t36Lo << 1) & -0x01010102) | ((t36Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t37Lo << 1) & -0x01010102) | ((t37Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t36Hi << 1) & -0x01010102) | ((t36Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t37Hi << 1) & -0x01010102) | ((t37Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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
  let t426: number, t427: number;
  for (let i = 0; i < k; i++) {
    const t420: number = i << 1;
    const t421: number = lsb(gapsLo, gapsHi);
    FAMILIES_PROVE_GAP[t420] = (1 << t421) & ((t421 >> 5) - 1);
    FAMILIES_PROVE_GAP[t420 | 1] = (1 << t421) & -(t421 >> 5);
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
        const t422: number = i << 1;
        const t423: number = FAMILIES_PROVE_GAP[t422 | 1];
        t426 = (FAMILIES_PROVE_GAP[t422] >>> 8) | (t423 << 24);
        t427 = t423 >>> 8;
      } else {
        const t424: number = i << 1;
        const t425: number = FAMILIES_PROVE_GAP[t424];
        t426 = t425 << 8;
        t427 = (FAMILIES_PROVE_GAP[t424 | 1] << 8) | (t425 >>> 24);
      }
      const pawnLo = t426;
      const pawnHi = t427;
      rest = Math.trunc(rest / 3);
      if (state === 0) {
        const t428: number = i << 1;
        FAMILIES_PROVE_G.wallLo |= FAMILIES_PROVE_GAP[t428];
        FAMILIES_PROVE_G.wallHi |= FAMILIES_PROVE_GAP[t428 | 1];
        const t429: number = i << 1;
        const t430: number = FAMILIES_PROVE_GAP[t429 | 1];
        const t431: number = i << 1;
        const t432: number = FAMILIES_PROVE_GAP[t431];
        heldLo |= (FAMILIES_PROVE_GAP[t429] >>> 8) | (t430 << 24) | (t432 << 8);
        heldHi |= (t430 >>> 8) | (FAMILIES_PROVE_GAP[t431 | 1] << 8) | (t432 >>> 24);
        continue;
      }
      if (state === 1) {
        const t433: number = i << 1;
        FAMILIES_PROVE_G.wpLo = (FAMILIES_PROVE_G.wpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t433];
        FAMILIES_PROVE_G.wpHi = (FAMILIES_PROVE_G.wpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t433 | 1];
      } else {
        const t434: number = i << 1;
        FAMILIES_PROVE_G.bpLo = (FAMILIES_PROVE_G.bpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t434];
        FAMILIES_PROVE_G.bpHi = (FAMILIES_PROVE_G.bpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t434 | 1];
      }
      const from = 6 * (f - state * POWER_OF_3[i]);
      const t435: number = from << 1;
      const t436: number = i << 1;
      FAMILIES_PROVE_G.wKingLo |= FAMILIES_PROVE_SETS[t435] & ~FAMILIES_PROVE_GAP[t436];
      FAMILIES_PROVE_G.wKingHi |= FAMILIES_PROVE_SETS[t435 | 1] & ~FAMILIES_PROVE_GAP[t436 | 1];
      const t437: number = (from + 1) << 1;
      const t438: number = i << 1;
      FAMILIES_PROVE_G.bKingLo |= FAMILIES_PROVE_SETS[t437] & ~FAMILIES_PROVE_GAP[t438];
      FAMILIES_PROVE_G.bKingHi |= FAMILIES_PROVE_SETS[t437 | 1] & ~FAMILIES_PROVE_GAP[t438 | 1];
      const t439: number = (from + 2) << 1;
      FAMILIES_PROVE_G.wTakeLo |= FAMILIES_PROVE_SETS[t439];
      FAMILIES_PROVE_G.wTakeHi |= FAMILIES_PROVE_SETS[t439 | 1];
      const t440: number = (from + 3) << 1;
      FAMILIES_PROVE_G.bTakeLo |= FAMILIES_PROVE_SETS[t440];
      FAMILIES_PROVE_G.bTakeHi |= FAMILIES_PROVE_SETS[t440 | 1];
      const t441: number = (from + 4) << 1;
      const t442: number = i << 1;
      FAMILIES_PROVE_G.wBishLo |= FAMILIES_PROVE_SETS[t441] & ~FAMILIES_PROVE_GAP[t442];
      FAMILIES_PROVE_G.wBishHi |= FAMILIES_PROVE_SETS[t441 | 1] & ~FAMILIES_PROVE_GAP[t442 | 1];
      const t443: number = (from + 5) << 1;
      const t444: number = i << 1;
      FAMILIES_PROVE_G.bBishLo |= FAMILIES_PROVE_SETS[t443] & ~FAMILIES_PROVE_GAP[t444];
      FAMILIES_PROVE_G.bBishHi |= FAMILIES_PROVE_SETS[t443 | 1] & ~FAMILIES_PROVE_GAP[t444 | 1];
    }
    ask = familyProves(c, FAMILIES_PROVE_G, frozenLo, frozenHi, heldLo, heldHi, ask);
    const t445: number = (6 * f) << 1;
    FAMILIES_PROVE_SETS[t445] = FAMILIES_PROVE_G.wKingLo;
    FAMILIES_PROVE_SETS[t445 | 1] = FAMILIES_PROVE_G.wKingHi;
    const t446: number = (6 * f + 1) << 1;
    FAMILIES_PROVE_SETS[t446] = FAMILIES_PROVE_G.bKingLo;
    FAMILIES_PROVE_SETS[t446 | 1] = FAMILIES_PROVE_G.bKingHi;
    const t447: number = (6 * f + 2) << 1;
    FAMILIES_PROVE_SETS[t447] = FAMILIES_PROVE_G.wTakeLo;
    FAMILIES_PROVE_SETS[t447 | 1] = FAMILIES_PROVE_G.wTakeHi;
    const t448: number = (6 * f + 3) << 1;
    FAMILIES_PROVE_SETS[t448] = FAMILIES_PROVE_G.bTakeLo;
    FAMILIES_PROVE_SETS[t448 | 1] = FAMILIES_PROVE_G.bTakeHi;
    const t449: number = (6 * f + 4) << 1;
    FAMILIES_PROVE_SETS[t449] = FAMILIES_PROVE_G.wBishLo;
    FAMILIES_PROVE_SETS[t449 | 1] = FAMILIES_PROVE_G.wBishHi;
    const t450: number = (6 * f + 5) << 1;
    FAMILIES_PROVE_SETS[t450] = FAMILIES_PROVE_G.bBishLo;
    FAMILIES_PROVE_SETS[t450 | 1] = FAMILIES_PROVE_G.bBishHi;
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
  const t38Lo: number = (queensLo << 8) | (queensLo >>> 8) | (queensHi << 24);
  const t38Hi: number = (queensHi << 8) | (queensLo >>> 24) | (queensHi >>> 8);
  let stepsLo: number = ((straightLo << 1) & -0x01010102) | ((straightLo >>> 1) & 0x7f7f7f7f) | (straightLo << 8) | (straightLo >>> 8) | (straightHi << 24) | ((t38Lo << 1) & -0x01010102) | ((t38Lo >>> 1) & 0x7f7f7f7f);
  let stepsHi: number = ((straightHi << 1) & -0x01010102) | ((straightHi >>> 1) & 0x7f7f7f7f) | (straightHi << 8) | (straightLo >>> 24) | (straightHi >>> 8) | ((t38Hi << 1) & -0x01010102) | ((t38Hi >>> 1) & 0x7f7f7f7f);
  if (((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0) {
    high = 0;
    return 0;
  }
  while ((knightsLo | knightsHi) !== 0) {
    const t451: number = lsb(knightsLo, knightsHi) << 1;
    stepsLo |= knightFrom[t451];
    stepsHi |= knightFrom[t451 | 1];
    if (knightsLo !== 0) knightsLo &= knightsLo - 1; else knightsHi &= knightsHi - 1;
  }
  const t452: boolean = ((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0;
  high = t452 ? 0 : stepsHi;
  return t452 ? 0 : stepsLo;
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
      const t453: number = lsb(mLo, mHi);
      const oneLo = (1 << t453) & ((t453 >> 5) - 1);
      const oneHi = (1 << t453) & -(t453 >> 5);
      if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
      const t39Lo: number = (oneLo << 8) | (oneLo >>> 8) | (oneHi << 24);
      const t39Hi: number = (oneHi << 8) | (oneLo >>> 24) | (oneHi >>> 8);
      if ((((((t39Lo << 1) & -0x01010102) | ((t39Lo >>> 1) & 0x7f7f7f7f)) & ~(heldLo | lastLo)) | ((((t39Hi << 1) & -0x01010102) | ((t39Hi >>> 1) & 0x7f7f7f7f)) & ~(heldHi | lastHi))) !== 0) {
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
  let t456: number, t457: number, t460: number, t461: number;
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
    const t454 = zone(wkLo, wkHi), t455 = high;
    t456 = t454;
    t457 = t455;
  } else {
    t456 = 0;
    t457 = 0;
  }
  const nearWhiteLo = t456;
  const nearWhiteHi = t457;
  if (blackFrozen) {
    const t458 = zone(bkLo, bkHi), t459 = high;
    t460 = t458;
    t461 = t459;
  } else {
    t460 = 0;
    t461 = 0;
  }
  const nearBlackLo = t460;
  const nearBlackHi = t461;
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
    const t462: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t462 << 24));
    const wfHi = wFixedHi & wWallHi & (t462 >>> 8);
    const t463: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t463 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t463 >>> 24));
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
    const t40Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t40Hi: number = bfHi >>> 8;
    const wOpenLo = ~(wfLo | ((t40Lo << 1) & -0x01010102) | ((t40Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | wBoxedLo | wStillLo);
    const wOpenHi = ~(wfHi | ((t40Hi << 1) & -0x01010102) | ((t40Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | wBoxedHi | wStillHi);
    const t41Lo: number = wfLo << 8;
    const t41Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bOpenLo = ~(bfLo | ((t41Lo << 1) & -0x01010102) | ((t41Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | bBoxedLo | bStillLo);
    const bOpenHi = ~(bfHi | ((t41Hi << 1) & -0x01010102) | ((t41Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | bBoxedHi | bStillHi);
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
    const t42Lo: number = bTakeLo | bLo;
    const t42Hi: number = bTakeHi | bHi;
    const t472 = fillSouth(t42Lo & ~bWallLo, t42Hi & ~bWallHi, ~bWallLo, ~bWallHi), t473 = high;
    const btLo = t42Lo | (t472 >>> 8) | (t473 << 24);
    const btHi = t42Hi | (t473 >>> 8);
    const t43Lo: number = wTakeLo | wLo;
    const t43Hi: number = wTakeHi | wHi;
    const t474 = fillNorth(t43Lo & ~wWallLo, t43Hi & ~wWallHi, ~wWallLo, ~wWallHi), t475 = high;
    const wtLo = t43Lo | (t474 << 8);
    const wtHi = t43Hi | (t475 << 8) | (t474 >>> 24);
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
  const t476: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t476 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t476 >>> 24)) & bConeHi)) !== 0) {
    return false;
  }
  const t477: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);   // a pawn can take one
  const t478: number = ((bConeHi << 1) & -0x01010102) | ((bConeHi >>> 1) & 0x7f7f7f7f);
  if ((((t477 << 8) & bxLo) | ((((((bConeLo << 1) & -0x01010102) | ((bConeLo >>> 1) & 0x7f7f7f7f)) >>> 8) | (t478 << 24)) & wxLo) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t477 >>> 24)) & bxHi) | ((t478 >>> 8) & wxHi)) !== 0) {
    return false;
  }
  if ((whiteFrozen && (wKingLo !== wkLo || wKingHi !== wkHi)) || (blackFrozen && (bKingLo !== bkLo || bKingHi !== bkHi))) {
    return false;
  }
  const t44Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
  const t44Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
  const t45Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
  const t45Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
  if ((((((t44Lo << 1) & -0x01010102) | ((t44Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t45Lo << 1) & -0x01010102) | ((t45Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t44Hi << 1) & -0x01010102) | ((t44Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t45Hi << 1) & -0x01010102) | ((t45Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
    return false;
  }
  // does every step square stay held?
  const t479 = stillBishops(c.wbLo, c.wbHi, wFixedLo | wLastLo, wFixedHi | wLastHi, bKingLo | bBishLo, bKingHi | bBishHi), t480 = high;
  const t481: boolean = whiteFrozen && x.wkHolds;
  const wHeldLo = wFixedLo | wLastLo | t479 | (t481 ? wkLo : 0);
  const wHeldHi = wFixedHi | wLastHi | t480 | (t481 ? wkHi : 0);
  const t482 = stillBishops(c.bbLo, c.bbHi, bFixedLo | bLastLo, bFixedHi | bLastHi, wKingLo | wBishLo, wKingHi | wBishHi), t483 = high;
  const t484: boolean = blackFrozen && x.bkHolds;
  const bHeldLo = bFixedLo | bLastLo | t482 | (t484 ? bkLo : 0);
  const bHeldHi = bFixedHi | bLastHi | t483 | (t484 ? bkHi : 0);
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
  let t485: number, t486: number, t492: number, t493: number, t494: number, t495: number, t496: number;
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
  BOXED_TEST_X.wkHolds = (castling & 3) === 0 && (t485 = wkLo & 4, ((b[26] & (((wkLo & 0x00000040) >>> 1) | (t485 << 1))) | (b[27] & (t485 >>> 31))) === 0);
  BOXED_TEST_X.bkHolds = (castling & 12) === 0 && (t486 = bkHi & 0x40000000, ((b[10] & (t486 << 31)) | (b[11] & ((t486 >>> 1) | ((bkHi & 0x04000000) << 1)))) === 0);
  const t487 = boxedSteps(b[24], b[25], b[26], b[27], b[22], b[23], b[16] & ~(BOXED_TEST_X.wkHolds ? noneLo : wkLo), b[17] & ~(BOXED_TEST_X.wkHolds ? noneHi : wkHi)), t488 = high;
  BOXED_TEST_X.wStepsLo = t487;
  BOXED_TEST_X.wStepsHi = t488;
  if ((BOXED_TEST_X.wxLo | BOXED_TEST_X.wxHi) !== 0 && (BOXED_TEST_X.wStepsLo | BOXED_TEST_X.wStepsHi) === 0) {
    return 0;
  }
  const t489 = boxedSteps(b[8], b[9], b[10], b[11], b[6], b[7], b[0] & ~(BOXED_TEST_X.bkHolds ? noneLo : bkLo), b[1] & ~(BOXED_TEST_X.bkHolds ? noneHi : bkHi)), t490 = high;
  BOXED_TEST_X.bStepsLo = t489;
  BOXED_TEST_X.bStepsHi = t490;
  if ((BOXED_TEST_X.bxLo | BOXED_TEST_X.bxHi) !== 0 && (BOXED_TEST_X.bStepsLo | BOXED_TEST_X.bStepsHi) === 0) {
    return 0;
  }
  takeCensus(b, side, BOXED_TEST_C);
  const t46Lo: number = (BOXED_TEST_C.wpLo << 8) | (BOXED_TEST_C.bpLo >>> 8) | (BOXED_TEST_C.bpHi << 24);
  const t46Hi: number = (BOXED_TEST_C.wpHi << 8) | (BOXED_TEST_C.wpLo >>> 24) | (BOXED_TEST_C.bpHi >>> 8);
  const heldLo = BOXED_TEST_C.wpLo | BOXED_TEST_C.bpLo | ((t46Lo << 1) & -0x01010102) | ((t46Lo >>> 1) & 0x7f7f7f7f);
  const heldHi = BOXED_TEST_C.wpHi | BOXED_TEST_C.bpHi | ((t46Hi << 1) & -0x01010102) | ((t46Hi >>> 1) & 0x7f7f7f7f);
  let open: number = ask;
  for (let i = 0; i < 3; i++) {
    if (open === 0) {
      break;
    }
    if (i === 0) {
      t492 = 0;
      t493 = 0;
    } else {
      const t491: boolean = i === 1;
      t492 = t491 ? wkLo : bkLo;
      t493 = t491 ? wkHi : bkHi;
    }
    const frozenLo = t492;
    const frozenHi = t493;
    if (i === 1) {
      t494 = BOXED_TEST_X.wxLo | BOXED_TEST_C.wbLo;
      t495 = BOXED_TEST_X.wxHi | BOXED_TEST_C.wbHi;
    } else {
      t494 = BOXED_TEST_X.bxLo | BOXED_TEST_C.bbLo;
      t495 = BOXED_TEST_X.bxHi | BOXED_TEST_C.bbHi;
    }
    const ownLo = t494;
    const ownHi = t495;
    if ((frozenLo | frozenHi) !== 0 && (t496 = lsb(frozenLo, frozenHi) << 1, ((kingFrom[t496] & ~(heldLo | ownLo)) | (kingFrom[t496 | 1] & ~(heldHi | ownHi))) !== 0)) {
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
  let t501: number, t502: number, t503: number, t504: number, t505: number, t506: number, t507: number;
  let t508: number, t511: number, t512: number, t516: number, t517: number, t522: number, t523: number;
  let t524: number, t525: number;
  const mater = flagged ^ WHITE;
  const white = flagged === WHITE;
  const t497: number = (flagged | PAWN) << 1;
  const pawnsLo = b[t497];
  const pawnsHi = b[t497 | 1];
  const t498: number = (flagged | KING) << 1;
  const kingLo = b[t498];
  const kingHi = b[t498 | 1];
  const t499: number = (mater | PAWN) << 1;
  const enemyPawnsLo = b[t499];
  const enemyPawnsHi = b[t499 | 1];
  const t500: number = (mater | KING) << 1;
  const enemyKingLo = b[t500];
  const enemyKingHi = b[t500 | 1];
  const occLo = pawnsLo | kingLo | enemyPawnsLo | enemyKingLo;
  const occHi = pawnsHi | kingHi | enemyPawnsHi | enemyKingHi;
  if (white) {
    t501 = pawnsLo << 8;
    t502 = (pawnsHi << 8) | (pawnsLo >>> 24);
  } else {
    t501 = (pawnsLo >>> 8) | (pawnsHi << 24);
    t502 = pawnsHi >>> 8;
  }
  const upLo = t501;
  const upHi = t502;
  if (!white) {
    t503 = enemyPawnsLo << 8;
    t504 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
  } else {
    t503 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    t504 = enemyPawnsHi >>> 8;
  }
  const enemyUpLo = t503;
  const enemyUpHi = t504;
  if (((enemyUpLo & ~occLo) | (enemyUpHi & ~occHi)) !== 0 && ((upLo & ~occLo) | (upHi & ~occHi)) !== 0) {
    return false;
  }
  if (white) {
    const t47Lo: number = pawnsLo << 8;
    const t47Hi: number = (pawnsHi << 8) | (pawnsLo >>> 24);
    t505 = ((t47Lo << 1) & -0x01010102) | ((t47Lo >>> 1) & 0x7f7f7f7f);
    t506 = ((t47Hi << 1) & -0x01010102) | ((t47Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t48Lo: number = (pawnsLo >>> 8) | (pawnsHi << 24);
    const t48Hi: number = pawnsHi >>> 8;
    t505 = ((t48Lo << 1) & -0x01010102) | ((t48Lo >>> 1) & 0x7f7f7f7f);
    t506 = ((t48Hi << 1) & -0x01010102) | ((t48Hi >>> 1) & 0x7f7f7f7f);
  }
  const hitsLo = t505;
  const hitsHi = t506;
  if (!white) {
    const t49Lo: number = enemyPawnsLo << 8;
    const t49Hi: number = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    t507 = ((t49Lo << 1) & -0x01010102) | ((t49Lo >>> 1) & 0x7f7f7f7f);
    t508 = ((t49Hi << 1) & -0x01010102) | ((t49Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t50Lo: number = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    const t50Hi: number = enemyPawnsHi >>> 8;
    t507 = ((t50Lo << 1) & -0x01010102) | ((t50Lo >>> 1) & 0x7f7f7f7f);
    t508 = ((t50Hi << 1) & -0x01010102) | ((t50Hi >>> 1) & 0x7f7f7f7f);
  }
  const enemyHitsLo = t507;
  const enemyHitsHi = t508;
  if (((hitsLo & (enemyPawnsLo | enemyKingLo)) | (hitsHi & (enemyPawnsHi | enemyKingHi))) !== 0) {
    return false;   // a capture is left
  }
  const oneLo = upLo & ~occLo;
  const oneHi = upHi & ~occHi;
  if (white) {
    const t509: number = oneLo & 0x00ff0000;
    t511 = t509 << 8;
    t512 = t509 >>> 24;
  } else {
    const t510: number = oneHi & 0x0000ff00;
    t511 = t510 << 24;
    t512 = t510 >>> 8;
  }
  const twoLo = t511 & ~occLo;
  const twoHi = t512 & ~occHi;
  const pushesLo = oneLo | twoLo;
  const pushesHi = oneHi | twoHi;
  const t513: number = lsb(enemyKingLo, enemyKingHi) << 1;
  const nearLo = kingFrom[t513];
  const nearHi = kingFrom[t513 | 1];
  const t514: number = lsb(kingLo, kingHi) << 1;
  const stepsLo = kingFrom[t514] & ~pawnsLo & ~enemyHitsLo & ~nearLo;
  const stepsHi = kingFrom[t514 | 1] & ~pawnsHi & ~enemyHitsHi & ~nearHi;
  const check = ((kingLo & enemyHitsLo) | (kingHi & enemyHitsHi)) !== 0;
  if (check && (stepsLo | stepsHi) === 0) {
    return false;   // mated now
  }
  const stays = (pushesLo | pushesHi) !== 0 && !check;   // a pawn moves instead: the king stays
  if ((stepsLo | stepsHi) === 0 && !stays) {
    return true;   // stalemate now
  }
  if (stays) {   // next to the king wherever it goes
    const t515: number = lsb(kingLo, kingHi) << 1;
    t516 = kingFrom[t515];
    t517 = kingFrom[t515 | 1];
  } else {
    t516 = -1;
    t517 = -1;
  }
  let coveredLo: number = t516;
  let coveredHi: number = t517;
  let mLo: number = stepsLo;
  let mHi: number = stepsHi;
  while ((mLo | mHi) !== 0) {
    const t518: number = lsb(mLo, mHi) << 1;
    coveredLo &= kingFrom[t518];
    coveredHi &= kingFrom[t518 | 1];
    if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
  }
  const t519: boolean = (stepsLo | stepsHi) === 0;   // a pawn may be freed
  if (((enemyUpLo & ~(pawnsLo | enemyPawnsLo | enemyKingLo | (t519 ? kingLo : 0))) | (enemyUpHi & ~(pawnsHi | enemyPawnsHi | enemyKingHi | (t519 ? kingHi : 0)))) !== 0) {
    return false;
  }
  if (((enemyHitsLo & pawnsLo) | (enemyHitsHi & pawnsHi)) !== 0) {
    return false;   // or take one
  }
  if (!white) {   // these pawns keep their attacks
    const t520: number = upLo & occLo;
    t522 = t520 << 8;
    t523 = ((upHi & occHi) << 8) | (t520 >>> 24);
  } else {
    const t521: number = upHi & occHi;
    t522 = ((upLo & occLo) >>> 8) | (t521 << 24);
    t523 = t521 >>> 8;
  }
  const blockedLo = pawnsLo & t522;
  const blockedHi = pawnsHi & t523;
  if (white) {
    const t51Lo: number = blockedLo << 8;
    const t51Hi: number = (blockedHi << 8) | (blockedLo >>> 24);
    t524 = ((t51Lo << 1) & -0x01010102) | ((t51Lo >>> 1) & 0x7f7f7f7f);
    t525 = ((t51Hi << 1) & -0x01010102) | ((t51Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t52Lo: number = (blockedLo >>> 8) | (blockedHi << 24);
    const t52Hi: number = blockedHi >>> 8;
    t524 = ((t52Lo << 1) & -0x01010102) | ((t52Lo >>> 1) & 0x7f7f7f7f);
    t525 = ((t52Hi << 1) & -0x01010102) | ((t52Hi >>> 1) & 0x7f7f7f7f);
  }
  if (((nearLo & ~(enemyPawnsLo | t524 | coveredLo)) | (nearHi & ~(enemyPawnsHi | t525 | coveredHi))) !== 0) {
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
  let t529: number, t530: number, t532: number, t533: number, t536: number, t537: number, t57Lo: number;
  let t57Hi: number, t58Lo: number, t58Hi: number;
  const them = side ^ WHITE;
  const white = side === WHITE;
  const t526: number = (side | KING) << 1;
  const kingLo = b[t526];
  const kingHi = b[t526 | 1];
  const t527: number = (side | PAWN) << 1;
  const ownLo = b[t527];
  const ownHi = b[t527 | 1];
  const t528: number = (them | PAWN) << 1;
  const enemiesLo = b[t528];
  const enemiesHi = b[t528 | 1];
  if (white) {
    const t53Lo: number = kingLo << 8;
    const t53Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t529 = ((t53Lo << 1) & -0x01010102) | ((t53Lo >>> 1) & 0x7f7f7f7f);
    t530 = ((t53Hi << 1) & -0x01010102) | ((t53Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t54Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t54Hi: number = kingHi >>> 8;
    t529 = ((t54Lo << 1) & -0x01010102) | ((t54Lo >>> 1) & 0x7f7f7f7f);
    t530 = ((t54Hi << 1) & -0x01010102) | ((t54Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t529 & enemiesLo;
  const checkingHi = t530 & enemiesHi;
  const t531: number = lsb(kingLo, kingHi) << 1;
  if (!white) {
    const t55Lo: number = enemiesLo << 8;
    const t55Hi: number = (enemiesHi << 8) | (enemiesLo >>> 24);
    t532 = ((t55Lo << 1) & -0x01010102) | ((t55Lo >>> 1) & 0x7f7f7f7f);
    t533 = ((t55Hi << 1) & -0x01010102) | ((t55Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t56Lo: number = (enemiesLo >>> 8) | (enemiesHi << 24);
    const t56Hi: number = enemiesHi >>> 8;
    t532 = ((t56Lo << 1) & -0x01010102) | ((t56Lo >>> 1) & 0x7f7f7f7f);
    t533 = ((t56Hi << 1) & -0x01010102) | ((t56Hi >>> 1) & 0x7f7f7f7f);
  }
  const t534: number = (them | KING) << 1;
  const t535: number = lsb(b[t534], b[t534 | 1]) << 1;
  const stepLo = kingFrom[t531] & ~ownLo & ~t532 & ~kingFrom[t535];
  const stepHi = kingFrom[t531 | 1] & ~ownHi & ~t533 & ~kingFrom[t535 | 1];
  if ((stepLo | stepHi) === 0 || ((stepLo & (stepLo - 1)) | (stepLo !== 0 ? stepHi : stepHi & (stepHi - 1))) !== 0 || ((!white ? (t57Lo = checkingLo << 8, t57Hi = (checkingHi << 8) | (checkingLo >>> 24), t536 = ((t57Lo << 1) & -0x01010102) | ((t57Lo >>> 1) & 0x7f7f7f7f), t537 = ((t57Hi << 1) & -0x01010102) | ((t57Hi >>> 1) & 0x7f7f7f7f)) : (t58Lo = (checkingLo >>> 8) | (checkingHi << 24), t58Hi = checkingHi >>> 8, t536 = ((t58Lo << 1) & -0x01010102) | ((t58Lo >>> 1) & 0x7f7f7f7f), t537 = ((t58Hi << 1) & -0x01010102) | ((t58Hi >>> 1) & 0x7f7f7f7f))), ((t536 & ownLo) | (t537 & ownHi)) !== 0)) {
    return false;
  }
  for (let i = 0; i < 16; i++) {
    const t538: number = i << 1;
    const t539: number = i << 1;
    after[t538] = b[t539];
    after[t538 | 1] = b[t539 | 1];
  }
  const t540: number = (side | KING) << 1;
  after[t540] = stepLo;
  after[t540 | 1] = stepHi;
  const t541: number = side << 1;
  const t542: number = side << 1;
  after[t541] = (b[t542] & ~kingLo) | stepLo;
  after[t541 | 1] = (b[t542 | 1] & ~kingHi) | stepHi;
  const t543: number = (them | PAWN) << 1;
  after[t543] = enemiesLo & ~stepLo;
  after[t543 | 1] = enemiesHi & ~stepHi;
  const t544: number = them << 1;
  const t545: number = them << 1;
  after[t544] = b[t545] & ~stepLo;
  after[t544 | 1] = b[t545 | 1] & ~stepHi;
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
  let t547: number;
  takeCensus(b, side, SIMPLE_TEST_C);
  const gapsLo = (SIMPLE_TEST_C.wpLo << 8) & ((SIMPLE_TEST_C.bpLo >>> 8) | (SIMPLE_TEST_C.bpHi << 24)) & ~(SIMPLE_TEST_C.wpLo | SIMPLE_TEST_C.bpLo);
  const gapsHi = ((SIMPLE_TEST_C.wpHi << 8) | (SIMPLE_TEST_C.wpLo >>> 24)) & (SIMPLE_TEST_C.bpHi >>> 8) & ~(SIMPLE_TEST_C.wpHi | SIMPLE_TEST_C.bpHi);
  let open: number = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, 0, 0, ask);
  if (open !== 0) {
    const t59Lo: number = (SIMPLE_TEST_C.wpLo << 8) | (SIMPLE_TEST_C.bpLo >>> 8) | (SIMPLE_TEST_C.bpHi << 24);
    const t59Hi: number = (SIMPLE_TEST_C.wpHi << 8) | (SIMPLE_TEST_C.wpLo >>> 24) | (SIMPLE_TEST_C.bpHi >>> 8);
    const heldLo = SIMPLE_TEST_C.wpLo | SIMPLE_TEST_C.bpLo | ((t59Lo << 1) & -0x01010102) | ((t59Lo >>> 1) & 0x7f7f7f7f);
    const heldHi = SIMPLE_TEST_C.wpHi | SIMPLE_TEST_C.bpHi | ((t59Hi << 1) & -0x01010102) | ((t59Hi >>> 1) & 0x7f7f7f7f);
    const t546: number = lsb(SIMPLE_TEST_C.wkLo, SIMPLE_TEST_C.wkHi) << 1;
    if (((kingFrom[t546] & ~heldLo) | (kingFrom[t546 | 1] & ~heldHi)) === 0) {
      open = oneLevel(SIMPLE_TEST_C, gapsLo, gapsHi, SIMPLE_TEST_C.wkLo, SIMPLE_TEST_C.wkHi, open);
    }
    if (open !== 0 && (t547 = lsb(SIMPLE_TEST_C.bkLo, SIMPLE_TEST_C.bkHi) << 1, ((kingFrom[t547] & ~heldLo) | (kingFrom[t547 | 1] & ~heldHi)) === 0)) {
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
  let t552: number, t553: number, t548: number, t549: number, t60Lo: number, t60Hi: number, t550: number;
  let t551: number, t61Lo: number, t61Hi: number, t554: number;
  const bishopsLo = b[28] | b[12];
  const bishopsHi = b[29] | b[13];
  const simpleLo = b[18] | b[2] | b[20] | b[4] | bishopsLo;
  const simpleHi = b[19] | b[3] | b[21] | b[5] | bishopsHi;
  if ((b[16] | b[0]) !== simpleLo || (b[17] | b[1]) !== simpleHi) {
    return rookOrQueenFree(b) ? 0 : boxedTest(b, side, castling, ask);
  }
  if ((bishopsLo | bishopsHi) === 0 && ((side === WHITE ? (t548 = (side | KING) << 1, t549 = b[t548], t60Lo = t549 << 8, t60Hi = (b[t548 | 1] << 8) | (t549 >>> 24), t552 = ((t60Lo << 1) & -0x01010102) | ((t60Lo >>> 1) & 0x7f7f7f7f), t553 = ((t60Hi << 1) & -0x01010102) | ((t60Hi >>> 1) & 0x7f7f7f7f)) : (t550 = (side | KING) << 1, t551 = b[t550 | 1], t61Lo = (b[t550] >>> 8) | (t551 << 24), t61Hi = t551 >>> 8, t552 = ((t61Lo << 1) & -0x01010102) | ((t61Lo >>> 1) & 0x7f7f7f7f), t553 = ((t61Hi << 1) & -0x01010102) | ((t61Hi >>> 1) & 0x7f7f7f7f))), t554 = ((side ^ WHITE) | PAWN) << 1, ((t552 & b[t554]) | (t553 & b[t554 | 1])) !== 0)) {
    if (forcedStep(b, side, LOCK_BOARD_AFTER)) {
      return simpleTest(LOCK_BOARD_AFTER, side ^ WHITE, ask);
    }
  }
  return simpleTest(b, side, ask);
}

function lockTest(p: Position, ask: number): number {
  return p.enPassant !== NO_SQUARE ? 0 : lockBoard(p.bb, p.side, p.castling, ask);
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

// ==== 9. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
function canMove(b: Int32Array, mover: number, enPassant: number): boolean {
  let t566: number, t567: number, t572: number, t573: number, t580: number, t581: number, t585: number;
  let t586: number, t587: number, t588: number, t591: number, t592: number, t593: number, t594: number;
  let t596: number, t597: number, t599: number, t600: number;
  const other = mover ^ WHITE;
  const white = mover === WHITE;
  const t562: number = (mover | PAWN) << 1;
  let pawnsLo: number = b[t562];
  let pawnsHi: number = b[t562 | 1];
  const t563: number = (mover | KING) << 1;
  const kingLo = b[t563];
  const kingHi = b[t563 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const k = lsb(kingLo, kingHi);
  const t564: number = k << 1;
  const t565: number = mover << 1;
  const stepsLo = kingFrom[t564] & ~b[t565];
  const stepsHi = kingFrom[t564 | 1] & ~b[t565 | 1];
  if ((stepsLo | stepsHi) !== 0 && (t566 = attacksOf(b, other, occLo & ~kingLo, occHi & ~kingHi), t567 = high, ((stepsLo & ~t566) | (stepsHi & ~t567)) !== 0)) {
    return true;
  }
  if ((pawnsLo | pawnsHi) === 0) {
    return false;
  }
  const t568: number = (other | BISHOP) << 1;
  const t569: number = (other | QUEEN) << 1;
  const bishopsLo = b[t568] | b[t569];
  const bishopsHi = b[t568 | 1] | b[t569 | 1];
  const t570: number = (other | ROOK) << 1;
  const t571: number = (other | QUEEN) << 1;
  const rooksLo = b[t570] | b[t571];
  const rooksHi = b[t570 | 1] | b[t571 | 1];
  if (white) {
    const t64Lo: number = kingLo << 8;
    const t64Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t572 = ((t64Lo << 1) & -0x01010102) | ((t64Lo >>> 1) & 0x7f7f7f7f);
    t573 = ((t64Hi << 1) & -0x01010102) | ((t64Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t65Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t65Hi: number = kingHi >>> 8;
    t572 = ((t65Lo << 1) & -0x01010102) | ((t65Lo >>> 1) & 0x7f7f7f7f);
    t573 = ((t65Hi << 1) & -0x01010102) | ((t65Hi >>> 1) & 0x7f7f7f7f);
  }
  const t574: number = (other | PAWN) << 1;
  const t575: number = k << 1;
  const t576: number = (other | KNIGHT) << 1;
  const t577: number = bishopAt(k, occLo, occHi);
  const t578: number = rookAt(k, occLo, occHi);
  const checkingLo = (t572 & b[t574]) | (knightFrom[t575] & b[t576]) | (sliderFrom[t577] & bishopsLo) | (sliderFrom[t578] & rooksLo);
  const checkingHi = (t573 & b[t574 | 1]) | (knightFrom[t575 | 1] & b[t576 | 1]) | (sliderFrom[t577 + 1] & bishopsHi) | (sliderFrom[t578 + 1] & rooksHi);
  if (((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0) {
    return false;
  }
  if ((checkingLo | checkingHi) === 0) {
    t580 = -1;
    t581 = -1;
  } else {
    const t579: number = ((k << 6) | lsb(checkingLo, checkingHi)) << 1;
    t580 = between[t579] | checkingLo;
    t581 = between[t579 | 1] | checkingHi;
  }
  const evadeLo = t580;
  const evadeHi = t581;
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t582: number = k << 1;
  const t583: number = k << 1;
  let snipersLo: number = (bishopOpen[t582] & bishopsLo) | (rookOpen[t583] & rooksLo);
  let snipersHi: number = (bishopOpen[t582 | 1] & bishopsHi) | (rookOpen[t583 | 1] & rooksHi);
  while ((snipersLo | snipersHi) !== 0) {
    const t584: number = ((k << 6) | lsb(snipersLo, snipersHi)) << 1;
    const onLineLo = between[t584] & occLo;
    const onLineHi = between[t584 | 1] & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) !== 0 && !(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      pinnedLo |= onLineLo & pawnsLo;
      pinnedHi |= onLineHi & pawnsHi;
    }
  }
  if (enPassant < 64) {
    t585 = (1 << enPassant) & ((enPassant >> 5) - 1);
    t586 = (1 << enPassant) & -(enPassant >> 5);
  } else {
    t585 = 0;
    t586 = 0;
  }
  const passantLo = t585;
  const passantHi = t586;
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    const pawnLo = (1 << from) & ((from >> 5) - 1);
    const pawnHi = (1 << from) & -(from >> 5);
    if (white) {
      t587 = pawnLo << 8;
      t588 = (pawnHi << 8) | (pawnLo >>> 24);
    } else {
      t587 = (pawnLo >>> 8) | (pawnHi << 24);
      t588 = pawnHi >>> 8;
    }
    const oneLo = t587 & ~occLo;
    const oneHi = t588 & ~occHi;
    if (white) {
      const t589: number = oneLo & 0x00ff0000;
      t591 = t589 << 8;
      t592 = t589 >>> 24;
    } else {
      const t590: number = oneHi & 0x0000ff00;
      t591 = t590 << 24;
      t592 = t590 >>> 8;
    }
    const twoLo = t591 & ~occLo;
    const twoHi = t592 & ~occHi;
    if (white) {
      const t66Lo: number = pawnLo << 8;
      const t66Hi: number = (pawnHi << 8) | (pawnLo >>> 24);
      t593 = ((t66Lo << 1) & -0x01010102) | ((t66Lo >>> 1) & 0x7f7f7f7f);
      t594 = ((t66Hi << 1) & -0x01010102) | ((t66Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t67Lo: number = (pawnLo >>> 8) | (pawnHi << 24);
      const t67Hi: number = pawnHi >>> 8;
      t593 = ((t67Lo << 1) & -0x01010102) | ((t67Lo >>> 1) & 0x7f7f7f7f);
      t594 = ((t67Hi << 1) & -0x01010102) | ((t67Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t593;
    const hitsHi = t594;
    if (((pinnedLo & pawnLo) | (pinnedHi & pawnHi)) !== 0) {
      const t595: number = ((k << 6) | from) << 1;
      t596 = lineOf[t595];
      t597 = lineOf[t595 | 1];
    } else {
      t596 = -1;
      t597 = -1;
    }
    const lineLo = t596;
    const lineHi = t597;
    const captureLo = hitsLo & passantLo & lineLo;
    const captureHi = hitsHi & passantHi & lineHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    const t598: number = other << 1;
    if ((((oneLo | twoLo | (hitsLo & b[t598])) & lineLo & evadeLo) | ((oneHi | twoHi | (hitsHi & b[t598 | 1])) & lineHi & evadeHi)) !== 0) {
      return true;
    }
    // an en passant capture answers the check of the pawn it takes too
    if ((captureLo | captureHi) !== 0 && ((checkingLo | checkingHi) === 0 || ((!white ? (t599 = captureLo << 8, t600 = (captureHi << 8) | (captureLo >>> 24)) : (t599 = (captureLo >>> 8) | (captureHi << 24), t600 = captureHi >>> 8)), ((t599 & checkingLo) | (evadeLo & captureLo) | (t600 & checkingHi) | (evadeHi & captureHi)) !== 0))) {
      return true;
    }
  }
  return false;
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
const LEAVES_A_MOVE_AFTER = new Int32Array(32);
function leavesAMove(b: Int32Array, side: number, from: number, to: number, kind: number, now: number, two: boolean, enPassant: boolean, quiet: boolean): boolean {
  let t601: number, t602: number, t604: number, t605: number, t613: number, t614: number, t615: number;
  const mater = side ^ WHITE;
  const tLo = (1 << to) & ((to >> 5) - 1);
  const tHi = (1 << to) & -(to >> 5);
  if (enPassant) {
    if (mater === WHITE) {
      t601 = tLo << 8;
      t602 = (tHi << 8) | (tLo >>> 24);
    } else {
      t601 = (tLo >>> 8) | (tHi << 24);
      t602 = tHi >>> 8;
    }
    t604 = t601;
    t605 = t602;
  } else {
    const t603: number = mater << 1;
    t604 = tLo & b[t603];
    t605 = tHi & b[t603 | 1];
  }
  const takenLo = t604;
  const takenHi = t605;
  for (let i = 0; i < 16; i++) {
    const t606: number = i << 1;
    const t607: number = i << 1;
    LEAVES_A_MOVE_AFTER[t606] = b[t607];
    LEAVES_A_MOVE_AFTER[t606 | 1] = b[t607 | 1];
  }
  const t608: number = (side | kind) << 1;
  LEAVES_A_MOVE_AFTER[t608] ^= (1 << from) & ((from >> 5) - 1);
  LEAVES_A_MOVE_AFTER[t608 | 1] ^= (1 << from) & -(from >> 5);
  const t609: number = side << 1;
  LEAVES_A_MOVE_AFTER[t609] ^= ((1 << from) & ((from >> 5) - 1)) | tLo;
  LEAVES_A_MOVE_AFTER[t609 | 1] ^= ((1 << from) & -(from >> 5)) | tHi;
  const t610: number = (mater | PAWN) << 1;
  LEAVES_A_MOVE_AFTER[t610] &= ~takenLo;
  LEAVES_A_MOVE_AFTER[t610 | 1] &= ~takenHi;
  const t611: number = mater << 1;
  LEAVES_A_MOVE_AFTER[t611] &= ~takenLo;
  LEAVES_A_MOVE_AFTER[t611 | 1] &= ~takenHi;
  const t612: number = (side | now) << 1;
  LEAVES_A_MOVE_AFTER[t612] |= tLo;
  LEAVES_A_MOVE_AFTER[t612 | 1] |= tHi;
  if (canMove(LEAVES_A_MOVE_AFTER, mater, two ? (from + to) >> 1 : 64)) {
    return true;
  }
  return quiet && (t613 = attacksOf(LEAVES_A_MOVE_AFTER, side, LEAVES_A_MOVE_AFTER[16] | LEAVES_A_MOVE_AFTER[0], LEAVES_A_MOVE_AFTER[17] | LEAVES_A_MOVE_AFTER[1]), t614 = high, t615 = (mater | KING) << 1, ((t613 & LEAVES_A_MOVE_AFTER[t615]) | (t614 & LEAVES_A_MOVE_AFTER[t615 | 1])) !== 0);
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
const PIECE_KINDS = Uint8Array.of(
  KNIGHT, BISHOP, ROOK, QUEEN
);
function everyMoveSticks(b: Int32Array, side: number, castling: number, enPassant: number, quiet: boolean, noneIsRight: boolean): boolean {
  let t621: number, t622: number, t623: number, t624: number, t71Lo: number, t71Hi: number, t70Lo: number;
  let t70Hi: number, t625: number, t626: number, t627: number, t628: number, t635: number, t636: number;
  let t638: number, t639: number, t642: number, t643: number, t646: number, t647: number, t648: number;
  let t649: number, t652: number, t653: number;
  const mater = side ^ WHITE;
  const white = side === WHITE;
  const t616: number = (mater | PAWN) << 1;
  const enemyPawnsLo = b[t616];
  const enemyPawnsHi = b[t616 | 1];
  const t617: number = (mater | KING) << 1;
  const enemyKingLo = b[t617];
  const enemyKingHi = b[t617 | 1];
  const t618: number = side << 1;
  const ownLo = b[t618];
  const ownHi = b[t618 | 1];
  const t619: number = (side | KING) << 1;
  const kingLo = b[t619];
  const kingHi = b[t619 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const t620: number = mater << 1;
  if (b[t620] !== (enemyPawnsLo | enemyKingLo) || b[t620 | 1] !== (enemyPawnsHi | enemyKingHi)) {
    return false;
  }
  if ((castling & (white ? 3 : 12)) !== 0) {
    return false;
  }
  if (!white) {
    const t68Lo: number = enemyPawnsLo << 8;
    const t68Hi: number = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    t621 = ((t68Lo << 1) & -0x01010102) | ((t68Lo >>> 1) & 0x7f7f7f7f);
    t622 = ((t68Hi << 1) & -0x01010102) | ((t68Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t69Lo: number = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    const t69Hi: number = enemyPawnsHi >>> 8;
    t621 = ((t69Lo << 1) & -0x01010102) | ((t69Lo >>> 1) & 0x7f7f7f7f);
    t622 = ((t69Hi << 1) & -0x01010102) | ((t69Hi >>> 1) & 0x7f7f7f7f);
  }
  const enemyHitsLo = t621;
  const enemyHitsHi = t622;
  if (!quiet && ((!white ? (t623 = enemyPawnsLo << 8, t624 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24)) : (t623 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24), t624 = enemyPawnsHi >>> 8)), t70Lo = t623 & ~occLo, t70Hi = t624 & ~occHi, ((t70Lo & (t70Lo - 1)) | (t70Lo !== 0 ? t70Hi : t70Hi & (t70Hi - 1))) !== 0 || (t71Lo = enemyHitsLo & ownLo, t71Hi = enemyHitsHi & ownHi, ((t71Lo & (t71Lo - 1)) | (t71Lo !== 0 ? t71Hi : t71Hi & (t71Hi - 1))) !== 0))) {
    return false;
  }
  if (white) {
    const t72Lo: number = kingLo << 8;
    const t72Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t625 = ((t72Lo << 1) & -0x01010102) | ((t72Lo >>> 1) & 0x7f7f7f7f);
    t626 = ((t72Hi << 1) & -0x01010102) | ((t72Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t73Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t73Hi: number = kingHi >>> 8;
    t625 = ((t73Lo << 1) & -0x01010102) | ((t73Lo >>> 1) & 0x7f7f7f7f);
    t626 = ((t73Hi << 1) & -0x01010102) | ((t73Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t625 & enemyPawnsLo;
  const checkingHi = t626 & enemyPawnsHi;
  const check = (checkingLo | checkingHi) !== 0;
  const twice = ((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0;
  let any: boolean = false;
  if (twice && !quiet) {
    return false;
  }
  if (!check) {   // in check: the king's steps, and taking the checking pawn
    t627 = -1;
    t628 = -1;
  } else {
    t627 = twice ? 0 : checkingLo;
    t628 = twice ? 0 : checkingHi;
  }
  const allowedLo = t627;
  const allowedHi = t628;
  const k = lsb(kingLo, kingHi);
  const t629: number = k << 1;
  const t630: number = lsb(enemyKingLo, enemyKingHi) << 1;
  let targetsLo: number = kingFrom[t629] & ~ownLo & ~enemyHitsLo & ~kingFrom[t630];
  let targetsHi: number = kingFrom[t629 | 1] & ~ownHi & ~enemyHitsHi & ~kingFrom[t630 | 1];
  while ((targetsLo | targetsHi) !== 0) {
    any = true;
    if (leavesAMove(b, side, k, lsb(targetsLo, targetsHi), KING, KING, false, false, quiet)) {
      return false;
    }
    if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
  }
  for (let i = 0; i < 4; i++) {
    const kind = PIECE_KINDS[i];
    const t631: number = (side | kind) << 1;
    let piecesLo: number = b[t631];
    let piecesHi: number = b[t631 | 1];
    while ((piecesLo | piecesHi) !== 0) {
      const from = lsb(piecesLo, piecesHi);
      if (piecesLo !== 0) piecesLo &= piecesLo - 1; else piecesHi &= piecesHi - 1;
      targetsLo = 0;
      targetsHi = 0;
      if (kind === KNIGHT) {
        const t632: number = from << 1;
        targetsLo = knightFrom[t632];
        targetsHi = knightFrom[t632 | 1];
      }
      if (kind === BISHOP || kind === QUEEN) {
        const t633: number = bishopAt(from, occLo, occHi);
        targetsLo |= sliderFrom[t633];
        targetsHi |= sliderFrom[t633 + 1];
      }
      if (kind === ROOK || kind === QUEEN) {
        const t634: number = rookAt(from, occLo, occHi);
        targetsLo |= sliderFrom[t634];
        targetsHi |= sliderFrom[t634 + 1];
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
    t635 = 0;
    t636 = 0;
  } else {
    t635 = (1 << enPassant) & ((enPassant >> 5) - 1);
    t636 = (1 << enPassant) & -(enPassant >> 5);
  }
  let passantLo: number = t635;
  let passantHi: number = t636;
  const t637: number = (side | PAWN) << 1;
  let pawnsLo: number = b[t637];
  let pawnsHi: number = b[t637 | 1];
  if (check && (twice || ((!white ? (t638 = passantLo << 8, t639 = (passantHi << 8) | (passantLo >>> 24)) : (t638 = (passantLo >>> 8) | (passantHi << 24), t639 = passantHi >>> 8)), ((t638 & checkingLo) | (t639 & checkingHi)) === 0))) {
    passantLo = 0;
    passantHi = 0;
  }
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    if (white) {
      const t640: number = (1 << from) & ((from >> 5) - 1);
      const t74Lo: number = t640 << 8;
      const t74Hi: number = (((1 << from) & -(from >> 5)) << 8) | (t640 >>> 24);
      t642 = ((t74Lo << 1) & -0x01010102) | ((t74Lo >>> 1) & 0x7f7f7f7f);
      t643 = ((t74Hi << 1) & -0x01010102) | ((t74Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t641: number = (1 << from) & -(from >> 5);
      const t75Lo: number = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t641 << 24);
      const t75Hi: number = t641 >>> 8;
      t642 = ((t75Lo << 1) & -0x01010102) | ((t75Lo >>> 1) & 0x7f7f7f7f);
      t643 = ((t75Hi << 1) & -0x01010102) | ((t75Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t642;
    const hitsHi = t643;
    if (check) {
      t648 = 0;
      t649 = 0;
    } else {
      if (white) {
        const t644: number = (1 << from) & ((from >> 5) - 1);
        t646 = t644 << 8;
        t647 = (((1 << from) & -(from >> 5)) << 8) | (t644 >>> 24);
      } else {
        const t645: number = (1 << from) & -(from >> 5);
        t646 = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t645 << 24);
        t647 = t645 >>> 8;
      }
      t648 = t646 & ~occLo;
      t649 = t647 & ~occHi;
    }
    const oneLo = t648;
    const oneHi = t649;
    if (white) {
      const t650: number = oneLo & 0x00ff0000;
      t652 = t650 << 8;
      t653 = t650 >>> 24;
    } else {
      const t651: number = oneHi & 0x0000ff00;
      t652 = t651 << 24;
      t653 = t651 >>> 8;
    }
    const twoLo = t652 & ~occLo;
    const twoHi = t653 & ~occHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    const t654: number = mater << 1;
    targetsLo = oneLo | twoLo | (hitsLo & b[t654] & allowedLo) | (hitsLo & passantLo);
    targetsHi = oneHi | twoHi | (hitsHi & b[t654 | 1] & allowedHi) | (hitsHi & passantHi);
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

// The stuck mater, for the side to move.
function stuckMater(p: Position, flagged: number): boolean {
  return p.side === flagged && everyMoveSticks(p.bb, flagged, p.castling, p.enPassant, false, true);
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
function onlyMove(b: Int32Array, side: number): number {
  let t665: number, t666: number, t673: number, t674: number, t678: number, t679: number, t682: number;
  let t683: number, t684: number, t685: number;
  const other = side ^ WHITE;
  let move: number = -1;
  const white = side === WHITE;
  const t655: number = (side | PAWN) << 1;
  let pawnsLo: number = b[t655];
  let pawnsHi: number = b[t655 | 1];
  const t656: number = (side | KING) << 1;
  const kingLo = b[t656];
  const kingHi = b[t656 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const k = lsb(kingLo, kingHi);
  const t657: number = k << 1;
  const t658: number = side << 1;
  let stepsLo: number = kingFrom[t657] & ~b[t658];
  let stepsHi: number = kingFrom[t657 | 1] & ~b[t658 | 1];
  if ((stepsLo | stepsHi) !== 0) {
    const t659 = attacksOf(b, other, occLo & ~kingLo, occHi & ~kingHi), t660 = high;
    stepsLo &= ~t659;
    stepsHi &= ~t660;
  }
  if (((stepsLo & (stepsLo - 1)) | (stepsLo !== 0 ? stepsHi : stepsHi & (stepsHi - 1))) !== 0) {
    return -1;
  }
  if ((stepsLo | stepsHi) !== 0) {
    move = k | (lsb(stepsLo, stepsHi) << 6);
  }
  const t661: number = (other | BISHOP) << 1;
  const t662: number = (other | QUEEN) << 1;
  const bishopsLo = b[t661] | b[t662];
  const bishopsHi = b[t661 | 1] | b[t662 | 1];
  const t663: number = (other | ROOK) << 1;
  const t664: number = (other | QUEEN) << 1;
  const rooksLo = b[t663] | b[t664];
  const rooksHi = b[t663 | 1] | b[t664 | 1];
  if (white) {
    const t76Lo: number = kingLo << 8;
    const t76Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t665 = ((t76Lo << 1) & -0x01010102) | ((t76Lo >>> 1) & 0x7f7f7f7f);
    t666 = ((t76Hi << 1) & -0x01010102) | ((t76Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t77Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t77Hi: number = kingHi >>> 8;
    t665 = ((t77Lo << 1) & -0x01010102) | ((t77Lo >>> 1) & 0x7f7f7f7f);
    t666 = ((t77Hi << 1) & -0x01010102) | ((t77Hi >>> 1) & 0x7f7f7f7f);
  }
  const t667: number = (other | PAWN) << 1;
  const t668: number = k << 1;
  const t669: number = (other | KNIGHT) << 1;
  const t670: number = bishopAt(k, occLo, occHi);
  const t671: number = rookAt(k, occLo, occHi);
  const checkingLo = (t665 & b[t667]) | (knightFrom[t668] & b[t669]) | (sliderFrom[t670] & bishopsLo) | (sliderFrom[t671] & rooksLo);
  const checkingHi = (t666 & b[t667 | 1]) | (knightFrom[t668 | 1] & b[t669 | 1]) | (sliderFrom[t670 + 1] & bishopsHi) | (sliderFrom[t671 + 1] & rooksHi);
  if (((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0) {
    return move;
  }
  if ((checkingLo | checkingHi) === 0) {
    t673 = -1;
    t674 = -1;
  } else {
    const t672: number = ((k << 6) | lsb(checkingLo, checkingHi)) << 1;
    t673 = between[t672] | checkingLo;
    t674 = between[t672 | 1] | checkingHi;
  }
  const evadeLo = t673;
  const evadeHi = t674;
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t675: number = k << 1;
  const t676: number = k << 1;
  let snipersLo: number = (bishopOpen[t675] & bishopsLo) | (rookOpen[t676] & rooksLo);
  let snipersHi: number = (bishopOpen[t675 | 1] & bishopsHi) | (rookOpen[t676 | 1] & rooksHi);
  while ((snipersLo | snipersHi) !== 0) {
    const t677: number = ((k << 6) | lsb(snipersLo, snipersHi)) << 1;
    const onLineLo = between[t677] & occLo;
    const onLineHi = between[t677 | 1] & occHi;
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
      t678 = pawnLo << 8;
      t679 = (pawnHi << 8) | (pawnLo >>> 24);
    } else {
      t678 = (pawnLo >>> 8) | (pawnHi << 24);
      t679 = pawnHi >>> 8;
    }
    const oneLo = t678 & ~occLo;
    const oneHi = t679 & ~occHi;
    if (white) {
      const t680: number = oneLo & 0x00ff0000;
      t682 = t680 << 8;
      t683 = t680 >>> 24;
    } else {
      const t681: number = oneHi & 0x0000ff00;
      t682 = t681 << 24;
      t683 = t681 >>> 8;
    }
    const twoLo = t682 & ~occLo;
    const twoHi = t683 & ~occHi;
    if (white) {
      const t78Lo: number = pawnLo << 8;
      const t78Hi: number = (pawnHi << 8) | (pawnLo >>> 24);
      t684 = ((t78Lo << 1) & -0x01010102) | ((t78Lo >>> 1) & 0x7f7f7f7f);
      t685 = ((t78Hi << 1) & -0x01010102) | ((t78Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t79Lo: number = (pawnLo >>> 8) | (pawnHi << 24);
      const t79Hi: number = pawnHi >>> 8;
      t684 = ((t79Lo << 1) & -0x01010102) | ((t79Lo >>> 1) & 0x7f7f7f7f);
      t685 = ((t79Hi << 1) & -0x01010102) | ((t79Hi >>> 1) & 0x7f7f7f7f);
    }
    const t686: number = other << 1;
    let targetsLo: number = (oneLo | twoLo | (t684 & b[t686])) & evadeLo;
    let targetsHi: number = (oneHi | twoHi | (t685 & b[t686 | 1])) & evadeHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    if (((pinnedLo & pawnLo) | (pinnedHi & pawnHi)) !== 0) {
      const t687: number = ((k << 6) | from) << 1;
      targetsLo &= lineOf[t687];
      targetsHi &= lineOf[t687 | 1];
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
  const t688: number = flagged << 1;
  const t689: number = (flagged | PAWN) << 1;
  const t690: number = (flagged | KING) << 1;
  if (b[t688] !== (b[t689] | b[t690]) || b[t688 | 1] !== (b[t689 | 1] | b[t690 | 1])) {
    return false;
  }
  const t691: number = (mater | KNIGHT) << 1;
  const t692: number = (mater | ROOK) << 1;
  const t693: number = (mater | QUEEN) << 1;
  if ((b[t691] | b[t692] | b[t693] | b[t691 | 1] | b[t692 | 1] | b[t693 | 1]) !== 0) {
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
    const t694: number = i << 1;
    const t695: number = i << 1;
    STALEMATED_ON_AFTER[t694] = b[t695];
    STALEMATED_ON_AFTER[t694 | 1] = b[t695 | 1];
  }
  const t696: number = (mater | PAWN) << 1;
  STALEMATED_ON_AFTER[t696] &= ~tLo;
  STALEMATED_ON_AFTER[t696 | 1] &= ~tHi;
  const t697: number = (mater | BISHOP) << 1;
  STALEMATED_ON_AFTER[t697] &= ~tLo;
  STALEMATED_ON_AFTER[t697 | 1] &= ~tHi;
  const t698: number = mater << 1;
  STALEMATED_ON_AFTER[t698] &= ~tLo;
  STALEMATED_ON_AFTER[t698 | 1] &= ~tHi;
  const t699: number = (flagged | KING) << 1;
  const t700: number = (flagged | (((b[t699] & fLo) | (b[t699 | 1] & fHi)) !== 0 ? KING : PAWN)) << 1;
  STALEMATED_ON_AFTER[t700] ^= fLo | tLo;
  STALEMATED_ON_AFTER[t700 | 1] ^= fHi | tHi;
  const t701: number = flagged << 1;
  STALEMATED_ON_AFTER[t701] ^= fLo | tLo;
  STALEMATED_ON_AFTER[t701 | 1] ^= fHi | tHi;
  const t702: number = (flagged | PAWN) << 1;
  const two = ((b[t702] & fLo) | (b[t702 | 1] & fHi)) !== 0 && (to === from + 16 || from === to + 16);
  return everyMoveSticks(STALEMATED_ON_AFTER, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
}

function stalematedSide(p: Position, flagged: number): boolean {
  return p.enPassant === NO_SQUARE && stalematedOn(p.bb, p.side, p.castling, flagged);
}

// Of the sides in ask not yet in proven, those it proves, with proven.
function stalematedSides(p: Position, ask: number, proven: number): number {
  const open = ask & ~proven;
  if ((open & ASK_WHITE) !== 0 && stalematedSide(p, WHITE)) {
    proven |= ASK_WHITE;
  }
  if ((open & ASK_BLACK) !== 0 && stalematedSide(p, BLACK)) {
    proven |= ASK_BLACK;
  }
  return proven;
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
const MAX_LEFT = 40;
const LEVELS = 21;
const FAR = 63;
const EXACT_MEN = 4;
const MAX_PLACES = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
const MATER_KING = 7;
const OTHER_KING = 0;

// The region of one pawn structure and one mater.
export class Region {
  started: boolean;
  wpLo: number;
  wpHi: number;
  bpLo: number;
  bpHi: number;
  mater: number;
  helpers: number;
  kingsLo: number;
  kingsHi: number;
  depth: number;
  stamp: number;
  made: Int32Array;
  reach: Int32Array;
  hits: Int32Array;
  attack: Int32Array;
  moves: Uint8Array;
  slot: Uint8Array;
  flight: Uint8Array;
  net: Int32Array;
  whole: Int32Array;
  frontAt: Int32Array;
  fronts: Int32Array;
  firstFront: number;
  frontsUsed: number;
  frontsSize: number;
  places: Int32Array;
  placeSlots: Int32Array;
  firstPlace: number;
  placesUsed: number;
  placesSize: number;
  gapAt: Int32Array;
  gaps: Int32Array;
  gapsUsed: number;
  gapsSize: number;
  constructor() {
    this.started = false;
    this.wpLo = 0;   // the pawns
    this.wpHi = 0;
    this.bpLo = 0;
    this.bpHi = 0;
    this.mater = 0;   // helpers: how many men besides the king the side asked about has
    this.helpers = 0;
    this.kingsLo = 0;   // where the king asked about may stand
    this.kingsHi = 0;
    this.depth = 0;   // the tables go this many moves deep
    this.stamp = 0;   // what is stamped lower belongs to a region before this one
    this.made = new Int32Array(0);   // [index * 64 + square]: the stamp of the man's rows of tables
    this.reach = new Int32Array(0);   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    this.hits = new Int32Array(0);   // and what it may then attack
    this.attack = new Int32Array(0);   // [index * 64 + square]: what it attacks from there
    this.moves = new Uint8Array(0);   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    this.slot = new Uint8Array(0);   // [k * 64 + square]: the square's number in the net on k
    this.flight = new Uint8Array(0);   // [k * 9 + number]: the other way round
    this.net = new Int32Array(0);   // [k]: the squares of the net on k
    this.whole = new Int32Array(0);   // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
    this.frontAt = new Int32Array(0);
    // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    this.fronts = new Int32Array(0);
    this.firstFront = 0;
    this.frontsUsed = 0;
    this.frontsSize = 0;
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    this.places = new Int32Array(0);
    this.placeSlots = new Int32Array(0);   // their hash table: firstPlace + number, or less for a free slot
    this.firstPlace = 0;
    this.placesUsed = 0;
    this.placesSize = 0;
    this.gapAt = new Int32Array(0);   // [placement * 64 + k]: where in gaps the list for a mate on k begins
    // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    this.gaps = new Int32Array(0);
    this.gapsUsed = 0;
    this.gapsSize = 0;
  }
}

const PLACE = 5;
function regionStart(r: Region): void {
  r.started = true;
  r.mater = -1;
  r.stamp = 0;
  r.made = new Int32Array(512);
  r.reach = new Int32Array(21504);
  r.hits = new Int32Array(21504);
  r.attack = new Int32Array(1024);
  r.moves = new Uint8Array(512 * 64);
  r.slot = new Uint8Array(4096);
  r.flight = new Uint8Array(64 * 9);
  r.net = new Int32Array(128);
  r.whole = new Int32Array(64);
  r.frontAt = new Int32Array(512 * 64);
  r.frontsUsed = 1;
  r.frontsSize = 4096;
  r.fronts = new Int32Array(r.frontsSize);
  r.firstPlace = 1;
  r.placesUsed = 0;
  r.placesSize = 256;
  r.places = new Int32Array(2 * (PLACE * r.placesSize));
  r.placeSlots = new Int32Array(2 * r.placesSize);
  r.gapAt = new Int32Array(64 * r.placesSize);
  r.gapsSize = 4096;
  r.gaps = new Int32Array(r.gapsSize);
}

function forgetPlaces(r: Region): void {
  r.firstPlace += r.placesUsed;
  r.placesUsed = 0;
  r.gapsUsed = 0;
  if (r.firstPlace < 1073741824) {
    return;
  }
  r.firstPlace = 1;
  for (let i = 0; i < 2 * r.placesSize; i++) {
    r.placeSlots[i] = 0;
  }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
function regionOpen(r: Region, wpLo: number, wpHi: number, bpLo: number, bpHi: number, mater: number, helpers: number, depth: number): void {
  let t703: number, t704: number;
  if (mater === WHITE) {
    const t80Lo: number = wpLo << 8;
    const t80Hi: number = (wpHi << 8) | (wpLo >>> 24);
    t703 = ((t80Lo << 1) & -0x01010102) | ((t80Lo >>> 1) & 0x7f7f7f7f);
    t704 = ((t80Hi << 1) & -0x01010102) | ((t80Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t83Lo: number = (bpLo >>> 8) | (bpHi << 24);
    const t83Hi: number = bpHi >>> 8;
    t703 = ((t83Lo << 1) & -0x01010102) | ((t83Lo >>> 1) & 0x7f7f7f7f);
    t704 = ((t83Hi << 1) & -0x01010102) | ((t83Hi >>> 1) & 0x7f7f7f7f);
  }
  const materHitsLo = t703;
  const materHitsHi = t704;
  const t705: boolean = mater === WHITE;
  const ownLo = t705 ? bpLo : wpLo;
  const ownHi = t705 ? bpHi : wpHi;
  r.wpLo = wpLo;
  r.wpHi = wpHi;
  r.bpLo = bpLo;
  r.bpHi = bpHi;
  r.mater = mater;
  r.helpers = helpers;
  r.depth = depth;
  r.kingsLo = ~(wpLo | bpLo | materHitsLo);
  r.kingsHi = ~(wpHi | bpHi | materHitsHi);
  r.stamp++;
  if (r.frontsUsed > 1000000) {
    for (let i = 0; i < 512 * 64; i++) {
      r.frontAt[i] = 0;
    }
    r.frontsUsed = 1;
  }
  r.firstFront = r.frontsUsed;
  let restLo: number = r.kingsLo;
  let restHi: number = r.kingsHi;
  while ((restLo | restHi) !== 0) {
    const k = lsb(restLo, restHi);
    let n: number = 1;
    const t706: number = k << 1;
    let flightsLo: number = kingFrom[t706] & ~ownLo & ~materHitsLo;
    let flightsHi: number = kingFrom[t706 | 1] & ~ownHi & ~materHitsHi;
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
    const t707: number = k << 1;
    r.net[t707] = flightsLo | ((1 << k) & ((k >> 5) - 1));
    r.net[t707 | 1] = flightsHi | ((1 << k) & -(k >> 5));
    r.slot[k * 64 + k] = 0;
    r.flight[k * 9] = k;
    while ((flightsLo | flightsHi) !== 0) {
      const sq = lsb(flightsLo, flightsHi);
      if (flightsLo !== 0) flightsLo &= flightsLo - 1; else flightsHi &= flightsHi - 1;
      r.slot[k * 64 + sq] = n;
      r.flight[k * 9 + n] = sq;
      n++;
    }
    r.whole[k] = (1 << n) - 1;
  }
  for (let sq = 0; sq < 64; sq++) {   // what each man attacks, the pawns alone on the board
    const t708: number = rookAt(sq, wpLo | bpLo, wpHi | bpHi);
    const rookLo = sliderFrom[t708];
    const rookHi = sliderFrom[t708 + 1];
    const t709: number = bishopAt(sq, wpLo | bpLo, wpHi | bpHi);
    const bishopLo = sliderFrom[t709];
    const bishopHi = sliderFrom[t709 + 1];
    const t710: number = (OTHER_KING * 64 + sq) << 1;
    const t711: number = sq << 1;
    r.attack[t710] = kingFrom[t711];
    r.attack[t710 | 1] = kingFrom[t711 | 1];
    const t712: number = (MATER_KING * 64 + sq) << 1;
    const t713: number = sq << 1;
    r.attack[t712] = kingFrom[t713];
    r.attack[t712 | 1] = kingFrom[t713 | 1];
    const t714: number = (KNIGHT * 64 + sq) << 1;
    const t715: number = sq << 1;
    r.attack[t714] = knightFrom[t715];
    r.attack[t714 | 1] = knightFrom[t715 | 1];
    const t716: number = (BISHOP * 64 + sq) << 1;
    r.attack[t716] = bishopLo;
    r.attack[t716 | 1] = bishopHi;
    const t717: number = (ROOK * 64 + sq) << 1;
    r.attack[t717] = rookLo;
    r.attack[t717 | 1] = rookHi;
    const t718: number = (QUEEN * 64 + sq) << 1;
    r.attack[t718] = rookLo | bishopLo;
    r.attack[t718 | 1] = rookHi | bishopHi;
  }
  forgetPlaces(r);
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
function makeRows(r: Region, index: number, sq: number): void {
  let t720: number, t721: number;
  const from = index * 64 + sq;
  let openLo: number = ~(r.wpLo | r.bpLo);
  let openHi: number = ~(r.wpHi | r.bpHi);
  let seenLo: number = (1 << sq) & ((sq >> 5) - 1);
  let seenHi: number = (1 << sq) & -(sq >> 5);
  const t719: number = from << 1;
  let hitsLo: number = r.attack[t719];
  let hitsHi: number = r.attack[t719 | 1];
  r.made[from] = r.stamp;
  if (index === MATER_KING || index === OTHER_KING) {   // a king never steps where a pawn attacks
    const white = (index === MATER_KING) === (r.mater === WHITE);
    if (white) {
      const t85Lo: number = (r.bpLo >>> 8) | (r.bpHi << 24);
      const t85Hi: number = r.bpHi >>> 8;
      t720 = ((t85Lo << 1) & -0x01010102) | ((t85Lo >>> 1) & 0x7f7f7f7f);
      t721 = ((t85Hi << 1) & -0x01010102) | ((t85Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t86Lo: number = r.wpLo << 8;
      const t86Hi: number = (r.wpHi << 8) | (r.wpLo >>> 24);
      t720 = ((t86Lo << 1) & -0x01010102) | ((t86Lo >>> 1) & 0x7f7f7f7f);
      t721 = ((t86Hi << 1) & -0x01010102) | ((t86Hi >>> 1) & 0x7f7f7f7f);
    }
    openLo &= ~t720;
    openHi &= ~t721;
  }
  for (let to = 0; to < 64; to++) {
    r.moves[from * 64 + to] = FAR;
  }
  r.moves[from * 64 + sq] = 0;
  const t722: number = (from * LEVELS) << 1;
  r.reach[t722] = seenLo;
  r.reach[t722 | 1] = seenHi;
  const t723: number = (from * LEVELS) << 1;
  r.hits[t723] = hitsLo;
  r.hits[t723 | 1] = hitsHi;
  for (let m = 1; m <= r.depth; m++) {
    let freshLo: number = hitsLo & openLo & ~seenLo;
    let freshHi: number = hitsHi & openHi & ~seenHi;
    seenLo |= freshLo;
    seenHi |= freshHi;
    while ((freshLo | freshHi) !== 0) {
      const to = lsb(freshLo, freshHi);
      if (freshLo !== 0) freshLo &= freshLo - 1; else freshHi &= freshHi - 1;
      const t724: number = (index * 64 + to) << 1;
      hitsLo |= r.attack[t724];
      hitsHi |= r.attack[t724 | 1];
      r.moves[from * 64 + to] = m;
    }
    const t725: number = (from * LEVELS + m) << 1;
    r.reach[t725] = seenLo;
    r.reach[t725 | 1] = seenHi;
    const t726: number = (from * LEVELS + m) << 1;
    r.hits[t726] = hitsLo;
    r.hits[t726 | 1] = hitsHi;
  }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
function makeFront(r: Region, index: number, sq: number, k: number): number {
  let t729: number, t730: number, t733: number, t734: number;
  if (r.frontsUsed + 600 > r.frontsSize) {
    r.fronts = grown(r.fronts, 2 * r.frontsSize);
    r.frontsSize *= 2;
  }
  const at = r.frontsUsed;
  let end: number = at + 1;
  let all: number = 0;
  const from = (index * 64 + sq) * LEVELS;
  // a man never stands on k, and the mater's king neither gives the check nor stands next to k
  if (index === MATER_KING) {
    const t727: number = k << 1;
    t729 = r.net[t727] & ~((1 << k) & ((k >> 5) - 1));
    t730 = r.net[t727 | 1] & ~((1 << k) & -(k >> 5));
  } else {
    const t728: number = k << 1;
    t729 = r.net[t728];
    t730 = r.net[t728 | 1];
  }
  const netLo = t729;
  const netHi = t730;
  let beforeLo: number = 0;
  let beforeHi: number = 0;
  let usefulLo: number = 0;   // the squares it covers something from
  let usefulHi: number = 0;
  let restLo: number = netLo;
  let restHi: number = netHi;
  while ((restLo | restHi) !== 0) {
    const t731: number = (index * 64 + lsb(restLo, restHi)) << 1;
    usefulLo |= r.attack[t731];
    usefulHi |= r.attack[t731 | 1];
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
  }
  if (index === MATER_KING) {
    const t732: number = k << 1;
    t733 = ~kingFrom[t732] & ~((1 << k) & ((k >> 5) - 1));
    t734 = ~kingFrom[t732 | 1] & ~((1 << k) & -(k >> 5));
  } else {
    t733 = ~((1 << k) & ((k >> 5) - 1));
    t734 = ~((1 << k) & -(k >> 5));
  }
  usefulLo &= t733;
  usefulHi &= t734;
  for (let m = 0; m <= r.depth; m++) {
    const t735: number = (from + m) << 1;
    let squaresLo: number = r.reach[t735] & ~beforeLo & usefulLo;
    let squaresHi: number = r.reach[t735 | 1] & ~beforeHi & usefulHi;
    const t736: number = (from + m) << 1;
    beforeLo = r.reach[t736];
    beforeHi = r.reach[t736 | 1];
    while ((squaresLo | squaresHi) !== 0) {
      const t737: number = (index * 64 + lsb(squaresLo, squaresHi)) << 1;
      let wLo: number = r.attack[t737] & netLo;
      let wHi: number = r.attack[t737 | 1] & netHi;
      let mask: number = 0;
      if (squaresLo !== 0) squaresLo &= squaresLo - 1; else squaresHi &= squaresHi - 1;
      while ((wLo | wHi) !== 0) {
        mask |= 1 << r.slot[k * 64 + lsb(wLo, wHi)];
        if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
      }
      let useless: boolean = false;
      for (let i = at + 1; i < end; i++) {
        if ((r.fronts[i] & mask) === mask) {
          useless = true;
        }
      }
      if (useless) {
        continue;
      }
      let kept: number = at + 1;   // drop the ways of the same cost that cover less
      for (let i = at + 1; i < end; i++) {
        const way = r.fronts[i];
        if ((way >> 9) === m && (way & 511 & ~mask) === 0) {
          continue;
        }
        r.fronts[kept] = way;
        kept++;
      }
      r.fronts[kept] = (m << 9) | mask;
      end = kept + 1;
      all |= mask;
    }
  }
  r.fronts[at] = all;
  r.fronts[end] = -1;
  r.frontsUsed = end + 1;
  r.frontAt[(index * 64 + sq) * 64 + k] = at;
  return at;
}

// The searches under a move rule (section 11 has the others): one region at a time.
export class Clock {
  readonly regions: Region[];
  region: Region;
  readonly materIndex: Int32Array;
  readonly materSquare: Int32Array;
  materMen: number;
  readonly helperIndex: Int32Array;
  readonly helperSquare: Int32Array;
  helpers: number;
  king: number;
  readonly pushes: Int32Array;
  readonly pawnsHit: Int32Array;
  readonly prey: Int32Array;
  readonly pawnTakes: boolean[];
  readonly victim: boolean[];
  readonly found: Int32Array;
  foundCount: number;
  limit: number;
  readonly front: Int32Array;
  readonly beyond: Int32Array;
  constructor() {
    this.regions = [new Region(), new Region()];   // the last region of each mater: 0 Black, 1 White
    this.region = this.regions[0];
    this.materIndex = new Int32Array(16);   // the men on the board now, but the pawns
    this.materSquare = new Int32Array(16);
    this.materMen = 0;
    this.helperIndex = new Int32Array(16);
    this.helperSquare = new Int32Array(16);
    this.helpers = 0;
    this.king = 0;
    this.pushes = new Int32Array(4);   // by colour: where its pawns can step, what they attack, the pawns worth taking
    this.pawnsHit = new Int32Array(4);
    this.prey = new Int32Array(4);
    this.pawnTakes = new Array<boolean>(2).fill(false);   // can one of its pawns take a pawn; is a man worth taking
    this.victim = new Array<boolean>(16).fill(false);
    this.found = new Int32Array(256);   // the list being made; no way of this many moves or more can add to it
    this.foundCount = 0;
    this.limit = 0;
    this.front = new Int32Array(16);   // the men's fronts, and all that the men from each on can cover
    this.beyond = new Int32Array(17);
  }
}

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
function addGap(c: Clock, cost: number, open: number): void {
  let n: number = 0;
  for (let i = 0; i < c.foundCount; i++) {
    if ((c.found[i] >> 9) <= cost && (c.found[i] & 511 & ~open) === 0) {
      return;
    }
  }
  for (let i = 0; i < c.foundCount; i++) {
    const gap = c.found[i];
    if ((gap >> 9) >= cost && (open & ~gap) === 0) {
      continue;
    }
    c.found[n] = gap;
    n++;
  }
  c.found[n] = (cost << 9) | open;
  c.foundCount = n + 1;
  if (open === 0) {
    c.limit = cost;
  }
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
function coverNet(c: Clock, whole: number, j: number, cost: number, covered: number): void {
  const fronts = c.region.fronts;
  const best = whole & ~(covered | c.beyond[j]);
  let i: number = c.front[j] + 1;
  if (!((best & 1) === 0 && bitsIn[best] <= c.helpers)) {
    return;
  }
  for (let f = 0; f < c.foundCount; f++) {
    if ((c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) === 0) {
      return;
    }
  }
  if (j === c.materMen - 1) {
    const t88: number = whole & ~covered;
    if ((t88 & 1) === 0 && bitsIn[t88] <= c.helpers) {
      addGap(c, cost, whole & ~covered);
    }
    while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
      const open = whole & ~(covered | fronts[i]);
      if ((open & 1) === 0 && bitsIn[open] <= c.helpers) {
        addGap(c, cost + (fronts[i] >> 9), open);
      }
      i++;
    }
    return;
  }
  coverNet(c, whole, j + 1, cost, covered);
  while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
    coverNet(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511));
    i++;
  }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
function makeGaps(c: Clock, place: number, k: number): boolean {
  const r = c.region;
  const whole = r.whole[k];
  c.foundCount = 0;
  c.limit = r.depth + 1;
  c.beyond[c.materMen] = 0;
  for (let j = c.materMen - 1; j >= 0; j--) {
    let at: number = r.frontAt[(c.materIndex[j] * 64 + c.materSquare[j]) * 64 + k];
    if (at < r.firstFront) {
      at = makeFront(r, c.materIndex[j], c.materSquare[j], k);
    }
    c.front[j] = at;
    c.beyond[j] = c.beyond[j + 1] | r.fronts[at];
  }
  if (c.materMen <= EXACT_MEN) {
    coverNet(c, whole, 0, 0, 0);
  } else {
    for (let m = 0; m <= r.depth; m++) {
      let open: number = whole;
      for (let j = 0; j < c.materMen; j++) {
        let i: number = c.front[j] + 1;
        while (r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m) {
          open &= ~r.fronts[i];
          i++;
        }
      }
      if ((open & 1) === 0 && bitsIn[open] <= c.helpers) {
        addGap(c, m, open);
      }
    }
  }
  if (c.foundCount === 0) {
    return false;
  }
  if (r.gapsUsed + 257 > r.gapsSize) {
    r.gaps = grown(r.gaps, 2 * r.gapsSize);
    r.gapsSize *= 2;
  }
  r.gapAt[place * 64 + k] = r.gapsUsed;
  for (let i = 0; i < c.foundCount; i++) {   // the cheapest first
    const gap = c.found[i];
    let j: number = r.gapsUsed + i;
    while (j > r.gapsUsed && r.gaps[j - 1] > gap) {
      r.gaps[j] = r.gaps[j - 1];
      j--;
    }
    r.gaps[j] = gap;
  }
  r.gapsUsed += c.foundCount;
  r.gaps[r.gapsUsed] = -1;
  r.gapsUsed++;
  return true;
}

function placeHash(aLo: number, aHi: number, bLo: number, bHi: number, cLo: number, cHi: number): number {
  const h = Math.imul(aLo, 0x9e3779b1) ^ Math.imul(aHi, 0x85ebca77) ^ Math.imul(bLo, 0xc2b2ae3d) ^ Math.imul(bHi, 0x27d4eb2f) ^
            Math.imul(cLo, 0x165667b1) ^ Math.imul(cHi, 0xd3a2646d);
  return Math.imul(h ^ (h >>> 15), 0x85ebca6b) >>> 8;
}

// The number of the placement of the mater's men.
function findPlace(r: Region, aLo: number, aHi: number, bLo: number, bHi: number, cLo: number, cHi: number): number {
  let t739: number, t740: number;
  let last: number = 2 * r.placesSize - 1;
  let slot: number = placeHash(aLo, aHi, bLo, bHi, cLo, cHi) & last;
  while (r.placeSlots[slot] >= r.firstPlace) {
    const number = r.placeSlots[slot] - r.firstPlace;
    const i = PLACE * number;
    const t738: number = i << 1;
    if (r.places[t738] === aLo && r.places[t738 | 1] === aHi && (t739 = (i + 1) << 1, r.places[t739] === bLo && r.places[t739 | 1] === bHi) && (t740 = (i + 2) << 1, r.places[t740] === cLo && r.places[t740 | 1] === cHi)) {
      return number;
    }
    slot = (slot + 1) & last;
  }
  if (r.placesUsed === r.placesSize) {
    if (r.placesSize === MAX_PLACES) {
      forgetPlaces(r);
    } else {
      const size = r.placesSize;
      r.placesSize = 2 * size;
      r.places = grown(r.places, 2 * (2 * PLACE * size));
      r.gapAt = grown(r.gapAt, 128 * size);
      r.placeSlots = new Int32Array(4 * size);
      last = 4 * size - 1;
      for (let i = 0; i < size; i++) {
        const t741: number = (PLACE * i) << 1;
        const xLo = r.places[t741];
        const xHi = r.places[t741 | 1];
        const t742: number = (PLACE * i + 1) << 1;
        const yLo = r.places[t742];
        const yHi = r.places[t742 | 1];
        const t743: number = (PLACE * i + 2) << 1;
        const zLo = r.places[t743];
        const zHi = r.places[t743 | 1];
        slot = placeHash(xLo, xHi, yLo, yHi, zLo, zHi) & last;
        while (r.placeSlots[slot] !== 0) {
          slot = (slot + 1) & last;
        }
        r.placeSlots[slot] = r.firstPlace + i;
      }
    }
    return findPlace(r, aLo, aHi, bLo, bHi, cLo, cHi);
  }
  const place = r.placesUsed;
  const at = PLACE * place;
  const t744: number = at << 1;
  r.places[t744] = aLo;
  r.places[t744 | 1] = aHi;
  const t745: number = (at + 1) << 1;
  r.places[t745] = bLo;
  r.places[t745 | 1] = bHi;
  const t746: number = (at + 2) << 1;
  r.places[t746] = cLo;
  r.places[t746 | 1] = cHi;
  const t747: number = (at + 3) << 1;
  r.places[t747] = 0;
  r.places[t747 | 1] = 0;
  const t748: number = (at + 4) << 1;
  r.places[t748] = 0;
  r.places[t748 | 1] = 0;
  r.placeSlots[slot] = r.firstPlace + place;
  r.placesUsed++;
  return place;
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
function helpersStand(c: Clock, k: number, open: number, used: number, moves: number): boolean {
  if (open === 0) {
    return true;
  }
  const r = c.region;
  const number = lsb32(open);
  const sq = r.flight[k * 9 + number];
  for (let j = 0; j < c.helpers; j++) {
    const need = r.moves[(c.helperIndex[j] * 64 + c.helperSquare[j]) * 64 + sq];
    if (((used >> j) & 1) === 0 && need <= moves && helpersStand(c, k, open & (open - 1), used | (1 << j), moves - need)) {
      return true;
    }
  }
  return false;
}

// Can the side asked about be mated within `left` plies?
function mateInTime(c: Clock, p: Position, left: number): boolean {
  const r = c.region;
  const materMoves = p.side === r.mater;
  const most = materMoves ? (left + 1) >> 1 : left >> 1;   // the moves each side has
  const own = materMoves ? most - 1 : most;
  if (most < 1) {
    return false;
  }
  let checksLo: number = 0;   // the squares some man may attack by then: any but the king, any
  let checksHi: number = 0;
  let coveredLo: number = 0;
  let coveredHi: number = 0;
  for (let j = 0; j < c.materMen; j++) {
    const t749: number = ((c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most) << 1;
    const hitsLo = r.hits[t749];
    const hitsHi = r.hits[t749 | 1];
    if (c.materIndex[j] !== MATER_KING) {
      checksLo |= hitsLo;
      checksHi |= hitsHi;
    }
    coveredLo |= hitsLo;
    coveredHi |= hitsHi;
  }
  const t750: number = (c.king * LEVELS + own) << 1;
  let squaresLo: number = r.reach[t750] & r.kingsLo & checksLo;
  let squaresHi: number = r.reach[t750 | 1] & r.kingsHi & checksHi;
  if ((squaresLo | squaresHi) === 0) {
    return false;
  }
  const b = p.bb;
  const m = r.mater;
  const t751: number = (m | QUEEN) << 1;
  const queensLo = b[t751];
  const queensHi = b[t751 | 1];
  const t752: number = (m | ROOK) << 1;
  const rooksLo = b[t752];
  const rooksHi = b[t752 | 1];
  const t753: number = (m | BISHOP) << 1;
  const bishopsLo = b[t753];
  const bishopsHi = b[t753 | 1];
  const t754: number = (m | KNIGHT) << 1;
  const knightsLo = b[t754];
  const knightsHi = b[t754 | 1];
  const t755: number = (m | KING) << 1;
  const kingLo = b[t755];
  const kingHi = b[t755 | 1];
  const place = findPlace(r, queensLo | rooksLo | kingLo, queensHi | rooksHi | kingHi, queensLo | bishopsLo | kingLo, queensHi | bishopsHi | kingHi, knightsLo | rooksLo | bishopsLo | kingLo, knightsHi | rooksHi | bishopsHi | kingHi);
  const at = PLACE * place;
  const t756: number = (at + 4) << 1;
  squaresLo &= ~r.places[t756];
  squaresHi &= ~r.places[t756 | 1];
  while ((squaresLo | squaresHi) !== 0) {
    const k = lsb(squaresLo, squaresHi);
    const t757: number = k << 1;
    const openLo = r.net[t757] & ~coveredLo;
    const openHi = r.net[t757 | 1] & ~coveredHi;
    if (squaresLo !== 0) squaresLo &= squaresLo - 1; else squaresHi &= squaresHi - 1;
    if ((openLo | openHi) !== 0 && (c.helpers === 0 || (((openLo & (openLo - 1)) | (openLo !== 0 ? openHi : openHi & (openHi - 1))) !== 0 && count(openLo, openHi) > c.helpers))) {
      continue;
    }
    const t758: number = (at + 3) << 1;
    if (((r.places[t758] & (1 << k) & ((k >> 5) - 1)) | (r.places[t758 | 1] & (1 << k) & -(k >> 5))) === 0) {
      const t759: number = (at + 3) << 1;
      r.places[t759] |= (1 << k) & ((k >> 5) - 1);
      r.places[t759 | 1] |= (1 << k) & -(k >> 5);
      if (!makeGaps(c, place, k)) {
        const t760: number = (at + 4) << 1;
        r.places[t760] |= (1 << k) & ((k >> 5) - 1);
        r.places[t760 | 1] |= (1 << k) & -(k >> 5);
      }
    }
    const t761: number = (at + 4) << 1;
    if (((r.places[t761] & (1 << k) & ((k >> 5) - 1)) | (r.places[t761 | 1] & (1 << k) & -(k >> 5))) !== 0) {
      continue;
    }
    let i: number = r.gapAt[place * 64 + k];
    const spare = own - r.moves[c.king * 64 + k];
    while (r.gaps[i] >= 0 && (r.gaps[i] >> 9) <= most) {
      if (helpersStand(c, k, r.gaps[i] & 511, 0, spare)) {
        return true;
      }
      i++;
    }
  }
  return false;
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
function exitInTime(c: Clock, p: Position, left: number): boolean {
  let t766: number, t767: number, t769: number, t770: number;
  const r = c.region;
  const us = p.side >> 3;
  if (p.enPassant !== NO_SQUARE) {
    return true;
  }
  if (left >= 2 && ((c.pushes[0] | c.pushes[2] | c.pushes[1] | c.pushes[3]) !== 0 || c.pawnTakes[0] || c.pawnTakes[1])) {
    return true;
  }
  const t762: number = us << 1;
  if (((c.pushes[t762] & ~(p.bb[16] | p.bb[0])) | (c.pushes[t762 | 1] & ~(p.bb[17] | p.bb[1]))) !== 0 || c.pawnTakes[us]) {
    return true;
  }
  for (let by = 0; by < 2; by++) {
    // the moves of the side that takes, and those of the other one before the last of them
    const most = by === us ? (left + 1) >> 1 : left >> 1;
    const other = by === us ? most - 1 : most;
    if (most < 1) {
      continue;
    }
    const mater = (by << 3) === r.mater;
    let metLo: number = 0;   // where a man worth taking may stand by then
    let metHi: number = 0;
    const menTaken = mater ? c.helpers : c.materMen;
    const menTaking = mater ? c.materMen : c.helpers;
    for (let j = 0; j < menTaken; j++) {
      const index = mater ? c.helperIndex[j] : c.materIndex[j];
      const sq = mater ? c.helperSquare[j] : c.materSquare[j];
      if (index !== MATER_KING && c.victim[(by === 0 ? WHITE : BLACK) | index]) {
        const t763: number = ((index * 64 + sq) * LEVELS + other) << 1;
        metLo |= r.reach[t763];
        metHi |= r.reach[t763 | 1];
      }
    }
    const t764: number = by << 1;
    if (((metLo & c.pawnsHit[t764]) | (metHi & c.pawnsHit[t764 | 1])) !== 0) {
      return true;
    }
    for (let j = 0; j < menTaking; j++) {
      const index = mater ? c.materIndex[j] : c.helperIndex[j];
      const sq = mater ? c.materSquare[j] : c.helperSquare[j];
      const row = index * 64 + sq;
      const t765: number = (row * LEVELS + most) << 1;
      if (((r.reach[t765] & metLo & ~((1 << sq) & ((sq >> 5) - 1))) | (r.reach[t765 | 1] & metHi & ~((1 << sq) & -(sq >> 5)))) !== 0 || (t766 = (row * LEVELS + most - 1) << 1, t767 = by << 1, ((r.hits[t766] & c.prey[t767]) | (r.hits[t766 | 1] & c.prey[t767 | 1])) !== 0)) {
        return true;
      }
    }
    if (!mater) {
      const t768: number = (c.king * LEVELS + most) << 1;
      if (((r.reach[t768] & metLo & ~((1 << c.king) & ((c.king >> 5) - 1))) | (r.reach[t768 | 1] & metHi & ~((1 << c.king) & -(c.king >> 5)))) !== 0 || (t769 = (c.king * LEVELS + most - 1) << 1, t770 = by << 1, ((r.hits[t769] & c.prey[t770]) | (r.hits[t769 | 1] & c.prey[t770 | 1])) !== 0)) {
        return true;
      }
    }
  }
  return false;
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
function inTime(c: Clock, p: Position, left: number): boolean {
  const r = c.region;
  const t771: number = r.mater << 1;
  const t772: number = (r.mater | PAWN) << 1;
  let materLo: number = p.bb[t771] & ~p.bb[t772];
  let materHi: number = p.bb[t771 | 1] & ~p.bb[t772 | 1];
  const t773: number = (r.mater ^ WHITE) << 1;
  const t774: number = ((r.mater ^ WHITE) | PAWN) << 1;
  let othersLo: number = p.bb[t773] & ~p.bb[t774];
  let othersHi: number = p.bb[t773 | 1] & ~p.bb[t774 | 1];
  c.materMen = 0;
  while ((materLo | materHi) !== 0) {
    const sq = lsb(materLo, materHi);
    let kind: number = p.board[sq] & 7;
    if (materLo !== 0) materLo &= materLo - 1; else materHi &= materHi - 1;
    if (kind === KING) {
      kind = MATER_KING;
    }
    if (!(r.made[kind * 64 + sq] === r.stamp)) {
      makeRows(r, kind, sq);
    }
    c.materIndex[c.materMen] = kind;
    c.materSquare[c.materMen] = sq;
    c.materMen++;
  }
  c.helpers = 0;
  while ((othersLo | othersHi) !== 0) {
    const sq = lsb(othersLo, othersHi);
    let kind: number = p.board[sq] & 7;
    if (othersLo !== 0) othersLo &= othersLo - 1; else othersHi &= othersHi - 1;
    if (kind === KING) {
      kind = OTHER_KING;
    }
    if (!(r.made[kind * 64 + sq] === r.stamp)) {
      makeRows(r, kind, sq);
    }
    if (kind === OTHER_KING) {
      c.king = sq;
      continue;
    }
    c.helperIndex[c.helpers] = kind;
    c.helperSquare[c.helpers] = sq;
    c.helpers++;
  }
  return exitInTime(c, p, left) || mateInTime(c, p, left);
}

// Does taking this man leave the mater without the material to mate?
function deadWithout(p: Position, mater: number, man: number): boolean {
  const t775: number = (mater | QUEEN) << 1;
  let q: number = count(p.bb[t775], p.bb[t775 | 1]);
  const t776: number = (mater | ROOK) << 1;
  let r: number = count(p.bb[t776], p.bb[t776 | 1]);
  const t777: number = (mater | BISHOP) << 1;
  let b: number = count(p.bb[t777], p.bb[t777 | 1]);
  const t778: number = (mater | KNIGHT) << 1;
  let n: number = count(p.bb[t778], p.bb[t778 | 1]);
  const t779: number = (mater | PAWN) << 1;
  let pawns: number = count(p.bb[t779], p.bb[t779 | 1]);
  const t780: number = (mater ^ WHITE) << 1;
  let others: number = count(p.bb[t780], p.bb[t780 | 1]) - 1;
  if ((man & WHITE) !== mater) {
    others--;
  } else if ((man & 7) === PAWN) {
    pawns--;
  } else if ((man & 7) === KNIGHT) {
    n--;
  } else if ((man & 7) === BISHOP) {
    b--;
  } else if ((man & 7) === ROOK) {
    r--;
  } else {
    q--;
  }
  if (q + r + b + n + pawns === 0) {
    return true;
  }
  return pawns === 0 && q + r === 0 && b + n <= 1 && others === 0;
}

// Gets the clock ready for a search from p.
function clockOpen(c: Clock, p: Position, mater: number, left: number): void {
  let t784: number, t785: number, t787: number, t788: number;
  const wpLo = p.bb[18];
  const wpHi = p.bb[19];
  const bpLo = p.bb[2];
  const bpHi = p.bb[3];
  const pawnsLo = wpLo | bpLo;
  const pawnsHi = wpHi | bpHi;
  const other = mater ^ WHITE;
  const t781: number = other << 1;
  const t782: number = (other | PAWN) << 1;
  const helpers = count(p.bb[t781] & ~p.bb[t782], p.bb[t781 | 1] & ~p.bb[t782 | 1]) - 1;
  const depth = (left + 1) >> 1;
  const r = c.regions[mater >> 3];
  if (!r.started) {
    regionStart(r);
  }
  c.region = r;
  if (r.mater !== mater || r.wpLo !== wpLo || r.wpHi !== wpHi || r.bpLo !== bpLo || r.bpHi !== bpHi || r.depth < depth) {
    regionOpen(r, wpLo, wpHi, bpLo, bpHi, mater, helpers, depth);
  } else if (r.helpers !== helpers) {
    r.helpers = helpers;
    forgetPlaces(r);
  }
  for (let i = 0; i < 2; i++) {
    const white = i === 1;
    const ownLo = white ? wpLo : bpLo;
    const ownHi = white ? wpHi : bpHi;
    const enemiesLo = white ? bpLo : wpLo;
    const enemiesHi = white ? bpHi : wpHi;
    const enemyPawn = white ? BLACK | PAWN : WHITE | PAWN;
    const worth = (enemiesLo | enemiesHi) !== 0 && !deadWithout(p, mater, enemyPawn);
    const t783: number = i << 1;
    if (white) {
      t784 = ownLo << 8;
      t785 = (ownHi << 8) | (ownLo >>> 24);
    } else {
      t784 = (ownLo >>> 8) | (ownHi << 24);
      t785 = ownHi >>> 8;
    }
    c.pushes[t783] = t784 & ~pawnsLo;
    c.pushes[t783 | 1] = t785 & ~pawnsHi;
    const t786: number = i << 1;
    if (white) {
      const t89Lo: number = ownLo << 8;
      const t89Hi: number = (ownHi << 8) | (ownLo >>> 24);
      t787 = ((t89Lo << 1) & -0x01010102) | ((t89Lo >>> 1) & 0x7f7f7f7f);
      t788 = ((t89Hi << 1) & -0x01010102) | ((t89Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t90Lo: number = (ownLo >>> 8) | (ownHi << 24);
      const t90Hi: number = ownHi >>> 8;
      t787 = ((t90Lo << 1) & -0x01010102) | ((t90Lo >>> 1) & 0x7f7f7f7f);
      t788 = ((t90Hi << 1) & -0x01010102) | ((t90Hi >>> 1) & 0x7f7f7f7f);
    }
    c.pawnsHit[t786] = t787;
    c.pawnsHit[t786 | 1] = t788;
    const t789: number = i << 1;
    c.prey[t789] = worth ? enemiesLo : 0;
    c.prey[t789 | 1] = worth ? enemiesHi : 0;
    const t790: number = i << 1;
    const t791: number = i << 1;
    c.pawnTakes[i] = ((c.pawnsHit[t790] & c.prey[t791]) | (c.pawnsHit[t790 | 1] & c.prey[t791 | 1])) !== 0;
    for (let kind = QUEEN; kind <= BISHOP; kind++) {
      const man = (i << 3) | kind;
      const t792: number = man << 1;
      c.victim[man] = (p.bb[t792] | p.bb[t792 | 1]) !== 0 && !deadWithout(p, mater, man);
    }
  }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const DOMINO_PLIES = 3;
const DOMINO_MOVES = 10;
const DEEP_PLIES = 9;
const DEEP_MOVES = 5000;
const RULE_MOVES = 200000;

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
  drawn: PositionSet;
  useDrawn: boolean;
  heedDrawn: boolean;
  clock: Clock;
  rulePosition: Position;
  ruleSeen: PositionSet;
  ruleDead: PositionSet;
  readonly ruleTargets: Int32Array;
  readonly ruleFrom: Int32Array;
  ruleFlagged: number;
  ruleBudget: number;
  ruleFailure: number;
  moveRule: number;
  bounded: boolean;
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
    this.drawn = new PositionSet();   // the positions where the repetition rule ends the game
    this.useDrawn = false;   // are there any; does the search running now stop at them
    this.heedDrawn = false;
    this.clock = new Clock();
    this.rulePosition = new Position();   // the search under a move rule
    this.ruleSeen = new PositionSet();   // positions met, with their clocks; exits proven
    this.ruleDead = new PositionSet();
    this.ruleTargets = new Int32Array(1536);
    this.ruleFrom = new Int32Array(768);
    this.ruleFlagged = 0;
    this.ruleBudget = 0;
    this.ruleFailure = 0;
    this.moveRule = 0;
    this.bounded = false;   // no castling rights left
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

const DOMINO_C: Context[] = [];
function domino(s: Search, depth: number, tests: number): boolean {
  let t91: PositionSet, t793: number, t794: number, t799: number, t800: number, t795: number, t796: number;
  let t92Lo: number, t92Hi: number, t797: number, t798: number, t93Lo: number, t93Hi: number, t801: number;
  const p = s.position;
  writeCode(p, s.code, 0);
  if (s.heedDrawn && (t91 = s.drawn, t793 = setFind(t91, s.code, 0) << 1, t794 = t91.slots[t793 | 1], ((t91.slots[t793] >>> 16) | (t794 << 16)) === t91.generation)) {
    return true;   // the repetition rule ends the game
  }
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
  const c = DOMINO_C[depth] ??= new Context();
  look(p, c);
  const checked = c.checks > 0 && ((p.side === WHITE ? (t795 = (p.side | KING) << 1, t796 = p.bb[t795], t92Lo = t796 << 8, t92Hi = (p.bb[t795 | 1] << 8) | (t796 >>> 24), t799 = ((t92Lo << 1) & -0x01010102) | ((t92Lo >>> 1) & 0x7f7f7f7f), t800 = ((t92Hi << 1) & -0x01010102) | ((t92Hi >>> 1) & 0x7f7f7f7f)) : (t797 = (p.side | KING) << 1, t798 = p.bb[t797 | 1], t93Lo = (p.bb[t797] >>> 8) | (t798 << 24), t93Hi = t798 >>> 8, t799 = ((t93Lo << 1) & -0x01010102) | ((t93Lo >>> 1) & 0x7f7f7f7f), t800 = ((t93Hi << 1) & -0x01010102) | ((t93Hi >>> 1) & 0x7f7f7f7f))), t801 = ((p.side ^ WHITE) | PAWN) << 1, ((t799 & p.bb[t801]) | (t800 & p.bb[t801 | 1])) !== 0);
  let any: boolean = false;
  const t802: number = p.side << 1;
  const t803 = stuckPawns(p), t804 = high;
  let ownLo: number = p.bb[t802] & ~t803;
  let ownHi: number = p.bb[t802 | 1] & ~t804;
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

const DOMINO_BOTH_C: Context[] = [];
function dominoBoth(s: Search, depth: number, live: number, tests: number): void {
  let t813: number, t814: number, t809: number, t810: number, t94Lo: number, t94Hi: number, t811: number;
  let t812: number, t95Lo: number, t95Hi: number, t815: number;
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
  const c = DOMINO_BOTH_C[depth] ??= new Context();
  look(p, c);
  const checked = c.checks > 0 && ((p.side === WHITE ? (t809 = (p.side | KING) << 1, t810 = p.bb[t809], t94Lo = t810 << 8, t94Hi = (p.bb[t809 | 1] << 8) | (t810 >>> 24), t813 = ((t94Lo << 1) & -0x01010102) | ((t94Lo >>> 1) & 0x7f7f7f7f), t814 = ((t94Hi << 1) & -0x01010102) | ((t94Hi >>> 1) & 0x7f7f7f7f)) : (t811 = (p.side | KING) << 1, t812 = p.bb[t811 | 1], t95Lo = (p.bb[t811] >>> 8) | (t812 << 24), t95Hi = t812 >>> 8, t813 = ((t95Lo << 1) & -0x01010102) | ((t95Lo >>> 1) & 0x7f7f7f7f), t814 = ((t95Hi << 1) & -0x01010102) | ((t95Hi >>> 1) & 0x7f7f7f7f))), t815 = ((p.side ^ WHITE) | PAWN) << 1, ((t813 & p.bb[t815]) | (t814 & p.bb[t815 | 1])) !== 0);
  let any: boolean = false;
  const t816: number = p.side << 1;
  const t817 = stuckPawns(p), t818 = high;
  let ownLo: number = p.bb[t816] & ~t817;
  let ownHi: number = p.bb[t816 | 1] & ~t818;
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

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
function exitIsDead(s: Search): boolean {
  const p = s.rulePosition;
  const flagged = s.ruleFlagged;
  writeCode(p, s.code, 0);
  const t96: PositionSet = s.ruleDead;
  const t823: number = setFind(t96, s.code, 0) << 1;
  const t824: number = t96.slots[t823 | 1];
  if (((t96.slots[t823] >>> 16) | (t824 << 16)) === t96.generation) {
    return true;
  }
  let proven: boolean = staticTests(p, flagged === WHITE ? ASK_WHITE : ASK_BLACK, TEST_BOTH) !== 0 || stalematedSide(p, flagged);
  if (!proven) {
    copyPosition(s.position, p);
    proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s.ruleBudget -= DOMINO_MOVES - s.budget;
    if (!proven && s.failure !== MATE) {
      proven = stuckMater(p, flagged);
      if (!proven) {
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
        s.ruleBudget -= DEEP_MOVES - s.budget;
      }
    }
  }
  if (!proven) {
    return false;
  }
  writeCode(p, s.code, 0);
  setPut(s.ruleDead, s.code, 0, 0);
  return true;
}

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
function ruleMove(s: Search, ply: number, move: number, isExit: boolean): boolean {
  const p = s.rulePosition;
  const choices = ((move >> 12) & FLAG_PROMOTION) !== 0 ? 4 : 1;
  for (let i = 0; i < choices; i++) {
    if (s.ruleBudget <= 0) {
      s.ruleFailure = BUDGET;
      return true;
    }
    s.ruleBudget--;
    const undoLo = make(p, move, PROMOTIONS[i]), undoHi = high;
    let hit: boolean = false;
    if (p.side === s.ruleFlagged && inCheck(p) && standing(p) === MATED) {
      s.ruleFailure = MATE;
      hit = true;
    } else if (!isExit) {
      hit = ruleHits(s, ply + 1);
    } else if (!exitIsDead(s)) {
      s.ruleFailure = HORIZON;
      hit = true;
    }
    unmake(p, undoLo, undoHi);
    if (hit) {
      return true;
    }
  }
  return false;
}

// The search under a move rule: depth first through the region, the exits of each position first, cut where the
// rule or repetition ends the game and where the clock's bound says that nothing can come in time.
function ruleHits(s: Search, ply: number): boolean {
  let t97: PositionSet, t827: number, t828: number, t838: number, t839: number, t841: number, t842: number;
  const p = s.rulePosition;
  writeCode(p, s.code, 0);
  if (s.useDrawn && (t97 = s.drawn, t827 = setFind(t97, s.code, 0) << 1, t828 = t97.slots[t827 | 1], ((t97.slots[t827] >>> 16) | (t828 << 16)) === t97.generation)) {
    return false;
  }
  const met = setPut(s.ruleSeen, s.code, 0, p.halfmove);
  if (met >= 0) {   // met before: again only with a lower clock
    if (met <= p.halfmove) {
      return false;
    }
    setTag(s.ruleSeen, s.code, 0, p.halfmove);
  }
  const left = s.moveRule - p.halfmove;
  if (left <= 0) {
    return false;
  }
  if (s.bounded && !inTime(s.clock, p, left)) {
    return false;
  }
  const c = new Context();
  look(p, c);
  let n: number = 16 * ply;
  const t829: number = p.side << 1;
  const t830 = stuckPawns(p), t831 = high;
  let ownLo: number = p.bb[t829] & ~t830;
  let ownHi: number = p.bb[t829 | 1] & ~t831;
  const t832: number = (p.side ^ WHITE) << 1;
  const enemiesLo = p.bb[t832];
  const enemiesHi = p.bb[t832 | 1];
  while ((ownLo | ownHi) !== 0) {
    const from = lsb(ownLo, ownHi);
    if (ownLo !== 0) ownLo &= ownLo - 1; else ownHi &= ownHi - 1;
    s.ruleFrom[n] = from;
    const t833: number = n << 1;
    const t834 = targetsOf(p, from, c), t835 = high;
    s.ruleTargets[t833] = t834;
    s.ruleTargets[t833 | 1] = t835;
    n++;
  }
  for (let i = 16 * ply; i < n; i++) {
    const from = s.ruleFrom[i];
    const kind = p.board[from] & 7;
    if (kind === PAWN) {
      const t836: number = i << 1;
      t838 = s.ruleTargets[t836];
      t839 = s.ruleTargets[t836 | 1];
    } else {
      const t837: number = i << 1;
      t838 = s.ruleTargets[t837] & enemiesLo;
      t839 = s.ruleTargets[t837 | 1] & enemiesHi;
    }
    let targetsLo: number = t838;
    let targetsHi: number = t839;
    while ((targetsLo | targetsHi) !== 0) {
      const to = lsb(targetsLo, targetsHi);
      if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      if (ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), true)) {
        return true;
      }
    }
  }
  for (let i = 16 * ply; i < n; i++) {
    const from = s.ruleFrom[i];
    const kind = p.board[from] & 7;
    if (kind === PAWN) {
      t841 = 0;
      t842 = 0;
    } else {
      const t840: number = i << 1;
      t841 = s.ruleTargets[t840] & ~enemiesLo;
      t842 = s.ruleTargets[t840 | 1] & ~enemiesHi;
    }
    let targetsLo: number = t841;
    let targetsHi: number = t842;
    while ((targetsLo | targetsHi) !== 0) {
      const to = lsb(targetsLo, targetsHi);
      if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
      if (ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), false)) {
        return true;
      }
    }
  }
  return false;
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
function runRules(s: Search, p: Position, flagged: number, moveRule: number, first: number): boolean {
  let proven: boolean = false;
  if (moveRule > 0 && p.halfmove + MAX_LEFT >= moveRule) {
    const stands = standing(p);
    copyPosition(s.rulePosition, p);
    setClear(s.ruleSeen);
    setClear(s.ruleDead);
    s.ruleFlagged = flagged;
    s.ruleBudget = RULE_MOVES;
    s.ruleFailure = NOTHING;
    s.moveRule = moveRule;
    s.bounded = p.castling === 0;
    if (stands !== PLAYING) {
      proven = p.side !== flagged || stands === STALEMATED;
      if (!proven) {
        s.ruleFailure = MATE;
      }
    } else {
      clockOpen(s.clock, p, flagged ^ WHITE, moveRule - p.halfmove);
      proven = !ruleHits(s, 0);
    }
    s.moves += RULE_MOVES - (s.ruleBudget > 0 ? s.ruleBudget : 0);
    s.failure = s.ruleFailure;
  } else if (s.useDrawn) {
    const budget = first === MATE ? DOMINO_MOVES : DEEP_MOVES;
    copyPosition(s.position, p);
    s.heedDrawn = true;
    proven = run(s, flagged, DEEP_PLIES, budget);
    s.heedDrawn = false;
    s.moves += budget - s.budget;
  }
  return proven;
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
export function cannotBeMated(s: Search, p: Position, white: boolean, moveRule: number): Proof {
  const flagged = white ? WHITE : BLACK;
  s.moves = 0;
  if (materialTest(p, flagged)) {
    return answer(s, true, MATERIAL);
  }
  if (lockTest(p, flagged === WHITE ? ASK_WHITE : ASK_BLACK) !== 0) {
    return answer(s, true, LOCK);
  }
  if (stalematedSide(p, flagged)) {
    return answer(s, true, LOCK);
  }
  copyPosition(s.position, p);
  let proven: boolean = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
  s.moves = DOMINO_MOVES - s.budget;
  if (proven) {
    return answer(s, true, DOMINO);
  }
  const first = s.failure;
  if (first !== MATE) {
    if (stuckMater(p, flagged)) {
      return answer(s, true, STUCK);
    }
    proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
    s.moves += DEEP_MOVES - s.budget;
    if (proven) {
      return answer(s, true, DEEP);
    }
  }
  s.useDrawn = false;
  proven = runRules(s, p, flagged, moveRule, first);
  if (proven) {
    return answer(s, true, RULES);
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
    const t843: number = before << 1;
    p.bb[t843] ^= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t843 | 1] ^= (1 << sq) & -(sq >> 5);
    const t844: number = (before & WHITE) << 1;
    p.bb[t844] ^= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t844 | 1] ^= (1 << sq) & -(sq >> 5);
  }
  if (man !== 0) {
    const t845: number = man << 1;
    p.bb[t845] |= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t845 | 1] |= (1 << sq) & -(sq >> 5);
    const t846: number = (man & WHITE) << 1;
    p.bb[t846] |= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t846 | 1] |= (1 << sq) & -(sq >> 5);
  }
  p.board[sq] = man;
  return before;
}

const MATERIAL_PROBLEM_FEWEST = new Int32Array(9);
function materialProblem(p: Position): number {
  for (let i = 0; i < 2; i++) {
    const us = i === 0 ? WHITE : BLACK;
    const t847: number = (us | PAWN) << 1;
    const pawns = count(p.bb[t847], p.bb[t847 | 1]);
    const t848: number = (us | BISHOP) << 1;
    const bishopsLo = p.bb[t848];
    const bishopsHi = p.bb[t848 | 1];
    const t849: number = (us | QUEEN) << 1;
    const t98: number = count(p.bb[t849], p.bb[t849 | 1]);
    const t850: number = (us | ROOK) << 1;
    const t99: number = count(p.bb[t850], p.bb[t850 | 1]);
    const t851: number = (us | KNIGHT) << 1;
    const t100: number = count(p.bb[t851], p.bb[t851 | 1]);
    const t101: number = count(bishopsLo & -0x55aa55ab, bishopsHi & -0x55aa55ab);
    const t102: number = count(bishopsLo & 0x55aa55aa, bishopsHi & 0x55aa55aa);
    const extra = (t98 > 1 ? t98 - 1 : 0) + (t99 > 2 ? t99 - 2 : 0) + (t100 > 2 ? t100 - 2 : 0) + (t101 > 1 ? t101 - 1 : 0) + (t102 > 1 ? t102 - 1 : 0);
    if (pawns > 8) {
      return PAWNS;
    }
    const t852: number = us << 1;
    if (count(p.bb[t852], p.bb[t852 | 1]) > 16) {
      return PIECES;
    }
    if (extra > 8 - pawns) {
      return PROMOTED;
    }
  }
  for (let i = 0; i < 2; i++) {
    const us = i === 0 ? WHITE : BLACK;
    const t853: number = (us | PAWN) << 1;
    const pawnsLo = p.bb[t853];
    const pawnsHi = p.bb[t853 | 1];
    let pawnFileLo: number = 0x01010101;
    let pawnFileHi: number = 0x01010101;
    const t854 = fillNorth(pawnsLo, pawnsHi, -1, -1), t855 = high;   // no two on one file: each may have stayed on its own
    if ((((t854 << 8) & pawnsLo) | (((t855 << 8) | (t854 >>> 24)) & pawnsHi)) === 0) {
      continue;
    }
    for (let j = 0; j < 9; j++) {
      MATERIAL_PROBLEM_FEWEST[j] = 0;
    }
    for (let file = 0; file < 8; file++) {
      const n = count(pawnsLo & pawnFileLo, pawnsHi & pawnFileHi);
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
    const t856: number = (us ^ WHITE) << 1;
    if (MATERIAL_PROBLEM_FEWEST[8] > 16 - count(p.bb[t856], p.bb[t856 | 1])) {
      return CAPTURES;
    }
  }
  return READ;
}

// The men that check the king on `king`, of colour by.
function checkers(p: Position, king: number, by: number): number {
  let t860: number, t861: number;
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t857: number = (by | QUEEN) << 1;
  const queensLo = p.bb[t857];
  const queensHi = p.bb[t857 | 1];
  if (by === WHITE) {
    const t858: number = king << 1;
    t860 = blackPawnFrom[t858];
    t861 = blackPawnFrom[t858 | 1];
  } else {
    const t859: number = king << 1;
    t860 = whitePawnFrom[t859];
    t861 = whitePawnFrom[t859 | 1];
  }
  const t862: number = (by | PAWN) << 1;
  const t863: number = king << 1;
  const t864: number = (by | KNIGHT) << 1;
  const t865: number = rookAt(king, occLo, occHi);
  const t866: number = (by | ROOK) << 1;
  const t867: number = bishopAt(king, occLo, occHi);
  const t868: number = (by | BISHOP) << 1;
  high = (t861 & p.bb[t862 | 1]) | (knightFrom[t863 | 1] & p.bb[t864 | 1]) | (sliderFrom[t865 + 1] & (p.bb[t866 | 1] | queensHi)) | (sliderFrom[t867 + 1] & (p.bb[t868 | 1] | queensHi));
  return (t860 & p.bb[t862]) | (knightFrom[t863] & p.bb[t864]) | (sliderFrom[t865] & (p.bb[t866] | queensLo)) | (sliderFrom[t867] & (p.bb[t868] | queensLo));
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
    const t869: number = ((king << 6) | lsb(restLo, restHi)) << 1;
    if (((between[t869] & filledLo) | (between[t869 | 1] & filledHi)) === 0) {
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
  let t875: number, t877: number, t878: number;
  const side = p.side;
  const mover = side ^ WHITE;
  const t870: number = (side | KING) << 1;
  const king = lsb(p.bb[t870], p.bb[t870 | 1]);
  const white = mover === WHITE;
  const up = white ? 8 : -8;
  const first = white ? 0 : 7;
  if (enPassant !== NO_SQUARE) {
    return safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0);
  }
  const checkingLo = checkers(p, king, mover), checkingHi = high;
  const t873: number = mover << 1;
  let allLo: number = p.bb[t873];
  let allHi: number = p.bb[t873 | 1];
  const emptyLo = ~(p.bb[16] | p.bb[0]);
  const emptyHi = ~(p.bb[17] | p.bb[1]);
  // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  // pawn that promoted: each only if one is missing
  const t874: number = side << 1;
  const missing = count(p.bb[t874], p.bb[t874 | 1]) < 16;
  const passant = missing && (t875 = (side | PAWN) << 1, count(p.bb[t875], p.bb[t875 | 1]) < 8);
  const t876: number = (mover | PAWN) << 1;
  const promoted = count(p.bb[t876], p.bb[t876 | 1]) < 8;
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
      if (free && kind === PAWN && rank === 3 && (t877 = one - up, ((emptyLo & (1 << t877) & ((t877 >> 5) - 1)) | (emptyHi & (1 << t877) & -(t877 >> 5))) !== 0) && (t878 = one - up, answersAll(king, checkingLo, checkingHi, s, (1 << t878) & ((t878 >> 5) - 1), (1 << t878) & -(t878 >> 5))) && safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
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
    const t879: number = s << 1;   // a piece's move
    let fromLo: number = kingFrom[t879];
    let fromHi: number = kingFrom[t879 | 1];
    if (kind === KNIGHT) {
      const t880: number = s << 1;
      fromLo = knightFrom[t880];
      fromHi = knightFrom[t880 | 1];
    }
    if (kind === BISHOP) {
      const t881: number = bishopAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t881];
      fromHi = sliderFrom[t881 + 1];
    }
    if (kind === ROOK) {
      const t882: number = rookAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t882];
      fromHi = sliderFrom[t882 + 1];
    }
    if (kind === QUEEN) {
      const t883: number = rookAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      const t884: number = bishopAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t883] | sliderFrom[t884];
      fromHi = sliderFrom[t883 + 1] | sliderFrom[t884 + 1];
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
  let t889: number;
  let kingFile: number = -1;
  READ_CASTLING_ROOK_FILES[0] = -1;
  READ_CASTLING_ROOK_FILES[1] = -1;
  p.castling = 0;
  for (let i = from; i < to; i++) {
    const letter = text[i] | 32;
    const white = letter !== text[i];
    const us = white ? WHITE : BLACK;
    const first = white ? 0 : 56;
    const t885: number = (us | KING) << 1;
    const king = lsb(p.bb[t885], p.bb[t885 | 1]) - first;
    let file: number = -1;
    if (text[i] === 45 || king < 0 || king > 7) {
      continue;
    }
    const t886: number = (us | ROOK) << 1;
    const rooksLo = p.bb[t886];
    const rooksHi = p.bb[t886 | 1];
    if (letter === 107) {
      for (let f = king + 1; f < 8; f++) {
        const t887: number = first + f;
        if (((rooksLo & (1 << t887) & ((t887 >> 5) - 1)) | (rooksHi & (1 << t887) & -(t887 >> 5))) !== 0) {
          file = f;
        }
      }
    } else if (letter === 113) {
      for (let f = king - 1; f >= 0; f--) {
        const t888: number = first + f;
        if (((rooksLo & (1 << t888) & ((t888 >> 5) - 1)) | (rooksHi & (1 << t888) & -(t888 >> 5))) !== 0) {
          file = f;
        }
      }
    } else if (letter >= 97 && letter <= 104 && (t889 = first + letter - 97, ((rooksLo & (1 << t889) & ((t889 >> 5) - 1)) | (rooksHi & (1 << t889) & -(t889 >> 5))) !== 0)) {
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
    const t890: number = k << 1;
    p.bb[t890] = 0;
    p.bb[t890 | 1] = 0;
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
  const t891: number = ((p.side ^ WHITE) | KING) << 1;
  if (attackedBy(p, lsb(p.bb[t891], p.bb[t891 | 1]), p.side, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1])) {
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
    this.search = gameSearch ??= newSearch();
  }
}

// The positions before this one that need to come only once more for the game to end.
function findDrawn(g: Game, repetition: number): void {
  let t902: number, t903: number, t904: number, t905: number, t906: number, t907: number;
  const s = g.search;
  const n = g.length - 1;
  s.useDrawn = false;
  if (n < 4 * (repetition - 2) + 1) {
    return;   // a position comes back at the earliest 4 plies later
  }
  setClear(s.drawn);
  for (let i = 0; i < n; i++) {
    let times: number = 0;
    for (let j = i; j < n; j += 2) {
      const t103: Int32Array = g.history;
      const t104: number = WORDS * i;
      const t900: number = t104 << 1;
      const t105: number = WORDS * j;
      const t901: number = t105 << 1;
      if (t103[t900] === t103[t901] && t103[t900 | 1] === t103[t901 | 1] && (t902 = (t104 + 1) << 1, t903 = (t105 + 1) << 1, t103[t902] === t103[t903] && t103[t902 | 1] === t103[t903 | 1]) && (t904 = (t104 + 2) << 1, t905 = (t105 + 2) << 1, t103[t904] === t103[t905] && t103[t904 | 1] === t103[t905 | 1]) && (t906 = (t104 + 3) << 1, t907 = (t105 + 3) << 1, t103[t906] === t103[t907] && t103[t906 | 1] === t103[t907 | 1])) {
        times++;
      }
    }
    if (times >= repetition - 1 && setPut(s.drawn, g.history, WORDS * i, 0) < 0) {
      s.useDrawn = true;
    }
  }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
const LOWER_FLAGS_FIRST = new Int32Array(2);
function lowerFlags(g: Game, tests: number): void {
  const p = g.position;
  const s = g.search;
  const ask = (g.blackDownAt < 0 ? ASK_WHITE : 0) | (g.whiteDownAt < 0 ? ASK_BLACK : 0);
  if (ask === 0) {
    return;
  }
  let proven: number = tests !== 0 ? staticTests(p, ask, tests) : 0;
  proven = stalematedSides(p, ask, proven);
  if ((ask & ~proven) !== 0) {
    const open = ask & ~proven;
    proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
    let deep: number = 0;
    const me = p.side === WHITE ? ASK_WHITE : ASK_BLACK;
    for (let i = 0; i < 2; i++) {
      LOWER_FLAGS_FIRST[i] = s.failures[i];
      if ((open & ~proven & (1 << i)) !== 0 && LOWER_FLAGS_FIRST[i] !== MATE) {
        deep |= 1 << i;
      }
    }
    if ((deep & me) !== 0 && stuckMater(p, p.side)) {
      proven |= me;
      deep &= ~me;
    }
    if (deep !== 0) {
      proven |= runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES);
    }
    if ((ask & ~proven) !== 0) {
      findDrawn(g, g.threefold ? 3 : 5);
      for (let i = 0; i < 2; i++) {
        if ((ask & ~proven & (1 << i)) !== 0 && runRules(s, p, i === 0 ? WHITE : BLACK, g.fiftyMoves ? 100 : 150, LOWER_FLAGS_FIRST[i])) {
          proven |= 1 << i;
        }
      }
    }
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
  let t912: number, t913: number;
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
    const t908: number = (p.side | KING) << 1;
    const t909: number = p.bb[t908];
    const t106Lo: number = t909 << 8;
    const t106Hi: number = (p.bb[t908 | 1] << 8) | (t909 >>> 24);
    t912 = ((t106Lo << 1) & -0x01010102) | ((t106Lo >>> 1) & 0x7f7f7f7f);
    t913 = ((t106Hi << 1) & -0x01010102) | ((t106Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t910: number = (p.side | KING) << 1;
    const t911: number = p.bb[t910 | 1];
    const t107Lo: number = (p.bb[t910] >>> 8) | (t911 << 24);
    const t107Hi: number = t911 >>> 8;
    t912 = ((t107Lo << 1) & -0x01010102) | ((t107Lo >>> 1) & 0x7f7f7f7f);
    t913 = ((t107Hi << 1) & -0x01010102) | ((t107Hi >>> 1) & 0x7f7f7f7f);
  }
  const t914: number = ((p.side ^ WHITE) | PAWN) << 1;
  g.checkBefore = ((t912 & p.bb[t914]) | (t913 & p.bb[t914 | 1])) !== 0;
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
  let t922: number, t923: number, t924: number, t925: number, t926: number, t927: number;
  const p = g.position;
  if (g.result !== ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
    return false;
  }
  const t915: number = p.side << 1;
  if (((p.bb[t915] & (1 << from) & ((from >> 5) - 1)) | (p.bb[t915 | 1] & (1 << from) & -(from >> 5))) === 0) {
    return false;
  }
  look(p, GAME_PLAY_C);
  const t916 = targetsOf(p, from, GAME_PLAY_C), t917 = high;
  if (((t916 & (1 << to) & ((to >> 5) - 1)) | (t917 & (1 << to) & -(to >> 5))) === 0) {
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
      const t918: number = (i - WORDS) << 1;
      const t919: number = i << 1;
      g.history[t918] = g.history[t919];
      g.history[t918 | 1] = g.history[t919 | 1];
    }
    g.length--;
  }
  const now = WORDS * g.length;
  writeCode(p, g.history, now);
  g.length++;
  g.repetitions = 1;
  for (let i = now - 2 * WORDS; i >= 0; i -= 8) {
    const t108: Int32Array = g.history;
    const t920: number = i << 1;
    const t921: number = now << 1;
    if (t108[t920] === t108[t921] && t108[t920 | 1] === t108[t921 | 1] && (t922 = (i + 1) << 1, t923 = (now + 1) << 1, t108[t922] === t108[t923] && t108[t922 | 1] === t108[t923 | 1]) && (t924 = (i + 2) << 1, t925 = (now + 2) << 1, t108[t924] === t108[t925] && t108[t924 | 1] === t108[t925 | 1]) && (t926 = (i + 3) << 1, t927 = (now + 3) << 1, t108[t926] === t108[t927] && t108[t926 | 1] === t108[t927 | 1])) {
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
  const text = new Uint8Array(fen.length), p = new Position();
  for (let i = 0; i < fen.length; i++) {
    const c = fen.charCodeAt(i);
    text[i] = c < 128 ? c : 1;
  }
  const why = readFenBytes(p, text, text.length, strict);
  if (why !== READ) throw new Error(FEN_ERRORS[why]);
  return p;
}

/* The games' searches share one memory: JavaScript does one thing at a time. */
let gameSearch: Search | null = null;

/* The memory of the searches: make one and keep it, for any number of questions. */
export function newSearch(): Search {
  const s = new Search();
  setStart(s.seen);
  setStart(s.drawn);
  setStart(s.ruleSeen);
  setStart(s.ruleDead);
  return s;
}

/* Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
   fiftyMoves and at threefold repetition with threefold; and at a dead position. */
export function newGame(p: Position, { fiftyMoves = false, threefold = false }: { fiftyMoves?: boolean; threefold?: boolean } = {}): Game {
  const g = new Game();
  gameOpen(g, p, fiftyMoves, threefold);
  return g;
}
