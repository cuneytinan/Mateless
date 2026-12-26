<?php
/**
 * Mateless's arbiter, full version, in its simplest form.
 *
 * Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
 * resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
 * when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
 * answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
 *
 *   1. the material test   the other side has too little material to mate at all;
 *   2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
 *                          side runs into a stalemate whatever is played (lock.php);
 *   3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
 *                          played in all, in a stalemate or in a position that a rung above proves.
 *   When the search ends without having met a mate:
 *   4. the stuck mater     whatever the side plays, the other side has no legal move;
 *   5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
 *   6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
 *                          can come before it does (clock.php).
 *
 * Sound, not complete: what it proves is certain. What it does not prove stays open: the search
 * met a mate (then the side can be mated), or it reached its last ply or its budget (then the
 * answer is unknown, and the side's opponent is taken to be able to mate).
 *
 * A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
 * since every later position is reached from this one by legal moves. The game also counts
 * repetitions and ends at the move rule and the repetition rule.
 *
 * Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
 * kept from one search to the next. This version leaves all of that out. The answers are the same,
 * and so are the numbers of moves the searches play.
 *
 * Squares: a1 = 0, b1 = 1, ..., h8 = 63.
 */

declare(strict_types=1);

namespace Mateless\Arbiter;

use InvalidArgumentException;
use Mateless\Lock\Full;

require_once __DIR__ . '/clock.php';
require_once __DIR__ . '/lock.php';

final class Position
{
    public function __construct(
        public readonly string $board,        // the FEN letter of the man on each square, '.' when empty
        public readonly bool $whiteToMove,
        public readonly array $rooks,         // the rooks that may still castle: White's king side and queen side, then Black's
        public readonly ?int $enPassant,      // the en passant square, only while a legal capture onto it exists
        public readonly int $halfmove,        // plies since the last capture or pawn move
    ) {}

    /** Two positions are the same when their keys are: the halfmove clock does not count. */
    public function key(): string
    {
        return json_encode([$this->board, $this->whiteToMove, $this->rooks, $this->enPassant]);
    }
}

final class Move
{
    public function __construct(
        public readonly int $from,
        public readonly int $to,              // castling is the king's move onto its own rook
        public readonly ?string $promotion = null,   // 'q', 'r', 'b' or 'n'
    ) {}
}

final class Proof
{
    public function __construct(
        public readonly bool $proven,         // the side can never be mated
        public readonly string $reason,       // proven by 'material', 'lock', 'domino', 'stuck', 'deep' or 'rules'; not
                                              // proven because the search met a 'mate', its last ply ('horizon'), or
                                              // ran out of nodes ('budget')
        public readonly int $nodes,           // the moves the searches played
    ) {}
}

const DOMINO_PLIES = 3;
const DOMINO_NODES = 10;
const DEEP_PLIES = 9;
const DEEP_NODES = 5000;
const RULE_PLIES = 40;   // the move rule is asked about from so many plies before it on
const RULE_NODES = 200000;

const KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
const ROOK_STEPS = [[1, 0], [0, 1], [-1, 0], [0, -1]];
const BISHOP_STEPS = [[1, 1], [-1, 1], [-1, -1], [1, -1]];
const KING_STEPS = [...ROOK_STEPS, ...BISHOP_STEPS];
/** The steps of each piece; a rook, a bishop and a queen repeat theirs. */
const STEPS = ['n' => KNIGHT_STEPS, 'k' => KING_STEPS, 'q' => KING_STEPS, 'r' => ROOK_STEPS, 'b' => BISHOP_STEPS];

// ---- The board ----

function manOf(string $kind, bool $white): string { return $white ? strtoupper($kind) : $kind; }   // White's 'n' is 'N'
function isOwn(string $man, bool $white): bool { return $white ? $man >= 'A' && $man <= 'Z' : $man >= 'a' && $man <= 'z'; }

/** The man on a file and rank: '.' when the square is empty, ' ' off the board. */
function at(string $board, int $file, int $rank): string
{
    return $file >= 0 && $file < 8 && $rank >= 0 && $rank < 8 ? $board[8 * $rank + $file] : ' ';
}

/** The men on dark squares only; a1 is dark. */
function countOnDark(string $board, string $man): int
{
    $n = 0;
    for ($sq = 0; $sq < 64; $sq++) if ($board[$sq] === $man && ($sq % 8 + intdiv($sq, 8)) % 2 === 0) $n++;
    return $n;
}

