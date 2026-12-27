// Package lock is Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
// pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
// integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
package lock

import "math/bits"

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
type Pieces struct {
	WhitePawns   uint64
	BlackPawns   uint64
	WhiteKing    uint64
	BlackKing    uint64
	WhiteBishops uint64
	BlackBishops uint64
	WhiteKnights uint64
	BlackKnights uint64
	WhiteRooks   uint64
	BlackRooks   uint64
	WhiteQueens  uint64
	BlackQueens  uint64
	WhiteToMove  bool
	EnPassant    bool // the side to move can capture en passant
	WhiteCastles bool // White has a castling right (its king and that rook in place)
	BlackCastles bool
}

// ==== 2. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const (
	BLACK = 0
	WHITE = 8
)
const (
	PAWN   = 1
	KING   = 2
	QUEEN  = 3
	KNIGHT = 4
	ROOK   = 5
	BISHOP = 6
)
const NO_SQUARE = -1

// ==== 3. Bitboards ====

const ALL uint64 = 0xFFFFFFFFFFFFFFFF
const FILE_A uint64 = 0x0101010101010101
const FILE_H uint64 = 0x8080808080808080
const FILE_AB uint64 = 0x0303030303030303
const FILE_GH uint64 = 0xC0C0C0C0C0C0C0C0
const RANK_1 uint64 = 0xFF
const RANK_3 uint64 = 0x0000000000FF0000
const RANK_6 uint64 = 0x0000FF0000000000
const RANK_8 uint64 = 0xFF00000000000000
const DARK_SQUARES uint64 = 0xAA55AA55AA55AA55 // a1 is dark
func bit(sq int) uint64 {
	return uint64(1) << (uint(sq) & 63)
}

func several(w uint64) bool {
	return (w & (w - 1)) != 0
}

// The two squares beside every square of the set.
func sideways(w uint64) uint64 {
	return ((w << 1) & ^FILE_A) | ((w >> 1) & ^FILE_H)
}

func sideways2(w uint64) uint64 {
	return ((w << 2) & ^FILE_AB) | ((w >> 2) & ^FILE_GH)
}

func north(w uint64) uint64 {
	return w << 8
}

func south(w uint64) uint64 {
	return w >> 8
}

// Every square of the set and its eight neighbours.
func zone(w uint64) uint64 {
	v := w | (w << 8) | (w >> 8)
	return v | sideways(v)
}

// The four diagonal neighbours of every square of the set.
func diagonal(w uint64) uint64 {
	return sideways((w << 8) | (w >> 8))
}

// What pawns attack: White's north, Black's south.
func pawnHits(p uint64, white bool) uint64 {
	if white {
		return sideways(p << 8)
	}
	return sideways(p >> 8)
}

// One step the way a side's pawns go.
func ahead(p uint64, white bool) uint64 {
	if white {
		return p << 8
	}
	return p >> 8
}

// The squares a knight and a king step to.
var knightFrom = [64]uint64{
	0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
	0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
	0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
	0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
	0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
	0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
	0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
	0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
	0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
	0x5088008850000000, 0xA0100010A0000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
	0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, 0x8800885000000000, 0x100010A000000000,
	0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
	0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000,
}
var kingFrom = [64]uint64{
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
	0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, 0xE0A0E00000000000,
	0xC040C00000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
	0x2838000000000000, 0x5070000000000000, 0xA0E0000000000000, 0x40C0000000000000,
}

// Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
func bishopsSee(from uint64, occ uint64) uint64 {
	open := ^occ
	var seen uint64
	ne := from
	nw := from
	se := from
	sw := from
	for (ne | nw | se | sw) != 0 {
		ne = (ne << 9) & ^FILE_A
		nw = (nw << 7) & ^FILE_H
		se = (se >> 7) & ^FILE_A
		sw = (sw >> 9) & ^FILE_H
		seen |= ne | nw | se | sw
		ne &= open
		nw &= open
		se &= open
		sw &= open
	}
	return seen
}

func rooksSee(from uint64, occ uint64) uint64 {
	open := ^occ
	var seen uint64
	n := from
	s := from
	e := from
	w := from
	for (n | s | e | w) != 0 {
		n = n << 8
		s = s >> 8
		e = (e << 1) & ^FILE_A
		w = (w >> 1) & ^FILE_H
		seen |= n | s | e | w
		n &= open
		s &= open
		e &= open
		w &= open
	}
	return seen
}

func bishopFrom(sq int, occ uint64) uint64 {
	return bishopsSee(bit(sq), occ)
}

func rookFrom(sq int, occ uint64) uint64 {
	return rooksSee(bit(sq), occ)
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
func slidersOn(sq int, occ uint64, bishops uint64, rooks uint64) uint64 {
	var seen uint64
	if bishops != 0 {
		seen = bishopFrom(sq, occ) & bishops
	}
	if rooks != 0 {
		seen |= rookFrom(sq, occ) & rooks
	}
	return seen
}

func snipersOn(sq int, bishops uint64, rooks uint64) uint64 {
	return slidersOn(sq, 0, bishops, rooks)
}

// The squares strictly between a and b on one line, and the whole line through them.
func squaresBetween(a int, b int) uint64 {
	slant := bishopFrom(a, bit(b))
	if (slant & bit(b)) != 0 {
		return slant & bishopFrom(b, bit(a))
	}
	return rookFrom(a, bit(b)) & rookFrom(b, bit(a))
}

func lineThrough(a int, b int) uint64 {
	slant := bishopFrom(a, 0)
	var t1 uint64
	if (slant & bit(b)) != 0 {
		t1 = slant & bishopFrom(b, 0)
	} else {
		t1 = rookFrom(a, 0) & rookFrom(b, 0)
	}
	return t1 | bit(a) | bit(b)
}

// ==== 4. Attacks ====

// Every square colour `by` attacks, or defends, with the board occupied as occ.
func attacksOf(bb []uint64, by int, occ uint64) uint64 {
	a := pawnHits(bb[by|PAWN], by == WHITE) | kingFrom[bits.TrailingZeros64(bb[by|KING])]
	n := bb[by|KNIGHT]
	if n != 0 {
		one := sideways(n)
		two := sideways2(n)
		a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
	}
	r := bb[by|ROOK] | bb[by|QUEEN]
	b := bb[by|BISHOP] | bb[by|QUEEN]
	if r != 0 {
		a |= rooksSee(r, occ)
	}
	if b != 0 {
		a |= bishopsSee(b, occ)
	}
	return a
}

// ==== 5. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const (
	ASK_WHITE = 1
	ASK_BLACK = 2
	ASK_BOTH  = 3
)

