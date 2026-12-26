// Mateless's arbiter, in its simplest form.
//
// Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
// resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
// when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
// answers for one side of a position, "can it never be mated?", by three rungs, the cheapest first:
//
//   1. the material test   the other side has too little material to mate at all;
//   2. the lock detector   pawns, kings and bishops form a structure that no move can open (Lock.cs);
//   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
//                          played in all, in a stalemate or in a position that a rung above proves.
//
// Sound, not complete: what it proves is certain. What it does not prove stays open: the search
// met a mate (then the side can be mated), or it reached its last ply or its budget (then the
// answer is unknown, and the side's opponent is taken to be able to mate).
//
// A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
// since every later position is reached from this one by legal moves. The game also counts
// repetitions and ends at the move rule and the repetition rule.
//
// Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, each
// static test asked only after a move that can change its answer. This version leaves all of that
// out. The answers are the same, and so are the numbers of moves the search plays.
//
// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
using System;
using System.Collections.Generic;
using System.Linq;

namespace Mateless;

/// <summary>A position.</summary>
/// <param name="Board">The FEN letter of the man on each square, '.' when empty.</param>
/// <param name="WhiteToMove">Is it White's turn?</param>
/// <param name="Rooks">The rooks that may still castle: White's king side and queen side, then Black's.</param>
/// <param name="EnPassant">The en passant square, only while a legal capture onto it exists.</param>
/// <param name="Halfmove">Plies since the last capture or pawn move.</param>
public sealed record Position(string Board, bool WhiteToMove, int[] Rooks, int EnPassant, int Halfmove);

/// <summary>A move. Castling is the king's move onto its own rook.</summary>
/// <param name="From">The square moved from.</param>
/// <param name="To">The square moved to.</param>
/// <param name="Promotion">'q', 'r', 'b', 'n', or null.</param>
public readonly record struct Move(int From, int To, char? Promotion = null);

/// <summary>What a proof rests on, or why there is none.</summary>
public enum Reason
{
    Material, Lock, Domino,      // proven: by the material test, the lock detector, the Domino search
    Mate, Horizon, Budget,       // not proven: the search met a mate, its last ply, or ran out of nodes
}

/// <summary>An answer.</summary>
/// <param name="Proven">The side can never be mated.</param>
/// <param name="Reason">What the proof rests on, or why there is none.</param>
/// <param name="Nodes">The moves the search played.</param>
public readonly record struct Proof(bool Proven, Reason Reason, int Nodes);

/// <summary>How a game stands.</summary>
public enum Result
{
    Ongoing, WhiteMates, BlackMates, Stalemate, SeventyFiveMoves, Fivefold, DeadPosition,
    WhiteOnTime, BlackOnTime, WhiteByResignation, BlackByResignation, DrawOnTime, DrawOnResignation,
    FiftyMoves, Threefold,
}

/// <summary>Can a side still mate? The answers for one position.</summary>
public static class Arbiter
{
    /// <summary>No square.</summary>
    public const int None = -1;

    const int DominoPlies = 3;
    const int DominoNodes = 10;

    static readonly (int File, int Rank)[] KnightSteps = { (1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2) };
    static readonly (int File, int Rank)[] RookSteps = { (1, 0), (0, 1), (-1, 0), (0, -1) };
    static readonly (int File, int Rank)[] BishopSteps = { (1, 1), (-1, 1), (-1, -1), (1, -1) };
    static readonly (int File, int Rank)[] KingSteps = RookSteps.Concat(BishopSteps).ToArray();

    /// <summary>The steps of a piece; a rook, a bishop and a queen repeat theirs.</summary>
    static (int File, int Rank)[] Steps(char kind) => kind switch
    {
        'n' => KnightSteps,
        'r' => RookSteps,
        'b' => BishopSteps,
        _ => KingSteps,
    };

    static readonly string[] ResultWords =
    {
        "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
        "dead position", "white wins on time", "black wins on time", "white wins by resignation",
        "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition",
    };

    /// <summary>A result in words.</summary>
    public static string InWords(this Result result) => ResultWords[(int)result];

    // ---- The board ----