/** Does a man of White ($byWhite = true) or Black attack the square? */
function attacked(string $board, int $sq, bool $byWhite): bool
{
    $file = $sq % 8;
    $rank = intdiv($sq, 8);
    $behind = $byWhite ? $rank - 1 : $rank + 1;   // a white pawn attacks from one rank below
    [$pawn, $knight, $king, $queen] = $byWhite ? ['P', 'N', 'K', 'Q'] : ['p', 'n', 'k', 'q'];
    if (at($board, $file - 1, $behind) === $pawn || at($board, $file + 1, $behind) === $pawn) return true;
    foreach (KNIGHT_STEPS as [$df, $dr]) if (at($board, $file + $df, $rank + $dr) === $knight) return true;
    foreach (KING_STEPS as [$df, $dr]) {
        $f = $file + $df;
        $r = $rank + $dr;
        if (at($board, $f, $r) === $king) return true;
        while (at($board, $f, $r) === '.') { $f += $df; $r += $dr; }
        $man = at($board, $f, $r);
        if ($man === $queen || $man === manOf($df && $dr ? 'b' : 'r', $byWhite)) return true;
    }
    return false;
}

function inCheck(string $board, bool $white): bool { return attacked($board, strpos($board, manOf('k', $white)), !$white); }

// ---- Moves ----

/** The squares the man on $from may move to, before asking whether its king is then in check, from
 * a1 to h8. */
function targets(Position $p, int $from): array
{
    $board = $p->board;
    $white = $p->whiteToMove;
    $file = $from % 8;
    $rank = intdiv($from, 8);
    $kind = strtolower($board[$from]);
    $squares = [];
    if ($kind === 'p') {
        $up = $white ? 1 : -1;
        if (at($board, $file, $rank + $up) === '.') {
            $squares[] = $from + 8 * $up;
            if ($rank === ($white ? 1 : 6) && at($board, $file, $rank + 2 * $up) === '.') $squares[] = $from + 16 * $up;
        }
        foreach ([-1, 1] as $df) {
            $man = at($board, $file + $df, $rank + $up);
            $to = $from + 8 * $up + $df;
            if (isOwn($man, !$white) || ($man === '.' && $to === $p->enPassant)) $squares[] = $to;
        }
    } else {
        foreach (STEPS[$kind] as [$df, $dr]) {
            $f = $file + $df;
            $r = $rank + $dr;
            if ($kind !== 'n' && $kind !== 'k')
                while (at($board, $f, $r) === '.') { $squares[] = 8 * $r + $f; $f += $df; $r += $dr; }
            $man = at($board, $f, $r);
            if ($man === '.' || isOwn($man, !$white)) $squares[] = 8 * $r + $f;
        }
        if ($kind === 'k')
            foreach (array_slice($p->rooks, $white ? 0 : 2, 2) as $rook) if ($rook !== null) $squares[] = $rook;
    }
    sort($squares);
    return $squares;
}

function isCastling(Position $p, Move $m): bool
{
    return strtolower($p->board[$m->from]) === 'k' && isOwn($p->board[$m->to], $p->whiteToMove);
}

/** The board after a move. */
function moveMen(Position $p, Move $m): string
{
    $board = $p->board;
    $man = $board[$m->from];
    $first = $m->from - $m->from % 8;
    if (isCastling($p, $m)) {
        $rook = $board[$m->to];
        $kingSide = $m->to > $m->from;
        $board[$m->from] = $board[$m->to] = '.';
        $board[$first + ($kingSide ? 6 : 2)] = $man;
        $board[$first + ($kingSide ? 5 : 3)] = $rook;
        return $board;
    }
    if (strtolower($man) === 'p' && $m->from % 8 !== $m->to % 8 && $board[$m->to] === '.')
        $board[$first + $m->to % 8] = '.';   // the pawn taken en passant
    $board[$m->from] = '.';
    $board[$m->to] = $m->promotion !== null ? manOf($m->promotion, $p->whiteToMove) : $man;
    return $board;
}

/** May the king castle with the rook on $rook? Between the squares the two leave and reach nothing
 * else may stand, and the king may not start, pass or land on an attacked square. */
