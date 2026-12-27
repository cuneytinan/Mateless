# Tests mateless.cr on ../positions.tsv, ../games.tsv and ../perft.tsv:
#   crystal run --release test.cr -- [the folder of the three files]
require "./mateless"

FOLDER = ARGV[0]? || ".."
SEARCH = Mateless.new_search

class Tally
  class_property wrong = 0
end

# One answer against the file's.
def check(fen, what, expected, got)
  return if expected == got.to_s
  Tally.wrong += 1
  puts "wrong: #{fen}: #{what}: expected #{expected}, got #{got}" if Tally.wrong <= 10
end

# The lines of a file that are not comments, cut at their tabs.
def lines(name)
  File.read_lines("#{FOLDER}/#{name}").reject { |line| line.empty? || line.starts_with?('#') }.map(&.split('\t'))
end

# What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
def read_as(p : Mateless::Position)
  rooks = (0..3).select { |i| p.castling.bit(i) == 1 }.join { |i| (i < 2 ? "ABCDEFGH" : "abcdefgh")[p.castling_rook[i] % 8] }
  ep = p.en_passant == Mateless::NO_SQUARE ? "-" : "#{"abcdefgh"[p.en_passant % 8]}#{p.en_passant // 8 + 1}"
  "#{rooks.empty? ? "-" : rooks} #{ep} #{p.halfmove}"
end

def proof_as(proof : Mateless::Proof)
  return "proven and reason disagree" if proof.proven != (proof.reason <= Mateless::RULES)
  "#{Mateless::REASON_NAMES[proof.reason]} #{proof.moves}"
end

# Plays the move the file writes as e2e4 or e7e8q.
def play(g, m : String)
  square = ->(i : Int32) { (m[i] - 'a') + 8 * (m[i + 1] - '1') }
  kinds = {'q' => Mateless::QUEEN, 'r' => Mateless::ROOK, 'b' => Mateless::BISHOP, 'n' => Mateless::KNIGHT}
  Mateless.game_play(g, square.call(0), square.call(2), m[4]? ? kinds[m[4]] : 0)
end

positions = lines("positions.tsv")
positions.each do |f|
  begin
    p = Mateless.read_fen(f[0], strict: f[1].starts_with?("strict"))
  rescue refused : Mateless::FenError
    check(f[0], "read", f[2], refused.message)
    next
  end
  check(f[0], "read", f[2], read_as(p))
@FULL@  move_rule = f[1].split[1]?.try(&.to_i) || 0 # "loose 150": asked under the 75-move rule
@END@  check(f[0], "White", f[3]?, proof_as(Mateless.cannot_be_mated(SEARCH, p, true@RULE@)))
  check(f[0], "Black", f[4]?, proof_as(Mateless.cannot_be_mated(SEARCH, p, false@RULE@)))
end

games = lines("games.tsv")
games.each do |f|
  fen, rules, moves = f
  g = Mateless.new_game(Mateless.read_fen(fen), fifty_moves: rules.starts_with?("50"), threefold: rules.ends_with?('3'))
  check(fen, "a1a1", "refused", "played") if Mateless.game_play(g, 0, 0, 0)
  reps, claims = g.repetitions.to_s, Mateless.game_can_claim(g) ? "1" : "0"
  moves.delete('-').split.each do |m|
    check(fen, "move", m, "not legal") unless play(g, m)
    reps += g.repetitions.to_s
    claims += Mateless.game_can_claim(g) ? "1" : "0"
  end
  list = Pointer(Int32).malloc(Mateless::MAX_MOVES)
  if g.result != Mateless::ONGOING && Mateless.legal_moves(g.position, list) > 0 &&
     Mateless.game_play(g, list[0] & 63, list[0] >> 6 & 63, 0)
    check(fen, "a move after the end", "refused", "played")
  end
  check(fen, "repetitions", f[3], reps)
  check(fen, "claims", f[4], claims)
  check(fen, "result", f[5], Mateless::RESULT_NAMES[g.result])
  check(fen, "White down at", f[6], g.white_down_at)
  check(fen, "Black down at", f[7], g.black_down_at)
  check(fen, "White's flag falls", f[8], Mateless::RESULT_NAMES[Mateless.game_verdict(g, true, false)])
  check(fen, "Black resigns", f[9], Mateless::RESULT_NAMES[Mateless.game_verdict(g, false, true)])
end

perfts = lines("perft.tsv")
perfts.each { |f| check(f[0], "perft", f[2], Mateless.perft(Mateless.read_fen(f[0], strict: false), f[1].to_i)) }

puts "crystal: #{positions.size} positions, #{games.size} games, #{perfts.size} perfts, #{Tally.wrong} wrong"
exit(Tally.wrong > 0 ? 1 : 0)
