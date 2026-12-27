from back import *
from cpp_go import tables, items
from files import *
import os, re
def signed(v): return v-(1<<64) if v>>63 else v
class Struct_(Lang):
    """Loops without continue and break: for languages that have none."""
    def jumps(l,ss):     # does this list hold a continue or a break of its own loop?
        return any(s.k in('continue','break') or (s.k=='if' and (l.jumps(s.a) or (s.b is not None and l.jumps(s.b)))) or (s.k=='block' and l.jumps(s.body)) for s in ss)
    def ends(l,ss):      # does every way through it end in a jump or a return?
        if not ss: return False
        s=ss[-1]
        return s.k in('continue','break','return') or (s.k=='if' and s.b is not None and l.ends(s.a) and l.ends(s.b))
    def flat(l,ss,go):   # the list without them; go: the variable a break clears, or None
        out=[]
        for i,s in enumerate(ss):
            if s.k=='continue': return out
            if s.k=='break':
                out.append(S('assign',s.line,l=X('var',BOOL,go),op='=',r=X('const',BOOL,False))); return out
            if s.k=='if' and (l.jumps(s.a) or (s.b is not None and l.jumps(s.b))):
                rest=ss[i+1:]; a,b=s.a,s.b or []
                if not rest: a2,b2=a,b
                elif l.ends(a): a2,b2=a,b+rest
                elif l.ends(b): a2,b2=a+rest,b
                else: raise Exception(('jump in the middle',s.line))
                a2,b2=l.flat(a2,go),l.flat(b2,go)
                c=s.c
                if not a2: a2,b2,c=b2,[],X('un',BOOL,'!',c)
                out.append(S('if',s.line,c=c,a=a2,b=b2 or None,elseif=bool(b2) and len(b2)==1 and b2[0].k=='if')); return out
            out.append(l.deep(s))
        return out
    def deep(l,s):
        if s.k=='if': return S('if',s.line,c=s.c,a=[l.deep(x) for x in s.a],b=[l.deep(x) for x in s.b] if s.b is not None else None,elseif=s.elseif)
        if s.k=='block': return S('block',s.line,body=[l.deep(x) for x in s.body])
        if s.k in('while','for'):
            b=s.body; go=None
            if l.hasbreak(b): go=l.fresh(BOOL,'go')
            b=l.flat(b,go) if l.jumps(b) else [l.deep(x) for x in b]
            if s.k=='while': return S('while',s.line,c=s.c,body=b,go=go)
            return S('for',s.line,v=s.v,a=s.a,rel=s.rel,b=s.b,step=s.step,body=b,go=go)
        return s
    def hasbreak(l,ss): return any(s.k=='break' or (s.k=='if' and (l.hasbreak(s.a) or (s.b is not None and l.hasbreak(s.b)))) for s in ss)

class Jvm(Lang):
    base=0; semi=''
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64:
            v=signed(v); return (str(v) if -10<v<10 else ('-0x%016X'%-v if v<0 else l.hexa(v)))+'L'
        return str(v)
    def rename_comment(l,t): return super().rename_comment(t)
    def split_params(l,f):      # parameters that change get a variable of their own
        out=[]
        for p in f.params:
            if p.mutated: q=V(p.name,p.ty,'param'); q.out=l.vname(p.name)+'0'; out.append((q,p))
            else: out.append((p,None))
        return out
