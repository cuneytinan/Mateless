from back import *
from files import *
import os
class CSharp(Lang):
    base=1
    reserved={'in','out','ref','int','long','switch','case','new','this','class','static','byte','char','double','short','default','fixed','is','as','lock','object','base','checked','params','event'}
    T={INT:'int',U64:'ulong',BOOL:'bool',U8:'byte',VOID:'void',TEXT:'string'}
    def tname(l,t): return l.T[t] if isinstance(t,str) else l.tname(t[1])+'[]' if is_arr(t) else t[1]
    def fname(l,n): return pascal(n)
    def field(l,n): return pascal(n)
    def gname(l,n): return n if n.isupper() or n[0].isupper() else l.safe(camel(n))
    def lit(l,v,ty):
        if ty==BOOL: return 'true' if v else 'false'
        if ty==U64: return (l.hexa(v) if v>9 else str(v))+('UL' if v>9 else '')
        return str(v)
    def cast(l,ty,x): return ('(ulong)(uint)' if ty==U64 else '('+l.tname(ty)+')')+l.atom(x),'shift'
    def small(l,x): return is_struct(x.ty) and x.ty[1] in SMALL
    def arg(l,x): return ('ref ' if l.small(x) else '')+l.e(x)
    def call(l,f,args):
        ps=next((g.params for g in l.u.funcs if g.name==f),[])
        if ps and ps[0].ty==Str('Pieces'): return l.fnames[f]+'('+', '.join((('in ' if q.const else 'ref ') if q.ty==Str('Pieces') else '')+l.arg(x) for x,q in zip(args,ps))+')'
        return super().call(f,args)
    def param(l,p):
        if is_arr(p.ty): return f'Span<{l.tname(p.ty[1])}> {l.var(p)}'
        return ('ref ' if is_struct(p.ty) and p.ty[1] in SMALL else ('in ' if p.const else 'ref ') if p.ty==Str('Pieces') else '')+l.tname(p.ty)+' '+l.var(p)
    def platform(l,f,args):
        a=[l.e(x) for x in args]
        if f=='lsb': return f'BitOperations.TrailingZeroCount({a[0]})'
        if f=='count': return f'BitOperations.PopCount({a[0]})'
        if f=='multiply': return '('+l.atom(args[0])+' * '+l.atom(args[1])+')'
        if f=='stop': return f'throw new InvalidOperationException({a[0]})'
        if f=='new_u64': return f'new ulong[{a[0]}]'
        if f=='new_int': return f'new int[{a[0]}]'
        if f=='new_u8': return f'new byte[{a[0]}]'
        raise Exception(f)
    def s_call(l,s):
        if s.e.a[0].startswith('drop_'): return
        super().s_call(s)
    def s_assign(l,s):
        if s.r.op=='call' and s.r.a[0].startswith('grow_'):
            l.w(f'Array.Resize(ref {l.e(s.l)}, {l.e(s.r.a[1][2])});'); return
        super().s_assign(s)
    def newarr(l,t,n): return f'new {l.tname(t)}[{n}]'
    def newstruct(l,n): return f'new {n}()'
    def s_decl(l,s):
        if s.n: l.w(f'Span<{l.tname(s.v.ty[1])}> {l.var(s.v)} = stackalloc {l.tname(s.v.ty[1])}[{s.n}];'); return
        super().s_decl(s)
    def d_enum(l,d):
        for n,v,line in d['items']: l.w(f'{"private" if l.u.lock else "public"} const int {n} = {v};')
    def d_global(l,g):
        t=l.tname(g.ty); vis='public' if g.name in('REASON_NAMES','RESULT_NAMES') else 'private'
        if g.init is None: l.w(f'private static readonly {t} {g.out} = {l.newarr(g.ty[1],g.n)};')
        elif isinstance(g.init,list):
            q=[('"'+x+'"' if g.ty==Arr(TEXT) else x if isinstance(x,str) else l.lit(x,g.ty[1])) for x in g.init]
            l.w(f'{vis} static readonly {t} {g.out} =' ); l.w('{'); l.table(q); l.w('};')
        else: l.w(f'private {"const" if g.const else "static"} {t} {g.out} = {l.lit(g.init,g.ty)};')
    def table(l,q):
        line=''
        for i,x in enumerate(q):
            x+=', ' if i<len(q)-1 else ''
            if len(line)+len(x)>l.WIDTH-l.level*4-6: l.w(l.IND+line.rstrip()); line=''
            line+=x
        l.w(l.IND+line.rstrip())
    def d_struct(l,s):
        small=s['name'] in SMALL
        l.w(f'{"private" if l.u.lock and s["name"]!="Pieces" else "public"} {"struct" if small or s["name"]=="Pieces" else "sealed class"} {s["name"]}'); l.w('{'); l.level+=1
        for f in s['fields']:
            l.comments_before(f['line']); at=len(l.out); t=l.tname(f['ty']); n=l.field(f['name'])
            if f['n'] and is_struct(f['ty'][1]): l.w(f'public readonly {t} {n} = {{ {", ".join(["new "+f["ty"][1][1]+"()"]*f["n"])} }};')
            elif f['n']: l.w(f'public readonly {t} {n} = {l.newarr(f["ty"][1],f["n"])};')
            elif is_struct(f['ty']): l.w(f'public {"readonly " if not f["ptr"] else ""}{t} {n}{" = new "+f["ty"][1]+"()" if not f["ptr"] else " = null!"};')
            elif is_arr(f['ty']): l.w(f'public {t} {n} = {{ }};')
            else: l.w(f'public {t} {n};')
            l.tail(f['line'],at)
        l.level-=1; l.w('}'); l.w()
    def open_(l,head): l.w(head+' {')
    def d_func(l,f):
        if f.inline: l.w('[MethodImpl(MethodImplOptions.AggressiveInlining)]')
        l.w(f'{"private" if f.static else "public"} static {l.tname(f.ret)} {l.fnames[f.name]}({l.params(f)})'); l.w('{'); l.body(f.body); l.close_(); l.w()
