-- Mateless's clock bound, in its simplest form.
--
-- Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
-- Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
-- how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
-- first, and the search (arbiter.lua) need not look at that position's moves.
--
-- The answer is a lower bound: it never says "too late" of something that can come in time. Every
-- man but a pawn moves as if only the pawns were on the board, and the king asked about helps:
--
--   a mate       on some square the king can walk to, one man checks it and the men of the other side
--                together cover every flight the pawns leave open, or a man of its own stands
--                there. Each of them walks to the square it covers its share from.
--   a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
--   a pawn move  at once, or once the man in front of the pawn has stepped aside.
--
-- The two sides move in turns and either may wait, so the plies follow from the moves each side
-- needs.
--
-- Squares: a1 = 0, b1 = 1, ..., h8 = 63.

local FAR = 99         -- the moves to a square a man never reaches
local EXACT_MEN = 4    -- with more men than this, the cover of a net is counted roughly

local KNIGHT_STEPS = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}}
local ROOK_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}
local BISHOP_STEPS = {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
local KING_STEPS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}, {1, 1}, {-1, 1}, {-1, -1}, {1, -1}}
local STEPS = {n = KNIGHT_STEPS, k = KING_STEPS, q = KING_STEPS, r = ROOK_STEPS, b = BISHOP_STEPS}

local function is_white(man) return man >= "A" and man <= "Z" end
local function is_own(man, white) if white then return is_white(man) end return man >= "a" and man <= "z" end
local function has(set, sq) return set >> sq & 1 ~= 0 end

-- The square a step away, or nil off the board.
local function step(sq, df, dr)
  local file, rank = sq % 8 + df, sq // 8 + dr
  if file >= 0 and file < 8 and rank >= 0 and rank < 8 then return 8 * rank + file end
end

-- The plies until one side has made `moves` moves, the last of them ending the line, and the other
-- side `others` before it; first: the side that ends the line is to move.
local function line(moves, others, first)
  return first and 2 * math.max(moves, others + 1) - 1 or 2 * math.max(moves, others)
end

---@class Clock
---@field white boolean       the side asked about
---@field pawns string[]      the board with nothing but its pawns
---@field guarded table       the squares White's pawns attack ([true]), and Black's ([false])
---@field counts table        the men whose capture may leave a mate possible, by letter
local Clock = {}
Clock.__index = Clock

-- A capture does not count when it leaves the other side a bare king, or one knight or bishop against
-- a bare king.
local function leaves_a_mate(board, white, taken)
  local own, others, light = 0, 0, 0   -- the men left, kings apart; light: the other side's knights and bishops
  for sq = 0, 63 do
    local man = board[sq]
    if man == taken then taken = nil
    elseif man:find("[PNBRQpnbrq]") then
      if is_own(man, white) then own = own + 1 else others = others + 1 end
      if not is_own(man, white) and man:find("[NBnb]") then light = light + 1 end
    end
  end
  return not taken and (others > 1 or others == 1 and not (light == 1 and own == 0))
end

--- The bound for the side asked about, White (white = true) or Black, on boards with these pawns and
--- these men.
---@param board string[]    the men on board[0] to board[63], "." for an empty square
---@param white boolean
---@return Clock
local function new(board, white)
  local c = setmetatable({white = white, pawns = {}, guarded = {[true] = 0, [false] = 0}, counts = {}}, Clock)
  c.known_attacks, c.known_distances, c.known_helps = {}, {}, {}   -- what is worked out once, when asked
  for sq = 0, 63 do
    local man = board[sq]
    c.pawns[sq] = man:lower() == "p" and man or "."
    if c.pawns[sq] ~= "." then
      for df = -1, 1, 2 do
        local to = step(sq, df, man == "P" and 1 or -1)
        if to then c.guarded[man == "P"] = c.guarded[man == "P"] | 1 << to end
      end
    end
  end
  for man in ("PNBRQpnbrq"):gmatch(".") do c.counts[man] = leaves_a_mate(board, white, man) end
  return c
