/// Mateless's lock detector, full version, in its simplest form.
///
/// Can a side never be mated? The lock detector answers yes when pawns, kings and bishops (and
/// knights, rooks or queens boxed in by their own men) form a structure that no series of legal
/// moves can open (FIDE 5.2.2 dead position, 6.9 flag fall). It reads bitboards and the side to
/// move and searches nothing: only its last rule looks at moves, those of kings, pawns and bishops,
/// two plies at most.
///
/// The fast version (lock/dart/lock.dart in Mateless's repository) grows each king's reach, the
/// pawns that can never move, and the squares where each side may take a pawn, until nothing
/// changes; the structure leaks if a pawn can promote or capture, a bishop can reach a pawn's path,
/// or the king asked about can reach a square the other side attacks without a sure flight. This
/// version keeps all of it, tries each king frozen on its square too (a wall for both sides), and
/// adds, each only where its situation is on the board:
///   - open pawn pairs: a white and a black pawn on one file with one empty square between them;
///     the reachable positions split into families by what the pair's pawns have done (neither
///     moved, the white one stepped into the gap, the black one did), up to 3 pairs;
///   - boxed knights, rooks and queens: a piece whose every step square holds one of its own men
///     that never moves, and that no enemy king or bishop reaches, never moves nor falls; such a man
///     is a fixed pawn, another boxed piece, a still bishop (every diagonal neighbour held so, and
///     out of the enemy king's and bishops' reach) or the piece's own frozen king (its side with no
///     castling right left and not standing where a castle leaves it beside its rook);
///   - twin bishops: two bishops of one side on one colour no longer fail it; the mating net leaves
///     out its second flight rule where they may hold both flights;
///   - the stalemate guard: a pawn the enemy king may take stays a wall if taking it always
///     stalemates its owner;
///   - the check seed: a king in a pawn's check starts its reach from the squares it can step to;
///   - the stuck mater: whatever the flagged side plays, the mater is left without a move;
///   - the forced step: a king in a pawn's check with one legal move, a step: the lock of the
///     position after it;
///   - the stalemated flagged side: a king and pawns that, whatever the mater (a king, pawns and
///     bishops) plays, is left without a legal move and out of check, now or after the one legal
///     move it has.
/// A possible en passant capture fails it at once. Sound, not complete: a structure it passes can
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
const int _rank3 = 0x0000000000FF0000;
const int _rank6 = 0x0000FF0000000000;
const int _rank8 = 0xFF00000000000000;
const int _dark = 0xAA55AA55AA55AA55; // the dark squares; a1 is dark
const int _maxPairs = 3; // the most open pairs the families are split on (3^3 = 27)

int _north(int s) => s << 8;
int _south(int s) => s >>> 8;
int _sideways(int s) => ((s << 1) & ~_fileA) | ((s >>> 1) & ~_fileH);

/// s and every square next to it
int _zone(int s) {
  final v = s | _north(s) | _south(s);
  return v | _sideways(v);
}

/// the squares next to s
int _steps(int s) => _zone(s) & ~s;

/// the squares diagonally next to s
int _diagonal(int s) => _sideways(_north(s) | _south(s));

/// the squares a knight on s goes to
int _knight(int s) {
  final one = _sideways(s);
  final two = ((s << 2) & ~(_fileA | (_fileA << 1))) | ((s >>> 2) & ~(_fileH | (_fileH >>> 1)));
  return _north(_north(one)) | _south(_south(one)) | _north(two) | _south(two);
}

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

/// Every square a king may reach from k through squares of m.
int _flood(int k, int m) {
  while (true) {
    final a = k | (_zone(k) & m);
    if (a == k) return k;
    k = a;
  }
}

/// What the lock detector reads from a position.
class Pieces {
  final int whitePawns, blackPawns;
  final int whiteKing, blackKing;
  final int whiteBishops, blackBishops;
  final int whiteKnights, blackKnights;
  final int whiteRooks, blackRooks;
  final int whiteQueens, blackQueens;
  final bool whiteToMove;

  /// the side to move can capture en passant
  final bool enPassant;

  /// White, Black has a castling right (its king and that rook in place)
  final bool whiteCastles, blackCastles;

  const Pieces({
    this.whitePawns = 0,
    this.blackPawns = 0,
    this.whiteKing = 0,
    this.blackKing = 0,
    this.whiteBishops = 0,
    this.blackBishops = 0,
    this.whiteKnights = 0,
    this.blackKnights = 0,
    this.whiteRooks = 0,
    this.blackRooks = 0,
    this.whiteQueens = 0,
    this.blackQueens = 0,
    this.whiteToMove = true,
    this.enPassant = false,
    this.whiteCastles = false,
    this.blackCastles = false,
  });
}

