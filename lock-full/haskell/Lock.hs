{-# LANGUAGE NondecreasingIndentation, PatternSynonyms, Strict, FlexibleContexts #-}
{-# OPTIONS_GHC -O2 -msse4.2 #-}
-- | Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
-- pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
-- integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
module Lock (Pieces (..), fromFen, cannotBeMated, neverMated, locked, stalematedFlagged) where

import Data.Array.Base (IArray, unsafeAt)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits (complement, countTrailingZeros, popCount, unsafeShiftL, unsafeShiftR, xor, (.&.), (.|.))
import Data.Char (ord)
import Foreign (Ptr, Word64, Word8, allocaBytes, peekElemOff, pokeElemOff, withArrayLen)
import System.IO.Unsafe (unsafeDupablePerformIO)

lsb :: Word64 -> Int
lsb = countTrailingZeros
count :: Word64 -> Int
count = popCount

-- The numbers in memory.
get64 :: Ptr Word64 -> Int -> IO Word64
get64 = peekElemOff
put64 :: Ptr Word64 -> Int -> Word64 -> IO ()
put64 = pokeElemOff
getByte :: Ptr Word8 -> Int -> IO Int
getByte p i = do { b <- peekElemOff p i; pure (fromIntegral b) }
-- A row of numbers that never changes.
table :: [Int] -> UArray Int Int
table a = listArray (0, length a - 1) a
at :: IArray UArray a => UArray Int a -> Int -> a
at = unsafeAt
{-# INLINE at #-}

-- ==== 1. What the lock detector reads ====

-- | What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
data Pieces = Pieces {
  whitePawns :: !Word64,
  blackPawns :: !Word64,
  whiteKing :: !Word64,
  blackKing :: !Word64,
  whiteBishops :: !Word64,
  blackBishops :: !Word64,
  whiteKnights :: !Word64,
  blackKnights :: !Word64,
  whiteRooks :: !Word64,
  blackRooks :: !Word64,
  whiteQueens :: !Word64,
  blackQueens :: !Word64,
  whiteToMove :: !Bool,
  enPassant :: !Bool,   -- the side to move can capture en passant
  whiteCastles :: !Bool,   -- White has a castling right (its king and that rook in place)
  blackCastles :: !Bool
  }
noPieces :: Pieces
noPieces = Pieces 0 0 0 0 0 0 0 0 0 0 0 0 False False False False

-- ==== 2. Pieces, colours, squares ====

-- A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
pattern BLACK, WHITE :: Int
pattern BLACK = 0
pattern WHITE = 8
pattern PAWN, KING, QUEEN, KNIGHT, ROOK, BISHOP :: Int
pattern PAWN = 1
pattern KING = 2
pattern QUEEN = 3
pattern KNIGHT = 4
pattern ROOK = 5
pattern BISHOP = 6
pattern NO_SQUARE :: Int
pattern NO_SQUARE = -1

-- ==== 3. Bitboards ====

everySquare :: Word64
everySquare = 0xFFFFFFFFFFFFFFFF
fileA :: Word64
fileA = 0x0101010101010101
fileH :: Word64
fileH = 0x8080808080808080
fileAb :: Word64
fileAb = 0x0303030303030303
fileGh :: Word64
fileGh = 0xC0C0C0C0C0C0C0C0
rank1 :: Word64
rank1 = 0xFF
rank3 :: Word64
rank3 = 0x0000000000FF0000
rank6 :: Word64
rank6 = 0x0000FF0000000000
rank8 :: Word64
rank8 = 0xFF00000000000000
darkSquares :: Word64   -- a1 is dark
darkSquares = 0xAA55AA55AA55AA55
bit :: Int -> Word64
bit sq =
  1 `unsafeShiftL` sq
{-# INLINE bit #-}

several :: Word64 -> Bool
several w =
  (w .&. (w - 1)) /= 0
{-# INLINE several #-}

-- The two squares beside every square of the set.
sideways :: Word64 -> Word64
sideways w =
  ((w `unsafeShiftL` 1) .&. complement fileA) .|. ((w `unsafeShiftR` 1) .&. complement fileH)
{-# INLINE sideways #-}

sideways2 :: Word64 -> Word64
sideways2 w =
  ((w `unsafeShiftL` 2) .&. complement fileAb) .|. ((w `unsafeShiftR` 2) .&. complement fileGh)
{-# INLINE sideways2 #-}

north :: Word64 -> Word64
north w =
  w `unsafeShiftL` 8
{-# INLINE north #-}

south :: Word64 -> Word64
south w =
  w `unsafeShiftR` 8
{-# INLINE south #-}

-- Every square of the set and its eight neighbours.
zone :: Word64 -> Word64
zone w =
  let v = w .|. (w `unsafeShiftL` 8) .|. (w `unsafeShiftR` 8) in
  v .|. sideways v
{-# INLINE zone #-}

-- The four diagonal neighbours of every square of the set.
diagonal :: Word64 -> Word64
diagonal w =
  sideways ((w `unsafeShiftL` 8) .|. (w `unsafeShiftR` 8))
{-# INLINE diagonal #-}

-- What pawns attack: White's north, Black's south.
pawnHits :: Word64 -> Bool -> Word64
pawnHits p white =
  if white then sideways (p `unsafeShiftL` 8) else sideways (p `unsafeShiftR` 8)
{-# INLINE pawnHits #-}

-- One step the way a side's pawns go.
ahead :: Word64 -> Bool -> Word64
ahead p white =
  if white then p `unsafeShiftL` 8 else p `unsafeShiftR` 8
{-# INLINE ahead #-}

-- The squares a knight and a king step to.
knightFrom :: UArray Int Word64
knightFrom = listArray (0, 63) [
  0x0000000000020400, 0x0000000000050800, 0x00000000000A1100, 0x0000000000142200, 0x0000000000284400,
  0x0000000000508800, 0x0000000000A01000, 0x0000000000402000, 0x0000000002040004, 0x0000000005080008,
  0x000000000A110011, 0x0000000014220022, 0x0000000028440044, 0x0000000050880088, 0x00000000A0100010,
  0x0000000040200020, 0x0000000204000402, 0x0000000508000805, 0x0000000A1100110A, 0x0000001422002214,
  0x0000002844004428, 0x0000005088008850, 0x000000A0100010A0, 0x0000004020002040, 0x0000020400040200,
  0x0000050800080500, 0x00000A1100110A00, 0x0000142200221400, 0x0000284400442800, 0x0000508800885000,
  0x0000A0100010A000, 0x0000402000204000, 0x0002040004020000, 0x0005080008050000, 0x000A1100110A0000,
  0x0014220022140000, 0x0028440044280000, 0x0050880088500000, 0x00A0100010A00000, 0x0040200020400000,
  0x0204000402000000, 0x0508000805000000, 0x0A1100110A000000, 0x1422002214000000, 0x2844004428000000,
  0x5088008850000000, 0xA0100010A0000000, 0x4020002040000000, 0x0400040200000000, 0x0800080500000000,
  0x1100110A00000000, 0x2200221400000000, 0x4400442800000000, 0x8800885000000000, 0x100010A000000000,
  0x2000204000000000, 0x0004020000000000, 0x0008050000000000, 0x00110A0000000000, 0x0022140000000000,
  0x0044280000000000, 0x0088500000000000, 0x0010A00000000000, 0x0020400000000000]
kingFrom :: UArray Int Word64
kingFrom = listArray (0, 63) [
  0x0000000000000302, 0x0000000000000705, 0x0000000000000E0A, 0x0000000000001C14, 0x0000000000003828,
  0x0000000000007050, 0x000000000000E0A0, 0x000000000000C040, 0x0000000000030203, 0x0000000000070507,
  0x00000000000E0A0E, 0x00000000001C141C, 0x0000000000382838, 0x0000000000705070, 0x0000000000E0A0E0,
  0x0000000000C040C0, 0x0000000003020300, 0x0000000007050700, 0x000000000E0A0E00, 0x000000001C141C00,
  0x0000000038283800, 0x0000000070507000, 0x00000000E0A0E000, 0x00000000C040C000, 0x0000000302030000,
  0x0000000705070000, 0x0000000E0A0E0000, 0x0000001C141C0000, 0x0000003828380000, 0x0000007050700000,
  0x000000E0A0E00000, 0x000000C040C00000, 0x0000030203000000, 0x0000070507000000, 0x00000E0A0E000000,
  0x00001C141C000000, 0x0000382838000000, 0x0000705070000000, 0x0000E0A0E0000000, 0x0000C040C0000000,
  0x0003020300000000, 0x0007050700000000, 0x000E0A0E00000000, 0x001C141C00000000, 0x0038283800000000,
  0x0070507000000000, 0x00E0A0E000000000, 0x00C040C000000000, 0x0302030000000000, 0x0705070000000000,
  0x0E0A0E0000000000, 0x1C141C0000000000, 0x3828380000000000, 0x7050700000000000, 0xE0A0E00000000000,
  0xC040C00000000000, 0x0203000000000000, 0x0507000000000000, 0x0A0E000000000000, 0x141C000000000000,
  0x2838000000000000, 0x5070000000000000, 0xA0E0000000000000, 0x40C0000000000000]

-- Every square bishops (rooks) on the squares of `from` attack, with the board occupied as occ.
bishopsSee :: Word64 -> Word64 -> Word64
bishopsSee from occ =
  let open_ = complement occ in
  let
    loop1 seen ne nw se sw =
      if (ne .|. nw .|. se .|. sw) /= 0 then
        let ne1 = (ne `unsafeShiftL` 9) .&. complement fileA in
        let nw1 = (nw `unsafeShiftL` 7) .&. complement fileH in
        let se1 = (se `unsafeShiftR` 7) .&. complement fileA in
        let sw1 = (sw `unsafeShiftR` 9) .&. complement fileH in
        let seen1 = seen .|. ne1 .|. nw1 .|. se1 .|. sw1 in
        let ne2 = ne1 .&. open_ in
        let nw2 = nw1 .&. open_ in
        let se2 = se1 .&. open_ in
        let sw2 = sw1 .&. open_ in
        loop1 seen1 ne2 nw2 se2 sw2
      else seen
   in
  let seen2 = loop1 0 from from from from in
  seen2

rooksSee :: Word64 -> Word64 -> Word64
rooksSee from occ =
  let open_ = complement occ in
  let
    loop1 seen n s e w =
      if (n .|. s .|. e .|. w) /= 0 then
        let n1 = n `unsafeShiftL` 8 in
        let s1 = s `unsafeShiftR` 8 in
        let e1 = (e `unsafeShiftL` 1) .&. complement fileA in
        let w1 = (w `unsafeShiftR` 1) .&. complement fileH in
        let seen1 = seen .|. n1 .|. s1 .|. e1 .|. w1 in
        let n2 = n1 .&. open_ in
        let s2 = s1 .&. open_ in
        let e2 = e1 .&. open_ in
        let w2 = w1 .&. open_ in
        loop1 seen1 n2 s2 e2 w2
      else seen
   in
  let seen2 = loop1 0 from from from from in
  seen2

bishopFrom :: Int -> Word64 -> Word64
bishopFrom sq occ =
  bishopsSee (bit sq) occ

rookFrom :: Int -> Word64 -> Word64
rookFrom sq occ =
  rooksSee (bit sq) occ

-- Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
slidersOn :: Int -> Word64 -> Word64 -> Word64 -> Word64
slidersOn sq occ bishops rooks =
  let seen = if bishops /= 0 then bishopFrom sq occ .&. bishops else 0 in
  let seen1 = if rooks /= 0 then seen .|. (rookFrom sq occ .&. rooks) else seen in
  seen1

snipersOn :: Int -> Word64 -> Word64 -> Word64
snipersOn sq bishops rooks =
  slidersOn sq 0 bishops rooks

-- The squares strictly between a and b on one line, and the whole line through them.
squaresBetween :: Int -> Int -> Word64
squaresBetween a b =
  let slant = bishopFrom a (bit b) in
  if (slant .&. bit b) /= 0 then slant .&. bishopFrom b (bit a) else
  rookFrom a (bit b) .&. rookFrom b (bit a)

lineThrough :: Int -> Int -> Word64
lineThrough a b =
  let slant = bishopFrom a 0 in
  (if (slant .&. bit b) /= 0 then slant .&. bishopFrom b 0 else rookFrom a 0 .&. rookFrom b 0) .|. bit a .|. bit b

-- ==== 4. Attacks ====

-- Every square colour `by` attacks, or defends, with the board occupied as occ.
attacksOf :: Ptr Word64 -> Int -> Word64 -> IO Word64
attacksOf bb by occ = do
  t1 <- get64 bb (by .|. PAWN)
  t2 <- get64 bb (by .|. KING)
  let a = pawnHits t1 (by == WHITE) .|. at kingFrom (lsb t2)
  n <- get64 bb (by .|. KNIGHT)
  a2 <- if n /= 0 then do
      let one = sideways n
      let two = sideways2 n
      let a1 = a .|. (one `unsafeShiftL` 16) .|. (one `unsafeShiftR` 16) .|. (two `unsafeShiftL` 8) .|. (two `unsafeShiftR` 8)
      pure a1
    else pure a
  t4 <- get64 bb (by .|. ROOK)
  t5 <- get64 bb (by .|. QUEEN)
  let r = t4 .|. t5
  t6 <- get64 bb (by .|. BISHOP)
  t7 <- get64 bb (by .|. QUEEN)
  let b = t6 .|. t7
  let a3 = if r /= 0 then a2 .|. rooksSee r occ else a2
  let a4 = if b /= 0 then a3 .|. bishopsSee b occ else a3
  pure a4

-- ==== 5. The static tests: the sides that can never be mated ====

-- The side asked about is the one that is to be proven unable to be mated (the flagged side); the
-- other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
-- these bits.
pattern ASK_WHITE, ASK_BLACK, ASK_BOTH :: Int
pattern ASK_WHITE = 1
pattern ASK_BLACK = 2
pattern ASK_BOTH = 3
askBit :: Int -> Int
askBit colour =
  if colour == WHITE then ASK_WHITE else ASK_BLACK
{-# INLINE askBit #-}

-- The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
-- bitboards, the side to move and the en passant square; it plays no move.

-- What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
-- squares where its king's second flight rule does not count (its twin bishops may stand there).
data Census = Census {
  censusWp :: !Word64,
  censusBp :: !Word64,
  censusWk :: !Word64,
  censusBk :: !Word64,
  censusWb :: !Word64,
  censusBb :: !Word64,
  censusWTwin :: !Word64,
  censusBTwin :: !Word64,
  censusSide :: !Int
  }
noCensus :: Census
noCensus = Census 0 0 0 0 0 0 0 0 0

-- What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
-- and the squares that boxed men hold.
data Reach = Reach {
  reachWCone :: !Word64,
  reachBCone :: !Word64,
  reachWKing :: !Word64,
  reachBKing :: !Word64,
  reachWBish :: !Word64,
  reachBBish :: !Word64,
  reachBoxed :: !Word64
  }
noReach :: Reach
noReach = Reach 0 0 0 0 0 0 0

-- Every square reachable from g by steps north (south) through squares of p, in three shifts.
fillNorth :: Word64 -> Word64 -> Word64
fillNorth g p =
  let a = g .|. (p .&. (g `unsafeShiftL` 8)) in
  let q = p .&. (p `unsafeShiftL` 8) in
  let b = a .|. (q .&. (a `unsafeShiftL` 16)) in
  let r = q .&. (q `unsafeShiftL` 16) in
  b .|. (r .&. (b `unsafeShiftL` 32))
{-# INLINE fillNorth #-}

fillSouth :: Word64 -> Word64 -> Word64
fillSouth g p =
  let a = g .|. (p .&. (g `unsafeShiftR` 8)) in
  let q = p .&. (p `unsafeShiftR` 8) in
  let b = a .|. (q .&. (a `unsafeShiftR` 16)) in
  let r = q .&. (q `unsafeShiftR` 16) in
  b .|. (r .&. (b `unsafeShiftR` 32))
{-# INLINE fillSouth #-}

-- The king's reach from k through the squares of m.
fillKing :: Word64 -> Word64 -> Word64
fillKing k m =
  let notA = m .&. complement fileA in
  let notH = m .&. complement fileH in
  let
    loop1 last_ w =
      if w /= last_ then
        let v = w .|. (w `unsafeShiftL` 8) .|. (w `unsafeShiftR` 8) in
        let w1 = w .|. (v .&. m) .|. ((v `unsafeShiftL` 1) .&. notA) .|. ((v `unsafeShiftR` 1) .&. notH) in
        loop1 w w1
      else w
   in
  let w2 = loop1 0 k in
  w2
{-# INLINE fillKing #-}

-- The bishops' reach from b through the squares of m.
fillBishops :: Word64 -> Word64 -> Word64
fillBishops b m =
  let notA = m .&. complement fileA in
  let notH = m .&. complement fileH in
  let
    loop1 last_ w =
      if w /= last_ then
        let v = (w `unsafeShiftL` 8) .|. (w `unsafeShiftR` 8) in
        let w1 = w .|. ((v `unsafeShiftL` 1) .&. notA) .|. ((v `unsafeShiftR` 1) .&. notH) in
        loop1 w w1
      else w
   in
  let w2 = loop1 0 b in
  w2
{-# INLINE fillBishops #-}

-- The squares a man of either side can take on: its king's reach, and on along the pawns' files.
takesSouth :: Word64 -> Word64 -> Word64
takesSouth t wall =
  t .|. south (fillSouth (t .&. complement wall) (complement wall))
{-# INLINE takesSouth #-}

takesNorth :: Word64 -> Word64 -> Word64
takesNorth t wall =
  t .|. north (fillNorth (t .&. complement wall) (complement wall))
{-# INLINE takesNorth #-}

-- Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
-- at most one; the king squares where it may not be used.
twinSquares :: Word64 -> Word64
twinSquares b =
  let dark = b .&. darkSquares in
  let light = b .&. complement darkSquares in
  (if several dark then complement darkSquares else 0) .|. (if several light then darkSquares else 0)
{-# INLINE twinSquares #-}

takeCensus :: Ptr Word64 -> Int -> Census -> IO Census
takeCensus b side c = do
  t1 <- get64 b (WHITE .|. PAWN)
  t2 <- get64 b (BLACK .|. PAWN)
  t3 <- get64 b (WHITE .|. KING)
  t4 <- get64 b (BLACK .|. KING)
  t5 <- get64 b (WHITE .|. BISHOP)
  t6 <- get64 b (BLACK .|. BISHOP)
  let c1 = c { censusSide = side, censusWp = t1, censusBp = t2, censusWk = t3, censusBk = t4, censusWb = t5, censusBb = t6 }
  let c2 = c1 { censusWTwin = twinSquares (censusWb c1) }
  let c3 = c2 { censusBTwin = twinSquares (censusBb c2) }
  pure c3
{-# INLINE takeCensus #-}

-- The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
-- ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
-- where the mater's king can; twins: where the second flight rule does not count.
netCatches :: Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Bool
netCatches hits king bishops cone mater boxed twins =
  let free_ = complement (cone .|. boxed .|. zone mater .|. hits) in
  let spare = free_ .&. complement bishops in
  let two = (north free_ .|. south free_) .&. sideways free_ .&. complement twins in
  (hits .&. king .&. complement (sideways spare .|. north spare .|. south spare .|. two)) /= 0
{-# INLINE netCatches #-}

-- Of the sides in ask, those whose king the net can catch.
netLeaksTo :: Census -> Reach -> Int -> Int
netLeaksTo c s ask =
  let leaks1 = if (ask .&. ASK_WHITE) /= 0 then
        let hits = diagonal (reachBBish s) .|. sideways (south (reachBCone s)) in
        if netCatches hits (reachWKing s) (reachWBish s) (reachWCone s) (reachBKing s) (reachBoxed s) (censusWTwin c) then
          let leaks = 0 .|. ASK_WHITE in
          leaks
        else 0
      else 0 in
  let leaks3 = if (ask .&. ASK_BLACK) /= 0 then
        let hits1 = diagonal (reachWBish s) .|. sideways (north (reachWCone s)) in
        if netCatches hits1 (reachBKing s) (reachBBish s) (reachBCone s) (reachWKing s) (reachBoxed s) (censusBTwin c) then
          let leaks2 = leaks1 .|. ASK_BLACK in
          leaks2
        else leaks1
      else leaks1 in
  leaks3
{-# INLINE netLeaksTo #-}

-- Can a pawn promote, or a pawn capture a pawn?
pawnsBreak :: Word64 -> Word64 -> Bool
pawnsBreak wCone bCone =
  ((wCone .&. rank8) .|. (bCone .&. rank1) .|. (north (sideways wCone) .&. bCone)) /= 0
{-# INLINE pawnsBreak #-}

-- The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
-- square (0: none), and the level fails if it can move after all.

-- The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
-- ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
-- enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
-- `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
-- squares it can never step to; block: squares a bishop's line never crosses.
diagonalMeets :: Int -> Word64 -> Word64 -> Bool
diagonalMeets from block squares =
  (bishopFrom from block .&. squares) /= 0

stalemateGuard :: Word64 -> Word64 -> Word64 -> Word64 -> Bool -> Word64 -> Word64
stalemateGuard taken reach shut enemyKing enemyBishops block =
  let
    loop1 taken1 guard =
      if taken1 /= 0 then
        let sq = lsb taken1 in
        let pawn = bit sq in
        let near = at kingFrom sq in
        let from = near .&. enemyKing in
        let kings = reach .&. complement (near .|. pawn) in
        let closed = shut .|. near .|. pawn in
        let taken2 = taken1 .&. (taken1 - 1) in
        let
          loop2 kings1 held =
            if kings1 /= 0 && held then
              let k = lsb kings1 in
              let kings2 = kings1 .&. (kings1 - 1) in
              if (at kingFrom k .&. complement closed) /= 0 then loop2 kings2 False else if enemyBishops && diagonalMeets k (block .|. pawn) from then loop2 kings2 False else loop2 kings2 held
            else held
         in
        let held1 = loop2 kings True in
        if held1 then
          let guard1 = guard .|. pawn in
          loop1 taken2 guard1
        else loop1 taken2 guard
      else guard
   in
  let guard2 = loop1 taken 0 in
  guard2

-- The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
-- squares it can step to: those, or its own square when the rule does not apply (no step at all, a
-- pawn that can take the checking one, a bishop on the board).
checkSeed :: Census -> Word64
checkSeed c =
  let white = censusSide c == WHITE in
  let king = if white then censusWk c else censusBk c in
  let enemy = if white then censusBk c else censusWk c in
  let own = if white then censusWp c else censusBp c in
  let pawns = if white then censusBp c else censusWp c in
  if (censusWb c .|. censusBb c) /= 0 then king else
  let checking = pawnHits king white .&. pawns in
  if checking == 0 then king else
  let steps = at kingFrom (lsb king) .&. complement own .&. complement (pawnHits pawns (not white)) .&. complement (at kingFrom (lsb enemy)) in
  if steps == 0 || (pawnHits checking (not white) .&. own) /= 0 then king else
  steps
{-# INLINE checkSeed #-}

-- One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
-- -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
-- structure leaks whichever side is asked about, otherwise the sets the net reads.
lockLevel :: Census -> Word64 -> (Bool, Reach)
lockLevel c frozen =
  let out = noReach in
  let wp = censusWp c in
  let bp = censusBp c in
  let wk = censusWk c in
  let bk = censusBk c in
  let whiteFrozen = frozen == wk in
  let blackFrozen = frozen == bk in
  if pawnsBreak (fillNorth wp (complement ((bp .&. complement wk) .|. frozen))) (fillSouth bp (complement ((wp .&. complement bk) .|. frozen))) then (False, out) else
  let nearWhite = if whiteFrozen then zone wk else 0 in
  let nearBlack = if blackFrozen then zone bk else 0 in
  let wSeed = if frozen == 0 && censusSide c == WHITE then checkSeed c else wk in
  let bSeed = if frozen == 0 && censusSide c == BLACK then checkSeed c else bk in
  let wWall = everySquare in
  let bWall = everySquare in
  let wGuard = everySquare in
  let bGuard = everySquare in
  let
    next1 wFixed bFixed wKing bKing wWall1 bWall1 wGuard1 bGuard1 =
      let (wKing2, bKing2) = if (wGuard1 .|. bGuard1) /= 0 then
            let wOpen = complement (wFixed .|. sideways (south bFixed) .|. nearBlack .|. (bp .&. bGuard1)) in
            let bOpen = complement (bFixed .|. sideways (north wFixed) .|. nearWhite .|. (wp .&. wGuard1)) in
            let wKing1 = fillKing wSeed wOpen in
            let bKing1 = fillKing bSeed bOpen in
            (wKing1, bKing1)
          else (wKing, bKing) in
      let wCone = fillNorth wp (complement bWall1) in
      let bCone = fillSouth bp (complement wWall1) in
      let wBish = censusWb c in
      let bBish = censusBb c in
      if pawnsBreak wCone bCone then (False, out) else
      let
        next2 wBish1 bBish1 =
          let out1 = out { reachWCone = wCone, reachBCone = bCone, reachWKing = wKing2, reachBKing = bKing2, reachWBish = wBish1, reachBBish = bBish1, reachBoxed = 0 } in
          (True, out1)
       in
      if (wBish .|. bBish) /= 0 then
        let open_ = complement (wFixed .|. bFixed) in
        let wBish2 = fillBishops wBish open_ in
        let bBish2 = fillBishops bBish open_ in
        if ((diagonal wBish2 .&. bCone) .|. (diagonal bBish2 .&. wCone)) /= 0 then
          (False, out)   -- a bishop meets a pawn's path
        else
        next2 wBish2 bBish2
      else next2 wBish bBish
    loop1 wFixed1 bFixed1 wKing3 bKing3 wTake bTake wWall2 bWall2 wGuard2 bGuard2 changed =
      if changed then
        let wWall3 = (wp .&. complement (bTake .&. complement wGuard2)) .|. frozen in
        let bWall3 = (bp .&. complement (wTake .&. complement bGuard2)) .|. frozen in
        let wf = wFixed1 .&. wWall3 .&. south (bWall3 .|. wFixed1) in
        let bf = bFixed1 .&. bWall3 .&. north (wWall3 .|. bFixed1) in
        if wWall3 == wWall2 && bWall3 == bWall2 && wf == wFixed1 && bf == bFixed1 then next1 wFixed1 bFixed1 wKing3 bKing3 wWall3 bWall3 wGuard2 bGuard2 else
        let bHits = sideways (south bf) in
        let wHits = sideways (north wf) in
        let wOpen1 = complement (wf .|. bHits .|. nearBlack) in
        let bOpen1 = complement (bf .|. wHits .|. nearWhite) in
        let w = fillKing wKing3 wOpen1 in
        let b = fillKing bKing3 bOpen1 in
        if (whiteFrozen && w /= wk) || (blackFrozen && b /= bk) then
          (False, out)   -- the frozen king can move
        else
        let bt = takesSouth (bTake .|. b) bWall3 in
        let wt = takesNorth (wTake .|. w) wWall3 in
        let block = wf .|. bf in
        let wTaken = wp .&. bt .&. wf in
        let bTaken = bp .&. wt .&. bf in
        let wg = if censusWb c == 0 && wTaken /= 0 && wp == wf then stalemateGuard wTaken w (wf .|. bHits) b (censusBb c /= 0) block else 0 in
        let bg = if censusBb c == 0 && bTaken /= 0 && bp == bf then stalemateGuard bTaken b (bf .|. wHits) w (censusWb c /= 0) block else 0 in
        let changed1 = wg /= wGuard2 || bg /= bGuard2 || wf /= wFixed1 || bf /= bFixed1 || w /= wKing3 || b /= bKing3 || bt /= bTake || wt /= wTake in
        loop1 wf bf w b wt bt wWall3 bWall3 wg bg changed1
      else next1 wFixed1 bFixed1 wKing3 bKing3 wWall2 bWall2 wGuard2 bGuard2
   in
  loop1 wp bp wSeed bSeed wSeed bSeed wWall bWall wGuard bGuard True

-- Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
-- them: the reachable positions fall into three families by what the pair has done: A, neither has
-- moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
-- one does. With k pairs there are 3^k families, each started from the ones a step before it.
pattern MAX_PAIRS :: Int
pattern MAX_PAIRS = 3

-- A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
-- squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
data Family = Family {
  familyWp :: !Word64,
  familyBp :: !Word64,
  familyWall :: !Word64,
  familyWKing :: !Word64,
  familyBKing :: !Word64,
  familyWTake :: !Word64,
  familyBTake :: !Word64,
  familyWBish :: !Word64,
  familyBBish :: !Word64,
  familyWCone :: !Word64,
  familyBCone :: !Word64,
  familyWFixed :: !Word64,
  familyBFixed :: !Word64
  }
noFamily :: Family
noFamily = Family 0 0 0 0 0 0 0 0 0 0 0 0 0

-- lockLevel on a family, in place.
familyLevel :: Census -> Family -> Word64 -> (Bool, Family)
familyLevel c g frozen =
  let wp = familyWp g in
  let bp = familyBp g in
  let wk = censusWk c in
  let bk = censusBk c in
  let wall = familyWall g .|. frozen in
  let whiteFrozen = frozen == wk in
  let blackFrozen = frozen == bk in
  let nearWhite = if whiteFrozen then zone wk else 0 in
  let nearBlack = if blackFrozen then zone bk else 0 in
  if pawnsBreak (fillNorth wp (complement ((bp .&. complement (familyWTake g)) .|. wall))) (fillSouth bp (complement ((wp .&. complement (familyBTake g)) .|. wall))) then (False, g) else
  let wKing = familyWKing g in
  let bKing = familyBKing g in
  let wTake = familyWTake g in
  let bTake = familyBTake g in
  let wWall = everySquare in
  let bWall = everySquare in
  let
    next1 wFixed bFixed wKing1 bKing1 wTake1 bTake1 wWall1 bWall1 =
      let wCone = fillNorth wp (complement bWall1) in
      let bCone = fillSouth bp (complement wWall1) in
      let wBish = familyWBish g in
      let bBish = familyBBish g in
      if pawnsBreak wCone bCone then (False, g) else
      let
        next2 wBish1 bBish1 =
          let g1 = g { familyWKing = wKing1, familyBKing = bKing1, familyWTake = wTake1, familyBTake = bTake1, familyWBish = wBish1, familyBBish = bBish1, familyWCone = wCone, familyBCone = bCone, familyWFixed = wFixed, familyBFixed = bFixed } in
          (True, g1)
       in
      if (wBish .|. bBish) /= 0 then
        let open_ = complement (wFixed .|. bFixed) in
        let wBish2 = fillBishops wBish open_ in
        let bBish2 = fillBishops bBish open_ in
        if ((diagonal wBish2 .&. bCone) .|. (diagonal bBish2 .&. wCone)) /= 0 then (False, g) else
        next2 wBish2 bBish2
      else next2 wBish bBish
    loop1 wFixed1 bFixed1 wKing2 bKing2 wTake2 bTake2 wWall2 bWall2 changed =
      if changed then
        let wWall3 = (wp .&. complement bTake2) .|. wall in
        let bWall3 = (bp .&. complement wTake2) .|. wall in
        let wf = wFixed1 .&. wWall3 .&. south (bWall3 .|. wFixed1) in
        let bf = bFixed1 .&. bWall3 .&. north (wWall3 .|. bFixed1) in
        if wWall3 == wWall2 && bWall3 == bWall2 && wf == wFixed1 && bf == bFixed1 then next1 wFixed1 bFixed1 wKing2 bKing2 wTake2 bTake2 wWall3 bWall3 else
        let wOpen = complement (wf .|. sideways (south bf) .|. nearBlack) in
        let bOpen = complement (bf .|. sideways (north wf) .|. nearWhite) in
        let w = fillKing wKing2 wOpen in
        let b = fillKing bKing2 bOpen in
        if (whiteFrozen && w /= wk) || (blackFrozen && b /= bk) then (False, g) else
        let bt = takesSouth (bTake2 .|. b) bWall3 in
        let wt = takesNorth (wTake2 .|. w) wWall3 in
        let changed1 = wf /= wFixed1 || bf /= bFixed1 || w /= wKing2 || b /= bKing2 || bt /= bTake2 || wt /= wTake2 in
        loop1 wf bf w b wt bt wWall3 bWall3 changed1
      else next1 wFixed1 bFixed1 wKing2 bKing2 wTake2 bTake2 wWall2 bWall2
   in
  loop1 wp bp wKing bKing wTake bTake wWall bWall True

-- A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
-- that have not moved; they must be fixed.
familyProves :: Census -> Family -> Word64 -> Word64 -> Int -> (Int, Family)
familyProves c g frozen held ask =
  let (t1, g1) = familyLevel c g frozen in
  if not t1 then (0, g1) else
  if (held .&. complement (familyWFixed g1 .|. familyBFixed g1)) /= 0 then (0, g1) else
  let s = noReach in
  let s1 = s { reachWCone = familyWCone g1, reachBCone = familyBCone g1, reachWKing = familyWKing g1, reachBKing = familyBKing g1, reachWBish = familyWBish g1, reachBBish = familyBBish g1, reachBoxed = 0 } in
  (ask .&. complement (netLeaksTo c s1 ask), g1)

-- The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
powerOf3 :: UArray Int Int
powerOf3 = table [1, 3, 9, 27]
familiesProve :: Census -> Family -> Word64 -> Int -> Word64 -> Int -> IO Int
familiesProve c first gaps k frozen ask = do
  allocaBytes 1296 $ \sets -> do
  allocaBytes 24 $ \gap -> do
  let
    loop1 i gaps1 = do
      if i < k then do
        put64 gap i (bit (lsb gaps1))
        let gaps2 = gaps1 .&. (gaps1 - 1)
        loop1 (i + 1) gaps2
      else pure ()
  loop1 0 gaps
  put64 sets 0 (familyWKing first)
  put64 sets 1 (familyBKing first)
  put64 sets 2 (familyWTake first)
  put64 sets 3 (familyBTake first)
  put64 sets 4 (familyWBish first)
  put64 sets 5 (familyBBish first)
  let end1 = at powerOf3 k
  let
    next1 ask1 = do
      pure ask1
    loop2 f ask2 = do
      if f < end1 then do
        if ask2 == 0 then pure 0 else do
        let g = noFamily
        let g1 = g { familyWp = censusWp c, familyBp = censusBp c, familyWall = 0, familyWKing = 0, familyBKing = 0, familyWTake = 0, familyBTake = 0, familyWBish = 0, familyBBish = 0 }
        let
          loop3 i1 g2 held rest = do
            if i1 < k then do
              let state = rest `rem` 3
              pawn <- if state == 1 then do { t1 <- get64 gap i1; pure (south t1) } else do { t2 <- get64 gap i1; pure (north t2) }
              let rest1 = rest `quot` 3
              if state == 0 then do
                t4 <- get64 gap i1
                let g3 = g2 { familyWall = familyWall g2 .|. t4 }
                t5 <- get64 gap i1
                t6 <- get64 gap i1
                let held1 = held .|. south t5 .|. north t6
                loop3 (i1 + 1) g3 held1 rest1
              else do
              g6 <- if state == 1 then do
                  t7 <- get64 gap i1
                  let g4 = g2 { familyWp = (familyWp g2 .&. complement pawn) .|. t7 }
                  pure g4
                else do
                  t8 <- get64 gap i1
                  let g5 = g2 { familyBp = (familyBp g2 .&. complement pawn) .|. t8 }
                  pure g5
              let from = 6 * (f - state * at powerOf3 i1)
              t9 <- get64 sets from
              t10 <- get64 gap i1
              let g7 = g6 { familyWKing = familyWKing g6 .|. (t9 .&. complement t10) }
              t11 <- get64 sets (from + 1)
              t12 <- get64 gap i1
              let g8 = g7 { familyBKing = familyBKing g7 .|. (t11 .&. complement t12) }
              t13 <- get64 sets (from + 2)
              let g9 = g8 { familyWTake = familyWTake g8 .|. t13 }
              t14 <- get64 sets (from + 3)
              let g10 = g9 { familyBTake = familyBTake g9 .|. t14 }
              t15 <- get64 sets (from + 4)
              t16 <- get64 gap i1
              let g11 = g10 { familyWBish = familyWBish g10 .|. (t15 .&. complement t16) }
              t17 <- get64 sets (from + 5)
              t18 <- get64 gap i1
              let g12 = g11 { familyBBish = familyBBish g11 .|. (t17 .&. complement t18) }
              loop3 (i1 + 1) g12 held rest1
            else pure (g2, held)
        (g13, held2) <- loop3 0 g1 0 f
        let (t19, g14) = familyProves c g13 frozen held2 ask2
        let ask3 = t19
        put64 sets (6 * f) (familyWKing g14)
        put64 sets (6 * f + 1) (familyBKing g14)
        put64 sets (6 * f + 2) (familyWTake g14)
        put64 sets (6 * f + 3) (familyBTake g14)
        put64 sets (6 * f + 4) (familyWBish g14)
        put64 sets (6 * f + 5) (familyBBish g14)
        loop2 (f + 1) ask3
      else next1 ask2
  loop2 1 ask

-- A level with open pairs: the families first, then the level itself for the sides family A did not leak
-- to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
pairsLevel :: Census -> Word64 -> Int -> Word64 -> Int -> IO Int
pairsLevel c gaps k frozen ask = do
  let s = noReach
  let
    next1 rest proven = do
      proven2 <- if rest /= 0 then do
          let (t1, s1) = lockLevel c frozen
          if t1 then do
            let proven1 = proven .|. (rest .&. complement (netLeaksTo c s1 rest))
            pure proven1
          else pure proven
        else pure proven
      pure proven2
  if k <= MAX_PAIRS then do
    let g = noFamily
    let g1 = g { familyWp = censusWp c, familyBp = censusBp c, familyWall = gaps, familyWKing = censusWk c, familyBKing = censusBk c, familyWTake = censusWk c, familyBTake = censusBk c, familyWBish = censusWb c, familyBBish = censusBb c }
    let (t2, g2) = familyLevel c g1 frozen
    if not t2 then pure 0 else do
    let s2 = s { reachWCone = familyWCone g2, reachBCone = familyBCone g2, reachWKing = familyWKing g2, reachBKing = familyBKing g2, reachWBish = familyWBish g2, reachBBish = familyBBish g2, reachBoxed = 0 }
    (rest2, proven4) <- if ((south gaps .|. north gaps) .&. complement (familyWFixed g2 .|. familyBFixed g2)) == 0 then do
        let rest1 = ask .&. complement (netLeaksTo c s2 ask)
        if rest1 /= 0 then do
          proven3 <- familiesProve c g2 gaps k frozen rest1
          pure (rest1, proven3)
        else pure (rest1, 0)
      else pure (ask, 0)
    let rest3 = rest2 .&. complement proven4
    next1 rest3 proven4
  else next1 ask 0

-- Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
-- another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
-- it only stands in the way.
data Boxes = Boxes {
  boxesWx :: !Word64,
  boxesBx :: !Word64,
  boxesWSteps :: !Word64,
  boxesBSteps :: !Word64,
  boxesWkHolds :: !Bool,
  boxesBkHolds :: !Bool
  }
noBoxes :: Boxes
noBoxes = Boxes 0 0 0 0 False False

-- The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
boxedSteps :: Word64 -> Word64 -> Word64 -> Word64 -> Word64
boxedSteps knights rooks queens own =
  let straight = rooks .|. queens in
  let steps = sideways straight .|. north straight .|. south straight .|. diagonal queens in
  if (steps .&. complement own) /= 0 then 0 else
  let
    loop1 knights1 steps1 =
      if knights1 /= 0 then
        let steps2 = steps1 .|. at knightFrom (lsb knights1) in
        let knights2 = knights1 .&. (knights1 - 1) in
        loop1 knights2 steps2
      else steps1
   in
  let steps3 = loop1 knights steps in
  if (steps3 .&. complement own) /= 0 then 0 else steps3

-- Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
-- and out of the enemy king's and bishops' reach.
stillBishops :: Word64 -> Word64 -> Word64 -> Word64
stillBishops b held enemyReach =
  let still = b .&. complement enemyReach in
  let
    loop1 still1 last_ =
      if still1 /= last_ then
        let
          loop2 still2 m =
            if m /= 0 then
              let one = bit (lsb m) in
              let m1 = m .&. (m - 1) in
              if (diagonal one .&. complement (held .|. still1)) /= 0 then
                let still3 = still2 .&. complement one in
                loop2 still3 m1
              else loop2 still2 m1
            else still2
         in
        let still4 = loop2 still1 still1 in
        loop1 still4 still1
      else still1
   in
  let still5 = loop1 still 0 in
  still5

-- One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
boxedLevel :: Census -> Boxes -> Word64 -> (Bool, Reach)
boxedLevel c x frozen =
  let out = noReach in
  let wp = censusWp c in
  let bp = censusBp c in
  let wk = censusWk c in
  let bk = censusBk c in
  let wx = boxesWx x in
  let bx = boxesBx x in
  let whiteFrozen = frozen == wk in
  let blackFrozen = frozen == bk in
  let nearWhite = if whiteFrozen then zone wk else 0 in
  let nearBlack = if blackFrozen then zone bk else 0 in
  let wBish = censusWb c in
  let bBish = censusBb c in
  let
    loop1 wCone bCone wFixed bFixed wKing bKing wBish1 bBish1 wTake bTake changed =
      if changed then
        let wBoxed = wx .&. complement (bKing .|. bBish1) in
        let bBoxed = bx .&. complement (wKing .|. wBish1) in
        let walls = frozen .|. wBoxed .|. bBoxed in
        let wWall = (wp .&. complement bTake) .|. walls in
        let bWall = (bp .&. complement wTake) .|. walls in
        let wf = wFixed .&. wWall .&. south (bWall .|. wFixed) in
        let bf = bFixed .&. bWall .&. north (wWall .|. bFixed) in
        let wc = fillNorth wCone (complement bWall) in
        let bc = fillSouth bCone (complement wWall) in
        let wStill = stillBishops (censusWb c) (wf .|. wBoxed) (bKing .|. bBish1) in
        let bStill = stillBishops (censusBb c) (bf .|. bBoxed) (wKing .|. wBish1) in
        let open_ = complement (wf .|. bf) in
        let wOpen = complement (wf .|. sideways (south bf) .|. nearBlack .|. wBoxed .|. wStill) in
        let bOpen = complement (bf .|. sideways (north wf) .|. nearWhite .|. bBoxed .|. bStill) in
        let w = fillKing wKing wOpen in
        let b = fillKing bKing bOpen in
        let wb = fillBishops wBish1 open_ in
        let bb = fillBishops bBish1 open_ in
        let bt = takesSouth (bTake .|. b) bWall in
        let wt = takesNorth (wTake .|. w) wWall in
        let changed1 = wc /= wCone || bc /= bCone || wf /= wFixed || bf /= bFixed || w /= wKing || b /= bKing || wb /= wBish1 || bb /= bBish1 || bt /= bTake || wt /= wTake in
        loop1 wc bc wf bf w b wb bb wt bt changed1
      else (wCone, bCone, wFixed, bFixed, wKing, bKing, wBish1, bBish1)
   in
  let (wCone1, bCone1, wFixed1, bFixed1, wKing1, bKing1, wBish2, bBish2) = loop1 wp bp wp bp wk bk wBish bBish wk bk True in
  let wLast = wx .&. complement (bKing1 .|. bBish2) in
  let bLast = bx .&. complement (wKing1 .|. wBish2) in
  if pawnsBreak wCone1 bCone1 then (False, out) else
  if ((north (sideways wCone1) .&. bx) .|. (south (sideways bCone1) .&. wx)) /= 0 then
    (False, out)   -- a pawn can take one
  else
  if (whiteFrozen && wKing1 /= wk) || (blackFrozen && bKing1 /= bk) then (False, out) else
  if ((diagonal wBish2 .&. bCone1) .|. (diagonal bBish2 .&. wCone1)) /= 0 then (False, out) else
  -- does every step square stay held?
  let wHeld = wFixed1 .|. wLast .|. stillBishops (censusWb c) (wFixed1 .|. wLast) (bKing1 .|. bBish2) .|. (if whiteFrozen && boxesWkHolds x then wk else 0) in
  let bHeld = bFixed1 .|. bLast .|. stillBishops (censusBb c) (bFixed1 .|. bLast) (wKing1 .|. wBish2) .|. (if blackFrozen && boxesBkHolds x then bk else 0) in
  if ((boxesWSteps x .&. complement wHeld) .|. (boxesBSteps x .&. complement bHeld)) /= 0 then (False, out) else
  let out1 = out { reachWCone = wCone1, reachBCone = bCone1, reachWKing = wKing1, reachBKing = bKing1, reachWBish = wBish2, reachBBish = bBish2, reachBoxed = wx .|. bx } in
  (True, out1)

-- A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
rookOrQueenFree :: Ptr Word64 -> IO Bool
rookOrQueenFree b = do
  t1 <- get64 b (WHITE .|. ROOK)
  t2 <- get64 b (WHITE .|. QUEEN)
  let w = t1 .|. t2
  t3 <- get64 b (BLACK .|. ROOK)
  t4 <- get64 b (BLACK .|. QUEEN)
  let v = t3 .|. t4
  t5 <- get64 b WHITE
  t6 <- get64 b BLACK
  pure (((sideways w .&. complement t5) .|. (sideways v .&. complement t6)) /= 0)

-- The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
boxedTest :: Ptr Word64 -> Int -> Int -> Int -> IO Int
boxedTest b side castling ask = do
  wk <- get64 b (WHITE .|. KING)
  bk <- get64 b (BLACK .|. KING)
  let x = noBoxes
  t3 <- get64 b (WHITE .|. KNIGHT)
  t4 <- get64 b (WHITE .|. ROOK)
  t5 <- get64 b (WHITE .|. QUEEN)
  t6 <- get64 b (BLACK .|. KNIGHT)
  t7 <- get64 b (BLACK .|. ROOK)
  t8 <- get64 b (BLACK .|. QUEEN)
  -- A frozen king may hold a step only without a castling right left, and not where a castling leaves
  -- it beside its rook (the tests are not asked after a castling).
  t10 <- if (castling .&. 3) == 0 then do { t9 <- get64 b (WHITE .|. ROOK); pure ((t9 .&. (((wk .&. bit 6) `unsafeShiftR` 1) .|. ((wk .&. bit 2) `unsafeShiftL` 1))) == 0) } else pure False
  t12 <- if (castling .&. 12) == 0 then do { t11 <- get64 b (BLACK .|. ROOK); pure ((t11 .&. (((bk .&. bit 62) `unsafeShiftR` 1) .|. ((bk .&. bit 58) `unsafeShiftL` 1))) == 0) } else pure False
  let x1 = x { boxesWx = t3 .|. t4 .|. t5, boxesBx = t6 .|. t7 .|. t8, boxesWkHolds = t10, boxesBkHolds = t12 }
  t13 <- get64 b (WHITE .|. KNIGHT)
  t14 <- get64 b (WHITE .|. ROOK)
  t15 <- get64 b (WHITE .|. QUEEN)
  t16 <- get64 b WHITE
  let x2 = x1 { boxesWSteps = boxedSteps t13 t14 t15 (t16 .&. complement (if boxesWkHolds x1 then 0 else wk)) }
  if boxesWx x2 /= 0 && boxesWSteps x2 == 0 then pure 0 else do
  t17 <- get64 b (BLACK .|. KNIGHT)
  t18 <- get64 b (BLACK .|. ROOK)
  t19 <- get64 b (BLACK .|. QUEEN)
  t20 <- get64 b BLACK
  let x3 = x2 { boxesBSteps = boxedSteps t17 t18 t19 (t20 .&. complement (if boxesBkHolds x2 then 0 else bk)) }
  if boxesBx x3 /= 0 && boxesBSteps x3 == 0 then pure 0 else do
  let c = noCensus
  c1 <- takeCensus b side c
  let held = censusWp c1 .|. censusBp c1 .|. sideways (north (censusWp c1) .|. south (censusBp c1))
  let
    loop1 i open_ = do
      if i < (3 :: Int) then do
        if open_ == 0 then pure open_ else do
        let frozen = if i == 0 then 0 else if i == 1 then wk else bk
        let own = if i == 1 then boxesWx x3 .|. censusWb c1 else boxesBx x3 .|. censusBb c1
        if frozen /= 0 && (at kingFrom (lsb frozen) .&. complement (held .|. own)) /= 0 then loop1 (i + 1) open_ else do
        let (t21, s) = boxedLevel c1 x3 frozen
        if t21 then do
          let open1 = netLeaksTo c1 s open_
          loop1 (i + 1) open1
        else loop1 (i + 1) open_
      else pure open_
  open2 <- loop1 0 ask
  pure (ask .&. complement open2)

-- The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
-- no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
materStuck :: Ptr Word64 -> Int -> IO Bool
materStuck b flagged = do
  let mater = flagged `xor` WHITE
  let white = flagged == WHITE
  pawns <- get64 b (flagged .|. PAWN)
  king <- get64 b (flagged .|. KING)
  enemyPawns <- get64 b (mater .|. PAWN)
  enemyKing <- get64 b (mater .|. KING)
  let occ = pawns .|. king .|. enemyPawns .|. enemyKing
  let up = ahead pawns white
  let enemyUp = ahead enemyPawns (not white)
  if (enemyUp .&. complement occ) /= 0 && (up .&. complement occ) /= 0 then pure False else do
  let hits = pawnHits pawns white
  let enemyHits = pawnHits enemyPawns (not white)
  if (hits .&. (enemyPawns .|. enemyKing)) /= 0 then do
    pure False   -- a capture is left
  else do
  let one = up .&. complement occ
  let two = ahead (one .&. (if white then rank3 else rank6)) white .&. complement occ
  let pushes = one .|. two
  let near = at kingFrom (lsb enemyKing)
  let steps = at kingFrom (lsb king) .&. complement pawns .&. complement enemyHits .&. complement near
  let check = (king .&. enemyHits) /= 0
  if check && steps == 0 then do
    pure False   -- mated now
  else do
  let stays = pushes /= 0 && not check   -- a pawn moves instead: the king stays
  if steps == 0 && not stays then do
    pure True   -- stalemate now
  else do
  let covered = if stays then at kingFrom (lsb king) else everySquare   -- next to the king wherever it goes
  let
    loop1 covered1 m = do
      if m /= 0 then do
        let covered2 = covered1 .&. at kingFrom (lsb m)
        let m1 = m .&. (m - 1)
        loop1 covered2 m1
      else pure covered1
  covered3 <- loop1 covered steps
  if (enemyUp .&. complement (pawns .|. enemyPawns .|. enemyKing .|. (if steps == 0 then king else 0))) /= 0 then do
    pure False   -- a pawn may be freed
  else do
  if (enemyHits .&. pawns) /= 0 then do
    pure False   -- or take one
  else do
  let blocked = pawns .&. ahead (up .&. occ) (not white)   -- these pawns keep their attacks
  if (near .&. complement (enemyPawns .|. pawnHits blocked white .|. covered3)) /= 0 then pure False else do
  if (pushes .&. (enemyHits .|. near)) /= 0 then do
    pure False   -- a push opens a capture
  else do
  pure ((two .&. sideways enemyPawns) == 0)   -- no en passant

-- The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
-- move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
-- this one.
forcedStep :: Ptr Word64 -> Int -> Ptr Word64 -> IO Bool
forcedStep b side after = do
  let them = side `xor` WHITE
  let white = side == WHITE
  king <- get64 b (side .|. KING)
  own <- get64 b (side .|. PAWN)
  enemies <- get64 b (them .|. PAWN)
  let checking = pawnHits king white .&. enemies
  t4 <- get64 b (them .|. KING)
  let step = at kingFrom (lsb king) .&. complement own .&. complement (pawnHits enemies (not white)) .&. complement (at kingFrom (lsb t4))
  if step == 0 || several step || (pawnHits checking (not white) .&. own) /= 0 then pure False else do
  let
    loop1 i = do
      if i < (16 :: Int) then do
        t5 <- get64 b i
        put64 after i t5
        loop1 (i + 1)
      else pure ()
  loop1 0
  put64 after (side .|. KING) step
  t6 <- get64 b side
  put64 after side ((t6 .&. complement king) .|. step)
  put64 after (them .|. PAWN) (enemies .&. complement step)
  t7 <- get64 b them
  put64 after them (t7 .&. complement step)
  pure True

-- One level: of the sides in open, those it leaves open.
oneLevel :: Census -> Word64 -> Word64 -> Int -> IO Int
oneLevel c gaps frozen open_ = do
  if gaps /= 0 then do
    t1 <- pairsLevel c gaps (count gaps) frozen open_
    pure (open_ .&. complement t1)
  else do
  let (t2, s) = lockLevel c frozen
  if not t2 then pure open_ else do
  pure (netLeaksTo c s open_)
{-# INLINE oneLevel #-}

-- The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
-- frozen at first, then White's, then Black's.
simpleTest :: Ptr Word64 -> Int -> Int -> IO Int
simpleTest b side ask = do
  let c = noCensus
  c1 <- takeCensus b side c
  let gaps = north (censusWp c1) .&. south (censusBp c1) .&. complement (censusWp c1 .|. censusBp c1)
  open_ <- oneLevel c1 gaps 0 ask
  open6 <- if open_ /= 0 then do
      let held = censusWp c1 .|. censusBp c1 .|. sideways (north (censusWp c1) .|. south (censusBp c1))
      open2 <- if (at kingFrom (lsb (censusWk c1)) .&. complement held) == 0 then do
          open1 <- oneLevel c1 gaps (censusWk c1) open_
          pure open1
        else pure open_
      open4 <- if open2 /= 0 && (at kingFrom (lsb (censusBk c1)) .&. complement held) == 0 then do
          open3 <- oneLevel c1 gaps (censusBk c1) open2
          pure open3
        else pure open2
      t7 <- if (open4 .&. askBit side) /= 0 && (censusWb c1 .|. censusBb c1) == 0 then do { t6 <- materStuck b side; pure t6 } else pure False
      if t7 then do
        let open5 = open4 .&. complement (askBit side)
        pure open5
      else pure open4
    else pure open_
  pure (ask .&. complement open6)

-- The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
lockBoard :: Ptr Word64 -> Int -> Int -> Int -> IO Int
lockBoard b side castling ask = do
  t1 <- get64 b (WHITE .|. BISHOP)
  t2 <- get64 b (BLACK .|. BISHOP)
  let bishops = t1 .|. t2
  t3 <- get64 b (WHITE .|. PAWN)
  t4 <- get64 b (BLACK .|. PAWN)
  t5 <- get64 b (WHITE .|. KING)
  t6 <- get64 b (BLACK .|. KING)
  let simple = t3 .|. t4 .|. t5 .|. t6 .|. bishops
  t7 <- get64 b WHITE
  t8 <- get64 b BLACK
  if (t7 .|. t8) /= simple then do
    t9 <- rookOrQueenFree b
    if t9 then pure 0 else do { t10 <- boxedTest b side castling ask; pure t10 }
  else do
  t14 <- if bishops == 0 then do { t12 <- get64 b (side .|. KING); t13 <- get64 b ((side `xor` WHITE) .|. PAWN); pure ((pawnHits t12 (side == WHITE) .&. t13) /= 0) } else pure False
  let
    next1 = do
      simpleTest b side ask
  if t14 then do
    allocaBytes 128 $ \after -> do
    t16 <- forcedStep b side after
    if t16 then simpleTest after (side `xor` WHITE) ask else do
    next1
  else next1

-- ==== 6. The stuck mater and the stalemated side, move by move ====

-- With the side asked about to move and a mater of a king and pawns: does every legal move of that side
-- leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
-- mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
-- whatever the mater plays, the side asked about (a king and pawns) is stalemated.

-- Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
-- behind a double step just made (64: none). An en passant capture counts even where a pin along
-- the rank forbids it, so "none" is always right.
canMove :: Ptr Word64 -> Int -> Int -> IO Bool
canMove b mover enPassant1 = do
  let other = mover `xor` WHITE
  let white = mover == WHITE
  pawns <- get64 b (mover .|. PAWN)
  king <- get64 b (mover .|. KING)
  t3 <- get64 b WHITE
  t4 <- get64 b BLACK
  let occ = t3 .|. t4
  let k = lsb king
  t5 <- get64 b mover
  let steps = at kingFrom k .&. complement t5
  t7 <- if steps /= 0 then do { t6 <- attacksOf b other (occ .&. complement king); pure ((steps .&. complement t6) /= 0) } else pure False
  if t7 then pure True else do
  if pawns == 0 then pure False else do
  t8 <- get64 b (other .|. BISHOP)
  t9 <- get64 b (other .|. QUEEN)
  let bishops = t8 .|. t9
  t10 <- get64 b (other .|. ROOK)
  t11 <- get64 b (other .|. QUEEN)
  let rooks = t10 .|. t11
  t12 <- get64 b (other .|. PAWN)
  t13 <- get64 b (other .|. KNIGHT)
  let checking = (pawnHits king white .&. t12) .|. (at knightFrom k .&. t13) .|. slidersOn k occ bishops rooks
  if several checking then pure False else do
  let evade = if checking == 0 then everySquare else squaresBetween k (lsb checking) .|. checking
  let snipers = snipersOn k bishops rooks
  let
    loop1 pinned snipers1 = do
      if snipers1 /= 0 then do
        let onLine = squaresBetween k (lsb snipers1) .&. occ
        let snipers2 = snipers1 .&. (snipers1 - 1)
        if onLine /= 0 && not (several onLine) then do
          let pinned1 = pinned .|. (onLine .&. pawns)
          loop1 pinned1 snipers2
        else loop1 pinned snipers2
      else pure pinned
  pinned2 <- loop1 0 snipers
  let passant = if enPassant1 < 64 then bit enPassant1 else 0
  let
    next1 = do
      -- an en passant capture answers the check of the pawn it takes too
      pure False
    loop2 pawns1 = do
      if pawns1 /= 0 then do
        let from = lsb pawns1
        let pawn = bit from
        let one = ahead pawn white .&. complement occ
        let two = ahead (one .&. (if white then rank3 else rank6)) white .&. complement occ
        let hits = pawnHits pawn white
        let line = if (pinned2 .&. pawn) /= 0 then lineThrough k from else everySquare
        let capture = hits .&. passant .&. line
        let pawns2 = pawns1 .&. (pawns1 - 1)
        t14 <- get64 b other
        if ((one .|. two .|. (hits .&. t14)) .&. line .&. evade) /= 0 then pure True else do
        if capture /= 0 && (checking == 0 || ((ahead capture (not white) .&. checking) .|. (evade .&. capture)) /= 0) then pure True else do
        loop2 pawns2
      else next1
  loop2 pawns

-- After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
-- a legal move? With quiet, a move that gives check counts as one that leaves it a move.
leavesAMove :: Ptr Word64 -> Int -> Int -> Int -> Int -> Int -> Bool -> Bool -> Bool -> IO Bool
leavesAMove b side from to kind now two enPassant1 quiet = do
  let mater = side `xor` WHITE
  allocaBytes 128 $ \after -> do
  let t = bit to
  taken <- if enPassant1 then pure (ahead t (mater == WHITE)) else do { t1 <- get64 b mater; pure (t .&. t1) }
  let
    loop1 i = do
      if i < (16 :: Int) then do
        t3 <- get64 b i
        put64 after i t3
        loop1 (i + 1)
      else pure ()
  loop1 0
  t4 <- get64 after (side .|. kind)
  put64 after (side .|. kind) (t4 `xor` bit from)
  t5 <- get64 after side
  put64 after side (t5 `xor` (bit from .|. t))
  t6 <- get64 after (mater .|. PAWN)
  put64 after (mater .|. PAWN) (t6 .&. complement taken)
  t7 <- get64 after mater
  put64 after mater (t7 .&. complement taken)
  t8 <- get64 after (side .|. now)
  put64 after (side .|. now) (t8 .|. t)
  t9 <- canMove after mater (if two then (from + to) `unsafeShiftR` 1 else 64)
  if t9 then pure True else do
  if quiet then do { t10 <- get64 after WHITE; t11 <- get64 after BLACK; t12 <- attacksOf after side (t10 .|. t11); t13 <- get64 after (mater .|. KING); pure ((t12 .&. t13) /= 0) } else pure False

-- Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
-- quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
-- (false) with a castling right of side's, or where no single move can mend what is open.
pieceKinds :: UArray Int Int
pieceKinds = table [KNIGHT, BISHOP, ROOK, QUEEN]
everyMoveSticks :: Ptr Word64 -> Int -> Int -> Int -> Bool -> Bool -> IO Bool
everyMoveSticks b side castling enPassant1 quiet noneIsRight = do
  let mater = side `xor` WHITE
  let white = side == WHITE
  enemyPawns <- get64 b (mater .|. PAWN)
  enemyKing <- get64 b (mater .|. KING)
  own <- get64 b side
  king <- get64 b (side .|. KING)
  t5 <- get64 b WHITE
  t6 <- get64 b BLACK
  let occ = t5 .|. t6
  t7 <- get64 b mater
  if t7 /= (enemyPawns .|. enemyKing) then pure False else do
  if (castling .&. (if white then 3 else 12)) /= 0 then pure False else do
  let enemyHits = pawnHits enemyPawns (not white)
  if not quiet && (several (ahead enemyPawns (not white) .&. complement occ) || several (enemyHits .&. own)) then pure False else do
  let checking = pawnHits king white .&. enemyPawns
  let check = checking /= 0
  let twice = several checking
  if twice && not quiet then pure False else do
  -- in check: the king's steps, and taking the checking pawn
  let allowed = if not check then everySquare else if twice then 0 else checking
  let k = lsb king
  let targets = at kingFrom k .&. complement own .&. complement enemyHits .&. complement (at kingFrom (lsb enemyKing))
  let
    next1 any_ = do
      let
        next2 any1 = do
          let passant = if enPassant1 == NO_SQUARE then 0 else bit enPassant1
          pawns <- get64 b (side .|. PAWN)
          let passant1 = if check && (twice || (ahead passant (not white) .&. checking) == 0) then 0 else passant
          let
            next3 any2 = do
              pure (any2 || (if quiet then noneIsRight else not check))
            loop3 any3 pawns1 = do
              if pawns1 /= 0 then do
                let from = lsb pawns1
                let hits = pawnHits (bit from) white
                let one = if check then 0 else ahead (bit from) white .&. complement occ
                let two = ahead (one .&. (if white then rank3 else rank6)) white .&. complement occ
                let pawns2 = pawns1 .&. (pawns1 - 1)
                t9 <- get64 b mater
                let targets1 = one .|. two .|. (hits .&. t9 .&. allowed) .|. (hits .&. passant1)
                let
                  loop4 any4 targets2 = do
                    if targets2 /= 0 then do
                      let to = lsb targets2
                      let targets3 = targets2 .&. (targets2 - 1)
                      if to < 8 || to > 55 then do
                        let
                          loop5 i = do
                            if i < (4 :: Int) then do
                              t10 <- leavesAMove b side from to PAWN (at pieceKinds i) False False quiet
                              if t10 then pure False else do
                              loop5 (i + 1)
                            else loop4 True targets3
                        loop5 0
                      else do
                        t11 <- leavesAMove b side from to PAWN PAWN ((two .&. bit to) /= 0) ((hits .&. passant1 .&. bit to) /= 0) quiet
                        if t11 then pure False else do
                        loop4 True targets3
                    else loop3 any4 pawns2
                loop4 any3 targets1
              else next3 any3
          loop3 any1 pawns
        loop2 i1 any5 = do
          if i1 < (4 :: Int) then do
            let kind = at pieceKinds i1
            pieces <- get64 b (side .|. kind)
            let
              loop6 any6 pieces1 = do
                if pieces1 /= 0 then do
                  let from1 = lsb pieces1
                  let pieces2 = pieces1 .&. (pieces1 - 1)
                  let targets4 = if kind == KNIGHT then at knightFrom from1 else 0
                  let targets5 = if kind == BISHOP || kind == QUEEN then targets4 .|. bishopFrom from1 occ else targets4
                  let targets6 = if kind == ROOK || kind == QUEEN then targets5 .|. rookFrom from1 occ else targets5
                  let targets7 = targets6 .&. complement own .&. allowed
                  let
                    loop7 any7 targets8 = do
                      if targets8 /= 0 then do
                        t13 <- leavesAMove b side from1 (lsb targets8) kind kind False False quiet
                        if t13 then pure False else do
                        let targets9 = targets8 .&. (targets8 - 1)
                        loop7 True targets9
                      else loop6 any7 pieces2
                  loop7 any6 targets7
                else loop2 (i1 + 1) any6
            loop6 any5 pieces
          else next2 any5
      loop2 0 any_
    loop1 any8 targets10 = do
      if targets10 /= 0 then do
        t14 <- leavesAMove b side k (lsb targets10) KING KING False False quiet
        if t14 then pure False else do
        let targets11 = targets10 .&. (targets10 - 1)
        loop1 True targets11
      else next1 any8
  loop1 False targets

-- The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
-- has none or more than one.
onlyMove :: Ptr Word64 -> Int -> IO Int
onlyMove b side = do
  let other = side `xor` WHITE
  let white = side == WHITE
  pawns <- get64 b (side .|. PAWN)
  king <- get64 b (side .|. KING)
  t3 <- get64 b WHITE
  t4 <- get64 b BLACK
  let occ = t3 .|. t4
  let k = lsb king
  t5 <- get64 b side
  let steps = at kingFrom k .&. complement t5
  steps2 <- if steps /= 0 then do
      t7 <- attacksOf b other (occ .&. complement king)
      let steps1 = steps .&. complement t7
      pure steps1
    else pure steps
  if several steps2 then pure ((-1)) else do
  let move = if steps2 /= 0 then k .|. ((lsb steps2) `unsafeShiftL` 6) else ((-1))
  t8 <- get64 b (other .|. BISHOP)
  t9 <- get64 b (other .|. QUEEN)
  let bishops = t8 .|. t9
  t10 <- get64 b (other .|. ROOK)
  t11 <- get64 b (other .|. QUEEN)
  let rooks = t10 .|. t11
  t12 <- get64 b (other .|. PAWN)
  t13 <- get64 b (other .|. KNIGHT)
  let checking = (pawnHits king white .&. t12) .|. (at knightFrom k .&. t13) .|. slidersOn k occ bishops rooks
  if several checking then pure move else do
  let evade = if checking == 0 then everySquare else squaresBetween k (lsb checking) .|. checking
  let snipers = snipersOn k bishops rooks
  let
    loop1 pinned snipers1 = do
      if snipers1 /= 0 then do
        let onLine = squaresBetween k (lsb snipers1) .&. occ
        let snipers2 = snipers1 .&. (snipers1 - 1)
        if onLine /= 0 && not (several onLine) then do
          let pinned1 = pinned .|. (onLine .&. pawns)
          loop1 pinned1 snipers2
        else loop1 pinned snipers2
      else pure pinned
  pinned2 <- loop1 0 snipers
  let
    next1 move1 = do
      pure move1
    loop2 move2 pawns1 = do
      if pawns1 /= 0 then do
        let from = lsb pawns1
        let pawn = bit from
        let one = ahead pawn white .&. complement occ
        let two = ahead (one .&. (if white then rank3 else rank6)) white .&. complement occ
        t14 <- get64 b other
        let targets = (one .|. two .|. (pawnHits pawn white .&. t14)) .&. evade
        let pawns2 = pawns1 .&. (pawns1 - 1)
        let targets1 = if (pinned2 .&. pawn) /= 0 then targets .&. lineThrough k from else targets
        if targets1 == 0 then loop2 move2 pawns2 else do
        if move2 >= 0 || several targets1 || (targets1 .&. (rank1 .|. rank8)) /= 0 then do
          pure ((-1))   -- a promotion is four moves
        else do
        let move3 = from .|. ((lsb targets1) `unsafeShiftL` 6)
        loop2 move3 pawns2
      else next1 move2
  loop2 move pawns

-- The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
-- moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
-- en passant right.
stalematedOn :: Ptr Word64 -> Int -> Int -> Int -> IO Bool
stalematedOn b side castling flagged = do
  let mater = flagged `xor` WHITE
  t1 <- get64 b flagged
  t2 <- get64 b (flagged .|. PAWN)
  t3 <- get64 b (flagged .|. KING)
  if t1 /= (t2 .|. t3) then pure False else do
  t4 <- get64 b (mater .|. KNIGHT)
  t5 <- get64 b (mater .|. ROOK)
  t6 <- get64 b (mater .|. QUEEN)
  if (t4 .|. t5 .|. t6) /= 0 then pure False else do
  if side == mater then everyMoveSticks b mater castling NO_SQUARE True False else do
  move <- onlyMove b flagged
  if move < 0 then pure False else do
  let from = move .&. 63
  let to = move `unsafeShiftR` 6
  let f = bit from
  let t = bit to
  allocaBytes 128 $ \after -> do
  let
    loop1 i = do
      if i < (16 :: Int) then do
        t9 <- get64 b i
        put64 after i t9
        loop1 (i + 1)
      else pure ()
  loop1 0
  t10 <- get64 after (mater .|. PAWN)
  put64 after (mater .|. PAWN) (t10 .&. complement t)
  t11 <- get64 after (mater .|. BISHOP)
  put64 after (mater .|. BISHOP) (t11 .&. complement t)
  t12 <- get64 after mater
  put64 after mater (t12 .&. complement t)
  t13 <- get64 b (flagged .|. KING)
  t14 <- get64 after (flagged .|. (if (t13 .&. f) /= 0 then KING else PAWN))
  t15 <- get64 b (flagged .|. KING)
  put64 after (flagged .|. (if (t15 .&. f) /= 0 then KING else PAWN)) (t14 `xor` (f .|. t))
  t16 <- get64 after flagged
  put64 after flagged (t16 `xor` (f .|. t))
  t17 <- get64 b (flagged .|. PAWN)
  let two = (t17 .&. f) /= 0 && (to == from + 16 || from == to + 16)
  everyMoveSticks after mater castling (if two then (from + to) `unsafeShiftR` 1 else NO_SQUARE) True True

-- ==== 7. The answers ====

-- No game reaches a board without both kings, or with the two side by side.
kingsStand :: Pieces -> Bool
kingsStand p =
  if whiteKing p == 0 || blackKing p == 0 || several (whiteKing p) || several (blackKing p) then False else
  (zone (whiteKing p) .&. blackKing p) == 0

-- The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side.
writeBoards :: Pieces -> Ptr Word64 -> IO ()
writeBoards p b = do
  put64 b (WHITE .|. PAWN) (whitePawns p)
  put64 b (BLACK .|. PAWN) (blackPawns p)
  put64 b (WHITE .|. KING) (whiteKing p)
  put64 b (BLACK .|. KING) (blackKing p)
  put64 b (WHITE .|. BISHOP) (whiteBishops p)
  put64 b (BLACK .|. BISHOP) (blackBishops p)
  put64 b (WHITE .|. KNIGHT) (whiteKnights p)
  put64 b (BLACK .|. KNIGHT) (blackKnights p)
  put64 b (WHITE .|. ROOK) (whiteRooks p)
  put64 b (BLACK .|. ROOK) (blackRooks p)
  put64 b (WHITE .|. QUEEN) (whiteQueens p)
  put64 b (BLACK .|. QUEEN) (blackQueens p)
  put64 b WHITE (whitePawns p .|. whiteKing p .|. whiteBishops p .|. whiteKnights p .|. whiteRooks p .|. whiteQueens p)
  put64 b BLACK (blackPawns p .|. blackKing p .|. blackBishops p .|. blackKnights p .|. blackRooks p .|. blackQueens p)
  pure ()

-- Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
-- stalemated flagged side.
provenSides :: Pieces -> Int -> Bool -> Bool -> IO Int
provenSides p ask locks stalemates = do
  if enPassant p || not (kingsStand p) then pure 0 else do
  allocaBytes 128 $ \b -> do
  writeBoards p b
  let side = if whiteToMove p then WHITE else BLACK
  let castling = (if whiteCastles p then 3 else 0) .|. (if blackCastles p then 12 else 0)
  proven <- if locks then do { t2 <- lockBoard b side castling ask; pure t2 } else pure 0
  proven3 <- if stalemates then do
      t5 <- if (ask .&. complement proven .&. ASK_WHITE) /= 0 then do { t4 <- stalematedOn b side castling WHITE; pure t4 } else pure False
      let proven1 = if t5 then proven .|. ASK_WHITE else proven
      t7 <- if (ask .&. complement proven1 .&. ASK_BLACK) /= 0 then do { t6 <- stalematedOn b side castling BLACK; pure t6 } else pure False
      if t7 then do
        let proven2 = proven1 .|. ASK_BLACK
        pure proven2
      else pure proven1
    else pure proven
  pure proven3

-- | Can White (white = true) or Black never be mated, by the lock detector?
cannotBeMated :: Pieces -> Bool -> Bool
cannotBeMated p white = unsafeDupablePerformIO $ do
  t1 <- provenSides p (if white then ASK_WHITE else ASK_BLACK) True True
  pure (t1 /= 0)

-- | Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
neverMated :: Pieces -> Int
neverMated p = unsafeDupablePerformIO $ do
  provenSides p ASK_BOTH True True

-- | Its two halves, for a program that asks them at different times: the lock, and the last rule, the
-- stalemated flagged side.
locked :: Pieces -> Bool -> Bool
locked p white = unsafeDupablePerformIO $ do
  t1 <- provenSides p (if white then ASK_WHITE else ASK_BLACK) True False
  pure (t1 /= 0)

stalematedFlagged :: Pieces -> Bool -> Bool
stalematedFlagged p white = unsafeDupablePerformIO $ do
  t1 <- provenSides p (if white then ASK_WHITE else ASK_BLACK) False True
  pure (t1 /= 0)

-- ==== 8. A FEN's pieces ====

-- The first byte of the text's next field from i on: past what is left of this one, and the spaces.
nextField :: Ptr Word8 -> Int -> Int -> IO Int
nextField text n i = do
  let
    loop1 i1 = do
      t2 <- if i1 < n then do { t1 <- getByte text i1; pure (t1 /= 32) } else pure False
      if t2 then do
        let i2 = i1 + 1
        loop1 i2
      else pure i1
  i3 <- loop1 i
  let
    loop2 i4 = do
      t4 <- if i4 < n then do { t3 <- getByte text i4; pure (t3 == 32) } else pure False
      if t4 then do
        let i5 = i4 + 1
        loop2 i5
      else pure i4
  i6 <- loop2 i3
  pure i6

-- A letter of the castling field: does it name a right whose king and rook stand in place?
rightStands :: Pieces -> Int -> Bool -> Bool
rightStands p c white =
  let king = if white then whiteKing p .&. rank1 else blackKing p .&. rank8 in
  let rooks = if white then whiteRooks p .&. rank1 else blackRooks p .&. rank8 in
  if king == 0 then False else
  let up = if white then c else c - 32 in
  let kingFile = lsb king .&. 7 in
  let
    next1 =
      False
    loop1 rooks1 =
      if rooks1 /= 0 then
        let file = lsb rooks1 .&. 7 in
        let rooks2 = rooks1 .&. (rooks1 - 1) in
        if up == 75 && file > kingFile then True else
        if up == 81 && file < kingFile then True else
        if up /= 75 && up /= 81 && file == up - 65 && file /= kingFile then True else
        loop1 rooks2
      else next1
   in
  loop1 rooks

-- One man of a FEN, on the squares sq.
putMan :: Pieces -> Int -> Word64 -> Pieces
putMan p c sq =
  if c == 80 then
    let p1 = p { whitePawns = whitePawns p .|. sq } in
    p1
  else
    if c == 112 then
      let p2 = p { blackPawns = blackPawns p .|. sq } in
      p2
    else
      if c == 75 then
        let p3 = p { whiteKing = whiteKing p .|. sq } in
        p3
      else
        if c == 107 then
          let p4 = p { blackKing = blackKing p .|. sq } in
          p4
        else
          if c == 66 then
            let p5 = p { whiteBishops = whiteBishops p .|. sq } in
            p5
          else
            if c == 98 then
              let p6 = p { blackBishops = blackBishops p .|. sq } in
              p6
            else
              if c == 78 then
                let p7 = p { whiteKnights = whiteKnights p .|. sq } in
                p7
              else
                if c == 110 then
                  let p8 = p { blackKnights = blackKnights p .|. sq } in
                  p8
                else
                  if c == 82 then
                    let p9 = p { whiteRooks = whiteRooks p .|. sq } in
                    p9
                  else
                    if c == 114 then
                      let p10 = p { blackRooks = blackRooks p .|. sq } in
                      p10
                    else
                      if c == 81 then
                        let p11 = p { whiteQueens = whiteQueens p .|. sq } in
                        p11
                      else
                        let p12 = p { blackQueens = blackQueens p .|. sq } in
                        p12

-- The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins.
readBoard :: Pieces -> Ptr Word8 -> Int -> IO (Int, Pieces)
readBoard p text n = do
  let
    loop1 p1 i rank file = do
      t2 <- if i < n then do { t1 <- getByte text i; pure (t1 /= 32) } else pure False
      if t2 then do
        c <- getByte text i
        let i1 = i + 1
        if c == 47 then do
          let rank2 = rank - 1
          loop1 p1 i1 rank2 0
        else do
          if c >= 49 && c <= 56 then do
            let file1 = file + (c - 48)
            loop1 p1 i1 rank file1
          else do
            p3 <- if rank >= 0 && file < 8 then do
                let p2 = putMan p1 c (bit (8 * rank + file))
                pure p2
              else pure p1
            let file2 = file + 1
            loop1 p3 i1 rank file2
      else pure (p1, i)
  (p4, i2) <- loop1 p 0 7 0
  t4 <- nextField text n i2
  pure (t4, p4)

-- The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
-- a pawn can capture onto it.
readFields :: Pieces -> Ptr Word8 -> Int -> Int -> IO Pieces
readFields p text n from = do
  white <- if from >= n then pure True else do { t1 <- getByte text from; pure (t1 /= 98) }
  i <- nextField text n from
  let p1 = p { whiteToMove = white }
  let
    loop1 p2 i1 = do
      t5 <- if i1 < n then do { t4 <- getByte text i1; pure (t4 /= 32) } else pure False
      if t5 then do
        c <- getByte text i1
        let i2 = i1 + 1
        p4 <- if c >= 65 && c <= 90 && rightStands p2 c True then do
            let p3 = p2 { whiteCastles = True }
            pure p3
          else pure p2
        if c >= 97 && c <= 122 && rightStands p4 c False then do
          let p5 = p4 { blackCastles = True }
          loop1 p5 i2
        else loop1 p4 i2
      else pure (p2, i1)
  (p6, i3) <- loop1 p1 i
  i4 <- nextField text n i3
  if i4 + 1 >= n then pure p6 else do
  t8 <- getByte text i4
  let targetFile = t8 - 97
  t9 <- getByte text (i4 + 1)
  let targetRank = t9 - 49
  if targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7 then pure p6 else do
  let target = bit (8 * targetRank + targetFile)
  let p7 = p6 { enPassant = (if white then sideways (south target) .&. whitePawns p6 else sideways (north target) .&. blackPawns p6) /= 0 }
  pure p7

readPieces :: Pieces -> Ptr Word8 -> Int -> IO Pieces
readPieces p text n = do
  (t1, p1) <- readBoard p text n
  let from = t1
  p2 <- readFields p1 text n from
  pure p2

-- | The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
fromFen :: String -> Pieces
fromFen fen = unsafeDupablePerformIO $ withArrayLen (map (fromIntegral . ord) fen) $ \n text -> readPieces noPieces text n
