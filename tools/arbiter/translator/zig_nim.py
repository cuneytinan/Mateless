from back import *
from cpp_go import tables, items
from files import *
import os, re
class Zig(Lang):
    base=0
    AND='and'; OR='or'
    reserved={'fn','var','const','struct','enum','union','error','test','and','or','if','else','while','for','switch','try','catch','defer','return','break','continue','pub','inline','align','allowzero','anytype','type','i','u'}-{'i','u'}
    T={INT:'i32',U64:'u64',BOOL:'bool',U8:'u8',VOID:'void',TEXT:'[]const u8'}
    def fname(l,n): return l.safe(camel(n))
    def vname(l,n): return l.safe(n)
    def field(l,n): return l.safe(n)
    def gname(l,n): return n
    def prepare(l):
        taken={g.name for g in l.u.globals}|set(l.fnames.values())|{'bit','count','lsb','at','by','bits','low','wide','by5','allocate','enlarge','std','allocator'}|{s for s in l.u.struct}
        for f in l.u.funcs:
            used=set()
            for v in f.params+f.locals:     # no name twice in one function where the scopes could meet, none of a global
                n=v.name; k=2
                base=n
                while n in taken or (n in used and v not in f.params and (getattr(v,'loop',False) or l.clash(f,v,n))): n=base+'_'+str(k); k+=1
                used.add(n); v.out=l.vname(n)
    def clash(l,f,v,n): return True
    def tname(l,t,const=False): return l.T[t] if isinstance(t,str) else '[]'+('const ' if const else '')+l.tname(t[1]) if is_arr(t) else '*'+('const ' if const else '')+t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64 and v>9: return l.hexa(v)
        return str(v)
    def char(l,c): return "'"+chr(c)+"'"
    def idx(l,i):
        if i.op=='const': return str(i.a[0])
        return 'at('+l.e(i)+')'
    def byte(l,x): return '@as(i32, '+l.e(x)+')','atom'
    def cast(l,ty,x):
        if ty==INT: return 'low('+l.e(x)+')','atom'
        if ty==U64: return '@intCast('+l.e(x)+')' if False else 'wide('+l.e(x)+')','atom'
        return '@intCast('+l.e(x)+')','atom'
    def plain(l,op,p,q,show=None):
        if op in('<<','>>') and q.op!='const': return l.atom(p)+' '+op+' '+('by(' if p.ty==U64 else 'by5(')+l.e(q)+')','shift'
        if op in('+','-','*') and p.ty==U64: show=op+'%'
        if op=='/': return f'@divTrunc({l.e(p)}, {l.e(q)})','atom'
        if op=='%': return f'@rem({l.e(p)}, {l.e(q)})','atom'
        return super().plain(op,p,q,show)
    def tern(l,ty,c,a,b):
        t=f'if ({l.e(c)}) {l.side3(a)} else {l.side3(b,True)}'
        return (f'@as({l.tname(ty)}, {t})','atom') if ty in(INT,U64) and all(x.op in('const','un') and (x.op=='const') for x in (a,b)) else (t,'tern')
    def binint(l,op,p,q):
        if op=='<<' and p.op=='const': return '@as(i32, '+str(p.a[0])+') << '+('by5('+l.e(q)+')' if q.op!='const' else l.e(q)),'shift'
        return l.plain(op,p,q)
    def isptr(l,x):
        if x.op=='var': return x.a[0].kind=='param' or x.a[0].ptr
        if x.op=='field': return x.a[2]['ptr']
        return False
    def arg(l,x):
        if is_arr(x.ty) and ((x.op=='field' and x.a[2]['n']) or (x.op=='var' and getattr(x.a[0],'n',None))): return '&'+l.e(x)
        if is_struct(x.ty) and not l.isptr(x): return '&'+l.e(x)
        return l.e(x)
    def param(l,p): return l.var(p)+('_in' if p.mutated else '')+': '+('Pieces' if p.ty==Str('Pieces') and p.const else l.tname(p.ty,p.const))
    def call(l,f,args):        # the pieces are read as a value, and written through a pointer
        ps=next((g.params for g in l.u.funcs if g.name==f),[])
        if ps and ps[0].ty==Str('Pieces') and ps[0].const: return l.fnames[f]+'('+', '.join([l.e(args[0])+('' if args[0].a[0].const else '.*')]+[l.arg(x) for x in args[1:]])+')'
        return super().call(f,args)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'lsb({a[0]})'
        if f=='count': return f'count({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' *% '+l.atom(args[1])+')'
        if f=='stop': return f'@panic({a[0]})'
        if f.startswith('new_'): return f'allocate({dict(new_u64="u64",new_int="i32",new_u8="u8")[f]}, {a[0]})'
        if f.startswith('grow_'): return f'enlarge({dict(grow_u64="u64",grow_int="i32")[f]}, {a[0]}, {a[2]})'
        if f.startswith('drop_'): return f'allocator.free({a[0]})'
    def s_call(l,s):
        f=s.e.a[0]; r=l.u.fsig[f][0]
        l.w(('_ = ' if r!=VOID else '')+l.e(s.e)+';')
    def s_decl(l,s):
        v=s.v; k='var' if v.mutated or (s.init is None) else 'const'
        if s.n: l.w(f'var {l.var(v)}: [{s.n}]{l.tname(v.ty[1])} = undefined;')
        elif is_struct(v.ty) and s.init is None: l.w(f'var {l.var(v)}: {v.ty[1]} = undefined;')
        elif is_struct(v.ty) or is_arr(v.ty): l.w(f'{k} {l.var(v)} = {l.arg(s.init)};')
        else: l.w(f'{k} {l.var(v)}: {l.tname(v.ty)} = {l.e(s.init)};')
    def assign(l,x,op,r):
        if x.ty==U64 and op in('+=','-='): op=op[0]+'%='
        if op=='/=': return l.e(x)+' = '+f'@divTrunc({l.e(x)}, {l.e(r)})'
        if x.op=='field' and x.a[2]['ptr'] and is_struct(x.ty): return l.e(x)+' = '+l.arg(r)
        return l.e(x)+' '+op+' '+l.e(r)
    def s_for(l,s):
        v=l.var(s.v); l.w(f'var {v}: i32 = {l.e(s.a)};')
        l.open_(f'while ({v} {s.rel} {l.side(s.b,"cmp")}) : ({v} {"+=" if s.step>0 else "-="} {abs(s.step)})'); l.body(s.body); l.close_()
    def s_if(l,s): super().s_if(s)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{"" if l.u.lock else "pub "}const {n}: i32 = {v};')
    def d_global(l,g):
        t=l.tname(g.ty[1]) if is_arr(g.ty) else l.tname(g.ty); pub='pub ' if g.name in('REASON_NAMES','RESULT_NAMES') else ''
        if g.init is None: l.w(f'var {g.out}: [{g.n}]{t} = @splat(0);')
        elif isinstance(g.init,list): l.w(f'{pub}const {g.out} = [_]{t}{{'); q=items(l,g); q[-1]+=','; tables(l,q); l.w('};')
        else: l.w(f'{"const" if g.const else "var"} {g.out}: {t} = {l.lit(g.init,g.ty)};')
    def d_struct(l,s):
        l.w(f'{"" if l.u.lock and s["name"]!="Pieces" else "pub "}const {s["name"]} = struct {{'); l.level+=1; small=s['name'] in SMALL
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name'])
            t=l.tname(f['ty'][1] if is_arr(f['ty']) else f['ty']).lstrip('*'); 
            if f['n']: z='' if small else ' = @splat(.{})' if is_struct(f['ty'][1]) else ' = @splat(false)' if t=='bool' else ' = @splat(0)'; l.w(f'{n}: [{f["n"]}]{t}{z},')
            elif is_arr(f['ty']): l.w(f'{n}: []{t} = &.{{}},')
            elif is_struct(f['ty']): l.w(f'{n}: *{t}'+(' = undefined' if f['name']=='region' else '')+',' if f['ptr'] else f'{n}: {t} = .{{}},')
            else: l.w(f'{n}: {t}{"" if small else " = "+l.lit(int(n=="white_to_move"),f["ty"])},')
            l.tail(f['line'],at)
        l.level-=1; l.w('};'); l.w()
    def d_func(l,f):
        r=l.tname(f.ret).lstrip('*'); l.open_(f'{"" if f.static else "pub "}{"inline " if f.inline else ""}fn {l.fnames[f.name]}({l.params(f)}) {r}')
        for p in f.params:
            if p.mutated: l.w(l.IND+f'var {l.var(p)} = {l.var(p)}_in;')
        l.body(f.body); l.close_(); l.w()
