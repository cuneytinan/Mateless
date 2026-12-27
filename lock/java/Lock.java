// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
import java.nio.charset.StandardCharsets;

public final class Lock {
    private Lock() { }

    // ==== 1. What the lock detector reads ====

    // What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
    public static final class Pieces {
        public long whitePawns;
        public long blackPawns;
        public long whiteKing;
        public long blackKing;
        public long whiteBishops;
        public long blackBishops;
        public long others;   // knights, rooks and queens of both sides
        public boolean enPassant;   // the side to move can capture en passant
    }

    // ==== 2. Bitboards ====

    private static final long ALL = 0xFFFFFFFFFFFFFFFFL;
    private static final long FILE_A = 0x0101010101010101L;
    private static final long FILE_H = 0x8080808080808080L;
    private static final long RANK_1 = 0xFFL;
    private static final long RANK_8 = 0xFF00000000000000L;
    private static final long DARK_SQUARES = 0xAA55AA55AA55AA55L;   // a1 is dark
    private static long bit(int sq) {
        return ((long) 1) << sq;
    }

    private static boolean several(long w) {
        return (w & (w - 1L)) != 0L;
    }

    // The two squares beside every square of the set.
    private static long sideways(long w) {
        return ((w << 1) & ~FILE_A) | ((w >>> 1) & ~FILE_H);
    }

    private static long north(long w) {
        return w << 8;
    }

    private static long south(long w) {
        return w >>> 8;
    }

    // Every square of the set and its eight neighbours.
    private static long zone(long w) {
        long v = w | (w << 8) | (w >>> 8);
        return v | sideways(v);
    }

    // The four diagonal neighbours of every square of the set.
    private static long diagonal(long w) {
        return sideways((w << 8) | (w >>> 8));
    }

    // ==== 3. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private static final int ASK_WHITE = 1;
    private static final int ASK_BLACK = 2;
    private static final int ASK_BOTH = 3;

    // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
    // bitboards, the side to move and the en passant square; it plays no move.

    // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
    // squares where its king's second flight rule does not count (its twin bishops may stand there).
    private static final class Census {
        public long wp;
        public long bp;
        public long wk;
        public long bk;
        public long wb;
        public long bb;
        public long wTwin;
        public long bTwin;
    }

    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    private static final class Reach {
        public long wCone;
        public long bCone;
        public long wKing;
        public long bKing;
        public long wBish;
        public long bBish;
        public long boxed;
    }

    // Every square reachable from g by steps north (south) through squares of p, in three shifts.
    private static long fillNorth(long g, long p) {
        long a = g | (p & (g << 8));
        long q = p & (p << 8);
        long b = a | (q & (a << 16));
        long r = q & (q << 16);
        return b | (r & (b << 32));
    }

    private static long fillSouth(long g, long p) {
        long a = g | (p & (g >>> 8));
        long q = p & (p >>> 8);
        long b = a | (q & (a >>> 16));
        long r = q & (q >>> 16);
        return b | (r & (b >>> 32));
    }

    // The squares a man of either side can take on: its king's reach, and on along the pawns' files.
    private static long takesSouth(long t, long wall) {
        return t | south(fillSouth(t & ~wall, ~wall));
    }

    private static long takesNorth(long t, long wall) {
        return t | north(fillNorth(t & ~wall, ~wall));
    }

    // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
    // at most one; the king squares where it may not be used.
    private static long twinSquares(long b) {
        long dark = b & DARK_SQUARES;
        long light = b & ~DARK_SQUARES;
        return (several(dark) ? ~DARK_SQUARES : 0L) | (several(light) ? DARK_SQUARES : 0L);
    }

    // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
    // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
    // where the mater's king can; twins: where the second flight rule does not count.
    private static boolean netCatches(long hits, long king, long bishops, long cone, long mater, long boxed, long twins) {
        long free = ~(cone | boxed | zone(mater) | hits);
        long spare = free & ~bishops;
        long two = (north(free) | south(free)) & sideways(free) & ~twins;
        return (hits & king & ~(sideways(spare) | north(spare) | south(spare) | two)) != 0L;
    }

