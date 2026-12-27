<?php
// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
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
    public int $side = 0;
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

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
final class Family
{
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wp = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $bp = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wall = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wKing = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $bKing = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wTake = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $bTake = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wBish = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $bBish = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wCone = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $bCone = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $wFixed = 0;
    // A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    // squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
    public int $bFixed = 0;
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
final class Boxes
{
    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    public int $wx = 0;
    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    public int $bx = 0;
    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    public int $wSteps = 0;
    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    public int $bSteps = 0;
    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    public bool $wkHolds = false;
    // Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    // another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    // it only stands in the way.
    public bool $bkHolds = false;
}

final class Region
{
    public bool $started = false;
    public int $wp = 0;   // the pawns
    public int $bp = 0;
    public int $mater = 0;   // helpers: how many men besides the king the side asked about has
    public int $helpers = 0;
    public int $kings = 0;   // where the king asked about may stand
    public int $depth = 0;   // the tables go this many moves deep
    public int $stamp = 0;   // what is stamped lower belongs to a region before this one
    public array $made = [];   // [index * 64 + square]: the stamp of the man's rows of tables
    public array $reach = [];   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
    public array $hits = [];   // and what it may then attack
    public array $attack = [];   // [index * 64 + square]: what it attacks from there
    public array $moves = [];   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
    public array $slot = [];   // [k * 64 + square]: the square's number in the net on k
    public array $flight = [];   // [k * 9 + number]: the other way round
    public array $net = [];   // [k]: the squares of the net on k
    public array $whole = [];   // [k]: the mask of them all
    // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
    public array $frontAt = [];
    public array $fronts = [];   // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
    public int $firstFront = 0;
    public int $frontsUsed = 0;
    public int $frontsSize = 0;
    // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
    public array $places = [];
    public array $placeSlots = [];   // their hash table: firstPlace + number, or less for a free slot
    public int $firstPlace = 0;
    public int $placesUsed = 0;
    public int $placesSize = 0;
    public array $gapAt = [];   // [placement * 64 + k]: where in gaps the list for a mate on k begins
    public array $gaps = [];   // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
    public int $gapsUsed = 0;
    public int $gapsSize = 0;
}

final class Clock
{
    public array $regions;   // the last region of each mater: 0 Black, 1 White
    public Region $region;
    public array $materIndex;   // the men on the board now, but the pawns
    public array $materSquare;
    public int $materMen = 0;
    public array $helperIndex;
    public array $helperSquare;
    public int $helpers = 0;
    public int $king = 0;
    public array $pushes;   // by colour: where its pawns can step, what they attack, the pawns worth taking
    public array $pawnsHit;
    public array $prey;
    public array $pawnTakes;   // can one of its pawns take a pawn; is a man worth taking
    public array $victim;
    public array $found;   // the list being made; no way of this many moves or more can add to it
    public int $foundCount = 0;
    public int $limit = 0;
    public array $front;   // the men's fronts, and all that the men from each on can cover
    public array $beyond;

    public function __construct()
    {
        $this->regions = [new Region(), new Region()];
        $this->materIndex = array_fill(0, 16, 0);
        $this->materSquare = array_fill(0, 16, 0);
        $this->helperIndex = array_fill(0, 16, 0);
        $this->helperSquare = array_fill(0, 16, 0);
        $this->pushes = array_fill(0, 2, 0);
        $this->pawnsHit = array_fill(0, 2, 0);
        $this->prey = array_fill(0, 2, 0);
        $this->pawnTakes = array_fill(0, 2, false);
        $this->victim = array_fill(0, 16, false);
        $this->found = array_fill(0, 256, 0);
        $this->front = array_fill(0, 16, 0);
        $this->beyond = array_fill(0, 17, 0);
    }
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
    public PositionSet $drawn;   // the positions where the repetition rule ends the game
    public bool $useDrawn = false;   // are there any; does the search running now stop at them
    public bool $heedDrawn = false;
    public Clock $clock;
    public Position $rulePosition;   // the search under a move rule
    public PositionSet $ruleSeen;   // positions met, with their clocks; exits proven
    public PositionSet $ruleDead;
    public array $ruleTargets;
    public array $ruleFrom;
    public int $ruleFlagged = 0;
    public int $ruleBudget = 0;
    public int $ruleFailure = 0;
    public int $moveRule = 0;
    public bool $bounded = false;   // no castling rights left
    public int $moves = 0;   // the moves played for the last answer

