// Tests Mateless.cs on ../positions.tsv, ../games.tsv and ../perft.tsv:  dotnet run -c Release -- [the folder of the three files]
using System;
using System.IO;
using System.Linq;
using static Mateless;

string folder = args.Length > 0 ? args[0] : "..";
int wrong = 0;

// One answer against the file's.
void Check(string fen, string what, string expected, object got)
{
    if (expected == got.ToString()) return;
    if (++wrong <= 10) Console.WriteLine($"wrong: {fen}: {what}: expected {expected}, got {got}");
}

// The lines of a file that are not comments, cut at their tabs.
string[][] Lines(string name) => File.ReadLines(Path.Combine(folder, name))
    .Where(line => line.Length > 0 && !line.StartsWith('#')).Select(line => line.Split('\t')).ToArray();

// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
string ReadAs(Position p)
{
    string rooks = string.Concat(p.CastlingRook.Where((_, i) => (p.Castling >> i & 1) != 0)
        .Select(sq => ((char)((sq < 8 ? 'A' : 'a') + sq % 8)).ToString()));
    string ep = p.EnPassant == NO_SQUARE ? "-" : $"{(char)('a' + p.EnPassant % 8)}{p.EnPassant / 8 + 1}";
    return $"{(rooks == "" ? "-" : rooks)} {ep} {p.Halfmove}";
}

string ProofAs(Proof proof) => proof.Proven != (proof.Reason <= RULES)
    ? "proven and reason disagree" : $"{REASON_NAMES[proof.Reason]} {proof.Moves}";

int Square(string m, int i) => m[i] - 'a' + 8 * (m[i + 1] - '1');
int Promotion(string m) => m.Length < 5 ? 0 : m[4] switch { 'q' => QUEEN, 'r' => ROOK, 'b' => BISHOP, _ => KNIGHT };

Search search = NewSearch();

string[][] positions = Lines("positions.tsv");
foreach (string[] f in positions)
{
    Position p;
    try
    {
        p = ReadFen(f[0], f[1].StartsWith("strict"));
    }
    catch (FormatException error)
    {
        Check(f[0], "read", f[2], error.Message);
        continue;
    }
    Check(f[0], "read", f[2], ReadAs(p));
    if (f.Length < 5) continue;
@FULL@    // "loose 150": asked under the 75-move rule
    int moveRule = f[1].Contains(' ') ? int.Parse(f[1].Split(' ')[1]) : 0;
@END@    Check(f[0], "White", f[3], ProofAs(CannotBeMated(search, p, true@RULE@)));
    Check(f[0], "Black", f[4], ProofAs(CannotBeMated(search, p, false@RULE@)));
}

string[][] games = Lines("games.tsv");
foreach (string[] f in games)
{
    Game g = NewGame(ReadFen(f[0], strict: true), fiftyMoves: f[1].StartsWith("50"), threefold: f[1].EndsWith('3'));
    if (GamePlay(g, 0, 0, 0)) Check(f[0], "a1a1", "refused", "played");
    string reps = $"{g.Repetitions}", claims = GameCanClaim(g) ? "1" : "0";
    foreach (string m in f[2] == "-" ? Array.Empty<string>() : f[2].Split(' '))
    {
        if (!GamePlay(g, Square(m, 0), Square(m, 2), Promotion(m))) { Check(f[0], "move", m, "not legal"); break; }
        reps += g.Repetitions;
        claims += GameCanClaim(g) ? "1" : "0";
    }
    var moves = new int[MAX_MOVES];
    if (g.Result != ONGOING && LegalMoves(g.Position, moves) > 0 && GamePlay(g, moves[0] & 63, moves[0] >> 6 & 63, 0)) Check(f[0], "a move after the end", "refused", "played");
    Check(f[0], "repetitions", f[3], reps);
    Check(f[0], "claims", f[4], claims);
    Check(f[0], "result", f[5], RESULT_NAMES[g.Result]);
    Check(f[0], "White down at", f[6], g.WhiteDownAt);
    Check(f[0], "Black down at", f[7], g.BlackDownAt);
    Check(f[0], "White's flag falls", f[8], RESULT_NAMES[GameVerdict(g, true, false)]);
    Check(f[0], "Black resigns", f[9], RESULT_NAMES[GameVerdict(g, false, true)]);
}

string[][] perfts = Lines("perft.tsv");
foreach (string[] f in perfts) Check(f[0], "perft", f[2], Perft(ReadFen(f[0], strict: false), int.Parse(f[1])));

Console.WriteLine($"csharp: {positions.Length} positions, {games.Length} games, {perfts.Length} perfts, {wrong} wrong");
return wrong > 0 ? 1 : 0;
