// Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
// Bitboards, magic bitboards, moves made and taken back in place. A set of squares is an int of 64 bits, bit 0 = a1,
// so this runs natively and as WebAssembly, not where Dart is compiled to JavaScript.
// ignore_for_file: constant_identifier_names
import 'dart:typed_data';

final _lsbOf = Uint8List.fromList([
  0, 1, 2, 53, 3, 7, 54, 27, 4, 38, 41, 8, 34, 55, 48, 28, 62, 5, 39, 46, 44, 42, 22, 9, 24, 35, 59, 56, 49, 18, 29, 11,
  63, 52, 6, 26, 37, 40, 33, 47, 61, 45, 43, 21, 23, 58, 17, 10, 51, 25, 36, 32, 60, 20, 57, 16, 50, 31, 19, 15, 30, 14, 13, 12
]);

/// The lowest square of a set that is not empty.
@pragma('vm:prefer-inline')
int _lsb(int w) => _lsbOf[((w & -w) * 0x022FDD63CC95386D) >>> 58];

/// How many squares a set has.
int _count(int w) {
  w -= (w >>> 1) & 0x5555555555555555;
  w = (w & 0x3333333333333333) + ((w >>> 2) & 0x3333333333333333);
  return (((w + (w >>> 4)) & 0x0F0F0F0F0F0F0F0F) * 0x0101010101010101) >>> 56;
}

// ==== 1. Pieces, colours, squares ====

// A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
const int BLACK = 0;
const int WHITE = 8;
const int PAWN = 1;
const int KING = 2;
const int QUEEN = 3;
const int KNIGHT = 4;
const int ROOK = 5;
const int BISHOP = 6;
const int NO_SQUARE = -1;
const int MAX_MOVES = 256;

// A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
const int FLAG_CASTLE = 1;
const int FLAG_EN_PASSANT = 2;
const int FLAG_DOUBLE = 4;
const int FLAG_PROMOTION = 8;
final _PROMOTIONS = Uint8List.fromList([
  QUEEN, ROOK, BISHOP, KNIGHT
]);

// ==== 2. Bitboards ====

const int _ALL = 0xFFFFFFFFFFFFFFFF;
const int _FILE_A = 0x0101010101010101;
const int _FILE_H = 0x8080808080808080;
const int _FILE_AB = 0x0303030303030303;
const int _FILE_GH = 0xC0C0C0C0C0C0C0C0;
const int _RANK_1 = 0xFF;
const int _RANK_3 = 0x0000000000FF0000;
const int _RANK_6 = 0x0000FF0000000000;
const int _RANK_8 = 0xFF00000000000000;
const int _DARK_SQUARES = 0xAA55AA55AA55AA55;   // a1 is dark
@pragma('vm:prefer-inline')
int _bit(int sq) {
  return 1 << sq;
}

@pragma('vm:prefer-inline')
bool _several(int w) {
  return (w & (w - 1)) != 0;
}

// The two squares beside every square of the set.
@pragma('vm:prefer-inline')
int _sideways(int w) {
  return ((w << 1) & ~_FILE_A) | ((w >>> 1) & ~_FILE_H);
}

@pragma('vm:prefer-inline')
int _sideways2(int w) {
  return ((w << 2) & ~_FILE_AB) | ((w >>> 2) & ~_FILE_GH);
}

@pragma('vm:prefer-inline')
int _north(int w) {
  return w << 8;
}

@pragma('vm:prefer-inline')
int _south(int w) {
  return w >>> 8;
}

// Every square of the set and its eight neighbours.
@pragma('vm:prefer-inline')
int _zone(int w) {
  final int v = w | (w << 8) | (w >>> 8);
  return v | _sideways(v);
}

// The four diagonal neighbours of every square of the set.
@pragma('vm:prefer-inline')
int _diagonal(int w) {
  return _sideways((w << 8) | (w >>> 8));
}

// What pawns attack: White's north, Black's south.
@pragma('vm:prefer-inline')
int _pawnHits(int p, bool white) {
  return white ? _sideways(p << 8) : _sideways(p >>> 8);
}

// One step the way a side's pawns go.
@pragma('vm:prefer-inline')
int _ahead(int p, bool white) {
  return white ? p << 8 : p >>> 8;
}

// The tables, filled once by _buildTables.
final _knightFrom = Uint64List(64);
final _kingFrom = Uint64List(64);
final _whitePawnFrom = Uint64List(64);
final _blackPawnFrom = Uint64List(64);
final _between = Uint64List(4096);   // [a << 6 | b]: the squares strictly between a and b on one line
final _lineOf = Uint64List(4096);   // the whole line through a and b
final _rookMask = Uint64List(64);
final _bishopMask = Uint64List(64);
final _rookShift = Int32List(64);
final _bishopShift = Int32List(64);
final _rookAt = Int32List(64);
final _bishopAt = Int32List(64);
final _sliderFrom = Uint64List(107648);   // the magic bitboards' attack sets, rooks and bishops
final _rookOpen = Uint64List(64);   // on an empty board
final _bishopOpen = Uint64List(64);
final _bitsIn = Uint8List(512);   // how many bits a number below 512 has
bool _tablesBuilt = false;

// Magic numbers, found once by random search; building the tables checks every one of them.
final _ROOK_MAGIC = Uint64List.fromList([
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
  0x8002002004100802, 0x30010002084C0007, 0x0888221800813004, 0x4000002840840112
]);
final _BISHOP_MAGIC = Uint64List.fromList([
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
  0x0104000012A02200, 0x0200881003300100, 0x0140400202840100, 0x0402020801010201
]);
@pragma('vm:prefer-inline')
int _rookFrom(int sq, int occ) {
  return _sliderFrom[_rookAt[sq] + (((occ & _rookMask[sq]) * _ROOK_MAGIC[sq]) >>> _rookShift[sq])];
}

@pragma('vm:prefer-inline')
int _bishopFrom(int sq, int occ) {
  return _sliderFrom[_bishopAt[sq] + (((occ & _bishopMask[sq]) * _BISHOP_MAGIC[sq]) >>> _bishopShift[sq])];
}

// Of the bishops and rooks (queens are both), those that see sq with the board occupied as occ.
@pragma('vm:prefer-inline')
int _slidersOn(int sq, int occ, int bishops, int rooks) {
  return (_bishopFrom(sq, occ) & bishops) | (_rookFrom(sq, occ) & rooks);
}

@pragma('vm:prefer-inline')
int _snipersOn(int sq, int bishops, int rooks) {
  return (_bishopOpen[sq] & bishops) | (_rookOpen[sq] & rooks);
}

@pragma('vm:prefer-inline')
int _squaresBetween(int a, int b) {
  return _between[(a << 6) | b];
}

@pragma('vm:prefer-inline')
int _lineThrough(int a, int b) {
  return _lineOf[(a << 6) | b];
}

bool _onBoard(int file, int rank) {
  return file >= 0 && file < 8 && rank >= 0 && rank < 8;
}

// The squares from sq on in one direction, up to and with the first one of occ.
int _ray(int sq, int df, int dr, int occ) {
  int w = 0;
  int f = (sq & 7) + df;
  int r = (sq >> 3) + dr;
  while (_onBoard(f, r)) {
    final int b = _bit(8 * r + f);
    w |= b;
    if ((occ & b) != 0) {
      break;
    }
    f += df;
    r += dr;
  }
  return w;
}

int _rookRays(int sq, int occ) {
  return _ray(sq, 1, 0, occ) | _ray(sq, -1, 0, occ) | _ray(sq, 0, 1, occ) | _ray(sq, 0, -1, occ);
}

int _bishopRays(int sq, int occ) {
  return _ray(sq, 1, 1, occ) | _ray(sq, 1, -1, occ) | _ray(sq, -1, 1, occ) | _ray(sq, -1, -1, occ);
}

// The attack sets of a rook or a bishop on sq for every occupancy of its mask, from sliderFrom[at] on.
int _fillMagic(int sq, bool rook, int at) {
  final int fileEnds = _RANK_1 | _RANK_8;
  final int rankEnds = _FILE_A | _FILE_H;
  final int edges = (fileEnds & ~(_RANK_1 << (sq & 56))) | (rankEnds & ~(_FILE_A << (sq & 7)));
  final int mask = (rook ? _rookRays(sq, 0) : _bishopRays(sq, 0)) & ~edges;
  final int magic = rook ? _ROOK_MAGIC[sq] : _BISHOP_MAGIC[sq];
  int occ = 0;
  final int bits = _count(mask);
  final int size = 1 << bits;
  for (int i = 0; i < size; i++) {
    final int set_ = rook ? _rookRays(sq, occ) : _bishopRays(sq, occ);
    final int slot = at + ((occ * magic) >>> (64 - bits));
    if (_sliderFrom[slot] != 0 && _sliderFrom[slot] != set_) {
      throw StateError("a magic number is wrong");
    }
    _sliderFrom[slot] = set_;
    occ = (occ - mask) & mask;
  }
  if (rook) {
    _rookMask[sq] = mask;
    _rookShift[sq] = 64 - bits;
    _rookAt[sq] = at;
  } else {
    _bishopMask[sq] = mask;
    _bishopShift[sq] = 64 - bits;
    _bishopAt[sq] = at;
  }
  return at + size;
}

void _buildTables() {
  if (_tablesBuilt) {
    return;
  }
  int at = 0;
  for (int i = 1; i < 512; i++) {
    _bitsIn[i] = _bitsIn[i >> 1] + (i & 1);
  }
  for (int sq = 0; sq < 64; sq++) {
    final int b = _bit(sq);
    final int one = _sideways(b);
    final int two = _sideways2(b);
    _knightFrom[sq] = (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8);
    _kingFrom[sq] = _zone(b) & ~b;
    _whitePawnFrom[sq] = _sideways(b << 8);
    _blackPawnFrom[sq] = _sideways(b >>> 8);
  }
  for (int sq = 0; sq < 64; sq++) {
    at = _fillMagic(sq, true, at);
  }
  for (int sq = 0; sq < 64; sq++) {
    at = _fillMagic(sq, false, at);
  }
  for (int sq = 0; sq < 64; sq++) {
    _rookOpen[sq] = _rookFrom(sq, 0);
    _bishopOpen[sq] = _bishopFrom(sq, 0);
  }
  for (int a = 0; a < 64; a++) {
    for (int b = 0; b < 64; b++) {
      final int ab = _bit(a) | _bit(b);
      if ((_rookOpen[a] & _bit(b)) != 0) {
        _between[(a << 6) | b] = _rookFrom(a, ab) & _rookFrom(b, ab);
        _lineOf[(a << 6) | b] = (_rookOpen[a] & _rookOpen[b]) | ab;
      }
      if ((_bishopOpen[a] & _bit(b)) != 0) {
        _between[(a << 6) | b] = _bishopFrom(a, ab) & _bishopFrom(b, ab);
        _lineOf[(a << 6) | b] = (_bishopOpen[a] & _bishopOpen[b]) | ab;
      }
    }
  }
  _tablesBuilt = true;
}

// ==== 3. The position ====

class Position {
  final bb = Uint64List(16);   // the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
  int side = 0;   // the side to move
  int enPassant = 0;   // the en passant square, only while a legal capture onto it exists
  int halfmove = 0;   // plies since the last capture or pawn move
  int castling = 0;   // rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
  final board = Uint8List(64);   // the man on each square
  final rightsAt = Uint8List(64);   // the rights lost when a man leaves or lands on a square
  final castlingRook = Uint8List(4);   // the square of each right's rook
}

@pragma('vm:prefer-inline')
int _men(Position p, int man) {
  return p.bb[man];
}

@pragma('vm:prefer-inline')
int _occupied(Position p) {
  return p.bb[WHITE] | p.bb[BLACK];
}

@pragma('vm:prefer-inline')
int _kingSquare(Position p, int colour) {
  return _lsb(p.bb[colour | KING]);
}

void _copyPosition(Position to, Position from) {
  to.side = from.side;
  to.enPassant = from.enPassant;
  to.halfmove = from.halfmove;
  to.castling = from.castling;
  for (int i = 0; i < 16; i++) {
    to.bb[i] = from.bb[i];
  }
  for (int i = 0; i < 64; i++) {
    to.board[i] = from.board[i];
  }
  for (int i = 0; i < 64; i++) {
    to.rightsAt[i] = from.rightsAt[i];
  }
  for (int i = 0; i < 4; i++) {
    to.castlingRook[i] = from.castlingRook[i];
  }
}

// ==== 4. Attacks ====

// Does colour `by` attack sq, with the board occupied as occ?
bool _attackedBy(Position p, int sq, int by, int occ) {
  final int pawn = by == WHITE ? _blackPawnFrom[sq] : _whitePawnFrom[sq];
  if ((pawn & _men(p, by | PAWN)) != 0) {
    return true;
  }
  if ((_knightFrom[sq] & _men(p, by | KNIGHT)) != 0) {
    return true;
  }
  if ((_kingFrom[sq] & _men(p, by | KING)) != 0) {
    return true;
  }
  final int queens = _men(p, by | QUEEN);
  final int rooks = _men(p, by | ROOK) | queens;
  final int bishops = _men(p, by | BISHOP) | queens;
  if ((_rookOpen[sq] & rooks) != 0 && (_rookFrom(sq, occ) & rooks) != 0) {
    return true;
  }
  return (_bishopOpen[sq] & bishops) != 0 && (_bishopFrom(sq, occ) & bishops) != 0;
}

// Is the side to move in check?
bool _inCheck(Position p) {
  return _attackedBy(p, _kingSquare(p, p.side), p.side ^ WHITE, _occupied(p));
}

// Every square colour `by` attacks, or defends, with the board occupied as occ.
int _attacksOf(Uint64List bb, int by, int occ) {
  int a = _pawnHits(bb[by | PAWN], by == WHITE) | _kingFrom[_lsb(bb[by | KING])];
  final int n = bb[by | KNIGHT];
  if (n != 0) {
    final int one = _sideways(n);
    final int two = _sideways2(n);
    a |= (one << 16) | (one >>> 16) | (two << 8) | (two >>> 8);
  }
  int r = bb[by | ROOK] | bb[by | QUEEN];
  while (r != 0) {
    a |= _rookFrom(_lsb(r), occ);
    r &= r - 1;
  }
  int b = bb[by | BISHOP] | bb[by | QUEEN];
  while (b != 0) {
    a |= _bishopFrom(_lsb(b), occ);
    b &= b - 1;
  }
  return a;
}

// Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
bool _enPassantLegal(Position p, int from, int to) {
  final int us = p.side;
  final int them = us ^ WHITE;
  final int king = _kingSquare(p, us);
  final int captured = _bit(to ^ 8);
  final int occ = (_occupied(p) & ~_bit(from) & ~captured) | _bit(to);
  final int pawn = us == WHITE ? _whitePawnFrom[king] : _blackPawnFrom[king];
  if ((pawn & _men(p, them | PAWN) & ~captured) != 0) {
    return false;
  }
  if ((_knightFrom[king] & _men(p, them | KNIGHT)) != 0) {
    return false;
  }
  final int queens = _men(p, them | QUEEN);
  if ((_rookFrom(king, occ) & (_men(p, them | ROOK) | queens)) != 0) {
    return false;
  }
  return (_bishopFrom(king, occ) & (_men(p, them | BISHOP) | queens)) == 0;
}

// Can a pawn of the side to move legally capture onto sq en passant?
bool _canCaptureEnPassant(Position p, int sq) {
  int w = (p.side == WHITE ? _blackPawnFrom[sq] : _whitePawnFrom[sq]) & _men(p, p.side | PAWN);
  while (w != 0) {
    if (_enPassantLegal(p, _lsb(w), sq)) {
      return true;
    }
    w &= w - 1;
  }
  return false;
}

// ==== 5. Legal moves ====

// What the moves of a position have in common: the king to move, how many men check it (2: two or
// more), the squares that answer a check (all of them when there is none), and the pinned men.
class Context {
  int king = 0;
  int checks = 0;
  int evade = 0;
  int pinned = 0;
}

@pragma('vm:prefer-inline')
void _look(Position p, Context c) {
  final int us = p.side;
  final int them = us ^ WHITE;
  final int king = _kingSquare(p, us);
  final int occ = _occupied(p);
  final int queens = _men(p, them | QUEEN);
  final int rooks = _men(p, them | ROOK) | queens;
  final int bishops = _men(p, them | BISHOP) | queens;
  final int pawn = us == WHITE ? _whitePawnFrom[king] : _blackPawnFrom[king];
  int check = (_knightFrom[king] & _men(p, them | KNIGHT)) | (pawn & _men(p, them | PAWN));
  int pinned = 0;
  int snipers = (_rookOpen[king] & rooks) | (_bishopOpen[king] & bishops);
  while (snipers != 0) {   // sliders on a line with the king: a check, or a pin when one man stands between
    final int s = _lsb(snipers);
    final int onLine = _between[(king << 6) | s] & occ;
    snipers &= snipers - 1;
    if (onLine == 0) {
      check |= _bit(s);
    } else if (!_several(onLine)) {
      pinned |= onLine & _men(p, us);
    }
  }
  c.king = king;
  c.pinned = pinned;
  c.checks = check == 0 ? 0 : _several(check) ? 2 : 1;
  c.evade = check == 0 ? _ALL : _several(check) ? 0 : _between[(king << 6) | _lsb(check)] | check;
}

// Is the way free for the king on `king` to castle with its rook on `rook`?
bool _castlingOpen(int occ, int king, int rook) {
  final int rank = king & 56;
  final int kingTo = rank | (rook > king ? 6 : 2);
  final int rookTo = rank | (rook > king ? 5 : 3);
  final int way = _between[(king << 6) | kingTo] | _between[(rook << 6) | rookTo] | _bit(kingTo) | _bit(rookTo);
  return (way & occ & ~_bit(king) & ~_bit(rook)) == 0;
}

// And safe? attacks: what the other side attacks, the king off the board; it gives no check.
bool _castlingSafe(Position p, int king, int rook, int attacks) {
  final int them = p.side ^ WHITE;
  final int rank = king & 56;
  final int kingTo = rank | (rook > king ? 6 : 2);
  final int rookTo = rank | (rook > king ? 5 : 3);
  if (((_between[(king << 6) | kingTo] | _bit(kingTo)) & attacks) != 0) {
    return false;
  }
  // the rook may have stood in a rook's way
  final int after = (_occupied(p) & ~_bit(king) & ~_bit(rook)) | _bit(kingTo) | _bit(rookTo);
  return (_rookFrom(kingTo, after) & (_men(p, them | ROOK) | _men(p, them | QUEEN))) == 0;
}

