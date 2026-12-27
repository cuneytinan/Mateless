<?php
// Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
declare(strict_types=1);

namespace Mateless\Lock\Full;

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
final class Pieces
{
    public int $whitePawns = 0;
    public int $blackPawns = 0;
    public int $whiteKing = 0;
    public int $blackKing = 0;
    public int $whiteBishops = 0;
    public int $blackBishops = 0;
    public int $whiteKnights = 0;
    public int $blackKnights = 0;
    public int $whiteRooks = 0;
    public int $blackRooks = 0;
    public int $whiteQueens = 0;
    public int $blackQueens = 0;
    public bool $whiteToMove = false;
    public bool $enPassant = false;   // the side to move can capture en passant
    public bool $whiteCastles = false;   // White has a castling right (its king and that rook in place)
    public bool $blackCastles = false;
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
    public int $side = 0;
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

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
final class Family
{
    public int $wp = 0;
    public int $bp = 0;
    public int $wall = 0;
    public int $wKing = 0;
    public int $bKing = 0;
    public int $wTake = 0;
    public int $bTake = 0;
    public int $wBish = 0;
    public int $bBish = 0;
    public int $wCone = 0;
    public int $bCone = 0;
    public int $wFixed = 0;
    public int $bFixed = 0;
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
final class Boxes
{
    public int $wx = 0;
    public int $bx = 0;
    public int $wSteps = 0;
    public int $bSteps = 0;
    public bool $wkHolds = false;
    public bool $bkHolds = false;
}

/** How the lock detector works; its answers are the functions at the end. */
final class Lock
{
    private const LSB_OF = [
        1 => 0, 2 => 1, 4 => 2, 8 => 3,
        16 => 4, 32 => 5, 64 => 6, 128 => 7,
        256 => 8, 512 => 9, 1024 => 10, 2048 => 11,
        4096 => 12, 8192 => 13, 16384 => 14, 32768 => 15,
        65536 => 16, 131072 => 17, 262144 => 18, 524288 => 19,
        1048576 => 20, 2097152 => 21, 4194304 => 22, 8388608 => 23,
        16777216 => 24, 33554432 => 25, 67108864 => 26, 134217728 => 27,
        268435456 => 28, 536870912 => 29, 1073741824 => 30, 2147483648 => 31,
        4294967296 => 32, 8589934592 => 33, 17179869184 => 34, 34359738368 => 35,
        68719476736 => 36, 137438953472 => 37, 274877906944 => 38, 549755813888 => 39,
        1099511627776 => 40, 2199023255552 => 41, 4398046511104 => 42, 8796093022208 => 43,
        17592186044416 => 44, 35184372088832 => 45, 70368744177664 => 46, 140737488355328 => 47,
        281474976710656 => 48, 562949953421312 => 49, 1125899906842624 => 50, 2251799813685248 => 51,
        4503599627370496 => 52, 9007199254740992 => 53, 18014398509481984 => 54, 36028797018963968 => 55,
        72057594037927936 => 56, 144115188075855872 => 57, 288230376151711744 => 58, 576460752303423488 => 59,
        1152921504606846976 => 60, 2305843009213693952 => 61, 4611686018427387904 => 62
    ];

    /** The lowest square of a set that is not empty. */
    private static function lsb(int $w): int
    {
        return $w === PHP_INT_MIN ? 63 : self::LSB_OF[$w & -$w];
    }

    /** The set without its lowest square. */
    private static function pop(int $w): int
    {
        return $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
    }

    private static function count(int $w): int
    {
        for ($n = 0; $w !== 0; $n++) $w = self::pop($w);
        return $n;
    }

    // ==== 2. Pieces, colours, squares ====

    // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
    private const BLACK = 0;
    private const WHITE = 8;
    private const PAWN = 1;
    private const KING = 2;
    private const QUEEN = 3;
    private const KNIGHT = 4;
    private const ROOK = 5;
    private const BISHOP = 6;
    private const NO_SQUARE = -1;

    // ==== 3. Bitboards ====

    private const ALL = -1;
    private const FILE_A = 0x0101010101010101;
    private const FILE_H = -0x7F7F7F7F7F7F7F80;
    private const FILE_AB = 0x0303030303030303;
    private const FILE_GH = -0x3F3F3F3F3F3F3F40;
    private const RANK_1 = 255;
    private const RANK_3 = 0x0000000000FF0000;
    private const RANK_6 = 0x0000FF0000000000;
    private const RANK_8 = -0x100000000000000;
    private const DARK_SQUARES = -0x55AA55AA55AA55AB;   // a1 is dark

