// Package mateless is Mateless's arbiter: can this side still be mated? On the standard library only; see
// ../README.md. Bitboards, magic bitboards, moves made and taken back in place. A uint64 is a set of squares, bit 0 = a1.
package mateless

import (
	"errors"
	"math/bits"
)

// ==== 1. Pieces, colours, squares ====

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
const MAX_MOVES = 256

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
const (
	FLAG_CASTLE     = 1
	FLAG_EN_PASSANT = 2
	FLAG_DOUBLE     = 4
	FLAG_PROMOTION  = 8
)

var PROMOTIONS = [4]uint8{
	QUEEN, ROOK, BISHOP, KNIGHT,
}

// ==== 2. Bitboards ====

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

// The tables, filled once by buildTables.
var knightFrom [64]uint64
var kingFrom [64]uint64
var whitePawnFrom [64]uint64
var blackPawnFrom [64]uint64
var between [4096]uint64 // [a << 6 | b]: the squares strictly between a and b on one line
var lineOf [4096]uint64  // the whole line through a and b
var rookMask [64]uint64
var bishopMask [64]uint64
var rookShift [64]int
var bishopShift [64]int
var rookAt [64]int
var bishopAt [64]int
var sliderFrom [107648]uint64 // the magic bitboards' attack sets, rooks and bishops
var rookOpen [64]uint64       // on an empty board
var bishopOpen [64]uint64
var tablesBuilt = false

// Magic numbers, found once by random search; building the tables checks every one of them.
var ROOK_MAGIC = [64]uint64{
	0x1080004008801020, 0x0840092002C03000, 0x1900200010400900, 0x0880100008000480, 0x4200100420080200,
	0x8100020100080400, 0x0200040110886200, 0x0200008040220411, 0x0404800084400220, 0x0000401000402000,
	0x0086001081220440, 0x0408800800100280, 0x000A001201040820, 0x8848800200840080, 0x4001000100040200,
	0x0442000102105084, 0x9080010020804100, 0x0040404000201009, 0x0000808010002009, 0x2200090021D00100,
	0x0008008008040080, 0x0004004002010040, 0x0011040008015042, 0x00000A0001768104, 0x0000800080204009,
	0x2010004140002001, 0x9800200280100080, 0x1000100080080080, 0x0442000A00049020, 0x2100040080020080,
	0x0800120400900148, 0x0010040A00128541, 0x2800804000800030, 0x1010002000400041, 0x4000200011004100,
	0x0610008410800800, 0x0400802402800800, 0xC100020080800400, 0x0002000802000401, 0x0182085882000401,
	0x0220204000808000, 0x2860100040024022, 0x0001002004110040, 0x99101042000A0020, 0x0004080004008080,
	0x0010040002008080, 0x2012004881020004, 0x8300842444820011, 0x0088403882010200, 0x0820400080210100,
	0x0110910040A00300, 0x0801100280080480, 0x0242009008200600, 0x1002000489500200, 0x0040800200010080,
	0x0091800041000080, 0x0000209300488001, 0x04C1002414824001, 0x020020000B001041, 0x7000100004200901,
	0x8002002004100802, 0x30010002084C0007, 0x0888221800813004, 0x4000002840840112,
}
var BISHOP_MAGIC = [64]uint64{
	0xA010041108003100, 0x006082020A002900, 0x6810010619200000, 0x08281A0520000408, 0x0001104001000400,
	0x0018901008048400, 0x00040A0210245280, 0x000200210808A402, 0x9140048410821200, 0x0800091010820041,
	0x20504804832202C0, 0x0100091401081000, 0x8021011140000012, 0x0810020804450400, 0x208B0542109008A2,
	0x0080084A08040204, 0x0040E2A80811244C, 0x2505022008008108, 0x0430220100420040, 0x010A040420220040,
	0x1105000290400000, 0x0093001200822120, 0x4000A62048043004, 0x280120048A015004, 0x006090002A020814,
	0x44042000240800D0, 0x01102800040A4400, 0x1004080080220040, 0x0001001011004024, 0x0010044000805040,
	0x0914041200820100, 0x0004821012821480, 0x0024040500C05021, 0x0088611002080200, 0x0116080A00040020,
	0x4000020080080080, 0x2450450140840040, 0x0000880201484100, 0x0222020404020092, 0x8081110600002E00,
	0x2842101105000801, 0x1100809008001025, 0x00020202221C0400, 0x0422014022009020, 0x0210046102100C00,
	0xC004008082029102, 0x00AA461801101200, 0x0404080080201108, 0x020542108C205002, 0x0410544804100100,
	0x0040910841100000, 0x0400200042021100, 0x00004204850400C0, 0x0200100410A42102, 0x1040020801210102,
	0x0805040410420000, 0x2884804130100200, 0x800C262201242000, 0x1058000194108800, 0x0014221054420204,
	0x0104000012A02200, 0x0200881003300100, 0x0140400202840100, 0x0402020801010201,
}

func rookFrom(sq int, occ uint64) uint64 {
	return sliderFrom[rookAt[sq]+int(((occ&rookMask[sq])*ROOK_MAGIC[sq])>>(uint(rookShift[sq])&63))]
}

func bishopFrom(sq int, occ uint64) uint64 {
	return sliderFrom[bishopAt[sq]+int(((occ&bishopMask[sq])*BISHOP_MAGIC[sq])>>(uint(bishopShift[sq])&63))]
}

func onBoard(file int, rank int) bool {
	return file >= 0 && file < 8 && rank >= 0 && rank < 8
}

// The squares from sq on in one direction, up to and with the first one of occ.
func ray(sq int, df int, dr int, occ uint64) uint64 {
	var w uint64
	f := (sq & 7) + df
	r := (sq >> 3) + dr
	for onBoard(f, r) {
		b := bit(8*r + f)
		w |= b
		if (occ & b) != 0 {
			break
		}
		f += df
		r += dr
	}
	return w
}

func rookRays(sq int, occ uint64) uint64 {
	return ray(sq, 1, 0, occ) | ray(sq, -1, 0, occ) | ray(sq, 0, 1, occ) | ray(sq, 0, -1, occ)
}

func bishopRays(sq int, occ uint64) uint64 {
	return ray(sq, 1, 1, occ) | ray(sq, 1, -1, occ) | ray(sq, -1, 1, occ) | ray(sq, -1, -1, occ)
}

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
func fillMagic(sq int, rook bool, at int) int {
	fileEnds := RANK_1 | RANK_8
	rankEnds := FILE_A | FILE_H
	edges := (fileEnds & ^(RANK_1 << (uint(sq&56) & 63))) | (rankEnds & ^(FILE_A << (uint(sq&7) & 63)))
	var t1 uint64
	if rook {
		t1 = rookRays(sq, 0)
	} else {
		t1 = bishopRays(sq, 0)
	}
	mask := t1 & ^edges
	var magic uint64
	if rook {
		magic = ROOK_MAGIC[sq]
	} else {
		magic = BISHOP_MAGIC[sq]
	}
	var occ uint64
	bits := bits.OnesCount64(mask)
	size := 1 << (uint(bits) & 63)
	for i := 0; i < size; i++ {
		var set uint64
		if rook {
			set = rookRays(sq, occ)
		} else {
			set = bishopRays(sq, occ)
		}
		slot := at + int((occ*magic)>>(uint(64-bits)&63))
		if sliderFrom[slot] != 0 && sliderFrom[slot] != set {
			panic("a magic number is wrong")
		}
		sliderFrom[slot] = set
		occ = (occ - mask) & mask
	}
	if rook {
		rookMask[sq] = mask
		rookShift[sq] = 64 - bits
		rookAt[sq] = at
	} else {
		bishopMask[sq] = mask
		bishopShift[sq] = 64 - bits
		bishopAt[sq] = at
	}
	return at + size
}

func buildTables() {
	if tablesBuilt {
		return
	}
	at := 0
	for sq := 0; sq < 64; sq++ {
		b := bit(sq)
		one := sideways(b)
		two := sideways2(b)
		knightFrom[sq] = (one << 16) | (one >> 16) | (two << 8) | (two >> 8)
		kingFrom[sq] = zone(b) & ^b
		whitePawnFrom[sq] = sideways(b << 8)
		blackPawnFrom[sq] = sideways(b >> 8)
	}
	for sq := 0; sq < 64; sq++ {
		at = fillMagic(sq, true, at)
	}
	for sq := 0; sq < 64; sq++ {
		at = fillMagic(sq, false, at)
	}
	for sq := 0; sq < 64; sq++ {
		rookOpen[sq] = rookFrom(sq, 0)
		bishopOpen[sq] = bishopFrom(sq, 0)
	}
	for a := 0; a < 64; a++ {
		for b := 0; b < 64; b++ {
			ab := bit(a) | bit(b)
			if (rookOpen[a] & bit(b)) != 0 {
				between[(a<<6)|b] = rookFrom(a, ab) & rookFrom(b, ab)
				lineOf[(a<<6)|b] = (rookOpen[a] & rookOpen[b]) | ab
			}
			if (bishopOpen[a] & bit(b)) != 0 {
				between[(a<<6)|b] = bishopFrom(a, ab) & bishopFrom(b, ab)
				lineOf[(a<<6)|b] = (bishopOpen[a] & bishopOpen[b]) | ab
			}
		}
	}
	tablesBuilt = true
}