/// Where a family's kings' reaches, capture squares and bishops' reaches start.
class _Start {
  int wKing, bKing, wTake, bTake, wBish, bBish;
  _Start(this.wKing, this.bKing, this.wTake, this.bTake, this.wBish, this.bBish);
}

/// What one level leaves for the mating net (and for the families after it).
class _Sets extends _Start {
  final int wCone, bCone, wFixed, bFixed;
  _Sets(
    this.wCone,
    this.bCone,
    this.wFixed,
    this.bFixed,
    super.wKing,
    super.bKing,
    super.wTake,
    super.bTake,
    super.wBish,
    super.bBish,
  );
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
  // Has this side a castling right? One without its king and that rook in place does not count.
  bool castles(bool white) {
    final back = white ? _rank1 : _rank8;
    final king = sets[white ? 'K' : 'k']! & back;
    if (fields.length < 3 || fields[2] == '-' || king == 0) return false;
    final kf = _squareOf(king) % 8;
    final files = [for (final r in _squares(sets[white ? 'R' : 'r']! & back)) _squareOf(r) % 8];
    return fields[2].split('').where((c) => (c == c.toUpperCase()) == white).any((c) {
      final up = c.toUpperCase(), f = up.codeUnitAt(0) - 'A'.codeUnitAt(0);
      if (up == 'K') return files.any((f) => f > kf);
      if (up == 'Q') return files.any((f) => f < kf);
      return f != kf && files.contains(f);
    });
  }

  return Pieces(
    whitePawns: sets['P']!,
    blackPawns: sets['p']!,
    whiteKing: sets['K']!,
    blackKing: sets['k']!,
    whiteBishops: sets['B']!,
    blackBishops: sets['b']!,
    whiteKnights: sets['N']!,
    blackKnights: sets['n']!,
    whiteRooks: sets['R']!,
    blackRooks: sets['r']!,
    whiteQueens: sets['Q']!,
    blackQueens: sets['q']!,
    whiteToMove: whiteToMove,
    enPassant: enPassant,
    whiteCastles: castles(true),
    blackCastles: castles(false),
  );
}

/// The one-square sets of s.
Iterable<int> _squares(int s) sync* {
  for (; s != 0; s &= s - 1) {
    yield s & -s;
  }
}

/// The square of a one-square set.
int _squareOf(int b) => _count(b - 1);

/// Can White ([white] = true) or Black never be mated, by the lock detector?
bool cannotBeMated(Pieces p, bool white) => _locked(p, white) || _stalematedFlagged(p, white);

/// The lock: no series of legal moves opens the structure for the side asked about.
bool _locked(Pieces p, bool white) {
  final after = _forcedStep(p);
  if (after != null) return _locked(after, white);
  final wx = p.whiteKnights | p.whiteRooks | p.whiteQueens;
  final bx = p.blackKnights | p.blackRooks | p.blackQueens;
  if (wx | bx != 0) return _boxedLock(p, white, wx, bx);
  if (p.enPassant) return false;
  final gaps = _north(p.whitePawns) & _south(p.blackPawns) & ~(p.whitePawns | p.blackPawns);
  for (final frozen in _levels(p, 0, 0)) {
    if (gaps != 0) {
      final f = _families(p, gaps, frozen, white);
      if (f == _Family.lock) return true;
      // family A, the level with more walls, leaked: the level leaks too
      if (f == _Family.refuted) continue;
    }
    final s = _level(p, frozen, guard: true);
    if (s != null && !_netLeaks(p, s, white, 0)) return true;
  }
  return _materStuck(p, white);
}

/// The levels: both kings free (0), then each king frozen on its square (a wall for both sides)
/// when every square around it is held or attacked by a pawn (or holds one of its own pieces, wOwn
/// or bOwn, where boxed pieces are on the board).
List<int> _levels(Pieces p, int wOwn, int bOwn) {
  final held = p.whitePawns | p.blackPawns | _sideways(_north(p.whitePawns) | _south(p.blackPawns));
  return [
    0,
    if (_steps(p.whiteKing) & ~(held | wOwn) == 0) p.whiteKing,
    if (_steps(p.blackKing) & ~(held | bOwn) == 0) p.blackKing,
  ];
}

/// May this side's king hold a boxed piece's step square (when frozen)? Not with a castling right
/// left (a castling rook may stand beside its king, in Chess960, and castling moves it), and not
/// where a castle leaves it beside its rook (g1 with a rook on f1, c1 with one on d1; g8, f8, c8,
/// d8): a castle leaves the halfmove clock as it is, so the lock is not asked after one.
bool _kingWall(Pieces p, bool white) {
  final (king, rooks, castles, g, c) = white
      ? (p.whiteKing, p.whiteRooks, p.whiteCastles, 1 << 6, 1 << 2)
      : (p.blackKing, p.blackRooks, p.blackCastles, 1 << 62, 1 << 58);
  return !castles && rooks & (((king & g) >>> 1) | ((king & c) << 1)) == 0;
}

