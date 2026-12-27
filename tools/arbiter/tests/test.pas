{ Tests mateless.pas on ../positions.tsv, ../games.tsv and ../perft.tsv:
    fpc -O3 -vw test.pas && ./test [the folder of the three files] }
program Test;

{$mode objfpc}{$H+}

uses
  SysUtils, Mateless;

type
  TLines = array of TStringArray;

var
  folder: string;
  wrong: Integer = 0;

{ One answer against the file's. }
procedure Check(const fen, what, expected, got: string);
begin
  if expected = got then Exit;
  Inc(wrong);
  if wrong <= 10 then WriteLn('wrong: ', fen, ': ', what, ': expected ', expected, ', got ', got);
end;

{ The lines of a file that are not comments, cut at their tabs. }
function ReadLines(const name: string): TLines;
var
  f: TextFile;
  line: string;
begin
  Result := nil;
  AssignFile(f, folder + '/' + name);
  Reset(f);
  while not Eof(f) do
  begin
    ReadLn(f, line);
    if (line = '') or (line[1] = '#') then Continue;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := line.Split([#9]);
  end;
  CloseFile(f);
end;

{ What was read, as the file writes it: the files of the rooks that may castle, en passant, the clock. }
function ReadAs(const p: TPosition): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to 3 do
    if (p.Castling shr i) and 1 <> 0 then
      if i < 2 then Result := Result + Chr(Ord('A') + p.CastlingRook[i] mod 8)
      else Result := Result + Chr(Ord('a') + p.CastlingRook[i] mod 8);
  if Result = '' then Result := '-';
  if p.EnPassant = cNoSquare then Result := Result + ' - '
  else Result := Result + ' ' + Chr(Ord('a') + p.EnPassant mod 8) + IntToStr(p.EnPassant div 8 + 1) + ' ';
  Result := Result + IntToStr(p.Halfmove);
end;

function ProofAs(const proof: TProof): string;
begin
  if proof.Proven <> (proof.Reason <= cRules) then Exit('proven and reason disagree');
  Result := cReasonNames[proof.Reason] + ' ' + IntToStr(proof.Moves);
end;

function Square(const m: string; i: Integer): Integer;
begin
  Result := Ord(m[i]) - Ord('a') + 8 * (Ord(m[i + 1]) - Ord('1'));
end;

{ Plays the move the file writes as e2e4 or e7e8q. }
function Play(var g: TGame; const m: string): Boolean;
var
  promotion: Integer = 0;
begin
  if Length(m) > 4 then
    case m[5] of
      'q': promotion := cQueen;
      'r': promotion := cRook;
      'b': promotion := cBishop;
      'n': promotion := cKnight;
    end;
  Result := GamePlay(g, Square(m, 1), Square(m, 3), promotion);
end;

var
  positions, games, perfts: TLines;
  f: TStringArray;
  p: TPosition;
  g: PGame;
  search: PSearch;
  moves: array[0..cMaxMoves - 1] of Integer;
  error, one, reps, claims: string;
@FULL@  moveRule: Integer;
@END@begin
  if ParamCount > 0 then folder := ParamStr(1) else folder := '..';
  search := NewSearch;

  positions := ReadLines('positions.tsv');
  for f in positions do
  begin
    error := ReadFen(f[0], f[1].StartsWith('strict'), p);
    if error <> '' then
    begin
      Check(f[0], 'read', f[2], error);
      Continue;
    end;
    Check(f[0], 'read', f[2], ReadAs(p));
    if Length(f) < 5 then Continue;
@FULL@    moveRule := 0;
    if f[1].Contains(' ') then moveRule := StrToInt(f[1].Split([' '])[1]);  // 'loose 150': asked under the 75-move rule
@END@    Check(f[0], 'White', f[3], ProofAs(CannotBeMated(search^, p, True@RULE@)));
    Check(f[0], 'Black', f[4], ProofAs(CannotBeMated(search^, p, False@RULE@)));
  end;

  games := ReadLines('games.tsv');
  for f in games do
  begin
    Check(f[0], 'read', '', ReadFen(f[0], True, p));
    g := NewGame(p, f[1].StartsWith('50'), f[1].EndsWith('3'));
    if Play(g^, 'a1a1') then Check(f[0], 'a1a1', 'refused', 'played');
    reps := IntToStr(g^.Repetitions);
    claims := IntToStr(Ord(GameCanClaim(g^)));
    if f[2] <> '-' then
      for one in f[2].Split([' ']) do
      begin
        if not Play(g^, one) then
        begin
          Check(f[0], 'move', one, 'not legal');
          Break;
        end;
        reps := reps + IntToStr(g^.Repetitions);
        claims := claims + IntToStr(Ord(GameCanClaim(g^)));
      end;
    if (g^.Result_ <> cOngoing) and (LegalMoves(g^.Position, @moves[0]) > 0) then
      if GamePlay(g^, moves[0] and 63, (moves[0] shr 6) and 63, 0) then Check(f[0], 'a move after the end', 'refused', 'played');
    Check(f[0], 'repetitions', f[3], reps);
    Check(f[0], 'claims', f[4], claims);
    Check(f[0], 'result', f[5], cResultNames[g^.Result_]);
    Check(f[0], 'White down at', f[6], IntToStr(g^.WhiteDownAt));
    Check(f[0], 'Black down at', f[7], IntToStr(g^.BlackDownAt));
    Check(f[0], 'White''s flag falls', f[8], cResultNames[GameVerdict(g^, True, False)]);
    Check(f[0], 'Black resigns', f[9], cResultNames[GameVerdict(g^, False, True)]);
    FreeGame(g);
  end;

  perfts := ReadLines('perft.tsv');
  for f in perfts do
  begin
    Check(f[0], 'read', '', ReadFen(f[0], False, p));
    Check(f[0], 'perft', f[2], IntToStr(Perft(p, StrToInt(f[1]))));
  end;

  WriteLn('pascal: ', Length(positions), ' positions, ', Length(games), ' games, ', Length(perfts), ' perfts, ', wrong, ' wrong');
  FreeSearch(search);
  if wrong > 0 then Halt(1);
end.
