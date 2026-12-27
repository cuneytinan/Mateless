from back import *
from cpp_go import tables, items
from files import *
import os, re
M64=(1<<64)-1
class Big(Lang):
    """Languages whose whole numbers have no size: a set of squares is kept between 0 and 2^64."""
    semi=''; paren_cond=False; line_comment='#'
    def clean(l,x):      # 0: in range as it is, 1: may be negative, 2: may be too large
        o=x.op; a=x.a
        if o=='un' and a[0]=='~': return 0 if a[1].op in('const','var') and l.constval(a[1]) is not None else 1
        if o=='bin' and x.ty==U64:
            p,q=l.clean(a[1]),l.clean(a[2])
            if a[0]=='&': return 0 if p==0 or q==0 else max(p,q)
            if a[0] in('|','^'): return max(p,q)
            if a[0]=='<<': return 2
            if a[0]=='>>': return 0
            if a[0]=='-': return 1
            return 2
        if o=='tern': return max(l.clean(a[1]),l.clean(a[2]))
        return 0
    def constval(l,x):
        if x.op=='const': return x.a[0]
        if x.op=='var' and x.a[0].kind=='global' and x.a[0].const and isinstance(x.a[0].init,int): return x.a[0].init
    def ok(l,x):         # x in range
        if x.ty!=U64 or l.clean(x)==0: return x
        if x.op=='un' and x.a[0]=='~': return X('bin',U64,'^',l.ok(x.a[1]),X('all',U64))
        if x.op=='tern': return X('tern',U64,x.a[0],l.ok(x.a[1]),l.ok(x.a[2]))
        return X('bin',U64,'&',x,X('all',U64))
    def ex(l,x):
        if x.op=='all': return l.gconst('ALL'),'atom'
        if x.op=='let': return l.let(x.a[0],l.ok(x.a[1])),'atom'
        if x.op=='un' and x.a[0]=='~' and x.ty==U64:
            c=l.constval(x.a[1])
            if c is not None: return l.hexa(~c&M64),'atom'
        if x.op=='bin' and x.ty==U64 and x.a[0]=='>>': x=X('bin',U64,'>>',l.ok(x.a[1]),x.a[2])
        if x.op=='bin' and x.a[0] in CMP and x.a[1].ty==U64: x=X('bin',BOOL,x.a[0],l.ok(x.a[1]),l.ok(x.a[2]))
        if x.op=='un' and x.a[0]=='~' and l.clean(x.a[1]): x=X('un',U64,'~',l.ok(x.a[1]))
        if x.op=='call': x=X('call',x.ty,x.a[0],[l.ok(y) for y in x.a[1]])
        return super().ex(x)
    def gconst(l,n): return n
    def e(l,x): return l.ex(l.ok(x) if x.ty==U64 else x)[0]
    def cast(l,ty,x): return l.ex(l.ok(x) if x.ty==U64 else x)
    def lit(l,v,ty):
        if ty==BOOL: return l.TF[0] if v else l.TF[1]
        return l.hexa(v) if ty==U64 and v>255 else str(v)
    def char(l,c): return str(c)
    def gname(l,n): return n.upper() if n!='tables_built' else n
    def fname(l,n): return l.safe(n)
    def vname(l,n): return l.safe(n)
    def field(l,n): return l.safe(n)
