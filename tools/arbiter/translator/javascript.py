# JavaScript and TypeScript: sets of squares in halves.
from back import *
from halves import *
from files import *
from cpp_go import items, tables
import re, sys
def calls_of(f):
    out=set()
    def go(x):
        if isinstance(x,(list,tuple)): [go(y) for y in x]
        elif isinstance(x,X):
            if x.op=='call': out.add(x.a[0])
            go(x.a)
        elif isinstance(x,S): go(list(x.__dict__.values()))
    go(f.body); return out
def recursive(u):
    g={f.name:calls_of(f) for f in u.funcs}; r=set()
    for n in g:
        seen=set(); st=[n]
        while st:
            for m in g.get(st.pop(),()):
                if m not in seen: seen.add(m); st.append(m)
        if n in seen: r.add(n)
    return r
class Js(Lang):
    IND='  '; ts=False; reserved={'new','this','in','of','class','default','switch','case','delete','typeof','void','let','const','var','function','export','import','high','eval','arguments','static','yield','await','enum'}
    OWN={'set_start','code_hash','place_hash','fill_magic','rook_from','bishop_from','build_tables','ray','rook_rays','bishop_rays','perft','lines_of','copy_position'}
    ARR={W:'Int32Array',INT:'Int32Array',U8:'Uint8Array'}
    FRESH=True
    def prepare(l):
        l.rec=recursive(l.u)
        if l.u.lock: l.OWN=l.OUT=()
        l.EXPORT={'legal_moves','cannot_be_mated','game_play','game_can_claim','game_verdict'}
        if l.u.lock: l.EXPORT={'cannot_be_mated','never_mated','locked','stalemated_flagged'}
        l.inline_all(never=l.OWN); l.small_ret={f.name for f in l.u.funcs if f.ret==U64}
        l.h=Halves(l,l.OWN)
        l.scratch=[]
    def slider(l,h,f,args,pre):
        if f not in('rook_from','bishop_from') or l.u.lock: return None
        t=h.bind(X('call',INT,'rookAt' if f=='rook_from' else 'bishopAt',args),pre); g=X('text_',Arr(W),'sliderFrom')
        return X('index',W,g,t),X('index',W,g,X('bin',INT,'+',t,I(1)))
    def gname(l,n): return n if n.isupper() or '_' not in n and n.isupper() else camel(n)
    def d_func(l,f):
        if f.name in l.OWN: l.own(f.name); return
        ps=', '.join(l.vname(p.name)+(': '+l.tname(p.ty) if l.ts else '') for p in f.params)
        r=(': '+l.tname(f.ret) if l.ts else '')
        for s in l.locals_of(f.body): 
            if f.name not in l.rec and (s.n or (is_struct(s.v.ty) and s.init is None)):
                s.v.out=l.scratch_name(f,s); ty=l.tname(s.v.ty)
                l.w(f'const {s.v.out} = new {ty}({s.n or ""});'); s.k='nothing'
            elif is_struct(s.v.ty) and s.init is None and any(p.name=='depth' for p in f.params):      # one for each depth, made when it is first reached
                s.pool=l.scratch_name(f,s); l.w(f'const {s.pool}{": "+l.tname(s.v.ty)+"[]" if l.ts else ""} = [];')
        l.w(('export ' if f.name in l.EXPORT else '')+f'function {l.fnames[f.name]}({ps}){r} {{'); l.level+=1
        tops=[]
        for v in f.tops:
            if v not in tops: tops.append(v)
        line=''
        for v in tops:
            x=l.vname(v.name)+(': '+l.tname(v.ty) if l.ts else '')
            if len(line)+len(x)>105: l.w('let '+line[:-2]+';'); line=''
            line+=x+', '
        if line: l.w('let '+line[:-2]+';')
        l.st(f.body); l.level-=1; l.w('}'); l.w()
    def own(l,n): l.w('@'+n+'@')
    def scratch_name(l,f,s):
        n=(f.name+'_'+s.v.name).upper(); assert n not in l.scratch; l.scratch.append(n); return n
    def locals_of(l,ss):
        for s in ss:
            if s.k=='decl': yield s
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list): yield from l.locals_of(q)
    def s_nothing(l,s): pass
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_') and s.e.a[0]!='build_tables': super().s_call(s)
    T={INT:'number',W:'number',U8:'number',BOOL:'boolean',VOID:'void',TEXT:'string','pair':'number'}
    def tname(l,t): return l.T[t] if isinstance(t,str) else (l.ARR.get(t[1]) or l.tname(t[1])+'[]') if is_arr(t) else t[1]
    def ann(l,t): return ': '+l.tname(t) if l.ts else ''
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==W:
            return str(v) if v<10 else '-1' if v==M32 else f'0x{v:08x}' if v<2**31 else f'-0x{2**32-v:08x}'
        return str(v)
    def char(l,c): return str(c)
    def ex(l,x):
        o=x.op; a=x.a
        if o=='seq': return '('+', '.join([l.let(p) for p in a[0]]+[l.e(a[1])])+')','atom'
        if o=='pick': return l.pick(x)
        if o=='text_': return a[0],'atom'
        if o=='less1': return l.atom(a[0])+' - 1','+'
        if o=='bitlo': return f'(1 << {l.atom(a[0])}) & (({l.atom(a[0])} >> 5) - 1)','&'
        if o=='bithi': return f'(1 << {l.atom(a[0])}) & -({l.atom(a[0])} >> 5)','&'
        if o=='const' and x.ty==W and a[0]>=2**31: return l.lit(a[0],W),'un'
        return super().ex(x)
    def let(l,p):
        v,e=p.a
        if v is None: return l.pick(e)[0]
        if isinstance(v,tuple): return f'{l.var(v[0])} = {l.e(e)}, {l.var(v[1])} = high'
        return f'{l.var(v)} = {l.side3(e)}'
    def pick(l,x):
        c,a,b,_=x.a; f=lambda q:'('+', '.join(l.let(X('let',None,*y)) for y in q)+')'
        return f'({l.e(c)} ? {f(a)} : {f(b)})','atom'
    def s_pick(l,s):
        c,a,b,vw=s.x.a
        def side(q): return [S('decl2',0,v=v,init=e) if isinstance(v,tuple) else S('pick',0,x=e) if v is None else S('assign' if v in vw else 'decl',0,**(dict(l=X('var',v.ty,v),op='=',r=e) if v in vw else dict(v=v,init=e,n=None))) for v,e in q]
        l.st([S('if',0,c=c,a=side(a),b=side(b),elseif=False)])
    def compare(l,op,p,q):
        op={'==':'===','!=':'!=='}.get(op,op); return l.side(p,'cmp')+' '+op+' '+l.side(q,'cmp')
    def side(l,x,parent,right=False):
        tk=l.ex(x)
        if tk[1]=='un' and parent in('cmp','&','|','^','&&','||'): return tk[0]
        return l.sided(tk,parent,right)
    def assign(l,x,op,r):     # a whole number: / would leave a fraction
        return l.e(x)+' = Math.trunc('+l.e(x)+' / '+l.atom(r)+')' if op=='/=' else super().assign(x,op,r)
    def binint(l,op,p,q):
        assert op!='/'
        return l.plain(op,p,q,'>>>' if op=='>>' and p.ty==W else op)
    def bin64(l,op,p,q): raise Exception('u64')
    def cast(l,ty,x): return l.ex(x)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f in('lsb32','count32'): return f'{f}({a[0]})'
        if f in('lsb','count'):
            if isc(args[1],0): return f'{f}32({a[0]})'
            if isc(args[0],0): return f'32 + lsb32({a[1]})' if f=='lsb' else f'count32({a[1]})'
            return f'{f}({", ".join(a)})'
        if f in('rookAt','bishopAt'): return f'{f}({", ".join(a)})'
        if f=='stop': return f'throw new Error({a[0]})'
        if f in('grow_int','grow_w32'): return f'grown({a[0]}, {a[2]})'
        return {'new_w32':'new Int32Array','new_int':'new Int32Array','new_u8':'new Uint8Array'}[f]+f'({a[0]})'
    def s_decl2(l,s):
        k='let' if any(v.mutated and not re.fullmatch(r't\d+(_lo|_hi)?',v.name) for v in s.v) else 'const'
        l.w(f'{k} {l.var(s.v[0])} = {l.e(s.init)}, {l.var(s.v[1])} = high;')
    def s_decl(l,s):
        v=s.v; t=l.ann(v.ty)
        if s.n: l.w(f'const {l.var(v)} = new {l.tname(v.ty)}({s.n});')
        elif is_struct(v.ty) and s.init is None: l.w(f'const {l.var(v)} = {s.pool+"[depth] ??= " if getattr(s,"pool",None) else ""}new {v.ty[1]}();')
        else: l.w(f'{"let" if v.mutated and not re.fullmatch(r"t\d+(_lo|_hi)?",v.name) else "const"} {l.var(v)}{t if v.mutated else ""} = {l.e(s.init)};')
    def s_return2(l,s): l.w(f'high = {l.e(s.hi)};'); l.w(f'return {l.e(s.lo)};')
    def s_for(l,s):
        v=l.var(s.v); inc=v+'++' if s.step==1 else v+'--' if s.step==-1 else f'{v} += {s.step}' if s.step>0 else f'{v} -= {-s.step}'
        l.open_(f'for (let {v} = {l.e(s.a)}; {v} {s.rel} {l.side(s.b,"cmp")}; {inc})'); l.body(s.body); l.close_()
    def if_rest(l,s):
        if getattr(s,'pop',False):
            t=l.out.pop().strip()[:-2]; l.w(f'{t} {l.assign(s.a[0].l,"&=",s.a[0].r)}; else {l.assign(s.b[0].l,"&=",s.b[0].r)};'); return
        super().if_rest(s)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'export const {n} = {v};' if n in l.OUT else f'const {n} = {v};')
    OUT={'BLACK','WHITE','PAWN','KING','QUEEN','KNIGHT','ROOK','BISHOP','NO_SQUARE','MAX_MOVES','RULES','ONGOING','MATERIAL','LOCK','DOMINO','STUCK','DEEP','MATE','HORIZON','BUDGET','NOTHING'}
    def d_global(l,g):
        if g.name in('ROOK_MAGIC','BISHOP_MAGIC','tables_built','slider_from') or g.name[:5] in('rook_','bisho') and g.name[-4:]!='open': return
        if not l.u.lock and g.name in('knight_from','king_from','white_pawn_from','black_pawn_from','between','line_of','rook_open','bishop_open','bits_in'): return
        if g.ty==U64: return
        n=g.out if l.u.lock else g.name
        if g.init is None: l.w(f'const {n} = new {l.tname(g.ty)}({g.n});')
        elif isinstance(g.init,list):
            q=items(l,g)
            if g.ty[1]==TEXT: l.w(('export ' if n in('REASON_NAMES','RESULT_NAMES') else '')+f'const {n}{l.ann(g.ty)} = ['); tables(l,q); l.w('];')
            else: l.w(f'const {n} = {l.tname(g.ty)}.of('); tables(l,q); l.w(');')
        else: l.w(f'{"const" if g.const else "let"} {n} = {l.lit(g.init,g.ty)};')
    def zero(l,s,f):
        t=f['ty']; n=f['n']
        if n and is_struct(t[1]): return '['+', '.join([f'new {t[1][1]}()']*n)+']'
        if n: return f'new Array{"<boolean>" if l.ts else ""}({n}).fill(false)' if t[1]==BOOL else f'new {l.tname(t)}({n})'
        if is_arr(t): return f'new {l.tname(t)}(0)'
        if is_struct(t): return 'gameSearch ??= newSearch()' if f['name']=='search' else 'this.regions[0]' if f['ptr'] else f'new {t[1]}()'
        return l.lit(0,t)
    def d_struct(l,s):
        small=s['name'] in SMALL
        l.w(('' if small and s['name']!='Proof' else 'export ')+f'class {s["name"]} {{'); l.level+=1
        if l.ts:
            for f in s['fields']: l.w(f'{"readonly " if f["n"] else ""}{l.field(f["name"])}: {l.tname(f["ty"])};')
        l.w('constructor() {'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); l.w(f'this.{l.field(f["name"])} = {l.zero(s,f)};')
            if f.get('half')!='_hi': l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.level-=1; l.w('}'); l.w()