/// The still bishops among b: every diagonal neighbour held for good (held: fixed pawns and boxed
/// pieces of their colour) or by another still bishop, and out of the enemy king's and bishops'
/// reach. Such a bishop never moves and is never taken (a pawn taking it fails the bishop contact
/// test). The largest such set.
int _stillBishops(int b, int held, int reach) {
  var s = b & ~reach;
  while (true) {
    var n = 0;
    for (final q in _squares(s)) {
      if (_diagonal(q) & ~(held | s) == 0) n |= q;
    }
    if (n == s) return s;
    s = n;
  }
}

/// One level: the fixed point of the walls, the pawns that can never move, the kings' reaches, the
/// squares where each side may take a pawn, the pawns' cones and the bishops' reaches. Returns the
/// sets the mating net reads, or null when the structure leaks whichever side is asked about.
/// pawns: the white and black pawns (a family has a pair's pawn moved into its gap); v: walls for
/// both sides (the gaps of a family's pairs that stay); start: where the kings' reaches, capture
/// squares and bishops' reaches start (a family's); wx, bx, ws, bs: the boxed pieces' candidates and
/// their step squares; guard: the stalemate guard and the check seed (plain levels only).
_Sets? _level(
  Pieces p,
  int frozen, {
  (int, int)? pawns,
  int v = 0,
  _Start? start,
  int wx = 0,
  int bx = 0,
  int ws = 0,
  int bs = 0,
  bool guard = false,
}) {
  final (wp, bp) = pawns ?? (p.whitePawns, p.blackPawns);
  final wk = p.whiteKing, bk = p.blackKing;
  v |= frozen;
  final frozenWhite = frozen & wk != 0;
  final frozenBlack = !frozenWhite && frozen != 0;
  final nearFrozenBlack = frozenBlack ? _zone(bk) : 0;
  final nearFrozenWhite = frozenWhite ? _zone(wk) : 0;
  final (wSeed, bSeed) = guard && frozen == 0 ? _checkSeed(p) : (wk, bk);
  var wKing = start?.wKing ?? wSeed, bKing = start?.bKing ?? bSeed;
  var wTake = start?.wTake ?? wSeed, bTake = start?.bTake ?? bSeed;
  var wBish = start?.wBish ?? p.whiteBishops, bBish = start?.bBish ?? p.blackBishops;
  var wCone = wp, bCone = bp, wFixed = wp, bFixed = bp;
  var wGuard = guard ? _all : 0, bGuard = guard ? _all : 0; // nothing is taken yet
  while (true) {
    // Boxed: the pieces no enemy king or bishop reaches. Walls: pawns the other side can never
    // take (or whose capture stalemates their owner), the frozen king, the gaps, boxed pieces.
    final boxed = (wx & ~(bKing | bBish)) | (bx & ~(wKing | wBish));
    final wWall = (wp & ~(bTake & ~wGuard)) | v | boxed;
    final bWall = (bp & ~(wTake & ~bGuard)) | v | boxed;
    final nwFixed = wFixed & wWall & _south(bWall | wFixed);
    final nbFixed = bFixed & bWall & _north(wWall | bFixed);
    final nwCone = _fillNorth(wCone, ~bWall), nbCone = _fillSouth(bCone, ~wWall);
    // The kings: never onto a fixed pawn, a square it attacks, or next to the frozen king; with
    // boxed pieces on the board, never onto its own boxed pieces and still bishops either.
    final bHit = _sideways(_south(nbFixed)), wHit = _sideways(_north(nwFixed));
    var wStill = 0, bStill = 0;
    if (wx | bx != 0) {
      wStill = _stillBishops(p.whiteBishops, nwFixed | (wx & boxed), bKing | bBish);
      bStill = _stillBishops(p.blackBishops, nbFixed | (bx & boxed), wKing | wBish);
    }
    final nwKing = _flood(wKing, ~(nwFixed | bHit | nearFrozenBlack | (wx & boxed) | wStill));
    final nbKing = _flood(bKing, ~(nbFixed | wHit | nearFrozenWhite | (bx & boxed) | bStill));
    var nwBish = wBish, nbBish = bBish;
    final open = ~(nwFixed | nbFixed);
    while (true) {
      final a = nwBish | (_diagonal(nwBish) & open);
      final d = nbBish | (_diagonal(nbBish) & open);
      if (a == nwBish && d == nbBish) break;
      nwBish = a;
      nbBish = d;
    }
    // A side may take a pawn where its king goes, and on any square a pawn may walk into.
    var t = bTake | nbKing;
    final nbTake = t | _south(_fillSouth(t & ~bWall, ~bWall));
    t = wTake | nwKing;
    final nwTake = t | _north(_fillNorth(t & ~wWall, ~wWall));
    var nwGuard = wGuard, nbGuard = bGuard;
    if (guard) {
      final block = nwFixed | nbFixed;
      final wHasB = p.whiteBishops != 0, bHasB = p.blackBishops != 0;
      nwGuard = wHasB
          ? 0
          : _stalemateGuard(
              wp & nbTake & nwFixed,
              wp,
              nwFixed,
              nwKing,
              nwFixed | bHit,
              nbKing,
              bHasB,
              block,
            );
      nbGuard = bHasB
          ? 0
          : _stalemateGuard(
              bp & nwTake & nbFixed,
              bp,
              nbFixed,
              nbKing,
              nbFixed | wHit,
              nwKing,
              wHasB,
              block,
            );
    }
    final changed =
        nwCone != wCone ||
        nbCone != bCone ||
        nwFixed != wFixed ||
        nbFixed != bFixed ||
        nwKing != wKing ||
        nbKing != bKing ||
        nwBish != wBish ||
        nbBish != bBish ||
        nwTake != wTake ||
        nbTake != bTake ||
        nwGuard != wGuard ||
        nbGuard != bGuard;
    (wCone, bCone, wFixed, bFixed) = (nwCone, nbCone, nwFixed, nbFixed);
    (wKing, bKing, wBish, bBish) = (nwKing, nbKing, nwBish, nbBish);
    (wTake, bTake, wGuard, bGuard) = (nwTake, nbTake, nwGuard, nbGuard);
    if (!changed) break;
  }
  final boxed = (wx & ~(bKing | bBish)) | (bx & ~(wKing | wBish));
  if ((wCone & _rank8) | (bCone & _rank1) != 0) return null; // a pawn can promote
  if ((_north(_sideways(wCone)) & (bCone | bx)) | (_south(_sideways(bCone)) & wx) != 0) {
    return null; // a pawn can capture
  }
  if ((frozenWhite && wKing != wk) || (frozenBlack && bKing != bk)) {
    return null; // the frozen king can move
  }
  if ((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone) != 0) {
    return null; // a bishop meets a pawn's path
  }
  // A piece may step: a step square not held by a fixed pawn, a boxed piece or a still bishop of
  // its colour, or by its frozen king (where the king may be a wall).
  if (wx | bx != 0) {
    final wStill = _stillBishops(p.whiteBishops, wFixed | (wx & boxed), bKing | bBish);
    final bStill = _stillBishops(p.blackBishops, bFixed | (bx & boxed), wKing | wBish);
    final wKw = frozenWhite && _kingWall(p, true) ? wk : 0;
    final bKw = frozenBlack && _kingWall(p, false) ? bk : 0;
    if ((ws & ~(wFixed | (wx & boxed) | wStill | wKw)) |
            (bs & ~(bFixed | (bx & boxed) | bStill | bKw)) !=
        0) {
      return null; // a piece may step
    }
  }
  if (wGuard | bGuard != 0) {
    // A king that takes a guarded pawn ends the game: for the mating net, the kings' reaches again,
    // now stopping at the enemy's guarded pawns.
    wKing = _flood(wSeed, ~(wFixed | _sideways(_south(bFixed)) | nearFrozenBlack | (bp & bGuard)));
    bKing = _flood(bSeed, ~(bFixed | _sideways(_north(wFixed)) | nearFrozenWhite | (wp & wGuard)));
  }
  return _Sets(wCone, bCone, wFixed, bFixed, wKing, bKing, wTake, bTake, wBish, bBish);
}