class Python(Big):
    base=0; NOT='not '; AND='and'; OR='or'; TF=('True','False')
    reserved={'from','in','is','not','and','or','pass','lambda','def','class','global','with','as','del','try','raise','print','if','else','for','while','return','yield','import','count','set'}
    OV={'set_start','set_clear','set_grow','set_find','set_has','set_put','set_tag','fill_magic','rook_from','bishop_from','write_code','same_code','build_tables','ray','rook_rays','bishop_rays','on_board','find_place','forget_places','code_hash','place_hash'}
    def prepare(l):
        l.inline_all(extra=('takes_south','takes_north','pawns_break','on_board','diagonal_meets','stuck_mater'),never=('set_has','set_find','set_put','set_tag','rook_from','bishop_from','legal_moves','perft','game_can_claim','same_code','put'))
        for f in l.u.funcs: l.f_now=f
    def let(l,v,x): return f'({l.vname(v.name)} := {l.ex(x)[0]})'
    def byte(l,x): return l.ex(x)
    def side(l,x,parent,right=False):
        t,k=l.ex(x)
        if k=='pnot': return '('+t+')' if parent not in('&&','||') else t
        return super().side(x,parent,right)
    def ex(l,x):
        if x.op=='un' and x.a[0]=='!': return 'not '+l.atom(x.a[1]),'pnot'
        if x.op=='bin' and x.a[0] in('&&','||'):
            pass
        return super().ex(x)
    def tern(l,ty,c,a,b): return f'{l.side3(a)} if {l.e(c)} else {l.side3(b,True)}','tern'
    def side3(l,x,last=False):
        t,k=l.ex(l.ok(x) if x.ty==U64 else x); return '('+t+')' if k=='tern' and not last else t
    def binint(l,op,p,q):
        if op in('/','%'): return l.atom(p)+(' // ' if op=='/' else ' % ')+l.atom(q),'*'
        return l.plain(op,p,q)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb':
            t=l.atom(args[0]); 
            if args[0].op=='var': return f'(({t} & -{t}).bit_length() - 1)'
            return f'lsb({a[0]})'
        if f=='count': return l.atom(args[0])+'.bit_count()'
        if f=='stop': return f'raise RuntimeError({a[0]})'
        if f.startswith('new_'): return f'[0] * {l.atom(args[0])}' if f!='new_u8' else f'bytearray({a[0]})'
        if f.startswith('grow_'): return f'{a[0]} + [0] * ({a[2]} - {a[1]})'
        raise Exception(f)
    def call(l,f,args):
        if f in('rook_from','bishop_from') and not l.u.lock: return f'{f[:-5].upper()}_FROM[{l.e(args[0])}][{l.ex(X("bin",U64,"&",args[1],X("index",U64,X("var",Arr(U64),l.u.scope0[f[:-5]+"_mask"]),args[0])))[0]}]'
        return super().call(f,args)
    def s_assign(l,s):
        if s.l.op=='field' and s.l.a[1]=='place_slots': l.w(l.e(s.l)+' = {}'); return
        super().s_assign(s)
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_') and s.e.a[0]!='build_tables': super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.n: l.w(f'{l.var(v)} = [0] * {s.n}')
        elif is_struct(v.ty) and s.init is None: l.w(f'{l.var(v)} = {v.ty[1]}()')
        else: l.w(f'{l.var(v)} = {l.e(s.init)}')
    def assign(l,x,op,r):
        if x.ty==U64 and op=='&=' : return l.e(x)+' &= '+l.ex(r)[0]
        if x.ty==U64 and op not in('=','|=','^=','+='): raise Exception(op)
        if op=='/=': op='//='
        return l.e(x)+' '+op+' '+l.e(r)
    def body(l,ss):
        l.level+=1; n=len(l.out); l.st(ss)
        if all(x.strip().startswith('#') or not x.strip() for x in l.out[n:]): l.w('pass')
        l.level-=1
    def s_if(l,s):
        l.w('if '+l.e(s.c)+':'); l.body(s.a)
        while s.b is not None:
            if s.elseif and len(s.b)==1: s=s.b[0]; l.w('elif '+l.e(s.c)+':'); at=len(l.out)-1; l.body(s.a); l.tail(s.line,at)
            else: l.w('else:'); l.body(s.b); break
    def s_while(l,s):
        c=s.c
        t='while '+l.e(c)+':'
        m=re.match(r'^while (\w+) != 0:$',t)
        l.w(f'while {m.group(1)}:' if m else t); l.body(s.body)
    def s_for(l,s):
        b=l.e(s.b); 
        if s.rel=='<=': b+=' + 1'
        if s.rel=='>=': b=str(s.b.a[0]-1) if s.b.op=='const' else b+' - 1'
        a=l.e(s.a); r=b if a=='0' and s.step==1 else f'{a}, {b}' if s.step==1 else f'{a}, {b}, {s.step}'
        l.w(f'for {l.var(s.v)} in range({r}):'); l.body(s.body)
    def s_block(l,s): l.st(s.body)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{n} = {v}')
    SKIP={'rook_shift','bishop_shift','rook_at','bishop_at','slider_from','ROOK_MAGIC','BISHOP_MAGIC','tables_built','bits_in','rook_mask','bishop_mask','knight_from','king_from','white_pawn_from','black_pawn_from','between','line_of','rook_open','bishop_open'}
    def d_global(l,g):
        if not l.u.lock and g.name in l.SKIP: return
        if isinstance(g.init,list): l.w(f'{g.out} = ('+', '.join(items(l,g))+')') if len(', '.join(items(l,g)))<90 else (l.w(f'{g.out} = ('),tables(l,items(l,g)),l.w(')'))
        else: l.w(f'{g.out} = {l.lit(g.init,g.ty)}')
    def zero(l,f):
        n=f['n']; t=f['ty']
        if n and is_struct(t[1]): return '['+', '.join([t[1][1]+'()']*n)+']'
        if n: return f'bytearray({n})' if t[1]==U8 else f'[{"False" if t[1]==BOOL else 0}] * {n}'
        if is_arr(t): return '[]'
        if is_struct(t): return 'Search()' if f['name']=='search' else 'None' if f['ptr'] else t[1]+'()'
        return l.lit(0,t)
    def d_struct(l,s):
        if s['name']=='PositionSet': return
        names=[l.field(f['name']) for f in s['fields']]
        l.w(f'class {s["name"]}:'); l.level+=1
        q=', '.join(f"'{n}'" for n in names)+(',' if len(names)==1 else '')
        if len(q)<90: l.w(f'__slots__ = ({q})')
        else: l.w('__slots__ = ('); tables(l,q.split(', ')); l.w(')')
        l.w(); l.w('def __init__(self):'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); l.w(f'self.{l.field(f["name"])} = {l.zero(f)}'); l.tail(f['line'],at)
        l.level-=2; l.w(); l.w()
    def d_func(l,f):
        if not l.u.lock and f.name in l.OV: return
        l.w(f'def {l.fnames[f.name]}({", ".join(l.var(p) for p in f.params)}):'); l.body(f.body); l.w(); l.w()
    def comment(l,lines): super().comment(lines)
