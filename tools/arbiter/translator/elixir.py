from functional import *
from halves import *
from files import *

import re, subprocess
def snake(n): return re.sub(r'(?<!^)([A-Z])',r'_\1',n).lower()
class K:      # an end to write: its text, and the variables it needs
    def __init__(k,text,needs): k.text=text; k.needs=set(needs)
class Elixir(Fun):
    base=0; IND='  '; line_comment='#'; WIDTH=118; PAIRS=True; FRESH=True
    reserved={'end','do','fn','in','not','and','or','when','after','else','rescue','catch','nil','true','false','def','if','case','elem','count','lsb','put_elem','div','rem','send','self','node','alias','import','use','require','record','map','search_'}
    OWN={'fill_magic','rook_from','bishop_from','build_tables','ray','rook_rays','bishop_rays','copy_position','set_start','set_clear','set_find','set_grow','set_has','set_put','set_tag','code_hash','place_hash','write_code','same_code','unmake',
         'perft','lines_of','write_moves','legal_moves','region_start','forget_places','region_open','make_rows','make_front','add_gap','may_leave','cover_net','make_gaps','find_place','helpers_stand','mate_in_time','rows_made'}
    TABLES={'knight_from','king_from','white_pawn_from','black_pawn_from','between','line_of','rook_open','bishop_open','bits_in','rook_mask','bishop_mask','rook_shift','bishop_shift','rook_at','bishop_at','slider_from','tables_built','ROOK_MAGIC','BISHOP_MAGIC'}
    MAPS={'history','rule_targets','rule_from','sets','found'}; ROWS={'reach':21,'hits':21}
    CODE='code'
    def isvalue(l,t): return True
    def fname(l,n): return (not l.u.lock and {'perft':'lines_from','legal_moves':'moves','cannot_be_mated':'prove','game_play':'play_move','game_can_claim':'may_claim','game_verdict':'verdict_of'}.get(n)) or l.safe(n)
    def vname(l,n): return l.safe(n)
    def field(l,n): return n
    def ename(l,n): return '@'+n.lower()
    def gname(l,n): return '@'+n.lower()
    def rename_comment(l,t): return Lang.rename_comment(l,t)
    def prepare(l):
        u=l.u
        if u.lock: l.OWN=l.TABLES=()
        for f in u.funcs:
            if f.name=='make': f.ret=VOID; assert f.body[-1].k=='return'; f.body.pop()
            if f.name=='write_code': f.params[1].const=False
        for f in u.funcs: l.f=f; f.body=l.values(f.body)
        l.inline_all(never=l.OWN)
        l.h=Halves(l,l.OWN)
        for f in u.funcs:
            if f.name not in l.OWN: l.f=f; f.body=l.sure_outs(f.body)
        l.f=None
        l.fs={f.name:f for f in u.funcs}
        for f in u.funcs: f.outs=[p for p in f.params if (is_struct(p.ty) or is_arr(p.ty)) and not p.const]; f.outonly=[]
        for f in u.funcs:
            if f.name in l.OWN: continue
            l.f=f; need=l.livein(f.body,set(),None,None); f.outonly=[p for p in f.outs if is_struct(p.ty) and p.ty[1] in VALUES and (p not in need or l.onlyset(f.body,p))]
        l.f=None
    # ---- records are values here: a copy is an assignment, a pointer into one is written out, a move taken back is the position before
    def values(l,ss):
        out=[]
        for s in ss:
            if s.k=='decl' and s.v.ptr and s.init is not None and not s.v.const: s.v.alias=l.unalias(s.init); continue
            if s.k=='assign' and s.l.op=='field' and s.l.a[1]=='region' and s.l.a[2]['ptr']: out.append(S('assign',s.line,l=X('field',INT,s.l.a[0],'region',s.l.a[2]),op='=',r=s.r.a[0].alias.a[1])); continue
            for k in('c','l','r','e','init','a','b'):
                x=getattr(s,k,None)
                if isinstance(x,X): setattr(s,k,l.unalias(x))
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list): setattr(s,k,l.values(q))
            if s.k=='for' and len(s.body)==1 and s.body[0].k=='assign' and s.body[0].op=='=':
                a,b=s.body[0].l,s.body[0].r
                if a.op=='index' and b.op=='index' and a.a[1].op=='var' and b.a[1].op=='var' and a.a[1].a[0] is s.v and b.a[1].a[0] is s.v:
                    out.append(S('assign',s.line,l=a.a[0],op='=',r=b.a[0])); continue
            if s.k=='decl' and s.init is not None and s.init.op=='call' and s.init.a[0]=='make':
                p=s.init.a[1][0]; s.v.ty=Str('Position'); out+=[S('decl',s.line,v=s.v,init=p,n=None),S('call',0,e=X('call',VOID,'make',s.init.a[1]))]; continue
            if s.k=='call' and s.e.a[0]=='make': s.e=X('call',VOID,*s.e.a)
            if s.k=='call' and s.e.a[0]=='unmake': p,q=s.e.a[1]; out.append(S('assign',s.line,l=p,op='=',r=X('var',Str('Position'),q.a[0]))); continue
            if s.k=='call' and s.e.a[0]=='copy_position': p,q=s.e.a[1]; out.append(S('assign',s.line,l=p,op='=',r=q)); continue
            if s.k=='call' and s.e.a[0]=='build_tables': continue
            if s.k=='call' and s.e.a[0]=='write_code':
                p,a,i=s.e.a[1]; s=S('assign',s.line,l=X('index','code',a,i),op='=',r=X('call','code','code_of',[p]))
            out.append(s)
        return out
    def unalias(l,x):
        if not isinstance(x,X): return x
        if x.op=='var' and getattr(x.a[0],'alias',None) is not None: return x.a[0].alias
        x=X(x.op,x.ty,*[l.unalias(y) if isinstance(y,X) else [l.unalias(z) for z in y] if isinstance(y,list) else y for y in x.a])
        if x.op=='field' and x.a[1]=='region' and x.a[2]['ptr']:
            regions=l.u.struct['Clock']['by']['regions']; return X('index',Str('Region'),X('field',Arr(Str('Region')),x.a[0],'regions',regions),X('field',INT,x.a[0],'region',x.a[2]))
        if x.op=='call' and x.a[0] in('set_has','set_put','set_tag'):
            q=x.a[1]; return X('call',x.ty,x.a[0],[q[0],X('index','code',q[1],q[2])]+q[3:])
        if x.op=='call' and x.a[0]=='same_code': q=x.a[1]; return X('bin',BOOL,'==',X('index','code',q[0],q[1]),X('index','code',q[0],q[2]))
        return x
    def slider(l,h,f,args,pre):
        if f in('rook_from','bishop_from') and not l.u.lock:
            p,q=h.fresh(),h.fresh(); pre.append(((p,q),X('slide','pair',f,args))); return X('var',W,p),X('var',W,q)
        return None
    # ---- calls that change something, where they may not be reached, get a statement of their own
    def outs_in(l,x):
        r=[]
        def go(y):
            if isinstance(y,(list,tuple)): [go(z) for z in y]
            elif isinstance(y,X):
                if y.op=='call' and y.a[0] in l.OUTF: r.append(y)
                go(y.a)
        go(x); return bool(r)
    @property
    def OUTF(l):
        if not hasattr(l,'_outf'): l._outf={f.name for f in l.u.funcs if any((is_struct(p.ty) or is_arr(p.ty)) and not p.const for p in f.params)}
        return l._outf
    def sure_outs(l,ss):
        out=[]
        def pull(x,pre):
            if not isinstance(x,X) or not l.outs_in(x): return x
            if x.op=='bin' and x.a[0] in('&&','||') and l.outs_in(x.a[2]):
                a=pull(x.a[1],pre); yes=x.a[0]=='&&'; v=l.fresh(BOOL); l.f.locals.append(v); pre.append(S('decl',0,v=v,init=X('const',BOOL,not yes),n=None))
                q=[]; b=pull(x.a[2],q); pre.append(S('if',0,c=a if yes else X('un',BOOL,'!',a),a=q+[S('assign',0,l=X('var',BOOL,v),op='=',r=b)],b=None,elseif=False)); return X('var',BOOL,v)
            if x.op=='tern' and x.ty!=W:
                c=pull(x.a[0],pre); v=l.fresh(x.ty); l.f.locals.append(v); pre.append(S('decl',0,v=v,init=X('const',x.ty,False if x.ty==BOOL else 0),n=None)); q=[],[]
                for i in(0,1): e=pull(x.a[i+1],q[i]); q[i].append(S('assign',0,l=X('var',x.ty,v),op='=',r=e))
                pre.append(S('if',0,c=c,a=q[0],b=q[1],elseif=False)); return X('var',x.ty,v)
            if x.op in('tern','seq','pick') and l.outs_in(x): raise Exception(('outs in',x.op,l.f.name))
            return X(x.op,x.ty,*[pull(y,pre) if isinstance(y,X) else [pull(z,pre) for z in y] if isinstance(y,list) else y for y in x.a])
        for s in ss:
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list): setattr(s,k,l.sure_outs(q))
            pre=[]
            for k in('c','l','r','e','init','lo','hi'):
                x=getattr(s,k,None)
                if isinstance(x,X):
                    assert s.k!='while' or not l.outs_in(x),l.f.name
                    setattr(s,k,pull(x,pre))
            if pre: pre[0].line=s.line
            out+=pre+[s]
        return out
    # ---- reads and writes: every record and row is held in a variable
    def root(l,x):
        while x.op in('field','index'): x=x.a[0]
        return x.a[0] if x.op=='var' else None
    def exprs(l,s): return [getattr(s,k) for k in('c','l','r','e','init','a','b','x','arr','i','lo','hi') if isinstance(getattr(s,k,None),X)]
    def rd(l,x):
        r=super().rd(x); b=set()
        def go(y):
            if isinstance(y,(list,tuple)): [go(z) for z in y]
            elif isinstance(y,X):
                if y.op=='let':
                    v=y.a[0]
                    if v is not None: b.update(v if isinstance(v,tuple) else [v])
                if y.op=='pick':
                    b.update(y.a[3])
                    for q in(y.a[1],y.a[2]):
                        for v,_ in q:
                            if v is not None: b.update(v if isinstance(v,tuple) else [v])
                go(y.a)
        go(x); return r-b
    def wr(l,ss):
        out=set(); own=set()
        for s in ss:
            if s.k=='decl': own.add(s.v)
            elif s.k=='decl2': own|=set(s.v)
            elif s.k=='pick': own|=set(s.x.a[3])
            elif s.k in('assign','put2'): out.add(l.root(s.l if s.k=='assign' else s.arr))
            for x in l.exprs(s): l.outcalls(x,lambda v,_:out.add(v))
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list): out|=l.wr(q)
        return out-own
    def ends(l,ss):
        if not ss: return False
        return ss[-1].k=='return2' or super().ends(ss)
    def jumps(l,ss,kinds=('return','break','continue')):
        if 'return' in kinds and 'return2' not in kinds: kinds=kinds+('return2',)
        for s in ss:
            if s.k in kinds: return True
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list):
                    kk=(('return','return2') if 'return' in kinds else ()) if s.k in('while','for') else kinds
                    if kk and l.jumps(q,kk): return True
        return False
    def livein(l,ss,out,brk,cont):
        out=set(out)
        for s in reversed(ss):
            k=s.k
            if k=='decl2': out=(out-set(s.v))|l.rd(s.init)
            elif k=='pick': out=(out-set(s.x.a[3]))|l.rd(s.x)
            elif k=='put2': out=out|l.rd(s.arr)|l.rd(s.i)|l.rd(s.lo)|l.rd(s.hi)
            elif k=='return2': out=l.rd(s.lo)|l.rd(s.hi)|set(l.f.outs if l.f and hasattr(l.f,'outs') else ())
            elif k=='decl' and s.init is None: out=out-{s.v}
            else: out=super().livein([s],out,brk,cont)
        return out
    # ---- expressions
    NOT='not '; AND='and'; OR='or'
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==W: return str(v) if v<10 else f'0x{v:08X}'
        return str(v)
    def char(l,c): return '?\\s' if c==32 else '?'+chr(c)
    def name(l,v): return ('_' if v in l.unused else '')+(v.out or l.vname(v.name))
    unused=()
    def var(l,v):
        if v.kind=='global': return v.out
        return v.out or l.vname(v.name)
    def rec(l,t): return snake(t[1])
    def getfield(l,o,n,f): return f'{l.rec(o.ty)}({l.e(o)}, :{n})'
    def kind(l,arr):     # how a row is held: 'tuple', 'map' or ('rows', their length)
        n=arr.a[1] if arr.op=='field' else arr.a[0].name
        return ('rows',l.ROWS[n]) if n in l.ROWS else 'map' if n in l.MAPS else 'tuple'
    def index(l,o,i):
        k=l.kind(o); a=l.e(o)
        if k=='map': return f'Map.fetch!({a}, {l.e(i)})'
        if k=='tuple' and a in l.FUNS: return f'{a[1:]}({l.e(i)})'
        if k=='tuple': return f'elem({a}, {l.e(i)})'
        r,c=l.rowcol(i,k[1]); return f'elem(Map.fetch!({a}, {r}), {c})'
    def rowcol(l,i,n):
        if i.op=='bin' and i.a[0] in('+','-') and i.a[1].op=='bin' and i.a[1].a[0] in('*','+'):
            m=i.a[1]
            if m.a[0]=='*' and l.h.constint(m.a[2])==n: return l.e(m.a[1]),l.e(i.a[2]) if i.a[0]=='+' else '-'+l.e(i.a[2])
            if m.a[0]=='+' and m.a[1].op=='bin' and m.a[1].a[0]=='*' and l.h.constint(m.a[1].a[2])==n: return l.e(m.a[1].a[1]),l.e(X('bin',INT,i.a[0],m.a[2],i.a[2]))
        raise Exception(('row',i,l.f.name))
    def byte(l,x): return l.ex(x)
    def cast(l,ty,x): return l.clean(x) if x.ty==W else l.ex(x)
    def unary(l,op,x,ty): return (f'bnot({l.e(x)})','atom') if op=='~' else (op+l.atom(x),'un')
    OPS={'&':'&&&','|':'|||','<<':'<<<','>>':'>>>'}
    def binint(l,op,p,q):
        if op=='^': return f'bxor({l.e(p)}, {l.e(q)})','atom'
        if op=='/': return f'div({l.e(p)}, {l.e(q)})','atom'
        if op=='%': return f'rem({l.e(p)}, {l.e(q)})','atom'
        return l.plain(op,p,q,l.OPS.get(op,op))
    def tern(l,ty,c,a,b): return f'if({l.e(c)}, do: {l.e(a)}, else: {l.e(b)})','atom'
    def raw(l,x):        # a half that may have more bits than 32: (text, class, is it clean?)
        o=x.op; a=x.a
        if x.ty==W and o=='bin' and a[0] in('&','|','^'):
            p,q=l.raw(a[1]),l.raw(a[2]); ok=(p[2] or q[2]) if a[0]=='&' else (p[2] and q[2])
            if a[0]=='^': return f'bxor({p[0]}, {q[0]})','atom',ok
            return l.sided(p[:2],a[0])+' '+l.OPS[a[0]]+' '+l.sided(q[:2],a[0],True),a[0],ok
        if x.ty==W and o=='un': return f'bnot({l.raw(a[1])[0]})','atom',False
        if x.ty==W and o=='bin' and a[0]=='<<':
            n=l.h.constint(a[2]); p=l.raw(a[1])
            if p[2] and l.h.may(a[1])<<n<=M32: return l.par(p)+f' <<< {n}','shift',True
            if p[2] and n<=26: return l.par(p)+f' <<< {n}','shift',False
            return f'({l.par(p,"&")} &&& 0x{(1<<(32-n))-1:X}) <<< {n}','shift',True
        if x.ty==W and o=='bin' and a[0]=='>>': return l.par(l.clean(a[1]))+f' >>> {l.h.constint(a[2])}','shift',True
        if o=='less1': return l.atom(a[0])+' - 1','+',False
        if o in('bitlo','bithi'): return f'{"bit_lo" if o=="bitlo" else "bit_hi"}({l.e(a[0])})','atom',True
        t=l.ex2(x); return t[0],t[1],True
    def par(l,p,op=None): return p[0] if p[1]=='atom' or (op and p[1]==op) else '('+p[0]+')'
    def clean(l,x):
        t,k,ok=l.raw(x)
        return (t,k) if ok else (l.sided((t,k),'&')+' &&& 0xFFFFFFFF','&')
    def ex(l,x):
        if x.ty==W: return l.clean(x)
        return l.ex2(x)
    def ex2(l,x):
        o=x.op; a=x.a
        if o=='seq': return '('+'; '.join([l.bindtext(p.a[0],p.a[1]) for p in a[0]]+[l.e(a[1])])+')','atom'
        if o=='cast' and x.ty==W: return l.ex(a[0])
        if o=='tern' and x.ty==W: return l.tern(W,*a)
        if o=='call':
            f=a[0]
            if f not in l.fnames or f=='code_of': return l.platform(f,a[1]),'atom'
            g=l.fs[f]
            if not g.outs: return l.call_(f,a[1]),'atom'
            t=l.fresh(x.ty) if x.ty!=VOID else None; vs=[y for p,y in zip(g.params,a[1]) if p in g.outs]
            names=([l.vname(t.name)] if t else []); after=[]
            for y in vs:
                if y.op=='var': names.append(l.var(y.a[0]))
                else: v=l.fresh(INT); names.append(l.vname(v.name)); after.append(l.store(y,l.vname(v.name)))
            l.pre.append(f'{names[0] if len(names)==1 else "{"+", ".join(names)+"}"} = {l.call_(f,a[1])}'); l.pre+=after
            return (l.vname(t.name) if t else 'nil'),'atom'
        if o=='bin' and a[0] in('&&','||'):
            p=l.side(a[1],a[0]); return f'{p} {"and" if a[0]=="&&" else "or"} {l.side(a[2],a[0])}',a[0]
        if o=='un' and a[0]=='!': return 'not '+l.atom(a[1]),'un'
        return super().ex(x)
    def call_(l,f,args):
        g=l.fs[f]; out=[]; i=0
        for p,a in l.zipargs(g,args):
            if p not in g.outonly: out.append(l.e(a))
        return f'{l.fnames[f]}({", ".join(out)})'
    def zipargs(l,g,args): return zip(g.params,args)
    def bindtext(l,v,e):
        if v is None: return l.picktext(e)
        if isinstance(v,tuple): return f'{{{l.name(v[0])}, {l.name(v[1])}}} = {l.pairtext(e)}'
        return f'{l.name(v)} = {l.e(e)}'
    def pairtext(l,e):
        if e.op=='pairat':
            k=l.kind(e.a[0]); return l.index(e.a[0],e.a[1])
        if e.op=='slide': return f'{e.a[0]}({", ".join(l.e(x) for x in e.a[1])})'
        assert not l.outs_in(e) or l.fs[e.a[0]].outs==[],e
        return l.call_(*e.a) if e.a[0] in l.fs else l.platform(*e.a)
    def picktext(l,x):
        c,a,b,(v,w)=x.a
        def side(q):
            m={v:None,w:None}; pre=[]
            for t,e in q:
                if t in m and t is not None: m[t]=l.e(e)
                else: pre.append(l.bindtext(t,e))
            r=f'{{{m[v]}, {m[w]}}}'
            if pre and pre[-1].startswith(r+' = '): r=pre.pop()[len(r)+3:]
            return '('+'; '.join(pre+[r])+')' if pre else r
        return f'{{{l.name(v)}, {l.name(w)}}} = if({l.e(c)}, do: {side(a)}, else: {side(b)})'
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f in('lsb32','count32'): return f'{f}({a[0]})'
        if f in('lsb','count'):
            if isc(args[1],0): return f'{f}32({a[0]})'
            if isc(args[0],0): return f'(32 + lsb32({a[1]}))' if f=='lsb' else f'count32({a[1]})'
            return f'{f}({", ".join(a)})'
        if f=='stop': return f'raise({a[0]})'
        if f.startswith('grow_'): return a[0]
        return f'{f}({", ".join(a)})'
    # ---- storing: the root variable is bound again
    def store(l,x,val):
        if x.op=='var': return f'{l.var(x.a[0])} = {val}'
        if x.op=='field': return l.store(x.a[0],f'{l.rec(x.a[0].ty)}({l.e(x.a[0])}, {x.a[1]}: {val})')
        o,i=x.a; k=l.kind(o)
        if k=='map': return l.store(o,f'Map.put({l.e(o)}, {l.e(i)}, {val})')
        assert k=='tuple',x
        return l.store(o,f'put_elem({l.e(o)}, {l.e(i)}, {val})')
    # ---- statements
    pre=()
    FUNS={'@knight_from','@king_from','@white_pawn_from','@black_pawn_from','@between','@line_of','@rook_open','@bishop_open'}
    def flush(l):
        for t in l.pre: l.w(t)
        l.pre=[]
    def value(l,x): t=l.e(x); l.flush(); return t
    def tup(l,vs): t=[l.var(v) for v in vs]; return t[0] if len(t)==1 else '{'+', '.join(t)+'}'
    def fend(l,texts=()):
        t=list(texts)+[l.var(p) for p in l.f.outs]; return t[0] if len(t)==1 else '{'+', '.join(t)+'}'
    def nonlive(l,s,rest,k,brk,cont):
        v=s.v if s.k=='decl' else s.l.a[0] if s.k=='assign' and s.l.op=='var' else None
        if v is None or (s.k=='assign' and s.op!='=') : return False
        e=s.init if s.k=='decl' else s.r
        return v not in l.livein(rest,k.needs,brk.needs if brk else set(),cont.needs if cont else set()) and (e is None or not l.outs_in(e))
    def gen(l,ss,k,brk=None,cont=None):
        B=brk.needs if brk else set(); C=cont.needs if cont else set(); i=0
        while i<len(ss):
            s=ss[i]; i+=1; rest=ss[i:]; kd=s.k
            if kd=='block': l.gen(s.body+rest,k,brk,cont); return
            l.comments_before(s.line); at=len(l.out)
            if l.nonlive(s,rest,k,brk,cont): continue
            if kd=='decl':
                v=s.v
                if s.n: l.w(f'{l.var(v)} = '+('%{}' if v.name in l.MAPS else f'Tuple.duplicate({"{0, 0}" if v.ty[1]==W else 0}, {s.n})')); continue
                if s.init is None: l.w(f'{l.var(v)} = '+(l.rec(v.ty)+'()' if is_struct(v.ty) else '0')); continue
                t=l.e(s.init); l.flush(); l.w(f'{l.var(v)} = {t}'); l.tail(s.line,at); continue
            if kd=='decl2':
                need=l.livein(rest,k.needs,B,C); l.unused={v for v in s.v if v not in need}
                if s.init.op=='call' and s.init.a[0] in l.fs and l.fs[s.init.a[0]].outs: raise Exception(('pair and outs',l.f.name))
                t=l.pairtext(s.init); l.flush(); l.w(f'{{{l.name(s.v[0])}, {l.name(s.v[1])}}} = {t}'); l.unused=(); l.tail(s.line,at); continue
            if kd=='pick': l.w(l.picktext(s.x)); l.tail(s.line,at); continue
            if kd=='put2': t=f'{{{l.e(s.lo)}, {l.e(s.hi)}}}'; l.flush(); l.w(l.store(X('index',W,s.arr,s.i),t)); l.tail(s.line,at); continue
            if kd=='assign':
                x=s.l; r=s.r if s.op=='=' else X('bin',x.ty if x.ty!=U8 else INT,s.op[:-1],x if x.ty!=U8 else X('byte',INT,x),s.r)
                if x.op=='field':       # several fields of one record at once
                    o=str(x.a[0]); q=[(x.a[1],l.e(r))]; seen=[x]
                    while i<len(ss) and not l.pre and ss[i].k=='assign' and ss[i].l.op=='field' and str(ss[i].l.a[0])==o and not l.outs_in(ss[i].r) and not any(l.h.reads(ss[i].r,y) for y in seen) and ss[i].op=='=' and ss[i].line not in l.u.comments:
                        n=ss[i]; i+=1; q.append((n.l.a[1],l.e(n.r))); seen.append(n.l)
                    l.flush(); l.w(l.store(x.a[0],f'{l.rec(x.a[0].ty)}({l.e(x.a[0])}, {", ".join(a+": "+b for a,b in q)})')); l.tail(s.line,at); continue
                t=l.e(r); l.flush(); l.w(l.store(x,t)); l.tail(s.line,at); continue
            if kd=='call':
                t=l.e(s.e); l.flush(); l.tail(s.line,at)
                if t.startswith('raise'): l.w(t)
                continue
            if kd in('return','return2'):
                t=[] if kd=='return' and s.e is None else [l.e(s.e)] if kd=='return' else [l.e(s.lo),l.e(s.hi)]
                l.flush(); l.last(l.fend(t)); l.tail(s.line,at); return
            if kd=='break': l.w(brk.text()); return
            if kd=='continue': l.w(cont.text()); return
            if kd=='if':
                if l.if_(s,rest,k,brk,cont,B,C): return
                continue
            if l.loop_(s,rest,k,brk,cont,B,C): return
        l.last(k.text())
    def inside(l,ss,k,brk,cont): l.level+=1; l.gen(ss,k,brk,cont); l.level-=1
    def branch(l,c,a,ka,b,kb,brk,cont):
        at=len(l.out); l.w(f'if {c} do'); l.inside(a,ka,brk,cont); mid=len(l.out); l.w('else'); l.inside(b,kb,brk,cont); l.w('end')
        if len(l.out)==at+5 and not any('#' in x for x in l.out[at:]):
            t=f'if {c}, do: {l.out[at+1].strip()}, else: {l.out[at+3].strip()}'
            if len(t)+l.level*2<l.WIDTH and ' = ' not in t: del l.out[at:]; l.w(t)
    def last(l,t):       # the value of what this is the end of; the one set just before needs no name
        if l.out and l.out[-1].startswith(l.IND*l.level+t+' = ') and '#' not in l.out[-1]: t=l.out.pop().strip()[len(t)+3:]
        l.w(t)
    def if_(l,s,rest,k,brk,cont,B,C):
        a=s.a; b=s.b or []; both=a+b
        if getattr(s,'pop',False) and rest:
            v=[x.a[0] for x in(s.a[0].l,s.b[0].l)]; q=f'{{{l.var(v[0])}, {l.var(v[1])}}}'; l.w(f'{q} = pop({q[1:-1]})'); return False
        c=l.value(s.c)
        if not rest: l.branch(c,a,k,b,k,brk,cont); return True
        if l.jumps(both):
            if l.ends(a): l.branch(c,a,k,b+rest,k,brk,cont); return True
            if l.ends(b): l.branch(c,a+rest,k,b,k,brk,cont); return True
            k2=l.next_(rest,k,brk,cont,B,C); l.branch(c,a,k2,b,k2,brk,cont); return True
        need=l.livein(rest,k.needs,B,C); M=l.order(l.wr([s])&need)
        if not M: return False
        k2=K(lambda:l.tup(M),M); at=len(l.out); l.branch(c,a,k2,b,k2,None,None); body=l.out[at:]; del l.out[at:]
        n=l.tup(M); l.w(f'{n} ='+(' '+body[0].strip() if len(body)==1 else ''))
        if len(body)>1: l.out+=[l.IND+x if x else x for x in body]
        return False
    def order(l,vs):
        if l.rankof is not l.f:
            l.rankof=l.f; l.rank={v:i for i,v in enumerate(l.f.params+l.f.locals)}
            for v,(p,q) in l.h.vars.items():
                if v in l.rank: l.rank[p]=l.rank[v]; l.rank[q]=l.rank[v]+.5
        return sorted(vs,key=lambda v:(l.rank.get(v,10**6),v.name))
    rankof=None
    def newfun(l,kind): l.nf[kind]=l.nf.get(kind,0)+1; return f'{l.fnames[l.f.name]}_{kind}{l.nf[kind]}'
    def aside(l,name,ps,write):     # a function of its own, after this one
        out,level=l.out,l.level; l.out=[]; l.level=0
        l.w(f'defp {name}({", ".join(l.var(v) for v in ps)}) do'); l.level=1; write(); l.level=0; l.w('end'); l.w(); l.after.append(l.out); l.out=out; l.level=level
    def next_(l,rest,k,brk,cont,B,C):
        if len(rest)==1 and rest[0].k in('return','return2') and all(x.op in('var','const','enum') for x in l.exprs(rest[0])):
            s=rest[0]; return K(lambda:l.fend([] if s.k=='return' and s.e is None else [l.e(s.e)] if s.k=='return' else [l.e(s.lo),l.e(s.hi)]),l.livein(rest,k.needs,B,C))
        ps=l.order(l.livein(rest,k.needs,B,C)); n=l.newfun('next'); l.aside(n,ps,lambda:l.gen(rest,k,brk,cont))
        return K(lambda:f'{n}({", ".join(l.var(v) for v in ps)})',ps)
    def loop_(l,s,rest,k,brk,cont,B,C):
        f=s.k=='for'; body=s.body; ret=l.jumps(body,('return',)); bound=None
        if f:
            a=l.value(s.a); bx=s.b
            if l.h.constint(bx) is None and not (bx.op=='var' and bx.a[0] not in l.wr(body)):
                v=l.fresh(INT); v.out='last'+str(l.nf.get('loop',0)+1); l.w(f'{l.var(v)} = {l.value(bx)}'); bx=X('var',INT,v)
        need=l.livein(rest,k.needs,B,C)
        if ret: ke=l.next_(rest,k,brk,cont,B,C) if rest else k
        else:
            R=l.order(l.wr(body)&need)
            if not R: return False
            ke=K(lambda:l.tup(R),R)
        head=set(ke.needs)|(l.rd(s.c) if not f else l.rd(bx))
        while True:
            n=head|(l.livein(body,head,ke.needs,head)-({s.v} if f else set()))
            if n==head: break
            head=n
        P=l.order(head); name=l.newfun('loop'); i=l.var(s.v) if f else None
        def again(): return f'{name}({", ".join(([f"{i} "+("+" if s.step>0 else "-")+f" {abs(s.step)}"] if f else [])+[l.var(v) for v in P])})'
        ka=K(again,set(P)|({s.v} if f else set()))
        c=f'{i} {s.rel} {l.side(bx,"cmp")}' if f else l.value(s.c)
        def write():
            if c=='true': l.gen(body,ka,ke,ka)
            else: l.branch(c,body,ka,[],ke,ke,ka)
        l.aside(name,([s.v] if f else [])+P,write)
        start=f'{name}({", ".join(([a] if f else [])+[l.var(v) for v in P])})'
        if ret: l.w(start); return True
        l.w(f'{l.tup(R)} = {start}'); return False
    # ---- declarations
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{l.ename(n)} {v}')
    def d_global(l,g):
        if g.name in l.TABLES or g.ty==U64: return
        if g.ty==Arr(W):
            q=[f'{{0x{a:X}, 0x{b:X}}}' for a,b in g.init]; l.w(f'{g.out} {{'); [l.w('  '+', '.join(q[i:i+4])+(',' if i+4<len(q) else '')) for i in range(0,len(q),4)]; l.w('}')
            l.w(f'defp {g.out[1:]}(sq), do: elem({g.out}, sq)'); l.w(); return
        q=['"'+x+'"' if g.ty[1]==TEXT else l.ename(x) if isinstance(x,str) else str(x) for x in g.init]
        l.w(f'{g.out} {{{", ".join(q)}}}')
    def zero(l,f):
        t=f['ty']; n=f['n']; nm=f['name']
        if nm=='code': return '{nil}'
        if nm in l.MAPS or nm in l.ROWS or is_arr(t) and not n: return '%{}'
        if n and is_struct(t[1]): return None
        if n: return f'Tuple.duplicate({"{0, 0}" if t[1]==W else "false" if t[1]==BOOL else 0}, {n})'
        return l.lit(0,t)
    def d_struct(l,s): l.w('@'+s['name']+'@'); l.w()
    def d_func(l,f):
        if f.name in l.OWN: l.w('@'+f.name+'@'); return
        l.f=f; l.nf={}; l.after=[]; l.pre=[]; l.number(f)
        ps=[p for p in f.params if p not in f.outonly]
        l.w(f'defp {l.fnames[f.name]}({", ".join(l.var(p) for p in ps)}) do'); l.level+=1
        for p in f.outonly: l.w(f'{l.var(p)} = {l.rec(p.ty)}()')
        l.gen(f.body,K(lambda:l.fend(),f.outs)); l.level-=1; l.w('end'); l.w()
        for q in l.after[::-1]: l.out+=q
        l.f=None

