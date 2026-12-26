# Tests arbiter.cr on ../positions.tsv, ../games.tsv and ../perft.tsv:
#   crystal run --release test.cr -- [the folder of the three files]
require "./arbiter"

FOLDER = ARGV[0]? || ".."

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
def read_as(p : Arbiter::Position)
  rooks = p.rooks.to_a.map_with_index { |sq, i| sq ? (i < 2 ? "ABCDEFGH" : "abcdefgh")[sq % 8].to_s : "" }.join
  ep = p.en_passant.try { |sq| "#{"abcdefgh"[sq % 8]}#{sq // 8 + 1}" } || "-"
  "#{rooks.empty? ? "-" : rooks} #{ep} #{p.halfmove}"
end

def proof_as(proof : Arbiter::Proof)
  return "proven and reason disagree" if proof.proven != (proof.reason <= Arbiter::Reason::Rules)
  "#{proof.reason.to_s.downcase} #{proof.nodes}"
end

def read_move(m : String)
  square = ->(i : Int32) { (m[i] - 'a') + 8 * (m[i + 1] - '1') }
  Arbiter::Move.new(square.call(0), square.call(2), m[4]?)
end

positions = lines("positions.tsv")
positions.each do |f|
  begin
    p = Arbiter.read_fen(f[0], strict: f[1].starts_with?("strict"))
  rescue refused : Arbiter::Refused
    check(f[0], "read", f[2], refused.message)
    next
  end
  check(f[0], "read", f[2], read_as(p))
  move_rule = f[1].split[1]?.try(&.to_i) || 0 # "loose 150": asked under the 75-move rule
  check(f[0], "White", f[3]?, proof_as(Arbiter.cannot_be_mated(p, true, move_rule)))
  check(f[0], "Black", f[4]?, proof_as(Arbiter.cannot_be_mated(p, false, move_rule)))
end

games = lines("games.tsv")
games.each do |f|
  fen, rules, moves = f
  g = Arbiter::Game.new(Arbiter.read_fen(fen), fifty_moves: rules.starts_with?("50"), threefold: rules.ends_with?('3'))
  check(fen, "a1a1", "refused", "played") if g.play(Arbiter::Move.new(0, 0))
  reps, claims = g.repetitions.to_s, g.can_claim? ? "1" : "0"
  moves.delete('-').split.each do |m|
    check(fen, "move", m, "not legal") unless g.play(read_move(m))
    reps += g.repetitions.to_s
    claims += g.can_claim? ? "1" : "0"
  end
  if g.result != "ongoing" && Arbiter.legal_moves(g.position).any? { |m| g.play(m) }
    check(fen, "a move after the end", "refused", "played")
  end
  check(fen, "repetitions", f[3], reps)
  check(fen, "claims", f[4], claims)
  check(fen, "result", f[5], g.result)
  check(fen, "White down at", f[6], g.white_down_at || -1)
  check(fen, "Black down at", f[7], g.black_down_at || -1)
  check(fen, "White's flag falls", f[8], g.verdict(true))
  check(fen, "Black resigns", f[9], g.verdict(false, resigns: true))
end

perfts = lines("perft.tsv")
perfts.each { |f| check(f[0], "perft", f[2], Arbiter.perft(Arbiter.read_fen(f[0], strict: false), f[1].to_i)) }

puts "crystal: #{positions.size} positions, #{games.size} games, #{perfts.size} perfts, #{Tally.wrong} wrong"
exit(Tally.wrong > 0 ? 1 : 0)