/// The mating net: can the other side's pawns and bishops catch the king asked about? occ: squares
/// that stand occupied for good besides (the boxed pieces').
bool _netLeaks(Pieces p, _Sets s, bool white, int occ) {
  final int attack, reach, free, spare, twins;
  if (white) {
    attack = _diagonal(s.bBish) | _sideways(_south(s.bCone));
    reach = s.wKing;
    free =
        ~(s.wCone | occ | _zone(s.bKing) | attack); // never occupied, attacked or next to the mater
    spare = free & ~s.wBish; // ... nor reached by the king's own bishops
    twins = p.whiteBishops;
  } else {
    attack = _diagonal(s.wBish) | _sideways(_north(s.wCone));
    reach = s.bKing;
    free = ~(s.bCone | occ | _zone(s.wKing) | attack);
    spare = free & ~s.bBish;
    twins = p.blackBishops;
  }
  // A king next to a spare square, or with free squares beside it both ways, always has a flight.
  // The second rule counts on at most one of the king's own bishops on the colour of those two
  // squares (the colour opposite the king's): not on the king squares where it has two or more.
  final noPair =
      (_count(twins & _dark) > 1 ? ~_dark : 0) | (_count(twins & ~_dark) > 1 ? _dark : 0);
  final flight =
      _sideways(spare) |
      _north(spare) |
      _south(spare) |
      ((_north(free) | _south(free)) & _sideways(free) & ~noPair);
  return attack & reach & ~flight != 0;
}

