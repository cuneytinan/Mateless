-- Tests Arbiter.hs on ../positions.tsv, ../games.tsv and ../perft.tsv:
--   ghc -O2 -o test Test.hs && ./test [the folder of the three files]
module Main (main) where

import Control.Monad (unless)
import Data.Char (ord, toLower)
import Data.Maybe (catMaybes, isJust)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (IOMode(ReadMode), hGetContents, hSetEncoding, openFile, utf8)

import Arbiter

-- | One answer against the file's: what is wrong, if anything is.
check :: String -> String -> String -> String -> [String]
check fen what expected got =
  ["wrong: " ++ fen ++ ": " ++ what ++ ": expected " ++ expected ++ ", got " ++ got | expected /= got]

splitOn :: Char -> String -> [String]
splitOn c text = case break (== c) text of
  (field, _ : rest) -> field : splitOn c rest
  (field, [])       -> [field]

-- | What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
readAs :: Position -> String
readAs p = unwords [if null files then "-" else files, maybe "-" name (enPassant p), show (halfmove p)]
  where
    files = concat (zipWith letter [0 :: Int ..] (rooks p))
    letter i = maybe "" (\sq -> [(if i < 2 then "ABCDEFGH" else "abcdefgh") !! (sq `mod` 8)])
    name sq = ("abcdefgh" !! (sq `mod` 8)) : show (sq `div` 8 + 1)

proofAs :: Proof -> String
proofAs proof
  | proven proof == (reason proof `elem` [Mate, Horizon, Budget]) = "proven and reason disagree"
  | otherwise = map toLower (show (reason proof)) ++ " " ++ show (nodes proof)

readMove :: String -> Move
readMove m = Move (square m) (square (drop 2 m)) (if length m > 4 then Just (m !! 4) else Nothing)
  where square s = ord (head s) - ord 'a' + 8 * (ord (s !! 1) - ord '1')

testPosition :: [String] -> [String]
testPosition f = case readFen (take 1 mode == ["strict"]) fen of
  Left why -> check fen "read" (f !! 2) why
  Right p  -> check fen "read" (f !! 2) (readAs p)
    ++ concat [ check fen side expected (proofAs (cannotBeMated p (side == "White") moveRule))
              | (side, expected) <- zip ["White", "Black"] (drop 3 f) ]
  where
    fen = head f
    mode = words (f !! 1)   -- "loose 150": asked under the 75-move rule
    moveRule = sum (map read (drop 1 mode))

testGame :: [String] -> [String]
testGame f = case readFen True fen of
  Left why -> check fen "read" "a position" why
  Right p ->
    let start = newGame (take 2 (f !! 1) == "50") (last (f !! 1) == '3') p
        moves = if f !! 2 == "-" then [] else words (f !! 2)
        played = scanl (\g m -> g >>= (`play` readMove m)) (Just start) moves
        games = catMaybes played
        end = last games
        down white = maybe "-1" show (downAt end white)
    in ["wrong: " ++ fen ++ ": a1a1 was played" | isJust (play start (readMove "a1a1"))]
       ++ ["wrong: " ++ fen ++ ": a move was refused" | length games < length played]
       ++ [ "wrong: " ++ fen ++ ": a move after the end was played" | show (result end) /= "ongoing"
          , any (isJust . play end) (legalMoves (position end)) ]
       ++ check fen "repetitions" (f !! 3) (concatMap (show . repetitions) games)
       ++ check fen "claims" (f !! 4) (map (\g -> if canClaim g then '1' else '0') games)
       ++ check fen "result" (f !! 5) (show (result end))
       ++ check fen "White down at" (f !! 6) (down True)
       ++ check fen "Black down at" (f !! 7) (down False)
       ++ check fen "White's flag falls" (f !! 8) (show (verdict end True False))
       ++ check fen "Black resigns" (f !! 9) (show (verdict end False True))
  where fen = head f

testPerft :: [String] -> [String]
testPerft f = check (head f) "perft" (f !! 2) (either id (\p -> show (perft p (read (f !! 1)))) (readFen False (head f)))

main :: IO ()
main = do
  args <- getArgs
  let folder = if null args then ".." else head args
      -- the lines of a file that are not comments, cut at their tabs
      readLines name = do
        file <- openFile (folder ++ "/" ++ name) ReadMode
        hSetEncoding file utf8
        text <- hGetContents file
        return [splitOn '\t' line | line <- lines text, take 1 line `notElem` ["", "#"]]
  positions <- readLines "positions.tsv"
  games <- readLines "games.tsv"
  perfts <- readLines "perft.tsv"
  let wrong = concatMap testPosition positions ++ concatMap testGame games ++ concatMap testPerft perfts
  mapM_ putStrLn (take 10 wrong)
  putStrLn ("haskell: " ++ show (length positions) ++ " positions, " ++ show (length games) ++ " games, "
    ++ show (length perfts) ++ " perfts, " ++ show (length wrong) ++ " wrong")
  unless (null wrong) exitFailure
