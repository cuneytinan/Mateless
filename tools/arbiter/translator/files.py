# Where everything is, and how a file is written.
import os, re, shutil, subprocess
HERE=os.path.dirname(os.path.abspath(__file__))
TOOL=os.path.dirname(HERE); ROOT=os.path.dirname(os.path.dirname(TOOL))
SOURCE=TOOL+'/source/'
OUT={'fast':ROOT+'/arbiter/','full':ROOT+'/arbiter-full/','lock':ROOT+'/lock/','lock-full':ROOT+'/lock-full/'}   # build.py --check writes elsewhere
VERSIONS=('fast','full')
LOCKS=('lock','lock-full')                 # the lock detector alone
def about(full,width=117):                 # its first lines, in every language
    import textwrap
    return textwrap.wrap("Mateless's lock detector"+(', full version' if full else '')+': which side can never be mated, whatever legal moves are played, because the pawns, '
        'kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.',width)
ENGINES={'fast':('src/lock-core.js','rust/src/lock_core.rs'),'full':('site/second/src/lock-core.js','site/second/rust/src/lock_core.rs')}   # the site's engines hold it too
ENGINE_ROOT=[ROOT+'/']
def write_engine(path,text):
    path=ENGINE_ROOT[0]+path; os.makedirs(os.path.dirname(path),exist_ok=True); open(path,'w',encoding='utf-8').write(text); return path
def write(language,version,name,text):
    path=OUT[version]+language+'/'+name; os.makedirs(os.path.dirname(path),exist_ok=True)
    open(path,'w',encoding='utf-8').write(text); return path
def split_lock(b,mark='//'):               # the lock detector in parts: what it reads | how it works | its answers | how it reads a FEN
    at=lambda pat,k=0:(lambda m:m.start() if m else 0)(re.compile(r'^ *'+re.escape(mark)+' '+pat,re.M).search(b,k))
    i=at(r'==== 2\.'); j=at(r'Can White \(white = true\)'); k=at('====',j)
    return [x.strip('\n')+'\n' for x in (b[:i],b[i:j],b[j:k],b[k:])]
def outdent(t,by): return re.sub(r'^'+by,'',t,flags=re.M)
def indent(t,by): return re.sub(r'^(?=.)',by,t,flags=re.M)
def test(name,full,rule=', moveRule'):     # a test: the parts between @FULL@ and @END@ are the full version's
    t=open(TOOL+'/tests/'+name,encoding='utf-8').read()
    t=re.sub(r'@FULL@(.*?)@END@',(lambda m:m.group(1)) if full else '',t,flags=re.S)
    return t.replace('@RULE@',rule if full else '')
def format_(path,*command):                # by the language's own formatter
    if not shutil.which(command[0]): raise SystemExit('needs '+command[0]+', to format '+path)
    subprocess.run([*command,path],check=True,stdout=subprocess.DEVNULL)