/// The check seed: the side to move is in a pawn's check, so its king must step now, to a square it
/// can step to (not its own pawn, not a square an enemy pawn attacks, not next to the enemy king);
/// its reach starts there. Not when it has no such square (that may be a mate now), when one of its
/// pawns can take a checking pawn, or with a bishop on the board. The kings' starting sets.
(int, int) _checkSeed(Pieces p) {
  final wp = p.whitePawns, bp = p.blackPawns, wk = p.whiteKing, bk = p.blackKing;
  final white = p.whiteToMove;
  if (p.whiteBishops | p.blackBishops != 0) return (wk, bk);
  final k = white ? wk : bk, own = white ? wp : bp;
  final checkers = white ? _sideways(_north(k)) & bp : _sideways(_south(k)) & wp;
  if (checkers == 0) return (wk, bk);
  final attacked = white ? _sideways(_south(bp)) : _sideways(_north(wp));
  final to = _steps(k) & ~own & ~attacked & ~_steps(white ? bk : wk);
  final takers = _sideways(white ? _south(checkers) : _north(checkers)) & own;
  if (to == 0 || takers != 0) return (wk, bk);
  return white ? (to, bk) : (wk, to);
}

/// The stalemate guard: of the owner's fixed pawns `cand` (which the enemy king may take), those
/// whose capture always stalemates the owner. The owner must have nothing else that moves (every
/// other pawn fixed; no bishop, which the caller sees to). reach: where the owner's king may stand;
/// shut: squares it can never step to (own fixed pawns, squares the enemy's fixed pawns attack);
/// enemyKing: the enemy king's reach; block: squares a bishop's line never crosses.
int _stalemateGuard(
  int cand,
  int own,
  int ownFixed,
  int reach,
  int shut,
  int enemyKing,
  bool enemyBishops,
  int block,
) {
  if (own & ~ownFixed != 0) return 0;
  var guard = 0;
  for (final pawn in _squares(cand)) {
    final near = _steps(pawn);
    final from = near & enemyKing; // where the enemy king takes from
    final x = shut | near | pawn; // after the capture, the owner's king may not step there
    var held = true;
    // the owner's king, not defending the pawn
    for (final king in _squares(reach & ~(near | pawn))) {
      if (_steps(king) & ~x != 0 || // it has a square to step to
          enemyBishops && _rayMeets(king, block | pawn, from)) {
        held = false; // or the capture uncovers a check
        break;
      }
    }
    if (held) guard |= pawn;
  }
  return guard;
}

/// Does a diagonal line from the square `king`, stopped by `block`, meet a square of `o`?
bool _rayMeets(int king, int block, int o) {
  final sq = _squareOf(king), f0 = sq % 8, r0 = sq ~/ 8;
  for (final (df, dr) in _diagonals) {
    for (var f = f0 + df, r = r0 + dr; f >= 0 && f < 8 && r >= 0 && r < 8; f += df, r += dr) {
      final s = 1 << (8 * r + f);
      if (o & s != 0) return true;
      if (block & s != 0) break;
    }
  }
  return false;
}

/// What the families say: [lock] none of them leaks to the king asked about, [refuted] family A (no
/// pair's pawn has moved) does, [none] otherwise.
enum _Family { lock, refuted, none }

