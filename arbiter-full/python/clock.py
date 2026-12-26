"""Mateless's clock bound, in its simplest form.

Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
first, and the search (arbiter.py) need not look at that position's moves.

The answer is a lower bound: it never says "too late" of something that can come in time. Every
man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

  a mate       on some square the king can walk to, one man checks it and the men of the other side
               together cover every flight the pawns leave open, or a man of its own stands
               there. Each of them walks to the square it covers its share from.
  a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
  a pawn move  at once, or once the man in front of the pawn has stepped aside.

The two sides move in turns and either may wait, so the plies follow from the moves each side
needs.

Squares: a1 = 0, b1 = 1, ..., h8 = 63.
"""
FAR = 99        # the moves to a square a man never reaches
EXACT_MEN = 4   # with more men than this, the cover of a net is counted roughly

KNIGHT_STEPS = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
KING_STEPS = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
STEPS = {
    'n': KNIGHT_STEPS, 'k': KING_STEPS, 'q': KING_STEPS, 'r': KING_STEPS[0::2], 'b': KING_STEPS[1::2],
}


def is_own(man, white):
    return man.isupper() if white else man.islower()


def neighbours(sq):
    """The squares a king's step from sq."""
    return [8 * r + f for f, r in ((sq % 8 + df, sq // 8 + dr) for df, dr in KING_STEPS)
            if 0 <= f < 8 and 0 <= r < 8]


def line(moves, others, first):
    """The plies until one side has made `moves` moves, the last of them ending the line, and the
    other side `others` before it; first: the side that ends the line is to move."""
    return 2 * max(moves, others + 1) - 1 if first else 2 * max(moves, others)


class Clock:
    """The bound for the side asked about, White (white=True) or Black, on boards with these pawns and
    these men (64 letters, a1 first, '.' for an empty square)."""

    def __init__(self, board, white):
        self.white = white
        self.pawns = {sq: man for sq, man in enumerate(board) if man in 'Pp'}
        # the squares each side's pawns attack
        self.guarded = {side: {to for sq, man in self.pawns.items() if is_own(man, side)
                               for to in neighbours(sq) if to % 8 != sq % 8 and to // 8 - sq // 8 == (1 if side else -1)}
                        for side in (True, False)}
        self.counts = {man for man in 'PNBRQpnbrq' if self.leaves_a_mate(board.replace(man, '', 1))}
        self.attack_sets, self.distance_lists, self.help_lists, self.nets = {}, {}, {}, {}

    def leaves_a_mate(self, men):
        """A capture does not count when it leaves the other side a bare king, or one knight or bishop
        against a bare king. men: those left after it."""
        other = [man for man in men if is_own(man, not self.white) and man not in 'Kk']
        own = [man for man in men if is_own(man, self.white) and man not in 'Kk']
        return len(other) > 1 or (len(other) == 1 and not (other[0] in 'NBnb' and not own))

    def attacks(self, man, square):
        """The squares a man attacks: up to the first pawn, which it attacks too."""
        key = man, square
        if key not in self.attack_sets:
            squares = self.attack_sets[key] = set()
            kind = man.lower()
            for df, dr in STEPS[kind]:
                f, r = square % 8 + df, square // 8 + dr
                while 0 <= f < 8 and 0 <= r < 8:
                    squares.add(8 * r + f)
                    if kind in 'nk' or 8 * r + f in self.pawns:
                        break
                    f, r = f + df, r + dr
        return self.attack_sets[key]

    def distances(self, man, square):
        """The moves a man needs to every square: never onto a pawn, a king never onto a square an
        enemy pawn attacks."""
        key = man, square
        if key not in self.distance_lists:
            closed = self.guarded[not man.isupper()] if man in 'Kk' else ()
            d = self.distance_lists[key] = [FAR] * 64
            d[square] = 0
            queue = [square]
            for at in queue:
                for to in self.attacks(man, at):
                    if d[to] == FAR and to not in self.pawns and to not in closed:
                        d[to] = d[at] + 1
                        queue.append(to)
        return self.distance_lists[key]

    def in_time(self, board, white_to_move, plies):
        """Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of
        this board? False is certain; True is only "perhaps". Asked only without castling rights. (No en
        passant capture stands near the move rule: the pawn has just moved.)"""
        return self.exit_in_time(board, white_to_move, plies) or self.mate_in_time(board, white_to_move, plies)

    # ---- A capture or a pawn move ----

    def exit_in_time(self, board, white_to_move, plies):
        men = [(man, sq) for sq, man in enumerate(board) if man not in '.Pp']
        for sq, man in self.pawns.items():
            white = man == 'P'
            first = white_to_move != white  # the side that takes it is to move
            ahead = sq + (8 if white else -8)
            if ahead not in self.pawns and (2 if first or board[ahead] != '.' else 1) <= plies:
                return True  # it advances
            for to in (ahead - 1, ahead + 1):  # it takes a pawn
                if to in self.guarded[white] and to // 8 == ahead // 8 and is_own(self.pawns.get(to, '.'), not white):
                    if self.pawns[to] in self.counts and (2 if first else 1) <= plies:
                        return True
            if man in self.counts:  # a man takes it
                for taker, start in men:
                    if is_own(taker, not white) and any(
                            line(moves + 1, 0, first) <= plies and sq in self.attacks(taker, to)
                            for to, moves in enumerate(self.distances(taker, start)) if moves != FAR):
                        return True
        for man, sq in men:
            if man in 'Kk' or man not in self.counts:
                continue
            white = man.isupper()
            first = white_to_move != white
            own = self.distances(man, sq)
            for taker, start in men:  # a man takes it, on the way or on its square
                if is_own(taker, not white) and any(
                        to != start and moves != FAR and own[to] != FAR and line(moves, own[to], first) <= plies
                        for to, moves in enumerate(self.distances(taker, start))):
                    return True
            if any(own[to] != FAR and line(1, own[to], first) <= plies for to in self.guarded[not white]):
                return True  # a pawn takes it
        return False

    # ---- A mate ----

    def net(self, k):
        """The squares of the net round a king on k: k itself, then the flights the pawns leave open."""
        if k not in self.nets:
            self.nets[k] = [k] + [to for to in neighbours(k) if not is_own(self.pawns.get(to, '.'), self.white)
                                  and to not in self.guarded[not self.white]]
        return self.nets[k]

    def helps(self, man, square, k):
        """The ways a man on `square` can help in the net round a king on k, the fewest moves first: the
        moves it takes and the squares it then covers (bit i: square i of the net). A way that covers
        nothing more than one before it is left out. A king covers nothing from beside the other
        king, so it never gives the check."""
        key = man, square, k
        if key not in self.help_lists:
            net, d, ways = self.net(k), self.distances(man, square), []
            for to in sorted(range(64), key=d.__getitem__):
                if d[to] == FAR:
                    break
                if to == k or (man in 'Kk' and to in neighbours(k)):
                    continue
                attacks = self.attacks(man, to)
                covers = sum(1 << i for i, flight in enumerate(net) if flight in attacks)
                if all(covers & ~before for _, before in ways) and covers:
                    ways.append((d[to], covers))
            self.help_lists[key] = ways
        return self.help_lists[key]

    def covered(self, men, k, need, moves):
        """Can the men cover the squares `need` of the net round a king on k in so many moves in all?
        With more than EXACT_MEN men: can each square alone be covered by one of them?"""
        if not need:
            return True
        if len(men) > EXACT_MEN:
            return not need & ~sum_of(covers for man, sq in men for n, covers in self.helps(man, sq, k) if n <= moves)
        if not men:
            return False
        (man, square), *others = men
        if self.covered(others, k, need, moves):  # without the first man
            return True
        return any(n <= moves and covers & need and self.covered(others, k, need & ~covers, moves - n)
                   for n, covers in self.helps(man, square, k))

    def closes(self, men, own, k, need, king_moves, moves):
        """Can the net round a king on k close, `need` still open: men of the king's own side (own) may
        each stand on a flight, with king_moves moves left between them and the king; the other side
        has `moves`."""
        if not own:
            return self.covered(men, k, need, moves)
        (man, square), *others = own
        if self.closes(men, others, k, need, king_moves, moves):
            return True
        d = self.distances(man, square)
        return any(i > 0 and need >> i & 1 and d[flight] <= king_moves
                   and self.closes(men, others, k, need & ~(1 << i), king_moves - d[flight], moves)
                   for i, flight in enumerate(self.net(k)))

    def mate_in_time(self, board, white_to_move, plies):
        first = white_to_move != self.white  # the side that mates is to move
        moves = (plies + 1) // 2 if first else plies // 2  # the moves it has
        king_moves = moves - 1 if first else moves  # and the other side
        if moves < 1:
            return False
        men = [(man, sq) for sq, man in enumerate(board) if man != '.' and man not in 'Pp']
        other = [m for m in men if is_own(m[0], not self.white)]
        own = [m for m in men if is_own(m[0], self.white) and m[0] not in 'Kk']
        king = 'K' if self.white else 'k'
        for k, walk in enumerate(self.distances(king, board.index(king))):
            if walk <= king_moves and k not in self.guarded[not self.white]:
                if self.closes(other, own, k, (1 << len(self.net(k))) - 1, king_moves - walk, moves):
                    return True
        return False


def sum_of(sets):
    """The union of sets of bits."""
    union = 0
    for s in sets:
        union |= s
    return union
