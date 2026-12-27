/* ==== 12. The ladder ==== */

/*<h>*/
/* An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played. */
typedef struct { bool proven; int reason, moves; } Proof;
/*</h>*/

static Proof answer(const Search *s, bool proven, int reason) {
    Proof a;
    a.proven = proven;
    a.reason = reason;
    a.moves = s->moves;
    return a;
}

/* Can White (white = true) or Black never be mated from p, whatever legal moves are played? */
#if FULL
Proof cannot_be_mated(Search *s, const Position *p, bool white, int move_rule) {
#else
Proof cannot_be_mated(Search *s, const Position *p, bool white) {
#endif
    int flagged = white ? WHITE : BLACK;
    s->moves = 0;
    if (material_test(p, flagged)) return answer(s, true, MATERIAL);
    if (lock_test(p, ask_bit(flagged)) != 0) return answer(s, true, LOCK);
#if FULL
    if (stalemated_side(p, flagged)) return answer(s, true, LOCK);
#endif
    copy_position(&s->position, p);
    bool proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s->moves = DOMINO_MOVES - s->budget;
    if (proven) return answer(s, true, DOMINO);
#if FULL
    int first = s->failure;
    if (first != MATE) {
        if (stuck_mater(p, flagged)) return answer(s, true, STUCK);
        proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
        s->moves += DEEP_MOVES - s->budget;
        if (proven) return answer(s, true, DEEP);
    }
    s->use_drawn = false;
    proven = run_rules(s, p, flagged, move_rule, first);
    if (proven) return answer(s, true, RULES);
#endif
    return answer(s, false, s->failure);
}

/* ==== 13. Reading a FEN ==== */

/* Why a FEN is refused; 0: it is read. */
enum { READ = 0, SYNTAX = 1, KINGS = 2, PAWN_RANK = 3, OPPONENT_IN_CHECK = 4, PAWNS = 5, PIECES = 6, PROMOTED = 7, CAPTURES = 8, CHECKS = 9 };
static const char *const FEN_ERRORS[10] = {"", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"};

/* Puts a man (or 0) on a square and returns the one that was there. */
static int put(Position *p, int sq, int man) {
    int before = p->board[sq];
    if (before != 0) {
        p->bb[before] ^= bit(sq);
        p->bb[before & WHITE] ^= bit(sq);
    }
    if (man != 0) {
        p->bb[man] |= bit(sq);
        p->bb[man & WHITE] |= bit(sq);
    }
    p->board[sq] = (U8)man;
    return before;
}

/* Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
   pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
   side has lost men. */
INLINE int beyond(int n, int start) { return n > start ? n - start : 0; }
static int material_problem(const Position *p) {
    for (int i = 0; i < 2; i++) {
        int us = i == 0 ? WHITE : BLACK, pawns = count(men(p, us | PAWN));
        U64 bishops = men(p, us | BISHOP);
        int extra = beyond(count(men(p, us | QUEEN)), 1) + beyond(count(men(p, us | ROOK)), 2) + beyond(count(men(p, us | KNIGHT)), 2) +
                    beyond(count(bishops & DARK_SQUARES), 1) + beyond(count(bishops & ~DARK_SQUARES), 1);
        if (pawns > 8) return PAWNS;
        if (count(men(p, us)) > 16) return PIECES;
        if (extra > 8 - pawns) return PROMOTED;
    }
    int fewest[9];   /* [j]: the fewest file changes for the pawns so far, from the first j starting files */
    for (int i = 0; i < 2; i++) {
        int us = i == 0 ? WHITE : BLACK;
        U64 pawns = men(p, us | PAWN), pawn_file = FILE_A;
        if ((north(fill_north(pawns, ALL)) & pawns) == 0) continue;   /* no two on one file: each may have stayed on its own */
        for (int j = 0; j < 9; j++) fewest[j] = 0;
        for (int file = 0; file < 8; file++) {
            int n = count(pawns & pawn_file);
            pawn_file = pawn_file << 1;
            for (int one = 0; one < n; one++) {
                int left = fewest[0];
                fewest[0] = 99;
                for (int j = 1; j < 9; j++) {
                    int away = file > j - 1 ? file - (j - 1) : j - 1 - file, here = left + away;
                    left = fewest[j];
                    fewest[j] = here < fewest[j - 1] ? here : fewest[j - 1];
                }
            }
        }
        if (fewest[8] > 16 - count(men(p, us ^ WHITE))) return CAPTURES;
    }
    return READ;
}

/* The men that check the king on `king`, of colour by. */
static U64 checkers(const Position *p, int king, int by) {
    U64 occ = occupied(p), queens = men(p, by | QUEEN);
    return ((by == WHITE ? black_pawn_from[king] : white_pawn_from[king]) & men(p, by | PAWN)) | (knight_from[king] & men(p, by | KNIGHT)) |
           (rook_from(king, occ) & (men(p, by | ROOK) | queens)) | (bishop_from(king, occ) & (men(p, by | BISHOP) | queens));
}

/* Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c? */
static bool safe_with(Position *p, int a, int man_a, int b, int man_b, int c, int man_c) {
    int old_a = put(p, a, man_a), old_b = put(p, b, man_b), old_c = c >= 0 ? put(p, c, man_c) : 0;
    bool safe = !in_check(p);
    if (c >= 0) put(p, c, old_c);
    put(p, b, old_b);
    put(p, a, old_a);
    return safe;
}

/* Would a move of the man on s that filled the squares `filled` take every check of `checking` away? */
static bool answers_all(int king, U64 checking, int s, U64 filled) {
    U64 rest = checking & ~bit(s);
    while (rest != 0) {
        if ((between[king << 6 | lsb(rest)] & filled) == 0) return false;
        rest &= rest - 1;
    }
    return true;
}

/* Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
   back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
   the halfmove clock running. */
static bool check_explained(Position *p, int en_passant, bool quiet) {
    int side = p->side, mover = side ^ WHITE, king = king_square(p, side);
    bool white = mover == WHITE;
    int up = white ? 8 : -8, first = white ? 0 : 7;
    if (en_passant != NO_SQUARE) return safe_with(p, en_passant - up, mover | PAWN, en_passant + up, 0, -1, 0);
    U64 checking = checkers(p, king, mover), all = men(p, mover), empty = ~occupied(p);
    /* what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
       pawn that promoted: each only if one is missing */
    bool missing = count(men(p, side)) < 16, passant = missing && count(men(p, side | PAWN)) < 8, promoted = count(men(p, mover | PAWN)) < 8;
    int taken = missing && !quiet ? side | KNIGHT : 0;
    while (all != 0) {
        int s = lsb(all), man = p->board[s], kind = man & 7, file = s & 7, rank = white ? s >> 3 : 7 - (s >> 3), one = s - up;
        all &= all - 1;
        if (!quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7)) {   /* a pawn's advance or capture */
            bool free = (empty & bit(one)) != 0;
            if (free && answers_all(king, checking, s, bit(one)) && safe_with(p, one, mover | PAWN, s, 0, -1, 0)) return true;
            if (free && kind == PAWN && rank == 3 && (empty & bit(one - up)) != 0 && answers_all(king, checking, s, bit(one - up)) &&
                safe_with(p, one - up, mover | PAWN, s, 0, -1, 0)) return true;
            for (int side_step = -1; side_step <= 1; side_step += 2) {
                int x = one + side_step;
                if (file + side_step < 0 || file + side_step > 7 || (empty & bit(x)) == 0) continue;
                if (taken != 0 && answers_all(king, checking, s, bit(x)) && safe_with(p, x, mover | PAWN, s, taken, -1, 0)) return true;
                if (kind == PAWN && passant && rank == 5 && free && answers_all(king, checking, s, bit(x) | bit(one)) &&
                    safe_with(p, x, mover | PAWN, s, 0, one, side | PAWN)) return true;
            }
        }
        if (kind == PAWN) continue;
        U64 from = king_from[s];   /* a piece's move */
        if (kind == KNIGHT) from = knight_from[s];
        if (kind == BISHOP) from = bishop_from(s, occupied(p));
        if (kind == ROOK) from = rook_from(s, occupied(p));
        if (kind == QUEEN) from = rook_from(s, occupied(p)) | bishop_from(s, occupied(p));
        from &= empty;
        while (from != 0) {
            int x = lsb(from);
            from &= from - 1;
            if (answers_all(king, checking, s, bit(x)) && safe_with(p, x, man, s, taken, -1, 0)) return true;
        }
        if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   /* castling, from any two files */
            int rook = file == 6 ? s - 1 : s + 1;
            if (p->board[rook] != (mover | ROOK)) continue;
            for (int king_file = 1; king_file < 7; king_file++) {
                for (int rook_file = 0; rook_file < 8; rook_file++) {
                    int a = 8 * first + king_file, b = 8 * first + rook_file;
                    if (rook_file == king_file || (file == 6) != (rook_file > king_file)) continue;
                    if (((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0) continue;
                    if (!answers_all(king, checking, rook, bit(a) | bit(b))) continue;
                    put(p, s, 0);
                    put(p, rook, 0);
                    put(p, a, man);
                    put(p, b, mover | ROOK);
                    bool safe = !in_check(p);
                    put(p, a, 0);
                    put(p, b, 0);
                    put(p, s, man);
                    put(p, rook, mover | ROOK);
                    if (safe) return true;
                }
            }
        }
    }
    return false;
}

/* A letter of a FEN: the man it stands for, or 0. */
static int man_of(int letter) {
    int small = letter | 32, colour = letter == small ? BLACK : WHITE;
    if (small == 'p') return colour | PAWN;
    if (small == 'n') return colour | KNIGHT;
    if (small == 'b') return colour | BISHOP;
    if (small == 'r') return colour | ROOK;
    if (small == 'q') return colour | QUEEN;
    if (small == 'k') return colour | KING;
    return 0;
}

/* The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
   board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
   have given: both colours start alike. */
static void read_castling(Position *p, const U8 *text, int from, int to) {
    int king_file = -1, rook_files[2];
    rook_files[0] = -1;
    rook_files[1] = -1;
    p->castling = 0;
    for (int i = from; i < to; i++) {
        int letter = text[i] | 32;
        bool white = letter != text[i];
        int us = white ? WHITE : BLACK, first = white ? 0 : 56, king = king_square(p, us) - first, file = -1;
        if (text[i] == '-' || king < 0 || king > 7) continue;
        U64 rooks = men(p, us | ROOK);
        if (letter == 'k') {
            for (int f = king + 1; f < 8; f++) if ((rooks & bit(first + f)) != 0) file = f;
        } else if (letter == 'q') {
            for (int f = king - 1; f >= 0; f--) if ((rooks & bit(first + f)) != 0) file = f;
        } else if (letter >= 'a' && letter <= 'h' && (rooks & bit(first + letter - 'a')) != 0) {
            file = letter - 'a';
        }
        if (file < 0) continue;
        int wing = file > king ? 0 : 1;
        if ((king_file >= 0 && king_file != king) || (rook_files[wing] >= 0 && rook_files[wing] != file)) continue;
        king_file = king;
        rook_files[wing] = file;
        int right = (white ? 0 : 2) + wing;
        p->castling |= 1 << right;
        p->castling_rook[right] = (U8)(first + file);
    }
    for (int sq = 0; sq < 64; sq++) p->rights_at[sq] = 0;
    if (king_file >= 0) {
        p->rights_at[king_file] = 3;
        p->rights_at[56 + king_file] = 12;
    }
    for (int wing = 0; wing < 2; wing++) {
        if (rook_files[wing] < 0) continue;
        p->rights_at[rook_files[wing]] = (U8)(1 << wing);
        p->rights_at[56 + rook_files[wing]] = (U8)(4 << wing);
    }
}

/* A number, at most 9999, or -1 when something else than a digit is in it. */
static int read_number(const U8 *text, int from, int to) {
    int n = 0;
    if (to == from + 1 && text[from] == '-') return 0;
    for (int i = from; i < to; i++) {
        if (text[i] < '0' || text[i] > '9') return -1;
        n = 10 * n + (text[i] - '0');
        if (n > 9999) n = 9999;
    }
    return n;
}

static bool castling_letter(int letter) {
    int small = letter | 32;
    return (small >= 'a' && small <= 'h') || small == 'k' || small == 'q';
}

/* Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused. */
static int read_fen_bytes(Position *p, const U8 *text, int n, bool strict) {
    int start[6], end[6], fields = 0, i = 0;
    build_tables();
    for (int f = 0; f < 6; f++) {   /* the fields; those after the side to move may be missing */
        start[f] = 0;
        end[f] = 0;
    }
    while (i < n && fields < 6) {
        while (i < n && (text[i] == ' ' || (text[i] >= 9 && text[i] <= 13))) i++;
        if (i == n) break;
        start[fields] = i;
        while (i < n && text[i] != ' ' && (text[i] < 9 || text[i] > 13)) i++;
        end[fields] = i;
        fields++;
    }
    if (fields < 2) return SYNTAX;

    /* the board */
    for (int k = 0; k < 16; k++) p->bb[k] = 0;
    for (int sq = 0; sq < 64; sq++) p->board[sq] = 0;
    int rank = 7, file = 0;
    for (int k = start[0]; k < end[0]; k++) {
        int letter = text[k];
        if (letter == '/') {
            if (file != 8 || rank == 0) return SYNTAX;
            rank--;
            file = 0;
        } else if (letter >= '1' && letter <= '8') {
            file += letter - '0';
        } else {
            int man = man_of(letter);
            if (man == 0 || file > 7) return SYNTAX;
            put(p, 8 * rank + file, man);
            file++;
        }
    }
    if (file != 8 || rank != 0) return SYNTAX;

    /* the other fields */
    if (end[1] - start[1] != 1 || (text[start[1]] != 'w' && text[start[1]] != 'b')) return SYNTAX;
    bool white = text[start[1]] == 'w', rights = end[2] - start[2] > 1 || (fields > 2 && text[start[2]] != '-');
    if (rights) for (int k = start[2]; k < end[2]; k++) if (!castling_letter(text[k])) return SYNTAX;
    int square = NO_SQUARE;
    if (end[3] - start[3] == 2) {
        int f = text[start[3]] - 'a', r = text[start[3] + 1] - '1';
        if (!on_board(f, r)) return SYNTAX;
        square = 8 * r + f;
    } else if (fields > 3 && (end[3] - start[3] != 1 || text[start[3]] != '-')) {
        return SYNTAX;
    }
    p->side = white ? WHITE : BLACK;
    p->en_passant = NO_SQUARE;
    p->halfmove = read_number(text, start[4], end[4]);
    if (p->halfmove < 0 || read_number(text, start[5], end[5]) < 0) return SYNTAX;
    if (count(men(p, WHITE | KING)) != 1 || count(men(p, BLACK | KING)) != 1) return KINGS;
    if (((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0) return PAWN_RANK;
    read_castling(p, text, start[2], end[2]);

    /* the en passant square stands only behind a pawn that has just advanced two squares */
    int up = white ? 8 : -8;
    if (square != NO_SQUARE) {
        bool stands = square >> 3 == (white ? 5 : 2) && p->halfmove == 0 && p->board[square] == 0;
        if (!stands || p->board[square + up] != 0 || p->board[square - up] != ((p->side ^ WHITE) | PAWN)) square = NO_SQUARE;
    }
    if (attacked_by(p, king_square(p, p->side ^ WHITE), p->side, occupied(p))) return OPPONENT_IN_CHECK;
    if (strict) {
        int problem = material_problem(p);
        if (problem != READ) return problem;
        if (square != NO_SQUARE && !check_explained(p, square, false)) square = NO_SQUARE;
        if (square == NO_SQUARE && in_check(p) && (p->halfmove == 0 || !check_explained(p, NO_SQUARE, true))) {
            if (!check_explained(p, NO_SQUARE, false)) return CHECKS;
            p->halfmove = 0;   /* only a capture or a pawn move gives this check: the clock starts again */
        }
    }
    if (square != NO_SQUARE && can_capture_en_passant(p, square)) p->en_passant = square;
    return READ;
}

/* ==== 14. A game ==== */

/*<h>*/
/* How a game stands. */
enum {
    ONGOING = 0, WHITE_MATES = 1, BLACK_MATES = 2, STALEMATE = 3, SEVENTY_FIVE_MOVES = 4, FIVEFOLD = 5, DEAD_POSITION = 6,
    WHITE_ON_TIME = 7, BLACK_ON_TIME = 8, WHITE_BY_RESIGNATION = 9, BLACK_BY_RESIGNATION = 10, DRAW_ON_TIME = 11,
    DRAW_ON_RESIGNATION = 12, FIFTY_MOVES = 13, THREEFOLD = 14
};
/*</h>*/
const char *const RESULT_NAMES[15] = {
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition", "dead position",
    "white wins on time", "black wins on time", "white wins by resignation", "black wins by resignation", "draw on time",
    "draw on resignation", "50-move rule", "threefold repetition"};

/*<h>*/
enum { MAX_HISTORY = 160 };
/*</h>*/

/* A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
   fifty_moves and at threefold repetition with threefold; and at a dead position. */
/*<h>*/
typedef struct {
    Position position;
    int result;                         /* ONGOING until the game ends */
    int ply;                            /* plies played */
    int repetitions;                    /* how many times the position has occurred */
    int white_down_at, black_down_at;   /* the ply at which each side was proven unable to mate, or -1 */
    bool fifty_moves, threefold;        /* the rules it ends at by itself */
    U64 history[MAX_HISTORY * WORDS];   /* the codes of the positions since the last capture or pawn move */
    int length;
    bool passant_before, check_before;  /* of the position before: did an en passant capture stand, a pawn's check? */
    Search *search;
} Game;
/*</h>*/

INLINE bool same_code(const U64 *k, int i, int j) { return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3]; }

#if FULL
/* The positions before this one that need to come only once more for the game to end. */
static void find_drawn(Game *g, int repetition) {
    Search *s = g->search;
    int n = g->length - 1;
    s->use_drawn = false;
    if (n < 4 * (repetition - 2) + 1) return;   /* a position comes back at the earliest 4 plies later */
    set_clear(&s->drawn);
    for (int i = 0; i < n; i++) {
        int times = 0;
        for (int j = i; j < n; j += 2) if (same_code(g->history, WORDS * i, WORDS * j)) times++;
        if (times >= repetition - 1 && set_put(&s->drawn, g->history, WORDS * i, 0) < 0) s->use_drawn = true;
    }
}
#endif

/* Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new. */
static void lower_flags(Game *g, int tests) {
    const Position *p = &g->position;
    Search *s = g->search;
    int ask = (g->black_down_at < 0 ? ASK_WHITE : 0) | (g->white_down_at < 0 ? ASK_BLACK : 0);
    if (ask == 0) return;
    int proven = tests != 0 ? static_tests(p, ask, tests) : 0;
#if FULL
    proven = stalemated_sides(p, ask, proven);
#endif
    if ((ask & ~proven) != 0) {
        int open = ask & ~proven;
        proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
#if FULL
        int first[2], deep = 0, me = ask_bit(p->side);
        for (int i = 0; i < 2; i++) {
            first[i] = s->failures[i];
            if ((open & ~proven & (1 << i)) != 0 && first[i] != MATE) deep |= 1 << i;
        }
        if ((deep & me) != 0 && stuck_mater(p, p->side)) {
            proven |= me;
            deep &= ~me;
        }
        if (deep != 0) proven |= run_both(s, p, deep, DEEP_PLIES, DEEP_MOVES);
        if ((ask & ~proven) != 0) {
            find_drawn(g, g->threefold ? 3 : 5);
            for (int i = 0; i < 2; i++)
                if ((ask & ~proven & (1 << i)) != 0 && run_rules(s, p, i == 0 ? WHITE : BLACK, g->fifty_moves ? 100 : 150, first[i])) proven |= 1 << i;
        }
#endif
    }
    if ((proven & ASK_BLACK) != 0) g->white_down_at = g->ply;
    if ((proven & ASK_WHITE) != 0) g->black_down_at = g->ply;
}

/* How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position. */
static void judge(Game *g, int tests) {
    const Position *p = &g->position;
    int stands = standing(p);
    if (stands != PLAYING) {
        g->result = stands == STALEMATED ? STALEMATE : p->side == WHITE ? BLACK_MATES : WHITE_MATES;
        return;
    }
    lower_flags(g, tests);
    if (p->halfmove >= (g->fifty_moves ? 100 : 150)) g->result = g->fifty_moves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
    else if (g->repetitions >= (g->threefold ? 3 : 5)) g->result = g->threefold ? THREEFOLD : FIVEFOLD;
    else if (g->white_down_at >= 0 && g->black_down_at >= 0) g->result = DEAD_POSITION;
    g->passant_before = p->en_passant != NO_SQUARE;
    g->check_before = pawn_check(p);
}

static void game_open(Game *g, const Position *p, bool fifty_moves, bool threefold) {
    copy_position(&g->position, p);
    g->result = ONGOING;
    g->ply = 0;
    g->repetitions = 1;
    g->white_down_at = -1;
    g->black_down_at = -1;
    g->fifty_moves = fifty_moves;
    g->threefold = threefold;
    g->length = 1;
    write_code(p, g->history, 0);
    judge(g, TEST_BOTH);
}

/* Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
   false when it is not legal or the game is over. */
bool game_play(Game *g, int from, int to, int promotion) {
    Position *p = &g->position;
    if (g->result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) return false;
    if ((men(p, p->side) & bit(from)) == 0) return false;
    Context c;
    look(p, &c);
    if ((targets_of(p, from, &c) & bit(to)) == 0) return false;
    int flags = flags_of(p, p->board[from] & 7, from, to);
    bool promotes = (flags & FLAG_PROMOTION) != 0;
    if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) return false;
    make(p, from | to << 6 | flags << 12, promotion);
    g->ply++;
    /* a position before a capture or a pawn move can never come back */
    if (p->halfmove == 0) g->length = 0;
    if (g->length == MAX_HISTORY) {
        for (int i = WORDS; i < MAX_HISTORY * WORDS; i++) g->history[i - WORDS] = g->history[i];
        g->length--;
    }
    int now = WORDS * g->length;
    write_code(p, g->history, now);
    g->length++;
    g->repetitions = 1;
    for (int i = now - 2 * WORDS; i >= 0; i -= 2 * WORDS) if (same_code(g->history, i, now)) g->repetitions++;
    int tests = p->halfmove == 0 ? TEST_BOTH : g->passant_before || g->check_before ? TEST_LOCK : 0;
    judge(g, p->en_passant != NO_SQUARE ? 0 : tests);
    return true;
}

/* May the player to move claim a draw (the 50-move rule or threefold repetition)? */
bool game_can_claim(const Game *g) { return g->result == ONGOING && (g->position.halfmove >= 100 || g->repetitions >= 3); }

/* The result if the flag of White (white = true) or Black falls now, or that side resigns. */
int game_verdict(const Game *g, bool white, bool resigns) {
    if (g->result != ONGOING) return g->result;
    if ((white ? g->black_down_at : g->white_down_at) >= 0) return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
    if (white) return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
    return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
}