/// The families of the open pairs at one level.
_Family _families(Pieces p, int gaps, int frozen, bool white) {
  // per pair: the gap, the white pawn below it, the black pawn above it
  final pairs = [for (final gap in _squares(gaps)) (gap, _south(gap), _north(gap))];
  if (pairs.length > _maxPairs) return _Family.none;
  final sets = <_Sets>[];
  final last = const [1, 3, 9, 27][pairs.length];
  for (var f = 0; f < last; f++) {
    // Family f: digit i (base 3) says what pair i's pawns have done: 0 neither, 1 the white one
    // stepped into the gap, 2 the black one did. Its sets start from those of the family it is
    // reached from (the same with pair i's pawns in place), minus the gap.
    var wp = p.whitePawns, bp = p.blackPawns, v = 0;
    final start = f == 0
        ? _Start(p.whiteKing, p.blackKing, p.whiteKing, p.blackKing, p.whiteBishops, p.blackBishops)
        : _Start(0, 0, 0, 0, 0, 0);
    var stay = <(int, int)>[];
    var q = f, three = 1; // three: 3^i
    for (final (gap, w, b) in pairs) {
      final d = q % 3;
      if (d == 0) {
        v |= gap; // the gap stays: a wall for both sides' pawns
        stay.add((w, b));
      } else {
        if (d == 1) {
          wp = (wp & ~w) | gap;
        } else {
          bp = (bp & ~b) | gap;
        }
        final r = sets[f - d * three];
        start.wKing |= r.wKing & ~gap;
        start.bKing |= r.bKing & ~gap;
        start.wTake |= r.wTake;
        start.bTake |= r.bTake;
        start.wBish |= r.wBish & ~gap;
        start.bBish |= r.bBish & ~gap;
      }
      q ~/= 3;
      three *= 3;
    }
    final s = _level(p, frozen, pawns: (wp, bp), v: v, start: start);
    if (s == null) return f == 0 ? _Family.refuted : _Family.none;
    // The pairs that stay: both pawns must never move.
    for (final (w, b) in stay) {
      if ((w & ~s.wFixed) | (b & ~s.bFixed) != 0) return _Family.none;
    }
    if (_netLeaks(p, s, white, 0)) return f == 0 ? _Family.refuted : _Family.none;
    sets.add(s);
  }
  return _Family.lock;
}

/// With knights, rooks or queens on the board: every one of them must be boxed in by its own pawns
/// and pieces (bishops and the king among them: the level checks that they never move); then the
/// levels, with the boxed pieces as walls and no flight onto their squares.
bool _boxedLock(Pieces p, bool white, int wx, int bx) {
  final wOwn = p.whitePawns | wx | p.whiteBishops | (_kingWall(p, true) ? p.whiteKing : 0);
  final bOwn = p.blackPawns | bx | p.blackBishops | (_kingWall(p, false) ? p.blackKing : 0);
  final ws = _boxSteps(p.whiteKnights, p.whiteRooks | p.whiteQueens, p.whiteQueens);
  final bs = _boxSteps(p.blackKnights, p.blackRooks | p.blackQueens, p.blackQueens);
  if ((ws & ~wOwn) | (bs & ~bOwn) != 0 || p.enPassant) return false;
  for (final frozen in _levels(p, wx | p.whiteBishops, bx | p.blackBishops)) {
    final s = _level(p, frozen, wx: wx, bx: bx, ws: ws, bs: bs);
    if (s != null && !_netLeaks(p, s, white, wx | bx)) return true;
  }
  return false;
}

/// The step squares of one side's knights, rooks (and queens: o) and queens.
int _boxSteps(int knights, int o, int queens) =>
    _sideways(o) | _north(o) | _south(o) | _diagonal(queens) | _knight(knights);

/// Has the board a bishop, knight, rook or queen?
bool _hasPieces(Pieces p) =>
    p.whiteBishops |
        p.blackBishops |
        p.whiteKnights |
        p.blackKnights |
        p.whiteRooks |
        p.blackRooks |
        p.whiteQueens |
        p.blackQueens !=
    0;

/// The stuck mater: the flagged side is to move and, whatever it plays, the mater has no legal move
/// left (kings and pawns only): the game ends at the mater's turn.
bool _materStuck(Pieces p, bool white) {
  if (p.whiteToMove != white || p.enPassant || _hasPieces(p)) return false;
  final (fp, mp) = white ? (p.whitePawns, p.blackPawns) : (p.blackPawns, p.whitePawns);
  final (fk, mk) = white ? (p.whiteKing, p.blackKing) : (p.blackKing, p.whiteKing);
  final occ = fp | mp | fk | mk;
  final (fwd, back) = white
      ? (_north, _south)
      : (_south, _north); // the flagged side's ahead, behind
  // A mater's pawn with an empty square ahead is never stuck; then only a stalemate now is left to
  // find, which a flagged pawn's push rules out.
  if (back(mp) & ~occ != 0 && fwd(fp) & ~occ != 0) return false;
  final fAttack = _sideways(fwd(fp)), mAttack = _sideways(back(mp));
  if (fAttack & (mp | mk) != 0) return false; // 1. the flagged side has no capture
  final single = fwd(fp) & ~occ;
  final twice = fwd(single & (white ? _rank3 : _rank6)) & ~occ; // a double step
  final pushes = single | twice;
  final near = _steps(mk);
  final kingTo = _steps(fk) & ~fp & ~mAttack & ~near; // the flagged king's steps now
  final inCheck = fk & mAttack != 0;
  if (inCheck && kingTo == 0) return false; // mated now
  final stays = pushes != 0 && !inCheck; // a pawn may move instead of the king
  if (kingTo == 0 && !stays) return true; // no move, no check: stalemate now
  // The squares next to every square the flagged king may stand on after its move.
  var cover = stays ? _steps(fk) : _all;
  for (final k in _squares(kingTo)) {
    cover &= _steps(k);
  }
  // 2. the mater's pawns are blocked by men that stay, and attack no flagged pawn
  final blockers = fp | mp | mk | (kingTo != 0 ? 0 : fk);
  if ((back(mp) & ~blockers) | (mAttack & fp) != 0) return false;
  // 3. every square next to the mater's king: its own pawn, attacked by a flagged pawn that cannot
  //    move now, or next to the flagged king wherever it goes
  final still = fp & back(fwd(fp) & occ);
  if (near & ~(mp | _sideways(fwd(still)) | cover) != 0) return false;
  // 4. no push lands where a mater's pawn attacks or next to its king, nor lets it take en passant
  return (pushes & (mAttack | near)) | (twice & _sideways(mp)) == 0;
}

