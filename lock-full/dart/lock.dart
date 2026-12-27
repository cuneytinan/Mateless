// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
// A set is an int of 64 bits: this runs natively and as WebAssembly, not where Dart is compiled to JavaScript.
// ignore_for_file: constant_identifier_names
import 'dart:typed_data';

final _lsbOf = Uint8List.fromList([
  0, 1, 2, 53, 3, 7, 54, 27, 4, 38, 41, 8, 34, 55, 48, 28, 62, 5, 39, 46, 44, 42, 22, 9, 24, 35, 59, 56, 49, 18, 29, 11,
  63, 52, 6, 26, 37, 40, 33, 47, 61, 45, 43, 21, 23, 58, 17, 10, 51, 25, 36, 32, 60, 20, 57, 16, 50, 31, 19, 15, 30, 14, 13, 12
]);

/// The lowest square of a set that is not empty.
@pragma('vm:prefer-inline')
int _lsb(int w) => _lsbOf[((w & -w) * 0x022FDD63CC95386D) >>> 58];

/// How many squares a set has.
int _count(int w) {
  w -= (w >>> 1) & 0x5555555555555555;
  w = (w & 0x3333333333333333) + ((w >>> 2) & 0x3333333333333333);
  return (((w + (w >>> 4)) & 0x0F0F0F0F0F0F0F0F) * 0x0101010101010101) >>> 56;
}

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
class Pieces {
  int whitePawns = 0;
  int blackPawns = 0;
  int whiteKing = 0;
  int blackKing = 0;
  int whiteBishops = 0;
  int blackBishops = 0;
  int whiteKnights = 0;
  int blackKnights = 0;
  int whiteRooks = 0;
  int blackRooks = 0;
  int whiteQueens = 0;
  int blackQueens = 0;
  bool whiteToMove = false;
  bool enPassant = false;   // the side to move can capture en passant
  bool whiteCastles = false;   // White has a castling right (its king and that rook in place)
  bool blackCastles = false;
}

// ==== 2. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const int _BLACK = 0;
const int _WHITE = 8;
const int _PAWN = 1;
const int _KING = 2;
const int _QUEEN = 3;
const int _KNIGHT = 4;
const int _ROOK = 5;
const int _BISHOP = 6;
const int _NO_SQUARE = -1;

// ==== 3. Bitboards ====

const int _ALL = 0xFFFFFFFFFFFFFFFF;
const int _FILE_A = 0x0101010101010101;
const int _FILE_H = 0x8080808080808080;
const int _FILE_AB = 0x0303030303030303;
const int _FILE_GH = 0xC0C0C0C0C0C0C0C0;
const int _RANK_1 = 0xFF;
const int _RANK_3 = 0x0000000000FF0000;
const int _RANK_6 = 0x0000FF0000000000;
const int _RANK_8 = 0xFF00000000000000;
const int _DARK_SQUARES = 0xAA55AA55AA55AA55;   // a1 is dark
@pragma('vm:prefer-inline')
int _bit(int sq) {
  return 1 << sq;
}

@pragma('vm:prefer-inline')
bool _several(int w) {
  return (w & (w - 1)) != 0;
}

// The two squares beside every square of the set.
@pragma('vm:prefer-inline')
int _sideways(int w) {
  return ((w << 1) & ~_FILE_A) | ((w >>> 1) & ~_FILE_H);
}

@pragma('vm:prefer-inline')
int _sideways2(int w) {
  return ((w << 2) & ~_FILE_AB) | ((w >>> 2) & ~_FILE_GH);
}

@pragma('vm:prefer-inline')
int _north(int w) {
  return w << 8;
}

@pragma('vm:prefer-inline')
int _south(int w) {
  return w >>> 8;
}

// Every square of the set and its eight neighbours.
@pragma('vm:prefer-inline')
int _zone(int w) {
  final int v = w | (w << 8) | (w >>> 8);
  return v | _sideways(v);
}

// The four diagonal neighbours of every square of the set.
@pragma('vm:prefer-inline')
int _diagonal(int w) {
  return _sideways((w << 8) | (w >>> 8));
}

// What pawns attack: White's north, Black's south.
@pragma('vm:prefer-inline')
int _pawnHits(int p, bool white) {
  return white ? _sideways(p << 8) : _sideways(p >>> 8);
}

// One step the way a side's pawns go.
@pragma('vm:prefer-inline')
int _ahead(int p, bool white) {
  return white ? p << 8 : p >>> 8;
}

// The squares a knight and a king step to.
final _knightFrom = Uint64List.fromList([
  0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
  0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
  0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
  0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
  0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
  0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
  0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
  0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
  0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
  0x5088008850000000, 0xA0100010A0000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
  0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, 0x8800885000000000, 0x100010A000000000,
  0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
  0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000
]);
final _kingFrom = Uint64List.fromList([
  0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
  0x0000000000007050, 0x000000000000E0A0, 0x000000000000C040, 0x0000000000030203, 0x0000000000070507,
  0x00000000000E0A0E, 0x00000000001C141C, 0x0000000000382838, 0x0000000000705070, 0x0000000000E0A0E0,
  0x0000000000C040C0, 0x0000000003020300, 0x0000000007050700, 0x000000000E0A0E00, 0x000000001C141C00,
  0x0000000038283800, 0x0000000070507000, 0x00000000E0A0E000, 0x00000000C040C000, 0x0000000302030000,
  0x0000000705070000, 0x0000000E0A0E0000, 0x0000001C141C0000, 0x0000003828380000, 0x0000007050700000,
  0x000000E0A0E00000, 0x000000C040C00000, 0x0000030203000000, 0x0000070507000000, 0x00000E0A0E000000,
  0x00001C141C000000, 0x0000382838000000, 0x0000705070000000, 0x0000E0A0E0000000, 0x0000C040C0000000,
  0x0003020300000000, 0x0007050700000000, 0x000E0A0E00000000, 0x001C141C00000000, 0x0038283800000000,
  0x0070507000000000, 0x00E0A0E000000000, 0x00C040C000000000, 0x0302030000000000, 0x0705070000000000,
  0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, 0xE0A0E00000000000,
  0xC040C00000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
  0x2838000000000000, 0x5070000000000000, 0xA0E0000000000000, 0x40C0000000000000
]);

// Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
int _bishopsSee(int from, int occ) {
  final int open = ~occ;
  int seen = 0;
  int ne = from;
  int nw = from;
  int se = from;
  int sw = from;
  while ((ne | nw | se | sw) != 0) {
    ne = (ne << 9) & ~_FILE_A;
    nw = (nw << 7) & ~_FILE_H;
    se = (se >>> 7) & ~_FILE_A;
    sw = (sw >>> 9) & ~_FILE_H;
    seen |= ne | nw | se | sw;
    ne &= open;
    nw &= open;
    se &= open;
    sw &= open;
  }
  return seen;
}

int _rooksSee(int from, int occ) {
  final int open = ~occ;
  int seen = 0;
  int n = from;
  int s = from;
  int e = from;
  int w = from;
  while ((n | s | e | w) != 0) {
    n = n << 8;
    s = s >>> 8;
    e = (e << 1) & ~_FILE_A;
    w = (w >>> 1) & ~_FILE_H;
    seen |= n | s | e | w;
    n &= open;
    s &= open;
    e &= open;
    w &= open;
  }
  return seen;
}

