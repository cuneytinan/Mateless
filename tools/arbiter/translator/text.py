# The source's text: the arbiter or the lock detector alone, the fast version or the full one.
import re
from files import SOURCE
BOARD=('1_board.c','2_lock.c','3_search.c','4_game.c'); LOCK=('1_board.c','2_lock.c','3_search.c','6_lock_alone.c')
ROOTS={False:('cannot_be_mated','never_mated','read_pieces'),True:('cannot_be_mated','never_mated','locked','stalemated_flagged','read_pieces')}
def pre(text, full, lock=False, apart=False):   # keeps one side of #if FULL, LOCK and APART, leaves the other directives
    side={'#if FULL':full,'#if LOCK':lock,'#if !LOCK':not lock,'#if APART':apart}; out=[]; stack=[]
    for l in text.split('\n'):
        t=l.strip(); live=all(x[1] for x in stack)
        if t in side: stack.append(('F',side[t])); continue
        if t.startswith('#if'):
            if live: out.append(l)
            stack.append(('O',True)); continue
        if t=='#else' and stack and stack[-1][0]=='F': stack[-1]=('F',not stack[-1][1]); continue
        if t=='#endif':
            k=stack.pop()
            if k[0]=='O' and all(x[1] for x in stack): out.append(l)
            continue
        if live: out.append(l)
    return macros('\n'.join(out))
def macros(text):                  # writes the #defines with arguments out where they are used
    known={}
    def define(m): known[m[1]]=([a.strip() for a in m[2].split(',')],re.sub(r' \\\n','\n',m[3])); return ''
    text=re.sub(r'^#define (\w+)\(([^)]*)\) \\\n((?:.*\\\n)*.*\n)',define,text,flags=re.M)
    def use(m):
        names,body=known[m[2]]; to=dict(zip(names,[a.strip() for a in m[3].split(',')])); body=re.sub(r'\w+',lambda w:to.get(w[0],w[0]),body)
        return ''.join(m[1]+l[4:]+'\n' for l in body.rstrip('\n').split('\n'))
    return re.sub(r'^( +)('+'|'.join(known)+r')\(([^)]*)\)\n',use,text,flags=re.M) if known else text
def read(parts, full, lock=False, apart=False):
    return pre('\n'.join(open(SOURCE+f,encoding='utf-8').read() for f in parts), full, lock, apart)
def lock_text(full, apart=False, board=True):  # the lock detector alone: only what its functions reach, its sections numbered
    from front import Unit              # anew; board: False where the language reads a FEN's men in a quicker way of its own
    text=read(LOCK,full,True,apart); return prune(text,Unit.of(text,full),[r if board or r!='read_pieces' else 'read_fields' for r in ROOTS[full]])
def engine_text(full):             # the lock detector for the site's engines: what lock_board reaches, on their own bitboards
    from front import Unit
    text=read(LOCK[:2],full,True); return prune(text,Unit.of(text,full),['lock_board'])
def prune(text,u,roots):
    from front import X,S,V,is_arr,is_struct
    seen=set(); funcs={f.name:f for f in u.funcs}; enums={n:d for k,d in u.order if k=='enum' for n,_,_ in d['items']}
    def ty(t):
        while is_arr(t): t=t[1]
        if is_struct(t): need(t[1])
    def walk(x):
        if isinstance(x,list): [walk(y) for y in x]
        elif isinstance(x,V):
            if x.kind=='global': need(x.name)
        elif isinstance(x,X):
            if x.op in('call','enum'): need(x.a[0])
            for y in x.a: walk(y)
        elif isinstance(x,S): [walk(y) for k,y in x.__dict__.items() if isinstance(y,(X,list))]
    def need(n):
        if n in seen: return
        seen.add(n)
        if n in funcs:
            f=funcs[n]; ty(f.ret); [ty(v.ty) for v in f.params+f.locals]; walk(f.body)
        elif n in u.struct: [ty(f['ty']) for f in u.struct[n]['fields']]
        elif n in u.scope0:
            for x in u.scope0[n].init if isinstance(u.scope0[n].init,list) else []:
                if isinstance(x,str): need(x)
    for r in roots: need(r)
    for k,d in u.order: assert not(getattr(d,'cut',False) and d.name in seen),d.name
    lines=text.split('\n'); kind={}            # line -> (last line, is it kept?)
    for k,d in u.order:
        line=(d.line if hasattr(d,'line') else d['line'])
        while k=='struct' and not lines[line-1].startswith(('typedef','struct')): line-=1
        names=[n for n,_,_ in d['items']] if k=='enum' else [d['name'] if k=='struct' else d.name]
        first=lines[line-1]; end=line
        if k=='func':
            if not first.rstrip().endswith('}'):
                while lines[end-1]!='}': end+=1
        elif k=='struct':
            while not re.match(r'(.*[^/])?\} ?\w*;',lines[end-1]): end+=1
        else:
            while ';' not in re.sub(r'/\*.*?\*/','',lines[end-1]): end+=1
        old=kind.get(line,(end,False)); kind[line]=(end,old[1] or any(n in seen for n in names))
    keep=[]; i=1; block=[]                     # the comments waiting for what follows them
    loose=[]                                   # [text of a comment that stands alone, does anything after it stay?]
    out=[]                                     # ('head'|'loose'|'text', lines)
    while i<=len(lines):
        l=lines[i-1]
        if i in kind:
            end,stay=kind[i]
            if stay: out.append(('text',block+lines[i-1:end]))
            block=[]; i=end+1; continue
        if l.startswith('/* ===='): out.append(('head',[l])); i+=1; continue
        if re.match(r'/\*</?h>\*/$',l):
            if block: out.append(('loose',block)); block=[]
            out.append(('mark',[l])); i+=1; continue
        if l.startswith('/*'):
            j=i
            while '*/' not in lines[j-1]: j+=1
            block+=lines[i-1:j]; i=j+1; continue
        assert not l.strip(),(i,l)
        if block: out.append(('loose',block)); block=[]
        out.append(('blank',[''])); i+=1
    res=[]; n=0
    for a,(k,ls) in enumerate(out):
        if k in('head','loose'):               # stays with something of its own behind it
            for kk,_ in out[a+1:]:
                if kk=='text': break
                if kk=='head' or (kk=='loose' and k=='loose'): kk=None; break
            else: kk=None
            if kk!='text': continue
        if k=='head': n+=1; ls=[re.sub(r'==== \d+\.',f'==== {n}.',ls[0])]
        res+=ls
    t=re.sub(r'/\*<h>\*/\n\s*/\*</h>\*/\n','','\n'.join(res))
    return re.sub(r'\n{3,}','\n\n',t).strip('\n')+'\n'
