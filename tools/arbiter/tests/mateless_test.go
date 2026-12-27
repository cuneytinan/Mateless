// Tests mateless.go on ../positions.tsv, ../games.tsv and ../perft.tsv:  go test -v
// (the three files from another folder: TESTS=folder go test -v)

package mateless

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// The lines of a file that are not comments, cut at their tabs.
func lines(t *testing.T, name string) (all [][]string) {
	folder := os.Getenv("TESTS")
	if folder == "" {
		folder = ".."
	}
	text, err := os.ReadFile(filepath.Join(folder, name))
	if err != nil {
		t.Fatal(err)
	}
	for _, line := range strings.Split(string(text), "\n") {
		if line != "" && line[0] != '#' {
			all = append(all, strings.Split(line, "\t"))
		}
	}
	return all
}

// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
func readAs(p *Position) string {
	rooks, ep := "", "-"
	for i, sq := range p.CastlingRook {
		if p.Castling>>i&1 != 0 {
			rooks += string("ABCDEFGHabcdefgh"[int(sq)%8+i/2*8])
		}
	}
	if rooks == "" {
		rooks = "-"
	}
	if p.EnPassant != NO_SQUARE {
		ep = fmt.Sprintf("%c%d", 'a'+p.EnPassant%8, p.EnPassant/8+1)
	}
	return fmt.Sprintf("%s %s %d", rooks, ep, p.Halfmove)
}

func proofAs(proof Proof) string {
	if proof.Proven != (proof.Reason <= RULES) {
		return "proven and reason disagree"
	}
	return fmt.Sprintf("%s %d", REASON_NAMES[proof.Reason], proof.Moves)
}

func readMove(m string) (from, to, promotion int) {
	square := func(name string) int { return int(name[0]-'a') + 8*int(name[1]-'1') }
	if len(m) > 4 {
		promotion = map[byte]int{'q': QUEEN, 'r': ROOK, 'b': BISHOP, 'n': KNIGHT}[m[4]]
	}
	return square(m), square(m[2:]), promotion
}

func digit(b bool) string {
	if b {
		return "1"
	}
	return "0"
}

func TestMateless(t *testing.T) {
	wrong, search := 0, NewSearch()
	// One answer against the file's.
	check := func(fen, what, expected string, got any) {
		if fmt.Sprint(got) == expected {
			return
		}
		wrong++
		if wrong <= 10 {
			fmt.Printf("wrong: %s: %s: expected %s, got %v\n", fen, what, expected, got)
		}
	}

	positions := lines(t, "positions.tsv")
	for _, f := range positions {
		p, err := ReadFen(f[0], strings.HasPrefix(f[1], "strict"))
		if err != nil {
			check(f[0], "read", f[2], err)
			continue
		}
		check(f[0], "read", f[2], readAs(p))
		if len(f) > 3 {
@FULL@			_, plies, _ := strings.Cut(f[1], " ") // "loose 150": asked under the 75-move rule
			moveRule, _ := strconv.Atoi(plies)
@END@			check(f[0], "White", f[3], proofAs(CannotBeMated(search, p, true@RULE@)))
			check(f[0], "Black", f[4], proofAs(CannotBeMated(search, p, false@RULE@)))
		}
	}

	games := lines(t, "games.tsv")
	for _, f := range games {
		p, err := ReadFen(f[0], true)
		if err != nil {
			check(f[0], "read", "a position", err)
			continue
		}
		g := NewGame(p, strings.HasPrefix(f[1], "50"), strings.HasSuffix(f[1], "3"))
		if GamePlay(g, 0, 0, 0) {
			check(f[0], "a1a1", "refused", "played")
		}
		reps, claims := fmt.Sprint(g.Repetitions), digit(GameCanClaim(g))
		for _, m := range strings.Fields(strings.Trim(f[2], "-")) {
			from, to, promotion := readMove(m)
			if !GamePlay(g, from, to, promotion) {
				check(f[0], "move", m, "not legal")
				break
			}
			reps += fmt.Sprint(g.Repetitions)
			claims += digit(GameCanClaim(g))
		}
		moves := make([]int, MAX_MOVES)
		if g.Result != ONGOING && LegalMoves(&g.Position, moves) > 0 && GamePlay(g, moves[0]&63, moves[0]>>6&63, 0) {
			check(f[0], "a move after the end", "refused", "played")
		}
		check(f[0], "repetitions", f[3], reps)
		check(f[0], "claims", f[4], claims)
		check(f[0], "result", f[5], RESULT_NAMES[g.Result])
		check(f[0], "White down at", f[6], g.WhiteDownAt)
		check(f[0], "Black down at", f[7], g.BlackDownAt)
		check(f[0], "White's flag falls", f[8], RESULT_NAMES[GameVerdict(g, true, false)])
		check(f[0], "Black resigns", f[9], RESULT_NAMES[GameVerdict(g, false, true)])
	}

	perfts := lines(t, "perft.tsv")
	for _, f := range perfts {
		p, err := ReadFen(f[0], false)
		if err != nil {
			check(f[0], "read", "a position", err)
			continue
		}
		depth, _ := strconv.Atoi(f[1])
		check(f[0], "perft", f[2], Perft(p, depth))
	}

	fmt.Printf("go: %d positions, %d games, %d perfts, %d wrong\n", len(positions), len(games), len(perfts), wrong)
	if wrong > 0 {
		t.Fail()
	}
}
