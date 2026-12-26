# The arbiter, alone

The arbiter of [Mateless](https://github.com/cuneytinan/Mateless), in its simplest form, in 23
languages: everything a platform needs to end its games right, in one file beside the
[lock detector](https://github.com/cuneytinan/Mateless/tree/main/lock)'s. Each version is 500 to
1,100 lines on its language's standard library only. All of them are the same algorithm, step for
step, and all give Mateless's answers on the 9,303 positions, 700 games and 306 move counts beside
this file, the number of moves the search plays included.

[Türkçe](README.tr.md) · [Try it on the site](https://cuneytinan.github.io/Mateless/)

**Which one?** If your program already has a board, moves and games, and wants only the static test,
take the lock detector alone
([`lock/`](https://github.com/cuneytinan/Mateless/tree/main/lock)). If you want the whole answer, or
have no chess library in your language, take this one. The full version's arbiter
([`arbiter-full/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter-full)) proves more,
rarely needed in play, with more code.

## What it answers

**Can this side still mate, by any series of legal moves?** FIDE asks it

- **when a flag falls or a player resigns** (Articles 6.9 and 5.1.2): when the opponent cannot mate,
  the game is drawn;
- **after every move** (Article 5.2.2): when neither side can mate, the position is dead and the
  game ends at once, drawn.

Three rungs answer it, the cheapest first:

1. **the material test**: the other side has too little material to mate at all;
2. **the lock detector**: pawns, kings and bishops form a structure that no move can open;
3. **the Domino search**: every line of legal moves ends within 3 plies, and within 10 moves played
   in all, in a stalemate or in a position that a rung above proves.

It is **sound, not complete**: what it proves is certain. What it does not prove stays open, and the
side is then taken to be able to mate, as chess servers do today.

## Calling it

Every version has the same functions, named in its language's own style:

```
position = readFen(fen)                    // refused, with the reason, when no game can reach it
legalMoves(position)                       // standard chess and Chess960
afterMove(position, move)

cannotBeMated(position, white)             // proven or not, by which rung, and the moves searched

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
*Black* can never win. Its reason is one of these:

| reason | proven | what |
|---|---|---|
| material, lock, domino | yes | the rung that proves it |
| mate | no | the search met a mate: the side can be mated |
| horizon, budget | no | the search reached its last ply, or its 10 moves: unknown |

### A game

`Game` asks for both sides after every move, and keeps what it finds: a side once proven unable to
mate stays so. After each move it looks, in this order, at checkmate and stalemate, the move rule,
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
| C | [`c/`](c/) | `cc -O2 -o test test.c arbiter.c lock.c && ./test` | GCC 13.3, Clang 18 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (needs 3.0 or later) |
| Elixir | [`elixir/`](elixir/) | `elixir -r lock.ex -r arbiter.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Lock.java Arbiter.java Test.java && java Test` | Java 21 (needs 17 or later) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Lock.kt Arbiter.kt Test.kt -include-runtime -d arbiter.jar && java -jar arbiter.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (needs 5.3 or later) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -o test lock.mli lock.ml arbiter.mli arbiter.ml test.ml && ./test` | OCaml 4.14 (needs 4.13 or later) |
| Pascal | [`pascal/`](pascal/) | `fpc -O2 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Lock.scala Arbiter.scala Test.scala && scala Test` | Scala 2.11; not compiled with 2.13 or 3 yet |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Arbiter.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 or later (it strips the types); `tsc --strict` checks them |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

The lock detector's file in each folder is the one in
[`lock/`](https://github.com/cuneytinan/Mateless/tree/main/lock), unchanged. On the web, the Dart
version needs WebAssembly, as the lock detector does; there, you can also call the JavaScript
version.

`sh test-all.sh` runs every test whose compiler is installed. Each prints
`<language>: 9303 positions, 700 games, 306 perfts, 0 wrong`.

## How it was tested

Three files, written by `tools/arbiter-tests.js` in the Mateless repository. Every answer in them is
Mateless's own engine's, `mateless.js`:

- **`positions.tsv`**: 9,303 FENs, strict and loose, and for each one either the word it is refused
  with, or what was read (castling rooks, en passant square, halfmove clock) and the proof for
  White and for Black: the rung or the reason, and the moves the search played. They come from
  Lichess games lost on time, composed problems, random games of standard chess and Chess960, and
  small changes to all of these, chosen so that every rule decides some answer.
- **`games.tsv`**: 700 games, played move by move, under each pair of rules: the repetitions of
  every position, where a draw may be claimed, the result, the ply at which each side was proven
  unable to mate, and the result of a flag and of a resignation at the end.
- **`perft.tsv`**: 306 counts of all lines of legal moves, standard chess and Chess960.

Beyond these files, every version was also run on larger sets of the same kind, with no wrong
answer: Elixir, Lua, PHP, Python and Ruby on 29,998 positions and 2,498 games, the other 18 on
237,000 positions and 21,000 games each. Each version refused or read 40,000 broken FENs (cut,
shuffled, very long, with letters of other alphabets) alike, without a crash or a hang. And the
tests were tested: 11 mistakes put into each version on purpose, one at a time, were all noticed,
and 88 of 89 in the C version (the last one changes no answer).

## What it leaves out

Mateless's engine is written for speed: bitboards, magic numbers, moves made and taken back on one
board, both sides in one search, and each static test asked only after a move that can change its
answer. This version leaves all of that out, so that it can be read and carried into other programs:
the board is 64 letters, a position is never changed, and a legal move is one after which the king
is not in check. It is slower for it: both sides of a position take the C version about 10
microseconds and the Python version about half a millisecond, and Mateless's own Rust library less
than one microsecond. Where speed counts, use Mateless itself: `mateless.js`, `mateless.wasm` or the
Rust library in `rust/`.

It is the fast version of Mateless, the one proposed to Lichess. The full version's extras (the
frozen kings and the other rules of [`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full),
the stuck mater, the second search tier, the rules counted in the proof) are in
[`arbiter-full/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter-full).

## Licence

MIT, © 2026 Cüneyt İnan. The licence text is in `LICENSE`: beside this file in the zip, at the
root of the repository on GitHub.
