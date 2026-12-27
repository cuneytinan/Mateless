<?php
// Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
declare(strict_types=1);

namespace Mateless\Lock;

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
final class Pieces
{
    public int $whitePawns = 0;
    public int $blackPawns = 0;
    public int $whiteKing = 0;
    public int $blackKing = 0;
    public int $whiteBishops = 0;
    public int $blackBishops = 0;
    public int $others = 0;   // knights, rooks and queens of both sides
    public bool $enPassant = false;   // the side to move can capture en passant
}

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
final class Census
{
    public int $wp = 0;
    public int $bp = 0;
    public int $wk = 0;
    public int $bk = 0;
    public int $wb = 0;
    public int $bb = 0;
    public int $wTwin = 0;
    public int $bTwin = 0;
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
final class Reach
{
    public int $wCone = 0;
    public int $bCone = 0;
    public int $wKing = 0;
    public int $bKing = 0;
    public int $wBish = 0;
    public int $bBish = 0;
    public int $boxed = 0;
}

/** How the lock detector works; its answers are the functions at the end. */
final class Lock
{
    /** The set without its lowest square. */
    private static function pop(int $w): int
    {
        return $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
    }

    // ==== 2. Bitboards ====

    private const ALL = -1;
    private const FILE_A = 0x0101010101010101;
    private const FILE_H = -0x7F7F7F7F7F7F7F80;
    private const RANK_1 = 255;
    private const RANK_8 = -0x100000000000000;
    private const DARK_SQUARES = -0x55AA55AA55AA55AB;   // a1 is dark