    static bool IsOwn(char man, bool white) => white ? man is >= 'A' and <= 'Z' : man is >= 'a' and <= 'z';
    static char Kind(char man) => char.ToLowerInvariant(man);                                  // 'N' and 'n' are both 'n'
    static char ManOf(char kind, bool white) => white ? char.ToUpperInvariant(kind) : kind;    // White's 'n' is 'N'

    /// <summary>The man on a file and rank: '.' when the square is empty, ' ' off the board.</summary>
    static char At(string board, int file, int rank) =>
        file is >= 0 and < 8 && rank is >= 0 and < 8 ? board[8 * rank + file] : ' ';

    static int Count(string board, char man) => board.Count(c => c == man);

    /// <summary>The men on dark squares only; a1 is dark.</summary>
    static int CountOnDark(string board, char man) =>
        Enumerable.Range(0, 64).Count(sq => board[sq] == man && (sq % 8 + sq / 8) % 2 == 0);

    /// <summary>Does a man of White (byWhite = true) or Black attack the square?</summary>
    static bool Attacked(string board, int sq, bool byWhite)
    {
        int file = sq % 8, rank = sq / 8;
        int behind = byWhite ? rank - 1 : rank + 1;   // a white pawn attacks from one rank below
        char pawn = ManOf('p', byWhite);
        if (At(board, file - 1, behind) == pawn || At(board, file + 1, behind) == pawn) return true;
        foreach (var (df, dr) in KnightSteps)
            if (At(board, file + df, rank + dr) == ManOf('n', byWhite)) return true;
        foreach (var (df, dr) in KingSteps)
        {
            int f = file + df, r = rank + dr;
            if (At(board, f, r) == ManOf('k', byWhite)) return true;
            while (At(board, f, r) == '.') { f += df; r += dr; }
            char man = At(board, f, r);
            if (man == ManOf('q', byWhite) || man == ManOf(df != 0 && dr != 0 ? 'b' : 'r', byWhite)) return true;
        }
        return false;
    }

    internal static bool InCheck(string board, bool white) => Attacked(board, board.IndexOf(ManOf('k', white)), !white);

    // ---- Moves ----

    /// <summary>The squares the man on <c>from</c> may move to, before asking whether its king is then in
    /// check, from a1 to h8.</summary>
    static List<int> Targets(Position p, int from)
    {
        string board = p.Board;
        bool white = p.WhiteToMove;
        int file = from % 8, rank = from / 8;
        char kind = Kind(board[from]);
        var squares = new List<int>();
        if (kind == 'p')
        {
            int up = white ? 1 : -1;
            if (At(board, file, rank + up) == '.')
            {
                squares.Add(from + 8 * up);
                if (rank == (white ? 1 : 6) && At(board, file, rank + 2 * up) == '.') squares.Add(from + 16 * up);
            }
            for (int df = -1; df <= 1; df += 2)
            {
                char man = At(board, file + df, rank + up);
                int to = from + 8 * up + df;
                if (IsOwn(man, !white) || (man == '.' && to == p.EnPassant)) squares.Add(to);
            }
        }
        else
        {
            foreach (var (df, dr) in Steps(kind))
            {
                int f = file + df, r = rank + dr;
                if (kind != 'n' && kind != 'k')
                    while (At(board, f, r) == '.') { squares.Add(8 * r + f); f += df; r += dr; }
                char man = At(board, f, r);
                if (man == '.' || IsOwn(man, !white)) squares.Add(8 * r + f);
            }
            if (kind == 'k') squares.AddRange(p.Rooks.Skip(white ? 0 : 2).Take(2).Where(rook => rook != None));
        }
        squares.Sort();
        return squares;
    }

    static bool IsCastling(Position p, Move m) => Kind(p.Board[m.From]) == 'k' && IsOwn(p.Board[m.To], p.WhiteToMove);

    /// <summary>The board after a move.</summary>
    static string MoveMen(Position p, Move m)
    {
        char[] board = p.Board.ToCharArray();
        char man = board[m.From];
        int first = m.From - m.From % 8;
        if (IsCastling(p, m))
        {
            char rook = board[m.To];
            bool kingSide = m.To > m.From;
            board[m.From] = board[m.To] = '.';
            board[first + (kingSide ? 6 : 2)] = man;
            board[first + (kingSide ? 5 : 3)] = rook;
            return new string(board);
        }
        if (Kind(man) == 'p' && m.From % 8 != m.To % 8 && board[m.To] == '.')
            board[first + m.To % 8] = '.';   // the pawn taken en passant
        board[m.From] = '.';
        board[m.To] = m.Promotion is char kind ? ManOf(kind, p.WhiteToMove) : man;
        return new string(board);
    }