PY_HEAD='''"""Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.

Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in a dict filled
as it is needed. A set of squares is an int, bit 0 = a1.
"""

'''
PY_TABLES='''
def lsb(w):
    return (w & -w).bit_length() - 1


def _rays(sq, steps, occ):
    """The squares a rook or bishop on sq attacks, the board occupied as occ."""
    w = 0
    for df, dr in steps:
        f, r = (sq & 7) + df, (sq >> 3) + dr
        while 0 <= f < 8 and 0 <= r < 8:
            w |= 1 << 8 * r + f
            if occ >> 8 * r + f & 1:
                break
            f += df
            r += dr
    return w


class _Lines(dict):
    """A slider's attacks from one square, by the men that stand on its lines."""
    __slots__ = ('sq', 'steps')

    def __init__(self, sq, steps):
        self.sq, self.steps = sq, steps

    def __missing__(self, occ):
        w = self[occ] = _rays(self.sq, self.steps, occ)
        return w


_ROOK_STEPS, _BISHOP_STEPS = ((1, 0), (-1, 0), (0, 1), (0, -1)), ((1, 1), (1, -1), (-1, 1), (-1, -1))


def _hops(sq, steps):
    return sum(1 << 8 * r + f for df, dr in steps
               for f, r in [((sq & 7) + df, (sq >> 3) + dr)] if 0 <= f < 8 and 0 <= r < 8)


def _inner(sq, steps):
    """The squares on a slider's lines whose men can stop it: all but the last of each."""
    return sum(_rays(sq, [step], 0) & ~sum(1 << s for s in range(64) if not _hops(s, [step])) for step in steps)


KNIGHT_FROM = [_hops(sq, ((1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2))) for sq in range(64)]
KING_FROM = [_hops(sq, _ROOK_STEPS + _BISHOP_STEPS) for sq in range(64)]
WHITE_PAWN_FROM = [_hops(sq, ((1, 1), (-1, 1))) for sq in range(64)]
BLACK_PAWN_FROM = [_hops(sq, ((1, -1), (-1, -1))) for sq in range(64)]
ROOK_FROM = [_Lines(sq, _ROOK_STEPS) for sq in range(64)]
BISHOP_FROM = [_Lines(sq, _BISHOP_STEPS) for sq in range(64)]
ROOK_MASK = [_inner(sq, _ROOK_STEPS) for sq in range(64)]
BISHOP_MASK = [_inner(sq, _BISHOP_STEPS) for sq in range(64)]
ROOK_OPEN = [_rays(sq, _ROOK_STEPS, 0) for sq in range(64)]
BISHOP_OPEN = [_rays(sq, _BISHOP_STEPS, 0) for sq in range(64)]
BETWEEN = [0] * 4096   # [a << 6 | b]: the squares strictly between a and b on one line
LINE_OF = [0] * 4096   # the whole line through a and b
for a in range(64):
    for one, two in ((_ROOK_STEPS[0], _ROOK_STEPS[1]), (_ROOK_STEPS[2], _ROOK_STEPS[3]),
                     (_BISHOP_STEPS[0], _BISHOP_STEPS[3]), (_BISHOP_STEPS[1], _BISHOP_STEPS[2])):
        line = _rays(a, (one, two), 0)
        for b in range(64):
            if line >> b & 1:
                LINE_OF[a << 6 | b] = line | 1 << a
                BETWEEN[a << 6 | b] = _rays(a, (one, two), 1 << b) & _rays(b, (one, two), 1 << a)
@BITS@

class PositionSet(dict):
    """A set of positions, each with a small tag."""


def set_start(s):
    pass


set_clear = dict.clear


@HAS@def set_put(s, k, at, tag):
    """The tag of the position, or -1 when it is not in the set; then it is added with `tag`."""
    before = s.get(k[at], -1)
    if before < 0:
        s[k[at]] = tag
    return before


def set_tag(s, k, at, tag):
    s[k[at]] = tag


def write_code(p, out, at):
    """The exact code of a position: equal codes are equal positions."""
    out[at] = (bytes(p.board), p.side, p.castling, p.en_passant)


def same_code(k, i, j):
    return k[i] == k[j]


'''
PY_PLACE='''def forget_places(r):
    r.place_slots.clear()
    r.places_used = 0
    r.gaps_used = 0


def find_place(r, a, b, c):
    """The number of the placement of the mater's men."""
    place = r.place_slots.get((a, b, c))
    if place is None:
        if r.places_used == MAX_PLACES:
            forget_places(r)
        if r.places_used == r.places_size:
            r.places += [0] * len(r.places)
            r.gap_at += [0] * len(r.gap_at)
            r.places_size *= 2
        place = r.place_slots[a, b, c] = r.places_used
        r.places_used += 1
        r.places[PLACE * place + 3] = r.places[PLACE * place + 4] = 0
    return place


'''
PY_TAIL='''
# ==== 15. The rest of the interface ====


def read_fen(fen, strict=True):
    """Reads a FEN. Raises ValueError with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces",
    "promo", "captures" or "checks" (the last five only when strict)."""
    p = Position()
    text = fen.encode('utf-8', 'replace')
    why = read_fen_bytes(p, text, len(text), strict)
    if why != READ:
        raise ValueError(FEN_ERRORS[why])
    return p


def new_game(p, fifty_moves=False, threefold=False):
    """Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    fifty_moves and at threefold repetition with threefold; and at a dead position."""
    g = Game()
    game_open(g, p, fifty_moves, threefold)
    return g
'''
OV_SETS={'set_start','set_clear','set_grow','set_find','set_has','set_put','set_tag','fill_magic','rook_from','bishop_from','write_code','same_code','build_tables','ray','rook_rays','bishop_rays','on_board','find_place','forget_places','code_hash','place_hash'}
class Ruby(Big):
    base=1; IND='  '; NOT='!'; TF=('true','false')
    reserved={'end','in','def','class','module','next','break','if','then','do','begin','self','when','case','until','unless','rescue','ensure','alias','undef','yield','return','nil','and','or','not','redo','retry','super','while','for','loop','puts','p_'}
    OV=OV_SETS
    def prepare(l): l.inline_all(extra=('takes_south','takes_north','pawns_break','on_board','diagonal_meets','stuck_mater'),never=('set_has','set_find','set_put','set_tag','rook_from','bishop_from','legal_moves','perft','game_can_claim','same_code','put'))
    def let(l,v,x): return f'({l.vname(v.name)} = {l.ex(x)[0]})'
    def byte(l,x): return l.ex(x)
    def tern(l,ty,c,a,b): return f'{l.side3(c)} ? {l.side3(a)} : {l.side3(b,True)}','tern'
    def side3(l,x,last=False):
        t,k=l.ex(l.ok(x) if x.ty==U64 else x); return '('+t+')' if k=='tern' and not last else t
    def index(l,o,i):
        if o.op=='field' and o.a[1]=='board': return l.atom(o)+'.getbyte('+l.e(i)+')'
        return super().index(o,i)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb':
            t=l.atom(args[0])
            return f'((({t} & -{t}).bit_length) - 1)' if args[0].op=='var' else f'lsb({a[0]})'
        if f=='count': return f'count({a[0]})'
        if f=='stop': return f'raise {a[0]}'
        if f.startswith('new_'): return f'Array.new({a[0]}, 0)'
        if f.startswith('grow_'): return f'{a[0]} + Array.new({a[2]} - {a[1]}, 0)'
        raise Exception(f)
    def call(l,f,args):
        if f in('rook_from','bishop_from') and not l.u.lock: return f'{f[:-5].upper()}_FROM[{l.e(args[0])}][{l.ex(X("bin",U64,"&",args[1],X("index",U64,X("var",Arr(U64),l.u.scope0[f[:-5]+"_mask"]),args[0])))[0]}]'
        return super().call(f,args)
    def s_assign(l,s):
        x=s.l
        if x.op=='field' and x.a[1]=='place_slots': l.w(l.e(x)+' = {}'); return
        if x.op=='index' and x.a[0].op=='field' and x.a[0].a[1]=='board': l.w(f'{l.atom(x.a[0])}.setbyte({l.e(x.a[1])}, {l.e(s.r)})'); return
        super().s_assign(s)
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_') and s.e.a[0]!='build_tables': super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.n: l.w(f'{l.var(v)} = Array.new({s.n}, 0)')
        elif is_struct(v.ty) and s.init is None: l.w(f'{l.var(v)} = {v.ty[1]}.new')
        else: l.w(f'{l.var(v)} = {l.e(s.init)}')
    def assign(l,x,op,r):
        if x.ty==U64 and op=='&=' : return l.e(x)+' &= '+l.ex(r)[0]
        return l.e(x)+' '+op+' '+l.e(r)
    def s_if(l,s):
        l.w('if '+l.e(s.c)); l.body(s.a)
        while s.b is not None:
            if s.elseif and len(s.b)==1: s=s.b[0]; l.w('elsif '+l.e(s.c)); at=len(l.out)-1; l.body(s.a); l.tail(s.line,at)
            else: l.w('else'); l.body(s.b); break
        l.w('end')
    def s_while(l,s): l.w('while '+l.e(s.c)); l.body(s.body); l.w('end')
    from swift_dart import Swift as _S
    uses=_S.uses
    def s_for(l,s):
        v=l.var(s.v); a=l.e(s.a) if s.a.op in('const','var','enum') else '('+l.e(s.a)+')'; b=l.e(s.b)
        used=l.uses(s.body,s.v); arg=v if used else '_'+v
        if s.b.op=='const': b=str(s.b.a[0]+{'<':-1,'>':1}.get(s.rel,0))
        else: b+={'<':' - 1','>':' + 1'}.get(s.rel,'')
        if s.step==1: h=f'{a}.upto({b})'
        elif s.step==-1: h=f'{a}.downto({b})'
        else: h=f'{a}.step({b}, {s.step})'
        l.w(f'{h} do |{arg}|'); l.body(s.body); l.w('end')
    def s_continue(l,s): l.w('next')
    def s_block(l,s): l.st(s.body)
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{n} = {v}')
    def d_global(l,g):
        if not l.u.lock and g.name in Python.SKIP: return
        q=items(l,g) if isinstance(g.init,list) else None
        if q is None: l.w(f'{g.out} = {l.lit(g.init,g.ty)}')
        elif len(', '.join(q))<90: l.w(f'{g.out} = ['+', '.join(q)+'].freeze')
        else: l.w(f'{g.out} = ['); tables(l,q); l.w('].freeze')
    def zero(l,f):
        n=f['n']; t=f['ty']
        if n and is_struct(t[1]): return '['+', '.join([t[1][1]+'.new']*n)+']'
        if f['name']=='board': return '"\\0".b * 64'
        if n: return f'Array.new({n}, {"false" if t[1]==BOOL else 0})'
        if is_arr(t): return '[]'
        if is_struct(t): return 'Search.new' if f['name']=='search' else 'nil' if f['ptr'] else t[1]+'.new'
        return l.lit(0,t)
    def d_struct(l,s):
        if s['name']=='PositionSet': return
        names=[l.field(f['name']) for f in s['fields']]
        l.w(f'class {s["name"]}'); l.level+=1
        t='attr_accessor '+', '.join(':'+n for n in names)
        while len(t)>l.WIDTH-10: k=t.rfind(', ',0,l.WIDTH-10)+1; l.w(t[:k]); t='              '+t[k+1:]
        l.w(t); l.w(); l.w('def initialize'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); l.w(f'@{l.field(f["name"])} = {l.zero(f)}'); l.tail(f['line'],at)
        l.level-=1; l.w('end'); l.level-=1; l.w('end'); l.w()
    def d_func(l,f):
        if not l.u.lock and f.name in l.OV: return
        l.w(f'def self.{l.fnames[f.name]}({", ".join(l.var(p) for p in f.params)})'); l.body(f.body); l.w('end'); l.w()
