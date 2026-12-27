from back import *
from cpp_go import tables, items
from kotlin_scala import Struct_, signed
from files import *
import os, re
class OCaml(Struct_,Lang):
    base=0; IND='  '; semi=''; paren_cond=False; line_comment='(*'
    reserved={'and','as','assert','begin','class','constraint','do','done','downto','else','end','exception','external','false','for','fun','function','functor','if','in','include','inherit','initializer','lazy','let','match','method','module','mutable','new','object','of','open','or','private','rec','sig','struct','then','to','true','try','type','val','virtual','when','while','with','lor','land','lnot','lsl','lsr','lxor','mod','ref','not','set','get','at','byte','put_at','set_byte','lsb','count','words','ignore','words_of','bytes_of','lsb_of','eq64','ne64','lnot64','fst','snd','min','max','abs','start','lnot'}
    T={INT:'int',U64:'int64',BOOL:'bool',U8:'int',VOID:'unit',TEXT:'string'}
    def tname(l,t): return l.T[t] if isinstance(t,str) else {U64:'words',U8:'Bytes.t',INT:'int array',BOOL:'bool array',TEXT:'string array'}.get(t[1]) or t[1][1].lower()+' array' if is_arr(t) else l.sn(t[1])
    def sn(l,n): return re.sub(r'(?<!^)([A-Z])',r'_\1',n).lower()
    def comment(l,lines):
        t=[l.rename_comment(x).replace('(*','( *').replace('"','\'\'') for x in lines]
        l.w('(* '+t[0]+(' *)' if len(t)==1 else ''))
        for i,x in enumerate(t[1:]): l.w('   '+x+(' *)' if i==len(t)-2 else ''))
    def tail(l,line,at):
        t=l.u.trailing.pop(line,None)
        if not t or at>=len(l.out): return
        text='(* '+' '.join(l.rename_comment(x) for x in t).replace('"',"''")+' *)'
        if len(l.out[at])+len(text)+3<=l.WIDTH+10 and '(*' not in l.out[at]: l.out[at]+='  '+text
        else: l.out.insert(at,re.match(r'\s*',l.out[at]).group(0)+text)
    def fname(l,n): return l.safe(n)
    def vname(l,n): return l.safe(n)
    def field(l,n): return l.safe(n)
    def gname(l,n): return l.safe(n.lower()+('_table' if n.lower() in {x.lower() for x in l.u.enum} or n in('ROOK_MAGIC',) else ''))
    def ename(l,n): return 'c_'+n.lower()
    def prepare(l):
        for f in l.u.funcs: f.body=[l.deep(s) for s in f.body]
    # expressions
    OPS={'&':'land','|':'lor','^':'lxor','<<':'lsl','>>':'lsr','/':'/','%':'mod'}
    O64={'&':'&&&','|':'|||','^':'^^^','<<':'<<<','>>':'>>>','+':'+%','-':'-%','*':'*%'}
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return (l.hexa(v) if v>9 else str(v))+'L'
        return str(v) if v>=0 else f'({v})'
    def char(l,c): return str(c)
    def ex(l,x):
        o=x.op; a=x.a
        if o in('call','index'):
            t=super().ex(x)[0]
            return (t[1:-1],'app') if t[0]=='(' and t[-1]==')' else (t,'atom')
        if o=='un' and a[0]=='!': return 'not '+l.atom(a[1]),'app'
        if o=='bin' and a[0] in CMP:
            p,q=a[1],a[2]; op={'==':'=','!=':'<>'}.get(a[0],a[0])
            if p.ty==U64: return f'{"eq64" if a[0]=="==" else "ne64"} {l.atom(p)} {l.atom(q)}','app'
            return l.side(p,'cmp')+' '+op+' '+l.side(q,'cmp'),'cmp'
        return super().ex(x)
    def side(l,x,parent,right=False):
        t,k=l.ex(x)
        if k=='app': return t
        return l.sided((t,k),parent,right)
    def bin64(l,op,p,q): return l.plain(op,p,q,l.O64[op])
    def binint(l,op,p,q): return l.plain(op,p,q,l.OPS.get(op,op))
    def unary(l,op,x,ty): return ('lnot64 ' if ty==U64 else 'lnot ')+l.atom(x) if op=='~' else '- '+l.atom(x),'app' if op=='~' else 'un'
    def var(l,v):
        n=v.out or l.vname(v.name)
        return '!'+n if v.mutated and not is_arr(v.ty) and not is_struct(v.ty) else n
    def getfield(l,o,n,f): return l.atom(o)+'.'+l.field(n)
    def index(l,o,i):
        t=o.ty[1]; g={U64:'get',U8:'byte'}.get(t)
        return f'({g} {l.atom(o)} {l.atom(i)})' if g else f'{l.atom(o)}.({l.e(i)})'
    def byte(l,x): return l.ex(x)
    def cast(l,ty,x):
        if x.ty==U64: return 'Int64.to_int '+l.atom(x),'app'
        if ty==U64: return 'Int64.of_int '+l.atom(x),'app'
        return l.ex(x)
    def tern(l,ty,c,a,b): return f'if {l.e(c)} then {l.side3(a)} else {l.side3(b,True)}','tern'
    def call(l,f,args):
        if f in l.fnames: return '('+l.fnames[f]+' '+(' '.join(l.atom(x) for x in args) if args else '()')+')'
        a=[l.atom(x) for x in args]
        if f=='multiply': return f'({a[0]} *% {a[1]})'
        if f=='stop': return f'(failwith {a[0]})'
        if f=='new_u64': return f'(words {a[0]})'
        if f=='new_u8': return f"(Bytes.make {a[0]} '\\000')"
        if f=='new_int': return f'(Array.make {a[0]} 0)'
        if f=='grow_u64': return f'(Bytes.extend {a[0]} 0 (8 * ({l.e(args[2])} - {l.e(args[1])})))'
        if f=='grow_int': return f'(Array.append {a[0]} (Array.make ({l.e(args[2])} - {l.e(args[1])}) 0))'
        return f'({f} {" ".join(a)})'
    # statements: each function is one expression; ret: is this list in the place where the function's value is given?
    def returns(l,ss):
        return any(s.k=='return' or any(l.returns(getattr(s,k)) for k in('a','b','body') if isinstance(getattr(s,k,None),list)) for s in ss)
    def inloop(l,ss,loop=False):   # a return inside a loop?
        return any((s.k=='return' and loop) or any(l.inloop(getattr(s,k),loop or s.k in('while','for')) for k in('a','b','body') if isinstance(getattr(s,k,None),list)) for s in ss)
    def seq(l,ss,ret):
        """Writes the list as one expression: of the function's type when ret, else of unit."""
        for i,s in enumerate(ss):
            l.comments_before(s.line); at=len(l.out); rest=ss[i+1:]
            if s.k=='return':
                if ret: l.w(l.e(s.e) if s.e is not None else '()')
                else: l.raised=True; l.w('raise_notrace '+(f'(Return {l.atom(s.e)})' if s.e is not None else 'Return'))
                l.tail(s.line,at); return
            if s.k=='if' and ret and (l.returns(s.a) or (s.b is not None and l.returns(s.b))) and (l.ends(s.a) or (s.b is not None and l.ends(s.b)) or not rest):
                a=s.a if l.ends(s.a) else s.a+rest; b=(s.b or []) if s.b is not None and l.ends(s.b) else (s.b or [])+rest
                l.w(f'if {l.e(s.c)} then begin'); l.level+=1; l.seq(a,True); l.level-=1; l.w('end else begin' ); l.tail(s.line,at)
                if len(b)==1 and b[0].k=='return' and False: pass
                l.level+=1; l.seq(b,True); l.level-=1; l.w('end'); return
            last=not rest
            if s.k=='decl': l.decl(s); l.tail(s.line,at); 
            else:
                n=len(l.out); getattr(l,'o_'+s.k)(s); l.tail(s.line,at)
                if not last or ret: l.out[-1]+=';'
            if last:
                if s.k=='decl' or ret and s.k!='return': l.w('()' if l.fret==VOID or not ret else 'assert false')
        if not ss: l.w('()')
    def onlyraise(l,s): return False
    def decl(l,s):
        v=s.v; n=v.out or l.vname(v.name)
        if s.n: e='words '+str(s.n) if v.ty[1]==U64 else f"Bytes.make {s.n} '\\000'" if v.ty[1]==U8 else f'Array.make {s.n} 0'
        elif is_struct(v.ty) and s.init is None: e=f'new_{l.sn(v.ty[1])} ()'
        else: e=l.e(s.init)
        r=v.mutated and not is_arr(v.ty) and not is_struct(v.ty)
        l.w(f'let {n} = '+(f'ref ({e})' if r and ' ' in e else f'ref {e}' if r else e)+' in')
    def store(l,x,val):
        if x.op=='var':
            v=x.a[0]; return f'{v.out or l.vname(v.name)} := {val}'
        if x.op=='field': return f'{l.getfield(*x.a)} <- {val}'
        o,i=x.a; t=o.ty[1]
        return f'{ {U64:"set",U8:"set_byte"}[t] } {l.atom(o)} {l.atom(i)} ({val})' if t in(U64,U8) else f'{l.atom(o)}.({l.e(i)}) <- {val}'
    def o_assign(l,s):
        r=s.r if s.op=='=' else X('bin',s.l.ty if s.l.ty!=U8 else INT,s.op[:-1],s.l,s.r)
        l.w(l.store(s.l,l.e(r)))
    def o_call(l,s):
        t=l.e(s.e); t=t[1:-1] if t.startswith('(') and t.endswith(')') else t
        f=s.e.a[0]
        if f.startswith('drop_'): l.w('()'); return
        l.w(f'ignore ({t})' if l.u.fsig[f][0]!=VOID else t)
    def o_if(l,s):
        l.w(f'if {l.e(s.c)} then begin'); l.level+=1; l.seq(s.a,False); l.level-=1
        while s.b is not None:
            if s.elseif and len(s.b)==1 and s.b[0].k=='if': s=s.b[0]; l.w(f'end else if {l.e(s.c)} then begin'); l.level+=1; l.seq(s.a,False); l.level-=1
            else: l.w('end else begin'); l.level+=1; l.seq(s.b,False); l.level-=1; break
        l.w('end')
    def o_block(l,s): l.w('begin'); l.level+=1; l.seq(s.body,False); l.level-=1; l.w('end')
    def o_while(l,s):
        go=getattr(s,'go',None); c=l.e(s.c)
        if go: go.mutated=True; l.w(f'let {l.vname(go.name)} = ref true in'); c=f'!{l.vname(go.name)}' if s.c.op=='const' else f'!{l.vname(go.name)} && '+l.side(s.c,'&&')
        l.w(f'while {c} do'); l.level+=1; l.seq(s.body,False); l.level-=1; l.w('done')
    def o_for(l,s):
        go=getattr(s,'go',None); v=('' if any(l.usesv(t,s.v) for t in s.body) else '_')+l.vname(s.v.name); a=l.atom(s.a); b=l.side(s.b,'+')
        if abs(s.step)==1 and not go:
            r=f'{l.e(s.a)} {"to" if s.step>0 else "downto"} {b}{" - 1" if s.rel=="<" else " + 1" if s.rel==">" else ""}'
            l.w(f'for {v} = {r} do'); l.level+=1; l.seq(s.body,False); l.level-=1; l.w('done'); return
        i=v+'_at'; l.w(f'let {i} = ref {a} in'); c=f'!{i} {s.rel} {b}'
        if go: go.mutated=True; l.w(f'let {l.vname(go.name)} = ref true in'); c=f'!{l.vname(go.name)} && '+c
        l.w(f'while {c} do'); l.level+=1; l.w(f'let {v} = !{i} in'); l.w(f'{i} := !{i} + {s.step};'); l.seq(s.body,False); l.level-=1; l.w('done')
    def usesv(l,s,v):
        def inx(x): return isinstance(x,X) and ((x.op=='var' and x.a[0] is v) or any(inx(y) if isinstance(y,X) else any(inx(z) for z in y) if isinstance(y,list) else False for y in x.a))
        for q in vars(s).values():
            if isinstance(q,X) and inx(q): return True
            if isinstance(q,list) and any(l.usesv(t,v) for t in q if isinstance(t,S)): return True
        return False
    # declarations
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'let {l.ename(n)} = {l.lit(v,INT)}')
    def d_global(l,g):
        if g.init is None: l.w(f'let {g.out} = '+(f'words {g.n}' if g.ty[1]==U64 else f"Bytes.make {g.n} '\\000'" if g.ty[1]==U8 else f'Array.make {g.n} 0'))
        elif isinstance(g.init,list):
            q=[x+';' for x in items(l,g)]; q[-1]=q[-1][:-1]
            if g.ty[1]==U64: l.w(f'let {g.out} = words_of [|')
            elif g.ty[1]==U8: l.w(f'let {g.out} = bytes_of [|')
            else: l.w(f'let {g.out} = [|')
            line=''
            for x in q:
                if len(line)+len(x)>l.WIDTH-6: l.w('  '+line.rstrip()); line=''
                line+=x+' '
            l.w('  '+line.rstrip()); l.w('|]')
        elif g.const: l.w(f'let {g.out} = {l.lit(g.init,g.ty)}')
        else: l.w(f'let {g.out} = ref {l.lit(g.init,g.ty)}'); g.mutated=True
    def zero(l,f):
        n=f['n']; t=f['ty']
        if n and is_struct(t[1]): return f'Array.init {n} (fun _ -> new_{l.sn(t[1][1])} ())'
        if n: return f'words {n}' if t[1]==U64 else f"Bytes.make {n} '\\000'" if t[1]==U8 else f'Array.make {n} {"false" if t[1]==BOOL else 0}'
        if is_arr(t): return 'Bytes.empty' if t[1] in(U64,U8) else '[||]'
        if is_struct(t): return 'new_search ()' if f['name']=='search' else 'no_region' if f['ptr'] else f'new_{l.sn(t[1])} ()'
        return l.lit(0,t)
    def d_struct(l,s):
        n=l.sn(s['name']); l.w(f'type {n} = {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out)
            mut='' if f['n'] or (is_struct(f['ty']) and not (f['ptr'] and f['name']=='region')) else 'mutable '
            l.w(f'{mut}{l.field(f["name"])} : {l.tname(f["ty"])};'); l.tail(f['line'],at)
        l.level-=1; l.w('}')
        l.w(f'let new_{n} () : {n} = {{'); l.w('  '+'; '.join(f'{l.field(f["name"])} = {l.zero(f)}' for f in s['fields'])) ; l.w('}')
        q=l.out[-2]
        if len(q)>l.WIDTH:
            l.out.pop(-2); line='  '
            for x in q.strip().split('; '):
                if len(line)+len(x)>l.WIDTH-4: l.out.insert(-1,line.rstrip()); line='  '
                line+=x+'; '
            l.out.insert(-1,line.rstrip().rstrip(';'))
        if n=='region': l.w('let no_region = new_region ()')
        l.w()
    def protos(l): return {d.name for k,d in l.u.order if k=='proto'}
    def d_func(l,f):
        l.fret=f.ret; ps=' '.join(f'({l.vname(p.name)}{"0" if p.mutated else ""} : {l.tname(p.ty)})' for p in f.params) or '()'
        name=l.fnames[f.name]; rec='rec ' if any(l.has2(s,f.name) for s in f.body) else ''
        kw='let '
        if getattr(l,'open_rec',False): kw='and '; rec=''
        elif f.name in l.group: rec='rec '; l.open_rec=True
        if getattr(l,'open_rec',False) and f.name==l.group_last: l.open_rec=False
        l.w(f'{kw}{rec}{name} {ps} : {l.tname(f.ret)} =' ); l.level+=1
        if f.inline and kw=='let ' and not rec: l.out[-1]=l.out[-1].replace('let ','let[@inline] ',1)
        for p in f.params:
            if p.mutated: l.w(f'let {l.vname(p.name)} = ref {l.vname(p.name)}0 in')
        at=len(l.out); l.raised=False; l.seq(f.body,True)
        if l.raised:
            t=l.tname(f.ret); body=['  '+x if x else x for x in l.out[at:]]; del l.out[at:]
            l.w('let exception Return'+(' of '+t if f.ret!=VOID else '')+' in'); l.w('try'); l.out+=body
            l.w('with Return'+(' v -> v' if f.ret!=VOID else ' -> ()'))
        l.level-=1; l.w()
    group={'rule_hits','rule_move'}; group_last='rule_hits'
    def has2(l,s,name):
        def inx(x): return isinstance(x,X) and ((x.op=='call' and x.a[0]==name) or any(inx(y) if isinstance(y,X) else any(inx(z) for z in y) if isinstance(y,list) else False for y in x.a))
        for k in('c','l','r','e','init','a','b','body'):
            q=getattr(s,k,None)
            if isinstance(q,X) and inx(q): return True
            if isinstance(q,list) and any(l.has2(t,name) for t in q): return True
        return False
def trim(b,i):       # without the constants that nothing uses
    out=[]
    for x in b.split('\n'):
        m=re.match(r'let (c_\w+) = ',x)
        if m and len(re.findall(r'\b'+m.group(1)+r'\b',b))==1 and m.group(1) not in i: continue
        out.append(x)
    return '\n'.join(out)
ML_HEAD='''(* Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
   Bitboards, magic bitboards, moves made and taken back in place. An int64 is a set of squares, bit 0 = a1. *)

(* Sets of squares: the operations of int64, unsigned where it matters. *)
external ( &&& ) : int64 -> int64 -> int64 = "%%int64_and"
external ( ||| ) : int64 -> int64 -> int64 = "%%int64_or"
external ( ^^^ ) : int64 -> int64 -> int64 = "%%int64_xor"
external ( <<< ) : int64 -> int -> int64 = "%%int64_lsl"
external ( >>> ) : int64 -> int -> int64 = "%%int64_lsr"
external ( +%% ) : int64 -> int64 -> int64 = "%%int64_add"
external ( -%% ) : int64 -> int64 -> int64 = "%%int64_sub"
external ( *%% ) : int64 -> int64 -> int64 = "%%int64_mul"
let[@inline] lnot64 (w : int64) = w ^^^ -1L
let[@inline] eq64 (a : int64) (b : int64) = a = b
let[@inline] ne64 (a : int64) (b : int64) = a <> b

(* Rows of sets of squares, of small numbers and of numbers. *)
type words = Bytes.t
external get64 : Bytes.t -> int -> int64 = "%%caml_bytes_get64u"
external set64 : Bytes.t -> int -> int64 -> unit = "%%caml_bytes_set64u"
let words n : words = Bytes.make (8 * n) '\\000'
let[@inline] get (a : words) i = get64 a (i lsl 3)
let[@inline] set (a : words) i w = set64 a (i lsl 3) w
let[@inline] byte a i = Char.code (Bytes.unsafe_get a i)
let[@inline] set_byte a i n = Bytes.unsafe_set a i (Char.unsafe_chr n)
let words_of a = let w = words (Array.length a) in Array.iteri (set w) a; w
let bytes_of a = Bytes.init (Array.length a) (fun i -> Char.chr a.(i))

let lsb_of = bytes_of [|
  0; 1; 2; 53; 3; 7; 54; 27; 4; 38; 41; 8; 34; 55; 48; 28; 62; 5; 39; 46; 44; 42; 22; 9; 24; 35; 59; 56; 49; 18; 29; 11;
  63; 52; 6; 26; 37; 40; 33; 47; 61; 45; 43; 21; 23; 58; 17; 10; 51; 25; 36; 32; 60; 20; 57; 16; 50; 31; 19; 15; 30; 14; 13; 12 |]
(* The lowest square of a set that is not empty; how many squares a set has. *)
let[@inline] lsb w = byte lsb_of (Int64.to_int (((w &&& (0L -%% w)) *%% 0x022FDD63CC95386DL) >>> 58))
let count w =
  let w = w -%% ((w >>> 1) &&& 0x5555555555555555L) in
  let w = (w &&& 0x3333333333333333L) +%% ((w >>> 2) &&& 0x3333333333333333L) in
  Int64.to_int ((((w +%% (w >>> 4)) &&& 0x0F0F0F0F0F0F0F0FL) *%% 0x0101010101010101L) >>> 56)

'''
ML_TAIL='''
(* ==== 15. The rest of the interface ==== *)

let start_search () =
  let s = new_search () in
@STARTS@  s

let read_fen ?(strict = true) fen =
  let p = new_position () in
  let why = read_fen_bytes p (Bytes.of_string fen) (String.length fen) strict in
  if why <> c_read then invalid_arg fen_errors.(why);
  p

let new_game ?(fifty_moves = false) ?(threefold = false) p =
  let g = { (new_game ()) with search = start_search () } in
  game_open g p fifty_moves threefold;
  g

let castling_rook p i = if (p.castling lsr i) land 1 = 0 then -1 else byte p.castling_rook i
let en_passant p = p.en_passant
let halfmove p = p.halfmove
let position g = g.position
let result g = g.result
let repetitions g = g.repetitions
let down_at g white = if white then g.white_down_at else g.black_down_at
'''
ML_I='''(* Mateless's arbiter%s: can this side still be mated? See ../README.md. *)

type position

(* Reads a FEN. Raises Invalid_argument with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo",
   "captures" or "checks" (the last five only when strict, which it is unless told otherwise). *)
val read_fen : ?strict:bool -> string -> position

(* The square of the rook of a castling right (0 to 3: White's king side, its queen side, Black's the same), or -1 without the
   right; the en passant square, or -1; the plies since the last capture or pawn move. Squares are numbered from a1 = 0. *)
val castling_rook : position -> int -> int
val en_passant : position -> int
val halfmove : position -> int

(* The kinds of men, for a promotion. *)
val c_queen : int
val c_knight : int
val c_rook : int
val c_bishop : int

(* Writes the legal moves into an array of at least c_max_moves and returns how many there are. A move is
   from | to << 6 | special << 12, special being the kind promoted to. Castling is written as the king onto its rook. *)
val c_max_moves : int
val legal_moves : position -> int array -> int
val perft : position -> int -> %s

type proof = {
  mutable proven : bool;   (* this side cannot be mated any more *)
  mutable reason : int;    (* the test that decided; the reasons up to c_rules are proofs *)
  mutable moves : int;     (* how many moves the searches made *)
}
val c_rules : int
val reason_names : string array

(* The memory of the searches: make one and keep it, it is large. *)
type search
val start_search : unit -> search
@CAN@
(* A game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fifty_moves and at
   threefold repetition with threefold; and at a dead position. *)
type game
val new_game : ?fifty_moves:bool -> ?threefold:bool -> position -> game
(* Plays a move, promotion being the kind or 0. False when it is not legal or the game is over. *)
val game_play : game -> int -> int -> int -> bool
(* May the side to move claim a draw? *)
val game_can_claim : game -> bool
(* The result when this side's flag falls, or when it resigns. *)
val game_verdict : game -> bool -> bool -> int
val position : game -> position
val c_ongoing : int
val result : game -> int
val result_names : string array
(* How many times the position has occurred; the ply at which a side was proven unable to mate, or -1. *)
val repetitions : game -> int
val down_at : game -> bool -> int
'''
ML_CAN='''
(* Can this side still be mated?%s *)
val cannot_be_mated : search -> position -> bool -> %sproof
'''
def needed(head,b):  # of the helpers in head, those that b uses
    parts=re.split(r'(?m)^(?=let[ \[]|external |type |\(\* )',head); names=[]
    for x in parts:
        m=re.match(r'(let|external|type)(?:\[@inline\])? (?:\( (\S+) \)|(\w+))',x); names.append(m and (m[1],m[2] or m[3]))
    def uses(n,x):
        if not n[1][0].isalpha(): return re.search(r'(?<=\s)'+re.escape(n[1])+r'(?=\s)',x)
        return re.search(r': '+n[1]+r'\b' if n[0]=='type' else r'(?<![\w.])(?<!: )(?<!type )'+n[1]+r'(?!\w)',x)
    bare=lambda x:re.sub(r'\(\* .*?\*\)','',x,flags=re.S); b=bare(b)
    while True:
        gone=[i for i,n in enumerate(names) if n and not uses(n,b) and not any(j!=i and uses(n,bare(x)) for j,x in enumerate(parts))]
        if not gone: break
        for i in reversed(gone): del parts[i],names[i]
    keep=[x for i,x in enumerate(parts) if names[i] or i+1<len(parts) and names[i+1] or not x.startswith('(*')]
    return re.sub(r'\n{3,}','\n\n',''.join(keep))
def make_lock(v):
    full=v=='lock-full'; b=trim(OCaml(Unit(full,True)).run(),''); head=ML_HEAD.replace('%%','%'); head=head[head.index('(* Sets of squares'):]
    top='(* '+'\n   '.join(about(full,114))+' *)\n\n'; reads=re.search(r'type pieces = \{.*?\n\}\n',b,re.S)[0]
    write('ocaml',v,'lock.ml',top+needed(head,b).strip()+'\n\n'+b.rstrip()+'''

let from_fen fen =
  let p = new_pieces () in
  read_pieces p (Bytes.of_string fen) (String.length fen);
  p
''')
    write('ocaml',v,'lock.mli',top+'(** What the lock detector reads from a position. *)\n'+reads+'''
(** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. *)
val from_fen : string -> pieces

(** Can White ([white] = true) or Black never be mated, by the lock detector? *)
val cannot_be_mated : pieces -> bool -> bool

(** Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). *)
val never_mated : pieces -> int
'''+('''
(** Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    stalemated flagged side. *)
val locked : pieces -> bool -> bool
val stalemated_flagged : pieces -> bool -> bool
''' if full else ''))
def make(v):
    full=v=='full'; k=['seen','drawn','rule_seen','rule_dead'] if full else ['seen']; F=', full version' if full else ''
    l=OCaml(Unit(full)); b=trim(l.run(),ML_I)
    write('ocaml',v,'mateless.ml',ML_HEAD%F+b+ML_TAIL.replace('@STARTS@',''.join(f'  set_start s.{x};\n' for x in k))); write('ocaml',v,'mateless.mli',(ML_I%(F,'int64')).replace('@CAN@',ML_CAN%((' With a move rule (150 plies: the 75-move rule), only mates before it count.' if full else ''),'int -> ' if full else ''))); write('ocaml',v,'test.ml',test('test.ml',full,' move_rule'))
