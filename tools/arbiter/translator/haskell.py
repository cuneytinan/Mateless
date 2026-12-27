from functional import *
from cpp_go import items
from files import *
import re
class Haskell(Fun):
    base=0; IND='  '; WIDTH=120
    reserved={'case','class','data','default','deriving','do','else','foreign','if','import','in','infix','infixl','infixr','instance','let','module','newtype','of','then','type','where','forall','family','not','pure','return','max','min','fst','snd','last','lines','words','at','rec','proc','head','tail','span','pattern','until','open','map','filter','sum','print','read','show','error','either','maybe','even','odd','id','const','seq','div','mod','quot','rem','xor','when','free','index','or','and','any','all','repeat','replicate','take','drop','lookup','length','null','zip','elem','init','reverse','concat','cycle','lex','round','signum','abs','negate','min','subtract','gcd','lcm','floor','truncate','asTypeOf','flip','curry','fail','sequence','break','loop'}
    T={INT:'Int',U64:'Word64',BOOL:'Bool',U8:'Int',VOID:'()',TEXT:'String'}
    OWN={'fill_magic','rook_from','bishop_from','build_tables','ray','rook_rays','bishop_rays'}
    TABLES={'knight_from','king_from','white_pawn_from','black_pawn_from','between','line_of','rook_open','bishop_open','bits_in','rook_mask','bishop_mask','rook_shift','bishop_shift','rook_at','bishop_at','slider_from','tables_built','ROOK_MAGIC','BISHOP_MAGIC'}
    def tname(l,t):
        if isinstance(t,str): return l.T[t]
        if is_arr(t): return 'Ptr '+{U64:'Word64',U8:'Word8',INT:'Int',BOOL:'Int'}[t[1]]
        return t[1] if l.isvalue(t) else 'Ptr '+t[1]+'Memory'
    def ename(l,n): return n
    def gname(l,n): return 'everySquare' if n=='ALL' else camel(n.lower()) if n.isupper() and len(n)>1 else camel(n)
    def prepare(l):
        super().prepare()
        if l.u.lock: l.TABLES=l.OWN=()
        else: l.fnames.update({'perft':'linesFrom','legal_moves':'movesInto','cannot_be_mated':'prove','game_play':'playMove','game_can_claim':'mayClaim','game_verdict':'verdictOf'})
        # which functions touch no memory: those are functions in Haskell's sense
        mem=lambda f: any(not l.isvalue(p.ty) for p in f.params) or any(is_arr(v.ty) for v in f.locals)
        l.pures={f.name for f in l.u.funcs if not mem(f)}|{'rook_from','bishop_from','lsb','count','multiply'}
        change=True
        while change:
            change=False
            for f in l.u.funcs:
                if f.name in l.pures and f.name not in l.OWN:
                    bad=[]
                    def go(x):
                        if isinstance(x,(list,tuple)): [go(y) for y in x]
                        elif isinstance(x,X):
                            if x.op=='call' and x.a[0] not in l.pures: bad.append(x)
                            go(x.a)
                        elif isinstance(x,S): go(list(x.__dict__.values()))
                    go(f.body)
                    if bad: l.pures.discard(f.name); change=True
        # names of what reads and writes the records in memory
        seen={}
        for k,s in l.u.order:
            if k=='struct' and s['name'] not in VALUES:
                for f in s['fields']: seen.setdefault(f['name'],[]).append(s['name'])
        l.clash={n for n,q in seen.items() if len(q)>1}
        l.tops=set(l.fnames.values())|{g.out for g in l.u.globals}
        for k,s in l.u.order:
            if k=='struct':
                for f in s['fields']:
                    if s['name'] in VALUES: l.tops.add(l.sel(s['name'],f['name']))
                    else: l.tops|={l.acc(s['name'],f['name'],w) for w in('get','set','of')}
    def sel(l,s,f): return camel(f if s=='Pieces' else s.lower()+'_'+f)
    def acc(l,s,f,w):
        n=(camel(re.sub(r'(?<!^)([A-Z])',r'_\1',s).lower())+'_'+f) if f in l.clash else f
        return camel(n)+'Of' if w=='of' else w+pascal(n)
    # ---- names within a function
    def newname(l,v):
        b=l.vname(v.name); b=v.name if False else b; n=b; k=1
        while n in l.used or n in l.tops: n=b.rstrip('_')+str(k); k+=1
        l.used.add(n); l.env[v]=n; return n
    def temp(l,h='t'):
        k=1
        while h+str(k) in l.used: k+=1
        l.used.add(h+str(k)); return h+str(k)
    # ---- expressions; what must be read first goes to l.pre
    NOT='not '; AND='&&'; OR='||'
    def lit(l,v,ty):
        if ty==BOOL: return 'True' if v else 'False'
        if ty==U64: return l.hexa(v) if v>9 else str(v)
        return str(v) if v>=0 else f'({v})'
    def char(l,c): return str(c)
    def side(l,x,parent,right=False):
        tk=l.ex(x); return tk[0] if tk[1]=='app' else l.sided(tk,parent,right)
    OPS={'&':'.&.','|':'.|.','^':'`xor`','<<':'`unsafeShiftL`','>>':'`unsafeShiftR`','/':'`quot`','%':'`rem`'}
    def binint(l,op,p,q): return l.plain(op,p,q,l.OPS.get(op,op))
    def bin64(l,op,p,q): return l.plain(op,p,q,l.OPS.get(op,op))
    def compare(l,op,p,q): return l.side(p,'cmp')+' '+{'!=':'/='}.get(op,op)+' '+l.side(q,'cmp')
    def read(l,text):
        t=l.temp(); l.pre.append(f'{t} <- {text}'); return t,'atom'
    GET={U64:'get64',U8:'getByte',INT:'getInt',BOOL:'getFlag'}
    PUT={U64:'put64',U8:'putByte',INT:'putInt',BOOL:'putFlag'}
    def static(l,x): return x.op=='var' and x.a[0].kind=='global'
    def later(l,x):      # x in a place that may not be reached: (lines, text)
        old=l.pre; l.pre=[]; env=dict(l.env); t=l.ex(x); p=l.pre; l.pre=old; l.env=env; return p,t
    def ex(l,x):
        o=x.op; a=x.a
        if o=='var':
            v=a[0]
            if v.kind=='global': return v.out,'atom'
            return l.env[v],'atom'
        if o=='byte': return l.ex(a[0])
        if o=='index':
            arr=a[0]
            if l.static(arr):
                if x.ty==TEXT: return f'{l.atom(arr)} !! {l.atom(a[1])}','app'
                return f'at {l.atom(arr)} {l.atom(a[1])}','app'
            b=l.atom(arr); i=l.atom(a[1])
            if is_struct(x.ty): return f'{l.acc(arr.a[0].ty[1],arr.a[1],"of")} {l.atom(arr.a[0])} {i}','app'
            return l.read(f'{l.GET[x.ty]} {b} {i}')
        if o=='field':
            s=a[0].ty[1]; f=a[2]
            if s in VALUES: return f'{l.sel(s,a[1])} {l.atom(a[0])}','app'
            b=l.atom(a[0])
            if f['n'] or (is_struct(f['ty']) and not f['ptr']): return f'{l.acc(s,a[1],"of")} {b}','app'
            return l.read(f'{l.acc(s,a[1],"get")} {b}')
        if o=='call':
            f=a[0]
            if f not in l.fnames: return l.platform_(f,a[1])
            g=l.fs[f]; args=[l.atom(y) for p,y in zip(g.params,a[1]) if p not in g.outonly]
            t=' '.join([l.fnames[f]]+args); k='app' if args else 'atom'
            if not g.outs:
                return (t,k) if f in l.pures else l.read(t)
            vs=[l.root(y) for p,y in zip(g.params,a[1]) if p in g.outs]
            r=None if g.ret==VOID else l.temp(); names=([r] if r else [])+[l.newname(v) for v in vs]
            n=names[0] if len(names)==1 else '('+', '.join(names)+')'
            l.pre.append(f'{n} <- {t}' if f not in l.pures else f'let {n} = {t}')
            return r or '()','atom'
        if o=='bin' and a[0] in('&&','||'):
            p=l.side(a[1],a[0]); pre,(t,k)=l.later(a[2])
            if not pre:
                q=t if k in('atom','app','cmp',a[0]) else '('+t+')'
                return f'{p} {a[0]} {q}',a[0]
            body='; '.join(pre+['pure '+(t if k=='atom' else '('+t+')')])
            return l.read(f'if {l.strip(p)} then do {{ {body} }} else pure False' if a[0]=='&&' else f'if {l.strip(p)} then pure True else do {{ {body} }}')
        if o=='tern':
            c=l.e(a[0]); p,(t,k)=l.later(a[1]); q,(u,m)=l.later(a[2])
            if not p and not q: return f'if {c} then {t} else {u}','tern'
            f=lambda pre,t,k:(f'do {{ {"; ".join(pre+["pure "+(t if k=="atom" else "("+t+")")])} }}' if pre else 'pure '+(t if k=='atom' else '('+t+')'))
            return l.read(f'if {c} then {f(p,t,k)} else {f(q,u,m)}')
        if o=='un' and a[0]=='!': return 'not '+l.atom(a[1]),'app'
        if o=='un' and a[0]=='~': return 'complement '+l.atom(a[1]),'app'
        if o=='un': return '-'+l.atom(a[1]),'un'
        return super().ex(x)
    def strip(l,t): return t[1:-1] if t.startswith('(') and t.endswith(')') and t.count('(')==1 else t
    def cast(l,ty,x): return l.ex(x) if x.op=='const' or ty==U8 or (x.ty==U8 and ty==INT) else ('fromIntegral '+l.atom(x),'app')
    def platform_(l,f,args):
        a=[l.atom(x) for x in args]
        if f in('lsb','count'): return f'{f} {a[0]}','app'
        if f=='multiply': return f'{l.atom(args[0])} * {l.atom(args[1])}','*'
        if f=='stop': return l.read(f'error {a[0]}')
        if f.startswith('new_'): return l.read(f'{ {"new_u64":"new64","new_int":"newInt","new_u8":"newByte"}[f]} {a[0]}')
        if f.startswith('grow_'): return l.read(f'grown {a[0]} {a[1]} {a[2]}')
        if f.startswith('drop_'): l.pre.append(f'free {a[0]}'); return '()','atom'
        raise Exception(f)
    # ---- statements
    def flush(l):
        for t in l.pre: l.line(t)
        l.pre=[]
    def line(l,t):       # one step: in a function without memory every `let` has its `in`
        if l.pure: assert ' <- ' not in t.split('=')[0],(l.f.name,t); l.w(t+' in' if t.startswith('let ') else t)
        else: l.w(t)
    def value(l,x):      # the text of x, with what it needs before it written
        t=l.ex(x); l.flush(); return t
    def wrapk(l,tk): return tk[0] if tk[1]=='atom' else '('+tk[0]+')'
    def give(l,texts):   # the end of a function: its value
        t=texts[0] if len(texts)==1 else '('+', '.join(texts)+')'
        return t if l.pure else 'pure '+t
    def tup(l,names): return names[0] if len(names)==1 else '('+', '.join(names)+')'
    def let(l,n,t): l.line(f'let {n} = {t}')
    def gen(l,ss,k,live,brk=None,cont=None):
        """Writes the list and then k(). live: what k needs. brk, cont: (the end to write, what it needs)."""
        B=brk[1] if brk else set(); C=cont[1] if cont else set()
        for i,s in enumerate(ss):
            rest=ss[i+1:]; l.comments_before(s.line); at=len(l.out); kd=s.k
            if kd=='block': l.gen(s.body+rest,k,live,brk,cont); return
            if kd=='decl':
                v=s.v
                if s.n: n=l.newname(v); l.w(f'allocaBytes {s.n*8} $ \\{n} -> do'); continue
                if s.init is None:
                    if v.ty[1] in VALUES and s.v in l.livein(rest,live,B,C): l.let(l.newname(v),'no'+v.ty[1])
                    continue
                if l.alias(v,s.init): l.tail(s.line,at); continue
                t,_=l.ex(s.init)
                if l.pre and l.pre[-1].startswith(t+' <- '):
                    q=l.pre.pop(); l.flush(); l.line(l.newname(v)+q[len(t):])
                else: l.flush(); l.let(l.newname(v),t)
                l.tail(s.line,at); continue
            if kd=='assign':
                if s.l.op=='field' and l.isvalue(s.l.a[0].ty):   # a run of them at once
                    q=l.merged
                    if q is None or q[0] is not s.l.a[0].a[0]: l.merged=q=(s.l.a[0].a[0],[])
                    n=ss[i+1] if i+1<len(ss) else None
                    r=s.r if s.op=='=' else X('bin',s.l.ty,s.op[:-1],s.l,s.r)
                    q[1].append(f'{l.sel(s.l.a[0].ty[1],s.l.a[1])} = {l.ex(r)[0]}'); l.flush()
                    if n is not None and n.k=='assign' and n.l.op=='field' and l.isvalue(n.l.a[0].ty) and n.l.a[0].a[0] is q[0] and q[0] not in l.rd(n.r) and n.op=='=': continue
                    l.merged=None; old=l.env.get(q[0]) or l.missing(q[0]); l.let(l.newname(q[0]),old+' { '+', '.join(q[1])+' }'); l.tail(s.line,at); continue
                live2=l.livein(rest,live,B,C); l.assign_(s,live2); l.tail(s.line,at); continue
            if kd=='call':
                t,_=l.ex(s.e)
                if l.pre and re.match(re.escape(t)+r' <- ',l.pre[-1]): l.pre[-1]=l.pre[-1][len(t)+4:]; g=l.fs.get(s.e.a[0]); l.pre[-1]=('_ <- ' if g and g.ret!=VOID else '')+l.pre[-1]
                l.flush(); l.tail(s.line,at); continue
            if kd=='return':
                if s.e is None: l.w(l.give([l.env[p] for p in l.f.outs] or ['()'])); return
                tk=l.ex(s.e)
                if l.pre and not l.f.outs and l.pre[-1].startswith(tk[0]+' <- '):
                    q=l.pre.pop(); l.flush(); l.w(q[len(tk[0])+4:])
                else:
                    l.flush()
                    l.w(l.give([tk[0]]+[l.env[p] for p in l.f.outs]) if l.f.outs else tk[0] if l.pure else 'pure '+l.wrapk(tk))
                l.tail(s.line,at); return
            if kd=='break': l.w(brk[0]()); return
            if kd=='continue': l.w(cont[0]()); return
            if kd=='if':
                if s.b is None and s.c.op=='bin' and s.c.a[0]=='&&':
                    got=[]; l.outcalls(s.c.a[2],lambda v,_:got.append(v))
                    if got: s=S('if',s.line,c=s.c.a[1],a=[S('if',0,c=s.c.a[2],a=s.a,b=None,elseif=False)],b=None,elseif=False)
                if l.if_(s,rest,k,live,brk,cont,B,C): return
                continue
            if kd in('while','for'):
                if l.loop_(s,rest,k,live,brk,cont,B,C): return
                continue
            raise Exception(kd)
        l.w(k())
    def inside(l,ss,k,live,brk,cont):
        env=dict(l.env); l.level+=1; l.gen(ss,k,live,brk,cont); l.level-=1; l.env=env
    DO=property(lambda l:'' if l.pure else ' do')
    def branch(l,c,a,ka,la,b,kb,lb,brk,cont,flat=False):
        at=len(l.out); l.w(f'if {c} then{l.DO}'); l.inside(a,ka,la,brk,cont)
        if len(l.out)==at+2 and '--' not in l.out[at+1]:     # a short one stands on the line
            t=l.out.pop().strip(); l.out[-1]=l.out[-1][:-len(l.DO)] if l.DO else l.out[-1]; l.out[-1]+=' '+t+(' else'+l.DO)
        else: l.w('else'+l.DO)
        if flat: l.gen(b,kb,lb,brk,cont); return
        env=dict(l.env); l.level+=1; a2=len(l.out); l.gen(b,kb,lb,brk,cont); l.level-=1; l.env=env
        if len(l.out)==a2+1 and '--' not in l.out[a2]:
            t=l.out.pop().strip(); l.out[-1]=(l.out[-1][:-len(l.DO)] if l.DO else l.out[-1])+' '+t
    def if_(l,s,rest,k,live,brk,cont,B,C):
        a=s.a; b=s.b or []; both=a+b
        if not rest and True:
            c=l.value(s.c)[0]; l.branch(c,a,k,live,b,k,live,brk,cont,flat=l.ends(a) or not a); return True
        c=l.value(s.c)[0]
        if l.jumps(both) or l.loops(both):
            if l.ends(a): l.branch(c,a,k,live,b+rest,k,live,brk,cont,flat=True); return True
            if l.ends(b):
                c='not ('+c+')'; l.branch(c,b,k,live,a+rest,k,live,brk,cont,flat=True); return True
            if l.jumps(both):
                need=l.livein(rest,live,B,C); k2,l2=l.next_(rest,need,l.order(l.wr(both)&need),k,live,brk,cont)
                l.branch(c,a,k2,l2,b,k2,l2,brk,cont); return True
        need=l.livein(rest,live,B,C); M=l.order(l.wr(both)&need)
        one=lambda q:len(q)==1 and q[0].k=='assign' and q[0].l.op=='var'
        if len(M)==1 and all(not q or one(q) and q[0].l.a[0] is M[0] for q in(a,b)):
            r=[]
            for q in(a,b):
                if not q: r.append(([],(l.env[M[0]],'atom'))); continue
                x=q[0]; r.append(l.later(x.r if x.op=='=' else X('bin',x.l.ty if x.l.ty!=U8 else INT,x.op[:-1],x.l,x.r)))
            if not r[0][0] and not r[1][0]:
                l.let(l.newname(M[0]),f'if {c} then {r[0][1][0]} else {r[1][1][0]}'); return False
        if not M:
            if b: l.w(f'if {c} then do'); l.inside(a,lambda:'pure ()',set(),None,None); l.w('else do'); l.inside(b,lambda:'pure ()',set(),None,None)
            else:
                l.w(f'when {l.par(c)} $ do'); l.inside(a,lambda:'pure ()',set(),None,None)
                if l.out[-1].strip()=='pure ()' and '<-' not in l.out[-2]: l.out.pop()
            return False
        env=dict(l.env); k2=lambda:l.give([l.env[v] for v in M])
        at=len(l.out); l.branch(c,a,k2,set(M),b,k2,set(M),None,None); body=l.out[at:]; del l.out[at:]; l.env=env
        n=l.tup([l.newname(v) for v in M])
        pad='    ' if l.pure else '  '
        body[0]=l.IND*l.level+(f'let {n} = ' if l.pure else f'{n} <- ')+body[0].strip()
        l.out+=[body[0]]+[(pad if x else '')+x for x in body[1:]]
        if l.pure: l.out[-1]+=' in'
        return False
    def par(l,t): return t if re.fullmatch(r"[\w']+",t) else '('+t+')'
    def next_(l,rest,need,M,k,live,brk,cont,group=False):
        """The rest as a function of the variables M that differ by the way to it."""
        n=l.temp('next'); env=dict(l.env)
        if not group: l.w('let')
        l.level+=1; ps=[l.newname(v) for v in M]; l.w(f'{" ".join([n]+ps)} ={l.DO}'); l.level+=1; l.gen(rest,k,live,brk,cont); l.level-=1; l.level-=1; l.env=env
        if l.pure and not group: l.w(' in')
        return (lambda:' '.join([n]+[l.env[v] for v in M])),set(M)
    def loop_(l,s,rest,k,live,brk,cont,B,C):
        need=l.livein(rest,live,B,C); f=s.k=='for'; body=s.body
        if f:
            a=l.wrapk(l.value(s.a)); bx=s.b
            fixed=bx.op in('const','enum') or (bx.op=='var' and bx.a[0] not in l.wr(body)) or (bx.op=='bin' and all(y.op in('const','enum') or y.op=='var' and y.a[0] not in l.wr(body) for y in bx.a[1:]))
            end=None
            if not fixed: end=l.temp('end'); t=l.value(bx)[0]; l.let(end,t)
        head=need|(l.rd(s.c) if not f else l.rd(s.b))
        while True:
            n=head|(l.livein(body,head,need,head)-({s.v} if f else set()))
            if n==head: break
            head=n
        carried=l.order(l.wr(body)&head|({v for v in l.wr([S('if',0,c=s.c,a=[],b=None)])} if not f else set()))
        R=l.order(set(carried)&need); ret=l.jumps(body,('return',))
        name=l.temp('loop'); env0=dict(l.env)
        l.w('let')
        if ret:
            if rest: ke,le=l.next_(rest,need,R,k,live,brk,cont,group=True)
            else: ke,le=k,live
        else: ke=lambda:l.give([l.env[v] for v in R] or ['()']); le=set(R)
        l.level+=1; env=dict(l.env)
        ps=([l.newname(s.v)] if f else [])+[l.newname(v) for v in carried]
        l.w(f'{" ".join([name]+ps)} ={l.DO}'); l.level+=1
        i=l.env[s.v] if f else None
        def again(): return ' '.join([name]+([f'({i} {"+" if s.step>0 else "-"} {abs(s.step)})'] if f else [])+[l.env[v] for v in carried])
        if f: c=f'{i} {s.rel} {end or l.side(s.b,"cmp")}'; c=re.sub(r' (\d+)$',r' (\1 :: Int)',c)
        else: c=l.value(s.c)[0]
        if c=='True': l.gen(body,again,head,(ke,le),(again,head))
        else: l.branch(c,body,again,head,[],ke,le,(ke,le),(again,head))
        l.level-=2; l.env=env
        if l.pure: l.w(' in')
        start=' '.join([name]+([a] if f else [])+[env0[v] if v in env0 else l.missing(v) for v in carried])
        l.env=env0
        if ret: l.w(start); return True
        if not R: l.w(start if not l.pure else '()'); return False
        n=l.tup([l.newname(v) for v in R]); l.line(f'let {n} = {start}' if l.pure else f'{n} <- {start}'); return False
    def missing(l,v): return {BOOL:'False'}.get(v.ty,'0') if isinstance(v.ty,str) else 'no'+v.ty[1]
    merged=None
    def alias(l,v,x):    # a variable that starts as another one, or as a number, needs no name of its own
        if isinstance(v.ty,str) and (x.op=='const' or x.op=='enum' or (x.op=='var' and x.a[0].kind!='global')): l.env[v]=l.wrapk(l.ex(x)); return True
        return False
    def assign_(l,s,live):
        x=s.l; op=s.op
        r=s.r if op=='=' else X('bin',x.ty if x.ty!=U8 else INT,op[:-1],x if x.ty!=U8 else X('byte',INT,x),s.r)
        if x.op=='var':
            if l.alias(x.a[0],r): return
            t,_=l.ex(r); v=x.a[0]
            if l.pre and l.pre[-1].startswith(t+' <- '): q=l.pre.pop(); l.flush(); l.line(l.newname(v)+q[len(t):])
            else: l.flush(); l.let(l.newname(v),t)
            return
        t=l.wrapk(l.ex(r))
        if x.op=='field':
            b=l.atom(x.a[0]); l.flush(); l.w(f'{l.acc(x.a[0].ty[1],x.a[1],"set")} {b} {t}'); return
        b=l.atom(x.a[0]); i=l.atom(x.a[1]); l.flush(); l.w(f'{l.PUT[x.ty]} {b} {i} {t}')
    # ---- declarations
    def d_enum(l,d):
        l.w('pattern '+', '.join(n for n,_,_ in d['items'])+' :: Int')
        for n,v,_ in d['items']: l.w(f'pattern {n} = {l.lit(v,INT)[1:-1] if v<0 else v}')
    def d_global(l,g):
        if g.name in l.TABLES: return
        if isinstance(g.init,list):
            if g.ty[1]==TEXT: l.w(f'{g.out} :: [String]'); l.w(f'{g.out} = ['+', '.join('"'+x+'"' for x in g.init)+']'); return
            if g.ty[1]==U64: q=[l.hexa(x) for x in g.init]; l.w(f'{g.out} :: UArray Int Word64'); l.w(f'{g.out} = listArray (0, {len(q)-1}) ['); [l.w('  '+', '.join(q[i:i+5])+(',' if i+5<len(q) else ']')) for i in range(0,len(q),5)]; return
            l.w(f'{g.out} :: UArray Int Int'); l.w(f'{g.out} = table ['+', '.join(str(x) for x in g.init)+']'); return
        l.w(f'{g.out} :: {l.T[g.ty]}'); l.w(f'{g.out} = {l.lit(g.init,g.ty)}')
    size=property(lambda l:l.__dict__.setdefault('_size',{}))
    def d_struct(l,s):
        n=s['name']
        if n in VALUES:
            l.w(f'data {n} = {n} {{'); q=s['fields']
            for i,f in enumerate(q): at=len(l.out); l.w('  '+l.sel(n,f['name'])+' :: !'+l.T[f['ty']]+(',' if i<len(q)-1 else '')); l.tail(f['line'],at)
            l.w('  }'); l.w(f'no{n} :: {n}'); l.w(f'no{n} = {n} '+' '.join(l.lit(0,f['ty']) for f in q)); l.w(); return
        l.w(f'data {n}Memory'); o=0
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); t=f['ty']; P=f'Ptr {n}Memory'; nm=f['name']
            if f['n'] or (is_struct(t) and not f['ptr']):
                q=l.acc(n,nm,'of')
                if f['n'] and is_struct(t[1]):
                    l.w(f'{q} :: {P} -> Int -> {l.tname(t[1])}'); l.w(f'{q} p i = plusPtr p ({o} + {l.size[t[1][1]]} * i)'); o+=l.size[t[1][1]]*f['n']
                else:
                    l.w(f'{q} :: {P} -> {l.tname(t)}'); l.w(f'{q} p = plusPtr p {o}'); o+=l.size[t[1]] if is_struct(t) else (f['n']+7)//8*8 if t[1]==U8 else 8*f['n']
            else:
                g,w=l.acc(n,nm,'get'),l.acc(n,nm,'set')
                if t==BOOL: l.w(f'{g} :: {P} -> IO Bool'); l.w(f'{g} p = getFlag (plusPtr p {o}) 0'); l.w(f'{w} :: {P} -> Bool -> IO ()'); l.w(f'{w} p = putFlag (plusPtr p {o}) 0')
                else:
                    T=l.tname(t); T2='('+T+')' if ' ' in T else T
                    l.w(f'{g} :: {P} -> IO {T2}'); l.w(f'{g} p = peekByteOff p {o}'); l.w(f'{w} :: {P} -> {T} -> IO ()'); l.w(f'{w} p = pokeByteOff p {o}')
                o+=8
            l.tail(f['line'],at)
        l.size[n]=o; l.w(f'size{n} :: Int'); l.w(f'size{n} = {o}'); l.w()
    def comment(l,lines):
        for i,t in enumerate(lines): l.w('-- '+l.rename_comment(t))
    def d_func(l,f):
        if f.name in l.OWN:
            if f.name=='rook_from': l.w('@TABLES@')
            return
        l.f=f; l.number(f); l.env={}; l.used=set(); l.pre=[]; l.pure=f.name in l.pures
        ps=[p for p in f.params if p not in f.outonly]; names=[l.newname(p) for p in ps]
        r=[l.tname(f.ret)] if f.ret!=VOID or not f.outs else []; r+=[l.tname(p.ty) for p in f.outs]
        t=r[0] if len(r)==1 else '('+', '.join(r)+')'
        t=t if l.pure else 'IO '+(t if ' ' not in t or t[0]=='(' else '('+t+')')
        l.w(f'{l.fnames[f.name]} :: '+' -> '.join([l.tname(p.ty) for p in ps]+[t]))
        l.w(f'{" ".join([l.fnames[f.name]]+names)} ={l.DO}'); l.level+=1
        for p in f.outonly: l.let(l.newname(p),'no'+p.ty[1])
        l.gen(f.body,lambda:l.give([l.env[p] for p in l.f.outs] or ['()']),set(f.outs)); l.level-=1
        if f.inline: l.w(f'{{-# INLINE {l.fnames[f.name]} #-}}')
        l.w()
