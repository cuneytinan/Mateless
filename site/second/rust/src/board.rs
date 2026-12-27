//! The reference board (`src/board.js`): pieces, bitboards, magic bitboards, legal move generation,
//! moves made and taken back, the exact code of a position, FEN. Everything Mateless stands on
//! and nothing it adds; standard techniques. A platform with a board of its own keeps it, and
//! gives each Mateless layer what that layer uses from here.


// ─── 1. Pieces, colours, squares ─────────────────────────────────────────────────────────

pub const BLACK: u8 = 0;
pub const WHITE: u8 = 8;
pub const PAWN: u8 = 1;
pub const KING: u8 = 2;
pub const QUEEN: u8 = 3;
pub const KNIGHT: u8 = 4;
pub const ROOK: u8 = 5;
pub const BISHOP: u8 = 6;
pub const NO_SQUARE: i32 = -1;
pub const PROMOTION_ORDER: [u8; 4] = [QUEEN, ROOK, BISHOP, KNIGHT];


const PIECE_LETTERS: &[u8; 15] = b" pkqnrb  PKQNRB";


// ─── 2. Bitboards ────────────────────────────────────────────────────────────────────────

pub(crate) const FILE_A: u64 = 0x0101_0101_0101_0101;
pub(crate) const FILE_H: u64 = FILE_A << 7;
const FILE_AB: u64 = FILE_A | (FILE_A << 1);
const FILE_GH: u64 = FILE_H | (FILE_H >> 1);
pub(crate) const RANK_1: u64 = 0xff;
pub(crate) const RANK_8: u64 = 0xff << 56;
/// a1 is dark.
pub(crate) const DARK_SQUARES: u64 = 0xAA55_AA55_AA55_AA55;

#[inline(always)]
pub(crate) const fn bit(sq: usize) -> u64 { 1u64 << sq }
#[inline(always)]
pub(crate) fn lsb(w: u64) -> usize { (w.trailing_zeros() & 63) as usize }
/// Both horizontal neighbours of every square of the set.
#[inline(always)]
pub(crate) fn sideways(w: u64) -> u64 { ((w << 1) & !FILE_A) | ((w >> 1) & !FILE_H) }
/// Two files east and west.
#[inline(always)]
fn sideways2(w: u64) -> u64 { ((w << 2) & !FILE_AB) | ((w >> 2) & !FILE_GH) }
#[inline(always)]
pub(crate) fn north(w: u64) -> u64 { w << 8 }
#[inline(always)]
pub(crate) fn south(w: u64) -> u64 { w >> 8 }
/// Every square of the set together with its eight neighbours.
#[inline(always)]
pub(crate) fn zone(w: u64) -> u64 { let v = w | (w << 8) | (w >> 8); v | sideways(v) }
/// The four diagonal neighbours of every square of the set.
#[inline(always)]
pub(crate) fn diagonal(w: u64) -> u64 { sideways((w << 8) | (w >> 8)) }

#[derive(Clone, Copy)]
struct Magic { mask: u64, magic: u64, shift: u32, offset: usize }

pub(crate) struct Tables {
    pub(crate) knight: [u64; 64],
    pub(crate) king: [u64; 64],
    white_pawn_attacks: [u64; 64],
    black_pawn_attacks: [u64; 64],
    pub(crate) between: [[u64; 64]; 64],
    pub(crate) line: [[u64; 64]; 64],
    rook: [Magic; 64],
    bishop: [Magic; 64],
    slider_attacks: [u64; SLIDER_SETS],
    rook_empty: [u64; 64],
    bishop_empty: [u64; 64],
}
/// How many attack sets the rooks (102,400) and the bishops (5,248) have, for every square and occupancy of their masks.
const SLIDER_SETS: usize = 107_648;

type Directions = [(i32, i32); 4];
const ROOK_DIRS: Directions = [(1, 0), (0, 1), (-1, 0), (0, -1)];
const BISHOP_DIRS: Directions = [(1, 1), (-1, 1), (-1, -1), (1, -1)];

const fn on_board(f: i32, r: i32) -> bool { f >= 0 && f < 8 && r >= 0 && r < 8 }

const fn step_table(steps: &[(i32, i32)]) -> [u64; 64] {
    let mut t = [0u64; 64];
    let mut sq = 0;
    while sq < 64 {
        let mut i = 0;
        while i < steps.len() {
            let (f, r) = ((sq & 7) as i32 + steps[i].0, (sq >> 3) as i32 + steps[i].1);
            if on_board(f, r) { t[sq] |= bit((8 * r + f) as usize); }
            i += 1;
        }
        sq += 1;
    }
    t
}

/// The squares from sq on in these directions, each up to and with the first man of occ.
const fn slide(sq: usize, occ: u64, dirs: &Directions) -> u64 {
    let (mut a, mut i) = (0, 0);
    while i < 4 {
        let (df, dr) = dirs[i];
        let (mut f, mut r) = ((sq & 7) as i32 + df, (sq >> 3) as i32 + dr);
        while on_board(f, r) {
            let s = bit((8 * r + f) as usize);
            a |= s;
            if occ & s != 0 { break; }
            f += df; r += dr;
        }
        i += 1;
    }
    a
}

/// The squares whose men can stop a slider on sq: all but the last in each direction.
const fn relevant_mask(sq: usize, dirs: &Directions) -> u64 {
    let (mut m, mut i) = (0, 0);
    while i < 4 {
        let (df, dr) = dirs[i];
        let (mut f, mut r) = ((sq & 7) as i32 + df, (sq >> 3) as i32 + dr);
        while on_board(f + df, r + dr) {
            m |= bit((8 * r + f) as usize);
            f += df; r += dr;
        }
        i += 1;
    }
    m
}