ZI_HEAD='''//! Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
//! Bitboards, magic bitboards, moves made and taken back in place. A u64 is a set of squares, bit 0 = a1.
const std = @import("std");

/// Where the searches' memory comes from; set another one before the first call if you like.
pub var allocator: std.mem.Allocator = std.heap.smp_allocator;

inline fn lsb(w: u64) i32 {
    return @ctz(w);
}
inline fn count(w: u64) i32 {
    return @popCount(w);
}
/// A square as an index, and as a shift.
inline fn at(i: i32) usize {
    return @intCast(i);
}
inline fn by(i: i32) u6 {
    return @intCast(i);
}
%sinline fn low(w: u64) i32 {
    return @intCast(w);
}
inline fn wide(i: i32) u64 {
    return @intCast(i);
}
fn allocate(comptime T: type, n: i32) []T {
    const a = allocator.alloc(T, at(n)) catch @panic("out of memory");
    @memset(a, 0);
    return a;
}
%s
'''
ZI_BY5='''inline fn by5(i: i32) u5 {
    return @intCast(i);
}
'''
ZI_GROW='''fn enlarge(comptime T: type, a: []T, n: i32) []T {
    const b = allocate(T, n);
    @memcpy(b[0..a.len], a);
    allocator.free(a);
    return b;
}
'''
ZI_TAIL='''
// ==== 15. The rest of the interface ====

/// Why a FEN is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or "checks"
/// (the last five only when strict).
pub const FenError = error{ Syntax, Kings, Pawnrank, Oppcheck, Pawns, Pieces, Promo, Captures, Checks };

/// Reads a FEN. The first call fills the tables: with threads, read one FEN before they start.
pub fn readFen(fen: []const u8, strict: bool) FenError!Position {
    var p: Position = .{};
    if (fen.len > 1000000) return error.Syntax;
    return switch (readFenBytes(&p, fen, @intCast(fen.len), strict)) {
        READ => p,
        SYNTAX => error.Syntax,
        KINGS => error.Kings,
        PAWN_RANK => error.Pawnrank,
        OPPONENT_IN_CHECK => error.Oppcheck,
        PAWNS => error.Pawns,
        PIECES => error.Pieces,
        PROMOTED => error.Promo,
        CAPTURES => error.Captures,
        else => error.Checks,
    };
}

/// The memory of the searches: one for each thread, for any number of questions.
pub fn newSearch() *Search {
    const s = allocator.create(Search) catch @panic("out of memory");
    s.* = .{};
@STARTS@    return s;
}

pub fn freeSearch(s: *Search) void {
@FREES@    allocator.destroy(s);
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves
/// and at threefold repetition with threefold; and at a dead position. freeSearch(g.search) when it is over.
pub fn newGame(p: *const Position, fifty_moves: bool, threefold: bool) Game {
    var g: Game = .{ .search = newSearch() };
    gameOpen(&g, p, fifty_moves, threefold);
    return g;
}
'''
REG=['made','reach','hits','attack','moves','slot','flight','net','whole','front_at','fronts','places','place_slots','gap_at','gaps']
class Nim(Lang):
    base=0; IND='  '; line_comment='#'; semi=''; paren_cond=False; AND='and'; OR='or'; NOT='not '
    reserved={'from','end','out','var','let','const','proc','func','method','type','ref','ptr','object','of','in','is','not','and','or','xor','shl','shr','div','mod','block','case','when','while','for','if','else','elif','break','continue','return','yield','result','static','using','with','without','addr','nil','import','include','export','tuple','iterator','template','macro','converter','distinct','do','except','finally','try','raise','defer','discard','enum','bind','mixin','asm','as','interface','concept','cast'}
    T={INT:'int',U64:'uint64',BOOL:'bool',U8:'uint8',VOID:'',TEXT:'string'}
    OPS={'&':'and','|':'or','^':'xor','<<':'shl','>>':'shr','/':'div','%':'mod'}
    def prepare(l):
        l.unique_loops()
        taken={x.lower().replace('_','') for x in list(l.fnames.values())}
        for f in l.u.funcs:
            for v in f.params+f.locals:
                n=v.out or l.vname(v.name)
                if n.lower().replace('_','') in taken or n[-1]=='_' : n=n.rstrip('_')+'0'
                v.out=n
    def safe(l,n): return {'from':'source','end':'finish','out':'into','ref':'refr'}.get(n,n+'0') if n in l.reserved else n
    def tname(l,t,n=None): return l.T[t] if isinstance(t,str) else (f'array[{n}, {l.tname(t[1])}]' if n else f'seq[{l.tname(t[1])}]') if is_arr(t) else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return (l.hexa(v) if v>9 else str(v))+"'u64"
        return str(v)
    def char(l,c): return "ord('"+chr(c)+"')" if False else str(c)
    def unary(l,op,x,ty): return ('not ' if op=='~' else op)+l.atom(x),'nun' if op=='~' else 'un'
    def side(l,x,parent,right=False):
        t,k=l.ex(x)
        if k=='nun': return '('+t+')' if parent not in('&&','||') else t
        return super().side(x,parent,right)
    def ex(l,x):
        if x.op=='un' and x.a[0]=='!': return 'not '+l.atom(x.a[1]),'nun'
        return super().ex(x)
    def plain(l,op,p,q,show=None): return super().plain(op,p,q,show or l.OPS.get(op,op))
    def byte(l,x): return l.e(x)+'.int','atom'
    def cast(l,ty,x): return l.tname(ty)+'('+l.e(x)+')','atom'
    def tern(l,ty,c,a,b):
        t=f'if {l.e(c)}: {l.side3(a)} '
        while b.op=='tern': t+=f'elif {l.e(b.a[0])}: {l.side3(b.a[1])} '; b=b.a[2]
        return '('+t+f'else: {l.e(b)})','atom'
    def param(l,p):
        t=l.tname(p.ty)
        if is_arr(p.ty): t='openArray['+l.tname(p.ty[1])+']'; t=t if p.const else 'var '+t
        elif is_struct(p.ty) and (p.ty[1] in SMALL or p.ty[1]=='Pieces') and not p.const: t='var '+t
        return l.var(p)+('0' if p.mutated else '')+': '+t
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'countTrailingZeroBits({a[0]})'
        if f=='count': return f'countSetBits({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'raise newException(Defect, {a[0]})'
        if f.startswith('new_'): return f'newSeq[{dict(new_u64="uint64",new_int="int",new_u8="uint8")[f]}]({a[0]})'
        raise Exception(f)
    def s_call(l,s):
        f=s.e.a[0]
        if f.startswith('drop_'): return
        l.w(('discard ' if l.u.fsig[f][0]!=VOID else '')+l.e(s.e))
    def s_decl(l,s):
        v=s.v; k='var' if v.mutated or s.init is None else 'let'
        if s.n: l.w(f'var {l.var(v)}: {l.tname(v.ty,s.n)}')
        elif is_struct(v.ty) and s.init is None: l.w(f'var {l.var(v)}: {v.ty[1]}' if v.ty[1] in SMALL else f'let {l.var(v)} = {v.ty[1]}()')
        elif is_arr(v.ty):
            if s.init.op=='call' and s.init.a[0].startswith('new_'): l.w(f'var {l.var(v)} = {l.e(s.init)}')
            elif v.name=='old': l.w(f'let {l.var(v)} = move({l.e(s.init)})')
            else: l.w(f'template {l.var(v)}: untyped = {l.e(s.init)}')
        elif v.ty==INT and s.init.op=='enum': l.w(f'{k} {l.var(v)} = {l.e(s.init)}')
        else: l.w(f'{k} {l.var(v)} = {l.e(s.init)}')
    def s_assign(l,s):
        op=s.op; r=s.r; t=l.e(s.l)
        if r.op=='call' and r.a[0].startswith('grow_'): l.w(f'{t}.setLen({l.e(r.a[1][2])})'); return
        if op=='=' : l.w(f'{t} = {l.e(r)}'+('.uint8' if s.l.ty==U8 and r.op=='enum' else '')); return
        if op in('+=','-=') and s.l.ty==INT and r.op=='const' and r.a[0]==1: l.w(('inc ' if op=='+=' else 'dec ')+t); return
        if op in('+=','-=','*='): l.w(f'{t} {op} {l.e(r)}'); return
        o=op[:-1]; l.w(t+' = '+(l.bin64(o,s.l,r) if s.l.ty==U64 else l.binint(o,s.l,r))[0])
    def body(l,ss):
        l.level+=1; n=len(l.out); l.st(ss)
        if all(x.strip().startswith('#') or not x.strip() for x in l.out[n:]): l.w('discard')
        l.level-=1
    def s_if(l,s):
        l.w('if '+l.e(s.c)+':'); l.body(s.a)
        while s.b is not None:
            if s.elseif and len(s.b)==1: s=s.b[0]; l.w('elif '+l.e(s.c)+':'); at=len(l.out)-1; l.body(s.a); l.tail(s.line,at)
            else: l.w('else:'); l.body(s.b); break
    def s_while(l,s): l.w('while '+l.e(s.c)+':'); l.body(s.body)
    def s_for(l,s):
        v=l.var(s.v); a=l.side(s.a,'+'); b=l.side(s.b,'+')
        if s.step==1: r=f'{a} {"..<" if s.rel=="<" else ".."} {b}'
        elif s.step>0: r=f'countup({l.e(s.a)}, {l.e(s.b)}{" - 1" if s.rel=="<" else ""}, {s.step})'
        else: r=f'countdown({l.e(s.a)}, {l.e(s.b)}{" + 1" if s.rel==">" else ""}, {-s.step})'
        l.w(f'for {v} in {r}:'); l.body(s.body)
    def s_block(l,s): l.w('block:'); l.body(s.body)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'const {n}{"" if l.u.lock else "*"} = {v}')
    def d_global(l,g):
        t=l.tname(g.ty[1] if is_arr(g.ty) else g.ty); st='*' if g.name in('REASON_NAMES','RESULT_NAMES') else ''
        if g.init is None: l.w(f'var {g.out}: array[{g.n}, {t}]')
        elif isinstance(g.init,list):
            q=items(l,g)
            if g.ty[1]==U8: q=[x+('.uint8' if not x.isdigit() else "'u8") for x in q]
            l.w(f'const {g.out}{st}: array[{len(q)}, {t}] = ['); tables(l,q); l.w(']')
        else: l.w(f'{"const" if g.const else "var"} {g.out} = {l.lit(g.init,g.ty)}')
    def d_struct(l,s):
        st='' if l.u.lock and s['name']!='Pieces' else '*'
        l.w(f'type {s["name"]}{st} = {"object" if s["name"] in SMALL or s["name"]=="Pieces" else "ref object"}'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); l.w(f'{l.field(f["name"])}{st}: {l.tname(f["ty"],f["n"])}'); l.tail(f['line'],at)
        l.level-=1; l.w()
    def d_proto(l,p):
        f=[f for f in l.u.funcs if f.name==p.name][0]; l.w(l.sig(f)); l.w()
    def sig(l,f): return f'proc {l.fnames[f.name]}{"" if f.static else "*"}({l.params(f)})'+(': '+l.tname(f.ret) if f.ret!=VOID else '')+(' {.inline.}' if f.inline else '')
    def d_func(l,f):
        l.w(l.sig(f)+' =')
        for p in f.params:
            if p.mutated: l.w(l.IND+f'var {l.var(p)} = {l.var(p)}0')
        l.body(f.body); l.w()