    public function __construct()
    {
        $this->position = new Position();
        $this->code = array_fill(0, 4, 0);
        $this->seen = new PositionSet();
        $this->budgets = array_fill(0, 2, 0);
        $this->failures = array_fill(0, 2, 0);
        $this->drawn = new PositionSet();
        $this->clock = new Clock();
        $this->rulePosition = new Position();
        $this->ruleSeen = new PositionSet();
        $this->ruleDead = new PositionSet();
        $this->ruleTargets = array_fill(0, 768, 0);
        $this->ruleFrom = array_fill(0, 768, 0);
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
    private static array $bitsIn = [];   // how many bits a number below 512 has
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
        for ($i = 0; $i < 512; $i++) self::$bitsIn[$i] = self::count($i);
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

    private static function setHas(PositionSet $s, array $k, int $at): bool
    {
        return isset($s->tags[$k[$at]]);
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

    // The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
    // square (0: none), and the level fails if it can move after all.

    // The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
    // ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
    // enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
    // `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
    // squares it can never step to; block: squares a bishop's line never crosses.
    private static function stalemateGuard(int $taken, int $reach, int $shut, int $enemyKing, bool $enemyBishops, int $block): int
    {
        $guard = 0;
        while ($taken !== 0) {
            $sq = self::lsb($taken);
            $pawn = 1 << $sq;
            $near = self::$kingFrom[$sq];
            $from = $near & $enemyKing;
            $kings = $reach & ~($near | $pawn);
            $closed = $shut | $near | $pawn;
            $held = true;
            $taken = $taken === PHP_INT_MIN ? 0 : $taken & ($taken - 1);
            while ($kings !== 0 && $held) {
                $k = self::lsb($kings);
                $kings = $kings === PHP_INT_MIN ? 0 : $kings & ($kings - 1);
                if ((self::$kingFrom[$k] & ~$closed) !== 0) {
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
        $steps = self::$kingFrom[self::lsb($king)] & ~$own & ~(!$white ? ((($t2 = $pawns << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($pawns >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~self::$kingFrom[self::lsb($enemy)];
        if ($steps === 0 || ((!$white ? ((($t2 = $checking << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($checking >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $own) !== 0) {
            return $king;
        }
        return $steps;
    }

    // One level of the lock detector: walls . fixed pawns . the kings' reaches . the squares they take on
    // . walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
    // structure leaks whichever side is asked about, otherwise the sets the net reads.
    private static function lockLevel(Census $c, int $frozen, Reach $out): bool
    {
        $wp = $c->wp;
        $bp = $c->bp;
        $wk = $c->wk;
        $bk = $c->bk;
        $whiteFrozen = $frozen === $wk;
        $blackFrozen = $frozen === $bk;
        if (((($t10 = self::fillNorth($wp, ~(($bp & ~$wk) | $frozen))) & self::RANK_8) | (($t11 = self::fillSouth($bp, ~(($wp & ~$bk) | $frozen))) & self::RANK_1) | ((((($t10 << 1) & ~self::FILE_A) | ((($t10 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $t11)) !== 0) {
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
            $bHits = ((($t12 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t12 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $wHits = ((($t13 = $wf << 8) << 1) & ~self::FILE_A) | ((($t13 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $w = self::fillKing($wKing, ~($wf | $bHits | $nearBlack));
            $b = self::fillKing($bKing, ~($bf | $wHits | $nearWhite));
            if (($whiteFrozen && $w !== $wk) || ($blackFrozen && $b !== $bk)) {
                return false;   // the frozen king can move
            }
            $bt = ($t14 = $bTake | $b) | ((self::fillSouth($t14 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t15 = $wTake | $w) | (self::fillNorth($t15 & ~$wWall, ~$wWall) << 8);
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
            $wKing = self::fillKing($wSeed, ~($wFixed | ((($t16 = (($bFixed >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t16 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearBlack | ($bp & $bGuard)));
            $bKing = self::fillKing($bSeed, ~($bFixed | ((($t17 = $wFixed << 8) << 1) & ~self::FILE_A) | ((($t17 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearWhite | ($wp & $wGuard)));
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

    // Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
    // them: the reachable positions fall into three families by what the pair has done: A, neither has
    // moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
    // one does. With k pairs there are 3^k families, each started from the ones a step before it.
    public const MAX_PAIRS = 3;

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
        if (((($t18 = self::fillNorth($wp, ~(($bp & ~$g->wTake) | $wall))) & self::RANK_8) | (($t19 = self::fillSouth($bp, ~(($wp & ~$g->bTake) | $wall))) & self::RANK_1) | ((((($t18 << 1) & ~self::FILE_A) | ((($t18 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) << 8) & $t19)) !== 0) {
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
            $w = self::fillKing($wKing, ~($wf | ((($t20 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t20 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearBlack));
            $b = self::fillKing($bKing, ~($bf | ((($t21 = $wf << 8) << 1) & ~self::FILE_A) | ((($t21 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearWhite));
            if (($whiteFrozen && $w !== $wk) || ($blackFrozen && $b !== $bk)) {
                return false;
            }
            $bt = ($t22 = $bTake | $b) | ((self::fillSouth($t22 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t23 = $wTake | $w) | (self::fillNorth($t23 & ~$wWall, ~$wWall) << 8);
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
            $wBish = self::fillBishops($wBish, ~($wFixed | $bFixed));
            $bBish = self::fillBishops($bBish, ~($wFixed | $bFixed));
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
            $steps |= self::$knightFrom[self::lsb($knights)];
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
            $w = self::fillKing($wKing, ~($wf | ((($t24 = (($bf >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t24 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearBlack | $wBoxed | $wStill));
            $b = self::fillKing($bKing, ~($bf | ((($t25 = $wf << 8) << 1) & ~self::FILE_A) | ((($t25 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) | $nearWhite | $bBoxed | $bStill));
            $wb = self::fillBishops($wBish, ~($wf | $bf));
            $bb = self::fillBishops($bBish, ~($wf | $bf));
            $bt = ($t26 = $bTake | $b) | ((self::fillSouth($t26 & ~$bWall, ~$bWall) >> 8) & 0xFFFFFFFFFFFFFF);
            $wt = ($t27 = $wTake | $w) | (self::fillNorth($t27 & ~$wWall, ~$wWall) << 8);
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
        $held = $c->wp | $c->bp | ((($t28 = ($c->wp << 8) | (($c->bp >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t28 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        $open = $ask;
        $s = new Reach();
        for ($i = 0; $i < 3; $i++) {
            if ($open === 0) {
                break;
            }
            $frozen = $i === 0 ? 0 : ($i === 1 ? $wk : $bk);
            $own = $i === 1 ? $x->wx | $c->wb : $x->bx | $c->bb;
            if ($frozen !== 0 && (self::$kingFrom[self::lsb($frozen)] & ~($held | $own)) !== 0) {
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
        $near = self::$kingFrom[self::lsb($enemyKing)];
        $steps = self::$kingFrom[self::lsb($king)] & ~$pawns & ~$enemyHits & ~$near;
        $check = ($king & $enemyHits) !== 0;
        if ($check && $steps === 0) {
            return false;   // mated now
        }
        $stays = $pushes !== 0 && !$check;   // a pawn moves instead: the king stays
        if ($steps === 0 && !$stays) {
            return true;   // stalemate now
        }
        $covered = $stays ? self::$kingFrom[self::lsb($king)] : self::ALL;   // next to the king wherever it goes
        $m = $steps;
        while ($m !== 0) {
            $covered &= self::$kingFrom[self::lsb($m)];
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

    // The forced step: kings and pawns only, the side to move in a pawn's check, and one legal move, its king's step.
    // Every line goes through it, so the lock of the position after it, written to `after`, proves this one.
    private static function forcedStep(array $b, int $side, array &$after): bool
    {
        $them = $side ^ self::WHITE;
        $white = $side === self::WHITE;
        $king = $b[$side | self::KING];
        $own = $b[$side | self::PAWN];
        $enemies = $b[$them | self::PAWN];
        $checking = ($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $enemies;
        if ($checking === 0) {
            return false;
        }
        $step = self::$kingFrom[self::lsb($king)] & ~$own & ~(!$white ? ((($t2 = $enemies << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($enemies >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & ~self::$kingFrom[self::lsb($b[$them | self::KING])];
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

    // The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
    private static function lockBoard(array $b, int $side, int $castling, int $ask): int
    {
        $bishops = $b[self::WHITE | self::BISHOP] | $b[self::BLACK | self::BISHOP];
        $simple = $b[self::WHITE | self::PAWN] | $b[self::BLACK | self::PAWN] | $b[self::WHITE | self::KING] | $b[self::BLACK | self::KING] | $bishops;
        if (($b[self::WHITE] | $b[self::BLACK]) !== $simple) {
            return self::rookOrQueenFree($b) ? 0 : self::boxedTest($b, $side, $castling, $ask);
        }
        if ($bishops === 0) {
            $after = array_fill(0, 16, 0);
            if (self::forcedStep($b, $side, $after)) {
                return self::lockBoard($after, $side ^ self::WHITE, 0, $ask);
            }
        }
        $c = new Census();
        self::takeCensus($b, $side, $c);
        $held = $c->wp | $c->bp | ((($t29 = ($c->wp << 8) | (($c->bp >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t29 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        $gaps = ($c->wp << 8) & (($c->bp >> 8) & 0xFFFFFFFFFFFFFF) & ~($c->wp | $c->bp);
        $pairs = $gaps === 0 ? 0 : self::count($gaps);
        $open = $ask;
        $s = new Reach();
        for ($i = 0; $i < 3; $i++) {
            if ($open === 0) {
                break;
            }
            $frozen = $i === 0 ? 0 : ($i === 1 ? $c->wk : $c->bk);
            if ($frozen !== 0 && (self::$kingFrom[self::lsb($frozen)] & ~$held) !== 0) {
                continue;
            }
            if ($pairs > 0) {
                $open &= ~self::pairsLevel($c, $gaps, $pairs, $frozen, $open);
            } else {
                if (self::lockLevel($c, $frozen, $s)) {
                    $open = self::netLeaksTo($c, $s, $open);
                }
            }
        }
        if (($open & ($side === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK)) !== 0 && $bishops === 0 && self::materStuck($b, $side)) {
            $open &= ~($side === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK);
        }
        return $ask & ~$open;
    }

    private static function lockTest(Position $p, int $ask): int
    {
        if ($p->enPassant !== self::NO_SQUARE) {
            return 0;
        }
        return self::lockBoard($p->bb, $p->side, $p->castling, $ask);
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

    // ==== 9. The stuck mater and the stalemated side, move by move ====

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
        $steps = self::$kingFrom[$k] & ~$b[$mover];
        if ($steps !== 0 && ($steps & ~self::attacksOf($b, $other, $occ & ~$king)) !== 0) {
            return true;
        }
        if ($pawns === 0) {
            return false;
        }
        $bishops = $b[$other | self::BISHOP] | $b[$other | self::QUEEN];
        $rooks = $b[$other | self::ROOK] | $b[$other | self::QUEEN];
        $checking = (($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $b[$other | self::PAWN]) | (self::$knightFrom[$k] & $b[$other | self::KNIGHT]) | ((self::$bishopFrom[$k][$occ & self::$bishopMask[$k]] ?? self::bishopMiss($k, $occ)) & $bishops) | ((self::$rookFrom[$k][$occ & self::$rookMask[$k]] ?? self::rookMiss($k, $occ)) & $rooks);
        if (self::pop($checking) !== 0) {
            return false;
        }
        $evade = $checking === 0 ? self::ALL : self::$between[($k << 6) | self::lsb($checking)] | $checking;
        $pinned = 0;
        $snipers = (self::$bishopOpen[$k] & $bishops) | (self::$rookOpen[$k] & $rooks);
        while ($snipers !== 0) {
            $onLine = self::$between[($k << 6) | self::lsb($snipers)] & $occ;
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
            $line = ($pinned & $pawn) !== 0 ? self::$lineOf[($k << 6) | $from] : self::ALL;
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

    // After the move from . to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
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
        if (!$quiet && (self::pop(($t30 = (!$white ? $enemyPawns << 8 : (($enemyPawns >> 8) & 0xFFFFFFFFFFFFFF)) & ~$occ)) !== 0 || self::pop(($t31 = $enemyHits & $own)) !== 0)) {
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
        $targets = self::$kingFrom[$k] & ~$own & ~$enemyHits & ~self::$kingFrom[self::lsb($enemyKing)];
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
                    $targets = self::$knightFrom[$from];
                }
                if ($kind === self::BISHOP || $kind === self::QUEEN) {
                    $targets |= (self::$bishopFrom[$from][$occ & self::$bishopMask[$from]] ?? self::bishopMiss($from, $occ));
                }
                if ($kind === self::ROOK || $kind === self::QUEEN) {
                    $targets |= (self::$rookFrom[$from][$occ & self::$rookMask[$from]] ?? self::rookMiss($from, $occ));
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

    // The stuck mater, for the side to move.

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
        $steps = self::$kingFrom[$k] & ~$b[$side];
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
        $checking = (($white ? ((($t2 = $king << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($king >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H)) & $b[$other | self::PAWN]) | (self::$knightFrom[$k] & $b[$other | self::KNIGHT]) | ((self::$bishopFrom[$k][$occ & self::$bishopMask[$k]] ?? self::bishopMiss($k, $occ)) & $bishops) | ((self::$rookFrom[$k][$occ & self::$rookMask[$k]] ?? self::rookMiss($k, $occ)) & $rooks);
        if (self::pop($checking) !== 0) {
            return $move;
        }
        $evade = $checking === 0 ? self::ALL : self::$between[($k << 6) | self::lsb($checking)] | $checking;
        $pinned = 0;
        $snipers = (self::$bishopOpen[$k] & $bishops) | (self::$rookOpen[$k] & $rooks);
        while ($snipers !== 0) {
            $onLine = self::$between[($k << 6) | self::lsb($snipers)] & $occ;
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
                $targets &= self::$lineOf[($k << 6) | $from];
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
    // moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds?
    private static function stalematedSide(Position $p, int $flagged): bool
    {
        $b = $p->bb;
        $mater = $flagged ^ self::WHITE;
        if ($b[$flagged] !== ($b[$flagged | self::PAWN] | $b[$flagged | self::KING])) {
            return false;
        }
        if (($b[$mater | self::KNIGHT] | $b[$mater | self::ROOK] | $b[$mater | self::QUEEN]) !== 0) {
            return false;
        }
        if ($p->enPassant !== self::NO_SQUARE) {
            return false;
        }
        if ($p->side === $mater) {
            return self::everyMoveSticks($b, $mater, $p->castling, self::NO_SQUARE, true, false);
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
        return self::everyMoveSticks($after, $mater, $p->castling, $two ? ($from + $to) >> 1 : self::NO_SQUARE, true, true);
    }

    // Of the sides in ask not yet in proven, those it proves, with proven.
    private static function stalematedSides(Position $p, int $ask, int $proven): int
    {
        $open = $ask & ~$proven;
        if (($open & self::ASK_WHITE) !== 0 && self::stalematedSide($p, self::WHITE)) {
            $proven |= self::ASK_WHITE;
        }
        if (($open & self::ASK_BLACK) !== 0 && self::stalematedSide($p, self::BLACK)) {
            $proven |= self::ASK_BLACK;
        }
        return $proven;
    }

    // ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

    // Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
    // men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
    // (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
    // as if only the pawns stood on the board, and the king asked about helps.
    public const MAX_LEFT = 40;
    public const LEVELS = 21;
    public const FAR = 63;
    public const EXACT_MEN = 4;
    public const MAX_PLACES = 8192;

    // The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
    // on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
    public const MATER_KING = 7;
    public const OTHER_KING = 0;

    // The region of one pawn structure and one mater.
    public const PLACE = 5;
    private static function regionStart(Region $r): void
    {
        $r->started = true;
        $r->mater = -1;
        $r->stamp = 0;
        $r->made = array_fill(0, 512, 0);
        $r->reach = array_fill(0, 512 * self::LEVELS, 0);
        $r->hits = array_fill(0, 512 * self::LEVELS, 0);
        $r->attack = array_fill(0, 512, 0);
        $r->moves = array_fill(0, 512 * 64, 0);
        $r->slot = array_fill(0, 4096, 0);
        $r->flight = array_fill(0, 64 * 9, 0);
        $r->net = array_fill(0, 64, 0);
        $r->whole = array_fill(0, 64, 0);
        $r->frontAt = array_fill(0, 512 * 64, 0);
        $r->frontsUsed = 1;
        $r->frontsSize = 4096;
        $r->fronts = array_fill(0, $r->frontsSize, 0);
        $r->firstPlace = 1;
        $r->placesUsed = 0;
        $r->placesSize = 256;
        $r->places = array_fill(0, self::PLACE * $r->placesSize, 0);
        $r->placeSlots = [];
        $r->gapAt = array_fill(0, 64 * $r->placesSize, 0);
        $r->gapsSize = 4096;
        $r->gaps = array_fill(0, $r->gapsSize, 0);
    }

    private static function forgetPlaces(Region $r): void
    {
        $r->placeSlots = [];
        $r->placesUsed = 0;
        $r->gapsUsed = 0;
    }

    /** The number of the placement of the mater's men. */
    private static function findPlace(Region $r, int $a, int $b, int $c): int
    {
        $key = "$a,$b,$c";
        $place = $r->placeSlots[$key] ?? null;
        if ($place !== null) return $place;
        if ($r->placesUsed === self::MAX_PLACES) self::forgetPlaces($r);
        $place = $r->placeSlots[$key] = $r->placesUsed++;
        $r->places[self::PLACE * $place + 3] = 0;
        $r->places[self::PLACE * $place + 4] = 0;
        return $place;
    }

    // The region of the pawns wp and bp, with nothing in its tables yet.
    private static function regionOpen(Region $r, int $wp, int $bp, int $mater, int $helpers, int $depth): void
    {
        $materHits = $mater === self::WHITE ? ((($t2 = $wp << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($bp >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
        $own = $mater === self::WHITE ? $bp : $wp;
        $r->wp = $wp;
        $r->bp = $bp;
        $r->mater = $mater;
        $r->helpers = $helpers;
        $r->depth = $depth;
        $r->kings = ~($wp | $bp | $materHits);
        $r->stamp++;
        if ($r->frontsUsed > 1000000) {
            for ($i = 0; $i < 512 * 64; $i++) {
                $r->frontAt[$i] = 0;
            }
            $r->frontsUsed = 1;
        }
        $r->firstFront = $r->frontsUsed;
        $rest = $r->kings;
        while ($rest !== 0) {
            $k = self::lsb($rest);
            $n = 1;
            $flights = self::$kingFrom[$k] & ~$own & ~$materHits;
            $rest = $rest === PHP_INT_MIN ? 0 : $rest & ($rest - 1);
            $r->net[$k] = $flights | (1 << $k);
            $r->slot[$k * 64 + $k] = 0;
            $r->flight[$k * 9] = $k;
            while ($flights !== 0) {
                $sq = self::lsb($flights);
                $flights = $flights === PHP_INT_MIN ? 0 : $flights & ($flights - 1);
                $r->slot[$k * 64 + $sq] = $n;
                $r->flight[$k * 9 + $n] = $sq;
                $n++;
            }
            $r->whole[$k] = (1 << $n) - 1;
        }
        for ($sq = 0; $sq < 64; $sq++) {   // what each man attacks, the pawns alone on the board
            $rook = self::rookFrom($sq, $wp | $bp);
            $bishop = self::bishopFrom($sq, $wp | $bp);
            $r->attack[self::OTHER_KING * 64 + $sq] = self::$kingFrom[$sq];
            $r->attack[self::MATER_KING * 64 + $sq] = self::$kingFrom[$sq];
            $r->attack[self::KNIGHT * 64 + $sq] = self::$knightFrom[$sq];
            $r->attack[self::BISHOP * 64 + $sq] = $bishop;
            $r->attack[self::ROOK * 64 + $sq] = $rook;
            $r->attack[self::QUEEN * 64 + $sq] = $rook | $bishop;
        }
        self::forgetPlaces($r);
    }

    // The rows of the tables for one man (index, on sq): the walk from its square, move by move.
    private static function makeRows(Region $r, int $index, int $sq): void
    {
        $from = $index * 64 + $sq;
        $open = ~($r->wp | $r->bp);
        $seen = 1 << $sq;
        $hits = $r->attack[$from];
        $r->made[$from] = $r->stamp;
        if ($index === self::MATER_KING || $index === self::OTHER_KING) {   // a king never steps where a pawn attacks
            $white = ($index === self::MATER_KING) === ($r->mater === self::WHITE);
            $open &= ~($white ? ((($t3 = (($r->bp >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t2 = $r->wp << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H));
        }
        for ($to = 0; $to < 64; $to++) {
            $r->moves[$from * 64 + $to] = self::FAR;
        }
        $r->moves[$from * 64 + $sq] = 0;
        $r->reach[$from * self::LEVELS] = $seen;
        $r->hits[$from * self::LEVELS] = $hits;
        for ($m = 1; $m <= $r->depth; $m++) {
            $fresh = $hits & $open & ~$seen;
            $seen |= $fresh;
            while ($fresh !== 0) {
                $to = self::lsb($fresh);
                $fresh = $fresh === PHP_INT_MIN ? 0 : $fresh & ($fresh - 1);
                $hits |= $r->attack[$index * 64 + $to];
                $r->moves[$from * 64 + $to] = $m;
            }
            $r->reach[$from * self::LEVELS + $m] = $seen;
            $r->hits[$from * self::LEVELS + $m] = $hits;
        }
    }

    // The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
    private static function makeFront(Region $r, int $index, int $sq, int $k): int
    {
        if ($r->frontsUsed + 600 > $r->frontsSize) {
            $r->fronts = array_pad($r->fronts, 2 * $r->frontsSize, 0);
            $r->frontsSize *= 2;
        }
        $at = $r->frontsUsed;
        $end = $at + 1;
        $all = 0;
        $from = ($index * 64 + $sq) * self::LEVELS;
        // a man never stands on k, and the mater's king neither gives the check nor stands next to k
        $net = $index === self::MATER_KING ? $r->net[$k] & ~(1 << $k) : $r->net[$k];
        $before = 0;
        $useful = 0;   // the squares it covers something from
        $rest = $net;
        while ($rest !== 0) {
            $useful |= $r->attack[$index * 64 + self::lsb($rest)];
            $rest = $rest === PHP_INT_MIN ? 0 : $rest & ($rest - 1);
        }
        $useful &= $index === self::MATER_KING ? ~self::$kingFrom[$k] & ~(1 << $k) : ~(1 << $k);
        for ($m = 0; $m <= $r->depth; $m++) {
            $squares = $r->reach[$from + $m] & ~$before & $useful;
            $before = $r->reach[$from + $m];
            while ($squares !== 0) {
                $w = $r->attack[$index * 64 + self::lsb($squares)] & $net;
                $mask = 0;
                $squares = $squares === PHP_INT_MIN ? 0 : $squares & ($squares - 1);
                while ($w !== 0) {
                    $mask |= 1 << $r->slot[$k * 64 + self::lsb($w)];
                    $w = $w === PHP_INT_MIN ? 0 : $w & ($w - 1);
                }
                $useless = false;
                for ($i = $at + 1; $i < $end; $i++) {
                    if (($r->fronts[$i] & $mask) === $mask) {
                        $useless = true;
                    }
                }
                if ($useless) {
                    continue;
                }
                $kept = $at + 1;   // drop the ways of the same cost that cover less
                for ($i = $at + 1; $i < $end; $i++) {
                    $way = $r->fronts[$i];
                    if (($way >> 9) === $m && ($way & 511 & ~$mask) === 0) {
                        continue;
                    }
                    $r->fronts[$kept] = $way;
                    $kept++;
                }
                $r->fronts[$kept] = ($m << 9) | $mask;
                $end = $kept + 1;
                $all |= $mask;
            }
        }
        $r->fronts[$at] = $all;
        $r->fronts[$end] = -1;
        $r->frontsUsed = $end + 1;
        $r->frontAt[($index * 64 + $sq) * 64 + $k] = $at;
        return $at;
    }

    // The searches under a move rule (section 11 has the others): one region at a time.

    // Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
    private static function addGap(Clock $c, int $cost, int $open): void
    {
        $n = 0;
        for ($i = 0; $i < $c->foundCount; $i++) {
            if (($c->found[$i] >> 9) <= $cost && ($c->found[$i] & 511 & ~$open) === 0) {
                return;
            }
        }
        for ($i = 0; $i < $c->foundCount; $i++) {
            $gap = $c->found[$i];
            if (($gap >> 9) >= $cost && ($open & ~$gap) === 0) {
                continue;
            }
            $c->found[$n] = $gap;
            $n++;
        }
        $c->found[$n] = ($cost << 9) | $open;
        $c->foundCount = $n + 1;
        if ($open === 0) {
            $c->limit = $cost;
        }
    }

    // Can `open` be left to the helpers? Not the king's own square, and one of them for each square.

    // Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
    private static function coverNet(Clock $c, int $whole, int $j, int $cost, int $covered): void
    {
        $fronts = $c->region->fronts;
        $best = $whole & ~($covered | $c->beyond[$j]);
        $i = $c->front[$j] + 1;
        if (!(($best & 1) === 0 && self::$bitsIn[$best] <= $c->helpers)) {
            return;
        }
        for ($f = 0; $f < $c->foundCount; $f++) {
            if (($c->found[$f] >> 9) <= $cost && ($c->found[$f] & 511 & ~$best) === 0) {
                return;
            }
        }
        if ($j === $c->materMen - 1) {
            if ((($t32 = $whole & ~$covered) & 1) === 0 && self::$bitsIn[$t32] <= $c->helpers) {
                self::addGap($c, $cost, $whole & ~$covered);
            }
            while ($fronts[$i] >= 0 && $cost + ($fronts[$i] >> 9) < $c->limit) {
                $open = $whole & ~($covered | $fronts[$i]);
                if (($open & 1) === 0 && self::$bitsIn[$open] <= $c->helpers) {
                    self::addGap($c, $cost + ($fronts[$i] >> 9), $open);
                }
                $i++;
            }
            return;
        }
        self::coverNet($c, $whole, $j + 1, $cost, $covered);
        while ($fronts[$i] >= 0 && $cost + ($fronts[$i] >> 9) < $c->limit) {
            self::coverNet($c, $whole, $j + 1, $cost + ($fronts[$i] >> 9), $covered | ($fronts[$i] & 511));
            $i++;
        }
    }

    // Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
    private static function makeGaps(Clock $c, int $place, int $k): bool
    {
        $r = $c->region;
        $whole = $r->whole[$k];
        $c->foundCount = 0;
        $c->limit = $r->depth + 1;
        $c->beyond[$c->materMen] = 0;
        for ($j = $c->materMen - 1; $j >= 0; $j--) {
            $at = $r->frontAt[($c->materIndex[$j] * 64 + $c->materSquare[$j]) * 64 + $k];
            if ($at < $r->firstFront) {
                $at = self::makeFront($r, $c->materIndex[$j], $c->materSquare[$j], $k);
            }
            $c->front[$j] = $at;
            $c->beyond[$j] = $c->beyond[$j + 1] | $r->fronts[$at];
        }
        if ($c->materMen <= self::EXACT_MEN) {
            self::coverNet($c, $whole, 0, 0, 0);
        } else {
            for ($m = 0; $m <= $r->depth; $m++) {
                $open = $whole;
                for ($j = 0; $j < $c->materMen; $j++) {
                    $i = $c->front[$j] + 1;
                    while ($r->fronts[$i] >= 0 && ($r->fronts[$i] >> 9) <= $m) {
                        $open &= ~$r->fronts[$i];
                        $i++;
                    }
                }
                if (($open & 1) === 0 && self::$bitsIn[$open] <= $c->helpers) {
                    self::addGap($c, $m, $open);
                }
            }
        }
        if ($c->foundCount === 0) {
            return false;
        }
        if ($r->gapsUsed + 257 > $r->gapsSize) {
            $r->gaps = array_pad($r->gaps, 2 * $r->gapsSize, 0);
            $r->gapsSize *= 2;
        }
        $r->gapAt[$place * 64 + $k] = $r->gapsUsed;
        for ($i = 0; $i < $c->foundCount; $i++) {   // the cheapest first
            $gap = $c->found[$i];
            $j = $r->gapsUsed + $i;
            while ($j > $r->gapsUsed && $r->gaps[$j - 1] > $gap) {
                $r->gaps[$j] = $r->gaps[$j - 1];
                $j--;
            }
            $r->gaps[$j] = $gap;
        }
        $r->gapsUsed += $c->foundCount;
        $r->gaps[$r->gapsUsed] = -1;
        $r->gapsUsed++;
        return true;
    }

    // The number of the placement of the mater's men.

    // Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
    private static function helpersStand(Clock $c, int $k, int $open, int $used, int $moves): bool
    {
        if ($open === 0) {
            return true;
        }
        $r = $c->region;
        $number = self::lsb($open);
        $sq = $r->flight[$k * 9 + $number];
        for ($j = 0; $j < $c->helpers; $j++) {
            $need = $r->moves[($c->helperIndex[$j] * 64 + $c->helperSquare[$j]) * 64 + $sq];
            if ((($used >> $j) & 1) === 0 && $need <= $moves && self::helpersStand($c, $k, $open & ($open - 1), $used | (1 << $j), $moves - $need)) {
                return true;
            }
        }
        return false;
    }

    // Can the side asked about be mated within `left` plies?
    private static function mateInTime(Clock $c, Position $p, int $left): bool
    {
        $r = $c->region;
        $materMoves = $p->side === $r->mater;
        $most = $materMoves ? ($left + 1) >> 1 : $left >> 1;   // the moves each side has
        $own = $materMoves ? $most - 1 : $most;
        if ($most < 1) {
            return false;
        }
        $checks = 0;   // the squares some man may attack by then: any but the king, any
        $covered = 0;
        for ($j = 0; $j < $c->materMen; $j++) {
            $hits = $r->hits[($c->materIndex[$j] * 64 + $c->materSquare[$j]) * self::LEVELS + $most];
            if ($c->materIndex[$j] !== self::MATER_KING) {
                $checks |= $hits;
            }
            $covered |= $hits;
        }
        $squares = $r->reach[$c->king * self::LEVELS + $own] & $r->kings & $checks;
        if ($squares === 0) {
            return false;
        }
        $b = $p->bb;
        $m = $r->mater;
        $queens = $b[$m | self::QUEEN];
        $rooks = $b[$m | self::ROOK];
        $bishops = $b[$m | self::BISHOP];
        $knights = $b[$m | self::KNIGHT];
        $king = $b[$m | self::KING];
        $place = self::findPlace($r, $queens | $rooks | $king, $queens | $bishops | $king, $knights | $rooks | $bishops | $king);
        $at = self::PLACE * $place;
        $squares &= ~$r->places[$at + 4];
        while ($squares !== 0) {
            $k = self::lsb($squares);
            $open = $r->net[$k] & ~$covered;
            $squares = $squares === PHP_INT_MIN ? 0 : $squares & ($squares - 1);
            if ($open !== 0 && ($c->helpers === 0 || (self::pop($open) !== 0 && self::count($open) > $c->helpers))) {
                continue;
            }
            if (($r->places[$at + 3] & (1 << $k)) === 0) {
                $r->places[$at + 3] |= 1 << $k;
                if (!self::makeGaps($c, $place, $k)) {
                    $r->places[$at + 4] |= 1 << $k;
                }
            }
            if (($r->places[$at + 4] & (1 << $k)) !== 0) {
                continue;
            }
            $i = $r->gapAt[$place * 64 + $k];
            $spare = $own - $r->moves[$c->king * 64 + $k];
            while ($r->gaps[$i] >= 0 && ($r->gaps[$i] >> 9) <= $most) {
                if (self::helpersStand($c, $k, $r->gaps[$i] & 511, 0, $spare)) {
                    return true;
                }
                $i++;
            }
        }
        return false;
    }

    // Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
    private static function exitInTime(Clock $c, Position $p, int $left): bool
    {
        $r = $c->region;
        $us = $p->side >> 3;
        if ($p->enPassant !== self::NO_SQUARE) {
            return true;
        }
        if ($left >= 2 && (($c->pushes[0] | $c->pushes[1]) !== 0 || $c->pawnTakes[0] || $c->pawnTakes[1])) {
            return true;
        }
        if (($c->pushes[$us] & ~($p->bb[self::WHITE] | $p->bb[self::BLACK])) !== 0 || $c->pawnTakes[$us]) {
            return true;
        }
        for ($by = 0; $by < 2; $by++) {
            // the moves of the side that takes, and those of the other one before the last of them
            $most = $by === $us ? ($left + 1) >> 1 : $left >> 1;
            $other = $by === $us ? $most - 1 : $most;
            if ($most < 1) {
                continue;
            }
            $mater = ($by << 3) === $r->mater;
            $met = 0;   // where a man worth taking may stand by then
            $menTaken = $mater ? $c->helpers : $c->materMen;
            $menTaking = $mater ? $c->materMen : $c->helpers;
            for ($j = 0; $j < $menTaken; $j++) {
                $index = $mater ? $c->helperIndex[$j] : $c->materIndex[$j];
                $sq = $mater ? $c->helperSquare[$j] : $c->materSquare[$j];
                if ($index !== self::MATER_KING && $c->victim[($by === 0 ? self::WHITE : self::BLACK) | $index]) {
                    $met |= $r->reach[($index * 64 + $sq) * self::LEVELS + $other];
                }
            }
            if (($met & $c->pawnsHit[$by]) !== 0) {
                return true;
            }
            for ($j = 0; $j < $menTaking; $j++) {
                $index = $mater ? $c->materIndex[$j] : $c->helperIndex[$j];
                $sq = $mater ? $c->materSquare[$j] : $c->helperSquare[$j];
                $row = $index * 64 + $sq;
                if (($r->reach[$row * self::LEVELS + $most] & $met & ~(1 << $sq)) !== 0 || ($r->hits[$row * self::LEVELS + $most - 1] & $c->prey[$by]) !== 0) {
                    return true;
                }
            }
            if (!$mater) {
                if (($r->reach[$c->king * self::LEVELS + $most] & $met & ~(1 << $c->king)) !== 0 || ($r->hits[$c->king * self::LEVELS + $most - 1] & $c->prey[$by]) !== 0) {
                    return true;
                }
            }
        }
        return false;
    }

    // Can a mate or an exit still come in the `left` plies before the rule ends the game?
    private static function inTime(Clock $c, Position $p, int $left): bool
    {
        $r = $c->region;
        $mater = $p->bb[$r->mater] & ~$p->bb[$r->mater | self::PAWN];
        $others = $p->bb[$r->mater ^ self::WHITE] & ~$p->bb[($r->mater ^ self::WHITE) | self::PAWN];
        $c->materMen = 0;
        while ($mater !== 0) {
            $sq = self::lsb($mater);
            $kind = $p->board[$sq] & 7;
            $mater = $mater === PHP_INT_MIN ? 0 : $mater & ($mater - 1);
            if ($kind === self::KING) {
                $kind = self::MATER_KING;
            }
            if (!($r->made[$kind * 64 + $sq] === $r->stamp)) {
                self::makeRows($r, $kind, $sq);
            }
            $c->materIndex[$c->materMen] = $kind;
            $c->materSquare[$c->materMen] = $sq;
            $c->materMen++;
        }
        $c->helpers = 0;
        while ($others !== 0) {
            $sq = self::lsb($others);
            $kind = $p->board[$sq] & 7;
            $others = $others === PHP_INT_MIN ? 0 : $others & ($others - 1);
            if ($kind === self::KING) {
                $kind = self::OTHER_KING;
            }
            if (!($r->made[$kind * 64 + $sq] === $r->stamp)) {
                self::makeRows($r, $kind, $sq);
            }
            if ($kind === self::OTHER_KING) {
                $c->king = $sq;
                continue;
            }
            $c->helperIndex[$c->helpers] = $kind;
            $c->helperSquare[$c->helpers] = $sq;
            $c->helpers++;
        }
        return self::exitInTime($c, $p, $left) || self::mateInTime($c, $p, $left);
    }

    // Does taking this man leave the mater without the material to mate?
    private static function deadWithout(Position $p, int $mater, int $man): bool
    {
        $q = self::count($p->bb[$mater | self::QUEEN]);
        $r = self::count($p->bb[$mater | self::ROOK]);
        $b = self::count($p->bb[$mater | self::BISHOP]);
        $n = self::count($p->bb[$mater | self::KNIGHT]);
        $pawns = self::count($p->bb[$mater | self::PAWN]);
        $others = self::count($p->bb[$mater ^ self::WHITE]) - 1;
        if (($man & self::WHITE) !== $mater) {
            $others--;
        } else if (($man & 7) === self::PAWN) {
            $pawns--;
        } else if (($man & 7) === self::KNIGHT) {
            $n--;
        } else if (($man & 7) === self::BISHOP) {
            $b--;
        } else if (($man & 7) === self::ROOK) {
            $r--;
        } else {
            $q--;
        }
        if ($q + $r + $b + $n + $pawns === 0) {
            return true;
        }
        return $pawns === 0 && $q + $r === 0 && $b + $n <= 1 && $others === 0;
    }

    // Gets the clock ready for a search from p.
    private static function clockOpen(Clock $c, Position $p, int $mater, int $left): void
    {
        $wp = $p->bb[self::WHITE | self::PAWN];
        $bp = $p->bb[self::BLACK | self::PAWN];
        $pawns = $wp | $bp;
        $other = $mater ^ self::WHITE;
        $helpers = self::count($p->bb[$other] & ~$p->bb[$other | self::PAWN]) - 1;
        $depth = ($left + 1) >> 1;
        $r = $c->regions[$mater >> 3];
        if (!$r->started) {
            self::regionStart($r);
        }
        $c->region = $r;
        if ($r->mater !== $mater || $r->wp !== $wp || $r->bp !== $bp || $r->depth < $depth) {
            self::regionOpen($r, $wp, $bp, $mater, $helpers, $depth);
        } else if ($r->helpers !== $helpers) {
            $r->helpers = $helpers;
            self::forgetPlaces($r);
        }
        for ($i = 0; $i < 2; $i++) {
            $white = $i === 1;
            $own = $white ? $wp : $bp;
            $enemies = $white ? $bp : $wp;
            $enemyPawn = $white ? self::BLACK | self::PAWN : self::WHITE | self::PAWN;
            $worth = $enemies !== 0 && !self::deadWithout($p, $mater, $enemyPawn);
            $c->pushes[$i] = ($white ? $own << 8 : (($own >> 8) & 0xFFFFFFFFFFFFFF)) & ~$pawns;
            $c->pawnsHit[$i] = $white ? ((($t2 = $own << 8) << 1) & ~self::FILE_A) | ((($t2 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H) : ((($t3 = (($own >> 8) & 0xFFFFFFFFFFFFFF)) << 1) & ~self::FILE_A) | ((($t3 >> 1) & 0x7FFFFFFFFFFFFFFF) & ~self::FILE_H);
            $c->prey[$i] = $worth ? $enemies : 0;
            $c->pawnTakes[$i] = ($c->pawnsHit[$i] & $c->prey[$i]) !== 0;
            for ($kind = self::QUEEN; $kind <= self::BISHOP; $kind++) {
                $man = ($i << 3) | $kind;
                $c->victim[$man] = $p->bb[$man] !== 0 && !self::deadWithout($p, $mater, $man);
            }
        }
    }

    // ==== 11. The searches ====

    // The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
    // to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
    // met before, and where the static tests prove the side.
    public const DOMINO_PLIES = 3;
    public const DOMINO_MOVES = 10;
    public const DEEP_PLIES = 9;
    public const DEEP_MOVES = 5000;
    public const RULE_MOVES = 200000;
    public const MAX_DEPTH = 48;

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
        if ($s->heedDrawn && self::setHas($s->drawn, $s->code, 0)) {
            return true;   // the repetition rule ends the game
        }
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

    // The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
    private static function exitIsDead(Search $s): bool
    {
        $p = $s->rulePosition;
        $flagged = $s->ruleFlagged;
        self::writeCode($p, $s->code, 0);
        if (self::setHas($s->ruleDead, $s->code, 0)) {
            return true;
        }
        $proven = self::staticTests($p, $flagged === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK, self::TEST_BOTH) !== 0 || self::stalematedSide($p, $flagged);
        if (!$proven) {
            self::copyPosition($s->position, $p);
            $proven = self::run($s, $flagged, self::DOMINO_PLIES, self::DOMINO_MOVES);
            $s->ruleBudget -= self::DOMINO_MOVES - $s->budget;
            if (!$proven && $s->failure !== self::MATE) {
                $proven = $p->side === $flagged && self::everyMoveSticks($p->bb, $flagged, $p->castling, $p->enPassant, false, true);
                if (!$proven) {
                    $proven = self::run($s, $flagged, self::DEEP_PLIES, self::DEEP_MOVES);
                    $s->ruleBudget -= self::DEEP_MOVES - $s->budget;
                }
            }
        }
        if (!$proven) {
            return false;
        }
        self::writeCode($p, $s->code, 0);
        self::setPut($s->ruleDead, $s->code, 0, 0);
        return true;
    }

    // Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
    private static function ruleMove(Search $s, int $ply, int $move, bool $isExit): bool
    {
        $p = $s->rulePosition;
        $choices = (($move >> 12) & self::FLAG_PROMOTION) !== 0 ? 4 : 1;
        for ($i = 0; $i < $choices; $i++) {
            if ($s->ruleBudget <= 0) {
                $s->ruleFailure = self::BUDGET;
                return true;
            }
            $s->ruleBudget--;
            $undo = self::make($p, $move, self::PROMOTIONS[$i]);
            $hit = false;
            if ($p->side === $s->ruleFlagged && self::inCheck($p) && self::standing($p) === self::MATED) {
                $s->ruleFailure = self::MATE;
                $hit = true;
            } else if (!$isExit) {
                $hit = self::ruleHits($s, $ply + 1);
            } else if (!self::exitIsDead($s)) {
                $s->ruleFailure = self::HORIZON;
                $hit = true;
            }
            self::unmake($p, $undo);
            if ($hit) {
                return true;
            }
        }
        return false;
    }

    // The search under a move rule: depth first through the region, the exits of each position first, cut where the
    // rule or repetition ends the game and where the clock's bound says that nothing can come in time.
    private static function ruleHits(Search $s, int $ply): bool
    {
        $p = $s->rulePosition;
        self::writeCode($p, $s->code, 0);
        if ($s->useDrawn && self::setHas($s->drawn, $s->code, 0)) {
            return false;
        }
        $met = self::setPut($s->ruleSeen, $s->code, 0, $p->halfmove);
        if ($met >= 0) {   // met before: again only with a lower clock
            if ($met <= $p->halfmove) {
                return false;
            }
            self::setTag($s->ruleSeen, $s->code, 0, $p->halfmove);
        }
        $left = $s->moveRule - $p->halfmove;
        if ($left <= 0) {
            return false;
        }
        if ($s->bounded && !self::inTime($s->clock, $p, $left)) {
            return false;
        }
        $c = new Context();
        self::look($p, $c);
        $n = 16 * $ply;
        $own = $p->bb[$p->side] & ~self::stuckPawns($p);
        $enemies = $p->bb[$p->side ^ self::WHITE];
        while ($own !== 0) {
            $from = self::lsb($own);
            $own = $own === PHP_INT_MIN ? 0 : $own & ($own - 1);
            $s->ruleFrom[$n] = $from;
            $s->ruleTargets[$n] = self::targetsOf($p, $from, $c);
            $n++;
        }
        for ($i = 16 * $ply; $i < $n; $i++) {
            $from = $s->ruleFrom[$i];
            $kind = $p->board[$from] & 7;
            $targets = $kind === self::PAWN ? $s->ruleTargets[$i] : $s->ruleTargets[$i] & $enemies;
            while ($targets !== 0) {
                $to = self::lsb($targets);
                $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                if (self::ruleMove($s, $ply, $from | ($to << 6) | (self::flagsOf($p, $kind, $from, $to) << 12), true)) {
                    return true;
                }
            }
        }
        for ($i = 16 * $ply; $i < $n; $i++) {
            $from = $s->ruleFrom[$i];
            $kind = $p->board[$from] & 7;
            $targets = $kind === self::PAWN ? 0 : $s->ruleTargets[$i] & ~$enemies;
            while ($targets !== 0) {
                $to = self::lsb($targets);
                $targets = $targets === PHP_INT_MIN ? 0 : $targets & ($targets - 1);
                if (self::ruleMove($s, $ply, $from | ($to << 6) | (self::flagsOf($p, $kind, $from, $to) << 12), false)) {
                    return true;
                }
            }
        }
        return false;
    }

    // The searches again under the rules, for a side they left open without them (first: why the first one failed). True
    // when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
    private static function runRules(Search $s, Position $p, int $flagged, int $moveRule, int $first): bool
    {
        $proven = false;
        if ($moveRule > 0 && $p->halfmove + self::MAX_LEFT >= $moveRule) {
            $stands = self::standing($p);
            self::copyPosition($s->rulePosition, $p);
            self::setClear($s->ruleSeen);
            self::setClear($s->ruleDead);
            $s->ruleFlagged = $flagged;
            $s->ruleBudget = self::RULE_MOVES;
            $s->ruleFailure = self::NOTHING;
            $s->moveRule = $moveRule;
            $s->bounded = $p->castling === 0;
            if ($stands !== self::PLAYING) {
                $proven = $p->side !== $flagged || $stands === self::STALEMATED;
                if (!$proven) {
                    $s->ruleFailure = self::MATE;
                }
            } else {
                self::clockOpen($s->clock, $p, $flagged ^ self::WHITE, $moveRule - $p->halfmove);
                $proven = !self::ruleHits($s, 0);
            }
            $s->moves += self::RULE_MOVES - ($s->ruleBudget > 0 ? $s->ruleBudget : 0);
            $s->failure = $s->ruleFailure;
        } else if ($s->useDrawn) {
            $budget = $first === self::MATE ? self::DOMINO_MOVES : self::DEEP_MOVES;
            self::copyPosition($s->position, $p);
            $s->heedDrawn = true;
            $proven = self::run($s, $flagged, self::DEEP_PLIES, $budget);
            $s->heedDrawn = false;
            $s->moves += $budget - $s->budget;
        }
        return $proven;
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
    public static function cannotBeMated(Search $s, Position $p, bool $white, int $moveRule): Proof
    {
        $flagged = $white ? self::WHITE : self::BLACK;
        $s->moves = 0;
        if (self::materialTest($p, $flagged)) {
            return self::answer($s, true, self::MATERIAL);
        }
        if (self::lockTest($p, $flagged === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK) !== 0) {
            return self::answer($s, true, self::LOCK);
        }
        if (self::stalematedSide($p, $flagged)) {
            return self::answer($s, true, self::LOCK);
        }
        self::copyPosition($s->position, $p);
        $proven = self::run($s, $flagged, self::DOMINO_PLIES, self::DOMINO_MOVES);
        $s->moves = self::DOMINO_MOVES - $s->budget;
        if ($proven) {
            return self::answer($s, true, self::DOMINO);
        }
        $first = $s->failure;
        if ($first !== self::MATE) {
            if ($p->side === $flagged && self::everyMoveSticks($p->bb, $flagged, $p->castling, $p->enPassant, false, true)) {
                return self::answer($s, true, self::STUCK);
            }
            $proven = self::run($s, $flagged, self::DEEP_PLIES, self::DEEP_MOVES);
            $s->moves += self::DEEP_MOVES - $s->budget;
            if ($proven) {
                return self::answer($s, true, self::DEEP);
            }
        }
        $s->useDrawn = false;
        $proven = self::runRules($s, $p, $flagged, $moveRule, $first);
        if ($proven) {
            return self::answer($s, true, self::RULES);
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
            $extra = (($t33 = self::count($p->bb[$us | self::QUEEN])) > 1 ? $t33 - 1 : 0) + (($t34 = self::count($p->bb[$us | self::ROOK])) > 2 ? $t34 - 2 : 0) + (($t35 = self::count($p->bb[$us | self::KNIGHT])) > 2 ? $t35 - 2 : 0) + (($t36 = self::count($bishops & self::DARK_SQUARES)) > 1 ? $t36 - 1 : 0) + (($t37 = self::count($bishops & ~self::DARK_SQUARES)) > 1 ? $t37 - 1 : 0);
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

    // The positions before this one that need to come only once more for the game to end.
    private static function findDrawn(Game $g, int $repetition): void
    {
        $s = $g->search;
        $n = $g->length - 1;
        $s->useDrawn = false;
        if ($n < 4 * ($repetition - 2) + 1) {
            return;   // a position comes back at the earliest 4 plies later
        }
        self::setClear($s->drawn);
        for ($i = 0; $i < $n; $i++) {
            $times = 0;
            for ($j = $i; $j < $n; $j += 2) {
                if (self::sameCode($g->history, self::WORDS * $i, self::WORDS * $j)) {
                    $times++;
                }
            }
            if ($times >= $repetition - 1 && self::setPut($s->drawn, $g->history, self::WORDS * $i, 0) < 0) {
                $s->useDrawn = true;
            }
        }
    }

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
        $proven = self::stalematedSides($p, $ask, $proven);
        if (($ask & ~$proven) !== 0) {
            $open = $ask & ~$proven;
            $proven |= self::runBoth($s, $p, $open, self::DOMINO_PLIES, self::DOMINO_MOVES);
            $first = array_fill(0, 2, 0);
            $deep = 0;
            $me = $p->side === self::WHITE ? self::ASK_WHITE : self::ASK_BLACK;
            for ($i = 0; $i < 2; $i++) {
                $first[$i] = $s->failures[$i];
                if (($open & ~$proven & (1 << $i)) !== 0 && $first[$i] !== self::MATE) {
                    $deep |= 1 << $i;
                }
            }
            if (($deep & $me) !== 0 && $p->side === $p->side && self::everyMoveSticks($p->bb, $p->side, $p->castling, $p->enPassant, false, true)) {
                $proven |= $me;
                $deep &= ~$me;
            }
            if ($deep !== 0) {
                $proven |= self::runBoth($s, $p, $deep, self::DEEP_PLIES, self::DEEP_MOVES);
            }
            if (($ask & ~$proven) !== 0) {
                self::findDrawn($g, $g->threefold ? 3 : 5);
                for ($i = 0; $i < 2; $i++) {
                    if (($ask & ~$proven & (1 << $i)) !== 0 && self::runRules($s, $p, $i === 0 ? self::WHITE : self::BLACK, $g->fiftyMoves ? 100 : 150, $first[$i])) {
                        $proven |= 1 << $i;
                    }
                }
            }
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
