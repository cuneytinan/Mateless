// Mateless's clock bound, in its simplest form.
//
// Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
// Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
// how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
// first, and the search (arbiter.go) need not look at that position's moves.
//
// The answer is a lower bound: it never says "too late" of something that can come in time. Every
// man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
//
//	a mate       on some square the king can walk to, one man checks it and the men of the other side
//	             together cover every flight the pawns leave open, or a man of its own stands
//	             there. Each of them walks to the square it covers its share from.
//	a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
//	a pawn move  at once, or once the man in front of the pawn has stepped aside.
//
// The two sides move in turns and either may wait, so the plies follow from the moves each side
// needs.
//
// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
package clock

import (
	"slices"
	"strings"
)

const (
	far      = 99 // the moves to a square a man never reaches
	exactMen = 4  // with more men than this, the cover of a net is counted roughly
)

type step struct{ file, rank int }

var (
	knightSteps = []step{{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}}
	rookSteps   = []step{{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
	bishopSteps = []step{{1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
	kingSteps   = []step{{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
)

// A man on a square.
type man struct {
	letter byte
	square int
}

// A way for a man to help in a net: the moves it takes, and what it then covers (bit i: square i of
// the net).
type help struct{ moves, covers int }

// A net round a king on a square, asked about for one man.
type question struct {
	man  man
	king int
}

// Clock is the bound for one side, on boards with these pawns and these men. Make one with New.
type Clock struct {
	white                          bool             // the side asked about
	pawns                          [64]byte         // the board with nothing but its pawns
	guardedByWhite, guardedByBlack uint64           // the squares each side's pawns attack
	counts                         string           // the men whose capture may leave a mate possible
	distances                      map[man]*[64]int // what is worked out once, when asked
	helps                          map[question][]help
}

// New makes the bound for the side asked about, White (white = true) or Black. board: a1 first, '.'
// for an empty square.
func New(board [64]byte, white bool) *Clock {
	c := &Clock{white: white, distances: map[man]*[64]int{}, helps: map[question][]help{}}
	for sq, m := range board {
		c.pawns[sq] = '.'
		if kindOf(m) != 'p' {
			continue
		}
		c.pawns[sq] = m
		for _, df := range []int{-1, 1} {
			if m == 'P' && onBoard(sq%8+df, sq/8+1) {
				c.guardedByWhite |= 1 << (sq + 8 + df)
			}
			if m == 'p' && onBoard(sq%8+df, sq/8-1) {
				c.guardedByBlack |= 1 << (sq - 8 + df)
			}
		}
	}
	for _, m := range []byte("PNBRQpnbrq") {
		men := string(board[:])
		if strings.IndexByte(men, m) >= 0 && c.leavesAMate(strings.Replace(men, string(rune(m)), "", 1)) {
			c.counts += string(rune(m))
		}
	}
	return c
}

// A capture does not count when it leaves the other side a bare king, or one knight or bishop against
// a bare king. men: those left after it.
func (c *Clock) leavesAMate(men string) bool {
	own, other, light := 0, 0, 0 // kings apart; light: the knights and bishops of the other side
	for _, m := range []byte(men) {
		switch {
		case m == '.' || kindOf(m) == 'k':
		case isOwn(m, c.white):
			own++
		default:
			other++
			if kindOf(m) == 'n' || kindOf(m) == 'b' {
				light++
			}
		}
	}
	return other > 1 || other == 1 && !(light == 1 && own == 0)
}

func (c *Clock) countsFor(m byte) bool { return strings.IndexByte(c.counts, m) >= 0 }

func isWhite(m byte) bool { return m >= 'A' && m <= 'Z' }

func isOwn(m byte, white bool) bool {
	if white {
		return isWhite(m)
	}
	return m >= 'a' && m <= 'z'
}

func kindOf(m byte) byte {
	if isWhite(m) {
		return m + 'a' - 'A'
	}
	return m
}

func onBoard(file, rank int) bool { return file >= 0 && file < 8 && rank >= 0 && rank < 8 }

func has(set uint64, sq int) bool { return set>>sq&1 != 0 }

func (c *Clock) guarded(byWhite bool) uint64 {
	if byWhite {
		return c.guardedByWhite
	}
	return c.guardedByBlack
}

// The squares a man attacks: up to the first pawn, which it attacks too.
func (c *Clock) attacks(m byte, from int) (set uint64) {
	steps, once := kingSteps, false
	switch kindOf(m) {
	case 'n':
		steps, once = knightSteps, true
	case 'k':
		once = true
	case 'r':
		steps = rookSteps
	case 'b':
		steps = bishopSteps
	}
	for _, s := range steps {
		for f, r := from%8+s.file, from/8+s.rank; onBoard(f, r); f, r = f+s.file, r+s.rank {
			set |= 1 << (8*r + f)
			if once || c.pawns[8*r+f] != '.' {
				break
			}
		}
	}
	return set
}

// The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
// attacks.
func (c *Clock) distancesOf(m man) *[64]int {
	if known := c.distances[m]; known != nil {
		return known
	}
	d := &[64]int{}
	c.distances[m] = d
	for sq := range d {
		d[sq] = far
	}
	var closed uint64
	if kindOf(m.letter) == 'k' {
		closed = c.guarded(!isWhite(m.letter))
	}
	d[m.square] = 0
	queue := []int{m.square}
	for i := 0; i < len(queue); i++ {
		next := c.attacks(m.letter, queue[i]) &^ closed
		for to := range d {
			if has(next, to) && c.pawns[to] == '.' && d[to] == far {
				d[to] = d[queue[i]] + 1
				queue = append(queue, to)
			}
		}
	}
	return d
}

// The plies until one side has made `moves` moves, the last of them ending the line, and the other
// side `others` before it; first: the side that ends the line is to move.
func line(moves, others int, first bool) int {
	if first {
		return 2*max(moves, others+1) - 1
	}
	return 2 * max(moves, others)
}

// InTime answers: could a mate of the side asked about, a capture or a pawn move come within `plies`
// plies of this board? False is certain; true is only "perhaps". Asked only without castling rights.
// (No en passant capture stands near the move rule: the pawn has just moved.)
func (c *Clock) InTime(board [64]byte, whiteToMove bool, plies int) bool {
	var men []man
	for sq, m := range board {
		if m != '.' && kindOf(m) != 'p' {
			men = append(men, man{m, sq})
		}
	}
	return c.exitInTime(&board, men, whiteToMove, plies) || c.mateInTime(men, whiteToMove, plies)
}

// ---- A capture or a pawn move ----

func (c *Clock) exitInTime(board *[64]byte, men []man, whiteToMove bool, plies int) bool {
	for sq, m := range board {
		if m == '.' || kindOf(m) == 'k' {
			continue
		}
		byWhite := !isWhite(m) // the side that takes it
		first := whiteToMove == byWhite
		if kindOf(m) == 'p' && c.pawnExit(board, sq, first, plies) {
			return true
		}
		if !c.countsFor(m) {
			continue
		}
		var own *[64]int
		if kindOf(m) != 'p' {
			own = c.distancesOf(man{m, sq})
			for to := range own { // a pawn takes it
				if has(c.guarded(byWhite), to) && own[to] != far && line(1, own[to], first) <= plies {
					return true
				}
			}
		}
		for _, taker := range men {
			if !isOwn(taker.letter, byWhite) {
				continue
			}
			for to, moves := range c.distancesOf(taker) { // a man takes it, on the way or on its square
				switch {
				case moves == far:
				case own == nil:
					if line(moves+1, 0, first) <= plies && has(c.attacks(taker.letter, to), sq) {
						return true
					}
				case to != taker.square && own[to] != far && line(moves, own[to], first) <= plies:
					return true
				}
			}
		}
	}
	return false
}

// Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move.
func (c *Clock) pawnExit(board *[64]byte, sq int, first bool, plies int) bool {
	white, ahead, soonest := isWhite(board[sq]), sq-8, 1
	if white {
		ahead = sq + 8
	}
	if first {
		soonest = 2
	}
	if c.pawns[ahead] == '.' && (board[ahead] == '.' && soonest <= plies || 2 <= plies) {
		return true
	}
	for _, df := range []int{-1, 1} {
		if onBoard(sq%8+df, 0) && isOwn(c.pawns[ahead+df], !white) && c.countsFor(c.pawns[ahead+df]) && soonest <= plies {
			return true
		}
	}
	return false
}

// ---- A mate ----

// The squares of the net round a king on k: k itself, then the flights the pawns leave open.
func (c *Clock) net(k int) []int {
	squares := []int{k}
	for _, s := range kingSteps {
		to := k + 8*s.rank + s.file
		if onBoard(k%8+s.file, k/8+s.rank) && !isOwn(c.pawns[to], c.white) && !has(c.guarded(!c.white), to) {
			squares = append(squares, to)
		}
	}
	return squares
}

// The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
// nothing more than one before it is left out. A king covers nothing from beside the other king, so
// it never gives the check.
func (c *Clock) helpsOf(m man, k int) []help {
	if known, ok := c.helps[question{m, k}]; ok {
		return known
	}
	var beside uint64
	for _, s := range kingSteps {
		if kindOf(m.letter) == 'k' && onBoard(k%8+s.file, k/8+s.rank) {
			beside |= 1 << (k + 8*s.rank + s.file)
		}
	}
	squares, d := c.net(k), c.distancesOf(m)
	var places []int
	for to := range d {
		if d[to] != far && to != k && !has(beside, to) {
			places = append(places, to)
		}
	}
	slices.SortStableFunc(places, func(a, b int) int { return d[a] - d[b] })
	var ways []help
	for _, to := range places {
		set, covers := c.attacks(m.letter, to), 0
		for i, sq := range squares {
			if has(set, sq) {
				covers |= 1 << i
			}
		}
		if covers != 0 && !slices.ContainsFunc(ways, func(way help) bool { return covers&^way.covers == 0 }) {
			ways = append(ways, help{d[to], covers})
		}
	}
	c.helps[question{m, k}] = ways
	return ways
}

// Can the men cover the squares `need` of the net round a king on k in so many moves in all? With
// more than exactMen men: can each square alone be covered by one of them?
func (c *Clock) covered(men []man, k, need, moves int) bool {
	if need == 0 {
		return true
	}
	if len(men) > exactMen {
		for _, m := range men {
			for _, way := range c.helpsOf(m, k) {
				if way.moves <= moves {
					need &^= way.covers
				}
			}
		}
		return need == 0
	}
	if len(men) == 0 {
		return false
	}
	if c.covered(men[1:], k, need, moves) { // without the first man
		return true
	}
	for _, way := range c.helpsOf(men[0], k) {
		if way.moves <= moves && way.covers&need != 0 && c.covered(men[1:], k, need&^way.covers, moves-way.moves) {
			return true
		}
	}
	return false
}

// Can the net round a king on k close, `need` still open: men of the king's own side (own) may each
// stand on a flight, with kingMoves moves left between them and the king; the other side has `moves`.
func (c *Clock) closes(men, own []man, k, need, kingMoves, moves int) bool {
	if len(own) == 0 {
		return c.covered(men, k, need, moves)
	}
	if c.closes(men, own[1:], k, need, kingMoves, moves) {
		return true
	}
	d := c.distancesOf(own[0])
	for i, sq := range c.net(k) {
		if i > 0 && need>>i&1 != 0 && d[sq] <= kingMoves && c.closes(men, own[1:], k, need&^(1<<i), kingMoves-d[sq], moves) {
			return true
		}
	}
	return false
}

func (c *Clock) mateInTime(men []man, whiteToMove bool, plies int) bool {
	moves := plies / 2 // the moves of the side that mates
	kingMoves := moves // and of the other side
	if whiteToMove != c.white {
		moves = (plies + 1) / 2
		kingMoves = moves - 1
	}
	if moves < 1 {
		return false
	}
	var king man
	var own, others []man
	for _, m := range men {
		switch {
		case !isOwn(m.letter, c.white):
			others = append(others, m)
		case kindOf(m.letter) == 'k':
			king = m
		default:
			own = append(own, m)
		}
	}
	for k, d := range c.distancesOf(king) {
		if d <= kingMoves && !has(c.guarded(!c.white), k) && c.closes(others, own, k, 1<<len(c.net(k))-1, kingMoves-d, moves) {
			return true
		}
	}
	return false
}
