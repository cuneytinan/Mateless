// Tests mateless.dart on ../positions.tsv, ../games.tsv and ../perft.tsv: dart run test.dart [the folder of the three files]
import 'dart:io';

import 'dart:typed_data';

import 'mateless.dart';

int wrong = 0;

/// One answer against the file's.
void check(String fen, String what, String expected, Object got) {
  if (expected == '$got') return;
  if (++wrong <= 10) print('wrong: $fen: $what: expected $expected, got $got');
}

/// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
String readAs(Position p) {
  final rooks = [
    for (final (i, sq) in p.castlingRook.indexed)
      if (p.castling >> i & 1 != 0) (i < 2 ? 'ABCDEFGH' : 'abcdefgh')[sq % 8],
  ];
  final sq = p.enPassant;
  final ep = sq == NO_SQUARE ? '-' : '${'abcdefgh'[sq % 8]}${sq ~/ 8 + 1}';
  return '${rooks.isEmpty ? '-' : rooks.join()} $ep ${p.halfmove}';
}

String proofAs(Proof proof) {
  if (proof.proven != (proof.reason <= RULES)) return 'proven and reason disagree';
  return '${REASON_NAMES[proof.reason]} ${proof.moves}';
}

int square(String name) => 'abcdefgh'.indexOf(name[0]) + 8 * (int.parse(name[1]) - 1);

int promotion(String m) =>
    m.length < 5 ? 0 : const {'q': QUEEN, 'r': ROOK, 'b': BISHOP, 'n': KNIGHT}[m[4]]!;

void main(List<String> args) {
  final folder = args.isNotEmpty ? args[0] : '..';
  final search = newSearch();

  /// The lines of a file that are not comments, cut at their tabs.
  List<List<String>> lines(String name) => [
    for (final line in File('$folder/$name').readAsLinesSync())
      if (line.isNotEmpty && !line.startsWith('#')) line.split('\t'),
  ];

  final positions = lines('positions.tsv');
  for (final [fen, mode, read, ...proofs] in positions) {
    final Position p;
    try {
      p = readFen(fen, strict: mode.startsWith('strict'));
    } on FormatException catch (error) {
      check(fen, 'read', read, error.message);
      continue;
    }
    check(fen, 'read', read, readAs(p));
    if (proofs.isEmpty) continue;
@FULL@    // 'loose 150': asked under the 75-move rule
    final moveRule = mode.contains(' ') ? int.parse(mode.split(' ')[1]) : 0;
@END@    check(fen, 'White', proofs[0], proofAs(cannotBeMated(search, p, true@RULE@)));
    check(fen, 'Black', proofs[1], proofAs(cannotBeMated(search, p, false@RULE@)));
  }

  final games = lines('games.tsv');
  for (final [fen, rules, moves, reps, claims, result, whiteDown, blackDown, onTime, resigned] in games) {
    final g = newGame(readFen(fen), fiftyMoves: rules.startsWith('50'), threefold: rules.endsWith('3'));
    if (gamePlay(g, 0, 0, 0)) check(fen, 'a1a1', 'refused', 'played');
    var gotReps = '${g.repetitions}', gotClaims = gameCanClaim(g) ? '1' : '0';
    for (final m in moves == '-' ? <String>[] : moves.split(' ')) {
      if (!gamePlay(g, square(m), square(m.substring(2)), promotion(m))) {
        check(fen, 'move', m, 'not legal');
        break;
      }
      gotReps += '${g.repetitions}';
      gotClaims += gameCanClaim(g) ? '1' : '0';
    }
    final list = Int32List(MAX_MOVES);
    if (g.result != ONGOING &&
        legalMoves(g.position, list) > 0 &&
        gamePlay(g, list[0] & 63, list[0] >> 6 & 63, 0)) {
      check(fen, 'a move after the end', 'refused', 'played');
    }
    check(fen, 'repetitions', reps, gotReps);
    check(fen, 'claims', claims, gotClaims);
    check(fen, 'result', result, RESULT_NAMES[g.result]);
    check(fen, 'White down at', whiteDown, g.whiteDownAt);
    check(fen, 'Black down at', blackDown, g.blackDownAt);
    check(fen, "White's flag falls", onTime, RESULT_NAMES[gameVerdict(g, true, false)]);
    check(fen, 'Black resigns', resigned, RESULT_NAMES[gameVerdict(g, false, true)]);
  }

  final perfts = lines('perft.tsv');
  for (final [fen, depth, count] in perfts) {
    check(fen, 'perft', count, perft(readFen(fen, strict: false), int.parse(depth)));
  }

  print('dart: ${positions.length} positions, ${games.length} games, ${perfts.length} perfts, $wrong wrong');
  exit(wrong > 0 ? 1 : 0);
}
