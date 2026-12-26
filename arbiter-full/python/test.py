"""Tests arbiter.py on ../positions.tsv, ../games.tsv and ../perft.tsv:
python3 test.py [the folder of the three files]"""
import os
import sys

from arbiter import Game, Move, cannot_be_mated, legal_moves, perft, read_fen

folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..')
wrong = 0


def check(fen, what, expected, got):
    """One answer against the file's."""
    global wrong
    if str(got) != expected:
        wrong += 1
        if wrong <= 10:
            print(f'wrong: {fen}: {what}: expected {expected}, got {got}')


def lines(name):
    """The lines of a file that are not comments, cut at their tabs."""
    with open(os.path.join(folder, name), encoding='utf-8') as file:
        return [line.rstrip('\n').split('\t') for line in file if line.strip() and not line.startswith('#')]


def read_as(p):
    """What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock."""
    files = ['ABCDEFGHabcdefgh'[sq % 8 + (0 if i < 2 else 8)] for i, sq in enumerate(p.rooks) if sq is not None]
    ep = '-' if p.en_passant is None else 'abcdefgh'[p.en_passant % 8] + str(p.en_passant // 8 + 1)
    return f'{"".join(files) or "-"} {ep} {p.halfmove}'


def proof_as(proof):
    if proof.proven != (proof.reason not in ('mate', 'horizon', 'budget')):
        return 'proven and reason disagree'
    return f'{proof.reason} {proof.nodes}'


def square(name):
    return 'abcdefgh'.index(name[0]) + 8 * (int(name[1]) - 1)


def check_refused(fen, what, g, move):
    try:
        g.play(move)
    except ValueError:
        return
    check(fen, what, 'refused', 'played')


positions = lines('positions.tsv')
for fen, mode, read, *proofs in positions:
    try:
        p = read_fen(fen, mode[:6] == 'strict')
    except ValueError as error:
        check(fen, 'read', read, error)
        continue
    check(fen, 'read', read, read_as(p))
    if proofs:
        move_rule = int(mode.split()[1]) if ' ' in mode else 0  # 'loose 150': asked under the 75-move rule
        check(fen, 'White', proofs[0], proof_as(cannot_be_mated(p, True, move_rule)))
        check(fen, 'Black', proofs[1], proof_as(cannot_be_mated(p, False, move_rule)))

games = lines('games.tsv')
for fen, rules, moves, reps, claims, result, white_down, black_down, on_time, resigned in games:
    g = Game(read_fen(fen), fifty_moves=rules[:2] == '50', threefold=rules[3] == '3')
    check_refused(fen, 'a1a1', g, Move(0, 0))
    got_reps, got_claims = str(g.repetitions), str(int(g.can_claim()))
    try:
        for m in moves.split() if moves != '-' else []:
            g.play(Move(square(m[0:2]), square(m[2:4]), m[4:]))
            got_reps += str(g.repetitions)
            got_claims += str(int(g.can_claim()))
    except ValueError as error:
        check(fen, 'moves', moves, error)
        continue
    if g.result != 'ongoing':
        for m in list(legal_moves(g.position))[:1]:
            check_refused(fen, 'a move after the end', g, m)
    check(fen, 'repetitions', reps, got_reps)
    check(fen, 'claims', claims, got_claims)
    check(fen, 'result', result, g.result)
    check(fen, 'White down at', white_down, -1 if g.white_down_at is None else g.white_down_at)
    check(fen, 'Black down at', black_down, -1 if g.black_down_at is None else g.black_down_at)
    check(fen, "White's flag falls", on_time, g.verdict(True))
    check(fen, 'Black resigns', resigned, g.verdict(False, resigns=True))

perfts = lines('perft.tsv')
for fen, depth, count in perfts:
    check(fen, 'perft', count, perft(read_fen(fen, strict=False), int(depth)))

print(f'python: {len(positions)} positions, {len(games)} games, {len(perfts)} perfts, {wrong} wrong')
sys.exit(1 if wrong else 0)