// The legal targets of the king of the side to move: its steps and its castlings.
int _kingTargets(Position p, Context c) {
  final int us = p.side;
  final int king = c.king;
  final int occ = _occupied(p);
  int targets = _kingFrom[king] & ~_men(p, us);
  int castles = 0;
  if (p.castling != 0 && c.checks == 0) {
    final int first = us == WHITE ? 0 : 2;
    for (int i = first; i < first + 2; i++) {
      if (((p.castling >> i) & 1) != 0 && _castlingOpen(occ, king, p.castlingRook[i])) {
        castles |= _bit(p.castlingRook[i]);
      }
    }
  }
  if ((targets | castles) == 0) {
    return 0;
  }
  final int attacks = _attacksOf(p.bb, us ^ WHITE, occ & ~_bit(king));
  targets &= ~attacks;
  while (castles != 0) {
    final int rook = _lsb(castles);
    castles &= castles - 1;
    if (_castlingSafe(p, king, rook, attacks)) {
      targets |= _bit(rook);
    }
  }
  return targets;
}

// The legal targets of the man on from, a man of the side to move.
@pragma('vm:prefer-inline')
int _targetsOf(Position p, int from, Context c) {
  final int kind = p.board[from] & 7;
  final int us = p.side;
  if (kind == KING) {
    return _kingTargets(p, c);
  }
  int allowed = c.evade;
  if ((c.pinned & _bit(from)) != 0) {
    allowed &= _lineOf[(c.king << 6) | from];
  }
  if (kind == PAWN) {
    final bool white = us == WHITE;
    final int empty = ~_occupied(p);
    final int one = _ahead(_bit(from), white) & empty;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & empty;
    final int hits = white ? _whitePawnFrom[from] : _blackPawnFrom[from];
    int targets = (one | two | (hits & _men(p, us ^ WHITE))) & allowed;
    if (p.enPassant != NO_SQUARE && (hits & _bit(p.enPassant)) != 0 && _enPassantLegal(p, from, p.enPassant)) {
      targets |= _bit(p.enPassant);
    }
    return targets;
  }
  allowed &= ~_men(p, us);
  if (kind == KNIGHT) {
    return _knightFrom[from] & allowed;
  }
  if (kind == BISHOP) {
    return _bishopFrom(from, _occupied(p)) & allowed;
  }
  if (kind == ROOK) {
    return _rookFrom(from, _occupied(p)) & allowed;
  }
  return (_rookFrom(from, _occupied(p)) | _bishopFrom(from, _occupied(p))) & allowed;
}

// The flags of the move from -> to of a man of this kind.
@pragma('vm:prefer-inline')
int _flagsOf(Position p, int kind, int from, int to) {
  if (kind == PAWN) {
    if (to == p.enPassant) {
      return FLAG_EN_PASSANT;
    }
    if (to == from + 16 || from == to + 16) {
      return FLAG_DOUBLE;
    }
    return to < 8 || to > 55 ? FLAG_PROMOTION : 0;
  }
  if (kind == KING && (_men(p, p.side) & _bit(to)) != 0) {
    return FLAG_CASTLE;
  }
  return 0;
}

// The pawns of the side to move that no move is left to, pins and checks aside.
@pragma('vm:prefer-inline')
int _stuckPawns(Position p) {
  if (p.enPassant != NO_SQUARE) {
    return 0;
  }
  final int empty = ~_occupied(p);
  final int enemies = _men(p, p.side ^ WHITE);
  final int free = p.side == WHITE ? (empty >>> 8) | _sideways(enemies >>> 8) : (empty << 8) | _sideways(enemies << 8);
  return _men(p, p.side | PAWN) & ~free;
}

// Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
// promotion once), and returns how many they are.
int _writeMoves(Position p, Int32List out_, int at) {
  final c = Context();
  _look(p, c);
  int n = at;
  int own = _men(p, p.side) & ~_stuckPawns(p);
  while (own != 0) {
    final int from = _lsb(own);
    final int kind = p.board[from] & 7;
    int targets = _targetsOf(p, from, c);
    own &= own - 1;
    while (targets != 0) {
      final int to = _lsb(targets);
      targets &= targets - 1;
      out_[n] = from | (to << 6) | (_flagsOf(p, kind, from, to) << 12);
      n++;
    }
  }
  return n - at;
}

// The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
int legalMoves(Position p, Int32List out_) {
  return _writeMoves(p, out_, 0);
}

// How many legal moves there are, each promotion counted.
int _countMoves(Position p) {
  final c = Context();
  _look(p, c);
  int n = 0;
  int own = _men(p, p.side);
  final int pawns = _men(p, p.side | PAWN) & ~c.pinned;
  if (p.enPassant == NO_SQUARE) {   // the pawns that are not pinned, all at once
    final bool white = p.side == WHITE;
    final int empty = ~_occupied(p);
    final int enemies = _men(p, p.side ^ WHITE);
    final int last = white ? _RANK_8 : _RANK_1;
    int one = _ahead(pawns, white) & empty;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & empty & c.evade;
    final int up = _ahead(pawns, white);
    final int left = (up >>> 1) & ~_FILE_H & enemies & c.evade;
    final int right = (up << 1) & ~_FILE_A & enemies & c.evade;
    one &= c.evade;
    n = _count(one) + _count(two) + _count(left) + _count(right);
    if (((one | left | right) & last) != 0) {
      n += 3 * (_count(one & last) + _count(left & last) + _count(right & last));
    }
    own &= ~pawns;
  }
  while (own != 0) {
    final int from = _lsb(own);
    final int targets = _targetsOf(p, from, c);
    own &= own - 1;
    n += _count(targets);
    if ((p.board[from] & 7) == PAWN) {
      n += 3 * _count(targets & (_RANK_1 | _RANK_8));
    }
  }
  return n;
}

// How the side to move stands: PLAYING while it has a legal move.
const int PLAYING = 0;
const int STALEMATED = 1;
const int MATED = 2;
int _standing(Position p) {
  final c = Context();
  _look(p, c);
  final int us = p.side;
  final int own = _men(p, us);
  final int occ = _occupied(p);
  if (c.checks == 0) {   // out of check, any move of a man that is not pinned will do: no attack map needed
    final int free = ~c.pinned;
    final int pawns = _men(p, us | PAWN) & free;
    if ((_ahead(pawns, us == WHITE) & ~occ) != 0) {
      return PLAYING;
    }
    int w = _men(p, us | KNIGHT) & free;
    while (w != 0) {
      if ((_knightFrom[_lsb(w)] & ~own) != 0) {
        return PLAYING;
      }
      w &= w - 1;
    }
    w = (_men(p, us | BISHOP) | _men(p, us | QUEEN)) & free;
    while (w != 0) {
      if ((_bishopFrom(_lsb(w), occ) & ~own) != 0) {
        return PLAYING;
      }
      w &= w - 1;
    }
    w = (_men(p, us | ROOK) | _men(p, us | QUEEN)) & free;
    while (w != 0) {
      if ((_rookFrom(_lsb(w), occ) & ~own) != 0) {
        return PLAYING;
      }
      w &= w - 1;
    }
  }
  if (_kingTargets(p, c) != 0) {
    return PLAYING;
  }
  if (c.checks == 2 && p.enPassant == NO_SQUARE) {
    return MATED;
  }
  int rest = own & ~_stuckPawns(p) & ~_bit(c.king);
  while (rest != 0) {
    if (_targetsOf(p, _lsb(rest), c) != 0) {
      return PLAYING;
    }
    rest &= rest - 1;
  }
  return c.checks > 0 ? MATED : STALEMATED;
}

// ==== 6. Moves made and taken back ====

// Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
// unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
@pragma('vm:prefer-inline')
int _make(Position p, int move, int promotion) {
  final int from = move & 63;
  final int to = (move >> 6) & 63;
  final int flags = move >> 12;
  final int us = p.side;
  final int them = us ^ WHITE;
  final int man = p.board[from];
  int captured = 0;
  final int castling = p.castling;
  final int halfmove = p.halfmove;
  final int enPassant = p.enPassant;
  final int f = _bit(from);
  final int t = _bit(to);
  if ((flags & FLAG_CASTLE) != 0) {
    final int rook = us | ROOK;
    final int rank = from & 56;
    final int kingTo = rank | (to > from ? 6 : 2);
    final int rookTo = rank | (to > from ? 5 : 3);
    p.bb[man] ^= f ^ _bit(kingTo);
    p.bb[rook] ^= t ^ _bit(rookTo);
    p.bb[us] ^= f ^ t ^ _bit(kingTo) ^ _bit(rookTo);
    p.board[from] = 0;
    p.board[to] = 0;
    p.board[kingTo] = man;
    p.board[rookTo] = rook;
    p.halfmove = halfmove + 1;
  } else {
    captured = p.board[to];
    if (captured != 0) {
      p.bb[captured] ^= t;
      p.bb[them] ^= t;
    } else if ((flags & FLAG_EN_PASSANT) != 0) {
      p.bb[them | PAWN] ^= _bit(to ^ 8);
      p.bb[them] ^= _bit(to ^ 8);
      p.board[to ^ 8] = 0;
    }
    final int now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man;
    p.bb[man] ^= f;
    p.bb[now] ^= t;
    p.bb[us] ^= f | t;
    p.board[from] = 0;
    p.board[to] = now;
    p.halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1;
  }
  if (castling != 0) {
    p.castling = castling & ~(p.rightsAt[from] | p.rightsAt[to]);
  }
  p.side = them;
  p.enPassant = NO_SQUARE;
  if ((flags & FLAG_DOUBLE) != 0 && _canCaptureEnPassant(p, (from + to) >> 1)) {
    p.enPassant = (from + to) >> 1;
  }
  return move | (man << 16) | (captured << 20) | (castling << 24) | ((enPassant + 1) << 28) | (halfmove << 35);
}

// Takes back a move, from what make returned.
@pragma('vm:prefer-inline')
void _unmake(Position p, int undo) {
  final int low = undo & 0x000000000FFFFFFF;
  final int from = low & 63;
  final int to = (low >> 6) & 63;
  final int flags = (low >> 12) & 15;
  final int man = (low >> 16) & 15;
  final int captured = (low >> 20) & 15;
  final int them = p.side;
  final int us = them ^ WHITE;
  final int f = _bit(from);
  final int t = _bit(to);
  if ((flags & FLAG_CASTLE) != 0) {
    final int rook = us | ROOK;
    final int rank = from & 56;
    final int kingTo = rank | (to > from ? 6 : 2);
    final int rookTo = rank | (to > from ? 5 : 3);
    p.bb[man] ^= f ^ _bit(kingTo);
    p.bb[rook] ^= t ^ _bit(rookTo);
    p.bb[us] ^= f ^ t ^ _bit(kingTo) ^ _bit(rookTo);
    p.board[kingTo] = 0;
    p.board[rookTo] = 0;
    p.board[from] = man;
    p.board[to] = rook;
  } else {
    p.bb[p.board[to]] ^= t;
    p.bb[man] ^= f;
    p.bb[us] ^= f | t;
    p.board[from] = man;
    p.board[to] = captured;
    if (captured != 0) {
      p.bb[captured] ^= t;
      p.bb[them] ^= t;
    } else if ((flags & FLAG_EN_PASSANT) != 0) {
      p.bb[them | PAWN] ^= _bit(to ^ 8);
      p.bb[them] ^= _bit(to ^ 8);
      p.board[to ^ 8] = them | PAWN;
    }
  }
  p.side = us;
  p.castling = (low >> 24) & 15;
  p.enPassant = ((undo >>> 28) & 0x7F) - 1;
  p.halfmove = undo >>> 35;
}

// The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
int _linesOf(Position p, int depth, Int32List moves, int at) {
  if (depth == 1) {
    return _countMoves(p);
  }
  final int n = _writeMoves(p, moves, at);
  int lines = 0;
  for (int i = at; i < at + n; i++) {
    final int choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
    for (int c = 0; c < choices; c++) {
      final int undo = _make(p, moves[i], _PROMOTIONS[c]);
      lines += _linesOf(p, depth - 1, moves, at + MAX_MOVES);
      _unmake(p, undo);
    }
  }
  return lines;
}

int perft(Position p, int depth) {
  if (depth <= 0) {
    return 1;
  }
  final Int32List moves = Int32List(MAX_MOVES * depth);
  final int lines = _linesOf(p, depth, moves, 0);
  return lines;
}

// ==== 7. The code of a position, and sets of positions ====

// The exact code of a position, four words: three bit planes of the kinds and one of the white men.
// The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
// and with Black to move the last word is turned over. Equal codes are equal positions.
const int WORDS = 4;
@pragma('vm:prefer-inline')
void _writeCode(Position p, Uint64List out_, int at) {
  final Uint64List b = p.bb;
  final int pawns = b[1] | b[9];
  final int kings = b[2] | b[10];
  final int queens = b[3] | b[11];
  final int knights = b[4] | b[12];
  final int rooks = b[5] | b[13];
  final int bishops = b[6] | b[14];
  int middle = kings | queens | bishops;
  int last = b[WHITE];
  if (p.castling != 0) {
    for (int i = 0; i < 4; i++) {
      if (((p.castling >> i) & 1) != 0) {
        middle |= _bit(p.castlingRook[i]);
      }
    }
  }
  if (p.enPassant != NO_SQUARE) {
    last |= _bit(p.enPassant);
  }
  out_[at] = pawns | queens | rooks;
  out_[at + 1] = middle;
  out_[at + 2] = knights | rooks | bishops;
  out_[at + 3] = p.side == WHITE ? last : ~last;
}

// A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
// a new generation. A slot is generation << 16 | tag and the four words of the code.
const int SLOT = 5;
const int FIRST_BITS = 8;
class PositionSet {
  Uint64List slots = Uint64List(0);   // 1 << bits slots, with room for 1 << room
  Uint64List spare = Uint64List(0);   // the table before the last growth, for the next one
  int bits = 0;
  int room = 0;
  int spareRoom = 0;
  int generation = 0;
  int used = 0;
}

void _setStart(PositionSet s) {
  s.bits = FIRST_BITS;
  s.room = FIRST_BITS;
  s.generation = 1;
  s.used = 0;
  s.spareRoom = 0;
  s.slots = Uint64List(SLOT << FIRST_BITS);
  s.spare = Uint64List(SLOT);
}

void _setClear(PositionSet s) {
  while (s.bits > FIRST_BITS && 40 * s.used < (7 << s.bits)) {
    s.bits--;   // as large as the last search needed
  }
  if (s.generation > 2147483392) {
    s.generation = 0;
    for (int i = 0; i < (SLOT << s.room); i++) {
      s.slots[i] = 0;
    }
    for (int i = 0; i < (SLOT << s.spareRoom); i++) {
      s.spare[i] = 0;
    }
  }
  s.generation++;
  s.used = 0;
}

// Where in a table of 1 << bits slots the search for a code begins.
@pragma('vm:prefer-inline')
int _codeHash(int a, int b, int c, int d, int bits) {
  final int mixed = a ^ ((b << 16) | (b >>> 48)) ^ ((c << 32) | (c >>> 32)) ^ ((d << 48) | (d >>> 16));
  return (mixed * 0x9E3779B97F4A7C15) >>> (64 - bits);
}

// The slot of the code k[at..]: its own, or the free one where it goes.
@pragma('vm:prefer-inline')
int _setFind(PositionSet s, Uint64List k, int at) {
  final int a = k[at];
  final int b = k[at + 1];
  final int c = k[at + 2];
  final int d = k[at + 3];
  int slot = _codeHash(a, b, c, d, s.bits);
  final int last = (1 << s.bits) - 1;
  int i = SLOT * slot;
  while ((s.slots[i] >>> 16) == s.generation && (s.slots[i + 1] != a || s.slots[i + 2] != b || s.slots[i + 3] != c || s.slots[i + 4] != d)) {
    slot = (slot + 1) & last;
    i = SLOT * slot;
  }
  return i;
}

// Twice the slots: the positions move into the other table, under a new generation.
void _setGrow(PositionSet s) {
  final Uint64List old = s.slots;
  final int size = 1 << s.bits;
  final int before = s.generation;
  final int room = s.room;
  s.bits++;
  if (s.spareRoom < s.bits) {
    s.spare = Uint64List(SLOT << s.bits);
    s.spareRoom = s.bits;
  }
  s.slots = s.spare;
  s.room = s.spareRoom;
  s.spare = old;
  s.spareRoom = room;
  s.generation++;
  for (int i = 0; i < SLOT * size; i += 5) {
    if ((old[i] >>> 16) != before) {
      continue;
    }
    final int to = _setFind(s, old, i + 1);
    s.slots[to] = (s.generation << 16) | (old[i] & 0x000000000000FFFF);
    for (int j = 1; j < SLOT; j++) {
      s.slots[to + j] = old[i + j];
    }
  }
}

@pragma('vm:prefer-inline')
bool _setHas(PositionSet s, Uint64List k, int at) {
  return (s.slots[_setFind(s, k, at)] >>> 16) == s.generation;
}

// The tag of the code, or -1 when it is not in the set; then it is added with `tag`.
@pragma('vm:prefer-inline')
int _setPut(PositionSet s, Uint64List k, int at, int tag) {
  final int i = _setFind(s, k, at);
  if ((s.slots[i] >>> 16) == s.generation) {
    return s.slots[i] & 0x000000000000FFFF;
  }
  s.slots[i] = (s.generation << 16) | tag;
  for (int j = 0; j < WORDS; j++) {
    s.slots[i + 1 + j] = k[at + j];
  }
  s.used++;
  if (10 * s.used > (7 << s.bits)) {
    _setGrow(s);
  }
  return -1;
}

// A new tag for a code of the set.
@pragma('vm:prefer-inline')
void _setTag(PositionSet s, Uint64List k, int at, int tag) {
  final int i = _setFind(s, k, at);
  s.slots[i] = (s.generation << 16) | tag;
}

// ==== 8. The static tests: the sides that can never be mated ====

// The side asked about is the one that is to be proven unable to be mated (the flagged side); the
// other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
// these bits.
const int ASK_WHITE = 1;
const int ASK_BLACK = 2;
const int ASK_BOTH = 3;
@pragma('vm:prefer-inline')
int _askBit(int colour) {
  return colour == WHITE ? ASK_WHITE : ASK_BLACK;
}

