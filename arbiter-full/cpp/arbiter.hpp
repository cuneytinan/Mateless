// Mateless's arbiter, full version, in its simplest form.
//
// Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
// resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
// when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
// answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
//
//   1. the material test   the other side has too little material to mate at all;
//   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
//                          side runs into a stalemate whatever is played (lock.hpp);
//   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
//                          played in all, in a stalemate or in a position that a rung above proves.
//   When the search ends without having met a mate:
//   4. the stuck mater     whatever the side plays, the other side has no legal move;
//   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
//   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
//                          can come before it does (clock.hpp).
//
// Sound, not complete: what it proves is certain. What it does not prove stays open: the search
// met a mate (then the side can be mated), or it reached its last ply or its budget (then the
// answer is unknown, and the side's opponent is taken to be able to mate).
//
// A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
// since every later position is reached from this one by legal moves. The game also counts
// repetitions and ends at the move rule and the repetition rule.
//
// Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
// kept from one search to the next. This version leaves all of that out. The answers are the same,
// and so are the numbers of moves the searches play.
//
// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
#pragma once

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <initializer_list>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

#include "clock.hpp"
#include "lock.hpp"

namespace mateless::arbiter {

constexpr int NONE = -1;   // no square

using Board = std::array<char, 64>;   // the FEN letter of the man on each square, '.' when empty

struct Position {
    Board board{};
    bool white_to_move = true;
    std::array<int, 4> rooks{NONE, NONE, NONE, NONE};   // the rooks that may still castle: White's king side and queen side, then Black's
    int en_passant = NONE;   // the en passant square, only while a legal capture onto it exists
    int halfmove = 0;        // plies since the last capture or pawn move
};

struct Move {
    int from, to;            // castling is the king's move onto its own rook
    char promotion = 0;      // 'q', 'r', 'b', 'n', or 0
};

// What a proof rests on, or why there is none.
enum class Reason {
    material, lock, domino,  // proven: by the material test, the lock detector, the Domino search,
    stuck, deep, rules,      // the stuck mater, the deep search, the rules
    mate, horizon, budget    // not proven: the search met a mate, its last ply, or ran out of nodes
};

struct Proof {
    bool proven;             // the side can never be mated
    Reason reason;
    int nodes;               // the moves the searches played
};

enum class Result {
    ongoing, white_mates, black_mates, stalemate, seventy_five_moves, fivefold, dead_position,
    white_on_time, black_on_time, white_by_resignation, black_by_resignation, draw_on_time,
    draw_on_resignation, fifty_moves, threefold
};

inline const char* in_words(Reason reason) {
    static constexpr const char* WORDS[] = {"material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget"};
    return WORDS[static_cast<int>(reason)];
}

inline const char* in_words(Result result) {
    static constexpr const char* WORDS[] = {
        "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
        "dead position", "white wins on time", "black wins on time", "white wins by resignation",
        "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"};
    return WORDS[static_cast<int>(result)];
}

namespace detail {

constexpr int DOMINO_PLIES = 3;
constexpr int DOMINO_NODES = 10;
constexpr int DEEP_PLIES = 9;
constexpr int DEEP_NODES = 5000;
constexpr int RULE_PLIES = 40;   // the move rule is asked about from so many plies before it on
constexpr int RULE_NODES = 200000;

using Steps = std::vector<std::pair<int, int>>;
inline const Steps KNIGHT_STEPS = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
inline const Steps ROOK_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
inline const Steps BISHOP_STEPS = {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}};
inline const Steps KING_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}};

// The steps of a piece; a rook, a bishop and a queen repeat theirs.
inline const Steps& steps(char kind) {
    return kind == 'n' ? KNIGHT_STEPS : kind == 'r' ? ROOK_STEPS : kind == 'b' ? BISHOP_STEPS : KING_STEPS;
}

// ---- The board ----

inline bool is_own(char man, bool white) { return white ? man >= 'A' && man <= 'Z' : man >= 'a' && man <= 'z'; }
inline char kind(char man) { return is_own(man, true) ? static_cast<char>(man + 32) : man; }           // 'N' and 'n' are both 'n'
inline char man_of(char kind, bool white) { return white ? static_cast<char>(kind - 32) : kind; }      // White's 'n' is 'N'

