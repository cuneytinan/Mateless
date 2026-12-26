-- Tests arbiter.lua on ../positions.tsv, ../games.tsv and ../perft.tsv:
--   lua5.4 test.lua [the folder of the three files]   (or lua test.lua; Lua 5.3 or later)
local arbiter = require("arbiter")

local folder = arg[1] or ".."
local wrong = 0

-- One answer against the file's.
local function check(fen, what, expected, got)
  if expected == tostring(got) then return end
  wrong = wrong + 1
  if wrong <= 10 then print(("wrong: %s: %s: expected %s, got %s"):format(fen, what, expected, got)) end
end

-- The lines of a file that are not comments, cut at their tabs.
local function read_lines(name)
  local all = {}
  for line in io.lines(folder .. "/" .. name) do
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local fields = {}
      for field in line:gmatch("[^\t]+") do fields[#fields + 1] = field end
      all[#all + 1] = fields
    end
  end
  return all
end

local function letter(sq) return ("abcdefgh"):sub(sq % 8 + 1, sq % 8 + 1) end

-- What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
local function read_as(p)
  local r, rooks = p.rooks, ""
  if r.K then rooks = rooks .. letter(r.K):upper() end
  if r.Q then rooks = rooks .. letter(r.Q):upper() end
  if r.k then rooks = rooks .. letter(r.k) end
  if r.q then rooks = rooks .. letter(r.q) end
  local ep = p.en_passant and letter(p.en_passant) .. p.en_passant // 8 + 1 or "-"
  return ("%s %s %d"):format(rooks == "" and "-" or rooks, ep, p.halfmove)
end

local function proof_as(proof)
  local fails = proof.reason == "mate" or proof.reason == "horizon" or proof.reason == "budget"
  if proof.proven == fails then return "proven and reason disagree" end
  return ("%s %d"):format(proof.reason, proof.nodes)
end

local function read_move(m)
  local function square(i) return m:byte(i) - ("a"):byte() + 8 * (m:byte(i + 1) - ("1"):byte()) end
  return {from = square(1), to = square(3), promotion = m:match("^....(.)$")}
end

local positions = read_lines("positions.tsv")
for _, f in ipairs(positions) do
  local p, why = arbiter.read_fen(f[1], f[2]:find("^loose") ~= nil)
  check(f[1], "read", f[3], p and read_as(p) or why)
  if p and f[5] then
    local move_rule = tonumber(f[2]:match(" (%d+)"))   -- "loose 150": asked under the 75-move rule
    check(f[1], "White", f[4], proof_as(arbiter.cannot_be_mated(p, true, move_rule)))
    check(f[1], "Black", f[5], proof_as(arbiter.cannot_be_mated(p, false, move_rule)))
  end
end

local games = read_lines("games.tsv")
for _, f in ipairs(games) do
  local fen = f[1]
  local g = arbiter.new_game(arbiter.read_fen(fen), {fifty_moves = f[2]:sub(1, 2) == "50", threefold = f[2]:sub(-1) == "3"})
  if g:play({from = 0, to = 0}) then check(fen, "a1a1", "refused", "played") end
  local reps, claims = tostring(g.repetitions), g:can_claim() and "1" or "0"
  for m in f[3]:gmatch("[a-h]%S+") do
    if not g:play(read_move(m)) then check(fen, "move", m, "not legal"); break end
    reps = reps .. g.repetitions
    claims = claims .. (g:can_claim() and "1" or "0")
  end
  local left = arbiter.legal_moves(g.position)[1]
  if g.result ~= "ongoing" and left and g:play(left) then check(fen, "a move after the end", "refused", "played") end
  check(fen, "repetitions", f[4], reps)
  check(fen, "claims", f[5], claims)
  check(fen, "result", f[6], g.result)
  check(fen, "White down at", f[7], g.white_down_at or -1)
  check(fen, "Black down at", f[8], g.black_down_at or -1)
  check(fen, "White's flag falls", f[9], g:verdict(true))
  check(fen, "Black resigns", f[10], g:verdict(false, true))
end

local perfts = read_lines("perft.tsv")
for _, f in ipairs(perfts) do check(f[1], "perft", f[3], arbiter.perft(arbiter.read_fen(f[1], true), tonumber(f[2]))) end

print(("lua: %d positions, %d games, %d perfts, %d wrong"):format(#positions, #games, #perfts, wrong))
os.exit(wrong > 0 and 1 or 0)