src=open(ROOT+'/site/second/mateless.js',encoding='utf-8').read()
def magics(n):
    i=src.index('const '+n+' = Int32Array.from(['); return src[i+len('const '+n+' = Int32Array.from(['):src.index(']);',i)].strip('\n')
HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A set of squares is two numbers of 32 bits, lo (bit 0 = a1)
// and hi (bit 0 = a5): JavaScript counts fast in 32 bits, not in 64. A function that gives a set returns lo and leaves hi in high.

let high = 0;

/* The lowest square of a set that is not empty; how many squares a set has. */
function lsb32(w) { return 31 - Math.clz32(w & -w); }
function lsb(lo, hi) { return lo !== 0 ? 31 - Math.clz32(lo & -lo) : 63 - Math.clz32(hi & -hi); }
function count32(w) {
  w -= (w >>> 1) & 0x55555555;
  w = (w & 0x33333333) + ((w >>> 2) & 0x33333333);
  return Math.imul((w + (w >>> 4)) & 0x0f0f0f0f, 0x01010101) >>> 24;
}
function count(lo, hi) {
  lo -= (lo >>> 1) & 0x55555555;
  hi -= (hi >>> 1) & 0x55555555;
  lo = (lo & 0x33333333) + ((lo >>> 2) & 0x33333333) + (hi & 0x33333333) + ((hi >>> 2) & 0x33333333);
  return Math.imul((lo & 0x0f0f0f0f) + ((lo >>> 4) & 0x0f0f0f0f), 0x01010101) >>> 24;
}
%s
'''
GROWN='''/* The same numbers with room for n. */
function grown(a, n) {
  const b = new Int32Array(n);
  b.set(a);
  return b;
}
'''
TABLES='''/* The tables: a set is a pair of numbers, lo at 2 * i and hi at 2 * i + 1. */
const knightFrom = new Int32Array(128), kingFrom = new Int32Array(128);
const whitePawnFrom = new Int32Array(128), blackPawnFrom = new Int32Array(128);
const between = new Int32Array(8192);   // [a << 6 | b]: the squares strictly between a and b on one line
const lineOf = new Int32Array(8192);    // the whole line through a and b
const rookOpen = new Int32Array(128), bishopOpen = new Int32Array(128);   // on an empty board
@BITS@
/* The magic bitboards. For each square: a number for each half of the men on its lines, and how many bits their product gives;
   found once by random search, and building the tables checks every one of them. */
