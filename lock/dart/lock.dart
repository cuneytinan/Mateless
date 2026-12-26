/// Mateless's lock detector, in its simplest form.
///
/// Can a side never be mated? The lock detector answers yes when pawns, kings and bishops form a
/// structure that no series of legal moves can open (FIDE 5.2.2 dead position, 6.9 flag fall). It
/// reads bitboards only: it generates no move and searches nothing.
///
/// Each king's reach (every square it may ever stand on) is grown from its square, never onto a
/// square that a pawn which can never move attacks. The pawns that can never move are those
/// blocked by a wall: a pawn the other side can never take. The squares where a side may take a
/// pawn grow from its king's reach, and so on, until nothing changes. The structure leaks if a
/// pawn can promote or capture, a bishop can reach a pawn's path, or the king of the side asked
/// about can reach a square the other side attacks where it has no sure flight.
///
/// A knight, rook or queen on the board, two bishops of one side on squares of one colour, or a
/// possible en passant capture fails it at once. Sound, not complete: a structure it passes can
/// never be opened; one it fails may still be dead.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63. A set of squares (a bitboard) is an `int` of 64 bits,
/// shifted right with `>>>` because it is signed. Dart compiled to JavaScript has no such int (its
/// ints are doubles) and refuses the constants below; compiled to WebAssembly it has.
library;

const int _all = -1; // every square
const int _fileA = 0x0101010101010101;
const int _fileH = 0x8080808080808080;
const int _rank1 = 0x00000000000000FF;
const int _rank8 = 0xFF00000000000000;
const int _dark = 0xAA55AA55AA55AA55; // the dark squares; a1 is dark

int _north(int s) => s << 8;
int _south(int s) => s >>> 8;
int _sideways(int s) => ((s << 1) & ~_fileA) | ((s >>> 1) & ~_fileH);

/// s and every square next to it
int _zone(int s) {
  final v = s | _north(s) | _south(s);
  return v | _sideways(v);
}

/// the squares diagonally next to s
int _diagonal(int s) => _sideways(_north(s) | _south(s));

int _count(int s) {
  var n = 0;
  for (; s != 0; s &= s - 1) {
    n++;
  }
  return n;
}

/// Every square reachable from g by steps north through squares of p.
int _fillNorth(int g, int p) {
  g |= p & (g << 8);
  p &= p << 8;
  g |= p & (g << 16);
  p &= p << 16;
  return g | (p & (g << 32));
}

/// Every square reachable from g by steps south through squares of p.
int _fillSouth(int g, int p) {
  g |= p & (g >>> 8);
  p &= p >>> 8;
  g |= p & (g >>> 16);
  p &= p >>> 16;
  return g | (p & (g >>> 32));
}

/// What the lock detector reads from a position.
class Pieces {
  final int whitePawns, blackPawns;
  final int whiteKing, blackKing;
  final int whiteBishops, blackBishops;

  /// knights, rooks and queens of both sides
  final int others;

  /// the side to move can capture en passant
  final bool enPassant;

  const Pieces({
    this.whitePawns = 0,
    this.blackPawns = 0,
    this.whiteKing = 0,
    this.blackKing = 0,
    this.whiteBishops = 0,
    this.blackBishops = 0,
    this.others = 0,
    this.enPassant = false,
  });
}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
Pieces fromFen(String fen) {
  final fields = fen.split(' ');
  final sets = {for (final c in 'PpKkBbNnRrQq'.split('')) c: 0};
  var rank = 7, file = 0;
  for (final c in fields[0].split('')) {
    final empty = int.tryParse(c);
    if (c == '/') {
      rank--;
      file = 0;
    } else if (empty != null) {
      file += empty;
    } else {
      sets[c] = sets[c]! | (1 << (8 * rank + file));
      file++;
    }
  }
  final whiteToMove = fields.length < 2 || fields[1] == 'w';
  var enPassant = false;
  if (fields.length > 3 && fields[3] != '-') {
    final ep = fields[3];
    final target = 1 << (ep.codeUnitAt(0) - 'a'.codeUnitAt(0) + 8 * (int.parse(ep[1]) - 1));
    enPassant = whiteToMove
        ? _sideways(_south(target)) & sets['P']! != 0
        : _sideways(_north(target)) & sets['p']! != 0;
  }
  return Pieces(
    whitePawns: sets['P']!,
    blackPawns: sets['p']!,
    whiteKing: sets['K']!,
    blackKing: sets['k']!,
    whiteBishops: sets['B']!,
    blackBishops: sets['b']!,
    others: sets['N']! | sets['n']! | sets['R']! | sets['r']! | sets['Q']! | sets['q']!,
    enPassant: enPassant,
  );
}