// The man on a file and rank: '.' when the square is empty, ' ' off the board.
inline char at(const Board& board, int file, int rank) {
    return file >= 0 && file < 8 && rank >= 0 && rank < 8 ? board[8 * rank + file] : ' ';
}

inline int square_of(const Board& board, char man) {
    return static_cast<int>(std::find(board.begin(), board.end(), man) - board.begin());
}

inline int count(const Board& board, char man) {
    return static_cast<int>(std::count(board.begin(), board.end(), man));
}

// The men on dark squares only; a1 is dark.
inline int count_on_dark(const Board& board, char man) {
    int n = 0;
    for (int sq = 0; sq < 64; sq++) if (board[sq] == man && (sq % 8 + sq / 8) % 2 == 0) n++;
    return n;
}

// Does a man of White (by_white = true) or Black attack the square?
inline bool attacked(const Board& board, int sq, bool by_white) {
    int file = sq % 8, rank = sq / 8;
    int behind = by_white ? rank - 1 : rank + 1;   // a white pawn attacks from one rank below
    char pawn = man_of('p', by_white);
    if (at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn) return true;
    for (auto [df, dr] : KNIGHT_STEPS)
        if (at(board, file + df, rank + dr) == man_of('n', by_white)) return true;
    for (auto [df, dr] : KING_STEPS) {
        int f = file + df, r = rank + dr;
        if (at(board, f, r) == man_of('k', by_white)) return true;
        while (at(board, f, r) == '.') { f += df; r += dr; }
        char man = at(board, f, r);
        if (man == man_of('q', by_white) || man == man_of(df && dr ? 'b' : 'r', by_white)) return true;
    }
    return false;
}

inline bool in_check(const Board& board, bool white) {
    return attacked(board, square_of(board, man_of('k', white)), !white);
}

// ---- Moves ----

// The squares the man on `from` may move to, before asking whether its king is then in check, from
// a1 to h8.
inline std::vector<int> targets(const Position& p, int from) {
    const Board& board = p.board;
    bool white = p.white_to_move;
    int file = from % 8, rank = from / 8;
    char k = kind(board[from]);
    std::vector<int> squares;
    if (k == 'p') {
        int up = white ? 1 : -1;
        if (at(board, file, rank + up) == '.') {
            squares.push_back(from + 8 * up);
            if (rank == (white ? 1 : 6) && at(board, file, rank + 2 * up) == '.') squares.push_back(from + 16 * up);
        }
        for (int df : {-1, 1}) {
            char man = at(board, file + df, rank + up);
            int to = from + 8 * up + df;
            if (is_own(man, !white) || (man == '.' && to == p.en_passant)) squares.push_back(to);
        }
    } else {
        for (auto [df, dr] : steps(k)) {
            int f = file + df, r = rank + dr;
            if (k != 'n' && k != 'k')
                while (at(board, f, r) == '.') { squares.push_back(8 * r + f); f += df; r += dr; }
            char man = at(board, f, r);
            if (man == '.' || is_own(man, !white)) squares.push_back(8 * r + f);
        }
        if (k == 'k')
            for (int i : white ? std::array{0, 1} : std::array{2, 3})
                if (p.rooks[i] != NONE) squares.push_back(p.rooks[i]);
    }
    std::sort(squares.begin(), squares.end());
    return squares;
}

inline bool is_castling(const Position& p, Move m) {
    return kind(p.board[m.from]) == 'k' && is_own(p.board[m.to], p.white_to_move);
}

// The board after a move.
inline Board move_men(const Position& p, Move m) {
    Board board = p.board;
    char man = board[m.from];
    int first = m.from - m.from % 8;
    if (is_castling(p, m)) {
        char rook = board[m.to];
        bool king_side = m.to > m.from;
        board[m.from] = board[m.to] = '.';
        board[first + (king_side ? 6 : 2)] = man;
        board[first + (king_side ? 5 : 3)] = rook;
        return board;
    }
    if (kind(man) == 'p' && m.from % 8 != m.to % 8 && board[m.to] == '.')
        board[first + m.to % 8] = '.';   // the pawn taken en passant
    board[m.from] = '.';
    board[m.to] = m.promotion ? man_of(m.promotion, p.white_to_move) : man;
    return board;
}

