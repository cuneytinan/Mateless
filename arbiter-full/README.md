# The full arbiter, alone

The arbiter of [Mateless](https://github.com/cuneytinan/Mateless)'s full version in 23 languages,
the same ones as the fast version's
([`arbiter/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter)): one file on its language's
standard library only. It is Mateless's engine itself, written for speed: bitboards, magic
bitboards, moves made and taken back on one board. All of them are the same algorithm, step for
step, and all give the answers of Mateless's full version on the 4,752 positions, 298 games and 182
move counts beside this file, the number of moves the searches play included.

[Türkçe](README.tr.md) · [The fast version](https://github.com/cuneytinan/Mateless/tree/main/arbiter) · [Try it on the site](https://cuneytinan.github.io/Mateless/)

**Which one?** The fast version is three rungs, meant to run after every move of every game: it is
the one proposed to Lichess. The full one proves more, rarely needed in play, at the price of more code
and a little more time.

## What it answers

**Can this side still mate, by any series of legal moves?** FIDE asks it

- **when a flag falls or a player resigns** (Articles 6.9 and 5.1.2): when the opponent cannot mate,
  the game is drawn;
- **after every move** (Article 5.2.2): when neither side can mate, the position is dead and the
  game ends at once, drawn.

The rungs answer it in turn, until one of them proves it:

1. **material**: the other side has too little material to mate at all;
2. **lock**: the full lock detector: pawns, kings and boxed pieces form a structure that no move can
   open, or whatever the other side plays is a stalemate;
3. **domino**: every line of legal moves ends within 3 plies, and within 10 moves played in all, in a
   stalemate or in a position that a rung above proves;
4. **stuck**: the other side has a king and pawns, and whatever the side asked about plays leaves it
   without a move;
5. **deep**: the same search again, 9 plies and 5,000 moves;
6. **rules**: the game ends first, by the move rule or by repetition.

Rungs 4 and 5 are asked only when rung 3 fails without meeting a mate. Rung 6 is asked only under a
rule: near the move rule (from 40 plies before it on), a search that ends each line where the rule
ends the game, and asks the other rungs about what follows a capture or a pawn move, within 200,000
moves; before that, when a position needs to occur only once more to be drawn, the search of rung 5
with those positions as ends. The clock bound keeps the first of the two short: it says, without
playing a move, that neither a mate nor a capture nor a pawn move can come before the rule ends the
game.

It is **sound, not complete**: what it proves is certain. What it does not prove stays open, and the
side is then taken to be able to mate, as chess servers do today.

## Calling it

Every version has the same functions, named in its language's own style:

```
position = readFen(fen, strict)               // refused, with the reason, when no game can reach it
legalMoves(position, moves)                   // standard chess and Chess960; says how many there are
perft(position, depth)                        // all lines of legal moves, counted

search = newSearch()                          // the searches' memory: one for each thread
cannotBeMated(search, position, white, 0)     // proven or not, by which rung, and the moves searched
cannotBeMated(search, position, white, 150)   // the same under the 75-move rule (100: the 50-move rule)

game = newGame(position)                      // options: the 50-move rule, threefold repetition
gamePlay(game, from, to, promotion)           // false: not legal, or the game is over
game.result                                   // ongoing, or how the game ended
game.position, game.repetitions               // the position now, and how many times it has occurred
gameVerdict(game, white, resigns)             // the result if White's flag falls now, or White resigns
gameCanClaim(game)                            // may the player to move claim a draw?
```

A square is a number: a1 = 0, b1 = 1, …, h8 = 63. A legal move is `from | to << 6 | flags << 12`; the
flags say castling (1), en passant (2), a double step (4), a promotion (8), which the list holds once
for its four men. **Castling is the king's move onto its own rook** (e1h1, not e1g1), in Chess960 and
in standard chess alike. A reason or a result is a number too, with its name in `REASON_NAMES` and
`RESULT_NAMES`. Exact names and types are in each file, where section 15 holds the interface, and in
the test beside it, which calls all of it.

`cannotBeMated` asks about the side that would be mated: true for White means that
*Black* can never win. The last argument is the number of plies without a capture or a pawn move at
which the game ends by itself; 0: no rule ends it. The reason is one of these:

| reason | proven | what |
|---|---|---|
| material, lock, domino, stuck, deep, rules | yes | the rung that proves it |
| mate | no | the search met a mate: the side can be mated |
| horizon, budget | no | the last search reached its last ply, or ran out of moves: unknown |

### A game

A game asks for both sides after every move, under the rules it plays by, and keeps what it finds: a
side once proven unable to mate stays so. The rules can bring a flag down only in a game that ends
by itself: with the 50-move rule or threefold repetition as a claim, the players may play on, so a
game counts on them only when they are its options. After each move it looks, in this order, at
checkmate and stalemate, the move rule, repetition, and the dead position. By itself it ends at the
75-move rule and at fivefold repetition; with its options, at the 50-move rule and at threefold
repetition, as many servers do. The results are:

> ongoing · white checkmates · black checkmates · stalemate · 75-move rule · fivefold repetition ·
> dead position · 50-move rule · threefold repetition · white wins on time · black wins on time ·
> white wins by resignation · black wins by resignation · draw on time · draw on resignation

The clock, draw offers, SAN and PGN are the platform's. To take moves back, keep the games before
them, or play the moves again.

### Reading a FEN

The castling field may be written KQkq or with the rooks' files (HAha). A castling right the board
does not allow is dropped, and an en passant square stays only when a legal capture onto it exists.
A FEN that no game can reach is refused, with one word:

| word | why |
|---|---|
| syntax | it cannot be read |
| kings, pawnrank, oppcheck | not one king each; a pawn on the first or last rank; the side not to move is in check |
| pawns, pieces, promo | more than 8 pawns or 16 men; more promoted men than missing pawns |
| captures | the pawns left their files by more captures than the other side has lost men |
| checks | no last move can have given this check |

The words of the last three rows are asked only when reading is strict, the default; composed
positions are often read without.

## The languages

| language | folder | test, from inside the folder | tested with |
|---|---|---|---|
| C | [`c/`](c/) | `cc -O2 -o test test.c mateless.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (needs 3.0 or later) |
| Elixir | [`elixir/`](elixir/) | `elixir -r mateless.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Mateless.java Test.java && java Test` | Java 21 (needs 17 or later) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Mateless.kt Test.kt -include-runtime -d mateless.jar && java -jar mateless.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (needs 5.4 or later) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -O3 -unsafe -inline 200 -o test mateless.mli mateless.ml test.ml && ./test` | OCaml 4.14 |
| Pascal | [`pascal/`](pascal/) | `fpc -O3 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Mateless.scala Test.scala && scala Test` | Scala 2.11; not compiled with 2.13 or 3 yet |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Mateless.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 or later (it strips the types); `tsc --strict` checks them |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

On the web, the Dart version needs WebAssembly: Dart compiled to JavaScript has no 64-bit integers.
There, you can also call the JavaScript version.

`sh test-all.sh` runs every test whose compiler is installed. Each prints
`<language>: 4752 positions, 298 games, 182 perfts, 0 wrong`.

## How it was tested

Three files, written by `tools/arbiter-tests.js --full` in the Mateless repository. Every answer in
them is the full version's own engine's, `site/second/mateless.js`:

- **`positions.tsv`**: 4,752 FENs, strict and loose, some of them asked about under the 75-move or the
  50-move rule, and for each one either the word it is refused with, or what was read (castling rooks,
  en passant square, halfmove clock) and the proof for White and for Black: the rung or the reason, and
  the moves the searches played. They come from Lichess games lost on time, composed problems, random
  games of standard chess and Chess960, endings near the move rule, and small changes to all of these,
  chosen so that every rule decides some answer; 22 were picked by hand.
- **`games.tsv`**: 298 games, played move by move, under each pair of rules: the repetitions of
  every position, where a draw may be claimed, the result, the ply at which each side was proven
  unable to mate, and the result of a flag and of a resignation at the end.
- **`perft.tsv`**: 182 counts of all lines of legal moves, 180 of them in the list below too. The moves are
  the fast version's, tested there on 487.

Some lines of each were picked because they notice a mistake that all the others let through (below).

**The move counts others published.** `perft-published.tsv` holds 7,888 positions with the counts their
authors gave, up to depth 8: the Chess Programming Wiki's, lists picked for castling, en passant,
promotion, pins, checks and stalemate (Martin Sedlak's, John Merlino's, Roman Hartmann's and others'),
Marcel van Kervinck's positions from random games, and 960 of Chess960. `sh test-all.sh --perft` asks
every version for them, each position as deep as the language's speed allows: 4.9 billion lines of moves in
18 of the languages, 105 million in Elixir and Lua, 18 million in PHP, Python and Ruby. None is wrong.
Stockfish 16 gives the same counts.

Beyond these files, every version was also run on a larger set of the same kind, with no wrong
answer: 70,000 positions, 20,000 of them asked about under a move rule, 40,868 with two or three
open pawn pairs, 25,000 short games, each of which asks about both sides at once, and 150 move
counts. Each version refused or read 40,000 broken FENs (cut, shuffled, very long, with letters of
other alphabets) alike, without a crash or a hang.

And the tests were tested. Every place of the C version's code was changed on purpose, one at a
time: a sign, a number, a comparison. Of those 4,764 mistakes the files here notice 3,886, and
the larger set a few more. The others change no answer there either: as far as we can see they touch
only speed or memory, or look a second time at what is already known.

## How it is fast

The full version is Mateless's engine itself, in every language. Nothing is left out of it to make it shorter:

- **Bitboards.** Every set of squares is a 64-bit number: the men of each kind and colour, the squares
  a side attacks, the pins, a king's reach. JavaScript, TypeScript and Elixir count fast only in smaller
  numbers; there every set is two halves.
- **Magic bitboards.** What a rook, bishop or queen attacks takes one multiplication and one look at a
  table. Large products are slow in Python and Ruby; there the same men are looked up in a hash table.
- **One board.** Moves are made and taken back in place. The pins and the checks are found once for a
  position, so every move made up is legal and none is tried out.
- **Exact hashing.** A position is four 64-bit numbers. The searches and the repetitions compare those,
  in tables that are emptied in one step.
- **Few questions.** A static test is asked only after a move that can change its answer, and one search
  serves both sides of a game.
- **The clock.** Near the move rule, a lower bound on the plies to a mate, a capture or a pawn move cuts
  the search: how fast each man can reach each square, and the cheapest way to cover each set of the
  king's flights, kept for every king's square met.

All 23 files are written from one source by one program, `tools/arbiter/` in the Mateless repository, so
the steps are the same in each. To change something, change the source there and run
`python3 tools/arbiter/build.py`.

On one core of a 2-vCPU cloud machine: a position read from its FEN, asked for both sides and checked
against the file, the average over 270,020 Lichess positions (204,484 games lost on time, 65,536
positions of real games); 498 hard positions near the move rule, both sides asked, the average; and the
hardest position we know, where one side uses up its 200,000 moves. Starting the program is not counted;
warming up is, and takes most of the last two columns where a program is compiled as it runs (C#, Java,
JavaScript, Kotlin, Scala, TypeScript).

| language | a Lichess position, µs | near the move rule, µs | the hardest position, ms |
|---|---|---|---|
| Zig | 1.31 | 32 | 39 |
| C | 1.63 | 43 | 44 |
| Rust | 1.88 | 38 | 45 |
| C++ | 2.2 | 38 | 45 |
| Nim | 2.7 | 38 | 45 |
| Crystal | 3.3 | 37 | 43 |
| Go | 3.3 | 50 | 54 |
| OCaml | 3.5 | 68 | 63 |
| Pascal | 3.5 | 54 | 50 |
| Dart | 4.6 | 62 | 63 |
| JavaScript | 7.3 | 476 | 232 |
| TypeScript | 8.6 | 523 | 269 |
| Java | 8.9 | 554 | 276 |
| Swift | 9.1 | 100 | 115 |
| Kotlin | 9.4 | 642 | 344 |
| C# | 9.9 | 318 | 220 |
| Scala | 11.6 | 741 | 321 |
| Haskell | 20 | 82 | 61 |
| Elixir | 62 | 655 | 1,148 |
| PHP | 74 | 1,528 | 1,218 |
| Lua | 85 | 938 | 862 |
| Python | 164 | 3,170 | 2,913 |
| Ruby | 195 | 3,029 | 3,221 |

The third tier of the site's arbiter (150 plies and 5,000,000 moves, for analysis after the game) is
not here, as it is not in the engine.

## Licence

MIT, © 2026 Cüneyt İnan. The licence text is in `LICENSE`: beside this file in the zip, at the
root of the repository on GitHub.
