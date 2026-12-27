// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
using System;
using System.Numerics;
using System.Runtime.CompilerServices;
using System.Text;

namespace Mateless;

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
public struct Pieces
{
    public ulong WhitePawns;
    public ulong BlackPawns;
    public ulong WhiteKing;
    public ulong BlackKing;
    public ulong WhiteBishops;
    public ulong BlackBishops;
    public ulong Others;   // knights, rooks and queens of both sides
    public bool EnPassant;   // the side to move can capture en passant
}

public static class Lock
{
    // ==== 2. Bitboards ====

    private const ulong ALL = 0xFFFFFFFFFFFFFFFFUL;
    private const ulong FILE_A = 0x0101010101010101UL;
    private const ulong FILE_H = 0x8080808080808080UL;
    private const ulong RANK_1 = 0xFFUL;
    private const ulong RANK_8 = 0xFF00000000000000UL;
    private const ulong DARK_SQUARES = 0xAA55AA55AA55AA55UL;   // a1 is dark
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Bit(int sq)
    {
        return ((ulong)(uint)1) << sq;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool Several(ulong w)
    {
        return (w & (w - 1)) != 0;
    }

    // The two squares beside every square of the set.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Sideways(ulong w)
    {
        return ((w << 1) & ~FILE_A) | ((w >> 1) & ~FILE_H);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong North(ulong w)
    {
        return w << 8;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong South(ulong w)
    {
        return w >> 8;
    }

    // Every square of the set and its eight neighbours.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Zone(ulong w)
    {
        ulong v = w | (w << 8) | (w >> 8);
        return v | Sideways(v);
    }

    // The four diagonal neighbours of every square of the set.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Diagonal(ulong w)
    {
        return Sideways((w << 8) | (w >> 8));
    }

    // ==== 3. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private const int ASK_WHITE = 1;
    private const int ASK_BLACK = 2;
    private const int ASK_BOTH = 3;

    // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
    // bitboards, the side to move and the en passant square; it plays no move.

    // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
    // squares where its king's second flight rule does not count (its twin bishops may stand there).
    private struct Census
    {
        public ulong Wp;
        public ulong Bp;
        public ulong Wk;
        public ulong Bk;
        public ulong Wb;
        public ulong Bb;
        public ulong WTwin;
        public ulong BTwin;
    }

    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    private struct Reach
    {
        public ulong WCone;
        public ulong BCone;
        public ulong WKing;
        public ulong BKing;
        public ulong WBish;
        public ulong BBish;
        public ulong Boxed;
    }

    // Every square reachable from g by steps north (south) through squares of p, in three shifts.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong FillNorth(ulong g, ulong p)
    {
        ulong a = g | (p & (g << 8));
        ulong q = p & (p << 8);
        ulong b = a | (q & (a << 16));
        ulong r = q & (q << 16);
        return b | (r & (b << 32));
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong FillSouth(ulong g, ulong p)
    {
        ulong a = g | (p & (g >> 8));
        ulong q = p & (p >> 8);
        ulong b = a | (q & (a >> 16));
        ulong r = q & (q >> 16);
        return b | (r & (b >> 32));
    }

    // The squares a man of either side can take on: its king's reach, and on along the pawns' files.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong TakesSouth(ulong t, ulong wall)
    {
        return t | South(FillSouth(t & ~wall, ~wall));
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong TakesNorth(ulong t, ulong wall)
    {
        return t | North(FillNorth(t & ~wall, ~wall));
    }

    // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
    // at most one; the king squares where it may not be used.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong TwinSquares(ulong b)
    {
        ulong dark = b & DARK_SQUARES;
        ulong light = b & ~DARK_SQUARES;
        return (Several(dark) ? ~DARK_SQUARES : 0) | (Several(light) ? DARK_SQUARES : 0);
    }

    // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
    // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
    // where the mater's king can; twins: where the second flight rule does not count.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool NetCatches(ulong hits, ulong king, ulong bishops, ulong cone, ulong mater, ulong boxed, ulong twins)
    {
        ulong free = ~(cone | boxed | Zone(mater) | hits);
        ulong spare = free & ~bishops;
        ulong two = (North(free) | South(free)) & Sideways(free) & ~twins;
        return (hits & king & ~(Sideways(spare) | North(spare) | South(spare) | two)) != 0;
    }

    // Of the sides in ask, those whose king the net can catch.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int NetLeaksTo(ref Census c, ref Reach s, int ask)
    {
        int leaks = 0;
        if ((ask & ASK_WHITE) != 0) {
            ulong hits = Diagonal(s.BBish) | Sideways(South(s.BCone));
            if (NetCatches(hits, s.WKing, s.WBish, s.WCone, s.BKing, s.Boxed, c.WTwin)) {
                leaks |= ASK_WHITE;
            }
        }
        if ((ask & ASK_BLACK) != 0) {
            ulong hits = Diagonal(s.WBish) | Sideways(North(s.WCone));
            if (NetCatches(hits, s.BKing, s.BBish, s.BCone, s.WKing, s.Boxed, c.BTwin)) {
                leaks |= ASK_BLACK;
            }
        }
        return leaks;
    }

    // Can a pawn promote, or a pawn capture a pawn?
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool PawnsBreak(ulong wCone, ulong bCone)
    {
        return ((wCone & RANK_8) | (bCone & RANK_1) | (North(Sideways(wCone)) & bCone)) != 0;
    }

    // One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static bool LockLevel(ref Census c, ref Reach out_)
    {
        ulong wp = c.Wp;
        ulong bp = c.Bp;
        if (PawnsBreak(FillNorth(wp, ~(bp & ~c.Wk)), FillSouth(bp, ~(wp & ~c.Bk)))) {
            return false;
        }
        ulong wFixed = wp;
        ulong bFixed = bp;
        ulong wKing = c.Wk;
        ulong bKing = c.Bk;
        ulong wTake = c.Wk;
        ulong bTake = c.Bk;
        ulong wWall = ALL;
        ulong bWall = ALL;
        bool changed = true;
        while (changed) {
            ulong wWallBefore = wWall;
            ulong bWallBefore = bWall;
            wWall = wp & ~bTake;
            bWall = bp & ~wTake;
            ulong wf = wFixed & wWall & South(bWall | wFixed);
            ulong bf = bFixed & bWall & North(wWall | bFixed);
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break;
            }
            ulong w = wKing;
            ulong b = bKing;
            ulong wOpen = ~(wf | Sideways(South(bf)));
            ulong bOpen = ~(bf | Sideways(North(wf)));
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            ulong wEast = wOpen & ~FILE_A;
            ulong wWest = wOpen & ~FILE_H;
            ulong bEast = bOpen & ~FILE_A;
            ulong bWest = bOpen & ~FILE_H;
            ulong wSeen = 0;
            ulong bSeen = 0;
            while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
                ulong v = w | (w << 8) | (w >> 8);
                ulong u = b | (b << 8) | (b >> 8);
                wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest);
                bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest);
                v = wSeen | (wSeen << 8) | (wSeen >> 8);
                u = bSeen | (bSeen << 8) | (bSeen >> 8);
                w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest);
                b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest);
            }
            ulong bt = TakesSouth(bTake | b, bWall);
            ulong wt = TakesNorth(wTake | w, wWall);
            changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
            wFixed = wf;
            bFixed = bf;
            wKing = w;
            bKing = b;
            wTake = wt;
            bTake = bt;
        }
        ulong wCone = FillNorth(wp, ~bWall);
        ulong bCone = FillSouth(bp, ~wWall);
        ulong wBish = c.Wb;
        ulong bBish = c.Bb;
        if (PawnsBreak(wCone, bCone)) {
            return false;
        }
        if ((wBish | bBish) != 0) {
            ulong open = ~(wFixed | bFixed);
            // and both sides' bishops
            ulong openEast = open & ~FILE_A;
            ulong openWest = open & ~FILE_H;
            ulong wbSeen = 0;
            ulong bbSeen = 0;
            while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0) {
                ulong v = (wBish << 8) | (wBish >> 8);
                ulong u = (bBish << 8) | (bBish >> 8);
                wbSeen = wBish | ((v << 1) & openEast) | ((v >> 1) & openWest);
                bbSeen = bBish | ((u << 1) & openEast) | ((u >> 1) & openWest);
                v = (wbSeen << 8) | (wbSeen >> 8);
                u = (bbSeen << 8) | (bbSeen >> 8);
                wBish = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest);
                bBish = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest);
            }
            if (((Diagonal(wBish) & bCone) | (Diagonal(bBish) & wCone)) != 0) {
                return false;   // a bishop meets a pawn's path
            }
        }
        out_.WCone = wCone;
        out_.BCone = bCone;
        out_.WKing = wKing;
        out_.BKing = bKing;
        out_.WBish = wBish;
        out_.BBish = bBish;
        out_.Boxed = 0;
        return true;
    }

    // Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
    // bishops of one side on one colour.
    private static int LockCensus(ref Census c, int ask)
    {
        if ((c.WTwin | c.BTwin) != 0) {
            return 0;
        }
        Reach s = new Reach();
        if (!LockLevel(ref c, ref s)) {
            return 0;
        }
        return ask & ~NetLeaksTo(ref c, ref s, ask);
    }

    // ==== 4. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private static bool KingsStand(in Pieces p)
    {
        if (p.WhiteKing == 0 || p.BlackKing == 0 || Several(p.WhiteKing) || Several(p.BlackKing)) {
            return false;
        }
        return (Zone(p.WhiteKing) & p.BlackKing) == 0;
    }

    // Of the sides in ask, those the lock proves.
    private static int ProvenSides(in Pieces p, int ask)
    {
        if (p.Others != 0 || p.EnPassant || !KingsStand(in p)) {
            return 0;
        }
        Census c = new Census();
        c.Wp = p.WhitePawns;
        c.Bp = p.BlackPawns;
        c.Wk = p.WhiteKing;
        c.Bk = p.BlackKing;
        c.Wb = p.WhiteBishops;
        c.Bb = p.BlackBishops;
        c.WTwin = TwinSquares(c.Wb);
        c.BTwin = TwinSquares(c.Bb);
        return LockCensus(ref c, ask);
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static bool CannotBeMated(in Pieces p, bool white)
    {
        return ProvenSides(in p, white ? ASK_WHITE : ASK_BLACK) != 0;
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static int NeverMated(in Pieces p)
    {
        return ProvenSides(in p, ASK_BOTH);
    }

    // ==== 5. A FEN's pieces ====

    // The first byte of the text's next field from i on: past what is left of this one, and the spaces.
    private static int NextField(Span<byte> text, int n, int i)
    {
        while (i < n && text[i] != ' ') {
            i++;
        }
        while (i < n && text[i] == ' ') {
            i++;
        }
        return i;
    }

    // For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
    // 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
    private static readonly byte[] FEN_MAN =
    {
        11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
        11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76,
        92, 108, 124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10,
        8, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11,
        7, 11, 1, 11, 9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
    };

    // The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
    private static int ReadBoard(ref Pieces p, Span<byte> text, int n)
    {
        Span<ulong> sets = stackalloc ulong[13];
        int i = 0;
        int sq = 56;
        int end = 64;
        for (int k = 0; k < 13; k++) {
            sets[k] = 0;
        }
        while (i < n && text[i] != ' ') {
            int c = text[i];
            i++;
            if (c == '/') {
                end -= 8;
                sq = end - 8;
                if (end == 0) {
                    break;
                }
                continue;
            }
            int man = c < 128 ? FEN_MAN[c] : 11;
            if (sq < end) {
                sets[man & 15] |= Bit(sq);
            }
            sq += (man >> 4) + 1;
        }
        p.WhitePawns = sets[0];
        p.BlackPawns = sets[1];
        p.WhiteKing = sets[2];
        p.BlackKing = sets[3];
        p.WhiteBishops = sets[4];
        p.BlackBishops = sets[5];
        p.Others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
        return NextField(text, n, i);
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    private static void ReadFields(ref Pieces p, Span<byte> text, int n, int from)
    {
        bool white = from >= n || text[from] != 'b';
        int i = NextField(text, n, from);
        i = NextField(text, n, i);
        if (i + 1 >= n) {
            return;
        }
        int targetFile = text[i] - 'a';
        int targetRank = text[i + 1] - '1';
        if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
            return;
        }
        ulong target = Bit(8 * targetRank + targetFile);
        p.EnPassant = (white ? Sideways(South(target)) & p.WhitePawns : Sideways(North(target)) & p.BlackPawns) != 0;
    }

    private static void ReadPieces(ref Pieces p, Span<byte> text, int n)
    {
        int from = ReadBoard(ref p, text, n);
        ReadFields(ref p, text, n, from);
    }

    /// <summary>The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.</summary>
    public static Pieces FromFen(string fen)
    {
        Span<byte> text = fen.Length <= 256 ? stackalloc byte[fen.Length] : new byte[fen.Length];
        Encoding.Latin1.GetBytes(fen, text);
        var p = new Pieces();
        ReadPieces(ref p, text, fen.Length);
        return p;
    }
}
