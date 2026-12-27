from python import *
PH_HEAD='''<?php
// Mateless's arbiter%s: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in an array
// filled as it is needed. A set of squares is an int, bit 0 = a1.
declare(strict_types=1);

namespace Mateless;

'''
PH_CLASS='''/** A set of positions, each with a small tag. */
final class PositionSet
{
    public array $tags = [];
}

/** The rules, and everything that asks about a position. */
final class Mateless
{
'''
PH_TABLES='''    private const ROOK_STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1]];
    private const BISHOP_STEPS = [[1, 1], [1, -1], [-1, 1], [-1, -1]];
    private const KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]];
    private static array $lsbOf = [], $knightFrom = [], $kingFrom = [], $whitePawnFrom = [], $blackPawnFrom = [];
    private static array $rookFrom = [], $bishopFrom = [];   // a slider's attacks, by the men that stand on its lines
    private static array $rookMask = [], $bishopMask = [], $rookOpen = [], $bishopOpen = [];
    private static array $between = [], $lineOf = [];   // [a << 6 | b]: the squares between a and b, the whole line@BITS@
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
@BUILDBITS@        self::$between = self::$lineOf = array_fill(0, 4096, 0);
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

'''
PH_SETS='''    private static function setClear(PositionSet $s): void
    {
        $s->tags = [];
    }

@HAS@    /** The tag of the position, or -1 when it is not in the set; then it is added with $tag. */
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

'''
PH_PLACE='''    private static function forgetPlaces(Region $r): void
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

'''
PH_TAIL='''
    // ==== 15. The rest of the interface ====

    /** Reads a FEN. Throws an InvalidArgumentException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
        "pieces", "promo", "captures" or "checks" (the last five only when strict). */
    public static function readFen(string $fen, bool $strict = true): Position
    {
        $p = new Position();
        $why = self::readFenBytes($p, array_values(unpack('C*', $fen)), strlen($fen), $strict);
        if ($why !== self::READ) throw new \\InvalidArgumentException(self::FEN_ERRORS[$why]);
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
'''
LU_HEAD='''-- Mateless's arbiter%s: can this side still be mated? On the standard library only (Lua 5.3 or later); see ../README.md.
-- Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in a table filled
-- as it is needed. A set of squares is an integer, bit 0 = a1. The numbers with names stand in the code as numbers.
'''
LU_TABLES='''local function zeros(n, value)
  local a = {}
  if value == nil then value = 0 end
  for i = 0, n - 1 do a[i] = value end
  return a
end

local LSB_OF = {
  [0] = 0, 1, 2, 53, 3, 7, 54, 27, 4, 38, 41, 8, 34, 55, 48, 28, 62, 5, 39, 46, 44, 42, 22, 9, 24, 35, 59, 56, 49, 18, 29, 11,
  63, 52, 6, 26, 37, 40, 33, 47, 61, 45, 43, 21, 23, 58, 17, 10, 51, 25, 36, 32, 60, 20, 57, 16, 50, 31, 19, 15, 30, 14, 13, 12
}
-- The lowest square of a set that is not empty.
local function lsb(w) return LSB_OF[((w & -w) * 0x022FDD63CC95386D) >> 58] end

local function count(w)
  w = w - ((w >> 1) & 0x5555555555555555)
  w = (w & 0x3333333333333333) + ((w >> 2) & 0x3333333333333333)
  return (((w + (w >> 4)) & 0x0F0F0F0F0F0F0F0F) * 0x0101010101010101) >> 56
end

-- The squares a rook or bishop on sq attacks, the board occupied as occ.
local function rays(sq, steps, occ)
  local w = 0
  for i = 1, #steps, 2 do
    local f, r = (sq & 7) + steps[i], (sq >> 3) + steps[i + 1]
    while f >= 0 and f < 8 and r >= 0 and r < 8 do
      w = w | 1 << (8 * r + f)
      if occ >> (8 * r + f) & 1 ~= 0 then break end
      f, r = f + steps[i], r + steps[i + 1]
    end
  end
  return w
end

-- The squares a man on sq hops to by these steps.
local function hops(sq, steps)
  local w = 0
  for i = 1, #steps, 2 do
    local f, r = (sq & 7) + steps[i], (sq >> 3) + steps[i + 1]
    if f >= 0 and f < 8 and r >= 0 and r < 8 then w = w | 1 << (8 * r + f) end
  end
  return w
end

local ROOK_STEPS, BISHOP_STEPS = {1, 0, -1, 0, 0, 1, 0, -1}, {1, 1, -1, -1, 1, -1, -1, 1}
local knight_from, king_from, white_pawn_from, black_pawn_from = {}, {}, {}, {}
local ROOK_FROM, BISHOP_FROM = {}, {}   -- a slider's attacks from each square, by the men that stand on its lines
local rook_mask, bishop_mask, rook_open, bishop_open = {}, {}, {}, {}
local between, line_of = zeros(4096), zeros(4096)   -- [a << 6 | b]: the squares between a and b, the whole line
do
  -- The squares on a slider's lines whose men can stop it: all but the last of each.
  local function inner(sq, steps)
    local w = 0
    for i = 1, 8, 2 do
      local step = {steps[i], steps[i + 1]}
      local ray = rays(sq, step, 0)
      for s = 0, 63 do if ray >> s & 1 ~= 0 and hops(s, step) ~= 0 then w = w | 1 << s end end
    end
    return w
  end
  for sq = 0, 63 do
    knight_from[sq] = hops(sq, {1, 2, 2, 1, 2, -1, 1, -2, -1, -2, -2, -1, -2, 1, -1, 2})
    king_from[sq] = hops(sq, ROOK_STEPS) | hops(sq, BISHOP_STEPS)
    white_pawn_from[sq], black_pawn_from[sq] = hops(sq, {1, 1, -1, 1}), hops(sq, {1, -1, -1, -1})
    ROOK_FROM[sq], BISHOP_FROM[sq] = {}, {}
    rook_mask[sq], bishop_mask[sq] = inner(sq, ROOK_STEPS), inner(sq, BISHOP_STEPS)
    rook_open[sq], bishop_open[sq] = rays(sq, ROOK_STEPS, 0), rays(sq, BISHOP_STEPS, 0)
  end
  for a = 0, 63 do
    for i = 0, 3 do
      local from, at = i < 2 and ROOK_STEPS or BISHOP_STEPS, i % 2 * 4
      local steps = {from[at + 1], from[at + 2], from[at + 3], from[at + 4]}
      local line = rays(a, steps, 0)
      for b = 0, 63 do
        if line >> b & 1 ~= 0 then
          line_of[a << 6 | b] = line | 1 << a
          between[a << 6 | b] = rays(a, steps, 1 << b) & rays(b, steps, 1 << a)
        end
      end
    end
  end
end
local function rook_miss(sq, occ)
  local w = rays(sq, ROOK_STEPS, occ)
  ROOK_FROM[sq][occ & rook_mask[sq]] = w
  return w
end
local function bishop_miss(sq, occ)
  local w = rays(sq, BISHOP_STEPS, occ)
  BISHOP_FROM[sq][occ & bishop_mask[sq]] = w
  return w
end
local function rook_from(sq, occ) return ROOK_FROM[sq][occ & rook_mask[sq]] or rook_miss(sq, occ) end
local function bishop_from(sq, occ) return BISHOP_FROM[sq][occ & bishop_mask[sq]] or bishop_miss(sq, occ) end
@BITS@
'''
LU_SETS='''-- A set of positions, each with a small tag.
local function set_clear(s) s.tags = {} end
@HAS@-- The tag of the position, or -1 when it is not in the set; then it is added with `tag`.
local function set_put(s, k, at, tag)
  local tags, code = s.tags, k[at]
  local before = tags[code]
  if before then return before end
  tags[code] = tag
  return -1
end
local function set_tag(s, k, at, tag) s.tags[k[at]] = tag end

-- The exact code of a position: equal codes are equal positions.
local pack = string.pack
local function write_code(p, out, at)
  local b = p.bb
  local bishops, queens, rooks = b[6] | b[14], b[3] | b[11], b[5] | b[13]
  out[at] = pack("i8i8i8i8i4", b[1] | b[9] | queens | rooks, b[2] | b[10] | queens | bishops, b[4] | b[12] | rooks | bishops, b[8],
    p.side | p.castling << 4 | (p.en_passant + 1) << 8)
end
local function same_code(k, i, j) return k[i] == k[j] end

'''
LU_PLACE='''local function forget_places(r)
  r.place_slots = {}
  r.places_used = 0
  r.gaps_used = 0
end

-- The number of the placement of the mater's men.
local function find_place(r, a, b, c)
  local key = pack("i8i8i8", a, b, c)
  local place = r.place_slots[key]
  if place then return place end
  if r.places_used == 8192 then forget_places(r) end
  place = r.places_used
  r.place_slots[key] = place
  r.places_used = place + 1
  r.places[5 * place + 3], r.places[5 * place + 4] = 0, 0
  return place
end

'''
LU_TAIL='''
-- ==== 15. The rest of the interface ====

local M = {
@EXPORTS@
  REASON_NAMES = REASON_NAMES, RESULT_NAMES = RESULT_NAMES, new_search = new_search, legal_moves = legal_moves, perft = perft,
  cannot_be_mated = cannot_be_mated, game_play = game_play, game_can_claim = game_can_claim, game_verdict = game_verdict
}

-- Reads a FEN; strict unless loose is true. Returns the position, or nil and why it is refused: "syntax", "kings", "pawnrank",
-- "oppcheck", "pawns", "pieces", "promo", "captures" or "checks" (the last five only when strict).
function M.read_fen(fen, loose)
  local text, p = {}, new_position()
  for i = 1, #fen do text[i - 1] = fen:byte(i) end
  local why = read_fen_bytes(p, text, #fen, not loose)
  if why ~= 0 then return nil, FEN_ERRORS[why] end
  return p
end

-- Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
-- fifty_moves and at threefold repetition with threefold; and at a dead position.
function M.new_game(p, fifty_moves, threefold)
  local g = new_game()
  game_open(g, p, fifty_moves, threefold)
  return g
end

return M
'''
def clean_blank(b): return re.sub(r'\n{3,}','\n\n',b)
SEC='==== 3. The position'
LOCK_PHP='''<?php
@ABOUT@declare(strict_types=1);

namespace Mateless\\Lock@FULL@;

@CLASSES@
/** How the lock detector works; its answers are the functions at the end. */
final class Lock
{
@BODY@
}

/** The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. */
function fromFen(string $fen): Pieces
{
    static $ranks = [];   // the ranks met so far: the men of each kind on them, in the first eight squares
    $i = strcspn($fen, ' ');
    $men = [@ZEROS@];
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
                    $kind = [@KINDS@][$c] ?? @LAST@;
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
    [@FIELDS@] = $men;
    switch (substr($fen, $i, 7)) {
        case ' b - - ': break;
        case ' w - - ':@TURN@ break;
        default: Lock::readFields($p, array_values(unpack('C*', $text = ltrim(substr($fen, $i), ' ') . ' ')), strlen($text), 0);
    }
    return $p;
}

@API@'''
def make_lock(v):
    full=v=='lock-full'; helpers=lambda t,end:t[:t.index(end)]
    # Ruby
    l=Ruby(Unit(full,True,True)); l.level=1; b=clean_blank(l.run()).rstrip()
    t=helpers(RB_TABLES,'  # The squares a rook or bishop') if full else ''
    write('ruby',v,'lock.rb','# frozen_string_literal: true\n\n'+''.join('# '+x+'\n' for x in about(full))+'module Lock\n'+t+b+'''

  # The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
  def self.from_fen(fen)
    p = Pieces.new
    read_pieces(p, fen.bytes, fen.bytesize)
    p
  end
end
''')
    # PHP
    u=Unit(full,True,True,False); u.comments0=dict(u.comments); tr=dict(u.trailing); l=Php(u); l.level=1; b=clean_blank(l.run()).rstrip(); u.trailing=tr; cls=l.class_text()
    b=re.sub(r'    // ==== 1\..*\n+(    // What the lock detector reads from.*\n+)?','',b)
    t=''
    if 'self::lsb(' in b:
        q=[f'{1<<i} => {i}' for i in range(63)]; t='    private const LSB_OF = [\n'+'\n'.join('        '+', '.join(q[i:i+4])+',' for i in range(0,63,4)).rstrip(',')+'\n    ];\n\n'
    h=PH_TABLES[PH_TABLES.index('    /** The lowest square'):PH_TABLES.index('    /** The squares a rook or bishop')].replace('self::$lsbOf','self::LSB_OF')
    for n in('lsb','shr','count','pop'):
        if not re.search(r'self::'+n+r'\(',b+re.sub(r'function '+n+r'\(.*?\n    }\n','',h,flags=re.S)): h=re.sub(r'(    /\*\*[^\n]*\n)?    private static function '+n+r'\(.*?\n    \}\n\n','',h,flags=re.S)
    b=b.replace('private static function readFields','public static function readFields')
    api=''
    for n,ps,r,doc in(('cannotBeMated','Pieces $p, bool $white','bool','Can White ($white = true) or Black never be mated, by the lock detector?'),('neverMated','Pieces $p','int','Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).'),
        ('locked','Pieces $p, bool $white','bool','One half, for a program that asks the two at different times: the lock.'),('stalematedFlagged','Pieces $p, bool $white','bool','The other half, the last rule: the stalemated flagged side.'))[:4 if full else 2]:
        api+=f'/** {doc} */\nfunction {n}({ps}): {r}\n{{\n    return Lock::{n}({", ".join(re.findall(r"[$][a-z]+",ps))});\n}}\n\n'
    kinds=['whitePawns','blackPawns','whiteKing','blackKing','whiteBishops','blackBishops']+(['whiteKnights','blackKnights','whiteRooks','blackRooks','whiteQueens','blackQueens'] if full else ['others'])
    fields='$p->'+', $p->'.join(kinds); k=fields.rfind(', ',0,100); fields=fields if len(fields)<100 else fields[:k+1]+'\n     '+fields[k+2:]
    if len(fields.split('\n')[-1])>112: k=fields.rfind(', ',0,fields.index('\n')+105); fields=fields[:k+1]+'\n     '+fields[k+2:]
    parts=dict(ZEROS=', '.join(['0']*len(kinds)),KINDS=', '.join(f"'{c}' => {i}" for i,c in enumerate('PpKkBbNnRrQq' if full else 'PpKkBb')),LAST=str(len(kinds)-1),FIELDS=fields,TURN=' $p->whiteToMove = true;' if full else '',ABOUT=''.join('// '+x+'\n' for x in about(full)),FULL='\\Full' if full else '',CLASSES=cls.rstrip()+'\n',BODY=t+h+b,API=api.rstrip('\n')+'\n')
    write('php',v,'lock.php',re.sub(r'@(\w+)@',lambda m:parts[m[1]],LOCK_PHP))
    # Lua
    b=clean_blank(Lua(Unit(full,True,True)).run()).rstrip(); t=helpers(LU_TABLES,'\n-- The squares a rook or bishop')
    if not full: t=''
    names=['cannot_be_mated','never_mated']+(['locked','stalemated_flagged'] if full else [])
    write('lua',v,'lock.lua',''.join('-- '+x+'\n' for x in about(full))+'-- The numbers with names stand in the code as numbers. Lua 5.4 or later.\n\n'+t+b+'''

-- The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
local function from_fen(fen)
  local p, text = new_pieces(), {}
  for i = 1, #fen do text[i - 1] = fen:byte(i) end
  read_pieces(p, text, #fen)
  return p
end

return {
  from_fen = from_fen,'''+''.join(f'\n  {n} = {n},' for n in names)+'\n}\n')
