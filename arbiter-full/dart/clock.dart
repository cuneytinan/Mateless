/// Mateless's clock bound, in its simplest form.
///
/// Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
/// Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
/// how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
/// first, and the search (arbiter.dart) need not look at that position's moves.
///
/// The answer is a lower bound: it never says "too late" of something that can come in time. Every
/// man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
///
///   a mate       on some square the king can walk to, one man checks it and the men of the other side
///                together cover every flight the pawns leave open, or a man of its own stands
///                there. Each of them walks to the square it covers its share from.
///   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
///   a pawn move  at once, or once the man in front of the pawn has stepped aside.
///
/// The two sides move in turns and either may wait, so the plies follow from the moves each side
/// needs.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
library;

import 'dart:math';

/// The clock bound for one side, on boards with these pawns and these men.
class Clock {
  static const _far = 99; // the moves to a square a man never reaches
  static const _exactMen = 4; // with more men than this, the cover of a net is counted roughly

  static const _knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)];
  static const _rookSteps = [(1, 0), (0, 1), (-1, 0), (0, -1)];
  static const _bishopSteps = [(1, 1), (-1, 1), (-1, -1), (1, -1)];
  static const _kingSteps = [..._rookSteps, ..._bishopSteps];

  final bool _white; // the side asked about
  final String _pawns; // the board with nothing but its pawns
  final _guarded = {true: <int>{}, false: <int>{}}; // the squares White's pawns attack (true), and Black's
  final _counts = <String>{}; // the men whose capture may leave a mate possible
  final _distances = <_Man, List<int>>{}; // what is worked out once, when asked
  final _helps = <(_Man, int), List<_Help>>{};

  /// The bound for the side asked about, White ([white] = true) or Black. [board]: 64 letters, a1
  /// first, '.' for an empty square.
  Clock(String board, bool white) : _white = white, _pawns = board.replaceAll(RegExp('[^Pp]'), '.') {
    for (var sq = 0; sq < 64; sq++) {
      if (_pawns[sq] == '.') continue;
      final isWhite = _pawns[sq] == 'P';
      for (final df in [-1, 1]) {
        final to = _step(sq, df, isWhite ? 1 : -1);
        if (to != null) _guarded[isWhite]!.add(to);
      }
    }
    for (final man in 'PNBRQpnbrq'.split('')) {
      if (board.contains(man) && _leavesAMate(board.replaceFirst(man, ''))) _counts.add(man);
    }
  }

  /// A capture does not count when it leaves the other side a bare king, or one knight or bishop
  /// against a bare king. [men]: those left after it.
  bool _leavesAMate(String men) {
    final left = men.replaceAll(RegExp('[.Kk]'), '').split('');
    final others = left.where((man) => !_isOwn(man, _white)).toList();
    return others.length > 1 || (others.length == 1 && !('NBnb'.contains(others[0]) && left.length == 1));
  }

  static bool _isWhite(String man) => 'PNBRQK'.contains(man);
  static bool _isOwn(String man, bool white) => (white ? 'PNBRQK' : 'pnbrqk').contains(man);

  /// The square a step away, or null off the board.
  static int? _step(int sq, int df, int dr) {
    final file = sq % 8 + df, rank = sq ~/ 8 + dr;
    return file >= 0 && file < 8 && rank >= 0 && rank < 8 ? 8 * rank + file : null;
  }

  static List<int> _beside(int sq) =>
      [for (final (df, dr) in _kingSteps) _step(sq, df, dr)].nonNulls.toList();

  /// The squares a man attacks: up to the first pawn, which it attacks too.
  Set<int> _attacks(String man, int from) {
    final kind = man.toLowerCase(), once = kind == 'n' || kind == 'k';
    final steps = switch (kind) {
      'n' => _knightSteps,
      'r' => _rookSteps,
      'b' => _bishopSteps,
      _ => _kingSteps,
    };
    final squares = <int>{};
    for (final (df, dr) in steps) {
      for (var to = _step(from, df, dr); to != null; to = _step(to, df, dr)) {
        squares.add(to);
        if (once || _pawns[to] != '.') break;
      }
    }
    return squares;
  }

  /// The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
  /// attacks.
  List<int> _distancesOf(_Man man) => _distances.putIfAbsent(man, () {
    final isKing = 'Kk'.contains(man.letter), enemy = _guarded[!_isWhite(man.letter)]!;
    final d = List.filled(64, _far), queue = [man.square];
    d[man.square] = 0;
    for (var i = 0; i < queue.length; i++) {
      for (final to in _attacks(man.letter, queue[i])) {
        if (_pawns[to] != '.' || d[to] != _far || (isKing && enemy.contains(to))) continue;
        d[to] = d[queue[i]] + 1;
        queue.add(to);
      }
    }
    return d;
  });

  /// The plies until one side has made [moves] moves, the last of them ending the line, and the other
  /// side [others] before it; [first]: the side that ends the line is to move.
  static int _line(int moves, int others, bool first) =>
      first ? max(moves, others + 1) * 2 - 1 : max(moves, others) * 2;

  /// Could a mate of the side asked about, a capture or a pawn move come within [plies] plies of this
  /// board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
  /// passant capture stands near the move rule: the pawn has just moved.)
  bool inTime(String board, bool whiteToMove, int plies) {
    final men = <_Man>[
      for (var sq = 0; sq < 64; sq++)
        if (!'.Pp'.contains(board[sq])) (letter: board[sq], square: sq),
    ];
    return _exitInTime(board, men, whiteToMove, plies) || _mateInTime(men, whiteToMove, plies);
  }

  // ---- A capture or a pawn move ----

  bool _exitInTime(String board, List<_Man> men, bool whiteToMove, int plies) {
    for (var sq = 0; sq < 64; sq++) {
      final man = board[sq];
      if ('.Kk'.contains(man)) continue;
      final byWhite = !_isWhite(man),
          first = whiteToMove == byWhite; // the side that takes it, and whether it is to move
      final takers = men.where((taker) => _isOwn(taker.letter, byWhite));
      if ('Pp'.contains(man)) {
        final up = byWhite ? -1 : 1, ahead = sq + 8 * up;
        if (_pawns[ahead] == '.' && (first || board[ahead] != '.' ? 2 : 1) <= plies)
          return true; // it advances
        for (final df in [-1, 1]) {
          // it takes a pawn
          final to = _step(sq, df, up);
          if (to == null || !_isOwn(_pawns[to], byWhite) || !_counts.contains(_pawns[to])) continue;
          if ((first ? 2 : 1) <= plies) return true;
        }
        if (!_counts.contains(man)) continue;
        for (final taker in takers) {
          // a man takes it
          for (final (to, moves) in _distancesOf(taker).indexed) {
            if (moves == _far || _line(moves + 1, 0, first) > plies) continue;
            if (_attacks(taker.letter, to).contains(sq)) return true;
          }
        }
      } else if (_counts.contains(man)) {
        final own = _distancesOf((letter: man, square: sq));
        for (final taker in takers) {
          // a man takes it, on the way or on its square
          for (final (to, moves) in _distancesOf(taker).indexed) {
            if (to == taker.square || moves == _far || own[to] == _far) continue;
            if (_line(moves, own[to], first) <= plies) return true;
          }
        }
        // a pawn takes it
        if (_guarded[byWhite]!.any((to) => own[to] != _far && _line(1, own[to], first) <= plies)) return true;
      }
    }
    return false;
  }

  // ---- A mate ----

  /// The squares of the net round a king on [k]: k itself, then the flights the pawns leave open.
  List<int> _net(int k) => [
    k,
    ..._beside(k).where((to) => !_isOwn(_pawns[to], _white) && !_guarded[!_white]!.contains(to)),
  ];

  /// The ways a man can help in the net round a king on [k], the fewest moves first; a way that covers
  /// nothing more than one before it is left out. A king covers nothing from beside the other king, so
  /// it never gives the check.
  List<_Help> _helpsOf(_Man man, int k) => _helps.putIfAbsent((man, k), () {
    final squares = _net(k), d = _distancesOf(man);
    final closed = {k, if ('Kk'.contains(man.letter)) ..._beside(k)};
    final places = [
      for (var to = 0; to < 64; to++)
        if (d[to] != _far && !closed.contains(to)) to,
    ];
    places.sort((a, b) => 64 * (d[a] - d[b]) + a - b);
    final ways = <_Help>[];
    for (final to in places) {
      final attacked = _attacks(man.letter, to);
      var covers = 0;
      for (final (i, sq) in squares.indexed) {
        if (attacked.contains(sq)) covers |= 1 << i;
      }
      if (covers != 0 && ways.every((way) => covers & ~way.covers != 0))
        ways.add((moves: d[to], covers: covers));
    }
    return ways;
  });

  /// Can the men from number [from] on cover the squares [need] of the net round a king on [k] in so
  /// many moves in all? With more than _exactMen men: can each square alone be covered by one of them?
  bool _covered(List<_Man> men, int from, int k, int need, int moves) {
    if (need == 0) return true;
    if (men.length > _exactMen) {
      final ways = men.expand((man) => _helpsOf(man, k)).where((way) => way.moves <= moves);
      return need & ~ways.fold(0, (bits, way) => bits | way.covers) == 0;
    }
    if (from == men.length) return false;
    return _covered(men, from + 1, k, need, moves) || // without the first man
        _helpsOf(men[from], k).any(
          (way) =>
              way.moves <= moves &&
              way.covers & need != 0 &&
              _covered(men, from + 1, k, need & ~way.covers, moves - way.moves),
        );
  }

  /// Can the net round a king on [k] close, [need] still open: men of the king's own side ([own], from
  /// number [from] on) may each stand on a flight, with [kingMoves] moves left between them and the
  /// king; the other side has [moves].
  bool _closes(List<_Man> men, List<_Man> own, int from, int k, int need, int kingMoves, int moves) {
    if (from == own.length) return _covered(men, 0, k, need, moves);
    if (_closes(men, own, from + 1, k, need, kingMoves, moves)) return true;
    final d = _distancesOf(own[from]);
    return _net(k).indexed.skip(1).any((flight) {
      final (i, sq) = flight;
      return need >> i & 1 != 0 &&
          d[sq] <= kingMoves &&
          _closes(men, own, from + 1, k, need & ~(1 << i), kingMoves - d[sq], moves);
    });
  }

  bool _mateInTime(List<_Man> men, bool whiteToMove, int plies) {
    final first = whiteToMove != _white; // the side that mates is to move
    final moves = first ? (plies + 1) ~/ 2 : plies ~/ 2; // the moves it has
    final kingMoves = first ? moves - 1 : moves; // and the other side
    if (moves < 1) return false;
    final others = men.where((man) => !_isOwn(man.letter, _white)).toList();
    final own = men.where((man) => _isOwn(man.letter, _white) && !'Kk'.contains(man.letter)).toList();
    final d = _distancesOf(men.firstWhere((man) => man.letter == (_white ? 'K' : 'k')));
    for (var k = 0; k < 64; k++) {
      if (d[k] > kingMoves || _guarded[!_white]!.contains(k)) continue;
      if (_closes(others, own, 0, k, (1 << _net(k).length) - 1, kingMoves - d[k], moves)) return true;
    }
    return false;
  }
}

/// A man on a square.
typedef _Man = ({String letter, int square});

/// A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of
/// the net).
typedef _Help = ({int moves, int covers});
