import sys
from back import *
from files import *
class Java(Lang):
    base=1
    reserved={'final','int','long','switch','case','new','this','class','static','byte','char','double','short','default','package','native'}
    T={INT:'int',U64:'long',BOOL:'boolean',U8:'byte',VOID:'void',TEXT:'String'}
    def tname(l,t): return l.T[t] if isinstance(t,str) else l.tname(t[1])+'[]' if is_arr(t) else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return (l.hexa(v) if v>9 else str(v))+('L' if v>9 or True else '')
        return str(v)
    def unsigned(l,p,q): return l.plain('>>',p,q,'>>>')
    def bin64(l,op,p,q): return l.unsigned(p,q) if op=='>>' else l.plain(op,p,q)
    def cast(l,ty,x): return '('+l.tname(ty)+') '+l.atom(x),'un'
    def ex(l,x):
        t,k=super().ex(x)
        return (t,'shift') if x.op=='cast' else (t,k)     # a cast binds tighter, but reads better alone
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'Long.numberOfTrailingZeros({a[0]})'
        if f=='count': return f'Long.bitCount({a[0]})'
        if f=='multiply': return l.atom(args[0])+' * '+l.atom(args[1])
        if f=='stop': return f'throw new IllegalStateException({a[0]})'
        if f=='new_u64': return f'new long[{a[0]}]'
        if f=='new_int': return f'new int[{a[0]}]'
        if f=='new_u8': return f'new byte[{a[0]}]'
        if f in('grow_int','grow_u64'): return f'Arrays.copyOf({a[0]}, {a[2]})'
        return None
    def call(l,f,args):
        if f=='multiply': return '('+l.platform(f,args)+')'
        return super().call(f,args)
    def s_call(l,s):
        if s.e.a[0].startswith('drop_'): return
        super().s_call(s)
    def newarr(l,t,n): return f'new {l.tname(t)}[{n}]'
    def newstruct(l,n): return f'new {n}()'
    def d_enum(l,d):
        for n,v,line in d['items']: l.w(f'{"private" if l.u.lock else "public"} static final int {l.ename(n)} = {v};')
    def d_global(l,g):
        t=l.tname(g.ty)
        if g.init is None: l.w(f'private static final {t} {g.out} = {l.newarr(g.ty[1],g.n)};')
        elif isinstance(g.init,list):
            q=[('"'+x+'"' if g.ty==Arr(TEXT) else x if isinstance(x,str) else l.lit(x,g.ty[1])) for x in g.init]
            l.w(f'{"public" if g.ty==Arr(TEXT) else "private"} static final {t} {g.out} = {{'); l.table(q); l.w('};')
        else: l.w(f'private static {"final " if g.const else ""}{t} {g.out} = {l.lit(g.init,g.ty)};')
    def table(l,q):
        line=''
        for i,x in enumerate(q):
            x+=', ' if i<len(q)-1 else ''
            if len(line)+len(x)>l.WIDTH-l.level*4-6: l.w(l.IND+line.rstrip()); line=''
            line+=x
        l.w(l.IND+line.rstrip())
    def d_struct(l,s):
        l.w(f'{"private" if l.u.lock and s["name"]!="Pieces" else "public"} static final class {s["name"]} {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); t=l.tname(f['ty']); n=l.field(f['name'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'final {t} {n} = {{{", ".join(["new "+f["ty"][1][1]+"()"]*f["n"])}}};')
            elif f['n']: l.w(f'public final {t} {n} = {l.newarr(f["ty"][1],f["n"])};')
            elif is_struct(f['ty']): l.w(f'{"public final" if not f["ptr"] else ""} {t} {n} = {l.first(s["name"],f)};'.strip())
            else: l.w(f'public {t} {n};')
            l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.w()
    def first(l,s,f):
        if f['ptr'] and f['name']=='region': return 'regions[0]'
        return l.newstruct(f['ty'][1])
    def d_func(l,f):
        pub='private' if f.static else 'public'
        l.open_(f'{pub} static {l.tname(f.ret)} {l.fnames[f.name]}({l.params(f)})'); l.body(f.body); l.close_(); l.w()
    def s_return(l,s): super().s_return(s)
    def close_all(l): pass
HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A long is a set of squares, bit 0 = a1.
import java.nio.charset.StandardCharsets;
%s
public final class Mateless {
    private Mateless() { }

'''
TAIL='''
    // ==== 15. The rest of the interface ====

    /** Reads a FEN. Throws IllegalArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
        "pieces", "promo", "captures" or "checks" (the last five only when strict). */
    public static Position readFen(String fen, boolean strict) {
        byte[] text = new byte[fen.length()];
        for (int i = 0; i < text.length; i++) text[i] = fen.charAt(i) < 128 ? (byte) fen.charAt(i) : 1;
        Position p = new Position();
        int why = readFenBytes(p, text, text.length, strict);
        if (why != READ) throw new IllegalArgumentException(FEN_ERRORS[why]);
        return p;
    }

    /** The memory of the searches: one for each thread, for any number of questions. */
    public static Search newSearch() {
        Search s = new Search();
@STARTS@        return s;
    }

    /** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
        fiftyMoves and at threefold repetition with threefold; and at a dead position. */
    public static Game newGame(Position p, boolean fiftyMoves, boolean threefold) {
        Game g = new Game();
        g.search = newSearch();
        gameOpen(g, p, fiftyMoves, threefold);
        return g;
    }
}
'''
def build(full):
    u=Unit(full); l=Java(u); l.level=1; body=l.run()
    starts=''.join(f'        setStart(s.{x});\n' for x in (['seen','drawn','ruleSeen','ruleDead'] if full else ['seen']))
    return HEAD%(', full version' if full else '','import java.util.Arrays;\n' if full else '')+body+TAIL.replace('@STARTS@',starts)
LOCK_TAIL='''
    /** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
    public static Pieces fromFen(String fen) {
        Pieces p = new Pieces();
        readPieces(p, fen.getBytes(StandardCharsets.ISO_8859_1), fen.length());
        return p;
    }
}
'''
def make_lock(v):
    full=v=='lock-full'; l=Java(Unit(full,True)); l.level=1; body=l.run()
    head=''.join('// '+x+'\n' for x in about(full))+'import java.nio.charset.StandardCharsets;\n\npublic final class Lock {\n    private Lock() { }\n\n'
    write('java',v,'Lock.java',head+body.rstrip('\n')+'\n'+LOCK_TAIL)
def make(v):
    write('java',v,'Mateless.java',build(v=='full')); write('java',v,'Test.java',test('Test.java',v=='full'))
