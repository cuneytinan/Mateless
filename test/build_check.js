'use strict';
const LOOSE = { strict: false };   // chasolver's positions include composed ones: read without the reachability checks
/* The single-file engine against its sources:
     1. mateless.js and mateless.mjs are what tools/build.js builds from src/ now;
     2. index.html, the whole site in one page, is what tools/build-site.js builds from site/ now,
        and it embeds exactly mateless.js;
     3. src/index.js (the ES modules), mateless.mjs (its named and its default exports) and
        mateless.js export the same names, the same constants and, for every function and class,
        the same source text;
     4. all of them give the same answers on chasolver's positions (CHASOLVER, every 16th) and on
        games played from them;
     5. lock/positions.tsv is what tools/lock-positions.js writes now (labelled by mateless.js), the
        labels of lock-full/positions.tsv are the full version's (tools/lock-full-positions.js);
     6. the test files of arbiter/ and arbiter-full/ are what tools/arbiter-tests.js writes now
        (labelled by mateless.js and by the full version), and the lock detector's file in each of
        their languages is lock/'s and lock-full/'s, byte for byte;
     7. mateless-lock.zip, mateless-lock-full.zip, mateless-arbiter.zip and
        mateless-arbiter-full.zip are what tools/build-lock-zip.js builds now.
   Usage: node build_check.js */
const fs = require('fs'), path = require('path'), { spawnSync } = require('child_process');
const root = path.join(__dirname, '..');
let problems = 0;
const problem = m => { problems++; if (problems <= 20) console.log('PROBLEM', m); };

(async () => {
  // 1. the build is up to date
  const b = spawnSync(process.execPath, [path.join(root, 'tools', 'build.js'), '--check'], { encoding: 'utf8' });
  if (b.status !== 0) problem((b.stdout + b.stderr).trim());

  // 2. the page is built from site/ and runs the same engine
  const s = spawnSync(process.execPath, [path.join(root, 'tools', 'build-site.js'), '--check'], { encoding: 'utf8' });
  if (s.status !== 0) problem((s.stdout + s.stderr).trim());
  const page = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
  const m = page.match(/<script id="mateless-engine">\n([\s\S]*?)\n<\/script>/);
  if (!m) problem('index.html has no <script id="mateless-engine">');
  else if (m[1] !== fs.readFileSync(path.join(root, 'mateless.js'), 'utf8').trim()) problem('index.html embeds another engine: run node tools/build-site.js');

  // 3. the same exports
  const A = require(path.join(root, 'mateless.js'));
  const mjs = await import(path.join(root, 'mateless.mjs'));
  const others = [['src/index.js', await import(path.join(root, 'src', 'index.js'))],
                  ['mateless.mjs', mjs], ['mateless.mjs default', mjs.default]];
  const same = (a, b, name) => {
    if (typeof a !== typeof b) return problem(name + ': ' + typeof a + ' against ' + typeof b);
    if (typeof a === 'function') { if (a.toString() !== b.toString()) problem(name + ': another source text'); return; }
    if (a && typeof a === 'object') {
      if (ArrayBuffer.isView(a) || Array.isArray(a)) { if (JSON.stringify(Array.from(a)) !== JSON.stringify(Array.from(b))) problem(name + ': another value'); return; }
      const ka = Object.keys(a), kb = Object.keys(b);
      if (ka.join() !== kb.join()) return problem(name + ': keys ' + ka.join() + ' against ' + kb.join());
      for (const k of ka) same(a[k], b[k], name + '.' + k);
      return;
    }
    if (!Object.is(a, b)) problem(name + ': ' + a + ' against ' + b);
  };
  const ka = Object.keys(A).sort();
  for (const [where, B] of others) {
    const kb = Object.keys(B).filter(k => k !== 'default').sort();
    if (ka.join() !== kb.join()) problem(where + ': exports differ: ' + ka.filter(k => !kb.includes(k)).concat(kb.filter(k => !ka.includes(k))).join(', '));
    for (const k of ka) if (k in B) {
      if (k === '_internal') { for (const j of Object.keys(A._internal)) if (j !== 'SHARED_CONTEXT') same(A._internal[j], B._internal[j], where + ' _internal.' + j); continue; }
      same(A[k], B[k], where + ' ' + k);
    }
  }

  // 4. the same answers
  const fens = [];
  for (const f of ['positions.txt', 'lichess.txt'])
    for (const l of fs.readFileSync((process.env.CHASOLVER || require('path').join(__dirname, 'chasolver')) + '/' + f, 'utf8').split('\n'))
      if (/^(WB|W-|-B|--) /.test(l)) fens.push(l.slice(3).trim());
  let positions = 0, plies = 0;
  const answer = (E, fen) => {
    const p = E.fromFen(fen, LOOSE).position;
    const g = new E.Game(p), out = [JSON.stringify(E.proveBoth(p)), E.isDeadPosition(p), E.gameStatus(p)];
    for (let k = 0, st = g.status(); k < 40 && !st; k++) {   // a game from it, a move chosen by a fixed rule
      const moves = g.legalMoves(), mv = moves[(k * 7 + fen.length) % moves.length];
      st = g.play(mv.from, mv.to, E.QUEEN);
      out.push([st, g.repetitions, g.whiteDownAt, g.blackDownAt, g.flagVerdict(E.WHITE), g.flagVerdict(E.BLACK, { resigned: true })].join(','));
    }
    return out;
  };
  for (let i = 0; i < fens.length; i += 16) {
    if (A.fromFen(fens[i], LOOSE).error) continue;
    const a = answer(A, fens[i]).join('|');
    positions++; plies += a.split('|').length - 3;
    for (const [where, B] of others.slice(0, 2)) if (answer(B, fens[i]).join('|') !== a) problem(where + ': another answer for ' + fens[i]);
  }
  // 5-7. the lock detector alone and the simple arbiter, both versions: the test files and the zips
  for (const tool of ['lock-positions.js', 'lock-full-positions.js', 'arbiter-tests.js', 'build-lock-zip.js']) {
    const r = spawnSync(process.execPath, [path.join(root, 'tools', tool), '--check'], { encoding: 'utf8' });
    if (r.status !== 0) problem((r.stdout + r.stderr).trim());
  }
  // 6. the arbiters' lock detectors: lock/'s and lock-full/'s, where the language wants them (Go a package of its own, Rust a module)
  const place = { 'go/lock.go': 'go/lock/lock.go', 'rust/src/lib.rs': 'rust/src/lock.rs' };
  for (const [lock, arbiter] of [['lock', 'arbiter'], ['lock-full', 'arbiter-full']]) {
    const languages = fs.readdirSync(path.join(root, lock), { withFileTypes: true }).filter(e => e.isDirectory()).map(e => e.name);
    for (const language of languages) {
      const dir = language === 'rust' ? 'rust/src' : language;
      for (const f of fs.readdirSync(path.join(root, lock, dir)).filter(f => /^lock\.|^lib\.rs$/i.test(f) && !/\.(csproj|jar|o|ppu|cm[iox])$/.test(f))) {
        const from = dir + '/' + f, to = arbiter + '/' + (place[from] || from), file = path.join(root, to);
        if (!fs.existsSync(file) || !fs.readFileSync(file).equals(fs.readFileSync(path.join(root, lock, from)))) problem(to + ' is not ' + lock + '/' + from);
      }
    }
  }

  console.log(`build up to date: ${b.status === 0}; ${ka.length} exports compared in ${others.length} forms; ${positions} positions, ${plies} plies played in 3 forms: ${problems} problems`);
  process.exit(problems ? 1 : 0);
})();