HS_HEAD='''{-# LANGUAGE NondecreasingIndentation, PatternSynonyms, Strict #-}
{-# OPTIONS_GHC -O2 -msse4.2 #-}
-- | Mateless's arbiter%s: can this side still be mated? On GHC's own libraries only (base and array); see ../README.md.
-- Bitboards, magic bitboards, moves made and taken back in place. A Word64 is a set of squares, bit 0 = a1. A record that
-- changes lives in memory of its own: getSide reads its field `side`, setSide writes it, bbOf is where its row `bb` begins.
module Mateless
  ( @EXPORTS@
  ) where

import Control.Monad (when)
import Data.Array.Base (unsafeAt)
import Data.Array.ST (newArray, readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits
import Foreign

lsb, count :: Word64 -> Int
lsb = countTrailingZeros
count = popCount

-- The numbers in memory.
get64 :: Ptr Word64 -> Int -> IO Word64
get64 = peekElemOff
put64 :: Ptr Word64 -> Int -> Word64 -> IO ()
put64 = pokeElemOff
getInt :: Ptr Int -> Int -> IO Int
getInt = peekElemOff
putInt :: Ptr Int -> Int -> Int -> IO ()
putInt = pokeElemOff
getByte :: Ptr Word8 -> Int -> IO Int
getByte p i = do { b <- peekElemOff p i; pure (fromIntegral b) }
putByte :: Ptr Word8 -> Int -> Int -> IO ()
putByte p i n = pokeElemOff p i (fromIntegral n)
getFlag :: Ptr Int -> Int -> IO Bool
getFlag p i = do { n <- peekElemOff p i; pure (n /= 0) }
putFlag :: Ptr Int -> Int -> Bool -> IO ()
putFlag p i b = pokeElemOff p i (if b then 1 else 0)
new64 :: Int -> IO (Ptr Word64)
new64 = callocArray
@NEWS@
-- A row of numbers that never changes.
table :: [Int] -> UArray Int Int
table a = listArray (0, length a - 1) a
at :: UArray Int Int -> Int -> Int
at = unsafeAt

'''

