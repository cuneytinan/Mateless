{ Mateless's lock detector, full version: which side can never be mated, whatever legal moves are played, because the
  pawns, kings and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit
  integer, bit 0 = a1, bit 1 = b1, ..., bit 63 = h8. }
unit Lock;

{$mode objfpc}{$H+}{$R-}{$Q-}{$inline on}
{$WARN 5036 OFF}{$WARN 5059 OFF}{$WARN 5060 OFF}{ records filled by a call }

interface

type
  { What the lock detector reads from a position: sets of squares. }
  TPieces = record
    WhitePawns: QWord;
    BlackPawns: QWord;
    WhiteKing: QWord;
    BlackKing: QWord;
    WhiteBishops: QWord;
    BlackBishops: QWord;
    WhiteKnights: QWord;
    BlackKnights: QWord;
    WhiteRooks: QWord;
    BlackRooks: QWord;
    WhiteQueens: QWord;
    BlackQueens: QWord;
    WhiteToMove: Boolean;
    EnPassant: Boolean;  { the side to move can capture en passant }
    WhiteCastles: Boolean;  { White has a castling right (its king and that rook in place) }
    BlackCastles: Boolean;
  end;

{ The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. }
function FromFen(const fen: string): TPieces;

{ Can White (white = true) or Black never be mated, by the lock detector? }
function CannotBeMated(constref p: TPieces; white: Boolean): Boolean;

{ Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). }
function NeverMated(constref p: TPieces): Integer;

{ Its two halves, for a program that asks them at different times: the lock, and the last rule, the
  stalemated flagged side. }
function Locked(constref p: TPieces; white: Boolean): Boolean;

function StalematedFlagged(constref p: TPieces; white: Boolean): Boolean;

implementation

const
{ A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square. }
  cBlack = 0;
  cWhite = 8;
  cPawn = 1;
  cKing = 2;
  cQueen = 3;
  cKnight = 4;
  cRook = 5;
  cBishop = 6;
  cNoSquare = -1;
{ The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  these bits. }
  cAskWhite = 1;
  cAskBlack = 2;
  cAskBoth = 3;
{ Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  them: the reachable positions fall into three families by what the pair has done: A, neither has
  moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  one does. With k pairs there are 3^k families, each started from the ones a step before it. }
  cMaxPairs = 3;

type

  TCensus = record
    Wp: QWord;
    Bp: QWord;
    Wk: QWord;
    Bk: QWord;
    Wb: QWord;
    Bb: QWord;
    WTwin: QWord;
    BTwin: QWord;
    Side: Integer;
  end;

  TReach = record
    WCone: QWord;
    BCone: QWord;
    WKing: QWord;
    BKing: QWord;
    WBish: QWord;
    BBish: QWord;
    Boxed: QWord;
  end;

  { A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
    squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns. }
  TFamily = record
    Wp: QWord;
    Bp: QWord;
    Wall: QWord;
    WKing: QWord;
    BKing: QWord;
    WTake: QWord;
    BTake: QWord;
    WBish: QWord;
    BBish: QWord;
    WCone: QWord;
    BCone: QWord;
    WFixed: QWord;
    BFixed: QWord;
  end;

  { Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
    another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
    it only stands in the way. }
  TBoxes = record
    Wx: QWord;
    Bx: QWord;
    WSteps: QWord;
    BSteps: QWord;
    WkHolds: Boolean;
    BkHolds: Boolean;
  end;

{ ==== 3. Bitboards ==== }

const
  cAll = QWord($FFFFFFFFFFFFFFFF);
const
  cFileA = QWord($0101010101010101);
const
  cFileH = QWord($8080808080808080);
const
  cFileAb = QWord($0303030303030303);
const
  cFileGh = QWord($C0C0C0C0C0C0C0C0);
const
  cRank1 = QWord($00000000000000FF);
const
  cRank3 = QWord($0000000000FF0000);
const
  cRank6 = QWord($0000FF0000000000);
const
  cRank8 = QWord($FF00000000000000);
const  { a1 is dark }
  cDarkSquares = QWord($AA55AA55AA55AA55);
function Bit(sq: Integer): QWord; inline;
begin
  Exit(QWord(1) shl sq);
end;

function Several(w: QWord): Boolean; inline;
begin
  Exit((w and (w - 1)) <> 0);
end;

function Sideways(w: QWord): QWord; inline;
begin
  Exit(((w shl 1) and (not cFileA)) or ((w shr 1) and (not cFileH)));
end;

function Sideways2(w: QWord): QWord; inline;
begin
  Exit(((w shl 2) and (not cFileAb)) or ((w shr 2) and (not cFileGh)));
end;

function North(w: QWord): QWord; inline;
begin
  Exit(w shl 8);
end;

function South(w: QWord): QWord; inline;
begin
  Exit(w shr 8);
end;

function Zone(w: QWord): QWord; inline;
var
  v: QWord;
begin
  v := w or (w shl 8) or (w shr 8);
  Exit(v or Sideways(v));
end;

function Diagonal(w: QWord): QWord; inline;
begin
  Exit(Sideways((w shl 8) or (w shr 8)));
end;

function PawnHits(p: QWord; white: Boolean): QWord; inline;
begin
  if white then
  begin
    Exit(Sideways(p shl 8));
  end;
  Exit(Sideways(p shr 8));
end;

function Ahead(p: QWord; white: Boolean): QWord; inline;
begin
  if white then
  begin
    Exit(p shl 8);
  end;
  Exit(p shr 8);
end;

const
  gKnightFrom: array[0..63] of QWord = (
    QWord($0000000000020400), QWord($0000000000050800), QWord($00000000000A1100), QWord($0000000000142200),
    QWord($0000000000284400), QWord($0000000000508800), QWord($0000000000A01000), QWord($0000000000402000),
    QWord($0000000002040004), QWord($0000000005080008), QWord($000000000A110011), QWord($0000000014220022),
    QWord($0000000028440044), QWord($0000000050880088), QWord($00000000A0100010), QWord($0000000040200020),
    QWord($0000000204000402), QWord($0000000508000805), QWord($0000000A1100110A), QWord($0000001422002214),
    QWord($0000002844004428), QWord($0000005088008850), QWord($000000A0100010A0), QWord($0000004020002040),
    QWord($0000020400040200), QWord($0000050800080500), QWord($00000A1100110A00), QWord($0000142200221400),
    QWord($0000284400442800), QWord($0000508800885000), QWord($0000A0100010A000), QWord($0000402000204000),
    QWord($0002040004020000), QWord($0005080008050000), QWord($000A1100110A0000), QWord($0014220022140000),
    QWord($0028440044280000), QWord($0050880088500000), QWord($00A0100010A00000), QWord($0040200020400000),
    QWord($0204000402000000), QWord($0508000805000000), QWord($0A1100110A000000), QWord($1422002214000000),
    QWord($2844004428000000), QWord($5088008850000000), QWord($A0100010A0000000), QWord($4020002040000000),
    QWord($0400040200000000), QWord($0800080500000000), QWord($1100110A00000000), QWord($2200221400000000),
    QWord($4400442800000000), QWord($8800885000000000), QWord($100010A000000000), QWord($2000204000000000),
    QWord($0004020000000000), QWord($0008050000000000), QWord($00110A0000000000), QWord($0022140000000000),
    QWord($0044280000000000), QWord($0088500000000000), QWord($0010A00000000000), QWord($0020400000000000)
  );
const
  gKingFrom: array[0..63] of QWord = (
    QWord($0000000000000302), QWord($0000000000000705), QWord($0000000000000E0A), QWord($0000000000001C14),
    QWord($0000000000003828), QWord($0000000000007050), QWord($000000000000E0A0), QWord($000000000000C040),
    QWord($0000000000030203), QWord($0000000000070507), QWord($00000000000E0A0E), QWord($00000000001C141C),
    QWord($0000000000382838), QWord($0000000000705070), QWord($0000000000E0A0E0), QWord($0000000000C040C0),
    QWord($0000000003020300), QWord($0000000007050700), QWord($000000000E0A0E00), QWord($000000001C141C00),
    QWord($0000000038283800), QWord($0000000070507000), QWord($00000000E0A0E000), QWord($00000000C040C000),
    QWord($0000000302030000), QWord($0000000705070000), QWord($0000000E0A0E0000), QWord($0000001C141C0000),
    QWord($0000003828380000), QWord($0000007050700000), QWord($000000E0A0E00000), QWord($000000C040C00000),
    QWord($0000030203000000), QWord($0000070507000000), QWord($00000E0A0E000000), QWord($00001C141C000000),
    QWord($0000382838000000), QWord($0000705070000000), QWord($0000E0A0E0000000), QWord($0000C040C0000000),
    QWord($0003020300000000), QWord($0007050700000000), QWord($000E0A0E00000000), QWord($001C141C00000000),
    QWord($0038283800000000), QWord($0070507000000000), QWord($00E0A0E000000000), QWord($00C040C000000000),
    QWord($0302030000000000), QWord($0705070000000000), QWord($0E0A0E0000000000), QWord($1C141C0000000000),
    QWord($3828380000000000), QWord($7050700000000000), QWord($E0A0E00000000000), QWord($C040C00000000000),
    QWord($0203000000000000), QWord($0507000000000000), QWord($0A0E000000000000), QWord($141C000000000000),
    QWord($2838000000000000), QWord($5070000000000000), QWord($A0E0000000000000), QWord($40C0000000000000)
  );
