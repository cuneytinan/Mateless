# C: the source's parts joined; what stands between /*<h>*/ and /*</h>*/ goes to mateless.h.
import re
from files import *
BOARD=('1_board.c','2_lock.c','3_search.c','4_game.c'); PARTS=('0_platform.c',*BOARD,'5_interface.c')
def pre(text, full):   # keeps one side of #if FULL, leaves the other directives
    out=[]; stack=[]
    for l in text.split('\n'):
        t=l.strip(); live=all(x[1] for x in stack)
        if t=='#if FULL': stack.append(('F',full)); continue
        if t.startswith('#if'):
            if live: out.append(l)
            stack.append(('O',True)); continue
        if t=='#else' and stack and stack[-1][0]=='F': stack[-1]=('F',not stack[-1][1]); continue
        if t=='#endif':
            k=stack.pop()
            if k[0]=='O' and all(x[1] for x in stack): out.append(l)
            continue
        if live: out.append(l)
    return '\n'.join(out)
CAN_FULL='''/* Can White (white = true) or Black never be mated from p, whatever legal moves are played? move_rule: 0, or the plies
   without a capture or a pawn move at which the game ends by itself (150 or 100). */
Proof cannot_be_mated(Search *s, const Position *p, bool white, int move_rule);'''
CAN_FAST='''/* Can White (white = true) or Black never be mated from p, whatever legal moves are played? */
Proof cannot_be_mated(Search *s, const Position *p, bool white);'''
def build(full, parts=PARTS):
    text=pre('\n'.join(open(SOURCE+f,encoding='utf-8').read() for f in parts), full)
    blocks=[b.strip('\n') for b in re.findall(r'/\*<h>\*/\n?(.*?)/\*</h>\*/\n?', text, re.S)]
    c=re.sub(r'/\*<h>\*/\n?.*?/\*</h>\*/\n?', '', text, flags=re.S)
    c=re.sub(r'\n{3,}', '\n\n', c).strip('\n')+'\n'
    late=[b for b in blocks if 'How a game stands' in b or 'MAX_HISTORY' in b]; early=[b for b in blocks if b not in late]
    h=open(SOURCE+'mateless.h',encoding='utf-8').read()
    for k,v in (('@FULL@',', full version' if full else ''),('@EARLY@','\n\n'.join(early)),('@LATE@','\n\n'.join(late)),('@CAN@',CAN_FULL if full else CAN_FAST)): h=h.replace(k,v)
    top='/* Mateless\'s arbiter%s, in C99 on the standard library only. See mateless.h and ../README.md.\n   Bitboards, magic bitboards, moves made and taken back in place. */\n'%(', full version' if full else '')
    return top+c, h
def make(v):
    full=v=='full'; c,h=build(full); write('c',v,'mateless.c',c); write('c',v,'mateless.h',h)
    t=open(TOOL+'/tests/test.c',encoding='utf-8').read()
    write('c',v,'test.c',t.replace('@RULE@','''        const char *rule = strchr(f[1], ' ');   /* "strict 150": asked under the 75-move rule */
        int move_rule = rule ? atoi(rule) : 0;
''' if full else '').replace('@ARG@',', move_rule' if full else ''))
