"""Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.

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


class PositionSet(dict):
    """A set of positions, each with a small tag."""


def set_start(s):
    pass


set_clear = dict.clear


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


def take_census(b, c):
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


# One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
# -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
# structure leaks whichever side is asked about, otherwise the sets the net reads.
def lock_level(c, out):
    wp = c.wp
    bp = c.bp
    if (((t10 := fill_north(wp, (bp & ~c.wk) ^ ALL)) & RANK_8) | ((t11 := fill_south(bp, (wp & ~c.bk) ^ ALL)) & RANK_1) | (((((t10 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t10 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t11)) != 0:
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
        w_open = (wf | (((t12 := bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t12 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
        b_open = (bf | (((t13 := (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t13 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
        w = fill_king(w, w_open)
        b = fill_king(b, b_open)
        bt = (t14 := b_take | b) | (fill_south(t14 & ~b_wall, b_wall ^ ALL) >> 8)
        wt = ((t15 := w_take | w) | (fill_north(t15 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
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


# The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
def lock_board(b, ask):
    pieces = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN] | b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    if pieces != 0:
        return 0
    c = Census()
    take_census(b, c)
    return lock_census(c, ask)


def lock_test(p, ask):
    return 0 if p.en_passant != NO_SQUARE else lock_board(p.bb, ask)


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


# ==== 11. The searches ====

# The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
# to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
# met before, and where the static tests prove the side.
DOMINO_PLIES = 3
DOMINO_MOVES = 10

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
        'position', 'code', 'seen', 'flagged', 'budget', 'failure', 'budgets', 'failures', 'dead', 'moves'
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
def cannot_be_mated(s, p, white):
    flagged = WHITE if white else BLACK
    s.moves = 0
    if material_test(p, flagged):
        return answer(s, True, MATERIAL)
    if lock_test(p, ASK_WHITE if flagged == WHITE else ASK_BLACK) != 0:
        return answer(s, True, LOCK)
    copy_position(s.position, p)
    proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if proven:
        return answer(s, True, DOMINO)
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
        extra = (t16 - 1 if (t16 := p.bb[us | QUEEN].bit_count()) > 1 else 0) + (t17 - 2 if (t17 := p.bb[us | ROOK].bit_count()) > 2 else 0) + (t18 - 2 if (t18 := p.bb[us | KNIGHT].bit_count()) > 2 else 0) + (t19 - 1 if (t19 := (bishops & DARK_SQUARES).bit_count()) > 1 else 0) + (t20 - 1 if (t20 := (bishops & 0x55AA55AA55AA55AA).bit_count()) > 1 else 0)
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


# Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
def lower_flags(g, tests):
    p = g.position
    s = g.search
    ask = (ASK_WHITE if g.black_down_at < 0 else 0) | (ASK_BLACK if g.white_down_at < 0 else 0)
    if ask == 0:
        return
    proven = static_tests(p, ask, tests) if tests != 0 else 0
    if (ask & ~proven) != 0:
        open = ask & ~proven
        proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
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