RB_HEAD="""# frozen_string_literal: false

# Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
# Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in a hash filled
# as it is needed. A set of squares is an Integer, bit 0 = a1.
module Mateless
"""
RB_TABLES="""  def self.lsb(w)
    (w & -w).bit_length - 1
  end

  def self.count(w)
    n = 0
    while w != 0
      w &= w - 1
      n += 1
    end
    n
  end

  # The squares a rook or bishop on sq attacks, the board occupied as occ.
  def self.rays(sq, steps, occ)
    w = 0
    steps.each do |df, dr|
      f = (sq & 7) + df
      r = (sq >> 3) + dr
      while f >= 0 && f < 8 && r >= 0 && r < 8
        w |= 1 << (8 * r + f)
        break if occ[8 * r + f] == 1

        f += df
        r += dr
      end
    end
    w
  end

  # The squares a man on sq hops to by these steps.
  def self.hops(sq, steps)
    w = 0
    steps.each do |df, dr|
      f = (sq & 7) + df
      r = (sq >> 3) + dr
      w |= 1 << (8 * r + f) if f >= 0 && f < 8 && r >= 0 && r < 8
    end
    w
  end

  # The squares on a slider's lines whose men can stop it: all but the last of each.
  def self.inner(sq, steps)
    steps.sum { |step| rays(sq, [step], 0) & ~(0..63).sum { |s| hops(s, [step]).zero? ? 1 << s : 0 } }
  end

  ROOK_STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1]].freeze
  BISHOP_STEPS = [[1, 1], [1, -1], [-1, 1], [-1, -1]].freeze
  KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]].freeze
  KNIGHT_FROM = Array.new(64) { |sq| hops(sq, KNIGHT_STEPS) }.freeze
  KING_FROM = Array.new(64) { |sq| hops(sq, ROOK_STEPS + BISHOP_STEPS) }.freeze
  WHITE_PAWN_FROM = Array.new(64) { |sq| hops(sq, [[1, 1], [-1, 1]]) }.freeze
  BLACK_PAWN_FROM = Array.new(64) { |sq| hops(sq, [[1, -1], [-1, -1]]) }.freeze
  # a slider's attacks from each square, by the men that stand on its lines
  ROOK_FROM = Array.new(64) { |sq| Hash.new { |h, occ| h[occ] = rays(sq, ROOK_STEPS, occ) } }.freeze
  BISHOP_FROM = Array.new(64) { |sq| Hash.new { |h, occ| h[occ] = rays(sq, BISHOP_STEPS, occ) } }.freeze
  ROOK_MASK = Array.new(64) { |sq| inner(sq, ROOK_STEPS) }.freeze
  BISHOP_MASK = Array.new(64) { |sq| inner(sq, BISHOP_STEPS) }.freeze
  ROOK_OPEN = Array.new(64) { |sq| rays(sq, ROOK_STEPS, 0) }.freeze
  BISHOP_OPEN = Array.new(64) { |sq| rays(sq, BISHOP_STEPS, 0) }.freeze
  BETWEEN = Array.new(4096, 0) # [a << 6 | b]: the squares strictly between a and b on one line
  LINE_OF = Array.new(4096, 0) # the whole line through a and b
  64.times do |a|
    [ROOK_STEPS[0, 2], ROOK_STEPS[2, 2], BISHOP_STEPS.values_at(0, 3), BISHOP_STEPS.values_at(1, 2)].each do |steps|
      line = rays(a, steps, 0)
      64.times do |b|
        next if line[b].zero?

        LINE_OF[a << 6 | b] = line | 1 << a
        BETWEEN[a << 6 | b] = rays(a, steps, 1 << b) & rays(b, steps, 1 << a)
      end
    end
  end
@BITS@
  # A set of positions, each with a small tag.
  class PositionSet < Hash
  end

  def self.set_start(_set); end

  def self.set_clear(s)
    s.clear
  end
@HAS@
  # The tag of the position, or -1 when it is not in the set; then it is added with `tag`.
  def self.set_put(s, k, at, tag)
    before = s[k[at]]
    return before if before

    s[k[at]] = tag
    -1
  end

  def self.set_tag(s, k, at, tag)
    s[k[at]] = tag
  end

  # What follows the board in a position's code: the side to move, the castling rights, en passant.
  TAILS = Array.new(65 * 32) { |i| [i].pack('n') }.freeze

  # The exact code of a position: equal codes are equal positions.
  def self.write_code(p, out, at)
    out[at] = p.board + TAILS[(p.en_passant + 1) << 5 | p.side << 1 | p.castling]
  end

  def self.same_code(k, i, j)
    k[i] == k[j]
  end

"""
RB_PLACE="""  def self.forget_places(r)
    r.place_slots.clear
    r.places_used = 0
    r.gaps_used = 0
  end

  # The number of the placement of the mater's men.
  def self.find_place(r, a, b, c)
    key = [a, b, c]
    place = r.place_slots[key]
    return place if place

    forget_places(r) if r.places_used == MAX_PLACES
    place = r.place_slots[key] = r.places_used
    r.places_used += 1
    r.places[PLACE * place + 3] = 0
    r.places[PLACE * place + 4] = 0
    place
  end

"""
RB_TAIL="""
  # ==== 15. The rest of the interface ====

  # Reads a FEN. Raises ArgumentError with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces",
  # "promo", "captures" or "checks" (the last five only when strict).
  def self.read_fen(fen, strict: true)
    p = Position.new
    text = fen.bytes
    why = read_fen_bytes(p, text, text.size, strict)
    raise ArgumentError, FEN_ERRORS[why] if why != READ

    p
  end

  # Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  def self.new_game(p, fifty_moves: false, threefold: false)
    g = Game.new
    game_open(g, p, fifty_moves, threefold)
    g
  end
end
"""
def tail_mask(n): return (1<<(64-n))-1
def signed(v): return v-(1<<64) if v>>63 else v
class Fixed(Lang):
    """Interpreters whose whole numbers have 64 bits: common parts of PHP and Lua."""
    OV=OV_SETS
    def cast(l,ty,x): return l.ex(x)
    def byte(l,x): return l.ex(x)
    def char(l,c): return str(c)
