<?php
// Tests arbiter.php on ../positions.tsv, ../games.tsv and ../perft.tsv:  php test.php [the folder of the three files]
declare(strict_types=1);

use Mateless\Arbiter\{Game, Move, Position, Proof};
use function Mateless\Arbiter\{cannotBeMated, legalMoves, perft, readFen};

require __DIR__ . '/arbiter.php';

$folder = $argv[1] ?? '..';
$wrong = 0;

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
    foreach ($p->rooks as $i => $sq) if ($sq !== null) $rooks .= ($i < 2 ? 'ABCDEFGH' : 'abcdefgh')[$sq % 8];
    $ep = $p->enPassant === null ? '-' : 'abcdefgh'[$p->enPassant % 8] . (intdiv($p->enPassant, 8) + 1);
    return ($rooks === '' ? '-' : $rooks) . " $ep $p->halfmove";
}

function proofAs(Proof $proof): string
{
    if ($proof->proven === in_array($proof->reason, ['mate', 'horizon', 'budget'], true)) return 'proven and reason disagree';
    return "$proof->reason $proof->nodes";
}

function readMove(string $m): Move
{
    $square = fn(int $i): int => ord($m[$i]) - ord('a') + 8 * ((int) $m[$i + 1] - 1);
    return new Move($square(0), $square(2), $m[4] ?? null);
}

$positions = lines("$folder/positions.tsv");
foreach ($positions as $f) {
    try {
        $p = readFen($f[0], str_starts_with($f[1], 'strict'));
    } catch (InvalidArgumentException $error) {
        check($f[0], 'read', $f[2], $error->getMessage());
        continue;
    }
    check($f[0], 'read', $f[2], readAs($p));
    $moveRule = (int) (explode(' ', $f[1])[1] ?? 0);   // 'loose 150': asked under the 75-move rule
    check($f[0], 'White', $f[3] ?? '', proofAs(cannotBeMated($p, true, $moveRule)));
    check($f[0], 'Black', $f[4] ?? '', proofAs(cannotBeMated($p, false, $moveRule)));
}

$games = lines("$folder/games.tsv");
foreach ($games as [$fen, $rules, $moves, $reps, $claims, $result, $whiteDown, $blackDown, $onTime, $resigned]) {
    $g = new Game(readFen($fen), fiftyMoves: str_starts_with($rules, '50'), threefold: str_ends_with($rules, '3'));
    if ($g->play(new Move(0, 0))) check($fen, 'a1a1', 'refused', 'played');
    $gotReps = (string) $g->repetitions;
    $gotClaims = $g->canClaim() ? '1' : '0';
    foreach ($moves === '-' ? [] : explode(' ', $moves) as $m) {
        if (!$g->play(readMove($m))) { check($fen, 'move', $m, 'not legal'); break; }
        $gotReps .= $g->repetitions;
        $gotClaims .= $g->canClaim() ? '1' : '0';
    }
    $next = legalMoves($g->position)->current();
    if ($g->result !== 'ongoing' && $next && $g->play($next)) check($fen, 'a move after the end', 'refused', 'played');
    check($fen, 'repetitions', $reps, $gotReps);
    check($fen, 'claims', $claims, $gotClaims);
    check($fen, 'result', $result, $g->result);
    check($fen, 'White down at', $whiteDown, $g->whiteDownAt ?? -1);
    check($fen, 'Black down at', $blackDown, $g->blackDownAt ?? -1);
    check($fen, "White's flag falls", $onTime, $g->verdict(true));
    check($fen, 'Black resigns', $resigned, $g->verdict(false, resigns: true));
}

$perfts = lines("$folder/perft.tsv");
foreach ($perfts as [$fen, $depth, $count]) check($fen, 'perft', $count, perft(readFen($fen, strict: false), (int) $depth));

echo 'php: ', count($positions), ' positions, ', count($games), ' games, ', count($perfts), " perfts, $wrong wrong\n";
exit($wrong ? 1 : 0);