HS_TABLES='''magicOf :: [Word64] -> UArray Int Word64
magicOf = listArray (0, 63)
rookMagic, bishopMagic :: UArray Int Word64
@MAGICS@

-- The squares a man on sq hops to by these steps.
hops :: [(Int, Int)] -> Int -> Word64
hops steps sq = foldl (.|.) 0 [bit (8 * r + f) | (df, dr) <- steps, let { f = sq .&. 7 + df }, let { r = sq `quot` 8 + dr }, onBoard f r]

-- The squares from sq on in these directions, each up to and with the first one of occ.
rays :: [(Int, Int)] -> Int -> Word64 -> Word64
rays steps sq occ = foldl (.|.) 0 [go (sq .&. 7 + df) (sq `quot` 8 + dr) df dr | (df, dr) <- steps]
  where
    go f r df dr
      | not (onBoard f r) = 0
      | occ .&. b /= 0 = b
      | otherwise = b .|. go (f + df) (r + dr) df dr
      where b = bit (8 * r + f)

rookSteps, bishopSteps :: [(Int, Int)]
rookSteps = [(1, 0), (-1, 0), (0, 1), (0, -1)]
bishopSteps = [(1, 1), (-1, -1), (1, -1), (-1, 1)]

bySquare :: (Int -> Word64) -> UArray Int Word64
bySquare f = listArray (0, 63) (map f [0 .. 63])
knightFrom, kingFrom, whitePawnFrom, blackPawnFrom, rookOpen, bishopOpen, rookMask, bishopMask :: UArray Int Word64
knightFrom = bySquare (hops [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)])
kingFrom = bySquare (hops (rookSteps ++ bishopSteps))
whitePawnFrom = bySquare (hops [(1, 1), (-1, 1)])
blackPawnFrom = bySquare (hops [(1, -1), (-1, -1)])
rookOpen = bySquare (\\sq -> rays rookSteps sq 0)
bishopOpen = bySquare (\\sq -> rays bishopSteps sq 0)
rookMask = bySquare (\\sq -> at rookOpen sq .&. inner sq)
bishopMask = bySquare (\\sq -> at bishopOpen sq .&. inner sq)

-- The squares whose men can stop a slider on sq: not the last ones of its lines.
inner :: Int -> Word64
inner sq = complement (((rank1 .|. rank8) .&. complement (rank1 `unsafeShiftL` (sq .&. 56))) .|. ((fileA .|. fileH) .&. complement (fileA `unsafeShiftL` (sq .&. 7))))

-- [a << 6 | b]: the squares strictly between a and b on one line; the whole line through them.
between, lineOf :: UArray Int Word64
between = byTwo (\\steps a b -> rays steps a (bit b) .&. rays steps b (bit a))
lineOf = byTwo (\\steps a b -> (rays steps a 0 .&. rays steps b 0) .|. bit a .|. bit b)
byTwo :: ([(Int, Int)] -> Int -> Int -> Word64) -> UArray Int Word64
byTwo f = listArray (0, 4095) [g a b | a <- [0 .. 63], b <- [0 .. 63]]
  where
    g a b
      | at rookOpen a .&. bit b /= 0 = f rookSteps a b
      | at bishopOpen a .&. bit b /= 0 = f bishopSteps a b
      | otherwise = 0

-- How many bits a table has, and where each square's sets begin, rooks first.
rookBits, bishopBits, rookAt, bishopAt :: UArray Int Int
rookBits = table [count (at rookMask sq) | sq <- [0 .. 63]]
bishopBits = table [count (at bishopMask sq) | sq <- [0 .. 63]]
rookAt = table (scanl (+) 0 [1 `unsafeShiftL` at rookBits sq | sq <- [0 .. 62]])
bishopAt = table (scanl (+) 102400 [1 `unsafeShiftL` at bishopBits sq | sq <- [0 .. 62]])

-- The attack sets of the magic bitboards, each magic number checked.
sliderFrom :: UArray Int Word64
sliderFrom = runSTUArray (do
  sets <- newArray (0, 107647) 0
  let
    fill steps masks magics firsts bits sq occ = do
      let mask = at masks sq
      let slot = at firsts sq + fromIntegral ((occ * at magics sq) `unsafeShiftR` (64 - at bits sq))
      let set = rays steps sq occ
      before <- readArray sets slot
      if before /= 0 && before /= set then error "a magic number is wrong" else writeArray sets slot set
      let next = (occ - mask) .&. mask
      when (next /= 0) (fill steps masks magics firsts bits sq next)
  mapM_ (\\sq -> fill rookSteps rookMask rookMagic rookAt rookBits sq 0) [0 .. 63]
  mapM_ (\\sq -> fill bishopSteps bishopMask bishopMagic bishopAt bishopBits sq 0) [0 .. 63]
  pure sets)

rookFrom, bishopFrom :: Int -> Word64 -> Word64
rookFrom sq occ =
  at sliderFrom (at rookAt sq + fromIntegral (((occ .&. at rookMask sq) * at rookMagic sq) `unsafeShiftR` (64 - at rookBits sq)))
bishopFrom sq occ =
  at sliderFrom (at bishopAt sq + fromIntegral (((occ .&. at bishopMask sq) * at bishopMagic sq) `unsafeShiftR` (64 - at bishopBits sq)))
{-# INLINE rookFrom #-}
{-# INLINE bishopFrom #-}
@BITS@
'''
HS_TAIL='''
-- ==== 15. The interface ====

-- | A position. Reading a FEN makes one; it does not change after that.
newtype Position = Position (ForeignPtr PositionMemory)

-- | Reads a FEN, or says why not: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or
-- "checks" (the last five only when strict).
readFen :: Bool -> String -> IO (Either String Position)
readFen strict fen = do
  memory <- mallocForeignPtrBytes sizePosition
  let size = length fen
  why <- withForeignPtr memory (\\p -> allocaBytes (size + 1) (\\text -> do
    fillBytes p 0 sizePosition
    pokeArray text (map (\\c -> if c < '\\128' then fromIntegral (fromEnum c) else 1) fen)
    readFenBytes p text size strict))
  pure (if why == READ then Right (Position memory) else Left (fenErrors !! why))

-- | The squares (a1 = 0) of the rooks that may still castle: White's on the king's side, on the queen's side, Black's the same.
castlingRooks :: Position -> IO [Maybe Int]
castlingRooks (Position memory) = withForeignPtr memory (\\p -> do
  castling <- getCastling p
  mapM (\\i -> do { sq <- getByte (castlingRookOf p) i; pure (if testBit castling i then Just sq else Nothing) }) [0 .. 3])

-- | The en passant square, while a legal capture onto it exists.
enPassantSquare :: Position -> IO (Maybe Int)
enPassantSquare (Position memory) = withForeignPtr memory (\\p -> do { sq <- getEnPassant p; pure (if sq == NO_SQUARE then Nothing else Just sq) })

-- | Plies since the last capture or pawn move.
halfmoveClock :: Position -> IO Int
halfmoveClock (Position memory) = withForeignPtr memory getHalfmove

-- | The legal moves: from .|. to << 6 .|. flags << 12.
legalMoves :: Position -> IO [Int]
legalMoves (Position memory) = withForeignPtr memory (\\p -> allocaArray MAX_MOVES (\\out -> do { n <- movesInto p out; peekArray n out }))

-- | The number of lines of this many legal moves.
perft :: Position -> Int -> IO Word64
perft (Position memory) depth = withForeignPtr memory (`linesFrom` depth)

-- | The memory of the searches: one for each thread, for any number of questions.
newtype Search = Search (ForeignPtr SearchMemory)
newSearch :: IO Search
newSearch = do
  s <- callocBytes sizeSearch
@STARTS@  memory <- FC.newForeignPtr s (do
@FREES@    free s)
  pure (Search memory)

-- | Can White (True) or Black never be mated from here, whatever legal moves are played?@RULEDOC@
cannotBeMated :: Search -> Position -> Bool@RT@ -> IO Proof
cannotBeMated (Search memory) (Position from) white@RP@ =
  withForeignPtr memory (\\s -> withForeignPtr from (\\p -> prove s p white@RP@))

-- | A game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule and at threefold
-- repetition when asked to; and at a dead position.
data Game = Game (ForeignPtr GameMemory) Search
newGame :: Position -> Bool -> Bool -> IO Game
newGame (Position from) fiftyMoves threefold = do
  memory <- mallocForeignPtrBytes sizeGame
  search <- newSearch
  let g = Game memory search
  inGame g (\\p -> withForeignPtr from (\\start -> gameOpen p start fiftyMoves threefold))
  pure g

-- With the game's memory, which knows where the search's is.
inGame :: Game -> (Ptr GameMemory -> IO a) -> IO a
inGame (Game memory (Search search)) f = withForeignPtr memory (\\g -> withForeignPtr search (\\s -> do { setSearch g s; f g }))

-- | Plays a move: from, to, and the kind promoted to or 0. False when it is not legal or the game is over.
play :: Game -> Int -> Int -> Int -> IO Bool
play game from to kind = inGame game (\\g -> playMove g from to kind)

-- | May the side to move claim a draw?
canClaim :: Game -> IO Bool
canClaim game = inGame game mayClaim

-- | The result, ONGOING until the game ends; its name is in resultNames.
result :: Game -> IO Int
result game = inGame game getResult

-- | How many times the position has occurred.
repetitions :: Game -> IO Int
repetitions game = inGame game getRepetitions

-- | The ply at which White (True) or Black was proven unable to mate, or -1.
downAt :: Game -> Bool -> IO Int
downAt game white = inGame game (if white then getWhiteDownAt else getBlackDownAt)

-- | The position now, a copy.
position :: Game -> IO Position
position game = do
  memory <- mallocForeignPtrBytes sizePosition
  inGame game (\\g -> withForeignPtr memory (\\p -> copyPosition p (gamePositionOf g)))
  pure (Position memory)

-- | The result when the flag of White (True) or Black falls, or when that side resigns.
verdict :: Game -> Bool -> Bool -> IO Int
verdict game white resigns = inGame game (\\g -> verdictOf g white resigns)
'''
def build(full):
    l=Haskell(Unit(full,False,True)); b=l.run()
    mg=[]
    for n in('ROOK_MAGIC','BISHOP_MAGIC'):
        g=next(g for g in l.u.globals if g.name==n); q=[l.hexa(v)+(',' if i<63 else ']') for i,v in enumerate(g.init)]
        mg.append(f'{camel(n.lower())} = magicOf [\n'+'\n'.join('  '+' '.join(q[i:i+5]) for i in range(0,64,5)))
    t=HS_TABLES.replace('@MAGICS@','\n'.join(mg)).replace('@BITS@','\n-- How many bits a number below 512 has.\nbitsIn :: UArray Int Int\nbitsIn = table (map popCount [0 :: Int .. 511])\n' if full else '')
    b=b.replace('-- Magic numbers, found once by random search; building the tables checks every one of them.\n@TABLES@\n','-- Magic numbers, found once by random search; making the table checks every one of them.\n'+t)
    b=re.sub(r'-- The tables, filled once by buildTables\.\n\n','',b)
    b=re.sub(r'(-- [^\n]*\n)+\n(?=-- The squares from sq on|-- The attack sets of a rook|-- ==== 3)','\n',b)
    b=re.sub(r'-- The squares from sq on in one direction, up to and with the first one of occ\.\n+(-- The attack sets of a rook or a bishop on sq[^\n]*\n+)?','',b,count=1) if '-- The squares from sq on in one direction' in b else b
    ex=[['Position','readFen','castlingRooks','enPassantSquare','halfmoveClock','legalMoves','perft'],['Search','newSearch','cannotBeMated','Proof (..)','reasonNames','pattern RULES'],
        ['Game','newGame','play','canClaim','result','resultNames','pattern ONGOING','repetitions','downAt','position','verdict'],['pattern PAWN','pattern KING','pattern QUEEN','pattern KNIGHT','pattern ROOK','pattern BISHOP']]
    h=HS_HEAD%(', full version' if full else '')
    h=h.replace('  ( @EXPORTS@\n','  ( '+'\n  , '.join(', '.join(q) for q in ex)+'\n').replace('import Data.Bits\n','import Data.Bits (complement, countTrailingZeros, popCount, testBit, unsafeShiftL, unsafeShiftR, xor, (.&.), (.|.))\n').replace('import Foreign\n','import Foreign hiding (bit, newArray, complement, countTrailingZeros, popCount, rotate, shift, testBit, unsafeShiftL, unsafeShiftR, xor, (.&.), (.|.))\nimport qualified Foreign.Concurrent as FC\n')
    h=h.replace('at :: UArray Int Int -> Int -> Int\nat = unsafeAt','at :: IArray UArray a => UArray Int a -> Int -> a\nat = unsafeAt\n{-# INLINE at #-}').replace('import Data.Array.Base (unsafeAt)','import Data.Array.Base (IArray, unsafeAt)')
    h=h.replace('@NEWS@','newInt :: Int -> IO (Ptr Int)\nnewInt = callocArray\n@NEWS@').replace('@NEWS@','''newByte :: Int -> IO (Ptr Word8)
newByte = callocArray
-- The same numbers, with room for more.
grown :: Storable a => Ptr a -> Int -> Int -> IO (Ptr a)
grown a before size = do
  b <- callocArray size
  copyArray b a before
  free a
  pure b
''' if full else '')
    k=['seen','drawn','ruleSeen','ruleDead'] if full else ['seen']
    fr=''.join(f'    getSlots ({x}Of s) >>= free\n    getSpare ({x}Of s) >>= free\n' for x in k)
    if full:
        fr+='    mapM_ (\\i -> freeRegion (regionsOf (clockOf s) i)) [0, 1]\n'
        ar=[l.acc('Region',f['name'],'get') for _,s in l.u.order if _=='struct' and s['name']=='Region' for f in s['fields'] if is_arr(f['ty'])]
    tail=HS_TAIL.replace('@STARTS@',''.join(f'  setStart ({x}Of s)\n' for x in k)).replace('@FREES@',fr)
    if full: tail=tail.replace('-- | Can White (True) or Black never','''freeRegion :: Ptr RegionMemory -> IO ()
freeRegion r = do
'''+''.join(f'  {x} r >>= free\n' for x in ar)+'''
-- | Can White (True) or Black never''')
    tail=tail.replace('@RULEDOC@',' With a move rule\n-- (150 plies: the 75-move rule; 0: none) only mates before it count.' if full else '').replace('@RT@',' -> Int' if full else '').replace('@RP@',' moveRule' if full else '')
    out=h+b+tail
    for n in re.findall(r'^pattern ([A-Z_0-9]+) = ',out,re.M)+re.findall(r'^(size[A-Z]\w*) = ',out,re.M):    # without the numbers that nothing uses
        if len(re.findall(r'\b'+n+r'\b',re.sub(r'--.*','',out)))==2:
            out=re.sub(r'^(pattern )?'+n+r' (=|::) .*\n','',out,flags=re.M); out=re.sub(r'^(pattern .*?)\b'+n+r'(, )?(.* :: Int)$',lambda m:(m.group(1)+m.group(3)).replace(',  ::',' ::').replace(',  ',', '),out,flags=re.M)
    out=re.sub(r'^(pattern [^=\n]*), :: Int',r'\1 :: Int',out,flags=re.M)
    return re.sub(r'\n{3,}','\n\n',out)