    // Every square of the set and its eight neighbours.
    private static function zone(int $w): int
    {
        $v = $w | ($w << 8) | (($w >> 8) & 0xFFFFFFFFFFFFFF);
        return $v | (($v << 1) & ~self::FILE_A) | ((($v >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
    }

    // ==== 3. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    private const ASK_WHITE = 1;
    private const ASK_BLACK = 2;
    private const ASK_BOTH = 3;

    // The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
    // bitboards, the side to move and the en passant square; it plays no move.

    // What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
    // squares where its king's second flight rule does not count (its twin bishops may stand there).

    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.

    // Every square reachable from g by steps north (south) through squares of p, in three shifts.
    private static function fillNorth(int $g, int $p): int
    {
        $a = $g | ($p & ($g << 8));
        $q = $p & ($p << 8);
        $b = $a | ($q & ($a << 16));
        $r = $q & ($q << 16);
        return $b | ($r & ($b << 32));
    }

    private static function fillSouth(int $g, int $p): int
    {
        $a = $g | ($p & (($g >> 8) & 0xFFFFFFFFFFFFFF));
        $q = $p & (($p >> 8) & 0xFFFFFFFFFFFFFF);
        $b = $a | ($q & (($a >> 16) & 0xFFFFFFFFFFFF));
        $r = $q & (($q >> 16) & 0xFFFFFFFFFFFF);
        return $b | ($r & (($b >> 32) & 0xFFFFFFFF));
    }

    // The king's reach from k through the squares of m.
    private static function fillKing(int $k, int $m): int
    {
        $notA = $m & ~self::FILE_A;
        $notH = $m & ~self::FILE_H;
        $last = 0;
        $w = $k;
        while ($w !== $last) {
            $v = $w | ($w << 8) | (($w >> 8) & 0xFFFFFFFFFFFFFF);
            $last = $w;
            $w |= ($v & $m) | (($v << 1) & $notA) | ((($v >> 1) & 0x7FFFFFFFFFFFFFFF) & $notH);
        }
        return $w;
    }

    // The bishops' reach from b through the squares of m.
    private static function fillBishops(int $b, int $m): int
    {
        $notA = $m & ~self::FILE_A;
        $notH = $m & ~self::FILE_H;
        $last = 0;
        $w = $b;
        while ($w !== $last) {
            $v = ($w << 8) | (($w >> 8) & 0xFFFFFFFFFFFFFF);
            $last = $w;
            $w |= (($v << 1) & $notA) | ((($v >> 1) & 0x7FFFFFFFFFFFFFFF) & $notH);
        }
        return $w;
    }

    // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
    // at most one; the king squares where it may not be used.
    private static function twinSquares(int $b): int
    {
        $dark = $b & self::DARK_SQUARES;
        $light = $b & ~self::DARK_SQUARES;
        return (self::pop($dark) !== 0 ? ~self::DARK_SQUARES : 0) | (self::pop($light) !== 0 ? self::DARK_SQUARES : 0);
    }

    // The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
    // ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
    // where the mater's king can; twins: where the second flight rule does not count.
    private static function netCatches(int $hits, int $king, int $bishops, int $cone, int $mater, int $boxed, int $twins): bool
    {
        $free = ~($cone | $boxed | self::zone($mater) | $hits);
        $spare = $free & ~$bishops;
        $two = (($free << 8) | (($free >> 8) & 0xFFFFFFFFFFFFFF)) & ((($free << 1) & ~self::FILE_A) | ((($free >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~$twins;
        return ($hits & $king & ~((($spare << 1) & ~self::FILE_A) | ((($spare >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ($spare << 8) | (($spare >> 8) & 0xFFFFFFFFFFFFFF) | $two)) !== 0;
    }

    // Of the sides in ask, those whose king the net can catch.
    private static function netLeaksTo(Census $c, Reach $s, int $ask): int
    {
        $leaks = 0;
        if (($ask & self::ASK_WHITE) !== 0) {
            $hits = ((($t1 = ($s->bBish << 8) | (($s->bBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ((($t2 = (($s->bCone >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            if (self::netCatches($hits, $s->wKing, $s->wBish, $s->wCone, $s->bKing, $s->boxed, $c->wTwin)) {
                $leaks |= self::ASK_WHITE;
            }
        }
        if (($ask & self::ASK_BLACK) !== 0) {
            $hits = ((($t1 = ($s->wBish << 8) | (($s->wBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ((($t3 = $s->wCone << 8) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            if (self::netCatches($hits, $s->bKing, $s->bBish, $s->bCone, $s->wKing, $s->boxed, $c->bTwin)) {
                $leaks |= self::ASK_BLACK;
            }
        }
        return $leaks;
    }

    // One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static function lockLevel(Census $c, Reach $out): bool
    {
        $wp = $c->wp;
        $bp = $c->bp;
        if (((($t4 = self::fillNorth($wp, ~($bp & ~$c->wk))) & self::RANK_8) | (($t5 = self::fillSouth($bp, ~($wp & ~$c->bk))) & self::RANK_1) | ((((($t4 << 1) & ~self::FILE_A) | ((($t4 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $t5)) !== 0) {
            return false;
        }
        $wFixed = $wp;
        $bFixed = $bp;
        $wKing = $c->wk;
        $bKing = $c->bk;
        $wTake = $c->wk;
        $bTake = $c->bk;
        $wWall = self::ALL;
        $bWall = self::ALL;
        $changed = true;
        while ($changed) {
            $wWallBefore = $wWall;
            $bWallBefore = $bWall;
            $wWall = $wp & ~$bTake;
            $bWall = $bp & ~$wTake;
            $wf = $wFixed & $wWall & ((($bWall | $wFixed) >> 8) & 0xFFFFFFFFFFFFFF);
            $bf = $bFixed & $bWall & (($wWall | $bFixed) << 8);
            if ($wWall === $wWallBefore && $bWall === $bWallBefore && $wf === $wFixed && $bf === $bFixed) {
                break;
            }
            $w = $wKing;
            $b = $bKing;
            $wOpen = ~($wf | ((($t6 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t6 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H));
            $bOpen = ~($bf | ((($t7 = $wf << 8) << 1) & ~self::FILE_A) | ((($t7 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H));
            $w = self::fillKing($w, $wOpen);
            $b = self::fillKing($b, $bOpen);
            $bt = ($t8 = $bTake | $b) | ((self::fillSouth($t8 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t9 = $wTake | $w) | (self::fillNorth($t9 & ~$wWall, ~$wWall) << 8);
            $changed = $wf !== $wFixed || $bf !== $bFixed || $w !== $wKing || $b !== $bKing || $bt !== $bTake || $wt !== $wTake;
            $wFixed = $wf;
            $bFixed = $bf;
            $wKing = $w;
            $bKing = $b;
            $wTake = $wt;
            $bTake = $bt;
        }
        $wCone = self::fillNorth($wp, ~$bWall);
        $bCone = self::fillSouth($bp, ~$wWall);
        $wBish = $c->wb;
        $bBish = $c->bb;
        if ((($wCone & self::RANK_8) | ($bCone & self::RANK_1) | ((((($wCone << 1) & ~self::FILE_A) | ((($wCone >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $bCone)) !== 0) {
            return false;
        }
        if (($wBish | $bBish) !== 0) {
            $open = ~($wFixed | $bFixed);
            $wBish = self::fillBishops($wBish, $open);
            $bBish = self::fillBishops($bBish, $open);
            if ((((((($t1 = ($wBish << 8) | (($wBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $bCone) | ((((($t1 = ($bBish << 8) | (($bBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $wCone)) !== 0) {
                return false;   // a bishop meets a pawn's path
            }
        }
        $out->wCone = $wCone;
        $out->bCone = $bCone;
        $out->wKing = $wKing;
        $out->bKing = $bKing;
        $out->wBish = $wBish;
        $out->bBish = $bBish;
        $out->boxed = 0;
        return true;
    }

    // Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
    // bishops of one side on one colour.
    private static function lockCensus(Census $c, int $ask): int
    {
        if (($c->wTwin | $c->bTwin) !== 0) {
            return 0;
        }
        $s = new Reach();
        if (!self::lockLevel($c, $s)) {
            return 0;
        }
        return $ask & ~self::netLeaksTo($c, $s, $ask);
    }

    // ==== 4. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private static function kingsStand(Pieces $p): bool
    {
        if ($p->whiteKing === 0 || $p->blackKing === 0 || self::pop($p->whiteKing) !== 0 || self::pop($p->blackKing) !== 0) {
            return false;
        }
        return (self::zone($p->whiteKing) & $p->blackKing) === 0;
    }

    // Of the sides in ask, those the lock proves.
    private static function provenSides(Pieces $p, int $ask): int
    {
        if ($p->others !== 0 || $p->enPassant || !self::kingsStand($p)) {
            return 0;
        }
        $c = new Census();
        $c->wp = $p->whitePawns;
        $c->bp = $p->blackPawns;
        $c->wk = $p->whiteKing;
        $c->bk = $p->blackKing;
        $c->wb = $p->whiteBishops;
        $c->bb = $p->blackBishops;
        $c->wTwin = self::twinSquares($c->wb);
        $c->bTwin = self::twinSquares($c->bb);
        return self::lockCensus($c, $ask);
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static function cannotBeMated(Pieces $p, bool $white): bool
    {
        return self::provenSides($p, $white ? self::ASK_WHITE : self::ASK_BLACK) !== 0;
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static function neverMated(Pieces $p): int
    {
        return self::provenSides($p, self::ASK_BOTH);
    }

    // ==== 5. A FEN's pieces ====

    // The first byte of the text's next field from i on: past what is left of this one, and the spaces.
    private static function nextField(array $text, int $n, int $i): int
    {
        while ($i < $n && $text[$i] !== 32) {
            $i++;
        }
        while ($i < $n && $text[$i] === 32) {
            $i++;
        }
        return $i;
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    public static function readFields(Pieces $p, array $text, int $n, int $from): void
    {
        $white = $from >= $n || $text[$from] !== 98;
        $i = self::nextField($text, $n, $from);
        $i = self::nextField($text, $n, $i);
        if ($i + 1 >= $n) {
            return;
        }
        $targetFile = $text[$i] - 97;
        $targetRank = $text[$i + 1] - 49;
        if ($targetFile < 0 || $targetFile > 7 || $targetRank < 0 || $targetRank > 7) {
            return;
        }
        $target = 1 << (8 * $targetRank + $targetFile);
        $p->enPassant = ($white ? (((($t10 = (($target >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t10 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->whitePawns : (((($t11 = $target << 8) << 1) & ~self::FILE_A) | ((($t11 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->blackPawns) !== 0;
    }
}

/** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
function fromFen(string $fen): Pieces
{
    static $ranks = [];   // the ranks met so far: the men of each kind on them, in the first eight squares
    $i = strcspn($fen, ' ');
    $men = [0, 0, 0, 0, 0, 0, 0];
    $shift = 56;
    foreach (explode('/', substr($fen, 0, $i)) as $rank) {
        if ($shift < 0) break;
        if (!isset($ranks[$rank])) {
            $row = [];
            $file = 0;
            foreach ($rank === '' ? [] : str_split($rank) as $c) {
                if ($c >= '1' && $c <= '8') {
                    $file += (int) $c;
                } else {
                    $kind = ['P' => 0, 'p' => 1, 'K' => 2, 'k' => 3, 'B' => 4, 'b' => 5][$c] ?? 6;
                    if ($file < 8) $row[$kind] = ($row[$kind] ?? 0) | 1 << $file;
                    $file++;
                }
            }
            if (count($ranks) > 100000) $ranks = [];
            $ranks[$rank] = $row;
        }
        foreach ($ranks[$rank] as $kind => $squares) $men[$kind] |= $squares << $shift;
        $shift -= 8;
    }
    $p = new Pieces();
    [$p->whitePawns, $p->blackPawns, $p->whiteKing, $p->blackKing, $p->whiteBishops, $p->blackBishops,
     $p->others] = $men;
    switch (substr($fen, $i, 7)) {
        case ' b - - ': break;
        case ' w - - ': break;
        default: Lock::readFields($p, array_values(unpack('C*', $text = ltrim(substr($fen, $i), ' ') . ' ')), strlen($text), 0);
    }
    return $p;
}

/** Can White ($white = true) or Black never be mated, by the lock detector? */
function cannotBeMated(Pieces $p, bool $white): bool
{
    return Lock::cannotBeMated($p, $white);
}

/** Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). */
function neverMated(Pieces $p): int
{
    return Lock::neverMated($p);
}