    // Of the sides in ask, those whose king the net can catch.
    private static int netLeaksTo(Census c, Reach s, int ask) {
        int leaks = 0;
        if ((ask & ASK_WHITE) != 0) {
            long hits = diagonal(s.bBish) | sideways(south(s.bCone));
            if (netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin)) {
                leaks |= ASK_WHITE;
            }
        }
        if ((ask & ASK_BLACK) != 0) {
            long hits = diagonal(s.wBish) | sideways(north(s.wCone));
            if (netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin)) {
                leaks |= ASK_BLACK;
            }
        }
        return leaks;
    }

    // Can a pawn promote, or a pawn capture a pawn?
    private static boolean pawnsBreak(long wCone, long bCone) {
        return ((wCone & RANK_8) | (bCone & RANK_1) | (north(sideways(wCone)) & bCone)) != 0L;
    }

    // One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static boolean lockLevel(Census c, Reach out) {
        long wp = c.wp;
        long bp = c.bp;
        if (pawnsBreak(fillNorth(wp, ~(bp & ~c.wk)), fillSouth(bp, ~(wp & ~c.bk)))) {
            return false;
        }
        long wFixed = wp;
        long bFixed = bp;
        long wKing = c.wk;
        long bKing = c.bk;
        long wTake = c.wk;
        long bTake = c.bk;
        long wWall = ALL;
        long bWall = ALL;
        boolean changed = true;
        while (changed) {
            long wWallBefore = wWall;
            long bWallBefore = bWall;
            wWall = wp & ~bTake;
            bWall = bp & ~wTake;
            long wf = wFixed & wWall & south(bWall | wFixed);
            long bf = bFixed & bWall & north(wWall | bFixed);
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break;
            }
            long w = wKing;
            long b = bKing;
            long wOpen = ~(wf | sideways(south(bf)));
            long bOpen = ~(bf | sideways(north(wf)));
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            long wEast = wOpen & ~FILE_A;
            long wWest = wOpen & ~FILE_H;
            long bEast = bOpen & ~FILE_A;
            long bWest = bOpen & ~FILE_H;
            long wSeen = 0L;
            long bSeen = 0L;
            while (((w ^ wSeen) | (b ^ bSeen)) != 0L) {
                long v = w | (w << 8) | (w >>> 8);
                long u = b | (b << 8) | (b >>> 8);
                wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
                bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
                v = wSeen | (wSeen << 8) | (wSeen >>> 8);
                u = bSeen | (bSeen << 8) | (bSeen >>> 8);
                w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
                b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
            }
            long bt = takesSouth(bTake | b, bWall);
            long wt = takesNorth(wTake | w, wWall);
            changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
            wFixed = wf;
            bFixed = bf;
            wKing = w;
            bKing = b;
            wTake = wt;
            bTake = bt;
        }
        long wCone = fillNorth(wp, ~bWall);
        long bCone = fillSouth(bp, ~wWall);
        long wBish = c.wb;
        long bBish = c.bb;
        if (pawnsBreak(wCone, bCone)) {
            return false;
        }
        if ((wBish | bBish) != 0L) {
            long open = ~(wFixed | bFixed);
            // and both sides' bishops
            long openEast = open & ~FILE_A;
            long openWest = open & ~FILE_H;
            long wbSeen = 0L;
            long bbSeen = 0L;
            while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0L) {
                long v = (wBish << 8) | (wBish >>> 8);
                long u = (bBish << 8) | (bBish >>> 8);
                wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest);
                bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest);
                v = (wbSeen << 8) | (wbSeen >>> 8);
                u = (bbSeen << 8) | (bbSeen >>> 8);
                wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
                bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
            }
            if (((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0L) {
                return false;   // a bishop meets a pawn's path
            }
        }
        out.wCone = wCone;
        out.bCone = bCone;
        out.wKing = wKing;
        out.bKing = bKing;
        out.wBish = wBish;
        out.bBish = bBish;
        out.boxed = 0L;
        return true;
    }

    // Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
    // bishops of one side on one colour.
    private static int lockCensus(Census c, int ask) {
        if ((c.wTwin | c.bTwin) != 0L) {
            return 0;
        }
        Reach s = new Reach();
        if (!lockLevel(c, s)) {
            return 0;
        }
        return ask & ~netLeaksTo(c, s, ask);
    }

    // ==== 4. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private static boolean kingsStand(Pieces p) {
        if (p.whiteKing == 0L || p.blackKing == 0L || several(p.whiteKing) || several(p.blackKing)) {
            return false;
        }
        return (zone(p.whiteKing) & p.blackKing) == 0L;
    }

    // Of the sides in ask, those the lock proves.
    private static int provenSides(Pieces p, int ask) {
        if (p.others != 0L || p.enPassant || !kingsStand(p)) {
            return 0;
        }
        Census c = new Census();
        c.wp = p.whitePawns;
        c.bp = p.blackPawns;
        c.wk = p.whiteKing;
        c.bk = p.blackKing;
        c.wb = p.whiteBishops;
        c.bb = p.blackBishops;
        c.wTwin = twinSquares(c.wb);
        c.bTwin = twinSquares(c.bb);
        return lockCensus(c, ask);
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static boolean cannotBeMated(Pieces p, boolean white) {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK) != 0;
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static int neverMated(Pieces p) {
        return provenSides(p, ASK_BOTH);
    }

    // ==== 5. A FEN's pieces ====

    // The first byte of the text's next field from i on: past what is left of this one, and the spaces.
    private static int nextField(byte[] text, int n, int i) {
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
    private static final byte[] FEN_MAN = {
        11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
        11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76,
        92, 108, 124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10,
        8, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11,
        7, 11, 1, 11, 9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11
    };

    // The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
    private static int readBoard(Pieces p, byte[] text, int n) {
        long[] sets = new long[13];
        int i = 0;
        int sq = 56;
        int end = 64;
        for (int k = 0; k < 13; k++) {
            sets[k] = 0L;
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
                sets[man & 15] |= bit(sq);
            }
            sq += (man >> 4) + 1;
        }
        p.whitePawns = sets[0];
        p.blackPawns = sets[1];
        p.whiteKing = sets[2];
        p.blackKing = sets[3];
        p.whiteBishops = sets[4];
        p.blackBishops = sets[5];
        p.others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11];
        return nextField(text, n, i);
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    private static void readFields(Pieces p, byte[] text, int n, int from) {
        boolean white = from >= n || text[from] != 'b';
        int i = nextField(text, n, from);
        i = nextField(text, n, i);
        if (i + 1 >= n) {
            return;
        }
        int targetFile = text[i] - 'a';
        int targetRank = text[i + 1] - '1';
        if (targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7) {
            return;
        }
        long target = bit(8 * targetRank + targetFile);
        p.enPassant = (white ? sideways(south(target)) & p.whitePawns : sideways(north(target)) & p.blackPawns) != 0L;
    }

    private static void readPieces(Pieces p, byte[] text, int n) {
        int from = readBoard(p, text, n);
        readFields(p, text, n, from);
    }

    /** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
    public static Pieces fromFen(String fen) {
        Pieces p = new Pieces();
        readPieces(p, fen.getBytes(StandardCharsets.ISO_8859_1), fen.length());
        return p;
    }
}
