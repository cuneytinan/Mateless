# Tests arbiter.rb on ../positions.tsv, ../games.tsv and ../perft.tsv: ruby -w test.rb [the folder of the three files]
require_relative 'arbiter'

FOLDER = ARGV[0] || File.expand_path('..', __dir__)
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
  rooks = p.rooks.each_with_index.map { |sq, i| sq ? (i < 2 ? 'ABCDEFGH' : 'abcdefgh')[sq % 8] : '' }.join
  ep = p.en_passant ? "#{'abcdefgh'[p.en_passant % 8]}#{p.en_passant / 8 + 1}" : '-'
  "#{rooks.empty? ? '-' : rooks} #{ep} #{p.halfmove}"
end

def proof_as(proof)
  return 'proven and reason disagree' if proof.proven == %i[mate horizon budget].include?(proof.reason)

  "#{proof.reason} #{proof.nodes}"
end

def read_move(m)
  from, to = [m[0, 2], m[2, 2]].map { |name| 'abcdefgh'.index(name[0]) + 8 * (name[1].to_i - 1) }
  Arbiter::Move.new(from, to, m[4])
end

positions = lines('positions.tsv')
positions.each do |fen, mode, read, white, black|
  p = Arbiter.read_fen(fen, strict: mode.start_with?('strict'))
  check(fen, 'read', read, read_as(p))
  move_rule = mode.split[1].to_i # 'loose 150': asked under the 75-move rule
  check(fen, 'White', white, proof_as(Arbiter.cannot_be_mated(p, true, move_rule: move_rule)))
  check(fen, 'Black', black, proof_as(Arbiter.cannot_be_mated(p, false, move_rule: move_rule)))
rescue ArgumentError => e
  check(fen, 'read', read, e.message)
end

games = lines('games.tsv')
games.each do |fen, rules, moves, reps, claims, result, white_down, black_down, on_time, resigned|
  g = Arbiter::Game.new(Arbiter.read_fen(fen), fifty_moves: rules.start_with?('50'), threefold: rules.end_with?('3'))
  check(fen, 'a1a1', 'refused', 'played') if g.play(Arbiter::Move.new(0, 0))
  got_reps = g.repetitions.to_s
  got_claims = g.can_claim? ? '1' : '0'
  moves.delete('-').split.each do |m|
    check(fen, 'move', m, 'not legal') unless g.play(read_move(m))
    got_reps += g.repetitions.to_s
    got_claims += g.can_claim? ? '1' : '0'
  end
  if g.result != 'ongoing' && Arbiter.legal_moves(g.position).any? { |m| g.play(m) }
    check(fen, 'a move after the end', 'refused', 'played')
  end
  check(fen, 'repetitions', reps, got_reps)
  check(fen, 'claims', claims, got_claims)
  check(fen, 'result', result, g.result)
  check(fen, 'White down at', white_down, g.white_down_at || -1)
  check(fen, 'Black down at', black_down, g.black_down_at || -1)
  check(fen, "White's flag falls", on_time, g.verdict(true))
  check(fen, 'Black resigns', resigned, g.verdict(false, resigns: true))
end

perfts = lines('perft.tsv')
perfts.each { |fen, depth, count| check(fen, 'perft', count, Arbiter.perft(Arbiter.read_fen(fen, strict: false), depth.to_i)) }

puts "ruby: #{positions.size} positions, #{games.size} games, #{perfts.size} perfts, #{$wrong} wrong"
exit($wrong.zero? ? 0 : 1)
