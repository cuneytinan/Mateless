#!/usr/bin/env python3
"""Writes the arbiter in every language, arbiter/ (the fast version) and arbiter-full/ (the full one), the lock detector
alone, lock/ and lock-full/, and the lock detector inside the site's engines (src/lock-core.js, rust/src/lock_core.rs,
site/second/rust/src/lock_core.rs), from one source:

    python3 tools/arbiter/build.py [language ...]            writes them (needs pycparser; to format their files also
                                                             gofmt, zig and crystal)
    python3 tools/arbiter/build.py --check [language ...]    says which files are not what this would write

source/      the arbiter, in the part of C99 that every language can say: 1_board (the board, bitboards, magic
             bitboards, moves made and taken back, hashing), 2_lock (the lock detector), 3_search (the searches and the
             clock), 4_game (reading a FEN, a game), 6_lock_alone (what the lock detector alone has in their place);
             0_platform and 5_interface are C's own. #if FULL marks what only the full version has, #if LOCK what only
             the lock detector alone has (it does without the magic bitboards' tables), #if APART what is quicker
             where each step is interpreted.
translator/  text.py reads the parts, and for the lock detector alone or inside an engine keeps only what it uses;
             front.py reads the source into a typed tree; back.py writes it out, and each language says how it
             differs: where it has no 64-bit integers halves.py makes two halves of every set, where it has no
             loops functional.py makes functions of them.
tests/       each language's test of the arbiter; the lock detector's stand beside it."""
import filecmp, os, sys, tempfile
HERE=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,HERE+'/translator'); sys.dont_write_bytecode=True
MODULES={'c99':['c'],'cpp_go':['cpp','go'],'csharp':['csharp'],'crystal_pascal':['crystal','pascal'],'elixir':['elixir'],'haskell':['haskell'],
         'java':['java'],'javascript':['javascript','typescript'],'kotlin_scala':['kotlin','scala'],'ocaml':['ocaml'],'python':['python'],
         'ruby_php_lua':['ruby','php','lua'],'rust':['rust'],'swift_dart':['swift','dart'],'zig_nim':['zig','nim']}
def main(args):
    import files, javascript
    check='--check' in args; wanted=[a for a in args if a!='--check']; known=sum(MODULES.values(),[])
    for a in wanted:
        if a not in known: sys.exit('no such language: '+a+' ('+', '.join(sorted(known))+')')
    real=dict(files.OUT); tmp=tempfile.TemporaryDirectory(); count=stale=0
    if check:
        for v in files.OUT: files.OUT[v]=f'{tmp.name}/{v}/'
        files.ENGINE_ROOT[0]=tmp.name+'/engines/'
    def compare(path,other):
        nonlocal count,stale
        count+=1
        if not os.path.exists(other) or not filecmp.cmp(path,other,False): stale+=1; print(os.path.relpath(other,files.ROOT)+' is out of date: run python3 tools/arbiter/build.py')
    for name,languages in MODULES.items():
        if wanted and not set(wanted)&set(languages): continue
        for v in files.VERSIONS: __import__(name).make(v)
        for v in files.LOCKS: __import__(name).make_lock(v)
        if name in('javascript','rust'):
            for v in files.VERSIONS: __import__(name).make_engine(v)
        if not check: print(' '.join(languages)); continue
        for v in files.VERSIONS+files.LOCKS:
            for folder,_,names in os.walk(files.OUT[v]):
                for f in names:
                    path=os.path.join(folder,f); at=os.path.relpath(path,files.OUT[v])
                    if at.split('/')[0] in languages: compare(path,real[v]+at)
    if check:
        for folder,_,names in os.walk(files.ENGINE_ROOT[0]):
            for f in names: path=os.path.join(folder,f); compare(path,files.ROOT+'/'+os.path.relpath(path,files.ENGINE_ROOT[0]))
        if not wanted or 'javascript' in wanted:          # the full version's JavaScript engine is one file, with its lock detector inside
            count+=1; engine=open(files.ROOT+'/site/second/mateless.js',encoding='utf-8').read()
            if javascript.engine(True).replace('export const lockBoard','const lockBoard').strip() not in engine: stale+=1; print('site/second/mateless.js holds another lock detector than the source gives')
        print(f'{count} files, {stale} out of date'); return 1 if stale else 0
if __name__=='__main__': sys.exit(main(sys.argv[1:]))
