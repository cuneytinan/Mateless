{-# LANGUAGE NondecreasingIndentation, PatternSynonyms, Strict #-}
{-# OPTIONS_GHC -O2 -msse4.2 #-}
-- | Mateless's arbiter: can this side still be mated? On GHC's own libraries only (base and array); see ../README.md.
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

takeCensus :: Ptr Word64 -> Census -> IO Census
takeCensus b c = do
  t1 <- get64 b (WHITE .|. PAWN)
  t2 <- get64 b (BLACK .|. PAWN)
  t3 <- get64 b (WHITE .|. KING)
  t4 <- get64 b (BLACK .|. KING)
  t5 <- get64 b (WHITE .|. BISHOP)
  t6 <- get64 b (BLACK .|. BISHOP)
  let c1 = c { censusWp = t1, censusBp = t2, censusWk = t3, censusBk = t4, censusWb = t5, censusBb = t6 }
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

-- The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
lockBoard :: Ptr Word64 -> Int -> IO Int
lockBoard b ask = do
  t1 <- get64 b (WHITE .|. KNIGHT)
  t2 <- get64 b (WHITE .|. ROOK)
  t3 <- get64 b (WHITE .|. QUEEN)
  t4 <- get64 b (BLACK .|. KNIGHT)
  t5 <- get64 b (BLACK .|. ROOK)
  t6 <- get64 b (BLACK .|. QUEEN)
  let pieces = t1 .|. t2 .|. t3 .|. t4 .|. t5 .|. t6
  if pieces /= 0 then pure 0 else do
  let c = noCensus
  c1 <- takeCensus b c
  pure (lockCensus c1 ask)

lockTest :: Ptr PositionMemory -> Int -> IO Int
lockTest p ask = do
  t1 <- getEnPassant p
  if t1 /= NO_SQUARE then pure 0 else do { t2 <- lockBoard (bbOf p) ask; pure t2 }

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

-- ==== 11. The searches ====

-- The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
-- to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
-- met before, and where the static tests prove the side.
pattern DOMINO_PLIES, DOMINO_MOVES :: Int
pattern DOMINO_PLIES = 3
pattern DOMINO_MOVES = 10

-- What a proof rests on, or why there is none.
pattern MATERIAL, LOCK, DOMINO, RULES, MATE, HORIZON, BUDGET, NOTHING :: Int
pattern MATERIAL = 0
pattern LOCK = 1
pattern DOMINO = 2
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
getMoves :: Ptr SearchMemory -> IO Int   -- the moves played for the last answer
getMoves p = peekByteOff p 448
setMoves :: Ptr SearchMemory -> Int -> IO ()
setMoves p = pokeByteOff p 448
sizeSearch :: Int
sizeSearch = 456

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
  t2 <- setPut (seenOf s) (codeOf s) 0 0
  if t2 >= 0 then do
    pure True   -- met before: looked at there
  else do
  t5 <- if tests /= 0 then do { t3 <- getFlagged s; t4 <- staticTests p (askBit t3) tests; pure (t4 /= 0) } else pure False
  if t5 then pure True else do
  if depth == 0 then do
    stands <- standing p
    if stands == PLAYING then fails s HORIZON else do
    t10 <- if stands == MATED then do { t8 <- getSide p; t9 <- getFlagged s; pure (t8 == t9) } else pure False
    if t10 then do { t11 <- fails s MATE; pure t11 } else pure True
  else do
  c <- look p
  checked <- if contextChecks c > 0 then do { t13 <- pawnCheck p; pure t13 } else pure False
  t15 <- getSide p
  t16 <- men p t15
  t17 <- stuckPawns p
  let own = t16 .&. complement t17
  let
    next1 any_ = do
      t20 <- if not any_ then do { t18 <- getSide p; t19 <- getFlagged s; pure (t18 == t19) } else pure False
      if t20 && contextChecks c > 0 then do { t21 <- fails s MATE; pure t21 } else pure True
    loop1 any1 own1 = do
      if own1 /= 0 then do
        let from = lsb own1
        t23 <- getByte (boardOf p) from
        let kind = t23 .&. 7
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
                    t27 <- getBudget s
                    if t27 <= 0 then fails s BUDGET else do
                    t29 <- getBudget s
                    setBudget s (t29 - 1)
                    undo <- make p (from .|. (to `unsafeShiftL` 6) .|. (flags `unsafeShiftL` 12)) (at promotions i)
                    t31 <- getEnPassant p
                    ok <- domino s (depth - 1) (if t31 == NO_SQUARE then next else 0)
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
  t1 <- getMoves s
  let a1 = a { proofProven = proven, proofReason = reason, proofMoves = t1 }
  pure a1

-- Can White (white = true) or Black never be mated from p, whatever legal moves are played?
prove :: Ptr SearchMemory -> Ptr PositionMemory -> Bool -> IO Proof
prove s p white = do
  let flagged = if white then WHITE else BLACK
  setMoves s 0
  t1 <- materialTest p flagged
  if t1 then answer s True MATERIAL else do
  t3 <- lockTest p (askBit flagged)
  if t3 /= 0 then answer s True LOCK else do
  copyPosition (searchPositionOf s) p
  proven <- run s flagged DOMINO_PLIES DOMINO_MOVES
  t7 <- getBudget s
  setMoves s (DOMINO_MOVES - t7)
  if proven then answer s True DOMINO else do
  t9 <- getFailure s
  answer s False t9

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
  proven2 <- if (ask .&. complement proven) /= 0 then do
      let open_ = ask .&. complement proven
      t6 <- runBoth s p open_ DOMINO_PLIES DOMINO_MOVES
      let proven1 = proven .|. t6
      pure proven1
    else pure proven
  when ((proven2 .&. ASK_BLACK) /= 0) $ do
    t7 <- getPly g
    setWhiteDownAt g t7
  if (proven2 .&. ASK_WHITE) /= 0 then do
    t8 <- getPly g
    setBlackDownAt g t8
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
  memory <- FC.newForeignPtr s (do
    getSlots (seenOf s) >>= free
    getSpare (seenOf s) >>= free
    free s)
  pure (Search memory)

-- | Can White (True) or Black never be mated from here, whatever legal moves are played?
cannotBeMated :: Search -> Position -> Bool -> IO Proof
cannotBeMated (Search memory) (Position from) white =
  withForeignPtr memory (\s -> withForeignPtr from (\p -> prove s p white))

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