function mayCastle(Position $p, int $king, int $rook): bool
{
    $first = $king - $king % 8;
    $kingTo = $first + ($rook > $king ? 6 : 2);
    $rookTo = $first + ($rook > $king ? 5 : 3);
    for ($sq = $first; $sq < $first + 8; $sq++) {
        $kingPath = $sq >= min($king, $kingTo) && $sq <= max($king, $kingTo);
        $rookPath = $sq >= min($rook, $rookTo) && $sq <= max($rook, $rookTo);
        if (($kingPath || $rookPath) && $p->board[$sq] !== '.' && $sq !== $king && $sq !== $rook) return false;
        if ($kingPath && attacked($p->board, $sq, !$p->whiteToMove)) return false;
    }
    return true;
}

function isLegal(Position $p, Move $m): bool
{
    if (isCastling($p, $m) && !mayCastle($p, $m->from, $m->to)) return false;
    return !inCheck(moveMen($p, $m), $p->whiteToMove);
}

/** The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. They
 * are found one by one, as they are asked for.
 * @return \Generator<Move> */
function legalMoves(Position $p): \Generator
{
    for ($from = 0; $from < 64; $from++) {
        if (!isOwn($p->board[$from], $p->whiteToMove)) continue;
        foreach (targets($p, $from) as $to) {
            $m = new Move($from, $to);
            if (!isLegal($p, $m)) continue;
            if (strtolower($p->board[$from]) === 'p' && ($to < 8 || $to >= 56))
                foreach (['q', 'r', 'b', 'n'] as $promotion) yield new Move($from, $to, $promotion);
            else
                yield $m;
        }
    }
}

function hasLegalMove(Position $p): bool { return legalMoves($p)->valid(); }

/** Can the side to move legally capture onto the en passant square? */
function canCaptureEnPassant(Position $p, int $square): bool
{
    $file = $square % 8;
    $rank = $p->whiteToMove ? 4 : 3;   // the rank its pawns capture from
    foreach ([-1, 1] as $df)
        if (at($p->board, $file + $df, $rank) === manOf('p', $p->whiteToMove)
            && isLegal($p, new Move(8 * $rank + $file + $df, $square))) return true;
    return false;
}

/** The position after a legal move. */
function afterMove(Position $p, Move $m): Position
{
    $kind = strtolower($p->board[$m->from]);
    $capture = $p->board[$m->to] !== '.' && !isCastling($p, $m);
    // A castling right goes when its king moves, or its rook moves or is taken.
    $rooks = $p->rooks;
    foreach ($rooks as $i => $rook) {
        $kingMoved = $kind === 'k' && ($i < 2) === $p->whiteToMove;
        if ($kingMoved || $rook === $m->from || $rook === $m->to) $rooks[$i] = null;
    }
    $halfmove = $kind === 'p' || $capture ? 0 : $p->halfmove + 1;
    $q = new Position(moveMen($p, $m), !$p->whiteToMove, $rooks, null, $halfmove);
    $passed = intdiv($m->from + $m->to, 2);
    if ($kind === 'p' && abs($m->to - $m->from) === 16 && canCaptureEnPassant($q, $passed))
        return new Position($q->board, $q->whiteToMove, $rooks, $passed, 0);
    return $q;
}

/** The number of lines of $depth legal moves. */
function perft(Position $p, int $depth): int
{
    if ($depth === 0) return 1;
    $total = 0;
    foreach (legalMoves($p) as $m) $total += $depth === 1 ? 1 : perft(afterMove($p, $m), $depth - 1);
    return $total;
}

// ---- Reading a FEN ----

/** A field that must be a number or "-": its value (at most 9999), 0 for "-". */
function number(string $field): int
{
    if ($field === '-') return 0;
    if (!ctype_digit($field)) throw new InvalidArgumentException('syntax');
    $digits = ltrim($field, '0');
    return strlen($digits) > 4 ? 9999 : (int) $digits;
}

/** The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
 * rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
 * stands on another file than the rights before it have given: both colours start alike. */
