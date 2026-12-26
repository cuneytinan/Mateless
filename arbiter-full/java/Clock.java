import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Mateless's clock bound, in its simplest form.
 *
 * <p>Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
 * Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
 * how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
 * first, and the search (Arbiter.java) need not look at that position's moves.
 *
 * <p>The answer is a lower bound: it never says "too late" of something that can come in time. Every
 * man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
 *
 * <pre>
 *   a mate       on some square the king can walk to, one man checks it and the men of the other side
 *                together cover every flight the pawns leave open, or a man of its own stands
 *                there. Each of them walks to the square it covers its share from.
 *   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
 *   a pawn move  at once, or once the man in front of the pawn has stepped aside.
 * </pre>
 *
 * <p>The two sides move in turns and either may wait, so the plies follow from the moves each side
 * needs.
 *
 * <p>Squares: a1 = 0, b1 = 1, ..., h8 = 63.
 */
public final class Clock {
    private static final int FAR = 99;        // the moves to a square a man never reaches
    private static final int EXACT_MEN = 4;   // with more men than this, the cover of a net is counted roughly
    private static final String MEN = "PNBRQKpnbrqk";

    private static final int[][] KNIGHT_STEPS = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
    private static final int[][] ROOK_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
    private static final int[][] BISHOP_STEPS = {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}};
    private static final int[][] KING_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}};

    /** A man on a square. */
    private record Man(char man, int square) {}
    /** A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of the net). */
    private record Help(int moves, int covers) {}

    private final boolean white;                                        // the side asked about
    private final char[] pawns = new char[64];                          // the board with nothing but its pawns
    private final long guardedByWhite, guardedByBlack;                  // the squares each side's pawns attack
    private final boolean[] counts = new boolean[12];                   // by man: may a mate be possible after such a man is taken?
    private final int[][][] distances = new int[12][64][];              // what is worked out once, when asked
    private final List<Help>[][][] helps = newHelps();

    @SuppressWarnings("unchecked")
    private static List<Help>[][][] newHelps() { return (List<Help>[][][]) new List<?>[12][64][64]; }

    /** The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
     * these men (64 letters, a1 first, '.' for an empty square). */
    public Clock(String board, boolean white) {
        this.white = white;
        long byWhite = 0, byBlack = 0;
        int[] men = new int[12];   // the men of each kind
        int own = 0;               // those of the side asked about, its king apart
        for (int sq = 0; sq < 64; sq++) {
            char man = board.charAt(sq);
            pawns[sq] = kind(man) == 'p' ? man : '.';
            if (man == '.') continue;
            men[MEN.indexOf(man)]++;
            if (isOwn(man, white) && kind(man) != 'k') own++;
            for (int df = -1; df <= 1; df += 2) {
                if (man == 'P' && onBoard(sq % 8 + df, sq / 8 + 1)) byWhite |= 1L << (sq + 8 + df);
                if (man == 'p' && onBoard(sq % 8 + df, sq / 8 - 1)) byBlack |= 1L << (sq - 8 + df);
            }
        }
        guardedByWhite = byWhite;
        guardedByBlack = byBlack;
        // A capture counts unless it leaves the other side a bare king, or one knight or bishop against a bare king.
        int other = white ? 6 : 0;   // the first number of the other side's men: pawn, knight, bishop, rook, queen
        for (int m = 0; m < 12; m++) {
            int left = 0, light = 0;   // its men left, a king apart, and the knights and bishops of them
            for (int i = 0; i < 5; i++) {
                int n = men[other + i] - (other + i == m ? 1 : 0);
                left += n;
                if (i == 1 || i == 2) light += n;
            }
            boolean bare = own - (isOwn(MEN.charAt(m), white) ? 1 : 0) == 0;
            counts[m] = left > 1 || (left == 1 && !(light == 1 && bare));
        }
    }

    private static boolean isWhite(char man) { return man >= 'A' && man <= 'Z'; }
    private static boolean isOwn(char man, boolean white) { return white ? isWhite(man) : man >= 'a' && man <= 'z'; }
    private static char kind(char man) { return Character.toLowerCase(man); }
    private static boolean onBoard(int file, int rank) { return file >= 0 && file < 8 && rank >= 0 && rank < 8; }
    private static boolean has(long set, int sq) { return (set >> sq & 1) != 0; }

    private long guarded(boolean byWhite) { return byWhite ? guardedByWhite : guardedByBlack; }
    private boolean counts(char man) { return counts[MEN.indexOf(man)]; }

    /** The squares a man attacks: up to the first pawn, which it attacks too. */
    private long attacks(char man, int from) {
        char k = kind(man);
        long set = 0;
        for (int[] step : k == 'n' ? KNIGHT_STEPS : k == 'r' ? ROOK_STEPS : k == 'b' ? BISHOP_STEPS : KING_STEPS)
            for (int f = from % 8 + step[0], r = from / 8 + step[1]; onBoard(f, r); f += step[0], r += step[1]) {
                set |= 1L << (8 * r + f);
                if (k == 'n' || k == 'k' || pawns[8 * r + f] != '.') break;
            }
        return set;
    }

    /** The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
     * attacks. */
    private int[] distances(char man, int from) {
        int[][] known = distances[MEN.indexOf(man)];
        if (known[from] != null) return known[from];
        int[] d = known[from] = new int[64], queue = new int[64];
        Arrays.fill(d, FAR);
        d[from] = 0;
        queue[0] = from;
        long closed = kind(man) == 'k' ? guarded(!isWhite(man)) : 0;
        for (int q = 0, n = 1; q < n; q++) {
            long next = attacks(man, queue[q]) & ~closed;
            for (int to = 0; to < 64; to++)
                if (has(next, to) && pawns[to] == '.' && d[to] == FAR) { d[to] = d[queue[q]] + 1; queue[n++] = to; }
        }
        return d;
    }

    /** The plies until one side has made {@code moves} moves, the last of them ending the line, and the
     * other side {@code others} before it; first: the side that ends the line is to move. */
    private static int line(int moves, int others, boolean first) {
        return first ? 2 * Math.max(moves, others + 1) - 1 : 2 * Math.max(moves, others);
    }

    /** Could a mate of the side asked about, a capture or a pawn move come within {@code plies} plies of
     * this board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
     * passant capture stands near the move rule: the pawn has just moved.) */
    public boolean inTime(String board, boolean whiteToMove, int plies) {
        return exitInTime(board, whiteToMove, plies) || mateInTime(board, whiteToMove, plies);
    }

    // ---- A capture or a pawn move ----

    private boolean exitInTime(String board, boolean whiteToMove, int plies) {
        for (int sq = 0; sq < 64; sq++) {
            char man = board.charAt(sq);
            if (man == '.' || kind(man) == 'k') continue;
            boolean isWhite = isWhite(man), first = whiteToMove != isWhite;   // first: the side that takes it is to move
            if (kind(man) == 'p') {
                int ahead = sq + (isWhite ? 8 : -8);
                // it advances
                if (pawns[ahead] == '.' && (first || board.charAt(ahead) != '.' ? 2 : 1) <= plies) return true;
                for (int df = -1; df <= 1; df += 2)   // it takes a pawn
                    if (onBoard(sq % 8 + df, 0) && isOwn(pawns[ahead + df], !isWhite) && counts(pawns[ahead + df]) &&
                        (first ? 2 : 1) <= plies) return true;
            }
            if (!counts(man)) continue;
            int[] own = kind(man) == 'p' ? null : distances(man, sq);
            for (int from = 0; from < 64; from++) {   // a man takes it, on the way or on its square
                char taker = board.charAt(from);
                if (!isOwn(taker, !isWhite) || kind(taker) == 'p') continue;
                int[] d = distances(taker, from);
                for (int to = 0; to < 64; to++) {
                    if (d[to] == FAR) continue;
                    if (own != null && to != from && own[to] != FAR && line(d[to], own[to], first) <= plies) return true;
                    if (own == null && line(d[to] + 1, 0, first) <= plies && has(attacks(taker, to), sq)) return true;
                }
            }
            for (int to = 0; own != null && to < 64; to++)   // a pawn takes it
                if (has(guarded(!isWhite), to) && own[to] != FAR && line(1, own[to], first) <= plies) return true;
        }
        return false;
    }

    // ---- A mate ----

    /** The squares of the net round a king on k: k itself, then the flights the pawns leave open. */
    private int[] net(int k) {
        int[] squares = new int[9];
        int n = 0;
        squares[n++] = k;
        for (int[] step : KING_STEPS) {
            int f = k % 8 + step[0], r = k / 8 + step[1], to = 8 * r + f;
            if (onBoard(f, r) && !isOwn(pawns[to], white) && !has(guarded(!white), to)) squares[n++] = to;
        }
        return Arrays.copyOf(squares, n);
    }

    /** The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
     * nothing more than one before it is left out. A king covers nothing from beside the other king, so
     * it never gives the check. */
    private List<Help> helps(Man m, int k) {
        List<Help>[] known = helps[MEN.indexOf(m.man)][m.square];
        if (known[k] != null) return known[k];
        List<Help> ways = known[k] = new ArrayList<>();
        int[] squares = net(k), d = distances(m.man, m.square);
        for (int moves = 0; moves < 64; moves++)
            for (int to = 0; to < 64; to++) {
                if (d[to] != moves || to == k) continue;
                if (kind(m.man) == 'k' && Math.abs(to % 8 - k % 8) <= 1 && Math.abs(to / 8 - k / 8) <= 1) continue;
                long set = attacks(m.man, to);
                int covers = 0;
                for (int i = 0; i < squares.length; i++) if (has(set, squares[i])) covers |= 1 << i;
                boolean more = covers != 0;
                for (Help way : ways) if ((covers & ~way.covers) == 0) more = false;
                if (more) ways.add(new Help(moves, covers));
            }
        return ways;
    }

    /** Can the men cover the squares {@code need} of the net round a king on k in so many moves in all?
     * With more than EXACT_MEN men: can each square alone be covered by one of them? */
    private boolean covered(List<Man> men, int k, int need, int moves) {
        if (need == 0) return true;
        if (men.size() > EXACT_MEN) {
            int found = 0;
            for (Man m : men) for (Help way : helps(m, k)) if (way.moves <= moves) found |= way.covers;
            return (need & ~found) == 0;
        }
        if (men.isEmpty()) return false;
        List<Man> others = men.subList(1, men.size());
        if (covered(others, k, need, moves)) return true;   // without the first man
        for (Help way : helps(men.get(0), k))
            if (way.moves <= moves && (way.covers & need) != 0 && covered(others, k, need & ~way.covers, moves - way.moves)) return true;
        return false;
    }

    /** Can the net round a king on k close, {@code need} still open: men of the king's own side (own) may
     * each stand on a flight, with kingMoves moves left between them and the king; the other side has
     * {@code moves}. */
    private boolean closes(List<Man> men, List<Man> own, int k, int need, int kingMoves, int moves) {
        if (own.isEmpty()) return covered(men, k, need, moves);
        List<Man> others = own.subList(1, own.size());
        if (closes(men, others, k, need, kingMoves, moves)) return true;
        int[] squares = net(k), d = distances(own.get(0).man, own.get(0).square);
        for (int i = 1; i < squares.length; i++)
            if ((need >> i & 1) != 0 && d[squares[i]] <= kingMoves &&
                closes(men, others, k, need & ~(1 << i), kingMoves - d[squares[i]], moves)) return true;
        return false;
    }

    private boolean mateInTime(String board, boolean whiteToMove, int plies) {
        boolean first = whiteToMove != white;                   // the side that mates is to move
        int moves = first ? (plies + 1) / 2 : plies / 2;        // the moves it has
        int kingMoves = first ? moves - 1 : moves;              // and the other side
        if (moves < 1) return false;
        List<Man> men = new ArrayList<>(), own = new ArrayList<>();
        for (int sq = 0; sq < 64; sq++) {
            char man = board.charAt(sq);
            if (man == '.' || kind(man) == 'p') continue;
            if (isOwn(man, !white)) men.add(new Man(man, sq));
            else if (kind(man) != 'k') own.add(new Man(man, sq));
        }
        char king = white ? 'K' : 'k';
        int[] d = distances(king, board.indexOf(king));
        for (int k = 0; k < 64; k++)
            if (d[k] <= kingMoves && !has(guarded(!white), k) &&
                closes(men, own, k, (1 << net(k).length) - 1, kingMoves - d[k], moves)) return true;
        return false;
    }
}