def make_lock(v):
    full=v=='lock-full'; l=Haskell(Unit(full,True,True)); b=l.run().strip('\n')+'\n'; names=['cannotBeMated','neverMated']+(['locked','stalematedFlagged'] if full else [])
    b=re.sub(r'(?m)^('+'|'.join(names)+r')( ::.*-> )IO (\w+)\n\1 (.*) = do$',r'\1\2\3\n\1 \4 = unsafeDupablePerformIO $ do',b)
    b+='''
-- | The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
fromFen :: String -> Pieces
fromFen fen = unsafeDupablePerformIO $ withArrayLen (map (fromIntegral . ord) fen) $ \\n text -> readPieces noPieces text n
'''
    b=re.sub(r'(?m)^-- (?=Can White \(white|Both sides at once|Its two halves|What the lock detector reads from)','-- | ',b)
    helpers=HS_HEAD[HS_HEAD.index('lsb, count ::'):HS_HEAD.index('@NEWS@')].replace('lsb, count :: Word64 -> Int\nlsb = countTrailingZeros\ncount = popCount','lsb :: Word64 -> Int\nlsb = countTrailingZeros\ncount :: Word64 -> Int\ncount = popCount')
    helpers+='''-- A row of numbers that never changes.
table :: [Int] -> UArray Int Int
table a = listArray (0, length a - 1) a
at :: IArray UArray a => UArray Int a -> Int -> a
at = unsafeAt
{-# INLINE at #-}
'''
    parts=[x for x in re.split(r'(?m)^(?=\w+ :: |-- )',helpers) if x]; used=lambda n,x:re.search(r'\b'+n+r'\b',re.sub(r'--.*','',x))
    parts=[x for x in parts if x.startswith('--') or used(re.match(r'\w+',x)[0],b)]
    parts=[x for i,x in enumerate(parts) if not x.startswith('--') or i+1<len(parts) and not parts[i+1].startswith('--')]
    helpers=''.join(parts); body=helpers.strip('\n')+'\n\n'+b; code=re.sub(r'--.*','',body)
    bits=[n for n in('bit','complement','countTrailingZeros','popCount','testBit','unsafeShiftL','unsafeShiftR','xor') if re.search(r'\b'+n+r'\b',code) and not re.search(r'(?m)^'+n+r' ::',code)]+['(.&.)','(.|.)']
    imports='import Control.Monad (when)\n' if re.search(r'\bwhen\b',code) else ''
    if 'unsafeAt' in code: imports+='import Data.Array.Base (IArray, unsafeAt)\nimport Data.Array.Unboxed (UArray, listArray)\n'
    imports+='import Data.Bits ('+', '.join(bits)+')\nimport Data.Char (ord)\nimport Foreign (Ptr, Word64, Word8'+''.join(', '+n for n in('allocaBytes','peekElemOff','pokeElemOff','withArrayLen') if re.search(r'\b'+n+r'\b',code))+')\nimport System.IO.Unsafe (unsafeDupablePerformIO)\n'
    b='\n'.join(''.join([]) or x for x in ['{-# LANGUAGE NondecreasingIndentation, PatternSynonyms, Strict'+(', FlexibleContexts' if 'IArray' in code else '')+' #-}','{-# OPTIONS_GHC -O2 -msse4.2 #-}']+[('-- | ' if i==0 else '-- ')+x for i,x in enumerate(about(full,115))]+['module Lock (Pieces (..), fromFen, '+', '.join(names)+') where','',imports,body])
    for n in re.findall(r'(?m)^pattern ([A-Z_0-9]+) = ',b):    # without the numbers that nothing uses
        if len(re.findall(r'\b'+n+r'\b',re.sub(r'--.*','',b)))==2:
            b=re.sub(r'(?m)^pattern '+n+r' = .*\n','',b); b=re.sub(r'(?m)^(pattern .*?)\b'+n+r'(, )?(.* :: Int)$',lambda m:(m[1]+m[3]).replace(',  ::',' ::').replace(', ::',' ::'),b)
    write('haskell',v,'Lock.hs',re.sub(r'\n{3,}','\n\n',b).rstrip('\n')+'\n')
def make(v):
    write('haskell',v,'Mateless.hs',build(v=='full')); write('haskell',v,'Test.hs',test('Test.hs',v=='full',' moveRule'))