def make(v):
    full=v=='full'; F=', full version' if full else ''
    # Ruby
    l=Ruby(Unit(full,False,True)); l.level=1; b=clean_blank(l.run()); a,c=split_after(b,'  # '+SEC)
    t=RB_TABLES.replace('@BITS@','  BITS_IN = Array.new(512) { |i| count(i) }.freeze\n' if full else '').replace('@HAS@','\n  def self.set_has(s, k, at)\n    s.key?(k[at])\n  end\n' if full else '')
    c=c.replace('  # The region of the pawns',RB_PLACE+'  # The region of the pawns',1) if full else c
    write('ruby',v,'mateless.rb',RB_HEAD%F+a.rstrip('\n')+'\n\n'+t+c.rstrip('\n')+'\n'+RB_TAIL); write('ruby',v,'test.rb',test('test.rb',full,', move_rule'))
    # PHP
    u=Unit(full,False,True); u.comments0=dict(u.comments); tr=dict(u.trailing); l=Php(u); l.level=1; b=clean_blank(l.run()); u.trailing=tr; cls=l.class_text(); a,c=split_after(b,'    // '+SEC)
    t=PH_TABLES.replace('@BITS@','\n    private static array $bitsIn = [];   // how many bits a number below 512 has' if full else '').replace('@BUILDBITS@','        for ($i = 0; $i < 512; $i++) self::$bitsIn[$i] = self::count($i);\n' if full else '')
    c2=c.replace('    // The region of the pawns',PH_PLACE+'    // The region of the pawns',1) if full else c
    has='''    private static function setHas(PositionSet $s, array $k, int $at): bool
    {
        return isset($s->tags[$k[$at]]);
    }

''' if full else ''
    write('php',v,'mateless.php',PH_HEAD%F+cls+'\n'+PH_CLASS+a.rstrip('\n')+'\n\n'+t+PH_SETS.replace('@HAS@',has)+c2.rstrip('\n')+'\n'+PH_TAIL); write('php',v,'test.php',test('test.php',full,', $moveRule'))
    # Lua
    l=Lua(Unit(full,False,True)); b=clean_blank(l.run()); a,c=split_after(b,'-- '+SEC)
    t=LU_TABLES.replace('@BITS@','local bits_in = {}\nfor i = 0, 511 do bits_in[i] = count(i) end\n' if full else '')
    s=LU_SETS.replace('@HAS@','local function set_has(s, k, at) return s.tags[k[at]] ~= nil end\n' if full else '')
    c2=c.replace('-- The region of the pawns',LU_PLACE+'-- The region of the pawns',1) if full else c
    ex=[f'{n} = {x}' for n,x in l.exports]; keep='WHITE BLACK PAWN KING QUEEN KNIGHT ROOK BISHOP NO_SQUARE RULES ONGOING'.split(); ex=[x for x in ex if x.split(' ')[0] in keep]
    lines=[]; line=' '
    for x in ex:
        if len(line)+len(x)>118: lines.append(line); line=' '
        line+=' '+x+','
    lines.append(line)
    write('lua',v,'mateless.lua',LU_HEAD%F+a.rstrip('\n')+'\n\n'+t+s+c2.rstrip('\n')+'\n'+LU_TAIL.replace('@EXPORTS@','\n'.join(lines))); write('lua',v,'test.lua',test('test.lua',full,', move_rule'))
