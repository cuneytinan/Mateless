'use strict';
/* The move counts others published (arbiter/perft-published.tsv: 7,888 positions, the Chess Programming
   Wiki's, castling, en passant, promotion, pins, checks and stalemates picked one by one, positions from
   random games, Chess960), against the engine and the mateless.wasm beside it. Each position is counted
   at the last depth that has at most so many lines of moves.
     node perft_published.js [most] [long]      most: for the positions picked one by one (default
                                                200,000,000), long: for the two long lists, random
                                                and chess960 (default 300,000)
   ENGINE: the engine, default ../mateless.js; NO_WASM=1: without mateless.wasm. */
const fs = require('fs'), path = require('path');
const file = path.resolve(__dirname, process.env.ENGINE || '../mateless.js'), E = require(file);
const beside = f => [path.dirname(file), path.join(__dirname, '..')].map(d => path.join(d, f)).find(f => fs.existsSync(f));
const W = process.env.NO_WASM ? null : require(beside('mateless-wasm.js')).instantiate(fs.readFileSync(beside('mateless.wasm')));
const MOST = +(process.argv[2] || 2e8), LONG = +(process.argv[3] || 3e5);
let problems = 0;
const lists = {};
for (const line of fs.readFileSync(path.join(__dirname, '..', 'arbiter', 'perft-published.tsv'), 'utf8').split('\n')) {
  if (!line || line[0] === '#') continue;
  const [fen, list, ...counts] = line.split('\t'), limit = list === 'random' || list === 'chess960' ? LONG : MOST;
  let depth = 1;
  while (depth < counts.length && +counts[depth] <= limit) depth++;
  const want = +counts[depth - 1], got = [['js', E.perft(E.fromFen(fen, { strict: false }).position, depth)]];   // some are composed
  if (W) { const p = W.fromFen(fen, { strict: false }).position; got.push(['wasm', W.perft(p, depth)]); p.free(); }
  for (const [where, n] of got) if (Number(n) !== want && problems++ < 20) console.log(`PROBLEM ${where}: ${fen} depth ${depth}: ${n}, ${want} published`);
  const l = lists[list] ||= { positions: 0, lines: 0 };
  l.positions++; l.lines += want;
}
console.log(Object.entries(lists).map(([k, l]) => `${k} ${l.positions} positions, ${l.lines.toLocaleString('en-US')} lines`).join('; ') + `: ${problems} problems`);
process.exit(problems ? 1 : 0);