// The material test: has the mater of `flagged` too little material to mate at all?
bool _materialTest(Position p, int flagged) {
  final int mater = flagged ^ WHITE;
  if ((_men(p, mater | ROOK) | _men(p, mater | QUEEN)) != 0) {
    return false;
  }
  final int knights = _men(p, mater | KNIGHT);
  final int bishops = _men(p, mater | BISHOP);
  if ((knights | bishops) == 0) {
    return _men(p, mater | PAWN) == 0;
  }
  if ((_men(p, WHITE | PAWN) | _men(p, BLACK | PAWN)) != 0) {
    return false;
  }
  final int ownKnights = _men(p, flagged | KNIGHT);
  final int ownBishops = _men(p, flagged | BISHOP);
  if (knights != 0) {
    return bishops == 0 && !_several(knights) && (ownKnights | ownBishops | _men(p, flagged | ROOK)) == 0;
  }
  final bool dark = (bishops & _DARK_SQUARES) != 0;
  final bool light = (bishops & ~_DARK_SQUARES) != 0;
  if (dark && light) {
    return false;
  }
  return (ownKnights | (ownBishops & (dark ? ~_DARK_SQUARES : _DARK_SQUARES))) == 0;
}

// The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
// bitboards, the side to move and the en passant square; it plays no move.

// What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
// squares where its king's second flight rule does not count (its twin bishops may stand there).
class Census {
  int wp = 0;
  int bp = 0;
  int wk = 0;
  int bk = 0;
  int wb = 0;
  int bb = 0;
  int wTwin = 0;
  int bTwin = 0;
  int side = 0;
}

// What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
// and the squares that boxed men hold.
class Reach {
  int wCone = 0;
  int bCone = 0;
  int wKing = 0;
  int bKing = 0;
  int wBish = 0;
  int bBish = 0;
  int boxed = 0;
}

// Every square reachable from g by steps north (south) through squares of p, in three shifts.
@pragma('vm:prefer-inline')
int _fillNorth(int g, int p) {
  final int a = g | (p & (g << 8));
  final int q = p & (p << 8);
  final int b = a | (q & (a << 16));
  final int r = q & (q << 16);
  return b | (r & (b << 32));
}

@pragma('vm:prefer-inline')
int _fillSouth(int g, int p) {
  final int a = g | (p & (g >>> 8));
  final int q = p & (p >>> 8);
  final int b = a | (q & (a >>> 16));
  final int r = q & (q >>> 16);
  return b | (r & (b >>> 32));
}

// The squares a man of either side can take on: its king's reach, and on along the pawns' files.
@pragma('vm:prefer-inline')
int _takesSouth(int t, int wall) {
  return t | _south(_fillSouth(t & ~wall, ~wall));
}

@pragma('vm:prefer-inline')
int _takesNorth(int t, int wall) {
  return t | _north(_fillNorth(t & ~wall, ~wall));
}

// Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
// at most one; the king squares where it may not be used.
@pragma('vm:prefer-inline')
int _twinSquares(int b) {
  final int dark = b & _DARK_SQUARES;
  final int light = b & ~_DARK_SQUARES;
  return (_several(dark) ? ~_DARK_SQUARES : 0) | (_several(light) ? _DARK_SQUARES : 0);
}

@pragma('vm:prefer-inline')
void _takeCensus(Uint64List b, int side, Census c) {
  c.side = side;
  c.wp = b[WHITE | PAWN];
  c.bp = b[BLACK | PAWN];
  c.wk = b[WHITE | KING];
  c.bk = b[BLACK | KING];
  c.wb = b[WHITE | BISHOP];
  c.bb = b[BLACK | BISHOP];
  c.wTwin = _twinSquares(c.wb);
  c.bTwin = _twinSquares(c.bb);
}

// The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
// ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
// where the mater's king can; twins: where the second flight rule does not count.
@pragma('vm:prefer-inline')
bool _netCatches(int hits, int king, int bishops, int cone, int mater, int boxed, int twins) {
  final int free = ~(cone | boxed | _zone(mater) | hits);
  final int spare = free & ~bishops;
  final int two = (_north(free) | _south(free)) & _sideways(free) & ~twins;
  return (hits & king & ~(_sideways(spare) | _north(spare) | _south(spare) | two)) != 0;
}

// Of the sides in ask, those whose king the net can catch.
@pragma('vm:prefer-inline')
int _netLeaksTo(Census c, Reach s, int ask) {
  int leaks = 0;
  if ((ask & ASK_WHITE) != 0) {
    final int hits = _diagonal(s.bBish) | _sideways(_south(s.bCone));
    if (_netCatches(hits, s.wKing, s.wBish, s.wCone, s.bKing, s.boxed, c.wTwin)) {
      leaks |= ASK_WHITE;
    }
  }
  if ((ask & ASK_BLACK) != 0) {
    final int hits = _diagonal(s.wBish) | _sideways(_north(s.wCone));
    if (_netCatches(hits, s.bKing, s.bBish, s.bCone, s.wKing, s.boxed, c.bTwin)) {
      leaks |= ASK_BLACK;
    }
  }
  return leaks;
}

// Can a pawn promote, or a pawn capture a pawn?
@pragma('vm:prefer-inline')
bool _pawnsBreak(int wCone, int bCone) {
  return ((wCone & _RANK_8) | (bCone & _RANK_1) | (_north(_sideways(wCone)) & bCone)) != 0;
}

// The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
// square (0: none), and the level fails if it can move after all.

// The stalemate guard. A pawn the enemy king may take leaves the wall. It need not when taking it always
// ends the game: wherever the owner's king may stand, it defends the pawn or has no step left once the
// enemy king stands there, and the owner has nothing else that moves. Of the owner's fixed pawns
// `taken`: those whose capture is always a stalemate. reach: where the owner's king may stand; shut:
// squares it can never step to; block: squares a bishop's line never crosses.
bool _diagonalMeets(int from, int block, int squares) {
  return (_bishopFrom(from, block) & squares) != 0;
}

int _stalemateGuard(int taken, int reach, int shut, int enemyKing, bool enemyBishops, int block) {
  int guard = 0;
  while (taken != 0) {
    final int sq = _lsb(taken);
    final int pawn = _bit(sq);
    final int near = _kingFrom[sq];
    final int from = near & enemyKing;
    int kings = reach & ~(near | pawn);
    final int closed = shut | near | pawn;
    bool held = true;
    taken &= taken - 1;
    while (kings != 0 && held) {
      final int k = _lsb(kings);
      kings &= kings - 1;
      if ((_kingFrom[k] & ~closed) != 0) {
        held = false;
      } else if (enemyBishops && _diagonalMeets(k, block | pawn, from)) {
        held = false;
      }
    }
    if (held) {
      guard |= pawn;
    }
  }
  return guard;
}

// The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
// squares it can step to: those, or its own square when the rule does not apply (no step at all, a
// pawn that can take the checking one, a bishop on the board).
@pragma('vm:prefer-inline')
int _checkSeed(Census c) {
  final bool white = c.side == WHITE;
  final int king = white ? c.wk : c.bk;
  final int enemy = white ? c.bk : c.wk;
  final int own = white ? c.wp : c.bp;
  final int pawns = white ? c.bp : c.wp;
  if ((c.wb | c.bb) != 0) {
    return king;
  }
  final int checking = _pawnHits(king, white) & pawns;
  if (checking == 0) {
    return king;
  }
  final int steps = _kingFrom[_lsb(king)] & ~own & ~_pawnHits(pawns, !white) & ~_kingFrom[_lsb(enemy)];
  if (steps == 0 || (_pawnHits(checking, !white) & own) != 0) {
    return king;
  }
  return steps;
}

// One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
bool _lockLevel(Census c, int frozen, Reach out_) {
  final int wp = c.wp;
  final int bp = c.bp;
  final int wk = c.wk;
  final int bk = c.bk;
  final bool whiteFrozen = frozen == wk;
  final bool blackFrozen = frozen == bk;
  if (_pawnsBreak(_fillNorth(wp, ~((bp & ~wk) | frozen)), _fillSouth(bp, ~((wp & ~bk) | frozen)))) {
    return false;
  }
  final int nearWhite = whiteFrozen ? _zone(wk) : 0;
  final int nearBlack = blackFrozen ? _zone(bk) : 0;
  final int wSeed = frozen == 0 && c.side == WHITE ? _checkSeed(c) : wk;
  final int bSeed = frozen == 0 && c.side == BLACK ? _checkSeed(c) : bk;
  int wFixed = wp;
  int bFixed = bp;
  int wKing = wSeed;
  int bKing = bSeed;
  int wTake = wSeed;
  int bTake = bSeed;
  int wWall = _ALL;
  int bWall = _ALL;
  int wGuard = _ALL;
  int bGuard = _ALL;
  bool changed = true;
  while (changed) {
    final int wWallBefore = wWall;
    final int bWallBefore = bWall;
    wWall = (wp & ~(bTake & ~wGuard)) | frozen;
    bWall = (bp & ~(wTake & ~bGuard)) | frozen;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
      break;
    }
    final int bHits = _sideways(_south(bf));
    final int wHits = _sideways(_north(wf));
    int w = wKing;
    int b = bKing;
    final int wOpen = ~(wf | bHits | nearBlack);
    final int bOpen = ~(bf | wHits | nearWhite);
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
      int v = w | (w << 8) | (w >>> 8);
      int u = b | (b << 8) | (b >>> 8);
      wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
    if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
      return false;   // the frozen king can move
    }
    final int bt = _takesSouth(bTake | b, bWall);
    final int wt = _takesNorth(wTake | w, wWall);
    final int block = wf | bf;
    final int wTaken = wp & bt & wf;
    final int bTaken = bp & wt & bf;
    int wg = 0;
    int bg = 0;
    if (c.wb == 0 && wTaken != 0 && wp == wf) {
      wg = _stalemateGuard(wTaken, w, wf | bHits, b, c.bb != 0, block);
    }
    if (c.bb == 0 && bTaken != 0 && bp == bf) {
      bg = _stalemateGuard(bTaken, b, bf | wHits, w, c.wb != 0, block);
    }
    changed = wg != wGuard || bg != bGuard || wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
    wFixed = wf;
    bFixed = bf;
    wKing = w;
    bKing = b;
    wTake = wt;
    bTake = bt;
    wGuard = wg;
    bGuard = bg;
  }
  if ((wGuard | bGuard) != 0) {   // a king that takes a guarded pawn ends the game: its reach stops there
    final int wOpen = ~(wFixed | _sideways(_south(bFixed)) | nearBlack | (bp & bGuard));
    final int bOpen = ~(bFixed | _sideways(_north(wFixed)) | nearWhite | (wp & wGuard));
    wKing = wSeed;
    bKing = bSeed;
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((wKing ^ wSeen) | (bKing ^ bSeen)) != 0) {
      int v = wKing | (wKing << 8) | (wKing >>> 8);
      int u = bKing | (bKing << 8) | (bKing >>> 8);
      wSeen = wKing | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = bKing | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      wKing = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bKing = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
  }
  final int wCone = _fillNorth(wp, ~bWall);
  final int bCone = _fillSouth(bp, ~wWall);
  int wBish = c.wb;
  int bBish = c.bb;
  if (_pawnsBreak(wCone, bCone)) {
    return false;
  }
  if ((wBish | bBish) != 0) {
    final int open = ~(wFixed | bFixed);
    // and both sides' bishops
    final int openEast = open & ~_FILE_A;
    final int openWest = open & ~_FILE_H;
    int wbSeen = 0;
    int bbSeen = 0;
    while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0) {
      int v = (wBish << 8) | (wBish >>> 8);
      int u = (bBish << 8) | (bBish >>> 8);
      wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest);
      v = (wbSeen << 8) | (wbSeen >>> 8);
      u = (bbSeen << 8) | (bbSeen >>> 8);
      wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
    }
    if (((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone)) != 0) {
      return false;   // a bishop meets a pawn's path
    }
  }
  out_.wCone = wCone;
  out_.bCone = bCone;
  out_.wKing = wKing;
  out_.bKing = bKing;
  out_.wBish = wBish;
  out_.bBish = bBish;
  out_.boxed = 0;
  return true;
}

// Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
// them: the reachable positions fall into three families by what the pair has done: A, neither has
// moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
// one does. With k pairs there are 3^k families, each started from the ones a step before it.
const int MAX_PAIRS = 3;

// A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
// squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
class Family {
  int wp = 0;
  int bp = 0;
  int wall = 0;
  int wKing = 0;
  int bKing = 0;
  int wTake = 0;
  int bTake = 0;
  int wBish = 0;
  int bBish = 0;
  int wCone = 0;
  int bCone = 0;
  int wFixed = 0;
  int bFixed = 0;
}

// _lockLevel on a family, in place.
bool _familyLevel(Census c, Family g, int frozen) {
  final int wp = g.wp;
  final int bp = g.bp;
  final int wk = c.wk;
  final int bk = c.bk;
  final int wall = g.wall | frozen;
  final bool whiteFrozen = frozen == wk;
  final bool blackFrozen = frozen == bk;
  final int nearWhite = whiteFrozen ? _zone(wk) : 0;
  final int nearBlack = blackFrozen ? _zone(bk) : 0;
  if (_pawnsBreak(_fillNorth(wp, ~((bp & ~g.wTake) | wall)), _fillSouth(bp, ~((wp & ~g.bTake) | wall)))) {
    return false;
  }
  int wFixed = wp;
  int bFixed = bp;
  int wKing = g.wKing;
  int bKing = g.bKing;
  int wTake = g.wTake;
  int bTake = g.bTake;
  int wWall = _ALL;
  int bWall = _ALL;
  bool changed = true;
  while (changed) {
    final int wWallBefore = wWall;
    final int bWallBefore = bWall;
    wWall = (wp & ~bTake) | wall;
    bWall = (bp & ~wTake) | wall;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
      break;
    }
    int w = wKing;
    int b = bKing;
    final int wOpen = ~(wf | _sideways(_south(bf)) | nearBlack);
    final int bOpen = ~(bf | _sideways(_north(wf)) | nearWhite);
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
      int v = w | (w << 8) | (w >>> 8);
      int u = b | (b << 8) | (b >>> 8);
      wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
    if ((whiteFrozen && w != wk) || (blackFrozen && b != bk)) {
      return false;
    }
    final int bt = _takesSouth(bTake | b, bWall);
    final int wt = _takesNorth(wTake | w, wWall);
    changed = wf != wFixed || bf != bFixed || w != wKing || b != bKing || bt != bTake || wt != wTake;
    wFixed = wf;
    bFixed = bf;
    wKing = w;
    bKing = b;
    wTake = wt;
    bTake = bt;
  }
  final int wCone = _fillNorth(wp, ~bWall);
  final int bCone = _fillSouth(bp, ~wWall);
  int wBish = g.wBish;
  int bBish = g.bBish;
  if (_pawnsBreak(wCone, bCone)) {
    return false;
  }
  if ((wBish | bBish) != 0) {
    final int open = ~(wFixed | bFixed);
    // and both sides' bishops
    final int openEast = open & ~_FILE_A;
    final int openWest = open & ~_FILE_H;
    int wbSeen = 0;
    int bbSeen = 0;
    while (((wBish ^ wbSeen) | (bBish ^ bbSeen)) != 0) {
      int v = (wBish << 8) | (wBish >>> 8);
      int u = (bBish << 8) | (bBish >>> 8);
      wbSeen = wBish | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bbSeen = bBish | ((u << 1) & openEast) | ((u >>> 1) & openWest);
      v = (wbSeen << 8) | (wbSeen >>> 8);
      u = (bbSeen << 8) | (bbSeen >>> 8);
      wBish = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bBish = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
    }
    if (((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone)) != 0) {
      return false;
    }
  }
  g.wKing = wKing;
  g.bKing = bKing;
  g.wTake = wTake;
  g.bTake = bTake;
  g.wBish = wBish;
  g.bBish = bBish;
  g.wCone = wCone;
  g.bCone = bCone;
  g.wFixed = wFixed;
  g.bFixed = bFixed;
  return true;
}

// A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
// that have not moved; they must be fixed.
int _familyProves(Census c, Family g, int frozen, int held, int ask) {
  if (!_familyLevel(c, g, frozen)) {
    return 0;
  }
  if ((held & ~(g.wFixed | g.bFixed)) != 0) {
    return 0;
  }
  final s = Reach();
  s.wCone = g.wCone;
  s.bCone = g.bCone;
  s.wKing = g.wKing;
  s.bKing = g.bKing;
  s.wBish = g.wBish;
  s.bBish = g.bBish;
  s.boxed = 0;
  return ask & ~_netLeaksTo(c, s, ask);
}

// The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
final _POWER_OF_3 = Uint8List.fromList([
  1, 3, 9, 27
]);
int _familiesProve(Census c, Family first, int gaps, int k, int frozen, int ask) {
  final sets = Uint64List(162);   // of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
  final gap = Uint64List(3);
  for (int i = 0; i < k; i++) {
    gap[i] = _bit(_lsb(gaps));
    gaps &= gaps - 1;
  }
  sets[0] = first.wKing;
  sets[1] = first.bKing;
  sets[2] = first.wTake;
  sets[3] = first.bTake;
  sets[4] = first.wBish;
  sets[5] = first.bBish;
  for (int f = 1; f < _POWER_OF_3[k]; f++) {
    if (ask == 0) {
      return 0;
    }
    final g = Family();
    g.wp = c.wp;
    g.bp = c.bp;
    g.wall = 0;
    g.wKing = 0;
    g.bKing = 0;
    g.wTake = 0;
    g.bTake = 0;
    g.wBish = 0;
    g.bBish = 0;
    int held = 0;
    int rest = f;
    for (int i = 0; i < k; i++) {
      final int state = rest % 3;
      final int pawn = state == 1 ? _south(gap[i]) : _north(gap[i]);
      rest ~/= 3;
      if (state == 0) {
        g.wall |= gap[i];
        held |= _south(gap[i]) | _north(gap[i]);
        continue;
      }
      if (state == 1) {
        g.wp = (g.wp & ~pawn) | gap[i];
      } else {
        g.bp = (g.bp & ~pawn) | gap[i];
      }
      final int from = 6 * (f - state * _POWER_OF_3[i]);
      g.wKing |= sets[from] & ~gap[i];
      g.bKing |= sets[from + 1] & ~gap[i];
      g.wTake |= sets[from + 2];
      g.bTake |= sets[from + 3];
      g.wBish |= sets[from + 4] & ~gap[i];
      g.bBish |= sets[from + 5] & ~gap[i];
    }
    ask = _familyProves(c, g, frozen, held, ask);
    sets[6 * f] = g.wKing;
    sets[6 * f + 1] = g.bKing;
    sets[6 * f + 2] = g.wTake;
    sets[6 * f + 3] = g.bTake;
    sets[6 * f + 4] = g.wBish;
    sets[6 * f + 5] = g.bBish;
  }
  return ask;
}

