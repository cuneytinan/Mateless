// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
// A set is an int of 64 bits: this runs natively and as WebAssembly, not where Dart is compiled to JavaScript.
// ignore_for_file: constant_identifier_names
import 'dart:typed_data';

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
class Pieces {
  int whitePawns = 0;
  int blackPawns = 0;
  int whiteKing = 0;
  int blackKing = 0;
  int whiteBishops = 0;
  int blackBishops = 0;
  int others = 0;   // knights, rooks and queens of both sides
  bool enPassant = false;   // the side to move can capture en passant
}

// ==== 2. Bitboards ====

const int _ALL = 0xFFFFFFFFFFFFFFFF;
const int _FILE_A = 0x0101010101010101;
const int _FILE_H = 0x8080808080808080;
const int _RANK_1 = 0xFF;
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

// ==== 3. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const int _ASK_WHITE = 1;
const int _ASK_BLACK = 2;
const int _ASK_BOTH = 3;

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

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
bool _lockLevel(_Census c, _Reach out_) {
  final int wp = c.wp;
  final int bp = c.bp;
  if (_pawnsBreak(_fillNorth(wp, ~(bp & ~c.wk)), _fillSouth(bp, ~(wp & ~c.bk)))) {
    return false;
  }
  int wFixed = wp;
  int bFixed = bp;
  int wKing = c.wk;
  int bKing = c.bk;
  int wTake = c.wk;
  int bTake = c.bk;
  int wWall = _ALL;
  int bWall = _ALL;
  bool changed = true;
  while (changed) {
    final int wWallBefore = wWall;
    final int bWallBefore = bWall;
    wWall = wp & ~bTake;
    bWall = bp & ~wTake;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
      break;
    }
    int w = wKing;
    int b = bKing;
    final int wOpen = ~(wf | _sideways(_south(bf)));
    final int bOpen = ~(bf | _sideways(_north(wf)));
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

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
int _lockCensus(_Census c, int ask) {
  if ((c.wTwin | c.bTwin) != 0) {
    return 0;
  }
  final s = _Reach();
  if (!_lockLevel(c, s)) {
    return 0;
  }
  return ask & ~_netLeaksTo(c, s, ask);
}

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
bool _kingsStand(Pieces p) {
  if (p.whiteKing == 0 || p.blackKing == 0 || _several(p.whiteKing) || _several(p.blackKing)) {
    return false;
  }
  return (_zone(p.whiteKing) & p.blackKing) == 0;
}

// Of the sides in ask, those the lock proves.
int _provenSides(Pieces p, int ask) {
  if (p.others != 0 || p.enPassant || !_kingsStand(p)) {
    return 0;
  }
  final c = _Census();
  c.wp = p.whitePawns;
  c.bp = p.blackPawns;
  c.wk = p.whiteKing;
  c.bk = p.blackKing;
  c.wb = p.whiteBishops;
  c.bb = p.blackBishops;
  c.wTwin = _twinSquares(c.wb);
  c.bTwin = _twinSquares(c.bb);
  return _lockCensus(c, ask);
}

// Can White (white = true) or Black never be mated, by the lock detector?
bool cannotBeMated(Pieces p, bool white) {
  return _provenSides(p, white ? _ASK_WHITE : _ASK_BLACK) != 0;
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
int neverMated(Pieces p) {
  return _provenSides(p, _ASK_BOTH);
}

// ==== 5. A FEN's pieces ====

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
  p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
  return _nextField(text, n, i);
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
void _readFields(Pieces p, Uint8List text, int n, int from) {
  final bool white = from >= n || text[from] != 0x62;
  int i = _nextField(text, n, from);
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