class Php(Fixed):
    base=1
    reserved=set(); T={INT:'int',U64:'int',BOOL:'bool',U8:'int',VOID:'void',TEXT:'string'}
    def prepare(l):
        l.inline_all(extra=('takes_south','takes_north','pawns_break','on_board','diagonal_meets','stuck_mater'),never=('set_has','set_find','set_put','set_tag','rook_from','bishop_from','legal_moves','perft','game_can_claim','same_code','put'))
        for f in l.u.funcs:
            for p in f.params: p.ref=is_arr(p.ty) and not p.const
    def gname(l,n): return n
    def let(l,v,x): return f'(${l.vname(v.name)} = {l.e(x)})'
    def ex(l,x):
        if x.op=='let': return l.let(*x.a),'atom'
        if x.op=='bin' and x.a[0]=='&' and x.ty==U64:     # w & (w - 1): the lowest number less one is no whole number
            p,q=x.a[1],x.a[2]
            if q.op=='bin' and q.a[0]=='-' and q.a[2].op=='const': return f'self::pop({l.e(p)})','atom'
        return super().ex(x)
    def tname(l,t): return l.T[t] if isinstance(t,str) else 'array' if is_arr(t) else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64:
            s=signed(v)
            return 'PHP_INT_MIN' if v==1<<63 else str(s) if -10<s<256 else f'0x{v:016X}' if s>0 else f'-0x{-s:X}'
        return str(v)
    def ename(l,n): return 'self::'+n
    def var(l,v):
        if v.kind=='global': return 'self::'+(v.name if v.name.isupper() else v.name.upper() if l.u.lock else '$'+camel(v.name))
        return '$'+(v.out or l.vname(v.name))
    def getfield(l,o,n,f): return l.atom(o)+'->'+l.field(n)
    def bin64(l,op,p,q):
        if op=='>>':
            if q.op=='const': return f'(({l.atom(p)} >> {q.a[0]}) & 0x{tail_mask(q.a[0]):X})','atom'
            return f'self::shr({l.e(p)}, {l.e(q)})','atom'
        return l.plain(op,p,q)
    def compare(l,op,p,q): return l.side(p,'cmp')+' '+{'==':'===','!=':'!=='}.get(op,op)+' '+l.side(q,'cmp')
    def binint(l,op,p,q): return (f'intdiv({l.e(p)}, {l.e(q)})','atom') if op=='/' else l.plain(op,p,q)
    def tern(l,ty,c,a,b): return f'{l.side3(c)} ? {l.side3(a)} : ({l.side3(b,True)})' if b.op=='tern' else f'{l.side3(c)} ? {l.side3(a)} : {l.side3(b,True)}','tern'
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'self::lsb({a[0]})'
        if f=='count': return f'self::count({a[0]})'
        if f=='stop': return f'throw new \\LogicException({a[0]})'
        if f.startswith('new_'): return f'array_fill(0, {a[0]}, 0)'
        if f.startswith('grow_'): return f'array_pad({a[0]}, {a[2]}, 0)'
        raise Exception(f)
    def call(l,f,args):
        if f in('rook_from','bishop_from') and not l.u.lock:
            k=f[:-5]
            if l.plainx(args[0]) and l.plainx(args[1]):
                sq,occ=l.e(args[0]),l.e(args[1]); return f'(self::${k}From[{sq}][{occ} & self::${k}Mask[{sq}]] ?? self::{k}Miss({sq}, {occ}))'
            return f'self::{k}From({l.e(args[0])}, {l.e(args[1])})'
        if f in l.fnames: return 'self::'+super().call(f,args)
        return super().call(f,args)
    def s_assign(l,s):
        x=s.l; r=s.r; op=s.op
        if x.op=='field' and x.a[1]=='place_slots': l.w(l.e(x)+' = [];'); return
        if op=='&=' and r.op=='bin' and r.a[0]=='-' and x.ty==U64:
            l.w(f'{l.e(x)} = self::pop({l.e(x)});' if x.op!='var' else f'{l.e(x)} = {l.e(x)} === PHP_INT_MIN ? 0 : {l.e(x)} & ({l.e(x)} - 1);'); return
        if op=='/=': l.w(f'{l.e(x)} = intdiv({l.e(x)}, {l.e(r)});'); return
        super().s_assign(s)
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.n: l.w(f'{l.var(v)} = array_fill(0, {s.n}, 0);')
        elif is_struct(v.ty) and s.init is None: l.w(f'{l.var(v)} = new {v.ty[1]}();')
        else: l.w(f'{l.var(v)} = {l.e(s.init)};')
    def s_for(l,s):
        v=l.var(s.v); inc=v+'++' if s.step==1 else v+'--' if s.step==-1 else f'{v} += {s.step}' if s.step>0 else f'{v} -= {-s.step}'
        b=l.side(s.b,'cmp')
        l.open_(f'for ({v} = {l.e(s.a)}; {v} {s.rel} {b}; {inc})'); l.body(s.body); l.close_()
    def d_enum(l,d):
        for n,v,_ in d['items']: l.w(f'{"private" if l.u.lock else "public"} const {n} = {v};')
    def d_global(l,g):
        if not l.u.lock and g.name in Python.SKIP: return
        vis='public' if g.name in('REASON_NAMES','RESULT_NAMES') else 'private'
        if isinstance(g.init,list): l.w(f'{vis} const {g.name.upper()} = ['); tables(l,items(l,g)); l.w('];')
        else: l.w(f'{vis} const {g.name} = {l.lit(g.init,g.ty)};')
    def d_struct(l,s): l.classes=getattr(l,'classes',[])+[s]
    def zero(l,f):
        n=f['n']; t=f['ty']
        if n and is_struct(t[1]): return '['+', '.join([f'new {t[1][1]}()']*n)+']'
        if n: return f'array_fill(0, {n}, {"false" if t[1]==BOOL else 0})'
        if is_arr(t): return '[]'
        if is_struct(t): return None if f['ptr'] and f['name']!='search' else f'new {t[1]}()'
        return l.lit(0,t)
    def class_text(l):
        keep=l.out; l.out=[]; lev=l.level; l.level=0
        l.pending=sorted(l.u.comments0); l.pi=0
        for s in l.classes:
            if s['name']=='PositionSet': continue
            start=min(s['line'],s['fields'][0]['line']-1) if s['fields'][0]['line']<s['line'] else s['line']
            for x in l.pending:
                if x+len(l.u.comments0[x])==start: l.comment(l.u.comments0[x])
            l.w(f'final class {s["name"]}'); l.w('{'); l.level+=1; later=[]
            for f in s['fields']:
                n=l.field(f['name']); t=f['ty']; z=l.zero(f)
                for x in l.pending:
                    if x+len(l.u.comments0[x])==f['line']!=start: l.comment(l.u.comments0[x])
                at=len(l.out)
                ty='PositionSet' if t==Str('PositionSet') else l.tname(t)
                simple=z is not None and ('(' not in z)
                l.w(f'public {ty} ${n}{" = "+z if simple else ""};')
                if not simple and z: later.append(f'$this->{n} = {z};')
                l.tail(f['line'],at)
            if later: l.w(); l.w('public function __construct()'); l.w('{'); [l.w(l.IND+x) for x in later]; l.w('}')
            l.level-=1; l.w('}'); l.w()
        t='\n'.join(l.out); l.out=keep; l.level=lev; return t
    def param(l,p): return l.tname(p.ty)+' '+('&' if p.ref else '')+l.var(p)
    def d_func(l,f):
        if not l.u.lock and f.name in l.OV: return
        l.w(f'{"private" if f.static else "public"} static function {l.fnames[f.name]}({l.params(f)}): {l.tname(f.ret)}'); l.w('{'); l.body(f.body); l.close_(); l.w()