    // Every square of the set and its eight neighbours.
    private static function zone(int $w): int
    {
        $v = $w | ($w << 8) | (($w >> 8) & 0xFFFFFFFFFFFFFF);
        return $v | (($v << 1) & ~self::FILE_A) | ((($v >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
    }

    // The squares a knight and a king step to.
    private const KNIGHT_FROM = [
        0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
        0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
        0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
        0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
        0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
        0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
        0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
        0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
        0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
        0x5088008850000000, -0x5FEFFFEF60000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
        0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, -0x77FF77B000000000, 0x100010A000000000,
        0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
        0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000
    ];
    private const KING_FROM = [
        0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
        0x0000000000007050, 0x000000000000E0A0, 0x000000000000C040, 0x0000000000030203, 0x0000000000070507,
        0x00000000000E0A0E, 0x00000000001C141C, 0x0000000000382838, 0x0000000000705070, 0x0000000000E0A0E0,
        0x0000000000C040C0, 0x0000000003020300, 0x0000000007050700, 0x000000000E0A0E00, 0x000000001C141C00,
        0x0000000038283800, 0x0000000070507000, 0x00000000E0A0E000, 0x00000000C040C000, 0x0000000302030000,
        0x0000000705070000, 0x0000000E0A0E0000, 0x0000001C141C0000, 0x0000003828380000, 0x0000007050700000,
        0x000000E0A0E00000, 0x000000C040C00000, 0x0000030203000000, 0x0000070507000000, 0x00000E0A0E000000,
        0x00001C141C000000, 0x0000382838000000, 0x0000705070000000, 0x0000E0A0E0000000, 0x0000C040C0000000,
        0x0003020300000000, 0x0007050700000000, 0x000E0A0E00000000, 0x001C141C00000000, 0x0038283800000000,
        0x0070507000000000, 0x00E0A0E000000000, 0x00C040C000000000, 0x0302030000000000, 0x0705070000000000,
        0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, -0x1F5F200000000000,
        -0x3FBF400000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
        0x2838000000000000, 0x5070000000000000, -0x5F20000000000000, 0x40C0000000000000
    ];

    // Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
    private static function bishopsSee(int $from, int $occ): int
    {
        $open = ~$occ;
        $seen = 0;
        $ne = $from;
        $nw = $from;
        $se = $from;
        $sw = $from;
        while (($ne | $nw | $se | $sw) !== 0) {
            $ne = ($ne << 9) & ~self::FILE_A;
            $nw = ($nw << 7) & ~self::FILE_H;
            $se = (($se >> 7) & 0x1FFFFFFFFFFFFFF) & ~self::FILE_A;
            $sw = (($sw >> 9) & 0x7FFFFFFFFFFFFF) & ~self::FILE_H;
            $seen |= $ne | $nw | $se | $sw;
            $ne &= $open;
            $nw &= $open;
            $se &= $open;
            $sw &= $open;
        }
        return $seen;
    }

    private static function rooksSee(int $from, int $occ): int
    {
        $open = ~$occ;
        $seen = 0;
        $n = $from;
        $s = $from;
        $e = $from;
        $w = $from;
        while (($n | $s | $e | $w) !== 0) {
            $n = $n << 8;
            $s = (($s >> 8) & 0xFFFFFFFFFFFFFF);
            $e = ($e << 1) & ~self::FILE_A;
            $w = (($w >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H;
            $seen |= $n | $s | $e | $w;
            $n &= $open;
            $s &= $open;
            $e &= $open;
            $w &= $open;
        }
        return $seen;
    }

    private static function bishopFrom(int $sq, int $occ): int
    {
        return self::bishopsSee(1 << $sq, $occ);
    }

    private static function rookFrom(int $sq, int $occ): int
    {
        return self::rooksSee(1 << $sq, $occ);
    }

    // Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
    private static function slidersOn(int $sq, int $occ, int $bishops, int $rooks): int
    {
        $seen = 0;
        if ($bishops !== 0) {
            $seen = self::bishopFrom($sq, $occ) & $bishops;
        }
        if ($rooks !== 0) {
            $seen |= self::rookFrom($sq, $occ) & $rooks;
        }
        return $seen;
    }

    private static function snipersOn(int $sq, int $bishops, int $rooks): int
    {
        return self::slidersOn($sq, 0, $bishops, $rooks);
    }

    // The squares strictly between a and b on one line, and the whole line through them.
    private static function squaresBetween(int $a, int $b): int
    {
        $slant = self::bishopFrom($a, 1 << $b);
        if (($slant & (1 << $b)) !== 0) {
            return $slant & self::bishopFrom($b, 1 << $a);
        }
        return self::rookFrom($a, 1 << $b) & self::rookFrom($b, 1 << $a);
    }

    private static function lineThrough(int $a, int $b): int
    {
        $slant = self::bishopFrom($a, 0);
        return (($slant & (1 << $b)) !== 0 ? $slant & self::bishopFrom($b, 0) : self::rookFrom($a, 0) & self::rookFrom($b, 0)) | (1 << $a) | (1 << $b);
    }

    // ==== 4. Attacks ====

    // Every square colour `by` attacks, or defends, with the board occupied as occ.
    private static function attacksOf(array $bb, int $by, int $occ): int
    {
        $a = ($by === self::WHITE ? ((($t2 = $bb[$by | self::PAWN] << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($bb[$by | self::PAWN] >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) | self::KING_FROM[self::lsb($bb[$by | self::KING])];
        $n = $bb[$by | self::KNIGHT];
        if ($n !== 0) {
            $one = (($n << 1) & ~self::FILE_A) | ((($n >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $two = (($n << 2) & ~self::FILE_AB) | ((($n >> 2) & 0x3FFFFFFFFFFFFFFF) & ~self::FILE_GH);
            $a |= ($one << 16) | (($one >> 16) & 0xFFFFFFFFFFFF) | ($two << 8) | (($two >> 8) & 0xFFFFFFFFFFFFFF);
        }
        $r = $bb[$by | self::ROOK] | $bb[$by | self::QUEEN];
        $b = $bb[$by | self::BISHOP] | $bb[$by | self::QUEEN];
        if ($r !== 0) {
            $a |= self::rooksSee($r, $occ);
        }
        if ($b !== 0) {
            $a |= self::bishopsSee($b, $occ);
        }
        return $a;
    }

    // ==== 5. The static tests: the sides that can never be mated ====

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

    private static function takeCensus(array $b, int $side, Census $c): void
    {
        $c->side = $side;
        $c->wp = $b[self::WHITE | self::PAWN];
        $c->bp = $b[self::BLACK | self::PAWN];
        $c->wk = $b[self::WHITE | self::KING];
        $c->bk = $b[self::BLACK | self::KING];
        $c->wb = $b[self::WHITE | self::BISHOP];
        $c->bb = $b[self::BLACK | self::BISHOP];
        $c->wTwin = self::twinSquares($c->wb);
        $c->bTwin = self::twinSquares($c->bb);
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
            $hits = ((($t1 = ($s->bBish << 8) | (($s->bBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ((($t4 = (($s->bCone >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t4 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            if (self::netCatches($hits, $s->wKing, $s->wBish, $s->wCone, $s->bKing, $s->boxed, $c->wTwin)) {
                $leaks |= self::ASK_WHITE;
            }
        }
        if (($ask & self::ASK_BLACK) !== 0) {
            $hits = ((($t1 = ($s->wBish << 8) | (($s->wBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ((($t5 = $s->wCone << 8) << 1) & ~self::FILE_A) | ((($t5 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            if (self::netCatches($hits, $s->bKing, $s->bBish, $s->bCone, $s->wKing, $s->boxed, $c->bTwin)) {
                $leaks |= self::ASK_BLACK;
            }
        }
        return $leaks;
    }

    // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
    // square (0: none), and the level fails if it can move after all.
    private static function stalemateGuard(int $taken, int $reach, int $shut, int $enemyKing, bool $enemyBishops, int $block): int
    {
        $guard = 0;
        while ($taken !== 0) {
            $sq = self::lsb($taken);
            $pawn = 1 << $sq;
            $near = self::KING_FROM[$sq];
            $from = $near & $enemyKing;
            $kings = $reach & ~($near | $pawn);
            $closed = $shut | $near | $pawn;
            $held = true;
            $taken = $taken === PHP_INT_MIN ? 0 : $taken & ($taken - 1);
            while ($kings !== 0 && $held) {
                $k = self::lsb($kings);
                $kings = $kings === PHP_INT_MIN ? 0 : $kings & ($kings - 1);
                if ((self::KING_FROM[$k] & ~$closed) !== 0) {
                    $held = false;
                } else if ($enemyBishops && (self::bishopFrom($k, $block | $pawn) & $from) !== 0) {
                    $held = false;
                }
            }
            if ($held) {
                $guard |= $pawn;
            }
        }
        return $guard;
    }

    // The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
    // squares it can step to: those, or its own square when the rule does not apply (no step at all, a
    // pawn that can take the checking one, a bishop on the board).
    private static function checkSeed(Census $c): int
    {
        $white = $c->side === self::WHITE;
        $king = $white ? $c->wk : $c->bk;
        $enemy = $white ? $c->bk : $c->wk;
        $own = $white ? $c->wp : $c->bp;
        $pawns = $white ? $c->bp : $c->wp;
        if (($c->wb | $c->bb) !== 0) {
            return $king;
        }
        $checking = ($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $pawns;
        if ($checking === 0) {
            return $king;
        }
        $steps = self::KING_FROM[self::lsb($king)] & ~$own & ~(!$white ? ((($t2 = $pawns << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($pawns >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~self::KING_FROM[self::lsb($enemy)];
        if ($steps === 0 || ((!$white ? ((($t2 = $checking << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($checking >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $own) !== 0) {
            return $king;
        }
        return $steps;
    }

    // One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
    // -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static function lockLevel(Census $c, int $frozen, Reach $out): bool
    {
        $wp = $c->wp;
        $bp = $c->bp;
        $wk = $c->wk;
        $bk = $c->bk;
        $whiteFrozen = $frozen === $wk;
        $blackFrozen = $frozen === $bk;
        if (((($t6 = self::fillNorth($wp, ~(($bp & ~$wk) | $frozen))) & self::RANK_8) | (($t7 = self::fillSouth($bp, ~(($wp & ~$bk) | $frozen))) & self::RANK_1) | ((((($t6 << 1) & ~self::FILE_A) | ((($t6 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $t7)) !== 0) {
            return false;
        }
        $nearWhite = $whiteFrozen ? self::zone($wk) : 0;
        $nearBlack = $blackFrozen ? self::zone($bk) : 0;
        $wSeed = $frozen === 0 && $c->side === self::WHITE ? self::checkSeed($c) : $wk;
        $bSeed = $frozen === 0 && $c->side === self::BLACK ? self::checkSeed($c) : $bk;
        $wFixed = $wp;
        $bFixed = $bp;
        $wKing = $wSeed;
        $bKing = $bSeed;
        $wTake = $wSeed;
        $bTake = $bSeed;
        $wWall = self::ALL;
        $bWall = self::ALL;
        $wGuard = self::ALL;
        $bGuard = self::ALL;
        $changed = true;
        while ($changed) {
            $wWallBefore = $wWall;
            $bWallBefore = $bWall;
            $wWall = ($wp & ~($bTake & ~$wGuard)) | $frozen;
            $bWall = ($bp & ~($wTake & ~$bGuard)) | $frozen;
            $wf = $wFixed & $wWall & ((($bWall | $wFixed) >> 8) & 0xFFFFFFFFFFFFFF);
            $bf = $bFixed & $bWall & (($wWall | $bFixed) << 8);
            if ($wWall === $wWallBefore && $bWall === $bWallBefore && $wf === $wFixed && $bf === $bFixed) {
                break;
            }
            $bHits = ((($t8 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t8 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $wHits = ((($t9 = $wf << 8) << 1) & ~self::FILE_A) | ((($t9 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $w = $wKing;
            $b = $bKing;
            $wOpen = ~($wf | $bHits | $nearBlack);
            $bOpen = ~($bf | $wHits | $nearWhite);
            $w = self::fillKing($w, $wOpen);
            $b = self::fillKing($b, $bOpen);
            if (($whiteFrozen && $w !== $wk) || ($blackFrozen && $b !== $bk)) {
                return false;   // the frozen king can move
            }
            $bt = ($t10 = $bTake | $b) | ((self::fillSouth($t10 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t11 = $wTake | $w) | (self::fillNorth($t11 & ~$wWall, ~$wWall) << 8);
            $block = $wf | $bf;
            $wTaken = $wp & $bt & $wf;
            $bTaken = $bp & $wt & $bf;
            $wg = 0;
            $bg = 0;
            if ($c->wb === 0 && $wTaken !== 0 && $wp === $wf) {
                $wg = self::stalemateGuard($wTaken, $w, $wf | $bHits, $b, $c->bb !== 0, $block);
            }
            if ($c->bb === 0 && $bTaken !== 0 && $bp === $bf) {
                $bg = self::stalemateGuard($bTaken, $b, $bf | $wHits, $w, $c->wb !== 0, $block);
            }
            $changed = $wg !== $wGuard || $bg !== $bGuard || $wf !== $wFixed || $bf !== $bFixed || $w !== $wKing || $b !== $bKing || $bt !== $bTake || $wt !== $wTake;
            $wFixed = $wf;
            $bFixed = $bf;
            $wKing = $w;
            $bKing = $b;
            $wTake = $wt;
            $bTake = $bt;
            $wGuard = $wg;
            $bGuard = $bg;
        }
        if (($wGuard | $bGuard) !== 0) {   // a king that takes a guarded pawn ends the game: its reach stops there
            $wOpen = ~($wFixed | ((($t12 = (($bFixed >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t12 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearBlack | ($bp & $bGuard));
            $bOpen = ~($bFixed | ((($t13 = $wFixed << 8) << 1) & ~self::FILE_A) | ((($t13 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearWhite | ($wp & $wGuard));
            $wKing = $wSeed;
            $bKing = $bSeed;
            $wKing = self::fillKing($wKing, $wOpen);
            $bKing = self::fillKing($bKing, $bOpen);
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

    // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
    // them: the reachable positions fall into three families by what the pair has done: A, neither has
    // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
    // one does. With k pairs there are 3^k families, each started from the ones a step before it.
    private const MAX_PAIRS = 3;

    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.

    // lockLevel on a family, in place.
    private static function familyLevel(Census $c, Family $g, int $frozen): bool
    {
        $wp = $g->wp;
        $bp = $g->bp;
        $wk = $c->wk;
        $bk = $c->bk;
        $wall = $g->wall | $frozen;
        $whiteFrozen = $frozen === $wk;
        $blackFrozen = $frozen === $bk;
        $nearWhite = $whiteFrozen ? self::zone($wk) : 0;
        $nearBlack = $blackFrozen ? self::zone($bk) : 0;
        if (((($t14 = self::fillNorth($wp, ~(($bp & ~$g->wTake) | $wall))) & self::RANK_8) | (($t15 = self::fillSouth($bp, ~(($wp & ~$g->bTake) | $wall))) & self::RANK_1) | ((((($t14 << 1) & ~self::FILE_A) | ((($t14 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $t15)) !== 0) {
            return false;
        }
        $wFixed = $wp;
        $bFixed = $bp;
        $wKing = $g->wKing;
        $bKing = $g->bKing;
        $wTake = $g->wTake;
        $bTake = $g->bTake;
        $wWall = self::ALL;
        $bWall = self::ALL;
        $changed = true;
        while ($changed) {
            $wWallBefore = $wWall;
            $bWallBefore = $bWall;
            $wWall = ($wp & ~$bTake) | $wall;
            $bWall = ($bp & ~$wTake) | $wall;
            $wf = $wFixed & $wWall & ((($bWall | $wFixed) >> 8) & 0xFFFFFFFFFFFFFF);
            $bf = $bFixed & $bWall & (($wWall | $bFixed) << 8);
            if ($wWall === $wWallBefore && $bWall === $bWallBefore && $wf === $wFixed && $bf === $bFixed) {
                break;
            }
            $w = $wKing;
            $b = $bKing;
            $wOpen = ~($wf | ((($t16 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t16 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearBlack);
            $bOpen = ~($bf | ((($t17 = $wf << 8) << 1) & ~self::FILE_A) | ((($t17 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearWhite);
            $w = self::fillKing($w, $wOpen);
            $b = self::fillKing($b, $bOpen);
            if (($whiteFrozen && $w !== $wk) || ($blackFrozen && $b !== $bk)) {
                return false;
            }
            $bt = ($t18 = $bTake | $b) | ((self::fillSouth($t18 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t19 = $wTake | $w) | (self::fillNorth($t19 & ~$wWall, ~$wWall) << 8);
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
        $wBish = $g->wBish;
        $bBish = $g->bBish;
        if ((($wCone & self::RANK_8) | ($bCone & self::RANK_1) | ((((($wCone << 1) & ~self::FILE_A) | ((($wCone >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $bCone)) !== 0) {
            return false;
        }
        if (($wBish | $bBish) !== 0) {
            $open = ~($wFixed | $bFixed);
            $wBish = self::fillBishops($wBish, $open);
            $bBish = self::fillBishops($bBish, $open);
            if ((((((($t1 = ($wBish << 8) | (($wBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $bCone) | ((((($t1 = ($bBish << 8) | (($bBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $wCone)) !== 0) {
                return false;
            }
        }
        $g->wKing = $wKing;
        $g->bKing = $bKing;
        $g->wTake = $wTake;
        $g->bTake = $bTake;
        $g->wBish = $wBish;
        $g->bBish = $bBish;
        $g->wCone = $wCone;
        $g->bCone = $bCone;
        $g->wFixed = $wFixed;
        $g->bFixed = $bFixed;
        return true;
    }

    // A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
    // that have not moved; they must be fixed.
    private static function familyProves(Census $c, Family $g, int $frozen, int $held, int $ask): int
    {
        if (!self::familyLevel($c, $g, $frozen)) {
            return 0;
        }
        if (($held & ~($g->wFixed | $g->bFixed)) !== 0) {
            return 0;
        }
        $s = new Reach();
        $s->wCone = $g->wCone;
        $s->bCone = $g->bCone;
        $s->wKing = $g->wKing;
        $s->bKing = $g->bKing;
        $s->wBish = $g->wBish;
        $s->bBish = $g->bBish;
        $s->boxed = 0;
        return $ask & ~self::netLeaksTo($c, $s, $ask);
    }

    // The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
    private const POWER_OF_3 = [
        1, 3, 9, 27
    ];
    private static function familiesProve(Census $c, Family $first, int $gaps, int $k, int $frozen, int $ask): int
    {
        // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
        $sets = array_fill(0, 162, 0);
        $gap = array_fill(0, 3, 0);
        for ($i = 0; $i < $k; $i++) {
            $gap[$i] = 1 << self::lsb($gaps);
            $gaps = $gaps === PHP_INT_MIN ? 0 : $gaps & ($gaps - 1);
        }
        $sets[0] = $first->wKing;
        $sets[1] = $first->bKing;
        $sets[2] = $first->wTake;
        $sets[3] = $first->bTake;
        $sets[4] = $first->wBish;
        $sets[5] = $first->bBish;
        for ($f = 1; $f < self::POWER_OF_3[$k]; $f++) {
            if ($ask === 0) {
                return 0;
            }
            $g = new Family();
            $g->wp = $c->wp;
            $g->bp = $c->bp;
            $g->wall = 0;
            $g->wKing = 0;
            $g->bKing = 0;
            $g->wTake = 0;
            $g->bTake = 0;
            $g->wBish = 0;
            $g->bBish = 0;
            $held = 0;
            $rest = $f;
            for ($i = 0; $i < $k; $i++) {
                $state = $rest % 3;
                $pawn = $state === 1 ? (($gap[$i] >> 8) & 0xFFFFFFFFFFFFFF) : $gap[$i] << 8;
                $rest = intdiv($rest, 3);
                if ($state === 0) {
                    $g->wall |= $gap[$i];
                    $held |= (($gap[$i] >> 8) & 0xFFFFFFFFFFFFFF) | ($gap[$i] << 8);
                    continue;
                }
                if ($state === 1) {
                    $g->wp = ($g->wp & ~$pawn) | $gap[$i];
                } else {
                    $g->bp = ($g->bp & ~$pawn) | $gap[$i];
                }
                $from = 6 * ($f - $state * self::POWER_OF_3[$i]);
                $g->wKing |= $sets[$from] & ~$gap[$i];
                $g->bKing |= $sets[$from + 1] & ~$gap[$i];
                $g->wTake |= $sets[$from + 2];
                $g->bTake |= $sets[$from + 3];
                $g->wBish |= $sets[$from + 4] & ~$gap[$i];
                $g->bBish |= $sets[$from + 5] & ~$gap[$i];
            }
            $ask = self::familyProves($c, $g, $frozen, $held, $ask);
            $sets[6 * $f] = $g->wKing;
            $sets[6 * $f + 1] = $g->bKing;
            $sets[6 * $f + 2] = $g->wTake;
            $sets[6 * $f + 3] = $g->bTake;
            $sets[6 * $f + 4] = $g->wBish;
            $sets[6 * $f + 5] = $g->bBish;
        }
        return $ask;
    }

    // A level with open pairs: the families first, then the level itself for the sides family A did not leak
    // to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
    private static function pairsLevel(Census $c, int $gaps, int $k, int $frozen, int $ask): int
    {
        $rest = $ask;
        $proven = 0;
        $s = new Reach();
        if ($k <= self::MAX_PAIRS) {
            $g = new Family();
            $g->wp = $c->wp;
            $g->bp = $c->bp;
            $g->wall = $gaps;
            $g->wKing = $c->wk;
            $g->bKing = $c->bk;
            $g->wTake = $c->wk;
            $g->bTake = $c->bk;
            $g->wBish = $c->wb;
            $g->bBish = $c->bb;
            if (!self::familyLevel($c, $g, $frozen)) {
                return 0;
            }
            $s->wCone = $g->wCone;
            $s->bCone = $g->bCone;
            $s->wKing = $g->wKing;
            $s->bKing = $g->bKing;
            $s->wBish = $g->wBish;
            $s->bBish = $g->bBish;
            $s->boxed = 0;
            if ((((($gaps >> 8) & 0xFFFFFFFFFFFFFF) | ($gaps << 8)) & ~($g->wFixed | $g->bFixed)) === 0) {
                $rest = $ask & ~self::netLeaksTo($c, $s, $ask);
                if ($rest !== 0) {
                    $proven = self::familiesProve($c, $g, $gaps, $k, $frozen, $rest);
                }
            }
            $rest &= ~$proven;
        }
        if ($rest !== 0 && self::lockLevel($c, $frozen, $s)) {
            $proven |= $rest & ~self::netLeaksTo($c, $s, $rest);
        }
        return $proven;
    }

    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.

    // The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
    private static function boxedSteps(int $knights, int $rooks, int $queens, int $own): int
    {
        $straight = $rooks | $queens;
        $steps = (($straight << 1) & ~self::FILE_A) | ((($straight >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ($straight << 8) | (($straight >> 8) & 0xFFFFFFFFFFFFFF) | ((($t1 = ($queens << 8) | (($queens >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        if (($steps & ~$own) !== 0) {
            return 0;
        }
        while ($knights !== 0) {
            $steps |= self::KNIGHT_FROM[self::lsb($knights)];
            $knights = $knights === PHP_INT_MIN ? 0 : $knights & ($knights - 1);
        }
        return ($steps & ~$own) !== 0 ? 0 : $steps;
    }

    // Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
    // and out of the enemy king's and bishops' reach.
    private static function stillBishops(int $b, int $held, int $enemyReach): int
    {
        $still = $b & ~$enemyReach;
        $last = 0;
        while ($still !== $last) {
            $m = $still;
            $last = $still;
            while ($m !== 0) {
                $one = 1 << self::lsb($m);
                $m = $m === PHP_INT_MIN ? 0 : $m & ($m - 1);
                if (((((($t1 = ($one << 8) | (($one >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~($held | $last)) !== 0) {
                    $still &= ~$one;
                }
            }
        }
        return $still;
    }

    // One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
    private static function boxedLevel(Census $c, Boxes $x, int $frozen, Reach $out): bool
    {
        $wp = $c->wp;
        $bp = $c->bp;
        $wk = $c->wk;
        $bk = $c->bk;
        $wx = $x->wx;
        $bx = $x->bx;
        $whiteFrozen = $frozen === $wk;
        $blackFrozen = $frozen === $bk;
        $nearWhite = $whiteFrozen ? self::zone($wk) : 0;
        $nearBlack = $blackFrozen ? self::zone($bk) : 0;
        $wCone = $wp;
        $bCone = $bp;
        $wFixed = $wp;
        $bFixed = $bp;
        $wKing = $wk;
        $bKing = $bk;
        $wBish = $c->wb;
        $bBish = $c->bb;
        $wTake = $wk;
        $bTake = $bk;
        $changed = true;
        while ($changed) {
            $wBoxed = $wx & ~($bKing | $bBish);
            $bBoxed = $bx & ~($wKing | $wBish);
            $walls = $frozen | $wBoxed | $bBoxed;
            $wWall = ($wp & ~$bTake) | $walls;
            $bWall = ($bp & ~$wTake) | $walls;
            $wf = $wFixed & $wWall & ((($bWall | $wFixed) >> 8) & 0xFFFFFFFFFFFFFF);
            $bf = $bFixed & $bWall & (($wWall | $bFixed) << 8);
            $wc = self::fillNorth($wCone, ~$bWall);
            $bc = self::fillSouth($bCone, ~$wWall);
            $wStill = self::stillBishops($c->wb, $wf | $wBoxed, $bKing | $bBish);
            $bStill = self::stillBishops($c->bb, $bf | $bBoxed, $wKing | $wBish);
            $w = $wKing;
            $b = $bKing;
            $wb = $wBish;
            $bb = $bBish;
            $open = ~($wf | $bf);
            $wOpen = ~($wf | ((($t20 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t20 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearBlack | $wBoxed | $wStill);
            $bOpen = ~($bf | ((($t21 = $wf << 8) << 1) & ~self::FILE_A) | ((($t21 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearWhite | $bBoxed | $bStill);
            $w = self::fillKing($w, $wOpen);
            $b = self::fillKing($b, $bOpen);
            $wb = self::fillBishops($wb, $open);
            $bb = self::fillBishops($bb, $open);
            $bt = ($t22 = $bTake | $b) | ((self::fillSouth($t22 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t23 = $wTake | $w) | (self::fillNorth($t23 & ~$wWall, ~$wWall) << 8);
            $changed = $wc !== $wCone || $bc !== $bCone || $wf !== $wFixed || $bf !== $bFixed || $w !== $wKing || $b !== $bKing || $wb !== $wBish || $bb !== $bBish || $bt !== $bTake || $wt !== $wTake;
            $wCone = $wc;
            $bCone = $bc;
            $wFixed = $wf;
            $bFixed = $bf;
            $wKing = $w;
            $bKing = $b;
            $wBish = $wb;
            $bBish = $bb;
            $wTake = $wt;
            $bTake = $bt;
        }
        $wLast = $wx & ~($bKing | $bBish);
        $bLast = $bx & ~($wKing | $wBish);
        if ((($wCone & self::RANK_8) | ($bCone & self::RANK_1) | ((((($wCone << 1) & ~self::FILE_A) | ((($wCone >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $bCone)) !== 0) {
            return false;
        }
        if ((((((($wCone << 1) & ~self::FILE_A) | ((($wCone >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $bx) | (((((($bCone << 1) & ~self::FILE_A) | ((($bCone >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) >> 8) & 0xFFFFFFFFFFFFFF) & $wx)) !== 0) {
            return false;   // a pawn can take one
        }
        if (($whiteFrozen && $wKing !== $wk) || ($blackFrozen && $bKing !== $bk)) {
            return false;
        }
        if ((((((($t1 = ($wBish << 8) | (($wBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $bCone) | ((((($t1 = ($bBish << 8) | (($bBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $wCone)) !== 0) {
            return false;
        }
        // does every step square stay held?
        $wHeld = $wFixed | $wLast | self::stillBishops($c->wb, $wFixed | $wLast, $bKing | $bBish) | ($whiteFrozen && $x->wkHolds ? $wk : 0);
        $bHeld = $bFixed | $bLast | self::stillBishops($c->bb, $bFixed | $bLast, $wKing | $wBish) | ($blackFrozen && $x->bkHolds ? $bk : 0);
        if ((($x->wSteps & ~$wHeld) | ($x->bSteps & ~$bHeld)) !== 0) {
            return false;
        }
        $out->wCone = $wCone;
        $out->bCone = $bCone;
        $out->wKing = $wKing;
        $out->bKing = $bKing;
        $out->wBish = $wBish;
        $out->bBish = $bBish;
        $out->boxed = $wx | $bx;
        return true;
    }

    // A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
    private static function rookOrQueenFree(array $b): bool
    {
        $w = $b[self::WHITE | self::ROOK] | $b[self::WHITE | self::QUEEN];
        $v = $b[self::BLACK | self::ROOK] | $b[self::BLACK | self::QUEEN];
        return ((((($w << 1) & ~self::FILE_A) | ((($w >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~$b[self::WHITE]) | (((($v << 1) & ~self::FILE_A) | ((($v >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~$b[self::BLACK])) !== 0;
    }

    // The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
    private static function boxedTest(array $b, int $side, int $castling, int $ask): int
    {
        $wk = $b[self::WHITE | self::KING];
        $bk = $b[self::BLACK | self::KING];
        $none = 0;
        $x = new Boxes();
        $x->wx = $b[self::WHITE | self::KNIGHT] | $b[self::WHITE | self::ROOK] | $b[self::WHITE | self::QUEEN];
        $x->bx = $b[self::BLACK | self::KNIGHT] | $b[self::BLACK | self::ROOK] | $b[self::BLACK | self::QUEEN];
        // A frozen king may hold a step only without a castling right left, and not where a castling leaves
        // it beside its rook (the tests are not asked after a castling).
        $x->wkHolds = ($castling & 3) === 0 && ($b[self::WHITE | self::ROOK] & (((($wk & (1 << 6)) >> 1) & 0x7FFFFFFFFFFFFFFF) | (($wk & (1 << 2)) << 1))) === 0;
        $x->bkHolds = ($castling & 12) === 0 && ($b[self::BLACK | self::ROOK] & (((($bk & (1 << 62)) >> 1) & 0x7FFFFFFFFFFFFFFF) | (($bk & (1 << 58)) << 1))) === 0;
        $x->wSteps = self::boxedSteps($b[self::WHITE | self::KNIGHT], $b[self::WHITE | self::ROOK], $b[self::WHITE | self::QUEEN], $b[self::WHITE] & ~($x->wkHolds ? $none : $wk));
        if ($x->wx !== 0 && $x->wSteps === 0) {
            return 0;
        }
        $x->bSteps = self::boxedSteps($b[self::BLACK | self::KNIGHT], $b[self::BLACK | self::ROOK], $b[self::BLACK | self::QUEEN], $b[self::BLACK] & ~($x->bkHolds ? $none : $bk));
        if ($x->bx !== 0 && $x->bSteps === 0) {
            return 0;
        }
        $c = new Census();
        self::takeCensus($b, $side, $c);
        $held = $c->wp | $c->bp | ((($t24 = ($c->wp << 8) | (($c->bp >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t24 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        $open = $ask;
        $s = new Reach();
        for ($i = 0; $i < 3; $i++) {
            if ($open === 0) {
                break;
            }
            $frozen = $i === 0 ? 0 : ($i === 1 ? $wk : $bk);
            $own = $i === 1 ? $x->wx | $c->wb : $x->bx | $c->bb;
            if ($frozen !== 0 && (self::KING_FROM[self::lsb($frozen)] & ~($held | $own)) !== 0) {
                continue;
            }
            if (self::boxedLevel($c, $x, $frozen, $s)) {
                $open = self::netLeaksTo($c, $s, $open);
            }
        }
        return $ask & ~$open;
    }

    // The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
    // no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
    private static function materStuck(array $b, int $flagged): bool
    {
        $mater = $flagged ^ self::WHITE;
        $white = $flagged === self::WHITE;
        $pawns = $b[$flagged | self::PAWN];
        $king = $b[$flagged | self::KING];
        $enemyPawns = $b[$mater | self::PAWN];
        $enemyKing = $b[$mater | self::KING];
        $occ = $pawns | $king | $enemyPawns | $enemyKing;
        $up = $white ? $pawns << 8 : (($pawns >> 8) & 0xFFFFFFFFFFFFFF);
        $enemyUp = !$white ? $enemyPawns << 8 : (($enemyPawns >> 8) & 0xFFFFFFFFFFFFFF);
        if (($enemyUp & ~$occ) !== 0 && ($up & ~$occ) !== 0) {
            return false;
        }
        $hits = $white ? ((($t2 = $pawns << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($pawns >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        $enemyHits = !$white ? ((($t2 = $enemyPawns << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($enemyPawns >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        if (($hits & ($enemyPawns | $enemyKing)) !== 0) {
            return false;   // a capture is left
        }
        $one = $up & ~$occ;
        $two = ($white ? ($one & ($white ? self::RANK_3 : self::RANK_6)) << 8 : ((($one & ($white ? self::RANK_3 : self::RANK_6)) >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
        $pushes = $one | $two;
        $near = self::KING_FROM[self::lsb($enemyKing)];
        $steps = self::KING_FROM[self::lsb($king)] & ~$pawns & ~$enemyHits & ~$near;
        $check = ($king & $enemyHits) !== 0;
        if ($check && $steps === 0) {
            return false;   // mated now
        }
        $stays = $pushes !== 0 && !$check;   // a pawn moves instead: the king stays
        if ($steps === 0 && !$stays) {
            return true;   // stalemate now
        }
        $covered = $stays ? self::KING_FROM[self::lsb($king)] : self::ALL;   // next to the king wherever it goes
        $m = $steps;
        while ($m !== 0) {
            $covered &= self::KING_FROM[self::lsb($m)];
            $m = $m === PHP_INT_MIN ? 0 : $m & ($m - 1);
        }
        if (($enemyUp & ~($pawns | $enemyPawns | $enemyKing | ($steps === 0 ? $king : 0))) !== 0) {
            return false;   // a pawn may be freed
        }
        if (($enemyHits & $pawns) !== 0) {
            return false;   // or take one
        }
        // these pawns keep their attacks
        $blocked = $pawns & (!$white ? ($up & $occ) << 8 : ((($up & $occ) >> 8) & 0xFFFFFFFFFFFFFF));
        if (($near & ~($enemyPawns | ($white ? ((($t2 = $blocked << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($blocked >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) | $covered)) !== 0) {
            return false;
        }
        if (($pushes & ($enemyHits | $near)) !== 0) {
            return false;   // a push opens a capture
        }
        // no en passant
        return ($two & ((($enemyPawns << 1) & ~self::FILE_A) | ((($enemyPawns >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H))) === 0;
    }

    // The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
    // move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
    // this one.
    private static function forcedStep(array $b, int $side, array &$after): bool
    {
        $them = $side ^ self::WHITE;
        $white = $side === self::WHITE;
        $king = $b[$side | self::KING];
        $own = $b[$side | self::PAWN];
        $enemies = $b[$them | self::PAWN];
        $checking = ($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $enemies;
        $step = self::KING_FROM[self::lsb($king)] & ~$own & ~(!$white ? ((($t2 = $enemies << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($enemies >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~self::KING_FROM[self::lsb($b[$them | self::KING])];
        if ($step === 0 || self::pop($step) !== 0 || ((!$white ? ((($t2 = $checking << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($checking >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $own) !== 0) {
            return false;
        }
        for ($i = 0; $i < 16; $i++) {
            $after[$i] = $b[$i];
        }
        $after[$side | self::KING] = $step;
        $after[$side] = ($b[$side] & ~$king) | $step;
        $after[$them | self::PAWN] = $enemies & ~$step;
        $after[$them] = $b[$them] & ~$step;
        return true;
    }

    // One level: of the sides in open, those it leaves open.
    private static function oneLevel(Census $c, int $gaps, int $frozen, int $open): int
    {
        if ($gaps !== 0) {
            return $open & ~self::pairsLevel($c, $gaps, self::count($gaps), $frozen, $open);
        }
        $s = new Reach();
        if (!self::lockLevel($c, $frozen, $s)) {
            return $open;
        }
        return self::netLeaksTo($c, $s, $open);
    }

    // The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
    // frozen at first, then White's, then Black's.
    private static function simpleTest(array $b, int $side, int $ask): int
    {
        $c = new Census();
        self::takeCensus($b, $side, $c);
        $gaps = ($c->wp << 8) & (($c->bp >> 8) & 0xFFFFFFFFFFFFFF) & ~($c->wp | $c->bp);
        $open = self::oneLevel($c, $gaps, 0, $ask);
        if ($open !== 0) {
            $held = $c->wp | $c->bp | ((($t25 = ($c->wp << 8) | (($c->bp >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t25 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            if ((self::KING_FROM[self::lsb($c->wk)] & ~$held) === 0) {
                $open = self::oneLevel($c, $gaps, $c->wk, $open);
            }
            if ($open !== 0 && (self::KING_FROM[self::lsb($c->bk)] & ~$held) === 0) {
                $open = self::oneLevel($c, $gaps, $c->bk, $open);
            }
            if (($open & ($side === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK)) !== 0 && ($c->wb | $c->bb) === 0 && self::materStuck($b, $side)) {
                $open &= ~($side === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK);
            }
        }
        return $ask & ~$open;
    }

    // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
    private static function lockBoard(array $b, int $side, int $castling, int $ask): int
    {
        $bishops = $b[self::WHITE | self::BISHOP] | $b[self::BLACK | self::BISHOP];
        $simple = $b[self::WHITE | self::PAWN] | $b[self::BLACK | self::PAWN] | $b[self::WHITE | self::KING] | $b[self::BLACK | self::KING] | $bishops;
        if (($b[self::WHITE] | $b[self::BLACK]) !== $simple) {
            return self::rookOrQueenFree($b) ? 0 : self::boxedTest($b, $side, $castling, $ask);
        }
        if ($bishops === 0 && (($side === self::WHITE ? ((($t2 = $b[$side | self::KING] << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($b[$side | self::KING] >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $b[($side ^ self::WHITE) | self::PAWN]) !== 0) {
            $after = array_fill(0, 16, 0);
            if (self::forcedStep($b, $side, $after)) {
                return self::simpleTest($after, $side ^ self::WHITE, $ask);
            }
        }
        return self::simpleTest($b, $side, $ask);
    }

    // ==== 6. The stuck mater and the stalemated side, move by move ====

    // With the side asked about to move and a mater of a king and pawns: does every legal move of that side
    // leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
    // mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
    // whatever the mater plays, the side asked about (a king and pawns) is stalemated.

    // Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
    // behind a double step just made (64: none). An en passant capture counts even where a pin along
    // the rank forbids it, so "none" is always right.
    private static function canMove(array $b, int $mover, int $enPassant): bool
    {
        $other = $mover ^ self::WHITE;
        $white = $mover === self::WHITE;
        $pawns = $b[$mover | self::PAWN];
        $king = $b[$mover | self::KING];
        $occ = $b[self::WHITE] | $b[self::BLACK];
        $k = self::lsb($king);
        $steps = self::KING_FROM[$k] & ~$b[$mover];
        if ($steps !== 0 && ($steps & ~self::attacksOf($b, $other, $occ & ~$king)) !== 0) {
            return true;
        }
        if ($pawns === 0) {
            return false;
        }
        $bishops = $b[$other | self::BISHOP] | $b[$other | self::QUEEN];
        $rooks = $b[$other | self::ROOK] | $b[$other | self::QUEEN];
        $checking = (($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $b[$other | self::PAWN]) | (self::KNIGHT_FROM[$k] & $b[$other | self::KNIGHT]) | self::slidersOn($k, $occ, $bishops, $rooks);
        if (self::pop($checking) !== 0) {
            return false;
        }
        $evade = $checking === 0 ? self::ALL : self::squaresBetween($k, self::lsb($checking)) | $checking;
        $pinned = 0;
        $snipers = self::snipersOn($k, $bishops, $rooks);
        while ($snipers !== 0) {
            $onLine = self::squaresBetween($k, self::lsb($snipers)) & $occ;
            $snipers = $snipers === PHP_INT_MIN ? 0 : $snipers & ($snipers - 1);
            if ($onLine !== 0 && !(self::pop($onLine) !== 0)) {
                $pinned |= $onLine & $pawns;
            }
        }
        $passant = $enPassant < 64 ? 1 << $enPassant : 0;
        while ($pawns !== 0) {
            $from = self::lsb($pawns);
            $pawn = 1 << $from;
            $one = ($white ? $pawn << 8 : (($pawn >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
            $two = ($white ? ($one & ($white ? self::RANK_3 : self::RANK_6)) << 8 : ((($one & ($white ? self::RANK_3 : self::RANK_6)) >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
            $hits = $white ? ((($t2 = $pawn << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($pawn >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $line = ($pinned & $pawn) !== 0 ? self::lineThrough($k, $from) : self::ALL;
            $capture = $hits & $passant & $line;
            $pawns = $pawns === PHP_INT_MIN ? 0 : $pawns & ($pawns - 1);
            if ((($one | $two | ($hits & $b[$other])) & $line & $evade) !== 0) {
                return true;
            }
            // an en passant capture answers the check of the pawn it takes too
            if ($capture !== 0 && ($checking === 0 || (((!$white ? $capture << 8 : (($capture >> 8) & 0xFFFFFFFFFFFFFF)) & $checking) | ($evade & $capture)) !== 0)) {
                return true;
            }
        }
        return false;
    }

    // After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
    // a legal move? With quiet, a move that gives check counts as one that leaves it a move.
    private static function leavesAMove(array $b, int $side, int $from, int $to, int $kind, int $now, bool $two, bool $enPassant, bool $quiet): bool
    {
        $mater = $side ^ self::WHITE;
        $after = array_fill(0, 16, 0);
        $t = 1 << $to;
        $taken = $enPassant ? ($mater === self::WHITE ? $t << 8 : (($t >> 8) & 0xFFFFFFFFFFFFFF)) : $t & $b[$mater];
        for ($i = 0; $i < 16; $i++) {
            $after[$i] = $b[$i];
        }
        $after[$side | $kind] ^= 1 << $from;
        $after[$side] ^= (1 << $from) | $t;
        $after[$mater | self::PAWN] &= ~$taken;
        $after[$mater] &= ~$taken;
        $after[$side | $now] |= $t;
        if (self::canMove($after, $mater, $two ? ($from + $to) >> 1 : 64)) {
            return true;
        }
        return $quiet && (self::attacksOf($after, $side, $after[self::WHITE] | $after[self::BLACK]) & $after[$mater | self::KING]) !== 0;
    }

    // Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
    // quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
    // (false) with a castling right of side's, or where no single move can mend what is open.
    private const PIECE_KINDS = [
        self::KNIGHT, self::BISHOP, self::ROOK, self::QUEEN
    ];
    private static function everyMoveSticks(array $b, int $side, int $castling, int $enPassant, bool $quiet, bool $noneIsRight): bool
    {
        $mater = $side ^ self::WHITE;
        $white = $side === self::WHITE;
        $enemyPawns = $b[$mater | self::PAWN];
        $enemyKing = $b[$mater | self::KING];
        $own = $b[$side];
        $king = $b[$side | self::KING];
        $occ = $b[self::WHITE] | $b[self::BLACK];
        if ($b[$mater] !== ($enemyPawns | $enemyKing)) {
            return false;
        }
        if (($castling & ($white ? 3 : 12)) !== 0) {
            return false;
        }
        $enemyHits = !$white ? ((($t2 = $enemyPawns << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($enemyPawns >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        if (!$quiet && (self::pop(($t26 = (!$white ? $enemyPawns << 8 : (($enemyPawns >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ)) !== 0 || self::pop(($t27 = $enemyHits & $own)) !== 0)) {
            return false;
        }
        $checking = ($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $enemyPawns;
        $check = $checking !== 0;
        $twice = self::pop($checking) !== 0;
        $any = false;
        if ($twice && !$quiet) {
            return false;
        }
        $allowed = !$check ? self::ALL : ($twice ? 0 : $checking);   // in check: the king's steps, and taking the checking pawn
        $k = self::lsb($king);
        $targets = self::KING_FROM[$k] & ~$own & ~$enemyHits & ~self::KING_FROM[self::lsb($enemyKing)];
        while ($targets !== 0) {
            $any = true;
            if (self::leavesAMove($b, $side, $k, self::lsb($targets), self::KING, self::KING, false, false, $quiet)) {
                return false;
            }
            $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
        }
        for ($i = 0; $i < 4; $i++) {
            $kind = self::PIECE_KINDS[$i];
            $pieces = $b[$side | $kind];
            while ($pieces !== 0) {
                $from = self::lsb($pieces);
                $pieces = $pieces === PHP_INT_MIN ? 0 : $pieces & ($pieces - 1);
                $targets = 0;
                if ($kind === self::KNIGHT) {
                    $targets = self::KNIGHT_FROM[$from];
                }
                if ($kind === self::BISHOP || $kind === self::QUEEN) {
                    $targets |= self::bishopFrom($from, $occ);
                }
                if ($kind === self::ROOK || $kind === self::QUEEN) {
                    $targets |= self::rookFrom($from, $occ);
                }
                $targets &= ~$own & $allowed;
                while ($targets !== 0) {
                    $any = true;
                    if (self::leavesAMove($b, $side, $from, self::lsb($targets), $kind, $kind, false, false, $quiet)) {
                        return false;
                    }
                    $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                }
            }
        }
        $passant = $enPassant === self::NO_SQUARE ? 0 : 1 << $enPassant;
        $pawns = $b[$side | self::PAWN];
        if ($check && ($twice || ((!$white ? $passant << 8 : (($passant >> 8) & 0xFFFFFFFFFFFFFF)) & $checking) === 0)) {
            $passant = 0;
        }
        while ($pawns !== 0) {
            $from = self::lsb($pawns);
            $hits = $white ? ((($t2 = (1 << $from) << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (((1 << $from) >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $one = $check ? 0 : ($white ? (1 << $from) << 8 : (((1 << $from) >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
            $two = ($white ? ($one & ($white ? self::RANK_3 : self::RANK_6)) << 8 : ((($one & ($white ? self::RANK_3 : self::RANK_6)) >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
            $pawns = $pawns === PHP_INT_MIN ? 0 : $pawns & ($pawns - 1);
            $targets = $one | $two | ($hits & $b[$mater] & $allowed) | ($hits & $passant);
            while ($targets !== 0) {
                $to = self::lsb($targets);
                $any = true;
                $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                if ($to < 8 || $to > 55) {
                    for ($i = 0; $i < 4; $i++) {
                        if (self::leavesAMove($b, $side, $from, $to, self::PAWN, self::PIECE_KINDS[$i], false, false, $quiet)) {
                            return false;
                        }
                    }
                } else if (self::leavesAMove($b, $side, $from, $to, self::PAWN, self::PAWN, ($two & (1 << $to)) !== 0, ($hits & $passant & (1 << $to)) !== 0, $quiet)) {
                    return false;
                }
            }
        }
        return $any || ($quiet ? $noneIsRight : !$check);
    }

    // The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
    // has none or more than one.
    private static function onlyMove(array $b, int $side): int
    {
        $other = $side ^ self::WHITE;
        $move = -1;
        $white = $side === self::WHITE;
        $pawns = $b[$side | self::PAWN];
        $king = $b[$side | self::KING];
        $occ = $b[self::WHITE] | $b[self::BLACK];
        $k = self::lsb($king);
        $steps = self::KING_FROM[$k] & ~$b[$side];
        if ($steps !== 0) {
            $steps &= ~self::attacksOf($b, $other, $occ & ~$king);
        }
        if (self::pop($steps) !== 0) {
            return -1;
        }
        if ($steps !== 0) {
            $move = $k | (self::lsb($steps) << 6);
        }
        $bishops = $b[$other | self::BISHOP] | $b[$other | self::QUEEN];
        $rooks = $b[$other | self::ROOK] | $b[$other | self::QUEEN];
        $checking = (($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $b[$other | self::PAWN]) | (self::KNIGHT_FROM[$k] & $b[$other | self::KNIGHT]) | self::slidersOn($k, $occ, $bishops, $rooks);
        if (self::pop($checking) !== 0) {
            return $move;
        }
        $evade = $checking === 0 ? self::ALL : self::squaresBetween($k, self::lsb($checking)) | $checking;
        $pinned = 0;
        $snipers = self::snipersOn($k, $bishops, $rooks);
        while ($snipers !== 0) {
            $onLine = self::squaresBetween($k, self::lsb($snipers)) & $occ;
            $snipers = $snipers === PHP_INT_MIN ? 0 : $snipers & ($snipers - 1);
            if ($onLine !== 0 && !(self::pop($onLine) !== 0)) {
                $pinned |= $onLine & $pawns;
            }
        }
        while ($pawns !== 0) {
            $from = self::lsb($pawns);
            $pawn = 1 << $from;
            $one = ($white ? $pawn << 8 : (($pawn >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
            $two = ($white ? ($one & ($white ? self::RANK_3 : self::RANK_6)) << 8 : ((($one & ($white ? self::RANK_3 : self::RANK_6)) >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ;
            $targets = ($one | $two | (($white ? ((($t2 = $pawn << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($pawn >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $b[$other])) & $evade;
            $pawns = $pawns === PHP_INT_MIN ? 0 : $pawns & ($pawns - 1);
            if (($pinned & $pawn) !== 0) {
                $targets &= self::lineThrough($k, $from);
            }
            if ($targets === 0) {
                continue;
            }
            if ($move >= 0 || self::pop($targets) !== 0 || ($targets & (self::RANK_1 | self::RANK_8)) !== 0) {
                return -1;   // a promotion is four moves
            }
            $move = $from | (self::lsb($targets) << 6);
        }
        return $move;
    }

    // The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
    // moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
    // en passant right.
    private static function stalematedOn(array $b, int $side, int $castling, int $flagged): bool
    {
        $mater = $flagged ^ self::WHITE;
        if ($b[$flagged] !== ($b[$flagged | self::PAWN] | $b[$flagged | self::KING])) {
            return false;
        }
        if (($b[$mater | self::KNIGHT] | $b[$mater | self::ROOK] | $b[$mater | self::QUEEN]) !== 0) {
            return false;
        }
        if ($side === $mater) {
            return self::everyMoveSticks($b, $mater, $castling, self::NO_SQUARE, true, false);
        }
        $move = self::onlyMove($b, $flagged);
        if ($move < 0) {
            return false;
        }
        $from = $move & 63;
        $to = $move >> 6;
        $f = 1 << $from;
        $t = 1 << $to;
        $after = array_fill(0, 16, 0);
        for ($i = 0; $i < 16; $i++) {
            $after[$i] = $b[$i];
        }
        $after[$mater | self::PAWN] &= ~$t;
        $after[$mater | self::BISHOP] &= ~$t;
        $after[$mater] &= ~$t;
        $after[$flagged | (($b[$flagged | self::KING] & $f) !== 0 ? self::KING : self::PAWN)] ^= $f | $t;
        $after[$flagged] ^= $f | $t;
        $two = ($b[$flagged | self::PAWN] & $f) !== 0 && ($to === $from + 16 || $from === $to + 16);
        return self::everyMoveSticks($after, $mater, $castling, $two ? ($from + $to) >> 1 : self::NO_SQUARE, true, true);
    }

    // ==== 7. The answers ====

    // No game reaches a board without both kings, or with the two side by side.
    private static function kingsStand(Pieces $p): bool
    {
        if ($p->whiteKing === 0 || $p->blackKing === 0 || self::pop($p->whiteKing) !== 0 || self::pop($p->blackKing) !== 0) {
            return false;
        }
        return (self::zone($p->whiteKing) & $p->blackKing) === 0;
    }

    // The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
    private static function writeBoards(Pieces $p, array &$b): void
    {
        $b[self::WHITE | self::PAWN] = $p->whitePawns;
        $b[self::BLACK | self::PAWN] = $p->blackPawns;
        $b[self::WHITE | self::KING] = $p->whiteKing;
        $b[self::BLACK | self::KING] = $p->blackKing;
        $b[self::WHITE | self::BISHOP] = $p->whiteBishops;
        $b[self::BLACK | self::BISHOP] = $p->blackBishops;
        $b[self::WHITE | self::KNIGHT] = $p->whiteKnights;
        $b[self::BLACK | self::KNIGHT] = $p->blackKnights;
        $b[self::WHITE | self::ROOK] = $p->whiteRooks;
        $b[self::BLACK | self::ROOK] = $p->blackRooks;
        $b[self::WHITE | self::QUEEN] = $p->whiteQueens;
        $b[self::BLACK | self::QUEEN] = $p->blackQueens;
        $b[self::WHITE] = $p->whitePawns | $p->whiteKing | $p->whiteBishops | $p->whiteKnights | $p->whiteRooks | $p->whiteQueens;
        $b[self::BLACK] = $p->blackPawns | $p->blackKing | $p->blackBishops | $p->blackKnights | $p->blackRooks | $p->blackQueens;
    }

    // Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
    // stalemated flagged side.
    private static function provenSides(Pieces $p, int $ask, bool $locks, bool $stalemates): int
    {
        if ($p->enPassant || !self::kingsStand($p)) {
            return 0;
        }
        $b = array_fill(0, 16, 0);
        self::writeBoards($p, $b);
        $side = $p->whiteToMove ? self::WHITE : self::BLACK;
        $castling = ($p->whiteCastles ? 3 : 0) | ($p->blackCastles ? 12 : 0);
        $proven = $locks ? self::lockBoard($b, $side, $castling, $ask) : 0;
        if ($stalemates) {
            if (($ask & ~$proven & self::ASK_WHITE) !== 0 && self::stalematedOn($b, $side, $castling, self::WHITE)) {
                $proven |= self::ASK_WHITE;
            }
            if (($ask & ~$proven & self::ASK_BLACK) !== 0 && self::stalematedOn($b, $side, $castling, self::BLACK)) {
                $proven |= self::ASK_BLACK;
            }
        }
        return $proven;
    }

    // Can White (white = true) or Black never be mated, by the lock detector?
    public static function cannotBeMated(Pieces $p, bool $white): bool
    {
        return self::provenSides($p, $white ? self::ASK_WHITE : self::ASK_BLACK, true, true) !== 0;
    }

    // Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
    public static function neverMated(Pieces $p): int
    {
        return self::provenSides($p, self::ASK_BOTH, true, true);
    }

    // Its two halves, for a program that asks them at different times: the lock, and the last rule, the
    // stalemated flagged side.
    public static function locked(Pieces $p, bool $white): bool
    {
        return self::provenSides($p, $white ? self::ASK_WHITE : self::ASK_BLACK, true, false) !== 0;
    }

    public static function stalematedFlagged(Pieces $p, bool $white): bool
    {
        return self::provenSides($p, $white ? self::ASK_WHITE : self::ASK_BLACK, false, true) !== 0;
    }

    // ==== 8. A FEN's pieces ====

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

    // A letter of the castling field: does it name a right whose king and rook stand in place?
    private static function rightStands(Pieces $p, int $c, bool $white): bool
    {
        $king = $white ? $p->whiteKing & self::RANK_1 : $p->blackKing & self::RANK_8;
        $rooks = $white ? $p->whiteRooks & self::RANK_1 : $p->blackRooks & self::RANK_8;
        if ($king === 0) {
            return false;
        }
        $up = $white ? $c : $c - 32;
        $kingFile = self::lsb($king) & 7;
        while ($rooks !== 0) {
            $file = self::lsb($rooks) & 7;
            $rooks = $rooks === PHP_INT_MIN ? 0 : $rooks & ($rooks - 1);
            if ($up === 75 && $file > $kingFile) {
                return true;
            }
            if ($up === 81 && $file < $kingFile) {
                return true;
            }
            if ($up !== 75 && $up !== 81 && $file === $up - 65 && $file !== $kingFile) {
                return true;
            }
        }
        return false;
    }

    // The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
    // a pawn can capture onto it.
    public static function readFields(Pieces $p, array $text, int $n, int $from): void
    {
        $white = $from >= $n || $text[$from] !== 98;
        $i = self::nextField($text, $n, $from);
        $p->whiteToMove = $white;
        while ($i < $n && $text[$i] !== 32) {
            $c = $text[$i];
            $i++;
            if ($c >= 65 && $c <= 90 && self::rightStands($p, $c, true)) {
                $p->whiteCastles = true;
            }
            if ($c >= 97 && $c <= 122 && self::rightStands($p, $c, false)) {
                $p->blackCastles = true;
            }
        }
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
        $p->enPassant = ($white ? (((($t28 = (($target >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t28 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->whitePawns : (((($t29 = $target << 8) << 1) & ~self::FILE_A) | ((($t29 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->blackPawns) !== 0;
    }
}

/** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
function fromFen(string $fen): Pieces
{
    static $ranks = [];   // the ranks met so far: the men of each kind on them, in the first eight squares
    $i = strcspn($fen, ' ');
    $men = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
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
                    $kind = ['P' => 0, 'p' => 1, 'K' => 2, 'k' => 3, 'B' => 4, 'b' => 5, 'N' => 6, 'n' => 7, 'R' => 8, 'r' => 9, 'Q' => 10, 'q' => 11][$c] ?? 11;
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
     $p->whiteKnights, $p->blackKnights, $p->whiteRooks, $p->blackRooks, $p->whiteQueens, $p->blackQueens] = $men;
    switch (substr($fen, $i, 7)) {
        case ' b - - ': break;
        case ' w - - ': $p->whiteToMove = true; break;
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

/** One half, for a program that asks the two at different times: the lock. */
function locked(Pieces $p, bool $white): bool
{
    return Lock::locked($p, $white);
}

/** The other half, the last rule: the stalemated flagged side. */
function stalematedFlagged(Pieces $p, bool $white): bool
{
    return Lock::stalematedFlagged($p, $white);
}
