<?php
// Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in an array
// filled as it is needed. A set of squares is an int, bit 0 = a1.
declare(strict_types=1);

namespace Mateless;

final class Position
{
    public array $bb;   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
    public int $side = 0;   // the side to move
    public int $enPassant = 0;   // the en passant square, only while a legal capture onto it exists
    public int $halfmove = 0;   // plies since the last capture or pawn move
    public int $castling = 0;   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
    public array $board;   // the man on each square
    public array $rightsAt;   // the rights lost when a man leaves or lands on a square
    public array $castlingRook;   // the square of each right's rook

    public function __construct()
    {
        $this->bb = array_fill(0, 16, 0);
        $this->board = array_fill(0, 64, 0);
        $this->rightsAt = array_fill(0, 64, 0);
        $this->castlingRook = array_fill(0, 4, 0);
    }
}

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
final class Context
{
    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    public int $king = 0;
    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    public int $checks = 0;
    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    public int $evade = 0;
    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    public int $pinned = 0;
}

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
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $wCone = 0;
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $bCone = 0;
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $wKing = 0;
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $bKing = 0;
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $wBish = 0;
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $bBish = 0;
    // What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    // and the squares that boxed men hold.
    public int $boxed = 0;
}

// The memory of the searches; one is enough for any number of them, one after another.
final class Search
{
    public Position $position;
    public array $code;   // of the position a search stands at
    public PositionSet $seen;
    public int $flagged = 0;   // one side: the search's budget left and why it failed
    public int $budget = 0;
    public int $failure = 0;
    public array $budgets;   // both sides at once: the same for each, and the sides whose search failed
    public array $failures;
    public int $dead = 0;
    public int $moves = 0;   // the moves played for the last answer

    public function __construct()
    {
        $this->position = new Position();
        $this->code = array_fill(0, 4, 0);
        $this->seen = new PositionSet();
        $this->budgets = array_fill(0, 2, 0);
        $this->failures = array_fill(0, 2, 0);
    }
}

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
final class Proof
{
    // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
    public bool $proven = false;
    // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
    public int $reason = 0;
    // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
    public int $moves = 0;
}

final class Game
{
    public Position $position;
    public int $result = 0;   // ONGOING until the game ends
    public int $ply = 0;   // plies played
    public int $repetitions = 0;   // how many times the position has occurred
    public int $whiteDownAt = 0;   // the ply at which each side was proven unable to mate, or -1
    public int $blackDownAt = 0;
    public bool $fiftyMoves = false;   // the rules it ends at by itself
    public bool $threefold = false;
    public array $history;   // the codes of the positions since the last capture or pawn move
    public int $length = 0;
    public bool $passantBefore = false;   // of the position before: did an en passant capture stand, a pawn's check?
    public bool $checkBefore = false;
    public Search $search;

    public function __construct()
    {
        $this->position = new Position();
        $this->history = array_fill(0, 640, 0);
        $this->search = new Search();
    }
}

/** A set of positions, each with a small tag. */
final class PositionSet
{
    public array $tags = [];
}

/** The rules, and everything that asks about a position. */
final class Mateless
{
    // ==== 1. Pieces, colours, squares ====

    // A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
    public const BLACK = 0;
    public const WHITE = 8;
    public const PAWN = 1;
    public const KING = 2;
    public const QUEEN = 3;
    public const KNIGHT = 4;
    public const ROOK = 5;
    public const BISHOP = 6;
    public const NO_SQUARE = -1;
    public const MAX_MOVES = 256;

    // A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
    public const FLAG_CASTLE = 1;
    public const FLAG_EN_PASSANT = 2;
    public const FLAG_DOUBLE = 4;
    public const FLAG_PROMOTION = 8;
    private const PROMOTIONS = [
        self::QUEEN, self::ROOK, self::BISHOP, self::KNIGHT
    ];

    // ==== 2. Bitboards ====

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

    // The two squares beside every square of the set.

