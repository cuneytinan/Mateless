{-# LANGUAGE NondecreasingIndentation, PatternSynonyms, Strict #-}
{-# OPTIONS_GHC -O2 -msse4.2 #-}
-- | Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
-- and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0
-- = a1, bit 1 = b1, ..., bit 63 = h8.
module Lock (Pieces (..), fromFen, cannotBeMated, neverMated) where

import Data.Bits (complement, unsafeShiftL, unsafeShiftR, (.&.), (.|.))
import Data.Char (ord)
import Foreign (Ptr, Word64, Word8, peekElemOff, withArrayLen)
import System.IO.Unsafe (unsafeDupablePerformIO)

-- The numbers in memory.
getByte :: Ptr Word8 -> Int -> IO Int
getByte p i = do { b <- peekElemOff p i; pure (fromIntegral b) }

-- ==== 1. What the lock detector reads ====

-- | What the lock detector reads from a position: sets of squares, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8.
data Pieces = Pieces {
  whitePawns :: !Word64,
  blackPawns :: !Word64,
  whiteKing :: !Word64,
  blackKing :: !Word64,
  whiteBishops :: !Word64,
  blackBishops :: !Word64,
  others :: !Word64,   -- knights, rooks and queens of both sides
  enPassant :: !Bool   -- the side to move can capture en passant
  }
noPieces :: Pieces
noPieces = Pieces 0 0 0 0 0 0 0 False

-- ==== 2. Bitboards ====

everySquare :: Word64
everySquare = 0xFFFFFFFFFFFFFFFF
fileA :: Word64
fileA = 0x0101010101010101
fileH :: Word64
fileH = 0x8080808080808080
rank1 :: Word64
rank1 = 0xFF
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

-- ==== 3. The static tests: the sides that can never be mated ====

-- The side asked about is the one that is to be proven unable to be mated (the flagged side); the
-- other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
-- these bits.
pattern ASK_WHITE, ASK_BLACK, ASK_BOTH :: Int
pattern ASK_WHITE = 1
pattern ASK_BLACK = 2
pattern ASK_BOTH = 3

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
  censusBTwin :: !Word64
  }
noCensus :: Census
noCensus = Census 0 0 0 0 0 0 0 0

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

-- One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
-- -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
-- structure leaks whichever side is asked about, otherwise the sets the net reads.
lockLevel :: Census -> (Bool, Reach)
lockLevel c =
  let out = noReach in
  let wp = censusWp c in
  let bp = censusBp c in
  if pawnsBreak (fillNorth wp (complement (bp .&. complement (censusWk c)))) (fillSouth bp (complement (wp .&. complement (censusBk c)))) then (False, out) else
  let wKing = censusWk c in
  let bKing = censusBk c in
  let wTake = censusWk c in
  let bTake = censusBk c in
  let wWall = everySquare in
  let bWall = everySquare in
  let
    loop1 wFixed bFixed wKing1 bKing1 wTake1 bTake1 wWall1 bWall1 changed =
      if changed then
        let wWall2 = wp .&. complement bTake1 in
        let bWall2 = bp .&. complement wTake1 in
        let wf = wFixed .&. wWall2 .&. south (bWall2 .|. wFixed) in
        let bf = bFixed .&. bWall2 .&. north (wWall2 .|. bFixed) in
        if wWall2 == wWall1 && bWall2 == bWall1 && wf == wFixed && bf == bFixed then (wFixed, bFixed, wKing1, bKing1, wWall2, bWall2) else
        let wOpen = complement (wf .|. sideways (south bf)) in
        let bOpen = complement (bf .|. sideways (north wf)) in
        let w = fillKing wKing1 wOpen in
        let b = fillKing bKing1 bOpen in
        let bt = takesSouth (bTake1 .|. b) bWall2 in
        let wt = takesNorth (wTake1 .|. w) wWall2 in
        let changed1 = wf /= wFixed || bf /= bFixed || w /= wKing1 || b /= bKing1 || bt /= bTake1 || wt /= wTake1 in
        loop1 wf bf w b wt bt wWall2 bWall2 changed1
      else (wFixed, bFixed, wKing1, bKing1, wWall1, bWall1)
   in
  let (wFixed1, bFixed1, wKing2, bKing2, wWall3, bWall3) = loop1 wp bp wKing bKing wTake bTake wWall bWall True in
  let wCone = fillNorth wp (complement bWall3) in
  let bCone = fillSouth bp (complement wWall3) in
  let wBish = censusWb c in
  let bBish = censusBb c in
  if pawnsBreak wCone bCone then (False, out) else
  let
    next1 wBish1 bBish1 =
      let out1 = out { reachWCone = wCone, reachBCone = bCone, reachWKing = wKing2, reachBKing = bKing2, reachWBish = wBish1, reachBBish = bBish1, reachBoxed = 0 } in
      (True, out1)
   in
  if (wBish .|. bBish) /= 0 then
    let open_ = complement (wFixed1 .|. bFixed1) in
    let wBish2 = fillBishops wBish open_ in
    let bBish2 = fillBishops bBish open_ in
    if ((diagonal wBish2 .&. bCone) .|. (diagonal bBish2 .&. wCone)) /= 0 then
      (False, out)   -- a bishop meets a pawn's path
    else
    next1 wBish2 bBish2
  else next1 wBish bBish

-- Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
-- bishops of one side on one colour.
lockCensus :: Census -> Int -> Int
lockCensus c ask =
  if (censusWTwin c .|. censusBTwin c) /= 0 then 0 else
  let (t1, s) = lockLevel c in
  if not t1 then 0 else
  ask .&. complement (netLeaksTo c s ask)

-- ==== 4. The answers ====

-- No game reaches a board without both kings, or with the two side by side.
kingsStand :: Pieces -> Bool
kingsStand p =
  if whiteKing p == 0 || blackKing p == 0 || several (whiteKing p) || several (blackKing p) then False else
  (zone (whiteKing p) .&. blackKing p) == 0

-- Of the sides in ask, those the lock proves.
provenSides :: Pieces -> Int -> Int
provenSides p ask =
  if others p /= 0 || enPassant p || not (kingsStand p) then 0 else
  let c = noCensus in
  let c1 = c { censusWp = whitePawns p, censusBp = blackPawns p, censusWk = whiteKing p, censusBk = blackKing p, censusWb = whiteBishops p, censusBb = blackBishops p } in
  let c2 = c1 { censusWTwin = twinSquares (censusWb c1) } in
  let c3 = c2 { censusBTwin = twinSquares (censusBb c2) } in
  lockCensus c3 ask

-- | Can White (white = true) or Black never be mated, by the lock detector?
cannotBeMated :: Pieces -> Bool -> Bool
cannotBeMated p white =
  provenSides p (if white then ASK_WHITE else ASK_BLACK) /= 0

-- | Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position).
neverMated :: Pieces -> Int
neverMated p =
  provenSides p ASK_BOTH

-- ==== 5. A FEN's pieces ====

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
              let p7 = p { others = others p .|. sq } in
              p7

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
  i1 <- nextField text n i
  if i1 + 1 >= n then pure p else do
  t5 <- getByte text i1
  let targetFile = t5 - 97
  t6 <- getByte text (i1 + 1)
  let targetRank = t6 - 49
  if targetFile < 0 || targetFile > 7 || targetRank < 0 || targetRank > 7 then pure p else do
  let target = bit (8 * targetRank + targetFile)
  let p1 = p { enPassant = (if white then sideways (south target) .&. whitePawns p else sideways (north target) .&. blackPawns p) /= 0 }
  pure p1

readPieces :: Pieces -> Ptr Word8 -> Int -> IO Pieces
readPieces p text n = do
  (t1, p1) <- readBoard p text n
  let from = t1
  p2 <- readFields p1 text n from
  pure p2

-- | The pieces of a FEN. The en passant square counts only if a pawn can capture onto it.
fromFen :: String -> Pieces
fromFen fen = unsafeDupablePerformIO $ withArrayLen (map (fromIntegral . ord) fen) $ \n text -> readPieces noPieces text n
