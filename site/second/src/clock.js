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

import { BISHOP, BISHOP_HI, BISHOP_LO, bishopIndex, doMove, FLAG_CASTLE, FLAG_EP, FLAG_PROMO, firstSquare, generateLegalMoves, hashKey,
         hasLegalMove, inCheck, KEY_WORDS, KING, KING_STEPS, KNIGHT, KNIGHT_STEPS, lowestBit, MOVE_STRIDE, NO_SQUARE, PAWN, popcount,
         Position, PROMOTION_ORDER, QUEEN, ROOK, ROOK_HI, ROOK_LO, rookIndex, SQ_HI, SQ_LO, undoMove, WHITE, BLACK, writeKey } from './board.js';
import { PositionSet } from './domino.js';

/** The search under a move rule runs where the rule can end a line within this many plies (or the
    caller's ply ceiling, if higher): 20 moves of each side. Further from the rule, a mate in
    time is all but certain, and the search would only find one. */
export const REGION_REACH = 40;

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

export class ClockSearch {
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
