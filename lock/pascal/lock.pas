{ Mateless's lock detector: which side can never be mated, whatever legal moves are played, because the pawns, kings
  and bishops are locked. On the standard library only; see ../README.md. A set of squares is a 64-bit integer, bit 0
  = a1, bit 1 = b1, ..., bit 63 = h8. }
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
    Others: QWord;  { knights, rooks and queens of both sides }
    EnPassant: Boolean;  { the side to move can capture en passant }
  end;

{ The pieces of a FEN. The en passant square counts only if a pawn can capture onto it. }
function FromFen(const fen: string): TPieces;

{ Can White (white = true) or Black never be mated, by the lock detector? }
function CannotBeMated(constref p: TPieces; white: Boolean): Boolean;

{ Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). }
function NeverMated(constref p: TPieces): Integer;

implementation

const
{ The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  these bits. }
  cAskWhite = 1;
  cAskBlack = 2;
  cAskBoth = 3;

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
  end;

  { What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
    and the squares that boxed men hold. }
  TReach = record
    WCone: QWord;
    BCone: QWord;
    WKing: QWord;
    BKing: QWord;
    WBish: QWord;
    BBish: QWord;
    Boxed: QWord;
  end;

{ ==== 2. Bitboards ==== }

const
  cAll = QWord($FFFFFFFFFFFFFFFF);
const
  cFileA = QWord($0101010101010101);
const
  cFileH = QWord($8080808080808080);
const
  cRank1 = QWord($00000000000000FF);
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

{ ==== 3. The static tests: the sides that can never be mated ==== }

{ Every square reachable from g by steps north (south) through squares of p, in three shifts. }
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

