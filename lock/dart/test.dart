// Tests lock.dart on ../positions.tsv: dart run test.dart [positions.tsv]
import 'dart:io';

import 'lock.dart';

void main(List<String> args) {
  final path = args.isNotEmpty ? args[0] : '../positions.tsv';
  var n = 0, bad = 0;
  for (final line in File(path).readAsLinesSync()) {
    if (line.startsWith('#') || line.trim().isEmpty) continue;
    final [fen, white, black] = line.split('\t');
    final p = fromFen(fen);
    final w = cannotBeMated(p, true), b = cannotBeMated(p, false);
    if (w != (white == '1') || b != (black == '1')) {
      if (++bad <= 10) print('wrong: $fen expected $white $black got ${w ? 1 : 0} ${b ? 1 : 0}');
    }
    n++;
  }
  print('dart: $n positions, $bad wrong');
  exit(bad > 0 ? 1 : 0);
}
