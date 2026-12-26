<?php
/**
 * Mateless's clock bound, in its simplest form.
 *
 * Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
 * Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
 * how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
 * first, and the search (arbiter.php) need not look at that position's moves.
 *
 * The answer is a lower bound: it never says "too late" of something that can come in time. Every
 * man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
 *
 *   a mate       on some square the king can walk to, one man checks it and the men of the other side
 *                together cover every flight the pawns leave open, or a man of its own stands
 *                there. Each of them walks to the square it covers its share from.
 *   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
 *   a pawn move  at once, or once the man in front of the pawn has stepped aside.
 *
 * The two sides move in turns and either may wait, so the plies follow from the moves each side
 * needs.
 *
 * Squares: a1 = 0, b1 = 1, ..., h8 = 63.
 */

declare(strict_types=1);

namespace Mateless\Arbiter;

/** The clock bound for one side, on boards with these pawns and these men. */
final class Clock
{
    private const FAR = 99;         // the moves to a square a man never reaches
    private const EXACT_MEN = 4;    // with more men than this, the cover of a net is counted roughly

    private const KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
    private const ROOK_STEPS = [[1, 0], [0, 1], [-1, 0], [0, -1]];
    private const BISHOP_STEPS = [[1, 1], [-1, 1], [-1, -1], [1, -1]];
    private const KING_STEPS = [...self::ROOK_STEPS, ...self::BISHOP_STEPS];

    private string $pawns;                  // the board with nothing but its pawns
    private array $guarded = [[], []];      // the squares each side's pawns attack, as keys: Black's, then White's
    private string $counts = '';            // the men whose capture may leave a mate possible
    private array $attacks = [];            // what is worked out once, when asked
    private array $distances = [];
    private array $helps = [];

    /** The bound for the side asked about, White ($white = true) or Black. $board: 64 letters, a1 first,
     * '.' for an empty square. */
    public function __construct(string $board, private readonly bool $white)
    {
        $this->pawns = preg_replace('/[^Pp]/', '.', $board);
        for ($sq = 0; $sq < 64; $sq++) {
            if ($this->pawns[$sq] === '.') continue;
            $isWhite = $this->pawns[$sq] === 'P';
            foreach ([-1, 1] as $df) {
                $to = self::step($sq, $df, $isWhite ? 1 : -1);
                if ($to !== null) $this->guarded[(int) $isWhite][$to] = true;
            }
        }
        foreach (str_split('PNBRQpnbrq') as $man) {
            $at = strpos($board, $man);
            if ($at !== false && $this->leavesAMate(substr_replace($board, '', $at, 1))) $this->counts .= $man;
        }
    }

    /** A capture does not count when it leaves the other side a bare king, or one knight or bishop against
     * a bare king. $men: those left after it. */
    private function leavesAMate(string $men): bool
    {
        $left = strtr($men, ['.' => '', 'K' => '', 'k' => '']);
        $others = preg_replace($this->white ? '/[A-Z]/' : '/[a-z]/', '', $left);
        $light = in_array(strtolower($others), ['n', 'b'], true);
        return strlen($others) > 1 || (strlen($others) === 1 && !($light && strlen($left) === 1));
    }

    private static function isWhite(string $man): bool { return $man >= 'A' && $man <= 'Z'; }

    private static function isOwn(string $man, bool $white): bool
    {
        return $white ? self::isWhite($man) : $man >= 'a' && $man <= 'z';
    }

    /** The square a step away, or null off the board. */
    private static function step(int $sq, int $df, int $dr): ?int
    {
        $file = $sq % 8 + $df;
        $rank = intdiv($sq, 8) + $dr;
        return $file >= 0 && $file < 8 && $rank >= 0 && $rank < 8 ? 8 * $rank + $file : null;
    }

    /** The squares a man attacks, as keys: up to the first pawn, which it attacks too. */
    private function attacks(string $man, int $from): array
    {
        if (isset($this->attacks[$man][$from])) return $this->attacks[$man][$from];
        $kind = strtolower($man);
        $steps = ['n' => self::KNIGHT_STEPS, 'r' => self::ROOK_STEPS, 'b' => self::BISHOP_STEPS][$kind] ?? self::KING_STEPS;
        $squares = [];
        foreach ($steps as [$df, $dr]) {
            for ($to = self::step($from, $df, $dr); $to !== null; $to = self::step($to, $df, $dr)) {
                $squares[$to] = true;
                if ($kind === 'n' || $kind === 'k' || $this->pawns[$to] !== '.') break;
            }
        }
        return $this->attacks[$man][$from] = $squares;
    }