function readCastling(string $field, string $board): array
{
    $rooks = [null, null, null, null];
    $kingFile = null;
    $rookFiles = [null, null];   // king side, queen side
    foreach (str_split(str_replace('-', '', $field)) as $c) {
        if ($c === '') continue;
        $white = isOwn($c, true);
        $letter = strtolower($c);
        $first = $white ? 0 : 56;
        $row = substr($board, $first, 8);
        $rook = manOf('r', $white);
        $king = strpos($row, manOf('k', $white));
        if ($king === false) continue;
        $file = match ($letter) {
            'k' => strrpos($row, $rook),
            'q' => strpos($row, $rook),
            default => ord($letter) - ord('a'),
        };
        if ($file === false || $row[$file] !== $rook) continue;
        if (($letter === 'k' && $file < $king) || ($letter === 'q' && $file > $king)) continue;
        $side = $file > $king ? 0 : 1;
        if ($kingFile !== null && $kingFile !== $king) continue;
        if ($rookFiles[$side] !== null && $rookFiles[$side] !== $file) continue;
        $kingFile = $king;
        $rookFiles[$side] = $file;
        $rooks[($white ? 0 : 2) + $side] = $first + $file;
    }
    return $rooks;
}

function countMen(string $board, bool $white): int
{
    return strlen(preg_replace($white ? '/[^A-Z]/' : '/[^a-z]/', '', $board));
}

/** Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
 * missing pawns could have become (a bishop never changes colour); or pawns off their files by more
 * captures than the other side has lost men. Null when there is nothing of the kind. */
function materialProblem(string $board): ?string
{
    foreach ([true, false] as $white) {
        $pawns = substr_count($board, manOf('p', $white));
        $dark = countOnDark($board, manOf('b', $white));
        $light = substr_count($board, manOf('b', $white)) - $dark;
        $beyond = [
            substr_count($board, manOf('q', $white)) - 1, substr_count($board, manOf('r', $white)) - 2,
            substr_count($board, manOf('n', $white)) - 2, $dark - 1, $light - 1,
        ];
        if ($pawns > 8) return 'pawns';
        if (countMen($board, $white) > 16) return 'pieces';
        if (array_sum(array_filter($beyond, fn($n) => $n > 0)) > 8 - $pawns) return 'promo';
    }
    foreach ([true, false] as $white) {
        // $fewest[$j]: the fewest file changes that bring the pawns so far, taken from the a-file to
        // the h-file, from the first $j starting files, one pawn from each.
        $fewest = array_fill(0, 9, 0);
        for ($file = 0; $file < 8; $file++)
            for ($rank = 1; $rank < 7; $rank++) {
                if (at($board, $file, $rank) !== manOf('p', $white)) continue;
                $next = [99];
                for ($j = 1; $j <= 8; $j++)
                    $next[$j] = min($next[$j - 1], $fewest[$j - 1] + abs($file - ($j - 1)));
                $fewest = $next;
            }
        if ($fewest[8] > 16 - countMen($board, !$white)) return 'captures';
    }
    return null;
}

/** With these men put on the board, is the king of White ($white = true) or Black out of check? */
function safeWith(string $board, bool $white, array $puts): bool
{
    foreach ($puts as [$square, $man]) $board[$square] = $man;
    return !inCheck($board, $white);
}

/** Did the check on the side to move come from a last move? True when some move of the other side,
 * the mover, made back, leaves the king out of check. With $enPassant (a square), only the two-square
 * advance it records; with $quiet, only moves that leave the halfmove clock running. */
