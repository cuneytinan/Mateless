{ Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
  Bitboards, magic bitboards, moves made and taken back in place. A QWord is a set of squares, bit 0 = a1. }
unit Mateless;

{$mode objfpc}{$H+}{$R-}{$Q-}{$inline on}
{$WARN 5036 OFF}{$WARN 5059 OFF}{$WARN 5060 OFF}{ records filled by a call }

interface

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
  cMaxMoves = 256;
{ A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook. }
  cFlagCastle = 1;
  cFlagEnPassant = 2;
  cFlagDouble = 4;
  cFlagPromotion = 8;
{ How the side to move stands: PLAYING while it has a legal move. }
  cPlaying = 0;
  cStalemated = 1;
  cMated = 2;
  cWords = 4;
{ A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
  a new generation. A slot is generation << 16 | tag and the four words of the code. }
  cSlot = 5;
  cFirstBits = 8;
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
{ Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
  detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check. }
  cTestMaterial = 1;
  cTestLock = 2;
  cTestBoth = 3;
{ Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
  men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
  (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
  as if only the pawns stood on the board, and the king asked about helps. }
  cMaxLeft = 40;
  cLevels = 21;
  cFar = 63;
  cExactMen = 4;
  cMaxPlaces = 8192;
{ The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
  on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits. }
  cMaterKing = 7;
  cOtherKing = 0;
  cPlace = 5;
{ The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  met before, and where the static tests prove the side. }
  cDominoPlies = 3;
  cDominoMoves = 10;
  cDeepPlies = 9;
  cDeepMoves = 5000;
  cRuleMoves = 200000;
  cMaxDepth = 48;
{ What a proof rests on, or why there is none. }
  cMaterial = 0;
  cLock = 1;
  cDomino = 2;
  cStuck = 3;
  cDeep = 4;
  cRules = 5;
  cMate = 6;
  cHorizon = 7;
  cBudget = 8;
  cNothing = 9;
{ Why a FEN is refused; 0: it is read. }
  cRead = 0;
  cSyntax = 1;
  cKings = 2;
  cPawnRank = 3;
  cOpponentInCheck = 4;
  cPawns = 5;
  cPieces = 6;
  cPromoted = 7;
  cCaptures = 8;
  cChecks = 9;
{ How a game stands. }
  cOngoing = 0;
  cWhiteMates = 1;
  cBlackMates = 2;
  cStalemate = 3;
  cSeventyFiveMoves = 4;
  cFivefold = 5;
  cDeadPosition = 6;
  cWhiteOnTime = 7;
  cBlackOnTime = 8;
  cWhiteByResignation = 9;
  cBlackByResignation = 10;
  cDrawOnTime = 11;
  cDrawOnResignation = 12;
  cFiftyMoves = 13;
  cThreefold = 14;
  cMaxHistory = 160;
  cReasonNames: array[0..9] of string = (
    'material', 'lock', 'domino', 'stuck', 'deep', 'rules', 'mate', 'horizon', 'budget', ''
  );
  cResultNames: array[0..14] of string = (
    'ongoing', 'white checkmates', 'black checkmates', 'stalemate', '75-move rule', 'fivefold repetition',
    'dead position', 'white wins on time', 'black wins on time', 'white wins by resignation',
    'black wins by resignation', 'draw on time', 'draw on resignation', '50-move rule', 'threefold repetition'
  );

type
  TQWordArray = array of QWord;
  TIntegerArray = array of Integer;
  PPosition = ^TPosition;
  PRegion = ^TRegion;
  PSearch = ^TSearch;
  PGame = ^TGame;

  TPosition = record
    Bb: array[0..15] of QWord;  { the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour }
    Side: Integer;  { the side to move }
    EnPassant: Integer;  { the en passant square, only while a legal capture onto it exists }
    Halfmove: Integer;  { plies since the last capture or pawn move }
    Castling: Integer;  { rights: 1 White's king side, 2 its queen side, 4 and 8 Black's }
    Board: array[0..63] of Byte;  { the man on each square }
    RightsAt: array[0..63] of Byte;  { the rights lost when a man leaves or lands on a square }
    CastlingRook: array[0..3] of Byte;  { the square of each right's rook }
  end;

  TContext = record
    King: Integer;
    Checks: Integer;
    Evade: QWord;
    Pinned: QWord;
  end;

  TPositionSet = record
    Slots: TQWordArray;  { 1 << bits slots, with room for 1 << room }
    Spare: TQWordArray;  { the table before the last growth, for the next one }
    Bits: Integer;
    Room: Integer;
    SpareRoom: Integer;
    Generation: Integer;
    Used: Integer;
  end;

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

  TBoxes = record
    Wx: QWord;
    Bx: QWord;
    WSteps: QWord;
    BSteps: QWord;
    WkHolds: Boolean;
    BkHolds: Boolean;
  end;

  TRegion = record
    Started: Boolean;
    Wp: QWord;  { the pawns }
    Bp: QWord;
    Mater: Integer;  { helpers: how many men besides the king the side asked about has }
    Helpers: Integer;
    Kings: QWord;  { where the king asked about may stand }
    Depth: Integer;  { the tables go this many moves deep }
    Stamp: Integer;  { what is stamped lower belongs to a region before this one }
    Made: array of Integer;  { [index * 64 + square]: the stamp of the man's rows of tables }
    Reach: TQWordArray;  { [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves }
    Hits: TQWordArray;  { and what it may then attack }
    Attack: TQWordArray;  { [index * 64 + square]: what it attacks from there }
    Moves: array of Byte;  { [(index * 64 + from) * 64 + to]: the moves it needs, or FAR }
    Slot: array of Byte;  { [k * 64 + square]: the square's number in the net on k }
    Flight: array of Byte;  { [k * 9 + number]: the other way round }
    Net: TQWordArray;  { [k]: the squares of the net on k }
    Whole: array of Integer;  { [k]: the mask of them all }
    { [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront }
    FrontAt: array of Integer;
    Fronts: array of Integer;  { lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1 }
    FirstFront: Integer;
    FrontsUsed: Integer;
    FrontsSize: Integer;
    { the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come }
    Places: TQWordArray;
    PlaceSlots: array of Integer;  { their hash table: firstPlace + number, or less for a free slot }
    FirstPlace: Integer;
    PlacesUsed: Integer;
    PlacesSize: Integer;
    GapAt: array of Integer;  { [placement * 64 + k]: where in gaps the list for a mate on k begins }
    Gaps: array of Integer;  { lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1 }
    GapsUsed: Integer;
    GapsSize: Integer;
  end;

  TClock = record
    Regions: array[0..1] of TRegion;  { the last region of each mater: 0 Black, 1 White }
    Region: PRegion;
    MaterIndex: array[0..15] of Integer;  { the men on the board now, but the pawns }
    MaterSquare: array[0..15] of Integer;
    MaterMen: Integer;
    HelperIndex: array[0..15] of Integer;
    HelperSquare: array[0..15] of Integer;
    Helpers: Integer;
    King: Integer;
    Pushes: array[0..1] of QWord;  { by colour: where its pawns can step, what they attack, the pawns worth taking }
    PawnsHit: array[0..1] of QWord;
    Prey: array[0..1] of QWord;
    PawnTakes: array[0..1] of Boolean;  { can one of its pawns take a pawn; is a man worth taking }
    Victim: array[0..15] of Boolean;
    Found: array[0..255] of Integer;  { the list being made; no way of this many moves or more can add to it }
    FoundCount: Integer;
    Limit: Integer;
    Front: array[0..15] of Integer;  { the men's fronts, and all that the men from each on can cover }
    Beyond: array[0..16] of Integer;
  end;

  TSearch = record
    Position: TPosition;
    Code: array[0..3] of QWord;  { of the position a search stands at }
    Seen: TPositionSet;
    Flagged: Integer;  { one side: the search's budget left and why it failed }
    Budget: Integer;
    Failure: Integer;
    Budgets: array[0..1] of Integer;  { both sides at once: the same for each, and the sides whose search failed }
    Failures: array[0..1] of Integer;
    Dead: Integer;
    Drawn: TPositionSet;  { the positions where the repetition rule ends the game }
    UseDrawn: Boolean;  { are there any; does the search running now stop at them }
    HeedDrawn: Boolean;
    Clock: TClock;
    RulePosition: TPosition;  { the search under a move rule }
    RuleSeen: TPositionSet;  { positions met, with their clocks; exits proven }
    RuleDead: TPositionSet;
    RuleTargets: array[0..767] of QWord;
    RuleFrom: array[0..767] of Integer;
    RuleFlagged: Integer;
    RuleBudget: Integer;
    RuleFailure: Integer;
    MoveRule: Integer;
    Bounded: Boolean;  { no castling rights left }
    Moves: Integer;  { the moves played for the last answer }
  end;

  TProof = record
    Proven: Boolean;
    Reason: Integer;
    Moves: Integer;
  end;

  TGame = record
    Position: TPosition;
    Result_: Integer;  { ONGOING until the game ends }
    Ply: Integer;  { plies played }
    Repetitions: Integer;  { how many times the position has occurred }
    WhiteDownAt: Integer;  { the ply at which each side was proven unable to mate, or -1 }
    BlackDownAt: Integer;
    FiftyMoves: Boolean;  { the rules it ends at by itself }
    Threefold: Boolean;
    History: array[0..639] of QWord;  { the codes of the positions since the last capture or pawn move }
    Length: Integer;
    PassantBefore: Boolean;  { of the position before: did an en passant capture stand, a pawn's check? }
    CheckBefore: Boolean;
    Search: PSearch;
  end;

{ Why ReadFen refuses a FEN: 'syntax', 'kings', 'pawnrank', 'oppcheck', 'pawns', 'pieces', 'promo', 'captures' or
  'checks' (the last five only when strict); '' when it is read. }
function ReadFen(const fen: string; strict: Boolean; out p: TPosition): string;

{ Writes the legal moves, each from or to shl 6 or flags shl 12 (a promotion once), into into[0..cMaxMoves - 1]; how many. }
function LegalMoves(constref p: TPosition; into: PInteger): Integer;

{ The number of lines of depth legal moves. p is the same again at the end. }
function Perft(var p: TPosition; depth: Integer): QWord;

{ The memory of the searches: one for each thread, for any number of questions. FreeSearch gives it back. }
function NewSearch: PSearch;
procedure FreeSearch(s: PSearch);

{ Can White (white = True) or Black never be mated from p, whatever legal moves are played? moveRule: 0, or the plies
  without a capture or a pawn move at which the game ends by itself (150 or 100). }
function CannotBeMated(var s: TSearch; constref p: TPosition; white: Boolean; moveRule: Integer): TProof;

{ Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with fiftyMoves
  and at threefold repetition with threefold; and at a dead position. FreeGame when it is over. }
function NewGame(constref p: TPosition; fiftyMoves, threefold: Boolean): PGame;
procedure FreeGame(g: PGame);

{ Plays a move (castling: the king onto its own rook; promotion: cQueen, cRook, cBishop, cKnight or 0) and brings the
  result up to date; False when it is not legal or the game is over. }
function GamePlay(var g: TGame; source, target, promotion: Integer): Boolean;

{ May the player to move claim a draw (the 50-move rule or threefold repetition)? }
function GameCanClaim(constref g: TGame): Boolean;

{ The result if the flag of White (white = True) or Black falls now, or that side resigns. }
function GameVerdict(constref g: TGame; white, resigns: Boolean): Integer;

implementation

uses
  SysUtils;

{ ==== 1. Pieces, colours, squares ==== }

const
  cPromotions: array[0..3] of Byte = (
    cQueen, cRook, cBishop, cKnight
  );
{ ==== 2. Bitboards ==== }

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

var
  gKnightFrom: array[0..63] of QWord;
var
  gKingFrom: array[0..63] of QWord;
var
  gWhitePawnFrom: array[0..63] of QWord;
var
  gBlackPawnFrom: array[0..63] of QWord;
var  { [a << 6 | b]: the squares strictly between a and b on one line }
  gBetween: array[0..4095] of QWord;
var  { the whole line through a and b }
  gLineOf: array[0..4095] of QWord;
var
  gRookMask: array[0..63] of QWord;
var
  gBishopMask: array[0..63] of QWord;
var
  gRookShift: array[0..63] of Integer;
var
  gBishopShift: array[0..63] of Integer;
var
  gRookAt: array[0..63] of Integer;
var
  gBishopAt: array[0..63] of Integer;
var  { the magic bitboards' attack sets, rooks and bishops }
  gSliderFrom: array[0..107647] of QWord;
var  { on an empty board }
  gRookOpen: array[0..63] of QWord;
var
  gBishopOpen: array[0..63] of QWord;
var  { how many bits a number below 512 has }
  gBitsIn: array[0..511] of Byte;
var
  gTablesBuilt: Boolean = False;
const
  cRookMagic: array[0..63] of QWord = (
    QWord($1080004008801020), QWord($0840092002C03000), QWord($1900200010400900), QWord($0880100008000480),
    QWord($4200100420080200), QWord($8100020100080400), QWord($0200040110886200), QWord($0200008040220411),
    QWord($0404800084400220), QWord($0000401000402000), QWord($0086001081220440), QWord($0408800800100280),
    QWord($000A001201040820), QWord($8848800200840080), QWord($4001000100040200), QWord($0442000102105084),
    QWord($9080010020804100), QWord($0040404000201009), QWord($0000808010002009), QWord($2200090021D00100),
    QWord($0008008008040080), QWord($0004004002010040), QWord($0011040008015042), QWord($00000A0001768104),
    QWord($0000800080204009), QWord($2010004140002001), QWord($9800200280100080), QWord($1000100080080080),
    QWord($0442000A00049020), QWord($2100040080020080), QWord($0800120400900148), QWord($0010040A00128541),
    QWord($2800804000800030), QWord($1010002000400041), QWord($4000200011004100), QWord($0610008410800800),
    QWord($0400802402800800), QWord($C100020080800400), QWord($0002000802000401), QWord($0182085882000401),
    QWord($0220204000808000), QWord($2860100040024022), QWord($0001002004110040), QWord($99101042000A0020),
    QWord($0004080004008080), QWord($0010040002008080), QWord($2012004881020004), QWord($8300842444820011),
    QWord($0088403882010200), QWord($0820400080210100), QWord($0110910040A00300), QWord($0801100280080480),
    QWord($0242009008200600), QWord($1002000489500200), QWord($0040800200010080), QWord($0091800041000080),
    QWord($0000209300488001), QWord($04C1002414824001), QWord($020020000B001041), QWord($7000100004200901),
    QWord($8002002004100802), QWord($30010002084C0007), QWord($0888221800813004), QWord($4000002840840112)
  );
const
  cBishopMagic: array[0..63] of QWord = (
    QWord($A010041108003100), QWord($006082020A002900), QWord($6810010619200000), QWord($08281A0520000408),
    QWord($0001104001000400), QWord($0018901008048400), QWord($00040A0210245280), QWord($000200210808A402),
    QWord($9140048410821200), QWord($0800091010820041), QWord($20504804832202C0), QWord($0100091401081000),
    QWord($8021011140000012), QWord($0810020804450400), QWord($208B0542109008A2), QWord($0080084A08040204),
    QWord($0040E2A80811244C), QWord($2505022008008108), QWord($0430220100420040), QWord($010A040420220040),
    QWord($1105000290400000), QWord($0093001200822120), QWord($4000A62048043004), QWord($280120048A015004),
    QWord($006090002A020814), QWord($44042000240800D0), QWord($01102800040A4400), QWord($1004080080220040),
    QWord($0001001011004024), QWord($0010044000805040), QWord($0914041200820100), QWord($0004821012821480),
    QWord($0024040500C05021), QWord($0088611002080200), QWord($0116080A00040020), QWord($4000020080080080),
    QWord($2450450140840040), QWord($0000880201484100), QWord($0222020404020092), QWord($8081110600002E00),
    QWord($2842101105000801), QWord($1100809008001025), QWord($00020202221C0400), QWord($0422014022009020),
    QWord($0210046102100C00), QWord($C004008082029102), QWord($00AA461801101200), QWord($0404080080201108),
    QWord($020542108C205002), QWord($0410544804100100), QWord($0040910841100000), QWord($0400200042021100),
    QWord($00004204850400C0), QWord($0200100410A42102), QWord($1040020801210102), QWord($0805040410420000),
    QWord($2884804130100200), QWord($800C262201242000), QWord($1058000194108800), QWord($0014221054420204),
    QWord($0104000012A02200), QWord($0200881003300100), QWord($0140400202840100), QWord($0402020801010201)
  );
function RookFrom(sq: Integer; occ: QWord): QWord; inline;
begin
  Exit(gSliderFrom[gRookAt[sq] + Integer(((occ and gRookMask[sq]) * cRookMagic[sq]) shr gRookShift[sq])]);
end;

function BishopFrom(sq: Integer; occ: QWord): QWord; inline;
begin
  Exit(gSliderFrom[gBishopAt[sq] + Integer(((occ and gBishopMask[sq]) * cBishopMagic[sq]) shr gBishopShift[sq])]);
end;

function SlidersOn(sq: Integer; occ: QWord; bishops: QWord; rooks: QWord): QWord; inline;
begin
  Exit((BishopFrom(sq, occ) and bishops) or (RookFrom(sq, occ) and rooks));
end;

function SnipersOn(sq: Integer; bishops: QWord; rooks: QWord): QWord; inline;
begin
  Exit((gBishopOpen[sq] and bishops) or (gRookOpen[sq] and rooks));
end;

function SquaresBetween(a: Integer; b: Integer): QWord; inline;
begin
  Exit(gBetween[(a shl 6) or b]);
end;

function LineThrough(a: Integer; b: Integer): QWord; inline;
begin
  Exit(gLineOf[(a shl 6) or b]);
end;

function OnBoard(file2: Integer; rank: Integer): Boolean;
begin
  Exit((file2 >= 0) and (file2 < 8) and (rank >= 0) and (rank < 8));
end;

function Ray(sq: Integer; df: Integer; dr: Integer; occ: QWord): QWord;
var
  w, b: QWord;
  f, r: Integer;
begin
  w := 0;
  f := (sq and 7) + df;
  r := (sq shr 3) + dr;
  while OnBoard(f, r) do
  begin
    b := Bit(8 * r + f);
    w := w or b;
    if (occ and b) <> 0 then
    begin
      Break;
    end;
    Inc(f, df);
    Inc(r, dr);
  end;
  Exit(w);
end;

function RookRays(sq: Integer; occ: QWord): QWord;
begin
  Exit(Ray(sq, 1, 0, occ) or Ray(sq, -1, 0, occ) or Ray(sq, 0, 1, occ) or Ray(sq, 0, -1, occ));
end;

function BishopRays(sq: Integer; occ: QWord): QWord;
begin
  Exit(Ray(sq, 1, 1, occ) or Ray(sq, 1, -1, occ) or Ray(sq, -1, 1, occ) or Ray(sq, -1, -1, occ));
end;

function FillMagic(sq: Integer; rook: Boolean; at2: Integer): Integer;
var
  fileEnds, rankEnds, edges, t1, mask, magic, occ, set2: QWord;
  bits, size, i, slot: Integer;
begin
  fileEnds := cRank1 or cRank8;
  rankEnds := cFileA or cFileH;
  edges := (fileEnds and (not (cRank1 shl (sq and 56)))) or (rankEnds and (not (cFileA shl (sq and 7))));
  if rook then
  begin
    t1 := RookRays(sq, 0);
  end
  else
  begin
    t1 := BishopRays(sq, 0);
  end;
  mask := t1 and (not edges);
  if rook then
  begin
    magic := cRookMagic[sq];
  end
  else
  begin
    magic := cBishopMagic[sq];
  end;
  occ := 0;
  bits := Integer(PopCnt(mask));
  size := 1 shl bits;
  for i := 0 to size - 1 do
  begin
    if rook then
    begin
      set2 := RookRays(sq, occ);
    end
    else
    begin
      set2 := BishopRays(sq, occ);
    end;
    slot := at2 + Integer((occ * magic) shr (64 - bits));
    if (gSliderFrom[slot] <> 0) and (gSliderFrom[slot] <> set2) then
    begin
      raise Exception.Create('a magic number is wrong');
    end;
    gSliderFrom[slot] := set2;
    occ := (occ - mask) and mask;
  end;
  if rook then
  begin
    gRookMask[sq] := mask;
    gRookShift[sq] := 64 - bits;
    gRookAt[sq] := at2;
  end
  else
  begin
    gBishopMask[sq] := mask;
    gBishopShift[sq] := 64 - bits;
    gBishopAt[sq] := at2;
  end;
  Exit(at2 + size);
end;

procedure BuildTables;
var
  at2, i, sq, a, b2: Integer;
  b, one, two, ab: QWord;
begin
  if gTablesBuilt then
  begin
    Exit;
  end;
  at2 := 0;
  for i := 1 to 512 - 1 do
  begin
    gBitsIn[i] := Byte(gBitsIn[i shr 1] + (i and 1));
  end;
  for sq := 0 to 64 - 1 do
  begin
    b := Bit(sq);
    one := Sideways(b);
    two := Sideways2(b);
    gKnightFrom[sq] := (one shl 16) or (one shr 16) or (two shl 8) or (two shr 8);
    gKingFrom[sq] := Zone(b) and (not b);
    gWhitePawnFrom[sq] := Sideways(b shl 8);
    gBlackPawnFrom[sq] := Sideways(b shr 8);
  end;
  for sq := 0 to 64 - 1 do
  begin
    at2 := FillMagic(sq, True, at2);
  end;
  for sq := 0 to 64 - 1 do
  begin
    at2 := FillMagic(sq, False, at2);
  end;
  for sq := 0 to 64 - 1 do
  begin
    gRookOpen[sq] := RookFrom(sq, 0);
    gBishopOpen[sq] := BishopFrom(sq, 0);
  end;
  for a := 0 to 64 - 1 do
  begin
    for b2 := 0 to 64 - 1 do
    begin
      ab := Bit(a) or Bit(b2);
      if (gRookOpen[a] and Bit(b2)) <> 0 then
      begin
        gBetween[(a shl 6) or b2] := RookFrom(a, ab) and RookFrom(b2, ab);
        gLineOf[(a shl 6) or b2] := (gRookOpen[a] and gRookOpen[b2]) or ab;
      end;
      if (gBishopOpen[a] and Bit(b2)) <> 0 then
      begin
        gBetween[(a shl 6) or b2] := BishopFrom(a, ab) and BishopFrom(b2, ab);
        gLineOf[(a shl 6) or b2] := (gBishopOpen[a] and gBishopOpen[b2]) or ab;
      end;
    end;
  end;
  gTablesBuilt := True;
end;

{ ==== 3. The position ==== }

function Men(constref p: TPosition; man: Integer): QWord; inline;
begin
  Exit(p.Bb[man]);
end;

function Occupied(constref p: TPosition): QWord; inline;
begin
  Exit(p.Bb[cWhite] or p.Bb[cBlack]);
end;

function KingSquare(constref p: TPosition; colour: Integer): Integer; inline;
begin
  Exit(Integer(BsfQWord(p.Bb[colour or cKing])));
end;

procedure CopyPosition(var target: TPosition; constref source: TPosition);
var
  i: Integer;
begin
  target.Side := source.Side;
  target.EnPassant := source.EnPassant;
  target.Halfmove := source.Halfmove;
  target.Castling := source.Castling;
  for i := 0 to 16 - 1 do
  begin
    target.Bb[i] := source.Bb[i];
  end;
  for i := 0 to 64 - 1 do
  begin
    target.Board[i] := source.Board[i];
  end;
  for i := 0 to 64 - 1 do
  begin
    target.RightsAt[i] := source.RightsAt[i];
  end;
  for i := 0 to 4 - 1 do
  begin
    target.CastlingRook[i] := source.CastlingRook[i];
  end;
end;

{ ==== 4. Attacks ==== }

function AttackedBy(constref p: TPosition; sq: Integer; by: Integer; occ: QWord): Boolean;
var
  pawn, queens, rooks, bishops: QWord;
begin
  if by = cWhite then
  begin
    pawn := gBlackPawnFrom[sq];
  end
  else
  begin
    pawn := gWhitePawnFrom[sq];
  end;
  if (pawn and Men(p, by or cPawn)) <> 0 then
  begin
    Exit(True);
  end;
  if (gKnightFrom[sq] and Men(p, by or cKnight)) <> 0 then
  begin
    Exit(True);
  end;
  if (gKingFrom[sq] and Men(p, by or cKing)) <> 0 then
  begin
    Exit(True);
  end;
  queens := Men(p, by or cQueen);
  rooks := Men(p, by or cRook) or queens;
  bishops := Men(p, by or cBishop) or queens;
  if ((gRookOpen[sq] and rooks) <> 0) and ((RookFrom(sq, occ) and rooks) <> 0) then
  begin
    Exit(True);
  end;
  Exit(((gBishopOpen[sq] and bishops) <> 0) and ((BishopFrom(sq, occ) and bishops) <> 0));
end;

function InCheck(constref p: TPosition): Boolean;
begin
  Exit(AttackedBy(p, KingSquare(p, p.Side), p.Side xor cWhite, Occupied(p)));
end;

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
  while r <> 0 do
  begin
    a := a or RookFrom(Integer(BsfQWord(r)), occ);
    r := r and (r - 1);
  end;
  b := bb[by or cBishop] or bb[by or cQueen];
  while b <> 0 do
  begin
    a := a or BishopFrom(Integer(BsfQWord(b)), occ);
    b := b and (b - 1);
  end;
  Exit(a);
end;

function EnPassantLegal(constref p: TPosition; source: Integer; target: Integer): Boolean;
var
  us, them, king: Integer;
  captured, occ, pawn, queens: QWord;
begin
  us := p.Side;
  them := us xor cWhite;
  king := KingSquare(p, us);
  captured := Bit(target xor 8);
  occ := (Occupied(p) and (not Bit(source)) and (not captured)) or Bit(target);
  if us = cWhite then
  begin
    pawn := gWhitePawnFrom[king];
  end
  else
  begin
    pawn := gBlackPawnFrom[king];
  end;
  if (pawn and Men(p, them or cPawn) and (not captured)) <> 0 then
  begin
    Exit(False);
  end;
  if (gKnightFrom[king] and Men(p, them or cKnight)) <> 0 then
  begin
    Exit(False);
  end;
  queens := Men(p, them or cQueen);
  if (RookFrom(king, occ) and (Men(p, them or cRook) or queens)) <> 0 then
  begin
    Exit(False);
  end;
  Exit((BishopFrom(king, occ) and (Men(p, them or cBishop) or queens)) = 0);
end;

function CanCaptureEnPassant(constref p: TPosition; sq: Integer): Boolean;
var
  t2, w: QWord;
begin
  if p.Side = cWhite then
  begin
    t2 := gBlackPawnFrom[sq];
  end
  else
  begin
    t2 := gWhitePawnFrom[sq];
  end;
  w := t2 and Men(p, p.Side or cPawn);
  while w <> 0 do
  begin
    if EnPassantLegal(p, Integer(BsfQWord(w)), sq) then
    begin
      Exit(True);
    end;
    w := w and (w - 1);
  end;
  Exit(False);
end;

{ ==== 5. Legal moves ==== }

procedure Look(constref p: TPosition; var c: TContext); inline;
var
  us, them, king, s: Integer;
  occ, queens, rooks, bishops, pawn, check, pinned, snipers, onLine: QWord;
begin
  us := p.Side;
  them := us xor cWhite;
  king := KingSquare(p, us);
  occ := Occupied(p);
  queens := Men(p, them or cQueen);
  rooks := Men(p, them or cRook) or queens;
  bishops := Men(p, them or cBishop) or queens;
  if us = cWhite then
  begin
    pawn := gWhitePawnFrom[king];
  end
  else
  begin
    pawn := gBlackPawnFrom[king];
  end;
  check := (gKnightFrom[king] and Men(p, them or cKnight)) or (pawn and Men(p, them or cPawn));
  pinned := 0;
  snipers := (gRookOpen[king] and rooks) or (gBishopOpen[king] and bishops);
  while snipers <> 0 do  { sliders on a line with the king: a check, or a pin when one man stands between }
  begin
    s := Integer(BsfQWord(snipers));
    onLine := gBetween[(king shl 6) or s] and occ;
    snipers := snipers and (snipers - 1);
    if onLine = 0 then
    begin
      check := check or Bit(s);
    end
    else if not Several(onLine) then
    begin
      pinned := pinned or (onLine and Men(p, us));
    end;
  end;
  c.King := king;
  c.Pinned := pinned;
  if check = 0 then
  begin
    c.Checks := 0;
  end
  else if Several(check) then
  begin
    c.Checks := 2;
  end
  else
  begin
    c.Checks := 1;
  end;
  if check = 0 then
  begin
    c.Evade := cAll;
  end
  else if Several(check) then
  begin
    c.Evade := 0;
  end
  else
  begin
    c.Evade := gBetween[(king shl 6) or Integer(BsfQWord(check))] or check;
  end;
end;

function CastlingOpen(occ: QWord; king: Integer; rook: Integer): Boolean;
var
  rank, t3, kingTo, t4, rookTo: Integer;
  way: QWord;
begin
  rank := king and 56;
  if rook > king then
  begin
    t3 := 6;
  end
  else
  begin
    t3 := 2;
  end;
  kingTo := rank or t3;
  if rook > king then
  begin
    t4 := 5;
  end
  else
  begin
    t4 := 3;
  end;
  rookTo := rank or t4;
  way := gBetween[(king shl 6) or kingTo] or gBetween[(rook shl 6) or rookTo] or Bit(kingTo) or Bit(rookTo);
  Exit((way and occ and (not Bit(king)) and (not Bit(rook))) = 0);
end;

function CastlingSafe(constref p: TPosition; king: Integer; rook: Integer; attacks: QWord): Boolean;
var
  them, rank, t5, kingTo, t6, rookTo: Integer;
  after: QWord;
begin
  them := p.Side xor cWhite;
  rank := king and 56;
  if rook > king then
  begin
    t5 := 6;
  end
  else
  begin
    t5 := 2;
  end;
  kingTo := rank or t5;
  if rook > king then
  begin
    t6 := 5;
  end
  else
  begin
    t6 := 3;
  end;
  rookTo := rank or t6;
  if ((gBetween[(king shl 6) or kingTo] or Bit(kingTo)) and attacks) <> 0 then
  begin
    Exit(False);
  end;
  { the rook may have stood in a rook's way }
  after := (Occupied(p) and (not Bit(king)) and (not Bit(rook))) or Bit(kingTo) or Bit(rookTo);
  Exit((RookFrom(kingTo, after) and (Men(p, them or cRook) or Men(p, them or cQueen))) = 0);
end;

function KingTargets(constref p: TPosition; constref c: TContext): QWord;
var
  us, king, first, i, rook: Integer;
  occ, targets, castles, attacks: QWord;
begin
  us := p.Side;
  king := c.King;
  occ := Occupied(p);
  targets := gKingFrom[king] and (not Men(p, us));
  castles := 0;
  if (p.Castling <> 0) and (c.Checks = 0) then
  begin
    if us = cWhite then
    begin
      first := 0;
    end
    else
    begin
      first := 2;
    end;
    for i := first to first + 2 - 1 do
    begin
      if (((p.Castling shr i) and 1) <> 0) and CastlingOpen(occ, king, p.CastlingRook[i]) then
      begin
        castles := castles or Bit(p.CastlingRook[i]);
      end;
    end;
  end;
  if (targets or castles) = 0 then
  begin
    Exit(0);
  end;
  attacks := AttacksOf(@p.Bb[0], us xor cWhite, occ and (not Bit(king)));
  targets := targets and (not attacks);
  while castles <> 0 do
  begin
    rook := Integer(BsfQWord(castles));
    castles := castles and (castles - 1);
    if CastlingSafe(p, king, rook, attacks) then
    begin
      targets := targets or Bit(rook);
    end;
  end;
  Exit(targets);
end;

function TargetsOf(constref p: TPosition; source: Integer; constref c: TContext): QWord; inline;
var
  kind, us: Integer;
  allowed, empty, one, t7, two, hits, targets: QWord;
  white: Boolean;
begin
  kind := p.Board[source] and 7;
  us := p.Side;
  if kind = cKing then
  begin
    Exit(KingTargets(p, c));
  end;
  allowed := c.Evade;
  if (c.Pinned and Bit(source)) <> 0 then
  begin
    allowed := allowed and gLineOf[(c.King shl 6) or source];
  end;
  if kind = cPawn then
  begin
    white := us = cWhite;
    empty := not Occupied(p);
    one := Ahead(Bit(source), white) and empty;
    if white then
    begin
      t7 := cRank3;
    end
    else
    begin
      t7 := cRank6;
    end;
    two := Ahead(one and t7, white) and empty;
    if white then
    begin
      hits := gWhitePawnFrom[source];
    end
    else
    begin
      hits := gBlackPawnFrom[source];
    end;
    targets := (one or two or (hits and Men(p, us xor cWhite))) and allowed;
    if (p.EnPassant <> cNoSquare) and ((hits and Bit(p.EnPassant)) <> 0) and EnPassantLegal(p, source, p.EnPassant) then
    begin
      targets := targets or Bit(p.EnPassant);
    end;
    Exit(targets);
  end;
  allowed := allowed and (not Men(p, us));
  if kind = cKnight then
  begin
    Exit(gKnightFrom[source] and allowed);
  end;
  if kind = cBishop then
  begin
    Exit(BishopFrom(source, Occupied(p)) and allowed);
  end;
  if kind = cRook then
  begin
    Exit(RookFrom(source, Occupied(p)) and allowed);
  end;
  Exit((RookFrom(source, Occupied(p)) or BishopFrom(source, Occupied(p))) and allowed);
end;

function FlagsOf(constref p: TPosition; kind: Integer; source: Integer; target: Integer): Integer; inline;
begin
  if kind = cPawn then
  begin
    if target = p.EnPassant then
    begin
      Exit(cFlagEnPassant);
    end;
    if (target = source + 16) or (source = target + 16) then
    begin
      Exit(cFlagDouble);
    end;
    if (target < 8) or (target > 55) then
    begin
      Exit(cFlagPromotion);
    end;
    Exit(0);
  end;
  if (kind = cKing) and ((Men(p, p.Side) and Bit(target)) <> 0) then
  begin
    Exit(cFlagCastle);
  end;
  Exit(0);
end;

function StuckPawns(constref p: TPosition): QWord; inline;
var
  empty, enemies, free: QWord;
begin
  if p.EnPassant <> cNoSquare then
  begin
    Exit(0);
  end;
  empty := not Occupied(p);
  enemies := Men(p, p.Side xor cWhite);
  if p.Side = cWhite then
  begin
    free := (empty shr 8) or Sideways(enemies shr 8);
  end
  else
  begin
    free := (empty shl 8) or Sideways(enemies shl 8);
  end;
  Exit(Men(p, p.Side or cPawn) and (not free));
end;

function WriteMoves(constref p: TPosition; into: PInteger; at2: Integer): Integer;
var
  c: TContext;
  n, source, kind, target: Integer;
  own, targets: QWord;
begin
  Look(p, c);
  n := at2;
  own := Men(p, p.Side) and (not StuckPawns(p));
  while own <> 0 do
  begin
    source := Integer(BsfQWord(own));
    kind := p.Board[source] and 7;
    targets := TargetsOf(p, source, c);
    own := own and (own - 1);
    while targets <> 0 do
    begin
      target := Integer(BsfQWord(targets));
      targets := targets and (targets - 1);
      into[n] := source or (target shl 6) or (FlagsOf(p, kind, source, target) shl 12);
      Inc(n);
    end;
  end;
  Exit(n - at2);
end;

function LegalMoves(constref p: TPosition; into: PInteger): Integer;
begin
  Exit(WriteMoves(p, into, 0));
end;

function CountMoves(constref p: TPosition): Integer;
var
  c: TContext;
  n, source: Integer;
  own, pawns, empty, enemies, last, one, t8, two, up, left, right, targets: QWord;
  white: Boolean;
begin
  Look(p, c);
  n := 0;
  own := Men(p, p.Side);
  pawns := Men(p, p.Side or cPawn) and (not c.Pinned);
  if p.EnPassant = cNoSquare then  { the pawns that are not pinned, all at once }
  begin
    white := p.Side = cWhite;
    empty := not Occupied(p);
    enemies := Men(p, p.Side xor cWhite);
    if white then
    begin
      last := cRank8;
    end
    else
    begin
      last := cRank1;
    end;
    one := Ahead(pawns, white) and empty;
    if white then
    begin
      t8 := cRank3;
    end
    else
    begin
      t8 := cRank6;
    end;
    two := Ahead(one and t8, white) and empty and c.Evade;
    up := Ahead(pawns, white);
    left := (up shr 1) and (not cFileH) and enemies and c.Evade;
    right := (up shl 1) and (not cFileA) and enemies and c.Evade;
    one := one and c.Evade;
    n := Integer(PopCnt(one)) + Integer(PopCnt(two)) + Integer(PopCnt(left)) + Integer(PopCnt(right));
    if ((one or left or right) and last) <> 0 then
    begin
      Inc(n, 3 * (Integer(PopCnt(one and last)) + Integer(PopCnt(left and last)) + Integer(PopCnt(right and last))));
    end;
    own := own and (not pawns);
  end;
  while own <> 0 do
  begin
    source := Integer(BsfQWord(own));
    targets := TargetsOf(p, source, c);
    own := own and (own - 1);
    Inc(n, Integer(PopCnt(targets)));
    if (p.Board[source] and 7) = cPawn then
    begin
      Inc(n, 3 * Integer(PopCnt(targets and (cRank1 or cRank8))));
    end;
  end;
  Exit(n);
end;

function Standing(constref p: TPosition): Integer;
var
  c: TContext;
  us: Integer;
  own, occ, free, pawns, w, rest: QWord;
begin
  Look(p, c);
  us := p.Side;
  own := Men(p, us);
  occ := Occupied(p);
  if c.Checks = 0 then  { out of check, any move of a man that is not pinned will do: no attack map needed }
  begin
    free := not c.Pinned;
    pawns := Men(p, us or cPawn) and free;
    if (Ahead(pawns, us = cWhite) and (not occ)) <> 0 then
    begin
      Exit(cPlaying);
    end;
    w := Men(p, us or cKnight) and free;
    while w <> 0 do
    begin
      if (gKnightFrom[Integer(BsfQWord(w))] and (not own)) <> 0 then
      begin
        Exit(cPlaying);
      end;
      w := w and (w - 1);
    end;
    w := (Men(p, us or cBishop) or Men(p, us or cQueen)) and free;
    while w <> 0 do
    begin
      if (BishopFrom(Integer(BsfQWord(w)), occ) and (not own)) <> 0 then
      begin
        Exit(cPlaying);
      end;
      w := w and (w - 1);
    end;
    w := (Men(p, us or cRook) or Men(p, us or cQueen)) and free;
    while w <> 0 do
    begin
      if (RookFrom(Integer(BsfQWord(w)), occ) and (not own)) <> 0 then
      begin
        Exit(cPlaying);
      end;
      w := w and (w - 1);
    end;
  end;
  if KingTargets(p, c) <> 0 then
  begin
    Exit(cPlaying);
  end;
  if (c.Checks = 2) and (p.EnPassant = cNoSquare) then
  begin
    Exit(cMated);
  end;
  rest := own and (not StuckPawns(p)) and (not Bit(c.King));
  while rest <> 0 do
  begin
    if TargetsOf(p, Integer(BsfQWord(rest)), c) <> 0 then
    begin
      Exit(cPlaying);
    end;
    rest := rest and (rest - 1);
  end;
  if c.Checks > 0 then
  begin
    Exit(cMated);
  end;
  Exit(cStalemated);
end;

{ ==== 6. Moves made and taken back ==== }

function Make(var p: TPosition; move: Integer; promotion: Integer): QWord; inline;
var
  source, target, flags, us, them, man, captured, castling, halfmove, enPassant, rook, rank, t9, kingTo, t10, rookTo,
    now: Integer;
  f, t: QWord;
begin
  source := move and 63;
  target := (move shr 6) and 63;
  flags := move shr 12;
  us := p.Side;
  them := us xor cWhite;
  man := p.Board[source];
  captured := 0;
  castling := p.Castling;
  halfmove := p.Halfmove;
  enPassant := p.EnPassant;
  f := Bit(source);
  t := Bit(target);
  if (flags and cFlagCastle) <> 0 then
  begin
    rook := us or cRook;
    rank := source and 56;
    if target > source then
    begin
      t9 := 6;
    end
    else
    begin
      t9 := 2;
    end;
    kingTo := rank or t9;
    if target > source then
    begin
      t10 := 5;
    end
    else
    begin
      t10 := 3;
    end;
    rookTo := rank or t10;
    p.Bb[man] := p.Bb[man] xor f xor Bit(kingTo);
    p.Bb[rook] := p.Bb[rook] xor t xor Bit(rookTo);
    p.Bb[us] := p.Bb[us] xor f xor t xor Bit(kingTo) xor Bit(rookTo);
    p.Board[source] := 0;
    p.Board[target] := 0;
    p.Board[kingTo] := Byte(man);
    p.Board[rookTo] := Byte(rook);
    p.Halfmove := halfmove + 1;
  end
  else
  begin
    captured := p.Board[target];
    if captured <> 0 then
    begin
      p.Bb[captured] := p.Bb[captured] xor t;
      p.Bb[them] := p.Bb[them] xor t;
    end
    else if (flags and cFlagEnPassant) <> 0 then
    begin
      p.Bb[them or cPawn] := p.Bb[them or cPawn] xor Bit(target xor 8);
      p.Bb[them] := p.Bb[them] xor Bit(target xor 8);
      p.Board[target xor 8] := 0;
    end;
    if (flags and cFlagPromotion) <> 0 then
    begin
      now := us or promotion;
    end
    else
    begin
      now := man;
    end;
    p.Bb[man] := p.Bb[man] xor f;
    p.Bb[now] := p.Bb[now] xor t;
    p.Bb[us] := p.Bb[us] xor (f or t);
    p.Board[source] := 0;
    p.Board[target] := Byte(now);
    if (captured <> 0) or ((man and 7) = cPawn) then
    begin
      p.Halfmove := 0;
    end
    else
    begin
      p.Halfmove := halfmove + 1;
    end;
  end;
  if castling <> 0 then
  begin
    p.Castling := castling and (not (p.RightsAt[source] or p.RightsAt[target]));
  end;
  p.Side := them;
  p.EnPassant := cNoSquare;
  if ((flags and cFlagDouble) <> 0) and CanCaptureEnPassant(p, (source + target) shr 1) then
  begin
    p.EnPassant := (source + target) shr 1;
  end;
  Exit(QWord(move or (man shl 16) or (captured shl 20) or (castling shl 24)) or (QWord(enPassant + 1) shl 28) or (QWord(halfmove) shl 35));
end;

procedure Unmake(var p: TPosition; undo: QWord); inline;
var
  low, source, target, flags, man, captured, them, us, rook, rank, t11, kingTo, t12, rookTo: Integer;
  f, t: QWord;
begin
  low := Integer(undo and QWord($000000000FFFFFFF));
  source := low and 63;
  target := (low shr 6) and 63;
  flags := (low shr 12) and 15;
  man := (low shr 16) and 15;
  captured := (low shr 20) and 15;
  them := p.Side;
  us := them xor cWhite;
  f := Bit(source);
  t := Bit(target);
  if (flags and cFlagCastle) <> 0 then
  begin
    rook := us or cRook;
    rank := source and 56;
    if target > source then
    begin
      t11 := 6;
    end
    else
    begin
      t11 := 2;
    end;
    kingTo := rank or t11;
    if target > source then
    begin
      t12 := 5;
    end
    else
    begin
      t12 := 3;
    end;
    rookTo := rank or t12;
    p.Bb[man] := p.Bb[man] xor f xor Bit(kingTo);
    p.Bb[rook] := p.Bb[rook] xor t xor Bit(rookTo);
    p.Bb[us] := p.Bb[us] xor f xor t xor Bit(kingTo) xor Bit(rookTo);
    p.Board[kingTo] := 0;
    p.Board[rookTo] := 0;
    p.Board[source] := Byte(man);
    p.Board[target] := Byte(rook);
  end
  else
  begin
    p.Bb[p.Board[target]] := p.Bb[p.Board[target]] xor t;
    p.Bb[man] := p.Bb[man] xor f;
    p.Bb[us] := p.Bb[us] xor (f or t);
    p.Board[source] := Byte(man);
    p.Board[target] := Byte(captured);
    if captured <> 0 then
    begin
      p.Bb[captured] := p.Bb[captured] xor t;
      p.Bb[them] := p.Bb[them] xor t;
    end
    else if (flags and cFlagEnPassant) <> 0 then
    begin
      p.Bb[them or cPawn] := p.Bb[them or cPawn] xor Bit(target xor 8);
      p.Bb[them] := p.Bb[them] xor Bit(target xor 8);
      p.Board[target xor 8] := Byte(them or cPawn);
    end;
  end;
  p.Side := us;
  p.Castling := (low shr 24) and 15;
  p.EnPassant := Integer((undo shr 28) and QWord($000000000000007F)) - 1;
  p.Halfmove := Integer(undo shr 35);
end;

function LinesOf(var p: TPosition; depth: Integer; moves: PInteger; at2: Integer): QWord;
var
  n, i, choices, c: Integer;
  lines, undo: QWord;
begin
  if depth = 1 then
  begin
    Exit(QWord(CountMoves(p)));
  end;
  n := WriteMoves(p, moves, at2);
  lines := 0;
  for i := at2 to at2 + n - 1 do
  begin
    if ((moves[i] shr 12) and cFlagPromotion) <> 0 then
    begin
      choices := 4;
    end
    else
    begin
      choices := 1;
    end;
    for c := 0 to choices - 1 do
    begin
      undo := Make(p, moves[i], cPromotions[c]);
      lines := lines + LinesOf(p, depth - 1, moves, at2 + cMaxMoves);
      Unmake(p, undo);
    end;
  end;
  Exit(lines);
end;

function Perft(var p: TPosition; depth: Integer): QWord;
var
  moves: TIntegerArray;
  lines: QWord;
begin
  if depth <= 0 then
  begin
    Exit(1);
  end;
  SetLength(moves, cMaxMoves * depth);
  lines := LinesOf(p, depth, @moves[0], 0);
  Exit(lines);
end;

{ ==== 7. The code of a position, and sets of positions ==== }

procedure WriteCode(constref p: TPosition; into: PQWord; at2: Integer); inline;
var
  b: PQWord;
  pawns, kings, queens, knights, rooks, bishops, middle, last: QWord;
  i: Integer;
begin
  b := @p.Bb[0];
  pawns := b[1] or b[9];
  kings := b[2] or b[10];
  queens := b[3] or b[11];
  knights := b[4] or b[12];
  rooks := b[5] or b[13];
  bishops := b[6] or b[14];
  middle := kings or queens or bishops;
  last := b[cWhite];
  if p.Castling <> 0 then
  begin
    for i := 0 to 4 - 1 do
    begin
      if ((p.Castling shr i) and 1) <> 0 then
      begin
        middle := middle or Bit(p.CastlingRook[i]);
      end;
    end;
  end;
  if p.EnPassant <> cNoSquare then
  begin
    last := last or Bit(p.EnPassant);
  end;
  into[at2] := pawns or queens or rooks;
  into[at2 + 1] := middle;
  into[at2 + 2] := knights or rooks or bishops;
  if p.Side = cWhite then
  begin
    into[at2 + 3] := last;
  end
  else
  begin
    into[at2 + 3] := not last;
  end;
end;

procedure SetStart(var s: TPositionSet);
begin
  s.Bits := cFirstBits;
  s.Room := cFirstBits;
  s.Generation := 1;
  s.Used := 0;
  s.SpareRoom := 0;
  s.Slots := nil;
  SetLength(s.Slots, cSlot shl cFirstBits);
  s.Spare := nil;
  SetLength(s.Spare, cSlot);
end;

procedure SetClear(var s: TPositionSet);
var
  i: Integer;
begin
  while (s.Bits > cFirstBits) and (40 * s.Used < (7 shl s.Bits)) do
  begin
    Dec(s.Bits);  { as large as the last search needed }
  end;
  if s.Generation > 2147483392 then
  begin
    s.Generation := 0;
    for i := 0 to (cSlot shl s.Room) - 1 do
    begin
      s.Slots[i] := 0;
    end;
    for i := 0 to (cSlot shl s.SpareRoom) - 1 do
    begin
      s.Spare[i] := 0;
    end;
  end;
  Inc(s.Generation);
  s.Used := 0;
end;

function CodeHash(a: QWord; b: QWord; c: QWord; d: QWord; bits: Integer): Integer; inline;
var
  mixed: QWord;
begin
  mixed := a xor ((b shl 16) or (b shr 48)) xor ((c shl 32) or (c shr 32)) xor ((d shl 48) or (d shr 16));
  Exit(Integer((mixed * QWord($9E3779B97F4A7C15)) shr (64 - bits)));
end;

function SetFind(constref s: TPositionSet; k: PQWord; at2: Integer): Integer; inline;
var
  a, b, c, d: QWord;
  slot, last, i: Integer;
begin
  a := k[at2];
  b := k[at2 + 1];
  c := k[at2 + 2];
  d := k[at2 + 3];
  slot := CodeHash(a, b, c, d, s.Bits);
  last := (1 shl s.Bits) - 1;
  i := cSlot * slot;
  while (Integer(s.Slots[i] shr 16) = s.Generation) and ((s.Slots[i + 1] <> a) or (s.Slots[i + 2] <> b) or (s.Slots[i + 3] <> c) or (s.Slots[i + 4] <> d)) do
  begin
    slot := (slot + 1) and last;
    i := cSlot * slot;
  end;
  Exit(i);
end;

procedure SetGrow(var s: TPositionSet);
var
  old: TQWordArray;
  size, before, room, i, target, j: Integer;
begin
  old := s.Slots;
  size := 1 shl s.Bits;
  before := s.Generation;
  room := s.Room;
  Inc(s.Bits);
  if s.SpareRoom < s.Bits then
  begin
    s.Spare := nil;
    SetLength(s.Spare, cSlot shl s.Bits);
    s.SpareRoom := s.Bits;
  end;
  s.Slots := s.Spare;
  s.Room := s.SpareRoom;
  s.Spare := old;
  s.SpareRoom := room;
  Inc(s.Generation);
  i := 0 - 5;
  while i + 5 < cSlot * size do
  begin
    Inc(i, 5);
    if Integer(old[i] shr 16) <> before then
    begin
      Continue;
    end;
    target := SetFind(s, @old[0], i + 1);
    s.Slots[target] := (QWord(s.Generation) shl 16) or (old[i] and QWord($000000000000FFFF));
    for j := 1 to cSlot - 1 do
    begin
      s.Slots[target + j] := old[i + j];
    end;
  end;
end;

function SetHas(constref s: TPositionSet; k: PQWord; at2: Integer): Boolean; inline;
begin
  Exit(Integer(s.Slots[SetFind(s, k, at2)] shr 16) = s.Generation);
end;

function SetPut(var s: TPositionSet; k: PQWord; at2: Integer; tag: Integer): Integer; inline;
var
  i, j: Integer;
begin
  i := SetFind(s, k, at2);
  if Integer(s.Slots[i] shr 16) = s.Generation then
  begin
    Exit(Integer(s.Slots[i] and QWord($000000000000FFFF)));
  end;
  s.Slots[i] := (QWord(s.Generation) shl 16) or QWord(tag);
  for j := 0 to cWords - 1 do
  begin
    s.Slots[i + 1 + j] := k[at2 + j];
  end;
  Inc(s.Used);
  if 10 * s.Used > (7 shl s.Bits) then
  begin
    SetGrow(s);
  end;
  Exit(-1);
end;

procedure SetTag(var s: TPositionSet; k: PQWord; at2: Integer; tag: Integer); inline;
var
  i: Integer;
begin
  i := SetFind(s, k, at2);
  s.Slots[i] := (QWord(s.Generation) shl 16) or QWord(tag);
end;

{ ==== 8. The static tests: the sides that can never be mated ==== }

function AskBit(colour: Integer): Integer; inline;
begin
  if colour = cWhite then
  begin
    Exit(cAskWhite);
  end;
  Exit(cAskBlack);
end;

function MaterialTest(constref p: TPosition; flagged: Integer): Boolean;
var
  mater: Integer;
  knights, bishops, ownKnights, ownBishops, t13: QWord;
  dark, light: Boolean;
begin
  mater := flagged xor cWhite;
  if (Men(p, mater or cRook) or Men(p, mater or cQueen)) <> 0 then
  begin
    Exit(False);
  end;
  knights := Men(p, mater or cKnight);
  bishops := Men(p, mater or cBishop);
  if (knights or bishops) = 0 then
  begin
    Exit(Men(p, mater or cPawn) = 0);
  end;
  if (Men(p, cWhite or cPawn) or Men(p, cBlack or cPawn)) <> 0 then
  begin
    Exit(False);
  end;
  ownKnights := Men(p, flagged or cKnight);
  ownBishops := Men(p, flagged or cBishop);
  if knights <> 0 then
  begin
    Exit((bishops = 0) and (not Several(knights)) and ((ownKnights or ownBishops or Men(p, flagged or cRook)) = 0));
  end;
  dark := (bishops and cDarkSquares) <> 0;
  light := (bishops and (not cDarkSquares)) <> 0;
  if dark and light then
  begin
    Exit(False);
  end;
  if dark then
  begin
    t13 := not cDarkSquares;
  end
  else
  begin
    t13 := cDarkSquares;
  end;
  Exit((ownKnights or (ownBishops and t13)) = 0);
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
  dark, light, t14, t15: QWord;
begin
  dark := b and cDarkSquares;
  light := b and (not cDarkSquares);
  if Several(dark) then
  begin
    t14 := not cDarkSquares;
  end
  else
  begin
    t14 := 0;
  end;
  if Several(light) then
  begin
    t15 := cDarkSquares;
  end
  else
  begin
    t15 := 0;
  end;
  Exit(t14 or t15);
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

function NetLeaksTo(constref c: TCensus; constref s: TReach; ask: Integer): Integer;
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

function CheckSeed(constref c: TCensus): QWord;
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

function BoxedLevel(constref c: TCensus; constref x: TBoxes; frozen: QWord; var into: TReach): Boolean;
var
  wp, bp, wk, bk, wx, bx, nearWhite, nearBlack, wCone, bCone, wFixed, bFixed, wKing, bKing, wBish, bBish, wTake, bTake,
    wBoxed, bBoxed, walls, wWall, bWall, wf, bf, wc, bc, wStill, bStill, w, b, wb, bb, open, wOpen, bOpen, bt, wt,
    wLast, bLast, t16, wHeld, t17, bHeld: QWord;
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
    t16 := wk;
  end
  else
  begin
    t16 := 0;
  end;
  wHeld := wFixed or wLast or StillBishops(c.Wb, wFixed or wLast, bKing or bBish) or t16;
  if blackFrozen and x.BkHolds then
  begin
    t17 := bk;
  end
  else
  begin
    t17 := 0;
  end;
  bHeld := bFixed or bLast or StillBishops(c.Bb, bFixed or bLast, wKing or wBish) or t17;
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

function RookOrQueenFree(b: PQWord): Boolean;
var
  w, v: QWord;
begin
  w := b[cWhite or cRook] or b[cWhite or cQueen];
  v := b[cBlack or cRook] or b[cBlack or cQueen];
  Exit(((Sideways(w) and (not b[cWhite])) or (Sideways(v) and (not b[cBlack]))) <> 0);
end;

function BoxedTest(b: PQWord; side: Integer; castling: Integer; ask: Integer): Integer;
var
  wk, bk, none, t18, t19, held, frozen, own: QWord;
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
  x.WkHolds := ((castling and 3) = 0) and ((b[cWhite or cRook] and (((wk and Bit(6)) shr 1) or ((wk and Bit(2)) shl 1))) = 0);
  x.BkHolds := ((castling and 12) = 0) and ((b[cBlack or cRook] and (((bk and Bit(62)) shr 1) or ((bk and Bit(58)) shl 1))) = 0);
  if x.WkHolds then
  begin
    t18 := none;
  end
  else
  begin
    t18 := wk;
  end;
  x.WSteps := BoxedSteps(b[cWhite or cKnight], b[cWhite or cRook], b[cWhite or cQueen], b[cWhite] and (not t18));
  if (x.Wx <> 0) and (x.WSteps = 0) then
  begin
    Exit(0);
  end;
  if x.BkHolds then
  begin
    t19 := none;
  end
  else
  begin
    t19 := bk;
  end;
  x.BSteps := BoxedSteps(b[cBlack or cKnight], b[cBlack or cRook], b[cBlack or cQueen], b[cBlack] and (not t19));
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

function MaterStuck(b: PQWord; flagged: Integer): Boolean;
var
  mater: Integer;
  white, check, stays: Boolean;
  pawns, king, enemyPawns, enemyKing, occ, up, enemyUp, hits, enemyHits, one, t20, two, pushes, near2, steps, covered,
    m, t21, blocked: QWord;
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
    t20 := cRank3;
  end
  else
  begin
    t20 := cRank6;
  end;
  two := Ahead(one and t20, white) and (not occ);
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
    t21 := king;
  end
  else
  begin
    t21 := 0;
  end;
  if (enemyUp and (not (pawns or enemyPawns or enemyKing or t21))) <> 0 then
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
  if checking = 0 then
  begin
    Exit(False);
  end;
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

function SimpleTest(b: PQWord; side: Integer; ask: Integer): Integer;
var
  c: TCensus;
  held, gaps, frozen: QWord;
  pairs, open, i: Integer;
  s: TReach;
begin
  TakeCensus(b, side, c);
  held := c.Wp or c.Bp or Sideways(North(c.Wp) or South(c.Bp));
  gaps := North(c.Wp) and South(c.Bp) and (not (c.Wp or c.Bp));
  if gaps = 0 then
  begin
    pairs := 0;
  end
  else
  begin
    pairs := Integer(PopCnt(gaps));
  end;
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
      frozen := c.Wk;
    end
    else
    begin
      frozen := c.Bk;
    end;
    if (frozen <> 0) and ((gKingFrom[Integer(BsfQWord(frozen))] and (not held)) <> 0) then
    begin
      Continue;
    end;
    if pairs > 0 then
    begin
      open := open and (not PairsLevel(c, gaps, pairs, frozen, open));
    end
    else
    begin
      if LockLevel(c, frozen, s) then
      begin
        open := NetLeaksTo(c, s, open);
      end;
    end;
  end;
  if ((open and AskBit(side)) <> 0) and ((c.Wb or c.Bb) = 0) and MaterStuck(b, side) then
  begin
    open := open and (not AskBit(side));
  end;
  Exit(ask and (not open));
end;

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
  if bishops = 0 then
  begin
    if ForcedStep(b, side, @after[0]) then
    begin
      Exit(SimpleTest(@after[0], side xor cWhite, ask));
    end;
  end;
  Exit(SimpleTest(b, side, ask));
end;

function LockTest(constref p: TPosition; ask: Integer): Integer;
begin
  if p.EnPassant <> cNoSquare then
  begin
    Exit(0);
  end;
  Exit(LockBoard(@p.Bb[0], p.Side, p.Castling, ask));
end;

function StaticTests(constref p: TPosition; ask: Integer; tests: Integer): Integer;
var
  proven: Integer;
begin
  proven := 0;
  if (tests and cTestMaterial) <> 0 then
  begin
    if ((ask and cAskWhite) <> 0) and MaterialTest(p, cWhite) then
    begin
      proven := proven or cAskWhite;
    end;
    if ((ask and cAskBlack) <> 0) and MaterialTest(p, cBlack) then
    begin
      proven := proven or cAskBlack;
    end;
  end;
  if ((tests and cTestLock) <> 0) and ((ask and (not proven)) <> 0) then
  begin
    proven := proven or LockTest(p, ask and (not proven));
  end;
  Exit(proven);
end;

function PawnCheck(constref p: TPosition): Boolean; inline;
begin
  Exit((PawnHits(Men(p, p.Side or cKing), p.Side = cWhite) and Men(p, (p.Side xor cWhite) or cPawn)) <> 0);
end;

{ ==== 9. The stuck mater and the stalemated side, move by move ==== }

function CanMove(b: PQWord; mover: Integer; enPassant: Integer): Boolean;
var
  other, k, source: Integer;
  white: Boolean;
  pawns, king, occ, steps, bishops, rooks, checking, evade, pinned, snipers, onLine, passant, pawn, one, t22, two,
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
      t22 := cRank3;
    end
    else
    begin
      t22 := cRank6;
    end;
    two := Ahead(one and t22, white) and (not occ);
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
    if (capture <> 0) and ((checking = 0) or (((Ahead(capture, not white) and checking) or (evade and capture)) <> 0)) then
    begin
      Exit(True);
    end;
  end;
  Exit(False);
end;

function LeavesAMove(b: PQWord; side: Integer; source: Integer; target: Integer; kind: Integer; now: Integer; two: Boolean; enPassant: Boolean; quiet: Boolean): Boolean;
var
  mater, i, t23: Integer;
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
    t23 := (source + target) shr 1;
  end
  else
  begin
    t23 := 64;
  end;
  if CanMove(@after[0], mater, t23) then
  begin
    Exit(True);
  end;
  Exit(quiet and ((AttacksOf(@after[0], side, after[cWhite] or after[cBlack]) and after[mater or cKing]) <> 0));
end;

const
  cPieceKinds: array[0..3] of Byte = (
    cKnight, cBishop, cRook, cQueen
  );
function EveryMoveSticks(b: PQWord; side: Integer; castling: Integer; enPassant: Integer; quiet: Boolean; noneIsRight: Boolean): Boolean;
var
  mater, t24, k, i, kind, source, target: Integer;
  white, check, twice, any, t26: Boolean;
  enemyPawns, enemyKing, own, king, occ, enemyHits, checking, allowed, targets, pieces, passant, pawns, hits, one, t25,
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
    t24 := 3;
  end
  else
  begin
    t24 := 12;
  end;
  if (castling and t24) <> 0 then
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
      t25 := cRank3;
    end
    else
    begin
      t25 := cRank6;
    end;
    two := Ahead(one and t25, white) and (not occ);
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
    t26 := noneIsRight;
  end
  else
  begin
    t26 := not check;
  end;
  Exit(any or t26);
end;

function StuckMater(constref p: TPosition; flagged: Integer): Boolean;
begin
  Exit((p.Side = flagged) and EveryMoveSticks(@p.Bb[0], flagged, p.Castling, p.EnPassant, False, True));
end;

function OnlyMove(b: PQWord; side: Integer): Integer;
var
  other, move, k, source: Integer;
  white: Boolean;
  pawns, king, occ, steps, bishops, rooks, checking, evade, pinned, snipers, onLine, pawn, one, t27, two,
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
      t27 := cRank3;
    end
    else
    begin
      t27 := cRank6;
    end;
    two := Ahead(one and t27, white) and (not occ);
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

function StalematedOn(b: PQWord; side: Integer; castling: Integer; flagged: Integer): Boolean;
var
  mater, move, source, target, i, t28, t29: Integer;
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
    t28 := cKing;
  end
  else
  begin
    t28 := cPawn;
  end;
  after[flagged or t28] := after[flagged or t28] xor (f or t);
  after[flagged] := after[flagged] xor (f or t);
  two := ((b[flagged or cPawn] and f) <> 0) and ((target = source + 16) or (source = target + 16));
  if two then
  begin
    t29 := (source + target) shr 1;
  end
  else
  begin
    t29 := cNoSquare;
  end;
  Exit(EveryMoveSticks(@after[0], mater, castling, t29, True, True));
end;

function StalematedSide(constref p: TPosition; flagged: Integer): Boolean;
begin
  Exit((p.EnPassant = cNoSquare) and StalematedOn(@p.Bb[0], p.Side, p.Castling, flagged));
end;

function StalematedSides(constref p: TPosition; ask: Integer; proven: Integer): Integer;
var
  open: Integer;
begin
  open := ask and (not proven);
  if ((open and cAskWhite) <> 0) and StalematedSide(p, cWhite) then
  begin
    proven := proven or cAskWhite;
  end;
  if ((open and cAskBlack) <> 0) and StalematedSide(p, cBlack) then
  begin
    proven := proven or cAskBlack;
  end;
  Exit(proven);
end;

{ ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ==== }

procedure RegionStart(var r: TRegion);
begin
  r.Started := True;
  r.Mater := -1;
  r.Stamp := 0;
  r.Made := nil;
  SetLength(r.Made, 512);
  r.Reach := nil;
  SetLength(r.Reach, 512 * cLevels);
  r.Hits := nil;
  SetLength(r.Hits, 512 * cLevels);
  r.Attack := nil;
  SetLength(r.Attack, 512);
  r.Moves := nil;
  SetLength(r.Moves, 512 * 64);
  r.Slot := nil;
  SetLength(r.Slot, 4096);
  r.Flight := nil;
  SetLength(r.Flight, 64 * 9);
  r.Net := nil;
  SetLength(r.Net, 64);
  r.Whole := nil;
  SetLength(r.Whole, 64);
  r.FrontAt := nil;
  SetLength(r.FrontAt, 512 * 64);
  r.FrontsUsed := 1;
  r.FrontsSize := 4096;
  r.Fronts := nil;
  SetLength(r.Fronts, r.FrontsSize);
  r.FirstPlace := 1;
  r.PlacesUsed := 0;
  r.PlacesSize := 256;
  r.Places := nil;
  SetLength(r.Places, cPlace * r.PlacesSize);
  r.PlaceSlots := nil;
  SetLength(r.PlaceSlots, 2 * r.PlacesSize);
  r.GapAt := nil;
  SetLength(r.GapAt, 64 * r.PlacesSize);
  r.GapsSize := 4096;
  r.Gaps := nil;
  SetLength(r.Gaps, r.GapsSize);
end;

procedure ForgetPlaces(var r: TRegion);
var
  i: Integer;
begin
  Inc(r.FirstPlace, r.PlacesUsed);
  r.PlacesUsed := 0;
  r.GapsUsed := 0;
  if r.FirstPlace < 1073741824 then
  begin
    Exit;
  end;
  r.FirstPlace := 1;
  for i := 0 to 2 * r.PlacesSize - 1 do
  begin
    r.PlaceSlots[i] := 0;
  end;
end;

procedure RegionOpen(var r: TRegion; wp: QWord; bp: QWord; mater: Integer; helpers: Integer; depth: Integer);
var
  materHits, own, rest, flights, rook, bishop: QWord;
  i, k, n, sq: Integer;
begin
  if mater = cWhite then
  begin
    materHits := PawnHits(wp, True);
  end
  else
  begin
    materHits := PawnHits(bp, False);
  end;
  if mater = cWhite then
  begin
    own := bp;
  end
  else
  begin
    own := wp;
  end;
  r.Wp := wp;
  r.Bp := bp;
  r.Mater := mater;
  r.Helpers := helpers;
  r.Depth := depth;
  r.Kings := not (wp or bp or materHits);
  Inc(r.Stamp);
  if r.FrontsUsed > 1000000 then
  begin
    for i := 0 to 512 * 64 - 1 do
    begin
      r.FrontAt[i] := 0;
    end;
    r.FrontsUsed := 1;
  end;
  r.FirstFront := r.FrontsUsed;
  rest := r.Kings;
  while rest <> 0 do
  begin
    k := Integer(BsfQWord(rest));
    n := 1;
    flights := gKingFrom[k] and (not own) and (not materHits);
    rest := rest and (rest - 1);
    r.Net[k] := flights or Bit(k);
    r.Slot[k * 64 + k] := 0;
    r.Flight[k * 9] := Byte(k);
    while flights <> 0 do
    begin
      sq := Integer(BsfQWord(flights));
      flights := flights and (flights - 1);
      r.Slot[k * 64 + sq] := Byte(n);
      r.Flight[k * 9 + n] := Byte(sq);
      Inc(n);
    end;
    r.Whole[k] := (1 shl n) - 1;
  end;
  for sq := 0 to 64 - 1 do  { what each man attacks, the pawns alone on the board }
  begin
    rook := RookFrom(sq, wp or bp);
    bishop := BishopFrom(sq, wp or bp);
    r.Attack[cOtherKing * 64 + sq] := gKingFrom[sq];
    r.Attack[cMaterKing * 64 + sq] := gKingFrom[sq];
    r.Attack[cKnight * 64 + sq] := gKnightFrom[sq];
    r.Attack[cBishop * 64 + sq] := bishop;
    r.Attack[cRook * 64 + sq] := rook;
    r.Attack[cQueen * 64 + sq] := rook or bishop;
  end;
  ForgetPlaces(r);
end;

function RowsMade(constref r: TRegion; row: Integer): Boolean; inline;
begin
  Exit(r.Made[row] = r.Stamp);
end;

procedure MakeRows(var r: TRegion; index2: Integer; sq: Integer);
var
  source, target, m: Integer;
  open, seen, hits, t30, fresh: QWord;
  white: Boolean;
begin
  source := index2 * 64 + sq;
  open := not (r.Wp or r.Bp);
  seen := Bit(sq);
  hits := r.Attack[source];
  r.Made[source] := r.Stamp;
  if (index2 = cMaterKing) or (index2 = cOtherKing) then  { a king never steps where a pawn attacks }
  begin
    white := (index2 = cMaterKing) = (r.Mater = cWhite);
    if white then
    begin
      t30 := PawnHits(r.Bp, False);
    end
    else
    begin
      t30 := PawnHits(r.Wp, True);
    end;
    open := open and (not t30);
  end;
  for target := 0 to 64 - 1 do
  begin
    r.Moves[source * 64 + target] := cFar;
  end;
  r.Moves[source * 64 + sq] := 0;
  r.Reach[source * cLevels] := seen;
  r.Hits[source * cLevels] := hits;
  for m := 1 to r.Depth do
  begin
    fresh := hits and open and (not seen);
    seen := seen or fresh;
    while fresh <> 0 do
    begin
      target := Integer(BsfQWord(fresh));
      fresh := fresh and (fresh - 1);
      hits := hits or r.Attack[index2 * 64 + target];
      r.Moves[source * 64 + target] := Byte(m);
    end;
    r.Reach[source * cLevels + m] := seen;
    r.Hits[source * cLevels + m] := hits;
  end;
end;

function MakeFront(var r: TRegion; index2: Integer; sq: Integer; k: Integer): Integer;
var
  at2, finish, all, source, m, mask, i, kept, way: Integer;
  net, before, useful, rest, squares, w: QWord;
  useless: Boolean;
begin
  if r.FrontsUsed + 600 > r.FrontsSize then
  begin
    SetLength(r.Fronts, 2 * r.FrontsSize);
    r.FrontsSize := r.FrontsSize * 2;
  end;
  at2 := r.FrontsUsed;
  finish := at2 + 1;
  all := 0;
  source := (index2 * 64 + sq) * cLevels;
  if index2 = cMaterKing then
  begin
    net := r.Net[k] and (not Bit(k));
  end
  else
  begin
    net := r.Net[k];
  end;
  before := 0;
  useful := 0;  { the squares it covers something from }
  rest := net;
  while rest <> 0 do
  begin
    useful := useful or r.Attack[index2 * 64 + Integer(BsfQWord(rest))];
    rest := rest and (rest - 1);
  end;
  if index2 = cMaterKing then
  begin
    useful := useful and (not gKingFrom[k]) and (not Bit(k));
  end
  else
  begin
    useful := useful and (not Bit(k));
  end;
  for m := 0 to r.Depth do
  begin
    squares := r.Reach[source + m] and (not before) and useful;
    before := r.Reach[source + m];
    while squares <> 0 do
    begin
      w := r.Attack[index2 * 64 + Integer(BsfQWord(squares))] and net;
      mask := 0;
      squares := squares and (squares - 1);
      while w <> 0 do
      begin
        mask := mask or (1 shl r.Slot[k * 64 + Integer(BsfQWord(w))]);
        w := w and (w - 1);
      end;
      useless := False;
      for i := at2 + 1 to finish - 1 do
      begin
        if (r.Fronts[i] and mask) = mask then
        begin
          useless := True;
        end;
      end;
      if useless then
      begin
        Continue;
      end;
      kept := at2 + 1;  { drop the ways of the same cost that cover less }
      for i := at2 + 1 to finish - 1 do
      begin
        way := r.Fronts[i];
        if ((way shr 9) = m) and ((way and 511 and (not mask)) = 0) then
        begin
          Continue;
        end;
        r.Fronts[kept] := way;
        Inc(kept);
      end;
      r.Fronts[kept] := (m shl 9) or mask;
      finish := kept + 1;
      all := all or mask;
    end;
  end;
  r.Fronts[at2] := all;
  r.Fronts[finish] := -1;
  r.FrontsUsed := finish + 1;
  r.FrontAt[(index2 * 64 + sq) * 64 + k] := at2;
  Exit(at2);
end;

procedure AddGap(var c: TClock; cost: Integer; open: Integer);
var
  n, i, gap: Integer;
begin
  n := 0;
  for i := 0 to c.FoundCount - 1 do
  begin
    if ((c.Found[i] shr 9) <= cost) and ((c.Found[i] and 511 and (not open)) = 0) then
    begin
      Exit;
    end;
  end;
  for i := 0 to c.FoundCount - 1 do
  begin
    gap := c.Found[i];
    if ((gap shr 9) >= cost) and ((open and (not gap)) = 0) then
    begin
      Continue;
    end;
    c.Found[n] := gap;
    Inc(n);
  end;
  c.Found[n] := (cost shl 9) or open;
  c.FoundCount := n + 1;
  if open = 0 then
  begin
    c.Limit := cost;
  end;
end;

function MayLeave(constref c: TClock; open: Integer): Boolean; inline;
begin
  Exit(((open and 1) = 0) and (gBitsIn[open] <= c.Helpers));
end;

procedure CoverNet(var c: TClock; whole: Integer; j: Integer; cost: Integer; covered: Integer);
var
  fronts: PInteger;
  best, i, f, open: Integer;
begin
  fronts := @c.Region^.Fronts[0];
  best := whole and (not (covered or c.Beyond[j]));
  i := c.Front[j] + 1;
  if not MayLeave(c, best) then
  begin
    Exit;
  end;
  for f := 0 to c.FoundCount - 1 do
  begin
    if ((c.Found[f] shr 9) <= cost) and ((c.Found[f] and 511 and (not best)) = 0) then
    begin
      Exit;
    end;
  end;
  if j = c.MaterMen - 1 then
  begin
    if MayLeave(c, whole and (not covered)) then
    begin
      AddGap(c, cost, whole and (not covered));
    end;
    while (fronts[i] >= 0) and (cost + (fronts[i] shr 9) < c.Limit) do
    begin
      open := whole and (not (covered or fronts[i]));
      if MayLeave(c, open) then
      begin
        AddGap(c, cost + (fronts[i] shr 9), open);
      end;
      Inc(i);
    end;
    Exit;
  end;
  CoverNet(c, whole, j + 1, cost, covered);
  while (fronts[i] >= 0) and (cost + (fronts[i] shr 9) < c.Limit) do
  begin
    CoverNet(c, whole, j + 1, cost + (fronts[i] shr 9), covered or (fronts[i] and 511));
    Inc(i);
  end;
end;

function MakeGaps(var c: TClock; place: Integer; k: Integer): Boolean;
var
  r: PRegion;
  whole, j, at2, m, open, i, gap: Integer;
begin
  r := c.Region;
  whole := r^.Whole[k];
  c.FoundCount := 0;
  c.Limit := r^.Depth + 1;
  c.Beyond[c.MaterMen] := 0;
  for j := c.MaterMen - 1 downto 0 do
  begin
    at2 := r^.FrontAt[(c.MaterIndex[j] * 64 + c.MaterSquare[j]) * 64 + k];
    if at2 < r^.FirstFront then
    begin
      at2 := MakeFront(r^, c.MaterIndex[j], c.MaterSquare[j], k);
    end;
    c.Front[j] := at2;
    c.Beyond[j] := c.Beyond[j + 1] or r^.Fronts[at2];
  end;
  if c.MaterMen <= cExactMen then
  begin
    CoverNet(c, whole, 0, 0, 0);
  end
  else
  begin
    for m := 0 to r^.Depth do
    begin
      open := whole;
      for j := 0 to c.MaterMen - 1 do
      begin
        i := c.Front[j] + 1;
        while (r^.Fronts[i] >= 0) and ((r^.Fronts[i] shr 9) <= m) do
        begin
          open := open and (not r^.Fronts[i]);
          Inc(i);
        end;
      end;
      if MayLeave(c, open) then
      begin
        AddGap(c, m, open);
      end;
    end;
  end;
  if c.FoundCount = 0 then
  begin
    Exit(False);
  end;
  if r^.GapsUsed + 257 > r^.GapsSize then
  begin
    SetLength(r^.Gaps, 2 * r^.GapsSize);
    r^.GapsSize := r^.GapsSize * 2;
  end;
  r^.GapAt[place * 64 + k] := r^.GapsUsed;
  for i := 0 to c.FoundCount - 1 do  { the cheapest first }
  begin
    gap := c.Found[i];
    j := r^.GapsUsed + i;
    while (j > r^.GapsUsed) and (r^.Gaps[j - 1] > gap) do
    begin
      r^.Gaps[j] := r^.Gaps[j - 1];
      Dec(j);
    end;
    r^.Gaps[j] := gap;
  end;
  Inc(r^.GapsUsed, c.FoundCount);
  r^.Gaps[r^.GapsUsed] := -1;
  Inc(r^.GapsUsed);
  Exit(True);
end;

function PlaceHash(a: QWord; b: QWord; c: QWord): Integer; inline;
begin
  Exit(Integer(((a xor ((b shl 21) or (b shr 43)) xor ((c shl 42) or (c shr 22))) * QWord($9E3779B97F4A7C15)) shr 33));
end;

function FindPlace(var r: TRegion; a: QWord; b: QWord; c: QWord): Integer;
var
  last, slot, number, i, size, place, at2: Integer;
  x, y, z: QWord;
begin
  last := 2 * r.PlacesSize - 1;
  slot := PlaceHash(a, b, c) and last;
  while r.PlaceSlots[slot] >= r.FirstPlace do
  begin
    number := r.PlaceSlots[slot] - r.FirstPlace;
    i := cPlace * number;
    if (r.Places[i] = a) and (r.Places[i + 1] = b) and (r.Places[i + 2] = c) then
    begin
      Exit(number);
    end;
    slot := (slot + 1) and last;
  end;
  if r.PlacesUsed = r.PlacesSize then
  begin
    if r.PlacesSize = cMaxPlaces then
    begin
      ForgetPlaces(r);
    end
    else
    begin
      size := r.PlacesSize;
      r.PlacesSize := 2 * size;
      SetLength(r.Places, 2 * cPlace * size);
      SetLength(r.GapAt, 128 * size);
      r.PlaceSlots := nil;
      SetLength(r.PlaceSlots, 4 * size);
      last := 4 * size - 1;
      for i := 0 to size - 1 do
      begin
        x := r.Places[cPlace * i];
        y := r.Places[cPlace * i + 1];
        z := r.Places[cPlace * i + 2];
        slot := PlaceHash(x, y, z) and last;
        while r.PlaceSlots[slot] <> 0 do
        begin
          slot := (slot + 1) and last;
        end;
        r.PlaceSlots[slot] := r.FirstPlace + i;
      end;
    end;
    Exit(FindPlace(r, a, b, c));
  end;
  place := r.PlacesUsed;
  at2 := cPlace * place;
  r.Places[at2] := a;
  r.Places[at2 + 1] := b;
  r.Places[at2 + 2] := c;
  r.Places[at2 + 3] := 0;
  r.Places[at2 + 4] := 0;
  r.PlaceSlots[slot] := r.FirstPlace + place;
  Inc(r.PlacesUsed);
  Exit(place);
end;

function HelpersStand(constref c: TClock; k: Integer; open: Integer; used: Integer; moves: Integer): Boolean;
var
  r: PRegion;
  number, sq, j, need: Integer;
begin
  if open = 0 then
  begin
    Exit(True);
  end;
  r := c.Region;
  number := Integer(BsfQWord(QWord(open)));
  sq := r^.Flight[k * 9 + number];
  for j := 0 to c.Helpers - 1 do
  begin
    need := r^.Moves[(c.HelperIndex[j] * 64 + c.HelperSquare[j]) * 64 + sq];
    if (((used shr j) and 1) = 0) and (need <= moves) and HelpersStand(c, k, open and (open - 1), used or (1 shl j), moves - need) then
    begin
      Exit(True);
    end;
  end;
  Exit(False);
end;

function MateInTime(var c: TClock; constref p: TPosition; left: Integer): Boolean;
var
  r: PRegion;
  materMoves: Boolean;
  most, own, j, m, place, at2, k, i, spare: Integer;
  checks, covered, hits, squares, queens, rooks, bishops, knights, king, open: QWord;
  b: PQWord;
begin
  r := c.Region;
  materMoves := p.Side = r^.Mater;
  if materMoves then
  begin
    most := (left + 1) shr 1;
  end
  else
  begin
    most := left shr 1;
  end;
  if materMoves then
  begin
    own := most - 1;
  end
  else
  begin
    own := most;
  end;
  if most < 1 then
  begin
    Exit(False);
  end;
  checks := 0;  { the squares some man may attack by then: any but the king, any }
  covered := 0;
  for j := 0 to c.MaterMen - 1 do
  begin
    hits := r^.Hits[(c.MaterIndex[j] * 64 + c.MaterSquare[j]) * cLevels + most];
    if c.MaterIndex[j] <> cMaterKing then
    begin
      checks := checks or hits;
    end;
    covered := covered or hits;
  end;
  squares := r^.Reach[c.King * cLevels + own] and r^.Kings and checks;
  if squares = 0 then
  begin
    Exit(False);
  end;
  b := @p.Bb[0];
  m := r^.Mater;
  queens := b[m or cQueen];
  rooks := b[m or cRook];
  bishops := b[m or cBishop];
  knights := b[m or cKnight];
  king := b[m or cKing];
  place := FindPlace(r^, queens or rooks or king, queens or bishops or king, knights or rooks or bishops or king);
  at2 := cPlace * place;
  squares := squares and (not r^.Places[at2 + 4]);
  while squares <> 0 do
  begin
    k := Integer(BsfQWord(squares));
    open := r^.Net[k] and (not covered);
    squares := squares and (squares - 1);
    if (open <> 0) and ((c.Helpers = 0) or (Several(open) and (Integer(PopCnt(open)) > c.Helpers))) then
    begin
      Continue;
    end;
    if (r^.Places[at2 + 3] and Bit(k)) = 0 then
    begin
      r^.Places[at2 + 3] := r^.Places[at2 + 3] or Bit(k);
      if not MakeGaps(c, place, k) then
      begin
        r^.Places[at2 + 4] := r^.Places[at2 + 4] or Bit(k);
      end;
    end;
    if (r^.Places[at2 + 4] and Bit(k)) <> 0 then
    begin
      Continue;
    end;
    i := r^.GapAt[place * 64 + k];
    spare := own - r^.Moves[c.King * 64 + k];
    while (r^.Gaps[i] >= 0) and ((r^.Gaps[i] shr 9) <= most) do
    begin
      if HelpersStand(c, k, r^.Gaps[i] and 511, 0, spare) then
      begin
        Exit(True);
      end;
      Inc(i);
    end;
  end;
  Exit(False);
end;

function ExitInTime(constref c: TClock; constref p: TPosition; left: Integer): Boolean;
var
  r: PRegion;
  us, by, most, other, menTaken, menTaking, j, index2, sq, t31, row: Integer;
  mater: Boolean;
  met: QWord;
begin
  r := c.Region;
  us := p.Side shr 3;
  if p.EnPassant <> cNoSquare then
  begin
    Exit(True);
  end;
  if (left >= 2) and (((c.Pushes[0] or c.Pushes[1]) <> 0) or c.PawnTakes[0] or c.PawnTakes[1]) then
  begin
    Exit(True);
  end;
  if ((c.Pushes[us] and (not Occupied(p))) <> 0) or c.PawnTakes[us] then
  begin
    Exit(True);
  end;
  for by := 0 to 2 - 1 do
  begin
    if by = us then
    begin
      most := (left + 1) shr 1;
    end
    else
    begin
      most := left shr 1;
    end;
    if by = us then
    begin
      other := most - 1;
    end
    else
    begin
      other := most;
    end;
    if most < 1 then
    begin
      Continue;
    end;
    mater := (by shl 3) = r^.Mater;
    met := 0;  { where a man worth taking may stand by then }
    if mater then
    begin
      menTaken := c.Helpers;
    end
    else
    begin
      menTaken := c.MaterMen;
    end;
    if mater then
    begin
      menTaking := c.MaterMen;
    end
    else
    begin
      menTaking := c.Helpers;
    end;
    for j := 0 to menTaken - 1 do
    begin
      if mater then
      begin
        index2 := c.HelperIndex[j];
      end
      else
      begin
        index2 := c.MaterIndex[j];
      end;
      if mater then
      begin
        sq := c.HelperSquare[j];
      end
      else
      begin
        sq := c.MaterSquare[j];
      end;
      if by = 0 then
      begin
        t31 := cWhite;
      end
      else
      begin
        t31 := cBlack;
      end;
      if (index2 <> cMaterKing) and c.Victim[t31 or index2] then
      begin
        met := met or r^.Reach[(index2 * 64 + sq) * cLevels + other];
      end;
    end;
    if (met and c.PawnsHit[by]) <> 0 then
    begin
      Exit(True);
    end;
    for j := 0 to menTaking - 1 do
    begin
      if mater then
      begin
        index2 := c.MaterIndex[j];
      end
      else
      begin
        index2 := c.HelperIndex[j];
      end;
      if mater then
      begin
        sq := c.MaterSquare[j];
      end
      else
      begin
        sq := c.HelperSquare[j];
      end;
      row := index2 * 64 + sq;
      if ((r^.Reach[row * cLevels + most] and met and (not Bit(sq))) <> 0) or ((r^.Hits[row * cLevels + most - 1] and c.Prey[by]) <> 0) then
      begin
        Exit(True);
      end;
    end;
    if not mater then
    begin
      if ((r^.Reach[c.King * cLevels + most] and met and (not Bit(c.King))) <> 0) or ((r^.Hits[c.King * cLevels + most - 1] and c.Prey[by]) <> 0) then
      begin
        Exit(True);
      end;
    end;
  end;
  Exit(False);
end;

function InTime(var c: TClock; constref p: TPosition; left: Integer): Boolean;
var
  r: PRegion;
  mater, others: QWord;
  sq, kind: Integer;
begin
  r := c.Region;
  mater := Men(p, r^.Mater) and (not Men(p, r^.Mater or cPawn));
  others := Men(p, r^.Mater xor cWhite) and (not Men(p, (r^.Mater xor cWhite) or cPawn));
  c.MaterMen := 0;
  while mater <> 0 do
  begin
    sq := Integer(BsfQWord(mater));
    kind := p.Board[sq] and 7;
    mater := mater and (mater - 1);
    if kind = cKing then
    begin
      kind := cMaterKing;
    end;
    if not RowsMade(r^, kind * 64 + sq) then
    begin
      MakeRows(r^, kind, sq);
    end;
    c.MaterIndex[c.MaterMen] := kind;
    c.MaterSquare[c.MaterMen] := sq;
    Inc(c.MaterMen);
  end;
  c.Helpers := 0;
  while others <> 0 do
  begin
    sq := Integer(BsfQWord(others));
    kind := p.Board[sq] and 7;
    others := others and (others - 1);
    if kind = cKing then
    begin
      kind := cOtherKing;
    end;
    if not RowsMade(r^, kind * 64 + sq) then
    begin
      MakeRows(r^, kind, sq);
    end;
    if kind = cOtherKing then
    begin
      c.King := sq;
      Continue;
    end;
    c.HelperIndex[c.Helpers] := kind;
    c.HelperSquare[c.Helpers] := sq;
    Inc(c.Helpers);
  end;
  Exit(ExitInTime(c, p, left) or MateInTime(c, p, left));
end;

function DeadWithout(constref p: TPosition; mater: Integer; man: Integer): Boolean;
var
  q, r, b, n, pawns, others: Integer;
begin
  q := Integer(PopCnt(Men(p, mater or cQueen)));
  r := Integer(PopCnt(Men(p, mater or cRook)));
  b := Integer(PopCnt(Men(p, mater or cBishop)));
  n := Integer(PopCnt(Men(p, mater or cKnight)));
  pawns := Integer(PopCnt(Men(p, mater or cPawn)));
  others := Integer(PopCnt(Men(p, mater xor cWhite))) - 1;
  if (man and cWhite) <> mater then
  begin
    Dec(others);
  end
  else if (man and 7) = cPawn then
  begin
    Dec(pawns);
  end
  else if (man and 7) = cKnight then
  begin
    Dec(n);
  end
  else if (man and 7) = cBishop then
  begin
    Dec(b);
  end
  else if (man and 7) = cRook then
  begin
    Dec(r);
  end
  else
  begin
    Dec(q);
  end;
  if q + r + b + n + pawns = 0 then
  begin
    Exit(True);
  end;
  Exit((pawns = 0) and (q + r = 0) and (b + n <= 1) and (others = 0));
end;

procedure ClockOpen(var c: TClock; constref p: TPosition; mater: Integer; left: Integer);
var
  wp, bp, pawns, own, enemies: QWord;
  other, helpers, depth, i, enemyPawn, kind, man: Integer;
  r: PRegion;
  white, worth: Boolean;
begin
  wp := Men(p, cWhite or cPawn);
  bp := Men(p, cBlack or cPawn);
  pawns := wp or bp;
  other := mater xor cWhite;
  helpers := Integer(PopCnt(Men(p, other) and (not Men(p, other or cPawn)))) - 1;
  depth := (left + 1) shr 1;
  r := @c.Regions[mater shr 3];
  if not r^.Started then
  begin
    RegionStart(r^);
  end;
  c.Region := r;
  if (r^.Mater <> mater) or (r^.Wp <> wp) or (r^.Bp <> bp) or (r^.Depth < depth) then
  begin
    RegionOpen(r^, wp, bp, mater, helpers, depth);
  end
  else if r^.Helpers <> helpers then
  begin
    r^.Helpers := helpers;
    ForgetPlaces(r^);
  end;
  for i := 0 to 2 - 1 do
  begin
    white := i = 1;
    if white then
    begin
      own := wp;
    end
    else
    begin
      own := bp;
    end;
    if white then
    begin
      enemies := bp;
    end
    else
    begin
      enemies := wp;
    end;
    if white then
    begin
      enemyPawn := cBlack or cPawn;
    end
    else
    begin
      enemyPawn := cWhite or cPawn;
    end;
    worth := (enemies <> 0) and (not DeadWithout(p, mater, enemyPawn));
    c.Pushes[i] := Ahead(own, white) and (not pawns);
    c.PawnsHit[i] := PawnHits(own, white);
    if worth then
    begin
      c.Prey[i] := enemies;
    end
    else
    begin
      c.Prey[i] := 0;
    end;
    c.PawnTakes[i] := (c.PawnsHit[i] and c.Prey[i]) <> 0;
    for kind := cQueen to cBishop do
    begin
      man := (i shl 3) or kind;
      c.Victim[man] := (Men(p, man) <> 0) and (not DeadWithout(p, mater, man));
    end;
  end;
end;

{ ==== 11. The searches ==== }

function TestsAfter(constref p: TPosition; checked: Boolean; kind: Integer; target: Integer; flags: Integer): Integer; inline;
var
  capture: Boolean;
  tests: Integer;
begin
  capture := ((p.Board[target] <> 0) and ((flags and cFlagCastle) = 0)) or ((flags and cFlagEnPassant) <> 0);
  if capture or ((flags and cFlagPromotion) <> 0) then
  begin
    tests := cTestMaterial;
  end
  else
  begin
    tests := 0;
  end;
  if capture or (kind = cPawn) or (p.EnPassant <> cNoSquare) or checked then
  begin
    tests := tests or cTestLock;
  end;
  Exit(tests);
end;

function Fails(var s: TSearch; why: Integer): Boolean;
begin
  s.Failure := why;
  Exit(False);
end;

function Domino(var s: TSearch; depth: Integer; tests: Integer): Boolean;
var
  p: PPosition;
  stands, source, kind, target, flags, choices, next, i, t32: Integer;
  c: TContext;
  checked, any, ok: Boolean;
  own, targets, undo: QWord;
begin
  p := @s.Position;
  WriteCode(p^, @s.Code[0], 0);
  if s.HeedDrawn and SetHas(s.Drawn, @s.Code[0], 0) then
  begin
    Exit(True);  { the repetition rule ends the game }
  end;
  if SetPut(s.Seen, @s.Code[0], 0, 0) >= 0 then
  begin
    Exit(True);  { met before: looked at there }
  end;
  if (tests <> 0) and (StaticTests(p^, AskBit(s.Flagged), tests) <> 0) then
  begin
    Exit(True);
  end;
  if depth = 0 then
  begin
    stands := Standing(p^);
    if stands = cPlaying then
    begin
      Exit(Fails(s, cHorizon));
    end;
    if (stands = cMated) and (p^.Side = s.Flagged) then
    begin
      Exit(Fails(s, cMate));
    end;
    Exit(True);
  end;
  Look(p^, c);
  checked := (c.Checks > 0) and PawnCheck(p^);
  any := False;
  own := Men(p^, p^.Side) and (not StuckPawns(p^));
  while own <> 0 do
  begin
    source := Integer(BsfQWord(own));
    kind := p^.Board[source] and 7;
    targets := TargetsOf(p^, source, c);
    own := own and (own - 1);
    if targets <> 0 then
    begin
      any := True;
    end;
    while targets <> 0 do
    begin
      target := Integer(BsfQWord(targets));
      flags := FlagsOf(p^, kind, source, target);
      if (flags and cFlagPromotion) <> 0 then
      begin
        choices := 4;
      end
      else
      begin
        choices := 1;
      end;
      next := TestsAfter(p^, checked, kind, target, flags);
      targets := targets and (targets - 1);
      for i := 0 to choices - 1 do
      begin
        if s.Budget <= 0 then
        begin
          Exit(Fails(s, cBudget));
        end;
        Dec(s.Budget);
        undo := Make(p^, source or (target shl 6) or (flags shl 12), cPromotions[i]);
        if p^.EnPassant = cNoSquare then
        begin
          t32 := next;
        end
        else
        begin
          t32 := 0;
        end;
        ok := Domino(s, depth - 1, t32);
        Unmake(p^, undo);
        if not ok then
        begin
          Exit(False);
        end;
      end;
    end;
  end;
  if (not any) and (p^.Side = s.Flagged) and (c.Checks > 0) then
  begin
    Exit(Fails(s, cMate));
  end;
  Exit(True);
end;

function Run(var s: TSearch; flagged: Integer; plies: Integer; budget: Integer): Boolean;
begin
  SetClear(s.Seen);
  s.Flagged := flagged;
  s.Budget := budget;
  s.Failure := cNothing;
  Exit(Domino(s, plies, 0));
end;

procedure FailBoth(var s: TSearch; sides: Integer; why: Integer);
var
  m: Integer;
begin
  m := sides and (not s.Dead);
  if (m and cAskWhite) <> 0 then
  begin
    s.Failures[0] := why;
  end;
  if (m and cAskBlack) <> 0 then
  begin
    s.Failures[1] := why;
  end;
  s.Dead := s.Dead or m;
end;

function Pay(var s: TSearch; live: Integer): Integer; inline;
var
  spent, i: Integer;
begin
  spent := 0;
  for i := 0 to 2 - 1 do
  begin
    if ((live shr i) and 1) = 0 then
    begin
      Continue;
    end;
    if s.Budgets[i] <= 0 then
    begin
      spent := spent or (1 shl i);
    end
    else
    begin
      Dec(s.Budgets[i]);
    end;
  end;
  if spent <> 0 then
  begin
    FailBoth(s, spent, cBudget);
  end;
  Exit(live and (not spent));
end;

procedure DominoBoth(var s: TSearch; depth: Integer; live: Integer; tests: Integer);
var
  p: PPosition;
  met, mated, stands, source, kind, target, flags, choices, next, i, t33: Integer;
  c: TContext;
  checked, any: Boolean;
  own, targets, undo: QWord;
begin
  p := @s.Position;
  WriteCode(p^, @s.Code[0], 0);
  met := SetPut(s.Seen, @s.Code[0], 0, live);
  if met >= 0 then
  begin
    live := live and (not met);
    if live = 0 then
    begin
      Exit;
    end;
    SetTag(s.Seen, @s.Code[0], 0, met or live);
  end;
  if tests <> 0 then
  begin
    live := live and (not StaticTests(p^, live, tests));
  end;
  if live = 0 then
  begin
    Exit;
  end;
  mated := AskBit(p^.Side);
  if depth = 0 then
  begin
    stands := Standing(p^);
    if stands = cPlaying then
    begin
      FailBoth(s, live, cHorizon);
    end
    else if stands = cMated then
    begin
      FailBoth(s, live and mated, cMate);
    end;
    Exit;
  end;
  Look(p^, c);
  checked := (c.Checks > 0) and PawnCheck(p^);
  any := False;
  own := Men(p^, p^.Side) and (not StuckPawns(p^));
  while own <> 0 do
  begin
    source := Integer(BsfQWord(own));
    kind := p^.Board[source] and 7;
    targets := TargetsOf(p^, source, c);
    own := own and (own - 1);
    if targets <> 0 then
    begin
      any := True;
    end;
    while targets <> 0 do
    begin
      target := Integer(BsfQWord(targets));
      flags := FlagsOf(p^, kind, source, target);
      if (flags and cFlagPromotion) <> 0 then
      begin
        choices := 4;
      end
      else
      begin
        choices := 1;
      end;
      next := TestsAfter(p^, checked, kind, target, flags);
      targets := targets and (targets - 1);
      for i := 0 to choices - 1 do
      begin
        live := Pay(s, live);
        if live = 0 then
        begin
          Exit;
        end;
        undo := Make(p^, source or (target shl 6) or (flags shl 12), cPromotions[i]);
        if p^.EnPassant = cNoSquare then
        begin
          t33 := next;
        end
        else
        begin
          t33 := 0;
        end;
        DominoBoth(s, depth - 1, live, t33);
        Unmake(p^, undo);
        live := live and (not s.Dead);
        if live = 0 then
        begin
          Exit;
        end;
      end;
    end;
  end;
  if (not any) and (c.Checks > 0) then
  begin
    FailBoth(s, live and mated, cMate);
  end;
end;

function RunBoth(var s: TSearch; constref p: TPosition; ask: Integer; plies: Integer; budget: Integer): Integer;
var
  t34: Integer;
  proven: Boolean;
begin
  CopyPosition(s.Position, p);
  if (ask = cAskWhite) or (ask = cAskBlack) then
  begin
    if ask = cAskWhite then
    begin
      t34 := cWhite;
    end
    else
    begin
      t34 := cBlack;
    end;
    proven := Run(s, t34, plies, budget);
    s.Failures[ask shr 1] := s.Failure;
    if proven then
    begin
      Exit(ask);
    end;
    Exit(0);
  end;
  SetClear(s.Seen);
  s.Budgets[0] := budget;
  s.Budgets[1] := budget;
  s.Failures[0] := cNothing;
  s.Failures[1] := cNothing;
  s.Dead := 0;
  DominoBoth(s, plies, ask, 0);
  Exit(ask and (not s.Dead));
end;

function ExitIsDead(var s: TSearch): Boolean;
var
  p: PPosition;
  flagged: Integer;
  proven: Boolean;
begin
  p := @s.RulePosition;
  flagged := s.RuleFlagged;
  WriteCode(p^, @s.Code[0], 0);
  if SetHas(s.RuleDead, @s.Code[0], 0) then
  begin
    Exit(True);
  end;
  proven := (StaticTests(p^, AskBit(flagged), cTestBoth) <> 0) or StalematedSide(p^, flagged);
  if not proven then
  begin
    CopyPosition(s.Position, p^);
    proven := Run(s, flagged, cDominoPlies, cDominoMoves);
    Dec(s.RuleBudget, cDominoMoves - s.Budget);
    if (not proven) and (s.Failure <> cMate) then
    begin
      proven := StuckMater(p^, flagged);
      if not proven then
      begin
        proven := Run(s, flagged, cDeepPlies, cDeepMoves);
        Dec(s.RuleBudget, cDeepMoves - s.Budget);
      end;
    end;
  end;
  if not proven then
  begin
    Exit(False);
  end;
  WriteCode(p^, @s.Code[0], 0);
  SetPut(s.RuleDead, @s.Code[0], 0, 0);
  Exit(True);
end;

function RuleHits(var s: TSearch; ply: Integer): Boolean; forward;

function RuleMove(var s: TSearch; ply: Integer; move: Integer; isExit: Boolean): Boolean;
var
  p: PPosition;
  choices, i: Integer;
  undo: QWord;
  hit: Boolean;
begin
  p := @s.RulePosition;
  if ((move shr 12) and cFlagPromotion) <> 0 then
  begin
    choices := 4;
  end
  else
  begin
    choices := 1;
  end;
  for i := 0 to choices - 1 do
  begin
    if s.RuleBudget <= 0 then
    begin
      s.RuleFailure := cBudget;
      Exit(True);
    end;
    Dec(s.RuleBudget);
    undo := Make(p^, move, cPromotions[i]);
    hit := False;
    if (p^.Side = s.RuleFlagged) and InCheck(p^) and (Standing(p^) = cMated) then
    begin
      s.RuleFailure := cMate;
      hit := True;
    end
    else if not isExit then
    begin
      hit := RuleHits(s, ply + 1);
    end
    else if not ExitIsDead(s) then
    begin
      s.RuleFailure := cHorizon;
      hit := True;
    end;
    Unmake(p^, undo);
    if hit then
    begin
      Exit(True);
    end;
  end;
  Exit(False);
end;

function RuleHits(var s: TSearch; ply: Integer): Boolean;
var
  p: PPosition;
  met, left, n, source, i, kind, target: Integer;
  c: TContext;
  own, enemies, targets: QWord;
begin
  p := @s.RulePosition;
  WriteCode(p^, @s.Code[0], 0);
  if s.UseDrawn and SetHas(s.Drawn, @s.Code[0], 0) then
  begin
    Exit(False);
  end;
  met := SetPut(s.RuleSeen, @s.Code[0], 0, p^.Halfmove);
  if met >= 0 then  { met before: again only with a lower clock }
  begin
    if met <= p^.Halfmove then
    begin
      Exit(False);
    end;
    SetTag(s.RuleSeen, @s.Code[0], 0, p^.Halfmove);
  end;
  left := s.MoveRule - p^.Halfmove;
  if left <= 0 then
  begin
    Exit(False);
  end;
  if s.Bounded and (not InTime(s.Clock, p^, left)) then
  begin
    Exit(False);
  end;
  Look(p^, c);
  n := 16 * ply;
  own := Men(p^, p^.Side) and (not StuckPawns(p^));
  enemies := Men(p^, p^.Side xor cWhite);
  while own <> 0 do
  begin
    source := Integer(BsfQWord(own));
    own := own and (own - 1);
    s.RuleFrom[n] := source;
    s.RuleTargets[n] := TargetsOf(p^, source, c);
    Inc(n);
  end;
  for i := 16 * ply to n - 1 do
  begin
    source := s.RuleFrom[i];
    kind := p^.Board[source] and 7;
    if kind = cPawn then
    begin
      targets := s.RuleTargets[i];
    end
    else
    begin
      targets := s.RuleTargets[i] and enemies;
    end;
    while targets <> 0 do
    begin
      target := Integer(BsfQWord(targets));
      targets := targets and (targets - 1);
      if RuleMove(s, ply, source or (target shl 6) or (FlagsOf(p^, kind, source, target) shl 12), True) then
      begin
        Exit(True);
      end;
    end;
  end;
  for i := 16 * ply to n - 1 do
  begin
    source := s.RuleFrom[i];
    kind := p^.Board[source] and 7;
    if kind = cPawn then
    begin
      targets := 0;
    end
    else
    begin
      targets := s.RuleTargets[i] and (not enemies);
    end;
    while targets <> 0 do
    begin
      target := Integer(BsfQWord(targets));
      targets := targets and (targets - 1);
      if RuleMove(s, ply, source or (target shl 6) or (FlagsOf(p^, kind, source, target) shl 12), False) then
      begin
        Exit(True);
      end;
    end;
  end;
  Exit(False);
end;

function RunRules(var s: TSearch; constref p: TPosition; flagged: Integer; moveRule: Integer; first: Integer): Boolean;
var
  proven: Boolean;
  stands, t35, budget: Integer;
begin
  proven := False;
  if (moveRule > 0) and (p.Halfmove + cMaxLeft >= moveRule) then
  begin
    stands := Standing(p);
    CopyPosition(s.RulePosition, p);
    SetClear(s.RuleSeen);
    SetClear(s.RuleDead);
    s.RuleFlagged := flagged;
    s.RuleBudget := cRuleMoves;
    s.RuleFailure := cNothing;
    s.MoveRule := moveRule;
    s.Bounded := p.Castling = 0;
    if stands <> cPlaying then
    begin
      proven := (p.Side <> flagged) or (stands = cStalemated);
      if not proven then
      begin
        s.RuleFailure := cMate;
      end;
    end
    else
    begin
      ClockOpen(s.Clock, p, flagged xor cWhite, moveRule - p.Halfmove);
      proven := not RuleHits(s, 0);
    end;
    if s.RuleBudget > 0 then
    begin
      t35 := s.RuleBudget;
    end
    else
    begin
      t35 := 0;
    end;
    Inc(s.Moves, cRuleMoves - t35);
    s.Failure := s.RuleFailure;
  end
  else if s.UseDrawn then
  begin
    if first = cMate then
    begin
      budget := cDominoMoves;
    end
    else
    begin
      budget := cDeepMoves;
    end;
    CopyPosition(s.Position, p);
    s.HeedDrawn := True;
    proven := Run(s, flagged, cDeepPlies, budget);
    s.HeedDrawn := False;
    Inc(s.Moves, budget - s.Budget);
  end;
  Exit(proven);
end;

{ ==== 12. The ladder ==== }

function Answer(constref s: TSearch; proven: Boolean; reason: Integer): TProof;
var
  a: TProof;
begin
  a.Proven := proven;
  a.Reason := reason;
  a.Moves := s.Moves;
  Exit(a);
end;

function CannotBeMated(var s: TSearch; constref p: TPosition; white: Boolean; moveRule: Integer): TProof;
var
  flagged, first: Integer;
  proven: Boolean;
begin
  if white then
  begin
    flagged := cWhite;
  end
  else
  begin
    flagged := cBlack;
  end;
  s.Moves := 0;
  if MaterialTest(p, flagged) then
  begin
    Exit(Answer(s, True, cMaterial));
  end;
  if LockTest(p, AskBit(flagged)) <> 0 then
  begin
    Exit(Answer(s, True, cLock));
  end;
  if StalematedSide(p, flagged) then
  begin
    Exit(Answer(s, True, cLock));
  end;
  CopyPosition(s.Position, p);
  proven := Run(s, flagged, cDominoPlies, cDominoMoves);
  s.Moves := cDominoMoves - s.Budget;
  if proven then
  begin
    Exit(Answer(s, True, cDomino));
  end;
  first := s.Failure;
  if first <> cMate then
  begin
    if StuckMater(p, flagged) then
    begin
      Exit(Answer(s, True, cStuck));
    end;
    proven := Run(s, flagged, cDeepPlies, cDeepMoves);
    Inc(s.Moves, cDeepMoves - s.Budget);
    if proven then
    begin
      Exit(Answer(s, True, cDeep));
    end;
  end;
  s.UseDrawn := False;
  proven := RunRules(s, p, flagged, moveRule, first);
  if proven then
  begin
    Exit(Answer(s, True, cRules));
  end;
  Exit(Answer(s, False, s.Failure));
end;

{ ==== 13. Reading a FEN ==== }

const
  cFenErrors: array[0..9] of string = (
    '', 'syntax', 'kings', 'pawnrank', 'oppcheck', 'pawns', 'pieces', 'promo', 'captures', 'checks'
  );
function Put(var p: TPosition; sq: Integer; man: Integer): Integer;
var
  before: Integer;
begin
  before := p.Board[sq];
  if before <> 0 then
  begin
    p.Bb[before] := p.Bb[before] xor Bit(sq);
    p.Bb[before and cWhite] := p.Bb[before and cWhite] xor Bit(sq);
  end;
  if man <> 0 then
  begin
    p.Bb[man] := p.Bb[man] or Bit(sq);
    p.Bb[man and cWhite] := p.Bb[man and cWhite] or Bit(sq);
  end;
  p.Board[sq] := Byte(man);
  Exit(before);
end;

function Beyond(n: Integer; start: Integer): Integer; inline;
begin
  if n > start then
  begin
    Exit(n - start);
  end;
  Exit(0);
end;

function MaterialProblem(constref p: TPosition): Integer;
var
  i, us, pawns, extra, j, file2, n, one, left, away, here: Integer;
  bishops, pawns2, pawnFile: QWord;
  fewest: array[0..8] of Integer;
begin
  for i := 0 to 2 - 1 do
  begin
    if i = 0 then
    begin
      us := cWhite;
    end
    else
    begin
      us := cBlack;
    end;
    pawns := Integer(PopCnt(Men(p, us or cPawn)));
    bishops := Men(p, us or cBishop);
    extra := Beyond(Integer(PopCnt(Men(p, us or cQueen))), 1) + Beyond(Integer(PopCnt(Men(p, us or cRook))), 2) + Beyond(Integer(PopCnt(Men(p, us or cKnight))), 2) + Beyond(Integer(PopCnt(bishops and cDarkSquares)), 1) + Beyond(Integer(PopCnt(bishops and (not cDarkSquares))), 1);
    if pawns > 8 then
    begin
      Exit(cPawns);
    end;
    if Integer(PopCnt(Men(p, us))) > 16 then
    begin
      Exit(cPieces);
    end;
    if extra > 8 - pawns then
    begin
      Exit(cPromoted);
    end;
  end;
  for i := 0 to 2 - 1 do
  begin
    if i = 0 then
    begin
      us := cWhite;
    end
    else
    begin
      us := cBlack;
    end;
    pawns2 := Men(p, us or cPawn);
    pawnFile := cFileA;
    if (North(FillNorth(pawns2, cAll)) and pawns2) = 0 then
    begin
      Continue;  { no two on one file: each may have stayed on its own }
    end;
    for j := 0 to 9 - 1 do
    begin
      fewest[j] := 0;
    end;
    for file2 := 0 to 8 - 1 do
    begin
      n := Integer(PopCnt(pawns2 and pawnFile));
      pawnFile := pawnFile shl 1;
      for one := 0 to n - 1 do
      begin
        left := fewest[0];
        fewest[0] := 99;
        for j := 1 to 9 - 1 do
        begin
          if file2 > j - 1 then
          begin
            away := file2 - (j - 1);
          end
          else
          begin
            away := j - 1 - file2;
          end;
          here := left + away;
          left := fewest[j];
          if here < fewest[j - 1] then
          begin
            fewest[j] := here;
          end
          else
          begin
            fewest[j] := fewest[j - 1];
          end;
        end;
      end;
    end;
    if fewest[8] > 16 - Integer(PopCnt(Men(p, us xor cWhite))) then
    begin
      Exit(cCaptures);
    end;
  end;
  Exit(cRead);
end;

function Checkers(constref p: TPosition; king: Integer; by: Integer): QWord;
var
  occ, queens, t36: QWord;
begin
  occ := Occupied(p);
  queens := Men(p, by or cQueen);
  if by = cWhite then
  begin
    t36 := gBlackPawnFrom[king];
  end
  else
  begin
    t36 := gWhitePawnFrom[king];
  end;
  Exit((t36 and Men(p, by or cPawn)) or (gKnightFrom[king] and Men(p, by or cKnight)) or (RookFrom(king, occ) and (Men(p, by or cRook) or queens)) or (BishopFrom(king, occ) and (Men(p, by or cBishop) or queens)));
end;

function SafeWith(var p: TPosition; a: Integer; manA: Integer; b: Integer; manB: Integer; c: Integer; manC: Integer): Boolean;
var
  oldA, oldB, oldC: Integer;
  safe: Boolean;
begin
  oldA := Put(p, a, manA);
  oldB := Put(p, b, manB);
  if c >= 0 then
  begin
    oldC := Put(p, c, manC);
  end
  else
  begin
    oldC := 0;
  end;
  safe := not InCheck(p);
  if c >= 0 then
  begin
    Put(p, c, oldC);
  end;
  Put(p, b, oldB);
  Put(p, a, oldA);
  Exit(safe);
end;

function AnswersAll(king: Integer; checking: QWord; s: Integer; filled: QWord): Boolean;
var
  rest: QWord;
begin
  rest := checking and (not Bit(s));
  while rest <> 0 do
  begin
    if (gBetween[(king shl 6) or Integer(BsfQWord(rest))] and filled) = 0 then
    begin
      Exit(False);
    end;
    rest := rest and (rest - 1);
  end;
  Exit(True);
end;

function CheckExplained(var p: TPosition; enPassant: Integer; quiet: Boolean): Boolean;
var
  side, mover, king, up, first, taken, s, man, kind, file2, rank, one, sideStep, x, rook, kingFile, rookFile, a,
    b: Integer;
  white, missing, passant, promoted, t37, free, safe: Boolean;
  checking, all, empty, source: QWord;
begin
  side := p.Side;
  mover := side xor cWhite;
  king := KingSquare(p, side);
  white := mover = cWhite;
  if white then
  begin
    up := 8;
  end
  else
  begin
    up := -8;
  end;
  if white then
  begin
    first := 0;
  end
  else
  begin
    first := 7;
  end;
  if enPassant <> cNoSquare then
  begin
    Exit(SafeWith(p, enPassant - up, mover or cPawn, enPassant + up, 0, -1, 0));
  end;
  checking := Checkers(p, king, mover);
  all := Men(p, mover);
  empty := not Occupied(p);
  missing := Integer(PopCnt(Men(p, side))) < 16;
  passant := missing and (Integer(PopCnt(Men(p, side or cPawn))) < 8);
  promoted := Integer(PopCnt(Men(p, mover or cPawn))) < 8;
  if missing and (not quiet) then
  begin
    taken := side or cKnight;
  end
  else
  begin
    taken := 0;
  end;
  while all <> 0 do
  begin
    s := Integer(BsfQWord(all));
    man := p.Board[s];
    kind := man and 7;
    file2 := s and 7;
    if white then
    begin
      rank := s shr 3;
    end
    else
    begin
      rank := 7 - (s shr 3);
    end;
    one := s - up;
    all := all and (all - 1);
    if kind = cPawn then
    begin
      t37 := rank >= 2;
    end
    else
    begin
      t37 := promoted and (kind <> cKing) and (rank = 7);
    end;
    if (not quiet) and t37 then  { a pawn's advance or capture }
    begin
      free := (empty and Bit(one)) <> 0;
      if free and AnswersAll(king, checking, s, Bit(one)) and SafeWith(p, one, mover or cPawn, s, 0, -1, 0) then
      begin
        Exit(True);
      end;
      if free and (kind = cPawn) and (rank = 3) and ((empty and Bit(one - up)) <> 0) and AnswersAll(king, checking, s, Bit(one - up)) and SafeWith(p, one - up, mover or cPawn, s, 0, -1, 0) then
      begin
        Exit(True);
      end;
      sideStep := (-1) - 2;
      while sideStep + 2 <= 1 do
      begin
        Inc(sideStep, 2);
        x := one + sideStep;
        if (file2 + sideStep < 0) or (file2 + sideStep > 7) or ((empty and Bit(x)) = 0) then
        begin
          Continue;
        end;
        if (taken <> 0) and AnswersAll(king, checking, s, Bit(x)) and SafeWith(p, x, mover or cPawn, s, taken, -1, 0) then
        begin
          Exit(True);
        end;
        if (kind = cPawn) and passant and (rank = 5) and free and AnswersAll(king, checking, s, Bit(x) or Bit(one)) and SafeWith(p, x, mover or cPawn, s, 0, one, side or cPawn) then
        begin
          Exit(True);
        end;
      end;
    end;
    if kind = cPawn then
    begin
      Continue;
    end;
    source := gKingFrom[s];  { a piece's move }
    if kind = cKnight then
    begin
      source := gKnightFrom[s];
    end;
    if kind = cBishop then
    begin
      source := BishopFrom(s, Occupied(p));
    end;
    if kind = cRook then
    begin
      source := RookFrom(s, Occupied(p));
    end;
    if kind = cQueen then
    begin
      source := RookFrom(s, Occupied(p)) or BishopFrom(s, Occupied(p));
    end;
    source := source and empty;
    while source <> 0 do
    begin
      x := Integer(BsfQWord(source));
      source := source and (source - 1);
      if AnswersAll(king, checking, s, Bit(x)) and SafeWith(p, x, man, s, taken, -1, 0) then
      begin
        Exit(True);
      end;
    end;
    if (kind = cKing) and (rank = 0) and ((file2 = 2) or (file2 = 6)) then  { castling, from any two files }
    begin
      if file2 = 6 then
      begin
        rook := s - 1;
      end
      else
      begin
        rook := s + 1;
      end;
      if p.Board[rook] <> (mover or cRook) then
      begin
        Continue;
      end;
      for kingFile := 1 to 7 - 1 do
      begin
        for rookFile := 0 to 8 - 1 do
        begin
          a := 8 * first + kingFile;
          b := 8 * first + rookFile;
          if (rookFile = kingFile) or ((file2 = 6) <> (rookFile > kingFile)) then
          begin
            Continue;
          end;
          if ((Bit(a) or Bit(b)) and (not (empty or Bit(s) or Bit(rook)))) <> 0 then
          begin
            Continue;
          end;
          if not AnswersAll(king, checking, rook, Bit(a) or Bit(b)) then
          begin
            Continue;
          end;
          Put(p, s, 0);
          Put(p, rook, 0);
          Put(p, a, man);
          Put(p, b, mover or cRook);
          safe := not InCheck(p);
          Put(p, a, 0);
          Put(p, b, 0);
          Put(p, s, man);
          Put(p, rook, mover or cRook);
          if safe then
          begin
            Exit(True);
          end;
        end;
      end;
    end;
  end;
  Exit(False);
end;

function ManOf(letter: Integer): Integer;
var
  small, colour: Integer;
begin
  small := letter or 32;
  if letter = small then
  begin
    colour := cBlack;
  end
  else
  begin
    colour := cWhite;
  end;
  if small = Ord('p') then
  begin
    Exit(colour or cPawn);
  end;
  if small = Ord('n') then
  begin
    Exit(colour or cKnight);
  end;
  if small = Ord('b') then
  begin
    Exit(colour or cBishop);
  end;
  if small = Ord('r') then
  begin
    Exit(colour or cRook);
  end;
  if small = Ord('q') then
  begin
    Exit(colour or cQueen);
  end;
  if small = Ord('k') then
  begin
    Exit(colour or cKing);
  end;
  Exit(0);
end;

procedure ReadCastling(var p: TPosition; text: PByte; source: Integer; target: Integer);
var
  kingFile, i, letter, us, first, king, file2, f, wing, t38, right, sq: Integer;
  rookFiles: array[0..1] of Integer;
  white: Boolean;
  rooks: QWord;
begin
  kingFile := -1;
  rookFiles[0] := -1;
  rookFiles[1] := -1;
  p.Castling := 0;
  for i := source to target - 1 do
  begin
    letter := text[i] or 32;
    white := letter <> text[i];
    if white then
    begin
      us := cWhite;
    end
    else
    begin
      us := cBlack;
    end;
    if white then
    begin
      first := 0;
    end
    else
    begin
      first := 56;
    end;
    king := KingSquare(p, us) - first;
    file2 := -1;
    if (text[i] = Ord('-')) or (king < 0) or (king > 7) then
    begin
      Continue;
    end;
    rooks := Men(p, us or cRook);
    if letter = Ord('k') then
    begin
      for f := king + 1 to 8 - 1 do
      begin
        if (rooks and Bit(first + f)) <> 0 then
        begin
          file2 := f;
        end;
      end;
    end
    else if letter = Ord('q') then
    begin
      for f := king - 1 downto 0 do
      begin
        if (rooks and Bit(first + f)) <> 0 then
        begin
          file2 := f;
        end;
      end;
    end
    else if (letter >= Ord('a')) and (letter <= Ord('h')) and ((rooks and Bit(first + letter - Ord('a'))) <> 0) then
    begin
      file2 := letter - Ord('a');
    end;
    if file2 < 0 then
    begin
      Continue;
    end;
    if file2 > king then
    begin
      wing := 0;
    end
    else
    begin
      wing := 1;
    end;
    if ((kingFile >= 0) and (kingFile <> king)) or ((rookFiles[wing] >= 0) and (rookFiles[wing] <> file2)) then
    begin
      Continue;
    end;
    kingFile := king;
    rookFiles[wing] := file2;
    if white then
    begin
      t38 := 0;
    end
    else
    begin
      t38 := 2;
    end;
    right := t38 + wing;
    p.Castling := p.Castling or (1 shl right);
    p.CastlingRook[right] := Byte(first + file2);
  end;
  for sq := 0 to 64 - 1 do
  begin
    p.RightsAt[sq] := 0;
  end;
  if kingFile >= 0 then
  begin
    p.RightsAt[kingFile] := 3;
    p.RightsAt[56 + kingFile] := 12;
  end;
  for wing := 0 to 2 - 1 do
  begin
    if rookFiles[wing] < 0 then
    begin
      Continue;
    end;
    p.RightsAt[rookFiles[wing]] := Byte(1 shl wing);
    p.RightsAt[56 + rookFiles[wing]] := Byte(4 shl wing);
  end;
end;

function ReadNumber(text: PByte; source: Integer; target: Integer): Integer;
var
  n, i: Integer;
begin
  n := 0;
  if (target = source + 1) and (text[source] = Ord('-')) then
  begin
    Exit(0);
  end;
  for i := source to target - 1 do
  begin
    if (text[i] < Ord('0')) or (text[i] > Ord('9')) then
    begin
      Exit(-1);
    end;
    n := 10 * n + (text[i] - Ord('0'));
    if n > 9999 then
    begin
      n := 9999;
    end;
  end;
  Exit(n);
end;

function CastlingLetter(letter: Integer): Boolean;
var
  small: Integer;
begin
  small := letter or 32;
  Exit(((small >= Ord('a')) and (small <= Ord('h'))) or (small = Ord('k')) or (small = Ord('q')));
end;

function ReadFenBytes(var p: TPosition; text: PByte; n: Integer; strict: Boolean): Integer;
var
  start, finish: array[0..5] of Integer;
  fields, i, f, k, sq, rank, file2, letter, man, square, r, up, t39, problem: Integer;
  white, rights, stands: Boolean;
begin
  fields := 0;
  i := 0;
  BuildTables;
  for f := 0 to 6 - 1 do  { the fields; those after the side to move may be missing }
  begin
    start[f] := 0;
    finish[f] := 0;
  end;
  while (i < n) and (fields < 6) do
  begin
    while (i < n) and ((text[i] = Ord(' ')) or ((text[i] >= 9) and (text[i] <= 13))) do
    begin
      Inc(i);
    end;
    if i = n then
    begin
      Break;
    end;
    start[fields] := i;
    while (i < n) and (text[i] <> Ord(' ')) and ((text[i] < 9) or (text[i] > 13)) do
    begin
      Inc(i);
    end;
    finish[fields] := i;
    Inc(fields);
  end;
  if fields < 2 then
  begin
    Exit(cSyntax);
  end;
  for k := 0 to 16 - 1 do
  begin
    p.Bb[k] := 0;
  end;
  for sq := 0 to 64 - 1 do
  begin
    p.Board[sq] := 0;
  end;
  rank := 7;
  file2 := 0;
  for k := start[0] to finish[0] - 1 do
  begin
    letter := text[k];
    if letter = Ord('/') then
    begin
      if (file2 <> 8) or (rank = 0) then
      begin
        Exit(cSyntax);
      end;
      Dec(rank);
      file2 := 0;
    end
    else if (letter >= Ord('1')) and (letter <= Ord('8')) then
    begin
      Inc(file2, letter - Ord('0'));
    end
    else
    begin
      man := ManOf(letter);
      if (man = 0) or (file2 > 7) then
      begin
        Exit(cSyntax);
      end;
      Put(p, 8 * rank + file2, man);
      Inc(file2);
    end;
  end;
  if (file2 <> 8) or (rank <> 0) then
  begin
    Exit(cSyntax);
  end;
  if (finish[1] - start[1] <> 1) or ((text[start[1]] <> Ord('w')) and (text[start[1]] <> Ord('b'))) then
  begin
    Exit(cSyntax);
  end;
  white := text[start[1]] = Ord('w');
  rights := (finish[2] - start[2] > 1) or ((fields > 2) and (text[start[2]] <> Ord('-')));
  if rights then
  begin
    for k := start[2] to finish[2] - 1 do
    begin
      if not CastlingLetter(text[k]) then
      begin
        Exit(cSyntax);
      end;
    end;
  end;
  square := cNoSquare;
  if finish[3] - start[3] = 2 then
  begin
    f := text[start[3]] - Ord('a');
    r := text[start[3] + 1] - Ord('1');
    if not OnBoard(f, r) then
    begin
      Exit(cSyntax);
    end;
    square := 8 * r + f;
  end
  else if (fields > 3) and ((finish[3] - start[3] <> 1) or (text[start[3]] <> Ord('-'))) then
  begin
    Exit(cSyntax);
  end;
  if white then
  begin
    p.Side := cWhite;
  end
  else
  begin
    p.Side := cBlack;
  end;
  p.EnPassant := cNoSquare;
  p.Halfmove := ReadNumber(text, start[4], finish[4]);
  if (p.Halfmove < 0) or (ReadNumber(text, start[5], finish[5]) < 0) then
  begin
    Exit(cSyntax);
  end;
  if (Integer(PopCnt(Men(p, cWhite or cKing))) <> 1) or (Integer(PopCnt(Men(p, cBlack or cKing))) <> 1) then
  begin
    Exit(cKings);
  end;
  if ((Men(p, cWhite or cPawn) or Men(p, cBlack or cPawn)) and (cRank1 or cRank8)) <> 0 then
  begin
    Exit(cPawnRank);
  end;
  ReadCastling(p, text, start[2], finish[2]);
  if white then
  begin
    up := 8;
  end
  else
  begin
    up := -8;
  end;
  if square <> cNoSquare then
  begin
    if white then
    begin
      t39 := 5;
    end
    else
    begin
      t39 := 2;
    end;
    stands := ((square shr 3) = t39) and (p.Halfmove = 0) and (p.Board[square] = 0);
    if (not stands) or (p.Board[square + up] <> 0) or (p.Board[square - up] <> ((p.Side xor cWhite) or cPawn)) then
    begin
      square := cNoSquare;
    end;
  end;
  if AttackedBy(p, KingSquare(p, p.Side xor cWhite), p.Side, Occupied(p)) then
  begin
    Exit(cOpponentInCheck);
  end;
  if strict then
  begin
    problem := MaterialProblem(p);
    if problem <> cRead then
    begin
      Exit(problem);
    end;
    if (square <> cNoSquare) and (not CheckExplained(p, square, False)) then
    begin
      square := cNoSquare;
    end;
    if (square = cNoSquare) and InCheck(p) and ((p.Halfmove = 0) or (not CheckExplained(p, cNoSquare, True))) then
    begin
      if not CheckExplained(p, cNoSquare, False) then
      begin
        Exit(cChecks);
      end;
      p.Halfmove := 0;  { only a capture or a pawn move gives this check: the clock starts again }
    end;
  end;
  if (square <> cNoSquare) and CanCaptureEnPassant(p, square) then
  begin
    p.EnPassant := square;
  end;
  Exit(cRead);
end;

{ ==== 14. A game ==== }

function SameCode(k: PQWord; i: Integer; j: Integer): Boolean; inline;
begin
  Exit((k[i] = k[j]) and (k[i + 1] = k[j + 1]) and (k[i + 2] = k[j + 2]) and (k[i + 3] = k[j + 3]));
end;

{ The positions before this one that need to come only once more for the game to end. }
procedure FindDrawn(var g: TGame; repetition: Integer);
var
  s: PSearch;
  n, i, times, j: Integer;
begin
  s := g.Search;
  n := g.Length - 1;
  s^.UseDrawn := False;
  if n < 4 * (repetition - 2) + 1 then
  begin
    Exit;  { a position comes back at the earliest 4 plies later }
  end;
  SetClear(s^.Drawn);
  for i := 0 to n - 1 do
  begin
    times := 0;
    j := i - 2;
    while j + 2 < n do
    begin
      Inc(j, 2);
      if SameCode(@g.History[0], cWords * i, cWords * j) then
      begin
        Inc(times);
      end;
    end;
    if (times >= repetition - 1) and (SetPut(s^.Drawn, @g.History[0], cWords * i, 0) < 0) then
    begin
      s^.UseDrawn := True;
    end;
  end;
end;

{ Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new. }
procedure LowerFlags(var g: TGame; tests: Integer);
var
  p: PPosition;
  s: PSearch;
  t40, t41, ask, proven, open, deep, me, i, t42, t43, t44: Integer;
  first: array[0..1] of Integer;
begin
  p := @g.Position;
  s := g.Search;
  if g.BlackDownAt < 0 then
  begin
    t40 := cAskWhite;
  end
  else
  begin
    t40 := 0;
  end;
  if g.WhiteDownAt < 0 then
  begin
    t41 := cAskBlack;
  end
  else
  begin
    t41 := 0;
  end;
  ask := t40 or t41;
  if ask = 0 then
  begin
    Exit;
  end;
  if tests <> 0 then
  begin
    proven := StaticTests(p^, ask, tests);
  end
  else
  begin
    proven := 0;
  end;
  proven := StalematedSides(p^, ask, proven);
  if (ask and (not proven)) <> 0 then
  begin
    open := ask and (not proven);
    proven := proven or RunBoth(s^, p^, open, cDominoPlies, cDominoMoves);
    deep := 0;
    me := AskBit(p^.Side);
    for i := 0 to 2 - 1 do
    begin
      first[i] := s^.Failures[i];
      if ((open and (not proven) and (1 shl i)) <> 0) and (first[i] <> cMate) then
      begin
        deep := deep or (1 shl i);
      end;
    end;
    if ((deep and me) <> 0) and StuckMater(p^, p^.Side) then
    begin
      proven := proven or me;
      deep := deep and (not me);
    end;
    if deep <> 0 then
    begin
      proven := proven or RunBoth(s^, p^, deep, cDeepPlies, cDeepMoves);
    end;
    if (ask and (not proven)) <> 0 then
    begin
      if g.Threefold then
      begin
        t42 := 3;
      end
      else
      begin
        t42 := 5;
      end;
      FindDrawn(g, t42);
      for i := 0 to 2 - 1 do
      begin
        if i = 0 then
        begin
          t43 := cWhite;
        end
        else
        begin
          t43 := cBlack;
        end;
        if g.FiftyMoves then
        begin
          t44 := 100;
        end
        else
        begin
          t44 := 150;
        end;
        if ((ask and (not proven) and (1 shl i)) <> 0) and RunRules(s^, p^, t43, t44, first[i]) then
        begin
          proven := proven or (1 shl i);
        end;
      end;
    end;
  end;
  if (proven and cAskBlack) <> 0 then
  begin
    g.WhiteDownAt := g.Ply;
  end;
  if (proven and cAskWhite) <> 0 then
  begin
    g.BlackDownAt := g.Ply;
  end;
end;

{ How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position. }
procedure Judge(var g: TGame; tests: Integer);
var
  p: PPosition;
  stands, t45, t46: Integer;
begin
  p := @g.Position;
  stands := Standing(p^);
  if stands <> cPlaying then
  begin
    if stands = cStalemated then
    begin
      g.Result_ := cStalemate;
    end
    else if p^.Side = cWhite then
    begin
      g.Result_ := cBlackMates;
    end
    else
    begin
      g.Result_ := cWhiteMates;
    end;
    Exit;
  end;
  LowerFlags(g, tests);
  if g.FiftyMoves then
  begin
    t45 := 100;
  end
  else
  begin
    t45 := 150;
  end;
  if p^.Halfmove >= t45 then
  begin
    if g.FiftyMoves then
    begin
      g.Result_ := cFiftyMoves;
    end
    else
    begin
      g.Result_ := cSeventyFiveMoves;
    end;
  end
  else
  begin
    if g.Threefold then
    begin
      t46 := 3;
    end
    else
    begin
      t46 := 5;
    end;
    if g.Repetitions >= t46 then
    begin
      if g.Threefold then
      begin
        g.Result_ := cThreefold;
      end
      else
      begin
        g.Result_ := cFivefold;
      end;
    end
    else if (g.WhiteDownAt >= 0) and (g.BlackDownAt >= 0) then
    begin
      g.Result_ := cDeadPosition;
    end;
  end;
  g.PassantBefore := p^.EnPassant <> cNoSquare;
  g.CheckBefore := PawnCheck(p^);
end;

procedure GameOpen(var g: TGame; constref p: TPosition; fiftyMoves: Boolean; threefold: Boolean);
begin
  CopyPosition(g.Position, p);
  g.Result_ := cOngoing;
  g.Ply := 0;
  g.Repetitions := 1;
  g.WhiteDownAt := -1;
  g.BlackDownAt := -1;
  g.FiftyMoves := fiftyMoves;
  g.Threefold := threefold;
  g.Length := 1;
  WriteCode(p, @g.History[0], 0);
  Judge(g, cTestBoth);
end;

{ Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
  false when it is not legal or the game is over. }
function GamePlay(var g: TGame; source: Integer; target: Integer; promotion: Integer): Boolean;
var
  p: PPosition;
  c: TContext;
  flags, i, now, tests, t47: Integer;
  promotes: Boolean;
begin
  p := @g.Position;
  if (g.Result_ <> cOngoing) or (source < 0) or (source > 63) or (target < 0) or (target > 63) then
  begin
    Exit(False);
  end;
  if (Men(p^, p^.Side) and Bit(source)) = 0 then
  begin
    Exit(False);
  end;
  Look(p^, c);
  if (TargetsOf(p^, source, c) and Bit(target)) = 0 then
  begin
    Exit(False);
  end;
  flags := FlagsOf(p^, p^.Board[source] and 7, source, target);
  promotes := (flags and cFlagPromotion) <> 0;
  if (promotes <> (promotion <> 0)) or (promotes and (promotion <> cQueen) and (promotion <> cRook) and (promotion <> cBishop) and (promotion <> cKnight)) then
  begin
    Exit(False);
  end;
  Make(p^, source or (target shl 6) or (flags shl 12), promotion);
  Inc(g.Ply);
  { a position before a capture or a pawn move can never come back }
  if p^.Halfmove = 0 then
  begin
    g.Length := 0;
  end;
  if g.Length = cMaxHistory then
  begin
    for i := cWords to cMaxHistory * cWords - 1 do
    begin
      g.History[i - cWords] := g.History[i];
    end;
    Dec(g.Length);
  end;
  now := cWords * g.Length;
  WriteCode(p^, @g.History[0], now);
  Inc(g.Length);
  g.Repetitions := 1;
  i := now - 2 * cWords + 8;
  while i - 8 >= 0 do
  begin
    Dec(i, 8);
    if SameCode(@g.History[0], i, now) then
    begin
      Inc(g.Repetitions);
    end;
  end;
  if p^.Halfmove = 0 then
  begin
    tests := cTestBoth;
  end
  else if g.PassantBefore or g.CheckBefore then
  begin
    tests := cTestLock;
  end
  else
  begin
    tests := 0;
  end;
  if p^.EnPassant <> cNoSquare then
  begin
    t47 := 0;
  end
  else
  begin
    t47 := tests;
  end;
  Judge(g, t47);
  Exit(True);
end;

{ May the player to move claim a draw (the 50-move rule or threefold repetition)? }
function GameCanClaim(constref g: TGame): Boolean;
begin
  Exit((g.Result_ = cOngoing) and ((g.Position.Halfmove >= 100) or (g.Repetitions >= 3)));
end;

{ The result if the flag of White (white = true) or Black falls now, or that side resigns. }
function GameVerdict(constref g: TGame; white: Boolean; resigns: Boolean): Integer;
var
  t48: Integer;
begin
  if g.Result_ <> cOngoing then
  begin
    Exit(g.Result_);
  end;
  if white then
  begin
    t48 := g.BlackDownAt;
  end
  else
  begin
    t48 := g.WhiteDownAt;
  end;
  if t48 >= 0 then
  begin
    if resigns then
    begin
      Exit(cDrawOnResignation);
    end;
    Exit(cDrawOnTime);
  end;
  if white then
  begin
    if resigns then
    begin
      Exit(cBlackByResignation);
    end;
    Exit(cBlackOnTime);
  end;
  if resigns then
  begin
    Exit(cWhiteByResignation);
  end;
  Exit(cWhiteOnTime);
end;

{ ==== 15. The rest of the interface ==== }

function ReadFen(const fen: string; strict: Boolean; out p: TPosition): string;
var
  why: Integer;
  empty: Byte;
begin
  empty := 0;
  p := Default(TPosition);
  if fen = '' then
    why := ReadFenBytes(p, @empty, 0, strict)
  else
    why := ReadFenBytes(p, PByte(@fen[1]), Length(fen), strict);
  Result := cFenErrors[why];
end;

function NewSearch: PSearch;
begin
  New(Result);
  Result^ := Default(TSearch);
  SetStart(Result^.Seen);
  SetStart(Result^.Drawn);
  SetStart(Result^.RuleSeen);
  SetStart(Result^.RuleDead);
end;

procedure FreeSearch(s: PSearch);
begin
  Dispose(s);
end;

function NewGame(constref p: TPosition; fiftyMoves, threefold: Boolean): PGame;
begin
  New(Result);
  Result^ := Default(TGame);
  Result^.Search := NewSearch;
  GameOpen(Result^, p, fiftyMoves, threefold);
end;

procedure FreeGame(g: PGame);
begin
  FreeSearch(g^.Search);
  Dispose(g);
end;

end.
