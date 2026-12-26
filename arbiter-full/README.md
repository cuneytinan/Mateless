# The full arbiter, alone

The arbiter of [Mateless](https://github.com/cuneytinan/Mateless)'s full version, in its simplest
form, in 23 languages, the same ones as the fast version's
([`arbiter/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter)). Beside the full [lock
detector](https://github.com/cuneytinan/Mateless/tree/main/lock-full)'s file each has two: the
arbiter, 600 to 1,300 lines, and the clock bound, 200 to 420. They use their language's standard
library only. All of them are the same algorithm, step for step, and all give the answers of
Mateless's full version on the 4,529 positions, 250 games and 2 move counts beside this file, the
number of moves the searches play included.

[Türkçe](README.tr.md) · [The fast version](https://github.com/cuneytinan/Mateless/tree/main/arbiter) · [Try it on the site](https://cuneytinan.github.io/Mateless/)

**Which one?** The fast version is one file and three rungs, meant to run after every move of every
game: it is the one proposed to Lichess. The full one proves more, rarely needed in play, at the price
of more code and more time.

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
position = readFen(fen)                    // refused, with the reason, when no game can reach it
legalMoves(position)                       // standard chess and Chess960
afterMove(position, move)

cannotBeMated(position, white)             // proven or not, by which rung, and the moves searched
cannotBeMated(position, white, 150)        // the same under the 75-move rule (100: the 50-move rule)

game = Game(position)                      // options: the 50-move rule, threefold repetition
game.play(move)                            // false: not legal, or the game is over
game.result                                // "ongoing", or how the game ended
game.verdict(white)                        // the result if White's flag falls now
game.verdict(white, resigns)               // the result if White resigns now
game.canClaim                              // may the player to move claim a draw?
```

A square is a number: a1 = 0, b1 = 1, …, h8 = 63. A move has the square moved from, the square
moved to and the promotion. **Castling is the king's move onto its own rook** (e1h1, not e1g1), in
Chess960 and in standard chess alike.

`cannotBeMated(position, white)` asks about the side that would be mated: true for White means that
*Black* can never win. The last argument is the number of plies without a capture or a pawn move at
which the game ends by itself; without it, no rule ends it. The reason is one of these:

| reason | proven | what |
|---|---|---|
| material, lock, domino, stuck, deep, rules | yes | the rung that proves it |
| mate | no | the search met a mate: the side can be mated |
| horizon, budget | no | the last search reached its last ply, or ran out of moves: unknown |

### A game

`Game` asks for both sides after every move, under the rules it plays by, and keeps what it finds: a
side once proven unable to mate stays so. The rules can bring a flag down only in a game that ends by
itself: with the 50-move rule or threefold repetition as a claim, the players may play on, so `Game`
counts on them only when they are its options. After each move it looks, in this order, at checkmate and stalemate, the move rule,
repetition, and the dead position. By itself it ends at the 75-move rule and at fivefold repetition;
with its options, at the 50-move rule and at threefold repetition, as many servers do. The results
are:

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
| C | [`c/`](c/) | `cc -O2 -o test test.c arbiter.c clock.c lock.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (needs 3.0 or later) |
| Elixir | [`elixir/`](elixir/) | `elixir -r lock.ex -r clock.ex -r arbiter.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Lock.java Clock.java Arbiter.java Test.java && java Test` | Java 21 (needs 17 or later) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Lock.kt Clock.kt Arbiter.kt Test.kt -include-runtime -d arbiter.jar && java -jar arbiter.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (needs 5.3 or later) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -o test lock.mli lock.ml clock.mli clock.ml arbiter.mli arbiter.ml test.ml && ./test` | OCaml 4.14 (needs 4.13 or later) |
| Pascal | [`pascal/`](pascal/) | `fpc -O2 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Lock.scala Clock.scala Arbiter.scala Test.scala && scala Test` | Scala 2.11; not compiled with 2.13 or 3 yet |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Clock.swift Arbiter.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 or later (it strips the types); `tsc --strict` checks them |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

The lock detector's file in each folder is the one in
[`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full), unchanged. On the web,
the Dart version needs WebAssembly, as the lock detector does; there, you can also call the
JavaScript version.

`sh test-all.sh` runs every test whose compiler is installed. Each prints
`<language>: 4529 positions, 250 games, 2 perfts, 0 wrong`.

## How it was tested

Three files, written by `tools/arbiter-tests.js --full` in the Mateless repository. Every answer in
them is the full version's own engine's, `site/second/mateless.js`:

- **`positions.tsv`**: 4,529 FENs, strict and loose, some of them asked about under the 75-move or the
  50-move rule, and for each one either the word it is refused with, or what was read (castling rooks,
  en passant square, halfmove clock) and the proof for White and for Black: the rung or the reason, and
  the moves the searches played. They come from Lichess games lost on time, composed problems, random
  games of standard chess and Chess960, endings near the move rule, and small changes to all of these,
  chosen so that every rule decides some answer; 22 were picked by hand.
- **`games.tsv`**: 250 games, played move by move, under each pair of rules: the repetitions of
  every position, where a draw may be claimed, the result, the ply at which each side was proven
  unable to mate, and the result of a flag and of a resignation at the end.
- **`perft.tsv`**: 2 counts of all lines of legal moves, standard chess and Chess960. The moves are the
  fast version's, tested there on 306.

Beyond these files, every version was also run on larger sets of the same kind, with no wrong
answer: Elixir, Lua, Python and Ruby on 37,000 positions, the other 19 on 255,000 and more, 6,000 to
110,000 of them near the move rule, and all of them on 750 more games. Each version refused or read
40,000 broken FENs (cut, shuffled, very long, with letters of other alphabets) alike, without a crash
or a hang. And the tests were tested: 10 mistakes put into each version on purpose, one at a time,
were all noticed, and 61 of 66 in the C version's new parts (the other five change no answer, or only
answers that these files do not hold).

## What it leaves out

Mateless's engine is written for speed: bitboards, magic numbers, moves made and taken back on one
board, both sides in one search. This version leaves all of that out, so that it can be read and
carried into other programs: the board is 64 letters, a position is never changed, and a legal move
is one after which the king is not in check. It is slower for it: both sides of a position take the
C version about 40 microseconds on average and the Python version about 1.5 milliseconds. Near the
move rule the search of rung 6 takes longer: in C half a millisecond on average, and 0.7 seconds at
worst, when both sides use up their 200,000 moves. For that, the C version's clock file does more than
the others': it keeps the cheapest way to cover each set of squares, and refuses early a net that
cannot close. The answers are the same, but the others are much slower there: that worst position
takes 9 seconds in Rust, 25 in JavaScript and 4 minutes in Python.

Where speed counts, use Mateless itself: the full version in JavaScript, WebAssembly and Rust is in
[`site/second/`](https://github.com/cuneytinan/Mateless/tree/main/site/second), and the site's
Engine tab makes a package of it.

The third tier of the site's arbiter (150 plies and 5,000,000 moves, for analysis after the game) is
not here, as it is not in the engine.

## Licence

MIT, © 2026 Cüneyt İnan. The licence text is in `LICENSE`: beside this file in the zip, at the
root of the repository on GitHub.
