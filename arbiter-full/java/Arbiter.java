import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Mateless's arbiter, full version, in its simplest form.
 *
 * <p>Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
 * resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
 * when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
 * answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
 *
 * <pre>
 *   1. the material test   the other side has too little material to mate at all;
 *   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
 *                          side runs into a stalemate whatever is played (Lock.java);
 *   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
 *                          played in all, in a stalemate or in a position that a rung above proves.
 *   When the search ends without having met a mate:
 *   4. the stuck mater     whatever the side plays, the other side has no legal move;
 *   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
 *   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
 *                          can come before it does (Clock.java).
 * </pre>
 *
 * <p>Sound, not complete: what it proves is certain. What it does not prove stays open: the search
 * met a mate (then the side can be mated), or it reached its last ply or its budget (then the
 * answer is unknown, and the side's opponent is taken to be able to mate).
 *
 * <p>A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
 * since every later position is reached from this one by legal moves. The game also counts
 * repetitions and ends at the move rule and the repetition rule.
 *
 * <p>Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
 * kept from one search to the next. This version leaves all of that out. The answers are the same,
 * and so are the numbers of moves the searches play.
 *
 * <p>Squares: a1 = 0, b1 = 1, ..., h8 = 63.
 */
public final class Arbiter {
    private Arbiter() {}

    /** No square. */
    public static final int NONE = -1;

    /**
     * A position.
     *
     * @param board the FEN letter of the man on each square, '.' when empty
     * @param rooks the rooks that may still castle: White's king side and queen side, then Black's
     * @param enPassant the en passant square, only while a legal capture onto it exists
     * @param halfmove plies since the last capture or pawn move
     */
    public record Position(String board, boolean whiteToMove, List<Integer> rooks, int enPassant, int halfmove) {}

    /**
     * A move. Castling is the king's move onto its own rook.
     *
     * @param promotion 'q', 'r', 'b', 'n', or 0
     */
    public record Move(int from, int to, char promotion) {}

    /** What a proof rests on, or why there is none. */
    public enum Reason {
        MATERIAL, LOCK, DOMINO,      // proven: by the material test, the lock detector, the Domino search,
        STUCK, DEEP, RULES,          // the stuck mater, the deep search, the rules
        MATE, HORIZON, BUDGET        // not proven: the search met a mate, its last ply, or ran out of nodes
    }

    /**
     * An answer.
     *
     * @param proven the side can never be mated
     * @param nodes the moves the searches played
     */
    public record Proof(boolean proven, Reason reason, int nodes) {}

    /** How a game stands. */
    public enum Result {
        ONGOING("ongoing"), WHITE_MATES("white checkmates"), BLACK_MATES("black checkmates"), STALEMATE("stalemate"),
        SEVENTY_FIVE_MOVES("75-move rule"), FIVEFOLD("fivefold repetition"), DEAD_POSITION("dead position"),
        WHITE_ON_TIME("white wins on time"), BLACK_ON_TIME("black wins on time"),
        WHITE_BY_RESIGNATION("white wins by resignation"), BLACK_BY_RESIGNATION("black wins by resignation"),
        DRAW_ON_TIME("draw on time"), DRAW_ON_RESIGNATION("draw on resignation"),
        FIFTY_MOVES("50-move rule"), THREEFOLD("threefold repetition");

        private final String words;

        Result(String words) { this.words = words; }

        @Override public String toString() { return words; }
    }

    private static final int DOMINO_PLIES = 3;
    private static final int DOMINO_NODES = 10;
    private static final int DEEP_PLIES = 9;
    private static final int DEEP_NODES = 5000;
    private static final int RULE_PLIES = 40;   // the move rule is asked about from so many plies before it on
    private static final int RULE_NODES = 200000;

    private static final int[][] KNIGHT_STEPS = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}};
    private static final int[][] ROOK_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
    private static final int[][] BISHOP_STEPS = {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}};
    private static final int[][] KING_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}};

    /** The steps of a piece; a rook, a bishop and a queen repeat theirs. */
    private static int[][] steps(char kind) {
        return switch (kind) {
            case 'n' -> KNIGHT_STEPS;
            case 'r' -> ROOK_STEPS;
            case 'b' -> BISHOP_STEPS;
            default -> KING_STEPS;
        };
    }

    // ---- The board ----

    private static boolean isOwn(char man, boolean white) {
        return white ? man >= 'A' && man <= 'Z' : man >= 'a' && man <= 'z';
    }
    private static char kind(char man) { return Character.toLowerCase(man); }                               // 'N' and 'n' are both 'n'
    private static char manOf(char kind, boolean white) { return white ? Character.toUpperCase(kind) : kind; }   // White's 'n' is 'N'

    /** The man on a file and rank: '.' when the square is empty, ' ' off the board. */
    private static char at(String board, int file, int rank) {
        return file >= 0 && file < 8 && rank >= 0 && rank < 8 ? board.charAt(8 * rank + file) : ' ';
    }

    private static int count(String board, char man) {
        int n = 0;
        for (int sq = 0; sq < 64; sq++) if (board.charAt(sq) == man) n++;
        return n;
    }

    /** The men on dark squares only; a1 is dark. */
    private static int countOnDark(String board, char man) {
        int n = 0;
        for (int sq = 0; sq < 64; sq++) if (board.charAt(sq) == man && (sq % 8 + sq / 8) % 2 == 0) n++;
        return n;
    }

    /** Does a man of White (byWhite = true) or Black attack the square? */
    private static boolean attacked(String board, int sq, boolean byWhite) {
        int file = sq % 8, rank = sq / 8;
        int behind = byWhite ? rank - 1 : rank + 1;   // a white pawn attacks from one rank below
        char pawn = manOf('p', byWhite);
        if (at(board, file - 1, behind) == pawn || at(board, file + 1, behind) == pawn) return true;
        for (int[] step : KNIGHT_STEPS)
            if (at(board, file + step[0], rank + step[1]) == manOf('n', byWhite)) return true;
        for (int[] step : KING_STEPS) {
            int df = step[0], dr = step[1], f = file + df, r = rank + dr;
            if (at(board, f, r) == manOf('k', byWhite)) return true;
            while (at(board, f, r) == '.') { f += df; r += dr; }
            char man = at(board, f, r);
            if (man == manOf('q', byWhite) || man == manOf(df != 0 && dr != 0 ? 'b' : 'r', byWhite)) return true;
        }
        return false;
    }

    private static boolean inCheck(String board, boolean white) {
        return attacked(board, board.indexOf(manOf('k', white)), !white);
    }

    // ---- Moves ----

    /** The squares the man on {@code from} may move to, before asking whether its king is then in check,
     * from a1 to h8. */
    private static List<Integer> targets(Position p, int from) {
        String board = p.board();
        boolean white = p.whiteToMove();
        int file = from % 8, rank = from / 8;
        char kind = kind(board.charAt(from));
        List<Integer> squares = new ArrayList<>();
        if (kind == 'p') {
            int up = white ? 1 : -1;
            if (at(board, file, rank + up) == '.') {
                squares.add(from + 8 * up);
                if (rank == (white ? 1 : 6) && at(board, file, rank + 2 * up) == '.') squares.add(from + 16 * up);
            }
            for (int df = -1; df <= 1; df += 2) {
                char man = at(board, file + df, rank + up);
                int to = from + 8 * up + df;
                if (isOwn(man, !white) || (man == '.' && to == p.enPassant())) squares.add(to);
            }
        } else {
            for (int[] step : steps(kind)) {
                int f = file + step[0], r = rank + step[1];
                if (kind != 'n' && kind != 'k')
                    while (at(board, f, r) == '.') { squares.add(8 * r + f); f += step[0]; r += step[1]; }
                char man = at(board, f, r);
                if (man == '.' || isOwn(man, !white)) squares.add(8 * r + f);
            }
            if (kind == 'k')
                for (int rook : p.rooks().subList(white ? 0 : 2, white ? 2 : 4)) if (rook != NONE) squares.add(rook);
        }
        squares.sort(null);
        return squares;
    }

    private static boolean isCastling(Position p, Move m) {
        return kind(p.board().charAt(m.from())) == 'k' && isOwn(p.board().charAt(m.to()), p.whiteToMove());
    }

    /** The board after a move. */
    private static String moveMen(Position p, Move m) {
        char[] board = p.board().toCharArray();
        char man = board[m.from()];
        int first = m.from() - m.from() % 8;
        if (isCastling(p, m)) {
            char rook = board[m.to()];
            boolean kingSide = m.to() > m.from();
            board[m.from()] = board[m.to()] = '.';
            board[first + (kingSide ? 6 : 2)] = man;
            board[first + (kingSide ? 5 : 3)] = rook;
            return new String(board);
        }
        if (kind(man) == 'p' && m.from() % 8 != m.to() % 8 && board[m.to()] == '.')
            board[first + m.to() % 8] = '.';   // the pawn taken en passant
        board[m.from()] = '.';
        board[m.to()] = m.promotion() != 0 ? manOf(m.promotion(), p.whiteToMove()) : man;
        return new String(board);
    }

    /** May the king castle with the rook on {@code rook}? Between the squares the two leave and reach
     * nothing else may stand, and the king may not start, pass or land on an attacked square. */
    private static boolean mayCastle(Position p, int king, int rook) {
        int first = king - king % 8;
        int kingTo = first + (rook > king ? 6 : 2), rookTo = first + (rook > king ? 5 : 3);
        for (int sq = first; sq < first + 8; sq++) {
            boolean kingPath = sq >= Math.min(king, kingTo) && sq <= Math.max(king, kingTo);
            boolean rookPath = sq >= Math.min(rook, rookTo) && sq <= Math.max(rook, rookTo);
            if ((kingPath || rookPath) && p.board().charAt(sq) != '.' && sq != king && sq != rook) return false;
            if (kingPath && attacked(p.board(), sq, !p.whiteToMove())) return false;
        }
        return true;
    }

    private static boolean isLegal(Position p, Move m) {
        if (isCastling(p, m) && !mayCastle(p, m.from(), m.to())) return false;
        return !inCheck(moveMen(p, m), p.whiteToMove());
    }

    /** The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. */
    public static List<Move> legalMoves(Position p) {
        List<Move> moves = new ArrayList<>();
        for (int from = 0; from < 64; from++) {
            char man = p.board().charAt(from);
            if (!isOwn(man, p.whiteToMove())) continue;
            for (int to : targets(p, from)) {
                Move m = new Move(from, to, (char) 0);
                if (!isLegal(p, m)) continue;
                if (kind(man) == 'p' && (to < 8 || to >= 56))
                    for (char promotion : "qrbn".toCharArray()) moves.add(new Move(from, to, promotion));
                else
                    moves.add(m);
            }
        }
        return moves;
    }

    /** Can the side to move legally capture onto the en passant square? */
    private static boolean canCaptureEnPassant(Position p, int square) {
        int file = square % 8, rank = p.whiteToMove() ? 4 : 3;   // the rank its pawns capture from
        for (int df = -1; df <= 1; df += 2)
            if (at(p.board(), file + df, rank) == manOf('p', p.whiteToMove())
                && isLegal(p, new Move(8 * rank + file + df, square, (char) 0))) return true;
        return false;
    }

    /** The position after a legal move. */
    public static Position afterMove(Position p, Move m) {
        char kind = kind(p.board().charAt(m.from()));
        boolean capture = p.board().charAt(m.to()) != '.' && !isCastling(p, m);
        // A castling right goes when its king moves, or its rook moves or is taken.
        List<Integer> rooks = new ArrayList<>(p.rooks());
        for (int i = 0; i < 4; i++) {
            boolean kingMoved = kind == 'k' && (i < 2) == p.whiteToMove();
            if (kingMoved || rooks.get(i) == m.from() || rooks.get(i) == m.to()) rooks.set(i, NONE);
        }
        Position q = new Position(moveMen(p, m), !p.whiteToMove(), rooks, NONE,
                                  kind == 'p' || capture ? 0 : p.halfmove() + 1);
        int passed = (m.from() + m.to()) / 2;
        if (kind == 'p' && Math.abs(m.to() - m.from()) == 16 && canCaptureEnPassant(q, passed))
            return new Position(q.board(), q.whiteToMove(), rooks, passed, 0);
        return q;
    }

    /** The number of lines of {@code depth} legal moves. */
    public static long perft(Position p, int depth) {
        if (depth == 0) return 1;
        List<Move> moves = legalMoves(p);
        if (depth == 1) return moves.size();
        long total = 0;
        for (Move m : moves) total += perft(afterMove(p, m), depth - 1);
        return total;
    }

    // ---- Reading a FEN ----

    private static IllegalArgumentException refused(String why) { return new IllegalArgumentException(why); }

    private static boolean allIn(String field, String allowed) {
        return field.chars().allMatch(c -> allowed.indexOf(c) >= 0);
    }

    /** A field that must be a number or "-": its value (at most 9999), 0 for "-". */
    private static int number(String field) {
        if (field.equals("-")) return 0;
        if (!allIn(field, "0123456789")) throw refused("syntax");
        int n = 0;
        for (char c : field.toCharArray()) n = Math.min(10 * n + (c - '0'), 9999);
        return n;
    }

    /** The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
     * rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
     * stands on another file than the rights before it have given: both colours start alike. */
    private static List<Integer> readCastling(String field, String board) {
        List<Integer> rooks = Arrays.asList(NONE, NONE, NONE, NONE);
        int kingFile = NONE;
        int[] rookFiles = {NONE, NONE};   // king side, queen side
        for (char c : field.replace("-", "").toCharArray()) {
            boolean white = isOwn(c, true);
            char letter = kind(c), rook = manOf('r', white);
            int first = white ? 0 : 56;
            String row = board.substring(first, first + 8);
            int king = row.indexOf(manOf('k', white));
            if (king < 0) continue;
            int file = letter == 'k' ? row.lastIndexOf(rook) : letter == 'q' ? row.indexOf(rook) : letter - 'a';
            if (file < 0 || row.charAt(file) != rook) continue;
            if ((letter == 'k' && file < king) || (letter == 'q' && file > king)) continue;
            int side = file > king ? 0 : 1;
            if (kingFile != NONE && kingFile != king) continue;
            if (rookFiles[side] != NONE && rookFiles[side] != file) continue;
            kingFile = king;
            rookFiles[side] = file;
            rooks.set((white ? 0 : 2) + side, first + file);
        }
        return rooks;
    }

    private static int countMen(String board, boolean white) {
        return (int) board.chars().filter(man -> isOwn((char) man, white)).count();
    }

    /** Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
     * missing pawns could have become (a bishop never changes colour); or pawns off their files by more
     * captures than the other side has lost men. Null when there is nothing of the kind. */
    private static String materialProblem(String board) {
        for (boolean white : new boolean[] {true, false}) {
            int pawns = count(board, manOf('p', white));
            int dark = countOnDark(board, manOf('b', white)), light = count(board, manOf('b', white)) - dark;
            int[] beyond = {count(board, manOf('q', white)) - 1, count(board, manOf('r', white)) - 2,
                            count(board, manOf('n', white)) - 2, dark - 1, light - 1};
            int extra = 0;
            for (int n : beyond) extra += Math.max(0, n);
            if (pawns > 8) return "pawns";
            if (countMen(board, white) > 16) return "pieces";
            if (extra > 8 - pawns) return "promo";
        }
        for (boolean white : new boolean[] {true, false}) {
            // fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
            // the h-file, from the first j starting files, one pawn from each.
            int[] fewest = new int[9];
            for (int file = 0; file < 8; file++)
                for (int rank = 1; rank < 7; rank++) {
                    if (at(board, file, rank) != manOf('p', white)) continue;
                    int[] next = new int[9];
                    next[0] = 99;
                    for (int j = 1; j <= 8; j++)
                        next[j] = Math.min(next[j - 1], fewest[j - 1] + Math.abs(file - (j - 1)));
                    fewest = next;
                }
            if (fewest[8] > 16 - countMen(board, !white)) return "captures";
        }
        return null;
    }

    /** A man put on a square. */
    private record Put(int square, char man) {}

    /** With these men put on the board, is the king of White (white = true) or Black out of check? */
    private static boolean safeWith(String board, boolean white, Put... puts) {
        char[] changed = board.toCharArray();
        for (Put put : puts) changed[put.square()] = put.man();
        return !inCheck(new String(changed), white);
    }

    /** Did the check on the side to move come from a last move? True when some move of the other side,
     * the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
     * advance it records; with quiet, only moves that leave the halfmove clock running. */
    private static boolean checkExplained(Position p, int enPassant, boolean quiet) {
        String b = p.board();
        boolean white = p.whiteToMove(), mover = !white;
        char pawn = manOf('p', mover);
        int up = mover ? 8 : -8;   // the way the mover's pawns go
        if (enPassant != NONE) return safeWith(b, white, new Put(enPassant - up, pawn), new Put(enPassant + up, '.'));
        int men = countMen(b, white);
        // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
        // passant, and a pawn that promoted: each only if a man or a pawn is missing.
        char taken = men < 16 && !quiet ? manOf('n', white) : '.';
        boolean passant = men < 16 && count(b, manOf('p', white)) < 8, promoted = count(b, pawn) < 8;
        for (int to = 0; to < 64; to++) {
            char man = b.charAt(to), kind = kind(man);
            if (!isOwn(man, mover)) continue;
            int file = to % 8, rank = to / 8, behind = to - up;
            int height = mover ? rank : 7 - rank;   // the rank, counted from the mover's side
            boolean promotion = promoted && kind != 'k' && height == 7;
            if (!quiet && (kind == 'p' ? height >= 2 : promotion)) {
                // a pawn's advance, or its capture (promoting on the last rank)
                boolean clear = b.charAt(behind) == '.';
                if (clear && safeWith(b, white, new Put(behind, pawn), new Put(to, '.'))) return true;
                if (kind == 'p' && height == 3 && clear && b.charAt(behind - up) == '.'
                    && safeWith(b, white, new Put(behind - up, pawn), new Put(to, '.'))) return true;
                for (int df = -1; df <= 1; df += 2) {
                    if (at(b, file + df, behind / 8) != '.') continue;
                    if (taken != '.' && safeWith(b, white, new Put(behind + df, pawn), new Put(to, taken))) return true;
                    if (kind == 'p' && passant && height == 5 && clear
                        && safeWith(b, white, new Put(behind + df, pawn), new Put(to, '.'), new Put(behind, manOf('p', white))))
                        return true;
                }
            }
            if (kind == 'p') continue;
            for (int[] step : steps(kind)) {   // a piece's move
                for (int f = file + step[0], r = rank + step[1]; at(b, f, r) == '.'; f += step[0], r += step[1]) {
                    if (safeWith(b, white, new Put(8 * r + f, man), new Put(to, taken))) return true;
                    if (kind == 'n' || kind == 'k') break;
                }
            }
            if (kind == 'k' && height == 0 && (file == 2 || file == 6)) {   // castling, from any files
                int rook = file == 6 ? to - 1 : to + 1, first = 8 * rank;
                if (b.charAt(rook) != manOf('r', mover)) continue;
                for (int kf = 1; kf <= 6; kf++)
                    for (int rf = 0; rf <= 7; rf++) {
                        if (file == 6 ? rf <= kf : rf >= kf) continue;
                        int kingFrom = first + kf, rookFrom = first + rf;
                        if (b.charAt(kingFrom) != '.' && kingFrom != to && kingFrom != rook) continue;
                        if (b.charAt(rookFrom) != '.' && rookFrom != to && rookFrom != rook) continue;
                        if (safeWith(b, white, new Put(to, '.'), new Put(rook, '.'),
                                     new Put(kingFrom, man), new Put(rookFrom, manOf('r', mover)))) return true;
                    }
            }
        }
        return false;
    }

    /**
     * Reads a FEN.
     *
     * @throws IllegalArgumentException when it is refused; its message says why: syntax, kings, pawnrank,
     *     oppcheck, pawns, pieces, promo, captures or checks (the last five only when strict)
     */
    public static Position readFen(String fen, boolean strict) {
        // the fields; those after the side to move may be missing
        String[] given = fen.strip().split("\\s+");
        if (given.length < 2) throw refused("syntax");
        String[] fields = {"", "", "-", "-", "-", "-"};
        System.arraycopy(given, 0, fields, 0, Math.min(given.length, 6));
        String side = fields[1], castling = fields[2], ep = fields[3];

        // the board
        String[] rows = fields[0].split("/", -1);
        if (rows.length != 8) throw refused("syntax");
        StringBuilder men = new StringBuilder();
        for (int rank = 0; rank < 8; rank++) {
            for (char c : rows[7 - rank].toCharArray()) {
                if ("pnbrqkPNBRQK12345678".indexOf(c) < 0) throw refused("syntax");
                men.append(c >= '1' && c <= '8' ? ".".repeat(c - '0') : String.valueOf(c));
            }
            if (men.length() != 8 * (rank + 1)) throw refused("syntax");
        }
        String board = men.toString();

        // the other fields
        if (!side.equals("w") && !side.equals("b")) throw refused("syntax");
        if (!castling.equals("-") && !allIn(castling, "KQkqABCDEFGHabcdefgh")) throw refused("syntax");
        if (!ep.matches("-|[a-h][1-8]")) throw refused("syntax");
        int halfmove = number(fields[4]);
        number(fields[5]);
        if (count(board, 'K') != 1 || count(board, 'k') != 1) throw refused("kings");
        for (int file = 0; file < 8; file++)
            if (kind(at(board, file, 0)) == 'p' || kind(at(board, file, 7)) == 'p') throw refused("pawnrank");
        boolean white = side.equals("w");
        List<Integer> rooks = readCastling(castling, board);

        // The en passant square stands only behind a pawn that has just advanced two squares.
        int square = NONE, up = white ? 8 : -8;
        if (!ep.equals("-") && ep.charAt(1) == (white ? '6' : '3') && halfmove == 0) {
            int s = 8 * (ep.charAt(1) - '1') + ep.charAt(0) - 'a';
            if (board.charAt(s) == '.' && board.charAt(s + up) == '.' && board.charAt(s - up) == manOf('p', !white)) square = s;
        }

        Position p = new Position(board, white, rooks, NONE, halfmove);
        if (inCheck(board, !white)) throw refused("oppcheck");
        if (strict) {
            String problem = materialProblem(board);
            if (problem != null) throw refused(problem);
            if (square != NONE && !checkExplained(p, square, false)) square = NONE;
            if (square == NONE && inCheck(board, white) && !(halfmove > 0 && checkExplained(p, NONE, true))) {
                if (!checkExplained(p, NONE, false)) throw refused("checks");
                halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if (square != NONE && !canCaptureEnPassant(p, square)) square = NONE;
        return new Position(board, white, rooks, square, halfmove);
    }

    // ---- The static tests ----

    /** 1. The material test: has the side that would mate too little material to mate at all? */
    private static boolean materialTest(Position p, boolean white) {
        String b = p.board();
        boolean mater = !white;
        if (count(b, manOf('q', mater)) + count(b, manOf('r', mater)) > 0) return false;
        int knights = count(b, manOf('n', mater)), bishops = count(b, manOf('b', mater));
        if (knights + bishops == 0) return count(b, manOf('p', mater)) == 0;   // a king, or a king and pawns
        if (count(b, 'P') + count(b, 'p') > 0) return false;
        int ownKnights = count(b, manOf('n', white)), ownBishops = count(b, manOf('b', white));
        if (knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
            return knights == 1 && bishops == 0 && ownKnights + ownBishops + count(b, manOf('r', white)) == 0;
        // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
        int dark = countOnDark(b, manOf('b', mater)), ownDark = countOnDark(b, manOf('b', white));
        if (dark > 0 && dark < bishops) return false;
        return ownKnights == 0 && (dark > 0 ? ownBishops - ownDark : ownDark) == 0;
    }

    /** The squares of the men named, as a set. */
    private static long set(String board, String men) {
        long s = 0;
        for (int sq = 0; sq < 64; sq++) if (men.indexOf(board.charAt(sq)) >= 0) s |= 1L << sq;
        return s;
    }

    /** 2. What the lock detector (Lock.java) reads from this position. */
    private static Lock.Pieces piecesOf(Position p) {
        String b = p.board();
        List<Integer> rooks = p.rooks();
        return new Lock.Pieces(set(b, "P"), set(b, "p"), set(b, "K"), set(b, "k"), set(b, "B"), set(b, "b"),
            set(b, "N"), set(b, "n"), set(b, "R"), set(b, "r"), set(b, "Q"), set(b, "q"), p.whiteToMove(), p.enPassant() != NONE,
            rooks.get(0) != NONE || rooks.get(1) != NONE, rooks.get(2) != NONE || rooks.get(3) != NONE);
    }

    /** Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
     * move while an en passant capture stood, and a step out of a pawn's check. While an en passant
     * capture stands they are not asked. */
    private static boolean testsChange(Position p, Position q) {
        if (q.enPassant() != NONE) return false;
        int king = p.board().indexOf(manOf('k', p.whiteToMove())), ahead = king / 8 + (p.whiteToMove() ? 1 : -1);
        char pawn = manOf('p', !p.whiteToMove());
        boolean pawnCheck = at(p.board(), king % 8 - 1, ahead) == pawn || at(p.board(), king % 8 + 1, ahead) == pawn;
        return q.halfmove() == 0 || p.enPassant() != NONE || pawnCheck;
    }

    // ---- The searches ----

    /** The position without its halfmove clock: what makes two positions the same. */
    private static Position key(Position p) { return new Position(p.board(), p.whiteToMove(), p.rooks(), p.enPassant(), 0); }

    /** What a search keeps. */
    private static final class Search {
        final boolean white;                  // the side asked about
        final int budget;                     // the moves it may play
        final Set<Position> drawn;            // where the repetition rule ends the game
        int nodes = 0;                        // the moves played so far
        Reason reason = Reason.BUDGET;        // why it fails, once it does
        final Map<Position, Integer> seen = new HashMap<>();   // the positions met, with their halfmove clocks

        Search(boolean white, int budget, Set<Position> drawn) {
            this.white = white;
            this.budget = budget;
            this.drawn = drawn;
        }

        boolean fails(Reason why) {
            reason = why;
            return false;
        }

        /** 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every
         * line from this position end without a mate, within {@code depth} plies? changed: can the static
         * tests say something new here? */
        boolean domino(Position p, int depth, boolean changed) {
            Position now = key(p);
            if (drawn.contains(now) || seen.containsKey(now)) return true;
            seen.put(now, p.halfmove());
            if (changed && (materialTest(p, white) || Lock.locked(piecesOf(p), white))) return true;
            List<Move> moves = legalMoves(p);
            if (moves.isEmpty())   // a mate of the side asked about; if not, a stalemate or a mate of the other side
                return !inCheck(p.board(), white) || fails(Reason.MATE);
            if (depth == 0) return fails(Reason.HORIZON);
            for (Move m : moves) {
                if (nodes == budget) return fails(Reason.BUDGET);
                nodes++;
                Position q = afterMove(p, m);
                if (!domino(q, depth - 1, testsChange(p, q))) return false;
            }
            return true;
        }

        /** 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a
         * pawn move starts the clock again; what can follow that move the ladder says. Does every line
         * from this position end without a mate, and with every such move leading where no mate can
         * follow? clock: the bound (Clock.java), or null; dead: the positions after such moves where
         * none can. */
        boolean outlasts(Position p, int moveRule, Clock clock, Set<Position> dead) {
            Position now = key(p);
            // met with as many plies left, or more
            if (drawn.contains(now) || seen.getOrDefault(now, moveRule) <= p.halfmove()) return true;
            seen.put(now, p.halfmove());
            int left = moveRule - p.halfmove();
            if (clock != null && !clock.inTime(p.board(), p.whiteToMove(), left)) return true;
            List<Position> after = legalMoves(p).stream().map(m -> afterMove(p, m)).toList();
            for (boolean quiet : new boolean[] {false, true})   // the captures and pawn moves first
                for (Position q : after) {
                    if (q.halfmove() > 0 != quiet) continue;
                    if (nodes >= budget) return fails(Reason.BUDGET);
                    nodes++;
                    if (q.whiteToMove() == white && inCheck(q.board(), white) && legalMoves(q).isEmpty()) return fails(Reason.MATE);
                    if (quiet) {
                        if (!outlasts(q, moveRule, clock, dead)) return false;
                    } else if (!dead.contains(q)) {
                        Proof proof = cannotBeMated(q, white, 0);
                        nodes += proof.nodes();
                        if (!proof.proven()) return fails(Reason.HORIZON);
                        dead.add(q);
                    }
                }
            return true;
        }
    }

    /** 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
     * of them a move after any move of the side asked about. Not asked while that side may castle, nor
     * where the game is over. */
    private static boolean stuckMater(Position p, boolean white) {
        if (p.whiteToMove() != white || p.rooks().get(white ? 0 : 2) != NONE || p.rooks().get(white ? 1 : 3) != NONE) return false;
        for (char kind : "nbrq".toCharArray()) if (p.board().indexOf(manOf(kind, !white)) >= 0) return false;
        return legalMoves(p).stream().allMatch(m -> legalMoves(afterMove(p, m)).isEmpty());
    }

    /** Can White (white = true) or Black never be mated, whatever legal moves are played? moveRule: the
     * plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not). */
    public static Proof cannotBeMated(Position p, boolean white, int moveRule) {
        return cannotBeMated(p, white, moveRule, Set.of(), true);
    }

    /** The same in a game: drawn are the positions where the repetition rule ends it, and changed says
     * whether the static tests can say something new here. */
    private static Proof cannotBeMated(Position p, boolean white, int moveRule, Set<Position> drawn, boolean changed) {
        if (changed && materialTest(p, white)) return new Proof(true, Reason.MATERIAL, 0);
        Lock.Pieces pieces = piecesOf(p);
        if ((changed && Lock.locked(pieces, white)) || Lock.stalematedFlagged(pieces, white)) return new Proof(true, Reason.LOCK, 0);
        Search first = new Search(white, DOMINO_NODES, Set.of()), last = first;
        if (first.domino(p, DOMINO_PLIES, false)) return new Proof(true, Reason.DOMINO, first.nodes);
        int nodes = first.nodes;
        boolean proven = false;
        if (first.reason != Reason.MATE) {
            if (stuckMater(p, white)) return new Proof(true, Reason.STUCK, nodes);
            last = new Search(white, DEEP_NODES, Set.of());
            proven = last.domino(p, DEEP_PLIES, false);
            nodes += last.nodes;
            if (proven) return new Proof(true, Reason.DEEP, nodes);
        } else if (nodes == 0) {
            return new Proof(false, Reason.MATE, 0);   // mated already
        }
        if (moveRule > 0 && p.halfmove() + RULE_PLIES >= moveRule) {
            last = new Search(white, RULE_NODES, drawn);
            boolean castling = p.rooks().stream().anyMatch(rook -> rook != NONE);
            proven = p.halfmove() >= moveRule || last.outlasts(p, moveRule, castling ? null : new Clock(p.board(), white), new HashSet<>());
            nodes += Math.min(last.nodes, RULE_NODES);
        } else if (!drawn.isEmpty()) {
            last = new Search(white, first.reason == Reason.MATE ? DOMINO_NODES : DEEP_NODES, drawn);
            proven = last.domino(p, DEEP_PLIES, false);
            nodes += last.nodes;
        }
        return new Proof(proven, proven ? Reason.RULES : last.reason, nodes);
    }

    // ---- A game ----

    /** A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
     * fiftyMoves; and at fivefold repetition, or at threefold with threefold. */
    public static final class Game {
        private final boolean fiftyMoves, threefold;
        private Position position;
        private Result result = Result.ONGOING;
        private int ply = 0, repetitions = 1, whiteDownAt = NONE, blackDownAt = NONE;
        private final List<Position> history = new ArrayList<>();   // the positions since the last capture or pawn move

        public Game(Position position, boolean fiftyMoves, boolean threefold) {
            this.position = position;
            this.fiftyMoves = fiftyMoves;
            this.threefold = threefold;
            history.add(key(position));
            judge(true);
        }

        public Position position() { return position; }
        /** ONGOING until the game ends. */
        public Result result() { return result; }
        /** Plies played. */
        public int ply() { return ply; }
        /** How many times the position has occurred. */
        public int repetitions() { return repetitions; }
        /** The ply at which White was proven unable to mate, or NONE. */
        public int whiteDownAt() { return whiteDownAt; }
        /** The ply at which Black was proven unable to mate, or NONE. */
        public int blackDownAt() { return blackDownAt; }

        /** Plays a move and brings the result up to date; false when it is not legal or the game is over. */
        public boolean play(Move move) {
            if (result != Result.ONGOING || !legalMoves(position).contains(move)) return false;
            Position before = position;
            position = afterMove(before, move);
            ply++;
            // A position before a capture or a pawn move can never come back.
            if (position.halfmove() == 0) history.clear();
            history.add(key(position));
            repetitions = Collections.frequency(history, key(position));
            judge(testsChange(before, position));
            return true;
        }

        /** How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
         * a dead position. Each side not yet proven unable to mate is asked about again, under the rules
         * of the game. changed: can the static tests say something new? */
        private void judge(boolean changed) {
            Position p = position;
            if (legalMoves(p).isEmpty()) {
                if (!inCheck(p.board(), p.whiteToMove())) result = Result.STALEMATE;
                else result = p.whiteToMove() ? Result.BLACK_MATES : Result.WHITE_MATES;
                return;
            }
            int moveRule = fiftyMoves ? 100 : 150, repetition = threefold ? 3 : 5;
            Set<Position> drawn = new HashSet<>();   // the positions before this one that need to occur only once more
            List<Position> before = history.subList(0, history.size() - 1);
            for (Position q : before) if (Collections.frequency(before, q) >= repetition - 1) drawn.add(q);
            if (whiteDownAt == NONE && cannotBeMated(p, false, moveRule, drawn, changed).proven()) whiteDownAt = ply;
            if (blackDownAt == NONE && cannotBeMated(p, true, moveRule, drawn, changed).proven()) blackDownAt = ply;
            if (p.halfmove() >= moveRule) result = fiftyMoves ? Result.FIFTY_MOVES : Result.SEVENTY_FIVE_MOVES;
            else if (repetitions >= repetition) result = threefold ? Result.THREEFOLD : Result.FIVEFOLD;
            else if (whiteDownAt != NONE && blackDownAt != NONE) result = Result.DEAD_POSITION;
        }

        /** May the player to move claim a draw (the 50-move rule or threefold repetition)? */
        public boolean canClaim() {
            return result == Result.ONGOING && (position.halfmove() >= 100 || repetitions >= 3);
        }

        /** The result if the flag of White (white = true) or Black falls now, or that side resigns. */
        public Result verdict(boolean white, boolean resigns) {
            if (result != Result.ONGOING) return result;
            boolean draw = (white ? blackDownAt : whiteDownAt) != NONE;   // the opponent can never mate
            if (draw) return resigns ? Result.DRAW_ON_RESIGNATION : Result.DRAW_ON_TIME;
            if (white) return resigns ? Result.BLACK_BY_RESIGNATION : Result.BLACK_ON_TIME;
            return resigns ? Result.WHITE_BY_RESIGNATION : Result.WHITE_ON_TIME;
        }
    }
}
