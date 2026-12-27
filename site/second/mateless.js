// mateless.js is built from src/ by tools/build.js: edit the sources there, then run
// node tools/build.js (and node tools/embed-engine.js for the page).
/*!
 * Mateless — can this side still mate? Static proofs and a short search for FIDE's dead position
 * (5.2.2), flag fall (6.9) and resignation (5.1.2).
 *
 * After every move Mateless climbs a ladder for each side: the material test, the lock detector,
 * then a short helpmate search of 3 plies and 10 nodes (the Domino search). A side proven unable
 * to mate keeps that flag for the rest of the game; a flag fall is judged from the flags, with
 * nothing to compute. It never declares a draw where a mate is possible: it acts only on a proof,
 * and what it cannot prove it leaves to a complete solver.
 *
 * Two versions in one: the first is the fast layer (the lock detector of lock/ and of the
 * scalachess patch); the second adds rules that see more, each run only when its own situation is
 * on the board: open pawn pairs and boxed knights, rooks and queens in the lock detector, and, where
 * the Domino search fails without finding a mate, the stuck mater move by move and a second tier
 * of the search (9 plies, 5,000 nodes). Not complete either: wider, with completeness as its goal.
 *
 * The source is in layers, one ES module each (src/); tools/build.js joins them into mateless.js,
 * one dependency-free file. Mateless itself, what this library adds:
 *   material.js   rung 1: the material test
 *   lock-core.js  rung 2: the lock detector itself, on bitboards
 *   lock.js       when to ask it, its certificates, and the two static tests together
 *   domino.js     rung 3: the Domino search
 *   clock.js      the search under a move rule, bounded by the clock (the second version)
 *   ladder.js     when each rung is asked (rung 4, the further tiers, too), and the two flags a game keeps
 * Around it, so that it runs on its own:
 *   board.js      a reference board: bitboards, magic bitboards, legal moves, FEN (standard
 *                 techniques; a platform may keep its own board)
 *   fen.js        reading a FEN into a position some game can reach: it puts right what can be
 *                 read only one way and refuses what no game reaches (the outer layer; the
 *                 rungs never call it)
 *   game.js       a reference game: results, repetitions, the 75-move rule, fivefold repetition
 *
 * What Mateless needs from a board (each layer's imports say it exactly):
 *   material test, lock detector   the piece sets and the en passant square; no move generation
 *   Domino search                  legal moves, made and taken back in place, an exact code of a
 *                                  position, and "is there a legal move?"
 *   flags                          the halfmove clock and the en passant square, which say when
 *                                  the static tests can have changed
 * By default no rule of the move counters (50 or 75 moves, repetitions) takes part in a proof: those
 * rules only cut lines short, so leaving them out can cost a proof but never make a false one. On
 * request (moveRule 150 or 100) the second version searches again, under the 75- or the 50-move
 * rule, the sides it leaves unproven where the rule can end a line (clock.js, ladder.js); a game
 * under such a rule ends at it (game.js).
 *
 * Notes on porting. The engine keeps module state that every call shares: the lock detector's
 * census and the sets its mating net reads (lock.js), the shared move-generation context
 * (SHARED_CONTEXT, with TARGETS, board.js) and the shared Domino search (ladder.js).
 * JavaScript runs one call at a time, so that is safe here; a port to a language with threads
 * (Scala on the JVM, for one) must give each thread, or each game, its own copies. Nothing else
 * is shared: a Game holds its own history and flags.
 *
 * Works as a classic <script> (it defines globalThis.Mateless) and as a Node module; the sources
 * are ES modules (import from src/index.js).
 * MIT License, © 2026 Cüneyt İnan. https://github.com/cuneytinan/Mateless
 */
