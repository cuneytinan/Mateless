#!/bin/sh
# Tests every version of the full arbiter whose compiler or interpreter is installed, on positions.tsv,
# games.tsv and perft.tsv:   sh test-all.sh
# Or on the 7,888 positions of perft-published.tsv, the move counts others published:   sh test-all.sh --perft
# A few names after that test only those versions:   sh test-all.sh --perft c python
# Each version is copied to a temporary folder and built there, so nothing is left behind here.
# A version whose tools are missing is skipped. Exits 1 if any version gives a wrong answer.

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
perft=""
if [ "$1" = --perft ]; then
  perft=yes; shift
  for file in positions.tsv games.tsv; do echo '# none' > "$tmp/$file"; done
else
  for file in positions.tsv games.tsv perft.tsv; do ln -s "$here/$file" "$tmp/$file"; done
fi
only=" $* "
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 CRYSTAL_CACHE_DIR="$tmp/.crystal" CARGO_TARGET_DIR="$tmp/target"

has() { command -v "$1" >/dev/null 2>&1; }
lua=$(for l in lua5.4 lua; do has $l && { echo $l; break; }; done)
passed=0 failed=0 skipped=""

# published <most> <most in the long lists>: perft-published.tsv as a perft.tsv, each position at the last depth that has
# at most so many lines of moves (random and chess960 are the long lists)
published() {
  awk -F'\t' -v most="$1" -v long="$2" '!/^#/ {
    limit = $2 == "random" || $2 == "chess960" ? long : most
    depth = 1; while (depth + 2 < NF && $(depth + 3) + 0 <= limit + 0) depth++
    print $1 "\t" depth "\t" $(depth + 2)
  }' "$here/perft-published.tsv" > "$tmp/perft.tsv"
}

# run <folder> <tool that must be installed> <commands, run inside the copied folder>
run() {
  folder=$1 tool=$2; shift 2
  if [ "$only" != "  " ]; then case "$only" in *" $folder "*) ;; *) return ;; esac; fi
  if [ -z "$tool" ] || ! has "$tool"; then skipped="$skipped $folder"; return; fi
  cp -R "$here/$folder" "$tmp/$folder"
  if [ -n "$perft" ]; then            # as deep as the language's speed allows
    case $folder in
      php|python|ruby) published 300000 2000 ;;
      elixir|lua)      published 3000000 10000 ;;
      *)               published 200000000 300000 ;;
    esac
  fi
  if (cd "$tmp/$folder" && eval "$*") > "$tmp/$folder.log" 2>&1; then
    passed=$((passed + 1)); grep ' positions, ' "$tmp/$folder.log" | tail -n 1
  else
    failed=$((failed + 1)); echo "$folder: FAILED"; tail -n 15 "$tmp/$folder.log" | sed 's/^/  /'
  fi
}

run c          cc       'cc -std=c99 -O2 -o test test.c mateless.c && ./test'
run cpp        c++      'c++ -std=c++17 -O2 -o test test.cpp && ./test'
run csharp     dotnet   'dotnet run -c Release'
run crystal    crystal  'crystal run --release test.cr'
run dart       dart     'dart run test.dart'
run elixir     elixir   'elixir -r mateless.ex test.exs'
run go         go       'go test -v'
run haskell    ghc      'ghc -O2 -outputdir build -o test Test.hs && ./test'
run java       javac    'javac Mateless.java Test.java && java Test'
run javascript node     'node test.mjs'
run kotlin     kotlinc  'kotlinc Mateless.kt Test.kt -include-runtime -d mateless.jar && java -jar mateless.jar'
run lua        "$lua"   '$lua test.lua'
run nim        nim      'nim c -d:release --hints:off --nimcache:nimcache -o:test test.nim && ./test'
run ocaml      ocamlopt 'ocamlopt -O3 -unsafe -inline 200 -o test mateless.mli mateless.ml test.ml && ./test'
run pascal     fpc      'fpc -O3 test.pas && ./test'
run php        php      'php test.php'
run python     python3  'python3 test.py'
run ruby       ruby     'ruby test.rb'
run rust       cargo    'cargo test --release -q -- --nocapture'
# (Scala 3.5 and later run a class with `scala run -M`; the older runner takes it as `scala -cp . Test`.)
run scala      scalac   'scalac -d . Mateless.scala Test.scala && if scala -cp . Test > run.log 2>&1 || ! grep -q sub-command run.log; then cat run.log; grep -q " 0 wrong" run.log; else scala run --server=false -cp . -M Test; fi'
run swift      swiftc   'swiftc -O -o test Mateless.swift Test.swift && ./test'
run typescript node     'node test.ts'
run zig        zig      'zig run -O ReleaseFast --cache-dir zig-cache test.zig'

echo "$passed passed, $failed failed${skipped:+, skipped (not installed):$skipped}"
[ "$failed" -eq 0 ]
