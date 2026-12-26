{ Mateless's clock bound, in its simplest form.

  Near the move rule a game ends, drawn, after a few more plies without a capture or a pawn move.
  Until then the pawns stand still. How soon can the king asked about be mated at the earliest, and
  how soon can a capture or a pawn move come? When neither can come in the plies left, the game ends
  first, and the search (arbiter.pas) need not look at that position's moves.

  The answer is a lower bound: it never says "too late" of something that can come in time. Every
  man but a pawn moves as if only the pawns were on the board, and the king asked about helps:

    a mate       on some square the king can walk to, one man checks it and the men of the other side
                 together cover every flight the pawns leave open, or a man of its own stands
                 there. Each of them walks to the square it covers its share from.
    a capture    of a man by a man that meets it, by a pawn it steps in front of, or of a pawn.
    a pawn move  at once, or once the man in front of the pawn has stepped aside.

  The two sides move in turns and either may wait, so the plies follow from the moves each side
  needs.

  Squares: a1 = 0, b1 = 1, ..., h8 = 63. }
unit Clock;

{$mode objfpc}{$H+}

interface

type
  TSquares = set of 0..63;
  TNetSquares = set of 0..8;   // squares of a net, by number: 0 is the king's own

  { A man on a square. }
  TMan = record
    Letter: Char;
    Square: Integer;
  end;
  TMen = array of TMan;

  { A way for a man to help in a net: the moves it takes, and the squares of the net it then covers. }
  THelp = record
    Moves: Integer;
    Covers: TNetSquares;
  end;
  THelps = array of THelp;
  TDistances = array of Integer;

  { The clock bound for one side, on boards with these pawns and these men. A board is given as 64
    letters, a1 first, '.' for an empty square. }
  TClock = class
  private
    FWhite: Boolean;                                   // the side asked about
    FPawns: array[0..63] of Char;                      // the board with nothing but its pawns
    FGuarded: array[Boolean] of TSquares;              // the squares the pawns of White (True) and Black attack
    FCounts: set of Char;                              // the men whose capture may leave a mate possible
    { What is worked out once, when asked; nil until then. Men by number: see Number. }
    FDistances: array[0..11, 0..63] of TDistances;
    FHelps: array[0..11, 0..63, 0..63] of THelps;
    function LeavesAMate(const board: array of Char; taken: Char): Boolean;
    function Attacks(letter: Char; from: Integer): TSquares;
    function Distances(const man: TMan): TDistances;
    function PawnExit(const board: array of Char; sq: Integer; first: Boolean; plies: Integer): Boolean;
    function ExitInTime(const board: array of Char; const men: TMen; whiteToMove: Boolean; plies: Integer): Boolean;
    function Net(k: Integer): TDistances;
    function Helps(const man: TMan; k: Integer): THelps;
    function Covered(const men: TMen; from, k: Integer; need: TNetSquares; moves: Integer): Boolean;
    function Closes(const men, own: TMen; from, k: Integer; need: TNetSquares; kingMoves, moves: Integer): Boolean;
    function MateInTime(const men: TMen; whiteToMove: Boolean; plies: Integer): Boolean;
  public
    { The bound for the side asked about, White (white = True) or Black. }
    constructor Create(const board: array of Char; white: Boolean);

    { Could a mate of the side asked about, a capture or a pawn move come within `plies` plies of this
      board? False is certain; True is only "perhaps". Asked only without castling rights. (No en
      passant capture stands near the move rule: the pawn has just moved.) }
    function InTime(const board: array of Char; whiteToMove: Boolean; plies: Integer): Boolean;
  end;

implementation

uses
  Math;

const
  Far = 99;        // the moves to a square a man never reaches
  ExactMen = 4;    // with more men than this, the cover of a net is counted roughly

  KnightSteps: array[0..7, 0..1] of Integer = ((1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2));
  // odd: diagonal
  KingSteps: array[0..7, 0..1] of Integer = ((1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1));

function IsWhite(man: Char): Boolean; begin Result := man in ['A'..'Z']; end;

