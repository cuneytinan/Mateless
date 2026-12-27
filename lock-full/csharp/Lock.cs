// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
using System;
using System.Numerics;
using System.Runtime.CompilerServices;
using System.Text;

namespace Mateless.LockFull;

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
    public ulong WhiteKnights;
    public ulong BlackKnights;
    public ulong WhiteRooks;
    public ulong BlackRooks;
    public ulong WhiteQueens;
    public ulong BlackQueens;
    public bool WhiteToMove;
    public bool EnPassant;   // the side to move can capture en passant
    public bool WhiteCastles;   // White has a castling right (its king and that rook in place)
    public bool BlackCastles;
}

public static class Lock
{
    // ==== 2. Pieces, colours, squares ====

    // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
    private const int BLACK = 0;
    private const int WHITE = 8;
    private const int PAWN = 1;
    private const int KING = 2;
    private const int QUEEN = 3;
    private const int KNIGHT = 4;
    private const int ROOK = 5;
    private const int BISHOP = 6;
    private const int NO_SQUARE = -1;

    // ==== 3. Bitboards ====

    private const ulong ALL = 0xFFFFFFFFFFFFFFFFUL;
    private const ulong FILE_A = 0x0101010101010101UL;
    private const ulong FILE_H = 0x8080808080808080UL;
    private const ulong FILE_AB = 0x0303030303030303UL;
    private const ulong FILE_GH = 0xC0C0C0C0C0C0C0C0UL;
    private const ulong RANK_1 = 0xFFUL;
    private const ulong RANK_3 = 0x0000000000FF0000UL;
    private const ulong RANK_6 = 0x0000FF0000000000UL;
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
    private static ulong Sideways2(ulong w)
    {
        return ((w << 2) & ~FILE_AB) | ((w >> 2) & ~FILE_GH);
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

    // What pawns attack: White's north, Black's south.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong PawnHits(ulong p, bool white)
    {
        return white ? Sideways(p << 8) : Sideways(p >> 8);
    }

    // One step the way a side's pawns go.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Ahead(ulong p, bool white)
    {
        return white ? p << 8 : p >> 8;
    }

    // The squares a knight and a king step to.
    private static readonly ulong[] knightFrom =
    {
        0x0000000000020400UL, 0x0000000000050800UL, 0x00000000000A1100UL, 0x0000000000142200UL, 0x0000000000284400UL,
        0x0000000000508800UL, 0x0000000000A01000UL, 0x0000000000402000UL, 0x0000000002040004UL, 0x0000000005080008UL,
        0x000000000A110011UL, 0x0000000014220022UL, 0x0000000028440044UL, 0x0000000050880088UL, 0x00000000A0100010UL,
        0x0000000040200020UL, 0x0000000204000402UL, 0x0000000508000805UL, 0x0000000A1100110AUL, 0x0000001422002214UL,
        0x0000002844004428UL, 0x0000005088008850UL, 0x000000A0100010A0UL, 0x0000004020002040UL, 0x0000020400040200UL,
        0x0000050800080500UL, 0x00000A1100110A00UL, 0x0000142200221400UL, 0x0000284400442800UL, 0x0000508800885000UL,
        0x0000A0100010A000UL, 0x0000402000204000UL, 0x0002040004020000UL, 0x0005080008050000UL, 0x000A1100110A0000UL,
        0x0014220022140000UL, 0x0028440044280000UL, 0x0050880088500000UL, 0x00A0100010A00000UL, 0x0040200020400000UL,
        0x0204000402000000UL, 0x0508000805000000UL, 0x0A1100110A000000UL, 0x1422002214000000UL, 0x2844004428000000UL,
        0x5088008850000000UL, 0xA0100010A0000000UL, 0x4020002040000000UL, 0x0400040200000000UL, 0x0800080500000000UL,
        0x1100110A00000000UL, 0x2200221400000000UL, 0x4400442800000000UL, 0x8800885000000000UL, 0x100010A000000000UL,
        0x2000204000000000UL, 0x0004020000000000UL, 0x0008050000000000UL, 0x00110A0000000000UL, 0x0022140000000000UL,
        0x0044280000000000UL, 0x0088500000000000UL, 0x0010A00000000000UL, 0x0020400000000000UL
    };
    private static readonly ulong[] kingFrom =
    {
        0x0000000000000302UL, 0x0000000000000705UL, 0x0000000000000E0AUL, 0x0000000000001C14UL, 0x0000000000003828UL,
        0x0000000000007050UL, 0x000000000000E0A0UL, 0x000000000000C040UL, 0x0000000000030203UL, 0x0000000000070507UL,
        0x00000000000E0A0EUL, 0x00000000001C141CUL, 0x0000000000382838UL, 0x0000000000705070UL, 0x0000000000E0A0E0UL,
        0x0000000000C040C0UL, 0x0000000003020300UL, 0x0000000007050700UL, 0x000000000E0A0E00UL, 0x000000001C141C00UL,
        0x0000000038283800UL, 0x0000000070507000UL, 0x00000000E0A0E000UL, 0x00000000C040C000UL, 0x0000000302030000UL,
        0x0000000705070000UL, 0x0000000E0A0E0000UL, 0x0000001C141C0000UL, 0x0000003828380000UL, 0x0000007050700000UL,
        0x000000E0A0E00000UL, 0x000000C040C00000UL, 0x0000030203000000UL, 0x0000070507000000UL, 0x00000E0A0E000000UL,
        0x00001C141C000000UL, 0x0000382838000000UL, 0x0000705070000000UL, 0x0000E0A0E0000000UL, 0x0000C040C0000000UL,
        0x0003020300000000UL, 0x0007050700000000UL, 0x000E0A0E00000000UL, 0x001C141C00000000UL, 0x0038283800000000UL,
        0x0070507000000000UL, 0x00E0A0E000000000UL, 0x00C040C000000000UL, 0x0302030000000000UL, 0x0705070000000000UL,
        0x0E0A0E0000000000UL, 0x1C141C0000000000UL, 0x3828380000000000UL, 0x7050700000000000UL, 0xE0A0E00000000000UL,
        0xC040C00000000000UL, 0x0203000000000000UL, 0x0507000000000000UL, 0x0A0E000000000000UL, 0x141C000000000000UL,
        0x2838000000000000UL, 0x5070000000000000UL, 0xA0E0000000000000UL, 0x40C0000000000000UL
    };

    // Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
    private static ulong BishopsSee(ulong from, ulong occ)
    {
        ulong open = ~occ;
        ulong seen = 0;
        ulong ne = from;
        ulong nw = from;
        ulong se = from;
        ulong sw = from;
        while ((ne | nw | se | sw) != 0) {
            ne = (ne << 9) & ~FILE_A;
            nw = (nw << 7) & ~FILE_H;
            se = (se >> 7) & ~FILE_A;
            sw = (sw >> 9) & ~FILE_H;
            seen |= ne | nw | se | sw;
            ne &= open;
            nw &= open;
            se &= open;
            sw &= open;
        }
        return seen;
    }

    private static ulong RooksSee(ulong from, ulong occ)
    {
        ulong open = ~occ;
        ulong seen = 0;
        ulong n = from;
        ulong s = from;
        ulong e = from;
        ulong w = from;
        while ((n | s | e | w) != 0) {
            n = n << 8;
            s = s >> 8;
            e = (e << 1) & ~FILE_A;
            w = (w >> 1) & ~FILE_H;
            seen |= n | s | e | w;
            n &= open;
            s &= open;
            e &= open;
            w &= open;
        }
        return seen;
    }

    private static ulong BishopFrom(int sq, ulong occ)
    {
        return BishopsSee(Bit(sq), occ);
    }

    private static ulong RookFrom(int sq, ulong occ)
    {
        return RooksSee(Bit(sq), occ);
    }

    // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
    private static ulong SlidersOn(int sq, ulong occ, ulong bishops, ulong rooks)
    {
        ulong seen = 0;
        if (bishops != 0) {
            seen = BishopFrom(sq, occ) & bishops;
        }
        if (rooks != 0) {
            seen |= RookFrom(sq, occ) & rooks;
        }
        return seen;
    }

    private static ulong SnipersOn(int sq, ulong bishops, ulong rooks)
    {
        return SlidersOn(sq, 0, bishops, rooks);
    }

    // The squares strictly between a and b on one line, and the whole line through them.
    private static ulong SquaresBetween(int a, int b)
    {
        ulong slant = BishopFrom(a, Bit(b));
        if ((slant & Bit(b)) != 0) {
            return slant & BishopFrom(b, Bit(a));
        }
        return RookFrom(a, Bit(b)) & RookFrom(b, Bit(a));
    }

    private static ulong LineThrough(int a, int b)
    {
        ulong slant = BishopFrom(a, 0);
        return ((slant & Bit(b)) != 0 ? slant & BishopFrom(b, 0) : RookFrom(a, 0) & RookFrom(b, 0)) | Bit(a) | Bit(b);
    }

    // ==== 4. Attacks ====

    // Every square colour `by` attacks, or defends, with the board occupied as occ.
    private static ulong AttacksOf(Span<ulong> bb, int by, ulong occ)
    {
        ulong a = PawnHits(bb[by | PAWN], by == WHITE) | kingFrom[BitOperations.TrailingZeroCount(bb[by | KING])];
        ulong n = bb[by | KNIGHT];
        if (n != 0) {
            ulong one = Sideways(n);
            ulong two = Sideways2(n);
            a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
        }
        ulong r = bb[by | ROOK] | bb[by | QUEEN];
        ulong b = bb[by | BISHOP] | bb[by | QUEEN];
        if (r != 0) {
            a |= RooksSee(r, occ);
        }
        if (b != 0) {
            a |= BishopsSee(b, occ);
        }
        return a;
    }

    // ==== 5. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private const int ASK_WHITE = 1;
    private const int ASK_BLACK = 2;
    private const int ASK_BOTH = 3;
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int AskBit(int colour)
    {
        return colour == WHITE ? ASK_WHITE : ASK_BLACK;
    }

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
        public int Side;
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

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void TakeCensus(Span<ulong> b, int side, ref Census c)
    {
        c.Side = side;
        c.Wp = b[WHITE | PAWN];
        c.Bp = b[BLACK | PAWN];
        c.Wk = b[WHITE | KING];
        c.Bk = b[BLACK | KING];
        c.Wb = b[WHITE | BISHOP];
        c.Bb = b[BLACK | BISHOP];
        c.WTwin = TwinSquares(c.Wb);
        c.BTwin = TwinSquares(c.Bb);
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

    // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
    // square (0: none), and the level fails if it can move after all.

    // The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
    // ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
    // enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
    // `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
    // squares it can never step to; block: squares a bishop's line never crosses.
    private static bool DiagonalMeets(int from, ulong block, ulong squares)
    {
        return (BishopFrom(from, block) & squares) != 0;
    }

    private static ulong StalemateGuard(ulong taken, ulong reach, ulong shut, ulong enemyKing, bool enemyBishops, ulong block)
    {
        ulong guard = 0;
        while (taken != 0) {
            int sq = BitOperations.TrailingZeroCount(taken);
            ulong pawn = Bit(sq);
            ulong near = kingFrom[sq];
            ulong from = near & enemyKing;
            ulong kings = reach & ~(near | pawn);
            ulong closed = shut | near | pawn;
            bool held = true;
            taken &= taken - 1;
            while (kings != 0 && held) {
                int k = BitOperations.TrailingZeroCount(kings);
                kings &= kings - 1;
                if ((kingFrom[k] & ~closed) != 0) {
                    held = false;
                } else if (enemyBishops && DiagonalMeets(k, block | pawn, from)) {
                    held = false;
                }
            }
            if (held) {
                guard |= pawn;
            }
        }
        return guard;
    }

    // The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
    // squares it can step to: those, or its own square when the rule does not apply (no step at all, a
    // pawn that can take the checking one, a bishop on the board).
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong CheckSeed(ref Census c)
    {
        bool white = c.Side == WHITE;
        ulong king = white ? c.Wk : c.Bk;
        ulong enemy = white ? c.Bk : c.Wk;
        ulong own = white ? c.Wp : c.Bp;
        ulong pawns = white ? c.Bp : c.Wp;
        if ((c.Wb | c.Bb) != 0) {
            return king;
        }
        ulong checking = PawnHits(king, white) & pawns;
        if (checking == 0) {
            return king;
        }
        ulong steps = kingFrom[BitOperations.TrailingZeroCount(king)] & ~own & ~PawnHits(pawns, !white) & ~kingFrom[BitOperations.TrailingZeroCount(enemy)];
        if (steps == 0 || (PawnHits(checking, !white) & own) != 0) {
            return king;
        }
        return steps;
    }

    // One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static bool LockLevel(ref Census c, ulong frozen, ref Reach out_)
    {
        ulong wp = c.Wp;
        ulong bp = c.Bp;
        ulong wk = c.Wk;
        ulong bk = c.Bk;
        bool whiteFrozen = frozen == wk;
        bool blackFrozen = frozen == bk;
        if (PawnsBreak(FillNorth(wp, ~((bp & ~wk) | frozen)), FillSouth(bp, ~((wp & ~bk) | frozen)))) {
            return false;
        }
        ulong nearWhite = whiteFrozen ? Zone(wk) : 0;
        ulong nearBlack = blackFrozen ? Zone(bk) : 0;
        ulong wSeed = frozen == 0 && c.Side == WHITE ? CheckSeed(ref c) : wk;
        ulong bSeed = frozen == 0 && c.Side == BLACK ? CheckSeed(ref c) : bk;
        ulong wFixed = wp;
        ulong bFixed = bp;
        ulong wKing = wSeed;
        ulong bKing = bSeed;
        ulong wTake = wSeed;
        ulong bTake = bSeed;
        ulong wWall = ALL;
        ulong bWall = ALL;
        ulong wGuard = ALL;
        ulong bGuard = ALL;
        bool changed = true;
        while (changed) {
            ulong wWallBefore = wWall;
            ulong bWallBefore = bWall;
            wWall = (wp & ~(bTake & ~wGuard)) | frozen;
            bWall = (bp & ~(wTake & ~bGuard)) | frozen;
            ulong wf = wFixed & wWall & South(bWall | wFixed);
            ulong bf = bFixed & bWall & North(wWall | bFixed);
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break;
            }
            ulong bHits = Sideways(South(bf));
            ulong wHits = Sideways(North(wf));
            ulong w = wKing;
            ulong b = bKing;
            ulong wOpen = ~(wf | bHits | nearBlack);
            ulong bOpen = ~(bf | wHits | nearWhite);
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
            if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
                return false;   // the frozen king can move
            }
            ulong bt = TakesSouth(bTake | b, bWall);
            ulong wt = TakesNorth(wTake | w, wWall);
            ulong block = wf | bf;
            ulong wTaken = wp & bt & wf;
            ulong bTaken = bp & wt & bf;
            ulong wg = 0;
            ulong bg = 0;
            if (c.Wb == 0 && wTaken != 0 && wp == wf) {
                wg = StalemateGuard(wTaken, w, wf | bHits, b, c.Bb != 0, block);
            }
            if (c.Bb == 0 && bTaken != 0 && bp == bf) {
                bg = StalemateGuard(bTaken, b, bf | wHits, w, c.Wb != 0, block);
            }
            changed = wg != wGuard || bg != bGuard || wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
            wFixed = wf;
            bFixed = bf;
            wKing = w;
            bKing = b;
            wTake = wt;
            bTake = bt;
            wGuard = wg;
            bGuard = bg;
        }
        if ((wGuard | bGuard) != 0) {   // a king that takes a guarded pawn ends the game: its reach stops there
            ulong wOpen = ~(wFixed | Sideways(South(bFixed)) | nearBlack | (bp & bGuard));
            ulong bOpen = ~(bFixed | Sideways(North(wFixed)) | nearWhite | (wp & wGuard));
            wKing = wSeed;
            bKing = bSeed;
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            ulong wEast = wOpen & ~FILE_A;
            ulong wWest = wOpen & ~FILE_H;
            ulong bEast = bOpen & ~FILE_A;
            ulong bWest = bOpen & ~FILE_H;
            ulong wSeen = 0;
            ulong bSeen = 0;
            while (((wKing ^ wSeen) | (bKing ^ bSeen)) != 0) {
                ulong v = wKing | (wKing << 8) | (wKing >> 8);
                ulong u = bKing | (bKing << 8) | (bKing >> 8);
                wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest);
                bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest);
                v = wSeen | (wSeen << 8) | (wSeen >> 8);
                u = bSeen | (bSeen << 8) | (bSeen >> 8);
                wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest);
                bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest);
            }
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

    // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
    // them: the reachable positions fall into three families by what the pair has done: A, neither has
    // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
    // one does. With k pairs there are 3^k families, each started from the ones a step before it.
    private const int MAX_PAIRS = 3;

    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    private struct Family
    {
        public ulong Wp;
        public ulong Bp;
        public ulong Wall;
        public ulong WKing;
        public ulong BKing;
        public ulong WTake;
        public ulong BTake;
        public ulong WBish;
        public ulong BBish;
        public ulong WCone;
        public ulong BCone;
        public ulong WFixed;
        public ulong BFixed;
    }

    // LockLevel on a family, in place.
    private static bool FamilyLevel(ref Census c, ref Family g, ulong frozen)
    {
        ulong wp = g.Wp;
        ulong bp = g.Bp;
        ulong wk = c.Wk;
        ulong bk = c.Bk;
        ulong wall = g.Wall | frozen;
        bool whiteFrozen = frozen == wk;
        bool blackFrozen = frozen == bk;
        ulong nearWhite = whiteFrozen ? Zone(wk) : 0;
        ulong nearBlack = blackFrozen ? Zone(bk) : 0;
        if (PawnsBreak(FillNorth(wp, ~((bp & ~g.WTake) | wall)), FillSouth(bp, ~((wp & ~g.BTake) | wall)))) {
            return false;
        }
        ulong wFixed = wp;
        ulong bFixed = bp;
        ulong wKing = g.WKing;
        ulong bKing = g.BKing;
        ulong wTake = g.WTake;
        ulong bTake = g.BTake;
        ulong wWall = ALL;
        ulong bWall = ALL;
        bool changed = true;
        while (changed) {
            ulong wWallBefore = wWall;
            ulong bWallBefore = bWall;
            wWall = (wp & ~bTake) | wall;
            bWall = (bp & ~wTake) | wall;
            ulong wf = wFixed & wWall & South(bWall | wFixed);
            ulong bf = bFixed & bWall & North(wWall | bFixed);
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break;
            }
            ulong w = wKing;
            ulong b = bKing;
            ulong wOpen = ~(wf | Sideways(South(bf)) | nearBlack);
            ulong bOpen = ~(bf | Sideways(North(wf)) | nearWhite);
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
            if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
                return false;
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
        ulong wBish = g.WBish;
        ulong bBish = g.BBish;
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
                return false;
            }
        }
        g.WKing = wKing;
        g.BKing = bKing;
        g.WTake = wTake;
        g.BTake = bTake;
        g.WBish = wBish;
        g.BBish = bBish;
        g.WCone = wCone;
        g.BCone = bCone;
        g.WFixed = wFixed;
        g.BFixed = bFixed;
        return true;
    }

    // A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
    // that have not moved; they must be fixed.
    private static int FamilyProves(ref Census c, ref Family g, ulong frozen, ulong held, int ask)
    {
        if (!FamilyLevel(ref c, ref g, frozen)) {
            return 0;
        }
        if ((held & ~(g.WFixed | g.BFixed)) != 0) {
            return 0;
        }
        Reach s = new Reach();
        s.WCone = g.WCone;
        s.BCone = g.BCone;
        s.WKing = g.WKing;
        s.BKing = g.BKing;
        s.WBish = g.WBish;
        s.BBish = g.BBish;
        s.Boxed = 0;
        return ask & ~NetLeaksTo(ref c, ref s, ask);
    }

    // The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
    private static readonly byte[] POWER_OF_3 =
    {
        1, 3, 9, 27
    };
    private static int FamiliesProve(ref Census c, ref Family first, ulong gaps, int k, ulong frozen, int ask)
    {
        // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
        Span<ulong> sets = stackalloc ulong[162];
        Span<ulong> gap = stackalloc ulong[3];
        for (int i = 0; i < k; i++) {
            gap[i] = Bit(BitOperations.TrailingZeroCount(gaps));
            gaps &= gaps - 1;
        }
        sets[0] = first.WKing;
        sets[1] = first.BKing;
        sets[2] = first.WTake;
        sets[3] = first.BTake;
        sets[4] = first.WBish;
        sets[5] = first.BBish;
        for (int f = 1; f < POWER_OF_3[k]; f++) {
            if (ask == 0) {
                return 0;
            }
            Family g = new Family();
            g.Wp = c.Wp;
            g.Bp = c.Bp;
            g.Wall = 0;
            g.WKing = 0;
            g.BKing = 0;
            g.WTake = 0;
            g.BTake = 0;
            g.WBish = 0;
            g.BBish = 0;
            ulong held = 0;
            int rest = f;
            for (int i = 0; i < k; i++) {
                int state = rest % 3;
                ulong pawn = state == 1 ? South(gap[i]) : North(gap[i]);
                rest /= 3;
                if (state == 0) {
                    g.Wall |= gap[i];
                    held |= South(gap[i]) | North(gap[i]);
                    continue;
                }
                if (state == 1) {
                    g.Wp = (g.Wp & ~pawn) | gap[i];
                } else {
                    g.Bp = (g.Bp & ~pawn) | gap[i];
                }
                int from = 6 * (f - state * POWER_OF_3[i]);
                g.WKing |= sets[from] & ~gap[i];
                g.BKing |= sets[from + 1] & ~gap[i];
                g.WTake |= sets[from + 2];
                g.BTake |= sets[from + 3];
                g.WBish |= sets[from + 4] & ~gap[i];
                g.BBish |= sets[from + 5] & ~gap[i];
            }
            ask = FamilyProves(ref c, ref g, frozen, held, ask);
            sets[6 * f] = g.WKing;
            sets[6 * f + 1] = g.BKing;
            sets[6 * f + 2] = g.WTake;
            sets[6 * f + 3] = g.BTake;
            sets[6 * f + 4] = g.WBish;
            sets[6 * f + 5] = g.BBish;
        }
        return ask;
    }

    // A level with open pairs: the families first, then the level itself for the sides family A did not leak
    // to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
    private static int PairsLevel(ref Census c, ulong gaps, int k, ulong frozen, int ask)
    {
        int rest = ask;
        int proven = 0;
        Reach s = new Reach();
        if (k <= MAX_PAIRS) {
            Family g = new Family();
            g.Wp = c.Wp;
            g.Bp = c.Bp;
            g.Wall = gaps;
            g.WKing = c.Wk;
            g.BKing = c.Bk;
            g.WTake = c.Wk;
            g.BTake = c.Bk;
            g.WBish = c.Wb;
            g.BBish = c.Bb;
            if (!FamilyLevel(ref c, ref g, frozen)) {
                return 0;
            }
            s.WCone = g.WCone;
            s.BCone = g.BCone;
            s.WKing = g.WKing;
            s.BKing = g.BKing;
            s.WBish = g.WBish;
            s.BBish = g.BBish;
            s.Boxed = 0;
            if (((South(gaps) | North(gaps)) & ~(g.WFixed | g.BFixed)) == 0) {
                rest = ask & ~NetLeaksTo(ref c, ref s, ask);
                if (rest != 0) {
                    proven = FamiliesProve(ref c, ref g, gaps, k, frozen, rest);
                }
            }
            rest &= ~proven;
        }
        if (rest != 0 && LockLevel(ref c, frozen, ref s)) {
            proven |= rest & ~NetLeaksTo(ref c, ref s, rest);
        }
        return proven;
    }

    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    private struct Boxes
    {
        public ulong Wx;
        public ulong Bx;
        public ulong WSteps;
        public ulong BSteps;
        public bool WkHolds;
        public bool BkHolds;
    }

    // The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
    private static ulong BoxedSteps(ulong knights, ulong rooks, ulong queens, ulong own)
    {
        ulong straight = rooks | queens;
        ulong steps = Sideways(straight) | North(straight) | South(straight) | Diagonal(queens);
        if ((steps & ~own) != 0) {
            return 0;
        }
        while (knights != 0) {
            steps |= knightFrom[BitOperations.TrailingZeroCount(knights)];
            knights &= knights - 1;
        }
        return (steps & ~own) != 0 ? 0 : steps;
    }

    // Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
    // and out of the enemy king's and bishops' reach.
    private static ulong StillBishops(ulong b, ulong held, ulong enemyReach)
    {
        ulong still = b & ~enemyReach;
        ulong last = 0;
        while (still != last) {
            ulong m = still;
            last = still;
            while (m != 0) {
                ulong one = Bit(BitOperations.TrailingZeroCount(m));
                m &= m - 1;
                if ((Diagonal(one) & ~(held | last)) != 0) {
                    still &= ~one;
                }
            }
        }
        return still;
    }

    // One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
    private static bool BoxedLevel(ref Census c, ref Boxes x, ulong frozen, ref Reach out_)
    {
        ulong wp = c.Wp;
        ulong bp = c.Bp;
        ulong wk = c.Wk;
        ulong bk = c.Bk;
        ulong wx = x.Wx;
        ulong bx = x.Bx;
        bool whiteFrozen = frozen == wk;
        bool blackFrozen = frozen == bk;
        ulong nearWhite = whiteFrozen ? Zone(wk) : 0;
        ulong nearBlack = blackFrozen ? Zone(bk) : 0;
        ulong wCone = wp;
        ulong bCone = bp;
        ulong wFixed = wp;
        ulong bFixed = bp;
        ulong wKing = wk;
        ulong bKing = bk;
        ulong wBish = c.Wb;
        ulong bBish = c.Bb;
        ulong wTake = wk;
        ulong bTake = bk;
        bool changed = true;
        while (changed) {
            ulong wBoxed = wx & ~(bKing | bBish);
            ulong bBoxed = bx & ~(wKing | wBish);
            ulong walls = frozen | wBoxed | bBoxed;
            ulong wWall = (wp & ~bTake) | walls;
            ulong bWall = (bp & ~wTake) | walls;
            ulong wf = wFixed & wWall & South(bWall | wFixed);
            ulong bf = bFixed & bWall & North(wWall | bFixed);
            ulong wc = FillNorth(wCone, ~bWall);
            ulong bc = FillSouth(bCone, ~wWall);
            ulong wStill = StillBishops(c.Wb, wf | wBoxed, bKing | bBish);
            ulong bStill = StillBishops(c.Bb, bf | bBoxed, wKing | wBish);
            ulong w = wKing;
            ulong b = bKing;
            ulong wb = wBish;
            ulong bb = bBish;
            ulong open = ~(wf | bf);
            ulong wOpen = ~(wf | Sideways(South(bf)) | nearBlack | wBoxed | wStill);
            ulong bOpen = ~(bf | Sideways(North(wf)) | nearWhite | bBoxed | bStill);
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
            // and both sides' bishops
            ulong openEast = open & ~FILE_A;
            ulong openWest = open & ~FILE_H;
            ulong wbSeen = 0;
            ulong bbSeen = 0;
            while (((wb ^ wbSeen) | (bb ^ bbSeen)) != 0) {
                ulong v = (wb << 8) | (wb >> 8);
                ulong u = (bb << 8) | (bb >> 8);
                wbSeen = wb | ((v << 1) & openEast) | ((v >> 1) & openWest);
                bbSeen = bb | ((u << 1) & openEast) | ((u >> 1) & openWest);
                v = (wbSeen << 8) | (wbSeen >> 8);
                u = (bbSeen << 8) | (bbSeen >> 8);
                wb = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest);
                bb = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest);
            }
            ulong bt = TakesSouth(bTake | b, bWall);
            ulong wt = TakesNorth(wTake | w, wWall);
            changed = wc != wCone || bc != bCone || wf != wFixed || bf != bFixed || w != wKing || b != bKing || wb != wBish || bb != bBish || bt != bTake || wt != wTake;
            wCone = wc;
            bCone = bc;
            wFixed = wf;
            bFixed = bf;
            wKing = w;
            bKing = b;
            wBish = wb;
            bBish = bb;
            wTake = wt;
            bTake = bt;
        }
        ulong wLast = wx & ~(bKing | bBish);
        ulong bLast = bx & ~(wKing | wBish);
        if (PawnsBreak(wCone, bCone)) {
            return false;
        }
        if (((North(Sideways(wCone)) & bx) | (South(Sideways(bCone)) & wx)) != 0) {
            return false;   // a pawn can take one
        }
        if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
            return false;
        }
        if (((Diagonal(wBish) & bCone) | (Diagonal(bBish) & wCone)) != 0) {
            return false;
        }
        // does every step square stay held?
        ulong wHeld = wFixed | wLast | StillBishops(c.Wb, wFixed | wLast, bKing | bBish) | (whiteFrozen && x.WkHolds ? wk : 0);
        ulong bHeld = bFixed | bLast | StillBishops(c.Bb, bFixed | bLast, wKing | wBish) | (blackFrozen && x.BkHolds ? bk : 0);
        if (((x.WSteps & ~wHeld) | (x.BSteps & ~bHeld)) != 0) {
            return false;
        }
        out_.WCone = wCone;
        out_.BCone = bCone;
        out_.WKing = wKing;
        out_.BKing = bKing;
        out_.WBish = wBish;
        out_.BBish = bBish;
        out_.Boxed = wx | bx;
        return true;
    }

    // A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
    private static bool RookOrQueenFree(Span<ulong> b)
    {
        ulong w = b[WHITE | ROOK] | b[WHITE | QUEEN];
        ulong v = b[BLACK | ROOK] | b[BLACK | QUEEN];
        return ((Sideways(w) & ~b[WHITE]) | (Sideways(v) & ~b[BLACK])) != 0;
    }

    // The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
    private static int BoxedTest(Span<ulong> b, int side, int castling, int ask)
    {
        ulong wk = b[WHITE | KING];
        ulong bk = b[BLACK | KING];
        ulong none = 0;
        Boxes x = new Boxes();
        x.Wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN];
        x.Bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
        // A frozen king may hold a step only without a castling right left, and not where a castling leaves
        // it beside its rook (the tests are not asked after a castling).
        x.WkHolds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & Bit(6)) >> 1) | ((wk & Bit(2)) << 1))) == 0;
        x.BkHolds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & Bit(62)) >> 1) | ((bk & Bit(58)) << 1))) == 0;
        x.WSteps = BoxedSteps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.WkHolds ? none : wk));
        if (x.Wx != 0 && x.WSteps == 0) {
            return 0;
        }
        x.BSteps = BoxedSteps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.BkHolds ? none : bk));
        if (x.Bx != 0 && x.BSteps == 0) {
            return 0;
        }
        Census c = new Census();
        TakeCensus(b, side, ref c);
        ulong held = c.Wp | c.Bp | Sideways(North(c.Wp) | South(c.Bp));
        int open = ask;
        Reach s = new Reach();
        for (int i = 0; i < 3; i++) {
            if (open == 0) {
                break;
            }
            ulong frozen = i == 0 ? 0 : i == 1 ? wk : bk;
            ulong own = i == 1 ? x.Wx | c.Wb : x.Bx | c.Bb;
            if (frozen != 0 && (kingFrom[BitOperations.TrailingZeroCount(frozen)] & ~(held | own)) != 0) {
                continue;
            }
            if (BoxedLevel(ref c, ref x, frozen, ref s)) {
                open = NetLeaksTo(ref c, ref s, open);
            }
        }
        return ask & ~open;
    }

    // The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
    // no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
    private static bool MaterStuck(Span<ulong> b, int flagged)
    {
        int mater = flagged ^ WHITE;
        bool white = flagged == WHITE;
        ulong pawns = b[flagged | PAWN];
        ulong king = b[flagged | KING];
        ulong enemyPawns = b[mater | PAWN];
        ulong enemyKing = b[mater | KING];
        ulong occ = pawns | king | enemyPawns | enemyKing;
        ulong up = Ahead(pawns, white);
        ulong enemyUp = Ahead(enemyPawns, !white);
        if ((enemyUp & ~occ) != 0 && (up & ~occ) != 0) {
            return false;
        }
        ulong hits = PawnHits(pawns, white);
        ulong enemyHits = PawnHits(enemyPawns, !white);
        if ((hits & (enemyPawns | enemyKing)) != 0) {
            return false;   // a capture is left
        }
        ulong one = up & ~occ;
        ulong two = Ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        ulong pushes = one | two;
        ulong near = kingFrom[BitOperations.TrailingZeroCount(enemyKing)];
        ulong steps = kingFrom[BitOperations.TrailingZeroCount(king)] & ~pawns & ~enemyHits & ~near;
        bool check = (king & enemyHits) != 0;
        if (check && steps == 0) {
            return false;   // mated now
        }
        bool stays = pushes != 0 && !check;   // a pawn moves instead: the king stays
        if (steps == 0 && !stays) {
            return true;   // stalemate now
        }
        ulong covered = stays ? kingFrom[BitOperations.TrailingZeroCount(king)] : ALL;   // next to the king wherever it goes
        ulong m = steps;
        while (m != 0) {
            covered &= kingFrom[BitOperations.TrailingZeroCount(m)];
            m &= m - 1;
        }
        if ((enemyUp & ~(pawns | enemyPawns | enemyKing | (steps == 0 ? king : 0))) != 0) {
            return false;   // a pawn may be freed
        }
        if ((enemyHits & pawns) != 0) {
            return false;   // or take one
        }
        ulong blocked = pawns & Ahead(up & occ, !white);   // these pawns keep their attacks
        if ((near & ~(enemyPawns | PawnHits(blocked, white) | covered)) != 0) {
            return false;
        }
        if ((pushes & (enemyHits | near)) != 0) {
            return false;   // a push opens a capture
        }
        return (two & Sideways(enemyPawns)) == 0;   // no en passant
    }

    // The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
    // move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
    // this one.
    private static bool ForcedStep(Span<ulong> b, int side, Span<ulong> after)
    {
        int them = side ^ WHITE;
        bool white = side == WHITE;
        ulong king = b[side | KING];
        ulong own = b[side | PAWN];
        ulong enemies = b[them | PAWN];
        ulong checking = PawnHits(king, white) & enemies;
        ulong step = kingFrom[BitOperations.TrailingZeroCount(king)] & ~own & ~PawnHits(enemies, !white) & ~kingFrom[BitOperations.TrailingZeroCount(b[them | KING])];
        if (step == 0 || Several(step) || (PawnHits(checking, !white) & own) != 0) {
            return false;
        }
        for (int i = 0; i < 16; i++) {
            after[i] = b[i];
        }
        after[side | KING] = step;
        after[side] = (b[side] & ~king) | step;
        after[them | PAWN] = enemies & ~step;
        after[them] = b[them] & ~step;
        return true;
    }

    // One level: of the sides in open, those it leaves open.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int OneLevel(ref Census c, ulong gaps, ulong frozen, int open)
    {
        if (gaps != 0) {
            return open & ~PairsLevel(ref c, gaps, BitOperations.PopCount(gaps), frozen, open);
        }
        Reach s = new Reach();
        if (!LockLevel(ref c, frozen, ref s)) {
            return open;
        }
        return NetLeaksTo(ref c, ref s, open);
    }

    // The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
    // frozen at first, then White's, then Black's.
    private static int SimpleTest(Span<ulong> b, int side, int ask)
    {
        Census c = new Census();
        TakeCensus(b, side, ref c);
        ulong gaps = North(c.Wp) & South(c.Bp) & ~(c.Wp | c.Bp);
        int open = OneLevel(ref c, gaps, 0, ask);
        if (open != 0) {
            ulong held = c.Wp | c.Bp | Sideways(North(c.Wp) | South(c.Bp));
            if ((kingFrom[BitOperations.TrailingZeroCount(c.Wk)] & ~held) == 0) {
                open = OneLevel(ref c, gaps, c.Wk, open);
            }
            if (open != 0 && (kingFrom[BitOperations.TrailingZeroCount(c.Bk)] & ~held) == 0) {
                open = OneLevel(ref c, gaps, c.Bk, open);
            }
            if ((open & AskBit(side)) != 0 && (c.Wb | c.Bb) == 0 && MaterStuck(b, side)) {
                open &= ~AskBit(side);
            }
        }
        return ask & ~open;
    }

    // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
    private static int LockBoard(Span<ulong> b, int side, int castling, int ask)
    {
        ulong bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP];
        ulong simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops;
        if ((b[WHITE] | b[BLACK]) != simple) {
            return RookOrQueenFree(b) ? 0 : BoxedTest(b, side, castling, ask);
        }
        if (bishops == 0 && (PawnHits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0) {
            Span<ulong> after = stackalloc ulong[16];
            if (ForcedStep(b, side, after)) {
                return SimpleTest(after, side ^ WHITE, ask);
            }
        }
        return SimpleTest(b, side, ask);
    }

    // ==== 6. The stuck mater and the stalemated side, move by move ====

    // With the side asked about to move and a mater of a king and pawns: does every legal move of that side
    // leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
    // mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
    // whatever the mater plays, the side asked about (a king and pawns) is stalemated.

    // Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
    // behind a double step just made (64: none). An en passant capture counts even where a pin along
    // the rank forbids it, so "none" is always right.
    private static bool CanMove(Span<ulong> b, int mover, int enPassant)
    {
        int other = mover ^ WHITE;
        bool white = mover == WHITE;
        ulong pawns = b[mover | PAWN];
        ulong king = b[mover | KING];
        ulong occ = b[WHITE] | b[BLACK];
        int k = BitOperations.TrailingZeroCount(king);
        ulong steps = kingFrom[k] & ~b[mover];
        if (steps != 0 && (steps & ~AttacksOf(b, other, occ & ~king)) != 0) {
            return true;
        }
        if (pawns == 0) {
            return false;
        }
        ulong bishops = b[other | BISHOP] | b[other | QUEEN];
        ulong rooks = b[other | ROOK] | b[other | QUEEN];
        ulong checking = (PawnHits(king, white) & b[other | PAWN]) | (knightFrom[k] & b[other | KNIGHT]) | SlidersOn(k, occ, bishops, rooks);
        if (Several(checking)) {
            return false;
        }
        ulong evade = checking == 0 ? ALL : SquaresBetween(k, BitOperations.TrailingZeroCount(checking)) | checking;
        ulong pinned = 0;
        ulong snipers = SnipersOn(k, bishops, rooks);
        while (snipers != 0) {
            ulong onLine = SquaresBetween(k, BitOperations.TrailingZeroCount(snipers)) & occ;
            snipers &= snipers - 1;
            if (onLine != 0 && !Several(onLine)) {
                pinned |= onLine & pawns;
            }
        }
        ulong passant = enPassant < 64 ? Bit(enPassant) : 0;
        while (pawns != 0) {
            int from = BitOperations.TrailingZeroCount(pawns);
            ulong pawn = Bit(from);
            ulong one = Ahead(pawn, white) & ~occ;
            ulong two = Ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
            ulong hits = PawnHits(pawn, white);
            ulong line = (pinned & pawn) != 0 ? LineThrough(k, from) : ALL;
            ulong capture = hits & passant & line;
            pawns &= pawns - 1;
            if (((one | two | (hits & b[other])) & line & evade) != 0) {
                return true;
            }
            // an en passant capture answers the check of the pawn it takes too
            if (capture != 0 && (checking == 0 || ((Ahead(capture, !white) & checking) | (evade & capture)) != 0)) {
                return true;
            }
        }
        return false;
    }

    // After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
    // a legal move? With quiet, a move that gives check counts as one that leaves it a move.
    private static bool LeavesAMove(Span<ulong> b, int side, int from, int to, int kind, int now, bool two, bool enPassant, bool quiet)
    {
        int mater = side ^ WHITE;
        Span<ulong> after = stackalloc ulong[16];
        ulong t = Bit(to);
        ulong taken = enPassant ? Ahead(t, mater == WHITE) : t & b[mater];
        for (int i = 0; i < 16; i++) {
            after[i] = b[i];
        }
        after[side | kind] ^= Bit(from);
        after[side] ^= Bit(from) | t;
        after[mater | PAWN] &= ~taken;
        after[mater] &= ~taken;
        after[side | now] |= t;
        if (CanMove(after, mater, two ? (from + to) >> 1 : 64)) {
            return true;
        }
        return quiet && (AttacksOf(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0;
    }

    // Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
    // quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
    // (false) with a castling right of side's, or where no single move can mend what is open.
    private static readonly byte[] PIECE_KINDS =
    {
        KNIGHT, BISHOP, ROOK, QUEEN
    };
    private static bool EveryMoveSticks(Span<ulong> b, int side, int castling, int enPassant, bool quiet, bool noneIsRight)
    {
        int mater = side ^ WHITE;
        bool white = side == WHITE;
        ulong enemyPawns = b[mater | PAWN];
        ulong enemyKing = b[mater | KING];
        ulong own = b[side];
        ulong king = b[side | KING];
        ulong occ = b[WHITE] | b[BLACK];
        if (b[mater] != (enemyPawns | enemyKing)) {
            return false;
        }
        if ((castling & (white ? 3 : 12)) != 0) {
            return false;
        }
        ulong enemyHits = PawnHits(enemyPawns, !white);
        if (!quiet && (Several(Ahead(enemyPawns, !white) & ~occ) || Several(enemyHits & own))) {
            return false;
        }
        ulong checking = PawnHits(king, white) & enemyPawns;
        bool check = checking != 0;
        bool twice = Several(checking);
        bool any = false;
        if (twice && !quiet) {
            return false;
        }
        ulong allowed = !check ? ALL : twice ? 0 : checking;   // in check: the king's steps, and taking the checking pawn
        int k = BitOperations.TrailingZeroCount(king);
        ulong targets = kingFrom[k] & ~own & ~enemyHits & ~kingFrom[BitOperations.TrailingZeroCount(enemyKing)];
        while (targets != 0) {
            any = true;
            if (LeavesAMove(b, side, k, BitOperations.TrailingZeroCount(targets), KING, KING, false, false, quiet)) {
                return false;
            }
            targets &= targets - 1;
        }
        for (int i = 0; i < 4; i++) {
            int kind = PIECE_KINDS[i];
            ulong pieces = b[side | kind];
            while (pieces != 0) {
                int from = BitOperations.TrailingZeroCount(pieces);
                pieces &= pieces - 1;
                targets = 0;
                if (kind == KNIGHT) {
                    targets = knightFrom[from];
                }
                if (kind == BISHOP || kind == QUEEN) {
                    targets |= BishopFrom(from, occ);
                }
                if (kind == ROOK || kind == QUEEN) {
                    targets |= RookFrom(from, occ);
                }
                targets &= ~own & allowed;
                while (targets != 0) {
                    any = true;
                    if (LeavesAMove(b, side, from, BitOperations.TrailingZeroCount(targets), kind, kind, false, false, quiet)) {
                        return false;
                    }
                    targets &= targets - 1;
                }
            }
        }
        ulong passant = enPassant == NO_SQUARE ? 0 : Bit(enPassant);
        ulong pawns = b[side | PAWN];
        if (check && (twice || (Ahead(passant, !white) & checking) == 0)) {
            passant = 0;
        }
        while (pawns != 0) {
            int from = BitOperations.TrailingZeroCount(pawns);
            ulong hits = PawnHits(Bit(from), white);
            ulong one = check ? 0 : Ahead(Bit(from), white) & ~occ;
            ulong two = Ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
            pawns &= pawns - 1;
            targets = one | two | (hits & b[mater] & allowed) | (hits & passant);
            while (targets != 0) {
                int to = BitOperations.TrailingZeroCount(targets);
                any = true;
                targets &= targets - 1;
                if (to < 8 || to > 55) {
                    for (int i = 0; i < 4; i++) {
                        if (LeavesAMove(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)) {
                            return false;
                        }
                    }
                } else if (LeavesAMove(b, side, from, to, PAWN, PAWN, (two & Bit(to)) != 0, (hits & passant & Bit(to)) != 0, quiet)) {
                    return false;
                }
            }
        }
        return any || (quiet ? noneIsRight : !check);
    }

    // The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
    // has none or more than one.
    private static int OnlyMove(Span<ulong> b, int side)
    {
        int other = side ^ WHITE;
        int move = -1;
        bool white = side == WHITE;
        ulong pawns = b[side | PAWN];
        ulong king = b[side | KING];
        ulong occ = b[WHITE] | b[BLACK];
        int k = BitOperations.TrailingZeroCount(king);
        ulong steps = kingFrom[k] & ~b[side];
        if (steps != 0) {
            steps &= ~AttacksOf(b, other, occ & ~king);
        }
        if (Several(steps)) {
            return -1;
        }
        if (steps != 0) {
            move = k | (BitOperations.TrailingZeroCount(steps) << 6);
        }
        ulong bishops = b[other | BISHOP] | b[other | QUEEN];
        ulong rooks = b[other | ROOK] | b[other | QUEEN];
        ulong checking = (PawnHits(king, white) & b[other | PAWN]) | (knightFrom[k] & b[other | KNIGHT]) | SlidersOn(k, occ, bishops, rooks);
        if (Several(checking)) {
            return move;
        }
        ulong evade = checking == 0 ? ALL : SquaresBetween(k, BitOperations.TrailingZeroCount(checking)) | checking;
        ulong pinned = 0;
        ulong snipers = SnipersOn(k, bishops, rooks);
        while (snipers != 0) {
            ulong onLine = SquaresBetween(k, BitOperations.TrailingZeroCount(snipers)) & occ;
            snipers &= snipers - 1;
            if (onLine != 0 && !Several(onLine)) {
                pinned |= onLine & pawns;
            }
        }
        while (pawns != 0) {
            int from = BitOperations.TrailingZeroCount(pawns);
            ulong pawn = Bit(from);
            ulong one = Ahead(pawn, white) & ~occ;
            ulong two = Ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
            ulong targets = (one | two | (PawnHits(pawn, white) & b[other])) & evade;
            pawns &= pawns - 1;
            if ((pinned & pawn) != 0) {
                targets &= LineThrough(k, from);
            }
            if (targets == 0) {
                continue;
            }
            if (move >= 0 || Several(targets) || (targets & (RANK_1 | RANK_8)) != 0) {
                return -1;   // a promotion is four moves
            }
            move = from | (BitOperations.TrailingZeroCount(targets) << 6);
        }
        return move;
    }

    // The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
    // moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
    // en passant right.
    private static bool StalematedOn(Span<ulong> b, int side, int castling, int flagged)
    {
        int mater = flagged ^ WHITE;
        if (b[flagged] != (b[flagged | PAWN] | b[flagged | KING])) {
            return false;
        }
        if ((b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0) {
            return false;
        }
        if (side == mater) {
            return EveryMoveSticks(b, mater, castling, NO_SQUARE, true, false);
        }
        int move = OnlyMove(b, flagged);
        if (move < 0) {
            return false;
        }
        int from = move & 63;
        int to = move >> 6;
        ulong f = Bit(from);
        ulong t = Bit(to);
        Span<ulong> after = stackalloc ulong[16];
        for (int i = 0; i < 16; i++) {
            after[i] = b[i];
        }
        after[mater | PAWN] &= ~t;
        after[mater | BISHOP] &= ~t;
        after[mater] &= ~t;
        after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t;
        after[flagged] ^= f | t;
        bool two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16);
        return EveryMoveSticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
    }

    // ==== 7. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private static bool KingsStand(in Pieces p)
    {
        if (p.WhiteKing == 0 || p.BlackKing == 0 || Several(p.WhiteKing) || Several(p.BlackKing)) {
            return false;
        }
        return (Zone(p.WhiteKing) & p.BlackKing) == 0;
    }

    // The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
    private static void WriteBoards(in Pieces p, Span<ulong> b)
    {
        b[WHITE | PAWN] = p.WhitePawns;
        b[BLACK | PAWN] = p.BlackPawns;
        b[WHITE | KING] = p.WhiteKing;
        b[BLACK | KING] = p.BlackKing;
        b[WHITE | BISHOP] = p.WhiteBishops;
        b[BLACK | BISHOP] = p.BlackBishops;
        b[WHITE | KNIGHT] = p.WhiteKnights;
        b[BLACK | KNIGHT] = p.BlackKnights;
        b[WHITE | ROOK] = p.WhiteRooks;
        b[BLACK | ROOK] = p.BlackRooks;
        b[WHITE | QUEEN] = p.WhiteQueens;
        b[BLACK | QUEEN] = p.BlackQueens;
        b[WHITE] = p.WhitePawns | p.WhiteKing | p.WhiteBishops | p.WhiteKnights | p.WhiteRooks | p.WhiteQueens;
        b[BLACK] = p.BlackPawns | p.BlackKing | p.BlackBishops | p.BlackKnights | p.BlackRooks | p.BlackQueens;
    }

    // Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
    // stalemated flagged side.
    private static int ProvenSides(in Pieces p, int ask, bool locks, bool stalemates)
    {
        if (p.EnPassant || !KingsStand(in p)) {
            return 0;
        }
        Span<ulong> b = stackalloc ulong[16];
        WriteBoards(in p, b);
        int side = p.WhiteToMove ? WHITE : BLACK;
        int castling = (p.WhiteCastles ? 3 : 0) | (p.BlackCastles ? 12 : 0);
        int proven = locks ? LockBoard(b, side, castling, ask) : 0;
        if (stalemates) {
            if ((ask & ~proven & ASK_WHITE) != 0 && StalematedOn(b, side, castling, WHITE)) {
                proven |= ASK_WHITE;
            }
            if ((ask & ~proven & ASK_BLACK) != 0 && StalematedOn(b, side, castling, BLACK)) {
                proven |= ASK_BLACK;
            }
        }
        return proven;
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static bool CannotBeMated(in Pieces p, bool white)
    {
        return ProvenSides(in p, white ? ASK_WHITE : ASK_BLACK, true, true) != 0;
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static int NeverMated(in Pieces p)
    {
        return ProvenSides(in p, ASK_BOTH, true, true);
    }

    // Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    // stalemated flagged side.
    public static bool Locked(in Pieces p, bool white)
    {
        return ProvenSides(in p, white ? ASK_WHITE : ASK_BLACK, true, false) != 0;
    }

    public static bool StalematedFlagged(in Pieces p, bool white)
    {
        return ProvenSides(in p, white ? ASK_WHITE : ASK_BLACK, false, true) != 0;
    }

    // ==== 8. A FEN's pieces ====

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

    // A letter of the castling field: does it name a right whose king and rook stand in place?
    private static bool RightStands(in Pieces p, int c, bool white)
    {
        ulong king = white ? p.WhiteKing & RANK_1 : p.BlackKing & RANK_8;
        ulong rooks = white ? p.WhiteRooks & RANK_1 : p.BlackRooks & RANK_8;
        if (king == 0) {
            return false;
        }
        int up = white ? c : c - 32;
        int kingFile = BitOperations.TrailingZeroCount(king) & 7;
        while (rooks != 0) {
            int file = BitOperations.TrailingZeroCount(rooks) & 7;
            rooks &= rooks - 1;
            if (up == 'K' && file > kingFile) {
                return true;
            }
            if (up == 'Q' && file < kingFile) {
                return true;
            }
            if (up != 'K' && up != 'Q' && file == up - 'A' && file != kingFile) {
                return true;
            }
        }
        return false;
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
        p.WhiteKnights = sets[6];
        p.BlackKnights = sets[7];
        p.WhiteRooks = sets[8];
        p.BlackRooks = sets[9];
        p.WhiteQueens = sets[10];
        p.BlackQueens = sets[11];
        return NextField(text, n, i);
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    private static void ReadFields(ref Pieces p, Span<byte> text, int n, int from)
    {
        bool white = from >= n || text[from] != 'b';
        int i = NextField(text, n, from);
        p.WhiteToMove = white;
        while (i < n && text[i] != ' ') {
            int c = text[i];
            i++;
            if (c >= 'A' && c <= 'Z' && RightStands(in p, c, true)) {
                p.WhiteCastles = true;
            }
            if (c >= 'a' && c <= 'z' && RightStands(in p, c, false)) {
                p.BlackCastles = true;
            }
        }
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