/// Magic numbers for the slider tables, found once by random search (seed 0x9E3779B97F4A7C15) and
/// kept here, so that building the tables takes about a millisecond. Building them checks every
/// occupancy: a magic that sent two different attack sets to one slot would stop the program.
const ROOK_MAGICS: [u64; 64] = [
    0x1080004008801020, 0x0840092002C03000, 0x1900200010400900, 0x0880100008000480,
    0x4200100420080200, 0x8100020100080400, 0x0200040110886200, 0x0200008040220411,
    0x0404800084400220, 0x0000401000402000, 0x0086001081220440, 0x0408800800100280,
    0x000A001201040820, 0x8848800200840080, 0x4001000100040200, 0x0442000102105084,
    0x9080010020804100, 0x0040404000201009, 0x0000808010002009, 0x2200090021D00100,
    0x0008008008040080, 0x0004004002010040, 0x0011040008015042, 0x00000A0001768104,
    0x0000800080204009, 0x2010004140002001, 0x9800200280100080, 0x1000100080080080,
    0x0442000A00049020, 0x2100040080020080, 0x0800120400900148, 0x0010040A00128541,
    0x2800804000800030, 0x1010002000400041, 0x4000200011004100, 0x0610008410800800,
    0x0400802402800800, 0xC100020080800400, 0x0002000802000401, 0x0182085882000401,
    0x0220204000808000, 0x2860100040024022, 0x0001002004110040, 0x99101042000A0020,
    0x0004080004008080, 0x0010040002008080, 0x2012004881020004, 0x8300842444820011,
    0x0088403882010200, 0x0820400080210100, 0x0110910040A00300, 0x0801100280080480,
    0x0242009008200600, 0x1002000489500200, 0x0040800200010080, 0x0091800041000080,
    0x0000209300488001, 0x04C1002414824001, 0x020020000B001041, 0x7000100004200901,
    0x8002002004100802, 0x30010002084C0007, 0x0888221800813004, 0x4000002840840112,
];
const BISHOP_MAGICS: [u64; 64] = [
    0xA010041108003100, 0x006082020A002900, 0x6810010619200000, 0x08281A0520000408,
    0x0001104001000400, 0x0018901008048400, 0x00040A0210245280, 0x000200210808A402,
    0x9140048410821200, 0x0800091010820041, 0x20504804832202C0, 0x0100091401081000,
    0x8021011140000012, 0x0810020804450400, 0x208B0542109008A2, 0x0080084A08040204,
    0x0040E2A80811244C, 0x2505022008008108, 0x0430220100420040, 0x010A040420220040,
    0x1105000290400000, 0x0093001200822120, 0x4000A62048043004, 0x280120048A015004,
    0x006090002A020814, 0x44042000240800D0, 0x01102800040A4400, 0x1004080080220040,
    0x0001001011004024, 0x0010044000805040, 0x0914041200820100, 0x0004821012821480,
    0x0024040500C05021, 0x0088611002080200, 0x0116080A00040020, 0x4000020080080080,
    0x2450450140840040, 0x0000880201484100, 0x0222020404020092, 0x8081110600002E00,
    0x2842101105000801, 0x1100809008001025, 0x00020202221C0400, 0x0422014022009020,
    0x0210046102100C00, 0xC004008082029102, 0x00AA461801101200, 0x0404080080201108,
    0x020542108C205002, 0x0410544804100100, 0x0040910841100000, 0x0400200042021100,
    0x00004204850400C0, 0x0200100410A42102, 0x1040020801210102, 0x0805040410420000,
    0x2884804130100200, 0x800C262201242000, 0x1058000194108800, 0x0014221054420204,
    0x0104000012A02200, 0x0200881003300100, 0x0140400202840100, 0x0402020801010201,
];

impl Tables {
    const EMPTY: Tables = {
        const NONE: Magic = Magic { mask: 0, magic: 0, shift: 0, offset: 0 };
        Tables { knight: [0; 64], king: [0; 64], white_pawn_attacks: [0; 64], black_pawn_attacks: [0; 64], between: [[0; 64]; 64],
                 line: [[0; 64]; 64], rook: [NONE; 64], bishop: [NONE; 64], slider_attacks: [0; SLIDER_SETS], rook_empty: [0; 64], bishop_empty: [0; 64] }
    };

    /// Fills the attack sets of the rooks or the bishops from `offset` on.
    const fn fill_sliders(&mut self, rook: bool, mut offset: usize) {
        let dirs = if rook { &ROOK_DIRS } else { &BISHOP_DIRS };
        let mut sq = 0;
        while sq < 64 {
            let mask = relevant_mask(sq, dirs);
            let bits = mask.count_ones();
            let m = Magic { mask, magic: if rook { ROOK_MAGICS[sq] } else { BISHOP_MAGICS[sq] }, shift: 64 - bits, offset };
            let mut sub = 0u64;
            loop {
                let a = slide(sq, sub, dirs);
                let i = offset + (sub.wrapping_mul(m.magic) >> m.shift) as usize;
                assert!(self.slider_attacks[i] == 0 || self.slider_attacks[i] == a, "magic collision");
                self.slider_attacks[i] = a;
                sub = sub.wrapping_sub(mask) & mask;
                if sub == 0 { break; }
            }
            if rook { self.rook[sq] = m; self.rook_empty[sq] = slide(sq, 0, dirs); } else { self.bishop[sq] = m; self.bishop_empty[sq] = slide(sq, 0, dirs); }
            offset += 1 << bits;
            sq += 1;
        }
    }

