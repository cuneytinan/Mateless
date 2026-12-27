/* ==== 90. The answers ==== */

/* No game reaches a board without both kings, or with the two side by side. */
static bool kings_stand(const Pieces *p) {
    if (p->white_king == 0 || p->black_king == 0 || several(p->white_king) || several(p->black_king)) return false;
    return (zone(p->white_king) & p->black_king) == 0;
}

#if FULL
/* The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side. */
static void write_boards(const Pieces *p, U64 *b) {
    b[WHITE | PAWN] = p->white_pawns;
    b[BLACK | PAWN] = p->black_pawns;
    b[WHITE | KING] = p->white_king;
    b[BLACK | KING] = p->black_king;
    b[WHITE | BISHOP] = p->white_bishops;
    b[BLACK | BISHOP] = p->black_bishops;
    b[WHITE | KNIGHT] = p->white_knights;
    b[BLACK | KNIGHT] = p->black_knights;
    b[WHITE | ROOK] = p->white_rooks;
    b[BLACK | ROOK] = p->black_rooks;
    b[WHITE | QUEEN] = p->white_queens;
    b[BLACK | QUEEN] = p->black_queens;
    b[WHITE] = p->white_pawns | p->white_king | p->white_bishops | p->white_knights | p->white_rooks | p->white_queens;
    b[BLACK] = p->black_pawns | p->black_king | p->black_bishops | p->black_knights | p->black_rooks | p->black_queens;
}

/* Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
   stalemated flagged side. */
static int proven_sides(const Pieces *p, int ask, bool locks, bool stalemates) {
    if (p->en_passant || !kings_stand(p)) return 0;
    U64 b[16];
    write_boards(p, b);
    int side = p->white_to_move ? WHITE : BLACK, castling = (p->white_castles ? 3 : 0) | (p->black_castles ? 12 : 0);
    int proven = locks ? lock_board(b, side, castling, ask) : 0;
    if (stalemates) {
        if ((ask & ~proven & ASK_WHITE) != 0 && stalemated_on(b, side, castling, WHITE)) proven |= ASK_WHITE;
        if ((ask & ~proven & ASK_BLACK) != 0 && stalemated_on(b, side, castling, BLACK)) proven |= ASK_BLACK;
    }
    return proven;
}

/*<h>*/
/* Can White (white = true) or Black never be mated, by the lock detector? */
bool cannot_be_mated(const Pieces *p, bool white) { return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, true, true) != 0; }

/* Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). */
int never_mated(const Pieces *p) { return proven_sides(p, ASK_BOTH, true, true); }

/* Its two halves, for a program that asks them at different times: the lock, and the last rule, the
   stalemated flagged side. */
bool locked(const Pieces *p, bool white) { return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, true, false) != 0; }
bool stalemated_flagged(const Pieces *p, bool white) { return proven_sides(p, white ? ASK_WHITE : ASK_BLACK, false, true) != 0; }
/*</h>*/
#else
/* Of the sides in ask, those the lock proves. */
static int proven_sides(const Pieces *p, int ask) {
    if (p->others != 0 || p->en_passant || !kings_stand(p)) return 0;
    Census c;
    c.wp = p->white_pawns;
    c.bp = p->black_pawns;
    c.wk = p->white_king;
    c.bk = p->black_king;
    c.wb = p->white_bishops;
    c.bb = p->black_bishops;
    c.w_twin = twin_squares(c.wb);
    c.b_twin = twin_squares(c.bb);
    return lock_census(&c, ask);
}

/*<h>*/
/* Can White (white = true) or Black never be mated, by the lock detector? */
bool cannot_be_mated(const Pieces *p, bool white) { return proven_sides(p, white ? ASK_WHITE : ASK_BLACK) != 0; }

/* Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). */
int never_mated(const Pieces *p) { return proven_sides(p, ASK_BOTH); }
/*</h>*/
#endif

/* ==== 91. A FEN's pieces ==== */

/* The first byte of the text's next field from i on: past what is left of this one, and the spaces. */
static int next_field(const U8 *text, int n, int i) {
    while (i < n && text[i] != ' ') i++;
    while (i < n && text[i] == ' ') i++;
    return i;
}