{ The king's reach from k through the squares of m. }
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

{ The bishops' reach from b through the squares of m. }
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

{ The squares a man of either side can take on: its king's reach, and on along the pawns' files. }
function TakesSouth(t: QWord; wall: QWord): QWord; inline;
begin
  Exit(t or South(FillSouth(t and (not wall), not wall)));
end;

function TakesNorth(t: QWord; wall: QWord): QWord; inline;
begin
  Exit(t or North(FillNorth(t and (not wall), not wall)));
end;

{ Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  at most one; the king squares where it may not be used. }
function TwinSquares(b: QWord): QWord; inline;
var
  dark, light, t1, t2: QWord;
begin
  dark := b and cDarkSquares;
  light := b and (not cDarkSquares);
  if Several(dark) then
  begin
    t1 := not cDarkSquares;
  end
  else
  begin
    t1 := 0;
  end;
  if Several(light) then
  begin
    t2 := cDarkSquares;
  end
  else
  begin
    t2 := 0;
  end;
  Exit(t1 or t2);
end;

{ The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  where the mater's king can; twins: where the second flight rule does not count. }
function NetCatches(hits: QWord; king: QWord; bishops: QWord; cone: QWord; mater: QWord; boxed: QWord; twins: QWord): Boolean; inline;
var
  free, spare, two: QWord;
begin
  free := not (cone or boxed or Zone(mater) or hits);
  spare := free and (not bishops);
  two := (North(free) or South(free)) and Sideways(free) and (not twins);
  Exit((hits and king and (not (Sideways(spare) or North(spare) or South(spare) or two))) <> 0);
end;

{ Of the sides in ask, those whose king the net can catch. }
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

{ Can a pawn promote, or a pawn capture a pawn? }
function PawnsBreak(wCone: QWord; bCone: QWord): Boolean; inline;
begin
  Exit(((wCone and cRank8) or (bCone and cRank1) or (North(Sideways(wCone)) and bCone)) <> 0);
end;

{ One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  structure leaks whichever side is asked about, otherwise the sets the net reads. }
function LockLevel(constref c: TCensus; var into: TReach): Boolean;
var
  wp, bp, wFixed, bFixed, wKing, bKing, wTake, bTake, wWall, bWall, wWallBefore, bWallBefore, wf, bf, w, b, wOpen,
    bOpen, bt, wt, wCone, bCone, wBish, bBish, open: QWord;
  changed: Boolean;
begin
  wp := c.Wp;
  bp := c.Bp;
  if PawnsBreak(FillNorth(wp, not (bp and (not c.Wk))), FillSouth(bp, not (wp and (not c.Bk)))) then
  begin
    Exit(False);
  end;
  wFixed := wp;
  bFixed := bp;
  wKing := c.Wk;
  bKing := c.Bk;
  wTake := c.Wk;
  bTake := c.Bk;
  wWall := cAll;
  bWall := cAll;
  changed := True;
  while changed do
  begin
    wWallBefore := wWall;
    bWallBefore := bWall;
    wWall := wp and (not bTake);
    bWall := bp and (not wTake);
    wf := wFixed and wWall and South(bWall or wFixed);
    bf := bFixed and bWall and North(wWall or bFixed);
    if (wWall = wWallBefore) and (bWall = bWallBefore) and (wf = wFixed) and (bf = bFixed) then
    begin
      Break;
    end;
    w := wKing;
    b := bKing;
    wOpen := not (wf or Sideways(South(bf)));
    bOpen := not (bf or Sideways(North(wf)));
    w := FillKing(w, wOpen);
    b := FillKing(b, bOpen);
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

{ Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  bishops of one side on one colour. }
function LockCensus(constref c: TCensus; ask: Integer): Integer;
var
  s: TReach;
begin
  if (c.WTwin or c.BTwin) <> 0 then
  begin
    Exit(0);
  end;
  if not LockLevel(c, s) then
  begin
    Exit(0);
  end;
  Exit(ask and (not NetLeaksTo(c, s, ask)));
end;

{ ==== 4. The answers ==== }

{ No game reaches a board without both kings, or with the two side by side. }
function KingsStand(constref p: TPieces): Boolean;
begin
  if (p.WhiteKing = 0) or (p.BlackKing = 0) or Several(p.WhiteKing) or Several(p.BlackKing) then
  begin
    Exit(False);
  end;
  Exit((Zone(p.WhiteKing) and p.BlackKing) = 0);
end;

{ Of the sides in ask, those the lock proves. }
function ProvenSides(constref p: TPieces; ask: Integer): Integer;
var
  c: TCensus;
begin
  if (p.Others <> 0) or p.EnPassant or (not KingsStand(p)) then
  begin
    Exit(0);
  end;
  c.Wp := p.WhitePawns;
  c.Bp := p.BlackPawns;
  c.Wk := p.WhiteKing;
  c.Bk := p.BlackKing;
  c.Wb := p.WhiteBishops;
  c.Bb := p.BlackBishops;
  c.WTwin := TwinSquares(c.Wb);
  c.BTwin := TwinSquares(c.Bb);
  Exit(LockCensus(c, ask));
end;

{ Can White (white = true) or Black never be mated, by the lock detector? }
function CannotBeMated(constref p: TPieces; white: Boolean): Boolean;
var
  t3: Integer;
begin
  if white then
  begin
    t3 := cAskWhite;
  end
  else
  begin
    t3 := cAskBlack;
  end;
  Exit(ProvenSides(p, t3) <> 0);
end;

{ Both sides at once, in the time of one: 1, White can never be mated; 2, Black; 3, neither (a dead position). }
function NeverMated(constref p: TPieces): Integer;
begin
  Exit(ProvenSides(p, cAskBoth));
end;

{ ==== 5. A FEN's pieces ==== }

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
  else
  begin
    p.Others := p.Others or sq;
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
  i, targetFile, targetRank: Integer;
  target, t4: QWord;
begin
  white := (source >= n) or (text[source] <> Ord('b'));
  i := NextField(text, n, source);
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
    t4 := Sideways(South(target)) and p.WhitePawns;
  end
  else
  begin
    t4 := Sideways(North(target)) and p.BlackPawns;
  end;
  p.EnPassant := t4 <> 0;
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