const ROOK_MAGIC = [
@ROOKS@
];
const BISHOP_MAGIC = [
@BISHOPS@
];
const sliderFrom = new Int32Array(@SIZE@);   // the attack sets, rooks and bishops
const rookData = new Int32Array(512), bishopData = new Int32Array(512);   // [8 * sq]: mask, numbers, shift, where its sets begin
/* Where in sliderFrom the attacks of a rook or bishop on sq stand, the board occupied as lo, hi. */
function rookAt(sq, lo, hi) {
  const i = sq << 3;
  return rookData[i + 5] + ((Math.imul(lo & rookData[i], rookData[i + 2]) ^ Math.imul(hi & rookData[i + 1], rookData[i + 3])) >>> rookData[i + 4] << 1);
}
function bishopAt(sq, lo, hi) {
  const i = sq << 3;
  return bishopData[i + 5] + ((Math.imul(lo & bishopData[i], bishopData[i + 2]) ^ Math.imul(hi & bishopData[i + 1], bishopData[i + 3])) >>> bishopData[i + 4] << 1);
}

/* Fills the tables, square by square and step by step. */
function buildTables() {
  const ROOK_STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1]], BISHOP_STEPS = [[1, 1], [-1, -1], [1, -1], [-1, 1]];
  const on = (f, r) => f >= 0 && f < 8 && r >= 0 && r < 8;
  const add = (table, i, sq) => { table[2 * i + (sq >> 5)] |= 1 << sq; };
  const has = (lo, hi, sq) => ((sq < 32 ? lo : hi) >>> sq & 1) !== 0;
  const hops = (table, steps) => {
    for (let sq = 0; sq < 64; sq++)
      for (const [df, dr] of steps) if (on((sq & 7) + df, (sq >> 3) + dr)) add(table, sq, sq + 8 * dr + df);
  };
  hops(knightFrom, [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]]);
  hops(kingFrom, ROOK_STEPS.concat(BISHOP_STEPS));
  hops(whitePawnFrom, [[1, 1], [-1, 1]]);
  hops(blackPawnFrom, [[1, -1], [-1, -1]]);
