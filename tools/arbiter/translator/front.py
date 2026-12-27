# The front of the translator: the C parts -> a typed tree. (back.py and the languages write it out.)
import re
from pycparser import c_parser, c_ast as A
from text import read, lock_text, engine_text, BOARD
U64,INT,BOOL,U8,VOID,TEXT='u64','int','bool','u8','void','text'
def Arr(t): return ('arr',t)
def Str(n): return ('struct',n)
def is_arr(t): return isinstance(t,tuple) and t[0]=='arr'
def is_struct(t): return isinstance(t,tuple) and t[0]=='struct'

class X:                      # an expression
    def __init__(s,op,ty,*a): s.op=op; s.ty=ty; s.a=a
    def __repr__(s): return f'{s.op}:{s.ty}{s.a}'
class V:                      # a variable: local, parameter or global
    def __init__(s,name,ty,kind): s.name=name; s.ty=ty; s.kind=kind; s.mutated=False; s.out=None; s.assigned_len=None; s.const=False
    def __repr__(s): return 'V('+s.name+')'
class S:                      # a statement
    def __init__(s,k,line,**kw): s.k=k; s.line=line; s.__dict__.update(kw)
class F: pass
class Unknown(Exception): pass    # a name the text does not have

PLATFORM={'lsb':(INT,[U64]),'count':(INT,[U64]),'multiply':(U64,[U64,U64]),'stop':(VOID,[TEXT]),
  'new_u64':(Arr(U64),[INT]),'new_int':(Arr(INT),[INT]),'new_u8':(Arr(U8),[INT]),'drop_u64':(VOID,[Arr(U64)]),'drop_int':(VOID,[Arr(INT)]),
  'grow_int':(Arr(INT),[Arr(INT),INT,INT]),'grow_u64':(Arr(U64),[Arr(U64),INT,INT])}

