# The back of the translator: what every language shares. A language is a class that says how it differs.
import re
from front import Unit, X, V, S, U64, INT, BOOL, U8, VOID, TEXT, Arr, Str, is_arr, is_struct
SMALL={'Context','Census','Reach','Family','Boxes','Proof'}   # short-lived records
CMP={'==','!=','<','>','<=','>='}

def camel(n):
    p=n.split('_'); return p[0]+''.join(x[:1].upper()+x[1:] for x in p[1:]) if not n.isupper() and '_' in n else n
def pascal(n): c=camel(n); return c[:1].upper()+c[1:]

class Lang:
    ext='txt'; IND='    '; line_comment='//'; reserved=set(); semi=';'; paren_cond=True; WIDTH=120
    def __init__(l,unit):
        l.u=unit; l.out=[]; l.level=0; l.taken=set(); l.names={}
        l.pending=sorted(unit.comments); l.pi=0
        for g in unit.globals: g.out=l.gname(g.name)
        l.fnames={f.name:l.fname(f.name) for f in unit.funcs}
        l.prepare()
    def prepare(l): pass
    def unique_loops(l,avoid=()):   # loop variables get names of their own, where a loop's variable lives on after it
        for f in l.u.funcs:
            used={v.name for v in f.params}|{v.name for v in f.locals if not getattr(v,'loop',False)}|set(avoid)
            for v in f.locals:
                if getattr(v,'loop',False):
                    n=v.name; k=2
                    while n in used: n=v.name+str(k); k+=1
                    used.add(n); v.out=l.vname(n)
    # ---- names
    def safe(l,n): return n+'_' if n in l.reserved else n
    def gname(l,n): return l.safe(n if n.isupper() or n[0].isupper() else camel(n))
    def fname(l,n): return l.safe(camel(n))
    def vname(l,n): return l.safe(camel(n))
    def field(l,n): return l.safe(camel(n))
    def ename(l,n): return l.safe(n)
    def sname(l,n): return n
    def rename_comment(l,t):
        def f(m):
            w=m.group(0)
            if w in l.fnames and ('_' in w or m.string[m.end():m.end()+1]=='('): return l.fnames[w]
            if '_' in w and w.lower()==w: return l.vname(w)
            return w
        t=re.sub(r'\b->\b','.',t).replace('*moves','moves')
        return re.sub(r'\b[a-z][a-z0-9_]*\b',f,t) if True else t
    # ---- output
    def w(l,t=''): l.out.append((l.IND*l.level+t) if t else '')
    def comment(l,lines):
        for t in lines: l.w(l.line_comment+' '+l.rename_comment(t) if t else l.line_comment)
    def comments_before(l,line):
        while l.pi<len(l.pending) and l.pending[l.pi]<line:
            c=l.u.comments[l.pending[l.pi]]; l.pi+=1
            if c[0].startswith('====') or True:
                if l.level==l.base and l.out and l.out[-1]!='': l.w()
                l.comment(c)
                if c[0].startswith('===='): l.w()
    base=0
    def tail(l,line,at):      # the comment behind the code of this line, put behind the first line written for it
        t=l.u.trailing.get(line)
        if not t or at>=len(l.out): return
        del l.u.trailing[line]
        text=' '.join(l.rename_comment(x) for x in t)
        s=l.out[at]+'   '+l.line_comment+' '+text
        if len(s)<=l.WIDTH+10: l.out[at]=s
        else:
            ind=re.match(r'\s*',l.out[at]).group(0)
            l.out.insert(at,ind+l.line_comment+' '+text)
    # ---- expressions: (text, class)
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        return str(v)
    def hexa(l,v): return f'0x{v:X}' if v<256 else f'0x{v:016X}'
    def e(l,x): return l.ex(x)[0]
    def atom(l,x):
        t,k=l.ex(x); return t if k=='atom' else '('+t+')'
    def side(l,x,parent,right=False): return l.sided(l.ex(x),parent,right)
    def sided(l,tk,parent,right=False):
        t,k=tk
        if k=='atom': return t
        if k=='un': return t if not t.startswith('-') else '('+t+')'
        ok=False
        if parent in('+','-'): ok=k=='*' or (k in('+','-') and not right)
        elif parent=='*': ok=k=='*' and not right
        elif parent in('&','|','^'): ok=k==parent
        elif parent=='cmp': ok=k in('+','-','*')
        elif parent=='&&': ok=k in('cmp','&&')
        elif parent=='||': ok=k in('cmp','||')
        return t if ok else '('+t+')'
    NOT='!'; AND='&&'; OR='||'
    def ex(l,x):
        o=x.op; a=x.a
        if o=='const': return l.lit(a[0],x.ty),'atom' if not(isinstance(a[0],int) and a[0]<0) else 'un'
        if o=='char': return l.char(a[0]),'atom'
        if o=='enum': return l.ename(a[0]),'atom'
        if o=='text': return '"'+a[0]+'"','atom'
        if o=='var': return l.var(a[0]),'atom'
        if o=='field': return l.getfield(a[0],a[1],a[2]),'atom'
        if o=='index': return l.index(a[0],a[1]),'atom'
        if o=='byte': return l.byte(a[0])
        if o=='cast': return l.cast(x.ty,a[0])
        if o=='tern': return l.tern(x.ty,*a)
        if o=='call': return l.call(a[0],a[1]),'atom'
        if o=='un':
            if a[0]=='!': return l.NOT+l.atom(a[1]),'un'
            return l.unary(a[0],a[1],x.ty)
        op,p,q=a
        if op=='&&': return l.side(p,'&&')+' '+l.AND+' '+l.side(q,'&&'),'&&'
        if op=='||': return l.side(p,'||')+' '+l.OR+' '+l.side(q,'||'),'||'
        if op in CMP: return l.compare(op,p,q),'cmp'
        if x.ty==U64: return l.bin64(op,p,q)
        return l.binint(op,p,q)
    def char(l,c): return "'"+chr(c)+"'"
    def var(l,v): return v.out if v.out else l.vname(v.name)
    def getfield(l,o,n,f): return l.atom(o)+'.'+l.field(n)
    def index(l,o,i): return l.atom(o)+'['+l.idx(i)+']'
    def idx(l,i): return l.e(i)
    def byte(l,x): return l.ex(x)
    def cast(l,ty,x): raise Exception('cast')
    def unary(l,op,x,ty): return op+l.atom(x),'un'
    def compare(l,op,p,q): return l.side(p,'cmp')+' '+op+' '+l.side(q,'cmp')
    def bin64(l,op,p,q): return l.plain(op,p,q)
    def binint(l,op,p,q): return l.plain(op,p,q)
    def plain(l,op,p,q,show=None):
        s=show or op
        if op in('<<','>>'): return l.atom(p)+' '+s+' '+l.atom(q),'shift'
        if op=='/' or op=='%': return l.atom(p)+' '+s+' '+l.atom(q),'*'
        return l.side(p,op)+' '+s+' '+l.side(q,op,True),op
    def tern(l,ty,c,a,b): return l.side3(c)+' ? '+l.side3(a)+' : '+l.side3(b,True),'tern'
    def side3(l,x,last=False):
        t,k=l.ex(x); return '('+t+')' if k=='tern' and not last else t
    def call(l,f,args): return l.fnames[f]+'('+', '.join(l.arg(x) for x in args)+')' if f in l.fnames else l.platform(f,args)
    def arg(l,x): return l.e(x)
    def platform(l,f,args): return l.vname(f)+'('+', '.join(l.e(x) for x in args)+')'
    # ---- statements
    def cond(l,x): return '('+l.e(x)+')' if l.paren_cond else l.e(x)
    def st(l,ss):
        for s in ss:
            l.comments_before(s.line); at=len(l.out); getattr(l,'s_'+s.k)(s); l.tail(s.line,at)
    def body(l,ss):
        l.level+=1; l.st(ss); l.level-=1
    def open_(l,head): l.w(head+' {')
    def close_(l,more=''): l.w('}'+more)
    def s_block(l,s): l.open_(''); l.body(s.body); l.close_()
    def s_if(l,s):
        l.open_('if '+l.cond(s.c)); l.if_rest(s)
    def if_rest(l,s):
        l.body(s.a)
        while s.b is not None:
            if s.elseif and len(s.b)==1:
                s=s.b[0]; l.w('} else if '+l.cond(s.c)+' {'); at=len(l.out)-1; l.body(s.a); l.tail(s.line,at)
            else:
                l.w('} else {'); l.body(s.b); break
        l.close_()
    def s_while(l,s): l.open_('while '+l.cond(s.c)); l.body(s.body); l.close_()
    def s_for(l,s):
        v=l.var(s.v); inc=v+'++' if s.step==1 else v+'--' if s.step==-1 else f'{v} += {s.step}' if s.step>0 else f'{v} -= {-s.step}'
        l.open_(f'for ({l.tname(INT)} {v} = {l.e(s.a)}; {v} {s.rel} {l.side(s.b,"cmp")}; {inc})'); l.body(s.body); l.close_()
    def s_return(l,s): l.w('return'+(' '+l.e(s.e) if s.e is not None else '')+l.semi)
    def s_break(l,s): l.w('break'+l.semi)
    def s_continue(l,s): l.w('continue'+l.semi)
    def s_call(l,s): l.w(l.e(s.e)+l.semi)
    def s_assign(l,s): l.w(l.assign(s.l,s.op,s.r)+l.semi)
    def assign(l,x,op,r):
        t=l.e(x)
        if x.ty==INT and r.op=='const' and r.a[0]==1 and op in('+=','-='): return t+('++' if op=='+=' else '--')
        return t+' '+op+' '+l.e(r)
    def s_decl(l,s):
        v=s.v; t=l.tname(v.ty)
        if s.n: l.w(f'{t} {l.var(v)} = {l.newarr(v.ty[1],str(s.n))};')
        elif is_struct(v.ty) and s.init is None: l.w(f'{t} {l.var(v)} = {l.newstruct(v.ty[1])};')
        elif s.init is None: l.w(f'{t} {l.var(v)};')
        else: l.w(f'{t} {l.var(v)} = {l.e(s.init)};')
    # ---- the whole
    def run(l):
        for k,d in l.u.order:
            line=d.line if hasattr(d,'line') else d['line']
            l.comments_before(line); at=len(l.out); getattr(l,'d_'+k)(d); l.tail(line,at)
        return '\n'.join(l.out)
    def d_proto(l,p): pass
    def params(l,f): return ', '.join(l.param(p) for p in f.params)
    def param(l,p): return l.tname(p.ty)+' '+l.var(p)
    def end_func(l): l.w()

    # ---- passes over the tree
    def fresh(l,ty,hint='t'):
        l.n_fresh=getattr(l,'n_fresh',0)+1; v=V(f'{hint}{l.n_fresh}',ty,'local'); v.mutated=True; v.n=None; v.ptr=False; return v
    def has(l,x,op):
        if not isinstance(x,X): return False
        return x.op==op or any(l.has(y,op) if isinstance(y,X) else any(l.has(z,op) for z in y) if isinstance(y,list) else False for y in x.a)
    def hoist(l,ss):         # no ?: in the language: every one becomes an if statement
        out=[]
        def pull(x,pre):     # x without ?:, the statements it needs in pre
            if not l.has(x,'tern'): return x
            if x.op=='tern':
                v=l.fresh(x.ty); d=S('decl',0,v=v,init=None,n=None); pre.append(d); pre.extend(choose(X('var',x.ty,v),'=',x)); return X('var',x.ty,v)
            return X(x.op,x.ty,*[pull(y,pre) if isinstance(y,X) else [pull(z,pre) for z in y] if isinstance(y,list) else y for y in x.a])
        def choose(t,op,x):
            if x.op!='tern':
                pre=[]; r=pull(x,pre); return pre+[S('assign',0,l=t,op=op,r=r)]
            pre=[]; c=pull(x.a[0],pre)
            return pre+[S('if',0,c=c,a=choose(t,op,x.a[1]),b=choose(t,op,x.a[2]),elseif=x.a[2].op=='tern')]
        for s in ss:
            pre=[]; k=s.k
            if k=='decl' and s.init is not None and l.has(s.init,'tern'):
                if s.init.op=='tern':
                    out.append(S('decl',s.line,v=s.v,init=None,n=None)); s.v.mutated=True; out+=choose(X('var',s.v.ty,s.v),'=',s.init); continue
                r=pull(s.init,pre); out+=pre+[S('decl',s.line,v=s.v,init=r,n=s.n)]; continue
            if k=='assign' and l.has(s.l,'tern'): t=pull(s.l,pre); out+=pre; pre=[]; s=S('assign',s.line,l=t,op=s.op,r=s.r)
            if k=='assign' and l.has(s.r,'tern'):
                if s.r.op=='tern': q=choose(s.l,s.op,s.r); q[0].line=s.line; out+=q; continue
                r=pull(s.r,pre); out+=pre+[S('assign',s.line,l=s.l,op=s.op,r=r)]; continue
            if k=='return' and s.e is not None and l.has(s.e,'tern'):
                if s.e.op=='tern':
                    c=pull(s.e.a[0],pre); out+=pre+[S('if',s.line,c=c,a=l.hoist([S('return',0,e=s.e.a[1])]),b=None,elseif=False)]+l.hoist([S('return',0,e=s.e.a[2])]); continue
                r=pull(s.e,pre); out+=pre+[S('return',s.line,e=r)]; continue
            if k=='call' and l.has(s.e,'tern'): r=pull(s.e,pre); out+=pre+[S('call',s.line,e=r)]; continue
            if k=='if':
                c=pull(s.c,pre); b=l.hoist(s.b) if s.b is not None else None
                out+=pre+[S('if',s.line,c=c,a=l.hoist(s.a),b=b,elseif=s.elseif and len(b)==1)]; continue
            if k=='while': assert not l.has(s.c,'tern'),s.line; out.append(S('while',s.line,c=s.c,body=l.hoist(s.body))); continue
            if k=='for':
                a=pull(s.a,pre); b=pull(s.b,pre); out+=pre+[S('for',s.line,v=s.v,a=a,rel=s.rel,b=b,step=s.step,body=l.hoist(s.body))]; continue
            if k=='block': out.append(S('block',s.line,body=l.hoist(s.body))); continue
            out.append(s)
        return out

    # ---- small functions written out where they are called (for interpreters, where a call is dear)
    def uses_of(l,x,v):      # the most on one way through x
        if isinstance(x,X) and x.op=='tern': return l.uses_of(x.a[0],v)+max(l.uses_of(x.a[1],v),l.uses_of(x.a[2],v))
        return (1 if x.op=='var' and x.a[0] is v else 0)+sum(l.uses_of(y,v) if isinstance(y,X) else sum(l.uses_of(z,v) for z in y) if isinstance(y,list) else 0 for y in x.a) if isinstance(x,X) else 0
    def subst(l,x,m):
        if not isinstance(x,X): return x
        if x.op=='var' and x.a[0] in m: return m[x.a[0]](x)
        x=X(x.op,x.ty,*[l.subst(y,m) if isinstance(y,X) else [l.subst(z,m) for z in y] if isinstance(y,list) else y for y in x.a])
        return (x.a[1] if x.a[0].a[0] else x.a[2]) if x.op=='tern' and x.a[0].op=='const' else x
    def sure(l,x,v):         # is the first use of v on the way through x one that is always reached?
        def go(x,free):      # True/False at the first use, None when there is none
            if not isinstance(x,X): return None
            if x.op=='var': return free if x.a[0] is v else None
            if x.op=='tern':
                r=go(x.a[0],free)
                if r is not None: return r
                return False if any(l.uses_of(y,v) for y in x.a[1:]) else None
            if x.op=='bin' and x.a[0] in('&&','||'):
                r=go(x.a[1],free); return r if r is not None else (False if l.uses_of(x.a[2],v) else None)
            for y in x.a:
                for z in (y if isinstance(y,list) else [y]):
                    r=go(z,free)
                    if r is not None: return r
            return None
        return go(x,True)
    def plainx(l,x): return x.op in('const','enum','var') or (x.op=='field' and l.plainx(x.a[0])) or x.op=='text'
    LET=True; FRESH=False
    ANYWHERE=True            # can a new variable be set in the middle of an expression that may not be reached?
    def inl(l,x,sure=True):
        if not isinstance(x,X): return x
        def part(i): return sure and (l.ANYWHERE or not((x.op=='tern' and i>0) or (x.op=='bin' and x.a[0] in('&&','||') and i>1)))
        x=X(x.op,x.ty,*[l.inl(y,part(i)) if isinstance(y,X) else [l.inl(z,sure) for z in y] if isinstance(y,list) else y for i,y in enumerate(x.a)])
        if x.op=='call' and x.a[0] in l.small_f:
            f=l.small_f[x.a[0]]; e=f.body[0].e; m={}
            for p,a in zip(f.params,x.a[1]):
                n=l.uses_of(e,p)
                if l.plainx(a) and not (n>2 and a.op=='field') or n<=1: m[p]=(lambda a:lambda _:a)(a)
                elif l.LET and sure and l.sure(e,p):
                    v=l.fresh(p.ty); l.f_now.locals.append(v)
                    def f_(first,v=v,a=a):
                        def g(_,st=[True]):
                            if st[0]: st[0]=False; return X('let',v.ty,v,a)
                            return X('var',v.ty,v)
                        return g
                    m[p]=f_(True)
                else: return x
            return l.subst(e if l.ANYWHERE and not l.FRESH else l.freshen(e,{}),m)
        return x
    def freshen(l,x,m):      # the variables set inside x, each under a new name
        if not isinstance(x,X): return x
        if x.op=='let':
            e=l.freshen(x.a[1],m); m[x.a[0]]=v=l.fresh(x.a[0].ty); l.f_now.locals.append(v); return X('let',x.ty,v,e)
        if x.op=='var' and x.a[0] in m: return X('var',x.ty,m[x.a[0]])
        return X(x.op,x.ty,*[l.freshen(y,m) if isinstance(y,X) else [l.freshen(z,m) for z in y] if isinstance(y,list) else y for y in x.a])
    def inline_all(l,extra=(),never=()):
        l.small_f={}
        for f in l.u.funcs:
            l.f_now=f; l.inl_body(f.body)
            if (f.inline or f.name in extra) and f.name not in never and len(f.body)==1 and f.body[0].k=='return' and not any(p.mutated for p in f.params): l.small_f[f.name]=f
        called=set()
        def calls(x):
            if isinstance(x,list): [calls(y) for y in x]
            elif isinstance(x,X):
                if x.op=='call': called.add(x.a[0])
                for y in x.a: calls(y)
            elif isinstance(x,S): [calls(y) for y in x.__dict__.values() if isinstance(y,(X,list))]
        for f in l.u.funcs: calls(f.body)
        gone=[d for k,d in l.u.order if k=='func' and d.name in l.small_f and d.static and d.name not in called]
        l.u.order=[(k,d) for k,d in l.u.order if d not in gone]
        for d in gone:       # and what was said of them
            for x in [x for x in l.pending if x+len(l.u.comments[x])==d.line and not l.u.comments[x][0].startswith('====')]: l.pending.remove(x)
    def inl_body(l,ss):
        for s in ss:
            for k in('c','l','r','e','init','a','b'):
                x=getattr(s,k,None)
                if isinstance(x,X): setattr(s,k,l.inl(x,l.ANYWHERE or s.k!='while'))
            for k in('a','b','body'):
                x=getattr(s,k,None)
                if isinstance(x,list): l.inl_body(x)

    def unlet(l,ss):         # the variables set inside expressions, set before the statement instead
        out=[]
        def pull(x,pre):
            if not isinstance(x,X): return x
            x=X(x.op,x.ty,*[pull(y,pre) if isinstance(y,X) else [pull(z,pre) for z in y] if isinstance(y,list) else y for y in x.a])
            if x.op=='let': pre.append(S('decl',0,v=x.a[0],init=x.a[1],n=None)); return X('var',x.ty,x.a[0])
            return x
        for s in ss:
            pre=[]
            for k in('c','l','r','e','init','a','b'):
                x=getattr(s,k,None)
                if isinstance(x,X): setattr(s,k,pull(x,pre))
            for k in('a','b','body'):
                x=getattr(s,k,None)
                if isinstance(x,list): setattr(s,k,l.unlet(x))
            if s.k=='if' and s.b is not None: s.elseif=s.elseif and len(s.b)==1
            if pre: pre[0].line=s.line
            out+=pre+[s]
        return out
