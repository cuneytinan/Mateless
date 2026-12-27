-- Tests mateless.lua on ../positions.tsv, ../games.tsv and ../perft.tsv:
--   lua test.lua [the folder of the three files]   (Lua 5.4 or later)
local mateless = require("mateless")

local folder = arg[1] or ".."
local wrong = 0
local search = mateless.new_search()
local KINDS = {q = mateless.QUEEN, r = mateless.ROOK, b = mateless.BISHOP, n = mateless.KNIGHT}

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
  local rooks = ""
  for i = 0, 3 do
    local file = letter(p.castling_rook[i])
    if p.castling >> i & 1 ~= 0 then rooks = rooks .. (i < 2 and file:upper() or file) end
  end
  local ep = p.en_passant >= 0 and letter(p.en_passant) .. p.en_passant // 8 + 1 or "-"
  return ("%s %s %d"):format(rooks == "" and "-" or rooks, ep, p.halfmove)
end

local function proof_as(proof)
  if proof.proven ~= (proof.reason <= mateless.RULES) then return "proven and reason disagree" end
  return ("%s %d"):format(mateless.REASON_NAMES[proof.reason], proof.moves)
end

-- Plays the move the file writes as e2e4 or e7e8q.
local function play(g, m)
  local function square(i) return m:byte(i) - ("a"):byte() + 8 * (m:byte(i + 1) - ("1"):byte()) end
  return mateless.game_play(g, square(1), square(3), KINDS[m:match("^....(.)$")] or 0)
end

local positions = read_lines("positions.tsv")
for _, f in ipairs(positions) do
  local p, why = mateless.read_fen(f[1], f[2]:find("^loose") ~= nil)
  check(f[1], "read", f[3], p and read_as(p) or why)
  if p and f[5] then
@FULL@    local move_rule = tonumber(f[2]:match(" (%d+)") or 0)   -- "loose 150": asked under the 75-move rule
@END@    check(f[1], "White", f[4], proof_as(mateless.cannot_be_mated(search, p, true@RULE@)))
    check(f[1], "Black", f[5], proof_as(mateless.cannot_be_mated(search, p, false@RULE@)))
  end
end

local games = read_lines("games.tsv")
for _, f in ipairs(games) do
  local fen = f[1]
  local g = mateless.new_game(mateless.read_fen(fen), f[2]:sub(1, 2) == "50", f[2]:sub(-1) == "3")
  if mateless.game_play(g, 0, 0, 0) then check(fen, "a1a1", "refused", "played") end
  local reps, claims = tostring(g.repetitions), mateless.game_can_claim(g) and "1" or "0"
  for m in f[3]:gmatch("[a-h]%S+") do
    if not play(g, m) then check(fen, "move", m, "not legal"); break end
    reps = reps .. g.repetitions
    claims = claims .. (mateless.game_can_claim(g) and "1" or "0")
  end
  local left = {}
  if g.result ~= mateless.ONGOING and mateless.legal_moves(g.position, left) > 0 and mateless.game_play(g, left[0] & 63, left[0] >> 6 & 63, 0) then check(fen, "a move after the end", "refused", "played") end
  check(fen, "repetitions", f[4], reps)
  check(fen, "claims", f[5], claims)
  check(fen, "result", f[6], mateless.RESULT_NAMES[g.result])
  check(fen, "White down at", f[7], g.white_down_at)
  check(fen, "Black down at", f[8], g.black_down_at)
  check(fen, "White's flag falls", f[9], mateless.RESULT_NAMES[mateless.game_verdict(g, true, false)])
  check(fen, "Black resigns", f[10], mateless.RESULT_NAMES[mateless.game_verdict(g, false, true)])
end

local perfts = read_lines("perft.tsv")
for _, f in ipairs(perfts) do check(f[1], "perft", f[3], mateless.perft(mateless.read_fen(f[1], true), tonumber(f[2]))) end

print(("lua: %d positions, %d games, %d perfts, %d wrong"):format(#positions, #games, #perfts, wrong))
os.exit(wrong > 0 and 1 or 0)
