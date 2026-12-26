// Mateless's arbiter, full version, in its simplest form.
//
// Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
// resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
// when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
// answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:
//
//  1. the material test   the other side has too little material to mate at all;
//  2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
//     side runs into a stalemate whatever is played (lock.go);
//  3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
//     played in all, in a stalemate or in a position that a rung above proves.
//     When the search ends without having met a mate:
//  4. the stuck mater     whatever the side plays, the other side has no legal move;
//  5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
//  6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
//     can come before it does (clock.go).
//
// Sound, not complete: what it proves is certain. What it does not prove stays open: the search
// met a mate (then the side can be mated), or it reached its last ply or its budget (then the
// answer is unknown, and the side's opponent is taken to be able to mate).
//
// A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
// since every later position is reached from this one by legal moves. The game also counts
// repetitions and ends at the move rule and the repetition rule.
//
// Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
// kept from one search to the next. This version leaves all of that out. The answers are the same,
// and so are the numbers of moves the searches play.
//
// Squares: a1 = 0, b1 = 1, ..., h8 = 63.
package arbiter

import (
	"errors"
	"slices"
	"strings"

	"mateless/arbiter/clock"
	"mateless/arbiter/lock"
)

// None is no square.
const None = -1

// Board holds the FEN letter of the man on each square, '.' when empty.
type Board [64]byte

// Position is a position.
type Position struct {
	Board       Board
	WhiteToMove bool
	Rooks       [4]int // the rooks that may still castle: White's king side and queen side, then Black's
	EnPassant   int    // the en passant square, only while a legal capture onto it exists
	Halfmove    int    // plies since the last capture or pawn move
}

// Move is a move. Castling is the king's move onto its own rook.
type Move struct {
	From, To  int
	Promotion byte // 'q', 'r', 'b', 'n', or 0
}

// Reason is what a proof rests on, or why there is none.
type Reason int

const (
	Material Reason = iota // proven: by the material test,
	Lock                   // the lock detector,
	Domino                 // the Domino search,
	Stuck                  // the stuck mater,
	Deep                   // the deep search
	Rules                  // or the rules
	Mate                   // not proven: the search met a mate,
	Horizon                // its last ply,
	Budget                 // or ran out of nodes
)

func (r Reason) String() string {
	return [...]string{"material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget"}[r]
}

// Proof is an answer.
type Proof struct {
	Proven bool // the side can never be mated
	Reason Reason
	Nodes  int // the moves the searches played
}

// Result is how a game stands.
type Result int

const (
	Ongoing Result = iota
	WhiteMates
	BlackMates
	Stalemate
	SeventyFiveMoves
	Fivefold
	DeadPosition
	WhiteOnTime
	BlackOnTime
	WhiteByResignation
	BlackByResignation
	DrawOnTime
	DrawOnResignation
	FiftyMoves
	Threefold
)

func (r Result) String() string {
	return [...]string{
		"ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
		"dead position", "white wins on time", "black wins on time", "white wins by resignation",
		"black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition",
	}[r]
}

const (
	dominoPlies = 3
	dominoNodes = 10
	deepPlies   = 9
	deepNodes   = 5000
	rulePlies   = 40 // the move rule is asked about from so many plies before it on
	ruleNodes   = 200000
)

type step struct{ file, rank int }

