{ Mateless's arbiter, in its simplest form.

  Can a side still mate, by any series of legal moves? FIDE asks it when a flag falls or a player
  resigns (6.9, 5.1.2: the game is drawn when the opponent cannot mate) and after every move (5.2.2:
  when neither side can mate the position is dead and the game ends at once, drawn). The arbiter
  answers for one side of a position, "can it never be mated?", by three rungs, the cheapest first:

    1. the material test   the other side has too little material to mate at all;
    2. the lock detector   pawns, kings and bishops form a structure that no move can open (lock.pas);
    3. the Domino search   every line of legal moves ends within 3 plies, and within 10 moves
                           played in all, in a stalemate or in a position that a rung above proves.

  Sound, not complete: what it proves is certain. What it does not prove stays open: the search
  met a mate (then the side can be mated), or it reached its last ply or its budget (then the
  answer is unknown, and the side's opponent is taken to be able to mate).

  A game keeps the answer for both sides, move by move. A side once proven unable to mate stays so,
  since every later position is reached from this one by legal moves. The game also counts
  repetitions and ends at the move rule and the repetition rule.

  Mateless's engine is written for speed: bitboards, magic numbers, both sides in one search, each
  static test asked only after a move that can change its answer. This version leaves all of that
  out. The answers are the same, and so are the numbers of moves the search plays.

  Squares: a1 = 0, b1 = 1, ..., h8 = 63. }
unit Arbiter;

{$mode objfpc}{$H+}

interface

const
  None = -1;  // no square

type
  { The FEN letter of the man on each square, '.' when empty. }
  TBoard = array[0..63] of Char;

  TPosition = record
    Board: TBoard;
    WhiteToMove: Boolean;
    Rooks: array[0..3] of Integer;  // the rooks that may still castle: White's king side and queen side, then Black's
    EnPassant: Integer;             // the en passant square, only while a legal capture onto it exists
    Halfmove: Integer;              // plies since the last capture or pawn move
  end;

  TMove = record
    Source, Target: Integer;        // castling is the king's move onto its own rook
    Promotion: Char;                // 'q', 'r', 'b', 'n', or #0
  end;
  TMoves = array of TMove;

  { What a proof rests on, or why there is none. }
  TReason = (
    rsMaterial, rsLock, rsDomino,   // proven: by the material test, the lock detector, the Domino search
    rsMate, rsHorizon, rsBudget);   // not proven: the search met a mate, its last ply, or ran out of nodes

  TProof = record
    Proven: Boolean;                // the side can never be mated
    Reason: TReason;
    Nodes: Integer;                 // the moves the search played
  end;

  TResult = (
    rtOngoing, rtWhiteMates, rtBlackMates, rtStalemate, rtSeventyFiveMoves, rtFivefold, rtDeadPosition,
    rtWhiteOnTime, rtBlackOnTime, rtWhiteByResignation, rtBlackByResignation, rtDrawOnTime,
    rtDrawOnResignation, rtFiftyMoves, rtThreefold);

  TGame = record
    Position: TPosition;
    Outcome: TResult;                   // rtOngoing until the game ends
    Ply: Integer;                       // plies played
    Repetitions: Integer;               // how many times the position has occurred
    WhiteDownAt, BlackDownAt: Integer;  // the ply at which each side was proven unable to mate, or None
    FiftyMoves, Threefold: Boolean;     // the rules the game ends at by itself (NewGame)
    History: array of TPosition;        // the positions since the last capture or pawn move
  end;

const
  ReasonWords: array[TReason] of string = ('material', 'lock', 'domino', 'mate', 'horizon', 'budget');
  ResultWords: array[TResult] of string = (
    'ongoing', 'white checkmates', 'black checkmates', 'stalemate', '75-move rule', 'fivefold repetition',
    'dead position', 'white wins on time', 'black wins on time', 'white wins by resignation',
    'black wins by resignation', 'draw on time', 'draw on resignation', '50-move rule', 'threefold repetition');

{ Reads a FEN. Returns '', or why it is refused: syntax, kings, pawnrank, oppcheck, pawns, pieces,
  promo, captures or checks (the last five only when strict). }
function ReadFen(const fen: string; strict: Boolean; out p: TPosition): string;

{ The legal moves, by square moved from, then by square moved to, a promotion to q, r, b, n. }
function LegalMoves(const p: TPosition): TMoves;

{ The position after a legal move. }
function AfterMove(const p: TPosition; const m: TMove): TPosition;

{ The number of lines of `depth` legal moves. }
function Perft(const p: TPosition; depth: Integer): Int64;

{ Can White (white = True) or Black never be mated, whatever legal moves are played? }
function CannotBeMated(const p: TPosition; white: Boolean): TProof;

{ A game from a position. It ends by itself at the 75-move rule, or at the 50-move rule with
  fiftyMoves; and at fivefold repetition, or at threefold with threefold. }
function NewGame(const p: TPosition; fiftyMoves, threefold: Boolean): TGame;

{ Plays a move and brings the result up to date; False when it is not legal or the game is over. }
function Play(var g: TGame; const m: TMove): Boolean;

{ May the player to move claim a draw (the 50-move rule or threefold repetition)? }
function CanClaim(const g: TGame): Boolean;

{ The result if the flag of White (white = True) or Black falls now, or that side resigns. }
function Verdict(const g: TGame; white, resigns: Boolean): TResult;

implementation

uses
  Math, Lock;

const
  DominoPlies = 3;
  DominoNodes = 10;

  KnightSteps: array[0..7, 0..1] of Integer = ((1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2));
  KingSteps: array[0..7, 0..1] of Integer = ((1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1));  // odd: diagonal

{ Does the piece go by step i? A rook goes by the straight king steps, a bishop by the diagonal ones. }
function HasStep(kind: Char; i: Integer): Boolean;
begin
  Result := not ((kind = 'r') and Odd(i)) and not ((kind = 'b') and not Odd(i));
end;

{ Step i of a piece; a rook, a bishop and a queen repeat theirs. }
procedure GetStep(kind: Char; i: Integer; out df, dr: Integer);
begin
  if kind = 'n' then begin df := KnightSteps[i, 0]; dr := KnightSteps[i, 1]; end
  else begin df := KingSteps[i, 0]; dr := KingSteps[i, 1]; end;
end;

{ ---- The board ---- }

function IsOwn(man: Char; white: Boolean): Boolean;
begin
  if white then Result := man in ['A'..'Z'] else Result := man in ['a'..'z'];
end;

function KindOf(man: Char): Char; begin Result := LowerCase(man); end;  // 'N' and 'n' are both 'n'

function ManOf(kind: Char; white: Boolean): Char;  // White's 'n' is 'N'
begin
  if white then Result := UpCase(kind) else Result := kind;
end;

{ The man on a file and rank: '.' when the square is empty, ' ' off the board. }
function At(const board: TBoard; f, r: Integer): Char;
begin
  if (f >= 0) and (f < 8) and (r >= 0) and (r < 8) then Result := board[8 * r + f] else Result := ' ';
end;

function SquareOf(const board: TBoard; man: Char): Integer;
begin
  for Result := 0 to 63 do if board[Result] = man then Exit;
  Result := None;
end;

function Count(const board: TBoard; man: Char): Integer;
var
  sq: Integer;
begin
  Result := 0;
  for sq := 0 to 63 do if board[sq] = man then Inc(Result);
end;

{ The men on dark squares only; a1 is dark. }
function CountOnDark(const board: TBoard; man: Char): Integer;
var
  sq: Integer;
begin
  Result := 0;
  for sq := 0 to 63 do if (board[sq] = man) and not Odd(sq mod 8 + sq div 8) then Inc(Result);
end;

{ Does a man of White (byWhite = True) or Black attack the square? }
function Attacked(const board: TBoard; sq: Integer; byWhite: Boolean): Boolean;
var
  i, f, r, df, dr, behind: Integer;
  man, slider: Char;
begin
  if byWhite then behind := sq div 8 - 1 else behind := sq div 8 + 1;  // a white pawn attacks from one rank below
  if At(board, sq mod 8 - 1, behind) = ManOf('p', byWhite) then Exit(True);
  if At(board, sq mod 8 + 1, behind) = ManOf('p', byWhite) then Exit(True);
  for i := 0 to 7 do
  begin
    GetStep('n', i, df, dr);
    if At(board, sq mod 8 + df, sq div 8 + dr) = ManOf('n', byWhite) then Exit(True);
    GetStep('k', i, df, dr);
    f := sq mod 8 + df;
    r := sq div 8 + dr;
    if At(board, f, r) = ManOf('k', byWhite) then Exit(True);
    while At(board, f, r) = '.' do begin f := f + df; r := r + dr; end;
    man := At(board, f, r);
    if Odd(i) then slider := 'b' else slider := 'r';
    if (man = ManOf('q', byWhite)) or (man = ManOf(slider, byWhite)) then Exit(True);
  end;
  Result := False;
end;

function InCheck(const board: TBoard; white: Boolean): Boolean;
begin
  Result := Attacked(board, SquareOf(board, ManOf('k', white)), not white);
end;

{ ---- Moves ---- }

function Move(source, target: Integer; promotion: Char = #0): TMove;
begin
  Result.Source := source;
  Result.Target := target;
  Result.Promotion := promotion;
end;

{ The squares the man on `source` may move to, before asking whether its king is then in check, as a
  set: bit 0 is a1. }
function Targets(const p: TPosition; source: Integer): QWord;
var
  board: TBoard;
  white: Boolean;
  f, r, df, dr, up, i, target: Integer;
  kind, man: Char;

  procedure Add(sq: Integer);
  begin
    Targets := Targets or (QWord(1) shl sq);
  end;

begin
  Targets := 0;
  board := p.Board;
  white := p.WhiteToMove;
  kind := KindOf(board[source]);
  if kind = 'p' then
  begin
    if white then up := 1 else up := -1;
    f := source mod 8;
    r := source div 8;
    if At(board, f, r + up) = '.' then
    begin
      Add(source + 8 * up);
      if (white and (r = 1) or not white and (r = 6)) and (At(board, f, r + 2 * up) = '.') then Add(source + 16 * up);
    end;
    for i := 0 to 1 do
    begin
      df := 2 * i - 1;  // -1, then 1
      man := At(board, f + df, r + up);
      target := source + 8 * up + df;
      if IsOwn(man, not white) or ((man = '.') and (target = p.EnPassant)) then Add(target);
    end;
    Exit;
  end;
  for i := 0 to 7 do
  begin
    if not HasStep(kind, i) then Continue;
    GetStep(kind, i, df, dr);
    f := source mod 8 + df;
    r := source div 8 + dr;
    if not (kind in ['n', 'k']) then
      while At(board, f, r) = '.' do begin Add(8 * r + f); f := f + df; r := r + dr; end;
    man := At(board, f, r);
    if (man = '.') or IsOwn(man, not white) then Add(8 * r + f);
  end;
  if kind = 'k' then
    for i := 0 to 3 do
      if ((i < 2) = white) and (p.Rooks[i] <> None) then Add(p.Rooks[i]);
end;

function IsCastling(const p: TPosition; const m: TMove): Boolean;
begin
  Result := (KindOf(p.Board[m.Source]) = 'k') and IsOwn(p.Board[m.Target], p.WhiteToMove);
end;

{ The squares the king and the rook reach by castling. }
procedure Castled(king, rook: Integer; out kingTo, rookTo: Integer);
begin
  if rook > king then begin kingTo := king - king mod 8 + 6; rookTo := king - king mod 8 + 5; end
  else begin kingTo := king - king mod 8 + 2; rookTo := king - king mod 8 + 3; end;
end;

{ The board after a move. }
function MoveMen(const p: TPosition; const m: TMove): TBoard;
var
  man, rook: Char;
  kingTo, rookTo: Integer;
begin
  Result := p.Board;
  man := Result[m.Source];
  if IsCastling(p, m) then
  begin
    rook := Result[m.Target];
    Castled(m.Source, m.Target, kingTo, rookTo);
    Result[m.Source] := '.';
    Result[m.Target] := '.';
    Result[kingTo] := man;
    Result[rookTo] := rook;
    Exit;
  end;
  if (KindOf(man) = 'p') and (m.Source mod 8 <> m.Target mod 8) and (Result[m.Target] = '.') then
    Result[m.Source - m.Source mod 8 + m.Target mod 8] := '.';  // the pawn taken en passant
  Result[m.Source] := '.';
  if m.Promotion <> #0 then Result[m.Target] := ManOf(m.Promotion, p.WhiteToMove) else Result[m.Target] := man;
end;

{ May the king castle with the rook on `rook`? Between the squares the two leave and reach nothing
  else may stand, and the king may not start, pass or land on an attacked square. }
function MayCastle(const p: TPosition; king, rook: Integer): Boolean;
var
  sq, kingTo, rookTo: Integer;
  kingPath, rookPath: Boolean;
begin
  Castled(king, rook, kingTo, rookTo);
  for sq := king - king mod 8 to king - king mod 8 + 7 do
  begin
    kingPath := (sq >= Min(king, kingTo)) and (sq <= Max(king, kingTo));
    rookPath := (sq >= Min(rook, rookTo)) and (sq <= Max(rook, rookTo));
    if (kingPath or rookPath) and (p.Board[sq] <> '.') and (sq <> king) and (sq <> rook) then Exit(False);
    if kingPath and Attacked(p.Board, sq, not p.WhiteToMove) then Exit(False);
  end;
  Result := True;
end;

function IsLegal(const p: TPosition; const m: TMove): Boolean;
begin
  if IsCastling(p, m) and not MayCastle(p, m.Source, m.Target) then Exit(False);
  Result := not InCheck(MoveMen(p, m), p.WhiteToMove);
end;

function LegalMoves(const p: TPosition): TMoves;
var
  source, target, n: Integer;
  promotion: Char;
  squares: QWord;
begin
  Result := nil;
  SetLength(Result, 256);  // more than any position has
  n := 0;
  for source := 0 to 63 do
  begin
    if not IsOwn(p.Board[source], p.WhiteToMove) then Continue;
    squares := Targets(p, source);
    for target := 0 to 63 do
    begin
      if ((squares shr target) and 1 = 0) or not IsLegal(p, Move(source, target)) then Continue;
      if (KindOf(p.Board[source]) = 'p') and ((target < 8) or (target >= 56)) then
        for promotion in string('qrbn') do begin Result[n] := Move(source, target, promotion); Inc(n); end
      else
      begin
        Result[n] := Move(source, target);
        Inc(n);
      end;
    end;
  end;
  SetLength(Result, n);
end;

{ Can the side to move legally capture onto the en passant square? }
function CanCaptureEnPassant(const p: TPosition; square: Integer): Boolean;
var
  f, r: Integer;
begin
  if p.WhiteToMove then r := 4 else r := 3;  // the rank its pawns capture from
  for f := square mod 8 - 1 to square mod 8 + 1 do
    if (f <> square mod 8) and (At(p.Board, f, r) = ManOf('p', p.WhiteToMove)) and
      IsLegal(p, Move(8 * r + f, square)) then Exit(True);
  Result := False;
end;

function AfterMove(const p: TPosition; const m: TMove): TPosition;
var
  kind: Char;
  i, passed: Integer;
  kingMoved: Boolean;
begin
  kind := KindOf(p.Board[m.Source]);
  Result := p;
  Result.Board := MoveMen(p, m);
  Result.WhiteToMove := not p.WhiteToMove;
  { A castling right goes when its king moves, or its rook moves or is taken. }
  for i := 0 to 3 do
  begin
    kingMoved := (kind = 'k') and ((i < 2) = p.WhiteToMove);
    if kingMoved or (p.Rooks[i] = m.Source) or (p.Rooks[i] = m.Target) then Result.Rooks[i] := None;
  end;
  if (kind = 'p') or ((p.Board[m.Target] <> '.') and not IsCastling(p, m)) then Result.Halfmove := 0
  else Result.Halfmove := p.Halfmove + 1;
  Result.EnPassant := None;
  passed := (m.Source + m.Target) div 2;
  if (kind = 'p') and (Abs(m.Target - m.Source) = 16) and CanCaptureEnPassant(Result, passed) then
    Result.EnPassant := passed;
end;

function Perft(const p: TPosition; depth: Integer): Int64;
var
  moves: TMoves;
  m: TMove;
begin
  if depth = 0 then Exit(1);
  moves := LegalMoves(p);
  if depth = 1 then Exit(Length(moves));
  Result := 0;
  for m in moves do Result := Result + Perft(AfterMove(p, m), depth - 1);
end;

function SamePosition(const a, b: TPosition): Boolean;
var
  i: Integer;
begin
  Result := (a.Board = b.Board) and (a.WhiteToMove = b.WhiteToMove) and (a.EnPassant = b.EnPassant);
  for i := 0 to 3 do Result := Result and (a.Rooks[i] = b.Rooks[i]);
end;

{ ---- Reading a FEN ---- }

type
  TChars = set of Char;

function AllIn(const field: string; const allowed: TChars): Boolean;
var
  c: Char;
begin
  for c in field do if not (c in allowed) then Exit(False);
  Result := True;
end;

{ Cuts the next field off the text; '-' when none is left. }
function NextField(var text: string): string;
var
  n: Integer;
begin
  while (text <> '') and (text[1] in [#9..#13, ' ']) do Delete(text, 1, 1);
  n := 0;
  while (n < Length(text)) and not (text[n + 1] in [#9..#13, ' ']) do Inc(n);
  Result := Copy(text, 1, n);
  Delete(text, 1, n);
  if Result = '' then Result := '-';
end;

{ A field that must be a number or "-": its value (at most 9999), 0 for "-", or None when it is
  neither. }
function Number(const field: string): Integer;
var
  c: Char;
begin
  if field = '-' then Exit(0);
  if not AllIn(field, ['0'..'9']) then Exit(None);
  Result := 0;
  for c in field do Result := Min(10 * Result + Ord(c) - Ord('0'), 9999);
end;

{ The castling rights: KQkq (the outermost rook on that side of the king) or the files of the
  rooks (HAha). A right the board does not allow is dropped, and so is one whose king or rook
  stands on another file than the rights before it have given: both colours start alike. }
procedure ReadCastling(const field: string; var p: TPosition);
var
  c, letter, rook: Char;
  white: Boolean;
  first, king, f, rookFile, side, right, kingFile: Integer;
  rookFiles: array[0..1] of Integer = (None, None);  // king side, queen side
begin
  kingFile := None;
  if field = '-' then Exit;
  for c in field do
  begin
    white := IsOwn(c, True);
    letter := KindOf(c);
    rook := ManOf('r', white);
    if white then first := 0 else first := 56;
    king := SquareOf(p.Board, ManOf('k', white)) - first;
    if (king < 0) or (king > 7) then Continue;
    rookFile := None;
    if letter = 'k' then
    begin
      for f := king + 1 to 7 do if p.Board[first + f] = rook then rookFile := f;
    end
    else if letter = 'q' then
    begin
      for f := king - 1 downto 0 do if p.Board[first + f] = rook then rookFile := f;
    end
    else if p.Board[first + Ord(letter) - Ord('a')] = rook then rookFile := Ord(letter) - Ord('a');
    if rookFile = None then Continue;
    if rookFile > king then side := 0 else side := 1;
    if (kingFile <> None) and (kingFile <> king) then Continue;
    if (rookFiles[side] <> None) and (rookFiles[side] <> rookFile) then Continue;
    kingFile := king;
    rookFiles[side] := rookFile;
    if white then right := side else right := 2 + side;
    p.Rooks[right] := first + rookFile;
  end;
end;

function CountMen(const board: TBoard; white: Boolean): Integer;
var
  man: Char;
begin
  Result := 0;
  for man in board do if IsOwn(man, white) then Inc(Result);
end;

{ Material no game can reach: more than 8 pawns or 16 men; more men beyond the starting set than
  missing pawns could have become (a bishop never changes colour); or pawns off their files by more
  captures than the other side has lost men. '' when there is nothing of the kind. }
function MaterialProblem(const board: TBoard): string;
var
  white: Boolean;
  pawns, dark, light, extra, f, r, j: Integer;
  fewest, next: array[0..8] of Integer;
begin
  for white := True downto False do
  begin
    pawns := Count(board, ManOf('p', white));
    dark := CountOnDark(board, ManOf('b', white));
    light := Count(board, ManOf('b', white)) - dark;
    extra := Max(0, Count(board, ManOf('q', white)) - 1) + Max(0, Count(board, ManOf('r', white)) - 2)
      + Max(0, Count(board, ManOf('n', white)) - 2) + Max(0, dark - 1) + Max(0, light - 1);
    if pawns > 8 then Exit('pawns');
    if CountMen(board, white) > 16 then Exit('pieces');
    if extra > 8 - pawns then Exit('promo');
  end;
  for white := True downto False do
  begin
    { fewest[j]: the fewest file changes that bring the pawns so far, taken from the a-file to the
      h-file, from the first j starting files, one pawn from each. }
    for j := 0 to 8 do fewest[j] := 0;
    for f := 0 to 7 do
      for r := 1 to 6 do
      begin
        if At(board, f, r) <> ManOf('p', white) then Continue;
        next[0] := 99;
        for j := 1 to 8 do next[j] := Min(next[j - 1], fewest[j - 1] + Abs(f - (j - 1)));
        fewest := next;
      end;
    if fewest[8] > 16 - CountMen(board, not white) then Exit('captures');
  end;
  Result := '';
end;

type
  { A man put on a square. }
  TPut = record
    Square: Integer;
    Man: Char;
  end;

function Put(square: Integer; man: Char): TPut;
begin
  Result.Square := square;
  Result.Man := man;
end;

{ With these men put on the board, is the king of White (white = True) or Black out of check? }
function SafeWith(const board: TBoard; white: Boolean; const puts: array of TPut): Boolean;
var
  changed: TBoard;
  one: TPut;
begin
  changed := board;
  for one in puts do changed[one.Square] := one.Man;
  Result := not InCheck(changed, white);
end;

{ Did the check on the side to move come from a last move? True when some move of the other side,
  the mover, made back, leaves the king out of check. With enPassant (a square), only the two-square
  advance it records; with quiet, only moves that leave the halfmove clock running. }
function CheckExplained(const p: TPosition; enPassant: Integer; quiet: Boolean): Boolean;
var
  b: TBoard;
  white, mover, passant, promoted, isPawn: Boolean;
  pawn, taken, man, kind: Char;
  up, men, target, behind, height, i, f, r, df, dr, rook, first, kingFrom, rookFrom: Integer;
begin
  b := p.Board;
  white := p.WhiteToMove;
  mover := not white;
  pawn := ManOf('p', mover);
  if mover then up := 8 else up := -8;  // the way the mover's pawns go
  if enPassant <> None then Exit(SafeWith(b, white, [Put(enPassant - up, pawn), Put(enPassant + up, '.')]));
  men := CountMen(b, white);
  { What the last move can have taken (any man blocks a line as a knight does), a pawn taken en
    passant, and a pawn that promoted: each only if a man or a pawn is missing. }
  if (men < 16) and not quiet then taken := ManOf('n', white) else taken := '.';
  passant := (men < 16) and (Count(b, ManOf('p', white)) < 8);
  promoted := Count(b, pawn) < 8;
  Result := True;
  for target := 0 to 63 do
  begin
    man := b[target];
    kind := KindOf(man);
    if not IsOwn(man, mover) then Continue;
    behind := target - up;
    if mover then height := target div 8 else height := 7 - target div 8;  // the rank, counted from the mover's side
    isPawn := kind = 'p';
    if not quiet and ((isPawn and (height >= 2)) or (promoted and not isPawn and (kind <> 'k') and (height = 7))) then
    begin
      { a pawn's advance, or its capture (promoting on the last rank) }
      if (b[behind] = '.') and SafeWith(b, white, [Put(behind, pawn), Put(target, '.')]) then Exit;
      if isPawn and (height = 3) and (b[behind] = '.') and (b[behind - up] = '.') and
        SafeWith(b, white, [Put(behind - up, pawn), Put(target, '.')]) then Exit;
      for i := 0 to 1 do
      begin
        df := 2 * i - 1;  // -1, then 1
        if At(b, target mod 8 + df, behind div 8) <> '.' then Continue;
        if (taken <> '.') and SafeWith(b, white, [Put(behind + df, pawn), Put(target, taken)]) then Exit;
        if isPawn and passant and (height = 5) and (b[behind] = '.') and
          SafeWith(b, white, [Put(behind + df, pawn), Put(target, '.'), Put(behind, ManOf('p', white))]) then Exit;
      end;
    end;
    if isPawn then Continue;
    for i := 0 to 7 do  // a piece's move
    begin
      if not HasStep(kind, i) then Continue;
      GetStep(kind, i, df, dr);
      f := target mod 8 + df;
      r := target div 8 + dr;
      while At(b, f, r) = '.' do
      begin
        if SafeWith(b, white, [Put(8 * r + f, man), Put(target, taken)]) then Exit;
        if kind in ['n', 'k'] then Break;
        f := f + df;
        r := r + dr;
      end;
    end;
    if (kind = 'k') and (height = 0) and (target mod 8 in [2, 6]) then  // castling, from any files
    begin
      first := target - target mod 8;
      if target mod 8 = 6 then rook := target - 1 else rook := target + 1;
      if b[rook] <> ManOf('r', mover) then Continue;
      for kingFrom := first + 1 to first + 6 do
        for rookFrom := first to first + 7 do
        begin
          if (rookFrom = kingFrom) or ((rookFrom > kingFrom) <> (target mod 8 = 6)) then Continue;
          if (b[kingFrom] <> '.') and (kingFrom <> target) and (kingFrom <> rook) then Continue;
          if (b[rookFrom] <> '.') and (rookFrom <> target) and (rookFrom <> rook) then Continue;
          if SafeWith(b, white, [Put(target, '.'), Put(rook, '.'), Put(kingFrom, man), Put(rookFrom, b[rook])]) then Exit;
        end;
    end;
  end;
  Result := False;
end;

function ReadFen(const fen: string; strict: Boolean; out p: TPosition): string;
var
  text, placement, side, castling, ep, problem: string;
  c: Char;
  r, f, i, s, up, square, fullMoves: Integer;
  white: Boolean;
begin
  p := Default(TPosition);
  { the fields; those after the side to move may be missing }
  text := fen;
  placement := NextField(text);
  side := NextField(text);
  castling := NextField(text);
  ep := NextField(text);
  p.Halfmove := Number(NextField(text));
  fullMoves := Number(NextField(text));

  { the board }
  for i := 0 to 63 do p.Board[i] := '.';
  r := 7;
  f := 0;
  for c in placement do
    case c of
      '/':
        begin
          if (f <> 8) or (r = 0) then Exit('syntax');
          Dec(r);
          f := 0;
        end;
      '1'..'8': f := f + Ord(c) - Ord('0');
      'p', 'n', 'b', 'r', 'q', 'k', 'P', 'N', 'B', 'R', 'Q', 'K':
        begin
          if f > 7 then Exit('syntax');
          p.Board[8 * r + f] := c;
          Inc(f);
        end;
    else
      Exit('syntax');
    end;
  if (f <> 8) or (r <> 0) then Exit('syntax');

  { the other fields }
  if (side <> 'w') and (side <> 'b') then Exit('syntax');
  if (castling <> '-') and not AllIn(castling, ['K', 'Q', 'k', 'q', 'A'..'H', 'a'..'h']) then Exit('syntax');
  if (ep <> '-') and not ((Length(ep) = 2) and (ep[1] in ['a'..'h']) and (ep[2] in ['1'..'8'])) then Exit('syntax');
  if (p.Halfmove = None) or (fullMoves = None) then Exit('syntax');
  if (Count(p.Board, 'K') <> 1) or (Count(p.Board, 'k') <> 1) then Exit('kings');
  for i := 0 to 7 do
    if (KindOf(p.Board[i]) = 'p') or (KindOf(p.Board[56 + i]) = 'p') then Exit('pawnrank');
  white := side = 'w';
  p.WhiteToMove := white;
  p.EnPassant := None;
  for i := 0 to 3 do p.Rooks[i] := None;
  ReadCastling(castling, p);

  { The en passant square stands only behind a pawn that has just advanced two squares. }
  square := None;
  if white then up := 8 else up := -8;
  if (ep <> '-') and ((white and (ep[2] = '6')) or (not white and (ep[2] = '3'))) and (p.Halfmove = 0) then
  begin
    s := 8 * (Ord(ep[2]) - Ord('1')) + Ord(ep[1]) - Ord('a');
    if (p.Board[s] = '.') and (p.Board[s + up] = '.') and (p.Board[s - up] = ManOf('p', not white)) then square := s;
  end;

  if InCheck(p.Board, not white) then Exit('oppcheck');
  if strict then
  begin
    problem := MaterialProblem(p.Board);
    if problem <> '' then Exit(problem);
    if (square <> None) and not CheckExplained(p, square, False) then square := None;
    if (square = None) and InCheck(p.Board, white) and not ((p.Halfmove > 0) and CheckExplained(p, None, True)) then
    begin
      if not CheckExplained(p, None, False) then Exit('checks');
      p.Halfmove := 0;  // only a capture or a pawn move gives this check: the clock starts again
    end;
  end;
  if (square <> None) and CanCaptureEnPassant(p, square) then p.EnPassant := square;
  Result := '';
end;

{ ---- The three rungs ---- }

{ 1. The material test: has the side that would mate too little material to mate at all? }
function MaterialTest(const p: TPosition; white: Boolean): Boolean;
var
  mater: Boolean;
  knights, bishops, dark, ownKnights, ownBishops, ownDark: Integer;
begin
  mater := not white;
  if Count(p.Board, ManOf('q', mater)) + Count(p.Board, ManOf('r', mater)) > 0 then Exit(False);
  knights := Count(p.Board, ManOf('n', mater));
  bishops := Count(p.Board, ManOf('b', mater));
  if knights + bishops = 0 then Exit(Count(p.Board, ManOf('p', mater)) = 0);  // a king, or a king and pawns
  if Count(p.Board, 'P') + Count(p.Board, 'p') > 0 then Exit(False);
  ownKnights := Count(p.Board, ManOf('n', white));
  ownBishops := Count(p.Board, ManOf('b', white));
  if knights > 0 then  // one knight: the king must have a bishop, a knight or a rook of its own in its way
    Exit((knights = 1) and (bishops = 0) and (ownKnights + ownBishops + Count(p.Board, ManOf('r', white)) = 0));
  { bishops of one colour: the king must have a knight, or a bishop of the other colour, in its way }
  dark := CountOnDark(p.Board, ManOf('b', mater));
  ownDark := CountOnDark(p.Board, ManOf('b', white));
  if (dark > 0) and (dark < bishops) then Exit(False);
  if dark > 0 then ownDark := ownBishops - ownDark;  // now those of the other colour
  Result := (ownKnights = 0) and (ownDark = 0);
end;

{ 2. The lock detector (lock.pas), on this position. }
function LockTest(const p: TPosition; white: Boolean): Boolean;
var
  s: TPieces;
  sq: Integer;
  bit: QWord;
begin
  s := Default(TPieces);
  for sq := 0 to 63 do
  begin
    bit := QWord(1) shl sq;
    case p.Board[sq] of
      '.': ;
      'P': s.WhitePawns := s.WhitePawns or bit;
      'p': s.BlackPawns := s.BlackPawns or bit;
      'K': s.WhiteKing := s.WhiteKing or bit;
      'k': s.BlackKing := s.BlackKing or bit;
      'B': s.WhiteBishops := s.WhiteBishops or bit;
      'b': s.BlackBishops := s.BlackBishops or bit;
    else
      s.Others := s.Others or bit;  // N R Q n r q
    end;
  end;
  s.EnPassant := p.EnPassant <> None;
  Result := Lock.CannotBeMated(s, white);
end;

{ 3. The Domino search, named for the chains of forced moves it mostly follows. It remembers no
  position: within 3 plies two lines can only meet at the last one.

  Does every line from this position end without a mate, within `depth` plies? The proof counts the
  moves played so far (Nodes) and, once the search fails, says why (Reason). }
function Domino(var proof: TProof; const p: TPosition; white: Boolean; depth: Integer): Boolean;
var
  moves: TMoves;
  m: TMove;
  q: TPosition;
begin
  moves := LegalMoves(p);
  if Length(moves) = 0 then  // a mate of the side asked about; if not, a stalemate or a mate of the other side
  begin
    if not InCheck(p.Board, white) then Exit(True);
    proof.Reason := rsMate;
    Exit(False);
  end;
  if depth = 0 then
  begin
    proof.Reason := rsHorizon;
    Exit(False);
  end;
  for m in moves do
  begin
    if proof.Nodes = DominoNodes then
    begin
      proof.Reason := rsBudget;
      Exit(False);
    end;
    Inc(proof.Nodes);
    q := AfterMove(p, m);
    if MaterialTest(q, white) or LockTest(q, white) then Continue;
    if not Domino(proof, q, white, depth - 1) then Exit(False);
  end;
  Result := True;
end;

function CannotBeMated(const p: TPosition; white: Boolean): TProof;
begin
  Result.Proven := True;
  Result.Nodes := 0;
  if MaterialTest(p, white) then Result.Reason := rsMaterial
  else if LockTest(p, white) then Result.Reason := rsLock
  else
  begin
    Result.Reason := rsDomino;
    Result.Proven := Domino(Result, p, white, DominoPlies);
  end;
end;

{ ---- A game ---- }

{ How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last
  a dead position. Each side not yet proven unable to mate is asked about again. }
procedure Judge(var g: TGame);
begin
  if Length(LegalMoves(g.Position)) = 0 then
  begin
    if not InCheck(g.Position.Board, g.Position.WhiteToMove) then g.Outcome := rtStalemate
    else if g.Position.WhiteToMove then g.Outcome := rtBlackMates
    else g.Outcome := rtWhiteMates;
    Exit;
  end;
  if (g.WhiteDownAt = None) and CannotBeMated(g.Position, False).Proven then g.WhiteDownAt := g.Ply;
  if (g.BlackDownAt = None) and CannotBeMated(g.Position, True).Proven then g.BlackDownAt := g.Ply;
  if g.FiftyMoves and (g.Position.Halfmove >= 100) then g.Outcome := rtFiftyMoves
  else if g.Position.Halfmove >= 150 then g.Outcome := rtSeventyFiveMoves
  else if g.Threefold and (g.Repetitions >= 3) then g.Outcome := rtThreefold
  else if g.Repetitions >= 5 then g.Outcome := rtFivefold
  else if (g.WhiteDownAt <> None) and (g.BlackDownAt <> None) then g.Outcome := rtDeadPosition;
end;

{ Puts the position at the end of the history and counts how many times it has occurred. }
procedure Remember(var g: TGame);
var
  earlier: TPosition;
begin
  { A position before a capture or a pawn move can never come back. }
  if g.Position.Halfmove = 0 then g.History := nil;
  SetLength(g.History, Length(g.History) + 1);
  g.History[High(g.History)] := g.Position;
  g.Repetitions := 0;
  for earlier in g.History do if SamePosition(earlier, g.Position) then Inc(g.Repetitions);
end;

function NewGame(const p: TPosition; fiftyMoves, threefold: Boolean): TGame;
begin
  Result := Default(TGame);
  Result.Position := p;
  Result.Outcome := rtOngoing;
  Result.WhiteDownAt := None;
  Result.BlackDownAt := None;
  Result.FiftyMoves := fiftyMoves;
  Result.Threefold := threefold;
  Remember(Result);
  Judge(Result);
end;

function Play(var g: TGame; const m: TMove): Boolean;
var
  one: TMove;
begin
  Result := False;
  if g.Outcome <> rtOngoing then Exit;
  for one in LegalMoves(g.Position) do
    if (one.Source = m.Source) and (one.Target = m.Target) and (one.Promotion = m.Promotion) then Result := True;
  if not Result then Exit;
  g.Position := AfterMove(g.Position, m);
  Inc(g.Ply);
  Remember(g);
  Judge(g);
end;

function CanClaim(const g: TGame): Boolean;
begin
  Result := (g.Outcome = rtOngoing) and ((g.Position.Halfmove >= 100) or (g.Repetitions >= 3));
end;

function Verdict(const g: TGame; white, resigns: Boolean): TResult;
var
  opponentDownAt: Integer;
begin
  if g.Outcome <> rtOngoing then Exit(g.Outcome);
  if white then opponentDownAt := g.BlackDownAt else opponentDownAt := g.WhiteDownAt;
  if opponentDownAt <> None then  // the opponent can never mate
  begin
    if resigns then Result := rtDrawOnResignation else Result := rtDrawOnTime;
  end
  else if white then
  begin
    if resigns then Result := rtBlackByResignation else Result := rtBlackOnTime;
  end
  else
  begin
    if resigns then Result := rtWhiteByResignation else Result := rtWhiteOnTime;
  end;
end;

end.
