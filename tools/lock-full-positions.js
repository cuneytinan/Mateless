'use strict';
/* Labels lock-full/positions.tsv, the positions every language's version of the full lock detector
   (lock-full/) is tested on, for both sides, with the full version's detector in site/second/mateless.js
   (lockCannotMate).
     node tools/lock-full-positions.js            labels the positions of the file again
     node tools/lock-full-positions.js --check    says whether the labels are up to date
   The positions themselves are fixed: they were put together once, as lock-full/README.md tells. To
   add one, add its FEN as a line at the end of the file and run this. */
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..'), FILE = path.join(ROOT, 'lock-full/positions.tsv');
const E = require('../site/second/mateless.js');

const now = fs.readFileSync(FILE, 'utf8').replace(/\r\n/g, '\n'), count = { '1\t1': 0, '1\t0': 0, '0\t1': 0, '0\t0': 0 };
const rows = now.split('\n').filter(l => l && l[0] !== '#').map(l => {
  const fen = l.split('\t')[0], { position, error } = E.fromFen(fen, { strict: false });
  if (!position) throw new Error('lock-full/positions.tsv: ' + error + ': ' + fen);
  const label = (E.lockCannotMate(position, E.WHITE) ? '1' : '0') + '\t' + (E.lockCannotMate(position, E.BLACK) ? '1' : '0');
  count[label]++;
  return fen + '\t' + label;
});
const summary = rows.length + ' positions: ' + count['1\t1'] + ' locked for both sides, ' + count['1\t0'] + ' for White only, ' +
  count['0\t1'] + ' for Black only, ' + count['0\t0'] + ' for neither.';
const text = [
  '# The positions the full lock detector is tested on, in every language, labelled by the full version of',
  '# mateless.js (tools/lock-full-positions.js). One line per position: the FEN, then 1 if White can never be',
  '# mated (the lock detector proves it) or 0, then the same for Black.',
  '# ' + summary, ...rows].join('\n') + '\n';
if (process.argv.includes('--check')) {
  if (now !== text) { console.log('lock-full/positions.tsv is out of date: run node tools/lock-full-positions.js'); process.exit(1); }
  console.log('lock-full/positions.tsv is up to date (' + rows.length + ' positions)');
} else {
  fs.writeFileSync(FILE, text);
  console.log('lock-full/positions.tsv: ' + summary);
}