end

-- The answer to `question` in `known`, worked out by f the first time.
local function once(known, question, f)
  if known[question] == nil then known[question] = f() end
  return known[question]
end

-- The squares a man attacks, as a set: up to the first pawn, which it attacks too.
function Clock:attacks(man, from)
  return once(self.known_attacks, man .. from, function()
    local kind, set = man:lower(), 0
    for _, s in ipairs(STEPS[kind]) do
      local to = step(from, s[1], s[2])
      while to do
        set = set | 1 << to
        if kind == "n" or kind == "k" or self.pawns[to] ~= "." then break end
        to = step(to, s[1], s[2])
      end
    end
    return set
  end)
end

-- The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
-- attacks.
function Clock:distances(man, from)
  return once(self.known_distances, man .. from, function()
    local closed = man:lower() == "k" and self.guarded[not is_white(man)] or 0
    local d, queue = {}, {from}
    for sq = 0, 63 do d[sq] = FAR end
    d[from] = 0
    for _, at in ipairs(queue) do   -- it grows as it goes
      local next = self:attacks(man, at) & ~closed
      for to = 0, 63 do
        if has(next, to) and self.pawns[to] == "." and d[to] == FAR then
          d[to] = d[at] + 1
          queue[#queue + 1] = to
        end
      end
    end
    return d
  end)
end

--- Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
--- board? False is certain; true is only "perhaps". Asked only without castling rights. (No en
--- passant capture stands near the move rule: the pawn has just moved.)
---@param board string[]
---@param white_to_move boolean
---@param plies integer
---@return boolean
function Clock:in_time(board, white_to_move, plies)
  local men = {}   -- pawns apart
  for sq = 0, 63 do
    if board[sq]:find("[NBRQKnbrqk]") then men[#men + 1] = {man = board[sq], square = sq} end
  end
  return self:exit_in_time(board, men, white_to_move, plies) or self:mate_in_time(men, white_to_move, plies)
end

-- ---- A capture or a pawn move ----

-- Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move.
function Clock:pawn_exit(board, sq, first, plies)
  local white = board[sq] == "P"
  local up, soonest = white and 1 or -1, first and 2 or 1
  local ahead = sq + 8 * up
  if self.pawns[ahead] == "." and (board[ahead] == "." and soonest or 2) <= plies then return true end
  for df = -1, 1, 2 do
    local to = step(sq, df, up)
    if to and is_own(self.pawns[to], not white) and self.counts[self.pawns[to]] and soonest <= plies then return true end
  end
  return false
end

function Clock:exit_in_time(board, men, white_to_move, plies)
  for sq = 0, 63 do
    local man = board[sq]
    if man:find("[PNBRQpnbrq]") then
      local by_white, is_pawn = not is_white(man), man:lower() == "p"   -- by_white: the side that takes it
      local first = white_to_move == by_white
      if is_pawn and self:pawn_exit(board, sq, first, plies) then return true end
      if self.counts[man] then
        local own = not is_pawn and self:distances(man, sq)
        for _, taker in ipairs(men) do   -- a man takes it, on the way or on its square
          local d = is_own(taker.man, by_white) and self:distances(taker.man, taker.square)
          for to = 0, d and 63 or -1 do
            if d[to] == FAR then   -- it never gets there
            elseif is_pawn then
              if line(d[to] + 1, 0, first) <= plies and has(self:attacks(taker.man, to), sq) then return true end
            elseif to ~= taker.square and own[to] ~= FAR and line(d[to], own[to], first) <= plies then
              return true
            end
          end
        end
        for to = 0, own and 63 or -1 do   -- a pawn takes it
          if has(self.guarded[by_white], to) and own[to] ~= FAR and line(1, own[to], first) <= plies then return true end
        end
      end
    end
  end
  return false
end

-- ---- A mate ----

-- The squares of the net round a king on k: k itself, then the flights the pawns leave open.
function Clock:net(k)
  local squares = {k}
  for _, s in ipairs(KING_STEPS) do
    local to = step(k, s[1], s[2])
    if to and not is_own(self.pawns[to], self.white) and not has(self.guarded[not self.white], to) then
      squares[#squares + 1] = to
    end
  end
  return squares
end

-- The ways a man can help in the net round a king on k, the fewest moves first: the moves, and the
-- squares of the net it then covers, as bits; a way that covers nothing more than one before it is
-- left out. A king covers nothing from beside the other king, so it never gives the check.
function Clock:helps(man, from, k)
  return once(self.known_helps, man .. from .. " " .. k, function()
    local net, d, places, ways = self:net(k), self:distances(man, from), {}, {}
    local closed = 1 << k | (man:lower() == "k" and self:attacks(man, k) or 0)
    for to = 0, 63 do
      if d[to] ~= FAR and not has(closed, to) then places[#places + 1] = to end
    end
    table.sort(places, function(a, b) if d[a] ~= d[b] then return d[a] < d[b] end return a < b end)
    for _, to in ipairs(places) do
      local set, covers = self:attacks(man, to), 0
      for i, sq in ipairs(net) do if has(set, sq) then covers = covers | 1 << i end end
      local more = covers ~= 0
      for _, way in ipairs(ways) do if covers & ~way.covers == 0 then more = false end end
      if more then ways[#ways + 1] = {moves = d[to], covers = covers} end
    end
    return ways
  end)
end

-- Can the men from number `from` on cover the squares `need` of the net round a king on k in so many
-- moves in all? With more than EXACT_MEN men: can each square alone be covered by one of them?
function Clock:covered(men, from, k, need, moves)
  if need == 0 then return true end
  if #men > EXACT_MEN then
    for _, m in ipairs(men) do
      for _, way in ipairs(self:helps(m.man, m.square, k)) do
        if way.moves <= moves then need = need & ~way.covers end
      end
    end
    return need == 0
  end
  if from > #men then return false end
  if self:covered(men, from + 1, k, need, moves) then return true end   -- without the first man
  for _, way in ipairs(self:helps(men[from].man, men[from].square, k)) do
    if way.moves <= moves and way.covers & need ~= 0
      and self:covered(men, from + 1, k, need & ~way.covers, moves - way.moves) then return true end
  end
  return false
end

-- Can the net round a king on k close, `need` still open: men of the king's own side (own, from
-- number `from` on) may each stand on a flight, with king_moves moves left between them and the king;
-- the other side has `moves`.
function Clock:closes(men, own, from, k, need, king_moves, moves)
  if from > #own then return self:covered(men, 1, k, need, moves) end
  if self:closes(men, own, from + 1, k, need, king_moves, moves) then return true end
  local d = self:distances(own[from].man, own[from].square)
  for i, sq in ipairs(self:net(k)) do
    if i > 1 and has(need, i) and d[sq] <= king_moves
      and self:closes(men, own, from + 1, k, need & ~(1 << i), king_moves - d[sq], moves) then return true end
  end
  return false
end

function Clock:mate_in_time(men, white_to_move, plies)
  local first = white_to_move ~= self.white                  -- the side that mates is to move
  local moves = first and (plies + 1) // 2 or plies // 2     -- the moves it has
  local king_moves = first and moves - 1 or moves            -- and the other side
  if moves < 1 then return false end
  local king, own, others = nil, {}, {}
  for _, m in ipairs(men) do
    if not is_own(m.man, self.white) then others[#others + 1] = m
    elseif m.man:lower() == "k" then king = m
    else own[#own + 1] = m end
  end
  local d = self:distances(king.man, king.square)
  for k = 0, 63 do
    if d[k] <= king_moves and not has(self.guarded[not self.white], k) then
      local need = 0
      for i in ipairs(self:net(k)) do need = need | 1 << i end
      if self:closes(others, own, 1, k, need, king_moves - d[k], moves) then return true end
    end
  end
  return false
end

return {new = new}