@FILLBITS@  const from = new Int32Array(2);
  const rays = (sq, steps, lo, hi) => {   // the squares on from sq in each direction, up to and with the first man
    from[0] = from[1] = 0;
    for (const [df, dr] of steps) {
      for (let f = (sq & 7) + df, r = (sq >> 3) + dr; on(f, r); f += df, r += dr) {
        add(from, 0, 8 * r + f);
        if (has(lo, hi, 8 * r + f)) break;
      }
    }
  };
  let at = 0;
  for (const [data, magic, steps, open] of [[rookData, ROOK_MAGIC, ROOK_STEPS, rookOpen], [bishopData, BISHOP_MAGIC, BISHOP_STEPS, bishopOpen]]) {
    for (let sq = 0; sq < 64; sq++) {
      let maskLo = 0, maskHi = 0, lo = 0, hi = 0;
      for (const [df, dr] of steps)   // the squares whose men can stop it: all but the last on each side
        for (let f = (sq & 7) + df, r = (sq >> 3) + dr; on(f + df, r + dr); f += df, r += dr)
          if (r < 4) maskLo |= 1 << 8 * r + f; else maskHi |= 1 << 8 * r + f;
      rays(sq, steps, 0, 0);
      open[2 * sq] = from[0];
      open[2 * sq + 1] = from[1];
      const bits = magic[3 * sq + 2];
      data.set([maskLo, maskHi, magic[3 * sq], magic[3 * sq + 1], 32 - bits, at], 8 * sq);
      do {
        rays(sq, steps, lo, hi);
        const i = data === rookData ? rookAt(sq, lo, hi) : bishopAt(sq, lo, hi);
        if ((sliderFrom[i] | sliderFrom[i + 1]) !== 0 && (sliderFrom[i] !== from[0] || sliderFrom[i + 1] !== from[1])) throw new Error('a magic number is wrong');
        sliderFrom[i] = from[0];
        sliderFrom[i + 1] = from[1];
        lo = (lo - maskLo) & maskLo;   // the next set of men on the mask
        if (lo === 0) hi = (hi - maskHi) & maskHi;
      } while ((lo | hi) !== 0);
      at += 2 << bits;
    }
  }
  for (let a = 0; a < 64; a++) {
    for (let b = 0; b < 64; b++) {
      for (const [steps, open] of [[ROOK_STEPS, rookOpen], [BISHOP_STEPS, bishopOpen]]) {
        if (!has(open[2 * a], open[2 * a + 1], b)) continue;
        const i = 2 * (a << 6 | b), aLo = a < 32 ? 1 << a : 0, aHi = a < 32 ? 0 : 1 << a, bLo = b < 32 ? 1 << b : 0, bHi = b < 32 ? 0 : 1 << b;
        rays(a, steps, bLo, bHi);
        const [lo, hi] = from;
        rays(b, steps, aLo, aHi);
        between[i] = lo & from[0];
        between[i + 1] = hi & from[1];
        lineOf[i] = (open[2 * a] & open[2 * b]) | aLo | bLo;
        lineOf[i + 1] = (open[2 * a + 1] & open[2 * b + 1]) | aHi | bHi;
      }
    }
  }
}
buildTables();
'''
SMALL_JS={
'set_start':'''function setStart(s) {
  s.bits = FIRST_BITS;
  s.room = FIRST_BITS;
  s.generation = 1;
  s.used = 0;
  s.spareRoom = 0;
  s.slots = new Int32Array(2 * SLOT << FIRST_BITS);
  s.spare = new Int32Array(2 * SLOT);
}''',
'code_hash':'''function codeHash(aLo, aHi, bLo, bHi, cLo, cHi, dLo, dHi, bits) {
  let h = Math.imul(aLo, 0x9e3779b1) ^ Math.imul(aHi, 0x85ebca77) ^ Math.imul(bLo, 0xc2b2ae3d) ^ Math.imul(bHi, 0x27d4eb2f) ^
          Math.imul(cLo, 0x165667b1) ^ Math.imul(cHi, 0xd3a2646d) ^ Math.imul(dLo, 0xfd7046c5) ^ Math.imul(dHi, 0xb55a4f09);
  h ^= h >>> 15;
  return Math.imul(h, 0x85ebca6b) >>> (32 - bits);
}
''',
'place_hash':'''function placeHash(aLo, aHi, bLo, bHi, cLo, cHi) {
  const h = Math.imul(aLo, 0x9e3779b1) ^ Math.imul(aHi, 0x85ebca77) ^ Math.imul(bLo, 0xc2b2ae3d) ^ Math.imul(bHi, 0x27d4eb2f) ^
            Math.imul(cLo, 0x165667b1) ^ Math.imul(cHi, 0xd3a2646d);
  return Math.imul(h ^ (h >>> 15), 0x85ebca6b) >>> 8;
}
''',
'copy_position':'''function copyPosition(to, from) {
  to.side = from.side;
  to.enPassant = from.enPassant;
  to.halfmove = from.halfmove;
  to.castling = from.castling;
  to.bb.set(from.bb);
  to.board.set(from.board);
  to.rightsAt.set(from.rightsAt);
  for (let i = 0; i < 4; i++) to.castlingRook[i] = from.castlingRook[i];
}
''',
'lines_of':'''/* The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on. */
function linesOf(p, depth, moves, at) {
  if (depth === 1) return countMoves(p);
  const end = at + writeMoves(p, moves, at);
  let lines = 0;
  for (let i = at; i < end; i++) {
    const choices = (moves[i] >> 12 & FLAG_PROMOTION) !== 0 ? 4 : 1;
    for (let c = 0; c < choices; c++) {
      const undoLo = make(p, moves[i], PROMOTIONS[c]), undoHi = high;
      lines += linesOf(p, depth - 1, moves, at + MAX_MOVES);
      unmake(p, undoLo, undoHi);
    }
  }
  return lines;
}
''','perft':'''export function perft(p, depth) { return depth <= 0 ? 1 : linesOf(p, depth, new Int32Array(MAX_MOVES * depth), 0); }
'''}
TAIL='''
// ==== 15. The rest of the interface ====