    const fn fill(&mut self) {
        self.knight = step_table(&[(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]);
        self.king = step_table(&[(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]);
        self.white_pawn_attacks = step_table(&[(-1, 1), (1, 1)]);
        self.black_pawn_attacks = step_table(&[(-1, -1), (1, -1)]);
        self.fill_sliders(true, 0);
        self.fill_sliders(false, 102_400);
        let mut a = 0;
        while a < 64 {
            let mut b = 0;
            while b < 64 {
                let mut kind = 0;
                while kind < 2 {
                    let (dirs, open) = if kind == 0 { (&ROOK_DIRS, &self.rook_empty) } else { (&BISHOP_DIRS, &self.bishop_empty) };
                    if open[a] & bit(b) != 0 {
                        self.line[a][b] = (open[a] & open[b]) | bit(a) | bit(b);
                        self.between[a][b] = slide(a, bit(b), dirs) & slide(b, bit(a), dirs);
                    }
                    kind += 1;
                }
                b += 1;
            }
            a += 1;
        }
    }
}

impl Tables {
    #[inline(always)]
    pub(crate) fn rook_attacks(&self, sq: usize, occ: u64) -> u64 {
        let m = &self.rook[sq & 63];
        let i = m.offset + ((occ & m.mask).wrapping_mul(m.magic) >> m.shift) as usize;
        debug_assert!(i < self.slider_attacks.len());
        // SAFETY: build_magics filled offset .. offset + 2^(64 - shift) for this square, and the
        // index above is below that end for every occupancy.
        unsafe { *self.slider_attacks.get_unchecked(i) }
    }
    #[inline(always)]
    pub(crate) fn bishop_attacks(&self, sq: usize, occ: u64) -> u64 {
        let m = &self.bishop[sq & 63];
        let i = m.offset + ((occ & m.mask).wrapping_mul(m.magic) >> m.shift) as usize;
        debug_assert!(i < self.slider_attacks.len());
        // SAFETY: as in rook_attacks.
        unsafe { *self.slider_attacks.get_unchecked(i) }
    }
}

/* A native program has the tables made by the compiler, so that no call has to ask whether they are there. WebAssembly's
   would be a megabyte to download: there the first call makes them, in place. */
#[cfg(not(target_arch = "wasm32"))]
#[allow(long_running_const_eval)]
static TABLES: Tables = {
    let mut t = Tables::EMPTY;
    t.fill();
    t
};
#[cfg(not(target_arch = "wasm32"))]
#[inline(always)]
pub(crate) fn tables() -> &'static Tables { &TABLES }

#[cfg(target_arch = "wasm32")]
struct Later(std::cell::UnsafeCell<Tables>, std::cell::Cell<bool>);
// SAFETY: the module runs on one thread.
#[cfg(target_arch = "wasm32")]
unsafe impl Sync for Later {}
#[cfg(target_arch = "wasm32")]
static TABLES: Later = Later(std::cell::UnsafeCell::new(Tables::EMPTY), std::cell::Cell::new(false));
#[cfg(target_arch = "wasm32")]
#[inline(always)]
pub(crate) fn tables() -> &'static Tables {
    #[cold]
    fn make() {
        // SAFETY: nothing has read the tables yet, and nothing changes them after this.
        unsafe { (*TABLES.0.get()).fill(); }
        TABLES.1.set(true);
    }
    if !TABLES.1.get() { make(); }
    unsafe { &*TABLES.0.get() }
}
/// Builds the tables now (otherwise the first call does).
pub fn init() { tables(); }

// ─── 3–4. Castling files, position ───────────────────────────────────────────────────────

#[derive(Clone, Copy)]
pub(crate) struct Undo { mv: u32, piece: u8, captured: u8, castling: u8, ep: i32, halfmove: u32 }

/// The fields the static tests read (the bitboards and the en passant square) come first, so that
/// a test reads two adjacent cache lines and the start of a third.
#[derive(Clone)]
#[repr(C)]
pub struct Position {
    /// Bitboards by piece code; bb[BLACK] = all black pieces, bb[WHITE] = all white pieces.
    pub bb: [u64; 16],
    /// The en passant square, kept only while a legal capture onto it exists.
    pub ep: i32,
    pub halfmove: u32,
    pub side: u8,
    /// Castling rights: 1 White king-side, 2 White queen-side, 4 Black king-side, 8 Black queen-side.
    pub castling: u8,
    /// The piece on each square, 0 when empty.
    pub board: [u8; 64],
    /// The rights lost for good when a piece leaves or lands on each square (the castling skeleton).
    rights_at: [u8; 64],
    undo: Vec<Undo>,
}

impl Position {
    pub(crate) fn empty(rights_at: [u8; 64]) -> Position {
        Position { board: [0; 64], bb: [0; 16], side: WHITE, castling: 0, ep: NO_SQUARE, halfmove: 0, rights_at, undo: Vec::new() }
    }
    /// Forgets the moves that could be taken back (a game keeps only its current position).
    pub(crate) fn forget_undo(&mut self) { self.undo.clear(); }
    /// Copies the position, not its undo stack (which starts empty, keeping its capacity).
    pub fn copy_from(&mut self, o: &Position) {
        self.board = o.board; self.bb = o.bb; self.side = o.side; self.castling = o.castling;
        self.ep = o.ep; self.halfmove = o.halfmove; self.rights_at = o.rights_at; self.undo.clear();
    }
    fn put(&mut self, sq: usize, piece: u8) {
        self.board[sq] = piece;
        self.bb[piece as usize] |= bit(sq);
        self.bb[(piece & WHITE) as usize] |= bit(sq);
    }
    /// Puts a man (or 0) on a square and returns the one that stood there.
    pub(crate) fn replace(&mut self, sq: usize, man: u8) -> u8 {
        let before = self.board[sq];
        if before != 0 { self.bb[before as usize] ^= bit(sq); self.bb[(before & WHITE) as usize] ^= bit(sq); }
        if man != 0 { self.put(sq, man); } else { self.board[sq] = 0; }
        before
    }
    #[inline(always)]
    pub fn king_square(&self, color: u8) -> usize { lsb(self.bb[(color | KING) as usize]) }
    #[inline(always)]
    fn occupied(&self) -> u64 { self.bb[0] | self.bb[8] }
}

pub(crate) fn rights_from_skeleton(skeleton: &[u8; 8]) -> [u8; 64] {
    let mut r = [0u8; 64];
    for f in 0..8 { r[f] = skeleton[f]; r[56 + f] = skeleton[f] << 2; }
    r
}
pub(crate) const STANDARD_SKELETON: [u8; 8] = [2, 0, 0, 0, 3, 0, 0, 1];

// ─── 5. Attacks ──────────────────────────────────────────────────────────────────────────

/// Is `sq` attacked by colour `by`, with the board occupied as `occ`? (attackedBy)
fn attacked_by(pos: &Position, sq: usize, by: u8, occ: u64) -> bool {
    let t = tables();
    let b = &pos.bb;
    let pawn_from = if by == WHITE { &t.black_pawn_attacks } else { &t.white_pawn_attacks };
    if pawn_from[sq] & b[(by | PAWN) as usize] != 0 { return true; }
    if t.knight[sq] & b[(by | KNIGHT) as usize] != 0 { return true; }
    if t.king[sq] & b[(by | KING) as usize] != 0 { return true; }
    let q = b[(by | QUEEN) as usize];
    let r = b[(by | ROOK) as usize] | q;
    if r != 0 && t.rook_attacks(sq, occ) & r != 0 { return true; }
    let bi = b[(by | BISHOP) as usize] | q;
    bi != 0 && t.bishop_attacks(sq, occ) & bi != 0
}

/// The men of colour `by` that attack `sq`, its king left out.
pub(crate) fn attackers(pos: &Position, sq: usize, by: u8) -> u64 {
    let (t, b, occ, q) = (tables(), &pos.bb, pos.occupied(), pos.bb[(by | QUEEN) as usize]);
    ((if by == WHITE { &t.black_pawn_attacks } else { &t.white_pawn_attacks })[sq] & b[(by | PAWN) as usize])
        | (t.knight[sq] & b[(by | KNIGHT) as usize])
        | (t.rook_attacks(sq, occ) & (b[(by | ROOK) as usize] | q))
        | (t.bishop_attacks(sq, occ) & (b[(by | BISHOP) as usize] | q))
}

pub fn is_attacked(pos: &Position, sq: usize, by: u8) -> bool { attacked_by(pos, sq, by, pos.occupied()) }
pub fn in_check(pos: &Position) -> bool { is_attacked(pos, pos.king_square(pos.side), pos.side ^ WHITE) }

/// Is the en passant capture from → ep legal for the side to move? (epCaptureLegal)
fn ep_capture_legal(pos: &Position, from: usize, ep: usize) -> bool {
    let t = tables();
    let (us, them, b) = (pos.side, pos.side ^ WHITE, &pos.bb);
    let captured = ep ^ 8;
    let k = pos.king_square(us);
    let occ = (pos.occupied() & !bit(from) & !bit(captured)) | bit(ep);
    let pawn_from = if us == WHITE { &t.white_pawn_attacks } else { &t.black_pawn_attacks };
    if pawn_from[k] & b[(them | PAWN) as usize] & !bit(captured) != 0 { return false; }
    if t.knight[k] & b[(them | KNIGHT) as usize] != 0 { return false; }
    if t.king[k] & b[(them | KING) as usize] != 0 { return false; }
    let q = b[(them | QUEEN) as usize];
    if t.rook_attacks(k, occ) & (b[(them | ROOK) as usize] | q) != 0 { return false; }
    if t.bishop_attacks(k, occ) & (b[(them | BISHOP) as usize] | q) != 0 { return false; }
    true
}

/// Can a pawn of the side to move legally capture onto `ep`? (canCaptureEnPassant)
fn can_capture_en_passant(pos: &Position, ep: usize) -> bool {
    let t = tables();
    let from = if pos.side == WHITE { &t.black_pawn_attacks } else { &t.white_pawn_attacks };
    let mut p = from[ep] & pos.bb[(pos.side | PAWN) as usize];
    while p != 0 { let sq = lsb(p); p &= p - 1; if ep_capture_legal(pos, sq, ep) { return true; } }
    false
}

// ─── 6. Legal move generation ────────────────────────────────────────────────────────────

pub const FLAG_CASTLE: u32 = 1;
pub const FLAG_EP: u32 = 2;
pub const FLAG_DOUBLE: u32 = 4;
pub const FLAG_PROMO: u32 = 8;
pub const MOVE_STRIDE: usize = 256;

/// What move generation needs to know about the side to move (MoveContext).
#[derive(Clone, Copy, Default)]
pub struct Ctx { pub king: usize, pub checks: u8, ev: u64, pin: u64 }

/// The enemy sliders on a line with the king: with nothing between a check, with exactly one piece
/// between, ours, a pin; no slider's rays are looked up. (computeContext)
pub(crate) fn compute_context(pos: &Position) -> Ctx {
    let t = tables();
    let (us, them, b) = (pos.side, pos.side ^ WHITE, &pos.bb);
    let k = pos.king_square(us);
    let occ = pos.occupied();
    let q = b[(them | QUEEN) as usize];
    let pawn_from = if us == WHITE { &t.white_pawn_attacks } else { &t.black_pawn_attacks };
    let mut check = (t.knight[k] & b[(them | KNIGHT) as usize]) | (pawn_from[k] & b[(them | PAWN) as usize]);
    let mut pin = 0;
    let mut sn = (t.rook_empty[k] & (b[(them | ROOK) as usize] | q)) | (t.bishop_empty[k] & (b[(them | BISHOP) as usize] | q));
    while sn != 0 {
        let s = lsb(sn);
        let bl = t.between[k][s] & occ;
        if bl == 0 { check |= bit(s); } else if bl & (bl - 1) == 0 { pin |= bl & b[us as usize]; }
        sn &= sn - 1;
    }
    let (checks, ev) = if check == 0 { (0, !0u64) }
        else if check & (check - 1) == 0 { (1, t.between[k][lsb(check)] | check) }
        else { (2, 0) };
    Ctx { king: k, checks, ev, pin }
}

/// Is the way free for the king on king_sq to castle with its rook on rook_sq? (castlingOpen)
fn castling_open(king_sq: usize, rook_sq: usize, occ: u64) -> bool {
    let (t, king_side, rank) = (tables(), rook_sq > king_sq, king_sq & 56);
    let (king_to, rook_to) = if king_side { (rank | 6, rank | 5) } else { (rank | 2, rank | 3) };
    let way = t.between[king_sq & 63][king_to] | t.between[rook_sq & 63][rook_to] | bit(king_to) | bit(rook_to);
    way & occ & !bit(king_sq) & !bit(rook_sq) == 0
}
/// And safe? attacks: what the enemy attacks with the king off the board; the king is not in check.
/// (castlingSafe)
fn castling_safe(pos: &Position, king_sq: usize, rook_sq: usize, occ: u64, attacks: u64) -> bool {
    let (t, king_side, rank, them) = (tables(), rook_sq > king_sq, king_sq & 56, pos.side ^ WHITE);
    let (king_to, rook_to) = if king_side { (rank | 6, rank | 5) } else { (rank | 2, rank | 3) };
    if (t.between[king_sq & 63][king_to] | bit(king_to)) & attacks != 0 { return false; }
    let after = (occ & !bit(king_sq) & !bit(rook_sq)) | bit(king_to) | bit(rook_to);   // the rook may have stood in a rook's way
    t.rook_attacks(king_to, after) & (pos.bb[(them | ROOK) as usize] | pos.bb[(them | QUEEN) as usize]) == 0
}

/// Every square attacked by `by` with the board occupied as `occ`. (enemyAttacks)
fn enemy_attacks(pos: &Position, by: u8, occ: u64) -> u64 {
    let t = tables();
    let b = &pos.bb;
    let p = b[(by | PAWN) as usize];
    let mut a = if by == WHITE { sideways(north(p)) } else { sideways(south(p)) };
    let n = b[(by | KNIGHT) as usize];
    if n != 0 {
        let (one, two) = (sideways(n), sideways2(n));
        a |= (one << 16) | (one >> 16) | (two << 8) | (two >> 8);
    }
    a |= t.king[pos.king_square(by)];
    let q = b[(by | QUEEN) as usize];
    let mut s = b[(by | ROOK) as usize] | q;
    while s != 0 { let sq = lsb(s); s &= s - 1; a |= t.rook_attacks(sq, occ); }
    s = b[(by | BISHOP) as usize] | q;
    while s != 0 { let sq = lsb(s); s &= s - 1; a |= t.bishop_attacks(sq, occ); }
    a
}

/// The legal targets of the piece on `from`, a piece of the side to move. (legalTargets)
#[inline(always)]
pub(crate) fn legal_targets(pos: &Position, from: usize, ctx: &Ctx) -> u64 {
    let ty = pos.board[from & 63] & 7;
    if ty == KING { return king_targets(pos, from, ctx); }
    let t = tables();
    let (us, them, b) = (pos.side, pos.side ^ WHITE, &pos.bb);
    let occ = pos.occupied();
    let mut m = ctx.ev;
    if ctx.pin & bit(from) != 0 { m &= t.line[ctx.king & 63][from & 63]; }
    match ty {
        PAWN => {
            let mut tg = 0;
            let ahead = if us == WHITE { from + 8 } else { from - 8 } & 63;
            if pos.board[ahead] == 0 {
                tg = bit(ahead);
                if (from >> 3) == if us == WHITE { 1 } else { 6 } {
                    let two = if us == WHITE { from + 16 } else { from - 16 } & 63;
                    if pos.board[two] == 0 { tg |= bit(two); }
                }
            }
            let attacks = if us == WHITE { &t.white_pawn_attacks } else { &t.black_pawn_attacks };
            tg = (tg | (attacks[from & 63] & b[them as usize])) & m;
            if pos.ep != NO_SQUARE {
                let ep = pos.ep as usize;
                if attacks[from & 63] & bit(ep) != 0 && ep_capture_legal(pos, from, ep) { tg |= bit(ep); }
            }
            tg
        }
        KNIGHT => t.knight[from & 63] & !b[us as usize] & m,
        BISHOP => t.bishop_attacks(from, occ) & !b[us as usize] & m,
        ROOK => t.rook_attacks(from, occ) & !b[us as usize] & m,
        QUEEN => (t.rook_attacks(from, occ) | t.bishop_attacks(from, occ)) & !b[us as usize] & m,
        _ => panic!("unknown piece {} on {}", pos.board[from & 63], from),
    }
}

/// The legal targets of the king of the side to move, on `from`: its steps to squares the enemy
/// does not attack (with the king off the board), and its castlings.
#[inline(never)]
fn king_targets(pos: &Position, from: usize, ctx: &Ctx) -> u64 {
    let t = tables();
    let (us, them, b) = (pos.side, pos.side ^ WHITE, &pos.bb);
    let occ = pos.occupied();
    let (mut targets, mut castles) = (t.king[from & 63] & !b[us as usize], 0);
    if pos.castling != 0 && ctx.checks == 0 {
        let mut rooks = b[(us | ROOK) as usize] & (0xff << (from & 56));
        while rooks != 0 {
            let sq = lsb(rooks); rooks &= rooks - 1;
            if pos.castling & pos.rights_at[sq] != 0 && castling_open(from, sq, occ) { castles |= bit(sq); }
        }
    }
    if targets | castles == 0 { return 0; }
    let attacks = enemy_attacks(pos, them, occ & !bit(from));
    targets &= !attacks;
    while castles != 0 {
        let sq = lsb(castles); castles &= castles - 1;
        if castling_safe(pos, from, sq, occ, attacks) { targets |= bit(sq); }
    }
    targets
}

/// The flags of the move from → to for a piece of type `ty`. (flagsOf)
#[inline(always)]
pub(crate) fn flags_of(pos: &Position, ty: u8, from: usize, to: usize) -> u32 {
    if ty == PAWN {
        if to as i32 == pos.ep { return FLAG_EP; }
        if to == from + 16 || from == to + 16 { return FLAG_DOUBLE; }
        return if to < 8 || to > 55 { FLAG_PROMO } else { 0 };
    }
    if ty == KING { let target = pos.board[to]; if target != 0 && (target & WHITE) == pos.side { return FLAG_CASTLE; } }
    0
}

/// Writes the legal moves into `out` and returns their number, in the engine's order. (generateLegalMoves)
pub fn generate_legal_moves(pos: &Position, out: &mut [u32; MOVE_STRIDE]) -> usize {
    let ctx = compute_context(pos);
    let mut n = 0;
    let mut own = pos.bb[pos.side as usize];
    while own != 0 {
        let from = lsb(own); own &= own - 1;
        let ty = pos.board[from] & 7;
        let mut tg = legal_targets(pos, from, &ctx);
        while tg != 0 {
            let to = lsb(tg); tg &= tg - 1;
            out[n] = from as u32 | (to as u32) << 6 | flags_of(pos, ty, from, to) << 12;
            n += 1;
        }
    }
    n
}

/// The legal move of the man on `from` to `to` (a castle goes to its rook's square), as
/// generate_legal_moves writes it, or None: only that man's moves are looked at. (findLegalMove)
pub fn find_legal_move(pos: &Position, from: usize, to: usize) -> Option<u32> {
    if from > 63 || to > 63 || pos.bb[pos.side as usize] & bit(from) == 0 { return None; }
    if legal_targets(pos, from, &compute_context(pos)) & bit(to) == 0 { return None; }
    Some(from as u32 | (to as u32) << 6 | flags_of(pos, pos.board[from] & 7, from, to) << 12)
}

/// The pawns of the side to move with no move even before pins and checks are considered: the
/// square ahead taken, nothing to capture, no en passant square. Their legal targets are empty, so a
/// loop over the pieces may skip them and still visit the others in the same order.
#[inline(always)]
pub(crate) fn stuck_pawns(pos: &Position) -> u64 {
    if pos.ep != NO_SQUARE { return 0; }
    let (us, b) = (pos.side, &pos.bb);
    let (empty, enemies) = (!pos.occupied(), b[(us ^ WHITE) as usize]);
    let free = if us == WHITE { (empty >> 8) | sideways(enemies >> 8) } else { (empty << 8) | sideways(enemies << 8) };
    b[(us | PAWN) as usize] & !free
}

/// Does the side to move have any legal move? (hasLegalMove)
pub(crate) fn has_legal_move(pos: &Position, ctx: &mut Ctx) -> bool {
    *ctx = compute_context(pos);
    if ctx.checks == 0 {
        // Out of check, a piece that is not pinned may make any of its moves: look for one among the
        // pieces that need no attack map (a pawn's push, a knight's step, a slider's ray) before the
        // king, whose moves need the enemy's attacks. The answer is the same yes or no.
        let t = tables();
        let (us, b, occ) = (pos.side, &pos.bb, pos.occupied());
        let (own, free) = (b[us as usize], !ctx.pin);
        let pawns = b[(us | PAWN) as usize] & free;
        if (if us == WHITE { pawns << 8 } else { pawns >> 8 }) & !occ != 0 { return true; }
        let mut n = b[(us | KNIGHT) as usize] & free;
        while n != 0 { let sq = lsb(n); n &= n - 1; if t.knight[sq] & !own != 0 { return true; } }
        let mut d = (b[(us | BISHOP) as usize] | b[(us | QUEEN) as usize]) & free;
        while d != 0 { let sq = lsb(d); d &= d - 1; if t.bishop_attacks(sq, occ) & !own != 0 { return true; } }
        let mut r = (b[(us | ROOK) as usize] | b[(us | QUEEN) as usize]) & free;
        while r != 0 { let sq = lsb(r); r &= r - 1; if t.rook_attacks(sq, occ) & !own != 0 { return true; } }
    }
    if legal_targets(pos, ctx.king, ctx) != 0 { return true; }
    if ctx.checks == 2 && pos.ep == NO_SQUARE { return false; }
    let mut own = pos.bb[pos.side as usize] & !stuck_pawns(pos);
    while own != 0 {
        let from = lsb(own); own &= own - 1;
        if from == ctx.king { continue; }
        if legal_targets(pos, from, ctx) != 0 { return true; }
    }
    false
}

// ─── 7. Making and unmaking moves ────────────────────────────────────────────────────────

/// Plays a generated move in place and keeps what is needed to take it back on the position's
/// undo stack. (doMove)
pub fn do_move(pos: &mut Position, mv: u32, promotion: u8) { let u = make(pos, mv, promotion); pos.undo.push(u); }

/// Takes back the last move made with do_move. (undoMove)
pub fn undo_move(pos: &mut Position) { let u = pos.undo.pop().expect("undo_move: no move to take back"); unmake(pos, &u); }

/// Plays a generated move in place and returns what is needed to take it back: the search keeps
/// that record in its own stack frame, with no undo stack to push to.
#[inline(always)]
pub(crate) fn make(pos: &mut Position, mv: u32, promotion: u8) -> Undo {
    let (from, to, flags) = ((mv & 63) as usize, ((mv >> 6) & 63) as usize, mv >> 12);
    let (us, them) = (pos.side, pos.side ^ WHITE);
    let piece = pos.board[from];
    let mut u = Undo { mv, piece, captured: 0, castling: pos.castling, ep: pos.ep, halfmove: pos.halfmove };
    let (f, t) = (bit(from), bit(to));
    if flags & FLAG_CASTLE != 0 {
        let rook = pos.board[to];
        let rank = from & 56;
        let king_to = rank | if to > from { 6 } else { 2 };
        let rook_to = rank | if to > from { 5 } else { 3 };
        pos.bb[piece as usize] ^= f ^ bit(king_to);
        pos.bb[rook as usize] ^= t ^ bit(rook_to);
        pos.bb[us as usize] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        pos.board[from] = 0; pos.board[to] = 0; pos.board[king_to] = piece; pos.board[rook_to] = rook;
        pos.halfmove += 1;
    } else {
        let captured = pos.board[to];
        if captured != 0 {
            pos.bb[captured as usize] ^= t; pos.bb[them as usize] ^= t;
        } else if flags & FLAG_EP != 0 {
            let sq = to ^ 8;
            let pawn = pos.board[sq];
            pos.bb[pawn as usize] ^= bit(sq); pos.bb[them as usize] ^= bit(sq);
            pos.board[sq] = 0;
        }
        let moved = if flags & FLAG_PROMO != 0 { us | promotion } else { piece };
        pos.bb[piece as usize] ^= f;
        pos.bb[moved as usize] ^= t;
        pos.bb[us as usize] ^= f | t;
        pos.board[from] = 0; pos.board[to] = moved;
        pos.halfmove = if captured != 0 || piece & 7 == PAWN { 0 } else { pos.halfmove + 1 };
        u.captured = captured;
    }
    pos.castling &= !(pos.rights_at[from] | pos.rights_at[to]);
    pos.side = them;
    pos.ep = NO_SQUARE;
    if flags & FLAG_DOUBLE != 0 {
        let passed = (from + to) >> 1;
        if can_capture_en_passant(pos, passed) { pos.ep = passed as i32; }
    }
    u
}

/// Takes back a move made with make, from its record.
#[inline(always)]
pub(crate) fn unmake(pos: &mut Position, u: &Undo) {
    let (from, to, flags) = ((u.mv & 63) as usize, ((u.mv >> 6) & 63) as usize, u.mv >> 12);
    let them = pos.side;
    let us = them ^ WHITE;
    let (f, t) = (bit(from), bit(to));
    let piece = u.piece;
    if flags & FLAG_CASTLE != 0 {
        let rook = us | ROOK;
        let rank = from & 56;
        let king_to = rank | if to > from { 6 } else { 2 };
        let rook_to = rank | if to > from { 5 } else { 3 };
        pos.bb[piece as usize] ^= f ^ bit(king_to);
        pos.bb[rook as usize] ^= t ^ bit(rook_to);
        pos.bb[us as usize] ^= f ^ t ^ bit(king_to) ^ bit(rook_to);
        pos.board[king_to] = 0; pos.board[rook_to] = 0; pos.board[from] = piece; pos.board[to] = rook;
    } else {
        let moved = pos.board[to];
        pos.bb[moved as usize] ^= t;
        pos.bb[piece as usize] ^= f;
        pos.bb[us as usize] ^= f | t;
        pos.board[from] = piece; pos.board[to] = u.captured;
        if u.captured != 0 {
            pos.bb[u.captured as usize] ^= t; pos.bb[them as usize] ^= t;
        } else if flags & FLAG_EP != 0 {
            let sq = to ^ 8;
            let pawn = them | PAWN;
            pos.bb[pawn as usize] ^= bit(sq); pos.bb[them as usize] ^= bit(sq);
            pos.board[sq] = pawn;
        }
    }
    pos.side = us;
    pos.castling = u.castling;
    pos.ep = u.ep;
    pos.halfmove = u.halfmove;
}

/// How many legal moves there are, each promotion counted: the pawns that are not pinned all at once,
/// the other pieces' targets counted, no move written down. (countLegalMoves)
fn count_legal_moves(pos: &Position) -> u64 {
    let ctx = compute_context(pos);
    let (us, b, last) = (pos.side, &pos.bb, RANK_1 | RANK_8);
    let (mut own, mut n) = (b[us as usize], 0);
    if pos.ep == NO_SQUARE {
        let pawns = b[(us | PAWN) as usize] & !ctx.pin;
        let (empty, enemies, white) = (!pos.occupied(), b[(us ^ WHITE) as usize], us == WHITE);
        let ahead = |w: u64| if white { w << 8 } else { w >> 8 };
        let (up, third) = (ahead(pawns), if white { RANK_1 << 16 } else { RANK_1 << 40 });
        let one = up & empty;
        let two = ahead(one & third) & empty & ctx.ev;
        let (west, east) = ((up >> 1) & !FILE_H & enemies & ctx.ev, (up << 1) & !FILE_A & enemies & ctx.ev);
        let step = one & ctx.ev;
        n = step.count_ones() + two.count_ones() + west.count_ones() + east.count_ones();
        if (step | west | east) & last != 0 { n += 3 * ((step & last).count_ones() + (west & last).count_ones() + (east & last).count_ones()); }
        own &= !pawns;
    }
    while own != 0 {
        let from = lsb(own); own &= own - 1;
        let targets = legal_targets(pos, from, &ctx);
        n += targets.count_ones();
        if pos.board[from] & 7 == PAWN { n += 3 * (targets & last).count_ones(); }
    }
    n as u64
}

/// Number of leaf positions after `depth` plies, promotions counted separately.
pub fn perft(pos: &Position, depth: u32) -> u64 {
    fn walk(p: &mut Position, left: u32) -> u64 {
        if left == 1 { return count_legal_moves(p); }
        let mut moves = [0u32; MOVE_STRIDE];
        let n = generate_legal_moves(p, &mut moves);
        let mut nodes = 0;
        for &m in &moves[..n] {
            let choices = if (m >> 12) & FLAG_PROMO != 0 { 4 } else { 1 };
            for &promo in PROMOTION_ORDER.iter().take(choices) {
                let u = make(p, m, promo);
                nodes += walk(p, left - 1);
                unmake(p, &u);
            }
        }
        nodes
    }
    if depth == 0 { return 1; }
    let mut p = pos.clone();
    walk(&mut p, depth)
}

// ─── 8. Position identity ────────────────────────────────────────────────────────────────

/// The exact code of a position: three bit planes of the piece types, the white pieces, and one
/// word for side, castling and en passant. Equal codes mean equal positions. (writeKey)
#[derive(Clone, Copy, PartialEq, Eq, Default, Debug)]
pub struct Key(pub(crate) [u64; 5]);

/// The code of a position (a game's history under a repetition rule is a list of them).
pub fn position_key(pos: &Position) -> Key { write_key(pos) }
/// A code from its five words (as mateless.js's writeKey writes them, each pair of 32-bit words
/// joined low first): the piece planes, the white pieces, side, castling and en passant.
pub fn key_from_words(w: [u64; 5]) -> Key { Key(w) }

#[inline(always)]
pub(crate) fn write_key(pos: &Position) -> Key {
    let b = &pos.bb;
    Key([
        b[1] | b[9] | b[3] | b[11] | b[5] | b[13],
        b[2] | b[10] | b[3] | b[11] | b[6] | b[14],
        b[4] | b[12] | b[5] | b[13] | b[6] | b[14],
        b[8],
        (((pos.ep + 1) as u64) << 5) | if pos.side == WHITE { 16 } else { 0 } | pos.castling as u64,
    ])
}

/// A 64-bit hash of a code, one multiply; the table takes its top bits. Only for spreading codes
/// over the table: a match is always confirmed on the full code.
#[inline(always)]
pub(crate) fn hash_key(k: &Key) -> u64 {
    (k.0[0] ^ k.0[1].rotate_left(16) ^ k.0[2].rotate_left(32) ^ k.0[3].rotate_left(48) ^ k.0[4]).wrapping_mul(0x9E37_79B9_7F4A_7C15)
}


// ─── 12. FEN ─────────────────────────────────────────────────────────────────────────────

/// What read_fen put right instead of refusing (FenRead::fixed): a castling right the board does
/// not allow, an en passant square no two-square advance left, a move number below what the
/// halfmove clock needs; and from_fen (fen.rs), strict, a halfmove clock above 0 where only a
/// capture or a pawn move can have given the checks.
pub const FIXED_CASTLING: u8 = 1;
pub const FIXED_EN_PASSANT: u8 = 2;
pub const FIXED_FULLMOVE: u8 = 4;
pub const FIXED_HALFMOVE: u8 = 8;

/// A FEN as read_fen reads it: the position, whether the halfmove clock was given, the move number
/// (put right) and as written (1 if absent), what was put right (FIXED_*), and the en passant square that remains (NO_SQUARE:
/// none; the position keeps it as its en passant square only when a legal capture exists).
pub struct FenRead { pub pos: Position, pub halfmove_given: bool, pub fullmove: u64, pub fullmove_read: u64, pub fixed: u8, pub ep_declared: i32 }

/// Reads a FEN as it is written, as readFen in mateless.js: the first step of from_fen (fen.rs),
/// which then refuses a position no game can reach. Errors: "syntax", "kings" (not one king a
/// side), "pawnrank" (a pawn on the first or last rank). Castling as KQkq (X-FEN) or Shredder
/// file letters, each right read against the board; a right the board does not allow, or one off
/// the files of the skeleton the others set, is dropped. The en passant square is kept only behind
/// a pawn of the side not to move that has just advanced two squares, with a halfmove clock of 0.
pub fn read_fen(fen: &str) -> Result<FenRead, &'static str> {
    let fields = fields_of(fen);
    if fields[1].is_empty() { return Err("syntax"); }
    let mut pos = Position::empty(rights_from_skeleton(&STANDARD_SKELETON));
    let (mut rank, mut file) = (7usize, 0usize);
    for &c in fields[0] {
        let man = FEN_MEN[c as usize];
        if man == FEN_NONE { return Err("syntax"); }
        if man == FEN_SLASH {
            if file != 8 || rank == 0 { return Err("syntax"); }
            rank -= 1; file = 0;
        } else if man >= FEN_EMPTY {
            file += (man - FEN_EMPTY) as usize;
        } else {
            if file > 7 { return Err("syntax"); }
            pos.put(8 * rank + file, man);
            file += 1;
        }
    }
    if file != 8 || rank != 0 { return Err("syntax"); }
    pos.side = match fields[1] { b"w" => WHITE, b"b" => BLACK, _ => return Err("syntax") };
    let castling_field = if fields[2] == b"-" { b"" } else { fields[2] };
    if !castling_field.iter().all(|&c| matches!(c | 32, b'a'..=b'h' | b'k' | b'q')) { return Err("syntax"); }
    let ep_field = match *fields[3] {
        [] | [b'-'] => NO_SQUARE,
        [f @ b'a'..=b'h', r @ b'1'..=b'8'] => (8 * (r - b'1') + (f - b'a')) as i32,
        _ => return Err("syntax"),
    };
    let (halfmove, fullmove) = (number(fields[4])?, number(fields[5])?);
    if pos.bb[(WHITE | KING) as usize].count_ones() != 1 || pos.bb[(BLACK | KING) as usize].count_ones() != 1 { return Err("kings"); }
    if (pos.bb[(WHITE | PAWN) as usize] | pos.bb[(BLACK | PAWN) as usize]) & 0xff00_0000_0000_00ff != 0 { return Err("pawnrank"); }
    let mut fixed = 0u8;
    if !castling_field.is_empty() {
        // The files of the skeleton that the rights so far set (8: none yet): the king's, and the rooks' by wing.
        let (mut king_file, mut rook_files) = (8, [8, 8]);
        for &c in castling_field {
            let (letter, white) = (c | 32, c & 32 == 0);
            let (us, base) = if white { (WHITE, 0) } else { (BLACK, 56) };
            let king = pos.king_square(us) ^ base;
            let rooks = if king < 8 { (pos.bb[(us | ROOK) as usize] >> base) as u8 as u32 } else { 0 };
            let theirs = match letter {
                b'k' => rooks & (!1u32 << king),
                b'q' => rooks & ((1u32 << king) - 1),
                _ => rooks & (1u32 << (letter - b'a')),
            };
            if theirs == 0 { fixed |= FIXED_CASTLING; continue; }              // its king or its rook is not there
            let rook = if letter == b'q' { theirs.trailing_zeros() } else { 31 - theirs.leading_zeros() } as usize;
            let wing = (rook < king) as usize;
            if (king_file != 8 && king_file != king) || (rook_files[wing] != 8 && rook_files[wing] != rook) { fixed |= FIXED_CASTLING; continue; }
            king_file = king;
            rook_files[wing] = rook;
            pos.castling |= (1 << wing) << if white { 0 } else { 2 };
        }
        if pos.castling != 0 {
            let mut skeleton = [0u8; 8];
            skeleton[king_file] = 3;
            for wing in 0..2 { if rook_files[wing] != 8 { skeleton[rook_files[wing]] = 1 << wing; } }
            pos.rights_at = rights_from_skeleton(&skeleton);
        }
    }
    pos.halfmove = halfmove.unwrap_or(0).min(MAX_CLOCK as u64) as u32;
    let mut ep_declared = NO_SQUARE;
    if ep_field != NO_SQUARE {
        let (rank, dir) = if pos.side == WHITE { (5, 8) } else { (2, -8) };
        if ep_field >> 3 == rank && pos.halfmove == 0 && pos.board[ep_field as usize] == 0 && pos.board[(ep_field + dir) as usize] == 0
            && pos.board[(ep_field - dir) as usize] == ((pos.side ^ WHITE) | PAWN) {
            ep_declared = ep_field;
            if can_capture_en_passant(&pos, ep_field as usize) { pos.ep = ep_field; }
        } else { fixed |= FIXED_EN_PASSANT; }
    }
    let fullmove_read = fullmove.unwrap_or(1).min(MAX_FULLMOVE);
    let least = 1 + (pos.halfmove as u64 + (pos.side == WHITE) as u64) / 2;
    if fullmove_read < least && fullmove.is_some() { fixed |= FIXED_FULLMOVE; }
    Ok(FenRead { pos, halfmove_given: halfmove.is_some(), fullmove: fullmove_read.max(least), fullmove_read, fixed, ep_declared })
}