    /// <summary>May the king castle with the rook on <c>rook</c>? Between the squares the two leave and reach
    /// nothing else may stand, and the king may not start, pass or land on an attacked square.</summary>
    static bool MayCastle(Position p, int king, int rook)
    {
        int first = king - king % 8;
        int kingTo = first + (rook > king ? 6 : 2), rookTo = first + (rook > king ? 5 : 3);
        for (int sq = first; sq < first + 8; sq++)
        {
            bool kingPath = sq >= Math.Min(king, kingTo) && sq <= Math.Max(king, kingTo);
            bool rookPath = sq >= Math.Min(rook, rookTo) && sq <= Math.Max(rook, rookTo);
            if ((kingPath || rookPath) && p.Board[sq] != '.' && sq != king && sq != rook) return false;
            if (kingPath && Attacked(p.Board, sq, !p.WhiteToMove)) return false;
        }
        return true;
    }

    static bool IsLegal(Position p, Move m)
    {
        if (IsCastling(p, m) && !MayCastle(p, m.From, m.To)) return false;
        return !InCheck(MoveMen(p, m), p.WhiteToMove);
    }

    /// <summary>The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
    /// They are found one by one, as they are asked for.</summary>
    public static IEnumerable<Move> LegalMoves(Position p)
    {
        for (int from = 0; from < 64; from++)
        {
            if (!IsOwn(p.Board[from], p.WhiteToMove)) continue;
            foreach (int to in Targets(p, from))
            {
                if (!IsLegal(p, new Move(from, to))) continue;
                if (Kind(p.Board[from]) == 'p' && (to < 8 || to >= 56))
                    foreach (char promotion in "qrbn") yield return new Move(from, to, promotion);
                else
                    yield return new Move(from, to);
            }
        }
    }

    /// <summary>Can the side to move legally capture onto the en passant square?</summary>
    static bool CanCaptureEnPassant(Position p, int square)
    {
        int file = square % 8, rank = p.WhiteToMove ? 4 : 3;   // the rank its pawns capture from
        for (int df = -1; df <= 1; df += 2)
            if (At(p.Board, file + df, rank) == ManOf('p', p.WhiteToMove)
                && IsLegal(p, new Move(8 * rank + file + df, square))) return true;
        return false;
    }

    /// <summary>The position after a legal move.</summary>
    public static Position AfterMove(Position p, Move m)
    {
        char kind = Kind(p.Board[m.From]);
        bool capture = p.Board[m.To] != '.' && !IsCastling(p, m);
        // A castling right goes when its king moves, or its rook moves or is taken.
        int[] rooks = p.Rooks.Select((rook, i) =>
        {
            bool kingMoved = kind == 'k' && (i < 2) == p.WhiteToMove;
            return kingMoved || rook == m.From || rook == m.To ? None : rook;
        }).ToArray();
        var q = new Position(MoveMen(p, m), !p.WhiteToMove, rooks, None, kind == 'p' || capture ? 0 : p.Halfmove + 1);
        int passed = (m.From + m.To) / 2;
        bool twoSquares = kind == 'p' && Math.Abs(m.To - m.From) == 16;
        return twoSquares && CanCaptureEnPassant(q, passed) ? q with { EnPassant = passed } : q;
    }

    /// <summary>The number of lines of <c>depth</c> legal moves.</summary>
    public static long Perft(Position p, int depth)
    {
        if (depth == 0) return 1;
        if (depth == 1) return LegalMoves(p).Count();
        return LegalMoves(p).Sum(m => Perft(AfterMove(p, m), depth - 1));
    }

    internal static bool SamePosition(Position a, Position b) =>
        a.Board == b.Board && a.WhiteToMove == b.WhiteToMove && a.Rooks.SequenceEqual(b.Rooks) && a.EnPassant == b.EnPassant;

    // ---- Reading a FEN ----

    static bool AllIn(string field, string allowed) => field.All(allowed.Contains);

