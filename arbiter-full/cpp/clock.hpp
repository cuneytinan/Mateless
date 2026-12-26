// Mateless's clock bound, in its simplest form.
//
// Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
// Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
// how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
// first, and the search (arbiter.hpp) need not look at that position's moves.
//
// The answer is a lower bound: it never says "too late" of something that can come in time. Every
// man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
//
//   a mate       on some square the king can walk to, one man checks it and the men of the other side
//                together cover every flight the pawns leave open, or a man of its own stands
//                there. Each of them walks to the square it covers its share from.
//   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
//   a pawn move  at once, or once the man in front of the pawn has stepped aside.
//
// The two sides move in turns and either may wait, so the plies follow from the moves each side
// needs.
//
// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
#pragma once

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <map>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

namespace mateless::arbiter {

// The clock bound for one side, on boards with these pawns and these men.
class Clock {
public:
    using Board = std::array<char, 64>;   // a1 first, '.' for an empty square

    // The bound for the side asked about, White (white = true) or Black.
    Clock(const Board& board, bool white) : white_(white) {
        for (int sq = 0; sq < 64; sq++) {
            char man = board[sq];
            pawns_[sq] = kind(man) == 'p' ? man : '.';
            if (kind(man) != 'p') continue;
            int rank = sq / 8 + (is_white(man) ? 1 : -1);
            for (int df : {-1, 1}) if (on_board(sq % 8 + df, rank)) guarded_[is_white(man)] |= bit(8 * rank + sq % 8 + df);
        }
        for (char man : std::string("PNBRQpnbrq")) {
            std::string left(board.begin(), board.end());
            auto place = left.find(man);
            if (place == std::string::npos) continue;
            left.erase(place, 1);
            if (leaves_a_mate(left)) counts_ += man;
        }
    }

    // Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
    // board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
    // passant capture stands near the move rule: the pawn has just moved.)
    bool in_time(const Board& board, bool white_to_move, int plies) {
        Men men;
        for (int sq = 0; sq < 64; sq++) if (board[sq] != '.' && kind(board[sq]) != 'p') men.push_back({board[sq], sq});
        return exit_in_time(board, men, white_to_move, plies) || mate_in_time(men, white_to_move, plies);
    }

private:
    static constexpr int FAR = 99;         // the moves to a square a man never reaches
    static constexpr int EXACT_MEN = 4;    // with more men than this, the cover of a net is counted roughly

    using Man = std::pair<char, int>;      // a man and its square
    using Men = std::vector<Man>;
    using Distances = std::array<int, 64>;
    // A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the net).
    struct Help { int moves, covers; };

    bool white_;                           // the side asked about
    Board pawns_{};                        // the board with nothing but its pawns
    std::uint64_t guarded_[2] = {0, 0};    // the squares each side's pawns attack; [1] is White's
    std::string counts_;                   // the men whose capture may leave a mate possible
    std::map<Man, Distances> distances_;   // what is worked out once, when asked
    std::map<std::pair<Man, int>, std::vector<Help>> helps_;

    static bool is_white(char man) { return man >= 'A' && man <= 'Z'; }
    static bool is_own(char man, bool white) { return white ? is_white(man) : man >= 'a' && man <= 'z'; }
    static char kind(char man) { return is_white(man) ? static_cast<char>(man + 32) : man; }
    static bool on_board(int file, int rank) { return file >= 0 && file < 8 && rank >= 0 && rank < 8; }
    static std::uint64_t bit(int sq) { return std::uint64_t{1} << sq; }

