# Tests mateless.rb on ../positions.tsv, ../games.tsv and ../perft.tsv: ruby -w test.rb [the folder of the three files]
require_relative 'mateless'

FOLDER = ARGV[0] || File.expand_path('..', __dir__)
SEARCH = Mateless::Search.new
KINDS = { nil => 0, 'q' => Mateless::QUEEN, 'r' => Mateless::ROOK, 'b' => Mateless::BISHOP, 'n' => Mateless::KNIGHT }.freeze
$wrong = 0

# One answer against the file's.
def check(fen, what, expected, got)
  return if expected == got.to_s

  $wrong += 1
  puts "wrong: #{fen}: #{what}: expected #{expected}, got #{got}" if $wrong <= 10
end

# The lines of a file that are not comments, cut at their tabs.
def lines(name)
  text = File.readlines(File.join(FOLDER, name), chomp: true, encoding: 'UTF-8')
  text.reject { |line| line.empty? || line.start_with?('#') }.map { |line| line.split("\t", -1) }
end

# What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
def read_as(p)
  rooks = (0..3).select { |i| p.castling[i] == 1 }.map { |i| (i < 2 ? 'ABCDEFGH' : 'abcdefgh')[p.castling_rook[i] % 8] }.join
  ep = p.en_passant >= 0 ? "#{'abcdefgh'[p.en_passant % 8]}#{p.en_passant / 8 + 1}" : '-'
  "#{rooks.empty? ? '-' : rooks} #{ep} #{p.halfmove}"
end

def proof_as(proof)
  return 'proven and reason disagree' if proof.proven != (proof.reason <= Mateless::RULES)

  "#{Mateless::REASON_NAMES[proof.reason]} #{proof.moves}"
end

# Plays the move the file writes as e2e4 or e7e8q.
def play(g, m)
  from, to = [m[0, 2], m[2, 2]].map { |name| 'abcdefgh'.index(name[0]) + 8 * (name[1].to_i - 1) }
  Mateless.game_play(g, from, to, KINDS[m[4]])
end

positions = lines('positions.tsv')
positions.each do |fen, mode, read, white, black|
  p = Mateless.read_fen(fen, strict: mode.start_with?('strict'))
  check(fen, 'read', read, read_as(p))
@FULL@  move_rule = mode.split[1].to_i # 'loose 150': asked under the 75-move rule
@END@  check(fen, 'White', white, proof_as(Mateless.cannot_be_mated(SEARCH, p, true@RULE@)))
  check(fen, 'Black', black, proof_as(Mateless.cannot_be_mated(SEARCH, p, false@RULE@)))
rescue ArgumentError => e
  check(fen, 'read', read, e.message)
end

games = lines('games.tsv')
games.each do |fen, rules, moves, reps, claims, result, white_down, black_down, on_time, resigned|
  g = Mateless.new_game(Mateless.read_fen(fen), fifty_moves: rules.start_with?('50'), threefold: rules.end_with?('3'))
  check(fen, 'a1a1', 'refused', 'played') if Mateless.game_play(g, 0, 0, 0)
  got_reps = g.repetitions.to_s
  got_claims = Mateless.game_can_claim(g) ? '1' : '0'
  moves.delete('-').split.each do |m|
    check(fen, 'move', m, 'not legal') unless play(g, m)
    got_reps += g.repetitions.to_s
    got_claims += Mateless.game_can_claim(g) ? '1' : '0'
  end
  left = Array.new(Mateless::MAX_MOVES, 0)
  if g.result != Mateless::ONGOING && Mateless.legal_moves(g.position, left) > 0 &&
     Mateless.game_play(g, left[0] & 63, left[0] >> 6 & 63, 0)
    check(fen, 'a move after the end', 'refused', 'played')
  end
  check(fen, 'repetitions', reps, got_reps)
  check(fen, 'claims', claims, got_claims)
  check(fen, 'result', result, Mateless::RESULT_NAMES[g.result])
  check(fen, 'White down at', white_down, g.white_down_at)
  check(fen, 'Black down at', black_down, g.black_down_at)
  check(fen, "White's flag falls", on_time, Mateless::RESULT_NAMES[Mateless.game_verdict(g, true, false)])
  check(fen, 'Black resigns', resigned, Mateless::RESULT_NAMES[Mateless.game_verdict(g, false, true)])
end

perfts = lines('perft.tsv')
perfts.each { |fen, depth, count| check(fen, 'perft', count, Mateless.perft(Mateless.read_fen(fen, strict: false), depth.to_i)) }

puts "ruby: #{positions.size} positions, #{games.size} games, #{perfts.size} perfts, #{$wrong} wrong"
exit($wrong.zero? ? 0 : 1)
