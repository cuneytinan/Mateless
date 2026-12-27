from back import *
from cpp_go import tables, items
from files import *
import os, re, subprocess
class Rust(Lang):
    base=0; paren_cond=False
    reserved={'as','break','const','continue','crate','else','enum','extern','false','fn','for','if','impl','in','let','loop','match','mod','move','mut','pub','ref','return','self','static','struct','super','trait','true','type','unsafe','use','where','while','box','final','priv','yield','try','gen'}
    T={INT:'i32',U64:'u64',BOOL:'bool',U8:'u8',VOID:'()',TEXT:'&str'}
    OWN={'fill_magic','rook_from','bishop_from','build_tables','ray','rook_rays','bishop_rays','set_grow','set_start','on_board'}
    TABLES={'knight_from','king_from','white_pawn_from','black_pawn_from','between','line_of','rook_open','bishop_open','bits_in','rook_mask','bishop_mask','rook_shift','bishop_shift','rook_at','bishop_at','slider_from','tables_built','ROOK_MAGIC','BISHOP_MAGIC'}
    NOT='!'
    def fname(l,n): return l.safe(n)
    def vname(l,n): return l.safe(n)
    def field(l,n): return l.safe(n)
    def gname(l,n): return n.upper()
    def prepare(l):
        if l.u.lock: l.OWN=l.TABLES=l.PUB=()
        l.fs={f.name:f for f in l.u.funcs}
        for f in l.u.funcs:
            for v in f.locals:
                v.alias=None
            l.aliases(f.body)
        l.u.funcs=[f for f in l.u.funcs]
    def aliases(l,ss):     # a pointer into a record is written out where it is used
        for s in ss:
            if s.k=='decl' and s.init is not None and s.v.ptr and s.init.op in('field','index'): s.v.alias=s.init; s.k='nothing'
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list): l.aliases(q)
    def s_nothing(l,s): pass
    def tname(l,t): return l.T[t] if isinstance(t,str) else f'[{l.tname(t[1])}]' if is_arr(t) else t[1]
    def var(l,v):
        if getattr(v,'alias',None) is not None: return l.e(v.alias)
        return v.out or l.vname(v.name)
    def getfield(l,o,n,f):
        if n=='region' and f['ptr']: return f'{l.atom(o)}.regions[{l.atom(o)}.region as usize]'
        return l.atom(o)+'.'+l.field(n)
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return (l.hexa(v) if v>9 else str(v))
        return str(v)
    def char(l,c): return f"b'{chr(c)}' as i32"
    def ex(l,x):
        if x.op=='char': return l.char(x.a[0]),'cast'
        t,k=super().ex(x); return t,k
    def idx(l,i):
        if i.op=='const': return str(i.a[0])
        t,k=l.ex(i); return (t if k=='atom' else '('+t+')')+' as usize'
    def byte(l,x): return l.e(x)+' as i32','cast'
    def cast(l,ty,x):
        if x.op=='const' and ty==U64: return str(x.a[0])+'u64','atom'
        t,k=l.ex(x); return (t if k in('atom','cast') else '('+t+')')+' as '+l.T[ty],'cast'
    def side(l,x,parent,right=False):
        t,k=l.ex(x)
        if k=='cast': return '('+t+')'
        if k=='un' and parent in('cmp','&&','||','&','|','^','+','-','*'): return t
        return l.sided((t,k),parent,right)
    def unary(l,op,x,ty): return ('!' if op=='~' else op)+l.atom(x),'un'
    def bin64(l,op,p,q):
        if op=='-': return f'{l.atom(p)}.wrapping_sub({l.e(q)})','atom'
        return l.plain(op,p,q)
    def tern(l,ty,c,a,b): return f'if {l.e(c)} {{ {l.side3(a,True)} }} else {{ {l.side3(b,True)} }}','tern'
    def side3(l,x,last=False): return l.e(x)
    # calls: what is passed, and by which kind of reference
    def path(l,x):
        out=[]
        while True:
            if x.op=='var':
                if getattr(x.a[0],'alias',None) is not None: x=x.a[0].alias; continue
                return [x.a[0]]+out[::-1]
            if x.op=='field': out.append('regions' if x.a[1]=='region' else x.a[1]); x=x.a[0]; continue
            if x.op=='index': out.append('['); x=x.a[0]; continue
            return [None]
    def reads(l,x):
        r=[]
        def go(y):
            if isinstance(y,list): [go(z) for z in y]
            elif isinstance(y,X):
                if y.op in('var','field','index'): r.append(l.path(y))
                [go(z) for z in y.a]
        go(x); return r
    def isref(l,x): return x.op=='var' and x.a[0].kind=='param'
    def call(l,f,args):
        if f in('rook_from','bishop_from'): return f'{f}({l.e(args[0])}, {l.e(args[1])})'
        if f not in l.fnames: return l.platform(f,args)
        ps=l.sigs[f]; out=[]; pre=[]; muts=[l.path(a) for a,(ty,const) in zip(args,ps) if (is_struct(ty) or is_arr(ty)) and not const]
        for a,(ty,const) in zip(args,ps):
            if is_struct(ty) or is_arr(ty):
                if l.isref(a): out.append(l.e(a) if const==a.a[0].const or not const else l.e(a))
                else: out.append(('&' if const else '&mut ')+l.e(a))
            else:
                clash=any(m[0] is r[0] and m[0] is not None and r[:len(m)]==m for m in muts for r in l.reads(a))
                if clash: n=f'a{len(pre)+1}'; pre.append(f'let {n} = {l.e(a)};'); out.append(n)
                else: out.append(l.e(a))
        c=f'{l.fnames[f]}({", ".join(out)})'
        return '{ '+' '.join(pre)+' '+c+' }' if pre else c
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'lsb({a[0]})'
        if f=='count': return f'count({a[0]})'
        if f=='multiply': return f'{l.atom(args[0])}.wrapping_mul({a[1]})'
        if f=='stop': return f'panic!({a[0]})'
        if f.startswith('new_'): return f'vec![0; {l.idx(args[0])}]'
        if f.startswith('grow_'): return f'grown({a[0]}, {l.idx(args[2])})'
        raise Exception(f)
    def s_call(l,s):
        if s.e.a[0].startswith('drop_') or s.e.a[0]=='build_tables': return
        l.w(l.e(s.e)+';')
    def s_decl(l,s):
        v=s.v; k='let mut' if v.mutated or s.init is None else 'let'
        if s.n: l.w(f'let mut {l.var(v)} = [0{l.tname(v.ty[1])}; {s.n}];')
        elif is_struct(v.ty) and s.init is None: l.w(f'let mut {l.var(v)} = {v.ty[1]}::new();')
        elif is_struct(v.ty) or is_arr(v.ty): l.w(f'let {"mut " if s.init.op=="call" else ""}{l.var(v)} = {l.e(s.init)};')
        else: l.w(f'{k} {l.var(v)}: {l.tname(v.ty)} = {l.e(s.init)};')
    def assign(l,x,op,r):
        if x.op=='field' and x.a[2]['ptr'] and x.a[1]=='region':
            return f'{l.atom(x.a[0])}.region = {l.e(r.a[0].alias.a[1])}'
        t=l.e(x)
        if x.op=='field' and x.a[2]['ptr'] and is_arr(x.ty) and r.op=='call' and r.a[0].startswith('grow_'):
            return f'{t}.resize({l.idx(r.a[1][2])}, 0)'
        if x.ty==U8 and r.ty!=U8: return f'{t} {op} {l.atom(r)}'+('' if r.op=='const' else ' as u8')
        return t+' '+op+' '+l.e(r)
    def s_for(l,s):
        v=l.var(s.v); a=l.e(s.a); b=l.e(s.b); at=l.atom(s.a); bt=l.atom(s.b)
        if s.step>0: r=f'{at}..{"=" if s.rel=="<=" else ""}{bt}'; r=f'({r}).step_by({s.step})' if s.step>1 else r
        else: r=f'({bt}{" + 1" if s.rel==">" else ""}..={at}).rev()'+(f'.step_by({-s.step})' if s.step<-1 else '')
        l.open_(f'for {v if l.used(s.body,s.v) else "_"} in {r}'); l.body(s.body); l.close_()
    def used(l,ss,v):
        def go(x):
            if isinstance(x,(list,tuple)): return any(go(y) for y in x)
            if isinstance(x,X): return (x.op=='var' and (x.a[0] is v or (getattr(x.a[0],'alias',None) is not None and go(x.a[0].alias)))) or go(x.a)
            return isinstance(x,S) and go(list(x.__dict__.values()))
        return go(ss)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'pub const {n}: i32 = {v};' if n in l.PUB else f'const {n}: i32 = {v};')
    PUB={'BLACK','WHITE','PAWN','KING','QUEEN','KNIGHT','ROOK','BISHOP','NO_SQUARE','MAX_MOVES','FLAG_CASTLE','FLAG_EN_PASSANT','FLAG_DOUBLE','FLAG_PROMOTION','RULES','ONGOING','MATERIAL','LOCK','DOMINO','STUCK','DEEP','MATE','HORIZON','BUDGET','NOTHING',
      'WHITE_MATES','BLACK_MATES','STALEMATE','FIFTY_MOVES','SEVENTY_FIVE_MOVES','THREEFOLD','FIVEFOLD','DEAD_POSITION','WHITE_ON_TIME','BLACK_ON_TIME','DRAW_ON_TIME','WHITE_BY_RESIGNATION','BLACK_BY_RESIGNATION','DRAW_ON_RESIGNATION'}
    def d_global(l,g):
        if g.name in l.TABLES: return
        t=l.tname(g.ty[1]) if is_arr(g.ty) else l.tname(g.ty); pub='pub ' if g.name in('REASON_NAMES','RESULT_NAMES') else ''
        if isinstance(g.init,list):
            q=items(l,g); q=[x+' as u8' if g.ty[1]==U8 and not x.isdigit() else x for x in q]; q[-1]+=','
            l.w(f'{pub}static {g.out}: [{t}; {len(q)}] = ['); tables(l,q); l.w('];')
        else: l.w(f'const {g.out}: {t} = {l.lit(g.init,g.ty)};')
    def zero(l,f):
        t=f['ty']; n=f['n']
        if n and is_struct(t[1]): return '['+', '.join([f'{t[1][1]}::new()']*n)+']'
        if n: return f'[{"false" if t[1]==BOOL else 0}; {n}]'
        if is_arr(t): return 'Vec::new()'
        if is_struct(t): return '0' if f['name']=='region' and f['ptr'] else f'{t[1]}::new()'
        return l.lit(0,t)
    def d_struct(l,s):
        small=s['name'] in SMALL and s['name']!='Proof'; vis='' if small or s['name'] in('Region','Clock','PositionSet') else 'pub '
        if s['name']=='Pieces': small=True; vis='pub '
        l.w('#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]' if s['name']=='Pieces' else '#[derive(Clone)]' if s['name']!='Proof' else '#[derive(Clone, Copy, Debug, PartialEq, Eq)]')
        l.w(f'{vis}struct {s["name"]} {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=f['ty']
            q=f'[{l.tname(t[1])}; {f["n"]}]' if f['n'] else f'Vec<{l.T[t[1]]}>' if is_arr(t) else 'i32' if n=='region' and f['ptr'] else l.tname(t)
            l.w(f'{"pub " if vis and s["name"] in ("Position","Game","Proof","Pieces") and n not in ("history","length","passant_before","check_before","search") else ""}{n}: {q},'); l.tail(f['line'],at)
        l.level-=1; l.w('}')
        if s['name']=='Pieces': l.w(); return
        l.w(f'impl {s["name"]} {{'); l.w(f'    fn new() -> {s["name"]} {{'); l.w(f'        {s["name"]} {{ '+', '.join(f'{l.field(f["name"])}: {l.zero(f)}' for f in s['fields'])+' }'); l.w('    }'); l.w('}'); l.w()
    def param(l,p):
        t=l.tname(p.ty)
        if is_struct(p.ty) or is_arr(p.ty): return f'{l.var(p)}: &{"" if p.const else "mut "}{t}'
        return ('mut ' if p.mutated else '')+f'{l.var(p)}: {t}'
    @property
    def sigs(l):
        if not hasattr(l,'_s'): l._s={f.name:[(p.ty,p.const) for p in f.params] for f in l.u.funcs}
        return l._s
    def d_func(l,f):
        if f.name in l.OWN: l.w('@'+f.name+'@'); return
        r='' if f.ret==VOID else ' -> '+l.tname(f.ret)
        if f.inline: l.w('#[inline(always)]')
        l.open_(f'{"" if f.static else "pub "}fn {l.fnames[f.name]}({l.params(f)}){r}'); l.level+=1; l.last(f.body); l.level-=1; l.close_(); l.w()
    def last(l,ss):      # the last value of a function stands without `return`
        l.st(ss[:-1]); s=ss[-1]
        if s.k=='return' and s.e is not None:
            l.comments_before(s.line); at=len(l.out); l.w(l.e(s.e)); l.tail(s.line,at)
        elif s.k=='if' and s.b is not None and l.gives(s.a) and l.gives(s.b):
            l.comments_before(s.line); at=len(l.out); l.w('if '+l.e(s.c)+' {'); l.level+=1; l.last(s.a); l.level-=1; l.w('} else {'); l.level+=1; l.last(s.b); l.level-=1; l.w('}'); l.tail(s.line,at)
        else: l.st([s])
    def gives(l,ss): return bool(ss) and (ss[-1].k=='return' and ss[-1].e is not None or ss[-1].k=='if' and ss[-1].b is not None and l.gives(ss[-1].a) and l.gives(ss[-1].b))
RU_HEAD='''//! Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
//! Bitboards, magic bitboards, moves made and taken back in place. A u64 is a set of squares, bit 0 = a1. The tables are
//! made while the program is compiled.
#![allow(long_running_const_eval)]
// The same steps in every language, whatever Rust would call them.
#![allow(clippy::blocks_in_conditions, clippy::collapsible_if, clippy::if_same_then_else, clippy::manual_range_contains)]
#![allow(clippy::assign_op_pattern, clippy::manual_rotate, clippy::too_many_arguments)]

#[inline(always)]
fn lsb(w: u64) -> i32 { w.trailing_zeros() as i32 }
#[inline(always)]
fn count(w: u64) -> i32 { w.count_ones() as i32 }

'''
RU_TABLES='''/// The attack sets of the magic bitboards, and where each square's begin.
struct Magics { mask: [u64; 64], shift: [u32; 64], at: [usize; 64] }

const fn on_board(file: i32, rank: i32) -> bool { file >= 0 && file < 8 && rank >= 0 && rank < 8 }

/// The squares from sq on in one direction, up to and with the first one of occ.
const fn ray(sq: usize, df: i32, dr: i32, occ: u64) -> u64 {
    let (mut w, mut f, mut r) = (0, (sq & 7) as i32 + df, (sq >> 3) as i32 + dr);
    while on_board(f, r) {
        let b = 1u64 << (8 * r + f);
        w |= b;
        if occ & b != 0 { break; }
        f += df;
        r += dr;
    }
    w
}
const fn rook_rays(sq: usize, occ: u64) -> u64 { ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ) }
const fn bishop_rays(sq: usize, occ: u64) -> u64 { ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ) }

/// The squares one of these steps away from each square.
const fn hops(steps: [(i32, i32); 8], n: usize) -> [u64; 64] {
    let mut table = [0; 64];
    let mut sq = 0;
    while sq < 64 {
        let mut i = 0;
        while i < n {
            let (f, r) = ((sq & 7) as i32 + steps[i].0, (sq >> 3) as i32 + steps[i].1);
            if on_board(f, r) { table[sq] |= 1 << (8 * r + f); }
            i += 1;
        }
        sq += 1;
    }
    table
}
static KNIGHT_FROM: [u64; 64] = hops([(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)], 8);
static KING_FROM: [u64; 64] = hops([(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)], 8);
static WHITE_PAWN_FROM: [u64; 64] = hops([(1, 1), (-1, 1), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0)], 2);
static BLACK_PAWN_FROM: [u64; 64] = hops([(1, -1), (-1, -1), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0), (0, 0)], 2);

/// The attacks of a rook or a bishop on an empty board.
const fn open(rook: bool) -> [u64; 64] {
    let mut table = [0; 64];
    let mut sq = 0;
    while sq < 64 {
        table[sq] = if rook { rook_rays(sq, 0) } else { bishop_rays(sq, 0) };
        sq += 1;
    }
    table
}
static ROOK_OPEN: [u64; 64] = open(true);
static BISHOP_OPEN: [u64; 64] = open(false);

/// [a << 6 | b]: the squares strictly between a and b on one line, or the whole line through them.
const fn lines(whole: bool) -> [u64; 4096] {
    let (mut table, rooks, bishops) = ([0; 4096], open(true), open(false));
    let mut i = 0;
    while i < 4096 {
        let (a, b) = (i >> 6, i & 63);
        let (bit_a, bit_b) = (1u64 << a, 1u64 << b);
        if rooks[a] & bit_b != 0 {
            table[i] = if whole { (rooks[a] & rooks[b]) | bit_a | bit_b } else { rook_rays(a, bit_b) & rook_rays(b, bit_a) };
        } else if bishops[a] & bit_b != 0 {
            table[i] = if whole { (bishops[a] & bishops[b]) | bit_a | bit_b } else { bishop_rays(a, bit_b) & bishop_rays(b, bit_a) };
        }
        i += 1;
    }
    table
}
static BETWEEN: [u64; 4096] = lines(false);
static LINE_OF: [u64; 4096] = lines(true);
@BITS@
/// Magic numbers, found once by random search; building the tables checks every one of them.
@MAGICS@

const fn magics(rook: bool, first: usize) -> Magics {
    let mut m = Magics { mask: [0; 64], shift: [0; 64], at: [0; 64] };
    let (mut sq, mut at) = (0, first);
    while sq < 64 {
        let edges = ((RANK_1 | RANK_8) & !(RANK_1 << (sq & 56))) | ((FILE_A | FILE_H) & !(FILE_A << (sq & 7)));
        m.mask[sq] = (if rook { rook_rays(sq, 0) } else { bishop_rays(sq, 0) }) & !edges;
        m.shift[sq] = 64 - m.mask[sq].count_ones();
        m.at[sq] = at;
        at += 1 << m.mask[sq].count_ones();
        sq += 1;
    }
    m
}
static ROOKS: Magics = magics(true, 0);
static BISHOPS: Magics = magics(false, 102400);

const fn sliders() -> [u64; 107648] {
    let mut table = [0; 107648];
    let (rooks, bishops) = (magics(true, 0), magics(false, 102400));
    let mut i = 0;
    while i < 128 {
        let (sq, rook) = (i & 63, i < 64);
        let (m, magic) = if rook { (&rooks, ROOK_MAGIC[sq]) } else { (&bishops, BISHOP_MAGIC[sq]) };
        let mut occ = 0u64;
        loop {
            let set = if rook { rook_rays(sq, occ) } else { bishop_rays(sq, occ) };
            let slot = m.at[sq] + (occ.wrapping_mul(magic) >> m.shift[sq]) as usize;
            assert!(table[slot] == 0 || table[slot] == set, "a magic number is wrong");
            table[slot] = set;
            occ = occ.wrapping_sub(m.mask[sq]) & m.mask[sq];
            if occ == 0 { break; }
        }
        i += 1;
    }
    table
}
static SLIDER_FROM: [u64; 107648] = sliders();

#[inline(always)]
fn rook_from(sq: i32, occ: u64) -> u64 {
    let sq = sq as usize;
    SLIDER_FROM[ROOKS.at[sq] + ((occ & ROOKS.mask[sq]).wrapping_mul(ROOK_MAGIC[sq]) >> ROOKS.shift[sq]) as usize]
}
#[inline(always)]
fn bishop_from(sq: i32, occ: u64) -> u64 {
    let sq = sq as usize;
    SLIDER_FROM[BISHOPS.at[sq] + ((occ & BISHOPS.mask[sq]).wrapping_mul(BISHOP_MAGIC[sq]) >> BISHOPS.shift[sq]) as usize]
}

'''
RU_OWN={'set_start':'''fn set_start(s: &mut PositionSet) {
    s.bits = FIRST_BITS;
    s.room = FIRST_BITS;
    s.generation = 1;
    s.slots = vec![0; (SLOT << FIRST_BITS) as usize];
}
''','set_grow':'''/// Twice the slots: the positions move into the other table, under a new generation.
#[cold]
fn set_grow(s: &mut PositionSet) {
    let (size, before) = (SLOT << s.bits, s.generation);
    std::mem::swap(&mut s.slots, &mut s.spare);
    std::mem::swap(&mut s.room, &mut s.spare_room);
    s.bits += 1;
    if s.room < s.bits {
        s.slots = vec![0; (SLOT << s.bits) as usize];
        s.room = s.bits;
    }
    s.generation += 1;
    for i in (0..size as usize).step_by(SLOT as usize) {
        if (s.spare[i] >> 16) as i32 != before { continue; }
        let to = set_find(s, &s.spare, i as i32 + 1) as usize;
        s.slots[to] = (s.generation as u64) << 16 | (s.spare[i] & 0xFFFF);
        for j in 1..SLOT as usize { s.slots[to + j] = s.spare[i + j]; }
    }
}

'''}
RU_TAIL='''
// ==== 15. The rest of the interface ====

impl Position {
    /// Reads a FEN, or says why not: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or
    /// "checks" (the last five only when strict).
    pub fn read_fen(fen: &str, strict: bool) -> Result<Position, &'static str> {
        let mut p = Position::new();
        match read_fen_bytes(&mut p, fen.as_bytes(), fen.len() as i32, strict) {
            READ => Ok(p),
            why => Err(FEN_ERRORS[why as usize]),
        }
    }
}

impl Search {
    /// The memory of the searches: one for each thread, for any number of questions.
    pub fn memory() -> Search {
        let mut s = Search::new();
@STARTS@        s
    }
}

impl Game {
    /// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    /// fifty_moves and at threefold repetition with threefold; and at a dead position.
    pub fn from(p: &Position, fifty_moves: bool, threefold: bool) -> Game {
        let mut g = Game::new();
        g.search = Search::memory();
        game_open(&mut g, p, fifty_moves, threefold);
        g
    }
}
'''
def build(full):
    l=Rust(Unit(full)); body=l.run()
    for n in l.OWN: body=body.replace('@'+n+'@\n',RU_OWN.get(n,''))
    mg=''
    for n in('ROOK_MAGIC','BISHOP_MAGIC'):
        g=next(g for g in l.u.globals if g.name==n); q=[l.hexa(v)+',' for v in g.init]
        mg+=f'static {n}: [u64; 64] = [\n'+'\n'.join('    '+' '.join(q[i:i+5]) for i in range(0,64,5))+'\n];\n'
    t=RU_TABLES.replace('@MAGICS@',mg.rstrip('\n')).replace('static ROOK_MAGIC','const ROOK_MAGIC').replace('static BISHOP_MAGIC','const BISHOP_MAGIC')
    t=t.replace('@BITS@','''
/// How many bits a number below 512 has.
const fn small_counts() -> [u8; 512] {
    let mut table = [0; 512];
    let mut i = 0;
    while i < 512 {
        table[i] = i.count_ones() as u8;
        i += 1;
    }
    table
}
static BITS_IN: [u8; 512] = small_counts();
''' if full else '')
    i=body.index('// ==== 3. The position')
    k=['seen','drawn','rule_seen','rule_dead'] if full else ['seen']
    out=RU_HEAD%(', full version' if full else '')+body[:i].rstrip('\n')+'\n\n'+t+body[i:]+RU_TAIL.replace('@STARTS@',''.join(f'        set_start(&mut s.{x});\n' for x in k))
    for n in re.findall(r'^const ([A-Z_0-9]+): ',out,re.M):
        if len(re.findall(r'\b'+n+r'\b',out))==1: out=re.sub(r'^const '+n+r': .*\n','',out,flags=re.M)
    return re.sub(r'\n{3,}','\n\n',out)
ALLOW='''// The same steps in every language, whatever Rust would call them.
#![allow(clippy::assign_op_pattern, clippy::if_same_then_else, clippy::manual_range_contains, clippy::too_many_arguments)]
'''
def make_lock(v):
    full=v=='lock-full'; b=Rust(Unit(full,True)).run().rstrip()
    write('rust',v,'src/lib.rs',''.join('//! '+x+'\n' for x in about(full,116))+(ALLOW if full else ALLOW.replace('clippy::assign_op_pattern, clippy::if_same_then_else, ','').replace(', clippy::too_many_arguments',''))+'\n'+(RU_HEAD[RU_HEAD.index('#[inline(always)]'):] if full else '')+b+'''

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
pub fn from_fen(fen: &str) -> Pieces {
    let mut p = Pieces::default();
    read_pieces(&mut p, fen.as_bytes(), fen.len() as i32);
    p
}
''')
    write('rust',v,'rustfmt.toml','max_width = 120\n')
    format_(OUT[v]+'rust/src/lib.rs','rustfmt','--edition','2021','--config','max_width=120')
def engine(full):                          # the lock detector for the site's Rust engine, on its position's bitboards
    b=Rust(Unit.engine(full)).run().rstrip(); h=RU_HEAD[RU_HEAD.index('#[inline(always)]'):]
    b=b.replace('b: &[u64]','b: &[u64; 16]').replace('after: &mut [u64]','after: &mut [u64; 16]').replace('\nfn lock_board(','\npub(crate) fn lock_board(')
    for n in re.findall(r'^const ([A-Z_0-9]+): ',b,re.M):
        if len(re.findall(r'\b'+n+r'\b',b))==1: b=re.sub(r'^const '+n+r': .*\n','',b,flags=re.M)
    b=re.sub(r'(?m)^(?:// .*\n)+(?=#\[|(?:pub\(crate\) )?(?:fn|struct|const|static) )',lambda m:re.sub(r'(?m)^// ','/// ',m[0]),b)       # the comments of a function belong to it
    return '''//! The lock detector itself'''+(', full version' if full else '')+''', on bitboards: of the sides in `ask` (1 White, 2 Black), those that can
//! never be mated because the pawns, kings and bishops are locked. Written by tools/arbiter/build.py from
//! tools/arbiter/source, the one source of the arbiter and of the lock detector in every language: edit it there.
//! lock.rs says when the ladder asks it; lock_reference.rs is the same detector written out set by set, to check it.
'''+(ALLOW if full else ALLOW.replace('clippy::assign_op_pattern, clippy::if_same_then_else, ','').replace(', clippy::too_many_arguments',''))+'\n'+(h if full else '')+b+'\n'
def make_engine(v): format_(write_engine(ENGINES[v][1],engine(v=='full')),'rustfmt','--edition','2021','--config','max_width=120')
def make(v):
    write('rust',v,'src/lib.rs',build(v=='full')); write('rust',v,'tests/mateless.rs',test('mateless.rs',v=='full',', move_rule'))
    write('rust',v,'rustfmt.toml','max_width = 120\n')
    for f in('src/lib.rs','tests/mateless.rs'): format_(OUT[v]+'rust/'+f,'rustfmt','--edition','2021','--config','max_width=120')
    write('rust',v,'Cargo.toml','[package]\nname = "mateless"\nversion = "0.1.0"\nedition = "2021"\n\n[profile.release]\ncodegen-units = 1\npanic = "abort"\n')
