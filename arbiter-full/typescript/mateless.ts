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
  for (let i = 0; i < 16; i++) {
    const t114: number = i << 1;
    const t115: number = i << 1;
    to.bb[t114] = from.bb[t115];
    to.bb[t114 | 1] = from.bb[t115 | 1];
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
  let t118: number, t119: number, t129: number, t131: number;
  if (by === WHITE) {
    const t116: number = sq << 1;
    t118 = blackPawnFrom[t116];
    t119 = blackPawnFrom[t116 | 1];
  } else {
    const t117: number = sq << 1;
    t118 = whitePawnFrom[t117];
    t119 = whitePawnFrom[t117 | 1];
  }
  const pawnLo = t118;
  const pawnHi = t119;
  const t120: number = (by | PAWN) << 1;
  if (((pawnLo & p.bb[t120]) | (pawnHi & p.bb[t120 | 1])) !== 0) {
    return true;
  }
  const t121: number = sq << 1;
  const t122: number = (by | KNIGHT) << 1;
  if (((knightFrom[t121] & p.bb[t122]) | (knightFrom[t121 | 1] & p.bb[t122 | 1])) !== 0) {
    return true;
  }
  const t123: number = sq << 1;
  const t124: number = (by | KING) << 1;
  if (((kingFrom[t123] & p.bb[t124]) | (kingFrom[t123 | 1] & p.bb[t124 | 1])) !== 0) {
    return true;
  }
  const t125: number = (by | QUEEN) << 1;
  const queensLo = p.bb[t125];
  const queensHi = p.bb[t125 | 1];
  const t126: number = (by | ROOK) << 1;
  const rooksLo = p.bb[t126] | queensLo;
  const rooksHi = p.bb[t126 | 1] | queensHi;
  const t127: number = (by | BISHOP) << 1;
  const bishopsLo = p.bb[t127] | queensLo;
  const bishopsHi = p.bb[t127 | 1] | queensHi;
  const t128: number = sq << 1;
  if (((rookOpen[t128] & rooksLo) | (rookOpen[t128 | 1] & rooksHi)) !== 0 && (t129 = rookAt(sq, occLo, occHi), ((sliderFrom[t129] & rooksLo) | (sliderFrom[t129 + 1] & rooksHi)) !== 0)) {
    return true;
  }
  const t130: number = sq << 1;
  return ((bishopOpen[t130] & bishopsLo) | (bishopOpen[t130 | 1] & bishopsHi)) !== 0 && (t131 = bishopAt(sq, occLo, occHi), ((sliderFrom[t131] & bishopsLo) | (sliderFrom[t131 + 1] & bishopsHi)) !== 0);
}

