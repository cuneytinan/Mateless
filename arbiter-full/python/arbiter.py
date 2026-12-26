"""Mateless's arbiter, full version, in its simplest form.

Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:

  1. the material test   the other side has too little material to mate at all;
  2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
                         side runs into a stalemate whatever is played (lock.py);
  3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                         played in all, in a stalemate or in a position that a rung above proves.
  When the search ends without having met a mate:
  4. the stuck mater     whatever the side plays, the other side has no legal move;
  5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
  6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
                         can come before it does (clock.py).

Sound, not complete: what it proves is certain. What it does not prove stays open: the search
met a mate (then the side can be mated), or it reached its last ply or its budget (then the
answer is unknown, and the side's opponent is taken to be able to mate).

A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
since every later position is reached from this one by legal moves. The game also counts
repetitions and ends at the move rule and the repetition rule.

Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
kept from one search to the next. This version leaves all of that out. The answers are the same,
and so are the numbers of moves the searches play.

Squares: a1 = 0, b1 = 1, ..., h8 = 63.
"""
from dataclasses import dataclass

import lock
from clock import Clock

DOMINO_PLIES = 3
DOMINO_NODES = 10
DEEP_PLIES = 9
DEEP_NODES = 5000
RULE_PLIES = 40  # the move rule is asked about from so many plies before it on
RULE_NODES = 200000

KNIGHT_STEPS = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
KING_STEPS = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
STEPS = {  # the steps of each piece; a rook, a bishop and a queen repeat theirs
    'n': KNIGHT_STEPS, 'k': KING_STEPS, 'q': KING_STEPS, 'r': KING_STEPS[0::2], 'b': KING_STEPS[1::2],
}


@dataclass(frozen=True)
class Position:
    board: str             # the FEN letter of the man on each square, '.' when empty
    white_to_move: bool
    rooks: tuple           # the rooks that may still castle: White's king side and queen side, then
                           # Black's; None where there is none
    en_passant: int | None  # the en passant square, only while a legal capture onto it exists
    halfmove: int          # plies since the last capture or pawn move

    def key(self):
        """Two positions are the same when their keys are: the halfmove clock does not count."""
        return self.board, self.white_to_move, self.rooks, self.en_passant


@dataclass(frozen=True)
class Move:
    from_square: int
    to_square: int         # castling is the king's move onto its own rook
    promotion: str = ''    # 'q', 'r', 'b' or 'n'


@dataclass(frozen=True)
class Proof:
    proven: bool           # the side can never be mated
    reason: str            # proven by 'material', 'lock', 'domino', 'stuck', 'deep' or 'rules'; not proven
                           # because the search met a 'mate', its last ply ('horizon'), or ran out of
                           # nodes ('budget')
    nodes: int             # the moves the searches played


# ---- The board ----

def man_of(kind, white):
    """White's 'n' is 'N'."""
    return kind.upper() if white else kind


def is_own(man, white):
    return man.isupper() if white else man.islower()


def at(board, file, rank):
    """The man on a file and rank: '.' when the square is empty, ' ' off the board."""
    return board[8 * rank + file] if 0 <= file < 8 and 0 <= rank < 8 else ' '


