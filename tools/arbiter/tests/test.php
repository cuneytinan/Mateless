<?php
// Tests mateless.php on ../positions.tsv, ../games.tsv and ../perft.tsv:  php test.php [the folder of the three files]
declare(strict_types=1);

use Mateless\{Game, Mateless, Position, Proof, Search};

require __DIR__ . '/mateless.php';

$folder = $argv[1] ?? '..';
$wrong = 0;
$search = new Search();

/** One answer against the file's. */
function check(string $fen, string $what, string $expected, string|int $got): void
{
    global $wrong;
    if ($expected === (string) $got) return;
    if (++$wrong <= 10) echo "wrong: $fen: $what: expected $expected, got $got\n";
}

/** The lines of a file that are not comments, cut at their tabs. */
function lines(string $path): array
{
    $lines = array_filter(file($path, FILE_IGNORE_NEW_LINES), fn($line) => $line !== '' && $line[0] !== '#');
    return array_map(fn($line) => explode("\t", $line), $lines);
}

/** What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. */
function readAs(Position $p): string
{
    $rooks = '';
    foreach ($p->castlingRook as $i => $sq) if (($p->castling >> $i & 1) !== 0) $rooks .= ($i < 2 ? 'ABCDEFGH' : 'abcdefgh')[$sq % 8];
    $ep = $p->enPassant < 0 ? '-' : 'abcdefgh'[$p->enPassant % 8] . (intdiv($p->enPassant, 8) + 1);
    return ($rooks === '' ? '-' : $rooks) . " $ep $p->halfmove";
}

function proofAs(Proof $proof): string
{
    if ($proof->proven !== ($proof->reason <= Mateless::RULES)) return 'proven and reason disagree';
    return Mateless::REASON_NAMES[$proof->reason] . " $proof->moves";
}

/** Plays the move the file writes as e2e4 or e7e8q. */
function play(Game $g, string $m): bool
{
    $square = fn(int $i): int => ord($m[$i]) - ord('a') + 8 * ((int) $m[$i + 1] - 1);
    $kinds = ['' => 0, 'q' => Mateless::QUEEN, 'r' => Mateless::ROOK, 'b' => Mateless::BISHOP, 'n' => Mateless::KNIGHT];
    return Mateless::gamePlay($g, $square(0), $square(2), $kinds[$m[4] ?? '']);
}

$positions = lines("$folder/positions.tsv");
foreach ($positions as $f) {
    try {
        $p = Mateless::readFen($f[0], str_starts_with($f[1], 'strict'));
    } catch (InvalidArgumentException $error) {
        check($f[0], 'read', $f[2], $error->getMessage());
        continue;
    }
    check($f[0], 'read', $f[2], readAs($p));
@FULL@    $moveRule = (int) (explode(' ', $f[1])[1] ?? 0);   // 'loose 150': asked under the 75-move rule
@END@    check($f[0], 'White', $f[3] ?? '', proofAs(Mateless::cannotBeMated($search, $p, true@RULE@)));
    check($f[0], 'Black', $f[4] ?? '', proofAs(Mateless::cannotBeMated($search, $p, false@RULE@)));
}

$games = lines("$folder/games.tsv");
foreach ($games as [$fen, $rules, $moves, $reps, $claims, $result, $whiteDown, $blackDown, $onTime, $resigned]) {
    $g = Mateless::newGame(Mateless::readFen($fen), fiftyMoves: str_starts_with($rules, '50'), threefold: str_ends_with($rules, '3'));
    if (Mateless::gamePlay($g, 0, 0, 0)) check($fen, 'a1a1', 'refused', 'played');
    $gotReps = (string) $g->repetitions;
    $gotClaims = Mateless::gameCanClaim($g) ? '1' : '0';
    foreach ($moves === '-' ? [] : explode(' ', $moves) as $m) {
        if (!play($g, $m)) { check($fen, 'move', $m, 'not legal'); break; }
        $gotReps .= $g->repetitions;
        $gotClaims .= Mateless::gameCanClaim($g) ? '1' : '0';
    }
    $left = [];
    if ($g->result !== Mateless::ONGOING && Mateless::legalMoves($g->position, $left) > 0 && Mateless::gamePlay($g, $left[0] & 63, $left[0] >> 6 & 63, 0)) check($fen, 'a move after the end', 'refused', 'played');
    check($fen, 'repetitions', $reps, $gotReps);
    check($fen, 'claims', $claims, $gotClaims);
    check($fen, 'result', $result, Mateless::RESULT_NAMES[$g->result]);
    check($fen, 'White down at', $whiteDown, $g->whiteDownAt);
    check($fen, 'Black down at', $blackDown, $g->blackDownAt);
    check($fen, "White's flag falls", $onTime, Mateless::RESULT_NAMES[Mateless::gameVerdict($g, true, false)]);
    check($fen, 'Black resigns', $resigned, Mateless::RESULT_NAMES[Mateless::gameVerdict($g, false, true)]);
}

$perfts = lines("$folder/perft.tsv");
foreach ($perfts as [$fen, $depth, $count]) check($fen, 'perft', $count, Mateless::perft(Mateless::readFen($fen, strict: false), (int) $depth));

echo 'php: ', count($positions), ' positions, ', count($games), ' games, ', count($perfts), " perfts, $wrong wrong\n";
exit($wrong ? 1 : 0);