// May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
// else may stand, and the king may not start, pass or land on an attacked square.
inline bool may_castle(const Position& p, int king, int rook) {
    int first = king - king % 8;
    int king_to = first + (rook > king ? 6 : 2), rook_to = first + (rook > king ? 5 : 3);
    for (int sq = first; sq < first + 8; sq++) {
        bool king_path = sq >= std::min(king, king_to) && sq <= std::max(king, king_to);
        bool rook_path = sq >= std::min(rook, rook_to) && sq <= std::max(rook, rook_to);
        if ((king_path || rook_path) && p.board[sq] != '.' && sq != king && sq != rook) return false;
        if (king_path && attacked(p.board, sq, !p.white_to_move)) return false;
    }
    return true;
}

inline bool is_legal(const Position& p, Move m) {
    if (is_castling(p, m) && !may_castle(p, m.from, m.to)) return false;
    return !in_check(move_men(p, m), p.white_to_move);
}

// Can the side to move legally capture onto the en passant square?
inline bool can_capture_en_passant(const Position& p, int square) {
    int file = square % 8, rank = p.white_to_move ? 4 : 3;   // the rank its pawns capture from
    for (int df : {-1, 1})
        if (at(p.board, file + df, rank) == man_of('p', p.white_to_move) &&
            is_legal(p, {8 * rank + file + df, square})) return true;
    return false;
}

}  // namespace detail

// The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
inline std::vector<Move> legal_moves(const Position& p) {
    using namespace detail;
    std::vector<Move> moves;
    for (int from = 0; from < 64; from++) {
        if (!is_own(p.board[from], p.white_to_move)) continue;
        for (int to : targets(p, from)) {
            if (!is_legal(p, {from, to})) continue;
            if (kind(p.board[from]) == 'p' && (to < 8 || to >= 56))
                for (char promotion : {'q', 'r', 'b', 'n'}) moves.push_back({from, to, promotion});
            else
                moves.push_back({from, to});
        }
    }
    return moves;
}

// The position after a legal move.
inline Position after_move(const Position& p, Move m) {
    using namespace detail;
    char k = kind(p.board[m.from]);
    bool capture = p.board[m.to] != '.' && !is_castling(p, m);
    Position q = p;
    q.board = move_men(p, m);
    q.white_to_move = !p.white_to_move;
    // A castling right goes when its king moves, or its rook moves or is taken.
    for (int i = 0; i < 4; i++) {
        bool king_moved = k == 'k' && (i < 2) == p.white_to_move;
        if (king_moved || q.rooks[i] == m.from || q.rooks[i] == m.to) q.rooks[i] = NONE;
    }
    q.halfmove = k == 'p' || capture ? 0 : p.halfmove + 1;
    q.en_passant = NONE;
    int passed = (m.from + m.to) / 2;
    if (k == 'p' && std::abs(m.to - m.from) == 16 && can_capture_en_passant(q, passed)) q.en_passant = passed;
    return q;
}

// The number of lines of `depth` legal moves.
inline long long perft(const Position& p, int depth) {
    if (depth == 0) return 1;
    std::vector<Move> moves = legal_moves(p);
    if (depth == 1) return static_cast<long long>(moves.size());
    long long total = 0;
    for (Move m : moves) total += perft(after_move(p, m), depth - 1);
    return total;
}

// ---- Reading a FEN ----