    /** The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
     * attacks. */
    private function distances(string $man, int $from): array
    {
        if (isset($this->distances[$man][$from])) return $this->distances[$man][$from];
        $closed = strtolower($man) === 'k' ? $this->guarded[(int) !self::isWhite($man)] : [];
        $d = array_fill(0, 64, self::FAR);
        $d[$from] = 0;
        $queue = [$from];
        for ($i = 0; $i < count($queue); $i++) {
            foreach ($this->attacks($man, $queue[$i]) as $to => $_) {
                if ($this->pawns[$to] !== '.' || $d[$to] !== self::FAR || isset($closed[$to])) continue;
                $d[$to] = $d[$queue[$i]] + 1;
                $queue[] = $to;
            }
        }
        return $this->distances[$man][$from] = $d;
    }

    /** The plies until one side has made $moves moves, the last of them ending the line, and the other
     * side $others before it; $first: the side that ends the line is to move. */
    private static function line(int $moves, int $others, bool $first): int
    {
        return $first ? 2 * max($moves, $others + 1) - 1 : 2 * max($moves, $others);
    }

    /** Could a mate of the side asked about, a capture or a pawn move come within $plies plies of this
     * board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
     * passant capture stands near the move rule: the pawn has just moved.) */
    public function inTime(string $board, bool $whiteToMove, int $plies): bool
    {
        $men = [];   // the men with their squares, pawns apart
        for ($sq = 0; $sq < 64; $sq++) if (!str_contains('.Pp', $board[$sq])) $men[] = [$board[$sq], $sq];
        return $this->exitInTime($board, $men, $whiteToMove, $plies) || $this->mateInTime($men, $whiteToMove, $plies);
    }

    // ---- A capture or a pawn move ----

    private function exitInTime(string $board, array $men, bool $whiteToMove, int $plies): bool
    {
        for ($sq = 0; $sq < 64; $sq++) {
            $man = $board[$sq];
            if (str_contains('.Kk', $man)) continue;
            $byWhite = !self::isWhite($man);      // the side that takes it
            $first = $whiteToMove === $byWhite;   // it is to move
            $isPawn = $man === 'P' || $man === 'p';
            if ($isPawn) {
                $up = $byWhite ? -1 : 1;
                $ahead = $sq + 8 * $up;
                // it advances
                if ($this->pawns[$ahead] === '.' && ($first || $board[$ahead] !== '.' ? 2 : 1) <= $plies) return true;
                foreach ([-1, 1] as $df) {   // it takes a pawn
                    $to = self::step($sq, $df, $up);
                    if ($to === null || !self::isOwn($this->pawns[$to], $byWhite)) continue;
                    if (str_contains($this->counts, $this->pawns[$to]) && ($first ? 2 : 1) <= $plies) return true;
                }
            }
            if (!str_contains($this->counts, $man)) continue;
            $own = $isPawn ? [] : $this->distances($man, $sq);
            foreach ($men as [$taker, $from]) {   // a man takes it, on the way or on its square
                if (!self::isOwn($taker, $byWhite)) continue;
                foreach ($this->distances($taker, $from) as $to => $moves) {
                    if ($moves === self::FAR) continue;
                    if ($isPawn) {
                        if (self::line($moves + 1, 0, $first) <= $plies && isset($this->attacks($taker, $to)[$sq])) return true;
                    } elseif ($to !== $from && $own[$to] !== self::FAR && self::line($moves, $own[$to], $first) <= $plies) {
                        return true;
                    }
                }
            }
            if ($isPawn) continue;
            foreach ($this->guarded[(int) $byWhite] as $to => $_)   // a pawn takes it
                if ($own[$to] !== self::FAR && self::line(1, $own[$to], $first) <= $plies) return true;
        }
        return false;
    }

    // ---- A mate ----