/// The forced step: the side to move is in a pawn's check, with kings and pawns only, and its one
/// legal move is a step of its king. The position after it, or null.
Pieces? _forcedStep(Pieces p) {
  if (p.enPassant || _hasPieces(p)) return null;
  final white = p.whiteToMove;
  final (k, ek) = white ? (p.whiteKing, p.blackKing) : (p.blackKing, p.whiteKing);
  final (own, enemy) = white ? (p.whitePawns, p.blackPawns) : (p.blackPawns, p.whitePawns);
  final checkers = _sideways(white ? _north(k) : _south(k)) & enemy;
  if (checkers == 0) return null;
  final attacked = _sideways(white ? _south(enemy) : _north(enemy));
  final to = _steps(k) & ~own & ~attacked & ~_steps(ek);
  if (_count(to) != 1) return null;
  // a pawn may take instead
  if (_sideways(white ? _south(checkers) : _north(checkers)) & own != 0) return null;
  return Pieces(
    whitePawns: white ? p.whitePawns : p.whitePawns & ~to,
    blackPawns: white ? p.blackPawns & ~to : p.blackPawns,
    whiteKing: white ? to : p.whiteKing,
    blackKing: white ? p.blackKing : to,
    whiteToMove: !white,
    whiteCastles: p.whiteCastles,
    blackCastles: p.blackCastles,
  );
}

// --- The stalemated flagged side -----------------------------------------------------------------
// Men as a list of 12 sets: White's pawns, knights, bishops, rooks, queens and king, then Black's.
const _diagonals = [(1, 1), (-1, 1), (1, -1), (-1, -1)];
const _lines = [(1, 0), (-1, 0), (0, 1), (0, -1)];

/// A move: from, to, kind, kind after it, a pawn taken en passant, the square a double step passes.
typedef _Move = (int, int, int, int, int, int);

/// The squares from the square s in the direction (df, dr), up to the first man (included).
int _ray(int s, int df, int dr, int occ) {
  final sq = _squareOf(s);
  var out = 0;
  for (
    var f = sq % 8 + df, r = sq ~/ 8 + dr;
    f >= 0 && f < 8 && r >= 0 && r < 8;
    f += df, r += dr
  ) {
    final t = 1 << (8 * r + f);
    out |= t;
    if (occ & t != 0) break;
  }
  return out;
}

/// The squares from each square of s in each of the directions, up to the first man (included).
int _rays(int s, List<(int, int)> directions, int occ) {
  var a = 0;
  for (final b in _squares(s)) {
    for (final (df, dr) in directions) {
      a |= _ray(b, df, dr, occ);
    }
  }
  return a;
}

/// Every man of side (0 White, 1 Black).
int _men(List<int> m, int side) => m.sublist(6 * side, 6 * side + 6).reduce((a, b) => a | b);

/// Every square the men of side attack, the board occupied as occ.
int _attacks(List<int> m, int side, int occ) {
  final b = 6 * side;
  return _sideways(side == 0 ? _north(m[b]) : _south(m[b])) |
      _knight(m[b + 1]) |
      _steps(m[b + 5]) |
      _rays(m[b + 2] | m[b + 4], _diagonals, occ) |
      _rays(m[b + 3] | m[b + 4], _lines, occ);
}

