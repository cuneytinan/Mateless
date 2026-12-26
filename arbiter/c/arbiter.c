/* Mateless's arbiter, in its simplest form.

   Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
   resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
   when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
   answers for one side of a position, "can it never be mated?", by three rungs, the cheapest first:

     1. the material test   the other side has too little material to mate at all;
     2. the lock detector   pawns, kings and bishops form a structure that no move can open (lock.c);
     3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                            played in all, in a stalemate or in a position that a rung above proves.

   Sound, not complete: what it proves is certain. What it does not prove stays open: the search
   met a mate (then the side can be mated), or it reached its last ply or its budget (then the
   answer is unknown, and the side's opponent is taken to be able to mate).

   A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
   since every later position is reached from this one by legal moves. The game also counts
   repetitions and ends at the move rule and the repetition rule.

   Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, each
   static test asked only after a move that can change its answer. This version leaves all of that
   out. The answers are the same, and so are the numbers of moves the search plays. */
#include "arbiter.h"
#include "lock.h"

#include <stdlib.h>
#include <string.h>

typedef uint64_t Set;   /* a set of squares, as in lock.c */

const char *const REASON_NAMES[] = {"material", "lock", "domino", "mate", "horizon", "budget"};
const char *const RESULT_NAMES[] = {
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"};

#define DOMINO_PLIES 3
#define DOMINO_NODES 10

static const int KNIGHT_STEPS[8][2] = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
static const int KING_STEPS[8][2] = {{1, 0}, {1, 1}, {0, 1}, {-1, 1}, {-1, 0}, {-1, -1}, {0, -1}, {1, -1}};   /* odd: diagonal */

/* ---- The board ---- */

static bool is_white(char man) { return man >= 'A' && man <= 'Z'; }
static bool is_black(char man) { return man >= 'a' && man <= 'z'; }
static bool is_own(char man, bool white) { return white ? is_white(man) : is_black(man); }
static char kind(char man) { return is_white(man) ? man + ('a' - 'A') : man; }             /* 'N' and 'n' are both 'n' */
static char man_of(char kind, bool white) { return white ? kind - ('a' - 'A') : kind; }    /* White's 'n' is 'N' */

/* The man on a file and rank: '.' when the square is empty, ' ' off the board. */
static char at(const char board[64], int file, int rank) {
    return file >= 0 && file < 8 && rank >= 0 && rank < 8 ? board[8 * rank + file] : ' ';
}

static int square_of(const char board[64], char man) {
    for (int sq = 0; sq < 64; sq++) if (board[sq] == man) return sq;
    return NONE;
}

static int count(const char board[64], char man) {
    int n = 0;
    for (int sq = 0; sq < 64; sq++) if (board[sq] == man) n++;
    return n;
}

/* The men on dark squares only; a1 is dark. */
static int count_on_dark(const char board[64], char man) {
    int n = 0;
    for (int sq = 0; sq < 64; sq++) if (board[sq] == man && (sq % 8 + sq / 8) % 2 == 0) n++;
    return n;
}

/* Does a man of White (by_white = true) or Black attack the square? */
static bool attacked(const char board[64], int sq, bool by_white) {
    int file = sq % 8, rank = sq / 8;
    int behind = by_white ? rank - 1 : rank + 1;   /* a white pawn attacks from one rank below */
    char pawn = man_of('p', by_white);
    if (at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn) return true;
    for (int i = 0; i < 8; i++) {
        if (at(board, file + KNIGHT_STEPS[i][0], rank + KNIGHT_STEPS[i][1]) == man_of('n', by_white)) return true;
        int df = KING_STEPS[i][0], dr = KING_STEPS[i][1], f = file + df, r = rank + dr;
        if (at(board, f, r) == man_of('k', by_white)) return true;
        while (at(board, f, r) == '.') { f += df; r += dr; }
        char man = at(board, f, r);
        if (man == man_of('q', by_white) || man == man_of(i % 2 ? 'b' : 'r', by_white)) return true;
    }
    return false;
}

static bool in_check(const char board[64], bool white) {
    return attacked(board, square_of(board, man_of('k', white)), !white);
}

/* ---- Moves ---- */

/* The squares the man on `from` may move to, before asking whether its king is then in check. */
static Set targets(const Position *p, int from) {
    const char *board = p->board;
    bool white = p->white_to_move;
    int file = from % 8, rank = from / 8;
    char k = kind(board[from]);
    Set set = 0;
    if (k == 'p') {
        int up = white ? 1 : -1;
        if (at(board, file, rank + up) == '.') {
            set |= 1ULL << (from + 8 * up);
            if (rank == (white ? 1 : 6) && at(board, file, rank + 2 * up) == '.') set |= 1ULL << (from + 16 * up);
        }
        for (int df = -1; df <= 1; df += 2) {
            char man = at(board, file + df, rank + up);
            int to = from + 8 * up + df;
            if (is_own(man, !white) || (man == '.' && to == p->en_passant)) set |= 1ULL << to;
        }
        return set;
    }
    for (int i = 0; i < 8; i++) {
        if ((k == 'r' && i % 2) || (k == 'b' && i % 2 == 0)) continue;
        const int *step = k == 'n' ? KNIGHT_STEPS[i] : KING_STEPS[i];
        int f = file + step[0], r = rank + step[1];
        if (k != 'n' && k != 'k')
            while (at(board, f, r) == '.') { set |= 1ULL << (8 * r + f); f += step[0]; r += step[1]; }
        char man = at(board, f, r);
        if (man == '.' || is_own(man, !white)) set |= 1ULL << (8 * r + f);
    }
    if (k == 'k')
        for (int i = white ? 0 : 2, end = i + 2; i < end; i++)
            if (p->rooks[i] != NONE) set |= 1ULL << p->rooks[i];
    return set;
}

static bool is_castling(const Position *p, Move m) {
    return kind(p->board[m.from]) == 'k' && is_own(p->board[m.to], p->white_to_move);
}

/* The board after a move. */
static void move_men(const Position *p, Move m, char board[64]) {
    memcpy(board, p->board, 64);
    char man = board[m.from];
    int rank = m.from / 8;
    if (is_castling(p, m)) {
        char rook = board[m.to];
        bool king_side = m.to > m.from;
        board[m.from] = board[m.to] = '.';
        board[8 * rank + (king_side ? 6 : 2)] = man;
        board[8 * rank + (king_side ? 5 : 3)] = rook;
        return;
    }
    if (kind(man) == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.')
        board[8 * rank + m.to % 8] = '.';   /* the pawn taken en passant */
    board[m.from] = '.';
    board[m.to] = m.promotion ? man_of(m.promotion, p->white_to_move) : man;
}

/* May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
   else may stand, and the king may not start, pass or land on an attacked square. */
static bool may_castle(const Position *p, int king, int rook) {
    int rank = king / 8;
    int king_to = 8 * rank + (rook > king ? 6 : 2), rook_to = 8 * rank + (rook > king ? 5 : 3);
    for (int sq = 8 * rank; sq < 8 * rank + 8; sq++) {
        bool king_path = (sq >= king && sq <= king_to) || (sq <= king && sq >= king_to);
        bool rook_path = (sq >= rook && sq <= rook_to) || (sq <= rook && sq >= rook_to);
        if ((king_path || rook_path) && p->board[sq] != '.' && sq != king && sq != rook) return false;
        if (king_path && attacked(p->board, sq, !p->white_to_move)) return false;
    }
    return true;
}

static bool is_legal(const Position *p, Move m) {
    if (is_castling(p, m) && !may_castle(p, m.from, m.to)) return false;
    char board[64];
    move_men(p, m, board);
    return !in_check(board, p->white_to_move);
}

int legal_moves(const Position *p, Move moves[MAX_MOVES]) {
    int n = 0;
    for (int from = 0; from < 64; from++) {
        if (!is_own(p->board[from], p->white_to_move)) continue;
        Set set = targets(p, from);
        for (int to = 0; to < 64; to++) {
            Move m = {from, to, 0};
            if (!((set >> to) & 1) || !is_legal(p, m)) continue;
            if (kind(p->board[from]) == 'p' && (to < 8 || to >= 56)) {
                for (const char *c = "qrbn"; *c; c++) { m.promotion = *c; moves[n++] = m; }
            } else {
                moves[n++] = m;
            }
        }
    }
    return n;
}

/* Can the side to move legally capture onto the en passant square? */
static bool can_capture_en_passant(const Position *p, int square) {
    int rank = p->white_to_move ? 4 : 3;   /* the rank its pawns capture from */
    for (int df = -1; df <= 1; df += 2) {
        Move m = {8 * rank + square % 8 + df, square, 0};
        if (at(p->board, square % 8 + df, rank) == man_of('p', p->white_to_move) && is_legal(p, m)) return true;
    }
    return false;
}

Position after_move(const Position *p, Move m) {
    Position q = *p;
    char man = p->board[m.from];
    bool pawn = kind(man) == 'p', capture = p->board[m.to] != '.' && !is_castling(p, m);
    move_men(p, m, q.board);
    q.white_to_move = !p->white_to_move;
    /* A castling right goes when its king moves, or its rook moves or is taken. */
    for (int i = 0; i < 4; i++) {
        bool king_moved = kind(man) == 'k' && (i < 2) == p->white_to_move;
        if (king_moved || q.rooks[i] == m.from || q.rooks[i] == m.to) q.rooks[i] = NONE;
    }
    q.halfmove = pawn || capture ? 0 : p->halfmove + 1;
    q.en_passant = NONE;
    if (pawn && abs(m.to - m.from) == 16 && can_capture_en_passant(&q, (m.from + m.to) / 2))
        q.en_passant = (m.from + m.to) / 2;
    return q;
}

long long perft(const Position *p, int depth) {
    if (depth == 0) return 1;
    Move moves[MAX_MOVES];
    int n = legal_moves(p, moves);
    if (depth == 1) return n;
    long long total = 0;
    for (int i = 0; i < n; i++) {
        Position q = after_move(p, moves[i]);
        total += perft(&q, depth - 1);
    }
    return total;
}

static bool same_position(const Position *a, const Position *b) {
    return memcmp(a->board, b->board, 64) == 0 && a->white_to_move == b->white_to_move &&
           memcmp(a->rooks, b->rooks, sizeof a->rooks) == 0 && a->en_passant == b->en_passant;
}

/* ---- Reading a FEN ---- */

static bool all_in(const char *s, const char *allowed) { return s[strspn(s, allowed)] == 0; }

/* A field that must be a number, "-" or missing: its value (at most 9999), 0 when it is not given,
   or NONE when it is malformed. */
static int number(const char *field) {
    if (!field || strcmp(field, "-") == 0) return 0;
    if (!all_in(field, "0123456789")) return NONE;
    int n = 0;
    for (; *field; field++) {
        n = 10 * n + (*field - '0');
        if (n > 9999) n = 9999;
    }
    return n;
}

/* The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
   rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
   stands on another file than the rights before it have given: both colours start alike. */
static void read_castling(const char *field, Position *p) {
    int king_file = NONE, rook_files[2] = {NONE, NONE};   /* king side, queen side */
    for (; *field && *field != '-'; field++) {
        bool white = is_white(*field);
        char letter = kind(*field), rook = man_of('r', white);
        int first = white ? 0 : 56, king = square_of(p->board, man_of('k', white)) - first, file = NONE;
        if (king < 0 || king > 7) continue;
        if (letter == 'k') { for (int f = king + 1; f < 8; f++) if (p->board[first + f] == rook) file = f; }
        else if (letter == 'q') { for (int f = king - 1; f >= 0; f--) if (p->board[first + f] == rook) file = f; }
        else if (p->board[first + letter - 'a'] == rook) file = letter - 'a';
        if (file == NONE) continue;
        int side = file > king ? 0 : 1;
        if (king_file != NONE && king_file != king) continue;
        if (rook_files[side] != NONE && rook_files[side] != file) continue;
        king_file = king;
        rook_files[side] = file;
        p->rooks[(white ? 0 : 2) + side] = first + file;
    }
}

/* Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
   missing pawns could have become (a bishop never changes colour); or pawns off their files by more
   captures than the other side has lost men. NULL when there is nothing of the kind. */
static const char *material_problem(const char board[64]) {
    int men[2] = {0, 0};   /* White's, Black's */
    for (int sq = 0; sq < 64; sq++) {
        if (is_white(board[sq])) men[0]++;
        if (is_black(board[sq])) men[1]++;
    }
    for (int c = 0; c < 2; c++) {
        bool white = c == 0;
        int pawns = count(board, man_of('p', white));
        int dark = count_on_dark(board, man_of('b', white)), light = count(board, man_of('b', white)) - dark;
        int beyond[5] = {count(board, man_of('q', white)) - 1, count(board, man_of('r', white)) - 2,
                         count(board, man_of('n', white)) - 2, dark - 1, light - 1};
        int extra = 0;
        for (int i = 0; i < 5; i++) if (beyond[i] > 0) extra += beyond[i];
        if (pawns > 8) return "pawns";
        if (men[c] > 16) return "pieces";
        if (extra > 8 - pawns) return "promo";
    }
    for (int c = 0; c < 2; c++) {
        /* fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
           the h-file, from the first j starting files, one pawn from each. */
        int fewest[9] = {0};
        for (int file = 0; file < 8; file++)
            for (int rank = 1; rank < 7; rank++) {
                if (board[8 * rank + file] != man_of('p', c == 0)) continue;
                int next[9] = {99};
                for (int j = 1; j <= 8; j++) {
                    int here = fewest[j - 1] + abs(file - (j - 1));
                    next[j] = here < next[j - 1] ? here : next[j - 1];
                }
                memcpy(fewest, next, sizeof next);
            }
        if (fewest[8] > 16 - men[1 - c]) return "captures";
    }
    return NULL;
}

/* A man put on a square. */
typedef struct { int square; char man; } Put;

/* With these men put on the board, is the king of White (white = true) or Black out of check? */
static bool safe_with(const char board[64], bool white, int n, const Put *puts) {
    char b[64];
    memcpy(b, board, 64);
    for (int i = 0; i < n; i++) b[puts[i].square] = puts[i].man;
    return !in_check(b, white);
}

/* Did the check on the side to move come from a last move? True when some move of the other side,
   the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
   advance it records; with quiet, only moves that leave the halfmove clock running. */
static bool check_explained(const Position *p, int en_passant, bool quiet) {
    const char *b = p->board;
    bool white = p->white_to_move, mover = !white;
    int up = mover ? 8 : -8;   /* the way the mover's pawns go */
    if (en_passant != NONE)
        return safe_with(b, white, 2, (Put[]){{en_passant - up, man_of('p', mover)}, {en_passant + up, '.'}});
    int men = 0;
    for (int sq = 0; sq < 64; sq++) if (is_own(b[sq], white)) men++;
    /* What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
       passant, and a pawn that promoted: each only if a man or a pawn is missing. */
    char taken = men < 16 && !quiet ? man_of('n', white) : '.';
    bool passant = men < 16 && count(b, man_of('p', white)) < 8, promoted = count(b, man_of('p', mover)) < 8;
    for (int to = 0; to < 64; to++) {
        if (!is_own(b[to], mover)) continue;
        char man = b[to], k = kind(man), pawn = man_of('p', mover);
        int file = to % 8, rank = to / 8, behind = to - up;
        int height = mover ? rank : 7 - rank;   /* the rank, counted from the mover's side */
        bool promotion = promoted && k != 'k' && height == 7;
        if (!quiet && (k == 'p' ? height >= 2 : promotion)) {
            /* a pawn's advance, or its capture (promoting on the last rank) */
            if (b[behind] == '.' && safe_with(b, white, 2, (Put[]){{behind, pawn}, {to, '.'}})) return true;
            if (k == 'p' && height == 3 && b[behind] == '.' && b[behind - up] == '.' &&
                safe_with(b, white, 2, (Put[]){{behind - up, pawn}, {to, '.'}})) return true;
            for (int df = -1; df <= 1; df += 2) {
                if (at(b, file + df, behind / 8) != '.') continue;
                if (taken != '.' && safe_with(b, white, 2, (Put[]){{behind + df, pawn}, {to, taken}})) return true;
                if (k == 'p' && passant && height == 5 && b[behind] == '.' &&
                    safe_with(b, white, 3, (Put[]){{behind + df, pawn}, {to, '.'}, {behind, man_of('p', white)}})) return true;
            }
        }
        if (k == 'p') continue;
        for (int i = 0; i < 8; i++) {   /* a piece's move */
            if ((k == 'r' && i % 2) || (k == 'b' && i % 2 == 0)) continue;
            const int *step = k == 'n' ? KNIGHT_STEPS[i] : KING_STEPS[i];
            for (int f = file + step[0], r = rank + step[1]; at(b, f, r) == '.'; f += step[0], r += step[1]) {
                if (safe_with(b, white, 2, (Put[]){{8 * r + f, man}, {to, taken}})) return true;
                if (k == 'n' || k == 'k') break;
            }
        }
        if (k == 'k' && height == 0 && (file == 2 || file == 6)) {   /* castling, from any files */
            int rook = file == 6 ? to - 1 : to + 1, first = 8 * rank;
            if (b[rook] != man_of('r', mover)) continue;
            for (int kf = 1; kf <= 6; kf++)
                for (int rf = 0; rf <= 7; rf++) {
                    if (file == 6 ? rf <= kf : rf >= kf) continue;
                    int king_from = first + kf, rook_from = first + rf;
                    if (b[king_from] != '.' && king_from != to && king_from != rook) continue;
                    if (b[rook_from] != '.' && rook_from != to && rook_from != rook) continue;
                    if (safe_with(b, white, 4, (Put[]){{to, '.'}, {rook, '.'}, {king_from, man}, {rook_from, man_of('r', mover)}})) return true;
                }
        }
    }
    return false;
}

/* read_fen on a copy of the FEN, which it cuts into its fields. */
static const char *read_fields(char *text, bool strict, Position *p) {
    char *fields[6] = {0};
    int n = 0;
    for (char *f = strtok(text, " \t\r\n\v\f"); f && n < 6; f = strtok(NULL, " \t\r\n\v\f")) fields[n++] = f;
    if (n < 2) return "syntax";

    /* the board */
    memset(p->board, '.', 64);
    int rank = 7, file = 0;
    for (const char *c = fields[0]; *c; c++) {
        if (*c == '/') {
            if (file != 8 || rank == 0) return "syntax";
            rank--;
            file = 0;
        } else if (*c >= '1' && *c <= '8') {
            file += *c - '0';
        } else {
            if (!strchr("pnbrqkPNBRQK", *c) || file > 7) return "syntax";
            p->board[8 * rank + file++] = *c;
        }
    }
    if (file != 8 || rank != 0) return "syntax";

    /* the other fields; those after the side to move may be missing */
    const char *castling = fields[2] ? fields[2] : "-", *ep = fields[3] ? fields[3] : "-";
    if (strcmp(fields[1], "w") != 0 && strcmp(fields[1], "b") != 0) return "syntax";
    if (strcmp(castling, "-") != 0 && !all_in(castling, "KQkqABCDEFGHabcdefgh")) return "syntax";
    if (strcmp(ep, "-") != 0 && (strlen(ep) != 2 || !strchr("abcdefgh", ep[0]) || !strchr("12345678", ep[1]))) return "syntax";
    p->white_to_move = fields[1][0] == 'w';
    p->halfmove = number(fields[4]);
    if (p->halfmove == NONE || number(fields[5]) == NONE) return "syntax";
    if (count(p->board, 'K') != 1 || count(p->board, 'k') != 1) return "kings";
    for (int f = 0; f < 8; f++)
        if (kind(p->board[f]) == 'p' || kind(p->board[56 + f]) == 'p') return "pawnrank";
    for (int i = 0; i < 4; i++) p->rooks[i] = NONE;
    read_castling(castling, p);

    /* The en passant square stands only behind a pawn that has just advanced two squares. */
    bool white = p->white_to_move;
    int square = NONE, up = white ? 8 : -8;
    if (ep[0] != '-' && ep[1] == (white ? '6' : '3') && p->halfmove == 0) {
        int s = 8 * (ep[1] - '1') + ep[0] - 'a';
        if (p->board[s] == '.' && p->board[s + up] == '.' && p->board[s - up] == man_of('p', !white)) square = s;
    }

    if (in_check(p->board, !white)) return "oppcheck";
    if (strict) {
        const char *problem = material_problem(p->board);
        if (problem) return problem;
        if (square != NONE && !check_explained(p, square, false)) square = NONE;
        if (square == NONE && in_check(p->board, white) && !(p->halfmove > 0 && check_explained(p, NONE, true))) {
            if (!check_explained(p, NONE, false)) return "checks";
            p->halfmove = 0;   /* only a capture or a pawn move gives this check: the clock starts again */
        }
    }
    p->en_passant = NONE;
    if (square != NONE && can_capture_en_passant(p, square)) p->en_passant = square;
    return NULL;
}

const char *read_fen(const char *fen, bool strict, Position *p) {
    char *text = malloc(strlen(fen) + 1);
    if (!text) return "syntax";
    strcpy(text, fen);
    const char *problem = read_fields(text, strict, p);
    free(text);
    return problem;
}

/* ---- The three rungs ---- */

/* 1. The material test: has the side that would mate too little material to mate at all? */
static bool material_test(const Position *p, bool white) {
    const char *b = p->board;
    bool mater = !white;
    if (count(b, man_of('q', mater)) + count(b, man_of('r', mater)) > 0) return false;
    int knights = count(b, man_of('n', mater)), bishops = count(b, man_of('b', mater));
    if (knights + bishops == 0) return count(b, man_of('p', mater)) == 0;   /* a king, or a king and pawns */
    if (count(b, 'P') + count(b, 'p') > 0) return false;
    int own_knights = count(b, man_of('n', white)), own_bishops = count(b, man_of('b', white));
    if (knights > 0)   /* one knight: the king must have a bishop, a knight or a rook of its own in its way */
        return knights == 1 && bishops == 0 && own_knights + own_bishops + count(b, man_of('r', white)) == 0;
    /* bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way */
    int dark = count_on_dark(b, man_of('b', mater)), own_dark = count_on_dark(b, man_of('b', white));
    if (dark > 0 && dark < bishops) return false;
    return own_knights == 0 && (dark > 0 ? own_bishops - own_dark : own_dark) == 0;
}

/* 2. The lock detector (lock.c), on this position. */
static bool lock_test(const Position *p, bool white) {
    Pieces s = {0};
    for (int sq = 0; sq < 64; sq++) {
        Set bit = 1ULL << sq;
        switch (p->board[sq]) {
        case '.': break;
        case 'P': s.white_pawns |= bit; break;
        case 'p': s.black_pawns |= bit; break;
        case 'K': s.white_king |= bit; break;
        case 'k': s.black_king |= bit; break;
        case 'B': s.white_bishops |= bit; break;
        case 'b': s.black_bishops |= bit; break;
        default: s.others |= bit; break;   /* N R Q n r q */
        }
    }
    s.en_passant = p->en_passant != NONE;
    return lock_cannot_be_mated(&s, white);
}

/* 3. The Domino search, named for the chains of forced moves it mostly follows. It remembers no
   position: within 3 plies two lines can only meet at the last one. */
typedef struct {
    bool white;       /* the side asked about */
    int nodes;        /* the moves played so far */
    Reason reason;    /* why it fails, once it does */
} Search;

/* Does every line from this position end without a mate, within `depth` plies? */
static bool domino(Search *s, const Position *p, int depth) {
    Move moves[MAX_MOVES];
    int n = legal_moves(p, moves);
    if (n == 0) {   /* a mate of the side asked about; if not, a stalemate or a mate of the other side */
        if (!in_check(p->board, s->white)) return true;
        s->reason = MATE;
        return false;
    }
    if (depth == 0) { s->reason = HORIZON; return false; }
    for (int i = 0; i < n; i++) {
        if (s->nodes == DOMINO_NODES) { s->reason = BUDGET; return false; }
        s->nodes++;
        Position q = after_move(p, moves[i]);
        if (material_test(&q, s->white) || lock_test(&q, s->white)) continue;
        if (!domino(s, &q, depth - 1)) return false;
    }
    return true;
}

Proof cannot_be_mated(const Position *p, bool white) {
    if (material_test(p, white)) return (Proof){true, MATERIAL, 0};
    if (lock_test(p, white)) return (Proof){true, LOCK, 0};
    Search s = {white, 0, DOMINO};
    bool proven = domino(&s, p, DOMINO_PLIES);
    return (Proof){proven, s.reason, s.nodes};
}

/* ---- A game ---- */

/* How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
   a dead position. Each side not yet proven unable to mate is asked about again. */
static void judge(Game *g) {
    const Position *p = &g->position;
    Move moves[MAX_MOVES];
    if (legal_moves(p, moves) == 0) {
        if (!in_check(p->board, p->white_to_move)) g->result = STALEMATE;
        else g->result = p->white_to_move ? BLACK_MATES : WHITE_MATES;
        return;
    }
    if (g->white_down_at == NONE && cannot_be_mated(p, false).proven) g->white_down_at = g->ply;
    if (g->black_down_at == NONE && cannot_be_mated(p, true).proven) g->black_down_at = g->ply;
    if (p->halfmove >= (g->fifty_moves ? 100 : 150)) g->result = g->fifty_moves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
    else if (g->repetitions >= (g->threefold ? 3 : 5)) g->result = g->threefold ? THREEFOLD : FIVEFOLD;
    else if (g->white_down_at != NONE && g->black_down_at != NONE) g->result = DEAD_POSITION;
}

void game_start(Game *g, const Position *p, bool fifty_moves, bool threefold) {
    g->position = g->history[0] = *p;
    g->result = ONGOING;
    g->ply = 0;
    g->repetitions = g->length = 1;
    g->white_down_at = g->black_down_at = NONE;
    g->fifty_moves = fifty_moves;
    g->threefold = threefold;
    judge(g);
}

bool game_play(Game *g, Move m) {
    if (g->result != ONGOING) return false;
    Move moves[MAX_MOVES];
    bool legal = false;
    for (int i = legal_moves(&g->position, moves) - 1; i >= 0; i--)
        if (moves[i].from == m.from && moves[i].to == m.to && moves[i].promotion == m.promotion) legal = true;
    if (!legal) return false;
    g->position = after_move(&g->position, m);
    g->ply++;
    /* A position before a capture or a pawn move can never come back. */
    if (g->position.halfmove == 0) g->length = 0;
    g->history[g->length++] = g->position;
    g->repetitions = 0;
    for (int i = 0; i < g->length; i++)
        if (same_position(&g->history[i], &g->position)) g->repetitions++;
    judge(g);
    return true;
}

bool game_can_claim(const Game *g) {
    return g->result == ONGOING && (g->position.halfmove >= 100 || g->repetitions >= 3);
}

Result game_verdict(const Game *g, bool white, bool resigns) {
    if (g->result != ONGOING) return g->result;
    bool draw = (white ? g->black_down_at : g->white_down_at) != NONE;   /* the opponent can never mate */
    if (draw) return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
    if (white) return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
    return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
}