EX_TABLES='''defmodule Mateless.Tables do
  @moduledoc false
  # The tables of Mateless, made while it is compiled. A set of squares is a pair of numbers of 32 bits.
  import Bitwise
  @rook_steps [{1, 0}, {-1, 0}, {0, 1}, {0, -1}]
  @bishop_steps [{1, 1}, {-1, -1}, {1, -1}, {-1, 1}]

  # Magic numbers: for each square one for each half of the men on its lines, then how far to shift the sum of the products
  # and how many bits to keep. No product leaves the numbers that fit in a word, on which Erlang is fast. Found once by
  # random search; making the tables checks every one of them.
  @rook_magic [
@ROOKS@
  ]
  @bishop_magic [
@BISHOPS@
  ]

  def split(w), do: {w &&& 0xFFFFFFFF, w >>> 32}
  def by_square(f), do: List.to_tuple(for sq <- 0..63, do: split(f.(sq)))
  def bit_lo, do: List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 1 <<< sq, else: 0))
  def bit_hi, do: List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 0, else: 1 <<< (sq - 32)))
  # The number of a word's only bit, by its rest after a division by 37.
  def lsb_of, do: List.to_tuple(for i <- 0..36, do: Enum.find(0..31, 0, &(rem(1 <<< &1, 37) == i)))

  defp on_board(f, r), do: f in 0..7 and r in 0..7

  defp hops(sq, steps) do
    for {df, dr} <- steps, on_board((sq &&& 7) + df, (sq >>> 3) + dr), reduce: 0 do
      w -> w ||| 1 <<< (sq + 8 * dr + df)
    end
  end

  def knight_from, do: by_square(&hops(&1, [{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}]))
  def king_from, do: by_square(&hops(&1, @rook_steps ++ @bishop_steps))
  def white_pawn_from, do: by_square(&hops(&1, [{1, 1}, {-1, 1}]))
  def black_pawn_from, do: by_square(&hops(&1, [{1, -1}, {-1, -1}]))
  def rook_open, do: by_square(&rays(&1, @rook_steps, 0))
  def bishop_open, do: by_square(&rays(&1, @bishop_steps, 0))

  # The squares on from sq in each direction, up to and with the first man of occ.
  defp rays(sq, steps, occ), do: Enum.reduce(steps, 0, fn {df, dr}, w -> ray(w, (sq &&& 7) + df, (sq >>> 3) + dr, df, dr, occ) end)

  defp ray(w, f, r, df, dr, occ) do
    b = if on_board(f, r), do: 1 <<< (8 * r + f), else: 0
    if b == 0 or (occ &&& b) != 0, do: w ||| b, else: ray(w ||| b, f + df, r + dr, df, dr, occ)
  end

  # [a <<< 6 ||| b]: the squares strictly between a and b on one line, and the whole line through them.
  def between, do: lines(fn steps, a, b -> rays(a, steps, 1 <<< b) &&& rays(b, steps, 1 <<< a) end)
  def line_of, do: lines(fn steps, a, b -> (rays(a, steps, 0) &&& rays(b, steps, 0)) ||| 1 <<< a ||| 1 <<< b end)

  defp lines(f) do
    List.to_tuple(
      for a <- 0..63, b <- 0..63 do
        steps = Enum.find([@rook_steps, @bishop_steps], &((rays(a, &1, 0) >>> b &&& 1) == 1))
        split(if steps, do: f.(steps, a, b), else: 0)
      end
    )
  end

  # For each square: the masks of both halves, the magic numbers, the shift, the bits to keep, and the attack sets.
  def rooks, do: magic(@rook_steps, @rook_magic)
  def bishops, do: magic(@bishop_steps, @bishop_magic)

  defp magic(steps, numbers) do
    List.to_tuple(
      for {{a, b, shift, bits}, sq} <- Enum.with_index(numbers) do
        mask = Enum.reduce(steps, 0, fn {df, dr}, w -> inner(w, (sq &&& 7) + df, (sq >>> 3) + dr, df, dr) end)
        {mask_lo, mask_hi} = split(mask)
        keep = (1 <<< bits) - 1

        sets =
          for occ <- subsets(mask), reduce: %{} do
            sets ->
              {lo, hi} = split(occ)
              set = split(rays(sq, steps, occ))
              Map.update(sets, (lo * a + hi * b) >>> shift &&& keep, set, fn ^set -> set end)
          end

        {mask_lo, mask_hi, a, b, shift, keep, List.to_tuple(for(i <- 0..keep, do: Map.get(sets, i, {0, 0})))}
      end
    )
  end

  # The squares whose men can stop a slider: all but the last of each line.
  defp inner(w, f, r, df, dr) do
    if on_board(f + df, r + dr), do: inner(w ||| 1 <<< (8 * r + f), f + df, r + dr, df, dr), else: w
  end

  defp subsets(mask), do: Stream.iterate(0, &((&1 - mask) &&& mask)) |> Enum.take(1 <<< length(for <<1::1 <- <<mask::64>> >>, do: 1))
end

'''
EX_HEAD='''# Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
#
# Bitboards and magic bitboards. A set of squares is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): Erlang
# counts fast on numbers below 2^59, not on 64 bits. Nothing changes in place: a function gives back what it has changed,
# and to take a move back is to go on with the position before it. A loop is a function that calls itself (name_loop1).

'''
EX_MODULE='''defmodule Mateless do
  @moduledoc "Can this side still be mated?"
  import Bitwise
  require Record
  @compile {:inline, lsb32: 1, lsb: 2, pop: 2, count32: 1, rook_from: 3, bishop_from: 3, bit_lo: 1, bit_hi: 1}
  @compile {:inline, knight_from: 1, king_from: 1, white_pawn_from: 1, black_pawn_from: 1, rook_open: 1, bishop_open: 1}

'''
EX_BITS='''@bit_lo Mateless.Tables.bit_lo()
@bit_hi Mateless.Tables.bit_hi()
@lsb_of Mateless.Tables.lsb_of()
@knight_from Mateless.Tables.knight_from()
@king_from Mateless.Tables.king_from()
@white_pawn_from Mateless.Tables.white_pawn_from()
@black_pawn_from Mateless.Tables.black_pawn_from()
@between Mateless.Tables.between()
@line_of Mateless.Tables.line_of()
@rook_open Mateless.Tables.rook_open()
@bishop_open Mateless.Tables.bishop_open()
@rooks Mateless.Tables.rooks()
@bishops Mateless.Tables.bishops()

defp bit_lo(sq), do: elem(@bit_lo, sq)
defp bit_hi(sq), do: elem(@bit_hi, sq)
defp knight_from(sq), do: elem(@knight_from, sq)
defp king_from(sq), do: elem(@king_from, sq)
defp white_pawn_from(sq), do: elem(@white_pawn_from, sq)
defp black_pawn_from(sq), do: elem(@black_pawn_from, sq)
defp rook_open(sq), do: elem(@rook_open, sq)
defp bishop_open(sq), do: elem(@bishop_open, sq)
defp between(ab), do: elem(@between, ab)
defp line_of(ab), do: elem(@line_of, ab)

# The lowest square of a set that is not empty; the set without it; how many squares a set has.
defp lsb32(w), do: elem(@lsb_of, rem(w &&& -w, 37))
defp lsb(lo, hi), do: if(lo != 0, do: lsb32(lo), else: 32 + lsb32(hi))
defp pop(lo, hi), do: if(lo != 0, do: {lo &&& (lo - 1), hi}, else: {0, hi &&& (hi - 1)})

defp count32(w) do
  w = w - ((w >>> 1) &&& 0x55555555)
  w = (w &&& 0x33333333) + ((w >>> 2) &&& 0x33333333)
  (((w + (w >>> 4)) &&& 0x0F0F0F0F) * 0x01010101) >>> 24 &&& 0xFF
end

defp count(lo, hi), do: count32(lo) + count32(hi)

# The attacks of a rook or a bishop on sq, the board occupied as lo, hi. (The large tables each stand in one function that is not
# written out where it is called: the compiler would look through them every time.)
defp rook_data(sq), do: elem(@rooks, sq)
defp bishop_data(sq), do: elem(@bishops, sq)

defp rook_from(sq, lo, hi) do
  {mask_lo, mask_hi, a, b, shift, keep, sets} = rook_data(sq)
  elem(sets, (((lo &&& mask_lo) * a + (hi &&& mask_hi) * b) >>> shift) &&& keep)
end

defp bishop_from(sq, lo, hi) do
  {mask_lo, mask_hi, a, b, shift, keep, sets} = bishop_data(sq)
  elem(sets, (((lo &&& mask_lo) * a + (hi &&& mask_hi) * b) >>> shift) &&& keep)
end

'''
EX_OWN={
'set_clear':'''defp set_clear(_), do: position_set()''','set_has':'''defp set_has(s, code), do: is_map_key(position_set(s, :tags), code)''',
'set_put':'''# The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
defp set_put(s, code, tag) do
  tags = position_set(s, :tags)

  case tags do
    %{^code => before} -> {before, s}
    _ -> {-1, position_set(s, tags: Map.put(tags, code, tag))}
  end
end''','set_tag':'''defp set_tag(s, code, tag), do: position_set(s, tags: Map.put(position_set(s, :tags), code, tag))''',
'write_code':'''# The exact code of a position, four words of 64 bits: three bit planes of the kinds and one of the white men.
# The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
# and with Black to move the last word is turned over. Equal codes are equal positions.
defp code_of(p) do
  {_, {a1, a2}, {b1, b2}, {c1, c2}, {d1, d2}, {e1, e2}, {f1, f2}, _, {w1, w2}, {g1, g2}, {h1, h2}, {i1, i2}, {j1, j2}, {k1, k2}, {l1, l2}, _} =
    position(p, :bb)

  {queens_lo, queens_hi} = {c1 ||| i1, c2 ||| i2}
  {rooks_lo, rooks_hi} = {e1 ||| k1, e2 ||| k2}
  {bishops_lo, bishops_hi} = {f1 ||| l1, f2 ||| l2}
  {middle_lo, middle_hi} = {b1 ||| h1 ||| queens_lo ||| bishops_lo, b2 ||| h2 ||| queens_hi ||| bishops_hi}

  {middle_lo, middle_hi} =
    if position(p, :castling) == 0, do: {middle_lo, middle_hi}, else: castling_rooks(p, 0, middle_lo, middle_hi)

  passant = position(p, :en_passant)
  {w1, w2} = if passant < 0, do: {w1, w2}, else: {w1 ||| bit_lo(passant), w2 ||| bit_hi(passant)}
  {w1, w2} = if position(p, :side) == @white, do: {w1, w2}, else: {bxor(w1, 0xFFFFFFFF), bxor(w2, 0xFFFFFFFF)}

  <<a1 ||| g1 ||| queens_lo ||| rooks_lo::32, a2 ||| g2 ||| queens_hi ||| rooks_hi::32, middle_lo::32, middle_hi::32,
    d1 ||| j1 ||| rooks_lo ||| bishops_lo::32, d2 ||| j2 ||| rooks_hi ||| bishops_hi::32, w1::32, w2::32>>
end

defp castling_rooks(_, 4, lo, hi), do: {lo, hi}

defp castling_rooks(p, i, lo, hi) do
  if (position(p, :castling) >>> i &&& 1) == 0 do
    castling_rooks(p, i + 1, lo, hi)
  else
    sq = elem(position(p, :castling_rook), i)
    castling_rooks(p, i + 1, lo ||| bit_lo(sq), hi ||| bit_hi(sq))
  end
end''',
'legal_moves':'''# The legal moves, by the square moved from, then by the square moved to (a promotion once).
defp moves(p) do
  {own_lo, own_hi} = elem(position(p, :bb), position(p, :side))
  Enum.reverse(moves_of(p, look(p), own_lo, own_hi, []))
end

defp moves_of(_, _, 0, 0, list), do: list

defp moves_of(p, c, own_lo, own_hi, list) do
  from = lsb(own_lo, own_hi)
  {targets_lo, targets_hi} = targets_of(p, from, c)
  {own_lo, own_hi} = pop(own_lo, own_hi)
  moves_of(p, c, own_lo, own_hi, moves_to(p, elem(position(p, :board), from) &&& 7, from, targets_lo, targets_hi, list))
end

defp moves_to(_, _, _, 0, 0, list), do: list

defp moves_to(p, kind, from, targets_lo, targets_hi, list) do
  to = lsb(targets_lo, targets_hi)
  {targets_lo, targets_hi} = pop(targets_lo, targets_hi)
  moves_to(p, kind, from, targets_lo, targets_hi, [from ||| to <<< 6 ||| flags_of(p, kind, from, to) <<< 12 | list])
end''',
'perft':'''# The number of lines of `depth` legal moves.
defp lines_from(_, 0), do: 1
defp lines_from(p, 1), do: count_moves(p)

defp lines_from(p, depth) do
  Enum.reduce(moves(p), 0, fn move, n ->
    if (move >>> 12 &&& @flag_promotion) == 0,
      do: n + lines_from(make(p, move, 0), depth - 1),
      else: Enum.reduce([@queen, @rook, @bishop, @knight], n, &(&2 + lines_from(make(p, move, &1), depth - 1)))
  end)
end''',
'region_start':'''defp region_start(_), do: region(started: true)''','forget_places':'''defp forget_places(r), do: region(r, gaps: %{})''','rows_made':'''defp rows_made(r, row), do: is_map_key(region(r, :reach), row)''',
'region_open':'''# The region of the pawns wp and bp, with nothing in its tables yet.
defp region_open(_, wp_lo, wp_hi, bp_lo, bp_hi, mater, helpers, depth) do
  {hits_lo, hits_hi} = if mater == @white, do: pawn_hits(wp_lo, wp_hi, true), else: pawn_hits(bp_lo, bp_hi, false)
  {own_lo, own_hi} = if mater == @white, do: {bp_lo, bp_hi}, else: {wp_lo, wp_hi}
  shut_lo = own_lo ||| hits_lo
  shut_hi = own_hi ||| hits_hi

  nets =
    for k <- 0..63 do
      {lo, hi} = king_from(k)
      flights = [k | squares(lo &&& bnot(shut_lo), hi &&& bnot(shut_hi))]
      net_lo = lo &&& bnot(shut_lo) ||| bit_lo(k)
      net_hi = hi &&& bnot(shut_hi) ||| bit_hi(k)
      {net_lo, net_hi, (1 <<< length(flights)) - 1, List.to_tuple(flights), Map.new(Enum.with_index(flights))}
    end

  region(
    started: true, wp_lo: wp_lo, wp_hi: wp_hi, bp_lo: bp_lo, bp_hi: bp_hi, mater: mater, helpers: helpers, depth: depth,
    kings_lo: bxor(wp_lo ||| bp_lo ||| hits_lo, 0xFFFFFFFF), kings_hi: bxor(wp_hi ||| bp_hi ||| hits_hi, 0xFFFFFFFF),
    nets: List.to_tuple(nets)
  )
end

defp squares(0, 0), do: []

defp squares(lo, hi) do
  {rest_lo, rest_hi} = pop(lo, hi)
  [lsb(lo, hi) | squares(rest_lo, rest_hi)]
end

defp pawn_hits(lo, hi, white) do
  {up_lo, up_hi} =
    if white, do: {lo <<< 8, hi <<< 8 ||| lo >>> 24}, else: {lo >>> 8 ||| hi <<< 24, hi >>> 8}

  {(up_lo <<< 1 &&& 0xFEFEFEFE) ||| (up_lo >>> 1 &&& 0x7F7F7F7F), (up_hi <<< 1 &&& 0xFEFEFEFE) ||| (up_hi >>> 1 &&& 0x7F7F7F7F)}
end

# What a man attacks from a square, the pawns alone on the board.
defp attack(r, index, sq) do
  case index do
    @knight -> knight_from(sq)
    @rook -> rook_from(sq, region(r, :wp_lo) ||| region(r, :bp_lo), region(r, :wp_hi) ||| region(r, :bp_hi))
    @bishop -> bishop_from(sq, region(r, :wp_lo) ||| region(r, :bp_lo), region(r, :wp_hi) ||| region(r, :bp_hi))
    @queen -> join(attack(r, @rook, sq), attack(r, @bishop, sq))
    _ -> king_from(sq)
  end
end

defp join({a, b}, {c, d}), do: {a ||| c, b ||| d}''',
'make_rows':'''# The rows of the tables for one man (index, on sq): the walk from its square, move by move. Where it may stand and what
# it may attack after at most m moves, and the moves it needs to each square.
defp make_rows(r, index, sq) do
  open_lo = bnot(region(r, :wp_lo) ||| region(r, :bp_lo))
  open_hi = bnot(region(r, :wp_hi) ||| region(r, :bp_hi))

  {shut_lo, shut_hi} =   # a king never steps where a pawn attacks
    cond do
      index != @mater_king and index != @other_king -> {0, 0}
      (index == @mater_king) == (region(r, :mater) == @white) -> pawn_hits(region(r, :bp_lo), region(r, :bp_hi), false)
      true -> pawn_hits(region(r, :wp_lo), region(r, :wp_hi), true)
    end

  start = {bit_lo(sq), bit_hi(sq)}
  first = attack(r, index, sq)

  {_, _, moves, reach, hits} =
    Enum.reduce(1..region(r, :depth)//1, {start, first, %{sq => 0}, [start], [first]}, fn m, {{lo, hi}, {hits_lo, hits_hi}, moves, reach, hits} ->
      fresh_lo = hits_lo &&& open_lo &&& bnot(shut_lo) &&& bnot(lo)
      fresh_hi = hits_hi &&& open_hi &&& bnot(shut_hi) &&& bnot(hi)
      seen = {lo ||| fresh_lo, hi ||| fresh_hi}

      {now, moves} =
        Enum.reduce(squares(fresh_lo, fresh_hi), {{hits_lo, hits_hi}, moves}, fn to, {now, moves} ->
          {join(now, attack(r, index, to)), Map.put(moves, to, m)}
        end)

      {seen, now, moves, [seen | reach], [now | hits]}
    end)

  row = index * 64 + sq

  region(r,
    reach: Map.put(region(r, :reach), row, List.to_tuple(Enum.reverse(reach))),
    hits: Map.put(region(r, :hits), row, List.to_tuple(Enum.reverse(hits))),
    moves: Map.put(region(r, :moves), row, moves)
  )
end''',
'make_front':'''# The ways of one man to cover squares of the net on k, none better than another: {all it can cover, [{moves, squares}]}, the
# cheapest first. A set of squares of the net is a number with a bit for each.
defp make_front(r, row, k) do
  {index, sq} = {row >>> 6, row &&& 63}
  {net_lo, net_hi, _, _, slots} = elem(region(r, :nets), k)
  king = index == @mater_king
  # a man never stands on k, and the mater's king neither gives the check nor stands next to k
  {net_lo, net_hi} = if king, do: {net_lo &&& bnot(bit_lo(k)), net_hi &&& bnot(bit_hi(k))}, else: {net_lo, net_hi}
  {near_lo, near_hi} = if king, do: king_from(k), else: {0, 0}
  {useful_lo, useful_hi} = Enum.reduce(squares(net_lo, net_hi), {0, 0}, &join(&2, attack(r, index, &1)))
  useful_lo = useful_lo &&& bnot(near_lo ||| bit_lo(k))
  useful_hi = useful_hi &&& bnot(near_hi ||| bit_hi(k))

  {_, all, ways} =
    Enum.reduce(Enum.with_index(Tuple.to_list(Map.fetch!(region(r, :reach), index * 64 + sq))), {{0, 0}, 0, []}, fn {{lo, hi}, m}, {{old_lo, old_hi}, all, ways} ->
      {all, ways} =
        Enum.reduce(squares(lo &&& bnot(old_lo) &&& useful_lo, hi &&& bnot(old_hi) &&& useful_hi), {all, ways}, fn at, {all, ways} ->
          {hits_lo, hits_hi} = attack(r, index, at)
          mask = Enum.reduce(squares(hits_lo &&& net_lo, hits_hi &&& net_hi), 0, &(&2 ||| 1 <<< Map.fetch!(slots, &1)))

          if Enum.any?(ways, fn {_, way} -> (way &&& mask) == mask end),
            do: {all, ways},
            else: {all ||| mask, [{m, mask} | Enum.reject(ways, fn {cost, way} -> cost == m and (way &&& bnot(mask)) == 0 end)]}
        end)

      {{lo, hi}, all, ways}
    end)

  {all, Enum.reverse(ways)}
end''',
'cover_net':'''# Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
defp may_leave(open, helpers), do: (open &&& 1) == 0 and count32(open) <= helpers

# Adds to what was found: `cost` moves of the mater's leave the squares `open` of the net uncovered. No way of `limit` moves or
# more can add to it.
defp add_gap({found, limit}, cost, open, helpers) do
  if not may_leave(open, helpers) or known(found, cost, open) do
    {found, limit}
  else
    found = Enum.reject(found, fn {c, o} -> c >= cost and (open &&& bnot(o)) == 0 end)
    {[{cost, open} | found], if(open == 0, do: cost, else: limit)}
  end
end

defp known([], _, _), do: false
defp known([{c, o} | _], cost, open) when c <= cost and (o &&& bnot(open)) == 0, do: true
defp known([_ | rest], cost, open), do: known(rest, cost, open)

# Every way of these men to cover the net, after `cost` moves that cover `covered`. With each man's ways: all that he and the
# men after him can cover.
defp cover_net([{ways, beyond} | rest], whole, helpers, cost, covered, {found, _} = so_far) do
  best = whole &&& bnot(covered ||| beyond)

  cond do
    not may_leave(best, helpers) or known(found, cost, best) -> so_far
    rest == [] -> last_man(ways, whole, helpers, cost, covered, add_gap(so_far, cost, whole &&& bnot(covered), helpers))
    true -> next_way(ways, rest, whole, helpers, cost, covered, cover_net(rest, whole, helpers, cost, covered, so_far))
  end
end

defp last_man([{m, way} | ways], whole, helpers, cost, covered, {_, limit} = so_far) when cost + m < limit,
  do: last_man(ways, whole, helpers, cost, covered, add_gap(so_far, cost + m, whole &&& bnot(covered ||| way), helpers))

defp last_man(_, _, _, _, _, so_far), do: so_far

defp next_way([{m, way} | ways], rest, whole, helpers, cost, covered, {_, limit} = so_far) when cost + m < limit,
  do: next_way(ways, rest, whole, helpers, cost, covered, cover_net(rest, whole, helpers, cost + m, covered ||| way, so_far))

defp next_way(_, _, _, _, _, _, so_far), do: so_far''',
'make_gaps':'''# Every way to mate on k with the mater's men on these squares: [{the mater's moves, the squares left open for the helpers to
# stand on}], the cheapest first.
defp make_gaps(r, men, helpers, k) do
  {fronts, r} =
    Enum.map_reduce(men, r, fn row, r ->
      key = row * 64 + k

      case region(r, :fronts) do
        %{^key => front} -> {front, r}
        fronts -> front = make_front(r, row, k); {front, region(r, fronts: Map.put(fronts, key, front))}
      end
    end)

  {_, _, whole, _, _} = elem(region(r, :nets), k)
  depth = region(r, :depth)

  {found, _} =
    if length(men) <= @exact_men do
      {with_beyond, _} = List.foldr(fronts, {[], 0}, fn {all, ways}, {list, beyond} -> {[{ways, all ||| beyond} | list], all ||| beyond} end)
      cover_net(with_beyond, whole, helpers, 0, 0, {[], depth + 1})
    else   # with more men each square is counted alone: covered once some man covers it
      Enum.reduce(0..depth, {[], depth + 1}, fn m, so_far ->
        covered = for {_, ways} <- fronts, {cost, way} <- ways, cost <= m, reduce: 0, do: (all -> all ||| way)
        add_gap(so_far, m, whole &&& bnot(covered), helpers)
      end)
    end

  {Enum.sort(found), r}
end''',
'helpers_stand':'''# Can these helpers stand on the squares `open` of the net on k within `left` moves in all?
defp helpers_stand(_, _, _, 0, _), do: true

defp helpers_stand(r, helpers, flights, open, left) do
  sq = elem(flights, lsb32(open))

  Enum.any?(helpers, fn row ->
    need = Map.get(Map.fetch!(region(r, :moves), row), sq, @far)
    need <= left and helpers_stand(r, List.delete(helpers, row), flights, open &&& (open - 1), left - need)
  end)
end''',
'mate_in_time':'''# Can the side asked about be mated within `left` plies?
defp mate_in_time(c, p, left) do
  r = elem(clock(c, :regions), clock(c, :region))
  mater_moves = position(p, :side) == region(r, :mater)
  most = if mater_moves, do: (left + 1) >>> 1, else: left >>> 1   # the moves each side has
  own = if mater_moves, do: most - 1, else: most

  if most < 1 do
    {false, c}
  else
    men = rows(clock(c, :mater_index), clock(c, :mater_square), clock(c, :mater_men))
    helpers = rows(clock(c, :helper_index), clock(c, :helper_square), clock(c, :helpers))
    {checks, covered} =   # the squares some man may attack by then: any but the king, any
      Enum.reduce(men, {{0, 0}, {0, 0}}, fn row, {checks, covered} ->
        hits = elem(Map.fetch!(region(r, :hits), row), most)
        {if(row >>> 6 == @mater_king, do: checks, else: join(checks, hits)), join(covered, hits)}
      end)

    king = clock(c, :king)
    {lo, hi} = elem(Map.fetch!(region(r, :reach), @other_king * 64 + king), own)
    {checks_lo, checks_hi} = checks
    kings = squares(lo &&& region(r, :kings_lo) &&& checks_lo, hi &&& region(r, :kings_hi) &&& checks_hi)

    if kings == [] do
      {false, c}
    else
      known = Map.get(region(r, :gaps), men, %{})
      {answer, known2, r} = mated_on(kings, r, men, helpers, king, covered, most, own, known)
      r = if known2 === known, do: r, else: region(r, gaps: Map.put(region(r, :gaps), men, known2))
      {answer, clock(c, regions: put_elem(clock(c, :regions), clock(c, :region), r))}
    end
  end
end

defp rows(index, square, n), do: for(j <- 0..(n - 1)//1, do: elem(index, j) * 64 + elem(square, j))

# known: for each king's square met with the mater's men so, the ways to mate there.
defp mated_on([], r, _, _, _, _, _, _, known), do: {false, known, r}

defp mated_on([k | kings], r, men, helpers, king, {covered_lo, covered_hi} = covered, most, own, known) do
  {net_lo, net_hi, _, flights, _} = elem(region(r, :nets), k)
  open = count(net_lo &&& bnot(covered_lo), net_hi &&& bnot(covered_hi))

  if open > length(helpers) do
    mated_on(kings, r, men, helpers, king, covered, most, own, known)
  else
    {gaps, known, r} =
      case known do
        %{^k => gaps} -> {gaps, known, r}
        _ -> {gaps, r} = make_gaps(r, men, length(helpers), k); {gaps, Map.put(known, k, gaps), r}
      end

    spare = own - Map.fetch!(Map.fetch!(region(r, :moves), @other_king * 64 + king), k)

    if Enum.any?(gaps, fn {cost, open} -> cost <= most and helpers_stand(r, helpers, flights, open, spare) end),
      do: {true, known, r},
      else: mated_on(kings, r, men, helpers, king, covered, most, own, known)
  end
end'''}
EX_TAIL='''
# ==== 15. The interface ====

@doc """
Reads a FEN: {:ok, position}, or {:error, why} with "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo",
"captures" or "checks" (the last five only when strict, which it is unless told otherwise).
"""
def read_fen(fen, strict \\\\ true) do
  text = List.to_tuple(:binary.bin_to_list(fen))

  case read_fen_bytes(position(), text, tuple_size(text), strict) do
    {@read, p} -> {:ok, p}
    {why, _} -> {:error, elem(@fen_errors, why)}
  end
end

@doc "The squares (a1 = 0) of the rooks that may still castle, or nil: White's on the king's side, on the queen's side, Black's the same."
def rooks(p), do: for(i <- 0..3, do: if((position(p, :castling) >>> i &&& 1) == 1, do: elem(position(p, :castling_rook), i)))

@doc "The en passant square, while a legal capture onto it exists, or nil."
def en_passant(p), do: if(position(p, :en_passant) >= 0, do: position(p, :en_passant))

@doc "Plies since the last capture or pawn move."
def halfmove(p), do: position(p, :halfmove)

@doc "The legal moves, each from ||| to <<< 6 ||| flags <<< 12."
def legal_moves(p), do: moves(p)

@doc "The number of lines of this many legal moves."
def perft(p, depth), do: lines_from(p, depth)

@doc "The memory of the searches: give it to the first question, and what comes back to the next one."
def new_search do
  search(@NEST@)
end

@doc """
Can White (white = true) or Black never be mated from here, whatever legal moves are played?@RULEDOC@
Returns {{proven, reason, moves}, search}: what the answer rests on, and how many moves the searches made.
"""
def cannot_be_mated(search, p, white@RP@) do
  {proof, search} = prove(search, p, white@RA@)
  {{proof(proof, :proven), elem(@reason_names, proof(proof, :reason)), proof(proof, :moves)}, search}
end

@doc """
Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves: true
and at threefold repetition with threefold: true; and at a dead position.
"""
def new_game(p, options \\\\ []) do
  game_open(game(search: new_search()), p, Keyword.get(options, :fifty_moves, false), Keyword.get(options, :threefold, false))
end

@doc "Plays a move; promotion is nil, ?q, ?r, ?b or ?n. {:ok, game}, or :error when it is not legal or the game is over."
def play(g, from, to, promotion \\\\ nil) do
  kind = %{nil => 0, ?q => @queen, ?r => @rook, ?b => @bishop, ?n => @knight}[promotion]
  {played, g} = play_move(g, from, to, kind)
  if played, do: {:ok, g}, else: :error
end

@doc "May the side to move claim a draw?"
def can_claim?(g), do: may_claim(g)

def position_of(g), do: game(g, :position)
@doc "\\"ongoing\\" until the game ends."
def result(g), do: elem(@result_names, game(g, :result))
@doc "How many times the position has occurred."
def repetitions(g), do: game(g, :repetitions)
@doc "The ply at which White (true) or Black was proven unable to mate, or -1."
def down_at(g, white), do: if(white, do: game(g, :white_down_at), else: game(g, :black_down_at))
@doc "The result when the flag of White (true) or Black falls, or with resigns when that side resigns."
def verdict(g, white, resigns \\\\ false), do: elem(@result_names, verdict_of(g, white, resigns))
'''
def build(full):
    l=Elixir(Unit(full,False,True)); b=l.run()
    for n in l.OWN: b=b.replace('@'+n+'@\n',(EX_OWN[n]+'\n') if n in EX_OWN and (full or 'region' not in EX_OWN[n] and n!='set_has') else '')
    nest={}
    for s in l.u.structs_():
        n=s['name']
        if n=='Region': t='Record.defrecordp(:region, started: false, wp_lo: 0, wp_hi: 0, bp_lo: 0, bp_hi: 0, mater: -1, helpers: 0, kings_lo: 0, kings_hi: 0, depth: 0,\n  nets: {}, reach: %{}, hits: %{}, moves: %{}, fronts: %{}, gaps: %{})\n'
        elif n=='PositionSet': t='Record.defrecordp(:position_set, tags: %{})\n'
        else:
            q=[]
            for f in s['fields']:
                z=l.zero(f)
                if z is None: z='nil'; nest.setdefault(n,[]).append((f['name'],'{'+', '.join([f"{snake(f['ty'][1][1])}()"]*f['n'])+'}'))
                elif is_struct(f['ty']) and f['name']!='region': z='nil'; nest.setdefault(n,[]).append((f['name'],{'Search':'new_search()','Clock':'clock(regions: {region(), region()})'}.get(f['ty'][1]) or f"{snake(f['ty'][1])}()"))
                if f['name']=='region': z='0'
                q.append((f['name'],z,' '.join(l.u.trailing.pop(f['line'],[])) if False else ''))
            t=f'Record.defrecordp(:{snake(n)}, '+', '.join(a+': '+z for a,z,_ in q)+')\n'
        b=b.replace('@'+n+'@\n',t)
    b=re.sub(r'(^# [^\n]*\n)+\n+(?=(# |@|defp|Record))',lambda m:m.group(0) if '====' in m.group(0) else m.group(0) if re.search(r'(Record|@)',b[m.end():m.end()+1]) else '',b,flags=re.M)
    i=b.index('# ==== 3. The position'); b=b[:i]+EX_BITS+(('# How many bits a number below 512 has.\n@bits_in Mateless.Tables.bits_in()\n\n') if False else '')+b[i:]
    tail=EX_TAIL.replace('@RULEDOC@',' With a move rule\n(150 plies: the 75-move rule; 0: none) only mates before it count.' if full else '').replace('@RP@',', move_rule \\\\ 0' if full else '').replace('@RA@',', move_rule' if full else '')
    tail=tail.replace('@NEST@',', '.join(a+': '+z for a,z in nest['Search']))
    m=re.findall(r'^(\d) (\d+) (\d+) (\d+) (\d+) (\d+)$',open(HERE+'/elixir_magics.txt').read(),re.M)
    def mg(k):
        q=[f'{{0x{int(a):X}, 0x{int(c):X}, {s}, {z}}}' for t,_,a,c,s,z in m if t==k]; return ',\n'.join('    '+', '.join(q[i:i+4]) for i in range(0,64,4))
    body=b+tail
    for n in re.findall(r'^@([a-z_0-9]+) -?\d+$',body,re.M):
        if len(re.findall(r'@'+n+r'\b',re.sub(r'#.*','',body)))==1: body=re.sub(r'^@'+n+r' .*\n','',body,flags=re.M)
    out=EX_HEAD%(', full version' if full else '')+EX_TABLES.replace('@ROOKS@',mg('0')).replace('@BISHOPS@',mg('1'))+EX_MODULE+'\n'.join('  '+x if x else x for x in body.split('\n')).rstrip()+'\nend\n'
    n=__import__('collections').Counter(re.findall(r'\bt\d+(?:_lo|_hi)?\b',out)); out=re.sub(r'\bt\d+(?:_lo|_hi)?\b',lambda m:'_' if n[m.group(0)]==1 else m.group(0),out)
    return re.sub(r'\n{3,}','\n\n',out)
