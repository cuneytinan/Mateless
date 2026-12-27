// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A ulong is a set of squares, bit 0 = a1.
using System;
using System.Numerics;
using System.Runtime.CompilerServices;

public static class Mateless
{
    // ==== 1. Pieces, colours, squares ====

    // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
    public const int BLACK = 0;
    public const int WHITE = 8;
    public const int PAWN = 1;
    public const int KING = 2;
    public const int QUEEN = 3;
    public const int KNIGHT = 4;
    public const int ROOK = 5;
    public const int BISHOP = 6;
    public const int NO_SQUARE = -1;
    public const int MAX_MOVES = 256;

    // A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
    public const int FLAG_CASTLE = 1;
    public const int FLAG_EN_PASSANT = 2;
    public const int FLAG_DOUBLE = 4;
    public const int FLAG_PROMOTION = 8;
    private static readonly byte[] PROMOTIONS =
    {
        QUEEN, ROOK, BISHOP, KNIGHT
    };

    // ==== 2. Bitboards ====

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

    // The tables, filled once by BuildTables.
    private static readonly ulong[] knightFrom = new ulong[64];
    private static readonly ulong[] kingFrom = new ulong[64];
    private static readonly ulong[] whitePawnFrom = new ulong[64];
    private static readonly ulong[] blackPawnFrom = new ulong[64];
    private static readonly ulong[] between = new ulong[4096];   // [a << 6 | b]: the squares strictly between a and b on one line
    private static readonly ulong[] lineOf = new ulong[4096];   // the whole line through a and b
    private static readonly ulong[] rookMask = new ulong[64];
    private static readonly ulong[] bishopMask = new ulong[64];
    private static readonly int[] rookShift = new int[64];
    private static readonly int[] bishopShift = new int[64];
    private static readonly int[] rookAt = new int[64];
    private static readonly int[] bishopAt = new int[64];
    private static readonly ulong[] sliderFrom = new ulong[107648];   // the magic bitboards' attack sets, rooks and bishops
    private static readonly ulong[] rookOpen = new ulong[64];   // on an empty board
    private static readonly ulong[] bishopOpen = new ulong[64];
    private static readonly byte[] bitsIn = new byte[512];   // how many bits a number below 512 has
    private static bool tablesBuilt = false;

