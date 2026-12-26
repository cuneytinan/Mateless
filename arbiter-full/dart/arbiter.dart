/// Mateless's arbiter, full version, in its simplest form.
///
/// Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
/// resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
/// when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
/// answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
///
///   1. the material test   the other side has too little material to mate at all;
///   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
///                          side runs into a stalemate whatever is played (lock.dart);
///   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
///                          played in all, in a stalemate or in a position that a rung above proves.
///   When the search ends without having met a mate:
///   4. the stuck mater     whatever the side plays, the other side has no legal move;
///   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
///   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
///                          can come before it does (clock.dart).
///
/// Sound, not complete: what it proves is certain. What it does not prove stays open: the search
/// met a mate (then the side can be mated), or it reached its last ply or its budget (then the
/// answer is unknown, and the side's opponent is taken to be able to mate).
///
/// A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
/// since every later position is reached from this one by legal moves. The game also counts
/// repetitions and ends at the move rule and the repetition rule.
///
/// Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
/// kept from one search to the next. This version leaves all of that out. The answers are the same,
/// and so are the numbers of moves the searches play.
///
/// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
library;

import 'dart:math';

import 'clock.dart';
import 'lock.dart' as lock;

/// A position.
class Position {
  final String board; // the FEN letter of the man on each square, '.' when empty
  final bool whiteToMove;
  final List<int?> rooks; // the rooks that may still castle: White's king side and queen side, then Black's
  final int? enPassant; // the en passant square, only while a legal capture onto it exists
  final int halfmove; // plies since the last capture or pawn move

  const Position(this.board, this.whiteToMove, this.rooks, this.enPassant, this.halfmove);

  /// Two positions are the same when their keys are: the halfmove clock does not count.
  String get _key => '$board $whiteToMove $rooks $enPassant';
}

/// A move. Castling is the king's move onto its own rook.
class Move {
  final int from, to;
  final String? promotion; // 'q', 'r', 'b' or 'n'

  const Move(this.from, this.to, [this.promotion]);

  @override
  bool operator ==(Object other) =>
      other is Move && other.from == from && other.to == to && other.promotion == promotion;

  @override
  int get hashCode => Object.hash(from, to, promotion);
}

/// What a proof rests on, or why there is none.
enum Reason {
  // proven: by the material test, the lock detector, the Domino search, the stuck mater, the deep
  // search, the rules
  material,
  lock,
  domino,
  stuck,
  deep,
  rules,
  // not proven: the search met a mate, its last ply, or ran out of nodes
  mate,
  horizon,
  budget,
}

/// An answer.
class Proof {
  final bool proven; // the side can never be mated
  final Reason reason;
  final int nodes; // the moves the searches played

  const Proof(this.proven, this.reason, this.nodes);
}

/// How a game stands.
enum Result {
  ongoing('ongoing'),
  whiteMates('white checkmates'),
  blackMates('black checkmates'),
  stalemate('stalemate'),
  seventyFiveMoves('75-move rule'),
  fivefold('fivefold repetition'),
  deadPosition('dead position'),
  whiteOnTime('white wins on time'),
  blackOnTime('black wins on time'),
  whiteByResignation('white wins by resignation'),
  blackByResignation('black wins by resignation'),
  drawOnTime('draw on time'),
  drawOnResignation('draw on resignation'),
  fiftyMoves('50-move rule'),
  threefold('threefold repetition');

  final String words;
  const Result(this.words);
}

const _dominoPlies = 3;
const _dominoNodes = 10;
const _deepPlies = 9;
const _deepNodes = 5000;
const _rulePlies = 40; // the move rule is asked about from so many plies before it on
const _ruleNodes = 200000;

const _knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)];
const _rookSteps = [(1, 0), (0, 1), (-1, 0), (0, -1)];
const _bishopSteps = [(1, 1), (-1, 1), (-1, -1), (1, -1)];
const _kingSteps = [..._rookSteps, ..._bishopSteps];

/// The steps of a piece; a rook, a bishop and a queen repeat theirs.
List<(int, int)> _steps(String kind) => switch (kind) {
  'n' => _knightSteps,
  'r' => _rookSteps,
  'b' => _bishopSteps,
  _ => _kingSteps,
};