// Is the side to move in check?
function inCheck(p: Position): boolean {
  const t132: number = (p.side | KING) << 1;
  return attackedBy(p, lsb(p.bb[t132], p.bb[t132 | 1]), p.side ^ WHITE, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
function attacksOf(bb: Int32Array, by: number, occLo: number, occHi: number): number {
  let t137: number, t138: number;
  if (by === WHITE) {
    const t133: number = (by | PAWN) << 1;
    const t134: number = bb[t133];
    const t6Lo: number = t134 << 8;
    const t6Hi: number = (bb[t133 | 1] << 8) | (t134 >>> 24);
    t137 = ((t6Lo << 1) & -0x01010102) | ((t6Lo >>> 1) & 0x7f7f7f7f);
    t138 = ((t6Hi << 1) & -0x01010102) | ((t6Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t135: number = (by | PAWN) << 1;
    const t136: number = bb[t135 | 1];
    const t7Lo: number = (bb[t135] >>> 8) | (t136 << 24);
    const t7Hi: number = t136 >>> 8;
    t137 = ((t7Lo << 1) & -0x01010102) | ((t7Lo >>> 1) & 0x7f7f7f7f);
    t138 = ((t7Hi << 1) & -0x01010102) | ((t7Hi >>> 1) & 0x7f7f7f7f);
  }
  const t139: number = (by | KING) << 1;
  const t140: number = lsb(bb[t139], bb[t139 | 1]) << 1;
  let aLo: number = t137 | kingFrom[t140];
  let aHi: number = t138 | kingFrom[t140 | 1];
  const t141: number = (by | KNIGHT) << 1;
  const nLo = bb[t141];
  const nHi = bb[t141 | 1];
  if ((nLo | nHi) !== 0) {
    const oneLo = ((nLo << 1) & -0x01010102) | ((nLo >>> 1) & 0x7f7f7f7f);
    const oneHi = ((nHi << 1) & -0x01010102) | ((nHi >>> 1) & 0x7f7f7f7f);
    const twoLo = ((nLo << 2) & -0x03030304) | ((nLo >>> 2) & 0x3f3f3f3f);
    const twoHi = ((nHi << 2) & -0x03030304) | ((nHi >>> 2) & 0x3f3f3f3f);
    aLo |= (oneLo << 16) | (oneLo >>> 16) | (oneHi << 16) | (twoLo << 8) | (twoLo >>> 8) | (twoHi << 24);
    aHi |= (oneHi << 16) | (oneLo >>> 16) | (oneHi >>> 16) | (twoHi << 8) | (twoLo >>> 24) | (twoHi >>> 8);
  }
  const t142: number = (by | ROOK) << 1;
  const t143: number = (by | QUEEN) << 1;
  let rLo: number = bb[t142] | bb[t143];
  let rHi: number = bb[t142 | 1] | bb[t143 | 1];
  while ((rLo | rHi) !== 0) {
    const t144: number = rookAt(lsb(rLo, rHi), occLo, occHi);
    aLo |= sliderFrom[t144];
    aHi |= sliderFrom[t144 + 1];
    if (rLo !== 0) rLo &= rLo - 1; else rHi &= rHi - 1;
  }
  const t145: number = (by | BISHOP) << 1;
  const t146: number = (by | QUEEN) << 1;
  let bLo: number = bb[t145] | bb[t146];
  let bHi: number = bb[t145 | 1] | bb[t146 | 1];
  while ((bLo | bHi) !== 0) {
    const t147: number = bishopAt(lsb(bLo, bHi), occLo, occHi);
    aLo |= sliderFrom[t147];
    aHi |= sliderFrom[t147 + 1];
    if (bLo !== 0) bLo &= bLo - 1; else bHi &= bHi - 1;
  }
  high = aHi;
  return aLo;
}

// Is the en passant capture from . to legal for the side to move? (The two pawns leave one rank at once.)
function enPassantLegal(p: Position, from: number, to: number): boolean {
  let t152: number, t153: number;
  const us = p.side;
  const them = us ^ WHITE;
  const t148: number = (us | KING) << 1;
  const king = lsb(p.bb[t148], p.bb[t148 | 1]);
  const t149: number = to ^ 8;
  const capturedLo = (1 << t149) & ((t149 >> 5) - 1);
  const capturedHi = (1 << t149) & -(t149 >> 5);
  const occLo = ((p.bb[16] | p.bb[0]) & ~((1 << from) & ((from >> 5) - 1)) & ~capturedLo) | ((1 << to) & ((to >> 5) - 1));
  const occHi = ((p.bb[17] | p.bb[1]) & ~((1 << from) & -(from >> 5)) & ~capturedHi) | ((1 << to) & -(to >> 5));
  if (us === WHITE) {
    const t150: number = king << 1;
    t152 = whitePawnFrom[t150];
    t153 = whitePawnFrom[t150 | 1];
  } else {
    const t151: number = king << 1;
    t152 = blackPawnFrom[t151];
    t153 = blackPawnFrom[t151 | 1];
  }
  const pawnLo = t152;
  const pawnHi = t153;
  const t154: number = (them | PAWN) << 1;
  if (((pawnLo & p.bb[t154] & ~capturedLo) | (pawnHi & p.bb[t154 | 1] & ~capturedHi)) !== 0) {
    return false;
  }
  const t155: number = king << 1;
  const t156: number = (them | KNIGHT) << 1;
  if (((knightFrom[t155] & p.bb[t156]) | (knightFrom[t155 | 1] & p.bb[t156 | 1])) !== 0) {
    return false;
  }
  const t157: number = (them | QUEEN) << 1;
  const queensLo = p.bb[t157];
  const queensHi = p.bb[t157 | 1];
  const t158: number = rookAt(king, occLo, occHi);
  const t159: number = (them | ROOK) << 1;
  if (((sliderFrom[t158] & (p.bb[t159] | queensLo)) | (sliderFrom[t158 + 1] & (p.bb[t159 | 1] | queensHi))) !== 0) {
    return false;
  }
  const t160: number = bishopAt(king, occLo, occHi);
  const t161: number = (them | BISHOP) << 1;
  return ((sliderFrom[t160] & (p.bb[t161] | queensLo)) | (sliderFrom[t160 + 1] & (p.bb[t161 | 1] | queensHi))) === 0;
}

// Can a pawn of the side to move legally capture onto sq en passant?
function canCaptureEnPassant(p: Position, sq: number): boolean {
  let t164: number, t165: number;
  if (p.side === WHITE) {
    const t162: number = sq << 1;
    t164 = blackPawnFrom[t162];
    t165 = blackPawnFrom[t162 | 1];
  } else {
    const t163: number = sq << 1;
    t164 = whitePawnFrom[t163];
    t165 = whitePawnFrom[t163 | 1];
  }
  const t166: number = (p.side | PAWN) << 1;
  let wLo: number = t164 & p.bb[t166];
  let wHi: number = t165 & p.bb[t166 | 1];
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
  let t173: number, t174: number, t183: number, t184: number, t185: number, t186: number;
  const us = p.side;
  const them = us ^ WHITE;
  const t167: number = (us | KING) << 1;
  const king = lsb(p.bb[t167], p.bb[t167 | 1]);
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t168: number = (them | QUEEN) << 1;
  const queensLo = p.bb[t168];
  const queensHi = p.bb[t168 | 1];
  const t169: number = (them | ROOK) << 1;
  const rooksLo = p.bb[t169] | queensLo;
  const rooksHi = p.bb[t169 | 1] | queensHi;
  const t170: number = (them | BISHOP) << 1;
  const bishopsLo = p.bb[t170] | queensLo;
  const bishopsHi = p.bb[t170 | 1] | queensHi;
  if (us === WHITE) {
    const t171: number = king << 1;
    t173 = whitePawnFrom[t171];
    t174 = whitePawnFrom[t171 | 1];
  } else {
    const t172: number = king << 1;
    t173 = blackPawnFrom[t172];
    t174 = blackPawnFrom[t172 | 1];
  }
  const pawnLo = t173;
  const pawnHi = t174;
  const t175: number = king << 1;
  const t176: number = (them | KNIGHT) << 1;
  const t177: number = (them | PAWN) << 1;
  let checkLo: number = (knightFrom[t175] & p.bb[t176]) | (pawnLo & p.bb[t177]);
  let checkHi: number = (knightFrom[t175 | 1] & p.bb[t176 | 1]) | (pawnHi & p.bb[t177 | 1]);
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t178: number = king << 1;
  const t179: number = king << 1;
  let snipersLo: number = (rookOpen[t178] & rooksLo) | (bishopOpen[t179] & bishopsLo);
  let snipersHi: number = (rookOpen[t178 | 1] & rooksHi) | (bishopOpen[t179 | 1] & bishopsHi);
  while ((snipersLo | snipersHi) !== 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
    const s = lsb(snipersLo, snipersHi);
    const t180: number = ((king << 6) | s) << 1;
    const onLineLo = between[t180] & occLo;
    const onLineHi = between[t180 | 1] & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) === 0) {
      checkLo |= (1 << s) & ((s >> 5) - 1);
      checkHi |= (1 << s) & -(s >> 5);
    } else if (!(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      const t181: number = us << 1;
      pinnedLo |= onLineLo & p.bb[t181];
      pinnedHi |= onLineHi & p.bb[t181 | 1];
    }
  }
  c.king = king;
  c.pinnedLo = pinnedLo;
  c.pinnedHi = pinnedHi;
  c.checks = (checkLo | checkHi) === 0 ? 0 : ((checkLo & (checkLo - 1)) | (checkLo !== 0 ? checkHi : checkHi & (checkHi - 1))) !== 0 ? 2 : 1;
  if ((checkLo | checkHi) === 0) {
    t185 = -1;
    t186 = -1;
  } else {
    if (((checkLo & (checkLo - 1)) | (checkLo !== 0 ? checkHi : checkHi & (checkHi - 1))) !== 0) {
      t183 = 0;
      t184 = 0;
    } else {
      const t182: number = ((king << 6) | lsb(checkLo, checkHi)) << 1;
      t183 = between[t182] | checkLo;
      t184 = between[t182 | 1] | checkHi;
    }
    t185 = t183;
    t186 = t184;
  }
  c.evadeLo = t185;
  c.evadeHi = t186;
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
function castlingOpen(occLo: number, occHi: number, king: number, rook: number): boolean {
  const rank = king & 56;
  const kingTo = rank | (rook > king ? 6 : 2);
  const rookTo = rank | (rook > king ? 5 : 3);
  const t187: number = ((king << 6) | kingTo) << 1;
  const t188: number = ((rook << 6) | rookTo) << 1;
  const wayLo = between[t187] | between[t188] | ((1 << kingTo) & ((kingTo >> 5) - 1)) | ((1 << rookTo) & ((rookTo >> 5) - 1));
  const wayHi = between[t187 | 1] | between[t188 | 1] | ((1 << kingTo) & -(kingTo >> 5)) | ((1 << rookTo) & -(rookTo >> 5));
  return ((wayLo & occLo & ~((1 << king) & ((king >> 5) - 1)) & ~((1 << rook) & ((rook >> 5) - 1))) | (wayHi & occHi & ~((1 << king) & -(king >> 5)) & ~((1 << rook) & -(rook >> 5)))) === 0;
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
function castlingSafe(p: Position, king: number, rook: number, attacksLo: number, attacksHi: number): boolean {
  const them = p.side ^ WHITE;
  const rank = king & 56;
  const kingTo = rank | (rook > king ? 6 : 2);
  const rookTo = rank | (rook > king ? 5 : 3);
  const t189: number = ((king << 6) | kingTo) << 1;
  if ((((between[t189] | ((1 << kingTo) & ((kingTo >> 5) - 1))) & attacksLo) | ((between[t189 | 1] | ((1 << kingTo) & -(kingTo >> 5))) & attacksHi)) !== 0) {
    return false;
  }
  // the rook may have stood in a rook's way
  const afterLo = ((p.bb[16] | p.bb[0]) & ~((1 << king) & ((king >> 5) - 1)) & ~((1 << rook) & ((rook >> 5) - 1))) | ((1 << kingTo) & ((kingTo >> 5) - 1)) | ((1 << rookTo) & ((rookTo >> 5) - 1));
  const afterHi = ((p.bb[17] | p.bb[1]) & ~((1 << king) & -(king >> 5)) & ~((1 << rook) & -(rook >> 5))) | ((1 << kingTo) & -(kingTo >> 5)) | ((1 << rookTo) & -(rookTo >> 5));
  const t190: number = rookAt(kingTo, afterLo, afterHi);
  const t191: number = (them | ROOK) << 1;
  const t192: number = (them | QUEEN) << 1;
  return ((sliderFrom[t190] & (p.bb[t191] | p.bb[t192])) | (sliderFrom[t190 + 1] & (p.bb[t191 | 1] | p.bb[t192 | 1]))) === 0;
}

// The legal targets of the king of the side to move: its steps and its castlings.
function kingTargets(p: Position, c: Context): number {
  const us = p.side;
  const king = c.king;
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t193: number = king << 1;
  const t194: number = us << 1;
  let targetsLo: number = kingFrom[t193] & ~p.bb[t194];
  let targetsHi: number = kingFrom[t193 | 1] & ~p.bb[t194 | 1];
  let castlesLo: number = 0;
  let castlesHi: number = 0;
  if (p.castling !== 0 && c.checks === 0) {
    const first = us === WHITE ? 0 : 2;
    for (let i = first; i < first + 2; i++) {
      if (((p.castling >> i) & 1) !== 0 && castlingOpen(occLo, occHi, king, p.castlingRook[i])) {
        const t195: number = p.castlingRook[i];
        castlesLo |= (1 << t195) & ((t195 >> 5) - 1);
        castlesHi |= (1 << t195) & -(t195 >> 5);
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
  let t203: number, t204: number, t207: number, t208: number, t211: number, t212: number;
  const kind = p.board[from] & 7;
  const us = p.side;
  if (kind === KING) {
    const t198 = kingTargets(p, c), t199 = high;
    high = t199;
    return t198;
  }
  let allowedLo: number = c.evadeLo;
  let allowedHi: number = c.evadeHi;
  if (((c.pinnedLo & (1 << from) & ((from >> 5) - 1)) | (c.pinnedHi & (1 << from) & -(from >> 5))) !== 0) {
    const t200: number = ((c.king << 6) | from) << 1;
    allowedLo &= lineOf[t200];
    allowedHi &= lineOf[t200 | 1];
  }
  if (kind === PAWN) {
    const white = us === WHITE;
    const emptyLo = ~(p.bb[16] | p.bb[0]);
    const emptyHi = ~(p.bb[17] | p.bb[1]);
    if (white) {
      const t201: number = (1 << from) & ((from >> 5) - 1);
      t203 = t201 << 8;
      t204 = (((1 << from) & -(from >> 5)) << 8) | (t201 >>> 24);
    } else {
      const t202: number = (1 << from) & -(from >> 5);
      t203 = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t202 << 24);
      t204 = t202 >>> 8;
    }
    const oneLo = t203 & emptyLo;
    const oneHi = t204 & emptyHi;
    if (white) {
      const t205: number = oneLo & 0x00ff0000;
      t207 = t205 << 8;
      t208 = t205 >>> 24;
    } else {
      const t206: number = oneHi & 0x0000ff00;
      t207 = t206 << 24;
      t208 = t206 >>> 8;
    }
    const twoLo = t207 & emptyLo;
    const twoHi = t208 & emptyHi;
    if (white) {
      const t209: number = from << 1;
      t211 = whitePawnFrom[t209];
      t212 = whitePawnFrom[t209 | 1];
    } else {
      const t210: number = from << 1;
      t211 = blackPawnFrom[t210];
      t212 = blackPawnFrom[t210 | 1];
    }
    const hitsLo = t211;
    const hitsHi = t212;
    const t213: number = (us ^ WHITE) << 1;
    let targetsLo: number = (oneLo | twoLo | (hitsLo & p.bb[t213])) & allowedLo;
    let targetsHi: number = (oneHi | twoHi | (hitsHi & p.bb[t213 | 1])) & allowedHi;
    if (p.enPassant !== NO_SQUARE && ((hitsLo & (1 << p.enPassant) & ((p.enPassant >> 5) - 1)) | (hitsHi & (1 << p.enPassant) & -(p.enPassant >> 5))) !== 0 && enPassantLegal(p, from, p.enPassant)) {
      targetsLo |= (1 << p.enPassant) & ((p.enPassant >> 5) - 1);
      targetsHi |= (1 << p.enPassant) & -(p.enPassant >> 5);
    }
    high = targetsHi;
    return targetsLo;
  }
  const t214: number = us << 1;
  allowedLo &= ~p.bb[t214];
  allowedHi &= ~p.bb[t214 | 1];
  if (kind === KNIGHT) {
    const t215: number = from << 1;
    high = knightFrom[t215 | 1] & allowedHi;
    return knightFrom[t215] & allowedLo;
  }
  if (kind === BISHOP) {
    const t216: number = bishopAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
    high = sliderFrom[t216 + 1] & allowedHi;
    return sliderFrom[t216] & allowedLo;
  }
  if (kind === ROOK) {
    const t217: number = rookAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
    high = sliderFrom[t217 + 1] & allowedHi;
    return sliderFrom[t217] & allowedLo;
  }
  const t218: number = rookAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
  const t219: number = bishopAt(from, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
  high = (sliderFrom[t218 + 1] | sliderFrom[t219 + 1]) & allowedHi;
  return (sliderFrom[t218] | sliderFrom[t219]) & allowedLo;
}

// The flags of the move from . to of a man of this kind.
function flagsOf(p: Position, kind: number, from: number, to: number): number {
  let t220: number;
  if (kind === PAWN) {
    if (to === p.enPassant) {
      return FLAG_EN_PASSANT;
    }
    if (to === from + 16 || from === to + 16) {
      return FLAG_DOUBLE;
    }
    return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
  }
  if (kind === KING && (t220 = p.side << 1, ((p.bb[t220] & (1 << to) & ((to >> 5) - 1)) | (p.bb[t220 | 1] & (1 << to) & -(to >> 5))) !== 0)) {
    return FLAG_CASTLE;
  }
  return 0;
}

// The pawns of the side to move that no move is left to, pins and checks aside.
function stuckPawns(p: Position): number {
  let t222: number, t223: number;
  if (p.enPassant !== NO_SQUARE) {
    high = 0;
    return 0;
  }
  const emptyLo = ~(p.bb[16] | p.bb[0]);
  const emptyHi = ~(p.bb[17] | p.bb[1]);
  const t221: number = (p.side ^ WHITE) << 1;
  const enemiesLo = p.bb[t221];
  const enemiesHi = p.bb[t221 | 1];
  if (p.side === WHITE) {
    const t8Lo: number = (enemiesLo >>> 8) | (enemiesHi << 24);
    const t8Hi: number = enemiesHi >>> 8;
    t222 = (emptyLo >>> 8) | (emptyHi << 24) | ((t8Lo << 1) & -0x01010102) | ((t8Lo >>> 1) & 0x7f7f7f7f);
    t223 = (emptyHi >>> 8) | ((t8Hi << 1) & -0x01010102) | ((t8Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t9Lo: number = enemiesLo << 8;
    const t9Hi: number = (enemiesHi << 8) | (enemiesLo >>> 24);
    t222 = (emptyLo << 8) | ((t9Lo << 1) & -0x01010102) | ((t9Lo >>> 1) & 0x7f7f7f7f);
    t223 = (emptyHi << 8) | (emptyLo >>> 24) | ((t9Hi << 1) & -0x01010102) | ((t9Hi >>> 1) & 0x7f7f7f7f);
  }
  const freeLo = t222;
  const freeHi = t223;
  const t224: number = (p.side | PAWN) << 1;
  high = p.bb[t224 | 1] & ~freeHi;
  return p.bb[t224] & ~freeLo;
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
const WRITE_MOVES_C = new Context();
function writeMoves(p: Position, out: Int32Array, at: number): number {
  look(p, WRITE_MOVES_C);
  let n: number = at;
  const t225: number = p.side << 1;
  const t226 = stuckPawns(p), t227 = high;
  let ownLo: number = p.bb[t225] & ~t226;
  let ownHi: number = p.bb[t225 | 1] & ~t227;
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
  let t233: number, t234: number, t237: number, t238: number, t239: number, t240: number;
  look(p, COUNT_MOVES_C);
  let n: number = 0;
  const t230: number = p.side << 1;
  let ownLo: number = p.bb[t230];
  let ownHi: number = p.bb[t230 | 1];
  const t231: number = (p.side | PAWN) << 1;
  const pawnsLo = p.bb[t231] & ~COUNT_MOVES_C.pinnedLo;
  const pawnsHi = p.bb[t231 | 1] & ~COUNT_MOVES_C.pinnedHi;
  if (p.enPassant === NO_SQUARE) {   // the pawns that are not pinned, all at once
    const white = p.side === WHITE;
    const emptyLo = ~(p.bb[16] | p.bb[0]);
    const emptyHi = ~(p.bb[17] | p.bb[1]);
    const t232: number = (p.side ^ WHITE) << 1;
    const enemiesLo = p.bb[t232];
    const enemiesHi = p.bb[t232 | 1];
    const lastLo = white ? 0 : 0x000000ff;
    const lastHi = white ? -0x01000000 : 0;
    if (white) {
      t233 = pawnsLo << 8;
      t234 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t233 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t234 = pawnsHi >>> 8;
    }
    let oneLo: number = t233 & emptyLo;
    let oneHi: number = t234 & emptyHi;
    if (white) {
      const t235: number = oneLo & 0x00ff0000;
      t237 = t235 << 8;
      t238 = t235 >>> 24;
    } else {
      const t236: number = oneHi & 0x0000ff00;
      t237 = t236 << 24;
      t238 = t236 >>> 8;
    }
    const twoLo = t237 & emptyLo & COUNT_MOVES_C.evadeLo;
    const twoHi = t238 & emptyHi & COUNT_MOVES_C.evadeHi;
    if (white) {
      t239 = pawnsLo << 8;
      t240 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t239 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t240 = pawnsHi >>> 8;
    }
    const upLo = t239;
    const upHi = t240;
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
  let t245: number, t246: number;
  look(p, STANDING_C);
  const us = p.side;
  const t243: number = us << 1;
  const ownLo = p.bb[t243];
  const ownHi = p.bb[t243 | 1];
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  if (STANDING_C.checks === 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
    const freeLo = ~STANDING_C.pinnedLo;
    const freeHi = ~STANDING_C.pinnedHi;
    const t244: number = (us | PAWN) << 1;
    const pawnsLo = p.bb[t244] & freeLo;
    const pawnsHi = p.bb[t244 | 1] & freeHi;
    if (us === WHITE) {
      t245 = pawnsLo << 8;
      t246 = (pawnsHi << 8) | (pawnsLo >>> 24);
    } else {
      t245 = (pawnsLo >>> 8) | (pawnsHi << 24);
      t246 = pawnsHi >>> 8;
    }
    if (((t245 & ~occLo) | (t246 & ~occHi)) !== 0) {
      return PLAYING;
    }
    const t247: number = (us | KNIGHT) << 1;
    let wLo: number = p.bb[t247] & freeLo;
    let wHi: number = p.bb[t247 | 1] & freeHi;
    while ((wLo | wHi) !== 0) {
      const t248: number = lsb(wLo, wHi) << 1;
      if (((knightFrom[t248] & ~ownLo) | (knightFrom[t248 | 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
    const t249: number = (us | BISHOP) << 1;
    const t250: number = (us | QUEEN) << 1;
    wLo = (p.bb[t249] | p.bb[t250]) & freeLo;
    wHi = (p.bb[t249 | 1] | p.bb[t250 | 1]) & freeHi;
    while ((wLo | wHi) !== 0) {
      const t251: number = bishopAt(lsb(wLo, wHi), occLo, occHi);
      if (((sliderFrom[t251] & ~ownLo) | (sliderFrom[t251 + 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
    const t252: number = (us | ROOK) << 1;
    const t253: number = (us | QUEEN) << 1;
    wLo = (p.bb[t252] | p.bb[t253]) & freeLo;
    wHi = (p.bb[t252 | 1] | p.bb[t253 | 1]) & freeHi;
    while ((wLo | wHi) !== 0) {
      const t254: number = rookAt(lsb(wLo, wHi), occLo, occHi);
      if (((sliderFrom[t254] & ~ownLo) | (sliderFrom[t254 + 1] & ~ownHi)) !== 0) {
        return PLAYING;
      }
      if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
    }
  }
  const t255 = kingTargets(p, STANDING_C), t256 = high;
  if ((t255 | t256) !== 0) {
    return PLAYING;
  }
  if (STANDING_C.checks === 2 && p.enPassant === NO_SQUARE) {
    return MATED;
  }
  const t257 = stuckPawns(p), t258 = high;
  let restLo: number = ownLo & ~t257 & ~((1 << STANDING_C.king) & ((STANDING_C.king >> 5) - 1));
  let restHi: number = ownHi & ~t258 & ~((1 << STANDING_C.king) & -(STANDING_C.king >> 5));
  while ((restLo | restHi) !== 0) {
    const t259 = targetsOf(p, lsb(restLo, restHi), STANDING_C), t260 = high;
    if ((t259 | t260) !== 0) {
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
    const t261: number = man << 1;
    p.bb[t261] ^= fLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1));
    p.bb[t261 | 1] ^= fHi ^ ((1 << kingTo) & -(kingTo >> 5));
    const t262: number = rook << 1;
    p.bb[t262] ^= tLo ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t262 | 1] ^= tHi ^ ((1 << rookTo) & -(rookTo >> 5));
    const t263: number = us << 1;
    p.bb[t263] ^= fLo ^ tLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1)) ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t263 | 1] ^= fHi ^ tHi ^ ((1 << kingTo) & -(kingTo >> 5)) ^ ((1 << rookTo) & -(rookTo >> 5));
    p.board[from] = 0;
    p.board[to] = 0;
    p.board[kingTo] = man;
    p.board[rookTo] = rook;
    p.halfmove = halfmove + 1;
  } else {
    captured = p.board[to];
    if (captured !== 0) {
      const t264: number = captured << 1;
      p.bb[t264] ^= tLo;
      p.bb[t264 | 1] ^= tHi;
      const t265: number = them << 1;
      p.bb[t265] ^= tLo;
      p.bb[t265 | 1] ^= tHi;
    } else if ((flags & FLAG_EN_PASSANT) !== 0) {
      const t266: number = (them | PAWN) << 1;
      const t267: number = to ^ 8;
      p.bb[t266] ^= (1 << t267) & ((t267 >> 5) - 1);
      p.bb[t266 | 1] ^= (1 << t267) & -(t267 >> 5);
      const t268: number = them << 1;
      const t269: number = to ^ 8;
      p.bb[t268] ^= (1 << t269) & ((t269 >> 5) - 1);
      p.bb[t268 | 1] ^= (1 << t269) & -(t269 >> 5);
      p.board[to ^ 8] = 0;
    }
    const now = (flags & FLAG_PROMOTION) !== 0 ? us | promotion : man;
    const t270: number = man << 1;
    p.bb[t270] ^= fLo;
    p.bb[t270 | 1] ^= fHi;
    const t271: number = now << 1;
    p.bb[t271] ^= tLo;
    p.bb[t271 | 1] ^= tHi;
    const t272: number = us << 1;
    p.bb[t272] ^= fLo | tLo;
    p.bb[t272 | 1] ^= fHi | tHi;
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
  const t273: number = enPassant + 1;
  high = (t273 >>> 4) | (halfmove << 3);
  return move | (man << 16) | (captured << 20) | (castling << 24) | (t273 << 28);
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
    const t274: number = man << 1;
    p.bb[t274] ^= fLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1));
    p.bb[t274 | 1] ^= fHi ^ ((1 << kingTo) & -(kingTo >> 5));
    const t275: number = rook << 1;
    p.bb[t275] ^= tLo ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t275 | 1] ^= tHi ^ ((1 << rookTo) & -(rookTo >> 5));
    const t276: number = us << 1;
    p.bb[t276] ^= fLo ^ tLo ^ ((1 << kingTo) & ((kingTo >> 5) - 1)) ^ ((1 << rookTo) & ((rookTo >> 5) - 1));
    p.bb[t276 | 1] ^= fHi ^ tHi ^ ((1 << kingTo) & -(kingTo >> 5)) ^ ((1 << rookTo) & -(rookTo >> 5));
    p.board[kingTo] = 0;
    p.board[rookTo] = 0;
    p.board[from] = man;
    p.board[to] = rook;
  } else {
    const t277: number = p.board[to] << 1;
    p.bb[t277] ^= tLo;
    p.bb[t277 | 1] ^= tHi;
    const t278: number = man << 1;
    p.bb[t278] ^= fLo;
    p.bb[t278 | 1] ^= fHi;
    const t279: number = us << 1;
    p.bb[t279] ^= fLo | tLo;
    p.bb[t279 | 1] ^= fHi | tHi;
    p.board[from] = man;
    p.board[to] = captured;
    if (captured !== 0) {
      const t280: number = captured << 1;
      p.bb[t280] ^= tLo;
      p.bb[t280 | 1] ^= tHi;
      const t281: number = them << 1;
      p.bb[t281] ^= tLo;
      p.bb[t281 | 1] ^= tHi;
    } else if ((flags & FLAG_EN_PASSANT) !== 0) {
      const t282: number = (them | PAWN) << 1;
      const t283: number = to ^ 8;
      p.bb[t282] ^= (1 << t283) & ((t283 >> 5) - 1);
      p.bb[t282 | 1] ^= (1 << t283) & -(t283 >> 5);
      const t284: number = them << 1;
      const t285: number = to ^ 8;
      p.bb[t284] ^= (1 << t285) & ((t285 >> 5) - 1);
      p.bb[t284 | 1] ^= (1 << t285) & -(t285 >> 5);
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
  let t291: number, t292: number;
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
        const t286: number = p.castlingRook[i];
        middleLo |= (1 << t286) & ((t286 >> 5) - 1);
        middleHi |= (1 << t286) & -(t286 >> 5);
      }
    }
  }
  if (p.enPassant !== NO_SQUARE) {
    lastLo |= (1 << p.enPassant) & ((p.enPassant >> 5) - 1);
    lastHi |= (1 << p.enPassant) & -(p.enPassant >> 5);
  }
  const t287: number = at << 1;
  out[t287] = pawnsLo | queensLo | rooksLo;
  out[t287 | 1] = pawnsHi | queensHi | rooksHi;
  const t288: number = (at + 1) << 1;
  out[t288] = middleLo;
  out[t288 | 1] = middleHi;
  const t289: number = (at + 2) << 1;
  out[t289] = knightsLo | rooksLo | bishopsLo;
  out[t289 | 1] = knightsHi | rooksHi | bishopsHi;
  const t290: number = (at + 3) << 1;
  if (p.side === WHITE) {
    t291 = lastLo;
    t292 = lastHi;
  } else {
    t291 = ~lastLo;
    t292 = ~lastHi;
  }
  out[t290] = t291;
  out[t290 | 1] = t292;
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
      const t293: number = i << 1;
      s.slots[t293] = 0;
      s.slots[t293 | 1] = 0;
    }
    for (let i = 0; i < (SLOT << s.spareRoom); i++) {
      const t294: number = i << 1;
      s.spare[t294] = 0;
      s.spare[t294 | 1] = 0;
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
  let t302: number, t303: number, t304: number, t301: number, t299: number, t300: number;
  const t295: number = at << 1;
  const aLo = k[t295];
  const aHi = k[t295 | 1];
  const t296: number = (at + 1) << 1;
  const bLo = k[t296];
  const bHi = k[t296 | 1];
  const t297: number = (at + 2) << 1;
  const cLo = k[t297];
  const cHi = k[t297 | 1];
  const t298: number = (at + 3) << 1;
  const dLo = k[t298];
  const dHi = k[t298 | 1];
  let slot: number = codeHash(aLo, aHi, bLo, bHi, cLo, cHi, dLo, dHi, s.bits);
  const last = (1 << s.bits) - 1;
  let i: number = SLOT * slot;
  while ((t299 = i << 1, t300 = s.slots[t299 | 1], ((s.slots[t299] >>> 16) | (t300 << 16)) === s.generation && (t301 = (i + 1) << 1, s.slots[t301] !== aLo || s.slots[t301 | 1] !== aHi || (t302 = (i + 2) << 1, s.slots[t302] !== bLo || s.slots[t302 | 1] !== bHi) || (t303 = (i + 3) << 1, s.slots[t303] !== cLo || s.slots[t303 | 1] !== cHi) || (t304 = (i + 4) << 1, s.slots[t304] !== dLo || s.slots[t304 | 1] !== dHi)))) {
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
    const t305: number = i << 1;
    const t306: number = old[t305 | 1];
    if (((old[t305] >>> 16) | (t306 << 16)) !== before) {
      continue;
    }
    const to = setFind(s, old, i + 1);
    const t307: number = to << 1;
    const t308: number = s.generation;
    const t309: number = i << 1;
    s.slots[t307] = (t308 << 16) | (old[t309] & 0x0000ffff);
    s.slots[t307 | 1] = t308 >>> 16;
    for (let j = 1; j < SLOT; j++) {
      const t310: number = (to + j) << 1;
      const t311: number = (i + j) << 1;
      s.slots[t310] = old[t311];
      s.slots[t310 | 1] = old[t311 | 1];
    }
  }
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
function setPut(s: PositionSet, k: Int32Array, at: number, tag: number): number {
  const i = setFind(s, k, at);
  const t314: number = i << 1;
  const t315: number = s.slots[t314 | 1];
  if (((s.slots[t314] >>> 16) | (t315 << 16)) === s.generation) {
    const t316: number = i << 1;
    return s.slots[t316] & 0x0000ffff;
  }
  const t317: number = i << 1;
  const t318: number = s.generation;
  s.slots[t317] = (t318 << 16) | tag;
  s.slots[t317 | 1] = t318 >>> 16;
  for (let j = 0; j < WORDS; j++) {
    const t319: number = (i + 1 + j) << 1;
    const t320: number = (at + j) << 1;
    s.slots[t319] = k[t320];
    s.slots[t319 | 1] = k[t320 | 1];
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
  const t321: number = i << 1;
  const t322: number = s.generation;
  s.slots[t321] = (t322 << 16) | tag;
  s.slots[t321 | 1] = t322 >>> 16;
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const ASK_WHITE = 1;
const ASK_BLACK = 2;

// The material test: has the mater of `flagged` too little material to mate at all?
function materialTest(p: Position, flagged: number): boolean {
  let t330: number;
  const mater = flagged ^ WHITE;
  const t323: number = (mater | ROOK) << 1;
  const t324: number = (mater | QUEEN) << 1;
  if ((p.bb[t323] | p.bb[t324] | p.bb[t323 | 1] | p.bb[t324 | 1]) !== 0) {
    return false;
  }
  const t325: number = (mater | KNIGHT) << 1;
  const knightsLo = p.bb[t325];
  const knightsHi = p.bb[t325 | 1];
  const t326: number = (mater | BISHOP) << 1;
  const bishopsLo = p.bb[t326];
  const bishopsHi = p.bb[t326 | 1];
  if ((knightsLo | bishopsLo | knightsHi | bishopsHi) === 0) {
    const t327: number = (mater | PAWN) << 1;
    return (p.bb[t327] | p.bb[t327 | 1]) === 0;
  }
  if ((p.bb[18] | p.bb[2] | p.bb[19] | p.bb[3]) !== 0) {
    return false;
  }
  const t328: number = (flagged | KNIGHT) << 1;
  const ownKnightsLo = p.bb[t328];
  const ownKnightsHi = p.bb[t328 | 1];
  const t329: number = (flagged | BISHOP) << 1;
  const ownBishopsLo = p.bb[t329];
  const ownBishopsHi = p.bb[t329 | 1];
  if ((knightsLo | knightsHi) !== 0) {
    return (bishopsLo | bishopsHi) === 0 && !(((knightsLo & (knightsLo - 1)) | (knightsLo !== 0 ? knightsHi : knightsHi & (knightsHi - 1))) !== 0) && (t330 = (flagged | ROOK) << 1, (ownKnightsLo | ownBishopsLo | p.bb[t330] | ownKnightsHi | ownBishopsHi | p.bb[t330 | 1]) === 0);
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
  const t335: boolean = ((darkLo & (darkLo - 1)) | (darkLo !== 0 ? darkHi : darkHi & (darkHi - 1))) !== 0;
  const t336: boolean = ((lightLo & (lightLo - 1)) | (lightLo !== 0 ? lightHi : lightHi & (lightHi - 1))) !== 0;
  high = (t335 ? 0x55aa55aa : 0) | (t336 ? -0x55aa55ab : 0);
  return (t335 ? 0x55aa55aa : 0) | (t336 ? -0x55aa55ab : 0);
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
  const t337 = twinSquares(c.wbLo, c.wbHi), t338 = high;
  c.wTwinLo = t337;
  c.wTwinHi = t338;
  const t339 = twinSquares(c.bbLo, c.bbHi), t340 = high;
  c.bTwinLo = t339;
  c.bTwinHi = t340;
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater?
function netLeaks(c: Census, s: Reach, flagged: number): boolean {
  let t341: number, t342: number;
  const white = flagged === WHITE;
  if (white) {
    const t11Lo: number = (s.bBishLo << 8) | (s.bBishLo >>> 8) | (s.bBishHi << 24);
    const t11Hi: number = (s.bBishHi << 8) | (s.bBishLo >>> 24) | (s.bBishHi >>> 8);
    const t12Lo: number = (s.bConeLo >>> 8) | (s.bConeHi << 24);
    const t12Hi: number = s.bConeHi >>> 8;
    t341 = ((t11Lo << 1) & -0x01010102) | ((t11Lo >>> 1) & 0x7f7f7f7f) | ((t12Lo << 1) & -0x01010102) | ((t12Lo >>> 1) & 0x7f7f7f7f);
    t342 = ((t11Hi << 1) & -0x01010102) | ((t11Hi >>> 1) & 0x7f7f7f7f) | ((t12Hi << 1) & -0x01010102) | ((t12Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t13Lo: number = (s.wBishLo << 8) | (s.wBishLo >>> 8) | (s.wBishHi << 24);
    const t13Hi: number = (s.wBishHi << 8) | (s.wBishLo >>> 24) | (s.wBishHi >>> 8);
    const t14Lo: number = s.wConeLo << 8;
    const t14Hi: number = (s.wConeHi << 8) | (s.wConeLo >>> 24);
    t341 = ((t13Lo << 1) & -0x01010102) | ((t13Lo >>> 1) & 0x7f7f7f7f) | ((t14Lo << 1) & -0x01010102) | ((t14Lo >>> 1) & 0x7f7f7f7f);
    t342 = ((t13Hi << 1) & -0x01010102) | ((t13Hi >>> 1) & 0x7f7f7f7f) | ((t14Hi << 1) & -0x01010102) | ((t14Hi >>> 1) & 0x7f7f7f7f);
  }
  const hitsLo = t341;
  const hitsHi = t342;
  const kingLo = white ? s.wKingLo : s.bKingLo;
  const kingHi = white ? s.wKingHi : s.bKingHi;
  const t343 = zone(white ? s.bKingLo : s.wKingLo, white ? s.bKingHi : s.wKingHi), t344 = high;
  const freeLo = ~((white ? s.wConeLo : s.bConeLo) | s.boxedLo | t343 | hitsLo);
  const freeHi = ~((white ? s.wConeHi : s.bConeHi) | s.boxedHi | t344 | hitsHi);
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

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
function diagonalMeets(from: number, blockLo: number, blockHi: number, squaresLo: number, squaresHi: number): boolean {
  const t346: number = bishopAt(from, blockLo, blockHi);
  return ((sliderFrom[t346] & squaresLo) | (sliderFrom[t346 + 1] & squaresHi)) !== 0;
}

function stalemateGuard(takenLo: number, takenHi: number, reachLo: number, reachHi: number, shutLo: number, shutHi: number, enemyKingLo: number, enemyKingHi: number, enemyBishops: boolean, blockLo: number, blockHi: number): number {
  let guardLo: number = 0;
  let guardHi: number = 0;
  while ((takenLo | takenHi) !== 0) {
    const sq = lsb(takenLo, takenHi);
    const pawnLo = (1 << sq) & ((sq >> 5) - 1);
    const pawnHi = (1 << sq) & -(sq >> 5);
    const t347: number = sq << 1;
    const nearLo = kingFrom[t347];
    const nearHi = kingFrom[t347 | 1];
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
      const t348: number = k << 1;
      if (((kingFrom[t348] & ~closedLo) | (kingFrom[t348 | 1] & ~closedHi)) !== 0) {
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
  let t349: number, t350: number, t352: number, t353: number, t355: number, t356: number, t19Lo: number;
  let t19Hi: number, t20Lo: number, t20Hi: number;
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
    const t15Lo: number = kingLo << 8;
    const t15Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t349 = ((t15Lo << 1) & -0x01010102) | ((t15Lo >>> 1) & 0x7f7f7f7f);
    t350 = ((t15Hi << 1) & -0x01010102) | ((t15Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t16Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t16Hi: number = kingHi >>> 8;
    t349 = ((t16Lo << 1) & -0x01010102) | ((t16Lo >>> 1) & 0x7f7f7f7f);
    t350 = ((t16Hi << 1) & -0x01010102) | ((t16Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t349 & pawnsLo;
  const checkingHi = t350 & pawnsHi;
  if ((checkingLo | checkingHi) === 0) {
    high = kingHi;
    return kingLo;
  }
  const t351: number = lsb(kingLo, kingHi) << 1;
  if (!white) {
    const t17Lo: number = pawnsLo << 8;
    const t17Hi: number = (pawnsHi << 8) | (pawnsLo >>> 24);
    t352 = ((t17Lo << 1) & -0x01010102) | ((t17Lo >>> 1) & 0x7f7f7f7f);
    t353 = ((t17Hi << 1) & -0x01010102) | ((t17Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t18Lo: number = (pawnsLo >>> 8) | (pawnsHi << 24);
    const t18Hi: number = pawnsHi >>> 8;
    t352 = ((t18Lo << 1) & -0x01010102) | ((t18Lo >>> 1) & 0x7f7f7f7f);
    t353 = ((t18Hi << 1) & -0x01010102) | ((t18Hi >>> 1) & 0x7f7f7f7f);
  }
  const t354: number = lsb(enemyLo, enemyHi) << 1;
  const stepsLo = kingFrom[t351] & ~ownLo & ~t352 & ~kingFrom[t354];
  const stepsHi = kingFrom[t351 | 1] & ~ownHi & ~t353 & ~kingFrom[t354 | 1];
  if ((stepsLo | stepsHi) === 0 || ((!white ? (t19Lo = checkingLo << 8, t19Hi = (checkingHi << 8) | (checkingLo >>> 24), t355 = ((t19Lo << 1) & -0x01010102) | ((t19Lo >>> 1) & 0x7f7f7f7f), t356 = ((t19Hi << 1) & -0x01010102) | ((t19Hi >>> 1) & 0x7f7f7f7f)) : (t20Lo = (checkingLo >>> 8) | (checkingHi << 24), t20Hi = checkingHi >>> 8, t355 = ((t20Lo << 1) & -0x01010102) | ((t20Lo >>> 1) & 0x7f7f7f7f), t356 = ((t20Hi << 1) & -0x01010102) | ((t20Hi >>> 1) & 0x7f7f7f7f))), ((t355 & ownLo) | (t356 & ownHi)) !== 0)) {
    high = kingHi;
    return kingLo;
  }
  high = stepsHi;
  return stepsLo;
}

// One level of the lock detector: walls . fixed pawns . the kings' reaches . the squares they take on
// . walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
function lockLevel(c: Census, frozenLo: number, frozenHi: number, out: Reach): boolean {
  let t364: number, t365: number, t368: number, t369: number, t372: number, t373: number, t376: number;
  let t377: number;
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
  const t357 = fillNorth(wpLo, wpHi, ~((bpLo & ~wkLo) | frozenLo), ~((bpHi & ~wkHi) | frozenHi)), t358 = high;
  const t21Lo: number = t357;
  const t21Hi: number = t358;
  const t359 = fillSouth(bpLo, bpHi, ~((wpLo & ~bkLo) | frozenLo), ~((wpHi & ~bkHi) | frozenHi)), t360 = high;
  const t22Lo: number = t359;
  const t22Hi: number = t360;
  const t361: number = ((t21Lo << 1) & -0x01010102) | ((t21Lo >>> 1) & 0x7f7f7f7f);
  if (((t22Lo & 0x000000ff) | ((t361 << 8) & t22Lo) | (t21Hi & -0x01000000) | ((((((t21Hi << 1) & -0x01010102) | ((t21Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t361 >>> 24)) & t22Hi)) !== 0) {
    return false;
  }
  if (whiteFrozen) {
    const t362 = zone(wkLo, wkHi), t363 = high;
    t364 = t362;
    t365 = t363;
  } else {
    t364 = 0;
    t365 = 0;
  }
  const nearWhiteLo = t364;
  const nearWhiteHi = t365;
  if (blackFrozen) {
    const t366 = zone(bkLo, bkHi), t367 = high;
    t368 = t366;
    t369 = t367;
  } else {
    t368 = 0;
    t369 = 0;
  }
  const nearBlackLo = t368;
  const nearBlackHi = t369;
  if ((frozenLo | frozenHi) === 0 && c.side === WHITE) {
    const t370 = checkSeed(c), t371 = high;
    t372 = t370;
    t373 = t371;
  } else {
    t372 = wkLo;
    t373 = wkHi;
  }
  const wSeedLo = t372;
  const wSeedHi = t373;
  if ((frozenLo | frozenHi) === 0 && c.side === BLACK) {
    const t374 = checkSeed(c), t375 = high;
    t376 = t374;
    t377 = t375;
  } else {
    t376 = bkLo;
    t377 = bkHi;
  }
  const bSeedLo = t376;
  const bSeedHi = t377;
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
    const t378: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t378 << 24));
    const wfHi = wFixedHi & wWallHi & (t378 >>> 8);
    const t379: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t379 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t379 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    const t23Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t23Hi: number = bfHi >>> 8;
    const bHitsLo = ((t23Lo << 1) & -0x01010102) | ((t23Lo >>> 1) & 0x7f7f7f7f);
    const bHitsHi = ((t23Hi << 1) & -0x01010102) | ((t23Hi >>> 1) & 0x7f7f7f7f);
    const t24Lo: number = wfLo << 8;
    const t24Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const wHitsLo = ((t24Lo << 1) & -0x01010102) | ((t24Lo >>> 1) & 0x7f7f7f7f);
    const wHitsHi = ((t24Hi << 1) & -0x01010102) | ((t24Hi >>> 1) & 0x7f7f7f7f);
    const wLo = fillKing(wKingLo, wKingHi, ~(wfLo | bHitsLo | nearBlackLo), ~(wfHi | bHitsHi | nearBlackHi)), wHi = high;
    const bLo = fillKing(bKingLo, bKingHi, ~(bfLo | wHitsLo | nearWhiteLo), ~(bfHi | wHitsHi | nearWhiteHi)), bHi = high;
    if ((whiteFrozen && (wLo !== wkLo || wHi !== wkHi)) || (blackFrozen && (bLo !== bkLo || bHi !== bkHi))) {
      return false;   // the frozen king can move
    }
    const t25Lo: number = bTakeLo | bLo;
    const t25Hi: number = bTakeHi | bHi;
    const t384 = fillSouth(t25Lo & ~bWallLo, t25Hi & ~bWallHi, ~bWallLo, ~bWallHi), t385 = high;
    const btLo = t25Lo | (t384 >>> 8) | (t385 << 24);
    const btHi = t25Hi | (t385 >>> 8);
    const t26Lo: number = wTakeLo | wLo;
    const t26Hi: number = wTakeHi | wHi;
    const t386 = fillNorth(t26Lo & ~wWallLo, t26Hi & ~wWallHi, ~wWallLo, ~wWallHi), t387 = high;
    const wtLo = t26Lo | (t386 << 8);
    const wtHi = t26Hi | (t387 << 8) | (t386 >>> 24);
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
      const t388 = stalemateGuard(wTakenLo, wTakenHi, wLo, wHi, wfLo | bHitsLo, wfHi | bHitsHi, bLo, bHi, (c.bbLo | c.bbHi) !== 0, blockLo, blockHi), t389 = high;
      wgLo = t388;
      wgHi = t389;
    }
    if ((c.bbLo | c.bbHi) === 0 && (bTakenLo | bTakenHi) !== 0 && bpLo === bfLo && bpHi === bfHi) {
      const t390 = stalemateGuard(bTakenLo, bTakenHi, bLo, bHi, bfLo | wHitsLo, bfHi | wHitsHi, wLo, wHi, (c.wbLo | c.wbHi) !== 0, blockLo, blockHi), t391 = high;
      bgLo = t390;
      bgHi = t391;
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
    const t27Lo: number = (bFixedLo >>> 8) | (bFixedHi << 24);
    const t27Hi: number = bFixedHi >>> 8;
    const t392 = fillKing(wSeedLo, wSeedHi, ~(wFixedLo | ((t27Lo << 1) & -0x01010102) | ((t27Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | (bpLo & bGuardLo)), ~(wFixedHi | ((t27Hi << 1) & -0x01010102) | ((t27Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | (bpHi & bGuardHi))), t393 = high;
    wKingLo = t392;
    wKingHi = t393;
    const t28Lo: number = wFixedLo << 8;
    const t28Hi: number = (wFixedHi << 8) | (wFixedLo >>> 24);
    const t394 = fillKing(bSeedLo, bSeedHi, ~(bFixedLo | ((t28Lo << 1) & -0x01010102) | ((t28Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | (wpLo & wGuardLo)), ~(bFixedHi | ((t28Hi << 1) & -0x01010102) | ((t28Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | (wpHi & wGuardHi))), t395 = high;
    bKingLo = t394;
    bKingHi = t395;
  }
  const wConeLo = fillNorth(wpLo, wpHi, ~bWallLo, ~bWallHi), wConeHi = high;
  const bConeLo = fillSouth(bpLo, bpHi, ~wWallLo, ~wWallHi), bConeHi = high;
  let wBishLo: number = c.wbLo;
  let wBishHi: number = c.wbHi;
  let bBishLo: number = c.bbLo;
  let bBishHi: number = c.bbHi;
  const t400: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t400 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t400 >>> 24)) & bConeHi)) !== 0) {
    return false;
  }
  if ((wBishLo | bBishLo | wBishHi | bBishHi) !== 0) {
    const t401 = fillBishops(wBishLo, wBishHi, ~(wFixedLo | bFixedLo), ~(wFixedHi | bFixedHi)), t402 = high;
    wBishLo = t401;
    wBishHi = t402;
    const t403 = fillBishops(bBishLo, bBishHi, ~(wFixedLo | bFixedLo), ~(wFixedHi | bFixedHi)), t404 = high;
    bBishLo = t403;
    bBishHi = t404;
    const t29Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);   // a bishop meets a pawn's path
    const t29Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t30Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t30Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t29Lo << 1) & -0x01010102) | ((t29Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t30Lo << 1) & -0x01010102) | ((t30Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t29Hi << 1) & -0x01010102) | ((t29Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t30Hi << 1) & -0x01010102) | ((t30Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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
  let t407: number, t408: number, t411: number, t412: number;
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
    const t405 = zone(wkLo, wkHi), t406 = high;
    t407 = t405;
    t408 = t406;
  } else {
    t407 = 0;
    t408 = 0;
  }
  const nearWhiteLo = t407;
  const nearWhiteHi = t408;
  if (blackFrozen) {
    const t409 = zone(bkLo, bkHi), t410 = high;
    t411 = t409;
    t412 = t410;
  } else {
    t411 = 0;
    t412 = 0;
  }
  const nearBlackLo = t411;
  const nearBlackHi = t412;
  const t413 = fillNorth(wpLo, wpHi, ~((bpLo & ~g.wTakeLo) | wallLo), ~((bpHi & ~g.wTakeHi) | wallHi)), t414 = high;
  const t31Lo: number = t413;
  const t31Hi: number = t414;
  const t415 = fillSouth(bpLo, bpHi, ~((wpLo & ~g.bTakeLo) | wallLo), ~((wpHi & ~g.bTakeHi) | wallHi)), t416 = high;
  const t32Lo: number = t415;
  const t32Hi: number = t416;
  const t417: number = ((t31Lo << 1) & -0x01010102) | ((t31Lo >>> 1) & 0x7f7f7f7f);
  if (((t32Lo & 0x000000ff) | ((t417 << 8) & t32Lo) | (t31Hi & -0x01000000) | ((((((t31Hi << 1) & -0x01010102) | ((t31Hi >>> 1) & 0x7f7f7f7f)) << 8) | (t417 >>> 24)) & t32Hi)) !== 0) {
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
    const t418: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t418 << 24));
    const wfHi = wFixedHi & wWallHi & (t418 >>> 8);
    const t419: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t419 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t419 >>> 24));
    if (wWallLo === wWallBeforeLo && wWallHi === wWallBeforeHi && bWallLo === bWallBeforeLo && bWallHi === bWallBeforeHi && wfLo === wFixedLo && wfHi === wFixedHi && bfLo === bFixedLo && bfHi === bFixedHi) {
      break;
    }
    const t33Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t33Hi: number = bfHi >>> 8;
    const wLo = fillKing(wKingLo, wKingHi, ~(wfLo | ((t33Lo << 1) & -0x01010102) | ((t33Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo), ~(wfHi | ((t33Hi << 1) & -0x01010102) | ((t33Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi)), wHi = high;
    const t34Lo: number = wfLo << 8;
    const t34Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bLo = fillKing(bKingLo, bKingHi, ~(bfLo | ((t34Lo << 1) & -0x01010102) | ((t34Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo), ~(bfHi | ((t34Hi << 1) & -0x01010102) | ((t34Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi)), bHi = high;
    if ((whiteFrozen && (wLo !== wkLo || wHi !== wkHi)) || (blackFrozen && (bLo !== bkLo || bHi !== bkHi))) {
      return false;
    }
    const t35Lo: number = bTakeLo | bLo;
    const t35Hi: number = bTakeHi | bHi;
    const t424 = fillSouth(t35Lo & ~bWallLo, t35Hi & ~bWallHi, ~bWallLo, ~bWallHi), t425 = high;
    const btLo = t35Lo | (t424 >>> 8) | (t425 << 24);
    const btHi = t35Hi | (t425 >>> 8);
    const t36Lo: number = wTakeLo | wLo;
    const t36Hi: number = wTakeHi | wHi;
    const t426 = fillNorth(t36Lo & ~wWallLo, t36Hi & ~wWallHi, ~wWallLo, ~wWallHi), t427 = high;
    const wtLo = t36Lo | (t426 << 8);
    const wtHi = t36Hi | (t427 << 8) | (t426 >>> 24);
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
  const t432: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t432 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t432 >>> 24)) & bConeHi)) !== 0) {
    return false;
  }
  if ((wBishLo | bBishLo | wBishHi | bBishHi) !== 0) {
    const t433 = fillBishops(wBishLo, wBishHi, ~(wFixedLo | bFixedLo), ~(wFixedHi | bFixedHi)), t434 = high;
    wBishLo = t433;
    wBishHi = t434;
    const t435 = fillBishops(bBishLo, bBishHi, ~(wFixedLo | bFixedLo), ~(wFixedHi | bFixedHi)), t436 = high;
    bBishLo = t435;
    bBishHi = t436;
    const t37Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
    const t37Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
    const t38Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
    const t38Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
    if ((((((t37Lo << 1) & -0x01010102) | ((t37Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t38Lo << 1) & -0x01010102) | ((t38Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t37Hi << 1) & -0x01010102) | ((t37Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t38Hi << 1) & -0x01010102) | ((t38Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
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
  let t443: number, t444: number;
  for (let i = 0; i < k; i++) {
    const t437: number = i << 1;
    const t438: number = lsb(gapsLo, gapsHi);
    FAMILIES_PROVE_GAP[t437] = (1 << t438) & ((t438 >> 5) - 1);
    FAMILIES_PROVE_GAP[t437 | 1] = (1 << t438) & -(t438 >> 5);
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
        const t439: number = i << 1;
        const t440: number = FAMILIES_PROVE_GAP[t439 | 1];
        t443 = (FAMILIES_PROVE_GAP[t439] >>> 8) | (t440 << 24);
        t444 = t440 >>> 8;
      } else {
        const t441: number = i << 1;
        const t442: number = FAMILIES_PROVE_GAP[t441];
        t443 = t442 << 8;
        t444 = (FAMILIES_PROVE_GAP[t441 | 1] << 8) | (t442 >>> 24);
      }
      const pawnLo = t443;
      const pawnHi = t444;
      rest = Math.trunc(rest / 3);
      if (state === 0) {
        const t445: number = i << 1;
        FAMILIES_PROVE_G.wallLo |= FAMILIES_PROVE_GAP[t445];
        FAMILIES_PROVE_G.wallHi |= FAMILIES_PROVE_GAP[t445 | 1];
        const t446: number = i << 1;
        const t447: number = FAMILIES_PROVE_GAP[t446 | 1];
        const t448: number = i << 1;
        const t449: number = FAMILIES_PROVE_GAP[t448];
        heldLo |= (FAMILIES_PROVE_GAP[t446] >>> 8) | (t447 << 24) | (t449 << 8);
        heldHi |= (t447 >>> 8) | (FAMILIES_PROVE_GAP[t448 | 1] << 8) | (t449 >>> 24);
        continue;
      }
      if (state === 1) {
        const t450: number = i << 1;
        FAMILIES_PROVE_G.wpLo = (FAMILIES_PROVE_G.wpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t450];
        FAMILIES_PROVE_G.wpHi = (FAMILIES_PROVE_G.wpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t450 | 1];
      } else {
        const t451: number = i << 1;
        FAMILIES_PROVE_G.bpLo = (FAMILIES_PROVE_G.bpLo & ~pawnLo) | FAMILIES_PROVE_GAP[t451];
        FAMILIES_PROVE_G.bpHi = (FAMILIES_PROVE_G.bpHi & ~pawnHi) | FAMILIES_PROVE_GAP[t451 | 1];
      }
      const from = 6 * (f - state * POWER_OF_3[i]);
      const t452: number = from << 1;
      const t453: number = i << 1;
      FAMILIES_PROVE_G.wKingLo |= FAMILIES_PROVE_SETS[t452] & ~FAMILIES_PROVE_GAP[t453];
      FAMILIES_PROVE_G.wKingHi |= FAMILIES_PROVE_SETS[t452 | 1] & ~FAMILIES_PROVE_GAP[t453 | 1];
      const t454: number = (from + 1) << 1;
      const t455: number = i << 1;
      FAMILIES_PROVE_G.bKingLo |= FAMILIES_PROVE_SETS[t454] & ~FAMILIES_PROVE_GAP[t455];
      FAMILIES_PROVE_G.bKingHi |= FAMILIES_PROVE_SETS[t454 | 1] & ~FAMILIES_PROVE_GAP[t455 | 1];
      const t456: number = (from + 2) << 1;
      FAMILIES_PROVE_G.wTakeLo |= FAMILIES_PROVE_SETS[t456];
      FAMILIES_PROVE_G.wTakeHi |= FAMILIES_PROVE_SETS[t456 | 1];
      const t457: number = (from + 3) << 1;
      FAMILIES_PROVE_G.bTakeLo |= FAMILIES_PROVE_SETS[t457];
      FAMILIES_PROVE_G.bTakeHi |= FAMILIES_PROVE_SETS[t457 | 1];
      const t458: number = (from + 4) << 1;
      const t459: number = i << 1;
      FAMILIES_PROVE_G.wBishLo |= FAMILIES_PROVE_SETS[t458] & ~FAMILIES_PROVE_GAP[t459];
      FAMILIES_PROVE_G.wBishHi |= FAMILIES_PROVE_SETS[t458 | 1] & ~FAMILIES_PROVE_GAP[t459 | 1];
      const t460: number = (from + 5) << 1;
      const t461: number = i << 1;
      FAMILIES_PROVE_G.bBishLo |= FAMILIES_PROVE_SETS[t460] & ~FAMILIES_PROVE_GAP[t461];
      FAMILIES_PROVE_G.bBishHi |= FAMILIES_PROVE_SETS[t460 | 1] & ~FAMILIES_PROVE_GAP[t461 | 1];
    }
    ask = familyProves(c, FAMILIES_PROVE_G, frozenLo, frozenHi, heldLo, heldHi, ask);
    const t462: number = (6 * f) << 1;
    FAMILIES_PROVE_SETS[t462] = FAMILIES_PROVE_G.wKingLo;
    FAMILIES_PROVE_SETS[t462 | 1] = FAMILIES_PROVE_G.wKingHi;
    const t463: number = (6 * f + 1) << 1;
    FAMILIES_PROVE_SETS[t463] = FAMILIES_PROVE_G.bKingLo;
    FAMILIES_PROVE_SETS[t463 | 1] = FAMILIES_PROVE_G.bKingHi;
    const t464: number = (6 * f + 2) << 1;
    FAMILIES_PROVE_SETS[t464] = FAMILIES_PROVE_G.wTakeLo;
    FAMILIES_PROVE_SETS[t464 | 1] = FAMILIES_PROVE_G.wTakeHi;
    const t465: number = (6 * f + 3) << 1;
    FAMILIES_PROVE_SETS[t465] = FAMILIES_PROVE_G.bTakeLo;
    FAMILIES_PROVE_SETS[t465 | 1] = FAMILIES_PROVE_G.bTakeHi;
    const t466: number = (6 * f + 4) << 1;
    FAMILIES_PROVE_SETS[t466] = FAMILIES_PROVE_G.wBishLo;
    FAMILIES_PROVE_SETS[t466 | 1] = FAMILIES_PROVE_G.wBishHi;
    const t467: number = (6 * f + 5) << 1;
    FAMILIES_PROVE_SETS[t467] = FAMILIES_PROVE_G.bBishLo;
    FAMILIES_PROVE_SETS[t467 | 1] = FAMILIES_PROVE_G.bBishHi;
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
  const t39Lo: number = (queensLo << 8) | (queensLo >>> 8) | (queensHi << 24);
  const t39Hi: number = (queensHi << 8) | (queensLo >>> 24) | (queensHi >>> 8);
  let stepsLo: number = ((straightLo << 1) & -0x01010102) | ((straightLo >>> 1) & 0x7f7f7f7f) | (straightLo << 8) | (straightLo >>> 8) | (straightHi << 24) | ((t39Lo << 1) & -0x01010102) | ((t39Lo >>> 1) & 0x7f7f7f7f);
  let stepsHi: number = ((straightHi << 1) & -0x01010102) | ((straightHi >>> 1) & 0x7f7f7f7f) | (straightHi << 8) | (straightLo >>> 24) | (straightHi >>> 8) | ((t39Hi << 1) & -0x01010102) | ((t39Hi >>> 1) & 0x7f7f7f7f);
  if (((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0) {
    high = 0;
    return 0;
  }
  while ((knightsLo | knightsHi) !== 0) {
    const t468: number = lsb(knightsLo, knightsHi) << 1;
    stepsLo |= knightFrom[t468];
    stepsHi |= knightFrom[t468 | 1];
    if (knightsLo !== 0) knightsLo &= knightsLo - 1; else knightsHi &= knightsHi - 1;
  }
  const t469: boolean = ((stepsLo & ~ownLo) | (stepsHi & ~ownHi)) !== 0;
  high = t469 ? 0 : stepsHi;
  return t469 ? 0 : stepsLo;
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
      const t470: number = lsb(mLo, mHi);
      const oneLo = (1 << t470) & ((t470 >> 5) - 1);
      const oneHi = (1 << t470) & -(t470 >> 5);
      if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
      const t40Lo: number = (oneLo << 8) | (oneLo >>> 8) | (oneHi << 24);
      const t40Hi: number = (oneHi << 8) | (oneLo >>> 24) | (oneHi >>> 8);
      if ((((((t40Lo << 1) & -0x01010102) | ((t40Lo >>> 1) & 0x7f7f7f7f)) & ~(heldLo | lastLo)) | ((((t40Hi << 1) & -0x01010102) | ((t40Hi >>> 1) & 0x7f7f7f7f)) & ~(heldHi | lastHi))) !== 0) {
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
  let t473: number, t474: number, t477: number, t478: number;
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
    const t471 = zone(wkLo, wkHi), t472 = high;
    t473 = t471;
    t474 = t472;
  } else {
    t473 = 0;
    t474 = 0;
  }
  const nearWhiteLo = t473;
  const nearWhiteHi = t474;
  if (blackFrozen) {
    const t475 = zone(bkLo, bkHi), t476 = high;
    t477 = t475;
    t478 = t476;
  } else {
    t477 = 0;
    t478 = 0;
  }
  const nearBlackLo = t477;
  const nearBlackHi = t478;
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
    const t479: number = bWallHi | wFixedHi;
    const wfLo = wFixedLo & wWallLo & (((bWallLo | wFixedLo) >>> 8) | (t479 << 24));
    const wfHi = wFixedHi & wWallHi & (t479 >>> 8);
    const t480: number = wWallLo | bFixedLo;
    const bfLo = bFixedLo & bWallLo & (t480 << 8);
    const bfHi = bFixedHi & bWallHi & (((wWallHi | bFixedHi) << 8) | (t480 >>> 24));
    const wcLo = fillNorth(wConeLo, wConeHi, ~bWallLo, ~bWallHi), wcHi = high;
    const bcLo = fillSouth(bConeLo, bConeHi, ~wWallLo, ~wWallHi), bcHi = high;
    const wStillLo = stillBishops(c.wbLo, c.wbHi, wfLo | wBoxedLo, wfHi | wBoxedHi, bKingLo | bBishLo, bKingHi | bBishHi), wStillHi = high;
    const bStillLo = stillBishops(c.bbLo, c.bbHi, bfLo | bBoxedLo, bfHi | bBoxedHi, wKingLo | wBishLo, wKingHi | wBishHi), bStillHi = high;
    const t41Lo: number = (bfLo >>> 8) | (bfHi << 24);
    const t41Hi: number = bfHi >>> 8;
    const wLo = fillKing(wKingLo, wKingHi, ~(wfLo | ((t41Lo << 1) & -0x01010102) | ((t41Lo >>> 1) & 0x7f7f7f7f) | nearBlackLo | wBoxedLo | wStillLo), ~(wfHi | ((t41Hi << 1) & -0x01010102) | ((t41Hi >>> 1) & 0x7f7f7f7f) | nearBlackHi | wBoxedHi | wStillHi)), wHi = high;
    const t42Lo: number = wfLo << 8;
    const t42Hi: number = (wfHi << 8) | (wfLo >>> 24);
    const bLo = fillKing(bKingLo, bKingHi, ~(bfLo | ((t42Lo << 1) & -0x01010102) | ((t42Lo >>> 1) & 0x7f7f7f7f) | nearWhiteLo | bBoxedLo | bStillLo), ~(bfHi | ((t42Hi << 1) & -0x01010102) | ((t42Hi >>> 1) & 0x7f7f7f7f) | nearWhiteHi | bBoxedHi | bStillHi)), bHi = high;
    const wbLo = fillBishops(wBishLo, wBishHi, ~(wfLo | bfLo), ~(wfHi | bfHi)), wbHi = high;
    const bbLo = fillBishops(bBishLo, bBishHi, ~(wfLo | bfLo), ~(wfHi | bfHi)), bbHi = high;
    const t43Lo: number = bTakeLo | bLo;
    const t43Hi: number = bTakeHi | bHi;
    const t497 = fillSouth(t43Lo & ~bWallLo, t43Hi & ~bWallHi, ~bWallLo, ~bWallHi), t498 = high;
    const btLo = t43Lo | (t497 >>> 8) | (t498 << 24);
    const btHi = t43Hi | (t498 >>> 8);
    const t44Lo: number = wTakeLo | wLo;
    const t44Hi: number = wTakeHi | wHi;
    const t499 = fillNorth(t44Lo & ~wWallLo, t44Hi & ~wWallHi, ~wWallLo, ~wWallHi), t500 = high;
    const wtLo = t44Lo | (t499 << 8);
    const wtHi = t44Hi | (t500 << 8) | (t499 >>> 24);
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
  const t501: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);
  if (((bConeLo & 0x000000ff) | ((t501 << 8) & bConeLo) | (wConeHi & -0x01000000) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t501 >>> 24)) & bConeHi)) !== 0) {
    return false;
  }
  const t502: number = ((wConeLo << 1) & -0x01010102) | ((wConeLo >>> 1) & 0x7f7f7f7f);   // a pawn can take one
  const t503: number = ((bConeHi << 1) & -0x01010102) | ((bConeHi >>> 1) & 0x7f7f7f7f);
  if ((((t502 << 8) & bxLo) | ((((((bConeLo << 1) & -0x01010102) | ((bConeLo >>> 1) & 0x7f7f7f7f)) >>> 8) | (t503 << 24)) & wxLo) | ((((((wConeHi << 1) & -0x01010102) | ((wConeHi >>> 1) & 0x7f7f7f7f)) << 8) | (t502 >>> 24)) & bxHi) | ((t503 >>> 8) & wxHi)) !== 0) {
    return false;
  }
  if ((whiteFrozen && (wKingLo !== wkLo || wKingHi !== wkHi)) || (blackFrozen && (bKingLo !== bkLo || bKingHi !== bkHi))) {
    return false;
  }
  const t45Lo: number = (wBishLo << 8) | (wBishLo >>> 8) | (wBishHi << 24);
  const t45Hi: number = (wBishHi << 8) | (wBishLo >>> 24) | (wBishHi >>> 8);
  const t46Lo: number = (bBishLo << 8) | (bBishLo >>> 8) | (bBishHi << 24);
  const t46Hi: number = (bBishHi << 8) | (bBishLo >>> 24) | (bBishHi >>> 8);
  if ((((((t45Lo << 1) & -0x01010102) | ((t45Lo >>> 1) & 0x7f7f7f7f)) & bConeLo) | ((((t46Lo << 1) & -0x01010102) | ((t46Lo >>> 1) & 0x7f7f7f7f)) & wConeLo) | ((((t45Hi << 1) & -0x01010102) | ((t45Hi >>> 1) & 0x7f7f7f7f)) & bConeHi) | ((((t46Hi << 1) & -0x01010102) | ((t46Hi >>> 1) & 0x7f7f7f7f)) & wConeHi)) !== 0) {
    return false;
  }
  // does every step square stay held?
  const t504 = stillBishops(c.wbLo, c.wbHi, wFixedLo | wLastLo, wFixedHi | wLastHi, bKingLo | bBishLo, bKingHi | bBishHi), t505 = high;
  const t506: boolean = whiteFrozen && x.wkHolds;
  const wHeldLo = wFixedLo | wLastLo | t504 | (t506 ? wkLo : 0);
  const wHeldHi = wFixedHi | wLastHi | t505 | (t506 ? wkHi : 0);
  const t507 = stillBishops(c.bbLo, c.bbHi, bFixedLo | bLastLo, bFixedHi | bLastHi, wKingLo | wBishLo, wKingHi | wBishHi), t508 = high;
  const t509: boolean = blackFrozen && x.bkHolds;
  const bHeldLo = bFixedLo | bLastLo | t507 | (t509 ? bkLo : 0);
  const bHeldHi = bFixedHi | bLastHi | t508 | (t509 ? bkHi : 0);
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
  let t510: number, t511: number, t517: number, t518: number, t519: number, t520: number, t521: number;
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
  BOXED_TEST_X.wkHolds = (castling & 3) === 0 && (t510 = wkLo & 4, ((b[26] & (((wkLo & 0x00000040) >>> 1) | (t510 << 1))) | (b[27] & (t510 >>> 31))) === 0);
  BOXED_TEST_X.bkHolds = (castling & 12) === 0 && (t511 = bkHi & 0x40000000, ((b[10] & (t511 << 31)) | (b[11] & ((t511 >>> 1) | ((bkHi & 0x04000000) << 1)))) === 0);
  const t512 = boxedSteps(b[24], b[25], b[26], b[27], b[22], b[23], b[16] & ~(BOXED_TEST_X.wkHolds ? noneLo : wkLo), b[17] & ~(BOXED_TEST_X.wkHolds ? noneHi : wkHi)), t513 = high;
  BOXED_TEST_X.wStepsLo = t512;
  BOXED_TEST_X.wStepsHi = t513;
  if ((BOXED_TEST_X.wxLo | BOXED_TEST_X.wxHi) !== 0 && (BOXED_TEST_X.wStepsLo | BOXED_TEST_X.wStepsHi) === 0) {
    return 0;
  }
  const t514 = boxedSteps(b[8], b[9], b[10], b[11], b[6], b[7], b[0] & ~(BOXED_TEST_X.bkHolds ? noneLo : bkLo), b[1] & ~(BOXED_TEST_X.bkHolds ? noneHi : bkHi)), t515 = high;
  BOXED_TEST_X.bStepsLo = t514;
  BOXED_TEST_X.bStepsHi = t515;
  if ((BOXED_TEST_X.bxLo | BOXED_TEST_X.bxHi) !== 0 && (BOXED_TEST_X.bStepsLo | BOXED_TEST_X.bStepsHi) === 0) {
    return 0;
  }
  takeCensus(b, side, BOXED_TEST_C);
  const t47Lo: number = (BOXED_TEST_C.wpLo << 8) | (BOXED_TEST_C.bpLo >>> 8) | (BOXED_TEST_C.bpHi << 24);
  const t47Hi: number = (BOXED_TEST_C.wpHi << 8) | (BOXED_TEST_C.wpLo >>> 24) | (BOXED_TEST_C.bpHi >>> 8);
  const heldLo = BOXED_TEST_C.wpLo | BOXED_TEST_C.bpLo | ((t47Lo << 1) & -0x01010102) | ((t47Lo >>> 1) & 0x7f7f7f7f);
  const heldHi = BOXED_TEST_C.wpHi | BOXED_TEST_C.bpHi | ((t47Hi << 1) & -0x01010102) | ((t47Hi >>> 1) & 0x7f7f7f7f);
  let open: number = ask;
  for (let i = 0; i < 3; i++) {
    if (open === 0) {
      break;
    }
    if (i === 0) {
      t517 = 0;
      t518 = 0;
    } else {
      const t516: boolean = i === 1;
      t517 = t516 ? wkLo : bkLo;
      t518 = t516 ? wkHi : bkHi;
    }
    const frozenLo = t517;
    const frozenHi = t518;
    if (i === 1) {
      t519 = BOXED_TEST_X.wxLo | BOXED_TEST_C.wbLo;
      t520 = BOXED_TEST_X.wxHi | BOXED_TEST_C.wbHi;
    } else {
      t519 = BOXED_TEST_X.bxLo | BOXED_TEST_C.bbLo;
      t520 = BOXED_TEST_X.bxHi | BOXED_TEST_C.bbHi;
    }
    const ownLo = t519;
    const ownHi = t520;
    if ((frozenLo | frozenHi) !== 0 && (t521 = lsb(frozenLo, frozenHi) << 1, ((kingFrom[t521] & ~(heldLo | ownLo)) | (kingFrom[t521 | 1] & ~(heldHi | ownHi))) !== 0)) {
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
  let t526: number, t527: number, t528: number, t529: number, t530: number, t531: number, t532: number;
  let t533: number, t536: number, t537: number, t541: number, t542: number, t547: number, t548: number;
  let t549: number, t550: number;
  const mater = flagged ^ WHITE;
  const white = flagged === WHITE;
  const t522: number = (flagged | PAWN) << 1;
  const pawnsLo = b[t522];
  const pawnsHi = b[t522 | 1];
  const t523: number = (flagged | KING) << 1;
  const kingLo = b[t523];
  const kingHi = b[t523 | 1];
  const t524: number = (mater | PAWN) << 1;
  const enemyPawnsLo = b[t524];
  const enemyPawnsHi = b[t524 | 1];
  const t525: number = (mater | KING) << 1;
  const enemyKingLo = b[t525];
  const enemyKingHi = b[t525 | 1];
  const occLo = pawnsLo | kingLo | enemyPawnsLo | enemyKingLo;
  const occHi = pawnsHi | kingHi | enemyPawnsHi | enemyKingHi;
  if (white) {
    t526 = pawnsLo << 8;
    t527 = (pawnsHi << 8) | (pawnsLo >>> 24);
  } else {
    t526 = (pawnsLo >>> 8) | (pawnsHi << 24);
    t527 = pawnsHi >>> 8;
  }
  const upLo = t526;
  const upHi = t527;
  if (!white) {
    t528 = enemyPawnsLo << 8;
    t529 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
  } else {
    t528 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    t529 = enemyPawnsHi >>> 8;
  }
  const enemyUpLo = t528;
  const enemyUpHi = t529;
  if (((enemyUpLo & ~occLo) | (enemyUpHi & ~occHi)) !== 0 && ((upLo & ~occLo) | (upHi & ~occHi)) !== 0) {
    return false;
  }
  if (white) {
    const t48Lo: number = pawnsLo << 8;
    const t48Hi: number = (pawnsHi << 8) | (pawnsLo >>> 24);
    t530 = ((t48Lo << 1) & -0x01010102) | ((t48Lo >>> 1) & 0x7f7f7f7f);
    t531 = ((t48Hi << 1) & -0x01010102) | ((t48Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t49Lo: number = (pawnsLo >>> 8) | (pawnsHi << 24);
    const t49Hi: number = pawnsHi >>> 8;
    t530 = ((t49Lo << 1) & -0x01010102) | ((t49Lo >>> 1) & 0x7f7f7f7f);
    t531 = ((t49Hi << 1) & -0x01010102) | ((t49Hi >>> 1) & 0x7f7f7f7f);
  }
  const hitsLo = t530;
  const hitsHi = t531;
  if (!white) {
    const t50Lo: number = enemyPawnsLo << 8;
    const t50Hi: number = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    t532 = ((t50Lo << 1) & -0x01010102) | ((t50Lo >>> 1) & 0x7f7f7f7f);
    t533 = ((t50Hi << 1) & -0x01010102) | ((t50Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t51Lo: number = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    const t51Hi: number = enemyPawnsHi >>> 8;
    t532 = ((t51Lo << 1) & -0x01010102) | ((t51Lo >>> 1) & 0x7f7f7f7f);
    t533 = ((t51Hi << 1) & -0x01010102) | ((t51Hi >>> 1) & 0x7f7f7f7f);
  }
  const enemyHitsLo = t532;
  const enemyHitsHi = t533;
  if (((hitsLo & (enemyPawnsLo | enemyKingLo)) | (hitsHi & (enemyPawnsHi | enemyKingHi))) !== 0) {
    return false;   // a capture is left
  }
  const oneLo = upLo & ~occLo;
  const oneHi = upHi & ~occHi;
  if (white) {
    const t534: number = oneLo & 0x00ff0000;
    t536 = t534 << 8;
    t537 = t534 >>> 24;
  } else {
    const t535: number = oneHi & 0x0000ff00;
    t536 = t535 << 24;
    t537 = t535 >>> 8;
  }
  const twoLo = t536 & ~occLo;
  const twoHi = t537 & ~occHi;
  const pushesLo = oneLo | twoLo;
  const pushesHi = oneHi | twoHi;
  const t538: number = lsb(enemyKingLo, enemyKingHi) << 1;
  const nearLo = kingFrom[t538];
  const nearHi = kingFrom[t538 | 1];
  const t539: number = lsb(kingLo, kingHi) << 1;
  const stepsLo = kingFrom[t539] & ~pawnsLo & ~enemyHitsLo & ~nearLo;
  const stepsHi = kingFrom[t539 | 1] & ~pawnsHi & ~enemyHitsHi & ~nearHi;
  const check = ((kingLo & enemyHitsLo) | (kingHi & enemyHitsHi)) !== 0;
  if (check && (stepsLo | stepsHi) === 0) {
    return false;   // mated now
  }
  const stays = (pushesLo | pushesHi) !== 0 && !check;   // a pawn moves instead: the king stays
  if ((stepsLo | stepsHi) === 0 && !stays) {
    return true;   // stalemate now
  }
  if (stays) {   // next to the king wherever it goes
    const t540: number = lsb(kingLo, kingHi) << 1;
    t541 = kingFrom[t540];
    t542 = kingFrom[t540 | 1];
  } else {
    t541 = -1;
    t542 = -1;
  }
  let coveredLo: number = t541;
  let coveredHi: number = t542;
  let mLo: number = stepsLo;
  let mHi: number = stepsHi;
  while ((mLo | mHi) !== 0) {
    const t543: number = lsb(mLo, mHi) << 1;
    coveredLo &= kingFrom[t543];
    coveredHi &= kingFrom[t543 | 1];
    if (mLo !== 0) mLo &= mLo - 1; else mHi &= mHi - 1;
  }
  const t544: boolean = (stepsLo | stepsHi) === 0;   // a pawn may be freed
  if (((enemyUpLo & ~(pawnsLo | enemyPawnsLo | enemyKingLo | (t544 ? kingLo : 0))) | (enemyUpHi & ~(pawnsHi | enemyPawnsHi | enemyKingHi | (t544 ? kingHi : 0)))) !== 0) {
    return false;
  }
  if (((enemyHitsLo & pawnsLo) | (enemyHitsHi & pawnsHi)) !== 0) {
    return false;   // or take one
  }
  if (!white) {   // these pawns keep their attacks
    const t545: number = upLo & occLo;
    t547 = t545 << 8;
    t548 = ((upHi & occHi) << 8) | (t545 >>> 24);
  } else {
    const t546: number = upHi & occHi;
    t547 = ((upLo & occLo) >>> 8) | (t546 << 24);
    t548 = t546 >>> 8;
  }
  const blockedLo = pawnsLo & t547;
  const blockedHi = pawnsHi & t548;
  if (white) {
    const t52Lo: number = blockedLo << 8;
    const t52Hi: number = (blockedHi << 8) | (blockedLo >>> 24);
    t549 = ((t52Lo << 1) & -0x01010102) | ((t52Lo >>> 1) & 0x7f7f7f7f);
    t550 = ((t52Hi << 1) & -0x01010102) | ((t52Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t53Lo: number = (blockedLo >>> 8) | (blockedHi << 24);
    const t53Hi: number = blockedHi >>> 8;
    t549 = ((t53Lo << 1) & -0x01010102) | ((t53Lo >>> 1) & 0x7f7f7f7f);
    t550 = ((t53Hi << 1) & -0x01010102) | ((t53Hi >>> 1) & 0x7f7f7f7f);
  }
  if (((nearLo & ~(enemyPawnsLo | t549 | coveredLo)) | (nearHi & ~(enemyPawnsHi | t550 | coveredHi))) !== 0) {
    return false;
  }
  if (((pushesLo & (enemyHitsLo | nearLo)) | (pushesHi & (enemyHitsHi | nearHi))) !== 0) {
    return false;   // a push opens a capture
  }
  // no en passant
  return ((twoLo & (((enemyPawnsLo << 1) & -0x01010102) | ((enemyPawnsLo >>> 1) & 0x7f7f7f7f))) | (twoHi & (((enemyPawnsHi << 1) & -0x01010102) | ((enemyPawnsHi >>> 1) & 0x7f7f7f7f)))) === 0;
}

// The forced step: kings and pawns only, the side to move in a pawn's check, and one legal move, its king's step.
// Every line goes through it, so the lock of the position after it, written to `after`, proves this one.
function forcedStep(b: Int32Array, side: number, after: Int32Array): boolean {
  let t554: number, t555: number, t557: number, t558: number, t561: number, t562: number, t58Lo: number;
  let t58Hi: number, t59Lo: number, t59Hi: number;
  const them = side ^ WHITE;
  const white = side === WHITE;
  const t551: number = (side | KING) << 1;
  const kingLo = b[t551];
  const kingHi = b[t551 | 1];
  const t552: number = (side | PAWN) << 1;
  const ownLo = b[t552];
  const ownHi = b[t552 | 1];
  const t553: number = (them | PAWN) << 1;
  const enemiesLo = b[t553];
  const enemiesHi = b[t553 | 1];
  if (white) {
    const t54Lo: number = kingLo << 8;
    const t54Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t554 = ((t54Lo << 1) & -0x01010102) | ((t54Lo >>> 1) & 0x7f7f7f7f);
    t555 = ((t54Hi << 1) & -0x01010102) | ((t54Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t55Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t55Hi: number = kingHi >>> 8;
    t554 = ((t55Lo << 1) & -0x01010102) | ((t55Lo >>> 1) & 0x7f7f7f7f);
    t555 = ((t55Hi << 1) & -0x01010102) | ((t55Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t554 & enemiesLo;
  const checkingHi = t555 & enemiesHi;
  if ((checkingLo | checkingHi) === 0) {
    return false;
  }
  const t556: number = lsb(kingLo, kingHi) << 1;
  if (!white) {
    const t56Lo: number = enemiesLo << 8;
    const t56Hi: number = (enemiesHi << 8) | (enemiesLo >>> 24);
    t557 = ((t56Lo << 1) & -0x01010102) | ((t56Lo >>> 1) & 0x7f7f7f7f);
    t558 = ((t56Hi << 1) & -0x01010102) | ((t56Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t57Lo: number = (enemiesLo >>> 8) | (enemiesHi << 24);
    const t57Hi: number = enemiesHi >>> 8;
    t557 = ((t57Lo << 1) & -0x01010102) | ((t57Lo >>> 1) & 0x7f7f7f7f);
    t558 = ((t57Hi << 1) & -0x01010102) | ((t57Hi >>> 1) & 0x7f7f7f7f);
  }
  const t559: number = (them | KING) << 1;
  const t560: number = lsb(b[t559], b[t559 | 1]) << 1;
  const stepLo = kingFrom[t556] & ~ownLo & ~t557 & ~kingFrom[t560];
  const stepHi = kingFrom[t556 | 1] & ~ownHi & ~t558 & ~kingFrom[t560 | 1];
  if ((stepLo | stepHi) === 0 || ((stepLo & (stepLo - 1)) | (stepLo !== 0 ? stepHi : stepHi & (stepHi - 1))) !== 0 || ((!white ? (t58Lo = checkingLo << 8, t58Hi = (checkingHi << 8) | (checkingLo >>> 24), t561 = ((t58Lo << 1) & -0x01010102) | ((t58Lo >>> 1) & 0x7f7f7f7f), t562 = ((t58Hi << 1) & -0x01010102) | ((t58Hi >>> 1) & 0x7f7f7f7f)) : (t59Lo = (checkingLo >>> 8) | (checkingHi << 24), t59Hi = checkingHi >>> 8, t561 = ((t59Lo << 1) & -0x01010102) | ((t59Lo >>> 1) & 0x7f7f7f7f), t562 = ((t59Hi << 1) & -0x01010102) | ((t59Hi >>> 1) & 0x7f7f7f7f))), ((t561 & ownLo) | (t562 & ownHi)) !== 0)) {
    return false;
  }
  for (let i = 0; i < 16; i++) {
    const t563: number = i << 1;
    const t564: number = i << 1;
    after[t563] = b[t564];
    after[t563 | 1] = b[t564 | 1];
  }
  const t565: number = (side | KING) << 1;
  after[t565] = stepLo;
  after[t565 | 1] = stepHi;
  const t566: number = side << 1;
  const t567: number = side << 1;
  after[t566] = (b[t567] & ~kingLo) | stepLo;
  after[t566 | 1] = (b[t567 | 1] & ~kingHi) | stepHi;
  const t568: number = (them | PAWN) << 1;
  after[t568] = enemiesLo & ~stepLo;
  after[t568 | 1] = enemiesHi & ~stepHi;
  const t569: number = them << 1;
  const t570: number = them << 1;
  after[t569] = b[t570] & ~stepLo;
  after[t569 | 1] = b[t570 | 1] & ~stepHi;
  return true;
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
function lockBoard(b: Int32Array, side: number, castling: number, ask: number): number {
  let t572: number, t573: number, t574: number;
  const bishopsLo = b[28] | b[12];
  const bishopsHi = b[29] | b[13];
  const simpleLo = b[18] | b[2] | b[20] | b[4] | bishopsLo;
  const simpleHi = b[19] | b[3] | b[21] | b[5] | bishopsHi;
  if ((b[16] | b[0]) !== simpleLo || (b[17] | b[1]) !== simpleHi) {
    return rookOrQueenFree(b) ? 0 : boxedTest(b, side, castling, ask);
  }
  if ((bishopsLo | bishopsHi) === 0) {
    const after = new Int32Array(32);
    if (forcedStep(b, side, after)) {
      return lockBoard(after, side ^ WHITE, 0, ask);
    }
  }
  const c = new Census();
  takeCensus(b, side, c);
  const t60Lo: number = (c.wpLo << 8) | (c.bpLo >>> 8) | (c.bpHi << 24);
  const t60Hi: number = (c.wpHi << 8) | (c.wpLo >>> 24) | (c.bpHi >>> 8);
  const heldLo = c.wpLo | c.bpLo | ((t60Lo << 1) & -0x01010102) | ((t60Lo >>> 1) & 0x7f7f7f7f);
  const heldHi = c.wpHi | c.bpHi | ((t60Hi << 1) & -0x01010102) | ((t60Hi >>> 1) & 0x7f7f7f7f);
  const gapsLo = (c.wpLo << 8) & ((c.bpLo >>> 8) | (c.bpHi << 24)) & ~(c.wpLo | c.bpLo);
  const gapsHi = ((c.wpHi << 8) | (c.wpLo >>> 24)) & (c.bpHi >>> 8) & ~(c.wpHi | c.bpHi);
  const pairs = (gapsLo | gapsHi) === 0 ? 0 : count(gapsLo, gapsHi);
  let open: number = ask;
  const s = new Reach();
  for (let i = 0; i < 3; i++) {
    if (open === 0) {
      break;
    }
    if (i === 0) {
      t572 = 0;
      t573 = 0;
    } else {
      const t571: boolean = i === 1;
      t572 = t571 ? c.wkLo : c.bkLo;
      t573 = t571 ? c.wkHi : c.bkHi;
    }
    const frozenLo = t572;
    const frozenHi = t573;
    if ((frozenLo | frozenHi) !== 0 && (t574 = lsb(frozenLo, frozenHi) << 1, ((kingFrom[t574] & ~heldLo) | (kingFrom[t574 | 1] & ~heldHi)) !== 0)) {
      continue;
    }
    if (pairs > 0) {
      open &= ~pairsLevel(c, gapsLo, gapsHi, pairs, frozenLo, frozenHi, open);
    } else {
      if (lockLevel(c, frozenLo, frozenHi, s)) {
        open = netLeaksTo(c, s, open);
      }
    }
  }
  if ((open & (side === WHITE ? ASK_WHITE : ASK_BLACK)) !== 0 && (bishopsLo | bishopsHi) === 0 && materStuck(b, side)) {
    open &= ~(side === WHITE ? ASK_WHITE : ASK_BLACK);
  }
  return ask & ~open;
}

function lockTest(p: Position, ask: number): number {
  if (p.enPassant !== NO_SQUARE) {
    return 0;
  }
  return lockBoard(p.bb, p.side, p.castling, ask);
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

// ==== 9. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
function canMove(b: Int32Array, mover: number, enPassant: number): boolean {
  let t586: number, t587: number, t592: number, t593: number, t600: number, t601: number, t605: number;
  let t606: number, t607: number, t608: number, t611: number, t612: number, t613: number, t614: number;
  let t616: number, t617: number, t619: number, t620: number;
  const other = mover ^ WHITE;
  const white = mover === WHITE;
  const t582: number = (mover | PAWN) << 1;
  let pawnsLo: number = b[t582];
  let pawnsHi: number = b[t582 | 1];
  const t583: number = (mover | KING) << 1;
  const kingLo = b[t583];
  const kingHi = b[t583 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const k = lsb(kingLo, kingHi);
  const t584: number = k << 1;
  const t585: number = mover << 1;
  const stepsLo = kingFrom[t584] & ~b[t585];
  const stepsHi = kingFrom[t584 | 1] & ~b[t585 | 1];
  if ((stepsLo | stepsHi) !== 0 && (t586 = attacksOf(b, other, occLo & ~kingLo, occHi & ~kingHi), t587 = high, ((stepsLo & ~t586) | (stepsHi & ~t587)) !== 0)) {
    return true;
  }
  if ((pawnsLo | pawnsHi) === 0) {
    return false;
  }
  const t588: number = (other | BISHOP) << 1;
  const t589: number = (other | QUEEN) << 1;
  const bishopsLo = b[t588] | b[t589];
  const bishopsHi = b[t588 | 1] | b[t589 | 1];
  const t590: number = (other | ROOK) << 1;
  const t591: number = (other | QUEEN) << 1;
  const rooksLo = b[t590] | b[t591];
  const rooksHi = b[t590 | 1] | b[t591 | 1];
  if (white) {
    const t63Lo: number = kingLo << 8;
    const t63Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t592 = ((t63Lo << 1) & -0x01010102) | ((t63Lo >>> 1) & 0x7f7f7f7f);
    t593 = ((t63Hi << 1) & -0x01010102) | ((t63Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t64Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t64Hi: number = kingHi >>> 8;
    t592 = ((t64Lo << 1) & -0x01010102) | ((t64Lo >>> 1) & 0x7f7f7f7f);
    t593 = ((t64Hi << 1) & -0x01010102) | ((t64Hi >>> 1) & 0x7f7f7f7f);
  }
  const t594: number = (other | PAWN) << 1;
  const t595: number = k << 1;
  const t596: number = (other | KNIGHT) << 1;
  const t597: number = bishopAt(k, occLo, occHi);
  const t598: number = rookAt(k, occLo, occHi);
  const checkingLo = (t592 & b[t594]) | (knightFrom[t595] & b[t596]) | (sliderFrom[t597] & bishopsLo) | (sliderFrom[t598] & rooksLo);
  const checkingHi = (t593 & b[t594 | 1]) | (knightFrom[t595 | 1] & b[t596 | 1]) | (sliderFrom[t597 + 1] & bishopsHi) | (sliderFrom[t598 + 1] & rooksHi);
  if (((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0) {
    return false;
  }
  if ((checkingLo | checkingHi) === 0) {
    t600 = -1;
    t601 = -1;
  } else {
    const t599: number = ((k << 6) | lsb(checkingLo, checkingHi)) << 1;
    t600 = between[t599] | checkingLo;
    t601 = between[t599 | 1] | checkingHi;
  }
  const evadeLo = t600;
  const evadeHi = t601;
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t602: number = k << 1;
  const t603: number = k << 1;
  let snipersLo: number = (bishopOpen[t602] & bishopsLo) | (rookOpen[t603] & rooksLo);
  let snipersHi: number = (bishopOpen[t602 | 1] & bishopsHi) | (rookOpen[t603 | 1] & rooksHi);
  while ((snipersLo | snipersHi) !== 0) {
    const t604: number = ((k << 6) | lsb(snipersLo, snipersHi)) << 1;
    const onLineLo = between[t604] & occLo;
    const onLineHi = between[t604 | 1] & occHi;
    if (snipersLo !== 0) snipersLo &= snipersLo - 1; else snipersHi &= snipersHi - 1;
    if ((onLineLo | onLineHi) !== 0 && !(((onLineLo & (onLineLo - 1)) | (onLineLo !== 0 ? onLineHi : onLineHi & (onLineHi - 1))) !== 0)) {
      pinnedLo |= onLineLo & pawnsLo;
      pinnedHi |= onLineHi & pawnsHi;
    }
  }
  if (enPassant < 64) {
    t605 = (1 << enPassant) & ((enPassant >> 5) - 1);
    t606 = (1 << enPassant) & -(enPassant >> 5);
  } else {
    t605 = 0;
    t606 = 0;
  }
  const passantLo = t605;
  const passantHi = t606;
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    const pawnLo = (1 << from) & ((from >> 5) - 1);
    const pawnHi = (1 << from) & -(from >> 5);
    if (white) {
      t607 = pawnLo << 8;
      t608 = (pawnHi << 8) | (pawnLo >>> 24);
    } else {
      t607 = (pawnLo >>> 8) | (pawnHi << 24);
      t608 = pawnHi >>> 8;
    }
    const oneLo = t607 & ~occLo;
    const oneHi = t608 & ~occHi;
    if (white) {
      const t609: number = oneLo & 0x00ff0000;
      t611 = t609 << 8;
      t612 = t609 >>> 24;
    } else {
      const t610: number = oneHi & 0x0000ff00;
      t611 = t610 << 24;
      t612 = t610 >>> 8;
    }
    const twoLo = t611 & ~occLo;
    const twoHi = t612 & ~occHi;
    if (white) {
      const t65Lo: number = pawnLo << 8;
      const t65Hi: number = (pawnHi << 8) | (pawnLo >>> 24);
      t613 = ((t65Lo << 1) & -0x01010102) | ((t65Lo >>> 1) & 0x7f7f7f7f);
      t614 = ((t65Hi << 1) & -0x01010102) | ((t65Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t66Lo: number = (pawnLo >>> 8) | (pawnHi << 24);
      const t66Hi: number = pawnHi >>> 8;
      t613 = ((t66Lo << 1) & -0x01010102) | ((t66Lo >>> 1) & 0x7f7f7f7f);
      t614 = ((t66Hi << 1) & -0x01010102) | ((t66Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t613;
    const hitsHi = t614;
    if (((pinnedLo & pawnLo) | (pinnedHi & pawnHi)) !== 0) {
      const t615: number = ((k << 6) | from) << 1;
      t616 = lineOf[t615];
      t617 = lineOf[t615 | 1];
    } else {
      t616 = -1;
      t617 = -1;
    }
    const lineLo = t616;
    const lineHi = t617;
    const captureLo = hitsLo & passantLo & lineLo;
    const captureHi = hitsHi & passantHi & lineHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    const t618: number = other << 1;
    if ((((oneLo | twoLo | (hitsLo & b[t618])) & lineLo & evadeLo) | ((oneHi | twoHi | (hitsHi & b[t618 | 1])) & lineHi & evadeHi)) !== 0) {
      return true;
    }
    // an en passant capture answers the check of the pawn it takes too
    if ((captureLo | captureHi) !== 0 && ((checkingLo | checkingHi) === 0 || ((!white ? (t619 = captureLo << 8, t620 = (captureHi << 8) | (captureLo >>> 24)) : (t619 = (captureLo >>> 8) | (captureHi << 24), t620 = captureHi >>> 8)), ((t619 & checkingLo) | (evadeLo & captureLo) | (t620 & checkingHi) | (evadeHi & captureHi)) !== 0))) {
      return true;
    }
  }
  return false;
}

// After the move from . to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
const LEAVES_A_MOVE_AFTER = new Int32Array(32);
function leavesAMove(b: Int32Array, side: number, from: number, to: number, kind: number, now: number, two: boolean, enPassant: boolean, quiet: boolean): boolean {
  let t621: number, t622: number, t624: number, t625: number, t633: number, t634: number, t635: number;
  const mater = side ^ WHITE;
  const tLo = (1 << to) & ((to >> 5) - 1);
  const tHi = (1 << to) & -(to >> 5);
  if (enPassant) {
    if (mater === WHITE) {
      t621 = tLo << 8;
      t622 = (tHi << 8) | (tLo >>> 24);
    } else {
      t621 = (tLo >>> 8) | (tHi << 24);
      t622 = tHi >>> 8;
    }
    t624 = t621;
    t625 = t622;
  } else {
    const t623: number = mater << 1;
    t624 = tLo & b[t623];
    t625 = tHi & b[t623 | 1];
  }
  const takenLo = t624;
  const takenHi = t625;
  for (let i = 0; i < 16; i++) {
    const t626: number = i << 1;
    const t627: number = i << 1;
    LEAVES_A_MOVE_AFTER[t626] = b[t627];
    LEAVES_A_MOVE_AFTER[t626 | 1] = b[t627 | 1];
  }
  const t628: number = (side | kind) << 1;
  LEAVES_A_MOVE_AFTER[t628] ^= (1 << from) & ((from >> 5) - 1);
  LEAVES_A_MOVE_AFTER[t628 | 1] ^= (1 << from) & -(from >> 5);
  const t629: number = side << 1;
  LEAVES_A_MOVE_AFTER[t629] ^= ((1 << from) & ((from >> 5) - 1)) | tLo;
  LEAVES_A_MOVE_AFTER[t629 | 1] ^= ((1 << from) & -(from >> 5)) | tHi;
  const t630: number = (mater | PAWN) << 1;
  LEAVES_A_MOVE_AFTER[t630] &= ~takenLo;
  LEAVES_A_MOVE_AFTER[t630 | 1] &= ~takenHi;
  const t631: number = mater << 1;
  LEAVES_A_MOVE_AFTER[t631] &= ~takenLo;
  LEAVES_A_MOVE_AFTER[t631 | 1] &= ~takenHi;
  const t632: number = (side | now) << 1;
  LEAVES_A_MOVE_AFTER[t632] |= tLo;
  LEAVES_A_MOVE_AFTER[t632 | 1] |= tHi;
  if (canMove(LEAVES_A_MOVE_AFTER, mater, two ? (from + to) >> 1 : 64)) {
    return true;
  }
  return quiet && (t633 = attacksOf(LEAVES_A_MOVE_AFTER, side, LEAVES_A_MOVE_AFTER[16] | LEAVES_A_MOVE_AFTER[0], LEAVES_A_MOVE_AFTER[17] | LEAVES_A_MOVE_AFTER[1]), t634 = high, t635 = (mater | KING) << 1, ((t633 & LEAVES_A_MOVE_AFTER[t635]) | (t634 & LEAVES_A_MOVE_AFTER[t635 | 1])) !== 0);
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
const PIECE_KINDS = Uint8Array.of(
  KNIGHT, BISHOP, ROOK, QUEEN
);
function everyMoveSticks(b: Int32Array, side: number, castling: number, enPassant: number, quiet: boolean, noneIsRight: boolean): boolean {
  let t641: number, t642: number, t643: number, t644: number, t70Lo: number, t70Hi: number, t69Lo: number;
  let t69Hi: number, t645: number, t646: number, t647: number, t648: number, t655: number, t656: number;
  let t658: number, t659: number, t662: number, t663: number, t666: number, t667: number, t668: number;
  let t669: number, t672: number, t673: number;
  const mater = side ^ WHITE;
  const white = side === WHITE;
  const t636: number = (mater | PAWN) << 1;
  const enemyPawnsLo = b[t636];
  const enemyPawnsHi = b[t636 | 1];
  const t637: number = (mater | KING) << 1;
  const enemyKingLo = b[t637];
  const enemyKingHi = b[t637 | 1];
  const t638: number = side << 1;
  const ownLo = b[t638];
  const ownHi = b[t638 | 1];
  const t639: number = (side | KING) << 1;
  const kingLo = b[t639];
  const kingHi = b[t639 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const t640: number = mater << 1;
  if (b[t640] !== (enemyPawnsLo | enemyKingLo) || b[t640 | 1] !== (enemyPawnsHi | enemyKingHi)) {
    return false;
  }
  if ((castling & (white ? 3 : 12)) !== 0) {
    return false;
  }
  if (!white) {
    const t67Lo: number = enemyPawnsLo << 8;
    const t67Hi: number = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24);
    t641 = ((t67Lo << 1) & -0x01010102) | ((t67Lo >>> 1) & 0x7f7f7f7f);
    t642 = ((t67Hi << 1) & -0x01010102) | ((t67Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t68Lo: number = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24);
    const t68Hi: number = enemyPawnsHi >>> 8;
    t641 = ((t68Lo << 1) & -0x01010102) | ((t68Lo >>> 1) & 0x7f7f7f7f);
    t642 = ((t68Hi << 1) & -0x01010102) | ((t68Hi >>> 1) & 0x7f7f7f7f);
  }
  const enemyHitsLo = t641;
  const enemyHitsHi = t642;
  if (!quiet && ((!white ? (t643 = enemyPawnsLo << 8, t644 = (enemyPawnsHi << 8) | (enemyPawnsLo >>> 24)) : (t643 = (enemyPawnsLo >>> 8) | (enemyPawnsHi << 24), t644 = enemyPawnsHi >>> 8)), t69Lo = t643 & ~occLo, t69Hi = t644 & ~occHi, ((t69Lo & (t69Lo - 1)) | (t69Lo !== 0 ? t69Hi : t69Hi & (t69Hi - 1))) !== 0 || (t70Lo = enemyHitsLo & ownLo, t70Hi = enemyHitsHi & ownHi, ((t70Lo & (t70Lo - 1)) | (t70Lo !== 0 ? t70Hi : t70Hi & (t70Hi - 1))) !== 0))) {
    return false;
  }
  if (white) {
    const t71Lo: number = kingLo << 8;
    const t71Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t645 = ((t71Lo << 1) & -0x01010102) | ((t71Lo >>> 1) & 0x7f7f7f7f);
    t646 = ((t71Hi << 1) & -0x01010102) | ((t71Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t72Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t72Hi: number = kingHi >>> 8;
    t645 = ((t72Lo << 1) & -0x01010102) | ((t72Lo >>> 1) & 0x7f7f7f7f);
    t646 = ((t72Hi << 1) & -0x01010102) | ((t72Hi >>> 1) & 0x7f7f7f7f);
  }
  const checkingLo = t645 & enemyPawnsLo;
  const checkingHi = t646 & enemyPawnsHi;
  const check = (checkingLo | checkingHi) !== 0;
  const twice = ((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0;
  let any: boolean = false;
  if (twice && !quiet) {
    return false;
  }
  if (!check) {   // in check: the king's steps, and taking the checking pawn
    t647 = -1;
    t648 = -1;
  } else {
    t647 = twice ? 0 : checkingLo;
    t648 = twice ? 0 : checkingHi;
  }
  const allowedLo = t647;
  const allowedHi = t648;
  const k = lsb(kingLo, kingHi);
  const t649: number = k << 1;
  const t650: number = lsb(enemyKingLo, enemyKingHi) << 1;
  let targetsLo: number = kingFrom[t649] & ~ownLo & ~enemyHitsLo & ~kingFrom[t650];
  let targetsHi: number = kingFrom[t649 | 1] & ~ownHi & ~enemyHitsHi & ~kingFrom[t650 | 1];
  while ((targetsLo | targetsHi) !== 0) {
    any = true;
    if (leavesAMove(b, side, k, lsb(targetsLo, targetsHi), KING, KING, false, false, quiet)) {
      return false;
    }
    if (targetsLo !== 0) targetsLo &= targetsLo - 1; else targetsHi &= targetsHi - 1;
  }
  for (let i = 0; i < 4; i++) {
    const kind = PIECE_KINDS[i];
    const t651: number = (side | kind) << 1;
    let piecesLo: number = b[t651];
    let piecesHi: number = b[t651 | 1];
    while ((piecesLo | piecesHi) !== 0) {
      const from = lsb(piecesLo, piecesHi);
      if (piecesLo !== 0) piecesLo &= piecesLo - 1; else piecesHi &= piecesHi - 1;
      targetsLo = 0;
      targetsHi = 0;
      if (kind === KNIGHT) {
        const t652: number = from << 1;
        targetsLo = knightFrom[t652];
        targetsHi = knightFrom[t652 | 1];
      }
      if (kind === BISHOP || kind === QUEEN) {
        const t653: number = bishopAt(from, occLo, occHi);
        targetsLo |= sliderFrom[t653];
        targetsHi |= sliderFrom[t653 + 1];
      }
      if (kind === ROOK || kind === QUEEN) {
        const t654: number = rookAt(from, occLo, occHi);
        targetsLo |= sliderFrom[t654];
        targetsHi |= sliderFrom[t654 + 1];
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
    t655 = 0;
    t656 = 0;
  } else {
    t655 = (1 << enPassant) & ((enPassant >> 5) - 1);
    t656 = (1 << enPassant) & -(enPassant >> 5);
  }
  let passantLo: number = t655;
  let passantHi: number = t656;
  const t657: number = (side | PAWN) << 1;
  let pawnsLo: number = b[t657];
  let pawnsHi: number = b[t657 | 1];
  if (check && (twice || ((!white ? (t658 = passantLo << 8, t659 = (passantHi << 8) | (passantLo >>> 24)) : (t658 = (passantLo >>> 8) | (passantHi << 24), t659 = passantHi >>> 8)), ((t658 & checkingLo) | (t659 & checkingHi)) === 0))) {
    passantLo = 0;
    passantHi = 0;
  }
  while ((pawnsLo | pawnsHi) !== 0) {
    const from = lsb(pawnsLo, pawnsHi);
    if (white) {
      const t660: number = (1 << from) & ((from >> 5) - 1);
      const t73Lo: number = t660 << 8;
      const t73Hi: number = (((1 << from) & -(from >> 5)) << 8) | (t660 >>> 24);
      t662 = ((t73Lo << 1) & -0x01010102) | ((t73Lo >>> 1) & 0x7f7f7f7f);
      t663 = ((t73Hi << 1) & -0x01010102) | ((t73Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t661: number = (1 << from) & -(from >> 5);
      const t74Lo: number = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t661 << 24);
      const t74Hi: number = t661 >>> 8;
      t662 = ((t74Lo << 1) & -0x01010102) | ((t74Lo >>> 1) & 0x7f7f7f7f);
      t663 = ((t74Hi << 1) & -0x01010102) | ((t74Hi >>> 1) & 0x7f7f7f7f);
    }
    const hitsLo = t662;
    const hitsHi = t663;
    if (check) {
      t668 = 0;
      t669 = 0;
    } else {
      if (white) {
        const t664: number = (1 << from) & ((from >> 5) - 1);
        t666 = t664 << 8;
        t667 = (((1 << from) & -(from >> 5)) << 8) | (t664 >>> 24);
      } else {
        const t665: number = (1 << from) & -(from >> 5);
        t666 = (((1 << from) & ((from >> 5) - 1)) >>> 8) | (t665 << 24);
        t667 = t665 >>> 8;
      }
      t668 = t666 & ~occLo;
      t669 = t667 & ~occHi;
    }
    const oneLo = t668;
    const oneHi = t669;
    if (white) {
      const t670: number = oneLo & 0x00ff0000;
      t672 = t670 << 8;
      t673 = t670 >>> 24;
    } else {
      const t671: number = oneHi & 0x0000ff00;
      t672 = t671 << 24;
      t673 = t671 >>> 8;
    }
    const twoLo = t672 & ~occLo;
    const twoHi = t673 & ~occHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    const t674: number = mater << 1;
    targetsLo = oneLo | twoLo | (hitsLo & b[t674] & allowedLo) | (hitsLo & passantLo);
    targetsHi = oneHi | twoHi | (hitsHi & b[t674 | 1] & allowedHi) | (hitsHi & passantHi);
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
  let t685: number, t686: number, t693: number, t694: number, t698: number, t699: number, t702: number;
  let t703: number, t704: number, t705: number;
  const other = side ^ WHITE;
  let move: number = -1;
  const white = side === WHITE;
  const t675: number = (side | PAWN) << 1;
  let pawnsLo: number = b[t675];
  let pawnsHi: number = b[t675 | 1];
  const t676: number = (side | KING) << 1;
  const kingLo = b[t676];
  const kingHi = b[t676 | 1];
  const occLo = b[16] | b[0];
  const occHi = b[17] | b[1];
  const k = lsb(kingLo, kingHi);
  const t677: number = k << 1;
  const t678: number = side << 1;
  let stepsLo: number = kingFrom[t677] & ~b[t678];
  let stepsHi: number = kingFrom[t677 | 1] & ~b[t678 | 1];
  if ((stepsLo | stepsHi) !== 0) {
    const t679 = attacksOf(b, other, occLo & ~kingLo, occHi & ~kingHi), t680 = high;
    stepsLo &= ~t679;
    stepsHi &= ~t680;
  }
  if (((stepsLo & (stepsLo - 1)) | (stepsLo !== 0 ? stepsHi : stepsHi & (stepsHi - 1))) !== 0) {
    return -1;
  }
  if ((stepsLo | stepsHi) !== 0) {
    move = k | (lsb(stepsLo, stepsHi) << 6);
  }
  const t681: number = (other | BISHOP) << 1;
  const t682: number = (other | QUEEN) << 1;
  const bishopsLo = b[t681] | b[t682];
  const bishopsHi = b[t681 | 1] | b[t682 | 1];
  const t683: number = (other | ROOK) << 1;
  const t684: number = (other | QUEEN) << 1;
  const rooksLo = b[t683] | b[t684];
  const rooksHi = b[t683 | 1] | b[t684 | 1];
  if (white) {
    const t75Lo: number = kingLo << 8;
    const t75Hi: number = (kingHi << 8) | (kingLo >>> 24);
    t685 = ((t75Lo << 1) & -0x01010102) | ((t75Lo >>> 1) & 0x7f7f7f7f);
    t686 = ((t75Hi << 1) & -0x01010102) | ((t75Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t76Lo: number = (kingLo >>> 8) | (kingHi << 24);
    const t76Hi: number = kingHi >>> 8;
    t685 = ((t76Lo << 1) & -0x01010102) | ((t76Lo >>> 1) & 0x7f7f7f7f);
    t686 = ((t76Hi << 1) & -0x01010102) | ((t76Hi >>> 1) & 0x7f7f7f7f);
  }
  const t687: number = (other | PAWN) << 1;
  const t688: number = k << 1;
  const t689: number = (other | KNIGHT) << 1;
  const t690: number = bishopAt(k, occLo, occHi);
  const t691: number = rookAt(k, occLo, occHi);
  const checkingLo = (t685 & b[t687]) | (knightFrom[t688] & b[t689]) | (sliderFrom[t690] & bishopsLo) | (sliderFrom[t691] & rooksLo);
  const checkingHi = (t686 & b[t687 | 1]) | (knightFrom[t688 | 1] & b[t689 | 1]) | (sliderFrom[t690 + 1] & bishopsHi) | (sliderFrom[t691 + 1] & rooksHi);
  if (((checkingLo & (checkingLo - 1)) | (checkingLo !== 0 ? checkingHi : checkingHi & (checkingHi - 1))) !== 0) {
    return move;
  }
  if ((checkingLo | checkingHi) === 0) {
    t693 = -1;
    t694 = -1;
  } else {
    const t692: number = ((k << 6) | lsb(checkingLo, checkingHi)) << 1;
    t693 = between[t692] | checkingLo;
    t694 = between[t692 | 1] | checkingHi;
  }
  const evadeLo = t693;
  const evadeHi = t694;
  let pinnedLo: number = 0;
  let pinnedHi: number = 0;
  const t695: number = k << 1;
  const t696: number = k << 1;
  let snipersLo: number = (bishopOpen[t695] & bishopsLo) | (rookOpen[t696] & rooksLo);
  let snipersHi: number = (bishopOpen[t695 | 1] & bishopsHi) | (rookOpen[t696 | 1] & rooksHi);
  while ((snipersLo | snipersHi) !== 0) {
    const t697: number = ((k << 6) | lsb(snipersLo, snipersHi)) << 1;
    const onLineLo = between[t697] & occLo;
    const onLineHi = between[t697 | 1] & occHi;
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
      t698 = pawnLo << 8;
      t699 = (pawnHi << 8) | (pawnLo >>> 24);
    } else {
      t698 = (pawnLo >>> 8) | (pawnHi << 24);
      t699 = pawnHi >>> 8;
    }
    const oneLo = t698 & ~occLo;
    const oneHi = t699 & ~occHi;
    if (white) {
      const t700: number = oneLo & 0x00ff0000;
      t702 = t700 << 8;
      t703 = t700 >>> 24;
    } else {
      const t701: number = oneHi & 0x0000ff00;
      t702 = t701 << 24;
      t703 = t701 >>> 8;
    }
    const twoLo = t702 & ~occLo;
    const twoHi = t703 & ~occHi;
    if (white) {
      const t77Lo: number = pawnLo << 8;
      const t77Hi: number = (pawnHi << 8) | (pawnLo >>> 24);
      t704 = ((t77Lo << 1) & -0x01010102) | ((t77Lo >>> 1) & 0x7f7f7f7f);
      t705 = ((t77Hi << 1) & -0x01010102) | ((t77Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t78Lo: number = (pawnLo >>> 8) | (pawnHi << 24);
      const t78Hi: number = pawnHi >>> 8;
      t704 = ((t78Lo << 1) & -0x01010102) | ((t78Lo >>> 1) & 0x7f7f7f7f);
      t705 = ((t78Hi << 1) & -0x01010102) | ((t78Hi >>> 1) & 0x7f7f7f7f);
    }
    const t706: number = other << 1;
    let targetsLo: number = (oneLo | twoLo | (t704 & b[t706])) & evadeLo;
    let targetsHi: number = (oneHi | twoHi | (t705 & b[t706 | 1])) & evadeHi;
    if (pawnsLo !== 0) pawnsLo &= pawnsLo - 1; else pawnsHi &= pawnsHi - 1;
    if (((pinnedLo & pawnLo) | (pinnedHi & pawnHi)) !== 0) {
      const t707: number = ((k << 6) | from) << 1;
      targetsLo &= lineOf[t707];
      targetsHi &= lineOf[t707 | 1];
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
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds?
const STALEMATED_SIDE_AFTER = new Int32Array(32);
function stalematedSide(p: Position, flagged: number): boolean {
  const b = p.bb;
  const mater = flagged ^ WHITE;
  const t708: number = flagged << 1;
  const t709: number = (flagged | PAWN) << 1;
  const t710: number = (flagged | KING) << 1;
  if (b[t708] !== (b[t709] | b[t710]) || b[t708 | 1] !== (b[t709 | 1] | b[t710 | 1])) {
    return false;
  }
  const t711: number = (mater | KNIGHT) << 1;
  const t712: number = (mater | ROOK) << 1;
  const t713: number = (mater | QUEEN) << 1;
  if ((b[t711] | b[t712] | b[t713] | b[t711 | 1] | b[t712 | 1] | b[t713 | 1]) !== 0) {
    return false;
  }
  if (p.enPassant !== NO_SQUARE) {
    return false;
  }
  if (p.side === mater) {
    return everyMoveSticks(b, mater, p.castling, NO_SQUARE, true, false);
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
    const t714: number = i << 1;
    const t715: number = i << 1;
    STALEMATED_SIDE_AFTER[t714] = b[t715];
    STALEMATED_SIDE_AFTER[t714 | 1] = b[t715 | 1];
  }
  const t716: number = (mater | PAWN) << 1;
  STALEMATED_SIDE_AFTER[t716] &= ~tLo;
  STALEMATED_SIDE_AFTER[t716 | 1] &= ~tHi;
  const t717: number = (mater | BISHOP) << 1;
  STALEMATED_SIDE_AFTER[t717] &= ~tLo;
  STALEMATED_SIDE_AFTER[t717 | 1] &= ~tHi;
  const t718: number = mater << 1;
  STALEMATED_SIDE_AFTER[t718] &= ~tLo;
  STALEMATED_SIDE_AFTER[t718 | 1] &= ~tHi;
  const t719: number = (flagged | KING) << 1;
  const t720: number = (flagged | (((b[t719] & fLo) | (b[t719 | 1] & fHi)) !== 0 ? KING : PAWN)) << 1;
  STALEMATED_SIDE_AFTER[t720] ^= fLo | tLo;
  STALEMATED_SIDE_AFTER[t720 | 1] ^= fHi | tHi;
  const t721: number = flagged << 1;
  STALEMATED_SIDE_AFTER[t721] ^= fLo | tLo;
  STALEMATED_SIDE_AFTER[t721 | 1] ^= fHi | tHi;
  const t722: number = (flagged | PAWN) << 1;
  const two = ((b[t722] & fLo) | (b[t722 | 1] & fHi)) !== 0 && (to === from + 16 || from === to + 16);
  return everyMoveSticks(STALEMATED_SIDE_AFTER, mater, p.castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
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
  let t723: number, t724: number;
  if (mater === WHITE) {
    const t79Lo: number = wpLo << 8;
    const t79Hi: number = (wpHi << 8) | (wpLo >>> 24);
    t723 = ((t79Lo << 1) & -0x01010102) | ((t79Lo >>> 1) & 0x7f7f7f7f);
    t724 = ((t79Hi << 1) & -0x01010102) | ((t79Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t82Lo: number = (bpLo >>> 8) | (bpHi << 24);
    const t82Hi: number = bpHi >>> 8;
    t723 = ((t82Lo << 1) & -0x01010102) | ((t82Lo >>> 1) & 0x7f7f7f7f);
    t724 = ((t82Hi << 1) & -0x01010102) | ((t82Hi >>> 1) & 0x7f7f7f7f);
  }
  const materHitsLo = t723;
  const materHitsHi = t724;
  const t725: boolean = mater === WHITE;
  const ownLo = t725 ? bpLo : wpLo;
  const ownHi = t725 ? bpHi : wpHi;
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
    const t726: number = k << 1;
    let flightsLo: number = kingFrom[t726] & ~ownLo & ~materHitsLo;
    let flightsHi: number = kingFrom[t726 | 1] & ~ownHi & ~materHitsHi;
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
    const t727: number = k << 1;
    r.net[t727] = flightsLo | ((1 << k) & ((k >> 5) - 1));
    r.net[t727 | 1] = flightsHi | ((1 << k) & -(k >> 5));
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
    const t728: number = rookAt(sq, wpLo | bpLo, wpHi | bpHi);
    const rookLo = sliderFrom[t728];
    const rookHi = sliderFrom[t728 + 1];
    const t729: number = bishopAt(sq, wpLo | bpLo, wpHi | bpHi);
    const bishopLo = sliderFrom[t729];
    const bishopHi = sliderFrom[t729 + 1];
    const t730: number = (OTHER_KING * 64 + sq) << 1;
    const t731: number = sq << 1;
    r.attack[t730] = kingFrom[t731];
    r.attack[t730 | 1] = kingFrom[t731 | 1];
    const t732: number = (MATER_KING * 64 + sq) << 1;
    const t733: number = sq << 1;
    r.attack[t732] = kingFrom[t733];
    r.attack[t732 | 1] = kingFrom[t733 | 1];
    const t734: number = (KNIGHT * 64 + sq) << 1;
    const t735: number = sq << 1;
    r.attack[t734] = knightFrom[t735];
    r.attack[t734 | 1] = knightFrom[t735 | 1];
    const t736: number = (BISHOP * 64 + sq) << 1;
    r.attack[t736] = bishopLo;
    r.attack[t736 | 1] = bishopHi;
    const t737: number = (ROOK * 64 + sq) << 1;
    r.attack[t737] = rookLo;
    r.attack[t737 | 1] = rookHi;
    const t738: number = (QUEEN * 64 + sq) << 1;
    r.attack[t738] = rookLo | bishopLo;
    r.attack[t738 | 1] = rookHi | bishopHi;
  }
  forgetPlaces(r);
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
function makeRows(r: Region, index: number, sq: number): void {
  let t740: number, t741: number;
  const from = index * 64 + sq;
  let openLo: number = ~(r.wpLo | r.bpLo);
  let openHi: number = ~(r.wpHi | r.bpHi);
  let seenLo: number = (1 << sq) & ((sq >> 5) - 1);
  let seenHi: number = (1 << sq) & -(sq >> 5);
  const t739: number = from << 1;
  let hitsLo: number = r.attack[t739];
  let hitsHi: number = r.attack[t739 | 1];
  r.made[from] = r.stamp;
  if (index === MATER_KING || index === OTHER_KING) {   // a king never steps where a pawn attacks
    const white = (index === MATER_KING) === (r.mater === WHITE);
    if (white) {
      const t84Lo: number = (r.bpLo >>> 8) | (r.bpHi << 24);
      const t84Hi: number = r.bpHi >>> 8;
      t740 = ((t84Lo << 1) & -0x01010102) | ((t84Lo >>> 1) & 0x7f7f7f7f);
      t741 = ((t84Hi << 1) & -0x01010102) | ((t84Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t85Lo: number = r.wpLo << 8;
      const t85Hi: number = (r.wpHi << 8) | (r.wpLo >>> 24);
      t740 = ((t85Lo << 1) & -0x01010102) | ((t85Lo >>> 1) & 0x7f7f7f7f);
      t741 = ((t85Hi << 1) & -0x01010102) | ((t85Hi >>> 1) & 0x7f7f7f7f);
    }
    openLo &= ~t740;
    openHi &= ~t741;
  }
  for (let to = 0; to < 64; to++) {
    r.moves[from * 64 + to] = FAR;
  }
  r.moves[from * 64 + sq] = 0;
  const t742: number = (from * LEVELS) << 1;
  r.reach[t742] = seenLo;
  r.reach[t742 | 1] = seenHi;
  const t743: number = (from * LEVELS) << 1;
  r.hits[t743] = hitsLo;
  r.hits[t743 | 1] = hitsHi;
  for (let m = 1; m <= r.depth; m++) {
    let freshLo: number = hitsLo & openLo & ~seenLo;
    let freshHi: number = hitsHi & openHi & ~seenHi;
    seenLo |= freshLo;
    seenHi |= freshHi;
    while ((freshLo | freshHi) !== 0) {
      const to = lsb(freshLo, freshHi);
      if (freshLo !== 0) freshLo &= freshLo - 1; else freshHi &= freshHi - 1;
      const t744: number = (index * 64 + to) << 1;
      hitsLo |= r.attack[t744];
      hitsHi |= r.attack[t744 | 1];
      r.moves[from * 64 + to] = m;
    }
    const t745: number = (from * LEVELS + m) << 1;
    r.reach[t745] = seenLo;
    r.reach[t745 | 1] = seenHi;
    const t746: number = (from * LEVELS + m) << 1;
    r.hits[t746] = hitsLo;
    r.hits[t746 | 1] = hitsHi;
  }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
function makeFront(r: Region, index: number, sq: number, k: number): number {
  let t749: number, t750: number, t753: number, t754: number;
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
    const t747: number = k << 1;
    t749 = r.net[t747] & ~((1 << k) & ((k >> 5) - 1));
    t750 = r.net[t747 | 1] & ~((1 << k) & -(k >> 5));
  } else {
    const t748: number = k << 1;
    t749 = r.net[t748];
    t750 = r.net[t748 | 1];
  }
  const netLo = t749;
  const netHi = t750;
  let beforeLo: number = 0;
  let beforeHi: number = 0;
  let usefulLo: number = 0;   // the squares it covers something from
  let usefulHi: number = 0;
  let restLo: number = netLo;
  let restHi: number = netHi;
  while ((restLo | restHi) !== 0) {
    const t751: number = (index * 64 + lsb(restLo, restHi)) << 1;
    usefulLo |= r.attack[t751];
    usefulHi |= r.attack[t751 | 1];
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
  }
  if (index === MATER_KING) {
    const t752: number = k << 1;
    t753 = ~kingFrom[t752] & ~((1 << k) & ((k >> 5) - 1));
    t754 = ~kingFrom[t752 | 1] & ~((1 << k) & -(k >> 5));
  } else {
    t753 = ~((1 << k) & ((k >> 5) - 1));
    t754 = ~((1 << k) & -(k >> 5));
  }
  usefulLo &= t753;
  usefulHi &= t754;
  for (let m = 0; m <= r.depth; m++) {
    const t755: number = (from + m) << 1;
    let squaresLo: number = r.reach[t755] & ~beforeLo & usefulLo;
    let squaresHi: number = r.reach[t755 | 1] & ~beforeHi & usefulHi;
    const t756: number = (from + m) << 1;
    beforeLo = r.reach[t756];
    beforeHi = r.reach[t756 | 1];
    while ((squaresLo | squaresHi) !== 0) {
      const t757: number = (index * 64 + lsb(squaresLo, squaresHi)) << 1;
      let wLo: number = r.attack[t757] & netLo;
      let wHi: number = r.attack[t757 | 1] & netHi;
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

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.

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
    const t87: number = whole & ~covered;
    if ((t87 & 1) === 0 && bitsIn[t87] <= c.helpers) {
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
  let t759: number, t760: number;
  let last: number = 2 * r.placesSize - 1;
  let slot: number = placeHash(aLo, aHi, bLo, bHi, cLo, cHi) & last;
  while (r.placeSlots[slot] >= r.firstPlace) {
    const number = r.placeSlots[slot] - r.firstPlace;
    const i = PLACE * number;
    const t758: number = i << 1;
    if (r.places[t758] === aLo && r.places[t758 | 1] === aHi && (t759 = (i + 1) << 1, r.places[t759] === bLo && r.places[t759 | 1] === bHi) && (t760 = (i + 2) << 1, r.places[t760] === cLo && r.places[t760 | 1] === cHi)) {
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
        const t761: number = (PLACE * i) << 1;
        const xLo = r.places[t761];
        const xHi = r.places[t761 | 1];
        const t762: number = (PLACE * i + 1) << 1;
        const yLo = r.places[t762];
        const yHi = r.places[t762 | 1];
        const t763: number = (PLACE * i + 2) << 1;
        const zLo = r.places[t763];
        const zHi = r.places[t763 | 1];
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
  const t764: number = at << 1;
  r.places[t764] = aLo;
  r.places[t764 | 1] = aHi;
  const t765: number = (at + 1) << 1;
  r.places[t765] = bLo;
  r.places[t765 | 1] = bHi;
  const t766: number = (at + 2) << 1;
  r.places[t766] = cLo;
  r.places[t766 | 1] = cHi;
  const t767: number = (at + 3) << 1;
  r.places[t767] = 0;
  r.places[t767 | 1] = 0;
  const t768: number = (at + 4) << 1;
  r.places[t768] = 0;
  r.places[t768 | 1] = 0;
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
    const t769: number = ((c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most) << 1;
    const hitsLo = r.hits[t769];
    const hitsHi = r.hits[t769 | 1];
    if (c.materIndex[j] !== MATER_KING) {
      checksLo |= hitsLo;
      checksHi |= hitsHi;
    }
    coveredLo |= hitsLo;
    coveredHi |= hitsHi;
  }
  const t770: number = (c.king * LEVELS + own) << 1;
  let squaresLo: number = r.reach[t770] & r.kingsLo & checksLo;
  let squaresHi: number = r.reach[t770 | 1] & r.kingsHi & checksHi;
  if ((squaresLo | squaresHi) === 0) {
    return false;
  }
  const b = p.bb;
  const m = r.mater;
  const t771: number = (m | QUEEN) << 1;
  const queensLo = b[t771];
  const queensHi = b[t771 | 1];
  const t772: number = (m | ROOK) << 1;
  const rooksLo = b[t772];
  const rooksHi = b[t772 | 1];
  const t773: number = (m | BISHOP) << 1;
  const bishopsLo = b[t773];
  const bishopsHi = b[t773 | 1];
  const t774: number = (m | KNIGHT) << 1;
  const knightsLo = b[t774];
  const knightsHi = b[t774 | 1];
  const t775: number = (m | KING) << 1;
  const kingLo = b[t775];
  const kingHi = b[t775 | 1];
  const place = findPlace(r, queensLo | rooksLo | kingLo, queensHi | rooksHi | kingHi, queensLo | bishopsLo | kingLo, queensHi | bishopsHi | kingHi, knightsLo | rooksLo | bishopsLo | kingLo, knightsHi | rooksHi | bishopsHi | kingHi);
  const at = PLACE * place;
  const t776: number = (at + 4) << 1;
  squaresLo &= ~r.places[t776];
  squaresHi &= ~r.places[t776 | 1];
  while ((squaresLo | squaresHi) !== 0) {
    const k = lsb(squaresLo, squaresHi);
    const t777: number = k << 1;
    const openLo = r.net[t777] & ~coveredLo;
    const openHi = r.net[t777 | 1] & ~coveredHi;
    if (squaresLo !== 0) squaresLo &= squaresLo - 1; else squaresHi &= squaresHi - 1;
    if ((openLo | openHi) !== 0 && (c.helpers === 0 || (((openLo & (openLo - 1)) | (openLo !== 0 ? openHi : openHi & (openHi - 1))) !== 0 && count(openLo, openHi) > c.helpers))) {
      continue;
    }
    const t778: number = (at + 3) << 1;
    if (((r.places[t778] & (1 << k) & ((k >> 5) - 1)) | (r.places[t778 | 1] & (1 << k) & -(k >> 5))) === 0) {
      const t779: number = (at + 3) << 1;
      r.places[t779] |= (1 << k) & ((k >> 5) - 1);
      r.places[t779 | 1] |= (1 << k) & -(k >> 5);
      if (!makeGaps(c, place, k)) {
        const t780: number = (at + 4) << 1;
        r.places[t780] |= (1 << k) & ((k >> 5) - 1);
        r.places[t780 | 1] |= (1 << k) & -(k >> 5);
      }
    }
    const t781: number = (at + 4) << 1;
    if (((r.places[t781] & (1 << k) & ((k >> 5) - 1)) | (r.places[t781 | 1] & (1 << k) & -(k >> 5))) !== 0) {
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
  let t786: number, t787: number, t789: number, t790: number;
  const r = c.region;
  const us = p.side >> 3;
  if (p.enPassant !== NO_SQUARE) {
    return true;
  }
  if (left >= 2 && ((c.pushes[0] | c.pushes[2] | c.pushes[1] | c.pushes[3]) !== 0 || c.pawnTakes[0] || c.pawnTakes[1])) {
    return true;
  }
  const t782: number = us << 1;
  if (((c.pushes[t782] & ~(p.bb[16] | p.bb[0])) | (c.pushes[t782 | 1] & ~(p.bb[17] | p.bb[1]))) !== 0 || c.pawnTakes[us]) {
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
        const t783: number = ((index * 64 + sq) * LEVELS + other) << 1;
        metLo |= r.reach[t783];
        metHi |= r.reach[t783 | 1];
      }
    }
    const t784: number = by << 1;
    if (((metLo & c.pawnsHit[t784]) | (metHi & c.pawnsHit[t784 | 1])) !== 0) {
      return true;
    }
    for (let j = 0; j < menTaking; j++) {
      const index = mater ? c.materIndex[j] : c.helperIndex[j];
      const sq = mater ? c.materSquare[j] : c.helperSquare[j];
      const row = index * 64 + sq;
      const t785: number = (row * LEVELS + most) << 1;
      if (((r.reach[t785] & metLo & ~((1 << sq) & ((sq >> 5) - 1))) | (r.reach[t785 | 1] & metHi & ~((1 << sq) & -(sq >> 5)))) !== 0 || (t786 = (row * LEVELS + most - 1) << 1, t787 = by << 1, ((r.hits[t786] & c.prey[t787]) | (r.hits[t786 | 1] & c.prey[t787 | 1])) !== 0)) {
        return true;
      }
    }
    if (!mater) {
      const t788: number = (c.king * LEVELS + most) << 1;
      if (((r.reach[t788] & metLo & ~((1 << c.king) & ((c.king >> 5) - 1))) | (r.reach[t788 | 1] & metHi & ~((1 << c.king) & -(c.king >> 5)))) !== 0 || (t789 = (c.king * LEVELS + most - 1) << 1, t790 = by << 1, ((r.hits[t789] & c.prey[t790]) | (r.hits[t789 | 1] & c.prey[t790 | 1])) !== 0)) {
        return true;
      }
    }
  }
  return false;
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
function inTime(c: Clock, p: Position, left: number): boolean {
  const r = c.region;
  const t791: number = r.mater << 1;
  const t792: number = (r.mater | PAWN) << 1;
  let materLo: number = p.bb[t791] & ~p.bb[t792];
  let materHi: number = p.bb[t791 | 1] & ~p.bb[t792 | 1];
  const t793: number = (r.mater ^ WHITE) << 1;
  const t794: number = ((r.mater ^ WHITE) | PAWN) << 1;
  let othersLo: number = p.bb[t793] & ~p.bb[t794];
  let othersHi: number = p.bb[t793 | 1] & ~p.bb[t794 | 1];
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
  const t795: number = (mater | QUEEN) << 1;
  let q: number = count(p.bb[t795], p.bb[t795 | 1]);
  const t796: number = (mater | ROOK) << 1;
  let r: number = count(p.bb[t796], p.bb[t796 | 1]);
  const t797: number = (mater | BISHOP) << 1;
  let b: number = count(p.bb[t797], p.bb[t797 | 1]);
  const t798: number = (mater | KNIGHT) << 1;
  let n: number = count(p.bb[t798], p.bb[t798 | 1]);
  const t799: number = (mater | PAWN) << 1;
  let pawns: number = count(p.bb[t799], p.bb[t799 | 1]);
  const t800: number = (mater ^ WHITE) << 1;
  let others: number = count(p.bb[t800], p.bb[t800 | 1]) - 1;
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
  let t804: number, t805: number, t807: number, t808: number;
  const wpLo = p.bb[18];
  const wpHi = p.bb[19];
  const bpLo = p.bb[2];
  const bpHi = p.bb[3];
  const pawnsLo = wpLo | bpLo;
  const pawnsHi = wpHi | bpHi;
  const other = mater ^ WHITE;
  const t801: number = other << 1;
  const t802: number = (other | PAWN) << 1;
  const helpers = count(p.bb[t801] & ~p.bb[t802], p.bb[t801 | 1] & ~p.bb[t802 | 1]) - 1;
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
    const t803: number = i << 1;
    if (white) {
      t804 = ownLo << 8;
      t805 = (ownHi << 8) | (ownLo >>> 24);
    } else {
      t804 = (ownLo >>> 8) | (ownHi << 24);
      t805 = ownHi >>> 8;
    }
    c.pushes[t803] = t804 & ~pawnsLo;
    c.pushes[t803 | 1] = t805 & ~pawnsHi;
    const t806: number = i << 1;
    if (white) {
      const t88Lo: number = ownLo << 8;
      const t88Hi: number = (ownHi << 8) | (ownLo >>> 24);
      t807 = ((t88Lo << 1) & -0x01010102) | ((t88Lo >>> 1) & 0x7f7f7f7f);
      t808 = ((t88Hi << 1) & -0x01010102) | ((t88Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t89Lo: number = (ownLo >>> 8) | (ownHi << 24);
      const t89Hi: number = ownHi >>> 8;
      t807 = ((t89Lo << 1) & -0x01010102) | ((t89Lo >>> 1) & 0x7f7f7f7f);
      t808 = ((t89Hi << 1) & -0x01010102) | ((t89Hi >>> 1) & 0x7f7f7f7f);
    }
    c.pawnsHit[t806] = t807;
    c.pawnsHit[t806 | 1] = t808;
    const t809: number = i << 1;
    c.prey[t809] = worth ? enemiesLo : 0;
    c.prey[t809 | 1] = worth ? enemiesHi : 0;
    const t810: number = i << 1;
    const t811: number = i << 1;
    c.pawnTakes[i] = ((c.pawnsHit[t810] & c.prey[t811]) | (c.pawnsHit[t810 | 1] & c.prey[t811 | 1])) !== 0;
    for (let kind = QUEEN; kind <= BISHOP; kind++) {
      const man = (i << 3) | kind;
      const t812: number = man << 1;
      c.victim[man] = (p.bb[t812] | p.bb[t812 | 1]) !== 0 && !deadWithout(p, mater, man);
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

function domino(s: Search, depth: number, tests: number): boolean {
  let t90: PositionSet, t813: number, t814: number, t819: number, t820: number, t815: number, t816: number;
  let t91Lo: number, t91Hi: number, t817: number, t818: number, t92Lo: number, t92Hi: number, t821: number;
  const p = s.position;
  writeCode(p, s.code, 0);
  if (s.heedDrawn && (t90 = s.drawn, t813 = setFind(t90, s.code, 0) << 1, t814 = t90.slots[t813 | 1], ((t90.slots[t813] >>> 16) | (t814 << 16)) === t90.generation)) {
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
  const c = new Context();
  look(p, c);
  const checked = c.checks > 0 && ((p.side === WHITE ? (t815 = (p.side | KING) << 1, t816 = p.bb[t815], t91Lo = t816 << 8, t91Hi = (p.bb[t815 | 1] << 8) | (t816 >>> 24), t819 = ((t91Lo << 1) & -0x01010102) | ((t91Lo >>> 1) & 0x7f7f7f7f), t820 = ((t91Hi << 1) & -0x01010102) | ((t91Hi >>> 1) & 0x7f7f7f7f)) : (t817 = (p.side | KING) << 1, t818 = p.bb[t817 | 1], t92Lo = (p.bb[t817] >>> 8) | (t818 << 24), t92Hi = t818 >>> 8, t819 = ((t92Lo << 1) & -0x01010102) | ((t92Lo >>> 1) & 0x7f7f7f7f), t820 = ((t92Hi << 1) & -0x01010102) | ((t92Hi >>> 1) & 0x7f7f7f7f))), t821 = ((p.side ^ WHITE) | PAWN) << 1, ((t819 & p.bb[t821]) | (t820 & p.bb[t821 | 1])) !== 0);
  let any: boolean = false;
  const t822: number = p.side << 1;
  const t823 = stuckPawns(p), t824 = high;
  let ownLo: number = p.bb[t822] & ~t823;
  let ownHi: number = p.bb[t822 | 1] & ~t824;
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
  let t833: number, t834: number, t829: number, t830: number, t93Lo: number, t93Hi: number, t831: number;
  let t832: number, t94Lo: number, t94Hi: number, t835: number;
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
  const checked = c.checks > 0 && ((p.side === WHITE ? (t829 = (p.side | KING) << 1, t830 = p.bb[t829], t93Lo = t830 << 8, t93Hi = (p.bb[t829 | 1] << 8) | (t830 >>> 24), t833 = ((t93Lo << 1) & -0x01010102) | ((t93Lo >>> 1) & 0x7f7f7f7f), t834 = ((t93Hi << 1) & -0x01010102) | ((t93Hi >>> 1) & 0x7f7f7f7f)) : (t831 = (p.side | KING) << 1, t832 = p.bb[t831 | 1], t94Lo = (p.bb[t831] >>> 8) | (t832 << 24), t94Hi = t832 >>> 8, t833 = ((t94Lo << 1) & -0x01010102) | ((t94Lo >>> 1) & 0x7f7f7f7f), t834 = ((t94Hi << 1) & -0x01010102) | ((t94Hi >>> 1) & 0x7f7f7f7f))), t835 = ((p.side ^ WHITE) | PAWN) << 1, ((t833 & p.bb[t835]) | (t834 & p.bb[t835 | 1])) !== 0);
  let any: boolean = false;
  const t836: number = p.side << 1;
  const t837 = stuckPawns(p), t838 = high;
  let ownLo: number = p.bb[t836] & ~t837;
  let ownHi: number = p.bb[t836 | 1] & ~t838;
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
  const t95: PositionSet = s.ruleDead;
  const t843: number = setFind(t95, s.code, 0) << 1;
  const t844: number = t95.slots[t843 | 1];
  if (((t95.slots[t843] >>> 16) | (t844 << 16)) === t95.generation) {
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
  let t96: PositionSet, t847: number, t848: number, t858: number, t859: number, t861: number, t862: number;
  const p = s.rulePosition;
  writeCode(p, s.code, 0);
  if (s.useDrawn && (t96 = s.drawn, t847 = setFind(t96, s.code, 0) << 1, t848 = t96.slots[t847 | 1], ((t96.slots[t847] >>> 16) | (t848 << 16)) === t96.generation)) {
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
  const t849: number = p.side << 1;
  const t850 = stuckPawns(p), t851 = high;
  let ownLo: number = p.bb[t849] & ~t850;
  let ownHi: number = p.bb[t849 | 1] & ~t851;
  const t852: number = (p.side ^ WHITE) << 1;
  const enemiesLo = p.bb[t852];
  const enemiesHi = p.bb[t852 | 1];
  while ((ownLo | ownHi) !== 0) {
    const from = lsb(ownLo, ownHi);
    if (ownLo !== 0) ownLo &= ownLo - 1; else ownHi &= ownHi - 1;
    s.ruleFrom[n] = from;
    const t853: number = n << 1;
    const t854 = targetsOf(p, from, c), t855 = high;
    s.ruleTargets[t853] = t854;
    s.ruleTargets[t853 | 1] = t855;
    n++;
  }
  for (let i = 16 * ply; i < n; i++) {
    const from = s.ruleFrom[i];
    const kind = p.board[from] & 7;
    if (kind === PAWN) {
      const t856: number = i << 1;
      t858 = s.ruleTargets[t856];
      t859 = s.ruleTargets[t856 | 1];
    } else {
      const t857: number = i << 1;
      t858 = s.ruleTargets[t857] & enemiesLo;
      t859 = s.ruleTargets[t857 | 1] & enemiesHi;
    }
    let targetsLo: number = t858;
    let targetsHi: number = t859;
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
      t861 = 0;
      t862 = 0;
    } else {
      const t860: number = i << 1;
      t861 = s.ruleTargets[t860] & ~enemiesLo;
      t862 = s.ruleTargets[t860 | 1] & ~enemiesHi;
    }
    let targetsLo: number = t861;
    let targetsHi: number = t862;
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
    const t863: number = before << 1;
    p.bb[t863] ^= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t863 | 1] ^= (1 << sq) & -(sq >> 5);
    const t864: number = (before & WHITE) << 1;
    p.bb[t864] ^= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t864 | 1] ^= (1 << sq) & -(sq >> 5);
  }
  if (man !== 0) {
    const t865: number = man << 1;
    p.bb[t865] |= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t865 | 1] |= (1 << sq) & -(sq >> 5);
    const t866: number = (man & WHITE) << 1;
    p.bb[t866] |= (1 << sq) & ((sq >> 5) - 1);
    p.bb[t866 | 1] |= (1 << sq) & -(sq >> 5);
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
    const t867: number = (us | PAWN) << 1;
    const pawns = count(p.bb[t867], p.bb[t867 | 1]);
    const t868: number = (us | BISHOP) << 1;
    const bishopsLo = p.bb[t868];
    const bishopsHi = p.bb[t868 | 1];
    const t869: number = (us | QUEEN) << 1;
    const t97: number = count(p.bb[t869], p.bb[t869 | 1]);
    const t870: number = (us | ROOK) << 1;
    const t98: number = count(p.bb[t870], p.bb[t870 | 1]);
    const t871: number = (us | KNIGHT) << 1;
    const t99: number = count(p.bb[t871], p.bb[t871 | 1]);
    const t100: number = count(bishopsLo & -0x55aa55ab, bishopsHi & -0x55aa55ab);
    const t101: number = count(bishopsLo & 0x55aa55aa, bishopsHi & 0x55aa55aa);
    const extra = (t97 > 1 ? t97 - 1 : 0) + (t98 > 2 ? t98 - 2 : 0) + (t99 > 2 ? t99 - 2 : 0) + (t100 > 1 ? t100 - 1 : 0) + (t101 > 1 ? t101 - 1 : 0);
    if (pawns > 8) {
      return PAWNS;
    }
    const t872: number = us << 1;
    if (count(p.bb[t872], p.bb[t872 | 1]) > 16) {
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
      const t873: number = (us | PAWN) << 1;
      const n = count(p.bb[t873] & pawnFileLo, p.bb[t873 | 1] & pawnFileHi);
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
    const t874: number = (us ^ WHITE) << 1;
    if (MATERIAL_PROBLEM_FEWEST[8] > 16 - count(p.bb[t874], p.bb[t874 | 1])) {
      return CAPTURES;
    }
  }
  return READ;
}

// The men that check the king on `king`, of colour by.
function checkers(p: Position, king: number, by: number): number {
  let t878: number, t879: number;
  const occLo = p.bb[16] | p.bb[0];
  const occHi = p.bb[17] | p.bb[1];
  const t875: number = (by | QUEEN) << 1;
  const queensLo = p.bb[t875];
  const queensHi = p.bb[t875 | 1];
  if (by === WHITE) {
    const t876: number = king << 1;
    t878 = blackPawnFrom[t876];
    t879 = blackPawnFrom[t876 | 1];
  } else {
    const t877: number = king << 1;
    t878 = whitePawnFrom[t877];
    t879 = whitePawnFrom[t877 | 1];
  }
  const t880: number = (by | PAWN) << 1;
  const t881: number = king << 1;
  const t882: number = (by | KNIGHT) << 1;
  const t883: number = rookAt(king, occLo, occHi);
  const t884: number = (by | ROOK) << 1;
  const t885: number = bishopAt(king, occLo, occHi);
  const t886: number = (by | BISHOP) << 1;
  high = (t879 & p.bb[t880 | 1]) | (knightFrom[t881 | 1] & p.bb[t882 | 1]) | (sliderFrom[t883 + 1] & (p.bb[t884 | 1] | queensHi)) | (sliderFrom[t885 + 1] & (p.bb[t886 | 1] | queensHi));
  return (t878 & p.bb[t880]) | (knightFrom[t881] & p.bb[t882]) | (sliderFrom[t883] & (p.bb[t884] | queensLo)) | (sliderFrom[t885] & (p.bb[t886] | queensLo));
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
    const t887: number = ((king << 6) | lsb(restLo, restHi)) << 1;
    if (((between[t887] & filledLo) | (between[t887 | 1] & filledHi)) === 0) {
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
  let t893: number, t895: number, t896: number;
  const side = p.side;
  const mover = side ^ WHITE;
  const t888: number = (side | KING) << 1;
  const king = lsb(p.bb[t888], p.bb[t888 | 1]);
  const white = mover === WHITE;
  const up = white ? 8 : -8;
  const first = white ? 0 : 7;
  if (enPassant !== NO_SQUARE) {
    return safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0);
  }
  const checkingLo = checkers(p, king, mover), checkingHi = high;
  const t891: number = mover << 1;
  let allLo: number = p.bb[t891];
  let allHi: number = p.bb[t891 | 1];
  const emptyLo = ~(p.bb[16] | p.bb[0]);
  const emptyHi = ~(p.bb[17] | p.bb[1]);
  // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  // pawn that promoted: each only if one is missing
  const t892: number = side << 1;
  const missing = count(p.bb[t892], p.bb[t892 | 1]) < 16;
  const passant = missing && (t893 = (side | PAWN) << 1, count(p.bb[t893], p.bb[t893 | 1]) < 8);
  const t894: number = (mover | PAWN) << 1;
  const promoted = count(p.bb[t894], p.bb[t894 | 1]) < 8;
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
      if (free && kind === PAWN && rank === 3 && (t895 = one - up, ((emptyLo & (1 << t895) & ((t895 >> 5) - 1)) | (emptyHi & (1 << t895) & -(t895 >> 5))) !== 0) && (t896 = one - up, answersAll(king, checkingLo, checkingHi, s, (1 << t896) & ((t896 >> 5) - 1), (1 << t896) & -(t896 >> 5))) && safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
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
    const t897: number = s << 1;   // a piece's move
    let fromLo: number = kingFrom[t897];
    let fromHi: number = kingFrom[t897 | 1];
    if (kind === KNIGHT) {
      const t898: number = s << 1;
      fromLo = knightFrom[t898];
      fromHi = knightFrom[t898 | 1];
    }
    if (kind === BISHOP) {
      const t899: number = bishopAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t899];
      fromHi = sliderFrom[t899 + 1];
    }
    if (kind === ROOK) {
      const t900: number = rookAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t900];
      fromHi = sliderFrom[t900 + 1];
    }
    if (kind === QUEEN) {
      const t901: number = rookAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      const t902: number = bishopAt(s, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1]);
      fromLo = sliderFrom[t901] | sliderFrom[t902];
      fromHi = sliderFrom[t901 + 1] | sliderFrom[t902 + 1];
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
  let t907: number;
  let kingFile: number = -1;
  READ_CASTLING_ROOK_FILES[0] = -1;
  READ_CASTLING_ROOK_FILES[1] = -1;
  p.castling = 0;
  for (let i = from; i < to; i++) {
    const letter = text[i] | 32;
    const white = letter !== text[i];
    const us = white ? WHITE : BLACK;
    const first = white ? 0 : 56;
    const t903: number = (us | KING) << 1;
    const king = lsb(p.bb[t903], p.bb[t903 | 1]) - first;
    let file: number = -1;
    if (text[i] === 45 || king < 0 || king > 7) {
      continue;
    }
    const t904: number = (us | ROOK) << 1;
    const rooksLo = p.bb[t904];
    const rooksHi = p.bb[t904 | 1];
    if (letter === 107) {
      for (let f = king + 1; f < 8; f++) {
        const t905: number = first + f;
        if (((rooksLo & (1 << t905) & ((t905 >> 5) - 1)) | (rooksHi & (1 << t905) & -(t905 >> 5))) !== 0) {
          file = f;
        }
      }
    } else if (letter === 113) {
      for (let f = king - 1; f >= 0; f--) {
        const t906: number = first + f;
        if (((rooksLo & (1 << t906) & ((t906 >> 5) - 1)) | (rooksHi & (1 << t906) & -(t906 >> 5))) !== 0) {
          file = f;
        }
      }
    } else if (letter >= 97 && letter <= 104 && (t907 = first + letter - 97, ((rooksLo & (1 << t907) & ((t907 >> 5) - 1)) | (rooksHi & (1 << t907) & -(t907 >> 5))) !== 0)) {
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
    const t908: number = k << 1;
    p.bb[t908] = 0;
    p.bb[t908 | 1] = 0;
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
  const t909: number = ((p.side ^ WHITE) | KING) << 1;
  if (attackedBy(p, lsb(p.bb[t909], p.bb[t909 | 1]), p.side, p.bb[16] | p.bb[0], p.bb[17] | p.bb[1])) {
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

// The positions before this one that need to come only once more for the game to end.
function findDrawn(g: Game, repetition: number): void {
  let t920: number, t921: number, t922: number, t923: number, t924: number, t925: number;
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
      const t102: Int32Array = g.history;
      const t103: number = WORDS * i;
      const t918: number = t103 << 1;
      const t104: number = WORDS * j;
      const t919: number = t104 << 1;
      if (t102[t918] === t102[t919] && t102[t918 | 1] === t102[t919 | 1] && (t920 = (t103 + 1) << 1, t921 = (t104 + 1) << 1, t102[t920] === t102[t921] && t102[t920 | 1] === t102[t921 | 1]) && (t922 = (t103 + 2) << 1, t923 = (t104 + 2) << 1, t102[t922] === t102[t923] && t102[t922 | 1] === t102[t923 | 1]) && (t924 = (t103 + 3) << 1, t925 = (t104 + 3) << 1, t102[t924] === t102[t925] && t102[t924 | 1] === t102[t925 | 1])) {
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
  let t930: number, t931: number;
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
    const t926: number = (p.side | KING) << 1;
    const t927: number = p.bb[t926];
    const t105Lo: number = t927 << 8;
    const t105Hi: number = (p.bb[t926 | 1] << 8) | (t927 >>> 24);
    t930 = ((t105Lo << 1) & -0x01010102) | ((t105Lo >>> 1) & 0x7f7f7f7f);
    t931 = ((t105Hi << 1) & -0x01010102) | ((t105Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t928: number = (p.side | KING) << 1;
    const t929: number = p.bb[t928 | 1];
    const t106Lo: number = (p.bb[t928] >>> 8) | (t929 << 24);
    const t106Hi: number = t929 >>> 8;
    t930 = ((t106Lo << 1) & -0x01010102) | ((t106Lo >>> 1) & 0x7f7f7f7f);
    t931 = ((t106Hi << 1) & -0x01010102) | ((t106Hi >>> 1) & 0x7f7f7f7f);
  }
  const t932: number = ((p.side ^ WHITE) | PAWN) << 1;
  g.checkBefore = ((t930 & p.bb[t932]) | (t931 & p.bb[t932 | 1])) !== 0;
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
  let t940: number, t941: number, t942: number, t943: number, t944: number, t945: number;
  const p = g.position;
  if (g.result !== ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
    return false;
  }
  const t933: number = p.side << 1;
  if (((p.bb[t933] & (1 << from) & ((from >> 5) - 1)) | (p.bb[t933 | 1] & (1 << from) & -(from >> 5))) === 0) {
    return false;
  }
  look(p, GAME_PLAY_C);
  const t934 = targetsOf(p, from, GAME_PLAY_C), t935 = high;
  if (((t934 & (1 << to) & ((to >> 5) - 1)) | (t935 & (1 << to) & -(to >> 5))) === 0) {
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
      const t936: number = (i - WORDS) << 1;
      const t937: number = i << 1;
      g.history[t936] = g.history[t937];
      g.history[t936 | 1] = g.history[t937 | 1];
    }
    g.length--;
  }
  const now = WORDS * g.length;
  writeCode(p, g.history, now);
  g.length++;
  g.repetitions = 1;
  for (let i = now - 2 * WORDS; i >= 0; i -= 8) {
    const t107: Int32Array = g.history;
    const t938: number = i << 1;
    const t939: number = now << 1;
    if (t107[t938] === t107[t939] && t107[t938 | 1] === t107[t939 | 1] && (t940 = (i + 1) << 1, t941 = (now + 1) << 1, t107[t940] === t107[t941] && t107[t940 | 1] === t107[t941 | 1]) && (t942 = (i + 2) << 1, t943 = (now + 2) << 1, t107[t942] === t107[t943] && t107[t942 | 1] === t107[t943 | 1]) && (t944 = (i + 3) << 1, t945 = (now + 3) << 1, t107[t944] === t107[t945] && t107[t944 | 1] === t107[t945 | 1])) {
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
