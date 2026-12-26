// Tests Arbiter.java on ../positions.tsv, ../games.tsv and ../perft.tsv:
//   javac Lock.java Clock.java Arbiter.java Test.java && java Test [the folder of the three files]
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

public final class Test {
    private static long wrong = 0;

    /** One answer against the file's. */
    private static void check(String fen, String what, String expected, Object got) {
        if (expected.equals(got.toString())) return;
        if (++wrong <= 10) System.out.println("wrong: " + fen + ": " + what + ": expected " + expected + ", got " + got);
    }

    /** The lines of a file that are not comments, cut at their tabs. */
    private static List<String[]> lines(String folder, String name) throws IOException {
        return Files.readAllLines(Path.of(folder, name)).stream()
            .filter(line -> !line.startsWith("#") && !line.isBlank()).map(line -> line.split("\t", -1)).toList();
    }

    /** What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
    private static String readAs(Arbiter.Position p) {
        StringBuilder rooks = new StringBuilder();
        for (int i = 0; i < 4; i++)
            if (p.rooks().get(i) != Arbiter.NONE) rooks.append((char) ((i < 2 ? 'A' : 'a') + p.rooks().get(i) % 8));
        String ep = p.enPassant() == Arbiter.NONE ? "-" : (char) ('a' + p.enPassant() % 8) + "" + (p.enPassant() / 8 + 1);
        return (rooks.isEmpty() ? "-" : rooks) + " " + ep + " " + p.halfmove();
    }

    private static String proofAs(Arbiter.Proof proof) {
        if (proof.proven() != (proof.reason().compareTo(Arbiter.Reason.RULES) <= 0)) return "proven and reason disagree";
        return proof.reason().name().toLowerCase() + " " + proof.nodes();
    }

    private static int square(String m, int i) { return m.charAt(i) - 'a' + 8 * (m.charAt(i + 1) - '1'); }

    public static void main(String[] args) throws IOException {
        String folder = args.length > 0 ? args[0] : "..";

        List<String[]> positions = lines(folder, "positions.tsv");
        for (String[] f : positions) {
            Arbiter.Position p;
            try {
                p = Arbiter.readFen(f[0], f[1].startsWith("strict"));
            } catch (IllegalArgumentException error) {
                check(f[0], "read", f[2], error.getMessage());
                continue;
            }
            check(f[0], "read", f[2], readAs(p));
            if (f.length < 5) continue;
            // "loose 150": asked under the 75-move rule
            int moveRule = f[1].contains(" ") ? Integer.parseInt(f[1].split(" ")[1]) : 0;
            check(f[0], "White", f[3], proofAs(Arbiter.cannotBeMated(p, true, moveRule)));
            check(f[0], "Black", f[4], proofAs(Arbiter.cannotBeMated(p, false, moveRule)));
        }

        List<String[]> games = lines(folder, "games.tsv");
        for (String[] f : games) {
            Arbiter.Game g = new Arbiter.Game(Arbiter.readFen(f[0], true), f[1].startsWith("50"), f[1].endsWith("3"));
            if (g.play(new Arbiter.Move(0, 0, (char) 0))) check(f[0], "a1a1", "refused", "played");
            String reps = "" + g.repetitions(), claims = g.canClaim() ? "1" : "0";
            for (String m : f[2].equals("-") ? new String[0] : f[2].split(" ")) {
                char promotion = m.length() > 4 ? m.charAt(4) : 0;
                if (!g.play(new Arbiter.Move(square(m, 0), square(m, 2), promotion))) { check(f[0], "move", m, "not legal"); break; }
                reps += g.repetitions();
                claims += g.canClaim() ? "1" : "0";
            }
            if (g.result() != Arbiter.Result.ONGOING)
                for (Arbiter.Move m : Arbiter.legalMoves(g.position())) if (g.play(m)) check(f[0], "a move after the end", "refused", "played");
            check(f[0], "repetitions", f[3], reps);
            check(f[0], "claims", f[4], claims);
            check(f[0], "result", f[5], g.result());
            check(f[0], "White down at", f[6], g.whiteDownAt());
            check(f[0], "Black down at", f[7], g.blackDownAt());
            check(f[0], "White's flag falls", f[8], g.verdict(true, false));
            check(f[0], "Black resigns", f[9], g.verdict(false, true));
        }

        List<String[]> perfts = lines(folder, "perft.tsv");
        for (String[] f : perfts) check(f[0], "perft", f[2], Arbiter.perft(Arbiter.readFen(f[0], false), Integer.parseInt(f[1])));

        System.out.println("java: " + positions.size() + " positions, " + games.size() + " games, " + perfts.size() + " perfts, " + wrong + " wrong");
        System.exit(wrong > 0 ? 1 : 0);
    }
}