// ---- The board ----

bool _isOwn(String man, bool white) => (white ? 'PNBRQK' : 'pnbrqk').contains(man);
String _manOf(String kind, bool white) => white ? kind.toUpperCase() : kind; // White's 'n' is 'N'

/// The man on a file and rank: '.' when the square is empty, ' ' off the board.
String _at(String board, int file, int rank) =>
    file >= 0 && file < 8 && rank >= 0 && rank < 8 ? board[8 * rank + file] : ' ';

int _count(String board, String man) => man.allMatches(board).length;

/// The men on dark squares only; a1 is dark.
int _countOnDark(String board, String man) {
  var n = 0;
  for (var sq = 0; sq < 64; sq++) {
    if (board[sq] == man && (sq % 8 + sq ~/ 8) % 2 == 0) n++;
  }
  return n;
}

/// Does a man of White (byWhite = true) or Black attack the square?
bool _attacked(String board, int sq, bool byWhite) {
  final file = sq % 8, rank = sq ~/ 8;
  final behind = byWhite ? rank - 1 : rank + 1; // a white pawn attacks from one rank below
  final pawn = _manOf('p', byWhite), knight = _manOf('n', byWhite);
  final king = _manOf('k', byWhite), queen = _manOf('q', byWhite);
  if (_at(board, file - 1, behind) == pawn || _at(board, file + 1, behind) == pawn) return true;
  for (final (df, dr) in _knightSteps) {
    if (_at(board, file + df, rank + dr) == knight) return true;
  }
  for (final (df, dr) in _kingSteps) {
    var f = file + df, r = rank + dr;
    if (_at(board, f, r) == king) return true;
    while (_at(board, f, r) == '.') {
      f += df;
      r += dr;
    }
    final man = _at(board, f, r);
    if (man == queen || man == _manOf(df != 0 && dr != 0 ? 'b' : 'r', byWhite)) return true;
  }
  return false;
}

bool _inCheck(String board, bool white) => _attacked(board, board.indexOf(_manOf('k', white)), !white);

// ---- Moves ----

/// The squares the man on [from] may move to, before asking whether its king is then in check, from
/// a1 to h8.
List<int> _targets(Position p, int from) {
  final board = p.board, white = p.whiteToMove;
  final file = from % 8, rank = from ~/ 8, kind = board[from].toLowerCase();
  final squares = <int>[];
  if (kind == 'p') {
    final up = white ? 1 : -1;
    if (_at(board, file, rank + up) == '.') {
      squares.add(from + 8 * up);
      if (rank == (white ? 1 : 6) && _at(board, file, rank + 2 * up) == '.') squares.add(from + 16 * up);
    }
    for (final df in [-1, 1]) {
      final man = _at(board, file + df, rank + up), to = from + 8 * up + df;
      if (_isOwn(man, !white) || (man == '.' && to == p.enPassant)) squares.add(to);
    }
  } else {
    for (final (df, dr) in _steps(kind)) {
      var f = file + df, r = rank + dr;
      while (kind != 'n' && kind != 'k' && _at(board, f, r) == '.') {
        squares.add(8 * r + f);
        f += df;
        r += dr;
      }
      final man = _at(board, f, r);
      if (man == '.' || _isOwn(man, !white)) squares.add(8 * r + f);
    }
    if (kind == 'k') squares.addAll(p.rooks.sublist(white ? 0 : 2, white ? 2 : 4).whereType<int>());
  }
  return squares..sort();
}

bool _isCastling(Position p, Move m) =>
    p.board[m.from].toLowerCase() == 'k' && _isOwn(p.board[m.to], p.whiteToMove);

/// The board after a move.
String _moveMen(Position p, Move m) {
  final board = p.board.split('');
  final man = board[m.from], first = m.from - m.from % 8;
  if (_isCastling(p, m)) {
    final rook = board[m.to], kingSide = m.to > m.from;
    board[m.from] = board[m.to] = '.';
    board[first + (kingSide ? 6 : 2)] = man;
    board[first + (kingSide ? 5 : 3)] = rook;
    return board.join();
  }
  if (man.toLowerCase() == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.') {
    board[first + m.to % 8] = '.'; // the pawn taken en passant
  }
  final promotion = m.promotion;
  board[m.from] = '.';
  board[m.to] = promotion != null ? _manOf(promotion, p.whiteToMove) : man;
  return board.join();
}

