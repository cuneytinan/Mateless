# Where everything is, and how a file is written.
import os, re, shutil, subprocess
HERE=os.path.dirname(os.path.abspath(__file__))
TOOL=os.path.dirname(HERE); ROOT=os.path.dirname(os.path.dirname(TOOL))
SOURCE=TOOL+'/source/'
OUT={'fast':ROOT+'/arbiter/','full':ROOT+'/arbiter-full/'}      # build.py --check writes elsewhere
VERSIONS=('fast','full')
def write(language,version,name,text):
    path=OUT[version]+language+'/'+name; os.makedirs(os.path.dirname(path),exist_ok=True)
    open(path,'w',encoding='utf-8').write(text); return path
def test(name,full,rule=', moveRule'):     # a test: the parts between @FULL@ and @END@ are the full version's
    t=open(TOOL+'/tests/'+name,encoding='utf-8').read()
    t=re.sub(r'@FULL@(.*?)@END@',(lambda m:m.group(1)) if full else '',t,flags=re.S)
    return t.replace('@RULE@',rule if full else '')
def format_(path,*command):                # by the language's own formatter
    if not shutil.which(command[0]): raise SystemExit('needs '+command[0]+', to format '+path)
    subprocess.run([*command,path],check=True,stdout=subprocess.DEVNULL)
