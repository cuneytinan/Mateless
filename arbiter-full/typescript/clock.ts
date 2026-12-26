/* Mateless's clock bound, in its simplest form.

   Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
   Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
   how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
   first, and the search (arbiter.ts) need not look at that position's moves.

   The answer is a lower bound: it never says "too late" of something that can come in time. Every
   man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

     a mate       on some square the king can walk to, one man checks it and the men of the other side
                  together cover every flight the pawns leave open, or a man of its own stands
                  there. Each of them walks to the square it covers its share from.
     a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
     a pawn move  at once, or once the man in front of the pawn has stepped aside.

   The two sides move in turns and either may wait, so the plies follow from the moves each side
   needs.

   Squares: a1 = 0, b1 = 1, ..., h8 = 63. */

const FAR = 99;        // the moves to a square a man never reaches
const EXACT_MEN = 4;   // with more men than this, the cover of a net is counted roughly

type Step = readonly [number, number];
const KNIGHT_STEPS: Step[] = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
const ROOK_STEPS: Step[] = [[1, 0], [0, 1], [-1, 0], [0, -1]];
const BISHOP_STEPS: Step[] = [[1, 1], [-1, 1], [-1, -1], [1, -1]];
const KING_STEPS: Step[] = [...ROOK_STEPS, ...BISHOP_STEPS];
const STEPS: Record<string, Step[]> = { n: KNIGHT_STEPS, k: KING_STEPS, q: KING_STEPS, r: ROOK_STEPS, b: BISHOP_STEPS };
const SQUARES = [...Array(64).keys()];

/* A man on a square. */
interface Man { readonly man: string; readonly square: number }
/* A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of
   the net). */
interface Help { readonly moves: number; readonly covers: number }

const isWhite = (man: string): boolean => man >= 'A' && man <= 'Z';
const isOwn = (man: string, white: boolean): boolean => white ? isWhite(man) : man >= 'a' && man <= 'z';
const kind = (man: string): string => man.toLowerCase();
const onBoard = (file: number, rank: number): boolean => file >= 0 && file < 8 && rank >= 0 && rank < 8;

/* The squares a king's step from one. */
const NEIGHBOURS: number[][] = SQUARES.map(sq => KING_STEPS.map(([df, dr]) => [sq % 8 + df, (sq >> 3) + dr])
  .filter(([f, r]) => onBoard(f, r)).map(([f, r]) => 8 * r + f));

/* The plies until one side has made `moves` moves, the last of them ending the line, and the other
   side `others` before it; first: the side that ends the line is to move. */
const line = (moves: number, others: number, first: boolean): number =>
  first ? 2 * Math.max(moves, others + 1) - 1 : 2 * Math.max(moves, others);

/* What `make` gives for a key, worked out once. */
function once<T>(known: Map<string, T>, key: string, make: () => T): T {
  let value = known.get(key);
  if (value === undefined) known.set(key, value = make());
  return value;
}

/* The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
   these men (64 letters, a1 first, '.' for an empty square). */
export class Clock {
  readonly white: boolean;
  readonly pawns: string;                                    // the board with nothing but its pawns
  readonly #guarded: { white: Set<number>; black: Set<number> };   // the squares each side's pawns attack
  readonly #counts: string;                                  // the men whose capture may leave a mate possible
  readonly #attacks = new Map<string, Set<number>>();        // what is worked out once, when asked
  readonly #distances = new Map<string, number[]>();
  readonly #helps = new Map<string, Help[]>();