/// May the king castle with the rook on [rook]? Between the squares the two leave and reach nothing
/// else may stand, and the king may not start, pass or land on an attacked square.
bool _mayCastle(Position p, int king, int rook) {
  final first = king - king % 8;
  final kingTo = first + (rook > king ? 6 : 2), rookTo = first + (rook > king ? 5 : 3);
  for (var sq = first; sq < first + 8; sq++) {
    final kingPath = sq >= min(king, kingTo) && sq <= max(king, kingTo);
    final rookPath = sq >= min(rook, rookTo) && sq <= max(rook, rookTo);
    if ((kingPath || rookPath) && p.board[sq] != '.' && sq != king && sq != rook) return false;
    if (kingPath && _attacked(p.board, sq, !p.whiteToMove)) return false;
  }
  return true;
}

bool _isLegal(Position p, Move m) {
  if (_isCastling(p, m) && !_mayCastle(p, m.from, m.to)) return false;
  return !_inCheck(_moveMen(p, m), p.whiteToMove);
}

/// The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. They
/// are found one by one, as they are asked for.
Iterable<Move> legalMoves(Position p) sync* {
  for (var from = 0; from < 64; from++) {
    if (!_isOwn(p.board[from], p.whiteToMove)) continue;
    for (final to in _targets(p, from)) {
      if (!_isLegal(p, Move(from, to))) continue;
      if (p.board[from].toLowerCase() == 'p' && (to < 8 || to >= 56)) {
        for (final promotion in ['q', 'r', 'b', 'n']) {
          yield Move(from, to, promotion);
        }
      } else {
        yield Move(from, to);
      }
    }
  }
}

/// Can the side to move legally capture onto the en passant square?
bool _canCaptureEnPassant(Position p, int square) {
  final file = square % 8, rank = p.whiteToMove ? 4 : 3; // the rank its pawns capture from
  return [-1, 1].any(
    (df) =>
        _at(p.board, file + df, rank) == _manOf('p', p.whiteToMove) &&
        _isLegal(p, Move(8 * rank + file + df, square)),
  );
}

/// The position after a legal move.
Position afterMove(Position p, Move m) {
  final kind = p.board[m.from].toLowerCase();
  final capture = p.board[m.to] != '.' && !_isCastling(p, m);
  // A castling right goes when its king moves, or its rook moves or is taken.
  final rooks = [...p.rooks];
  for (var i = 0; i < 4; i++) {
    final kingMoved = kind == 'k' && (i < 2) == p.whiteToMove;
    if (kingMoved || rooks[i] == m.from || rooks[i] == m.to) rooks[i] = null;
  }
  final halfmove = kind == 'p' || capture ? 0 : p.halfmove + 1;
  final q = Position(_moveMen(p, m), !p.whiteToMove, rooks, null, halfmove);
  final passed = (m.from + m.to) ~/ 2;
  final twoSquares = kind == 'p' && (m.to - m.from).abs() == 16;
  return twoSquares && _canCaptureEnPassant(q, passed)
      ? Position(q.board, q.whiteToMove, rooks, passed, 0)
      : q;
}

/// The number of lines of [depth] legal moves.
int perft(Position p, int depth) {
  if (depth == 0) return 1;
  if (depth == 1) return legalMoves(p).length;
  return legalMoves(p).fold(0, (total, m) => total + perft(afterMove(p, m), depth - 1));
}

// ---- Reading a FEN ----

bool _allIn(String field, String allowed) => field.split('').every(allowed.contains);

/// A field that must be a number or "-": its value (at most 9999), 0 for "-".
int _number(String field) {
  if (field == '-') return 0;
  if (!_allIn(field, '0123456789')) throw const FormatException('syntax');
  return field.codeUnits.fold(0, (n, digit) => min(10 * n + digit - 48, 9999));
}

/// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
/// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
/// stands on another file than the rights before it have given: both colours start alike.
List<int?> _readCastling(String field, String board) {
  final rooks = <int?>[null, null, null, null];
  int? kingFile;
  final rookFiles = <int?>[null, null]; // king side, queen side
  for (final c in field.replaceAll('-', '').split('')) {
    final letter = c.toLowerCase(), white = c != letter, rook = _manOf('r', white);
    final first = white ? 0 : 56, row = board.substring(first, first + 8);
    final king = row.indexOf(_manOf('k', white));
    if (king < 0) continue;
    final file = switch (letter) {
      'k' => row.lastIndexOf(rook),
      'q' => row.indexOf(rook),
      _ => 'abcdefgh'.indexOf(letter),
    };
    if (file < 0 || row[file] != rook) continue;
    if ((letter == 'k' && file < king) || (letter == 'q' && file > king)) continue;
    final side = file > king ? 0 : 1;
    if (kingFile != null && kingFile != king) continue;
    if (rookFiles[side] != null && rookFiles[side] != file) continue;
    kingFile = king;
    rookFiles[side] = file;
    rooks[(white ? 0 : 2) + side] = first + file;
  }
  return rooks;
}

int _countMen(String board, bool white) => board.split('').where((man) => _isOwn(man, white)).length;

/// Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
/// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
/// captures than the other side has lost men. Null when there is nothing of the kind.
String? _materialProblem(String board) {
  for (final white in [true, false]) {
    final pawns = _count(board, _manOf('p', white));
    final dark = _countOnDark(board, _manOf('b', white)), light = _count(board, _manOf('b', white)) - dark;
    final beyond = [
      _count(board, _manOf('q', white)) - 1,
      _count(board, _manOf('r', white)) - 2,
      _count(board, _manOf('n', white)) - 2,
      dark - 1,
      light - 1,
    ];
    if (pawns > 8) return 'pawns';
    if (_countMen(board, white) > 16) return 'pieces';
    if (beyond.fold(0, (sum, n) => sum + max(0, n)) > 8 - pawns) return 'promo';
  }
  for (final white in [true, false]) {
    // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
    // h-file, from the first j starting files, one pawn from each.
    var fewest = List.filled(9, 0);
    for (var file = 0; file < 8; file++) {
      for (var rank = 1; rank < 7; rank++) {
        if (_at(board, file, rank) != _manOf('p', white)) continue;
        final next = List.filled(9, 99);
        for (var j = 1; j <= 8; j++) {
          next[j] = min(next[j - 1], fewest[j - 1] + (file - (j - 1)).abs());
        }
        fewest = next;
      }
    }
    if (fewest[8] > 16 - _countMen(board, !white)) return 'captures';
  }
  return null;
}

/// With these men put on the board, is the king of White (white = true) or Black out of check?
bool _safeWith(String board, bool white, List<(int, String)> puts) {
  final changed = board.split('');
  for (final (square, man) in puts) {
    changed[square] = man;
  }
  return !_inCheck(changed.join(), white);
}

