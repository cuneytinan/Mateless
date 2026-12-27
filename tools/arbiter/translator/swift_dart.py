from back import *
from cpp_go import tables, items
from files import *
from kotlin_scala import signed
import os, re
class Swift(Lang):
    base=0; semi=''; paren_cond=False
    reserved={'in','is','as','func','val','var','let','switch','case','class','struct','out','self','init','where','guard','repeat','extension','import','operator','protocol','default','defer'}
    T={INT:'Int',U64:'UInt64',BOOL:'Bool',U8:'UInt8',VOID:'Void',TEXT:'String'}
    def prepare(l):
        dis=set()
        def walk(ss):
            for s in ss:
                if s.k=='call': dis.add(s.e.a[0])
                for k in('a','b','body'):
                    if s.k in('if','while','for','block') and isinstance(getattr(s,k,None),list): walk(getattr(s,k))
        for f in l.u.funcs: walk(f.body)
        l.discard={f.name for f in l.u.funcs if f.name in dis and f.ret!=VOID}|{'game_play'}
    def tname(l,t): return l.T[t] if isinstance(t,str) else ('UnsafeMutablePointer<'+l.tname(t[1])+'>' if t[1]!=TEXT else '[String]') if is_arr(t) else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64 and v>9: return l.hexa(v)
        return str(v)
    def char(l,c): return str(c)
    def bin64(l,op,p,q): return l.plain(op,p,q,{'+':'&+','-':'&-','*':'&*','<<':'&<<','>>':'&>>'}.get(op,op)) if not (op in('<<','>>') and q.op=='const') else l.plain(op,p,q)
    def shiftarg(l,q): return l.e(q)
    def plain(l,op,p,q,show=None):
        if op in('<<','>>') and p.ty==U64 and q.op!='const': return l.atom(p)+' '+(show or op)+' UInt64(truncatingIfNeeded: '+l.e(q)+')','shift'
        return super().plain(op,p,q,show)
    def byte(l,x): return 'Int('+l.e(x)+')','atom'
    def cast(l,ty,x): return l.tname(ty)+'(truncatingIfNeeded: '+l.e(x)+')','atom'
    def small(l,x): return is_struct(x.ty) and x.ty[1] in SMALL
    def arg(l,x):
        if l.small(x): return '&'+l.e(x)
        return l.e(x)
    def param(l,p): return '_ '+l.var(p)+('0' if p.mutated else '')+': '+('inout ' if is_struct(p.ty) and (p.ty[1] in SMALL or (p.ty[1]=='Pieces' and not p.const)) else '')+l.tname(p.ty)
    def call(l,f,args):        # the pieces are read as a value, and written through &
        ps=next((g.params for g in l.u.funcs if g.name==f),[])
        if ps and ps[0].ty==Str('Pieces'): return l.fnames[f]+'('+', '.join(('&' if q.ty==Str('Pieces') and not q.const else '')+l.arg(x) for x,q in zip(args,ps))+')'
        return super().call(f,args)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return l.atom(args[0])+'.trailingZeroBitCount'
        if f=='count': return l.atom(args[0])+'.nonzeroBitCount'
        if f=='multiply': return '('+l.atom(args[0])+' &* '+l.atom(args[1])+')'
        if f=='stop': return f'fatalError({a[0]})'
        if f.startswith('new_'): return f'allocate({a[0]}, {dict(new_u64="UInt64",new_int="Int",new_u8="UInt8")[f]}(0))'
        if f.startswith('grow_'): return f'enlarge({a[0]}, {a[1]}, {a[2]}, 0)'
        if f.startswith('drop_'): return a[0]+'.deallocate()'
    def s_decl(l,s):
        v=s.v; k='var' if v.mutated or (is_struct(v.ty) and s.init is None and v.ty[1] in SMALL) else 'let'
        if s.n: l.w(f'let {l.var(v)} = allocate({s.n}, {l.tname(v.ty[1])}(0))'); l.w(f'defer {{ {l.var(v)}.deallocate() }}')
        elif is_struct(v.ty) and s.init is None: l.w(f'{k} {l.var(v)} = {v.ty[1]}()')
        elif v.ty==U64 and s.init.op=='const': l.w(f'{k} {l.var(v)}: UInt64 = {l.e(s.init)}')
        else: l.w(f'{k} {l.var(v)} = {l.e(s.init)}')
    def assign(l,x,op,r):
        if x.ty==U8 and r.op=='enum': return l.e(x)+' = UInt8('+l.e(r)+')'
        if x.ty==U64 and op in('+=','-='): op='&'+op
        return l.e(x)+' '+op+' '+l.e(r)
    def s_for(l,s):
        v=l.var(s.v); used=l.uses(s.body,s.v); n=v if used else '_'
        a=l.side(s.a,'+'); b=l.side(s.b,'+')
        if abs(s.step)==1 and s.rel=='<': r=f'{a}..<{b}'
        elif s.rel=='<=' and s.step==1: r=f'{a}...{b}'
        elif s.rel in('<','>'): r=f'stride(from: {l.e(s.a)}, to: {l.e(s.b)}, by: {s.step})'
        else: r=f'stride(from: {l.e(s.a)}, through: {l.e(s.b)}, by: {s.step})'
        l.open_(f'for {n} in {r}'); l.body(s.body); l.close_()
    def uses(l,ss,v):
        def inx(x): return isinstance(x,X) and ((x.op=='var' and x.a[0] is v) or any(inx(y) if isinstance(y,X) else any(inx(z) for z in y) if isinstance(y,list) else False for y in x.a))
        for s in ss:
            if any(inx(getattr(s,k,None)) for k in('c','l','r','e','init','a','b')): return True
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list) and l.uses(q,v): return True
        return False
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{"private" if l.u.lock else "public"} let {n} = {v}')
    def d_global(l,g):
        vis='public' if g.name in('REASON_NAMES','RESULT_NAMES') else 'private'
        if g.init is None: l.w(f'private var {g.out}: {l.tname(g.ty)}! = nil'); l.lazy=getattr(l,'lazy',[])+[g]
        elif isinstance(g.init,list) and g.n and g.n>=64 and l.u.lock: l.w(f'private let {g.out}: UnsafePointer<{l.tname(g.ty[1])}> = table(['); tables(l,items(l,g)); l.w('])')
        elif isinstance(g.init,list) and g.ty[1]!=TEXT and g.n and g.n>=64:
            l.w(f'private var {g.out}: {l.tname(g.ty)}! = nil'); l.w(f'private let {g.out}_VALUES: [{l.tname(g.ty[1])}] = ['); tables(l,items(l,g)); l.w(']'); l.lazy=getattr(l,'lazy',[])+[g]
        elif isinstance(g.init,list): l.w(f'{vis} let {g.out}: [{l.tname(g.ty[1])}] = ['); q=items(l,g); tables(l,[f'UInt8({x})' if g.ty[1]==U8 and not x.isdigit() else x for x in q]); l.w(']')
        else: l.w(f'private {"let" if g.const else "var"} {g.out}{": UInt64" if g.ty==U64 else ""} = {l.lit(g.init,g.ty)}')
    def d_struct(l,s):
        small=s['name'] in SMALL or s['name']=='Pieces'
        l.w(f'{"private" if l.u.lock and s["name"]!="Pieces" else "public"} {"struct" if small else "final class"} {s["name"]}{": Sendable" if s["name"]=="Pieces" else ""} {{'); l.level+=1; free=[]
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=l.tname(f['ty'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'let {n} = [{", ".join([f["ty"][1][1]+"()"]*f["n"])}]')
            elif f['n']: l.w(f'public let {n} = allocate({f["n"]}, {"false" if f["ty"][1]==BOOL else l.tname(f["ty"][1])+"(0)"})'); free.append(n)
            elif is_arr(f['ty']): l.w(f'var {n} = allocate(1, {l.tname(f["ty"][1])}(0))'); free.append(n)
            elif is_struct(f['ty']): l.w('let search = newSearch()' if n=='search' else f'lazy var {n} = regions[0]' if f['ptr'] else f'let {n} = {t}()')
            elif f['ty']==U64: l.w(f'public var {n}: UInt64 = 0')
            else: l.w(f'public var {n} = {l.lit(0,f["ty"])}')
            l.tail(f['line'],at)
        if not small or s['name']=='Pieces':
            l.w(); l.w('public init() { }')
            if free: l.w('deinit {'); [l.w(l.IND+n+'.deallocate()') for n in free]; l.w('}')
        l.level-=1; l.w('}'); l.w()
    def d_func(l,f):
        if f.name in l.discard: l.w('@discardableResult')
        if f.inline: l.w('@inline(__always)')
        r='' if f.ret==VOID else ' -> '+l.tname(f.ret)
        vis='private' if f.static else 'public'
        l.open_(f'{vis} func {l.fnames[f.name]}({", ".join(l.param(p) for p in f.params)}){r}')
        for p in f.params:
            if p.mutated: l.w(l.IND+f'var {l.var(p)} = {l.var(p)}0')
        if f.name=='build_tables':
            l.level+=1; first=f.body[0]; l.st([first])
            for g in l.lazy:
                l.w(f'{g.out} = allocate({g.n}, {l.tname(g.ty[1])}(0))')
                if g.init: l.w(f'for i in 0..<{g.n} {{ {g.out}[i] = {g.out}_VALUES[i] }}')
            l.level-=1; l.body(f.body[1:])
        else: l.body(f.body)
        l.close_(); l.w()
SW_HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A UInt64 is a set of squares, bit 0 = a1.

/// n numbers in a row, all `value`.
private func allocate<T>(_ n: Int, _ value: T) -> UnsafeMutablePointer<T> {
    let a = UnsafeMutablePointer<T>.allocate(capacity: n)
    a.initialize(repeating: value, count: n)
    return a
}
%s
'''
SW_GROW='''
/// The same numbers with room for n.
private func enlarge<T>(_ a: UnsafeMutablePointer<T>, _ old: Int, _ n: Int, _ value: T) -> UnsafeMutablePointer<T> {
    let b = allocate(n, value)
    b.update(from: a, count: old)
    a.deallocate()
    return b
}
'''
SW_TAIL='''
// ==== 15. The rest of the interface ====

/// Why a FEN is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or
/// "checks" (the last five only when strict).
public struct FenError: Error, CustomStringConvertible { public let description: String }

/// Reads a FEN, or throws a FenError. The first call fills the tables: with threads, read one FEN before they start.
public func readFen(_ fen: String, strict: Bool = true) throws -> Position {
    var text = Array(fen.utf8)
    let p = Position(), n = text.count
    let why = text.withUnsafeMutableBufferPointer { b in b.baseAddress.map { readFenBytes(p, $0, n, strict) } ?? SYNTAX }
    if why != READ { throw FenError(description: FEN_ERRORS[why]) }
    return p
}

/// The memory of the searches: one for each thread, for any number of questions.
public func newSearch() -> Search {
    let s = Search()
@STARTS@    return s
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fiftyMoves and at threefold repetition with threefold; and at a dead position.
public func newGame(_ p: Position, fiftyMoves: Bool = false, threefold: Bool = false) -> Game {
    let g = Game()
    gameOpen(g, p, fiftyMoves, threefold)
    return g
}
'''
class Dart(Lang):
    base=0; IND='  '
    def assign(l,x,op,r): return super().assign(x,'~/=' if op=='/=' else op,r)
    reserved={'in','is','as','out','var','final','switch','case','class','late','new','this','default','external','static','get','set','part','library','with','extends','on','show','hide'}
    T={INT:'int',U64:'int',BOOL:'bool',U8:'int',VOID:'void',TEXT:'String'}
    ARR={U64:'Uint64List',INT:'Int32List',U8:'Uint8List',TEXT:'List<String>',BOOL:'List<bool>'}
    def prepare(l):
        l.fnames={f.name:l.safe(('_' if f.static else '')+camel(f.name)) for f in l.u.funcs}
        for g in l.u.globals:
            if g.name not in('REASON_NAMES','RESULT_NAMES'): g.out='_'+camel(g.name)
    def tname(l,t): return l.T[t] if isinstance(t,str) else (l.ARR.get(t[1]) or f'List<{t[1][1]}>') if is_arr(t) else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64 and v>9: return l.hexa(v)
        return str(v)
    def char(l,c): return f'0x{c:02x}'
    def bin64(l,op,p,q): return l.plain('>>',p,q,'>>>') if op=='>>' else l.plain(op,p,q)
    def cast(l,ty,x): return l.ex(x)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'_lsb({a[0]})'
        if f=='count': return f'_count({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'throw StateError({a[0]})'
        if f in('grow_int','grow_u64'): return f'{l.ARR[INT if f=="grow_int" else U64]}({a[2]})..setAll(0, {a[0]})'
        return {'new_u64':'Uint64List','new_int':'Int32List','new_u8':'Uint8List'}[f]+f'({a[0]})'
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v; k='' if v.mutated else 'final '
        if s.n: l.w(f'final {l.var(v)} = {l.tname(v.ty)}({s.n});')
        elif is_struct(v.ty) and s.init is None: l.w(f'final {l.var(v)} = {v.ty[1]}();')
        else: l.w(f'{k}{l.tname(v.ty)} {l.var(v)} = {l.e(s.init)};')
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'const int {n} = {v};')
    def d_global(l,g):
        if g.init is None: l.w(f'final {g.out} = {l.tname(g.ty)}({g.n});')
        elif isinstance(g.init,list):
            if g.ty[1]==TEXT: l.w(f'const List<String> {g.out} = ['); tables(l,items(l,g)); l.w('];')
            else: l.w(f'final {g.out} = {l.tname(g.ty)}.fromList(['); tables(l,items(l,g)); l.w(']);')
        else: l.w(f'{"const " if g.const else ""}{l.tname(g.ty)} {g.out} = {l.lit(g.init,g.ty)};')
    def d_struct(l,s):
        l.w(f'class {s["name"]} {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=l.tname(f['ty'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'final {n} = [{", ".join([f["ty"][1][1]+"()"]*f["n"])}];')
            elif f['n']: l.w(f'final {n} = {"List.filled("+str(f["n"])+", false)" if f["ty"][1]==BOOL else t+"("+str(f["n"])+")"};')
            elif is_arr(f['ty']): l.w(f'{t} {n} = {t}(0);')
            elif is_struct(f['ty']): l.w('final Search search = newSearch();' if n=='search' else f'late {t} {n} = regions[0];' if f['ptr'] else f'final {n} = {t}();')
            else: l.w(f'{t} {n} = {l.lit(0,f["ty"])};')
            l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.w()
    def d_func(l,f):
        if f.inline: l.w("@pragma('vm:prefer-inline')")
        l.open_(f'{l.tname(f.ret)} {l.fnames[f.name]}({l.params(f)})'); l.body(f.body); l.close_(); l.w()
DA_HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A set of squares is an int of 64 bits, bit 0 = a1,
// so this runs natively and as WebAssembly, not where Dart is compiled to JavaScript.
// ignore_for_file: constant_identifier_names
import 'dart:typed_data';

final _lsbOf = Uint8List.fromList([
  0, 1, 2, 53, 3, 7, 54, 27, 4, 38, 41, 8, 34, 55, 48, 28, 62, 5, 39, 46, 44, 42, 22, 9, 24, 35, 59, 56, 49, 18, 29, 11,
  63, 52, 6, 26, 37, 40, 33, 47, 61, 45, 43, 21, 23, 58, 17, 10, 51, 25, 36, 32, 60, 20, 57, 16, 50, 31, 19, 15, 30, 14, 13, 12
]);

/// The lowest square of a set that is not empty.
@pragma('vm:prefer-inline')
int _lsb(int w) => _lsbOf[((w & -w) * 0x022FDD63CC95386D) >>> 58];

/// How many squares a set has.
int _count(int w) {
  w -= (w >>> 1) & 0x5555555555555555;
  w = (w & 0x3333333333333333) + ((w >>> 2) & 0x3333333333333333);
  return (((w + (w >>> 4)) & 0x0F0F0F0F0F0F0F0F) * 0x0101010101010101) >>> 56;
}

'''
DA_TAIL='''
// ==== 15. The rest of the interface ====

/// Reads a FEN. Throws a FormatException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
/// "pieces", "promo", "captures" or "checks" (the last five only when strict).
Position readFen(String fen, {bool strict = true}) {
  final text = Uint8List.fromList([for (final c in fen.codeUnits) c < 128 ? c : 1]);
  final p = Position();
  final why = _readFenBytes(p, text, text.length, strict);
  if (why != READ) throw FormatException(_FEN_ERRORS[why]);
  return p;
}

/// The memory of the searches: one for each isolate, for any number of questions.
Search newSearch() {
  final s = Search();
@STARTS@  return s;
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fiftyMoves and at threefold repetition with threefold; and at a dead position.
Game newGame(Position p, {bool fiftyMoves = false, bool threefold = false}) {
  final g = Game();
  _gameOpen(g, p, fiftyMoves, threefold);
  return g;
}
'''
LOCK_SW='''
/// n numbers in a row, all `value`.
private func allocate<T>(_ n: Int, _ value: T) -> UnsafeMutablePointer<T> {
    let a = UnsafeMutablePointer<T>.allocate(capacity: n)
    a.initialize(repeating: value, count: n)
    return a
}

/// These numbers in a row, for good.
private func table<T>(_ values: [T]) -> UnsafePointer<T> {
    let a = allocate(values.count, values[0])
    for i in 0..<values.count { a[i] = values[i] }
    return UnsafePointer(a)
}
'''
def make_lock(v):
    full=v=='lock-full'; head=''.join('// '+x+'\n' for x in about(full))
    reads,work,answers,fen=split_lock(Swift(Unit(full,True)).run())
    answers=re.sub(r'public func (\w+)\(_ p: Pieces, _ white: Bool\)',r'public func \1(_ p: Pieces, white: Bool)',answers).replace('public func','public static func')
    write('swift',v,'Lock.swift',head+f'''
public enum Lock {{
{indent(reads,'    ')}
{indent(answers,'    ')}
    /// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
    public static func fromFen(_ fen: String) -> Pieces {{
        var p = Pieces(), text = Array(fen.utf8)
        let n = text.count
        text.withUnsafeMutableBufferPointer {{ b in if let a = b.baseAddress {{ readPieces(&p, a, n) }} }}
        return p
    }}
}}

private typealias Pieces = Lock.Pieces
{LOCK_SW}
{work}
{fen}''')
    u=Unit(full,True); b=Dart(u).run(); names='|'.join([s for s in u.struct if s!='Pieces']+[n for k,d in u.order if k=='enum' for n,_,_ in d['items']])
    b=re.sub(r'(?<!//)(?<![\w])('+names+r')\b',r'_\1',b)
    top=DA_HEAD[DA_HEAD.index('final _lsbOf'):] if full else ''
    write('dart',v,'lock.dart',head+f'''// A set is an int of 64 bits: this runs natively and as WebAssembly, not where Dart is compiled to JavaScript.
// ignore_for_file: constant_identifier_names
import 'dart:typed_data';

{top}{b.rstrip()}

/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
Pieces fromFen(String fen) {{
  final p = Pieces();
  _readPieces(p, Uint8List.fromList(fen.codeUnits), fen.length);
  return p;
}}
''')
def make(v):
    full=v=='full'; k=['seen','drawn','ruleSeen','ruleDead'] if full else ['seen']; F=', full version' if full else ''
    l=Swift(Unit(full)); b=l.run()
    write('swift',v,'Mateless.swift',SW_HEAD%(F,SW_GROW if full else '')+b+SW_TAIL.replace('@STARTS@',''.join(f'    setStart(s.{x})\n' for x in k))); write('swift',v,'Test.swift',test('Test.swift',full))
    l=Dart(Unit(full)); b=l.run()
    write('dart',v,'mateless.dart',DA_HEAD%F+b+DA_TAIL.replace('@STARTS@',''.join(f'  _setStart(s.{x});\n' for x in k))); write('dart',v,'test.dart',test('test.dart',full))
