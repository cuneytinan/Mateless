/* Tests mateless.c on ../positions.tsv, ../games.tsv and ../perft.tsv:
     cc -O2 -o test test.c mateless.c && ./test [the folder of the three files] */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "mateless.h"

static long wrong = 0;

/* One answer against the file's. */
static void check(const char *fen, const char *what, const char *expected, const char *got) {
    if (strcmp(expected, got) == 0) return;
    if (++wrong <= 10) printf("wrong: %s: %s: expected %s, got %s\n", fen, what, expected, got);
}

static void check_number(const char *fen, const char *what, const char *expected, long long got) {
    char text[32];
    snprintf(text, sizeof text, "%lld", got);
    check(fen, what, expected, text);
}

/* The next line that is not a comment, cut at its tabs; false at the end of the file. */
static bool next_line(FILE *f, char *line, int size, char *fields[10]) {
    while (fgets(line, size, f)) {
        if (line[0] == '#' || line[0] == '\n') continue;
        line[strcspn(line, "\r\n")] = 0;
        for (int i = 0; i < 10; i++) {
            fields[i] = line;
            line += strcspn(line, "\t");
            if (*line) *line++ = 0;
        }
        return true;
    }
    return false;
}

static FILE *open_file(const char *folder, const char *name) {
    char path[1024];
    snprintf(path, sizeof path, "%s/%s", folder, name);
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); exit(2); }
    return f;
}

/* What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
static void read_as(const Position *p, char *text, size_t size) {
    char rooks[5] = "-", ep[3] = "-";
    int n = 0;
    for (int i = 0; i < 4; i++) if (p->castling >> i & 1) rooks[n++] = (char)((i < 2 ? 'A' : 'a') + p->castling_rook[i] % 8);
    if (p->en_passant != NO_SQUARE) { ep[0] = (char)('a' + p->en_passant % 8); ep[1] = (char)('1' + p->en_passant / 8); }
    snprintf(text, size, "%s %s %d", rooks, ep, p->halfmove);
}

static void proof_as(Proof proof, char *text, size_t size) {
    snprintf(text, size, "%s %d%s", REASON_NAMES[proof.reason], proof.moves, proof.proven == (proof.reason <= RULES) ? "" : " (proven and reason disagree)");
}

static int square(const char *s) { return s[0] - 'a' + 8 * (s[1] - '1'); }
static int promotion(char c) { return c == 'q' ? QUEEN : c == 'r' ? ROOK : c == 'b' ? BISHOP : c == 'n' ? KNIGHT : 0; }

int main(int argc, char **argv) {
    const char *folder = argc > 1 ? argv[1] : "..";
    static char line[65536];
    char *f[10], text[96];
    long positions = 0, games = 0, perfts = 0;
    Position p;
    Search *s = search_new();

    FILE *file = open_file(folder, "positions.tsv");
    for (; next_line(file, line, sizeof line, f); positions++) {
        const char *error = read_fen(f[0], strncmp(f[1], "strict", 6) == 0, &p);
        const char *rule = strchr(f[1], ' ');   /* "strict 150": asked under the 75-move rule */
        int move_rule = rule ? atoi(rule) : 0;
        if (error) { check(f[0], "read", f[2], error); continue; }
        read_as(&p, text, sizeof text);
        check(f[0], "read", f[2], text);
        proof_as(cannot_be_mated(s, &p, true, move_rule), text, sizeof text);
        check(f[0], "White", f[3], text);
        proof_as(cannot_be_mated(s, &p, false, move_rule), text, sizeof text);
        check(f[0], "Black", f[4], text);
    }
    fclose(file);

    file = open_file(folder, "games.tsv");
    for (; next_line(file, line, sizeof line, f); games++) {
        if (read_fen(f[0], true, &p)) { check(f[0], "read", "a position", "refused"); continue; }
        Game *g = game_new(&p, strncmp(f[1], "50", 2) == 0, f[1][3] == '3');
        if (game_play(g, 0, 0, 0)) check(f[0], "a1a1", "refused", "played");
        const char *move = f[2], *reps = f[3], *claims = f[4];
        for (;;) {
            char expected[3] = {*reps, *claims, 0}, got[3] = {(char)('0' + g->repetitions), game_can_claim(g) ? '1' : '0', 0};
            check(f[0], "repetitions and claim", expected, got);
            if (!*++reps || !*++claims) break;
            if (!game_play(g, square(move), square(move + 2), promotion(move[4]))) { check(f[0], "move", move, "not legal"); break; }
            move += strcspn(move, " ");
            if (*move) move++;
        }
        int moves[MAX_MOVES], n = legal_moves(&g->position, moves);
        if (g->result != ONGOING && n > 0 && game_play(g, moves[0] & 63, moves[0] >> 6 & 63, 0)) check(f[0], "a move after the end", "refused", "played");
        check(f[0], "result", f[5], RESULT_NAMES[g->result]);
        check_number(f[0], "White down at", f[6], g->white_down_at);
        check_number(f[0], "Black down at", f[7], g->black_down_at);
        check(f[0], "White's flag falls", f[8], RESULT_NAMES[game_verdict(g, true, false)]);
        check(f[0], "Black resigns", f[9], RESULT_NAMES[game_verdict(g, false, true)]);
        game_free(g);
    }
    fclose(file);

    file = open_file(folder, "perft.tsv");
    for (; next_line(file, line, sizeof line, f); perfts++) {
        if (read_fen(f[0], false, &p)) { check(f[0], "read", "a position", "refused"); continue; }
        check_number(f[0], "perft", f[2], (long long)perft(&p, atoi(f[1])));
    }
    fclose(file);
    search_free(s);

    printf("c: %ld positions, %ld games, %ld perfts, %ld wrong\n", positions, games, perfts, wrong);
    return wrong ? 1 : 0;
}
