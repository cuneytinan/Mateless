from back import *
from files import *
import os, sys
def tables(l,q,ind=None):
    line=''
    for i,x in enumerate(q):
        x+=', ' if i<len(q)-1 else ''
        if len(line)+len(x)>l.WIDTH-len(l.IND)*l.level-6: l.w(l.IND+line.rstrip()); line=''
        line+=x
    l.w(l.IND+line.rstrip())
def items(l,g): return [('"'+x+'"' if g.ty==Arr(TEXT) else l.ename(x) if isinstance(x,str) else l.lit(x,g.ty[1])) for x in g.init]

class Cpp(Lang):
    base=0
    T={INT:'int',U64:'U64',BOOL:'bool',U8:'U8',VOID:'void',TEXT:'const char *'}
    def fname(l,n): return n
    def vname(l,n): return n
    def field(l,n): return n
    def gname(l,n): return n
    def tname(l,t): return l.T[t] if isinstance(t,str) else t[1]
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return l.hexa(v)+'ULL' if v>9 else str(v)
        return str(v)
    def cast(l,ty,x): return f'static_cast<{l.tname(ty)}>({l.e(x)})','atom'
    def dyn(l,x): return x.op=='field' and is_arr(x.ty) and not x.a[2]['n']
    def arg(l,x): return l.e(x)+('.data()' if l.dyn(x) else '')
    def getfield(l,o,n,f):
        if o.op=='field' and o.a[2]['ptr']: return l.e(X('field',o.ty,*o.a[:2],dict(o.a[2],ptr=False)))+'->'+n
        t=l.atom(o)+'.'+n
        return f'(*{t})' if is_struct(f['ty']) and f['ptr'] else t
    def param(l,p):
        c='const ' if p.const else ''
        if is_arr(p.ty): return f'{c}{l.tname(p.ty[1])} *{p.name}'
        if is_struct(p.ty): return f'{c}{l.tname(p.ty)} &{p.name}'
        t=l.tname(p.ty); return t+('' if t.endswith('*') else ' ')+p.name
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'throw std::logic_error({a[0]})'
        if f.startswith('new_'): return f'std::vector<{ {"new_u64":"U64","new_int":"int","new_u8":"U8"}[f]}>({"static_cast<std::size_t>("+a[0]+")"})'
        return f+'('+', '.join(a)+')'
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_assign(l,s):
        if s.r.op=='call' and s.r.a[0].startswith('grow_'): l.w(f'{l.e(s.l)}.resize(static_cast<std::size_t>({l.e(s.r.a[1][2])}));'); return
        if s.l.op=='field' and s.l.a[2]['ptr'] and is_struct(s.l.ty): l.w(f'{l.e(s.l)[2:-1]} = &{l.e(s.r)};'); return
        super().s_assign(s)
    def s_decl(l,s):
        v=s.v; c='const ' if v.const else ''
        if s.n: l.w(f'{l.tname(v.ty[1])} {v.name}[{s.n}];')
        elif is_struct(v.ty) and s.init is None: l.w(f'{v.ty[1]} {v.name};')
        elif is_struct(v.ty) and v.ptr: l.w(f'{c}{v.ty[1]} &{v.name} = {l.e(s.init)};')
        elif is_arr(v.ty):
            if s.init.op=='call' and s.init.a[0].startswith('new_'): v.held=True; t=l.e(s.init); i=t.index('('); l.w(f'{t[:i]} {v.name}{t[i:]};')
            elif v.name=='old': l.w(f'std::vector<U64> {v.name} = std::move({l.e(s.init)});')
            else: l.w(f'{c}{l.tname(v.ty[1])} *{v.name} = {l.arg(s.init)};')
        elif s.init is None: l.w(f'{l.tname(v.ty)} {v.name};')
        else: l.w(f'{l.tname(v.ty)} {v.name} = {l.e(s.init)};')
    def call(l,f,args):
        if any(x.op=='var' and getattr(x.a[0],'held',False) for x in args): return f'{f}('+', '.join(l.e(x)+'.data()' if x.op=='var' and getattr(x.a[0],'held',False) else l.arg(x) for x in args)+')'
        if f=='set_find' and args[1].op=='var' and args[1].a[0].name=='old': return f'{f}({l.arg(args[0])}, old.data(), {l.e(args[2])})'
        return super().call(f,args)
    def d_enum(l,d):
        it=d['items']
        if len(it)==1: l.w(f'constexpr int {it[0][0]} = {it[0][1]};'); return
        s='constexpr int '+', '.join(f'{n} = {v}' for n,v,_ in it)+';'
        while len(s)>l.WIDTH: k=s.rfind(', ',0,l.WIDTH)+1; l.w(s[:k]); s=l.IND+s[k+1:]
        l.w(s)
    def d_global(l,g):
        t=l.tname(g.ty[1] if is_arr(g.ty) else g.ty)
        if g.init is None: l.w(f'inline {t} {g.name}[{g.n}];')
        elif isinstance(g.init,list): l.w(f'inline constexpr {t}{"" if t.endswith("*") else " "}{g.name}[{len(g.init)}] = {{'); tables(l,items(l,g)); l.w('};')
        else: l.w(f'{"constexpr" if g.const else "inline"} {t} {g.name} = {l.lit(g.init,g.ty)};')
    def d_struct(l,s):
        small=s['name'] in SMALL
        l.w(f'struct {s["name"]} {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); n=f['name']; t=l.tname(f['ty'][1] if is_arr(f['ty']) else f['ty'])
            if f['n']: l.w(f'{t} {n}[{f["n"]}]{"" if small else "{}"};')
            elif is_arr(f['ty']): l.w(f'std::vector<{t}> {n};')
            elif is_struct(f['ty']): l.w(f'std::unique_ptr<{t}> {n};' if n=='search' else f'{t} *{n} = nullptr;' if f['ptr'] else f'{t} {n};')
            else: l.w(f'{t} {n}{"" if small else " = "+l.lit(int(n=="white_to_move"),f["ty"])};')
            l.tail(f['line'],at)
        l.level-=1; l.w('};'); l.w()
    def d_proto(l,p):
        f=[f for f in l.u.funcs if f.name==p.name][0]; l.w(f'inline {l.tname(f.ret)} {f.name}({l.params(f)});'); l.w()
    def d_func(l,f):
        r=l.tname(f.ret); l.open_(f'inline {r}{"" if r.endswith("*") else " "}{f.name}({l.params(f)})'); l.body(f.body); l.close_(); l.w()
CPP_HEAD='''// Mateless's arbiter%s: can this side still be mated? One header, C++17, the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A U64 is a set of squares, bit 0 = a1.
#pragma once
#include <cstdint>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>
#include <vector>
#ifdef _MSC_VER
#include <intrin.h>
#endif

namespace mateless {

using U64 = std::uint64_t;
using U8 = std::uint8_t;

#ifdef _MSC_VER
inline int lsb(U64 w) { unsigned long i; _BitScanForward64(&i, w); return static_cast<int>(i); }
#else
inline int lsb(U64 w) { return __builtin_ctzll(w); }
#endif
inline int count(U64 w) {
#if defined(__POPCNT__) || defined(__aarch64__)
    return __builtin_popcountll(w);
#else
    w -= (w >> 1) & 0x5555555555555555ULL;
    w = (w & 0x3333333333333333ULL) + ((w >> 2) & 0x3333333333333333ULL);
    return static_cast<int>((((w + (w >> 4)) & 0x0F0F0F0F0F0F0F0FULL) * 0x0101010101010101ULL) >> 56);
#endif
}

'''
CPP_TAIL='''
// ==== 15. The rest of the interface ====

/// Reads a FEN. Throws std::invalid_argument with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
/// "pieces", "promo", "captures" or "checks" (the last five only when strict).
inline Position read_fen(std::string_view fen, bool strict = true) {
    std::vector<U8> text(fen.begin(), fen.end());
    Position p;
    int why = read_fen_bytes(p, text.data(), static_cast<int>(text.size()), strict);
    if (why != READ) throw std::invalid_argument(FEN_ERRORS[why]);
    return p;
}

/// The memory of the searches: one for each thread, for any number of questions.
inline std::unique_ptr<Search> new_search() {
    auto s = std::make_unique<Search>();
@STARTS@    return s;
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fifty_moves and at threefold repetition with threefold; and at a dead position.
inline Game new_game(const Position &p, bool fifty_moves = false, bool threefold = false) {
    Game g;
    g.search = new_search();
    game_open(g, p, fifty_moves, threefold);
    return g;
}

}  // namespace mateless
'''
class Go(Lang):
    base=0; IND='\t'; semi=''; paren_cond=False
    reserved={'type','func','map','range','select','go','case','switch','var','len','cap','copy','new','make','string','byte','bool','int','package','import','defer','chan','const','continue','break'}
    T={INT:'int',U64:'uint64',BOOL:'bool',U8:'uint8',VOID:'',TEXT:'string'}
    def prepare(l):
        for f in l.u.funcs: f.body=l.hoist(f.body)
        l.fnames={f.name:l.safe(camel(f.name)) if f.static else pascal(f.name) for f in l.u.funcs}
    def tname(l,t,n=None): return l.T[t] if isinstance(t,str) else (f'[{n}]' if n else '[]')+l.tname(t[1]) if is_arr(t) else '*'+t[1]
    def sname(l,n): return n
    def field(l,n): return pascal(n)
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64 and v>9: return l.hexa(v)
        return str(v)
    def byte(l,x): return 'int('+l.e(x)+')','atom'
    def cast(l,ty,x): return l.tname(ty)+'('+l.e(x)+')','atom'
    def unary(l,op,x,ty): return ('^' if op=='~' else op)+l.atom(x),'un'
    def shift(l,op,p,q):
        c=l.e(q) if q.op=='const' else '('+(f'uint({l.e(q)}) & 63)')
        return l.atom(p)+' '+op+' '+c,'shift'
    def bin64(l,op,p,q): return l.shift(op,p,q) if op in('<<','>>') else l.plain(op,p,q)
    def binint(l,op,p,q): return l.shift(op,p,q) if op in('<<','>>') else l.plain(op,p,q)
    def arg(l,x):
        if is_arr(x.ty) and ((x.op=='field' and x.a[2]['n']) or (x.op=='var' and getattr(x.a[0],'n',None))): return l.e(x)+'[:]'
        if is_struct(x.ty) and not l.isptr(x): return '&'+l.e(x)
        return l.e(x)
    def isptr(l,x):
        if x.op=='var': return x.a[0].kind=='param' or x.a[0].ptr
        if x.op=='field': return x.a[2]['ptr']
        return False
    def param(l,p): return l.var(p)+' '+l.tname(p.ty)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'bits.TrailingZeros64({a[0]})'
        if f=='count': return f'bits.OnesCount64({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'panic({a[0]})'
        if f=='new_u64': return f'make([]uint64, {a[0]})'
        if f=='new_int': return f'make([]int, {a[0]})'
        if f=='new_u8': return f'make([]uint8, {a[0]})'
        if f=='grow_int': return f'append({a[0]}, make([]int, {l.side(args[2],"-")}-{l.side(args[1],"-",True)})...)'
        if f=='grow_u64': return f'append({a[0]}, make([]uint64, {l.side(args[2],"-")}-{l.side(args[1],"-",True)})...)'
        raise Exception(f)
    def s_call(l,s):
        if not s.e.a[0].startswith('drop_'): super().s_call(s)
    def s_decl(l,s):
        v=s.v
        if s.n: l.w(f'var {l.var(v)} {l.tname(v.ty,s.n)}')
        elif s.init is None: l.w(f'var {l.var(v)} {l.tname(v.ty).lstrip("*") if is_struct(v.ty) else l.tname(v.ty)}')
        elif v.ty==U64 and s.init.op=='const': l.w(f'var {l.var(v)} uint64 = {l.e(s.init)}' if s.init.a[0] else f'var {l.var(v)} uint64')
        else: l.w(f'{l.var(v)} := {l.arg(s.init)}')
    def s_assign(l,s):
        if s.l.op=='field' and s.l.a[2]['ptr'] and is_struct(s.l.ty): l.w(f'{l.e(s.l)} = {l.arg(s.r)}'); return
        op=s.op; r=s.r
        if op=='&=' and r.op=='un' and r.a[0]=='~': l.w(f'{l.e(s.l)} &^= {l.e(r.a[1])}'); return
        super().s_assign(s)
    def s_while(l,s):
        l.open_('for' if s.c.op=='const' else 'for '+l.e(s.c)); l.body(s.body); l.close_()
    def s_for(l,s):
        v=l.var(s.v); inc=v+'++' if s.step==1 else v+'--' if s.step==-1 else f'{v} += {s.step}' if s.step>0 else f'{v} -= {-s.step}'
        l.open_(f'for {v} := {l.e(s.a)}; {v} {s.rel} {l.side(s.b,"cmp")}; {inc}'); l.body(s.body); l.close_()
    def d_enum(l,d):
        it=d['items']
        if len(it)==1: l.w(f'const {it[0][0]} = {it[0][1]}'); return
        l.w('const ('); 
        for n,v,_ in it: l.w(f'\t{n} = {v}')
        l.w(')')
    def d_global(l,g):
        if g.init is None: l.w(f'var {g.out} {l.tname(g.ty,g.n)}')
        elif isinstance(g.init,list): l.w(f'var {g.out} = {l.tname(g.ty,len(g.init))}{{'); q=items(l,g); q[-1]+=','; tables(l,q); l.w('}')
        else: l.w((f'const {g.out} uint64 = ' if g.const else f'var {g.out} = ')+l.lit(g.init,g.ty))
    def d_struct(l,s):
        l.w(f'type {s["name"]} struct {{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); t=l.tname(f['ty'],f['n']).replace('*','' if not f['ptr'] else '*')
            l.w(f'{l.field(f["name"])} {t}'); l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.w()
    def d_func(l,f):
        r=l.tname(f.ret).replace('*',''); l.open_(f'func {l.fnames[f.name]}({l.params(f)}){" "+r if r else ""}'); l.body(f.body); l.close_(); l.w()
GO_HEAD='''// Package mateless is Mateless's arbiter%s: can this side still be mated? On the standard library only; see
// ../README.md. Bitboards, magic bitboards, moves made and taken back in place. A uint64 is a set of squares, bit 0 = a1.
package mateless

import (
	"errors"
	"math/bits"
)

'''
GO_TAIL='''
// ==== 15. The rest of the interface ====

// ReadFen reads a FEN. The error is the reason it is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
// "pieces", "promo", "captures" or "checks" (the last five only when strict). The first call fills the tables: with
// goroutines, read one FEN before they start.
func ReadFen(fen string, strict bool) (*Position, error) {
	p := new(Position)
	why := readFenBytes(p, []byte(fen), len(fen), strict)
	if why != READ {
		return nil, errors.New(FEN_ERRORS[why])
	}
	return p, nil
}

// NewSearch makes the memory of the searches: one for each goroutine, for any number of questions.
func NewSearch() *Search {
	s := new(Search)
@STARTS@	return s
}

// NewGame starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
func NewGame(p *Position, fiftyMoves bool, threefold bool) *Game {
	g := new(Game)
	g.Search = NewSearch()
	gameOpen(g, p, fiftyMoves, threefold)
	return g
}
'''
LOCK_CPP='''#pragma once
#include <cstdint>
#include <string_view>
@INTRIN@
namespace mateless::@NAME@ {

using U64 = std::uint64_t;

@PIECES@
namespace detail {

using U8 = std::uint8_t;

@BITS@@BODY@
}  // namespace detail

@PUBLIC@
/// The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
inline Pieces from_fen(std::string_view fen) {
    Pieces p;
    detail::read_pieces(p, reinterpret_cast<const detail::U8 *>(fen.data()), static_cast<int>(fen.size()));
    return p;
}

}  // namespace mateless::@NAME@
'''
LOCK_GO='''
// FromFen reads the pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
func FromFen(fen string) *Pieces {
	p := new(Pieces)
	readPieces(p, []byte(fen), len(fen))
	return p
}
'''
def make_lock(v):
    full=v=='lock-full'; b=Cpp(Unit(full,True)).run(); head=''.join('// '+x+'\n' for x in about(full))
    reads,work,answers,fen=split_lock(b)
    bits=CPP_HEAD[CPP_HEAD.index('#ifdef _MSC_VER\ninline'):]
    if not full: bits=''
    parts=dict(INTRIN='#ifdef _MSC_VER\n#include <intrin.h>\n#endif\n' if full else '',NAME=v.replace('-','_'),PIECES=reads,BITS=bits,BODY=work+'\n'+fen,PUBLIC=re.sub(r'\b(proven_sides|ASK_\w+)\b',r'detail::\1',answers))
    write('cpp',v,'lock.hpp',head+re.sub(r'@(\w+)@',lambda m:parts[m[1]],LOCK_CPP))
    b=Go(Unit(full,True)).run(); head=''.join('// '+x+'\n' for x in about(full)).replace("// Mateless's lock detector","// Package lock is Mateless's lock detector",1)
    write('go',v,'lock.go',head+'package lock\n\n'+('import "math/bits"\n\n' if full else '')+b.rstrip('\n')+'\n'+LOCK_GO)
    format_(OUT[v]+'go/lock.go','gofmt','-w')
def make(v):
    full=v=='full'; k=['seen','drawn','rule_seen','rule_dead'] if full else ['seen']; F=', full version' if full else ''
    l=Cpp(Unit(full)); b=l.run()
    write('cpp',v,'mateless.hpp',CPP_HEAD%F+b+CPP_TAIL.replace('@STARTS@',''.join(f'    set_start(s->{x});\n' for x in k))); write('cpp',v,'test.cpp',test('test.cpp',full,', move_rule'))
    l=Go(Unit(full)); b=l.run()
    write('go',v,'mateless.go',GO_HEAD%F+b+GO_TAIL.replace('@STARTS@',''.join(f'\tsetStart(&s.{pascal(x)})\n' for x in k))); write('go',v,'mateless_test.go',test('mateless_test.go',full)); write('go',v,'go.mod','module mateless\n\ngo 1.21\n')
    format_(OUT[v]+'go/mateless.go','gofmt','-w')
