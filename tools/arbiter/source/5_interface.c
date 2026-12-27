
/* ==== 15. The rest of the interface (mateless.h) ==== */

const char *read_fen(const char *fen, bool strict, Position *p) {
    size_t n = strlen(fen);
    int why = n > 1000000 ? SYNTAX : read_fen_bytes(p, (const U8 *)fen, (int)n, strict);
    return why == READ ? NULL : FEN_ERRORS[why];
}

Search *search_new(void) {
    Search *s = zeros(1, sizeof *s);
    set_start(&s->seen);
#if FULL
    set_start(&s->drawn);
    set_start(&s->rule_seen);
    set_start(&s->rule_dead);
#endif
    return s;
}

static void set_free(PositionSet *s) {
    free(s->slots);
    free(s->spare);
}

void search_free(Search *s) {
    if (!s) return;
    set_free(&s->seen);
#if FULL
    set_free(&s->drawn);
    set_free(&s->rule_seen);
    set_free(&s->rule_dead);
    for (int i = 0; i < 2; i++) {
        Region *r = &s->clock.regions[i];
        free(r->made);
        free(r->reach);
        free(r->hits);
        free(r->attack);
        free(r->moves);
        free(r->slot);
        free(r->flight);
        free(r->net);
        free(r->whole);
        free(r->front_at);
        free(r->fronts);
        free(r->places);
        free(r->place_slots);
        free(r->gap_at);
        free(r->gaps);
    }
#endif
    free(s);
}

Game *game_new(const Position *p, bool fifty_moves, bool threefold) {
    Game *g = zeros(1, sizeof *g);
    g->search = search_new();
    game_open(g, p, fifty_moves, threefold);
    return g;
}

void game_free(Game *g) {
    if (!g) return;
    search_free(g->search);
    free(g);
}