function IsOwn(man: Char; white: Boolean): Boolean;
begin
  if white then Result := man in ['A'..'Z'] else Result := man in ['a'..'z'];
end;

function OnBoard(f, r: Integer): Boolean; begin Result := (f >= 0) and (f < 8) and (r >= 0) and (r < 8); end;

{ A man's number, 0 to 11. }
function Number(man: Char): Integer; begin Result := Pos(man, 'PNBRQKpnbrqk') - 1; end;

function Man(letter: Char; square: Integer): TMan;
begin
  Result.Letter := letter;
  Result.Square := square;
end;

{ The plies until one side has made `moves` moves, the last of them ending the line, and the other
  side `others` before it; first: the side that ends the line is to move. }
function Line(moves, others: Integer; first: Boolean): Integer;
begin
  if first then Result := 2 * Max(moves, others + 1) - 1 else Result := 2 * Max(moves, others);
end;

constructor TClock.Create(const board: array of Char; white: Boolean);
var
  sq, df, rank: Integer;
  letter: Char;
begin
  FWhite := white;
  for sq := 0 to 63 do
  begin
    FPawns[sq] := '.';
    if not (board[sq] in ['P', 'p']) then Continue;
    FPawns[sq] := board[sq];
    if board[sq] = 'P' then rank := sq div 8 + 1 else rank := sq div 8 - 1;
    for df in [0, 2] do
      if OnBoard(sq mod 8 + df - 1, rank) then Include(FGuarded[board[sq] = 'P'], 8 * rank + sq mod 8 + df - 1);
  end;
  for letter in ['P', 'N', 'B', 'R', 'Q', 'p', 'n', 'b', 'r', 'q'] do
    if LeavesAMate(board, letter) then Include(FCounts, letter);
end;

{ A capture does not count when it leaves the other side a bare king, or one knight or bishop against
  a bare king. }
function TClock.LeavesAMate(const board: array of Char; taken: Char): Boolean;
var
  sq, own, others, light: Integer;  // the men left, kings apart; light: the other side's knights and bishops
  found: Boolean;
begin
  own := 0;
  others := 0;
  light := 0;
  found := False;
  for sq := 0 to 63 do
  begin
    if board[sq] in ['.', 'K', 'k'] then Continue;
    if (board[sq] = taken) and not found then
    begin
      found := True;
      Continue;
    end;
    if IsOwn(board[sq], FWhite) then Inc(own)
    else
    begin
      Inc(others);
      if board[sq] in ['N', 'B', 'n', 'b'] then Inc(light);
    end;
  end;
  Result := found and ((others > 1) or ((others = 1) and not ((light = 1) and (own = 0))));
end;

{ The squares a man attacks: up to the first pawn, which it attacks too. }
function TClock.Attacks(letter: Char; from: Integer): TSquares;
var
  i, f, r, df, dr: Integer;
  kind: Char;
begin
  Result := [];
  kind := LowerCase(letter);
  for i := 0 to 7 do
  begin
    if (kind = 'r') and Odd(i) or (kind = 'b') and not Odd(i) then Continue;
    if kind = 'n' then begin df := KnightSteps[i, 0]; dr := KnightSteps[i, 1]; end
    else begin df := KingSteps[i, 0]; dr := KingSteps[i, 1]; end;
    f := from mod 8 + df;
    r := from div 8 + dr;
    while OnBoard(f, r) do
    begin
      Include(Result, 8 * r + f);
      if (kind in ['n', 'k']) or (FPawns[8 * r + f] <> '.') then Break;
      Inc(f, df);
      Inc(r, dr);
    end;
  end;
end;

{ The moves a man needs to every square: never onto a pawn, a king never onto a square an enemy pawn
  attacks. }
function TClock.Distances(const man: TMan): TDistances;
var
  sq, target, next, last: Integer;
  queue: array[0..63] of Integer;
  closed: TSquares;
begin
  Result := FDistances[Number(man.Letter), man.Square];
  if Result <> nil then Exit;
  closed := [];
  if man.Letter in ['K', 'k'] then closed := FGuarded[not IsWhite(man.Letter)];
  SetLength(Result, 64);
  for sq := 0 to 63 do Result[sq] := Far;
  Result[man.Square] := 0;
  queue[0] := man.Square;
  next := 0;
  last := 0;
  while next <= last do
  begin
    for target in Attacks(man.Letter, queue[next]) - closed do
      if (FPawns[target] = '.') and (Result[target] = Far) then
      begin
        Result[target] := Result[queue[next]] + 1;
        Inc(last);
        queue[last] := target;
      end;
    Inc(next);
  end;
  FDistances[Number(man.Letter), man.Square] := Result;
end;

function TClock.InTime(const board: array of Char; whiteToMove: Boolean; plies: Integer): Boolean;
var
  sq: Integer;
  men: TMen;
begin
  men := nil;
  for sq := 0 to 63 do
    if not (board[sq] in ['.', 'P', 'p']) then
    begin
      SetLength(men, Length(men) + 1);
      men[High(men)] := Man(board[sq], sq);
    end;
  Result := ExitInTime(board, men, whiteToMove, plies) or MateInTime(men, whiteToMove, plies);
end;

{ ---- A capture or a pawn move ---- }

{ Can the pawn on sq advance, or take a pawn, in time? first: the other side is to move. }
function TClock.PawnExit(const board: array of Char; sq: Integer; first: Boolean; plies: Integer): Boolean;
var
  ahead, soonest, target: Integer;
begin
  Result := False;
  if board[sq] = 'P' then ahead := sq + 8 else ahead := sq - 8;
  if first then soonest := 2 else soonest := 1;
  if (FPawns[ahead] = '.') and ((2 <= plies) or (board[ahead] = '.') and (soonest <= plies)) then Exit(True);
  for target in [Max(ahead - 1, 0), Min(ahead + 1, 63)] do
    if (Abs(target mod 8 - sq mod 8) = 1) and IsOwn(FPawns[target], board[sq] = 'p') and (FPawns[target] in FCounts) and
      (soonest <= plies) then Exit(True);
end;

function TClock.ExitInTime(const board: array of Char; const men: TMen; whiteToMove: Boolean; plies: Integer): Boolean;
var
  sq, target: Integer;
  byWhite, first, isPawn: Boolean;
  own, d: TDistances;
  taker: TMan;
begin
  for sq := 0 to 63 do
  begin
    if board[sq] in ['.', 'K', 'k'] then Continue;
    byWhite := not IsWhite(board[sq]);    // the side that takes it
    first := whiteToMove = byWhite;       // it is to move
    isPawn := board[sq] in ['P', 'p'];
    if isPawn and PawnExit(board, sq, first, plies) then Exit(True);
    if not (board[sq] in FCounts) then Continue;
    own := nil;
    if not isPawn then own := Distances(Man(board[sq], sq));
    for taker in men do  // a man takes it, on the way or on its square
    begin
      if not IsOwn(taker.Letter, byWhite) then Continue;
      d := Distances(taker);
      for target := 0 to 63 do
      begin
        if d[target] = Far then Continue;
        if isPawn then
        begin
          if (Line(d[target] + 1, 0, first) <= plies) and (sq in Attacks(taker.Letter, target)) then Exit(True);
        end
        else if (target <> taker.Square) and (own[target] <> Far) and (Line(d[target], own[target], first) <= plies) then
          Exit(True);
      end;
    end;
    if not isPawn then
      for target in FGuarded[byWhite] do  // a pawn takes it
        if (own[target] <> Far) and (Line(1, own[target], first) <= plies) then Exit(True);
  end;
  Result := False;
end;

{ ---- A mate ---- }

{ The squares of the net round a king on k: k itself, then the flights the pawns leave open. }
function TClock.Net(k: Integer): TDistances;
var
  target: Integer;
begin
  Result := nil;
  SetLength(Result, 1);
  Result[0] := k;
  for target in Attacks('k', k) - FGuarded[not FWhite] do
    if not IsOwn(FPawns[target], FWhite) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := target;
    end;
end;

{ The ways a man can help in the net round a king on k, the fewest moves first; a way that covers
  nothing more than one before it is left out. A king covers nothing from beside the other king, so
  it never gives the check. }
function TClock.Helps(const man: TMan; k: Integer): THelps;
var
  moves, target, i: Integer;
  squares, d: TDistances;
  closed, attacked: TSquares;
  covers: TNetSquares;
  way: THelp;
  more: Boolean;
begin
  Result := FHelps[Number(man.Letter), man.Square, k];
  if Result <> nil then Exit;
  squares := Net(k);
  d := Distances(man);
  closed := [k];
  if man.Letter in ['K', 'k'] then closed := closed + Attacks('k', k);
  for moves := 0 to 63 do
    for target := 0 to 63 do
    begin
      if (d[target] <> moves) or (target in closed) then Continue;
      attacked := Attacks(man.Letter, target);
      covers := [];
      for i := 0 to High(squares) do if squares[i] in attacked then Include(covers, i);
      more := covers <> [];
      for way in Result do if covers <= way.Covers then more := False;
      if not more then Continue;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Moves := moves;
      Result[High(Result)].Covers := covers;
    end;
  FHelps[Number(man.Letter), man.Square, k] := Result;
end;

{ Can the men from number `from` on cover the squares `need` of the net round a king on k in so many
  moves in all? With more than ExactMen men: can each square alone be covered by one of them? }
function TClock.Covered(const men: TMen; from, k: Integer; need: TNetSquares; moves: Integer): Boolean;
var
  one: TMan;
  way: THelp;
begin
  if need = [] then Exit(True);
  if Length(men) > ExactMen then
  begin
    for one in men do
      for way in Helps(one, k) do if way.Moves <= moves then need := need - way.Covers;
    Exit(need = []);
  end;
  if from > High(men) then Exit(False);
  if Covered(men, from + 1, k, need, moves) then Exit(True);  // without the first man
  for way in Helps(men[from], k) do
    if (way.Moves <= moves) and (way.Covers * need <> []) and
      Covered(men, from + 1, k, need - way.Covers, moves - way.Moves) then Exit(True);
  Result := False;
end;

{ Can the net round a king on k close, `need` still open: men of the king's own side (own, from number
  `from` on) may each stand on a flight, with kingMoves moves left between them and the king; the
  other side has `moves`. }