function BishopsSee(source: QWord; occ: QWord): QWord;
var
  open, seen, ne, nw, se, sw: QWord;
begin
  open := not occ;
  seen := 0;
  ne := source;
  nw := source;
  se := source;
  sw := source;
  while (ne or nw or se or sw) <> 0 do
  begin
    ne := (ne shl 9) and (not cFileA);
    nw := (nw shl 7) and (not cFileH);
    se := (se shr 7) and (not cFileA);
    sw := (sw shr 9) and (not cFileH);
    seen := seen or ne or nw or se or sw;
    ne := ne and open;
    nw := nw and open;
    se := se and open;
    sw := sw and open;
  end;
  Exit(seen);
end;

function RooksSee(source: QWord; occ: QWord): QWord;
var
  open, seen, n, s, e, w: QWord;
begin
  open := not occ;
  seen := 0;
  n := source;
  s := source;
  e := source;
  w := source;
  while (n or s or e or w) <> 0 do
  begin
    n := n shl 8;
    s := s shr 8;
    e := (e shl 1) and (not cFileA);
    w := (w shr 1) and (not cFileH);
    seen := seen or n or s or e or w;
    n := n and open;
    s := s and open;
    e := e and open;
    w := w and open;
  end;
  Exit(seen);
end;

function BishopFrom(sq: Integer; occ: QWord): QWord;
begin
  Exit(BishopsSee(Bit(sq), occ));
end;

function RookFrom(sq: Integer; occ: QWord): QWord;
begin
  Exit(RooksSee(Bit(sq), occ));
end;

function SlidersOn(sq: Integer; occ: QWord; bishops: QWord; rooks: QWord): QWord;
var
  seen: QWord;
begin
  seen := 0;
  if bishops <> 0 then
  begin
    seen := BishopFrom(sq, occ) and bishops;
  end;
  if rooks <> 0 then
  begin
    seen := seen or (RookFrom(sq, occ) and rooks);
  end;
  Exit(seen);
end;

function SnipersOn(sq: Integer; bishops: QWord; rooks: QWord): QWord;
begin
  Exit(SlidersOn(sq, 0, bishops, rooks));
end;

function SquaresBetween(a: Integer; b: Integer): QWord;
var
  slant: QWord;
begin
  slant := BishopFrom(a, Bit(b));
  if (slant and Bit(b)) <> 0 then
  begin
    Exit(slant and BishopFrom(b, Bit(a)));
  end;
  Exit(RookFrom(a, Bit(b)) and RookFrom(b, Bit(a)));
end;

function LineThrough(a: Integer; b: Integer): QWord;
var
  slant, t1: QWord;
begin
  slant := BishopFrom(a, 0);
  if (slant and Bit(b)) <> 0 then
  begin
    t1 := slant and BishopFrom(b, 0);
  end
  else
  begin
    t1 := RookFrom(a, 0) and RookFrom(b, 0);
  end;
  Exit(t1 or Bit(a) or Bit(b));
end;

{ ==== 4. Attacks ==== }

function AttacksOf(bb: PQWord; by: Integer; occ: QWord): QWord;
var
  a, n, one, two, r, b: QWord;
begin
  a := PawnHits(bb[by or cPawn], by = cWhite) or gKingFrom[Integer(BsfQWord(bb[by or cKing]))];
  n := bb[by or cKnight];
  if n <> 0 then
  begin
    one := Sideways(n);
    two := Sideways2(n);
    a := a or (one shl 16) or (one shr 16) or (two shl 8) or (two shr 8);
  end;
  r := bb[by or cRook] or bb[by or cQueen];
  b := bb[by or cBishop] or bb[by or cQueen];
  if r <> 0 then
  begin
    a := a or RooksSee(r, occ);
  end;
  if b <> 0 then
  begin
    a := a or BishopsSee(b, occ);
  end;
  Exit(a);
end;

{ ==== 5. The static tests: the sides that can never be mated ==== }

function AskBit(colour: Integer): Integer; inline;
begin
  if colour = cWhite then
  begin
    Exit(cAskWhite);
  end;
  Exit(cAskBlack);
end;

function FillNorth(g: QWord; p: QWord): QWord; inline;
var
  a, q, b, r: QWord;
begin
  a := g or (p and (g shl 8));
  q := p and (p shl 8);
  b := a or (q and (a shl 16));
  r := q and (q shl 16);
  Exit(b or (r and (b shl 32)));
end;

function FillSouth(g: QWord; p: QWord): QWord; inline;
var
  a, q, b, r: QWord;
begin
  a := g or (p and (g shr 8));
  q := p and (p shr 8);
  b := a or (q and (a shr 16));
  r := q and (q shr 16);
  Exit(b or (r and (b shr 32)));
end;

function FillKing(k: QWord; m: QWord): QWord; inline;
var
  notA, notH, last, w, v: QWord;
begin
  notA := m and (not cFileA);
  notH := m and (not cFileH);
  last := 0;
  w := k;
  while w <> last do
  begin
    v := w or (w shl 8) or (w shr 8);
    last := w;
    w := w or (v and m) or ((v shl 1) and notA) or ((v shr 1) and notH);
  end;
  Exit(w);
end;

function FillBishops(b: QWord; m: QWord): QWord; inline;
var
  notA, notH, last, w, v: QWord;
begin
  notA := m and (not cFileA);
  notH := m and (not cFileH);
  last := 0;
  w := b;
  while w <> last do
  begin
    v := (w shl 8) or (w shr 8);
    last := w;
    w := w or ((v shl 1) and notA) or ((v shr 1) and notH);
  end;
  Exit(w);
end;

function TakesSouth(t: QWord; wall: QWord): QWord; inline;
begin
  Exit(t or South(FillSouth(t and (not wall), not wall)));
end;

function TakesNorth(t: QWord; wall: QWord): QWord; inline;
begin
  Exit(t or North(FillNorth(t and (not wall), not wall)));
end;

function TwinSquares(b: QWord): QWord; inline;
var
  dark, light, t2, t3: QWord;
begin
  dark := b and cDarkSquares;
  light := b and (not cDarkSquares);
  if Several(dark) then
  begin
    t2 := not cDarkSquares;
  end
  else
  begin
    t2 := 0;
  end;
  if Several(light) then
  begin
    t3 := cDarkSquares;
  end
  else
  begin
    t3 := 0;
  end;
  Exit(t2 or t3);
end;

procedure TakeCensus(b: PQWord; side: Integer; var c: TCensus); inline;
begin
  c.Side := side;
  c.Wp := b[cWhite or cPawn];
  c.Bp := b[cBlack or cPawn];
  c.Wk := b[cWhite or cKing];
  c.Bk := b[cBlack or cKing];
  c.Wb := b[cWhite or cBishop];
  c.Bb := b[cBlack or cBishop];
  c.WTwin := TwinSquares(c.Wb);
  c.BTwin := TwinSquares(c.Bb);
end;

function NetCatches(hits: QWord; king: QWord; bishops: QWord; cone: QWord; mater: QWord; boxed: QWord; twins: QWord): Boolean; inline;
var
  free, spare, two: QWord;
begin
  free := not (cone or boxed or Zone(mater) or hits);
  spare := free and (not bishops);
  two := (North(free) or South(free)) and Sideways(free) and (not twins);
  Exit((hits and king and (not (Sideways(spare) or North(spare) or South(spare) or two))) <> 0);
end;

function NetLeaksTo(constref c: TCensus; constref s: TReach; ask: Integer): Integer; inline;
var
  leaks: Integer;
  hits: QWord;
begin
  leaks := 0;
  if (ask and cAskWhite) <> 0 then
  begin
    hits := Diagonal(s.BBish) or Sideways(South(s.BCone));
    if NetCatches(hits, s.WKing, s.WBish, s.WCone, s.BKing, s.Boxed, c.WTwin) then
    begin
      leaks := leaks or cAskWhite;
    end;
  end;
  if (ask and cAskBlack) <> 0 then
  begin
    hits := Diagonal(s.WBish) or Sideways(North(s.WCone));
    if NetCatches(hits, s.BKing, s.BBish, s.BCone, s.WKing, s.Boxed, c.BTwin) then
    begin
      leaks := leaks or cAskBlack;
    end;
  end;
  Exit(leaks);
end;

function PawnsBreak(wCone: QWord; bCone: QWord): Boolean; inline;
begin
  Exit(((wCone and cRank8) or (bCone and cRank1) or (North(Sideways(wCone)) and bCone)) <> 0);
end;

function DiagonalMeets(source: Integer; block: QWord; squares: QWord): Boolean;
begin
  Exit((BishopFrom(source, block) and squares) <> 0);
end;

function StalemateGuard(taken: QWord; reach: QWord; shut: QWord; enemyKing: QWord; enemyBishops: Boolean; block: QWord): QWord;
var
  guard, pawn, near2, source, kings, closed: QWord;
  sq, k: Integer;
  held: Boolean;
