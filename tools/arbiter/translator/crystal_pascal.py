from back import *
from cpp_go import tables, items
from files import *
import os, re
class Crystal(Lang):
    base=1; IND='  '; line_comment='#'; semi=''; paren_cond=False
    reserved={'end','in','out','def','class','struct','module','next','break','if','then','do','begin','of','is_a','self','with','when','case','until','unless','select','rescue','ensure','type','union','lib','fun','alias','as','abstract','private','require','select','yield','return','nil','true','false','loop'}
    T={INT:'Int32',U64:'UInt64',BOOL:'Bool',U8:'UInt8',VOID:'Nil',TEXT:'String'}
    def fname(l,n): return l.safe(n)
    def vname(l,n): return l.safe(n)
    def field(l,n): return l.safe(n)
    def ename(l,n): return n
    def gname(l,n): return n.upper()+('_TABLE' if n.upper() in l.u.enum else '') if n!='tables_built' else '@@tables_built'
    def sname(l,n): return n
    def var(l,v): return v.out if v.out else l.vname(v.name)
    def tname(l,t): return l.T[t] if isinstance(t,str) else f'Pointer({l.tname(t[1])})' if is_arr(t) and t[1]!=TEXT else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return (l.hexa(v) if v>9 else str(v))+'_u64'
        return str(v)
    def char(l,c): return str(c)
    def byte(l,x): return l.e(x)+'.to_i32!','atom'
    def cast(l,ty,x): return l.atom(x)+{INT:'.to_i32!',U64:'.to_u64!',U8:'.to_u8!'}[ty],'atom'
    def plain(l,op,p,q,show=None):
        if op in('+','-','*'): show='&'+op
        if op=='/': show='//'
        if op in('<<','>>') and q.op!='const': return l.atom(p)+f'.unsafe_{"shl" if op=="<<" else "shr"}('+l.e(q)+')','atom'
        return super().plain(op,p,q,show)
    def small(l,x): return is_struct(x.ty) and x.ty[1] in SMALL
    def getfield(l,o,n,f):
        t=l.atom(o)
        if l.small(o) and o.op=='var' and o.a[0].kind=='param': t+='.value'
        return t+'.'+l.field(n)
    def arg(l,x):
        if l.small(x) and x.op=='var' and x.a[0].kind!='param': return 'pointerof('+l.e(x)+')'
        return l.e(x)
    def param(l,p):
        t=l.tname(p.ty)
        if is_struct(p.ty) and p.ty[1] in SMALL: t=f'Pointer({t})'
        return l.var(p)+' : '+t
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return l.atom(args[0])+'.trailing_zeros_count.to_i32!'
        if f=='count': return l.atom(args[0])+'.popcount.to_i32!'
        if f=='multiply': return '('+l.atom(args[0])+' &* '+l.atom(args[1])+')'
        if f=='stop': return f'raise {a[0]}'
        if f.startswith('new_'): return f'Pointer({dict(new_u64="UInt64",new_int="Int32",new_u8="UInt8")[f]}).malloc({a[0]})'
        if f.startswith('grow_'): return f'enlarge({", ".join(a)})'
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.n: l.w(f'{l.var(v)}_room = uninitialized {l.tname(v.ty[1])}[{s.n}]'); l.w(f'{l.var(v)} = {l.var(v)}_room.to_unsafe')
        elif s.init is None and is_struct(v.ty): l.w(f'{l.var(v)} = {v.ty[1]}.new')
        else: l.w(f'{l.var(v)} = {l.e(s.init)}')
    def assign(l,x,op,r):
        if x.ty==U8 and (r.op=='enum' or r.op=='const'): return l.e(x)+' = '+l.e(r)+('.to_u8!' if r.op=='enum' else '_u8')
        if op in('+=','-=','*='): return l.e(x)+' &'+op+' '+l.e(r)
        if op=='/=': return l.e(x)+' //= '+l.e(r)
        return l.e(x)+' '+op+' '+l.e(r)
    def s_if(l,s):
        l.w('if '+l.e(s.c)); l.body(s.a)
        while s.b is not None:
            if s.elseif and len(s.b)==1: s=s.b[0]; l.w('elsif '+l.e(s.c)); at=len(l.out)-1; l.body(s.a); l.tail(s.line,at)
            else: l.w('else'); l.body(s.b); break
        l.w('end')
    def s_while(l,s): l.w('while '+l.e(s.c)); l.body(s.body); l.w('end')
    def s_for(l,s):
        v=l.var(s.v); a=l.e(s.a); b=l.e(s.b)
        used=l.uses(s.body,s.v); arg=v if used else '_'
        if s.step==1: h=f'{a if s.a.op in("const","var","enum") else "("+a+")"}.upto({b}{" &- 1" if s.rel=="<" else ""}) do |{arg}|'
        elif s.step==-1: h=f'{a if s.a.op in("const","var","enum") else "("+a+")"}.downto({b}{" &+ 1" if s.rel==">" else ""}) do |{arg}|'
        else: h=f'{a if s.a.op in("const","var","enum") else "("+a+")"}.step(to: {b}{" &- 1" if s.rel=="<" else ""}, by: {s.step}) do |{arg}|'
        l.w(h); l.body(s.body); l.w('end')
    from swift_dart import Swift as _S
    uses=_S.uses
    def s_continue(l,s): l.w('next')
    def s_block(l,s): l.st(s.body)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{"private " if l.u.lock else ""}{n} = {v}')
    def d_global(l,g):
        if g.init is None: l.w(f'private {g.out} = Pointer({l.tname(g.ty[1])}).malloc({g.n})')
        elif isinstance(g.init,list):
            q=items(l,g); 
            if g.ty[1]==U8: q=[x+('_u8' if x.isdigit() else '.to_u8') for x in q]
            l.w(f'{"" if g.name in("REASON_NAMES","RESULT_NAMES") else "private "}{g.out} = ['); q[-1]+=','; tables(l,q); l.w(']'+('.to_unsafe' if g.ty[1]!=TEXT else ''))
        elif g.const: l.w(f'private {g.out} = {l.lit(g.init,g.ty)}')
        else: l.w(f'{g.out} = {l.lit(g.init,g.ty)}')
    def d_struct(l,s):
        small=s['name'] in SMALL
        l.w(f'{"private " if l.u.lock and s["name"]!="Pieces" else ""}{"struct" if small else "class"} {s["name"]}'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=l.tname(f['ty'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'getter {n} = [{", ".join([f["ty"][1][1]+".new"]*f["n"])}]')
            elif f['n']: l.w(f'getter {n} = Pointer({l.tname(f["ty"][1])}).malloc({f["n"]})')
            elif is_arr(f['ty']): l.w(f'property {n} = {t}.null')
            elif is_struct(f['ty']): l.w('getter search = Mateless.new_search' if n=='search' else f'property! {n} : {t}' if f['ptr'] else f'getter {n} = {t}.new')
            else: l.w(f'property {n} = {l.lit(0,f["ty"])}')
            l.tail(f['line'],at)
        l.level-=1; l.w('end'); l.w()
    def d_func(l,f):
        if f.inline: l.w('@[AlwaysInline]')
        l.w(f'{"private " if l.u.lock and f.static else ""}def self.{l.fnames[f.name]}({l.params(f)}) : {l.tname(f.ret)}'); l.body(f.body); l.w('end'); l.w()
CR_HEAD='''# Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
# Bitboards, magic bitboards, moves made and taken back in place. A UInt64 is a set of squares, bit 0 = a1.
module Mateless
'''
CR_GROW='''  # The same numbers with room for n.
  private def self.enlarge(a : Pointer(T), old : Int32, n : Int32) : Pointer(T) forall T
    b = Pointer(T).malloc(n)
    b.copy_from(a, old)
    b
  end

'''
CR_TAIL='''
  # ==== 15. The rest of the interface ====

  # Why a FEN is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or "checks"
  # (the last five only when strict).
  class FenError < Exception
  end

  # Reads a FEN, or raises a FenError.
  def self.read_fen(fen : String, strict = true) : Position
    p = Position.new
    why = read_fen_bytes(p, fen.to_unsafe, fen.bytesize, strict)
    raise FenError.new(FEN_ERRORS[why]) if why != READ
    p
  end

  # The memory of the searches: one for each fiber or thread, for any number of questions.
  def self.new_search : Search
    s = Search.new
@STARTS@    s
  end

  # Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  def self.new_game(p : Position, fifty_moves = false, threefold = false) : Game
    g = Game.new
    game_open(g, p, fifty_moves, threefold)
    g
  end
end
'''
class Pascal(Lang):
    base=0; IND='  '; paren_cond=False; AND='and'; OR='or'; NOT='not '
    reserved={'end','begin','in','out','var','type','set','of','to','downto','do','div','mod','and','or','not','xor','shl','shr','if','then','else','while','repeat','until','for','case','const','function','procedure','program','unit','uses','interface','implementation','array','record','object','class','file','string','exit','break','continue','result','inline','property','self','as','is','with','nil','goto','label','packed','near','far','at','name','index','read','write','count','stop'}
    T={INT:'Integer',U64:'QWord',BOOL:'Boolean',U8:'Byte',VOID:'',TEXT:'string'}
    OPS={'&':'and','|':'or','^':'xor','<<':'shl','>>':'shr','/':'div','%':'mod','==':'=','!=':'<>'}
    def fname(l,n): return pascal(n)
    def ename(l,n): return 'c'+''.join(x.capitalize() for x in n.split('_'))
    def gname(l,n): return 'T'[:0]+('c'+''.join(x.capitalize() for x in n.split('_')) if n.isupper() or any(c.isupper() for c in n) else 'g'+pascal(n))
    def field(l,n): return pascal(n)+('_' if n in('to','set','end','file','result') else '')
    def comment(l,lines):
        t=[l.rename_comment(x) for x in lines]
        l.w('{ '+t[0]+(' }' if len(t)==1 else ''))
        for i,x in enumerate(t[1:]): l.w('  '+x+(' }' if i==len(t)-2 else ''))
    def tail(l,line,at):
        t=l.u.trailing.pop(line,None)
        if not t or at>=len(l.out): return
        text='{ '+' '.join(l.rename_comment(x) for x in t)+' }'
        if len(l.out[at])+len(text)+3<=l.WIDTH+10 and '{' not in l.out[at]: l.out[at]+='  '+text
        else: l.out.insert(at,re.match(r'\s*',l.out[at]).group(0)+text)
    def prepare(l):
        for f in l.u.funcs: f.body=l.hoist(f.body)
        l.fnames={f.name:pascal(f.name) for f in l.u.funcs}
        glob={x.lower() for x in l.fnames.values()}|{g.out.lower() for g in l.u.globals}|{x.lower() for x in l.reserved}|{l.ename(e).lower() for e in l.u.enum}
        for f in l.u.funcs:      # one name, one type: every variable stands at the top of its function
            f.vars={}
            def name(v):
                n={'out':'into','to':'target','from':'source','end':'finish'}.get(v.name,camel(v.name)); k=2; b=n
                while n.lower() in glob or (n.lower() in f.vars and (f.vars[n.lower()][0]!=l.vt(v) or v.kind=='param')): n=b+str(k); k+=1
                v.out=n; f.vars.setdefault(n.lower(),(l.vt(v),n,v.kind))
            for p in f.params: name(p)
            def walk(ss):
                for s in ss:
                    if s.k=='decl': s.v.held=s.init is not None and s.init.op=='call' and s.init.a[0].startswith('new_'); name(s.v)
                    if s.k=='for': name(s.v)
                    for k in('a','b','body'):
                        q=getattr(s,k,None)
                        if isinstance(q,list): walk(q)
            walk(f.body)
    def vt(l,v):
        if v.name=='old': return 'TQWordArray'
        if getattr(v,'held',False): return 'TIntegerArray'
        if getattr(v,'n',None): return f'array[0..{v.n-1}] of {l.T[v.ty[1]]}'
        if is_arr(v.ty): return 'P'+l.T[v.ty[1]]
        if is_struct(v.ty): return ('P' if getattr(v,'ptr',False) else 'T')+v.ty[1]
        return l.T[v.ty]
    def tname(l,t): return l.T[t] if isinstance(t,str) else 'P'+l.T[t[1]] if is_arr(t) else 'T'+t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'True' if v else 'False'
        if ty==U64 and v>9: return f'QWord(${v:016X})'
        return str(v)
    def char(l,c): return "Ord('"+chr(c)+"')"
    def unary(l,op,x,ty): return ('not ' if op=='~' else op)+l.atom(x),'nun' if op=='~' else 'un'
    def side(l,x,parent,right=False):
        t,k=l.ex(x)
        if k=='nun': return '('+t+')'
        if parent in('&&','||') and k!='atom': return '('+t+')' if k!=parent else t
        return super().side(x,parent,right)
    def ex(l,x):
        if x.op=='un' and x.a[0]=='!': return 'not '+l.atom(x.a[1]),'nun'
        return super().ex(x)
    def plain(l,op,p,q,show=None): return super().plain(op,p,q,show or l.OPS.get(op,op))
    def compare(l,op,p,q): return l.side(p,'cmp')+' '+l.OPS.get(op,op)+' '+l.side(q,'cmp')
    def cast(l,ty,x): return l.T[ty]+'('+l.e(x)+')','atom'
    def getfield(l,o,n,f):
        t=l.atom(o)
        if (o.op=='var' and getattr(o.a[0],'ptr',False)) or (o.op=='field' and o.a[2]['ptr']): t+='^'
        return t+'.'+l.field(n)
    def arg(l,x):
        if is_arr(x.ty):
            if x.op=='field' or (x.op=='var' and (getattr(x.a[0],'n',None) or x.a[0].name=='old' or getattr(x.a[0],'held',False))): return '@'+l.e(x)+'[0]'
        if is_struct(x.ty) and ((x.op=='var' and getattr(x.a[0],'ptr',False)) or (x.op=='field' and x.a[2]['ptr'])): return l.e(x)+'^'
        return l.e(x)
    def param(l,p):
        if is_struct(p.ty): return ('constref ' if p.const else 'var ')+p.out+': '+l.tname(p.ty)
        return p.out+': '+l.tname(p.ty)
    def params(l,f): return '; '.join(l.param(p) for p in f.params)
    def call(l,f,args):
        if f in l.fnames and not args: return l.fnames[f]
        return super().call(f,args)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'Integer(BsfQWord({a[0]}))'
        if f=='count': return f'Integer(PopCnt({a[0]}))'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'raise Exception.Create(\'{args[0].a[0]}\')'
        raise Exception(f)
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.init is None: return
        if is_struct(v.ty): l.w(f'{v.out} := @{l.e(s.init)};' if s.init.op!='field' or not s.init.a[2]['ptr'] else f'{v.out} := {l.e(s.init)};')
        elif getattr(v,'held',False): l.w(f'SetLength({v.out}, {l.e(s.init.a[1][0])});')
        elif v.name=='old': l.w(f'{v.out} := {l.e(s.init)};')
        elif is_arr(v.ty): l.w(f'{v.out} := {l.arg(s.init)};')
        else: l.w(f'{v.out} := {l.e(s.init)};')
    def s_assign(l,s):
        op=s.op; r=s.r; t=l.e(s.l)
        if r.op=='call' and r.a[0].startswith('grow_'): l.w(f'SetLength({t}, {l.e(r.a[1][2])});'); return
        if r.op=='call' and r.a[0].startswith('new_'):
            l.w(f'{t} := nil;'); l.w(f'SetLength({t}, {l.e(r.a[1][0])});'); return
        if op=='=':
            if s.l.op=='field' and s.l.a[2]['ptr'] and is_struct(s.l.ty): l.w(f'{t} := {l.e(r)};' if r.op=='var' and r.a[0].ptr else f'{t} := @{l.e(r)};'); return
            l.w(f'{t} := {l.e(r)};'); return
        if op in('+=','-=') and s.l.ty==INT: l.w(('Inc(' if op=='+=' else 'Dec(')+t+('' if r.op=='const' and r.a[0]==1 else ', '+l.e(r))+');'); return
        o=op[:-1]; l.w(t+' := '+(l.bin64(o,s.l,r) if s.l.ty==U64 else l.binint(o,s.l,r))[0]+';')
    def block_(l,ss,after=''):
        l.w('begin'); l.body(ss); l.w('end'+after)
    def simple(l,ss): return len(ss)==1 and ss[0].k in('assign','return','break','continue','call') and ss[0].line not in l.u.trailing
    def s_if(l,s):
        l.w('if '+l.e(s.c)+' then')
        while True:
            last=s.b is None
            if l.simple(s.a) and False: pass
            l.w('begin'); l.body(s.a); l.w('end'+(';' if last else ''))
            if last: break
            if s.elseif and len(s.b)==1: s=s.b[0]; l.w('else if '+l.e(s.c)+' then')
            else: l.w('else'); l.w('begin'); l.body(s.b); l.w('end;'); break
    def s_while(l,s): l.w('while '+l.e(s.c)+' do'); l.block_(s.body,';')
    def s_for(l,s):
        v=s.v.out; a=l.e(s.a); b=l.side(s.b,'+')
        if s.step==1: l.w(f'for {v} := {a} to {b}{" - 1" if s.rel=="<" else ""} do'); l.block_(s.body,';')
        elif s.step==-1: l.w(f'for {v} := {a} downto {b}{" + 1" if s.rel==">" else ""} do'); l.block_(s.body,';')
        else:            # steps of more than one: the step comes first, so that Continue is safe
            l.w(f'{v} := {l.side(s.a,"-")} {"-" if s.step>0 else "+"} {abs(s.step)};')
            l.w(f'while {v} {"+" if s.step>0 else "-"} {abs(s.step)} {s.rel} {b} do'); l.w('begin'); l.w(l.IND+f'{"Inc" if s.step>0 else "Dec"}({v}, {abs(s.step)});'); l.body(s.body); l.w('end;')
    def s_return(l,s): l.w('Exit;' if s.e is None else f'Exit({l.e(s.e)});')
    def s_break(l,s): l.w('Break;')
    def s_continue(l,s): l.w('Continue;')
    def s_block(l,s): l.block_(s.body,';')
    def run(l):          # constants and types above, code below
        u=l.u; l.inter=[]
        order=u.order
        l.pending0=list(l.pending); 
        l.w('const')
        for k,d in order:
            if k=='enum': 
                l.comments_at(d['line'])
                for n,v,_ in d['items']: l.w(f'  {l.ename(n)} = {v};')
        for k,g in order:
            if k=='global' and g.name in('REASON_NAMES','RESULT_NAMES'): l.table_const(g)
        l.w(); l.w('type'); l.level=1
        if not u.lock: l.w('TQWordArray = array of QWord;'); l.w('TIntegerArray = array of Integer;')
        for s in u.struct: l.w(f'P{s} = ^T{s};') if s in('Position','Region','Search','Game') else None
        l.w()
        for k,d in order:
            if k=='struct': l.d_struct(d)
        l.level=0; inter='\n'.join(l.out); l.out=[]
        for k,d in order:
            if k in('enum','struct'): continue
            if k=='global' and d.name in('REASON_NAMES','RESULT_NAMES'): continue
            line=d.line; l.comments_at(line,True); at=len(l.out); getattr(l,'d_'+k)(d); l.tail(line,at)
        return inter,'\n'.join(l.out)
    def comments_at(l,line,heads=False):   # the comment right above; with heads the title of the section too, if none came yet
        prev=[x for x in l.pending if x<line]; titles=[x for x in prev if l.u.comments[x][0].startswith('====')]
        for x in prev:
            c=l.u.comments[x]
            if heads and titles and x==titles[-1]: l.comment(c); l.w()
            elif x+len(c)==line: l.comment(c)
        l.pending=[x for x in l.pending if x>=line or (not heads and x in titles)]
    def comments_before(l,line):
        for x in [x for x in l.pending if x<line and not l.u.comments[x][0].startswith('====')]:
            l.comment(l.u.comments[x]); l.pending.remove(x)
    def table_const(l,g):
        q=items(l,g); t=l.T[g.ty[1]]; q=[x.replace('"',"'") for x in q]
        l.w(f'  {g.out}: array[0..{len(q)-1}] of {t} = ('); l.level+=1; tables(l,q); l.level-=1; l.w('  );')
    def d_global(l,g):
        if g.init is None: l.w('var'); l.w(f'  {g.out}: array[0..{g.n-1}] of {l.T[g.ty[1]]};')
        elif isinstance(g.init,list): l.w('const'); l.table_const(g)
        elif g.const: l.w('const'); l.w(f'  {g.out} = {l.lit(g.init,g.ty)};')
        else: l.w('var'); l.w(f'  {g.out}: {l.T[g.ty]} = {l.lit(g.init,g.ty)};')
    def d_struct(l,s):
        l.comments_at(s['line'])
        l.w(f'T{s["name"]} = record'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=l.field(f['name']); t=l.tname(f['ty'][1] if is_arr(f['ty']) else f['ty'])
            if f['n']: l.w(f'{n}: array[0..{f["n"]-1}] of {t};')
            elif is_arr(f['ty']): l.w(f'{n}: TQWordArray;' if f['ty'][1]==U64 else f'{n}: array of {t};')
            elif is_struct(f['ty']): l.w(f'{n}: {"^" if f["ptr"] and f["name"]!="region" else ""}{t if not(f["ptr"] and f["name"]=="region") else "PRegion"};')
            else: l.w(f'{n}: {t};')
            l.tail(f['line'],at)
        l.level-=1; l.w('end;'); l.w()
    def head(l,f,cls=False):
        ps=l.params(f); return f'{"procedure" if f.ret==VOID else "function"} {l.fnames[f.name]}{"("+ps+")" if ps else ""}{": "+l.tname(f.ret) if f.ret!=VOID else ""};'
    def d_proto(l,p): l.w(l.head([f for f in l.u.funcs if f.name==p.name][0])+' forward;'); l.w()
    def d_func(l,f):
        l.w(l.head(f)+(' inline;' if f.inline else ''))
        vs=[(t,n) for t,n,k in f.vars.values() if k!='param']
        if vs:
            l.w('var'); by={}
            for t,n in vs: by.setdefault(t,[]).append(n)
            for t,ns in by.items():
                line='  '+', '.join(ns)+': '+t+';'
                while len(line)>l.WIDTH: k=line.rfind(', ',0,l.WIDTH)+1; l.w(line[:k]); line='    '+line[k+1:]
                l.w(line)
        l.w('begin'); l.body(f.body); l.w('end;'); l.w()
PA_HEAD='''{ Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
  Bitboards, magic bitboards, moves made and taken back in place. A QWord is a set of squares, bit 0 = a1. }
unit Mateless;

{$mode objfpc}{$H+}{$R-}{$Q-}{$inline on}
{$WARN 5036 OFF}{$WARN 5059 OFF}{$WARN 5060 OFF}{ records filled by a call }

interface

'''
PA_API='''  { Why ReadFen refuses a FEN: 'syntax', 'kings', 'pawnrank', 'oppcheck', 'pawns', 'pieces', 'promo', 'captures' or
    'checks' (the last five only when strict); '' when it is read. }
function ReadFen(const fen: string; strict: Boolean; out p: TPosition): string;

{ Writes the legal moves, each from or to shl 6 or flags shl 12 (a promotion once), into into[0..cMaxMoves - 1]; how many. }
function LegalMoves(constref p: TPosition; into: PInteger): Integer;

{ The number of lines of depth legal moves. p is the same again at the end. }
function Perft(var p: TPosition; depth: Integer): QWord;

{ The memory of the searches: one for each thread, for any number of questions. FreeSearch gives it back. }
function NewSearch: PSearch;
procedure FreeSearch(s: PSearch);

@CAN@

{ Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fiftyMoves
  and at threefold repetition with threefold; and at a dead position. FreeGame when it is over. }
function NewGame(constref p: TPosition; fiftyMoves, threefold: Boolean): PGame;
procedure FreeGame(g: PGame);

{ Plays a move (castling: the king onto its own rook; promotion: cQueen, cRook, cBishop, cKnight or 0) and brings the
  result up to date; False when it is not legal or the game is over. }
function GamePlay(var g: TGame; source, target, promotion: Integer): Boolean;

{ May the player to move claim a draw (the 50-move rule or threefold repetition)? }
function GameCanClaim(constref g: TGame): Boolean;

{ The result if the flag of White (white = True) or Black falls now, or that side resigns. }
function GameVerdict(constref g: TGame; white, resigns: Boolean): Integer;

implementation

uses
  SysUtils;

'''
PA_TAIL='''
{ ==== 15. The rest of the interface ==== }

function ReadFen(const fen: string; strict: Boolean; out p: TPosition): string;
var
  why: Integer;
  empty: Byte;
begin
  empty := 0;
  p := Default(TPosition);
  if fen = '' then
    why := ReadFenBytes(p, @empty, 0, strict)
  else
    why := ReadFenBytes(p, PByte(@fen[1]), Length(fen), strict);
  Result := cFenErrors[why];
end;

function NewSearch: PSearch;
begin
  New(Result);
  Result^ := Default(TSearch);
@STARTS@end;

procedure FreeSearch(s: PSearch);
begin
  Dispose(s);
end;

function NewGame(constref p: TPosition; fiftyMoves, threefold: Boolean): PGame;
begin
  New(Result);
  Result^ := Default(TGame);
  Result^.Search := NewSearch;
  GameOpen(Result^, p, fiftyMoves, threefold);
end;

procedure FreeGame(g: PGame);
begin
  FreeSearch(g^.Search);
  Dispose(g);
end;

end.
'''
def make_lock(v):
    full=v=='lock-full'; l=Crystal(Unit(full,True)); l.level=1; b=l.run().rstrip()
    write('crystal',v,'lock.cr',''.join('# '+x+'\n' for x in about(full))+'module Lock\n'+b+'''

  # The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
  def self.from_fen(fen : String) : Pieces
    p = Pieces.new
    read_pieces(p, fen.to_unsafe, fen.bytesize)
    p
  end
end
''')
    format_(OUT[v]+'crystal/lock.cr','crystal','tool','format')
    l=Pascal(Unit(full,True,True)); inter,b=l.run()
    reads=re.search(r'  TPieces = record\n.*?\n  end;\n',inter,re.S)[0]; inter=re.sub(r'\n{3,}','\n\n',re.sub(r'(?m)^ *\{ (==== 1|What the lock detector reads).*\n','',inter.replace(reads,''))).rstrip(); a=split_lock(b,'{')[2]
    heads=re.sub(r'\n{3,}','\n\n',re.sub(r'(?ms)^(?:var\n.*?)?^begin\n.*?^end;\n','',a)).strip()
    text=about(full,115)
    write('pascal',v,'lock.pas','{ '+'\n  '.join(text)+''' }
unit Lock;

{$mode objfpc}{$H+}{$R-}{$Q-}{$inline on}
{$WARN 5036 OFF}{$WARN 5059 OFF}{$WARN 5060 OFF}{ records filled by a call }

interface

type
  { What the lock detector reads from a position: sets of squares. }
'''+reads+'''
{ The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. }
function FromFen(const fen: string): TPieces;

'''+heads+'''

implementation

'''+inter+'\n\n'+b.strip()+'''

function FromFen(const fen: string): TPieces;
begin
  Result := Default(TPieces);
  if fen <> '' then
    ReadPieces(Result, PByte(@fen[1]), Length(fen));
end;

end.
''')
def make(v):
    full=v=='full'; k=['seen','drawn','rule_seen','rule_dead'] if full else ['seen']; F=', full version' if full else ''
    l=Crystal(Unit(full)); l.level=1; b=l.run()
    write('crystal',v,'mateless.cr',CR_HEAD%F+(CR_GROW if full else '')+b+CR_TAIL.replace('@STARTS@',''.join(f'    set_start(s.{x})\n' for x in k))); write('crystal',v,'test.cr',test('test.cr',full,', move_rule'))
    format_(OUT[v]+'crystal/mateless.cr','crystal','tool','format')
    l=Pascal(Unit(full,False,True)); inter,b=l.run()
    can='{ Can White (white = True) or Black never be mated from p, whatever legal moves are played?'+(''' moveRule: 0, or the plies
  without a capture or a pawn move at which the game ends by itself (150 or 100). }''' if full else ' }')+'\nfunction CannotBeMated(var s: TSearch; constref p: TPosition; white: Boolean'+('; moveRule: Integer' if full else '')+'): TProof;'
    inter=inter.replace('Search: ^TSearch;','Search: PSearch;'); types=''
    write('pascal',v,'mateless.pas',PA_HEAD%F+inter+'\n'+types+PA_API.replace('  { Why ReadFen','{ Why ReadFen').replace("\n    'checks'","\n  'checks'").replace('@CAN@',can)+b+PA_TAIL.replace('@STARTS@',''.join(f'  SetStart(Result^.{pascal(x)});\n' for x in k))); write('pascal',v,'test.pas',test('test.pas',full))
