-- Tests Mateless.hs on ../positions.tsv, ../games.tsv and ../perft.tsv:
--   ghc -O2 -o test Test.hs && ./test [the folder of the three files]
module Main (main) where

import Control.Monad (unless)
import Data.Char (ord)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (IOMode(ReadMode), hGetContents, hSetEncoding, openFile, utf8)

import Mateless

-- | One answer against the file's: what is wrong, if anything is.
check :: String -> String -> String -> String -> [String]
check fen what expected got =
  ["wrong: " ++ fen ++ ": " ++ what ++ ": expected " ++ expected ++ ", got " ++ got | expected /= got]

splitOn :: Char -> String -> [String]
splitOn c text = case break (== c) text of
  (field, _ : rest) -> field : splitOn c rest
  (field, [])       -> [field]

-- | What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock.
readAs :: Position -> IO String
readAs p = do
  squares <- castlingRooks p
  ep <- enPassantSquare p
  clock <- halfmoveClock p
  let files = concat (zipWith letter [0 :: Int ..] squares)
  return (unwords [if null files then "-" else files, maybe "-" name ep, show clock])
  where
    letter i = maybe "" (\sq -> [(if i < 2 then "ABCDEFGH" else "abcdefgh") !! (sq `mod` 8)])
    name sq = ("abcdefgh" !! (sq `mod` 8)) : show (sq `div` 8 + 1)

proofAs :: Proof -> String
proofAs proof
  | proofProven proof /= (proofReason proof <= RULES) = "proven and reason disagree"
  | otherwise = reasonNames !! proofReason proof ++ " " ++ show (proofMoves proof)

-- | Plays the move the file writes as e2e4 or e7e8q.
playText :: Game -> String -> IO Bool
playText g m = play g (square m) (square (drop 2 m)) (case drop 4 m of { "q" -> QUEEN; "r" -> ROOK; "b" -> BISHOP; "n" -> KNIGHT; _ -> 0 })
  where square s = ord (head s) - ord 'a' + 8 * (ord (s !! 1) - ord '1')

testPosition :: Search -> [String] -> IO [String]
testPosition search f = readFen (take 1 mode == ["strict"]) fen >>= either (return . check fen "read" (f !! 2)) (\p -> do
  text <- readAs p
  answers <- mapM (\(side, expected) -> do
    proof <- cannotBeMated search p (side == "White")@RULE@
    return (check fen side expected (proofAs proof))) (zip ["White", "Black"] (drop 3 f))
  return (check fen "read" (f !! 2) text ++ concat answers))
  where
    fen = head f
    mode = words (f !! 1)@FULL@   -- "loose 150": asked under the 75-move rule
    moveRule = sum (map read (drop 1 mode))@END@

testGame :: [String] -> IO [String]
testGame f = readFen True fen >>= either (return . check fen "read" "a position") (\p -> do
  g <- newGame p (take 2 (f !! 1) == "50") (last (f !! 1) == '3')
  let moves = if f !! 2 == "-" then [] else words (f !! 2)
      note = do { n <- repetitions g; claim <- canClaim g; return (show n, if claim then '1' else '0') }
  wrongly <- playText g "a1a1"
  first <- note
  steps <- mapM (\m -> do { ok <- playText g m; now <- note; return (ok, now) }) moves
  end <- result g
  left <- position g >>= legalMoves
  late <- if end /= ONGOING && not (null left) then play g (head left `mod` 64) (head left `div` 64 `mod` 64) 0 else return False
  let notes = first : map snd steps
  white <- downAt g True
  black <- downAt g False
  onTime <- verdict g True False
  resigned <- verdict g False True
  return (["wrong: " ++ fen ++ ": a1a1 was played" | wrongly]
    ++ ["wrong: " ++ fen ++ ": a move was refused" | not (all fst steps)]
    ++ ["wrong: " ++ fen ++ ": a move after the end was played" | late]
    ++ check fen "repetitions" (f !! 3) (concatMap fst notes)
    ++ check fen "claims" (f !! 4) (map snd notes)
    ++ check fen "result" (f !! 5) (resultNames !! end)
    ++ check fen "White down at" (f !! 6) (show white)
    ++ check fen "Black down at" (f !! 7) (show black)
    ++ check fen "White's flag falls" (f !! 8) (resultNames !! onTime)
    ++ check fen "Black resigns" (f !! 9) (resultNames !! resigned)))
  where fen = head f

testPerft :: [String] -> IO [String]
testPerft f = readFen False (head f) >>= either (return . check (head f) "read" "a position") (\p -> do
  n <- perft p (read (f !! 1))
  return (check (head f) "perft" (f !! 2) (show n)))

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
  search <- newSearch
  a <- mapM (testPosition search) positions
  b <- mapM testGame games
  c <- mapM testPerft perfts
  let wrong = concat (a ++ b ++ c)
  mapM_ putStrLn (take 10 wrong)
  putStrLn ("haskell: " ++ show (length positions) ++ " positions, " ++ show (length games) ++ " games, "
    ++ show (length perfts) ++ " perfts, " ++ show (length wrong) ++ " wrong")
  unless (null wrong) exitFailure