/// Did the check on the side to move come from a last move? True when some move of the other side,
/// the mover, made back, leaves the king out of check. With [enPassant] (a square), only the
/// two-square advance it records; with [quiet], only moves that leave the halfmove clock running.
bool _checkExplained(Position p, {int? enPassant, bool quiet = false}) {
  final b = p.board, white = p.whiteToMove, mover = !white;
  final pawn = _manOf('p', mover), up = mover ? 8 : -8; // the way the mover's pawns go
  bool safe(List<(int, String)> puts) => _safeWith(b, white, puts);
  if (enPassant != null) return safe([(enPassant - up, pawn), (enPassant + up, '.')]);
  final men = _countMen(b, white);
  // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
  // passant, and a pawn that promoted: each only if a man or a pawn is missing.
  final taken = men < 16 && !quiet ? _manOf('n', white) : '.';
  final passant = men < 16 && _count(b, _manOf('p', white)) < 8, promoted = _count(b, pawn) < 8;
  for (var to = 0; to < 64; to++) {
    final man = b[to], kind = man.toLowerCase();
    if (!_isOwn(man, mover)) continue;
    final file = to % 8, rank = to ~/ 8, behind = to - up;
    final height = mover ? rank : 7 - rank; // the rank, counted from the mover's side
    final promotion = promoted && kind != 'k' && height == 7;
    if (!quiet && (kind == 'p' ? height >= 2 : promotion)) {
      // a pawn's advance, or its capture (promoting on the last rank)
      if (b[behind] == '.' && safe([(behind, pawn), (to, '.')])) return true;
      if (kind == 'p' &&
          height == 3 &&
          b[behind] == '.' &&
          b[behind - up] == '.' &&
          safe([(behind - up, pawn), (to, '.')]))
        return true;
      for (final df in [-1, 1]) {
        if (_at(b, file + df, behind ~/ 8) != '.') continue;
        if (taken != '.' && safe([(behind + df, pawn), (to, taken)])) return true;
        if (kind == 'p' &&
            passant &&
            height == 5 &&
            b[behind] == '.' &&
            safe([(behind + df, pawn), (to, '.'), (behind, _manOf('p', white))]))
          return true;
      }
    }
    if (kind == 'p') continue;
    for (final (df, dr) in _steps(kind)) {
      // a piece's move
      for (var f = file + df, r = rank + dr; _at(b, f, r) == '.'; f += df, r += dr) {
        if (safe([(8 * r + f, man), (to, taken)])) return true;
        if (kind == 'n' || kind == 'k') break;
      }
    }
    if (kind == 'k' && height == 0 && (file == 2 || file == 6)) {
      // castling, from any files
      final rook = file == 6 ? to - 1 : to + 1, first = 8 * rank;
      if (b[rook] != _manOf('r', mover)) continue;
      bool free(int sq) => b[sq] == '.' || sq == to || sq == rook;
      for (var kf = 1; kf <= 6; kf++) {
        for (var rf = 0; rf <= 7; rf++) {
          if (file == 6 ? rf <= kf : rf >= kf) continue;
          if (!free(first + kf) || !free(first + rf)) continue;
          if (safe([(to, '.'), (rook, '.'), (first + kf, man), (first + rf, b[rook])])) return true;
        }
      }
    }
  }
  return false;
}

/// Reads a FEN. Throws a [FormatException] when it is refused; its message says why: syntax, kings,
/// pawnrank, oppcheck, pawns, pieces, promo, captures or checks (the last five only when [strict]).
Position readFen(String fen, {bool strict = true}) {
  // the fields; those after the side to move may be missing
  final given = fen.trim().split(RegExp(r'\s+'));
  if (given.length < 2) throw const FormatException('syntax');
  final [placement, side, castling, ep, clock, moves, ...] = [...given, '-', '-', '-', '-'];

  // the board
  final rows = placement.split('/');
  if (rows.length != 8) throw const FormatException('syntax');
  var board = '';
  for (final row in rows.reversed) {
    if (!_allIn(row, 'pnbrqkPNBRQK12345678')) throw const FormatException('syntax');
    final squares = row.replaceAllMapped(RegExp('[1-8]'), (n) => '.' * int.parse(n[0]!));
    if (squares.length != 8) throw const FormatException('syntax');
    board += squares;
  }

  // the other fields
  if (side != 'w' && side != 'b') throw const FormatException('syntax');
  if (castling != '-' && !_allIn(castling, 'KQkqABCDEFGHabcdefgh')) throw const FormatException('syntax');
  if (!RegExp(r'^(-|[a-h][1-8])$').hasMatch(ep)) throw const FormatException('syntax');
  var halfmove = _number(clock);
  _number(moves);
  if (_count(board, 'K') != 1 || _count(board, 'k') != 1) throw const FormatException('kings');
  if ((board.substring(0, 8) + board.substring(56)).toLowerCase().contains('p')) {
    throw const FormatException('pawnrank');
  }
  final white = side == 'w', rooks = _readCastling(castling, board);

  // The en passant square stands only behind a pawn that has just advanced two squares.
  int? square;
  if (ep != '-' && ep[1] == (white ? '6' : '3') && halfmove == 0) {
    final up = white ? 8 : -8, s = 8 * (int.parse(ep[1]) - 1) + 'abcdefgh'.indexOf(ep[0]);
    if (board[s] == '.' && board[s + up] == '.' && board[s - up] == _manOf('p', !white)) square = s;
  }

  final p = Position(board, white, rooks, null, halfmove);
  if (_inCheck(board, !white)) throw const FormatException('oppcheck');
  if (strict) {
    final problem = _materialProblem(board);
    if (problem != null) throw FormatException(problem);
    if (square != null && !_checkExplained(p, enPassant: square)) square = null;
    if (square == null && _inCheck(board, white) && !(halfmove > 0 && _checkExplained(p, quiet: true))) {
      if (!_checkExplained(p)) throw const FormatException('checks');
      halfmove = 0; // only a capture or a pawn move gives this check: the clock starts again
    }
  }
  if (square != null && !_canCaptureEnPassant(p, square)) square = null;
  return Position(board, white, rooks, square, halfmove);
}