    // Magic numbers, found once by random search; building the tables checks every one of them.
    private static readonly ulong[] ROOK_MAGIC =
    {
        0x1080004008801020UL, 0x0840092002C03000UL, 0x1900200010400900UL, 0x0880100008000480UL, 0x4200100420080200UL,
        0x8100020100080400UL, 0x0200040110886200UL, 0x0200008040220411UL, 0x0404800084400220UL, 0x0000401000402000UL,
        0x0086001081220440UL, 0x0408800800100280UL, 0x000A001201040820UL, 0x8848800200840080UL, 0x4001000100040200UL,
        0x0442000102105084UL, 0x9080010020804100UL, 0x0040404000201009UL, 0x0000808010002009UL, 0x2200090021D00100UL,
        0x0008008008040080UL, 0x0004004002010040UL, 0x0011040008015042UL, 0x00000A0001768104UL, 0x0000800080204009UL,
        0x2010004140002001UL, 0x9800200280100080UL, 0x1000100080080080UL, 0x0442000A00049020UL, 0x2100040080020080UL,
        0x0800120400900148UL, 0x0010040A00128541UL, 0x2800804000800030UL, 0x1010002000400041UL, 0x4000200011004100UL,
        0x0610008410800800UL, 0x0400802402800800UL, 0xC100020080800400UL, 0x0002000802000401UL, 0x0182085882000401UL,
        0x0220204000808000UL, 0x2860100040024022UL, 0x0001002004110040UL, 0x99101042000A0020UL, 0x0004080004008080UL,
        0x0010040002008080UL, 0x2012004881020004UL, 0x8300842444820011UL, 0x0088403882010200UL, 0x0820400080210100UL,
        0x0110910040A00300UL, 0x0801100280080480UL, 0x0242009008200600UL, 0x1002000489500200UL, 0x0040800200010080UL,
        0x0091800041000080UL, 0x0000209300488001UL, 0x04C1002414824001UL, 0x020020000B001041UL, 0x7000100004200901UL,
        0x8002002004100802UL, 0x30010002084C0007UL, 0x0888221800813004UL, 0x4000002840840112UL
    };
    private static readonly ulong[] BISHOP_MAGIC =
    {
        0xA010041108003100UL, 0x006082020A002900UL, 0x6810010619200000UL, 0x08281A0520000408UL, 0x0001104001000400UL,
        0x0018901008048400UL, 0x00040A0210245280UL, 0x000200210808A402UL, 0x9140048410821200UL, 0x0800091010820041UL,
        0x20504804832202C0UL, 0x0100091401081000UL, 0x8021011140000012UL, 0x0810020804450400UL, 0x208B0542109008A2UL,
        0x0080084A08040204UL, 0x0040E2A80811244CUL, 0x2505022008008108UL, 0x0430220100420040UL, 0x010A040420220040UL,
        0x1105000290400000UL, 0x0093001200822120UL, 0x4000A62048043004UL, 0x280120048A015004UL, 0x006090002A020814UL,
        0x44042000240800D0UL, 0x01102800040A4400UL, 0x1004080080220040UL, 0x0001001011004024UL, 0x0010044000805040UL,
        0x0914041200820100UL, 0x0004821012821480UL, 0x0024040500C05021UL, 0x0088611002080200UL, 0x0116080A00040020UL,
        0x4000020080080080UL, 0x2450450140840040UL, 0x0000880201484100UL, 0x0222020404020092UL, 0x8081110600002E00UL,
        0x2842101105000801UL, 0x1100809008001025UL, 0x00020202221C0400UL, 0x0422014022009020UL, 0x0210046102100C00UL,
        0xC004008082029102UL, 0x00AA461801101200UL, 0x0404080080201108UL, 0x020542108C205002UL, 0x0410544804100100UL,
        0x0040910841100000UL, 0x0400200042021100UL, 0x00004204850400C0UL, 0x0200100410A42102UL, 0x1040020801210102UL,
        0x0805040410420000UL, 0x2884804130100200UL, 0x800C262201242000UL, 0x1058000194108800UL, 0x0014221054420204UL,
        0x0104000012A02200UL, 0x0200881003300100UL, 0x0140400202840100UL, 0x0402020801010201UL
    };
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong RookFrom(int sq, ulong occ)
    {
        return sliderFrom[rookAt[sq] + ((int)(((occ & rookMask[sq]) * ROOK_MAGIC[sq]) >> rookShift[sq]))];
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong BishopFrom(int sq, ulong occ)
    {
        return sliderFrom[bishopAt[sq] + ((int)(((occ & bishopMask[sq]) * BISHOP_MAGIC[sq]) >> bishopShift[sq]))];
    }

    // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong SlidersOn(int sq, ulong occ, ulong bishops, ulong rooks)
    {
        return (BishopFrom(sq, occ) & bishops) | (RookFrom(sq, occ) & rooks);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong SnipersOn(int sq, ulong bishops, ulong rooks)
    {
        return (bishopOpen[sq] & bishops) | (rookOpen[sq] & rooks);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong SquaresBetween(int a, int b)
    {
        return between[(a << 6) | b];
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong LineThrough(int a, int b)
    {
        return lineOf[(a << 6) | b];
    }

    private static bool OnBoard(int file, int rank)
    {
        return file >= 0 && file < 8 && rank >= 0 && rank < 8;
    }

    // The squares from sq on in one direction, up to and with the first one of occ.
    private static ulong Ray(int sq, int df, int dr, ulong occ)
    {
        ulong w = 0;
        int f = (sq & 7) + df;
        int r = (sq >> 3) + dr;
        while (OnBoard(f, r)) {
            ulong b = Bit(8 * r + f);
            w |= b;
            if ((occ & b) != 0) {
                break;
            }
            f += df;
            r += dr;
        }
        return w;
    }

    private static ulong RookRays(int sq, ulong occ)
    {
        return Ray(sq, 1, 0, occ) | Ray(sq, -1, 0, occ) | Ray(sq, 0, 1, occ) | Ray(sq, 0, -1, occ);
    }

    private static ulong BishopRays(int sq, ulong occ)
    {
        return Ray(sq, 1, 1, occ) | Ray(sq, 1, -1, occ) | Ray(sq, -1, 1, occ) | Ray(sq, -1, -1, occ);
    }

    // The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
    private static int FillMagic(int sq, bool rook, int at)
    {
        ulong fileEnds = RANK_1 | RANK_8;
        ulong rankEnds = FILE_A | FILE_H;
        ulong edges = (fileEnds & ~(RANK_1 << (sq & 56))) | (rankEnds & ~(FILE_A << (sq & 7)));
        ulong mask = (rook ? RookRays(sq, 0) : BishopRays(sq, 0)) & ~edges;
        ulong magic = rook ? ROOK_MAGIC[sq] : BISHOP_MAGIC[sq];
        ulong occ = 0;
        int bits = BitOperations.PopCount(mask);
        int size = 1 << bits;
        for (int i = 0; i < size; i++) {
            ulong set = rook ? RookRays(sq, occ) : BishopRays(sq, occ);
            int slot = at + ((int)((occ * magic) >> (64 - bits)));
            if (sliderFrom[slot] != 0 && sliderFrom[slot] != set) {
                throw new InvalidOperationException("a magic number is wrong");
            }
            sliderFrom[slot] = set;
            occ = (occ - mask) & mask;
        }
        if (rook) {
            rookMask[sq] = mask;
            rookShift[sq] = 64 - bits;
            rookAt[sq] = at;
        } else {
            bishopMask[sq] = mask;
            bishopShift[sq] = 64 - bits;
            bishopAt[sq] = at;
        }
        return at + size;
    }

    private static void BuildTables()
    {
        if (tablesBuilt) {
            return;
        }
        int at = 0;
        for (int i = 1; i < 512; i++) {
            bitsIn[i] = (byte)(bitsIn[i >> 1] + (i & 1));
        }
        for (int sq = 0; sq < 64; sq++) {
            ulong b = Bit(sq);
            ulong one = Sideways(b);
            ulong two = Sideways2(b);
            knightFrom[sq] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
            kingFrom[sq] = Zone(b) & ~b;
            whitePawnFrom[sq] = Sideways(b << 8);
            blackPawnFrom[sq] = Sideways(b >> 8);
        }
        for (int sq = 0; sq < 64; sq++) {
            at = FillMagic(sq, true, at);
        }
        for (int sq = 0; sq < 64; sq++) {
            at = FillMagic(sq, false, at);
        }
        for (int sq = 0; sq < 64; sq++) {
            rookOpen[sq] = RookFrom(sq, 0);
            bishopOpen[sq] = BishopFrom(sq, 0);
        }
        for (int a = 0; a < 64; a++) {
            for (int b = 0; b < 64; b++) {
                ulong ab = Bit(a) | Bit(b);
                if ((rookOpen[a] & Bit(b)) != 0) {
                    between[(a << 6) | b] = RookFrom(a, ab) & RookFrom(b, ab);
                    lineOf[(a << 6) | b] = (rookOpen[a] & rookOpen[b]) | ab;
                }
                if ((bishopOpen[a] & Bit(b)) != 0) {
                    between[(a << 6) | b] = BishopFrom(a, ab) & BishopFrom(b, ab);
                    lineOf[(a << 6) | b] = (bishopOpen[a] & bishopOpen[b]) | ab;
                }
            }
        }
        tablesBuilt = true;
    }

    // ==== 3. The position ====

    public sealed class Position
    {
        public readonly ulong[] Bb = new ulong[16];   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
        public int Side;   // the side to move
        public int EnPassant;   // the en passant square, only while a legal capture onto it exists
        public int Halfmove;   // plies since the last capture or pawn move
        public int Castling;   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
        public readonly byte[] Board = new byte[64];   // the man on each square
        public readonly byte[] RightsAt = new byte[64];   // the rights lost when a man leaves or lands on a square
        public readonly byte[] CastlingRook = new byte[4];   // the square of each right's rook
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Men(Position p, int man)
    {
        return p.Bb[man];
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Occupied(Position p)
    {
        return p.Bb[WHITE] | p.Bb[BLACK];
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int KingSquare(Position p, int colour)
    {
        return BitOperations.TrailingZeroCount(p.Bb[colour | KING]);
    }

    private static void CopyPosition(Position to, Position from)
    {
        to.Side = from.Side;
        to.EnPassant = from.EnPassant;
        to.Halfmove = from.Halfmove;
        to.Castling = from.Castling;
        for (int i = 0; i < 16; i++) {
            to.Bb[i] = from.Bb[i];
        }
        for (int i = 0; i < 64; i++) {
            to.Board[i] = from.Board[i];
        }
        for (int i = 0; i < 64; i++) {
            to.RightsAt[i] = from.RightsAt[i];
        }
        for (int i = 0; i < 4; i++) {
            to.CastlingRook[i] = from.CastlingRook[i];
        }
    }

    // ==== 4. Attacks ====

    // Does colour `by` attack sq, with the board occupied as occ?
    private static bool AttackedBy(Position p, int sq, int by, ulong occ)
    {
        ulong pawn = by == WHITE ? blackPawnFrom[sq] : whitePawnFrom[sq];
        if ((pawn & Men(p, by | PAWN)) != 0) {
            return true;
        }
        if ((knightFrom[sq] & Men(p, by | KNIGHT)) != 0) {
            return true;
        }
        if ((kingFrom[sq] & Men(p, by | KING)) != 0) {
            return true;
        }
        ulong queens = Men(p, by | QUEEN);
        ulong rooks = Men(p, by | ROOK) | queens;
        ulong bishops = Men(p, by | BISHOP) | queens;
        if ((rookOpen[sq] & rooks) != 0 && (RookFrom(sq, occ) & rooks) != 0) {
            return true;
        }
        return (bishopOpen[sq] & bishops) != 0 && (BishopFrom(sq, occ) & bishops) != 0;
    }

    // Is the side to move in check?
    private static bool InCheck(Position p)
    {
        return AttackedBy(p, KingSquare(p, p.Side), p.Side ^ WHITE, Occupied(p));
    }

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
        while (r != 0) {
            a |= RookFrom(BitOperations.TrailingZeroCount(r), occ);
            r &= r - 1;
        }
        ulong b = bb[by | BISHOP] | bb[by | QUEEN];
        while (b != 0) {
            a |= BishopFrom(BitOperations.TrailingZeroCount(b), occ);
            b &= b - 1;
        }
        return a;
    }

    // Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
    private static bool EnPassantLegal(Position p, int from, int to)
    {
        int us = p.Side;
        int them = us ^ WHITE;
        int king = KingSquare(p, us);
        ulong captured = Bit(to ^ 8);
        ulong occ = (Occupied(p) & ~Bit(from) & ~captured) | Bit(to);
        ulong pawn = us == WHITE ? whitePawnFrom[king] : blackPawnFrom[king];
        if ((pawn & Men(p, them | PAWN) & ~captured) != 0) {
            return false;
        }
        if ((knightFrom[king] & Men(p, them | KNIGHT)) != 0) {
            return false;
        }
        ulong queens = Men(p, them | QUEEN);
        if ((RookFrom(king, occ) & (Men(p, them | ROOK) | queens)) != 0) {
            return false;
        }
        return (BishopFrom(king, occ) & (Men(p, them | BISHOP) | queens)) == 0;
    }

    // Can a pawn of the side to move legally capture onto sq en passant?
    private static bool CanCaptureEnPassant(Position p, int sq)
    {
        ulong w = (p.Side == WHITE ? blackPawnFrom[sq] : whitePawnFrom[sq]) & Men(p, p.Side | PAWN);
        while (w != 0) {
            if (EnPassantLegal(p, BitOperations.TrailingZeroCount(w), sq)) {
                return true;
            }
            w &= w - 1;
        }
        return false;
    }

    // ==== 5. Legal moves ====

    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    public struct Context
    {
        public int King;
        public int Checks;
        public ulong Evade;
        public ulong Pinned;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Look(Position p, ref Context c)
    {
        int us = p.Side;
        int them = us ^ WHITE;
        int king = KingSquare(p, us);
        ulong occ = Occupied(p);
        ulong queens = Men(p, them | QUEEN);
        ulong rooks = Men(p, them | ROOK) | queens;
        ulong bishops = Men(p, them | BISHOP) | queens;
        ulong pawn = us == WHITE ? whitePawnFrom[king] : blackPawnFrom[king];
        ulong check = (knightFrom[king] & Men(p, them | KNIGHT)) | (pawn & Men(p, them | PAWN));
        ulong pinned = 0;
        ulong snipers = (rookOpen[king] & rooks) | (bishopOpen[king] & bishops);
        while (snipers != 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
            int s = BitOperations.TrailingZeroCount(snipers);
            ulong onLine = between[(king << 6) | s] & occ;
            snipers &= snipers - 1;
            if (onLine == 0) {
                check |= Bit(s);
            } else if (!Several(onLine)) {
                pinned |= onLine & Men(p, us);
            }
        }
        c.King = king;
        c.Pinned = pinned;
        c.Checks = check == 0 ? 0 : Several(check) ? 2 : 1;
        c.Evade = check == 0 ? ALL : Several(check) ? 0 : between[(king << 6) | BitOperations.TrailingZeroCount(check)] | check;
    }

    // Is the way free for the king on `king` to castle with its rook on `rook`?
    private static bool CastlingOpen(ulong occ, int king, int rook)
    {
        int rank = king & 56;
        int kingTo = rank | (rook > king ? 6 : 2);
        int rookTo = rank | (rook > king ? 5 : 3);
        ulong way = between[(king << 6) | kingTo] | between[(rook << 6) | rookTo] | Bit(kingTo) | Bit(rookTo);
        return (way & occ & ~Bit(king) & ~Bit(rook)) == 0;
    }

    // And safe? attacks: what the other side attacks, the king off the board; it gives no check.
    private static bool CastlingSafe(Position p, int king, int rook, ulong attacks)
    {
        int them = p.Side ^ WHITE;
        int rank = king & 56;
        int kingTo = rank | (rook > king ? 6 : 2);
        int rookTo = rank | (rook > king ? 5 : 3);
        if (((between[(king << 6) | kingTo] | Bit(kingTo)) & attacks) != 0) {
            return false;
        }
        // the rook may have stood in a rook's way
        ulong after = (Occupied(p) & ~Bit(king) & ~Bit(rook)) | Bit(kingTo) | Bit(rookTo);
        return (RookFrom(kingTo, after) & (Men(p, them | ROOK) | Men(p, them | QUEEN))) == 0;
    }

    // The legal targets of the king of the side to move: its steps and its castlings.
    private static ulong KingTargets(Position p, ref Context c)
    {
        int us = p.Side;
        int king = c.King;
        ulong occ = Occupied(p);
        ulong targets = kingFrom[king] & ~Men(p, us);
        ulong castles = 0;
        if (p.Castling != 0 && c.Checks == 0) {
            int first = us == WHITE ? 0 : 2;
            for (int i = first; i < first + 2; i++) {
                if (((p.Castling >> i) & 1) != 0 && CastlingOpen(occ, king, p.CastlingRook[i])) {
                    castles |= Bit(p.CastlingRook[i]);
                }
            }
        }
        if ((targets | castles) == 0) {
            return 0;
        }
        ulong attacks = AttacksOf(p.Bb, us ^ WHITE, occ & ~Bit(king));
        targets &= ~attacks;
        while (castles != 0) {
            int rook = BitOperations.TrailingZeroCount(castles);
            castles &= castles - 1;
            if (CastlingSafe(p, king, rook, attacks)) {
                targets |= Bit(rook);
            }
        }
        return targets;
    }

    // The legal targets of the man on from, a man of the side to move.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong TargetsOf(Position p, int from, ref Context c)
    {
        int kind = p.Board[from] & 7;
        int us = p.Side;
        if (kind == KING) {
            return KingTargets(p, ref c);
        }
        ulong allowed = c.Evade;
        if ((c.Pinned & Bit(from)) != 0) {
            allowed &= lineOf[(c.King << 6) | from];
        }
        if (kind == PAWN) {
            bool white = us == WHITE;
            ulong empty = ~Occupied(p);
            ulong one = Ahead(Bit(from), white) & empty;
            ulong two = Ahead(one & (white ? RANK_3 : RANK_6), white) & empty;
            ulong hits = white ? whitePawnFrom[from] : blackPawnFrom[from];
            ulong targets = (one | two | (hits & Men(p, us ^ WHITE))) & allowed;
            if (p.EnPassant != NO_SQUARE && (hits & Bit(p.EnPassant)) != 0 && EnPassantLegal(p, from, p.EnPassant)) {
                targets |= Bit(p.EnPassant);
            }
            return targets;
        }
        allowed &= ~Men(p, us);
        if (kind == KNIGHT) {
            return knightFrom[from] & allowed;
        }
        if (kind == BISHOP) {
            return BishopFrom(from, Occupied(p)) & allowed;
        }
        if (kind == ROOK) {
            return RookFrom(from, Occupied(p)) & allowed;
        }
        return (RookFrom(from, Occupied(p)) | BishopFrom(from, Occupied(p))) & allowed;
    }

    // The flags of the move from -> to of a man of this kind.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int FlagsOf(Position p, int kind, int from, int to)
    {
        if (kind == PAWN) {
            if (to == p.EnPassant) {
                return FLAG_EN_PASSANT;
            }
            if (to == from + 16 || from == to + 16) {
                return FLAG_DOUBLE;
            }
            return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
        }
        if (kind == KING && (Men(p, p.Side) & Bit(to)) != 0) {
            return FLAG_CASTLE;
        }
        return 0;
    }

    // The pawns of the side to move that no move is left to, pins and checks aside.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong StuckPawns(Position p)
    {
        if (p.EnPassant != NO_SQUARE) {
            return 0;
        }
        ulong empty = ~Occupied(p);
        ulong enemies = Men(p, p.Side ^ WHITE);
        ulong free = p.Side == WHITE ? (empty >> 8) | Sideways(enemies >> 8) : (empty << 8) | Sideways(enemies << 8);
        return Men(p, p.Side | PAWN) & ~free;
    }

    // Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
    // promotion once), and returns how many they are.
    private static int WriteMoves(Position p, Span<int> out_, int at)
    {
        Context c = new Context();
        Look(p, ref c);
        int n = at;
        ulong own = Men(p, p.Side) & ~StuckPawns(p);
        while (own != 0) {
            int from = BitOperations.TrailingZeroCount(own);
            int kind = p.Board[from] & 7;
            ulong targets = TargetsOf(p, from, ref c);
            own &= own - 1;
            while (targets != 0) {
                int to = BitOperations.TrailingZeroCount(targets);
                targets &= targets - 1;
                out_[n] = from | (to << 6) | (FlagsOf(p, kind, from, to) << 12);
                n++;
            }
        }
        return n - at;
    }

    // The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
    public static int LegalMoves(Position p, Span<int> out_)
    {
        return WriteMoves(p, out_, 0);
    }

    // How many legal moves there are, each promotion counted.
    private static int CountMoves(Position p)
    {
        Context c = new Context();
        Look(p, ref c);
        int n = 0;
        ulong own = Men(p, p.Side);
        ulong pawns = Men(p, p.Side | PAWN) & ~c.Pinned;
        if (p.EnPassant == NO_SQUARE) {   // the pawns that are not pinned, all at once
            bool white = p.Side == WHITE;
            ulong empty = ~Occupied(p);
            ulong enemies = Men(p, p.Side ^ WHITE);
            ulong last = white ? RANK_8 : RANK_1;
            ulong one = Ahead(pawns, white) & empty;
            ulong two = Ahead(one & (white ? RANK_3 : RANK_6), white) & empty & c.Evade;
            ulong up = Ahead(pawns, white);
            ulong left = (up >> 1) & ~FILE_H & enemies & c.Evade;
            ulong right = (up << 1) & ~FILE_A & enemies & c.Evade;
            one &= c.Evade;
            n = BitOperations.PopCount(one) + BitOperations.PopCount(two) + BitOperations.PopCount(left) + BitOperations.PopCount(right);
            if (((one | left | right) & last) != 0) {
                n += 3 * (BitOperations.PopCount(one & last) + BitOperations.PopCount(left & last) + BitOperations.PopCount(right & last));
            }
            own &= ~pawns;
        }
        while (own != 0) {
            int from = BitOperations.TrailingZeroCount(own);
            ulong targets = TargetsOf(p, from, ref c);
            own &= own - 1;
            n += BitOperations.PopCount(targets);
            if ((p.Board[from] & 7) == PAWN) {
                n += 3 * BitOperations.PopCount(targets & (RANK_1 | RANK_8));
            }
        }
        return n;
    }

    // How the side to move stands: PLAYING while it has a legal move.
    public const int PLAYING = 0;
    public const int STALEMATED = 1;
    public const int MATED = 2;
    private static int Standing(Position p)
    {
        Context c = new Context();
        Look(p, ref c);
        int us = p.Side;
        ulong own = Men(p, us);
        ulong occ = Occupied(p);
        if (c.Checks == 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
            ulong free = ~c.Pinned;
            ulong pawns = Men(p, us | PAWN) & free;
            if ((Ahead(pawns, us == WHITE) & ~occ) != 0) {
                return PLAYING;
            }
            ulong w = Men(p, us | KNIGHT) & free;
            while (w != 0) {
                if ((knightFrom[BitOperations.TrailingZeroCount(w)] & ~own) != 0) {
                    return PLAYING;
                }
                w &= w - 1;
            }
            w = (Men(p, us | BISHOP) | Men(p, us | QUEEN)) & free;
            while (w != 0) {
                if ((BishopFrom(BitOperations.TrailingZeroCount(w), occ) & ~own) != 0) {
                    return PLAYING;
                }
                w &= w - 1;
            }
            w = (Men(p, us | ROOK) | Men(p, us | QUEEN)) & free;
            while (w != 0) {
                if ((RookFrom(BitOperations.TrailingZeroCount(w), occ) & ~own) != 0) {
                    return PLAYING;
                }
                w &= w - 1;
            }
        }
        if (KingTargets(p, ref c) != 0) {
            return PLAYING;
        }
        if (c.Checks == 2 && p.EnPassant == NO_SQUARE) {
            return MATED;
        }
        ulong rest = own & ~StuckPawns(p) & ~Bit(c.King);
        while (rest != 0) {
            if (TargetsOf(p, BitOperations.TrailingZeroCount(rest), ref c) != 0) {
                return PLAYING;
            }
            rest &= rest - 1;
        }
        return c.Checks > 0 ? MATED : STALEMATED;
    }

    // ==== 6. Moves made and taken back ====

    // Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
    // unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static ulong Make(Position p, int move, int promotion)
    {
        int from = move & 63;
        int to = (move >> 6) & 63;
        int flags = move >> 12;
        int us = p.Side;
        int them = us ^ WHITE;
        int man = p.Board[from];
        int captured = 0;
        int castling = p.Castling;
        int halfmove = p.Halfmove;
        int enPassant = p.EnPassant;
        ulong f = Bit(from);
        ulong t = Bit(to);
        if ((flags & FLAG_CASTLE) != 0) {
            int rook = us | ROOK;
            int rank = from & 56;
            int kingTo = rank | (to > from ? 6 : 2);
            int rookTo = rank | (to > from ? 5 : 3);
            p.Bb[man] ^= f ^ Bit(kingTo);
            p.Bb[rook] ^= t ^ Bit(rookTo);
            p.Bb[us] ^= f ^ t ^ Bit(kingTo) ^ Bit(rookTo);
            p.Board[from] = 0;
            p.Board[to] = 0;
            p.Board[kingTo] = (byte)man;
            p.Board[rookTo] = (byte)rook;
            p.Halfmove = halfmove + 1;
        } else {
            captured = p.Board[to];
            if (captured != 0) {
                p.Bb[captured] ^= t;
                p.Bb[them] ^= t;
            } else if ((flags & FLAG_EN_PASSANT) != 0) {
                p.Bb[them | PAWN] ^= Bit(to ^ 8);
                p.Bb[them] ^= Bit(to ^ 8);
                p.Board[to ^ 8] = 0;
            }
            int now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man;
            p.Bb[man] ^= f;
            p.Bb[now] ^= t;
            p.Bb[us] ^= f | t;
            p.Board[from] = 0;
            p.Board[to] = (byte)now;
            p.Halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1;
        }
        if (castling != 0) {
            p.Castling = castling & ~(p.RightsAt[from] | p.RightsAt[to]);
        }
        p.Side = them;
        p.EnPassant = NO_SQUARE;
        if ((flags & FLAG_DOUBLE) != 0 && CanCaptureEnPassant(p, (from + to) >> 1)) {
            p.EnPassant = (from + to) >> 1;
        }
        return ((ulong)(uint)(move | (man << 16) | (captured << 20) | (castling << 24))) | (((ulong)(uint)(enPassant + 1)) << 28) | (((ulong)(uint)halfmove) << 35);
    }

    // Takes back a move, from what make returned.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Unmake(Position p, ulong undo)
    {
        int low = (int)(undo & 0x000000000FFFFFFFUL);
        int from = low & 63;
        int to = (low >> 6) & 63;
        int flags = (low >> 12) & 15;
        int man = (low >> 16) & 15;
        int captured = (low >> 20) & 15;
        int them = p.Side;
        int us = them ^ WHITE;
        ulong f = Bit(from);
        ulong t = Bit(to);
        if ((flags & FLAG_CASTLE) != 0) {
            int rook = us | ROOK;
            int rank = from & 56;
            int kingTo = rank | (to > from ? 6 : 2);
            int rookTo = rank | (to > from ? 5 : 3);
            p.Bb[man] ^= f ^ Bit(kingTo);
            p.Bb[rook] ^= t ^ Bit(rookTo);
            p.Bb[us] ^= f ^ t ^ Bit(kingTo) ^ Bit(rookTo);
            p.Board[kingTo] = 0;
            p.Board[rookTo] = 0;
            p.Board[from] = (byte)man;
            p.Board[to] = (byte)rook;
        } else {
            p.Bb[p.Board[to]] ^= t;
            p.Bb[man] ^= f;
            p.Bb[us] ^= f | t;
            p.Board[from] = (byte)man;
            p.Board[to] = (byte)captured;
            if (captured != 0) {
                p.Bb[captured] ^= t;
                p.Bb[them] ^= t;
            } else if ((flags & FLAG_EN_PASSANT) != 0) {
                p.Bb[them | PAWN] ^= Bit(to ^ 8);
                p.Bb[them] ^= Bit(to ^ 8);
                p.Board[to ^ 8] = (byte)(them | PAWN);
            }
        }
        p.Side = us;
        p.Castling = (low >> 24) & 15;
        p.EnPassant = ((int)((undo >> 28) & 0x7FUL)) - 1;
        p.Halfmove = (int)(undo >> 35);
    }

    // The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
    private static ulong LinesOf(Position p, int depth, Span<int> moves, int at)
    {
        if (depth == 1) {
            return (ulong)(uint)CountMoves(p);
        }
        int n = WriteMoves(p, moves, at);
        ulong lines = 0;
        for (int i = at; i < at + n; i++) {
            int choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
            for (int c = 0; c < choices; c++) {
                ulong undo = Make(p, moves[i], PROMOTIONS[c]);
                lines += LinesOf(p, depth - 1, moves, at + MAX_MOVES);
                Unmake(p, undo);
            }
        }
        return lines;
    }

    public static ulong Perft(Position p, int depth)
    {
        if (depth <= 0) {
            return 1;
        }
        int[] moves = new int[MAX_MOVES * depth];
        ulong lines = LinesOf(p, depth, moves, 0);
        return lines;
    }

    // ==== 7. The code of a position, and sets of positions ====

    // The exact code of a position, four words: three bit planes of the kinds and one of the white men.
    // The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
    // and with Black to move the last word is turned over. Equal codes are equal positions.
    public const int WORDS = 4;
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void WriteCode(Position p, Span<ulong> out_, int at)
    {
        ulong[] b = p.Bb;
        ulong pawns = b[1] | b[9];
        ulong kings = b[2] | b[10];
        ulong queens = b[3] | b[11];
        ulong knights = b[4] | b[12];
        ulong rooks = b[5] | b[13];
        ulong bishops = b[6] | b[14];
        ulong middle = kings | queens | bishops;
        ulong last = b[WHITE];
        if (p.Castling != 0) {
            for (int i = 0; i < 4; i++) {
                if (((p.Castling >> i) & 1) != 0) {
                    middle |= Bit(p.CastlingRook[i]);
                }
            }
        }
        if (p.EnPassant != NO_SQUARE) {
            last |= Bit(p.EnPassant);
        }
        out_[at] = pawns | queens | rooks;
        out_[at + 1] = middle;
        out_[at + 2] = knights | rooks | bishops;
        out_[at + 3] = p.Side == WHITE ? last : ~last;
    }

    // A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
    // a new generation. A slot is generation << 16 | tag and the four words of the code.
    public const int SLOT = 5;
    public const int FIRST_BITS = 8;
    public sealed class PositionSet
    {
        public ulong[] Slots = { };   // 1 << bits slots, with room for 1 << room
        public ulong[] Spare = { };   // the table before the last growth, for the next one
        public int Bits;
        public int Room;
        public int SpareRoom;
        public int Generation;
        public int Used;
    }

    private static void SetStart(PositionSet s)
    {
        s.Bits = FIRST_BITS;
        s.Room = FIRST_BITS;
        s.Generation = 1;
        s.Used = 0;
        s.SpareRoom = 0;
        s.Slots = new ulong[SLOT << FIRST_BITS];
        s.Spare = new ulong[SLOT];
    }

    private static void SetClear(PositionSet s)
    {
        while (s.Bits > FIRST_BITS && 40 * s.Used < (7 << s.Bits)) {
            s.Bits--;   // as large as the last search needed
        }
        if (s.Generation > 2147483392) {
            s.Generation = 0;
            for (int i = 0; i < (SLOT << s.Room); i++) {
                s.Slots[i] = 0;
            }
            for (int i = 0; i < (SLOT << s.SpareRoom); i++) {
                s.Spare[i] = 0;
            }
        }
        s.Generation++;
        s.Used = 0;
    }

    // Where in a table of 1 << bits slots the search for a code begins.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int CodeHash(ulong a, ulong b, ulong c, ulong d, int bits)
    {
        ulong mixed = a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16));
        return (int)((mixed * 0x9E3779B97F4A7C15UL) >> (64 - bits));
    }

    // The slot of the code k[at..]: its own, or the free one where it goes.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int SetFind(PositionSet s, Span<ulong> k, int at)
    {
        ulong a = k[at];
        ulong b = k[at + 1];
        ulong c = k[at + 2];
        ulong d = k[at + 3];
        int slot = CodeHash(a, b, c, d, s.Bits);
        int last = (1 << s.Bits) - 1;
        int i = SLOT * slot;
        while (((int)(s.Slots[i] >> 16)) == s.Generation && (s.Slots[i + 1] != a || s.Slots[i + 2] != b || s.Slots[i + 3] != c || s.Slots[i + 4] != d)) {
            slot = (slot + 1) & last;
            i = SLOT * slot;
        }
        return i;
    }

    // Twice the slots: the positions move into the other table, under a new generation.
    private static void SetGrow(PositionSet s)
    {
        ulong[] old = s.Slots;
        int size = 1 << s.Bits;
        int before = s.Generation;
        int room = s.Room;
        s.Bits++;
        if (s.SpareRoom < s.Bits) {
            s.Spare = new ulong[SLOT << s.Bits];
            s.SpareRoom = s.Bits;
        }
        s.Slots = s.Spare;
        s.Room = s.SpareRoom;
        s.Spare = old;
        s.SpareRoom = room;
        s.Generation++;
        for (int i = 0; i < SLOT * size; i += 5) {
            if (((int)(old[i] >> 16)) != before) {
                continue;
            }
            int to = SetFind(s, old, i + 1);
            s.Slots[to] = (((ulong)(uint)s.Generation) << 16) | (old[i] & 0x000000000000FFFFUL);
            for (int j = 1; j < SLOT; j++) {
                s.Slots[to + j] = old[i + j];
            }
        }
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool SetHas(PositionSet s, Span<ulong> k, int at)
    {
        return ((int)(s.Slots[SetFind(s, k, at)] >> 16)) == s.Generation;
    }

    // The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int SetPut(PositionSet s, Span<ulong> k, int at, int tag)
    {
        int i = SetFind(s, k, at);
        if (((int)(s.Slots[i] >> 16)) == s.Generation) {
            return (int)(s.Slots[i] & 0x000000000000FFFFUL);
        }
        s.Slots[i] = (((ulong)(uint)s.Generation) << 16) | ((ulong)(uint)tag);
        for (int j = 0; j < WORDS; j++) {
            s.Slots[i + 1 + j] = k[at + j];
        }
        s.Used++;
        if (10 * s.Used > (7 << s.Bits)) {
            SetGrow(s);
        }
        return -1;
    }

    // A new tag for a code of the set.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void SetTag(PositionSet s, Span<ulong> k, int at, int tag)
    {
        int i = SetFind(s, k, at);
        s.Slots[i] = (((ulong)(uint)s.Generation) << 16) | ((ulong)(uint)tag);
    }

    // ==== 8. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    public const int ASK_WHITE = 1;
    public const int ASK_BLACK = 2;
    public const int ASK_BOTH = 3;
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int AskBit(int colour)
    {
        return colour == WHITE ? ASK_WHITE : ASK_BLACK;
    }

    // The material test: has the mater of `flagged` too little material to mate at all?
    private static bool MaterialTest(Position p, int flagged)
    {
        int mater = flagged ^ WHITE;
        if ((Men(p, mater | ROOK) | Men(p, mater | QUEEN)) != 0) {
            return false;
        }
        ulong knights = Men(p, mater | KNIGHT);
        ulong bishops = Men(p, mater | BISHOP);
        if ((knights | bishops) == 0) {
            return Men(p, mater | PAWN) == 0;
        }
        if ((Men(p, WHITE | PAWN) | Men(p, BLACK | PAWN)) != 0) {
            return false;
        }
        ulong ownKnights = Men(p, flagged | KNIGHT);
        ulong ownBishops = Men(p, flagged | BISHOP);
        if (knights != 0) {
            return bishops == 0 && !Several(knights) && (ownKnights | ownBishops | Men(p, flagged | ROOK)) == 0;
        }
        bool dark = (bishops & DARK_SQUARES) != 0;
        bool light = (bishops & ~DARK_SQUARES) != 0;
        if (dark && light) {
            return false;
        }
        return (ownKnights | (ownBishops & (dark ? ~DARK_SQUARES : DARK_SQUARES))) == 0;
    }

    // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
    // bitboards, the side to move and the en passant square; it plays no move.

    // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
    // squares where its king's second flight rule does not count (its twin bishops may stand there).
    public struct Census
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
    public struct Reach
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
    public const int MAX_PAIRS = 3;

    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public struct Family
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
    public struct Boxes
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

    private static int LockTest(Position p, int ask)
    {
        return p.EnPassant != NO_SQUARE ? 0 : LockBoard(p.Bb, p.Side, p.Castling, ask);
    }

    // Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
    // detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
    public const int TEST_MATERIAL = 1;
    public const int TEST_LOCK = 2;
    public const int TEST_BOTH = 3;

    // Of the sides in ask, those the static tests in `tests` prove.
    private static int StaticTests(Position p, int ask, int tests)
    {
        int proven = 0;
        if ((tests & TEST_MATERIAL) != 0) {
            if ((ask & ASK_WHITE) != 0 && MaterialTest(p, WHITE)) {
                proven |= ASK_WHITE;
            }
            if ((ask & ASK_BLACK) != 0 && MaterialTest(p, BLACK)) {
                proven |= ASK_BLACK;
            }
        }
        if ((tests & TEST_LOCK) != 0 && (ask & ~proven) != 0) {
            proven |= LockTest(p, ask & ~proven);
        }
        return proven;
    }

    // Is the side to move in a pawn's check?
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool PawnCheck(Position p)
    {
        return (PawnHits(Men(p, p.Side | KING), p.Side == WHITE) & Men(p, (p.Side ^ WHITE) | PAWN)) != 0;
    }

    // ==== 9. The stuck mater and the stalemated side, move by move ====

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

    // The stuck mater, for the side to move.
    private static bool StuckMater(Position p, int flagged)
    {
        return p.Side == flagged && EveryMoveSticks(p.Bb, flagged, p.Castling, p.EnPassant, false, true);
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

    private static bool StalematedSide(Position p, int flagged)
    {
        return p.EnPassant == NO_SQUARE && StalematedOn(p.Bb, p.Side, p.Castling, flagged);
    }

    // Of the sides in ask not yet in proven, those it proves, with proven.
    private static int StalematedSides(Position p, int ask, int proven)
    {
        int open = ask & ~proven;
        if ((open & ASK_WHITE) != 0 && StalematedSide(p, WHITE)) {
            proven |= ASK_WHITE;
        }
        if ((open & ASK_BLACK) != 0 && StalematedSide(p, BLACK)) {
            proven |= ASK_BLACK;
        }
        return proven;
    }

    // ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

    // Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
    // men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
    // (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
    // as if only the pawns stood on the board, and the king asked about helps.
    public const int MAX_LEFT = 40;
    public const int LEVELS = 21;
    public const int FAR = 63;
    public const int EXACT_MEN = 4;
    public const int MAX_PLACES = 8192;

    // The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
    // on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
    public const int MATER_KING = 7;
    public const int OTHER_KING = 0;

    // The region of one pawn structure and one mater.
    public sealed class Region
    {
        public bool Started;
        public ulong Wp;   // the pawns
        public ulong Bp;
        public int Mater;   // helpers: how many men besides the king the side asked about has
        public int Helpers;
        public ulong Kings;   // where the king asked about may stand
        public int Depth;   // the tables go this many moves deep
        public int Stamp;   // what is stamped lower belongs to a region before this one
        public int[] Made = { };   // [index * 64 + square]: the stamp of the man's rows of tables
        public ulong[] Reach = { };   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
        public ulong[] Hits = { };   // and what it may then attack
        public ulong[] Attack = { };   // [index * 64 + square]: what it attacks from there
        public byte[] Moves = { };   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
        public byte[] Slot = { };   // [k * 64 + square]: the square's number in the net on k
        public byte[] Flight = { };   // [k * 9 + number]: the other way round
        public ulong[] Net = { };   // [k]: the squares of the net on k
        public int[] Whole = { };   // [k]: the mask of them all
        // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
        public int[] FrontAt = { };
        // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
        public int[] Fronts = { };
        public int FirstFront;
        public int FrontsUsed;
        public int FrontsSize;
        // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
        public ulong[] Places = { };
        public int[] PlaceSlots = { };   // their hash table: firstPlace + number, or less for a free slot
        public int FirstPlace;
        public int PlacesUsed;
        public int PlacesSize;
        public int[] GapAt = { };   // [placement * 64 + k]: where in gaps the list for a mate on k begins
        // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
        public int[] Gaps = { };
        public int GapsUsed;
        public int GapsSize;
    }

    public const int PLACE = 5;
    private static void RegionStart(Region r)
    {
        r.Started = true;
        r.Mater = -1;
        r.Stamp = 0;
        r.Made = new int[512];
        r.Reach = new ulong[512 * LEVELS];
        r.Hits = new ulong[512 * LEVELS];
        r.Attack = new ulong[512];
        r.Moves = new byte[512 * 64];
        r.Slot = new byte[4096];
        r.Flight = new byte[64 * 9];
        r.Net = new ulong[64];
        r.Whole = new int[64];
        r.FrontAt = new int[512 * 64];
        r.FrontsUsed = 1;
        r.FrontsSize = 4096;
        r.Fronts = new int[r.FrontsSize];
        r.FirstPlace = 1;
        r.PlacesUsed = 0;
        r.PlacesSize = 256;
        r.Places = new ulong[PLACE * r.PlacesSize];
        r.PlaceSlots = new int[2 * r.PlacesSize];
        r.GapAt = new int[64 * r.PlacesSize];
        r.GapsSize = 4096;
        r.Gaps = new int[r.GapsSize];
    }

    private static void ForgetPlaces(Region r)
    {
        r.FirstPlace += r.PlacesUsed;
        r.PlacesUsed = 0;
        r.GapsUsed = 0;
        if (r.FirstPlace < 1073741824) {
            return;
        }
        r.FirstPlace = 1;
        for (int i = 0; i < 2 * r.PlacesSize; i++) {
            r.PlaceSlots[i] = 0;
        }
    }

    // The region of the pawns wp and bp, with nothing in its tables yet.
    private static void RegionOpen(Region r, ulong wp, ulong bp, int mater, int helpers, int depth)
    {
        ulong materHits = mater == WHITE ? PawnHits(wp, true) : PawnHits(bp, false);
        ulong own = mater == WHITE ? bp : wp;
        r.Wp = wp;
        r.Bp = bp;
        r.Mater = mater;
        r.Helpers = helpers;
        r.Depth = depth;
        r.Kings = ~(wp | bp | materHits);
        r.Stamp++;
        if (r.FrontsUsed > 1000000) {
            for (int i = 0; i < 512 * 64; i++) {
                r.FrontAt[i] = 0;
            }
            r.FrontsUsed = 1;
        }
        r.FirstFront = r.FrontsUsed;
        ulong rest = r.Kings;
        while (rest != 0) {
            int k = BitOperations.TrailingZeroCount(rest);
            int n = 1;
            ulong flights = kingFrom[k] & ~own & ~materHits;
            rest &= rest - 1;
            r.Net[k] = flights | Bit(k);
            r.Slot[k * 64 + k] = 0;
            r.Flight[k * 9] = (byte)k;
            while (flights != 0) {
                int sq = BitOperations.TrailingZeroCount(flights);
                flights &= flights - 1;
                r.Slot[k * 64 + sq] = (byte)n;
                r.Flight[k * 9 + n] = (byte)sq;
                n++;
            }
            r.Whole[k] = (1 << n) - 1;
        }
        for (int sq = 0; sq < 64; sq++) {   // what each man attacks, the pawns alone on the board
            ulong rook = RookFrom(sq, wp | bp);
            ulong bishop = BishopFrom(sq, wp | bp);
            r.Attack[OTHER_KING * 64 + sq] = kingFrom[sq];
            r.Attack[MATER_KING * 64 + sq] = kingFrom[sq];
            r.Attack[KNIGHT * 64 + sq] = knightFrom[sq];
            r.Attack[BISHOP * 64 + sq] = bishop;
            r.Attack[ROOK * 64 + sq] = rook;
            r.Attack[QUEEN * 64 + sq] = rook | bishop;
        }
        ForgetPlaces(r);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool RowsMade(Region r, int row)
    {
        return r.Made[row] == r.Stamp;
    }

    // The rows of the tables for one man (index, on sq): the walk from its square, move by move.
    private static void MakeRows(Region r, int index, int sq)
    {
        int from = index * 64 + sq;
        ulong open = ~(r.Wp | r.Bp);
        ulong seen = Bit(sq);
        ulong hits = r.Attack[from];
        r.Made[from] = r.Stamp;
        if (index == MATER_KING || index == OTHER_KING) {   // a king never steps where a pawn attacks
            bool white = (index == MATER_KING) == (r.Mater == WHITE);
            open &= ~(white ? PawnHits(r.Bp, false) : PawnHits(r.Wp, true));
        }
        for (int to = 0; to < 64; to++) {
            r.Moves[from * 64 + to] = FAR;
        }
        r.Moves[from * 64 + sq] = 0;
        r.Reach[from * LEVELS] = seen;
        r.Hits[from * LEVELS] = hits;
        for (int m = 1; m <= r.Depth; m++) {
            ulong fresh = hits & open & ~seen;
            seen |= fresh;
            while (fresh != 0) {
                int to = BitOperations.TrailingZeroCount(fresh);
                fresh &= fresh - 1;
                hits |= r.Attack[index * 64 + to];
                r.Moves[from * 64 + to] = (byte)m;
            }
            r.Reach[from * LEVELS + m] = seen;
            r.Hits[from * LEVELS + m] = hits;
        }
    }

    // The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
    private static int MakeFront(Region r, int index, int sq, int k)
    {
        if (r.FrontsUsed + 600 > r.FrontsSize) {
            Array.Resize(ref r.Fronts, 2 * r.FrontsSize);
            r.FrontsSize *= 2;
        }
        int at = r.FrontsUsed;
        int end = at + 1;
        int all = 0;
        int from = (index * 64 + sq) * LEVELS;
        // a man never stands on k, and the mater's king neither gives the check nor stands next to k
        ulong net = index == MATER_KING ? r.Net[k] & ~Bit(k) : r.Net[k];
        ulong before = 0;
        ulong useful = 0;   // the squares it covers something from
        ulong rest = net;
        while (rest != 0) {
            useful |= r.Attack[index * 64 + BitOperations.TrailingZeroCount(rest)];
            rest &= rest - 1;
        }
        useful &= index == MATER_KING ? ~kingFrom[k] & ~Bit(k) : ~Bit(k);
        for (int m = 0; m <= r.Depth; m++) {
            ulong squares = r.Reach[from + m] & ~before & useful;
            before = r.Reach[from + m];
            while (squares != 0) {
                ulong w = r.Attack[index * 64 + BitOperations.TrailingZeroCount(squares)] & net;
                int mask = 0;
                squares &= squares - 1;
                while (w != 0) {
                    mask |= 1 << r.Slot[k * 64 + BitOperations.TrailingZeroCount(w)];
                    w &= w - 1;
                }
                bool useless = false;
                for (int i = at + 1; i < end; i++) {
                    if ((r.Fronts[i] & mask) == mask) {
                        useless = true;
                    }
                }
                if (useless) {
                    continue;
                }
                int kept = at + 1;   // drop the ways of the same cost that cover less
                for (int i = at + 1; i < end; i++) {
                    int way = r.Fronts[i];
                    if ((way >> 9) == m && (way & 511 & ~mask) == 0) {
                        continue;
                    }
                    r.Fronts[kept] = way;
                    kept++;
                }
                r.Fronts[kept] = (m << 9) | mask;
                end = kept + 1;
                all |= mask;
            }
        }
        r.Fronts[at] = all;
        r.Fronts[end] = -1;
        r.FrontsUsed = end + 1;
        r.FrontAt[(index * 64 + sq) * 64 + k] = at;
        return at;
    }

    // The searches under a move rule (section 11 has the others): one region at a time.
    public sealed class Clock
    {
        public readonly Region[] Regions = { new Region(), new Region() };   // the last region of each mater: 0 Black, 1 White
        public Region Region = null!;
        public readonly int[] MaterIndex = new int[16];   // the men on the board now, but the pawns
        public readonly int[] MaterSquare = new int[16];
        public int MaterMen;
        public readonly int[] HelperIndex = new int[16];
        public readonly int[] HelperSquare = new int[16];
        public int Helpers;
        public int King;
        // by colour: where its pawns can step, what they attack, the pawns worth taking
        public readonly ulong[] Pushes = new ulong[2];
        public readonly ulong[] PawnsHit = new ulong[2];
        public readonly ulong[] Prey = new ulong[2];
        public readonly bool[] PawnTakes = new bool[2];   // can one of its pawns take a pawn; is a man worth taking
        public readonly bool[] Victim = new bool[16];
        public readonly int[] Found = new int[256];   // the list being made; no way of this many moves or more can add to it
        public int FoundCount;
        public int Limit;
        public readonly int[] Front = new int[16];   // the men's fronts, and all that the men from each on can cover
        public readonly int[] Beyond = new int[17];
    }

    // Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
    private static void AddGap(Clock c, int cost, int open)
    {
        int n = 0;
        for (int i = 0; i < c.FoundCount; i++) {
            if ((c.Found[i] >> 9) <= cost && (c.Found[i] & 511 & ~open) == 0) {
                return;
            }
        }
        for (int i = 0; i < c.FoundCount; i++) {
            int gap = c.Found[i];
            if ((gap >> 9) >= cost && (open & ~gap) == 0) {
                continue;
            }
            c.Found[n] = gap;
            n++;
        }
        c.Found[n] = (cost << 9) | open;
        c.FoundCount = n + 1;
        if (open == 0) {
            c.Limit = cost;
        }
    }

    // Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool MayLeave(Clock c, int open)
    {
        return (open & 1) == 0 && bitsIn[open] <= c.Helpers;
    }

    // Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
    private static void CoverNet(Clock c, int whole, int j, int cost, int covered)
    {
        int[] fronts = c.Region.Fronts;
        int best = whole & ~(covered | c.Beyond[j]);
        int i = c.Front[j] + 1;
        if (!MayLeave(c, best)) {
            return;
        }
        for (int f = 0; f < c.FoundCount; f++) {
            if ((c.Found[f] >> 9) <= cost && (c.Found[f] & 511 & ~best) == 0) {
                return;
            }
        }
        if (j == c.MaterMen - 1) {
            if (MayLeave(c, whole & ~covered)) {
                AddGap(c, cost, whole & ~covered);
            }
            while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.Limit) {
                int open = whole & ~(covered | fronts[i]);
                if (MayLeave(c, open)) {
                    AddGap(c, cost + (fronts[i] >> 9), open);
                }
                i++;
            }
            return;
        }
        CoverNet(c, whole, j + 1, cost, covered);
        while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.Limit) {
            CoverNet(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511));
            i++;
        }
    }

    // Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
    private static bool MakeGaps(Clock c, int place, int k)
    {
        Region r = c.Region;
        int whole = r.Whole[k];
        c.FoundCount = 0;
        c.Limit = r.Depth + 1;
        c.Beyond[c.MaterMen] = 0;
        for (int j = c.MaterMen - 1; j >= 0; j--) {
            int at = r.FrontAt[(c.MaterIndex[j] * 64 + c.MaterSquare[j]) * 64 + k];
            if (at < r.FirstFront) {
                at = MakeFront(r, c.MaterIndex[j], c.MaterSquare[j], k);
            }
            c.Front[j] = at;
            c.Beyond[j] = c.Beyond[j + 1] | r.Fronts[at];
        }
        if (c.MaterMen <= EXACT_MEN) {
            CoverNet(c, whole, 0, 0, 0);
        } else {
            for (int m = 0; m <= r.Depth; m++) {
                int open = whole;
                for (int j = 0; j < c.MaterMen; j++) {
                    int i = c.Front[j] + 1;
                    while (r.Fronts[i] >= 0 && (r.Fronts[i] >> 9) <= m) {
                        open &= ~r.Fronts[i];
                        i++;
                    }
                }
                if (MayLeave(c, open)) {
                    AddGap(c, m, open);
                }
            }
        }
        if (c.FoundCount == 0) {
            return false;
        }
        if (r.GapsUsed + 257 > r.GapsSize) {
            Array.Resize(ref r.Gaps, 2 * r.GapsSize);
            r.GapsSize *= 2;
        }
        r.GapAt[place * 64 + k] = r.GapsUsed;
        for (int i = 0; i < c.FoundCount; i++) {   // the cheapest first
            int gap = c.Found[i];
            int j = r.GapsUsed + i;
            while (j > r.GapsUsed && r.Gaps[j - 1] > gap) {
                r.Gaps[j] = r.Gaps[j - 1];
                j--;
            }
            r.Gaps[j] = gap;
        }
        r.GapsUsed += c.FoundCount;
        r.Gaps[r.GapsUsed] = -1;
        r.GapsUsed++;
        return true;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int PlaceHash(ulong a, ulong b, ulong c)
    {
        return (int)(((a ^ ((b << 21) | (b >> 43)) ^ ((c << 42) | (c >> 22))) * 0x9E3779B97F4A7C15UL) >> 33);
    }

    // The number of the placement of the mater's men.
    private static int FindPlace(Region r, ulong a, ulong b, ulong c)
    {
        int last = 2 * r.PlacesSize - 1;
        int slot = PlaceHash(a, b, c) & last;
        while (r.PlaceSlots[slot] >= r.FirstPlace) {
            int number = r.PlaceSlots[slot] - r.FirstPlace;
            int i = PLACE * number;
            if (r.Places[i] == a && r.Places[i + 1] == b && r.Places[i + 2] == c) {
                return number;
            }
            slot = (slot + 1) & last;
        }
        if (r.PlacesUsed == r.PlacesSize) {
            if (r.PlacesSize == MAX_PLACES) {
                ForgetPlaces(r);
            } else {
                int size = r.PlacesSize;
                r.PlacesSize = 2 * size;
                Array.Resize(ref r.Places, 2 * PLACE * size);
                Array.Resize(ref r.GapAt, 128 * size);
                r.PlaceSlots = new int[4 * size];
                last = 4 * size - 1;
                for (int i = 0; i < size; i++) {
                    ulong x = r.Places[PLACE * i];
                    ulong y = r.Places[PLACE * i + 1];
                    ulong z = r.Places[PLACE * i + 2];
                    slot = PlaceHash(x, y, z) & last;
                    while (r.PlaceSlots[slot] != 0) {
                        slot = (slot + 1) & last;
                    }
                    r.PlaceSlots[slot] = r.FirstPlace + i;
                }
            }
            return FindPlace(r, a, b, c);
        }
        int place = r.PlacesUsed;
        int at = PLACE * place;
        r.Places[at] = a;
        r.Places[at + 1] = b;
        r.Places[at + 2] = c;
        r.Places[at + 3] = 0;
        r.Places[at + 4] = 0;
        r.PlaceSlots[slot] = r.FirstPlace + place;
        r.PlacesUsed++;
        return place;
    }

    // Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
    private static bool HelpersStand(Clock c, int k, int open, int used, int moves)
    {
        if (open == 0) {
            return true;
        }
        Region r = c.Region;
        int number = BitOperations.TrailingZeroCount((ulong)(uint)open);
        int sq = r.Flight[k * 9 + number];
        for (int j = 0; j < c.Helpers; j++) {
            int need = r.Moves[(c.HelperIndex[j] * 64 + c.HelperSquare[j]) * 64 + sq];
            if (((used >> j) & 1) == 0 && need <= moves && HelpersStand(c, k, open & (open - 1), used | (1 << j), moves - need)) {
                return true;
            }
        }
        return false;
    }

    // Can the side asked about be mated within `left` plies?
    private static bool MateInTime(Clock c, Position p, int left)
    {
        Region r = c.Region;
        bool materMoves = p.Side == r.Mater;
        int most = materMoves ? (left + 1) >> 1 : left >> 1;   // the moves each side has
        int own = materMoves ? most - 1 : most;
        if (most < 1) {
            return false;
        }
        ulong checks = 0;   // the squares some man may attack by then: any but the king, any
        ulong covered = 0;
        for (int j = 0; j < c.MaterMen; j++) {
            ulong hits = r.Hits[(c.MaterIndex[j] * 64 + c.MaterSquare[j]) * LEVELS + most];
            if (c.MaterIndex[j] != MATER_KING) {
                checks |= hits;
            }
            covered |= hits;
        }
        ulong squares = r.Reach[c.King * LEVELS + own] & r.Kings & checks;
        if (squares == 0) {
            return false;
        }
        ulong[] b = p.Bb;
        int m = r.Mater;
        ulong queens = b[m | QUEEN];
        ulong rooks = b[m | ROOK];
        ulong bishops = b[m | BISHOP];
        ulong knights = b[m | KNIGHT];
        ulong king = b[m | KING];
        int place = FindPlace(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king);
        int at = PLACE * place;
        squares &= ~r.Places[at + 4];
        while (squares != 0) {
            int k = BitOperations.TrailingZeroCount(squares);
            ulong open = r.Net[k] & ~covered;
            squares &= squares - 1;
            if (open != 0 && (c.Helpers == 0 || (Several(open) && BitOperations.PopCount(open) > c.Helpers))) {
                continue;
            }
            if ((r.Places[at + 3] & Bit(k)) == 0) {
                r.Places[at + 3] |= Bit(k);
                if (!MakeGaps(c, place, k)) {
                    r.Places[at + 4] |= Bit(k);
                }
            }
            if ((r.Places[at + 4] & Bit(k)) != 0) {
                continue;
            }
            int i = r.GapAt[place * 64 + k];
            int spare = own - r.Moves[c.King * 64 + k];
            while (r.Gaps[i] >= 0 && (r.Gaps[i] >> 9) <= most) {
                if (HelpersStand(c, k, r.Gaps[i] & 511, 0, spare)) {
                    return true;
                }
                i++;
            }
        }
        return false;
    }

    // Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
    private static bool ExitInTime(Clock c, Position p, int left)
    {
        Region r = c.Region;
        int us = p.Side >> 3;
        if (p.EnPassant != NO_SQUARE) {
            return true;
        }
        if (left >= 2 && ((c.Pushes[0] | c.Pushes[1]) != 0 || c.PawnTakes[0] || c.PawnTakes[1])) {
            return true;
        }
        if ((c.Pushes[us] & ~Occupied(p)) != 0 || c.PawnTakes[us]) {
            return true;
        }
        for (int by = 0; by < 2; by++) {
            // the moves of the side that takes, and those of the other one before the last of them
            int most = by == us ? (left + 1) >> 1 : left >> 1;
            int other = by == us ? most - 1 : most;
            if (most < 1) {
                continue;
            }
            bool mater = (by << 3) == r.Mater;
            ulong met = 0;   // where a man worth taking may stand by then
            int menTaken = mater ? c.Helpers : c.MaterMen;
            int menTaking = mater ? c.MaterMen : c.Helpers;
            for (int j = 0; j < menTaken; j++) {
                int index = mater ? c.HelperIndex[j] : c.MaterIndex[j];
                int sq = mater ? c.HelperSquare[j] : c.MaterSquare[j];
                if (index != MATER_KING && c.Victim[(by == 0 ? WHITE : BLACK) | index]) {
                    met |= r.Reach[(index * 64 + sq) * LEVELS + other];
                }
            }
            if ((met & c.PawnsHit[by]) != 0) {
                return true;
            }
            for (int j = 0; j < menTaking; j++) {
                int index = mater ? c.MaterIndex[j] : c.HelperIndex[j];
                int sq = mater ? c.MaterSquare[j] : c.HelperSquare[j];
                int row = index * 64 + sq;
                if ((r.Reach[row * LEVELS + most] & met & ~Bit(sq)) != 0 || (r.Hits[row * LEVELS + most - 1] & c.Prey[by]) != 0) {
                    return true;
                }
            }
            if (!mater) {
                if ((r.Reach[c.King * LEVELS + most] & met & ~Bit(c.King)) != 0 || (r.Hits[c.King * LEVELS + most - 1] & c.Prey[by]) != 0) {
                    return true;
                }
            }
        }
        return false;
    }

    // Can a mate or an exit still come in the `left` plies before the rule ends the game?
    private static bool InTime(Clock c, Position p, int left)
    {
        Region r = c.Region;
        ulong mater = Men(p, r.Mater) & ~Men(p, r.Mater | PAWN);
        ulong others = Men(p, r.Mater ^ WHITE) & ~Men(p, (r.Mater ^ WHITE) | PAWN);
        c.MaterMen = 0;
        while (mater != 0) {
            int sq = BitOperations.TrailingZeroCount(mater);
            int kind = p.Board[sq] & 7;
            mater &= mater - 1;
            if (kind == KING) {
                kind = MATER_KING;
            }
            if (!RowsMade(r, kind * 64 + sq)) {
                MakeRows(r, kind, sq);
            }
            c.MaterIndex[c.MaterMen] = kind;
            c.MaterSquare[c.MaterMen] = sq;
            c.MaterMen++;
        }
        c.Helpers = 0;
        while (others != 0) {
            int sq = BitOperations.TrailingZeroCount(others);
            int kind = p.Board[sq] & 7;
            others &= others - 1;
            if (kind == KING) {
                kind = OTHER_KING;
            }
            if (!RowsMade(r, kind * 64 + sq)) {
                MakeRows(r, kind, sq);
            }
            if (kind == OTHER_KING) {
                c.King = sq;
                continue;
            }
            c.HelperIndex[c.Helpers] = kind;
            c.HelperSquare[c.Helpers] = sq;
            c.Helpers++;
        }
        return ExitInTime(c, p, left) || MateInTime(c, p, left);
    }

    // Does taking this man leave the mater without the material to mate?
    private static bool DeadWithout(Position p, int mater, int man)
    {
        int q = BitOperations.PopCount(Men(p, mater | QUEEN));
        int r = BitOperations.PopCount(Men(p, mater | ROOK));
        int b = BitOperations.PopCount(Men(p, mater | BISHOP));
        int n = BitOperations.PopCount(Men(p, mater | KNIGHT));
        int pawns = BitOperations.PopCount(Men(p, mater | PAWN));
        int others = BitOperations.PopCount(Men(p, mater ^ WHITE)) - 1;
        if ((man & WHITE) != mater) {
            others--;
        } else if ((man & 7) == PAWN) {
            pawns--;
        } else if ((man & 7) == KNIGHT) {
            n--;
        } else if ((man & 7) == BISHOP) {
            b--;
        } else if ((man & 7) == ROOK) {
            r--;
        } else {
            q--;
        }
        if (q + r + b + n + pawns == 0) {
            return true;
        }
        return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0;
    }

    // Gets the clock ready for a search from p.
    private static void ClockOpen(Clock c, Position p, int mater, int left)
    {
        ulong wp = Men(p, WHITE | PAWN);
        ulong bp = Men(p, BLACK | PAWN);
        ulong pawns = wp | bp;
        int other = mater ^ WHITE;
        int helpers = BitOperations.PopCount(Men(p, other) & ~Men(p, other | PAWN)) - 1;
        int depth = (left + 1) >> 1;
        Region r = c.Regions[mater >> 3];
        if (!r.Started) {
            RegionStart(r);
        }
        c.Region = r;
        if (r.Mater != mater || r.Wp != wp || r.Bp != bp || r.Depth < depth) {
            RegionOpen(r, wp, bp, mater, helpers, depth);
        } else if (r.Helpers != helpers) {
            r.Helpers = helpers;
            ForgetPlaces(r);
        }
        for (int i = 0; i < 2; i++) {
            bool white = i == 1;
            ulong own = white ? wp : bp;
            ulong enemies = white ? bp : wp;
            int enemyPawn = white ? BLACK | PAWN : WHITE | PAWN;
            bool worth = enemies != 0 && !DeadWithout(p, mater, enemyPawn);
            c.Pushes[i] = Ahead(own, white) & ~pawns;
            c.PawnsHit[i] = PawnHits(own, white);
            c.Prey[i] = worth ? enemies : 0;
            c.PawnTakes[i] = (c.PawnsHit[i] & c.Prey[i]) != 0;
            for (int kind = QUEEN; kind <= BISHOP; kind++) {
                int man = (i << 3) | kind;
                c.Victim[man] = Men(p, man) != 0 && !DeadWithout(p, mater, man);
            }
        }
    }

    // ==== 11. The searches ====

    // The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
    // to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
    // met before, and where the static tests prove the side.
    public const int DOMINO_PLIES = 3;
    public const int DOMINO_MOVES = 10;
    public const int DEEP_PLIES = 9;
    public const int DEEP_MOVES = 5000;
    public const int RULE_MOVES = 200000;
    public const int MAX_DEPTH = 48;

    // What a proof rests on, or why there is none.
    public const int MATERIAL = 0;
    public const int LOCK = 1;
    public const int DOMINO = 2;
    public const int STUCK = 3;
    public const int DEEP = 4;
    public const int RULES = 5;
    public const int MATE = 6;
    public const int HORIZON = 7;
    public const int BUDGET = 8;
    public const int NOTHING = 9;
    public static readonly string[] REASON_NAMES =
    {
        "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
    };

    // The memory of the searches; one is enough for any number of them, one after another.
    public sealed class Search
    {
        public readonly Position Position = new Position();
        public readonly ulong[] Code = new ulong[4];   // of the position a search stands at
        public readonly PositionSet Seen = new PositionSet();
        public int Flagged;   // one side: the search's budget left and why it failed
        public int Budget;
        public int Failure;
        public readonly int[] Budgets = new int[2];   // both sides at once: the same for each, and the sides whose search failed
        public readonly int[] Failures = new int[2];
        public int Dead;
        public readonly PositionSet Drawn = new PositionSet();   // the positions where the repetition rule ends the game
        public bool UseDrawn;   // are there any; does the search running now stop at them
        public bool HeedDrawn;
        public readonly Clock Clock = new Clock();
        public readonly Position RulePosition = new Position();   // the search under a move rule
        public readonly PositionSet RuleSeen = new PositionSet();   // positions met, with their clocks; exits proven
        public readonly PositionSet RuleDead = new PositionSet();
        public readonly ulong[] RuleTargets = new ulong[768];
        public readonly int[] RuleFrom = new int[768];
        public int RuleFlagged;
        public int RuleBudget;
        public int RuleFailure;
        public int MoveRule;
        public bool Bounded;   // no castling rights left
        public int Moves;   // the moves played for the last answer
    }

    // The static tests that a move can change, asked after it while no en passant square stands.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int TestsAfter(Position p, bool checked_, int kind, int to, int flags)
    {
        bool capture = (p.Board[to] != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0;
        int tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0;
        if (capture || kind == PAWN || p.EnPassant != NO_SQUARE || checked_) {
            tests |= TEST_LOCK;
        }
        return tests;
    }

    private static bool Fails(Search s, int why)
    {
        s.Failure = why;
        return false;
    }

    private static bool Domino(Search s, int depth, int tests)
    {
        Position p = s.Position;
        WriteCode(p, s.Code, 0);
        if (s.HeedDrawn && SetHas(s.Drawn, s.Code, 0)) {
            return true;   // the repetition rule ends the game
        }
        if (SetPut(s.Seen, s.Code, 0, 0) >= 0) {
            return true;   // met before: looked at there
        }
        if (tests != 0 && StaticTests(p, AskBit(s.Flagged), tests) != 0) {
            return true;
        }
        if (depth == 0) {
            int stands = Standing(p);
            if (stands == PLAYING) {
                return Fails(s, HORIZON);
            }
            return stands == MATED && p.Side == s.Flagged ? Fails(s, MATE) : true;
        }
        Context c = new Context();
        Look(p, ref c);
        bool checked_ = c.Checks > 0 && PawnCheck(p);
        bool any = false;
        ulong own = Men(p, p.Side) & ~StuckPawns(p);
        while (own != 0) {
            int from = BitOperations.TrailingZeroCount(own);
            int kind = p.Board[from] & 7;
            ulong targets = TargetsOf(p, from, ref c);
            own &= own - 1;
            if (targets != 0) {
                any = true;
            }
            while (targets != 0) {
                int to = BitOperations.TrailingZeroCount(targets);
                int flags = FlagsOf(p, kind, from, to);
                int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
                int next = TestsAfter(p, checked_, kind, to, flags);
                targets &= targets - 1;
                for (int i = 0; i < choices; i++) {
                    if (s.Budget <= 0) {
                        return Fails(s, BUDGET);
                    }
                    s.Budget--;
                    ulong undo = Make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]);
                    bool ok = Domino(s, depth - 1, p.EnPassant == NO_SQUARE ? next : 0);
                    Unmake(p, undo);
                    if (!ok) {
                        return false;
                    }
                }
            }
        }
        return !any && p.Side == s.Flagged && c.Checks > 0 ? Fails(s, MATE) : true;
    }

    // The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
    // stands as before when it is done.
    private static bool Run(Search s, int flagged, int plies, int budget)
    {
        SetClear(s.Seen);
        s.Flagged = flagged;
        s.Budget = budget;
        s.Failure = NOTHING;
        return Domino(s, plies, 0);
    }

    // Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
    // keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
    private static void FailBoth(Search s, int sides, int why)
    {
        int m = sides & ~s.Dead;
        if ((m & ASK_WHITE) != 0) {
            s.Failures[0] = why;
        }
        if ((m & ASK_BLACK) != 0) {
            s.Failures[1] = why;
        }
        s.Dead |= m;
    }

    // One more move for the sides in live: those that can pay for it.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int Pay(Search s, int live)
    {
        int spent = 0;
        for (int i = 0; i < 2; i++) {
            if (((live >> i) & 1) == 0) {
                continue;
            }
            if (s.Budgets[i] <= 0) {
                spent |= 1 << i;
            } else {
                s.Budgets[i]--;
            }
        }
        if (spent != 0) {
            FailBoth(s, spent, BUDGET);
        }
        return live & ~spent;
    }

    private static void DominoBoth(Search s, int depth, int live, int tests)
    {
        Position p = s.Position;
        WriteCode(p, s.Code, 0);
        int met = SetPut(s.Seen, s.Code, 0, live);
        if (met >= 0) {
            live &= ~met;
            if (live == 0) {
                return;
            }
            SetTag(s.Seen, s.Code, 0, met | live);
        }
        if (tests != 0) {
            live &= ~StaticTests(p, live, tests);
        }
        if (live == 0) {
            return;
        }
        int mated = AskBit(p.Side);
        if (depth == 0) {
            int stands = Standing(p);
            if (stands == PLAYING) {
                FailBoth(s, live, HORIZON);
            } else if (stands == MATED) {
                FailBoth(s, live & mated, MATE);
            }
            return;
        }
        Context c = new Context();
        Look(p, ref c);
        bool checked_ = c.Checks > 0 && PawnCheck(p);
        bool any = false;
        ulong own = Men(p, p.Side) & ~StuckPawns(p);
        while (own != 0) {
            int from = BitOperations.TrailingZeroCount(own);
            int kind = p.Board[from] & 7;
            ulong targets = TargetsOf(p, from, ref c);
            own &= own - 1;
            if (targets != 0) {
                any = true;
            }
            while (targets != 0) {
                int to = BitOperations.TrailingZeroCount(targets);
                int flags = FlagsOf(p, kind, from, to);
                int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
                int next = TestsAfter(p, checked_, kind, to, flags);
                targets &= targets - 1;
                for (int i = 0; i < choices; i++) {
                    live = Pay(s, live);
                    if (live == 0) {
                        return;
                    }
                    ulong undo = Make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]);
                    DominoBoth(s, depth - 1, live, p.EnPassant == NO_SQUARE ? next : 0);
                    Unmake(p, undo);
                    live &= ~s.Dead;
                    if (live == 0) {
                        return;
                    }
                }
            }
        }
        if (!any && c.Checks > 0) {
            FailBoth(s, live & mated, MATE);
        }
    }

    // Of the sides in ask, those the searches from p prove.
    private static int RunBoth(Search s, Position p, int ask, int plies, int budget)
    {
        CopyPosition(s.Position, p);
        if (ask == ASK_WHITE || ask == ASK_BLACK) {
            bool proven = Run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget);
            s.Failures[ask >> 1] = s.Failure;
            return proven ? ask : 0;
        }
        SetClear(s.Seen);
        s.Budgets[0] = budget;
        s.Budgets[1] = budget;
        s.Failures[0] = NOTHING;
        s.Failures[1] = NOTHING;
        s.Dead = 0;
        DominoBoth(s, plies, ask, 0);
        return ask & ~s.Dead;
    }

    // The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
    private static bool ExitIsDead(Search s)
    {
        Position p = s.RulePosition;
        int flagged = s.RuleFlagged;
        WriteCode(p, s.Code, 0);
        if (SetHas(s.RuleDead, s.Code, 0)) {
            return true;
        }
        bool proven = StaticTests(p, AskBit(flagged), TEST_BOTH) != 0 || StalematedSide(p, flagged);
        if (!proven) {
            CopyPosition(s.Position, p);
            proven = Run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
            s.RuleBudget -= DOMINO_MOVES - s.Budget;
            if (!proven && s.Failure != MATE) {
                proven = StuckMater(p, flagged);
                if (!proven) {
                    proven = Run(s, flagged, DEEP_PLIES, DEEP_MOVES);
                    s.RuleBudget -= DEEP_MOVES - s.Budget;
                }
            }
        }
        if (!proven) {
            return false;
        }
        WriteCode(p, s.Code, 0);
        SetPut(s.RuleDead, s.Code, 0, 0);
        return true;
    }

    // Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
    private static bool RuleMove(Search s, int ply, int move, bool isExit)
    {
        Position p = s.RulePosition;
        int choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
        for (int i = 0; i < choices; i++) {
            if (s.RuleBudget <= 0) {
                s.RuleFailure = BUDGET;
                return true;
            }
            s.RuleBudget--;
            ulong undo = Make(p, move, PROMOTIONS[i]);
            bool hit = false;
            if (p.Side == s.RuleFlagged && InCheck(p) && Standing(p) == MATED) {
                s.RuleFailure = MATE;
                hit = true;
            } else if (!isExit) {
                hit = RuleHits(s, ply + 1);
            } else if (!ExitIsDead(s)) {
                s.RuleFailure = HORIZON;
                hit = true;
            }
            Unmake(p, undo);
            if (hit) {
                return true;
            }
        }
        return false;
    }

    // The search under a move rule: depth first through the region, the exits of each position first, cut where the
    // rule or repetition ends the game and where the clock's bound says that nothing can come in time.
    private static bool RuleHits(Search s, int ply)
    {
        Position p = s.RulePosition;
        WriteCode(p, s.Code, 0);
        if (s.UseDrawn && SetHas(s.Drawn, s.Code, 0)) {
            return false;
        }
        int met = SetPut(s.RuleSeen, s.Code, 0, p.Halfmove);
        if (met >= 0) {   // met before: again only with a lower clock
            if (met <= p.Halfmove) {
                return false;
            }
            SetTag(s.RuleSeen, s.Code, 0, p.Halfmove);
        }
        int left = s.MoveRule - p.Halfmove;
        if (left <= 0) {
            return false;
        }
        if (s.Bounded && !InTime(s.Clock, p, left)) {
            return false;
        }
        Context c = new Context();
        Look(p, ref c);
        int n = 16 * ply;
        ulong own = Men(p, p.Side) & ~StuckPawns(p);
        ulong enemies = Men(p, p.Side ^ WHITE);
        while (own != 0) {
            int from = BitOperations.TrailingZeroCount(own);
            own &= own - 1;
            s.RuleFrom[n] = from;
            s.RuleTargets[n] = TargetsOf(p, from, ref c);
            n++;
        }
        for (int i = 16 * ply; i < n; i++) {
            int from = s.RuleFrom[i];
            int kind = p.Board[from] & 7;
            ulong targets = kind == PAWN ? s.RuleTargets[i] : s.RuleTargets[i] & enemies;
            while (targets != 0) {
                int to = BitOperations.TrailingZeroCount(targets);
                targets &= targets - 1;
                if (RuleMove(s, ply, from | (to << 6) | (FlagsOf(p, kind, from, to) << 12), true)) {
                    return true;
                }
            }
        }
        for (int i = 16 * ply; i < n; i++) {
            int from = s.RuleFrom[i];
            int kind = p.Board[from] & 7;
            ulong targets = kind == PAWN ? 0 : s.RuleTargets[i] & ~enemies;
            while (targets != 0) {
                int to = BitOperations.TrailingZeroCount(targets);
                targets &= targets - 1;
                if (RuleMove(s, ply, from | (to << 6) | (FlagsOf(p, kind, from, to) << 12), false)) {
                    return true;
                }
            }
        }
        return false;
    }

    // The searches again under the rules, for a side they left open without them (first: why the first one failed). True
    // when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
    private static bool RunRules(Search s, Position p, int flagged, int moveRule, int first)
    {
        bool proven = false;
        if (moveRule > 0 && p.Halfmove + MAX_LEFT >= moveRule) {
            int stands = Standing(p);
            CopyPosition(s.RulePosition, p);
            SetClear(s.RuleSeen);
            SetClear(s.RuleDead);
            s.RuleFlagged = flagged;
            s.RuleBudget = RULE_MOVES;
            s.RuleFailure = NOTHING;
            s.MoveRule = moveRule;
            s.Bounded = p.Castling == 0;
            if (stands != PLAYING) {
                proven = p.Side != flagged || stands == STALEMATED;
                if (!proven) {
                    s.RuleFailure = MATE;
                }
            } else {
                ClockOpen(s.Clock, p, flagged ^ WHITE, moveRule - p.Halfmove);
                proven = !RuleHits(s, 0);
            }
            s.Moves += RULE_MOVES - (s.RuleBudget > 0 ? s.RuleBudget : 0);
            s.Failure = s.RuleFailure;
        } else if (s.UseDrawn) {
            int budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES;
            CopyPosition(s.Position, p);
            s.HeedDrawn = true;
            proven = Run(s, flagged, DEEP_PLIES, budget);
            s.HeedDrawn = false;
            s.Moves += budget - s.Budget;
        }
        return proven;
    }

    // ==== 12. The ladder ====

    // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
    public struct Proof
    {
        public bool Proven;
        public int Reason;
        public int Moves;
    }

    private static Proof Answer(Search s, bool proven, int reason)
    {
        Proof a = new Proof();
        a.Proven = proven;
        a.Reason = reason;
        a.Moves = s.Moves;
        return a;
    }

    // Can White (white = true) or Black never be mated from p, whatever legal moves are played?
    public static Proof CannotBeMated(Search s, Position p, bool white, int moveRule)
    {
        int flagged = white ? WHITE : BLACK;
        s.Moves = 0;
        if (MaterialTest(p, flagged)) {
            return Answer(s, true, MATERIAL);
        }
        if (LockTest(p, AskBit(flagged)) != 0) {
            return Answer(s, true, LOCK);
        }
        if (StalematedSide(p, flagged)) {
            return Answer(s, true, LOCK);
        }
        CopyPosition(s.Position, p);
        bool proven = Run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
        s.Moves = DOMINO_MOVES - s.Budget;
        if (proven) {
            return Answer(s, true, DOMINO);
        }
        int first = s.Failure;
        if (first != MATE) {
            if (StuckMater(p, flagged)) {
                return Answer(s, true, STUCK);
            }
            proven = Run(s, flagged, DEEP_PLIES, DEEP_MOVES);
            s.Moves += DEEP_MOVES - s.Budget;
            if (proven) {
                return Answer(s, true, DEEP);
            }
        }
        s.UseDrawn = false;
        proven = RunRules(s, p, flagged, moveRule, first);
        if (proven) {
            return Answer(s, true, RULES);
        }
        return Answer(s, false, s.Failure);
    }

    // ==== 13. Reading a FEN ====

    // Why a FEN is refused; 0: it is read.
    public const int READ = 0;
    public const int SYNTAX = 1;
    public const int KINGS = 2;
    public const int PAWN_RANK = 3;
    public const int OPPONENT_IN_CHECK = 4;
    public const int PAWNS = 5;
    public const int PIECES = 6;
    public const int PROMOTED = 7;
    public const int CAPTURES = 8;
    public const int CHECKS = 9;
    private static readonly string[] FEN_ERRORS =
    {
        "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
    };

    // Puts a man (or 0) on a square and returns the one that was there.
    private static int Put(Position p, int sq, int man)
    {
        int before = p.Board[sq];
        if (before != 0) {
            p.Bb[before] ^= Bit(sq);
            p.Bb[before & WHITE] ^= Bit(sq);
        }
        if (man != 0) {
            p.Bb[man] |= Bit(sq);
            p.Bb[man & WHITE] |= Bit(sq);
        }
        p.Board[sq] = (byte)man;
        return before;
    }

    // Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
    // pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
    // side has lost men.
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int Beyond(int n, int start)
    {
        return n > start ? n - start : 0;
    }

    private static int MaterialProblem(Position p)
    {
        for (int i = 0; i < 2; i++) {
            int us = i == 0 ? WHITE : BLACK;
            int pawns = BitOperations.PopCount(Men(p, us | PAWN));
            ulong bishops = Men(p, us | BISHOP);
            int extra = Beyond(BitOperations.PopCount(Men(p, us | QUEEN)), 1) + Beyond(BitOperations.PopCount(Men(p, us | ROOK)), 2) + Beyond(BitOperations.PopCount(Men(p, us | KNIGHT)), 2) + Beyond(BitOperations.PopCount(bishops & DARK_SQUARES), 1) + Beyond(BitOperations.PopCount(bishops & ~DARK_SQUARES), 1);
            if (pawns > 8) {
                return PAWNS;
            }
            if (BitOperations.PopCount(Men(p, us)) > 16) {
                return PIECES;
            }
            if (extra > 8 - pawns) {
                return PROMOTED;
            }
        }
        // [j]: the fewest file changes for the pawns so far, from the first j starting files
        Span<int> fewest = stackalloc int[9];
        for (int i = 0; i < 2; i++) {
            int us = i == 0 ? WHITE : BLACK;
            ulong pawns = Men(p, us | PAWN);
            ulong pawnFile = FILE_A;
            if ((North(FillNorth(pawns, ALL)) & pawns) == 0) {
                continue;   // no two on one file: each may have stayed on its own
            }
            for (int j = 0; j < 9; j++) {
                fewest[j] = 0;
            }
            for (int file = 0; file < 8; file++) {
                int n = BitOperations.PopCount(pawns & pawnFile);
                pawnFile = pawnFile << 1;
                for (int one = 0; one < n; one++) {
                    int left = fewest[0];
                    fewest[0] = 99;
                    for (int j = 1; j < 9; j++) {
                        int away = file > j - 1 ? file - (j - 1) : j - 1 - file;
                        int here = left + away;
                        left = fewest[j];
                        fewest[j] = here < fewest[j - 1] ? here : fewest[j - 1];
                    }
                }
            }
            if (fewest[8] > 16 - BitOperations.PopCount(Men(p, us ^ WHITE))) {
                return CAPTURES;
            }
        }
        return READ;
    }

    // The men that check the king on `king`, of colour by.
    private static ulong Checkers(Position p, int king, int by)
    {
        ulong occ = Occupied(p);
        ulong queens = Men(p, by | QUEEN);
        return ((by == WHITE ? blackPawnFrom[king] : whitePawnFrom[king]) & Men(p, by | PAWN)) | (knightFrom[king] & Men(p, by | KNIGHT)) | (RookFrom(king, occ) & (Men(p, by | ROOK) | queens)) | (BishopFrom(king, occ) & (Men(p, by | BISHOP) | queens));
    }

    // Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
    private static bool SafeWith(Position p, int a, int manA, int b, int manB, int c, int manC)
    {
        int oldA = Put(p, a, manA);
        int oldB = Put(p, b, manB);
        int oldC = c >= 0 ? Put(p, c, manC) : 0;
        bool safe = !InCheck(p);
        if (c >= 0) {
            Put(p, c, oldC);
        }
        Put(p, b, oldB);
        Put(p, a, oldA);
        return safe;
    }

    // Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
    private static bool AnswersAll(int king, ulong checking, int s, ulong filled)
    {
        ulong rest = checking & ~Bit(s);
        while (rest != 0) {
            if ((between[(king << 6) | BitOperations.TrailingZeroCount(rest)] & filled) == 0) {
                return false;
            }
            rest &= rest - 1;
        }
        return true;
    }

    // Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
    // back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
    // the halfmove clock running.
    private static bool CheckExplained(Position p, int enPassant, bool quiet)
    {
        int side = p.Side;
        int mover = side ^ WHITE;
        int king = KingSquare(p, side);
        bool white = mover == WHITE;
        int up = white ? 8 : -8;
        int first = white ? 0 : 7;
        if (enPassant != NO_SQUARE) {
            return SafeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0);
        }
        ulong checking = Checkers(p, king, mover);
        ulong all = Men(p, mover);
        ulong empty = ~Occupied(p);
        // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
        // pawn that promoted: each only if one is missing
        bool missing = BitOperations.PopCount(Men(p, side)) < 16;
        bool passant = missing && BitOperations.PopCount(Men(p, side | PAWN)) < 8;
        bool promoted = BitOperations.PopCount(Men(p, mover | PAWN)) < 8;
        int taken = missing && !quiet ? side | KNIGHT : 0;
        while (all != 0) {
            int s = BitOperations.TrailingZeroCount(all);
            int man = p.Board[s];
            int kind = man & 7;
            int file = s & 7;
            int rank = white ? s >> 3 : 7 - (s >> 3);
            int one = s - up;
            all &= all - 1;
            if (!quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7)) {   // a pawn's advance or capture
                bool free = (empty & Bit(one)) != 0;
                if (free && AnswersAll(king, checking, s, Bit(one)) && SafeWith(p, one, mover | PAWN, s, 0, -1, 0)) {
                    return true;
                }
                if (free && kind == PAWN && rank == 3 && (empty & Bit(one - up)) != 0 && AnswersAll(king, checking, s, Bit(one - up)) && SafeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
                    return true;
                }
                for (int sideStep = -1; sideStep <= 1; sideStep += 2) {
                    int x = one + sideStep;
                    if (file + sideStep < 0 || file + sideStep > 7 || (empty & Bit(x)) == 0) {
                        continue;
                    }
                    if (taken != 0 && AnswersAll(king, checking, s, Bit(x)) && SafeWith(p, x, mover | PAWN, s, taken, -1, 0)) {
                        return true;
                    }
                    if (kind == PAWN && passant && rank == 5 && free && AnswersAll(king, checking, s, Bit(x) | Bit(one)) && SafeWith(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
                        return true;
                    }
                }
            }
            if (kind == PAWN) {
                continue;
            }
            ulong from = kingFrom[s];   // a piece's move
            if (kind == KNIGHT) {
                from = knightFrom[s];
            }
            if (kind == BISHOP) {
                from = BishopFrom(s, Occupied(p));
            }
            if (kind == ROOK) {
                from = RookFrom(s, Occupied(p));
            }
            if (kind == QUEEN) {
                from = RookFrom(s, Occupied(p)) | BishopFrom(s, Occupied(p));
            }
            from &= empty;
            while (from != 0) {
                int x = BitOperations.TrailingZeroCount(from);
                from &= from - 1;
                if (AnswersAll(king, checking, s, Bit(x)) && SafeWith(p, x, man, s, taken, -1, 0)) {
                    return true;
                }
            }
            if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   // castling, from any two files
                int rook = file == 6 ? s - 1 : s + 1;
                if (p.Board[rook] != (mover | ROOK)) {
                    continue;
                }
                for (int kingFile = 1; kingFile < 7; kingFile++) {
                    for (int rookFile = 0; rookFile < 8; rookFile++) {
                        int a = 8 * first + kingFile;
                        int b = 8 * first + rookFile;
                        if (rookFile == kingFile || (file == 6) != (rookFile > kingFile)) {
                            continue;
                        }
                        if (((Bit(a) | Bit(b)) & ~(empty | Bit(s) | Bit(rook))) != 0) {
                            continue;
                        }
                        if (!AnswersAll(king, checking, rook, Bit(a) | Bit(b))) {
                            continue;
                        }
                        Put(p, s, 0);
                        Put(p, rook, 0);
                        Put(p, a, man);
                        Put(p, b, mover | ROOK);
                        bool safe = !InCheck(p);
                        Put(p, a, 0);
                        Put(p, b, 0);
                        Put(p, s, man);
                        Put(p, rook, mover | ROOK);
                        if (safe) {
                            return true;
                        }
                    }
                }
            }
        }
        return false;
    }