int _bishopFrom(int sq, int occ) {
  return _bishopsSee(_bit(sq), occ);
}

int _rookFrom(int sq, int occ) {
  return _rooksSee(_bit(sq), occ);
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
int _slidersOn(int sq, int occ, int bishops, int rooks) {
  int seen = 0;
  if (bishops != 0) {
    seen = _bishopFrom(sq, occ) & bishops;
  }
  if (rooks != 0) {
    seen |= _rookFrom(sq, occ) & rooks;
  }
  return seen;
}

int _snipersOn(int sq, int bishops, int rooks) {
  return _slidersOn(sq, 0, bishops, rooks);
}

// The squares strictly between a and b on one line, and the whole line through them.
int _squaresBetween(int a, int b) {
  final int slant = _bishopFrom(a, _bit(b));
  if ((slant & _bit(b)) != 0) {
    return slant & _bishopFrom(b, _bit(a));
  }
  return _rookFrom(a, _bit(b)) & _rookFrom(b, _bit(a));
}

int _lineThrough(int a, int b) {
  final int slant = _bishopFrom(a, 0);
  return ((slant & _bit(b)) != 0 ? slant & _bishopFrom(b, 0) : _rookFrom(a, 0) & _rookFrom(b, 0)) | _bit(a) | _bit(b);
}

// ==== 4. Attacks ====

// Every square colour `by` attacks, or defends, with the board occupied as occ.
int _attacksOf(Uint64List bb, int by, int occ) {
  int a = _pawnHits(bb[by | _PAWN], by == _WHITE) | _kingFrom[_lsb(bb[by | _KING])];
  final int n = bb[by | _KNIGHT];
  if (n != 0) {
    final int one = _sideways(n);
    final int two = _sideways2(n);
    a |= (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8);
  }
  final int r = bb[by | _ROOK] | bb[by | _QUEEN];
  final int b = bb[by | _BISHOP] | bb[by | _QUEEN];
  if (r != 0) {
    a |= _rooksSee(r, occ);
  }
  if (b != 0) {
    a |= _bishopsSee(b, occ);
  }
  return a;
}

// ==== 5. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const int _ASK_WHITE = 1;
const int _ASK_BLACK = 2;
const int _ASK_BOTH = 3;
@pragma('vm:prefer-inline')
int _askBit(int colour) {
  return colour == _WHITE ? _ASK_WHITE : _ASK_BLACK;
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
class _Census {
  int wp = 0;
  int bp = 0;
  int wk = 0;
  int bk = 0;
  int wb = 0;
  int bb = 0;
  int wTwin = 0;
  int bTwin = 0;
  int side = 0;
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
class _Reach {
  int wCone = 0;
  int bCone = 0;
  int wKing = 0;
  int bKing = 0;
  int wBish = 0;
  int bBish = 0;
  int boxed = 0;
}

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
@pragma('vm:prefer-inline')
int _fillNorth(int g, int p) {
  final int a = g | (p & (g << 8));
  final int q = p & (p << 8);
  final int b = a | (q & (a << 16));
  final int r = q & (q << 16);
  return b | (r & (b << 32));
}

@pragma('vm:prefer-inline')
int _fillSouth(int g, int p) {
  final int a = g | (p & (g >>> 8));
  final int q = p & (p >>> 8);
  final int b = a | (q & (a >>> 16));
  final int r = q & (q >>> 16);
  return b | (r & (b >>> 32));
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
@pragma('vm:prefer-inline')
int _takesSouth(int t, int wall) {
  return t | _south(_fillSouth(t & ~wall, ~wall));
}

@pragma('vm:prefer-inline')
int _takesNorth(int t, int wall) {
  return t | _north(_fillNorth(t & ~wall, ~wall));
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
@pragma('vm:prefer-inline')
int _twinSquares(int b) {
  final int dark = b & _DARK_SQUARES;
  final int light = b & ~_DARK_SQUARES;
  return (_several(dark) ? ~_DARK_SQUARES : 0) | (_several(light) ? _DARK_SQUARES : 0);
}

@pragma('vm:prefer-inline')
void _takeCensus(Uint64List b, int side, _Census c) {
  c.side = side;
  c.wp = b[_WHITE | _PAWN];
  c.bp = b[_BLACK | _PAWN];
  c.wk = b[_WHITE | _KING];
  c.bk = b[_BLACK | _KING];
  c.wb = b[_WHITE | _BISHOP];
  c.bb = b[_BLACK | _BISHOP];
  c.wTwin = _twinSquares(c.wb);
  c.bTwin = _twinSquares(c.bb);
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
@pragma('vm:prefer-inline')
bool _netCatches(int hits, int king, int bishops, int cone, int mater, int boxed, int twins) {
  final int free = ~(cone | boxed | _zone(mater) | hits);
  final int spare = free & ~bishops;
  final int two = (_north(free) | _south(free)) & _sideways(free) & ~twins;
  return (hits & king & ~(_sideways(spare) | _north(spare) | _south(spare) | two)) != 0;
}

// Of the sides in ask, those whose king the net can catch.
@pragma('vm:prefer-inline')
int _netLeaksTo(_Census c, _Reach s, int ask) {
  int leaks = 0;
  if ((ask & _ASK_WHITE) != 0) {
    final int hits = _diagonal(s.bBish) | _sideways(_south(s.bCone));
    if (_netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin)) {
      leaks |= _ASK_WHITE;
    }
  }
  if ((ask & _ASK_BLACK) != 0) {
    final int hits = _diagonal(s.wBish) | _sideways(_north(s.wCone));
    if (_netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin)) {
      leaks |= _ASK_BLACK;
    }
  }
  return leaks;
}

// Can a pawn promote, or a pawn capture a pawn?
@pragma('vm:prefer-inline')
bool _pawnsBreak(int wCone, int bCone) {
  return ((wCone & _RANK_8) | (bCone & _RANK_1) | (_north(_sideways(wCone)) & bCone)) != 0;
}

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
bool _diagonalMeets(int from, int block, int squares) {
  return (_bishopFrom(from, block) & squares) != 0;
}

int _stalemateGuard(int taken, int reach, int shut, int enemyKing, bool enemyBishops, int block) {
  int guard = 0;
  while (taken != 0) {
    final int sq = _lsb(taken);
    final int pawn = _bit(sq);
    final int near = _kingFrom[sq];
    final int from = near & enemyKing;
    int kings = reach & ~(near | pawn);
    final int closed = shut | near | pawn;
    bool held = true;
    taken &= taken - 1;
    while (kings != 0 && held) {
      final int k = _lsb(kings);
      kings &= kings - 1;
      if ((_kingFrom[k] & ~closed) != 0) {
        held = false;
      } else if (enemyBishops && _diagonalMeets(k, block | pawn, from)) {
        held = false;
      }
    }
    if (held) {
      guard |= pawn;
    }
  }
  return guard;
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
@pragma('vm:prefer-inline')
int _checkSeed(_Census c) {
  final bool white = c.side == _WHITE;
  final int king = white ? c.wk : c.bk;
  final int enemy = white ? c.bk : c.wk;
  final int own = white ? c.wp : c.bp;
  final int pawns = white ? c.bp : c.wp;
  if ((c.wb | c.bb) != 0) {
    return king;
  }
  final int checking = _pawnHits(king, white) & pawns;
  if (checking == 0) {
    return king;
  }
  final int steps = _kingFrom[_lsb(king)] & ~own & ~_pawnHits(pawns, !white) & ~_kingFrom[_lsb(enemy)];
  if (steps == 0 || (_pawnHits(checking, !white) & own) != 0) {
    return king;
  }
  return steps;
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
bool _lockLevel(_Census c, int frozen, _Reach out_) {
  final int wp = c.wp;
  final int bp = c.bp;
  final int wk = c.wk;
  final int bk = c.bk;
  final bool whiteFrozen = frozen == wk;
  final bool blackFrozen = frozen == bk;
  if (_pawnsBreak(_fillNorth(wp, ~((bp & ~wk) | frozen)), _fillSouth(bp, ~((wp & ~bk) | frozen)))) {
    return false;
  }
  final int nearWhite = whiteFrozen ? _zone(wk) : 0;
  final int nearBlack = blackFrozen ? _zone(bk) : 0;
  final int wSeed = frozen == 0 && c.side == _WHITE ? _checkSeed(c) : wk;
  final int bSeed = frozen == 0 && c.side == _BLACK ? _checkSeed(c) : bk;
  int wFixed = wp;
  int bFixed = bp;
  int wKing = wSeed;
  int bKing = bSeed;
  int wTake = wSeed;
  int bTake = bSeed;
  int wWall = _ALL;
  int bWall = _ALL;
  int wGuard = _ALL;
  int bGuard = _ALL;
  bool changed = true;
  while (changed) {
    final int wWallBefore = wWall;
    final int bWallBefore = bWall;
    wWall = (wp & ~(bTake & ~wGuard)) | frozen;
    bWall = (bp & ~(wTake & ~bGuard)) | frozen;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
      break;
    }
    final int bHits = _sideways(_south(bf));
    final int wHits = _sideways(_north(wf));
    int w = wKing;
    int b = bKing;
    final int wOpen = ~(wf | bHits | nearBlack);
    final int bOpen = ~(bf | wHits | nearWhite);
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
      int v = w | (w << 8) | (w >>> 8);
      int u = b | (b << 8) | (b >>> 8);
      wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
    if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
      return false;   // the frozen king can move
    }
    final int bt = _takesSouth(bTake | b, bWall);
    final int wt = _takesNorth(wTake | w, wWall);
    final int block = wf | bf;
    final int wTaken = wp & bt & wf;
    final int bTaken = bp & wt & bf;
    int wg = 0;
    int bg = 0;
    if (c.wb == 0 && wTaken != 0 && wp == wf) {
      wg = _stalemateGuard(wTaken, w, wf | bHits, b, c.bb != 0, block);
    }
    if (c.bb == 0 && bTaken != 0 && bp == bf) {
      bg = _stalemateGuard(bTaken, b, bf | wHits, w, c.wb != 0, block);
    }
    changed = wg != wGuard || bg != bGuard || wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
    wFixed = wf;
    bFixed = bf;
    wKing = w;
    bKing = b;
    wTake = wt;
    bTake = bt;
    wGuard = wg;
    bGuard = bg;
  }
  if ((wGuard | bGuard) != 0) {   // a king that takes a guarded pawn ends the game: its reach stops there
    final int wOpen = ~(wFixed | _sideways(_south(bFixed)) | nearBlack | (bp & bGuard));
    final int bOpen = ~(bFixed | _sideways(_north(wFixed)) | nearWhite | (wp & wGuard));
    wKing = wSeed;
    bKing = bSeed;
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((wKing ^ wSeen) | (bKing ^ bSeen)) != 0) {
      int v = wKing | (wKing << 8) | (wKing >>> 8);
      int u = bKing | (bKing << 8) | (bKing >>> 8);
      wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
  }
  final int wCone = _fillNorth(wp, ~bWall);
  final int bCone = _fillSouth(bp, ~wWall);
  int wBish = c.wb;
  int bBish = c.bb;
  if (_pawnsBreak(wCone, bCone)) {
    return false;
  }
  if ((wBish | bBish) != 0) {
    final int open = ~(wFixed | bFixed);
    // and both sides' bishops
    final int openEast = open & ~_FILE_A;
    final int openWest = open & ~_FILE_H;
    int wbSeen = 0;
    int bbSeen = 0;
    while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0) {
      int v = (wBish << 8) | (wBish >>> 8);
      int u = (bBish << 8) | (bBish >>> 8);
      wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest);
      v = (wbSeen << 8) | (wbSeen >>> 8);
      u = (bbSeen << 8) | (bbSeen >>> 8);
      wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
    }
    if (((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone)) != 0) {
      return false;   // a bishop meets a pawn's path
    }
  }
  out_.wCone = wCone;
  out_.bCone = bCone;
  out_.wKing = wKing;
  out_.bKing = bKing;
  out_.wBish = wBish;
  out_.bBish = bBish;
  out_.boxed = 0;
  return true;
}

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
const int _MAX_PAIRS = 3;

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
class _Family {
  int wp = 0;
  int bp = 0;
  int wall = 0;
  int wKing = 0;
  int bKing = 0;
  int wTake = 0;
  int bTake = 0;
  int wBish = 0;
  int bBish = 0;
  int wCone = 0;
  int bCone = 0;
  int wFixed = 0;
  int bFixed = 0;
}

// _lockLevel on a family, in place.
bool _familyLevel(_Census c, _Family g, int frozen) {
  final int wp = g.wp;
  final int bp = g.bp;
  final int wk = c.wk;
  final int bk = c.bk;
  final int wall = g.wall | frozen;
  final bool whiteFrozen = frozen == wk;
  final bool blackFrozen = frozen == bk;
  final int nearWhite = whiteFrozen ? _zone(wk) : 0;
  final int nearBlack = blackFrozen ? _zone(bk) : 0;
  if (_pawnsBreak(_fillNorth(wp, ~((bp & ~g.wTake) | wall)), _fillSouth(bp, ~((wp & ~g.bTake) | wall)))) {
    return false;
  }
  int wFixed = wp;
  int bFixed = bp;
  int wKing = g.wKing;
  int bKing = g.bKing;
  int wTake = g.wTake;
  int bTake = g.bTake;
  int wWall = _ALL;
  int bWall = _ALL;
  bool changed = true;
  while (changed) {
    final int wWallBefore = wWall;
    final int bWallBefore = bWall;
    wWall = (wp & ~bTake) | wall;
    bWall = (bp & ~wTake) | wall;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
      break;
    }
    int w = wKing;
    int b = bKing;
    final int wOpen = ~(wf | _sideways(_south(bf)) | nearBlack);
    final int bOpen = ~(bf | _sideways(_north(wf)) | nearWhite);
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
      int v = w | (w << 8) | (w >>> 8);
      int u = b | (b << 8) | (b >>> 8);
      wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
    if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
      return false;
    }
    final int bt = _takesSouth(bTake | b, bWall);
    final int wt = _takesNorth(wTake | w, wWall);
    changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
    wFixed = wf;
    bFixed = bf;
    wKing = w;
    bKing = b;
    wTake = wt;
    bTake = bt;
  }
  final int wCone = _fillNorth(wp, ~bWall);
  final int bCone = _fillSouth(bp, ~wWall);
  int wBish = g.wBish;
  int bBish = g.bBish;
  if (_pawnsBreak(wCone, bCone)) {
    return false;
  }
  if ((wBish | bBish) != 0) {
    final int open = ~(wFixed | bFixed);
    // and both sides' bishops
    final int openEast = open & ~_FILE_A;
    final int openWest = open & ~_FILE_H;
    int wbSeen = 0;
    int bbSeen = 0;
    while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0) {
      int v = (wBish << 8) | (wBish >>> 8);
      int u = (bBish << 8) | (bBish >>> 8);
      wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest);
      v = (wbSeen << 8) | (wbSeen >>> 8);
      u = (bbSeen << 8) | (bbSeen >>> 8);
      wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
    }
    if (((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone)) != 0) {
      return false;
    }
  }
  g.wKing = wKing;
  g.bKing = bKing;
  g.wTake = wTake;
  g.bTake = bTake;
  g.wBish = wBish;
  g.bBish = bBish;
  g.wCone = wCone;
  g.bCone = bCone;
  g.wFixed = wFixed;
  g.bFixed = bFixed;
  return true;
}