begin
  guard := 0;
  while taken <> 0 do
  begin
    sq := Integer(BsfQWord(taken));
    pawn := Bit(sq);
    near2 := gKingFrom[sq];
    source := near2 and enemyKing;
    kings := reach and (not (near2 or pawn));
    closed := shut or near2 or pawn;
    held := True;
    taken := taken and (taken - 1);
    while (kings <> 0) and held do
    begin
      k := Integer(BsfQWord(kings));
      kings := kings and (kings - 1);
      if (gKingFrom[k] and (not closed)) <> 0 then
      begin
        held := False;
      end
      else if enemyBishops and DiagonalMeets(k, block or pawn, source) then
      begin
        held := False;
      end;
    end;
    if held then
    begin
      guard := guard or pawn;
    end;
  end;
  Exit(guard);
end;

function CheckSeed(constref c: TCensus): QWord; inline;
var
  white: Boolean;
  king, enemy, own, pawns, checking, steps: QWord;
begin
  white := c.Side = cWhite;
  if white then
  begin
    king := c.Wk;
  end
  else
  begin
    king := c.Bk;
  end;
  if white then
  begin
    enemy := c.Bk;
  end
  else
  begin
    enemy := c.Wk;
  end;
  if white then
  begin
    own := c.Wp;
  end
  else
  begin
    own := c.Bp;
  end;
  if white then
  begin
    pawns := c.Bp;
  end
  else
  begin
    pawns := c.Wp;
  end;
  if (c.Wb or c.Bb) <> 0 then
  begin
    Exit(king);
  end;
  checking := PawnHits(king, white) and pawns;
  if checking = 0 then
  begin
    Exit(king);
  end;
  steps := gKingFrom[Integer(BsfQWord(king))] and (not own) and (not PawnHits(pawns, not white)) and (not gKingFrom[Integer(BsfQWord(enemy))]);
  if (steps = 0) or ((PawnHits(checking, not white) and own) <> 0) then
  begin
    Exit(king);
  end;
  Exit(steps);
end;

function LockLevel(constref c: TCensus; frozen: QWord; var into: TReach): Boolean;
var
  wp, bp, wk, bk, nearWhite, nearBlack, wSeed, bSeed, wFixed, bFixed, wKing, bKing, wTake, bTake, wWall, bWall, wGuard,
    bGuard, wWallBefore, bWallBefore, wf, bf, bHits, wHits, w, b, wOpen, bOpen, bt, wt, block, wTaken, bTaken, wg, bg,
    wCone, bCone, wBish, bBish, open: QWord;
  whiteFrozen, blackFrozen, changed: Boolean;