    // A letter of a FEN: the man it stands for, or 0.
    private static int ManOf(int letter)
    {
        int small = letter | 32;
        int colour = letter == small ? BLACK : WHITE;
        if (small == 'p') {
            return colour | PAWN;
        }
        if (small == 'n') {
            return colour | KNIGHT;
        }
        if (small == 'b') {
            return colour | BISHOP;
        }
        if (small == 'r') {
            return colour | ROOK;
        }
        if (small == 'q') {
            return colour | QUEEN;
        }
        if (small == 'k') {
            return colour | KING;
        }
        return 0;
    }

    // The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
    // board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
    // have given: both colours start alike.
    private static void ReadCastling(Position p, Span<byte> text, int from, int to)
    {
        int kingFile = -1;
        Span<int> rookFiles = stackalloc int[2];
        rookFiles[0] = -1;
        rookFiles[1] = -1;
        p.Castling = 0;
        for (int i = from; i < to; i++) {
            int letter = text[i] | 32;
            bool white = letter != text[i];
            int us = white ? WHITE : BLACK;
            int first = white ? 0 : 56;
            int king = KingSquare(p, us) - first;
            int file = -1;
            if (text[i] == '-' || king < 0 || king > 7) {
                continue;
            }
            ulong rooks = Men(p, us | ROOK);
            if (letter == 'k') {
                for (int f = king + 1; f < 8; f++) {
                    if ((rooks & Bit(first + f)) != 0) {
                        file = f;
                    }
                }
            } else if (letter == 'q') {
                for (int f = king - 1; f >= 0; f--) {
                    if ((rooks & Bit(first + f)) != 0) {
                        file = f;
                    }
                }
            } else if (letter >= 'a' && letter <= 'h' && (rooks & Bit(first + letter - 'a')) != 0) {
                file = letter - 'a';
            }
            if (file < 0) {
                continue;
            }
            int wing = file > king ? 0 : 1;
            if ((kingFile >= 0 && kingFile != king) || (rookFiles[wing] >= 0 && rookFiles[wing] != file)) {
                continue;
            }
            kingFile = king;
            rookFiles[wing] = file;
            int right = (white ? 0 : 2) + wing;
            p.Castling |= 1 << right;
            p.CastlingRook[right] = (byte)(first + file);
        }
        for (int sq = 0; sq < 64; sq++) {
            p.RightsAt[sq] = 0;
        }
        if (kingFile >= 0) {
            p.RightsAt[kingFile] = 3;
            p.RightsAt[56 + kingFile] = 12;
        }
        for (int wing = 0; wing < 2; wing++) {
            if (rookFiles[wing] < 0) {
                continue;
            }
            p.RightsAt[rookFiles[wing]] = (byte)(1 << wing);
            p.RightsAt[56 + rookFiles[wing]] = (byte)(4 << wing);
        }
    }