// ---- The static tests ----

/// 1. The material test: has the side that would mate too little material to mate at all?
bool _materialTest(Position p, bool white) {
  final b = p.board, mater = !white;
  if (_count(b, _manOf('q', mater)) + _count(b, _manOf('r', mater)) > 0) return false;
  final knights = _count(b, _manOf('n', mater)), bishops = _count(b, _manOf('b', mater));
  if (knights + bishops == 0) return _count(b, _manOf('p', mater)) == 0; // a king, or a king and pawns
  if (_count(b, 'P') + _count(b, 'p') > 0) return false;
  final ownKnights = _count(b, _manOf('n', white)), ownBishops = _count(b, _manOf('b', white));
  if (knights > 0) {
    // one knight: the king must have a bishop, a knight or a rook of its own in its way
    return knights == 1 && bishops == 0 && ownKnights + ownBishops + _count(b, _manOf('r', white)) == 0;
  }
  // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
  final dark = _countOnDark(b, _manOf('b', mater)), ownDark = _countOnDark(b, _manOf('b', white));
  if (dark > 0 && dark < bishops) return false;
  return ownKnights == 0 && (dark > 0 ? ownBishops - ownDark : ownDark) == 0;
}

/// 2. What the lock detector (lock.dart) reads from this position.
lock.Pieces _piecesOf(Position p) {
  int set(String man) {
    var s = 0;
    for (var sq = 0; sq < 64; sq++) {
      if (p.board[sq] == man) s |= 1 << sq;
    }
    return s;
  }

  return lock.Pieces(
    whitePawns: set('P'),
    blackPawns: set('p'),
    whiteKing: set('K'),
    blackKing: set('k'),
    whiteBishops: set('B'),
    blackBishops: set('b'),
    whiteKnights: set('N'),
    blackKnights: set('n'),
    whiteRooks: set('R'),
    blackRooks: set('r'),
    whiteQueens: set('Q'),
    blackQueens: set('q'),
    whiteToMove: p.whiteToMove,
    enPassant: p.enPassant != null,
    whiteCastles: p.rooks[0] != null || p.rooks[1] != null,
    blackCastles: p.rooks[2] != null || p.rooks[3] != null,
  );
}

/// Can the move from [p] to [q] have changed what the static tests say? A capture or a pawn move can, a
/// move while an en passant capture stood, and a step out of a pawn's check. While an en passant
/// capture stands they are not asked.
bool _testsChange(Position p, Position q) {
  if (q.enPassant != null) return false;
  final king = p.board.indexOf(_manOf('k', p.whiteToMove)), ahead = king ~/ 8 + (p.whiteToMove ? 1 : -1);
  final pawnCheck = [-1, 1].any((df) => _at(p.board, king % 8 + df, ahead) == _manOf('p', !p.whiteToMove));
  return q.halfmove == 0 || p.enPassant != null || pawnCheck;
}

// ---- The searches ----

class _Search {
  final bool white; // the side asked about
  final int budget; // the moves it may play
  final Set<String> drawn; // where the repetition rule ends the game
  final seen = <String, int>{}; // the positions met, with their halfmove clocks
  int nodes = 0; // the moves played so far
  Reason reason = Reason.budget; // why it fails, once it does

  _Search(this.white, this.budget, [this.drawn = const {}]);

  bool _fails(Reason why) {
    reason = why;
    return false;
  }

