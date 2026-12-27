// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A long is a set of squares, bit 0 = a1.
import java.nio.charset.StandardCharsets;
import java.util.Arrays;

public final class Mateless {
    private Mateless() { }

    // ==== 1. Pieces, colours, squares ====

    // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
    public static final int BLACK = 0;
    public static final int WHITE = 8;
    public static final int PAWN = 1;
    public static final int KING = 2;
    public static final int QUEEN = 3;
    public static final int KNIGHT = 4;
    public static final int ROOK = 5;
    public static final int BISHOP = 6;
    public static final int NO_SQUARE = -1;
    public static final int MAX_MOVES = 256;

    // A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
    public static final int FLAG_CASTLE = 1;
    public static final int FLAG_EN_PASSANT = 2;
    public static final int FLAG_DOUBLE = 4;
    public static final int FLAG_PROMOTION = 8;
    private static final byte[] PROMOTIONS = {
        QUEEN, ROOK, BISHOP, KNIGHT
    };

    // ==== 2. Bitboards ====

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

    // The tables, filled once by buildTables.
    private static final long[] knightFrom = new long[64];
    private static final long[] kingFrom = new long[64];
    private static final long[] whitePawnFrom = new long[64];
    private static final long[] blackPawnFrom = new long[64];
    private static final long[] between = new long[4096];   // [a << 6 | b]: the squares strictly between a and b on one line
    private static final long[] lineOf = new long[4096];   // the whole line through a and b
    private static final long[] rookMask = new long[64];
    private static final long[] bishopMask = new long[64];
    private static final int[] rookShift = new int[64];
    private static final int[] bishopShift = new int[64];
    private static final int[] rookAt = new int[64];
    private static final int[] bishopAt = new int[64];
    private static final long[] sliderFrom = new long[107648];   // the magic bitboards' attack sets, rooks and bishops
    private static final long[] rookOpen = new long[64];   // on an empty board
    private static final long[] bishopOpen = new long[64];
    private static final byte[] bitsIn = new byte[512];   // how many bits a number below 512 has
    private static boolean tablesBuilt = false;

    // Magic numbers, found once by random search; building the tables checks every one of them.
    private static final long[] ROOK_MAGIC = {
        0x1080004008801020L, 0x0840092002C03000L, 0x1900200010400900L, 0x0880100008000480L, 0x4200100420080200L,
        0x8100020100080400L, 0x0200040110886200L, 0x0200008040220411L, 0x0404800084400220L, 0x0000401000402000L,
        0x0086001081220440L, 0x0408800800100280L, 0x000A001201040820L, 0x8848800200840080L, 0x4001000100040200L,
        0x0442000102105084L, 0x9080010020804100L, 0x0040404000201009L, 0x0000808010002009L, 0x2200090021D00100L,
        0x0008008008040080L, 0x0004004002010040L, 0x0011040008015042L, 0x00000A0001768104L, 0x0000800080204009L,
        0x2010004140002001L, 0x9800200280100080L, 0x1000100080080080L, 0x0442000A00049020L, 0x2100040080020080L,
        0x0800120400900148L, 0x0010040A00128541L, 0x2800804000800030L, 0x1010002000400041L, 0x4000200011004100L,
        0x0610008410800800L, 0x0400802402800800L, 0xC100020080800400L, 0x0002000802000401L, 0x0182085882000401L,
        0x0220204000808000L, 0x2860100040024022L, 0x0001002004110040L, 0x99101042000A0020L, 0x0004080004008080L,
        0x0010040002008080L, 0x2012004881020004L, 0x8300842444820011L, 0x0088403882010200L, 0x0820400080210100L,
        0x0110910040A00300L, 0x0801100280080480L, 0x0242009008200600L, 0x1002000489500200L, 0x0040800200010080L,
        0x0091800041000080L, 0x0000209300488001L, 0x04C1002414824001L, 0x020020000B001041L, 0x7000100004200901L,
        0x8002002004100802L, 0x30010002084C0007L, 0x0888221800813004L, 0x4000002840840112L
    };
    private static final long[] BISHOP_MAGIC = {
        0xA010041108003100L, 0x006082020A002900L, 0x6810010619200000L, 0x08281A0520000408L, 0x0001104001000400L,
        0x0018901008048400L, 0x00040A0210245280L, 0x000200210808A402L, 0x9140048410821200L, 0x0800091010820041L,
        0x20504804832202C0L, 0x0100091401081000L, 0x8021011140000012L, 0x0810020804450400L, 0x208B0542109008A2L,
        0x0080084A08040204L, 0x0040E2A80811244CL, 0x2505022008008108L, 0x0430220100420040L, 0x010A040420220040L,
        0x1105000290400000L, 0x0093001200822120L, 0x4000A62048043004L, 0x280120048A015004L, 0x006090002A020814L,
        0x44042000240800D0L, 0x01102800040A4400L, 0x1004080080220040L, 0x0001001011004024L, 0x0010044000805040L,
        0x0914041200820100L, 0x0004821012821480L, 0x0024040500C05021L, 0x0088611002080200L, 0x0116080A00040020L,
        0x4000020080080080L, 0x2450450140840040L, 0x0000880201484100L, 0x0222020404020092L, 0x8081110600002E00L,
        0x2842101105000801L, 0x1100809008001025L, 0x00020202221C0400L, 0x0422014022009020L, 0x0210046102100C00L,
        0xC004008082029102L, 0x00AA461801101200L, 0x0404080080201108L, 0x020542108C205002L, 0x0410544804100100L,
        0x0040910841100000L, 0x0400200042021100L, 0x00004204850400C0L, 0x0200100410A42102L, 0x1040020801210102L,
        0x0805040410420000L, 0x2884804130100200L, 0x800C262201242000L, 0x1058000194108800L, 0x0014221054420204L,
        0x0104000012A02200L, 0x0200881003300100L, 0x0140400202840100L, 0x0402020801010201L
    };
    private static long rookFrom(int sq, long occ) {
        return sliderFrom[rookAt[sq] + ((int) (((occ & rookMask[sq]) * ROOK_MAGIC[sq]) >>> rookShift[sq]))];
    }

    private static long bishopFrom(int sq, long occ) {
        return sliderFrom[bishopAt[sq] + ((int) (((occ & bishopMask[sq]) * BISHOP_MAGIC[sq]) >>> bishopShift[sq]))];
    }

    // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
    private static long slidersOn(int sq, long occ, long bishops, long rooks) {
        return (bishopFrom(sq, occ) & bishops) | (rookFrom(sq, occ) & rooks);
    }

    private static long snipersOn(int sq, long bishops, long rooks) {
        return (bishopOpen[sq] & bishops) | (rookOpen[sq] & rooks);
    }

    private static long squaresBetween(int a, int b) {
        return between[(a << 6) | b];
    }

    private static long lineThrough(int a, int b) {
        return lineOf[(a << 6) | b];
    }

    private static boolean onBoard(int file, int rank) {
        return file >= 0 && file < 8 && rank >= 0 && rank < 8;
    }

    // The squares from sq on in one direction, up to and with the first one of occ.
    private static long ray(int sq, int df, int dr, long occ) {
        long w = 0L;
        int f = (sq & 7) + df;
        int r = (sq >> 3) + dr;
        while (onBoard(f, r)) {
            long b = bit(8 * r + f);
            w |= b;
            if ((occ & b) != 0L) {
                break;
            }
            f += df;
            r += dr;
        }
        return w;
    }