// A level with open pairs: the families first, then the level itself for the sides family A did not leak
// to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
int _pairsLevel(Census c, int gaps, int k, int frozen, int ask) {
  int rest = ask;
  int proven = 0;
  final s = Reach();
  if (k <= MAX_PAIRS) {
    final g = Family();
    g.wp = c.wp;
    g.bp = c.bp;
    g.wall = gaps;
    g.wKing = c.wk;
    g.bKing = c.bk;
    g.wTake = c.wk;
    g.bTake = c.bk;
    g.wBish = c.wb;
    g.bBish = c.bb;
    if (!_familyLevel(c, g, frozen)) {
      return 0;
    }
    s.wCone = g.wCone;
    s.bCone = g.bCone;
    s.wKing = g.wKing;
    s.bKing = g.bKing;
    s.wBish = g.wBish;
    s.bBish = g.bBish;
    s.boxed = 0;
    if (((_south(gaps) | _north(gaps)) & ~(g.wFixed | g.bFixed)) == 0) {
      rest = ask & ~_netLeaksTo(c, s, ask);
      if (rest != 0) {
        proven = _familiesProve(c, g, gaps, k, frozen, rest);
      }
    }
    rest &= ~proven;
  }
  if (rest != 0 && _lockLevel(c, frozen, s)) {
    proven |= rest & ~_netLeaksTo(c, s, rest);
  }
  return proven;
}

// Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
// another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
// it only stands in the way.
class Boxes {
  int wx = 0;
  int bx = 0;
  int wSteps = 0;
  int bSteps = 0;
  bool wkHolds = false;
  bool bkHolds = false;
}

// The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
int _boxedSteps(int knights, int rooks, int queens, int own) {
  final int straight = rooks | queens;
  int steps = _sideways(straight) | _north(straight) | _south(straight) | _diagonal(queens);
  if ((steps & ~own) != 0) {
    return 0;
  }
  while (knights != 0) {
    steps |= _knightFrom[_lsb(knights)];
    knights &= knights - 1;
  }
  return (steps & ~own) != 0 ? 0 : steps;
}

// Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
// and out of the enemy king's and bishops' reach.
int _stillBishops(int b, int held, int enemyReach) {
  int still = b & ~enemyReach;
  int last = 0;
  while (still != last) {
    int m = still;
    last = still;
    while (m != 0) {
      final int one = _bit(_lsb(m));
      m &= m - 1;
      if ((_diagonal(one) & ~(held | last)) != 0) {
        still &= ~one;
      }
    }
  }
  return still;
}

// One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
bool _boxedLevel(Census c, Boxes x, int frozen, Reach out_) {
  final int wp = c.wp;
  final int bp = c.bp;
  final int wk = c.wk;
  final int bk = c.bk;
  final int wx = x.wx;
  final int bx = x.bx;
  final bool whiteFrozen = frozen == wk;
  final bool blackFrozen = frozen == bk;
  final int nearWhite = whiteFrozen ? _zone(wk) : 0;
  final int nearBlack = blackFrozen ? _zone(bk) : 0;
  int wCone = wp;
  int bCone = bp;
  int wFixed = wp;
  int bFixed = bp;
  int wKing = wk;
  int bKing = bk;
  int wBish = c.wb;
  int bBish = c.bb;
  int wTake = wk;
  int bTake = bk;
  bool changed = true;
  while (changed) {
    final int wBoxed = wx & ~(bKing | bBish);
    final int bBoxed = bx & ~(wKing | wBish);
    final int walls = frozen | wBoxed | bBoxed;
    final int wWall = (wp & ~bTake) | walls;
    final int bWall = (bp & ~wTake) | walls;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    final int wc = _fillNorth(wCone, ~bWall);
    final int bc = _fillSouth(bCone, ~wWall);
    final int wStill = _stillBishops(c.wb, wf | wBoxed, bKing | bBish);
    final int bStill = _stillBishops(c.bb, bf | bBoxed, wKing | wBish);
    int w = wKing;
    int b = bKing;
    int wb = wBish;
    int bb = bBish;
    final int open = ~(wf | bf);
    final int wOpen = ~(wf | _sideways(_south(bf)) | nearBlack | wBoxed | wStill);
    final int bOpen = ~(bf | _sideways(_north(wf)) | nearWhite | bBoxed | bStill);
    // both kings' reaches in one loop, two steps a round: a processor works on the two at once
    final int wEast = wOpen & ~_FILE_A;
    final int wWest = wOpen & ~_FILE_H;
    final int bEast = bOpen & ~_FILE_A;
    final int bWest = bOpen & ~_FILE_H;
    int wSeen = 0;
    int bSeen = 0;
    while (((w ^ wSeen) | (b ^ bSeen)) != 0) {
      int v = w | (w << 8) | (w >>> 8);
      int u = b | (b << 8) | (b >>> 8);
      wSeen = w | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      bSeen = b | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
      v = wSeen | (wSeen << 8) | (wSeen >>> 8);
      u = bSeen | (bSeen << 8) | (bSeen >>> 8);
      w = wSeen | (v & wOpen) | ((v << 1) & wEast) | ((v >>> 1) & wWest);
      b = bSeen | (u & bOpen) | ((u << 1) & bEast) | ((u >>> 1) & bWest);
    }
    // and both sides' bishops
    final int openEast = open & ~_FILE_A;
    final int openWest = open & ~_FILE_H;
    int wbSeen = 0;
    int bbSeen = 0;
    while (((wb ^ wbSeen) | (bb ^ bbSeen)) != 0) {
      int v = (wb << 8) | (wb >>> 8);
      int u = (bb << 8) | (bb >>> 8);
      wbSeen = wb | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bbSeen = bb | ((u << 1) & openEast) | ((u >>> 1) & openWest);
      v = (wbSeen << 8) | (wbSeen >>> 8);
      u = (bbSeen << 8) | (bbSeen >>> 8);
      wb = wbSeen | ((v << 1) & openEast) | ((v >>> 1) & openWest);
      bb = bbSeen | ((u << 1) & openEast) | ((u >>> 1) & openWest);
    }
    final int bt = _takesSouth(bTake | b, bWall);
    final int wt = _takesNorth(wTake | w, wWall);
    changed = wc != wCone || bc != bCone || wf != wFixed || bf != bFixed || w != wKing || b != bKing || wb != wBish || bb != bBish || bt != bTake || wt != wTake;
    wCone = wc;
    bCone = bc;
    wFixed = wf;
    bFixed = bf;
    wKing = w;
    bKing = b;
    wBish = wb;
    bBish = bb;
    wTake = wt;
    bTake = bt;
  }
  final int wLast = wx & ~(bKing | bBish);
  final int bLast = bx & ~(wKing | wBish);
  if (_pawnsBreak(wCone, bCone)) {
    return false;
  }
  if (((_north(_sideways(wCone)) & bx) | (_south(_sideways(bCone)) & wx)) != 0) {
    return false;   // a pawn can take one
  }
  if ((whiteFrozen && wKing != wk) || (blackFrozen && bKing != bk)) {
    return false;
  }
  if (((_diagonal(wBish) & bCone) | (_diagonal(bBish) & wCone)) != 0) {
    return false;
  }
  // does every step square stay held?
  final int wHeld = wFixed | wLast | _stillBishops(c.wb, wFixed | wLast, bKing | bBish) | (whiteFrozen && x.wkHolds ? wk : 0);
  final int bHeld = bFixed | bLast | _stillBishops(c.bb, bFixed | bLast, wKing | wBish) | (blackFrozen && x.bkHolds ? bk : 0);
  if (((x.wSteps & ~wHeld) | (x.bSteps & ~bHeld)) != 0) {
    return false;
  }
  out_.wCone = wCone;
  out_.bCone = bCone;
  out_.wKing = wKing;
  out_.bKing = bKing;
  out_.wBish = wBish;
  out_.bBish = bBish;
  out_.boxed = wx | bx;
  return true;
}

// A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
bool _rookOrQueenFree(Uint64List b) {
  final int w = b[WHITE | ROOK] | b[WHITE | QUEEN];
  final int v = b[BLACK | ROOK] | b[BLACK | QUEEN];
  return ((_sideways(w) & ~b[WHITE]) | (_sideways(v) & ~b[BLACK])) != 0;
}

// The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
int _boxedTest(Uint64List b, int side, int castling, int ask) {
  final int wk = b[WHITE | KING];
  final int bk = b[BLACK | KING];
  final int none = 0;
  final x = Boxes();
  x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN];
  x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
  // A frozen king may hold a step only without a castling right left, and not where a castling leaves
  // it beside its rook (the tests are not asked after a castling).
  x.wkHolds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & _bit(6)) >>> 1) | ((wk & _bit(2)) << 1))) == 0;
  x.bkHolds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & _bit(62)) >>> 1) | ((bk & _bit(58)) << 1))) == 0;
  x.wSteps = _boxedSteps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wkHolds ? none : wk));
  if (x.wx != 0 && x.wSteps == 0) {
    return 0;
  }
  x.bSteps = _boxedSteps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bkHolds ? none : bk));
  if (x.bx != 0 && x.bSteps == 0) {
    return 0;
  }
  final c = Census();
  _takeCensus(b, side, c);
  final int held = c.wp | c.bp | _sideways(_north(c.wp) | _south(c.bp));
  int open = ask;
  final s = Reach();
  for (int i = 0; i < 3; i++) {
    if (open == 0) {
      break;
    }
    final int frozen = i == 0 ? 0 : i == 1 ? wk : bk;
    final int own = i == 1 ? x.wx | c.wb : x.bx | c.bb;
    if (frozen != 0 && (_kingFrom[_lsb(frozen)] & ~(held | own)) != 0) {
      continue;
    }
    if (_boxedLevel(c, x, frozen, s)) {
      open = _netLeaksTo(c, s, open);
    }
  }
  return ask & ~open;
}

// The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
// no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
bool _materStuck(Uint64List b, int flagged) {
  final int mater = flagged ^ WHITE;
  final bool white = flagged == WHITE;
  final int pawns = b[flagged | PAWN];
  final int king = b[flagged | KING];
  final int enemyPawns = b[mater | PAWN];
  final int enemyKing = b[mater | KING];
  final int occ = pawns | king | enemyPawns | enemyKing;
  final int up = _ahead(pawns, white);
  final int enemyUp = _ahead(enemyPawns, !white);
  if ((enemyUp & ~occ) != 0 && (up & ~occ) != 0) {
    return false;
  }
  final int hits = _pawnHits(pawns, white);
  final int enemyHits = _pawnHits(enemyPawns, !white);
  if ((hits & (enemyPawns | enemyKing)) != 0) {
    return false;   // a capture is left
  }
  final int one = up & ~occ;
  final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
  final int pushes = one | two;
  final int near = _kingFrom[_lsb(enemyKing)];
  final int steps = _kingFrom[_lsb(king)] & ~pawns & ~enemyHits & ~near;
  final bool check = (king & enemyHits) != 0;
  if (check && steps == 0) {
    return false;   // mated now
  }
  final bool stays = pushes != 0 && !check;   // a pawn moves instead: the king stays
  if (steps == 0 && !stays) {
    return true;   // stalemate now
  }
  int covered = stays ? _kingFrom[_lsb(king)] : _ALL;   // next to the king wherever it goes
  int m = steps;
  while (m != 0) {
    covered &= _kingFrom[_lsb(m)];
    m &= m - 1;
  }
  if ((enemyUp & ~(pawns | enemyPawns | enemyKing | (steps == 0 ? king : 0))) != 0) {
    return false;   // a pawn may be freed
  }
  if ((enemyHits & pawns) != 0) {
    return false;   // or take one
  }
  final int blocked = pawns & _ahead(up & occ, !white);   // these pawns keep their attacks
  if ((near & ~(enemyPawns | _pawnHits(blocked, white) | covered)) != 0) {
    return false;
  }
  if ((pushes & (enemyHits | near)) != 0) {
    return false;   // a push opens a capture
  }
  return (two & _sideways(enemyPawns)) == 0;   // no en passant
}

// The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
// move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
// this one.
bool _forcedStep(Uint64List b, int side, Uint64List after) {
  final int them = side ^ WHITE;
  final bool white = side == WHITE;
  final int king = b[side | KING];
  final int own = b[side | PAWN];
  final int enemies = b[them | PAWN];
  final int checking = _pawnHits(king, white) & enemies;
  final int step = _kingFrom[_lsb(king)] & ~own & ~_pawnHits(enemies, !white) & ~_kingFrom[_lsb(b[them | KING])];
  if (step == 0 || _several(step) || (_pawnHits(checking, !white) & own) != 0) {
    return false;
  }
  for (int i = 0; i < 16; i++) {
    after[i] = b[i];
  }
  after[side | KING] = step;
  after[side] = (b[side] & ~king) | step;
  after[them | PAWN] = enemies & ~step;
  after[them] = b[them] & ~step;
  return true;
}

// One level: of the sides in open, those it leaves open.
@pragma('vm:prefer-inline')
int _oneLevel(Census c, int gaps, int frozen, int open) {
  if (gaps != 0) {
    return open & ~_pairsLevel(c, gaps, _count(gaps), frozen, open);
  }
  final s = Reach();
  if (!_lockLevel(c, frozen, s)) {
    return open;
  }
  return _netLeaksTo(c, s, open);
}

// The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
// frozen at first, then White's, then Black's.
int _simpleTest(Uint64List b, int side, int ask) {
  final c = Census();
  _takeCensus(b, side, c);
  final int gaps = _north(c.wp) & _south(c.bp) & ~(c.wp | c.bp);
  int open = _oneLevel(c, gaps, 0, ask);
  if (open != 0) {
    final int held = c.wp | c.bp | _sideways(_north(c.wp) | _south(c.bp));
    if ((_kingFrom[_lsb(c.wk)] & ~held) == 0) {
      open = _oneLevel(c, gaps, c.wk, open);
    }
    if (open != 0 && (_kingFrom[_lsb(c.bk)] & ~held) == 0) {
      open = _oneLevel(c, gaps, c.bk, open);
    }
    if ((open & _askBit(side)) != 0 && (c.wb | c.bb) == 0 && _materStuck(b, side)) {
      open &= ~_askBit(side);
    }
  }
  return ask & ~open;
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
int _lockBoard(Uint64List b, int side, int castling, int ask) {
  final int bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP];
  final int simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops;
  if ((b[WHITE] | b[BLACK]) != simple) {
    return _rookOrQueenFree(b) ? 0 : _boxedTest(b, side, castling, ask);
  }
  if (bishops == 0 && (_pawnHits(b[side | KING], side == WHITE) & b[(side ^ WHITE) | PAWN]) != 0) {
    final after = Uint64List(16);
    if (_forcedStep(b, side, after)) {
      return _simpleTest(after, side ^ WHITE, ask);
    }
  }
  return _simpleTest(b, side, ask);
}

int _lockTest(Position p, int ask) {
  return p.enPassant != NO_SQUARE ? 0 : _lockBoard(p.bb, p.side, p.castling, ask);
}

// Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
// detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
const int TEST_MATERIAL = 1;
const int TEST_LOCK = 2;
const int TEST_BOTH = 3;

// Of the sides in ask, those the static tests in `tests` prove.
int _staticTests(Position p, int ask, int tests) {
  int proven = 0;
  if ((tests & TEST_MATERIAL) != 0) {
    if ((ask & ASK_WHITE) != 0 && _materialTest(p, WHITE)) {
      proven |= ASK_WHITE;
    }
    if ((ask & ASK_BLACK) != 0 && _materialTest(p, BLACK)) {
      proven |= ASK_BLACK;
    }
  }
  if ((tests & TEST_LOCK) != 0 && (ask & ~proven) != 0) {
    proven |= _lockTest(p, ask & ~proven);
  }
  return proven;
}

// Is the side to move in a pawn's check?
@pragma('vm:prefer-inline')
bool _pawnCheck(Position p) {
  return (_pawnHits(_men(p, p.side | KING), p.side == WHITE) & _men(p, (p.side ^ WHITE) | PAWN)) != 0;
}

// ==== 9. The stuck mater and the stalemated side, move by move ====

// With the side asked about to move and a mater of a king and pawns: does every legal move of that side
// leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
// mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
// whatever the mater plays, the side asked about (a king and pawns) is stalemated.

// Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? enPassant: the square
// behind a double step just made (64: none). An en passant capture counts even where a pin along
// the rank forbids it, so "none" is always right.
bool _canMove(Uint64List b, int mover, int enPassant) {
  final int other = mover ^ WHITE;
  final bool white = mover == WHITE;
  int pawns = b[mover | PAWN];
  final int king = b[mover | KING];
  final int occ = b[WHITE] | b[BLACK];
  final int k = _lsb(king);
  final int steps = _kingFrom[k] & ~b[mover];
  if (steps != 0 && (steps & ~_attacksOf(b, other, occ & ~king)) != 0) {
    return true;
  }
  if (pawns == 0) {
    return false;
  }
  final int bishops = b[other | BISHOP] | b[other | QUEEN];
  final int rooks = b[other | ROOK] | b[other | QUEEN];
  final int checking = (_pawnHits(king, white) & b[other | PAWN]) | (_knightFrom[k] & b[other | KNIGHT]) | _slidersOn(k, occ, bishops, rooks);
  if (_several(checking)) {
    return false;
  }
  final int evade = checking == 0 ? _ALL : _squaresBetween(k, _lsb(checking)) | checking;
  int pinned = 0;
  int snipers = _snipersOn(k, bishops, rooks);
  while (snipers != 0) {
    final int onLine = _squaresBetween(k, _lsb(snipers)) & occ;
    snipers &= snipers - 1;
    if (onLine != 0 && !_several(onLine)) {
      pinned |= onLine & pawns;
    }
  }
  final int passant = enPassant < 64 ? _bit(enPassant) : 0;
  while (pawns != 0) {
    final int from = _lsb(pawns);
    final int pawn = _bit(from);
    final int one = _ahead(pawn, white) & ~occ;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
    final int hits = _pawnHits(pawn, white);
    final int line = (pinned & pawn) != 0 ? _lineThrough(k, from) : _ALL;
    final int capture = hits & passant & line;
    pawns &= pawns - 1;
    if (((one | two | (hits & b[other])) & line & evade) != 0) {
      return true;
    }
    // an en passant capture answers the check of the pawn it takes too
    if (capture != 0 && (checking == 0 || ((_ahead(capture, !white) & checking) | (evade & capture)) != 0)) {
      return true;
    }
  }
  return false;
}

