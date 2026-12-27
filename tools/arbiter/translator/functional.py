# For the functional languages: what each piece of code changes and what is needed after it, so that a loop becomes a
# function of the variables it changes.
from back import *
VALUES=SMALL|{'Pieces'}
class Fun(Lang):
    line_comment='--'
    def isvalue(l,t): return isinstance(t,str) or (is_struct(t) and t[1] in VALUES)     # held in a variable, not in memory
    def prepare(l):
        l.fs={f.name:f for f in l.u.funcs}
        for f in l.u.funcs:
            f.outs=[]
        for f in l.u.funcs: f.outs=[p for p in f.params if is_struct(p.ty) and l.isvalue(p.ty) and not p.const]
        for f in l.u.funcs:
            need=l.livein(f.body,set(),None,None); f.outonly=[p for p in f.outs if p not in need or l.onlyset(f.body,p)]
    def onlyset(l,ss,p):      # are its fields only written?
        def reads(x,left=False):
            if isinstance(x,(list,tuple)): return any(reads(y) for y in x)
            if isinstance(x,X):
                if x.op=='var' and x.a[0] is p: return True
                return any(reads(y) for y in x.a)
            if isinstance(x,S):
                for k,y in x.__dict__.items():
                    if x.k=='assign' and x.op=='=' and k=='l' and y.op=='field' and y.a[0].op=='var' and y.a[0].a[0] is p: continue
                    if isinstance(y,(list,tuple,X)) and reads(y): return True
            return False
        return not reads(ss)
    def root(l,x):            # the variable that an assignment to x changes, when it is held in one
        if x.op=='var': return x.a[0]
        if x.op=='field' and l.isvalue(x.a[0].ty): return l.root(x.a[0])
        return None
    def outcalls(l,x,f):      # calls f on each variable that a call inside x sets
        if isinstance(x,(list,tuple)):
            for y in x: l.outcalls(y,f)
        elif isinstance(x,X):
            if x.op=='call' and x.a[0] in l.fs:
                g=l.fs[x.a[0]]
                for p,a in zip(g.params,x.a[1]):
                    if p in g.outs: f(l.root(a),p in getattr(g,'outonly',()))
            for y in x.a: l.outcalls(y,f)
    def rd(l,x):
        r=set()
        def go(y):
            if isinstance(y,(list,tuple)): [go(z) for z in y]
            elif isinstance(y,X):
                if y.op=='var' and y.a[0].kind!='global': r.add(y.a[0])
                elif y.op=='call' and y.a[0] in l.fs:
                    g=l.fs[y.a[0]]
                    for p,a in zip(g.params,y.a[1]):
                        if p not in getattr(g,'outonly',()): go(a)
                else:
                    for z in y.a: go(z)
        go(x); return r
    def exprs(l,s): return [getattr(s,k) for k in('c','l','r','e','init','a','b') if isinstance(getattr(s,k,None),X)]
    def wr(l,ss):             # the variables that these statements change, but those they declare
        out=set(); own=set()
        for s in ss:
            if s.k=='decl': own.add(s.v)
            if s.k=='assign':
                v=l.root(s.l)
                if v is not None: out.add(v)
            for x in l.exprs(s): l.outcalls(x,lambda v,_:out.add(v))
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list): out|=l.wr(q)
        return out-own
    def jumps(l,ss,kinds=('return','break','continue')):   # a jump out of these statements
        for s in ss:
            if s.k in kinds: return True
            for k in('a','b','body'):
                q=getattr(s,k,None)
                if isinstance(q,list) and l.jumps(q,('return',) if s.k in('while','for') and 'return' in kinds else () if s.k in('while','for') else kinds): return True
        return False
    def loops(l,ss): return any(s.k in('while','for') or any(l.loops(getattr(s,k)) for k in('a','b','body') if isinstance(getattr(s,k,None),list)) for s in ss)
    def ends(l,ss):
        if not ss: return False
        s=ss[-1]
        return s.k in('continue','break','return') or (s.k=='if' and s.b is not None and l.ends(s.a) and l.ends(s.b)) or (s.k=='block' and l.ends(s.body))
    def livein(l,ss,out,brk,cont):
        out=set(out)
        for s in reversed(ss):
            k=s.k
            sets=set()
            for x in l.exprs(s): l.outcalls(x,lambda v,only:sets.add(v) if only else None)
            if k=='decl': out=(out-{s.v}-sets)|(l.rd(s.init) if s.init is not None else set())
            elif k=='assign':
                v=l.root(s.l) if s.l.op=='var' else None
                if v is not None and s.op=='=': out=(out-{v})|l.rd(s.r)
                else: out=out|l.rd(s.l)|l.rd(s.r)
            elif k=='call': out=(out-sets)|l.rd(s.e)
            elif k=='if': out=((l.livein(s.a,out,brk,cont)|(l.livein(s.b,out,brk,cont) if s.b is not None else out))-sets)|l.rd(s.c)
            elif k=='while':
                h=out|l.rd(s.c)
                while True:
                    n=h|l.livein(s.body,h,out,h)
                    if n==h: break
                    h=n
                out=h
            elif k=='for':
                h=out|l.rd(s.b)
                while True:
                    n=h|(l.livein(s.body,h,out,h)-{s.v})
                    if n==h: break
                    h=n
                out=h|l.rd(s.a)|l.rd(s.b)
            elif k=='return': out=(l.rd(s.e) if s.e is not None else set())|set(l.f.outs if getattr(l,'f',None) else ())
            elif k=='break': out=set(brk)
            elif k=='continue': out=set(cont)
            elif k=='block': out=l.livein(s.body,out,brk,cont)
        return out
    def order(l,vs): return sorted(vs,key=lambda v:l.rank[v])
    def number(l,f):
        l.rank={v:i for i,v in enumerate(f.params+f.locals)}
