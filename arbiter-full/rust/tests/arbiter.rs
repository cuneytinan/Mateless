// Tests the arbiter on ../positions.tsv, ../games.tsv and ../perft.tsv:  cargo test --release -- --nocapture
// (the three files from another folder:  TESTS=folder cargo test --release -- --nocapture)
use mateless_arbiter::{
    cannot_be_mated, read_fen, Game, GameResult, Move, Position, Proof, Reason,
};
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
    let rooks: String = p
        .rooks
        .iter()
        .enumerate()
        .filter_map(|(i, sq)| sq.map(|sq| letter(i, sq)))
        .collect();
    let ep = p.en_passant.map_or("-".to_string(), |sq| {
        format!("{}{}", letter(2, sq), sq / 8 + 1)
    });
    format!(
        "{} {ep} {}",
        if rooks.is_empty() { "-" } else { &rooks },
        p.halfmove
    )
}

fn proof_as(proof: Proof) -> String {
    if proof.proven
        == matches!(
            proof.reason,
            Reason::Mate | Reason::Horizon | Reason::Budget
        )
    {
        return "proven and reason disagree".to_string();
    }
    format!("{} {}", proof.reason.in_words(), proof.nodes)
}

fn square(name: &[u8]) -> usize {
    (name[0] - b'a') as usize + 8 * (name[1] - b'1') as usize
}

fn down_at(ply: Option<u32>) -> String {
    ply.map_or("-1".to_string(), |ply| ply.to_string())
}

#[test]
fn arbiter() {
    let mut wrong = 0;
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
        match read_fen(f[0], f[1].starts_with("strict")) {
            Err(why) => check(f[0], "read", f[2], &why),
            Ok(p) => {
                check(f[0], "read", f[2], &read_as(&p));
                if f.len() > 4 {
                    // "loose 150": asked under the 75-move rule
                    let move_rule = f[1]
                        .split_once(' ')
                        .map_or(0, |(_, plies)| plies.parse().unwrap());
                    check(
                        f[0],
                        "White",
                        f[3],
                        &proof_as(cannot_be_mated(&p, true, move_rule)),
                    );
                    check(
                        f[0],
                        "Black",
                        f[4],
                        &proof_as(cannot_be_mated(&p, false, move_rule)),
                    );
                }
            }
        }
    }

    let file = text("games.tsv");
    let games = lines(&file);
    for f in &games {
        let mut g = Game::new(
            read_fen(f[0], true).unwrap(),
            f[1].starts_with("50"),
            f[1].ends_with('3'),
        );
        if g.play(Move {
            from: 0,
            to: 0,
            promotion: None,
        }) {
            check(f[0], "a1a1", "refused", &"played");
        }
        let bit = |b| if b { '1' } else { '0' };
        let (mut reps, mut claims) = (g.repetitions().to_string(), bit(g.can_claim()).to_string());
        for m in f[2].split(' ').filter(|&m| m != "-") {
            let (from, to) = (square(m.as_bytes()), square(&m.as_bytes()[2..]));
            if !g.play(Move {
                from,
                to,
                promotion: m.chars().nth(4),
            }) {
                check(f[0], "move", m, &"not legal");
                break;
            }
            reps += &g.repetitions().to_string();
            claims.push(bit(g.can_claim()));
        }
        if g.result() != GameResult::Ongoing
            && g.position().legal_moves().into_iter().any(|m| g.play(m))
        {
            check(f[0], "a move after the end", "refused", &"played");
        }
        check(f[0], "repetitions", f[3], &reps);
        check(f[0], "claims", f[4], &claims);
        check(f[0], "result", f[5], &g.result().in_words());
        check(f[0], "White down at", f[6], &down_at(g.white_down_at()));
        check(f[0], "Black down at", f[7], &down_at(g.black_down_at()));
        check(
            f[0],
            "White's flag falls",
            f[8],
            &g.verdict(true, false).in_words(),
        );
        check(
            f[0],
            "Black resigns",
            f[9],
            &g.verdict(false, true).in_words(),
        );
    }

    let file = text("perft.tsv");
    let perfts = lines(&file);
    for f in &perfts {
        check(
            f[0],
            "perft",
            f[2],
            &read_fen(f[0], false).unwrap().perft(f[1].parse().unwrap()),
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