// After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
// a legal move? With quiet, a move that gives check counts as one that leaves it a move.
bool _leavesAMove(Uint64List b, int side, int from, int to, int kind, int now, bool two, bool enPassant, bool quiet) {
  final int mater = side ^ WHITE;
  final after = Uint64List(16);
  final int t = _bit(to);
  final int taken = enPassant ? _ahead(t, mater == WHITE) : t & b[mater];
  for (int i = 0; i < 16; i++) {
    after[i] = b[i];
  }
  after[side | kind] ^= _bit(from);
  after[side] ^= _bit(from) | t;
  after[mater | PAWN] &= ~taken;
  after[mater] &= ~taken;
  after[side | now] |= t;
  if (_canMove(after, mater, two ? (from + to) >> 1 : 64)) {
    return true;
  }
  return quiet && (_attacksOf(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0;
}

// Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
// quiet every move must be a stalemate, and there must be a move unless noneIsRight. No answer
// (false) with a castling right of side's, or where no single move can mend what is open.
final _PIECE_KINDS = Uint8List.fromList([
  KNIGHT, BISHOP, ROOK, QUEEN
]);
bool _everyMoveSticks(Uint64List b, int side, int castling, int enPassant, bool quiet, bool noneIsRight) {
  final int mater = side ^ WHITE;
  final bool white = side == WHITE;
  final int enemyPawns = b[mater | PAWN];
  final int enemyKing = b[mater | KING];
  final int own = b[side];
  final int king = b[side | KING];
  final int occ = b[WHITE] | b[BLACK];
  if (b[mater] != (enemyPawns | enemyKing)) {
    return false;
  }
  if ((castling & (white ? 3 : 12)) != 0) {
    return false;
  }
  final int enemyHits = _pawnHits(enemyPawns, !white);
  if (!quiet && (_several(_ahead(enemyPawns, !white) & ~occ) || _several(enemyHits & own))) {
    return false;
  }
  final int checking = _pawnHits(king, white) & enemyPawns;
  final bool check = checking != 0;
  final bool twice = _several(checking);
  bool any = false;
  if (twice && !quiet) {
    return false;
  }
  final int allowed = !check ? _ALL : twice ? 0 : checking;   // in check: the king's steps, and taking the checking pawn
  final int k = _lsb(king);
  int targets = _kingFrom[k] & ~own & ~enemyHits & ~_kingFrom[_lsb(enemyKing)];
  while (targets != 0) {
    any = true;
    if (_leavesAMove(b, side, k, _lsb(targets), KING, KING, false, false, quiet)) {
      return false;
    }
    targets &= targets - 1;
  }
  for (int i = 0; i < 4; i++) {
    final int kind = _PIECE_KINDS[i];
    int pieces = b[side | kind];
    while (pieces != 0) {
      final int from = _lsb(pieces);
      pieces &= pieces - 1;
      targets = 0;
      if (kind == KNIGHT) {
        targets = _knightFrom[from];
      }
      if (kind == BISHOP || kind == QUEEN) {
        targets |= _bishopFrom(from, occ);
      }
      if (kind == ROOK || kind == QUEEN) {
        targets |= _rookFrom(from, occ);
      }
      targets &= ~own & allowed;
      while (targets != 0) {
        any = true;
        if (_leavesAMove(b, side, from, _lsb(targets), kind, kind, false, false, quiet)) {
          return false;
        }
        targets &= targets - 1;
      }
    }
  }
  int passant = enPassant == NO_SQUARE ? 0 : _bit(enPassant);
  int pawns = b[side | PAWN];
  if (check && (twice || (_ahead(passant, !white) & checking) == 0)) {
    passant = 0;
  }
  while (pawns != 0) {
    final int from = _lsb(pawns);
    final int hits = _pawnHits(_bit(from), white);
    final int one = check ? 0 : _ahead(_bit(from), white) & ~occ;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
    pawns &= pawns - 1;
    targets = one | two | (hits & b[mater] & allowed) | (hits & passant);
    while (targets != 0) {
      final int to = _lsb(targets);
      any = true;
      targets &= targets - 1;
      if (to < 8 || to > 55) {
        for (int i = 0; i < 4; i++) {
          if (_leavesAMove(b, side, from, to, PAWN, _PIECE_KINDS[i], false, false, quiet)) {
            return false;
          }
        }
      } else if (_leavesAMove(b, side, from, to, PAWN, PAWN, (two & _bit(to)) != 0, (hits & passant & _bit(to)) != 0, quiet)) {
        return false;
      }
    }
  }
  return any || (quiet ? noneIsRight : !check);
}

// The stuck mater, for the side to move.
bool _stuckMater(Position p, int flagged) {
  return p.side == flagged && _everyMoveSticks(p.bb, flagged, p.castling, p.enPassant, false, true);
}

// The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
// has none or more than one.
int _onlyMove(Uint64List b, int side) {
  final int other = side ^ WHITE;
  int move = -1;
  final bool white = side == WHITE;
  int pawns = b[side | PAWN];
  final int king = b[side | KING];
  final int occ = b[WHITE] | b[BLACK];
  final int k = _lsb(king);
  int steps = _kingFrom[k] & ~b[side];
  if (steps != 0) {
    steps &= ~_attacksOf(b, other, occ & ~king);
  }
  if (_several(steps)) {
    return -1;
  }
  if (steps != 0) {
    move = k | (_lsb(steps) << 6);
  }
  final int bishops = b[other | BISHOP] | b[other | QUEEN];
  final int rooks = b[other | ROOK] | b[other | QUEEN];
  final int checking = (_pawnHits(king, white) & b[other | PAWN]) | (_knightFrom[k] & b[other | KNIGHT]) | _slidersOn(k, occ, bishops, rooks);
  if (_several(checking)) {
    return move;
  }
  final int evade = checking == 0 ? _ALL : _squaresBetween(k, _lsb(checking)) | checking;
  int pinned = 0;
  int snipers = _snipersOn(k, bishops, rooks);
  while (snipers != 0) {
    final int onLine = _squaresBetween(k, _lsb(snipers)) & occ;
    snipers &= snipers - 1;
    if (onLine != 0 && !_several(onLine)) {
      pinned |= onLine & pawns;
    }
  }
  while (pawns != 0) {
    final int from = _lsb(pawns);
    final int pawn = _bit(from);
    final int one = _ahead(pawn, white) & ~occ;
    final int two = _ahead(one & (white ? _RANK_3 : _RANK_6), white) & ~occ;
    int targets = (one | two | (_pawnHits(pawn, white) & b[other])) & evade;
    pawns &= pawns - 1;
    if ((pinned & pawn) != 0) {
      targets &= _lineThrough(k, from);
    }
    if (targets == 0) {
      continue;
    }
    if (move >= 0 || _several(targets) || (targets & (_RANK_1 | _RANK_8)) != 0) {
      return -1;   // a promotion is four moves
    }
    move = from | (_lsb(targets) << 6);
  }
  return move;
}

// The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
// moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
// en passant right.
bool _stalematedOn(Uint64List b, int side, int castling, int flagged) {
  final int mater = flagged ^ WHITE;
  if (b[flagged] != (b[flagged | PAWN] | b[flagged | KING])) {
    return false;
  }
  if ((b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0) {
    return false;
  }
  if (side == mater) {
    return _everyMoveSticks(b, mater, castling, NO_SQUARE, true, false);
  }
  final int move = _onlyMove(b, flagged);
  if (move < 0) {
    return false;
  }
  final int from = move & 63;
  final int to = move >> 6;
  final int f = _bit(from);
  final int t = _bit(to);
  final after = Uint64List(16);
  for (int i = 0; i < 16; i++) {
    after[i] = b[i];
  }
  after[mater | PAWN] &= ~t;
  after[mater | BISHOP] &= ~t;
  after[mater] &= ~t;
  after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t;
  after[flagged] ^= f | t;
  final bool two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16);
  return _everyMoveSticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true);
}

bool _stalematedSide(Position p, int flagged) {
  return p.enPassant == NO_SQUARE && _stalematedOn(p.bb, p.side, p.castling, flagged);
}

// Of the sides in ask not yet in proven, those it proves, with proven.
int _stalematedSides(Position p, int ask, int proven) {
  final int open = ask & ~proven;
  if ((open & ASK_WHITE) != 0 && _stalematedSide(p, WHITE)) {
    proven |= ASK_WHITE;
  }
  if ((open & ASK_BLACK) != 0 && _stalematedSide(p, BLACK)) {
    proven |= ASK_BLACK;
  }
  return proven;
}

// ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

// Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
// men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
// (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
// as if only the pawns stood on the board, and the king asked about helps.
const int MAX_LEFT = 40;
const int LEVELS = 21;
const int FAR = 63;
const int EXACT_MEN = 4;
const int MAX_PLACES = 8192;

// The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
// on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
const int MATER_KING = 7;
const int OTHER_KING = 0;

// The region of one pawn structure and one mater.
class Region {
  bool started = false;
  int wp = 0;   // the pawns
  int bp = 0;
  int mater = 0;   // helpers: how many men besides the king the side asked about has
  int helpers = 0;
  int kings = 0;   // where the king asked about may stand
  int depth = 0;   // the tables go this many moves deep
  int stamp = 0;   // what is stamped lower belongs to a region before this one
  Int32List made = Int32List(0);   // [index * 64 + square]: the stamp of the man's rows of tables
  Uint64List reach = Uint64List(0);   // [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
  Uint64List hits = Uint64List(0);   // and what it may then attack
  Uint64List attack = Uint64List(0);   // [index * 64 + square]: what it attacks from there
  Uint8List moves = Uint8List(0);   // [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
  Uint8List slot = Uint8List(0);   // [k * 64 + square]: the square's number in the net on k
  Uint8List flight = Uint8List(0);   // [k * 9 + number]: the other way round
  Uint64List net = Uint64List(0);   // [k]: the squares of the net on k
  Int32List whole = Int32List(0);   // [k]: the mask of them all
  // [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below firstFront
  Int32List frontAt = Int32List(0);
  // lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
  Int32List fronts = Int32List(0);
  int firstFront = 0;
  int frontsUsed = 0;
  int frontsSize = 0;
  // the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
  Uint64List places = Uint64List(0);
  Int32List placeSlots = Int32List(0);   // their hash table: firstPlace + number, or less for a free slot
  int firstPlace = 0;
  int placesUsed = 0;
  int placesSize = 0;
  Int32List gapAt = Int32List(0);   // [placement * 64 + k]: where in gaps the list for a mate on k begins
  // lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
  Int32List gaps = Int32List(0);
  int gapsUsed = 0;
  int gapsSize = 0;
}

const int PLACE = 5;
void _regionStart(Region r) {
  r.started = true;
  r.mater = -1;
  r.stamp = 0;
  r.made = Int32List(512);
  r.reach = Uint64List(512 * LEVELS);
  r.hits = Uint64List(512 * LEVELS);
  r.attack = Uint64List(512);
  r.moves = Uint8List(512 * 64);
  r.slot = Uint8List(4096);
  r.flight = Uint8List(64 * 9);
  r.net = Uint64List(64);
  r.whole = Int32List(64);
  r.frontAt = Int32List(512 * 64);
  r.frontsUsed = 1;
  r.frontsSize = 4096;
  r.fronts = Int32List(r.frontsSize);
  r.firstPlace = 1;
  r.placesUsed = 0;
  r.placesSize = 256;
  r.places = Uint64List(PLACE * r.placesSize);
  r.placeSlots = Int32List(2 * r.placesSize);
  r.gapAt = Int32List(64 * r.placesSize);
  r.gapsSize = 4096;
  r.gaps = Int32List(r.gapsSize);
}

void _forgetPlaces(Region r) {
  r.firstPlace += r.placesUsed;
  r.placesUsed = 0;
  r.gapsUsed = 0;
  if (r.firstPlace < 1073741824) {
    return;
  }
  r.firstPlace = 1;
  for (int i = 0; i < 2 * r.placesSize; i++) {
    r.placeSlots[i] = 0;
  }
}

// The region of the pawns wp and bp, with nothing in its tables yet.
void _regionOpen(Region r, int wp, int bp, int mater, int helpers, int depth) {
  final int materHits = mater == WHITE ? _pawnHits(wp, true) : _pawnHits(bp, false);
  final int own = mater == WHITE ? bp : wp;
  r.wp = wp;
  r.bp = bp;
  r.mater = mater;
  r.helpers = helpers;
  r.depth = depth;
  r.kings = ~(wp | bp | materHits);
  r.stamp++;
  if (r.frontsUsed > 1000000) {
    for (int i = 0; i < 512 * 64; i++) {
      r.frontAt[i] = 0;
    }
    r.frontsUsed = 1;
  }
  r.firstFront = r.frontsUsed;
  int rest = r.kings;
  while (rest != 0) {
    final int k = _lsb(rest);
    int n = 1;
    int flights = _kingFrom[k] & ~own & ~materHits;
    rest &= rest - 1;
    r.net[k] = flights | _bit(k);
    r.slot[k * 64 + k] = 0;
    r.flight[k * 9] = k;
    while (flights != 0) {
      final int sq = _lsb(flights);
      flights &= flights - 1;
      r.slot[k * 64 + sq] = n;
      r.flight[k * 9 + n] = sq;
      n++;
    }
    r.whole[k] = (1 << n) - 1;
  }
  for (int sq = 0; sq < 64; sq++) {   // what each man attacks, the pawns alone on the board
    final int rook = _rookFrom(sq, wp | bp);
    final int bishop = _bishopFrom(sq, wp | bp);
    r.attack[OTHER_KING * 64 + sq] = _kingFrom[sq];
    r.attack[MATER_KING * 64 + sq] = _kingFrom[sq];
    r.attack[KNIGHT * 64 + sq] = _knightFrom[sq];
    r.attack[BISHOP * 64 + sq] = bishop;
    r.attack[ROOK * 64 + sq] = rook;
    r.attack[QUEEN * 64 + sq] = rook | bishop;
  }
  _forgetPlaces(r);
}

@pragma('vm:prefer-inline')
bool _rowsMade(Region r, int row) {
  return r.made[row] == r.stamp;
}

// The rows of the tables for one man (index, on sq): the walk from its square, move by move.
void _makeRows(Region r, int index, int sq) {
  final int from = index * 64 + sq;
  int open = ~(r.wp | r.bp);
  int seen = _bit(sq);
  int hits = r.attack[from];
  r.made[from] = r.stamp;
  if (index == MATER_KING || index == OTHER_KING) {   // a king never steps where a pawn attacks
    final bool white = (index == MATER_KING) == (r.mater == WHITE);
    open &= ~(white ? _pawnHits(r.bp, false) : _pawnHits(r.wp, true));
  }
  for (int to = 0; to < 64; to++) {
    r.moves[from * 64 + to] = FAR;
  }
  r.moves[from * 64 + sq] = 0;
  r.reach[from * LEVELS] = seen;
  r.hits[from * LEVELS] = hits;
  for (int m = 1; m <= r.depth; m++) {
    int fresh = hits & open & ~seen;
    seen |= fresh;
    while (fresh != 0) {
      final int to = _lsb(fresh);
      fresh &= fresh - 1;
      hits |= r.attack[index * 64 + to];
      r.moves[from * 64 + to] = m;
    }
    r.reach[from * LEVELS + m] = seen;
    r.hits[from * LEVELS + m] = hits;
  }
}

// The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
int _makeFront(Region r, int index, int sq, int k) {
  if (r.frontsUsed + 600 > r.frontsSize) {
    r.fronts = Int32List(2 * r.frontsSize)..setAll(0, r.fronts);
    r.frontsSize *= 2;
  }
  final int at = r.frontsUsed;
  int end = at + 1;
  int all = 0;
  final int from = (index * 64 + sq) * LEVELS;
  // a man never stands on k, and the mater's king neither gives the check nor stands next to k
  final int net = index == MATER_KING ? r.net[k] & ~_bit(k) : r.net[k];
  int before = 0;
  int useful = 0;   // the squares it covers something from
  int rest = net;
  while (rest != 0) {
    useful |= r.attack[index * 64 + _lsb(rest)];
    rest &= rest - 1;
  }
  useful &= index == MATER_KING ? ~_kingFrom[k] & ~_bit(k) : ~_bit(k);
  for (int m = 0; m <= r.depth; m++) {
    int squares = r.reach[from + m] & ~before & useful;
    before = r.reach[from + m];
    while (squares != 0) {
      int w = r.attack[index * 64 + _lsb(squares)] & net;
      int mask = 0;
      squares &= squares - 1;
      while (w != 0) {
        mask |= 1 << r.slot[k * 64 + _lsb(w)];
        w &= w - 1;
      }
      bool useless = false;
      for (int i = at + 1; i < end; i++) {
        if ((r.fronts[i] & mask) == mask) {
          useless = true;
        }
      }
      if (useless) {
        continue;
      }
      int kept = at + 1;   // drop the ways of the same cost that cover less
      for (int i = at + 1; i < end; i++) {
        final int way = r.fronts[i];
        if ((way >> 9) == m && (way & 511 & ~mask) == 0) {
          continue;
        }
        r.fronts[kept] = way;
        kept++;
      }
      r.fronts[kept] = (m << 9) | mask;
      end = kept + 1;
      all |= mask;
    }
  }
  r.fronts[at] = all;
  r.fronts[end] = -1;
  r.frontsUsed = end + 1;
  r.frontAt[(index * 64 + sq) * 64 + k] = at;
  return at;
}

// The searches under a move rule (section 11 has the others): one region at a time.
class Clock {
  final regions = [Region(), Region()];   // the last region of each mater: 0 Black, 1 White
  late Region region = regions[0];
  final materIndex = Int32List(16);   // the men on the board now, but the pawns
  final materSquare = Int32List(16);
  int materMen = 0;
  final helperIndex = Int32List(16);
  final helperSquare = Int32List(16);
  int helpers = 0;
  int king = 0;
  final pushes = Uint64List(2);   // by colour: where its pawns can step, what they attack, the pawns worth taking
  final pawnsHit = Uint64List(2);
  final prey = Uint64List(2);
  final pawnTakes = List.filled(2, false);   // can one of its pawns take a pawn; is a man worth taking
  final victim = List.filled(16, false);
  final found = Int32List(256);   // the list being made; no way of this many moves or more can add to it
  int foundCount = 0;
  int limit = 0;
  final front = Int32List(16);   // the men's fronts, and all that the men from each on can cover
  final beyond = Int32List(17);
}

// Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
void _addGap(Clock c, int cost, int open) {
  int n = 0;
  for (int i = 0; i < c.foundCount; i++) {
    if ((c.found[i] >> 9) <= cost && (c.found[i] & 511 & ~open) == 0) {
      return;
    }
  }
  for (int i = 0; i < c.foundCount; i++) {
    final int gap = c.found[i];
    if ((gap >> 9) >= cost && (open & ~gap) == 0) {
      continue;
    }
    c.found[n] = gap;
    n++;
  }
  c.found[n] = (cost << 9) | open;
  c.foundCount = n + 1;
  if (open == 0) {
    c.limit = cost;
  }
}

// Can `open` be left to the helpers? Not the king's own square, and one of them for each square.
@pragma('vm:prefer-inline')
bool _mayLeave(Clock c, int open) {
  return (open & 1) == 0 && _bitsIn[open] <= c.helpers;
}

// Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
void _coverNet(Clock c, int whole, int j, int cost, int covered) {
  final Int32List fronts = c.region.fronts;
  final int best = whole & ~(covered | c.beyond[j]);
  int i = c.front[j] + 1;
  if (!_mayLeave(c, best)) {
    return;
  }
  for (int f = 0; f < c.foundCount; f++) {
    if ((c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) == 0) {
      return;
    }
  }
  if (j == c.materMen - 1) {
    if (_mayLeave(c, whole & ~covered)) {
      _addGap(c, cost, whole & ~covered);
    }
    while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
      final int open = whole & ~(covered | fronts[i]);
      if (_mayLeave(c, open)) {
        _addGap(c, cost + (fronts[i] >> 9), open);
      }
      i++;
    }
    return;
  }
  _coverNet(c, whole, j + 1, cost, covered);
  while (fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit) {
    _coverNet(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511));
    i++;
  }
}

// Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
bool _makeGaps(Clock c, int place, int k) {
  final Region r = c.region;
  final int whole = r.whole[k];
  c.foundCount = 0;
  c.limit = r.depth + 1;
  c.beyond[c.materMen] = 0;
  for (int j = c.materMen - 1; j >= 0; j--) {
    int at = r.frontAt[(c.materIndex[j] * 64 + c.materSquare[j]) * 64 + k];
    if (at < r.firstFront) {
      at = _makeFront(r, c.materIndex[j], c.materSquare[j], k);
    }
    c.front[j] = at;
    c.beyond[j] = c.beyond[j + 1] | r.fronts[at];
  }
  if (c.materMen <= EXACT_MEN) {
    _coverNet(c, whole, 0, 0, 0);
  } else {
    for (int m = 0; m <= r.depth; m++) {
      int open = whole;
      for (int j = 0; j < c.materMen; j++) {
        int i = c.front[j] + 1;
        while (r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m) {
          open &= ~r.fronts[i];
          i++;
        }
      }
      if (_mayLeave(c, open)) {
        _addGap(c, m, open);
      }
    }
  }
  if (c.foundCount == 0) {
    return false;
  }
  if (r.gapsUsed + 257 > r.gapsSize) {
    r.gaps = Int32List(2 * r.gapsSize)..setAll(0, r.gaps);
    r.gapsSize *= 2;
  }
  r.gapAt[place * 64 + k] = r.gapsUsed;
  for (int i = 0; i < c.foundCount; i++) {   // the cheapest first
    final int gap = c.found[i];
    int j = r.gapsUsed + i;
    while (j > r.gapsUsed && r.gaps[j - 1] > gap) {
      r.gaps[j] = r.gaps[j - 1];
      j--;
    }
    r.gaps[j] = gap;
  }
  r.gapsUsed += c.foundCount;
  r.gaps[r.gapsUsed] = -1;
  r.gapsUsed++;
  return true;
}

@pragma('vm:prefer-inline')
int _placeHash(int a, int b, int c) {
  return ((a ^ ((b << 21) | (b >>> 43)) ^ ((c << 42) | (c >>> 22))) * 0x9E3779B97F4A7C15) >>> 33;
}

// The number of the placement of the mater's men.
int _findPlace(Region r, int a, int b, int c) {
  int last = 2 * r.placesSize - 1;
  int slot = _placeHash(a, b, c) & last;
  while (r.placeSlots[slot] >= r.firstPlace) {
    final int number = r.placeSlots[slot] - r.firstPlace;
    final int i = PLACE * number;
    if (r.places[i] == a && r.places[i + 1] == b && r.places[i + 2] == c) {
      return number;
    }
    slot = (slot + 1) & last;
  }
  if (r.placesUsed == r.placesSize) {
    if (r.placesSize == MAX_PLACES) {
      _forgetPlaces(r);
    } else {
      final int size = r.placesSize;
      r.placesSize = 2 * size;
      r.places = Uint64List(2 * PLACE * size)..setAll(0, r.places);
      r.gapAt = Int32List(128 * size)..setAll(0, r.gapAt);
      r.placeSlots = Int32List(4 * size);
      last = 4 * size - 1;
      for (int i = 0; i < size; i++) {
        final int x = r.places[PLACE * i];
        final int y = r.places[PLACE * i + 1];
        final int z = r.places[PLACE * i + 2];
        slot = _placeHash(x, y, z) & last;
        while (r.placeSlots[slot] != 0) {
          slot = (slot + 1) & last;
        }
        r.placeSlots[slot] = r.firstPlace + i;
      }
    }
    return _findPlace(r, a, b, c);
  }
  final int place = r.placesUsed;
  final int at = PLACE * place;
  r.places[at] = a;
  r.places[at + 1] = b;
  r.places[at + 2] = c;
  r.places[at + 3] = 0;
  r.places[at + 4] = 0;
  r.placeSlots[slot] = r.firstPlace + place;
  r.placesUsed++;
  return place;
}

// Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
bool _helpersStand(Clock c, int k, int open, int used, int moves) {
  if (open == 0) {
    return true;
  }
  final Region r = c.region;
  final int number = _lsb(open);
  final int sq = r.flight[k * 9 + number];
  for (int j = 0; j < c.helpers; j++) {
    final int need = r.moves[(c.helperIndex[j] * 64 + c.helperSquare[j]) * 64 + sq];
    if (((used >> j) & 1) == 0 && need <= moves && _helpersStand(c, k, open & (open - 1), used | (1 << j), moves - need)) {
      return true;
    }
  }
  return false;
}

// Can the side asked about be mated within `left` plies?
bool _mateInTime(Clock c, Position p, int left) {
  final Region r = c.region;
  final bool materMoves = p.side == r.mater;
  final int most = materMoves ? (left + 1) >> 1 : left >> 1;   // the moves each side has
  final int own = materMoves ? most - 1 : most;
  if (most < 1) {
    return false;
  }
  int checks = 0;   // the squares some man may attack by then: any but the king, any
  int covered = 0;
  for (int j = 0; j < c.materMen; j++) {
    final int hits = r.hits[(c.materIndex[j] * 64 + c.materSquare[j]) * LEVELS + most];
    if (c.materIndex[j] != MATER_KING) {
      checks |= hits;
    }
    covered |= hits;
  }
  int squares = r.reach[c.king * LEVELS + own] & r.kings & checks;
  if (squares == 0) {
    return false;
  }
  final Uint64List b = p.bb;
  final int m = r.mater;
  final int queens = b[m | QUEEN];
  final int rooks = b[m | ROOK];
  final int bishops = b[m | BISHOP];
  final int knights = b[m | KNIGHT];
  final int king = b[m | KING];
  final int place = _findPlace(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king);
  final int at = PLACE * place;
  squares &= ~r.places[at + 4];
  while (squares != 0) {
    final int k = _lsb(squares);
    final int open = r.net[k] & ~covered;
    squares &= squares - 1;
    if (open != 0 && (c.helpers == 0 || (_several(open) && _count(open) > c.helpers))) {
      continue;
    }
    if ((r.places[at + 3] & _bit(k)) == 0) {
      r.places[at + 3] |= _bit(k);
      if (!_makeGaps(c, place, k)) {
        r.places[at + 4] |= _bit(k);
      }
    }
    if ((r.places[at + 4] & _bit(k)) != 0) {
      continue;
    }
    int i = r.gapAt[place * 64 + k];
    final int spare = own - r.moves[c.king * 64 + k];
    while (r.gaps[i] >= 0 && (r.gaps[i] >> 9) <= most) {
      if (_helpersStand(c, k, r.gaps[i] & 511, 0, spare)) {
        return true;
      }
      i++;
    }
  }
  return false;
}

// Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
bool _exitInTime(Clock c, Position p, int left) {
  final Region r = c.region;
  final int us = p.side >> 3;
  if (p.enPassant != NO_SQUARE) {
    return true;
  }
  if (left >= 2 && ((c.pushes[0] | c.pushes[1]) != 0 || c.pawnTakes[0] || c.pawnTakes[1])) {
    return true;
  }
  if ((c.pushes[us] & ~_occupied(p)) != 0 || c.pawnTakes[us]) {
    return true;
  }
  for (int by = 0; by < 2; by++) {
    // the moves of the side that takes, and those of the other one before the last of them
    final int most = by == us ? (left + 1) >> 1 : left >> 1;
    final int other = by == us ? most - 1 : most;
    if (most < 1) {
      continue;
    }
    final bool mater = (by << 3) == r.mater;
    int met = 0;   // where a man worth taking may stand by then
    final int menTaken = mater ? c.helpers : c.materMen;
    final int menTaking = mater ? c.materMen : c.helpers;
    for (int j = 0; j < menTaken; j++) {
      final int index = mater ? c.helperIndex[j] : c.materIndex[j];
      final int sq = mater ? c.helperSquare[j] : c.materSquare[j];
      if (index != MATER_KING && c.victim[(by == 0 ? WHITE : BLACK) | index]) {
        met |= r.reach[(index * 64 + sq) * LEVELS + other];
      }
    }
    if ((met & c.pawnsHit[by]) != 0) {
      return true;
    }
    for (int j = 0; j < menTaking; j++) {
      final int index = mater ? c.materIndex[j] : c.helperIndex[j];
      final int sq = mater ? c.materSquare[j] : c.helperSquare[j];
      final int row = index * 64 + sq;
      if ((r.reach[row * LEVELS + most] & met & ~_bit(sq)) != 0 || (r.hits[row * LEVELS + most - 1] & c.prey[by]) != 0) {
        return true;
      }
    }
    if (!mater) {
      if ((r.reach[c.king * LEVELS + most] & met & ~_bit(c.king)) != 0 || (r.hits[c.king * LEVELS + most - 1] & c.prey[by]) != 0) {
        return true;
      }
    }
  }
  return false;
}

// Can a mate or an exit still come in the `left` plies before the rule ends the game?
bool _inTime(Clock c, Position p, int left) {
  final Region r = c.region;
  int mater = _men(p, r.mater) & ~_men(p, r.mater | PAWN);
  int others = _men(p, r.mater ^ WHITE) & ~_men(p, (r.mater ^ WHITE) | PAWN);
  c.materMen = 0;
  while (mater != 0) {
    final int sq = _lsb(mater);
    int kind = p.board[sq] & 7;
    mater &= mater - 1;
    if (kind == KING) {
      kind = MATER_KING;
    }
    if (!_rowsMade(r, kind * 64 + sq)) {
      _makeRows(r, kind, sq);
    }
    c.materIndex[c.materMen] = kind;
    c.materSquare[c.materMen] = sq;
    c.materMen++;
  }
  c.helpers = 0;
  while (others != 0) {
    final int sq = _lsb(others);
    int kind = p.board[sq] & 7;
    others &= others - 1;
    if (kind == KING) {
      kind = OTHER_KING;
    }
    if (!_rowsMade(r, kind * 64 + sq)) {
      _makeRows(r, kind, sq);
    }
    if (kind == OTHER_KING) {
      c.king = sq;
      continue;
    }
    c.helperIndex[c.helpers] = kind;
    c.helperSquare[c.helpers] = sq;
    c.helpers++;
  }
  return _exitInTime(c, p, left) || _mateInTime(c, p, left);
}

// Does taking this man leave the mater without the material to mate?
bool _deadWithout(Position p, int mater, int man) {
  int q = _count(_men(p, mater | QUEEN));
  int r = _count(_men(p, mater | ROOK));
  int b = _count(_men(p, mater | BISHOP));
  int n = _count(_men(p, mater | KNIGHT));
  int pawns = _count(_men(p, mater | PAWN));
  int others = _count(_men(p, mater ^ WHITE)) - 1;
  if ((man & WHITE) != mater) {
    others--;
  } else if ((man & 7) == PAWN) {
    pawns--;
  } else if ((man & 7) == KNIGHT) {
    n--;
  } else if ((man & 7) == BISHOP) {
    b--;
  } else if ((man & 7) == ROOK) {
    r--;
  } else {
    q--;
  }
  if (q + r + b + n + pawns == 0) {
    return true;
  }
  return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0;
}

// Gets the clock ready for a search from p.
void _clockOpen(Clock c, Position p, int mater, int left) {
  final int wp = _men(p, WHITE | PAWN);
  final int bp = _men(p, BLACK | PAWN);
  final int pawns = wp | bp;
  final int other = mater ^ WHITE;
  final int helpers = _count(_men(p, other) & ~_men(p, other | PAWN)) - 1;
  final int depth = (left + 1) >> 1;
  final Region r = c.regions[mater >> 3];
  if (!r.started) {
    _regionStart(r);
  }
  c.region = r;
  if (r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth) {
    _regionOpen(r, wp, bp, mater, helpers, depth);
  } else if (r.helpers != helpers) {
    r.helpers = helpers;
    _forgetPlaces(r);
  }
  for (int i = 0; i < 2; i++) {
    final bool white = i == 1;
    final int own = white ? wp : bp;
    final int enemies = white ? bp : wp;
    final int enemyPawn = white ? BLACK | PAWN : WHITE | PAWN;
    final bool worth = enemies != 0 && !_deadWithout(p, mater, enemyPawn);
    c.pushes[i] = _ahead(own, white) & ~pawns;
    c.pawnsHit[i] = _pawnHits(own, white);
    c.prey[i] = worth ? enemies : 0;
    c.pawnTakes[i] = (c.pawnsHit[i] & c.prey[i]) != 0;
    for (int kind = QUEEN; kind <= BISHOP; kind++) {
      final int man = (i << 3) | kind;
      c.victim[man] = _men(p, man) != 0 && !_deadWithout(p, mater, man);
    }
  }
}

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const int DOMINO_PLIES = 3;
const int DOMINO_MOVES = 10;
const int DEEP_PLIES = 9;
const int DEEP_MOVES = 5000;
const int RULE_MOVES = 200000;
const int MAX_DEPTH = 48;

// What a proof rests on, or why there is none.
const int MATERIAL = 0;
const int LOCK = 1;
const int DOMINO = 2;
const int STUCK = 3;
const int DEEP = 4;
const int RULES = 5;
const int MATE = 6;
const int HORIZON = 7;
const int BUDGET = 8;
const int NOTHING = 9;
const List<String> REASON_NAMES = [
  "material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""
];

// The memory of the searches; one is enough for any number of them, one after another.
class Search {
  final position = Position();
  final code = Uint64List(4);   // of the position a search stands at
  final seen = PositionSet();
  int flagged = 0;   // one side: the search's budget left and why it failed
  int budget = 0;
  int failure = 0;
  final budgets = Int32List(2);   // both sides at once: the same for each, and the sides whose search failed
  final failures = Int32List(2);
  int dead = 0;
  final drawn = PositionSet();   // the positions where the repetition rule ends the game
  bool useDrawn = false;   // are there any; does the search running now stop at them
  bool heedDrawn = false;
  final clock = Clock();
  final rulePosition = Position();   // the search under a move rule
  final ruleSeen = PositionSet();   // positions met, with their clocks; exits proven
  final ruleDead = PositionSet();
  final ruleTargets = Uint64List(768);
  final ruleFrom = Int32List(768);
  int ruleFlagged = 0;
  int ruleBudget = 0;
  int ruleFailure = 0;
  int moveRule = 0;
  bool bounded = false;   // no castling rights left
  int moves = 0;   // the moves played for the last answer
}