func askBit(colour int) int {
	if colour == WHITE {
		return ASK_WHITE
	}
	return ASK_BLACK
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
type Census struct {
	Wp    uint64
	Bp    uint64
	Wk    uint64
	Bk    uint64
	Wb    uint64
	Bb    uint64
	WTwin uint64
	BTwin uint64
	Side  int
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
type Reach struct {
	WCone uint64
	BCone uint64
	WKing uint64
	BKing uint64
	WBish uint64
	BBish uint64
	Boxed uint64
}

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
func fillNorth(g uint64, p uint64) uint64 {
	a := g | (p & (g << 8))
	q := p & (p << 8)
	b := a | (q & (a << 16))
	r := q & (q << 16)
	return b | (r & (b << 32))
}

func fillSouth(g uint64, p uint64) uint64 {
	a := g | (p & (g >> 8))
	q := p & (p >> 8)
	b := a | (q & (a >> 16))
	r := q & (q >> 16)
	return b | (r & (b >> 32))
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
func takesSouth(t uint64, wall uint64) uint64 {
	return t | south(fillSouth(t & ^wall, ^wall))
}

func takesNorth(t uint64, wall uint64) uint64 {
	return t | north(fillNorth(t & ^wall, ^wall))
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
func twinSquares(b uint64) uint64 {
	dark := b & DARK_SQUARES
	light := b & ^DARK_SQUARES
	var t2 uint64
	if several(dark) {
		t2 = ^DARK_SQUARES
	} else {
		t2 = 0
	}
	var t3 uint64
	if several(light) {
		t3 = DARK_SQUARES
	} else {
		t3 = 0
	}
	return t2 | t3
}

func takeCensus(b []uint64, side int, c *Census) {
	c.Side = side
	c.Wp = b[WHITE|PAWN]
	c.Bp = b[BLACK|PAWN]
	c.Wk = b[WHITE|KING]
	c.Bk = b[BLACK|KING]
	c.Wb = b[WHITE|BISHOP]
	c.Bb = b[BLACK|BISHOP]
	c.WTwin = twinSquares(c.Wb)
	c.BTwin = twinSquares(c.Bb)
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
func netCatches(hits uint64, king uint64, bishops uint64, cone uint64, mater uint64, boxed uint64, twins uint64) bool {
	free := ^(cone | boxed | zone(mater) | hits)
	spare := free & ^bishops
	two := (north(free) | south(free)) & sideways(free) & ^twins
	return (hits & king & ^(sideways(spare) | north(spare) | south(spare) | two)) != 0
}

// Of the sides in ask, those whose king the net can catch.
func netLeaksTo(c *Census, s *Reach, ask int) int {
	leaks := 0
	if (ask & ASK_WHITE) != 0 {
		hits := diagonal(s.BBish) | sideways(south(s.BCone))
		if netCatches(hits, s.WKing, s.WBish, s.WCone, s.BKing, s.Boxed, c.WTwin) {
			leaks |= ASK_WHITE
		}
	}
	if (ask & ASK_BLACK) != 0 {
		hits := diagonal(s.WBish) | sideways(north(s.WCone))
		if netCatches(hits, s.BKing, s.BBish, s.BCone, s.WKing, s.Boxed, c.BTwin) {
			leaks |= ASK_BLACK
		}
	}
	return leaks
}

// Can a pawn promote, or a pawn capture a pawn?
func pawnsBreak(wCone uint64, bCone uint64) bool {
	return ((wCone & RANK_8) | (bCone & RANK_1) | (north(sideways(wCone)) & bCone)) != 0
}

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
func diagonalMeets(from int, block uint64, squares uint64) bool {
	return (bishopFrom(from, block) & squares) != 0
}

func stalemateGuard(taken uint64, reach uint64, shut uint64, enemyKing uint64, enemyBishops bool, block uint64) uint64 {
	var guard uint64
	for taken != 0 {
		sq := bits.TrailingZeros64(taken)
		pawn := bit(sq)
		near := kingFrom[sq]
		from := near & enemyKing
		kings := reach & ^(near | pawn)
		closed := shut | near | pawn
		held := true
		taken &= taken - 1
		for kings != 0 && held {
			k := bits.TrailingZeros64(kings)
			kings &= kings - 1
			if (kingFrom[k] & ^closed) != 0 {
				held = false
			} else if enemyBishops && diagonalMeets(k, block|pawn, from) {
				held = false
			}
		}
		if held {
			guard |= pawn
		}
	}
	return guard
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
func checkSeed(c *Census) uint64 {
	white := c.Side == WHITE
	var king uint64
	if white {
		king = c.Wk
	} else {
		king = c.Bk
	}
	var enemy uint64
	if white {
		enemy = c.Bk
	} else {
		enemy = c.Wk
	}
	var own uint64
	if white {
		own = c.Wp
	} else {
		own = c.Bp
	}
	var pawns uint64
	if white {
		pawns = c.Bp
	} else {
		pawns = c.Wp
	}
	if (c.Wb | c.Bb) != 0 {
		return king
	}
	checking := pawnHits(king, white) & pawns
	if checking == 0 {
		return king
	}
	steps := kingFrom[bits.TrailingZeros64(king)] & ^own & ^pawnHits(pawns, !white) & ^kingFrom[bits.TrailingZeros64(enemy)]
	if steps == 0 || (pawnHits(checking, !white)&own) != 0 {
		return king
	}
	return steps
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
func lockLevel(c *Census, frozen uint64, out *Reach) bool {
	wp := c.Wp
	bp := c.Bp
	wk := c.Wk
	bk := c.Bk
	whiteFrozen := frozen == wk
	blackFrozen := frozen == bk
	if pawnsBreak(fillNorth(wp, ^((bp & ^wk)|frozen)), fillSouth(bp, ^((wp & ^bk)|frozen))) {
		return false
	}
	var nearWhite uint64
	if whiteFrozen {
		nearWhite = zone(wk)
	} else {
		nearWhite = 0
	}
	var nearBlack uint64
	if blackFrozen {
		nearBlack = zone(bk)
	} else {
		nearBlack = 0
	}
	var wSeed uint64
	if frozen == 0 && c.Side == WHITE {
		wSeed = checkSeed(c)
	} else {
		wSeed = wk
	}
	var bSeed uint64
	if frozen == 0 && c.Side == BLACK {
		bSeed = checkSeed(c)
	} else {
		bSeed = bk
	}
	wFixed := wp
	bFixed := bp
	wKing := wSeed
	bKing := bSeed
	wTake := wSeed
	bTake := bSeed
	wWall := ALL
	bWall := ALL
	wGuard := ALL
	bGuard := ALL
	changed := true
	for changed {
		wWallBefore := wWall
		bWallBefore := bWall
		wWall = (wp & ^(bTake & ^wGuard)) | frozen
		bWall = (bp & ^(wTake & ^bGuard)) | frozen
		wf := wFixed & wWall & south(bWall|wFixed)
		bf := bFixed & bWall & north(wWall|bFixed)
		if wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed {
			break
		}
		bHits := sideways(south(bf))
		wHits := sideways(north(wf))
		w := wKing
		b := bKing
		wOpen := ^(wf | bHits | nearBlack)
		bOpen := ^(bf | wHits | nearWhite)
		// both kings' reaches in one loop, two steps a round: a processor works on the two at once
		wEast := wOpen & ^FILE_A
		wWest := wOpen & ^FILE_H
		bEast := bOpen & ^FILE_A
		bWest := bOpen & ^FILE_H
		var wSeen uint64
		var bSeen uint64
		for ((w ^ wSeen) | (b ^ bSeen)) != 0 {
			v := w | (w << 8) | (w >> 8)
			u := b | (b << 8) | (b >> 8)
			wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
			v = wSeen | (wSeen << 8) | (wSeen >> 8)
			u = bSeen | (bSeen << 8) | (bSeen >> 8)
			w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
		}
		if (whiteFrozen && w != wk) || (blackFrozen && b != bk) {
			return false // the frozen king can move
		}
		bt := takesSouth(bTake|b, bWall)
		wt := takesNorth(wTake|w, wWall)
		block := wf | bf
		wTaken := wp & bt & wf
		bTaken := bp & wt & bf
		var wg uint64
		var bg uint64
		if c.Wb == 0 && wTaken != 0 && wp == wf {
			wg = stalemateGuard(wTaken, w, wf|bHits, b, c.Bb != 0, block)
		}
		if c.Bb == 0 && bTaken != 0 && bp == bf {
			bg = stalemateGuard(bTaken, b, bf|wHits, w, c.Wb != 0, block)
		}
		changed = wg != wGuard || bg != bGuard || wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
		wFixed = wf
		bFixed = bf
		wKing = w
		bKing = b
		wTake = wt
		bTake = bt
		wGuard = wg
		bGuard = bg
	}
	if (wGuard | bGuard) != 0 { // a king that takes a guarded pawn ends the game: its reach stops there
		wOpen := ^(wFixed | sideways(south(bFixed)) | nearBlack | (bp & bGuard))
		bOpen := ^(bFixed | sideways(north(wFixed)) | nearWhite | (wp & wGuard))
		wKing = wSeed
		bKing = bSeed
		// both kings' reaches in one loop, two steps a round: a processor works on the two at once
		wEast := wOpen & ^FILE_A
		wWest := wOpen & ^FILE_H
		bEast := bOpen & ^FILE_A
		bWest := bOpen & ^FILE_H
		var wSeen uint64
		var bSeen uint64
		for ((wKing ^ wSeen) | (bKing ^ bSeen)) != 0 {
			v := wKing | (wKing << 8) | (wKing >> 8)
			u := bKing | (bKing << 8) | (bKing >> 8)
			wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
			v = wSeen | (wSeen << 8) | (wSeen >> 8)
			u = bSeen | (bSeen << 8) | (bSeen >> 8)
			wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
		}
	}
	wCone := fillNorth(wp, ^bWall)
	bCone := fillSouth(bp, ^wWall)
	wBish := c.Wb
	bBish := c.Bb
	if pawnsBreak(wCone, bCone) {
		return false
	}
	if (wBish | bBish) != 0 {
		open := ^(wFixed | bFixed)
		// and both sides' bishops
		openEast := open & ^FILE_A
		openWest := open & ^FILE_H
		var wbSeen uint64
		var bbSeen uint64
		for ((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0 {
			v := (wBish << 8) | (wBish >> 8)
			u := (bBish << 8) | (bBish >> 8)
			wbSeen = wBish | ((v << 1) & openEast) | ((v >> 1) & openWest)
			bbSeen = bBish | ((u << 1) & openEast) | ((u >> 1) & openWest)
			v = (wbSeen << 8) | (wbSeen >> 8)
			u = (bbSeen << 8) | (bbSeen >> 8)
			wBish = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest)
			bBish = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest)
		}
		if ((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0 {
			return false // a bishop meets a pawn's path
		}
	}
	out.WCone = wCone
	out.BCone = bCone
	out.WKing = wKing
	out.BKing = bKing
	out.WBish = wBish
	out.BBish = bBish
	out.Boxed = 0
	return true
}

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
const MAX_PAIRS = 3

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
type Family struct {
	Wp     uint64
	Bp     uint64
	Wall   uint64
	WKing  uint64
	BKing  uint64
	WTake  uint64
	BTake  uint64
	WBish  uint64
	BBish  uint64
	WCone  uint64
	BCone  uint64
	WFixed uint64
	BFixed uint64
}

// lockLevel on a family, in place.
func familyLevel(c *Census, g *Family, frozen uint64) bool {
	wp := g.Wp
	bp := g.Bp
	wk := c.Wk
	bk := c.Bk
	wall := g.Wall | frozen
	whiteFrozen := frozen == wk
	blackFrozen := frozen == bk
	var nearWhite uint64
	if whiteFrozen {
		nearWhite = zone(wk)
	} else {
		nearWhite = 0
	}
	var nearBlack uint64
	if blackFrozen {
		nearBlack = zone(bk)
	} else {
		nearBlack = 0
	}
	if pawnsBreak(fillNorth(wp, ^((bp & ^g.WTake)|wall)), fillSouth(bp, ^((wp & ^g.BTake)|wall))) {
		return false
	}
	wFixed := wp
	bFixed := bp
	wKing := g.WKing
	bKing := g.BKing
	wTake := g.WTake
	bTake := g.BTake
	wWall := ALL
	bWall := ALL
	changed := true
	for changed {
		wWallBefore := wWall
		bWallBefore := bWall
		wWall = (wp & ^bTake) | wall
		bWall = (bp & ^wTake) | wall
		wf := wFixed & wWall & south(bWall|wFixed)
		bf := bFixed & bWall & north(wWall|bFixed)
		if wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed {
			break
		}
		w := wKing
		b := bKing
		wOpen := ^(wf | sideways(south(bf)) | nearBlack)
		bOpen := ^(bf | sideways(north(wf)) | nearWhite)
		// both kings' reaches in one loop, two steps a round: a processor works on the two at once
		wEast := wOpen & ^FILE_A
		wWest := wOpen & ^FILE_H
		bEast := bOpen & ^FILE_A
		bWest := bOpen & ^FILE_H
		var wSeen uint64
		var bSeen uint64
		for ((w ^ wSeen) | (b ^ bSeen)) != 0 {
			v := w | (w << 8) | (w >> 8)
			u := b | (b << 8) | (b >> 8)
			wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
			v = wSeen | (wSeen << 8) | (wSeen >> 8)
			u = bSeen | (bSeen << 8) | (bSeen >> 8)
			w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
		}
		if (whiteFrozen && w != wk) || (blackFrozen && b != bk) {
			return false
		}
		bt := takesSouth(bTake|b, bWall)
		wt := takesNorth(wTake|w, wWall)
		changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake
		wFixed = wf
		bFixed = bf
		wKing = w
		bKing = b
		wTake = wt
		bTake = bt
	}
	wCone := fillNorth(wp, ^bWall)
	bCone := fillSouth(bp, ^wWall)
	wBish := g.WBish
	bBish := g.BBish
	if pawnsBreak(wCone, bCone) {
		return false
	}
	if (wBish | bBish) != 0 {
		open := ^(wFixed | bFixed)
		// and both sides' bishops
		openEast := open & ^FILE_A
		openWest := open & ^FILE_H
		var wbSeen uint64
		var bbSeen uint64
		for ((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0 {
			v := (wBish << 8) | (wBish >> 8)
			u := (bBish << 8) | (bBish >> 8)
			wbSeen = wBish | ((v << 1) & openEast) | ((v >> 1) & openWest)
			bbSeen = bBish | ((u << 1) & openEast) | ((u >> 1) & openWest)
			v = (wbSeen << 8) | (wbSeen >> 8)
			u = (bbSeen << 8) | (bbSeen >> 8)
			wBish = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest)
			bBish = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest)
		}
		if ((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0 {
			return false
		}
	}
	g.WKing = wKing
	g.BKing = bKing
	g.WTake = wTake
	g.BTake = bTake
	g.WBish = wBish
	g.BBish = bBish
	g.WCone = wCone
	g.BCone = bCone
	g.WFixed = wFixed
	g.BFixed = bFixed
	return true
}

// A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
// that have not moved; they must be fixed.
func familyProves(c *Census, g *Family, frozen uint64, held uint64, ask int) int {
	if !familyLevel(c, g, frozen) {
		return 0
	}
	if (held & ^(g.WFixed | g.BFixed)) != 0 {
		return 0
	}
	var s Reach
	s.WCone = g.WCone
	s.BCone = g.BCone
	s.WKing = g.WKing
	s.BKing = g.BKing
	s.WBish = g.WBish
	s.BBish = g.BBish
	s.Boxed = 0
	return ask & ^netLeaksTo(c, &s, ask)
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
var POWER_OF_3 = [4]uint8{
	1, 3, 9, 27,
}

func familiesProve(c *Census, first *Family, gaps uint64, k int, frozen uint64, ask int) int {
	var sets [162]uint64 // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
	var gap [3]uint64
	for i := 0; i < k; i++ {
		gap[i] = bit(bits.TrailingZeros64(gaps))
		gaps &= gaps - 1
	}
	sets[0] = first.WKing
	sets[1] = first.BKing
	sets[2] = first.WTake
	sets[3] = first.BTake
	sets[4] = first.WBish
	sets[5] = first.BBish
	for f := 1; f < int(POWER_OF_3[k]); f++ {
		if ask == 0 {
			return 0
		}
		var g Family
		g.Wp = c.Wp
		g.Bp = c.Bp
		g.Wall = 0
		g.WKing = 0
		g.BKing = 0
		g.WTake = 0
		g.BTake = 0
		g.WBish = 0
		g.BBish = 0
		var held uint64
		rest := f
		for i := 0; i < k; i++ {
			state := rest % 3
			var pawn uint64
			if state == 1 {
				pawn = south(gap[i])
			} else {
				pawn = north(gap[i])
			}
			rest /= 3
			if state == 0 {
				g.Wall |= gap[i]
				held |= south(gap[i]) | north(gap[i])
				continue
			}
			if state == 1 {
				g.Wp = (g.Wp & ^pawn) | gap[i]
			} else {
				g.Bp = (g.Bp & ^pawn) | gap[i]
			}
			from := 6 * (f - state*int(POWER_OF_3[i]))
			g.WKing |= sets[from] & ^gap[i]
			g.BKing |= sets[from+1] & ^gap[i]
			g.WTake |= sets[from+2]
			g.BTake |= sets[from+3]
			g.WBish |= sets[from+4] & ^gap[i]
			g.BBish |= sets[from+5] & ^gap[i]
		}
		ask = familyProves(c, &g, frozen, held, ask)
		sets[6*f] = g.WKing
		sets[6*f+1] = g.BKing
		sets[6*f+2] = g.WTake
		sets[6*f+3] = g.BTake
		sets[6*f+4] = g.WBish
		sets[6*f+5] = g.BBish
	}
	return ask
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
func pairsLevel(c *Census, gaps uint64, k int, frozen uint64, ask int) int {
	rest := ask
	proven := 0
	var s Reach
	if k <= MAX_PAIRS {
		var g Family
		g.Wp = c.Wp
		g.Bp = c.Bp
		g.Wall = gaps
		g.WKing = c.Wk
		g.BKing = c.Bk
		g.WTake = c.Wk
		g.BTake = c.Bk
		g.WBish = c.Wb
		g.BBish = c.Bb
		if !familyLevel(c, &g, frozen) {
			return 0
		}
		s.WCone = g.WCone
		s.BCone = g.BCone
		s.WKing = g.WKing
		s.BKing = g.BKing
		s.WBish = g.WBish
		s.BBish = g.BBish
		s.Boxed = 0
		if ((south(gaps) | north(gaps)) & ^(g.WFixed | g.BFixed)) == 0 {
			rest = ask & ^netLeaksTo(c, &s, ask)
			if rest != 0 {
				proven = familiesProve(c, &g, gaps, k, frozen, rest)
			}
		}
		rest &^= proven
	}
	if rest != 0 && lockLevel(c, frozen, &s) {
		proven |= rest & ^netLeaksTo(c, &s, rest)
	}
	return proven
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
type Boxes struct {
	Wx      uint64
	Bx      uint64
	WSteps  uint64
	BSteps  uint64
	WkHolds bool
	BkHolds bool
}

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
func boxedSteps(knights uint64, rooks uint64, queens uint64, own uint64) uint64 {
	straight := rooks | queens
	steps := sideways(straight) | north(straight) | south(straight) | diagonal(queens)
	if (steps & ^own) != 0 {
		return 0
	}
	for knights != 0 {
		steps |= knightFrom[bits.TrailingZeros64(knights)]
		knights &= knights - 1
	}
	if (steps & ^own) != 0 {
		return 0
	}
	return steps
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
func stillBishops(b uint64, held uint64, enemyReach uint64) uint64 {
	still := b & ^enemyReach
	var last uint64
	for still != last {
		m := still
		last = still
		for m != 0 {
			one := bit(bits.TrailingZeros64(m))
			m &= m - 1
			if (diagonal(one) & ^(held | last)) != 0 {
				still &^= one
			}
		}
	}
	return still
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
func boxedLevel(c *Census, x *Boxes, frozen uint64, out *Reach) bool {
	wp := c.Wp
	bp := c.Bp
	wk := c.Wk
	bk := c.Bk
	wx := x.Wx
	bx := x.Bx
	whiteFrozen := frozen == wk
	blackFrozen := frozen == bk
	var nearWhite uint64
	if whiteFrozen {
		nearWhite = zone(wk)
	} else {
		nearWhite = 0
	}
	var nearBlack uint64
	if blackFrozen {
		nearBlack = zone(bk)
	} else {
		nearBlack = 0
	}
	wCone := wp
	bCone := bp
	wFixed := wp
	bFixed := bp
	wKing := wk
	bKing := bk
	wBish := c.Wb
	bBish := c.Bb
	wTake := wk
	bTake := bk
	changed := true
	for changed {
		wBoxed := wx & ^(bKing | bBish)
		bBoxed := bx & ^(wKing | wBish)
		walls := frozen | wBoxed | bBoxed
		wWall := (wp & ^bTake) | walls
		bWall := (bp & ^wTake) | walls
		wf := wFixed & wWall & south(bWall|wFixed)
		bf := bFixed & bWall & north(wWall|bFixed)
		wc := fillNorth(wCone, ^bWall)
		bc := fillSouth(bCone, ^wWall)
		wStill := stillBishops(c.Wb, wf|wBoxed, bKing|bBish)
		bStill := stillBishops(c.Bb, bf|bBoxed, wKing|wBish)
		w := wKing
		b := bKing
		wb := wBish
		bb := bBish
		open := ^(wf | bf)
		wOpen := ^(wf | sideways(south(bf)) | nearBlack | wBoxed | wStill)
		bOpen := ^(bf | sideways(north(wf)) | nearWhite | bBoxed | bStill)
		// both kings' reaches in one loop, two steps a round: a processor works on the two at once
		wEast := wOpen & ^FILE_A
		wWest := wOpen & ^FILE_H
		bEast := bOpen & ^FILE_A
		bWest := bOpen & ^FILE_H
		var wSeen uint64
		var bSeen uint64
		for ((w ^ wSeen) | (b ^ bSeen)) != 0 {
			v := w | (w << 8) | (w >> 8)
			u := b | (b << 8) | (b >> 8)
			wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
			v = wSeen | (wSeen << 8) | (wSeen >> 8)
			u = bSeen | (bSeen << 8) | (bSeen >> 8)
			w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >> 1) & wWest)
			b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >> 1) & bWest)
		}
		// and both sides' bishops
		openEast := open & ^FILE_A
		openWest := open & ^FILE_H
		var wbSeen uint64
		var bbSeen uint64
		for ((wb ^ wbSeen) | (bb ^ bbSeen)) != 0 {
			v := (wb << 8) | (wb >> 8)
			u := (bb << 8) | (bb >> 8)
			wbSeen = wb | ((v << 1) & openEast) | ((v >> 1) & openWest)
			bbSeen = bb | ((u << 1) & openEast) | ((u >> 1) & openWest)
			v = (wbSeen << 8) | (wbSeen >> 8)
			u = (bbSeen << 8) | (bbSeen >> 8)
			wb = wbSeen | ((v << 1) & openEast) | ((v >> 1) & openWest)
			bb = bbSeen | ((u << 1) & openEast) | ((u >> 1) & openWest)
		}
		bt := takesSouth(bTake|b, bWall)
		wt := takesNorth(wTake|w, wWall)
		changed = wc != wCone || bc != bCone || wf != wFixed || bf != bFixed || w != wKing || b != bKing || wb != wBish || bb != bBish || bt != bTake || wt != wTake
		wCone = wc
		bCone = bc
		wFixed = wf
		bFixed = bf
		wKing = w
		bKing = b
		wBish = wb
		bBish = bb
		wTake = wt
		bTake = bt
	}
	wLast := wx & ^(bKing | bBish)
	bLast := bx & ^(wKing | wBish)
	if pawnsBreak(wCone, bCone) {
		return false
	}
	if ((north(sideways(wCone)) & bx) | (south(sideways(bCone)) & wx)) != 0 {
		return false // a pawn can take one
	}
	if (whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk) {
		return false
	}
	if ((diagonal(wBish) & bCone) | (diagonal(bBish) & wCone)) != 0 {
		return false
	}
	var t4 uint64
	if whiteFrozen && x.WkHolds {
		t4 = wk
	} else {
		t4 = 0
	}
	// does every step square stay held?
	wHeld := wFixed | wLast | stillBishops(c.Wb, wFixed|wLast, bKing|bBish) | t4
	var t5 uint64
	if blackFrozen && x.BkHolds {
		t5 = bk
	} else {
		t5 = 0
	}
	bHeld := bFixed | bLast | stillBishops(c.Bb, bFixed|bLast, wKing|wBish) | t5
	if ((x.WSteps & ^wHeld) | (x.BSteps & ^bHeld)) != 0 {
		return false
	}
	out.WCone = wCone
	out.BCone = bCone
	out.WKing = wKing
	out.BKing = bKing
	out.WBish = wBish
	out.BBish = bBish
	out.Boxed = wx | bx
	return true
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
func rookOrQueenFree(b []uint64) bool {
	w := b[WHITE|ROOK] | b[WHITE|QUEEN]
	v := b[BLACK|ROOK] | b[BLACK|QUEEN]
	return ((sideways(w) & ^b[WHITE]) | (sideways(v) & ^b[BLACK])) != 0
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
func boxedTest(b []uint64, side int, castling int, ask int) int {
	wk := b[WHITE|KING]
	bk := b[BLACK|KING]
	var none uint64
	var x Boxes
	x.Wx = b[WHITE|KNIGHT] | b[WHITE|ROOK] | b[WHITE|QUEEN]
	x.Bx = b[BLACK|KNIGHT] | b[BLACK|ROOK] | b[BLACK|QUEEN]
	// A frozen king may hold a step only without a castling right left, and not where a castling leaves
	// it beside its rook (the tests are not asked after a castling).
	x.WkHolds = (castling&3) == 0 && (b[WHITE|ROOK]&(((wk&bit(6))>>1)|((wk&bit(2))<<1))) == 0
	x.BkHolds = (castling&12) == 0 && (b[BLACK|ROOK]&(((bk&bit(62))>>1)|((bk&bit(58))<<1))) == 0
	var t6 uint64
	if x.WkHolds {
		t6 = none
	} else {
		t6 = wk
	}
	x.WSteps = boxedSteps(b[WHITE|KNIGHT], b[WHITE|ROOK], b[WHITE|QUEEN], b[WHITE] & ^t6)
	if x.Wx != 0 && x.WSteps == 0 {
		return 0
	}
	var t7 uint64
	if x.BkHolds {
		t7 = none
	} else {
		t7 = bk
	}
	x.BSteps = boxedSteps(b[BLACK|KNIGHT], b[BLACK|ROOK], b[BLACK|QUEEN], b[BLACK] & ^t7)
	if x.Bx != 0 && x.BSteps == 0 {
		return 0
	}
	var c Census
	takeCensus(b, side, &c)
	held := c.Wp | c.Bp | sideways(north(c.Wp)|south(c.Bp))
	open := ask
	var s Reach
	for i := 0; i < 3; i++ {
		if open == 0 {
			break
		}
		var frozen uint64
		if i == 0 {
			frozen = 0
		} else if i == 1 {
			frozen = wk
		} else {
			frozen = bk
		}
		var own uint64
		if i == 1 {
			own = x.Wx | c.Wb
		} else {
			own = x.Bx | c.Bb
		}
		if frozen != 0 && (kingFrom[bits.TrailingZeros64(frozen)] & ^(held|own)) != 0 {
			continue
		}
		if boxedLevel(&c, &x, frozen, &s) {
			open = netLeaksTo(&c, &s, open)
		}
	}
	return ask & ^open
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
func materStuck(b []uint64, flagged int) bool {
	mater := flagged ^ WHITE
	white := flagged == WHITE
	pawns := b[flagged|PAWN]
	king := b[flagged|KING]
	enemyPawns := b[mater|PAWN]
	enemyKing := b[mater|KING]
	occ := pawns | king | enemyPawns | enemyKing
	up := ahead(pawns, white)
	enemyUp := ahead(enemyPawns, !white)
	if (enemyUp & ^occ) != 0 && (up & ^occ) != 0 {
		return false
	}
	hits := pawnHits(pawns, white)
	enemyHits := pawnHits(enemyPawns, !white)
	if (hits & (enemyPawns | enemyKing)) != 0 {
		return false // a capture is left
	}
	one := up & ^occ
	var t8 uint64
	if white {
		t8 = RANK_3
	} else {
		t8 = RANK_6
	}
	two := ahead(one&t8, white) & ^occ
	pushes := one | two
	near := kingFrom[bits.TrailingZeros64(enemyKing)]
	steps := kingFrom[bits.TrailingZeros64(king)] & ^pawns & ^enemyHits & ^near
	check := (king & enemyHits) != 0
	if check && steps == 0 {
		return false // mated now
	}
	stays := pushes != 0 && !check // a pawn moves instead: the king stays
	if steps == 0 && !stays {
		return true // stalemate now
	}
	var covered uint64 // next to the king wherever it goes
	if stays {
		covered = kingFrom[bits.TrailingZeros64(king)]
	} else {
		covered = ALL
	}
	m := steps
	for m != 0 {
		covered &= kingFrom[bits.TrailingZeros64(m)]
		m &= m - 1
	}
	var t9 uint64
	if steps == 0 {
		t9 = king
	} else {
		t9 = 0
	}
	if (enemyUp & ^(pawns | enemyPawns | enemyKing | t9)) != 0 {
		return false // a pawn may be freed
	}
	if (enemyHits & pawns) != 0 {
		return false // or take one
	}
	blocked := pawns & ahead(up&occ, !white) // these pawns keep their attacks
	if (near & ^(enemyPawns | pawnHits(blocked, white) | covered)) != 0 {
		return false
	}
	if (pushes & (enemyHits | near)) != 0 {
		return false // a push opens a capture
	}
	return (two & sideways(enemyPawns)) == 0 // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
func forcedStep(b []uint64, side int, after []uint64) bool {
	them := side ^ WHITE
	white := side == WHITE
	king := b[side|KING]
	own := b[side|PAWN]
	enemies := b[them|PAWN]
	checking := pawnHits(king, white) & enemies
	step := kingFrom[bits.TrailingZeros64(king)] & ^own & ^pawnHits(enemies, !white) & ^kingFrom[bits.TrailingZeros64(b[them|KING])]
	if step == 0 || several(step) || (pawnHits(checking, !white)&own) != 0 {
		return false
	}
	for i := 0; i < 16; i++ {
		after[i] = b[i]
	}
	after[side|KING] = step
	after[side] = (b[side] & ^king) | step
	after[them|PAWN] = enemies & ^step
	after[them] = b[them] & ^step
	return true
}

// One level: of the sides in open, those it leaves open.
func oneLevel(c *Census, gaps uint64, frozen uint64, open int) int {
	if gaps != 0 {
		return open & ^pairsLevel(c, gaps, bits.OnesCount64(gaps), frozen, open)
	}
	var s Reach
	if !lockLevel(c, frozen, &s) {
		return open
	}
	return netLeaksTo(c, &s, open)
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
func simpleTest(b []uint64, side int, ask int) int {
	var c Census
	takeCensus(b, side, &c)
	gaps := north(c.Wp) & south(c.Bp) & ^(c.Wp | c.Bp)
	open := oneLevel(&c, gaps, 0, ask)
	if open != 0 {
		held := c.Wp | c.Bp | sideways(north(c.Wp)|south(c.Bp))
		if (kingFrom[bits.TrailingZeros64(c.Wk)] & ^held) == 0 {
			open = oneLevel(&c, gaps, c.Wk, open)
		}
		if open != 0 && (kingFrom[bits.TrailingZeros64(c.Bk)] & ^held) == 0 {
			open = oneLevel(&c, gaps, c.Bk, open)
		}
		if (open&askBit(side)) != 0 && (c.Wb|c.Bb) == 0 && materStuck(b, side) {
			open &^= askBit(side)
		}
	}
	return ask & ^open
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
func lockBoard(b []uint64, side int, castling int, ask int) int {
	bishops := b[WHITE|BISHOP] | b[BLACK|BISHOP]
	simple := b[WHITE|PAWN] | b[BLACK|PAWN] | b[WHITE|KING] | b[BLACK|KING] | bishops
	if (b[WHITE] | b[BLACK]) != simple {
		if rookOrQueenFree(b) {
			return 0
		}
		return boxedTest(b, side, castling, ask)
	}
	if bishops == 0 && (pawnHits(b[side|KING], side == WHITE)&b[(side^WHITE)|PAWN]) != 0 {
		var after [16]uint64
		if forcedStep(b, side, after[:]) {
			return simpleTest(after[:], side^WHITE, ask)
		}
	}
	return simpleTest(b, side, ask)
}

// ==== 6. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
func canMove(b []uint64, mover int, enPassant int) bool {
	other := mover ^ WHITE
	white := mover == WHITE
	pawns := b[mover|PAWN]
	king := b[mover|KING]
	occ := b[WHITE] | b[BLACK]
	k := bits.TrailingZeros64(king)
	steps := kingFrom[k] & ^b[mover]
	if steps != 0 && (steps & ^attacksOf(b, other, occ & ^king)) != 0 {
		return true
	}
	if pawns == 0 {
		return false
	}
	bishops := b[other|BISHOP] | b[other|QUEEN]
	rooks := b[other|ROOK] | b[other|QUEEN]
	checking := (pawnHits(king, white) & b[other|PAWN]) | (knightFrom[k] & b[other|KNIGHT]) | slidersOn(k, occ, bishops, rooks)
	if several(checking) {
		return false
	}
	var evade uint64
	if checking == 0 {
		evade = ALL
	} else {
		evade = squaresBetween(k, bits.TrailingZeros64(checking)) | checking
	}
	var pinned uint64
	snipers := snipersOn(k, bishops, rooks)
	for snipers != 0 {
		onLine := squaresBetween(k, bits.TrailingZeros64(snipers)) & occ
		snipers &= snipers - 1
		if onLine != 0 && !several(onLine) {
			pinned |= onLine & pawns
		}
	}
	var passant uint64
	if enPassant < 64 {
		passant = bit(enPassant)
	} else {
		passant = 0
	}
	for pawns != 0 {
		from := bits.TrailingZeros64(pawns)
		pawn := bit(from)
		one := ahead(pawn, white) & ^occ
		var t10 uint64
		if white {
			t10 = RANK_3
		} else {
			t10 = RANK_6
		}
		two := ahead(one&t10, white) & ^occ
		hits := pawnHits(pawn, white)
		var line uint64
		if (pinned & pawn) != 0 {
			line = lineThrough(k, from)
		} else {
			line = ALL
		}
		capture := hits & passant & line
		pawns &= pawns - 1
		if ((one | two | (hits & b[other])) & line & evade) != 0 {
			return true
		}
		// an en passant capture answers the check of the pawn it takes too
		if capture != 0 && (checking == 0 || ((ahead(capture, !white)&checking)|(evade&capture)) != 0) {
			return true
		}
	}
	return false
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
func leavesAMove(b []uint64, side int, from int, to int, kind int, now int, two bool, enPassant bool, quiet bool) bool {
	mater := side ^ WHITE
	var after [16]uint64
	t := bit(to)
	var taken uint64
	if enPassant {
		taken = ahead(t, mater == WHITE)
	} else {
		taken = t & b[mater]
	}
	for i := 0; i < 16; i++ {
		after[i] = b[i]
	}
	after[side|kind] ^= bit(from)
	after[side] ^= bit(from) | t
	after[mater|PAWN] &^= taken
	after[mater] &^= taken
	after[side|now] |= t
	var t11 int
	if two {
		t11 = (from + to) >> 1
	} else {
		t11 = 64
	}
	if canMove(after[:], mater, t11) {
		return true
	}
	return quiet && (attacksOf(after[:], side, after[WHITE]|after[BLACK])&after[mater|KING]) != 0
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
var PIECE_KINDS = [4]uint8{
	KNIGHT, BISHOP, ROOK, QUEEN,
}

func everyMoveSticks(b []uint64, side int, castling int, enPassant int, quiet bool, noneIsRight bool) bool {
	mater := side ^ WHITE
	white := side == WHITE
	enemyPawns := b[mater|PAWN]
	enemyKing := b[mater|KING]
	own := b[side]
	king := b[side|KING]
	occ := b[WHITE] | b[BLACK]
	if b[mater] != (enemyPawns | enemyKing) {
		return false
	}
	var t12 int
	if white {
		t12 = 3
	} else {
		t12 = 12
	}
	if (castling & t12) != 0 {
		return false
	}
	enemyHits := pawnHits(enemyPawns, !white)
	if !quiet && (several(ahead(enemyPawns, !white) & ^occ) || several(enemyHits&own)) {
		return false
	}
	checking := pawnHits(king, white) & enemyPawns
	check := checking != 0
	twice := several(checking)
	any := false
	if twice && !quiet {
		return false
	}
	var allowed uint64 // in check: the king's steps, and taking the checking pawn
	if !check {
		allowed = ALL
	} else if twice {
		allowed = 0
	} else {
		allowed = checking
	}
	k := bits.TrailingZeros64(king)
	targets := kingFrom[k] & ^own & ^enemyHits & ^kingFrom[bits.TrailingZeros64(enemyKing)]
	for targets != 0 {
		any = true
		if leavesAMove(b, side, k, bits.TrailingZeros64(targets), KING, KING, false, false, quiet) {
			return false
		}
		targets &= targets - 1
	}
	for i := 0; i < 4; i++ {
		kind := int(PIECE_KINDS[i])
		pieces := b[side|kind]
		for pieces != 0 {
			from := bits.TrailingZeros64(pieces)
			pieces &= pieces - 1
			targets = 0
			if kind == KNIGHT {
				targets = knightFrom[from]
			}
			if kind == BISHOP || kind == QUEEN {
				targets |= bishopFrom(from, occ)
			}
			if kind == ROOK || kind == QUEEN {
				targets |= rookFrom(from, occ)
			}
			targets &= ^own & allowed
			for targets != 0 {
				any = true
				if leavesAMove(b, side, from, bits.TrailingZeros64(targets), kind, kind, false, false, quiet) {
					return false
				}
				targets &= targets - 1
			}
		}
	}
	var passant uint64
	if enPassant == NO_SQUARE {
		passant = 0
	} else {
		passant = bit(enPassant)
	}
	pawns := b[side|PAWN]
	if check && (twice || (ahead(passant, !white)&checking) == 0) {
		passant = 0
	}
	for pawns != 0 {
		from := bits.TrailingZeros64(pawns)
		hits := pawnHits(bit(from), white)
		var one uint64
		if check {
			one = 0
		} else {
			one = ahead(bit(from), white) & ^occ
		}
		var t13 uint64
		if white {
			t13 = RANK_3
		} else {
			t13 = RANK_6
		}
		two := ahead(one&t13, white) & ^occ
		pawns &= pawns - 1
		targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
		for targets != 0 {
			to := bits.TrailingZeros64(targets)
			any = true
			targets &= targets - 1
			if to < 8 || to > 55 {
				for i := 0; i < 4; i++ {
					if leavesAMove(b, side, from, to, PAWN, int(PIECE_KINDS[i]), false, false, quiet) {
						return false
					}
				}
			} else if leavesAMove(b, side, from, to, PAWN, PAWN, (two&bit(to)) != 0, (hits&passant&bit(to)) != 0, quiet) {
				return false
			}
		}
	}
	var t14 bool
	if quiet {
		t14 = noneIsRight
	} else {
		t14 = !check
	}
	return any || t14
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
func onlyMove(b []uint64, side int) int {
	other := side ^ WHITE
	move := -1
	white := side == WHITE
	pawns := b[side|PAWN]
	king := b[side|KING]
	occ := b[WHITE] | b[BLACK]
	k := bits.TrailingZeros64(king)
	steps := kingFrom[k] & ^b[side]
	if steps != 0 {
		steps &^= attacksOf(b, other, occ & ^king)
	}
	if several(steps) {
		return -1
	}
	if steps != 0 {
		move = k | (bits.TrailingZeros64(steps) << 6)
	}
	bishops := b[other|BISHOP] | b[other|QUEEN]
	rooks := b[other|ROOK] | b[other|QUEEN]
	checking := (pawnHits(king, white) & b[other|PAWN]) | (knightFrom[k] & b[other|KNIGHT]) | slidersOn(k, occ, bishops, rooks)
	if several(checking) {
		return move
	}
	var evade uint64
	if checking == 0 {
		evade = ALL
	} else {
		evade = squaresBetween(k, bits.TrailingZeros64(checking)) | checking
	}
	var pinned uint64
	snipers := snipersOn(k, bishops, rooks)
	for snipers != 0 {
		onLine := squaresBetween(k, bits.TrailingZeros64(snipers)) & occ
		snipers &= snipers - 1
		if onLine != 0 && !several(onLine) {
			pinned |= onLine & pawns
		}
	}
	for pawns != 0 {
		from := bits.TrailingZeros64(pawns)
		pawn := bit(from)
		one := ahead(pawn, white) & ^occ
		var t15 uint64
		if white {
			t15 = RANK_3
		} else {
			t15 = RANK_6
		}
		two := ahead(one&t15, white) & ^occ
		targets := (one | two | (pawnHits(pawn, white) & b[other])) & evade
		pawns &= pawns - 1
		if (pinned & pawn) != 0 {
			targets &= lineThrough(k, from)
		}
		if targets == 0 {
			continue
		}
		if move >= 0 || several(targets) || (targets&(RANK_1|RANK_8)) != 0 {
			return -1 // a promotion is four moves
		}
		move = from | (bits.TrailingZeros64(targets) << 6)
	}
	return move
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
func stalematedOn(b []uint64, side int, castling int, flagged int) bool {
	mater := flagged ^ WHITE
	if b[flagged] != (b[flagged|PAWN] | b[flagged|KING]) {
		return false
	}
	if (b[mater|KNIGHT] | b[mater|ROOK] | b[mater|QUEEN]) != 0 {
		return false
	}
	if side == mater {
		return everyMoveSticks(b, mater, castling, NO_SQUARE, true, false)
	}
	move := onlyMove(b, flagged)
	if move < 0 {
		return false
	}
	from := move & 63
	to := move >> 6
	f := bit(from)
	t := bit(to)
	var after [16]uint64
	for i := 0; i < 16; i++ {
		after[i] = b[i]
	}
	after[mater|PAWN] &^= t
	after[mater|BISHOP] &^= t
	after[mater] &^= t
	var t16 int
	if (b[flagged|KING] & f) != 0 {
		t16 = KING
	} else {
		t16 = PAWN
	}
	after[flagged|t16] ^= f | t
	after[flagged] ^= f | t
	two := (b[flagged|PAWN]&f) != 0 && (to == from+16 || from == to+16)
	var t17 int
	if two {
		t17 = (from + to) >> 1
	} else {
		t17 = NO_SQUARE
	}
	return everyMoveSticks(after[:], mater, castling, t17, true, true)
}

// ==== 7. The answers ====

// No game reaches a board without both kings, or with the two side by side.
func kingsStand(p *Pieces) bool {
	if p.WhiteKing == 0 || p.BlackKing == 0 || several(p.WhiteKing) || several(p.BlackKing) {
		return false
	}
	return (zone(p.WhiteKing) & p.BlackKing) == 0
}

// The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
func writeBoards(p *Pieces, b []uint64) {
	b[WHITE|PAWN] = p.WhitePawns
	b[BLACK|PAWN] = p.BlackPawns
	b[WHITE|KING] = p.WhiteKing
	b[BLACK|KING] = p.BlackKing
	b[WHITE|BISHOP] = p.WhiteBishops
	b[BLACK|BISHOP] = p.BlackBishops
	b[WHITE|KNIGHT] = p.WhiteKnights
	b[BLACK|KNIGHT] = p.BlackKnights
	b[WHITE|ROOK] = p.WhiteRooks
	b[BLACK|ROOK] = p.BlackRooks
	b[WHITE|QUEEN] = p.WhiteQueens
	b[BLACK|QUEEN] = p.BlackQueens
	b[WHITE] = p.WhitePawns | p.WhiteKing | p.WhiteBishops | p.WhiteKnights | p.WhiteRooks | p.WhiteQueens
	b[BLACK] = p.BlackPawns | p.BlackKing | p.BlackBishops | p.BlackKnights | p.BlackRooks | p.BlackQueens
}

// Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
// stalemated flagged side.
func provenSides(p *Pieces, ask int, locks bool, stalemates bool) int {
	if p.EnPassant || !kingsStand(p) {
		return 0
	}
	var b [16]uint64
	writeBoards(p, b[:])
	var side int
	if p.WhiteToMove {
		side = WHITE
	} else {
		side = BLACK
	}
	var t18 int
	if p.WhiteCastles {
		t18 = 3
	} else {
		t18 = 0
	}
	var t19 int
	if p.BlackCastles {
		t19 = 12
	} else {
		t19 = 0
	}
	castling := t18 | t19
	var proven int
	if locks {
		proven = lockBoard(b[:], side, castling, ask)
	} else {
		proven = 0
	}
	if stalemates {
		if (ask & ^proven & ASK_WHITE) != 0 && stalematedOn(b[:], side, castling, WHITE) {
			proven |= ASK_WHITE
		}
		if (ask & ^proven & ASK_BLACK) != 0 && stalematedOn(b[:], side, castling, BLACK) {
			proven |= ASK_BLACK
		}
	}
	return proven
}

// Can White (white = true) or Black never be mated, by the lock detector?
func CannotBeMated(p *Pieces, white bool) bool {
	var t20 int
	if white {
		t20 = ASK_WHITE
	} else {
		t20 = ASK_BLACK
	}
	return provenSides(p, t20, true, true) != 0
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
func NeverMated(p *Pieces) int {
	return provenSides(p, ASK_BOTH, true, true)
}

// Its two halves, for a program that asks them at different times: the lock, and the last rule, the
// stalemated flagged side.
func Locked(p *Pieces, white bool) bool {
	var t21 int
	if white {
		t21 = ASK_WHITE
	} else {
		t21 = ASK_BLACK
	}
	return provenSides(p, t21, true, false) != 0
}

func StalematedFlagged(p *Pieces, white bool) bool {
	var t22 int
	if white {
		t22 = ASK_WHITE
	} else {
		t22 = ASK_BLACK
	}
	return provenSides(p, t22, false, true) != 0
}

// ==== 8. A FEN's pieces ====

// The first byte of the text's next field from i on: past what is left of this one, and the spaces.
func nextField(text []uint8, n int, i int) int {
	for i < n && int(text[i]) != ' ' {
		i++
	}
	for i < n && int(text[i]) == ' ' {
		i++
	}
	return i
}

// A letter of the castling field: does it name a right whose king and rook stand in place?
func rightStands(p *Pieces, c int, white bool) bool {
	var king uint64
	if white {
		king = p.WhiteKing & RANK_1
	} else {
		king = p.BlackKing & RANK_8
	}
	var rooks uint64
	if white {
		rooks = p.WhiteRooks & RANK_1
	} else {
		rooks = p.BlackRooks & RANK_8
	}
	if king == 0 {
		return false
	}
	var up int
	if white {
		up = c
	} else {
		up = c - 32
	}
	kingFile := bits.TrailingZeros64(king) & 7
	for rooks != 0 {
		file := bits.TrailingZeros64(rooks) & 7
		rooks &= rooks - 1
		if up == 'K' && file > kingFile {
			return true
		}
		if up == 'Q' && file < kingFile {
			return true
		}
		if up != 'K' && up != 'Q' && file == up-'A' && file != kingFile {
			return true
		}
	}
	return false
}

// For every byte that a FEN's men are written with: in the low four bits the set it goes to (P p K k B b N n R r Q q, 0 to
// 11; anything unknown is a q; 12: a number, no man), above them how many squares it passes, less one.
var FEN_MAN = [128]uint8{
	11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
	11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 12, 28, 44, 60, 76, 92, 108,
	124, 11, 11, 11, 11, 11, 11, 11, 11, 11, 4, 11, 11, 11, 11, 11, 11, 11, 11, 2, 11, 11, 6, 11, 0, 10, 8, 11, 11,
	11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 5, 11, 11, 11, 11, 11, 11, 11, 11, 3, 11, 11, 7, 11, 1, 11,
	9, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11,
}

// The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
func readBoard(p *Pieces, text []uint8, n int) int {
	var sets [13]uint64
	i := 0
	sq := 56
	end := 64
	for k := 0; k < 13; k++ {
		sets[k] = 0
	}
	for i < n && int(text[i]) != ' ' {
		c := int(text[i])
		i++
		if c == '/' {
			end -= 8
			sq = end - 8
			if end == 0 {
				break
			}
			continue
		}
		var man int
		if c < 128 {
			man = int(FEN_MAN[c])
		} else {
			man = 11
		}
		if sq < end {
			sets[man&15] |= bit(sq)
		}
		sq += (man >> 4) + 1
	}
	p.WhitePawns = sets[0]
	p.BlackPawns = sets[1]
	p.WhiteKing = sets[2]
	p.BlackKing = sets[3]
	p.WhiteBishops = sets[4]
	p.BlackBishops = sets[5]
	p.WhiteKnights = sets[6]
	p.BlackKnights = sets[7]
	p.WhiteRooks = sets[8]
	p.BlackRooks = sets[9]
	p.WhiteQueens = sets[10]
	p.BlackQueens = sets[11]
	return nextField(text, n, i)
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
func readFields(p *Pieces, text []uint8, n int, from int) {
	white := from >= n || int(text[from]) != 'b'
	i := nextField(text, n, from)
	p.WhiteToMove = white
	for i < n && int(text[i]) != ' ' {
		c := int(text[i])
		i++
		if c >= 'A' && c <= 'Z' && rightStands(p, c, true) {
			p.WhiteCastles = true
		}
		if c >= 'a' && c <= 'z' && rightStands(p, c, false) {
			p.BlackCastles = true
		}
	}
	i = nextField(text, n, i)
	if i+1 >= n {
		return
	}
	targetFile := int(text[i]) - 'a'
	targetRank := int(text[i+1]) - '1'
	if targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7 {
		return
	}
	target := bit(8*targetRank + targetFile)
	var t23 uint64
	if white {
		t23 = sideways(south(target)) & p.WhitePawns
	} else {
		t23 = sideways(north(target)) & p.BlackPawns
	}
	p.EnPassant = t23 != 0
}

func readPieces(p *Pieces, text []uint8, n int) {
	from := readBoard(p, text, n)
	readFields(p, text, n, from)
}

// FromFen reads the pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
func FromFen(fen string) *Pieces {
	p := new(Pieces)
	readPieces(p, []byte(fen), len(fen))
	return p
}
