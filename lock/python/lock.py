"""Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns,
kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
"""

# ==== 1. What the lock detector reads ====

# What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
class Pieces:
    __slots__ = (
        'white_pawns', 'black_pawns', 'white_king', 'black_king', 'white_bishops', 'black_bishops', 'others',
        'en_passant'
    )

    def __init__(self):
        self.white_pawns = 0
        self.black_pawns = 0
        self.white_king = 0
        self.black_king = 0
        self.white_bishops = 0
        self.black_bishops = 0
        self.others = 0   # knights, rooks and queens of both sides
        self.en_passant = False   # the side to move can capture en passant


# ==== 2. Bitboards ====

ALL = 0xFFFFFFFFFFFFFFFF
FILE_A = 0x0101010101010101
FILE_H = 0x8080808080808080
RANK_1 = 255
RANK_8 = 0xFF00000000000000
DARK_SQUARES = 0xAA55AA55AA55AA55   # a1 is dark

# Every square of the set and its eight neighbours.
def zone(w):
    v = (w | (w << 8) | (w >> 8)) & ALL
    return v | ((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)


# ==== 3. The static tests: the sides that can never be mated ====

# The side asked about is the one that is to be proven unable to be mated (the flagged side); the
# other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
# these bits.
ASK_WHITE = 1
ASK_BLACK = 2
ASK_BOTH = 3

# The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
# bitboards, the side to move and the en passant square; it plays no move.

# What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
# squares where its king's second flight rule does not count (its twin bishops may stand there).
class Census:
    __slots__ = ('wp', 'bp', 'wk', 'bk', 'wb', 'bb', 'w_twin', 'b_twin')

    def __init__(self):
        self.wp = 0
        self.bp = 0
        self.wk = 0
        self.bk = 0
        self.wb = 0
        self.bb = 0
        self.w_twin = 0
        self.b_twin = 0


# What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
# and the squares that boxed men hold.
class Reach:
    __slots__ = ('w_cone', 'b_cone', 'w_king', 'b_king', 'w_bish', 'b_bish', 'boxed')

    def __init__(self):
        self.w_cone = 0
        self.b_cone = 0
        self.w_king = 0
        self.b_king = 0
        self.w_bish = 0
        self.b_bish = 0
        self.boxed = 0


# Every square reachable from g by steps north (south) through squares of p, in three shifts.
def fill_north(g, p):
    a = g | (p & (g << 8))
    q = p & (p << 8)
    b = a | (q & (a << 16))
    r = q & (q << 16)
    return b | (r & (b << 32))


def fill_south(g, p):
    a = g | (p & (g >> 8))
    q = p & (p >> 8)
    b = a | (q & (a >> 16))
    r = q & (q >> 16)
    return b | (r & (b >> 32))


# The king's reach from k through the squares of m.
def fill_king(k, m):
    not_a = m & 0xFEFEFEFEFEFEFEFE
    not_h = m & 0x7F7F7F7F7F7F7F7F
    last = 0
    w = k
    while w != last:
        v = (w | (w << 8) | (w >> 8)) & ALL
        last = w
        w |= (v & m) | ((v << 1) & not_a) | ((v >> 1) & not_h)
    return w


# The bishops' reach from b through the squares of m.
def fill_bishops(b, m):
    not_a = m & 0xFEFEFEFEFEFEFEFE
    not_h = m & 0x7F7F7F7F7F7F7F7F
    last = 0
    w = b
    while w != last:
        v = ((w << 8) | (w >> 8)) & ALL
        last = w
        w |= ((v << 1) & not_a) | ((v >> 1) & not_h)
    return w


# Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
# at most one; the king squares where it may not be used.
def twin_squares(b):
    dark = b & DARK_SQUARES
    light = b & 0x55AA55AA55AA55AA
    return (0x55AA55AA55AA55AA if (dark & (dark - 1)) != 0 else 0) | (DARK_SQUARES if (light & (light - 1)) != 0 else 0)


# The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
# ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
# where the mater's king can; twins: where the second flight rule does not count.
def net_catches(hits, king, bishops, cone, mater, boxed, twins):
    free = (cone | boxed | zone(mater) | hits) ^ ALL
    spare = free & ~bishops
    two = ((free << 8) | (free >> 8)) & (((free << 1) & 0xFEFEFEFEFEFEFEFE) | ((free >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~twins
    return (hits & king & ~((((spare << 1) & 0xFEFEFEFEFEFEFEFE) | ((spare >> 1) & 0x7F7F7F7F7F7F7F7F) | (spare << 8) | (spare >> 8) | two) & ALL)) != 0


# Of the sides in ask, those whose king the net can catch.
def net_leaks_to(c, s, ask):
    leaks = 0
    if (ask & ASK_WHITE) != 0:
        hits = (((t1 := ((s.b_bish << 8) | (s.b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t2 := s.b_cone >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F)
        if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin):
            leaks |= ASK_WHITE
    if (ask & ASK_BLACK) != 0:
        hits = (((t1 := ((s.w_bish << 8) | (s.w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t3 := (s.w_cone << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
        if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin):
            leaks |= ASK_BLACK
    return leaks


# One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
# -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
# structure leaks whichever side is asked about, otherwise the sets the net reads.
def lock_level(c, out):
    wp = c.wp
    bp = c.bp
    if (((t4 := fill_north(wp, (bp & ~c.wk) ^ ALL)) & RANK_8) | ((t5 := fill_south(bp, (wp & ~c.bk) ^ ALL)) & RANK_1) | (((((t4 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t4 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t5)) != 0:
        return False
    w_fixed = wp
    b_fixed = bp
    w_king = c.wk
    b_king = c.bk
    w_take = c.wk
    b_take = c.bk
    w_wall = ALL
    b_wall = ALL
    changed = True
    while changed:
        w_wall_before = w_wall
        b_wall_before = b_wall
        w_wall = wp & ~b_take
        b_wall = bp & ~w_take
        wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
        bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
        if w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed:
            break
        w = w_king
        b = b_king
        w_open = (wf | (((t6 := bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t6 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
        b_open = (bf | (((t7 := (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t7 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
        w = fill_king(w, w_open)
        b = fill_king(b, b_open)
        bt = (t8 := b_take | b) | (fill_south(t8 & ~b_wall, b_wall ^ ALL) >> 8)
        wt = ((t9 := w_take | w) | (fill_north(t9 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
        changed = wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or bt != b_take or wt != w_take
        w_fixed = wf
        b_fixed = bf
        w_king = w
        b_king = b
        w_take = wt
        b_take = bt
    w_cone = fill_north(wp, b_wall ^ ALL)
    b_cone = fill_south(bp, w_wall ^ ALL)
    w_bish = c.wb
    b_bish = c.bb
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0:
        return False
    if (w_bish | b_bish) != 0:
        open = (w_fixed | b_fixed) ^ ALL
        w_bish = fill_bishops(w_bish, open)
        b_bish = fill_bishops(b_bish, open)
        if ((((((t1 := ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 := ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0:
            return False   # a bishop meets a pawn's path
    out.w_cone = w_cone
    out.b_cone = b_cone
    out.w_king = w_king
    out.b_king = b_king
    out.w_bish = w_bish
    out.b_bish = b_bish
    out.boxed = 0
    return True


# Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
# bishops of one side on one colour.
def lock_census(c, ask):
    if (c.w_twin | c.b_twin) != 0:
        return 0
    s = Reach()
    if not lock_level(c, s):
        return 0
    return ask & ~net_leaks_to(c, s, ask)


# ==== 4. The answers ====

# No game reaches a board without both kings, or with the two side by side.
def kings_stand(p):
    if p.white_king == 0 or p.black_king == 0 or (p.white_king & (p.white_king - 1)) != 0 or (p.black_king & (p.black_king - 1)) != 0:
        return False
    return (zone(p.white_king) & p.black_king) == 0


# Of the sides in ask, those the lock proves.
def proven_sides(p, ask):
    if p.others != 0 or p.en_passant or not kings_stand(p):
        return 0
    c = Census()
    c.wp = p.white_pawns
    c.bp = p.black_pawns
    c.wk = p.white_king
    c.bk = p.black_king
    c.wb = p.white_bishops
    c.bb = p.black_bishops
    c.w_twin = twin_squares(c.wb)
    c.b_twin = twin_squares(c.bb)
    return lock_census(c, ask)


# Can White (white = true) or Black never be mated, by the lock detector?
def cannot_be_mated(p, white):
    return proven_sides(p, ASK_WHITE if white else ASK_BLACK) != 0


# Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
def never_mated(p):
    return proven_sides(p, ASK_BOTH)


# ==== 5. A FEN's pieces ====

# The first byte of the text's next field from i on: past what is left of this one, and the spaces.
def next_field(text, n, i):
    while i < n and text[i] != 32:
        i += 1
    while i < n and text[i] == 32:
        i += 1
    return i


# The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
# a pawn can capture onto it.
def read_fields(p, text, n, from_):
    white = from_ >= n or text[from_] != 98
    i = next_field(text, n, from_)
    i = next_field(text, n, i)
    if i + 1 >= n:
        return
    target_file = text[i] - 97
    target_rank = text[i + 1] - 49
    if target_file < 0 or target_file > 7 or target_rank < 0 or target_rank > 7:
        return
    target = (1 << (8 * target_rank + target_file)) & ALL
    p.en_passant = (((((t10 := target >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t10 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.white_pawns if white else ((((t11 := (target << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t11 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.black_pawns) != 0


class _Rows(dict):
    """One rank of a FEN as one number: 64 bits for each kind of man, its squares in the first eight."""
    __slots__ = ()

    def __missing__(self, row):
        men = file = 0
        for c in row:
            if '1' <= c <= '8':
                file += int(c)
            else:
                if file < 8:
                    men |= 1 << 64 * _KINDS.get(c, 6) + file
                file += 1
        if len(self) > 100000:
            self.clear()
        self[row] = men
        return men


_KINDS = {c: i for i, c in enumerate('PpKkBb')}
_ROWS = _Rows()


def from_fen(fen):
    """The pieces of a FEN. The en passant square counts only if a pawn can capture onto it."""
    board, _, fields = fen.partition(' ')
    men, shift = 0, 56
    for row in board.split('/'):
        if shift >= 0:
            men |= _ROWS[row] << shift
            shift -= 8
    p = Pieces()
    p.white_pawns = men & ALL
    p.black_pawns = men >> 64 & ALL
    p.white_king = men >> 128 & ALL
    p.black_king = men >> 192 & ALL
    p.white_bishops = men >> 256 & ALL
    p.black_bishops = men >> 320 & ALL
    p.others = men >> 384 & ALL
    start = fields[:6]
    if start == 'b - - ':
        return p
    if start != 'w - - ':
        text = fields.lstrip(' ').encode('latin-1', 'replace')
        read_fields(p, text, len(text), 0)
    return p