function checkExplained(Position $p, ?int $enPassant = null, bool $quiet = false): bool
{
    $b = $p->board;
    $white = $p->whiteToMove;
    $mover = !$white;
    $pawn = manOf('p', $mover);
    $up = $mover ? 8 : -8;   // the way the mover's pawns go
    $safe = fn(array ...$puts): bool => safeWith($b, $white, $puts);
    if ($enPassant !== null) return $safe([$enPassant - $up, $pawn], [$enPassant + $up, '.']);
    $men = countMen($b, $white);
    // What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    // passant, and a pawn that promoted: each only if a man or a pawn is missing.
    $taken = $men < 16 && !$quiet ? manOf('n', $white) : '.';
    $passant = $men < 16 && substr_count($b, manOf('p', $white)) < 8;
    $promoted = substr_count($b, $pawn) < 8;
    for ($to = 0; $to < 64; $to++) {
        $man = $b[$to];
        $kind = strtolower($man);
        if (!isOwn($man, $mover)) continue;
        $file = $to % 8;
        $rank = intdiv($to, 8);
        $behind = $to - $up;
        $height = $mover ? $rank : 7 - $rank;   // the rank, counted from the mover's side
        $promotion = $promoted && $kind !== 'k' && $height === 7;
        if (!$quiet && ($kind === 'p' ? $height >= 2 : $promotion)) {
            // a pawn's advance, or its capture (promoting on the last rank)
            if ($b[$behind] === '.' && $safe([$behind, $pawn], [$to, '.'])) return true;
            if ($kind === 'p' && $height === 3 && $b[$behind] === '.' && $b[$behind - $up] === '.'
                && $safe([$behind - $up, $pawn], [$to, '.'])) return true;
            foreach ([-1, 1] as $df) {
                if (at($b, $file + $df, intdiv($behind, 8)) !== '.') continue;
                if ($taken !== '.' && $safe([$behind + $df, $pawn], [$to, $taken])) return true;
                if ($kind === 'p' && $passant && $height === 5 && $b[$behind] === '.'
                    && $safe([$behind + $df, $pawn], [$to, '.'], [$behind, manOf('p', $white)])) return true;
            }
        }
        if ($kind === 'p') continue;
        foreach (STEPS[$kind] as [$df, $dr])   // a piece's move
            for ($f = $file + $df, $r = $rank + $dr; at($b, $f, $r) === '.'; $f += $df, $r += $dr) {
                if ($safe([8 * $r + $f, $man], [$to, $taken])) return true;
                if ($kind === 'n' || $kind === 'k') break;
            }
        if ($kind === 'k' && $height === 0 && ($file === 2 || $file === 6)) {   // castling, from any files
            $rook = $file === 6 ? $to - 1 : $to + 1;
            $first = 8 * $rank;
            if ($b[$rook] !== manOf('r', $mover)) continue;
            $free = fn(int $sq): bool => $b[$sq] === '.' || $sq === $to || $sq === $rook;
            for ($kf = 1; $kf <= 6; $kf++)
                for ($rf = 0; $rf <= 7; $rf++) {
                    if ($file === 6 ? $rf <= $kf : $rf >= $kf) continue;
                    if (!$free($first + $kf) || !$free($first + $rf)) continue;
                    if ($safe([$to, '.'], [$rook, '.'], [$first + $kf, $man], [$first + $rf, $b[$rook]])) return true;
                }
        }
    }
    return false;
}

/** Reads a FEN. Throws an InvalidArgumentException whose message says why it is refused: syntax, kings,
 * pawnrank, oppcheck, pawns, pieces, promo, captures or checks (the last five only when $strict). */
function readFen(string $fen, bool $strict = true): Position
{
    $refuse = fn(string $why) => throw new InvalidArgumentException($why);
    // the fields; those after the side to move may be missing
    $fields = preg_split('/\s+/', $fen, -1, PREG_SPLIT_NO_EMPTY);
    if (count($fields) < 2) $refuse('syntax');
    [$placement, $side, $castling, $ep, $clock, $moves] = array_pad($fields, 6, '-');

    // the board
    $rows = explode('/', $placement);
    if (count($rows) !== 8) $refuse('syntax');
    $board = '';
    foreach (array_reverse($rows) as $row) {
        if (!preg_match('/^[pnbrqkPNBRQK1-8]+$/D', $row)) $refuse('syntax');
        $squares = preg_replace_callback('/[1-8]/', fn($n) => str_repeat('.', (int) $n[0]), $row);
        if (strlen($squares) !== 8) $refuse('syntax');
        $board .= $squares;
    }

    // the other fields
    if ($side !== 'w' && $side !== 'b') $refuse('syntax');
    if (!preg_match('/^(-|[KQkqA-Ha-h]+)$/D', $castling)) $refuse('syntax');
    if (!preg_match('/^(-|[a-h][1-8])$/D', $ep)) $refuse('syntax');
    $halfmove = number($clock);
    number($moves);
    if (substr_count($board, 'K') !== 1 || substr_count($board, 'k') !== 1) $refuse('kings');
    if (stripos(substr($board, 0, 8) . substr($board, 56), 'p') !== false) $refuse('pawnrank');
    $white = $side === 'w';
    $rooks = readCastling($castling, $board);

    // The en passant square stands only behind a pawn that has just advanced two squares.
    $square = null;
    if ($ep !== '-' && $ep[1] === ($white ? '6' : '3') && $halfmove === 0) {
        $up = $white ? 8 : -8;
        $s = 8 * ((int) $ep[1] - 1) + ord($ep[0]) - ord('a');
        if ($board[$s] === '.' && $board[$s + $up] === '.' && $board[$s - $up] === manOf('p', !$white)) $square = $s;
    }

    $p = new Position($board, $white, $rooks, null, $halfmove);
    if (inCheck($board, !$white)) $refuse('oppcheck');
    if ($strict) {
        $problem = materialProblem($board);
        if ($problem !== null) $refuse($problem);
        if ($square !== null && !checkExplained($p, enPassant: $square)) $square = null;
        if ($square === null && inCheck($board, $white) && !($halfmove > 0 && checkExplained($p, quiet: true))) {
            if (!checkExplained($p)) $refuse('checks');
            $halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
        }
    }
    if ($square !== null && !canCaptureEnPassant($p, $square)) $square = null;
    return new Position($board, $white, $rooks, $square, $halfmove);
}