namespace detail {

[[noreturn]] inline void refuse(const char* why) { throw std::invalid_argument(why); }

inline bool all_in(const std::string& field, const char* allowed) {
    return field.find_first_not_of(allowed) == std::string::npos;
}

// A field that must be a number or "-": its value (at most 9999), 0 for "-".
inline int number(const std::string& field) {
    if (field == "-") return 0;
    if (!all_in(field, "0123456789")) refuse("syntax");
    int n = 0;
    for (char c : field) n = std::min(10 * n + (c - '0'), 9999);
    return n;
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
// stands on another file than the rights before it have given: both colours start alike.
inline std::array<int, 4> read_castling(const std::string& field, const Board& board) {
    std::array<int, 4> rooks{NONE, NONE, NONE, NONE};
    int king_file = NONE;
    std::array<int, 2> rook_files{NONE, NONE};   // king side, queen side
    if (field == "-") return rooks;
    for (char c : field) {
        bool white = is_own(c, true);
        char letter = kind(c), rook = man_of('r', white);
        int first = white ? 0 : 56, king = square_of(board, man_of('k', white)) - first, file = NONE;
        if (king < 0 || king > 7) continue;
        if (letter == 'k') { for (int f = king + 1; f < 8; f++) if (board[first + f] == rook) file = f; }
        else if (letter == 'q') { for (int f = king - 1; f >= 0; f--) if (board[first + f] == rook) file = f; }
        else if (board[first + letter - 'a'] == rook) file = letter - 'a';
        if (file == NONE) continue;
        int side = file > king ? 0 : 1;
        if (king_file != NONE && king_file != king) continue;
        if (rook_files[side] != NONE && rook_files[side] != file) continue;
        king_file = king;
        rook_files[side] = file;
        rooks[(white ? 0 : 2) + side] = first + file;
    }
    return rooks;
}

inline int count_men(const Board& board, bool white) {
    return static_cast<int>(std::count_if(board.begin(), board.end(), [white](char man) { return is_own(man, white); }));
}

// Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
// captures than the other side has lost men. Null when there is nothing of the kind.
inline const char* material_problem(const Board& board) {
    for (bool white : {true, false}) {
        int pawns = count(board, man_of('p', white));
        int dark = count_on_dark(board, man_of('b', white)), light = count(board, man_of('b', white)) - dark;
        int extra = 0;
        for (int beyond : {count(board, man_of('q', white)) - 1, count(board, man_of('r', white)) - 2,
                           count(board, man_of('n', white)) - 2, dark - 1, light - 1}) extra += std::max(0, beyond);
        if (pawns > 8) return "pawns";
        if (count_men(board, white) > 16) return "pieces";
        if (extra > 8 - pawns) return "promo";
    }
    for (bool white : {true, false}) {
        // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
        // the h-file, from the first j starting files, one pawn from each.
        std::array<int, 9> fewest{};
        for (int file = 0; file < 8; file++)
            for (int rank = 1; rank < 7; rank++) {
                if (at(board, file, rank) != man_of('p', white)) continue;
                std::array<int, 9> next{99};
                for (int j = 1; j <= 8; j++) next[j] = std::min(next[j - 1], fewest[j - 1] + std::abs(file - (j - 1)));
                fewest = next;
            }
        if (fewest[8] > 16 - count_men(board, !white)) return "captures";
    }
    return nullptr;
}

// A man put on a square.
struct Put { int square; char man; };

// With these men put on the board, is the king of White (white = true) or Black out of check?
inline bool safe_with(Board board, bool white, std::initializer_list<Put> puts) {
    for (auto [square, man] : puts) board[square] = man;
    return !in_check(board, white);
}

// Did the check on the side to move come from a last move? True when some move of the other side,
// the mover, made back, leaves the king out of check. With en_passant (a square), only the two-square
// advance it records; with quiet, only moves that leave the halfmove clock running.
inline bool check_explained(const Position& p, int en_passant, bool quiet) {
    const Board& b = p.board;
    bool white = p.white_to_move, mover = !white;
    char pawn = man_of('p', mover);
    int up = mover ? 8 : -8;   // the way the mover's pawns go
    if (en_passant != NONE) return safe_with(b, white, {{en_passant - up, pawn}, {en_passant + up, '.'}});
    int men = count_men(b, white);
    // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    // passant, and a pawn that promoted: each only if a man or a pawn is missing.
    char taken = men < 16 && !quiet ? man_of('n', white) : '.';
    bool passant = men < 16 && count(b, man_of('p', white)) < 8, promoted = count(b, pawn) < 8;
    for (int to = 0; to < 64; to++) {
        if (!is_own(b[to], mover)) continue;
        char man = b[to], k = kind(man);
        int file = to % 8, rank = to / 8, behind = to - up;
        int height = mover ? rank : 7 - rank;   // the rank, counted from the mover's side
        bool promotion = promoted && k != 'k' && height == 7;
        if (!quiet && (k == 'p' ? height >= 2 : promotion)) {
            // a pawn's advance, or its capture (promoting on the last rank)
            if (b[behind] == '.' && safe_with(b, white, {{behind, pawn}, {to, '.'}})) return true;
            if (k == 'p' && height == 3 && b[behind] == '.' && b[behind - up] == '.' &&
                safe_with(b, white, {{behind - up, pawn}, {to, '.'}})) return true;
            for (int df : {-1, 1}) {
                if (at(b, file + df, behind / 8) != '.') continue;
                if (taken != '.' && safe_with(b, white, {{behind + df, pawn}, {to, taken}})) return true;
                if (k == 'p' && passant && height == 5 && b[behind] == '.' &&
                    safe_with(b, white, {{behind + df, pawn}, {to, '.'}, {behind, man_of('p', white)}})) return true;
            }
        }
        if (k == 'p') continue;
        for (auto [df, dr] : steps(k))   // a piece's move
            for (int f = file + df, r = rank + dr; at(b, f, r) == '.'; f += df, r += dr) {
                if (safe_with(b, white, {{8 * r + f, man}, {to, taken}})) return true;
                if (k == 'n' || k == 'k') break;
            }
        if (k == 'k' && height == 0 && (file == 2 || file == 6)) {   // castling, from any files
            int rook = file == 6 ? to - 1 : to + 1, first = 8 * rank;
            if (b[rook] != man_of('r', mover)) continue;
            for (int kf = 1; kf <= 6; kf++)
                for (int rf = 0; rf <= 7; rf++) {
                    if (file == 6 ? rf <= kf : rf >= kf) continue;
                    int king_from = first + kf, rook_from = first + rf;
                    if (b[king_from] != '.' && king_from != to && king_from != rook) continue;
                    if (b[rook_from] != '.' && rook_from != to && rook_from != rook) continue;
                    if (safe_with(b, white, {{to, '.'}, {rook, '.'}, {king_from, man}, {rook_from, b[rook]}})) return true;
                }
        }
    }
    return false;
}

}  // namespace detail

// Reads a FEN. Throws std::invalid_argument when it is refused; what() says why: syntax, kings,
// pawnrank, oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict).
inline Position read_fen(const std::string& fen, bool strict = true) {
    using namespace detail;
    // the fields; those after the side to move may be missing
    std::array<std::string, 6> fields{"", "", "-", "-", "-", "-"};
    std::istringstream in(fen);
    int given = 0;
    for (std::string field; given < 6 && in >> field; given++) fields[given] = field;
    if (given < 2) refuse("syntax");
    const auto& [placement, side, castling, ep, clock, moves] = fields;

    // the board
    Position p;
    p.board.fill('.');
    int rank = 7, file = 0;
    for (char c : placement) {
        if (c == '/') {
            if (file != 8 || rank == 0) refuse("syntax");
            rank--;
            file = 0;
        } else if (c >= '1' && c <= '8') {
            file += c - '0';
        } else {
            if (std::string("pnbrqkPNBRQK").find(c) == std::string::npos || file > 7) refuse("syntax");
            p.board[8 * rank + file++] = c;
        }
    }
    if (file != 8 || rank != 0) refuse("syntax");

    // the other fields
    if (side != "w" && side != "b") refuse("syntax");
    if (castling != "-" && !all_in(castling, "KQkqABCDEFGHabcdefgh")) refuse("syntax");
    if (ep != "-" && (ep.size() != 2 || ep[0] < 'a' || ep[0] > 'h' || ep[1] < '1' || ep[1] > '8')) refuse("syntax");
    bool white = p.white_to_move = side == "w";
    p.halfmove = number(clock);
    number(moves);
    if (count(p.board, 'K') != 1 || count(p.board, 'k') != 1) refuse("kings");
    for (int f = 0; f < 8; f++)
        if (kind(p.board[f]) == 'p' || kind(p.board[56 + f]) == 'p') refuse("pawnrank");
    p.rooks = read_castling(castling, p.board);

    // The en passant square stands only behind a pawn that has just advanced two squares.
    int square = NONE, up = white ? 8 : -8;
    if (ep != "-" && ep[1] == (white ? '6' : '3') && p.halfmove == 0) {
        int s = 8 * (ep[1] - '1') + ep[0] - 'a';
        if (p.board[s] == '.' && p.board[s + up] == '.' && p.board[s - up] == man_of('p', !white)) square = s;
    }

    if (in_check(p.board, !white)) refuse("oppcheck");
    if (strict) {
        if (const char* problem = material_problem(p.board)) refuse(problem);
        if (square != NONE && !check_explained(p, square, false)) square = NONE;
        if (square == NONE && in_check(p.board, white) && !(p.halfmove > 0 && check_explained(p, NONE, true))) {
            if (!check_explained(p, NONE, false)) refuse("checks");
            p.halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if (square != NONE && can_capture_en_passant(p, square)) p.en_passant = square;
    return p;
}

// ---- The static tests ----

namespace detail {

// 1. The material test: has the side that would mate too little material to mate at all?
inline bool material_test(const Position& p, bool white) {
    const Board& b = p.board;
    bool mater = !white;
    if (count(b, man_of('q', mater)) + count(b, man_of('r', mater)) > 0) return false;
    int knights = count(b, man_of('n', mater)), bishops = count(b, man_of('b', mater));
    if (knights + bishops == 0) return count(b, man_of('p', mater)) == 0;   // a king, or a king and pawns
    if (count(b, 'P') + count(b, 'p') > 0) return false;
    int own_knights = count(b, man_of('n', white)), own_bishops = count(b, man_of('b', white));
    if (knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
        return knights == 1 && bishops == 0 && own_knights + own_bishops + count(b, man_of('r', white)) == 0;
    // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    int dark = count_on_dark(b, man_of('b', mater)), own_dark = count_on_dark(b, man_of('b', white));
    if (dark > 0 && dark < bishops) return false;
    return own_knights == 0 && (dark > 0 ? own_bishops - own_dark : own_dark) == 0;
}

// 2. What the lock detector (lock.hpp) reads from this position.
inline lock_full::Pieces pieces_of(const Position& p) {
    auto set = [&p](char man) {
        std::uint64_t s = 0;
        for (int sq = 0; sq < 64; sq++) if (p.board[sq] == man) s |= std::uint64_t{1} << sq;
        return s;
    };
    return {set('P'), set('p'), set('K'), set('k'), set('B'), set('b'), set('N'), set('n'), set('R'), set('r'), set('Q'), set('q'),
            p.white_to_move, p.en_passant != NONE, p.rooks[0] != NONE || p.rooks[1] != NONE, p.rooks[2] != NONE || p.rooks[3] != NONE};
}

// Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
// move while an en passant capture stood, and a step out of a pawn's check. While an en passant
// capture stands they are not asked.
inline bool tests_change(const Position& p, const Position& q) {
    if (q.en_passant != NONE) return false;
    int king = square_of(p.board, man_of('k', p.white_to_move)), ahead = king / 8 + (p.white_to_move ? 1 : -1);
    char pawn = man_of('p', !p.white_to_move);
    bool pawn_check = at(p.board, king % 8 - 1, ahead) == pawn || at(p.board, king % 8 + 1, ahead) == pawn;
    return q.halfmove == 0 || p.en_passant != NONE || pawn_check;
}

// ---- The searches ----

// What makes two positions the same: all but the halfmove clock.
using Key = std::tuple<Board, bool, std::array<int, 4>, int>;
inline Key key(const Position& p) { return {p.board, p.white_to_move, p.rooks, p.en_passant}; }

Proof prove(const Position& p, bool white, int move_rule, const std::set<Key>& drawn, bool changed);

// What a search keeps.
struct Search {
    bool white;                        // the side asked about
    int budget;                        // the moves it may play
    std::set<Key> drawn;               // where the repetition rule ends the game
    int nodes = 0;                     // the moves played so far
    Reason reason = Reason::budget;    // why it fails, once it does
    std::map<Key, int> seen{};         // the positions met, with their halfmove clocks

    bool fails(Reason why) {
        reason = why;
        return false;
    }

    // 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
    // from this position end without a mate, within `depth` plies? changed: can the static tests say
    // something new here?
    bool domino(const Position& p, int depth, bool changed = false) {
        if (drawn.count(key(p)) || !seen.emplace(key(p), p.halfmove).second) return true;
        if (changed && (material_test(p, white) || lock_full::locked(pieces_of(p), white))) return true;
        std::vector<Move> moves = legal_moves(p);
        if (moves.empty())   // a mate of the side asked about; if not, a stalemate or a mate of the other side
            return !in_check(p.board, white) || fails(Reason::mate);
        if (depth == 0) return fails(Reason::horizon);
        for (Move m : moves) {
            if (nodes == budget) return fails(Reason::budget);
            nodes++;
            Position q = after_move(p, m);
            if (!domino(q, depth - 1, tests_change(p, q))) return false;
        }
        return true;
    }

    // 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
    // move starts the clock again; what can follow that move the ladder says. Does every line from
    // this position end without a mate, and with every such move leading where no mate can follow?
    // clock: the bound (clock.hpp), or null; dead: the positions after such moves where none can.
    bool outlasts(const Position& p, int move_rule, Clock* clock, std::set<Key>& dead) {
        auto [met, fresh] = seen.emplace(key(p), p.halfmove);
        // met with as many plies left, or more
        if (drawn.count(key(p)) || (!fresh && met->second <= p.halfmove)) return true;
        met->second = p.halfmove;
        int left = move_rule - p.halfmove;
        if (left <= 0 || (clock && !clock->in_time(p.board, p.white_to_move, left))) return true;
        std::vector<Position> after;
        for (Move m : legal_moves(p)) after.push_back(after_move(p, m));
        // the captures and pawn moves first
        std::stable_partition(after.begin(), after.end(), [](const Position& q) { return q.halfmove == 0; });
        for (const Position& q : after) {
            if (nodes >= budget) return fails(Reason::budget);
            nodes++;
            if (q.white_to_move == white && in_check(q.board, white) && legal_moves(q).empty()) return fails(Reason::mate);
            if (q.halfmove > 0) {
                if (!outlasts(q, move_rule, clock, dead)) return false;
            } else if (!dead.count(key(q))) {
                Proof proof = prove(q, white, 0, {}, true);
                nodes += proof.nodes;
                if (!proof.proven) return fails(Reason::horizon);
                dead.insert(key(q));
            }
        }
        return true;
    }
};

// 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
// of them a move after any move of the side asked about. Not asked while that side may castle, nor
// where the game is over.
inline bool stuck_mater(const Position& p, bool white) {
    if (p.white_to_move != white || p.rooks[white ? 0 : 2] != NONE || p.rooks[white ? 1 : 3] != NONE) return false;
    for (char kind : {'n', 'b', 'r', 'q'}) if (count(p.board, man_of(kind, !white)) > 0) return false;
    std::vector<Move> moves = legal_moves(p);
    return std::all_of(moves.begin(), moves.end(), [&p](Move m) { return legal_moves(after_move(p, m)).empty(); });
}

// The ladder. drawn: the positions where the repetition rule ends the game; changed: can the static
// tests say something new here?
inline Proof prove(const Position& p, bool white, int move_rule, const std::set<Key>& drawn, bool changed) {
    if (changed && material_test(p, white)) return {true, Reason::material, 0};
    lock_full::Pieces pieces = pieces_of(p);
    if ((changed && lock_full::locked(pieces, white)) || lock_full::stalemated_flagged(pieces, white)) return {true, Reason::lock, 0};
    Search first{white, DOMINO_NODES, {}};
    if (first.domino(p, DOMINO_PLIES)) return {true, Reason::domino, first.nodes};
    int nodes = first.nodes;
    Reason reason = first.reason;
    if (reason != Reason::mate) {
        if (stuck_mater(p, white)) return {true, Reason::stuck, nodes};
        Search deep{white, DEEP_NODES, {}};
        bool proven = deep.domino(p, DEEP_PLIES);
        nodes += deep.nodes;
        reason = deep.reason;
        if (proven) return {true, Reason::deep, nodes};
    } else if (nodes == 0) {
        return {false, reason, 0};   // mated already
    }
    if (move_rule > 0 && p.halfmove + RULE_PLIES >= move_rule) {
        Search search{white, RULE_NODES, drawn};
        Clock clock(p.board, white);
        bool castling = std::any_of(p.rooks.begin(), p.rooks.end(), [](int rook) { return rook != NONE; });
        std::set<Key> dead;
        bool proven = p.halfmove >= move_rule || search.outlasts(p, move_rule, castling ? nullptr : &clock, dead);
        return {proven, proven ? Reason::rules : search.reason, nodes + std::min(search.nodes, RULE_NODES)};
    }
    if (!drawn.empty()) {
        Search search{white, first.reason == Reason::mate ? DOMINO_NODES : DEEP_NODES, drawn};
        bool proven = search.domino(p, DEEP_PLIES);
        return {proven, proven ? Reason::rules : search.reason, nodes + search.nodes};
    }
    return {false, reason, nodes};
}

}  // namespace detail

// Can White (white = true) or Black never be mated, whatever legal moves are played? move_rule: the
// plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
inline Proof cannot_be_mated(const Position& p, bool white, int move_rule = 0) {
    return detail::prove(p, white, move_rule, {}, true);
}

// ---- A game ----

// A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
// fifty_moves; and at fivefold repetition, or at threefold with threefold.
class Game {
public:
    explicit Game(const Position& position, bool fifty_moves = false, bool threefold = false)
        : fifty_moves_(fifty_moves), threefold_(threefold), position_(position), history_{detail::key(position)} { judge(true); }

    const Position& position() const { return position_; }
    Result result() const { return result_; }              // ongoing until the game ends
    int ply() const { return ply_; }                       // plies played
    int repetitions() const { return repetitions_; }       // how many times the position has occurred
    int white_down_at() const { return white_down_at_; }   // the ply at which each side was proven unable to mate, or NONE
    int black_down_at() const { return black_down_at_; }

    // Plays a move and brings the result up to date; false when it is not legal or the game is over.
    bool play(Move move) {
        if (result_ != Result::ongoing) return false;
        std::vector<Move> moves = legal_moves(position_);
        if (std::none_of(moves.begin(), moves.end(), [move](Move m) {
                return m.from == move.from && m.to == move.to && m.promotion == move.promotion; })) return false;
        const Position before = position_;
        position_ = after_move(before, move);
        ply_++;
        // A position before a capture or a pawn move can never come back.
        if (position_.halfmove == 0) history_.clear();
        history_.push_back(detail::key(position_));
        repetitions_ = static_cast<int>(std::count(history_.begin(), history_.end(), history_.back()));
        judge(detail::tests_change(before, position_));
        return true;
    }

    // May the player to move claim a draw (the 50-move rule or threefold repetition)?
    bool can_claim() const { return result_ == Result::ongoing && (position_.halfmove >= 100 || repetitions_ >= 3); }

    // The result if the flag of White (white = true) or Black falls now, or that side resigns.
    Result verdict(bool white, bool resigns = false) const {
        if (result_ != Result::ongoing) return result_;
        bool draw = (white ? black_down_at_ : white_down_at_) != NONE;   // the opponent can never mate
        if (draw) return resigns ? Result::draw_on_resignation : Result::draw_on_time;
        if (white) return resigns ? Result::black_by_resignation : Result::black_on_time;
        return resigns ? Result::white_by_resignation : Result::white_on_time;
    }

private:
    // How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
    // a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
    // the game. changed: can the static tests say something new?
    void judge(bool changed) {
        const Position& p = position_;
        if (legal_moves(p).empty()) {
            if (!detail::in_check(p.board, p.white_to_move)) result_ = Result::stalemate;
            else result_ = p.white_to_move ? Result::black_mates : Result::white_mates;
            return;
        }
        const int move_rule = fifty_moves_ ? 100 : 150, repetition = threefold_ ? 3 : 5;
        std::set<detail::Key> drawn;   // the positions before this one that need to occur only once more
        for (auto it = history_.begin(); it != history_.end() - 1; ++it)
            if (std::count(history_.begin(), history_.end() - 1, *it) >= repetition - 1) drawn.insert(*it);
        if (white_down_at_ == NONE && detail::prove(p, false, move_rule, drawn, changed).proven) white_down_at_ = ply_;
        if (black_down_at_ == NONE && detail::prove(p, true, move_rule, drawn, changed).proven) black_down_at_ = ply_;
        if (p.halfmove >= move_rule) result_ = fifty_moves_ ? Result::fifty_moves : Result::seventy_five_moves;
        else if (repetitions_ >= repetition) result_ = threefold_ ? Result::threefold : Result::fivefold;
        else if (white_down_at_ != NONE && black_down_at_ != NONE) result_ = Result::dead_position;
    }

    bool fifty_moves_, threefold_;
    Position position_;
    Result result_ = Result::ongoing;
    int ply_ = 0, repetitions_ = 1, white_down_at_ = NONE, black_down_at_ = NONE;
    std::vector<detail::Key> history_;   // the positions since the last capture or pawn move
};

}  // namespace mateless::arbiter