/// The first six fields of a FEN, split at white space; an empty one is missing.
fn fields_of(fen: &str) -> [&[u8]; 6] {
    let mut fields: [&[u8]; 6] = [b""; 6];
    if !fen.is_ascii() {   // it may hold any of Unicode's spaces
        for (field, text) in fields.iter_mut().zip(fen.split_whitespace()) { *field = text.as_bytes(); }
        return fields;
    }
    let (text, space) = (fen.as_bytes(), |c: u8| c == b' ' || (9..=13).contains(&c));
    let mut i = 0;
    for field in &mut fields {
        while i < text.len() && space(text[i]) { i += 1; }
        let start = i;
        while i < text.len() && !space(text[i]) { i += 1; }
        *field = &text[start..i];
    }
    fields
}

/// A counter of a FEN: None when it is missing or "-"; the largest number there is for a larger one.
fn number(field: &[u8]) -> Result<Option<u64>, &'static str> {
    if field.is_empty() || field == b"-" { return Ok(None); }
    let mut n = 0u64;
    for &c in field {
        if !c.is_ascii_digit() { return Err("syntax"); }
        n = n.saturating_mul(10).saturating_add((c - b'0') as u64);
    }
    Ok(Some(n))
}

/// The halfmove clock stops here when a FEN gives a larger one: no rule asks for more, and it can still count on.
const MAX_CLOCK: u32 = 1_000_000_000;
/// And the move number here: the last whole number JavaScript counts to.
const MAX_FULLMOVE: u64 = (1 << 53) - 1;