HEAD='''// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A ulong is a set of squares, bit 0 = a1.
using System;
using System.Numerics;
using System.Runtime.CompilerServices;

public static class Mateless
{
'''
TAIL='''
    // ==== 15. The rest of the interface ====

    /// <summary>Reads a FEN. Throws FormatException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
    /// "pieces", "promo", "captures" or "checks" (the last five only when strict).</summary>
    public static Position ReadFen(string fen, bool strict)
    {
        var text = new byte[fen.Length];
        for (int i = 0; i < text.Length; i++) text[i] = fen[i] < 128 ? (byte)fen[i] : (byte)1;
        var p = new Position();
        int why = ReadFenBytes(p, text, text.Length, strict);
        if (why != READ) throw new FormatException(FEN_ERRORS[why]);
        return p;
    }

    /// <summary>The memory of the searches: one for each thread, for any number of questions.</summary>
    public static Search NewSearch()
    {
        var s = new Search();
@STARTS@        return s;
    }

    /// <summary>Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    /// fiftyMoves and at threefold repetition with threefold; and at a dead position.</summary>
    public static Game NewGame(Position p, bool fiftyMoves, bool threefold)
    {
        var g = new Game { Search = NewSearch() };
        GameOpen(g, p, fiftyMoves, threefold);
        return g;
    }
}
'''
def build(full):
    l=CSharp(Unit(full)); l.level=1; body=l.run()
    starts=''.join(f'        SetStart(s.{x});\n' for x in (['Seen','Drawn','RuleSeen','RuleDead'] if full else ['Seen']))
    return HEAD%(', full version' if full else '')+body+TAIL.replace('@STARTS@',starts)
CSPROJ='''<Project Sdk="Microsoft.NET.Sdk">

  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net8.0</TargetFramework>
    <Nullable>enable</Nullable>
    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
  </PropertyGroup>

</Project>
'''
NUGET='''<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
  </packageSources>
</configuration>
'''
def make_lock(v):
    full=v=='lock-full'; l=CSharp(Unit(full,True)); l.level=1; b=l.run(); reads,rest=split_lock(b)[0],b[b.index('    // ==== 2.'):]
    write('csharp',v,'Lock.cs',''.join('// '+x+'\n' for x in about(full))+f'''using System;
using System.Numerics;
using System.Runtime.CompilerServices;
using System.Text;

namespace Mateless{".LockFull" if full else ""};

{outdent(reads,'    ')}
public static class Lock
{{
{rest.rstrip()}

    /// <summary>The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.</summary>
    public static Pieces FromFen(string fen)
    {{
        Span<byte> text = fen.Length <= 256 ? stackalloc byte[fen.Length] : new byte[fen.Length];
        Encoding.Latin1.GetBytes(fen, text);
        var p = new Pieces();
        ReadPieces(ref p, text, fen.Length);
        return p;
    }}
}}
''')
def make(v):
    write('csharp',v,'Mateless.cs',build(v=='full')); write('csharp',v,'Program.cs',test('Program.cs',v=='full'))
    write('csharp',v,'mateless.csproj',CSPROJ); write('csharp',v,'nuget.config',NUGET)
