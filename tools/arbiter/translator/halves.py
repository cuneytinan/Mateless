# For languages that count fastest in 32 bits: every set of squares becomes two halves, lo (squares 0 to 31) and hi.
# A pass over the whole unit, before the language writes it. W is the type of a half.
from back import *
W='w32'
M32=0xFFFFFFFF
def C(v): return X('const',W,v&M32)
def isc(x,v=None): return x.op=='const' and (v is None or x.a[0]==(v&M32))
def I(v): return X('const',INT,v)
def structs_(u): return [d for k,d in u.order if k=='struct']
Unit.structs_=structs_
class Halves:
    """gen: functions written by hand for the language (their bodies are not translated)."""
    def __init__(h,l,skip=()):
        h.l=l; h.u=l.u; h.skip=set(skip); h.bits={}; h.vars={}; h.gl={}; h.known={}; h.pairs=getattr(l,'PAIRS',False); h.boards={}
        u=h.u
        for g in u.globals: h.globalv(g)
        for s in u.structs_(): h.struct(s)
        for f in u.funcs: h.func(f)
    # --- pieces
    def pair(h,v):
        if v not in h.vars:
            a,b=V(v.name+'_lo',W,v.kind),V(v.name+'_hi',W,v.kind)
            for q in(a,b): q.mutated=v.mutated; q.n=None; q.ptr=False; q.const=v.const
            h.vars[v]=(a,b)
        return h.vars[v]
    def board(h,v):       # a position's bitboards: where the language keeps them in two arrays, the array of the lo and that of the hi
        if not getattr(h.l,'TWO_ARRAYS',False) or v.ty not in(Arr(U64),Arr(W)) or v.name not in('b','after'): return None
        if v not in h.boards:
            h.boards[v]=tuple(V(v.name+k if v.name!='b' else k[1:],Arr(W),v.kind) for k in('_lo','_hi'))
            for q in h.boards[v]: q.mutated=v.mutated; q.n=None; q.ptr=getattr(v,'ptr',False); q.const=v.const
        return h.boards[v]
    def globalv(h,g):
        if g.ty==U64:
            assert g.const; lo,hi=g.init&M32,g.init>>32; h.gl[g]=(lo,hi)
        elif g.ty==Arr(U64):
            if g.init is not None and g.name not in('ROOK_MAGIC','BISHOP_MAGIC'): g.init=[(x&M32,x>>32) for x in g.init] if h.pairs else [y for x in g.init for y in(x&M32,x>>32)]
            g.ty=Arr(W); g.n=g.n and (g.n if h.pairs else 2*g.n)
    def struct(h,s):
        out=[]
        for f in s['fields']:
            if f['ty']==U64:
                for k in('_lo','_hi'): out.append(dict(f,name=f['name']+k,ty=W,half=k))
            elif f['ty']==Arr(U64): f['ty']=Arr(W); f['n']=f['n'] and (f['n'] if h.pairs else 2*f['n']); out.append(f)
            else: out.append(f)
        s['fields'][:]=out; s['by']={f['name']:f for f in out}
    def func(h,f):
        h.f=f; f.tops=[]; ps=[]
        for p in f.params:
            if p.ty==U64: ps+=h.pair(p)
            elif h.board(p): ps+=h.board(p)
            else:
                if p.ty==Arr(U64): p.ty=Arr(W)
                ps.append(p)
        f.params=ps
        if f.name in h.skip:
            if f.ret==U64: f.ret='pair'
            return
        f.body=h.st(f.body)
        while h.dead(f): pass
        if f.ret==U64: f.ret='pair'
    def dead(h,f):        # drops the halves that nothing reads
        reads=set()
        def go(x):
            if isinstance(x,(list,tuple)):
                for y in x: go(y)
            elif isinstance(x,X):
                if x.op=='var': reads.add(x.a[0])
                go(x.a)
            elif isinstance(x,S):
                for k,y in x.__dict__.items():
                    if x.k=='assign' and k=='l' and y.op=='var' or x.k in('decl','for') and k=='v' : continue
                    if x.k=='assign' and k=='r' and x.l.op=='var':
                        me=x.l.a[0]; had=me in reads; go(y)
                        if not had and h.half(me): reads.discard(me)
                        continue
                    if isinstance(y,(list,tuple,X)): go(y)
        go(f.body); n=[0]
        def calls(x): return h.l.has(x,'call') or h.l.has(x,'seq')
        def drop(ss):
            out=[]
            for s in ss:
                v=s.v if s.k=='decl' else s.l.a[0] if s.k=='assign' and s.l.op=='var' else None
                if v is not None and h.half(v) and v not in reads and not calls(s.init if s.k=='decl' else s.r): n[0]+=1; continue
                for k in('a','b','body'):
                    q=getattr(s,k,None)
                    if isinstance(q,list): setattr(s,k,drop(q))
                if getattr(s,'pop',False) and (not s.a or not s.b): s.pop=False
                if s.k=='if' and not s.a and not s.b: n[0]+=1; continue
                if s.k=='if' and s.b is not None and not s.b: s.b=None
                if s.k=='if' and not s.a: s.c=X('un',BOOL,'!',s.c); s.a=s.b; s.b=None; s.elseif=False
                out.append(s)
            return out
        f.body=drop(f.body); return n[0]
    def half(h,v): return v.kind=='local' and v.ty==W
    def fresh(h,ty=W):
        v=h.l.fresh(ty); h.f.locals.append(v); return v
    # --- small algebra
    def op(h,o,a,b):
        if o=='&':
            if isc(a,0) or isc(b,0): return C(0)
            if isc(a,-1): return b
            if isc(b,-1): return a
            if isc(b) or b.op=='var': a=h.mask(a,h.may(b))
            if isc(a) or a.op=='var': b=h.mask(b,h.may(a))
            if isc(a,0) or isc(b,0): return C(0)
        if o in('|','^'):
            if isc(a,0): return b
            if isc(b,0): return a
            if o=='|' and (isc(a,-1) or isc(b,-1)): return C(-1)
        if isc(a) and isc(b): x,y=a.a[0],b.a[0]; return C(x&y if o=='&' else x|y if o=='|' else x^y)
        return X('bin',W,o,a,b)
    def may(h,x):         # the bits that x can have
        if isc(x): return x.a[0]
        if x.op=='var': return h.bits.get(x.a[0],M32)
        if x.op=='bin':
            o,p,q=x.a
            if o=='<<' : return (h.may(p)<<q.a[0])&M32
            if o=='>>' : return h.may(p)>>q.a[0]
            if o=='&': return h.may(p)&h.may(q)
            if o in('|','^'): return h.may(p)|h.may(q)
        return M32
    def mask(h,x,m):      # x without the parts that the mask m takes away
        if x.op=='bin' and x.a[0] in('|','^'):
            p,q=h.mask(x.a[1],m),h.mask(x.a[2],m); return h.op(x.a[0],p,q)
        return C(0) if h.may(x)&m==0 else x
    def inv(h,a): return C(~a.a[0]) if isc(a) else a.a[1] if a.op=='un' and a.a[0]=='~' else X('un',W,'~',a)
    def shl(h,a,n): return C(0) if n>=32 else a if n==0 else C(a.a[0]<<n) if isc(a) else X('bin',W,'<<',a,I(n))
    def shr(h,a,n): return C(0) if n>=32 else a if n==0 else C(a.a[0]>>n) if isc(a) else X('bin',W,'>>',a,I(n))
    def plain(h,x): return x.op in('const','var') or (x.op=='field' and h.l.plainx(x.a[0]))
    def bind(h,x,pre,force=False):
        if h.plain(x) and not force: return x
        v=h.fresh(x.ty); pre.append((v,x)); return X('var',x.ty,v)
    def wrap(h,x,pre):
        if not pre: return x
        def top(q):
            for v,e in q:
                if v is None: top(e.a[1]); top(e.a[2])
                else: h.f.tops+=v if isinstance(v,tuple) else [v]
        top(pre)
        return X('seq',x.ty,[X('let',None,v,e) for v,e in pre],x)
    def constint(h,x):
        if x.op=='const' and x.ty==INT: return x.a[0]
        if x.op=='enum': return h.u.enum[x.a[0]]
        if x.op=='bin' and x.ty==INT:
            a,b=h.constint(x.a[1]),h.constint(x.a[2])
            if a is not None and b is not None: return {'+':a+b,'-':a-b,'*':a*b,'|':a|b,'&':a&b,'^':a^b,'<<':a<<b if b<64 else None}.get(x.a[0])
        return None
    # --- a set of squares -> its halves
    def split(h,x,pre):
        o=x.op; a=x.a
        if o=='const': return C(a[0]),C(a[0]>>32)
        if o=='var':
            v=a[0]
            if v in h.gl: return tuple(C(q) for q in h.gl[v])
            p,q=h.pair(v); return X('var',W,p),X('var',W,q)
        if o=='field':
            t=h.conv(a[0],pre); return tuple(X('field',W,t,a[1]+k,a[2]) for k in('_lo','_hi'))
        if o=='index' and a[0].op=='var' and h.board(a[0].a[0]):
            i=h.conv(a[1],pre); i=i if h.plain(i) or h.constint(a[1]) is not None else h.bind(i,pre); return tuple(X('index',W,X('var',Arr(W),q),i) for q in h.board(a[0].a[0]))
        if o=='index' and hasattr(h.l,'element'):
            r=h.l.element(h,x,pre)
            if r: return r
        if o=='index' and h.pairs:
            b=h.conv(a[0],pre); i=h.conv(a[1],pre); p,q=h.fresh(),h.fresh(); pre.append(((p,q),X('pairat','pair',b,i))); return X('var',W,p),X('var',W,q)
        if o=='index': b,i,j=h.at(x,pre); return X('index',W,b,i),X('index',W,b,j)
        if o=='un': p,q=h.split(a[1],pre); return h.inv(p),h.inv(q)
        if o=='cast':
            return X('cast',W,h.conv(a[0],pre)) if a[0].op!='const' else C(a[0].a[0]),C(0)
        if o=='let':
            p,q=h.split(a[1],pre); v,w=h.pair(a[0]); pre+=[(v,p),(w,q)]; h.f.locals+=[v,w]; return X('var',W,v),X('var',W,w)
        if o=='tern':
            c=h.conv(a[0],pre); r=[]; k=[]; v=c.a[0] if c.op=='var' and not c.a[0].mutated else None
            if v is not None and v in h.known: return h.split(a[1] if h.known[v] else a[2],pre)
            for y,yes in zip(a[1:],(True,False)):
                if v is not None: h.known[v]=yes
                pr=[]; s=h.split(y,pr); r.append((pr,s))
                if v is not None: del h.known[v]
            simple=all(not pr for pr,_ in r)
            if simple and all(h.plain(z) for _,s in r for z in s):
                if not h.plain(c): c=h.bind(c,pre)
                return tuple(X('tern',W,c,r[0][1][i],r[1][1][i]) if str(r[0][1][i])!=str(r[1][1][i]) else r[0][1][i] for i in(0,1))
            v,w=h.fresh(),h.fresh(); h.f.tops+=[v,w]
            def side(pr,s): return h.both(pr,s,v,w)
            pre.append((None,X('pick',W,c,side(*r[0]),side(*r[1]),(v,w)))); return X('var',W,v),X('var',W,w)
        if o=='call':
            f=a[0]; args=h.args(a[1],pre)
            r=h.l.slider(h,f,args,pre)
            if r: return r
            p,q=h.fresh(),h.fresh(); pre.append(((p,q),X('call','pair',f,args))); return X('var',W,p),X('var',W,q)
        if o=='bin':
            op,l,r=a
            if op=='&' and h.ispop(l,r):
                p,q=h.split(l,pre); p=h.bind(p,pre); q=h.bind(q,pre)
                return X('bin',W,'&',p,X('less1',W,p)),X('tern',W,X('bin',BOOL,'!=',p,C(0)),q,X('bin',W,'&',q,X('less1',W,q)))
            if op in('&','|','^'):
                p,q=h.split(l,pre); s,t=h.split(r,pre); return h.op(op,p,s),h.op(op,q,t)
            n=h.constint(r) if op in('<<','>>') else None
            if op=='<<' and n is None:
                one=l.a[0] if l.op=='cast' else l
                assert one.op=='const' and one.a[0]==1,('shift by a variable',h.f.name)
                s=h.conv(r,pre); s=h.bind(s,pre); return X('bitlo',W,s),X('bithi',W,s)
            assert n is not None,(op,h.f.name)
            p,q=h.split(l,pre)
            if op=='<<':
                if n>=32: return C(0),h.shl(p,n-32)
                if not isc(p): p=h.bind(p,pre)
                return h.shl(p,n),h.op('|',h.shl(q,n),h.shr(p,32-n))
            if n>=32: return h.shr(q,n-32),C(0)
            if not isc(q): q=h.bind(q,pre)
            return h.op('|',h.shr(p,n),h.shl(q,32-n)),h.shr(q,n)
        raise Exception((o,h.f.name))
    def both(h,pr,s,v,w): return [*pr,(v,s[0]),(w,s[1])]
    def ispop(h,l,r):     # w & (w - 1)
        return r.op=='bin' and r.a[0]=='-' and r.a[2].op=='const' and r.a[2].a[0]==1 and (str(r.a[1])==str(l) or (l.op=='let' and r.a[1].op=='var' and r.a[1].a[0] is l.a[0]))
    def at(h,x,pre):      # the array, the index of lo and that of hi
        b=h.conv(x.a[0],pre); n=h.constint(x.a[1])
        if n is not None: return b,I(2*n),I(2*n+1)
        i=h.conv(x.a[1],pre); t=h.bind(X('bin',INT,'<<',i,I(1)),pre)
        return b,t,X('bin',INT,'|',t,I(1))
    def args(h,xs,pre):
        out=[]
        for y in xs:
            if y.ty==U64: out+=h.split(y,pre)
            elif y.op=='var' and h.board(y.a[0]): out+=[X('var',Arr(W),q) for q in h.board(y.a[0])]
            else: out.append(h.conv(y,pre))
        return out
    def under(h,x):
        pre=[]; r=h.conv(x,pre); return h.wrap(r,pre)
    # --- everything else
    def conv(h,x,pre):
        o=x.op; a=x.a
        if x.ty==U64: raise Exception(('u64',x,h.f.name))
        if o in('const','enum','char','text'): return x
        if o=='var':
            if a[0].ty==Arr(U64): a[0].ty=Arr(W)
            return X('var',a[0].ty,a[0])
        if o=='bin':
            op,l,r=a
            if op in('&&','||'):
                l=h.conv(l,pre); return X('bin',BOOL,op,l,h.under(r))
            if l.ty==U64:
                assert op in('==','!='),op
                if r.op=='const' and r.a[0]==0:
                    one=l.op=='bin' and l.a[0]=='&' and h.isbit(l.a[2])
                    p,q=h.split(l,pre); return X('bin',BOOL,op,h.op('|',p,q),C(0))
                p,q=h.split(l,pre); s,t=h.split(r,pre)
                return X('bin',BOOL,'&&' if op=='==' else '||',X('bin',BOOL,op,p,s),X('bin',BOOL,op,q,t))
            return X('bin',x.ty,op,h.conv(l,pre),h.conv(r,pre))
        if o=='tern': return X('tern',x.ty,h.conv(a[0],pre),h.under(a[1]),h.under(a[2]))
        if o=='cast' and a[0].ty==U64: return X('cast',INT,h.split(a[0],pre)[0])
        if o=='let': pre.append((a[0],h.conv(a[1],pre))); return X('var',x.ty,a[0])
        if o=='call':
            n=a[0]
            if n in('grow_u64',): q=[h.conv(y,pre) for y in a[1]]; return X('call',Arr(W),'grow_w32',[q[0],h.dbl(q[1]),h.dbl(q[2])])
            if n=='new_u64': return X('call',Arr(W),'new_w32',[h.dbl(h.conv(a[1][0],pre))])
            if n in('lsb','count') and a[1][0].op=='cast': return X('call',INT,n+'32',[h.conv(a[1][0].a[0],pre)])
            return X('call',x.ty,n,h.args(a[1],pre))
        ty=Arr(W) if x.ty==Arr(U64) else x.ty
        return X(o,ty,*[h.conv(y,pre) if isinstance(y,X) else [h.conv(z,pre) for z in y] if isinstance(y,list) else y for y in a])
    def isbit(h,x): return False
    def dbl(h,x):
        n=h.constint(x); return I(2*n) if n is not None else X('bin',INT,'*',I(2),x)
    # --- statements
    def lets(h,pre,line,out):
        for v,e in pre:
            if v is None: out.append(S('pick',line,x=e))
            elif isinstance(v,tuple): out.append(S('decl2',line,v=v,init=e))
            else: out.append(S('decl',line,v=v,init=e,n=None))
    def reads(h,x,t):     # does x read the variable, field or element t?
        k=str(t)
        def go(y):
            if isinstance(y,list): return any(go(z) for z in y)
            return isinstance(y,X) and (str(y)==k or any(go(z) for z in y.a))
        return go(x)
    def st(h,ss):
        out=[]
        for s in ss:
            k=s.k; pre=[]; L=s.line
            if k=='decl':
                v=s.v
                if v.ty==U64:
                    p,q=h.split(s.init,pre); a,b=h.pair(v)
                    if pre and p.op=='var' and q.op=='var' and pre[-1][0]==(p.a[0],q.a[0]): pre[-1]=((a,b),pre[-1][1]); h.lets(pre,L,out); continue
                    if not v.mutated: h.bits[a],h.bits[b]=h.may(p),h.may(q)     # the bits that they can have
                    h.lets(pre,L,out)
                    out+=[S('decl',L,v=a,init=p,n=None),S('decl',L,v=b,init=q,n=None)]; continue
                if h.board(v): out+=[S('decl',L,v=q,init=None,n=s.n) for q in h.board(v)]; continue
                if v.ty==Arr(U64): v.ty=Arr(W); s.n=s.n and (s.n if h.pairs else 2*s.n)
                if s.init is not None: s.init=h.conv(s.init,pre); h.lets(pre,L,out)
                out.append(s); continue
            if k=='assign':
                if s.l.ty!=U64:
                    l=h.conv(s.l,pre); r=h.conv(s.r,pre); h.lets(pre,L,out); out.append(S('assign',L,l=l,op=s.op,r=r)); continue
                if h.pairs and s.l.op=='index':
                    b=h.conv(s.l.a[0],pre); i=h.conv(s.l.a[1],pre); r=s.r if s.op=='=' else X('bin',U64,s.op[:-1],s.l,s.r)
                    p,q=h.split(r,pre); h.lets(pre,L,out); out.append(S('put2',L,arr=b,i=i,lo=p,hi=q)); continue
                l=h.split(s.l,pre); op=s.op[:-1]
                if op=='&' and h.ispop(s.l,s.r):
                    h.lets(pre,L,out); a,b=l
                    out.append(S('if',L,c=X('bin',BOOL,'!=',a,C(0)),a=[S('assign',0,l=a,op='&=',r=X('less1',W,a))],b=[S('assign',0,l=b,op='&=',r=X('less1',W,b))],elseif=False,pop=True)); continue
                assert op in('','&','|','^'),op
                p,q=h.split(s.r,pre)
                if h.reads(q,l[0]):
                    if h.reads(p,l[1]): q=h.bind(q,pre,True)
                    else: l=(l[1],l[0]); p,q=q,p
                h.lets(pre,L,out)
                for a,b in zip(l,(p,q)):
                    if op in('|','^') and isc(b,0) or op=='&' and isc(b,-1): continue
                    out.append(S('assign',L,l=a,op=s.op,r=b))
                continue
            if k=='return':
                if s.e is None: out.append(s); continue
                if s.e.ty==U64:
                    p,q=h.split(s.e,pre); h.lets(pre,L,out); out.append(S('return2',L,lo=p,hi=q)); continue
                e=h.conv(s.e,pre); h.lets(pre,L,out); out.append(S('return',L,e=e)); continue
            if k=='if':
                c=h.conv(s.c,pre); a=h.st(s.a); b=h.st(s.b) if s.b is not None else None; h.lets(pre,L,out)
                out.append(S('if',L,c=c,a=a,b=b,elseif=s.elseif and b is not None and len(b)==1)); continue
            if k=='while': out.append(S('while',L,c=h.under(s.c),body=h.st(s.body))); continue
            if k=='for':
                a=h.conv(s.a,pre); b=h.conv(s.b,pre); h.lets(pre,L,out); out.append(S('for',L,v=s.v,a=a,rel=s.rel,b=b,step=s.step,body=h.st(s.body))); continue
            if k=='call' and s.e.ty==U64: s.e=X('call',INT,*s.e.a)
            if k=='call': e=h.conv(s.e,pre); h.lets(pre,L,out); out.append(S('call',L,e=e)); continue
            if k=='block': out.append(S('block',L,body=h.st(s.body))); continue
            out.append(s)
        return out