const FEN_NONE: u8 = 255;
const FEN_SLASH: u8 = 254;
const FEN_EMPTY: u8 = 16;
/// What each character of a FEN's board stands for: a man, FEN_EMPTY and the number of empty squares, FEN_SLASH or FEN_NONE.
static FEN_MEN: [u8; 256] = {
    let mut t = [FEN_NONE; 256];
    let (letters, kinds) = (*b"pnbrqk", [PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING]);
    let mut i = 0;
    while i < 6 {
        t[letters[i] as usize] = BLACK | kinds[i];
        t[letters[i] as usize - 32] = WHITE | kinds[i];
        i += 1;
    }
    i = 1;
    while i < 9 { t[b'0' as usize + i] = FEN_EMPTY + i as u8; i += 1; }
    t[b'/' as usize] = FEN_SLASH;
    t
};

/// The board field of a FEN (for messages and tests).
pub fn placement(pos: &Position) -> String {
    let mut s = String::new();
    for rank in (0..8).rev() {
        let mut empty = 0;
        for file in 0..8 {
            let p = pos.board[8 * rank + file];
            if p == 0 { empty += 1; continue; }
            if empty > 0 { s.push((b'0' + empty) as char); empty = 0; }
            s.push(PIECE_LETTERS[p as usize] as char);
        }
        if empty > 0 { s.push((b'0' + empty) as char); }
        if rank > 0 { s.push('/'); }
    }
    s
}