    /// <summary>A field that must be a number or "-": its value (at most 9999), 0 for "-".</summary>
    static int Number(string field)
    {
        if (field == "-") return 0;
        if (!AllIn(field, "0123456789")) throw new FormatException("syntax");
        return field.Aggregate(0, (n, c) => Math.Min(10 * n + (c - '0'), 9999));
    }

    /// <summary>The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
    /// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
    /// stands on another file than the rights before it have given: both colours start alike.</summary>
    static int[] ReadCastling(string field, string board)
    {
        int[] rooks = { None, None, None, None };
        int kingFile = None;
        int[] rookFiles = { None, None };   // king side, queen side
        foreach (char c in field.Replace("-", ""))
        {
            bool white = IsOwn(c, true);
            char letter = Kind(c), rook = ManOf('r', white);
            int first = white ? 0 : 56;
            string row = board.Substring(first, 8);
            int king = row.IndexOf(ManOf('k', white));
            if (king < 0) continue;
            int file = letter switch { 'k' => row.LastIndexOf(rook), 'q' => row.IndexOf(rook), _ => letter - 'a' };
            if (file < 0 || row[file] != rook) continue;
            if ((letter == 'k' && file < king) || (letter == 'q' && file > king)) continue;
            int side = file > king ? 0 : 1;
            if (kingFile != None && kingFile != king) continue;
            if (rookFiles[side] != None && rookFiles[side] != file) continue;
            kingFile = king;
            rookFiles[side] = file;
            rooks[(white ? 0 : 2) + side] = first + file;
        }
        return rooks;
    }

    static int CountMen(string board, bool white) => board.Count(man => IsOwn(man, white));

    /// <summary>Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
    /// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
    /// captures than the other side has lost men. Null when there is nothing of the kind.</summary>
    static string? MaterialProblem(string board)
    {
        foreach (bool white in new[] { true, false })
        {
            int pawns = Count(board, ManOf('p', white));
            int dark = CountOnDark(board, ManOf('b', white)), light = Count(board, ManOf('b', white)) - dark;
            int[] beyond =
            {
                Count(board, ManOf('q', white)) - 1, Count(board, ManOf('r', white)) - 2,
                Count(board, ManOf('n', white)) - 2, dark - 1, light - 1,
            };
            if (pawns > 8) return "pawns";
            if (CountMen(board, white) > 16) return "pieces";
            if (beyond.Sum(n => Math.Max(0, n)) > 8 - pawns) return "promo";
        }
        foreach (bool white in new[] { true, false })
        {
            // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
            // the h-file, from the first j starting files, one pawn from each.
            int[] fewest = new int[9];
            for (int file = 0; file < 8; file++)
                for (int rank = 1; rank < 7; rank++)
                {
                    if (At(board, file, rank) != ManOf('p', white)) continue;
                    int[] next = new int[9];
                    next[0] = 99;
                    for (int j = 1; j <= 8; j++)
                        next[j] = Math.Min(next[j - 1], fewest[j - 1] + Math.Abs(file - (j - 1)));
                    fewest = next;
                }
            if (fewest[8] > 16 - CountMen(board, !white)) return "captures";
        }
        return null;
    }

    /// <summary>With these men put on the board, is the king of White (white = true) or Black out of check?</summary>
    static bool SafeWith(string board, bool white, params (int Square, char Man)[] puts)
    {
        char[] changed = board.ToCharArray();
        foreach (var (square, man) in puts) changed[square] = man;
        return !InCheck(new string(changed), white);
    }