(function (root, factory) {
  'use strict';
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.Mateless = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
'use strict';

/* ═══ Mateless · board.js — the reference board ═════════════════════════════════════════════

   Everything Mateless stands on and nothing it adds: pieces, bitboards, magic bitboards, legal
   move generation, moves made and taken back in place, the exact code of a position, FEN. These
   are standard techniques (the Chess Programming Wiki describes each); a platform with a board of
   its own keeps it, and gives each Mateless layer what that layer imports from here.

   Each part uses the fastest method known for it:
     board          a 64-square mailbox plus bitboards held as two 32-bit words, which
                    JavaScript computes on in its integer fast path;
     sliders        magic bitboards: the attacks of a rook or bishop (a queen is both) are one
                    table lookup, indexed by a multiply of each 32-bit half of the occupancy;
     legality       legal moves are generated directly from the checking pieces and the pinned
                    pieces, so no move has to be played and taken back to test it; only
                    en passant and castling are tested by computing the position after them;
     king moves     the squares the enemy attacks are computed once, as whole sets;
     moves          made and unmade in place, with an undo stack;
     mate/stalemate "is there a legal move?" stops at the first one: out of check a pawn's push,
                    a knight's step or a slider's ray first, then the king, then the rest;
     en passant     the square is kept only when a legal capture onto it exists, tested only
                    after a double step and only for the pawns beside it;
     50/75 moves    the halfmove clock, kept with every move and restored with every take-back;
     identity       an exact 9-word code of a position, and a 32-bit hash of it. */

// ═══════════════════════════════════════════════════════════════════════════════════════
// 1. Pieces, colours, squares
// ═══════════════════════════════════════════════════════════════════════════════════════

/* A piece is colour | type: black pieces are 1..6, white
   pieces 9..14, and 0 is an empty square. Codes 0 and 8 are no piece; the bitboard arrays use
   those two slots for all black and all white pieces. */
const BLACK = 0;
const WHITE = 8;
const PAWN = 1, KING = 2, QUEEN = 3, KNIGHT = 4, ROOK = 5, BISHOP = 6;

/** The order in which the search tries the four promotions. */
const PROMOTION_ORDER = Object.freeze([QUEEN, ROOK, BISHOP, KNIGHT]);

/** Index = piece code; ' ' marks codes that are no piece. */
const PIECE_LETTERS = ' pkqnrb  PKQNRB';

const NO_SQUARE = -1;

/* Squares: a1 = 0, b1 = 1, …, h1 = 7, a2 = 8, …, h8 = 63. */
const fileOf = sq => sq & 7;
const rankOf = sq => sq >> 3;
const squareName = sq => 'abcdefgh'[sq & 7] + ((sq >> 3) + 1);
function parseSquare(text) {
  return /^[a-h][1-8]$/.test(text) ? (text.charCodeAt(0) - 97) + 8 * (text.charCodeAt(1) - 49) : NO_SQUARE;
}
const colorOf = piece => piece & WHITE;
const typeOf = piece => piece & 7;
const opponent = color => color ^ WHITE;

/** Thrown when the engine meets a state it must never be in. It never fails silently. */
class EngineError extends Error {}
function fail(message) { throw new EngineError(message); }

// ═══════════════════════════════════════════════════════════════════════════════════════
// 2. Bitboards as two 32-bit words
// ═══════════════════════════════════════════════════════════════════════════════════════

/* A set of squares is held in two int32 words: lo for squares 0..31 (ranks 1-4) and hi for
   squares 32..63 (ranks 5-8). Bitwise operators in JavaScript work on exactly 32 bits, so a
   set is always handled as such a pair. Words are only compared with 0 or with each other,
   so their sign never matters.

   Moving a set east or west never carries a bit from one word to the other: the bit would
   land on a file the file masks clear anyway. Only vertical shifts carry bits between the
   words; a bit shifted past the 8th or 1st rank falls off the board. */
const NOT_FILE_A = ~0x01010101;
const NOT_FILE_H = ~(0x80808080 | 0);
const NOT_FILE_AB = ~0x03030303;
const NOT_FILE_GH = ~(0xc0c0c0c0 | 0);
const RANK_1 = 0x000000ff;            // in the lo word
const RANK_8 = 0xff000000 | 0;        // in the hi word
const DARK_SQUARES = 0xaa55aa55 | 0;  // the same pattern in both words; a1 is dark

/** The single-square sets: SQ_LO[sq] | SQ_HI[sq] is the bit of sq, one of the two is 0. */
const SQ_LO = new Int32Array(64), SQ_HI = new Int32Array(64);
for (let sq = 0; sq < 64; sq++) { if (sq < 32) SQ_LO[sq] = 1 << sq; else SQ_HI[sq] = 1 << (sq - 32); }

/** Both horizontal neighbours of every square of one word. */
const sideways = w => ((w << 1) & NOT_FILE_A) | ((w >>> 1) & NOT_FILE_H);
/** Two files east and west of every square of one word. */
const sideways2 = w => ((w << 2) & NOT_FILE_AB) | ((w >>> 2) & NOT_FILE_GH);
/** One rank up / down: each returns one word of the shifted set. */
const northLo = lo => lo << 8;
const northHi = (lo, hi) => (hi << 8) | (lo >>> 24);
const southLo = (lo, hi) => (lo >>> 8) | (hi << 24);
const southHi = hi => hi >>> 8;
/** Every square of the set together with its eight neighbours (the king's zone). */
function zoneLo(lo, hi) { const v = lo | (lo << 8) | (lo >>> 8) | (hi << 24); return v | sideways(v); }
function zoneHi(lo, hi) { const v = hi | (hi << 8) | (lo >>> 24) | (hi >>> 8); return v | sideways(v); }
/** The four diagonal neighbours of every square of the set. */
const diagonalLo = (lo, hi) => sideways((lo << 8) | (lo >>> 8) | (hi << 24));
const diagonalHi = (lo, hi) => sideways((hi << 8) | (lo >>> 24) | (hi >>> 8));

/** Index of the lowest set bit of a non-zero word. */
const lowestBit = w => 31 - Math.clz32(w & -w);
function popcount(w) {
  w -= (w >>> 1) & 0x55555555;
  w = (w & 0x33333333) + ((w >>> 2) & 0x33333333);
  return Math.imul((w + (w >>> 4)) & 0x0f0f0f0f, 0x01010101) >>> 24;
}
/** Does the set have exactly one square? */
const isSingle = (lo, hi) => (lo ? hi === 0 && (lo & (lo - 1)) === 0 : hi !== 0 && (hi & (hi - 1)) === 0);
/** The lowest square of a non-empty set. */
const firstSquare = (lo, hi) => (lo ? lowestBit(lo) : 32 + lowestBit(hi));

/* Step tables: for each square, the set of squares one step away. Stored flat:
   table[2 * sq] is the lo word, table[2 * sq + 1] the hi word. */
function stepTable(steps) {
  const table = new Int32Array(128);
  for (let sq = 0; sq < 64; sq++) {
    for (const [df, dr] of steps) {
      const f = fileOf(sq) + df, r = rankOf(sq) + dr;
      if (f < 0 || f > 7 || r < 0 || r > 7) continue;
      const to = 8 * r + f;
      table[2 * sq] |= SQ_LO[to];
      table[2 * sq + 1] |= SQ_HI[to];
    }
  }
  return table;
}
const KNIGHT_STEPS = stepTable([[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]]);
const KING_STEPS = stepTable([[1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1]]);
/** The squares a pawn of each colour attacks from each square. */
const WHITE_PAWN_ATTACKS = stepTable([[-1, 1], [1, 1]]);
const BLACK_PAWN_ATTACKS = stepTable([[-1, -1], [1, -1]]);

/** BETWEEN[2 * (64 * a + b)] (and + 1): the squares strictly between a and b when they share a
    rank, file or diagonal; empty otherwise. LINE: the whole line through a and b, edge to edge. */
const BETWEEN = new Int32Array(64 * 64 * 2), LINE = new Int32Array(64 * 64 * 2);
for (let a = 0; a < 64; a++) {
  for (let b = 0; b < 64; b++) {
    const df = fileOf(b) - fileOf(a), dr = rankOf(b) - rankOf(a);
    if (a === b || (df && dr && Math.abs(df) !== Math.abs(dr))) continue;
    const sf = Math.sign(df), sr = Math.sign(dr), i = 2 * (64 * a + b);
    for (let f = fileOf(a) + sf, r = rankOf(a) + sr; f !== fileOf(b) || r !== rankOf(b); f += sf, r += sr) {
      BETWEEN[i] |= SQ_LO[8 * r + f];
      BETWEEN[i + 1] |= SQ_HI[8 * r + f];
    }
    for (const s of [1, -1])
      for (let f = fileOf(a), r = rankOf(a); f >= 0 && f < 8 && r >= 0 && r < 8; f += s * sf, r += s * sr) {
        LINE[i] |= SQ_LO[8 * r + f];
        LINE[i + 1] |= SQ_HI[8 * r + f];
      }
  }
}

/* ─── Magic bitboards for rooks and bishops ───────────────────────────────────────────

   The squares a rook (or bishop) attacks from sq depend only on which "relevant" squares are
   occupied: those on its rays, without the last square of each ray. For each square a magic
   pair (mLo, mHi) maps every occupancy of the relevant squares to a slot of that square's
   table:  index = (imul(occLo & maskLo, mLo) ^ imul(occHi & maskHi, mHi)) >>> (32 - bits).
   This is the 32-bit form of magic bitboards: two 32-bit multiplies instead of one 64-bit one.
   The numbers below were found by random search. The tables are built when the engine loads,
   and building them checks every occupancy: if two occupancies with different attacks met in
   one slot, the engine would refuse to load. */
const ROOK_MAGICS = Int32Array.from([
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
]);
const BISHOP_MAGICS = Int32Array.from([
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
]);

/* The rays of the eight directions on an empty board, used to build the magic tables:
   RAY_LO[64 * d + sq]. Directions 0-3 run towards higher squares (E, N, NE, NW), 4-7 towards
   lower ones (W, S, SW, SE), so the nearest blocker is the lowest or the highest bit. */
const DIRECTIONS = [1, 0, 0, 1, 1, 1, -1, 1, -1, 0, 0, -1, -1, -1, 1, -1];
const RAY_LO = new Int32Array(8 * 64), RAY_HI = new Int32Array(8 * 64);
for (let d = 0; d < 8; d++)
  for (let sq = 0; sq < 64; sq++)
    for (let f = fileOf(sq) + DIRECTIONS[2 * d], r = rankOf(sq) + DIRECTIONS[2 * d + 1]; f >= 0 && f < 8 && r >= 0 && r < 8;
         f += DIRECTIONS[2 * d], r += DIRECTIONS[2 * d + 1]) {
      RAY_LO[64 * d + sq] |= SQ_LO[8 * r + f];
      RAY_HI[64 * d + sq] |= SQ_HI[8 * r + f];
    }

function buildSliderTable(directions, magics, name) {
  const maskLo = new Int32Array(64), maskHi = new Int32Array(64);
  const magicLo = new Int32Array(64), magicHi = new Int32Array(64);
  const shift = new Int32Array(64), base = new Int32Array(64);
  let total = 0;
  for (let sq = 0; sq < 64; sq++) { base[sq] = total; total += 1 << magics[3 * sq + 2]; }
  const attackLo = new Int32Array(total), attackHi = new Int32Array(total), filled = new Uint8Array(total);
  // Per direction, every occupancy of its ray's relevant squares with the attacks it leaves:
  // a ray's attacks depend only on its own squares, so a whole occupancy is one entry per ray.
  const parts = directions.map(() => ({ count: 0, oLo: new Int32Array(64), oHi: new Int32Array(64), aLo: new Int32Array(64), aHi: new Int32Array(64) }));
  for (let sq = 0; sq < 64; sq++) {
    let mLo = 0, mHi = 0, relevantCount = 0;
    directions.forEach((d, k) => {
      const i = 64 * d + sq, part = parts[k];
      // the relevant squares of the ray: all but its last (edge) square
      let rLo = RAY_LO[i], rHi = RAY_HI[i];
      if (rLo | rHi) {
        const last = d < 4 ? (rHi ? 63 - Math.clz32(rHi) : 31 - Math.clz32(rLo)) : firstSquare(rLo, rHi);
        rLo &= ~SQ_LO[last]; rHi &= ~SQ_HI[last];
      }
      mLo |= rLo; mHi |= rHi; relevantCount += popcount(rLo) + popcount(rHi);
      // every subset of them, by the carry-rippler: next = (subset - mask) & mask, on 64 bits
      let oLo = 0, oHi = 0, n = 0;
      do {
        let aLo = RAY_LO[i], aHi = RAY_HI[i];
        const bLo = aLo & oLo, bHi = aHi & oHi;
        if (bLo | bHi) {   // cut the ray behind its nearest blocker
          const s = d < 4 ? firstSquare(bLo, bHi) : (bHi ? 63 - Math.clz32(bHi) : 31 - Math.clz32(bLo));
          aLo ^= RAY_LO[64 * d + s]; aHi ^= RAY_HI[64 * d + s];
        }
        part.oLo[n] = oLo; part.oHi[n] = oHi; part.aLo[n] = aLo; part.aHi[n] = aHi; n++;
        const tLo = ((oLo | ~rLo) >>> 0) + 1, carry = tLo > 0xffffffff ? 1 : 0;
        oLo = tLo & rLo;
        oHi = (((oHi | ~rHi) >>> 0) + carry) & rHi;
      } while (oLo | oHi);
      part.count = n;
    });
    const bits = magics[3 * sq + 2];
    if (bits < relevantCount || bits > 12) fail(name + ' magic for ' + squareName(sq) + ' has too few index bits');
    maskLo[sq] = mLo; maskHi[sq] = mHi;
    const mgLo = magicLo[sq] = magics[3 * sq], mgHi = magicHi[sq] = magics[3 * sq + 1];
    const sh = shift[sq] = 32 - bits, b0 = base[sq];
    const [p0, p1, p2, p3] = parts;
    for (let a = 0; a < p0.count; a++)
      for (let b = 0; b < p1.count; b++)
        for (let c = 0; c < p2.count; c++)
          for (let e = 0; e < p3.count; e++) {
            const oLo = p0.oLo[a] | p1.oLo[b] | p2.oLo[c] | p3.oLo[e], oHi = p0.oHi[a] | p1.oHi[b] | p2.oHi[c] | p3.oHi[e];
            const aLo = p0.aLo[a] | p1.aLo[b] | p2.aLo[c] | p3.aLo[e], aHi = p0.aHi[a] | p1.aHi[b] | p2.aHi[c] | p3.aHi[e];
            const index = b0 + ((Math.imul(oLo, mgLo) ^ Math.imul(oHi, mgHi)) >>> sh);
            if (filled[index]) {
              if (attackLo[index] !== aLo || attackHi[index] !== aHi) fail(name + ' magic for ' + squareName(sq) + ' collides');
            } else {
              filled[index] = 1; attackLo[index] = aLo; attackHi[index] = aHi;
            }
          }
  }
  return { maskLo, maskHi, magicLo, magicHi, shift, base, attackLo, attackHi };
}
const ROOK_TABLE = buildSliderTable([0, 1, 4, 5], ROOK_MAGICS, 'rook');           // E, N, W, S
const BISHOP_TABLE = buildSliderTable([2, 3, 6, 7], BISHOP_MAGICS, 'bishop');     // NE, NW, SW, SE

const R_MASK_LO = ROOK_TABLE.maskLo, R_MASK_HI = ROOK_TABLE.maskHi, R_MAGIC_LO = ROOK_TABLE.magicLo,
      R_MAGIC_HI = ROOK_TABLE.magicHi, R_SHIFT = ROOK_TABLE.shift, R_BASE = ROOK_TABLE.base;
const B_MASK_LO = BISHOP_TABLE.maskLo, B_MASK_HI = BISHOP_TABLE.maskHi, B_MAGIC_LO = BISHOP_TABLE.magicLo,
      B_MAGIC_HI = BISHOP_TABLE.magicHi, B_SHIFT = BISHOP_TABLE.shift, B_BASE = BISHOP_TABLE.base;
/** The rook attacks from sq are ROOK_LO[i], ROOK_HI[i] with i = rookIndex(sq, occupancy). */
const ROOK_LO = ROOK_TABLE.attackLo, ROOK_HI = ROOK_TABLE.attackHi;
const BISHOP_LO = BISHOP_TABLE.attackLo, BISHOP_HI = BISHOP_TABLE.attackHi;
function rookIndex(sq, occLo, occHi) {
  return R_BASE[sq] + ((Math.imul(occLo & R_MASK_LO[sq], R_MAGIC_LO[sq]) ^ Math.imul(occHi & R_MASK_HI[sq], R_MAGIC_HI[sq])) >>> R_SHIFT[sq]);
}
function bishopIndex(sq, occLo, occHi) {
  return B_BASE[sq] + ((Math.imul(occLo & B_MASK_LO[sq], B_MAGIC_LO[sq]) ^ Math.imul(occHi & B_MASK_HI[sq], B_MAGIC_HI[sq])) >>> B_SHIFT[sq]);
}
/** The attacks of a bishop or a rook from sq, the board occupied as (occLo, occHi), returned
    through rayLo / rayHi (the second version's stuck mater, ladder.js). */
let rayLo = 0, rayHi = 0;
function bishopRay(sq, occLo, occHi) { const b = bishopIndex(sq, occLo, occHi); rayLo = BISHOP_LO[b]; rayHi = BISHOP_HI[b]; }
function rookRay(sq, occLo, occHi) { const r = rookIndex(sq, occLo, occHi); rayLo = ROOK_LO[r]; rayHi = ROOK_HI[r]; }
/** The rays of a rook and a bishop on an empty board, used to find pinning pieces. */
const ROOK_EMPTY_LO = new Int32Array(64), ROOK_EMPTY_HI = new Int32Array(64);
const BISHOP_EMPTY_LO = new Int32Array(64), BISHOP_EMPTY_HI = new Int32Array(64);
for (let sq = 0; sq < 64; sq++) {
  const r = rookIndex(sq, 0, 0), b = bishopIndex(sq, 0, 0);
  ROOK_EMPTY_LO[sq] = ROOK_LO[r]; ROOK_EMPTY_HI[sq] = ROOK_HI[r];
  BISHOP_EMPTY_LO[sq] = BISHOP_LO[b]; BISHOP_EMPTY_HI[sq] = BISHOP_HI[b];
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 3. Castling files
// ═══════════════════════════════════════════════════════════════════════════════════════

/* Every game castles by Chess960 rules: the king moves onto its own rook, and ends on the g- or
   c-file with the rook beside it on the f- or d-file. Which files hold the castling king and
   rooks is fixed for the whole game by its starting arrangement, the skeleton: eight digits,
   one per file, where 3 marks the king, 1 the king-side rook, 2 the queen-side rook and 0
   anything else. Standard chess is "20003001".

   Castling rights are four bits: 1 White king-side, 2 White queen-side, 4 Black king-side,
   8 Black queen-side. rightsAt[sq] holds the rights that are lost for good when any piece
   leaves sq or lands on it: on the first rank the skeleton digit itself, on the eighth rank the
   digit shifted by two, elsewhere nothing. */
const STANDARD_SKELETON = '20003001';
class CastlingFiles {
  constructor(skeleton = STANDARD_SKELETON) {
    if (!/^[0-3]{8}$/.test(skeleton)) fail('invalid castling skeleton: ' + skeleton);
    this.skeleton = skeleton;
    this.rightsAt = new Uint8Array(64);
    for (let file = 0; file < 8; file++) {
      this.rightsAt[file] = +skeleton[file];
      this.rightsAt[56 + file] = +skeleton[file] << 2;
    }
  }
  get isStandard() { return this.skeleton === STANDARD_SKELETON; }
}
const STANDARD_FILES = new CastlingFiles();
/** The castling files of a FEN: the king's file and the rooks' (-1: no right on that side). They never change, so every
    position with the same ones shares them. */
const KNOWN_FILES = new Array(8 * 81).fill(null);
KNOWN_FILES[4 * 81 + 9 * 8 + 1] = STANDARD_FILES;
function castlingFilesOf(king, kingRook, queenRook) {
  const i = 81 * king + 9 * (kingRook + 1) + queenRook + 1;
  if (KNOWN_FILES[i] === null) {
    const digits = [0, 0, 0, 0, 0, 0, 0, 0];
    digits[king] = 3;
    if (kingRook >= 0) digits[kingRook] = 1;
    if (queenRook >= 0) digits[queenRook] = 2;
    KNOWN_FILES[i] = new CastlingFiles(digits.join(''));
  }
  return KNOWN_FILES[i];
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 4. Position
// ═══════════════════════════════════════════════════════════════════════════════════════

/* One undo record: the move, the piece that moved, the piece it captured, the castling rights
   and en passant square before it; the halfmove clock is kept beside, in a Float64Array. */
const UNDO_STRIDE = 5;
const NO_UNDO = new Int32Array(0), NO_UNDO_HALFMOVE = new Float64Array(0);

class Position {
  constructor(castlingFiles = STANDARD_FILES) {
    /** The piece on each square, 0 when empty. */
    this.board = new Uint8Array(64);
    /** Bitboard words by piece code: lo[piece] / hi[piece] hold the squares of that piece;
        lo[BLACK] = lo[0] all black pieces, lo[WHITE] = lo[8] all white pieces. */
    this.lo = new Int32Array(16);
    this.hi = new Int32Array(16);
    /** WHITE or BLACK: the side to move. */
    this.side = WHITE;
    /** Castling rights, see CastlingFiles. */
    this.castling = 0;
    /** The en passant square, kept only while a legal capture onto it exists. */
    this.ep = NO_SQUARE;
    /** Half-moves since the last capture or pawn move. */
    this.halfmove = 0;
    this.castlingFiles = castlingFiles;
    /** The undo stack of moves made in place; it is allocated by the first move and grows as
        needed. */
    this.undo = NO_UNDO;
    this.undoHalfmove = NO_UNDO_HALFMOVE;
    this.undoTop = 0;
  }

  /** Copies the position (not its undo stack, which starts empty). */
  copyFrom(other) {
    this.board.set(other.board);
    this.lo.set(other.lo);
    this.hi.set(other.hi);
    this.side = other.side;
    this.castling = other.castling;
    this.ep = other.ep;
    this.halfmove = other.halfmove;
    this.castlingFiles = other.castlingFiles;
    this.undoTop = 0;
    return this;
  }

  clone() { return new Position(this.castlingFiles).copyFrom(this); }

  put(sq, piece) {
    if (this.board[sq]) fail('put: square ' + squareName(sq) + ' is occupied');
    if (!PIECE_LETTERS[piece] || PIECE_LETTERS[piece] === ' ') fail('put: no piece has code ' + piece);
    this.board[sq] = piece;
    this.lo[piece] |= SQ_LO[sq]; this.hi[piece] |= SQ_HI[sq];
    this.lo[piece & WHITE] |= SQ_LO[sq]; this.hi[piece & WHITE] |= SQ_HI[sq];
  }

  remove(sq) {
    const piece = this.board[sq];
    if (!piece) fail('remove: square ' + squareName(sq) + ' is empty');
    this.board[sq] = 0;
    this.lo[piece] &= ~SQ_LO[sq]; this.hi[piece] &= ~SQ_HI[sq];
    this.lo[piece & WHITE] &= ~SQ_LO[sq]; this.hi[piece & WHITE] &= ~SQ_HI[sq];
  }

  /** Puts a man (or 0) on a square and returns the one that stood there. */
  replace(sq, piece) {
    const before = this.board[sq], lo = this.lo, hi = this.hi, bLo = SQ_LO[sq], bHi = SQ_HI[sq];
    if (before) { lo[before] &= ~bLo; hi[before] &= ~bHi; lo[before & WHITE] &= ~bLo; hi[before & WHITE] &= ~bHi; }
    if (piece) { lo[piece] |= bLo; hi[piece] |= bHi; lo[piece & WHITE] |= bLo; hi[piece & WHITE] |= bHi; }
    this.board[sq] = piece;
    return before;
  }

  /** The square of the king of `color`. */
  kingSquare(color) {
    const lo = this.lo[color | KING];
    if (lo) return lowestBit(lo);
    const hi = this.hi[color | KING];
    if (hi) return 32 + lowestBit(hi);
    return fail('no ' + (color === WHITE ? 'white' : 'black') + ' king on the board');
  }
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 5. Attacks
// ═══════════════════════════════════════════════════════════════════════════════════════

/** Is `sq` attacked by a piece of colour `by`, with the board occupied as (occLo, occHi)? The
    occupancy can differ from the board's: a king's move is tested with the king lifted off. */
function attackedBy(pos, sq, by, occLo, occHi) {
  const lo = pos.lo, hi = pos.hi, i = 2 * sq;
  // A pawn of `by` attacks sq from the squares a pawn of the other colour on sq would attack.
  const pawnFrom = by === WHITE ? BLACK_PAWN_ATTACKS : WHITE_PAWN_ATTACKS;
  if ((pawnFrom[i] & lo[by | PAWN]) | (pawnFrom[i + 1] & hi[by | PAWN])) return true;
  if ((KNIGHT_STEPS[i] & lo[by | KNIGHT]) | (KNIGHT_STEPS[i + 1] & hi[by | KNIGHT])) return true;
  if ((KING_STEPS[i] & lo[by | KING]) | (KING_STEPS[i + 1] & hi[by | KING])) return true;
  const qLo = lo[by | QUEEN], qHi = hi[by | QUEEN];
  const rLo = lo[by | ROOK] | qLo, rHi = hi[by | ROOK] | qHi;
  if (rLo | rHi) {
    const r = rookIndex(sq, occLo, occHi);
    if ((ROOK_LO[r] & rLo) | (ROOK_HI[r] & rHi)) return true;
  }
  const bLo = lo[by | BISHOP] | qLo, bHi = hi[by | BISHOP] | qHi;
  if (bLo | bHi) {
    const b = bishopIndex(sq, occLo, occHi);
    if ((BISHOP_LO[b] & bLo) | (BISHOP_HI[b] & bHi)) return true;
  }
  return false;
}

/** Is `sq` attacked by a piece of colour `by`? Pieces block rays as they stand. */
function isAttacked(pos, sq, by) {
  return attackedBy(pos, sq, by, pos.lo[0] | pos.lo[8], pos.hi[0] | pos.hi[8]);
}

/** The men of colour `by` that attack `sq`, its king left out, returned through attackersLo / attackersHi. */
let attackersLo = 0, attackersHi = 0;
function findAttackers(pos, sq, by) {
  const lo = pos.lo, hi = pos.hi, i = 2 * sq, occLo = lo[0] | lo[8], occHi = hi[0] | hi[8];
  const pawnFrom = by === WHITE ? BLACK_PAWN_ATTACKS : WHITE_PAWN_ATTACKS;
  const r = rookIndex(sq, occLo, occHi), b = bishopIndex(sq, occLo, occHi);
  attackersLo = (pawnFrom[i] & lo[by | PAWN]) | (KNIGHT_STEPS[i] & lo[by | KNIGHT]) |
                (ROOK_LO[r] & (lo[by | ROOK] | lo[by | QUEEN])) | (BISHOP_LO[b] & (lo[by | BISHOP] | lo[by | QUEEN]));
  attackersHi = (pawnFrom[i + 1] & hi[by | PAWN]) | (KNIGHT_STEPS[i + 1] & hi[by | KNIGHT]) |
                (ROOK_HI[r] & (hi[by | ROOK] | hi[by | QUEEN])) | (BISHOP_HI[b] & (hi[by | BISHOP] | hi[by | QUEEN]));
}

/** Is the side to move in check? */
const inCheck = pos => isAttacked(pos, pos.kingSquare(pos.side), pos.side ^ WHITE);

/** Is the en passant capture from → epSq legal for the side to move? It computes the
    occupancy after the capture, with both pawns gone and the capturer on epSq, and asks whether
    the king is attacked then. */
function epCaptureLegal(pos, from, epSq) {
  const us = pos.side, them = us ^ WHITE, lo = pos.lo, hi = pos.hi, captured = epSq ^ 8;
  const k = pos.kingSquare(us), i = 2 * k;
  const occLo = ((lo[0] | lo[8]) & ~SQ_LO[from] & ~SQ_LO[captured]) | SQ_LO[epSq];
  const occHi = ((hi[0] | hi[8]) & ~SQ_HI[from] & ~SQ_HI[captured]) | SQ_HI[epSq];
  const pawnFrom = us === WHITE ? WHITE_PAWN_ATTACKS : BLACK_PAWN_ATTACKS;
  if ((pawnFrom[i] & lo[them | PAWN] & ~SQ_LO[captured]) | (pawnFrom[i + 1] & hi[them | PAWN] & ~SQ_HI[captured])) return false;
  if ((KNIGHT_STEPS[i] & lo[them | KNIGHT]) | (KNIGHT_STEPS[i + 1] & hi[them | KNIGHT])) return false;
  if ((KING_STEPS[i] & lo[them | KING]) | (KING_STEPS[i + 1] & hi[them | KING])) return false;
  const qLo = lo[them | QUEEN], qHi = hi[them | QUEEN];
  const r = rookIndex(k, occLo, occHi);
  if ((ROOK_LO[r] & (lo[them | ROOK] | qLo)) | (ROOK_HI[r] & (hi[them | ROOK] | qHi))) return false;
  const b = bishopIndex(k, occLo, occHi);
  if ((BISHOP_LO[b] & (lo[them | BISHOP] | qLo)) | (BISHOP_HI[b] & (hi[them | BISHOP] | qHi))) return false;
  return true;
}

/** True when a pawn of the side to move can legally capture onto `epSq`. */
function canCaptureEnPassant(pos, epSq) {
  const us = pos.side, i = 2 * epSq;
  const from = us === WHITE ? BLACK_PAWN_ATTACKS : WHITE_PAWN_ATTACKS;   // where our pawns would stand
  let pLo = from[i] & pos.lo[us | PAWN], pHi = from[i + 1] & pos.hi[us | PAWN];
  while (pLo | pHi) {
    let sq;
    if (pLo) { sq = lowestBit(pLo); pLo &= pLo - 1; } else { sq = 32 + lowestBit(pHi); pHi &= pHi - 1; }
    if (epCaptureLegal(pos, sq, epSq)) return true;
  }
  return false;
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 6. Legal move generation
// ═══════════════════════════════════════════════════════════════════════════════════════

/* A generated move is from | to << 6 | flags << 12. Promotions are not listed separately:
   whoever plays the move chooses the piece. */
const FLAG_CASTLE = 1;   // the king moves onto its own rook
const FLAG_EP = 2;       // a pawn captures en passant
const FLAG_DOUBLE = 4;   // a pawn advances two squares
const FLAG_PROMO = 8;    // a pawn reaches the last rank
const moveFrom = move => move & 63;
const moveTo = move => (move >> 6) & 63;
const moveFlags = move => move >> 12;
/** Room for the moves of one position (at most 218 legal moves exist; promotions count once). */
const MOVE_STRIDE = 256;

/* What move generation needs to know about the side to move, computed once per position by
   computeContext(). The search keeps one per ply, so that a node can go on generating its
   moves after its children have used theirs. */
class MoveContext {
  constructor() {
    /** The king's square. */
    this.king = 0;
    /** 0, 1 or 2: how many enemy pieces give check. */
    this.checks = 0;
    /** The squares a non-king move must land on: anywhere without check, the checker or a
        square between it and the king with one check, nowhere with two. */
    this.evLo = 0; this.evHi = 0;
    /** The pinned pieces. A pinned piece may only move along the line through it and its king
        (LINE): it cannot pass its king, and the pinner stops it. */
    this.pinLo = 0; this.pinHi = 0;
  }
}
const SHARED_CONTEXT = new MoveContext();

function computeContext(pos, ctx) {
  const us = pos.side, them = us ^ WHITE, lo = pos.lo, hi = pos.hi;
  const k = pos.kingSquare(us), i = 2 * k;
  const occLo = lo[0] | lo[8], occHi = hi[0] | hi[8];
  const pawnFrom = us === WHITE ? WHITE_PAWN_ATTACKS : BLACK_PAWN_ATTACKS;
  let checkLo = (KNIGHT_STEPS[i] & lo[them | KNIGHT]) | (pawnFrom[i] & lo[them | PAWN]);
  let checkHi = (KNIGHT_STEPS[i + 1] & hi[them | KNIGHT]) | (pawnFrom[i + 1] & hi[them | PAWN]);
  // The enemy sliders on a line with the king: with nothing between a check, with exactly one
  // piece between, ours, a pin. No slider's rays are looked up.
  let pinLo = 0, pinHi = 0;
  let snLo = (ROOK_EMPTY_LO[k] & (lo[them | ROOK] | lo[them | QUEEN])) | (BISHOP_EMPTY_LO[k] & (lo[them | BISHOP] | lo[them | QUEEN]));
  let snHi = (ROOK_EMPTY_HI[k] & (hi[them | ROOK] | hi[them | QUEEN])) | (BISHOP_EMPTY_HI[k] & (hi[them | BISHOP] | hi[them | QUEEN]));
  while (snLo | snHi) {
    let s;
    if (snLo) { s = lowestBit(snLo); snLo &= snLo - 1; } else { s = 32 + lowestBit(snHi); snHi &= snHi - 1; }
    const j = 2 * (64 * k + s), bl = BETWEEN[j] & occLo, bh = BETWEEN[j + 1] & occHi;
    if (!(bl | bh)) { checkLo |= SQ_LO[s]; checkHi |= SQ_HI[s]; }
    else if (isSingle(bl, bh)) { pinLo |= bl & lo[us]; pinHi |= bh & hi[us]; }
  }
  ctx.king = k;
  ctx.pinLo = pinLo; ctx.pinHi = pinHi;
  if (!(checkLo | checkHi)) {
    ctx.checks = 0; ctx.evLo = -1; ctx.evHi = -1;
  } else if (isSingle(checkLo, checkHi)) {
    const j = 2 * (64 * k + firstSquare(checkLo, checkHi));
    ctx.checks = 1; ctx.evLo = BETWEEN[j] | checkLo; ctx.evHi = BETWEEN[j + 1] | checkHi;
  } else {
    ctx.checks = 2; ctx.evLo = 0; ctx.evHi = 0;
  }
}

/** Is the way free for the king on kingSq to castle with its rook on rookSq: every square the king
    or the rook passes over or lands on empty, apart from the king and the rook themselves? The
    rights are checked by the caller. */
function castlingOpen(kingSq, rookSq, occLo, occHi) {
  const kingSide = rookSq > kingSq, rank = kingSq & 56;
  const kingTo = rank | (kingSide ? 6 : 2), rookTo = rank | (kingSide ? 5 : 3);
  const i = 2 * (64 * kingSq + kingTo), j = 2 * (64 * rookSq + rookTo);
  return ((BETWEEN[i] | BETWEEN[j] | SQ_LO[kingTo] | SQ_LO[rookTo]) & occLo & ~SQ_LO[kingSq] & ~SQ_LO[rookSq] |
          (BETWEEN[i + 1] | BETWEEN[j + 1] | SQ_HI[kingTo] | SQ_HI[rookTo]) & occHi & ~SQ_HI[kingSq] & ~SQ_HI[rookSq]) === 0;
}
/** And safe: no square of the king's path, its destination included, attacked (enemyAttacks has just
    run with the king off the board; a king not in check stands in no slider's way, so the squares
    beyond it are the same), and the king not attacked on its destination by a rook or queen whose
    way the castling rook stood in? */
function castlingSafe(pos, kingSq, rookSq, occLo, occHi) {
  const them = pos.side ^ WHITE, lo = pos.lo, hi = pos.hi, kingSide = rookSq > kingSq, rank = kingSq & 56;
  const kingTo = rank | (kingSide ? 6 : 2), rookTo = rank | (kingSide ? 5 : 3), i = 2 * (64 * kingSq + kingTo);
  if ((BETWEEN[i] | SQ_LO[kingTo]) & ATTACKS[0] | (BETWEEN[i + 1] | SQ_HI[kingTo]) & ATTACKS[1]) return false;
  const r = rookIndex(kingTo, (occLo & ~SQ_LO[kingSq] & ~SQ_LO[rookSq]) | SQ_LO[kingTo] | SQ_LO[rookTo],
                      (occHi & ~SQ_HI[kingSq] & ~SQ_HI[rookSq]) | SQ_HI[kingTo] | SQ_HI[rookTo]);
  return ((ROOK_LO[r] & (lo[them | ROOK] | lo[them | QUEEN])) | (ROOK_HI[r] & (hi[them | ROOK] | hi[them | QUEEN]))) === 0;
}

/* Every square attacked by colour `by` with the board occupied as (occLo, occHi), returned
   through ATTACKS (lo, hi). Pawns, knights and the king are handled as whole sets; each
   slider costs one table lookup. A set that is returned goes through an Int32Array: a variable that
   functions share, or a number handed from one to another, is boxed at every write in a browser whose
   small integers have 31 bits (Chrome). */
const ATTACKS = new Int32Array(2);
function enemyAttacks(pos, by, occLo, occHi) {
  const lo = pos.lo, hi = pos.hi;
  const pL = lo[by | PAWN], pH = hi[by | PAWN];
  let aLo, aHi;
  if (by === WHITE) { aLo = sideways(northLo(pL)); aHi = sideways(northHi(pL, pH)); }
  else { aLo = sideways(southLo(pL, pH)); aHi = sideways(southHi(pH)); }
  const nL = lo[by | KNIGHT], nH = hi[by | KNIGHT];
  if (nL | nH) {
    const one = sideways(nL), oneH = sideways(nH), two = sideways2(nL), twoH = sideways2(nH);
    aLo |= (one << 16) | ((one >>> 16) | (oneH << 16)) | (two << 8) | ((two >>> 8) | (twoH << 24));
    aHi |= ((oneH << 16) | (one >>> 16)) | (oneH >>> 16) | ((twoH << 8) | (two >>> 24)) | (twoH >>> 8);
  }
  const k = 2 * pos.kingSquare(by);
  aLo |= KING_STEPS[k]; aHi |= KING_STEPS[k + 1];
  const qL = lo[by | QUEEN], qH = hi[by | QUEEN];
  let sL = lo[by | ROOK] | qL, sH = hi[by | ROOK] | qH;
  while (sL | sH) {
    let sq;
    if (sL) { sq = lowestBit(sL); sL &= sL - 1; } else { sq = 32 + lowestBit(sH); sH &= sH - 1; }
    const r = rookIndex(sq, occLo, occHi);
    aLo |= ROOK_LO[r]; aHi |= ROOK_HI[r];
  }
  sL = lo[by | BISHOP] | qL; sH = hi[by | BISHOP] | qH;
  while (sL | sH) {
    let sq;
    if (sL) { sq = lowestBit(sL); sL &= sL - 1; } else { sq = 32 + lowestBit(sH); sH &= sH - 1; }
    const b = bishopIndex(sq, occLo, occHi);
    aLo |= BISHOP_LO[b]; aHi |= BISHOP_HI[b];
  }
  ATTACKS[0] = aLo; ATTACKS[1] = aHi;
}

/* The legal targets of one piece, returned through these two words: lo, hi. */
const TARGETS = new Int32Array(2);

/** Fills TARGETS with the legal targets of the piece on `from` (a piece of the side
    to move). computeContext(pos, ctx) must have run for this position. */
function legalTargets(pos, from, ctx) {
  const board = pos.board, lo = pos.lo, hi = pos.hi, us = pos.side, them = us ^ WHITE;
  const type = board[from] & 7, i = 2 * from;
  const occLo = lo[0] | lo[8], occHi = hi[0] | hi[8];
  let tLo = 0, tHi = 0;

  if (type === KING) {
    // A king's step is legal when the square is not attacked once the king has left its own:
    // the squares the enemy attacks are computed once, with the king lifted off the board, so
    // that a slider's ray runs on through the king's square.
    tLo = KING_STEPS[i] & ~lo[us]; tHi = KING_STEPS[i + 1] & ~hi[us];
    // Castling targets: own rooks on the king's rank whose right is alive. A king in check never
    // castles.
    let cLo = 0, cHi = 0;
    if (pos.castling && ctx.checks === 0) {
      const rightsAt = pos.castlingFiles.rightsAt, half = from >> 5;
      let rooks = (half ? hi[us | ROOK] : lo[us | ROOK]) & (0xff << (from & 24));
      while (rooks) {
        const sq = 32 * half + lowestBit(rooks);
        rooks &= rooks - 1;
        if ((pos.castling & rightsAt[sq]) && castlingOpen(from, sq, occLo, occHi)) { cLo |= SQ_LO[sq]; cHi |= SQ_HI[sq]; }
      }
    }
    if (tLo | tHi | cLo | cHi) {
      enemyAttacks(pos, them, occLo & ~SQ_LO[from], occHi & ~SQ_HI[from]);
      tLo &= ~ATTACKS[0]; tHi &= ~ATTACKS[1];
      while (cLo | cHi) {
        let sq;
        if (cLo) { sq = lowestBit(cLo); cLo &= cLo - 1; } else { sq = 32 + lowestBit(cHi); cHi &= cHi - 1; }
        if (castlingSafe(pos, from, sq, occLo, occHi)) { tLo |= SQ_LO[sq]; tHi |= SQ_HI[sq]; }
      }
    }
    TARGETS[0] = tLo; TARGETS[1] = tHi;
    return;
  }

  // Any other piece must answer a check and, when pinned, stay on its line.
  let mLo = ctx.evLo, mHi = ctx.evHi;
  if ((ctx.pinLo & SQ_LO[from]) | (ctx.pinHi & SQ_HI[from])) {
    const j = 2 * (64 * ctx.king + from);
    mLo &= LINE[j]; mHi &= LINE[j + 1];
  }
  switch (type) {
    case PAWN: {
      const ahead = us === WHITE ? from + 8 : from - 8;
      if (!board[ahead]) {
        tLo = SQ_LO[ahead]; tHi = SQ_HI[ahead];
        if ((from >> 3) === (us === WHITE ? 1 : 6)) {
          const twoAhead = us === WHITE ? from + 16 : from - 16;
          if (!board[twoAhead]) { tLo |= SQ_LO[twoAhead]; tHi |= SQ_HI[twoAhead]; }
        }
      }
      const attacks = us === WHITE ? WHITE_PAWN_ATTACKS : BLACK_PAWN_ATTACKS;
      tLo = (tLo | (attacks[i] & lo[them])) & mLo;
      tHi = (tHi | (attacks[i + 1] & hi[them])) & mHi;
      // En passant is tested by computing the position after it: it removes a pawn that is
      // not on its target square, which neither the check nor the pin masks describe.
      const ep = pos.ep;
      if (ep !== NO_SQUARE && ((attacks[i] & SQ_LO[ep]) | (attacks[i + 1] & SQ_HI[ep])) && epCaptureLegal(pos, from, ep)) {
        tLo |= SQ_LO[ep]; tHi |= SQ_HI[ep];
      }
      break;
    }
    case KNIGHT:
      tLo = KNIGHT_STEPS[i] & ~lo[us] & mLo;
      tHi = KNIGHT_STEPS[i + 1] & ~hi[us] & mHi;
      break;
    case BISHOP: {
      const b = bishopIndex(from, occLo, occHi);
      tLo = BISHOP_LO[b] & ~lo[us] & mLo;
      tHi = BISHOP_HI[b] & ~hi[us] & mHi;
      break;
    }
    case ROOK: {
      const r = rookIndex(from, occLo, occHi);
      tLo = ROOK_LO[r] & ~lo[us] & mLo;
      tHi = ROOK_HI[r] & ~hi[us] & mHi;
      break;
    }
    case QUEEN: {
      const r = rookIndex(from, occLo, occHi), b = bishopIndex(from, occLo, occHi);
      tLo = (ROOK_LO[r] | BISHOP_LO[b]) & ~lo[us] & mLo;
      tHi = (ROOK_HI[r] | BISHOP_HI[b]) & ~hi[us] & mHi;
      break;
    }
    default: fail('unknown piece ' + board[from] + ' on ' + squareName(from));
  }
  TARGETS[0] = tLo; TARGETS[1] = tHi;
}

/** Writes the legal moves of the side to move into out[base…] and returns their number.
    The order: by origin square a1, b1 … h8, then by target square in the same order. The
    search's node counts depend on this order (every port keeps it). */
function generateLegalMoves(pos, out, base, ctx = SHARED_CONTEXT) {
  computeContext(pos, ctx);
  const us = pos.side, board = pos.board, ep = pos.ep, end = base + MOVE_STRIDE;
  let n = base;
  for (let half = 0; half < 2; half++) {
    let own = half ? pos.hi[us] : pos.lo[us];
    while (own) {
      const from = 32 * half + lowestBit(own);
      own &= own - 1;
      legalTargets(pos, from, ctx);
      if (end - n < 28) fail('move list overflow');   // one piece has at most 27 targets
      const type = board[from] & 7;
      let tLo = TARGETS[0], tHi = TARGETS[1];
      if (type === PAWN) {
        while (tLo | tHi) {
          let to;
          if (tLo) { to = lowestBit(tLo); tLo &= tLo - 1; } else { to = 32 + lowestBit(tHi); tHi &= tHi - 1; }
          const flags = to === ep ? FLAG_EP : to - from === 16 || from - to === 16 ? FLAG_DOUBLE : to < 8 || to > 55 ? FLAG_PROMO : 0;
          out[n++] = from | (to << 6) | (flags << 12);
        }
      } else if (type === KING) {
        while (tLo | tHi) {
          let to;
          if (tLo) { to = lowestBit(tLo); tLo &= tLo - 1; } else { to = 32 + lowestBit(tHi); tHi &= tHi - 1; }
          const flags = board[to] && (board[to] & WHITE) === us ? FLAG_CASTLE : 0;
          out[n++] = from | (to << 6) | (flags << 12);
        }
      } else {
        while (tLo) { out[n++] = from | (lowestBit(tLo) << 6); tLo &= tLo - 1; }
        while (tHi) { out[n++] = from | ((32 + lowestBit(tHi)) << 6); tHi &= tHi - 1; }
      }
    }
  }
  return n - base;
}

/* The pawns of the side to move with no move even before pins and checks are considered: the
   square ahead taken, nothing to capture, no en passant square. Their legal targets are empty, so
   a loop over the pieces may skip them and still visit the others in the same order. Returned
   through STUCK (lo, hi). */
const STUCK = new Int32Array(2);
function stuckPawns(pos) {
  if (pos.ep !== NO_SQUARE) { STUCK[0] = 0; STUCK[1] = 0; return; }
  const us = pos.side, lo = pos.lo, hi = pos.hi;
  const eL = ~(lo[0] | lo[8]), eH = ~(hi[0] | hi[8]), xL = lo[us ^ WHITE], xH = hi[us ^ WHITE];
  let fL, fH;
  if (us === WHITE) { fL = southLo(eL, eH) | sideways(southLo(xL, xH)); fH = southHi(eH) | sideways(southHi(xH)); }
  else { fL = northLo(eL) | sideways(northLo(xL)); fH = northHi(eL, eH) | sideways(northHi(xL, xH)); }
  STUCK[0] = lo[us | PAWN] & ~fL; STUCK[1] = hi[us | PAWN] & ~fH;
}

/** Does the side to move have any legal move? It stops at the first one. Out of check, a piece that is not pinned may make any of its moves,
    so a pawn's push, a knight's step or a slider's ray is looked for first; then the king, whose
    moves need the enemy's attacks; then the other pieces. The answer is the same yes or no. */
function hasLegalMove(pos, ctx = SHARED_CONTEXT) {
  computeContext(pos, ctx);
  const us = pos.side, lo = pos.lo, hi = pos.hi;
  if (ctx.checks === 0) {
    const occL = lo[0] | lo[8], occH = hi[0] | hi[8], ownL = lo[us], ownH = hi[us], fL = ~ctx.pinLo, fH = ~ctx.pinHi;
    const pL = lo[us | PAWN] & fL, pH = hi[us | PAWN] & fH;
    if (us === WHITE ? (northLo(pL) & ~occL) | (northHi(pL, pH) & ~occH) : (southLo(pL, pH) & ~occL) | (southHi(pH) & ~occH)) return true;
    let sL = lo[us | KNIGHT] & fL, sH = hi[us | KNIGHT] & fH;
    while (sL | sH) {
      let sq;
      if (sL) { sq = lowestBit(sL); sL &= sL - 1; } else { sq = 32 + lowestBit(sH); sH &= sH - 1; }
      if ((KNIGHT_STEPS[2 * sq] & ~ownL) | (KNIGHT_STEPS[2 * sq + 1] & ~ownH)) return true;
    }
    sL = (lo[us | BISHOP] | lo[us | QUEEN]) & fL; sH = (hi[us | BISHOP] | hi[us | QUEEN]) & fH;
    while (sL | sH) {
      let sq;
      if (sL) { sq = lowestBit(sL); sL &= sL - 1; } else { sq = 32 + lowestBit(sH); sH &= sH - 1; }
      const b = bishopIndex(sq, occL, occH);
      if ((BISHOP_LO[b] & ~ownL) | (BISHOP_HI[b] & ~ownH)) return true;
    }
    sL = (lo[us | ROOK] | lo[us | QUEEN]) & fL; sH = (hi[us | ROOK] | hi[us | QUEEN]) & fH;
    while (sL | sH) {
      let sq;
      if (sL) { sq = lowestBit(sL); sL &= sL - 1; } else { sq = 32 + lowestBit(sH); sH &= sH - 1; }
      const r = rookIndex(sq, occL, occH);
      if ((ROOK_LO[r] & ~ownL) | (ROOK_HI[r] & ~ownH)) return true;
    }
  }
  legalTargets(pos, ctx.king, ctx);
  if (TARGETS[0] | TARGETS[1]) return true;
  if (ctx.checks === 2 && pos.ep === NO_SQUARE) return false;   // only the king could move
  const king = ctx.king;
  stuckPawns(pos);
  for (let half = 0; half < 2; half++) {
    let own = half ? hi[us] & ~STUCK[1] : lo[us] & ~STUCK[0];
    while (own) {
      const from = 32 * half + lowestBit(own);
      own &= own - 1;
      if (from === king) continue;
      legalTargets(pos, from, ctx);
      if (TARGETS[0] | TARGETS[1]) return true;
    }
  }
  return false;
}

/** The flags of the generated move from → to (see FLAG_*), for a piece of type `type`. */
function flagsOf(pos, type, from, to) {
  if (type === PAWN) {
    if (to === pos.ep) return FLAG_EP;
    if (to - from === 16 || from - to === 16) return FLAG_DOUBLE;
    return to < 8 || to > 55 ? FLAG_PROMO : 0;
  }
  if (type === KING) { const target = pos.board[to]; return target && (target & WHITE) === pos.side ? FLAG_CASTLE : 0; }
  return 0;
}

/** The legal moves, in the engine's order: [{from, to, castle, promotion}], where promotion
    says that the mover must choose a piece. */
function legalMoves(pos) {
  const list = new Int32Array(MOVE_STRIDE), count = generateLegalMoves(pos, list, 0), out = [];
  for (let k = 0; k < count; k++) {
    const flags = moveFlags(list[k]);
    out.push({ from: moveFrom(list[k]), to: moveTo(list[k]),
               castle: (flags & FLAG_CASTLE) !== 0, promotion: (flags & FLAG_PROMO) !== 0 });
  }
  return out;
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 7. Making and unmaking moves
// ═══════════════════════════════════════════════════════════════════════════════════════

/** Plays a generated move in place and pushes what is needed to take it back.
    A castle is the king moving onto its own rook; a promotion becomes `promotion`. Bitboards
    are updated with XOR, which is its own inverse, so undoMove applies the same toggles. */
function doMove(pos, move, promotion) {
  if ((pos.undoTop + 1) * UNDO_STRIDE > pos.undo.length) growUndo(pos);
  const from = move & 63, to = (move >> 6) & 63, flags = move >> 12;
  const board = pos.board, lo = pos.lo, hi = pos.hi, us = pos.side, them = us ^ WHITE;
  const piece = board[from];
  const u = pos.undoTop++, U = pos.undo, at = u * UNDO_STRIDE;
  U[at] = move; U[at + 1] = piece; U[at + 3] = pos.castling; U[at + 4] = pos.ep;
  pos.undoHalfmove[u] = pos.halfmove;
  const fLo = SQ_LO[from], fHi = SQ_HI[from], tLo = SQ_LO[to], tHi = SQ_HI[to];
  let captured = 0;
  if (flags & FLAG_CASTLE) {
    const rook = board[to], rank = from & 56, kingSide = to > from;
    const kingTo = rank | (kingSide ? 6 : 2), rookTo = rank | (kingSide ? 5 : 3);
    // XOR handles a king or rook that already stands on its destination.
    lo[piece] ^= fLo ^ SQ_LO[kingTo]; hi[piece] ^= fHi ^ SQ_HI[kingTo];
    lo[rook] ^= tLo ^ SQ_LO[rookTo]; hi[rook] ^= tHi ^ SQ_HI[rookTo];
    lo[us] ^= fLo ^ tLo ^ SQ_LO[kingTo] ^ SQ_LO[rookTo];
    hi[us] ^= fHi ^ tHi ^ SQ_HI[kingTo] ^ SQ_HI[rookTo];
    board[from] = 0; board[to] = 0; board[kingTo] = piece; board[rookTo] = rook;
    pos.halfmove = pos.halfmove + 1;
  } else {
    captured = board[to];
    if (captured) {
      lo[captured] ^= tLo; hi[captured] ^= tHi; lo[them] ^= tLo; hi[them] ^= tHi;
    } else if (flags & FLAG_EP) {
      const sq = to ^ 8, pawn = board[sq];   // the pawn beside, which has just advanced two squares
      lo[pawn] ^= SQ_LO[sq]; hi[pawn] ^= SQ_HI[sq]; lo[them] ^= SQ_LO[sq]; hi[them] ^= SQ_HI[sq];
      board[sq] = 0;
    }
    const moved = flags & FLAG_PROMO ? us | promotion : piece;
    lo[piece] ^= fLo; hi[piece] ^= fHi;
    lo[moved] ^= tLo; hi[moved] ^= tHi;
    lo[us] ^= fLo | tLo; hi[us] ^= fHi | tHi;
    board[from] = 0; board[to] = moved;
    // The clock restarts after a capture or a pawn move.
    pos.halfmove = captured || (piece & 7) === PAWN ? 0 : pos.halfmove + 1;
  }
  U[at + 2] = captured;
  const rightsAt = pos.castlingFiles.rightsAt;
  pos.castling &= ~(rightsAt[from] | rightsAt[to]);
  pos.side = them;
  pos.ep = NO_SQUARE;
  if (flags & FLAG_DOUBLE) {
    const passed = (from + to) >> 1;
    if (canCaptureEnPassant(pos, passed)) pos.ep = passed;
  }
}

/** Takes back the last move made with doMove. */
function undoMove(pos) {
  if (pos.undoTop === 0) fail('undoMove: no move to take back');
  const u = --pos.undoTop, U = pos.undo, at = u * UNDO_STRIDE;
  const move = U[at], piece = U[at + 1], captured = U[at + 2];
  const from = move & 63, to = (move >> 6) & 63, flags = move >> 12;
  const board = pos.board, lo = pos.lo, hi = pos.hi, them = pos.side, us = them ^ WHITE;
  const fLo = SQ_LO[from], fHi = SQ_HI[from], tLo = SQ_LO[to], tHi = SQ_HI[to];
  if (flags & FLAG_CASTLE) {
    const rook = us | ROOK, rank = from & 56, kingSide = to > from;
    const kingTo = rank | (kingSide ? 6 : 2), rookTo = rank | (kingSide ? 5 : 3);
    lo[piece] ^= fLo ^ SQ_LO[kingTo]; hi[piece] ^= fHi ^ SQ_HI[kingTo];
    lo[rook] ^= tLo ^ SQ_LO[rookTo]; hi[rook] ^= tHi ^ SQ_HI[rookTo];
    lo[us] ^= fLo ^ tLo ^ SQ_LO[kingTo] ^ SQ_LO[rookTo];
    hi[us] ^= fHi ^ tHi ^ SQ_HI[kingTo] ^ SQ_HI[rookTo];
    board[kingTo] = 0; board[rookTo] = 0; board[from] = piece; board[to] = rook;
  } else {
    const moved = board[to];
    lo[moved] ^= tLo; hi[moved] ^= tHi;
    lo[piece] ^= fLo; hi[piece] ^= fHi;
    lo[us] ^= fLo | tLo; hi[us] ^= fHi | tHi;
    board[from] = piece; board[to] = captured;
    if (captured) {
      lo[captured] ^= tLo; hi[captured] ^= tHi; lo[them] ^= tLo; hi[them] ^= tHi;
    } else if (flags & FLAG_EP) {
      const sq = to ^ 8, pawn = them | PAWN;
      lo[pawn] ^= SQ_LO[sq]; hi[pawn] ^= SQ_HI[sq]; lo[them] ^= SQ_LO[sq]; hi[them] ^= SQ_HI[sq];
      board[sq] = pawn;
    }
  }
  pos.side = us;
  pos.castling = U[at + 3];
  pos.ep = U[at + 4];
  pos.halfmove = pos.undoHalfmove[u];
}

function growUndo(pos) {
  const records = Math.max(8, 2 * pos.undoHalfmove.length);
  const undo = new Int32Array(records * UNDO_STRIDE), half = new Float64Array(records);
  undo.set(pos.undo); half.set(pos.undoHalfmove);
  pos.undo = undo; pos.undoHalfmove = half;
}

/** The generated move from → to, or -1 when it is not legal: only the moves of the man on `from` are looked at. */
function findLegalMove(pos, from, to) {
  if (!(from >= 0 && from < 64 && to >= 0 && to < 64)) return -1;
  from |= 0; to |= 0;
  if (!((pos.lo[pos.side] & SQ_LO[from]) | (pos.hi[pos.side] & SQ_HI[from]))) return -1;
  computeContext(pos, SHARED_CONTEXT);
  legalTargets(pos, from, SHARED_CONTEXT);
  if (!((TARGETS[0] & SQ_LO[to]) | (TARGETS[1] & SQ_HI[to]))) return -1;
  return from | (to << 6) | (flagsOf(pos, pos.board[from] & 7, from, to) << 12);
}

function checkPromotion(promotion) {
  if (PROMOTION_ORDER.indexOf(promotion) < 0) fail('promotion must be QUEEN, ROOK, BISHOP or KNIGHT');
}

/** Plays from → to on a copy: writes the position after the move into dst and returns dst; src
    is left unchanged. Throws when the move is not legal. */
function makeMove(src, dst, from, to, promotion = QUEEN) {
  checkPromotion(promotion);
  const move = findLegalMove(src, from, to);
  if (move < 0) fail('illegal move ' + squareName(from) + squareName(to));
  dst.copyFrom(src);
  doMove(dst, move, promotion);
  dst.undoTop = 0;
  return dst;
}

/* How many legal moves there are, each promotion counted: the pawns that are not pinned all at once,
   the other pieces' targets counted, no move written down. (The last ply of perft.) */
function countLegalMoves(pos, ctx) {
  computeContext(pos, ctx);
  const us = pos.side, them = us ^ WHITE, lo = pos.lo, hi = pos.hi, board = pos.board, evLo = ctx.evLo, evHi = ctx.evHi;
  let ownLo = lo[us], ownHi = hi[us], n = 0;
  if (pos.ep === NO_SQUARE) {
    const pLo = lo[us | PAWN] & ~ctx.pinLo, pHi = hi[us | PAWN] & ~ctx.pinHi;
    const eLo = ~(lo[0] | lo[8]), eHi = ~(hi[0] | hi[8]), white = us === WHITE;
    const upLo = white ? northLo(pLo) : southLo(pLo, pHi), upHi = white ? northHi(pLo, pHi) : southHi(pHi);
    const oneLo = upLo & eLo, oneHi = upHi & eHi;
    const two = white ? (oneLo & 0x00ff0000) << 8 & eLo & evLo : (oneHi & 0x0000ff00) >>> 8 & eHi & evHi;   // rank 4, or rank 5
    const westLo = (upLo >>> 1) & NOT_FILE_H & lo[them] & evLo, westHi = (upHi >>> 1) & NOT_FILE_H & hi[them] & evHi;
    const eastLo = (upLo << 1) & NOT_FILE_A & lo[them] & evLo, eastHi = (upHi << 1) & NOT_FILE_A & hi[them] & evHi;
    const stepLo = oneLo & evLo, stepHi = oneHi & evHi;
    n = popcount(stepLo) + popcount(stepHi) + popcount(two) +
        popcount(westLo) + popcount(westHi) + popcount(eastLo) + popcount(eastHi);
    const last = white ? RANK_8 : RANK_1;
    if (white ? (stepHi | westHi | eastHi) & last : (stepLo | westLo | eastLo) & last)
      n += 3 * (white ? popcount(stepHi & last) + popcount(westHi & last) + popcount(eastHi & last)
                      : popcount(stepLo & last) + popcount(westLo & last) + popcount(eastLo & last));
    ownLo &= ~pLo; ownHi &= ~pHi;
  }
  while (ownLo | ownHi) {
    let from;
    if (ownLo) { from = lowestBit(ownLo); ownLo &= ownLo - 1; } else { from = 32 + lowestBit(ownHi); ownHi &= ownHi - 1; }
    legalTargets(pos, from, ctx);
    n += popcount(TARGETS[0]) + popcount(TARGETS[1]);
    if ((board[from] & 7) === PAWN) n += 3 * (popcount(TARGETS[0] & RANK_1) + popcount(TARGETS[1] & RANK_8));
  }
  return n;
}

/** Number of leaf positions after `depth` plies, promotions counted separately. */
function perft(pos, depth) {
  if (depth === 0) return 1;
  const work = pos.clone(), buffer = new Int32Array(MOVE_STRIDE * depth);
  const walk = (ply, left) => {
    if (left === 1) return countLegalMoves(work, SHARED_CONTEXT);
    const base = ply * MOVE_STRIDE, count = generateLegalMoves(work, buffer, base);
    let nodes = 0;
    for (let k = 0; k < count; k++) {
      const move = buffer[base + k], choices = moveFlags(move) & FLAG_PROMO ? 4 : 1;
      for (let c = 0; c < choices; c++) {
        doMove(work, move, PROMOTION_ORDER[c]);
        nodes += walk(ply + 1, left - 1);
        undoMove(work);
      }
    }
    return nodes;
  };
  return walk(0, depth);
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 8. Position identity
// ═══════════════════════════════════════════════════════════════════════════════════════

/* Two positions are the same position when board, side to move, castling rights and en
   passant square are all equal. The exact code of a position is nine
   words: three bit planes of the piece types (a type is three bits: plane 0 holds pawns, queens
   and rooks, plane 1 kings, queens and bishops, plane 2 knights, rooks and bishops), the white
   pieces, and one word for side, castling and en passant. Equal codes mean equal positions. */
const KEY_WORDS = 9;

function writeKey(pos, out, at) {
  const lo = pos.lo, hi = pos.hi;
  out[at]     = lo[1] | lo[9] | lo[3] | lo[11] | lo[5] | lo[13];
  out[at + 1] = hi[1] | hi[9] | hi[3] | hi[11] | hi[5] | hi[13];
  out[at + 2] = lo[2] | lo[10] | lo[3] | lo[11] | lo[6] | lo[14];
  out[at + 3] = hi[2] | hi[10] | hi[3] | hi[11] | hi[6] | hi[14];
  out[at + 4] = lo[4] | lo[12] | lo[5] | lo[13] | lo[6] | lo[14];
  out[at + 5] = hi[4] | hi[12] | hi[5] | hi[13] | hi[6] | hi[14];
  out[at + 6] = lo[8];
  out[at + 7] = hi[8];
  out[at + 8] = ((pos.ep + 1) << 5) | (pos.side === WHITE ? 16 : 0) | pos.castling;
}

function keysEqual(a, at, b, bt) {
  for (let j = 0; j < KEY_WORDS; j++) if (a[at + j] !== b[bt + j]) return false;
  return true;
}

/** A 32-bit hash of a code: each word times its own odd constant, summed by XOR, then
    MurmurHash3's finalizer. Only for spreading codes over the table: a match is always
    confirmed on the full code. */
function hashKey(k, at) {
  let h = Math.imul(k[at], 0x9e3779b1) ^ Math.imul(k[at + 1], 0x85ebca77) ^ Math.imul(k[at + 2], 0xc2b2ae3d) ^
          Math.imul(k[at + 3], 0x27d4eb2f) ^ Math.imul(k[at + 4], 0x165667b1) ^ Math.imul(k[at + 5], 0xd3a2646d) ^
          Math.imul(k[at + 6], 0xfd7046c5) ^ Math.imul(k[at + 7], 0xb55a4f09) ^ Math.imul(k[at + 8], 0x7feb352d);
  h ^= h >>> 16; h = Math.imul(h, 0x85ebca6b);
  h ^= h >>> 13; h = Math.imul(h, 0xc2b2ae35);
  return (h ^ (h >>> 16)) >> 2;                                    // 30 bits: a small integer in every browser
}

/** A string that is equal for two positions exactly when they are the same position. */
function positionKey(pos) {
  const k = new Int32Array(KEY_WORDS);
  writeKey(pos, k, 0);
  return Array.from(k).join(',');
}

// ═══════════════════════════════════════════════════════════════════════════════════════
// 9. FEN
// ═══════════════════════════════════════════════════════════════════════════════════════

/* What each character of a FEN's board stands for: a piece, 16 + the number of empty squares, 32 for a slash, 0 for
   anything else. */
const FEN_SIGNS = new Uint8Array(128);
for (let piece = 1; piece < 16; piece++) if (piece & 7) FEN_SIGNS[PIECE_LETTERS.charCodeAt(piece)] = piece;
for (let empty = 1; empty <= 8; empty++) FEN_SIGNS[48 + empty] = 16 + empty;
FEN_SIGNS[32] = 0; FEN_SIGNS[47] = 32;
const MAX_CLOCK = 1e9;   // the highest halfmove clock kept, as in the Rust engine: a longer number is read as this

/* The fields of a FEN, split at white space. */
function fenFields(text) {
  const n = text.length, fields = [];
  let i = 0;
  while (fields.length < 6) {
    let c = 0;
    while (i < n && ((c = text.charCodeAt(i)) === 32 || (c >= 9 && c <= 13))) i++;
    if (i === n) break;
    const start = i;
    while (i < n && (c = text.charCodeAt(i)) !== 32 && (c < 9 || c > 13)) {
      if (c > 127) return text.trim().split(/\s+/);   // it may be one of Unicode's spaces
      i++;
    }
    fields.push(text.slice(start, i));
  }
  return fields;
}
/* What is malformed in the board of a FEN that cannot be read. */
function boardFault(placement) {
  const rows = placement.split('/');
  if (rows.length !== 8) return { error: 'syntax', detail: ['nranks', rows.length] };
  for (let r = 0; r < 8; r++) {
    let file = 0;
    for (const ch of rows[r]) {
      const sign = ch.charCodeAt(0) < 128 && ch.length === 1 ? FEN_SIGNS[ch.charCodeAt(0)] : 0;
      if (!sign) return { error: 'syntax', detail: ['char', ch] };
      file += sign > 16 ? sign - 16 : 1;
      if (file > 8) break;
    }
    if (file !== 8) return { error: 'syntax', detail: ['rankw', 8 - r] };
  }
  return null;
}
function isNumber(field) {
  for (let i = 0; i < field.length; i++) { const c = field.charCodeAt(i); if (c < 48 || c > 57) return false; }
  return true;
}

/** Reads a FEN as it is written: the first step of fromFen (fen.js), which then refuses a
    position no game can reach. Returns { position, halfmoveGiven, fullmove, fullmoveRead, fixed,
    epDeclared } (fullmoveRead: the move number as written, 1 if absent) or { error, detail }:
    'syntax' (detail: what is malformed), 'kings' (not one king a side; detail: the counts) or
    'pawnrank' (a pawn on the first or last rank; detail: its square).

    What can be read only one way is put right instead of refused, and named in `fixed`:
      castling     KQkq (the outermost rook on that side of the king, as in X-FEN) or Shredder-FEN
                   file letters (HAha). Every right is read against the board: its king must stand
                   on its first rank and its rook on the same rank; the files found become the
                   castling skeleton, shared by both colours. A right the board does not allow, or
                   one that would put a king or a rook on another file than the skeleton, is
                   dropped.
      en passant   kept only behind a pawn of the side not to move that has just advanced two
                   squares (the square and the one the pawn left empty), and only with a halfmove
                   clock of 0 (a two-square advance resets it); otherwise dropped. epDeclared is
                   the square that remains (NO_SQUARE: none); the position keeps it as its en
                   passant square only when a legal capture onto it exists.
      fullmove     at least 1, and at least what the halfmove clock needs (the clock counts plies
                   played: at most 2 × (fullmove − 1), plus one with Black to move). */
function readFen(fen) {
  const fields = fenFields(String(fen));
  if (fields.length < 2) return { error: 'syntax', detail: ['fields'] };
  const placement = fields[0], pos = new Position(), board = pos.board, lo = pos.lo, hi = pos.hi;
  let rank = 56, file = 0;
  for (let i = 0; i < placement.length; i++) {
    const c = placement.charCodeAt(i), sign = c < 128 ? FEN_SIGNS[c] : 0;
    if (sign === 32) {
      if (file !== 8 || rank === 0) return boardFault(placement);
      rank -= 8; file = 0;
    } else if (sign > 16) file += sign - 16;
    else {
      if (sign === 0 || file > 7) return boardFault(placement);
      const sq = rank + file++;
      board[sq] = sign;
      if (sq < 32) { lo[sign] |= 1 << sq; lo[sign & WHITE] |= 1 << sq; } else { hi[sign] |= 1 << sq; hi[sign & WHITE] |= 1 << sq; }
    }
  }
  if (file !== 8 || rank !== 0) return boardFault(placement);
  if (fields[1] !== 'w' && fields[1] !== 'b') return { error: 'syntax', detail: ['side', fields[1]] };
  const castlingField = fields[2] || '-', epField = fields[3] || '-', clock = fields[4] || '-', number = fields[5] || '-';
  if (castlingField !== '-' && !/^[KQkqA-Ha-h]+$/.test(castlingField)) return { error: 'syntax', detail: ['castling', castlingField] };
  if (epField !== '-' && !/^[a-h][1-8]$/.test(epField)) return { error: 'syntax', detail: ['epf', epField] };
  if (clock !== '-' && !isNumber(clock)) return { error: 'syntax', detail: ['num', clock] };
  if (number !== '-' && !isNumber(number)) return { error: 'syntax', detail: ['num', number] };
  const wkLo = lo[WHITE | KING], wkHi = hi[WHITE | KING], bkLo = lo[BLACK | KING], bkHi = hi[BLACK | KING];
  if (!isSingle(wkLo, wkHi) || !isSingle(bkLo, bkHi))
    return { error: 'kings', detail: [popcount(wkLo) + popcount(wkHi), popcount(bkLo) + popcount(bkHi)] };
  if (((lo[WHITE | PAWN] | lo[BLACK | PAWN]) & RANK_1) | ((hi[WHITE | PAWN] | hi[BLACK | PAWN]) & RANK_8))
    for (let f = 0; f < 8; f++) for (const sq of [f, 56 + f])
      if ((board[sq] & 7) === PAWN) return { error: 'pawnrank', detail: [squareName(sq)] };

  // Castling rights and the files they imply: the king's, and the rooks' on either side of it (-1: none yet).
  const fixed = [];
  let castling = 0;
  if (castlingField !== '-') {
    let kingFile = -1, kingRook = -1, queenRook = -1, dropped = false;
    for (let i = 0; i < castlingField.length; i++) {
      const c = castlingField.charCodeAt(i), white = c < 97, letter = c | 32;
      const kings = white ? wkLo & RANK_1 : bkHi >>> 24;
      let rooks = kings ? (white ? lo[WHITE | ROOK] & RANK_1 : hi[BLACK | ROOK] >>> 24) : 0;
      if (letter === 107) rooks &= ~(2 * kings - 1); else if (letter === 113) rooks &= kings - 1; else rooks &= 1 << (letter - 97);
      if (!rooks) { dropped = true; continue; }                    // its king or its rook is not there
      const king = lowestBit(kings), rook = letter === 113 ? lowestBit(rooks) : 31 - Math.clz32(rooks), kingSide = rook > king;
      // files the rights before it have already given to another king or rook
      if ((kingFile >= 0 && kingFile !== king) || (kingSide ? kingRook >= 0 && kingRook !== rook : queenRook >= 0 && queenRook !== rook)) { dropped = true; continue; }
      kingFile = king;
      if (kingSide) kingRook = rook; else queenRook = rook;
      castling |= (kingSide ? 1 : 2) << (white ? 0 : 2);
    }
    if (dropped) fixed.push('castling');
    if (castling) pos.castlingFiles = castlingFilesOf(kingFile, kingRook, queenRook);
  }
  pos.side = fields[1] === 'w' ? WHITE : BLACK;
  pos.castling = castling;
  const halfmoveGiven = clock !== '-';
  if (halfmoveGiven) pos.halfmove = Math.min(+clock, MAX_CLOCK);
  let epDeclared = NO_SQUARE;
  if (epField !== '-') {
    // The square must lie behind an enemy pawn that has just advanced two squares from its start.
    const sq = parseSquare(epField), dir = pos.side === WHITE ? 8 : -8, pawnSq = sq - dir, startSq = sq + dir;
    if (rankOf(sq) === (pos.side === WHITE ? 5 : 2) && !board[sq] && !board[startSq] &&
        board[pawnSq] === ((pos.side ^ WHITE) | PAWN) && pos.halfmove === 0) {
      epDeclared = sq;
      if (canCaptureEnPassant(pos, sq)) pos.ep = sq;
    } else fixed.push('en passant');
  }
  const fullmoveRead = number !== '-' ? Math.min(+number, Number.MAX_SAFE_INTEGER) : 1;
  const least = Math.max(1, Math.ceil((pos.halfmove - (pos.side === BLACK ? 1 : 0)) / 2) + 1);
  if (fullmoveRead < least && number !== '-') fixed.push('fullmove');
  return { position: pos, halfmoveGiven, fullmove: Math.max(fullmoveRead, least), fullmoveRead, fixed, epDeclared };
}

/** The castling field: KQkq for the standard skeleton, Shredder file letters otherwise. */
function castlingField(pos) {
  const c = pos.castling, files = pos.castlingFiles;
  let out = '';
  if (files.isStandard) {
    if (c & 1) out += 'K'; if (c & 2) out += 'Q'; if (c & 4) out += 'k'; if (c & 8) out += 'q';
  } else {
    const kingRook = 'ABCDEFGH'.charAt(files.skeleton.indexOf('1'));
    const queenRook = 'ABCDEFGH'.charAt(files.skeleton.indexOf('2'));
    if (c & 1) out += kingRook; if (c & 2) out += queenRook;
    if (c & 4) out += kingRook.toLowerCase(); if (c & 8) out += queenRook.toLowerCase();
  }
  return out || '-';
}

function toFen(pos, fullmove = 1) {
  const board = pos.board;
  let fen = '';
  for (let rank = 56; rank >= 0; rank -= 8) {
    let empty = 0;
    for (let sq = rank; sq < rank + 8; sq++) {
      const piece = board[sq];
      if (!piece) { empty++; continue; }
      if (empty) { fen += empty; empty = 0; }
      fen += PIECE_LETTERS[piece];
    }
    if (empty) fen += empty;
    if (rank) fen += '/';
  }
  return fen + (pos.side === WHITE ? ' w ' : ' b ') + castlingField(pos) + ' ' +
         (pos.ep === NO_SQUARE ? '-' : squareName(pos.ep)) + ' ' + pos.halfmove + ' ' + fullmove;
}

/** Chess960 starting arrangement number n (0..959) by Scharnagl's numbering; 518 is standard
    chess. Returns the white back rank, e.g. "RNBQKBNR". */
function chess960Arrangement(n) {
  if (!Number.isInteger(n) || n < 0 || n > 959) fail('Chess960 number out of range: ' + n);
  const rank = new Array(8).fill('');
  const free = () => rank.map((p, i) => (p ? -1 : i)).filter(i => i >= 0);
  rank[2 * (n % 4) + 1] = 'B'; n = Math.floor(n / 4);
  rank[2 * (n % 4)] = 'B'; n = Math.floor(n / 4);
  rank[free()[n % 6]] = 'Q'; n = Math.floor(n / 6);
  const knightPairs = [[0, 1], [0, 2], [0, 3], [0, 4], [1, 2], [1, 3], [1, 4], [2, 3], [2, 4], [3, 4]];
  const [a, b] = knightPairs[n], squares = free();
  rank[squares[a]] = 'N'; rank[squares[b]] = 'N';
  const rest = free();
  rank[rest[0]] = 'R'; rank[rest[1]] = 'K'; rank[rest[2]] = 'R';
  return rank.join('');
}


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
function fromFen(fen, { strict = true } = {}) {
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


/* ═══ Mateless · material.js — rung 1: the material test ═══════════════════════════════════

   Can the flagged side never be mated because the other side has too little material to mate at
   all? The first rung of the ladder (ladder.js), and the cheapest: a few reads of the piece sets,
   deciding on the first fact that settles it. Material never grows back (only a promotion adds a
   piece, and it needs a pawn, which the test counts), so a proof holds for the rest of the game.

   From the board it needs the piece sets and the colour of the squares; it generates no move. */

/** The material test. It holds when
      – the mater has nothing but its king; or
      – there are no pawns at all, the mater has bishops of one colour and nothing else, and the
        flagged side has no knight and no bishop of the other colour; or
      – there are no pawns at all, the mater has one knight and nothing else, and the flagged
        side has no bishop, knight or rook (queens do not count).
    Each of those facts is read straight off the bitboards, the commonest first. */
function materialTest(pos, flagged) {
  const lo = pos.lo, hi = pos.hi, mater = flagged ^ WHITE;
  if (lo[mater | ROOK] | hi[mater | ROOK] | lo[mater | QUEEN] | hi[mater | QUEEN]) return false;   // a rook or a queen
  const nL = lo[mater | KNIGHT], nH = hi[mater | KNIGHT], bL = lo[mater | BISHOP], bH = hi[mater | BISHOP];
  if (!(nL | nH | bL | bH)) return !(lo[mater | PAWN] | hi[mater | PAWN]);                          // king (and pawns)
  if (lo[WHITE | PAWN] | hi[WHITE | PAWN] | lo[BLACK | PAWN] | hi[BLACK | PAWN]) return false;
  const knights = lo[flagged | KNIGHT] | hi[flagged | KNIGHT];
  const fbL = lo[flagged | BISHOP], fbH = hi[flagged | BISHOP];
  if (nL | nH) {
    if (bL | bH || !isSingle(nL, nH)) return false;                                               // more than one knight
    return !(knights | fbL | fbH | lo[flagged | ROOK] | hi[flagged | ROOK]);
  }
  const dark = (bL | bH) & DARK_SQUARES, light = (bL | bH) & ~DARK_SQUARES;   // both words share the pattern
  if (dark && light) return false;                                                                 // bishops on both colours
  const otherColour = dark ? ~DARK_SQUARES : DARK_SQUARES;
  return !(knights | ((fbL | fbH) & otherColour));
}

/** The flagged side cannot be mated: its opponent has too little material. */
function materialCannotMate(pos, flagged) { return materialTest(pos, flagged); }


/* ═══ Mateless · lock-core.js — the lock detector, full version ═══

   The lock detector itself, on bitboards: of the sides in ask (1 White, 2 Black), those that can never be mated because
   the pawns, kings and bishops are locked. Written by tools/arbiter/build.py from tools/arbiter/source, the one source of
   the arbiter and of the lock detector in every language: edit it there. lock.js says what it computes and when the
   ladder asks it; it keeps the same detector written out set by set, for the certificates (lockSets). */
const lockBoard = (() => {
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


/* ═══ Mateless · lock.js — rung 2: the lock detector, and the two static tests together ═════

   Two tests prove, without searching, that the flagged side can never be mated:
     the material test (material.js): the mating side lacks the material to mate at all;
     the lock detector (here): pawns, kings and bishops form a structure that no series of legal
     moves can open. It reads the bitboards only: it generates no move and searches nothing (the
     second version's stalemated flagged side looks two plies ahead, on the bitboards: below).

   The detector comes in two versions in this file. The first is the lock detector proper, the one
   proposed to Lichess (Lock.scala) and kept alone in 23 languages in lock/: a knight, rook or queen
   on the board fails it at once (coreLockTest below runs it alone). The second version adds rules,
   each entered only when its own situation is on the board, so that every other position runs the
   first version's code: open pawn pairs (when the pawns hold one) and boxed knights, rooks and
   queens (when one stands); and four rules for the ways a game of kings and pawns runs into a
   stalemate or a lock: the stalemate guard (a pawn whose capture always stalemates its owner stays
   a wall), the check seed (a king in a pawn's check starts its reach from the squares it can step
   to), the stuck mater (whatever the flagged side plays, the mater has no move) and the forced step
   (a king in a pawn's check with one legal move: the position after it); and twin bishops (two or
   more of one side on one colour, which the first version refuses: the mating net then leaves out its
   second flight rule where they may hold both flights). Beside the detector, in this file too: the
   stuck mater move by move (stuckEvery, which the ladder asks after the first search) and the
   stalemated flagged side (tempoStalemate: whatever the mater plays, the flagged side, a king and
   pawns, is stalemated, now or after its one legal move), which lockCannotMate, cannotMate and a
   game's flags ask but the search's static tests do not. It is not complete either; it sees more.
   They are the first two rungs of a ladder: the material test, the lock detector, then the
   Domino search (domino.js), which asks the same two tests at its nodes. In the first version a
   king that must step out of a pawn's check into a lock, or must take the last queen or rook, is
   left to the search (one ply). Most positions fail
   them on a fact or two, so both read the bitboards directly and return at the first fact that
   decides. Only a position that passes the lock detector's quick checks gets the full census
   below, which its fixed point reads.

   The detector itself is lock-core.js: lockBoard, on bitboards, for one side or both, written by
   tools/arbiter/build.py from the source that the arbiter in every language is written from. Here
   are its callers, when to ask it (testsAfter), the rules that look at moves, and the same detector
   written out set by set, which gives a lock's certificate, the sets themselves (lockSets): the
   ladder never runs that one, the tests and the page do.

   From the board it needs the piece sets, the en passant square and a few shifts of a set of
   squares; the lock generates no move and searches nothing. */

/* The census of the lock detector, taken into this typed array (pairs of words, see the C_
   indices), so that its fixed-point loop reads plain int32 values. It is module state, shared by
   every call: the engine is not re-entrant (see the notes on porting in index.js). */
const census = new Int32Array(12);
const C_WHITE_PAWNS = 0, C_BLACK_PAWNS = 2, C_WHITE_KING = 4, C_BLACK_KING = 6,
      C_WHITE_BISHOPS = 8, C_BLACK_BISHOPS = 10;

let censusPos = null;      // the position of the last census (the check seed reads its side to move)
/* Twin bishops (the second version). Two bishops of one side on one colour come only from a promotion.
   The mating net's second flight rule (a free square vertically and one horizontally next to the
   king) counts on the flagged side having at most one bishop on their colour, which is the colour
   opposite the king's square: with two there they may hold both flights at once. So for each side,
   the king squares where that rule is not counted: the light squares if it has two or more bishops
   on dark squares, the dark ones if on light squares. Everything else in the detector counts a
   side's bishops through their reach, whatever their number. */
let wNoPairL = 0, wNoPairH = 0, bNoPairL = 0, bNoPairH = 0;
function noPairSquares(lo, hi) {
  const dark = popcount(lo & DARK_SQUARES) + popcount(hi & DARK_SQUARES) > 1;
  const light = popcount(lo & ~DARK_SQUARES) + popcount(hi & ~DARK_SQUARES) > 1;
  return (dark ? ~DARK_SQUARES : 0) | (light ? DARK_SQUARES : 0);   // the same pattern in both words
}
function takeCensus(pos) {
  censusPos = pos;
  wNoPairL = wNoPairH = noPairSquares(pos.lo[WHITE | BISHOP], pos.hi[WHITE | BISHOP]);
  bNoPairL = bNoPairH = noPairSquares(pos.lo[BLACK | BISHOP], pos.hi[BLACK | BISHOP]);
  const lo = pos.lo, hi = pos.hi, c = census;
  for (let side = 0; side < 2; side++) {
    const color = side ? BLACK : WHITE, at = 2 * side;   // White's entries first, Black's two words later
    c[C_WHITE_PAWNS + at] = lo[color | PAWN];   c[C_WHITE_PAWNS + at + 1] = hi[color | PAWN];
    c[C_WHITE_KING + at] = lo[color | KING];    c[C_WHITE_KING + at + 1] = hi[color | KING];
    c[C_WHITE_BISHOPS + at] = lo[color | BISHOP]; c[C_WHITE_BISHOPS + at + 1] = hi[color | BISHOP];
  }
}
/** Does a side have two bishops on squares of one colour (only a promotion makes that)? */
function twinBishops(lo, hi) {
  if (!(lo | hi)) return false;
  return popcount(lo & DARK_SQUARES) + popcount(hi & DARK_SQUARES) > 1 ||
         popcount(lo & ~DARK_SQUARES) + popcount(hi & ~DARK_SQUARES) > 1;
}

/* ─── The lock detector ────────────────────────────────────────────────────────────────

   It certifies that the flagged side can never be mated, in positions with kings, pawns and
   bishops only. In the first version any knight, rook or queen on the board fails it at once;
   the second version lets boxed-in ones stay (see "Boxed knights, rooks and queens" below). Two
   more rules were measured and left to the Domino search: a lock the flagged king enters by
   stepping out of a pawn's check, and a last knight, rook or queen that must be captured. On
   chasolver's 201,060 Lichess rows they prove no row the search does not, and in games played
   move by move the flags come down at the same plies, at the same cost per move within the noise.

   The certificate is tried up to three times: once with both kings free, then assuming the
   white king, then the black king, frozen on its square (a frozen king is a wall for both
   sides and must turn out not to be able to move). A level is tried only when its frozen king
   has no neighbouring square that some pawn neither holds nor attacks: otherwise it would fail
   its own check anyway.

   Each level grows these sets to a fixed point:
     wCone   squares White's pawns may still reach              grows
     bCone   squares Black's pawns may still reach              grows
     wFixed  white pawns that can never move                    shrinks
     bFixed  black pawns that can never move                    shrinks
     wKing   squares the white king may reach                   grows
     bKing   squares the black king may reach                   grows
     wBish   squares White's bishops may reach                  grows
     bBish   squares Black's bishops may reach                  grows
     bTake   squares where Black may capture a white pawn       grows
     wTake   squares where White may capture a black pawn       grows
   and recomputes two derived sets on every pass:
     wWall   white men that are walls: untakeable white pawns and the frozen king
     bWall   the same for Black
   The plain loop updates all ten sets on every pass (the Rust engine keeps it as
   lock_test_reference, and rust/examples/lockcheck.rs compares the two). They do not all
   depend on each other, though. The cycle is walls -> fixed pawns -> king reaches ->
   capture squares -> walls; the cones and the bishops' reaches are read only by the leak tests,
   never by the cycle. So the cycle runs alone, on six sets, flooding each king reach and capture
   set to its end against the walls of the pass, until a pass changes nothing; a pass that finds
   the walls and the fixed pawns as they were stops at once, since the kings and the capture
   squares are then already closed. The cones and the bishops' reaches are computed once, at the
   end, from the final walls and fixed pawns. This changes no verdict: every update is monotone
   (the walls and the fixed pawns only shrink, everything else only grows), so the cycle reaches
   the plain loop's fixed point, and a set flooded step by step against growing masks ends where one
   flood against the last mask ends. Two cheap leaks come first or early: the cones against the
   first (largest) walls are a lower bound of the final cones, so a promotion or a capture they
   show is a leak at once; and a frozen king that moves leaks in whichever pass it does. The
   cones and the capture squares are occluded fills (Kogge-Stone, three shifts each). On Lichess
   locks the cycle runs one full pass and one that stops at once (growing every set by one step
   per pass takes ~11 passes). Pawn-only structures never touch the bishop code.

   At the fixed point the structure leaks, and the level fails, if any of these holds:
     a pawn can promote; a pawn can capture; the frozen king can move; a bishop can reach a
     pawn's path; or the flagged king can reach a square the mater attacks where it has no
     guaranteed flight. */
/* Occluded fills on (lo, hi) pairs, returned through fillLo / fillHi: every square reachable from
   g by steps north (south) through squares of p, in three shifts (8, 16, 32) instead of up to six
   dependent steps. */
let fillLo = 0, fillHi = 0;
function fillNorth(gL, gH, pL, pH) {
  let sH = (gH << 8) | (gL >>> 24);
  gL |= pL & (gL << 8); gH |= pH & sH;
  const qL = pL & (pL << 8), qH = pH & ((pH << 8) | (pL >>> 24));
  sH = (gH << 16) | (gL >>> 16);
  gL |= qL & (gL << 16); gH |= qH & sH;
  gH |= qH & ((qH << 16) | (qL >>> 16)) & gL;          // the 32-step only fills the hi word from lo
  fillLo = gL; fillHi = gH;
}
function fillSouth(gL, gH, pL, pH) {
  let sL = (gL >>> 8) | (gH << 24);
  gH |= pH & (gH >>> 8); gL |= pL & sL;
  const qL = pL & ((pL >>> 8) | (pH << 24)), qH = pH & (pH >>> 8);
  sL = (gL >>> 16) | (gH << 16);
  gH |= qH & (gH >>> 16); gL |= qL & sL;
  gL |= qL & ((qL >>> 16) | (qH << 16)) & gH;          // the 32-step only fills the lo word from hi
  fillLo = gL; fillHi = gH;
}

/** Bits naming the side to be proven unable to be mated (the flagged side), for the functions
    that answer for both sides at once (cannotMate2, Domino.run2, proveBoth): a game's two
    flags, and a dead position, need both answers. */
const FLAGGED_WHITE = 1, FLAGGED_BLACK = 2;

/* A level is computed in two parts. lockLevelLeaks runs everything that does not depend on which
   side is flagged and reports the leaks that fail the level for either side; when there is none,
   it leaves the sets the mating net reads in these variables (module state, like the census), and
   netLeaks reads them for one side. Both sides at once (lockTest2) compute a level once and its
   net twice. */
let netWConeL = 0, netWConeH = 0, netBConeL = 0, netBConeH = 0, netWKingL = 0, netWKingH = 0,
    netBKingL = 0, netBKingH = 0, netWBishL = 0, netWBishH = 0, netBBishL = 0, netBBishH = 0;
// The fixed pawns of the same level: the net does not read them, lockSets does.
let netWFixedL = 0, netWFixedH = 0, netBFixedL = 0, netBFixedH = 0;

/** Does the structure leak to the flagged king at this level (king frL/frH frozen; 0: none)? */
function lockLeaks(flagged, frL, frH) { return lockLevelLeaks(frL, frH) || netLeaks(flagged, 0, 0); }

/** The same level for both sides: of the sides in `ask` (FLAGGED_* bits), those whose king the
    structure leaks to. */
function lockLeaks2(ask, frL, frH) {
  if (lockLevelLeaks(frL, frH)) return ask;
  return ((ask & FLAGGED_WHITE) && netLeaks(WHITE, 0, 0) ? FLAGGED_WHITE : 0) |
         ((ask & FLAGGED_BLACK) && netLeaks(BLACK, 0, 0) ? FLAGGED_BLACK : 0);
}

/** A level up to the mating net: true when the structure leaks whichever side is flagged. */
/* ─── The stalemate guard (second version) ─────────────────────────────────────────────────

   A pawn the enemy king may take leaves the wall (the takeable pawns above). It need not, if taking
   it always ends the game: when the owner's king, wherever it may stand, either defends the pawn or
   has no square left to step to once the enemy king stands on the pawn's square, and the owner has
   nothing else that moves (no bishop; every other pawn fixed). The capture is then a stalemate (the
   owner is to move, and a king's capture gives no check unless it uncovers an enemy bishop, which
   the rays below rule out), so no line of play goes through it: the pawn is as good as a wall.
   Only a fixed pawn is guarded (a pawn that may still move could be taken elsewhere). The guard
   only shrinks as the reaches grow and the fixed pawns shrink, so the cycle stays monotone. */
let GUARD = true;
let guardL = 0, guardH = 0;
const bitAt = (L, H, s) => (s < 32 ? (L >>> s) : (H >>> (s - 32))) & 1;
/** Does a diagonal ray from k, stopped by the squares (bL, bH), meet a square of (oL, oH)? */
function rayMeets(k, bL, bH, oL, oH) {
  const f0 = k & 7, r0 = k >> 3;
  for (let d = 0; d < 4; d++) {
    const df = d & 1 ? 1 : -1, dr = d & 2 ? 1 : -1;
    for (let f = f0 + df, r = r0 + dr; f >= 0 && f < 8 && r >= 0 && r < 8; f += df, r += dr) {
      const s = 8 * r + f;
      if (bitAt(oL, oH, s)) return true;
      if (bitAt(bL, bH, s)) break;
    }
  }
  return false;
}
/** Of the owner's fixed pawns (candL/H, which the enemy king may take), those whose capture always
    stalemates the owner. reach: where the owner's king may stand; shut: squares its king can never
    step to with the enemy king elsewhere (own fixed pawns, squares the enemy's fixed pawns attack);
    enemyKing: the enemy king's reach; block: squares a bishop's line never crosses (fixed pawns). */
function stalemateGuard(candL, candH, ownPL, ownPH, ownFixedL, ownFixedH, reachL, reachH,
                        shutL, shutH, enemyKingL, enemyKingH, enemyBishops, blockL, blockH) {
  guardL = 0; guardH = 0;
  if ((ownPL & ~ownFixedL) | (ownPH & ~ownFixedH)) return;     // another pawn of the owner's may move
  let cL = candL, cH = candH;
  while (cL | cH) {
    let p;
    if (cL) { p = 31 - Math.clz32(cL & -cL); cL &= cL - 1; } else { p = 63 - Math.clz32(cH & -cH); cH &= cH - 1; }
    const pL = p < 32 ? 1 << p : 0, pH = p < 32 ? 0 : 1 << (p - 32);
    const nL = KING_STEPS[2 * p], nH = KING_STEPS[2 * p + 1];
    const oL = nL & enemyKingL, oH = nH & enemyKingH;           // where the enemy king takes from
    let kL = reachL & ~(nL | pL), kH = reachH & ~(nH | pH);     // the owner's king, not defending the pawn
    const xL = shutL | nL | pL, xH = shutH | nH | pH;            // ... and not stepping next to the enemy king
    let held = true;
    while (kL | kH) {
      let k;
      if (kL) { k = 31 - Math.clz32(kL & -kL); kL &= kL - 1; } else { k = 63 - Math.clz32(kH & -kH); kH &= kH - 1; }
      if ((KING_STEPS[2 * k] & ~xL) | (KING_STEPS[2 * k + 1] & ~xH)) { held = false; break; }
      if (enemyBishops && rayMeets(k, blockL | pL, blockH | pH, oL, oH)) { held = false; break; }
    }
    if (held) { guardL |= pL; guardH |= pH; }
  }
}

function lockLevelLeaks(frL, frH) {
  const c = census;
  const wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
  const wkL = c[C_WHITE_KING], wkH = c[C_WHITE_KING + 1], bkL = c[C_BLACK_KING], bkH = c[C_BLACK_KING + 1];

  // Which king, if any, is frozen at this level, and the zone the other king may never enter.
  const frozenWhite = ((frL & wkL) | (frH & wkH)) !== 0;
  const frozenBlack = !frozenWhite && (frL | frH) !== 0;
  const nearFrozenBlackL = frozenBlack ? zoneLo(bkL, bkH) : 0, nearFrozenBlackH = frozenBlack ? zoneHi(bkL, bkH) : 0;
  const nearFrozenWhiteL = frozenWhite ? zoneLo(wkL, wkH) : 0, nearFrozenWhiteH = frozenWhite ? zoneHi(wkL, wkH) : 0;

  // Quick leak: the cones against the first walls (the capture squares are only the kings' squares yet).
  {
    const wwL = (wpL & ~bkL) | frL, wwH = (wpH & ~bkH) | frH, bwL = (bpL & ~wkL) | frL, bwH = (bpH & ~wkH) | frH;
    fillNorth(wpL, wpH, ~bwL, ~bwH); const wcL = fillLo, wcH = fillHi;
    fillSouth(bpL, bpH, ~wwL, ~wwH); const bcL = fillLo, bcH = fillHi;
    if ((wcH & RANK_8) | (bcL & RANK_1)) return true;
    const sL = sideways(wcL), sH = sideways(wcH);
    if ((northLo(sL) & bcL) | (northHi(sL, sH) & bcH)) return true;
  }

  // The check seed (second version): the side to move is in a pawn's check, so its king must step out now, to
  // one of the squares it can step to now (exact: its own pawns, the enemy pawns' attacks, the enemy
  // king's neighbours); its reach starts there, not on its square, which a fixed pawn keeps attacked.
  // Not when it has no such step (that may be a mate now), when one of its pawns can take a checking
  // pawn (the king would stay), at a frozen level, or with a bishop on the board.
  let wSeedL = wkL, wSeedH = wkH, bSeedL = bkL, bSeedH = bkH;
  if (GUARD && !(frL | frH) && censusPos !== null && pawnCheck(censusPos) &&
      !(c[C_WHITE_BISHOPS] | c[C_WHITE_BISHOPS + 1] | c[C_BLACK_BISHOPS] | c[C_BLACK_BISHOPS + 1])) {
    const white = censusPos.side === WHITE;
    const kL = white ? wkL : bkL, kH = white ? wkH : bkH, k = firstSquare(kL, kH);
    const ek = white ? firstSquare(bkL, bkH) : firstSquare(wkL, wkH);
    const atkL = white ? sideways(southLo(bpL, bpH)) : sideways(northLo(wpL));
    const atkH = white ? sideways(southHi(bpH)) : sideways(northHi(wpL, wpH));
    const ownL = white ? wpL : bpL, ownH = white ? wpH : bpH;
    const dL = KING_STEPS[2 * k] & ~ownL & ~atkL & ~KING_STEPS[2 * ek], dH = KING_STEPS[2 * k + 1] & ~ownH & ~atkH & ~KING_STEPS[2 * ek + 1];
    // the checking pawns, and whether an own pawn attacks one of them
    const chkL = white ? sideways(northLo(kL)) & bpL : sideways(southLo(kL, kH)) & wpL;
    const chkH = white ? sideways(northHi(kL, kH)) & bpH : sideways(southHi(kH)) & wpH;
    const takeL = white ? sideways(southLo(chkL, chkH)) & wpL : sideways(northLo(chkL)) & bpL;
    const takeH = white ? sideways(southHi(chkH)) & wpH : sideways(northHi(chkL, chkH)) & bpH;
    if ((dL | dH) && !(takeL | takeH)) {
      if (white) { wSeedL = dL; wSeedH = dH; } else { bSeedL = dL; bSeedH = dH; }
    }
  }

  // The cycle: walls -> fixed pawns -> king reaches -> capture squares.
  let wFixedL = wpL, wFixedH = wpH, bFixedL = bpL, bFixedH = bpH;
  let wKingL = wSeedL, wKingH = wSeedH, bKingL = bSeedL, bKingH = bSeedH;
  let bTakeL = bSeedL, bTakeH = bSeedH, wTakeL = wSeedL, wTakeH = wSeedH;
  let wWallL = -1, wWallH = -1, bWallL = -1, bWallH = -1;
  // The stalemate guard of each side's pawns (all of them at first: nothing is taken yet).
  let wGuardL = -1, wGuardH = -1, bGuardL = -1, bGuardH = -1;
  const wBishops = (c[C_WHITE_BISHOPS] | c[C_WHITE_BISHOPS + 1]) !== 0, bBishops = (c[C_BLACK_BISHOPS] | c[C_BLACK_BISHOPS + 1]) !== 0;
  for (;;) {
    const pwL = wWallL, pwH = wWallH, pbL = bWallL, pbH = bWallH;
    // wWall = white pawns Black can never take (or whose capture stalemates White) | frozen king; bWall likewise
    wWallL = (wpL & ~(bTakeL & ~wGuardL)) | frL; wWallH = (wpH & ~(bTakeH & ~wGuardH)) | frH;
    bWallL = (bpL & ~(wTakeL & ~bGuardL)) | frL; bWallH = (bpH & ~(wTakeH & ~bGuardH)) | frH;
    // wFixed &= wWall & south(bWall | wFixed); bFixed &= bWall & north(wWall | bFixed)
    let tL = bWallL | wFixedL, tH = bWallH | wFixedH;
    const nwFixedL = wFixedL & wWallL & southLo(tL, tH), nwFixedH = wFixedH & wWallH & southHi(tH);
    tL = wWallL | bFixedL; tH = wWallH | bFixedH;
    const nbFixedL = bFixedL & bWallL & northLo(tL), nbFixedH = bFixedH & bWallH & northHi(tL, tH);
    // The same walls and fixed pawns as the pass before: kings and capture squares are closed.
    if (wWallL === pwL && wWallH === pwH && bWallL === pbL && bWallH === pbH &&
        nwFixedL === wFixedL && nwFixedH === wFixedH && nbFixedL === bFixedL && nbFixedH === bFixedH) break;
    // wKing |= zone(wKing) & ~(wFixed | black fixed pawns' captures | zone of a frozen black king)
    const bHitL = sideways(southLo(nbFixedL, nbFixedH)), bHitH = sideways(southHi(nbFixedH));
    const wHitL = sideways(northLo(nwFixedL)), wHitH = sideways(northHi(nwFixedL, nwFixedH));
    const mwL = ~(nwFixedL | bHitL | nearFrozenBlackL), mwH = ~(nwFixedH | bHitH | nearFrozenBlackH);
    const mbL = ~(nbFixedL | wHitL | nearFrozenWhiteL), mbH = ~(nbFixedH | wHitH | nearFrozenWhiteH);
    let nwKingL = wKingL, nwKingH = wKingH, nbKingL = bKingL, nbKingH = bKingH;
    for (;;) {   // both kings at once
      const aL = nwKingL | (zoneLo(nwKingL, nwKingH) & mwL), aH = nwKingH | (zoneHi(nwKingL, nwKingH) & mwH);
      const dL = nbKingL | (zoneLo(nbKingL, nbKingH) & mbL), dH = nbKingH | (zoneHi(nbKingL, nbKingH) & mbH);
      if (aL === nwKingL && aH === nwKingH && dL === nbKingL && dH === nbKingH) break;
      nwKingL = aL; nwKingH = aH; nbKingL = dL; nbKingH = dH;
    }
    // The frozen king can move after all.
    if (frozenWhite && ((nwKingL ^ wkL) | (nwKingH ^ wkH))) return true;
    if (frozenBlack && ((nbKingL ^ bkL) | (nbKingH ^ bkH))) return true;
    // bTake |= bKing | south(bTake & ~bWall); wTake |= wKing | north(wTake & ~wWall)
    tL = bTakeL | nbKingL; tH = bTakeH | nbKingH;
    fillSouth(tL & ~bWallL, tH & ~bWallH, ~bWallL, ~bWallH);
    const nbTakeL = tL | southLo(fillLo, fillHi), nbTakeH = tH | southHi(fillHi);
    tL = wTakeL | nwKingL; tH = wTakeH | nwKingH;
    fillNorth(tL & ~wWallL, tH & ~wWallH, ~wWallL, ~wWallH);
    const nwTakeL = tL | northLo(fillLo), nwTakeH = tH | northHi(fillLo, fillHi);
    // The guards for the next pass, from this pass's reaches and fixed pawns.
    let ngwL = 0, ngwH = 0, ngbL = 0, ngbH = 0;
    if (GUARD) {
      const blL = nwFixedL | nbFixedL, blH = nwFixedH | nbFixedH;
      if (!wBishops) {
        stalemateGuard(wpL & nbTakeL & nwFixedL, wpH & nbTakeH & nwFixedH, wpL, wpH, nwFixedL, nwFixedH,
                       nwKingL, nwKingH, nwFixedL | bHitL, nwFixedH | bHitH, nbKingL, nbKingH, bBishops, blL, blH);
        ngwL = guardL; ngwH = guardH;
      }
      if (!bBishops) {
        stalemateGuard(bpL & nwTakeL & nbFixedL, bpH & nwTakeH & nbFixedH, bpL, bpH, nbFixedL, nbFixedH,
                       nbKingL, nbKingH, nbFixedL | wHitL, nbFixedH | wHitH, nwKingL, nwKingH, wBishops, blL, blH);
        ngbL = guardL; ngbH = guardH;
      }
    }
    const changed = (ngwL ^ wGuardL) | (ngwH ^ wGuardH) | (ngbL ^ bGuardL) | (ngbH ^ bGuardH) |
      (nwFixedL ^ wFixedL) | (nwFixedH ^ wFixedH) | (nbFixedL ^ bFixedL) | (nbFixedH ^ bFixedH) |
      (nwKingL ^ wKingL) | (nwKingH ^ wKingH) | (nbKingL ^ bKingL) | (nbKingH ^ bKingH) |
      (nbTakeL ^ bTakeL) | (nbTakeH ^ bTakeH) | (nwTakeL ^ wTakeL) | (nwTakeH ^ wTakeH);
    wFixedL = nwFixedL; wFixedH = nwFixedH; bFixedL = nbFixedL; bFixedH = nbFixedH;
    wKingL = nwKingL; wKingH = nwKingH; bKingL = nbKingL; bKingH = nbKingH;
    bTakeL = nbTakeL; bTakeH = nbTakeH; wTakeL = nwTakeL; wTakeH = nwTakeH;
    wGuardL = ngwL; wGuardH = ngwH; bGuardL = ngbL; bGuardH = ngbH;
    if (!changed) break;
  }

  // A king that takes a guarded pawn ends the game: for the mating net, the kings' reaches again, now
  // stopping at the enemy's guarded pawns (smaller reaches; the walls and fixed pawns stay as they are).
  if (GUARD && (wGuardL | wGuardH | bGuardL | bGuardH)) {
    const bHitL = sideways(southLo(bFixedL, bFixedH)), bHitH = sideways(southHi(bFixedH));
    const wHitL = sideways(northLo(wFixedL)), wHitH = sideways(northHi(wFixedL, wFixedH));
    const mwL = ~(wFixedL | bHitL | nearFrozenBlackL | (bpL & bGuardL)), mwH = ~(wFixedH | bHitH | nearFrozenBlackH | (bpH & bGuardH));
    const mbL = ~(bFixedL | wHitL | nearFrozenWhiteL | (wpL & wGuardL)), mbH = ~(bFixedH | wHitH | nearFrozenWhiteH | (wpH & wGuardH));
    let aL = wSeedL, aH = wSeedH, dL = bSeedL, dH = bSeedH;
    for (;;) {
      const xL = aL | (zoneLo(aL, aH) & mwL), xH = aH | (zoneHi(aL, aH) & mwH);
      const yL = dL | (zoneLo(dL, dH) & mbL), yH = dH | (zoneHi(dL, dH) & mbH);
      if (xL === aL && xH === aH && yL === dL && yH === dH) break;
      aL = xL; aH = xH; dL = yL; dH = yH;
    }
    wKingL = aL; wKingH = aH; bKingL = dL; bKingH = dH;
  }

  // The cones, once, against the final walls.
  fillNorth(wpL, wpH, ~bWallL, ~bWallH); const wConeL = fillLo, wConeH = fillHi;
  fillSouth(bpL, bpH, ~wWallL, ~wWallH); const bConeL = fillLo, bConeH = fillHi;
  // A pawn can still promote.
  if ((wConeH & RANK_8) | (bConeL & RANK_1)) return true;
  // A white pawn can capture on a square a black pawn may reach.
  let tL = sideways(wConeL), tH = sideways(wConeH);
  if ((northLo(tL) & bConeL) | (northHi(tL, tH) & bConeH)) return true;
  // The bishops' reaches, once, against the final fixed pawns.
  let wBishL = c[C_WHITE_BISHOPS], wBishH = c[C_WHITE_BISHOPS + 1];
  let bBishL = c[C_BLACK_BISHOPS], bBishH = c[C_BLACK_BISHOPS + 1];
  if (wBishL | wBishH | bBishL | bBishH) {
    const mL = ~(wFixedL | bFixedL), mH = ~(wFixedH | bFixedH);
    for (;;) { const aL = wBishL | (diagonalLo(wBishL, wBishH) & mL), aH = wBishH | (diagonalHi(wBishL, wBishH) & mH);
      const dL = bBishL | (diagonalLo(bBishL, bBishH) & mL), dH = bBishH | (diagonalHi(bBishL, bBishH) & mH);
      if (aL === wBishL && aH === wBishH && dL === bBishL && dH === bBishH) break;
      wBishL = aL; wBishH = aH; bBishL = dL; bBishH = dH; }
    // A bishop is diagonally next to a square an enemy pawn may reach.
    if ((diagonalLo(wBishL, wBishH) & bConeL) | (diagonalHi(wBishL, wBishH) & bConeH)) return true;
    if ((diagonalLo(bBishL, bBishH) & wConeL) | (diagonalHi(bBishL, bBishH) & wConeH)) return true;
  }

  netWConeL = wConeL; netWConeH = wConeH; netBConeL = bConeL; netBConeH = bConeH;
  netWKingL = wKingL; netWKingH = wKingH; netBKingL = bKingL; netBKingH = bKingH;
  netWBishL = wBishL; netWBishH = wBishH; netBBishL = bBishL; netBBishH = bBishH;
  netWFixedL = wFixedL; netWFixedH = wFixedH; netBFixedL = bFixedL; netBFixedH = bFixedH;
  return false;
}

/* The mating net, on the sets lockLevelLeaks left. attack: squares the mater's bishops and pawns
   attack; reach: where the flagged king may go; free: squares that nothing ever occupies or
   attacks and that the mater's king never comes next to; spare: free squares the flagged side's
   own bishops never reach. A king on a square next to a spare square, or with free squares both
   vertically and horizontally next to it, always has a flight. Any attacked square the flagged
   king may reach without such a flight could host a mate. occL/occH: squares that stand occupied
   for good besides (the boxed pieces' squares, see below; 0 in every other level). */
function netLeaks(flagged, occL, occH) {
  const wConeL = netWConeL, wConeH = netWConeH, bConeL = netBConeL, bConeH = netBConeH;
  const wKingL = netWKingL, wKingH = netWKingH, bKingL = netBKingL, bKingH = netBKingH;
  const wBishL = netWBishL, wBishH = netWBishH, bBishL = netBBishL, bBishH = netBBishH;
  let attackL, attackH, reachL, reachH, freeL, freeH, spareL, spareH;
  if (flagged === WHITE) {
    attackL = diagonalLo(bBishL, bBishH) | sideways(southLo(bConeL, bConeH));
    attackH = diagonalHi(bBishL, bBishH) | sideways(southHi(bConeH));
    reachL = wKingL; reachH = wKingH;
    freeL = ~(wConeL | occL | zoneLo(bKingL, bKingH) | attackL);
    freeH = ~(wConeH | occH | zoneHi(bKingL, bKingH) | attackH);
    spareL = freeL & ~wBishL; spareH = freeH & ~wBishH;
  } else {
    attackL = diagonalLo(wBishL, wBishH) | sideways(northLo(wConeL));
    attackH = diagonalHi(wBishL, wBishH) | sideways(northHi(wConeL, wConeH));
    reachL = bKingL; reachH = bKingH;
    freeL = ~(bConeL | occL | zoneLo(wKingL, wKingH) | attackL);
    freeH = ~(bConeH | occH | zoneHi(wKingL, wKingH) | attackH);
    spareL = freeL & ~bBishL; spareH = freeH & ~bBishH;
  }
  // the second rule, not on the squares where the flagged side's twin bishops may hold both flights
  const noL = flagged === WHITE ? wNoPairL : bNoPairL, noH = flagged === WHITE ? wNoPairH : bNoPairH;
  const flightL = sideways(spareL) | northLo(spareL) | southLo(spareL, spareH) |
                  ((northLo(freeL) | southLo(freeL, freeH)) & sideways(freeL) & ~noL);
  const flightH = sideways(spareH) | northHi(spareL, spareH) | southHi(spareH) |
                  ((northHi(freeL, freeH) | southHi(freeH)) & sideways(freeH) & ~noH);
  return ((attackL & reachL & ~flightL) | (attackH & reachH & ~flightH)) !== 0;
}

/* ─── Open pawn pairs (the second version) ─────────────────────────────────────────────

   An open pair: a white pawn and a black pawn on one file with one square between them, the gap,
   that holds no pawn. The levels above let the white king step onto its own pawn's square (the
   pawn may move) and on into the gap, where it would stand next to the black pawn; so the black
   pawn counts as one White may take, it is no wall, and the white pawn's cone runs to the
   promotion rank. That cannot happen: the white pawn can only ever leave its square for the gap,
   and then the gap is taken. The king may enter the pawn's square or the gap, never pass through
   both. Only when one of the pawns moves is the file shut.

   So the reachable positions are split by what the pair's pawns have done, three families:
     A  neither pawn has moved: both are held in place, the gap is a wall for both sides' pawns
        (as a frozen king is), not for the kings, which may step into it from beside;
     B  the white pawn has moved into the gap: an ordinary ram;
     C  the black pawn has moved into the gap.
   A pawn of the pair can only move into the gap, and once one has, the other is blocked for good,
   so a position is in A, or got to B or C from a position of A by that pawn's step. The pair's
   pawns must be walls in A (no one can ever take them there; for a held pawn, being a wall is
   being fixed): a pawn taken in A would let the other one through. B's and C's kings, bishops and
   capture squares start from A's final reaches and capture squares (minus the gap, which the step
   fills), not from their squares: every king square of A is a square the king may stand on when the
   pawn moves. The rest of each level is unchanged. If no family leaks to the flagged king, every
   reachable position is covered by a family whose certificate rules the mate out.

   With k open pairs the families are the 3^k combinations, each started from the families one
   step before it (one pair's pawns back in place); up to MAX_GAP_PAIRS pairs.

   When it runs: the census also tells whether the pawns hold an open pair (two shifts, three ANDs;
   without one the levels run exactly as before). With one, the levels above almost never prove a
   lock, so at each level (free, then a frozen king's) the families come first and the level itself
   after them, for the sides they did not prove; and not for the sides family A leaked to: A is
   the level with more walls (the gaps), every set it grows is a subset of the level's (cones,
   reaches, capture squares; its walls and fixed pawns a superset), and every leak test grows with
   those sets, so a leak A finds the level finds too. The verdicts are those of trying every level
   and then the families; only the work differs.

   In practice: of chasolver's 201,060 Lichess rows it proves 3 that nothing else proves (GyWj6Ymz,
   azjorRHB, lBSDAx07), and in August and September 2026 it sees the death of 5 drawn games at the
   ply it happens instead of a few plies later (one of them, 19dcoW9q, never before). Checked on
   130,858 locks it adds: every reachable position enumerated (393.5 million), no mate, no
   violation of a family's certificate; chasolver's full analysis agrees. Not covered: a pair with
   two empty squares between its pawns, a gap that a capture can enter, more than 3 pairs. */
const MAX_GAP_PAIRS = 3;
const POW3 = [1, 3, 9, 27];
// A family's input, pairs of words: the pawns, the walls for both sides (the gaps of the pairs that
// stay), and where the kings' reaches, the capture squares and the bishops' reaches start.
const GS = new Int32Array(18);
const G_WP = 0, G_BP = 2, G_V = 4, G_WK = 6, G_BK = 8, G_WT = 10, G_BT = 12, G_WB = 14, G_BB = 16;
// A family's output, pairs of words: the final king reaches, capture squares, bishop reaches and
// fixed pawns (the cones and reaches the net reads go to the net variables, as for a level above).
const GO = new Int32Array(16);
const O_WK = 0, O_BK = 2, O_WT = 4, O_BT = 6, O_WB = 8, O_BB = 10, O_WF = 12, O_BF = 14;
// Each family's kings, capture squares and bishops (12 words), for the families after it.
const RES = new Int32Array(27 * 12);
// The open pairs: per pair the gap's bit, the white pawn's bit, the black pawn's bit (pairs of words).
const PAIR = new Int32Array(MAX_GAP_PAIRS * 6);
// lockSets: when set, every family that does not leak is recorded here.
let gapRecord = null;
// The sides the last gapLevel's family A leaked to. A is the level above with more walls (the
// gaps), so every set it grows is a subset of the level's and every leak it finds the level finds
// too: for these sides the level itself need not be tried.
let gapRefuted = 0;

/** One level of the lock detector on the family in GS (king frL/frH frozen; 0: none): the same
    cycle as lockLevelLeaks, from GS's pawns, walls and starting sets. */
function gapLevelLeaks(frL, frH) {
  const c = census, g = GS;
  const wpL = g[G_WP], wpH = g[G_WP + 1], bpL = g[G_BP], bpH = g[G_BP + 1];
  const wkL = c[C_WHITE_KING], wkH = c[C_WHITE_KING + 1], bkL = c[C_BLACK_KING], bkH = c[C_BLACK_KING + 1];
  const vL = g[G_V] | frL, vH = g[G_V + 1] | frH;      // walls for both sides: the gaps that stay, a frozen king
  const frozenWhite = ((frL & wkL) | (frH & wkH)) !== 0;
  const frozenBlack = !frozenWhite && (frL | frH) !== 0;
  const nearFrozenBlackL = frozenBlack ? zoneLo(bkL, bkH) : 0, nearFrozenBlackH = frozenBlack ? zoneHi(bkL, bkH) : 0;
  const nearFrozenWhiteL = frozenWhite ? zoneLo(wkL, wkH) : 0, nearFrozenWhiteH = frozenWhite ? zoneHi(wkL, wkH) : 0;
  let bTakeL = g[G_BT], bTakeH = g[G_BT + 1], wTakeL = g[G_WT], wTakeH = g[G_WT + 1];

  // Quick leak: the cones against the first walls.
  {
    const wwL = (wpL & ~bTakeL) | vL, wwH = (wpH & ~bTakeH) | vH, bwL = (bpL & ~wTakeL) | vL, bwH = (bpH & ~wTakeH) | vH;
    fillNorth(wpL, wpH, ~bwL, ~bwH); const wcL = fillLo, wcH = fillHi;
    fillSouth(bpL, bpH, ~wwL, ~wwH); const bcL = fillLo, bcH = fillHi;
    if ((wcH & RANK_8) | (bcL & RANK_1)) return true;
    const sL = sideways(wcL), sH = sideways(wcH);
    if ((northLo(sL) & bcL) | (northHi(sL, sH) & bcH)) return true;
  }

  // The cycle: walls -> fixed pawns -> king reaches -> capture squares.
  let wFixedL = wpL, wFixedH = wpH, bFixedL = bpL, bFixedH = bpH;
  let wKingL = g[G_WK], wKingH = g[G_WK + 1], bKingL = g[G_BK], bKingH = g[G_BK + 1];
  let wWallL = -1, wWallH = -1, bWallL = -1, bWallH = -1;
  for (;;) {
    const pwL = wWallL, pwH = wWallH, pbL = bWallL, pbH = bWallH;
    wWallL = (wpL & ~bTakeL) | vL; wWallH = (wpH & ~bTakeH) | vH;
    bWallL = (bpL & ~wTakeL) | vL; bWallH = (bpH & ~wTakeH) | vH;
    let tL = bWallL | wFixedL, tH = bWallH | wFixedH;
    const nwFixedL = wFixedL & wWallL & southLo(tL, tH), nwFixedH = wFixedH & wWallH & southHi(tH);
    tL = wWallL | bFixedL; tH = wWallH | bFixedH;
    const nbFixedL = bFixedL & bWallL & northLo(tL), nbFixedH = bFixedH & bWallH & northHi(tL, tH);
    if (wWallL === pwL && wWallH === pwH && bWallL === pbL && bWallH === pbH &&
        nwFixedL === wFixedL && nwFixedH === wFixedH && nbFixedL === bFixedL && nbFixedH === bFixedH) break;
    const bHitL = sideways(southLo(nbFixedL, nbFixedH)), bHitH = sideways(southHi(nbFixedH));
    const wHitL = sideways(northLo(nwFixedL)), wHitH = sideways(northHi(nwFixedL, nwFixedH));
    const mwL = ~(nwFixedL | bHitL | nearFrozenBlackL), mwH = ~(nwFixedH | bHitH | nearFrozenBlackH);
    const mbL = ~(nbFixedL | wHitL | nearFrozenWhiteL), mbH = ~(nbFixedH | wHitH | nearFrozenWhiteH);
    let nwKingL = wKingL, nwKingH = wKingH, nbKingL = bKingL, nbKingH = bKingH;
    for (;;) {
      const aL = nwKingL | (zoneLo(nwKingL, nwKingH) & mwL), aH = nwKingH | (zoneHi(nwKingL, nwKingH) & mwH);
      const dL = nbKingL | (zoneLo(nbKingL, nbKingH) & mbL), dH = nbKingH | (zoneHi(nbKingL, nbKingH) & mbH);
      if (aL === nwKingL && aH === nwKingH && dL === nbKingL && dH === nbKingH) break;
      nwKingL = aL; nwKingH = aH; nbKingL = dL; nbKingH = dH;
    }
    if (frozenWhite && ((nwKingL ^ wkL) | (nwKingH ^ wkH))) return true;
    if (frozenBlack && ((nbKingL ^ bkL) | (nbKingH ^ bkH))) return true;
    tL = bTakeL | nbKingL; tH = bTakeH | nbKingH;
    fillSouth(tL & ~bWallL, tH & ~bWallH, ~bWallL, ~bWallH);
    const nbTakeL = tL | southLo(fillLo, fillHi), nbTakeH = tH | southHi(fillHi);
    tL = wTakeL | nwKingL; tH = wTakeH | nwKingH;
    fillNorth(tL & ~wWallL, tH & ~wWallH, ~wWallL, ~wWallH);
    const nwTakeL = tL | northLo(fillLo), nwTakeH = tH | northHi(fillLo, fillHi);
    const changed =
      (nwFixedL ^ wFixedL) | (nwFixedH ^ wFixedH) | (nbFixedL ^ bFixedL) | (nbFixedH ^ bFixedH) |
      (nwKingL ^ wKingL) | (nwKingH ^ wKingH) | (nbKingL ^ bKingL) | (nbKingH ^ bKingH) |
      (nbTakeL ^ bTakeL) | (nbTakeH ^ bTakeH) | (nwTakeL ^ wTakeL) | (nwTakeH ^ wTakeH);
    wFixedL = nwFixedL; wFixedH = nwFixedH; bFixedL = nbFixedL; bFixedH = nbFixedH;
    wKingL = nwKingL; wKingH = nwKingH; bKingL = nbKingL; bKingH = nbKingH;
    bTakeL = nbTakeL; bTakeH = nbTakeH; wTakeL = nwTakeL; wTakeH = nwTakeH;
    if (!changed) break;
  }

  fillNorth(wpL, wpH, ~bWallL, ~bWallH); const wConeL = fillLo, wConeH = fillHi;
  fillSouth(bpL, bpH, ~wWallL, ~wWallH); const bConeL = fillLo, bConeH = fillHi;
  if ((wConeH & RANK_8) | (bConeL & RANK_1)) return true;
  let tL = sideways(wConeL), tH = sideways(wConeH);
  if ((northLo(tL) & bConeL) | (northHi(tL, tH) & bConeH)) return true;
  let wBishL = g[G_WB], wBishH = g[G_WB + 1], bBishL = g[G_BB], bBishH = g[G_BB + 1];
  if (wBishL | wBishH | bBishL | bBishH) {
    const mL = ~(wFixedL | bFixedL), mH = ~(wFixedH | bFixedH);
    for (;;) { const aL = wBishL | (diagonalLo(wBishL, wBishH) & mL), aH = wBishH | (diagonalHi(wBishL, wBishH) & mH);
      const dL = bBishL | (diagonalLo(bBishL, bBishH) & mL), dH = bBishH | (diagonalHi(bBishL, bBishH) & mH);
      if (aL === wBishL && aH === wBishH && dL === bBishL && dH === bBishH) break;
      wBishL = aL; wBishH = aH; bBishL = dL; bBishH = dH; }
    if ((diagonalLo(wBishL, wBishH) & bConeL) | (diagonalHi(wBishL, wBishH) & bConeH)) return true;
    if ((diagonalLo(bBishL, bBishH) & wConeL) | (diagonalHi(bBishL, bBishH) & wConeH)) return true;
  }

  netWConeL = wConeL; netWConeH = wConeH; netBConeL = bConeL; netBConeH = bConeH;
  netWKingL = wKingL; netWKingH = wKingH; netBKingL = bKingL; netBKingH = bKingH;
  netWBishL = wBishL; netWBishH = wBishH; netBBishL = bBishL; netBBishH = bBishH;
  netWFixedL = wFixedL; netWFixedH = wFixedH; netBFixedL = bFixedL; netBFixedH = bFixedH;
  const o = GO;
  o[O_WK] = wKingL; o[O_WK + 1] = wKingH; o[O_BK] = bKingL; o[O_BK + 1] = bKingH;
  o[O_WT] = wTakeL; o[O_WT + 1] = wTakeH; o[O_BT] = bTakeL; o[O_BT + 1] = bTakeH;
  o[O_WB] = wBishL; o[O_WB + 1] = wBishH; o[O_BB] = bBishL; o[O_BB + 1] = bBishH;
  o[O_WF] = wFixedL; o[O_WF + 1] = wFixedH; o[O_BF] = bFixedL; o[O_BF + 1] = bFixedH;
  return false;
}

/** The open pairs of the census's pawns into PAIR: their number, MAX_GAP_PAIRS + 1 when more. */
function gapPairs() {
  const c = census;
  const wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
  let gL = northLo(wpL) & southLo(bpL, bpH) & ~(wpL | bpL), gH = northHi(wpL, wpH) & southHi(bpH) & ~(wpH | bpH);
  let k = 0;
  while (gL | gH) {
    if (k === MAX_GAP_PAIRS) return k + 1;
    let bL = 0, bH = 0;
    if (gL) { bL = gL & -gL; gL ^= bL; } else { bH = gH & -gH; gH ^= bH; }
    const p = 6 * k++;
    PAIR[p] = bL; PAIR[p + 1] = bH;                                  // the gap
    PAIR[p + 2] = southLo(bL, bH); PAIR[p + 3] = southHi(bH);        // the white pawn, below it
    PAIR[p + 4] = northLo(bL); PAIR[p + 5] = northHi(bL, bH);        // the black pawn, above it
  }
  return k;
}

/** The families of k open pairs at one level (king frL/frH frozen; 0: none): of the sides in
    `ask`, those that no family leaks to (0 as soon as a family leaks to all of them). */
function gapLevel(ask, k, frL, frH) {
  const c = census, g = GS, n = POW3[k];
  gapRefuted = 0;
  for (let f = 0; f < n; f++) {
    let wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
    let vL = 0, vH = 0;
    if (f === 0) {               // A: the kings, capture squares and bishops start where they stand
      g[G_WK] = g[G_WT] = c[C_WHITE_KING]; g[G_WK + 1] = g[G_WT + 1] = c[C_WHITE_KING + 1];
      g[G_BK] = g[G_BT] = c[C_BLACK_KING]; g[G_BK + 1] = g[G_BT + 1] = c[C_BLACK_KING + 1];
      g[G_WB] = c[C_WHITE_BISHOPS]; g[G_WB + 1] = c[C_WHITE_BISHOPS + 1];
      g[G_BB] = c[C_BLACK_BISHOPS]; g[G_BB + 1] = c[C_BLACK_BISHOPS + 1];
    } else {
      for (let i = G_WK; i < 18; i++) g[i] = 0;
    }
    for (let i = 0, q = f; i < k; i++, q = (q / 3) | 0) {
      const d = q % 3, p = 6 * i, gL = PAIR[p], gH = PAIR[p + 1];
      if (d === 0) { vL |= gL; vH |= gH; continue; }
      if (d === 1) { wpL = (wpL & ~PAIR[p + 2]) | gL; wpH = (wpH & ~PAIR[p + 3]) | gH; }
      else { bpL = (bpL & ~PAIR[p + 4]) | gL; bpH = (bpH & ~PAIR[p + 5]) | gH; }
      // Start from the family this one is reached from: the same with this pair's pawns in place.
      const r = 12 * (f - d * POW3[i]);
      g[G_WK] |= RES[r] & ~gL; g[G_WK + 1] |= RES[r + 1] & ~gH; g[G_BK] |= RES[r + 2] & ~gL; g[G_BK + 1] |= RES[r + 3] & ~gH;
      g[G_WT] |= RES[r + 4]; g[G_WT + 1] |= RES[r + 5]; g[G_BT] |= RES[r + 6]; g[G_BT + 1] |= RES[r + 7];
      g[G_WB] |= RES[r + 8] & ~gL; g[G_WB + 1] |= RES[r + 9] & ~gH; g[G_BB] |= RES[r + 10] & ~gL; g[G_BB + 1] |= RES[r + 11] & ~gH;
    }
    g[G_WP] = wpL; g[G_WP + 1] = wpH; g[G_BP] = bpL; g[G_BP + 1] = bpH; g[G_V] = vL; g[G_V + 1] = vH;
    if (gapLevelLeaks(frL, frH)) { if (f === 0) gapRefuted = ask; return 0; }
    // The pairs that stay: both pawns must be walls (held, they are fixed exactly when they are walls).
    for (let i = 0, q = f; i < k; i++, q = (q / 3) | 0) {
      if (q % 3) continue;
      const p = 6 * i;
      if ((PAIR[p + 2] & ~GO[O_WF]) | (PAIR[p + 3] & ~GO[O_WF + 1]) | (PAIR[p + 4] & ~GO[O_BF]) | (PAIR[p + 5] & ~GO[O_BF + 1])) return 0;
    }
    if ((ask & FLAGGED_WHITE) && netLeaks(WHITE, 0, 0)) { ask &= ~FLAGGED_WHITE; if (f === 0) gapRefuted |= FLAGGED_WHITE; }
    if ((ask & FLAGGED_BLACK) && netLeaks(BLACK, 0, 0)) { ask &= ~FLAGGED_BLACK; if (f === 0) gapRefuted |= FLAGGED_BLACK; }
    if (!ask) return 0;
    const r = 12 * f;
    for (let i = 0; i < 12; i++) RES[r + i] = GO[i];
    if (gapRecord) {
      const pairs = []; for (let i = 0, q = f; i < k; i++, q = (q / 3) | 0) pairs.push('ABC'[q % 3]);
      gapRecord.push({
        wCone: [netWConeL, netWConeH], bCone: [netBConeL, netBConeH],
        wFixed: [netWFixedL, netWFixedH], bFixed: [netBFixedL, netBFixedH],
        wKing: [netWKingL, netWKingH], bKing: [netBKingL, netBKingH],
        wBish: [netWBishL, netWBishH], bBish: [netBBishL, netBBishH],
        frozen: [frL, frH], pairs: pairs.join(''),
      });
    }
  }
  return ask;
}

/* ─── Boxed knights, rooks and queens (the second version) ────────────────────────────────

   A knight, rook or queen is boxed in when every square it could step to holds one of its own men
   that never moves: a fixed pawn, another boxed piece, a still bishop (every diagonal neighbour held
   so, and out of the enemy king's and bishops' reach), or its own king when that king is frozen and
   may be a wall (see castling below). It never moves, and it attacks only the
   squares its own men hold for good, so it never gives check and takes no part in a mate: it only
   stands in the way. The levels above fail at once with a knight, rook or queen on the board; this
   rule lets boxed ones stay. In practice they are rare: one row of chasolver's 201,060 Lichess rows
   (hPiwD75i, a knight boxed in on b8). The rule is the golfed engine's (the source of the lock
   detector), kept in the development history and brought back as it was.

   When it runs: only with a knight, rook or queen on the board, and only past a quick check that
   every one of them is boxed in by its own pawns and pieces (step squares against the side's
   pawns, knights, rooks and queens): first the squares beside each rook and queen, east and west,
   then all of them (rooks' and queens' orthogonal neighbours, queens' diagonal ones, knights'
   squares). In a game a rook or queen almost always has a square beside it that is empty or holds
   another man, and that ends it at a few operations; the levels above are not touched.

   Castling, Chess960's too, never moves a boxed rook: a castling rook needs the square beside it
   towards its king or its destination empty or holding the king, and a boxed rook has its own
   men on both sides. Its king is one of them only when frozen, when its side has no castling right
   left (under Chess960 rules a rook beside its king may castle: 256 of the 896 such layouts), and
   when it does not stand where a castle leaves it beside its rook (g1 with a rook on f1, c1 with a
   rook on d1; g8 and f8, c8 and d8 for Black). (In standard chess a castling rook never stands
   beside its king and a frozen king never castles, but a lock with a castling right left is too
   rare to be worth the difference.)
   test/chess960_boxed_check.js tries every castling layout of Chess960 with the engine's own moves.

   A level is the plain loop (every set updated on every pass, as rust/src/lock.rs keeps it in
   lock_reference.rs), with these additions:
     boxed   the pieces that no enemy king or bishop can ever reach: they never move nor fall.
             It depends on the bishops' reaches, so here the bishops are in the cycle.
     walls   boxed pieces are walls for the pawns of both sides (a pawn they block is fixed, and
             the capture squares stop at them).
     kings   own boxed pieces and still bishops are squares the king never steps to, so they may
             hold a frozen king's neighbours.
     leaks   a pawn can capture on a boxed piece's square; a piece has a step square not held by a
             fixed pawn, a boxed piece or a still bishop of its colour, or its frozen king.
     the net no flight onto any knight, rook or queen's square.
   A piece whose step squares are all held but that an enemy king or bishop may reach is no wall: it
   may be taken (by the king or bishop that reaches it), and until then it stands still.

   Where the trigger stands (testsAfter): a knight, rook or queen that has just moved quietly has an
   empty step square, the square it came from or one it slid over, so the quick check fails after
   any such move: only a capture or a pawn move (a promotion included) can complete a boxed lock,
   and those already ask the lock detector. A bishop that has just moved has that square empty
   beside it, so it is no still bishop. A king that has just stepped can step back to the square it
   came from (an enemy pawn attacking it would have been a check, after which the lock detector is
   asked), so its frozen level fails. A castle is the one move that leaves the king's square or the
   rook's next to it filled: it leaves the two on g1 and f1 or on c1 and d1 (g8, f8, c8, d8), where
   the king holds nothing; the rook then has its king beside it and is not boxed. */
const BOX = new Int32Array(8);
const X_WHITE = 0, X_BLACK = 2, X_WHITE_STEPS = 4, X_BLACK_STEPS = 6;
// The boxed pieces of the last level that did not leak, and (lockSets) where the level that proves
// a side records its certificate.
let netBoxedL = 0, netBoxedH = 0, boxedRecord = null;
// The still bishops of that level, and the kings that may hold a boxed piece's step square when
// frozen (see boxedTest).
let netStillL = 0, netStillH = 0, kingWallWhite = false, kingWallBlack = false;

/** The still bishops among bishops bL/bH: every diagonal neighbour held for good by heldL/heldH
    (fixed pawns and boxed pieces of their colour) or by another still bishop, and out of the enemy
    king's and bishops' reach (reachL/reachH). Such a bishop never moves and is never taken (a pawn
    taking it fails the bishop contact test). The largest such set, as [lo, hi]. */
function stillBishops(bL, bH, heldL, heldH, reachL, reachH) {
  let sL = bL & ~reachL, sH = bH & ~reachH;
  for (;;) {
    let nL = 0, nH = 0, m = sL;
    const hL = heldL | sL, hH = heldH | sH;
    while (m) { const b = m & -m; m ^= b; if (((diagonalLo(b, 0) & ~hL) | (diagonalHi(b, 0) & ~hH)) === 0) nL |= b; }
    m = sH;
    while (m) { const b = m & -m; m ^= b; if (((diagonalLo(0, b) & ~hL) | (diagonalHi(0, b) & ~hH)) === 0) nH |= b; }
    if (nL === sL && nH === sH) return [sL, sH];
    sL = nL; sH = nH;
  }
}
let stepLo = 0, stepHi = 0;

/** Is every knight, rook and queen of one side boxed in by its own pawns and pieces (ownL/ownH)?
    Their step squares go to stepLo/stepHi. */
function boxedIn(nL, nH, rL, rH, qL, qH, ownL, ownH) {
  let sL = 0, sH = 0;
  const oL = rL | qL, oH = rH | qH;
  if (oL | oH) {                    // rooks' and queens' orthogonal neighbours
    sL = sideways(oL) | northLo(oL) | southLo(oL, oH); sH = sideways(oH) | northHi(oL, oH) | southHi(oH);
    if ((sL & ~ownL) | (sH & ~ownH)) return false;
    if (qL | qH) {                  // queens' diagonal neighbours
      const dL = diagonalLo(qL, qH), dH = diagonalHi(qL, qH);
      if ((dL & ~ownL) | (dH & ~ownH)) return false;
      sL |= dL; sH |= dH;
    }
  }
  if (nL | nH) {                    // knights' squares
    const one = sideways(nL), oneH = sideways(nH), two = sideways2(nL), twoH = sideways2(nH);
    const kL = (one << 16) | ((one >>> 16) | (oneH << 16)) | (two << 8) | ((two >>> 8) | (twoH << 24));
    const kH = ((oneH << 16) | (one >>> 16)) | (oneH >>> 16) | ((twoH << 8) | (two >>> 24)) | (twoH >>> 8);
    if ((kL & ~ownL) | (kH & ~ownH)) return false;
    sL |= kL; sH |= kH;
  }
  stepLo = sL; stepHi = sH;
  return true;
}

/** One level with boxed pieces (king frL/frH frozen; 0: none), up to the mating net: true when the
    structure leaks whichever side is flagged; otherwise the net's sets are left as by the levels above. */
function boxedLevelLeaks(frL, frH) {
  const c = census, x = BOX;
  const wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
  const wkL = c[C_WHITE_KING], wkH = c[C_WHITE_KING + 1], bkL = c[C_BLACK_KING], bkH = c[C_BLACK_KING + 1];
  const wxL = x[X_WHITE], wxH = x[X_WHITE + 1], bxL = x[X_BLACK], bxH = x[X_BLACK + 1];
  const frozenWhite = ((frL & wkL) | (frH & wkH)) !== 0;
  const frozenBlack = !frozenWhite && (frL | frH) !== 0;
  const nearFrozenBlackL = frozenBlack ? zoneLo(bkL, bkH) : 0, nearFrozenBlackH = frozenBlack ? zoneHi(bkL, bkH) : 0;
  const nearFrozenWhiteL = frozenWhite ? zoneLo(wkL, wkH) : 0, nearFrozenWhiteH = frozenWhite ? zoneHi(wkL, wkH) : 0;

  let wConeL = wpL, wConeH = wpH, bConeL = bpL, bConeH = bpH;
  let wFixedL = wpL, wFixedH = wpH, bFixedL = bpL, bFixedH = bpH;
  let wKingL = wkL, wKingH = wkH, bKingL = bkL, bKingH = bkH;
  let wBishL = c[C_WHITE_BISHOPS], wBishH = c[C_WHITE_BISHOPS + 1];
  let bBishL = c[C_BLACK_BISHOPS], bBishH = c[C_BLACK_BISHOPS + 1];
  let bTakeL = bkL, bTakeH = bkH, wTakeL = wkL, wTakeH = wkH;
  let boxedL = 0, boxedH = 0;
  for (;;) {
    // boxed = white pieces out of Black's king and bishop reach | black pieces out of White's
    boxedL = (wxL & ~(bKingL | bBishL)) | (bxL & ~(wKingL | wBishL));
    boxedH = (wxH & ~(bKingH | bBishH)) | (bxH & ~(wKingH | wBishH));
    const wWallL = (wpL & ~bTakeL) | frL | boxedL, wWallH = (wpH & ~bTakeH) | frH | boxedH;
    const bWallL = (bpL & ~wTakeL) | frL | boxedL, bWallH = (bpH & ~wTakeH) | frH | boxedH;
    let tL = bWallL | wFixedL, tH = bWallH | wFixedH;
    const nwFixedL = wFixedL & wWallL & southLo(tL, tH), nwFixedH = wFixedH & wWallH & southHi(tH);
    tL = wWallL | bFixedL; tH = wWallH | bFixedH;
    const nbFixedL = bFixedL & bWallL & northLo(tL), nbFixedH = bFixedH & bWallH & northHi(tL, tH);
    fillNorth(wConeL, wConeH, ~bWallL, ~bWallH); const nwConeL = fillLo, nwConeH = fillHi;
    fillSouth(bConeL, bConeH, ~wWallL, ~wWallH); const nbConeL = fillLo, nbConeH = fillHi;
    const bHitL = sideways(southLo(nbFixedL, nbFixedH)), bHitH = sideways(southHi(nbFixedH));
    const wHitL = sideways(northLo(nwFixedL)), wHitH = sideways(northHi(nwFixedL, nwFixedH));
    // Own boxed pieces and still bishops (as of the sets before this pass) are squares the king never steps to.
    const [wsbL, wsbH] = stillBishops(c[C_WHITE_BISHOPS], c[C_WHITE_BISHOPS + 1], nwFixedL | (wxL & boxedL), nwFixedH | (wxH & boxedH), bKingL | bBishL, bKingH | bBishH);
    const [bsbL, bsbH] = stillBishops(c[C_BLACK_BISHOPS], c[C_BLACK_BISHOPS + 1], nbFixedL | (bxL & boxedL), nbFixedH | (bxH & boxedH), wKingL | wBishL, wKingH | wBishH);
    const mwL = ~(nwFixedL | bHitL | nearFrozenBlackL | (wxL & boxedL) | wsbL), mwH = ~(nwFixedH | bHitH | nearFrozenBlackH | (wxH & boxedH) | wsbH);
    const mbL = ~(nbFixedL | wHitL | nearFrozenWhiteL | (bxL & boxedL) | bsbL), mbH = ~(nbFixedH | wHitH | nearFrozenWhiteH | (bxH & boxedH) | bsbH);
    let nwKingL = wKingL, nwKingH = wKingH, nbKingL = bKingL, nbKingH = bKingH;
    for (;;) {
      const aL = nwKingL | (zoneLo(nwKingL, nwKingH) & mwL), aH = nwKingH | (zoneHi(nwKingL, nwKingH) & mwH);
      const dL = nbKingL | (zoneLo(nbKingL, nbKingH) & mbL), dH = nbKingH | (zoneHi(nbKingL, nbKingH) & mbH);
      if (aL === nwKingL && aH === nwKingH && dL === nbKingL && dH === nbKingH) break;
      nwKingL = aL; nwKingH = aH; nbKingL = dL; nbKingH = dH;
    }
    let nwBishL = wBishL, nwBishH = wBishH, nbBishL = bBishL, nbBishH = bBishH;
    if (nwBishL | nwBishH | nbBishL | nbBishH) {
      const mL = ~(nwFixedL | nbFixedL), mH = ~(nwFixedH | nbFixedH);
      for (;;) { const aL = nwBishL | (diagonalLo(nwBishL, nwBishH) & mL), aH = nwBishH | (diagonalHi(nwBishL, nwBishH) & mH);
        const dL = nbBishL | (diagonalLo(nbBishL, nbBishH) & mL), dH = nbBishH | (diagonalHi(nbBishL, nbBishH) & mH);
        if (aL === nwBishL && aH === nwBishH && dL === nbBishL && dH === nbBishH) break;
        nwBishL = aL; nwBishH = aH; nbBishL = dL; nbBishH = dH; }
    }
    tL = bTakeL | nbKingL; tH = bTakeH | nbKingH;
    fillSouth(tL & ~bWallL, tH & ~bWallH, ~bWallL, ~bWallH);
    const nbTakeL = tL | southLo(fillLo, fillHi), nbTakeH = tH | southHi(fillHi);
    tL = wTakeL | nwKingL; tH = wTakeH | nwKingH;
    fillNorth(tL & ~wWallL, tH & ~wWallH, ~wWallL, ~wWallH);
    const nwTakeL = tL | northLo(fillLo), nwTakeH = tH | northHi(fillLo, fillHi);
    const changed =
      (nwConeL ^ wConeL) | (nwConeH ^ wConeH) | (nbConeL ^ bConeL) | (nbConeH ^ bConeH) |
      (nwFixedL ^ wFixedL) | (nwFixedH ^ wFixedH) | (nbFixedL ^ bFixedL) | (nbFixedH ^ bFixedH) |
      (nwKingL ^ wKingL) | (nwKingH ^ wKingH) | (nbKingL ^ bKingL) | (nbKingH ^ bKingH) |
      (nwBishL ^ wBishL) | (nwBishH ^ wBishH) | (nbBishL ^ bBishL) | (nbBishH ^ bBishH) |
      (nbTakeL ^ bTakeL) | (nbTakeH ^ bTakeH) | (nwTakeL ^ wTakeL) | (nwTakeH ^ wTakeH);
    wConeL = nwConeL; wConeH = nwConeH; bConeL = nbConeL; bConeH = nbConeH;
    wFixedL = nwFixedL; wFixedH = nwFixedH; bFixedL = nbFixedL; bFixedH = nbFixedH;
    wKingL = nwKingL; wKingH = nwKingH; bKingL = nbKingL; bKingH = nbKingH;
    wBishL = nwBishL; wBishH = nwBishH; bBishL = nbBishL; bBishH = nbBishH;
    bTakeL = nbTakeL; bTakeH = nbTakeH; wTakeL = nwTakeL; wTakeH = nwTakeH;
    if (!changed) break;
  }
  // The boxed pieces of the fixed point (the loop's last pass computed them from the sets before it).
  boxedL = (wxL & ~(bKingL | bBishL)) | (bxL & ~(wKingL | wBishL));
  boxedH = (wxH & ~(bKingH | bBishH)) | (bxH & ~(wKingH | wBishH));
  // A pawn can still promote.
  if ((wConeH & RANK_8) | (bConeL & RANK_1)) return true;
  // A white pawn can capture on a square a black pawn may reach or a black piece holds.
  let tL = sideways(wConeL), tH = sideways(wConeH);
  if ((northLo(tL) & (bConeL | bxL)) | (northHi(tL, tH) & (bConeH | bxH))) return true;
  // A black pawn can capture a white piece.
  tL = sideways(bConeL); tH = sideways(bConeH);
  if ((southLo(tL, tH) & wxL) | (southHi(tH) & wxH)) return true;
  // The frozen king can move after all.
  if (frozenWhite && ((wKingL ^ wkL) | (wKingH ^ wkH))) return true;
  if (frozenBlack && ((bKingL ^ bkL) | (bKingH ^ bkH))) return true;
  // A bishop is diagonally next to a square an enemy pawn may reach.
  if ((diagonalLo(wBishL, wBishH) & bConeL) | (diagonalHi(wBishL, wBishH) & bConeH)) return true;
  if ((diagonalLo(bBishL, bBishH) & wConeL) | (diagonalHi(bBishL, bBishH) & wConeH)) return true;
  // A piece has a step square not held by a fixed pawn, a boxed piece or a still bishop of its
  // colour, or by its frozen king (where a king may be such a wall: kingWallWhite, kingWallBlack).
  const [wsbL, wsbH] = stillBishops(c[C_WHITE_BISHOPS], c[C_WHITE_BISHOPS + 1], wFixedL | (wxL & boxedL), wFixedH | (wxH & boxedH), bKingL | bBishL, bKingH | bBishH);
  const [bsbL, bsbH] = stillBishops(c[C_BLACK_BISHOPS], c[C_BLACK_BISHOPS + 1], bFixedL | (bxL & boxedL), bFixedH | (bxH & boxedH), wKingL | wBishL, wKingH | wBishH);
  const wkwL = frozenWhite && kingWallWhite ? wkL : 0, wkwH = frozenWhite && kingWallWhite ? wkH : 0;
  const bkwL = frozenBlack && kingWallBlack ? bkL : 0, bkwH = frozenBlack && kingWallBlack ? bkH : 0;
  const wsL = x[X_WHITE_STEPS], wsH = x[X_WHITE_STEPS + 1], bsL = x[X_BLACK_STEPS], bsH = x[X_BLACK_STEPS + 1];
  if ((wsL & ~(wFixedL | (wxL & boxedL) | wsbL | wkwL)) | (wsH & ~(wFixedH | (wxH & boxedH) | wsbH | wkwH))) return true;
  if ((bsL & ~(bFixedL | (bxL & boxedL) | bsbL | bkwL)) | (bsH & ~(bFixedH | (bxH & boxedH) | bsbH | bkwH))) return true;

  netWConeL = wConeL; netWConeH = wConeH; netBConeL = bConeL; netBConeH = bConeH;
  netWKingL = wKingL; netWKingH = wKingH; netBKingL = bKingL; netBKingH = bKingH;
  netWBishL = wBishL; netWBishH = wBishH; netBBishL = bBishL; netBBishH = bBishH;
  netWFixedL = wFixedL; netWFixedH = wFixedH; netBFixedL = bFixedL; netBFixedH = bFixedH;
  netBoxedL = boxedL; netBoxedH = boxedH;
  netStillL = wsbL | bsbL; netStillH = wsbH | bsbH;
  return false;
}

/** The lock detector with knights, rooks or queens on the board: of the sides in `ask`, those it
    proves (0 at once unless every such piece is boxed in by its own men). */
function boxedTest(pos, ask) {
  const lo = pos.lo, hi = pos.hi;
  const wnL = lo[WHITE | KNIGHT], wnH = hi[WHITE | KNIGHT], wrL = lo[WHITE | ROOK], wrH = hi[WHITE | ROOK];
  const wqL = lo[WHITE | QUEEN], wqH = hi[WHITE | QUEEN];
  const bnL = lo[BLACK | KNIGHT], bnH = hi[BLACK | KNIGHT], brL = lo[BLACK | ROOK], brH = hi[BLACK | ROOK];
  const bqL = lo[BLACK | QUEEN], bqH = hi[BLACK | QUEEN];
  // A king may hold a step square (when frozen) only if its side has no castling right left (a
  // castling rook may stand beside its king, Chess960, and castling moves it) and if it does not
  // stand where a castle leaves it beside its rook (g1 with a rook on f1, c1 with one on d1; g8,
  // f8, c8, d8): the static tests are not asked after a castle (testsAfter), so no lock may need it.
  const wkL = lo[WHITE | KING], bkH = hi[BLACK | KING];
  kingWallWhite = (pos.castling & 3) === 0 && (wrL & (((wkL & 0x40) >>> 1) | ((wkL & 0x04) << 1))) === 0;
  kingWallBlack = (pos.castling & 12) === 0 && (brH & (((bkH & 0x40000000) >>> 1) | ((bkH & 0x04000000) << 1))) === 0;
  const wxL = wnL | wrL | wqL, wxH = wnH | wrH | wqH;
  const wownL = lo[WHITE | PAWN] | wxL | lo[WHITE | BISHOP] | (kingWallWhite ? wkL : 0);
  const wownH = hi[WHITE | PAWN] | wxH | hi[WHITE | BISHOP] | (kingWallWhite ? hi[WHITE | KING] : 0);
  const bxL = bnL | brL | bqL, bxH = bnH | brH | bqH;
  const bownL = lo[BLACK | PAWN] | bxL | lo[BLACK | BISHOP] | (kingWallBlack ? lo[BLACK | KING] : 0);
  const bownH = hi[BLACK | PAWN] | bxH | hi[BLACK | BISHOP] | (kingWallBlack ? bkH : 0);
  // A first look: a rook or queen with a square beside it (east or west) not held by its own men.
  // In a game that ends it nearly always (96% of chasolver's Lichess positions with such pieces),
  // with no shift across the two words.
  const woL = wrL | wqL, woH = wrH | wqH, boL = brL | bqL, boH = brH | bqH;
  if (((((woL << 1) & NOT_FILE_A) | ((woL >>> 1) & NOT_FILE_H)) & ~wownL) | ((((woH << 1) & NOT_FILE_A) | ((woH >>> 1) & NOT_FILE_H)) & ~wownH) |
      ((((boL << 1) & NOT_FILE_A) | ((boL >>> 1) & NOT_FILE_H)) & ~bownL) | ((((boH << 1) & NOT_FILE_A) | ((boH >>> 1) & NOT_FILE_H)) & ~bownH)) return 0;
  if (!boxedIn(wnL, wnH, wrL, wrH, wqL, wqH, wownL, wownH)) return 0;
  const wsL = stepLo, wsH = stepHi;
  if (!boxedIn(bnL, bnH, brL, brH, bqL, bqH, bownL, bownH)) return 0;
  if (pos.ep !== NO_SQUARE) return 0;
  takeCensus(pos);
  const x = BOX;
  x[X_WHITE] = wxL; x[X_WHITE + 1] = wxH; x[X_BLACK] = bxL; x[X_BLACK + 1] = bxH;
  x[X_WHITE_STEPS] = wsL; x[X_WHITE_STEPS + 1] = wsH; x[X_BLACK_STEPS] = stepLo; x[X_BLACK_STEPS + 1] = stepHi;
  const occL = wxL | bxL, occH = wxH | bxH;
  let open = ask;
  for (let level = 0; level < 3 && open; level++) {
    let frL = 0, frH = 0;
    if (level) {
      const c = census, kingAt = level === 1 ? C_WHITE_KING : C_BLACK_KING;
      frL = c[kingAt]; frH = c[kingAt + 1];
      const wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
      const pawnL = northLo(wpL) | southLo(bpL, bpH), pawnH = northHi(wpL, wpH) | southHi(bpH);
      // its own knights, rooks, queens and bishops may hold its neighbours too (checked in the level)
      const ownL = level === 1 ? wxL | c[C_WHITE_BISHOPS] : bxL | c[C_BLACK_BISHOPS];
      const ownH = level === 1 ? wxH | c[C_WHITE_BISHOPS + 1] : bxH | c[C_BLACK_BISHOPS + 1];
      const heldL = wpL | bpL | sideways(pawnL) | ownL, heldH = wpH | bpH | sideways(pawnH) | ownH, sq = firstSquare(frL, frH);
      if ((KING_STEPS[2 * sq] & ~heldL) | (KING_STEPS[2 * sq + 1] & ~heldH)) continue;
    }
    if (boxedLevelLeaks(frL, frH)) continue;
    const was = open;
    if ((open & FLAGGED_WHITE) && !netLeaks(WHITE, occL, occH)) open &= ~FLAGGED_WHITE;
    if ((open & FLAGGED_BLACK) && !netLeaks(BLACK, occL, occH)) open &= ~FLAGGED_BLACK;
    if (boxedRecord && open !== was) boxedRecord.push({ ...levelSets(frL, frH), boxed: [netBoxedL, netBoxedH], still: [netStillL, netStillH] });
  }
  return ask & ~open;
}

/** The lock detector: can `flagged` never be mated, by the structure of pawns, kings and bishops? */
function lockTest(pos, flagged) {
  return pos.ep === NO_SQUARE && lockBoard(pos.lo, pos.hi, pos.side, pos.castling, flagged === WHITE ? FLAGGED_WHITE : FLAGGED_BLACK) !== 0;
}

/** The levels after the first, out of line (most calls return before them): the frozen kings'
    levels (no open pair: the open-pair rule has nothing to split). Of the sides in `ask`, those
    proven. */
function lockTestRest(ask) {
  const c = census;
  const wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
  // Squares held or attacked by some pawn: a frozen king needs all its neighbours among them.
  const pawnL = northLo(wpL) | southLo(bpL, bpH), pawnH = northHi(wpL, wpH) | southHi(bpH);
  const heldL = wpL | bpL | sideways(pawnL), heldH = wpH | bpH | sideways(pawnH);
  let open = ask;
  for (let kingAt = C_WHITE_KING; kingAt <= C_BLACK_KING; kingAt += 2) {   // White's king frozen, then Black's
    const kL = c[kingAt], kH = c[kingAt + 1], sq = firstSquare(kL, kH);
    if ((KING_STEPS[2 * sq] & ~heldL) | (KING_STEPS[2 * sq + 1] & ~heldH)) continue;
    open = lockLeaks2(open, kL, kH);
    if (!open) return ask;
  }
  return ask & ~open;
}

/** The sets of the last level computed (the net's variables), as lockSets returns them. */
function levelSets(frL, frH) {
  return {
    wCone: [netWConeL, netWConeH], bCone: [netBConeL, netBConeH],
    wFixed: [netWFixedL, netWFixedH], bFixed: [netBFixedL, netBFixedH],
    wKing: [netWKingL, netWKingH], bKing: [netBKingL, netBKingH],
    wBish: [netWBishL, netWBishH], bBish: [netBBishL, netBBishH],
    frozen: [frL, frH],
  };
}

/** The certificate itself, for tests and for showing a lock: null when the lock detector does not
    prove `flagged` unable to be mated, otherwise the sets of the level that proves it, each a
    [lo, hi] pair of words: the pawns' cones (wCone, bCone: every square a pawn may still reach),
    the pawns that can never move (wFixed, bFixed), the kings' reaches (wKing, bKing), the bishops'
    reaches (wBish, bBish), and the frozen king's square (frozen; [0, 0] when both kings are free).
    With knights, rooks or queens on the board (the second version) also boxed: the boxed ones no
    enemy king or bishop reaches. A lock proven by the open-pair rule gives { families, frozen }:
    one set of sets per family, each with its pairs ('A', 'B' or 'C' for each pair).
    It computes the levels again, so it costs a few lock tests; the arbiter never calls it. */
function lockSets(pos, flagged, first = false) {
  if (first) {               // the first version's certificate: its detector, without the second version's rules
    if (!coreLockTest(pos, flagged)) return null;
    takeCensus(pos);
    GUARD = false;
    try { return levelsSets(flagged, frozenLevels()); } finally { GUARD = true; }
  }
  if (!lockTest(pos, flagged)) return tempoStalemate(pos, flagged) ? { tempo: true } : null;
  // The forced step: the certificate of the position after it.
  const after = forcedStep(pos);
  if (after !== null) return { forced: lockSets(after, flagged) };
  const lo = pos.lo, hi = pos.hi;
  if (lo[WHITE | KNIGHT] | hi[WHITE | KNIGHT] | lo[BLACK | KNIGHT] | hi[BLACK | KNIGHT] |
      lo[WHITE | ROOK] | hi[WHITE | ROOK] | lo[BLACK | ROOK] | hi[BLACK | ROOK] |
      lo[WHITE | QUEEN] | hi[WHITE | QUEEN] | lo[BLACK | QUEEN] | hi[BLACK | QUEEN]) {
    boxedRecord = [];
    boxedTest(pos, flagged === WHITE ? FLAGGED_WHITE : FLAGGED_BLACK);
    const found = boxedRecord; boxedRecord = null;
    if (found.length === 1) return found[0];
    throw new Error('lockSets: the lock test and its boxed levels disagree');
  }
  takeCensus(pos);
  const levels = frozenLevels(), sets = levelsSets(flagged, levels);
  if (sets) return sets;
  // Proven by the open-pair rule: every family of the level that proves it.
  const k = gapPairs(), bit = flagged === WHITE ? FLAGGED_WHITE : FLAGGED_BLACK;
  for (const [frL, frH] of levels) {
    gapRecord = [];
    const ok = k <= MAX_GAP_PAIRS && gapLevel(bit, k, frL, frH) === bit;
    const families = gapRecord; gapRecord = null;
    if (ok) return { families, frozen: [frL, frH] };
  }
  // Proven by the stuck mater: no sets, the game ends at the mater's next turn.
  if (materStuck(pos, flagged)) return { stuck: true };
  throw new Error('lockSets: the lock test and its levels disagree');
}

/** The levels a certificate may come from (from the census): both kings free, then each king frozen
    whose neighbours some pawn holds or attacks. */
function frozenLevels() {
  const c = census;
  const wpL = c[C_WHITE_PAWNS], wpH = c[C_WHITE_PAWNS + 1], bpL = c[C_BLACK_PAWNS], bpH = c[C_BLACK_PAWNS + 1];
  const pawnL = northLo(wpL) | southLo(bpL, bpH), pawnH = northHi(wpL, wpH) | southHi(bpH);
  const heldL = wpL | bpL | sideways(pawnL), heldH = wpH | bpH | sideways(pawnH);
  const levels = [[0, 0]];
  for (let kingAt = C_WHITE_KING; kingAt <= C_BLACK_KING; kingAt += 2) {
    const kL = c[kingAt], kH = c[kingAt + 1], sq = firstSquare(kL, kH);
    if (!((KING_STEPS[2 * sq] & ~heldL) | (KING_STEPS[2 * sq + 1] & ~heldH))) levels.push([kL, kH]);
  }
  return levels;
}
/** The sets of the first level that proves the lock, or null. */
function levelsSets(flagged, levels) {
  for (const [frL, frH] of levels) {
    if (lockLeaks(flagged, frL, frH)) continue;
    return levelSets(frL, frH);
  }
  return null;
}

/** The first version's lock detector alone (the rules of the scalachess patch's Lock.scala and of
    lock/, the detector in 23 languages): the levels above, without the open-pair rule and boxed
    pieces. For lock/positions.tsv and the lock tab's explorer; the ladder asks lockTest. */
function coreLockTest(pos, flagged) {
  const lo = pos.lo, hi = pos.hi;
  if (lo[WHITE | KNIGHT] | hi[WHITE | KNIGHT] | lo[BLACK | KNIGHT] | hi[BLACK | KNIGHT] |
      lo[WHITE | ROOK] | hi[WHITE | ROOK] | lo[BLACK | ROOK] | hi[BLACK | ROOK] |
      lo[WHITE | QUEEN] | hi[WHITE | QUEEN] | lo[BLACK | QUEEN] | hi[BLACK | QUEEN]) return false;
  if (pos.ep !== NO_SQUARE) return false;
  if (twinBishops(lo[WHITE | BISHOP], hi[WHITE | BISHOP]) || twinBishops(lo[BLACK | BISHOP], hi[BLACK | BISHOP])) return false;
  takeCensus(pos);
  GUARD = false;
  try {
    if (!lockLeaks(flagged, 0, 0)) return true;
    return lockTestRest(flagged === WHITE ? FLAGGED_WHITE : FLAGGED_BLACK) !== 0;
  } finally { GUARD = true; }
}

/* ─── The stuck mater (second version) ─────────────────────────────────────────────────────

   With the flagged side to move, the game may end at the mater's very next turn: whatever the
   flagged side plays, the mater has no legal move (a stalemate, or a mate of the mater). Then the
   flagged side is never mated. Proven from the bitboards alone, for kings and pawns (no bishop):
     - the flagged side has no pawn capture now (so its pawns that cannot push stay where they are);
     - every pawn of the mater's is blocked by a man that stays (a flagged pawn, which cannot leave
       without a capture, or a man of its own) and attacks no flagged man;
     - each square next to the mater's king holds a man of its own, or is attacked by a flagged pawn
       that has no move now, or holds a flagged pawn defended by such a pawn;
     - no push of the flagged side's lands where a mater's pawn attacks or next to the mater's king,
       and no double push gives the mater an en passant capture;
     - the flagged side is not mated now: in a pawn's check, its king has a square to step to.
   One flagged move, then a mater without a move: nothing is searched. */
function materStuck(pos, flagged) {
  if (pos.side !== flagged || !GUARD || pos.ep !== NO_SQUARE) return false;   // an en passant capture is a move too
  const lo = pos.lo, hi = pos.hi, mater = flagged ^ WHITE;
  // kings and pawns only
  if (lo[WHITE | BISHOP] | hi[WHITE | BISHOP] | lo[BLACK | BISHOP] | hi[BLACK | BISHOP] |
      lo[WHITE | KNIGHT] | hi[WHITE | KNIGHT] | lo[BLACK | KNIGHT] | hi[BLACK | KNIGHT] |
      lo[WHITE | ROOK] | hi[WHITE | ROOK] | lo[BLACK | ROOK] | hi[BLACK | ROOK] |
      lo[WHITE | QUEEN] | hi[WHITE | QUEEN] | lo[BLACK | QUEEN] | hi[BLACK | QUEEN]) return false;
  const white = flagged === WHITE;
  const fpL = lo[flagged | PAWN], fpH = hi[flagged | PAWN], mpL = lo[mater | PAWN], mpH = hi[mater | PAWN];
  const fkL = lo[flagged | KING], fkH = hi[flagged | KING], mkL = lo[mater | KING], mkH = hi[mater | KING];
  const occL = fpL | mpL | fkL | mkL, occH = fpH | mpH | fkH | mkH;
  // A mater's pawn with an empty square in front can never be stuck (rule 2 below); then only a flagged
  // side that is stalemated now is left to find, which a flagged push rules out at once.
  const freeL = white ? southLo(mpL, mpH) & ~occL : northLo(mpL) & ~occL, freeH = white ? southHi(mpH) & ~occH : northHi(mpL, mpH) & ~occH;
  if (freeL | freeH) {
    const fwL = white ? northLo(fpL) : southLo(fpL, fpH), fwH = white ? northHi(fpL, fpH) : southHi(fpH);
    if ((fwL & ~occL) | (fwH & ~occH)) return false;
  }
  // pawn attacks (White's go north, Black's south) and forward squares
  const fAtkL = white ? sideways(northLo(fpL)) : sideways(southLo(fpL, fpH)), fAtkH = white ? sideways(northHi(fpL, fpH)) : sideways(southHi(fpH));
  const mAtkL = white ? sideways(southLo(mpL, mpH)) : sideways(northLo(mpL)), mAtkH = white ? sideways(southHi(mpH)) : sideways(northHi(mpL, mpH));
  const fFwdL = white ? northLo(fpL) : southLo(fpL, fpH), fFwdH = white ? northHi(fpL, fpH) : southHi(fpH);
  const mFwdL = white ? southLo(mpL, mpH) : northLo(mpL), mFwdH = white ? southHi(mpH) : northHi(mpL, mpH);
  // 1. the flagged side has no pawn capture now
  if ((fAtkL & (mpL | mkL)) | (fAtkH & (mpH | mkH))) return false;
  // the flagged pushes: single, and double from the start rank (through rank 3 / 6)
  const sgL = fFwdL & ~occL, sgH = fFwdH & ~occH;
  const dbL = white ? northLo(sgL & 0x00ff0000) & ~occL : southLo(0, sgH & 0x0000ff00) & ~occL;
  const dbH = white ? northHi(sgL & 0x00ff0000, 0) & ~occH : southHi(sgH & 0x0000ff00) & ~occH;
  const pushL = sgL | dbL, pushH = sgH | dbH, pushes = (pushL | pushH) !== 0;
  // the flagged king's steps now (no bishop: exact): not onto its pawns, the mater's pawn attacks, next to the mater's king
  const mk = firstSquare(mkL, mkH), nL = KING_STEPS[2 * mk], nH = KING_STEPS[2 * mk + 1];
  const fk = firstSquare(fkL, fkH);
  const kdL = KING_STEPS[2 * fk] & ~fpL & ~mAtkL & ~nL, kdH = KING_STEPS[2 * fk + 1] & ~fpH & ~mAtkH & ~nH;
  const inCheck = ((fkL & mAtkL) | (fkH & mAtkH)) !== 0;
  if (inCheck && !(kdL | kdH)) return false;                       // mated now (a pawn's check is met by the king alone here)
  const stays = pushes && !inCheck;                                // a pawn moves instead: the king stays
  if (!(kdL | kdH) && !stays) return true;                         // no legal move, no check: stalemate now
  // where the flagged king may stand after its move, and the squares next to all of them
  let covL = -1, covH = -1;
  if (stays) { covL &= KING_STEPS[2 * fk]; covH &= KING_STEPS[2 * fk + 1]; }
  for (let xL = kdL, xH = kdH; xL | xH;) {
    let d; if (xL) { d = 31 - Math.clz32(xL & -xL); xL &= xL - 1; } else { d = 63 - Math.clz32(xH & -xH); xH &= xH - 1; }
    covL &= KING_STEPS[2 * d]; covH &= KING_STEPS[2 * d + 1];
  }
  // 2. the mater's pawns: blocked by men that stay (pawns, its own king; the flagged king only if it never moves)
  const kingFixed = !(kdL | kdH);
  const blkL = fpL | mpL | mkL | (kingFixed ? fkL : 0), blkH = fpH | mpH | mkH | (kingFixed ? fkH : 0);
  if ((mFwdL & ~blkL) | (mFwdH & ~blkH)) return false;
  if ((mAtkL & fpL) | (mAtkH & fpH)) return false;                 // and they attack no flagged pawn
  // the flagged pawns that cannot move this turn (forward square occupied) keep their attacks
  const stL = fpL & (white ? southLo(fFwdL & occL, fFwdH & occH) : northLo(fFwdL & occL)),
        stH = fpH & (white ? southHi(fFwdH & occH) : northHi(fFwdL & occL, fFwdH & occH));
  const sAtkL = white ? sideways(northLo(stL)) : sideways(southLo(stL, stH)), sAtkH = white ? sideways(northHi(stL, stH)) : sideways(southHi(stH));
  // 3. every square next to the mater's king: its own pawn, attacked by such a pawn, or next to the flagged king wherever it goes
  const okL = mpL | sAtkL | covL, okH = mpH | sAtkH | covH;
  if ((nL & ~okL) | (nH & ~okH)) return false;
  // 4. no push lands where a mater's pawn attacks or next to its king, and no double push allows en passant
  if ((pushL & (mAtkL | nL)) | (pushH & (mAtkH | nH))) return false;
  if ((dbL & sideways(mpL)) | (dbH & sideways(mpH))) return false;
  return true;
}

/* ─── The stuck mater, move by move (the second version) ──────────────────────────────────

   With the flagged side to move and a mater of a king and pawns only: when every move of the
   flagged side leaves the mater without a legal move, the game ends at the mater's turn (a
   stalemate, or a mate of the mater) and the flagged side is never mated. There a search with
   many flagged moves (a bishop free to go anywhere, a king free to step) runs out of its budget
   before it has tried them all, though each is over at once: the lock-like rows of group D
   (chasolver's list of 19 November: 183 rows, 175 of them proven here; of the 8 left, in 6 one
   move leads to a lock, in 2 the mater has a bishop).

   Decided on the bitboards; no move is made and no position searched. With a mater of a king and
   pawns no flagged man is pinned, and the flagged king's steps are exact: not onto its own men,
   not where a mater pawn or the mater's king attacks. In a pawn's check the flagged side has those
   steps and the captures of the checking pawn (en passant too). For each move the bitboards after
   it are written out, and the mater's legal moves looked for: a king's step to a square the
   flagged side neither attacks nor defends, its sliders seeing through the king's own square; a
   pawn's push, capture or en passant capture, a pinned pawn only along its pin, and in check only
   onto the checking man or between it and the king. The en passant capture is counted even where
   a horizontal pin forbids it, so the answer "stuck" is always right. No answer (false) with a
   castling right of the flagged side's, two mater pawns with an empty square ahead, or two flagged
   men a mater pawn can take (no single move mends either). */

/* the bitboards after a flagged move, and the lines a pinned mater pawn may move along */
const AFTER_LO = new Int32Array(16), AFTER_HI = new Int32Array(16);
const PIN_LO = new Int32Array(64), PIN_HI = new Int32Array(64);
/* the squares a pawn of colour `white` attacks from the squares of (lo, hi): through pawnLo / pawnHi */
let pawnLo = 0, pawnHi = 0;
function pawnAttacks(lo, hi, white) {
  if (white) { pawnLo = sideways(northLo(lo)); pawnHi = sideways(northHi(lo, hi)); }
  else { pawnLo = sideways(southLo(lo, hi)); pawnHi = sideways(southHi(hi)); }
}
/* every square colour `by` attacks or defends with the bitboards (lo, hi), the board occupied as
   (occLo, occHi): through atkLo / atkHi */
let atkLo = 0, atkHi = 0;
function attackSet(lo, hi, by, occLo, occHi) {
  pawnAttacks(lo[by | PAWN], hi[by | PAWN], by === WHITE);
  let aL = pawnLo, aH = pawnHi;
  const k = 2 * firstSquare(lo[by | KING], hi[by | KING]);
  aL |= KING_STEPS[k]; aH |= KING_STEPS[k + 1];
  let sL = lo[by | KNIGHT], sH = hi[by | KNIGHT];
  while (sL | sH) {
    let q; if (sL) { q = lowestBit(sL); sL &= sL - 1; } else { q = 32 + lowestBit(sH); sH &= sH - 1; }
    aL |= KNIGHT_STEPS[2 * q]; aH |= KNIGHT_STEPS[2 * q + 1];
  }
  sL = lo[by | BISHOP] | lo[by | QUEEN]; sH = hi[by | BISHOP] | hi[by | QUEEN];
  while (sL | sH) {
    let q; if (sL) { q = lowestBit(sL); sL &= sL - 1; } else { q = 32 + lowestBit(sH); sH &= sH - 1; }
    bishopRay(q, occLo, occHi); aL |= rayLo; aH |= rayHi;
  }
  sL = lo[by | ROOK] | lo[by | QUEEN]; sH = hi[by | ROOK] | hi[by | QUEEN];
  while (sL | sH) {
    let q; if (sL) { q = lowestBit(sL); sL &= sL - 1; } else { q = 32 + lowestBit(sH); sH &= sH - 1; }
    rookRay(q, occLo, occHi); aL |= rayLo; aH |= rayHi;
  }
  atkLo = aL; atkHi = aH;
}

/** Has the mater (a king and pawns, to move) a legal move, with the bitboards AFTER_LO / AFTER_HI?
    ep: the square behind a flagged double step, where a mater pawn beside it may capture en
    passant (-1: none). */
function materCanMove(flagged, ep) {
  const lo = AFTER_LO, hi = AFTER_HI, mater = flagged ^ WHITE, mw = mater === WHITE;
  const mpL = lo[mater | PAWN], mpH = hi[mater | PAWN], mkL = lo[mater | KING], mkH = hi[mater | KING];
  const occL = lo[0] | lo[8], occH = hi[0] | hi[8];
  const k = firstSquare(mkL, mkH);
  // the king: a step to a square the flagged side neither attacks nor defends
  const frL = KING_STEPS[2 * k] & ~lo[mater], frH = KING_STEPS[2 * k + 1] & ~hi[mater];
  if (frL | frH) {
    attackSet(lo, hi, flagged, occL & ~mkL, occH & ~mkH);
    if ((frL & ~atkLo) | (frH & ~atkHi)) return true;
  }
  if (!(mpL | mpH)) return false;
  // checks on the mater's king, and the squares that answer one
  const dL = lo[flagged | BISHOP] | lo[flagged | QUEEN], dH = hi[flagged | BISHOP] | hi[flagged | QUEEN];
  const oL = lo[flagged | ROOK] | lo[flagged | QUEEN], oH = hi[flagged | ROOK] | hi[flagged | QUEEN];
  pawnAttacks(mkL, mkH, mw);
  let cL = (pawnLo & lo[flagged | PAWN]) | (KNIGHT_STEPS[2 * k] & lo[flagged | KNIGHT]);
  let cH = (pawnHi & hi[flagged | PAWN]) | (KNIGHT_STEPS[2 * k + 1] & hi[flagged | KNIGHT]);
  bishopRay(k, occL, occH); cL |= rayLo & dL; cH |= rayHi & dH;
  rookRay(k, occL, occH); cL |= rayLo & oL; cH |= rayHi & oH;
  const checks = popcount(cL) + popcount(cH);
  if (checks >= 2) return false;
  let evL = -1, evH = -1;
  if (checks) { const j = 2 * (64 * k + firstSquare(cL, cH)); evL = BETWEEN[j] | cL; evH = BETWEEN[j + 1] | cH; }
  // pins: a flagged slider on a line through the king with one man between, a mater pawn
  let pinL = 0, pinH = 0;
  bishopRay(k, 0, 0); let sL = rayLo & dL, sH = rayHi & dH;
  rookRay(k, 0, 0); sL |= rayLo & oL; sH |= rayHi & oH;
  while (sL | sH) {
    let q; if (sL) { q = lowestBit(sL); sL &= sL - 1; } else { q = 32 + lowestBit(sH); sH &= sH - 1; }
    const j = 2 * (64 * k + q), bl = BETWEEN[j] & occL, bh = BETWEEN[j + 1] & occH;
    if (popcount(bl) + popcount(bh) === 1 && ((bl & mpL) | (bh & mpH))) {
      const p = firstSquare(bl, bh);
      pinL |= bl; pinH |= bh; PIN_LO[p] = LINE[j]; PIN_HI[p] = LINE[j + 1];
    }
  }
  // the pawns
  const fL = lo[flagged], fH = hi[flagged];
  const epL = ep >= 0 && ep < 32 ? 1 << ep : 0, epH = ep >= 32 ? 1 << (ep - 32) : 0;
  let psL = mpL, psH = mpH;
  while (psL | psH) {
    let p; if (psL) { p = lowestBit(psL); psL &= psL - 1; } else { p = 32 + lowestBit(psH); psH &= psH - 1; }
    const bL = p < 32 ? 1 << p : 0, bH = p >= 32 ? 1 << (p - 32) : 0;
    let oneL, oneH;
    if (mw) { oneL = northLo(bL) & ~occL; oneH = northHi(bL, bH) & ~occH; }
    else { oneL = southLo(bL, bH) & ~occL; oneH = southHi(bH) & ~occH; }
    let twoL = 0, twoH = 0;
    if (mw ? (bL & 0x0000ff00) : (bH & 0x00ff0000)) {
      if (mw) { twoL = northLo(oneL) & ~occL; twoH = northHi(oneL, oneH) & ~occH; }
      else { twoL = southLo(oneL, oneH) & ~occL; twoH = southHi(oneH) & ~occH; }
    }
    pawnAttacks(bL, bH, mw);
    let tL = oneL | twoL | (pawnLo & fL), tH = oneH | twoH | (pawnHi & fH);
    let eL = pawnLo & epL, eH = pawnHi & epH;
    if ((bL & pinL) | (bH & pinH)) { tL &= PIN_LO[p]; tH &= PIN_HI[p]; eL &= PIN_LO[p]; eH &= PIN_HI[p]; }
    tL &= evL; tH &= evH;
    // en passant answers a check by the double-stepped pawn too
    if ((eL | eH) && checks) {
      const vL = mw ? southLo(eL, eH) : northLo(eL), vH = mw ? southHi(eH) : northHi(eL, eH);
      if (!((cL & vL) | (cH & vH)) && !((evL & eL) | (evH & eH))) { eL = 0; eH = 0; }
    }
    if (tL | tH | eL | eH) return true;
  }
  return false;
}

/** One flagged move written into AFTER_LO / AFTER_HI: from → to by a man of type `type`, which is a
    man of type `now` on `to` (a promotion), `double` a pawn's double step, `epcap` an en passant
    capture. Returns: does the mater have a legal move after it? */
function afterMove(pos, flagged, from, to, type, now, double, epcap, quiet = false) {
  const mater = flagged ^ WHITE, mw = mater === WHITE;
  AFTER_LO.set(pos.lo); AFTER_HI.set(pos.hi);
  const fL = from < 32 ? 1 << from : 0, fH = from >= 32 ? 1 << (from - 32) : 0;
  const tL = to < 32 ? 1 << to : 0, tH = to >= 32 ? 1 << (to - 32) : 0;
  AFTER_LO[flagged | type] ^= fL; AFTER_HI[flagged | type] ^= fH; AFTER_LO[flagged] ^= fL; AFTER_HI[flagged] ^= fH;
  // a capture takes a mater pawn (en passant: the one beside the double-stepped square)
  let xL, xH;
  if (epcap) { if (mw) { xL = northLo(tL); xH = northHi(tL, tH); } else { xL = southLo(tL, tH); xH = southHi(tH); } }
  else { xL = tL & AFTER_LO[mater]; xH = tH & AFTER_HI[mater]; }
  AFTER_LO[mater | PAWN] &= ~xL; AFTER_HI[mater | PAWN] &= ~xH; AFTER_LO[mater] &= ~xL; AFTER_HI[mater] &= ~xH;
  AFTER_LO[flagged | now] |= tL; AFTER_HI[flagged | now] |= tH; AFTER_LO[flagged] |= tL; AFTER_HI[flagged] |= tH;
  if (materCanMove(flagged, double ? (from + to) >> 1 : -1)) return true;
  if (!quiet) return false;
  // quiet: the move must not give check either (a check without an answer would be a mate)
  attackSet(AFTER_LO, AFTER_HI, flagged, AFTER_LO[0] | AFTER_LO[8], AFTER_HI[0] | AFTER_HI[8]);
  return ((atkLo & AFTER_LO[mater | KING]) | (atkHi & AFTER_HI[mater | KING])) !== 0;
}

/** The stuck mater, move by move: with `flagged` to move and the mater a king and pawns, does every
    legal move of the flagged side leave the mater without a legal move? (No legal move now: true
    when it is a stalemate, false when a mate.) With quiet (the stalemated flagged side, the roles
    swapped): must every move also give no check, a stalemate each? Then the quick refusals below
    are left out and a double check is answered exactly, so the answer is exact; no legal move now
    is true (the game is over, and the side not to move was not mated), and quietAny says whether
    there was one. */
let quietAny = false;
function stuckEvery(pos, flagged, quiet = false) {
  if (pos.side !== flagged) return false;
  const lo = pos.lo, hi = pos.hi, mater = flagged ^ WHITE, mw = mater === WHITE, fw = !mw;
  const mpL = lo[mater | PAWN], mpH = hi[mater | PAWN], mkL = lo[mater | KING], mkH = hi[mater | KING];
  if (lo[mater] !== (mpL | mkL) || hi[mater] !== (mpH | mkH)) return false;
  if (pos.castling & (fw ? 3 : 12)) return false;
  const occL = lo[0] | lo[8], occH = hi[0] | hi[8];
  pawnAttacks(mpL, mpH, mw);
  const maL = pawnLo, maH = pawnHi;
  // two mater pawns with an empty square ahead, two flagged men a mater pawn can take: no single move mends either
  if (!quiet) {
    const aL = mw ? northLo(mpL) : southLo(mpL, mpH), aH = mw ? northHi(mpL, mpH) : southHi(mpH);
    if (popcount(aL & ~occL) + popcount(aH & ~occH) >= 2) return false;
    if (popcount(maL & lo[flagged]) + popcount(maH & hi[flagged]) >= 2) return false;
  }
  const fkL = lo[flagged | KING], fkH = hi[flagged | KING], fk = firstSquare(fkL, fkH), mk = firstSquare(mkL, mkH);
  const matL = maL | KING_STEPS[2 * mk], matH = maH | KING_STEPS[2 * mk + 1];
  // a pawn's check on the flagged king: then its steps and the captures of the checking pawn
  pawnAttacks(fkL, fkH, fw);
  const ckL = pawnLo & mpL, ckH = pawnHi & mpH, check = (ckL | ckH) !== 0, double = popcount(ckL) + popcount(ckH) >= 2;
  if (double && !quiet) return false;
  // in check only the king's steps and the captures of the checking pawn (in a double check, the steps only)
  const mskL = check ? (double ? 0 : ckL) : -1, mskH = check ? (double ? 0 : ckH) : -1;
  const ownL = lo[flagged], ownH = hi[flagged];
  let any = false, tL, tH;
  // the king
  tL = KING_STEPS[2 * fk] & ~ownL & ~matL; tH = KING_STEPS[2 * fk + 1] & ~ownH & ~matH;
  while (tL | tH) {
    let to; if (tL) { to = lowestBit(tL); tL &= tL - 1; } else { to = 32 + lowestBit(tH); tH &= tH - 1; }
    any = true; if (afterMove(pos, flagged, fk, to, KING, KING, false, false, quiet)) return false;
  }
  // knights, bishops, rooks, queens
  for (const type of [KNIGHT, BISHOP, ROOK, QUEEN]) {
    let sL = lo[flagged | type], sH = hi[flagged | type];
    while (sL | sH) {
      let from; if (sL) { from = lowestBit(sL); sL &= sL - 1; } else { from = 32 + lowestBit(sH); sH &= sH - 1; }
      if (type === KNIGHT) { tL = KNIGHT_STEPS[2 * from]; tH = KNIGHT_STEPS[2 * from + 1]; }
      else if (type === BISHOP) { bishopRay(from, occL, occH); tL = rayLo; tH = rayHi; }
      else if (type === ROOK) { rookRay(from, occL, occH); tL = rayLo; tH = rayHi; }
      else { bishopRay(from, occL, occH); tL = rayLo; tH = rayHi; rookRay(from, occL, occH); tL |= rayLo; tH |= rayHi; }
      tL &= ~ownL & mskL; tH &= ~ownH & mskH;
      while (tL | tH) {
        let to; if (tL) { to = lowestBit(tL); tL &= tL - 1; } else { to = 32 + lowestBit(tH); tH &= tH - 1; }
        any = true; if (afterMove(pos, flagged, from, to, type, type, false, false, quiet)) return false;
      }
    }
  }
  // the pawns: pushes (none in check), captures, en passant (in check only of the checking pawn)
  const epL = pos.ep !== NO_SQUARE && pos.ep < 32 ? 1 << pos.ep : 0, epH = pos.ep >= 32 ? 1 << (pos.ep - 32) : 0;
  let okEpL = epL, okEpH = epH;
  if (check && (epL | epH)) {
    const vL = fw ? southLo(epL, epH) : northLo(epL), vH = fw ? southHi(epH) : northHi(epL, epH);
    if (double || !((vL & ckL) | (vH & ckH))) { okEpL = 0; okEpH = 0; }
  }
  let psL = lo[flagged | PAWN], psH = hi[flagged | PAWN];
  while (psL | psH) {
    let from; if (psL) { from = lowestBit(psL); psL &= psL - 1; } else { from = 32 + lowestBit(psH); psH &= psH - 1; }
    const bL = from < 32 ? 1 << from : 0, bH = from >= 32 ? 1 << (from - 32) : 0;
    let oneL = 0, oneH = 0, twoL = 0, twoH = 0;
    if (!check) {
      if (fw) { oneL = northLo(bL) & ~occL; oneH = northHi(bL, bH) & ~occH; }
      else { oneL = southLo(bL, bH) & ~occL; oneH = southHi(bH) & ~occH; }
      if (fw ? (bL & 0x0000ff00) : (bH & 0x00ff0000)) {
        if (fw) { twoL = northLo(oneL) & ~occL; twoH = northHi(oneL, oneH) & ~occH; }
        else { twoL = southLo(oneL, oneH) & ~occL; twoH = southHi(oneH) & ~occH; }
      }
    }
    pawnAttacks(bL, bH, fw);
    const cpL = pawnLo & lo[mater] & mskL, cpH = pawnHi & hi[mater] & mskH;
    const epcL = pawnLo & okEpL, epcH = pawnHi & okEpH;
    tL = oneL | twoL | cpL | epcL; tH = oneH | twoH | cpH | epcH;
    while (tL | tH) {
      let to; if (tL) { to = lowestBit(tL); tL &= tL - 1; } else { to = 32 + lowestBit(tH); tH &= tH - 1; }
      any = true;
      const toL = to < 32 ? 1 << to : 0, toH = to >= 32 ? 1 << (to - 32) : 0;
      if (to < 8 || to > 55) {
        for (const now of [QUEEN, ROOK, BISHOP, KNIGHT]) if (afterMove(pos, flagged, from, to, PAWN, now, false, false, quiet)) return false;
      } else if (afterMove(pos, flagged, from, to, PAWN, PAWN, ((toL & twoL) | (toH & twoH)) !== 0, ((toL & epcL) | (toH & epcH)) !== 0, quiet)) return false;
    }
  }
  quietAny = any;
  return quiet || any || !check;
}

/* ─── The stalemated flagged side (the second version) ─────────────────────────────────────

   The other way round from the stuck mater: whatever the mater plays, the flagged side is left
   without a legal move and not in check, a stalemate, so the flagged side is never mated. The
   flagged side has its king and pawns only, the mater no knight, rook or queen, and no en passant
   right stands. With the mater to move: it has a legal move, and after each one the flagged side
   has none and stands in no check (stuckEvery with the roles swapped, quiet). With the flagged
   side to move: it has exactly one legal move (the tempo: a king or pawn with one move left, a
   promotion counting four), and after it every move of the mater's, if it has any, leaves the
   flagged side so (with none, that one move ended the game: a stalemate, or a mate of the mater).
   Exact for these men: the flagged side
   pins nothing and checks only with a pawn, so the mater's moves are counted exactly; the
   mater's bishops pin and check along the diagonals, and the flagged side's moves are counted
   with them. */
const TEMPO_LO = new Int32Array(16), TEMPO_HI = new Int32Array(16);
const TEMPO = { lo: TEMPO_LO, hi: TEMPO_HI, ep: NO_SQUARE, side: WHITE, castling: 0 };
/* the one legal move kpMoves found (from, to, a double step, an en passant capture) */
let oneFrom = 0, oneTo = 0, oneDouble = false, oneEp = false;

/** The legal moves of a side of a king and pawns, to move, with the bitboards (lo, hi) and the en
    passant square ep (NO_SQUARE: none): counted up to two (a promotion counts four), the first
    kept in oneFrom … oneEp. Exact as materCanMove is: pins along the lines to the king, checks
    answered by the king, by taking the checking man or by stepping between; only an en passant
    capture is counted even where it would uncover a check (one move too many refuses a proof,
    never makes one). */
function kpMoves(lo, hi, side, ep) {
  const opp = side ^ WHITE, sw = side === WHITE;
  const spL = lo[side | PAWN], spH = hi[side | PAWN], skL = lo[side | KING], skH = hi[side | KING];
  const occL = lo[0] | lo[8], occH = hi[0] | hi[8];
  const k = firstSquare(skL, skH);
  let n = 0;
  const one = (from, to, d, e) => { if (!n) { oneFrom = from; oneTo = to; oneDouble = d; oneEp = e; } n++; };
  // the king: a step to a square the other side neither attacks nor defends (its sliders see through the king)
  let tL = KING_STEPS[2 * k] & ~lo[side], tH = KING_STEPS[2 * k + 1] & ~hi[side];
  if (tL | tH) {
    attackSet(lo, hi, opp, occL & ~skL, occH & ~skH);
    tL &= ~atkLo; tH &= ~atkHi;
    while (tL | tH) {
      let to; if (tL) { to = lowestBit(tL); tL &= tL - 1; } else { to = 32 + lowestBit(tH); tH &= tH - 1; }
      one(k, to, false, false); if (n >= 2) return n;
    }
  }
  if (!(spL | spH)) return n;
  // checks on the king, and the squares that answer one
  const dL = lo[opp | BISHOP] | lo[opp | QUEEN], dH = hi[opp | BISHOP] | hi[opp | QUEEN];
  const oL = lo[opp | ROOK] | lo[opp | QUEEN], oH = hi[opp | ROOK] | hi[opp | QUEEN];
  pawnAttacks(skL, skH, sw);
  let cL = (pawnLo & lo[opp | PAWN]) | (KNIGHT_STEPS[2 * k] & lo[opp | KNIGHT]);
  let cH = (pawnHi & hi[opp | PAWN]) | (KNIGHT_STEPS[2 * k + 1] & hi[opp | KNIGHT]);
  bishopRay(k, occL, occH); cL |= rayLo & dL; cH |= rayHi & dH;
  rookRay(k, occL, occH); cL |= rayLo & oL; cH |= rayHi & oH;
  const checks = popcount(cL) + popcount(cH);
  if (checks >= 2) return n;
  let evL = -1, evH = -1;
  if (checks) { const j = 2 * (64 * k + firstSquare(cL, cH)); evL = BETWEEN[j] | cL; evH = BETWEEN[j + 1] | cH; }
  // pins: a slider of the other side on a line through the king with one man between, a pawn of this side
  let pinL = 0, pinH = 0;
  bishopRay(k, 0, 0); let sL = rayLo & dL, sH = rayHi & dH;
  rookRay(k, 0, 0); sL |= rayLo & oL; sH |= rayHi & oH;
  while (sL | sH) {
    let q; if (sL) { q = lowestBit(sL); sL &= sL - 1; } else { q = 32 + lowestBit(sH); sH &= sH - 1; }
    const j = 2 * (64 * k + q), bl = BETWEEN[j] & occL, bh = BETWEEN[j + 1] & occH;
    if (popcount(bl) + popcount(bh) === 1 && ((bl & spL) | (bh & spH))) {
      const p = firstSquare(bl, bh);
      pinL |= bl; pinH |= bh; PIN_LO[p] = LINE[j]; PIN_HI[p] = LINE[j + 1];
    }
  }
  // the pawns
  const xL = lo[opp], xH = hi[opp];
  const epL = ep !== NO_SQUARE && ep < 32 ? 1 << ep : 0, epH = ep !== NO_SQUARE && ep >= 32 ? 1 << (ep - 32) : 0;
  let psL = spL, psH = spH;
  while (psL | psH) {
    let p; if (psL) { p = lowestBit(psL); psL &= psL - 1; } else { p = 32 + lowestBit(psH); psH &= psH - 1; }
    const bL = p < 32 ? 1 << p : 0, bH = p >= 32 ? 1 << (p - 32) : 0;
    let oneL, oneH;
    if (sw) { oneL = northLo(bL) & ~occL; oneH = northHi(bL, bH) & ~occH; }
    else { oneL = southLo(bL, bH) & ~occL; oneH = southHi(bH) & ~occH; }
    let twoL = 0, twoH = 0;
    if (sw ? (bL & 0x0000ff00) : (bH & 0x00ff0000)) {
      if (sw) { twoL = northLo(oneL) & ~occL; twoH = northHi(oneL, oneH) & ~occH; }
      else { twoL = southLo(oneL, oneH) & ~occL; twoH = southHi(oneH) & ~occH; }
    }
    pawnAttacks(bL, bH, sw);
    let mL = oneL | twoL | (pawnLo & xL), mH = oneH | twoH | (pawnHi & xH);
    let eL = pawnLo & epL, eH = pawnHi & epH;
    if ((bL & pinL) | (bH & pinH)) { mL &= PIN_LO[p]; mH &= PIN_HI[p]; eL &= PIN_LO[p]; eH &= PIN_HI[p]; }
    mL &= evL; mH &= evH;
    // en passant answers a check by the double-stepped pawn too
    if ((eL | eH) && checks) {
      const vL = sw ? southLo(eL, eH) : northLo(eL), vH = sw ? southHi(eH) : northHi(eL, eH);
      if (!((cL & vL) | (cH & vH)) && !((evL & eL) | (evH & eH))) { eL = 0; eH = 0; }
    }
    while (mL | mH) {
      let to; if (mL) { to = lowestBit(mL); mL &= mL - 1; } else { to = 32 + lowestBit(mH); mH &= mH - 1; }
      if (to < 8 || to > 55) { one(p, to, false, false); n += 3; }   // the four promotions
      else one(p, to, ((twoL & (to < 32 ? 1 << to : 0)) | (twoH & (to >= 32 ? 1 << (to - 32) : 0))) !== 0, false);
      if (n >= 2) return n;
    }
    if (eL | eH) { one(p, eL ? lowestBit(eL) : 32 + lowestBit(eH), false, true); if (n >= 2) return n; }
  }
  return n;
}

/** The stalemated flagged side: with the mater to move, has it a legal move, and does each leave the
    flagged side (a king and pawns) without a legal move and not in check? With the flagged side to
    move: has it exactly one legal move, after which every move of the mater's (if any) does that? */
function tempoStalemate(pos, flagged) {
  const lo = pos.lo, hi = pos.hi, mater = flagged ^ WHITE;
  // the flagged side a king and pawns, the mater without a knight, rook or queen, no en passant right
  if (lo[flagged] !== (lo[flagged | PAWN] | lo[flagged | KING]) || hi[flagged] !== (hi[flagged | PAWN] | hi[flagged | KING])) return false;
  if (lo[mater | KNIGHT] | hi[mater | KNIGHT] | lo[mater | ROOK] | hi[mater | ROOK] | lo[mater | QUEEN] | hi[mater | QUEEN]) return false;
  if (pos.ep !== NO_SQUARE) return false;
  if (pos.side !== flagged) return stuckEvery(pos, mater, true) && quietAny;
  if (kpMoves(lo, hi, flagged, NO_SQUARE) !== 1) return false;
  // the position after the one move, the mater to move
  TEMPO_LO.set(lo); TEMPO_HI.set(hi);
  const fL = oneFrom < 32 ? 1 << oneFrom : 0, fH = oneFrom >= 32 ? 1 << (oneFrom - 32) : 0;
  const tL = oneTo < 32 ? 1 << oneTo : 0, tH = oneTo >= 32 ? 1 << (oneTo - 32) : 0;
  const type = (lo[flagged | KING] & fL) | (hi[flagged | KING] & fH) ? KING : PAWN;
  let vL = tL & lo[mater], vH = tH & hi[mater];                    // a capture
  if (oneEp) { if (flagged === WHITE) { vL = southLo(tL, tH); vH = southHi(tH); } else { vL = northLo(tL); vH = northHi(tL, tH); } }
  for (const t of [PAWN, BISHOP]) { TEMPO_LO[mater | t] &= ~vL; TEMPO_HI[mater | t] &= ~vH; }
  TEMPO_LO[mater] &= ~vL; TEMPO_HI[mater] &= ~vH;
  TEMPO_LO[flagged | type] ^= fL | tL; TEMPO_HI[flagged | type] ^= fH | tH;
  TEMPO_LO[flagged] ^= fL | tL; TEMPO_HI[flagged] ^= fH | tH;
  TEMPO.ep = oneDouble ? (oneFrom + oneTo) >> 1 : NO_SQUARE;
  TEMPO.side = mater;
  TEMPO.castling = pos.castling;
  return stuckEvery(TEMPO, mater, true);
}

/* ─── The forced step (second version) ───────────────────────────────────────────────────────

   The side to move is in a pawn's check and has exactly one legal move: its king's step to one
   square (kings and pawns only, so the steps are exact: not onto its pawns, not where an enemy pawn
   attacks, not next to the enemy king; and no pawn of its own can take a checking pawn). Every line
   goes through that step, and the position is no mate now, so the lock of the position after it
   proves this one. Returns that position (bitboards only), or null. With a bishop, knight, rook or
   queen on the board the steps counted here would not be exact (a piece may hold a square, stand on
   it, or take the checking pawn), so then there is no forced step. */
function forcedStep(pos) {
  if (!GUARD || pos.ep !== NO_SQUARE || !pawnCheck(pos)) return null;
  const lo = pos.lo, hi = pos.hi;
  if (lo[WHITE | BISHOP] | hi[WHITE | BISHOP] | lo[BLACK | BISHOP] | hi[BLACK | BISHOP] |
      lo[WHITE | KNIGHT] | hi[WHITE | KNIGHT] | lo[BLACK | KNIGHT] | hi[BLACK | KNIGHT] |
      lo[WHITE | ROOK] | hi[WHITE | ROOK] | lo[BLACK | ROOK] | hi[BLACK | ROOK] |
      lo[WHITE | QUEEN] | hi[WHITE | QUEEN] | lo[BLACK | QUEEN] | hi[BLACK | QUEEN]) return null;
  const us = pos.side, them = us ^ WHITE, white = us === WHITE;
  const opL = lo[us | PAWN], opH = hi[us | PAWN], epL = lo[them | PAWN], epH = hi[them | PAWN];
  const kL = lo[us | KING], kH = hi[us | KING], k = firstSquare(kL, kH), ek = firstSquare(lo[them | KING], hi[them | KING]);
  const atkL = white ? sideways(southLo(epL, epH)) : sideways(northLo(epL)), atkH = white ? sideways(southHi(epH)) : sideways(northHi(epL, epH));
  const dL = KING_STEPS[2 * k] & ~opL & ~atkL & ~KING_STEPS[2 * ek], dH = KING_STEPS[2 * k + 1] & ~opH & ~atkH & ~KING_STEPS[2 * ek + 1];
  if (!(dL | dH) || popcount(dL) + popcount(dH) !== 1) return null;
  // an own pawn that takes a checking pawn would be a second move
  const chkL = white ? sideways(northLo(kL)) & epL : sideways(southLo(kL, kH)) & epL;
  const chkH = white ? sideways(northHi(kL, kH)) & epH : sideways(southHi(kH)) & epH;
  const tkL = white ? sideways(southLo(chkL, chkH)) & opL : sideways(northLo(chkL)) & opL;
  const tkH = white ? sideways(southHi(chkH)) & opH : sideways(northHi(chkL, chkH)) & opH;
  if (tkL | tkH) return null;
  // the position after the step: the king moved, an enemy pawn on its square taken, the other side to move
  const nlo = Int32Array.from(lo), nhi = Int32Array.from(hi);
  nlo[us | KING] = dL; nhi[us | KING] = dH;
  nlo[us] = (lo[us] & ~kL) | dL; nhi[us] = (hi[us] & ~kH) | dH;
  nlo[them | PAWN] &= ~dL; nhi[them | PAWN] &= ~dH; nlo[them] &= ~dL; nhi[them] &= ~dH;
  return { lo: nlo, hi: nhi, ep: NO_SQUARE, side: them };
}

/** The flagged side cannot be mated: the lock detector certifies it, or the stalemated flagged side. */
function lockCannotMate(pos, flagged) { return lockTest(pos, flagged) || tempoStalemate(pos, flagged); }
/** The static tests, the first two rungs of the ladder: either of the two (the lock with the stalemated flagged side). */
function cannotMate(pos, flagged) { return materialTest(pos, flagged) || lockTest(pos, flagged) || tempoStalemate(pos, flagged); }

/** The lock detector for both sides at once: of the sides in `ask` (FLAGGED_* bits), those it
    proves unable to be mated, the same answers as lockTest with each side flagged. A level is
    computed once for both; a side is proven at the first level that does not leak to it. */
function lockTest2(pos, ask) { return pos.ep === NO_SQUARE ? lockBoard(pos.lo, pos.hi, pos.side, pos.castling, ask) : 0; }

/** The static tests for both sides at once: of the sides in `ask` (FLAGGED_* bits), those the
    material test or the lock detector proves unable to be mated (cannotMate with each side flagged). */
function cannotMate2(pos, ask) { return tempo2(pos, ask, staticTests2(pos, ask, TESTS_BOTH)); }

/** Of the sides in `ask` the static tests left open (not in `proven`), those the stalemated flagged
    side proves: `proven` with them. Not part of the static tests inside the search (staticTests,
    staticTests2): a quiet move can complete it, where the search does not ask them. */
function tempo2(pos, ask, proven) {
  if ((ask & ~proven & FLAGGED_WHITE) && tempoStalemate(pos, WHITE)) proven |= FLAGGED_WHITE;
  if ((ask & ~proven & FLAGGED_BLACK) && tempoStalemate(pos, BLACK)) proven |= FLAGGED_BLACK;
  return proven;
}

/* ─── When the static tests can change ─────────────────────────────────────────────────

   The material test reads the pieces only, so only a capture or a promotion changes its answer.
   The lock detector reads the pawns, the kings' and bishops' squares and the en passant square:
   a capture or a pawn move changes the structure; a move after a double step can let the en
   passant right lapse (the detector fails while it stands); and a king in a pawn's check stands on
   a square its reach would leave out, so its step out of the check can complete a lock. Any other
   king or bishop move stays inside its reach and leaves the fixed point as it was. A knight, rook
   or queen fails the first version whatever it does; in the second, one that has just moved
   quietly has an empty step square (where it came from, or one it slid over), so the boxed rule
   fails after it too (see the boxed pieces above).

   (A check by a bishop changes nothing: the kings' reaches do not look at bishops. A check by a
   knight, rook or queen neither: a piece that gives check is not boxed in.)

   So the search asks after a move only the tests it can have changed (testsAfter). That proves
   the same positions with the same node counts as asking both after every capture or pawn move
   and one ply later (the clock rule, halfmove <= 1, which needs no memory of the move before: a pawn's check comes only from the move just played, so the ply after covers the
   step out of it). A test not asked can only cost a proof, never make a false one. */
const TEST_MATERIAL = 1, TEST_LOCK = 2, TESTS_BOTH = 3;

/** The static tests whose answer a move can change: a capture, a promotion, a pawn's move, a move
    made while an en passant square stood (epBefore) or while in a pawn's check (pawnCheck). */
function testsAfter(capture, promotion, pawn, epBefore, pawnCheck) {
  return (capture || promotion ? TEST_MATERIAL : 0) | (capture || pawn || epBefore || pawnCheck ? TEST_LOCK : 0);
}

/** Is the side to move in check by a pawn? */
function pawnCheck(pos) {
  const lo = pos.lo, hi = pos.hi;
  if (pos.side === WHITE) {
    const kL = lo[WHITE | KING], kH = hi[WHITE | KING];   // black pawns attack it from the diagonals ahead
    return ((sideways(northLo(kL)) & lo[BLACK | PAWN]) | (sideways(northHi(kL, kH)) & hi[BLACK | PAWN])) !== 0;
  }
  const kL = lo[BLACK | KING], kH = hi[BLACK | KING];
  return ((sideways(southLo(kL, kH)) & lo[WHITE | PAWN]) | (sideways(southHi(kH)) & hi[WHITE | PAWN])) !== 0;
}

/** The static tests in `tests` (TEST_* bits) for `flagged`. */
function staticTests(pos, flagged, tests) {
  return ((tests & TEST_MATERIAL) !== 0 && materialTest(pos, flagged)) || ((tests & TEST_LOCK) !== 0 && lockTest(pos, flagged));
}

/** The static tests in `tests` for the sides in `ask`: the sides proven. */
function staticTests2(pos, ask, tests) {
  let proven = 0;
  if (tests & TEST_MATERIAL) {
    if ((ask & FLAGGED_WHITE) && materialTest(pos, WHITE)) proven |= FLAGGED_WHITE;
    if ((ask & FLAGGED_BLACK) && materialTest(pos, BLACK)) proven |= FLAGGED_BLACK;
  }
  const rest = ask & ~proven;
  return rest && (tests & TEST_LOCK) ? proven | lockTest2(pos, rest) : proven;
}


/* ═══ Mateless · domino.js — rung 3: the Domino search ═════════════════════════════════════

   A short helpmate search, with a memory of the positions it has met: it settles the positions
   the static tests leave and a few forced moves decide (see Domino below).

   From the board it needs the legal moves of a position, one piece at a time and in a fixed order
   (MoveContext, computeContext, legalTargets, stuckPawns, flagsOf), moves made and taken back in
   place (doMove, undoMove), "is there a legal move?" (hasLegalMove), and an exact code of a
   position with its hash (writeKey, hashKey). With another board, in another order, the node
   counts can change; what a proof proves does not. */

/* The search's memory of positions: a set, held as an open-addressing hash table with linear
   probing. A slot is thirteen words: the number of the search that filled it, the hash, the nine
   words of the position's code, the sides that have met it (FLAGGED_* bits, for run2, whose two
   searches share the table), and, in a search under a move rule, the halfmove clock the position
   was first met with. A lookup compares the full code, so it can only find the very same
   position.

   Because slots carry the number of their search, starting a new search clears the table in
   constant time. A Domino search plays at most a hundred moves, so it stays in its first table
   (256 slots, 13 KB, in the first-level cache); the table still doubles when it is 70% full, into a table of the next size
   (tables of each size are kept for later searches), for callers that give a larger budget. */
const MEMO_START_BITS = 8, SLOT = 13;
class PositionSet {
  constructor() {
    this.tables = [];
    this.generation = 1;
    this.bits = MEMO_START_BITS;
    this.slots = this.table(MEMO_START_BITS);
    this.mask = (1 << MEMO_START_BITS) - 1;
    this.count = 0;
    this.limit = 0;
  }

  table(bits) {
    if (bits > 26) fail('position set too large');
    return this.tables[bits] || (this.tables[bits] = new Int32Array(SLOT << bits));
  }

  clear() {
    if (this.generation === 0x7fffffff) {
      for (const t of this.tables) if (t) for (let i = 0; i < t.length; i += SLOT) t[i] = 0;
      this.generation = 0;
    }
    this.generation++;
    this.bits = MEMO_START_BITS;
    this.slots = this.table(MEMO_START_BITS);
    this.mask = (1 << MEMO_START_BITS) - 1;
    this.limit = Math.floor(0.7 * (this.mask + 1));
    this.count = 0;
  }

  /** Adds the position with code k[at…] and hash h. Returns false when it was there already.
      clock ≥ 0 (a search under a move rule): the halfmove clock it is met with. Then a position
      met before with a clock no lower is there already, and one met before with a higher clock
      counts as new and keeps the lower clock: its lines now run longer before the rule ends
      them. */
  add(k, at, h, clock = -1) {
    const slots = this.slots, gen = this.generation, mask = this.mask;
    let slot = h & mask;
    for (;;) {
      const i = slot * SLOT;
      if (slots[i] !== gen) break;
      if (slots[i + 1] === h && slots[i + 2] === k[at] && slots[i + 3] === k[at + 1] && slots[i + 4] === k[at + 2] &&
          slots[i + 5] === k[at + 3] && slots[i + 6] === k[at + 4] && slots[i + 7] === k[at + 5] &&
          slots[i + 8] === k[at + 6] && slots[i + 9] === k[at + 7] && slots[i + 10] === k[at + 8]) {
        if (clock < 0 || slots[i + 12] <= clock) return false;
        slots[i + 12] = clock;
        return true;
      }
      slot = (slot + 1) & mask;
    }
    const i = slot * SLOT;
    slots[i] = gen;
    slots[i + 1] = h;
    for (let j = 0; j < KEY_WORDS; j++) slots[i + 2 + j] = k[at + j];
    slots[i + 12] = clock;
    if (++this.count > this.limit) this.grow();
    return true;
  }

  /** Is the position with code k[at…] and hash h in the set? */
  has(k, at, h) {
    const slots = this.slots, gen = this.generation, mask = this.mask;
    let slot = h & mask;
    for (;;) {
      const i = slot * SLOT;
      if (slots[i] !== gen) return false;
      if (slots[i + 1] === h && slots[i + 2] === k[at] && slots[i + 3] === k[at + 1] && slots[i + 4] === k[at + 2] &&
          slots[i + 5] === k[at + 3] && slots[i + 6] === k[at + 4] && slots[i + 7] === k[at + 5] &&
          slots[i + 8] === k[at + 6] && slots[i + 9] === k[at + 7] && slots[i + 10] === k[at + 8]) return true;
      slot = (slot + 1) & mask;
    }
  }

  /** Adds the position for the sides in `live` (FLAGGED_* bits) and returns those of them that
      had not met it yet: one probe serves both searches of run2, and for each side the answer is
      the one its own set would give. */
  add2(k, at, h, live) {
    const slots = this.slots, gen = this.generation, mask = this.mask;
    let slot = h & mask;
    for (;;) {
      const i = slot * SLOT;
      if (slots[i] !== gen) break;
      if (slots[i + 1] === h && slots[i + 2] === k[at] && slots[i + 3] === k[at + 1] && slots[i + 4] === k[at + 2] &&
          slots[i + 5] === k[at + 3] && slots[i + 6] === k[at + 4] && slots[i + 7] === k[at + 5] &&
          slots[i + 8] === k[at + 6] && slots[i + 9] === k[at + 7] && slots[i + 10] === k[at + 8]) {
        const fresh = live & ~slots[i + 11];
        slots[i + 11] |= fresh;
        return fresh;
      }
      slot = (slot + 1) & mask;
    }
    const i = slot * SLOT;
    slots[i] = gen;
    slots[i + 1] = h;
    for (let j = 0; j < KEY_WORDS; j++) slots[i + 2 + j] = k[at + j];
    slots[i + 11] = live;
    if (++this.count > this.limit) this.grow();
    return live;
  }

  /** Moves every slot of this search into the table of the next size. */
  grow() {
    const from = this.slots, oldSize = this.mask + 1, gen = this.generation;
    this.bits++;
    const to = this.table(this.bits), mask = (1 << this.bits) - 1;
    for (let s = 0; s < oldSize; s++) {
      const i = s * SLOT;
      if (from[i] !== gen) continue;
      let slot = from[i + 1] & mask;
      while (to[slot * SLOT] === gen) slot = (slot + 1) & mask;
      const j = slot * SLOT;
      for (let w = 0; w < SLOT; w++) to[j + w] = from[i + w];
    }
    this.slots = to;
    this.mask = mask;
    this.limit = Math.floor(0.7 * (mask + 1));
  }
}

/* A short helpmate search, the third rung of the ladder (material test, lock detector, Domino
   search). It settles the positions the static tests do not, but a few forced moves do: a king
   that must take the last queen or rook, a king that must step out of a pawn's check into a
   lock, a capture that leaves stalemate or bare material ("Domino" positions).

   It proves that the flagged side can never be mated by following every line in which both
   sides cooperate, and returns true only when every line ends without mating the flagged king:
     – in a position already met in this search (its lines are covered where it was first met);
     – in a position the static tests prove (see below);
     – in a position without legal moves that is not the flagged side checkmated.
   Any other end fails the proof, and the search stops at the first failure:
     'mate'     a line mates the flagged king;
     'horizon'  a line still has moves at the ply ceiling;
     'budget'   the node budget runs out.
   A failure proves nothing the arbiter acts on: it only ever acts on a proof.

   By default no move-count rule ends a line: the 50- and 75-move rules and repetitions play no
   part. A proof without them holds with them too, since they only cut lines short, so leaving
   them out can cost a proof but never make a false one; and the search's memory is a plain set
   of positions.

   Under a move rule (run's moveRule: 150 plies, the 75-move rule, FIDE 9.6.2, or 100, the
   50-move rule that some platforms apply by themselves) a line also ends, drawn, at a position
   whose halfmove clock has reached the rule and which has a legal move: the game is over there.
   With no legal move the line ends as before, so a mate on the move that reaches the rule still
   counts (9.6.2: the mate takes precedence). The memory then keeps each position with the clock
   it was first met with: met again with a clock no lower, its lines are covered (they are the
   same moves, cut sooner); met with a lower one, it is searched again. The rule only ever ends
   lines that would otherwise go on, so it never fails a search that succeeds without it; where
   the clock is far from the rule it changes nothing but the cost. Only run takes a rule (the
   ladder calls it where the rule can matter); run2 has none.

   Under a repetition rule (run's repeat: fivefold repetition, FIDE 9.6.1, or threefold, which
   some platforms apply by themselves) a line also ends, drawn, at a position the game has already
   had N − 1 times before the root: met there, it occurs for the N-th time at least, and the game
   is over. repeat is the set of those positions (the ladder builds it from the game's history).
   Whatever the line that reaches such a position, it reaches it for at least the N-th time, so
   the end does not depend on the line, and a position met before is still covered where it was
   met. A position on the line itself that comes back is covered by the memory as before; without
   a history the set is empty and the rule changes nothing.

   After a move, a node asks only the static tests that move can have changed, and only while no
   en passant square is set (testsAfter in lock.js: the material test after a capture or a
   promotion; the lock detector after a capture, a pawn move, the lapse of an en passant right or
   a step out of a pawn's check). Asked at every node instead, they prove the same positions with
   the same node counts, about 15% slower (chasolver's 201,060 Lichess rows); asked by the clock
   rule (after a capture or a pawn move and one ply later) they do too. At the root they are asked
   unless the caller has settled them already (rootStatic: false, see ladder.js).

   The ply ceiling and node budget default to 3 and 10 (DOMINO_PLY, DOMINO_BUDGET; 6 and 100 until
   26 November 2026), the first version's. With them the ladder proves 203,839 of the 204,484
   wrongly decided Lichess timeouts of chasolver's list of 19 November 2026; the further tiers
   (ladder.js) leave none under the 75-move rule. A proof takes 1 node at the median. In an open position the first line runs to the ceiling and fails there,
   after about as many nodes as plies. The budget pays for every move played, each promotion
   separately.

   Moves are generated lazily, one piece at a time, in the generator's order (from a1, b1, …
   to h8): a node plays the first piece's moves before it works out the second piece's, and so
   on. Most searches that fail, fail on their first line, and then the other moves of the nodes
   on that line are never generated. */
const DOMINO_PLY = 3, DOMINO_BUDGET = 10;
/** The second tier (the second version, see ladder.js): 9 plies, 5,000 nodes. */
const DOMINO_DEEP_PLY = 9, DOMINO_DEEP_BUDGET = 5000;
/** The search under a move rule (the second version, see ladder.js): at least 200,000 nodes. Near the
    rule its tree is closed by the rule itself, a tree a few plies deep but wide: with a queen, every
    one of its moves. */
const DOMINO_RULE_BUDGET = 200000;

/** The static tests the move of a piece of type `type` to `to` (with `flags`) from `pos` can
    change (testsAfter in lock.js); checked: the side to move is in a pawn's check. */
function movedTests(pos, checked, type, to, flags) {
  const capture = (pos.board[to] !== 0 && (flags & FLAG_CASTLE) === 0) || (flags & FLAG_EP) !== 0;
  return testsAfter(capture, (flags & FLAG_PROMO) !== 0, type === PAWN, pos.ep !== NO_SQUARE, checked);
}

class Domino {
  constructor() {
    this.pos = new Position();
    this.seen = new PositionSet();
    /** One move-generation context per ply. */
    this.contexts = [];
    this.key = new Int32Array(KEY_WORDS);
    this.flagged = WHITE;
    this.budget = 0;
    this.failure = null;
    this.running = false;
    /** The move rule of the search running (0: none), its repetition set (null: none), and whether
        either has ended a line. */
    this.moveRule = 0;
    this.repeat = null;
    this.ruled = false;
    /** For run2: each side's budget and failure, and the sides whose search has failed. */
    this.budgetWhite = 0; this.budgetBlack = 0;
    this.failureWhite = null; this.failureBlack = null;
    this.dead = 0;
  }

  /** Runs the search from `root` and reports { proven, failure, budgetLeft, ruled }.
      rootStatic: false when the caller has already asked the static tests at the root.
      moveRule: 0 (no move rule), or the halfmove clock at which the game ends by itself (150,
      the 75-move rule; 100, the 50-move rule); repeat: null, or the positions a repetition rule
      ends a line at (a PositionSet, see above); ruled: a rule ended a line. */
  run(root, flagged, maxPly = DOMINO_PLY, budget = DOMINO_BUDGET, { rootStatic = true, moveRule = 0, repeat = null } = {}) {
    if (flagged !== WHITE && flagged !== BLACK) fail('flagged must be WHITE or BLACK');
    if (!(maxPly >= 0) || !(budget >= 0)) fail('maxPly and budget must be numbers ≥ 0');
    if (!(Number.isInteger(moveRule) && moveRule >= 0)) fail('moveRule must be an integer ≥ 0');
    if (!Number.isInteger(root.halfmove)) fail('the halfmove clock must be an integer');
    if (this.running) fail('the search was started again while running');
    this.running = true;
    try {
      while (this.contexts.length <= maxPly) this.contexts.push(new MoveContext());
      this.pos.copyFrom(root);
      this.seen.clear();
      this.flagged = flagged;
      this.budget = budget;
      this.failure = null;
      this.moveRule = moveRule;
      this.repeat = repeat && repeat.count > 0 ? repeat : null;
      this.ruled = false;
      const proven = this.node(0, maxPly, rootStatic ? TESTS_BOTH : 0);
      if (!proven && !this.failure) fail('search failed without a reason');
      if (this.pos.undoTop !== 0) fail('search left moves on the board');
      return { proven, failure: proven ? null : this.failure, budgetLeft: Math.max(this.budget, 0), ruled: this.ruled };
    } finally {
      this.moveRule = 0;
      this.repeat = null;
      this.running = false;
    }
  }

  /** tests: the static tests whose answer can have changed since the parent (testsAfter). */
  node(ply, depth, tests) {
    const pos = this.pos, key = this.key;
    writeKey(pos, key, 0);
    const rule = this.moveRule, h = hashKey(key, 0);
    if (this.repeat && this.repeat.has(key, 0, h)) { this.ruled = true; return true; }   // the repetition rule ends the game: drawn
    if (!this.seen.add(key, 0, h, rule ? Math.min(pos.halfmove, 0x7fffffff) : -1)) return true;   // met before: covered there
    if (tests && staticTests(pos, this.flagged, tests)) return true;

    const ctx = this.contexts[ply];
    const ruleEnds = rule > 0 && pos.halfmove >= rule;
    if (depth === 0 || ruleEnds) {                                 // only "is there a legal move?" matters
      if (!hasLegalMove(pos, ctx)) return this.noLegalMove(ctx);
      if (ruleEnds) { this.ruled = true; return true; }            // the move rule ends the game: drawn
      this.failure = 'horizon';
      return false;
    }
    computeContext(pos, ctx);
    const us = pos.side, board = pos.board, checked = ctx.checks > 0 && pawnCheck(pos);
    stuckPawns(pos);                                               // pawns without a move are skipped
    const ownLo = pos.lo[us] & ~STUCK[0], ownHi = pos.hi[us] & ~STUCK[1];   // this node's pieces, in order
    let anyMove = false;
    for (let half = 0; half < 2; half++) {
      let own = half ? ownHi : ownLo;
      while (own) {
        const from = 32 * half + lowestBit(own);
        own &= own - 1;
        legalTargets(pos, from, ctx);
        let tLo = TARGETS[0], tHi = TARGETS[1];
        if (!(tLo | tHi)) continue;
        anyMove = true;
        const type = board[from] & 7;
        while (tLo | tHi) {
          let to;
          if (tLo) { to = lowestBit(tLo); tLo &= tLo - 1; } else { to = 32 + lowestBit(tHi); tHi &= tHi - 1; }
          const flags = flagsOf(pos, type, from, to), move = from | (to << 6) | (flags << 12);
          const choices = flags & FLAG_PROMO ? 4 : 1;
          const tests = movedTests(pos, checked, type, to, flags);
          for (let p = 0; p < choices; p++) {
            if (!(this.budget-- > 0)) { this.failure = 'budget'; return false; }
            doMove(pos, move, PROMOTION_ORDER[p]);
            const ok = this.node(ply + 1, depth - 1, pos.ep === NO_SQUARE ? tests : 0);
            undoMove(pos);
            if (!ok) return false;
          }
        }
      }
    }
    return anyMove || this.noLegalMove(ctx);
  }

  /** A node without legal moves ends its line. It fails only if the flagged king is mated. */
  noLegalMove(ctx) {
    if (this.pos.side === this.flagged && ctx.checks > 0) { this.failure = 'mate'; return false; }
    return true;
  }

  /** Both searches at once: for each side in `ask` (FLAGGED_* bits), the same result as run()
      with that side flagged. Returns [White flagged, Black flagged]; a side not asked is not
      proven and its budget is untouched.

      The two searches generate the same moves in the same order. They part only where the
      static tests prove one side and not the other, where a mate fails one of them, and once one
      of them has failed. So one walk serves both: each node carries the sides still searching it,
      a move is made once for both, each side pays its own budget for it and keeps its own mark in
      the set of positions met (one probe, two bits), and a side that fails stops paying and
      searching, as its own search would stop. With one side asked, that side's own search runs. */
  run2(root, ask, maxPly = DOMINO_PLY, budget = DOMINO_BUDGET, { rootStatic = true } = {}) {
    ask &= FLAGGED_WHITE | FLAGGED_BLACK;
    if (ask !== (FLAGGED_WHITE | FLAGGED_BLACK)) {
      const out = [{ proven: false, failure: null, budgetLeft: budget }, { proven: false, failure: null, budgetLeft: budget }];
      if (ask) out[ask >> 1] = this.run(root, ask === FLAGGED_WHITE ? WHITE : BLACK, maxPly, budget, { rootStatic });
      return out;
    }
    if (!(maxPly >= 0) || !(budget >= 0)) fail('maxPly and budget must be numbers ≥ 0');
    if (!Number.isInteger(root.halfmove)) fail('the halfmove clock must be an integer');
    if (this.running) fail('the search was started again while running');
    this.running = true;
    try {
      while (this.contexts.length <= maxPly) this.contexts.push(new MoveContext());
      this.pos.copyFrom(root);
      this.seen.clear();
      this.budgetWhite = budget; this.budgetBlack = budget;
      this.failureWhite = null; this.failureBlack = null;
      this.dead = 0;
      this.node2(0, maxPly, FLAGGED_WHITE | FLAGGED_BLACK, rootStatic ? TESTS_BOTH : 0);
      if (this.pos.undoTop !== 0) fail('search left moves on the board');
    } finally {
      this.running = false;
    }
    const result = (bit, failure, left) => {
      const proven = (this.dead & bit) === 0;
      return { proven, failure: proven ? null : failure, budgetLeft: Math.max(left, 0) };
    };
    return [result(FLAGGED_WHITE, this.failureWhite, this.budgetWhite), result(FLAGGED_BLACK, this.failureBlack, this.budgetBlack)];
  }

  node2(ply, depth, live, tests) {
    const pos = this.pos, key = this.key;
    writeKey(pos, key, 0);
    live = this.seen.add2(key, 0, hashKey(key, 0), live);         // a side that met it before: covered there
    if (!live) return;
    if (tests) { live &= ~staticTests2(pos, live, tests); if (!live) return; }

    const ctx = this.contexts[ply];
    if (depth === 0) {
      if (!hasLegalMove(pos, ctx)) this.noLegalMove2(ctx, live); else this.fail2(live, 'horizon');
      return;
    }
    computeContext(pos, ctx);
    const us = pos.side, board = pos.board, checked = ctx.checks > 0 && pawnCheck(pos);
    stuckPawns(pos);
    const ownLo = pos.lo[us] & ~STUCK[0], ownHi = pos.hi[us] & ~STUCK[1];
    let anyMove = false;
    for (let half = 0; half < 2; half++) {
      let own = half ? ownHi : ownLo;
      while (own) {
        const from = 32 * half + lowestBit(own);
        own &= own - 1;
        legalTargets(pos, from, ctx);
        let tLo = TARGETS[0], tHi = TARGETS[1];
        if (!(tLo | tHi)) continue;
        anyMove = true;
        const type = board[from] & 7;
        while (tLo | tHi) {
          let to;
          if (tLo) { to = lowestBit(tLo); tLo &= tLo - 1; } else { to = 32 + lowestBit(tHi); tHi &= tHi - 1; }
          const flags = flagsOf(pos, type, from, to), move = from | (to << 6) | (flags << 12);
          const choices = flags & FLAG_PROMO ? 4 : 1;
          const tests = movedTests(pos, checked, type, to, flags);
          for (let p = 0; p < choices; p++) {
            let spent = 0;
            if ((live & FLAGGED_WHITE) && !(this.budgetWhite-- > 0)) spent |= FLAGGED_WHITE;
            if ((live & FLAGGED_BLACK) && !(this.budgetBlack-- > 0)) spent |= FLAGGED_BLACK;
            if (spent) { this.fail2(spent, 'budget'); live &= ~spent; if (!live) return; }
            doMove(pos, move, PROMOTION_ORDER[p]);
            this.node2(ply + 1, depth - 1, live, pos.ep === NO_SQUARE ? tests : 0);
            undoMove(pos);
            live &= ~this.dead;                                      // a side that failed in there searches no more
            if (!live) return;
          }
        }
      }
    }
    if (!anyMove) this.noLegalMove2(ctx, live);
  }

  /** run2's noLegalMove: a mate fails the search in which the mated side is flagged. */
  noLegalMove2(ctx, live) {
    const mated = this.pos.side === WHITE ? FLAGGED_WHITE : FLAGGED_BLACK;
    if (ctx.checks > 0 && (live & mated)) this.fail2(mated, 'mate');
  }

  /** The searches of the sides in `mask` fail, for `why`. */
  fail2(mask, why) {
    const m = mask & ~this.dead;
    if (m & FLAGGED_WHITE) this.failureWhite = why;
    if (m & FLAGGED_BLACK) this.failureBlack = why;
    this.dead |= m;
  }
}


/* ═══ Mateless · clock.js — the search under a move rule, bounded by the clock (the second version) ═══

   Under a move rule (the game ends by itself, drawn, when the halfmove clock reaches 150 or 100;
   a mate on that move still counts) the question for one side is: can it be mated before the
   game ends?

   From a position with the clock at c, the lines that make no capture and no pawn move stay in
   the region: there the pawns stand still and the material does not change, and a line lasts at
   most moveRule - c plies. A capture or a pawn move (an exit) puts the clock back to 0: what can
   follow is the question without the rule, which the ladder's searches without it answer (the
   exit is dead when they prove the side can never be mated there). So the side cannot be mated
   before the rule when, within moveRule - c plies of the region, no line mates it and no exit
   leads to a position the ladder does not prove dead. That is a finite search, closed by the
   clock rather than by a ply ceiling, and ClockSearch makes it.

   It walks the region depth first, and cuts a position when neither a mate nor an exit can come in
   the plies left (inTime). The bound never says no to what can happen: every man moves as if only
   the pawns stood on the board, and the defender helps. It counts with whole sets of squares:
     the walk of a man     for each man (kind and square) the squares it can stand on after at most m
                           moves, and the squares it can attack from there, one pair of bitboards for
                           each m (makeRows); so "can it get there in time" is one AND;
     an exit in time       that is not dead whatever the position: a pawn push, a pawn taking a pawn,
                           a man's hits after m moves meeting a pawn, two men's walks meeting, a man's
                           walk meeting the squares the enemy pawns attack, an en passant capture. An
                           exit that leaves the mater a bare king, or a single minor piece and no pawn
                           against a bare king, is dead whatever the position (exitInTime);
     a mate in time        for each square k the defending king can reach in time, the mating net
                           there: a check on k and every flight of k closed, covered by an attack or
                           taken by a defending piece. Each mating piece that helps ends on one square,
                           so the mater needs at least the sum of its pieces' moves to squares that
                           cover the net between them. For a placement of the mater's men and a k that
                           is worked out once, as a list of what is left open after how many moves
                           (makeGaps), from each man's list of ways to cover part of that net
                           (makeFront); a node then only asks whether an entry of the list fits in its
                           time and leaves open no more than the defender's pieces can stand on
                           (mateInTime).
   What the bound needs of the pawns is kept while the pawns stay as they are; nothing is worked out
   before a node asks for it.

   The positions met are kept with the clock they were met with (the set of domino.js): one met
   again with a clock no lower is covered by the first visit. With a repetition rule, the positions
   of the repetition set end a line, drawn, as in the Domino search. The budget pays for every
   move played, and for the nodes of the ladder's searches at the exits.

   On 12,962 cases of endings with three to five men (a position, a rule and a clock around the
   position's rule distance: the fewest plies to a mate or to an exit into a position chasolver's
   full analysis calls winnable, from an exact search of the region), with the arbiter page's
   limits (4 plies, 8 nodes), it proves 6,966 of the 6,978 that cannot be mated in time (99.8%) and
   none that can; the Domino search under the rule, with a ply ceiling for its horizon, proved
   5,976 (85.6%) with 20 times the nodes. */

/** The search under a move rule runs where the rule can end a line within this many plies (or the
    caller's ply ceiling, if higher): 20 moves of each side. Further from the rule, a mate in
    time is all but certain, and the search would only find one. */
const REGION_REACH = 40;

/** How many bits a number below 512 has. */
const BITS_IN = Uint8Array.from({ length: 512 }, (_, n) => popcount(n));
const popcount2 = (lo, hi) => popcount(lo) + popcount(hi);
/** The same numbers with room for n. */
function grown(a, n) {
  const b = new Int32Array(n);
  b.set(a);
  return b;
}

/* LEVELS: the tables go up to 75 moves of each side deep, the whole of the 75-move rule; FAR: more
   moves than that. With more than EXACT_MEN men (a composed position: the ways would grow with the
   product of their lists) each square of a net is counted alone, still a bound on the safe side. */
const LEVELS = 76, FAR = 255, EXACT_MEN = 4, MAX_PLACES = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
const MATER_KING = 7;
const OTHER_KING = 0;

// The region of one pawn structure and one mater.
class Region {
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
function regionStart(r) {
  r.started = true;
  r.mater = -1;
  r.stamp = 0;
  r.made = new Int32Array(512);
  r.reach = new Int32Array(77824);
  r.hits = new Int32Array(77824);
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

function forgetPlaces(r) {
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
function regionOpen(r, wpLo, wpHi, bpLo, bpHi, mater, helpers, depth) {
  let t694, t695;
  if (mater === WHITE) {
    const t79Lo = wpLo << 8;
    const t79Hi = (wpHi << 8) | (wpLo >>> 24);
    t694 = ((t79Lo << 1) & -0x01010102) | ((t79Lo >>> 1) & 0x7f7f7f7f);
    t695 = ((t79Hi << 1) & -0x01010102) | ((t79Hi >>> 1) & 0x7f7f7f7f);
  } else {
    const t82Lo = (bpLo >>> 8) | (bpHi << 24);
    const t82Hi = bpHi >>> 8;
    t694 = ((t82Lo << 1) & -0x01010102) | ((t82Lo >>> 1) & 0x7f7f7f7f);
    t695 = ((t82Hi << 1) & -0x01010102) | ((t82Hi >>> 1) & 0x7f7f7f7f);
  }
  const materHitsLo = t694;
  const materHitsHi = t695;
  const t696 = mater === WHITE;
  const ownLo = t696 ? bpLo : wpLo;
  const ownHi = t696 ? bpHi : wpHi;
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
  let restLo = r.kingsLo;
  let restHi = r.kingsHi;
  while ((restLo | restHi) !== 0) {
    const k = firstSquare(restLo, restHi);
    let n = 1;
    const t697 = k << 1;
    let flightsLo = KING_STEPS[t697] & ~ownLo & ~materHitsLo;
    let flightsHi = KING_STEPS[t697 | 1] & ~ownHi & ~materHitsHi;
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
    const t698 = k << 1;
    r.net[t698] = flightsLo | SQ_LO[k];
    r.net[t698 | 1] = flightsHi | SQ_HI[k];
    r.slot[k * 64 + k] = 0;
    r.flight[k * 9] = k;
    while ((flightsLo | flightsHi) !== 0) {
      const sq = firstSquare(flightsLo, flightsHi);
      if (flightsLo !== 0) flightsLo &= flightsLo - 1; else flightsHi &= flightsHi - 1;
      r.slot[k * 64 + sq] = n;
      r.flight[k * 9 + n] = sq;
      n++;
    }
    r.whole[k] = (1 << n) - 1;
  }
  for (let sq = 0; sq < 64; sq++) {   // what each man attacks, the pawns alone on the board
    const t699 = rookIndex(sq, wpLo | bpLo, wpHi | bpHi);
    const rookLo = ROOK_LO[t699];
    const rookHi = ROOK_HI[t699];
    const t700 = bishopIndex(sq, wpLo | bpLo, wpHi | bpHi);
    const bishopLo = BISHOP_LO[t700];
    const bishopHi = BISHOP_HI[t700];
    const t701 = (OTHER_KING * 64 + sq) << 1;
    const t702 = sq << 1;
    r.attack[t701] = KING_STEPS[t702];
    r.attack[t701 | 1] = KING_STEPS[t702 | 1];
    const t703 = (MATER_KING * 64 + sq) << 1;
    const t704 = sq << 1;
    r.attack[t703] = KING_STEPS[t704];
    r.attack[t703 | 1] = KING_STEPS[t704 | 1];
    const t705 = (KNIGHT * 64 + sq) << 1;
    const t706 = sq << 1;
    r.attack[t705] = KNIGHT_STEPS[t706];
    r.attack[t705 | 1] = KNIGHT_STEPS[t706 | 1];
    const t707 = (BISHOP * 64 + sq) << 1;
    r.attack[t707] = bishopLo;
    r.attack[t707 | 1] = bishopHi;
    const t708 = (ROOK * 64 + sq) << 1;
    r.attack[t708] = rookLo;
    r.attack[t708 | 1] = rookHi;
    const t709 = (QUEEN * 64 + sq) << 1;
    r.attack[t709] = rookLo | bishopLo;
    r.attack[t709 | 1] = rookHi | bishopHi;
  }
  forgetPlaces(r);
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
function makeRows(r, index, sq) {
  let t711, t712;
  const from = index * 64 + sq;
  let openLo = ~(r.wpLo | r.bpLo);
  let openHi = ~(r.wpHi | r.bpHi);
  let seenLo = SQ_LO[sq];
  let seenHi = SQ_HI[sq];
  const t710 = from << 1;
  let hitsLo = r.attack[t710];
  let hitsHi = r.attack[t710 | 1];
  r.made[from] = r.stamp;
  if (index === MATER_KING || index === OTHER_KING) {   // a king never steps where a pawn attacks
    const white = (index === MATER_KING) === (r.mater === WHITE);
    if (white) {
      const t84Lo = (r.bpLo >>> 8) | (r.bpHi << 24);
      const t84Hi = r.bpHi >>> 8;
      t711 = ((t84Lo << 1) & -0x01010102) | ((t84Lo >>> 1) & 0x7f7f7f7f);
      t712 = ((t84Hi << 1) & -0x01010102) | ((t84Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t85Lo = r.wpLo << 8;
      const t85Hi = (r.wpHi << 8) | (r.wpLo >>> 24);
      t711 = ((t85Lo << 1) & -0x01010102) | ((t85Lo >>> 1) & 0x7f7f7f7f);
      t712 = ((t85Hi << 1) & -0x01010102) | ((t85Hi >>> 1) & 0x7f7f7f7f);
    }
    openLo &= ~t711;
    openHi &= ~t712;
  }
  for (let to = 0; to < 64; to++) {
    r.moves[from * 64 + to] = FAR;
  }
  r.moves[from * 64 + sq] = 0;
  const t713 = (from * LEVELS) << 1;
  r.reach[t713] = seenLo;
  r.reach[t713 | 1] = seenHi;
  const t714 = (from * LEVELS) << 1;
  r.hits[t714] = hitsLo;
  r.hits[t714 | 1] = hitsHi;
  for (let m = 1; m <= r.depth; m++) {
    let freshLo = hitsLo & openLo & ~seenLo;
    let freshHi = hitsHi & openHi & ~seenHi;
    seenLo |= freshLo;
    seenHi |= freshHi;
    while ((freshLo | freshHi) !== 0) {
      const to = firstSquare(freshLo, freshHi);
      if (freshLo !== 0) freshLo &= freshLo - 1; else freshHi &= freshHi - 1;
      const t715 = (index * 64 + to) << 1;
      hitsLo |= r.attack[t715];
      hitsHi |= r.attack[t715 | 1];
      r.moves[from * 64 + to] = m;
    }
    const t716 = (from * LEVELS + m) << 1;
    r.reach[t716] = seenLo;
    r.reach[t716 | 1] = seenHi;
    const t717 = (from * LEVELS + m) << 1;
    r.hits[t717] = hitsLo;
    r.hits[t717 | 1] = hitsHi;
  }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
function makeFront(r, index, sq, k) {
  let t720, t721, t724, t725;
  if (r.frontsUsed + 600 > r.frontsSize) {
    r.fronts = grown(r.fronts, 2 * r.frontsSize);
    r.frontsSize *= 2;
  }
  const at = r.frontsUsed;
  let end = at + 1;
  let all = 0;
  const from = (index * 64 + sq) * LEVELS;
  // a man never stands on k, and the mater's king neither gives the check nor stands next to k
  if (index === MATER_KING) {
    const t718 = k << 1;
    t720 = r.net[t718] & ~SQ_LO[k];
    t721 = r.net[t718 | 1] & ~SQ_HI[k];
  } else {
    const t719 = k << 1;
    t720 = r.net[t719];
    t721 = r.net[t719 | 1];
  }
  const netLo = t720;
  const netHi = t721;
  let beforeLo = 0;
  let beforeHi = 0;
  let usefulLo = 0;   // the squares it covers something from
  let usefulHi = 0;
  let restLo = netLo;
  let restHi = netHi;
  while ((restLo | restHi) !== 0) {
    const t722 = (index * 64 + firstSquare(restLo, restHi)) << 1;
    usefulLo |= r.attack[t722];
    usefulHi |= r.attack[t722 | 1];
    if (restLo !== 0) restLo &= restLo - 1; else restHi &= restHi - 1;
  }
  if (index === MATER_KING) {
    const t723 = k << 1;
    t724 = ~KING_STEPS[t723] & ~SQ_LO[k];
    t725 = ~KING_STEPS[t723 | 1] & ~SQ_HI[k];
  } else {
    t724 = ~SQ_LO[k];
    t725 = ~SQ_HI[k];
  }
  usefulLo &= t724;
  usefulHi &= t725;
  for (let m = 0; m <= r.depth; m++) {
    const t726 = (from + m) << 1;
    let squaresLo = r.reach[t726] & ~beforeLo & usefulLo;
    let squaresHi = r.reach[t726 | 1] & ~beforeHi & usefulHi;
    const t727 = (from + m) << 1;
    beforeLo = r.reach[t727];
    beforeHi = r.reach[t727 | 1];
    while ((squaresLo | squaresHi) !== 0) {
      const t728 = (index * 64 + firstSquare(squaresLo, squaresHi)) << 1;
      let wLo = r.attack[t728] & netLo;
      let wHi = r.attack[t728 | 1] & netHi;
      let mask = 0;
      if (squaresLo !== 0) squaresLo &= squaresLo - 1; else squaresHi &= squaresHi - 1;
      while ((wLo | wHi) !== 0) {
        mask |= 1 << r.slot[k * 64 + firstSquare(wLo, wHi)];
        if (wLo !== 0) wLo &= wLo - 1; else wHi &= wHi - 1;
      }
      let useless = false;
      for (let i = at + 1; i < end; i++) {
        if ((r.fronts[i] & mask) === mask) {
          useless = true;
        }
      }
      if (useless) {
        continue;
      }
      let kept = at + 1;   // drop the ways of the same cost that cover less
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
class Clock {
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
    this.pawnTakes = new Array(2).fill(false);   // can one of its pawns take a pawn; is a man worth taking
    this.victim = new Array(16).fill(false);
    this.found = new Int32Array(256);   // the list being made; no way of this many moves or more can add to it
    this.foundCount = 0;
    this.limit = 0;
    this.front = new Int32Array(16);   // the men's fronts, and all that the men from each on can cover
    this.beyond = new Int32Array(17);
  }
}

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
function addGap(c, cost, open) {
  let n = 0;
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
function coverNet(c, whole, j, cost, covered) {
  const fronts = c.region.fronts;
  const best = whole & ~(covered | c.beyond[j]);
  let i = c.front[j] + 1;
  if (!((best & 1) === 0 && BITS_IN[best] <= c.helpers)) {
    return;
  }
  for (let f = 0; f < c.foundCount; f++) {
    if ((c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) === 0) {
      return;
    }
  }
  if (j === c.materMen - 1) {
    const t87 = whole & ~covered;
    if ((t87 & 1) === 0 && BITS_IN[t87] <= c.helpers) {
      addGap(c, cost, whole & ~covered);
    }
    while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
      const open = whole & ~(covered | fronts[i]);
      if ((open & 1) === 0 && BITS_IN[open] <= c.helpers) {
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
function makeGaps(c, place, k) {
  const r = c.region;
  const whole = r.whole[k];
  c.foundCount = 0;
  c.limit = r.depth + 1;
  c.beyond[c.materMen] = 0;
  for (let j = c.materMen - 1; j >= 0; j--) {
    let at = r.frontAt[(c.materIndex[j] * 64 + c.materSquare[j]) * 64 + k];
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
      let open = whole;
      for (let j = 0; j < c.materMen; j++) {
        let i = c.front[j] + 1;
        while (r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m) {
          open &= ~r.fronts[i];
          i++;
        }
      }
      if ((open & 1) === 0 && BITS_IN[open] <= c.helpers) {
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
    let j = r.gapsUsed + i;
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

function placeHash(aLo, aHi, bLo, bHi, cLo, cHi) {
  const h = Math.imul(aLo, 0x9e3779b1) ^ Math.imul(aHi, 0x85ebca77) ^ Math.imul(bLo, 0xc2b2ae3d) ^ Math.imul(bHi, 0x27d4eb2f) ^
            Math.imul(cLo, 0x165667b1) ^ Math.imul(cHi, 0xd3a2646d);
  return Math.imul(h ^ (h >>> 15), 0x85ebca6b) >>> 8;
}

// The number of the placement of the mater's men.
function findPlace(r, aLo, aHi, bLo, bHi, cLo, cHi) {
  let t730, t731;
  let last = 2 * r.placesSize - 1;
  let slot = placeHash(aLo, aHi, bLo, bHi, cLo, cHi) & last;
  while (r.placeSlots[slot] >= r.firstPlace) {
    const number = r.placeSlots[slot] - r.firstPlace;
    const i = PLACE * number;
    const t729 = i << 1;
    if (r.places[t729] === aLo && r.places[t729 | 1] === aHi && (t730 = (i + 1) << 1, r.places[t730] === bLo && r.places[t730 | 1] === bHi) && (t731 = (i + 2) << 1, r.places[t731] === cLo && r.places[t731 | 1] === cHi)) {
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
        const t732 = (PLACE * i) << 1;
        const xLo = r.places[t732];
        const xHi = r.places[t732 | 1];
        const t733 = (PLACE * i + 1) << 1;
        const yLo = r.places[t733];
        const yHi = r.places[t733 | 1];
        const t734 = (PLACE * i + 2) << 1;
        const zLo = r.places[t734];
        const zHi = r.places[t734 | 1];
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
  const t735 = at << 1;
  r.places[t735] = aLo;
  r.places[t735 | 1] = aHi;
  const t736 = (at + 1) << 1;
  r.places[t736] = bLo;
  r.places[t736 | 1] = bHi;
  const t737 = (at + 2) << 1;
  r.places[t737] = cLo;
  r.places[t737 | 1] = cHi;
  const t738 = (at + 3) << 1;
  r.places[t738] = 0;
  r.places[t738 | 1] = 0;
  const t739 = (at + 4) << 1;
  r.places[t739] = 0;
  r.places[t739 | 1] = 0;
  r.placeSlots[slot] = r.firstPlace + place;
  r.placesUsed++;
  return place;
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
function helpersStand(c, k, open, used, moves) {
  if (open === 0) {
    return true;
  }
  const r = c.region;
  const number = lowestBit(open);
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
function mateInTime(c, p, left) {
  const r = c.region;
  const materMoves = p.side === r.mater;
  const most = materMoves ? (left + 1) >> 1 : left >> 1;   // the moves each side has
  const own = materMoves ? most - 1 : most;
  if (most < 1) {
    return false;
  }
  let checksLo = 0;   // the squares some man may attack by then: any but the king, any
  let checksHi = 0;
  let coveredLo = 0;
  let coveredHi = 0;
  for (let j = 0; j < c.materMen; j++) {
    const t740 = ((c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most) << 1;
    const hitsLo = r.hits[t740];
    const hitsHi = r.hits[t740 | 1];
    if (c.materIndex[j] !== MATER_KING) {
      checksLo |= hitsLo;
      checksHi |= hitsHi;
    }
    coveredLo |= hitsLo;
    coveredHi |= hitsHi;
  }
  const t741 = (c.king * LEVELS + own) << 1;
  let squaresLo = r.reach[t741] & r.kingsLo & checksLo;
  let squaresHi = r.reach[t741 | 1] & r.kingsHi & checksHi;
  if ((squaresLo | squaresHi) === 0) {
    return false;
  }
  const m = r.mater;
  const t742 = m | QUEEN;
  const queensLo = p.lo[t742];
  const queensHi = p.hi[t742];
  const t743 = m | ROOK;
  const rooksLo = p.lo[t743];
  const rooksHi = p.hi[t743];
  const t744 = m | BISHOP;
  const bishopsLo = p.lo[t744];
  const bishopsHi = p.hi[t744];
  const t745 = m | KNIGHT;
  const knightsLo = p.lo[t745];
  const knightsHi = p.hi[t745];
  const t746 = m | KING;
  const kingLo = p.lo[t746];
  const kingHi = p.hi[t746];
  const place = findPlace(r, queensLo | rooksLo | kingLo, queensHi | rooksHi | kingHi, queensLo | bishopsLo | kingLo, queensHi | bishopsHi | kingHi, knightsLo | rooksLo | bishopsLo | kingLo, knightsHi | rooksHi | bishopsHi | kingHi);
  const at = PLACE * place;
  const t747 = (at + 4) << 1;
  squaresLo &= ~r.places[t747];
  squaresHi &= ~r.places[t747 | 1];
  while ((squaresLo | squaresHi) !== 0) {
    const k = firstSquare(squaresLo, squaresHi);
    const t748 = k << 1;
    const openLo = r.net[t748] & ~coveredLo;
    const openHi = r.net[t748 | 1] & ~coveredHi;
    if (squaresLo !== 0) squaresLo &= squaresLo - 1; else squaresHi &= squaresHi - 1;
    if ((openLo | openHi) !== 0 && (c.helpers === 0 || (((openLo & (openLo - 1)) | (openLo !== 0 ? openHi : openHi & (openHi - 1))) !== 0 && popcount2(openLo, openHi) > c.helpers))) {
      continue;
    }
    const t749 = (at + 3) << 1;
    if (((r.places[t749] & SQ_LO[k]) | (r.places[t749 | 1] & SQ_HI[k])) === 0) {
      const t750 = (at + 3) << 1;
      r.places[t750] |= SQ_LO[k];
      r.places[t750 | 1] |= SQ_HI[k];
      if (!makeGaps(c, place, k)) {
        const t751 = (at + 4) << 1;
        r.places[t751] |= SQ_LO[k];
        r.places[t751 | 1] |= SQ_HI[k];
      }
    }
    const t752 = (at + 4) << 1;
    if (((r.places[t752] & SQ_LO[k]) | (r.places[t752 | 1] & SQ_HI[k])) !== 0) {
      continue;
    }
    let i = r.gapAt[place * 64 + k];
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
function exitInTime(c, p, left) {
  let t757, t758, t760, t761;
  const r = c.region;
  const us = p.side >> 3;
  if (p.ep !== NO_SQUARE) {
    return true;
  }
  if (left >= 2 && ((c.pushes[0] | c.pushes[2] | c.pushes[1] | c.pushes[3]) !== 0 || c.pawnTakes[0] || c.pawnTakes[1])) {
    return true;
  }
  const t753 = us << 1;
  if (((c.pushes[t753] & ~(p.lo[8] | p.lo[0])) | (c.pushes[t753 | 1] & ~(p.hi[8] | p.hi[0]))) !== 0 || c.pawnTakes[us]) {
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
    let metLo = 0;   // where a man worth taking may stand by then
    let metHi = 0;
    const menTaken = mater ? c.helpers : c.materMen;
    const menTaking = mater ? c.materMen : c.helpers;
    for (let j = 0; j < menTaken; j++) {
      const index = mater ? c.helperIndex[j] : c.materIndex[j];
      const sq = mater ? c.helperSquare[j] : c.materSquare[j];
      if (index !== MATER_KING && c.victim[(by === 0 ? WHITE : BLACK) | index]) {
        const t754 = ((index * 64 + sq) * LEVELS + other) << 1;
        metLo |= r.reach[t754];
        metHi |= r.reach[t754 | 1];
      }
    }
    const t755 = by << 1;
    if (((metLo & c.pawnsHit[t755]) | (metHi & c.pawnsHit[t755 | 1])) !== 0) {
      return true;
    }
    for (let j = 0; j < menTaking; j++) {
      const index = mater ? c.materIndex[j] : c.helperIndex[j];
      const sq = mater ? c.materSquare[j] : c.helperSquare[j];
      const row = index * 64 + sq;
      const t756 = (row * LEVELS + most) << 1;
      if (((r.reach[t756] & metLo & ~SQ_LO[sq]) | (r.reach[t756 | 1] & metHi & ~SQ_HI[sq])) !== 0 || (t757 = (row * LEVELS + most - 1) << 1, t758 = by << 1, ((r.hits[t757] & c.prey[t758]) | (r.hits[t757 | 1] & c.prey[t758 | 1])) !== 0)) {
        return true;
      }
    }
    if (!mater) {
      const t759 = (c.king * LEVELS + most) << 1;
      if (((r.reach[t759] & metLo & ~SQ_LO[c.king]) | (r.reach[t759 | 1] & metHi & ~SQ_HI[c.king])) !== 0 || (t760 = (c.king * LEVELS + most - 1) << 1, t761 = by << 1, ((r.hits[t760] & c.prey[t761]) | (r.hits[t760 | 1] & c.prey[t761 | 1])) !== 0)) {
        return true;
      }
    }
  }
  return false;
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
function inTime(c, p, left) {
  const r = c.region;
  const t762 = r.mater | PAWN;
  let materLo = p.lo[r.mater] & ~p.lo[t762];
  let materHi = p.hi[r.mater] & ~p.hi[t762];
  const t763 = r.mater ^ WHITE;
  const t764 = (r.mater ^ WHITE) | PAWN;
  let othersLo = p.lo[t763] & ~p.lo[t764];
  let othersHi = p.hi[t763] & ~p.hi[t764];
  c.materMen = 0;
  while ((materLo | materHi) !== 0) {
    const sq = firstSquare(materLo, materHi);
    let kind = p.board[sq] & 7;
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
    const sq = firstSquare(othersLo, othersHi);
    let kind = p.board[sq] & 7;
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
function deadWithout(p, mater, man) {
  const t765 = mater | QUEEN;
  let q = popcount2(p.lo[t765], p.hi[t765]);
  const t766 = mater | ROOK;
  let r = popcount2(p.lo[t766], p.hi[t766]);
  const t767 = mater | BISHOP;
  let b = popcount2(p.lo[t767], p.hi[t767]);
  const t768 = mater | KNIGHT;
  let n = popcount2(p.lo[t768], p.hi[t768]);
  const t769 = mater | PAWN;
  let pawns = popcount2(p.lo[t769], p.hi[t769]);
  const t770 = mater ^ WHITE;
  let others = popcount2(p.lo[t770], p.hi[t770]) - 1;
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
function clockOpen(c, p, mater, left) {
  let t773, t774, t776, t777;
  const wpLo = p.lo[9];
  const wpHi = p.hi[9];
  const bpLo = p.lo[1];
  const bpHi = p.hi[1];
  const pawnsLo = wpLo | bpLo;
  const pawnsHi = wpHi | bpHi;
  const other = mater ^ WHITE;
  const t771 = other | PAWN;
  const helpers = popcount2(p.lo[other] & ~p.lo[t771], p.hi[other] & ~p.hi[t771]) - 1;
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
    const t772 = i << 1;
    if (white) {
      t773 = ownLo << 8;
      t774 = (ownHi << 8) | (ownLo >>> 24);
    } else {
      t773 = (ownLo >>> 8) | (ownHi << 24);
      t774 = ownHi >>> 8;
    }
    c.pushes[t772] = t773 & ~pawnsLo;
    c.pushes[t772 | 1] = t774 & ~pawnsHi;
    const t775 = i << 1;
    if (white) {
      const t88Lo = ownLo << 8;
      const t88Hi = (ownHi << 8) | (ownLo >>> 24);
      t776 = ((t88Lo << 1) & -0x01010102) | ((t88Lo >>> 1) & 0x7f7f7f7f);
      t777 = ((t88Hi << 1) & -0x01010102) | ((t88Hi >>> 1) & 0x7f7f7f7f);
    } else {
      const t89Lo = (ownLo >>> 8) | (ownHi << 24);
      const t89Hi = ownHi >>> 8;
      t776 = ((t89Lo << 1) & -0x01010102) | ((t89Lo >>> 1) & 0x7f7f7f7f);
      t777 = ((t89Hi << 1) & -0x01010102) | ((t89Hi >>> 1) & 0x7f7f7f7f);
    }
    c.pawnsHit[t775] = t776;
    c.pawnsHit[t775 | 1] = t777;
    const t778 = i << 1;
    c.prey[t778] = worth ? enemiesLo : 0;
    c.prey[t778 | 1] = worth ? enemiesHi : 0;
    const t779 = i << 1;
    const t780 = i << 1;
    c.pawnTakes[i] = ((c.pawnsHit[t779] & c.prey[t780]) | (c.pawnsHit[t779 | 1] & c.prey[t780 | 1])) !== 0;
    for (let kind = QUEEN; kind <= BISHOP; kind++) {
      const man = (i << 3) | kind;
      c.victim[man] = (p.lo[man] | p.hi[man]) !== 0 && !deadWithout(p, mater, man);
    }
  }
}

class ClockSearch {
  constructor() {
    this.pos = new Position();
    this.seen = new PositionSet();
    this.dead = new PositionSet();
    this.key = new Int32Array(KEY_WORDS);
    this.moves = new Int32Array(MOVE_STRIDE * 160);
    this.running = false;
    this.clock = new Clock();
  }

  /** Can `flagged` be mated before the move rule ends the game? Searches the region of `root`
      (see above) and reports { proven, failure, budgetLeft, ruled } as Domino.run does: proven,
      no mate can come in time; failure 'mate' (a mate in time), 'horizon' (an exit in time that
      the ladder does not prove dead: where this search sees no further) or 'budget'. repeat: null, or the repetition set (domino.js);
      exitDead(pos, flagged) the ladder at an exit: { proven, nodes }. */
  run(root, flagged, moveRule, budget, repeat, exitDead) {
    if (this.running) throw new Error('the clock search was started again while running');
    this.running = true;
    try {
      const pos = this.pos;
      pos.copyFrom(root);
      this.flagged = flagged; this.moveRule = moveRule; this.budget = budget; this.failure = null;
      this.repeat = repeat && repeat.count > 0 ? repeat : null; this.exitDead = exitDead;
      this.seen.clear(); this.dead.clear();
      const mater = flagged ^ WHITE;
      if (!hasLegalMove(pos)) {
        const mated = pos.side === flagged && inCheck(pos);
        return { proven: !mated, failure: mated ? 'mate' : null, budgetLeft: budget, ruled: false };
      }
      const left = moveRule - pos.halfmove;
      this.bounded = pos.castling === 0 && left > 0 && left <= 2 * (LEVELS - 1);   // castling would let a king or rook jump
      if (this.bounded) clockOpen(this.clock, pos, mater, left);
      const hit = this.node(0);
      if (pos.undoTop !== 0) throw new Error('the clock search left moves on the board');
      return { proven: !hit, failure: hit ? this.failure : null, budgetLeft: Math.max(this.budget, 0), ruled: !hit };
    } finally {
      this.running = false;
      this.exitDead = null;
    }
  }

  /** The search from the position on the board: true when it found a mate or a live exit in time
      (or ran out of budget), false when none can come from here. */
  node(ply) {
    const pos = this.pos, key = this.key;
    writeKey(pos, key, 0);
    const h = hashKey(key, 0);
    if (this.repeat && this.repeat.has(key, 0, h)) return false;        // the repetition rule ends the game: drawn
    if (!this.seen.add(key, 0, h, Math.min(pos.halfmove, 0x7fffffff))) return false;   // met before: covered there
    const rem = this.moveRule - pos.halfmove;
    if (rem <= 0) return false;                       // the move rule ends the game (a mate was seen when made)
    if (this.bounded && !inTime(this.clock, pos, rem)) return false;   // nothing can come in time
    const moves = this.moves, base = ply * MOVE_STRIDE, n = generateLegalMoves(pos, moves, base), flagged = this.flagged;
    // the exits first: one that is alive ends the search at once
    for (let pass = 0; pass < 2; pass++) for (let i = 0; i < n; i++) {
      const move = moves[base + i], from = move & 63, to = (move >> 6) & 63, flags = move >> 12;
      const exit = (pos.board[to] !== 0 && !(flags & FLAG_CASTLE)) || (flags & FLAG_EP) !== 0 || (pos.board[from] & 7) === PAWN;
      if (exit !== (pass === 0)) continue;
      const choices = flags & FLAG_PROMO ? 4 : 1;
      for (let c = 0; c < choices; c++) {
        if (!(this.budget-- > 0)) { this.failure = 'budget'; return true; }
        doMove(pos, move, PROMOTION_ORDER[c]);
        let hit = false;
        if (pos.side === flagged && inCheck(pos) && !hasLegalMove(pos)) { this.failure = 'mate'; hit = true; }
        else if (exit) { if (!this.exitIsDead()) { this.failure = 'horizon'; hit = true; } }
        else hit = this.node(ply + 1);
        undoMove(pos);
        if (hit) return true;
      }
    }
    return false;
  }

  /** Is the exit on the board dead (the ladder proves the flagged side can never be mated there)?
      Its nodes are paid from the budget; the dead ones are kept. */
  exitIsDead() {
    const pos = this.pos, key = this.key;
    writeKey(pos, key, 0);
    const h = hashKey(key, 0);
    if (this.dead.has(key, 0, h)) return true;
    const r = this.exitDead(pos, this.flagged);
    this.budget -= r.nodes;
    if (r.proven) { writeKey(pos, key, 0); this.dead.add(key, 0, h); }
    return r.proven;
  }

}


/* ═══ Mateless · ladder.js — the ladder: when each rung is asked, and the flags a game keeps ═══

   The rungs answer one question for one side, "can it never be mated?":
     1. the material test   (material.js)
     2. the lock detector   (lock.js)
     3. the Domino search   (domino.js), 3 plies and 10 nodes
     4. where the Domino search fails without finding a mate, the stuck mater move by move, then
        the search's second tier, 9 plies and 5,000 nodes (the second version, below)
     5. under a move rule (moveRule 150 or 100) or a repetition rule (repetition 5 or 3, with the
        game's history), the second version, below: a search with the rules ending lines, where
        they can end one (the clock search, clock.js, near the move rule)
   This layer puts them together: for one position (proveCannotBeMated, proveBoth, isDeadPosition)
   and for a game played move by move (Flags). What a proof means for the result of a game is the
   game layer's business (game.js); here a side is only proven unable to mate, or not.

   From the board it needs nothing beyond what the rungs need, and the halfmove clock and the en
   passant square, which say when the static tests can have changed. */

/* The flagged side is the one to be proven unable to be mated: "White can never mate" is the
   proof with Black flagged. The search is shared by every call (see the notes on porting in
   index.js). */
const sharedSearch = new Domino();
/* The search under a move rule (clock.js), shared the same way. */
const sharedClock = new ClockSearch();

/* ─── After the first search (the second version) ──────────────────────────────────────

   Where the first search (3 plies and 10 nodes, the first version's) fails without finding a
   mate, two more things can still prove the side, in this order: the stuck mater move by move
   (stuckEvery, in lock.js), on the bitboards, and the second tier, the same search at 9 plies and
   5,000 nodes (a king that must take a last queen or rook, and then a pawn ending that runs into
   stalemate or a lock, takes more than 3 plies or 10 nodes). A search that found a mate has proven nothing can be
   proven: there the ladder stops. A budget is a ceiling, not a cost: a search ends when its lines
   do, by a proof, a mate, or lines that reach its ply ceiling.

   On chasolver's list of 19 November 2026 (204,484 rows) the first search leaves 645 rows
   unproven without a mate; the stuck mater proves 345 of them, the second tier all but 2 of the
   other 300: 1k6/1P5p/BP3p2/1P6/8/8/5PKP/8 b (a tempo, proven by a search of 25 plies) and
   8/7p/5p1P/5p1K/5Pp1/6P1/b3k3/8 w (a bishop's cage that only a search of 150 plies under the
   75-move rule proves). The arbiter page has such a search, for analyses after the game, as a third
   tier; it is not part of the engine, which runs after every move.
   Until 26 November 2026 the second tier (then 9 plies and 10,000 nodes, after a first search of
   6 plies and 100) ran only after a failure on the budget, or on the horizon with no knight, rook
   or queen on the board and a king shut in; after a first search of 3 plies that left 14 rows
   unproven.

   Like the first search they prove only what they prove: a failure is no claim that a mate
   exists. */

/** Does the next tier run after a search that failed for `failure`? After any failure but a mate. */
function deepAllowed(pos, failure) {
  return failure === 'budget' || failure === 'horizon';
}

/** The second tier in a game (Flags.update): of the sides in `open`, whose first searches failed for
    fw (White flagged) and fb, those it is allowed for and proves, both in one walk. */
function secondTier(pos, open, fw, fb) {
  let deep = 0;
  if ((open & FLAGGED_WHITE) && deepAllowed(pos, fw)) deep |= FLAGGED_WHITE;
  if ((open & FLAGGED_BLACK) && deepAllowed(pos, fb)) deep |= FLAGGED_BLACK;
  if (!deep) return 0;
  const d = sharedSearch.run2(pos, deep, DOMINO_DEEP_PLY, DOMINO_DEEP_BUDGET, { rootStatic: false });
  return (d[0].proven ? FLAGGED_WHITE : 0) | (d[1].proven ? FLAGGED_BLACK : 0);
}

/* ─── The move rule (the second version) ─────────────────────────────────────────────────

   A game ends by itself, drawn, once 75 moves of each side have passed with no capture and no
   pawn move (FIDE 9.6.2: the halfmove clock at 150), and on some platforms already at 50 (100).
   Then a mate that would come later can never come, and a side that could mate only after it
   cannot mate at all. With a moveRule (0, the default: none) the ladder takes that into account:
   a side the searches above leave unproven is searched again under the rule, once, by the clock
   search (clock.js): the positions reachable without a capture or a pawn move, as far as the
   clock lets a line go, cut by a lower bound on the plies to a mate or to an exit. An exit (a
   capture or a pawn move, which puts the clock back to 0) is judged by the searches above,
   without the rule, with the caller's limits. It runs where the rule can end a line within
   REGION_REACH (40) plies, or within the deeper of the two tiers' ply ceilings if that is more,
   with a budget of at least DOMINO_RULE_BUDGET (200,000) nodes, which pays for the exits'
   searches too. Further from the rule a mate in time is all but certain, and the search would
   only find one. A game comes that close to the rule rarely (in chasolver's 201,060 Lichess rows,
   one flag fell with the clock above 99, none above 139). King and queen against king
   (k7/3Q4/8/8/8/8/8/K7 w, a helpmate of 9 plies at the shortest) under the 50-move rule: up to
   the clock at 91 a mate comes in time, from 92 on none can, and the clock search proves it in
   58 nodes (the Domino search under the rule, with a ply ceiling for its horizon,
   needed 160,185 at 92, and with 10,000 nodes fell to the safe side up to 95). A search that
   finds a mate under the rule has found one before the rule ends the game: no search follows
   it.

   Since it runs only after the searches without the rule have failed, every proof they make
   stands, with the same nodes; the rule can only add proofs, never take one away. A proof under
   the rule holds for a game that ends at that rule: a game that goes on past it needs the proof
   without it. So a game under a rule must end at that rule (gameStatus's moveRule, game.js).
   With the 75-move rule a proof holds under the 50-move rule too (its lines are cut sooner), not
   the other way round.

   The repetition rule works the same way. A game ends by itself, drawn, when a position occurs for
   the fifth time (FIDE 9.6.1), and on some platforms already for the third. With a repetition (0,
   the default: none) and the game's history (the positions before the root since the last capture
   or pawn move), the positions the game has already had repetition − 1 times end a line, drawn,
   wherever the search meets them (the clock search's repeat, and Domino.run's). That only
   matters with a history: a position of the line that comes back is covered by the search's
   memory already. In a cage that is what proves it; but where the only move leads, a few plies
   on, into a position the game has had four times, only the rule ends the line. The searches
   under the rules run when the move rule can end a line within the clock search's reach (then
   the clock search, with the repetition set too), or when there is such a position (then the
   Domino search with it: the first tier's limits, or the second tier's where it was allowed
   without the rules, with its budget). Same as the move rule, a proof under a repetition rule
   holds for a game that ends at it, and fivefold's holds under threefold too. */

/** The positions of a history that occur there at least repetition − 1 times: there a line ends,
    the game drawn. history: { keys, n }, the codes (KEY_WORDS words each) of the game's positions
    before the root since its last capture or pawn move. Returns null when there are none, or no
    rule or no history. A position comes back at the earliest 4 plies later, so with fewer than
    4 (repetition − 2) + 1 positions none can have occurred repetition − 1 times. */
const repeatSet = new PositionSet();
function repetitionSet(repetition, history) {
  if (!repetition || !history) return null;
  const k = history.keys, n = history.n, need = repetition - 1;
  if (!(n >= 4 * (repetition - 2) + 1)) return null;
  repeatSet.clear();
  for (let a = 0; a < n; a++) {
    let c = 0;
    for (let b = 0; b < n && c < need; b++) if (keysEqual(k, a * KEY_WORDS, k, b * KEY_WORDS)) c++;
    if (c >= need) repeatSet.add(k, a * KEY_WORDS, hashKey(k, a * KEY_WORDS));
  }
  return repeatSet.count ? repeatSet : null;
}

/** The searches again under the rules, once, for a side the searches without them left unproven
    (failure: why the first tier failed): repeat is the repetition set or null. The ply ceiling is
    the deeper of the two tiers' (deepBudget 0: the first tier's). Where the move rule can end a
    line within REGION_REACH plies or that ceiling, the clock search, with a budget of the larger
    of the tiers' and DOMINO_RULE_BUDGET; with only a repetition set, the Domino search with it, its
    budget the first tier's, or the second tier's where it was allowed without the rules. Returns
    { r, nodes }, or null when no rule can end a line. */
function ruleSearch(pos, flagged, moveRule, repeat, failure, maxPly, budget, deepPly, deepBudget) {
  const ply = deepBudget > 0 ? Math.max(maxPly, deepPly) : maxPly;
  const near = moveRule > 0 && pos.halfmove + Math.max(ply, REGION_REACH) >= moveRule;
  if (!near && !repeat) return null;
  if (near) {
    const nodes = Math.max(budget, deepBudget, DOMINO_RULE_BUDGET);
    const r = sharedClock.run(pos, flagged, moveRule, nodes, repeat,
                              (p, f) => exitProof(p, f, maxPly, budget, deepPly, deepBudget));
    return { r, nodes: nodes - r.budgetLeft };
  }
  const nodes = Math.max(budget, deepBudget > 0 && deepAllowed(pos, failure) ? deepBudget : 0);
  const r = sharedSearch.run(pos, flagged, ply, nodes, { rootStatic: false, repeat });
  return { r, nodes: nodes - r.budgetLeft };
}

/** The ladder without the rules at an exit of the clock search (a position after a capture or a
    pawn move): the static tests, the first search, then where it fails without a mate the stuck
    mater and the second tier. Returns { proven, nodes }. */
function exitProof(pos, flagged, maxPly, budget, deepPly, deepBudget) {
  if (cannotMate(pos, flagged)) return { proven: true, nodes: 0 };
  let r = sharedSearch.run(pos, flagged, maxPly, budget, { rootStatic: false }), nodes = budget - r.budgetLeft;
  if (!r.proven && deepAllowed(pos, r.failure)) {
    if (stuckEvery(pos, flagged)) return { proven: true, nodes };
    if (deepBudget > 0) {
      r = sharedSearch.run(pos, flagged, deepPly, deepBudget, { rootStatic: false });
      nodes += deepBudget - r.budgetLeft;
    }
  }
  return { proven: r.proven, nodes };
}

/** moveRule must be 0 (none), 100 or 150; repetition 0 (none), 3 or 5. */
function checkMoveRule(moveRule) {
  if (moveRule !== 0 && moveRule !== 100 && moveRule !== 150) fail('moveRule must be 0, 100 or 150');
}
function checkRepetition(repetition) {
  if (repetition !== 0 && repetition !== 3 && repetition !== 5) fail('repetition must be 0, 3 or 5');
}

/** Can `flagged` never be mated? The static tests at the root, then the Domino search (by
    default 3 plies, 10 nodes) and, where it fails without a mate, the stuck mater move by move and
    the search's second tier (9 plies, 5,000 nodes; deepBudget 0: none) and, with a moveRule or a
    repetition (and the game's history: { keys, n }, see repetitionSet), the searches under the
    rules (see above). Returns { proven, staticProof, failure, foundBy, nodes, deep, stuck, ruled }:
    staticProof says the static tests proved it at the root; failure is 'mate', 'horizon' or
    'budget' when nothing was proven ('mate' with foundBy 'search': the search played a line that
    mates, under the rule when it ran: then a mate before the rule ends the game); nodes counts
    the moves the searches played; deep says the second tier ran; stuck says the stuck mater proved
    it; ruled says the searches under the rule ran, and the answer is theirs. */
function proveCannotBeMated(pos, flagged, { maxPly = DOMINO_PLY, budget = DOMINO_BUDGET,
                                                   deepPly = DOMINO_DEEP_PLY, deepBudget = DOMINO_DEEP_BUDGET,
                                                   moveRule = 0, repetition = 0, history = null } = {}) {
  checkMoveRule(moveRule); checkRepetition(repetition);
  if (cannotMate(pos, flagged)) return { proven: true, staticProof: true, failure: null, foundBy: null, nodes: 0, deep: false, stuck: false, ruled: false };
  let r = sharedSearch.run(pos, flagged, maxPly, budget, { rootStatic: false }), nodes = budget - r.budgetLeft, deep = false;
  const firstFailure = r.failure;
  if (!r.proven && deepAllowed(pos, r.failure)) {
    if (stuckEvery(pos, flagged))
      return { proven: true, staticProof: false, failure: null, foundBy: null, nodes, deep: false, stuck: true, ruled: false };
    if (deepBudget > 0) {
      r = sharedSearch.run(pos, flagged, deepPly, deepBudget, { rootStatic: false });
      nodes += deepBudget - r.budgetLeft; deep = true;
    }
  }
  let ruled = false;
  if (!r.proven && (moveRule > 0 || repetition > 0)) {
    const u = ruleSearch(pos, flagged, moveRule, repetitionSet(repetition, history), firstFailure, maxPly, budget, deepPly, deepBudget);
    if (u) { r = u.r; nodes += u.nodes; ruled = true; }
  }
  return { proven: r.proven, staticProof: false, failure: r.failure, foundBy: r.failure === 'mate' ? 'search' : null, nodes, deep, stuck: false, ruled };
}

/** proveCannotBeMated for both sides at once: one pass of the static tests, then one walk of the
    search (Domino.run2) for the sides they leave open, the stuck mater for the side to move, one
    more walk of the second tier for the sides it is allowed for, then, with a moveRule or a
    repetition, the searches under the rules for each side still open. Returns [White flagged,
    Black flagged], each the same proof as proveCannotBeMated gives. */
function proveBoth(pos, { maxPly = DOMINO_PLY, budget = DOMINO_BUDGET,
                                 deepPly = DOMINO_DEEP_PLY, deepBudget = DOMINO_DEEP_BUDGET, moveRule = 0,
                                 repetition = 0, history = null } = {}) {
  checkMoveRule(moveRule); checkRepetition(repetition);
  const both = FLAGGED_WHITE | FLAGGED_BLACK, st = cannotMate2(pos, both);
  const r = st !== both ? sharedSearch.run2(pos, both & ~st, maxPly, budget, { rootStatic: false }) : null;
  let stuck = 0, deepAsk = 0;
  if (r) for (let i = 0; i < 2; i++) {
    if (((st >> i) & 1) || r[i].proven || !deepAllowed(pos, r[i].failure)) continue;
    if (pos.side === (i ? BLACK : WHITE) && stuckEvery(pos, pos.side)) stuck |= 1 << i;
    else if (deepBudget > 0) deepAsk |= 1 << i;
  }
  const d = deepAsk ? sharedSearch.run2(pos, deepAsk, deepPly, deepBudget, { rootStatic: false }) : null;
  const proof = i => {
    if ((st >> i) & 1) return { proven: true, staticProof: true, failure: null, foundBy: null, nodes: 0, deep: false, stuck: false, ruled: false };
    const first = budget - r[i].budgetLeft, deep = ((deepAsk >> i) & 1) === 1;
    if ((stuck >> i) & 1) return { proven: true, staticProof: false, failure: null, foundBy: null, nodes: first, deep: false, stuck: true, ruled: false };
    let x = deep ? d[i] : r[i], nodes = deep ? first + deepBudget - d[i].budgetLeft : first, ruled = false;
    if (!x.proven && (moveRule > 0 || repetition > 0)) {
      const u = ruleSearch(pos, i ? BLACK : WHITE, moveRule, repetitionSet(repetition, history), r[i].failure, maxPly, budget, deepPly, deepBudget);
      if (u) { x = u.r; nodes += u.nodes; ruled = true; }
    }
    return { proven: x.proven, staticProof: false, failure: x.failure, foundBy: x.failure === 'mate' ? 'search' : null,
             nodes, deep, stuck: false, ruled };
  };
  return [proof(0), proof(1)];
}

/** One side's searches for isDeadPosition: the first search, then where it fails without a mate
    the stuck mater and the second tier, then, with rules, the searches again under them. */
function searchProves(pos, flagged, moveRule, repetition, history) {
  const r = sharedSearch.run(pos, flagged, DOMINO_PLY, DOMINO_BUDGET, { rootStatic: false });
  if (r.proven) return true;
  const deep = deepAllowed(pos, r.failure);
  if (deep && stuckEvery(pos, flagged)) return true;
  if (deep && sharedSearch.run(pos, flagged, DOMINO_DEEP_PLY, DOMINO_DEEP_BUDGET, { rootStatic: false }).proven) return true;
  if (!moveRule && !repetition) return false;
  const u = ruleSearch(pos, flagged, moveRule, repetitionSet(repetition, history), r.failure, DOMINO_PLY, DOMINO_BUDGET, DOMINO_DEEP_PLY, DOMINO_DEEP_BUDGET);
  return !!u && u.r.proven;
}

/** Is the position dead (FIDE 5.2.2)? For each side, the static tests, then the Domino search
    and its second tier; both sides must be proven unable to mate. A single position, with no game
    around it. The static tests run for both sides in one pass (cannotMate2); the searches run one
    side at a time, Black flagged first: the first that fails already answers no, and one search
    costs less than the shared walk of two (run2 pays off only when both answers are needed:
    proveBoth, Flags). With a moveRule or a repetition (and a history), under those rules. */
function isDeadPosition(pos, { moveRule = 0, repetition = 0, history = null } = {}) {
  checkMoveRule(moveRule); checkRepetition(repetition);
  const open = (FLAGGED_WHITE | FLAGGED_BLACK) & ~cannotMate2(pos, FLAGGED_WHITE | FLAGGED_BLACK);
  if ((open & FLAGGED_BLACK) && !searchProves(pos, BLACK, moveRule, repetition, history)) return false;
  return !(open & FLAGGED_WHITE) || searchProves(pos, WHITE, moveRule, repetition, history);
}

/* ─── The flags of a game ────────────────────────────────────────────────────────────────

   A game keeps, for each side, a flag "may still mate". A flag starts up, and comes down for
   good once the ladder proves that side can never mate:
     1. the material test   }  both asked after a capture or a pawn move (a promotion
     2. the lock detector   }  included: the halfmove clock is 0); the lock detector also
                               after a move made while an en passant square stood (the right
                               lapsed) or out of a pawn's check; neither while an en passant
                               square is set; both, whatever the last move was, the first time
                               a game's flags are brought up to date;
     3. the Domino search      after every move;
     4. its second tier        after a failure of the Domino search on its budget, or on its
                               horizon with no knight, rook or queen on the board and a king
                               shut in (see above);
     5. under the rules        (new Flags({ moveRule, repetition }), the history given to update)
                               the searches again, with the rules, for a side still open, where a
                               rule can end a line (see above).
   Only those moves change what the static tests look at (testsAfter in lock.js), so the flags
   remember of the ply before only whether an en passant square stood and the side to move was in
   a pawn's check. A platform that leaves plies out gets the clock rule (both tests whenever the
   halfmove clock is at most 1), which needs no memory of the ply before. Both sides are examined
   after every move, until their flags are down, in one pass: the parts of the static tests that
   do not depend on the side are computed once, and the two Domino searches share one walk
   (Domino.run2), with the answers each side would get alone; so do the two second tiers.

   A flag that is down stays down: every later position is reached from this one by legal moves,
   so no series of moves from it can mate where none from here could. Its side is never examined
   again. Both flags down is a dead position (FIDE 5.2.2): the game ends there. When a flag falls
   on the clock (FIDE 6.9), or a side resigns (FIDE 5.1.2), the verdict is read from the
   opponent's flag: down, a draw; up, a win for the opponent. Nothing is computed at that moment.

   A flag left up is no claim that a mate exists: the ladder found no proof within its limits.
   On chasolver's 201,060 Lichess rows that leaves 6 positions (the first version: 36), for a
   complete solver (and a rating refund) after the game.

   A platform that lets moves be taken back calls rewind(ply) with the ply the game is back at:
   the flags that came down after it go up again, and the next update is for the ply after it.
   What the flags remember of the ply before is then not used: that update asks the static tests
   by the clock rule, as after plies left out. (The same holds when updatedPly is
   written by hand.) */
class Flags {
  /** moveRule: 0 (none), 150 or 100; repetition: 0 (none), 5 or 3. The proofs hold for a game that
      ends at those rules. rungs: how much of the ladder the flags climb: 1 the material test, 2
      the material test and the lock detector, 3 (the default) the whole ladder, the searches too. */
  constructor({ moveRule = 0, repetition = 0, rungs = 3 } = {}) {
    checkMoveRule(moveRule); checkRepetition(repetition);
    if (rungs !== 1 && rungs !== 2 && rungs !== 3) fail('Flags: rungs must be 1, 2 or 3');
    this.moveRule = moveRule;
    this.repetition = repetition;
    this.rungs = rungs;
    /** The ply at which each side was proven unable to mate; -1 while its flag is up. */
    this.whiteDownAt = -1;
    this.blackDownAt = -1;
    /** The ply whose position the flags were last brought up to date for; -1 before the first. */
    this.updatedPly = -1;
    /** Of the position of game ply memoryPly (the last update's): did an en passant square stand,
        was the side to move in a pawn's check? Used by the update for the next ply only. */
    this.memoryPly = -1;
    this.updatedEp = false;
    this.updatedCheck = false;
  }
  /** Has `color` been proven unable to mate, for the rest of the game? */
  neverMates(color) { return (color === WHITE ? this.whiteDownAt : this.blackDownAt) >= 0; }
  /** Climbs the ladder (see above) for each side whose flag is still up, at `pos`, the position
      of game ply `ply`, once per ply: both sides in one pass (cannotMate2, then
      Domino.run2), with the answers each side would get alone. history: the game's positions
      before this one since its last capture or pawn move ({ keys, n }), for a repetition rule. */
  update(pos, ply, history = null) {
    if (this.updatedPly === ply) return;
    const first = this.updatedPly < 0;
    // The memory of the ply before: only if the last update was for it, and nothing since
    // (rewind, updatedPly written by hand) has made it another ply's.
    const next = ply === this.updatedPly + 1 && this.memoryPly === this.updatedPly;
    const epBefore = this.updatedEp, checkBefore = this.updatedCheck;
    this.updatedPly = this.memoryPly = ply;
    this.updatedEp = pos.ep !== NO_SQUARE;
    // Only a pawn's check matters (lock.js), and it comes only from a pawn move: halfmove 0.
    this.updatedCheck = pos.halfmove === 0 && pos.ep === NO_SQUARE && pawnCheck(pos);
    // The static tests whose answer can have changed since the ply before (testsAfter in lock.js;
    // the halfmove clock is 0 after a capture or a pawn move, a promotion included). The first
    // update asks both, whatever the last move was; after plies left out or a rewind, the position
    // alone decides, by the clock rule (halfmove <= 1: a step out of a pawn's check and the
    // lapse of an en passant right both come one ply after a pawn move).
    const tests = first ? TESTS_BOTH
      : pos.ep !== NO_SQUARE ? 0
      : !next ? (pos.halfmove <= 1 ? TESTS_BOTH : 0)
      : (pos.halfmove === 0 ? TESTS_BOTH : 0) | (epBefore || checkBefore ? TEST_LOCK : 0);
    // White's flag (may White still mate?) is the proof with Black flagged, and the other way round.
    let open = 0;
    if (!this.neverMates(WHITE)) open |= FLAGGED_BLACK;
    if (!this.neverMates(BLACK)) open |= FLAGGED_WHITE;
    if (!open) return;
    const asked = this.rungs === 1 ? tests & TEST_MATERIAL : tests;
    let proven = asked ? staticTests2(pos, open, asked) : 0;
    // The stalemated flagged side at every ply (whatever the last move was: a quiet move can complete it).
    if (this.rungs >= 2) proven = tempo2(pos, open, proven);
    if ((open & ~proven) && this.rungs === 3) {
      const r = sharedSearch.run2(pos, open & ~proven, DOMINO_PLY, DOMINO_BUDGET, { rootStatic: false });
      if (r[0].proven) proven |= FLAGGED_WHITE;
      if (r[1].proven) proven |= FLAGGED_BLACK;
      // After a failure without a mate: the stuck mater for the side to move, then the second tier.
      const fw = r[0].failure, fb = r[1].failure;
      const me = pos.side === WHITE ? FLAGGED_WHITE : FLAGGED_BLACK;
      if ((open & ~proven & me) && deepAllowed(pos, me === FLAGGED_WHITE ? fw : fb) && stuckEvery(pos, pos.side)) proven |= me;
      if ((fw === 'budget' || fb === 'budget' || fw === 'horizon' || fb === 'horizon') && (open & ~proven))
        proven |= secondTier(pos, open & ~proven, fw, fb);
      // Under the rules, the searches again with them, only where a rule can end a line.
      const rule = this.moveRule, near = rule && pos.halfmove + Math.max(DOMINO_DEEP_PLY, REGION_REACH) >= rule;
      const repeat = (open & ~proven) && this.repetition ? repetitionSet(this.repetition, history) : null;
      if (near || repeat)
        for (let i = 0; i < 2; i++) {
          const bit = i ? FLAGGED_BLACK : FLAGGED_WHITE;
          if (!(open & ~proven & bit)) continue;
          const u = ruleSearch(pos, i ? BLACK : WHITE, rule, repeat, i ? fb : fw, DOMINO_PLY, DOMINO_BUDGET, DOMINO_DEEP_PLY, DOMINO_DEEP_BUDGET);
          if (u && u.r.proven) proven |= bit;
        }
    }
    if (proven & FLAGGED_BLACK) this.whiteDownAt = ply;
    if (proven & FLAGGED_WHITE) this.blackDownAt = ply;
  }
  /** The game is back at ply `ply` (moves taken back): a flag that came down after it goes up
      again, and the next update is for ply + 1 (by the clock rule, see above). */
  rewind(ply) {
    if (this.whiteDownAt > ply) this.whiteDownAt = -1;
    if (this.blackDownAt > ply) this.blackDownAt = -1;
    if (this.updatedPly > ply) this.updatedPly = ply;
  }
}


/* ═══ Mateless · game.js — a reference game: results, repetitions, the move rules ═════════════

   What the ladder's answers mean for the result of a game, and the endings that need no claim:
   checkmate, stalemate, the 75-move rule, fivefold repetition and a dead position (both flags
   down). Claims (threefold repetition, the 50-move rule) and agreed draws are left to the
   platform, which has the repetition count and the halfmove clock to decide them.
     repetition    a game keeps an exact code of every position and counts repetitions by looking
                   back only over the moves since the last capture or pawn move, every other ply
                   (the side to move must match). */

/* The fourteen results the engine decides, as it numbers them; 0 means the game goes on.
     the board ends the game         1, 2 checkmate; 3 stalemate; 4 the 75-move rule; 5 fivefold
                                     repetition (FIDE 9.6); 6 a dead position (FIDE 5.2.2);
                                     13 the 50-move rule, only in a game under it (moveRule 100);
                                     14 threefold repetition, only in a game under it (repetition 3)
     a flag falls (FIDE 6.9)         7, 8 a win on time; 11 a draw: the opponent can never mate
     a side resigns (FIDE 5.1.2)     9, 10 a win; 12 a draw: the opponent can never mate
   RESULT_NAMES gives each one in words. Draws that need a claim (threefold repetition, FIDE 9.2;
   the 50-move rule, 9.3) or an agreement are the platform's to decide: a Game says when a claim
   may be made (claimable) and every position keeps its halfmove clock. */
const RESULT_NAMES = Object.freeze(['ongoing', 'white checkmates', 'black checkmates', 'stalemate', '75-move rule', 'fivefold repetition', 'dead position', 'white wins on time', 'black wins on time', 'white wins by resignation', 'black wins by resignation', 'draw on time', 'draw on resignation', '50-move rule', 'threefold repetition']);
const Result = Object.freeze({
  NONE: 0,
  WHITE_MATES: 1, BLACK_MATES: 2, STALEMATE: 3,
  SEVENTY_FIVE_MOVES: 4, FIVEFOLD: 5, DEAD_POSITION: 6,
  WHITE_ON_TIME: 7, BLACK_ON_TIME: 8, WHITE_BY_RESIGNATION: 9, BLACK_BY_RESIGNATION: 10,
  DRAW_ON_TIME: 11, DRAW_ON_RESIGNATION: 12, FIFTY_MOVES: 13, THREEFOLD: 14,
});
/** The draws a player may claim now (Game.claimable), as bits. */
const Claim = Object.freeze({ FIFTY_MOVES: 1, THREEFOLD: 2 });

/** How the game stands: checkmate, stalemate, the move rule, repetition, dead position, in
    that order: the endings that need no claim (a mate on the move that reaches the move rule
    stands, FIDE 9.6.2; the rules cost nothing, a dead position a proof). Returns a Result code, 0
    while the game goes on. Threefold repetition and the 50-move rule are claims, left to the
    platform.
      repetitions         how many times the current position has occurred;
      memory              a Game: its flags decide the dead position (see Flags.update);
      deadPositionSearch  false: only the static tests (material, lock) can find a dead
                          position, with no Domino search (a single position only);
      moveRule            0 (the default): the game ends at the 75-move rule, and the proofs of a
                          dead position take no move rule into account; 150 or 100: the game ends
                          at that rule (the 75- or the 50-move rule), and the proofs are made under
                          it (ladder.js). With a memory, the Game's own rule.
      repetition          0 (the default): the game ends at fivefold repetition, and the proofs of a
                          dead position take no repetition into account; 5 or 3: the game ends at
                          that repetition, and a Game's flags are proven under it. With a memory,
                          the Game's own. */
function gameStatus(pos, { repetitions = 1, deadPositionSearch = true, memory = null, moveRule = 0, repetition = 0 } = {}) {
  if (memory) { moveRule = memory.moveRule; repetition = memory.repetition; }
  if (!hasLegalMove(pos)) {
    if (SHARED_CONTEXT.checks === 0) return Result.STALEMATE;
    return pos.side === WHITE ? Result.BLACK_MATES : Result.WHITE_MATES;
  }
  // The move rule, then repetition, before the dead position: a game at the rule ended there (the
  // rule ends every line at once), and the rule's own result says why. Without a rule, FIDE's.
  if (memory) memory.updateFlags();
  const rule = moveRule || 150, rep = repetition || 5;
  if (pos.halfmove >= rule) return rule === 100 ? Result.FIFTY_MOVES : Result.SEVENTY_FIVE_MOVES;
  if (repetitions >= rep) return rep === 3 ? Result.THREEFOLD : Result.FIVEFOLD;
  let dead;
  if (memory) dead = memory.neverMates(WHITE) && memory.neverMates(BLACK);
  else if (deadPositionSearch) dead = isDeadPosition(pos, { moveRule, repetition });
  else dead = cannotMate(pos, WHITE) && cannotMate(pos, BLACK);
  return dead ? Result.DEAD_POSITION : Result.NONE;
}

/** The verdict when the flag of `side` falls (FIDE 6.9), or `side` resigns (FIDE 5.1.2), in a
    single position with no game around it: a draw if the ladder proves that the
    opponent can never mate, otherwise a win for the opponent. In a game, Game.flagVerdict reads
    the flags instead. */
function flagVerdict(pos, side, { resigned = false, maxPly = DOMINO_PLY, budget = DOMINO_BUDGET,
                                         deepPly = DOMINO_DEEP_PLY, deepBudget = DOMINO_DEEP_BUDGET, moveRule = 0,
                                         repetition = 0, history = null } = {}) {
  return verdictCode(side, proveCannotBeMated(pos, side, { maxPly, budget, deepPly, deepBudget, moveRule, repetition, history }).proven, resigned);
}

function verdictCode(side, draw, resigned) {
  if (draw) return resigned ? Result.DRAW_ON_RESIGNATION : Result.DRAW_ON_TIME;
  if (side === WHITE) return resigned ? Result.BLACK_BY_RESIGNATION : Result.BLACK_ON_TIME;
  return resigned ? Result.WHITE_BY_RESIGNATION : Result.WHITE_ON_TIME;
}

/** A game: the current position, the exact code of every position since the start, from which
    it counts how many times the current position has occurred, and
    the two flags (Flags, ladder.js). A position before the last capture or pawn move can never
    come back, so only the positions since then are compared, every other one, with the same side
    to move.
    moveRule: 0 (the default), the game ends at the 75-move rule and its flags take no move rule
    into account; 150 or 100, it ends at that rule and its flags are proven under it.
    repetition: 0 (the default), the game ends at fivefold repetition and its flags take no
    repetition into account; 5 or 3, it ends at that repetition and its flags are proven under it,
    with the game's own history.
    claimMoves: from which halfmove clock a player may claim a draw (claimable): 100 (the default,
    FIDE 9.3) or 0 (no claim). claimRepetition: from which occurrence: 3 (the default, FIDE 9.2) or
    0. A claim is the player's to make, so no proof assumes it.
    rungs: how much of the ladder the flags climb: 1 the material test, 2 and the lock detector,
    3 (the default) the whole ladder. dominoAtEnd: with rungs 3, the searches run only when a
    flag falls or a side resigns (flagVerdict), not after every move; a dead position is then
    found by the static tests alone. */
class Game {
  constructor(position, { moveRule = 0, repetition = 0, claimMoves = 100, claimRepetition = 3, rungs = 3,
                          dominoAtEnd = false } = {}) {
    if (claimMoves !== 0 && claimMoves !== 100) fail('Game: claimMoves must be 0 or 100');
    if (claimRepetition !== 0 && claimRepetition !== 3) fail('Game: claimRepetition must be 0 or 3');
    if (rungs !== 1 && rungs !== 2 && rungs !== 3) fail('Game: rungs must be 1, 2 or 3');
    this.claimMoves = claimMoves;
    this.claimRepetition = claimRepetition;
    this.rungs = rungs;
    this.dominoAtEnd = rungs === 3 && !!dominoAtEnd;
    this.position = position.clone();
    this.history = new Int32Array(KEY_WORDS * 64);
    this.length = 0;
    this.record();
    /** How many times the current position has occurred. */
    this.repetitions = 1;
    /** Plies played since the first position. */
    this.ply = 0;
    /** The two flags "may still mate" (ladder.js), under the game's move rule, climbing its rungs
        (the searches only at the end with dominoAtEnd). */
    this.flags = new Flags({ moveRule, repetition, rungs: this.dominoAtEnd ? 2 : rungs });
    this.moveRule = moveRule;
    this.repetition = repetition;
  }
  /** The ply at which each side was proven unable to mate; -1 while its flag is up (this.flags). */
  get whiteDownAt() { return this.flags.whiteDownAt; }
  set whiteDownAt(ply) { this.flags.whiteDownAt = ply; }
  get blackDownAt() { return this.flags.blackDownAt; }
  set blackDownAt(ply) { this.flags.blackDownAt = ply; }
  /** The ply whose position the flags were last brought up to date for; -1 before the first. */
  get flagsPly() { return this.flags.updatedPly; }
  set flagsPly(ply) { this.flags.updatedPly = ply; }
  /** Has `color` been proven unable to mate, for the rest of the game? */
  neverMates(color) { return this.flags.neverMates(color); }
  /** Climbs the ladder for each side whose flag is still up, once per position (Flags.update). */
  updateFlags() { this.flags.update(this.position, this.ply, this.repetition ? this.repetitionHistory() : null); }
  /** The positions before the current one that it can still repeat (those since the last capture
      or pawn move), as { keys, n }: n codes of KEY_WORDS words each, for a repetition rule. */
  repetitionHistory() {
    const n = Math.min(this.position.halfmove, this.length - 1), end = (this.length - 1) * KEY_WORDS;
    return { keys: this.history.subarray(end - n * KEY_WORDS, end), n };
  }
  record() {
    if ((this.length + 1) * KEY_WORDS > this.history.length) {
      const grown = new Int32Array(this.history.length * 2);
      grown.set(this.history);
      this.history = grown;
    }
    writeKey(this.position, this.history, this.length * KEY_WORDS);
    this.length++;
  }
  countRepetitions() {
    const h = this.history, last = (this.length - 1) * KEY_WORDS;
    const reach = Math.min(this.position.halfmove, this.length - 1);
    let count = 1;
    for (let back = 2; back <= reach; back += 2)
      if (keysEqual(h, last - back * KEY_WORDS, h, last)) count++;
    return count;
  }
  legalMoves() { return legalMoves(this.position); }
  /** Plays a legal move and returns the game status after it. */
  play(from, to, promotion = QUEEN) {
    checkPromotion(promotion);
    const move = findLegalMove(this.position, from, to);
    if (move < 0) fail('illegal move ' + squareName(from) + squareName(to));
    doMove(this.position, move, promotion);
    this.position.undoTop = 0;
    this.ply++;
    this.record();
    this.repetitions = this.countRepetitions();
    return this.status();
  }
  /** The game status of the current position; brings the flags up to date. */
  status() { return gameStatus(this.position, { repetitions: this.repetitions, memory: this }); }
  /** The draws a player may claim in the current position (Claim bits): the 50-move rule from the
      game's claimMoves, threefold repetition from its claimRepetition. Whether the game is still
      on is status()'s to say. */
  claimable() {
    return (this.claimMoves && this.position.halfmove >= this.claimMoves ? Claim.FIFTY_MOVES : 0) |
           (this.claimRepetition && this.repetitions >= this.claimRepetition ? Claim.THREEFOLD : 0);
  }
  /** The verdict if `side`'s flag falls now, or `side` resigns: read from the opponent's flag
      (with dominoAtEnd, the searches run now, under the game's rules, if the flag is still up). */
  flagVerdict(side, { resigned = false } = {}) {
    this.updateFlags();
    let draw = this.neverMates(side ^ WHITE);
    if (!draw && this.dominoAtEnd)
      draw = proveCannotBeMated(this.position, side, { moveRule: this.moveRule, repetition: this.repetition,
                                                      history: this.repetition ? this.repetitionHistory() : null }).proven;
    return verdictCode(side, draw, resigned);
  }
}


// ═══ The public API (src/index.js) ═══════════════════════════════════════════════════════════

return Object.freeze({
  // constants
  WHITE, BLACK, PAWN, KING, QUEEN, KNIGHT, ROOK, BISHOP, NO_SQUARE, PROMOTION_ORDER,
  PIECE_LETTERS, RESULT_NAMES, Result, Claim, STANDARD_SKELETON,
  // squares and pieces
  fileOf, rankOf, squareName, parseSquare, colorOf, typeOf, opponent,
  // positions and moves
  EngineError, CastlingFiles, Position, fromFen, toFen, castlingField, chess960Arrangement,
  isAttacked, inCheck, makeMove, legalMoves, hasLegalMove, perft, positionKey,
  // the arbiter
  materialCannotMate, lockCannotMate, cannotMate, FLAGGED_WHITE, FLAGGED_BLACK, cannotMate2,
  DOMINO_PLY, DOMINO_BUDGET, DOMINO_DEEP_PLY, DOMINO_DEEP_BUDGET, Domino, proveCannotBeMated, proveBoth, isDeadPosition, Flags, gameStatus, flagVerdict, Game,
  // internals exposed for tests
  _internal: Object.freeze({ generateLegalMoves, doMove, undoMove, writeKey, hashKey, PositionSet, enemyAttacks, hasLegalMove, materialTest,
                             lockTest, lockTest2, lockSets, materStuck, coreLockTest, SHARED_CONTEXT,
                             FLAG_CASTLE, FLAG_EP, FLAG_DOUBLE, FLAG_PROMO, MOVE_STRIDE, KEY_WORDS,
                             ClockSearch, REGION_REACH, readFen, stuckEvery, tempoStalemate }),
});
});