    // Every square of the set and its eight neighbours.
    private static function zone(int $w): int
    {
        $v = $w | ($w << 8) | (($w >> 8) & 0xFFFFFFFFFFFFFF);
        return $v | (($v << 1) & ~self::FILE_A) | ((($v >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
    }

    // The four diagonal neighbours of every square of the set.

    // What pawns attack: White's north, Black's south.

    // One step the way a side's pawns go.

    // The tables, filled once by buildTables.

    // Magic numbers, found once by random search; building the tables checks every one of them.

    // The squares from sq on in one direction, up to and with the first one of occ.

    // The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.

    private const ROOK_STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1]];
    private const BISHOP_STEPS = [[1, 1], [1, -1], [-1, 1], [-1, -1]];
    private const KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
    private static array $lsbOf = [], $knightFrom = [], $kingFrom = [], $whitePawnFrom = [], $blackPawnFrom = [];
    private static array $rookFrom = [], $bishopFrom = [];   // a slider's attacks, by the men that stand on its lines
    private static array $rookMask = [], $bishopMask = [], $rookOpen = [], $bishopOpen = [];
    private static array $between = [], $lineOf = [];   // [a << 6 | b]: the squares between a and b, the whole line
    private static bool $tablesBuilt = false;

    /** The lowest square of a set that is not empty. */
    private static function lsb(int $w): int
    {
        return $w === PHP_INT_MIN ? 63 : self::$lsbOf[$w & -$w];
    }

    /** The set without its lowest square. */
    private static function pop(int $w): int
    {
        return $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
    }

    private static function shr(int $w, int $n): int
    {
        return $n === 0 ? $w : ($w >> $n) & (PHP_INT_MAX >> ($n - 1));
    }

    private static function count(int $w): int
    {
        for ($n = 0; $w !== 0; $n++) $w = self::pop($w);
        return $n;
    }

    /** The squares a rook or bishop on sq attacks, the board occupied as occ. */
    private static function rays(int $sq, array $steps, int $occ): int
    {
        $w = 0;
        foreach ($steps as [$df, $dr]) {
            for ($f = ($sq & 7) + $df, $r = ($sq >> 3) + $dr; $f >= 0 && $f < 8 && $r >= 0 && $r < 8; $f += $df, $r += $dr) {
                $w |= 1 << 8 * $r + $f;
                if (($occ >> 8 * $r + $f & 1) !== 0) break;
            }
        }
        return $w;
    }

    /** The squares a man on sq hops to by these steps. */
    private static function hops(int $sq, array $steps): int
    {
        $w = 0;
        foreach ($steps as [$df, $dr]) {
            $f = ($sq & 7) + $df;
            $r = ($sq >> 3) + $dr;
            if ($f >= 0 && $f < 8 && $r >= 0 && $r < 8) $w |= 1 << 8 * $r + $f;
        }
        return $w;
    }

    /** The squares on a slider's lines whose men can stop it: all but the last of each. */
    private static function inner(int $sq, array $steps): int
    {
        $w = 0;
        foreach ($steps as $step)
            for ($s = 0; $s < 64; $s++)
                if ((self::rays($sq, [$step], 0) >> $s & 1) !== 0 && self::hops($s, [$step]) !== 0) $w |= 1 << $s;
        return $w;
    }

    private static function rookMiss(int $sq, int $occ): int
    {
        return self::$rookFrom[$sq][$occ & self::$rookMask[$sq]] = self::rays($sq, self::ROOK_STEPS, $occ);
    }

    private static function bishopMiss(int $sq, int $occ): int
    {
        return self::$bishopFrom[$sq][$occ & self::$bishopMask[$sq]] = self::rays($sq, self::BISHOP_STEPS, $occ);
    }

    private static function rookFrom(int $sq, int $occ): int
    {
        return self::$rookFrom[$sq][$occ & self::$rookMask[$sq]] ?? self::rookMiss($sq, $occ);
    }

    private static function bishopFrom(int $sq, int $occ): int
    {
        return self::$bishopFrom[$sq][$occ & self::$bishopMask[$sq]] ?? self::bishopMiss($sq, $occ);
    }

    private static function buildTables(): void
    {
        if (self::$tablesBuilt) return;
        for ($sq = 0; $sq < 64; $sq++) {
            self::$lsbOf[1 << $sq] = $sq;
            self::$knightFrom[$sq] = self::hops($sq, self::KNIGHT_STEPS);
            self::$kingFrom[$sq] = self::hops($sq, [...self::ROOK_STEPS, ...self::BISHOP_STEPS]);
            self::$whitePawnFrom[$sq] = self::hops($sq, [[1, 1], [-1, 1]]);
            self::$blackPawnFrom[$sq] = self::hops($sq, [[1, -1], [-1, -1]]);
            self::$rookFrom[$sq] = [];
            self::$bishopFrom[$sq] = [];
            self::$rookMask[$sq] = self::inner($sq, self::ROOK_STEPS);
            self::$bishopMask[$sq] = self::inner($sq, self::BISHOP_STEPS);
            self::$rookOpen[$sq] = self::rays($sq, self::ROOK_STEPS, 0);
            self::$bishopOpen[$sq] = self::rays($sq, self::BISHOP_STEPS, 0);
        }
        self::$between = self::$lineOf = array_fill(0, 4096, 0);
        $lines = [[[1, 0], [-1, 0]], [[0, 1], [0, -1]], [[1, 1], [-1, -1]], [[1, -1], [-1, 1]]];
        for ($a = 0; $a < 64; $a++) {
            foreach ($lines as $steps) {
                $line = self::rays($a, $steps, 0);
                for ($b = 0; $b < 64; $b++) {
                    if (($line >> $b & 1) === 0) continue;
                    self::$lineOf[$a << 6 | $b] = $line | 1 << $a;
                    self::$between[$a << 6 | $b] = self::rays($a, $steps, 1 << $b) & self::rays($b, $steps, 1 << $a);
                }
            }
        }
        self::$tablesBuilt = true;
    }

    private static function setClear(PositionSet $s): void
    {
        $s->tags = [];
    }

    /** The tag of the position, or -1 when it is not in the set; then it is added with $tag. */
    private static function setPut(PositionSet $s, array $k, int $at, int $tag): int
    {
        $before = $s->tags[$k[$at]] ?? -1;
        if ($before < 0) $s->tags[$k[$at]] = $tag;
        return $before;
    }

    private static function setTag(PositionSet $s, array $k, int $at, int $tag): void
    {
        $s->tags[$k[$at]] = $tag;
    }

    /** The exact code of a position: equal codes are equal positions. */
    private static function writeCode(Position $p, array &$out, int $at): void
    {
        $b = $p->bb;
        $last = $p->side | $p->castling << 4 | ($p->enPassant + 1) << 8;
        $out[$at] = pack('q5', $b[1] | $b[9] | $b[3] | $b[11] | $b[5] | $b[13], $b[2] | $b[10] | $b[3] | $b[11] | $b[6] | $b[14],
            $b[4] | $b[12] | $b[5] | $b[13] | $b[6] | $b[14], $b[self::WHITE], $last);
    }

    private static function sameCode(array $k, int $i, int $j): bool
    {
        return $k[$i] === $k[$j];
    }

    // ==== 3. The position ====

    private static function copyPosition(Position $to, Position $from): void
    {
        $to->side = $from->side;
        $to->enPassant = $from->enPassant;
        $to->halfmove = $from->halfmove;
        $to->castling = $from->castling;
        for ($i = 0; $i < 16; $i++) {
            $to->bb[$i] = $from->bb[$i];
        }
        for ($i = 0; $i < 64; $i++) {
            $to->board[$i] = $from->board[$i];
        }
        for ($i = 0; $i < 64; $i++) {
            $to->rightsAt[$i] = $from->rightsAt[$i];
        }
        for ($i = 0; $i < 4; $i++) {
            $to->castlingRook[$i] = $from->castlingRook[$i];
        }
    }

    // ==== 4. Attacks ====

    // Does colour `by` attack sq, with the board occupied as occ?
    private static function attackedBy(Position $p, int $sq, int $by, int $occ): bool
    {
        $pawn = $by === self::WHITE ? self::$blackPawnFrom[$sq] : self::$whitePawnFrom[$sq];
        if (($pawn & $p->bb[$by | self::PAWN]) !== 0) {
            return true;
        }
        if ((self::$knightFrom[$sq] & $p->bb[$by | self::KNIGHT]) !== 0) {
            return true;
        }
        if ((self::$kingFrom[$sq] & $p->bb[$by | self::KING]) !== 0) {
            return true;
        }
        $queens = $p->bb[$by | self::QUEEN];
        $rooks = $p->bb[$by | self::ROOK] | $queens;
        $bishops = $p->bb[$by | self::BISHOP] | $queens;
        if ((self::$rookOpen[$sq] & $rooks) !== 0 && ((self::$rookFrom[$sq][$occ & self::$rookMask[$sq]] ?? self::rookMiss($sq, $occ)) & $rooks) !== 0) {
            return true;
        }
        return (self::$bishopOpen[$sq] & $bishops) !== 0 && ((self::$bishopFrom[$sq][$occ & self::$bishopMask[$sq]] ?? self::bishopMiss($sq, $occ)) & $bishops) !== 0;
    }

    // Is the side to move in check?
    private static function inCheck(Position $p): bool
    {
        return self::attackedBy($p, self::lsb($p->bb[$p->side | self::KING]), $p->side ^ self::WHITE, $p->bb[self::WHITE] | $p->bb[self::BLACK]);
    }

    // Every square colour `by` attacks, or defends, with the board occupied as occ.
    private static function attacksOf(array $bb, int $by, int $occ): int
    {
        $a = ($by === self::WHITE ? ((($t2 = $bb[$by | self::PAWN] << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($bb[$by | self::PAWN] >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) | self::$kingFrom[self::lsb($bb[$by | self::KING])];
        $n = $bb[$by | self::KNIGHT];
        if ($n !== 0) {
            $one = (($n << 1) & ~self::FILE_A) | ((($n >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $two = (($n << 2) & ~self::FILE_AB) | ((($n >> 2) & 0x3FFFFFFFFFFFFFFF) & ~self::FILE_GH);
            $a |= ($one << 16) | (($one >> 16) & 0xFFFFFFFFFFFF) | ($two << 8) | (($two >> 8) & 0xFFFFFFFFFFFFFF);
        }
        $r = $bb[$by | self::ROOK] | $bb[$by | self::QUEEN];
        while ($r !== 0) {
            $a |= self::rookFrom(self::lsb($r), $occ);
            $r = $r === PHP_INT_MIN ? 0 : $r & ($r - 1);
        }
        $b = $bb[$by | self::BISHOP] | $bb[$by | self::QUEEN];
        while ($b !== 0) {
            $a |= self::bishopFrom(self::lsb($b), $occ);
            $b = $b === PHP_INT_MIN ? 0 : $b & ($b - 1);
        }
        return $a;
    }

    // Is the en passant capture from . to legal for the side to move? (The two pawns leave one rank at once.)
    private static function enPassantLegal(Position $p, int $from, int $to): bool
    {
        $us = $p->side;
        $them = $us ^ self::WHITE;
        $king = self::lsb($p->bb[$us | self::KING]);
        $captured = 1 << ($to ^ 8);
        $occ = (($p->bb[self::WHITE] | $p->bb[self::BLACK]) & ~(1 << $from) & ~$captured) | (1 << $to);
        $pawn = $us === self::WHITE ? self::$whitePawnFrom[$king] : self::$blackPawnFrom[$king];
        if (($pawn & $p->bb[$them | self::PAWN] & ~$captured) !== 0) {
            return false;
        }
        if ((self::$knightFrom[$king] & $p->bb[$them | self::KNIGHT]) !== 0) {
            return false;
        }
        $queens = $p->bb[$them | self::QUEEN];
        if (((self::$rookFrom[$king][$occ & self::$rookMask[$king]] ?? self::rookMiss($king, $occ)) & ($p->bb[$them | self::ROOK] | $queens)) !== 0) {
            return false;
        }
        return ((self::$bishopFrom[$king][$occ & self::$bishopMask[$king]] ?? self::bishopMiss($king, $occ)) & ($p->bb[$them | self::BISHOP] | $queens)) === 0;
    }

    // Can a pawn of the side to move legally capture onto sq en passant?
    private static function canCaptureEnPassant(Position $p, int $sq): bool
    {
        $w = ($p->side === self::WHITE ? self::$blackPawnFrom[$sq] : self::$whitePawnFrom[$sq]) & $p->bb[$p->side | self::PAWN];
        while ($w !== 0) {
            if (self::enPassantLegal($p, self::lsb($w), $sq)) {
                return true;
            }
            $w = $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
        }
        return false;
    }

    // ==== 5. Legal moves ====

    // What the moves of a position have in common: the king to move, how many men check it (2: two or
    // more), the squares that answer a check (all of them when there is none), and the pinned men.
    private static function look(Position $p, Context $c): void
    {
        $us = $p->side;
        $them = $us ^ self::WHITE;
        $king = self::lsb($p->bb[$us | self::KING]);
        $occ = $p->bb[self::WHITE] | $p->bb[self::BLACK];
        $queens = $p->bb[$them | self::QUEEN];
        $rooks = $p->bb[$them | self::ROOK] | $queens;
        $bishops = $p->bb[$them | self::BISHOP] | $queens;
        $pawn = $us === self::WHITE ? self::$whitePawnFrom[$king] : self::$blackPawnFrom[$king];
        $check = (self::$knightFrom[$king] & $p->bb[$them | self::KNIGHT]) | ($pawn & $p->bb[$them | self::PAWN]);
        $pinned = 0;
        $snipers = (self::$rookOpen[$king] & $rooks) | (self::$bishopOpen[$king] & $bishops);
        while ($snipers !== 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
            $s = self::lsb($snipers);
            $onLine = self::$between[($king << 6) | $s] & $occ;
            $snipers = $snipers === PHP_INT_MIN ? 0 : $snipers & ($snipers - 1);
            if ($onLine === 0) {
                $check |= 1 << $s;
            } else if (!(self::pop($onLine) !== 0)) {
                $pinned |= $onLine & $p->bb[$us];
            }
        }
        $c->king = $king;
        $c->pinned = $pinned;
        $c->checks = $check === 0 ? 0 : (self::pop($check) !== 0 ? 2 : 1);
        $c->evade = $check === 0 ? self::ALL : (self::pop($check) !== 0 ? 0 : self::$between[($king << 6) | self::lsb($check)] | $check);
    }

    // Is the way free for the king on `king` to castle with its rook on `rook`?
    private static function castlingOpen(int $occ, int $king, int $rook): bool
    {
        $rank = $king & 56;
        $kingTo = $rank | ($rook > $king ? 6 : 2);
        $rookTo = $rank | ($rook > $king ? 5 : 3);
        $way = self::$between[($king << 6) | $kingTo] | self::$between[($rook << 6) | $rookTo] | (1 << $kingTo) | (1 << $rookTo);
        return ($way & $occ & ~(1 << $king) & ~(1 << $rook)) === 0;
    }

    // And safe? attacks: what the other side attacks, the king off the board; it gives no check.
    private static function castlingSafe(Position $p, int $king, int $rook, int $attacks): bool
    {
        $them = $p->side ^ self::WHITE;
        $rank = $king & 56;
        $kingTo = $rank | ($rook > $king ? 6 : 2);
        $rookTo = $rank | ($rook > $king ? 5 : 3);
        if (((self::$between[($king << 6) | $kingTo] | (1 << $kingTo)) & $attacks) !== 0) {
            return false;
        }
        // the rook may have stood in a rook's way
        $after = (($p->bb[self::WHITE] | $p->bb[self::BLACK]) & ~(1 << $king) & ~(1 << $rook)) | (1 << $kingTo) | (1 << $rookTo);
        return ((self::$rookFrom[$kingTo][$after & self::$rookMask[$kingTo]] ?? self::rookMiss($kingTo, $after)) & ($p->bb[$them | self::ROOK] | $p->bb[$them | self::QUEEN])) === 0;
    }

    // The legal targets of the king of the side to move: its steps and its castlings.
    private static function kingTargets(Position $p, Context $c): int
    {
        $us = $p->side;
        $king = $c->king;
        $occ = $p->bb[self::WHITE] | $p->bb[self::BLACK];
        $targets = self::$kingFrom[$king] & ~$p->bb[$us];
        $castles = 0;
        if ($p->castling !== 0 && $c->checks === 0) {
            $first = $us === self::WHITE ? 0 : 2;
            for ($i = $first; $i < $first + 2; $i++) {
                if ((($p->castling >> $i) & 1) !== 0 && self::castlingOpen($occ, $king, $p->castlingRook[$i])) {
                    $castles |= 1 << $p->castlingRook[$i];
                }
            }
        }
        if (($targets | $castles) === 0) {
            return 0;
        }
        $attacks = self::attacksOf($p->bb, $us ^ self::WHITE, $occ & ~(1 << $king));
        $targets &= ~$attacks;
        while ($castles !== 0) {
            $rook = self::lsb($castles);
            $castles = $castles === PHP_INT_MIN ? 0 : $castles & ($castles - 1);
            if (self::castlingSafe($p, $king, $rook, $attacks)) {
                $targets |= 1 << $rook;
            }
        }
        return $targets;
    }

    // The legal targets of the man on from, a man of the side to move.
    private static function targetsOf(Position $p, int $from, Context $c): int
    {
        $kind = $p->board[$from] & 7;
        $us = $p->side;
        if ($kind === self::KING) {
            return self::kingTargets($p, $c);
        }
        $allowed = $c->evade;
        if (($c->pinned & (1 << $from)) !== 0) {
            $allowed &= self::$lineOf[($c->king << 6) | $from];
        }
        if ($kind === self::PAWN) {
            $white = $us === self::WHITE;
            $empty = ~($p->bb[self::WHITE] | $p->bb[self::BLACK]);
            $one = ($white ? (1 << $from) << 8 : (((1 << $from) >> 8) & 0xFFFFFFFFFFFFFF)) & $empty;
            $two = ($white ? ($one & ($white ? self::RANK_3 : self::RANK_6)) << 8 : ((($one & ($white ? self::RANK_3 : self::RANK_6)) >> 8) & 0xFFFFFFFFFFFFFF)) & $empty;
            $hits = $white ? self::$whitePawnFrom[$from] : self::$blackPawnFrom[$from];
            $targets = ($one | $two | ($hits & $p->bb[$us ^ self::WHITE])) & $allowed;
            if ($p->enPassant !== self::NO_SQUARE && ($hits & (1 << $p->enPassant)) !== 0 && self::enPassantLegal($p, $from, $p->enPassant)) {
                $targets |= 1 << $p->enPassant;
            }
            return $targets;
        }
        $allowed &= ~$p->bb[$us];
        if ($kind === self::KNIGHT) {
            return self::$knightFrom[$from] & $allowed;
        }
        if ($kind === self::BISHOP) {
            return self::bishopFrom($from, $p->bb[self::WHITE] | $p->bb[self::BLACK]) & $allowed;
        }
        if ($kind === self::ROOK) {
            return self::rookFrom($from, $p->bb[self::WHITE] | $p->bb[self::BLACK]) & $allowed;
        }
        return (self::rookFrom($from, $p->bb[self::WHITE] | $p->bb[self::BLACK]) | self::bishopFrom($from, $p->bb[self::WHITE] | $p->bb[self::BLACK])) & $allowed;
    }

    // The flags of the move from . to of a man of this kind.
    private static function flagsOf(Position $p, int $kind, int $from, int $to): int
    {
        if ($kind === self::PAWN) {
            if ($to === $p->enPassant) {
                return self::FLAG_EN_PASSANT;
            }
            if ($to === $from + 16 || $from === $to + 16) {
                return self::FLAG_DOUBLE;
            }
            return $to < 8 || $to > 55 ? self::FLAG_PROMOTION : 0;
        }
        if ($kind === self::KING && ($p->bb[$p->side] & (1 << $to)) !== 0) {
            return self::FLAG_CASTLE;
        }
        return 0;
    }

    // The pawns of the side to move that no move is left to, pins and checks aside.
    private static function stuckPawns(Position $p): int
    {
        if ($p->enPassant !== self::NO_SQUARE) {
            return 0;
        }
        $empty = ~($p->bb[self::WHITE] | $p->bb[self::BLACK]);
        $enemies = $p->bb[$p->side ^ self::WHITE];
        $free = $p->side === self::WHITE ? (($empty >> 8) & 0xFFFFFFFFFFFFFF) | ((($t6 = (($enemies >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t6 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ($empty << 8) | ((($t7 = $enemies << 8) << 1) & ~self::FILE_A) | ((($t7 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        return $p->bb[$p->side | self::PAWN] & ~$free;
    }

    // Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
    // promotion once), and returns how many they are.
    private static function writeMoves(Position $p, array &$out, int $at): int
    {
        $c = new Context();
        self::look($p, $c);
        $n = $at;
        $own = $p->bb[$p->side] & ~self::stuckPawns($p);
        while ($own !== 0) {
            $from = self::lsb($own);
            $kind = $p->board[$from] & 7;
            $targets = self::targetsOf($p, $from, $c);
            $own = $own === PHP_INT_MIN ? 0 : $own & ($own - 1);
            while ($targets !== 0) {
                $to = self::lsb($targets);
                $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                $out[$n] = $from | ($to << 6) | (self::flagsOf($p, $kind, $from, $to) << 12);
                $n++;
            }
        }
        return $n - $at;
    }

    // The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
    public static function legalMoves(Position $p, array &$out): int
    {
        return self::writeMoves($p, $out, 0);
    }

    // How many legal moves there are, each promotion counted.
    private static function countMoves(Position $p): int
    {
        $c = new Context();
        self::look($p, $c);
        $n = 0;
        $own = $p->bb[$p->side];
        $pawns = $p->bb[$p->side | self::PAWN] & ~$c->pinned;
        if ($p->enPassant === self::NO_SQUARE) {   // the pawns that are not pinned, all at once
            $white = $p->side === self::WHITE;
            $empty = ~($p->bb[self::WHITE] | $p->bb[self::BLACK]);
            $enemies = $p->bb[$p->side ^ self::WHITE];
            $last = $white ? self::RANK_8 : self::RANK_1;
            $one = ($white ? $pawns << 8 : (($pawns >> 8) & 0xFFFFFFFFFFFFFF)) & $empty;
            $two = ($white ? ($one & ($white ? self::RANK_3 : self::RANK_6)) << 8 : ((($one & ($white ? self::RANK_3 : self::RANK_6)) >> 8) & 0xFFFFFFFFFFFFFF)) & $empty & $c->evade;
            $up = $white ? $pawns << 8 : (($pawns >> 8) & 0xFFFFFFFFFFFFFF);
            $left = (($up >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H & $enemies & $c->evade;
            $right = ($up << 1) & ~self::FILE_A & $enemies & $c->evade;
            $one &= $c->evade;
            $n = self::count($one) + self::count($two) + self::count($left) + self::count($right);
            if ((($one | $left | $right) & $last) !== 0) {
                $n += 3 * (self::count($one & $last) + self::count($left & $last) + self::count($right & $last));
            }
            $own &= ~$pawns;
        }
        while ($own !== 0) {
            $from = self::lsb($own);
            $targets = self::targetsOf($p, $from, $c);
            $own = $own === PHP_INT_MIN ? 0 : $own & ($own - 1);
            $n += self::count($targets);
            if (($p->board[$from] & 7) === self::PAWN) {
                $n += 3 * self::count($targets & (self::RANK_1 | self::RANK_8));
            }
        }
        return $n;
    }

    // How the side to move stands: PLAYING while it has a legal move.
    public const PLAYING = 0;
    public const STALEMATED = 1;
    public const MATED = 2;
    private static function standing(Position $p): int
    {
        $c = new Context();
        self::look($p, $c);
        $us = $p->side;
        $own = $p->bb[$us];
        $occ = $p->bb[self::WHITE] | $p->bb[self::BLACK];
        if ($c->checks === 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
            $free = ~$c->pinned;
            $pawns = $p->bb[$us | self::PAWN] & $free;
            if ((($us === self::WHITE ? $pawns << 8 : (($pawns >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ) !== 0) {
                return self::PLAYING;
            }
            $w = $p->bb[$us | self::KNIGHT] & $free;
            while ($w !== 0) {
                if ((self::$knightFrom[self::lsb($w)] & ~$own) !== 0) {
                    return self::PLAYING;
                }
                $w = $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
            }
            $w = ($p->bb[$us | self::BISHOP] | $p->bb[$us | self::QUEEN]) & $free;
            while ($w !== 0) {
                if ((self::bishopFrom(self::lsb($w), $occ) & ~$own) !== 0) {
                    return self::PLAYING;
                }
                $w = $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
            }
            $w = ($p->bb[$us | self::ROOK] | $p->bb[$us | self::QUEEN]) & $free;
            while ($w !== 0) {
                if ((self::rookFrom(self::lsb($w), $occ) & ~$own) !== 0) {
                    return self::PLAYING;
                }
                $w = $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
            }
        }
        if (self::kingTargets($p, $c) !== 0) {
            return self::PLAYING;
        }
        if ($c->checks === 2 && $p->enPassant === self::NO_SQUARE) {
            return self::MATED;
        }
        $rest = $own & ~self::stuckPawns($p) & ~(1 << $c->king);
        while ($rest !== 0) {
            if (self::targetsOf($p, self::lsb($rest), $c) !== 0) {
                return self::PLAYING;
            }
            $rest = $rest === PHP_INT_MIN ? 0 : $rest & ($rest - 1);
        }
        return $c->checks > 0 ? self::MATED : self::STALEMATED;
    }

    // ==== 6. Moves made and taken back ====

    // Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
    // unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
    private static function make(Position $p, int $move, int $promotion): int
    {
        $from = $move & 63;
        $to = ($move >> 6) & 63;
        $flags = $move >> 12;
        $us = $p->side;
        $them = $us ^ self::WHITE;
        $man = $p->board[$from];
        $captured = 0;
        $castling = $p->castling;
        $halfmove = $p->halfmove;
        $enPassant = $p->enPassant;
        $f = 1 << $from;
        $t = 1 << $to;
        if (($flags & self::FLAG_CASTLE) !== 0) {
            $rook = $us | self::ROOK;
            $rank = $from & 56;
            $kingTo = $rank | ($to > $from ? 6 : 2);
            $rookTo = $rank | ($to > $from ? 5 : 3);
            $p->bb[$man] ^= $f ^ (1 << $kingTo);
            $p->bb[$rook] ^= $t ^ (1 << $rookTo);
            $p->bb[$us] ^= $f ^ $t ^ (1 << $kingTo) ^ (1 << $rookTo);
            $p->board[$from] = 0;
            $p->board[$to] = 0;
            $p->board[$kingTo] = $man;
            $p->board[$rookTo] = $rook;
            $p->halfmove = $halfmove + 1;
        } else {
            $captured = $p->board[$to];
            if ($captured !== 0) {
                $p->bb[$captured] ^= $t;
                $p->bb[$them] ^= $t;
            } else if (($flags & self::FLAG_EN_PASSANT) !== 0) {
                $p->bb[$them | self::PAWN] ^= 1 << ($to ^ 8);
                $p->bb[$them] ^= 1 << ($to ^ 8);
                $p->board[$to ^ 8] = 0;
            }
            $now = ($flags & self::FLAG_PROMOTION) !== 0 ? $us | $promotion : $man;
            $p->bb[$man] ^= $f;
            $p->bb[$now] ^= $t;
            $p->bb[$us] ^= $f | $t;
            $p->board[$from] = 0;
            $p->board[$to] = $now;
            $p->halfmove = $captured !== 0 || ($man & 7) === self::PAWN ? 0 : $halfmove + 1;
        }
        if ($castling !== 0) {
            $p->castling = $castling & ~($p->rightsAt[$from] | $p->rightsAt[$to]);
        }
        $p->side = $them;
        $p->enPassant = self::NO_SQUARE;
        if (($flags & self::FLAG_DOUBLE) !== 0 && self::canCaptureEnPassant($p, ($from + $to) >> 1)) {
            $p->enPassant = ($from + $to) >> 1;
        }
        return $move | ($man << 16) | ($captured << 20) | ($castling << 24) | (($enPassant + 1) << 28) | ($halfmove << 35);
    }

    // Takes back a move, from what make returned.
    private static function unmake(Position $p, int $undo): void
    {
        $low = $undo & 0x000000000FFFFFFF;
        $from = $low & 63;
        $to = ($low >> 6) & 63;
        $flags = ($low >> 12) & 15;
        $man = ($low >> 16) & 15;
        $captured = ($low >> 20) & 15;
        $them = $p->side;
        $us = $them ^ self::WHITE;
        $f = 1 << $from;
        $t = 1 << $to;
        if (($flags & self::FLAG_CASTLE) !== 0) {
            $rook = $us | self::ROOK;
            $rank = $from & 56;
            $kingTo = $rank | ($to > $from ? 6 : 2);
            $rookTo = $rank | ($to > $from ? 5 : 3);
            $p->bb[$man] ^= $f ^ (1 << $kingTo);
            $p->bb[$rook] ^= $t ^ (1 << $rookTo);
            $p->bb[$us] ^= $f ^ $t ^ (1 << $kingTo) ^ (1 << $rookTo);
            $p->board[$kingTo] = 0;
            $p->board[$rookTo] = 0;
            $p->board[$from] = $man;
            $p->board[$to] = $rook;
        } else {
            $p->bb[$p->board[$to]] ^= $t;
            $p->bb[$man] ^= $f;
            $p->bb[$us] ^= $f | $t;
            $p->board[$from] = $man;
            $p->board[$to] = $captured;
            if ($captured !== 0) {
                $p->bb[$captured] ^= $t;
                $p->bb[$them] ^= $t;
            } else if (($flags & self::FLAG_EN_PASSANT) !== 0) {
                $p->bb[$them | self::PAWN] ^= 1 << ($to ^ 8);
                $p->bb[$them] ^= 1 << ($to ^ 8);
                $p->board[$to ^ 8] = $them | self::PAWN;
            }
        }
        $p->side = $us;
        $p->castling = ($low >> 24) & 15;
        $p->enPassant = ((($undo >> 28) & 0xFFFFFFFFF) & 127) - 1;
        $p->halfmove = (($undo >> 35) & 0x1FFFFFFF);
    }

    // The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
    private static function linesOf(Position $p, int $depth, array &$moves, int $at): int
    {
        if ($depth === 1) {
            return self::countMoves($p);
        }
        $n = self::writeMoves($p, $moves, $at);
        $lines = 0;
        for ($i = $at; $i < $at + $n; $i++) {
            $choices = (($moves[$i] >> 12) & self::FLAG_PROMOTION) !== 0 ? 4 : 1;
            for ($c = 0; $c < $choices; $c++) {
                $undo = self::make($p, $moves[$i], self::PROMOTIONS[$c]);
                $lines += self::linesOf($p, $depth - 1, $moves, $at + self::MAX_MOVES);
                self::unmake($p, $undo);
            }
        }
        return $lines;
    }

    public static function perft(Position $p, int $depth): int
    {
        if ($depth <= 0) {
            return 1;
        }
        $moves = array_fill(0, self::MAX_MOVES * $depth, 0);
        $lines = self::linesOf($p, $depth, $moves, 0);
        return $lines;
    }

    // ==== 7. The code of a position, and sets of positions ====

    // The exact code of a position, four words: three bit planes of the kinds and one of the white men.
    // The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
    // and with Black to move the last word is turned over. Equal codes are equal positions.
    public const WORDS = 4;

    // A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
    // a new generation. A slot is generation << 16 | tag and the four words of the code.
    public const SLOT = 5;
    public const FIRST_BITS = 8;

    // Where in a table of 1 << bits slots the search for a code begins.

    // The slot of the code k[at..]: its own, or the free one where it goes.

    // Twice the slots: the positions move into the other table, under a new generation.

    // The tag of the code, or -1 when it is not in the set; then it is added with `tag`.

    // A new tag for a code of the set.

    // ==== 8. The static tests: the sides that can never be mated ====

    // The side asked about is the one that is to be proven unable to be mated (the flagged side); the
    // other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
    // these bits.
    public const ASK_WHITE = 1;
    public const ASK_BLACK = 2;
    public const ASK_BOTH = 3;

    // The material test: has the mater of `flagged` too little material to mate at all?
    private static function materialTest(Position $p, int $flagged): bool
    {
        $mater = $flagged ^ self::WHITE;
        if (($p->bb[$mater | self::ROOK] | $p->bb[$mater | self::QUEEN]) !== 0) {
            return false;
        }
        $knights = $p->bb[$mater | self::KNIGHT];
        $bishops = $p->bb[$mater | self::BISHOP];
        if (($knights | $bishops) === 0) {
            return $p->bb[$mater | self::PAWN] === 0;
        }
        if (($p->bb[self::WHITE | self::PAWN] | $p->bb[self::BLACK | self::PAWN]) !== 0) {
            return false;
        }
        $ownKnights = $p->bb[$flagged | self::KNIGHT];
        $ownBishops = $p->bb[$flagged | self::BISHOP];
        if ($knights !== 0) {
            return $bishops === 0 && !(self::pop($knights) !== 0) && ($ownKnights | $ownBishops | $p->bb[$flagged | self::ROOK]) === 0;
        }
        $dark = ($bishops & self::DARK_SQUARES) !== 0;
        $light = ($bishops & ~self::DARK_SQUARES) !== 0;
        if ($dark && $light) {
            return false;
        }
        return ($ownKnights | ($ownBishops & ($dark ? ~self::DARK_SQUARES : self::DARK_SQUARES))) === 0;
    }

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
        $last = 0;
        $w = $b;
        while ($w !== $last) {
            $last = $w;
            $w |= (((($t1 = ($w << 8) | (($w >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $m;
        }
        return $w;
    }

    // The squares a man of either side can take on: its king's reach, and on along the pawns' files.

    // Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
    // at most one; the king squares where it may not be used.
    private static function twinSquares(int $b): int
    {
        $dark = $b & self::DARK_SQUARES;
        $light = $b & ~self::DARK_SQUARES;
        return (self::pop($dark) !== 0 ? ~self::DARK_SQUARES : 0) | (self::pop($light) !== 0 ? self::DARK_SQUARES : 0);
    }

    private static function takeCensus(array $b, Census $c): void
    {
        $c->wp = $b[self::WHITE | self::PAWN];
        $c->bp = $b[self::BLACK | self::PAWN];
        $c->wk = $b[self::WHITE | self::KING];
        $c->bk = $b[self::BLACK | self::KING];
        $c->wb = $b[self::WHITE | self::BISHOP];
        $c->bb = $b[self::BLACK | self::BISHOP];
        $c->wTwin = self::twinSquares($c->wb);
        $c->bTwin = self::twinSquares($c->bb);
    }

    // The mating net: can the king asked about be caught by the pawns and bishops of the mater?
    private static function netLeaks(Census $c, Reach $s, int $flagged): bool
    {
        $white = $flagged === self::WHITE;
        $hits = $white ? ((($t1 = ($s->bBish << 8) | (($s->bBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ((($t8 = (($s->bCone >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t8 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t1 = ($s->wBish << 8) | (($s->wBish >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t1 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ((($t9 = $s->wCone << 8) << 1) & ~self::FILE_A) | ((($t9 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        $king = $white ? $s->wKing : $s->bKing;
        $free = ~(($white ? $s->wCone : $s->bCone) | $s->boxed | self::zone($white ? $s->bKing : $s->wKing) | $hits);
        $spare = $free & ~($white ? $s->wBish : $s->bBish);
        $two = (($free << 8) | (($free >> 8) & 0xFFFFFFFFFFFFFF)) & ((($free << 1) & ~self::FILE_A) | ((($free >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~($white ? $c->wTwin : $c->bTwin);
        return ($hits & $king & ~((($spare << 1) & ~self::FILE_A) | ((($spare >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | ($spare << 8) | (($spare >> 8) & 0xFFFFFFFFFFFFFF) | $two)) !== 0;
    }

    // Of the sides in ask, those whose king the net can catch.
    private static function netLeaksTo(Census $c, Reach $s, int $ask): int
    {
        $leaks = 0;
        if (($ask & self::ASK_WHITE) !== 0 && self::netLeaks($c, $s, self::WHITE)) {
            $leaks |= self::ASK_WHITE;
        }
        if (($ask & self::ASK_BLACK) !== 0 && self::netLeaks($c, $s, self::BLACK)) {
            $leaks |= self::ASK_BLACK;
        }
        return $leaks;
    }

    // Can a pawn promote, or a pawn capture a pawn?

    // One pass of the lock detector: walls . fixed pawns . the kings' reaches . the squares they take on
    // . walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static function lockLevel(Census $c, Reach $out): bool
    {
        $wp = $c->wp;
        $bp = $c->bp;
        if (((($t10 = self::fillNorth($wp, ~($bp & ~$c->wk))) & self::RANK_8) | (($t11 = self::fillSouth($bp, ~($wp & ~$c->bk))) & self::RANK_1) | ((((($t10 << 1) & ~self::FILE_A) | ((($t10 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $t11)) !== 0) {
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
            $w = self::fillKing($wKing, ~($wf | ((($t12 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t12 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)));
            $b = self::fillKing($bKing, ~($bf | ((($t13 = $wf << 8) << 1) & ~self::FILE_A) | ((($t13 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)));
            $bt = ($t14 = $bTake | $b) | ((self::fillSouth($t14 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t15 = $wTake | $w) | (self::fillNorth($t15 & ~$wWall, ~$wWall) << 8);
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
            $wBish = self::fillBishops($wBish, ~($wFixed | $bFixed));
            $bBish = self::fillBishops($bBish, ~($wFixed | $bFixed));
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

    // Of the sides in ask, those the lock detector proves. Kings, pawns and bishops only, no en passant
    // square, no two bishops of one side on one colour.
    private static function lockTest(Position $p, int $ask): int
    {
        if ($p->enPassant !== self::NO_SQUARE) {
            return 0;
        }
        $pieces = $p->bb[self::WHITE | self::KNIGHT] | $p->bb[self::WHITE | self::ROOK] | $p->bb[self::WHITE | self::QUEEN] | $p->bb[self::BLACK | self::KNIGHT] | $p->bb[self::BLACK | self::ROOK] | $p->bb[self::BLACK | self::QUEEN];
        if ($pieces !== 0) {
            return 0;
        }
        $c = new Census();
        self::takeCensus($p->bb, $c);
        if (($c->wTwin | $c->bTwin) !== 0) {
            return 0;
        }
        $s = new Reach();
        if (!self::lockLevel($c, $s)) {
            return 0;
        }
        return $ask & ~self::netLeaksTo($c, $s, $ask);
    }

    // Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
    // detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
    public const TEST_MATERIAL = 1;
    public const TEST_LOCK = 2;
    public const TEST_BOTH = 3;

    // Of the sides in ask, those the static tests in `tests` prove.
    private static function staticTests(Position $p, int $ask, int $tests): int
    {
        $proven = 0;
        if (($tests & self::TEST_MATERIAL) !== 0) {
            if (($ask & self::ASK_WHITE) !== 0 && self::materialTest($p, self::WHITE)) {
                $proven |= self::ASK_WHITE;
            }
            if (($ask & self::ASK_BLACK) !== 0 && self::materialTest($p, self::BLACK)) {
                $proven |= self::ASK_BLACK;
            }
        }
        if (($tests & self::TEST_LOCK) !== 0 && ($ask & ~$proven) !== 0) {
            $proven |= self::lockTest($p, $ask & ~$proven);
        }
        return $proven;
    }

    // Is the side to move in a pawn's check?

    // ==== 11. The searches ====

    // The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
    // to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
    // met before, and where the static tests prove the side.
    public const DOMINO_PLIES = 3;
    public const DOMINO_MOVES = 10;

    // What a proof rests on, or why there is none.
    public const MATERIAL = 0;
    public const LOCK = 1;
    public const DOMINO = 2;
    public const STUCK = 3;
    public const DEEP = 4;
    public const RULES = 5;
    public const MATE = 6;
    public const HORIZON = 7;
    public const BUDGET = 8;
    public const NOTHING = 9;
    public const REASON_NAMES = [
        "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
    ];

    // The memory of the searches; one is enough for any number of them, one after another.

    // The static tests that a move can change, asked after it while no en passant square stands.
    private static function testsAfter(Position $p, bool $checked, int $kind, int $to, int $flags): int
    {
        $capture = ($p->board[$to] !== 0 && ($flags & self::FLAG_CASTLE) === 0) || ($flags & self::FLAG_EN_PASSANT) !== 0;
        $tests = $capture || ($flags & self::FLAG_PROMOTION) !== 0 ? self::TEST_MATERIAL : 0;
        if ($capture || $kind === self::PAWN || $p->enPassant !== self::NO_SQUARE || $checked) {
            $tests |= self::TEST_LOCK;
        }
        return $tests;
    }

    private static function fails(Search $s, int $why): bool
    {
        $s->failure = $why;
        return false;
    }

    private static function domino(Search $s, int $depth, int $tests): bool
    {
        $p = $s->position;
        self::writeCode($p, $s->code, 0);
        if (self::setPut($s->seen, $s->code, 0, 0) >= 0) {
            return true;   // met before: looked at there
        }
        if ($tests !== 0 && self::staticTests($p, $s->flagged === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK, $tests) !== 0) {
            return true;
        }
        if ($depth === 0) {
            $stands = self::standing($p);
            if ($stands === self::PLAYING) {
                return self::fails($s, self::HORIZON);
            }
            return $stands === self::MATED && $p->side === $s->flagged ? self::fails($s, self::MATE) : true;
        }
        $c = new Context();
        self::look($p, $c);
        $checked = $c->checks > 0 && (($p->side === self::WHITE ? ((($t2 = $p->bb[$p->side | self::KING] << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($p->bb[$p->side | self::KING] >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->bb[($p->side ^ self::WHITE) | self::PAWN]) !== 0;
        $any = false;
        $own = $p->bb[$p->side] & ~self::stuckPawns($p);
        while ($own !== 0) {
            $from = self::lsb($own);
            $kind = $p->board[$from] & 7;
            $targets = self::targetsOf($p, $from, $c);
            $own = $own === PHP_INT_MIN ? 0 : $own & ($own - 1);
            if ($targets !== 0) {
                $any = true;
            }
            while ($targets !== 0) {
                $to = self::lsb($targets);
                $flags = self::flagsOf($p, $kind, $from, $to);
                $choices = ($flags & self::FLAG_PROMOTION) !== 0 ? 4 : 1;
                $next = self::testsAfter($p, $checked, $kind, $to, $flags);
                $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                for ($i = 0; $i < $choices; $i++) {
                    if ($s->budget <= 0) {
                        return self::fails($s, self::BUDGET);
                    }
                    $s->budget--;
                    $undo = self::make($p, $from | ($to << 6) | ($flags << 12), self::PROMOTIONS[$i]);
                    $ok = self::domino($s, $depth - 1, $p->enPassant === self::NO_SQUARE ? $next : 0);
                    self::unmake($p, $undo);
                    if (!$ok) {
                        return false;
                    }
                }
            }
        }
        return !$any && $p->side === $s->flagged && $c->checks > 0 ? self::fails($s, self::MATE) : true;
    }

    // The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
    // stands as before when it is done.
    private static function run(Search $s, int $flagged, int $plies, int $budget): bool
    {
        self::setClear($s->seen);
        $s->flagged = $flagged;
        $s->budget = $budget;
        $s->failure = self::NOTHING;
        return self::domino($s, $plies, 0);
    }

    // Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
    // keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
    private static function failBoth(Search $s, int $sides, int $why): void
    {
        $m = $sides & ~$s->dead;
        if (($m & self::ASK_WHITE) !== 0) {
            $s->failures[0] = $why;
        }
        if (($m & self::ASK_BLACK) !== 0) {
            $s->failures[1] = $why;
        }
        $s->dead |= $m;
    }

    // One more move for the sides in live: those that can pay for it.
    private static function pay(Search $s, int $live): int
    {
        $spent = 0;
        for ($i = 0; $i < 2; $i++) {
            if ((($live >> $i) & 1) === 0) {
                continue;
            }
            if ($s->budgets[$i] <= 0) {
                $spent |= 1 << $i;
            } else {
                $s->budgets[$i]--;
            }
        }
        if ($spent !== 0) {
            self::failBoth($s, $spent, self::BUDGET);
        }
        return $live & ~$spent;
    }

    private static function dominoBoth(Search $s, int $depth, int $live, int $tests): void
    {
        $p = $s->position;
        self::writeCode($p, $s->code, 0);
        $met = self::setPut($s->seen, $s->code, 0, $live);
        if ($met >= 0) {
            $live &= ~$met;
            if ($live === 0) {
                return;
            }
            self::setTag($s->seen, $s->code, 0, $met | $live);
        }
        if ($tests !== 0) {
            $live &= ~self::staticTests($p, $live, $tests);
        }
        if ($live === 0) {
            return;
        }
        $mated = $p->side === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK;
        if ($depth === 0) {
            $stands = self::standing($p);
            if ($stands === self::PLAYING) {
                self::failBoth($s, $live, self::HORIZON);
            } else if ($stands === self::MATED) {
                self::failBoth($s, $live & $mated, self::MATE);
            }
            return;
        }
        $c = new Context();
        self::look($p, $c);
        $checked = $c->checks > 0 && (($p->side === self::WHITE ? ((($t2 = $p->bb[$p->side | self::KING] << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($p->bb[$p->side | self::KING] >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->bb[($p->side ^ self::WHITE) | self::PAWN]) !== 0;
        $any = false;
        $own = $p->bb[$p->side] & ~self::stuckPawns($p);
        while ($own !== 0) {
            $from = self::lsb($own);
            $kind = $p->board[$from] & 7;
            $targets = self::targetsOf($p, $from, $c);
            $own = $own === PHP_INT_MIN ? 0 : $own & ($own - 1);
            if ($targets !== 0) {
                $any = true;
            }
            while ($targets !== 0) {
                $to = self::lsb($targets);
                $flags = self::flagsOf($p, $kind, $from, $to);
                $choices = ($flags & self::FLAG_PROMOTION) !== 0 ? 4 : 1;
                $next = self::testsAfter($p, $checked, $kind, $to, $flags);
                $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                for ($i = 0; $i < $choices; $i++) {
                    $live = self::pay($s, $live);
                    if ($live === 0) {
                        return;
                    }
                    $undo = self::make($p, $from | ($to << 6) | ($flags << 12), self::PROMOTIONS[$i]);
                    self::dominoBoth($s, $depth - 1, $live, $p->enPassant === self::NO_SQUARE ? $next : 0);
                    self::unmake($p, $undo);
                    $live &= ~$s->dead;
                    if ($live === 0) {
                        return;
                    }
                }
            }
        }
        if (!$any && $c->checks > 0) {
            self::failBoth($s, $live & $mated, self::MATE);
        }
    }

    // Of the sides in ask, those the searches from p prove.
    private static function runBoth(Search $s, Position $p, int $ask, int $plies, int $budget): int
    {
        self::copyPosition($s->position, $p);
        if ($ask === self::ASK_WHITE || $ask === self::ASK_BLACK) {
            $proven = self::run($s, $ask === self::ASK_WHITE ? self::WHITE : self::BLACK, $plies, $budget);
            $s->failures[$ask >> 1] = $s->failure;
            return $proven ? $ask : 0;
        }
        self::setClear($s->seen);
        $s->budgets[0] = $budget;
        $s->budgets[1] = $budget;
        $s->failures[0] = self::NOTHING;
        $s->failures[1] = self::NOTHING;
        $s->dead = 0;
        self::dominoBoth($s, $plies, $ask, 0);
        return $ask & ~$s->dead;
    }

    // ==== 12. The ladder ====

    // An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
    private static function answer(Search $s, bool $proven, int $reason): Proof
    {
        $a = new Proof();
        $a->proven = $proven;
        $a->reason = $reason;
        $a->moves = $s->moves;
        return $a;
    }

    // Can White (white = true) or Black never be mated from p, whatever legal moves are played?
    public static function cannotBeMated(Search $s, Position $p, bool $white): Proof
    {
        $flagged = $white ? self::WHITE : self::BLACK;
        $s->moves = 0;
        if (self::materialTest($p, $flagged)) {
            return self::answer($s, true, self::MATERIAL);
        }
        if (self::lockTest($p, $flagged === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK) !== 0) {
            return self::answer($s, true, self::LOCK);
        }
        self::copyPosition($s->position, $p);
        $proven = self::run($s, $flagged, self::DOMINO_PLIES, self::DOMINO_MOVES);
        $s->moves = self::DOMINO_MOVES - $s->budget;
        if ($proven) {
            return self::answer($s, true, self::DOMINO);
        }
        return self::answer($s, false, $s->failure);
    }

    // ==== 13. Reading a FEN ====

    // Why a FEN is refused; 0: it is read.
    public const READ = 0;
    public const SYNTAX = 1;
    public const KINGS = 2;
    public const PAWN_RANK = 3;
    public const OPPONENT_IN_CHECK = 4;
    public const PAWNS = 5;
    public const PIECES = 6;
    public const PROMOTED = 7;
    public const CAPTURES = 8;
    public const CHECKS = 9;
    private const FEN_ERRORS = [
        "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
    ];

    // Puts a man (or 0) on a square and returns the one that was there.
    private static function put(Position $p, int $sq, int $man): int
    {
        $before = $p->board[$sq];
        if ($before !== 0) {
            $p->bb[$before] ^= 1 << $sq;
            $p->bb[$before & self::WHITE] ^= 1 << $sq;
        }
        if ($man !== 0) {
            $p->bb[$man] |= 1 << $sq;
            $p->bb[$man & self::WHITE] |= 1 << $sq;
        }
        $p->board[$sq] = $man;
        return $before;
    }

    // Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
    // pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
    // side has lost men.
    private static function materialProblem(Position $p): int
    {
        for ($i = 0; $i < 2; $i++) {
            $us = $i === 0 ? self::WHITE : self::BLACK;
            $pawns = self::count($p->bb[$us | self::PAWN]);
            $bishops = $p->bb[$us | self::BISHOP];
            $extra = (($t16 = self::count($p->bb[$us | self::QUEEN])) > 1 ? $t16 - 1 : 0) + (($t17 = self::count($p->bb[$us | self::ROOK])) > 2 ? $t17 - 2 : 0) + (($t18 = self::count($p->bb[$us | self::KNIGHT])) > 2 ? $t18 - 2 : 0) + (($t19 = self::count($bishops & self::DARK_SQUARES)) > 1 ? $t19 - 1 : 0) + (($t20 = self::count($bishops & ~self::DARK_SQUARES)) > 1 ? $t20 - 1 : 0);
            if ($pawns > 8) {
                return self::PAWNS;
            }
            if (self::count($p->bb[$us]) > 16) {
                return self::PIECES;
            }
            if ($extra > 8 - $pawns) {
                return self::PROMOTED;
            }
        }
        $fewest = array_fill(0, 9, 0);   // [j]: the fewest file changes for the pawns so far, from the first j starting files
        for ($i = 0; $i < 2; $i++) {
            $us = $i === 0 ? self::WHITE : self::BLACK;
            $pawnFile = self::FILE_A;
            for ($j = 0; $j < 9; $j++) {
                $fewest[$j] = 0;
            }
            for ($file = 0; $file < 8; $file++) {
                $n = self::count($p->bb[$us | self::PAWN] & $pawnFile);
                $pawnFile = $pawnFile << 1;
                for ($one = 0; $one < $n; $one++) {
                    $left = $fewest[0];
                    $fewest[0] = 99;
                    for ($j = 1; $j < 9; $j++) {
                        $away = $file > $j - 1 ? $file - ($j - 1) : $j - 1 - $file;
                        $here = $left + $away;
                        $left = $fewest[$j];
                        $fewest[$j] = $here < $fewest[$j - 1] ? $here : $fewest[$j - 1];
                    }
                }
            }
            if ($fewest[8] > 16 - self::count($p->bb[$us ^ self::WHITE])) {
                return self::CAPTURES;
            }
        }
        return self::READ;
    }

    // The men that check the king on `king`, of colour by.
    private static function checkers(Position $p, int $king, int $by): int
    {
        $occ = $p->bb[self::WHITE] | $p->bb[self::BLACK];
        $queens = $p->bb[$by | self::QUEEN];
        return (($by === self::WHITE ? self::$blackPawnFrom[$king] : self::$whitePawnFrom[$king]) & $p->bb[$by | self::PAWN]) | (self::$knightFrom[$king] & $p->bb[$by | self::KNIGHT]) | ((self::$rookFrom[$king][$occ & self::$rookMask[$king]] ?? self::rookMiss($king, $occ)) & ($p->bb[$by | self::ROOK] | $queens)) | ((self::$bishopFrom[$king][$occ & self::$bishopMask[$king]] ?? self::bishopMiss($king, $occ)) & ($p->bb[$by | self::BISHOP] | $queens));
    }

    // Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
    private static function safeWith(Position $p, int $a, int $manA, int $b, int $manB, int $c, int $manC): bool
    {
        $oldA = self::put($p, $a, $manA);
        $oldB = self::put($p, $b, $manB);
        $oldC = $c >= 0 ? self::put($p, $c, $manC) : 0;
        $safe = !self::inCheck($p);
        if ($c >= 0) {
            self::put($p, $c, $oldC);
        }
        self::put($p, $b, $oldB);
        self::put($p, $a, $oldA);
        return $safe;
    }

    // Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
    private static function answersAll(int $king, int $checking, int $s, int $filled): bool
    {
        $rest = $checking & ~(1 << $s);
        while ($rest !== 0) {
            if ((self::$between[($king << 6) | self::lsb($rest)] & $filled) === 0) {
                return false;
            }
            $rest = $rest === PHP_INT_MIN ? 0 : $rest & ($rest - 1);
        }
        return true;
    }

    // Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
    // back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
    // the halfmove clock running.
    private static function checkExplained(Position $p, int $enPassant, bool $quiet): bool
    {
        $side = $p->side;
        $mover = $side ^ self::WHITE;
        $king = self::lsb($p->bb[$side | self::KING]);
        $white = $mover === self::WHITE;
        $up = $white ? 8 : -8;
        $first = $white ? 0 : 7;
        if ($enPassant !== self::NO_SQUARE) {
            return self::safeWith($p, $enPassant - $up, $mover | self::PAWN, $enPassant + $up, 0, -1, 0);
        }
        $checking = self::checkers($p, $king, $mover);
        $all = $p->bb[$mover];
        $empty = ~($p->bb[self::WHITE] | $p->bb[self::BLACK]);
        // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
        // pawn that promoted: each only if one is missing
        $missing = self::count($p->bb[$side]) < 16;
        $passant = $missing && self::count($p->bb[$side | self::PAWN]) < 8;
        $promoted = self::count($p->bb[$mover | self::PAWN]) < 8;
        $taken = $missing && !$quiet ? $side | self::KNIGHT : 0;
        while ($all !== 0) {
            $s = self::lsb($all);
            $man = $p->board[$s];
            $kind = $man & 7;
            $file = $s & 7;
            $rank = $white ? $s >> 3 : 7 - ($s >> 3);
            $one = $s - $up;
            $all = $all === PHP_INT_MIN ? 0 : $all & ($all - 1);
            // a pawn's advance or capture
            if (!$quiet && ($kind === self::PAWN ? $rank >= 2 : $promoted && $kind !== self::KING && $rank === 7)) {
                $free = ($empty & (1 << $one)) !== 0;
                if ($free && self::answersAll($king, $checking, $s, 1 << $one) && self::safeWith($p, $one, $mover | self::PAWN, $s, 0, -1, 0)) {
                    return true;
                }
                if ($free && $kind === self::PAWN && $rank === 3 && ($empty & (1 << ($one - $up))) !== 0 && self::answersAll($king, $checking, $s, 1 << ($one - $up)) && self::safeWith($p, $one - $up, $mover | self::PAWN, $s, 0, -1, 0)) {
                    return true;
                }
                for ($sideStep = -1; $sideStep <= 1; $sideStep += 2) {
                    $x = $one + $sideStep;
                    if ($file + $sideStep < 0 || $file + $sideStep > 7 || ($empty & (1 << $x)) === 0) {
                        continue;
                    }
                    if ($taken !== 0 && self::answersAll($king, $checking, $s, 1 << $x) && self::safeWith($p, $x, $mover | self::PAWN, $s, $taken, -1, 0)) {
                        return true;
                    }
                    if ($kind === self::PAWN && $passant && $rank === 5 && $free && self::answersAll($king, $checking, $s, (1 << $x) | (1 << $one)) && self::safeWith($p, $x, $mover | self::PAWN, $s, 0, $one, $side | self::PAWN)) {
                        return true;
                    }
                }
            }
            if ($kind === self::PAWN) {
                continue;
            }
            $from = self::$kingFrom[$s];   // a piece's move
            if ($kind === self::KNIGHT) {
                $from = self::$knightFrom[$s];
            }
            if ($kind === self::BISHOP) {
                $from = self::bishopFrom($s, $p->bb[self::WHITE] | $p->bb[self::BLACK]);
            }
            if ($kind === self::ROOK) {
                $from = self::rookFrom($s, $p->bb[self::WHITE] | $p->bb[self::BLACK]);
            }
            if ($kind === self::QUEEN) {
                $from = self::rookFrom($s, $p->bb[self::WHITE] | $p->bb[self::BLACK]) | self::bishopFrom($s, $p->bb[self::WHITE] | $p->bb[self::BLACK]);
            }
            $from &= $empty;
            while ($from !== 0) {
                $x = self::lsb($from);
                $from = $from === PHP_INT_MIN ? 0 : $from & ($from - 1);
                if (self::answersAll($king, $checking, $s, 1 << $x) && self::safeWith($p, $x, $man, $s, $taken, -1, 0)) {
                    return true;
                }
            }
            if ($kind === self::KING && $rank === 0 && ($file === 2 || $file === 6)) {   // castling, from any two files
                $rook = $file === 6 ? $s - 1 : $s + 1;
                if ($p->board[$rook] !== ($mover | self::ROOK)) {
                    continue;
                }
                for ($kingFile = 1; $kingFile < 7; $kingFile++) {
                    for ($rookFile = 0; $rookFile < 8; $rookFile++) {
                        $a = 8 * $first + $kingFile;
                        $b = 8 * $first + $rookFile;
                        if ($rookFile === $kingFile || ($file === 6) !== ($rookFile > $kingFile)) {
                            continue;
                        }
                        if ((((1 << $a) | (1 << $b)) & ~($empty | (1 << $s) | (1 << $rook))) !== 0) {
                            continue;
                        }
                        if (!self::answersAll($king, $checking, $rook, (1 << $a) | (1 << $b))) {
                            continue;
                        }
                        self::put($p, $s, 0);
                        self::put($p, $rook, 0);
                        self::put($p, $a, $man);
                        self::put($p, $b, $mover | self::ROOK);
                        $safe = !self::inCheck($p);
                        self::put($p, $a, 0);
                        self::put($p, $b, 0);
                        self::put($p, $s, $man);
                        self::put($p, $rook, $mover | self::ROOK);
                        if ($safe) {
                            return true;
                        }
                    }
                }
            }
        }
        return false;
    }

    // A letter of a FEN: the man it stands for, or 0.
    private static function manOf(int $letter): int
    {
        $small = $letter | 32;
        $colour = $letter === $small ? self::BLACK : self::WHITE;
        if ($small === 112) {
            return $colour | self::PAWN;
        }
        if ($small === 110) {
            return $colour | self::KNIGHT;
        }
        if ($small === 98) {
            return $colour | self::BISHOP;
        }
        if ($small === 114) {
            return $colour | self::ROOK;
        }
        if ($small === 113) {
            return $colour | self::QUEEN;
        }
        if ($small === 107) {
            return $colour | self::KING;
        }
        return 0;
    }

    // The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
    // board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
    // have given: both colours start alike.
    private static function readCastling(Position $p, array $text, int $from, int $to): void
    {
        $kingFile = -1;
        $rookFiles = array_fill(0, 2, 0);
        $rookFiles[0] = -1;
        $rookFiles[1] = -1;
        $p->castling = 0;
        for ($i = $from; $i < $to; $i++) {
            $letter = $text[$i] | 32;
            $white = $letter !== $text[$i];
            $us = $white ? self::WHITE : self::BLACK;
            $first = $white ? 0 : 56;
            $king = self::lsb($p->bb[$us | self::KING]) - $first;
            $file = -1;
            if ($text[$i] === 45 || $king < 0 || $king > 7) {
                continue;
            }
            $rooks = $p->bb[$us | self::ROOK];
            if ($letter === 107) {
                for ($f = $king + 1; $f < 8; $f++) {
                    if (($rooks & (1 << ($first + $f))) !== 0) {
                        $file = $f;
                    }
                }
            } else if ($letter === 113) {
                for ($f = $king - 1; $f >= 0; $f--) {
                    if (($rooks & (1 << ($first + $f))) !== 0) {
                        $file = $f;
                    }
                }
            } else if ($letter >= 97 && $letter <= 104 && ($rooks & (1 << ($first + $letter - 97))) !== 0) {
                $file = $letter - 97;
            }
            if ($file < 0) {
                continue;
            }
            $wing = $file > $king ? 0 : 1;
            if (($kingFile >= 0 && $kingFile !== $king) || ($rookFiles[$wing] >= 0 && $rookFiles[$wing] !== $file)) {
                continue;
            }
            $kingFile = $king;
            $rookFiles[$wing] = $file;
            $right = ($white ? 0 : 2) + $wing;
            $p->castling |= 1 << $right;
            $p->castlingRook[$right] = $first + $file;
        }
        for ($sq = 0; $sq < 64; $sq++) {
            $p->rightsAt[$sq] = 0;
        }
        if ($kingFile >= 0) {
            $p->rightsAt[$kingFile] = 3;
            $p->rightsAt[56 + $kingFile] = 12;
        }
        for ($wing = 0; $wing < 2; $wing++) {
            if ($rookFiles[$wing] < 0) {
                continue;
            }
            $p->rightsAt[$rookFiles[$wing]] = 1 << $wing;
            $p->rightsAt[56 + $rookFiles[$wing]] = 4 << $wing;
        }
    }

    // A number, at most 9999, or -1 when something else than a digit is in it.
    private static function readNumber(array $text, int $from, int $to): int
    {
        $n = 0;
        if ($to === $from + 1 && $text[$from] === 45) {
            return 0;
        }
        for ($i = $from; $i < $to; $i++) {
            if ($text[$i] < 48 || $text[$i] > 57) {
                return -1;
            }
            $n = 10 * $n + ($text[$i] - 48);
            if ($n > 9999) {
                $n = 9999;
            }
        }
        return $n;
    }

    private static function castlingLetter(int $letter): bool
    {
        $small = $letter | 32;
        return ($small >= 97 && $small <= 104) || $small === 107 || $small === 113;
    }

    // Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
    private static function readFenBytes(Position $p, array $text, int $n, bool $strict): int
    {
        $start = array_fill(0, 6, 0);
        $end = array_fill(0, 6, 0);
        $fields = 0;
        $i = 0;
        self::buildTables();
        for ($f = 0; $f < 6; $f++) {   // the fields; those after the side to move may be missing
            $start[$f] = 0;
            $end[$f] = 0;
        }
        while ($i < $n && $fields < 6) {
            while ($i < $n && ($text[$i] === 32 || ($text[$i] >= 9 && $text[$i] <= 13))) {
                $i++;
            }
            if ($i === $n) {
                break;
            }
            $start[$fields] = $i;
            while ($i < $n && $text[$i] !== 32 && ($text[$i] < 9 || $text[$i] > 13)) {
                $i++;
            }
            $end[$fields] = $i;
            $fields++;
        }
        if ($fields < 2) {
            return self::SYNTAX;
        }
        // the board
        for ($k = 0; $k < 16; $k++) {
            $p->bb[$k] = 0;
        }
        for ($sq = 0; $sq < 64; $sq++) {
            $p->board[$sq] = 0;
        }
        $rank = 7;
        $file = 0;
        for ($k = $start[0]; $k < $end[0]; $k++) {
            $letter = $text[$k];
            if ($letter === 47) {
                if ($file !== 8 || $rank === 0) {
                    return self::SYNTAX;
                }
                $rank--;
                $file = 0;
            } else if ($letter >= 49 && $letter <= 56) {
                $file += $letter - 48;
            } else {
                $man = self::manOf($letter);
                if ($man === 0 || $file > 7) {
                    return self::SYNTAX;
                }
                self::put($p, 8 * $rank + $file, $man);
                $file++;
            }
        }
        if ($file !== 8 || $rank !== 0) {
            return self::SYNTAX;
        }
        // the other fields
        if ($end[1] - $start[1] !== 1 || ($text[$start[1]] !== 119 && $text[$start[1]] !== 98)) {
            return self::SYNTAX;
        }
        $white = $text[$start[1]] === 119;
        $rights = $end[2] - $start[2] > 1 || ($fields > 2 && $text[$start[2]] !== 45);
        if ($rights) {
            for ($k = $start[2]; $k < $end[2]; $k++) {
                if (!self::castlingLetter($text[$k])) {
                    return self::SYNTAX;
                }
            }
        }
        $square = self::NO_SQUARE;
        if ($end[3] - $start[3] === 2) {
            $f = $text[$start[3]] - 97;
            $r = $text[$start[3] + 1] - 49;
            if (!($f >= 0 && $f < 8 && $r >= 0 && $r < 8)) {
                return self::SYNTAX;
            }
            $square = 8 * $r + $f;
        } else if ($fields > 3 && ($end[3] - $start[3] !== 1 || $text[$start[3]] !== 45)) {
            return self::SYNTAX;
        }
        $p->side = $white ? self::WHITE : self::BLACK;
        $p->enPassant = self::NO_SQUARE;
        $p->halfmove = self::readNumber($text, $start[4], $end[4]);
        if ($p->halfmove < 0 || self::readNumber($text, $start[5], $end[5]) < 0) {
            return self::SYNTAX;
        }
        if (self::count($p->bb[self::WHITE | self::KING]) !== 1 || self::count($p->bb[self::BLACK | self::KING]) !== 1) {
            return self::KINGS;
        }
        if ((($p->bb[self::WHITE | self::PAWN] | $p->bb[self::BLACK | self::PAWN]) & (self::RANK_1 | self::RANK_8)) !== 0) {
            return self::PAWN_RANK;
        }
        self::readCastling($p, $text, $start[2], $end[2]);
        // the en passant square stands only behind a pawn that has just advanced two squares
        $up = $white ? 8 : -8;
        if ($square !== self::NO_SQUARE) {
            $stands = ($square >> 3) === ($white ? 5 : 2) && $p->halfmove === 0 && $p->board[$square] === 0;
            if (!$stands || $p->board[$square + $up] !== 0 || $p->board[$square - $up] !== (($p->side ^ self::WHITE) | self::PAWN)) {
                $square = self::NO_SQUARE;
            }
        }
        if (self::attackedBy($p, self::lsb($p->bb[($p->side ^ self::WHITE) | self::KING]), $p->side, $p->bb[self::WHITE] | $p->bb[self::BLACK])) {
            return self::OPPONENT_IN_CHECK;
        }
        if ($strict) {
            $problem = self::materialProblem($p);
            if ($problem !== self::READ) {
                return $problem;
            }
            if ($square !== self::NO_SQUARE && !self::checkExplained($p, $square, false)) {
                $square = self::NO_SQUARE;
            }
            if ($square === self::NO_SQUARE && self::inCheck($p) && ($p->halfmove === 0 || !self::checkExplained($p, self::NO_SQUARE, true))) {
                if (!self::checkExplained($p, self::NO_SQUARE, false)) {
                    return self::CHECKS;
                }
                $p->halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
            }
        }
        if ($square !== self::NO_SQUARE && self::canCaptureEnPassant($p, $square)) {
            $p->enPassant = $square;
        }
        return self::READ;
    }

    // ==== 14. A game ====

    // How a game stands.
    public const ONGOING = 0;
    public const WHITE_MATES = 1;
    public const BLACK_MATES = 2;
    public const STALEMATE = 3;
    public const SEVENTY_FIVE_MOVES = 4;
    public const FIVEFOLD = 5;
    public const DEAD_POSITION = 6;
    public const WHITE_ON_TIME = 7;
    public const BLACK_ON_TIME = 8;
    public const WHITE_BY_RESIGNATION = 9;
    public const BLACK_BY_RESIGNATION = 10;
    public const DRAW_ON_TIME = 11;
    public const DRAW_ON_RESIGNATION = 12;
    public const FIFTY_MOVES = 13;
    public const THREEFOLD = 14;
    public const RESULT_NAMES = [
        "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
        "dead position", "white wins on time", "black wins on time", "white wins by resignation",
        "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
    ];
    public const MAX_HISTORY = 160;

    // A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
    // fiftyMoves and at threefold repetition with threefold; and at a dead position.

    // Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
    private static function lowerFlags(Game $g, int $tests): void
    {
        $p = $g->position;
        $s = $g->search;
        $ask = ($g->blackDownAt < 0 ? self::ASK_WHITE : 0) | ($g->whiteDownAt < 0 ? self::ASK_BLACK : 0);
        if ($ask === 0) {
            return;
        }
        $proven = $tests !== 0 ? self::staticTests($p, $ask, $tests) : 0;
        if (($ask & ~$proven) !== 0) {
            $open = $ask & ~$proven;
            $proven |= self::runBoth($s, $p, $open, self::DOMINO_PLIES, self::DOMINO_MOVES);
        }
        if (($proven & self::ASK_BLACK) !== 0) {
            $g->whiteDownAt = $g->ply;
        }
        if (($proven & self::ASK_WHITE) !== 0) {
            $g->blackDownAt = $g->ply;
        }
    }

    // How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
    private static function judge(Game $g, int $tests): void
    {
        $p = $g->position;
        $stands = self::standing($p);
        if ($stands !== self::PLAYING) {
            $g->result = $stands === self::STALEMATED ? self::STALEMATE : ($p->side === self::WHITE ? self::BLACK_MATES : self::WHITE_MATES);
            return;
        }
        self::lowerFlags($g, $tests);
        if ($p->halfmove >= ($g->fiftyMoves ? 100 : 150)) {
            $g->result = $g->fiftyMoves ? self::FIFTY_MOVES : self::SEVENTY_FIVE_MOVES;
        } else if ($g->repetitions >= ($g->threefold ? 3 : 5)) {
            $g->result = $g->threefold ? self::THREEFOLD : self::FIVEFOLD;
        } else if ($g->whiteDownAt >= 0 && $g->blackDownAt >= 0) {
            $g->result = self::DEAD_POSITION;
        }
        $g->passantBefore = $p->enPassant !== self::NO_SQUARE;
        $g->checkBefore = (($p->side === self::WHITE ? ((($t2 = $p->bb[$p->side | self::KING] << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($p->bb[$p->side | self::KING] >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $p->bb[($p->side ^ self::WHITE) | self::PAWN]) !== 0;
    }

    private static function gameOpen(Game $g, Position $p, bool $fiftyMoves, bool $threefold): void
    {
        self::copyPosition($g->position, $p);
        $g->result = self::ONGOING;
        $g->ply = 0;
        $g->repetitions = 1;
        $g->whiteDownAt = -1;
        $g->blackDownAt = -1;
        $g->fiftyMoves = $fiftyMoves;
        $g->threefold = $threefold;
        $g->length = 1;
        self::writeCode($p, $g->history, 0);
        self::judge($g, self::TEST_BOTH);
    }

    // Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
    // false when it is not legal or the game is over.
    public static function gamePlay(Game $g, int $from, int $to, int $promotion): bool
    {
        $p = $g->position;
        if ($g->result !== self::ONGOING || $from < 0 || $from > 63 || $to < 0 || $to > 63) {
            return false;
        }
        if (($p->bb[$p->side] & (1 << $from)) === 0) {
            return false;
        }
        $c = new Context();
        self::look($p, $c);
        if ((self::targetsOf($p, $from, $c) & (1 << $to)) === 0) {
            return false;
        }
        $flags = self::flagsOf($p, $p->board[$from] & 7, $from, $to);
        $promotes = ($flags & self::FLAG_PROMOTION) !== 0;
        if ($promotes !== ($promotion !== 0) || ($promotes && $promotion !== self::QUEEN && $promotion !== self::ROOK && $promotion !== self::BISHOP && $promotion !== self::KNIGHT)) {
            return false;
        }
        self::make($p, $from | ($to << 6) | ($flags << 12), $promotion);
        $g->ply++;
        // a position before a capture or a pawn move can never come back
        if ($p->halfmove === 0) {
            $g->length = 0;
        }
        if ($g->length === self::MAX_HISTORY) {
            for ($i = self::WORDS; $i < self::MAX_HISTORY * self::WORDS; $i++) {
                $g->history[$i - self::WORDS] = $g->history[$i];
            }
            $g->length--;
        }
        $now = self::WORDS * $g->length;
        self::writeCode($p, $g->history, $now);
        $g->length++;
        $g->repetitions = 1;
        for ($i = $now - 2 * self::WORDS; $i >= 0; $i -= 8) {
            if (self::sameCode($g->history, $i, $now)) {
                $g->repetitions++;
            }
        }
        $tests = $p->halfmove === 0 ? self::TEST_BOTH : ($g->passantBefore || $g->checkBefore ? self::TEST_LOCK : 0);
        self::judge($g, $p->enPassant !== self::NO_SQUARE ? 0 : $tests);
        return true;
    }

    // May the player to move claim a draw (the 50-move rule or threefold repetition)?
    public static function gameCanClaim(Game $g): bool
    {
        return $g->result === self::ONGOING && ($g->position->halfmove >= 100 || $g->repetitions >= 3);
    }

    // The result if the flag of White (white = true) or Black falls now, or that side resigns.
    public static function gameVerdict(Game $g, bool $white, bool $resigns): int
    {
        if ($g->result !== self::ONGOING) {
            return $g->result;
        }
        if (($white ? $g->blackDownAt : $g->whiteDownAt) >= 0) {
            return $resigns ? self::DRAW_ON_RESIGNATION : self::DRAW_ON_TIME;
        }
        if ($white) {
            return $resigns ? self::BLACK_BY_RESIGNATION : self::BLACK_ON_TIME;
        }
        return $resigns ? self::WHITE_BY_RESIGNATION : self::WHITE_ON_TIME;
    }

    // ==== 15. The rest of the interface ====

    /** Reads a FEN. Throws an InvalidArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
        "pieces", "promo", "captures" or "checks" (the last five only when strict). */
    public static function readFen(string $fen, bool $strict = true): Position
    {
        $p = new Position();
        $why = self::readFenBytes($p, array_values(unpack('C*', $fen)), strlen($fen), $strict);
        if ($why !== self::READ) throw new \InvalidArgumentException(self::FEN_ERRORS[$why]);
        return $p;
    }

    /** Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
        fiftyMoves and at threefold repetition with threefold; and at a dead position. */
    public static function newGame(Position $p, bool $fiftyMoves = false, bool $threefold = false): Game
    {
        $g = new Game();
        self::gameOpen($g, $p, $fiftyMoves, $threefold);
        return $g;
    }
}