    /// <summary>Did the check on the side to move come from a last move? True when some move of the other side,
    /// the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
    /// advance it records; with quiet, only moves that leave the halfmove clock running.</summary>
    static bool CheckExplained(Position p, int enPassant, bool quiet)
    {
        string b = p.Board;
        bool white = p.WhiteToMove, mover = !white;
        char pawn = ManOf('p', mover);
        int up = mover ? 8 : -8;   // the way the mover's pawns go
        if (enPassant != None) return SafeWith(b, white, (enPassant - up, pawn), (enPassant + up, '.'));
        int men = CountMen(b, white);
        // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
        // passant, and a pawn that promoted: each only if a man or a pawn is missing.
        char taken = men < 16 && !quiet ? ManOf('n', white) : '.';
        bool passant = men < 16 && Count(b, ManOf('p', white)) < 8, promoted = Count(b, pawn) < 8;
        for (int to = 0; to < 64; to++)
        {
            char man = b[to], kind = Kind(man);
            if (!IsOwn(man, mover)) continue;
            int file = to % 8, rank = to / 8, behind = to - up;
            int height = mover ? rank : 7 - rank;   // the rank, counted from the mover's side
            bool promotion = promoted && kind != 'k' && height == 7;
            if (!quiet && (kind == 'p' ? height >= 2 : promotion))
            {
                // a pawn's advance, or its capture (promoting on the last rank)
                if (b[behind] == '.' && SafeWith(b, white, (behind, pawn), (to, '.'))) return true;
                if (kind == 'p' && height == 3 && b[behind] == '.' && b[behind - up] == '.'
                    && SafeWith(b, white, (behind - up, pawn), (to, '.'))) return true;
                for (int df = -1; df <= 1; df += 2)
                {
                    if (At(b, file + df, behind / 8) != '.') continue;
                    if (taken != '.' && SafeWith(b, white, (behind + df, pawn), (to, taken))) return true;
                    if (kind == 'p' && passant && height == 5 && b[behind] == '.'
                        && SafeWith(b, white, (behind + df, pawn), (to, '.'), (behind, ManOf('p', white)))) return true;
                }
            }
            if (kind == 'p') continue;
            foreach (var (df, dr) in Steps(kind))   // a piece's move
                for (int f = file + df, r = rank + dr; At(b, f, r) == '.'; f += df, r += dr)
                {
                    if (SafeWith(b, white, (8 * r + f, man), (to, taken))) return true;
                    if (kind == 'n' || kind == 'k') break;
                }
            if (kind == 'k' && height == 0 && (file == 2 || file == 6))   // castling, from any files
            {
                int rook = file == 6 ? to - 1 : to + 1, first = 8 * rank;
                if (b[rook] != ManOf('r', mover)) continue;
                for (int kf = 1; kf <= 6; kf++)
                    for (int rf = 0; rf <= 7; rf++)
                    {
                        if (file == 6 ? rf <= kf : rf >= kf) continue;
                        int kingFrom = first + kf, rookFrom = first + rf;
                        if (b[kingFrom] != '.' && kingFrom != to && kingFrom != rook) continue;
                        if (b[rookFrom] != '.' && rookFrom != to && rookFrom != rook) continue;
                        if (SafeWith(b, white, (to, '.'), (rook, '.'), (kingFrom, man), (rookFrom, b[rook]))) return true;
                    }
            }
        }
        return false;
    }