class Kotlin(Jvm):
    reserved={'in','is','as','fun','val','var','when','object','class','out','this','package','interface','typealias','by','it','open'}
    T={INT:'Int',U64:'Long',BOOL:'Boolean',U8:'Byte',VOID:'Unit',TEXT:'String'}
    ARR={U64:'LongArray',INT:'IntArray',U8:'ByteArray',TEXT:'Array<String>'}
    def tname(l,t): return l.T[t] if isinstance(t,str) else (l.ARR.get(t[1]) or f'Array<{t[1][1]}>') if is_arr(t) else t[1]
    INFIX={'&':'and','|':'or','^':'xor','<<':'shl'}
    def unary(l,op,x,ty): return (l.atom(x)+'.inv()','atom') if op=='~' else (op+l.atom(x),'un')
    def bin64(l,op,p,q): return l.binint('>>>' if op=='>>' else op,p,q)
    def binint(l,op,p,q):
        s=l.INFIX.get(op) or {'>>':'shr','>>>':'ushr'}.get(op) or op
        return l.plain('>>' if op=='>>>' else op,p,q,s)
    def byte(l,x): return l.e(x)+'.toInt()','atom'
    def cast(l,ty,x): return l.atom(x)+{'int':'.toInt()','u64':'.toLong()','u8':'.toByte()'}[ty],'atom'
    def tern(l,ty,c,a,b): return f'if ({l.e(c)}) {l.side3(a)} else {l.side3(b,True)}','tern'
    def char(l,c): return str(c)
    def param(l,p): return l.var(p)+': '+l.tname(p.ty)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'java.lang.Long.numberOfTrailingZeros({a[0]})'
        if f=='count': return f'java.lang.Long.bitCount({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'throw IllegalStateException({a[0]})'
        if f in('grow_int','grow_u64'): return f'{l.atom(args[0])}.copyOf({a[2]})'
        return {'new_u64':'LongArray','new_int':'IntArray','new_u8':'ByteArray'}[f]+f'({a[0]})'
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v; k='var' if v.mutated else 'val'
        if s.n: l.w(f'val {l.var(v)} = {l.tname(v.ty)}({s.n})')
        elif is_struct(v.ty) and s.init is None: l.w(f'val {l.var(v)} = {v.ty[1]}()')
        else: l.w(f'{k} {l.var(v)} = {l.e(s.init)}')
    def s_assign(l,s):
        op=s.op; r=s.r
        if op in('&=','|=','^=','<<=','>>='):
            o=op[:-1]; e=l.bin64(o,s.l,r) if s.l.ty==U64 else l.binint(o,s.l,r); l.w(l.e(s.l)+' = '+e[0]); return
        if s.l.ty==U8 and r.op=='enum': l.w(l.e(s.l)+' = '+l.e(r)+'.toByte()'); return
        if op=='/=': l.w(l.e(s.l)+' /= '+l.e(r)); return
        super().s_assign(s)
    def s_for(l,s):
        v=l.var(s.v); a=l.side(s.a,'+'); b=l.side(s.b,'+')
        if s.rel=='>': r=f'{a} downTo {l.e(s.b)} + 1'
        elif s.rel=='>=': r=f'{a} downTo {b}'
        else: r=f'{a}{" until " if s.rel=="<" else ".."}{b}'
        if abs(s.step)>1: r+=f' step {abs(s.step)}'
        l.open_(f'for ({v} in {r})'); l.body(s.body); l.close_()
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{"private " if l.u.lock else ""}const val {n} = {v}')
    def d_global(l,g):
        vis='' if g.name in('REASON_NAMES','RESULT_NAMES') else 'private '
        if g.init is None: l.w(f'private val {g.out} = {l.tname(g.ty)}({g.n})')
        elif isinstance(g.init,list):
            f={U64:'longArrayOf',U8:'byteArrayOf',TEXT:'arrayOf'}[g.ty[1]]
            q=items(l,g)
            if g.ty[1]==U8: q=[x+'.toByte()' if not x.isdigit() else x for x in q]
            l.w(f'{vis}val {g.out} = {f}('); tables(l,q); l.w(')')
        else: l.w(f'private {"const val" if g.const else "var"} {g.out} = {l.lit(g.init,g.ty)}')
    def d_struct(l,s):
        l.w(f'{"private " if l.u.lock and s["name"]!="Pieces" else ""}class {s["name"]} {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=l.tname(f['ty'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'val {n} = arrayOf({", ".join([f["ty"][1][1]+"()"]*f["n"])})')
            elif f['n']: l.w(f'val {n} = {l.ARR.get(f["ty"][1]) or "BooleanArray"}({f["n"]})')
            elif is_arr(f['ty']): l.w(f'var {n} = {t}(0)')
            elif is_struct(f['ty']): l.w('val search = newSearch()' if n=='search' else f'var {n} = regions[0]' if f['ptr'] else f'val {n} = {t}()')
            else: l.w(f'var {n} = {l.lit(0,f["ty"])}')
            l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.w()
    def d_func(l,f):
        ps=l.split_params(f); r='' if f.ret==VOID else ': '+l.tname(f.ret)
        l.open_(f'{"private " if f.static else ""}fun {l.fnames[f.name]}({", ".join(l.param(p) for p,_ in ps)}){r}')
        for p,q in ps:
            if q: l.w(l.IND+f'var {l.var(q)} = {l.var(p)}')
        l.body(f.body); l.close_(); l.w()
Kotlin.ARR[BOOL]='BooleanArray'
KT_HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A Long is a set of squares, bit 0 = a1.
package mateless

'''
KT_TAIL='''
// ==== 15. The rest of the interface ====

/** Reads a FEN. Throws IllegalArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
    "pieces", "promo", "captures" or "checks" (the last five only when strict). */
fun readFen(fen: String, strict: Boolean = true): Position {
    val text = ByteArray(fen.length) { if (fen[it].toInt() < 128) fen[it].toByte() else 1 }
    val p = Position()
    val why = readFenBytes(p, text, text.size, strict)
    if (why != READ) throw IllegalArgumentException(FEN_ERRORS[why])
    return p
}

/** The memory of the searches: one for each thread, for any number of questions. */
fun newSearch(): Search {
    val s = Search()
@STARTS@    return s
}

/** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    fiftyMoves and at threefold repetition with threefold; and at a dead position. */
fun newGame(p: Position, fiftyMoves: Boolean = false, threefold: Boolean = false): Game {
    val g = Game()
    gameOpen(g, p, fiftyMoves, threefold)
    return g
}
'''
class Scala(Struct_,Jvm):
    base=1; IND='  '
    reserved={'type','val','var','object','class','match','case','def','with','extends','final','implicit','lazy','new','this','yield','forSome'}
    T={INT:'Int',U64:'Long',BOOL:'Boolean',U8:'Byte',VOID:'Unit',TEXT:'String'}
    def prepare(l):
        for f in l.u.funcs: f.body=[l.deep(s) for s in f.body]
        l.unique_loops()
    def tname(l,t): return l.T[t] if isinstance(t,str) else f'Array[{l.tname(t[1])}]' if is_arr(t) else t[1]
    def bin64(l,op,p,q): return l.plain('>>',p,q,'>>>') if op=='>>' else l.plain(op,p,q)
    def index(l,o,i): return l.atom(o)+'('+l.e(i)+')'
    def byte(l,x): return l.e(x)+'.toInt','atom'
    def cast(l,ty,x): return l.atom(x)+{'int':'.toInt','u64':'.toLong','u8':'.toByte'}[ty],'atom'
    def tern(l,ty,c,a,b): return f'if ({l.e(c)}) {l.side3(a)} else {l.side3(b,True)}','tern'
    def param(l,p): return l.var(p)+': '+l.tname(p.ty)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'java.lang.Long.numberOfTrailingZeros({a[0]})'
        if f=='count': return f'java.lang.Long.bitCount({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'throw new IllegalStateException({a[0]})'
        if f in('grow_int','grow_u64'): return f'java.util.Arrays.copyOf({a[0]}, {a[2]})'
        return {'new_u64':'new Array[Long]','new_int':'new Array[Int]','new_u8':'new Array[Byte]'}[f]+f'({a[0]})'
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v; k='var' if v.mutated else 'val'
        if s.n: l.w(f'val {l.var(v)} = new {l.tname(v.ty)}({s.n})')
        elif is_struct(v.ty) and s.init is None: l.w(f'val {l.var(v)} = new {v.ty[1]}')
        else: l.w(f'{k} {l.var(v)} = {l.e(s.init)}')
    def assign(l,x,op,r):
        if x.ty==U8 and r.op=='enum': return l.e(x)+' = '+l.e(r)+'.toByte'
        if op!='=' and r.op=='tern': return l.e(x)+' '+op+' '+l.atom(r)
        return l.e(x)+' '+op+' '+l.e(r)
    def s_while(l,s):
        go=getattr(s,'go',None)
        if go: l.w(f'var {l.var(go)} = true')
        c=l.e(s.c) if not go else l.var(go) if s.c.op=='const' else l.var(go)+' && '+l.side(s.c,'&&')
        l.open_(f'while ({c})'); l.body(s.body); l.close_()
    def s_for(l,s):
        go=getattr(s,'go',None); v=l.var(s.v)
        l.w(f'var {v} = {l.e(s.a)}')
        if go: l.w(f'var {l.var(go)} = true')
        l.open_(f'while ({l.var(go)+" && " if go else ""}{v} {s.rel} {l.side(s.b,"cmp")})'); l.body(s.body); l.w(l.IND+f'{v} {"+=" if s.step>0 else "-="} {abs(s.step)}'); l.close_()
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{"private " if l.u.lock else ""}final val {n} = {v}')
    def d_global(l,g):
        vis='' if g.name in('REASON_NAMES','RESULT_NAMES') else 'private '
        if g.init is None: l.w(f'private val {g.out} = new {l.tname(g.ty)}({g.n})')
        elif isinstance(g.init,list): l.w(f'{vis}val {g.out}: {l.tname(g.ty)} = Array('); tables(l,items(l,g)); l.w(')')
        else: l.w(f'private {"final val" if g.const else "var"} {g.out} = {l.lit(g.init,g.ty)}')
    def d_struct(l,s):
        l.w(f'{"private " if l.u.lock and s["name"]!="Pieces" else ""}final class {s["name"]} {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=l.tname(f['ty'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'val {n} = Array({", ".join(["new "+f["ty"][1][1]]*f["n"])})')
            elif f['n']: l.w(f'val {n} = new {t}({f["n"]})')
            elif is_arr(f['ty']): l.w(f'var {n}: {t} = _')
            elif is_struct(f['ty']): l.w('val search: Search = newSearch()' if n=='search' else f'var {n}: {t} = _' if f['ptr'] else f'val {n} = new {t}')
            else: l.w(f'var {n} = {l.lit(0,f["ty"])}')
            l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.w()
    def d_func(l,f):
        ps=l.split_params(f)
        l.open_(f'{"private " if f.static else ""}def {l.fnames[f.name]}({", ".join(l.param(p) for p,_ in ps)}): {l.tname(f.ret)} =')
        for p,q in ps:
            if q: l.w(l.IND+f'var {l.var(q)} = {l.var(p)}')
        l.body(f.body); l.close_(); l.w()
SC_HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A Long is a set of squares, bit 0 = a1.
object Mateless {

'''
SC_TAIL='''
  // ==== 15. The rest of the interface ====

  /** Reads a FEN. Throws IllegalArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
    * "pieces", "promo", "captures" or "checks" (the last five only when strict). */
  def readFen(fen: String, strict: Boolean = true): Position = {
    val text = fen.map(c => if (c < 128) c.toByte else 1.toByte).toArray
    val p = new Position
    val why = readFenBytes(p, text, text.length, strict)
    if (why != READ) throw new IllegalArgumentException(FEN_ERRORS(why))
    p
  }

  /** The memory of the searches: one for each thread, for any number of questions. */
  def newSearch(): Search = {
    val s = new Search
@STARTS@    s
  }

  /** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    * fiftyMoves and at threefold repetition with threefold; and at a dead position. */
  def newGame(p: Position, fiftyMoves: Boolean = false, threefold: Boolean = false): Game = {
    val g = new Game
    gameOpen(g, p, fiftyMoves, threefold)
    g
  }
}
'''
def make_lock(v):
    full=v=='lock-full'; head=''.join('// '+x+'\n' for x in about(full))
    l=Kotlin(Unit(full,True)); l.level=1; b=l.run().rstrip()
    write('kotlin',v,'Lock.kt',head+f'''object Lock {{

{b}

    /** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
    fun fromFen(fen: String): Pieces {{
        val p = Pieces()
        readPieces(p, fen.toByteArray(Charsets.ISO_8859_1), fen.length)
        return p
    }}
}}
''')
    l=Scala(Unit(full,True)); l.level=1; b=l.run().rstrip()
    write('scala',v,'Lock.scala',head+f'''object Lock {{

{b}

  /** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
  def fromFen(fen: String): Pieces = {{
    val p = new Pieces
    readPieces(p, fen.getBytes("ISO-8859-1"), fen.length)
    p
  }}
}}
''')
def make(v):
    full=v=='full'; k=['seen','drawn','ruleSeen','ruleDead'] if full else ['seen']; F=', full version' if full else ''
    l=Kotlin(Unit(full)); b=l.run()
    write('kotlin',v,'Mateless.kt',KT_HEAD%F+b+KT_TAIL.replace('@STARTS@',''.join(f'    setStart(s.{x})\n' for x in k))); write('kotlin',v,'Test.kt',test('Test.kt',full))
    l=Scala(Unit(full)); l.level=1; b=l.run()
    write('scala',v,'Mateless.scala',SC_HEAD%F+b+SC_TAIL.replace('@STARTS@',''.join(f'    setStart(s.{x})\n' for x in k))); write('scala',v,'Test.scala',test('Test.scala',full))