  constructor(board: string, white: boolean) {
    this.white = white;
    this.pawns = board.replace(/[^Pp]/g, '.');
    const attacks = (pawn: string, up: number): Set<number> => new Set(SQUARES.filter(sq => this.pawns[sq] === pawn)
      .flatMap(sq => NEIGHBOURS[sq].filter(to => to % 8 !== sq % 8 && (to >> 3) === (sq >> 3) + up)));
    this.#guarded = { white: attacks('P', 1), black: attacks('p', -1) };
    /* A capture counts unless it leaves the other side a bare king, or one knight or bishop against a
       bare king. */
    this.#counts = [...'PNBRQpnbrq'].filter(taken => {
      const left = [...board.replace(taken, '')].filter(man => man !== '.' && kind(man) !== 'k');
      const others = left.filter(man => !isOwn(man, white));
      return others.length > 1 || (others.length === 1 && !('nb'.includes(kind(others[0])) && left.length === 1));
    }).join('');
  }

  #guards(white: boolean): Set<number> { return white ? this.#guarded.white : this.#guarded.black; }

  /* The squares a man attacks: up to the first pawn, which it attacks too. */
  #attacksOf(man: string, square: number): Set<number> {
    return once(this.#attacks, man + square, () => {
      const set = new Set<number>(), k = kind(man);
      for (const [df, dr] of STEPS[k])
        for (let f = square % 8 + df, r = (square >> 3) + dr; onBoard(f, r); f += df, r += dr) {
          set.add(8 * r + f);
          if (k === 'n' || k === 'k' || this.pawns[8 * r + f] !== '.') break;
        }
      return set;
    });
  }

  /* The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
     attacks. */
  #distancesOf(man: string, square: number): number[] {
    return once(this.#distances, man + square, () => {
      const d: number[] = Array(64).fill(FAR), queue = [square], closed = kind(man) === 'k' ? this.#guards(!isWhite(man)) : null;
      d[square] = 0;
      for (const at of queue)
        for (const to of this.#attacksOf(man, at))
          if (d[to] === FAR && this.pawns[to] === '.' && !closed?.has(to)) { d[to] = d[at] + 1; queue.push(to); }
      return d;
    });
  }

  /* Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
     board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
     passant capture stands near the move rule: the pawn has just moved.) */
  inTime(board: string, whiteToMove: boolean, plies: number): boolean {
    const men = SQUARES.filter(sq => board[sq] !== '.' && kind(board[sq]) !== 'p').map(square => ({ man: board[square], square }));
    return this.#exitInTime(board, men, whiteToMove, plies) || this.#mateInTime(men, whiteToMove, plies);
  }

  /* ---- A capture or a pawn move ---- */

  #exitInTime(board: string, men: Man[], whiteToMove: boolean, plies: number): boolean {
    for (const sq of SQUARES) {
      const man = board[sq];
      if (man === '.' || kind(man) === 'k') continue;
      const white = isWhite(man), first = whiteToMove !== white;   // first: the side that takes it is to move
      const counts = this.#counts.includes(man), pawn = kind(man) === 'p', takers = men.filter(m => isOwn(m.man, !white));
      if (pawn) {
        const ahead = sq + (white ? 8 : -8);
        if (this.pawns[ahead] === '.' && (first || board[ahead] !== '.' ? 2 : 1) <= plies) return true;   // it advances
        for (const to of NEIGHBOURS[sq])   // it takes a pawn
          if ((to === ahead - 1 || to === ahead + 1) && isOwn(this.pawns[to], !white) && this.#counts.includes(this.pawns[to]) &&
              (first ? 2 : 1) <= plies) return true;
        // a man takes it
        if (counts && takers.some(taker => this.#distancesOf(taker.man, taker.square).some((moves, to) =>
          moves !== FAR && line(moves + 1, 0, first) <= plies && this.#attacksOf(taker.man, to).has(sq)))) return true;
      } else if (counts) {
        const own = this.#distancesOf(man, sq);   // a man takes it, on the way or on its square
        if (takers.some(taker => this.#distancesOf(taker.man, taker.square).some((moves, to) =>
          to !== taker.square && moves !== FAR && own[to] !== FAR && line(moves, own[to], first) <= plies))) return true;
        for (const to of this.#guards(!white))   // a pawn takes it
          if (own[to] !== FAR && line(1, own[to], first) <= plies) return true;
      }
    }
    return false;
  }

  /* ---- A mate ---- */

  /* The squares of the net round a king on k: k itself, then the flights the pawns leave open. */
  #net(k: number): number[] {
    return [k, ...NEIGHBOURS[k].filter(to => !isOwn(this.pawns[to], this.white) && !this.#guards(!this.white).has(to))];
  }

  /* The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
     nothing more than one before it is left out. A king covers nothing from beside the other king, so
     it never gives the check. */
  #helpsOf({ man, square }: Man, k: number): Help[] {
    return once(this.#helps, man + square + ' ' + k, () => {
      const net = this.#net(k), d = this.#distancesOf(man, square), ways: Help[] = [];
      for (const to of SQUARES.filter(sq => d[sq] !== FAR).sort((a, b) => d[a] - d[b])) {
        if (to === k || (kind(man) === 'k' && NEIGHBOURS[k].includes(to))) continue;
        const attacks = this.#attacksOf(man, to);
        const covers = net.reduce((bits, sq, i) => attacks.has(sq) ? bits | 1 << i : bits, 0);
        if (covers && ways.every(way => covers & ~way.covers)) ways.push({ moves: d[to], covers });
      }
      return ways;
    });
  }

  /* Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
     more than EXACT_MEN men: can each square alone be covered by one of them? */
  #covered(men: Man[], k: number, need: number, moves: number): boolean {
    if (!need) return true;
    if (men.length > EXACT_MEN)
      return !(need & ~men.flatMap(man => this.#helpsOf(man, k)).reduce((bits, way) => way.moves <= moves ? bits | way.covers : bits, 0));
    if (men.length === 0) return false;
    const [man, ...others] = men;
    return this.#covered(others, k, need, moves) ||   // without the first man
      this.#helpsOf(man, k).some(way => way.moves <= moves && (way.covers & need) !== 0 &&
        this.#covered(others, k, need & ~way.covers, moves - way.moves));
  }

  /* Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
     stand on a flight, with kingMoves moves left between them and the king; the other side has
     `moves`. */
  #closes(men: Man[], own: Man[], k: number, need: number, kingMoves: number, moves: number): boolean {
    if (own.length === 0) return this.#covered(men, k, need, moves);
    const [man, ...others] = own, d = this.#distancesOf(man.man, man.square);
    return this.#closes(men, others, k, need, kingMoves, moves) ||
      this.#net(k).some((flight, i) => i > 0 && (need >> i & 1) !== 0 && d[flight] <= kingMoves &&
        this.#closes(men, others, k, need & ~(1 << i), kingMoves - d[flight], moves));
  }

  #mateInTime(men: Man[], whiteToMove: boolean, plies: number): boolean {
    const first = whiteToMove !== this.white;                       // the side that mates is to move
    const moves = first ? (plies + 1) >> 1 : plies >> 1;            // the moves it has
    const kingMoves = first ? moves - 1 : moves;                    // and the other side
    if (moves < 1) return false;
    const others = men.filter(m => !isOwn(m.man, this.white)), own = men.filter(m => isOwn(m.man, this.white) && kind(m.man) !== 'k');
    const king = men.find(m => m.man === (this.white ? 'K' : 'k'))!;
    return this.#distancesOf(king.man, king.square).some((walk, k) => walk <= kingMoves && !this.#guards(!this.white).has(k) &&
      this.#closes(others, own, k, (1 << this.#net(k).length) - 1, kingMoves - walk, moves));
  }
}
