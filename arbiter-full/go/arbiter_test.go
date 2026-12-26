// Tests arbiter.go on ../positions.tsv, ../games.tsv and ../perft.tsv:  go test -v
// (the three files from another folder: TESTS=folder go test -v)

package arbiter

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
func readAs(p Position) string {
	rooks, ep := "", "-"
	for i, sq := range p.Rooks {
		if sq != None {
			rooks += string("ABCDEFGHabcdefgh"[sq%8+i/2*8])
		}
	}
	if rooks == "" {
		rooks = "-"
	}
	if p.EnPassant != None {
		ep = fmt.Sprintf("%c%d", 'a'+p.EnPassant%8, p.EnPassant/8+1)
	}
	return fmt.Sprintf("%s %s %d", rooks, ep, p.Halfmove)
}

func proofAs(proof Proof) string {
	if proof.Proven != (proof.Reason <= Rules) {
		return "proven and reason disagree"
	}
	return fmt.Sprintf("%s %d", proof.Reason, proof.Nodes)
}

func readMove(m string) Move {
	square := func(name string) int { return int(name[0]-'a') + 8*int(name[1]-'1') }
	move := Move{square(m), square(m[2:]), 0}
	if len(m) > 4 {
		move.Promotion = m[4]
	}
	return move
}

func bit(b bool) string {
	if b {
		return "1"
	}
	return "0"
}

func TestArbiter(t *testing.T) {
	wrong := 0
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
			_, plies, _ := strings.Cut(f[1], " ") // "loose 150": asked under the 75-move rule
			moveRule, _ := strconv.Atoi(plies)
			check(f[0], "White", f[3], proofAs(p.CannotBeMated(true, moveRule)))
			check(f[0], "Black", f[4], proofAs(p.CannotBeMated(false, moveRule)))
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
		if g.Play(Move{0, 0, 0}) {
			check(f[0], "a1a1", "refused", "played")
		}
		reps, claims := fmt.Sprint(g.Repetitions), bit(g.CanClaim())
		for _, m := range strings.Fields(strings.Trim(f[2], "-")) {
			if !g.Play(readMove(m)) {
				check(f[0], "move", m, "not legal")
				break
			}
			reps += fmt.Sprint(g.Repetitions)
			claims += bit(g.CanClaim())
		}
		if g.Result != Ongoing {
			for _, m := range g.Position.LegalMoves() {
				if g.Play(m) {
					check(f[0], "a move after the end", "refused", "played")
				}
			}
		}
		check(f[0], "repetitions", f[3], reps)
		check(f[0], "claims", f[4], claims)
		check(f[0], "result", f[5], g.Result)
		check(f[0], "White down at", f[6], g.WhiteDownAt)
		check(f[0], "Black down at", f[7], g.BlackDownAt)
		check(f[0], "White's flag falls", f[8], g.Verdict(true, false))
		check(f[0], "Black resigns", f[9], g.Verdict(false, true))
	}

	perfts := lines(t, "perft.tsv")
	for _, f := range perfts {
		p, err := ReadFen(f[0], false)
		if err != nil {
			check(f[0], "read", "a position", err)
			continue
		}
		depth, _ := strconv.Atoi(f[1])
		check(f[0], "perft", f[2], p.Perft(depth))
	}

	fmt.Printf("go: %d positions, %d games, %d perfts, %d wrong\n", len(positions), len(games), len(perfts), wrong)
	if wrong > 0 {
		t.Fail()
	}
}