class Unit:
    def __init__(u,full,lock=False,apart=False,board=True): u.lock=lock; u.read(lock_text(full,apart,board) if lock else read(BOARD,full,False,apart),full)      # lock: the lock detector alone
    @classmethod
    def engine(cls,full): return cls.of(engine_text(full),full)
    @classmethod
    def of(cls,text,full): u=cls.__new__(cls); u.lock=True; u.read(text,full,True); return u
    def read(u,text,full,cut=False):      # cut: a function may name what this text leaves out; it is then left out too
        u.full=full; u.consts=[]; u.enum={}; u.globals=[]; u.structs=[]; u.funcs=[]; u.order=[]; u.sizes={}
        text=re.sub(r'/\*</?h>\*/','',text)
        text=re.sub(r'\bINLINE\b','static inline',text)
        u.comments={}; u.trailing={}
        def com(m):
            line=text.count('\n',0,m.start())+1; before=text[text.rfind('\n',0,m.start())+1:m.start()]
            body=m.group(0)[2:-2].strip(); lines=[l.strip() for l in body.split('\n')]
            if before.strip()=='' : u.comments[line]=lines
            else: u.trailing[line]=lines
            return re.sub(r'[^\n]',' ',m.group(0))
        text=re.sub(r'/\*.*?\*/',com,text,flags=re.S)
        text=re.sub(r"'(.)'",lambda m:f'CH_{ord(m.group(1))}',text)
        text=re.sub(r'\b(0x[0-9A-Fa-f]+|\d+)ULL\b',r'\1ULL',text)
        head='typedef unsigned long long U64; typedef unsigned char U8; typedef _Bool bool; typedef struct Search Search; enum { false=0, true=1, NULL=0 };'
        chars=sorted(set(re.findall(r'\bCH_(\d+)\b',text)),key=int)
        if chars: head+=' enum {'+','.join(f'CH_{c}={c}' for c in chars)+'};'
        for n,(r,ps) in PLATFORM.items(): head+=' void '+n+'(void);'
        ast=c_parser.CParser().parse(head+'\n#line 1\n'+text)
        u.fsig=dict(PLATFORM); u.struct={}; u.scope0={}
        for e in ast.ext:      # the numbers first: some are used before the line that names them
            if isinstance(e,A.Decl) and isinstance(e.type,A.Enum):
                v=0
                for k in e.type.values.enumerators:
                    if k.value is not None: v=u.const_eval(k.value)
                    u.enum[k.name]=v; v+=1
        for e in ast.ext:
            line=e.coord.line if e.coord else 0
            if isinstance(e,A.Decl) and e.name and e.name in PLATFORM: continue
            if line==1 and isinstance(e,A.Typedef) and e.name in ('U64','U8','bool','Search'): continue
            try: u.top(e)
            except Unknown:
                if not cut or not isinstance(e,A.FuncDef): raise
                p=F(); p.name=e.decl.name; p.line=e.decl.coord.line; p.cut=True; u.order.append(('func',p))
    # ---- declarations
    def ty(u,t):
        if isinstance(t,A.TypeDecl): return u.ty(t.type)
        if isinstance(t,A.IdentifierType):
            n=' '.join(t.names)
            return {'int':INT,'U64':U64,'U8':U8,'bool':BOOL,'void':VOID,'char':TEXT,'_Bool':BOOL}.get(n) or Str(n)
        if isinstance(t,A.PtrDecl):
            i=u.ty(t.type)
            if i==TEXT or is_struct(i): return i
            return Arr(i)
        if isinstance(t,A.ArrayDecl):
            return Arr(u.ty(t.type))
        if isinstance(t,A.Struct): return Str(t.name)
        raise Exception(t)
    def const_eval(u,e):
        if isinstance(e,A.Constant): return int(re.sub('[uUlL]+$','',e.value),0)
        if isinstance(e,A.ID): return u.enum[e.name]
        if isinstance(e,A.UnaryOp): v=u.const_eval(e.expr); return {'-':-v,'~':~v}[e.op]
        a,b=u.const_eval(e.left),u.const_eval(e.right)
        return {'+':a+b,'-':a-b,'*':a*b,'<<':a<<b,'|':a|b}[e.op]
    def struct_of(u,name,t,line):
        fs=[]
        for d in t.decls:
            ft=u.ty(d.type); n=u.const_eval(d.type.dim) if isinstance(d.type,A.ArrayDecl) else None
            f=dict(name=d.name,ty=ft,n=n,line=d.coord.line,ptr=isinstance(d.type,A.PtrDecl)); fs.append(f)
        s=dict(name=name,fields=fs,line=line,by={f['name']:f for f in fs}); u.struct[name]=s; u.order.append(('struct',s))
    def top(u,e):
        line=e.coord.line
        if isinstance(e,A.Typedef):
            t=e.type.type if isinstance(e.type,A.TypeDecl) else None
            if isinstance(t,A.Struct) and t.decls: u.struct_of(e.name,t,line)
            return
        if isinstance(e,A.Decl):
            t=e.type
            if isinstance(t,A.Enum):
                v=0; items=[]
                for k in t.values.enumerators:
                    if k.value is not None: v=u.const_eval(k.value)
                    u.enum[k.name]=v; items.append((k.name,v,k.coord.line)); v+=1
                if items[0][0]!='false' and not items[0][0].startswith('CH_'): u.order.append(('enum',dict(items=items,line=line)))
                return
            if isinstance(t,A.Struct):
                if t.decls: u.struct_of(t.name,t,line)
                return
            if isinstance(t,A.FuncDecl): u.sig(e); p=F(); p.name=e.name; p.line=line; u.order.append(('proto',p)); return
            ty=u.ty(t); g=V(e.name,ty,'global'); g.line=line; g.const='const' in e.quals or 'const' in getattr(getattr(t,'type',t),'quals',[]) or 'const' in getattr(t,'quals',[])
            g.n=u.const_eval(t.dim) if isinstance(t,A.ArrayDecl) else None
            g.init=None
            if e.init is not None:
                if isinstance(e.init,A.InitList):
                    g.init=[x.value[1:-1] if isinstance(x,A.Constant) and x.type=='string' else (x.name if isinstance(x,A.ID) else u.const_eval(x)) for x in e.init.exprs]; g.const=True
                    if ty==Arr(TEXT) or (g.init and isinstance(g.init[0],str) and g.init[0] not in u.enum): g.ty=Arr(TEXT)
                else:
                    g.init=u.enum[e.init.name] if isinstance(e.init,A.ID) and e.init.name in ('true','false') else u.const_eval(e.init)
            u.globals.append(g); u.order.append(("global",g)); u.scope0[g.name]=g
            return
        if isinstance(e,A.FuncDef): u.func(e); return
        raise Exception(e)

    def sig(u,d):
        ps=[] if d.type.args is None else [(p.name,u.ty(p.type)) for p in d.type.args.params if p.name]
        r=u.ty(d.type.type); u.fsig[d.name]=(r,[t for _,t in ps]); u.constp={p.name for p in (d.type.args.params if d.type.args else []) if isinstance(p.type,A.PtrDecl) and 'const' in p.type.type.quals}; return r,ps
    def func(u,e):
        f=F(); f.name=e.decl.name; f.line=e.decl.coord.line; f.ret,ps=u.sig(e.decl); f.static='static' in e.decl.storage; f.inline='inline' in e.decl.funcspec
        f.params=[V(n,t,'param') for n,t in ps]; [setattr(p,'const',p.name in u.constp) for p in f.params]; f.locals=[]; f.end=e.body.coord.line
        u.f=f; u.scopes=[{p.name:p for p in f.params}]
        f.body=u.block(e.body); u.funcs.append(f); u.order.append(('func',f))
    # ---- statements
    def find(u,n):
        for s in reversed(u.scopes):
            if n in s: return s[n]
        g=u.scope0.get(n)
        return g
    def block(u,b):
        items=b.block_items or [] if isinstance(b,A.Compound) else [b]
        u.scopes.append({}); out=[]
        for i in items: out+=u.stmt(i)
        u.scopes.pop(); return out
    def new(u,name,ty):
        v=V(name,ty,'local'); u.scopes[-1][name]=v; u.f.locals.append(v); return v
    def stmt(u,s):
        L=s.coord.line if s.coord else 0
        if isinstance(s,A.Decl):
            ty=u.ty(s.type); n=u.const_eval(s.type.dim) if isinstance(s.type,A.ArrayDecl) else None
            init=u.fit(u.ex(s.init),ty) if s.init is not None else None
            v=u.new(s.name,ty); v.n=n; v.ptr=isinstance(s.type,A.PtrDecl); v.const=v.ptr and 'const' in s.type.type.quals
            return [S('decl',L,v=v,init=init,n=n)]
        if isinstance(s,A.DeclList): return [x for d in s.decls for x in u.stmt(d)]
        if isinstance(s,A.Assignment):
            l=u.ex(s.lvalue,True); r=u.ex(s.rvalue); u.touch(l)
            if s.op not in ('<<=','>>='): r=u.fit(r,l.ty)
            return [S('assign',L,l=l,op=s.op,r=r)]
        if isinstance(s,A.UnaryOp) and s.op in ('p++','p--','++','--'):
            l=u.ex(s.expr,True); u.touch(l); return [S('assign',L,l=l,op='+=' if '+' in s.op else '-=',r=X('const',INT,1))]
        if isinstance(s,A.If):
            c=u.cond(s.cond); a=u.block(s.iftrue); b=u.block(s.iffalse) if s.iffalse is not None else None
            return [S('if',L,c=c,a=a,b=b,elseif=isinstance(s.iffalse,A.If))]
        if isinstance(s,A.While): return [S('while',L,c=u.cond(s.cond),body=u.block(s.stmt))]
        if isinstance(s,A.For):
            u.scopes.append({}); d=s.init.decls[0]; assert len(s.init.decls)==1
            a=u.ex(d.init); v=u.new(d.name,INT); v.loop=True
            c=s.cond; assert isinstance(c,A.BinaryOp) and c.left.name==d.name,(L,)
            b=u.ex(c.right); n=s.next
            step=1 if isinstance(n,A.UnaryOp) and '+' in n.op else -1 if isinstance(n,A.UnaryOp) else (1 if n.op=='+=' else -1)*u.const_eval(n.rvalue)
            body=u.block(s.stmt); u.scopes.pop(); assert not v.mutated,(L,v)
            return [S('for',L,v=v,a=a,rel=c.op,b=b,step=step,body=body)]
        if isinstance(s,A.Return): return [S('return',L,e=u.fit(u.ex(s.expr),u.f.ret) if s.expr is not None else None)]
        if isinstance(s,A.Break): return [S('break',L)]
        if isinstance(s,A.Continue): return [S('continue',L)]
        if isinstance(s,A.FuncCall): return [S('call',L,e=u.ex(s))]
        if isinstance(s,A.Compound): return [S('block',L,body=u.block(s))]
        raise Exception((L,s))
    def touch(u,l):
        if l.op=='var': l.a[0].mutated=True
    def cond(u,e):
        x=u.ex(e); assert x.ty==BOOL,(e.coord,x); return x
    def fit(u,x,ty):     # a literal takes the type wanted
        if x.ty==ty: return x
        if ty==U8 and x.op=='byte': return x.a[0]
        if ty==U8 and x.ty==INT and x.op in ('const','enum'): return x
        if ty==U64 and x.op=='const' and x.ty==INT: return X('const',U64,x.a[0])
        if ty==U64 and x.op=='tern': return X('tern',U64,x.a[0],u.fit(x.a[1],U64),u.fit(x.a[2],U64))
        if ty==INT and x.ty==U8: return X('byte',INT,x)
        if ty==U8 and x.ty==U8: return x
        if is_arr(ty) and is_arr(x.ty): return x
        raise Exception(('type',ty,x))
    def ex(u,e,left=False):
        if isinstance(e,A.Constant):
            if e.type=='string': return X('text',TEXT,e.value[1:-1])
            v=int(re.sub('[uUlL]+$','',e.value),0)
            return X('const',U64 if 'U' in e.value.upper().replace('0X','') and re.search('[uU]',e.value) else INT,v)
        if isinstance(e,A.ID):
            n=e.name
            if n in ('true','false'): return X('const',BOOL,n=='true')
            v=u.find(n)
            if v is not None: return X('var',v.ty,v)
            if n.startswith('CH_'): return X('char',INT,u.enum[n])
            if n in u.enum: return X('enum',INT,n)
            raise Unknown((e.coord,n))
        if isinstance(e,A.StructRef):
            o=u.ex(e.name); f=u.struct[o.ty[1]]['by'][e.field.name]
            x=X('field',f['ty'],o,f['name'],f)
            return x
        if isinstance(e,A.ArrayRef):
            o=u.ex(e.name); i=u.ex(e.subscript); i=u.fit(i,INT); t=o.ty[1]
            x=X('index',t,o,i)
            if t==U8 and not left: return X('byte',INT,x)
            return x
        if isinstance(e,A.UnaryOp):
            if e.op=='&': return u.ex(e.expr,True)
            if e.op=='sizeof': raise Exception(e)
            a=u.ex(e.expr)
            if e.op=='-' and a.op=='const': return X('const',INT,-a.a[0])
            if e.op=='!': assert a.ty==BOOL,(e.coord,a); return X('un',BOOL,'!',a)
            return X('un',a.ty,e.op,a)
        if isinstance(e,A.BinaryOp):
            a,b=u.ex(e.left),u.ex(e.right); op=e.op
            if op in ('&&','||'): assert a.ty==BOOL and b.ty==BOOL,(e.coord,a,b); return X('bin',BOOL,op,a,b)
            if op in ('<<','>>'): return X('bin',a.ty,op,a,b)
            if a.ty!=b.ty:
                if a.ty==U64: b=u.fit(b,U64)
                elif b.ty==U64: a=u.fit(a,U64)
                else: raise Exception((e.coord,a,b))
            if op in ('==','!=','<','>','<=','>='): return X('bin',BOOL,op,a,b)
            return X('bin',a.ty,op,a,b)
        if isinstance(e,A.TernaryOp):
            c=u.cond(e.cond); a,b=u.ex(e.iftrue),u.ex(e.iffalse)
            if a.ty!=b.ty:
                if a.ty==U64: b=u.fit(b,U64)
                elif b.ty==U64: a=u.fit(a,U64)
                else: raise Exception((e.coord,a,b))
            return X('tern',a.ty,c,a,b)
        if isinstance(e,A.FuncCall):
            n=e.name.name; r,ps=u.fsig[n]; args=[u.ex(x) for x in (e.args.exprs if e.args else [])]
            args=[u.fit(x,t) if not is_struct(t) else x for x,t in zip(args,ps)]
            return X('call',r,n,args)
        if isinstance(e,A.Cast):
            t=u.ty(e.to_type.type); a=u.ex(e.expr)
            return a if a.ty==t else X('cast',t,a)
        raise Exception((e.coord,e))
