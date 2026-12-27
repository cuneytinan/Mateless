// Package lock is Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
// and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0 =
// a1, bit 1 = b1, ..., bit 63 = h8.
package lock

// ==== 1. What the lock detector reads ====

// What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
type Pieces struct {
	WhitePawns   uint64
	BlackPawns   uint64
	WhiteKing    uint64
	BlackKing    uint64
	WhiteBishops uint64
	BlackBishops uint64
	Others       uint64 // knights, rooks and queens of both sides
	EnPassant    bool   // the side to move can capture en passant
}

// ==== 2. Bitboards ====

const ALL uint64 = 0xFFFFFFFFFFFFFFFF
const FILE_A uint64 = 0x0101010101010101
const FILE_H uint64 = 0x8080808080808080
const RANK_1 uint64 = 0xFF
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

// ==== 3. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const (
	ASK_WHITE = 1
	ASK_BLACK = 2
	ASK_BOTH  = 3
)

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
	var t1 uint64
	if several(dark) {
		t1 = ^DARK_SQUARES
	} else {
		t1 = 0
	}
	var t2 uint64
	if several(light) {
		t2 = DARK_SQUARES
	} else {
		t2 = 0
	}
	return t1 | t2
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

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
func lockLevel(c *Census, out *Reach) bool {
	wp := c.Wp
	bp := c.Bp
	if pawnsBreak(fillNorth(wp, ^(bp & ^c.Wk)), fillSouth(bp, ^(wp & ^c.Bk))) {
		return false
	}
	wFixed := wp
	bFixed := bp
	wKing := c.Wk
	bKing := c.Bk
	wTake := c.Wk
	bTake := c.Bk
	wWall := ALL
	bWall := ALL
	changed := true
	for changed {
		wWallBefore := wWall
		bWallBefore := bWall
		wWall = wp & ^bTake
		bWall = bp & ^wTake
		wf := wFixed & wWall & south(bWall|wFixed)
		bf := bFixed & bWall & north(wWall|bFixed)
		if wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed {
			break
		}
		w := wKing
		b := bKing
		wOpen := ^(wf | sideways(south(bf)))
		bOpen := ^(bf | sideways(north(wf)))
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

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
func lockCensus(c *Census, ask int) int {
	if (c.WTwin | c.BTwin) != 0 {
		return 0
	}
	var s Reach
	if !lockLevel(c, &s) {
		return 0
	}
	return ask & ^netLeaksTo(c, &s, ask)
}

// ==== 4. The answers ====

// No game reaches a board without both kings, or with the two side by side.
func kingsStand(p *Pieces) bool {
	if p.WhiteKing == 0 || p.BlackKing == 0 || several(p.WhiteKing) || several(p.BlackKing) {
		return false
	}
	return (zone(p.WhiteKing) & p.BlackKing) == 0
}

// Of the sides in ask, those the lock proves.
func provenSides(p *Pieces, ask int) int {
	if p.Others != 0 || p.EnPassant || !kingsStand(p) {
		return 0
	}
	var c Census
	c.Wp = p.WhitePawns
	c.Bp = p.BlackPawns
	c.Wk = p.WhiteKing
	c.Bk = p.BlackKing
	c.Wb = p.WhiteBishops
	c.Bb = p.BlackBishops
	c.WTwin = twinSquares(c.Wb)
	c.BTwin = twinSquares(c.Bb)
	return lockCensus(&c, ask)
}

// Can White (white = true) or Black never be mated, by the lock detector?
func CannotBeMated(p *Pieces, white bool) bool {
	var t3 int
	if white {
		t3 = ASK_WHITE
	} else {
		t3 = ASK_BLACK
	}
	return provenSides(p, t3) != 0
}

// Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
func NeverMated(p *Pieces) int {
	return provenSides(p, ASK_BOTH)
}

// ==== 5. A FEN's pieces ====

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
	p.Others = sets[6] | sets[7] | sets[8] | sets[9] | sets[10] | sets[11]
	return nextField(text, n, i)
}

// The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
// a pawn can capture onto it.
func readFields(p *Pieces, text []uint8, n int, from int) {
	white := from >= n || int(text[from]) != 'b'
	i := nextField(text, n, from)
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
	var t4 uint64
	if white {
		t4 = sideways(south(target)) & p.WhitePawns
	} else {
		t4 = sideways(north(target)) & p.BlackPawns
	}
	p.EnPassant = t4 != 0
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
