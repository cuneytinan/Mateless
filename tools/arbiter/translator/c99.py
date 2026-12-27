# C: the source's parts joined; what stands between /*<h>*/ and /*</h>*/ goes to mateless.h.
import re
from files import *
from text import read, lock_text, BOARD
PARTS=('0_platform.c',*BOARD,'5_interface.c')
CAN_FULL='''/* Can White (white = true) or Black never be mated from p, whatever legal moves are played? move_rule: 0, or the plies
   without a capture or a pawn move at which the game ends by itself (150 or 100). */
Proof cannot_be_mated(Search *s, const Position *p, bool white, int move_rule);'''
CAN_FAST='''/* Can White (white = true) or Black never be mated from p, whatever legal moves are played? */
Proof cannot_be_mated(Search *s, const Position *p, bool white);'''
def build(full, parts=PARTS):
    text=read(parts, full)
    blocks=[b.strip('\n') for b in re.findall(r'/\*<h>\*/\n?(.*?)/\*</h>\*/\n?', text, re.S)]
    c=re.sub(r'/\*<h>\*/\n?.*?/\*</h>\*/\n?', '', text, flags=re.S)
    c=re.sub(r'\n{3,}', '\n\n', c).strip('\n')+'\n'
    late=[b for b in blocks if 'How a game stands' in b or 'MAX_HISTORY' in b]; early=[b for b in blocks if b not in late]
    h=open(SOURCE+'mateless.h',encoding='utf-8').read()
    for k,v in (('@FULL@',', full version' if full else ''),('@EARLY@','\n\n'.join(early)),('@LATE@','\n\n'.join(late)),('@CAN@',CAN_FULL if full else CAN_FAST)): h=h.replace(k,v)
    top='/* Mateless\'s arbiter%s, in C99 on the standard library only. See mateless.h and ../README.md.\n   Bitboards, magic bitboards, moves made and taken back in place. */\n'%(', full version' if full else '')
    return top+c, h
LOCK_H='''/* Mateless's lock detector@FULL@. See lock.c and ../README.md.
   Squares: a1 = 0, b1 = 1, ..., h8 = 63. A set of squares (a bitboard) is a uint64_t. */
#ifndef MATELESS_LOCK_@GUARD@H
#define MATELESS_LOCK_@GUARD@H

#include <stdbool.h>
#include <stdint.h>

@STRUCT@

/* The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
Pieces lock_from_fen(const char *fen);

@FUNCTIONS@

#endif
'''
LOCK_C='''/* Mateless's lock detector@FULL@, in C99: which side can never be mated, whatever legal moves are played, because the
   pawns, kings and bishops are locked. See lock.h and ../README.md. */
#include <string.h>
#include "lock.h"

typedef uint64_t U64;
typedef uint8_t U8;
#define INLINE static inline

'''
FROM_FEN='''
Pieces lock_from_fen(const char *fen) {
    Pieces p;
    memset(&p, 0, sizeof p);
    read_pieces(&p, (const U8 *)fen, (int)strlen(fen));
    return p;
}
'''
def build_lock(full):
    text=lock_text(full); public=[f for f in ('cannot_be_mated','never_mated','locked','stalemated_flagged')]
    platform=read(('0_platform.c',),full); used=[n for n in ('lsb','count') if re.search(r'\b'+n+r'\(',text)]
    text=re.sub(r'\b('+'|'.join(public)+r')\(',r'lock_\1(',text)
    blocks=[b.strip('\n') for b in re.findall(r'/\*<h>\*/\n?(.*?)/\*</h>\*/\n?',text,re.S)]
    struct=blocks[0]; heads='\n\n'.join(re.sub(r'\) \{.*\}$',');',b,flags=re.M) for b in blocks[1:])
    c=re.sub(r'/\* ==== 1\. .*?/\*</h>\*/\n+','',text,count=1,flags=re.S); c=re.sub(r'/\*</?h>\*/\n','',c)
    n=1 if used else 0
    c=re.sub(r'==== (\d+)\.',lambda m:f'==== {int(m.group(1))-1+n}.',c)
    top=''
    if used:
        a=platform.index('#if defined(__GNUC__)\nINLINE int lsb'); b=platform.index('#if defined(__GNUC__) && (defined(__POPCNT__)'); e=platform.index('INLINE U64 multiply')
        top='/* ==== 1. The lowest square of a set, and how many it has ==== */\n\n'+platform[a:b]+platform[b:e]+'\n'
    put=lambda s:s.replace('@FULL@',', full version' if full else '').replace('@GUARD@','FULL_' if full else '').replace('@STRUCT@',column(struct.replace('U64','uint64_t'))).replace('@FUNCTIONS@',heads)
    return put(LOCK_C)+top+c+FROM_FEN, put(LOCK_H)
def column(t):                     # the comments of a record's fields, one under another
    cut=[re.match(r'(    \S.*?;) +(/\*.*)$',l) for l in t.split('\n')]; w=max((len(m[1]) for m in cut if m),default=0)
    return '\n'.join(m[1].ljust(w)+'   '+m[2] if m else l for m,l in zip(cut,t.split('\n')))
def make_lock(v):
    c,h=build_lock(v=='lock-full'); write('c',v,'lock.c',c); write('c',v,'lock.h',h)
def make(v):
    full=v=='full'; c,h=build(full); write('c',v,'mateless.c',c); write('c',v,'mateless.h',h)
    t=open(TOOL+'/tests/test.c',encoding='utf-8').read()
    write('c',v,'test.c',t.replace('@RULE@','''        const char *rule = strchr(f[1], ' ');   /* "strict 150": asked under the 75-move rule */
        int move_rule = rule ? atoi(rule) : 0;
''' if full else '').replace('@ARG@',', move_rule' if full else ''))
