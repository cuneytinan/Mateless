# Tests mateless.ex on ../positions.tsv, ../games.tsv and ../perft.tsv:
#   elixir -r mateless.ex test.exs [the folder of the three files]
defmodule Test do
  # One answer against the file's: what is wrong, if anything is.
  def check(fen, what, expected, got) do
    if expected == got, do: [], else: ["wrong: #{fen}: #{what}: expected #{expected}, got #{got}"]
  end

  # The lines of a file that are not comments, cut at their tabs.
  def lines(folder, name) do
    for line <- File.stream!(Path.join(folder, name)),
        line = String.trim_trailing(line, "\n"),
        line != "" and not String.starts_with?(line, "#"),
        do: String.split(line, "\t")
  end

  # What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
  def read_as(p) do
    rooks =
      for {sq, i} <- Enum.with_index(Mateless.rooks(p)), sq != nil, into: "" do
        <<rem(sq, 8) + if(i < 2, do: ?A, else: ?a)>>
      end

    ep =
      case Mateless.en_passant(p) do
        nil -> "-"
        sq -> "#{<<rem(sq, 8) + ?a>>}#{div(sq, 8) + 1}"
      end

    "#{if rooks == "", do: "-", else: rooks} #{ep} #{Mateless.halfmove(p)}"
  end

  def proof_as({proven, reason, moves}) do
    if proven == reason not in ["mate", "horizon", "budget"],
      do: "#{reason} #{moves}",
      else: "proven and reason disagree"
  end

  # Plays the move the file writes as e2e4 or e7e8q.
  def play(g, <<f1, r1, f2, r2, promotion::binary>>) do
    piece = if promotion != "", do: :binary.first(promotion)
    Mateless.play(g, f1 - ?a + 8 * (r1 - ?1), f2 - ?a + 8 * (r2 - ?1), piece)
  end

  def position([fen, mode, read | proofs]) do
@FULL@    # "loose 150": asked under the 75-move rule
    [mode | plies] = String.split(mode)
    move_rule = plies |> Enum.map(&String.to_integer/1) |> Enum.sum()
@END@
    case Mateless.read_fen(fen, mode == "strict") do
      {:error, reason} ->
        check(fen, "read", read, reason)

      {:ok, p} ->
        answers =
          for {side, expected} <- Enum.zip(["White", "Black"], proofs) do
            {proof, _} = Mateless.cannot_be_mated(Mateless.new_search(), p, side == "White"@RULE@)
            check(fen, side, expected, proof_as(proof))
          end

        check(fen, "read", read, read_as(p)) ++ Enum.concat(answers)
    end
  end

  def game([fen, rules, moves, reps, claims, result, white_down, black_down, flag, resigns]) do
    {:ok, p} = Mateless.read_fen(fen)

    start =
      Mateless.new_game(p,
        fifty_moves: String.starts_with?(rules, "50"),
        threefold: String.ends_with?(rules, "3")
      )

    games =
      Enum.scan([nil | String.split(moves, [" ", "-"], trim: true)], start, fn
        nil, g ->
          g

        m, g ->
          {:ok, g} = play(g, m)
          g
      end)

    last = List.last(games)
    ended = Mateless.result(last) != "ongoing"

    after_end =
      ended and Enum.any?(Mateless.legal_moves(Mateless.position_of(last)), &(Mateless.play(last, rem(&1, 64), rem(div(&1, 64), 64)) != :error))

    check(fen, "a1a1", :error, play(start, "a1a1")) ++
      check(fen, "a move after the end was played", false, after_end) ++
      check(fen, "repetitions", reps, Enum.map_join(games, &Mateless.repetitions/1)) ++
      check(
        fen,
        "claims",
        claims,
        Enum.map_join(games, &if(Mateless.can_claim?(&1), do: 1, else: 0))
      ) ++
      check(fen, "result", result, Mateless.result(last)) ++
      check(fen, "White down at", white_down, "#{Mateless.down_at(last, true)}") ++
      check(fen, "Black down at", black_down, "#{Mateless.down_at(last, false)}") ++
      check(fen, "White's flag falls", flag, Mateless.verdict(last, true)) ++
      check(fen, "Black resigns", resigns, Mateless.verdict(last, false, true))
  end

  def perft([fen, depth, count]) do
    {:ok, p} = Mateless.read_fen(fen, false)
    check(fen, "perft", count, "#{Mateless.perft(p, String.to_integer(depth))}")
  end
end

folder = List.first(System.argv()) || ".."
positions = Test.lines(folder, "positions.tsv")
games = Test.lines(folder, "games.tsv")
perfts = Test.lines(folder, "perft.tsv")

wrong =
  Enum.flat_map(positions, &Test.position/1) ++
    Enum.flat_map(games, &Test.game/1) ++ Enum.flat_map(perfts, &Test.perft/1)

wrong |> Enum.take(10) |> Enum.each(&IO.puts/1)

IO.puts(
  "elixir: #{length(positions)} positions, #{length(games)} games, #{length(perfts)} perfts, #{length(wrong)} wrong"
)

if wrong != [], do: System.halt(1)