// The static tests that a move can change, asked after it while no en passant square stands.
@pragma('vm:prefer-inline')
int _testsAfter(Position p, bool checked, int kind, int to, int flags) {
  final bool capture = (p.board[to] != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0;
  int tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0;
  if (capture || kind == PAWN || p.enPassant != NO_SQUARE || checked) {
    tests |= TEST_LOCK;
  }
  return tests;
}

bool _fails(Search s, int why) {
  s.failure = why;
  return false;
}

bool _domino(Search s, int depth, int tests) {
  final Position p = s.position;
  _writeCode(p, s.code, 0);
  if (s.heedDrawn && _setHas(s.drawn, s.code, 0)) {
    return true;   // the repetition rule ends the game
  }
  if (_setPut(s.seen, s.code, 0, 0) >= 0) {
    return true;   // met before: looked at there
  }
  if (tests != 0 && _staticTests(p, _askBit(s.flagged), tests) != 0) {
    return true;
  }
  if (depth == 0) {
    final int stands = _standing(p);
    if (stands == PLAYING) {
      return _fails(s, HORIZON);
    }
    return stands == MATED && p.side == s.flagged ? _fails(s, MATE) : true;
  }
  final c = Context();
  _look(p, c);
  final bool checked = c.checks > 0 && _pawnCheck(p);
  bool any = false;
  int own = _men(p, p.side) & ~_stuckPawns(p);
  while (own != 0) {
    final int from = _lsb(own);
    final int kind = p.board[from] & 7;
    int targets = _targetsOf(p, from, c);
    own &= own - 1;
    if (targets != 0) {
      any = true;
    }
    while (targets != 0) {
      final int to = _lsb(targets);
      final int flags = _flagsOf(p, kind, from, to);
      final int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
      final int next = _testsAfter(p, checked, kind, to, flags);
      targets &= targets - 1;
      for (int i = 0; i < choices; i++) {
        if (s.budget <= 0) {
          return _fails(s, BUDGET);
        }
        s.budget--;
        final int undo = _make(p, from | (to << 6) | (flags << 12), _PROMOTIONS[i]);
        final bool ok = _domino(s, depth - 1, p.enPassant == NO_SQUARE ? next : 0);
        _unmake(p, undo);
        if (!ok) {
          return false;
        }
      }
    }
  }
  return !any && p.side == s.flagged && c.checks > 0 ? _fails(s, MATE) : true;
}

// The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
// stands as before when it is done.
bool _run(Search s, int flagged, int plies, int budget) {
  _setClear(s.seen);
  s.flagged = flagged;
  s.budget = budget;
  s.failure = NOTHING;
  return _domino(s, plies, 0);
}

// Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
// keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
void _failBoth(Search s, int sides, int why) {
  final int m = sides & ~s.dead;
  if ((m & ASK_WHITE) != 0) {
    s.failures[0] = why;
  }
  if ((m & ASK_BLACK) != 0) {
    s.failures[1] = why;
  }
  s.dead |= m;
}

// One more move for the sides in live: those that can pay for it.
@pragma('vm:prefer-inline')
int _pay(Search s, int live) {
  int spent = 0;
  for (int i = 0; i < 2; i++) {
    if (((live >> i) & 1) == 0) {
      continue;
    }
    if (s.budgets[i] <= 0) {
      spent |= 1 << i;
    } else {
      s.budgets[i]--;
    }
  }
  if (spent != 0) {
    _failBoth(s, spent, BUDGET);
  }
  return live & ~spent;
}

void _dominoBoth(Search s, int depth, int live, int tests) {
  final Position p = s.position;
  _writeCode(p, s.code, 0);
  final int met = _setPut(s.seen, s.code, 0, live);
  if (met >= 0) {
    live &= ~met;
    if (live == 0) {
      return;
    }
    _setTag(s.seen, s.code, 0, met | live);
  }
  if (tests != 0) {
    live &= ~_staticTests(p, live, tests);
  }
  if (live == 0) {
    return;
  }
  final int mated = _askBit(p.side);
  if (depth == 0) {
    final int stands = _standing(p);
    if (stands == PLAYING) {
      _failBoth(s, live, HORIZON);
    } else if (stands == MATED) {
      _failBoth(s, live & mated, MATE);
    }
    return;
  }
  final c = Context();
  _look(p, c);
  final bool checked = c.checks > 0 && _pawnCheck(p);
  bool any = false;
  int own = _men(p, p.side) & ~_stuckPawns(p);
  while (own != 0) {
    final int from = _lsb(own);
    final int kind = p.board[from] & 7;
    int targets = _targetsOf(p, from, c);
    own &= own - 1;
    if (targets != 0) {
      any = true;
    }
    while (targets != 0) {
      final int to = _lsb(targets);
      final int flags = _flagsOf(p, kind, from, to);
      final int choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1;
      final int next = _testsAfter(p, checked, kind, to, flags);
      targets &= targets - 1;
      for (int i = 0; i < choices; i++) {
        live = _pay(s, live);
        if (live == 0) {
          return;
        }
        final int undo = _make(p, from | (to << 6) | (flags << 12), _PROMOTIONS[i]);
        _dominoBoth(s, depth - 1, live, p.enPassant == NO_SQUARE ? next : 0);
        _unmake(p, undo);
        live &= ~s.dead;
        if (live == 0) {
          return;
        }
      }
    }
  }
  if (!any && c.checks > 0) {
    _failBoth(s, live & mated, MATE);
  }
}

// Of the sides in ask, those the searches from p prove.
int _runBoth(Search s, Position p, int ask, int plies, int budget) {
  _copyPosition(s.position, p);
  if (ask == ASK_WHITE || ask == ASK_BLACK) {
    final bool proven = _run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget);
    s.failures[ask >> 1] = s.failure;
    return proven ? ask : 0;
  }
  _setClear(s.seen);
  s.budgets[0] = budget;
  s.budgets[1] = budget;
  s.failures[0] = NOTHING;
  s.failures[1] = NOTHING;
  s.dead = 0;
  _dominoBoth(s, plies, ask, 0);
  return ask & ~s.dead;
}

// The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
bool _exitIsDead(Search s) {
  final Position p = s.rulePosition;
  final int flagged = s.ruleFlagged;
  _writeCode(p, s.code, 0);
  if (_setHas(s.ruleDead, s.code, 0)) {
    return true;
  }
  bool proven = _staticTests(p, _askBit(flagged), TEST_BOTH) != 0 || _stalematedSide(p, flagged);
  if (!proven) {
    _copyPosition(s.position, p);
    proven = _run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
    s.ruleBudget -= DOMINO_MOVES - s.budget;
    if (!proven && s.failure != MATE) {
      proven = _stuckMater(p, flagged);
      if (!proven) {
        proven = _run(s, flagged, DEEP_PLIES, DEEP_MOVES);
        s.ruleBudget -= DEEP_MOVES - s.budget;
      }
    }
  }
  if (!proven) {
    return false;
  }
  _writeCode(p, s.code, 0);
  _setPut(s.ruleDead, s.code, 0, 0);
  return true;
}

// Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
bool _ruleMove(Search s, int ply, int move, bool isExit) {
  final Position p = s.rulePosition;
  final int choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1;
  for (int i = 0; i < choices; i++) {
    if (s.ruleBudget <= 0) {
      s.ruleFailure = BUDGET;
      return true;
    }
    s.ruleBudget--;
    final int undo = _make(p, move, _PROMOTIONS[i]);
    bool hit = false;
    if (p.side == s.ruleFlagged && _inCheck(p) && _standing(p) == MATED) {
      s.ruleFailure = MATE;
      hit = true;
    } else if (!isExit) {
      hit = _ruleHits(s, ply + 1);
    } else if (!_exitIsDead(s)) {
      s.ruleFailure = HORIZON;
      hit = true;
    }
    _unmake(p, undo);
    if (hit) {
      return true;
    }
  }
  return false;
}

// The search under a move rule: depth first through the region, the exits of each position first, cut where the
// rule or repetition ends the game and where the clock's bound says that nothing can come in time.
bool _ruleHits(Search s, int ply) {
  final Position p = s.rulePosition;
  _writeCode(p, s.code, 0);
  if (s.useDrawn && _setHas(s.drawn, s.code, 0)) {
    return false;
  }
  final int met = _setPut(s.ruleSeen, s.code, 0, p.halfmove);
  if (met >= 0) {   // met before: again only with a lower clock
    if (met <= p.halfmove) {
      return false;
    }
    _setTag(s.ruleSeen, s.code, 0, p.halfmove);
  }
  final int left = s.moveRule - p.halfmove;
  if (left <= 0) {
    return false;
  }
  if (s.bounded && !_inTime(s.clock, p, left)) {
    return false;
  }
  final c = Context();
  _look(p, c);
  int n = 16 * ply;
  int own = _men(p, p.side) & ~_stuckPawns(p);
  final int enemies = _men(p, p.side ^ WHITE);
  while (own != 0) {
    final int from = _lsb(own);
    own &= own - 1;
    s.ruleFrom[n] = from;
    s.ruleTargets[n] = _targetsOf(p, from, c);
    n++;
  }
  for (int i = 16 * ply; i < n; i++) {
    final int from = s.ruleFrom[i];
    final int kind = p.board[from] & 7;
    int targets = kind == PAWN ? s.ruleTargets[i] : s.ruleTargets[i] & enemies;
    while (targets != 0) {
      final int to = _lsb(targets);
      targets &= targets - 1;
      if (_ruleMove(s, ply, from | (to << 6) | (_flagsOf(p, kind, from, to) << 12), true)) {
        return true;
      }
    }
  }
  for (int i = 16 * ply; i < n; i++) {
    final int from = s.ruleFrom[i];
    final int kind = p.board[from] & 7;
    int targets = kind == PAWN ? 0 : s.ruleTargets[i] & ~enemies;
    while (targets != 0) {
      final int to = _lsb(targets);
      targets &= targets - 1;
      if (_ruleMove(s, ply, from | (to << 6) | (_flagsOf(p, kind, from, to) << 12), false)) {
        return true;
      }
    }
  }
  return false;
}

// The searches again under the rules, for a side they left open without them (first: why the first one failed). True
// when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
bool _runRules(Search s, Position p, int flagged, int moveRule, int first) {
  bool proven = false;
  if (moveRule > 0 && p.halfmove + MAX_LEFT >= moveRule) {
    final int stands = _standing(p);
    _copyPosition(s.rulePosition, p);
    _setClear(s.ruleSeen);
    _setClear(s.ruleDead);
    s.ruleFlagged = flagged;
    s.ruleBudget = RULE_MOVES;
    s.ruleFailure = NOTHING;
    s.moveRule = moveRule;
    s.bounded = p.castling == 0;
    if (stands != PLAYING) {
      proven = p.side != flagged || stands == STALEMATED;
      if (!proven) {
        s.ruleFailure = MATE;
      }
    } else {
      _clockOpen(s.clock, p, flagged ^ WHITE, moveRule - p.halfmove);
      proven = !_ruleHits(s, 0);
    }
    s.moves += RULE_MOVES - (s.ruleBudget > 0 ? s.ruleBudget : 0);
    s.failure = s.ruleFailure;
  } else if (s.useDrawn) {
    final int budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES;
    _copyPosition(s.position, p);
    s.heedDrawn = true;
    proven = _run(s, flagged, DEEP_PLIES, budget);
    s.heedDrawn = false;
    s.moves += budget - s.budget;
  }
  return proven;
}

// ==== 12. The ladder ====

// An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
class Proof {
  bool proven = false;
  int reason = 0;
  int moves = 0;
}

Proof _answer(Search s, bool proven, int reason) {
  final a = Proof();
  a.proven = proven;
  a.reason = reason;
  a.moves = s.moves;
  return a;
}

// Can White (white = true) or Black never be mated from p, whatever legal moves are played?
Proof cannotBeMated(Search s, Position p, bool white, int moveRule) {
  final int flagged = white ? WHITE : BLACK;
  s.moves = 0;
  if (_materialTest(p, flagged)) {
    return _answer(s, true, MATERIAL);
  }
  if (_lockTest(p, _askBit(flagged)) != 0) {
    return _answer(s, true, LOCK);
  }
  if (_stalematedSide(p, flagged)) {
    return _answer(s, true, LOCK);
  }
  _copyPosition(s.position, p);
  bool proven = _run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
  s.moves = DOMINO_MOVES - s.budget;
  if (proven) {
    return _answer(s, true, DOMINO);
  }
  final int first = s.failure;
  if (first != MATE) {
    if (_stuckMater(p, flagged)) {
      return _answer(s, true, STUCK);
    }
    proven = _run(s, flagged, DEEP_PLIES, DEEP_MOVES);
    s.moves += DEEP_MOVES - s.budget;
    if (proven) {
      return _answer(s, true, DEEP);
    }
  }
  s.useDrawn = false;
  proven = _runRules(s, p, flagged, moveRule, first);
  if (proven) {
    return _answer(s, true, RULES);
  }
  return _answer(s, false, s.failure);
}

// ==== 13. Reading a FEN ====

// Why a FEN is refused; 0: it is read.
const int READ = 0;
const int SYNTAX = 1;
const int KINGS = 2;
const int PAWN_RANK = 3;
const int OPPONENT_IN_CHECK = 4;
const int PAWNS = 5;
const int PIECES = 6;
const int PROMOTED = 7;
const int CAPTURES = 8;
const int CHECKS = 9;
const List<String> _FEN_ERRORS = [
  "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
];

// Puts a man (or 0) on a square and returns the one that was there.
int _put(Position p, int sq, int man) {
  final int before = p.board[sq];
  if (before != 0) {
    p.bb[before] ^= _bit(sq);
    p.bb[before & WHITE] ^= _bit(sq);
  }
  if (man != 0) {
    p.bb[man] |= _bit(sq);
    p.bb[man & WHITE] |= _bit(sq);
  }
  p.board[sq] = man;
  return before;
}

// Material no game can reach: more than 8 pawns or 16 men a side; more men beyond the starting set than missing
// pawns can have become (a bishop never changes colour); pawns off their files by more captures than the other
// side has lost men.
@pragma('vm:prefer-inline')
int _beyond(int n, int start) {
  return n > start ? n - start : 0;
}

int _materialProblem(Position p) {
  for (int i = 0; i < 2; i++) {
    final int us = i == 0 ? WHITE : BLACK;
    final int pawns = _count(_men(p, us | PAWN));
    final int bishops = _men(p, us | BISHOP);
    final int extra = _beyond(_count(_men(p, us | QUEEN)), 1) + _beyond(_count(_men(p, us | ROOK)), 2) + _beyond(_count(_men(p, us | KNIGHT)), 2) + _beyond(_count(bishops & _DARK_SQUARES), 1) + _beyond(_count(bishops & ~_DARK_SQUARES), 1);
    if (pawns > 8) {
      return PAWNS;
    }
    if (_count(_men(p, us)) > 16) {
      return PIECES;
    }
    if (extra > 8 - pawns) {
      return PROMOTED;
    }
  }
  final fewest = Int32List(9);   // [j]: the fewest file changes for the pawns so far, from the first j starting files
  for (int i = 0; i < 2; i++) {
    final int us = i == 0 ? WHITE : BLACK;
    final int pawns = _men(p, us | PAWN);
    int pawnFile = _FILE_A;
    if ((_north(_fillNorth(pawns, _ALL)) & pawns) == 0) {
      continue;   // no two on one file: each may have stayed on its own
    }
    for (int j = 0; j < 9; j++) {
      fewest[j] = 0;
    }
    for (int file = 0; file < 8; file++) {
      final int n = _count(pawns & pawnFile);
      pawnFile = pawnFile << 1;
      for (int one = 0; one < n; one++) {
        int left = fewest[0];
        fewest[0] = 99;
        for (int j = 1; j < 9; j++) {
          final int away = file > j - 1 ? file - (j - 1) : j - 1 - file;
          final int here = left + away;
          left = fewest[j];
          fewest[j] = here < fewest[j - 1] ? here : fewest[j - 1];
        }
      }
    }
    if (fewest[8] > 16 - _count(_men(p, us ^ WHITE))) {
      return CAPTURES;
    }
  }
  return READ;
}

// The men that check the king on `king`, of colour by.
int _checkers(Position p, int king, int by) {
  final int occ = _occupied(p);
  final int queens = _men(p, by | QUEEN);
  return ((by == WHITE ? _blackPawnFrom[king] : _whitePawnFrom[king]) & _men(p, by | PAWN)) | (_knightFrom[king] & _men(p, by | KNIGHT)) | (_rookFrom(king, occ) & (_men(p, by | ROOK) | queens)) | (_bishopFrom(king, occ) & (_men(p, by | BISHOP) | queens));
}

// Would the king of the side to move be out of check with manA on a, manB on b and (c >= 0) manC on c?
bool _safeWith(Position p, int a, int manA, int b, int manB, int c, int manC) {
  final int oldA = _put(p, a, manA);
  final int oldB = _put(p, b, manB);
  final int oldC = c >= 0 ? _put(p, c, manC) : 0;
  final bool safe = !_inCheck(p);
  if (c >= 0) {
    _put(p, c, oldC);
  }
  _put(p, b, oldB);
  _put(p, a, oldA);
  return safe;
}

// Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
bool _answersAll(int king, int checking, int s, int filled) {
  int rest = checking & ~_bit(s);
  while (rest != 0) {
    if ((_between[(king << 6) | _lsb(rest)] & filled) == 0) {
      return false;
    }
    rest &= rest - 1;
  }
  return true;
}

// Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
// back, leaves the king out of check. enPassant: only the two-square advance it records; quiet: only moves that leave
// the halfmove clock running.
bool _checkExplained(Position p, int enPassant, bool quiet) {
  final int side = p.side;
  final int mover = side ^ WHITE;
  final int king = _kingSquare(p, side);
  final bool white = mover == WHITE;
  final int up = white ? 8 : -8;
  final int first = white ? 0 : 7;
  if (enPassant != NO_SQUARE) {
    return _safeWith(p, enPassant - up, mover | PAWN, enPassant + up, 0, -1, 0);
  }
  final int checking = _checkers(p, king, mover);
  int all = _men(p, mover);
  final int empty = ~_occupied(p);
  // what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
  // pawn that promoted: each only if one is missing
  final bool missing = _count(_men(p, side)) < 16;
  final bool passant = missing && _count(_men(p, side | PAWN)) < 8;
  final bool promoted = _count(_men(p, mover | PAWN)) < 8;
  final int taken = missing && !quiet ? side | KNIGHT : 0;
  while (all != 0) {
    final int s = _lsb(all);
    final int man = p.board[s];
    final int kind = man & 7;
    final int file = s & 7;
    final int rank = white ? s >> 3 : 7 - (s >> 3);
    final int one = s - up;
    all &= all - 1;
    if (!quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7)) {   // a pawn's advance or capture
      final bool free = (empty & _bit(one)) != 0;
      if (free && _answersAll(king, checking, s, _bit(one)) && _safeWith(p, one, mover | PAWN, s, 0, -1, 0)) {
        return true;
      }
      if (free && kind == PAWN && rank == 3 && (empty & _bit(one - up)) != 0 && _answersAll(king, checking, s, _bit(one - up)) && _safeWith(p, one - up, mover | PAWN, s, 0, -1, 0)) {
        return true;
      }
      for (int sideStep = -1; sideStep <= 1; sideStep += 2) {
        final int x = one + sideStep;
        if (file + sideStep < 0 || file + sideStep > 7 || (empty & _bit(x)) == 0) {
          continue;
        }
        if (taken != 0 && _answersAll(king, checking, s, _bit(x)) && _safeWith(p, x, mover | PAWN, s, taken, -1, 0)) {
          return true;
        }
        if (kind == PAWN && passant && rank == 5 && free && _answersAll(king, checking, s, _bit(x) | _bit(one)) && _safeWith(p, x, mover | PAWN, s, 0, one, side | PAWN)) {
          return true;
        }
      }
    }
    if (kind == PAWN) {
      continue;
    }
    int from = _kingFrom[s];   // a piece's move
    if (kind == KNIGHT) {
      from = _knightFrom[s];
    }
    if (kind == BISHOP) {
      from = _bishopFrom(s, _occupied(p));
    }
    if (kind == ROOK) {
      from = _rookFrom(s, _occupied(p));
    }
    if (kind == QUEEN) {
      from = _rookFrom(s, _occupied(p)) | _bishopFrom(s, _occupied(p));
    }
    from &= empty;
    while (from != 0) {
      final int x = _lsb(from);
      from &= from - 1;
      if (_answersAll(king, checking, s, _bit(x)) && _safeWith(p, x, man, s, taken, -1, 0)) {
        return true;
      }
    }
    if (kind == KING && rank == 0 && (file == 2 || file == 6)) {   // castling, from any two files
      final int rook = file == 6 ? s - 1 : s + 1;
      if (p.board[rook] != (mover | ROOK)) {
        continue;
      }
      for (int kingFile = 1; kingFile < 7; kingFile++) {
        for (int rookFile = 0; rookFile < 8; rookFile++) {
          final int a = 8 * first + kingFile;
          final int b = 8 * first + rookFile;
          if (rookFile == kingFile || (file == 6) != (rookFile > kingFile)) {
            continue;
          }
          if (((_bit(a) | _bit(b)) & ~(empty | _bit(s) | _bit(rook))) != 0) {
            continue;
          }
          if (!_answersAll(king, checking, rook, _bit(a) | _bit(b))) {
            continue;
          }
          _put(p, s, 0);
          _put(p, rook, 0);
          _put(p, a, man);
          _put(p, b, mover | ROOK);
          final bool safe = !_inCheck(p);
          _put(p, a, 0);
          _put(p, b, 0);
          _put(p, s, man);
          _put(p, rook, mover | ROOK);
          if (safe) {
            return true;
          }
        }
      }
    }
  }
  return false;
}