function TClock.Closes(const men, own: TMen; from, k: Integer; need: TNetSquares; kingMoves, moves: Integer): Boolean;
var
  i: Integer;
  squares, d: TDistances;
begin
  if from > High(own) then Exit(Covered(men, 0, k, need, moves));
  if Closes(men, own, from + 1, k, need, kingMoves, moves) then Exit(True);
  squares := Net(k);
  d := Distances(own[from]);
  for i in need - [0] do
    if (d[squares[i]] <= kingMoves) and
      Closes(men, own, from + 1, k, need - [i], kingMoves - d[squares[i]], moves) then Exit(True);
  Result := False;
end;

function TClock.MateInTime(const men: TMen; whiteToMove: Boolean; plies: Integer): Boolean;
var
  first: Boolean;
  moves, kingMoves, k: Integer;
  one, king: TMan;
  own, others: TMen;
  d: TDistances;
begin
  first := whiteToMove <> FWhite;                                  // the side that mates is to move
  if first then moves := (plies + 1) div 2 else moves := plies div 2;  // the moves it has
  if first then kingMoves := moves - 1 else kingMoves := moves;    // and the other side
  if moves < 1 then Exit(False);
  own := nil;
  others := nil;
  king := men[0];
  for one in men do
    if not IsOwn(one.Letter, FWhite) then
    begin
      SetLength(others, Length(others) + 1);
      others[High(others)] := one;
    end
    else if one.Letter in ['K', 'k'] then king := one
    else
    begin
      SetLength(own, Length(own) + 1);
      own[High(own)] := one;
    end;
  d := Distances(king);
  for k := 0 to 63 do
    if (d[k] <= kingMoves) and not (k in FGuarded[not FWhite]) and
      Closes(others, own, 0, k, [0..High(Net(k))], kingMoves - d[k], moves) then Exit(True);
  Result := False;
end;

end.