    // A number, at most 9999, or -1 when something else than a digit is in it.
    private static int ReadNumber(Span<byte> text, int from, int to)
    {
        int n = 0;
        if (to == from + 1 && text[from] == '-') {
            return 0;
        }
        for (int i = from; i < to; i++) {
            if (text[i] < '0' || text[i] > '9') {
                return -1;
            }
            n = 10 * n + (text[i] - '0');
            if (n > 9999) {
                n = 9999;
            }
        }
        return n;
    }

    private static bool CastlingLetter(int letter)
    {
        int small = letter | 32;
        return (small >= 'a' && small <= 'h') || small == 'k' || small == 'q';
    }

    // Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
    private static int ReadFenBytes(Position p, Span<byte> text, int n, bool strict)
    {
        Span<int> start = stackalloc int[6];
        Span<int> end = stackalloc int[6];
        int fields = 0;
        int i = 0;
        BuildTables();
        for (int f = 0; f < 6; f++) {   // the fields; those after the side to move may be missing
            start[f] = 0;
            end[f] = 0;
        }
        while (i < n && fields < 6) {
            while (i < n && (text[i] == ' ' || (text[i] >= 9 && text[i] <= 13))) {
                i++;
            }
            if (i == n) {
                break;
            }
            start[fields] = i;
            while (i < n && text[i] != ' ' && (text[i] < 9 || text[i] > 13)) {
                i++;
            }
            end[fields] = i;
            fields++;
        }
        if (fields < 2) {
            return SYNTAX;
        }
        // the board
        for (int k = 0; k < 16; k++) {
            p.Bb[k] = 0;
        }
        for (int sq = 0; sq < 64; sq++) {
            p.Board[sq] = 0;
        }
        int rank = 7;
        int file = 0;
        for (int k = start[0]; k < end[0]; k++) {
            int letter = text[k];
            if (letter == '/') {
                if (file != 8 || rank == 0) {
                    return SYNTAX;
                }
                rank--;
                file = 0;
            } else if (letter >= '1' && letter <= '8') {
                file += letter - '0';
            } else {
                int man = ManOf(letter);
                if (man == 0 || file > 7) {
                    return SYNTAX;
                }
                Put(p, 8 * rank + file, man);
                file++;
            }
        }
        if (file != 8 || rank != 0) {
            return SYNTAX;
        }
        // the other fields
        if (end[1] - start[1] != 1 || (text[start[1]] != 'w' && text[start[1]] != 'b')) {
            return SYNTAX;
        }
        bool white = text[start[1]] == 'w';
        bool rights = end[2] - start[2] > 1 || (fields > 2 && text[start[2]] != '-');
        if (rights) {
            for (int k = start[2]; k < end[2]; k++) {
                if (!CastlingLetter(text[k])) {
                    return SYNTAX;
                }
            }
        }
        int square = NO_SQUARE;
        if (end[3] - start[3] == 2) {
            int f = text[start[3]] - 'a';
            int r = text[start[3] + 1] - '1';
            if (!OnBoard(f, r)) {
                return SYNTAX;
            }
            square = 8 * r + f;
        } else if (fields > 3 && (end[3] - start[3] != 1 || text[start[3]] != '-')) {
            return SYNTAX;
        }
        p.Side = white ? WHITE : BLACK;
        p.EnPassant = NO_SQUARE;
        p.Halfmove = ReadNumber(text, start[4], end[4]);
        if (p.Halfmove < 0 || ReadNumber(text, start[5], end[5]) < 0) {
            return SYNTAX;
        }
        if (BitOperations.PopCount(Men(p, WHITE | KING)) != 1 || BitOperations.PopCount(Men(p, BLACK | KING)) != 1) {
            return KINGS;
        }
        if (((Men(p, WHITE | PAWN) | Men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0) {
            return PAWN_RANK;
        }
        ReadCastling(p, text, start[2], end[2]);
        // the en passant square stands only behind a pawn that has just advanced two squares
        int up = white ? 8 : -8;
        if (square != NO_SQUARE) {
            bool stands = (square >> 3) == (white ? 5 : 2) && p.Halfmove == 0 && p.Board[square] == 0;
            if (!stands || p.Board[square + up] != 0 || p.Board[square - up] != ((p.Side ^ WHITE) | PAWN)) {
                square = NO_SQUARE;
            }
        }
        if (AttackedBy(p, KingSquare(p, p.Side ^ WHITE), p.Side, Occupied(p))) {
            return OPPONENT_IN_CHECK;
        }
        if (strict) {
            int problem = MaterialProblem(p);
            if (problem != READ) {
                return problem;
            }
            if (square != NO_SQUARE && !CheckExplained(p, square, false)) {
                square = NO_SQUARE;
            }
            if (square == NO_SQUARE && InCheck(p) && (p.Halfmove == 0 || !CheckExplained(p, NO_SQUARE, true))) {
                if (!CheckExplained(p, NO_SQUARE, false)) {
                    return CHECKS;
                }
                p.Halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if (square != NO_SQUARE && CanCaptureEnPassant(p, square)) {
            p.EnPassant = square;
        }
        return READ;
    }

    // ==== 14. A game ====

    // How a game stands.
    public const int ONGOING = 0;
    public const int WHITE_MATES = 1;
    public const int BLACK_MATES = 2;
    public const int STALEMATE = 3;
    public const int SEVENTY_FIVE_MOVES = 4;
    public const int FIVEFOLD = 5;
    public const int DEAD_POSITION = 6;
    public const int WHITE_ON_TIME = 7;
    public const int BLACK_ON_TIME = 8;
    public const int WHITE_BY_RESIGNATION = 9;
    public const int BLACK_BY_RESIGNATION = 10;
    public const int DRAW_ON_TIME = 11;
    public const int DRAW_ON_RESIGNATION = 12;
    public const int FIFTY_MOVES = 13;
    public const int THREEFOLD = 14;
    public static readonly string[] RESULT_NAMES =
    {
        "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
        "dead position", "white wins on time", "black wins on time", "white wins by resignation",
        "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
    };
    public const int MAX_HISTORY = 160;

    // A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    // fiftyMoves and at threefold repetition with threefold; and at a dead position.
    public sealed class Game
    {
        public readonly Position Position = new Position();
        public int Result;   // ONGOING until the game ends
        public int Ply;   // plies played
        public int Repetitions;   // how many times the position has occurred
        public int WhiteDownAt;   // the ply at which each side was proven unable to mate, or -1
        public int BlackDownAt;
        public bool FiftyMoves;   // the rules it ends at by itself
        public bool Threefold;
        public readonly ulong[] History = new ulong[640];   // the codes of the positions since the last capture or pawn move
        public int Length;
        public bool PassantBefore;   // of the position before: did an en passant capture stand, a pawn's check?
        public bool CheckBefore;
        public Search Search = null!;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static bool SameCode(Span<ulong> k, int i, int j)
    {
        return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3];
    }

    // The positions before this one that need to come only once more for the game to end.
    private static void FindDrawn(Game g, int repetition)
    {
        Search s = g.Search;
        int n = g.Length - 1;
        s.UseDrawn = false;
        if (n < 4 * (repetition - 2) + 1) {
            return;   // a position comes back at the earliest 4 plies later
        }
        SetClear(s.Drawn);
        for (int i = 0; i < n; i++) {
            int times = 0;
            for (int j = i; j < n; j += 2) {
                if (SameCode(g.History, WORDS * i, WORDS * j)) {
                    times++;
                }
            }
            if (times >= repetition - 1 && SetPut(s.Drawn, g.History, WORDS * i, 0) < 0) {
                s.UseDrawn = true;
            }
        }
    }

    // Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
    private static void LowerFlags(Game g, int tests)
    {
        Position p = g.Position;
        Search s = g.Search;
        int ask = (g.BlackDownAt < 0 ? ASK_WHITE : 0) | (g.WhiteDownAt < 0 ? ASK_BLACK : 0);
        if (ask == 0) {
            return;
        }
        int proven = tests != 0 ? StaticTests(p, ask, tests) : 0;
        proven = StalematedSides(p, ask, proven);
        if ((ask & ~proven) != 0) {
            int open = ask & ~proven;
            proven |= RunBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
            Span<int> first = stackalloc int[2];
            int deep = 0;
            int me = AskBit(p.Side);
            for (int i = 0; i < 2; i++) {
                first[i] = s.Failures[i];
                if ((open & ~proven & (1 << i)) != 0 && first[i] != MATE) {
                    deep |= 1 << i;
                }
            }
            if ((deep & me) != 0 && StuckMater(p, p.Side)) {
                proven |= me;
                deep &= ~me;
            }
            if (deep != 0) {
                proven |= RunBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES);
            }
            if ((ask & ~proven) != 0) {
                FindDrawn(g, g.Threefold ? 3 : 5);
                for (int i = 0; i < 2; i++) {
                    if ((ask & ~proven & (1 << i)) != 0 && RunRules(s, p, i == 0 ? WHITE : BLACK, g.FiftyMoves ? 100 : 150, first[i])) {
                        proven |= 1 << i;
                    }
                }
            }
        }
        if ((proven & ASK_BLACK) != 0) {
            g.WhiteDownAt = g.Ply;
        }
        if ((proven & ASK_WHITE) != 0) {
            g.BlackDownAt = g.Ply;
        }
    }

    // How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
    private static void Judge(Game g, int tests)
    {
        Position p = g.Position;
        int stands = Standing(p);
        if (stands != PLAYING) {
            g.Result = stands == STALEMATED ? STALEMATE : p.Side == WHITE ? BLACK_MATES : WHITE_MATES;
            return;
        }
        LowerFlags(g, tests);
        if (p.Halfmove >= (g.FiftyMoves ? 100 : 150)) {
            g.Result = g.FiftyMoves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
        } else if (g.Repetitions >= (g.Threefold ? 3 : 5)) {
            g.Result = g.Threefold ? THREEFOLD : FIVEFOLD;
        } else if (g.WhiteDownAt >= 0 && g.BlackDownAt >= 0) {
            g.Result = DEAD_POSITION;
        }
        g.PassantBefore = p.EnPassant != NO_SQUARE;
        g.CheckBefore = PawnCheck(p);
    }

    private static void GameOpen(Game g, Position p, bool fiftyMoves, bool threefold)
    {
        CopyPosition(g.Position, p);
        g.Result = ONGOING;
        g.Ply = 0;
        g.Repetitions = 1;
        g.WhiteDownAt = -1;
        g.BlackDownAt = -1;
        g.FiftyMoves = fiftyMoves;
        g.Threefold = threefold;
        g.Length = 1;
        WriteCode(p, g.History, 0);
        Judge(g, TEST_BOTH);
    }

    // Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
    // false when it is not legal or the game is over.
    public static bool GamePlay(Game g, int from, int to, int promotion)
    {
        Position p = g.Position;
        if (g.Result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
            return false;
        }
        if ((Men(p, p.Side) & Bit(from)) == 0) {
            return false;
        }
        Context c = new Context();
        Look(p, ref c);
        if ((TargetsOf(p, from, ref c) & Bit(to)) == 0) {
            return false;
        }
        int flags = FlagsOf(p, p.Board[from] & 7, from, to);
        bool promotes = (flags & FLAG_PROMOTION) != 0;
        if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) {
            return false;
        }
        Make(p, from | (to << 6) | (flags << 12), promotion);
        g.Ply++;
        // a position before a capture or a pawn move can never come back
        if (p.Halfmove == 0) {
            g.Length = 0;
        }
        if (g.Length == MAX_HISTORY) {
            for (int i = WORDS; i < MAX_HISTORY * WORDS; i++) {
                g.History[i - WORDS] = g.History[i];
            }
            g.Length--;
        }
        int now = WORDS * g.Length;
        WriteCode(p, g.History, now);
        g.Length++;
        g.Repetitions = 1;
        for (int i = now - 2 * WORDS; i >= 0; i -= 8) {
            if (SameCode(g.History, i, now)) {
                g.Repetitions++;
            }
        }
        int tests = p.Halfmove == 0 ? TEST_BOTH : g.PassantBefore || g.CheckBefore ? TEST_LOCK : 0;
        Judge(g, p.EnPassant != NO_SQUARE ? 0 : tests);
        return true;
    }

    // May the player to move claim a draw (the 50-move rule or threefold repetition)?
    public static bool GameCanClaim(Game g)
    {
        return g.Result == ONGOING && (g.Position.Halfmove >= 100 || g.Repetitions >= 3);
    }

    // The result if the flag of White (white = true) or Black falls now, or that side resigns.
    public static int GameVerdict(Game g, bool white, bool resigns)
    {
        if (g.Result != ONGOING) {
            return g.Result;
        }
        if ((white ? g.BlackDownAt : g.WhiteDownAt) >= 0) {
            return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
        }
        if (white) {
            return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
        }
        return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
    }

    // ==== 15. The rest of the interface ====

    /// <summary>Reads a FEN. Throws FormatException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
    /// "pieces", "promo", "captures" or "checks" (the last five only when strict).</summary>
    public static Position ReadFen(string fen, bool strict)
    {
        var text = new byte[fen.Length];
        for (int i = 0; i < text.Length; i++) text[i] = fen[i] < 128 ? (byte)fen[i] : (byte)1;
        var p = new Position();
        int why = ReadFenBytes(p, text, text.Length, strict);
        if (why != READ) throw new FormatException(FEN_ERRORS[why]);
        return p;
    }

    /// <summary>The memory of the searches: one for each thread, for any number of questions.</summary>
    public static Search NewSearch()
    {
        var s = new Search();
        SetStart(s.Seen);
        SetStart(s.Drawn);
        SetStart(s.RuleSeen);
        SetStart(s.RuleDead);
        return s;
    }

    /// <summary>Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    /// fiftyMoves and at threefold repetition with threefold; and at a dead position.</summary>
    public static Game NewGame(Position p, bool fiftyMoves, bool threefold)
    {
        var g = new Game { Search = NewSearch() };
        GameOpen(g, p, fiftyMoves, threefold);
        return g;
    }
}