    // A king's steps are a rook's and a bishop's.
    static std::vector<std::pair<int, int>> steps(char kind) {
        if (kind == 'n') return {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
        if (kind == 'r') return {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
        if (kind == 'b') return {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}};
        return {{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}};
    }

    // A capture does not count when it leaves the other side a bare king, or one knight or bishop against
    // a bare king. men: those left after it.
    bool leaves_a_mate(const std::string& men) const {
        int own = 0, other = 0, light = 0;   // kings apart; light: the knights and bishops of the other side
        for (char man : men) {
            if (man == '.' || kind(man) == 'k') continue;
            if (is_own(man, white_)) { own++; continue; }
            other++;
            if (kind(man) == 'n' || kind(man) == 'b') light++;
        }
        return other > 1 || (other == 1 && !(light == 1 && own == 0));
    }

    bool counts(char man) const { return counts_.find(man) != std::string::npos; }

    // The squares a man attacks: up to the first pawn, which it attacks too.
    std::uint64_t attacks(char man, int from) const {
        std::uint64_t set = 0;
        for (auto [df, dr] : steps(kind(man)))
            for (int f = from % 8 + df, r = from / 8 + dr; on_board(f, r); f += df, r += dr) {
                set |= bit(8 * r + f);
                if (kind(man) == 'n' || kind(man) == 'k' || pawns_[8 * r + f] != '.') break;
            }
        return set;
    }

    // The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
    // attacks.
    const Distances& distances(Man man) {
        auto [known, fresh] = distances_.try_emplace(man);
        Distances& d = known->second;
        if (!fresh) return d;
        d.fill(FAR);
        d[man.second] = 0;
        std::uint64_t closed = kind(man.first) == 'k' ? guarded_[!is_white(man.first)] : 0;
        std::vector<int> queue{man.second};
        for (std::size_t i = 0; i < queue.size(); i++) {
            std::uint64_t next = attacks(man.first, queue[i]) & ~closed;
            for (int to = 0; to < 64; to++)
                if ((next & bit(to)) && pawns_[to] == '.' && d[to] == FAR) { d[to] = d[queue[i]] + 1; queue.push_back(to); }
        }
        return d;
    }

    // The plies until one side has made `moves` moves, the last of them ending the line, and the other
    // side `others` before it; first: the side that ends the line is to move.
    static int line(int moves, int others, bool first) {
        return first ? 2 * std::max(moves, others + 1) - 1 : 2 * std::max(moves, others);
    }

    // ---- A capture or a pawn move ----

    bool exit_in_time(const Board& board, const Men& men, bool white_to_move, int plies) {
        for (int sq = 0; sq < 64; sq++) {
            char man = board[sq];
            if (man == '.' || kind(man) == 'k') continue;
            // the side that takes it, and whether it is to move
            bool by_white = !is_white(man), first = white_to_move == by_white;
            if (kind(man) == 'p') {
                int ahead = sq + (by_white ? -8 : 8);
                if (pawns_[ahead] == '.' && (board[ahead] != '.' || first ? 2 : 1) <= plies) return true;   // it advances
                for (int df : {-1, 1})   // it takes a pawn
                    if (on_board(sq % 8 + df, 0) && is_own(pawns_[ahead + df], by_white) && counts(pawns_[ahead + df]) &&
                        (first ? 2 : 1) <= plies) return true;
                if (!counts(man)) continue;
                for (Man taker : men) {   // a man takes it
                    if (!is_own(taker.first, by_white)) continue;
                    const Distances& d = distances(taker);
                    for (int to = 0; to < 64; to++)
                        if (d[to] != FAR && line(d[to] + 1, 0, first) <= plies && (attacks(taker.first, to) & bit(sq))) return true;
                }
            } else if (counts(man)) {
                const Distances& own = distances({man, sq});
                for (Man taker : men) {   // a man takes it, on the way or on its square
                    if (!is_own(taker.first, by_white)) continue;
                    const Distances& d = distances(taker);
                    for (int to = 0; to < 64; to++)
                        if (to != taker.second && d[to] != FAR && own[to] != FAR && line(d[to], own[to], first) <= plies) return true;
                }
                for (int to = 0; to < 64; to++)   // a pawn takes it
                    if ((guarded_[by_white] & bit(to)) && own[to] != FAR && line(1, own[to], first) <= plies) return true;
            }
        }
        return false;
    }

    // ---- A mate ----

    // The squares of the net round a king on k: k itself, then the flights the pawns leave open.
    std::vector<int> net(int k) const {
        std::vector<int> squares{k};
        for (auto [df, dr] : steps('k')) {
            int to = k + 8 * dr + df;
            if (on_board(k % 8 + df, k / 8 + dr) && !is_own(pawns_[to], white_) && !(guarded_[!white_] & bit(to))) squares.push_back(to);
        }
        return squares;
    }

    // The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
    // nothing more than one before it is left out. A king covers nothing from beside the other king, so
    // it never gives the check.
    const std::vector<Help>& helps(Man man, int k) {
        auto [known, fresh] = helps_.try_emplace({man, k});
        std::vector<Help>& ways = known->second;
        if (!fresh) return ways;
        const std::vector<int> squares = net(k);
        const Distances& d = distances(man);
        std::vector<int> places;
        for (int to = 0; to < 64; to++) {
            bool beside = std::abs(to % 8 - k % 8) <= 1 && std::abs(to / 8 - k / 8) <= 1;
            if (d[to] != FAR && to != k && !(kind(man.first) == 'k' && beside)) places.push_back(to);
        }
        std::stable_sort(places.begin(), places.end(), [&d](int a, int b) { return d[a] < d[b]; });
        for (int to : places) {
            std::uint64_t set = attacks(man.first, to);
            int covers = 0;
            for (std::size_t i = 0; i < squares.size(); i++) if (set & bit(squares[i])) covers |= 1 << i;
            if (covers && std::all_of(ways.begin(), ways.end(), [covers](Help way) { return (covers & ~way.covers) != 0; }))
                ways.push_back({d[to], covers});
        }
        return ways;
    }

    // Can the men from number `from` on cover the squares `need` of the net round a king on k in so many
    // moves in all? With more than EXACT_MEN men: can each square alone be covered by one of them?
    bool covered(const Men& men, std::size_t from, int k, int need, int moves) {
        if (!need) return true;
        if (men.size() > EXACT_MEN) {
            for (Man man : men)
                for (Help way : helps(man, k)) if (way.moves <= moves) need &= ~way.covers;
            return !need;
        }
        if (from == men.size()) return false;
        if (covered(men, from + 1, k, need, moves)) return true;   // without the first man
        for (Help way : helps(men[from], k))
            if (way.moves <= moves && (way.covers & need) && covered(men, from + 1, k, need & ~way.covers, moves - way.moves)) return true;
        return false;
    }

    // Can the net round a king on k close, `need` still open: men of the king's own side (own, from number
    // `from` on) may each stand on a flight, with king_moves moves left between them and the king; the
    // other side has `moves`.
    bool closes(const Men& men, const Men& own, std::size_t from, int k, int need, int king_moves, int moves) {
        if (from == own.size()) return covered(men, 0, k, need, moves);
        if (closes(men, own, from + 1, k, need, king_moves, moves)) return true;
        const std::vector<int> squares = net(k);
        const Distances& d = distances(own[from]);
        for (std::size_t i = 1; i < squares.size(); i++)
            if ((need >> i & 1) && d[squares[i]] <= king_moves &&
                closes(men, own, from + 1, k, need & ~(1 << i), king_moves - d[squares[i]], moves)) return true;
        return false;
    }

    bool mate_in_time(const Men& men, bool white_to_move, int plies) {
        bool first = white_to_move != white_;              // the side that mates is to move
        int moves = first ? (plies + 1) / 2 : plies / 2;   // the moves it has
        int king_moves = first ? moves - 1 : moves;        // and the other side
        if (moves < 1) return false;
        Men own, others;
        Man king;
        for (Man man : men) {
            if (!is_own(man.first, white_)) others.push_back(man);
            else if (kind(man.first) == 'k') king = man;
            else own.push_back(man);
        }
        const Distances& d = distances(king);
        for (int k = 0; k < 64; k++)
            if (d[k] <= king_moves && !(guarded_[!white_] & bit(k)) &&
                closes(others, own, 0, k, (1 << net(k).size()) - 1, king_moves - d[k], moves)) return true;
        return false;
    }
};

}  // namespace mateless::arbiter