// ---- The static tests ----

/** 1. The material test: has the side that would mate too little material to mate at all? */
function materialTest(Position $p, bool $white): bool
{
    $mater = fn(string $kind): int => substr_count($p->board, manOf($kind, !$white));
    $own = fn(string $kind): int => substr_count($p->board, manOf($kind, $white));
    if ($mater('q') + $mater('r') > 0) return false;
    $knights = $mater('n');
    $bishops = $mater('b');
    if ($knights + $bishops === 0) return $mater('p') === 0;   // a king, or a king and pawns
    if ($mater('p') + $own('p') > 0) return false;
    if ($knights > 0)   // one knight: the king must have a bishop, a knight or a rook of its own in its way
        return $knights === 1 && $bishops === 0 && $own('n') + $own('b') + $own('r') === 0;
    // bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
    $dark = countOnDark($p->board, manOf('b', !$white));
    $ownDark = countOnDark($p->board, manOf('b', $white));
    if ($dark > 0 && $dark < $bishops) return false;
    return $own('n') === 0 && ($dark > 0 ? $own('b') - $ownDark : $ownDark) === 0;
}

/** 2. What the lock detector (lock.php) reads from this position. */
function piecesOf(Position $p): Full\Pieces
{
    $names = ['P' => 'whitePawns', 'p' => 'blackPawns', 'K' => 'whiteKing', 'k' => 'blackKing', 'B' => 'whiteBishops',
        'b' => 'blackBishops', 'N' => 'whiteKnights', 'n' => 'blackKnights', 'R' => 'whiteRooks', 'r' => 'blackRooks',
        'Q' => 'whiteQueens', 'q' => 'blackQueens'];
    $s = new Full\Pieces();
    for ($sq = 0; $sq < 64; $sq++) if ($p->board[$sq] !== '.') $s->{$names[$p->board[$sq]]} |= 1 << $sq;
    $s->whiteToMove = $p->whiteToMove;
    $s->enPassant = $p->enPassant !== null;
    $s->whiteCastles = $p->rooks[0] !== null || $p->rooks[1] !== null;
    $s->blackCastles = $p->rooks[2] !== null || $p->rooks[3] !== null;
    return $s;
}

/** Can the move from $p to $q have changed what the static tests say? A capture or a pawn move can, a
 * move while an en passant capture stood, and a step out of a pawn's check. While an en passant capture
 * stands they are not asked. */
function testsChange(Position $p, Position $q): bool
{
    if ($q->enPassant !== null) return false;
    $king = strpos($p->board, manOf('k', $p->whiteToMove));
    $ahead = intdiv($king, 8) + ($p->whiteToMove ? 1 : -1);
    $pawn = manOf('p', !$p->whiteToMove);
    $pawnCheck = at($p->board, $king % 8 - 1, $ahead) === $pawn || at($p->board, $king % 8 + 1, $ahead) === $pawn;
    return $q->halfmove === 0 || $p->enPassant !== null || $pawnCheck;
}

// ---- The searches ----

final class Search
{
    public int $nodes = 0;              // the moves played so far
    public string $reason = 'budget';   // why it fails, once it does
    private array $seen = [];           // the positions met: their keys, with their halfmove clocks

    public function __construct(
        private readonly bool $white,   // the side asked about
        private readonly int $budget,   // the moves it may play
        private readonly array $drawn = [],   // where the repetition rule ends the game: the keys of the positions, as keys
    ) {}

    private function fails(string $reason): bool
    {
        $this->reason = $reason;
        return false;
    }