  /// 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
  /// from this position end without a mate, within [depth] plies? [changed]: can the static tests say
  /// something new here?
  bool domino(Position p, int depth, {bool changed = false}) {
    final key = p._key;
    if (drawn.contains(key) || seen.containsKey(key)) return true;
    seen[key] = p.halfmove;
    if (changed && (_materialTest(p, white) || lock.locked(_piecesOf(p), white))) return true;
    final moves = legalMoves(p).toList();
    if (moves.isEmpty) {
      // a mate of the side asked about; if not, a stalemate or a mate of the other side
      return !_inCheck(p.board, white) || _fails(Reason.mate);
    }
    if (depth == 0) return _fails(Reason.horizon);
    for (final m in moves) {
      if (nodes == budget) return _fails(Reason.budget);
      nodes++;
      final q = afterMove(p, m);
      if (!domino(q, depth - 1, changed: _testsChange(p, q))) return false;
    }
    return true;
  }

  /// 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
  /// move starts the clock again; what can follow that move the ladder says. Does every line from this
  /// position end without a mate, and with every such move leading where no mate can follow? [clock]:
  /// the bound (clock.dart), or null; [dead]: the positions after such moves where none can.
  bool outlasts(Position p, int moveRule, Clock? clock, Set<String> dead) {
    final key = p._key;
    if (drawn.contains(key) || (seen[key] ?? moveRule) <= p.halfmove)
      return true; // met with as many plies left, or more
    seen[key] = p.halfmove;
    if (clock != null && !clock.inTime(p.board, p.whiteToMove, moveRule - p.halfmove)) return true;
    final after = legalMoves(p).map((m) => afterMove(p, m)).toList();
    for (final q in [...after.where((q) => q.halfmove == 0), ...after.where((q) => q.halfmove > 0)]) {
      // the captures and pawn moves first
      if (nodes >= budget) return _fails(Reason.budget);
      nodes++;
      if (q.whiteToMove == white && _inCheck(q.board, white) && legalMoves(q).isEmpty)
        return _fails(Reason.mate);
      if (q.halfmove > 0) {
        if (!outlasts(q, moveRule, clock, dead)) return false;
      } else if (!dead.contains(q._key)) {
        final proof = cannotBeMated(q, white);
        nodes += proof.nodes;
        if (!proof.proven) return _fails(Reason.horizon);
        dead.add(q._key);
      }
    }
    return true;
  }
}

/// 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none of
/// them a move after any move of the side asked about. Not asked while that side may castle, nor where
/// the game is over.
bool _stuckMater(Position p, bool white) =>
    p.whiteToMove == white &&
    p.rooks[white ? 0 : 2] == null &&
    p.rooks[white ? 1 : 3] == null &&
    !p.board.contains(RegExp(white ? '[nbrq]' : '[NBRQ]')) &&
    legalMoves(p).every((m) => legalMoves(afterMove(p, m)).isEmpty);

/// Can White ([white] = true) or Black never be mated, whatever legal moves are played? [moveRule]: the
/// plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
Proof cannotBeMated(Position p, bool white, {int moveRule = 0}) => _prove(p, white, moveRule, const {}, true);

/// The same in a game: [drawn] are the positions where the repetition rule ends it, and [changed] says
/// whether the static tests can say something new here.
Proof _prove(Position p, bool white, int moveRule, Set<String> drawn, bool changed) {
  if (changed && _materialTest(p, white)) return const Proof(true, Reason.material, 0);
  final pieces = _piecesOf(p);
  if ((changed && lock.locked(pieces, white)) || lock.stalematedFlagged(pieces, white)) {
    return const Proof(true, Reason.lock, 0);
  }
  final first = _Search(white, _dominoNodes);
  if (first.domino(p, _dominoPlies)) return Proof(true, Reason.domino, first.nodes);
  var last = first, nodes = first.nodes, proven = false;
  if (first.reason != Reason.mate) {
    if (_stuckMater(p, white)) return Proof(true, Reason.stuck, nodes);
    last = _Search(white, _deepNodes);
    proven = last.domino(p, _deepPlies);
    nodes += last.nodes;
    if (proven) return Proof(true, Reason.deep, nodes);
  } else if (nodes == 0) {
    return const Proof(false, Reason.mate, 0); // mated already
  }
  if (moveRule > 0 && p.halfmove + _rulePlies >= moveRule) {
    last = _Search(white, _ruleNodes, drawn);
    final clock = p.rooks.every((rook) => rook == null) ? Clock(p.board, white) : null;
    proven = p.halfmove >= moveRule || last.outlasts(p, moveRule, clock, {});
    nodes += min(last.nodes, _ruleNodes);
  } else if (drawn.isNotEmpty) {
    last = _Search(white, first.reason == Reason.mate ? _dominoNodes : _deepNodes, drawn);
    proven = last.domino(p, _deepPlies);
    nodes += last.nodes;
  }
  return Proof(proven, proven ? Reason.rules : last.reason, nodes);
}