    /** The squares of the net round a king on $k: $k itself, then the flights the pawns leave open. */
    private function net(int $k): array
    {
        $squares = [$k];
        foreach (self::KING_STEPS as [$df, $dr]) {
            $to = self::step($k, $df, $dr);
            if ($to === null || self::isOwn($this->pawns[$to], $this->white) || isset($this->guarded[(int) !$this->white][$to])) continue;
            $squares[] = $to;
        }
        return $squares;
    }

    /** The ways a man can help in the net round a king on $k, the fewest moves first: the moves, and the
     * squares of the net it then covers, as bits; a way that covers nothing more than one before it is
     * left out. A king covers nothing from beside the other king, so it never gives the check. */
    private function helps(string $man, int $from, int $k): array
    {
        if (isset($this->helps[$man][$from][$k])) return $this->helps[$man][$from][$k];
        $net = $this->net($k);
        $closed = strtolower($man) === 'k' ? $this->attacks($man, $k) : [];
        $d = $this->distances($man, $from);
        asort($d);   // a stable sort, which keeps the squares as keys
        $ways = [];
        foreach ($d as $to => $moves) {
            if ($moves === self::FAR || $to === $k || isset($closed[$to])) continue;
            $attacked = $this->attacks($man, $to);
            $covers = 0;
            foreach ($net as $i => $sq) if (isset($attacked[$sq])) $covers |= 1 << $i;
            $more = $covers !== 0;
            foreach ($ways as [, $earlier]) if (($covers & ~$earlier) === 0) $more = false;
            if ($more) $ways[] = [$moves, $covers];
        }
        return $this->helps[$man][$from][$k] = $ways;
    }

    /** Can the men cover the squares $need of the net round a king on $k in so many moves in all? With
     * more than EXACT_MEN men: can each square alone be covered by one of them? */
    private function covered(array $men, int $k, int $need, int $moves): bool
    {
        if ($need === 0) return true;
        if (count($men) > self::EXACT_MEN) {
            foreach ($men as [$man, $from])
                foreach ($this->helps($man, $from, $k) as [$cost, $covers]) if ($cost <= $moves) $need &= ~$covers;
            return $need === 0;
        }
        if (!$men) return false;
        [$man, $from] = array_shift($men);
        if ($this->covered($men, $k, $need, $moves)) return true;   // without the first man
        foreach ($this->helps($man, $from, $k) as [$cost, $covers])
            if ($cost <= $moves && ($covers & $need) !== 0 && $this->covered($men, $k, $need & ~$covers, $moves - $cost)) return true;
        return false;
    }

    /** Can the net round a king on $k close, $need still open: men of the king's own side ($own) may each
     * stand on a flight, with $kingMoves moves left between them and the king; the other side has
     * $moves. */
    private function closes(array $men, array $own, int $k, int $need, int $kingMoves, int $moves): bool
    {
        if (!$own) return $this->covered($men, $k, $need, $moves);
        [$man, $from] = array_shift($own);
        if ($this->closes($men, $own, $k, $need, $kingMoves, $moves)) return true;
        $d = $this->distances($man, $from);
        foreach ($this->net($k) as $i => $sq)
            if ($i > 0 && ($need >> $i & 1) !== 0 && $d[$sq] <= $kingMoves &&
                $this->closes($men, $own, $k, $need & ~(1 << $i), $kingMoves - $d[$sq], $moves)) return true;
        return false;
    }

    private function mateInTime(array $men, bool $whiteToMove, int $plies): bool
    {
        $first = $whiteToMove !== $this->white;               // the side that mates is to move
        $moves = intdiv($first ? $plies + 1 : $plies, 2);     // the moves it has
        $kingMoves = $first ? $moves - 1 : $moves;            // and the other side
        if ($moves < 1) return false;
        $king = $this->white ? 'K' : 'k';
        $others = array_filter($men, fn($m) => !self::isOwn($m[0], $this->white));
        $own = array_filter($men, fn($m) => self::isOwn($m[0], $this->white) && $m[0] !== $king);
        $from = array_column($men, 1, 0)[$king];
        foreach ($this->distances($king, $from) as $k => $d) {
            if ($d > $kingMoves || isset($this->guarded[(int) !$this->white][$k])) continue;
            if ($this->closes($others, $own, $k, (1 << count($this->net($k))) - 1, $kingMoves - $d, $moves)) return true;
        }
        return false;
    }
}