    /** 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
     * from this position end without a mate, within $depth plies? $changed: can the static tests say
     * something new here? */
    public function domino(Position $p, int $depth, bool $changed = false): bool
    {
        $key = $p->key();
        if (isset($this->drawn[$key]) || isset($this->seen[$key])) return true;
        $this->seen[$key] = $p->halfmove;
        if ($changed && (materialTest($p, $this->white) || Full\locked(piecesOf($p), $this->white))) return true;
        if (!hasLegalMove($p))   // a mate of the side asked about; if not, a stalemate or a mate of the other side
            return !inCheck($p->board, $this->white) || $this->fails('mate');
        if ($depth === 0) return $this->fails('horizon');
        foreach (legalMoves($p) as $m) {
            if ($this->nodes === $this->budget) return $this->fails('budget');
            $this->nodes++;
            $q = afterMove($p, $m);
            if (!$this->domino($q, $depth - 1, testsChange($p, $q))) return false;
        }
        return true;
    }

    /** 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
     * move starts the clock again; what can follow that move the ladder says. Does every line from this
     * position end without a mate, and with every such move leading where no mate can follow? $clock: the
     * bound (clock.php), or null; $dead: the positions after such moves where none can. */
    public function outlasts(Position $p, int $moveRule, ?Clock $clock, array &$dead): bool
    {
        $key = $p->key();
        // met with as many plies left, or more
        if (isset($this->drawn[$key]) || ($this->seen[$key] ?? $moveRule) <= $p->halfmove) return true;
        $this->seen[$key] = $p->halfmove;
        if ($clock && !$clock->inTime($p->board, $p->whiteToMove, $moveRule - $p->halfmove)) return true;
        $after = array_map(fn($m) => afterMove($p, $m), iterator_to_array(legalMoves($p), false));
        usort($after, fn($a, $b) => ($a->halfmove > 0) <=> ($b->halfmove > 0));   // the captures and pawn moves first
        foreach ($after as $q) {
            if ($this->nodes >= $this->budget) return $this->fails('budget');
            $this->nodes++;
            if ($q->whiteToMove === $this->white && inCheck($q->board, $this->white) && !hasLegalMove($q)) return $this->fails('mate');
            if ($q->halfmove > 0) {
                if (!$this->outlasts($q, $moveRule, $clock, $dead)) return false;
            } elseif (!isset($dead[$q->key()])) {
                $proof = cannotBeMated($q, $this->white);
                $this->nodes += $proof->nodes;
                if (!$proof->proven) return $this->fails('horizon');
                $dead[$q->key()] = true;
            }
        }
        return true;
    }
}

/** 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none of
 * them a move after any move of the side asked about. Not asked while that side may castle, nor where
 * the game is over. */
function stuckMater(Position $p, bool $white): bool
{
    if ($p->whiteToMove !== $white || $p->rooks[$white ? 0 : 2] !== null || $p->rooks[$white ? 1 : 3] !== null) return false;
    if (preg_match($white ? '/[nbrq]/' : '/[NBRQ]/', $p->board)) return false;
    foreach (legalMoves($p) as $m) if (hasLegalMove(afterMove($p, $m))) return false;
    return true;
}

/** Can White ($white = true) or Black never be mated, whatever legal moves are played? $moveRule: the
 * plies without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not). */
function cannotBeMated(Position $p, bool $white, int $moveRule = 0): Proof
{
    return prove($p, $white, $moveRule, [], true);
}

/** The same in a game: $drawn are the positions where the repetition rule ends it, and $changed says
 * whether the static tests can say something new here. */
function prove(Position $p, bool $white, int $moveRule, array $drawn, bool $changed): Proof
{
    if ($changed && materialTest($p, $white)) return new Proof(true, 'material', 0);
    $pieces = piecesOf($p);
    if (($changed && Full\locked($pieces, $white)) || Full\stalematedFlagged($pieces, $white)) return new Proof(true, 'lock', 0);
    $first = $last = new Search($white, DOMINO_NODES);
    if ($first->domino($p, DOMINO_PLIES)) return new Proof(true, 'domino', $first->nodes);
    $nodes = $first->nodes;
    $proven = false;
    if ($first->reason !== 'mate') {
        if (stuckMater($p, $white)) return new Proof(true, 'stuck', $nodes);
        $last = new Search($white, DEEP_NODES);
        $proven = $last->domino($p, DEEP_PLIES);
        $nodes += $last->nodes;
        if ($proven) return new Proof(true, 'deep', $nodes);
    } elseif ($nodes === 0) {
        return new Proof(false, 'mate', 0);   // mated already
    }
    if ($moveRule > 0 && $p->halfmove + RULE_PLIES >= $moveRule) {
        $last = new Search($white, RULE_NODES, $drawn);
        $clock = $p->rooks === [null, null, null, null] ? new Clock($p->board, $white) : null;
        $dead = [];
        $proven = $p->halfmove >= $moveRule || $last->outlasts($p, $moveRule, $clock, $dead);
        $nodes += min($last->nodes, RULE_NODES);
    } elseif ($drawn) {
        $last = new Search($white, $first->reason === 'mate' ? DOMINO_NODES : DEEP_NODES, $drawn);
        $proven = $last->domino($p, DEEP_PLIES);
        $nodes += $last->nodes;
    }
    return new Proof($proven, $proven ? 'rules' : $last->reason, $nodes);
}