class Lua(Fixed):
    base=0; IND='  '; semi=''; paren_cond=False; line_comment='--'; AND='and'; OR='or'; NOT='not '; ANYWHERE=False
    reserved={'end','local','function','repeat','until','then','do','elseif','nil','goto','and','or','not','in'}
    def prepare(l):
        l.inline_all(extra=('takes_south','takes_north','pawns_break','on_board','diagonal_meets','stuck_mater'),never=('set_has','set_find','set_put','set_tag','rook_from','bishop_from','legal_moves','perft','game_can_claim','same_code','put'))
        for f in l.u.funcs: f.body=l.nobool(l.unlet(f.body))
    def nobool(l,ss):       # c and a or b goes wrong where a is false: an if statement instead
        def bad(x): return isinstance(x,X) and ((x.op=='tern' and x.ty==BOOL) or any(bad(y) if isinstance(y,X) else any(bad(z) for z in y) if isinstance(y,list) else False for y in x.a))
        out=[]
        for s in ss:
            for k in('a','b','body'):
                x=getattr(s,k,None)
                if isinstance(x,list): setattr(s,k,l.nobool(x))
            if any(bad(getattr(s,k,None)) for k in('c','l','r','e','init')): out+=l.hoist([s])
            else: out.append(s)
        return out
    def vname(l,n): return l.safe(n)
    def fname(l,n): return l.safe(n)
    def field(l,n): return l.safe(n)
    def gname(l,n): return n
    def ename(l,n): return str(l.u.enum[n])
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        return l.hexa(v) if ty==U64 and v>255 else str(v)
    def unary(l,op,x,ty): return op+l.atom(x),'un'
    def compare(l,op,p,q): return l.side(p,'cmp')+' '+('~=' if op=='!=' else op)+' '+l.side(q,'cmp')
    def plain(l,op,p,q,show=None): return super().plain(op,p,q,{'^':'~','/':'//'}.get(op,show))
    def tern(l,ty,c,a,b): return f'{l.side(c,"&&")} and {l.side(a,"&&") if a.op!="tern" else "("+l.e(a)+")"} or {l.e(b) if b.op=="tern" else l.side(b,"||")}','tern'
    def side3(l,x,last=False): return l.e(x)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb':
            t=l.atom(args[0])
            return f'LSB_OF[(({t} & -{t}) * 0x022FDD63CC95386D) >> 58]' if l.plainx(args[0]) else f'lsb({a[0]})'
        if f=='count': return f'count({a[0]})'
        if f=='stop': return f'error({a[0]})'
        if f.startswith('new_'): return f'zeros({a[0]})'
        if f.startswith('grow_'): return a[0]
        raise Exception(f)
    def call(l,f,args):
        if f in('rook_from','bishop_from') and not l.u.lock:
            k=f[:-5]
            if l.plainx(args[0]) and l.plainx(args[1]):
                sq,occ=l.e(args[0]),l.e(args[1]); return f'({k.upper()}_FROM[{sq}][{occ} & {k}_mask[{sq}]] or {k}_miss({sq}, {occ}))'
            return f'{k}_from({l.e(args[0])}, {l.e(args[1])})'
        return super().call(f,args)
    def s_assign(l,s):
        x=s.l; r=s.r; op=s.op
        if x.op=='field' and x.a[1]=='place_slots': l.w(l.e(x)+' = {}'); return
        if r.op=='call' and r.a[0].startswith('grow_'): return
        t=l.e(x)
        if op=='=': l.w(f'{t} = {l.e(r)}'); return
        l.w(f'{t} = '+l.plain(op[:-1],x,r)[0])
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_') and s.e.a[0]!='build_tables': super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.n: l.w(f'local {l.var(v)} = zeros({s.n})')
        elif is_struct(v.ty) and s.init is None: l.w(f'local {l.var(v)} = '+('new_'+v.ty[1].lower()+'()' if v.ty[1] not in SMALL else '{}'))
        elif s.init is None: l.w(f'local {l.var(v)}')
        else: l.w(f'local {l.var(v)} = {l.e(s.init)}')
    def loop(l,ss):
        from kotlin_scala import Struct_
        l.level+=1; l.st(ss)
        if Struct_.jumps(l,[s for s in ss]) and l.hascont(ss): l.w('::continue::')
        l.level-=1
    def jumps(l,ss): from kotlin_scala import Struct_; return Struct_.jumps(l,ss)
    def hascont(l,ss): return any(s.k=='continue' or (s.k=='if' and (l.hascont(s.a) or (s.b is not None and l.hascont(s.b)))) for s in ss)
    def s_if(l,s):
        l.w('if '+l.e(s.c)+' then'); l.body(s.a)
        while s.b is not None:
            if s.elseif and len(s.b)==1: s=s.b[0]; l.w('elseif '+l.e(s.c)+' then'); at=len(l.out)-1; l.body(s.a); l.tail(s.line,at)
            else: l.w('else'); l.body(s.b); break
        l.w('end')
    def s_while(l,s): l.w('while '+l.e(s.c)+' do'); l.loop(s.body); l.w('end')
    def s_for(l,s):
        b=str(s.b.a[0]+{'<':-1,'>':1}.get(s.rel,0)) if s.b.op=='const' else str(l.u.enum[s.b.a[0]]+{'<':-1,'>':1}.get(s.rel,0)) if s.b.op=='enum' else l.side(s.b,'+')+{'<':' - 1','>':' + 1'}.get(s.rel,'')
        l.w(f'for {l.var(s.v)} = {l.e(s.a)}, {b}{", "+str(s.step) if s.step!=1 else ""} do'); l.loop(s.body); l.w('end')
    def s_continue(l,s): l.w('goto continue')
    def s_block(l,s): l.w('do'); l.body(s.body); l.w('end')
    def d_enum(l,d): l.exports=getattr(l,'exports',[])+[(n,v) for n,v,_ in d['items']]; l.w('-- '+', '.join(f'{n} = {v}' for n,v,_ in d['items']))
    def d_global(l,g):
        if not l.u.lock and g.name in Python.SKIP: return
        q=items(l,g) if isinstance(g.init,list) else None
        if q is None: l.w(f'local {g.name} <const> = {l.lit(g.init,g.ty)}')
        else: q[0]='[0] = '+q[0]; l.w(f'local {g.name} = {{'); tables(l,q); l.w('}')
    def zero(l,f):
        n=f['n']; t=f['ty']
        if n and is_struct(t[1]): return '{[0] = '+', '.join([f'new_{t[1][1].lower()}()']*n)+'}'
        if n: return f'zeros({n})' if t[1]!=BOOL else f'zeros({n}, false)'
        if is_arr(t): return '{}'
        if is_struct(t): return 'new_search()' if f['name']=='search' else 'nil' if f['ptr'] else '{}' if t[1]=='PositionSet' else f'new_{t[1].lower()}()'
        return l.lit(0,t)
    def d_struct(l,s):
        if s['name'] in SMALL|{'PositionSet'}: return
        l.w(f'local function new_{s["name"].lower()}()'); l.level+=1; l.w('return {'); l.level+=1
        for f in s['fields']:
            z=l.zero(f)
            if z=='nil': continue
            l.comments_before(f['line']); at=len(l.out); l.w(f'{l.field(f["name"])} = {z},'); l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.level-=1; l.w('end'); l.w()
    def d_proto(l,p): l.w(f'local {l.fnames[p.name]}'); l.protos=getattr(l,'protos',set())|{p.name}
    def d_func(l,f):
        if not l.u.lock and f.name in l.OV: return
        pub='' if f.name in getattr(l,'protos',set()) else 'local '
        l.w(f'{pub}function {l.fnames[f.name]}({", ".join(l.var(p) for p in f.params)})'); l.body(f.body); l.w('end'); l.w()