def count_on_dark(board, man):
    """The men on dark squares only; a1 is dark."""
    return sum(board[sq] == man and (sq % 8 + sq // 8) % 2 == 0 for sq in range(64))


def attacked(board, sq, by_white):
    """Does a man of White (by_white=True) or Black attack the square?"""
    file, rank = sq % 8, sq // 8
    behind = rank - 1 if by_white else rank + 1  # a white pawn attacks from one rank below
    pawn, knight, king, queen = (man_of(kind, by_white) for kind in 'pnkq')
    if at(board, file - 1, behind) == pawn or at(board, file + 1, behind) == pawn:
        return True
    if any(at(board, file + df, rank + dr) == knight for df, dr in KNIGHT_STEPS):
        return True
    for df, dr in KING_STEPS:
        f, r = file + df, rank + dr
        if at(board, f, r) == king:
            return True
        while at(board, f, r) == '.':
            f, r = f + df, r + dr
        if at(board, f, r) in (queen, man_of('b' if df and dr else 'r', by_white)):
            return True
    return False


def in_check(board, white):
    return attacked(board, board.index(man_of('k', white)), not white)


# ---- Moves ----

def targets(p, from_square):
    """The squares the man on from_square may move to, before asking whether its king is then in
    check, from a1 to h8."""
    board, white = p.board, p.white_to_move
    file, rank = from_square % 8, from_square // 8
    kind = board[from_square].lower()
    squares = []
    if kind == 'p':
        up = 1 if white else -1
        if at(board, file, rank + up) == '.':
            squares.append(from_square + 8 * up)
            if rank == (1 if white else 6) and at(board, file, rank + 2 * up) == '.':
                squares.append(from_square + 16 * up)
        for df in (-1, 1):
            man, to = at(board, file + df, rank + up), from_square + 8 * up + df
            if is_own(man, not white) or (man == '.' and to == p.en_passant):
                squares.append(to)
        return sorted(squares)
    for df, dr in STEPS[kind]:
        f, r = file + df, rank + dr
        if kind not in 'nk':
            while at(board, f, r) == '.':
                squares.append(8 * r + f)
                f, r = f + df, r + dr
        man = at(board, f, r)
        if man == '.' or is_own(man, not white):
            squares.append(8 * r + f)
    if kind == 'k':
        squares += [rook for rook in p.rooks[0 if white else 2:][:2] if rook is not None]
    return sorted(squares)


def is_castling(p, m):
    return p.board[m.from_square].lower() == 'k' and is_own(p.board[m.to_square], p.white_to_move)


def move_men(p, m):
    """The board after a move."""
    board = list(p.board)
    man = board[m.from_square]
    rank = m.from_square // 8
    if is_castling(p, m):
        rook = board[m.to_square]
        king_side = m.to_square > m.from_square
        board[m.from_square] = board[m.to_square] = '.'
        board[8 * rank + (6 if king_side else 2)] = man
        board[8 * rank + (5 if king_side else 3)] = rook
        return ''.join(board)
    if man in 'Pp' and m.from_square % 8 != m.to_square % 8 and board[m.to_square] == '.':
        board[8 * rank + m.to_square % 8] = '.'  # the pawn taken en passant
    board[m.from_square] = '.'
    board[m.to_square] = man_of(m.promotion, p.white_to_move) if m.promotion else man
    return ''.join(board)


def may_castle(p, king, rook):
    """May the king castle with the rook on `rook`? Between the squares the two leave and reach
    nothing else may stand, and the king may not start, pass or land on an attacked square."""
    rank = king // 8
    king_to, rook_to = (8 * rank + 6, 8 * rank + 5) if rook > king else (8 * rank + 2, 8 * rank + 3)
    king_path = range(min(king, king_to), max(king, king_to) + 1)
    rook_path = range(min(rook, rook_to), max(rook, rook_to) + 1)
    if any(p.board[sq] != '.' and sq not in (king, rook) for sq in (*king_path, *rook_path)):
        return False
    return not any(attacked(p.board, sq, not p.white_to_move) for sq in king_path)


def is_legal(p, m):
    if is_castling(p, m) and not may_castle(p, m.from_square, m.to_square):
        return False
    return not in_check(move_men(p, m), p.white_to_move)


def legal_moves(p):
    """The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. They
    are found one by one, as they are asked for."""
    for from_square in range(64):
        if not is_own(p.board[from_square], p.white_to_move):
            continue
        for to_square in targets(p, from_square):
            m = Move(from_square, to_square)
            if not is_legal(p, m):
                continue
            if p.board[from_square] in 'Pp' and to_square // 8 in (0, 7):
                for kind in 'qrbn':
                    yield Move(from_square, to_square, kind)
            else:
                yield m


def has_legal_move(p):
    return next(legal_moves(p), None) is not None


def can_capture_en_passant(p, square):
    """Can the side to move legally capture onto the en passant square?"""
    file, rank = square % 8, 4 if p.white_to_move else 3  # the rank its pawns capture from
    return any(at(p.board, file + df, rank) == man_of('p', p.white_to_move)
               and is_legal(p, Move(8 * rank + file + df, square)) for df in (-1, 1))


def after_move(p, m):
    """The position after a legal move."""
    man = p.board[m.from_square]
    pawn = man in 'Pp'
    capture = p.board[m.to_square] != '.' and not is_castling(p, m)
    # A castling right goes when its king moves, or its rook moves or is taken.
    rooks = list(p.rooks)
    for i in range(4):
        king_moved = man in 'Kk' and (i < 2) == p.white_to_move
        if king_moved or rooks[i] in (m.from_square, m.to_square):
            rooks[i] = None
    q = Position(move_men(p, m), not p.white_to_move, tuple(rooks), None,
                 0 if pawn or capture else p.halfmove + 1)
    if pawn and abs(m.to_square - m.from_square) == 16:
        passed = (m.from_square + m.to_square) // 2
        if can_capture_en_passant(q, passed):
            q = Position(q.board, q.white_to_move, q.rooks, passed, q.halfmove)
    return q


def perft(p, depth):
    """The number of lines of `depth` legal moves."""
    if depth == 0:
        return 1
    if depth == 1:
        return sum(1 for _ in legal_moves(p))
    return sum(perft(after_move(p, m), depth - 1) for m in legal_moves(p))


# ---- Reading a FEN ----

def number(field):
    """A field that must be a number or "-": its value (at most 9999), 0 for "-"."""
    if field == '-':
        return 0
    if not all(c in '0123456789' for c in field):
        raise ValueError('syntax')
    digits = field.lstrip('0') or '0'
    return int(digits) if len(digits) <= 4 else 9999


def read_castling(field, board):
    """The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
    rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
    stands on another file than the rights before it have given: both colours start alike."""
    rooks = [None] * 4
    king_file, rook_files = None, [None, None]  # king side, queen side
    for c in field.replace('-', ''):
        white, letter = c.isupper(), c.lower()
        first = 0 if white else 56
        row = board[first:first + 8]
        king, rook = row.find(man_of('k', white)), man_of('r', white)
        if king < 0:
            continue
        if letter == 'k':
            file = row.rfind(rook, king + 1)
        elif letter == 'q':
            file = row.find(rook, 0, king)
        else:
            file = 'abcdefgh'.index(letter)
        if file < 0 or row[file] != rook:
            continue
        side = 0 if file > king else 1
        if king_file not in (None, king) or rook_files[side] not in (None, file):
            continue
        king_file, rook_files[side] = king, file
        rooks[(0 if white else 2) + side] = first + file
    return tuple(rooks)


def material_problem(board):
    """Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set
    than missing pawns could have become (a bishop never changes colour); or pawns off their files
    by more captures than the other side has lost men. None when there is nothing of the kind."""
    men = {white: sum(is_own(man, white) for man in board) for white in (True, False)}
    for white in (True, False):
        pawns, queens, rooks, knights, bishops = (board.count(man_of(kind, white)) for kind in 'pqrnb')
        dark = count_on_dark(board, man_of('b', white))
        beyond = (queens - 1, rooks - 2, knights - 2, dark - 1, bishops - dark - 1)
        if pawns > 8:
            return 'pawns'
        if men[white] > 16:
            return 'pieces'
        if sum(max(0, n) for n in beyond) > 8 - pawns:
            return 'promo'
    for white in (True, False):
        # fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
        # the h-file, from the first j starting files, one pawn from each.
        fewest = [0] * 9
        for file in range(8):
            for _ in range(board[file::8].count(man_of('p', white))):
                following = [99]
                for j in range(1, 9):
                    following.append(min(following[j - 1], fewest[j - 1] + abs(file - (j - 1))))
                fewest = following
        if fewest[8] > 16 - men[not white]:
            return 'captures'
    return None


def safe_with(board, white, puts):
    """With these men put on the board, is the king of White (white=True) or Black out of check?"""
    changed = list(board)
    for square, man in puts:
        changed[square] = man
    return not in_check(''.join(changed), white)


def check_explained(p, en_passant=None, quiet=False):
    """Did the check on the side to move come from a last move? True when some move of the other
    side, the mover, made back, leaves the king out of check. With en_passant (a square), only the
    two-square advance it records; with quiet, only moves that leave the halfmove clock running."""
    b, white, mover = p.board, p.white_to_move, not p.white_to_move
    pawn = man_of('p', mover)
    up = 8 if mover else -8  # the way the mover's pawns go

    def safe(*puts):
        return safe_with(b, white, puts)

    if en_passant is not None:
        return safe((en_passant - up, pawn), (en_passant + up, '.'))
    men = sum(is_own(man, white) for man in b)
    # What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    # passant, and a pawn that promoted: each only if a man or a pawn is missing.
    taken = man_of('n', white) if men < 16 and not quiet else '.'
    passant, promoted = men < 16 and b.count(man_of('p', white)) < 8, b.count(pawn) < 8
    for to in range(64):
        man, kind = b[to], b[to].lower()
        if not is_own(man, mover):
            continue
        file, rank, behind = to % 8, to // 8, to - up
        height = rank if mover else 7 - rank  # the rank, counted from the mover's side
        promotion = promoted and kind != 'k' and height == 7
        if not quiet and (height >= 2 if kind == 'p' else promotion):
            # a pawn's advance, or its capture (promoting on the last rank)
            if b[behind] == '.' and safe((behind, pawn), (to, '.')):
                return True
            if (kind == 'p' and height == 3 and b[behind] == '.' and b[behind - up] == '.'
                    and safe((behind - up, pawn), (to, '.'))):
                return True
            for df in (-1, 1):
                if at(b, file + df, behind // 8) != '.':
                    continue
                if taken != '.' and safe((behind + df, pawn), (to, taken)):
                    return True
                if (kind == 'p' and passant and height == 5 and b[behind] == '.'
                        and safe((behind + df, pawn), (to, '.'), (behind, man_of('p', white)))):
                    return True
        if kind == 'p':
            continue
        for df, dr in STEPS[kind]:  # a piece's move
            f, r = file + df, rank + dr
            while at(b, f, r) == '.':
                if safe((8 * r + f, man), (to, taken)):
                    return True
                if kind in 'nk':
                    break
                f, r = f + df, r + dr
        if kind == 'k' and height == 0 and file in (2, 6):  # castling, from any files
            rook, first = to - 1 if file == 6 else to + 1, 8 * rank
            if b[rook] != man_of('r', mover):
                continue
            for kf in range(1, 7):
                for rf in range(kf + 1, 8) if file == 6 else range(kf):
                    king_from, rook_from = first + kf, first + rf
                    if any(b[sq] != '.' and sq not in (to, rook) for sq in (king_from, rook_from)):
                        continue
                    if safe((to, '.'), (rook, '.'), (king_from, man), (rook_from, b[rook])):
                        return True
    return False


def read_fen(fen, strict=True):
    """Reads a FEN. Raises ValueError with why it is refused: 'syntax', 'kings', 'pawnrank',
    'oppcheck', 'pawns', 'pieces', 'promo', 'captures' or 'checks' (the last five only when strict)."""
    # the fields; those after the side to move may be missing
    fields = fen.split()
    if len(fields) < 2:
        raise ValueError('syntax')
    placement, side, castling, ep, halfmove, fullmove = (fields + ['-'] * 4)[:6]

    # the board
    rows = placement.split('/')
    if len(rows) != 8:
        raise ValueError('syntax')
    board = ''
    for row in reversed(rows):
        if not all(c in 'pnbrqkPNBRQK12345678' for c in row):
            raise ValueError('syntax')
        squares = ''.join('.' * int(c) if c.isdigit() else c for c in row)
        if len(squares) != 8:
            raise ValueError('syntax')
        board += squares

    # the other fields
    if side not in ('w', 'b'):
        raise ValueError('syntax')
    if castling != '-' and not all(c in 'KQkqABCDEFGHabcdefgh' for c in castling):
        raise ValueError('syntax')
    if ep != '-' and not (len(ep) == 2 and ep[0] in 'abcdefgh' and ep[1] in '12345678'):
        raise ValueError('syntax')
    halfmove = number(halfmove)
    number(fullmove)
    if board.count('K') != 1 or board.count('k') != 1:
        raise ValueError('kings')
    if 'p' in (board[:8] + board[56:]).lower():
        raise ValueError('pawnrank')
    white = side == 'w'
    rooks = read_castling(castling, board)

    # The en passant square stands only behind a pawn that has just advanced two squares.
    square, up = None, 8 if white else -8
    if ep != '-' and ep[1] == ('6' if white else '3') and halfmove == 0:
        s = 8 * (int(ep[1]) - 1) + 'abcdefgh'.index(ep[0])
        if board[s] == '.' and board[s + up] == '.' and board[s - up] == man_of('p', not white):
            square = s

    p = Position(board, white, rooks, None, halfmove)
    if in_check(board, not white):
        raise ValueError('oppcheck')
    if strict:
        problem = material_problem(board)
        if problem:
            raise ValueError(problem)
        if square is not None and not check_explained(p, en_passant=square):
            square = None
        if (square is None and in_check(board, white)
                and not (halfmove > 0 and check_explained(p, quiet=True))):
            if not check_explained(p):
                raise ValueError('checks')
            halfmove = 0  # only a capture or a pawn move gives this check: the clock starts again
    if square is not None and not can_capture_en_passant(p, square):
        square = None
    return Position(board, white, rooks, square, halfmove)


# ---- The static tests ----

def material_test(p, white):
    """1. The material test: has the side that would mate too little material to mate at all?"""
    b, mater = p.board, not white
    queens, rooks, knights, bishops, pawns = (b.count(man_of(kind, mater)) for kind in 'qrnbp')
    if queens + rooks > 0:
        return False
    if knights + bishops == 0:
        return pawns == 0  # a king, or a king and pawns
    if 'P' in b or 'p' in b:
        return False
    own_rooks, own_knights, own_bishops = (b.count(man_of(kind, white)) for kind in 'rnb')
    if knights > 0:  # one knight: the king must have a bishop, a knight or a rook of its own in its way
        return knights == 1 and bishops == 0 and own_knights + own_bishops + own_rooks == 0
    # bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    dark, own_dark = count_on_dark(b, man_of('b', mater)), count_on_dark(b, man_of('b', white))
    if 0 < dark < bishops:
        return False
    return own_knights == 0 and (own_bishops - own_dark if dark > 0 else own_dark) == 0


def pieces_of(p):
    """2. What the lock detector (lock.py) reads from this position."""
    sets = (sum(1 << sq for sq in range(64) if p.board[sq] == man) for man in 'PpKkBbNnRrQq')
    return lock.Pieces(*sets, white_to_move=p.white_to_move, en_passant=p.en_passant is not None,
                       white_castles=p.rooks[:2] != (None, None), black_castles=p.rooks[2:] != (None, None))


def static_tests(p, white):
    return material_test(p, white) or lock.locked(pieces_of(p), white)


def tests_change(p, q):
    """Can the move from p to q have changed what the static tests say? A capture or a pawn move can,
    a move while an en passant capture stood, and a step out of a pawn's check. While an en passant
    capture stands they are not asked."""
    if q.en_passant is not None:
        return False
    king = p.board.index(man_of('k', p.white_to_move))
    ahead, pawn = king // 8 + (1 if p.white_to_move else -1), man_of('p', not p.white_to_move)
    pawn_check = pawn in (at(p.board, king % 8 - 1, ahead), at(p.board, king % 8 + 1, ahead))
    return q.halfmove == 0 or p.en_passant is not None or pawn_check


# ---- The searches ----

class Search:
    """What a search keeps: the moves it may play and has played, why it fails, once it does, and the
    positions it has met. drawn: the positions where the repetition rule ends the game."""

    def __init__(self, white, budget, drawn=()):
        self.white, self.budget, self.drawn = white, budget, drawn
        self.nodes = 0
        self.reason = None
        self.seen = {}  # the positions met, by their keys, with their halfmove clocks

    def fails(self, reason):
        self.reason = reason
        return False

    def domino(self, p, depth, changed=False):
        """3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every
        line from this position end without a mate, within `depth` plies? changed: can the static tests
        say something new here?"""
        key = p.key()
        if key in self.drawn or key in self.seen:
            return True
        self.seen[key] = p.halfmove
        if changed and static_tests(p, self.white):
            return True
        if not has_legal_move(p):
            # a mate of the side asked about; if not, a stalemate or a mate of the other side
            return not in_check(p.board, self.white) or self.fails('mate')
        if depth == 0:
            return self.fails('horizon')
        for m in legal_moves(p):
            if self.nodes == self.budget:
                return self.fails('budget')
            self.nodes += 1
            q = after_move(p, m)
            if not self.domino(q, depth - 1, tests_change(p, q)):
                return False
        return True

    def outlasts(self, p, move_rule, clock, dead):
        """6. The search under the move rule. A line lasts until the rule ends the game or a capture or a
        pawn move starts the clock again; what can follow that move the ladder says. Does every line
        from this position end without a mate, and with every such move leading where no mate can
        follow? clock: the bound (clock.py), or None; dead: the positions after such moves where
        none can."""
        key = p.key()
        if key in self.drawn or self.seen.get(key, move_rule) <= p.halfmove:
            return True  # met with as many plies left, or more
        self.seen[key] = p.halfmove
        left = move_rule - p.halfmove
        if clock and not clock.in_time(p.board, p.white_to_move, left):
            return True
        after = [after_move(p, m) for m in legal_moves(p)]
        for q in sorted(after, key=lambda q: q.halfmove > 0):  # the captures and pawn moves first
            if self.nodes >= self.budget:
                return self.fails('budget')
            self.nodes += 1
            if q.white_to_move == self.white and in_check(q.board, self.white) and not has_legal_move(q):
                return self.fails('mate')
            if q.halfmove > 0:
                if not self.outlasts(q, move_rule, clock, dead):
                    return False
            elif q.key() not in dead:
                proof = cannot_be_mated(q, self.white)
                self.nodes += proof.nodes
                if not proof.proven:
                    return self.fails('horizon')
                dead.add(q.key())
        return True


def stuck_mater(p, white):
    """4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
    of them a move after any move of the side asked about. Not asked while that side may castle, nor
    where the game is over."""
    if p.white_to_move != white or any(rook is not None for rook in (p.rooks[:2] if white else p.rooks[2:])):
        return False
    if any(man_of(kind, not white) in p.board for kind in 'nbrq'):
        return False
    return not any(has_legal_move(after_move(p, m)) for m in legal_moves(p))


def cannot_be_mated(p, white, move_rule=0, drawn=(), changed=True):
    """Can White (white=True) or Black never be mated, whatever legal moves are played?

    move_rule: the plies without a capture or a pawn move at which the game ends by itself (150 or
    100; 0: it does not). For a game: drawn, the keys of the positions where the repetition rule
    ends it, and changed, whether the static tests can say something new here."""
    if changed and material_test(p, white):
        return Proof(True, 'material', 0)
    pieces = pieces_of(p)
    if (changed and lock.locked(pieces, white)) or lock.stalemated_flagged(pieces, white):
        return Proof(True, 'lock', 0)
    first = Search(white, DOMINO_NODES)
    if first.domino(p, DOMINO_PLIES):
        return Proof(True, 'domino', first.nodes)
    last, nodes = first, first.nodes
    if first.reason != 'mate':
        if stuck_mater(p, white):
            return Proof(True, 'stuck', nodes)
        last = Search(white, DEEP_NODES)
        proven = last.domino(p, DEEP_PLIES)
        nodes += last.nodes
        if proven:
            return Proof(True, 'deep', nodes)
    elif nodes == 0:
        return Proof(False, 'mate', 0)  # mated already
    if move_rule and p.halfmove + RULE_PLIES >= move_rule:
        last = Search(white, RULE_NODES, drawn)
        castling = any(rook is not None for rook in p.rooks)
        proven = p.halfmove >= move_rule or last.outlasts(p, move_rule, None if castling else Clock(p.board, white), set())
        nodes += min(last.nodes, RULE_NODES)
    elif drawn:
        last = Search(white, DOMINO_NODES if first.reason == 'mate' else DEEP_NODES, drawn)
        proven = last.domino(p, DEEP_PLIES)
        nodes += last.nodes
    else:
        proven = False
    return Proof(proven, 'rules' if proven else last.reason, nodes)


# ---- A game ----

class Game:
    """A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
    fifty_moves; and at fivefold repetition, or at threefold with threefold."""

    def __init__(self, position, fifty_moves=False, threefold=False):
        self.position = position
        self.fifty_moves, self.threefold = fifty_moves, threefold
        self.ply = 0                # plies played
        self.history = [position.key()]  # the positions since the last capture or pawn move
        self.repetitions = 1        # how many times the position has occurred
        self.white_down_at = None   # the ply at which each side was proven unable to mate
        self.black_down_at = None
        self.result = 'ongoing'     # until the game ends
        self._judge(changed=True)

    def play(self, move):
        """Plays a move and brings the result up to date; ValueError when it is not legal or the game
        is over."""
        if self.result != 'ongoing':
            raise ValueError('the game is over')
        if move not in legal_moves(self.position):
            raise ValueError('illegal move')
        before, self.position = self.position, after_move(self.position, move)
        self.ply += 1
        # A position before a capture or a pawn move can never come back.
        if self.position.halfmove == 0:
            self.history.clear()
        self.history.append(self.position.key())
        self.repetitions = self.history.count(self.position.key())
        self._judge(tests_change(before, self.position))

    def _judge(self, changed):
        """How the game stands now: checkmate and stalemate first, then the move rule, repetition, and
        last a dead position. Each side not yet proven unable to mate is asked about again, under the
        rules of the game. changed: can the static tests say something new?"""
        p = self.position
        if not has_legal_move(p):
            if not in_check(p.board, p.white_to_move):
                self.result = 'stalemate'
            else:
                self.result = 'black checkmates' if p.white_to_move else 'white checkmates'
            return
        move_rule, repetition = 100 if self.fifty_moves else 150, 3 if self.threefold else 5
        # the positions before this one that need to occur only once more
        before = self.history[:-1]
        drawn = {key for key in before if before.count(key) >= repetition - 1}
        if self.white_down_at is None and cannot_be_mated(p, False, move_rule, drawn, changed).proven:
            self.white_down_at = self.ply
        if self.black_down_at is None and cannot_be_mated(p, True, move_rule, drawn, changed).proven:
            self.black_down_at = self.ply
        if p.halfmove >= move_rule:
            self.result = '50-move rule' if self.fifty_moves else '75-move rule'
        elif self.repetitions >= repetition:
            self.result = 'threefold repetition' if self.threefold else 'fivefold repetition'
        elif self.white_down_at is not None and self.black_down_at is not None:
            self.result = 'dead position'

    def can_claim(self):
        """May the player to move claim a draw (the 50-move rule or threefold repetition)?"""
        return self.result == 'ongoing' and (self.position.halfmove >= 100 or self.repetitions >= 3)

    def verdict(self, white, resigns=False):
        """The result if the flag of White (white=True) or Black falls now, or that side resigns."""
        if self.result != 'ongoing':
            return self.result
        how = 'resignation' if resigns else 'time'
        opponent_down_at = self.black_down_at if white else self.white_down_at
        if opponent_down_at is not None:  # the opponent can never mate
            return 'draw on ' + how
        winner = 'black' if white else 'white'
        return winner + ' wins ' + ('by ' if resigns else 'on ') + how