/// Two bishops on squares of one colour (only a promotion makes them).
bool _twinBishops(int b) => _count(b & _dark) > 1 || _count(b & ~_dark) > 1;

/// Can White ([white] = true) or Black never be mated, by the lock detector?
bool cannotBeMated(Pieces p, bool white) {
  if (p.others != 0 || p.enPassant) return false;
  if (_twinBishops(p.whiteBishops) || _twinBishops(p.blackBishops)) return false;
  return !_leaks(p, white);
}

/// Does the structure leak to the king asked about?
bool _leaks(Pieces p, bool white) {
  final wp = p.whitePawns, bp = p.blackPawns, wk = p.whiteKing, bk = p.blackKing;

  // Quick: the pawns' paths against the first walls already show a promotion or a capture.
  var wCone = _fillNorth(wp, ~(bp & ~wk));
  var bCone = _fillSouth(bp, ~(wp & ~bk));
  if ((wCone & _rank8) | (bCone & _rank1) | (_north(_sideways(wCone)) & bCone) != 0) return true;

  // The cycle: walls -> pawns that can never move -> king reaches -> capture squares -> walls.
  var wFixed = wp, bFixed = bp; // pawns that can never move      (shrink)
  var wKing = wk, bKing = bk; // squares each king may reach    (grow)
  var wTake = wk, bTake = bk; // squares where a side may take an enemy pawn (grow)
  var wWall = _all, bWall = _all; // pawns the other side can never take
  while (true) {
    final lastWWall = wWall, lastBWall = bWall;
    wWall = wp & ~bTake;
    bWall = bp & ~wTake;
    final newWFixed = wFixed & wWall & _south(bWall | wFixed);
    final newBFixed = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == lastWWall && bWall == lastBWall && newWFixed == wFixed && newBFixed == bFixed) {
      break;
    }
    // Both kings' reaches, flooded: never onto a fixed pawn or a square it attacks.
    final wMask = ~(newWFixed | _sideways(_south(newBFixed)));
    final bMask = ~(newBFixed | _sideways(_north(newWFixed)));
    var newWKing = wKing, newBKing = bKing;
    while (true) {
      final a = newWKing | (_zone(newWKing) & wMask);
      final d = newBKing | (_zone(newBKing) & bMask);
      if (a == newWKing && d == newBKing) break;
      newWKing = a;
      newBKing = d;
    }
    // A side may take a pawn where its king goes, and on any square a pawn may walk into.
    var t = bTake | newBKing;
    final newBTake = t | _south(_fillSouth(t & ~bWall, ~bWall));
    t = wTake | newWKing;
    final newWTake = t | _north(_fillNorth(t & ~wWall, ~wWall));
    final changed =
        newWFixed != wFixed ||
        newBFixed != bFixed ||
        newWKing != wKing ||
        newBKing != bKing ||
        newWTake != wTake ||
        newBTake != bTake;
    wFixed = newWFixed;
    bFixed = newBFixed;
    wKing = newWKing;
    bKing = newBKing;
    wTake = newWTake;
    bTake = newBTake;
    if (!changed) break;
  }

  // The pawns' cones: every square they may still reach.
  wCone = _fillNorth(wp, ~bWall);
  bCone = _fillSouth(bp, ~wWall);
  if ((wCone & _rank8) | (bCone & _rank1) != 0) return true; // a pawn can promote
  if (_north(_sideways(wCone)) & bCone != 0) return true; // a pawn can capture
  // The bishops' reaches: every square they may reach, around the fixed pawns.
  var wBish = p.whiteBishops, bBish = p.blackBishops;
  final open = ~(wFixed | bFixed);
  while (true) {
    final a = wBish | (_diagonal(wBish) & open);
    final d = bBish | (_diagonal(bBish) & open);
    if (a == wBish && d == bBish) break;
    wBish = a;
    bBish = d;
  }
  // a bishop meets a pawn's path
  if ((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone) != 0) return true;

  // The mating net: can the other side's pawns and bishops catch the king asked about?
  final int attack, reach, free, spare;
  if (white) {
    attack = _diagonal(bBish) | _sideways(_south(bCone));
    reach = wKing;
    free = ~(wCone | _zone(bKing) | attack); // never occupied, attacked or next to the mater
    spare = free & ~wBish; // ... nor reached by the king's own bishops
  } else {
    attack = _diagonal(wBish) | _sideways(_north(wCone));
    reach = bKing;
    free = ~(bCone | _zone(wKing) | attack);
    spare = free & ~bBish;
  }
  // A king next to a spare square, or with free squares beside it both ways, always has a flight.
  final flight =
      _sideways(spare) |
      _north(spare) |
      _south(spare) |
      ((_north(free) | _south(free)) & _sideways(free));
  return attack & reach & ~flight != 0;
}
