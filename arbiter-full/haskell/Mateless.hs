{-# LANGUAGE NondecreasingIndentation, PatternSynonyms, Strict #-}
{-# OPTIONS_GHC -O2 -msse4.2 #-}
-- | Mateless's arbiter, full version: can this side still be mated? On GHC's own libraries only (base and array); see ../README.md.
-- Bitboards, magic bitboards, moves made and taken back in place. A Word64 is a set of squares, bit 0 = a1. A record that
-- changes lives in memory of its own: getSide reads its field `side`, setSide writes it, bbOf is where its row `bb` begins.
module Mateless
  ( Position, readFen, castlingRooks, enPassantSquare, halfmoveClock, legalMoves, perft
  , Search, newSearch, cannotBeMated, Proof (..), reasonNames, pattern RULES
  , Game, newGame, play, canClaim, result, resultNames, pattern ONGOING, repetitions, downAt, position, verdict
  , pattern PAWN, pattern KING, pattern QUEEN, pattern KNIGHT, pattern ROOK, pattern BISHOP
  ) where

import Control.Monad (when)
import Data.Array.Base (IArray, unsafeAt)
import Data.Array.ST (newArray, readArray, runSTUArray, writeArray)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits (complement, countTrailingZeros, popCount, testBit, unsafeShiftL, unsafeShiftR, xor, (.&.), (.|.))
import Foreign hiding (bit, newArray, complement, countTrailingZeros, popCount, rotate, shift, testBit, unsafeShiftL, unsafeShiftR, xor, (.&.), (.|.))
import qualified Foreign.Concurrent as FC

lsb, count :: Word64 -> Int
lsb = countTrailingZeros
count = popCount

-- The numbers in memory.
get64 :: Ptr Word64 -> Int -> IO Word64
get64 = peekElemOff
put64 :: Ptr Word64 -> Int -> Word64 -> IO ()
put64 = pokeElemOff
getInt :: Ptr Int -> Int -> IO Int
getInt = peekElemOff
putInt :: Ptr Int -> Int -> Int -> IO ()
putInt = pokeElemOff
getByte :: Ptr Word8 -> Int -> IO Int
getByte p i = do { b <- peekElemOff p i; pure (fromIntegral b) }
putByte :: Ptr Word8 -> Int -> Int -> IO ()
putByte p i n = pokeElemOff p i (fromIntegral n)
getFlag :: Ptr Int -> Int -> IO Bool
getFlag p i = do { n <- peekElemOff p i; pure (n /= 0) }
putFlag :: Ptr Int -> Int -> Bool -> IO ()
putFlag p i b = pokeElemOff p i (if b then 1 else 0)
new64 :: Int -> IO (Ptr Word64)
new64 = callocArray
newInt :: Int -> IO (Ptr Int)
newInt = callocArray
newByte :: Int -> IO (Ptr Word8)
newByte = callocArray
-- The same numbers, with room for more.
grown :: Storable a => Ptr a -> Int -> Int -> IO (Ptr a)
grown a before size = do
  b <- callocArray size
  copyArray b a before
  free a
  pure b

-- A row of numbers that never changes.
table :: [Int] -> UArray Int Int
table a = listArray (0, length a - 1) a
at :: IArray UArray a => UArray Int a -> Int -> a
at = unsafeAt
{-# INLINE at #-}

-- ==== 1. Pieces, colours, squares ====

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
pattern MAX_MOVES :: Int
pattern MAX_MOVES = 256

-- A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
pattern FLAG_CASTLE, FLAG_EN_PASSANT, FLAG_DOUBLE, FLAG_PROMOTION :: Int
pattern FLAG_CASTLE = 1
pattern FLAG_EN_PASSANT = 2
pattern FLAG_DOUBLE = 4
pattern FLAG_PROMOTION = 8
promotions :: UArray Int Int
promotions = table [QUEEN, ROOK, BISHOP, KNIGHT]

-- ==== 2. Bitboards ====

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

-- Magic numbers, found once by random search; making the table checks every one of them.
magicOf :: [Word64] -> UArray Int Word64
magicOf = listArray (0, 63)
rookMagic, bishopMagic :: UArray Int Word64
rookMagic = magicOf [
  0x1080004008801020, 0x0840092002C03000, 0x1900200010400900, 0x0880100008000480, 0x4200100420080200,
  0x8100020100080400, 0x0200040110886200, 0x0200008040220411, 0x0404800084400220, 0x0000401000402000,
  0x0086001081220440, 0x0408800800100280, 0x000A001201040820, 0x8848800200840080, 0x4001000100040200,
  0x0442000102105084, 0x9080010020804100, 0x0040404000201009, 0x0000808010002009, 0x2200090021D00100,
  0x0008008008040080, 0x0004004002010040, 0x0011040008015042, 0x00000A0001768104, 0x0000800080204009,
  0x2010004140002001, 0x9800200280100080, 0x1000100080080080, 0x0442000A00049020, 0x2100040080020080,
  0x0800120400900148, 0x0010040A00128541, 0x2800804000800030, 0x1010002000400041, 0x4000200011004100,
  0x0610008410800800, 0x0400802402800800, 0xC100020080800400, 0x0002000802000401, 0x0182085882000401,
  0x0220204000808000, 0x2860100040024022, 0x0001002004110040, 0x99101042000A0020, 0x0004080004008080,
  0x0010040002008080, 0x2012004881020004, 0x8300842444820011, 0x0088403882010200, 0x0820400080210100,
  0x0110910040A00300, 0x0801100280080480, 0x0242009008200600, 0x1002000489500200, 0x0040800200010080,
  0x0091800041000080, 0x0000209300488001, 0x04C1002414824001, 0x020020000B001041, 0x7000100004200901,
  0x8002002004100802, 0x30010002084C0007, 0x0888221800813004, 0x4000002840840112]
bishopMagic = magicOf [
  0xA010041108003100, 0x006082020A002900, 0x6810010619200000, 0x08281A0520000408, 0x0001104001000400,
  0x0018901008048400, 0x00040A0210245280, 0x000200210808A402, 0x9140048410821200, 0x0800091010820041,
  0x20504804832202C0, 0x0100091401081000, 0x8021011140000012, 0x0810020804450400, 0x208B0542109008A2,
  0x0080084A08040204, 0x0040E2A80811244C, 0x2505022008008108, 0x0430220100420040, 0x010A040420220040,
  0x1105000290400000, 0x0093001200822120, 0x4000A62048043004, 0x280120048A015004, 0x006090002A020814,
  0x44042000240800D0, 0x01102800040A4400, 0x1004080080220040, 0x0001001011004024, 0x0010044000805040,
  0x0914041200820100, 0x0004821012821480, 0x0024040500C05021, 0x0088611002080200, 0x0116080A00040020,
  0x4000020080080080, 0x2450450140840040, 0x0000880201484100, 0x0222020404020092, 0x8081110600002E00,
  0x2842101105000801, 0x1100809008001025, 0x00020202221C0400, 0x0422014022009020, 0x0210046102100C00,
  0xC004008082029102, 0x00AA461801101200, 0x0404080080201108, 0x020542108C205002, 0x0410544804100100,
  0x0040910841100000, 0x0400200042021100, 0x00004204850400C0, 0x0200100410A42102, 0x1040020801210102,
  0x0805040410420000, 0x2884804130100200, 0x800C262201242000, 0x1058000194108800, 0x0014221054420204,
  0x0104000012A02200, 0x0200881003300100, 0x0140400202840100, 0x0402020801010201]

-- The squares a man on sq hops to by these steps.
hops :: [(Int, Int)] -> Int -> Word64
hops steps sq = foldl (.|.) 0 [bit (8 * r + f) | (df, dr) <- steps, let { f = sq .&. 7 + df }, let { r = sq `quot` 8 + dr }, onBoard f r]

-- The squares from sq on in these directions, each up to and with the first one of occ.
rays :: [(Int, Int)] -> Int -> Word64 -> Word64
rays steps sq occ = foldl (.|.) 0 [go (sq .&. 7 + df) (sq `quot` 8 + dr) df dr | (df, dr) <- steps]
  where
    go f r df dr
      | not (onBoard f r) = 0
      | occ .&. b /= 0 = b
      | otherwise = b .|. go (f + df) (r + dr) df dr
      where b = bit (8 * r + f)

rookSteps, bishopSteps :: [(Int, Int)]
rookSteps = [(1, 0), (-1, 0), (0, 1), (0, -1)]
bishopSteps = [(1, 1), (-1, -1), (1, -1), (-1, 1)]

bySquare :: (Int -> Word64) -> UArray Int Word64
bySquare f = listArray (0, 63) (map f [0 .. 63])
knightFrom, kingFrom, whitePawnFrom, blackPawnFrom, rookOpen, bishopOpen, rookMask, bishopMask :: UArray Int Word64
knightFrom = bySquare (hops [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)])
kingFrom = bySquare (hops (rookSteps ++ bishopSteps))
whitePawnFrom = bySquare (hops [(1, 1), (-1, 1)])
blackPawnFrom = bySquare (hops [(1, -1), (-1, -1)])
rookOpen = bySquare (\sq -> rays rookSteps sq 0)
bishopOpen = bySquare (\sq -> rays bishopSteps sq 0)
rookMask = bySquare (\sq -> at rookOpen sq .&. inner sq)
bishopMask = bySquare (\sq -> at bishopOpen sq .&. inner sq)

-- The squares whose men can stop a slider on sq: not the last ones of its lines.
inner :: Int -> Word64
inner sq = complement (((rank1 .|. rank8) .&. complement (rank1 `unsafeShiftL` (sq .&. 56))) .|. ((fileA .|. fileH) .&. complement (fileA `unsafeShiftL` (sq .&. 7))))

-- [a << 6 | b]: the squares strictly between a and b on one line; the whole line through them.
between, lineOf :: UArray Int Word64
between = byTwo (\steps a b -> rays steps a (bit b) .&. rays steps b (bit a))
lineOf = byTwo (\steps a b -> (rays steps a 0 .&. rays steps b 0) .|. bit a .|. bit b)
byTwo :: ([(Int, Int)] -> Int -> Int -> Word64) -> UArray Int Word64
byTwo f = listArray (0, 4095) [g a b | a <- [0 .. 63], b <- [0 .. 63]]
  where
    g a b
      | at rookOpen a .&. bit b /= 0 = f rookSteps a b
      | at bishopOpen a .&. bit b /= 0 = f bishopSteps a b
      | otherwise = 0

-- How many bits a table has, and where each square's sets begin, rooks first.
rookBits, bishopBits, rookAt, bishopAt :: UArray Int Int
rookBits = table [count (at rookMask sq) | sq <- [0 .. 63]]
bishopBits = table [count (at bishopMask sq) | sq <- [0 .. 63]]
rookAt = table (scanl (+) 0 [1 `unsafeShiftL` at rookBits sq | sq <- [0 .. 62]])
bishopAt = table (scanl (+) 102400 [1 `unsafeShiftL` at bishopBits sq | sq <- [0 .. 62]])

-- The attack sets of the magic bitboards, each magic number checked.
sliderFrom :: UArray Int Word64
sliderFrom = runSTUArray (do
  sets <- newArray (0, 107647) 0
  let
    fill steps masks magics firsts bits sq occ = do
      let mask = at masks sq
      let slot = at firsts sq + fromIntegral ((occ * at magics sq) `unsafeShiftR` (64 - at bits sq))
      let set = rays steps sq occ
      before <- readArray sets slot
      if before /= 0 && before /= set then error "a magic number is wrong" else writeArray sets slot set
      let next = (occ - mask) .&. mask
      when (next /= 0) (fill steps masks magics firsts bits sq next)
  mapM_ (\sq -> fill rookSteps rookMask rookMagic rookAt rookBits sq 0) [0 .. 63]
  mapM_ (\sq -> fill bishopSteps bishopMask bishopMagic bishopAt bishopBits sq 0) [0 .. 63]
  pure sets)

rookFrom, bishopFrom :: Int -> Word64 -> Word64
rookFrom sq occ =
  at sliderFrom (at rookAt sq + fromIntegral (((occ .&. at rookMask sq) * at rookMagic sq) `unsafeShiftR` (64 - at rookBits sq)))
bishopFrom sq occ =
  at sliderFrom (at bishopAt sq + fromIntegral (((occ .&. at bishopMask sq) * at bishopMagic sq) `unsafeShiftR` (64 - at bishopBits sq)))
{-# INLINE rookFrom #-}
{-# INLINE bishopFrom #-}

-- How many bits a number below 512 has.
bitsIn :: UArray Int Int
bitsIn = table (map popCount [0 :: Int .. 511])

-- Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
slidersOn :: Int -> Word64 -> Word64 -> Word64 -> Word64
slidersOn sq occ bishops rooks =
  (bishopFrom sq occ .&. bishops) .|. (rookFrom sq occ .&. rooks)
{-# INLINE slidersOn #-}

snipersOn :: Int -> Word64 -> Word64 -> Word64
snipersOn sq bishops rooks =
  (at bishopOpen sq .&. bishops) .|. (at rookOpen sq .&. rooks)
{-# INLINE snipersOn #-}

squaresBetween :: Int -> Int -> Word64
squaresBetween a b =
  at between ((a `unsafeShiftL` 6) .|. b)
{-# INLINE squaresBetween #-}

lineThrough :: Int -> Int -> Word64
lineThrough a b =
  at lineOf ((a `unsafeShiftL` 6) .|. b)
{-# INLINE lineThrough #-}

onBoard :: Int -> Int -> Bool
onBoard file rank =
  file >= 0 && file < 8 && rank >= 0 && rank < 8

-- ==== 3. The position ====

data PositionMemory
bbOf :: Ptr PositionMemory -> Ptr Word64   -- the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
bbOf p = plusPtr p 0
getSide :: Ptr PositionMemory -> IO Int   -- the side to move
getSide p = peekByteOff p 128
setSide :: Ptr PositionMemory -> Int -> IO ()
setSide p = pokeByteOff p 128
getEnPassant :: Ptr PositionMemory -> IO Int   -- the en passant square, only while a legal capture onto it exists
getEnPassant p = peekByteOff p 136
setEnPassant :: Ptr PositionMemory -> Int -> IO ()
setEnPassant p = pokeByteOff p 136
getHalfmove :: Ptr PositionMemory -> IO Int   -- plies since the last capture or pawn move
getHalfmove p = peekByteOff p 144
setHalfmove :: Ptr PositionMemory -> Int -> IO ()
setHalfmove p = pokeByteOff p 144
getCastling :: Ptr PositionMemory -> IO Int   -- rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
getCastling p = peekByteOff p 152
setCastling :: Ptr PositionMemory -> Int -> IO ()
setCastling p = pokeByteOff p 152
boardOf :: Ptr PositionMemory -> Ptr Word8   -- the man on each square
boardOf p = plusPtr p 160
rightsAtOf :: Ptr PositionMemory -> Ptr Word8   -- the rights lost when a man leaves or lands on a square
rightsAtOf p = plusPtr p 224
castlingRookOf :: Ptr PositionMemory -> Ptr Word8   -- the square of each right's rook
castlingRookOf p = plusPtr p 288
sizePosition :: Int
sizePosition = 296

men :: Ptr PositionMemory -> Int -> IO Word64
men p man = do
  get64 (bbOf p) man
{-# INLINE men #-}

occupied :: Ptr PositionMemory -> IO Word64
occupied p = do
  t1 <- get64 (bbOf p) WHITE
  t2 <- get64 (bbOf p) BLACK
  pure (t1 .|. t2)
{-# INLINE occupied #-}

kingSquare :: Ptr PositionMemory -> Int -> IO Int
kingSquare p colour = do
  t1 <- get64 (bbOf p) (colour .|. KING)
  pure (lsb t1)
{-# INLINE kingSquare #-}

copyPosition :: Ptr PositionMemory -> Ptr PositionMemory -> IO ()
copyPosition to from = do
  t1 <- getSide from
  setSide to t1
  t2 <- getEnPassant from
  setEnPassant to t2
  t3 <- getHalfmove from
  setHalfmove to t3
  t4 <- getCastling from
  setCastling to t4
  let
    loop1 i = do
      if i < (16 :: Int) then do
        t5 <- get64 (bbOf from) i
        put64 (bbOf to) i t5
        loop1 (i + 1)
      else pure ()
  loop1 0
  let
    loop2 i1 = do
      if i1 < (64 :: Int) then do
        t6 <- getByte (boardOf from) i1
        putByte (boardOf to) i1 t6
        loop2 (i1 + 1)
      else pure ()
  loop2 0
  let
    loop3 i2 = do
      if i2 < (64 :: Int) then do
        t7 <- getByte (rightsAtOf from) i2
        putByte (rightsAtOf to) i2 t7
        loop3 (i2 + 1)
      else pure ()
  loop3 0
  let
    loop4 i3 = do
      if i3 < (4 :: Int) then do
        t8 <- getByte (castlingRookOf from) i3
        putByte (castlingRookOf to) i3 t8
        loop4 (i3 + 1)
      else pure ()
  loop4 0
  pure ()

-- ==== 4. Attacks ====

-- Does colour `by` attack sq, with the board occupied as occ?
attackedBy :: Ptr PositionMemory -> Int -> Int -> Word64 -> IO Bool
attackedBy p sq by occ = do
  let pawn = if by == WHITE then at blackPawnFrom sq else at whitePawnFrom sq
  t1 <- men p (by .|. PAWN)
  if (pawn .&. t1) /= 0 then pure True else do
  t2 <- men p (by .|. KNIGHT)
  if (at knightFrom sq .&. t2) /= 0 then pure True else do
  t3 <- men p (by .|. KING)
  if (at kingFrom sq .&. t3) /= 0 then pure True else do
  queens <- men p (by .|. QUEEN)
  t5 <- men p (by .|. ROOK)
  let rooks = t5 .|. queens
  t6 <- men p (by .|. BISHOP)
  let bishops = t6 .|. queens
  if (at rookOpen sq .&. rooks) /= 0 && (rookFrom sq occ .&. rooks) /= 0 then pure True else do
  pure ((at bishopOpen sq .&. bishops) /= 0 && (bishopFrom sq occ .&. bishops) /= 0)

-- Is the side to move in check?
inCheck :: Ptr PositionMemory -> IO Bool
inCheck p = do
  t1 <- getSide p
  t2 <- kingSquare p t1
  t3 <- getSide p
  t4 <- occupied p
  attackedBy p t2 (t3 `xor` WHITE) t4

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
  let
    loop1 a3 r1 = do
      if r1 /= 0 then do
        let a4 = a3 .|. rookFrom (lsb r1) occ
        let r2 = r1 .&. (r1 - 1)
        loop1 a4 r2
      else pure a3
  a5 <- loop1 a2 r
  t6 <- get64 bb (by .|. BISHOP)
  t7 <- get64 bb (by .|. QUEEN)
  let b = t6 .|. t7
  let
    loop2 a6 b1 = do
      if b1 /= 0 then do
        let a7 = a6 .|. bishopFrom (lsb b1) occ
        let b2 = b1 .&. (b1 - 1)
        loop2 a7 b2
      else pure a6
  a8 <- loop2 a5 b
  pure a8

-- Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
enPassantLegal :: Ptr PositionMemory -> Int -> Int -> IO Bool
enPassantLegal p from to = do
  us <- getSide p
  let them = us `xor` WHITE
  king <- kingSquare p us
  let captured = bit (to `xor` 8)
  t3 <- occupied p
  let occ = (t3 .&. complement (bit from) .&. complement captured) .|. bit to
  let pawn = if us == WHITE then at whitePawnFrom king else at blackPawnFrom king
  t4 <- men p (them .|. PAWN)
  if (pawn .&. t4 .&. complement captured) /= 0 then pure False else do
  t5 <- men p (them .|. KNIGHT)
  if (at knightFrom king .&. t5) /= 0 then pure False else do
  queens <- men p (them .|. QUEEN)
  t7 <- men p (them .|. ROOK)
  if (rookFrom king occ .&. (t7 .|. queens)) /= 0 then pure False else do
  t8 <- men p (them .|. BISHOP)
  pure ((bishopFrom king occ .&. (t8 .|. queens)) == 0)

-- Can a pawn of the side to move legally capture onto sq en passant?
canCaptureEnPassant :: Ptr PositionMemory -> Int -> IO Bool
canCaptureEnPassant p sq = do
  t1 <- getSide p
  t2 <- getSide p
  t3 <- men p (t2 .|. PAWN)
  let w = (if t1 == WHITE then at blackPawnFrom sq else at whitePawnFrom sq) .&. t3
  let
    next1 = do
      pure False
    loop1 w1 = do
      if w1 /= 0 then do
        t4 <- enPassantLegal p (lsb w1) sq
        if t4 then pure True else do
        let w2 = w1 .&. (w1 - 1)
        loop1 w2
      else next1
  loop1 w

-- ==== 5. Legal moves ====

-- What the moves of a position have in common: the king to move, how many men check it (2: two or
-- more), the squares that answer a check (all of them when there is none), and the pinned men.
data Context = Context {
  contextKing :: !Int,
  contextChecks :: !Int,
  contextEvade :: !Word64,
  contextPinned :: !Word64
  }
noContext :: Context
noContext = Context 0 0 0 0

look :: Ptr PositionMemory -> IO Context
look p = do
  let c = noContext
  us <- getSide p
  let them = us `xor` WHITE
  king <- kingSquare p us
  occ <- occupied p
  queens <- men p (them .|. QUEEN)
  t5 <- men p (them .|. ROOK)
  let rooks = t5 .|. queens
  t6 <- men p (them .|. BISHOP)
  let bishops = t6 .|. queens
  let pawn = if us == WHITE then at whitePawnFrom king else at blackPawnFrom king
  t7 <- men p (them .|. KNIGHT)
  t8 <- men p (them .|. PAWN)
  let check = (at knightFrom king .&. t7) .|. (pawn .&. t8)
  let snipers = (at rookOpen king .&. rooks) .|. (at bishopOpen king .&. bishops)
  let
    loop1 check1 pinned snipers1 = do
      if snipers1 /= 0 then do
        let s = lsb snipers1
        let onLine = at between ((king `unsafeShiftL` 6) .|. s) .&. occ
        let snipers2 = snipers1 .&. (snipers1 - 1)
        if onLine == 0 then do
          let check2 = check1 .|. bit s
          loop1 check2 pinned snipers2
        else do
          if not (several onLine) then do
            t9 <- men p us
            let pinned1 = pinned .|. (onLine .&. t9)
            loop1 check1 pinned1 snipers2
          else loop1 check1 pinned snipers2
      else pure (check1, pinned)
  (check3, pinned2) <- loop1 check 0 snipers
  let c1 = c { contextKing = king, contextPinned = pinned2, contextChecks = if check3 == 0 then 0 else if several check3 then 2 else 1, contextEvade = if check3 == 0 then everySquare else if several check3 then 0 else at between ((king `unsafeShiftL` 6) .|. lsb check3) .|. check3 }
  pure c1
{-# INLINE look #-}

-- Is the way free for the king on `king` to castle with its rook on `rook`?
castlingOpen :: Word64 -> Int -> Int -> Bool
castlingOpen occ king rook =
  let rank = king .&. 56 in
  let kingTo = rank .|. (if rook > king then 6 else 2) in
  let rookTo = rank .|. (if rook > king then 5 else 3) in
  let way = at between ((king `unsafeShiftL` 6) .|. kingTo) .|. at between ((rook `unsafeShiftL` 6) .|. rookTo) .|. bit kingTo .|. bit rookTo in
  (way .&. occ .&. complement (bit king) .&. complement (bit rook)) == 0

-- And safe? attacks: what the other side attacks, the king off the board; it gives no check.
castlingSafe :: Ptr PositionMemory -> Int -> Int -> Word64 -> IO Bool
castlingSafe p king rook attacks = do
  t1 <- getSide p
  let them = t1 `xor` WHITE
  let rank = king .&. 56
  let kingTo = rank .|. (if rook > king then 6 else 2)
  let rookTo = rank .|. (if rook > king then 5 else 3)
  if ((at between ((king `unsafeShiftL` 6) .|. kingTo) .|. bit kingTo) .&. attacks) /= 0 then pure False else do
  t2 <- occupied p   -- the rook may have stood in a rook's way
  let after = (t2 .&. complement (bit king) .&. complement (bit rook)) .|. bit kingTo .|. bit rookTo
  t3 <- men p (them .|. ROOK)
  t4 <- men p (them .|. QUEEN)
  pure ((rookFrom kingTo after .&. (t3 .|. t4)) == 0)

-- The legal targets of the king of the side to move: its steps and its castlings.
kingTargets :: Ptr PositionMemory -> Context -> IO Word64
kingTargets p c = do
  us <- getSide p
  let king = contextKing c
  occ <- occupied p
  t3 <- men p us
  let targets = at kingFrom king .&. complement t3
  t4 <- getCastling p
  castles3 <- if t4 /= 0 && contextChecks c == 0 then do
      let first = if us == WHITE then 0 else 2
      let
        loop1 i castles = do
          if i < first + (2 :: Int) then do
            t5 <- getCastling p
            t7 <- if ((t5 `unsafeShiftR` i) .&. 1) /= 0 then do { t6 <- getByte (castlingRookOf p) i; pure (castlingOpen occ king t6) } else pure False
            if t7 then do
              t8 <- getByte (castlingRookOf p) i
              let castles1 = castles .|. bit t8
              loop1 (i + 1) castles1
            else loop1 (i + 1) castles
          else pure castles
      castles2 <- loop1 first 0
      pure castles2
    else pure 0
  if (targets .|. castles3) == 0 then pure 0 else do
  attacks <- attacksOf (bbOf p) (us `xor` WHITE) (occ .&. complement (bit king))
  let targets1 = targets .&. complement attacks
  let
    loop2 targets2 castles4 = do
      if castles4 /= 0 then do
        let rook = lsb castles4
        let castles5 = castles4 .&. (castles4 - 1)
        t10 <- castlingSafe p king rook attacks
        if t10 then do
          let targets3 = targets2 .|. bit rook
          loop2 targets3 castles5
        else loop2 targets2 castles5
      else pure targets2
  targets4 <- loop2 targets1 castles3
  pure targets4

-- The legal targets of the man on from, a man of the side to move.
targetsOf :: Ptr PositionMemory -> Int -> Context -> IO Word64
targetsOf p from c = do
  t1 <- getByte (boardOf p) from
  let kind = t1 .&. 7
  us <- getSide p
  if kind == KING then kingTargets p c else do
  let allowed = contextEvade c
  let allowed1 = if (contextPinned c .&. bit from) /= 0 then allowed .&. at lineOf (((contextKing c) `unsafeShiftL` 6) .|. from) else allowed
  if kind == PAWN then do
    let white = us == WHITE
    t4 <- occupied p
    let empty = complement t4
    let one = ahead (bit from) white .&. empty
    let two = ahead (one .&. (if white then rank3 else rank6)) white .&. empty
    let hits = if white then at whitePawnFrom from else at blackPawnFrom from
    t5 <- men p (us `xor` WHITE)
    let targets = (one .|. two .|. (hits .&. t5)) .&. allowed1
    t6 <- getEnPassant p
    t8 <- if t6 /= NO_SQUARE then do { t7 <- getEnPassant p; pure ((hits .&. bit t7) /= 0) } else pure False
    t11 <- if t8 then do { t9 <- getEnPassant p; t10 <- enPassantLegal p from t9; pure t10 } else pure False
    targets2 <- if t11 then do
        t13 <- getEnPassant p
        let targets1 = targets .|. bit t13
        pure targets1
      else pure targets
    pure targets2
  else do
  t14 <- men p us
  let allowed2 = allowed1 .&. complement t14
  if kind == KNIGHT then pure (at knightFrom from .&. allowed2) else do
  if kind == BISHOP then do
    t15 <- occupied p
    pure (bishopFrom from t15 .&. allowed2)
  else do
  if kind == ROOK then do
    t16 <- occupied p
    pure (rookFrom from t16 .&. allowed2)
  else do
  t17 <- occupied p
  t18 <- occupied p
  pure ((rookFrom from t17 .|. bishopFrom from t18) .&. allowed2)
{-# INLINE targetsOf #-}

-- The flags of the move from -> to of a man of this kind.
flagsOf :: Ptr PositionMemory -> Int -> Int -> Int -> IO Int
flagsOf p kind from to = do
  if kind == PAWN then do
    t1 <- getEnPassant p
    if to == t1 then pure FLAG_EN_PASSANT else do
    if to == from + 16 || from == to + 16 then pure FLAG_DOUBLE else do
    pure (if to < 8 || to > 55 then FLAG_PROMOTION else 0)
  else do
  t4 <- if kind == KING then do { t2 <- getSide p; t3 <- men p t2; pure ((t3 .&. bit to) /= 0) } else pure False
  if t4 then pure FLAG_CASTLE else do
  pure 0
{-# INLINE flagsOf #-}

-- The pawns of the side to move that no move is left to, pins and checks aside.
stuckPawns :: Ptr PositionMemory -> IO Word64
stuckPawns p = do
  t1 <- getEnPassant p
  if t1 /= NO_SQUARE then pure 0 else do
  t2 <- occupied p
  let empty = complement t2
  t3 <- getSide p
  enemies <- men p (t3 `xor` WHITE)
  t5 <- getSide p
  let free_ = if t5 == WHITE then (empty `unsafeShiftR` 8) .|. sideways (enemies `unsafeShiftR` 8) else (empty `unsafeShiftL` 8) .|. sideways (enemies `unsafeShiftL` 8)
  t6 <- getSide p
  t7 <- men p (t6 .|. PAWN)
  pure (t7 .&. complement free_)
{-# INLINE stuckPawns #-}

-- Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
-- promotion once), and returns how many they are.
writeMoves :: Ptr PositionMemory -> Ptr Int -> Int -> IO Int
writeMoves p out at_ = do
  c <- look p
  t1 <- getSide p
  t2 <- men p t1
  t3 <- stuckPawns p
  let own = t2 .&. complement t3
  let
    loop1 n own1 = do
      if own1 /= 0 then do
        let from = lsb own1
        t4 <- getByte (boardOf p) from
        let kind = t4 .&. 7
        targets <- targetsOf p from c
        let own2 = own1 .&. (own1 - 1)
        let
          loop2 n1 targets1 = do
            if targets1 /= 0 then do
              let to = lsb targets1
              let targets2 = targets1 .&. (targets1 - 1)
              t6 <- flagsOf p kind from to
              putInt out n1 (from .|. (to `unsafeShiftL` 6) .|. (t6 `unsafeShiftL` 12))
              let n2 = n1 + 1
              loop2 n2 targets2
            else pure n1
        n3 <- loop2 n targets
        loop1 n3 own2
      else pure n
  n4 <- loop1 at_ own
  pure (n4 - at_)

-- The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
movesInto :: Ptr PositionMemory -> Ptr Int -> IO Int
movesInto p out = do
  writeMoves p out 0

-- How many legal moves there are, each promotion counted.
countMoves :: Ptr PositionMemory -> IO Int
countMoves p = do
  c <- look p
  t1 <- getSide p
  own <- men p t1
  t3 <- getSide p
  t4 <- men p (t3 .|. PAWN)
  let pawns = t4 .&. complement (contextPinned c)
  t5 <- getEnPassant p
  (n2, own2) <- if t5 == NO_SQUARE then do
      t6 <- getSide p
      let white = t6 == WHITE
      t7 <- occupied p
      let empty = complement t7
      t8 <- getSide p
      enemies <- men p (t8 `xor` WHITE)
      let last_ = if white then rank8 else rank1
      let one = ahead pawns white .&. empty
      let two = ahead (one .&. (if white then rank3 else rank6)) white .&. empty .&. contextEvade c
      let up = ahead pawns white
      let left = (up `unsafeShiftR` 1) .&. complement fileH .&. enemies .&. contextEvade c
      let right = (up `unsafeShiftL` 1) .&. complement fileA .&. enemies .&. contextEvade c
      let one1 = one .&. contextEvade c
      let n = count one1 + count two + count left + count right
      let n1 = if ((one1 .|. left .|. right) .&. last_) /= 0 then n + 3 * (count (one1 .&. last_) + count (left .&. last_) + count (right .&. last_)) else n
      let own1 = own .&. complement pawns
      pure (n1, own1)
    else pure (0, own)
  let
    loop1 n3 own3 = do
      if own3 /= 0 then do
        let from = lsb own3
        targets <- targetsOf p from c
        let own4 = own3 .&. (own3 - 1)
        let n4 = n3 + count targets
        t11 <- getByte (boardOf p) from
        if (t11 .&. 7) == PAWN then do
          let n5 = n4 + 3 * count (targets .&. (rank1 .|. rank8))
          loop1 n5 own4
        else loop1 n4 own4
      else pure n3
  n6 <- loop1 n2 own2
  pure n6

-- How the side to move stands: PLAYING while it has a legal move.
pattern PLAYING, STALEMATED, MATED :: Int
pattern PLAYING = 0
pattern STALEMATED = 1
pattern MATED = 2
standing :: Ptr PositionMemory -> IO Int
standing p = do
  c <- look p
  us <- getSide p
  own <- men p us
  occ <- occupied p
  let
    next1 = do
      t4 <- kingTargets p c
      if t4 /= 0 then pure PLAYING else do
      t6 <- if contextChecks c == 2 then do { t5 <- getEnPassant p; pure (t5 == NO_SQUARE) } else pure False
      if t6 then pure MATED else do
      t7 <- stuckPawns p
      let rest = own .&. complement t7 .&. complement (bit (contextKing c))
      let
        next2 = do
          pure (if contextChecks c > 0 then MATED else STALEMATED)
        loop1 rest1 = do
          if rest1 /= 0 then do
            t8 <- targetsOf p (lsb rest1) c
            if t8 /= 0 then pure PLAYING else do
            let rest2 = rest1 .&. (rest1 - 1)
            loop1 rest2
          else next2
      loop1 rest
  if contextChecks c == 0 then do
    let free_ = complement (contextPinned c)
    t9 <- men p (us .|. PAWN)
    let pawns = t9 .&. free_
    if (ahead pawns (us == WHITE) .&. complement occ) /= 0 then pure PLAYING else do
    t10 <- men p (us .|. KNIGHT)
    let w = t10 .&. free_
    let
      next3 = do
        t11 <- men p (us .|. BISHOP)
        t12 <- men p (us .|. QUEEN)
        let w1 = (t11 .|. t12) .&. free_
        let
          next4 = do
            t13 <- men p (us .|. ROOK)
            t14 <- men p (us .|. QUEEN)
            let w2 = (t13 .|. t14) .&. free_
            let
              loop4 w3 = do
                if w3 /= 0 then do
                  if (rookFrom (lsb w3) occ .&. complement own) /= 0 then pure PLAYING else do
                  let w4 = w3 .&. (w3 - 1)
                  loop4 w4
                else next1
            loop4 w2
          loop3 w5 = do
            if w5 /= 0 then do
              if (bishopFrom (lsb w5) occ .&. complement own) /= 0 then pure PLAYING else do
              let w6 = w5 .&. (w5 - 1)
              loop3 w6
            else next4
        loop3 w1
      loop2 w7 = do
        if w7 /= 0 then do
          if (at knightFrom (lsb w7) .&. complement own) /= 0 then pure PLAYING else do
          let w8 = w7 .&. (w7 - 1)
          loop2 w8
        else next3
    loop2 w
  else next1

-- ==== 6. Moves made and taken back ====

-- Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
-- unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
make :: Ptr PositionMemory -> Int -> Int -> IO Word64
make p move promotion = do
  let from = move .&. 63
  let to = (move `unsafeShiftR` 6) .&. 63
  let flags = move `unsafeShiftR` 12
  us <- getSide p
  let them = us `xor` WHITE
  man <- getByte (boardOf p) from
  castling <- getCastling p
  halfmove <- getHalfmove p
  enPassant <- getEnPassant p
  let f = bit from
  let t = bit to
  captured1 <- if (flags .&. FLAG_CASTLE) /= 0 then do
      let rook = us .|. ROOK
      let rank = from .&. 56
      let kingTo = rank .|. (if to > from then 6 else 2)
      let rookTo = rank .|. (if to > from then 5 else 3)
      t6 <- get64 (bbOf p) man
      put64 (bbOf p) man (t6 `xor` f `xor` bit kingTo)
      t7 <- get64 (bbOf p) rook
      put64 (bbOf p) rook (t7 `xor` t `xor` bit rookTo)
      t8 <- get64 (bbOf p) us
      put64 (bbOf p) us (t8 `xor` f `xor` t `xor` bit kingTo `xor` bit rookTo)
      putByte (boardOf p) from 0
      putByte (boardOf p) to 0
      putByte (boardOf p) kingTo man
      putByte (boardOf p) rookTo rook
      setHalfmove p (halfmove + 1)
      pure 0
    else do
      captured <- getByte (boardOf p) to
      if captured /= 0 then do
        t10 <- get64 (bbOf p) captured
        put64 (bbOf p) captured (t10 `xor` t)
        t11 <- get64 (bbOf p) them
        put64 (bbOf p) them (t11 `xor` t)
        pure ()
      else do
        if (flags .&. FLAG_EN_PASSANT) /= 0 then do
          t12 <- get64 (bbOf p) (them .|. PAWN)
          put64 (bbOf p) (them .|. PAWN) (t12 `xor` bit (to `xor` 8))
          t13 <- get64 (bbOf p) them
          put64 (bbOf p) them (t13 `xor` bit (to `xor` 8))
          putByte (boardOf p) (to `xor` 8) 0
          pure ()
        else pure ()
      let now = if (flags .&. FLAG_PROMOTION) /= 0 then us .|. promotion else man
      t14 <- get64 (bbOf p) man
      put64 (bbOf p) man (t14 `xor` f)
      t15 <- get64 (bbOf p) now
      put64 (bbOf p) now (t15 `xor` t)
      t16 <- get64 (bbOf p) us
      put64 (bbOf p) us (t16 `xor` (f .|. t))
      putByte (boardOf p) from 0
      putByte (boardOf p) to now
      setHalfmove p (if captured /= 0 || (man .&. 7) == PAWN then 0 else halfmove + 1)
      pure captured
  when (castling /= 0) $ do
    t17 <- getByte (rightsAtOf p) from
    t18 <- getByte (rightsAtOf p) to
    setCastling p (castling .&. complement (t17 .|. t18))
  setSide p them
  setEnPassant p NO_SQUARE
  t20 <- if (flags .&. FLAG_DOUBLE) /= 0 then do { t19 <- canCaptureEnPassant p ((from + to) `unsafeShiftR` 1); pure t19 } else pure False
  when t20 $ do
    setEnPassant p ((from + to) `unsafeShiftR` 1)
  pure (fromIntegral (move .|. (man `unsafeShiftL` 16) .|. (captured1 `unsafeShiftL` 20) .|. (castling `unsafeShiftL` 24)) .|. ((fromIntegral (enPassant + 1)) `unsafeShiftL` 28) .|. ((fromIntegral halfmove) `unsafeShiftL` 35))
{-# INLINE make #-}

-- Takes back a move, from what make returned.
unmake :: Ptr PositionMemory -> Word64 -> IO ()
unmake p undo = do
  let low = fromIntegral (undo .&. 0x000000000FFFFFFF)
  let from = low .&. 63
  let to = (low `unsafeShiftR` 6) .&. 63
  let flags = (low `unsafeShiftR` 12) .&. 15
  let man = (low `unsafeShiftR` 16) .&. 15
  let captured = (low `unsafeShiftR` 20) .&. 15
  them <- getSide p
  let us = them `xor` WHITE
  let f = bit from
  let t = bit to
  if (flags .&. FLAG_CASTLE) /= 0 then do
    let rook = us .|. ROOK
    let rank = from .&. 56
    let kingTo = rank .|. (if to > from then 6 else 2)
    let rookTo = rank .|. (if to > from then 5 else 3)
    t2 <- get64 (bbOf p) man
    put64 (bbOf p) man (t2 `xor` f `xor` bit kingTo)
    t3 <- get64 (bbOf p) rook
    put64 (bbOf p) rook (t3 `xor` t `xor` bit rookTo)
    t4 <- get64 (bbOf p) us
    put64 (bbOf p) us (t4 `xor` f `xor` t `xor` bit kingTo `xor` bit rookTo)
    putByte (boardOf p) kingTo 0
    putByte (boardOf p) rookTo 0
    putByte (boardOf p) from man
    putByte (boardOf p) to rook
    pure ()
  else do
    t5 <- getByte (boardOf p) to
    t6 <- get64 (bbOf p) t5
    t7 <- getByte (boardOf p) to
    put64 (bbOf p) t7 (t6 `xor` t)
    t8 <- get64 (bbOf p) man
    put64 (bbOf p) man (t8 `xor` f)
    t9 <- get64 (bbOf p) us
    put64 (bbOf p) us (t9 `xor` (f .|. t))
    putByte (boardOf p) from man
    putByte (boardOf p) to captured
    if captured /= 0 then do
      t10 <- get64 (bbOf p) captured
      put64 (bbOf p) captured (t10 `xor` t)
      t11 <- get64 (bbOf p) them
      put64 (bbOf p) them (t11 `xor` t)
      pure ()
    else do
      if (flags .&. FLAG_EN_PASSANT) /= 0 then do
        t12 <- get64 (bbOf p) (them .|. PAWN)
        put64 (bbOf p) (them .|. PAWN) (t12 `xor` bit (to `xor` 8))
        t13 <- get64 (bbOf p) them
        put64 (bbOf p) them (t13 `xor` bit (to `xor` 8))
        putByte (boardOf p) (to `xor` 8) (them .|. PAWN)
        pure ()
      else pure ()
  setSide p us
  setCastling p ((low `unsafeShiftR` 24) .&. 15)
  setEnPassant p (fromIntegral ((undo `unsafeShiftR` 28) .&. 0x7F) - 1)
  setHalfmove p (fromIntegral (undo `unsafeShiftR` 35))
  pure ()
{-# INLINE unmake #-}

-- The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
linesOf :: Ptr PositionMemory -> Int -> Ptr Int -> Int -> IO Word64
linesOf p depth moves at_ = do
  if depth == 1 then do
    t1 <- countMoves p
    pure (fromIntegral t1)
  else do
  n <- writeMoves p moves at_
  let
    loop1 i lines_ = do
      if i < at_ + n then do
        t3 <- getInt moves i
        let choices = if ((t3 `unsafeShiftR` 12) .&. FLAG_PROMOTION) /= 0 then 4 else 1
        let
          loop2 c lines1 = do
            if c < choices then do
              t4 <- getInt moves i
              undo <- make p t4 (at promotions c)
              t6 <- linesOf p (depth - 1) moves (at_ + MAX_MOVES)
              let lines2 = lines1 + t6
              unmake p undo
              loop2 (c + 1) lines2
            else pure lines1
        lines3 <- loop2 0 lines_
        loop1 (i + 1) lines3
      else pure lines_
  lines4 <- loop1 at_ 0
  pure lines4

linesFrom :: Ptr PositionMemory -> Int -> IO Word64
linesFrom p depth = do
  if depth <= 0 then pure 1 else do
  moves <- newInt (MAX_MOVES * depth)
  lines_ <- linesOf p depth moves 0
  free moves
  pure lines_

-- ==== 7. The code of a position, and sets of positions ====

-- The exact code of a position, four words: three bit planes of the kinds and one of the white men.
-- The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
-- and with Black to move the last word is turned over. Equal codes are equal positions.
pattern WORDS :: Int
pattern WORDS = 4
writeCode :: Ptr PositionMemory -> Ptr Word64 -> Int -> IO ()
writeCode p out at_ = do
  let b = bbOf p
  t1 <- get64 b 1
  t2 <- get64 b 9
  let pawns = t1 .|. t2
  t3 <- get64 b 2
  t4 <- get64 b 10
  let kings = t3 .|. t4
  t5 <- get64 b 3
  t6 <- get64 b 11
  let queens = t5 .|. t6
  t7 <- get64 b 4
  t8 <- get64 b 12
  let knights = t7 .|. t8
  t9 <- get64 b 5
  t10 <- get64 b 13
  let rooks = t9 .|. t10
  t11 <- get64 b 6
  t12 <- get64 b 14
  let bishops = t11 .|. t12
  let middle = kings .|. queens .|. bishops
  last_ <- get64 b WHITE
  t14 <- getCastling p
  middle4 <- if t14 /= 0 then do
      let
        loop1 i middle1 = do
          if i < (4 :: Int) then do
            t15 <- getCastling p
            if ((t15 `unsafeShiftR` i) .&. 1) /= 0 then do
              t16 <- getByte (castlingRookOf p) i
              let middle2 = middle1 .|. bit t16
              loop1 (i + 1) middle2
            else loop1 (i + 1) middle1
          else pure middle1
      middle3 <- loop1 0 middle
      pure middle3
    else pure middle
  t17 <- getEnPassant p
  last2 <- if t17 /= NO_SQUARE then do
      t19 <- getEnPassant p
      let last1 = last_ .|. bit t19
      pure last1
    else pure last_
  put64 out at_ (pawns .|. queens .|. rooks)
  put64 out (at_ + 1) middle4
  put64 out (at_ + 2) (knights .|. rooks .|. bishops)
  t20 <- getSide p
  put64 out (at_ + 3) (if t20 == WHITE then last2 else complement last2)
  pure ()
{-# INLINE writeCode #-}

-- A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
-- a new generation. A slot is generation << 16 | tag and the four words of the code.
pattern SLOT, FIRST_BITS :: Int
pattern SLOT = 5
pattern FIRST_BITS = 8
data PositionSetMemory
getSlots :: Ptr PositionSetMemory -> IO (Ptr Word64)   -- 1 << bits slots, with room for 1 << room
getSlots p = peekByteOff p 0
setSlots :: Ptr PositionSetMemory -> Ptr Word64 -> IO ()
setSlots p = pokeByteOff p 0
getSpare :: Ptr PositionSetMemory -> IO (Ptr Word64)   -- the table before the last growth, for the next one
getSpare p = peekByteOff p 8
setSpare :: Ptr PositionSetMemory -> Ptr Word64 -> IO ()
setSpare p = pokeByteOff p 8
getBits :: Ptr PositionSetMemory -> IO Int
getBits p = peekByteOff p 16
setBits :: Ptr PositionSetMemory -> Int -> IO ()
setBits p = pokeByteOff p 16
getRoom :: Ptr PositionSetMemory -> IO Int
getRoom p = peekByteOff p 24
setRoom :: Ptr PositionSetMemory -> Int -> IO ()
setRoom p = pokeByteOff p 24
getSpareRoom :: Ptr PositionSetMemory -> IO Int
getSpareRoom p = peekByteOff p 32
setSpareRoom :: Ptr PositionSetMemory -> Int -> IO ()
setSpareRoom p = pokeByteOff p 32
getGeneration :: Ptr PositionSetMemory -> IO Int
getGeneration p = peekByteOff p 40
setGeneration :: Ptr PositionSetMemory -> Int -> IO ()
setGeneration p = pokeByteOff p 40
getUsed :: Ptr PositionSetMemory -> IO Int
getUsed p = peekByteOff p 48
setUsed :: Ptr PositionSetMemory -> Int -> IO ()
setUsed p = pokeByteOff p 48

setStart :: Ptr PositionSetMemory -> IO ()
setStart s = do
  setBits s FIRST_BITS
  setRoom s FIRST_BITS
  setGeneration s 1
  setUsed s 0
  setSpareRoom s 0
  t1 <- new64 (SLOT `unsafeShiftL` FIRST_BITS)
  setSlots s t1
  t2 <- new64 SLOT
  setSpare s t2
  pure ()

setClear :: Ptr PositionSetMemory -> IO ()
setClear s = do
  let
    loop1 = do
      t1 <- getBits s
      t4 <- if t1 > FIRST_BITS then do { t2 <- getUsed s; t3 <- getBits s; pure (40 * t2 < (7 `unsafeShiftL` t3)) } else pure False
      if t4 then do
        t5 <- getBits s   -- as large as the last search needed
        setBits s (t5 - 1)
        loop1
      else pure ()
  loop1
  t6 <- getGeneration s
  when (t6 > 2147483392) $ do
    setGeneration s 0
    t7 <- getRoom s
    let end1 = SLOT `unsafeShiftL` t7
    let
      loop2 i = do
        if i < end1 then do
          t8 <- getSlots s
          put64 t8 i 0
          loop2 (i + 1)
        else pure ()
    loop2 0
    t9 <- getSpareRoom s
    let end2 = SLOT `unsafeShiftL` t9
    let
      loop3 i1 = do
        if i1 < end2 then do
          t10 <- getSpare s
          put64 t10 i1 0
          loop3 (i1 + 1)
        else pure ()
    loop3 0
  t11 <- getGeneration s
  setGeneration s (t11 + 1)
  setUsed s 0
  pure ()

-- Where in a table of 1 << bits slots the search for a code begins.
codeHash :: Word64 -> Word64 -> Word64 -> Word64 -> Int -> Int
codeHash a b c d bits =
  let mixed = a `xor` ((b `unsafeShiftL` 16) .|. (b `unsafeShiftR` 48)) `xor` ((c `unsafeShiftL` 32) .|. (c `unsafeShiftR` 32)) `xor` ((d `unsafeShiftL` 48) .|. (d `unsafeShiftR` 16)) in
  fromIntegral ((mixed * 0x9E3779B97F4A7C15) `unsafeShiftR` (64 - bits))
{-# INLINE codeHash #-}

-- The slot of the code k[at..]: its own, or the free one where it goes.
setFind :: Ptr PositionSetMemory -> Ptr Word64 -> Int -> IO Int
setFind s k at_ = do
  a <- get64 k at_
  b <- get64 k (at_ + 1)
  c <- get64 k (at_ + 2)
  d <- get64 k (at_ + 3)
  t5 <- getBits s
  let slot = codeHash a b c d t5
  t6 <- getBits s
  let last_ = (1 `unsafeShiftL` t6) - 1
  let i = SLOT * slot
  let
    loop1 slot1 i1 = do
      t7 <- getSlots s
      t8 <- get64 t7 i1
      t9 <- getGeneration s
      t21 <- if fromIntegral (t8 `unsafeShiftR` 16) == t9 then do { t10 <- getSlots s; t11 <- get64 t10 (i1 + 1); t14 <- if t11 /= a then pure True else do { t12 <- getSlots s; t13 <- get64 t12 (i1 + 2); pure (t13 /= b) }; t17 <- if t14 then pure True else do { t15 <- getSlots s; t16 <- get64 t15 (i1 + 3); pure (t16 /= c) }; t20 <- if t17 then pure True else do { t18 <- getSlots s; t19 <- get64 t18 (i1 + 4); pure (t19 /= d) }; pure t20 } else pure False
      if t21 then do
        let slot2 = (slot1 + 1) .&. last_
        let i2 = SLOT * slot2
        loop1 slot2 i2
      else pure i1
  i3 <- loop1 slot i
  pure i3
{-# INLINE setFind #-}

-- Twice the slots: the positions move into the other table, under a new generation.
setGrow :: Ptr PositionSetMemory -> IO ()
setGrow s = do
  old <- getSlots s
  t2 <- getBits s
  let size = 1 `unsafeShiftL` t2
  before <- getGeneration s
  room <- getRoom s
  t5 <- getBits s
  setBits s (t5 + 1)
  t6 <- getSpareRoom s
  t7 <- getBits s
  when (t6 < t7) $ do
    t8 <- getSpare s
    free t8
    t9 <- getBits s
    t10 <- new64 (SLOT `unsafeShiftL` t9)
    setSpare s t10
    t11 <- getBits s
    setSpareRoom s t11
  t12 <- getSpare s
  setSlots s t12
  t13 <- getSpareRoom s
  setRoom s t13
  setSpare s old
  setSpareRoom s room
  t14 <- getGeneration s
  setGeneration s (t14 + 1)
  let
    loop1 i = do
      if i < SLOT * size then do
        t15 <- get64 old i
        if fromIntegral (t15 `unsafeShiftR` 16) /= before then loop1 (i + 5) else do
        to <- setFind s old (i + 1)
        t17 <- getGeneration s
        t18 <- get64 old i
        t19 <- getSlots s
        put64 t19 to (((fromIntegral t17) `unsafeShiftL` 16) .|. (t18 .&. 0x000000000000FFFF))
        let
          loop2 j = do
            if j < SLOT then do
              t20 <- get64 old (i + j)
              t21 <- getSlots s
              put64 t21 (to + j) t20
              loop2 (j + 1)
            else pure ()
        loop2 1
        loop1 (i + 5)
      else pure ()
  loop1 0
  pure ()

setHas :: Ptr PositionSetMemory -> Ptr Word64 -> Int -> IO Bool
setHas s k at_ = do
  t1 <- getSlots s
  t2 <- setFind s k at_
  t3 <- get64 t1 t2
  t4 <- getGeneration s
  pure (fromIntegral (t3 `unsafeShiftR` 16) == t4)
{-# INLINE setHas #-}

-- The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
setPut :: Ptr PositionSetMemory -> Ptr Word64 -> Int -> Int -> IO Int
setPut s k at_ tag = do
  i <- setFind s k at_
  t2 <- getSlots s
  t3 <- get64 t2 i
  t4 <- getGeneration s
  if fromIntegral (t3 `unsafeShiftR` 16) == t4 then do
    t5 <- getSlots s
    t6 <- get64 t5 i
    pure (fromIntegral (t6 .&. 0x000000000000FFFF))
  else do
  t7 <- getGeneration s
  t8 <- getSlots s
  put64 t8 i (((fromIntegral t7) `unsafeShiftL` 16) .|. fromIntegral tag)
  let
    loop1 j = do
      if j < WORDS then do
        t9 <- get64 k (at_ + j)
        t10 <- getSlots s
        put64 t10 (i + 1 + j) t9
        loop1 (j + 1)
      else pure ()
  loop1 0
  t11 <- getUsed s
  setUsed s (t11 + 1)
  t12 <- getUsed s
  t13 <- getBits s
  when (10 * t12 > (7 `unsafeShiftL` t13)) $ do
    setGrow s
  pure ((-1))
{-# INLINE setPut #-}

-- A new tag for a code of the set.
setTag :: Ptr PositionSetMemory -> Ptr Word64 -> Int -> Int -> IO ()
setTag s k at_ tag = do
  i <- setFind s k at_
  t2 <- getGeneration s
  t3 <- getSlots s
  put64 t3 i (((fromIntegral t2) `unsafeShiftL` 16) .|. fromIntegral tag)
  pure ()
{-# INLINE setTag #-}

-- ==== 8. The static tests: the sides that can never be mated ====

-- The side asked about is the one that is to be proven unable to be mated (the flagged side); the
-- other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
-- these bits.
pattern ASK_WHITE, ASK_BLACK :: Int
pattern ASK_WHITE = 1
pattern ASK_BLACK = 2
askBit :: Int -> Int
askBit colour =
  if colour == WHITE then ASK_WHITE else ASK_BLACK
{-# INLINE askBit #-}

-- The material test: has the mater of `flagged` too little material to mate at all?
materialTest :: Ptr PositionMemory -> Int -> IO Bool
materialTest p flagged = do
  let mater = flagged `xor` WHITE
  t1 <- men p (mater .|. ROOK)
  t2 <- men p (mater .|. QUEEN)
  if (t1 .|. t2) /= 0 then pure False else do
  knights <- men p (mater .|. KNIGHT)
  bishops <- men p (mater .|. BISHOP)
  if (knights .|. bishops) == 0 then do
    t5 <- men p (mater .|. PAWN)
    pure (t5 == 0)
  else do
  t6 <- men p (WHITE .|. PAWN)
  t7 <- men p (BLACK .|. PAWN)
  if (t6 .|. t7) /= 0 then pure False else do
  ownKnights <- men p (flagged .|. KNIGHT)
  ownBishops <- men p (flagged .|. BISHOP)
  if knights /= 0 then if bishops == 0 && not (several knights) then do { t10 <- men p (flagged .|. ROOK); pure ((ownKnights .|. ownBishops .|. t10) == 0) } else pure False else do
  let dark = (bishops .&. darkSquares) /= 0
  let light = (bishops .&. complement darkSquares) /= 0
  if dark && light then pure False else do
  pure ((ownKnights .|. (ownBishops .&. (if dark then complement darkSquares else darkSquares))) == 0)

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

lockTest :: Ptr PositionMemory -> Int -> IO Int
lockTest p ask = do
  t1 <- getEnPassant p
  if t1 /= NO_SQUARE then pure 0 else do { t2 <- getSide p; t3 <- getCastling p; t4 <- lockBoard (bbOf p) t2 t3 ask; pure t4 }

-- Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
-- detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
pattern TEST_MATERIAL, TEST_LOCK, TEST_BOTH :: Int
pattern TEST_MATERIAL = 1
pattern TEST_LOCK = 2
pattern TEST_BOTH = 3

-- Of the sides in ask, those the static tests in `tests` prove.
staticTests :: Ptr PositionMemory -> Int -> Int -> IO Int
staticTests p ask tests = do
  proven2 <- if (tests .&. TEST_MATERIAL) /= 0 then do
      t2 <- if (ask .&. ASK_WHITE) /= 0 then do { t1 <- materialTest p WHITE; pure t1 } else pure False
      let proven = if t2 then 0 .|. ASK_WHITE else 0
      t4 <- if (ask .&. ASK_BLACK) /= 0 then do { t3 <- materialTest p BLACK; pure t3 } else pure False
      if t4 then do
        let proven1 = proven .|. ASK_BLACK
        pure proven1
      else pure proven
    else pure 0
  proven4 <- if (tests .&. TEST_LOCK) /= 0 && (ask .&. complement proven2) /= 0 then do
      t6 <- lockTest p (ask .&. complement proven2)
      let proven3 = proven2 .|. t6
      pure proven3
    else pure proven2
  pure proven4

-- Is the side to move in a pawn's check?
pawnCheck :: Ptr PositionMemory -> IO Bool
pawnCheck p = do
  t1 <- getSide p
  t2 <- men p (t1 .|. KING)
  t3 <- getSide p
  t4 <- getSide p
  t5 <- men p ((t4 `xor` WHITE) .|. PAWN)
  pure ((pawnHits t2 (t3 == WHITE) .&. t5) /= 0)
{-# INLINE pawnCheck #-}

-- ==== 9. The stuck mater and the stalemated side, move by move ====

-- With the side asked about to move and a mater of a king and pawns: does every legal move of that side
-- leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
-- mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
-- whatever the mater plays, the side asked about (a king and pawns) is stalemated.

-- Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
-- behind a double step just made (64: none). An en passant capture counts even where a pin along
-- the rank forbids it, so "none" is always right.
canMove :: Ptr Word64 -> Int -> Int -> IO Bool
canMove b mover enPassant = do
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
  let passant = if enPassant < 64 then bit enPassant else 0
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
leavesAMove b side from to kind now two enPassant quiet = do
  let mater = side `xor` WHITE
  allocaBytes 128 $ \after -> do
  let t = bit to
  taken <- if enPassant then pure (ahead t (mater == WHITE)) else do { t1 <- get64 b mater; pure (t .&. t1) }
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
everyMoveSticks b side castling enPassant quiet noneIsRight = do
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
          let passant = if enPassant == NO_SQUARE then 0 else bit enPassant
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

-- The stuck mater, for the side to move.
stuckMater :: Ptr PositionMemory -> Int -> IO Bool
stuckMater p flagged = do
  t1 <- getSide p
  if t1 == flagged then do { t2 <- getCastling p; t3 <- getEnPassant p; t4 <- everyMoveSticks (bbOf p) flagged t2 t3 False True; pure t4 } else pure False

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

stalematedSide :: Ptr PositionMemory -> Int -> IO Bool
stalematedSide p flagged = do
  t1 <- getEnPassant p
  if t1 == NO_SQUARE then do { t2 <- getSide p; t3 <- getCastling p; t4 <- stalematedOn (bbOf p) t2 t3 flagged; pure t4 } else pure False

-- Of the sides in ask not yet in proven, those it proves, with proven.
stalematedSides :: Ptr PositionMemory -> Int -> Int -> IO Int
stalematedSides p ask proven = do
  let open_ = ask .&. complement proven
  t2 <- if (open_ .&. ASK_WHITE) /= 0 then do { t1 <- stalematedSide p WHITE; pure t1 } else pure False
  let proven1 = if t2 then proven .|. ASK_WHITE else proven
  t4 <- if (open_ .&. ASK_BLACK) /= 0 then do { t3 <- stalematedSide p BLACK; pure t3 } else pure False
  let proven2 = if t4 then proven1 .|. ASK_BLACK else proven1
  pure proven2

-- ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

-- Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
-- men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
-- (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
-- as if only the pawns stood on the board, and the king asked about helps.
pattern MAX_LEFT, LEVELS, FAR, EXACT_MEN, MAX_PLACES :: Int
pattern MAX_LEFT = 40
pattern LEVELS = 21
pattern FAR = 63
pattern EXACT_MEN = 4
pattern MAX_PLACES = 8192

-- The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
-- on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
pattern MATER_KING, OTHER_KING :: Int
pattern MATER_KING = 7
pattern OTHER_KING = 0

-- The region of one pawn structure and one mater.
data RegionMemory
getStarted :: Ptr RegionMemory -> IO Bool
getStarted p = getFlag (plusPtr p 0) 0
setStarted :: Ptr RegionMemory -> Bool -> IO ()
setStarted p = putFlag (plusPtr p 0) 0
getWp :: Ptr RegionMemory -> IO Word64   -- the pawns
getWp p = peekByteOff p 8
setWp :: Ptr RegionMemory -> Word64 -> IO ()
setWp p = pokeByteOff p 8
getBp :: Ptr RegionMemory -> IO Word64
getBp p = peekByteOff p 16
setBp :: Ptr RegionMemory -> Word64 -> IO ()
setBp p = pokeByteOff p 16
getMater :: Ptr RegionMemory -> IO Int   -- helpers: how many men besides the king the side asked about has
getMater p = peekByteOff p 24
setMater :: Ptr RegionMemory -> Int -> IO ()
setMater p = pokeByteOff p 24
getRegionHelpers :: Ptr RegionMemory -> IO Int
getRegionHelpers p = peekByteOff p 32
setRegionHelpers :: Ptr RegionMemory -> Int -> IO ()
setRegionHelpers p = pokeByteOff p 32
getKings :: Ptr RegionMemory -> IO Word64   -- where the king asked about may stand
getKings p = peekByteOff p 40
setKings :: Ptr RegionMemory -> Word64 -> IO ()
setKings p = pokeByteOff p 40
getDepth :: Ptr RegionMemory -> IO Int   -- the tables go this many moves deep
getDepth p = peekByteOff p 48
setDepth :: Ptr RegionMemory -> Int -> IO ()
setDepth p = pokeByteOff p 48
getStamp :: Ptr RegionMemory -> IO Int   -- what is stamped lower belongs to a region before this one
getStamp p = peekByteOff p 56
setStamp :: Ptr RegionMemory -> Int -> IO ()
setStamp p = pokeByteOff p 56
getMade :: Ptr RegionMemory -> IO (Ptr Int)   -- [index * 64 + square]: the stamp of the man's rows of tables
getMade p = peekByteOff p 64
setMade :: Ptr RegionMemory -> Ptr Int -> IO ()
setMade p = pokeByteOff p 64
-- [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
getReach :: Ptr RegionMemory -> IO (Ptr Word64)
getReach p = peekByteOff p 72
setReach :: Ptr RegionMemory -> Ptr Word64 -> IO ()
setReach p = pokeByteOff p 72
getHits :: Ptr RegionMemory -> IO (Ptr Word64)   -- and what it may then attack
getHits p = peekByteOff p 80
setHits :: Ptr RegionMemory -> Ptr Word64 -> IO ()
setHits p = pokeByteOff p 80
getAttack :: Ptr RegionMemory -> IO (Ptr Word64)   -- [index * 64 + square]: what it attacks from there
getAttack p = peekByteOff p 88
setAttack :: Ptr RegionMemory -> Ptr Word64 -> IO ()
setAttack p = pokeByteOff p 88
getRegionMoves :: Ptr RegionMemory -> IO (Ptr Word8)   -- [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
getRegionMoves p = peekByteOff p 96
setRegionMoves :: Ptr RegionMemory -> Ptr Word8 -> IO ()
setRegionMoves p = pokeByteOff p 96
getSlot :: Ptr RegionMemory -> IO (Ptr Word8)   -- [k * 64 + square]: the square's number in the net on k
getSlot p = peekByteOff p 104
setSlot :: Ptr RegionMemory -> Ptr Word8 -> IO ()
setSlot p = pokeByteOff p 104
getFlight :: Ptr RegionMemory -> IO (Ptr Word8)   -- [k * 9 + number]: the other way round
getFlight p = peekByteOff p 112
setFlight :: Ptr RegionMemory -> Ptr Word8 -> IO ()
setFlight p = pokeByteOff p 112
getNet :: Ptr RegionMemory -> IO (Ptr Word64)   -- [k]: the squares of the net on k
getNet p = peekByteOff p 120
setNet :: Ptr RegionMemory -> Ptr Word64 -> IO ()
setNet p = pokeByteOff p 120
getWhole :: Ptr RegionMemory -> IO (Ptr Int)   -- [k]: the mask of them all
getWhole p = peekByteOff p 128
setWhole :: Ptr RegionMemory -> Ptr Int -> IO ()
setWhole p = pokeByteOff p 128
-- [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
getFrontAt :: Ptr RegionMemory -> IO (Ptr Int)
getFrontAt p = peekByteOff p 136
setFrontAt :: Ptr RegionMemory -> Ptr Int -> IO ()
setFrontAt p = pokeByteOff p 136
-- lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
getFronts :: Ptr RegionMemory -> IO (Ptr Int)
getFronts p = peekByteOff p 144
setFronts :: Ptr RegionMemory -> Ptr Int -> IO ()
setFronts p = pokeByteOff p 144
getFirstFront :: Ptr RegionMemory -> IO Int
getFirstFront p = peekByteOff p 152
setFirstFront :: Ptr RegionMemory -> Int -> IO ()
setFirstFront p = pokeByteOff p 152
getFrontsUsed :: Ptr RegionMemory -> IO Int
getFrontsUsed p = peekByteOff p 160
setFrontsUsed :: Ptr RegionMemory -> Int -> IO ()
setFrontsUsed p = pokeByteOff p 160
getFrontsSize :: Ptr RegionMemory -> IO Int
getFrontsSize p = peekByteOff p 168
setFrontsSize :: Ptr RegionMemory -> Int -> IO ()
setFrontsSize p = pokeByteOff p 168
-- the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
getPlaces :: Ptr RegionMemory -> IO (Ptr Word64)
getPlaces p = peekByteOff p 176
setPlaces :: Ptr RegionMemory -> Ptr Word64 -> IO ()
setPlaces p = pokeByteOff p 176
getPlaceSlots :: Ptr RegionMemory -> IO (Ptr Int)   -- their hash table: firstPlace + number, or less for a free slot
getPlaceSlots p = peekByteOff p 184
setPlaceSlots :: Ptr RegionMemory -> Ptr Int -> IO ()
setPlaceSlots p = pokeByteOff p 184
getFirstPlace :: Ptr RegionMemory -> IO Int
getFirstPlace p = peekByteOff p 192
setFirstPlace :: Ptr RegionMemory -> Int -> IO ()
setFirstPlace p = pokeByteOff p 192
getPlacesUsed :: Ptr RegionMemory -> IO Int
getPlacesUsed p = peekByteOff p 200
setPlacesUsed :: Ptr RegionMemory -> Int -> IO ()
setPlacesUsed p = pokeByteOff p 200
getPlacesSize :: Ptr RegionMemory -> IO Int
getPlacesSize p = peekByteOff p 208
setPlacesSize :: Ptr RegionMemory -> Int -> IO ()
setPlacesSize p = pokeByteOff p 208
getGapAt :: Ptr RegionMemory -> IO (Ptr Int)   -- [placement * 64 + k]: where in gaps the list for a mate on k begins
getGapAt p = peekByteOff p 216
setGapAt :: Ptr RegionMemory -> Ptr Int -> IO ()
setGapAt p = pokeByteOff p 216
-- lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
getGaps :: Ptr RegionMemory -> IO (Ptr Int)
getGaps p = peekByteOff p 224
setGaps :: Ptr RegionMemory -> Ptr Int -> IO ()
setGaps p = pokeByteOff p 224
getGapsUsed :: Ptr RegionMemory -> IO Int
getGapsUsed p = peekByteOff p 232
setGapsUsed :: Ptr RegionMemory -> Int -> IO ()
setGapsUsed p = pokeByteOff p 232
getGapsSize :: Ptr RegionMemory -> IO Int
getGapsSize p = peekByteOff p 240
setGapsSize :: Ptr RegionMemory -> Int -> IO ()
setGapsSize p = pokeByteOff p 240

pattern PLACE :: Int
pattern PLACE = 5
regionStart :: Ptr RegionMemory -> IO ()
regionStart r = do
  setStarted r True
  setMater r ((-1))
  setStamp r 0
  t1 <- newInt 512
  setMade r t1
  t2 <- new64 (512 * LEVELS)
  setReach r t2
  t3 <- new64 (512 * LEVELS)
  setHits r t3
  t4 <- new64 512
  setAttack r t4
  t5 <- newByte (512 * 64)
  setRegionMoves r t5
  t6 <- newByte 4096
  setSlot r t6
  t7 <- newByte (64 * 9)
  setFlight r t7
  t8 <- new64 64
  setNet r t8
  t9 <- newInt 64
  setWhole r t9
  t10 <- newInt (512 * 64)
  setFrontAt r t10
  setFrontsUsed r 1
  setFrontsSize r 4096
  t11 <- getFrontsSize r
  t12 <- newInt t11
  setFronts r t12
  setFirstPlace r 1
  setPlacesUsed r 0
  setPlacesSize r 256
  t13 <- getPlacesSize r
  t14 <- new64 (PLACE * t13)
  setPlaces r t14
  t15 <- getPlacesSize r
  t16 <- newInt (2 * t15)
  setPlaceSlots r t16
  t17 <- getPlacesSize r
  t18 <- newInt (64 * t17)
  setGapAt r t18
  setGapsSize r 4096
  t19 <- getGapsSize r
  t20 <- newInt t19
  setGaps r t20
  pure ()

forgetPlaces :: Ptr RegionMemory -> IO ()
forgetPlaces r = do
  t1 <- getFirstPlace r
  t2 <- getPlacesUsed r
  setFirstPlace r (t1 + t2)
  setPlacesUsed r 0
  setGapsUsed r 0
  t3 <- getFirstPlace r
  if t3 < 1073741824 then pure () else do
  setFirstPlace r 1
  t4 <- getPlacesSize r
  let end1 = 2 * t4
  let
    loop1 i = do
      if i < end1 then do
        t5 <- getPlaceSlots r
        putInt t5 i 0
        loop1 (i + 1)
      else pure ()
  loop1 0
  pure ()

-- The region of the pawns wp and bp, with nothing in its tables yet.
regionOpen :: Ptr RegionMemory -> Word64 -> Word64 -> Int -> Int -> Int -> IO ()
regionOpen r wp bp mater helpers depth = do
  let materHits = if mater == WHITE then pawnHits wp True else pawnHits bp False
  let own = if mater == WHITE then bp else wp
  setWp r wp
  setBp r bp
  setMater r mater
  setRegionHelpers r helpers
  setDepth r depth
  setKings r (complement (wp .|. bp .|. materHits))
  t1 <- getStamp r
  setStamp r (t1 + 1)
  t2 <- getFrontsUsed r
  when (t2 > 1000000) $ do
    let
      loop1 i = do
        if i < 512 * (64 :: Int) then do
          t3 <- getFrontAt r
          putInt t3 i 0
          loop1 (i + 1)
        else pure ()
    loop1 0
    setFrontsUsed r 1
  t4 <- getFrontsUsed r
  setFirstFront r t4
  rest <- getKings r
  let
    loop2 rest1 = do
      if rest1 /= 0 then do
        let k = lsb rest1
        let flights = at kingFrom k .&. complement own .&. complement materHits
        let rest2 = rest1 .&. (rest1 - 1)
        t6 <- getNet r
        put64 t6 k (flights .|. bit k)
        t7 <- getSlot r
        putByte t7 (k * 64 + k) 0
        t8 <- getFlight r
        putByte t8 (k * 9) k
        let
          loop3 n flights1 = do
            if flights1 /= 0 then do
              let sq = lsb flights1
              let flights2 = flights1 .&. (flights1 - 1)
              t9 <- getSlot r
              putByte t9 (k * 64 + sq) n
              t10 <- getFlight r
              putByte t10 (k * 9 + n) sq
              let n1 = n + 1
              loop3 n1 flights2
            else pure n
        n2 <- loop3 1 flights
        t11 <- getWhole r
        putInt t11 k ((1 `unsafeShiftL` n2) - 1)
        loop2 rest2
      else pure ()
  loop2 rest
  let
    loop4 sq1 = do
      if sq1 < (64 :: Int) then do
        let rook = rookFrom sq1 (wp .|. bp)
        let bishop = bishopFrom sq1 (wp .|. bp)
        t12 <- getAttack r
        put64 t12 (OTHER_KING * 64 + sq1) (at kingFrom sq1)
        t13 <- getAttack r
        put64 t13 (MATER_KING * 64 + sq1) (at kingFrom sq1)
        t14 <- getAttack r
        put64 t14 (KNIGHT * 64 + sq1) (at knightFrom sq1)
        t15 <- getAttack r
        put64 t15 (BISHOP * 64 + sq1) bishop
        t16 <- getAttack r
        put64 t16 (ROOK * 64 + sq1) rook
        t17 <- getAttack r
        put64 t17 (QUEEN * 64 + sq1) (rook .|. bishop)
        loop4 (sq1 + 1)
      else pure ()
  loop4 0
  forgetPlaces r
  pure ()

rowsMade :: Ptr RegionMemory -> Int -> IO Bool
rowsMade r row = do
  t1 <- getMade r
  t2 <- getInt t1 row
  t3 <- getStamp r
  pure (t2 == t3)
{-# INLINE rowsMade #-}

-- The rows of the tables for one man (index, on sq): the walk from its square, move by move.
makeRows :: Ptr RegionMemory -> Int -> Int -> IO ()
makeRows r index_ sq = do
  let from = index_ * 64 + sq
  t1 <- getWp r
  t2 <- getBp r
  let open_ = complement (t1 .|. t2)
  let seen = bit sq
  t3 <- getAttack r
  hits <- get64 t3 from
  t5 <- getStamp r
  t6 <- getMade r
  putInt t6 from t5
  open2 <- if index_ == MATER_KING || index_ == OTHER_KING then do
      t7 <- getMater r
      let white = (index_ == MATER_KING) == (t7 == WHITE)
      t10 <- if white then do { t8 <- getBp r; pure (pawnHits t8 False) } else do { t9 <- getWp r; pure (pawnHits t9 True) }
      let open1 = open_ .&. complement t10
      pure open1
    else pure open_
  let
    loop1 to = do
      if to < (64 :: Int) then do
        t11 <- getRegionMoves r
        putByte t11 (from * 64 + to) FAR
        loop1 (to + 1)
      else pure ()
  loop1 0
  t12 <- getRegionMoves r
  putByte t12 (from * 64 + sq) 0
  t13 <- getReach r
  put64 t13 (from * LEVELS) seen
  t14 <- getHits r
  put64 t14 (from * LEVELS) hits
  t15 <- getDepth r
  let end1 = t15
  let
    loop2 m seen1 hits1 = do
      if m <= end1 then do
        let fresh = hits1 .&. open2 .&. complement seen1
        let seen2 = seen1 .|. fresh
        let
          loop3 hits2 fresh1 = do
            if fresh1 /= 0 then do
              let to1 = lsb fresh1
              let fresh2 = fresh1 .&. (fresh1 - 1)
              t16 <- getAttack r
              t17 <- get64 t16 (index_ * 64 + to1)
              let hits3 = hits2 .|. t17
              t18 <- getRegionMoves r
              putByte t18 (from * 64 + to1) m
              loop3 hits3 fresh2
            else pure hits2
        hits4 <- loop3 hits1 fresh
        t19 <- getReach r
        put64 t19 (from * LEVELS + m) seen2
        t20 <- getHits r
        put64 t20 (from * LEVELS + m) hits4
        loop2 (m + 1) seen2 hits4
      else pure ()
  loop2 1 seen hits
  pure ()

-- The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
makeFront :: Ptr RegionMemory -> Int -> Int -> Int -> IO Int
makeFront r index_ sq k = do
  t1 <- getFrontsUsed r
  t2 <- getFrontsSize r
  when (t1 + 600 > t2) $ do
    t3 <- getFronts r
    t4 <- getFrontsSize r
    t5 <- getFrontsSize r
    t6 <- grown t3 t4 (2 * t5)
    setFronts r t6
    t7 <- getFrontsSize r
    setFrontsSize r (t7 * 2)
  at_ <- getFrontsUsed r
  let end = at_ + 1
  let from = (index_ * 64 + sq) * LEVELS
  -- a man never stands on k, and the mater's king neither gives the check nor stands next to k
  net <- if index_ == MATER_KING then do { t9 <- getNet r; t10 <- get64 t9 k; pure (t10 .&. complement (bit k)) } else do { t11 <- getNet r; t12 <- get64 t11 k; pure t12 }
  let
    loop1 useful rest = do
      if rest /= 0 then do
        t14 <- getAttack r
        t15 <- get64 t14 (index_ * 64 + lsb rest)
        let useful1 = useful .|. t15
        let rest1 = rest .&. (rest - 1)
        loop1 useful1 rest1
      else pure useful
  useful2 <- loop1 0 net
  let useful3 = useful2 .&. (if index_ == MATER_KING then complement (at kingFrom k) .&. complement (bit k) else complement (bit k))
  t16 <- getDepth r
  let end1 = t16
  let
    loop2 m end2 all_ before = do
      if m <= end1 then do
        t17 <- getReach r
        t18 <- get64 t17 (from + m)
        let squares = t18 .&. complement before .&. useful3
        t19 <- getReach r
        before1 <- get64 t19 (from + m)
        let
          loop3 end3 all1 squares1 = do
            if squares1 /= 0 then do
              t21 <- getAttack r
              t22 <- get64 t21 (index_ * 64 + lsb squares1)
              let w = t22 .&. net
              let squares2 = squares1 .&. (squares1 - 1)
              let
                loop4 w1 mask = do
                  if w1 /= 0 then do
                    t23 <- getSlot r
                    t24 <- getByte t23 (k * 64 + lsb w1)
                    let mask1 = mask .|. (1 `unsafeShiftL` t24)
                    let w2 = w1 .&. (w1 - 1)
                    loop4 w2 mask1
                  else pure mask
              mask2 <- loop4 w 0
              let
                loop5 i useless = do
                  if i < end3 then do
                    t25 <- getFronts r
                    t26 <- getInt t25 i
                    if (t26 .&. mask2) == mask2 then loop5 (i + 1) True else loop5 (i + 1) useless
                  else pure useless
              useless1 <- loop5 (at_ + 1) False
              if useless1 then loop3 end3 all1 squares2 else do
              let kept = at_ + 1   -- drop the ways of the same cost that cover less
              let
                loop6 i1 kept1 = do
                  if i1 < end3 then do
                    t27 <- getFronts r
                    way <- getInt t27 i1
                    if (way `unsafeShiftR` 9) == m && (way .&. 511 .&. complement mask2) == 0 then loop6 (i1 + 1) kept1 else do
                    t29 <- getFronts r
                    putInt t29 kept1 way
                    let kept2 = kept1 + 1
                    loop6 (i1 + 1) kept2
                  else pure kept1
              kept3 <- loop6 (at_ + 1) kept
              t30 <- getFronts r
              putInt t30 kept3 ((m `unsafeShiftL` 9) .|. mask2)
              let end4 = kept3 + 1
              let all2 = all1 .|. mask2
              loop3 end4 all2 squares2
            else pure (end3, all1)
        (end5, all3) <- loop3 end2 all_ squares
        loop2 (m + 1) end5 all3 before1
      else pure (end2, all_)
  (end6, all4) <- loop2 0 end 0 0
  t31 <- getFronts r
  putInt t31 at_ all4
  t32 <- getFronts r
  putInt t32 end6 ((-1))
  setFrontsUsed r (end6 + 1)
  t33 <- getFrontAt r
  putInt t33 ((index_ * 64 + sq) * 64 + k) at_
  pure at_

-- The searches under a move rule (section 11 has the others): one region at a time.
data ClockMemory
regionsOf :: Ptr ClockMemory -> Int -> Ptr RegionMemory   -- the last region of each mater: 0 Black, 1 White
regionsOf p i = plusPtr p (0 + 248 * i)
getRegion :: Ptr ClockMemory -> IO (Ptr RegionMemory)
getRegion p = peekByteOff p 496
setRegion :: Ptr ClockMemory -> Ptr RegionMemory -> IO ()
setRegion p = pokeByteOff p 496
materIndexOf :: Ptr ClockMemory -> Ptr Int   -- the men on the board now, but the pawns
materIndexOf p = plusPtr p 504
materSquareOf :: Ptr ClockMemory -> Ptr Int
materSquareOf p = plusPtr p 632
getMaterMen :: Ptr ClockMemory -> IO Int
getMaterMen p = peekByteOff p 760
setMaterMen :: Ptr ClockMemory -> Int -> IO ()
setMaterMen p = pokeByteOff p 760
helperIndexOf :: Ptr ClockMemory -> Ptr Int
helperIndexOf p = plusPtr p 768
helperSquareOf :: Ptr ClockMemory -> Ptr Int
helperSquareOf p = plusPtr p 896
getClockHelpers :: Ptr ClockMemory -> IO Int
getClockHelpers p = peekByteOff p 1024
setClockHelpers :: Ptr ClockMemory -> Int -> IO ()
setClockHelpers p = pokeByteOff p 1024
getKing :: Ptr ClockMemory -> IO Int
getKing p = peekByteOff p 1032
setKing :: Ptr ClockMemory -> Int -> IO ()
setKing p = pokeByteOff p 1032
pushesOf :: Ptr ClockMemory -> Ptr Word64   -- by colour: where its pawns can step, what they attack, the pawns worth taking
pushesOf p = plusPtr p 1040
pawnsHitOf :: Ptr ClockMemory -> Ptr Word64
pawnsHitOf p = plusPtr p 1056
preyOf :: Ptr ClockMemory -> Ptr Word64
preyOf p = plusPtr p 1072
pawnTakesOf :: Ptr ClockMemory -> Ptr Int   -- can one of its pawns take a pawn; is a man worth taking
pawnTakesOf p = plusPtr p 1088
victimOf :: Ptr ClockMemory -> Ptr Int
victimOf p = plusPtr p 1104
foundOf :: Ptr ClockMemory -> Ptr Int   -- the list being made; no way of this many moves or more can add to it
foundOf p = plusPtr p 1232
getFoundCount :: Ptr ClockMemory -> IO Int
getFoundCount p = peekByteOff p 3280
setFoundCount :: Ptr ClockMemory -> Int -> IO ()
setFoundCount p = pokeByteOff p 3280
getLimit :: Ptr ClockMemory -> IO Int
getLimit p = peekByteOff p 3288
setLimit :: Ptr ClockMemory -> Int -> IO ()
setLimit p = pokeByteOff p 3288
frontOf :: Ptr ClockMemory -> Ptr Int   -- the men's fronts, and all that the men from each on can cover
frontOf p = plusPtr p 3296
beyondOf :: Ptr ClockMemory -> Ptr Int
beyondOf p = plusPtr p 3424

-- Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
addGap :: Ptr ClockMemory -> Int -> Int -> IO ()
addGap c cost open_ = do
  t1 <- getFoundCount c
  let end1 = t1
  let
    next1 = do
      t2 <- getFoundCount c
      let end2 = t2
      let
        loop2 i n = do
          if i < end2 then do
            gap <- getInt (foundOf c) i
            if (gap `unsafeShiftR` 9) >= cost && (open_ .&. complement gap) == 0 then loop2 (i + 1) n else do
            putInt (foundOf c) n gap
            let n1 = n + 1
            loop2 (i + 1) n1
          else pure n
      n2 <- loop2 0 0
      putInt (foundOf c) n2 ((cost `unsafeShiftL` 9) .|. open_)
      setFoundCount c (n2 + 1)
      if open_ == 0 then do
        setLimit c cost
        pure ()
      else pure ()
    loop1 i1 = do
      if i1 < end1 then do
        t4 <- getInt (foundOf c) i1
        t6 <- if (t4 `unsafeShiftR` 9) <= cost then do { t5 <- getInt (foundOf c) i1; pure ((t5 .&. 511 .&. complement open_) == 0) } else pure False
        if t6 then pure () else do
        loop1 (i1 + 1)
      else next1
  loop1 0

-- Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
mayLeave :: Ptr ClockMemory -> Int -> IO Bool
mayLeave c open_ = do
  if (open_ .&. 1) == 0 then do { t1 <- getClockHelpers c; pure (at bitsIn open_ <= t1) } else pure False
{-# INLINE mayLeave #-}

-- Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
coverNet :: Ptr ClockMemory -> Int -> Int -> Int -> Int -> IO ()
coverNet c whole j cost covered = do
  t1 <- getRegion c
  fronts <- getFronts t1
  t3 <- getInt (beyondOf c) j
  let best = whole .&. complement (covered .|. t3)
  t4 <- getInt (frontOf c) j
  let i = t4 + 1
  t5 <- mayLeave c best
  if not t5 then pure () else do
  t6 <- getFoundCount c
  let end1 = t6
  let
    next1 = do
      t7 <- getMaterMen c
      if j == t7 - 1 then do
        t8 <- mayLeave c (whole .&. complement covered)
        when t8 $ do
          addGap c cost (whole .&. complement covered)
        let
          loop2 i1 = do
            t10 <- getInt fronts i1
            t13 <- if t10 >= 0 then do { t11 <- getInt fronts i1; t12 <- getLimit c; pure (cost + (t11 `unsafeShiftR` 9) < t12) } else pure False
            if t13 then do
              t14 <- getInt fronts i1
              let open_ = whole .&. complement (covered .|. t14)
              t15 <- mayLeave c open_
              when t15 $ do
                t16 <- getInt fronts i1
                addGap c (cost + (t16 `unsafeShiftR` 9)) open_
              let i2 = i1 + 1
              loop2 i2
            else pure ()
        loop2 i
        pure ()
      else do
      coverNet c whole (j + 1) cost covered
      let
        loop3 i3 = do
          t19 <- getInt fronts i3
          t22 <- if t19 >= 0 then do { t20 <- getInt fronts i3; t21 <- getLimit c; pure (cost + (t20 `unsafeShiftR` 9) < t21) } else pure False
          if t22 then do
            t23 <- getInt fronts i3
            t24 <- getInt fronts i3
            coverNet c whole (j + 1) (cost + (t23 `unsafeShiftR` 9)) (covered .|. (t24 .&. 511))
            let i4 = i3 + 1
            loop3 i4
          else pure ()
      loop3 i
      pure ()
    loop1 f = do
      if f < end1 then do
        t26 <- getInt (foundOf c) f
        t28 <- if (t26 `unsafeShiftR` 9) <= cost then do { t27 <- getInt (foundOf c) f; pure ((t27 .&. 511 .&. complement best) == 0) } else pure False
        if t28 then pure () else do
        loop1 (f + 1)
      else next1
  loop1 0

-- Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
makeGaps :: Ptr ClockMemory -> Int -> Int -> IO Bool
makeGaps c place k = do
  r <- getRegion c
  t2 <- getWhole r
  whole <- getInt t2 k
  setFoundCount c 0
  t4 <- getDepth r
  setLimit c (t4 + 1)
  t5 <- getMaterMen c
  putInt (beyondOf c) t5 0
  t6 <- getMaterMen c
  let
    loop1 j = do
      if j >= (0 :: Int) then do
        t7 <- getFrontAt r
        t8 <- getInt (materIndexOf c) j
        t9 <- getInt (materSquareOf c) j
        at_ <- getInt t7 ((t8 * 64 + t9) * 64 + k)
        t11 <- getFirstFront r
        at2 <- if at_ < t11 then do
            t15 <- getInt (materIndexOf c) j
            t16 <- getInt (materSquareOf c) j
            at1 <- makeFront r t15 t16 k
            pure at1
          else pure at_
        putInt (frontOf c) j at2
        t18 <- getInt (beyondOf c) (j + 1)
        t19 <- getFronts r
        t20 <- getInt t19 at2
        putInt (beyondOf c) j (t18 .|. t20)
        loop1 (j - 1)
      else pure ()
  loop1 (t6 - 1)
  t21 <- getMaterMen c
  if t21 <= EXACT_MEN then do
    coverNet c whole 0 0 0
    pure ()
  else do
    t23 <- getDepth r
    let end1 = t23
    let
      loop2 m = do
        if m <= end1 then do
          t24 <- getMaterMen c
          let end2 = t24
          let
            loop3 j1 open_ = do
              if j1 < end2 then do
                t25 <- getInt (frontOf c) j1
                let i = t25 + 1
                let
                  loop4 open1 i1 = do
                    t26 <- getFronts r
                    t27 <- getInt t26 i1
                    t30 <- if t27 >= 0 then do { t28 <- getFronts r; t29 <- getInt t28 i1; pure ((t29 `unsafeShiftR` 9) <= m) } else pure False
                    if t30 then do
                      t31 <- getFronts r
                      t32 <- getInt t31 i1
                      let open2 = open1 .&. complement t32
                      let i2 = i1 + 1
                      loop4 open2 i2
                    else pure open1
                open3 <- loop4 open_ i
                loop3 (j1 + 1) open3
              else pure open_
          open4 <- loop3 0 whole
          t33 <- mayLeave c open4
          if t33 then do
            addGap c m open4
            loop2 (m + 1)
          else loop2 (m + 1)
        else pure ()
    loop2 0
    pure ()
  t35 <- getFoundCount c
  if t35 == 0 then pure False else do
  t36 <- getGapsUsed r
  t37 <- getGapsSize r
  when (t36 + 257 > t37) $ do
    t38 <- getGaps r
    t39 <- getGapsSize r
    t40 <- getGapsSize r
    t41 <- grown t38 t39 (2 * t40)
    setGaps r t41
    t42 <- getGapsSize r
    setGapsSize r (t42 * 2)
  t43 <- getGapsUsed r
  t44 <- getGapAt r
  putInt t44 (place * 64 + k) t43
  t45 <- getFoundCount c
  let end3 = t45
  let
    loop5 i3 = do
      if i3 < end3 then do
        gap <- getInt (foundOf c) i3
        t47 <- getGapsUsed r
        let j2 = t47 + i3
        let
          loop6 j3 = do
            t48 <- getGapsUsed r
            t51 <- if j3 > t48 then do { t49 <- getGaps r; t50 <- getInt t49 (j3 - 1); pure (t50 > gap) } else pure False
            if t51 then do
              t52 <- getGaps r
              t53 <- getInt t52 (j3 - 1)
              t54 <- getGaps r
              putInt t54 j3 t53
              let j4 = j3 - 1
              loop6 j4
            else pure j3
        j5 <- loop6 j2
        t55 <- getGaps r
        putInt t55 j5 gap
        loop5 (i3 + 1)
      else pure ()
  loop5 0
  t56 <- getGapsUsed r
  t57 <- getFoundCount c
  setGapsUsed r (t56 + t57)
  t58 <- getGaps r
  t59 <- getGapsUsed r
  putInt t58 t59 ((-1))
  t60 <- getGapsUsed r
  setGapsUsed r (t60 + 1)
  pure True

placeHash :: Word64 -> Word64 -> Word64 -> Int
placeHash a b c =
  fromIntegral (((a `xor` ((b `unsafeShiftL` 21) .|. (b `unsafeShiftR` 43)) `xor` ((c `unsafeShiftL` 42) .|. (c `unsafeShiftR` 22))) * 0x9E3779B97F4A7C15) `unsafeShiftR` 33)
{-# INLINE placeHash #-}

-- The number of the placement of the mater's men.
findPlace :: Ptr RegionMemory -> Word64 -> Word64 -> Word64 -> IO Int
findPlace r a b c = do
  t1 <- getPlacesSize r
  let last_ = 2 * t1 - 1
  let slot = placeHash a b c .&. last_
  let
    next1 slot1 = do
      t2 <- getPlacesUsed r
      t3 <- getPlacesSize r
      if t2 == t3 then do
        t4 <- getPlacesSize r
        if t4 == MAX_PLACES then do
          forgetPlaces r
          pure ()
        else do
          size <- getPlacesSize r
          t7 <- getPlaceSlots r
          free t7
          setPlacesSize r (2 * size)
          t8 <- getPlaces r
          t9 <- grown t8 (PLACE * size) (2 * PLACE * size)
          setPlaces r t9
          t10 <- getGapAt r
          t11 <- grown t10 (64 * size) (128 * size)
          setGapAt r t11
          t12 <- newInt (4 * size)
          setPlaceSlots r t12
          let last1 = 4 * size - 1
          let
            loop2 i = do
              if i < size then do
                t13 <- getPlaces r
                x <- get64 t13 (PLACE * i)
                t15 <- getPlaces r
                y <- get64 t15 (PLACE * i + 1)
                t17 <- getPlaces r
                z <- get64 t17 (PLACE * i + 2)
                let slot2 = placeHash x y z .&. last1
                let
                  loop3 slot3 = do
                    t19 <- getPlaceSlots r
                    t20 <- getInt t19 slot3
                    if t20 /= 0 then do
                      let slot4 = (slot3 + 1) .&. last1
                      loop3 slot4
                    else pure slot3
                slot5 <- loop3 slot2
                t21 <- getFirstPlace r
                t22 <- getPlaceSlots r
                putInt t22 slot5 (t21 + i)
                loop2 (i + 1)
              else pure ()
          loop2 0
          pure ()
        findPlace r a b c
      else do
      place <- getPlacesUsed r
      let at_ = PLACE * place
      t25 <- getPlaces r
      put64 t25 at_ a
      t26 <- getPlaces r
      put64 t26 (at_ + 1) b
      t27 <- getPlaces r
      put64 t27 (at_ + 2) c
      t28 <- getPlaces r
      put64 t28 (at_ + 3) 0
      t29 <- getPlaces r
      put64 t29 (at_ + 4) 0
      t30 <- getFirstPlace r
      t31 <- getPlaceSlots r
      putInt t31 slot1 (t30 + place)
      t32 <- getPlacesUsed r
      setPlacesUsed r (t32 + 1)
      pure place
    loop1 slot6 = do
      t33 <- getPlaceSlots r
      t34 <- getInt t33 slot6
      t35 <- getFirstPlace r
      if t34 >= t35 then do
        t36 <- getPlaceSlots r
        t37 <- getInt t36 slot6
        t38 <- getFirstPlace r
        let number = t37 - t38
        let i1 = PLACE * number
        t39 <- getPlaces r
        t40 <- get64 t39 i1
        t43 <- if t40 == a then do { t41 <- getPlaces r; t42 <- get64 t41 (i1 + 1); pure (t42 == b) } else pure False
        t46 <- if t43 then do { t44 <- getPlaces r; t45 <- get64 t44 (i1 + 2); pure (t45 == c) } else pure False
        if t46 then pure number else do
        let slot7 = (slot6 + 1) .&. last_
        loop1 slot7
      else next1 slot6
  loop1 slot

-- Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
helpersStand :: Ptr ClockMemory -> Int -> Int -> Int -> Int -> IO Bool
helpersStand c k open_ used moves = do
  if open_ == 0 then pure True else do
  r <- getRegion c
  let number = lsb (fromIntegral open_)
  t2 <- getFlight r
  sq <- getByte t2 (k * 9 + number)
  t4 <- getClockHelpers c
  let end1 = t4
  let
    next1 = do
      pure False
    loop1 j = do
      if j < end1 then do
        t5 <- getRegionMoves r
        t6 <- getInt (helperIndexOf c) j
        t7 <- getInt (helperSquareOf c) j
        need <- getByte t5 ((t6 * 64 + t7) * 64 + sq)
        t10 <- if ((used `unsafeShiftR` j) .&. 1) == 0 && need <= moves then do { t9 <- helpersStand c k (open_ .&. (open_ - 1)) (used .|. (1 `unsafeShiftL` j)) (moves - need); pure t9 } else pure False
        if t10 then pure True else do
        loop1 (j + 1)
      else next1
  loop1 0

-- Can the side asked about be mated within `left` plies?
mateInTime :: Ptr ClockMemory -> Ptr PositionMemory -> Int -> IO Bool
mateInTime c p left = do
  r <- getRegion c
  t2 <- getSide p
  t3 <- getMater r
  let materMoves = t2 == t3
  let most = if materMoves then (left + 1) `unsafeShiftR` 1 else left `unsafeShiftR` 1   -- the moves each side has
  let own = if materMoves then most - 1 else most
  if most < 1 then pure False else do
  t4 <- getMaterMen c
  let end1 = t4
  let
    loop1 j checks covered = do
      if j < end1 then do
        t5 <- getHits r
        t6 <- getInt (materIndexOf c) j
        t7 <- getInt (materSquareOf c) j
        hits <- get64 t5 ((t6 * 64 + t7) * LEVELS + most)
        t9 <- getInt (materIndexOf c) j
        let checks1 = if t9 /= MATER_KING then checks .|. hits else checks
        let covered1 = covered .|. hits
        loop1 (j + 1) checks1 covered1
      else pure (checks, covered)
  (checks2, covered2) <- loop1 0 0 0
  t10 <- getReach r
  t11 <- getKing c
  t12 <- get64 t10 (t11 * LEVELS + own)
  t13 <- getKings r
  let squares = t12 .&. t13 .&. checks2
  if squares == 0 then pure False else do
  let b = bbOf p
  m <- getMater r
  queens <- get64 b (m .|. QUEEN)
  rooks <- get64 b (m .|. ROOK)
  bishops <- get64 b (m .|. BISHOP)
  knights <- get64 b (m .|. KNIGHT)
  king <- get64 b (m .|. KING)
  place <- findPlace r (queens .|. rooks .|. king) (queens .|. bishops .|. king) (knights .|. rooks .|. bishops .|. king)
  let at_ = PLACE * place
  t21 <- getPlaces r
  t22 <- get64 t21 (at_ + 4)
  let squares1 = squares .&. complement t22
  let
    next1 = do
      pure False
    loop2 squares2 = do
      if squares2 /= 0 then do
        let k = lsb squares2
        t23 <- getNet r
        t24 <- get64 t23 k
        let open_ = t24 .&. complement covered2
        let squares3 = squares2 .&. (squares2 - 1)
        t29 <- if open_ /= 0 then do { t25 <- getClockHelpers c; t28 <- if t25 == 0 then pure True else do { t27 <- if several open_ then do { t26 <- getClockHelpers c; pure (count open_ > t26) } else pure False; pure t27 }; pure t28 } else pure False
        if t29 then loop2 squares3 else do
        t30 <- getPlaces r
        t31 <- get64 t30 (at_ + 3)
        when ((t31 .&. bit k) == 0) $ do
          t32 <- getPlaces r
          t33 <- get64 t32 (at_ + 3)
          t34 <- getPlaces r
          put64 t34 (at_ + 3) (t33 .|. bit k)
          t35 <- makeGaps c place k
          if not t35 then do
            t36 <- getPlaces r
            t37 <- get64 t36 (at_ + 4)
            t38 <- getPlaces r
            put64 t38 (at_ + 4) (t37 .|. bit k)
            pure ()
          else pure ()
        t39 <- getPlaces r
        t40 <- get64 t39 (at_ + 4)
        if (t40 .&. bit k) /= 0 then loop2 squares3 else do
        t41 <- getGapAt r
        i <- getInt t41 (place * 64 + k)
        t43 <- getRegionMoves r
        t44 <- getKing c
        t45 <- getByte t43 (t44 * 64 + k)
        let spare = own - t45
        let
          loop3 i1 = do
            t46 <- getGaps r
            t47 <- getInt t46 i1
            t50 <- if t47 >= 0 then do { t48 <- getGaps r; t49 <- getInt t48 i1; pure ((t49 `unsafeShiftR` 9) <= most) } else pure False
            if t50 then do
              t51 <- getGaps r
              t52 <- getInt t51 i1
              t53 <- helpersStand c k (t52 .&. 511) 0 spare
              if t53 then pure True else do
              let i2 = i1 + 1
              loop3 i2
            else loop2 squares3
        loop3 i
      else next1
  loop2 squares1

-- Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
exitInTime :: Ptr ClockMemory -> Ptr PositionMemory -> Int -> IO Bool
exitInTime c p left = do
  r <- getRegion c
  t2 <- getSide p
  let us = t2 `unsafeShiftR` 3
  t3 <- getEnPassant p
  if t3 /= NO_SQUARE then pure True else do
  t10 <- if left >= 2 then do { t4 <- get64 (pushesOf c) 0; t5 <- get64 (pushesOf c) 1; t7 <- if (t4 .|. t5) /= 0 then pure True else do { t6 <- getFlag (pawnTakesOf c) 0; pure t6 }; t9 <- if t7 then pure True else do { t8 <- getFlag (pawnTakesOf c) 1; pure t8 }; pure t9 } else pure False
  if t10 then pure True else do
  t11 <- get64 (pushesOf c) us
  t12 <- occupied p
  t14 <- if (t11 .&. complement t12) /= 0 then pure True else do { t13 <- getFlag (pawnTakesOf c) us; pure t13 }
  if t14 then pure True else do
  let
    next1 = do
      -- the moves of the side that takes, and those of the other one before the last of them
      pure False
    loop1 by = do
      if by < (2 :: Int) then do
        let most = if by == us then (left + 1) `unsafeShiftR` 1 else left `unsafeShiftR` 1
        let other = if by == us then most - 1 else most
        if most < 1 then loop1 (by + 1) else do
        t15 <- getMater r
        let mater = (by `unsafeShiftL` 3) == t15
        menTaken <- if mater then do { t16 <- getClockHelpers c; pure t16 } else do { t17 <- getMaterMen c; pure t17 }
        menTaking <- if mater then do { t19 <- getMaterMen c; pure t19 } else do { t20 <- getClockHelpers c; pure t20 }
        let
          loop2 j met = do
            if j < menTaken then do
              index_ <- if mater then do { t22 <- getInt (helperIndexOf c) j; pure t22 } else do { t23 <- getInt (materIndexOf c) j; pure t23 }
              sq <- if mater then do { t25 <- getInt (helperSquareOf c) j; pure t25 } else do { t26 <- getInt (materSquareOf c) j; pure t26 }
              t29 <- if index_ /= MATER_KING then do { t28 <- getFlag (victimOf c) ((if by == 0 then WHITE else BLACK) .|. index_); pure t28 } else pure False
              if t29 then do
                t30 <- getReach r
                t31 <- get64 t30 ((index_ * 64 + sq) * LEVELS + other)
                let met1 = met .|. t31
                loop2 (j + 1) met1
              else loop2 (j + 1) met
            else pure met
        met2 <- loop2 0 0
        t32 <- get64 (pawnsHitOf c) by
        if (met2 .&. t32) /= 0 then pure True else do
        let
          next2 = do
            if not mater then do
              t33 <- getReach r
              t34 <- getKing c
              t35 <- get64 t33 (t34 * LEVELS + most)
              t36 <- getKing c
              t41 <- if (t35 .&. met2 .&. complement (bit t36)) /= 0 then pure True else do { t37 <- getHits r; t38 <- getKing c; t39 <- get64 t37 (t38 * LEVELS + most - 1); t40 <- get64 (preyOf c) by; pure ((t39 .&. t40) /= 0) }
              if t41 then pure True else do
              loop1 (by + 1)
            else loop1 (by + 1)
          loop3 j1 = do
            if j1 < menTaking then do
              index1 <- if mater then do { t42 <- getInt (materIndexOf c) j1; pure t42 } else do { t43 <- getInt (helperIndexOf c) j1; pure t43 }
              sq1 <- if mater then do { t45 <- getInt (materSquareOf c) j1; pure t45 } else do { t46 <- getInt (helperSquareOf c) j1; pure t46 }
              let row = index1 * 64 + sq1
              t48 <- getReach r
              t49 <- get64 t48 (row * LEVELS + most)
              t53 <- if (t49 .&. met2 .&. complement (bit sq1)) /= 0 then pure True else do { t50 <- getHits r; t51 <- get64 t50 (row * LEVELS + most - 1); t52 <- get64 (preyOf c) by; pure ((t51 .&. t52) /= 0) }
              if t53 then pure True else do
              loop3 (j1 + 1)
            else next2
        loop3 0
      else next1
  loop1 0

-- Can a mate or an exit still come in the `left` plies before the rule ends the game?
inTime :: Ptr ClockMemory -> Ptr PositionMemory -> Int -> IO Bool
inTime c p left = do
  r <- getRegion c
  t2 <- getMater r
  t3 <- men p t2
  t4 <- getMater r
  t5 <- men p (t4 .|. PAWN)
  let mater = t3 .&. complement t5
  t6 <- getMater r
  t7 <- men p (t6 `xor` WHITE)
  t8 <- getMater r
  t9 <- men p ((t8 `xor` WHITE) .|. PAWN)
  let others = t7 .&. complement t9
  setMaterMen c 0
  let
    loop1 mater1 = do
      if mater1 /= 0 then do
        let sq = lsb mater1
        t10 <- getByte (boardOf p) sq
        let kind = t10 .&. 7
        let mater2 = mater1 .&. (mater1 - 1)
        let kind1 = if kind == KING then MATER_KING else kind
        t11 <- rowsMade r (kind1 * 64 + sq)
        when (not t11) $ do
          makeRows r kind1 sq
        t13 <- getMaterMen c
        putInt (materIndexOf c) t13 kind1
        t14 <- getMaterMen c
        putInt (materSquareOf c) t14 sq
        t15 <- getMaterMen c
        setMaterMen c (t15 + 1)
        loop1 mater2
      else pure ()
  loop1 mater
  setClockHelpers c 0
  let
    loop2 others1 = do
      if others1 /= 0 then do
        let sq1 = lsb others1
        t16 <- getByte (boardOf p) sq1
        let kind2 = t16 .&. 7
        let others2 = others1 .&. (others1 - 1)
        let kind3 = if kind2 == KING then OTHER_KING else kind2
        t17 <- rowsMade r (kind3 * 64 + sq1)
        when (not t17) $ do
          makeRows r kind3 sq1
        if kind3 == OTHER_KING then do
          setKing c sq1
          loop2 others2
        else do
        t19 <- getClockHelpers c
        putInt (helperIndexOf c) t19 kind3
        t20 <- getClockHelpers c
        putInt (helperSquareOf c) t20 sq1
        t21 <- getClockHelpers c
        setClockHelpers c (t21 + 1)
        loop2 others2
      else pure ()
  loop2 others
  t22 <- exitInTime c p left
  if t22 then pure True else do { t23 <- mateInTime c p left; pure t23 }

-- Does taking this man leave the mater without the material to mate?
deadWithout :: Ptr PositionMemory -> Int -> Int -> IO Bool
deadWithout p mater man = do
  t1 <- men p (mater .|. QUEEN)
  let q = count t1
  t2 <- men p (mater .|. ROOK)
  let r = count t2
  t3 <- men p (mater .|. BISHOP)
  let b = count t3
  t4 <- men p (mater .|. KNIGHT)
  let n = count t4
  t5 <- men p (mater .|. PAWN)
  let pawns = count t5
  t6 <- men p (mater `xor` WHITE)
  let others = count t6 - 1
  (q2, r2, b2, n2, pawns2, others2) <- if (man .&. WHITE) /= mater then do
      let others1 = others - 1
      pure (q, r, b, n, pawns, others1)
    else do
      if (man .&. 7) == PAWN then do
        let pawns1 = pawns - 1
        pure (q, r, b, n, pawns1, others)
      else do
        if (man .&. 7) == KNIGHT then do
          let n1 = n - 1
          pure (q, r, b, n1, pawns, others)
        else do
          if (man .&. 7) == BISHOP then do
            let b1 = b - 1
            pure (q, r, b1, n, pawns, others)
          else do
            if (man .&. 7) == ROOK then do
              let r1 = r - 1
              pure (q, r1, b, n, pawns, others)
            else do
              let q1 = q - 1
              pure (q1, r, b, n, pawns, others)
  if q2 + r2 + b2 + n2 + pawns2 == 0 then pure True else do
  pure (pawns2 == 0 && q2 + r2 == 0 && b2 + n2 <= 1 && others2 == 0)

-- Gets the clock ready for a search from p.
clockOpen :: Ptr ClockMemory -> Ptr PositionMemory -> Int -> Int -> IO ()
clockOpen c p mater left = do
  wp <- men p (WHITE .|. PAWN)
  bp <- men p (BLACK .|. PAWN)
  let pawns = wp .|. bp
  let other = mater `xor` WHITE
  t3 <- men p other
  t4 <- men p (other .|. PAWN)
  let helpers = count (t3 .&. complement t4) - 1
  let depth = (left + 1) `unsafeShiftR` 1
  let r = regionsOf c (mater `unsafeShiftR` 3)
  t5 <- getStarted r
  when (not t5) $ do
    regionStart r
  setRegion c r
  t7 <- getMater r
  t9 <- if t7 /= mater then pure True else do { t8 <- getWp r; pure (t8 /= wp) }
  t11 <- if t9 then pure True else do { t10 <- getBp r; pure (t10 /= bp) }
  t13 <- if t11 then pure True else do { t12 <- getDepth r; pure (t12 < depth) }
  if t13 then do
    regionOpen r wp bp mater helpers depth
    pure ()
  else do
    t15 <- getRegionHelpers r
    if t15 /= helpers then do
      setRegionHelpers r helpers
      forgetPlaces r
      pure ()
    else pure ()
  let
    loop1 i = do
      if i < (2 :: Int) then do
        let white = i == 1
        let own = if white then wp else bp
        let enemies = if white then bp else wp
        let enemyPawn = if white then BLACK .|. PAWN else WHITE .|. PAWN
        worth <- if enemies /= 0 then do { t17 <- deadWithout p mater enemyPawn; pure (not t17) } else pure False
        put64 (pushesOf c) i (ahead own white .&. complement pawns)
        put64 (pawnsHitOf c) i (pawnHits own white)
        put64 (preyOf c) i (if worth then enemies else 0)
        t19 <- get64 (pawnsHitOf c) i
        t20 <- get64 (preyOf c) i
        putFlag (pawnTakesOf c) i ((t19 .&. t20) /= 0)
        let
          loop2 kind = do
            if kind <= BISHOP then do
              let man = (i `unsafeShiftL` 3) .|. kind
              t21 <- men p man
              t23 <- if t21 /= 0 then do { t22 <- deadWithout p mater man; pure (not t22) } else pure False
              putFlag (victimOf c) man t23
              loop2 (kind + 1)
            else pure ()
        loop2 QUEEN
        loop1 (i + 1)
      else pure ()
  loop1 0
  pure ()

-- ==== 11. The searches ====

-- The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
-- to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
-- met before, and where the static tests prove the side.
pattern DOMINO_PLIES, DOMINO_MOVES :: Int
pattern DOMINO_PLIES = 3
pattern DOMINO_MOVES = 10
pattern DEEP_PLIES, DEEP_MOVES, RULE_MOVES :: Int
pattern DEEP_PLIES = 9
pattern DEEP_MOVES = 5000
pattern RULE_MOVES = 200000

-- What a proof rests on, or why there is none.
pattern MATERIAL, LOCK, DOMINO, STUCK, DEEP, RULES, MATE, HORIZON, BUDGET, NOTHING :: Int
pattern MATERIAL = 0
pattern LOCK = 1
pattern DOMINO = 2
pattern STUCK = 3
pattern DEEP = 4
pattern RULES = 5
pattern MATE = 6
pattern HORIZON = 7
pattern BUDGET = 8
pattern NOTHING = 9
reasonNames :: [String]
reasonNames = ["material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""]

-- The memory of the searches; one is enough for any number of them, one after another.
data SearchMemory
searchPositionOf :: Ptr SearchMemory -> Ptr PositionMemory
searchPositionOf p = plusPtr p 0
codeOf :: Ptr SearchMemory -> Ptr Word64   -- of the position a search stands at
codeOf p = plusPtr p 296
seenOf :: Ptr SearchMemory -> Ptr PositionSetMemory
seenOf p = plusPtr p 328
getFlagged :: Ptr SearchMemory -> IO Int   -- one side: the search's budget left and why it failed
getFlagged p = peekByteOff p 384
setFlagged :: Ptr SearchMemory -> Int -> IO ()
setFlagged p = pokeByteOff p 384
getBudget :: Ptr SearchMemory -> IO Int
getBudget p = peekByteOff p 392
setBudget :: Ptr SearchMemory -> Int -> IO ()
setBudget p = pokeByteOff p 392
getFailure :: Ptr SearchMemory -> IO Int
getFailure p = peekByteOff p 400
setFailure :: Ptr SearchMemory -> Int -> IO ()
setFailure p = pokeByteOff p 400
budgetsOf :: Ptr SearchMemory -> Ptr Int   -- both sides at once: the same for each, and the sides whose search failed
budgetsOf p = plusPtr p 408
failuresOf :: Ptr SearchMemory -> Ptr Int
failuresOf p = plusPtr p 424
getDead :: Ptr SearchMemory -> IO Int
getDead p = peekByteOff p 440
setDead :: Ptr SearchMemory -> Int -> IO ()
setDead p = pokeByteOff p 440
drawnOf :: Ptr SearchMemory -> Ptr PositionSetMemory   -- the positions where the repetition rule ends the game
drawnOf p = plusPtr p 448
getUseDrawn :: Ptr SearchMemory -> IO Bool   -- are there any; does the search running now stop at them
getUseDrawn p = getFlag (plusPtr p 504) 0
setUseDrawn :: Ptr SearchMemory -> Bool -> IO ()
setUseDrawn p = putFlag (plusPtr p 504) 0
getHeedDrawn :: Ptr SearchMemory -> IO Bool
getHeedDrawn p = getFlag (plusPtr p 512) 0
setHeedDrawn :: Ptr SearchMemory -> Bool -> IO ()
setHeedDrawn p = putFlag (plusPtr p 512) 0
clockOf :: Ptr SearchMemory -> Ptr ClockMemory
clockOf p = plusPtr p 520
rulePositionOf :: Ptr SearchMemory -> Ptr PositionMemory   -- the search under a move rule
rulePositionOf p = plusPtr p 4080
ruleSeenOf :: Ptr SearchMemory -> Ptr PositionSetMemory   -- positions met, with their clocks; exits proven
ruleSeenOf p = plusPtr p 4376
ruleDeadOf :: Ptr SearchMemory -> Ptr PositionSetMemory
ruleDeadOf p = plusPtr p 4432
ruleTargetsOf :: Ptr SearchMemory -> Ptr Word64
ruleTargetsOf p = plusPtr p 4488
ruleFromOf :: Ptr SearchMemory -> Ptr Int
ruleFromOf p = plusPtr p 10632
getRuleFlagged :: Ptr SearchMemory -> IO Int
getRuleFlagged p = peekByteOff p 16776
setRuleFlagged :: Ptr SearchMemory -> Int -> IO ()
setRuleFlagged p = pokeByteOff p 16776
getRuleBudget :: Ptr SearchMemory -> IO Int
getRuleBudget p = peekByteOff p 16784
setRuleBudget :: Ptr SearchMemory -> Int -> IO ()
setRuleBudget p = pokeByteOff p 16784
getRuleFailure :: Ptr SearchMemory -> IO Int
getRuleFailure p = peekByteOff p 16792
setRuleFailure :: Ptr SearchMemory -> Int -> IO ()
setRuleFailure p = pokeByteOff p 16792
getMoveRule :: Ptr SearchMemory -> IO Int
getMoveRule p = peekByteOff p 16800
setMoveRule :: Ptr SearchMemory -> Int -> IO ()
setMoveRule p = pokeByteOff p 16800
getBounded :: Ptr SearchMemory -> IO Bool   -- no castling rights left
getBounded p = getFlag (plusPtr p 16808) 0
setBounded :: Ptr SearchMemory -> Bool -> IO ()
setBounded p = putFlag (plusPtr p 16808) 0
getSearchMoves :: Ptr SearchMemory -> IO Int   -- the moves played for the last answer
getSearchMoves p = peekByteOff p 16816
setSearchMoves :: Ptr SearchMemory -> Int -> IO ()
setSearchMoves p = pokeByteOff p 16816
sizeSearch :: Int
sizeSearch = 16824

-- The static tests that a move can change, asked after it while no en passant square stands.
testsAfter :: Ptr PositionMemory -> Bool -> Int -> Int -> Int -> IO Int
testsAfter p checked kind to flags = do
  t1 <- getByte (boardOf p) to
  let capture = (t1 /= 0 && (flags .&. FLAG_CASTLE) == 0) || (flags .&. FLAG_EN_PASSANT) /= 0
  let tests = if capture || (flags .&. FLAG_PROMOTION) /= 0 then TEST_MATERIAL else 0
  t3 <- if capture || kind == PAWN then pure True else do { t2 <- getEnPassant p; pure (t2 /= NO_SQUARE) }
  let tests1 = if t3 || checked then tests .|. TEST_LOCK else tests
  pure tests1
{-# INLINE testsAfter #-}

fails :: Ptr SearchMemory -> Int -> IO Bool
fails s why = do
  setFailure s why
  pure False

domino :: Ptr SearchMemory -> Int -> Int -> IO Bool
domino s depth tests = do
  let p = searchPositionOf s
  writeCode p (codeOf s) 0
  t2 <- getHeedDrawn s
  t4 <- if t2 then do { t3 <- setHas (drawnOf s) (codeOf s) 0; pure t3 } else pure False
  if t4 then do
    pure True   -- the repetition rule ends the game
  else do
  t5 <- setPut (seenOf s) (codeOf s) 0 0
  if t5 >= 0 then do
    pure True   -- met before: looked at there
  else do
  t8 <- if tests /= 0 then do { t6 <- getFlagged s; t7 <- staticTests p (askBit t6) tests; pure (t7 /= 0) } else pure False
  if t8 then pure True else do
  if depth == 0 then do
    stands <- standing p
    if stands == PLAYING then fails s HORIZON else do
    t13 <- if stands == MATED then do { t11 <- getSide p; t12 <- getFlagged s; pure (t11 == t12) } else pure False
    if t13 then do { t14 <- fails s MATE; pure t14 } else pure True
  else do
  c <- look p
  checked <- if contextChecks c > 0 then do { t16 <- pawnCheck p; pure t16 } else pure False
  t18 <- getSide p
  t19 <- men p t18
  t20 <- stuckPawns p
  let own = t19 .&. complement t20
  let
    next1 any_ = do
      t23 <- if not any_ then do { t21 <- getSide p; t22 <- getFlagged s; pure (t21 == t22) } else pure False
      if t23 && contextChecks c > 0 then do { t24 <- fails s MATE; pure t24 } else pure True
    loop1 any1 own1 = do
      if own1 /= 0 then do
        let from = lsb own1
        t26 <- getByte (boardOf p) from
        let kind = t26 .&. 7
        targets <- targetsOf p from c
        let own2 = own1 .&. (own1 - 1)
        let any2 = if targets /= 0 then True else any1
        let
          loop2 targets1 = do
            if targets1 /= 0 then do
              let to = lsb targets1
              flags <- flagsOf p kind from to
              let choices = if (flags .&. FLAG_PROMOTION) /= 0 then 4 else 1
              next <- testsAfter p checked kind to flags
              let targets2 = targets1 .&. (targets1 - 1)
              let
                loop3 i = do
                  if i < choices then do
                    t30 <- getBudget s
                    if t30 <= 0 then fails s BUDGET else do
                    t32 <- getBudget s
                    setBudget s (t32 - 1)
                    undo <- make p (from .|. (to `unsafeShiftL` 6) .|. (flags `unsafeShiftL` 12)) (at promotions i)
                    t34 <- getEnPassant p
                    ok <- domino s (depth - 1) (if t34 == NO_SQUARE then next else 0)
                    unmake p undo
                    if not ok then pure False else do
                    loop3 (i + 1)
                  else loop2 targets2
              loop3 0
            else loop1 any2 own2
        loop2 targets
      else next1 any1
  loop1 False own

-- The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
-- stands as before when it is done.
run :: Ptr SearchMemory -> Int -> Int -> Int -> IO Bool
run s flagged plies budget = do
  setClear (seenOf s)
  setFlagged s flagged
  setBudget s budget
  setFailure s NOTHING
  domino s plies 0

-- Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
-- keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
failBoth :: Ptr SearchMemory -> Int -> Int -> IO ()
failBoth s sides why = do
  t1 <- getDead s
  let m = sides .&. complement t1
  when ((m .&. ASK_WHITE) /= 0) $ do
    putInt (failuresOf s) 0 why
  when ((m .&. ASK_BLACK) /= 0) $ do
    putInt (failuresOf s) 1 why
  t2 <- getDead s
  setDead s (t2 .|. m)
  pure ()

-- One more move for the sides in live: those that can pay for it.
pay :: Ptr SearchMemory -> Int -> IO Int
pay s live = do
  let
    loop1 i spent = do
      if i < (2 :: Int) then do
        if ((live `unsafeShiftR` i) .&. 1) == 0 then loop1 (i + 1) spent else do
        t1 <- getInt (budgetsOf s) i
        if t1 <= 0 then do
          let spent1 = spent .|. (1 `unsafeShiftL` i)
          loop1 (i + 1) spent1
        else do
          t2 <- getInt (budgetsOf s) i
          putInt (budgetsOf s) i (t2 - 1)
          loop1 (i + 1) spent
      else pure spent
  spent2 <- loop1 0 0
  when (spent2 /= 0) $ do
    failBoth s spent2 BUDGET
  pure (live .&. complement spent2)
{-# INLINE pay #-}

dominoBoth :: Ptr SearchMemory -> Int -> Int -> Int -> IO ()
dominoBoth s depth live tests = do
  let p = searchPositionOf s
  writeCode p (codeOf s) 0
  met <- setPut (seenOf s) (codeOf s) 0 live
  let
    next1 live1 = do
      live3 <- if tests /= 0 then do
          t4 <- staticTests p live1 tests
          let live2 = live1 .&. complement t4
          pure live2
        else pure live1
      if live3 == 0 then pure () else do
      t5 <- getSide p
      let mated = askBit t5
      if depth == 0 then do
        stands <- standing p
        if stands == PLAYING then do
          failBoth s live3 HORIZON
          pure ()
        else do
          if stands == MATED then do
            failBoth s (live3 .&. mated) MATE
            pure ()
          else pure ()
        pure ()
      else do
      c <- look p
      checked <- if contextChecks c > 0 then do { t9 <- pawnCheck p; pure t9 } else pure False
      t11 <- getSide p
      t12 <- men p t11
      t13 <- stuckPawns p
      let own = t12 .&. complement t13
      let
        next2 live4 any_ = do
          if not any_ && contextChecks c > 0 then do
            failBoth s (live4 .&. mated) MATE
            pure ()
          else pure ()
        loop1 live5 any1 own1 = do
          if own1 /= 0 then do
            let from = lsb own1
            t15 <- getByte (boardOf p) from
            let kind = t15 .&. 7
            targets <- targetsOf p from c
            let own2 = own1 .&. (own1 - 1)
            let any2 = if targets /= 0 then True else any1
            let
              loop2 live6 targets1 = do
                if targets1 /= 0 then do
                  let to = lsb targets1
                  flags <- flagsOf p kind from to
                  let choices = if (flags .&. FLAG_PROMOTION) /= 0 then 4 else 1
                  next <- testsAfter p checked kind to flags
                  let targets2 = targets1 .&. (targets1 - 1)
                  let
                    loop3 i live7 = do
                      if i < choices then do
                        live8 <- pay s live7
                        if live8 == 0 then pure () else do
                        undo <- make p (from .|. (to `unsafeShiftL` 6) .|. (flags `unsafeShiftL` 12)) (at promotions i)
                        t21 <- getEnPassant p
                        dominoBoth s (depth - 1) live8 (if t21 == NO_SQUARE then next else 0)
                        unmake p undo
                        t24 <- getDead s
                        let live9 = live8 .&. complement t24
                        if live9 == 0 then pure () else do
                        loop3 (i + 1) live9
                      else loop2 live7 targets2
                  loop3 0 live6
                else loop1 live6 any2 own2
            loop2 live5 targets
          else next2 live5 any1
      loop1 live3 False own
  if met >= 0 then do
    let live10 = live .&. complement met
    if live10 == 0 then pure () else do
    setTag (seenOf s) (codeOf s) 0 (met .|. live10)
    next1 live10
  else next1 live

-- Of the sides in ask, those the searches from p prove.
runBoth :: Ptr SearchMemory -> Ptr PositionMemory -> Int -> Int -> Int -> IO Int
runBoth s p ask plies budget = do
  copyPosition (searchPositionOf s) p
  if ask == ASK_WHITE || ask == ASK_BLACK then do
    proven <- run s (if ask == ASK_WHITE then WHITE else BLACK) plies budget
    t3 <- getFailure s
    putInt (failuresOf s) (ask `unsafeShiftR` 1) t3
    pure (if proven then ask else 0)
  else do
  setClear (seenOf s)
  putInt (budgetsOf s) 0 budget
  putInt (budgetsOf s) 1 budget
  putInt (failuresOf s) 0 NOTHING
  putInt (failuresOf s) 1 NOTHING
  setDead s 0
  dominoBoth s plies ask 0
  t6 <- getDead s
  pure (ask .&. complement t6)

-- The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
exitIsDead :: Ptr SearchMemory -> IO Bool
exitIsDead s = do
  let p = rulePositionOf s
  flagged <- getRuleFlagged s
  writeCode p (codeOf s) 0
  t3 <- setHas (ruleDeadOf s) (codeOf s) 0
  if t3 then pure True else do
  t4 <- staticTests p (askBit flagged) TEST_BOTH
  proven <- if t4 /= 0 then pure True else do { t5 <- stalematedSide p flagged; pure t5 }
  proven4 <- if not proven then do
      copyPosition (searchPositionOf s) p
      proven1 <- run s flagged DOMINO_PLIES DOMINO_MOVES
      t9 <- getRuleBudget s
      t10 <- getBudget s
      setRuleBudget s (t9 - (DOMINO_MOVES - t10))
      t12 <- if not proven1 then do { t11 <- getFailure s; pure (t11 /= MATE) } else pure False
      if t12 then do
        proven2 <- stuckMater p flagged
        if not proven2 then do
          proven3 <- run s flagged DEEP_PLIES DEEP_MOVES
          t15 <- getRuleBudget s
          t16 <- getBudget s
          setRuleBudget s (t15 - (DEEP_MOVES - t16))
          pure proven3
        else pure proven2
      else pure proven1
    else pure proven
  if not proven4 then pure False else do
  writeCode p (codeOf s) 0
  _ <- setPut (ruleDeadOf s) (codeOf s) 0 0
  pure True

-- Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
ruleMove :: Ptr SearchMemory -> Int -> Int -> Bool -> IO Bool
ruleMove s ply move isExit = do
  let p = rulePositionOf s
  let choices = if ((move `unsafeShiftR` 12) .&. FLAG_PROMOTION) /= 0 then 4 else 1
  let
    next1 = do
      pure False
    loop1 i = do
      if i < choices then do
        t1 <- getRuleBudget s
        if t1 <= 0 then do
          setRuleFailure s BUDGET
          pure True
        else do
        t2 <- getRuleBudget s
        setRuleBudget s (t2 - 1)
        undo <- make p move (at promotions i)
        t4 <- getSide p
        t5 <- getRuleFlagged s
        t7 <- if t4 == t5 then do { t6 <- inCheck p; pure t6 } else pure False
        t9 <- if t7 then do { t8 <- standing p; pure (t8 == MATED) } else pure False
        hit1 <- if t9 then do
            setRuleFailure s MATE
            pure True
          else do
            if not isExit then do
              hit <- ruleHits s (ply + 1)
              pure hit
            else do
              t11 <- exitIsDead s
              if not t11 then do
                setRuleFailure s HORIZON
                pure True
              else pure False
        unmake p undo
        if hit1 then pure True else do
        loop1 (i + 1)
      else next1
  loop1 0

-- The search under a move rule: depth first through the region, the exits of each position first, cut where the
-- rule or repetition ends the game and where the clock's bound says that nothing can come in time.
ruleHits :: Ptr SearchMemory -> Int -> IO Bool
ruleHits s ply = do
  let p = rulePositionOf s
  writeCode p (codeOf s) 0
  t2 <- getUseDrawn s
  t4 <- if t2 then do { t3 <- setHas (drawnOf s) (codeOf s) 0; pure t3 } else pure False
  if t4 then pure False else do
  t5 <- getHalfmove p
  met <- setPut (ruleSeenOf s) (codeOf s) 0 t5
  let
    next1 = do
      t7 <- getMoveRule s
      t8 <- getHalfmove p
      let left = t7 - t8
      if left <= 0 then pure False else do
      t9 <- getBounded s
      t11 <- if t9 then do { t10 <- inTime (clockOf s) p left; pure (not t10) } else pure False
      if t11 then pure False else do
      c <- look p
      let n = 16 * ply
      t12 <- getSide p
      t13 <- men p t12
      t14 <- stuckPawns p
      let own = t13 .&. complement t14
      t15 <- getSide p
      enemies <- men p (t15 `xor` WHITE)
      let
        loop1 n1 own1 = do
          if own1 /= 0 then do
            let from = lsb own1
            let own2 = own1 .&. (own1 - 1)
            putInt (ruleFromOf s) n1 from
            t17 <- targetsOf p from c
            put64 (ruleTargetsOf s) n1 t17
            let n2 = n1 + 1
            loop1 n2 own2
          else pure n1
      n3 <- loop1 n own
      let
        next2 = do
          let
            next3 = do
              pure False
            loop3 i = do
              if i < n3 then do
                from1 <- getInt (ruleFromOf s) i
                t19 <- getByte (boardOf p) from1
                let kind = t19 .&. 7
                targets <- if kind == PAWN then pure 0 else do { t20 <- get64 (ruleTargetsOf s) i; pure (t20 .&. complement enemies) }
                let
                  loop4 targets1 = do
                    if targets1 /= 0 then do
                      let to = lsb targets1
                      let targets2 = targets1 .&. (targets1 - 1)
                      t22 <- flagsOf p kind from1 to
                      t23 <- ruleMove s ply (from1 .|. (to `unsafeShiftL` 6) .|. (t22 `unsafeShiftL` 12)) False
                      if t23 then pure True else do
                      loop4 targets2
                    else loop3 (i + 1)
                loop4 targets
              else next3
          loop3 (16 * ply)
        loop2 i1 = do
          if i1 < n3 then do
            from2 <- getInt (ruleFromOf s) i1
            t25 <- getByte (boardOf p) from2
            let kind1 = t25 .&. 7
            targets3 <- if kind1 == PAWN then do { t26 <- get64 (ruleTargetsOf s) i1; pure t26 } else do { t27 <- get64 (ruleTargetsOf s) i1; pure (t27 .&. enemies) }
            let
              loop5 targets4 = do
                if targets4 /= 0 then do
                  let to1 = lsb targets4
                  let targets5 = targets4 .&. (targets4 - 1)
                  t29 <- flagsOf p kind1 from2 to1
                  t30 <- ruleMove s ply (from2 .|. (to1 `unsafeShiftL` 6) .|. (t29 `unsafeShiftL` 12)) True
                  if t30 then pure True else do
                  loop5 targets5
                else loop2 (i1 + 1)
            loop5 targets3
          else next2
      loop2 (16 * ply)
  if met >= 0 then do
    t31 <- getHalfmove p
    if met <= t31 then pure False else do
    t32 <- getHalfmove p
    setTag (ruleSeenOf s) (codeOf s) 0 t32
    next1
  else next1

-- The searches again under the rules, for a side they left open without them (first: why the first one failed). True
-- when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
runRules :: Ptr SearchMemory -> Ptr PositionMemory -> Int -> Int -> Int -> IO Bool
runRules s p flagged moveRule first = do
  t2 <- if moveRule > 0 then do { t1 <- getHalfmove p; pure (t1 + MAX_LEFT >= moveRule) } else pure False
  proven4 <- if t2 then do
      stands <- standing p
      copyPosition (rulePositionOf s) p
      setClear (ruleSeenOf s)
      setClear (ruleDeadOf s)
      setRuleFlagged s flagged
      setRuleBudget s RULE_MOVES
      setRuleFailure s NOTHING
      setMoveRule s moveRule
      t7 <- getCastling p
      setBounded s (t7 == 0)
      proven2 <- if stands /= PLAYING then do
          t8 <- getSide p
          let proven = t8 /= flagged || stands == STALEMATED
          if not proven then do
            setRuleFailure s MATE
            pure proven
          else pure proven
        else do
          t9 <- getHalfmove p
          clockOpen (clockOf s) p (flagged `xor` WHITE) (moveRule - t9)
          t11 <- ruleHits s 0
          let proven1 = not t11
          pure proven1
      t12 <- getSearchMoves s
      t13 <- getRuleBudget s
      t15 <- if t13 > 0 then do { t14 <- getRuleBudget s; pure t14 } else pure 0
      setSearchMoves s (t12 + (RULE_MOVES - t15))
      t16 <- getRuleFailure s
      setFailure s t16
      pure proven2
    else do
      t17 <- getUseDrawn s
      if t17 then do
        let budget = if first == MATE then DOMINO_MOVES else DEEP_MOVES
        copyPosition (searchPositionOf s) p
        setHeedDrawn s True
        proven3 <- run s flagged DEEP_PLIES budget
        setHeedDrawn s False
        t20 <- getSearchMoves s
        t21 <- getBudget s
        setSearchMoves s (t20 + (budget - t21))
        pure proven3
      else pure False
  pure proven4

-- ==== 12. The ladder ====

-- An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
data Proof = Proof {
  proofProven :: !Bool,
  proofReason :: !Int,
  proofMoves :: !Int
  }
noProof :: Proof
noProof = Proof False 0 0

answer :: Ptr SearchMemory -> Bool -> Int -> IO Proof
answer s proven reason = do
  let a = noProof
  t1 <- getSearchMoves s
  let a1 = a { proofProven = proven, proofReason = reason, proofMoves = t1 }
  pure a1

-- Can White (white = true) or Black never be mated from p, whatever legal moves are played?
prove :: Ptr SearchMemory -> Ptr PositionMemory -> Bool -> Int -> IO Proof
prove s p white moveRule = do
  let flagged = if white then WHITE else BLACK
  setSearchMoves s 0
  t1 <- materialTest p flagged
  if t1 then answer s True MATERIAL else do
  t3 <- lockTest p (askBit flagged)
  if t3 /= 0 then answer s True LOCK else do
  t5 <- stalematedSide p flagged
  if t5 then answer s True LOCK else do
  copyPosition (searchPositionOf s) p
  proven <- run s flagged DOMINO_PLIES DOMINO_MOVES
  t9 <- getBudget s
  setSearchMoves s (DOMINO_MOVES - t9)
  if proven then answer s True DOMINO else do
  first <- getFailure s
  let
    next1 = do
      setUseDrawn s False
      proven1 <- runRules s p flagged moveRule first
      if proven1 then answer s True RULES else do
      t14 <- getFailure s
      answer s False t14
  if first /= MATE then do
    t16 <- stuckMater p flagged
    if t16 then answer s True STUCK else do
    proven2 <- run s flagged DEEP_PLIES DEEP_MOVES
    t19 <- getSearchMoves s
    t20 <- getBudget s
    setSearchMoves s (t19 + (DEEP_MOVES - t20))
    if proven2 then answer s True DEEP else do
    next1
  else next1

-- ==== 13. Reading a FEN ====

-- Why a FEN is refused; 0: it is read.
pattern READ, SYNTAX, KINGS, PAWN_RANK, OPPONENT_IN_CHECK, PAWNS, PIECES, PROMOTED, CAPTURES, CHECKS :: Int
pattern READ = 0
pattern SYNTAX = 1
pattern KINGS = 2
pattern PAWN_RANK = 3
pattern OPPONENT_IN_CHECK = 4
pattern PAWNS = 5
pattern PIECES = 6
pattern PROMOTED = 7
pattern CAPTURES = 8
pattern CHECKS = 9
fenErrors :: [String]
fenErrors = ["", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"]

-- Puts a man (or 0) on a square and returns the one that was there.
put :: Ptr PositionMemory -> Int -> Int -> IO Int
put p sq man = do
  before <- getByte (boardOf p) sq
  when (before /= 0) $ do
    t2 <- get64 (bbOf p) before
    put64 (bbOf p) before (t2 `xor` bit sq)
    t3 <- get64 (bbOf p) (before .&. WHITE)
    put64 (bbOf p) (before .&. WHITE) (t3 `xor` bit sq)
  when (man /= 0) $ do
    t4 <- get64 (bbOf p) man
    put64 (bbOf p) man (t4 .|. bit sq)
    t5 <- get64 (bbOf p) (man .&. WHITE)
    put64 (bbOf p) (man .&. WHITE) (t5 .|. bit sq)
  putByte (boardOf p) sq man
  pure before

-- Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
-- pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
-- side has lost men.
beyond :: Int -> Int -> Int
beyond n start =
  if n > start then n - start else 0
{-# INLINE beyond #-}

materialProblem :: Ptr PositionMemory -> IO Int
materialProblem p = do
  let
    next1 = do
      allocaBytes 72 $ \fewest -> do
      let
        next2 = do
          pure READ
        loop2 i = do
          if i < (2 :: Int) then do
            let us = if i == 0 then WHITE else BLACK
            pawns <- men p (us .|. PAWN)
            let pawnFile = fileA
            if (north (fillNorth pawns everySquare) .&. pawns) == 0 then loop2 (i + 1) else do
            let
              loop3 j = do
                if j < (9 :: Int) then do
                  putInt fewest j 0
                  loop3 (j + 1)
                else pure ()
            loop3 0
            let
              loop4 file pawnFile1 = do
                if file < (8 :: Int) then do
                  let n = count (pawns .&. pawnFile1)
                  let pawnFile2 = pawnFile1 `unsafeShiftL` 1
                  let
                    loop5 one = do
                      if one < n then do
                        left <- getInt fewest 0
                        putInt fewest 0 99
                        let
                          loop6 j1 left1 = do
                            if j1 < (9 :: Int) then do
                              let away = if file > j1 - 1 then file - (j1 - 1) else j1 - 1 - file
                              let here = left1 + away
                              left2 <- getInt fewest j1
                              t4 <- getInt fewest (j1 - 1)
                              t6 <- if here < t4 then pure here else do { t5 <- getInt fewest (j1 - 1); pure t5 }
                              putInt fewest j1 t6
                              loop6 (j1 + 1) left2
                            else pure ()
                        loop6 1 left
                        loop5 (one + 1)
                      else pure ()
                  loop5 0
                  loop4 (file + 1) pawnFile2
                else pure ()
            loop4 0 pawnFile
            t7 <- getInt fewest 8
            t8 <- men p (us `xor` WHITE)
            if t7 > 16 - count t8 then pure CAPTURES else do
            loop2 (i + 1)
          else next2
      loop2 0
    loop1 i1 = do
      if i1 < (2 :: Int) then do
        let us1 = if i1 == 0 then WHITE else BLACK
        t9 <- men p (us1 .|. PAWN)
        let pawns1 = count t9
        bishops <- men p (us1 .|. BISHOP)
        t11 <- men p (us1 .|. QUEEN)
        t12 <- men p (us1 .|. ROOK)
        t13 <- men p (us1 .|. KNIGHT)
        let extra = beyond (count t11) 1 + beyond (count t12) 2 + beyond (count t13) 2 + beyond (count (bishops .&. darkSquares)) 1 + beyond (count (bishops .&. complement darkSquares)) 1
        if pawns1 > 8 then pure PAWNS else do
        t14 <- men p us1
        if count t14 > 16 then pure PIECES else do
        if extra > 8 - pawns1 then pure PROMOTED else do
        loop1 (i1 + 1)
      else next1
  loop1 0

-- The men that check the king on `king`, of colour by.
checkers :: Ptr PositionMemory -> Int -> Int -> IO Word64
checkers p king by = do
  occ <- occupied p
  queens <- men p (by .|. QUEEN)
  t3 <- men p (by .|. PAWN)
  t4 <- men p (by .|. KNIGHT)
  t5 <- men p (by .|. ROOK)
  t6 <- men p (by .|. BISHOP)
  pure (((if by == WHITE then at blackPawnFrom king else at whitePawnFrom king) .&. t3) .|. (at knightFrom king .&. t4) .|. (rookFrom king occ .&. (t5 .|. queens)) .|. (bishopFrom king occ .&. (t6 .|. queens)))

-- Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
safeWith :: Ptr PositionMemory -> Int -> Int -> Int -> Int -> Int -> Int -> IO Bool
safeWith p a manA b manB c manC = do
  oldA <- put p a manA
  oldB <- put p b manB
  oldC <- if c >= 0 then do { t3 <- put p c manC; pure t3 } else pure 0
  t5 <- inCheck p
  let safe = not t5
  when (c >= 0) $ do
    _ <- put p c oldC
    pure ()
  _ <- put p b oldB
  _ <- put p a oldA
  pure safe

-- Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
answersAll :: Int -> Word64 -> Int -> Word64 -> Bool
answersAll king checking s filled =
  let rest = checking .&. complement (bit s) in
  let
    next1 =
      True
    loop1 rest1 =
      if rest1 /= 0 then
        if (at between ((king `unsafeShiftL` 6) .|. lsb rest1) .&. filled) == 0 then False else
        let rest2 = rest1 .&. (rest1 - 1) in
        loop1 rest2
      else next1
   in
  loop1 rest

-- Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
-- back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
-- the halfmove clock running.
checkExplained :: Ptr PositionMemory -> Int -> Bool -> IO Bool
checkExplained p enPassant quiet = do
  side <- getSide p
  let mover = side `xor` WHITE
  king <- kingSquare p side
  let white = mover == WHITE
  let up = if white then 8 else (-8)
  let first = if white then 0 else 7
  if enPassant /= NO_SQUARE then safeWith p (enPassant - up) (mover .|. PAWN) (enPassant + up) 0 ((-1)) 0 else do
  checking <- checkers p king mover
  all_ <- men p mover
  t6 <- occupied p
  let empty = complement t6
  -- what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  -- pawn that promoted: each only if one is missing
  t7 <- men p side
  let missing = count t7 < 16
  passant <- if missing then do { t8 <- men p (side .|. PAWN); pure (count t8 < 8) } else pure False
  t10 <- men p (mover .|. PAWN)
  let promoted = count t10 < 8
  let taken = if missing && not quiet then side .|. KNIGHT else 0
  let
    next1 = do
      pure False
    loop1 all1 = do
      if all1 /= 0 then do
        let s = lsb all1
        man <- getByte (boardOf p) s
        let kind = man .&. 7
        let file = s .&. 7
        let rank = if white then s `unsafeShiftR` 3 else 7 - (s `unsafeShiftR` 3)
        let one = s - up
        let all2 = all1 .&. (all1 - 1)
        let
          next2 = do
            if kind == PAWN then loop1 all2 else do
            let from = at kingFrom s   -- a piece's move
            let from1 = if kind == KNIGHT then at knightFrom s else from
            from3 <- if kind == BISHOP then do
                t13 <- occupied p
                let from2 = bishopFrom s t13
                pure from2
              else pure from1
            from5 <- if kind == ROOK then do
                t15 <- occupied p
                let from4 = rookFrom s t15
                pure from4
              else pure from3
            from7 <- if kind == QUEEN then do
                t18 <- occupied p
                t19 <- occupied p
                let from6 = rookFrom s t18 .|. bishopFrom s t19
                pure from6
              else pure from5
            let from8 = from7 .&. empty
            let
              next3 = do
                if kind == KING && rank == 0 && (file == 2 || file == 6) then do
                  let rook = if file == 6 then s - 1 else s + 1
                  t20 <- getByte (boardOf p) rook
                  if t20 /= (mover .|. ROOK) then loop1 all2 else do
                  let
                    loop3 kingFile = do
                      if kingFile < (7 :: Int) then do
                        let
                          loop4 rookFile = do
                            if rookFile < (8 :: Int) then do
                              let a = 8 * first + kingFile
                              let b = 8 * first + rookFile
                              if rookFile == kingFile || (file == 6) /= (rookFile > kingFile) then loop4 (rookFile + 1) else do
                              if ((bit a .|. bit b) .&. complement (empty .|. bit s .|. bit rook)) /= 0 then loop4 (rookFile + 1) else do
                              if not (answersAll king checking rook (bit a .|. bit b)) then loop4 (rookFile + 1) else do
                              _ <- put p s 0
                              _ <- put p rook 0
                              _ <- put p a man
                              _ <- put p b (mover .|. ROOK)
                              t25 <- inCheck p
                              let safe = not t25
                              _ <- put p a 0
                              _ <- put p b 0
                              _ <- put p s man
                              _ <- put p rook (mover .|. ROOK)
                              if safe then pure True else do
                              loop4 (rookFile + 1)
                            else loop3 (kingFile + 1)
                        loop4 0
                      else loop1 all2
                  loop3 1
                else loop1 all2
              loop2 from9 = do
                if from9 /= 0 then do
                  let x = lsb from9
                  let from10 = from9 .&. (from9 - 1)
                  t31 <- if answersAll king checking s (bit x) then do { t30 <- safeWith p x man s taken ((-1)) 0; pure t30 } else pure False
                  if t31 then pure True else do
                  loop2 from10
                else next3
            loop2 from8
        if not quiet && (if kind == PAWN then rank >= 2 else promoted && kind /= KING && rank == 7) then do
          let free_ = (empty .&. bit one) /= 0
          t33 <- if free_ && answersAll king checking s (bit one) then do { t32 <- safeWith p one (mover .|. PAWN) s 0 ((-1)) 0; pure t32 } else pure False
          if t33 then pure True else do
          t35 <- if free_ && kind == PAWN && rank == 3 && (empty .&. bit (one - up)) /= 0 && answersAll king checking s (bit (one - up)) then do { t34 <- safeWith p (one - up) (mover .|. PAWN) s 0 ((-1)) 0; pure t34 } else pure False
          if t35 then pure True else do
          let
            loop5 sideStep = do
              if sideStep <= (1 :: Int) then do
                let x1 = one + sideStep
                if file + sideStep < 0 || file + sideStep > 7 || (empty .&. bit x1) == 0 then loop5 (sideStep + 2) else do
                t37 <- if taken /= 0 && answersAll king checking s (bit x1) then do { t36 <- safeWith p x1 (mover .|. PAWN) s taken ((-1)) 0; pure t36 } else pure False
                if t37 then pure True else do
                t39 <- if kind == PAWN && passant && rank == 5 && free_ && answersAll king checking s (bit x1 .|. bit one) then do { t38 <- safeWith p x1 (mover .|. PAWN) s 0 one (side .|. PAWN); pure t38 } else pure False
                if t39 then pure True else do
                loop5 (sideStep + 2)
              else next2
          loop5 ((-1))
        else next2
      else next1
  loop1 all_

-- A letter of a FEN: the man it stands for, or 0.
manOf :: Int -> Int
manOf letter =
  let small = letter .|. 32 in
  let colour = if letter == small then BLACK else WHITE in
  if small == 112 then colour .|. PAWN else
  if small == 110 then colour .|. KNIGHT else
  if small == 98 then colour .|. BISHOP else
  if small == 114 then colour .|. ROOK else
  if small == 113 then colour .|. QUEEN else
  if small == 107 then colour .|. KING else
  0

-- The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
-- board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
-- have given: both colours start alike.
readCastling :: Ptr PositionMemory -> Ptr Word8 -> Int -> Int -> IO ()
readCastling p text from to = do
  allocaBytes 16 $ \rookFiles -> do
  putInt rookFiles 0 ((-1))
  putInt rookFiles 1 ((-1))
  setCastling p 0
  let
    loop1 i kingFile = do
      if i < to then do
        t1 <- getByte text i
        let letter = t1 .|. 32
        t2 <- getByte text i
        let white = letter /= t2
        let us = if white then WHITE else BLACK
        let first = if white then 0 else 56
        t3 <- kingSquare p us
        let king = t3 - first
        t4 <- getByte text i
        if t4 == 45 || king < 0 || king > 7 then loop1 (i + 1) kingFile else do
        rooks <- men p (us .|. ROOK)
        file5 <- if letter == 107 then do
            let
              loop2 f file = do
                if f < (8 :: Int) then if (rooks .&. bit (first + f)) /= 0 then loop2 (f + 1) f else loop2 (f + 1) file else pure file
            file1 <- loop2 (king + 1) ((-1))
            pure file1
          else do
            if letter == 113 then do
              let
                loop3 f1 file2 = do
                  if f1 >= (0 :: Int) then if (rooks .&. bit (first + f1)) /= 0 then loop3 (f1 - 1) f1 else loop3 (f1 - 1) file2 else pure file2
              file3 <- loop3 (king - 1) ((-1))
              pure file3
            else do
              if letter >= 97 && letter <= 104 && (rooks .&. bit (first + letter - 97)) /= 0 then do
                let file4 = letter - 97
                pure file4
              else pure ((-1))
        if file5 < 0 then loop1 (i + 1) kingFile else do
        let wing = if file5 > king then 0 else 1
        t9 <- if kingFile >= 0 && kingFile /= king then pure True else do { t6 <- getInt rookFiles wing; t8 <- if t6 >= 0 then do { t7 <- getInt rookFiles wing; pure (t7 /= file5) } else pure False; pure t8 }
        if t9 then loop1 (i + 1) kingFile else do
        putInt rookFiles wing file5
        let right = (if white then 0 else 2) + wing
        t10 <- getCastling p
        setCastling p (t10 .|. (1 `unsafeShiftL` right))
        putByte (castlingRookOf p) right (first + file5)
        loop1 (i + 1) king
      else pure kingFile
  kingFile1 <- loop1 from ((-1))
  let
    loop4 sq = do
      if sq < (64 :: Int) then do
        putByte (rightsAtOf p) sq 0
        loop4 (sq + 1)
      else pure ()
  loop4 0
  when (kingFile1 >= 0) $ do
    putByte (rightsAtOf p) kingFile1 3
    putByte (rightsAtOf p) (56 + kingFile1) 12
  let
    loop5 wing1 = do
      if wing1 < (2 :: Int) then do
        t11 <- getInt rookFiles wing1
        if t11 < 0 then loop5 (wing1 + 1) else do
        t12 <- getInt rookFiles wing1
        putByte (rightsAtOf p) t12 (1 `unsafeShiftL` wing1)
        t13 <- getInt rookFiles wing1
        putByte (rightsAtOf p) (56 + t13) (4 `unsafeShiftL` wing1)
        loop5 (wing1 + 1)
      else pure ()
  loop5 0
  pure ()

-- A number, at most 9999, or -1 when something else than a digit is in it.
readNumber :: Ptr Word8 -> Int -> Int -> IO Int
readNumber text from to = do
  t2 <- if to == from + 1 then do { t1 <- getByte text from; pure (t1 == 45) } else pure False
  if t2 then pure 0 else do
  let
    next1 n = do
      pure n
    loop1 i n1 = do
      if i < to then do
        t3 <- getByte text i
        t5 <- if t3 < 48 then pure True else do { t4 <- getByte text i; pure (t4 > 57) }
        if t5 then pure ((-1)) else do
        t6 <- getByte text i
        let n2 = 10 * n1 + (t6 - 48)
        if n2 > 9999 then loop1 (i + 1) 9999 else loop1 (i + 1) n2
      else next1 n1
  loop1 from 0

castlingLetter :: Int -> Bool
castlingLetter letter =
  let small = letter .|. 32 in
  (small >= 97 && small <= 104) || small == 107 || small == 113

-- Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
readFenBytes :: Ptr PositionMemory -> Ptr Word8 -> Int -> Bool -> IO Int
readFenBytes p text n strict = do
  allocaBytes 48 $ \start -> do
  allocaBytes 48 $ \end -> do
  let
    loop1 f = do
      if f < (6 :: Int) then do
        putInt start f 0
        putInt end f 0
        loop1 (f + 1)
      else pure ()
  loop1 0
  let
    loop2 fields i = do
      if i < n && fields < 6 then do
        let
          loop3 i1 = do
            t6 <- if i1 < n then do { t1 <- getByte text i1; t5 <- if t1 == 32 then pure True else do { t2 <- getByte text i1; t4 <- if t2 >= 9 then do { t3 <- getByte text i1; pure (t3 <= 13) } else pure False; pure t4 }; pure t5 } else pure False
            if t6 then do
              let i2 = i1 + 1
              loop3 i2
            else pure i1
        i3 <- loop3 i
        if i3 == n then pure fields else do
        putInt start fields i3
        let
          loop4 i4 = do
            t8 <- if i4 < n then do { t7 <- getByte text i4; pure (t7 /= 32) } else pure False
            t12 <- if t8 then do { t9 <- getByte text i4; t11 <- if t9 < 9 then pure True else do { t10 <- getByte text i4; pure (t10 > 13) }; pure t11 } else pure False
            if t12 then do
              let i5 = i4 + 1
              loop4 i5
            else pure i4
        i6 <- loop4 i3
        putInt end fields i6
        let fields1 = fields + 1
        loop2 fields1 i6
      else pure fields
  fields2 <- loop2 0 0
  if fields2 < 2 then pure SYNTAX else do
  -- the board
  let
    loop5 k = do
      if k < (16 :: Int) then do
        put64 (bbOf p) k 0
        loop5 (k + 1)
      else pure ()
  loop5 0
  let
    loop6 sq = do
      if sq < (64 :: Int) then do
        putByte (boardOf p) sq 0
        loop6 (sq + 1)
      else pure ()
  loop6 0
  t13 <- getInt start 0
  t14 <- getInt end 0
  let end1 = t14
  let
    next1 rank file = do
      if file /= 8 || rank /= 0 then pure SYNTAX else do
      -- the other fields
      t15 <- getInt end 1
      t16 <- getInt start 1
      t22 <- if t15 - t16 /= 1 then pure True else do { t17 <- getInt start 1; t18 <- getByte text t17; t21 <- if t18 /= 119 then do { t19 <- getInt start 1; t20 <- getByte text t19; pure (t20 /= 98) } else pure False; pure t21 }
      if t22 then pure SYNTAX else do
      t23 <- getInt start 1
      t24 <- getByte text t23
      let white = t24 == 119
      t25 <- getInt end 2
      t26 <- getInt start 2
      rights <- if t25 - t26 > 1 then pure True else do { t29 <- if fields2 > 2 then do { t27 <- getInt start 2; t28 <- getByte text t27; pure (t28 /= 45) } else pure False; pure t29 }
      let
        next2 = do
          t31 <- getInt end 3
          t32 <- getInt start 3
          let
            next3 square = do
              setSide p (if white then WHITE else BLACK)
              setEnPassant p NO_SQUARE
              t33 <- getInt start 4
              t34 <- getInt end 4
              t35 <- readNumber text t33 t34
              setHalfmove p t35
              t36 <- getHalfmove p
              t40 <- if t36 < 0 then pure True else do { t37 <- getInt start 5; t38 <- getInt end 5; t39 <- readNumber text t37 t38; pure (t39 < 0) }
              if t40 then pure SYNTAX else do
              t41 <- men p (WHITE .|. KING)
              t43 <- if count t41 /= 1 then pure True else do { t42 <- men p (BLACK .|. KING); pure (count t42 /= 1) }
              if t43 then pure KINGS else do
              t44 <- men p (WHITE .|. PAWN)
              t45 <- men p (BLACK .|. PAWN)
              if ((t44 .|. t45) .&. (rank1 .|. rank8)) /= 0 then pure PAWN_RANK else do
              t46 <- getInt start 2
              t47 <- getInt end 2
              readCastling p text t46 t47
              -- the en passant square stands only behind a pawn that has just advanced two squares
              let up = if white then 8 else (-8)
              square1 <- if square /= NO_SQUARE then do
                  t50 <- if (square `unsafeShiftR` 3) == (if white then 5 else 2) then do { t49 <- getHalfmove p; pure (t49 == 0) } else pure False
                  stands <- if t50 then do { t51 <- getByte (boardOf p) square; pure (t51 == 0) } else pure False
                  t54 <- if not stands then pure True else do { t53 <- getByte (boardOf p) (square + up); pure (t53 /= 0) }
                  t57 <- if t54 then pure True else do { t55 <- getByte (boardOf p) (square - up); t56 <- getSide p; pure (t55 /= ((t56 `xor` WHITE) .|. PAWN)) }
                  if t57 then pure NO_SQUARE else pure square
                else pure square
              t58 <- getSide p
              t59 <- kingSquare p (t58 `xor` WHITE)
              t60 <- getSide p
              t61 <- occupied p
              t62 <- attackedBy p t59 t60 t61
              if t62 then pure OPPONENT_IN_CHECK else do
              let
                next4 square2 = do
                  t64 <- if square2 /= NO_SQUARE then do { t63 <- canCaptureEnPassant p square2; pure t63 } else pure False
                  when t64 $ do
                    setEnPassant p square2
                  pure READ
              if strict then do
                problem <- materialProblem p
                if problem /= READ then pure problem else do
                t67 <- if square1 /= NO_SQUARE then do { t66 <- checkExplained p square1 False; pure (not t66) } else pure False
                let square3 = if t67 then NO_SQUARE else square1
                t69 <- if square3 == NO_SQUARE then do { t68 <- inCheck p; pure t68 } else pure False
                t73 <- if t69 then do { t70 <- getHalfmove p; t72 <- if t70 == 0 then pure True else do { t71 <- checkExplained p NO_SQUARE True; pure (not t71) }; pure t72 } else pure False
                if t73 then do
                  t74 <- checkExplained p NO_SQUARE False
                  if not t74 then pure CHECKS else do
                  setHalfmove p 0   -- only a capture or a pawn move gives this check: the clock starts again
                  next4 square3
                else next4 square3
              else next4 square1
          if t31 - t32 == 2 then do
            t75 <- getInt start 3
            t76 <- getByte text t75
            let f1 = t76 - 97
            t77 <- getInt start 3
            t78 <- getByte text (t77 + 1)
            let r = t78 - 49
            if not (onBoard f1 r) then pure SYNTAX else do
            let square4 = 8 * r + f1
            next3 square4
          else do
            t84 <- if fields2 > 3 then do { t79 <- getInt end 3; t80 <- getInt start 3; t83 <- if t79 - t80 /= 1 then pure True else do { t81 <- getInt start 3; t82 <- getByte text t81; pure (t82 /= 45) }; pure t83 } else pure False
            if t84 then pure SYNTAX else do
            next3 NO_SQUARE
      if rights then do
        t85 <- getInt start 2
        t86 <- getInt end 2
        let end2 = t86
        let
          loop8 k1 = do
            if k1 < end2 then do
              t87 <- getByte text k1
              if not (castlingLetter t87) then pure SYNTAX else do
              loop8 (k1 + 1)
            else next2
        loop8 t85
      else next2
    loop7 k2 rank2 file1 = do
      if k2 < end1 then do
        letter <- getByte text k2
        if letter == 47 then do
          if file1 /= 8 || rank2 == 0 then pure SYNTAX else do
          let rank4 = rank2 - 1
          loop7 (k2 + 1) rank4 0
        else do
          if letter >= 49 && letter <= 56 then do
            let file2 = file1 + (letter - 48)
            loop7 (k2 + 1) rank2 file2
          else do
            let man = manOf letter
            if man == 0 || file1 > 7 then pure SYNTAX else do
            _ <- put p (8 * rank2 + file1) man
            let file3 = file1 + 1
            loop7 (k2 + 1) rank2 file3
      else next1 rank2 file1
  loop7 t13 7 0

-- ==== 14. A game ====

-- How a game stands.
pattern ONGOING, WHITE_MATES, BLACK_MATES, STALEMATE, SEVENTY_FIVE_MOVES, FIVEFOLD, DEAD_POSITION, WHITE_ON_TIME, BLACK_ON_TIME, WHITE_BY_RESIGNATION, BLACK_BY_RESIGNATION, DRAW_ON_TIME, DRAW_ON_RESIGNATION, FIFTY_MOVES, THREEFOLD :: Int
pattern ONGOING = 0
pattern WHITE_MATES = 1
pattern BLACK_MATES = 2
pattern STALEMATE = 3
pattern SEVENTY_FIVE_MOVES = 4
pattern FIVEFOLD = 5
pattern DEAD_POSITION = 6
pattern WHITE_ON_TIME = 7
pattern BLACK_ON_TIME = 8
pattern WHITE_BY_RESIGNATION = 9
pattern BLACK_BY_RESIGNATION = 10
pattern DRAW_ON_TIME = 11
pattern DRAW_ON_RESIGNATION = 12
pattern FIFTY_MOVES = 13
pattern THREEFOLD = 14
resultNames :: [String]
resultNames = ["ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition", "dead position", "white wins on time", "black wins on time", "white wins by resignation", "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"]
pattern MAX_HISTORY :: Int
pattern MAX_HISTORY = 160

-- A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
-- fiftyMoves and at threefold repetition with threefold; and at a dead position.
data GameMemory
gamePositionOf :: Ptr GameMemory -> Ptr PositionMemory
gamePositionOf p = plusPtr p 0
getResult :: Ptr GameMemory -> IO Int   -- ONGOING until the game ends
getResult p = peekByteOff p 296
setResult :: Ptr GameMemory -> Int -> IO ()
setResult p = pokeByteOff p 296
getPly :: Ptr GameMemory -> IO Int   -- plies played
getPly p = peekByteOff p 304
setPly :: Ptr GameMemory -> Int -> IO ()
setPly p = pokeByteOff p 304
getRepetitions :: Ptr GameMemory -> IO Int   -- how many times the position has occurred
getRepetitions p = peekByteOff p 312
setRepetitions :: Ptr GameMemory -> Int -> IO ()
setRepetitions p = pokeByteOff p 312
getWhiteDownAt :: Ptr GameMemory -> IO Int   -- the ply at which each side was proven unable to mate, or -1
getWhiteDownAt p = peekByteOff p 320
setWhiteDownAt :: Ptr GameMemory -> Int -> IO ()
setWhiteDownAt p = pokeByteOff p 320
getBlackDownAt :: Ptr GameMemory -> IO Int
getBlackDownAt p = peekByteOff p 328
setBlackDownAt :: Ptr GameMemory -> Int -> IO ()
setBlackDownAt p = pokeByteOff p 328
getFiftyMoves :: Ptr GameMemory -> IO Bool   -- the rules it ends at by itself
getFiftyMoves p = getFlag (plusPtr p 336) 0
setFiftyMoves :: Ptr GameMemory -> Bool -> IO ()
setFiftyMoves p = putFlag (plusPtr p 336) 0
getThreefold :: Ptr GameMemory -> IO Bool
getThreefold p = getFlag (plusPtr p 344) 0
setThreefold :: Ptr GameMemory -> Bool -> IO ()
setThreefold p = putFlag (plusPtr p 344) 0
historyOf :: Ptr GameMemory -> Ptr Word64   -- the codes of the positions since the last capture or pawn move
historyOf p = plusPtr p 352
getLength :: Ptr GameMemory -> IO Int
getLength p = peekByteOff p 5472
setLength :: Ptr GameMemory -> Int -> IO ()
setLength p = pokeByteOff p 5472
getPassantBefore :: Ptr GameMemory -> IO Bool   -- of the position before: did an en passant capture stand, a pawn's check?
getPassantBefore p = getFlag (plusPtr p 5480) 0
setPassantBefore :: Ptr GameMemory -> Bool -> IO ()
setPassantBefore p = putFlag (plusPtr p 5480) 0
getCheckBefore :: Ptr GameMemory -> IO Bool
getCheckBefore p = getFlag (plusPtr p 5488) 0
setCheckBefore :: Ptr GameMemory -> Bool -> IO ()
setCheckBefore p = putFlag (plusPtr p 5488) 0
getSearch :: Ptr GameMemory -> IO (Ptr SearchMemory)
getSearch p = peekByteOff p 5496
setSearch :: Ptr GameMemory -> Ptr SearchMemory -> IO ()
setSearch p = pokeByteOff p 5496
sizeGame :: Int
sizeGame = 5504

sameCode :: Ptr Word64 -> Int -> Int -> IO Bool
sameCode k i j = do
  t1 <- get64 k i
  t2 <- get64 k j
  t5 <- if t1 == t2 then do { t3 <- get64 k (i + 1); t4 <- get64 k (j + 1); pure (t3 == t4) } else pure False
  t8 <- if t5 then do { t6 <- get64 k (i + 2); t7 <- get64 k (j + 2); pure (t6 == t7) } else pure False
  if t8 then do { t9 <- get64 k (i + 3); t10 <- get64 k (j + 3); pure (t9 == t10) } else pure False
{-# INLINE sameCode #-}

-- The positions before this one that need to come only once more for the game to end.
findDrawn :: Ptr GameMemory -> Int -> IO ()
findDrawn g repetition = do
  s <- getSearch g
  t2 <- getLength g
  let n = t2 - 1
  setUseDrawn s False
  if n < 4 * (repetition - 2) + 1 then pure () else do
  setClear (drawnOf s)
  let
    loop1 i = do
      if i < n then do
        let
          loop2 j times = do
            if j < n then do
              t4 <- sameCode (historyOf g) (WORDS * i) (WORDS * j)
              if t4 then do
                let times1 = times + 1
                loop2 (j + 2) times1
              else loop2 (j + 2) times
            else pure times
        times2 <- loop2 i 0
        t6 <- if times2 >= repetition - 1 then do { t5 <- setPut (drawnOf s) (historyOf g) (WORDS * i) 0; pure (t5 < 0) } else pure False
        if t6 then do
          setUseDrawn s True
          loop1 (i + 1)
        else loop1 (i + 1)
      else pure ()
  loop1 0
  pure ()

-- Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
lowerFlags :: Ptr GameMemory -> Int -> IO ()
lowerFlags g tests = do
  let p = gamePositionOf g
  s <- getSearch g
  t2 <- getBlackDownAt g
  t3 <- getWhiteDownAt g
  let ask = (if t2 < 0 then ASK_WHITE else 0) .|. (if t3 < 0 then ASK_BLACK else 0)
  if ask == 0 then pure () else do
  proven <- if tests /= 0 then do { t4 <- staticTests p ask tests; pure t4 } else pure 0
  proven1 <- stalematedSides p ask proven
  proven10 <- if (ask .&. complement proven1) /= 0 then do
      let open_ = ask .&. complement proven1
      t7 <- runBoth s p open_ DOMINO_PLIES DOMINO_MOVES
      let proven2 = proven1 .|. t7
      allocaBytes 16 $ \first -> do
      t8 <- getSide p
      let me = askBit t8
      let
        loop1 i deep = do
          if i < (2 :: Int) then do
            t9 <- getInt (failuresOf s) i
            putInt first i t9
            t11 <- if (open_ .&. complement proven2 .&. (1 `unsafeShiftL` i)) /= 0 then do { t10 <- getInt first i; pure (t10 /= MATE) } else pure False
            if t11 then do
              let deep1 = deep .|. (1 `unsafeShiftL` i)
              loop1 (i + 1) deep1
            else loop1 (i + 1) deep
          else pure deep
      deep2 <- loop1 0 0
      t14 <- if (deep2 .&. me) /= 0 then do { t12 <- getSide p; t13 <- stuckMater p t12; pure t13 } else pure False
      (proven4, deep4) <- if t14 then do
          let proven3 = proven2 .|. me
          let deep3 = deep2 .&. complement me
          pure (proven3, deep3)
        else pure (proven2, deep2)
      proven6 <- if deep4 /= 0 then do
          t16 <- runBoth s p deep4 DEEP_PLIES DEEP_MOVES
          let proven5 = proven4 .|. t16
          pure proven5
        else pure proven4
      if (ask .&. complement proven6) /= 0 then do
        t17 <- getThreefold g
        findDrawn g (if t17 then 3 else 5)
        let
          loop2 i1 proven7 = do
            if i1 < (2 :: Int) then do
              t22 <- if (ask .&. complement proven7 .&. (1 `unsafeShiftL` i1)) /= 0 then do { t19 <- getFiftyMoves g; t20 <- getInt first i1; t21 <- runRules s p (if i1 == 0 then WHITE else BLACK) (if t19 then 100 else 150) t20; pure t21 } else pure False
              if t22 then do
                let proven8 = proven7 .|. (1 `unsafeShiftL` i1)
                loop2 (i1 + 1) proven8
              else loop2 (i1 + 1) proven7
            else pure proven7
        proven9 <- loop2 0 proven6
        pure proven9
      else pure proven6
    else pure proven1
  when ((proven10 .&. ASK_BLACK) /= 0) $ do
    t23 <- getPly g
    setWhiteDownAt g t23
  if (proven10 .&. ASK_WHITE) /= 0 then do
    t24 <- getPly g
    setBlackDownAt g t24
    pure ()
  else pure ()

-- How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
judge :: Ptr GameMemory -> Int -> IO ()
judge g tests = do
  let p = gamePositionOf g
  stands <- standing p
  if stands /= PLAYING then do
    t3 <- if stands == STALEMATED then pure STALEMATE else do { t2 <- getSide p; pure (if t2 == WHITE then BLACK_MATES else WHITE_MATES) }
    setResult g t3
    pure ()
  else do
  lowerFlags g tests
  t5 <- getHalfmove p
  t6 <- getFiftyMoves g
  if t5 >= (if t6 then 100 else 150) then do
    t7 <- getFiftyMoves g
    setResult g (if t7 then FIFTY_MOVES else SEVENTY_FIVE_MOVES)
    pure ()
  else do
    t8 <- getRepetitions g
    t9 <- getThreefold g
    if t8 >= (if t9 then 3 else 5) then do
      t10 <- getThreefold g
      setResult g (if t10 then THREEFOLD else FIVEFOLD)
      pure ()
    else do
      t11 <- getWhiteDownAt g
      t13 <- if t11 >= 0 then do { t12 <- getBlackDownAt g; pure (t12 >= 0) } else pure False
      if t13 then do
        setResult g DEAD_POSITION
        pure ()
      else pure ()
  t14 <- getEnPassant p
  setPassantBefore g (t14 /= NO_SQUARE)
  t15 <- pawnCheck p
  setCheckBefore g t15
  pure ()

gameOpen :: Ptr GameMemory -> Ptr PositionMemory -> Bool -> Bool -> IO ()
gameOpen g p fiftyMoves threefold = do
  copyPosition (gamePositionOf g) p
  setResult g ONGOING
  setPly g 0
  setRepetitions g 1
  setWhiteDownAt g ((-1))
  setBlackDownAt g ((-1))
  setFiftyMoves g fiftyMoves
  setThreefold g threefold
  setLength g 1
  writeCode p (historyOf g) 0
  judge g TEST_BOTH
  pure ()

-- Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
-- false when it is not legal or the game is over.
playMove :: Ptr GameMemory -> Int -> Int -> Int -> IO Bool
playMove g from to promotion = do
  let p = gamePositionOf g
  t1 <- getResult g
  if t1 /= ONGOING || from < 0 || from > 63 || to < 0 || to > 63 then pure False else do
  t2 <- getSide p
  t3 <- men p t2
  if (t3 .&. bit from) == 0 then pure False else do
  c <- look p
  t4 <- targetsOf p from c
  if (t4 .&. bit to) == 0 then pure False else do
  t5 <- getByte (boardOf p) from
  flags <- flagsOf p (t5 .&. 7) from to
  let promotes = (flags .&. FLAG_PROMOTION) /= 0
  if promotes /= (promotion /= 0) || (promotes && promotion /= QUEEN && promotion /= ROOK && promotion /= BISHOP && promotion /= KNIGHT) then pure False else do
  _ <- make p (from .|. (to `unsafeShiftL` 6) .|. (flags `unsafeShiftL` 12)) promotion
  t8 <- getPly g
  setPly g (t8 + 1)
  -- a position before a capture or a pawn move can never come back
  t9 <- getHalfmove p
  when (t9 == 0) $ do
    setLength g 0
  t10 <- getLength g
  when (t10 == MAX_HISTORY) $ do
    let
      loop1 i = do
        if i < MAX_HISTORY * WORDS then do
          t11 <- get64 (historyOf g) i
          put64 (historyOf g) (i - WORDS) t11
          loop1 (i + 1)
        else pure ()
    loop1 WORDS
    t12 <- getLength g
    setLength g (t12 - 1)
  t13 <- getLength g
  let now = WORDS * t13
  writeCode p (historyOf g) now
  t15 <- getLength g
  setLength g (t15 + 1)
  setRepetitions g 1
  let
    loop2 i1 = do
      if i1 >= (0 :: Int) then do
        t16 <- sameCode (historyOf g) i1 now
        if t16 then do
          t17 <- getRepetitions g
          setRepetitions g (t17 + 1)
          loop2 (i1 - 8)
        else loop2 (i1 - 8)
      else pure ()
  loop2 (now - 2 * WORDS)
  t18 <- getHalfmove p
  tests <- if t18 == 0 then pure TEST_BOTH else do { t19 <- getPassantBefore g; t21 <- if t19 then pure True else do { t20 <- getCheckBefore g; pure t20 }; pure (if t21 then TEST_LOCK else 0) }
  t23 <- getEnPassant p
  judge g (if t23 /= NO_SQUARE then 0 else tests)
  pure True

-- May the player to move claim a draw (the 50-move rule or threefold repetition)?
mayClaim :: Ptr GameMemory -> IO Bool
mayClaim g = do
  t1 <- getResult g
  if t1 == ONGOING then do { t2 <- getHalfmove (gamePositionOf g); t4 <- if t2 >= 100 then pure True else do { t3 <- getRepetitions g; pure (t3 >= 3) }; pure t4 } else pure False

-- The result if the flag of White (white = true) or Black falls now, or that side resigns.
verdictOf :: Ptr GameMemory -> Bool -> Bool -> IO Int
verdictOf g white resigns = do
  t1 <- getResult g
  if t1 /= ONGOING then getResult g else do
  t5 <- if white then do { t3 <- getBlackDownAt g; pure t3 } else do { t4 <- getWhiteDownAt g; pure t4 }
  if t5 >= 0 then pure (if resigns then DRAW_ON_RESIGNATION else DRAW_ON_TIME) else do
  if white then pure (if resigns then BLACK_BY_RESIGNATION else BLACK_ON_TIME) else do
  pure (if resigns then WHITE_BY_RESIGNATION else WHITE_ON_TIME)

-- ==== 15. The interface ====

-- | A position. Reading a FEN makes one; it does not change after that.
newtype Position = Position (ForeignPtr PositionMemory)

-- | Reads a FEN, or says why not: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures" or
-- "checks" (the last five only when strict).
readFen :: Bool -> String -> IO (Either String Position)
readFen strict fen = do
  memory <- mallocForeignPtrBytes sizePosition
  let size = length fen
  why <- withForeignPtr memory (\p -> allocaBytes (size + 1) (\text -> do
    fillBytes p 0 sizePosition
    pokeArray text (map (\c -> if c < '\128' then fromIntegral (fromEnum c) else 1) fen)
    readFenBytes p text size strict))
  pure (if why == READ then Right (Position memory) else Left (fenErrors !! why))

-- | The squares (a1 = 0) of the rooks that may still castle: White's on the king's side, on the queen's side, Black's the same.
castlingRooks :: Position -> IO [Maybe Int]
castlingRooks (Position memory) = withForeignPtr memory (\p -> do
  castling <- getCastling p
  mapM (\i -> do { sq <- getByte (castlingRookOf p) i; pure (if testBit castling i then Just sq else Nothing) }) [0 .. 3])

-- | The en passant square, while a legal capture onto it exists.
enPassantSquare :: Position -> IO (Maybe Int)
enPassantSquare (Position memory) = withForeignPtr memory (\p -> do { sq <- getEnPassant p; pure (if sq == NO_SQUARE then Nothing else Just sq) })

-- | Plies since the last capture or pawn move.
halfmoveClock :: Position -> IO Int
halfmoveClock (Position memory) = withForeignPtr memory getHalfmove

-- | The legal moves: from .|. to << 6 .|. flags << 12.
legalMoves :: Position -> IO [Int]
legalMoves (Position memory) = withForeignPtr memory (\p -> allocaArray MAX_MOVES (\out -> do { n <- movesInto p out; peekArray n out }))

-- | The number of lines of this many legal moves.
perft :: Position -> Int -> IO Word64
perft (Position memory) depth = withForeignPtr memory (`linesFrom` depth)

-- | The memory of the searches: one for each thread, for any number of questions.
newtype Search = Search (ForeignPtr SearchMemory)
newSearch :: IO Search
newSearch = do
  s <- callocBytes sizeSearch
  setStart (seenOf s)
  setStart (drawnOf s)
  setStart (ruleSeenOf s)
  setStart (ruleDeadOf s)
  memory <- FC.newForeignPtr s (do
    getSlots (seenOf s) >>= free
    getSpare (seenOf s) >>= free
    getSlots (drawnOf s) >>= free
    getSpare (drawnOf s) >>= free
    getSlots (ruleSeenOf s) >>= free
    getSpare (ruleSeenOf s) >>= free
    getSlots (ruleDeadOf s) >>= free
    getSpare (ruleDeadOf s) >>= free
    mapM_ (\i -> freeRegion (regionsOf (clockOf s) i)) [0, 1]
    free s)
  pure (Search memory)

freeRegion :: Ptr RegionMemory -> IO ()
freeRegion r = do
  getMade r >>= free
  getReach r >>= free
  getHits r >>= free
  getAttack r >>= free
  getRegionMoves r >>= free
  getSlot r >>= free
  getFlight r >>= free
  getNet r >>= free
  getWhole r >>= free
  getFrontAt r >>= free
  getFronts r >>= free
  getPlaces r >>= free
  getPlaceSlots r >>= free
  getGapAt r >>= free
  getGaps r >>= free

-- | Can White (True) or Black never be mated from here, whatever legal moves are played? With a move rule
-- (150 plies: the 75-move rule; 0: none) only mates before it count.
cannotBeMated :: Search -> Position -> Bool -> Int -> IO Proof
cannotBeMated (Search memory) (Position from) white moveRule =
  withForeignPtr memory (\s -> withForeignPtr from (\p -> prove s p white moveRule))

-- | A game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule and at threefold
-- repetition when asked to; and at a dead position.
data Game = Game (ForeignPtr GameMemory) Search
newGame :: Position -> Bool -> Bool -> IO Game
newGame (Position from) fiftyMoves threefold = do
  memory <- mallocForeignPtrBytes sizeGame
  search <- newSearch
  let g = Game memory search
  inGame g (\p -> withForeignPtr from (\start -> gameOpen p start fiftyMoves threefold))
  pure g

-- With the game's memory, which knows where the search's is.
inGame :: Game -> (Ptr GameMemory -> IO a) -> IO a
inGame (Game memory (Search search)) f = withForeignPtr memory (\g -> withForeignPtr search (\s -> do { setSearch g s; f g }))

-- | Plays a move: from, to, and the kind promoted to or 0. False when it is not legal or the game is over.
play :: Game -> Int -> Int -> Int -> IO Bool
play game from to kind = inGame game (\g -> playMove g from to kind)

-- | May the side to move claim a draw?
canClaim :: Game -> IO Bool
canClaim game = inGame game mayClaim

-- | The result, ONGOING until the game ends; its name is in resultNames.
result :: Game -> IO Int
result game = inGame game getResult

-- | How many times the position has occurred.
repetitions :: Game -> IO Int
repetitions game = inGame game getRepetitions

-- | The ply at which White (True) or Black was proven unable to mate, or -1.
downAt :: Game -> Bool -> IO Int
downAt game white = inGame game (if white then getWhiteDownAt else getBlackDownAt)

-- | The position now, a copy.
position :: Game -> IO Position
position game = do
  memory <- mallocForeignPtrBytes sizePosition
  inGame game (\g -> withForeignPtr memory (\p -> copyPosition p (gamePositionOf g)))
  pure (Position memory)

-- | The result when the flag of White (True) or Black falls, or when that side resigns.
verdict :: Game -> Bool -> Bool -> IO Int
verdict game white resigns = inGame game (\g -> verdictOf g white resigns)