// ---- A game ----

/** A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
 * $fiftyMoves; and at fivefold repetition, or at threefold with $threefold. */
final class Game
{
    public string $result = 'ongoing';   // until the game ends
    public int $ply = 0;                 // plies played
    public int $repetitions = 1;         // how many times the position has occurred
    public ?int $whiteDownAt = null;     // the ply at which each side was proven unable to mate
    public ?int $blackDownAt = null;
    private array $history;              // the keys of the positions since the last capture or pawn move

    public function __construct(
        public Position $position,
        private readonly bool $fiftyMoves = false,
        private readonly bool $threefold = false,
    ) {
        $this->history = [$position->key()];
        $this->judge(true);
    }

    /** Plays a move and brings the result up to date; false when it is not legal or the game is over. */
    public function play(Move $move): bool
    {
        if ($this->result !== 'ongoing' || !in_array($move, iterator_to_array(legalMoves($this->position), false))) return false;
        $before = $this->position;
        $this->position = afterMove($before, $move);
        $this->ply++;
        // A position before a capture or a pawn move can never come back.
        if ($this->position->halfmove === 0) $this->history = [];
        $key = $this->position->key();
        $this->history[] = $key;
        $this->repetitions = count(array_keys($this->history, $key, true));
        $this->judge(testsChange($before, $this->position));
        return true;
    }

    /** How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
     * a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
     * the game. $changed: can the static tests say something new? */
    private function judge(bool $changed): void
    {
        $p = $this->position;
        if (!hasLegalMove($p)) {
            if (!inCheck($p->board, $p->whiteToMove)) $this->result = 'stalemate';
            else $this->result = $p->whiteToMove ? 'black checkmates' : 'white checkmates';
            return;
        }
        $moveRule = $this->fiftyMoves ? 100 : 150;
        $repetition = $this->threefold ? 3 : 5;
        // the positions before this one that need to occur only once more
        $drawn = array_filter(array_count_values(array_slice($this->history, 0, -1)), fn($times) => $times >= $repetition - 1);
        if ($this->whiteDownAt === null && prove($p, false, $moveRule, $drawn, $changed)->proven) $this->whiteDownAt = $this->ply;
        if ($this->blackDownAt === null && prove($p, true, $moveRule, $drawn, $changed)->proven) $this->blackDownAt = $this->ply;
        if ($p->halfmove >= $moveRule) $this->result = $this->fiftyMoves ? '50-move rule' : '75-move rule';
        elseif ($this->repetitions >= $repetition) $this->result = $this->threefold ? 'threefold repetition' : 'fivefold repetition';
        elseif ($this->whiteDownAt !== null && $this->blackDownAt !== null) $this->result = 'dead position';
    }

    /** May the player to move claim a draw (the 50-move rule or threefold repetition)? */
    public function canClaim(): bool
    {
        return $this->result === 'ongoing' && ($this->position->halfmove >= 100 || $this->repetitions >= 3);
    }

    /** The result if the flag of White ($white = true) or Black falls now, or that side resigns. */
    public function verdict(bool $white, bool $resigns = false): string
    {
        if ($this->result !== 'ongoing') return $this->result;
        $draw = ($white ? $this->blackDownAt : $this->whiteDownAt) !== null;   // the opponent can never mate
        if ($draw) return $resigns ? 'draw on resignation' : 'draw on time';
        return ($white ? 'black wins ' : 'white wins ') . ($resigns ? 'by resignation' : 'on time');
    }
}
