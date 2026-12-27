"""Tests mateless.py on ../positions.tsv, ../games.tsv and ../perft.tsv:
python3 test.py [the folder of the three files]"""
import os
import sys

import mateless
from mateless import cannot_be_mated, game_can_claim, game_play, game_verdict, new_game, perft, read_fen

folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..')
wrong = 0
search = mateless.Search()
KINDS = {'q': mateless.QUEEN, 'r': mateless.ROOK, 'b': mateless.BISHOP, 'n': mateless.KNIGHT, '': 0}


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
    files = ['ABCDEFGHabcdefgh'[p.castling_rook[i] % 8 + (0 if i < 2 else 8)] for i in range(4) if p.castling >> i & 1]
    ep = '-' if p.en_passant < 0 else 'abcdefgh'[p.en_passant % 8] + str(p.en_passant // 8 + 1)
    return f'{"".join(files) or "-"} {ep} {p.halfmove}'


def proof_as(proof):
    if proof.proven != (proof.reason <= mateless.RULES):
        return 'proven and reason disagree'
    return f'{mateless.REASON_NAMES[proof.reason]} {proof.moves}'


def square(name):
    return 'abcdefgh'.index(name[0]) + 8 * (int(name[1]) - 1)


positions = lines('positions.tsv')
for fen, mode, read, *proofs in positions:
    try:
        p = read_fen(fen, mode[:6] == 'strict')
    except ValueError as error:
        check(fen, 'read', read, error)
        continue
    check(fen, 'read', read, read_as(p))
    if proofs:
@FULL@        move_rule = int(mode.split()[1]) if ' ' in mode else 0  # 'loose 150': asked under the 75-move rule
@END@        check(fen, 'White', proofs[0], proof_as(cannot_be_mated(search, p, True@RULE@)))
        check(fen, 'Black', proofs[1], proof_as(cannot_be_mated(search, p, False@RULE@)))

games = lines('games.tsv')
for fen, rules, moves, reps, claims, result, white_down, black_down, on_time, resigned in games:
    g = new_game(read_fen(fen), fifty_moves=rules[:2] == '50', threefold=rules[3] == '3')
    if game_play(g, 0, 0, 0):
        check(fen, 'a1a1', 'refused', 'played')
    got_reps, got_claims = str(g.repetitions), str(int(game_can_claim(g)))
    for m in moves.split() if moves != '-' else []:
        if not game_play(g, square(m[0:2]), square(m[2:4]), KINDS[m[4:]]):
            check(fen, 'move', m, 'not legal')
            break
        got_reps += str(g.repetitions)
        got_claims += str(int(game_can_claim(g)))
    left = [0] * mateless.MAX_MOVES
    if g.result != mateless.ONGOING and mateless.legal_moves(g.position, left) and game_play(g, left[0] & 63, left[0] >> 6 & 63, 0):
        check(fen, 'a move after the end', 'refused', 'played')
    check(fen, 'repetitions', reps, got_reps)
    check(fen, 'claims', claims, got_claims)
    check(fen, 'result', result, mateless.RESULT_NAMES[g.result])
    check(fen, 'White down at', white_down, g.white_down_at)
    check(fen, 'Black down at', black_down, g.black_down_at)
    check(fen, "White's flag falls", on_time, mateless.RESULT_NAMES[game_verdict(g, True, False)])
    check(fen, 'Black resigns', resigned, mateless.RESULT_NAMES[game_verdict(g, False, True)])

perfts = lines('perft.tsv')
for fen, depth, count in perfts:
    check(fen, 'perft', count, perft(read_fen(fen, strict=False), int(depth)))

print(f'python: {len(positions)} positions, {len(games)} games, {len(perfts)} perfts, {wrong} wrong')
sys.exit(1 if wrong else 0)
