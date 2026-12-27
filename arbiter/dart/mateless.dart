// Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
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
void _takeCensus(Uint64List b, Census c) {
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

// One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
// -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
// structure leaks whichever side is asked about, otherwise the sets the net reads.
bool _lockLevel(Census c, Reach out_) {
  final int wp = c.wp;
  final int bp = c.bp;
  if (_pawnsBreak(_fillNorth(wp, ~(bp & ~c.wk)), _fillSouth(bp, ~(wp & ~c.bk)))) {
    return false;
  }
  int wFixed = wp;
  int bFixed = bp;
  int wKing = c.wk;
  int bKing = c.bk;
  int wTake = c.wk;
  int bTake = c.bk;
  int wWall = _ALL;
  int bWall = _ALL;
  bool changed = true;
  while (changed) {
    final int wWallBefore = wWall;
    final int bWallBefore = bWall;
    wWall = wp & ~bTake;
    bWall = bp & ~wTake;
    final int wf = wFixed & wWall & _south(bWall | wFixed);
    final int bf = bFixed & bWall & _north(wWall | bFixed);
    if (wWall == wWallBefore && bWall == bWallBefore && wf == wFixed && bf == bFixed) {
      break;
    }
    int w = wKing;
    int b = bKing;
    final int wOpen = ~(wf | _sideways(_south(bf)));
    final int bOpen = ~(bf | _sideways(_north(wf)));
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

// Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
// bishops of one side on one colour.
int _lockCensus(Census c, int ask) {
  if ((c.wTwin | c.bTwin) != 0) {
    return 0;
  }
  final s = Reach();
  if (!_lockLevel(c, s)) {
    return 0;
  }
  return ask & ~_netLeaksTo(c, s, ask);
}

// The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
int _lockBoard(Uint64List b, int ask) {
  final int pieces = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN] | b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN];
  if (pieces != 0) {
    return 0;
  }
  final c = Census();
  _takeCensus(b, c);
  return _lockCensus(c, ask);
}

int _lockTest(Position p, int ask) {
  return p.enPassant != NO_SQUARE ? 0 : _lockBoard(p.bb, ask);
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

// ==== 11. The searches ====

// The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
// to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
// met before, and where the static tests prove the side.
const int DOMINO_PLIES = 3;
const int DOMINO_MOVES = 10;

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
Proof cannotBeMated(Search s, Position p, bool white) {
  final int flagged = white ? WHITE : BLACK;
  s.moves = 0;
  if (_materialTest(p, flagged)) {
    return _answer(s, true, MATERIAL);
  }
  if (_lockTest(p, _askBit(flagged)) != 0) {
    return _answer(s, true, LOCK);
  }
  _copyPosition(s.position, p);
  final bool proven = _run(s, flagged, DOMINO_PLIES, DOMINO_MOVES);
  s.moves = DOMINO_MOVES - s.budget;
  if (proven) {
    return _answer(s, true, DOMINO);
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

// Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
void _lowerFlags(Game g, int tests) {
  final Position p = g.position;
  final Search s = g.search;
  final int ask = (g.blackDownAt < 0 ? ASK_WHITE : 0) | (g.whiteDownAt < 0 ? ASK_BLACK : 0);
  if (ask == 0) {
    return;
  }
  int proven = tests != 0 ? _staticTests(p, ask, tests) : 0;
  if ((ask & ~proven) != 0) {
    final int open = ask & ~proven;
    proven |= _runBoth(s, p, open, DOMINO_PLIES, DOMINO_MOVES);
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
  return s;
}

/// Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
/// fiftyMoves and at threefold repetition with threefold; and at a dead position.
Game newGame(Position p, {bool fiftyMoves = false, bool threefold = false}) {
  final g = Game();
  _gameOpen(g, p, fiftyMoves, threefold);
  return g;
}
