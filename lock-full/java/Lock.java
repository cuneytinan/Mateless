// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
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
        public long whiteKnights;
        public long blackKnights;
        public long whiteRooks;
        public long blackRooks;
        public long whiteQueens;
        public long blackQueens;
        public boolean whiteToMove;
        public boolean enPassant;   // the side to move can capture en passant
        public boolean whiteCastles;   // White has a castling right (its king and that rook in place)
        public boolean blackCastles;
    }

    // ==== 2. Pieces, colours, squares ====

    // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
    private static final int BLACK = 0;
    private static final int WHITE = 8;
    private static final int PAWN = 1;
    private static final int KING = 2;
    private static final int QUEEN = 3;
    private static final int KNIGHT = 4;
    private static final int ROOK = 5;
    private static final int BISHOP = 6;
    private static final int NO_SQUARE = -1;

    // ==== 3. Bitboards ====

    private static final long ALL = 0xFFFFFFFFFFFFFFFFL;
    private static final long FILE_A = 0x0101010101010101L;
    private static final long FILE_H = 0x8080808080808080L;
    private static final long FILE_AB = 0x0303030303030303L;
    private static final long FILE_GH = 0xC0C0C0C0C0C0C0C0L;
    private static final long RANK_1 = 0xFFL;
    private static final long RANK_3 = 0x0000000000FF0000L;
    private static final long RANK_6 = 0x0000FF0000000000L;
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

    private static long sideways2(long w) {
        return ((w << 2) & ~FILE_AB) | ((w >>> 2) & ~FILE_GH);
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

    // What pawns attack: White's north, Black's south.
    private static long pawnHits(long p, boolean white) {
        return white ? sideways(p << 8) : sideways(p >>> 8);
    }

    // One step the way a side's pawns go.
    private static long ahead(long p, boolean white) {
        return white ? p << 8 : p >>> 8;
    }

    // The squares a knight and a king step to.
    private static final long[] knightFrom = {
        0x0000000000020400L, 0x0000000000050800L, 0x00000000000A1100L, 0x0000000000142200L, 0x0000000000284400L,
        0x0000000000508800L, 0x0000000000A01000L, 0x0000000000402000L, 0x0000000002040004L, 0x0000000005080008L,
        0x000000000A110011L, 0x0000000014220022L, 0x0000000028440044L, 0x0000000050880088L, 0x00000000A0100010L,
        0x0000000040200020L, 0x0000000204000402L, 0x0000000508000805L, 0x0000000A1100110AL, 0x0000001422002214L,
        0x0000002844004428L, 0x0000005088008850L, 0x000000A0100010A0L, 0x0000004020002040L, 0x0000020400040200L,
        0x0000050800080500L, 0x00000A1100110A00L, 0x0000142200221400L, 0x0000284400442800L, 0x0000508800885000L,
        0x0000A0100010A000L, 0x0000402000204000L, 0x0002040004020000L, 0x0005080008050000L, 0x000A1100110A0000L,
        0x0014220022140000L, 0x0028440044280000L, 0x0050880088500000L, 0x00A0100010A00000L, 0x0040200020400000L,
        0x0204000402000000L, 0x0508000805000000L, 0x0A1100110A000000L, 0x1422002214000000L, 0x2844004428000000L,
        0x5088008850000000L, 0xA0100010A0000000L, 0x4020002040000000L, 0x0400040200000000L, 0x0800080500000000L,
        0x1100110A00000000L, 0x2200221400000000L, 0x4400442800000000L, 0x8800885000000000L, 0x100010A000000000L,
        0x2000204000000000L, 0x0004020000000000L, 0x0008050000000000L, 0x00110A0000000000L, 0x0022140000000000L,
        0x0044280000000000L, 0x0088500000000000L, 0x0010A00000000000L, 0x0020400000000000L
    };
    private static final long[] kingFrom = {
        0x0000000000000302L, 0x0000000000000705L, 0x0000000000000E0AL, 0x0000000000001C14L, 0x0000000000003828L,
        0x0000000000007050L, 0x000000000000E0A0L, 0x000000000000C040L, 0x0000000000030203L, 0x0000000000070507L,
        0x00000000000E0A0EL, 0x00000000001C141CL, 0x0000000000382838L, 0x0000000000705070L, 0x0000000000E0A0E0L,
        0x0000000000C040C0L, 0x0000000003020300L, 0x0000000007050700L, 0x000000000E0A0E00L, 0x000000001C141C00L,
        0x0000000038283800L, 0x0000000070507000L, 0x00000000E0A0E000L, 0x00000000C040C000L, 0x0000000302030000L,
        0x0000000705070000L, 0x0000000E0A0E0000L, 0x0000001C141C0000L, 0x0000003828380000L, 0x0000007050700000L,
        0x000000E0A0E00000L, 0x000000C040C00000L, 0x0000030203000000L, 0x0000070507000000L, 0x00000E0A0E000000L,
        0x00001C141C000000L, 0x0000382838000000L, 0x0000705070000000L, 0x0000E0A0E0000000L, 0x0000C040C0000000L,
        0x0003020300000000L, 0x0007050700000000L, 0x000E0A0E00000000L, 0x001C141C00000000L, 0x0038283800000000L,
        0x0070507000000000L, 0x00E0A0E000000000L, 0x00C040C000000000L, 0x0302030000000000L, 0x0705070000000000L,
        0x0E0A0E0000000000L, 0x1C141C0000000000L, 0x3828380000000000L, 0x7050700000000000L, 0xE0A0E00000000000L,
        0xC040C00000000000L, 0x0203000000000000L, 0x0507000000000000L, 0x0A0E000000000000L, 0x141C000000000000L,
        0x2838000000000000L, 0x5070000000000000L, 0xA0E0000000000000L, 0x40C0000000000000L
    };

    // Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
    private static long bishopsSee(long from, long occ) {
        long open = ~occ;
        long seen = 0L;
        long ne = from;
        long nw = from;
        long se = from;
        long sw = from;
        while ((ne | nw | se | sw) != 0L) {
            ne = (ne << 9) & ~FILE_A;
            nw = (nw << 7) & ~FILE_H;
            se = (se >>> 7) & ~FILE_A;
            sw = (sw >>> 9) & ~FILE_H;
            seen |= ne | nw | se | sw;
            ne &= open;
            nw &= open;
            se &= open;
            sw &= open;
        }
        return seen;
    }

    private static long rooksSee(long from, long occ) {
        long open = ~occ;
        long seen = 0L;
        long n = from;
        long s = from;
        long e = from;
        long w = from;
        while ((n | s | e | w) != 0L) {
            n = n << 8;
            s = s >>> 8;
            e = (e << 1) & ~FILE_A;
            w = (w >>> 1) & ~FILE_H;
            seen |= n | s | e | w;
            n &= open;
            s &= open;
            e &= open;
            w &= open;
        }
        return seen;
    }

    private static long bishopFrom(int sq, long occ) {
        return bishopsSee(bit(sq), occ);
    }

    private static long rookFrom(int sq, long occ) {
        return rooksSee(bit(sq), occ);
    }

    // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
    private static long slidersOn(int sq, long occ, long bishops, long rooks) {
        long seen = 0L;
        if (bishops != 0L) {
            seen = bishopFrom(sq, occ) & bishops;
        }
        if (rooks != 0L) {
            seen |= rookFrom(sq, occ) & rooks;
        }
        return seen;
    }

    private static long snipersOn(int sq, long bishops, long rooks) {
        return slidersOn(sq, 0L, bishops, rooks);
    }

    // The squares strictly between a and b on one line, and the whole line through them.
    private static long squaresBetween(int a, int b) {
        long slant = bishopFrom(a, bit(b));
        if ((slant & bit(b)) != 0L) {
            return slant & bishopFrom(b, bit(a));
        }
        return rookFrom(a, bit(b)) & rookFrom(b, bit(a));
    }

    private static long lineThrough(int a, int b) {
        long slant = bishopFrom(a, 0L);
        return ((slant & bit(b)) != 0L ? slant & bishopFrom(b, 0L) : rookFrom(a, 0L) & rookFrom(b, 0L)) | bit(a) | bit(b);
    }

    // ==== 4. Attacks ====

    // Every square colour `by` attacks, or defends, with the board occupied as occ.
    private static long attacksOf(long[] bb, int by, long occ) {
        long a = pawnHits(bb[by | PAWN], by == WHITE) | kingFrom[Long.numberOfTrailingZeros(bb[by | KING])];
        long n = bb[by | KNIGHT];
        if (n != 0L) {
            long one = sideways(n);
            long two = sideways2(n);
            a |= (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8);
        }
        long r = bb[by | ROOK] | bb[by | QUEEN];
        long b = bb[by | BISHOP] | bb[by | QUEEN];
        if (r != 0L) {
            a |= rooksSee(r, occ);
        }
        if (b != 0L) {
            a |= bishopsSee(b, occ);
        }
        return a;
    }

    // ==== 5. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private static final int ASK_WHITE = 1;
    private static final int ASK_BLACK = 2;
    private static final int ASK_BOTH = 3;
    private static int askBit(int colour) {
        return colour == WHITE ? ASK_WHITE : ASK_BLACK;
    }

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
        public int side;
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

    private static void takeCensus(long[] b, int side, Census c) {
        c.side = side;
        c.wp = b[WHITE | PAWN];
        c.bp = b[BLACK | PAWN];
        c.wk = b[WHITE | KING];
        c.bk = b[BLACK | KING];
        c.wb = b[WHITE | BISHOP];
        c.bb = b[BLACK | BISHOP];
        c.wTwin = twinSquares(c.wb);
        c.bTwin = twinSquares(c.bb);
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

    // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
    // square (0: none), and the level fails if it can move after all.

    // The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
    // ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
    // enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
    // `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
    // squares it can never step to; block: squares a bishop's line never crosses.
    private static boolean diagonalMeets(int from, long block, long squares) {
        return (bishopFrom(from, block) & squares) != 0L;
    }

    private static long stalemateGuard(long taken, long reach, long shut, long enemyKing, boolean enemyBishops, long block) {
        long guard = 0L;
        while (taken != 0L) {
            int sq = Long.numberOfTrailingZeros(taken);
            long pawn = bit(sq);
            long near = kingFrom[sq];
            long from = near & enemyKing;
            long kings = reach & ~(near | pawn);
            long closed = shut | near | pawn;
            boolean held = true;
            taken &= taken - 1L;
            while (kings != 0L && held) {
                int k = Long.numberOfTrailingZeros(kings);
                kings &= kings - 1L;
                if ((kingFrom[k] & ~closed) != 0L) {
                    held = false;
                } else if (enemyBishops && diagonalMeets(k, block | pawn, from)) {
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
    private static long checkSeed(Census c) {
        boolean white = c.side == WHITE;
        long king = white ? c.wk : c.bk;
        long enemy = white ? c.bk : c.wk;
        long own = white ? c.wp : c.bp;
        long pawns = white ? c.bp : c.wp;
        if ((c.wb | c.bb) != 0L) {
            return king;
        }
        long checking = pawnHits(king, white) & pawns;
        if (checking == 0L) {
            return king;
        }
        long steps = kingFrom[Long.numberOfTrailingZeros(king)] & ~own & ~pawnHits(pawns, !white) & ~kingFrom[Long.numberOfTrailingZeros(enemy)];
        if (steps == 0L || (pawnHits(checking, !white) & own) != 0L) {
            return king;
        }
        return steps;
    }

    // One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static boolean lockLevel(Census c, long frozen, Reach out) {
        long wp = c.wp;
        long bp = c.bp;
        long wk = c.wk;
        long bk = c.bk;
        boolean whiteFrozen = frozen == wk;
        boolean blackFrozen = frozen == bk;
        if (pawnsBreak(fillNorth(wp, ~((bp & ~wk) | frozen)), fillSouth(bp, ~((wp & ~bk) | frozen)))) {
            return false;
        }
        long nearWhite = whiteFrozen ? zone(wk) : 0L;
        long nearBlack = blackFrozen ? zone(bk) : 0L;
        long wSeed = frozen == 0L && c.side == WHITE ? checkSeed(c) : wk;
        long bSeed = frozen == 0L && c.side == BLACK ? checkSeed(c) : bk;
        long wFixed = wp;
        long bFixed = bp;
        long wKing = wSeed;
        long bKing = bSeed;
        long wTake = wSeed;
        long bTake = bSeed;
        long wWall = ALL;
        long bWall = ALL;
        long wGuard = ALL;
        long bGuard = ALL;
        boolean changed = true;
        while (changed) {
            long wWallBefore = wWall;
            long bWallBefore = bWall;
            wWall = (wp & ~(bTake & ~wGuard)) | frozen;
            bWall = (bp & ~(wTake & ~bGuard)) | frozen;
            long wf = wFixed & wWall & south(bWall | wFixed);
            long bf = bFixed & bWall & north(wWall | bFixed);
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break;
            }
            long bHits = sideways(south(bf));
            long wHits = sideways(north(wf));
            long w = wKing;
            long b = bKing;
            long wOpen = ~(wf | bHits | nearBlack);
            long bOpen = ~(bf | wHits | nearWhite);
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
            if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
                return false;   // the frozen king can move
            }
            long bt = takesSouth(bTake | b, bWall);
            long wt = takesNorth(wTake | w, wWall);
            long block = wf | bf;
            long wTaken = wp & bt & wf;
            long bTaken = bp & wt & bf;
            long wg = 0L;
            long bg = 0L;
            if (c.wb == 0L && wTaken != 0L && wp == wf) {
                wg = stalemateGuard(wTaken, w, wf | bHits, b, c.bb != 0L, block);
            }
            if (c.bb == 0L && bTaken != 0L && bp == bf) {
                bg = stalemateGuard(bTaken, b, bf | wHits, w, c.wb != 0L, block);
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
        if ((wGuard | bGuard) != 0L) {   // a king that takes a guarded pawn ends the game: its reach stops there
            long wOpen = ~(wFixed | sideways(south(bFixed)) | nearBlack | (bp & bGuard));
            long bOpen = ~(bFixed | sideways(north(wFixed)) | nearWhite | (wp & wGuard));
            wKing = wSeed;
            bKing = bSeed;
            // both kings' reaches in one loop, two steps a round: a processor works on the two at once
            long wEast = wOpen & ~FILE_A;
            long wWest = wOpen & ~FILE_H;
            long bEast = bOpen & ~FILE_A;
            long bWest = bOpen & ~FILE_H;
            long wSeen = 0L;
            long bSeen = 0L;
            while (((wKing ^ wSeen) | (bKing ^ bSeen)) != 0L) {
                long v = wKing | (wKing << 8) | (wKing >>> 8);
                long u = bKing | (bKing << 8) | (bKing >>> 8);
                wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
                bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
                v = wSeen | (wSeen << 8) | (wSeen >>> 8);
                u = bSeen | (bSeen << 8) | (bSeen >>> 8);
                wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
                bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
            }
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

    // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
    // them: the reachable positions fall into three families by what the pair has done: A, neither has
    // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
    // one does. With k pairs there are 3^k families, each started from the ones a step before it.
    private static final int MAX_PAIRS = 3;

    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    private static final class Family {
        public long wp;
        public long bp;
        public long wall;
        public long wKing;
        public long bKing;
        public long wTake;
        public long bTake;
        public long wBish;
        public long bBish;
        public long wCone;
        public long bCone;
        public long wFixed;
        public long bFixed;
    }

    // lockLevel on a family, in place.
    private static boolean familyLevel(Census c, Family g, long frozen) {
        long wp = g.wp;
        long bp = g.bp;
        long wk = c.wk;
        long bk = c.bk;
        long wall = g.wall | frozen;
        boolean whiteFrozen = frozen == wk;
        boolean blackFrozen = frozen == bk;
        long nearWhite = whiteFrozen ? zone(wk) : 0L;
        long nearBlack = blackFrozen ? zone(bk) : 0L;
        if (pawnsBreak(fillNorth(wp, ~((bp & ~g.wTake) | wall)), fillSouth(bp, ~((wp & ~g.bTake) | wall)))) {
            return false;
        }
        long wFixed = wp;
        long bFixed = bp;
        long wKing = g.wKing;
        long bKing = g.bKing;
        long wTake = g.wTake;
        long bTake = g.bTake;
        long wWall = ALL;
        long bWall = ALL;
        boolean changed = true;
        while (changed) {
            long wWallBefore = wWall;
            long bWallBefore = bWall;
            wWall = (wp & ~bTake) | wall;
            bWall = (bp & ~wTake) | wall;
            long wf = wFixed & wWall & south(bWall | wFixed);
            long bf = bFixed & bWall & north(wWall | bFixed);
            if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
                break;
            }
            long w = wKing;
            long b = bKing;
            long wOpen = ~(wf | sideways(south(bf)) | nearBlack);
            long bOpen = ~(bf | sideways(north(wf)) | nearWhite);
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
            if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
                return false;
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
        long wBish = g.wBish;
        long bBish = g.bBish;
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
                return false;
            }
        }
        g.wKing = wKing;
        g.bKing = bKing;
        g.wTake = wTake;
        g.bTake = bTake;
        g.wBish = wBish;
        g.bBish = bBish;
        g.wCone = wCone;
        g.bCone = bCone;
        g.wFixed = wFixed;
        g.bFixed = bFixed;
        return true;
    }

    // A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
    // that have not moved; they must be fixed.
    private static int familyProves(Census c, Family g, long frozen, long held, int ask) {
        if (!familyLevel(c, g, frozen)) {
            return 0;
        }
        if ((held & ~(g.wFixed | g.bFixed)) != 0L) {
            return 0;
        }
        Reach s = new Reach();
        s.wCone = g.wCone;
        s.bCone = g.bCone;
        s.wKing = g.wKing;
        s.bKing = g.bKing;
        s.wBish = g.wBish;
        s.bBish = g.bBish;
        s.boxed = 0L;
        return ask & ~netLeaksTo(c, s, ask);
    }

    // The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
    private static final byte[] POWER_OF_3 = {
        1, 3, 9, 27
    };
    private static int familiesProve(Census c, Family first, long gaps, int k, long frozen, int ask) {
        // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
        long[] sets = new long[162];
        long[] gap = new long[3];
        for (int i = 0; i < k; i++) {
            gap[i] = bit(Long.numberOfTrailingZeros(gaps));
            gaps &= gaps - 1L;
        }
        sets[0] = first.wKing;
        sets[1] = first.bKing;
        sets[2] = first.wTake;
        sets[3] = first.bTake;
        sets[4] = first.wBish;
        sets[5] = first.bBish;
        for (int f = 1; f < POWER_OF_3[k]; f++) {
            if (ask == 0) {
                return 0;
            }
            Family g = new Family();
            g.wp = c.wp;
            g.bp = c.bp;
            g.wall = 0L;
            g.wKing = 0L;
            g.bKing = 0L;
            g.wTake = 0L;
            g.bTake = 0L;
            g.wBish = 0L;
            g.bBish = 0L;
            long held = 0L;
            int rest = f;
            for (int i = 0; i < k; i++) {
                int state = rest % 3;
                long pawn = state == 1 ? south(gap[i]) : north(gap[i]);
                rest /= 3;
                if (state == 0) {
                    g.wall |= gap[i];
                    held |= south(gap[i]) | north(gap[i]);
                    continue;
                }
                if (state == 1) {
                    g.wp = (g.wp & ~pawn) | gap[i];
                } else {
                    g.bp = (g.bp & ~pawn) | gap[i];
                }
                int from = 6 * (f - state * POWER_OF_3[i]);
                g.wKing |= sets[from] & ~gap[i];
                g.bKing |= sets[from + 1] & ~gap[i];
                g.wTake |= sets[from + 2];
                g.bTake |= sets[from + 3];
                g.wBish |= sets[from + 4] & ~gap[i];
                g.bBish |= sets[from + 5] & ~gap[i];
            }
            ask = familyProves(c, g, frozen, held, ask);
            sets[6 * f] = g.wKing;
            sets[6 * f + 1] = g.bKing;
            sets[6 * f + 2] = g.wTake;
            sets[6 * f + 3] = g.bTake;
            sets[6 * f + 4] = g.wBish;
            sets[6 * f + 5] = g.bBish;
        }
        return ask;
    }

    // A level with open pairs: the families first, then the level itself for the sides family A did not leak
    // to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
    private static int pairsLevel(Census c, long gaps, int k, long frozen, int ask) {
        int rest = ask;
        int proven = 0;
        Reach s = new Reach();
        if (k <= MAX_PAIRS) {
            Family g = new Family();
            g.wp = c.wp;
            g.bp = c.bp;
            g.wall = gaps;
            g.wKing = c.wk;
            g.bKing = c.bk;
            g.wTake = c.wk;
            g.bTake = c.bk;
            g.wBish = c.wb;
            g.bBish = c.bb;
            if (!familyLevel(c, g, frozen)) {
                return 0;
            }
            s.wCone = g.wCone;
            s.bCone = g.bCone;
            s.wKing = g.wKing;
            s.bKing = g.bKing;
            s.wBish = g.wBish;
            s.bBish = g.bBish;
            s.boxed = 0L;
            if (((south(gaps) | north(gaps)) & ~(g.wFixed | g.bFixed)) == 0L) {
                rest = ask & ~netLeaksTo(c, s, ask);
                if (rest != 0) {
                    proven = familiesProve(c, g, gaps, k, frozen, rest);
                }
            }
            rest &= ~proven;
        }
        if (rest != 0 && lockLevel(c, frozen, s)) {
            proven |= rest & ~netLeaksTo(c, s, rest);
        }
        return proven;
    }

    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    private static final class Boxes {
        public long wx;
        public long bx;
        public long wSteps;
        public long bSteps;
        public boolean wkHolds;
        public boolean bkHolds;
    }

    // The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
    private static long boxedSteps(long knights, long rooks, long queens, long own) {
        long straight = rooks | queens;
        long steps = sideways(straight) | north(straight) | south(straight) | diagonal(queens);
        if ((steps & ~own) != 0L) {
            return 0L;
        }
        while (knights != 0L) {
            steps |= knightFrom[Long.numberOfTrailingZeros(knights)];
            knights &= knights - 1L;
        }
        return (steps & ~own) != 0L ? 0L : steps;
    }

    // Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
    // and out of the enemy king's and bishops' reach.
    private static long stillBishops(long b, long held, long enemyReach) {
        long still = b & ~enemyReach;
        long last = 0L;
        while (still != last) {
            long m = still;
            last = still;
            while (m != 0L) {
                long one = bit(Long.numberOfTrailingZeros(m));
                m &= m - 1L;
                if ((diagonal(one) & ~(held | last)) != 0L) {
                    still &= ~one;
                }
            }
        }
        return still;
    }

    // One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
    private static boolean boxedLevel(Census c, Boxes x, long frozen, Reach out) {
        long wp = c.wp;
        long bp = c.bp;
        long wk = c.wk;
        long bk = c.bk;
        long wx = x.wx;
        long bx = x.bx;
        boolean whiteFrozen = frozen == wk;
        boolean blackFrozen = frozen == bk;
        long nearWhite = whiteFrozen ? zone(wk) : 0L;
        long nearBlack = blackFrozen ? zone(bk) : 0L;
        long wCone = wp;
        long bCone = bp;
        long wFixed = wp;
        long bFixed = bp;
        long wKing = wk;
        long bKing = bk;
        long wBish = c.wb;
        long bBish = c.bb;
        long wTake = wk;
        long bTake = bk;
        boolean changed = true;
        while (changed) {
            long wBoxed = wx & ~(bKing | bBish);
            long bBoxed = bx & ~(wKing | wBish);
            long walls = frozen | wBoxed | bBoxed;
            long wWall = (wp & ~bTake) | walls;
            long bWall = (bp & ~wTake) | walls;
            long wf = wFixed & wWall & south(bWall | wFixed);
            long bf = bFixed & bWall & north(wWall | bFixed);
            long wc = fillNorth(wCone, ~bWall);
            long bc = fillSouth(bCone, ~wWall);
            long wStill = stillBishops(c.wb, wf | wBoxed, bKing | bBish);
            long bStill = stillBishops(c.bb, bf | bBoxed, wKing | wBish);
            long w = wKing;
            long b = bKing;
            long wb = wBish;
            long bb = bBish;
            long open = ~(wf | bf);
            long wOpen = ~(wf | sideways(south(bf)) | nearBlack | wBoxed | wStill);
            long bOpen = ~(bf | sideways(north(wf)) | nearWhite | bBoxed | bStill);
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
            // and both sides' bishops
            long openEast = open & ~FILE_A;
            long openWest = open & ~FILE_H;
            long wbSeen = 0L;
            long bbSeen = 0L;
            while (((wb ^ wbSeen) | (bb ^ bbSeen)) != 0L) {
                long v = (wb << 8) | (wb >>> 8);
                long u = (bb << 8) | (bb >>> 8);
                wbSeen = wb | ((v << 1) & openEast) | ((v >>> 1) & openWest);
                bbSeen = bb | ((u << 1) & openEast) | ((u >>> 1) & openWest);
                v = (wbSeen << 8) | (wbSeen >>> 8);
                u = (bbSeen << 8) | (bbSeen >>> 8);
                wb = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
                bb = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
            }
            long bt = takesSouth(bTake | b, bWall);
            long wt = takesNorth(wTake | w, wWall);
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
        long wLast = wx & ~(bKing | bBish);
        long bLast = bx & ~(wKing | wBish);
        if (pawnsBreak(wCone, bCone)) {
            return false;
        }
        if (((north(sideways(wCone)) & bx) | (south(sideways(bCone)) & wx)) != 0L) {
            return false;   // a pawn can take one
        }
        if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
            return false;
        }
        if (((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0L) {
            return false;
        }
        // does every step square stay held?
        long wHeld = wFixed | wLast | stillBishops(c.wb, wFixed | wLast, bKing | bBish) | (whiteFrozen && x.wkHolds ? wk : 0L);
        long bHeld = bFixed | bLast | stillBishops(c.bb, bFixed | bLast, wKing | wBish) | (blackFrozen && x.bkHolds ? bk : 0L);
        if (((x.wSteps & ~wHeld) | (x.bSteps & ~bHeld)) != 0L) {
            return false;
        }
        out.wCone = wCone;
        out.bCone = bCone;
        out.wKing = wKing;
        out.bKing = bKing;
        out.wBish = wBish;
        out.bBish = bBish;
        out.boxed = wx | bx;
        return true;
    }

    // A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
    private static boolean rookOrQueenFree(long[] b) {
        long w = b[WHITE | ROOK] | b[WHITE | QUEEN];
        long v = b[BLACK | ROOK] | b[BLACK | QUEEN];
        return ((sideways(w) & ~b[WHITE]) | (sideways(v) & ~b[BLACK])) != 0L;
    }

    // The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
    private static int boxedTest(long[] b, int side, int castling, int ask) {
        long wk = b[WHITE | KING];
        long bk = b[BLACK | KING];
        long none = 0L;
        Boxes x = new Boxes();
        x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN];
        x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
        // A frozen king may hold a step only without a castling right left, and not where a castling leaves
        // it beside its rook (the tests are not asked after a castling).
        x.wkHolds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & bit(6)) >>> 1) | ((wk & bit(2)) << 1))) == 0L;
        x.bkHolds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & bit(62)) >>> 1) | ((bk & bit(58)) << 1))) == 0L;
        x.wSteps = boxedSteps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wkHolds ? none : wk));
        if (x.wx != 0L && x.wSteps == 0L) {
            return 0;
        }
        x.bSteps = boxedSteps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bkHolds ? none : bk));
        if (x.bx != 0L && x.bSteps == 0L) {
            return 0;
        }
        Census c = new Census();
        takeCensus(b, side, c);
        long held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
        int open = ask;
        Reach s = new Reach();
        for (int i = 0; i < 3; i++) {
            if (open == 0) {
                break;
            }
            long frozen = i == 0 ? 0L : i == 1 ? wk : bk;
            long own = i == 1 ? x.wx | c.wb : x.bx | c.bb;
            if (frozen != 0L && (kingFrom[Long.numberOfTrailingZeros(frozen)] & ~(held | own)) != 0L) {
                continue;
            }
            if (boxedLevel(c, x, frozen, s)) {
                open = netLeaksTo(c, s, open);
            }
        }
        return ask & ~open;
    }

    // The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
    // no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
    private static boolean materStuck(long[] b, int flagged) {
        int mater = flagged ^ WHITE;
        boolean white = flagged == WHITE;
        long pawns = b[flagged | PAWN];
        long king = b[flagged | KING];
        long enemyPawns = b[mater | PAWN];
        long enemyKing = b[mater | KING];
        long occ = pawns | king | enemyPawns | enemyKing;
        long up = ahead(pawns, white);
        long enemyUp = ahead(enemyPawns, !white);
        if ((enemyUp & ~occ) != 0L && (up & ~occ) != 0L) {
            return false;
        }
        long hits = pawnHits(pawns, white);
        long enemyHits = pawnHits(enemyPawns, !white);
        if ((hits & (enemyPawns | enemyKing)) != 0L) {
            return false;   // a capture is left
        }
        long one = up & ~occ;
        long two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
        long pushes = one | two;
        long near = kingFrom[Long.numberOfTrailingZeros(enemyKing)];
        long steps = kingFrom[Long.numberOfTrailingZeros(king)] & ~pawns & ~enemyHits & ~near;
        boolean check = (king & enemyHits) != 0L;
        if (check && steps == 0L) {
            return false;   // mated now
        }
        boolean stays = pushes != 0L && !check;   // a pawn moves instead: the king stays
        if (steps == 0L && !stays) {
            return true;   // stalemate now
        }
        long covered = stays ? kingFrom[Long.numberOfTrailingZeros(king)] : ALL;   // next to the king wherever it goes
        long m = steps;
        while (m != 0L) {
            covered &= kingFrom[Long.numberOfTrailingZeros(m)];
            m &= m - 1L;
        }
        if ((enemyUp & ~(pawns | enemyPawns | enemyKing | (steps == 0L ? king : 0L))) != 0L) {
            return false;   // a pawn may be freed
        }
        if ((enemyHits & pawns) != 0L) {
            return false;   // or take one
        }
        long blocked = pawns & ahead(up & occ, !white);   // these pawns keep their attacks
        if ((near & ~(enemyPawns | pawnHits(blocked, white) | covered)) != 0L) {
            return false;
        }
        if ((pushes & (enemyHits | near)) != 0L) {
            return false;   // a push opens a capture
        }
        return (two & sideways(enemyPawns)) == 0L;   // no en passant
    }

    // The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
    // move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
    // this one.
    private static boolean forcedStep(long[] b, int side, long[] after) {
        int them = side ^ WHITE;
        boolean white = side == WHITE;
        long king = b[side | KING];
        long own = b[side | PAWN];
        long enemies = b[them | PAWN];
        long checking = pawnHits(king, white) & enemies;
        long step = kingFrom[Long.numberOfTrailingZeros(king)] & ~own & ~pawnHits(enemies, !white) & ~kingFrom[Long.numberOfTrailingZeros(b[them | KING])];
        if (step == 0L || several(step) || (pawnHits(checking, !white) & own) != 0L) {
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
    private static int oneLevel(Census c, long gaps, long frozen, int open) {
        if (gaps != 0L) {
            return open & ~pairsLevel(c, gaps, Long.bitCount(gaps), frozen, open);
        }
        Reach s = new Reach();
        if (!lockLevel(c, frozen, s)) {
            return open;
        }
        return netLeaksTo(c, s, open);
    }

    // The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
    // frozen at first, then White's, then Black's.
    private static int simpleTest(long[] b, int side, int ask) {
        Census c = new Census();
        takeCensus(b, side, c);
        long gaps = north(c.wp) & south(c.bp) & ~(c.wp | c.bp);
        int open = oneLevel(c, gaps, 0L, ask);
        if (open != 0) {
            long held = c.wp | c.bp | sideways(north(c.wp) | south(c.bp));
            if ((kingFrom[Long.numberOfTrailingZeros(c.wk)] & ~held) == 0L) {
                open = oneLevel(c, gaps, c.wk, open);
            }
            if (open != 0 && (kingFrom[Long.numberOfTrailingZeros(c.bk)] & ~held) == 0L) {
                open = oneLevel(c, gaps, c.bk, open);
            }
            if ((open & askBit(side)) != 0 && (c.wb | c.bb) == 0L && materStuck(b, side)) {
                open &= ~askBit(side);
            }
        }
        return ask & ~open;
    }

    // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
    private static int lockBoard(long[] b, int side, int castling, int ask) {
        long bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP];
        long simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops;
        if ((b[WHITE] | b[BLACK]) != simple) {
            return rookOrQueenFree(b) ? 0 : boxedTest(b, side, castling, ask);
        }
        if (bishops == 0L && (pawnHits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0L) {
            long[] after = new long[16];
            if (forcedStep(b, side, after)) {
                return simpleTest(after, side ^ WHITE, ask);
            }
        }
        return simpleTest(b, side, ask);
    }

    // ==== 6. The stuck mater and the stalemated side, move by move ====

    // With the side asked about to move and a mater of a king and pawns: does every legal move of that side
    // leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
    // mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
    // whatever the mater plays, the side asked about (a king and pawns) is stalemated.

    // Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
    // behind a double step just made (64: none). An en passant capture counts even where a pin along
    // the rank forbids it, so "none" is always right.
    private static boolean canMove(long[] b, int mover, int enPassant) {
        int other = mover ^ WHITE;
        boolean white = mover == WHITE;
        long pawns = b[mover | PAWN];
        long king = b[mover | KING];
        long occ = b[WHITE] | b[BLACK];
        int k = Long.numberOfTrailingZeros(king);
        long steps = kingFrom[k] & ~b[mover];
        if (steps != 0L && (steps & ~attacksOf(b, other, occ & ~king)) != 0L) {
            return true;
        }
        if (pawns == 0L) {
            return false;
        }
        long bishops = b[other | BISHOP] | b[other | QUEEN];
        long rooks = b[other | ROOK] | b[other | QUEEN];
        long checking = (pawnHits(king, white) & b[other | PAWN]) | (knightFrom[k] & b[other | KNIGHT]) | slidersOn(k, occ, bishops, rooks);
        if (several(checking)) {
            return false;
        }
        long evade = checking == 0L ? ALL : squaresBetween(k, Long.numberOfTrailingZeros(checking)) | checking;
        long pinned = 0L;
        long snipers = snipersOn(k, bishops, rooks);
        while (snipers != 0L) {
            long onLine = squaresBetween(k, Long.numberOfTrailingZeros(snipers)) & occ;
            snipers &= snipers - 1L;
            if (onLine != 0L && !several(onLine)) {
                pinned |= onLine & pawns;
            }
        }
        long passant = enPassant < 64 ? bit(enPassant) : 0L;
        while (pawns != 0L) {
            int from = Long.numberOfTrailingZeros(pawns);
            long pawn = bit(from);
            long one = ahead(pawn, white) & ~occ;
            long two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
            long hits = pawnHits(pawn, white);
            long line = (pinned & pawn) != 0L ? lineThrough(k, from) : ALL;
            long capture = hits & passant & line;
            pawns &= pawns - 1L;
            if (((one | two | (hits & b[other])) & line & evade) != 0L) {
                return true;
            }
            // an en passant capture answers the check of the pawn it takes too
            if (capture != 0L && (checking == 0L || ((ahead(capture, !white) & checking) | (evade & capture)) != 0L)) {
                return true;
            }
        }
        return false;
    }

    // After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
    // a legal move? With quiet, a move that gives check counts as one that leaves it a move.
    private static boolean leavesAMove(long[] b, int side, int from, int to, int kind, int now, boolean two, boolean enPassant, boolean quiet) {
        int mater = side ^ WHITE;
        long[] after = new long[16];
        long t = bit(to);
        long taken = enPassant ? ahead(t, mater == WHITE) : t & b[mater];
        for (int i = 0; i < 16; i++) {
            after[i] = b[i];
        }
        after[side | kind] ^= bit(from);
        after[side] ^= bit(from) | t;
        after[mater | PAWN] &= ~taken;
        after[mater] &= ~taken;
        after[side | now] |= t;
        if (canMove(after, mater, two ? (from + to) >> 1 : 64)) {
            return true;
        }
        return quiet && (attacksOf(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0L;
    }

    // Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
    // quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
    // (false) with a castling right of side's, or where no single move can mend what is open.
    private static final byte[] PIECE_KINDS = {
        KNIGHT, BISHOP, ROOK, QUEEN
    };
    private static boolean everyMoveSticks(long[] b, int side, int castling, int enPassant, boolean quiet, boolean noneIsRight) {
        int mater = side ^ WHITE;
        boolean white = side == WHITE;
        long enemyPawns = b[mater | PAWN];
        long enemyKing = b[mater | KING];
        long own = b[side];
        long king = b[side | KING];
        long occ = b[WHITE] | b[BLACK];
        if (b[mater] != (enemyPawns | enemyKing)) {
            return false;
        }
        if ((castling & (white ? 3 : 12)) != 0) {
            return false;
        }
        long enemyHits = pawnHits(enemyPawns, !white);
        if (!quiet && (several(ahead(enemyPawns, !white) & ~occ) || several(enemyHits & own))) {
            return false;
        }
        long checking = pawnHits(king, white) & enemyPawns;
        boolean check = checking != 0L;
        boolean twice = several(checking);
        boolean any = false;
        if (twice && !quiet) {
            return false;
        }
        long allowed = !check ? ALL : twice ? 0L : checking;   // in check: the king's steps, and taking the checking pawn
        int k = Long.numberOfTrailingZeros(king);
        long targets = kingFrom[k] & ~own & ~enemyHits & ~kingFrom[Long.numberOfTrailingZeros(enemyKing)];
        while (targets != 0L) {
            any = true;
            if (leavesAMove(b, side, k, Long.numberOfTrailingZeros(targets), KING, KING, false, false, quiet)) {
                return false;
            }
            targets &= targets - 1L;
        }
        for (int i = 0; i < 4; i++) {
            int kind = PIECE_KINDS[i];
            long pieces = b[side | kind];
            while (pieces != 0L) {
                int from = Long.numberOfTrailingZeros(pieces);
                pieces &= pieces - 1L;
                targets = 0L;
                if (kind == KNIGHT) {
                    targets = knightFrom[from];
                }
                if (kind == BISHOP || kind == QUEEN) {
                    targets |= bishopFrom(from, occ);
                }
                if (kind == ROOK || kind == QUEEN) {
                    targets |= rookFrom(from, occ);
                }
                targets &= ~own & allowed;
                while (targets != 0L) {
                    any = true;
                    if (leavesAMove(b, side, from, Long.numberOfTrailingZeros(targets), kind, kind, false, false, quiet)) {
                        return false;
                    }
                    targets &= targets - 1L;
                }
            }
        }
        long passant = enPassant == NO_SQUARE ? 0L : bit(enPassant);
        long pawns = b[side | PAWN];
        if (check && (twice || (ahead(passant, !white) & checking) == 0L)) {
            passant = 0L;
        }
        while (pawns != 0L) {
            int from = Long.numberOfTrailingZeros(pawns);
            long hits = pawnHits(bit(from), white);
            long one = check ? 0L : ahead(bit(from), white) & ~occ;
            long two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
            pawns &= pawns - 1L;
            targets = one | two | (hits & b[mater] & allowed) | (hits & passant);
            while (targets != 0L) {
                int to = Long.numberOfTrailingZeros(targets);
                any = true;
                targets &= targets - 1L;
                if (to < 8 || to > 55) {
                    for (int i = 0; i < 4; i++) {
                        if (leavesAMove(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)) {
                            return false;
                        }
                    }
                } else if (leavesAMove(b, side, from, to, PAWN, PAWN, (two & bit(to)) != 0L, (hits & passant & bit(to)) != 0L, quiet)) {
                    return false;
                }
            }
        }
        return any || (quiet ? noneIsRight : !check);
    }

    // The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
    // has none or more than one.
    private static int onlyMove(long[] b, int side) {
        int other = side ^ WHITE;
        int move = -1;
        boolean white = side == WHITE;
        long pawns = b[side | PAWN];
        long king = b[side | KING];
        long occ = b[WHITE] | b[BLACK];
        int k = Long.numberOfTrailingZeros(king);
        long steps = kingFrom[k] & ~b[side];
        if (steps != 0L) {
            steps &= ~attacksOf(b, other, occ & ~king);
        }
        if (several(steps)) {
            return -1;
        }
        if (steps != 0L) {
            move = k | (Long.numberOfTrailingZeros(steps) << 6);
        }
        long bishops = b[other | BISHOP] | b[other | QUEEN];
        long rooks = b[other | ROOK] | b[other | QUEEN];
        long checking = (pawnHits(king, white) & b[other | PAWN]) | (knightFrom[k] & b[other | KNIGHT]) | slidersOn(k, occ, bishops, rooks);
        if (several(checking)) {
            return move;
        }
        long evade = checking == 0L ? ALL : squaresBetween(k, Long.numberOfTrailingZeros(checking)) | checking;
        long pinned = 0L;
        long snipers = snipersOn(k, bishops, rooks);
        while (snipers != 0L) {
            long onLine = squaresBetween(k, Long.numberOfTrailingZeros(snipers)) & occ;
            snipers &= snipers - 1L;
            if (onLine != 0L && !several(onLine)) {
                pinned |= onLine & pawns;
            }
        }
        while (pawns != 0L) {
            int from = Long.numberOfTrailingZeros(pawns);
            long pawn = bit(from);
            long one = ahead(pawn, white) & ~occ;
            long two = ahead(one & (white ? RANK_3 : RANK_6), white) & ~occ;
            long targets = (one | two | (pawnHits(pawn, white) & b[other])) & evade;
            pawns &= pawns - 1L;
            if ((pinned & pawn) != 0L) {
                targets &= lineThrough(k, from);
            }
            if (targets == 0L) {
                continue;
            }
            if (move >= 0 || several(targets) || (targets & (RANK_1 | RANK_8)) != 0L) {
                return -1;   // a promotion is four moves
            }
            move = from | (Long.numberOfTrailingZeros(targets) << 6);
        }
        return move;
    }

    // The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
    // moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
    // en passant right.
    private static boolean stalematedOn(long[] b, int side, int castling, int flagged) {
        int mater = flagged ^ WHITE;
        if (b[flagged] != (b[flagged | PAWN] | b[flagged | KING])) {
            return false;
        }
        if ((b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0L) {
            return false;
        }
        if (side == mater) {
            return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false);
        }
        int move = onlyMove(b, flagged);
        if (move < 0) {
            return false;
        }
        int from = move & 63;
        int to = move >> 6;
        long f = bit(from);
        long t = bit(to);
        long[] after = new long[16];
        for (int i = 0; i < 16; i++) {
            after[i] = b[i];
        }
        after[mater | PAWN] &= ~t;
        after[mater | BISHOP] &= ~t;
        after[mater] &= ~t;
        after[flagged | ((b[flagged | KING] & f) != 0L ? KING : PAWN)] ^= f | t;
        after[flagged] ^= f | t;
        boolean two = (b[flagged | PAWN] & f) != 0L && (to == from + 16 || from == to + 16);
        return everyMoveSticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
    }

    // ==== 7. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private static boolean kingsStand(Pieces p) {
        if (p.whiteKing == 0L || p.blackKing == 0L || several(p.whiteKing) || several(p.blackKing)) {
            return false;
        }
        return (zone(p.whiteKing) & p.blackKing) == 0L;
    }

    // The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
    private static void writeBoards(Pieces p, long[] b) {
        b[WHITE | PAWN] = p.whitePawns;
        b[BLACK | PAWN] = p.blackPawns;
        b[WHITE | KING] = p.whiteKing;
        b[BLACK | KING] = p.blackKing;
        b[WHITE | BISHOP] = p.whiteBishops;
        b[BLACK | BISHOP] = p.blackBishops;
        b[WHITE | KNIGHT] = p.whiteKnights;
        b[BLACK | KNIGHT] = p.blackKnights;
        b[WHITE | ROOK] = p.whiteRooks;
        b[BLACK | ROOK] = p.blackRooks;
        b[WHITE | QUEEN] = p.whiteQueens;
        b[BLACK | QUEEN] = p.blackQueens;
        b[WHITE] = p.whitePawns | p.whiteKing | p.whiteBishops | p.whiteKnights | p.whiteRooks | p.whiteQueens;
        b[BLACK] = p.blackPawns | p.blackKing | p.blackBishops | p.blackKnights | p.blackRooks | p.blackQueens;
    }

    // Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
    // stalemated flagged side.
    private static int provenSides(Pieces p, int ask, boolean locks, boolean stalemates) {
        if (p.enPassant || !kingsStand(p)) {
            return 0;
        }
        long[] b = new long[16];
        writeBoards(p, b);
        int side = p.whiteToMove ? WHITE : BLACK;
        int castling = (p.whiteCastles ? 3 : 0) | (p.blackCastles ? 12 : 0);
        int proven = locks ? lockBoard(b, side, castling, ask) : 0;
        if (stalemates) {
            if ((ask & ~proven & ASK_WHITE) != 0 && stalematedOn(b, side, castling, WHITE)) {
                proven |= ASK_WHITE;
            }
            if ((ask & ~proven & ASK_BLACK) != 0 && stalematedOn(b, side, castling, BLACK)) {
                proven |= ASK_BLACK;
            }
        }
        return proven;
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static boolean cannotBeMated(Pieces p, boolean white) {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK, true, true) != 0;
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static int neverMated(Pieces p) {
        return provenSides(p, ASK_BOTH, true, true);
    }

    // Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    // stalemated flagged side.
    public static boolean locked(Pieces p, boolean white) {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK, true, false) != 0;
    }

    public static boolean stalematedFlagged(Pieces p, boolean white) {
        return provenSides(p, white ? ASK_WHITE : ASK_BLACK, false, true) != 0;
    }

    // ==== 8. A FEN's pieces ====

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

    // A letter of the castling field: does it name a right whose king and rook stand in place?
    private static boolean rightStands(Pieces p, int c, boolean white) {
        long king = white ? p.whiteKing & RANK_1 : p.blackKing & RANK_8;
        long rooks = white ? p.whiteRooks & RANK_1 : p.blackRooks & RANK_8;
        if (king == 0L) {
            return false;
        }
        int up = white ? c : c - 32;
        int kingFile = Long.numberOfTrailingZeros(king) & 7;
        while (rooks != 0L) {
            int file = Long.numberOfTrailingZeros(rooks) & 7;
            rooks &= rooks - 1L;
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
        p.whiteKnights = sets[6];
        p.blackKnights = sets[7];
        p.whiteRooks = sets[8];
        p.blackRooks = sets[9];
        p.whiteQueens = sets[10];
        p.blackQueens = sets[11];
        return nextField(text, n, i);
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    private static void readFields(Pieces p, byte[] text, int n, int from) {
        boolean white = from >= n || text[from] != 'b';
        int i = nextField(text, n, from);
        p.whiteToMove = white;
        while (i < n && text[i] != ' ') {
            int c = text[i];
            i++;
            if (c >= 'A' && c <= 'Z' && rightStands(p, c, true)) {
                p.whiteCastles = true;
            }
            if (c >= 'a' && c <= 'z' && rightStands(p, c, false)) {
                p.blackCastles = true;
            }
        }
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