// ---- A game ----

/// A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
/// fiftyMoves; and at fivefold repetition, or at threefold with threefold.
class Game {
  final bool _fiftyMoves, _threefold;
  Position _position;
  Result _result = Result.ongoing;
  int _ply = 0, _repetitions = 1;
  int? _whiteDownAt, _blackDownAt;
  final List<String> _history; // the keys of the positions since the last capture or pawn move

  Game(Position position, {bool fiftyMoves = false, bool threefold = false})
    : _position = position,
      _fiftyMoves = fiftyMoves,
      _threefold = threefold,
      _history = [position._key] {
    _judge(true);
  }

  Position get position => _position;

  /// Ongoing until the game ends.
  Result get result => _result;

  /// Plies played.
  int get ply => _ply;

  /// How many times the position has occurred.
  int get repetitions => _repetitions;

  /// The ply at which White was proven unable to mate.
  int? get whiteDownAt => _whiteDownAt;

  /// The ply at which Black was proven unable to mate.
  int? get blackDownAt => _blackDownAt;

  /// Plays a move and brings the result up to date; false when it is not legal or the game is over.
  bool play(Move move) {
    if (_result != Result.ongoing || !legalMoves(_position).contains(move)) return false;
    final before = _position;
    _position = afterMove(before, move);
    _ply++;
    // A position before a capture or a pawn move can never come back.
    if (_position.halfmove == 0) _history.clear();
    final key = _position._key;
    _history.add(key);
    _repetitions = _history.where((earlier) => earlier == key).length;
    _judge(_testsChange(before, _position));
    return true;
  }

  /// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
  /// a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
  /// the game. [changed]: can the static tests say something new?
  void _judge(bool changed) {
    final p = _position;
    if (legalMoves(p).isEmpty) {
      if (!_inCheck(p.board, p.whiteToMove)) {
        _result = Result.stalemate;
      } else {
        _result = p.whiteToMove ? Result.blackMates : Result.whiteMates;
      }
      return;
    }
    final moveRule = _fiftyMoves ? 100 : 150, repetition = _threefold ? 3 : 5;
    // the positions before this one, and those that need to occur only once more
    final before = _history.sublist(0, _history.length - 1);
    final drawn = before.where((key) => before.where((k) => k == key).length >= repetition - 1).toSet();
    if (_whiteDownAt == null && _prove(p, false, moveRule, drawn, changed).proven) _whiteDownAt = _ply;
    if (_blackDownAt == null && _prove(p, true, moveRule, drawn, changed).proven) _blackDownAt = _ply;
    if (p.halfmove >= moveRule) {
      _result = _fiftyMoves ? Result.fiftyMoves : Result.seventyFiveMoves;
    } else if (_repetitions >= repetition) {
      _result = _threefold ? Result.threefold : Result.fivefold;
    } else if (_whiteDownAt != null && _blackDownAt != null) {
      _result = Result.deadPosition;
    }
  }

  /// May the player to move claim a draw (the 50-move rule or threefold repetition)?
  bool get canClaim => _result == Result.ongoing && (_position.halfmove >= 100 || _repetitions >= 3);

  /// The result if the flag of White ([white] = true) or Black falls now, or that side resigns.
  Result verdict(bool white, {bool resigns = false}) {
    if (_result != Result.ongoing) return _result;
    final draw = (white ? _blackDownAt : _whiteDownAt) != null; // the opponent can never mate
    if (draw) return resigns ? Result.drawOnResignation : Result.drawOnTime;
    if (white) return resigns ? Result.blackByResignation : Result.blackOnTime;
    return resigns ? Result.whiteByResignation : Result.whiteOnTime;
  }
}
