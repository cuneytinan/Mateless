{- Mateless's clock bound, in its simplest form.

   Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
   Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
   how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
   first, and the search (Arbiter.hs) need not look at that position's moves.

   The answer is a lower bound: it never says "too late" of something that can come in time. Every
   man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

     a mate       on some square the king can walk to, one man checks it and the men of the other side
                  together cover every flight the pawns leave open, or a man of its own stands
                  there. Each of them walks to the square it covers its share from.
     a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
     a pawn move  at once, or once the man in front of the pawn has stepped aside.

   The two sides move in turns and either may wait, so the plies follow from the moves each side
   needs.

   Squares: a1 = 0, b1 = 1, ..., h8 = 63. -}
module Clock (Clock, newClock, inTime) where

import Data.Array (Array)
import qualified Data.Array as Lazy
import Data.Array.Unboxed (UArray, accumArray, amap, assocs, (!), (//))
import Data.Bits (bit, complement, testBit, (.&.), (.|.))
import Data.Char (isLower, isUpper, toLower)
import Data.List (delete, foldl', sortOn)
import Data.Word (Word64)

type Square = Int
type Board = UArray Square Char   -- the FEN letter of the man on each square, '.' when empty
type Set = Word64                 -- of squares
type Man = (Char, Square)
type Help = (Int, Set)            -- a way for a man to help in a net: the moves it takes, and the squares of the
                                  -- net it then covers

-- | The clock bound for one side, on boards with these pawns and these men.
data Clock = Clock
  { white     :: Bool                       -- the side asked about
  , pawns     :: Board                      -- the board with nothing but its pawns
  , counts    :: [Char]                     -- the men whose capture may leave a mate possible
  -- each answer is worked out once, when asked
  , attacks   :: Man -> Set
  , distances :: Man -> UArray Square Int
  , helps     :: Man -> Square -> [Help]
  }

far, exactMen :: Int
far = 99        -- the moves to a square a man never reaches
exactMen = 4    -- with more men than this, the cover of a net is counted roughly

-- | The bound for the side asked about, White (True) or Black.
newClock :: Board -> Bool -> Clock
newClock board side = c
  where
    c = Clock
      { white = side
      , pawns = amap (\man -> if toLower man == 'p' then man else '.') board
      , counts = [man | man <- "PNBRQpnbrq", man `elem` men, leavesAMate side (delete man men)]
      , attacks = remembered (attacksOf c)
      , distances = remembered (distancesOf c)
      , helps = remembered (\man -> let ways = perSquare (helpsOf c man) in (ways Lazy.!)) }
    men = [man | (_, man) <- assocs board, man /= '.', toLower man /= 'k']
    remembered f = \(man, sq) -> table Lazy.! man Lazy.! sq
      where table = Lazy.listArray ('B', 'r') [perSquare (\sq -> f (man, sq)) | man <- ['B' .. 'r']]
    perSquare :: (Square -> a) -> Array Square a
    perSquare f = Lazy.listArray (0, 63) (map f [0 .. 63])

-- | A capture does not count when it leaves the other side a bare king, or one knight or bishop
-- against a bare king. The men: those left after it, kings apart.
leavesAMate :: Bool -> [Char] -> Bool
leavesAMate side men = case filter (not . isOwn side) men of
  []    -> False
  [one] -> toLower one `notElem` "nb" || any (isOwn side) men
  _     -> True

isOwn :: Bool -> Char -> Bool
isOwn side man = if side then isUpper man else isLower man

steps :: Char -> [(Int, Int)]
steps kind = case kind of
  'n' -> [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
  'r' -> [(1, 0), (0, 1), (-1, 0), (0, -1)]
  'b' -> [(1, 1), (-1, 1), (-1, -1), (1, -1)]
  _   -> steps 'r' ++ steps 'b'

-- | The squares from one on, step by step, up to the edge of the board.
ray :: Square -> (Int, Int) -> [Square]
ray sq (df, dr)
  | f < 0 || f > 7 || r < 0 || r > 7 = []
  | otherwise                        = 8 * r + f : ray (8 * r + f) (df, dr)
  where (f, r) = (sq `mod` 8 + df, sq `div` 8 + dr)

setOf :: [Square] -> Set
setOf = foldl' (\set sq -> set .|. bit sq) 0

-- | The squares a king's step from this one.
beside :: Square -> Set
beside sq = setOf (concatMap (take 1 . ray sq) (steps 'k'))

-- | Do the pawns of White (True) or Black attack the square?
guarded :: Clock -> Bool -> Square -> Bool
guarded c side sq = or [pawns c ! from == pawn | df <- [-1, 1], from <- take 1 (ray sq (df, behind))]
  where (pawn, behind) = if side then ('P', -1) else ('p', 1)

-- | The squares a man attacks: up to the first pawn, which it attacks too.
attacksOf :: Clock -> Man -> Set
attacksOf c (man, from) = setOf (concatMap (reached . ray from) (steps kind))
  where
    kind = toLower man
    reached squares
      | kind `elem` "nk" = take 1 squares
      | otherwise        = let (open, rest) = span (\sq -> pawns c ! sq == '.') squares in open ++ take 1 rest

-- | The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
-- attacks.
distancesOf :: Clock -> Man -> UArray Square Int
distancesOf c (man, from) = spread 0 [from] (accumArray (\_ d -> d) far (0, 63) [])
  where
    spread _ [] d = d
    spread moves reached d = spread (moves + 1) next d'
      where
        d' = d // [(sq, moves) | sq <- reached]
        attacked = foldl' (.|.) 0 [attacks c (man, sq) | sq <- reached]
        next = [sq | sq <- [0 .. 63], testBit attacked sq, d' ! sq == far, pawns c ! sq == '.'
                   , not (toLower man == 'k' && guarded c (isLower man) sq)]

-- | The plies until one side has made so many moves, the last of them ending the line, and the other
-- side so many before it; first: the side that ends the line is to move.
line :: Bool -> Int -> Int -> Int
line first moves others = if first then 2 * max moves (others + 1) - 1 else 2 * max moves others

-- | Could a mate of the side asked about, a capture or a pawn move come within so many plies of this
-- board? The flag: White is to move. False is certain; True is only "perhaps". Asked only without
-- castling rights. (No en passant capture stands near the move rule: the pawn has just moved.)
inTime :: Clock -> Board -> Bool -> Int -> Bool
inTime c board whiteToMove plies =
  any (exitInTime c board men whiteToMove plies) (assocs board) || mateInTime c men whiteToMove plies
  where men = [(man, sq) | (sq, man) <- assocs board, man `notElem` ".Pp"]

-- ---- A capture or a pawn move ----

-- | Can the man on a square be taken in time, or, if it is a pawn, move or take a pawn? The men: those
-- of both sides, pawns apart.
exitInTime :: Clock -> Board -> [Man] -> Bool -> Int -> (Square, Char) -> Bool
exitInTime c board men whiteToMove plies (sq, man)
  | man `elem` ".Kk" = False
  | man `elem` "Pp"  = advances || takesAPawn || (man `elem` counts c && any takesThePawn takers)
  | otherwise        = man `elem` counts c && (any takes takers || takenByAPawn)
  where
    side = not (isUpper man)          -- the side that takes it
    first = whiteToMove == side       -- it is to move
    soonest = if first then 2 else 1  -- the first ply at which the man may move
    takers = [taker | taker <- men, isOwn side (fst taker)]
    up = if side then -1 else 1
    ahead = sq + 8 * up
    advances = pawns c ! ahead == '.' && (if board ! ahead == '.' then soonest else 2) <= plies
    takesAPawn = soonest <= plies && or
      [isOwn side pawn && pawn `elem` counts c | df <- [-1, 1], to <- take 1 (ray sq (df, up)), let pawn = pawns c ! to]
    takesThePawn taker = or
      [ d /= far && line first (d + 1) 0 <= plies && testBit (attacks c (fst taker, to)) sq
      | (to, d) <- assocs (distances c taker) ]
    own = distances c (man, sq)
    takes taker = or   -- on the way or on its square
      [ to /= snd taker && d /= far && own ! to /= far && line first d (own ! to) <= plies
      | (to, d) <- assocs (distances c taker) ]
    takenByAPawn = or [d /= far && line first 1 d <= plies && guarded c side to | (to, d) <- assocs own]

-- ---- A mate ----

-- | The net round a king on a square: the square itself, and the flights the pawns leave open.
net :: Clock -> Square -> Set
net c k = bit k .|. setOf [ sq | sq <- [0 .. 63], testBit (beside k) sq
                               , not (isOwn (white c) (pawns c ! sq)), not (guarded c (not (white c)) sq) ]

-- | The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
-- nothing more than one before it is left out. A king covers nothing from beside the other king, so
-- it never gives the check.
helpsOf :: Clock -> Man -> Square -> [Help]
helpsOf c (man, from) k = reverse (foldl' add [] (sortOn fst [(d, sq) | (sq, d) <- assocs (distances c (man, from)), open sq d]))
  where
    inNet = net c k
    open sq d = d /= far && sq /= k && not (toLower man == 'k' && testBit (beside k) sq)
    add ways (d, sq)
      | covers == 0 || any (\(_, earlier) -> covers .&. complement earlier == 0) ways = ways
      | otherwise = (d, covers) : ways
      where covers = attacks c (man, sq) .&. inNet

-- | Can the men cover these squares of the net round a king on k in so many moves in all? With more
-- than exactMen men: can each square alone be covered by one of them?
covered :: Clock -> [Man] -> Square -> Set -> Int -> Bool
covered _ _ _ 0 _ = True
covered c men k need moves
  | length men > exactMen = need .&. complement (foldl' (.|.) 0 (concatMap (map snd . inReach) men)) == 0
  where inReach man = takeWhile ((<= moves) . fst) (helps c man k)
covered _ [] _ _ _ = False
covered c (man : others) k need moves =
  covered c others k need moves   -- without the first man
    || or [ covers .&. need /= 0 && covered c others k (need .&. complement covers) (moves - cost)
          | (cost, covers) <- takeWhile ((<= moves) . fst) (helps c man k) ]

-- | Can the net round a king on k close, these squares still open: men of the king's own side (the
-- second list) may each stand on a flight, with kingMoves moves left between them and the king; the
-- other side has so many moves.
closes :: Clock -> [Man] -> [Man] -> Square -> Set -> Int -> Int -> Bool
closes c men [] k need _ moves = covered c men k need moves
closes c men (man : others) k need kingMoves moves =
  closes c men others k need kingMoves moves
    || or [ closes c men others k (need .&. complement (bit sq)) (kingMoves - d) moves
          | (sq, d) <- assocs (distances c man), d <= kingMoves, sq /= k, testBit need sq ]

mateInTime :: Clock -> [Man] -> Bool -> Int -> Bool
mateInTime c men whiteToMove plies = moves >= 1 && or
  [ closes c others own k (net c k) (kingMoves - d) moves
  | king <- men, fst king == (if white c then 'K' else 'k')
  , (k, d) <- assocs (distances c king), d <= kingMoves, not (guarded c (not (white c)) k) ]
  where
    first = whiteToMove /= white c                          -- the side that mates is to move
    moves = (if first then plies + 1 else plies) `div` 2    -- the moves it has
    kingMoves = if first then moves - 1 else moves          -- and the other side
    others = [m | m <- men, not (isOwn (white c) (fst m))]
    own = [m | m <- men, isOwn (white c) (fst m), toLower (fst m) /= 'k']