EX_LOCK='''@ABOUT@#
# Here a set is two numbers of 32 bits, lo (bit 0 = a1) and hi (bit 0 = a5): Erlang counts fast on numbers below 2^59, not
# on 64 bits. A loop is a function that calls itself (name_loop1).

defmodule Lock do
  @moduledoc "Which side can never be mated, whatever legal moves are played, because the pawns, kings and bishops are locked."
  import Bitwise
  require Record
  @compile {:inline, @INLINE@}

@BODY@

  @doc "The pieces of a FEN. The en passant square counts only if a pawn can capture onto it."
  def from_fen(fen), do: read_pieces(pieces(), List.to_tuple(:binary.bin_to_list(fen)), byte_size(fen))

  @doc \"\"\"
  The same from your own bitboards, integers of 64 bits: `Lock.new(white_king: 1 <<< 4, black_king: 1 <<< 60, white_pawns: 0xFF00)`.
  The sets are @SETS@;
  true or false are @FLAGS@.
  \"\"\"
  def new(fields) do
    Enum.reduce(fields, pieces(), fn
@NEW@
    end)
  end
end
'''
EX_LOCK_BITS='''@bit_lo List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 1 <<< sq, else: 0))
@bit_hi List.to_tuple(for sq <- 0..63, do: if(sq < 32, do: 0, else: 1 <<< (sq - 32)))
defp bit_lo(sq), do: elem(@bit_lo, sq)
defp bit_hi(sq), do: elem(@bit_hi, sq)
'''
def make_lock(v):
    full=v=='lock-full'; l=Elixir(Unit(full,True,True)); b=l.run()
    for s in l.u.structs_():
        q=[]
        for i,f in enumerate(s['fields']):
            assert is_arr(f['ty']) is False; q.append(f['name']+': '+l.zero(f))
        b=b.replace('@'+s['name']+'@\n','Record.defrecordp(:'+snake(s['name'])+', '+', '.join(q)+')\n')
    b=re.sub(r'(?m)^defp (cannot_be_mated|locked|stalemated_flagged)\((.*)\) do$',r'def \1?(\2) do',b).replace('defp never_mated(','def never_mated(')
    b=re.sub(r'(^# [^\n]*\n)+\n+(?=(# |@|defp?|Record))',lambda m:m.group(0) if '====' in m.group(0) or re.search(r'(Record|@)',b[m.end():m.end()+1]) else '',b,flags=re.M)
    bits=EX_BITS[EX_BITS.index('# The lowest square of a set'):EX_BITS.index('# The attacks of a rook')]
    bits=bits.replace('# The lowest square','@lsb_of List.to_tuple(for r <- 0..36, do: Enum.find(0..31, 0, &(rem(1 <<< &1, 37) == r)))\n# The lowest square',1)
    used=lambda n,x:re.search(r'(?<![@\w:])'+n+r'\(',x)
    b=(EX_LOCK_BITS if used('bit_lo',b) or used('bit_hi',b) else '')+'\n'+(bits if used('lsb',b) or used('count',b) or used('pop',b) or used('lsb32',b) else '')+'\n'+b
    for n in re.findall(r'^@([a-z_0-9]+) -?\d+$',b,re.M):
        if len(re.findall(r'@'+n+r'\b',re.sub(r'#.*','',b)))==1: b=re.sub(r'^@'+n+r' .*\n','',b,flags=re.M)
    n=__import__('collections').Counter(re.findall(r'\bt\d+(?:_lo|_hi)?\b',b)); b=re.sub(r'\bt\d+(?:_lo|_hi)?\b',lambda m:'_' if n[m[0]]==1 else m[0],b)
    small=[(x,k) for x,k in(('lsb32',1),('lsb',2),('pop',2),('count32',1),('bit_lo',1),('bit_hi',1),('knight_from',1),('king_from',1)) if re.search(r'(?m)^defp '+x+r'\(',b)]
    P=l.u.struct['Pieces']['fields']; sets=[f['name'][:-3] for f in P if f['name'].endswith('_lo')]; flags=[f['name'] for f in P if f['ty']==BOOL]
    parts=dict(ABOUT=''.join('# '+x+'\n' for x in about(full,116)),INLINE=', '.join(f'{x}: {k}' for x,k in small),BODY='\n'.join('  '+x if x else x for x in b.strip('\n').split('\n')),
        SETS=', '.join(sets),FLAGS=', '.join(flags),NEW='\n'.join([f'      {{:{n}, w}}, p -> pieces(p, {n}_lo: w &&& 0xFFFFFFFF, {n}_hi: w >>> 32)' for n in sets]+[f'      {{:{n}, yes}}, p -> pieces(p, {n}: yes)' for n in flags]))
    write('elixir',v,'lock.ex',re.sub(r'\n{3,}','\n\n',re.sub(r'@([A-Z]+)@',lambda m:parts[m[1]],EX_LOCK)))
def make(v):
    write('elixir',v,'mateless.ex',build(v=='full')); write('elixir',v,'test.exs',test('test.exs',v=='full',', move_rule'))
