"""Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.

Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in a dict filled
as it is needed. A set of squares is an int, bit 0 = a1.
"""

# ==== 1. Pieces, colours, squares ====

# A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
BLACK = 0
WHITE = 8
PAWN = 1
KING = 2
QUEEN = 3
KNIGHT = 4
ROOK = 5
BISHOP = 6
NO_SQUARE = -1
MAX_MOVES = 256

# A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
FLAG_CASTLE = 1
FLAG_EN_PASSANT = 2
FLAG_DOUBLE = 4
FLAG_PROMOTION = 8
PROMOTIONS = (QUEEN, ROOK, BISHOP, KNIGHT)

# ==== 2. Bitboards ====

ALL = 0xFFFFFFFFFFFFFFFF
FILE_A = 0x0101010101010101
FILE_H = 0x8080808080808080
FILE_AB = 0x0303030303030303
FILE_GH = 0xC0C0C0C0C0C0C0C0
RANK_1 = 255
RANK_3 = 0x0000000000FF0000
RANK_6 = 0x0000FF0000000000
RANK_8 = 0xFF00000000000000
DARK_SQUARES = 0xAA55AA55AA55AA55   # a1 is dark

# Every square of the set and its eight neighbours.
def zone(w):
    v = (w | (w << 8) | (w >> 8)) & ALL
    return v | ((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)


# The tables, filled once by build_tables.

# Magic numbers, found once by random search; building the tables checks every one of them.

# The squares from sq on in one direction, up to and with the first one of occ.

# The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.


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
BITS_IN = bytes(i.bit_count() for i in range(512))


class PositionSet(dict):
    """A set of positions, each with a small tag."""


def set_start(s):
    pass


set_clear = dict.clear


def set_has(s, k, at):
    return k[at] in s


def set_put(s, k, at, tag):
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


# ==== 3. The position ====

class Position:
    __slots__ = ('bb', 'side', 'en_passant', 'halfmove', 'castling', 'board', 'rights_at', 'castling_rook')

    def __init__(self):
        self.bb = [0] * 16   # the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
        self.side = 0   # the side to move
        self.en_passant = 0   # the en passant square, only while a legal capture onto it exists
        self.halfmove = 0   # plies since the last capture or pawn move
        self.castling = 0   # rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
        self.board = bytearray(64)   # the man on each square
        self.rights_at = bytearray(64)   # the rights lost when a man leaves or lands on a square
        self.castling_rook = bytearray(4)   # the square of each right's rook


def copy_position(to, from_):
    to.side = from_.side
    to.en_passant = from_.en_passant
    to.halfmove = from_.halfmove
    to.castling = from_.castling
    for i in range(16):
        to.bb[i] = from_.bb[i]
    for i in range(64):
        to.board[i] = from_.board[i]
    for i in range(64):
        to.rights_at[i] = from_.rights_at[i]
    for i in range(4):
        to.castling_rook[i] = from_.castling_rook[i]


# ==== 4. Attacks ====

# Does colour `by` attack sq, with the board occupied as occ?
def attacked_by(p, sq, by, occ):
    pawn = BLACK_PAWN_FROM[sq] if by == WHITE else WHITE_PAWN_FROM[sq]
    if (pawn & p.bb[by | PAWN]) != 0:
        return True
    if (KNIGHT_FROM[sq] & p.bb[by | KNIGHT]) != 0:
        return True
    if (KING_FROM[sq] & p.bb[by | KING]) != 0:
        return True
    queens = p.bb[by | QUEEN]
    rooks = p.bb[by | ROOK] | queens
    bishops = p.bb[by | BISHOP] | queens
    if (ROOK_OPEN[sq] & rooks) != 0 and (ROOK_FROM[sq][occ & ROOK_MASK[sq]] & rooks) != 0:
        return True
    return (BISHOP_OPEN[sq] & bishops) != 0 and (BISHOP_FROM[sq][occ & BISHOP_MASK[sq]] & bishops) != 0


# Is the side to move in check?
def in_check(p):
    return attacked_by(p, lsb(p.bb[p.side | KING]), p.side ^ WHITE, p.bb[WHITE] | p.bb[BLACK])


# Every square colour `by` attacks, or defends, with the board occupied as occ.
def attacks_of(bb, by, occ):
    a = ((((t2 := (bb[by | PAWN] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if by == WHITE else (((t3 := bb[by | PAWN] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) | KING_FROM[lsb(bb[by | KING])]
    n = bb[by | KNIGHT]
    if n != 0:
        one = ((n << 1) & 0xFEFEFEFEFEFEFEFE) | ((n >> 1) & 0x7F7F7F7F7F7F7F7F)
        two = ((n << 2) & 0xFCFCFCFCFCFCFCFC) | ((n >> 2) & 0x3F3F3F3F3F3F3F3F)
        a |= ((one << 16) | (one >> 16) | (two << 8) | (two >> 8)) & ALL
    r = bb[by | ROOK] | bb[by | QUEEN]
    while r:
        a |= ROOK_FROM[((r & -r).bit_length() - 1)][occ & ROOK_MASK[((r & -r).bit_length() - 1)]]
        r &= r - 1
    b = bb[by | BISHOP] | bb[by | QUEEN]
    while b:
        a |= BISHOP_FROM[((b & -b).bit_length() - 1)][occ & BISHOP_MASK[((b & -b).bit_length() - 1)]]
        b &= b - 1
    return a


# Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
def en_passant_legal(p, from_, to):
    us = p.side
    them = us ^ WHITE
    king = lsb(p.bb[us | KING])
    captured = (1 << (to ^ 8)) & ALL
    occ = (((p.bb[WHITE] | p.bb[BLACK]) & ~((1 << from_) & ALL) & ~captured) | (1 << to)) & ALL
    pawn = WHITE_PAWN_FROM[king] if us == WHITE else BLACK_PAWN_FROM[king]
    if (pawn & p.bb[them | PAWN] & ~captured) != 0:
        return False
    if (KNIGHT_FROM[king] & p.bb[them | KNIGHT]) != 0:
        return False
    queens = p.bb[them | QUEEN]
    if (ROOK_FROM[king][occ & ROOK_MASK[king]] & (p.bb[them | ROOK] | queens)) != 0:
        return False
    return (BISHOP_FROM[king][occ & BISHOP_MASK[king]] & (p.bb[them | BISHOP] | queens)) == 0


# Can a pawn of the side to move legally capture onto sq en passant?
def can_capture_en_passant(p, sq):
    w = (BLACK_PAWN_FROM[sq] if p.side == WHITE else WHITE_PAWN_FROM[sq]) & p.bb[p.side | PAWN]
    while w:
        if en_passant_legal(p, ((w & -w).bit_length() - 1), sq):
            return True
        w &= w - 1
    return False


# ==== 5. Legal moves ====

# What the moves of a position have in common: the king to move, how many men check it (2: two or
# more), the squares that answer a check (all of them when there is none), and the pinned men.
class Context:
    __slots__ = ('king', 'checks', 'evade', 'pinned')

    def __init__(self):
        self.king = 0
        self.checks = 0
        self.evade = 0
        self.pinned = 0


def look(p, c):
    us = p.side
    them = us ^ WHITE
    king = lsb(p.bb[us | KING])
    occ = p.bb[WHITE] | p.bb[BLACK]
    queens = p.bb[them | QUEEN]
    rooks = p.bb[them | ROOK] | queens
    bishops = p.bb[them | BISHOP] | queens
    pawn = WHITE_PAWN_FROM[king] if us == WHITE else BLACK_PAWN_FROM[king]
    check = (KNIGHT_FROM[king] & p.bb[them | KNIGHT]) | (pawn & p.bb[them | PAWN])
    pinned = 0
    snipers = (ROOK_OPEN[king] & rooks) | (BISHOP_OPEN[king] & bishops)
    while snipers:   # sliders on a line with the king: a check, or a pin when one man stands between
        s = ((snipers & -snipers).bit_length() - 1)
        on_line = BETWEEN[(king << 6) | s] & occ
        snipers &= snipers - 1
        if on_line == 0:
            check |= (1 << s) & ALL
        elif not ((on_line & (on_line - 1)) != 0):
            pinned |= on_line & p.bb[us]
    c.king = king
    c.pinned = pinned
    c.checks = 0 if check == 0 else 2 if (check & (check - 1)) != 0 else 1
    c.evade = ALL if check == 0 else 0 if (check & (check - 1)) != 0 else BETWEEN[(king << 6) | ((check & -check).bit_length() - 1)] | check


# Is the way free for the king on `king` to castle with its rook on `rook`?
def castling_open(occ, king, rook):
    rank = king & 56
    king_to = rank | (6 if rook > king else 2)
    rook_to = rank | (5 if rook > king else 3)
    way = (BETWEEN[(king << 6) | king_to] | BETWEEN[(rook << 6) | rook_to] | (1 << king_to) | (1 << rook_to)) & ALL
    return (way & occ & ~((1 << king) & ALL) & ~((1 << rook) & ALL)) == 0


# And safe? attacks: what the other side attacks, the king off the board; it gives no check.
def castling_safe(p, king, rook, attacks):
    them = p.side ^ WHITE
    rank = king & 56
    king_to = rank | (6 if rook > king else 2)
    rook_to = rank | (5 if rook > king else 3)
    if ((BETWEEN[(king << 6) | king_to] | (1 << king_to)) & attacks) != 0:
        return False
    # the rook may have stood in a rook's way
    after = (((p.bb[WHITE] | p.bb[BLACK]) & ~((1 << king) & ALL) & ~((1 << rook) & ALL)) | (1 << king_to) | (1 << rook_to)) & ALL
    return (ROOK_FROM[king_to][after & ROOK_MASK[king_to]] & (p.bb[them | ROOK] | p.bb[them | QUEEN])) == 0


# The legal targets of the king of the side to move: its steps and its castlings.
def king_targets(p, c):
    us = p.side
    king = c.king
    occ = p.bb[WHITE] | p.bb[BLACK]
    targets = KING_FROM[king] & ~p.bb[us]
    castles = 0
    if p.castling != 0 and c.checks == 0:
        first = 0 if us == WHITE else 2
        for i in range(first, first + 2):
            if ((p.castling >> i) & 1) != 0 and castling_open(occ, king, p.castling_rook[i]):
                castles |= (1 << p.castling_rook[i]) & ALL
    if (targets | castles) == 0:
        return 0
    attacks = attacks_of(p.bb, us ^ WHITE, occ & ~((1 << king) & ALL))
    targets &= ~attacks
    while castles:
        rook = ((castles & -castles).bit_length() - 1)
        castles &= castles - 1
        if castling_safe(p, king, rook, attacks):
            targets |= (1 << rook) & ALL
    return targets


# The legal targets of the man on from, a man of the side to move.
def targets_of(p, from_, c):
    kind = p.board[from_] & 7
    us = p.side
    if kind == KING:
        return king_targets(p, c)
    allowed = c.evade
    if (c.pinned & (1 << from_)) != 0:
        allowed &= LINE_OF[(c.king << 6) | from_]
    if kind == PAWN:
        white = us == WHITE
        empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
        one = (((1 << from_) << 8) & ALL if white else ((1 << from_) & ALL) >> 8) & empty
        two = (((one & (RANK_3 if white else RANK_6)) << 8) & ALL if white else (one & (RANK_3 if white else RANK_6)) >> 8) & empty
        hits = WHITE_PAWN_FROM[from_] if white else BLACK_PAWN_FROM[from_]
        targets = (one | two | (hits & p.bb[us ^ WHITE])) & allowed
        if p.en_passant != NO_SQUARE and (hits & (1 << p.en_passant)) != 0 and en_passant_legal(p, from_, p.en_passant):
            targets |= (1 << p.en_passant) & ALL
        return targets
    allowed &= ~p.bb[us]
    if kind == KNIGHT:
        return KNIGHT_FROM[from_] & allowed
    if kind == BISHOP:
        return BISHOP_FROM[from_][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[from_]] & allowed
    if kind == ROOK:
        return ROOK_FROM[from_][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[from_]] & allowed
    return (ROOK_FROM[from_][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[from_]] | BISHOP_FROM[from_][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[from_]]) & allowed


# The flags of the move from -> to of a man of this kind.
def flags_of(p, kind, from_, to):
    if kind == PAWN:
        if to == p.en_passant:
            return FLAG_EN_PASSANT
        if to == from_ + 16 or from_ == to + 16:
            return FLAG_DOUBLE
        return FLAG_PROMOTION if to < 8 or to > 55 else 0
    if kind == KING and (p.bb[p.side] & (1 << to)) != 0:
        return FLAG_CASTLE
    return 0


# The pawns of the side to move that no move is left to, pins and checks aside.
def stuck_pawns(p):
    if p.en_passant != NO_SQUARE:
        return 0
    empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
    enemies = p.bb[p.side ^ WHITE]
    free = (empty >> 8) | (((t6 := enemies >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t6 >> 1) & 0x7F7F7F7F7F7F7F7F) if p.side == WHITE else ((empty << 8) | (((t7 := (enemies << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t7 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ALL
    return p.bb[p.side | PAWN] & ~free


# Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
# promotion once), and returns how many they are.
def write_moves(p, out, at):
    c = Context()
    look(p, c)
    n = at
    own = p.bb[p.side] & ~stuck_pawns(p)
    while own:
        from_ = ((own & -own).bit_length() - 1)
        kind = p.board[from_] & 7
        targets = targets_of(p, from_, c)
        own &= own - 1
        while targets:
            to = ((targets & -targets).bit_length() - 1)
            targets &= targets - 1
            out[n] = from_ | (to << 6) | (flags_of(p, kind, from_, to) << 12)
            n += 1
    return n - at


# The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
def legal_moves(p, out):
    return write_moves(p, out, 0)


# How many legal moves there are, each promotion counted.
def count_moves(p):
    c = Context()
    look(p, c)
    n = 0
    own = p.bb[p.side]
    pawns = p.bb[p.side | PAWN] & ~c.pinned
    if p.en_passant == NO_SQUARE:   # the pawns that are not pinned, all at once
        white = p.side == WHITE
        empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
        enemies = p.bb[p.side ^ WHITE]
        last = RANK_8 if white else RANK_1
        one = ((pawns << 8) & ALL if white else pawns >> 8) & empty
        two = (((one & (RANK_3 if white else RANK_6)) << 8) & ALL if white else (one & (RANK_3 if white else RANK_6)) >> 8) & empty & c.evade
        up = (pawns << 8) & ALL if white else pawns >> 8
        left = (up >> 1) & 0x7F7F7F7F7F7F7F7F & enemies & c.evade
        right = (up << 1) & 0xFEFEFEFEFEFEFEFE & enemies & c.evade
        one &= c.evade
        n = one.bit_count() + two.bit_count() + left.bit_count() + right.bit_count()
        if ((one | left | right) & last) != 0:
            n += 3 * ((one & last).bit_count() + (left & last).bit_count() + (right & last).bit_count())
        own &= ~pawns
    while own:
        from_ = ((own & -own).bit_length() - 1)
        targets = targets_of(p, from_, c)
        own &= own - 1
        n += targets.bit_count()
        if (p.board[from_] & 7) == PAWN:
            n += 3 * (targets & (RANK_1 | RANK_8)).bit_count()
    return n


# How the side to move stands: PLAYING while it has a legal move.
PLAYING = 0
STALEMATED = 1
MATED = 2
def standing(p):
    c = Context()
    look(p, c)
    us = p.side
    own = p.bb[us]
    occ = p.bb[WHITE] | p.bb[BLACK]
    if c.checks == 0:   # out of check, any move of a man that is not pinned will do: no attack map needed
        free = c.pinned ^ ALL
        pawns = p.bb[us | PAWN] & free
        if (((pawns << 8) & ALL if us == WHITE else pawns >> 8) & ~occ & ALL) != 0:
            return PLAYING
        w = p.bb[us | KNIGHT] & free
        while w:
            if (KNIGHT_FROM[((w & -w).bit_length() - 1)] & ~own) != 0:
                return PLAYING
            w &= w - 1
        w = (p.bb[us | BISHOP] | p.bb[us | QUEEN]) & free
        while w:
            if (BISHOP_FROM[((w & -w).bit_length() - 1)][occ & BISHOP_MASK[((w & -w).bit_length() - 1)]] & ~own) != 0:
                return PLAYING
            w &= w - 1
        w = (p.bb[us | ROOK] | p.bb[us | QUEEN]) & free
        while w:
            if (ROOK_FROM[((w & -w).bit_length() - 1)][occ & ROOK_MASK[((w & -w).bit_length() - 1)]] & ~own) != 0:
                return PLAYING
            w &= w - 1
    if king_targets(p, c) != 0:
        return PLAYING
    if c.checks == 2 and p.en_passant == NO_SQUARE:
        return MATED
    rest = own & ~stuck_pawns(p) & ~((1 << c.king) & ALL)
    while rest:
        if targets_of(p, ((rest & -rest).bit_length() - 1), c) != 0:
            return PLAYING
        rest &= rest - 1
    return MATED if c.checks > 0 else STALEMATED


# ==== 6. Moves made and taken back ====

# Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
# unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
def make(p, move, promotion):
    from_ = move & 63
    to = (move >> 6) & 63
    flags = move >> 12
    us = p.side
    them = us ^ WHITE
    man = p.board[from_]
    captured = 0
    castling = p.castling
    halfmove = p.halfmove
    en_passant = p.en_passant
    f = (1 << from_) & ALL
    t = (1 << to) & ALL
    if (flags & FLAG_CASTLE) != 0:
        rook = us | ROOK
        rank = from_ & 56
        king_to = rank | (6 if to > from_ else 2)
        rook_to = rank | (5 if to > from_ else 3)
        p.bb[man] ^= (f ^ (1 << king_to)) & ALL
        p.bb[rook] ^= (t ^ (1 << rook_to)) & ALL
        p.bb[us] ^= (f ^ t ^ (1 << king_to) ^ (1 << rook_to)) & ALL
        p.board[from_] = 0
        p.board[to] = 0
        p.board[king_to] = man
        p.board[rook_to] = rook
        p.halfmove = halfmove + 1
    else:
        captured = p.board[to]
        if captured != 0:
            p.bb[captured] ^= t
            p.bb[them] ^= t
        elif (flags & FLAG_EN_PASSANT) != 0:
            p.bb[them | PAWN] ^= (1 << (to ^ 8)) & ALL
            p.bb[them] ^= (1 << (to ^ 8)) & ALL
            p.board[to ^ 8] = 0
        now = us | promotion if (flags & FLAG_PROMOTION) != 0 else man
        p.bb[man] ^= f
        p.bb[now] ^= t
        p.bb[us] ^= f | t
        p.board[from_] = 0
        p.board[to] = now
        p.halfmove = 0 if captured != 0 or (man & 7) == PAWN else halfmove + 1
    if castling != 0:
        p.castling = castling & ~(p.rights_at[from_] | p.rights_at[to])
    p.side = them
    p.en_passant = NO_SQUARE
    if (flags & FLAG_DOUBLE) != 0 and can_capture_en_passant(p, (from_ + to) >> 1):
        p.en_passant = (from_ + to) >> 1
    return (move | (man << 16) | (captured << 20) | (castling << 24) | ((en_passant + 1) << 28) | (halfmove << 35)) & ALL


# Takes back a move, from what make returned.
def unmake(p, undo):
    low = undo & 0x000000000FFFFFFF
    from_ = low & 63
    to = (low >> 6) & 63
    flags = (low >> 12) & 15
    man = (low >> 16) & 15
    captured = (low >> 20) & 15
    them = p.side
    us = them ^ WHITE
    f = (1 << from_) & ALL
    t = (1 << to) & ALL
    if (flags & FLAG_CASTLE) != 0:
        rook = us | ROOK
        rank = from_ & 56
        king_to = rank | (6 if to > from_ else 2)
        rook_to = rank | (5 if to > from_ else 3)
        p.bb[man] ^= (f ^ (1 << king_to)) & ALL
        p.bb[rook] ^= (t ^ (1 << rook_to)) & ALL
        p.bb[us] ^= (f ^ t ^ (1 << king_to) ^ (1 << rook_to)) & ALL
        p.board[king_to] = 0
        p.board[rook_to] = 0
        p.board[from_] = man
        p.board[to] = rook
    else:
        p.bb[p.board[to]] ^= t
        p.bb[man] ^= f
        p.bb[us] ^= f | t
        p.board[from_] = man
        p.board[to] = captured
        if captured != 0:
            p.bb[captured] ^= t
            p.bb[them] ^= t
        elif (flags & FLAG_EN_PASSANT) != 0:
            p.bb[them | PAWN] ^= (1 << (to ^ 8)) & ALL
            p.bb[them] ^= (1 << (to ^ 8)) & ALL
            p.board[to ^ 8] = them | PAWN
    p.side = us
    p.castling = (low >> 24) & 15
    p.en_passant = ((undo >> 28) & 127) - 1
    p.halfmove = undo >> 35


# The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
def lines_of(p, depth, moves, at):
    if depth == 1:
        return count_moves(p)
    n = write_moves(p, moves, at)
    lines = 0
    for i in range(at, at + n):
        choices = 4 if ((moves[i] >> 12) & FLAG_PROMOTION) != 0 else 1
        for c in range(choices):
            undo = make(p, moves[i], PROMOTIONS[c])
            lines += lines_of(p, depth - 1, moves, at + MAX_MOVES)
            unmake(p, undo)
    return lines


def perft(p, depth):
    if depth <= 0:
        return 1
    moves = [0] * (MAX_MOVES * depth)
    lines = lines_of(p, depth, moves, 0)
    return lines


# ==== 7. The code of a position, and sets of positions ====

# The exact code of a position, four words: three bit planes of the kinds and one of the white men.
# The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
# and with Black to move the last word is turned over. Equal codes are equal positions.
WORDS = 4

# A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
# a new generation. A slot is generation << 16 | tag and the four words of the code.
SLOT = 5
FIRST_BITS = 8

# Where in a table of 1 << bits slots the search for a code begins.

# The slot of the code k[at..]: its own, or the free one where it goes.

# Twice the slots: the positions move into the other table, under a new generation.

# The tag of the code, or -1 when it is not in the set; then it is added with `tag`.

# A new tag for a code of the set.

# ==== 8. The static tests: the sides that can never be mated ====

# The side asked about is the one that is to be proven unable to be mated (the flagged side); the
# other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
# these bits.
ASK_WHITE = 1
ASK_BLACK = 2
ASK_BOTH = 3

# The material test: has the mater of `flagged` too little material to mate at all?
def material_test(p, flagged):
    mater = flagged ^ WHITE
    if (p.bb[mater | ROOK] | p.bb[mater | QUEEN]) != 0:
        return False
    knights = p.bb[mater | KNIGHT]
    bishops = p.bb[mater | BISHOP]
    if (knights | bishops) == 0:
        return p.bb[mater | PAWN] == 0
    if (p.bb[WHITE | PAWN] | p.bb[BLACK | PAWN]) != 0:
        return False
    own_knights = p.bb[flagged | KNIGHT]
    own_bishops = p.bb[flagged | BISHOP]
    if knights != 0:
        return bishops == 0 and not ((knights & (knights - 1)) != 0) and (own_knights | own_bishops | p.bb[flagged | ROOK]) == 0
    dark = (bishops & DARK_SQUARES) != 0
    light = (bishops & 0x55AA55AA55AA55AA) != 0
    if dark and light:
        return False
    return (own_knights | (own_bishops & (0x55AA55AA55AA55AA if dark else DARK_SQUARES))) == 0


# The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
# bitboards, the side to move and the en passant square; it plays no move.

# What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
# squares where its king's second flight rule does not count (its twin bishops may stand there).
class Census:
    __slots__ = ('wp', 'bp', 'wk', 'bk', 'wb', 'bb', 'w_twin', 'b_twin', 'side')

    def __init__(self):
        self.wp = 0
        self.bp = 0
        self.wk = 0
        self.bk = 0
        self.wb = 0
        self.bb = 0
        self.w_twin = 0
        self.b_twin = 0
        self.side = 0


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


def take_census(b, side, c):
    c.side = side
    c.wp = b[WHITE | PAWN]
    c.bp = b[BLACK | PAWN]
    c.wk = b[WHITE | KING]
    c.bk = b[BLACK | KING]
    c.wb = b[WHITE | BISHOP]
    c.bb = b[BLACK | BISHOP]
    c.w_twin = twin_squares(c.wb)
    c.b_twin = twin_squares(c.bb)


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
        hits = (((t1 := ((s.b_bish << 8) | (s.b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t8 := s.b_cone >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t8 >> 1) & 0x7F7F7F7F7F7F7F7F)
        if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin):
            leaks |= ASK_WHITE
    if (ask & ASK_BLACK) != 0:
        hits = (((t1 := ((s.w_bish << 8) | (s.w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t9 := (s.w_cone << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t9 >> 1) & 0x7F7F7F7F7F7F7F7F)
        if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin):
            leaks |= ASK_BLACK
    return leaks


# The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
# square (0: none), and the level fails if it can move after all.
def stalemate_guard(taken, reach, shut, enemy_king, enemy_bishops, block):
    guard = 0
    while taken:
        sq = ((taken & -taken).bit_length() - 1)
        pawn = (1 << sq) & ALL
        near = KING_FROM[sq]
        from_ = near & enemy_king
        kings = reach & ~(near | pawn)
        closed = shut | near | pawn
        held = True
        taken &= taken - 1
        while kings != 0 and held:
            k = ((kings & -kings).bit_length() - 1)
            kings &= kings - 1
            if (KING_FROM[k] & ~closed) != 0:
                held = False
            elif enemy_bishops and (BISHOP_FROM[k][(block | pawn) & BISHOP_MASK[k]] & from_) != 0:
                held = False
        if held:
            guard |= pawn
    return guard


# The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
# squares it can step to: those, or its own square when the rule does not apply (no step at all, a
# pawn that can take the checking one, a bishop on the board).
def check_seed(c):
    white = c.side == WHITE
    king = c.wk if white else c.bk
    enemy = c.bk if white else c.wk
    own = c.wp if white else c.bp
    pawns = c.bp if white else c.wp
    if (c.wb | c.bb) != 0:
        return king
    checking = ((((t2 := (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & pawns
    if checking == 0:
        return king
    steps = KING_FROM[((king & -king).bit_length() - 1)] & ~own & ~((((t2 := (pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if not white else (((t3 := pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~KING_FROM[((enemy & -enemy).bit_length() - 1)]
    if steps == 0 or (((((t2 := (checking << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if not white else (((t3 := checking >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & own) != 0:
        return king
    return steps


# One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
# -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
# structure leaks whichever side is asked about, otherwise the sets the net reads.
def lock_level(c, frozen, out):
    wp = c.wp
    bp = c.bp
    wk = c.wk
    bk = c.bk
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    if (((t10 := fill_north(wp, ((bp & ~wk) | frozen) ^ ALL)) & RANK_8) | ((t11 := fill_south(bp, ((wp & ~bk) | frozen) ^ ALL)) & RANK_1) | (((((t10 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t10 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t11)) != 0:
        return False
    near_white = zone(wk) if white_frozen else 0
    near_black = zone(bk) if black_frozen else 0
    w_seed = check_seed(c) if frozen == 0 and c.side == WHITE else wk
    b_seed = check_seed(c) if frozen == 0 and c.side == BLACK else bk
    w_fixed = wp
    b_fixed = bp
    w_king = w_seed
    b_king = b_seed
    w_take = w_seed
    b_take = b_seed
    w_wall = ALL
    b_wall = ALL
    w_guard = ALL
    b_guard = ALL
    changed = True
    while changed:
        w_wall_before = w_wall
        b_wall_before = b_wall
        w_wall = (wp & ~(b_take & ~w_guard)) | frozen
        b_wall = (bp & ~(w_take & ~b_guard)) | frozen
        wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
        bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
        if w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed:
            break
        b_hits = (((t12 := bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t12 >> 1) & 0x7F7F7F7F7F7F7F7F)
        w_hits = (((t13 := (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t13 >> 1) & 0x7F7F7F7F7F7F7F7F)
        w = w_king
        b = b_king
        w_open = (wf | b_hits | near_black) ^ ALL
        b_open = (bf | w_hits | near_white) ^ ALL
        w = fill_king(w, w_open)
        b = fill_king(b, b_open)
        if (white_frozen and w != wk) or (black_frozen and b != bk):
            return False   # the frozen king can move
        bt = (t14 := b_take | b) | (fill_south(t14 & ~b_wall, b_wall ^ ALL) >> 8)
        wt = ((t15 := w_take | w) | (fill_north(t15 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
        block = wf | bf
        w_taken = wp & bt & wf
        b_taken = bp & wt & bf
        wg = 0
        bg = 0
        if c.wb == 0 and w_taken != 0 and wp == wf:
            wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.bb != 0, block)
        if c.bb == 0 and b_taken != 0 and bp == bf:
            bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.wb != 0, block)
        changed = wg != w_guard or bg != b_guard or wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or bt != b_take or wt != w_take
        w_fixed = wf
        b_fixed = bf
        w_king = w
        b_king = b
        w_take = wt
        b_take = bt
        w_guard = wg
        b_guard = bg
    if (w_guard | b_guard) != 0:   # a king that takes a guarded pawn ends the game: its reach stops there
        w_open = (w_fixed | (((t16 := b_fixed >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t16 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black | (bp & b_guard)) ^ ALL
        b_open = (b_fixed | (((t17 := (w_fixed << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t17 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white | (wp & w_guard)) ^ ALL
        w_king = w_seed
        b_king = b_seed
        w_king = fill_king(w_king, w_open)
        b_king = fill_king(b_king, b_open)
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


# Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
# them: the reachable positions fall into three families by what the pair has done: A, neither has
# moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
# one does. With k pairs there are 3^k families, each started from the ones a step before it.
MAX_PAIRS = 3

# A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
# squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
class Family:
    __slots__ = (
        'wp', 'bp', 'wall', 'w_king', 'b_king', 'w_take', 'b_take', 'w_bish', 'b_bish', 'w_cone', 'b_cone',
        'w_fixed', 'b_fixed'
    )

    def __init__(self):
        self.wp = 0
        self.bp = 0
        self.wall = 0
        self.w_king = 0
        self.b_king = 0
        self.w_take = 0
        self.b_take = 0
        self.w_bish = 0
        self.b_bish = 0
        self.w_cone = 0
        self.b_cone = 0
        self.w_fixed = 0
        self.b_fixed = 0


# lock_level on a family, in place.
def family_level(c, g, frozen):
    wp = g.wp
    bp = g.bp
    wk = c.wk
    bk = c.bk
    wall = g.wall | frozen
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = zone(wk) if white_frozen else 0
    near_black = zone(bk) if black_frozen else 0
    if (((t18 := fill_north(wp, ((bp & ~g.w_take) | wall) ^ ALL)) & RANK_8) | ((t19 := fill_south(bp, ((wp & ~g.b_take) | wall) ^ ALL)) & RANK_1) | (((((t18 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t18 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t19)) != 0:
        return False
    w_fixed = wp
    b_fixed = bp
    w_king = g.w_king
    b_king = g.b_king
    w_take = g.w_take
    b_take = g.b_take
    w_wall = ALL
    b_wall = ALL
    changed = True
    while changed:
        w_wall_before = w_wall
        b_wall_before = b_wall
        w_wall = (wp & ~b_take) | wall
        b_wall = (bp & ~w_take) | wall
        wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
        bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
        if w_wall == w_wall_before and b_wall == b_wall_before and wf == w_fixed and bf == b_fixed:
            break
        w = w_king
        b = b_king
        w_open = (wf | (((t20 := bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t20 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black) ^ ALL
        b_open = (bf | (((t21 := (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t21 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white) ^ ALL
        w = fill_king(w, w_open)
        b = fill_king(b, b_open)
        if (white_frozen and w != wk) or (black_frozen and b != bk):
            return False
        bt = (t22 := b_take | b) | (fill_south(t22 & ~b_wall, b_wall ^ ALL) >> 8)
        wt = ((t23 := w_take | w) | (fill_north(t23 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
        changed = wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or bt != b_take or wt != w_take
        w_fixed = wf
        b_fixed = bf
        w_king = w
        b_king = b
        w_take = wt
        b_take = bt
    w_cone = fill_north(wp, b_wall ^ ALL)
    b_cone = fill_south(bp, w_wall ^ ALL)
    w_bish = g.w_bish
    b_bish = g.b_bish
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0:
        return False
    if (w_bish | b_bish) != 0:
        open = (w_fixed | b_fixed) ^ ALL
        w_bish = fill_bishops(w_bish, open)
        b_bish = fill_bishops(b_bish, open)
        if ((((((t1 := ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 := ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0:
            return False
    g.w_king = w_king
    g.b_king = b_king
    g.w_take = w_take
    g.b_take = b_take
    g.w_bish = w_bish
    g.b_bish = b_bish
    g.w_cone = w_cone
    g.b_cone = b_cone
    g.w_fixed = w_fixed
    g.b_fixed = b_fixed
    return True


# A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
# that have not moved; they must be fixed.
def family_proves(c, g, frozen, held, ask):
    if not family_level(c, g, frozen):
        return 0
    if (held & ~(g.w_fixed | g.b_fixed)) != 0:
        return 0
    s = Reach()
    s.w_cone = g.w_cone
    s.b_cone = g.b_cone
    s.w_king = g.w_king
    s.b_king = g.b_king
    s.w_bish = g.w_bish
    s.b_bish = g.b_bish
    s.boxed = 0
    return ask & ~net_leaks_to(c, s, ask)


# The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
POWER_OF_3 = (1, 3, 9, 27)
def families_prove(c, first, gaps, k, frozen, ask):
    sets = [0] * 162   # of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    gap = [0] * 3
    for i in range(k):
        gap[i] = (1 << ((gaps & -gaps).bit_length() - 1)) & ALL
        gaps &= gaps - 1
    sets[0] = first.w_king
    sets[1] = first.b_king
    sets[2] = first.w_take
    sets[3] = first.b_take
    sets[4] = first.w_bish
    sets[5] = first.b_bish
    for f in range(1, POWER_OF_3[k]):
        if ask == 0:
            return 0
        g = Family()
        g.wp = c.wp
        g.bp = c.bp
        g.wall = 0
        g.w_king = 0
        g.b_king = 0
        g.w_take = 0
        g.b_take = 0
        g.w_bish = 0
        g.b_bish = 0
        held = 0
        rest = f
        for i in range(k):
            state = rest % 3
            pawn = gap[i] >> 8 if state == 1 else (gap[i] << 8) & ALL
            rest //= 3
            if state == 0:
                g.wall |= gap[i]
                held |= ((gap[i] >> 8) | (gap[i] << 8)) & ALL
                continue
            if state == 1:
                g.wp = (g.wp & ~pawn) | gap[i]
            else:
                g.bp = (g.bp & ~pawn) | gap[i]
            from_ = 6 * (f - state * POWER_OF_3[i])
            g.w_king |= sets[from_] & ~gap[i]
            g.b_king |= sets[from_ + 1] & ~gap[i]
            g.w_take |= sets[from_ + 2]
            g.b_take |= sets[from_ + 3]
            g.w_bish |= sets[from_ + 4] & ~gap[i]
            g.b_bish |= sets[from_ + 5] & ~gap[i]
        ask = family_proves(c, g, frozen, held, ask)
        sets[6 * f] = g.w_king
        sets[6 * f + 1] = g.b_king
        sets[6 * f + 2] = g.w_take
        sets[6 * f + 3] = g.b_take
        sets[6 * f + 4] = g.w_bish
        sets[6 * f + 5] = g.b_bish
    return ask


# A level with open pairs: the families first, then the level itself for the sides family A did not leak
# to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
def pairs_level(c, gaps, k, frozen, ask):
    rest = ask
    proven = 0
    s = Reach()
    if k <= MAX_PAIRS:
        g = Family()
        g.wp = c.wp
        g.bp = c.bp
        g.wall = gaps
        g.w_king = c.wk
        g.b_king = c.bk
        g.w_take = c.wk
        g.b_take = c.bk
        g.w_bish = c.wb
        g.b_bish = c.bb
        if not family_level(c, g, frozen):
            return 0
        s.w_cone = g.w_cone
        s.b_cone = g.b_cone
        s.w_king = g.w_king
        s.b_king = g.b_king
        s.w_bish = g.w_bish
        s.b_bish = g.b_bish
        s.boxed = 0
        if (((gaps >> 8) | (gaps << 8)) & ~(g.w_fixed | g.b_fixed) & ALL) == 0:
            rest = ask & ~net_leaks_to(c, s, ask)
            if rest != 0:
                proven = families_prove(c, g, gaps, k, frozen, rest)
        rest &= ~proven
    if rest != 0 and lock_level(c, frozen, s):
        proven |= rest & ~net_leaks_to(c, s, rest)
    return proven


# Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
# another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
# it only stands in the way.
class Boxes:
    __slots__ = ('wx', 'bx', 'w_steps', 'b_steps', 'wk_holds', 'bk_holds')

    def __init__(self):
        self.wx = 0
        self.bx = 0
        self.w_steps = 0
        self.b_steps = 0
        self.wk_holds = False
        self.bk_holds = False


# The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
def boxed_steps(knights, rooks, queens, own):
    straight = rooks | queens
    steps = (((straight << 1) & 0xFEFEFEFEFEFEFEFE) | ((straight >> 1) & 0x7F7F7F7F7F7F7F7F) | (straight << 8) | (straight >> 8) | (((t1 := ((queens << 8) | (queens >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ALL
    if (steps & ~own) != 0:
        return 0
    while knights:
        steps |= KNIGHT_FROM[((knights & -knights).bit_length() - 1)]
        knights &= knights - 1
    return 0 if (steps & ~own) != 0 else steps


# Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
# and out of the enemy king's and bishops' reach.
def still_bishops(b, held, enemy_reach):
    still = b & ~enemy_reach
    last = 0
    while still != last:
        m = still
        last = still
        while m:
            one = (1 << ((m & -m).bit_length() - 1)) & ALL
            m &= m - 1
            if (((((t1 := ((one << 8) | (one >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~(held | last)) != 0:
                still &= ~one
    return still


# One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
def boxed_level(c, x, frozen, out):
    wp = c.wp
    bp = c.bp
    wk = c.wk
    bk = c.bk
    wx = x.wx
    bx = x.bx
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = zone(wk) if white_frozen else 0
    near_black = zone(bk) if black_frozen else 0
    w_cone = wp
    b_cone = bp
    w_fixed = wp
    b_fixed = bp
    w_king = wk
    b_king = bk
    w_bish = c.wb
    b_bish = c.bb
    w_take = wk
    b_take = bk
    changed = True
    while changed:
        w_boxed = wx & ~(b_king | b_bish)
        b_boxed = bx & ~(w_king | w_bish)
        walls = frozen | w_boxed | b_boxed
        w_wall = (wp & ~b_take) | walls
        b_wall = (bp & ~w_take) | walls
        wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
        bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
        wc = fill_north(w_cone, b_wall ^ ALL)
        bc = fill_south(b_cone, w_wall ^ ALL)
        w_still = still_bishops(c.wb, wf | w_boxed, b_king | b_bish)
        b_still = still_bishops(c.bb, bf | b_boxed, w_king | w_bish)
        w = w_king
        b = b_king
        wb = w_bish
        bb = b_bish
        open = (wf | bf) ^ ALL
        w_open = (wf | (((t24 := bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t24 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black | w_boxed | w_still) ^ ALL
        b_open = (bf | (((t25 := (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t25 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white | b_boxed | b_still) ^ ALL
        w = fill_king(w, w_open)
        b = fill_king(b, b_open)
        wb = fill_bishops(wb, open)
        bb = fill_bishops(bb, open)
        bt = (t26 := b_take | b) | (fill_south(t26 & ~b_wall, b_wall ^ ALL) >> 8)
        wt = ((t27 := w_take | w) | (fill_north(t27 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
        changed = wc != w_cone or bc != b_cone or wf != w_fixed or bf != b_fixed or w != w_king or b != b_king or wb != w_bish or bb != b_bish or bt != b_take or wt != w_take
        w_cone = wc
        b_cone = bc
        w_fixed = wf
        b_fixed = bf
        w_king = w
        b_king = b
        w_bish = wb
        b_bish = bb
        w_take = wt
        b_take = bt
    w_last = wx & ~(b_king | b_bish)
    b_last = bx & ~(w_king | w_bish)
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0:
        return False
    if ((((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & bx) | (((((b_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((b_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) >> 8) & wx)) != 0:
        return False   # a pawn can take one
    if (white_frozen and w_king != wk) or (black_frozen and b_king != bk):
        return False
    if ((((((t1 := ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 := ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0:
        return False
    # does every step square stay held?
    w_held = w_fixed | w_last | still_bishops(c.wb, w_fixed | w_last, b_king | b_bish) | (wk if white_frozen and x.wk_holds else 0)
    b_held = b_fixed | b_last | still_bishops(c.bb, b_fixed | b_last, w_king | w_bish) | (bk if black_frozen and x.bk_holds else 0)
    if ((x.w_steps & ~w_held) | (x.b_steps & ~b_held)) != 0:
        return False
    out.w_cone = w_cone
    out.b_cone = b_cone
    out.w_king = w_king
    out.b_king = b_king
    out.w_bish = w_bish
    out.b_bish = b_bish
    out.boxed = wx | bx
    return True


# A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
def rook_or_queen_free(b):
    w = b[WHITE | ROOK] | b[WHITE | QUEEN]
    v = b[BLACK | ROOK] | b[BLACK | QUEEN]
    return (((((w << 1) & 0xFEFEFEFEFEFEFEFE) | ((w >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~b[WHITE]) | ((((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~b[BLACK])) != 0


# The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
def boxed_test(b, side, castling, ask):
    wk = b[WHITE | KING]
    bk = b[BLACK | KING]
    none = 0
    x = Boxes()
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN]
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    x.wk_holds = (castling & 3) == 0 and (b[WHITE | ROOK] & (((wk & (1 << 6)) >> 1) | ((wk & (1 << 2)) << 1))) == 0
    x.bk_holds = (castling & 12) == 0 and (b[BLACK | ROOK] & (((bk & (1 << 62)) >> 1) | ((bk & (1 << 58)) << 1))) == 0
    x.w_steps = boxed_steps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(none if x.wk_holds else wk))
    if x.wx != 0 and x.w_steps == 0:
        return 0
    x.b_steps = boxed_steps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(none if x.bk_holds else bk))
    if x.bx != 0 and x.b_steps == 0:
        return 0
    c = Census()
    take_census(b, side, c)
    held = c.wp | c.bp | (((t28 := ((c.wp << 8) | (c.bp >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t28 >> 1) & 0x7F7F7F7F7F7F7F7F)
    open = ask
    s = Reach()
    for i in range(3):
        if open == 0:
            break
        frozen = 0 if i == 0 else wk if i == 1 else bk
        own = x.wx | c.wb if i == 1 else x.bx | c.bb
        if frozen != 0 and (KING_FROM[((frozen & -frozen).bit_length() - 1)] & ~(held | own)) != 0:
            continue
        if boxed_level(c, x, frozen, s):
            open = net_leaks_to(c, s, open)
    return ask & ~open


# The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
# no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
def mater_stuck(b, flagged):
    mater = flagged ^ WHITE
    white = flagged == WHITE
    pawns = b[flagged | PAWN]
    king = b[flagged | KING]
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    occ = pawns | king | enemy_pawns | enemy_king
    up = (pawns << 8) & ALL if white else pawns >> 8
    enemy_up = (enemy_pawns << 8) & ALL if not white else enemy_pawns >> 8
    if (enemy_up & ~occ) != 0 and (up & ~occ) != 0:
        return False
    hits = (((t2 := (pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    enemy_hits = (((t2 := (enemy_pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if not white else (((t3 := enemy_pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    if (hits & (enemy_pawns | enemy_king)) != 0:
        return False   # a capture is left
    one = up & ~occ
    two = (((one & (RANK_3 if white else RANK_6)) << 8) & ALL if white else (one & (RANK_3 if white else RANK_6)) >> 8) & ~occ & ALL
    pushes = one | two
    near = KING_FROM[((enemy_king & -enemy_king).bit_length() - 1)]
    steps = KING_FROM[((king & -king).bit_length() - 1)] & ~pawns & ~enemy_hits & ~near
    check = (king & enemy_hits) != 0
    if check and steps == 0:
        return False   # mated now
    stays = pushes != 0 and not check   # a pawn moves instead: the king stays
    if steps == 0 and not stays:
        return True   # stalemate now
    covered = KING_FROM[((king & -king).bit_length() - 1)] if stays else ALL   # next to the king wherever it goes
    m = steps
    while m:
        covered &= KING_FROM[((m & -m).bit_length() - 1)]
        m &= m - 1
    if (enemy_up & ~(pawns | enemy_pawns | enemy_king | (king if steps == 0 else 0))) != 0:
        return False   # a pawn may be freed
    if (enemy_hits & pawns) != 0:
        return False   # or take one
    blocked = pawns & (((up & occ) << 8) & ALL if not white else (up & occ) >> 8)   # these pawns keep their attacks
    if (near & ~(enemy_pawns | ((((t2 := (blocked << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := blocked >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) | covered)) != 0:
        return False
    if (pushes & (enemy_hits | near)) != 0:
        return False   # a push opens a capture
    return (two & (((enemy_pawns << 1) & 0xFEFEFEFEFEFEFEFE) | ((enemy_pawns >> 1) & 0x7F7F7F7F7F7F7F7F))) == 0   # no en passant


# The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
# move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
# this one.
def forced_step(b, side, after):
    them = side ^ WHITE
    white = side == WHITE
    king = b[side | KING]
    own = b[side | PAWN]
    enemies = b[them | PAWN]
    checking = ((((t2 := (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & enemies
    step = KING_FROM[((king & -king).bit_length() - 1)] & ~own & ~((((t2 := (enemies << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if not white else (((t3 := enemies >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~KING_FROM[lsb(b[them | KING])]
    if step == 0 or (step & (step - 1)) != 0 or (((((t2 := (checking << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if not white else (((t3 := checking >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & own) != 0:
        return False
    for i in range(16):
        after[i] = b[i]
    after[side | KING] = step
    after[side] = (b[side] & ~king) | step
    after[them | PAWN] = enemies & ~step
    after[them] = b[them] & ~step
    return True


# One level: of the sides in open, those it leaves open.
def one_level(c, gaps, frozen, open):
    if gaps != 0:
        return open & ~pairs_level(c, gaps, gaps.bit_count(), frozen, open)
    s = Reach()
    if not lock_level(c, frozen, s):
        return open
    return net_leaks_to(c, s, open)


# The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
# frozen at first, then White's, then Black's.
def simple_test(b, side, ask):
    c = Census()
    take_census(b, side, c)
    gaps = (c.wp << 8) & (c.bp >> 8) & ~(c.wp | c.bp)
    open = one_level(c, gaps, 0, ask)
    if open != 0:
        held = c.wp | c.bp | (((t29 := ((c.wp << 8) | (c.bp >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t29 >> 1) & 0x7F7F7F7F7F7F7F7F)
        if (KING_FROM[lsb(c.wk)] & ~held) == 0:
            open = one_level(c, gaps, c.wk, open)
        if open != 0 and (KING_FROM[lsb(c.bk)] & ~held) == 0:
            open = one_level(c, gaps, c.bk, open)
        if (open & (ASK_WHITE if side == WHITE else ASK_BLACK)) != 0 and (c.wb | c.bb) == 0 and mater_stuck(b, side):
            open &= ~(ASK_WHITE if side == WHITE else ASK_BLACK)
    return ask & ~open


# The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
def lock_board(b, side, castling, ask):
    bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP]
    simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops
    if (b[WHITE] | b[BLACK]) != simple:
        return 0 if rook_or_queen_free(b) else boxed_test(b, side, castling, ask)
    if bishops == 0 and (((((t2 := (b[side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if side == WHITE else (((t3 := b[side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[(side ^ WHITE) | PAWN]) != 0:
        after = [0] * 16
        if forced_step(b, side, after):
            return simple_test(after, side ^ WHITE, ask)
    return simple_test(b, side, ask)


def lock_test(p, ask):
    return 0 if p.en_passant != NO_SQUARE else lock_board(p.bb, p.side, p.castling, ask)


# Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
# detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
TEST_MATERIAL = 1
TEST_LOCK = 2
TEST_BOTH = 3

# Of the sides in ask, those the static tests in `tests` prove.
def static_tests(p, ask, tests):
    proven = 0
    if (tests & TEST_MATERIAL) != 0:
        if (ask & ASK_WHITE) != 0 and material_test(p, WHITE):
            proven |= ASK_WHITE
        if (ask & ASK_BLACK) != 0 and material_test(p, BLACK):
            proven |= ASK_BLACK
    if (tests & TEST_LOCK) != 0 and (ask & ~proven) != 0:
        proven |= lock_test(p, ask & ~proven)
    return proven


# ==== 9. The stuck mater and the stalemated side, move by move ====

# With the side asked about to move and a mater of a king and pawns: does every legal move of that side
# leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
# mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
# whatever the mater plays, the side asked about (a king and pawns) is stalemated.

# Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
# behind a double step just made (64: none). An en passant capture counts even where a pin along
# the rank forbids it, so "none" is always right.
def can_move(b, mover, en_passant):
    other = mover ^ WHITE
    white = mover == WHITE
    pawns = b[mover | PAWN]
    king = b[mover | KING]
    occ = b[WHITE] | b[BLACK]
    k = ((king & -king).bit_length() - 1)
    steps = KING_FROM[k] & ~b[mover]
    if steps != 0 and (steps & ~attacks_of(b, other, occ & ~king)) != 0:
        return True
    if pawns == 0:
        return False
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = (((((t2 := (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | (BISHOP_FROM[k][occ & BISHOP_MASK[k]] & bishops) | (ROOK_FROM[k][occ & ROOK_MASK[k]] & rooks)
    if (checking & (checking - 1)) != 0:
        return False
    evade = ALL if checking == 0 else BETWEEN[(k << 6) | ((checking & -checking).bit_length() - 1)] | checking
    pinned = 0
    snipers = (BISHOP_OPEN[k] & bishops) | (ROOK_OPEN[k] & rooks)
    while snipers:
        on_line = BETWEEN[(k << 6) | ((snipers & -snipers).bit_length() - 1)] & occ
        snipers &= snipers - 1
        if on_line != 0 and not ((on_line & (on_line - 1)) != 0):
            pinned |= on_line & pawns
    passant = (1 << en_passant) & ALL if en_passant < 64 else 0
    while pawns:
        from_ = ((pawns & -pawns).bit_length() - 1)
        pawn = (1 << from_) & ALL
        one = ((pawn << 8) & ALL if white else pawn >> 8) & ~occ & ALL
        two = (((one & (RANK_3 if white else RANK_6)) << 8) & ALL if white else (one & (RANK_3 if white else RANK_6)) >> 8) & ~occ & ALL
        hits = (((t2 := (pawn << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := pawn >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
        line = LINE_OF[(k << 6) | from_] if (pinned & pawn) != 0 else ALL
        capture = hits & passant & line
        pawns &= pawns - 1
        if ((one | two | (hits & b[other])) & line & evade) != 0:
            return True
        # an en passant capture answers the check of the pawn it takes too
        if capture != 0 and (checking == 0 or ((((capture << 8) & ALL if not white else capture >> 8) & checking) | (evade & capture)) != 0):
            return True
    return False


# After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
# a legal move? With quiet, a move that gives check counts as one that leaves it a move.
def leaves_a_move(b, side, from_, to, kind, now, two, en_passant, quiet):
    mater = side ^ WHITE
    after = [0] * 16
    t = (1 << to) & ALL
    taken = ((t << 8) & ALL if mater == WHITE else t >> 8) if en_passant else t & b[mater]
    for i in range(16):
        after[i] = b[i]
    after[side | kind] ^= (1 << from_) & ALL
    after[side] ^= ((1 << from_) | t) & ALL
    after[mater | PAWN] &= ~taken
    after[mater] &= ~taken
    after[side | now] |= t
    if can_move(after, mater, (from_ + to) >> 1 if two else 64):
        return True
    return quiet and (attacks_of(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0


# Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
# quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
# (false) with a castling right of side's, or where no single move can mend what is open.
PIECE_KINDS = (KNIGHT, BISHOP, ROOK, QUEEN)
def every_move_sticks(b, side, castling, en_passant, quiet, none_is_right):
    mater = side ^ WHITE
    white = side == WHITE
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    own = b[side]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    if b[mater] != (enemy_pawns | enemy_king):
        return False
    if (castling & (3 if white else 12)) != 0:
        return False
    enemy_hits = (((t2 := (enemy_pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if not white else (((t3 := enemy_pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    if not quiet and (((t30 := ((enemy_pawns << 8) & ALL if not white else enemy_pawns >> 8) & ~occ & ALL) & (t30 - 1)) != 0 or ((t31 := enemy_hits & own) & (t31 - 1)) != 0):
        return False
    checking = ((((t2 := (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & enemy_pawns
    check = checking != 0
    twice = (checking & (checking - 1)) != 0
    any = False
    if twice and not quiet:
        return False
    allowed = ALL if not check else 0 if twice else checking   # in check: the king's steps, and taking the checking pawn
    k = ((king & -king).bit_length() - 1)
    targets = KING_FROM[k] & ~own & ~enemy_hits & ~KING_FROM[((enemy_king & -enemy_king).bit_length() - 1)]
    while targets:
        any = True
        if leaves_a_move(b, side, k, ((targets & -targets).bit_length() - 1), KING, KING, False, False, quiet):
            return False
        targets &= targets - 1
    for i in range(4):
        kind = PIECE_KINDS[i]
        pieces = b[side | kind]
        while pieces:
            from_ = ((pieces & -pieces).bit_length() - 1)
            pieces &= pieces - 1
            targets = 0
            if kind == KNIGHT:
                targets = KNIGHT_FROM[from_]
            if kind == BISHOP or kind == QUEEN:
                targets |= BISHOP_FROM[from_][occ & BISHOP_MASK[from_]]
            if kind == ROOK or kind == QUEEN:
                targets |= ROOK_FROM[from_][occ & ROOK_MASK[from_]]
            targets &= ~own & allowed
            while targets:
                any = True
                if leaves_a_move(b, side, from_, ((targets & -targets).bit_length() - 1), kind, kind, False, False, quiet):
                    return False
                targets &= targets - 1
    passant = 0 if en_passant == NO_SQUARE else (1 << en_passant) & ALL
    pawns = b[side | PAWN]
    if check and (twice or (((passant << 8) & ALL if not white else passant >> 8) & checking) == 0):
        passant = 0
    while pawns:
        from_ = ((pawns & -pawns).bit_length() - 1)
        hits = (((t2 := ((1 << from_) << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := ((1 << from_) & ALL) >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
        one = 0 if check else (((1 << from_) << 8) & ALL if white else ((1 << from_) & ALL) >> 8) & ~occ & ALL
        two = (((one & (RANK_3 if white else RANK_6)) << 8) & ALL if white else (one & (RANK_3 if white else RANK_6)) >> 8) & ~occ & ALL
        pawns &= pawns - 1
        targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
        while targets:
            to = ((targets & -targets).bit_length() - 1)
            any = True
            targets &= targets - 1
            if to < 8 or to > 55:
                for i in range(4):
                    if leaves_a_move(b, side, from_, to, PAWN, PIECE_KINDS[i], False, False, quiet):
                        return False
            elif leaves_a_move(b, side, from_, to, PAWN, PAWN, (two & (1 << to)) != 0, (hits & passant & (1 << to)) != 0, quiet):
                return False
    return any or (none_is_right if quiet else not check)


# The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
# has none or more than one.
def only_move(b, side):
    other = side ^ WHITE
    move = -1
    white = side == WHITE
    pawns = b[side | PAWN]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    k = ((king & -king).bit_length() - 1)
    steps = KING_FROM[k] & ~b[side]
    if steps != 0:
        steps &= ~attacks_of(b, other, occ & ~king)
    if (steps & (steps - 1)) != 0:
        return -1
    if steps != 0:
        move = k | (((steps & -steps).bit_length() - 1) << 6)
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = (((((t2 := (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | (BISHOP_FROM[k][occ & BISHOP_MASK[k]] & bishops) | (ROOK_FROM[k][occ & ROOK_MASK[k]] & rooks)
    if (checking & (checking - 1)) != 0:
        return move
    evade = ALL if checking == 0 else BETWEEN[(k << 6) | ((checking & -checking).bit_length() - 1)] | checking
    pinned = 0
    snipers = (BISHOP_OPEN[k] & bishops) | (ROOK_OPEN[k] & rooks)
    while snipers:
        on_line = BETWEEN[(k << 6) | ((snipers & -snipers).bit_length() - 1)] & occ
        snipers &= snipers - 1
        if on_line != 0 and not ((on_line & (on_line - 1)) != 0):
            pinned |= on_line & pawns
    while pawns:
        from_ = ((pawns & -pawns).bit_length() - 1)
        pawn = (1 << from_) & ALL
        one = ((pawn << 8) & ALL if white else pawn >> 8) & ~occ & ALL
        two = (((one & (RANK_3 if white else RANK_6)) << 8) & ALL if white else (one & (RANK_3 if white else RANK_6)) >> 8) & ~occ & ALL
        targets = (one | two | (((((t2 := (pawn << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := pawn >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other])) & evade
        pawns &= pawns - 1
        if (pinned & pawn) != 0:
            targets &= LINE_OF[(k << 6) | from_]
        if targets == 0:
            continue
        if move >= 0 or (targets & (targets - 1)) != 0 or (targets & (RANK_1 | RANK_8)) != 0:
            return -1   # a promotion is four moves
        move = from_ | (((targets & -targets).bit_length() - 1) << 6)
    return move


# The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
# moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
# en passant right.
def stalemated_on(b, side, castling, flagged):
    mater = flagged ^ WHITE
    if b[flagged] != (b[flagged | PAWN] | b[flagged | KING]):
        return False
    if (b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0:
        return False
    if side == mater:
        return every_move_sticks(b, mater, castling, NO_SQUARE, True, False)
    move = only_move(b, flagged)
    if move < 0:
        return False
    from_ = move & 63
    to = move >> 6
    f = (1 << from_) & ALL
    t = (1 << to) & ALL
    after = [0] * 16
    for i in range(16):
        after[i] = b[i]
    after[mater | PAWN] &= ~t
    after[mater | BISHOP] &= ~t
    after[mater] &= ~t
    after[flagged | (KING if (b[flagged | KING] & f) != 0 else PAWN)] ^= f | t
    after[flagged] ^= f | t
    two = (b[flagged | PAWN] & f) != 0 and (to == from_ + 16 or from_ == to + 16)
    return every_move_sticks(after, mater, castling, (from_ + to) >> 1 if two else NO_SQUARE, True, True)


def stalemated_side(p, flagged):
    return p.en_passant == NO_SQUARE and stalemated_on(p.bb, p.side, p.castling, flagged)


# Of the sides in ask not yet in proven, those it proves, with proven.
def stalemated_sides(p, ask, proven):
    open = ask & ~proven
    if (open & ASK_WHITE) != 0 and stalemated_side(p, WHITE):
        proven |= ASK_WHITE
    if (open & ASK_BLACK) != 0 and stalemated_side(p, BLACK):
        proven |= ASK_BLACK
    return proven


# ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

# Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
# men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
# (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
# as if only the pawns stood on the board, and the king asked about helps.
MAX_LEFT = 40
LEVELS = 21
FAR = 63
EXACT_MEN = 4
MAX_PLACES = 8192

# The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
# on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
MATER_KING = 7
OTHER_KING = 0

# The region of one pawn structure and one mater.
class Region:
    __slots__ = (
        'started', 'wp', 'bp', 'mater', 'helpers', 'kings', 'depth', 'stamp', 'made', 'reach', 'hits', 'attack',
        'moves', 'slot', 'flight', 'net', 'whole', 'front_at', 'fronts', 'first_front', 'fronts_used', 'fronts_size',
        'places', 'place_slots', 'first_place', 'places_used', 'places_size', 'gap_at', 'gaps', 'gaps_used',
        'gaps_size'
    )

    def __init__(self):
        self.started = False
        self.wp = 0   # the pawns
        self.bp = 0
        self.mater = 0   # helpers: how many men besides the king the side asked about has
        self.helpers = 0
        self.kings = 0   # where the king asked about may stand
        self.depth = 0   # the tables go this many moves deep
        self.stamp = 0   # what is stamped lower belongs to a region before this one
        self.made = []   # [index * 64 + square]: the stamp of the man's rows of tables
        self.reach = []   # [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
        self.hits = []   # and what it may then attack
        self.attack = []   # [index * 64 + square]: what it attacks from there
        self.moves = []   # [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
        self.slot = []   # [k * 64 + square]: the square's number in the net on k
        self.flight = []   # [k * 9 + number]: the other way round
        self.net = []   # [k]: the squares of the net on k
        self.whole = []   # [k]: the mask of them all
        # [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below first_front
        self.front_at = []
        self.fronts = []   # lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
        self.first_front = 0
        self.fronts_used = 0
        self.fronts_size = 0
        # the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
        self.places = []
        self.place_slots = []   # their hash table: first_place + number, or less for a free slot
        self.first_place = 0
        self.places_used = 0
        self.places_size = 0
        self.gap_at = []   # [placement * 64 + k]: where in gaps the list for a mate on k begins
        self.gaps = []   # lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
        self.gaps_used = 0
        self.gaps_size = 0


PLACE = 5
def region_start(r):
    r.started = True
    r.mater = -1
    r.stamp = 0
    r.made = [0] * 512
    r.reach = [0] * (512 * LEVELS)
    r.hits = [0] * (512 * LEVELS)
    r.attack = [0] * 512
    r.moves = bytearray(512 * 64)
    r.slot = bytearray(4096)
    r.flight = bytearray(64 * 9)
    r.net = [0] * 64
    r.whole = [0] * 64
    r.front_at = [0] * (512 * 64)
    r.fronts_used = 1
    r.fronts_size = 4096
    r.fronts = [0] * r.fronts_size
    r.first_place = 1
    r.places_used = 0
    r.places_size = 256
    r.places = [0] * (PLACE * r.places_size)
    r.place_slots = {}
    r.gap_at = [0] * (64 * r.places_size)
    r.gaps_size = 4096
    r.gaps = [0] * r.gaps_size


# The region of the pawns wp and bp, with nothing in its tables yet.
def forget_places(r):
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


def region_open(r, wp, bp, mater, helpers, depth):
    mater_hits = (((t2 := (wp << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if mater == WHITE else (((t3 := bp >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    own = bp if mater == WHITE else wp
    r.wp = wp
    r.bp = bp
    r.mater = mater
    r.helpers = helpers
    r.depth = depth
    r.kings = (wp | bp | mater_hits) ^ ALL
    r.stamp += 1
    if r.fronts_used > 1000000:
        for i in range(512 * 64):
            r.front_at[i] = 0
        r.fronts_used = 1
    r.first_front = r.fronts_used
    rest = r.kings
    while rest:
        k = ((rest & -rest).bit_length() - 1)
        n = 1
        flights = KING_FROM[k] & ~own & ~mater_hits
        rest &= rest - 1
        r.net[k] = (flights | (1 << k)) & ALL
        r.slot[k * 64 + k] = 0
        r.flight[k * 9] = k
        while flights:
            sq = ((flights & -flights).bit_length() - 1)
            flights &= flights - 1
            r.slot[k * 64 + sq] = n
            r.flight[k * 9 + n] = sq
            n += 1
        r.whole[k] = (1 << n) - 1
    for sq in range(64):   # what each man attacks, the pawns alone on the board
        rook = ROOK_FROM[sq][(wp | bp) & ROOK_MASK[sq]]
        bishop = BISHOP_FROM[sq][(wp | bp) & BISHOP_MASK[sq]]
        r.attack[OTHER_KING * 64 + sq] = KING_FROM[sq]
        r.attack[MATER_KING * 64 + sq] = KING_FROM[sq]
        r.attack[KNIGHT * 64 + sq] = KNIGHT_FROM[sq]
        r.attack[BISHOP * 64 + sq] = bishop
        r.attack[ROOK * 64 + sq] = rook
        r.attack[QUEEN * 64 + sq] = rook | bishop
    forget_places(r)


# The rows of the tables for one man (index, on sq): the walk from its square, move by move.
def make_rows(r, index, sq):
    from_ = index * 64 + sq
    open = (r.wp | r.bp) ^ ALL
    seen = (1 << sq) & ALL
    hits = r.attack[from_]
    r.made[from_] = r.stamp
    if index == MATER_KING or index == OTHER_KING:   # a king never steps where a pawn attacks
        white = (index == MATER_KING) == (r.mater == WHITE)
        open &= ~((((t3 := r.bp >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t2 := (r.wp << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F))
    for to in range(64):
        r.moves[from_ * 64 + to] = FAR
    r.moves[from_ * 64 + sq] = 0
    r.reach[from_ * LEVELS] = seen
    r.hits[from_ * LEVELS] = hits
    for m in range(1, r.depth + 1):
        fresh = hits & open & ~seen
        seen |= fresh
        while fresh:
            to = ((fresh & -fresh).bit_length() - 1)
            fresh &= fresh - 1
            hits |= r.attack[index * 64 + to]
            r.moves[from_ * 64 + to] = m
        r.reach[from_ * LEVELS + m] = seen
        r.hits[from_ * LEVELS + m] = hits


# The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
def make_front(r, index, sq, k):
    if r.fronts_used + 600 > r.fronts_size:
        r.fronts = r.fronts + [0] * (2 * r.fronts_size - r.fronts_size)
        r.fronts_size *= 2
    at = r.fronts_used
    end = at + 1
    all = 0
    from_ = (index * 64 + sq) * LEVELS
    # a man never stands on k, and the mater's king neither gives the check nor stands next to k
    net = r.net[k] & ~((1 << k) & ALL) if index == MATER_KING else r.net[k]
    before = 0
    useful = 0   # the squares it covers something from
    rest = net
    while rest:
        useful |= r.attack[index * 64 + ((rest & -rest).bit_length() - 1)]
        rest &= rest - 1
    useful &= ~KING_FROM[k] & ~((1 << k) & ALL) & ALL if index == MATER_KING else ((1 << k) & ALL) ^ ALL
    for m in range(r.depth + 1):
        squares = r.reach[from_ + m] & ~before & useful
        before = r.reach[from_ + m]
        while squares:
            w = r.attack[index * 64 + ((squares & -squares).bit_length() - 1)] & net
            mask = 0
            squares &= squares - 1
            while w:
                mask |= 1 << r.slot[k * 64 + ((w & -w).bit_length() - 1)]
                w &= w - 1
            useless = False
            for i in range(at + 1, end):
                if (r.fronts[i] & mask) == mask:
                    useless = True
            if useless:
                continue
            kept = at + 1   # drop the ways of the same cost that cover less
            for i in range(at + 1, end):
                way = r.fronts[i]
                if (way >> 9) == m and (way & 511 & ~mask) == 0:
                    continue
                r.fronts[kept] = way
                kept += 1
            r.fronts[kept] = (m << 9) | mask
            end = kept + 1
            all |= mask
    r.fronts[at] = all
    r.fronts[end] = -1
    r.fronts_used = end + 1
    r.front_at[(index * 64 + sq) * 64 + k] = at
    return at


# The searches under a move rule (section 11 has the others): one region at a time.
class Clock:
    __slots__ = (
        'regions', 'region', 'mater_index', 'mater_square', 'mater_men', 'helper_index', 'helper_square', 'helpers',
        'king', 'pushes', 'pawns_hit', 'prey', 'pawn_takes', 'victim', 'found', 'found_count', 'limit', 'front',
        'beyond'
    )

    def __init__(self):
        self.regions = [Region(), Region()]   # the last region of each mater: 0 Black, 1 White
        self.region = None
        self.mater_index = [0] * 16   # the men on the board now, but the pawns
        self.mater_square = [0] * 16
        self.mater_men = 0
        self.helper_index = [0] * 16
        self.helper_square = [0] * 16
        self.helpers = 0
        self.king = 0
        self.pushes = [0] * 2   # by colour: where its pawns can step, what they attack, the pawns worth taking
        self.pawns_hit = [0] * 2
        self.prey = [0] * 2
        self.pawn_takes = [False] * 2   # can one of its pawns take a pawn; is a man worth taking
        self.victim = [False] * 16
        self.found = [0] * 256   # the list being made; no way of this many moves or more can add to it
        self.found_count = 0
        self.limit = 0
        self.front = [0] * 16   # the men's fronts, and all that the men from each on can cover
        self.beyond = [0] * 17


# Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
def add_gap(c, cost, open):
    n = 0
    for i in range(c.found_count):
        if (c.found[i] >> 9) <= cost and (c.found[i] & 511 & ~open) == 0:
            return
    for i in range(c.found_count):
        gap = c.found[i]
        if (gap >> 9) >= cost and (open & ~gap) == 0:
            continue
        c.found[n] = gap
        n += 1
    c.found[n] = (cost << 9) | open
    c.found_count = n + 1
    if open == 0:
        c.limit = cost


# Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
def cover_net(c, whole, j, cost, covered):
    fronts = c.region.fronts
    best = whole & ~(covered | c.beyond[j])
    i = c.front[j] + 1
    if not ((best & 1) == 0 and BITS_IN[best] <= c.helpers):
        return
    for f in range(c.found_count):
        if (c.found[f] >> 9) <= cost and (c.found[f] & 511 & ~best) == 0:
            return
    if j == c.mater_men - 1:
        if ((t32 := whole & ~covered) & 1) == 0 and BITS_IN[t32] <= c.helpers:
            add_gap(c, cost, whole & ~covered)
        while fronts[i] >= 0 and cost + (fronts[i] >> 9) < c.limit:
            open = whole & ~(covered | fronts[i])
            if (open & 1) == 0 and BITS_IN[open] <= c.helpers:
                add_gap(c, cost + (fronts[i] >> 9), open)
            i += 1
        return
    cover_net(c, whole, j + 1, cost, covered)
    while fronts[i] >= 0 and cost + (fronts[i] >> 9) < c.limit:
        cover_net(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511))
        i += 1


# Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
def make_gaps(c, place, k):
    r = c.region
    whole = r.whole[k]
    c.found_count = 0
    c.limit = r.depth + 1
    c.beyond[c.mater_men] = 0
    for j in range(c.mater_men - 1, -1, -1):
        at = r.front_at[(c.mater_index[j] * 64 + c.mater_square[j]) * 64 + k]
        if at < r.first_front:
            at = make_front(r, c.mater_index[j], c.mater_square[j], k)
        c.front[j] = at
        c.beyond[j] = c.beyond[j + 1] | r.fronts[at]
    if c.mater_men <= EXACT_MEN:
        cover_net(c, whole, 0, 0, 0)
    else:
        for m in range(r.depth + 1):
            open = whole
            for j in range(c.mater_men):
                i = c.front[j] + 1
                while r.fronts[i] >= 0 and (r.fronts[i] >> 9) <= m:
                    open &= ~r.fronts[i]
                    i += 1
            if (open & 1) == 0 and BITS_IN[open] <= c.helpers:
                add_gap(c, m, open)
    if c.found_count == 0:
        return False
    if r.gaps_used + 257 > r.gaps_size:
        r.gaps = r.gaps + [0] * (2 * r.gaps_size - r.gaps_size)
        r.gaps_size *= 2
    r.gap_at[place * 64 + k] = r.gaps_used
    for i in range(c.found_count):   # the cheapest first
        gap = c.found[i]
        j = r.gaps_used + i
        while j > r.gaps_used and r.gaps[j - 1] > gap:
            r.gaps[j] = r.gaps[j - 1]
            j -= 1
        r.gaps[j] = gap
    r.gaps_used += c.found_count
    r.gaps[r.gaps_used] = -1
    r.gaps_used += 1
    return True


# The number of the placement of the mater's men.

# Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
def helpers_stand(c, k, open, used, moves):
    if open == 0:
        return True
    r = c.region
    number = lsb(open)
    sq = r.flight[k * 9 + number]
    for j in range(c.helpers):
        need = r.moves[(c.helper_index[j] * 64 + c.helper_square[j]) * 64 + sq]
        if ((used >> j) & 1) == 0 and need <= moves and helpers_stand(c, k, open & (open - 1), used | (1 << j), moves - need):
            return True
    return False


# Can the side asked about be mated within `left` plies?
def mate_in_time(c, p, left):
    r = c.region
    mater_moves = p.side == r.mater
    most = (left + 1) >> 1 if mater_moves else left >> 1   # the moves each side has
    own = most - 1 if mater_moves else most
    if most < 1:
        return False
    checks = 0   # the squares some man may attack by then: any but the king, any
    covered = 0
    for j in range(c.mater_men):
        hits = r.hits[(c.mater_index[j] * 64 + c.mater_square[j]) * LEVELS + most]
        if c.mater_index[j] != MATER_KING:
            checks |= hits
        covered |= hits
    squares = r.reach[c.king * LEVELS + own] & r.kings & checks
    if squares == 0:
        return False
    b = p.bb
    m = r.mater
    queens = b[m | QUEEN]
    rooks = b[m | ROOK]
    bishops = b[m | BISHOP]
    knights = b[m | KNIGHT]
    king = b[m | KING]
    place = find_place(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king)
    at = PLACE * place
    squares &= ~r.places[at + 4]
    while squares:
        k = ((squares & -squares).bit_length() - 1)
        open = r.net[k] & ~covered
        squares &= squares - 1
        if open != 0 and (c.helpers == 0 or ((open & (open - 1)) != 0 and open.bit_count() > c.helpers)):
            continue
        if (r.places[at + 3] & (1 << k)) == 0:
            r.places[at + 3] |= (1 << k) & ALL
            if not make_gaps(c, place, k):
                r.places[at + 4] |= (1 << k) & ALL
        if (r.places[at + 4] & (1 << k)) != 0:
            continue
        i = r.gap_at[place * 64 + k]
        spare = own - r.moves[c.king * 64 + k]
        while r.gaps[i] >= 0 and (r.gaps[i] >> 9) <= most:
            if helpers_stand(c, k, r.gaps[i] & 511, 0, spare):
                return True
            i += 1
    return False


# Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
def exit_in_time(c, p, left):
    r = c.region
    us = p.side >> 3
    if p.en_passant != NO_SQUARE:
        return True
    if left >= 2 and ((c.pushes[0] | c.pushes[1]) != 0 or c.pawn_takes[0] or c.pawn_takes[1]):
        return True
    if (c.pushes[us] & ~(p.bb[WHITE] | p.bb[BLACK])) != 0 or c.pawn_takes[us]:
        return True
    for by in range(2):
        # the moves of the side that takes, and those of the other one before the last of them
        most = (left + 1) >> 1 if by == us else left >> 1
        other = most - 1 if by == us else most
        if most < 1:
            continue
        mater = (by << 3) == r.mater
        met = 0   # where a man worth taking may stand by then
        men_taken = c.helpers if mater else c.mater_men
        men_taking = c.mater_men if mater else c.helpers
        for j in range(men_taken):
            index = c.helper_index[j] if mater else c.mater_index[j]
            sq = c.helper_square[j] if mater else c.mater_square[j]
            if index != MATER_KING and c.victim[(WHITE if by == 0 else BLACK) | index]:
                met |= r.reach[(index * 64 + sq) * LEVELS + other]
        if (met & c.pawns_hit[by]) != 0:
            return True
        for j in range(men_taking):
            index = c.mater_index[j] if mater else c.helper_index[j]
            sq = c.mater_square[j] if mater else c.helper_square[j]
            row = index * 64 + sq
            if (r.reach[row * LEVELS + most] & met & ~((1 << sq) & ALL)) != 0 or (r.hits[row * LEVELS + most - 1] & c.prey[by]) != 0:
                return True
        if not mater:
            if (r.reach[c.king * LEVELS + most] & met & ~((1 << c.king) & ALL)) != 0 or (r.hits[c.king * LEVELS + most - 1] & c.prey[by]) != 0:
                return True
    return False


# Can a mate or an exit still come in the `left` plies before the rule ends the game?
def in_time(c, p, left):
    r = c.region
    mater = p.bb[r.mater] & ~p.bb[r.mater | PAWN]
    others = p.bb[r.mater ^ WHITE] & ~p.bb[(r.mater ^ WHITE) | PAWN]
    c.mater_men = 0
    while mater:
        sq = ((mater & -mater).bit_length() - 1)
        kind = p.board[sq] & 7
        mater &= mater - 1
        if kind == KING:
            kind = MATER_KING
        if not (r.made[kind * 64 + sq] == r.stamp):
            make_rows(r, kind, sq)
        c.mater_index[c.mater_men] = kind
        c.mater_square[c.mater_men] = sq
        c.mater_men += 1
    c.helpers = 0
    while others:
        sq = ((others & -others).bit_length() - 1)
        kind = p.board[sq] & 7
        others &= others - 1
        if kind == KING:
            kind = OTHER_KING
        if not (r.made[kind * 64 + sq] == r.stamp):
            make_rows(r, kind, sq)
        if kind == OTHER_KING:
            c.king = sq
            continue
        c.helper_index[c.helpers] = kind
        c.helper_square[c.helpers] = sq
        c.helpers += 1
    return exit_in_time(c, p, left) or mate_in_time(c, p, left)


# Does taking this man leave the mater without the material to mate?
def dead_without(p, mater, man):
    q = p.bb[mater | QUEEN].bit_count()
    r = p.bb[mater | ROOK].bit_count()
    b = p.bb[mater | BISHOP].bit_count()
    n = p.bb[mater | KNIGHT].bit_count()
    pawns = p.bb[mater | PAWN].bit_count()
    others = p.bb[mater ^ WHITE].bit_count() - 1
    if (man & WHITE) != mater:
        others -= 1
    elif (man & 7) == PAWN:
        pawns -= 1
    elif (man & 7) == KNIGHT:
        n -= 1
    elif (man & 7) == BISHOP:
        b -= 1
    elif (man & 7) == ROOK:
        r -= 1
    else:
        q -= 1
    if q + r + b + n + pawns == 0:
        return True
    return pawns == 0 and q + r == 0 and b + n <= 1 and others == 0


# Gets the clock ready for a search from p.
def clock_open(c, p, mater, left):
    wp = p.bb[WHITE | PAWN]
    bp = p.bb[BLACK | PAWN]
    pawns = wp | bp
    other = mater ^ WHITE
    helpers = (p.bb[other] & ~p.bb[other | PAWN]).bit_count() - 1
    depth = (left + 1) >> 1
    r = c.regions[mater >> 3]
    if not r.started:
        region_start(r)
    c.region = r
    if r.mater != mater or r.wp != wp or r.bp != bp or r.depth < depth:
        region_open(r, wp, bp, mater, helpers, depth)
    elif r.helpers != helpers:
        r.helpers = helpers
        forget_places(r)
    for i in range(2):
        white = i == 1
        own = wp if white else bp
        enemies = bp if white else wp
        enemy_pawn = BLACK | PAWN if white else WHITE | PAWN
        worth = enemies != 0 and not dead_without(p, mater, enemy_pawn)
        c.pushes[i] = ((own << 8) & ALL if white else own >> 8) & ~pawns & ALL
        c.pawns_hit[i] = (((t2 := (own << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if white else (((t3 := own >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
        c.prey[i] = enemies if worth else 0
        c.pawn_takes[i] = (c.pawns_hit[i] & c.prey[i]) != 0
        for kind in range(QUEEN, BISHOP + 1):
            man = (i << 3) | kind
            c.victim[man] = p.bb[man] != 0 and not dead_without(p, mater, man)


# ==== 11. The searches ====

# The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
# to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
# met before, and where the static tests prove the side.
DOMINO_PLIES = 3
DOMINO_MOVES = 10
DEEP_PLIES = 9
DEEP_MOVES = 5000
RULE_MOVES = 200000
MAX_DEPTH = 48

# What a proof rests on, or why there is none.
MATERIAL = 0
LOCK = 1
DOMINO = 2
STUCK = 3
DEEP = 4
RULES = 5
MATE = 6
HORIZON = 7
BUDGET = 8
NOTHING = 9
REASON_NAMES = ("material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", "")

# The memory of the searches; one is enough for any number of them, one after another.
class Search:
    __slots__ = (
        'position', 'code', 'seen', 'flagged', 'budget', 'failure', 'budgets', 'failures', 'dead', 'drawn',
        'use_drawn', 'heed_drawn', 'clock', 'rule_position', 'rule_seen', 'rule_dead', 'rule_targets', 'rule_from',
        'rule_flagged', 'rule_budget', 'rule_failure', 'move_rule', 'bounded', 'moves'
    )

    def __init__(self):
        self.position = Position()
        self.code = [0] * 4   # of the position a search stands at
        self.seen = PositionSet()
        self.flagged = 0   # one side: the search's budget left and why it failed
        self.budget = 0
        self.failure = 0
        self.budgets = [0] * 2   # both sides at once: the same for each, and the sides whose search failed
        self.failures = [0] * 2
        self.dead = 0
        self.drawn = PositionSet()   # the positions where the repetition rule ends the game
        self.use_drawn = False   # are there any; does the search running now stop at them
        self.heed_drawn = False
        self.clock = Clock()
        self.rule_position = Position()   # the search under a move rule
        self.rule_seen = PositionSet()   # positions met, with their clocks; exits proven
        self.rule_dead = PositionSet()
        self.rule_targets = [0] * 768
        self.rule_from = [0] * 768
        self.rule_flagged = 0
        self.rule_budget = 0
        self.rule_failure = 0
        self.move_rule = 0
        self.bounded = False   # no castling rights left
        self.moves = 0   # the moves played for the last answer


# The static tests that a move can change, asked after it while no en passant square stands.
def tests_after(p, checked, kind, to, flags):
    capture = (p.board[to] != 0 and (flags & FLAG_CASTLE) == 0) or (flags & FLAG_EN_PASSANT) != 0
    tests = TEST_MATERIAL if capture or (flags & FLAG_PROMOTION) != 0 else 0
    if capture or kind == PAWN or p.en_passant != NO_SQUARE or checked:
        tests |= TEST_LOCK
    return tests


def fails(s, why):
    s.failure = why
    return False


def domino(s, depth, tests):
    p = s.position
    write_code(p, s.code, 0)
    if s.heed_drawn and set_has(s.drawn, s.code, 0):
        return True   # the repetition rule ends the game
    if set_put(s.seen, s.code, 0, 0) >= 0:
        return True   # met before: looked at there
    if tests != 0 and static_tests(p, ASK_WHITE if s.flagged == WHITE else ASK_BLACK, tests) != 0:
        return True
    if depth == 0:
        stands = standing(p)
        if stands == PLAYING:
            return fails(s, HORIZON)
        return fails(s, MATE) if stands == MATED and p.side == s.flagged else True
    c = Context()
    look(p, c)
    checked = c.checks > 0 and (((((t2 := (p.bb[p.side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if p.side == WHITE else (((t3 := p.bb[p.side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.bb[(p.side ^ WHITE) | PAWN]) != 0
    any = False
    own = p.bb[p.side] & ~stuck_pawns(p)
    while own:
        from_ = ((own & -own).bit_length() - 1)
        kind = p.board[from_] & 7
        targets = targets_of(p, from_, c)
        own &= own - 1
        if targets != 0:
            any = True
        while targets:
            to = ((targets & -targets).bit_length() - 1)
            flags = flags_of(p, kind, from_, to)
            choices = 4 if (flags & FLAG_PROMOTION) != 0 else 1
            next = tests_after(p, checked, kind, to, flags)
            targets &= targets - 1
            for i in range(choices):
                if s.budget <= 0:
                    return fails(s, BUDGET)
                s.budget -= 1
                undo = make(p, from_ | (to << 6) | (flags << 12), PROMOTIONS[i])
                ok = domino(s, depth - 1, next if p.en_passant == NO_SQUARE else 0)
                unmake(p, undo)
                if not ok:
                    return False
    return fails(s, MATE) if not any and p.side == s.flagged and c.checks > 0 else True


# The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
# stands as before when it is done.
def run(s, flagged, plies, budget):
    set_clear(s.seen)
    s.flagged = flagged
    s.budget = budget
    s.failure = NOTHING
    return domino(s, plies, 0)


# Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
# keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
def fail_both(s, sides, why):
    m = sides & ~s.dead
    if (m & ASK_WHITE) != 0:
        s.failures[0] = why
    if (m & ASK_BLACK) != 0:
        s.failures[1] = why
    s.dead |= m


# One more move for the sides in live: those that can pay for it.
def pay(s, live):
    spent = 0
    for i in range(2):
        if ((live >> i) & 1) == 0:
            continue
        if s.budgets[i] <= 0:
            spent |= 1 << i
        else:
            s.budgets[i] -= 1
    if spent != 0:
        fail_both(s, spent, BUDGET)
    return live & ~spent


def domino_both(s, depth, live, tests):
    p = s.position
    write_code(p, s.code, 0)
    met = set_put(s.seen, s.code, 0, live)
    if met >= 0:
        live &= ~met
        if live == 0:
            return
        set_tag(s.seen, s.code, 0, met | live)
    if tests != 0:
        live &= ~static_tests(p, live, tests)
    if live == 0:
        return
    mated = ASK_WHITE if p.side == WHITE else ASK_BLACK
    if depth == 0:
        stands = standing(p)
        if stands == PLAYING:
            fail_both(s, live, HORIZON)
        elif stands == MATED:
            fail_both(s, live & mated, MATE)
        return
    c = Context()
    look(p, c)
    checked = c.checks > 0 and (((((t2 := (p.bb[p.side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if p.side == WHITE else (((t3 := p.bb[p.side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.bb[(p.side ^ WHITE) | PAWN]) != 0
    any = False
    own = p.bb[p.side] & ~stuck_pawns(p)
    while own:
        from_ = ((own & -own).bit_length() - 1)
        kind = p.board[from_] & 7
        targets = targets_of(p, from_, c)
        own &= own - 1
        if targets != 0:
            any = True
        while targets:
            to = ((targets & -targets).bit_length() - 1)
            flags = flags_of(p, kind, from_, to)
            choices = 4 if (flags & FLAG_PROMOTION) != 0 else 1
            next = tests_after(p, checked, kind, to, flags)
            targets &= targets - 1
            for i in range(choices):
                live = pay(s, live)
                if live == 0:
                    return
                undo = make(p, from_ | (to << 6) | (flags << 12), PROMOTIONS[i])
                domino_both(s, depth - 1, live, next if p.en_passant == NO_SQUARE else 0)
                unmake(p, undo)
                live &= ~s.dead
                if live == 0:
                    return
    if not any and c.checks > 0:
        fail_both(s, live & mated, MATE)


# Of the sides in ask, those the searches from p prove.
def run_both(s, p, ask, plies, budget):
    copy_position(s.position, p)
    if ask == ASK_WHITE or ask == ASK_BLACK:
        proven = run(s, WHITE if ask == ASK_WHITE else BLACK, plies, budget)
        s.failures[ask >> 1] = s.failure
        return ask if proven else 0
    set_clear(s.seen)
    s.budgets[0] = budget
    s.budgets[1] = budget
    s.failures[0] = NOTHING
    s.failures[1] = NOTHING
    s.dead = 0
    domino_both(s, plies, ask, 0)
    return ask & ~s.dead


# The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
def exit_is_dead(s):
    p = s.rule_position
    flagged = s.rule_flagged
    write_code(p, s.code, 0)
    if set_has(s.rule_dead, s.code, 0):
        return True
    proven = static_tests(p, ASK_WHITE if flagged == WHITE else ASK_BLACK, TEST_BOTH) != 0 or stalemated_side(p, flagged)
    if not proven:
        copy_position(s.position, p)
        proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
        s.rule_budget -= DOMINO_MOVES - s.budget
        if not proven and s.failure != MATE:
            proven = p.side == flagged and every_move_sticks(p.bb, flagged, p.castling, p.en_passant, False, True)
            if not proven:
                proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
                s.rule_budget -= DEEP_MOVES - s.budget
    if not proven:
        return False
    write_code(p, s.code, 0)
    set_put(s.rule_dead, s.code, 0, 0)
    return True


# Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
def rule_move(s, ply, move, is_exit):
    p = s.rule_position
    choices = 4 if ((move >> 12) & FLAG_PROMOTION) != 0 else 1
    for i in range(choices):
        if s.rule_budget <= 0:
            s.rule_failure = BUDGET
            return True
        s.rule_budget -= 1
        undo = make(p, move, PROMOTIONS[i])
        hit = False
        if p.side == s.rule_flagged and in_check(p) and standing(p) == MATED:
            s.rule_failure = MATE
            hit = True
        elif not is_exit:
            hit = rule_hits(s, ply + 1)
        elif not exit_is_dead(s):
            s.rule_failure = HORIZON
            hit = True
        unmake(p, undo)
        if hit:
            return True
    return False


# The search under a move rule: depth first through the region, the exits of each position first, cut where the
# rule or repetition ends the game and where the clock's bound says that nothing can come in time.
def rule_hits(s, ply):
    p = s.rule_position
    write_code(p, s.code, 0)
    if s.use_drawn and set_has(s.drawn, s.code, 0):
        return False
    met = set_put(s.rule_seen, s.code, 0, p.halfmove)
    if met >= 0:   # met before: again only with a lower clock
        if met <= p.halfmove:
            return False
        set_tag(s.rule_seen, s.code, 0, p.halfmove)
    left = s.move_rule - p.halfmove
    if left <= 0:
        return False
    if s.bounded and not in_time(s.clock, p, left):
        return False
    c = Context()
    look(p, c)
    n = 16 * ply
    own = p.bb[p.side] & ~stuck_pawns(p)
    enemies = p.bb[p.side ^ WHITE]
    while own:
        from_ = ((own & -own).bit_length() - 1)
        own &= own - 1
        s.rule_from[n] = from_
        s.rule_targets[n] = targets_of(p, from_, c)
        n += 1
    for i in range(16 * ply, n):
        from_ = s.rule_from[i]
        kind = p.board[from_] & 7
        targets = s.rule_targets[i] if kind == PAWN else s.rule_targets[i] & enemies
        while targets:
            to = ((targets & -targets).bit_length() - 1)
            targets &= targets - 1
            if rule_move(s, ply, from_ | (to << 6) | (flags_of(p, kind, from_, to) << 12), True):
                return True
    for i in range(16 * ply, n):
        from_ = s.rule_from[i]
        kind = p.board[from_] & 7
        targets = 0 if kind == PAWN else s.rule_targets[i] & ~enemies
        while targets:
            to = ((targets & -targets).bit_length() - 1)
            targets &= targets - 1
            if rule_move(s, ply, from_ | (to << 6) | (flags_of(p, kind, from_, to) << 12), False):
                return True
    return False


# The searches again under the rules, for a side they left open without them (first: why the first one failed). True
# when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
def run_rules(s, p, flagged, move_rule, first):
    proven = False
    if move_rule > 0 and p.halfmove + MAX_LEFT >= move_rule:
        stands = standing(p)
        copy_position(s.rule_position, p)
        set_clear(s.rule_seen)
        set_clear(s.rule_dead)
        s.rule_flagged = flagged
        s.rule_budget = RULE_MOVES
        s.rule_failure = NOTHING
        s.move_rule = move_rule
        s.bounded = p.castling == 0
        if stands != PLAYING:
            proven = p.side != flagged or stands == STALEMATED
            if not proven:
                s.rule_failure = MATE
        else:
            clock_open(s.clock, p, flagged ^ WHITE, move_rule - p.halfmove)
            proven = not rule_hits(s, 0)
        s.moves += RULE_MOVES - (s.rule_budget if s.rule_budget > 0 else 0)
        s.failure = s.rule_failure
    elif s.use_drawn:
        budget = DOMINO_MOVES if first == MATE else DEEP_MOVES
        copy_position(s.position, p)
        s.heed_drawn = True
        proven = run(s, flagged, DEEP_PLIES, budget)
        s.heed_drawn = False
        s.moves += budget - s.budget
    return proven


# ==== 12. The ladder ====

# An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
class Proof:
    __slots__ = ('proven', 'reason', 'moves')

    def __init__(self):
        self.proven = False
        self.reason = 0
        self.moves = 0


def answer(s, proven, reason):
    a = Proof()
    a.proven = proven
    a.reason = reason
    a.moves = s.moves
    return a


# Can White (white = true) or Black never be mated from p, whatever legal moves are played?
def cannot_be_mated(s, p, white, move_rule):
    flagged = WHITE if white else BLACK
    s.moves = 0
    if material_test(p, flagged):
        return answer(s, True, MATERIAL)
    if lock_test(p, ASK_WHITE if flagged == WHITE else ASK_BLACK) != 0:
        return answer(s, True, LOCK)
    if stalemated_side(p, flagged):
        return answer(s, True, LOCK)
    copy_position(s.position, p)
    proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if proven:
        return answer(s, True, DOMINO)
    first = s.failure
    if first != MATE:
        if p.side == flagged and every_move_sticks(p.bb, flagged, p.castling, p.en_passant, False, True):
            return answer(s, True, STUCK)
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
        s.moves += DEEP_MOVES - s.budget
        if proven:
            return answer(s, True, DEEP)
    s.use_drawn = False
    proven = run_rules(s, p, flagged, move_rule, first)
    if proven:
        return answer(s, True, RULES)
    return answer(s, False, s.failure)


# ==== 13. Reading a FEN ====

# Why a FEN is refused; 0: it is read.
READ = 0
SYNTAX = 1
KINGS = 2
PAWN_RANK = 3
OPPONENT_IN_CHECK = 4
PAWNS = 5
PIECES = 6
PROMOTED = 7
CAPTURES = 8
CHECKS = 9
FEN_ERRORS = (
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
)

# Puts a man (or 0) on a square and returns the one that was there.
def put(p, sq, man):
    before = p.board[sq]
    if before != 0:
        p.bb[before] ^= (1 << sq) & ALL
        p.bb[before & WHITE] ^= (1 << sq) & ALL
    if man != 0:
        p.bb[man] |= (1 << sq) & ALL
        p.bb[man & WHITE] |= (1 << sq) & ALL
    p.board[sq] = man
    return before


def material_problem(p):
    for i in range(2):
        us = WHITE if i == 0 else BLACK
        pawns = p.bb[us | PAWN].bit_count()
        bishops = p.bb[us | BISHOP]
        extra = (t33 - 1 if (t33 := p.bb[us | QUEEN].bit_count()) > 1 else 0) + (t34 - 2 if (t34 := p.bb[us | ROOK].bit_count()) > 2 else 0) + (t35 - 2 if (t35 := p.bb[us | KNIGHT].bit_count()) > 2 else 0) + (t36 - 1 if (t36 := (bishops & DARK_SQUARES).bit_count()) > 1 else 0) + (t37 - 1 if (t37 := (bishops & 0x55AA55AA55AA55AA).bit_count()) > 1 else 0)
        if pawns > 8:
            return PAWNS
        if p.bb[us].bit_count() > 16:
            return PIECES
        if extra > 8 - pawns:
            return PROMOTED
    fewest = [0] * 9   # [j]: the fewest file changes for the pawns so far, from the first j starting files
    for i in range(2):
        us = WHITE if i == 0 else BLACK
        pawns = p.bb[us | PAWN]
        pawn_file = FILE_A
        if ((fill_north(pawns, ALL) << 8) & pawns) == 0:
            continue   # no two on one file: each may have stayed on its own
        for j in range(9):
            fewest[j] = 0
        for file in range(8):
            n = (pawns & pawn_file).bit_count()
            pawn_file = (pawn_file << 1) & ALL
            for one in range(n):
                left = fewest[0]
                fewest[0] = 99
                for j in range(1, 9):
                    away = file - (j - 1) if file > j - 1 else j - 1 - file
                    here = left + away
                    left = fewest[j]
                    fewest[j] = here if here < fewest[j - 1] else fewest[j - 1]
        if fewest[8] > 16 - p.bb[us ^ WHITE].bit_count():
            return CAPTURES
    return READ


# The men that check the king on `king`, of colour by.
def checkers(p, king, by):
    occ = p.bb[WHITE] | p.bb[BLACK]
    queens = p.bb[by | QUEEN]
    return ((BLACK_PAWN_FROM[king] if by == WHITE else WHITE_PAWN_FROM[king]) & p.bb[by | PAWN]) | (KNIGHT_FROM[king] & p.bb[by | KNIGHT]) | (ROOK_FROM[king][occ & ROOK_MASK[king]] & (p.bb[by | ROOK] | queens)) | (BISHOP_FROM[king][occ & BISHOP_MASK[king]] & (p.bb[by | BISHOP] | queens))


# Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
def safe_with(p, a, man_a, b, man_b, c, man_c):
    old_a = put(p, a, man_a)
    old_b = put(p, b, man_b)
    old_c = put(p, c, man_c) if c >= 0 else 0
    safe = not in_check(p)
    if c >= 0:
        put(p, c, old_c)
    put(p, b, old_b)
    put(p, a, old_a)
    return safe


# Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
def answers_all(king, checking, s, filled):
    rest = checking & ~((1 << s) & ALL)
    while rest:
        if (BETWEEN[(king << 6) | ((rest & -rest).bit_length() - 1)] & filled) == 0:
            return False
        rest &= rest - 1
    return True


# Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
# back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
# the halfmove clock running.
def check_explained(p, en_passant, quiet):
    side = p.side
    mover = side ^ WHITE
    king = lsb(p.bb[side | KING])
    white = mover == WHITE
    up = 8 if white else -8
    first = 0 if white else 7
    if en_passant != NO_SQUARE:
        return safe_with(p, en_passant - up, mover | PAWN, en_passant + up, 0, -1, 0)
    checking = checkers(p, king, mover)
    all = p.bb[mover]
    empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
    # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    # pawn that promoted: each only if one is missing
    missing = p.bb[side].bit_count() < 16
    passant = missing and p.bb[side | PAWN].bit_count() < 8
    promoted = p.bb[mover | PAWN].bit_count() < 8
    taken = side | KNIGHT if missing and not quiet else 0
    while all:
        s = ((all & -all).bit_length() - 1)
        man = p.board[s]
        kind = man & 7
        file = s & 7
        rank = s >> 3 if white else 7 - (s >> 3)
        one = s - up
        all &= all - 1
        if not quiet and (rank >= 2 if kind == PAWN else promoted and kind != KING and rank == 7):   # a pawn's advance or capture
            free = (empty & (1 << one)) != 0
            if free and answers_all(king, checking, s, (1 << one) & ALL) and safe_with(p, one, mover | PAWN, s, 0, -1, 0):
                return True
            if free and kind == PAWN and rank == 3 and (empty & (1 << (one - up))) != 0 and answers_all(king, checking, s, (1 << (one - up)) & ALL) and safe_with(p, one - up, mover | PAWN, s, 0, -1, 0):
                return True
            for side_step in range(-1, 1 + 1, 2):
                x = one + side_step
                if file + side_step < 0 or file + side_step > 7 or (empty & (1 << x)) == 0:
                    continue
                if taken != 0 and answers_all(king, checking, s, (1 << x) & ALL) and safe_with(p, x, mover | PAWN, s, taken, -1, 0):
                    return True
                if kind == PAWN and passant and rank == 5 and free and answers_all(king, checking, s, ((1 << x) | (1 << one)) & ALL) and safe_with(p, x, mover | PAWN, s, 0, one, side | PAWN):
                    return True
        if kind == PAWN:
            continue
        from_ = KING_FROM[s]   # a piece's move
        if kind == KNIGHT:
            from_ = KNIGHT_FROM[s]
        if kind == BISHOP:
            from_ = BISHOP_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[s]]
        if kind == ROOK:
            from_ = ROOK_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[s]]
        if kind == QUEEN:
            from_ = ROOK_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[s]] | BISHOP_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[s]]
        from_ &= empty
        while from_:
            x = ((from_ & -from_).bit_length() - 1)
            from_ &= from_ - 1
            if answers_all(king, checking, s, (1 << x) & ALL) and safe_with(p, x, man, s, taken, -1, 0):
                return True
        if kind == KING and rank == 0 and (file == 2 or file == 6):   # castling, from any two files
            rook = s - 1 if file == 6 else s + 1
            if p.board[rook] != (mover | ROOK):
                continue
            for king_file in range(1, 7):
                for rook_file in range(8):
                    a = 8 * first + king_file
                    b = 8 * first + rook_file
                    if rook_file == king_file or (file == 6) != (rook_file > king_file):
                        continue
                    if (((1 << a) | (1 << b)) & ~((empty | (1 << s) | (1 << rook)) & ALL) & ALL) != 0:
                        continue
                    if not answers_all(king, checking, rook, ((1 << a) | (1 << b)) & ALL):
                        continue
                    put(p, s, 0)
                    put(p, rook, 0)
                    put(p, a, man)
                    put(p, b, mover | ROOK)
                    safe = not in_check(p)
                    put(p, a, 0)
                    put(p, b, 0)
                    put(p, s, man)
                    put(p, rook, mover | ROOK)
                    if safe:
                        return True
    return False


# A letter of a FEN: the man it stands for, or 0.
def man_of(letter):
    small = letter | 32
    colour = BLACK if letter == small else WHITE
    if small == 112:
        return colour | PAWN
    if small == 110:
        return colour | KNIGHT
    if small == 98:
        return colour | BISHOP
    if small == 114:
        return colour | ROOK
    if small == 113:
        return colour | QUEEN
    if small == 107:
        return colour | KING
    return 0


# The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
# board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
# have given: both colours start alike.
def read_castling(p, text, from_, to):
    king_file = -1
    rook_files = [0] * 2
    rook_files[0] = -1
    rook_files[1] = -1
    p.castling = 0
    for i in range(from_, to):
        letter = text[i] | 32
        white = letter != text[i]
        us = WHITE if white else BLACK
        first = 0 if white else 56
        king = lsb(p.bb[us | KING]) - first
        file = -1
        if text[i] == 45 or king < 0 or king > 7:
            continue
        rooks = p.bb[us | ROOK]
        if letter == 107:
            for f in range(king + 1, 8):
                if (rooks & (1 << (first + f))) != 0:
                    file = f
        elif letter == 113:
            for f in range(king - 1, -1, -1):
                if (rooks & (1 << (first + f))) != 0:
                    file = f
        elif letter >= 97 and letter <= 104 and (rooks & (1 << (first + letter - 97))) != 0:
            file = letter - 97
        if file < 0:
            continue
        wing = 0 if file > king else 1
        if (king_file >= 0 and king_file != king) or (rook_files[wing] >= 0 and rook_files[wing] != file):
            continue
        king_file = king
        rook_files[wing] = file
        right = (0 if white else 2) + wing
        p.castling |= 1 << right
        p.castling_rook[right] = first + file
    for sq in range(64):
        p.rights_at[sq] = 0
    if king_file >= 0:
        p.rights_at[king_file] = 3
        p.rights_at[56 + king_file] = 12
    for wing in range(2):
        if rook_files[wing] < 0:
            continue
        p.rights_at[rook_files[wing]] = 1 << wing
        p.rights_at[56 + rook_files[wing]] = 4 << wing


# A number, at most 9999, or -1 when something else than a digit is in it.
def read_number(text, from_, to):
    n = 0
    if to == from_ + 1 and text[from_] == 45:
        return 0
    for i in range(from_, to):
        if text[i] < 48 or text[i] > 57:
            return -1
        n = 10 * n + (text[i] - 48)
        if n > 9999:
            n = 9999
    return n


def castling_letter(letter):
    small = letter | 32
    return (small >= 97 and small <= 104) or small == 107 or small == 113


# Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
def read_fen_bytes(p, text, n, strict):
    start = [0] * 6
    end = [0] * 6
    fields = 0
    i = 0
    for f in range(6):   # the fields; those after the side to move may be missing
        start[f] = 0
        end[f] = 0
    while i < n and fields < 6:
        while i < n and (text[i] == 32 or (text[i] >= 9 and text[i] <= 13)):
            i += 1
        if i == n:
            break
        start[fields] = i
        while i < n and text[i] != 32 and (text[i] < 9 or text[i] > 13):
            i += 1
        end[fields] = i
        fields += 1
    if fields < 2:
        return SYNTAX
    # the board
    for k in range(16):
        p.bb[k] = 0
    for sq in range(64):
        p.board[sq] = 0
    rank = 7
    file = 0
    for k in range(start[0], end[0]):
        letter = text[k]
        if letter == 47:
            if file != 8 or rank == 0:
                return SYNTAX
            rank -= 1
            file = 0
        elif letter >= 49 and letter <= 56:
            file += letter - 48
        else:
            man = man_of(letter)
            if man == 0 or file > 7:
                return SYNTAX
            put(p, 8 * rank + file, man)
            file += 1
    if file != 8 or rank != 0:
        return SYNTAX
    # the other fields
    if end[1] - start[1] != 1 or (text[start[1]] != 119 and text[start[1]] != 98):
        return SYNTAX
    white = text[start[1]] == 119
    rights = end[2] - start[2] > 1 or (fields > 2 and text[start[2]] != 45)
    if rights:
        for k in range(start[2], end[2]):
            if not castling_letter(text[k]):
                return SYNTAX
    square = NO_SQUARE
    if end[3] - start[3] == 2:
        f = text[start[3]] - 97
        r = text[start[3] + 1] - 49
        if not (f >= 0 and f < 8 and r >= 0 and r < 8):
            return SYNTAX
        square = 8 * r + f
    elif fields > 3 and (end[3] - start[3] != 1 or text[start[3]] != 45):
        return SYNTAX
    p.side = WHITE if white else BLACK
    p.en_passant = NO_SQUARE
    p.halfmove = read_number(text, start[4], end[4])
    if p.halfmove < 0 or read_number(text, start[5], end[5]) < 0:
        return SYNTAX
    if p.bb[WHITE | KING].bit_count() != 1 or p.bb[BLACK | KING].bit_count() != 1:
        return KINGS
    if ((p.bb[WHITE | PAWN] | p.bb[BLACK | PAWN]) & (RANK_1 | RANK_8)) != 0:
        return PAWN_RANK
    read_castling(p, text, start[2], end[2])
    # the en passant square stands only behind a pawn that has just advanced two squares
    up = 8 if white else -8
    if square != NO_SQUARE:
        stands = (square >> 3) == (5 if white else 2) and p.halfmove == 0 and p.board[square] == 0
        if not stands or p.board[square + up] != 0 or p.board[square - up] != ((p.side ^ WHITE) | PAWN):
            square = NO_SQUARE
    if attacked_by(p, lsb(p.bb[(p.side ^ WHITE) | KING]), p.side, p.bb[WHITE] | p.bb[BLACK]):
        return OPPONENT_IN_CHECK
    if strict:
        problem = material_problem(p)
        if problem != READ:
            return problem
        if square != NO_SQUARE and not check_explained(p, square, False):
            square = NO_SQUARE
        if square == NO_SQUARE and in_check(p) and (p.halfmove == 0 or not check_explained(p, NO_SQUARE, True)):
            if not check_explained(p, NO_SQUARE, False):
                return CHECKS
            p.halfmove = 0   # only a capture or a pawn move gives this check: the clock starts again
    if square != NO_SQUARE and can_capture_en_passant(p, square):
        p.en_passant = square
    return READ


# ==== 14. A game ====

# How a game stands.
ONGOING = 0
WHITE_MATES = 1
BLACK_MATES = 2
STALEMATE = 3
SEVENTY_FIVE_MOVES = 4
FIVEFOLD = 5
DEAD_POSITION = 6
WHITE_ON_TIME = 7
BLACK_ON_TIME = 8
WHITE_BY_RESIGNATION = 9
BLACK_BY_RESIGNATION = 10
DRAW_ON_TIME = 11
DRAW_ON_RESIGNATION = 12
FIFTY_MOVES = 13
THREEFOLD = 14
RESULT_NAMES = (
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
)
MAX_HISTORY = 160

# A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
# fifty_moves and at threefold repetition with threefold; and at a dead position.
class Game:
    __slots__ = (
        'position', 'result', 'ply', 'repetitions', 'white_down_at', 'black_down_at', 'fifty_moves', 'threefold',
        'history', 'length', 'passant_before', 'check_before', 'search'
    )

    def __init__(self):
        self.position = Position()
        self.result = 0   # ONGOING until the game ends
        self.ply = 0   # plies played
        self.repetitions = 0   # how many times the position has occurred
        self.white_down_at = 0   # the ply at which each side was proven unable to mate, or -1
        self.black_down_at = 0
        self.fifty_moves = False   # the rules it ends at by itself
        self.threefold = False
        self.history = [0] * 640   # the codes of the positions since the last capture or pawn move
        self.length = 0
        self.passant_before = False   # of the position before: did an en passant capture stand, a pawn's check?
        self.check_before = False
        self.search = Search()


# The positions before this one that need to come only once more for the game to end.
def find_drawn(g, repetition):
    s = g.search
    n = g.length - 1
    s.use_drawn = False
    if n < 4 * (repetition - 2) + 1:
        return   # a position comes back at the earliest 4 plies later
    set_clear(s.drawn)
    for i in range(n):
        times = 0
        for j in range(i, n, 2):
            if same_code(g.history, WORDS * i, WORDS * j):
                times += 1
        if times >= repetition - 1 and set_put(s.drawn, g.history, WORDS * i, 0) < 0:
            s.use_drawn = True


# Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
def lower_flags(g, tests):
    p = g.position
    s = g.search
    ask = (ASK_WHITE if g.black_down_at < 0 else 0) | (ASK_BLACK if g.white_down_at < 0 else 0)
    if ask == 0:
        return
    proven = static_tests(p, ask, tests) if tests != 0 else 0
    proven = stalemated_sides(p, ask, proven)
    if (ask & ~proven) != 0:
        open = ask & ~proven
        proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
        first = [0] * 2
        deep = 0
        me = ASK_WHITE if p.side == WHITE else ASK_BLACK
        for i in range(2):
            first[i] = s.failures[i]
            if (open & ~proven & (1 << i)) != 0 and first[i] != MATE:
                deep |= 1 << i
        if (deep & me) != 0 and p.side == p.side and every_move_sticks(p.bb, p.side, p.castling, p.en_passant, False, True):
            proven |= me
            deep &= ~me
        if deep != 0:
            proven |= run_both(s, p, deep, DEEP_PLIES, DEEP_MOVES)
        if (ask & ~proven) != 0:
            find_drawn(g, 3 if g.threefold else 5)
            for i in range(2):
                if (ask & ~proven & (1 << i)) != 0 and run_rules(s, p, WHITE if i == 0 else BLACK, 100 if g.fifty_moves else 150, first[i]):
                    proven |= 1 << i
    if (proven & ASK_BLACK) != 0:
        g.white_down_at = g.ply
    if (proven & ASK_WHITE) != 0:
        g.black_down_at = g.ply


# How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
def judge(g, tests):
    p = g.position
    stands = standing(p)
    if stands != PLAYING:
        g.result = STALEMATE if stands == STALEMATED else BLACK_MATES if p.side == WHITE else WHITE_MATES
        return
    lower_flags(g, tests)
    if p.halfmove >= (100 if g.fifty_moves else 150):
        g.result = FIFTY_MOVES if g.fifty_moves else SEVENTY_FIVE_MOVES
    elif g.repetitions >= (3 if g.threefold else 5):
        g.result = THREEFOLD if g.threefold else FIVEFOLD
    elif g.white_down_at >= 0 and g.black_down_at >= 0:
        g.result = DEAD_POSITION
    g.passant_before = p.en_passant != NO_SQUARE
    g.check_before = (((((t2 := (p.bb[p.side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) if p.side == WHITE else (((t3 := p.bb[p.side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.bb[(p.side ^ WHITE) | PAWN]) != 0


def game_open(g, p, fifty_moves, threefold):
    copy_position(g.position, p)
    g.result = ONGOING
    g.ply = 0
    g.repetitions = 1
    g.white_down_at = -1
    g.black_down_at = -1
    g.fifty_moves = fifty_moves
    g.threefold = threefold
    g.length = 1
    write_code(p, g.history, 0)
    judge(g, TEST_BOTH)


# Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
# false when it is not legal or the game is over.
def game_play(g, from_, to, promotion):
    p = g.position
    if g.result != ONGOING or from_ < 0 or from_ > 63 or to < 0 or to > 63:
        return False
    if (p.bb[p.side] & (1 << from_)) == 0:
        return False
    c = Context()
    look(p, c)
    if (targets_of(p, from_, c) & (1 << to)) == 0:
        return False
    flags = flags_of(p, p.board[from_] & 7, from_, to)
    promotes = (flags & FLAG_PROMOTION) != 0
    if promotes != (promotion != 0) or (promotes and promotion != QUEEN and promotion != ROOK and promotion != BISHOP and promotion != KNIGHT):
        return False
    make(p, from_ | (to << 6) | (flags << 12), promotion)
    g.ply += 1
    # a position before a capture or a pawn move can never come back
    if p.halfmove == 0:
        g.length = 0
    if g.length == MAX_HISTORY:
        for i in range(WORDS, MAX_HISTORY * WORDS):
            g.history[i - WORDS] = g.history[i]
        g.length -= 1
    now = WORDS * g.length
    write_code(p, g.history, now)
    g.length += 1
    g.repetitions = 1
    for i in range(now - 2 * WORDS, -1, -8):
        if same_code(g.history, i, now):
            g.repetitions += 1
    tests = TEST_BOTH if p.halfmove == 0 else TEST_LOCK if g.passant_before or g.check_before else 0
    judge(g, 0 if p.en_passant != NO_SQUARE else tests)
    return True


# May the player to move claim a draw (the 50-move rule or threefold repetition)?
def game_can_claim(g):
    return g.result == ONGOING and (g.position.halfmove >= 100 or g.repetitions >= 3)


# The result if the flag of White (white = true) or Black falls now, or that side resigns.
def game_verdict(g, white, resigns):
    if g.result != ONGOING:
        return g.result
    if (g.black_down_at if white else g.white_down_at) >= 0:
        return DRAW_ON_RESIGNATION if resigns else DRAW_ON_TIME
    if white:
        return BLACK_BY_RESIGNATION if resigns else BLACK_ON_TIME
    return WHITE_BY_RESIGNATION if resigns else WHITE_ON_TIME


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