#if FULL
/* A letter of the castling field: does it name a right whose king and rook stand in place? */
static bool right_stands(const Pieces *p, int c, bool white) {
    U64 king = white ? p->white_king & RANK_1 : p->black_king & RANK_8, rooks = white ? p->white_rooks & RANK_1 : p->black_rooks & RANK_8;
    if (king == 0) return false;
    int up = white ? c : c - 32, king_file = lsb(king) & 7;
    while (rooks != 0) {
        int file = lsb(rooks) & 7;
        rooks &= rooks - 1;
        if (up == 'K' && file > king_file) return true;
        if (up == 'Q' && file < king_file) return true;
        if (up != 'K' && up != 'Q' && file == up - 'A' && file != king_file) return true;
    }
    return false;
}
#endif

#if APART
/* One man of a FEN, on the squares sq. */
static void put_man(Pieces *p, int c, U64 sq) {
    if (c == 'P') p->white_pawns |= sq;
    else if (c == 'p') p->black_pawns |= sq;
    else if (c == 'K') p->white_king |= sq;
    else if (c == 'k') p->black_king |= sq;
    else if (c == 'B') p->white_bishops |= sq;
    else if (c == 'b') p->black_bishops |= sq;
#if FULL
    else if (c == 'N') p->white_knights |= sq;
    else if (c == 'n') p->black_knights |= sq;
    else if (c == 'R') p->white_rooks |= sq;
    else if (c == 'r') p->black_rooks |= sq;
    else if (c == 'Q') p->white_queens |= sq;
    else p->black_queens |= sq;
#else
    else p->others |= sq;
#endif
}

/* The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins. */
static int read_board(Pieces *p, const U8 *text, int n) {
    int i = 0, rank = 7, file = 0;
    while (i < n && text[i] != ' ') {
        int c = text[i];
        i++;
        if (c == '/') {
            rank--;
            file = 0;
        } else if (c >= '1' && c <= '8') {
            file += c - '0';
        } else {
            if (rank >= 0 && file < 8) put_man(p, c, bit(8 * rank + file));
            file++;
        }
    }
    return next_field(text, n, i);
}
#else
/* For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
   11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one. */
static const U8 FEN_MAN[128] = {
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108, 124, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
    11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11, 9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11};

/* The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins. */
static int read_board(Pieces *p, const U8 *text, int n) {
    U64 sets[13];
    int i = 0, sq = 56, end = 64;
    for (int k = 0; k < 13; k++) sets[k] = 0;
    while (i < n && text[i] != ' ') {
        int c = text[i];
        i++;
        if (c == '/') {
            end -= 8;
            sq = end - 8;
            if (end == 0) break;
            continue;
        }
        int man = c < 128 ? FEN_MAN[c] : 11;
        if (sq < end) sets[man & 15] |= bit(sq);
        sq += (man >> 4) + 1;
    }
    p->white_pawns = sets[0];
    p->black_pawns = sets[1];
    p->white_king = sets[2];
    p->black_king = sets[3];
    p->white_bishops = sets[4];
    p->black_bishops = sets[5];
#if FULL
    p->white_knights = sets[6];
    p->black_knights = sets[7];
    p->white_rooks = sets[8];
    p->black_rooks = sets[9];
    p->white_queens = sets[10];
    p->black_queens = sets[11];
#else
    p->others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
#endif
    return next_field(text, n, i);
}
#endif

/* The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
   a pawn can capture onto it. */
static void read_fields(Pieces *p, const U8 *text, int n, int from) {
    bool white = from >= n || text[from] != 'b';
    int i = next_field(text, n, from);
#if FULL
    p->white_to_move = white;
    while (i < n && text[i] != ' ') {
        int c = text[i];
        i++;
        if (c >= 'A' && c <= 'Z' && right_stands(p, c, true)) p->white_castles = true;
        if (c >= 'a' && c <= 'z' && right_stands(p, c, false)) p->black_castles = true;
    }
#endif
    i = next_field(text, n, i);
    if (i + 1 >= n) return;
    int target_file = text[i] - 'a', target_rank = text[i + 1] - '1';
    if (target_file < 0 || target_file > 7 || target_rank < 0 || target_rank > 7) return;
    U64 target = bit(8 * target_rank + target_file);
    p->en_passant = ((white ? sideways(south(target)) & p->white_pawns : sideways(north(target)) & p->black_pawns)) != 0;
}
static void read_pieces(Pieces *p, const U8 *text, int n) {
    int from = read_board(p, text, n);
    read_fields(p, text, n, from);
}