// ==== 3. The position ====

type Position struct {
	Bb           [16]uint64 // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
	Side         int        // the side to move
	EnPassant    int        // the en passant square, only while a legal capture onto it exists
	Halfmove     int        // plies since the last capture or pawn move
	Castling     int        // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
	Board        [64]uint8  // the man on each square
	RightsAt     [64]uint8  // the rights lost when a man leaves or lands on a square
	CastlingRook [4]uint8   // the square of each right's rook
}

func men(p *Position, man int) uint64 {
	return p.Bb[man]
}

func occupied(p *Position) uint64 {
	return p.Bb[WHITE] | p.Bb[BLACK]
}

func kingSquare(p *Position, colour int) int {
	return bits.TrailingZeros64(p.Bb[colour|KING])
}

func copyPosition(to *Position, from *Position) {
	to.Side = from.Side
	to.EnPassant = from.EnPassant
	to.Halfmove = from.Halfmove
	to.Castling = from.Castling
	for i := 0; i < 16; i++ {
		to.Bb[i] = from.Bb[i]
	}
	for i := 0; i < 64; i++ {
		to.Board[i] = from.Board[i]
	}
	for i := 0; i < 64; i++ {
		to.RightsAt[i] = from.RightsAt[i]
	}
	for i := 0; i < 4; i++ {
		to.CastlingRook[i] = from.CastlingRook[i]
	}
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
func attackedBy(p *Position, sq int, by int, occ uint64) bool {
	var pawn uint64
	if by == WHITE {
		pawn = blackPawnFrom[sq]
	} else {
		pawn = whitePawnFrom[sq]
	}
	if (pawn & men(p, by|PAWN)) != 0 {
		return true
	}
	if (knightFrom[sq] & men(p, by|KNIGHT)) != 0 {
		return true
	}
	if (kingFrom[sq] & men(p, by|KING)) != 0 {
		return true
	}
	queens := men(p, by|QUEEN)
	rooks := men(p, by|ROOK) | queens
	bishops := men(p, by|BISHOP) | queens
	if (rookOpen[sq]&rooks) != 0 && (rookFrom(sq, occ)&rooks) != 0 {
		return true
	}
	return (bishopOpen[sq]&bishops) != 0 && (bishopFrom(sq, occ)&bishops) != 0
}

// Is the side to move in check?
func inCheck(p *Position) bool {
	return attackedBy(p, kingSquare(p, p.Side), p.Side^WHITE, occupied(p))
}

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
	for r != 0 {
		a |= rookFrom(bits.TrailingZeros64(r), occ)
		r &= r - 1
	}
	b := bb[by|BISHOP] | bb[by|QUEEN]
	for b != 0 {
		a |= bishopFrom(bits.TrailingZeros64(b), occ)
		b &= b - 1
	}
	return a
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
func enPassantLegal(p *Position, from int, to int) bool {
	us := p.Side
	them := us ^ WHITE
	king := kingSquare(p, us)
	captured := bit(to ^ 8)
	occ := (occupied(p) & ^bit(from) & ^captured) | bit(to)
	var pawn uint64
	if us == WHITE {
		pawn = whitePawnFrom[king]
	} else {
		pawn = blackPawnFrom[king]
	}
	if (pawn & men(p, them|PAWN) & ^captured) != 0 {
		return false
	}
	if (knightFrom[king] & men(p, them|KNIGHT)) != 0 {
		return false
	}
	queens := men(p, them|QUEEN)
	if (rookFrom(king, occ) & (men(p, them|ROOK) | queens)) != 0 {
		return false
	}
	return (bishopFrom(king, occ) & (men(p, them|BISHOP) | queens)) == 0
}

// Can a pawn of the side to move legally capture onto sq en passant?
func canCaptureEnPassant(p *Position, sq int) bool {
	var t2 uint64
	if p.Side == WHITE {
		t2 = blackPawnFrom[sq]
	} else {
		t2 = whitePawnFrom[sq]
	}
	w := t2 & men(p, p.Side|PAWN)
	for w != 0 {
		if enPassantLegal(p, bits.TrailingZeros64(w), sq) {
			return true
		}
		w &= w - 1
	}
	return false
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
type Context struct {
	King   int
	Checks int
	Evade  uint64
	Pinned uint64
}

func look(p *Position, c *Context) {
	us := p.Side
	them := us ^ WHITE
	king := kingSquare(p, us)
	occ := occupied(p)
	queens := men(p, them|QUEEN)
	rooks := men(p, them|ROOK) | queens
	bishops := men(p, them|BISHOP) | queens
	var pawn uint64
	if us == WHITE {
		pawn = whitePawnFrom[king]
	} else {
		pawn = blackPawnFrom[king]
	}
	check := (knightFrom[king] & men(p, them|KNIGHT)) | (pawn & men(p, them|PAWN))
	var pinned uint64
	snipers := (rookOpen[king] & rooks) | (bishopOpen[king] & bishops)
	for snipers != 0 { // sliders on a line with the king: a check, or a pin when one man stands between
		s := bits.TrailingZeros64(snipers)
		onLine := between[(king<<6)|s] & occ
		snipers &= snipers - 1
		if onLine == 0 {
			check |= bit(s)
		} else if !several(onLine) {
			pinned |= onLine & men(p, us)
		}
	}
	c.King = king
	c.Pinned = pinned
	if check == 0 {
		c.Checks = 0
	} else if several(check) {
		c.Checks = 2
	} else {
		c.Checks = 1
	}
	if check == 0 {
		c.Evade = ALL
	} else if several(check) {
		c.Evade = 0
	} else {
		c.Evade = between[(king<<6)|bits.TrailingZeros64(check)] | check
	}
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
func castlingOpen(occ uint64, king int, rook int) bool {
	rank := king & 56
	var t3 int
	if rook > king {
		t3 = 6
	} else {
		t3 = 2
	}
	kingTo := rank | t3
	var t4 int
	if rook > king {
		t4 = 5
	} else {
		t4 = 3
	}
	rookTo := rank | t4
	way := between[(king<<6)|kingTo] | between[(rook<<6)|rookTo] | bit(kingTo) | bit(rookTo)
	return (way & occ & ^bit(king) & ^bit(rook)) == 0
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
func castlingSafe(p *Position, king int, rook int, attacks uint64) bool {
	them := p.Side ^ WHITE
	rank := king & 56
	var t5 int
	if rook > king {
		t5 = 6
	} else {
		t5 = 2
	}
	kingTo := rank | t5
	var t6 int
	if rook > king {
		t6 = 5
	} else {
		t6 = 3
	}
	rookTo := rank | t6
	if ((between[(king<<6)|kingTo] | bit(kingTo)) & attacks) != 0 {
		return false
	}
	after := (occupied(p) & ^bit(king) & ^bit(rook)) | bit(kingTo) | bit(rookTo) // the rook may have stood in a rook's way
	return (rookFrom(kingTo, after) & (men(p, them|ROOK) | men(p, them|QUEEN))) == 0
}

// The legal targets of the king of the side to move: its steps and its castlings.
func kingTargets(p *Position, c *Context) uint64 {
	us := p.Side
	king := c.King
	occ := occupied(p)
	targets := kingFrom[king] & ^men(p, us)
	var castles uint64
	if p.Castling != 0 && c.Checks == 0 {
		var first int
		if us == WHITE {
			first = 0
		} else {
			first = 2
		}
		for i := first; i < first+2; i++ {
			if ((p.Castling>>(uint(i)&63))&1) != 0 && castlingOpen(occ, king, int(p.CastlingRook[i])) {
				castles |= bit(int(p.CastlingRook[i]))
			}
		}
	}
	if (targets | castles) == 0 {
		return 0
	}
	attacks := attacksOf(p.Bb[:], us^WHITE, occ & ^bit(king))
	targets &^= attacks
	for castles != 0 {
		rook := bits.TrailingZeros64(castles)
		castles &= castles - 1
		if castlingSafe(p, king, rook, attacks) {
			targets |= bit(rook)
		}
	}
	return targets
}

// The legal targets of the man on from, a man of the side to move.
func targetsOf(p *Position, from int, c *Context) uint64 {
	kind := int(p.Board[from]) & 7
	us := p.Side
	if kind == KING {
		return kingTargets(p, c)
	}
	allowed := c.Evade
	if (c.Pinned & bit(from)) != 0 {
		allowed &= lineOf[(c.King<<6)|from]
	}
	if kind == PAWN {
		white := us == WHITE
		empty := ^occupied(p)
		one := ahead(bit(from), white) & empty
		var t7 uint64
		if white {
			t7 = RANK_3
		} else {
			t7 = RANK_6
		}
		two := ahead(one&t7, white) & empty
		var hits uint64
		if white {
			hits = whitePawnFrom[from]
		} else {
			hits = blackPawnFrom[from]
		}
		targets := (one | two | (hits & men(p, us^WHITE))) & allowed
		if p.EnPassant != NO_SQUARE && (hits&bit(p.EnPassant)) != 0 && enPassantLegal(p, from, p.EnPassant) {
			targets |= bit(p.EnPassant)
		}
		return targets
	}
	allowed &^= men(p, us)
	if kind == KNIGHT {
		return knightFrom[from] & allowed
	}
	if kind == BISHOP {
		return bishopFrom(from, occupied(p)) & allowed
	}
	if kind == ROOK {
		return rookFrom(from, occupied(p)) & allowed
	}
	return (rookFrom(from, occupied(p)) | bishopFrom(from, occupied(p))) & allowed
}

// The flags of the move from -> to of a man of this kind.
func flagsOf(p *Position, kind int, from int, to int) int {
	if kind == PAWN {
		if to == p.EnPassant {
			return FLAG_EN_PASSANT
		}
		if to == from+16 || from == to+16 {
			return FLAG_DOUBLE
		}
		if to < 8 || to > 55 {
			return FLAG_PROMOTION
		}
		return 0
	}
	if kind == KING && (men(p, p.Side)&bit(to)) != 0 {
		return FLAG_CASTLE
	}
	return 0
}

// The pawns of the side to move that no move is left to, pins and checks aside.
func stuckPawns(p *Position) uint64 {
	if p.EnPassant != NO_SQUARE {
		return 0
	}
	empty := ^occupied(p)
	enemies := men(p, p.Side^WHITE)
	var free uint64
	if p.Side == WHITE {
		free = (empty >> 8) | sideways(enemies>>8)
	} else {
		free = (empty << 8) | sideways(enemies<<8)
	}
	return men(p, p.Side|PAWN) & ^free
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
func writeMoves(p *Position, out []int, at int) int {
	var c Context
	look(p, &c)
	n := at
	own := men(p, p.Side) & ^stuckPawns(p)
	for own != 0 {
		from := bits.TrailingZeros64(own)
		kind := int(p.Board[from]) & 7
		targets := targetsOf(p, from, &c)
		own &= own - 1
		for targets != 0 {
			to := bits.TrailingZeros64(targets)
			targets &= targets - 1
			out[n] = from | (to << 6) | (flagsOf(p, kind, from, to) << 12)
			n++
		}
	}
	return n - at
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
func LegalMoves(p *Position, out []int) int {
	return writeMoves(p, out, 0)
}

// How many legal moves there are, each promotion counted.
func countMoves(p *Position) int {
	var c Context
	look(p, &c)
	n := 0
	own := men(p, p.Side)
	pawns := men(p, p.Side|PAWN) & ^c.Pinned
	if p.EnPassant == NO_SQUARE { // the pawns that are not pinned, all at once
		white := p.Side == WHITE
		empty := ^occupied(p)
		enemies := men(p, p.Side^WHITE)
		var last uint64
		if white {
			last = RANK_8
		} else {
			last = RANK_1
		}
		one := ahead(pawns, white) & empty
		var t8 uint64
		if white {
			t8 = RANK_3
		} else {
			t8 = RANK_6
		}
		two := ahead(one&t8, white) & empty & c.Evade
		up := ahead(pawns, white)
		left := (up >> 1) & ^FILE_H & enemies & c.Evade
		right := (up << 1) & ^FILE_A & enemies & c.Evade
		one &= c.Evade
		n = bits.OnesCount64(one) + bits.OnesCount64(two) + bits.OnesCount64(left) + bits.OnesCount64(right)
		if ((one | left | right) & last) != 0 {
			n += 3 * (bits.OnesCount64(one&last) + bits.OnesCount64(left&last) + bits.OnesCount64(right&last))
		}
		own &^= pawns
	}
	for own != 0 {
		from := bits.TrailingZeros64(own)
		targets := targetsOf(p, from, &c)
		own &= own - 1
		n += bits.OnesCount64(targets)
		if (int(p.Board[from]) & 7) == PAWN {
			n += 3 * bits.OnesCount64(targets&(RANK_1|RANK_8))
		}
	}
	return n
}

// How the side to move stands: PLAYING while it has a legal move.
const (
	PLAYING    = 0
	STALEMATED = 1
	MATED      = 2
)

func standing(p *Position) int {
	var c Context
	look(p, &c)
	us := p.Side
	own := men(p, us)
	occ := occupied(p)
	if c.Checks == 0 { // out of check, any move of a man that is not pinned will do: no attack map needed
		free := ^c.Pinned
		pawns := men(p, us|PAWN) & free
		if (ahead(pawns, us == WHITE) & ^occ) != 0 {
			return PLAYING
		}
		w := men(p, us|KNIGHT) & free
		for w != 0 {
			if (knightFrom[bits.TrailingZeros64(w)] & ^own) != 0 {
				return PLAYING
			}
			w &= w - 1
		}
		w = (men(p, us|BISHOP) | men(p, us|QUEEN)) & free
		for w != 0 {
			if (bishopFrom(bits.TrailingZeros64(w), occ) & ^own) != 0 {
				return PLAYING
			}
			w &= w - 1
		}
		w = (men(p, us|ROOK) | men(p, us|QUEEN)) & free
		for w != 0 {
			if (rookFrom(bits.TrailingZeros64(w), occ) & ^own) != 0 {
				return PLAYING
			}
			w &= w - 1
		}
	}
	if kingTargets(p, &c) != 0 {
		return PLAYING
	}
	if c.Checks == 2 && p.EnPassant == NO_SQUARE {
		return MATED
	}
	rest := own & ^stuckPawns(p) & ^bit(c.King)
	for rest != 0 {
		if targetsOf(p, bits.TrailingZeros64(rest), &c) != 0 {
			return PLAYING
		}
		rest &= rest - 1
	}
	if c.Checks > 0 {
		return MATED
	}
	return STALEMATED
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
func make_(p *Position, move int, promotion int) uint64 {
	from := move & 63
	to := (move >> 6) & 63
	flags := move >> 12
	us := p.Side
	them := us ^ WHITE
	man := int(p.Board[from])
	captured := 0
	castling := p.Castling
	halfmove := p.Halfmove
	enPassant := p.EnPassant
	f := bit(from)
	t := bit(to)
	if (flags & FLAG_CASTLE) != 0 {
		rook := us | ROOK
		rank := from & 56
		var t9 int
		if to > from {
			t9 = 6
		} else {
			t9 = 2
		}
		kingTo := rank | t9
		var t10 int
		if to > from {
			t10 = 5
		} else {
			t10 = 3
		}
		rookTo := rank | t10
		p.Bb[man] ^= f ^ bit(kingTo)
		p.Bb[rook] ^= t ^ bit(rookTo)
		p.Bb[us] ^= f ^ t ^ bit(kingTo) ^ bit(rookTo)
		p.Board[from] = 0
		p.Board[to] = 0
		p.Board[kingTo] = uint8(man)
		p.Board[rookTo] = uint8(rook)
		p.Halfmove = halfmove + 1
	} else {
		captured = int(p.Board[to])
		if captured != 0 {
			p.Bb[captured] ^= t
			p.Bb[them] ^= t
		} else if (flags & FLAG_EN_PASSANT) != 0 {
			p.Bb[them|PAWN] ^= bit(to ^ 8)
			p.Bb[them] ^= bit(to ^ 8)
			p.Board[to^8] = 0
		}
		var now int
		if (flags & FLAG_PROMOTION) != 0 {
			now = us | promotion
		} else {
			now = man
		}
		p.Bb[man] ^= f
		p.Bb[now] ^= t
		p.Bb[us] ^= f | t
		p.Board[from] = 0
		p.Board[to] = uint8(now)
		if captured != 0 || (man&7) == PAWN {
			p.Halfmove = 0
		} else {
			p.Halfmove = halfmove + 1
		}
	}
	if castling != 0 {
		p.Castling = castling & ^(int(p.RightsAt[from]) | int(p.RightsAt[to]))
	}
	p.Side = them
	p.EnPassant = NO_SQUARE
	if (flags&FLAG_DOUBLE) != 0 && canCaptureEnPassant(p, (from+to)>>1) {
		p.EnPassant = (from + to) >> 1
	}
	return uint64(move|(man<<16)|(captured<<20)|(castling<<24)) | (uint64(enPassant+1) << 28) | (uint64(halfmove) << 35)
}

// Takes back a move, from what make returned.
func unmake(p *Position, undo uint64) {
	low := int(undo & 0x000000000FFFFFFF)
	from := low & 63
	to := (low >> 6) & 63
	flags := (low >> 12) & 15
	man := (low >> 16) & 15
	captured := (low >> 20) & 15
	them := p.Side
	us := them ^ WHITE
	f := bit(from)
	t := bit(to)
	if (flags & FLAG_CASTLE) != 0 {
		rook := us | ROOK
		rank := from & 56
		var t11 int
		if to > from {
			t11 = 6
		} else {
			t11 = 2
		}
		kingTo := rank | t11
		var t12 int
		if to > from {
			t12 = 5
		} else {
			t12 = 3
		}
		rookTo := rank | t12
		p.Bb[man] ^= f ^ bit(kingTo)
		p.Bb[rook] ^= t ^ bit(rookTo)
		p.Bb[us] ^= f ^ t ^ bit(kingTo) ^ bit(rookTo)
		p.Board[kingTo] = 0
		p.Board[rookTo] = 0
		p.Board[from] = uint8(man)
		p.Board[to] = uint8(rook)
	} else {
		p.Bb[int(p.Board[to])] ^= t
		p.Bb[man] ^= f
		p.Bb[us] ^= f | t
		p.Board[from] = uint8(man)
		p.Board[to] = uint8(captured)
		if captured != 0 {
			p.Bb[captured] ^= t
			p.Bb[them] ^= t
		} else if (flags & FLAG_EN_PASSANT) != 0 {
			p.Bb[them|PAWN] ^= bit(to ^ 8)
			p.Bb[them] ^= bit(to ^ 8)
			p.Board[to^8] = uint8(them | PAWN)
		}
	}
	p.Side = us
	p.Castling = (low >> 24) & 15
	p.EnPassant = int((undo>>28)&0x7F) - 1
	p.Halfmove = int(undo >> 35)
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
func linesOf(p *Position, depth int, moves []int, at int) uint64 {
	if depth == 1 {
		return uint64(countMoves(p))
	}
	n := writeMoves(p, moves, at)
	var lines uint64
	for i := at; i < at+n; i++ {
		var choices int
		if ((moves[i] >> 12) & FLAG_PROMOTION) != 0 {
			choices = 4
		} else {
			choices = 1
		}
		for c := 0; c < choices; c++ {
			undo := make_(p, moves[i], int(PROMOTIONS[c]))
			lines += linesOf(p, depth-1, moves, at+MAX_MOVES)
			unmake(p, undo)
		}
	}
	return lines
}

func Perft(p *Position, depth int) uint64 {
	if depth <= 0 {
		return 1
	}
	moves := make([]int, MAX_MOVES*depth)
	lines := linesOf(p, depth, moves, 0)
	return lines
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
const WORDS = 4

func writeCode(p *Position, out []uint64, at int) {
	b := p.Bb[:]
	pawns := b[1] | b[9]
	kings := b[2] | b[10]
	queens := b[3] | b[11]
	knights := b[4] | b[12]
	rooks := b[5] | b[13]
	bishops := b[6] | b[14]
	middle := kings | queens | bishops
	last := b[WHITE]
	if p.Castling != 0 {
		for i := 0; i < 4; i++ {
			if ((p.Castling >> (uint(i) & 63)) & 1) != 0 {
				middle |= bit(int(p.CastlingRook[i]))
			}
		}
	}
	if p.EnPassant != NO_SQUARE {
		last |= bit(p.EnPassant)
	}
	out[at] = pawns | queens | rooks
	out[at+1] = middle
	out[at+2] = knights | rooks | bishops
	if p.Side == WHITE {
		out[at+3] = last
	} else {
		out[at+3] = ^last
	}
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
const (
	SLOT       = 5
	FIRST_BITS = 8
)

type PositionSet struct {
	Slots      []uint64 // 1 << bits slots, with room for 1 << room
	Spare      []uint64 // the table before the last growth, for the next one
	Bits       int
	Room       int
	SpareRoom  int
	Generation int
	Used       int
}

func setStart(s *PositionSet) {
	s.Bits = FIRST_BITS
	s.Room = FIRST_BITS
	s.Generation = 1
	s.Used = 0
	s.SpareRoom = 0
	s.Slots = make([]uint64, SLOT<<(uint(FIRST_BITS)&63))
	s.Spare = make([]uint64, SLOT)
}

func setClear(s *PositionSet) {
	for s.Bits > FIRST_BITS && 40*s.Used < (7<<(uint(s.Bits)&63)) {
		s.Bits-- // as large as the last search needed
	}
	if s.Generation > 2147483392 {
		s.Generation = 0
		for i := 0; i < (SLOT << (uint(s.Room) & 63)); i++ {
			s.Slots[i] = 0
		}
		for i := 0; i < (SLOT << (uint(s.SpareRoom) & 63)); i++ {
			s.Spare[i] = 0
		}
	}
	s.Generation++
	s.Used = 0
}

// Where in a table of 1 << bits slots the search for a code begins.
func codeHash(a uint64, b uint64, c uint64, d uint64, bits int) int {
	mixed := a ^ ((b << 16) | (b >> 48)) ^ ((c << 32) | (c >> 32)) ^ ((d << 48) | (d >> 16))
	return int((mixed * 0x9E3779B97F4A7C15) >> (uint(64-bits) & 63))
}

// The slot of the code k[at..]: its own, or the free one where it goes.
func setFind(s *PositionSet, k []uint64, at int) int {
	a := k[at]
	b := k[at+1]
	c := k[at+2]
	d := k[at+3]
	slot := codeHash(a, b, c, d, s.Bits)
	last := (1 << (uint(s.Bits) & 63)) - 1
	i := SLOT * slot
	for int(s.Slots[i]>>16) == s.Generation && (s.Slots[i+1] != a || s.Slots[i+2] != b || s.Slots[i+3] != c || s.Slots[i+4] != d) {
		slot = (slot + 1) & last
		i = SLOT * slot
	}
	return i
}

// Twice the slots: the positions move into the other table, under a new generation.
func setGrow(s *PositionSet) {
	old := s.Slots
	size := 1 << (uint(s.Bits) & 63)
	before := s.Generation
	room := s.Room
	s.Bits++
	if s.SpareRoom < s.Bits {
		s.Spare = make([]uint64, SLOT<<(uint(s.Bits)&63))
		s.SpareRoom = s.Bits
	}
	s.Slots = s.Spare
	s.Room = s.SpareRoom
	s.Spare = old
	s.SpareRoom = room
	s.Generation++
	for i := 0; i < SLOT*size; i += 5 {
		if int(old[i]>>16) != before {
			continue
		}
		to := setFind(s, old, i+1)
		s.Slots[to] = (uint64(s.Generation) << 16) | (old[i] & 0x000000000000FFFF)
		for j := 1; j < SLOT; j++ {
			s.Slots[to+j] = old[i+j]
		}
	}
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
func setPut(s *PositionSet, k []uint64, at int, tag int) int {
	i := setFind(s, k, at)
	if int(s.Slots[i]>>16) == s.Generation {
		return int(s.Slots[i] & 0x000000000000FFFF)
	}
	s.Slots[i] = (uint64(s.Generation) << 16) | uint64(tag)
	for j := 0; j < WORDS; j++ {
		s.Slots[i+1+j] = k[at+j]
	}
	s.Used++
	if 10*s.Used > (7 << (uint(s.Bits) & 63)) {
		setGrow(s)
	}
	return -1
}

// A new tag for a code of the set.
func setTag(s *PositionSet, k []uint64, at int, tag int) {
	i := setFind(s, k, at)
	s.Slots[i] = (uint64(s.Generation) << 16) | uint64(tag)
}

// ==== 8. The static tests: the sides that can never be mated ====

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

// The material test: has the mater of `flagged` too little material to mate at all?
func materialTest(p *Position, flagged int) bool {
	mater := flagged ^ WHITE
	if (men(p, mater|ROOK) | men(p, mater|QUEEN)) != 0 {
		return false
	}
	knights := men(p, mater|KNIGHT)
	bishops := men(p, mater|BISHOP)
	if (knights | bishops) == 0 {
		return men(p, mater|PAWN) == 0
	}
	if (men(p, WHITE|PAWN) | men(p, BLACK|PAWN)) != 0 {
		return false
	}
	ownKnights := men(p, flagged|KNIGHT)
	ownBishops := men(p, flagged|BISHOP)
	if knights != 0 {
		return bishops == 0 && !several(knights) && (ownKnights|ownBishops|men(p, flagged|ROOK)) == 0
	}
	dark := (bishops & DARK_SQUARES) != 0
	light := (bishops & ^DARK_SQUARES) != 0
	if dark && light {
		return false
	}
	var t13 uint64
	if dark {
		t13 = ^DARK_SQUARES
	} else {
		t13 = DARK_SQUARES
	}
	return (ownKnights | (ownBishops & t13)) == 0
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
	var t14 uint64
	if several(dark) {
		t14 = ^DARK_SQUARES
	} else {
		t14 = 0
	}
	var t15 uint64
	if several(light) {
		t15 = DARK_SQUARES
	} else {
		t15 = 0
	}
	return t14 | t15
}

func takeCensus(b []uint64, c *Census) {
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

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
func lockBoard(b []uint64, ask int) int {
	pieces := b[WHITE|KNIGHT] | b[WHITE|ROOK] | b[WHITE|QUEEN] | b[BLACK|KNIGHT] | b[BLACK|ROOK] | b[BLACK|QUEEN]
	if pieces != 0 {
		return 0
	}
	var c Census
	takeCensus(b, &c)
	return lockCensus(&c, ask)
}

func lockTest(p *Position, ask int) int {
	if p.EnPassant != NO_SQUARE {
		return 0
	}
	return lockBoard(p.Bb[:], ask)
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
const (
	TEST_MATERIAL = 1
	TEST_LOCK     = 2
	TEST_BOTH     = 3
)

// Of the sides in ask, those the static tests in `tests` prove.
func staticTests(p *Position, ask int, tests int) int {
	proven := 0
	if (tests & TEST_MATERIAL) != 0 {
		if (ask&ASK_WHITE) != 0 && materialTest(p, WHITE) {
			proven |= ASK_WHITE
		}
		if (ask&ASK_BLACK) != 0 && materialTest(p, BLACK) {
			proven |= ASK_BLACK
		}
	}
	if (tests&TEST_LOCK) != 0 && (ask & ^proven) != 0 {
		proven |= lockTest(p, ask & ^proven)
	}
	return proven
}

// Is the side to move in a pawn's check?
func pawnCheck(p *Position) bool {
	return (pawnHits(men(p, p.Side|KING), p.Side == WHITE) & men(p, (p.Side^WHITE)|PAWN)) != 0
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const (
	DOMINO_PLIES = 3
	DOMINO_MOVES = 10
)

// What a proof rests on, or why there is none.
const (
	MATERIAL = 0
	LOCK     = 1
	DOMINO   = 2
	STUCK    = 3
	DEEP     = 4
	RULES    = 5
	MATE     = 6
	HORIZON  = 7
	BUDGET   = 8
	NOTHING  = 9
)

var REASON_NAMES = [10]string{
	"material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", "",
}

// The memory of the searches; one is enough for any number of them, one after another.
type Search struct {
	Position Position
	Code     [4]uint64 // of the position a search stands at
	Seen     PositionSet
	Flagged  int // one side: the search's budget left and why it failed
	Budget   int
	Failure  int
	Budgets  [2]int // both sides at once: the same for each, and the sides whose search failed
	Failures [2]int
	Dead     int
	Moves    int // the moves played for the last answer
}

// The static tests that a move can change, asked after it while no en passant square stands.
func testsAfter(p *Position, checked bool, kind int, to int, flags int) int {
	capture := (int(p.Board[to]) != 0 && (flags&FLAG_CASTLE) == 0) || (flags&FLAG_EN_PASSANT) != 0
	var tests int
	if capture || (flags&FLAG_PROMOTION) != 0 {
		tests = TEST_MATERIAL
	} else {
		tests = 0
	}
	if capture || kind == PAWN || p.EnPassant != NO_SQUARE || checked {
		tests |= TEST_LOCK
	}
	return tests
}

func fails(s *Search, why int) bool {
	s.Failure = why
	return false
}

func domino(s *Search, depth int, tests int) bool {
	p := &s.Position
	writeCode(p, s.Code[:], 0)
	if setPut(&s.Seen, s.Code[:], 0, 0) >= 0 {
		return true // met before: looked at there
	}
	if tests != 0 && staticTests(p, askBit(s.Flagged), tests) != 0 {
		return true
	}
	if depth == 0 {
		stands := standing(p)
		if stands == PLAYING {
			return fails(s, HORIZON)
		}
		if stands == MATED && p.Side == s.Flagged {
			return fails(s, MATE)
		}
		return true
	}
	var c Context
	look(p, &c)
	checked := c.Checks > 0 && pawnCheck(p)
	any := false
	own := men(p, p.Side) & ^stuckPawns(p)
	for own != 0 {
		from := bits.TrailingZeros64(own)
		kind := int(p.Board[from]) & 7
		targets := targetsOf(p, from, &c)
		own &= own - 1
		if targets != 0 {
			any = true
		}
		for targets != 0 {
			to := bits.TrailingZeros64(targets)
			flags := flagsOf(p, kind, from, to)
			var choices int
			if (flags & FLAG_PROMOTION) != 0 {
				choices = 4
			} else {
				choices = 1
			}
			next := testsAfter(p, checked, kind, to, flags)
			targets &= targets - 1
			for i := 0; i < choices; i++ {
				if s.Budget <= 0 {
					return fails(s, BUDGET)
				}
				s.Budget--
				undo := make_(p, from|(to<<6)|(flags<<12), int(PROMOTIONS[i]))
				var t16 int
				if p.EnPassant == NO_SQUARE {
					t16 = next
				} else {
					t16 = 0
				}
				ok := domino(s, depth-1, t16)
				unmake(p, undo)
				if !ok {
					return false
				}
			}
		}
	}
	if !any && p.Side == s.Flagged && c.Checks > 0 {
		return fails(s, MATE)
	}
	return true
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
func run(s *Search, flagged int, plies int, budget int) bool {
	setClear(&s.Seen)
	s.Flagged = flagged
	s.Budget = budget
	s.Failure = NOTHING
	return domino(s, plies, 0)
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
func failBoth(s *Search, sides int, why int) {
	m := sides & ^s.Dead
	if (m & ASK_WHITE) != 0 {
		s.Failures[0] = why
	}
	if (m & ASK_BLACK) != 0 {
		s.Failures[1] = why
	}
	s.Dead |= m
}

// One more move for the sides in live: those that can pay for it.
func pay(s *Search, live int) int {
	spent := 0
	for i := 0; i < 2; i++ {
		if ((live >> (uint(i) & 63)) & 1) == 0 {
			continue
		}
		if s.Budgets[i] <= 0 {
			spent |= 1 << (uint(i) & 63)
		} else {
			s.Budgets[i]--
		}
	}
	if spent != 0 {
		failBoth(s, spent, BUDGET)
	}
	return live & ^spent
}

func dominoBoth(s *Search, depth int, live int, tests int) {
	p := &s.Position
	writeCode(p, s.Code[:], 0)
	met := setPut(&s.Seen, s.Code[:], 0, live)
	if met >= 0 {
		live &^= met
		if live == 0 {
			return
		}
		setTag(&s.Seen, s.Code[:], 0, met|live)
	}
	if tests != 0 {
		live &^= staticTests(p, live, tests)
	}
	if live == 0 {
		return
	}
	mated := askBit(p.Side)
	if depth == 0 {
		stands := standing(p)
		if stands == PLAYING {
			failBoth(s, live, HORIZON)
		} else if stands == MATED {
			failBoth(s, live&mated, MATE)
		}
		return
	}
	var c Context
	look(p, &c)
	checked := c.Checks > 0 && pawnCheck(p)
	any := false
	own := men(p, p.Side) & ^stuckPawns(p)
	for own != 0 {
		from := bits.TrailingZeros64(own)
		kind := int(p.Board[from]) & 7
		targets := targetsOf(p, from, &c)
		own &= own - 1
		if targets != 0 {
			any = true
		}
		for targets != 0 {
			to := bits.TrailingZeros64(targets)
			flags := flagsOf(p, kind, from, to)
			var choices int
			if (flags & FLAG_PROMOTION) != 0 {
				choices = 4
			} else {
				choices = 1
			}
			next := testsAfter(p, checked, kind, to, flags)
			targets &= targets - 1
			for i := 0; i < choices; i++ {
				live = pay(s, live)
				if live == 0 {
					return
				}
				undo := make_(p, from|(to<<6)|(flags<<12), int(PROMOTIONS[i]))
				var t17 int
				if p.EnPassant == NO_SQUARE {
					t17 = next
				} else {
					t17 = 0
				}
				dominoBoth(s, depth-1, live, t17)
				unmake(p, undo)
				live &^= s.Dead
				if live == 0 {
					return
				}
			}
		}
	}
	if !any && c.Checks > 0 {
		failBoth(s, live&mated, MATE)
	}
}

// Of the sides in ask, those the searches from p prove.
func runBoth(s *Search, p *Position, ask int, plies int, budget int) int {
	copyPosition(&s.Position, p)
	if ask == ASK_WHITE || ask == ASK_BLACK {
		var t18 int
		if ask == ASK_WHITE {
			t18 = WHITE
		} else {
			t18 = BLACK
		}
		proven := run(s, t18, plies, budget)
		s.Failures[ask>>1] = s.Failure
		if proven {
			return ask
		}
		return 0
	}
	setClear(&s.Seen)
	s.Budgets[0] = budget
	s.Budgets[1] = budget
	s.Failures[0] = NOTHING
	s.Failures[1] = NOTHING
	s.Dead = 0
	dominoBoth(s, plies, ask, 0)
	return ask & ^s.Dead
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
type Proof struct {
	Proven bool
	Reason int
	Moves  int
}

func answer(s *Search, proven bool, reason int) Proof {
	var a Proof
	a.Proven = proven
	a.Reason = reason
	a.Moves = s.Moves
	return a
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
func CannotBeMated(s *Search, p *Position, white bool) Proof {
	var flagged int
	if white {
		flagged = WHITE
	} else {
		flagged = BLACK
	}
	s.Moves = 0
	if materialTest(p, flagged) {
		return answer(s, true, MATERIAL)
	}
	if lockTest(p, askBit(flagged)) != 0 {
		return answer(s, true, LOCK)
	}
	copyPosition(&s.Position, p)
	proven := run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
	s.Moves = DOMINO_MOVES - s.Budget
	if proven {
		return answer(s, true, DOMINO)
	}
	return answer(s, false, s.Failure)
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
const (
	READ              = 0
	SYNTAX            = 1
	KINGS             = 2
	PAWN_RANK         = 3
	OPPONENT_IN_CHECK = 4
	PAWNS             = 5
	PIECES            = 6
	PROMOTED          = 7
	CAPTURES          = 8
	CHECKS            = 9
)

var FEN_ERRORS = [10]string{
	"", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks",
}

// Puts a man (or 0) on a square and returns the one that was there.
func put(p *Position, sq int, man int) int {
	before := int(p.Board[sq])
	if before != 0 {
		p.Bb[before] ^= bit(sq)
		p.Bb[before&WHITE] ^= bit(sq)
	}
	if man != 0 {
		p.Bb[man] |= bit(sq)
		p.Bb[man&WHITE] |= bit(sq)
	}
	p.Board[sq] = uint8(man)
	return before
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
func beyond(n int, start int) int {
	if n > start {
		return n - start
	}
	return 0
}

func materialProblem(p *Position) int {
	for i := 0; i < 2; i++ {
		var us int
		if i == 0 {
			us = WHITE
		} else {
			us = BLACK
		}
		pawns := bits.OnesCount64(men(p, us|PAWN))
		bishops := men(p, us|BISHOP)
		extra := beyond(bits.OnesCount64(men(p, us|QUEEN)), 1) + beyond(bits.OnesCount64(men(p, us|ROOK)), 2) + beyond(bits.OnesCount64(men(p, us|KNIGHT)), 2) + beyond(bits.OnesCount64(bishops&DARK_SQUARES), 1) + beyond(bits.OnesCount64(bishops & ^DARK_SQUARES), 1)
		if pawns > 8 {
			return PAWNS
		}
		if bits.OnesCount64(men(p, us)) > 16 {
			return PIECES
		}
		if extra > 8-pawns {
			return PROMOTED
		}
	}
	var fewest [9]int // [j]: the fewest file changes for the pawns so far, from the first j starting files
	for i := 0; i < 2; i++ {
		var us int
		if i == 0 {
			us = WHITE
		} else {
			us = BLACK
		}
		pawns := men(p, us|PAWN)
		pawnFile := FILE_A
		if (north(fillNorth(pawns, ALL)) & pawns) == 0 {
			continue // no two on one file: each may have stayed on its own
		}
		for j := 0; j < 9; j++ {
			fewest[j] = 0
		}
		for file := 0; file < 8; file++ {
			n := bits.OnesCount64(pawns & pawnFile)
			pawnFile = pawnFile << 1
			for one := 0; one < n; one++ {
				left := fewest[0]
				fewest[0] = 99
				for j := 1; j < 9; j++ {
					var away int
					if file > j-1 {
						away = file - (j - 1)
					} else {
						away = j - 1 - file
					}
					here := left + away
					left = fewest[j]
					if here < fewest[j-1] {
						fewest[j] = here
					} else {
						fewest[j] = fewest[j-1]
					}
				}
			}
		}
		if fewest[8] > 16-bits.OnesCount64(men(p, us^WHITE)) {
			return CAPTURES
		}
	}
	return READ
}

// The men that check the king on `king`, of colour by.
func checkers(p *Position, king int, by int) uint64 {
	occ := occupied(p)
	queens := men(p, by|QUEEN)
	var t19 uint64
	if by == WHITE {
		t19 = blackPawnFrom[king]
	} else {
		t19 = whitePawnFrom[king]
	}
	return (t19 & men(p, by|PAWN)) | (knightFrom[king] & men(p, by|KNIGHT)) | (rookFrom(king, occ) & (men(p, by|ROOK) | queens)) | (bishopFrom(king, occ) & (men(p, by|BISHOP) | queens))
}

// Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
func safeWith(p *Position, a int, manA int, b int, manB int, c int, manC int) bool {
	oldA := put(p, a, manA)
	oldB := put(p, b, manB)
	var oldC int
	if c >= 0 {
		oldC = put(p, c, manC)
	} else {
		oldC = 0
	}
	safe := !inCheck(p)
	if c >= 0 {
		put(p, c, oldC)
	}
	put(p, b, oldB)
	put(p, a, oldA)
	return safe
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
func answersAll(king int, checking uint64, s int, filled uint64) bool {
	rest := checking & ^bit(s)
	for rest != 0 {
		if (between[(king<<6)|bits.TrailingZeros64(rest)] & filled) == 0 {
			return false
		}
		rest &= rest - 1
	}
	return true
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
func checkExplained(p *Position, enPassant int, quiet bool) bool {
	side := p.Side
	mover := side ^ WHITE
	king := kingSquare(p, side)
	white := mover == WHITE
	var up int
	if white {
		up = 8
	} else {
		up = -8
	}
	var first int
	if white {
		first = 0
	} else {
		first = 7
	}
	if enPassant != NO_SQUARE {
		return safeWith(p, enPassant-up, mover|PAWN, enPassant+up, 0, -1, 0)
	}
	checking := checkers(p, king, mover)
	all := men(p, mover)
	empty := ^occupied(p)
	// what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
	// pawn that promoted: each only if one is missing
	missing := bits.OnesCount64(men(p, side)) < 16
	passant := missing && bits.OnesCount64(men(p, side|PAWN)) < 8
	promoted := bits.OnesCount64(men(p, mover|PAWN)) < 8
	var taken int
	if missing && !quiet {
		taken = side | KNIGHT
	} else {
		taken = 0
	}
	for all != 0 {
		s := bits.TrailingZeros64(all)
		man := int(p.Board[s])
		kind := man & 7
		file := s & 7
		var rank int
		if white {
			rank = s >> 3
		} else {
			rank = 7 - (s >> 3)
		}
		one := s - up
		all &= all - 1
		var t20 bool
		if kind == PAWN {
			t20 = rank >= 2
		} else {
			t20 = promoted && kind != KING && rank == 7
		}
		if !quiet && t20 { // a pawn's advance or capture
			free := (empty & bit(one)) != 0
			if free && answersAll(king, checking, s, bit(one)) && safeWith(p, one, mover|PAWN, s, 0, -1, 0) {
				return true
			}
			if free && kind == PAWN && rank == 3 && (empty&bit(one-up)) != 0 && answersAll(king, checking, s, bit(one-up)) && safeWith(p, one-up, mover|PAWN, s, 0, -1, 0) {
				return true
			}
			for sideStep := -1; sideStep <= 1; sideStep += 2 {
				x := one + sideStep
				if file+sideStep < 0 || file+sideStep > 7 || (empty&bit(x)) == 0 {
					continue
				}
				if taken != 0 && answersAll(king, checking, s, bit(x)) && safeWith(p, x, mover|PAWN, s, taken, -1, 0) {
					return true
				}
				if kind == PAWN && passant && rank == 5 && free && answersAll(king, checking, s, bit(x)|bit(one)) && safeWith(p, x, mover|PAWN, s, 0, one, side|PAWN) {
					return true
				}
			}
		}
		if kind == PAWN {
			continue
		}
		from := kingFrom[s] // a piece's move
		if kind == KNIGHT {
			from = knightFrom[s]
		}
		if kind == BISHOP {
			from = bishopFrom(s, occupied(p))
		}
		if kind == ROOK {
			from = rookFrom(s, occupied(p))
		}
		if kind == QUEEN {
			from = rookFrom(s, occupied(p)) | bishopFrom(s, occupied(p))
		}
		from &= empty
		for from != 0 {
			x := bits.TrailingZeros64(from)
			from &= from - 1
			if answersAll(king, checking, s, bit(x)) && safeWith(p, x, man, s, taken, -1, 0) {
				return true
			}
		}
		if kind == KING && rank == 0 && (file == 2 || file == 6) { // castling, from any two files
			var rook int
			if file == 6 {
				rook = s - 1
			} else {
				rook = s + 1
			}
			if int(p.Board[rook]) != (mover | ROOK) {
				continue
			}
			for kingFile := 1; kingFile < 7; kingFile++ {
				for rookFile := 0; rookFile < 8; rookFile++ {
					a := 8*first + kingFile
					b := 8*first + rookFile
					if rookFile == kingFile || (file == 6) != (rookFile > kingFile) {
						continue
					}
					if ((bit(a) | bit(b)) & ^(empty | bit(s) | bit(rook))) != 0 {
						continue
					}
					if !answersAll(king, checking, rook, bit(a)|bit(b)) {
						continue
					}
					put(p, s, 0)
					put(p, rook, 0)
					put(p, a, man)
					put(p, b, mover|ROOK)
					safe := !inCheck(p)
					put(p, a, 0)
					put(p, b, 0)
					put(p, s, man)
					put(p, rook, mover|ROOK)
					if safe {
						return true
					}
				}
			}
		}
	}
	return false
}

// A letter of a FEN: the man it stands for, or 0.
func manOf(letter int) int {
	small := letter | 32
	var colour int
	if letter == small {
		colour = BLACK
	} else {
		colour = WHITE
	}
	if small == 'p' {
		return colour | PAWN
	}
	if small == 'n' {
		return colour | KNIGHT
	}
	if small == 'b' {
		return colour | BISHOP
	}
	if small == 'r' {
		return colour | ROOK
	}
	if small == 'q' {
		return colour | QUEEN
	}
	if small == 'k' {
		return colour | KING
	}
	return 0
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
func readCastling(p *Position, text []uint8, from int, to int) {
	kingFile := -1
	var rookFiles [2]int
	rookFiles[0] = -1
	rookFiles[1] = -1
	p.Castling = 0
	for i := from; i < to; i++ {
		letter := int(text[i]) | 32
		white := letter != int(text[i])
		var us int
		if white {
			us = WHITE
		} else {
			us = BLACK
		}
		var first int
		if white {
			first = 0
		} else {
			first = 56
		}
		king := kingSquare(p, us) - first
		file := -1
		if int(text[i]) == '-' || king < 0 || king > 7 {
			continue
		}
		rooks := men(p, us|ROOK)
		if letter == 'k' {
			for f := king + 1; f < 8; f++ {
				if (rooks & bit(first+f)) != 0 {
					file = f
				}
			}
		} else if letter == 'q' {
			for f := king - 1; f >= 0; f-- {
				if (rooks & bit(first+f)) != 0 {
					file = f
				}
			}
		} else if letter >= 'a' && letter <= 'h' && (rooks&bit(first+letter-'a')) != 0 {
			file = letter - 'a'
		}
		if file < 0 {
			continue
		}
		var wing int
		if file > king {
			wing = 0
		} else {
			wing = 1
		}
		if (kingFile >= 0 && kingFile != king) || (rookFiles[wing] >= 0 && rookFiles[wing] != file) {
			continue
		}
		kingFile = king
		rookFiles[wing] = file
		var t21 int
		if white {
			t21 = 0
		} else {
			t21 = 2
		}
		right := t21 + wing
		p.Castling |= 1 << (uint(right) & 63)
		p.CastlingRook[right] = uint8(first + file)
	}
	for sq := 0; sq < 64; sq++ {
		p.RightsAt[sq] = 0
	}
	if kingFile >= 0 {
		p.RightsAt[kingFile] = 3
		p.RightsAt[56+kingFile] = 12
	}
	for wing := 0; wing < 2; wing++ {
		if rookFiles[wing] < 0 {
			continue
		}
		p.RightsAt[rookFiles[wing]] = uint8(1 << (uint(wing) & 63))
		p.RightsAt[56+rookFiles[wing]] = uint8(4 << (uint(wing) & 63))
	}
}

// A number, at most 9999, or -1 when something else than a digit is in it.
func readNumber(text []uint8, from int, to int) int {
	n := 0
	if to == from+1 && int(text[from]) == '-' {
		return 0
	}
	for i := from; i < to; i++ {
		if int(text[i]) < '0' || int(text[i]) > '9' {
			return -1
		}
		n = 10*n + (int(text[i]) - '0')
		if n > 9999 {
			n = 9999
		}
	}
	return n
}

func castlingLetter(letter int) bool {
	small := letter | 32
	return (small >= 'a' && small <= 'h') || small == 'k' || small == 'q'
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
func readFenBytes(p *Position, text []uint8, n int, strict bool) int {
	var start [6]int
	var end [6]int
	fields := 0
	i := 0
	buildTables()
	for f := 0; f < 6; f++ { // the fields; those after the side to move may be missing
		start[f] = 0
		end[f] = 0
	}
	for i < n && fields < 6 {
		for i < n && (int(text[i]) == ' ' || (int(text[i]) >= 9 && int(text[i]) <= 13)) {
			i++
		}
		if i == n {
			break
		}
		start[fields] = i
		for i < n && int(text[i]) != ' ' && (int(text[i]) < 9 || int(text[i]) > 13) {
			i++
		}
		end[fields] = i
		fields++
	}
	if fields < 2 {
		return SYNTAX
	}
	// the board
	for k := 0; k < 16; k++ {
		p.Bb[k] = 0
	}
	for sq := 0; sq < 64; sq++ {
		p.Board[sq] = 0
	}
	rank := 7
	file := 0
	for k := start[0]; k < end[0]; k++ {
		letter := int(text[k])
		if letter == '/' {
			if file != 8 || rank == 0 {
				return SYNTAX
			}
			rank--
			file = 0
		} else if letter >= '1' && letter <= '8' {
			file += letter - '0'
		} else {
			man := manOf(letter)
			if man == 0 || file > 7 {
				return SYNTAX
			}
			put(p, 8*rank+file, man)
			file++
		}
	}
	if file != 8 || rank != 0 {
		return SYNTAX
	}
	// the other fields
	if end[1]-start[1] != 1 || (int(text[start[1]]) != 'w' && int(text[start[1]]) != 'b') {
		return SYNTAX
	}
	white := int(text[start[1]]) == 'w'
	rights := end[2]-start[2] > 1 || (fields > 2 && int(text[start[2]]) != '-')
	if rights {
		for k := start[2]; k < end[2]; k++ {
			if !castlingLetter(int(text[k])) {
				return SYNTAX
			}
		}
	}
	square := NO_SQUARE
	if end[3]-start[3] == 2 {
		f := int(text[start[3]]) - 'a'
		r := int(text[start[3]+1]) - '1'
		if !onBoard(f, r) {
			return SYNTAX
		}
		square = 8*r + f
	} else if fields > 3 && (end[3]-start[3] != 1 || int(text[start[3]]) != '-') {
		return SYNTAX
	}
	if white {
		p.Side = WHITE
	} else {
		p.Side = BLACK
	}
	p.EnPassant = NO_SQUARE
	p.Halfmove = readNumber(text, start[4], end[4])
	if p.Halfmove < 0 || readNumber(text, start[5], end[5]) < 0 {
		return SYNTAX
	}
	if bits.OnesCount64(men(p, WHITE|KING)) != 1 || bits.OnesCount64(men(p, BLACK|KING)) != 1 {
		return KINGS
	}
	if ((men(p, WHITE|PAWN) | men(p, BLACK|PAWN)) & (RANK_1 | RANK_8)) != 0 {
		return PAWN_RANK
	}
	readCastling(p, text, start[2], end[2])
	// the en passant square stands only behind a pawn that has just advanced two squares
	var up int
	if white {
		up = 8
	} else {
		up = -8
	}
	if square != NO_SQUARE {
		var t22 int
		if white {
			t22 = 5
		} else {
			t22 = 2
		}
		stands := (square>>3) == t22 && p.Halfmove == 0 && int(p.Board[square]) == 0
		if !stands || int(p.Board[square+up]) != 0 || int(p.Board[square-up]) != ((p.Side^WHITE)|PAWN) {
			square = NO_SQUARE
		}
	}
	if attackedBy(p, kingSquare(p, p.Side^WHITE), p.Side, occupied(p)) {
		return OPPONENT_IN_CHECK
	}
	if strict {
		problem := materialProblem(p)
		if problem != READ {
			return problem
		}
		if square != NO_SQUARE && !checkExplained(p, square, false) {
			square = NO_SQUARE
		}
		if square == NO_SQUARE && inCheck(p) && (p.Halfmove == 0 || !checkExplained(p, NO_SQUARE, true)) {
			if !checkExplained(p, NO_SQUARE, false) {
				return CHECKS
			}
			p.Halfmove = 0 // only a capture or a pawn move gives this check: the clock starts again
		}
	}
	if square != NO_SQUARE && canCaptureEnPassant(p, square) {
		p.EnPassant = square
	}
	return READ
}

// ==== 14. A game ====

// How a game stands.
const (
	ONGOING              = 0
	WHITE_MATES          = 1
	BLACK_MATES          = 2
	STALEMATE            = 3
	SEVENTY_FIVE_MOVES   = 4
	FIVEFOLD             = 5
	DEAD_POSITION        = 6
	WHITE_ON_TIME        = 7
	BLACK_ON_TIME        = 8
	WHITE_BY_RESIGNATION = 9
	BLACK_BY_RESIGNATION = 10
	DRAW_ON_TIME         = 11
	DRAW_ON_RESIGNATION  = 12
	FIFTY_MOVES          = 13
	THREEFOLD            = 14
)

var RESULT_NAMES = [15]string{
	"ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
	"dead position", "white wins on time", "black wins on time", "white wins by resignation",
	"black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition",
}

const MAX_HISTORY = 160

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
type Game struct {
	Position      Position
	Result        int // ONGOING until the game ends
	Ply           int // plies played
	Repetitions   int // how many times the position has occurred
	WhiteDownAt   int // the ply at which each side was proven unable to mate, or -1
	BlackDownAt   int
	FiftyMoves    bool // the rules it ends at by itself
	Threefold     bool
	History       [640]uint64 // the codes of the positions since the last capture or pawn move
	Length        int
	PassantBefore bool // of the position before: did an en passant capture stand, a pawn's check?
	CheckBefore   bool
	Search        *Search
}

func sameCode(k []uint64, i int, j int) bool {
	return k[i] == k[j] && k[i+1] == k[j+1] && k[i+2] == k[j+2] && k[i+3] == k[j+3]
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
func lowerFlags(g *Game, tests int) {
	p := &g.Position
	s := g.Search
	var t23 int
	if g.BlackDownAt < 0 {
		t23 = ASK_WHITE
	} else {
		t23 = 0
	}
	var t24 int
	if g.WhiteDownAt < 0 {
		t24 = ASK_BLACK
	} else {
		t24 = 0
	}
	ask := t23 | t24
	if ask == 0 {
		return
	}
	var proven int
	if tests != 0 {
		proven = staticTests(p, ask, tests)
	} else {
		proven = 0
	}
	if (ask & ^proven) != 0 {
		open := ask & ^proven
		proven |= runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
	}
	if (proven & ASK_BLACK) != 0 {
		g.WhiteDownAt = g.Ply
	}
	if (proven & ASK_WHITE) != 0 {
		g.BlackDownAt = g.Ply
	}
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
func judge(g *Game, tests int) {
	p := &g.Position
	stands := standing(p)
	if stands != PLAYING {
		if stands == STALEMATED {
			g.Result = STALEMATE
		} else if p.Side == WHITE {
			g.Result = BLACK_MATES
		} else {
			g.Result = WHITE_MATES
		}
		return
	}
	lowerFlags(g, tests)
	var t25 int
	if g.FiftyMoves {
		t25 = 100
	} else {
		t25 = 150
	}
	if p.Halfmove >= t25 {
		if g.FiftyMoves {
			g.Result = FIFTY_MOVES
		} else {
			g.Result = SEVENTY_FIVE_MOVES
		}
	} else {
		var t26 int
		if g.Threefold {
			t26 = 3
		} else {
			t26 = 5
		}
		if g.Repetitions >= t26 {
			if g.Threefold {
				g.Result = THREEFOLD
			} else {
				g.Result = FIVEFOLD
			}
		} else if g.WhiteDownAt >= 0 && g.BlackDownAt >= 0 {
			g.Result = DEAD_POSITION
		}
	}
	g.PassantBefore = p.EnPassant != NO_SQUARE
	g.CheckBefore = pawnCheck(p)
}

func gameOpen(g *Game, p *Position, fiftyMoves bool, threefold bool) {
	copyPosition(&g.Position, p)
	g.Result = ONGOING
	g.Ply = 0
	g.Repetitions = 1
	g.WhiteDownAt = -1
	g.BlackDownAt = -1
	g.FiftyMoves = fiftyMoves
	g.Threefold = threefold
	g.Length = 1
	writeCode(p, g.History[:], 0)
	judge(g, TEST_BOTH)
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
func GamePlay(g *Game, from int, to int, promotion int) bool {
	p := &g.Position
	if g.Result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63 {
		return false
	}
	if (men(p, p.Side) & bit(from)) == 0 {
		return false
	}
	var c Context
	look(p, &c)
	if (targetsOf(p, from, &c) & bit(to)) == 0 {
		return false
	}
	flags := flagsOf(p, int(p.Board[from])&7, from, to)
	promotes := (flags & FLAG_PROMOTION) != 0
	if promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT) {
		return false
	}
	make_(p, from|(to<<6)|(flags<<12), promotion)
	g.Ply++
	// a position before a capture or a pawn move can never come back
	if p.Halfmove == 0 {
		g.Length = 0
	}
	if g.Length == MAX_HISTORY {
		for i := WORDS; i < MAX_HISTORY*WORDS; i++ {
			g.History[i-WORDS] = g.History[i]
		}
		g.Length--
	}
	now := WORDS * g.Length
	writeCode(p, g.History[:], now)
	g.Length++
	g.Repetitions = 1
	for i := now - 2*WORDS; i >= 0; i -= 8 {
		if sameCode(g.History[:], i, now) {
			g.Repetitions++
		}
	}
	var tests int
	if p.Halfmove == 0 {
		tests = TEST_BOTH
	} else if g.PassantBefore || g.CheckBefore {
		tests = TEST_LOCK
	} else {
		tests = 0
	}
	var t27 int
	if p.EnPassant != NO_SQUARE {
		t27 = 0
	} else {
		t27 = tests
	}
	judge(g, t27)
	return true
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
func GameCanClaim(g *Game) bool {
	return g.Result == ONGOING && (g.Position.Halfmove >= 100 || g.Repetitions >= 3)
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
func GameVerdict(g *Game, white bool, resigns bool) int {
	if g.Result != ONGOING {
		return g.Result
	}
	var t28 int
	if white {
		t28 = g.BlackDownAt
	} else {
		t28 = g.WhiteDownAt
	}
	if t28 >= 0 {
		if resigns {
			return DRAW_ON_RESIGNATION
		}
		return DRAW_ON_TIME
	}
	if white {
		if resigns {
			return BLACK_BY_RESIGNATION
		}
		return BLACK_ON_TIME
	}
	if resigns {
		return WHITE_BY_RESIGNATION
	}
	return WHITE_ON_TIME
}

// ==== 15. The rest of the interface ====

// ReadFen reads a FEN. The error is the reason it is refused: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
// "pieces", "promo", "captures" or "checks" (the last five only when strict). The first call fills the tables: with
// goroutines, read one FEN before they start.
func ReadFen(fen string, strict bool) (*Position, error) {
	p := new(Position)
	why := readFenBytes(p, []byte(fen), len(fen), strict)
	if why != READ {
		return nil, errors.New(FEN_ERRORS[why])
	}
	return p, nil
}

// NewSearch makes the memory of the searches: one for each goroutine, for any number of questions.
func NewSearch() *Search {
	s := new(Search)
	setStart(&s.Seen)
	return s
}

// NewGame starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
func NewGame(p *Position, fiftyMoves bool, threefold bool) *Game {
	g := new(Game)
	g.Search = NewSearch()
	gameOpen(g, p, fiftyMoves, threefold)
	return g
}
