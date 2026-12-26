# Tests lock.ex on ../positions.tsv: elixir -r lock.ex test.exs [positions.tsv]
path = List.first(System.argv()) || "../positions.tsv"
bit = fn b -> if b, do: "1", else: "0" end

results =
  for line <- File.stream!(path), not String.starts_with?(line, "#"), String.trim(line) != "" do
    [fen, white, black] = line |> String.trim_trailing() |> String.split("\t")
    p = Lock.from_fen(fen)
    w = bit.(Lock.cannot_be_mated?(p, true))
    b = bit.(Lock.cannot_be_mated?(p, false))
    {{w, b} == {white, black}, "wrong: #{fen} expected #{white} #{black} got #{w} #{b}"}
  end

wrong = for {false, message} <- results, do: message
wrong |> Enum.take(10) |> Enum.each(&IO.puts/1)
IO.puts("elixir: #{length(results)} positions, #{length(wrong)} wrong")
System.halt(if wrong == [], do: 0, else: 1)