def split_after(text,mark):     # where the tables go: after the numbers they need
    i=text.index(mark); return text[:i],text[i:]
def spaced(b):
    b=re.sub(r'\n{3,}','\n\n\n',b); b=re.sub(r'(\n    [^\n]*)\n(\ndef |\nclass |\n# )',r'\1\n\n\2',b); return re.sub(r'\n{3,}','\n\n\n',b)
def make_lock(v):
    full=v=='lock-full'; names=['white_pawns','black_pawns','white_king','black_king','white_bishops','black_bishops']+(['white_knights','black_knights','white_rooks','black_rooks','white_queens','black_queens'] if full else ['others']); b=spaced(Python(Unit(full,True,True,False)).run()).rstrip('\n'); a=about(full,113)
    lsb=PY_TABLES[PY_TABLES.index('def lsb'):PY_TABLES.index('def _rays')] if re.search(r'\blsb\(',b) else ''
    write('python',v,'lock.py','\"\"\"'+'\n'.join(a)+'\n\"\"\"\n\n'+lsb+b+'''


class _Rows(dict):
    \"\"\"One rank of a FEN as one number: 64 bits for each kind of man, its squares in the first eight.\"\"\"
    __slots__ = ()

    def __missing__(self, row):
        men = file = 0
        for c in row:
            if '1' <= c <= '8':
                file += int(c)
            else:
                if file < 8:
                    men |= 1 << 64 * _KINDS.get(c, @LAST@) + file
                file += 1
        if len(self) > 100000:
            self.clear()
        self[row] = men
        return men


_KINDS = {c: i for i, c in enumerate('@LETTERS@')}
_ROWS = _Rows()


def from_fen(fen):
    \"\"\"The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.\"\"\"
    board, _, fields = fen.partition(' ')
    men, shift = 0, 56
    for row in board.split('/'):
        if shift >= 0:
            men |= _ROWS[row] << shift
            shift -= 8
    p = Pieces()
@TAKE@
    start = fields[:6]
    if start == 'b - - ':
        return p
    if start != 'w - - ':
        text = fields.lstrip(' ').encode('latin-1', 'replace')
        read_fields(p, text, len(text), 0)
@TURN@    return p
'''.replace('@TAKE@','\n'.join(f'    p.{n} = men'+(f' >> {64*i}' if i else '')+' & ALL' for i,n in enumerate(names))).replace('@LAST@',str(len(names)-1)).replace('@LETTERS@','PpKkBbNnRrQq' if full else 'PpKkBb').replace('@TURN@','''    else:
        p.white_to_move = True
''' if full else ''))
def make(v):
    full=v=='full'; F=', full version' if full else ''
    l=Python(Unit(full,False,True)); b=l.run()
    b=re.sub(r'\n{3,}','\n\n\n',b); b=re.sub(r'(\n    [^\n]*)\n(\ndef |\nclass |\n# )',r'\1\n\n\2',b); b=re.sub(r'\n{3,}','\n\n\n',b)
    a,c=split_after(b,'# ==== 3. The position')
    t=PY_TABLES.replace('@BITS@','BITS_IN = bytes(i.bit_count() for i in range(512))\n' if full else '').replace('@HAS@','def set_has(s, k, at):\n    return k[at] in s\n\n\n' if full else '')
    write('python',v,'mateless.py',PY_HEAD%F+a+t+(c.replace('def region_open(',PY_PLACE+'def region_open(',1) if full else c).rstrip('\n')+'\n\n'+PY_TAIL); write('python',v,'test.py',test('test.py',full,', move_rule'))
