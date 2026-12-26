// Mateless's clock bound, in its simplest form.
//
// Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
// Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
// how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
// first, and the search (Arbiter.cs) need not look at that position's moves.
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
using System;
using System.Collections.Generic;
using System.Linq;

namespace Mateless;

/// <summary>The clock bound for one side, on boards with these pawns and these men.</summary>
public sealed class Clock
{
    const int Far = 99;        // the moves to a square a man never reaches
    const int ExactMen = 4;    // with more men than this, the cover of a net is counted roughly

    static readonly (int File, int Rank)[] KnightSteps = { (1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2) };
    static readonly (int File, int Rank)[] RookSteps = { (1, 0), (0, 1), (-1, 0), (0, -1) };
    static readonly (int File, int Rank)[] BishopSteps = { (1, 1), (-1, 1), (-1, -1), (1, -1) };
    static readonly (int File, int Rank)[] KingSteps = RookSteps.Concat(BishopSteps).ToArray();

    // A man on a square.
    readonly record struct Man(char Letter, int Square);
    // A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the net).
    readonly record struct Help(int Moves, int Covers);

    readonly bool white;                              // the side asked about
    readonly string pawns;                            // the board with nothing but its pawns
    readonly ulong guardedByWhite, guardedByBlack;    // the squares each side's pawns attack
    readonly HashSet<char> counts;                    // the men whose capture may leave a mate possible
    readonly Dictionary<Man, int[]> distances = new();          // what is worked out once, when asked
    readonly Dictionary<(Man, int), List<Help>> helps = new();

    /// <summary>The bound for the side asked about, White (white = true) or Black. board: 64 letters, a1 first,
    /// '.' for an empty square.</summary>
    public Clock(string board, bool white)
    {
        this.white = white;
        pawns = string.Concat(board.Select(man => Kind(man) == 'p' ? man : '.'));
        for (int sq = 0; sq < 64; sq++)
            foreach (int df in new[] { -1, 1 })
            {
                if (pawns[sq] == 'P' && OnBoard(sq % 8 + df, sq / 8 + 1)) guardedByWhite |= 1UL << (sq + 8 + df);
                if (pawns[sq] == 'p' && OnBoard(sq % 8 + df, sq / 8 - 1)) guardedByBlack |= 1UL << (sq - 8 + df);
            }
        counts = "PNBRQpnbrq".Where(man => board.Contains(man) && LeavesAMate(board.Remove(board.IndexOf(man), 1))).ToHashSet();
    }

    // A capture does not count when it leaves the other side a bare king, or one knight or bishop against
    // a bare king. men: those left after it.
    bool LeavesAMate(string men)
    {
        var left = men.Where(man => man != '.' && Kind(man) != 'k').ToList();
        var others = left.Where(man => !IsOwn(man, white)).ToList();
        return others.Count > 1 || (others.Count == 1 && !(Kind(others[0]) is 'n' or 'b' && left.Count == 1));
    }

    static bool IsWhite(char man) => man is >= 'A' and <= 'Z';
    static bool IsOwn(char man, bool white) => white ? IsWhite(man) : man is >= 'a' and <= 'z';
    static char Kind(char man) => char.ToLowerInvariant(man);
    static bool OnBoard(int file, int rank) => file is >= 0 and < 8 && rank is >= 0 and < 8;
    static bool Has(ulong set, int sq) => (set >> sq & 1) != 0;

    ulong Guarded(bool byWhite) => byWhite ? guardedByWhite : guardedByBlack;

    // The squares a man attacks: up to the first pawn, which it attacks too.
    ulong Attacks(char man, int from)
    {
        char kind = Kind(man);
        ulong set = 0;
        foreach (var (df, dr) in kind switch { 'n' => KnightSteps, 'r' => RookSteps, 'b' => BishopSteps, _ => KingSteps })
            for (int f = from % 8 + df, r = from / 8 + dr; OnBoard(f, r); f += df, r += dr)
            {
                set |= 1UL << (8 * r + f);
                if (kind is 'n' or 'k' || pawns[8 * r + f] != '.') break;
            }
        return set;
    }

