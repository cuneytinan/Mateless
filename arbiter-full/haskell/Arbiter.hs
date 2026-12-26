{- Mateless's arbiter, full version, in its simplest form.

   Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
   resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
   when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
   answers for one side of a position, "can it never be mated?", by a ladder, the cheapest rung first:

     1. the material test   the other side has too little material to mate at all;
     2. the lock detector   pawns, kings and bishops form a structure that no move can open, or the
                            side runs into a stalemate whatever is played (Lock.hs);
     3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                            played in all, in a stalemate or in a position that a rung above proves.
     When the search ends without having met a mate:
     4. the stuck mater     whatever the side plays, the other side has no legal move;
     5. the deep search     the Domino search again, within 9 plies and 5,000 moves;
     6. the rules           where the game ends by itself at a move rule or a repetition rule: no mate
                            can come before it does (Clock.hs).

   Sound, not complete: what it proves is certain. What it does not prove stays open: the search
   met a mate (then the side can be mated), or it reached its last ply or its budget (then the
   answer is unknown, and the side's opponent is taken to be able to mate).

   A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
   since every later position is reached from this one by legal moves. The game also counts
   repetitions and ends at the move rule and the repetition rule.

   Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, sets
   kept from one search to the next. This version leaves all of that out. The answers are the same,
   and so are the numbers of moves the searches play.

   Squares: a1 = 0, b1 = 1, ..., h8 = 63. -}
module Arbiter
  ( Position(..), Move(..), Reason(..), Proof(..), Game, Result(..)
  , readFen, legalMoves, afterMove, perft, cannotBeMated
  , newGame, play, position, result, repetitions, downAt, canClaim, verdict
  ) where

import Control.Monad (foldM, unless, when)
import Data.Array.Unboxed (UArray, assocs, elems, listArray, (!), (//))
import Data.Bits (bit)
import Data.Char (isDigit, isLower, isSpace, isUpper, ord, toLower, toUpper)
import Data.List (elemIndex, elemIndices, foldl', partition, sort)
import qualified Data.Map.Strict as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing)
import qualified Data.Set as Set

import Clock (Clock, inTime, newClock)
import qualified Lock

type Square = Int
type Board = UArray Square Char   -- the FEN letter of the man on each square, '.' when empty

data Position = Position
  { board       :: Board
  , whiteToMove :: Bool
  , rooks       :: [Maybe Square]   -- ^ the rooks that may still castle: White's king side and queen side, then Black's
  , enPassant   :: Maybe Square     -- ^ the en passant square, only while a legal capture onto it exists
  , halfmove    :: Int              -- ^ plies since the last capture or pawn move
  } deriving (Eq, Ord, Show)

data Move = Move
  { from      :: Square
  , to        :: Square             -- ^ castling is the king's move onto its own rook
  , promotion :: Maybe Char         -- ^ \'q\', \'r\', \'b\' or \'n\'
  } deriving (Eq, Show)

-- | What a proof rests on, or why there is none.
data Reason
  = Material | Lock | Domino        -- ^ proven: by the material test, the lock detector, the Domino search,
  | Stuck | Deep | Rules            -- ^ the stuck mater, the deep search, the rules
  | Mate | Horizon | Budget         -- ^ not proven: the search met a mate, its last ply, or ran out of nodes
  deriving (Eq, Show)

data Proof = Proof
  { proven :: Bool                  -- ^ the side can never be mated
  , reason :: Reason
  , nodes  :: Int                   -- ^ the moves the searches played
  } deriving (Eq, Show)

dominoPlies, dominoNodes, deepPlies, deepNodes, rulePlies, ruleNodes :: Int
dominoPlies = 3
dominoNodes = 10
deepPlies = 9
deepNodes = 5000
rulePlies = 40       -- the move rule is asked about from so many plies before it on
ruleNodes = 200000

type Step = (Int, Int)

-- | The steps of a piece; a rook, a bishop and a queen repeat theirs.
steps :: Char -> [Step]
steps 'n' = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
steps 'r' = [(1, 0), (0, 1), (-1, 0), (0, -1)]
steps 'b' = [(1, 1), (-1, 1), (-1, -1), (1, -1)]
steps _   = steps 'r' ++ steps 'b'

-- ---- The board ----

isOwn :: Bool -> Char -> Bool
isOwn white man = if white then isUpper man else isLower man

manOf :: Char -> Bool -> Char   -- White's 'n' is 'N'
manOf kind white = if white then toUpper kind else kind

-- | The man on a file and rank: \'.\' when the square is empty, \' \' off the board.
at :: Board -> Int -> Int -> Char
at b f r = if f >= 0 && f < 8 && r >= 0 && r < 8 then b ! (8 * r + f) else ' '

countIf :: (a -> Bool) -> [a] -> Int
countIf test = length . filter test

count :: Board -> Char -> Int
count b man = countIf (== man) (elems b)

-- | The men on dark squares only; a1 is dark.
countOnDark :: Board -> Char -> Int
countOnDark b man = countIf (\sq -> b ! sq == man && even (sq `mod` 8 + sq `div` 8)) [0 .. 63]

-- | Does a man of White (True) or Black attack the square?
attacked :: Board -> Square -> Bool -> Bool
attacked b sq byWhite =
  on 'p' (-1, behind) || on 'p' (1, behind) || any (on 'n') (steps 'n') || any (on 'k') (steps 'k')
    || any slides (steps 'k')
  where
    (r, f) = sq `divMod` 8
    behind = if byWhite then -1 else 1   -- a white pawn attacks from one rank below
    on kind (df, dr) = at b (f + df) (r + dr) == manOf kind byWhite
    slides (df, dr) = man == manOf 'q' byWhite || man == manOf slider byWhite
      where slider = if df /= 0 && dr /= 0 then 'b' else 'r'
            man = firstMan (f + df) (r + dr)   -- the first man that way
            firstMan f' r' = case at b f' r' of
              '.'   -> firstMan (f' + df) (r' + dr)
              found -> found

inCheck :: Board -> Bool -> Bool
inCheck b white = or [attacked b sq (not white) | sq <- [0 .. 63], b ! sq == manOf 'k' white]

-- ---- Moves ----

-- | The squares the man on a square may move to, before asking whether its king is then in check,
-- from a1 to h8.
targets :: Position -> Square -> [Square]
targets p sq = sort (if kind == 'p' then advances ++ captures else concatMap reached (steps kind) ++ castling)
  where
    (b, white) = (board p, whiteToMove p)
    (r, f) = sq `divMod` 8
    kind = toLower (b ! sq)
    up = if white then 1 else -1
    ahead n = at b f (r + n * up) == '.'
    advances = [sq + 8 * up | ahead 1] ++ [sq + 16 * up | ahead 1, r == (if white then 1 else 6), ahead 2]
    captures = [ target | df <- [-1, 1], let target = sq + 8 * up + df, let man = at b (f + df) (r + up)
               , isOwn (not white) man || (man == '.' && enPassant p == Just target) ]
    reached (df, dr) = go (f + df) (r + dr)
      where go f' r' | man == '.'            = 8 * r' + f' : if kind `elem` "nk" then [] else go (f' + df) (r' + dr)
                     | isOwn (not white) man = [8 * r' + f']
                     | otherwise             = []
              where man = at b f' r'
    castling = if kind == 'k' then catMaybes ((if white then take 2 else drop 2) (rooks p)) else []

isCastling :: Position -> Move -> Bool
isCastling p m = toLower (board p ! from m) == 'k' && isOwn (whiteToMove p) (board p ! to m)

-- | The squares the king and the rook reach by castling.
castled :: Square -> Square -> (Square, Square)
castled king rook = if rook > king then (first + 6, first + 5) else (first + 2, first + 3)
  where first = king - king `mod` 8

-- | The board after a move.
moveMen :: Position -> Move -> Board
moveMen p m
  | isCastling p m = let (kingTo, rookTo) = castled (from m) (to m)
                     in b // [(from m, '.'), (to m, '.')] // [(kingTo, man), (rookTo, b ! to m)]
  | otherwise = b // ([(passed, '.') | enPassantTaken] ++ [(from m, '.'), (to m, placed)])
  where
    b = board p
    man = b ! from m
    enPassantTaken = toLower man == 'p' && from m `mod` 8 /= to m `mod` 8 && b ! to m == '.'
    passed = from m - from m `mod` 8 + to m `mod` 8   -- the pawn taken en passant
    placed = maybe man (`manOf` whiteToMove p) (promotion m)

-- | May the king castle with the rook? Between the squares the two leave and reach nothing else may
-- stand, and the king may not start, pass or land on an attacked square.
mayCastle :: Position -> Square -> Square -> Bool
mayCastle p king rook = all isFree (path king kingTo ++ path rook rookTo) && not (any isAttacked (path king kingTo))
  where
    (kingTo, rookTo) = castled king rook
    path a b = [min a b .. max a b]
    isFree sq = board p ! sq == '.' || sq == king || sq == rook
    isAttacked sq = attacked (board p) sq (not (whiteToMove p))

isLegal :: Position -> Move -> Bool
isLegal p m = (not (isCastling p m) || mayCastle p (from m) (to m)) && not (inCheck (moveMen p m) (whiteToMove p))

-- | The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n.
legalMoves :: Position -> [Move]
legalMoves p =
  [ Move source target kind | source <- [0 .. 63], isOwn (whiteToMove p) (board p ! source)
  , target <- targets p source, isLegal p (Move source target Nothing), kind <- promotions source target ]
  where promotions source target
          | toLower (board p ! source) == 'p' && (target < 8 || target >= 56) = map Just "qrbn"
          | otherwise = [Nothing]

-- | Can the side to move legally capture onto the en passant square?
canCaptureEnPassant :: Position -> Square -> Bool
canCaptureEnPassant p square =
  or [ isLegal p (Move (8 * r + f) square Nothing) | f <- [square `mod` 8 - 1, square `mod` 8 + 1]
     , at (board p) f r == manOf 'p' (whiteToMove p) ]
  where r = if whiteToMove p then 4 else 3   -- the rank its pawns capture from

-- | The position after a legal move.
afterMove :: Position -> Move -> Position
afterMove p m = if twoSquares && canCaptureEnPassant q passed then q { enPassant = Just passed } else q
  where
    kind = toLower (board p ! from m)
    capture = board p ! to m /= '.' && not (isCastling p m)
    q = Position { board = moveMen p m, whiteToMove = not (whiteToMove p), rooks = zipWith keep [0 ..] (rooks p)
                 , enPassant = Nothing, halfmove = if kind == 'p' || capture then 0 else halfmove p + 1 }
    -- A castling right goes when its king moves, or its rook moves or is taken.
    keep i rook | kind == 'k' && (i < (2 :: Int)) == whiteToMove p = Nothing
                | rook `elem` [Just (from m), Just (to m)]         = Nothing
                | otherwise                                        = rook
    twoSquares = kind == 'p' && abs (to m - from m) == 16
    passed = (from m + to m) `div` 2

-- | The number of lines of that many legal moves.
perft :: Position -> Int -> Int
perft _ 0 = 1
perft p 1 = length (legalMoves p)
perft p depth = sum [perft (afterMove p m) (depth - 1) | m <- legalMoves p]

-- ---- Reading a FEN ----

type Refusal = String

-- | A field that must be a number or "-": its value (at most 9999), 0 for "-".
number :: String -> Either Refusal Int
number "-" = Right 0
number field
  | all isDigit field = Right (foldl' (\n c -> min (10 * n + ord c - ord '0') 9999) 0 field)
  | otherwise         = Left "syntax"

-- | The board of a FEN's first field.
readBoard :: String -> Either Refusal Board
readBoard field = do
  (rank, file, men) <- foldM next (7, 0, []) field
  if rank == 0 && file == 8 then Right (listArray (0, 63) (replicate 64 '.') // men) else Left "syntax"
  where
    next :: (Int, Int, [(Square, Char)]) -> Char -> Either Refusal (Int, Int, [(Square, Char)])
    next (rank, file, men) c
      | c == '/' && file == 8 && rank > 0  = Right (rank - 1, 0, men)
      | c `elem` ['1' .. '8'] && file <= 8 = Right (rank, file + ord c - ord '0', men)
      | c `elem` "pnbrqkPNBRQK" && file < 8 = Right (rank, file + 1, (8 * rank + file, c) : men)
      | otherwise                          = Left "syntax"

-- | The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
-- rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
-- stands on another file than the rights before it have given: both colours start alike.
readCastling :: String -> Board -> [Maybe Square]
readCastling field b = [lookup right kept | right <- [0 .. 3]]
  where
    (_, _, kept) = foldl' next (Nothing, [], []) field
    -- the king's file, the rooks' files by side (0: king side, 1: queen side), and the rights kept so far
    next :: (Maybe Int, [(Int, Int)], [(Int, Square)]) -> Char -> (Maybe Int, [(Int, Int)], [(Int, Square)])
    next known@(kingFile, rookFiles, rights) c = fromMaybe known $ do
      let (letter, white) = (toLower c, isUpper c)
          first = if white then 0 else 56
          row = [b ! (first + f) | f <- [0 .. 7]]
          rooksAt = elemIndices (manOf 'r' white) row
      king <- elemIndex (manOf 'k' white) row
      file <- case letter of
        'k' -> if null rooksAt then Nothing else Just (last rooksAt)
        'q' -> if null rooksAt then Nothing else Just (head rooksAt)
        _   -> if (ord letter - ord 'a') `elem` rooksAt then Just (ord letter - ord 'a') else Nothing
      let side = if file > king then 0 else 1
          wrongSide = (letter == 'k' && side == 1) || (letter == 'q' && side == 0)
          agrees = maybe True (== king) kingFile && maybe True (== file) (lookup side rookFiles)
      if wrongSide || not agrees then Nothing else
        Just (Just king, (side, file) : rookFiles, ((if white then 0 else 2) + side, first + file) : rights)

countMen :: Board -> Bool -> Int
countMen b white = countIf (isOwn white) (elems b)

-- | Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
-- missing pawns could have become (a bishop never changes colour); or pawns off their files by more
-- captures than the other side has lost men.
checkMaterial :: Board -> Either Refusal ()
checkMaterial b = mapM_ checkMen [True, False] >> mapM_ checkCaptures [True, False]
  where
    checkMen white = do
      let n kind = count b (manOf kind white)
          dark = countOnDark b (manOf 'b' white)
          extra = sum (map (max 0) [n 'q' - 1, n 'r' - 2, n 'n' - 2, dark - 1, n 'b' - dark - 1])
      when (n 'p' > 8) (Left "pawns")
      when (countMen b white > 16) (Left "pieces")
      when (extra > 8 - n 'p') (Left "promo")
    checkCaptures white = do
      -- fewest !! j: the fewest file changes that bring the pawns so far, taken from the a-file to
      -- the h-file, from the first j starting files, one pawn from each.
      let addPawn fewest file = scanl min 99 [before + abs (file - j) | (j, before) <- zip [0 .. 7] fewest]
          pawnFiles = [f | f <- [0 .. 7], r <- [1 .. 6], at b f r == manOf 'p' white]
      when (last (foldl' addPawn (replicate 9 0) pawnFiles) > 16 - countMen b (not white)) (Left "captures")

data LastMove = Any | Quiet | TwoSquares Square

-- | Did the check on the side to move come from a last move? True when some move of the other side,
-- the mover, made back, leaves the king out of check. With TwoSquares, only the advance over that
-- en passant square; with Quiet, only moves that leave the halfmove clock running.
checkExplained :: Position -> LastMove -> Bool
checkExplained p lastMove = case lastMove of
  TwoSquares square -> safeWith [(square - up, pawn), (square + up, '.')]
  Any               -> any (madeBack False) [0 .. 63]
  Quiet             -> any (madeBack True) [0 .. 63]
  where
    (b, white, mover) = (board p, whiteToMove p, not (whiteToMove p))
    pawn = manOf 'p' mover
    up = if mover then 8 else -8   -- the way the mover's pawns go
    safeWith men = not (inCheck (b // men) white)
    empty sq = b ! sq == '.'
    -- A man, a pawn is missing: the last move may have taken it; and one of the mover's pawns may
    -- have promoted.
    manMissing = countMen b white < 16
    passant = manMissing && count b (manOf 'p' white) < 8
    promoted = count b pawn < 8

    madeBack quiet target =
      isOwn mover man
        && ((not quiet && (if kind == 'p' then height >= 2 else promoted && kind /= 'k' && height == 7) && pawnMove)
            || (kind /= 'p' && any pieceMove (steps kind))
            || (kind == 'k' && height == 0 && f `elem` [2, 6] && castling))
      where
        man = b ! target
        kind = toLower man
        (r, f) = target `divMod` 8
        behind = target - up
        height = if mover then r else 7 - r   -- the rank, counted from the mover's side
        taken = if manMissing && not quiet then manOf 'n' white else '.'   -- any man blocks a line as a knight does

        -- a pawn's advance, or its capture (promoting on the last rank)
        pawnMove = (empty behind && safeWith [(behind, pawn), (target, '.')])
          || (kind == 'p' && height == 3 && empty behind && empty (behind - up)
              && safeWith [(behind - up, pawn), (target, '.')])
          || any capture [-1, 1]
        capture df = at b (f + df) (behind `div` 8) == '.'
          && ((taken /= '.' && safeWith [(behind + df, pawn), (target, taken)])
              || (kind == 'p' && passant && height == 5 && empty behind
                  && safeWith [(behind + df, pawn), (target, '.'), (behind, manOf 'p' white)]))

        pieceMove (df, dr) = go (f + df) (r + dr)
          where go f' r' = at b f' r' == '.'
                  && (safeWith [(8 * r' + f', man), (target, taken)]
                      || (kind `notElem` "nk" && go (f' + df) (r' + dr)))

        castling = b ! rook == manOf 'r' mover   -- from any files
          && or [ safeWith' [(target, '.'), (rook, '.')] [(first + kf, man), (first + rf, b ! rook)]
                | kf <- [1 .. 6], rf <- if f == 6 then [kf + 1 .. 7] else [0 .. kf - 1]
                , wasFree (first + kf), wasFree (first + rf) ]
        first = 8 * r
        rook = if f == 6 then target - 1 else target + 1
        wasFree sq = empty sq || sq == target || sq == rook
        safeWith' off on = not (inCheck (b // off // on) white)

-- | Reads a FEN, or says why it is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces, promo,
-- captures or checks (the last five only when strict).
readFen :: Bool -> String -> Either Refusal Position
readFen strict fen = do
  -- the fields; those after the side to move may be missing
  (placement, side, castling, ep, clock, fullMoves) <- case split fen ++ replicate 4 "-" of
    (a : c : d : e : f : g : _) -> Right (a, c, d, e, f, g)
    _                           -> Left "syntax"
  b <- readBoard placement

  -- the other fields
  unless (side `elem` ["w", "b"]) (Left "syntax")
  unless (castling == "-" || all (`elem` "KQkq" ++ ['A' .. 'H'] ++ ['a' .. 'h']) castling) (Left "syntax")
  epSquare <- case ep of
    "-"                                                    -> Right Nothing
    [f, r] | f `elem` ['a' .. 'h'], r `elem` ['1' .. '8'] -> Right (Just (8 * (ord r - ord '1') + ord f - ord 'a'))
    _                                                      -> Left "syntax"
  clockValue <- number clock
  _ <- number fullMoves
  unless (count b 'K' == 1 && count b 'k' == 1) (Left "kings")
  when (or [toLower (b ! sq) == 'p' | sq <- [0 .. 7] ++ [56 .. 63]]) (Left "pawnrank")

  let white = side == "w"
      up = if white then 8 else -8
      -- The en passant square stands only behind a pawn that has just advanced two squares.
      stands sq = sq `div` 8 == (if white then 5 else 2) && clockValue == 0 && b ! sq == '.' && b ! (sq + up) == '.'
        && b ! (sq - up) == manOf 'p' (not white)
      p = Position { board = b, whiteToMove = white, rooks = readCastling (filter (/= '-') castling) b
                   , enPassant = Nothing, halfmove = clockValue }
      checked = inCheck b white
  when (inCheck b (not white)) (Left "oppcheck")
  when strict (checkMaterial b)
  (square, clockRead) <- case if maybe False stands epSquare then epSquare else Nothing of
    known | not strict                                                         -> Right (known, clockValue)
    Just sq | checkExplained p (TwoSquares sq)                                 -> Right (Just sq, clockValue)
    _ | not checked || (clockValue > 0 && checkExplained p Quiet)              -> Right (Nothing, clockValue)
      | checkExplained p Any -> Right (Nothing, 0)   -- only a capture or a pawn move gives this check
      | otherwise                                                              -> Left "checks"
  Right p { enPassant = if maybe False (canCaptureEnPassant p) square then square else Nothing, halfmove = clockRead }
  where
    split text = case dropWhile isBlank text of
      ""   -> []
      rest -> let (field, others) = break isBlank rest in field : split others
    isBlank c = isSpace c && c < '\x80'

-- ---- The static tests ----

-- | 1. The material test: has the side that would mate too little material to mate at all?
materialTest :: Position -> Bool -> Bool
materialTest p white
  | theirs 'q' + theirs 'r' > 0 = False
  | knights + bishops == 0      = theirs 'p' == 0   -- a king, or a king and pawns
  | theirs 'p' + own 'p' > 0    = False
  -- one knight: the king must have a bishop, a knight or a rook of its own in its way
  | knights > 0                 = knights == 1 && bishops == 0 && own 'n' + own 'b' + own 'r' == 0
  -- bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way
  | dark == 0                   = own 'n' == 0 && ownDark == 0
  | otherwise                   = dark == bishops && own 'n' == 0 && own 'b' == ownDark
  where
    theirs kind = count (board p) (manOf kind (not white))
    own kind = count (board p) (manOf kind white)
    (knights, bishops) = (theirs 'n', theirs 'b')
    dark = countOnDark (board p) (manOf 'b' (not white))
    ownDark = countOnDark (board p) (manOf 'b' white)

-- | 2. What the lock detector (Lock.hs) reads from this position.
piecesOf :: Position -> Lock.Pieces
piecesOf p = Lock.Pieces
  { Lock.whitePawns = set 'P', Lock.blackPawns = set 'p', Lock.whiteKing = set 'K', Lock.blackKing = set 'k'
  , Lock.whiteBishops = set 'B', Lock.blackBishops = set 'b', Lock.whiteKnights = set 'N', Lock.blackKnights = set 'n'
  , Lock.whiteRooks = set 'R', Lock.blackRooks = set 'r', Lock.whiteQueens = set 'Q', Lock.blackQueens = set 'q'
  , Lock.whiteToMove = whiteToMove p, Lock.enPassant = isJust (enPassant p)
  , Lock.whiteCastles = mayStillCastle p True, Lock.blackCastles = mayStillCastle p False }
  where set man = sum [bit sq | (sq, m) <- zip [0 ..] (elems (board p)), m == man]

mayStillCastle :: Position -> Bool -> Bool
mayStillCastle p white = any isJust ((if white then take 2 else drop 2) (rooks p))

-- | Can the move from p to q have changed what the static tests say? A capture or a pawn move can, a
-- move while an en passant capture stood, and a step out of a pawn's check. While an en passant
-- capture stands they are not asked.
testsChange :: Position -> Position -> Bool
testsChange p q = isNothing (enPassant q) && (halfmove q == 0 || isJust (enPassant p) || pawnCheck)
  where
    white = whiteToMove p
    pawnCheck = or [ at (board p) (sq `mod` 8 + df) (sq `div` 8 + (if white then 1 else -1)) == manOf 'p' (not white)
                   | (sq, man) <- assocs (board p), man == manOf 'k' white, df <- [-1, 1] ]

-- ---- The searches ----

-- | The position without its halfmove clock: what makes two positions the same.
key :: Position -> Position
key p = p { halfmove = 0 }

-- | What a search is asked, and what it keeps.
data Search = Search
  { asked  :: Bool                      -- the side asked about
  , budget :: Int                       -- the moves it may play
  , drawn  :: Set.Set Position          -- where the repetition rule ends the game
  , seen   :: Map.Map Position Int      -- the positions met, with their halfmove clocks
  , dead   :: Set.Set Position          -- the positions after captures and pawn moves where no mate can follow
  , played :: !Int                      -- the moves played so far
  }

newSearch :: Bool -> Int -> Set.Set Position -> Search
newSearch white moves ends = Search
  { asked = white, budget = moves, drawn = ends, seen = Map.empty, dead = Set.empty, played = 0 }

-- | What a search says: its state after it and, when a line fails, why.
type Answer = (Search, Maybe Reason)

-- | Asks each of these in turn, until one fails or the budget is spent; each plays a move.
inTurn :: [Search -> Answer] -> Search -> Answer
inTurn [] s = (s, Nothing)
inTurn (one : others) s
  | played s >= budget s = (s, Just Budget)
  | otherwise = case one s { played = played s + 1 } of
      (s', Nothing) -> inTurn others s'
      failed        -> failed

-- | 3 and 5. The Domino search, named for the chains of forced moves it mostly follows: does every line
-- from this position end without a mate, within so many plies? The flag: can the static tests say
-- something new here?
domino :: Int -> Bool -> Position -> Search -> Answer
domino depth changed p s
  | key p `Set.member` drawn s || key p `Map.member` seen s                      = (s, Nothing)
  | changed && (materialTest p (asked s) || Lock.locked (piecesOf p) (asked s)) = (met, Nothing)
  -- a mate of the side asked about; if not, a stalemate or a mate of the other side
  | null moves = (met, if inCheck (board p) (asked s) then Just Mate else Nothing)
  | depth == 0 = (met, Just Horizon)
  | otherwise  = inTurn [domino (depth - 1) (testsChange p q) q | q <- map (afterMove p) moves] met
  where
    met = s { seen = Map.insert (key p) (halfmove p) (seen s) }
    moves = legalMoves p

-- | 6. The search under the move rule. A line lasts until the rule ends the game or a capture or a pawn
-- move starts the clock again; what can follow that move the ladder says. Does every line from this
-- position end without a mate, and with every such move leading where no mate can follow? The clock:
-- the bound (Clock.hs), if any.
outlasts :: Int -> Maybe Clock -> Position -> Search -> Answer
outlasts moveRule clockBound p s
  | key p `Set.member` drawn s || Map.findWithDefault moveRule (key p) (seen s) <= halfmove p
              = (s, Nothing)   -- met with as many plies left, or more
  | notInTime = (met, Nothing)
  | otherwise = inTurn (map try (exits ++ quiet)) met   -- the captures and pawn moves first
  where
    met = s { seen = Map.insert (key p) (halfmove p) (seen s) }
    notInTime = maybe False (\c -> not (inTime c (board p) (whiteToMove p) (moveRule - halfmove p))) clockBound
    (exits, quiet) = partition ((== 0) . halfmove) (map (afterMove p) (legalMoves p))
    try q s'
      | whiteToMove q == asked s && inCheck (board q) (asked s) && null (legalMoves q) = (s', Just Mate)
      | halfmove q > 0        = outlasts moveRule clockBound q s'
      | q `Set.member` dead s' = (s', Nothing)
      | proven proof          = (after { dead = Set.insert q (dead s') }, Nothing)
      | otherwise             = (after, Just Horizon)
      where
        proof = cannotBeMated q (asked s) 0
        after = s' { played = played s' + nodes proof }

-- | 4. The stuck mater: the side asked about is to move, the other side has a king and pawns, and none of
-- them a move after any move of the side asked about. Not asked while that side may castle, nor
-- where the game is over.
stuckMater :: Position -> Bool -> Bool
stuckMater p white =
  whiteToMove p == white && not (mayStillCastle p white) && all (\kind -> count (board p) (manOf kind (not white)) == 0) "nbrq"
    && all (null . legalMoves . afterMove p) (legalMoves p)

-- | Can White (True) or Black never be mated, whatever legal moves are played? The number: the plies
-- without a capture or a pawn move at which the game ends by itself (150 or 100; 0: it does not).
cannotBeMated :: Position -> Bool -> Int -> Proof
cannotBeMated p white moveRule = prove p white moveRule Set.empty True

-- | The same in a game: the set holds the positions where the repetition rule ends it, and the flag says
-- whether the static tests can say something new here.
prove :: Position -> Bool -> Int -> Set.Set Position -> Bool -> Proof
prove p white moveRule ends changed
  | changed && materialTest p white = Proof True Material 0
  | changed && Lock.locked pieces white || Lock.stalematedFlagged pieces white = Proof True Lock 0
  | proven first                               = first
  | reason first == Mate && nodes first == 0   = first   -- mated already
  | reason first == Mate                       = underTheRules first dominoNodes
  | stuckMater p white                         = Proof True Stuck (nodes first)
  | proven deep                                = deep
  | otherwise                                  = underTheRules deep deepNodes
  where
    pieces = piecesOf p
    first = answer Domino 0 dominoNodes Set.empty (domino dominoPlies False p)
    deep = answer Deep (nodes first) deepNodes Set.empty (domino deepPlies False p)
    -- the answer of a search with so many moves played before it; the reason: what a proof by it rests on
    answer success before moves drawnAt search =
      Proof (isNothing failed) (fromMaybe success failed) (before + min (played s) ruleNodes)
      where (s, failed) = search (newSearch white moves drawnAt)
    -- the last rung, where a rule can end a line; the proof: the answer without the rules
    underTheRules before moves
      | moveRule > 0 && halfmove p + rulePlies >= moveRule =
          answer Rules (nodes before) ruleNodes ends (outlasts moveRule clockBound p)
      | not (Set.null ends) = answer Rules (nodes before) moves ends (domino deepPlies False p)
      | otherwise           = before
    clockBound = if any isJust (rooks p) then Nothing else Just (newClock (board p) white)

-- ---- A game ----

data Result
  = Ongoing | WhiteMates | BlackMates | Stalemate | SeventyFiveMoves | Fivefold | DeadPosition
  | WhiteOnTime | BlackOnTime | WhiteByResignation | BlackByResignation | DrawOnTime | DrawOnResignation
  | FiftyMoves | Threefold
  deriving Eq

instance Show Result where
  show r = case r of
    Ongoing            -> "ongoing"
    WhiteMates         -> "white checkmates"
    BlackMates         -> "black checkmates"
    Stalemate          -> "stalemate"
    SeventyFiveMoves   -> "75-move rule"
    Fivefold           -> "fivefold repetition"
    DeadPosition       -> "dead position"
    WhiteOnTime        -> "white wins on time"
    BlackOnTime        -> "black wins on time"
    WhiteByResignation -> "white wins by resignation"
    BlackByResignation -> "black wins by resignation"
    DrawOnTime         -> "draw on time"
    DrawOnResignation  -> "draw on resignation"
    FiftyMoves         -> "50-move rule"
    Threefold          -> "threefold repetition"

data Game = Game
  { position    :: Position
  , result      :: Result       -- ^ Ongoing until the game ends
  , ply         :: Int          -- ^ plies played
  , repetitions :: Int          -- ^ how many times the position has occurred
  , whiteDownAt :: Maybe Int
  , blackDownAt :: Maybe Int
  , fiftyMoves  :: Bool
  , threefold   :: Bool
  , history     :: [Position]   -- ^ the positions since the last capture or pawn move, their clocks left out
  }

-- | The ply at which White (True) or Black was proven unable to mate.
downAt :: Game -> Bool -> Maybe Int
downAt g white = if white then whiteDownAt g else blackDownAt g

-- | How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
-- a dead position. Each side not yet proven unable to mate is asked about again, under the rules of
-- the game. The flag: can the static tests say something new?
judge :: Bool -> Game -> Game
judge changed g
  | null (legalMoves p) = g { result = if not (inCheck (board p) (whiteToMove p)) then Stalemate
                                       else if whiteToMove p then BlackMates else WhiteMates }
  | otherwise = g { result = standing, whiteDownAt = whiteDown, blackDownAt = blackDown }
  where
    p = position g
    moveRule = if fiftyMoves g then 100 else 150
    repetition = if threefold g then 3 else 5
    -- the positions before this one, and those that need to occur only once more
    before = drop 1 (history g)
    ends = Set.fromList [q | q <- before, countIf (== q) before >= repetition - 1]
    ask known opponent = if isNothing known && proven (prove p opponent moveRule ends changed) then Just (ply g) else known
    whiteDown = ask (whiteDownAt g) False
    blackDown = ask (blackDownAt g) True
    standing
      | halfmove p >= moveRule               = if fiftyMoves g then FiftyMoves else SeventyFiveMoves
      | repetitions g >= repetition          = if threefold g then Threefold else Fivefold
      | isJust whiteDown && isJust blackDown = DeadPosition
      | otherwise                            = Ongoing

-- | A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule when the
-- first flag is True; and at fivefold repetition, or at threefold when the second is.
newGame :: Bool -> Bool -> Position -> Game
newGame fifty three p = judge True Game
  { position = p, result = Ongoing, ply = 0, repetitions = 1, whiteDownAt = Nothing, blackDownAt = Nothing
  , fiftyMoves = fifty, threefold = three, history = [key p] }

-- | The game after a move; Nothing when the move is not legal or the game is over.
play :: Game -> Move -> Maybe Game
play g m
  | result g /= Ongoing || m `notElem` legalMoves (position g) = Nothing
  | otherwise = Just (judge (testsChange (position g) p)
      g { position = p, ply = ply g + 1, repetitions = countIf (== now) positions, history = positions })
  where
    p = afterMove (position g) m
    now = key p
    -- A position before a capture or a pawn move can never come back.
    positions = now : if halfmove p == 0 then [] else history g

-- | May the player to move claim a draw (the 50-move rule or threefold repetition)?
canClaim :: Game -> Bool
canClaim g = result g == Ongoing && (halfmove (position g) >= 100 || repetitions g >= 3)

-- | The result if the flag of White (True) or Black falls now, or, with the last flag, that side
-- resigns.
verdict :: Game -> Bool -> Bool -> Result
verdict g white resigns
  | result g /= Ongoing           = result g
  | isJust (downAt g (not white)) = if resigns then DrawOnResignation else DrawOnTime   -- the opponent can never mate
  | white                         = if resigns then BlackByResignation else BlackOnTime
  | otherwise                     = if resigns then WhiteByResignation else WhiteOnTime