// A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
// that have not moved; they must be fixed.
int _familyProves(_Census c, _Family g, int frozen, int held, int ask) {
  if (!_familyLevel(c, g, frozen)) {
    return 0;
  }
  if ((held & ~(g.wFixed | g.bFixed)) != 0) {
    return 0;
  }
  final s = _Reach();
  s.wCone = g.wCone;
  s.bCone = g.bCone;
  s.wKing = g.wKing;
  s.bKing = g.bKing;
  s.wBish = g.wBish;
  s.bBish = g.bBish;
  s.boxed = 0;
  return ask & ~_netLeaksTo(c, s, ask);
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
final _POWER_OF_3 = Uint8List.fromList([
  1, 3, 9, 27
]);
int _familiesProve(_Census c, _Family first, int gaps, int k, int frozen, int ask) {
  final sets = Uint64List(162);   // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
  final gap = Uint64List(3);
  for (int i = 0; i < k; i++) {
    gap[i] = _bit(_lsb(gaps));
    gaps &= gaps - 1;
  }
  sets[0] = first.wKing;
  sets[1] = first.bKing;
  sets[2] = first.wTake;
  sets[3] = first.bTake;
  sets[4] = first.wBish;
  sets[5] = first.bBish;
  for (int f = 1; f < _POWER_OF_3[k]; f++) {
    if (ask == 0) {
      return 0;
    }
    final g = _Family();
    g.wp = c.wp;
    g.bp = c.bp;
    g.wall = 0;
    g.wKing = 0;
    g.bKing = 0;
    g.wTake = 0;
    g.bTake = 0;
    g.wBish = 0;
    g.bBish = 0;
    int held = 0;
    int rest = f;
    for (int i = 0; i < k; i++) {
      final int state = rest % 3;
      final int pawn = state == 1 ? _south(gap[i]) : _north(gap[i]);
      rest ~/= 3;
      if (state == 0) {
        g.wall |= gap[i];
        held |= _south(gap[i]) | _north(gap[i]);
        continue;
      }
      if (state == 1) {
        g.wp = (g.wp & ~pawn) | gap[i];
      } else {
        g.bp = (g.bp & ~pawn) | gap[i];
      }
      final int from = 6 * (f - state * _POWER_OF_3[i]);
      g.wKing |= sets[from] & ~gap[i];
      g.bKing |= sets[from + 1] & ~gap[i];
      g.wTake |= sets[from + 2];
      g.bTake |= sets[from + 3];
      g.wBish |= sets[from + 4] & ~gap[i];
      g.bBish |= sets[from + 5] & ~gap[i];
    }
    ask = _familyProves(c, g, frozen, held, ask);
    sets[6 * f] = g.wKing;
    sets[6 * f + 1] = g.bKing;
    sets[6 * f + 2] = g.wTake;
    sets[6 * f + 3] = g.bTake;
    sets[6 * f + 4] = g.wBish;
    sets[6 * f + 5] = g.bBish;
  }
  return ask;
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
int _pairsLevel(_Census c, int gaps, int k, int frozen, int ask) {
  int rest = ask;
  int proven = 0;
  final s = _Reach();
  if (k <= _MAX_PAIRS) {
    final g = _Family();
    g.wp = c.wp;
    g.bp = c.bp;
    g.wall = gaps;
    g.wKing = c.wk;
    g.bKing = c.bk;
    g.wTake = c.wk;
    g.bTake = c.bk;
    g.wBish = c.wb;
    g.bBish = c.bb;
    if (!_familyLevel(c, g, frozen)) {
      return 0;
    }
    s.wCone = g.wCone;
    s.bCone = g.bCone;
    s.wKing = g.wKing;
    s.bKing = g.bKing;
    s.wBish = g.wBish;
    s.bBish = g.bBish;
    s.boxed = 0;
    if (((_south(gaps) | _north(gaps)) & ~(g.wFixed | g.bFixed)) == 0) {
      rest = ask & ~_netLeaksTo(c, s, ask);
      if (rest != 0) {
        proven = _familiesProve(c, g, gaps, k, frozen, rest);
      }
    }
    rest &= ~proven;
  }
  if (rest != 0 && _lockLevel(c, frozen, s)) {
    proven |= rest & ~_netLeaksTo(c, s, rest);
  }
  return proven;
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
class _Boxes {
  int wx = 0;
  int bx = 0;
  int wSteps = 0;
  int bSteps = 0;
  bool wkHolds = false;
  bool bkHolds = false;
}

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
int _boxedSteps(int knights, int rooks, int queens, int own) {
  final int straight = rooks | queens;
  int steps = _sideways(straight) | _north(straight) | _south(straight) | _diagonal(queens);
  if ((steps & ~own) != 0) {
    return 0;
  }
  while (knights != 0) {
    steps |= _knightFrom[_lsb(knights)];
    knights &= knights - 1;
  }
  return (steps & ~own) != 0 ? 0 : steps;
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
int _stillBishops(int b, int held, int enemyReach) {
  int still = b & ~enemyReach;
  int last = 0;
  while (still != last) {
    int m = still;
    last = still;
    while (m != 0) {
      final int one = _bit(_lsb(m));
      m &= m - 1;
      if ((_diagonal(one) & ~(held | last)) != 0) {
        still &= ~one;
      }
    }
  }
  return still;
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
bool _boxedLevel(_Census c, _Boxes x, int frozen, _Reach out_) {
  final int wp = c.wp;
  final int bp = c.bp;
  final int wk = c.wk;
  final int bk = c.bk;
  final int wx = x.wx;
  final int bx = x.bx;
  final bool whiteFrozen = frozen == wk;
  final bool blackFrozen = frozen == bk;
  final int nearWhite = whiteFrozen ? _zone(wk) : 0;
  final int nearBlack = blackFrozen ? _zone(bk) : 0;
  int wCone = wp;
  int bCone = bp;
  int wFixed = wp;
  int bFixed = bp;
  int wKing = wk;
  int bKing = bk;
  int wBish = c.wb;
  int bBish = c.bb;
  int wTake = wk;
  int bTake = bk;
  bool changed = true;
  while (changed) {
    final int wBoxed = wx & ~(bKing | bBish);
    final int bBoxed = bx & ~(wKing | wBish);
    final int walls = frozen | wBoxed | bBoxed;
    final int wWall = (wp & ~bTake) | walls;
    final int bWall = (bp & ~wTake) | walls;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    final int wc = _fillNorth(wCone, ~bWall);
    final int bc = _fillSouth(bCone, ~wWall);
    final int wStill = _stillBishops(c.wb, wf | wBoxed, bKing | bBish);
    final int bStill = _stillBishops(c.bb, bf | bBoxed, wKing | wBish);
    int w = wKing;
    int b = bKing;
    int wb = wBish;
    int bb = bBish;
    final int open = ~(wf | bf);
    final int wOpen = ~(wf | _sideways(_south(bf)) | nearBlack | wBoxed | wStill);
    final int bOpen = ~(bf | _sideways(_north(wf)) | nearWhite | bBoxed | bStill);
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
      int v = w | (w << 8) | (w >>> 8);
      int u = b | (b << 8) | (b >>> 8);
      wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
    // and both sides' bishops
    final int openEast = open & ~_FILE_A;
    final int openWest = open & ~_FILE_H;
    int wbSeen = 0;
    int bbSeen = 0;
    while (((wb ^ wbSeen) | (bb ^ bbSeen)) != 0) {
      int v = (wb << 8) | (wb >>> 8);
      int u = (bb << 8) | (bb >>> 8);
      wbSeen = wb | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bbSeen = bb | ((u << 1) & openEast) | ((u >>> 1) & openWest);
      v = (wbSeen << 8) | (wbSeen >>> 8);
      u = (bbSeen << 8) | (bbSeen >>> 8);
      wb = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bb = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
    }
    final int bt = _takesSouth(bTake | b, bWall);
    final int wt = _takesNorth(wTake | w, wWall);
    changed = wc != wCone || bc != bCone || wf != wFixed || bf != bFixed || w != wKing || b != bKing || wb != wBish || bb != bBish || bt != bTake || wt != wTake;
    wCone = wc;
    bCone = bc;
    wFixed = wf;
    bFixed = bf;
    wKing = w;
    bKing = b;
    wBish = wb;
    bBish = bb;
    wTake = wt;
    bTake = bt;
  }
  final int wLast = wx & ~(bKing | bBish);
  final int bLast = bx & ~(wKing | wBish);
  if (_pawnsBreak(wCone, bCone)) {
    return false;
  }
  if (((_north(_sideways(wCone)) & bx) | (_south(_sideways(bCone)) & wx)) != 0) {
    return false;   // a pawn can take one
  }
  if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
    return false;
  }
  if (((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone)) != 0) {
    return false;
  }
  // does every step square stay held?
  final int wHeld = wFixed | wLast | _stillBishops(c.wb, wFixed | wLast, bKing | bBish) | (whiteFrozen && x.wkHolds ? wk : 0);
  final int bHeld = bFixed | bLast | _stillBishops(c.bb, bFixed | bLast, wKing | wBish) | (blackFrozen && x.bkHolds ? bk : 0);
  if (((x.wSteps & ~wHeld) | (x.bSteps & ~bHeld)) != 0) {
    return false;
  }
  out_.wCone = wCone;
  out_.bCone = bCone;
  out_.wKing = wKing;
  out_.bKing = bKing;
  out_.wBish = wBish;
  out_.bBish = bBish;
  out_.boxed = wx | bx;
  return true;
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
bool _rookOrQueenFree(Uint64List b) {
  final int w = b[_WHITE | _ROOK] | b[_WHITE | _QUEEN];
  final int v = b[_BLACK | _ROOK] | b[_BLACK | _QUEEN];
  return ((_sideways(w) & ~b[_WHITE]) | (_sideways(v) & ~b[_BLACK])) != 0;
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
int _boxedTest(Uint64List b, int side, int castling, int ask) {
  final int wk = b[_WHITE | _KING];
  final int bk = b[_BLACK | _KING];
  final int none = 0;
  final x = _Boxes();
  x.wx = b[_WHITE | _KNIGHT] | b[_WHITE | _ROOK] | b[_WHITE | _QUEEN];
  x.bx = b[_BLACK | _KNIGHT] | b[_BLACK | _ROOK] | b[_BLACK | _QUEEN];
  // A frozen king may hold a step only without a castling right left, and not where a castling leaves
  // it beside its rook (the tests are not asked after a castling).
  x.wkHolds = (castling & 3) == 0 && (b[_WHITE | _ROOK] & (((wk & _bit(6)) >>> 1) | ((wk & _bit(2)) << 1))) == 0;
  x.bkHolds = (castling & 12) == 0 && (b[_BLACK | _ROOK] & (((bk & _bit(62)) >>> 1) | ((bk & _bit(58)) << 1))) == 0;
  x.wSteps = _boxedSteps(b[_WHITE | _KNIGHT], b[_WHITE | _ROOK], b[_WHITE | _QUEEN], b[_WHITE] & ~(x.wkHolds ? none : wk));
  if (x.wx != 0 && x.wSteps == 0) {
    return 0;
  }
  x.bSteps = _boxedSteps(b[_BLACK | _KNIGHT], b[_BLACK | _ROOK], b[_BLACK | _QUEEN], b[_BLACK] & ~(x.bkHolds ? none : bk));
  if (x.bx != 0 && x.bSteps == 0) {
    return 0;
  }
  final c = _Census();
  _takeCensus(b, side, c);
  final int held = c.wp | c.bp | _sideways(_north(c.wp) | _south(c.bp));
  int open = ask;
  final s = _Reach();
  for (int i = 0; i < 3; i++) {
    if (open == 0) {
      break;
    }
    final int frozen = i == 0 ? 0 : i == 1 ? wk : bk;
    final int own = i == 1 ? x.wx | c.wb : x.bx | c.bb;
    if (frozen != 0 && (_kingFrom[_lsb(frozen)] & ~(held | own)) != 0) {
      continue;
    }
    if (_boxedLevel(c, x, frozen, s)) {
      open = _netLeaksTo(c, s, open);
    }
  }
  return ask & ~open;
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
bool _materStuck(Uint64List b, int flagged) {
  final int mater = flagged ^ _WHITE;
  final bool white = flagged == _WHITE;
  final int pawns = b[flagged | _PAWN];
  final int king = b[flagged | _KING];
  final int enemyPawns = b[mater | _PAWN];
  final int enemyKing = b[mater | _KING];
  final int occ = pawns | king | enemyPawns | enemyKing;
  final int up = _ahead(pawns, white);
  final int enemyUp = _ahead(enemyPawns, !white);
  if ((enemyUp & ~occ) != 0 && (up & ~occ) != 0) {
    return false;
  }
  final int hits = _pawnHits(pawns, white);
  final int enemyHits = _pawnHits(enemyPawns, !white);
  if ((hits & (enemyPawns | enemyKing)) != 0) {
    return false;   // a capture is left
  }
  final int one = up & ~occ;
  final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
  final int pushes = one | two;
  final int near = _kingFrom[_lsb(enemyKing)];
  final int steps = _kingFrom[_lsb(king)] & ~pawns & ~enemyHits & ~near;
  final bool check = (king & enemyHits) != 0;
  if (check && steps == 0) {
    return false;   // mated now
  }
  final bool stays = pushes != 0 && !check;   // a pawn moves instead: the king stays
  if (steps == 0 && !stays) {
    return true;   // stalemate now
  }
  int covered = stays ? _kingFrom[_lsb(king)] : _ALL;   // next to the king wherever it goes
  int m = steps;
  while (m != 0) {
    covered &= _kingFrom[_lsb(m)];
    m &= m - 1;
  }
  if ((enemyUp & ~(pawns | enemyPawns | enemyKing | (steps == 0 ? king : 0))) != 0) {
    return false;   // a pawn may be freed
  }
  if ((enemyHits & pawns) != 0) {
    return false;   // or take one
  }
  final int blocked = pawns & _ahead(up & occ, !white);   // these pawns keep their attacks
  if ((near & ~(enemyPawns | _pawnHits(blocked, white) | covered)) != 0) {
    return false;
  }
  if ((pushes & (enemyHits | near)) != 0) {
    return false;   // a push opens a capture
  }
  return (two & _sideways(enemyPawns)) == 0;   // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
bool _forcedStep(Uint64List b, int side, Uint64List after) {
  final int them = side ^ _WHITE;
  final bool white = side == _WHITE;
  final int king = b[side | _KING];
  final int own = b[side | _PAWN];
  final int enemies = b[them | _PAWN];
  final int checking = _pawnHits(king, white) & enemies;
  final int step = _kingFrom[_lsb(king)] & ~own & ~_pawnHits(enemies, !white) & ~_kingFrom[_lsb(b[them | _KING])];
  if (step == 0 || _several(step) || (_pawnHits(checking, !white) & own) != 0) {
    return false;
  }
  for (int i = 0; i < 16; i++) {
    after[i] = b[i];
  }
  after[side | _KING] = step;
  after[side] = (b[side] & ~king) | step;
  after[them | _PAWN] = enemies & ~step;
  after[them] = b[them] & ~step;
  return true;
}

// One level: of the sides in open, those it leaves open.
@pragma('vm:prefer-inline')
int _oneLevel(_Census c, int gaps, int frozen, int open) {
  if (gaps != 0) {
    return open & ~_pairsLevel(c, gaps, _count(gaps), frozen, open);
  }
  final s = _Reach();
  if (!_lockLevel(c, frozen, s)) {
    return open;
  }
  return _netLeaksTo(c, s, open);
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
int _simpleTest(Uint64List b, int side, int ask) {
  final c = _Census();
  _takeCensus(b, side, c);
  final int gaps = _north(c.wp) & _south(c.bp) & ~(c.wp | c.bp);
  int open = _oneLevel(c, gaps, 0, ask);
  if (open != 0) {
    final int held = c.wp | c.bp | _sideways(_north(c.wp) | _south(c.bp));
    if ((_kingFrom[_lsb(c.wk)] & ~held) == 0) {
      open = _oneLevel(c, gaps, c.wk, open);
    }
    if (open != 0 && (_kingFrom[_lsb(c.bk)] & ~held) == 0) {
      open = _oneLevel(c, gaps, c.bk, open);
    }
    if ((open & _askBit(side)) != 0 && (c.wb | c.bb) == 0 && _materStuck(b, side)) {
      open &= ~_askBit(side);
    }
  }
  return ask & ~open;
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
int _lockBoard(Uint64List b, int side, int castling, int ask) {
  final int bishops = b[_WHITE | _BISHOP] | b[_BLACK | _BISHOP];
  final int simple = b[_WHITE | _PAWN] | b[_BLACK | _PAWN] | b[_WHITE | _KING] | b[_BLACK | _KING] | bishops;
  if ((b[_WHITE] | b[_BLACK]) != simple) {
    return _rookOrQueenFree(b) ? 0 : _boxedTest(b, side, castling, ask);
  }
  if (bishops == 0 && (_pawnHits(b[side | _KING], side == _WHITE) & b[(side ^ _WHITE) | _PAWN]) != 0) {
    final after = Uint64List(16);
    if (_forcedStep(b, side, after)) {
      return _simpleTest(after, side ^ _WHITE, ask);
    }
  }
  return _simpleTest(b, side, ask);
}

// ==== 6. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
bool _canMove(Uint64List b, int mover, int enPassant) {
  final int other = mover ^ _WHITE;
  final bool white = mover == _WHITE;
  int pawns = b[mover | _PAWN];
  final int king = b[mover | _KING];
  final int occ = b[_WHITE] | b[_BLACK];
  final int k = _lsb(king);
  final int steps = _kingFrom[k] & ~b[mover];
  if (steps != 0 && (steps & ~_attacksOf(b, other, occ & ~king)) != 0) {
    return true;
  }
  if (pawns == 0) {
    return false;
  }
  final int bishops = b[other | _BISHOP] | b[other | _QUEEN];
  final int rooks = b[other | _ROOK] | b[other | _QUEEN];
  final int checking = (_pawnHits(king, white) & b[other | _PAWN]) | (_knightFrom[k] & b[other | _KNIGHT]) | _slidersOn(k, occ, bishops, rooks);
  if (_several(checking)) {
    return false;
  }
  final int evade = checking == 0 ? _ALL : _squaresBetween(k, _lsb(checking)) | checking;
  int pinned = 0;
  int snipers = _snipersOn(k, bishops, rooks);
  while (snipers != 0) {
    final int onLine = _squaresBetween(k, _lsb(snipers)) & occ;
    snipers &= snipers - 1;
    if (onLine != 0 && !_several(onLine)) {
      pinned |= onLine & pawns;
    }
  }
  final int passant = enPassant < 64 ? _bit(enPassant) : 0;
  while (pawns != 0) {
    final int from = _lsb(pawns);
    final int pawn = _bit(from);
    final int one = _ahead(pawn, white) & ~occ;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
    final int hits = _pawnHits(pawn, white);
    final int line = (pinned & pawn) != 0 ? _lineThrough(k, from) : _ALL;
    final int capture = hits & passant & line;
    pawns &= pawns - 1;
    if (((one | two | (hits & b[other])) & line & evade) != 0) {
      return true;
    }
    // an en passant capture answers the check of the pawn it takes too
    if (capture != 0 && (checking == 0 || ((_ahead(capture, !white) & checking) | (evade & capture)) != 0)) {
      return true;
    }
  }
  return false;
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
bool _leavesAMove(Uint64List b, int side, int from, int to, int kind, int now, bool two, bool enPassant, bool quiet) {
  final int mater = side ^ _WHITE;
  final after = Uint64List(16);
  final int t = _bit(to);
  final int taken = enPassant ? _ahead(t, mater == _WHITE) : t & b[mater];
  for (int i = 0; i < 16; i++) {
    after[i] = b[i];
  }
  after[side | kind] ^= _bit(from);
  after[side] ^= _bit(from) | t;
  after[mater | _PAWN] &= ~taken;
  after[mater] &= ~taken;
  after[side | now] |= t;
  if (_canMove(after, mater, two ? (from + to) >> 1 : 64)) {
    return true;
  }
  return quiet && (_attacksOf(after, side, after[_WHITE] | after[_BLACK]) & after[mater | _KING]) != 0;
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
final _PIECE_KINDS = Uint8List.fromList([
  _KNIGHT, _BISHOP, _ROOK, _QUEEN
]);
bool _everyMoveSticks(Uint64List b, int side, int castling, int enPassant, bool quiet, bool noneIsRight) {
  final int mater = side ^ _WHITE;
  final bool white = side == _WHITE;
  final int enemyPawns = b[mater | _PAWN];
  final int enemyKing = b[mater | _KING];
  final int own = b[side];
  final int king = b[side | _KING];
  final int occ = b[_WHITE] | b[_BLACK];
  if (b[mater] != (enemyPawns | enemyKing)) {
    return false;
  }
  if ((castling & (white ? 3 : 12)) != 0) {
    return false;
  }
  final int enemyHits = _pawnHits(enemyPawns, !white);
  if (!quiet && (_several(_ahead(enemyPawns, !white) & ~occ) || _several(enemyHits & own))) {
    return false;
  }
  final int checking = _pawnHits(king, white) & enemyPawns;
  final bool check = checking != 0;
  final bool twice = _several(checking);
  bool any = false;
  if (twice && !quiet) {
    return false;
  }
  final int allowed = !check ? _ALL : twice ? 0 : checking;   // in check: the king's steps, and taking the checking pawn
  final int k = _lsb(king);
  int targets = _kingFrom[k] & ~own & ~enemyHits & ~_kingFrom[_lsb(enemyKing)];
  while (targets != 0) {
    any = true;
    if (_leavesAMove(b, side, k, _lsb(targets), _KING, _KING, false, false, quiet)) {
      return false;
    }
    targets &= targets - 1;
  }
  for (int i = 0; i < 4; i++) {
    final int kind = _PIECE_KINDS[i];
    int pieces = b[side | kind];
    while (pieces != 0) {
      final int from = _lsb(pieces);
      pieces &= pieces - 1;
      targets = 0;
      if (kind == _KNIGHT) {
        targets = _knightFrom[from];
      }
      if (kind == _BISHOP || kind == _QUEEN) {
        targets |= _bishopFrom(from, occ);
      }
      if (kind == _ROOK || kind == _QUEEN) {
        targets |= _rookFrom(from, occ);
      }
      targets &= ~own & allowed;
      while (targets != 0) {
        any = true;
        if (_leavesAMove(b, side, from, _lsb(targets), kind, kind, false, false, quiet)) {
          return false;
        }
        targets &= targets - 1;
      }
    }
  }
  int passant = enPassant == _NO_SQUARE ? 0 : _bit(enPassant);
  int pawns = b[side | _PAWN];
  if (check && (twice || (_ahead(passant, !white) & checking) == 0)) {
    passant = 0;
  }
  while (pawns != 0) {
    final int from = _lsb(pawns);
    final int hits = _pawnHits(_bit(from), white);
    final int one = check ? 0 : _ahead(_bit(from), white) & ~occ;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
    pawns &= pawns - 1;
    targets = one | two | (hits & b[mater] & allowed) | (hits & passant);
    while (targets != 0) {
      final int to = _lsb(targets);
      any = true;
      targets &= targets - 1;
      if (to < 8 || to > 55) {
        for (int i = 0; i < 4; i++) {
          if (_leavesAMove(b, side, from, to, _PAWN, _PIECE_KINDS[i], false, false, quiet)) {
            return false;
          }
        }
      } else if (_leavesAMove(b, side, from, to, _PAWN, _PAWN, (two & _bit(to)) != 0, (hits & passant & _bit(to)) != 0, quiet)) {
        return false;
      }
    }
  }
  return any || (quiet ? noneIsRight : !check);
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
int _onlyMove(Uint64List b, int side) {
  final int other = side ^ _WHITE;
  int move = -1;
  final bool white = side == _WHITE;
  int pawns = b[side | _PAWN];
  final int king = b[side | _KING];
  final int occ = b[_WHITE] | b[_BLACK];
  final int k = _lsb(king);
  int steps = _kingFrom[k] & ~b[side];
  if (steps != 0) {
    steps &= ~_attacksOf(b, other, occ & ~king);
  }
  if (_several(steps)) {
    return -1;
  }
  if (steps != 0) {
    move = k | (_lsb(steps) << 6);
  }
  final int bishops = b[other | _BISHOP] | b[other | _QUEEN];
  final int rooks = b[other | _ROOK] | b[other | _QUEEN];
  final int checking = (_pawnHits(king, white) & b[other | _PAWN]) | (_knightFrom[k] & b[other | _KNIGHT]) | _slidersOn(k, occ, bishops, rooks);
  if (_several(checking)) {
    return move;
  }
  final int evade = checking == 0 ? _ALL : _squaresBetween(k, _lsb(checking)) | checking;
  int pinned = 0;
  int snipers = _snipersOn(k, bishops, rooks);
  while (snipers != 0) {
    final int onLine = _squaresBetween(k, _lsb(snipers)) & occ;
    snipers &= snipers - 1;
    if (onLine != 0 && !_several(onLine)) {
      pinned |= onLine & pawns;
    }
  }
  while (pawns != 0) {
    final int from = _lsb(pawns);
    final int pawn = _bit(from);
    final int one = _ahead(pawn, white) & ~occ;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
    int targets = (one | two | (_pawnHits(pawn, white) & b[other])) & evade;
    pawns &= pawns - 1;
    if ((pinned & pawn) != 0) {
      targets &= _lineThrough(k, from);
    }
    if (targets == 0) {
      continue;
    }
    if (move >= 0 || _several(targets) || (targets & (_RANK_1 | _RANK_8)) != 0) {
      return -1;   // a promotion is four moves
    }
    move = from | (_lsb(targets) << 6);
  }
  return move;
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
bool _stalematedOn(Uint64List b, int side, int castling, int flagged) {
  final int mater = flagged ^ _WHITE;
  if (b[flagged] != (b[flagged | _PAWN] | b[flagged | _KING])) {
    return false;
  }
  if ((b[mater | _KNIGHT] | b[mater | _ROOK] | b[mater | _QUEEN]) != 0) {
    return false;
  }
  if (side == mater) {
    return _everyMoveSticks(b, mater, castling, _NO_SQUARE, true, false);
  }
  final int move = _onlyMove(b, flagged);
  if (move < 0) {
    return false;
  }
  final int from = move & 63;
  final int to = move >> 6;
  final int f = _bit(from);
  final int t = _bit(to);
  final after = Uint64List(16);
  for (int i = 0; i < 16; i++) {
    after[i] = b[i];
  }
  after[mater | _PAWN] &= ~t;
  after[mater | _BISHOP] &= ~t;
  after[mater] &= ~t;
  after[flagged | ((b[flagged | _KING] & f) != 0 ? _KING : _PAWN)] ^= f | t;
  after[flagged] ^= f | t;
  final bool two = (b[flagged | _PAWN] & f) != 0 && (to == from + 16 || from == to + 16);
  return _everyMoveSticks(after, mater, castling, two ? (from + to) >> 1 : _NO_SQUARE, true, true);
}

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
bool _kingsStand(Pieces p) {
  if (p.whiteKing == 0 || p.blackKing == 0 || _several(p.whiteKing) || _several(p.blackKing)) {
    return false;
  }
  return (_zone(p.whiteKing) & p.blackKing) == 0;
}

// The bitboards by colour and kind; [_WHITE] and [_BLACK]: all men of a side.
void _writeBoards(Pieces p, Uint64List b) {
  b[_WHITE | _PAWN] = p.whitePawns;
  b[_BLACK | _PAWN] = p.blackPawns;
  b[_WHITE | _KING] = p.whiteKing;
  b[_BLACK | _KING] = p.blackKing;
  b[_WHITE | _BISHOP] = p.whiteBishops;
  b[_BLACK | _BISHOP] = p.blackBishops;
  b[_WHITE | _KNIGHT] = p.whiteKnights;
  b[_BLACK | _KNIGHT] = p.blackKnights;
  b[_WHITE | _ROOK] = p.whiteRooks;
  b[_BLACK | _ROOK] = p.blackRooks;
  b[_WHITE | _QUEEN] = p.whiteQueens;
  b[_BLACK | _QUEEN] = p.blackQueens;
  b[_WHITE] = p.whitePawns | p.whiteKing | p.whiteBishops | p.whiteKnights | p.whiteRooks | p.whiteQueens;
  b[_BLACK] = p.blackPawns | p.blackKing | p.blackBishops | p.blackKnights | p.blackRooks | p.blackQueens;
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
int _provenSides(Pieces p, int ask, bool locks, bool stalemates) {
  if (p.enPassant || !_kingsStand(p)) {
    return 0;
  }
  final b = Uint64List(16);
  _writeBoards(p, b);
  final int side = p.whiteToMove ? _WHITE : _BLACK;
  final int castling = (p.whiteCastles ? 3 : 0) | (p.blackCastles ? 12 : 0);
  int proven = locks ? _lockBoard(b, side, castling, ask) : 0;
  if (stalemates) {
    if ((ask & ~proven & _ASK_WHITE) != 0 && _stalematedOn(b, side, castling, _WHITE)) {
      proven |= _ASK_WHITE;
    }
    if ((ask & ~proven & _ASK_BLACK) != 0 && _stalematedOn(b, side, castling, _BLACK)) {
      proven |= _ASK_BLACK;
    }
  }
  return proven;
}

// Can White (white = true) or Black never be mated, by the lock detector?
bool cannotBeMated(Pieces p, bool white) {
  return _provenSides(p, white ? _ASK_WHITE : _ASK_BLACK, true, true) != 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
int neverMated(Pieces p) {
  return _provenSides(p, _ASK_BOTH, true, true);
}

// Its two halves, for a program that asks them at different times: the lock, and the last rule, the
// stalemated flagged side.
bool locked(Pieces p, bool white) {
  return _provenSides(p, white ? _ASK_WHITE : _ASK_BLACK, true, false) != 0;
}

bool stalematedFlagged(Pieces p, bool white) {
  return _provenSides(p, white ? _ASK_WHITE : _ASK_BLACK, false, true) != 0;
}

// ==== 8. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
int _nextField(Uint8List text, int n, int i) {
  while (i < n && text[i] != 0x20) {
    i++;
  }
  while (i < n && text[i] == 0x20) {
    i++;
  }
  return i;
}

// A letter of the castling field: does it name a right whose king and rook stand in place?
bool _rightStands(Pieces p, int c, bool white) {
  final int king = white ? p.whiteKing & _RANK_1 : p.blackKing & _RANK_8;
  int rooks = white ? p.whiteRooks & _RANK_1 : p.blackRooks & _RANK_8;
  if (king == 0) {
    return false;
  }
  final int up = white ? c : c - 32;
  final int kingFile = _lsb(king) & 7;
  while (rooks != 0) {
    final int file = _lsb(rooks) & 7;
    rooks &= rooks - 1;
    if (up == 0x4b && file > kingFile) {
      return true;
    }
    if (up == 0x51 && file < kingFile) {
      return true;
    }
    if (up != 0x4b && up != 0x51 && file == up - 0x41 && file != kingFile) {
      return true;
    }
  }
  return false;
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
final _FEN_MAN = Uint8List.fromList([
  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108,
  124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11,
  11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11,
  9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
]);

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
int _readBoard(Pieces p, Uint8List text, int n) {
  final sets = Uint64List(13);
  int i = 0;
  int sq = 56;
  int end = 64;
  for (int k = 0; k < 13; k++) {
    sets[k] = 0;
  }
  while (i < n && text[i] != 0x20) {
    final int c = text[i];
    i++;
    if (c == 0x2f) {
      end -= 8;
      sq = end - 8;
      if (end == 0) {
        break;
      }
      continue;
    }
    final int man = c < 128 ? _FEN_MAN[c] : 11;
    if (sq < end) {
      sets[man & 15] |= _bit(sq);
    }
    sq += (man >> 4) + 1;
  }
  p.whitePawns = sets[0];
  p.blackPawns = sets[1];
  p.whiteKing = sets[2];
  p.blackKing = sets[3];
  p.whiteBishops = sets[4];
  p.blackBishops = sets[5];
  p.whiteKnights = sets[6];
  p.blackKnights = sets[7];
  p.whiteRooks = sets[8];
  p.blackRooks = sets[9];
  p.whiteQueens = sets[10];
  p.blackQueens = sets[11];
  return _nextField(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
void _readFields(Pieces p, Uint8List text, int n, int from) {
  final bool white = from >= n || text[from] != 0x62;
  int i = _nextField(text, n, from);
  p.whiteToMove = white;
  while (i < n && text[i] != 0x20) {
    final int c = text[i];
    i++;
    if (c >= 0x41 && c <= 0x5a && _rightStands(p, c, true)) {
      p.whiteCastles = true;
    }
    if (c >= 0x61 && c <= 0x7a && _rightStands(p, c, false)) {
      p.blackCastles = true;
    }
  }
  i = _nextField(text, n, i);
  if (i + 1 >= n) {
    return;
  }
  final int targetFile = text[i] - 0x61;
  final int targetRank = text[i + 1] - 0x31;
  if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
    return;
  }
  final int target = _bit(8 * targetRank + targetFile);
  p.enPassant = (white ? _sideways(_south(target)) & p.whitePawns : _sideways(_north(target)) & p.blackPawns) != 0;
}

void _readPieces(Pieces p, Uint8List text, int n) {
  final int from = _readBoard(p, text, n);
  _readFields(p, text, n, from);
}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
Pieces fromFen(String fen) {
  final p = Pieces();
  _readPieces(p, Uint8List.fromList(fen.codeUnits), fen.length);
  return p;
}
