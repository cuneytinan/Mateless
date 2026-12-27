// Tests mateless on ../positions.tsv, ../games.tsv and ../perft.tsv:  cargo test --release -- --nocapture
// (the three files from another folder:  TESTS=folder cargo test --release -- --nocapture)
use mateless::*;
use std::fmt::Display;

/// The text of a test file.
fn text(name: &str) -> String {
    let folder = std::env::var("TESTS")
        .unwrap_or_else(|_| concat!(env!("CARGO_MANIFEST_DIR"), "/..").to_string());
    let path = format!("{folder}/{name}");
    std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("{path}: {e}"))
}

/// The lines that are not comments, cut at their tabs.
fn lines(text: &str) -> Vec<Vec<&str>> {
    text.lines()
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .map(|l| l.split('\t').collect())
        .collect()
}

/// What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
fn read_as(p: &Position) -> String {
    let letter = |i: usize, sq: usize| if i < 2 { b"ABCDEFGH"[sq % 8] } else { b"abcdefgh"[sq % 8] } as char;
    let rooks: String = (0..4)
        .filter(|i| p.castling >> i & 1 != 0)
        .map(|i| letter(i, p.castling_rook[i] as usize))
        .collect();
    let ep = if p.en_passant == NO_SQUARE {
        "-".to_string()
    } else {
        format!("{}{}", letter(2, p.en_passant as usize), p.en_passant / 8 + 1)
    };
    format!(
        "{} {ep} {}",
        if rooks.is_empty() { "-" } else { &rooks },
        p.halfmove
    )
}

fn proof_as(proof: Proof) -> String {
    if proof.proven != (proof.reason <= RULES) {
        return "proven and reason disagree".to_string();
    }
    format!("{} {}", REASON_NAMES[proof.reason as usize], proof.moves)
}

/// Plays the move the file writes as e2e4 or e7e8q.
fn play(g: &mut Game, m: &str) -> bool {
    let name = m.as_bytes();
    let square = |i: usize| (name[i] - b'a') as i32 + 8 * (name[i + 1] - b'1') as i32;
    let kind = match name.get(4) {
        None => 0,
        Some(b'q') => QUEEN,
        Some(b'r') => ROOK,
        Some(b'b') => BISHOP,
        Some(_) => KNIGHT,
    };
    game_play(g, square(0), square(2), kind)
}

#[test]
fn arbiter() {
    let mut wrong = 0;
    let mut search = Search::memory();
    // One answer against the file's.
    let mut check = |fen: &str, what: &str, expected: &str, got: &dyn Display| {
        if got.to_string() != expected {
            wrong += 1;
            if wrong <= 10 {
                println!("wrong: {fen}: {what}: expected {expected}, got {got}");
            }
        }
    };

    let file = text("positions.tsv");
    let positions = lines(&file);
    for f in &positions {
        match Position::read_fen(f[0], f[1].starts_with("strict")) {
            Err(why) => check(f[0], "read", f[2], &why),
            Ok(p) => {
                check(f[0], "read", f[2], &read_as(&p));
                if f.len() > 4 {
@FULL@                    // "loose 150": asked under the 75-move rule
                    let move_rule = f[1]
                        .split_once(' ')
                        .map_or(0, |(_, plies)| plies.parse().unwrap());
@END@                    check(
                        f[0],
                        "White",
                        f[3],
                        &proof_as(cannot_be_mated(&mut search, &p, true@RULE@)),
                    );
                    check(
                        f[0],
                        "Black",
                        f[4],
                        &proof_as(cannot_be_mated(&mut search, &p, false@RULE@)),
                    );
                }
            }
        }
    }

    let file = text("games.tsv");
    let games = lines(&file);
    for f in &games {
        let mut g = Game::from(
            &Position::read_fen(f[0], true).unwrap(),
            f[1].starts_with("50"),
            f[1].ends_with('3'),
        );
        if play(&mut g, "a1a1") {
            check(f[0], "a1a1", "refused", &"played");
        }
        let bit = |b| if b { '1' } else { '0' };
        let (mut reps, mut claims) = (g.repetitions.to_string(), bit(game_can_claim(&g)).to_string());
        for m in f[2].split(' ').filter(|&m| m != "-") {
            if !play(&mut g, m) {
                check(f[0], "move", m, &"not legal");
                break;
            }
            reps += &g.repetitions.to_string();
            claims.push(bit(game_can_claim(&g)));
        }
        let mut left = [0; MAX_MOVES as usize];
        if g.result != ONGOING
            && legal_moves(&g.position, &mut left) > 0
            && game_play(&mut g, left[0] & 63, left[0] >> 6 & 63, 0)
        {
            check(f[0], "a move after the end", "refused", &"played");
        }
        check(f[0], "repetitions", f[3], &reps);
        check(f[0], "claims", f[4], &claims);
        check(f[0], "result", f[5], &RESULT_NAMES[g.result as usize]);
        check(f[0], "White down at", f[6], &g.white_down_at);
        check(f[0], "Black down at", f[7], &g.black_down_at);
        check(
            f[0],
            "White's flag falls",
            f[8],
            &RESULT_NAMES[game_verdict(&g, true, false) as usize],
        );
        check(
            f[0],
            "Black resigns",
            f[9],
            &RESULT_NAMES[game_verdict(&g, false, true) as usize],
        );
    }

    let file = text("perft.tsv");
    let perfts = lines(&file);
    for f in &perfts {
        check(
            f[0],
            "perft",
            f[2],
            &perft(&mut Position::read_fen(f[0], false).unwrap(), f[1].parse().unwrap()),
        );
    }

    println!(
        "rust: {} positions, {} games, {} perfts, {wrong} wrong",
        positions.len(),
        games.len(),
        perfts.len()
    );
    assert_eq!(wrong, 0, "{wrong} wrong");
}