    // The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
    // attacks.
    int[] Distances(Man man)
    {
        if (distances.TryGetValue(man, out int[]? known)) return known;
        int[] d = distances[man] = Enumerable.Repeat(Far, 64).ToArray();
        ulong closed = Kind(man.Letter) == 'k' ? Guarded(!IsWhite(man.Letter)) : 0;
        var queue = new Queue<int>();
        d[man.Square] = 0;
        queue.Enqueue(man.Square);
        while (queue.TryDequeue(out int at))
        {
            ulong next = Attacks(man.Letter, at) & ~closed;
            for (int to = 0; to < 64; to++)
                if (Has(next, to) && pawns[to] == '.' && d[to] == Far) { d[to] = d[at] + 1; queue.Enqueue(to); }
        }
        return d;
    }

    // The plies until one side has made `moves` moves, the last of them ending the line, and the other
    // side `others` before it; first: the side that ends the line is to move.
    static int Line(int moves, int others, bool first) =>
        first ? 2 * Math.Max(moves, others + 1) - 1 : 2 * Math.Max(moves, others);

    /// <summary>Could a mate of the side asked about, a capture or a pawn move come within <c>plies</c> plies of
    /// this board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
    /// passant capture stands near the move rule: the pawn has just moved.)</summary>
    public bool InTime(string board, bool whiteToMove, int plies)
    {
        var men = Enumerable.Range(0, 64).Where(sq => board[sq] != '.' && Kind(board[sq]) != 'p')
            .Select(sq => new Man(board[sq], sq)).ToList();
        return ExitInTime(board, men, whiteToMove, plies) || MateInTime(men, whiteToMove, plies);
    }

    // ---- A capture or a pawn move ----

    bool ExitInTime(string board, List<Man> men, bool whiteToMove, int plies)
    {
        for (int sq = 0; sq < 64; sq++)
        {
            char man = board[sq];
            if (man == '.' || Kind(man) == 'k') continue;
            // the side that takes it, and whether it is to move
            bool byWhite = !IsWhite(man), first = whiteToMove == byWhite;
            var takers = men.Where(m => IsOwn(m.Letter, byWhite));
            if (Kind(man) == 'p')
            {
                int ahead = sq + (byWhite ? -8 : 8);
                if (pawns[ahead] == '.' && (first || board[ahead] != '.' ? 2 : 1) <= plies) return true;   // it advances
                foreach (int df in new[] { -1, 1 })   // it takes a pawn
                    if (OnBoard(sq % 8 + df, 0) && IsOwn(pawns[ahead + df], byWhite) && counts.Contains(pawns[ahead + df]) &&
                        (first ? 2 : 1) <= plies) return true;
                if (counts.Contains(man))   // a man takes it
                    foreach (Man taker in takers)
                    {
                        int[] d = Distances(taker);
                        for (int to = 0; to < 64; to++)
                            if (d[to] != Far && Line(d[to] + 1, 0, first) <= plies && Has(Attacks(taker.Letter, to), sq)) return true;
                    }
            }
            else if (counts.Contains(man))
            {
                int[] own = Distances(new Man(man, sq));
                foreach (Man taker in takers)   // a man takes it, on the way or on its square
                {
                    int[] d = Distances(taker);
                    for (int to = 0; to < 64; to++)
                        if (to != taker.Square && d[to] != Far && own[to] != Far && Line(d[to], own[to], first) <= plies) return true;
                }
                for (int to = 0; to < 64; to++)   // a pawn takes it
                    if (Has(Guarded(byWhite), to) && own[to] != Far && Line(1, own[to], first) <= plies) return true;
            }
        }
        return false;
    }

    // ---- A mate ----