    private static long rookRays(int sq, long occ) {
        return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ);
    }

    private static long bishopRays(int sq, long occ) {
        return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ);
    }

    // The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
    private static int fillMagic(int sq, boolean rook, int at) {
        long fileEnds = RANK_1 | RANK_8;
        long rankEnds = FILE_A | FILE_H;
        long edges = (fileEnds & ~(RANK_1 << (sq & 56))) | (rankEnds & ~(FILE_A << (sq & 7)));
        long mask = (rook ? rookRays(sq, 0L) : bishopRays(sq, 0L)) & ~edges;
        long magic = rook ? ROOK_MAGIC[sq] : BISHOP_MAGIC[sq];
        long occ = 0L;
        int bits = Long.bitCount(mask);
        int size = 1 << bits;
        for (int i = 0; i < size; i++) {
            long set = rook ? rookRays(sq, occ) : bishopRays(sq, occ);
            int slot = at + ((int) ((occ * magic) >>> (64 - bits)));
            if (sliderFrom[slot] != 0L && sliderFrom[slot] != set) {
                throw new IllegalStateException("a magic number is wrong");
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

    private static void buildTables() {
        if (tablesBuilt) {
            return;
        }
        int at = 0;
        for (int i = 1; i < 512; i++) {
            bitsIn[i] = (byte) (bitsIn[i >> 1] + (i & 1));
        }
        for (int sq = 0; sq < 64; sq++) {
            long b = bit(sq);
            long one = sideways(b);
            long two = sideways2(b);
            knightFrom[sq] = (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8);
            kingFrom[sq] = zone(b) & ~b;
            whitePawnFrom[sq] = sideways(b << 8);
            blackPawnFrom[sq] = sideways(b >>> 8);
        }
        for (int sq = 0; sq < 64; sq++) {
            at = fillMagic(sq, true, at);
        }
        for (int sq = 0; sq < 64; sq++) {
            at = fillMagic(sq, false, at);
        }
        for (int sq = 0; sq < 64; sq++) {
            rookOpen[sq] = rookFrom(sq, 0L);
            bishopOpen[sq] = bishopFrom(sq, 0L);
        }
        for (int a = 0; a < 64; a++) {
            for (int b = 0; b < 64; b++) {
                long ab = bit(a) | bit(b);
                if ((rookOpen[a] & bit(b)) != 0L) {
                    between[(a << 6) | b] = rookFrom(a, ab) & rookFrom(b, ab);
                    lineOf[(a << 6) | b] = (rookOpen[a] & rookOpen[b]) | ab;
                }
                if ((bishopOpen[a] & bit(b)) != 0L) {
                    between[(a << 6) | b] = bishopFrom(a, ab) & bishopFrom(b, ab);
                    lineOf[(a << 6) | b] = (bishopOpen[a] & bishopOpen[b]) | ab;
                }
            }
        }
        tablesBuilt = true;
    }

    // ==== 3. The position ====

    public static final class Position {
        public final long[] bb = new long[16];   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
        public int side;   // the side to move
        public int enPassant;   // the en passant square, only while a legal capture onto it exists
        public int halfmove;   // plies since the last capture or pawn move
        public int castling;   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
        public final byte[] board = new byte[64];   // the man on each square
        public final byte[] rightsAt = new byte[64];   // the rights lost when a man leaves or lands on a square
        public final byte[] castlingRook = new byte[4];   // the square of each right's rook
    }

    private static long men(Position p, int man) {
        return p.bb[man];
    }

    private static long occupied(Position p) {
        return p.bb[WHITE] | p.bb[BLACK];
    }

    private static int kingSquare(Position p, int colour) {
        return Long.numberOfTrailingZeros(p.bb[colour | KING]);
    }

    private static void copyPosition(Position to, Position from) {
        to.side = from.side;
        to.enPassant = from.enPassant;
        to.halfmove = from.halfmove;
        to.castling = from.castling;
        for (int i = 0; i < 16; i++) {
            to.bb[i] = from.bb[i];
        }
        for (int i = 0; i < 64; i++) {
            to.board[i] = from.board[i];
        }
        for (int i = 0; i < 64; i++) {
            to.rightsAt[i] = from.rightsAt[i];
        }
        for (int i = 0; i < 4; i++) {
            to.castlingRook[i] = from.castlingRook[i];
        }
    }

    // ==== 4. Attacks ====

    // Does colour `by` attack sq, with the board occupied as occ?
    private static boolean attackedBy(Position p, int sq, int by, long occ) {
        long pawn = by == WHITE ? blackPawnFrom[sq] : whitePawnFrom[sq];
        if ((pawn & men(p, by | PAWN)) != 0L) {
            return true;
        }
        if ((knightFrom[sq] & men(p, by | KNIGHT)) != 0L) {
            return true;
        }
        if ((kingFrom[sq] & men(p, by | KING)) != 0L) {
            return true;
        }
        long queens = men(p, by | QUEEN);
        long rooks = men(p, by | ROOK) | queens;
        long bishops = men(p, by | BISHOP) | queens;
        if ((rookOpen[sq] & rooks) != 0L && (rookFrom(sq, occ) & rooks) != 0L) {
            return true;
        }
        return (bishopOpen[sq] & bishops) != 0L && (bishopFrom(sq, occ) & bishops) != 0L;
    }

    // Is the side to move in check?
    private static boolean inCheck(Position p) {
        return attackedBy(p, kingSquare(p, p.side), p.side ^ WHITE, occupied(p));
    }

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
        while (r != 0L) {
            a |= rookFrom(Long.numberOfTrailingZeros(r), occ);
            r &= r - 1L;
        }
        long b = bb[by | BISHOP] | bb[by | QUEEN];
        while (b != 0L) {
            a |= bishopFrom(Long.numberOfTrailingZeros(b), occ);
            b &= b - 1L;
        }
        return a;
    }

    // Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
    private static boolean enPassantLegal(Position p, int from, int to) {
        int us = p.side;
        int them = us ^ WHITE;
        int king = kingSquare(p, us);
        long captured = bit(to ^ 8);
        long occ = (occupied(p) & ~bit(from) & ~captured) | bit(to);
        long pawn = us == WHITE ? whitePawnFrom[king] : blackPawnFrom[king];
        if ((pawn & men(p, them | PAWN) & ~captured) != 0L) {
            return false;
        }
        if ((knightFrom[king] & men(p, them | KNIGHT)) != 0L) {
            return false;
        }
        long queens = men(p, them | QUEEN);
        if ((rookFrom(king, occ) & (men(p, them | ROOK) | queens)) != 0L) {
            return false;
        }
        return (bishopFrom(king, occ) & (men(p, them | BISHOP) | queens)) == 0L;
    }

    // Can a pawn of the side to move legally capture onto sq en passant?
    private static boolean canCaptureEnPassant(Position p, int sq) {
        long w = (p.side == WHITE ? blackPawnFrom[sq] : whitePawnFrom[sq]) & men(p, p.side | PAWN);
        while (w != 0L) {
            if (enPassantLegal(p, Long.numberOfTrailingZeros(w), sq)) {
                return true;
            }
            w &= w - 1L;
        }
        return false;
    }

    // ==== 5. Legal moves ====

    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    public static final class Context {
        public int king;
        public int checks;
        public long evade;
        public long pinned;
    }

    private static void look(Position p, Context c) {
        int us = p.side;
        int them = us ^ WHITE;
        int king = kingSquare(p, us);
        long occ = occupied(p);
        long queens = men(p, them | QUEEN);
        long rooks = men(p, them | ROOK) | queens;
        long bishops = men(p, them | BISHOP) | queens;
        long pawn = us == WHITE ? whitePawnFrom[king] : blackPawnFrom[king];
        long check = (knightFrom[king] & men(p, them | KNIGHT)) | (pawn & men(p, them | PAWN));
        long pinned = 0L;
        long snipers = (rookOpen[king] & rooks) | (bishopOpen[king] & bishops);
        while (snipers != 0L) {   // sliders on a line with the king: a check, or a pin when one man stands between
            int s = Long.numberOfTrailingZeros(snipers);
            long onLine = between[(king << 6) | s] & occ;
            snipers &= snipers - 1L;
            if (onLine == 0L) {
                check |= bit(s);
            } else if (!several(onLine)) {
                pinned |= onLine & men(p, us);
            }
        }
        c.king = king;
        c.pinned = pinned;
        c.checks = check == 0L ? 0 : several(check) ? 2 : 1;
        c.evade = check == 0L ? ALL : several(check) ? 0L : between[(king << 6) | Long.numberOfTrailingZeros(check)] | check;
    }

    // Is the way free for the king on `king` to castle with its rook on `rook`?
    private static boolean castlingOpen(long occ, int king, int rook) {
        int rank = king & 56;
        int kingTo = rank | (rook > king ? 6 : 2);
        int rookTo = rank | (rook > king ? 5 : 3);
        long way = between[(king << 6) | kingTo] | between[(rook << 6) | rookTo] | bit(kingTo) | bit(rookTo);
        return (way & occ & ~bit(king) & ~bit(rook)) == 0L;
    }

    // And safe? attacks: what the other side attacks, the king off the board; it gives no check.
    private static boolean castlingSafe(Position p, int king, int rook, long attacks) {
        int them = p.side ^ WHITE;
        int rank = king & 56;
        int kingTo = rank | (rook > king ? 6 : 2);
        int rookTo = rank | (rook > king ? 5 : 3);
        if (((between[(king << 6) | kingTo] | bit(kingTo)) & attacks) != 0L) {
            return false;
        }
        // the rook may have stood in a rook's way
        long after = (occupied(p) & ~bit(king) & ~bit(rook)) | bit(kingTo) | bit(rookTo);
        return (rookFrom(kingTo, after) & (men(p, them | ROOK) | men(p, them | QUEEN))) == 0L;
    }

    // The legal targets of the king of the side to move: its steps and its castlings.
    private static long kingTargets(Position p, Context c) {
        int us = p.side;
        int king = c.king;
        long occ = occupied(p);
        long targets = kingFrom[king] & ~men(p, us);
        long castles = 0L;
        if (p.castling != 0 && c.checks == 0) {
            int first = us == WHITE ? 0 : 2;
            for (int i = first; i < first + 2; i++) {
                if (((p.castling >> i) & 1) != 0 && castlingOpen(occ, king, p.castlingRook[i])) {
                    castles |= bit(p.castlingRook[i]);
                }
            }
        }
        if ((targets | castles) == 0L) {
            return 0L;
        }
        long attacks = attacksOf(p.bb, us ^ WHITE, occ & ~bit(king));
        targets &= ~attacks;
        while (castles != 0L) {
            int rook = Long.numberOfTrailingZeros(castles);
            castles &= castles - 1L;
            if (castlingSafe(p, king, rook, attacks)) {
                targets |= bit(rook);
            }
        }
        return targets;
    }

    // The legal targets of the man on from, a man of the side to move.
    private static long targetsOf(Position p, int from, Context c) {
        int kind = p.board[from] & 7;
        int us = p.side;
        if (kind == KING) {
            return kingTargets(p, c);
        }
        long allowed = c.evade;
        if ((c.pinned & bit(from)) != 0L) {
            allowed &= lineOf[(c.king << 6) | from];
        }
        if (kind == PAWN) {
            boolean white = us == WHITE;
            long empty = ~occupied(p);
            long one = ahead(bit(from), white) & empty;
            long two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty;
            long hits = white ? whitePawnFrom[from] : blackPawnFrom[from];
            long targets = (one | two | (hits & men(p, us ^ WHITE))) & allowed;
            if (p.enPassant != NO_SQUARE && (hits & bit(p.enPassant)) != 0L && enPassantLegal(p, from, p.enPassant)) {
                targets |= bit(p.enPassant);
            }
            return targets;
        }
        allowed &= ~men(p, us);
        if (kind == KNIGHT) {
            return knightFrom[from] & allowed;
        }
        if (kind == BISHOP) {
            return bishopFrom(from, occupied(p)) & allowed;
        }
        if (kind == ROOK) {
            return rookFrom(from, occupied(p)) & allowed;
        }
        return (rookFrom(from, occupied(p)) | bishopFrom(from, occupied(p))) & allowed;
    }

    // The flags of the move from -> to of a man of this kind.
    private static int flagsOf(Position p, int kind, int from, int to) {
        if (kind == PAWN) {
            if (to == p.enPassant) {
                return FLAG_EN_PASSANT;
            }
            if (to == from + 16 || from == to + 16) {
                return FLAG_DOUBLE;
            }
            return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
        }
        if (kind == KING && (men(p, p.side) & bit(to)) != 0L) {
            return FLAG_CASTLE;
        }
        return 0;
    }

    // The pawns of the side to move that no move is left to, pins and checks aside.
    private static long stuckPawns(Position p) {
        if (p.enPassant != NO_SQUARE) {
            return 0L;
        }
        long empty = ~occupied(p);
        long enemies = men(p, p.side ^ WHITE);
        long free = p.side == WHITE ? (empty >>> 8) | sideways(enemies >>> 8) : (empty << 8) | sideways(enemies << 8);
        return men(p, p.side | PAWN) & ~free;
    }

    // Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
    // promotion once), and returns how many they are.
    private static int writeMoves(Position p, int[] out, int at) {
        Context c = new Context();
        look(p, c);
        int n = at;
        long own = men(p, p.side) & ~stuckPawns(p);
        while (own != 0L) {
            int from = Long.numberOfTrailingZeros(own);
            int kind = p.board[from] & 7;
            long targets = targetsOf(p, from, c);
            own &= own - 1L;
            while (targets != 0L) {
                int to = Long.numberOfTrailingZeros(targets);
                targets &= targets - 1L;
                out[n] = from | (to << 6) | (flagsOf(p, kind, from, to) << 12);
                n++;
            }
        }
        return n - at;
    }

    // The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
    public static int legalMoves(Position p, int[] out) {
        return writeMoves(p, out, 0);
    }

    // How many legal moves there are, each promotion counted.
    private static int countMoves(Position p) {
        Context c = new Context();
        look(p, c);
        int n = 0;
        long own = men(p, p.side);
        long pawns = men(p, p.side | PAWN) & ~c.pinned;
        if (p.enPassant == NO_SQUARE) {   // the pawns that are not pinned, all at once
            boolean white = p.side == WHITE;
            long empty = ~occupied(p);
            long enemies = men(p, p.side ^ WHITE);
            long last = white ? RANK_8 : RANK_1;
            long one = ahead(pawns, white) & empty;
            long two = ahead(one & (white ? RANK_3 : RANK_6), white) & empty & c.evade;
            long up = ahead(pawns, white);
            long left = (up >>> 1) & ~FILE_H & enemies & c.evade;
            long right = (up << 1) & ~FILE_A & enemies & c.evade;
            one &= c.evade;
            n = Long.bitCount(one) + Long.bitCount(two) + Long.bitCount(left) + Long.bitCount(right);
            if (((one | left | right) & last) != 0L) {
                n += 3 * (Long.bitCount(one & last) + Long.bitCount(left & last) + Long.bitCount(right & last));
            }
            own &= ~pawns;
        }
        while (own != 0L) {
            int from = Long.numberOfTrailingZeros(own);
            long targets = targetsOf(p, from, c);
            own &= own - 1L;
            n += Long.bitCount(targets);
            if ((p.board[from] & 7) == PAWN) {
                n += 3 * Long.bitCount(targets & (RANK_1 | RANK_8));
            }
        }
        return n;
    }

    // How the side to move stands: PLAYING while it has a legal move.
    public static final int PLAYING = 0;
    public static final int STALEMATED = 1;
    public static final int MATED = 2;
    private static int standing(Position p) {
        Context c = new Context();
        look(p, c);
        int us = p.side;
        long own = men(p, us);
        long occ = occupied(p);
        if (c.checks == 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
            long free = ~c.pinned;
            long pawns = men(p, us | PAWN) & free;
            if ((ahead(pawns, us == WHITE) & ~occ) != 0L) {
                return PLAYING;
            }
            long w = men(p, us | KNIGHT) & free;
            while (w != 0L) {
                if ((knightFrom[Long.numberOfTrailingZeros(w)] & ~own) != 0L) {
                    return PLAYING;
                }
                w &= w - 1L;
            }
            w = (men(p, us | BISHOP) | men(p, us | QUEEN)) & free;
            while (w != 0L) {
                if ((bishopFrom(Long.numberOfTrailingZeros(w), occ) & ~own) != 0L) {
                    return PLAYING;
                }
                w &= w - 1L;
            }
            w = (men(p, us | ROOK) | men(p, us | QUEEN)) & free;
            while (w != 0L) {
                if ((rookFrom(Long.numberOfTrailingZeros(w), occ) & ~own) != 0L) {
                    return PLAYING;
                }
                w &= w - 1L;
            }
        }
        if (kingTargets(p, c) != 0L) {
            return PLAYING;
        }
        if (c.checks == 2 && p.enPassant == NO_SQUARE) {
            return MATED;
        }
        long rest = own & ~stuckPawns(p) & ~bit(c.king);
        while (rest != 0L) {
            if (targetsOf(p, Long.numberOfTrailingZeros(rest), c) != 0L) {
                return PLAYING;
            }
            rest &= rest - 1L;
        }
        return c.checks > 0 ? MATED : STALEMATED;
    }

    // ==== 6. Moves made and taken back ====

    // Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
    // unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
    private static long make(Position p, int move, int promotion) {
        int from = move & 63;
        int to = (move >> 6) & 63;
        int flags = move >> 12;
        int us = p.side;
        int them = us ^ WHITE;
        int man = p.board[from];
        int captured = 0;
        int castling = p.castling;
        int halfmove = p.halfmove;
        int enPassant = p.enPassant;
        long f = bit(from);
        long t = bit(to);
        if ((flags & FLAG_CASTLE) != 0) {
            int rook = us | ROOK;
            int rank = from & 56;
            int kingTo = rank | (to > from ? 6 : 2);
            int rookTo = rank | (to > from ? 5 : 3);
            p.bb[man] ^= f ^ bit(kingTo);
            p.bb[rook] ^= t ^ bit(rookTo);
            p.bb[us] ^= f ^ t ^ bit(kingTo) ^ bit(rookTo);
            p.board[from] = 0;
            p.board[to] = 0;
            p.board[kingTo] = (byte) man;
            p.board[rookTo] = (byte) rook;
            p.halfmove = halfmove + 1;
        } else {
            captured = p.board[to];
            if (captured != 0) {
                p.bb[captured] ^= t;
                p.bb[them] ^= t;
            } else if ((flags & FLAG_EN_PASSANT) != 0) {
                p.bb[them | PAWN] ^= bit(to ^ 8);
                p.bb[them] ^= bit(to ^ 8);
                p.board[to ^ 8] = 0;
            }
            int now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man;
            p.bb[man] ^= f;
            p.bb[now] ^= t;
            p.bb[us] ^= f | t;
            p.board[from] = 0;
            p.board[to] = (byte) now;
            p.halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1;
        }
        if (castling != 0) {
            p.castling = castling & ~(p.rightsAt[from] | p.rightsAt[to]);
        }
        p.side = them;
        p.enPassant = NO_SQUARE;
        if ((flags & FLAG_DOUBLE) != 0 && canCaptureEnPassant(p, (from + to) >> 1)) {
            p.enPassant = (from + to) >> 1;
        }
        return ((long) (move | (man << 16) | (captured << 20) | (castling << 24))) | (((long) (enPassant + 1)) << 28) | (((long) halfmove) << 35);
    }

    // Takes back a move, from what make returned.
    private static void unmake(Position p, long undo) {
        int low = (int) (undo & 0x000000000FFFFFFFL);
        int from = low & 63;
        int to = (low >> 6) & 63;
        int flags = (low >> 12) & 15;
        int man = (low >> 16) & 15;
        int captured = (low >> 20) & 15;
        int them = p.side;
        int us = them ^ WHITE;
        long f = bit(from);
        long t = bit(to);
        if ((flags & FLAG_CASTLE) != 0) {
            int rook = us | ROOK;
            int rank = from & 56;
            int kingTo = rank | (to > from ? 6 : 2);
            int rookTo = rank | (to > from ? 5 : 3);
            p.bb[man] ^= f ^ bit(kingTo);
            p.bb[rook] ^= t ^ bit(rookTo);
            p.bb[us] ^= f ^ t ^ bit(kingTo) ^ bit(rookTo);
            p.board[kingTo] = 0;
            p.board[rookTo] = 0;
            p.board[from] = (byte) man;
            p.board[to] = (byte) rook;
        } else {
            p.bb[p.board[to]] ^= t;
            p.bb[man] ^= f;
            p.bb[us] ^= f | t;
            p.board[from] = (byte) man;
            p.board[to] = (byte) captured;
            if (captured != 0) {
                p.bb[captured] ^= t;
                p.bb[them] ^= t;
            } else if ((flags & FLAG_EN_PASSANT) != 0) {
                p.bb[them | PAWN] ^= bit(to ^ 8);
                p.bb[them] ^= bit(to ^ 8);
                p.board[to ^ 8] = (byte) (them | PAWN);
            }
        }
        p.side = us;
        p.castling = (low >> 24) & 15;
        p.enPassant = ((int) ((undo >>> 28) & 0x7FL)) - 1;
        p.halfmove = (int) (undo >>> 35);
    }

    // The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
    private static long linesOf(Position p, int depth, int[] moves, int at) {
        if (depth == 1) {
            return (long) countMoves(p);
        }
        int n = writeMoves(p, moves, at);
        long lines = 0L;
        for (int i = at; i < at + n; i++) {
            int choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
            for (int c = 0; c < choices; c++) {
                long undo = make(p, moves[i], PROMOTIONS[c]);
                lines += linesOf(p, depth - 1, moves, at + MAX_MOVES);
                unmake(p, undo);
            }
        }
        return lines;
    }

    public static long perft(Position p, int depth) {
        if (depth <= 0) {
            return 1L;
        }
        int[] moves = new int[MAX_MOVES * depth];
        long lines = linesOf(p, depth, moves, 0);
        return lines;
    }

    // ==== 7. The code of a position, and sets of positions ====

    // The exact code of a position, four words: three bit planes of the kinds and one of the white men.
    // The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
    // and with Black to move the last word is turned over. Equal codes are equal positions.
    public static final int WORDS = 4;
    private static void writeCode(Position p, long[] out, int at) {
        long[] b = p.bb;
        long pawns = b[1] | b[9];
        long kings = b[2] | b[10];
        long queens = b[3] | b[11];
        long knights = b[4] | b[12];
        long rooks = b[5] | b[13];
        long bishops = b[6] | b[14];
        long middle = kings | queens | bishops;
        long last = b[WHITE];
        if (p.castling != 0) {
            for (int i = 0; i < 4; i++) {
                if (((p.castling >> i) & 1) != 0) {
                    middle |= bit(p.castlingRook[i]);
                }
            }
        }
        if (p.enPassant != NO_SQUARE) {
            last |= bit(p.enPassant);
        }
        out[at] = pawns | queens | rooks;
        out[at + 1] = middle;
        out[at + 2] = knights | rooks | bishops;
        out[at + 3] = p.side == WHITE ? last : ~last;
    }

    // A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
    // a new generation. A slot is generation << 16 | tag and the four words of the code.
    public static final int SLOT = 5;
    public static final int FIRST_BITS = 8;
    public static final class PositionSet {
        public long[] slots;   // 1 << bits slots, with room for 1 << room
        public long[] spare;   // the table before the last growth, for the next one
        public int bits;
        public int room;
        public int spareRoom;
        public int generation;
        public int used;
    }

    private static void setStart(PositionSet s) {
        s.bits = FIRST_BITS;
        s.room = FIRST_BITS;
        s.generation = 1;
        s.used = 0;
        s.spareRoom = 0;
        s.slots = new long[SLOT << FIRST_BITS];
        s.spare = new long[SLOT];
    }

    private static void setClear(PositionSet s) {
        while (s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits)) {
            s.bits--;   // as large as the last search needed
        }
        if (s.generation > 2147483392) {
            s.generation = 0;
            for (int i = 0; i < (SLOT << s.room); i++) {
                s.slots[i] = 0L;
            }
            for (int i = 0; i < (SLOT << s.spareRoom); i++) {
                s.spare[i] = 0L;
            }
        }
        s.generation++;
        s.used = 0;
    }

    // Where in a table of 1 << bits slots the search for a code begins.
    private static int codeHash(long a, long b, long c, long d, int bits) {
        long mixed = a ^ ((b << 16) | (b >>> 48)) ^ ((c << 32) | (c >>> 32)) ^ ((d << 48) | (d >>> 16));
        return (int) ((mixed * 0x9E3779B97F4A7C15L) >>> (64 - bits));
    }

    // The slot of the code k[at..]: its own, or the free one where it goes.
    private static int setFind(PositionSet s, long[] k, int at) {
        long a = k[at];
        long b = k[at + 1];
        long c = k[at + 2];
        long d = k[at + 3];
        int slot = codeHash(a, b, c, d, s.bits);
        int last = (1 << s.bits) - 1;
        int i = SLOT * slot;
        while (((int) (s.slots[i] >>> 16)) == s.generation && (s.slots[i + 1] != a || s.slots[i + 2] != b || s.slots[i + 3] != c || s.slots[i + 4] != d)) {
            slot = (slot + 1) & last;
            i = SLOT * slot;
        }
        return i;
    }

    // Twice the slots: the positions move into the other table, under a new generation.
    private static void setGrow(PositionSet s) {
        long[] old = s.slots;
        int size = 1 << s.bits;
        int before = s.generation;
        int room = s.room;
        s.bits++;
        if (s.spareRoom < s.bits) {
            s.spare = new long[SLOT << s.bits];
            s.spareRoom = s.bits;
        }
        s.slots = s.spare;
        s.room = s.spareRoom;
        s.spare = old;
        s.spareRoom = room;
        s.generation++;
        for (int i = 0; i < SLOT * size; i += 5) {
            if (((int) (old[i] >>> 16)) != before) {
                continue;
            }
            int to = setFind(s, old, i + 1);
            s.slots[to] = (((long) s.generation) << 16) | (old[i] & 0x000000000000FFFFL);
            for (int j = 1; j < SLOT; j++) {
                s.slots[to + j] = old[i + j];
            }
        }
    }

    private static boolean setHas(PositionSet s, long[] k, int at) {
        return ((int) (s.slots[setFind(s, k, at)] >>> 16)) == s.generation;
    }

    // The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
    private static int setPut(PositionSet s, long[] k, int at, int tag) {
        int i = setFind(s, k, at);
        if (((int) (s.slots[i] >>> 16)) == s.generation) {
            return (int) (s.slots[i] & 0x000000000000FFFFL);
        }
        s.slots[i] = (((long) s.generation) << 16) | ((long) tag);
        for (int j = 0; j < WORDS; j++) {
            s.slots[i + 1 + j] = k[at + j];
        }
        s.used++;
        if (10 * s.used > (7 << s.bits)) {
            setGrow(s);
        }
        return -1;
    }

    // A new tag for a code of the set.
    private static void setTag(PositionSet s, long[] k, int at, int tag) {
        int i = setFind(s, k, at);
        s.slots[i] = (((long) s.generation) << 16) | ((long) tag);
    }

    // ==== 8. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    public static final int ASK_WHITE = 1;
    public static final int ASK_BLACK = 2;
    public static final int ASK_BOTH = 3;
    private static int askBit(int colour) {
        return colour == WHITE ? ASK_WHITE : ASK_BLACK;
    }

    // The material test: has the mater of `flagged` too little material to mate at all?
    private static boolean materialTest(Position p, int flagged) {
        int mater = flagged ^ WHITE;
        if ((men(p, mater | ROOK) | men(p, mater | QUEEN)) != 0L) {
            return false;
        }
        long knights = men(p, mater | KNIGHT);
        long bishops = men(p, mater | BISHOP);
        if ((knights | bishops) == 0L) {
            return men(p, mater | PAWN) == 0L;
        }
        if ((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) != 0L) {
            return false;
        }
        long ownKnights = men(p, flagged | KNIGHT);
        long ownBishops = men(p, flagged | BISHOP);
        if (knights != 0L) {
            return bishops == 0L && !several(knights) && (ownKnights | ownBishops | men(p, flagged | ROOK)) == 0L;
        }
        boolean dark = (bishops & DARK_SQUARES) != 0L;
        boolean light = (bishops & ~DARK_SQUARES) != 0L;
        if (dark && light) {
            return false;
        }
        return (ownKnights | (ownBishops & (dark ? ~DARK_SQUARES : DARK_SQUARES))) == 0L;
    }

    // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
    // bitboards, the side to move and the en passant square; it plays no move.

    // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
    // squares where its king's second flight rule does not count (its twin bishops may stand there).
    public static final class Census {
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
    public static final class Reach {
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
    public static final int MAX_PAIRS = 3;

    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public static final class Family {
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
    public static final class Boxes {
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

    private static int lockTest(Position p, int ask) {
        return p.enPassant != NO_SQUARE ? 0 : lockBoard(p.bb, p.side, p.castling, ask);
    }

    // Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
    // detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
    public static final int TEST_MATERIAL = 1;
    public static final int TEST_LOCK = 2;
    public static final int TEST_BOTH = 3;

    // Of the sides in ask, those the static tests in `tests` prove.
    private static int staticTests(Position p, int ask, int tests) {
        int proven = 0;
        if ((tests & TEST_MATERIAL) != 0) {
            if ((ask & ASK_WHITE) != 0 && materialTest(p, WHITE)) {
                proven |= ASK_WHITE;
            }
            if ((ask & ASK_BLACK) != 0 && materialTest(p, BLACK)) {
                proven |= ASK_BLACK;
            }
        }
        if ((tests & TEST_LOCK) != 0 && (ask & ~proven) != 0) {
            proven |= lockTest(p, ask & ~proven);
        }
        return proven;
    }

    // Is the side to move in a pawn's check?
    private static boolean pawnCheck(Position p) {
        return (pawnHits(men(p, p.side | KING), p.side == WHITE) & men(p, (p.side ^ WHITE) | PAWN)) != 0L;
    }

    // ==== 9. The stuck mater and the stalemated side, move by move ====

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

    // The stuck mater, for the side to move.
    private static boolean stuckMater(Position p, int flagged) {
        return p.side == flagged && everyMoveSticks(p.bb, flagged, p.castling, p.enPassant, false, true);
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

    private static boolean stalematedSide(Position p, int flagged) {
        return p.enPassant == NO_SQUARE && stalematedOn(p.bb, p.side, p.castling, flagged);
    }

    // Of the sides in ask not yet in proven, those it proves, with proven.
    private static int stalematedSides(Position p, int ask, int proven) {
        int open = ask & ~proven;
        if ((open & ASK_WHITE) != 0 && stalematedSide(p, WHITE)) {
            proven |= ASK_WHITE;
        }
        if ((open & ASK_BLACK) != 0 && stalematedSide(p, BLACK)) {
            proven |= ASK_BLACK;
        }
        return proven;
    }

    // ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

    // Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
    // men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
    // (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
    // as if only the pawns stood on the board, and the king asked about helps.
    public static final int MAX_LEFT = 40;
    public static final int LEVELS = 21;
    public static final int FAR = 63;
    public static final int EXACT_MEN = 4;
    public static final int MAX_PLACES = 8192;

    // The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
    // on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
    public static final int MATER_KING = 7;
    public static final int OTHER_KING = 0;

    // The region of one pawn structure and one mater.
    public static final class Region {
        public boolean started;
        public long wp;   // the pawns
        public long bp;
        public int mater;   // helpers: how many men besides the king the side asked about has
        public int helpers;
        public long kings;   // where the king asked about may stand
        public int depth;   // the tables go this many moves deep
        public int stamp;   // what is stamped lower belongs to a region before this one
        public int[] made;   // [index * 64 + square]: the stamp of the man's rows of tables
        public long[] reach;   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
        public long[] hits;   // and what it may then attack
        public long[] attack;   // [index * 64 + square]: what it attacks from there
        public byte[] moves;   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
        public byte[] slot;   // [k * 64 + square]: the square's number in the net on k
        public byte[] flight;   // [k * 9 + number]: the other way round
        public long[] net;   // [k]: the squares of the net on k
        public int[] whole;   // [k]: the mask of them all
        // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
        public int[] frontAt;
        public int[] fronts;   // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
        public int firstFront;
        public int frontsUsed;
        public int frontsSize;
        // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
        public long[] places;
        public int[] placeSlots;   // their hash table: firstPlace + number, or less for a free slot
        public int firstPlace;
        public int placesUsed;
        public int placesSize;
        public int[] gapAt;   // [placement * 64 + k]: where in gaps the list for a mate on k begins
        public int[] gaps;   // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
        public int gapsUsed;
        public int gapsSize;
    }

    public static final int PLACE = 5;
    private static void regionStart(Region r) {
        r.started = true;
        r.mater = -1;
        r.stamp = 0;
        r.made = new int[512];
        r.reach = new long[512 * LEVELS];
        r.hits = new long[512 * LEVELS];
        r.attack = new long[512];
        r.moves = new byte[512 * 64];
        r.slot = new byte[4096];
        r.flight = new byte[64 * 9];
        r.net = new long[64];
        r.whole = new int[64];
        r.frontAt = new int[512 * 64];
        r.frontsUsed = 1;
        r.frontsSize = 4096;
        r.fronts = new int[r.frontsSize];
        r.firstPlace = 1;
        r.placesUsed = 0;
        r.placesSize = 256;
        r.places = new long[PLACE * r.placesSize];
        r.placeSlots = new int[2 * r.placesSize];
        r.gapAt = new int[64 * r.placesSize];
        r.gapsSize = 4096;
        r.gaps = new int[r.gapsSize];
    }

    private static void forgetPlaces(Region r) {
        r.firstPlace += r.placesUsed;
        r.placesUsed = 0;
        r.gapsUsed = 0;
        if (r.firstPlace < 1073741824) {
            return;
        }
        r.firstPlace = 1;
        for (int i = 0; i < 2 * r.placesSize; i++) {
            r.placeSlots[i] = 0;
        }
    }

    // The region of the pawns wp and bp, with nothing in its tables yet.
    private static void regionOpen(Region r, long wp, long bp, int mater, int helpers, int depth) {
        long materHits = mater == WHITE ? pawnHits(wp, true) : pawnHits(bp, false);
        long own = mater == WHITE ? bp : wp;
        r.wp = wp;
        r.bp = bp;
        r.mater = mater;
        r.helpers = helpers;
        r.depth = depth;
        r.kings = ~(wp | bp | materHits);
        r.stamp++;
        if (r.frontsUsed > 1000000) {
            for (int i = 0; i < 512 * 64; i++) {
                r.frontAt[i] = 0;
            }
            r.frontsUsed = 1;
        }
        r.firstFront = r.frontsUsed;
        long rest = r.kings;
        while (rest != 0L) {
            int k = Long.numberOfTrailingZeros(rest);
            int n = 1;
            long flights = kingFrom[k] & ~own & ~materHits;
            rest &= rest - 1L;
            r.net[k] = flights | bit(k);
            r.slot[k * 64 + k] = 0;
            r.flight[k * 9] = (byte) k;
            while (flights != 0L) {
                int sq = Long.numberOfTrailingZeros(flights);
                flights &= flights - 1L;
                r.slot[k * 64 + sq] = (byte) n;
                r.flight[k * 9 + n] = (byte) sq;
                n++;
            }
            r.whole[k] = (1 << n) - 1;
        }
        for (int sq = 0; sq < 64; sq++) {   // what each man attacks, the pawns alone on the board
            long rook = rookFrom(sq, wp | bp);
            long bishop = bishopFrom(sq, wp | bp);
            r.attack[OTHER_KING * 64 + sq] = kingFrom[sq];
            r.attack[MATER_KING * 64 + sq] = kingFrom[sq];
            r.attack[KNIGHT * 64 + sq] = knightFrom[sq];
            r.attack[BISHOP * 64 + sq] = bishop;
            r.attack[ROOK * 64 + sq] = rook;
            r.attack[QUEEN * 64 + sq] = rook | bishop;
        }
        forgetPlaces(r);
    }

    private static boolean rowsMade(Region r, int row) {
        return r.made[row] == r.stamp;
    }

    // The rows of the tables for one man (index, on sq): the walk from its square, move by move.
    private static void makeRows(Region r, int index, int sq) {
        int from = index * 64 + sq;
        long open = ~(r.wp | r.bp);
        long seen = bit(sq);
        long hits = r.attack[from];
        r.made[from] = r.stamp;
        if (index == MATER_KING || index == OTHER_KING) {   // a king never steps where a pawn attacks
            boolean white = (index == MATER_KING) == (r.mater == WHITE);
            open &= ~(white ? pawnHits(r.bp, false) : pawnHits(r.wp, true));
        }
        for (int to = 0; to < 64; to++) {
            r.moves[from * 64 + to] = FAR;
        }
        r.moves[from * 64 + sq] = 0;
        r.reach[from * LEVELS] = seen;
        r.hits[from * LEVELS] = hits;
        for (int m = 1; m <= r.depth; m++) {
            long fresh = hits & open & ~seen;
            seen |= fresh;
            while (fresh != 0L) {
                int to = Long.numberOfTrailingZeros(fresh);
                fresh &= fresh - 1L;
                hits |= r.attack[index * 64 + to];
                r.moves[from * 64 + to] = (byte) m;
            }
            r.reach[from * LEVELS + m] = seen;
            r.hits[from * LEVELS + m] = hits;
        }
    }

    // The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
    private static int makeFront(Region r, int index, int sq, int k) {
        if (r.frontsUsed + 600 > r.frontsSize) {
            r.fronts = Arrays.copyOf(r.fronts, 2 * r.frontsSize);
            r.frontsSize *= 2;
        }
        int at = r.frontsUsed;
        int end = at + 1;
        int all = 0;
        int from = (index * 64 + sq) * LEVELS;
        // a man never stands on k, and the mater's king neither gives the check nor stands next to k
        long net = index == MATER_KING ? r.net[k] & ~bit(k) : r.net[k];
        long before = 0L;
        long useful = 0L;   // the squares it covers something from
        long rest = net;
        while (rest != 0L) {
            useful |= r.attack[index * 64 + Long.numberOfTrailingZeros(rest)];
            rest &= rest - 1L;
        }
        useful &= index == MATER_KING ? ~kingFrom[k] & ~bit(k) : ~bit(k);
        for (int m = 0; m <= r.depth; m++) {
            long squares = r.reach[from + m] & ~before & useful;
            before = r.reach[from + m];
            while (squares != 0L) {
                long w = r.attack[index * 64 + Long.numberOfTrailingZeros(squares)] & net;
                int mask = 0;
                squares &= squares - 1L;
                while (w != 0L) {
                    mask |= 1 << r.slot[k * 64 + Long.numberOfTrailingZeros(w)];
                    w &= w - 1L;
                }
                boolean useless = false;
                for (int i = at + 1; i < end; i++) {
                    if ((r.fronts[i] & mask) == mask) {
                        useless = true;
                    }
                }
                if (useless) {
                    continue;
                }
                int kept = at + 1;   // drop the ways of the same cost that cover less
                for (int i = at + 1; i < end; i++) {
                    int way = r.fronts[i];
                    if ((way >> 9) == m && (way & 511 & ~mask) == 0) {
                        continue;
                    }
                    r.fronts[kept] = way;
                    kept++;
                }
                r.fronts[kept] = (m << 9) | mask;
                end = kept + 1;
                all |= mask;
            }
        }
        r.fronts[at] = all;
        r.fronts[end] = -1;
        r.frontsUsed = end + 1;
        r.frontAt[(index * 64 + sq) * 64 + k] = at;
        return at;
    }

    // The searches under a move rule (section 11 has the others): one region at a time.
    public static final class Clock {
        final Region[] regions = {new Region(), new Region()};   // the last region of each mater: 0 Black, 1 White
        Region region = regions[0];
        public final int[] materIndex = new int[16];   // the men on the board now, but the pawns
        public final int[] materSquare = new int[16];
        public int materMen;
        public final int[] helperIndex = new int[16];
        public final int[] helperSquare = new int[16];
        public int helpers;
        public int king;
        // by colour: where its pawns can step, what they attack, the pawns worth taking
        public final long[] pushes = new long[2];
        public final long[] pawnsHit = new long[2];
        public final long[] prey = new long[2];
        public final boolean[] pawnTakes = new boolean[2];   // can one of its pawns take a pawn; is a man worth taking
        public final boolean[] victim = new boolean[16];
        public final int[] found = new int[256];   // the list being made; no way of this many moves or more can add to it
        public int foundCount;
        public int limit;
        public final int[] front = new int[16];   // the men's fronts, and all that the men from each on can cover
        public final int[] beyond = new int[17];
    }

    // Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
    private static void addGap(Clock c, int cost, int open) {
        int n = 0;
        for (int i = 0; i < c.foundCount; i++) {
            if ((c.found[i] >> 9) <= cost && (c.found[i] & 511 & ~open) == 0) {
                return;
            }
        }
        for (int i = 0; i < c.foundCount; i++) {
            int gap = c.found[i];
            if ((gap >> 9) >= cost && (open & ~gap) == 0) {
                continue;
            }
            c.found[n] = gap;
            n++;
        }
        c.found[n] = (cost << 9) | open;
        c.foundCount = n + 1;
        if (open == 0) {
            c.limit = cost;
        }
    }

    // Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
    private static boolean mayLeave(Clock c, int open) {
        return (open & 1) == 0 && bitsIn[open] <= c.helpers;
    }

    // Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
    private static void coverNet(Clock c, int whole, int j, int cost, int covered) {
        int[] fronts = c.region.fronts;
        int best = whole & ~(covered | c.beyond[j]);
        int i = c.front[j] + 1;
        if (!mayLeave(c, best)) {
            return;
        }
        for (int f = 0; f < c.foundCount; f++) {
            if ((c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) == 0) {
                return;
            }
        }
        if (j == c.materMen - 1) {
            if (mayLeave(c, whole & ~covered)) {
                addGap(c, cost, whole & ~covered);
            }
            while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
                int open = whole & ~(covered | fronts[i]);
                if (mayLeave(c, open)) {
                    addGap(c, cost + (fronts[i] >> 9), open);
                }
                i++;
            }
            return;
        }
        coverNet(c, whole, j + 1, cost, covered);
        while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
            coverNet(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511));
            i++;
        }
    }

    // Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
    private static boolean makeGaps(Clock c, int place, int k) {
        Region r = c.region;
        int whole = r.whole[k];
        c.foundCount = 0;
        c.limit = r.depth + 1;
        c.beyond[c.materMen] = 0;
        for (int j = c.materMen - 1; j >= 0; j--) {
            int at = r.frontAt[(c.materIndex[j] * 64 + c.materSquare[j]) * 64 + k];
            if (at < r.firstFront) {
                at = makeFront(r, c.materIndex[j], c.materSquare[j], k);
            }
            c.front[j] = at;
            c.beyond[j] = c.beyond[j + 1] | r.fronts[at];
        }
        if (c.materMen <= EXACT_MEN) {
            coverNet(c, whole, 0, 0, 0);
        } else {
            for (int m = 0; m <= r.depth; m++) {
                int open = whole;
                for (int j = 0; j < c.materMen; j++) {
                    int i = c.front[j] + 1;
                    while (r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m) {
                        open &= ~r.fronts[i];
                        i++;
                    }
                }
                if (mayLeave(c, open)) {
                    addGap(c, m, open);
                }
            }
        }
        if (c.foundCount == 0) {
            return false;
        }
        if (r.gapsUsed + 257 > r.gapsSize) {
            r.gaps = Arrays.copyOf(r.gaps, 2 * r.gapsSize);
            r.gapsSize *= 2;
        }
        r.gapAt[place * 64 + k] = r.gapsUsed;
        for (int i = 0; i < c.foundCount; i++) {   // the cheapest first
            int gap = c.found[i];
            int j = r.gapsUsed + i;
            while (j > r.gapsUsed && r.gaps[j - 1] > gap) {
                r.gaps[j] = r.gaps[j - 1];
                j--;
            }
            r.gaps[j] = gap;
        }
        r.gapsUsed += c.foundCount;
        r.gaps[r.gapsUsed] = -1;
        r.gapsUsed++;
        return true;
    }

    private static int placeHash(long a, long b, long c) {
        return (int) (((a ^ ((b << 21) | (b >>> 43)) ^ ((c << 42) | (c >>> 22))) * 0x9E3779B97F4A7C15L) >>> 33);
    }

    // The number of the placement of the mater's men.
    private static int findPlace(Region r, long a, long b, long c) {
        int last = 2 * r.placesSize - 1;
        int slot = placeHash(a, b, c) & last;
        while (r.placeSlots[slot] >= r.firstPlace) {
            int number = r.placeSlots[slot] - r.firstPlace;
            int i = PLACE * number;
            if (r.places[i] == a && r.places[i + 1] == b && r.places[i + 2] == c) {
                return number;
            }
            slot = (slot + 1) & last;
        }
        if (r.placesUsed == r.placesSize) {
            if (r.placesSize == MAX_PLACES) {
                forgetPlaces(r);
            } else {
                int size = r.placesSize;
                r.placesSize = 2 * size;
                r.places = Arrays.copyOf(r.places, 2 * PLACE * size);
                r.gapAt = Arrays.copyOf(r.gapAt, 128 * size);
                r.placeSlots = new int[4 * size];
                last = 4 * size - 1;
                for (int i = 0; i < size; i++) {
                    long x = r.places[PLACE * i];
                    long y = r.places[PLACE * i + 1];
                    long z = r.places[PLACE * i + 2];
                    slot = placeHash(x, y, z) & last;
                    while (r.placeSlots[slot] != 0) {
                        slot = (slot + 1) & last;
                    }
                    r.placeSlots[slot] = r.firstPlace + i;
                }
            }
            return findPlace(r, a, b, c);
        }
        int place = r.placesUsed;
        int at = PLACE * place;
        r.places[at] = a;
        r.places[at + 1] = b;
        r.places[at + 2] = c;
        r.places[at + 3] = 0L;
        r.places[at + 4] = 0L;
        r.placeSlots[slot] = r.firstPlace + place;
        r.placesUsed++;
        return place;
    }

    // Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
    private static boolean helpersStand(Clock c, int k, int open, int used, int moves) {
        if (open == 0) {
            return true;
        }
        Region r = c.region;
        int number = Long.numberOfTrailingZeros((long) open);
        int sq = r.flight[k * 9 + number];
        for (int j = 0; j < c.helpers; j++) {
            int need = r.moves[(c.helperIndex[j] * 64 + c.helperSquare[j]) * 64 + sq];
            if (((used >> j) & 1) == 0 && need <= moves && helpersStand(c, k, open & (open - 1), used | (1 << j), moves - need)) {
                return true;
            }
        }
        return false;
    }

    // Can the side asked about be mated within `left` plies?
    private static boolean mateInTime(Clock c, Position p, int left) {
        Region r = c.region;
        boolean materMoves = p.side == r.mater;
        int most = materMoves ? (left + 1) >> 1 : left >> 1;   // the moves each side has
        int own = materMoves ? most - 1 : most;
        if (most < 1) {
            return false;
        }
        long checks = 0L;   // the squares some man may attack by then: any but the king, any
        long covered = 0L;
        for (int j = 0; j < c.materMen; j++) {
            long hits = r.hits[(c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most];
            if (c.materIndex[j] != MATER_KING) {
                checks |= hits;
            }
            covered |= hits;
        }
        long squares = r.reach[c.king * LEVELS + own] & r.kings & checks;
        if (squares == 0L) {
            return false;
        }
        long[] b = p.bb;
        int m = r.mater;
        long queens = b[m | QUEEN];
        long rooks = b[m | ROOK];
        long bishops = b[m | BISHOP];
        long knights = b[m | KNIGHT];
        long king = b[m | KING];
        int place = findPlace(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king);
        int at = PLACE * place;
        squares &= ~r.places[at + 4];
        while (squares != 0L) {
            int k = Long.numberOfTrailingZeros(squares);
            long open = r.net[k] & ~covered;
            squares &= squares - 1L;
            if (open != 0L && (c.helpers == 0 || (several(open) && Long.bitCount(open) > c.helpers))) {
                continue;
            }
            if ((r.places[at + 3] & bit(k)) == 0L) {
                r.places[at + 3] |= bit(k);
                if (!makeGaps(c, place, k)) {
                    r.places[at + 4] |= bit(k);
                }
            }
            if ((r.places[at + 4] & bit(k)) != 0L) {
                continue;
            }
            int i = r.gapAt[place * 64 + k];
            int spare = own - r.moves[c.king * 64 + k];
            while (r.gaps[i] >= 0 && (r.gaps[i] >> 9) <= most) {
                if (helpersStand(c, k, r.gaps[i] & 511, 0, spare)) {
                    return true;
                }
                i++;
            }
        }
        return false;
    }

    // Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
    private static boolean exitInTime(Clock c, Position p, int left) {
        Region r = c.region;
        int us = p.side >> 3;
        if (p.enPassant != NO_SQUARE) {
            return true;
        }
        if (left >= 2 && ((c.pushes[0] | c.pushes[1]) != 0L || c.pawnTakes[0] || c.pawnTakes[1])) {
            return true;
        }
        if ((c.pushes[us] & ~occupied(p)) != 0L || c.pawnTakes[us]) {
            return true;
        }
        for (int by = 0; by < 2; by++) {
            // the moves of the side that takes, and those of the other one before the last of them
            int most = by == us ? (left + 1) >> 1 : left >> 1;
            int other = by == us ? most - 1 : most;
            if (most < 1) {
                continue;
            }
            boolean mater = (by << 3) == r.mater;
            long met = 0L;   // where a man worth taking may stand by then
            int menTaken = mater ? c.helpers : c.materMen;
            int menTaking = mater ? c.materMen : c.helpers;
            for (int j = 0; j < menTaken; j++) {
                int index = mater ? c.helperIndex[j] : c.materIndex[j];
                int sq = mater ? c.helperSquare[j] : c.materSquare[j];
                if (index != MATER_KING && c.victim[(by == 0 ? WHITE : BLACK) | index]) {
                    met |= r.reach[(index * 64 + sq) * LEVELS + other];
                }
            }
            if ((met & c.pawnsHit[by]) != 0L) {
                return true;
            }
            for (int j = 0; j < menTaking; j++) {
                int index = mater ? c.materIndex[j] : c.helperIndex[j];
                int sq = mater ? c.materSquare[j] : c.helperSquare[j];
                int row = index * 64 + sq;
                if ((r.reach[row * LEVELS + most] & met & ~bit(sq)) != 0L || (r.hits[row * LEVELS + most - 1] & c.prey[by]) != 0L) {
                    return true;
                }
            }
            if (!mater) {
                if ((r.reach[c.king * LEVELS + most] & met & ~bit(c.king)) != 0L || (r.hits[c.king * LEVELS + most - 1] & c.prey[by]) != 0L) {
                    return true;
                }
            }
        }
        return false;
    }

    // Can a mate or an exit still come in the `left` plies before the rule ends the game?
    private static boolean inTime(Clock c, Position p, int left) {
        Region r = c.region;
        long mater = men(p, r.mater) & ~men(p, r.mater | PAWN);
        long others = men(p, r.mater ^ WHITE) & ~men(p, (r.mater ^ WHITE) | PAWN);
        c.materMen = 0;
        while (mater != 0L) {
            int sq = Long.numberOfTrailingZeros(mater);
            int kind = p.board[sq] & 7;
            mater &= mater - 1L;
            if (kind == KING) {
                kind = MATER_KING;
            }
            if (!rowsMade(r, kind * 64 + sq)) {
                makeRows(r, kind, sq);
            }
            c.materIndex[c.materMen] = kind;
            c.materSquare[c.materMen] = sq;
            c.materMen++;
        }
        c.helpers = 0;
        while (others != 0L) {
            int sq = Long.numberOfTrailingZeros(others);
            int kind = p.board[sq] & 7;
            others &= others - 1L;
            if (kind == KING) {
                kind = OTHER_KING;
            }
            if (!rowsMade(r, kind * 64 + sq)) {
                makeRows(r, kind, sq);
            }
            if (kind == OTHER_KING) {
                c.king = sq;
                continue;
            }
            c.helperIndex[c.helpers] = kind;
            c.helperSquare[c.helpers] = sq;
            c.helpers++;
        }
        return exitInTime(c, p, left) || mateInTime(c, p, left);
    }

    // Does taking this man leave the mater without the material to mate?
    private static boolean deadWithout(Position p, int mater, int man) {
        int q = Long.bitCount(men(p, mater | QUEEN));
        int r = Long.bitCount(men(p, mater | ROOK));
        int b = Long.bitCount(men(p, mater | BISHOP));
        int n = Long.bitCount(men(p, mater | KNIGHT));
        int pawns = Long.bitCount(men(p, mater | PAWN));
        int others = Long.bitCount(men(p, mater ^ WHITE)) - 1;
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
    private static void clockOpen(Clock c, Position p, int mater, int left) {
        long wp = men(p, WHITE | PAWN);
        long bp = men(p, BLACK | PAWN);
        long pawns = wp | bp;
        int other = mater ^ WHITE;
        int helpers = Long.bitCount(men(p, other) & ~men(p, other | PAWN)) - 1;
        int depth = (left + 1) >> 1;
        Region r = c.regions[mater >> 3];
        if (!r.started) {
            regionStart(r);
        }
        c.region = r;
        if (r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth) {
            regionOpen(r, wp, bp, mater, helpers, depth);
        } else if (r.helpers != helpers) {
            r.helpers = helpers;
            forgetPlaces(r);
        }
        for (int i = 0; i < 2; i++) {
            boolean white = i == 1;
            long own = white ? wp : bp;
            long enemies = white ? bp : wp;
            int enemyPawn = white ? BLACK | PAWN : WHITE | PAWN;
            boolean worth = enemies != 0L && !deadWithout(p, mater, enemyPawn);
            c.pushes[i] = ahead(own, white) & ~pawns;
            c.pawnsHit[i] = pawnHits(own, white);
            c.prey[i] = worth ? enemies : 0L;
            c.pawnTakes[i] = (c.pawnsHit[i] & c.prey[i]) != 0L;
            for (int kind = QUEEN; kind <= BISHOP; kind++) {
                int man = (i << 3) | kind;
                c.victim[man] = men(p, man) != 0L && !deadWithout(p, mater, man);
            }
        }
    }

    // ==== 11. The searches ====

    // The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
    // to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
    // met before, and where the static tests prove the side.
    public static final int DOMINO_PLIES = 3;
    public static final int DOMINO_MOVES = 10;
    public static final int DEEP_PLIES = 9;
    public static final int DEEP_MOVES = 5000;
    public static final int RULE_MOVES = 200000;
    public static final int MAX_DEPTH = 48;

    // What a proof rests on, or why there is none.
    public static final int MATERIAL = 0;
    public static final int LOCK = 1;
    public static final int DOMINO = 2;
    public static final int STUCK = 3;
    public static final int DEEP = 4;
    public static final int RULES = 5;
    public static final int MATE = 6;
    public static final int HORIZON = 7;
    public static final int BUDGET = 8;
    public static final int NOTHING = 9;
    public static final String[] REASON_NAMES = {
        "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
    };

    // The memory of the searches; one is enough for any number of them, one after another.
    public static final class Search {
        public final Position position = new Position();
        public final long[] code = new long[4];   // of the position a search stands at
        public final PositionSet seen = new PositionSet();
        public int flagged;   // one side: the search's budget left and why it failed
        public int budget;
        public int failure;
        public final int[] budgets = new int[2];   // both sides at once: the same for each, and the sides whose search failed
        public final int[] failures = new int[2];
        public int dead;
        public final PositionSet drawn = new PositionSet();   // the positions where the repetition rule ends the game
        public boolean useDrawn;   // are there any; does the search running now stop at them
        public boolean heedDrawn;
        public final Clock clock = new Clock();
        public final Position rulePosition = new Position();   // the search under a move rule
        public final PositionSet ruleSeen = new PositionSet();   // positions met, with their clocks; exits proven
        public final PositionSet ruleDead = new PositionSet();
        public final long[] ruleTargets = new long[768];
        public final int[] ruleFrom = new int[768];
        public int ruleFlagged;
        public int ruleBudget;
        public int ruleFailure;
        public int moveRule;
        public boolean bounded;   // no castling rights left
        public int moves;   // the moves played for the last answer
    }

    // The static tests that a move can change, asked after it while no en passant square stands.
    private static int testsAfter(Position p, boolean checked, int kind, int to, int flags) {
        boolean capture = (p.board[to] != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0;
        int tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0;
        if (capture || kind == PAWN || p.enPassant != NO_SQUARE || checked) {
            tests |= TEST_LOCK;
        }
        return tests;
    }

    private static boolean fails(Search s, int why) {
        s.failure = why;
        return false;
    }

    private static boolean domino(Search s, int depth, int tests) {
        Position p = s.position;
        writeCode(p, s.code, 0);
        if (s.heedDrawn && setHas(s.drawn, s.code, 0)) {
            return true;   // the repetition rule ends the game
        }
        if (setPut(s.seen, s.code, 0, 0) >= 0) {
            return true;   // met before: looked at there
        }
        if (tests != 0 && staticTests(p, askBit(s.flagged), tests) != 0) {
            return true;
        }
        if (depth == 0) {
            int stands = standing(p);
            if (stands == PLAYING) {
                return fails(s, HORIZON);
            }
            return stands == MATED && p.side == s.flagged ? fails(s, MATE) : true;
        }
        Context c = new Context();
        look(p, c);
        boolean checked = c.checks > 0 && pawnCheck(p);
        boolean any = false;
        long own = men(p, p.side) & ~stuckPawns(p);
        while (own != 0L) {
            int from = Long.numberOfTrailingZeros(own);
            int kind = p.board[from] & 7;
            long targets = targetsOf(p, from, c);
            own &= own - 1L;
            if (targets != 0L) {
                any = true;
            }
            while (targets != 0L) {
                int to = Long.numberOfTrailingZeros(targets);
                int flags = flagsOf(p, kind, from, to);
                int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
                int next = testsAfter(p, checked, kind, to, flags);
                targets &= targets - 1L;
                for (int i = 0; i < choices; i++) {
                    if (s.budget <= 0) {
                        return fails(s, BUDGET);
                    }
                    s.budget--;
                    long undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]);
                    boolean ok = domino(s, depth - 1, p.enPassant == NO_SQUARE ? next : 0);
                    unmake(p, undo);
                    if (!ok) {
                        return false;
                    }
                }
            }
        }
        return !any && p.side == s.flagged && c.checks > 0 ? fails(s, MATE) : true;
    }

    // The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
    // stands as before when it is done.
    private static boolean run(Search s, int flagged, int plies, int budget) {
        setClear(s.seen);
        s.flagged = flagged;
        s.budget = budget;
        s.failure = NOTHING;
        return domino(s, plies, 0);
    }

    // Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
    // keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
    private static void failBoth(Search s, int sides, int why) {
        int m = sides & ~s.dead;
        if ((m & ASK_WHITE) != 0) {
            s.failures[0] = why;
        }
        if ((m & ASK_BLACK) != 0) {
            s.failures[1] = why;
        }
        s.dead |= m;
    }

    // One more move for the sides in live: those that can pay for it.
    private static int pay(Search s, int live) {
        int spent = 0;
        for (int i = 0; i < 2; i++) {
            if (((live >> i) & 1) == 0) {
                continue;
            }
            if (s.budgets[i] <= 0) {
                spent |= 1 << i;
            } else {
                s.budgets[i]--;
            }
        }
        if (spent != 0) {
            failBoth(s, spent, BUDGET);
        }
        return live & ~spent;
    }

    private static void dominoBoth(Search s, int depth, int live, int tests) {
        Position p = s.position;
        writeCode(p, s.code, 0);
        int met = setPut(s.seen, s.code, 0, live);
        if (met >= 0) {
            live &= ~met;
            if (live == 0) {
                return;
            }
            setTag(s.seen, s.code, 0, met | live);
        }
        if (tests != 0) {
            live &= ~staticTests(p, live, tests);
        }
        if (live == 0) {
            return;
        }
        int mated = askBit(p.side);
        if (depth == 0) {
            int stands = standing(p);
            if (stands == PLAYING) {
                failBoth(s, live, HORIZON);
            } else if (stands == MATED) {
                failBoth(s, live & mated, MATE);
            }
            return;
        }
        Context c = new Context();
        look(p, c);
        boolean checked = c.checks > 0 && pawnCheck(p);
        boolean any = false;
        long own = men(p, p.side) & ~stuckPawns(p);
        while (own != 0L) {
            int from = Long.numberOfTrailingZeros(own);
            int kind = p.board[from] & 7;
            long targets = targetsOf(p, from, c);
            own &= own - 1L;
            if (targets != 0L) {
                any = true;
            }
            while (targets != 0L) {
                int to = Long.numberOfTrailingZeros(targets);
                int flags = flagsOf(p, kind, from, to);
                int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
                int next = testsAfter(p, checked, kind, to, flags);
                targets &= targets - 1L;
                for (int i = 0; i < choices; i++) {
                    live = pay(s, live);
                    if (live == 0) {
                        return;
                    }
                    long undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i]);
                    dominoBoth(s, depth - 1, live, p.enPassant == NO_SQUARE ? next : 0);
                    unmake(p, undo);
                    live &= ~s.dead;
                    if (live == 0) {
                        return;
                    }
                }
            }
        }
        if (!any && c.checks > 0) {
            failBoth(s, live & mated, MATE);
        }
    }

    // Of the sides in ask, those the searches from p prove.
    private static int runBoth(Search s, Position p, int ask, int plies, int budget) {
        copyPosition(s.position, p);
        if (ask == ASK_WHITE || ask == ASK_BLACK) {
            boolean proven = run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget);
            s.failures[ask >> 1] = s.failure;
            return proven ? ask : 0;
        }
        setClear(s.seen);
        s.budgets[0] = budget;
        s.budgets[1] = budget;
        s.failures[0] = NOTHING;
        s.failures[1] = NOTHING;
        s.dead = 0;
        dominoBoth(s, plies, ask, 0);
        return ask & ~s.dead;
    }

    // The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
    private static boolean exitIsDead(Search s) {
        Position p = s.rulePosition;
        int flagged = s.ruleFlagged;
        writeCode(p, s.code, 0);
        if (setHas(s.ruleDead, s.code, 0)) {
            return true;
        }
        boolean proven = staticTests(p, askBit(flagged), TEST_BOTH) != 0 || stalematedSide(p, flagged);
        if (!proven) {
            copyPosition(s.position, p);
            proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
            s.ruleBudget -= DOMINO_MOVES - s.budget;
            if (!proven && s.failure != MATE) {
                proven = stuckMater(p, flagged);
                if (!proven) {
                    proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
                    s.ruleBudget -= DEEP_MOVES - s.budget;
                }
            }
        }
        if (!proven) {
            return false;
        }
        writeCode(p, s.code, 0);
        setPut(s.ruleDead, s.code, 0, 0);
        return true;
    }

    // Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
    private static boolean ruleMove(Search s, int ply, int move, boolean isExit) {
        Position p = s.rulePosition;
        int choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
        for (int i = 0; i < choices; i++) {
            if (s.ruleBudget <= 0) {
                s.ruleFailure = BUDGET;
                return true;
            }
            s.ruleBudget--;
            long undo = make(p, move, PROMOTIONS[i]);
            boolean hit = false;
            if (p.side == s.ruleFlagged && inCheck(p) && standing(p) == MATED) {
                s.ruleFailure = MATE;
                hit = true;
            } else if (!isExit) {
                hit = ruleHits(s, ply + 1);
            } else if (!exitIsDead(s)) {
                s.ruleFailure = HORIZON;
                hit = true;
            }
            unmake(p, undo);
            if (hit) {
                return true;
            }
        }
        return false;
    }

    // The search under a move rule: depth first through the region, the exits of each position first, cut where the
    // rule or repetition ends the game and where the clock's bound says that nothing can come in time.
    private static boolean ruleHits(Search s, int ply) {
        Position p = s.rulePosition;
        writeCode(p, s.code, 0);
        if (s.useDrawn && setHas(s.drawn, s.code, 0)) {
            return false;
        }
        int met = setPut(s.ruleSeen, s.code, 0, p.halfmove);
        if (met >= 0) {   // met before: again only with a lower clock
            if (met <= p.halfmove) {
                return false;
            }
            setTag(s.ruleSeen, s.code, 0, p.halfmove);
        }
        int left = s.moveRule - p.halfmove;
        if (left <= 0) {
            return false;
        }
        if (s.bounded && !inTime(s.clock, p, left)) {
            return false;
        }
        Context c = new Context();
        look(p, c);
        int n = 16 * ply;
        long own = men(p, p.side) & ~stuckPawns(p);
        long enemies = men(p, p.side ^ WHITE);
        while (own != 0L) {
            int from = Long.numberOfTrailingZeros(own);
            own &= own - 1L;
            s.ruleFrom[n] = from;
            s.ruleTargets[n] = targetsOf(p, from, c);
            n++;
        }
        for (int i = 16 * ply; i < n; i++) {
            int from = s.ruleFrom[i];
            int kind = p.board[from] & 7;
            long targets = kind == PAWN ? s.ruleTargets[i] : s.ruleTargets[i] & enemies;
            while (targets != 0L) {
                int to = Long.numberOfTrailingZeros(targets);
                targets &= targets - 1L;
                if (ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), true)) {
                    return true;
                }
            }
        }
        for (int i = 16 * ply; i < n; i++) {
            int from = s.ruleFrom[i];
            int kind = p.board[from] & 7;
            long targets = kind == PAWN ? 0L : s.ruleTargets[i] & ~enemies;
            while (targets != 0L) {
                int to = Long.numberOfTrailingZeros(targets);
                targets &= targets - 1L;
                if (ruleMove(s, ply, from | (to << 6) | (flagsOf(p, kind, from, to) << 12), false)) {
                    return true;
                }
            }
        }
        return false;
    }

    // The searches again under the rules, for a side they left open without them (first: why the first one failed). True
    // when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
    private static boolean runRules(Search s, Position p, int flagged, int moveRule, int first) {
        boolean proven = false;
        if (moveRule > 0 && p.halfmove + MAX_LEFT >= moveRule) {
            int stands = standing(p);
            copyPosition(s.rulePosition, p);
            setClear(s.ruleSeen);
            setClear(s.ruleDead);
            s.ruleFlagged = flagged;
            s.ruleBudget = RULE_MOVES;
            s.ruleFailure = NOTHING;
            s.moveRule = moveRule;
            s.bounded = p.castling == 0;
            if (stands != PLAYING) {
                proven = p.side != flagged || stands == STALEMATED;
                if (!proven) {
                    s.ruleFailure = MATE;
                }
            } else {
                clockOpen(s.clock, p, flagged ^ WHITE, moveRule - p.halfmove);
                proven = !ruleHits(s, 0);
            }
            s.moves += RULE_MOVES - (s.ruleBudget > 0 ? s.ruleBudget : 0);
            s.failure = s.ruleFailure;
        } else if (s.useDrawn) {
            int budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES;
            copyPosition(s.position, p);
            s.heedDrawn = true;
            proven = run(s, flagged, DEEP_PLIES, budget);
            s.heedDrawn = false;
            s.moves += budget - s.budget;
        }
        return proven;
    }

    // ==== 12. The ladder ====

    // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
    public static final class Proof {
        public boolean proven;
        public int reason;
        public int moves;
    }

    private static Proof answer(Search s, boolean proven, int reason) {
        Proof a = new Proof();
        a.proven = proven;
        a.reason = reason;
        a.moves = s.moves;
        return a;
    }

    // Can White (white = true) or Black never be mated from p, whatever legal moves are played?
    public static Proof cannotBeMated(Search s, Position p, boolean white, int moveRule) {
        int flagged = white ? WHITE : BLACK;
        s.moves = 0;
        if (materialTest(p, flagged)) {
            return answer(s, true, MATERIAL);
        }
        if (lockTest(p, askBit(flagged)) != 0) {
            return answer(s, true, LOCK);
        }
        if (stalematedSide(p, flagged)) {
            return answer(s, true, LOCK);
        }
        copyPosition(s.position, p);
        boolean proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
        s.moves = DOMINO_MOVES - s.budget;
        if (proven) {
            return answer(s, true, DOMINO);
        }
        int first = s.failure;
        if (first != MATE) {
            if (stuckMater(p, flagged)) {
                return answer(s, true, STUCK);
            }
            proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES);
            s.moves += DEEP_MOVES - s.budget;
            if (proven) {
                return answer(s, true, DEEP);
            }
        }
        s.useDrawn = false;
        proven = runRules(s, p, flagged, moveRule, first);
        if (proven) {
            return answer(s, true, RULES);
        }
        return answer(s, false, s.failure);
    }

    // ==== 13. Reading a FEN ====

    // Why a FEN is refused; 0: it is read.
    public static final int READ = 0;
    public static final int SYNTAX = 1;
    public static final int KINGS = 2;
    public static final int PAWN_RANK = 3;
    public static final int OPPONENT_IN_CHECK = 4;
    public static final int PAWNS = 5;
    public static final int PIECES = 6;
    public static final int PROMOTED = 7;
    public static final int CAPTURES = 8;
    public static final int CHECKS = 9;
    public static final String[] FEN_ERRORS = {
        "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
    };

    // Puts a man (or 0) on a square and returns the one that was there.
    private static int put(Position p, int sq, int man) {
        int before = p.board[sq];
        if (before != 0) {
            p.bb[before] ^= bit(sq);
            p.bb[before & WHITE] ^= bit(sq);
        }
        if (man != 0) {
            p.bb[man] |= bit(sq);
            p.bb[man & WHITE] |= bit(sq);
        }
        p.board[sq] = (byte) man;
        return before;
    }

    // Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
    // pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
    // side has lost men.
    private static int beyond(int n, int start) {
        return n > start ? n - start : 0;
    }

    private static int materialProblem(Position p) {
        for (int i = 0; i < 2; i++) {
            int us = i == 0 ? WHITE : BLACK;
            int pawns = Long.bitCount(men(p, us | PAWN));
            long bishops = men(p, us | BISHOP);
            int extra = beyond(Long.bitCount(men(p, us | QUEEN)), 1) + beyond(Long.bitCount(men(p, us | ROOK)), 2) + beyond(Long.bitCount(men(p, us | KNIGHT)), 2) + beyond(Long.bitCount(bishops & DARK_SQUARES), 1) + beyond(Long.bitCount(bishops & ~DARK_SQUARES), 1);
            if (pawns > 8) {
                return PAWNS;
            }
            if (Long.bitCount(men(p, us)) > 16) {
                return PIECES;
            }
            if (extra > 8 - pawns) {
                return PROMOTED;
            }
        }
        int[] fewest = new int[9];   // [j]: the fewest file changes for the pawns so far, from the first j starting files
        for (int i = 0; i < 2; i++) {
            int us = i == 0 ? WHITE : BLACK;
            long pawns = men(p, us | PAWN);
            long pawnFile = FILE_A;
            if ((north(fillNorth(pawns, ALL)) & pawns) == 0L) {
                continue;   // no two on one file: each may have stayed on its own
            }
            for (int j = 0; j < 9; j++) {
                fewest[j] = 0;
            }
            for (int file = 0; file < 8; file++) {
                int n = Long.bitCount(pawns & pawnFile);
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
            if (fewest[8] > 16 - Long.bitCount(men(p, us ^ WHITE))) {
                return CAPTURES;
            }
        }
        return READ;
    }

    // The men that check the king on `king`, of colour by.
    private static long checkers(Position p, int king, int by) {
        long occ = occupied(p);
        long queens = men(p, by | QUEEN);
        return ((by == WHITE ? blackPawnFrom[king] : whitePawnFrom[king]) & men(p, by | PAWN)) | (knightFrom[king] & men(p, by | KNIGHT)) | (rookFrom(king, occ) & (men(p, by | ROOK) | queens)) | (bishopFrom(king, occ) & (men(p, by | BISHOP) | queens));
    }

    // Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
    private static boolean safeWith(Position p, int a, int manA, int b, int manB, int c, int manC) {
        int oldA = put(p, a, manA);
        int oldB = put(p, b, manB);
        int oldC = c >= 0 ? put(p, c, manC) : 0;
        boolean safe = !inCheck(p);
        if (c >= 0) {
            put(p, c, oldC);
        }
        put(p, b, oldB);
        put(p, a, oldA);
        return safe;
    }

    // Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
    private static boolean answersAll(int king, long checking, int s, long filled) {
        long rest = checking & ~bit(s);
        while (rest != 0L) {
            if ((between[(king << 6) | Long.numberOfTrailingZeros(rest)] & filled) == 0L) {
                return false;
            }
            rest &= rest - 1L;
        }
        return true;
    }

    // Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
    // back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
    // the halfmove clock running.
    private static boolean checkExplained(Position p, int enPassant, boolean quiet) {
        int side = p.side;
        int mover = side ^ WHITE;
        int king = kingSquare(p, side);
        boolean white = mover == WHITE;
        int up = white ? 8 : -8;
        int first = white ? 0 : 7;
        if (enPassant != NO_SQUARE) {
            return safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0);
        }
        long checking = checkers(p, king, mover);
        long all = men(p, mover);
        long empty = ~occupied(p);
        // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
        // pawn that promoted: each only if one is missing
        boolean missing = Long.bitCount(men(p, side)) < 16;
        boolean passant = missing && Long.bitCount(men(p, side | PAWN)) < 8;
        boolean promoted = Long.bitCount(men(p, mover | PAWN)) < 8;
        int taken = missing && !quiet ? side | KNIGHT : 0;
        while (all != 0L) {
            int s = Long.numberOfTrailingZeros(all);
            int man = p.board[s];
            int kind = man & 7;
            int file = s & 7;
            int rank = white ? s >> 3 : 7 - (s >> 3);
            int one = s - up;
            all &= all - 1L;
            if (!quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7)) {   // a pawn's advance or capture
                boolean free = (empty & bit(one)) != 0L;
                if (free && answersAll(king, checking, s, bit(one)) && safeWith(p, one, mover | PAWN, s, 0, -1, 0)) {
                    return true;
                }
                if (free && kind == PAWN && rank == 3 && (empty & bit(one - up)) != 0L && answersAll(king, checking, s, bit(one - up)) && safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
                    return true;
                }
                for (int sideStep = -1; sideStep <= 1; sideStep += 2) {
                    int x = one + sideStep;
                    if (file + sideStep < 0 || file + sideStep > 7 || (empty & bit(x)) == 0L) {
                        continue;
                    }
                    if (taken != 0 && answersAll(king, checking, s, bit(x)) && safeWith(p, x, mover | PAWN, s, taken, -1, 0)) {
                        return true;
                    }
                    if (kind == PAWN && passant && rank == 5 && free && answersAll(king, checking, s, bit(x) | bit(one)) && safeWith(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
                        return true;
                    }
                }
            }
            if (kind == PAWN) {
                continue;
            }
            long from = kingFrom[s];   // a piece's move
            if (kind == KNIGHT) {
                from = knightFrom[s];
            }
            if (kind == BISHOP) {
                from = bishopFrom(s, occupied(p));
            }
            if (kind == ROOK) {
                from = rookFrom(s, occupied(p));
            }
            if (kind == QUEEN) {
                from = rookFrom(s, occupied(p)) | bishopFrom(s, occupied(p));
            }
            from &= empty;
            while (from != 0L) {
                int x = Long.numberOfTrailingZeros(from);
                from &= from - 1L;
                if (answersAll(king, checking, s, bit(x)) && safeWith(p, x, man, s, taken, -1, 0)) {
                    return true;
                }
            }
            if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   // castling, from any two files
                int rook = file == 6 ? s - 1 : s + 1;
                if (p.board[rook] != (mover | ROOK)) {
                    continue;
                }
                for (int kingFile = 1; kingFile < 7; kingFile++) {
                    for (int rookFile = 0; rookFile < 8; rookFile++) {
                        int a = 8 * first + kingFile;
                        int b = 8 * first + rookFile;
                        if (rookFile == kingFile || (file == 6) != (rookFile > kingFile)) {
                            continue;
                        }
                        if (((bit(a) | bit(b)) & ~(empty | bit(s) | bit(rook))) != 0L) {
                            continue;
                        }
                        if (!answersAll(king, checking, rook, bit(a) | bit(b))) {
                            continue;
                        }
                        put(p, s, 0);
                        put(p, rook, 0);
                        put(p, a, man);
                        put(p, b, mover | ROOK);
                        boolean safe = !inCheck(p);
                        put(p, a, 0);
                        put(p, b, 0);
                        put(p, s, man);
                        put(p, rook, mover | ROOK);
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
    private static int manOf(int letter) {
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
    private static void readCastling(Position p, byte[] text, int from, int to) {
        int kingFile = -1;
        int[] rookFiles = new int[2];
        rookFiles[0] = -1;
        rookFiles[1] = -1;
        p.castling = 0;
        for (int i = from; i < to; i++) {
            int letter = text[i] | 32;
            boolean white = letter != text[i];
            int us = white ? WHITE : BLACK;
            int first = white ? 0 : 56;
            int king = kingSquare(p, us) - first;
            int file = -1;
            if (text[i] == '-' || king < 0 || king > 7) {
                continue;
            }
            long rooks = men(p, us | ROOK);
            if (letter == 'k') {
                for (int f = king + 1; f < 8; f++) {
                    if ((rooks & bit(first + f)) != 0L) {
                        file = f;
                    }
                }
            } else if (letter == 'q') {
                for (int f = king - 1; f >= 0; f--) {
                    if ((rooks & bit(first + f)) != 0L) {
                        file = f;
                    }
                }
            } else if (letter >= 'a' && letter <= 'h' && (rooks & bit(first + letter - 'a')) != 0L) {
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
            p.castling |= 1 << right;
            p.castlingRook[right] = (byte) (first + file);
        }
        for (int sq = 0; sq < 64; sq++) {
            p.rightsAt[sq] = 0;
        }
        if (kingFile >= 0) {
            p.rightsAt[kingFile] = 3;
            p.rightsAt[56 + kingFile] = 12;
        }
        for (int wing = 0; wing < 2; wing++) {
            if (rookFiles[wing] < 0) {
                continue;
            }
            p.rightsAt[rookFiles[wing]] = (byte) (1 << wing);
            p.rightsAt[56 + rookFiles[wing]] = (byte) (4 << wing);
        }
    }

    // A number, at most 9999, or -1 when something else than a digit is in it.
    private static int readNumber(byte[] text, int from, int to) {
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

    private static boolean castlingLetter(int letter) {
        int small = letter | 32;
        return (small >= 'a' && small <= 'h') || small == 'k' || small == 'q';
    }

    // Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
    private static int readFenBytes(Position p, byte[] text, int n, boolean strict) {
        int[] start = new int[6];
        int[] end = new int[6];
        int fields = 0;
        int i = 0;
        buildTables();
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
            p.bb[k] = 0L;
        }
        for (int sq = 0; sq < 64; sq++) {
            p.board[sq] = 0;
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
                int man = manOf(letter);
                if (man == 0 || file > 7) {
                    return SYNTAX;
                }
                put(p, 8 * rank + file, man);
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
        boolean white = text[start[1]] == 'w';
        boolean rights = end[2] - start[2] > 1 || (fields > 2 && text[start[2]] != '-');
        if (rights) {
            for (int k = start[2]; k < end[2]; k++) {
                if (!castlingLetter(text[k])) {
                    return SYNTAX;
                }
            }
        }
        int square = NO_SQUARE;
        if (end[3] - start[3] == 2) {
            int f = text[start[3]] - 'a';
            int r = text[start[3] + 1] - '1';
            if (!onBoard(f, r)) {
                return SYNTAX;
            }
            square = 8 * r + f;
        } else if (fields > 3 && (end[3] - start[3] != 1 || text[start[3]] != '-')) {
            return SYNTAX;
        }
        p.side = white ? WHITE : BLACK;
        p.enPassant = NO_SQUARE;
        p.halfmove = readNumber(text, start[4], end[4]);
        if (p.halfmove < 0 || readNumber(text, start[5], end[5]) < 0) {
            return SYNTAX;
        }
        if (Long.bitCount(men(p, WHITE | KING)) != 1 || Long.bitCount(men(p, BLACK | KING)) != 1) {
            return KINGS;
        }
        if (((men(p, WHITE | PAWN) | men(p, BLACK | PAWN)) & (RANK_1 | RANK_8)) != 0L) {
            return PAWN_RANK;
        }
        readCastling(p, text, start[2], end[2]);
        // the en passant square stands only behind a pawn that has just advanced two squares
        int up = white ? 8 : -8;
        if (square != NO_SQUARE) {
            boolean stands = (square >> 3) == (white ? 5 : 2) && p.halfmove == 0 && p.board[square] == 0;
            if (!stands || p.board[square + up] != 0 || p.board[square - up] != ((p.side ^ WHITE) | PAWN)) {
                square = NO_SQUARE;
            }
        }
        if (attackedBy(p, kingSquare(p, p.side ^ WHITE), p.side, occupied(p))) {
            return OPPONENT_IN_CHECK;
        }
        if (strict) {
            int problem = materialProblem(p);
            if (problem != READ) {
                return problem;
            }
            if (square != NO_SQUARE && !checkExplained(p, square, false)) {
                square = NO_SQUARE;
            }
            if (square == NO_SQUARE && inCheck(p) && (p.halfmove == 0 || !checkExplained(p, NO_SQUARE, true))) {
                if (!checkExplained(p, NO_SQUARE, false)) {
                    return CHECKS;
                }
                p.halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if (square != NO_SQUARE && canCaptureEnPassant(p, square)) {
            p.enPassant = square;
        }
        return READ;
    }

    // ==== 14. A game ====

    // How a game stands.
    public static final int ONGOING = 0;
    public static final int WHITE_MATES = 1;
    public static final int BLACK_MATES = 2;
    public static final int STALEMATE = 3;
    public static final int SEVENTY_FIVE_MOVES = 4;
    public static final int FIVEFOLD = 5;
    public static final int DEAD_POSITION = 6;
    public static final int WHITE_ON_TIME = 7;
    public static final int BLACK_ON_TIME = 8;
    public static final int WHITE_BY_RESIGNATION = 9;
    public static final int BLACK_BY_RESIGNATION = 10;
    public static final int DRAW_ON_TIME = 11;
    public static final int DRAW_ON_RESIGNATION = 12;
    public static final int FIFTY_MOVES = 13;
    public static final int THREEFOLD = 14;
    public static final String[] RESULT_NAMES = {
        "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
        "dead position", "white wins on time", "black wins on time", "white wins by resignation",
        "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
    };
    public static final int MAX_HISTORY = 160;

    // A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    // fiftyMoves and at threefold repetition with threefold; and at a dead position.
    public static final class Game {
        public final Position position = new Position();
        public int result;   // ONGOING until the game ends
        public int ply;   // plies played
        public int repetitions;   // how many times the position has occurred
        public int whiteDownAt;   // the ply at which each side was proven unable to mate, or -1
        public int blackDownAt;
        public boolean fiftyMoves;   // the rules it ends at by itself
        public boolean threefold;
        public final long[] history = new long[640];   // the codes of the positions since the last capture or pawn move
        public int length;
        public boolean passantBefore;   // of the position before: did an en passant capture stand, a pawn's check?
        public boolean checkBefore;
        Search search = new Search();
    }

    private static boolean sameCode(long[] k, int i, int j) {
        return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3];
    }

    // The positions before this one that need to come only once more for the game to end.
    private static void findDrawn(Game g, int repetition) {
        Search s = g.search;
        int n = g.length - 1;
        s.useDrawn = false;
        if (n < 4 * (repetition - 2) + 1) {
            return;   // a position comes back at the earliest 4 plies later
        }
        setClear(s.drawn);
        for (int i = 0; i < n; i++) {
            int times = 0;
            for (int j = i; j < n; j += 2) {
                if (sameCode(g.history, WORDS * i, WORDS * j)) {
                    times++;
                }
            }
            if (times >= repetition - 1 && setPut(s.drawn, g.history, WORDS * i, 0) < 0) {
                s.useDrawn = true;
            }
        }
    }

    // Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
    private static void lowerFlags(Game g, int tests) {
        Position p = g.position;
        Search s = g.search;
        int ask = (g.blackDownAt < 0 ? ASK_WHITE : 0) | (g.whiteDownAt < 0 ? ASK_BLACK : 0);
        if (ask == 0) {
            return;
        }
        int proven = tests != 0 ? staticTests(p, ask, tests) : 0;
        proven = stalematedSides(p, ask, proven);
        if ((ask & ~proven) != 0) {
            int open = ask & ~proven;
            proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
            int[] first = new int[2];
            int deep = 0;
            int me = askBit(p.side);
            for (int i = 0; i < 2; i++) {
                first[i] = s.failures[i];
                if ((open & ~proven & (1 << i)) != 0 && first[i] != MATE) {
                    deep |= 1 << i;
                }
            }
            if ((deep & me) != 0 && stuckMater(p, p.side)) {
                proven |= me;
                deep &= ~me;
            }
            if (deep != 0) {
                proven |= runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES);
            }
            if ((ask & ~proven) != 0) {
                findDrawn(g, g.threefold ? 3 : 5);
                for (int i = 0; i < 2; i++) {
                    if ((ask & ~proven & (1 << i)) != 0 && runRules(s, p, i == 0 ? WHITE : BLACK, g.fiftyMoves ? 100 : 150, first[i])) {
                        proven |= 1 << i;
                    }
                }
            }
        }
        if ((proven & ASK_BLACK) != 0) {
            g.whiteDownAt = g.ply;
        }
        if ((proven & ASK_WHITE) != 0) {
            g.blackDownAt = g.ply;
        }
    }

    // How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
    private static void judge(Game g, int tests) {
        Position p = g.position;
        int stands = standing(p);
        if (stands != PLAYING) {
            g.result = stands == STALEMATED ? STALEMATE : p.side == WHITE ? BLACK_MATES : WHITE_MATES;
            return;
        }
        lowerFlags(g, tests);
        if (p.halfmove >= (g.fiftyMoves ? 100 : 150)) {
            g.result = g.fiftyMoves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
        } else if (g.repetitions >= (g.threefold ? 3 : 5)) {
            g.result = g.threefold ? THREEFOLD : FIVEFOLD;
        } else if (g.whiteDownAt >= 0 && g.blackDownAt >= 0) {
            g.result = DEAD_POSITION;
        }
        g.passantBefore = p.enPassant != NO_SQUARE;
        g.checkBefore = pawnCheck(p);
    }

    private static void gameOpen(Game g, Position p, boolean fiftyMoves, boolean threefold) {
        copyPosition(g.position, p);
        g.result = ONGOING;
        g.ply = 0;
        g.repetitions = 1;
        g.whiteDownAt = -1;
        g.blackDownAt = -1;
        g.fiftyMoves = fiftyMoves;
        g.threefold = threefold;
        g.length = 1;
        writeCode(p, g.history, 0);
        judge(g, TEST_BOTH);
    }

    // Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
    // false when it is not legal or the game is over.
    public static boolean gamePlay(Game g, int from, int to, int promotion) {
        Position p = g.position;
        if (g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
            return false;
        }
        if ((men(p, p.side) & bit(from)) == 0L) {
            return false;
        }
        Context c = new Context();
        look(p, c);
        if ((targetsOf(p, from, c) & bit(to)) == 0L) {
            return false;
        }
        int flags = flagsOf(p, p.board[from] & 7, from, to);
        boolean promotes = (flags & FLAG_PROMOTION) != 0;
        if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) {
            return false;
        }
        make(p, from | (to << 6) | (flags << 12), promotion);
        g.ply++;
        // a position before a capture or a pawn move can never come back
        if (p.halfmove == 0) {
            g.length = 0;
        }
        if (g.length == MAX_HISTORY) {
            for (int i = WORDS; i < MAX_HISTORY * WORDS; i++) {
                g.history[i - WORDS] = g.history[i];
            }
            g.length--;
        }
        int now = WORDS * g.length;
        writeCode(p, g.history, now);
        g.length++;
        g.repetitions = 1;
        for (int i = now - 2 * WORDS; i >= 0; i -= 8) {
            if (sameCode(g.history, i, now)) {
                g.repetitions++;
            }
        }
        int tests = p.halfmove == 0 ? TEST_BOTH : g.passantBefore || g.checkBefore ? TEST_LOCK : 0;
        judge(g, p.enPassant != NO_SQUARE ? 0 : tests);
        return true;
    }

    // May the player to move claim a draw (the 50-move rule or threefold repetition)?
    public static boolean gameCanClaim(Game g) {
        return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3);
    }

    // The result if the flag of White (white = true) or Black falls now, or that side resigns.
    public static int gameVerdict(Game g, boolean white, boolean resigns) {
        if (g.result != ONGOING) {
            return g.result;
        }
        if ((white ? g.blackDownAt : g.whiteDownAt) >= 0) {
            return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
        }
        if (white) {
            return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
        }
        return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
    }

    // ==== 15. The rest of the interface ====

    /** Reads a FEN. Throws IllegalArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
        "pieces", "promo", "captures" or "checks" (the last five only when strict). */
    public static Position readFen(String fen, boolean strict) {
        byte[] text = new byte[fen.length()];
        for (int i = 0; i < text.length; i++) text[i] = fen.charAt(i) < 128 ? (byte) fen.charAt(i) : 1;
        Position p = new Position();
        int why = readFenBytes(p, text, text.length, strict);
        if (why != READ) throw new IllegalArgumentException(FEN_ERRORS[why]);
        return p;
    }

    /** The memory of the searches: one for each thread, for any number of questions. */
    public static Search newSearch() {
        Search s = new Search();
        setStart(s.seen);
        setStart(s.drawn);
        setStart(s.ruleSeen);
        setStart(s.ruleDead);
        return s;
    }

    /** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
        fiftyMoves and at threefold repetition with threefold; and at a dead position. */
    public static Game newGame(Position p, boolean fiftyMoves, boolean threefold) {
        Game g = new Game();
        g.search = newSearch();
        gameOpen(g, p, fiftyMoves, threefold);
        return g;
    }
}