/// The legal moves of side, to move, which has a king, pawns and bishops only, the kinds 0 to 5
/// (pawn, knight, bishop, rook, queen, king); a promotion is four moves. ep: the square behind the
/// other side's double step (0: none).
List<_Move> _legalMoves(List<int> m, int side, int ep) {
  final b = 6 * side, o = 6 * (1 - side);
  final own = _men(m, side), occ = _men(m, 0) | _men(m, 1), k = m[b + 5];
  final them = _men(m, 1 - side) & ~m[o + 5];
  final fwd = side == 0 ? _north : _south;
  final moves = <_Move>[
    for (final t in _squares(_steps(k) & ~own & ~_attacks(m, 1 - side, occ & ~k)))
      (k, t, 5, 5, 0, 0),
  ];
  // checks on the king, and the men pinned to it (each may move along its line only)
  var checkers = (_sideways(fwd(k)) & m[o]) | (_knight(k) & m[o + 1]), block = _all;
  final pins = <int, int>{};
  for (final (directions, sliders) in [
    (_diagonals, m[o + 2] | m[o + 4]),
    (_lines, m[o + 3] | m[o + 4]),
  ]) {
    for (final (df, dr) in directions) {
      final r = _ray(k, df, dr, occ), first = r & occ;
      if (first & sliders != 0) {
        checkers |= first;
        block = r;
      } else if (first & own != 0) {
        final beyond = _ray(first, df, dr, occ);
        if (beyond & occ & sliders != 0) pins[first] = r | beyond;
      }
    }
  }
  if (_count(checkers) >= 2) return moves;
  final evade = checkers == 0
      ? _all
      : block != _all
      ? block
      : checkers;
  for (final s in _squares(m[b + 2])) {
    final to = _rays(s, _diagonals, occ) & ~own & ~m[o + 5] & evade & (pins[s] ?? _all);
    moves.addAll([for (final t in _squares(to)) (s, t, 2, 2, 0, 0)]);
  }
  for (final s in _squares(m[b])) {
    final line = pins[s] ?? _all;
    final one = fwd(s) & ~occ, hit = _sideways(fwd(s));
    final two = fwd(one & (side == 0 ? _rank3 : _rank6)) & ~occ;
    for (final t in _squares((one | (hit & them)) & evade & line)) {
      for (final now in t & (_rank1 | _rank8) != 0 ? const [4, 3, 2, 1] : const [0]) {
        moves.add((s, t, 0, now, 0, 0));
      }
    }
    if (two & evade & line != 0) moves.add((s, two, 0, 0, 0, one));
    final e = hit & ep & line;
    if (e != 0) {
      final victim = side == 0 ? _south(e) : _north(e);
      if (checkers == 0 || (checkers & victim) | (e & evade) != 0) {
        moves.add((s, e, 0, 0, victim, 0));
      }
    }
  }
  return moves;
}

/// The men after side plays move.
List<int> _play(List<int> m, int side, _Move move) {
  final (s, t, kind, now, victim, _) = move;
  final r = [...m], o = 6 * (1 - side);
  for (var i = o; i < o + 6; i++) {
    r[i] &= ~(t | victim);
  }
  r[6 * side + kind] &= ~s;
  r[6 * side + now] |= t;
  return r;
}

/// Has side, to move, no legal move, its king in no check?
bool _stalemated(List<int> m, int side, int ep) =>
    _attacks(m, 1 - side, _men(m, 0) | _men(m, 1)) & m[6 * side + 5] == 0 &&
    _legalMoves(m, side, ep).isEmpty;

/// The stalemated flagged side: a king and pawns that, whatever the mater (a king, pawns and
/// bishops) plays, is left without a legal move and out of check, a stalemate. With the mater to
/// move: it has a legal move, and each one does that. With the flagged side to move: it has
/// exactly one legal move (a promotion is four), after which every move of the mater's, if it has
/// any, does that (with none, that one move ended the game). Not with an en passant right.
bool _stalematedFlagged(Pieces p, bool white) {
  final m = [
    ...[p.whitePawns, p.whiteKnights, p.whiteBishops, p.whiteRooks, p.whiteQueens, p.whiteKing],
    ...[p.blackPawns, p.blackKnights, p.blackBishops, p.blackRooks, p.blackQueens, p.blackKing],
  ];
  final f = white ? 0 : 1, b = 6 * f, o = 6 * (1 - f);
  // no game reaches a board without a king, or with the two side by side
  if (m[5] == 0 || m[11] == 0 || _steps(m[5]) & m[11] != 0) return false;
  if (p.enPassant || m[b + 1] | m[b + 2] | m[b + 3] | m[b + 4] != 0) return false;
  if (m[o + 1] | m[o + 3] | m[o + 4] != 0) return false;
  if (p.whiteToMove != white) {
    final moves = _legalMoves(m, 1 - f, 0);
    return moves.isNotEmpty && moves.every((v) => _stalemated(_play(m, 1 - f, v), f, v.$6));
  }
  final moves = _legalMoves(m, f, 0);
  if (moves.length != 1) return false;
  final q = _play(m, f, moves[0]);
  return _legalMoves(q, 1 - f, moves[0].$6).every((v) => _stalemated(_play(q, 1 - f, v), f, v.$6));
}
