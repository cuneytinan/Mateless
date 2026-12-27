# The lock detector, alone

The lock detector of [Mateless](https://github.com/cuneytinan/Mateless), in 23 languages, written for
speed: C answers for both sides in about 50 nanoseconds. Each version is one file of 270 to 590 lines on
its language's standard library. All of them are the same algorithm, step for step, and all give
Mateless's answers on the 36,299 positions of `positions.tsv`.

[Türkçe](README.tr.md) · [How it works, with pictures](https://cuneytinan.github.io/Mateless/#how)

## What it answers

**Can this side never be mated?** Yes, when the pawns, the kings and the bishops form a structure
that no series of legal moves can open. That is the question FIDE asks:

- **when a flag falls** (Article 6.9). Ask it for the player whose time ran out. If the answer is
  yes, the opponent cannot mate, and the game is drawn;
- **after every move** (Article 5.2.2). If neither side can ever be mated, the position is dead
  and the game ends at once, drawn. A lock appears only after a capture or a pawn move, at once or
  one move later, so ask it for both sides when the halfmove clock is 0 or 1.

It reads bitboards only. It generates no move and searches nothing. A knight, rook or queen on
the board fails it at once, and so do two bishops of one side on squares of one colour or a
possible en passant capture. It is **sound, not complete**: a structure it passes can never be
opened, but a position it fails may still be dead. Mateless's
[full ladder](https://github.com/cuneytinan/Mateless#the-ladder) adds a short search behind it; the
whole of it, with the board, the moves and a game, is in
[`arbiter/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter), in the same languages.

## Calling it

```
pieces = fromFen(fen)              // or fill Pieces from your own bitboards
cannotBeMated(pieces, white)       // true: White (false: Black) can never be mated
neverMated(pieces)                 // both sides, in the time of one: 1 White, 2 Black, 3 both (a dead
                                   // position), 0 neither
```

`Pieces` holds eight fields:

| field | what |
|---|---|
| white pawns, black pawns | the pawns of each side |
| white king, black king | each king's square, as a set of one square |
| white bishops, black bishops | the bishops of each side |
| others | the knights, rooks and queens of both sides |
| en passant | true when the side to move can capture en passant |

A set of squares is a 64-bit integer, with a1 = 0, b1 = 1, …, h8 = 63: the layout of most chess
programs. `fromFen` counts the en passant square only when a pawn of the side to move stands
ready to take onto it. It does not ask whether that capture would be legal. When your program
knows that, pass it.

JavaScript and TypeScript count fast in 32 bits, not in 64, so there each set is two numbers,
`whitePawnsLo` (a1 to h4) and `whitePawnsHi` (a5 to h8). Elixir makes its pieces with
`Lock.new(white_king: …, black_king: …)`, a field left out being empty.

The answers hold for positions a game can reach. On any other board every language still returns,
with the same answer: false when a king is missing or the two stand side by side.

## The languages

| language | folder | test, from inside the folder | tested with |
|---|---|---|---|
| C | [`c/`](c/) | `cc -O2 -o test test.c lock.c && ./test` | GCC 13.3 |
| C++ | [`cpp/`](cpp/) | `c++ -std=c++17 -O2 -o test test.cpp && ./test` | GCC 13.3, Clang 18 |
| C# | [`csharp/`](csharp/) | `dotnet run -c Release -- ../positions.tsv` | .NET 8 |
| Crystal | [`crystal/`](crystal/) | `crystal run --release test.cr -- ../positions.tsv` | Crystal 1.11 |
| Dart | [`dart/`](dart/) | `dart run test.dart` | Dart 3.14 (needs 3.0 or later) |
| Elixir | [`elixir/`](elixir/) | `elixir -r lock.ex test.exs` | Elixir 1.14 |
| Go | [`go/`](go/) | `go test -v` | Go 1.27 |
| Haskell | [`haskell/`](haskell/) | `ghc -O2 -outputdir build -o test Test.hs && ./test` | GHC 9.4 |
| Java | [`java/`](java/) | `javac Lock.java Test.java && java Test` | Java 21 (needs 17 or later) |
| JavaScript | [`javascript/`](javascript/) | `node test.mjs` | Node 22 |
| Kotlin | [`kotlin/`](kotlin/) | `kotlinc Lock.kt Test.kt -include-runtime -d lock.jar && java -jar lock.jar` | Kotlin 1.3 |
| Lua | [`lua/`](lua/) | `lua test.lua` | Lua 5.4 (needs 5.4 or later) |
| Nim | [`nim/`](nim/) | `nim c -d:release --hints:off -r test.nim` | Nim 1.6 |
| OCaml | [`ocaml/`](ocaml/) | `ocamlopt -O3 -unsafe -inline 200 -o test lock.mli lock.ml test.ml && ./test` | OCaml 4.14 |
| Pascal | [`pascal/`](pascal/) | `fpc -O3 test.pas && ./test` | Free Pascal 3.2 |
| PHP | [`php/`](php/) | `php test.php` | PHP 8.3 |
| Python | [`python/`](python/) | `python3 test.py` | Python 3.13 |
| Ruby | [`ruby/`](ruby/) | `ruby test.rb` | Ruby 3.3 (needs 3.0 or later) |
| Rust | [`rust/`](rust/) | `cargo test --release -- --nocapture` | Rust 1.100 |
| Scala | [`scala/`](scala/) | `scalac Lock.scala Test.scala && scala Test` | Scala 2.11; written for 2.12, 2.13 and 3 too, but not compiled with 3 yet |
| Swift | [`swift/`](swift/) | `swiftc -O -o test Lock.swift Test.swift && ./test` | Swift 6.1 |
| TypeScript | [`typescript/`](typescript/) | `node test.ts` | Node 22.18 or later (it strips the types); `tsc --strict` checks them |
| Zig | [`zig/`](zig/) | `zig run -O ReleaseFast test.zig` | Zig 0.17 |

On the web, the Dart version works compiled to WebAssembly. Dart compiled to JavaScript has no 64-bit
integers and refuses to build it; there, call the JavaScript version.

`sh test-all.sh` runs every test whose compiler is installed. Each test answers both sides for
every position and prints `<language>: 36299 positions, 0 wrong`.

## How it was tested

`positions.tsv` has one position per line: the FEN, then 1 if White can never be mated or 0,
then the same for Black. The positions are:

- locks from Lichess games and their mirror images;
- the same locks changed in small ways that open some structures and not others: a pawn
  pushed, a king moved, a bishop added, an en passant right made;
- closed structures built at random;
- random positions of kings, pawns and bishops;
- four positions, and their mirror images, that catch a change in the detector that all the others
  let through. We looked for such changes one by one: 535 in the C version.

Every one is labelled by Mateless's engine, `mateless.js`. Together they make every gate and
every leak decide the answer many times. The file is written by
`tools/lock-positions.js` in the Mateless repository.

## The algorithm in a paragraph

Each king's reach (every square it may ever stand on) is grown from its square. It never grows
onto a square that a pawn which can never move attacks. The pawns that can never move are those
blocked by a wall, and a wall is a pawn the other side can never take. The squares where a side
may take a pawn grow from its king's reach, and so on, until nothing changes. The structure
leaks if any of these holds:

- a pawn can promote or capture;
- a bishop can reach a pawn's path;
- the king asked about can reach a square the other side attacks, where it has no sure flight.

Mateless's full version also tries each king frozen on its square, as a wall for both sides, and has
eight more rules; they are not here. Its detector alone, in the same languages, is in
[`lock-full/`](https://github.com/cuneytinan/Mateless/tree/main/lock-full). The
[How it works tab](https://cuneytinan.github.io/Mateless/#how) explains each step, with boards,
and the [Lock detector tab](https://cuneytinan.github.io/Mateless/#explore) lets you step through
any position.

## Why it is fast

- **Sets, not squares.** All the pawns of a side, or every square a king may reach, are one 64-bit
  number, and one operation moves them all. A pawn's whole path is three shifts, not a loop.
- **Two at a time.** Both kings' reaches grow in one loop, and so do both sides' bishops, two steps a
  round: a processor works on the two at once.
- **Little is asked twice.** Everything but the last question, whether a king can be caught, is the same
  for both sides, so `neverMated` costs little more than one side. What decides most often is asked first.

The average time to read a position of `positions.tsv` from its FEN and answer for both sides, on one core
of a 2-vCPU cloud machine, the test's own work (reading the lines, comparing the answers) included.
Starting the program is not counted:

| language | µs |
|---|---|
| Zig | 0.24 |
| C | 0.24 |
| C++ | 0.26 |
| Go | 0.31 |
| Rust | 0.36 |
| OCaml | 0.51 |
| Crystal | 0.56 |
| Pascal | 0.71 |
| Nim | 0.77 |
| Scala | 0.88 |
| C# | 0.92 |
| Dart | 1.17 |
| TypeScript | 1.17 |
| JavaScript | 1.18 |
| Kotlin | 1.22 |
| Java | 1.29 |
| Swift | 3.4 |
| Haskell | 3.7 |
| PHP | 6.5 |
| Elixir | 8.2 |
| Lua | 10.7 |
| Python | 25 |
| Ruby | 45 |

All 23 files are written from one source by one program, `tools/arbiter/` in the Mateless repository, so
the steps are the same in each. To change something, change the source there and run
`python3 tools/arbiter/build.py`. The same source gives the detector inside
[`arbiter/`](https://github.com/cuneytinan/Mateless/tree/main/arbiter) and inside Mateless's own engines:
`src/lock-core.js` and `rust/src/lock_core.rs`. For Lichess there is a version on scalachess's own types,
[`Lock.scala`](https://github.com/cuneytinan/scalachess/blob/dead-position-lock/core/src/main/scala/mateless/Lock.scala).

## Licence

MIT, © 2026 Cüneyt İnan. The licence text is in `LICENSE`: beside this file in the zip, at the
root of the repository on GitHub.