begin
  wp := c.Wp;
  bp := c.Bp;
  wk := c.Wk;
  bk := c.Bk;
  whiteFrozen := frozen = wk;
  blackFrozen := frozen = bk;
  if PawnsBreak(FillNorth(wp, not ((bp and (not wk)) or frozen)), FillSouth(bp, not ((wp and (not bk)) or frozen))) then
  begin
    Exit(False);
  end;
  if whiteFrozen then
  begin
    nearWhite := Zone(wk);
  end
  else
  begin
    nearWhite := 0;
  end;
  if blackFrozen then
  begin
    nearBlack := Zone(bk);
  end
  else
  begin
    nearBlack := 0;
  end;
  if (frozen = 0) and (c.Side = cWhite) then
  begin
    wSeed := CheckSeed(c);
  end
  else
  begin
    wSeed := wk;
  end;
  if (frozen = 0) and (c.Side = cBlack) then
  begin
    bSeed := CheckSeed(c);
  end
  else
  begin
    bSeed := bk;
  end;
  wFixed := wp;
  bFixed := bp;
  wKing := wSeed;
  bKing := bSeed;
  wTake := wSeed;
  bTake := bSeed;
  wWall := cAll;
  bWall := cAll;
  wGuard := cAll;
  bGuard := cAll;
  changed := True;
  while changed do
  begin
    wWallBefore := wWall;
    bWallBefore := bWall;
    wWall := (wp and (not (bTake and (not wGuard)))) or frozen;
    bWall := (bp and (not (wTake and (not bGuard)))) or frozen;
    wf := wFixed and wWall and South(bWall or wFixed);
    bf := bFixed and bWall and North(wWall or bFixed);
    if (wWall = wWallBefore) and (bWall = bWallBefore) and (wf = wFixed) and (bf = bFixed) then
    begin
      Break;
    end;
    bHits := Sideways(South(bf));
    wHits := Sideways(North(wf));
    w := wKing;
    b := bKing;
    wOpen := not (wf or bHits or nearBlack);
    bOpen := not (bf or wHits or nearWhite);
    w := FillKing(w, wOpen);
    b := FillKing(b, bOpen);
    if (whiteFrozen and (w <> wk)) or (blackFrozen and (b <> bk)) then
    begin
      Exit(False);  { the frozen king can move }
    end;
    bt := TakesSouth(bTake or b, bWall);
    wt := TakesNorth(wTake or w, wWall);
    block := wf or bf;
    wTaken := wp and bt and wf;
    bTaken := bp and wt and bf;
    wg := 0;
    bg := 0;
    if (c.Wb = 0) and (wTaken <> 0) and (wp = wf) then
    begin
      wg := StalemateGuard(wTaken, w, wf or bHits, b, c.Bb <> 0, block);
    end;
    if (c.Bb = 0) and (bTaken <> 0) and (bp = bf) then
    begin
      bg := StalemateGuard(bTaken, b, bf or wHits, w, c.Wb <> 0, block);
    end;
    changed := (wg <> wGuard) or (bg <> bGuard) or (wf <> wFixed) or (bf <> bFixed) or (w <> wKing) or (b <> bKing) or (bt <> bTake) or (wt <> wTake);
    wFixed := wf;
    bFixed := bf;
    wKing := w;
    bKing := b;
    wTake := wt;
    bTake := bt;
    wGuard := wg;
    bGuard := bg;
  end;
  if (wGuard or bGuard) <> 0 then  { a king that takes a guarded pawn ends the game: its reach stops there }
  begin
    wOpen := not (wFixed or Sideways(South(bFixed)) or nearBlack or (bp and bGuard));
    bOpen := not (bFixed or Sideways(North(wFixed)) or nearWhite or (wp and wGuard));
    wKing := wSeed;
    bKing := bSeed;
    wKing := FillKing(wKing, wOpen);
    bKing := FillKing(bKing, bOpen);
  end;
  wCone := FillNorth(wp, not bWall);
  bCone := FillSouth(bp, not wWall);
  wBish := c.Wb;
  bBish := c.Bb;
  if PawnsBreak(wCone, bCone) then
  begin
    Exit(False);
  end;
  if (wBish or bBish) <> 0 then
  begin
    open := not (wFixed or bFixed);
    wBish := FillBishops(wBish, open);
    bBish := FillBishops(bBish, open);
    if ((Diagonal(wBish) and bCone) or (Diagonal(bBish) and wCone)) <> 0 then
    begin
      Exit(False);  { a bishop meets a pawn's path }
    end;
  end;
  into.WCone := wCone;
  into.BCone := bCone;
  into.WKing := wKing;
  into.BKing := bKing;
  into.WBish := wBish;
  into.BBish := bBish;
  into.Boxed := 0;
  Exit(True);
end;

function FamilyLevel(constref c: TCensus; var g: TFamily; frozen: QWord): Boolean;
var
  wp, bp, wk, bk, wall, nearWhite, nearBlack, wFixed, bFixed, wKing, bKing, wTake, bTake, wWall, bWall, wWallBefore,
    bWallBefore, wf, bf, w, b, wOpen, bOpen, bt, wt, wCone, bCone, wBish, bBish, open: QWord;
  whiteFrozen, blackFrozen, changed: Boolean;
begin
  wp := g.Wp;
  bp := g.Bp;
  wk := c.Wk;
  bk := c.Bk;
  wall := g.Wall or frozen;
  whiteFrozen := frozen = wk;
  blackFrozen := frozen = bk;
  if whiteFrozen then
  begin
    nearWhite := Zone(wk);
  end
  else
  begin
    nearWhite := 0;
  end;
  if blackFrozen then
  begin
    nearBlack := Zone(bk);
  end
  else
  begin
    nearBlack := 0;
  end;
  if PawnsBreak(FillNorth(wp, not ((bp and (not g.WTake)) or wall)), FillSouth(bp, not ((wp and (not g.BTake)) or wall))) then
  begin
    Exit(False);
  end;
  wFixed := wp;
  bFixed := bp;
  wKing := g.WKing;
  bKing := g.BKing;
  wTake := g.WTake;
  bTake := g.BTake;
  wWall := cAll;
  bWall := cAll;
  changed := True;
  while changed do
  begin
    wWallBefore := wWall;
    bWallBefore := bWall;
    wWall := (wp and (not bTake)) or wall;
    bWall := (bp and (not wTake)) or wall;
    wf := wFixed and wWall and South(bWall or wFixed);
    bf := bFixed and bWall and North(wWall or bFixed);
    if (wWall = wWallBefore) and (bWall = bWallBefore) and (wf = wFixed) and (bf = bFixed) then
    begin
      Break;
    end;
    w := wKing;
    b := bKing;
    wOpen := not (wf or Sideways(South(bf)) or nearBlack);
    bOpen := not (bf or Sideways(North(wf)) or nearWhite);
    w := FillKing(w, wOpen);
    b := FillKing(b, bOpen);
    if (whiteFrozen and (w <> wk)) or (blackFrozen and (b <> bk)) then
    begin
      Exit(False);
    end;
    bt := TakesSouth(bTake or b, bWall);
    wt := TakesNorth(wTake or w, wWall);
    changed := (wf <> wFixed) or (bf <> bFixed) or (w <> wKing) or (b <> bKing) or (bt <> bTake) or (wt <> wTake);
    wFixed := wf;
    bFixed := bf;
    wKing := w;
    bKing := b;
    wTake := wt;
    bTake := bt;
  end;
  wCone := FillNorth(wp, not bWall);
  bCone := FillSouth(bp, not wWall);
  wBish := g.WBish;
  bBish := g.BBish;
  if PawnsBreak(wCone, bCone) then
  begin
    Exit(False);
  end;
  if (wBish or bBish) <> 0 then
  begin
    open := not (wFixed or bFixed);
    wBish := FillBishops(wBish, open);
    bBish := FillBishops(bBish, open);
    if ((Diagonal(wBish) and bCone) or (Diagonal(bBish) and wCone)) <> 0 then
    begin
      Exit(False);
    end;
  end;
  g.WKing := wKing;
  g.BKing := bKing;
  g.WTake := wTake;
  g.BTake := bTake;
  g.WBish := wBish;
  g.BBish := bBish;
  g.WCone := wCone;
  g.BCone := bCone;
  g.WFixed := wFixed;
  g.BFixed := bFixed;
  Exit(True);
end;

function FamilyProves(constref c: TCensus; var g: TFamily; frozen: QWord; held: QWord; ask: Integer): Integer;
var
  s: TReach;
begin
  if not FamilyLevel(c, g, frozen) then
  begin
    Exit(0);
  end;
  if (held and (not (g.WFixed or g.BFixed))) <> 0 then
  begin
    Exit(0);
  end;
  s.WCone := g.WCone;
  s.BCone := g.BCone;
  s.WKing := g.WKing;
  s.BKing := g.BKing;
  s.WBish := g.WBish;
  s.BBish := g.BBish;
  s.Boxed := 0;
  Exit(ask and (not NetLeaksTo(c, s, ask)));
end;

const
  cPowerOf3: array[0..3] of Byte = (
    1, 3, 9, 27
  );
function FamiliesProve(constref c: TCensus; constref first: TFamily; gaps: QWord; k: Integer; frozen: QWord; ask: Integer): Integer;
var
  sets: array[0..161] of QWord;
  gap: array[0..2] of QWord;
  i, f, rest, state, source: Integer;
  g: TFamily;
  held, pawn: QWord;
begin
  for i := 0 to k - 1 do
  begin
    gap[i] := Bit(Integer(BsfQWord(gaps)));
    gaps := gaps and (gaps - 1);
  end;
  sets[0] := first.WKing;
  sets[1] := first.BKing;
  sets[2] := first.WTake;
  sets[3] := first.BTake;
  sets[4] := first.WBish;
  sets[5] := first.BBish;
  for f := 1 to cPowerOf3[k] - 1 do
  begin
    if ask = 0 then
    begin
      Exit(0);
    end;
    g.Wp := c.Wp;
    g.Bp := c.Bp;
    g.Wall := 0;
    g.WKing := 0;
    g.BKing := 0;
    g.WTake := 0;
    g.BTake := 0;
    g.WBish := 0;
    g.BBish := 0;
    held := 0;
    rest := f;
    for i := 0 to k - 1 do
    begin
      state := rest mod 3;
      if state = 1 then
      begin
        pawn := South(gap[i]);
      end
      else
      begin
        pawn := North(gap[i]);
      end;
      rest := rest div 3;
      if state = 0 then
      begin
        g.Wall := g.Wall or gap[i];
        held := held or South(gap[i]) or North(gap[i]);
        Continue;
      end;
      if state = 1 then
      begin
        g.Wp := (g.Wp and (not pawn)) or gap[i];
      end
      else
      begin
        g.Bp := (g.Bp and (not pawn)) or gap[i];
      end;
      source := 6 * (f - state * cPowerOf3[i]);
      g.WKing := g.WKing or (sets[source] and (not gap[i]));
      g.BKing := g.BKing or (sets[source + 1] and (not gap[i]));
      g.WTake := g.WTake or sets[source + 2];
      g.BTake := g.BTake or sets[source + 3];
      g.WBish := g.WBish or (sets[source + 4] and (not gap[i]));
      g.BBish := g.BBish or (sets[source + 5] and (not gap[i]));
    end;
    ask := FamilyProves(c, g, frozen, held, ask);
    sets[6 * f] := g.WKing;
    sets[6 * f + 1] := g.BKing;
    sets[6 * f + 2] := g.WTake;
    sets[6 * f + 3] := g.BTake;
    sets[6 * f + 4] := g.WBish;
    sets[6 * f + 5] := g.BBish;
  end;
  Exit(ask);
end;

function PairsLevel(constref c: TCensus; gaps: QWord; k: Integer; frozen: QWord; ask: Integer): Integer;
var
  rest, proven: Integer;
  s: TReach;
  g: TFamily;
begin
  rest := ask;
  proven := 0;
  if k <= cMaxPairs then
  begin
    g.Wp := c.Wp;
    g.Bp := c.Bp;
    g.Wall := gaps;
    g.WKing := c.Wk;
    g.BKing := c.Bk;
    g.WTake := c.Wk;
    g.BTake := c.Bk;
    g.WBish := c.Wb;
    g.BBish := c.Bb;
    if not FamilyLevel(c, g, frozen) then
    begin
      Exit(0);
    end;
    s.WCone := g.WCone;
    s.BCone := g.BCone;
    s.WKing := g.WKing;
    s.BKing := g.BKing;
    s.WBish := g.WBish;
    s.BBish := g.BBish;
    s.Boxed := 0;
    if ((South(gaps) or North(gaps)) and (not (g.WFixed or g.BFixed))) = 0 then
    begin
      rest := ask and (not NetLeaksTo(c, s, ask));
      if rest <> 0 then
      begin
        proven := FamiliesProve(c, g, gaps, k, frozen, rest);
      end;
    end;
    rest := rest and (not proven);
  end;
  if (rest <> 0) and LockLevel(c, frozen, s) then
  begin
    proven := proven or (rest and (not NetLeaksTo(c, s, rest)));
  end;
  Exit(proven);
end;

{ The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's. }
function BoxedSteps(knights: QWord; rooks: QWord; queens: QWord; own: QWord): QWord;
var
  straight, steps: QWord;
begin
  straight := rooks or queens;
  steps := Sideways(straight) or North(straight) or South(straight) or Diagonal(queens);
  if (steps and (not own)) <> 0 then
  begin
    Exit(0);
  end;
  while knights <> 0 do
  begin
    steps := steps or gKnightFrom[Integer(BsfQWord(knights))];
    knights := knights and (knights - 1);
  end;
  if (steps and (not own)) <> 0 then
  begin
    Exit(0);
  end;
  Exit(steps);
end;

{ Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  and out of the enemy king's and bishops' reach. }
function StillBishops(b: QWord; held: QWord; enemyReach: QWord): QWord;
var
  still, last, m, one: QWord;
begin
  still := b and (not enemyReach);
  last := 0;
  while still <> last do
  begin
    m := still;
    last := still;
    while m <> 0 do
    begin
      one := Bit(Integer(BsfQWord(m)));
      m := m and (m - 1);
      if (Diagonal(one) and (not (held or last))) <> 0 then
      begin
        still := still and (not one);
      end;
    end;
  end;
  Exit(still);
end;

{ One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed. }
function BoxedLevel(constref c: TCensus; constref x: TBoxes; frozen: QWord; var into: TReach): Boolean;
var
  wp, bp, wk, bk, wx, bx, nearWhite, nearBlack, wCone, bCone, wFixed, bFixed, wKing, bKing, wBish, bBish, wTake, bTake,
    wBoxed, bBoxed, walls, wWall, bWall, wf, bf, wc, bc, wStill, bStill, w, b, wb, bb, open, wOpen, bOpen, bt, wt,
    wLast, bLast, t4, wHeld, t5, bHeld: QWord;
  whiteFrozen, blackFrozen, changed: Boolean;
begin
  wp := c.Wp;
  bp := c.Bp;
  wk := c.Wk;
  bk := c.Bk;
  wx := x.Wx;
  bx := x.Bx;
  whiteFrozen := frozen = wk;
  blackFrozen := frozen = bk;
  if whiteFrozen then
  begin
    nearWhite := Zone(wk);
  end
  else
  begin
    nearWhite := 0;
  end;
  if blackFrozen then
  begin
    nearBlack := Zone(bk);
  end
  else
  begin
    nearBlack := 0;
  end;
  wCone := wp;
  bCone := bp;
  wFixed := wp;
  bFixed := bp;
  wKing := wk;
  bKing := bk;
  wBish := c.Wb;
  bBish := c.Bb;
  wTake := wk;
  bTake := bk;
  changed := True;
  while changed do
  begin
    wBoxed := wx and (not (bKing or bBish));
    bBoxed := bx and (not (wKing or wBish));
    walls := frozen or wBoxed or bBoxed;
    wWall := (wp and (not bTake)) or walls;
    bWall := (bp and (not wTake)) or walls;
    wf := wFixed and wWall and South(bWall or wFixed);
    bf := bFixed and bWall and North(wWall or bFixed);
    wc := FillNorth(wCone, not bWall);
    bc := FillSouth(bCone, not wWall);
    wStill := StillBishops(c.Wb, wf or wBoxed, bKing or bBish);
    bStill := StillBishops(c.Bb, bf or bBoxed, wKing or wBish);
    w := wKing;
    b := bKing;
    wb := wBish;
    bb := bBish;
    open := not (wf or bf);
    wOpen := not (wf or Sideways(South(bf)) or nearBlack or wBoxed or wStill);
    bOpen := not (bf or Sideways(North(wf)) or nearWhite or bBoxed or bStill);
    w := FillKing(w, wOpen);
    b := FillKing(b, bOpen);
    wb := FillBishops(wb, open);
    bb := FillBishops(bb, open);
    bt := TakesSouth(bTake or b, bWall);
    wt := TakesNorth(wTake or w, wWall);
    changed := (wc <> wCone) or (bc <> bCone) or (wf <> wFixed) or (bf <> bFixed) or (w <> wKing) or (b <> bKing) or (wb <> wBish) or (bb <> bBish) or (bt <> bTake) or (wt <> wTake);
    wCone := wc;
    bCone := bc;
    wFixed := wf;
    bFixed := bf;
    wKing := w;
    bKing := b;
    wBish := wb;
    bBish := bb;
    wTake := wt;
    bTake := bt;
  end;
  wLast := wx and (not (bKing or bBish));
  bLast := bx and (not (wKing or wBish));
  if PawnsBreak(wCone, bCone) then
  begin
    Exit(False);
  end;
  if ((North(Sideways(wCone)) and bx) or (South(Sideways(bCone)) and wx)) <> 0 then
  begin
    Exit(False);  { a pawn can take one }
  end;
  if (whiteFrozen and (wKing <> wk)) or (blackFrozen and (bKing <> bk)) then
  begin
    Exit(False);
  end;
  if ((Diagonal(wBish) and bCone) or (Diagonal(bBish) and wCone)) <> 0 then
  begin
    Exit(False);
  end;
  if whiteFrozen and x.WkHolds then
  begin
    t4 := wk;
  end
  else
  begin
    t4 := 0;
  end;
  { does every step square stay held? }
  wHeld := wFixed or wLast or StillBishops(c.Wb, wFixed or wLast, bKing or bBish) or t4;
  if blackFrozen and x.BkHolds then
  begin
    t5 := bk;
  end
  else
  begin
    t5 := 0;
  end;
  bHeld := bFixed or bLast or StillBishops(c.Bb, bFixed or bLast, wKing or wBish) or t5;
  if ((x.WSteps and (not wHeld)) or (x.BSteps and (not bHeld))) <> 0 then
  begin
    Exit(False);
  end;
  into.WCone := wCone;
  into.BCone := bCone;
  into.WKing := wKing;
  into.BKing := bKing;
  into.WBish := wBish;
  into.BBish := bBish;
  into.Boxed := wx or bx;
  Exit(True);
end;

{ A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always. }
function RookOrQueenFree(b: PQWord): Boolean;
var
  w, v: QWord;
begin
  w := b[cWhite or cRook] or b[cWhite or cQueen];
  v := b[cBlack or cRook] or b[cBlack or cQueen];
  Exit(((Sideways(w) and (not b[cWhite])) or (Sideways(v) and (not b[cBlack]))) <> 0);
end;

{ The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves. }
function BoxedTest(b: PQWord; side: Integer; castling: Integer; ask: Integer): Integer;
var
  wk, bk, none, t6, t7, held, frozen, own: QWord;
  x: TBoxes;
  c: TCensus;
  open, i: Integer;
  s: TReach;
begin
  wk := b[cWhite or cKing];
  bk := b[cBlack or cKing];
  none := 0;
  x.Wx := b[cWhite or cKnight] or b[cWhite or cRook] or b[cWhite or cQueen];
  x.Bx := b[cBlack or cKnight] or b[cBlack or cRook] or b[cBlack or cQueen];
  { A frozen king may hold a step only without a castling right left, and not where a castling leaves
    it beside its rook (the tests are not asked after a castling). }
  x.WkHolds := ((castling and 3) = 0) and ((b[cWhite or cRook] and (((wk and Bit(6)) shr 1) or ((wk and Bit(2)) shl 1))) = 0);
  x.BkHolds := ((castling and 12) = 0) and ((b[cBlack or cRook] and (((bk and Bit(62)) shr 1) or ((bk and Bit(58)) shl 1))) = 0);
  if x.WkHolds then
  begin
    t6 := none;
  end
  else
  begin
    t6 := wk;
  end;
  x.WSteps := BoxedSteps(b[cWhite or cKnight], b[cWhite or cRook], b[cWhite or cQueen], b[cWhite] and (not t6));
  if (x.Wx <> 0) and (x.WSteps = 0) then
  begin
    Exit(0);
  end;
  if x.BkHolds then
  begin
    t7 := none;
  end
  else
  begin
    t7 := bk;
  end;
  x.BSteps := BoxedSteps(b[cBlack or cKnight], b[cBlack or cRook], b[cBlack or cQueen], b[cBlack] and (not t7));
  if (x.Bx <> 0) and (x.BSteps = 0) then
  begin
    Exit(0);
  end;
  TakeCensus(b, side, c);
  held := c.Wp or c.Bp or Sideways(North(c.Wp) or South(c.Bp));
  open := ask;
  for i := 0 to 3 - 1 do
  begin
    if open = 0 then
    begin
      Break;
    end;
    if i = 0 then
    begin
      frozen := 0;
    end
    else if i = 1 then
    begin
      frozen := wk;
    end
    else
    begin
      frozen := bk;
    end;
    if i = 1 then
    begin
      own := x.Wx or c.Wb;
    end
    else
    begin
      own := x.Bx or c.Bb;
    end;
    if (frozen <> 0) and ((gKingFrom[Integer(BsfQWord(frozen))] and (not (held or own))) <> 0) then
    begin
      Continue;
    end;
    if BoxedLevel(c, x, frozen, s) then
    begin
      open := NetLeaksTo(c, s, open);
    end;
  end;
  Exit(ask and (not open));
end;

{ The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about. }
function MaterStuck(b: PQWord; flagged: Integer): Boolean;
var
  mater: Integer;
  white, check, stays: Boolean;
  pawns, king, enemyPawns, enemyKing, occ, up, enemyUp, hits, enemyHits, one, t8, two, pushes, near2, steps, covered,
    m, t9, blocked: QWord;
begin
  mater := flagged xor cWhite;
  white := flagged = cWhite;
  pawns := b[flagged or cPawn];
  king := b[flagged or cKing];
  enemyPawns := b[mater or cPawn];
  enemyKing := b[mater or cKing];
  occ := pawns or king or enemyPawns or enemyKing;
  up := Ahead(pawns, white);
  enemyUp := Ahead(enemyPawns, not white);
  if ((enemyUp and (not occ)) <> 0) and ((up and (not occ)) <> 0) then
  begin
    Exit(False);
  end;
  hits := PawnHits(pawns, white);
  enemyHits := PawnHits(enemyPawns, not white);
  if (hits and (enemyPawns or enemyKing)) <> 0 then
  begin
    Exit(False);  { a capture is left }
  end;
  one := up and (not occ);
  if white then
  begin
    t8 := cRank3;
  end
  else
  begin
    t8 := cRank6;
  end;
  two := Ahead(one and t8, white) and (not occ);
  pushes := one or two;
  near2 := gKingFrom[Integer(BsfQWord(enemyKing))];
  steps := gKingFrom[Integer(BsfQWord(king))] and (not pawns) and (not enemyHits) and (not near2);
  check := (king and enemyHits) <> 0;
  if check and (steps = 0) then
  begin
    Exit(False);  { mated now }
  end;
  stays := (pushes <> 0) and (not check);  { a pawn moves instead: the king stays }
  if (steps = 0) and (not stays) then
  begin
    Exit(True);  { stalemate now }
  end;
  if stays then
  begin
    covered := gKingFrom[Integer(BsfQWord(king))];
  end
  else
  begin
    covered := cAll;
  end;
  m := steps;
  while m <> 0 do
  begin
    covered := covered and gKingFrom[Integer(BsfQWord(m))];
    m := m and (m - 1);
  end;
  if steps = 0 then
  begin
    t9 := king;
  end
  else
  begin
    t9 := 0;
  end;
  if (enemyUp and (not (pawns or enemyPawns or enemyKing or t9))) <> 0 then
  begin
    Exit(False);  { a pawn may be freed }
  end;
  if (enemyHits and pawns) <> 0 then
  begin
    Exit(False);  { or take one }
  end;
  blocked := pawns and Ahead(up and occ, not white);  { these pawns keep their attacks }
  if (near2 and (not (enemyPawns or PawnHits(blocked, white) or covered))) <> 0 then
  begin
    Exit(False);
  end;
  if (pushes and (enemyHits or near2)) <> 0 then
  begin
    Exit(False);  { a push opens a capture }
  end;
  Exit((two and Sideways(enemyPawns)) = 0);  { no en passant }
end;

{ The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  this one. }
function ForcedStep(b: PQWord; side: Integer; after: PQWord): Boolean;
var
  them, i: Integer;
  white: Boolean;
  king, own, enemies, checking, step: QWord;
begin
  them := side xor cWhite;
  white := side = cWhite;
  king := b[side or cKing];
  own := b[side or cPawn];
  enemies := b[them or cPawn];
  checking := PawnHits(king, white) and enemies;
  step := gKingFrom[Integer(BsfQWord(king))] and (not own) and (not PawnHits(enemies, not white)) and (not gKingFrom[Integer(BsfQWord(b[them or cKing]))]);
  if (step = 0) or Several(step) or ((PawnHits(checking, not white) and own) <> 0) then
  begin
    Exit(False);
  end;
  for i := 0 to 16 - 1 do
  begin
    after[i] := b[i];
  end;
  after[side or cKing] := step;
  after[side] := (b[side] and (not king)) or step;
  after[them or cPawn] := enemies and (not step);
  after[them] := b[them] and (not step);
  Exit(True);
end;

{ One level: of the sides in open, those it leaves open. }
function OneLevel(constref c: TCensus; gaps: QWord; frozen: QWord; open: Integer): Integer; inline;
var
  s: TReach;
begin
  if gaps <> 0 then
  begin
    Exit(open and (not PairsLevel(c, gaps, Integer(PopCnt(gaps)), frozen, open)));
  end;
  if not LockLevel(c, frozen, s) then
  begin
    Exit(open);
  end;
  Exit(NetLeaksTo(c, s, open));
end;

{ The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  frozen at first, then White's, then Black's. }
function SimpleTest(b: PQWord; side: Integer; ask: Integer): Integer;
var
  c: TCensus;
  gaps, held: QWord;
  open: Integer;
begin
  TakeCensus(b, side, c);
  gaps := North(c.Wp) and South(c.Bp) and (not (c.Wp or c.Bp));
  open := OneLevel(c, gaps, 0, ask);
  if open <> 0 then
  begin
    held := c.Wp or c.Bp or Sideways(North(c.Wp) or South(c.Bp));
    if (gKingFrom[Integer(BsfQWord(c.Wk))] and (not held)) = 0 then
    begin
      open := OneLevel(c, gaps, c.Wk, open);
    end;
    if (open <> 0) and ((gKingFrom[Integer(BsfQWord(c.Bk))] and (not held)) = 0) then
    begin
      open := OneLevel(c, gaps, c.Bk, open);
    end;
    if ((open and AskBit(side)) <> 0) and ((c.Wb or c.Bb) = 0) and MaterStuck(b, side) then
    begin
      open := open and (not AskBit(side));
    end;
  end;
  Exit(ask and (not open));
end;

{ The lock detector on bitboards with no en passant square: of the sides in ask, those it proves. }
function LockBoard(b: PQWord; side: Integer; castling: Integer; ask: Integer): Integer;
var
  bishops, simple: QWord;
  after: array[0..15] of QWord;
begin
  bishops := b[cWhite or cBishop] or b[cBlack or cBishop];
  simple := b[cWhite or cPawn] or b[cBlack or cPawn] or b[cWhite or cKing] or b[cBlack or cKing] or bishops;
  if (b[cWhite] or b[cBlack]) <> simple then
  begin
    if RookOrQueenFree(b) then
    begin
      Exit(0);
    end;
    Exit(BoxedTest(b, side, castling, ask));
  end;
  if (bishops = 0) and ((PawnHits(b[side or cKing], side = cWhite) and b[(side xor cWhite) or cPawn]) <> 0) then
  begin
    if ForcedStep(b, side, @after[0]) then
    begin
      Exit(SimpleTest(@after[0], side xor cWhite, ask));
    end;
  end;
  Exit(SimpleTest(b, side, ask));
end;

{ ==== 6. The stuck mater and the stalemated side, move by move ==== }

{ Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
  behind a double step just made (64: none). An en passant capture counts even where a pin along
  the rank forbids it, so "none" is always right. }
function CanMove(b: PQWord; mover: Integer; enPassant: Integer): Boolean;
var
  other, k, source: Integer;
  white: Boolean;
  pawns, king, occ, steps, bishops, rooks, checking, evade, pinned, snipers, onLine, passant, pawn, one, t10, two,
    hits, line, capture: QWord;
begin
  other := mover xor cWhite;
  white := mover = cWhite;
  pawns := b[mover or cPawn];
  king := b[mover or cKing];
  occ := b[cWhite] or b[cBlack];
  k := Integer(BsfQWord(king));
  steps := gKingFrom[k] and (not b[mover]);
  if (steps <> 0) and ((steps and (not AttacksOf(b, other, occ and (not king)))) <> 0) then
  begin
    Exit(True);
  end;
  if pawns = 0 then
  begin
    Exit(False);
  end;
  bishops := b[other or cBishop] or b[other or cQueen];
  rooks := b[other or cRook] or b[other or cQueen];
  checking := (PawnHits(king, white) and b[other or cPawn]) or (gKnightFrom[k] and b[other or cKnight]) or SlidersOn(k, occ, bishops, rooks);
  if Several(checking) then
  begin
    Exit(False);
  end;
  if checking = 0 then
  begin
    evade := cAll;
  end
  else
  begin
    evade := SquaresBetween(k, Integer(BsfQWord(checking))) or checking;
  end;
  pinned := 0;
  snipers := SnipersOn(k, bishops, rooks);
  while snipers <> 0 do
  begin
    onLine := SquaresBetween(k, Integer(BsfQWord(snipers))) and occ;
    snipers := snipers and (snipers - 1);
    if (onLine <> 0) and (not Several(onLine)) then
    begin
      pinned := pinned or (onLine and pawns);
    end;
  end;
  if enPassant < 64 then
  begin
    passant := Bit(enPassant);
  end
  else
  begin
    passant := 0;
  end;
  while pawns <> 0 do
  begin
    source := Integer(BsfQWord(pawns));
    pawn := Bit(source);
    one := Ahead(pawn, white) and (not occ);
    if white then
    begin
      t10 := cRank3;
    end
    else
    begin
      t10 := cRank6;
    end;
    two := Ahead(one and t10, white) and (not occ);
    hits := PawnHits(pawn, white);
    if (pinned and pawn) <> 0 then
    begin
      line := LineThrough(k, source);
    end
    else
    begin
      line := cAll;
    end;
    capture := hits and passant and line;
    pawns := pawns and (pawns - 1);
    if ((one or two or (hits and b[other])) and line and evade) <> 0 then
    begin
      Exit(True);
    end;
    { an en passant capture answers the check of the pawn it takes too }
    if (capture <> 0) and ((checking = 0) or (((Ahead(capture, not white) and checking) or (evade and capture)) <> 0)) then
    begin
      Exit(True);
    end;
  end;
  Exit(False);
end;

{ After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  a legal move? With quiet, a move that gives check counts as one that leaves it a move. }
function LeavesAMove(b: PQWord; side: Integer; source: Integer; target: Integer; kind: Integer; now: Integer; two: Boolean; enPassant: Boolean; quiet: Boolean): Boolean;
var
  mater, i, t11: Integer;
  after: array[0..15] of QWord;
  t, taken: QWord;
begin
  mater := side xor cWhite;
  t := Bit(target);
  if enPassant then
  begin
    taken := Ahead(t, mater = cWhite);
  end
  else
  begin
    taken := t and b[mater];
  end;
  for i := 0 to 16 - 1 do
  begin
    after[i] := b[i];
  end;
  after[side or kind] := after[side or kind] xor Bit(source);
  after[side] := after[side] xor (Bit(source) or t);
  after[mater or cPawn] := after[mater or cPawn] and (not taken);
  after[mater] := after[mater] and (not taken);
  after[side or now] := after[side or now] or t;
  if two then
  begin
    t11 := (source + target) shr 1;
  end
  else
  begin
    t11 := 64;
  end;
  if CanMove(@after[0], mater, t11) then
  begin
    Exit(True);
  end;
  Exit(quiet and ((AttacksOf(@after[0], side, after[cWhite] or after[cBlack]) and after[mater or cKing]) <> 0));
end;

{ Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
  quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
  (false) with a castling right of side's, or where no single move can mend what is open. }
const
  cPieceKinds: array[0..3] of Byte = (
    cKnight, cBishop, cRook, cQueen
  );
function EveryMoveSticks(b: PQWord; side: Integer; castling: Integer; enPassant: Integer; quiet: Boolean; noneIsRight: Boolean): Boolean;
var
  mater, t12, k, i, kind, source, target: Integer;
  white, check, twice, any, t14: Boolean;
  enemyPawns, enemyKing, own, king, occ, enemyHits, checking, allowed, targets, pieces, passant, pawns, hits, one, t13,
    two: QWord;
begin
  mater := side xor cWhite;
  white := side = cWhite;
  enemyPawns := b[mater or cPawn];
  enemyKing := b[mater or cKing];
  own := b[side];
  king := b[side or cKing];
  occ := b[cWhite] or b[cBlack];
  if b[mater] <> (enemyPawns or enemyKing) then
  begin
    Exit(False);
  end;
  if white then
  begin
    t12 := 3;
  end
  else
  begin
    t12 := 12;
  end;
  if (castling and t12) <> 0 then
  begin
    Exit(False);
  end;
  enemyHits := PawnHits(enemyPawns, not white);
  if (not quiet) and (Several(Ahead(enemyPawns, not white) and (not occ)) or Several(enemyHits and own)) then
  begin
    Exit(False);
  end;
  checking := PawnHits(king, white) and enemyPawns;
  check := checking <> 0;
  twice := Several(checking);
  any := False;
  if twice and (not quiet) then
  begin
    Exit(False);
  end;
  if not check then
  begin
    allowed := cAll;
  end
  else if twice then
  begin
    allowed := 0;
  end
  else
  begin
    allowed := checking;
  end;
  k := Integer(BsfQWord(king));
  targets := gKingFrom[k] and (not own) and (not enemyHits) and (not gKingFrom[Integer(BsfQWord(enemyKing))]);
  while targets <> 0 do
  begin
    any := True;
    if LeavesAMove(b, side, k, Integer(BsfQWord(targets)), cKing, cKing, False, False, quiet) then
    begin
      Exit(False);
    end;
    targets := targets and (targets - 1);
  end;
  for i := 0 to 4 - 1 do
  begin
    kind := cPieceKinds[i];
    pieces := b[side or kind];
    while pieces <> 0 do
    begin
      source := Integer(BsfQWord(pieces));
      pieces := pieces and (pieces - 1);
      targets := 0;
      if kind = cKnight then
      begin
        targets := gKnightFrom[source];
      end;
      if (kind = cBishop) or (kind = cQueen) then
      begin
        targets := targets or BishopFrom(source, occ);
      end;
      if (kind = cRook) or (kind = cQueen) then
      begin
        targets := targets or RookFrom(source, occ);
      end;
      targets := targets and (not own) and allowed;
      while targets <> 0 do
      begin
        any := True;
        if LeavesAMove(b, side, source, Integer(BsfQWord(targets)), kind, kind, False, False, quiet) then
        begin
          Exit(False);
        end;
        targets := targets and (targets - 1);
      end;
    end;
  end;
  if enPassant = cNoSquare then
  begin
    passant := 0;
  end
  else
  begin
    passant := Bit(enPassant);
  end;
  pawns := b[side or cPawn];
  if check and (twice or ((Ahead(passant, not white) and checking) = 0)) then
  begin
    passant := 0;
  end;
  while pawns <> 0 do
  begin
    source := Integer(BsfQWord(pawns));
    hits := PawnHits(Bit(source), white);
    if check then
    begin
      one := 0;
    end
    else
    begin
      one := Ahead(Bit(source), white) and (not occ);
    end;
    if white then
    begin
      t13 := cRank3;
    end
    else
    begin
      t13 := cRank6;
    end;
    two := Ahead(one and t13, white) and (not occ);
    pawns := pawns and (pawns - 1);
    targets := one or two or (hits and b[mater] and allowed) or (hits and passant);
    while targets <> 0 do
    begin
      target := Integer(BsfQWord(targets));
      any := True;
      targets := targets and (targets - 1);
      if (target < 8) or (target > 55) then
      begin
        for i := 0 to 4 - 1 do
        begin
          if LeavesAMove(b, side, source, target, cPawn, cPieceKinds[i], False, False, quiet) then
          begin
            Exit(False);
          end;
        end;
      end
      else if LeavesAMove(b, side, source, target, cPawn, cPawn, (two and Bit(target)) <> 0, (hits and passant and Bit(target)) <> 0, quiet) then
      begin
        Exit(False);
      end;
    end;
  end;
  if quiet then
  begin
    t14 := noneIsRight;
  end
  else
  begin
    t14 := not check;
  end;
  Exit(any or t14);
end;

{ The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  has none or more than one. }
function OnlyMove(b: PQWord; side: Integer): Integer;
var
  other, move, k, source: Integer;
  white: Boolean;
  pawns, king, occ, steps, bishops, rooks, checking, evade, pinned, snipers, onLine, pawn, one, t15, two,
    targets: QWord;
begin
  other := side xor cWhite;
  move := -1;
  white := side = cWhite;
  pawns := b[side or cPawn];
  king := b[side or cKing];
  occ := b[cWhite] or b[cBlack];
  k := Integer(BsfQWord(king));
  steps := gKingFrom[k] and (not b[side]);
  if steps <> 0 then
  begin
    steps := steps and (not AttacksOf(b, other, occ and (not king)));
  end;
  if Several(steps) then
  begin
    Exit(-1);
  end;
  if steps <> 0 then
  begin
    move := k or (Integer(BsfQWord(steps)) shl 6);
  end;
  bishops := b[other or cBishop] or b[other or cQueen];
  rooks := b[other or cRook] or b[other or cQueen];
  checking := (PawnHits(king, white) and b[other or cPawn]) or (gKnightFrom[k] and b[other or cKnight]) or SlidersOn(k, occ, bishops, rooks);
  if Several(checking) then
  begin
    Exit(move);
  end;
  if checking = 0 then
  begin
    evade := cAll;
  end
  else
  begin
    evade := SquaresBetween(k, Integer(BsfQWord(checking))) or checking;
  end;
  pinned := 0;
  snipers := SnipersOn(k, bishops, rooks);
  while snipers <> 0 do
  begin
    onLine := SquaresBetween(k, Integer(BsfQWord(snipers))) and occ;
    snipers := snipers and (snipers - 1);
    if (onLine <> 0) and (not Several(onLine)) then
    begin
      pinned := pinned or (onLine and pawns);
    end;
  end;
  while pawns <> 0 do
  begin
    source := Integer(BsfQWord(pawns));
    pawn := Bit(source);
    one := Ahead(pawn, white) and (not occ);
    if white then
    begin
      t15 := cRank3;
    end
    else
    begin
      t15 := cRank6;
    end;
    two := Ahead(one and t15, white) and (not occ);
    targets := (one or two or (PawnHits(pawn, white) and b[other])) and evade;
    pawns := pawns and (pawns - 1);
    if (pinned and pawn) <> 0 then
    begin
      targets := targets and LineThrough(k, source);
    end;
    if targets = 0 then
    begin
      Continue;
    end;
    if (move >= 0) or Several(targets) or ((targets and (cRank1 or cRank8)) <> 0) then
    begin
      Exit(-1);  { a promotion is four moves }
    end;
    move := source or (Integer(BsfQWord(targets)) shl 6);
  end;
  Exit(move);
end;

{ The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
  moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
  en passant right. }
function StalematedOn(b: PQWord; side: Integer; castling: Integer; flagged: Integer): Boolean;
var
  mater, move, source, target, i, t16, t17: Integer;
  f, t: QWord;
  after: array[0..15] of QWord;
  two: Boolean;
begin
  mater := flagged xor cWhite;
  if b[flagged] <> (b[flagged or cPawn] or b[flagged or cKing]) then
  begin
    Exit(False);
  end;
  if (b[mater or cKnight] or b[mater or cRook] or b[mater or cQueen]) <> 0 then
  begin
    Exit(False);
  end;
  if side = mater then
  begin
    Exit(EveryMoveSticks(b, mater, castling, cNoSquare, True, False));
  end;
  move := OnlyMove(b, flagged);
  if move < 0 then
  begin
    Exit(False);
  end;
  source := move and 63;
  target := move shr 6;
  f := Bit(source);
  t := Bit(target);
  for i := 0 to 16 - 1 do
  begin
    after[i] := b[i];
  end;
  after[mater or cPawn] := after[mater or cPawn] and (not t);
  after[mater or cBishop] := after[mater or cBishop] and (not t);
  after[mater] := after[mater] and (not t);
  if (b[flagged or cKing] and f) <> 0 then
  begin
    t16 := cKing;
  end
  else
  begin
    t16 := cPawn;
  end;
  after[flagged or t16] := after[flagged or t16] xor (f or t);
  after[flagged] := after[flagged] xor (f or t);
  two := ((b[flagged or cPawn] and f) <> 0) and ((target = source + 16) or (source = target + 16));
  if two then
  begin
    t17 := (source + target) shr 1;
  end
  else
  begin
    t17 := cNoSquare;
  end;
  Exit(EveryMoveSticks(@after[0], mater, castling, t17, True, True));
end;

{ ==== 7. The answers ==== }

{ No game reaches a board without both kings, or with the two side by side. }
function KingsStand(constref p: TPieces): Boolean;
begin
  if (p.WhiteKing = 0) or (p.BlackKing = 0) or Several(p.WhiteKing) or Several(p.BlackKing) then
  begin
    Exit(False);
  end;
  Exit((Zone(p.WhiteKing) and p.BlackKing) = 0);
end;

{ The bitboards by colour and kind; [WHITE] and [BLACK]: all men of a side. }
procedure WriteBoards(constref p: TPieces; b: PQWord);
begin
  b[cWhite or cPawn] := p.WhitePawns;
  b[cBlack or cPawn] := p.BlackPawns;
  b[cWhite or cKing] := p.WhiteKing;
  b[cBlack or cKing] := p.BlackKing;
  b[cWhite or cBishop] := p.WhiteBishops;
  b[cBlack or cBishop] := p.BlackBishops;
  b[cWhite or cKnight] := p.WhiteKnights;
  b[cBlack or cKnight] := p.BlackKnights;
  b[cWhite or cRook] := p.WhiteRooks;
  b[cBlack or cRook] := p.BlackRooks;
  b[cWhite or cQueen] := p.WhiteQueens;
  b[cBlack or cQueen] := p.BlackQueens;
  b[cWhite] := p.WhitePawns or p.WhiteKing or p.WhiteBishops or p.WhiteKnights or p.WhiteRooks or p.WhiteQueens;
  b[cBlack] := p.BlackPawns or p.BlackKing or p.BlackBishops or p.BlackKnights or p.BlackRooks or p.BlackQueens;
end;

{ Of the sides in ask, those that the lock proves, and with `stalemates` those that the last rule proves, the
  stalemated flagged side. }
function ProvenSides(constref p: TPieces; ask: Integer; locks: Boolean; stalemates: Boolean): Integer;
var
  b: array[0..15] of QWord;
  side, t18, t19, castling, proven: Integer;
begin
  if p.EnPassant or (not KingsStand(p)) then
  begin
    Exit(0);
  end;
  WriteBoards(p, @b[0]);
  if p.WhiteToMove then
  begin
    side := cWhite;
  end
  else
  begin
    side := cBlack;
  end;
  if p.WhiteCastles then
  begin
    t18 := 3;
  end
  else
  begin
    t18 := 0;
  end;
  if p.BlackCastles then
  begin
    t19 := 12;
  end
  else
  begin
    t19 := 0;
  end;
  castling := t18 or t19;
  if locks then
  begin
    proven := LockBoard(@b[0], side, castling, ask);
  end
  else
  begin
    proven := 0;
  end;
  if stalemates then
  begin
    if ((ask and (not proven) and cAskWhite) <> 0) and StalematedOn(@b[0], side, castling, cWhite) then
    begin
      proven := proven or cAskWhite;
    end;
    if ((ask and (not proven) and cAskBlack) <> 0) and StalematedOn(@b[0], side, castling, cBlack) then
    begin
      proven := proven or cAskBlack;
    end;
  end;
  Exit(proven);
end;

{ Can White (white = true) or Black never be mated, by the lock detector? }
function CannotBeMated(constref p: TPieces; white: Boolean): Boolean;
var
  t20: Integer;
begin
  if white then
  begin
    t20 := cAskWhite;
  end
  else
  begin
    t20 := cAskBlack;
  end;
  Exit(ProvenSides(p, t20, True, True) <> 0);
end;

{ Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). }
function NeverMated(constref p: TPieces): Integer;
begin
  Exit(ProvenSides(p, cAskBoth, True, True));
end;

{ Its two halves, for a program that asks them at different times: the lock, and the last rule, the
  stalemated flagged side. }
function Locked(constref p: TPieces; white: Boolean): Boolean;
var
  t21: Integer;
begin
  if white then
  begin
    t21 := cAskWhite;
  end
  else
  begin
    t21 := cAskBlack;
  end;
  Exit(ProvenSides(p, t21, True, False) <> 0);
end;

function StalematedFlagged(constref p: TPieces; white: Boolean): Boolean;
var
  t22: Integer;
begin
  if white then
  begin
    t22 := cAskWhite;
  end
  else
  begin
    t22 := cAskBlack;
  end;
  Exit(ProvenSides(p, t22, False, True) <> 0);
end;

{ ==== 8. A FEN's pieces ==== }

{ The first byte of the text's next field from i on: past what is left of this one, and the spaces. }
function NextField(text: PByte; n: Integer; i: Integer): Integer;
begin
  while (i < n) and (text[i] <> Ord(' ')) do
  begin
    Inc(i);
  end;
  while (i < n) and (text[i] = Ord(' ')) do
  begin
    Inc(i);
  end;
  Exit(i);
end;

{ A letter of the castling field: does it name a right whose king and rook stand in place? }
function RightStands(constref p: TPieces; c: Integer; white: Boolean): Boolean;
var
  king, rooks: QWord;
  up, kingFile, file2: Integer;
begin
  if white then
  begin
    king := p.WhiteKing and cRank1;
  end
  else
  begin
    king := p.BlackKing and cRank8;
  end;
  if white then
  begin
    rooks := p.WhiteRooks and cRank1;
  end
  else
  begin
    rooks := p.BlackRooks and cRank8;
  end;
  if king = 0 then
  begin
    Exit(False);
  end;
  if white then
  begin
    up := c;
  end
  else
  begin
    up := c - 32;
  end;
  kingFile := Integer(BsfQWord(king)) and 7;
  while rooks <> 0 do
  begin
    file2 := Integer(BsfQWord(rooks)) and 7;
    rooks := rooks and (rooks - 1);
    if (up = Ord('K')) and (file2 > kingFile) then
    begin
      Exit(True);
    end;
    if (up = Ord('Q')) and (file2 < kingFile) then
    begin
      Exit(True);
    end;
    if (up <> Ord('K')) and (up <> Ord('Q')) and (file2 = up - Ord('A')) and (file2 <> kingFile) then
    begin
      Exit(True);
    end;
  end;
  Exit(False);
end;

{ One man of a FEN, on the squares sq. }
procedure PutMan(var p: TPieces; c: Integer; sq: QWord);
begin
  if c = Ord('P') then
  begin
    p.WhitePawns := p.WhitePawns or sq;
  end
  else if c = Ord('p') then
  begin
    p.BlackPawns := p.BlackPawns or sq;
  end
  else if c = Ord('K') then
  begin
    p.WhiteKing := p.WhiteKing or sq;
  end
  else if c = Ord('k') then
  begin
    p.BlackKing := p.BlackKing or sq;
  end
  else if c = Ord('B') then
  begin
    p.WhiteBishops := p.WhiteBishops or sq;
  end
  else if c = Ord('b') then
  begin
    p.BlackBishops := p.BlackBishops or sq;
  end
  else if c = Ord('N') then
  begin
    p.WhiteKnights := p.WhiteKnights or sq;
  end
  else if c = Ord('n') then
  begin
    p.BlackKnights := p.BlackKnights or sq;
  end
  else if c = Ord('R') then
  begin
    p.WhiteRooks := p.WhiteRooks or sq;
  end
  else if c = Ord('r') then
  begin
    p.BlackRooks := p.BlackRooks or sq;
  end
  else if c = Ord('Q') then
  begin
    p.WhiteQueens := p.WhiteQueens or sq;
  end
  else
  begin
    p.BlackQueens := p.BlackQueens or sq;
  end;
end;

{ The men of a FEN, given as its n bytes, into p, which is empty. Where its next field begins. }
function ReadBoard(var p: TPieces; text: PByte; n: Integer): Integer;
var
  i, rank, file2, c: Integer;
begin
  i := 0;
  rank := 7;
  file2 := 0;
  while (i < n) and (text[i] <> Ord(' ')) do
  begin
    c := text[i];
    Inc(i);
    if c = Ord('/') then
    begin
      Dec(rank);
      file2 := 0;
    end
    else if (c >= Ord('1')) and (c <= Ord('8')) then
    begin
      Inc(file2, c - Ord('0'));
    end
    else
    begin
      if (rank >= 0) and (file2 < 8) then
      begin
        PutMan(p, c, Bit(8 * rank + file2));
      end;
      Inc(file2);
    end;
  end;
  Exit(NextField(text, n, i));
end;

{ The fields after them, from i on: whose move it is, the castling rights and the en passant square, which counts only if
  a pawn can capture onto it. }
procedure ReadFields(var p: TPieces; text: PByte; n: Integer; source: Integer);
var
  white: Boolean;
  i, c, targetFile, targetRank: Integer;
  target, t23: QWord;
begin
  white := (source >= n) or (text[source] <> Ord('b'));
  i := NextField(text, n, source);
  p.WhiteToMove := white;
  while (i < n) and (text[i] <> Ord(' ')) do
  begin
    c := text[i];
    Inc(i);
    if (c >= Ord('A')) and (c <= Ord('Z')) and RightStands(p, c, True) then
    begin
      p.WhiteCastles := True;
    end;
    if (c >= Ord('a')) and (c <= Ord('z')) and RightStands(p, c, False) then
    begin
      p.BlackCastles := True;
    end;
  end;
  i := NextField(text, n, i);
  if i + 1 >= n then
  begin
    Exit;
  end;
  targetFile := text[i] - Ord('a');
  targetRank := text[i + 1] - Ord('1');
  if (targetFile < 0) or (targetFile > 7) or (targetRank < 0) or (targetRank > 7) then
  begin
    Exit;
  end;
  target := Bit(8 * targetRank + targetFile);
  if white then
  begin
    t23 := Sideways(South(target)) and p.WhitePawns;
  end
  else
  begin
    t23 := Sideways(North(target)) and p.BlackPawns;
  end;
  p.EnPassant := t23 <> 0;
end;

procedure ReadPieces(var p: TPieces; text: PByte; n: Integer);
var
  source: Integer;
begin
  source := ReadBoard(p, text, n);
  ReadFields(p, text, n, source);
end;

function FromFen(const fen: string): TPieces;
begin
  Result := Default(TPieces);
  if fen <> '' then
    ReadPieces(Result, PByte(@fen[1]), Length(fen));
end;

end.