NI_HEAD='''# Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
# Bitboards, magic bitboards, moves made and taken back in place. A uint64 is a set of squares, bit 0 = a1.
import std/bitops

{.push checks: off.}

'''
NI_TAIL='''
# ==== 15. The rest of the interface ====

proc newSearch*(): Search =
  ## The memory of the searches: one for each thread, for any number of questions.
  result = Search(@NEW@)
@STARTS@
proc readFen*(fen: string, strict = true): Position =
  ## Reads a FEN. Raises ValueError with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces",
  ## "promo", "captures" or "checks" (the last five only when strict).
  result = Position()
  let why = readFenBytes(result, fen.toOpenArrayByte(0, fen.high), fen.len, strict)
  if why != READ: raise newException(ValueError, FEN_ERRORS[why])

proc newGame*(p: Position, fiftyMoves = false, threefold = false): Game =
  ## Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  ## fiftyMoves and at threefold repetition with threefold; and at a dead position.
  result = Game(position: Position(), search: newSearch())
  gameOpen(result, p, fiftyMoves, threefold)
'''
def make_lock(v):
    full=v=='lock-full'; b=Zig(Unit(full,True)).run().rstrip(); used=lambda f:re.search(r'\b'+f+r'\(',b)
    top=ZI_HEAD[ZI_HEAD.index('inline fn lsb'):ZI_HEAD.index('fn allocate')]%(ZI_BY5 if used('by5') else '')
    top=re.sub(r'(?:///.*\n)?inline fn (\w+)\(.*\n.*\n}\n',lambda m:m[0] if used(m[1]) else '',top)
    write('zig',v,'lock.zig',''.join('//! '+x+'\n' for x in about(full,116))+'\n'+top+'\n'+b+'''

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
pub fn fromFen(fen: []const u8) Pieces {
    var p: Pieces = .{};
    readPieces(&p, fen, @intCast(@min(fen.len, 1000)));
    return p;
}
''')
    format_(OUT[v]+'zig/lock.zig','zig','fmt')
    b=Nim(Unit(full,True)).run().rstrip()
    write('nim',v,'lock.nim',''.join('# '+x+'\n' for x in about(full))+('import std/bitops\n' if full else '')+'''
{.push checks: off.}

'''+b+'''

proc fromFen*(fen: string): Pieces =
  ## The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
  readPieces(result, fen.toOpenArrayByte(0, fen.high), fen.len)
''')
def make(v):
    full=v=='full'; k=['seen','drawn','rule_seen','rule_dead'] if full else ['seen']; F=', full version' if full else ''
    l=Zig(Unit(full)); b=l.run()
    fr=''.join(f'    allocator.free(s.{x}.slots);\n' for x in k)+('    for (&s.clock.regions) |*r| if (r.started) {\n'+''.join(f'        allocator.free(r.{x});\n' for x in REG)+'    };\n' if full else '')
    write('zig',v,'mateless.zig',ZI_HEAD%(F,ZI_BY5,ZI_GROW if full else '')+b+ZI_TAIL.replace('@STARTS@',''.join(f'    setStart(&s.{x});\n' for x in k)).replace('@FREES@',fr)); write('zig',v,'test.zig',test('test.zig',full,', move_rule'))
    format_(OUT[v]+'zig/mateless.zig','zig','fmt')
    l=Nim(Unit(full)); b=l.run()
    new='position: Position(), '+', '.join(f'{camel(x)}: PositionSet()' for x in k)+(', rulePosition: Position(), clock: Clock(regions: [Region(), Region()])' if full else '')
    write('nim',v,'mateless.nim',NI_HEAD%F+b+NI_TAIL.replace('@STARTS@',''.join(f'  setStart(result.{camel(x)})\n' for x in k)).replace('@NEW@',new)); write('nim',v,'test.nim',test('test.nim',full))
