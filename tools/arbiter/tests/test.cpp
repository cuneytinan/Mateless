// Tests mateless.hpp on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   g++ -std=c++17 -O2 -Wall -Wextra -pedantic -o test test.cpp && ./test [the folder of the three files]
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>
#include "mateless.hpp"

using namespace mateless;

static long wrong = 0;

// One answer against the file's.
static void check(const std::string& fen, const std::string& what, const std::string& expected, const std::string& got) {
    if (expected == got) return;
    if (++wrong <= 10) std::cout << "wrong: " << fen << ": " << what << ": expected " << expected << ", got " << got << '\n';
}

static std::vector<std::string> split(const std::string& text, char by) {
    std::vector<std::string> parts;
    std::istringstream in(text);
    for (std::string part; std::getline(in, part, by);) parts.push_back(part);
    return parts;
}

// The lines of a file that are not comments, cut at their tabs.
static std::vector<std::vector<std::string>> lines(const std::string& path) {
    std::ifstream f(path);
    if (!f) { std::cerr << path << ": cannot open\n"; std::exit(2); }
    std::vector<std::vector<std::string>> all;
    for (std::string line; std::getline(f, line);)
        if (!line.empty() && line[0] != '#') all.push_back(split(line, '\t'));
    return all;
}

// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
static std::string read_as(const Position& p) {
    std::string rooks, ep = "-";
    for (int i = 0; i < 4; i++) if (p.castling >> i & 1) rooks += (i < 2 ? "ABCDEFGH" : "abcdefgh")[p.castling_rook[i] % 8];
    if (p.en_passant != NO_SQUARE) ep = "abcdefgh"[p.en_passant % 8] + std::to_string(p.en_passant / 8 + 1);
    return (rooks.empty() ? "-" : rooks) + " " + ep + " " + std::to_string(p.halfmove);
}

static std::string proof_as(Proof proof) {
    if (proof.proven != (proof.reason <= RULES)) return "proven and reason disagree";
    return REASON_NAMES[proof.reason] + (" " + std::to_string(proof.moves));
}

static int square(const std::string& name) { return name[0] - 'a' + 8 * (name[1] - '1'); }
static int promotion(const std::string& m) {
    if (m.size() < 5) return 0;
    return m[4] == 'q' ? QUEEN : m[4] == 'r' ? ROOK : m[4] == 'b' ? BISHOP : KNIGHT;
}

int main(int argc, char** argv) {
    const std::string folder = argc > 1 ? argv[1] : "..";
    const auto search = new_search();

    auto positions = lines(folder + "/positions.tsv");
    for (const auto& f : positions) {
        Position p;
        try {
            p = read_fen(f[0], f[1].substr(0, 6) == "strict");
        } catch (const std::invalid_argument& error) {
            check(f[0], "read", f[2], error.what());
            continue;
        }
        check(f[0], "read", f[2], read_as(p));
        if (f.size() < 5) continue;
@FULL@        auto space = f[1].find(' ');   // "loose 150": asked under the 75-move rule
        int move_rule = space == std::string::npos ? 0 : std::stoi(f[1].substr(space));
@END@        check(f[0], "White", f[3], proof_as(cannot_be_mated(*search, p, true@RULE@)));
        check(f[0], "Black", f[4], proof_as(cannot_be_mated(*search, p, false@RULE@)));
    }

    auto games = lines(folder + "/games.tsv");
    for (const auto& f : games) {
        Game g = new_game(read_fen(f[0]), f[1].substr(0, 2) == "50", f[1].back() == '3');
        if (game_play(g, 0, 0, 0)) check(f[0], "a1a1", "refused", "played");
        std::string reps = std::to_string(g.repetitions), claims = game_can_claim(g) ? "1" : "0";
        for (const std::string& m : f[2] == "-" ? std::vector<std::string>{} : split(f[2], ' ')) {
            if (!game_play(g, square(m), square(m.substr(2)), promotion(m))) { check(f[0], "move", m, "not legal"); break; }
            reps += std::to_string(g.repetitions);
            claims += game_can_claim(g) ? "1" : "0";
        }
        int moves[MAX_MOVES];
        if (g.result != ONGOING && legal_moves(g.position, moves) > 0 && game_play(g, moves[0] & 63, moves[0] >> 6 & 63, 0))
            check(f[0], "a move after the end", "refused", "played");
        check(f[0], "repetitions", f[3], reps);
        check(f[0], "claims", f[4], claims);
        check(f[0], "result", f[5], RESULT_NAMES[g.result]);
        check(f[0], "White down at", f[6], std::to_string(g.white_down_at));
        check(f[0], "Black down at", f[7], std::to_string(g.black_down_at));
        check(f[0], "White's flag falls", f[8], RESULT_NAMES[game_verdict(g, true, false)]);
        check(f[0], "Black resigns", f[9], RESULT_NAMES[game_verdict(g, false, true)]);
    }

    auto perfts = lines(folder + "/perft.tsv");
    for (const auto& f : perfts) {
        Position p = read_fen(f[0], false);
        check(f[0], "perft", f[2], std::to_string(perft(p, std::stoi(f[1]))));
    }

    std::cout << "c++: " << positions.size() << " positions, " << games.size() << " games, " << perfts.size()
              << " perfts, " << wrong << " wrong\n";
    return wrong ? 1 : 0;
}