    /// <summary>Reads a FEN.</summary>
    /// <exception cref="FormatException">It is refused; the message says why: syntax, kings, pawnrank,
    /// oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict).</exception>
    public static Position ReadFen(string fen, bool strict = true)
    {
        // the fields; those after the side to move may be missing
        string[] given = fen.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (given.Length < 2) throw new FormatException("syntax");
        string[] fields = given.Concat(new[] { "-", "-", "-", "-" }).Take(6).ToArray();
        string side = fields[1], castling = fields[2], ep = fields[3];

        // the board
        string[] rows = fields[0].Split('/');
        if (rows.Length != 8) throw new FormatException("syntax");
        string board = "";
        foreach (string row in rows.Reverse())
        {
            if (!AllIn(row, "pnbrqkPNBRQK12345678")) throw new FormatException("syntax");
            string squares = string.Concat(row.Select(c => char.IsDigit(c) ? new string('.', c - '0') : c.ToString()));
            if (squares.Length != 8) throw new FormatException("syntax");
            board += squares;
        }

        // the other fields
        if (side != "w" && side != "b") throw new FormatException("syntax");
        if (castling != "-" && !AllIn(castling, "KQkqABCDEFGHabcdefgh")) throw new FormatException("syntax");
        if (ep != "-" && !(ep.Length == 2 && ep[0] is >= 'a' and <= 'h' && ep[1] is >= '1' and <= '8')) throw new FormatException("syntax");
        int halfmove = Number(fields[4]);
        Number(fields[5]);
        if (Count(board, 'K') != 1 || Count(board, 'k') != 1) throw new FormatException("kings");
        if ((board[..8] + board[56..]).Any(man => Kind(man) == 'p')) throw new FormatException("pawnrank");
        bool white = side == "w";
        int[] rooks = ReadCastling(castling, board);

        // The en passant square stands only behind a pawn that has just advanced two squares.
        int square = None, up = white ? 8 : -8;
        if (ep != "-" && ep[1] == (white ? '6' : '3') && halfmove == 0)
        {
            int s = 8 * (ep[1] - '1') + ep[0] - 'a';
            if (board[s] == '.' && board[s + up] == '.' && board[s - up] == ManOf('p', !white)) square = s;
        }

        var p = new Position(board, white, rooks, None, halfmove);
        if (InCheck(board, !white)) throw new FormatException("oppcheck");
        if (strict)
        {
            if (MaterialProblem(board) is string problem) throw new FormatException(problem);
            if (square != None && !CheckExplained(p, square, false)) square = None;
            if (square == None && InCheck(board, white) && !(halfmove > 0 && CheckExplained(p, None, true)))
            {
                if (!CheckExplained(p, None, false)) throw new FormatException("checks");
                halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if (square != None && !CanCaptureEnPassant(p, square)) square = None;
        return p with { EnPassant = square, Halfmove = halfmove };
    }

    // ---- The three rungs ----

    /// <summary>1. The material test: has the side that would mate too little material to mate at all?</summary>
    static bool MaterialTest(Position p, bool white)
    {
        string b = p.Board;
        bool mater = !white;
        if (Count(b, ManOf('q', mater)) + Count(b, ManOf('r', mater)) > 0) return false;
        int knights = Count(b, ManOf('n', mater)), bishops = Count(b, ManOf('b', mater));
        if (knights + bishops == 0) return Count(b, ManOf('p', mater)) == 0;   // a king, or a king and pawns
        if (Count(b, 'P') + Count(b, 'p') > 0) return false;
        int ownKnights = Count(b, ManOf('n', white)), ownBishops = Count(b, ManOf('b', white));
        if (knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
            return knights == 1 && bishops == 0 && ownKnights + ownBishops + Count(b, ManOf('r', white)) == 0;
        // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
        int dark = CountOnDark(b, ManOf('b', mater)), ownDark = CountOnDark(b, ManOf('b', white));
        if (dark > 0 && dark < bishops) return false;
        return ownKnights == 0 && (dark > 0 ? ownBishops - ownDark : ownDark) == 0;
    }

    /// <summary>The squares of the men named, as a set.</summary>
    static ulong Set(string board, string men)
    {
        ulong s = 0;
        for (int sq = 0; sq < 64; sq++) if (men.Contains(board[sq])) s |= 1UL << sq;
        return s;
    }

    /// <summary>2. The lock detector (Lock.cs), on this position.</summary>
    static bool LockTest(Position p, bool white)
    {
        string b = p.Board;
        return Lock.CannotBeMated(new Pieces(Set(b, "P"), Set(b, "p"), Set(b, "K"), Set(b, "k"),
            Set(b, "B"), Set(b, "b"), Set(b, "NRQnrq"), p.EnPassant != None), white);
    }

    /// <summary>3. The Domino search, named for the chains of forced moves it mostly follows. It remembers no
    /// position: within 3 plies two lines can only meet at the last one.</summary>
    sealed class Domino
    {
        readonly bool white;                            // the side asked about
        public int Nodes = 0;                           // the moves played so far
        public Reason Reason = Reason.Domino;           // why it fails, once it does

        public Domino(bool white) => this.white = white;

        /// <summary>Does every line from this position end without a mate, within <c>depth</c> plies?</summary>
        public bool Proves(Position p, int depth)
        {
            if (!LegalMoves(p).Any())   // a mate of the side asked about; if not, a stalemate or a mate of the other side
            {
                if (!InCheck(p.Board, white)) return true;
                Reason = Reason.Mate;
                return false;
            }
            if (depth == 0) { Reason = Reason.Horizon; return false; }
            foreach (Move m in LegalMoves(p))
            {
                if (Nodes == DominoNodes) { Reason = Reason.Budget; return false; }
                Nodes++;
                Position q = AfterMove(p, m);
                if (MaterialTest(q, white) || LockTest(q, white)) continue;
                if (!Proves(q, depth - 1)) return false;
            }
            return true;
        }
    }

    /// <summary>Can White (white = true) or Black never be mated, whatever legal moves are played?</summary>
    public static Proof CannotBeMated(Position p, bool white)
    {
        if (MaterialTest(p, white)) return new Proof(true, Reason.Material, 0);
        if (LockTest(p, white)) return new Proof(true, Reason.Lock, 0);
        var search = new Domino(white);
        bool proven = search.Proves(p, DominoPlies);
        return new Proof(proven, search.Reason, search.Nodes);
    }
}

/// <summary>A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
/// fiftyMoves; and at fivefold repetition, or at threefold with threefold.</summary>
public sealed class Game
{
    const int None = Arbiter.None;
    readonly bool fiftyMoves, threefold;
    readonly List<Position> history;   // the positions since the last capture or pawn move

    /// <summary>The position now.</summary>
    public Position Position { get; private set; }
    /// <summary>Ongoing until the game ends.</summary>
    public Result Result { get; private set; } = Result.Ongoing;
    /// <summary>Plies played.</summary>
    public int Ply { get; private set; }
    /// <summary>How many times the position has occurred.</summary>
    public int Repetitions { get; private set; } = 1;
    /// <summary>The ply at which White was proven unable to mate, or None.</summary>
    public int WhiteDownAt { get; private set; } = None;
    /// <summary>The ply at which Black was proven unable to mate, or None.</summary>
    public int BlackDownAt { get; private set; } = None;

    /// <summary>Starts a game.</summary>
    public Game(Position position, bool fiftyMoves = false, bool threefold = false)
    {
        Position = position;
        this.fiftyMoves = fiftyMoves;
        this.threefold = threefold;
        history = new List<Position> { position };
        Judge();
    }

    /// <summary>Plays a move and brings the result up to date; false when it is not legal or the game is over.</summary>
    public bool Play(Move move)
    {
        if (Result != Result.Ongoing || !Arbiter.LegalMoves(Position).Contains(move)) return false;
        Position = Arbiter.AfterMove(Position, move);
        Ply++;
        // A position before a capture or a pawn move can never come back.
        if (Position.Halfmove == 0) history.Clear();
        history.Add(Position);
        Repetitions = history.Count(earlier => Arbiter.SamePosition(earlier, Position));
        Judge();
        return true;
    }

    /// <summary>How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
    /// a dead position. Each side not yet proven unable to mate is asked about again.</summary>
    void Judge()
    {
        Position p = Position;
        if (!Arbiter.LegalMoves(p).Any())
        {
            if (!Arbiter.InCheck(p.Board, p.WhiteToMove)) Result = Result.Stalemate;
            else Result = p.WhiteToMove ? Result.BlackMates : Result.WhiteMates;
            return;
        }
        if (WhiteDownAt == None && Arbiter.CannotBeMated(p, false).Proven) WhiteDownAt = Ply;
        if (BlackDownAt == None && Arbiter.CannotBeMated(p, true).Proven) BlackDownAt = Ply;
        if (p.Halfmove >= (fiftyMoves ? 100 : 150)) Result = fiftyMoves ? Result.FiftyMoves : Result.SeventyFiveMoves;
        else if (Repetitions >= (threefold ? 3 : 5)) Result = threefold ? Result.Threefold : Result.Fivefold;
        else if (WhiteDownAt != None && BlackDownAt != None) Result = Result.DeadPosition;
    }

    /// <summary>May the player to move claim a draw (the 50-move rule or threefold repetition)?</summary>
    public bool CanClaim() => Result == Result.Ongoing && (Position.Halfmove >= 100 || Repetitions >= 3);

    /// <summary>The result if the flag of White (white = true) or Black falls now, or that side resigns.</summary>
    public Result Verdict(bool white, bool resigns = false)
    {
        if (Result != Result.Ongoing) return Result;
        bool draw = (white ? BlackDownAt : WhiteDownAt) != None;   // the opponent can never mate
        if (draw) return resigns ? Result.DrawOnResignation : Result.DrawOnTime;
        if (white) return resigns ? Result.BlackByResignation : Result.BlackOnTime;
        return resigns ? Result.WhiteByResignation : Result.WhiteOnTime;
    }
}