/* Reads a FEN. Throws an Error whose message is the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
   "pieces", "promo", "captures" or "checks" (the last five only when strict). */
export function readFen(fen, strict = true) {
  const text = new Uint8Array(fen.length), p = new Position();
  for (let i = 0; i < fen.length; i++) {
    const c = fen.charCodeAt(i);
    text[i] = c < 128 ? c : 1;
  }
  const why = readFenBytes(p, text, text.length, strict);
  if (why !== READ) throw new Error(FEN_ERRORS[why]);
  return p;
}

/* The games' searches share one memory: JavaScript does one thing at a time. */
let gameSearch = null;

/* The memory of the searches: make one and keep it, for any number of questions. */
export function newSearch() {
  const s = new Search();
@STARTS@  return s;
}

/* Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
   fiftyMoves and at threefold repetition with threefold; and at a dead position. */
export function newGame(p, { fiftyMoves = false, threefold = false } = {}) {
  const g = new Game();
  gameOpen(g, p, fiftyMoves, threefold);
  return g;
}
'''
def build(full,cls=Js):
    ty=typed if cls is Ts else lambda t:t
    l=cls(Unit(full)); body=l.run()
    for n in l.OWN: body=body.replace('@'+n+'@',ty(SMALL_JS.get(n,'')))
    def one(m): return '// ==== 3. The position'
    i=body.index('// ==== 3. The position')
    t=TABLES.replace('@BITS@','const bitsIn = new Uint8Array(512);       // how many bits a number below 512 has\n' if full else '').replace('@FILLBITS@','  for (let i = 1; i < 512; i++) bitsIn[i] = bitsIn[i >> 1] + (i & 1);\n' if full else '')
    rm,bm=magics('ROOK_MAGICS'),magics('BISHOP_MAGICS')
    bits=[int(x) for x in re.findall(r'-?\b(?:0x[0-9a-f]+|\d+)\b',rm+bm) if not x.startswith(('0x','-'))]
    nums=lambda s:[eval(x) for x in re.sub(r'\|0|\s','',s).strip(',').split(',')]
    size=2*sum(1<<b for b in nums(rm)[2::3]+nums(bm)[2::3])
    t=t.replace('@ROOKS@',rm).replace('@BISHOPS@',bm).replace('@SIZE@',str(size))
    k=['seen','drawn','ruleSeen','ruleDead'] if full else ['seen']
    out=ty(HEAD%(', full version' if full else '',GROWN if full else ''))+body[:i].rstrip('\n')+'\n\n'+ty(t)+'\n'+body[i:]+ty(TAIL.replace('@STARTS@',''.join(f'  setStart(s.{x});\n' for x in k)))
    for n in re.findall(r'^const ([A-Z_0-9]+) = -?\d+;',out,re.M):      # the constants and helpers that nothing uses
        if len(re.findall(r'\b'+n+r'\b',out))==1: out=re.sub(r'^const '+n+r' = .*\n','',out,flags=re.M)
    for n in('lsb32','count32'):
        if len(re.findall(r'\b'+n+r'\b',out))==1: out=re.sub(r'^function '+n+r'\(.*?(\n\}|\})\n','',out,flags=re.M|re.S)
    return re.sub(r'\n{3,}','\n\n',out)
class Ts(Js):
    ts=True
def typed(t):
    F={'p':'Position','to':'Position','from':'Position','s':'PositionSet','a':'Int32Array','table':'Int32Array','steps':'number[][]','moves':'Int32Array','fen':'string','strict = true':'boolean'}
    def fix(m):
        name,ps,arrow=m.group(1),m.group(2),m.group(3)
        out=[]
        for p in filter(None,ps.split(', ')):
            if '=' in p or '{' in p or ':' in p: out.append(p); continue
            out.append(p+': '+(F.get(p) or 'number'))
        ret={'copyPosition':'void','perft':'number','grown':'Int32Array','buildTables':'void','setStart':'void','readFen':'Position','newSearch':'Search','newGame':'Game','fromFen':'Pieces'}.get(name,'number')
        return f'function {name}({", ".join(out)}): {ret} {{'
    t=re.sub(r'function (\w+)\(([^(){}]*)\)( )\{',fix,t)
    for a,b in [("let gameSearch = null;","let gameSearch: Search | null = null;"),("const on = (f, r) =>","const on = (f: number, r: number): boolean =>"),("const add = (table, i, sq) =>","const add = (table: Int32Array, i: number, sq: number): void =>"),
      ("const has = (lo, hi, sq) =>","const has = (lo: number, hi: number, sq: number): boolean =>"),("const hops = (table, steps) =>","const hops = (table: Int32Array, steps: number[][]): void =>"),
      ("const rays = (sq, steps, lo, hi) =>","const rays = (sq: number, steps: number[][], lo: number, hi: number): void =>"),
      ("of [[rookData, ROOK_MAGIC, ROOK_STEPS, rookOpen], [bishopData, BISHOP_MAGIC, BISHOP_STEPS, bishopOpen]])","of [[rookData, ROOK_MAGIC, ROOK_STEPS, rookOpen], [bishopData, BISHOP_MAGIC, BISHOP_STEPS, bishopOpen]] as const)"),
      ("of [[ROOK_STEPS, rookOpen], [BISHOP_STEPS, bishopOpen]])","of [[ROOK_STEPS, rookOpen], [BISHOP_STEPS, bishopOpen]] as const)"),
      ("export function newGame(p, { fiftyMoves = false, threefold = false } = {}) {","export function newGame(p: Position, { fiftyMoves = false, threefold = false }: { fiftyMoves?: boolean; threefold?: boolean } = {}): Game {"),
      ("  const s = new Search();\n","  const s = new Search();\n")]: t=t.replace(a,b)
    return t
def make_lock(v):
    full=v=='lock-full'
    for cls,language,name in((Js,'javascript','lock.mjs'),(Ts,'typescript','lock.ts')):
        ty=typed if cls is Ts else lambda t:t
        b=cls(Unit(full,True)).run().rstrip(); helpers=ty(HEAD[HEAD.index('let high'):HEAD.index('%s\n',HEAD.index('let high'))])
        out=b+ty('''

