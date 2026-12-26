# Tests arbiter.ex on ../positions.tsv, ../games.tsv and ../perft.tsv:
#   elixir -r lock.ex -r clock.ex -r arbiter.ex test.exs [the folder of the three files]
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
      for {sq, i} <- Enum.with_index(p.rooks), sq != nil, into: "" do
        <<rem(sq, 8) + if(i < 2, do: ?A, else: ?a)>>
      end

    ep =
      if p.en_passant,
        do: "#{<<rem(p.en_passant, 8) + ?a>>}#{div(p.en_passant, 8) + 1}",
        else: "-"

    "#{if rooks == "", do: "-", else: rooks} #{ep} #{p.halfmove}"
  end

  def proof_as({proven, reason, nodes}) do
    if proven == reason not in [:mate, :horizon, :budget],
      do: "#{reason} #{nodes}",
      else: "proven and reason disagree"
  end

  def read_move(<<f1, r1, f2, r2, promotion::binary>>) do
    piece = if promotion != "", do: :binary.first(promotion)
    {f1 - ?a + 8 * (r1 - ?1), f2 - ?a + 8 * (r2 - ?1), piece}
  end

  def position([fen, mode, read | proofs]) do
    # "loose 150": asked under the 75-move rule
    [mode | plies] = String.split(mode)
    move_rule = plies |> Enum.map(&String.to_integer/1) |> Enum.sum()

    case Arbiter.read_fen(fen, strict: mode == "strict") do
      {:error, reason} ->
        check(fen, "read", read, reason)

      {:ok, p} ->
        answers =
          for {side, expected} <- Enum.zip(["White", "Black"], proofs) do
            check(
              fen,
              side,
              expected,
              proof_as(Arbiter.cannot_be_mated(p, side == "White", move_rule: move_rule))
            )
          end

        check(fen, "read", read, read_as(p)) ++ Enum.concat(answers)
    end
  end

  def game([fen, rules, moves, reps, claims, result, white_down, black_down, flag, resigns]) do
    {:ok, p} = Arbiter.read_fen(fen)

    start =
      Arbiter.new_game(p,
        fifty_moves: String.starts_with?(rules, "50"),
        threefold: String.ends_with?(rules, "3")
      )

    games =
      Enum.scan([nil | String.split(moves, [" ", "-"], trim: true)], start, fn
        nil, g ->
          g

        m, g ->
          {:ok, g} = Arbiter.play(g, read_move(m))
          g
      end)

    last = List.last(games)
    ended = last.result != "ongoing"

    after_end =
      ended and Enum.any?(Arbiter.legal_moves(last.position), &(Arbiter.play(last, &1) != :error))

    check(fen, "a1a1", :error, Arbiter.play(start, {0, 0, nil})) ++
      check(fen, "a move after the end was played", false, after_end) ++
      check(fen, "repetitions", reps, Enum.map_join(games, & &1.repetitions)) ++
      check(
        fen,
        "claims",
        claims,
        Enum.map_join(games, &if(Arbiter.can_claim?(&1), do: 1, else: 0))
      ) ++
      check(fen, "result", result, last.result) ++
      check(fen, "White down at", white_down, "#{last.white_down_at || -1}") ++
      check(fen, "Black down at", black_down, "#{last.black_down_at || -1}") ++
      check(fen, "White's flag falls", flag, Arbiter.verdict(last, true)) ++
      check(fen, "Black resigns", resigns, Arbiter.verdict(last, false, resigns: true))
  end

  def perft([fen, depth, count]) do
    {:ok, p} = Arbiter.read_fen(fen, strict: false)
    check(fen, "perft", count, "#{Arbiter.perft(p, String.to_integer(depth))}")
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