// A letter of a FEN: the man it stands for, or 0.
int _manOf(int letter) {
  final int small = letter | 32;
  final int colour = letter == small ? BLACK : WHITE;
  if (small == 0x70) {
    return colour | PAWN;
  }
  if (small == 0x6e) {
    return colour | KNIGHT;
  }
  if (small == 0x62) {
    return colour | BISHOP;
  }
  if (small == 0x72) {
    return colour | ROOK;
  }
  if (small == 0x71) {
    return colour | QUEEN;
  }
  if (small == 0x6b) {
    return colour | KING;
  }
  return 0;
}

// The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
// board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
// have given: both colours start alike.
void _readCastling(Position p, Uint8List text, int from, int to) {
  int kingFile = -1;
  final rookFiles = Int32List(2);
  rookFiles[0] = -1;
  rookFiles[1] = -1;
  p.castling = 0;
  for (int i = from; i < to; i++) {
    final int letter = text[i] | 32;
    final bool white = letter != text[i];
    final int us = white ? WHITE : BLACK;
    final int first = white ? 0 : 56;
    final int king = _kingSquare(p, us) - first;
    int file = -1;
    if (text[i] == 0x2d || king < 0 || king > 7) {
      continue;
    }
    final int rooks = _men(p, us | ROOK);
    if (letter == 0x6b) {
      for (int f = king + 1; f < 8; f++) {
        if ((rooks & _bit(first + f)) != 0) {
          file = f;
        }
      }
    } else if (letter == 0x71) {
      for (int f = king - 1; f >= 0; f--) {
        if ((rooks & _bit(first + f)) != 0) {
          file = f;
        }
      }
    } else if (letter >= 0x61 && letter <= 0x68 && (rooks & _bit(first + letter - 0x61)) != 0) {
      file = letter - 0x61;
    }
    if (file < 0) {
      continue;
    }
    final int wing = file > king ? 0 : 1;
    if ((kingFile >= 0 && kingFile != king) || (rookFiles[wing] >= 0 && rookFiles[wing] != file)) {
      continue;
    }
    kingFile = king;
    rookFiles[wing] = file;
    final int right = (white ? 0 : 2) + wing;
    p.castling |= 1 << right;
    p.castlingRook[right] = first + file;
  }
  for (int sq = 0; sq < 64; sq++) {
    p.rightsAt[sq] = 0;
  }
  if (kingFile >= 0) {
    p.rightsAt[kingFile] = 3;
    p.rightsAt[56 + kingFile] = 12;
  }
  for (int wing = 0; wing < 2; wing++) {
    if (rookFiles[wing] < 0) {
      continue;
    }
    p.rightsAt[rookFiles[wing]] = 1 << wing;
    p.rightsAt[56 + rookFiles[wing]] = 4 << wing;
  }
}

// A number, at most 9999, or -1 when something else than a digit is in it.
int _readNumber(Uint8List text, int from, int to) {
  int n = 0;
  if (to == from + 1 && text[from] == 0x2d) {
    return 0;
  }
  for (int i = from; i < to; i++) {
    if (text[i] < 0x30 || text[i] > 0x39) {
      return -1;
    }
    n = 10 * n + (text[i] - 0x30);
    if (n > 9999) {
      n = 9999;
    }
  }
  return n;
}

bool _castlingLetter(int letter) {
  final int small = letter | 32;
  return (small >= 0x61 && small <= 0x68) || small == 0x6b || small == 0x71;
}

// Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
int _readFenBytes(Position p, Uint8List text, int n, bool strict) {
  final start = Int32List(6);
  final end = Int32List(6);
  int fields = 0;
  int i = 0;
  _buildTables();
  for (int f = 0; f < 6; f++) {   // the fields; those after the side to move may be missing
    start[f] = 0;
    end[f] = 0;
  }
  while (i < n && fields < 6) {
    while (i < n && (text[i] == 0x20 || (text[i] >= 9 && text[i] <= 13))) {
      i++;
    }
    if (i == n) {
      break;
    }
    start[fields] = i;
    while (i < n && text[i] != 0x20 && (text[i] < 9 || text[i] > 13)) {
      i++;
    }
    end[fields] = i;
    fields++;
  }
  if (fields < 2) {
    return SYNTAX;
  }
  // the board
  for (int k = 0; k < 16; k++) {
    p.bb[k] = 0;
  }
  for (int sq = 0; sq < 64; sq++) {
    p.board[sq] = 0;
  }
  int rank = 7;
  int file = 0;
  for (int k = start[0]; k < end[0]; k++) {
    final int letter = text[k];
    if (letter == 0x2f) {
      if (file != 8 || rank == 0) {
        return SYNTAX;
      }
      rank--;
      file = 0;
    } else if (letter >= 0x31 && letter <= 0x38) {
      file += letter - 0x30;
    } else {
      final int man = _manOf(letter);
      if (man == 0 || file > 7) {
        return SYNTAX;
      }
      _put(p, 8 * rank + file, man);
      file++;
    }
  }
  if (file != 8 || rank != 0) {
    return SYNTAX;
  }
  // the other fields
  if (end[1] - start[1] != 1 || (text[start[1]] != 0x77 && text[start[1]] != 0x62)) {
    return SYNTAX;
  }
  final bool white = text[start[1]] == 0x77;
  final bool rights = end[2] - start[2] > 1 || (fields > 2 && text[start[2]] != 0x2d);
  if (rights) {
    for (int k = start[2]; k < end[2]; k++) {
      if (!_castlingLetter(text[k])) {
        return SYNTAX;
      }
    }
  }
  int square = NO_SQUARE;
  if (end[3] - start[3] == 2) {
    final int f = text[start[3]] - 0x61;
    final int r = text[start[3] + 1] - 0x31;
    if (!_onBoard(f, r)) {
      return SYNTAX;
    }
    square = 8 * r + f;
  } else if (fields > 3 && (end[3] - start[3] != 1 || text[start[3]] != 0x2d)) {
    return SYNTAX;
  }
  p.side = white ? WHITE : BLACK;
  p.enPassant = NO_SQUARE;
  p.halfmove = _readNumber(text, start[4], end[4]);
  if (p.halfmove < 0 || _readNumber(text, start[5], end[5]) < 0) {
    return SYNTAX;
  }
  if (_count(_men(p, WHITE | KING)) != 1 || _count(_men(p, BLACK | KING)) != 1) {
    return KINGS;
  }
  if (((_men(p, WHITE | PAWN) | _men(p, BLACK | PAWN)) & (_RANK_1 | _RANK_8)) != 0) {
    return PAWN_RANK;
  }
  _readCastling(p, text, start[2], end[2]);
  // the en passant square stands only behind a pawn that has just advanced two squares
  final int up = white ? 8 : -8;
  if (square != NO_SQUARE) {
    final bool stands = (square >> 3) == (white ? 5 : 2) && p.halfmove == 0 && p.board[square] == 0;
    if (!stands || p.board[square + up] != 0 || p.board[square - up] != ((p.side ^ WHITE) | PAWN)) {
      square = NO_SQUARE;
    }
  }
  if (_attackedBy(p, _kingSquare(p, p.side ^ WHITE), p.side, _occupied(p))) {
    return OPPONENT_IN_CHECK;
  }
  if (strict) {
    final int problem = _materialProblem(p);
    if (problem != READ) {
      return problem;
    }
    if (square != NO_SQUARE && !_checkExplained(p, square, false)) {
      square = NO_SQUARE;
    }
    if (square == NO_SQUARE && _inCheck(p) && (p.halfmove == 0 || !_checkExplained(p, NO_SQUARE, true))) {
      if (!_checkExplained(p, NO_SQUARE, false)) {
        return CHECKS;
      }
      p.halfmove = 0;   // only a capture or a pawn move gives this check: the clock starts again
    }
  }
  if (square != NO_SQUARE && _canCaptureEnPassant(p, square)) {
    p.enPassant = square;
  }
  return READ;
}

// ==== 14. A game ====

// How a game stands.
const int ONGOING = 0;
const int WHITE_MATES = 1;
const int BLACK_MATES = 2;
const int STALEMATE = 3;
const int SEVENTY_FIVE_MOVES = 4;
const int FIVEFOLD = 5;
const int DEAD_POSITION = 6;
const int WHITE_ON_TIME = 7;
const int BLACK_ON_TIME = 8;
const int WHITE_BY_RESIGNATION = 9;
const int BLACK_BY_RESIGNATION = 10;
const int DRAW_ON_TIME = 11;
const int DRAW_ON_RESIGNATION = 12;
const int FIFTY_MOVES = 13;
const int THREEFOLD = 14;
const List<String> RESULT_NAMES = [
  "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
  "dead position", "white wins on time", "black wins on time", "white wins by resignation",
  "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
];
const int MAX_HISTORY = 160;

// A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
// fiftyMoves and at threefold repetition with threefold; and at a dead position.
class Game {
  final position = Position();
  int result = 0;   // ONGOING until the game ends
  int ply = 0;   // plies played
  int repetitions = 0;   // how many times the position has occurred
  int whiteDownAt = 0;   // the ply at which each side was proven unable to mate, or -1
  int blackDownAt = 0;
  bool fiftyMoves = false;   // the rules it ends at by itself
  bool threefold = false;
  final history = Uint64List(640);   // the codes of the positions since the last capture or pawn move
  int length = 0;
  bool passantBefore = false;   // of the position before: did an en passant capture stand, a pawn's check?
  bool checkBefore = false;
  final Search search = newSearch();
}

@pragma('vm:prefer-inline')
bool _sameCode(Uint64List k, int i, int j) {
  return k[i] == k[j] && k[i + 1] == k[j + 1] && k[i + 2] == k[j + 2] && k[i + 3] == k[j + 3];
}

// The positions before this one that need to come only once more for the game to end.
void _findDrawn(Game g, int repetition) {
  final Search s = g.search;
  final int n = g.length - 1;
  s.useDrawn = false;
  if (n < 4 * (repetition - 2) + 1) {
    return;   // a position comes back at the earliest 4 plies later
  }
  _setClear(s.drawn);
  for (int i = 0; i < n; i++) {
    int times = 0;
    for (int j = i; j < n; j += 2) {
      if (_sameCode(g.history, WORDS * i, WORDS * j)) {
        times++;
      }
    }
    if (times >= repetition - 1 && _setPut(s.drawn, g.history, WORDS * i, 0) < 0) {
      s.useDrawn = true;
    }
  }
}

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
void _lowerFlags(Game g, int tests) {
  final Position p = g.position;
  final Search s = g.search;
  final int ask = (g.blackDownAt < 0 ? ASK_WHITE : 0) | (g.whiteDownAt < 0 ? ASK_BLACK : 0);
  if (ask == 0) {
    return;
  }
  int proven = tests != 0 ? _staticTests(p, ask, tests) : 0;
  proven = _stalematedSides(p, ask, proven);
  if ((ask & ~proven) != 0) {
    final int open = ask & ~proven;
    proven |= _runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
    final first = Int32List(2);
    int deep = 0;
    final int me = _askBit(p.side);
    for (int i = 0; i < 2; i++) {
      first[i] = s.failures[i];
      if ((open & ~proven & (1 << i)) != 0 && first[i] != MATE) {
        deep |= 1 << i;
      }
    }
    if ((deep & me) != 0 && _stuckMater(p, p.side)) {
      proven |= me;
      deep &= ~me;
    }
    if (deep != 0) {
      proven |= _runBoth(s, p, deep, DEEP_PLIES, DEEP_MOVES);
    }
    if ((ask & ~proven) != 0) {
      _findDrawn(g, g.threefold ? 3 : 5);
      for (int i = 0; i < 2; i++) {
        if ((ask & ~proven & (1 << i)) != 0 && _runRules(s, p, i == 0 ? WHITE : BLACK, g.fiftyMoves ? 100 : 150, first[i])) {
          proven |= 1 << i;
        }
      }
    }
  }
  if ((proven & ASK_BLACK) != 0) {
    g.whiteDownAt = g.ply;
  }
  if ((proven & ASK_WHITE) != 0) {
    g.blackDownAt = g.ply;
  }
}

// How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
void _judge(Game g, int tests) {
  final Position p = g.position;
  final int stands = _standing(p);
  if (stands != PLAYING) {
    g.result = stands == STALEMATED ? STALEMATE : p.side == WHITE ? BLACK_MATES : WHITE_MATES;
    return;
  }
  _lowerFlags(g, tests);
  if (p.halfmove >= (g.fiftyMoves ? 100 : 150)) {
    g.result = g.fiftyMoves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES;
  } else if (g.repetitions >= (g.threefold ? 3 : 5)) {
    g.result = g.threefold ? THREEFOLD : FIVEFOLD;
  } else if (g.whiteDownAt >= 0 && g.blackDownAt >= 0) {
    g.result = DEAD_POSITION;
  }
  g.passantBefore = p.enPassant != NO_SQUARE;
  g.checkBefore = _pawnCheck(p);
}

void _gameOpen(Game g, Position p, bool fiftyMoves, bool threefold) {
  _copyPosition(g.position, p);
  g.result = ONGOING;
  g.ply = 0;
  g.repetitions = 1;
  g.whiteDownAt = -1;
  g.blackDownAt = -1;
  g.fiftyMoves = fiftyMoves;
  g.threefold = threefold;
  g.length = 1;
  _writeCode(p, g.history, 0);
  _judge(g, TEST_BOTH);
}

// Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
// false when it is not legal or the game is over.
bool gamePlay(Game g, int from, int to, int promotion) {
  final Position p = g.position;
  if (g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63) {
    return false;
  }
  if ((_men(p, p.side) & _bit(from)) == 0) {
    return false;
  }
  final c = Context();
  _look(p, c);
  if ((_targetsOf(p, from, c) & _bit(to)) == 0) {
    return false;
  }
  final int flags = _flagsOf(p, p.board[from] & 7, from, to);
  final bool promotes = (flags & FLAG_PROMOTION) != 0;
  if (promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)) {
    return false;
  }
  _make(p, from | (to << 6) | (flags << 12), promotion);
  g.ply++;
  // a position before a capture or a pawn move can never come back
  if (p.halfmove == 0) {
    g.length = 0;
  }
  if (g.length == MAX_HISTORY) {
    for (int i = WORDS; i < MAX_HISTORY * WORDS; i++) {
      g.history[i - WORDS] = g.history[i];
    }
    g.length--;
  }
  final int now = WORDS * g.length;
  _writeCode(p, g.history, now);
  g.length++;
  g.repetitions = 1;
  for (int i = now - 2 * WORDS; i >= 0; i -= 8) {
    if (_sameCode(g.history, i, now)) {
      g.repetitions++;
    }
  }
  final int tests = p.halfmove == 0 ? TEST_BOTH : g.passantBefore || g.checkBefore ? TEST_LOCK : 0;
  _judge(g, p.enPassant != NO_SQUARE ? 0 : tests);
  return true;
}

// May the player to move claim a draw (the 50-move rule or threefold repetition)?
bool gameCanClaim(Game g) {
  return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3);
}

// The result if the flag of White (white = true) or Black falls now, or that side resigns.
int gameVerdict(Game g, bool white, bool resigns) {
  if (g.result != ONGOING) {
    return g.result;
  }
  if ((white ? g.blackDownAt : g.whiteDownAt) >= 0) {
    return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME;
  }
  if (white) {
    return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME;
  }
  return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME;
}

// ==== 15. The rest of the interface ====

/// Reads a FEN. Throws a FormatException with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns",
/// "pieces", "promo", "captures" or "checks" (the last five only when strict).
Position readFen(String fen, {bool strict = true}) {
  final text = Uint8List.fromList([for (final c in fen.codeUnits) c < 128 ? c : 1]);
  final p = Position();
  final why = _readFenBytes(p, text, text.length, strict);
  if (why != READ) throw FormatException(_FEN_ERRORS[why]);
  return p;
}

/// The memory of the searches: one for each isolate, for any number of questions.
Search newSearch() {
  final s = Search();
  _setStart(s.seen);
  _setStart(s.drawn);
  _setStart(s.ruleSeen);
  _setStart(s.ruleDead);
  return s;
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fiftyMoves and at threefold repetition with threefold; and at a dead position.
Game newGame(Position p, {bool fiftyMoves = false, bool threefold = false}) {
  final g = Game();
  _gameOpen(g, p, fiftyMoves, threefold);
  return g;
}