/// The castling field: KQkq for the standard skeleton, Shredder file letters otherwise (castlingField).
pub fn castling_field(pos: &Position) -> String {
    let c = pos.castling;
    let mut s = String::new();
    if pos.rights_at[..8] == STANDARD_SKELETON {
        for (bit, ch) in [(1, 'K'), (2, 'Q'), (4, 'k'), (8, 'q')] { if c & bit != 0 { s.push(ch); } }
    } else {
        let file = |d: u8| pos.rights_at[..8].iter().position(|&x| x == d).map_or('-', |f| (b'A' + f as u8) as char);
        let (king_rook, queen_rook) = (file(1), file(2));
        if c & 1 != 0 { s.push(king_rook); }
        if c & 2 != 0 { s.push(queen_rook); }
        if c & 4 != 0 { s.push(king_rook.to_ascii_lowercase()); }
        if c & 8 != 0 { s.push(queen_rook.to_ascii_lowercase()); }
    }
    if s.is_empty() { s.push('-'); }
    s
}

/// The FEN of a position with the given move number (toFen in mateless.js).
pub fn to_fen(pos: &Position, fullmove: u64) -> String {
    let ep = if pos.ep == NO_SQUARE { "-".to_string() }
             else { format!("{}{}", (b'a' + (pos.ep & 7) as u8) as char, (pos.ep >> 3) + 1) };
    format!("{} {} {} {} {} {}", placement(pos), if pos.side == WHITE { 'w' } else { 'b' }, castling_field(pos), ep, pos.halfmove, fullmove)
}