    // The squares of the net round a king on k: k itself, then the flights the pawns leave open.
    List<int> Net(int k) => KingSteps.Where(step => OnBoard(k % 8 + step.File, k / 8 + step.Rank))
        .Select(step => k + 8 * step.Rank + step.File)
        .Where(to => !IsOwn(pawns[to], white) && !Has(Guarded(!white), to)).Prepend(k).ToList();

    // The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
    // nothing more than one before it is left out. A king covers nothing from beside the other king, so
    // it never gives the check.
    List<Help> Helps(Man man, int k)
    {
        if (helps.TryGetValue((man, k), out List<Help>? known)) return known;
        List<Help> ways = helps[(man, k)] = new();
        List<int> net = Net(k);
        int[] d = Distances(man);
        foreach (int to in Enumerable.Range(0, 64).Where(sq => d[sq] != Far && sq != k).OrderBy(sq => d[sq]))
        {
            if (Kind(man.Letter) == 'k' && Math.Abs(to % 8 - k % 8) <= 1 && Math.Abs(to / 8 - k / 8) <= 1) continue;
            ulong set = Attacks(man.Letter, to);
            int covers = 0;
            for (int i = 0; i < net.Count; i++) if (Has(set, net[i])) covers |= 1 << i;
            if (covers != 0 && ways.All(way => (covers & ~way.Covers) != 0)) ways.Add(new Help(d[to], covers));
        }
        return ways;
    }

    // Can the men from number `from` on cover the squares `need` of the net round a king on k in so many
    // moves in all? With more than ExactMen men: can each square alone be covered by one of them?
    bool Covered(List<Man> men, int from, int k, int need, int moves)
    {
        if (need == 0) return true;
        if (men.Count > ExactMen)
        {
            foreach (Man man in men)
                foreach (Help way in Helps(man, k)) if (way.Moves <= moves) need &= ~way.Covers;
            return need == 0;
        }
        if (from == men.Count) return false;
        if (Covered(men, from + 1, k, need, moves)) return true;   // without the first man
        foreach (Help way in Helps(men[from], k))
            if (way.Moves <= moves && (way.Covers & need) != 0 &&
                Covered(men, from + 1, k, need & ~way.Covers, moves - way.Moves)) return true;
        return false;
    }

    // Can the net round a king on k close, `need` still open: men of the king's own side (own, from number
    // `from` on) may each stand on a flight, with kingMoves moves left between them and the king; the
    // other side has `moves`.
    bool Closes(List<Man> men, List<Man> own, int from, int k, int need, int kingMoves, int moves)
    {
        if (from == own.Count) return Covered(men, 0, k, need, moves);
        if (Closes(men, own, from + 1, k, need, kingMoves, moves)) return true;
        List<int> net = Net(k);
        int[] d = Distances(own[from]);
        for (int i = 1; i < net.Count; i++)
            if ((need >> i & 1) != 0 && d[net[i]] <= kingMoves &&
                Closes(men, own, from + 1, k, need & ~(1 << i), kingMoves - d[net[i]], moves)) return true;
        return false;
    }

    bool MateInTime(List<Man> men, bool whiteToMove, int plies)
    {
        bool first = whiteToMove != white;                 // the side that mates is to move
        int moves = first ? (plies + 1) / 2 : plies / 2;   // the moves it has
        int kingMoves = first ? moves - 1 : moves;         // and the other side
        if (moves < 1) return false;
        var others = men.Where(m => !IsOwn(m.Letter, white)).ToList();
        var own = men.Where(m => IsOwn(m.Letter, white) && Kind(m.Letter) != 'k').ToList();
        int[] d = Distances(men.Single(m => m.Letter == (white ? 'K' : 'k')));
        for (int k = 0; k < 64; k++)
            if (d[k] <= kingMoves && !Has(Guarded(!white), k) &&
                Closes(others, own, 0, k, (1 << Net(k).Count) - 1, kingMoves - d[k], moves)) return true;
        return false;
    }
}