var (
	knightSteps = []step{{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}}
	rookSteps   = []step{{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
	bishopSteps = []step{{1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
	kingSteps   = []step{{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
)

// The steps of a piece; a rook, a bishop and a queen repeat theirs.
func steps(kind byte) []step {
	switch kind {
	case 'n':
		return knightSteps
	case 'r':
		return rookSteps
	case 'b':
		return bishopSteps
	}
	return kingSteps
}

// ---- The board ----

func isOwn(man byte, white bool) bool {
	if white {
		return man >= 'A' && man <= 'Z'
	}
	return man >= 'a' && man <= 'z'
}

// 'N' and 'n' are both 'n'.
func kindOf(man byte) byte {
	if isOwn(man, true) {
		return man + 'a' - 'A'
	}
	return man
}

// White's 'n' is 'N'.
func manOf(kind byte, white bool) byte {
	if white {
		return kind - ('a' - 'A')
	}
	return kind
}

// The man on a file and rank: '.' when the square is empty, ' ' off the board.
func (b *Board) at(file, rank int) byte {
	if file < 0 || file > 7 || rank < 0 || rank > 7 {
		return ' '
	}
	return b[8*rank+file]
}

func (b *Board) squareOf(man byte) int { return slices.Index(b[:], man) }

func (b *Board) count(man byte) int {
	n := 0
	for _, m := range b {
		if m == man {
			n++
		}
	}
	return n
}

// The men on dark squares only; a1 is dark.
func (b *Board) countOnDark(man byte) int {
	n := 0
	for sq, m := range b {
		if m == man && (sq%8+sq/8)%2 == 0 {
			n++
		}
	}
	return n
}

// Does a man of White (byWhite = true) or Black attack the square?
func (b *Board) attacked(sq int, byWhite bool) bool {
	file, rank := sq%8, sq/8
	behind := rank + 1
	if byWhite { // a white pawn attacks from one rank below
		behind = rank - 1
	}
	pawn := manOf('p', byWhite)
	if b.at(file-1, behind) == pawn || b.at(file+1, behind) == pawn {
		return true
	}
	for _, s := range knightSteps {
		if b.at(file+s.file, rank+s.rank) == manOf('n', byWhite) {
			return true
		}
	}
	for _, s := range kingSteps {
		f, r := file+s.file, rank+s.rank
		if b.at(f, r) == manOf('k', byWhite) {
			return true
		}
		for b.at(f, r) == '.' {
			f, r = f+s.file, r+s.rank
		}
		slider := byte('r')
		if s.file != 0 && s.rank != 0 {
			slider = 'b'
		}
		if man := b.at(f, r); man == manOf('q', byWhite) || man == manOf(slider, byWhite) {
			return true
		}
	}
	return false
}

func (b *Board) inCheck(white bool) bool { return b.attacked(b.squareOf(manOf('k', white)), !white) }

// ---- Moves ----

// The squares the man on `from` may move to, before asking whether its king is then in check, from
// a1 to h8.
func (p *Position) targets(from int) []int {
	b, white := &p.Board, p.WhiteToMove
	file, rank := from%8, from/8
	kind := kindOf(b[from])
	var squares []int
	if kind == 'p' {
		up, start := -1, 6
		if white {
			up, start = 1, 1
		}
		if b.at(file, rank+up) == '.' {
			squares = append(squares, from+8*up)
			if rank == start && b.at(file, rank+2*up) == '.' {
				squares = append(squares, from+16*up)
			}
		}
		for _, df := range []int{-1, 1} {
			man, to := b.at(file+df, rank+up), from+8*up+df
			if isOwn(man, !white) || (man == '.' && to == p.EnPassant) {
				squares = append(squares, to)
			}
		}
	} else {
		for _, s := range steps(kind) {
			f, r := file+s.file, rank+s.rank
			for kind != 'n' && kind != 'k' && b.at(f, r) == '.' {
				squares = append(squares, 8*r+f)
				f, r = f+s.file, r+s.rank
			}
			if man := b.at(f, r); man == '.' || isOwn(man, !white) {
				squares = append(squares, 8*r+f)
			}
		}
		if kind == 'k' {
			for i, rook := range p.Rooks {
				if rook != None && (i < 2) == white {
					squares = append(squares, rook)
				}
			}
		}
	}
	slices.Sort(squares)
	return squares
}

func (p *Position) isCastling(m Move) bool {
	return kindOf(p.Board[m.From]) == 'k' && isOwn(p.Board[m.To], p.WhiteToMove)
}

// The board after a move.
func (p *Position) moveMen(m Move) Board {
	b := p.Board
	man := b[m.From]
	first := m.From - m.From%8
	if p.isCastling(m) {
		rook := b[m.To]
		kingTo, rookTo := castled(m.From, m.To)
		b[m.From], b[m.To] = '.', '.'
		b[kingTo], b[rookTo] = man, rook
		return b
	}
	if kindOf(man) == 'p' && m.From%8 != m.To%8 && b[m.To] == '.' {
		b[first+m.To%8] = '.' // the pawn taken en passant
	}
	if m.Promotion != 0 {
		man = manOf(m.Promotion, p.WhiteToMove)
	}
	b[m.From], b[m.To] = '.', man
	return b
}

// The squares the king and the rook reach by castling.
func castled(king, rook int) (kingTo, rookTo int) {
	first := king - king%8
	if rook > king {
		return first + 6, first + 5
	}
	return first + 2, first + 3
}

// May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
// else may stand, and the king may not start, pass or land on an attacked square.
func (p *Position) mayCastle(king, rook int) bool {
	kingTo, rookTo := castled(king, rook)
	first := king - king%8
	for sq := first; sq < first+8; sq++ {
		kingPath := sq >= min(king, kingTo) && sq <= max(king, kingTo)
		rookPath := sq >= min(rook, rookTo) && sq <= max(rook, rookTo)
		if (kingPath || rookPath) && p.Board[sq] != '.' && sq != king && sq != rook {
			return false
		}
		if kingPath && p.Board.attacked(sq, !p.WhiteToMove) {
			return false
		}
	}
	return true
}

func (p *Position) isLegal(m Move) bool {
	if p.isCastling(m) && !p.mayCastle(m.From, m.To) {
		return false
	}
	b := p.moveMen(m)
	return !b.inCheck(p.WhiteToMove)
}

// LegalMoves returns the legal moves, by square moved from, then by square moved to, a promotion to
// q, r, b, n.
func (p *Position) LegalMoves() []Move {
	var moves []Move
	for from, man := range p.Board {
		if !isOwn(man, p.WhiteToMove) {
			continue
		}
		for _, to := range p.targets(from) {
			if !p.isLegal(Move{from, to, 0}) {
				continue
			}
			if kindOf(man) == 'p' && (to < 8 || to >= 56) {
				for _, promotion := range []byte("qrbn") {
					moves = append(moves, Move{from, to, promotion})
				}
			} else {
				moves = append(moves, Move{from, to, 0})
			}
		}
	}
	return moves
}

// Can the side to move legally capture onto the en passant square?
func (p *Position) canCaptureEnPassant(square int) bool {
	file, rank := square%8, 3 // the rank its pawns capture from
	if p.WhiteToMove {
		rank = 4
	}
	for _, df := range []int{-1, 1} {
		if p.Board.at(file+df, rank) == manOf('p', p.WhiteToMove) && p.isLegal(Move{8*rank + file + df, square, 0}) {
			return true
		}
	}
	return false
}

// AfterMove returns the position after a legal move.
func (p *Position) AfterMove(m Move) Position {
	kind := kindOf(p.Board[m.From])
	capture := p.Board[m.To] != '.' && !p.isCastling(m)
	q := Position{p.moveMen(m), !p.WhiteToMove, p.Rooks, None, p.Halfmove + 1}
	// A castling right goes when its king moves, or its rook moves or is taken.
	for i, rook := range q.Rooks {
		kingMoved := kind == 'k' && (i < 2) == p.WhiteToMove
		if kingMoved || rook == m.From || rook == m.To {
			q.Rooks[i] = None
		}
	}
	if kind == 'p' || capture {
		q.Halfmove = 0
	}
	twoSquares := kind == 'p' && (m.To-m.From == 16 || m.From-m.To == 16)
	if passed := (m.From + m.To) / 2; twoSquares && q.canCaptureEnPassant(passed) {
		q.EnPassant = passed
	}
	return q
}

// Perft returns the number of lines of `depth` legal moves.
func (p *Position) Perft(depth int) int {
	if depth == 0 {
		return 1
	}
	moves := p.LegalMoves()
	if depth == 1 {
		return len(moves)
	}
	total := 0
	for _, m := range moves {
		q := p.AfterMove(m)
		total += q.Perft(depth - 1)
	}
	return total
}

// ---- Reading a FEN ----

func allIn(field, allowed string) bool { return strings.Trim(field, allowed) == "" }

// A field that must be a number or "-": its value (at most 9999), 0 for "-".
func number(field string) (n int, ok bool) {
	if field == "-" {
		return 0, true
	}
	for _, c := range []byte(field) {
		if c < '0' || c > '9' {
			return 0, false
		}
		n = min(10*n+int(c-'0'), 9999)
	}
	return n, true
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
// rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
// stands on another file than the rights before it have given: both colours start alike.
func readCastling(field string, b *Board) [4]int {
	rooks := [4]int{None, None, None, None}
	kingFile, rookFiles := None, [2]int{None, None} // king side, queen side
	for _, c := range []byte(strings.Trim(field, "-")) {
		white, letter := isOwn(c, true), kindOf(c)
		first, colour := 56, 2
		if white {
			first, colour = 0, 0
		}
		row := string(b[first : first+8])
		king, rook := strings.IndexByte(row, manOf('k', white)), manOf('r', white)
		file, side := int(letter)-'a', 1
		switch letter {
		case 'k':
			file = strings.LastIndexByte(row, rook)
		case 'q':
			file = strings.IndexByte(row, rook)
		}
		if file > king {
			side = 0
		}
		if king < 0 || file < 0 || row[file] != rook || (letter == 'k' && side == 1) || (letter == 'q' && side == 0) {
			continue
		}
		if kingFile != None && kingFile != king {
			continue
		}
		if rookFiles[side] != None && rookFiles[side] != file {
			continue
		}
		kingFile, rookFiles[side] = king, file
		rooks[colour+side] = first + file
	}
	return rooks
}

func (b *Board) countMen(white bool) int {
	n := 0
	for _, man := range b {
		if isOwn(man, white) {
			n++
		}
	}
	return n
}

// Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
// missing pawns could have become (a bishop never changes colour); or pawns off their files by more
// captures than the other side has lost men. Empty when there is nothing of the kind.
func (b *Board) materialProblem() string {
	for _, white := range []bool{true, false} {
		pawns := b.count(manOf('p', white))
		dark := b.countOnDark(manOf('b', white))
		light := b.count(manOf('b', white)) - dark
		extra := 0
		for _, beyond := range []int{b.count(manOf('q', white)) - 1, b.count(manOf('r', white)) - 2,
			b.count(manOf('n', white)) - 2, dark - 1, light - 1} {
			extra += max(0, beyond)
		}
		switch {
		case pawns > 8:
			return "pawns"
		case b.countMen(white) > 16:
			return "pieces"
		case extra > 8-pawns:
			return "promo"
		}
	}
	for _, white := range []bool{true, false} {
		// fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to
		// the h-file, from the first j starting files, one pawn from each.
		var fewest [9]int
		for file := 0; file < 8; file++ {
			for rank := 1; rank < 7; rank++ {
				if b.at(file, rank) != manOf('p', white) {
					continue
				}
				next := [9]int{99}
				for j := 1; j <= 8; j++ {
					changes := max(file-(j-1), (j-1)-file)
					next[j] = min(next[j-1], fewest[j-1]+changes)
				}
				fewest = next
			}
		}
		if fewest[8] > 16-b.countMen(!white) {
			return "captures"
		}
	}
	return ""
}

// A man put on a square.
type put struct {
	square int
	man    byte
}

// With these men put on the board, is the king of White (white = true) or Black out of check?
func (b Board) safeWith(white bool, puts ...put) bool {
	for _, p := range puts {
		b[p.square] = p.man
	}
	return !b.inCheck(white)
}

// Did the check on the side to move come from a last move? True when some move of the other side,
// the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
// advance it records; with quiet, only moves that leave the halfmove clock running.
func (p *Position) checkExplained(enPassant int, quiet bool) bool {
	b, white, mover := &p.Board, p.WhiteToMove, !p.WhiteToMove
	pawn := manOf('p', mover)
	up := -8 // the way the mover's pawns go
	if mover {
		up = 8
	}
	if enPassant != None {
		return b.safeWith(white, put{enPassant - up, pawn}, put{enPassant + up, '.'})
	}
	men := b.countMen(white)
	// What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
	// passant, and a pawn that promoted: each only if a man or a pawn is missing.
	taken := byte('.')
	if men < 16 && !quiet {
		taken = manOf('n', white)
	}
	passant, promoted := men < 16 && b.count(manOf('p', white)) < 8, b.count(pawn) < 8
	for to, man := range b {
		if !isOwn(man, mover) {
			continue
		}
		kind, file, rank, behind := kindOf(man), to%8, to/8, to-up
		height := 7 - rank // the rank, counted from the mover's side
		if mover {
			height = rank
		}
		byPawn := kind == 'p' && height >= 2
		promotion := promoted && kind != 'p' && kind != 'k' && height == 7
		if !quiet && (byPawn || promotion) {
			// a pawn's advance, or its capture (promoting on the last rank)
			if b[behind] == '.' && b.safeWith(white, put{behind, pawn}, put{to, '.'}) {
				return true
			}
			if byPawn && height == 3 && b[behind] == '.' && b[behind-up] == '.' &&
				b.safeWith(white, put{behind - up, pawn}, put{to, '.'}) {
				return true
			}
			for _, df := range []int{-1, 1} {
				if b.at(file+df, behind/8) != '.' {
					continue
				}
				if taken != '.' && b.safeWith(white, put{behind + df, pawn}, put{to, taken}) {
					return true
				}
				if byPawn && passant && height == 5 && b[behind] == '.' &&
					b.safeWith(white, put{behind + df, pawn}, put{to, '.'}, put{behind, manOf('p', white)}) {
					return true
				}
			}
		}
		if kind == 'p' {
			continue
		}
		for _, s := range steps(kind) { // a piece's move
			for f, r := file+s.file, rank+s.rank; b.at(f, r) == '.'; f, r = f+s.file, r+s.rank {
				if b.safeWith(white, put{8*r + f, man}, put{to, taken}) {
					return true
				}
				if kind == 'n' || kind == 'k' {
					break
				}
			}
		}
		if kind == 'k' && height == 0 && (file == 2 || file == 6) { // castling, from any files
			rook, first := to+1, 8*rank
			if file == 6 {
				rook = to - 1
			}
			if b[rook] != manOf('r', mover) {
				continue
			}
			free := func(sq int) bool { return b[sq] == '.' || sq == to || sq == rook }
			for kf := 1; kf <= 6; kf++ {
				for rf := 0; rf <= 7; rf++ {
					if rf == kf || (rf > kf) != (file == 6) || !free(first+kf) || !free(first+rf) {
						continue
					}
					if b.safeWith(white, put{to, '.'}, put{rook, '.'}, put{first + kf, man}, put{first + rf, b[rook]}) {
						return true
					}
				}
			}
		}
	}
	return false
}

// ReadFen reads a FEN. The error says why it is refused: syntax, kings, pawnrank, oppcheck, pawns,
// pieces, promo, captures or checks (the last five only when strict).
func ReadFen(fen string, strict bool) (Position, error) {
	p := Position{EnPassant: None}
	syntax := errors.New("syntax")
	// the fields; those after the side to move may be missing
	fields := strings.Fields(fen)
	if len(fields) < 2 {
		return p, syntax
	}
	fields = append(fields, "-", "-", "-", "-")
	side, castling, ep := fields[1], fields[2], fields[3]

	// the board
	for sq := range p.Board {
		p.Board[sq] = '.'
	}
	rank, file := 7, 0
	for _, c := range []byte(fields[0]) {
		switch {
		case c == '/':
			if file != 8 || rank == 0 {
				return p, syntax
			}
			rank, file = rank-1, 0
		case c >= '1' && c <= '8':
			file += int(c - '0')
		case strings.IndexByte("pnbrqkPNBRQK", c) >= 0 && file < 8:
			p.Board[8*rank+file] = c
			file++
		default:
			return p, syntax
		}
	}
	if file != 8 || rank != 0 {
		return p, syntax
	}

	// the other fields
	if side != "w" && side != "b" {
		return p, syntax
	}
	if castling != "-" && !allIn(castling, "KQkqABCDEFGHabcdefgh") {
		return p, syntax
	}
	if ep != "-" && (len(ep) != 2 || ep[0] < 'a' || ep[0] > 'h' || ep[1] < '1' || ep[1] > '8') {
		return p, syntax
	}
	halfmove, ok := number(fields[4])
	if _, alsoOk := number(fields[5]); !ok || !alsoOk {
		return p, syntax
	}
	if p.Board.count('K') != 1 || p.Board.count('k') != 1 {
		return p, errors.New("kings")
	}
	for f := 0; f < 8; f++ {
		if kindOf(p.Board[f]) == 'p' || kindOf(p.Board[56+f]) == 'p' {
			return p, errors.New("pawnrank")
		}
	}
	white := side == "w"
	p.WhiteToMove, p.Halfmove, p.Rooks = white, halfmove, readCastling(castling, &p.Board)

	// The en passant square stands only behind a pawn that has just advanced two squares.
	square, up, epRank := None, -8, byte('3')
	if white {
		up, epRank = 8, '6'
	}
	if ep != "-" && ep[1] == epRank && halfmove == 0 {
		s := 8*int(ep[1]-'1') + int(ep[0]-'a')
		if p.Board[s] == '.' && p.Board[s+up] == '.' && p.Board[s-up] == manOf('p', !white) {
			square = s
		}
	}

	if p.Board.inCheck(!white) {
		return p, errors.New("oppcheck")
	}
	if strict {
		if problem := p.Board.materialProblem(); problem != "" {
			return p, errors.New(problem)
		}
		if square != None && !p.checkExplained(square, false) {
			square = None
		}
		if square == None && p.Board.inCheck(white) && !(halfmove > 0 && p.checkExplained(None, true)) {
			if !p.checkExplained(None, false) {
				return p, errors.New("checks")
			}
			p.Halfmove = 0 // only a capture or a pawn move gives this check: the clock starts again
		}
	}
	if square != None && p.canCaptureEnPassant(square) {
		p.EnPassant = square
	}
	return p, nil
}

// ---- The static tests ----

// 1. The material test: has the side that would mate too little material to mate at all?
func (p *Position) materialTest(white bool) bool {
	b, mater := &p.Board, !white
	if b.count(manOf('q', mater))+b.count(manOf('r', mater)) > 0 {
		return false
	}
	knights, bishops := b.count(manOf('n', mater)), b.count(manOf('b', mater))
	if knights+bishops == 0 { // a king, or a king and pawns
		return b.count(manOf('p', mater)) == 0
	}
	if b.count('P')+b.count('p') > 0 {
		return false
	}
	ownKnights, ownBishops := b.count(manOf('n', white)), b.count(manOf('b', white))
	if knights > 0 { // one knight: the king must have a bishop, a knight or a rook of its own in its way
		return knights == 1 && bishops == 0 && ownKnights+ownBishops+b.count(manOf('r', white)) == 0
	}
	// bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
	dark, inTheWay := b.countOnDark(manOf('b', mater)), b.countOnDark(manOf('b', white))
	if dark > 0 && dark < bishops {
		return false
	}
	if dark > 0 {
		inTheWay = ownBishops - inTheWay
	}
	return ownKnights == 0 && inTheWay == 0
}

// 2. What the lock detector (lock/lock.go) reads from this position.
func (p *Position) pieces() lock.Pieces {
	set := func(letter byte) (s uint64) {
		for sq, man := range p.Board {
			if man == letter {
				s |= 1 << sq
			}
		}
		return s
	}
	return lock.Pieces{
		WhitePawns: set('P'), BlackPawns: set('p'), WhiteKing: set('K'), BlackKing: set('k'),
		WhiteBishops: set('B'), BlackBishops: set('b'), WhiteKnights: set('N'), BlackKnights: set('n'),
		WhiteRooks: set('R'), BlackRooks: set('r'), WhiteQueens: set('Q'), BlackQueens: set('q'),
		WhiteToMove: p.WhiteToMove, EnPassant: p.EnPassant != None,
		WhiteCastles: p.Rooks[0] != None || p.Rooks[1] != None, BlackCastles: p.Rooks[2] != None || p.Rooks[3] != None,
	}
}

// Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
// move while an en passant capture stood, and a step out of a pawn's check. While an en passant
// capture stands they are not asked.
func testsChange(p, q *Position) bool {
	if q.EnPassant != None {
		return false
	}
	king := p.Board.squareOf(manOf('k', p.WhiteToMove))
	ahead, pawn := king/8-1, manOf('p', !p.WhiteToMove)
	if p.WhiteToMove {
		ahead = king/8 + 1
	}
	pawnCheck := p.Board.at(king%8-1, ahead) == pawn || p.Board.at(king%8+1, ahead) == pawn
	return q.Halfmove == 0 || p.EnPassant != None || pawnCheck
}

// ---- The searches ----

// The position without its halfmove clock: what makes two positions the same.
func (p Position) key() Position {
	p.Halfmove = 0
	return p
}

// What a search keeps.
type search struct {
	white  bool              // the side asked about
	budget int               // the moves it may play
	drawn  map[Position]bool // where the repetition rule ends the game
	nodes  int               // the moves played so far
	reason Reason            // why it fails, once it does
	seen   map[Position]int  // the positions met, with their halfmove clocks
}

func newSearch(white bool, budget int, drawn map[Position]bool) *search {
	return &search{white: white, budget: budget, drawn: drawn, reason: Budget, seen: map[Position]int{}}
}

func (s *search) fails(why Reason) bool {
	s.reason = why
	return false
}

// 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
// from this position end without a mate, within `depth` plies? changed: can the static tests say
// something new here?
func (s *search) domino(p *Position, depth int, changed bool) bool {
	now := p.key()
	if _, met := s.seen[now]; met || s.drawn[now] {
		return true
	}
	s.seen[now] = p.Halfmove
	if changed && (p.materialTest(s.white) || lock.Locked(p.pieces(), s.white)) {
		return true
	}
	moves := p.LegalMoves()
	if len(moves) == 0 { // a mate of the side asked about; if not, a stalemate or a mate of the other side
		return !p.Board.inCheck(s.white) || s.fails(Mate)
	}
	if depth == 0 {
		return s.fails(Horizon)
	}
	for _, m := range moves {
		if s.nodes == s.budget {
			return s.fails(Budget)
		}
		s.nodes++
		q := p.AfterMove(m)
		if !s.domino(&q, depth-1, testsChange(p, &q)) {
			return false
		}
	}
	return true
}

// 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
// move starts the clock again; what can follow that move the ladder says. Does every line from this
// position end without a mate, and with every such move leading where no mate can follow? bound: the
// clock bound (clock/clock.go), or nil; dead: the positions after such moves where none can.
func (s *search) outlasts(p *Position, moveRule int, bound *clock.Clock, dead map[Position]bool) bool {
	now, left := p.key(), moveRule-p.Halfmove
	if halfmove, met := s.seen[now]; s.drawn[now] || met && halfmove <= p.Halfmove { // met with as many plies left, or more
		return true
	}
	s.seen[now] = p.Halfmove
	if left <= 0 || bound != nil && !bound.InTime(p.Board, p.WhiteToMove, left) {
		return true
	}
	moves := p.LegalMoves()
	for _, quiet := range []bool{false, true} { // the captures and pawn moves first
		for _, m := range moves {
			q := p.AfterMove(m)
			if q.Halfmove > 0 != quiet {
				continue
			}
			if s.nodes >= s.budget {
				return s.fails(Budget)
			}
			s.nodes++
			if q.WhiteToMove == s.white && q.Board.inCheck(s.white) && len(q.LegalMoves()) == 0 {
				return s.fails(Mate)
			}
			if quiet {
				if !s.outlasts(&q, moveRule, bound, dead) {
					return false
				}
			} else if !dead[q] {
				proof := q.CannotBeMated(s.white, 0)
				s.nodes += proof.Nodes
				if !proof.Proven {
					return s.fails(Horizon)
				}
				dead[q] = true
			}
		}
	}
	return true
}

// 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none
// of them a move after any move of the side asked about. Not asked while that side may castle, nor
// where the game is over.
func (p *Position) stuckMater(white bool) bool {
	rooks := p.Rooks[2:]
	if white {
		rooks = p.Rooks[:2]
	}
	if p.WhiteToMove != white || rooks[0] != None || rooks[1] != None {
		return false
	}
	for _, kind := range []byte("nbrq") {
		if p.Board.count(manOf(kind, !white)) > 0 {
			return false
		}
	}
	for _, m := range p.LegalMoves() {
		if q := p.AfterMove(m); len(q.LegalMoves()) > 0 {
			return false
		}
	}
	return true
}

// CannotBeMated answers: can White (white = true) or Black never be mated, whatever legal moves are
// played? moveRule: the plies without a capture or a pawn move at which the game ends by itself (150
// or 100; 0: it does not).
func (p *Position) CannotBeMated(white bool, moveRule int) Proof {
	return p.prove(white, moveRule, nil, true)
}

// The same in a game: drawn are the positions where the repetition rule ends it, and changed says
// whether the static tests can say something new here.
func (p *Position) prove(white bool, moveRule int, drawn map[Position]bool, changed bool) Proof {
	if changed && p.materialTest(white) {
		return Proof{true, Material, 0}
	}
	pieces := p.pieces()
	if changed && lock.Locked(pieces, white) || lock.StalematedFlagged(pieces, white) {
		return Proof{true, Lock, 0}
	}
	first := newSearch(white, dominoNodes, nil)
	if first.domino(p, dominoPlies, false) {
		return Proof{true, Domino, first.nodes}
	}
	last, nodes, proven := first, first.nodes, false
	if first.reason != Mate {
		if p.stuckMater(white) {
			return Proof{true, Stuck, nodes}
		}
		last = newSearch(white, deepNodes, nil)
		proven = last.domino(p, deepPlies, false)
		nodes += last.nodes
		if proven {
			return Proof{true, Deep, nodes}
		}
	} else if nodes == 0 {
		return Proof{false, Mate, 0} // mated already
	}
	if moveRule > 0 && p.Halfmove+rulePlies >= moveRule {
		last = newSearch(white, ruleNodes, drawn)
		var bound *clock.Clock
		if p.Rooks == [4]int{None, None, None, None} {
			bound = clock.New(p.Board, white)
		}
		proven = p.Halfmove >= moveRule || last.outlasts(p, moveRule, bound, map[Position]bool{})
		nodes += min(last.nodes, ruleNodes)
	} else if len(drawn) > 0 {
		last = newSearch(white, deepNodes, drawn)
		if first.reason == Mate {
			last.budget = dominoNodes
		}
		proven = last.domino(p, deepPlies, false)
		nodes += last.nodes
	}
	if proven {
		return Proof{true, Rules, nodes}
	}
	return Proof{false, last.reason, nodes}
}

// ---- A game ----

// Game is a game from a position. Start one with NewGame.
type Game struct {
	Position                 Position
	Result                   Result // Ongoing until the game ends
	Ply                      int    // plies played
	Repetitions              int    // how many times the position has occurred
	WhiteDownAt, BlackDownAt int    // the ply at which each side was proven unable to mate, or None
	fiftyMoves, threefold    bool
	history                  []Position // the positions since the last capture or pawn move
}

// NewGame starts a game. It ends by itself at the 75-move rule, or at the 50-move rule with
// fiftyMoves; and at fivefold repetition, or at threefold with threefold.
func NewGame(p Position, fiftyMoves, threefold bool) *Game {
	g := &Game{
		Position: p, Repetitions: 1, WhiteDownAt: None, BlackDownAt: None,
		fiftyMoves: fiftyMoves, threefold: threefold, history: []Position{p.key()},
	}
	g.judge(true)
	return g
}

// Play plays a move and brings the result up to date; false when it is not legal or the game is over.
func (g *Game) Play(m Move) bool {
	if g.Result != Ongoing || !slices.Contains(g.Position.LegalMoves(), m) {
		return false
	}
	before := g.Position
	g.Position = before.AfterMove(m)
	g.Ply++
	// A position before a capture or a pawn move can never come back.
	if g.Position.Halfmove == 0 {
		g.history = nil
	}
	g.history = append(g.history, g.Position.key())
	g.Repetitions = 0
	for _, earlier := range g.history {
		if earlier == g.Position.key() {
			g.Repetitions++
		}
	}
	g.judge(testsChange(&before, &g.Position))
	return true
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
// a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
// the game. changed: can the static tests say something new?
func (g *Game) judge(changed bool) {
	p := &g.Position
	if len(p.LegalMoves()) == 0 {
		switch {
		case !p.Board.inCheck(p.WhiteToMove):
			g.Result = Stalemate
		case p.WhiteToMove:
			g.Result = BlackMates
		default:
			g.Result = WhiteMates
		}
		return
	}
	moveRule, repetition := 150, 5
	if g.fiftyMoves {
		moveRule = 100
	}
	if g.threefold {
		repetition = 3
	}
	// the positions before this one, and those that need to occur only once more
	times, drawn := map[Position]int{}, map[Position]bool{}
	for _, earlier := range g.history[:len(g.history)-1] {
		times[earlier]++
		if times[earlier] >= repetition-1 {
			drawn[earlier] = true
		}
	}
	if g.WhiteDownAt == None && p.prove(false, moveRule, drawn, changed).Proven {
		g.WhiteDownAt = g.Ply
	}
	if g.BlackDownAt == None && p.prove(true, moveRule, drawn, changed).Proven {
		g.BlackDownAt = g.Ply
	}
	switch {
	case g.fiftyMoves && p.Halfmove >= 100:
		g.Result = FiftyMoves
	case p.Halfmove >= 150:
		g.Result = SeventyFiveMoves
	case g.threefold && g.Repetitions >= 3:
		g.Result = Threefold
	case g.Repetitions >= 5:
		g.Result = Fivefold
	case g.WhiteDownAt != None && g.BlackDownAt != None:
		g.Result = DeadPosition
	}
}

// CanClaim answers: may the player to move claim a draw (the 50-move rule or threefold repetition)?
func (g *Game) CanClaim() bool {
	return g.Result == Ongoing && (g.Position.Halfmove >= 100 || g.Repetitions >= 3)
}

// Verdict returns the result if the flag of White (white = true) or Black falls now, or that side
// resigns.
func (g *Game) Verdict(white, resigns bool) Result {
	if g.Result != Ongoing {
		return g.Result
	}
	opponentDownAt, onTime, byResignation := g.WhiteDownAt, WhiteOnTime, WhiteByResignation
	if white {
		opponentDownAt, onTime, byResignation = g.BlackDownAt, BlackOnTime, BlackByResignation
	}
	if opponentDownAt != None { // the opponent can never mate
		onTime, byResignation = DrawOnTime, DrawOnResignation
	}
	if resigns {
		return byResignation
	}
	return onTime
}