/* The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
export function fromFen(fen) {
  const n = fen.length, text = new Uint8Array(n), p = new Pieces();
  for (let i = 0; i < n; i++) text[i] = fen.charCodeAt(i);
  readPieces(p, text, n);
  return p;
}
''')
        while True:                        # the helpers that something uses
            gone=[m for m in re.finditer(r'(?m)^(?:let high = 0;\n|function (\w+)\(.*?(?:\n\}| \})\n)',helpers,re.S) if len(re.findall(r'\b'+(m[1] or 'high')+r'\b',helpers.replace(m[0],'')+out))==0]
            if not gone: break
            helpers=helpers.replace(gone[0][0],'')
        helpers=re.sub(r'/\* The lowest square.*\n(?!function)','',helpers).strip('\n'); helpers=helpers and helpers+'\n\n'
        write(language,v,name,''.join('// '+x+'\n' for x in about(full))+'''// Here a set is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): JavaScript counts fast in 32 bits, not in 64.'''+(' A\n// function that gives a set returns lo and leaves hi in high.' if 'high' in helpers else '')+'\n\n'+helpers+out)
ENGINE_ABOUT='''The lock detector itself, on bitboards: of the sides in ask (1 White, 2 Black), those that can never be mated because
   the pawns, kings and bishops are locked. Written by tools/arbiter/build.py from tools/arbiter/source, the one source of
   the arbiter and of the lock detector in every language: edit it there. lock.js says what it computes and when the
   ladder asks it; it keeps the same detector written out set by set, for the certificates (lockSets).'''
class JsEngine(Js):
    TWO_ARRAYS=True                    # Position keeps the lo of its bitboards in one array and the hi in another
def engine(full):
    b=JsEngine(Unit.engine(full)).run().rstrip(); b=re.sub(r'^export ','',b,flags=re.M); h=HEAD[HEAD.index('let high'):HEAD.index('%s\n',HEAD.index('let high'))]
    b=(h[h.index('/* The lowest'):] if re.search(r'\b(lsb|count)\(',b) else '')+b
    if re.search(r'\bhigh\b',b): b='let high = 0;   // a function that gives a set returns its lo and leaves its hi here\n\n'+b
    for n in re.findall(r'^const ([A-Z_0-9]+) = -?\w+;',b,re.M):       # the constants that nothing uses
        if len(re.findall(r'\b'+n+r'\b',b))==1: b=re.sub(r'^const '+n+r' = .*\n','',b,flags=re.M)
    b=re.sub(r'\n{3,}','\n\n',b).strip('\n')
    return '/* ═══ Mateless · lock-core.js — the lock detector'+(', full version' if full else '')+' ═══\n\n   '+ENGINE_ABOUT+' */\nexport const lockBoard = (() => {\n'+indent(b,'  ')+'\n  return lockBoard;\n})();\n'
def make_engine(v):
    if ENGINES[v][0]: write_engine(ENGINES[v][0],engine(v=='full'))
def make(v):
    write('javascript',v,'mateless.mjs',build(v=='full')); write('javascript',v,'test.mjs',test('test.mjs',v=='full'))
    write('typescript',v,'mateless.ts',build(v=='full',Ts)); write('typescript',v,'test.ts',test('test.ts',v=='full'))
