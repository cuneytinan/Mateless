# frozen_string_literal: false

# Mateless's arbiter, full version: can this side still be mated? On the standard library only; see ../README.md.
# Bitboards, moves made and taken back in place; an attack along lines is looked up by the men on them, in a hash filled
# as it is needed. A set of squares is an Integer, bit 0 = a1.
module Mateless
  # ==== 1. Pieces, colours, squares ====

  # A square is 0..63: a1 = 0, b1 = 1, ..., h8 = 63. A man is its colour | its kind; 0 is an empty square.
  BLACK = 0
  WHITE = 8
  PAWN = 1
  KING = 2
  QUEEN = 3
  KNIGHT = 4
  ROOK = 5
  BISHOP = 6
  NO_SQUARE = -1
  MAX_MOVES = 256

  # A move: from | to << 6 | flags << 12. Castling is the king's move onto its own rook.
  FLAG_CASTLE = 1
  FLAG_EN_PASSANT = 2
  FLAG_DOUBLE = 4
  FLAG_PROMOTION = 8
  PROMOTIONS = [QUEEN, ROOK, BISHOP, KNIGHT].freeze

  # ==== 2. Bitboards ====

  ALL = 0xFFFFFFFFFFFFFFFF
  FILE_A = 0x0101010101010101
  FILE_H = 0x8080808080808080
  FILE_AB = 0x0303030303030303
  FILE_GH = 0xC0C0C0C0C0C0C0C0
  RANK_1 = 255
  RANK_3 = 0x0000000000FF0000
  RANK_6 = 0x0000FF0000000000
  RANK_8 = 0xFF00000000000000
  DARK_SQUARES = 0xAA55AA55AA55AA55   # a1 is dark

  # Every square of the set and its eight neighbours.
  def self.zone(w)
    v = (w | (w << 8) | (w >> 8)) & ALL
    return v | ((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)
  end

  # The tables, filled once by build_tables.

  # Magic numbers, found once by random search; building the tables checks every one of them.

  # The squares from sq on in one direction, up to and with the first one of occ.

  # The attack sets of a rook or a bishop on sq for every occupancy of its mask, from slider_from[at] on.

  def self.lsb(w)
    (w & -w).bit_length - 1
  end

  def self.count(w)
    n = 0
    while w != 0
      w &= w - 1
      n += 1
    end
    n
  end

  # The squares a rook or bishop on sq attacks, the board occupied as occ.
  def self.rays(sq, steps, occ)
    w = 0
    steps.each do |df, dr|
      f = (sq & 7) + df
      r = (sq >> 3) + dr
      while f >= 0 && f < 8 && r >= 0 && r < 8
        w |= 1 << (8 * r + f)
        break if occ[8 * r + f] == 1

        f += df
        r += dr
      end
    end
    w
  end

  # The squares a man on sq hops to by these steps.
  def self.hops(sq, steps)
    w = 0
    steps.each do |df, dr|
      f = (sq & 7) + df
      r = (sq >> 3) + dr
      w |= 1 << (8 * r + f) if f >= 0 && f < 8 && r >= 0 && r < 8
    end
    w
  end

  # The squares on a slider's lines whose men can stop it: all but the last of each.
  def self.inner(sq, steps)
    steps.sum { |step| rays(sq, [step], 0) & ~(0..63).sum { |s| hops(s, [step]).zero? ? 1 << s : 0 } }
  end

  ROOK_STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1]].freeze
  BISHOP_STEPS = [[1, 1], [1, -1], [-1, 1], [-1, -1]].freeze
  KNIGHT_STEPS = [[1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2]].freeze
  KNIGHT_FROM = Array.new(64) { |sq| hops(sq, KNIGHT_STEPS) }.freeze
  KING_FROM = Array.new(64) { |sq| hops(sq, ROOK_STEPS + BISHOP_STEPS) }.freeze
  WHITE_PAWN_FROM = Array.new(64) { |sq| hops(sq, [[1, 1], [-1, 1]]) }.freeze
  BLACK_PAWN_FROM = Array.new(64) { |sq| hops(sq, [[1, -1], [-1, -1]]) }.freeze
  # a slider's attacks from each square, by the men that stand on its lines
  ROOK_FROM = Array.new(64) { |sq| Hash.new { |h, occ| h[occ] = rays(sq, ROOK_STEPS, occ) } }.freeze
  BISHOP_FROM = Array.new(64) { |sq| Hash.new { |h, occ| h[occ] = rays(sq, BISHOP_STEPS, occ) } }.freeze
  ROOK_MASK = Array.new(64) { |sq| inner(sq, ROOK_STEPS) }.freeze
  BISHOP_MASK = Array.new(64) { |sq| inner(sq, BISHOP_STEPS) }.freeze
  ROOK_OPEN = Array.new(64) { |sq| rays(sq, ROOK_STEPS, 0) }.freeze
  BISHOP_OPEN = Array.new(64) { |sq| rays(sq, BISHOP_STEPS, 0) }.freeze
  BETWEEN = Array.new(4096, 0) # [a << 6 | b]: the squares strictly between a and b on one line
  LINE_OF = Array.new(4096, 0) # the whole line through a and b
  64.times do |a|
    [ROOK_STEPS[0, 2], ROOK_STEPS[2, 2], BISHOP_STEPS.values_at(0, 3), BISHOP_STEPS.values_at(1, 2)].each do |steps|
      line = rays(a, steps, 0)
      64.times do |b|
        next if line[b].zero?

        LINE_OF[a << 6 | b] = line | 1 << a
        BETWEEN[a << 6 | b] = rays(a, steps, 1 << b) & rays(b, steps, 1 << a)
      end
    end
  end
  BITS_IN = Array.new(512) { |i| count(i) }.freeze

  # A set of positions, each with a small tag.
  class PositionSet < Hash
  end

  def self.set_start(_set); end

  def self.set_clear(s)
    s.clear
  end

  def self.set_has(s, k, at)
    s.key?(k[at])
  end

  # The tag of the position, or -1 when it is not in the set; then it is added with `tag`.
  def self.set_put(s, k, at, tag)
    before = s[k[at]]
    return before if before

    s[k[at]] = tag
    -1
  end

  def self.set_tag(s, k, at, tag)
    s[k[at]] = tag
  end

  # What follows the board in a position's code: the side to move, the castling rights, en passant.
  TAILS = Array.new(65 * 32) { |i| [i].pack('n') }.freeze

  # The exact code of a position: equal codes are equal positions.
  def self.write_code(p, out, at)
    out[at] = p.board + TAILS[(p.en_passant + 1) << 5 | p.side << 1 | p.castling]
  end

  def self.same_code(k, i, j)
    k[i] == k[j]
  end

  # ==== 3. The position ====

  class Position
    attr_accessor :bb, :side, :en_passant, :halfmove, :castling, :board, :rights_at, :castling_rook

    def initialize
      @bb = Array.new(16, 0)   # the men of each colour | kind; bb[WHITE] and bb[BLACK]: all of a colour
      @side = 0   # the side to move
      @en_passant = 0   # the en passant square, only while a legal capture onto it exists
      @halfmove = 0   # plies since the last capture or pawn move
      @castling = 0   # rights: 1 White's king side, 2 its queen side, 4 and 8 Black's
      @board = "\0".b * 64   # the man on each square
      @rights_at = Array.new(64, 0)   # the rights lost when a man leaves or lands on a square
      @castling_rook = Array.new(4, 0)   # the square of each right's rook
    end
  end

  def self.copy_position(to, from)
    to.side = from.side
    to.en_passant = from.en_passant
    to.halfmove = from.halfmove
    to.castling = from.castling
    0.upto(15) do |i|
      to.bb[i] = from.bb[i]
    end
    0.upto(63) do |i|
      to.board.setbyte(i, from.board.getbyte(i))
    end
    0.upto(63) do |i|
      to.rights_at[i] = from.rights_at[i]
    end
    0.upto(3) do |i|
      to.castling_rook[i] = from.castling_rook[i]
    end
  end

  # ==== 4. Attacks ====

  # Does colour `by` attack sq, with the board occupied as occ?
  def self.attacked_by(p, sq, by, occ)
    pawn = by == WHITE ? BLACK_PAWN_FROM[sq] : WHITE_PAWN_FROM[sq]
    if (pawn & p.bb[by | PAWN]) != 0
      return true
    end
    if (KNIGHT_FROM[sq] & p.bb[by | KNIGHT]) != 0
      return true
    end
    if (KING_FROM[sq] & p.bb[by | KING]) != 0
      return true
    end
    queens = p.bb[by | QUEEN]
    rooks = p.bb[by | ROOK] | queens
    bishops = p.bb[by | BISHOP] | queens
    if (ROOK_OPEN[sq] & rooks) != 0 && (ROOK_FROM[sq][occ & ROOK_MASK[sq]] & rooks) != 0
      return true
    end
    return (BISHOP_OPEN[sq] & bishops) != 0 && (BISHOP_FROM[sq][occ & BISHOP_MASK[sq]] & bishops) != 0
  end

  # Is the side to move in check?
  def self.in_check(p)
    return attacked_by(p, lsb(p.bb[p.side | KING]), p.side ^ WHITE, p.bb[WHITE] | p.bb[BLACK])
  end

  # Every square colour `by` attacks, or defends, with the board occupied as occ.
  def self.attacks_of(bb, by, occ)
    a = (by == WHITE ? (((t2 = (bb[by | PAWN] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = bb[by | PAWN] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) | KING_FROM[lsb(bb[by | KING])]
    n = bb[by | KNIGHT]
    if n != 0
      one = ((n << 1) & 0xFEFEFEFEFEFEFEFE) | ((n >> 1) & 0x7F7F7F7F7F7F7F7F)
      two = ((n << 2) & 0xFCFCFCFCFCFCFCFC) | ((n >> 2) & 0x3F3F3F3F3F3F3F3F)
      a |= ((one << 16) | (one >> 16) | (two << 8) | (two >> 8)) & ALL
    end
    r = bb[by | ROOK] | bb[by | QUEEN]
    while r != 0
      a |= ROOK_FROM[(((r & -r).bit_length) - 1)][occ & ROOK_MASK[(((r & -r).bit_length) - 1)]]
      r &= r - 1
    end
    b = bb[by | BISHOP] | bb[by | QUEEN]
    while b != 0
      a |= BISHOP_FROM[(((b & -b).bit_length) - 1)][occ & BISHOP_MASK[(((b & -b).bit_length) - 1)]]
      b &= b - 1
    end
    return a
  end

  # Is the en passant capture from -> to legal for the side to move? (The two pawns leave one rank at once.)
  def self.en_passant_legal(p, from, to)
    us = p.side
    them = us ^ WHITE
    king = lsb(p.bb[us | KING])
    captured = (1 << (to ^ 8)) & ALL
    occ = (((p.bb[WHITE] | p.bb[BLACK]) & ~((1 << from) & ALL) & ~captured) | (1 << to)) & ALL
    pawn = us == WHITE ? WHITE_PAWN_FROM[king] : BLACK_PAWN_FROM[king]
    if (pawn & p.bb[them | PAWN] & ~captured) != 0
      return false
    end
    if (KNIGHT_FROM[king] & p.bb[them | KNIGHT]) != 0
      return false
    end
    queens = p.bb[them | QUEEN]
    if (ROOK_FROM[king][occ & ROOK_MASK[king]] & (p.bb[them | ROOK] | queens)) != 0
      return false
    end
    return (BISHOP_FROM[king][occ & BISHOP_MASK[king]] & (p.bb[them | BISHOP] | queens)) == 0
  end

  # Can a pawn of the side to move legally capture onto sq en passant?
  def self.can_capture_en_passant(p, sq)
    w = (p.side == WHITE ? BLACK_PAWN_FROM[sq] : WHITE_PAWN_FROM[sq]) & p.bb[p.side | PAWN]
    while w != 0
      if en_passant_legal(p, (((w & -w).bit_length) - 1), sq)
        return true
      end
      w &= w - 1
    end
    return false
  end

  # ==== 5. Legal moves ====

  # What the moves of a position have in common: the king to move, how many men check it (2: two or
  # more), the squares that answer a check (all of them when there is none), and the pinned men.
  class Context
    attr_accessor :king, :checks, :evade, :pinned

    def initialize
      @king = 0
      @checks = 0
      @evade = 0
      @pinned = 0
    end
  end

  def self.look(p, c)
    us = p.side
    them = us ^ WHITE
    king = lsb(p.bb[us | KING])
    occ = p.bb[WHITE] | p.bb[BLACK]
    queens = p.bb[them | QUEEN]
    rooks = p.bb[them | ROOK] | queens
    bishops = p.bb[them | BISHOP] | queens
    pawn = us == WHITE ? WHITE_PAWN_FROM[king] : BLACK_PAWN_FROM[king]
    check = (KNIGHT_FROM[king] & p.bb[them | KNIGHT]) | (pawn & p.bb[them | PAWN])
    pinned = 0
    snipers = (ROOK_OPEN[king] & rooks) | (BISHOP_OPEN[king] & bishops)
    while snipers != 0   # sliders on a line with the king: a check, or a pin when one man stands between
      s = (((snipers & -snipers).bit_length) - 1)
      on_line = BETWEEN[(king << 6) | s] & occ
      snipers &= snipers - 1
      if on_line == 0
        check |= (1 << s) & ALL
      elsif !((on_line & (on_line - 1)) != 0)
        pinned |= on_line & p.bb[us]
      end
    end
    c.king = king
    c.pinned = pinned
    c.checks = check == 0 ? 0 : (check & (check - 1)) != 0 ? 2 : 1
    c.evade = check == 0 ? ALL : (check & (check - 1)) != 0 ? 0 : BETWEEN[(king << 6) | (((check & -check).bit_length) - 1)] | check
  end

  # Is the way free for the king on `king` to castle with its rook on `rook`?
  def self.castling_open(occ, king, rook)
    rank = king & 56
    king_to = rank | (rook > king ? 6 : 2)
    rook_to = rank | (rook > king ? 5 : 3)
    way = (BETWEEN[(king << 6) | king_to] | BETWEEN[(rook << 6) | rook_to] | (1 << king_to) | (1 << rook_to)) & ALL
    return (way & occ & ~((1 << king) & ALL) & ~((1 << rook) & ALL)) == 0
  end

  # And safe? attacks: what the other side attacks, the king off the board; it gives no check.
  def self.castling_safe(p, king, rook, attacks)
    them = p.side ^ WHITE
    rank = king & 56
    king_to = rank | (rook > king ? 6 : 2)
    rook_to = rank | (rook > king ? 5 : 3)
    if ((BETWEEN[(king << 6) | king_to] | (1 << king_to)) & attacks) != 0
      return false
    end
    # the rook may have stood in a rook's way
    after = (((p.bb[WHITE] | p.bb[BLACK]) & ~((1 << king) & ALL) & ~((1 << rook) & ALL)) | (1 << king_to) | (1 << rook_to)) & ALL
    return (ROOK_FROM[king_to][after & ROOK_MASK[king_to]] & (p.bb[them | ROOK] | p.bb[them | QUEEN])) == 0
  end

  # The legal targets of the king of the side to move: its steps and its castlings.
  def self.king_targets(p, c)
    us = p.side
    king = c.king
    occ = p.bb[WHITE] | p.bb[BLACK]
    targets = KING_FROM[king] & ~p.bb[us]
    castles = 0
    if p.castling != 0 && c.checks == 0
      first = us == WHITE ? 0 : 2
      first.upto(first + 2 - 1) do |i|
        if ((p.castling >> i) & 1) != 0 && castling_open(occ, king, p.castling_rook[i])
          castles |= (1 << p.castling_rook[i]) & ALL
        end
      end
    end
    if (targets | castles) == 0
      return 0
    end
    attacks = attacks_of(p.bb, us ^ WHITE, occ & ~((1 << king) & ALL))
    targets &= ~attacks
    while castles != 0
      rook = (((castles & -castles).bit_length) - 1)
      castles &= castles - 1
      if castling_safe(p, king, rook, attacks)
        targets |= (1 << rook) & ALL
      end
    end
    return targets
  end

  # The legal targets of the man on from, a man of the side to move.
  def self.targets_of(p, from, c)
    kind = p.board.getbyte(from) & 7
    us = p.side
    if kind == KING
      return king_targets(p, c)
    end
    allowed = c.evade
    if (c.pinned & (1 << from)) != 0
      allowed &= LINE_OF[(c.king << 6) | from]
    end
    if kind == PAWN
      white = us == WHITE
      empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
      one = (white ? ((1 << from) << 8) & ALL : ((1 << from) & ALL) >> 8) & empty
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & empty
      hits = white ? WHITE_PAWN_FROM[from] : BLACK_PAWN_FROM[from]
      targets = (one | two | (hits & p.bb[us ^ WHITE])) & allowed
      if p.en_passant != NO_SQUARE && (hits & (1 << p.en_passant)) != 0 && en_passant_legal(p, from, p.en_passant)
        targets |= (1 << p.en_passant) & ALL
      end
      return targets
    end
    allowed &= ~p.bb[us]
    if kind == KNIGHT
      return KNIGHT_FROM[from] & allowed
    end
    if kind == BISHOP
      return BISHOP_FROM[from][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[from]] & allowed
    end
    if kind == ROOK
      return ROOK_FROM[from][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[from]] & allowed
    end
    return (ROOK_FROM[from][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[from]] | BISHOP_FROM[from][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[from]]) & allowed
  end

  # The flags of the move from -> to of a man of this kind.
  def self.flags_of(p, kind, from, to)
    if kind == PAWN
      if to == p.en_passant
        return FLAG_EN_PASSANT
      end
      if to == from + 16 || from == to + 16
        return FLAG_DOUBLE
      end
      return to < 8 || to > 55 ? FLAG_PROMOTION : 0
    end
    if kind == KING && (p.bb[p.side] & (1 << to)) != 0
      return FLAG_CASTLE
    end
    return 0
  end

  # The pawns of the side to move that no move is left to, pins and checks aside.
  def self.stuck_pawns(p)
    if p.en_passant != NO_SQUARE
      return 0
    end
    empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
    enemies = p.bb[p.side ^ WHITE]
    free = p.side == WHITE ? (empty >> 8) | (((t6 = enemies >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t6 >> 1) & 0x7F7F7F7F7F7F7F7F) : ((empty << 8) | (((t7 = (enemies << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t7 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ALL
    return p.bb[p.side | PAWN] & ~free
  end

  # Writes the legal moves into out from out[at] on, by the square moved from, then by the square moved to (a
  # promotion once), and returns how many they are.
  def self.write_moves(p, out, at)
    c = Context.new
    look(p, c)
    n = at
    own = p.bb[p.side] & ~stuck_pawns(p)
    while own != 0
      from = (((own & -own).bit_length) - 1)
      kind = p.board.getbyte(from) & 7
      targets = targets_of(p, from, c)
      own &= own - 1
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        targets &= targets - 1
        out[n] = from | (to << 6) | (flags_of(p, kind, from, to) << 12)
        n += 1
      end
    end
    return n - at
  end

  # The legal moves of p, into out[0..MAX_MOVES - 1]: how many they are.
  def self.legal_moves(p, out)
    return write_moves(p, out, 0)
  end

  # How many legal moves there are, each promotion counted.
  def self.count_moves(p)
    c = Context.new
    look(p, c)
    n = 0
    own = p.bb[p.side]
    pawns = p.bb[p.side | PAWN] & ~c.pinned
    if p.en_passant == NO_SQUARE   # the pawns that are not pinned, all at once
      white = p.side == WHITE
      empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
      enemies = p.bb[p.side ^ WHITE]
      last = white ? RANK_8 : RANK_1
      one = (white ? (pawns << 8) & ALL : pawns >> 8) & empty
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & empty & c.evade
      up = white ? (pawns << 8) & ALL : pawns >> 8
      left = (up >> 1) & 0x7F7F7F7F7F7F7F7F & enemies & c.evade
      right = (up << 1) & 0xFEFEFEFEFEFEFEFE & enemies & c.evade
      one &= c.evade
      n = count(one) + count(two) + count(left) + count(right)
      if ((one | left | right) & last) != 0
        n += 3 * (count(one & last) + count(left & last) + count(right & last))
      end
      own &= ~pawns
    end
    while own != 0
      from = (((own & -own).bit_length) - 1)
      targets = targets_of(p, from, c)
      own &= own - 1
      n += count(targets)
      if (p.board.getbyte(from) & 7) == PAWN
        n += 3 * count(targets & (RANK_1 | RANK_8))
      end
    end
    return n
  end

  # How the side to move stands: PLAYING while it has a legal move.
  PLAYING = 0
  STALEMATED = 1
  MATED = 2
  def self.standing(p)
    c = Context.new
    look(p, c)
    us = p.side
    own = p.bb[us]
    occ = p.bb[WHITE] | p.bb[BLACK]
    if c.checks == 0   # out of check, any move of a man that is not pinned will do: no attack map needed
      free = c.pinned ^ ALL
      pawns = p.bb[us | PAWN] & free
      if ((us == WHITE ? (pawns << 8) & ALL : pawns >> 8) & ~occ & ALL) != 0
        return PLAYING
      end
      w = p.bb[us | KNIGHT] & free
      while w != 0
        if (KNIGHT_FROM[(((w & -w).bit_length) - 1)] & ~own) != 0
          return PLAYING
        end
        w &= w - 1
      end
      w = (p.bb[us | BISHOP] | p.bb[us | QUEEN]) & free
      while w != 0
        if (BISHOP_FROM[(((w & -w).bit_length) - 1)][occ & BISHOP_MASK[(((w & -w).bit_length) - 1)]] & ~own) != 0
          return PLAYING
        end
        w &= w - 1
      end
      w = (p.bb[us | ROOK] | p.bb[us | QUEEN]) & free
      while w != 0
        if (ROOK_FROM[(((w & -w).bit_length) - 1)][occ & ROOK_MASK[(((w & -w).bit_length) - 1)]] & ~own) != 0
          return PLAYING
        end
        w &= w - 1
      end
    end
    if king_targets(p, c) != 0
      return PLAYING
    end
    if c.checks == 2 && p.en_passant == NO_SQUARE
      return MATED
    end
    rest = own & ~stuck_pawns(p) & ~((1 << c.king) & ALL)
    while rest != 0
      if targets_of(p, (((rest & -rest).bit_length) - 1), c) != 0
        return PLAYING
      end
      rest &= rest - 1
    end
    return c.checks > 0 ? MATED : STALEMATED
  end

  # ==== 6. Moves made and taken back ====

  # Plays a legal move in place; `promotion` is the kind a pawn becomes on the last rank. Returns what
  # unmake needs: move | man << 16 | captured << 20 | castling << 24 | (en passant + 1) << 28 | halfmove << 35.
  def self.make(p, move, promotion)
    from = move & 63
    to = (move >> 6) & 63
    flags = move >> 12
    us = p.side
    them = us ^ WHITE
    man = p.board.getbyte(from)
    captured = 0
    castling = p.castling
    halfmove = p.halfmove
    en_passant = p.en_passant
    f = (1 << from) & ALL
    t = (1 << to) & ALL
    if (flags & FLAG_CASTLE) != 0
      rook = us | ROOK
      rank = from & 56
      king_to = rank | (to > from ? 6 : 2)
      rook_to = rank | (to > from ? 5 : 3)
      p.bb[man] ^= (f ^ (1 << king_to)) & ALL
      p.bb[rook] ^= (t ^ (1 << rook_to)) & ALL
      p.bb[us] ^= (f ^ t ^ (1 << king_to) ^ (1 << rook_to)) & ALL
      p.board.setbyte(from, 0)
      p.board.setbyte(to, 0)
      p.board.setbyte(king_to, man)
      p.board.setbyte(rook_to, rook)
      p.halfmove = halfmove + 1
    else
      captured = p.board.getbyte(to)
      if captured != 0
        p.bb[captured] ^= t
        p.bb[them] ^= t
      elsif (flags & FLAG_EN_PASSANT) != 0
        p.bb[them | PAWN] ^= (1 << (to ^ 8)) & ALL
        p.bb[them] ^= (1 << (to ^ 8)) & ALL
        p.board.setbyte(to ^ 8, 0)
      end
      now = (flags & FLAG_PROMOTION) != 0 ? us | promotion : man
      p.bb[man] ^= f
      p.bb[now] ^= t
      p.bb[us] ^= f | t
      p.board.setbyte(from, 0)
      p.board.setbyte(to, now)
      p.halfmove = captured != 0 || (man & 7) == PAWN ? 0 : halfmove + 1
    end
    if castling != 0
      p.castling = castling & ~(p.rights_at[from] | p.rights_at[to])
    end
    p.side = them
    p.en_passant = NO_SQUARE
    if (flags & FLAG_DOUBLE) != 0 && can_capture_en_passant(p, (from + to) >> 1)
      p.en_passant = (from + to) >> 1
    end
    return (move | (man << 16) | (captured << 20) | (castling << 24) | ((en_passant + 1) << 28) | (halfmove << 35)) & ALL
  end

  # Takes back a move, from what make returned.
  def self.unmake(p, undo)
    low = undo & 0x000000000FFFFFFF
    from = low & 63
    to = (low >> 6) & 63
    flags = (low >> 12) & 15
    man = (low >> 16) & 15
    captured = (low >> 20) & 15
    them = p.side
    us = them ^ WHITE
    f = (1 << from) & ALL
    t = (1 << to) & ALL
    if (flags & FLAG_CASTLE) != 0
      rook = us | ROOK
      rank = from & 56
      king_to = rank | (to > from ? 6 : 2)
      rook_to = rank | (to > from ? 5 : 3)
      p.bb[man] ^= (f ^ (1 << king_to)) & ALL
      p.bb[rook] ^= (t ^ (1 << rook_to)) & ALL
      p.bb[us] ^= (f ^ t ^ (1 << king_to) ^ (1 << rook_to)) & ALL
      p.board.setbyte(king_to, 0)
      p.board.setbyte(rook_to, 0)
      p.board.setbyte(from, man)
      p.board.setbyte(to, rook)
    else
      p.bb[p.board.getbyte(to)] ^= t
      p.bb[man] ^= f
      p.bb[us] ^= f | t
      p.board.setbyte(from, man)
      p.board.setbyte(to, captured)
      if captured != 0
        p.bb[captured] ^= t
        p.bb[them] ^= t
      elsif (flags & FLAG_EN_PASSANT) != 0
        p.bb[them | PAWN] ^= (1 << (to ^ 8)) & ALL
        p.bb[them] ^= (1 << (to ^ 8)) & ALL
        p.board.setbyte(to ^ 8, them | PAWN)
      end
    end
    p.side = us
    p.castling = (low >> 24) & 15
    p.en_passant = ((undo >> 28) & 127) - 1
    p.halfmove = undo >> 35
  end

  # The number of lines of `depth` legal moves; the moves of each ply have MAX_MOVES places in `moves`, from `at` on.
  def self.lines_of(p, depth, moves, at)
    if depth == 1
      return count_moves(p)
    end
    n = write_moves(p, moves, at)
    lines = 0
    at.upto(at + n - 1) do |i|
      choices = ((moves[i] >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1
      0.upto(choices - 1) do |c|
        undo = make(p, moves[i], PROMOTIONS[c])
        lines += lines_of(p, depth - 1, moves, at + MAX_MOVES)
        unmake(p, undo)
      end
    end
    return lines
  end

  def self.perft(p, depth)
    if depth <= 0
      return 1
    end
    moves = Array.new(MAX_MOVES * depth, 0)
    lines = lines_of(p, depth, moves, 0)
    return lines
  end

  # ==== 7. The code of a position, and sets of positions ====

  # The exact code of a position, four words: three bit planes of the kinds and one of the white men.
  # The en passant square is a white man of no kind; a rook that may castle has a kind of its own, 7;
  # and with Black to move the last word is turned over. Equal codes are equal positions.
  WORDS = 4

  # A set of positions, each with a small tag: open addressing with linear probing, emptied at once by
  # a new generation. A slot is generation << 16 | tag and the four words of the code.
  SLOT = 5
  FIRST_BITS = 8

  # Where in a table of 1 << bits slots the search for a code begins.

  # The slot of the code k[at..]: its own, or the free one where it goes.

  # Twice the slots: the positions move into the other table, under a new generation.

  # The tag of the code, or -1 when it is not in the set; then it is added with `tag`.

  # A new tag for a code of the set.

  # ==== 8. The static tests: the sides that can never be mated ====

  # The side asked about is the one that is to be proven unable to be mated (the flagged side); the
  # other one is the mater. Both sides are asked about at once: `ask` and the answers are sets of
  # these bits.
  ASK_WHITE = 1
  ASK_BLACK = 2
  ASK_BOTH = 3

  # The material test: has the mater of `flagged` too little material to mate at all?
  def self.material_test(p, flagged)
    mater = flagged ^ WHITE
    if (p.bb[mater | ROOK] | p.bb[mater | QUEEN]) != 0
      return false
    end
    knights = p.bb[mater | KNIGHT]
    bishops = p.bb[mater | BISHOP]
    if (knights | bishops) == 0
      return p.bb[mater | PAWN] == 0
    end
    if (p.bb[WHITE | PAWN] | p.bb[BLACK | PAWN]) != 0
      return false
    end
    own_knights = p.bb[flagged | KNIGHT]
    own_bishops = p.bb[flagged | BISHOP]
    if knights != 0
      return bishops == 0 && !((knights & (knights - 1)) != 0) && (own_knights | own_bishops | p.bb[flagged | ROOK]) == 0
    end
    dark = (bishops & DARK_SQUARES) != 0
    light = (bishops & 0x55AA55AA55AA55AA) != 0
    if dark && light
      return false
    end
    return (own_knights | (own_bishops & (dark ? 0x55AA55AA55AA55AA : DARK_SQUARES))) == 0
  end

  # The lock detector: pawns, kings and bishops that no series of legal moves can open. It reads the
  # bitboards, the side to move and the en passant square; it plays no move.

  # What it reads of a position: the pawns, kings and bishops, whose move it is, and for each side the
  # squares where its king's second flight rule does not count (its twin bishops may stand there).
  class Census
    attr_accessor :wp, :bp, :wk, :bk, :wb, :bb, :w_twin, :b_twin, :side

    def initialize
      @wp = 0
      @bp = 0
      @wk = 0
      @bk = 0
      @wb = 0
      @bb = 0
      @w_twin = 0
      @b_twin = 0
      @side = 0
    end
  end

  # What the mating net reads at the end: the squares each side's pawns, king and bishops can reach,
  # and the squares that boxed men hold.
  class Reach
    attr_accessor :w_cone, :b_cone, :w_king, :b_king, :w_bish, :b_bish, :boxed

    def initialize
      @w_cone = 0
      @b_cone = 0
      @w_king = 0
      @b_king = 0
      @w_bish = 0
      @b_bish = 0
      @boxed = 0
    end
  end

  # Every square reachable from g by steps north (south) through squares of p, in three shifts.
  def self.fill_north(g, p)
    a = g | (p & (g << 8))
    q = p & (p << 8)
    b = a | (q & (a << 16))
    r = q & (q << 16)
    return b | (r & (b << 32))
  end

  def self.fill_south(g, p)
    a = g | (p & (g >> 8))
    q = p & (p >> 8)
    b = a | (q & (a >> 16))
    r = q & (q >> 16)
    return b | (r & (b >> 32))
  end

  # The king's reach from k through the squares of m.
  def self.fill_king(k, m)
    not_a = m & 0xFEFEFEFEFEFEFEFE
    not_h = m & 0x7F7F7F7F7F7F7F7F
    last = 0
    w = k
    while w != last
      v = (w | (w << 8) | (w >> 8)) & ALL
      last = w
      w |= (v & m) | ((v << 1) & not_a) | ((v >> 1) & not_h)
    end
    return w
  end

  # The bishops' reach from b through the squares of m.
  def self.fill_bishops(b, m)
    not_a = m & 0xFEFEFEFEFEFEFEFE
    not_h = m & 0x7F7F7F7F7F7F7F7F
    last = 0
    w = b
    while w != last
      v = ((w << 8) | (w >> 8)) & ALL
      last = w
      w |= ((v << 1) & not_a) | ((v >> 1) & not_h)
    end
    return w
  end

  # Two bishops of one side on one colour come from a promotion. The net's second flight rule counts on
  # at most one; the king squares where it may not be used.
  def self.twin_squares(b)
    dark = b & DARK_SQUARES
    light = b & 0x55AA55AA55AA55AA
    return ((dark & (dark - 1)) != 0 ? 0x55AA55AA55AA55AA : 0) | ((light & (light - 1)) != 0 ? DARK_SQUARES : 0)
  end

  def self.take_census(b, side, c)
    c.side = side
    c.wp = b[WHITE | PAWN]
    c.bp = b[BLACK | PAWN]
    c.wk = b[WHITE | KING]
    c.bk = b[BLACK | KING]
    c.wb = b[WHITE | BISHOP]
    c.bb = b[BLACK | BISHOP]
    c.w_twin = twin_squares(c.wb)
    c.b_twin = twin_squares(c.bb)
  end

  # The mating net: can the king asked about be caught by the pawns and bishops of the mater? hits: what those can
  # ever attack; king, bishops, cone: where the king asked about, its bishops and its pawns can ever stand; mater:
  # where the mater's king can; twins: where the second flight rule does not count.
  def self.net_catches(hits, king, bishops, cone, mater, boxed, twins)
    free = (cone | boxed | zone(mater) | hits) ^ ALL
    spare = free & ~bishops
    two = ((free << 8) | (free >> 8)) & (((free << 1) & 0xFEFEFEFEFEFEFEFE) | ((free >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~twins
    return (hits & king & ~((((spare << 1) & 0xFEFEFEFEFEFEFEFE) | ((spare >> 1) & 0x7F7F7F7F7F7F7F7F) | (spare << 8) | (spare >> 8) | two) & ALL)) != 0
  end

  # Of the sides in ask, those whose king the net can catch.
  def self.net_leaks_to(c, s, ask)
    leaks = 0
    if (ask & ASK_WHITE) != 0
      hits = (((t1 = ((s.b_bish << 8) | (s.b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t8 = s.b_cone >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t8 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if net_catches(hits, s.w_king, s.w_bish, s.w_cone, s.b_king, s.boxed, c.w_twin)
        leaks |= ASK_WHITE
      end
    end
    if (ask & ASK_BLACK) != 0
      hits = (((t1 = ((s.w_bish << 8) | (s.w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F) | (((t9 = (s.w_cone << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t9 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if net_catches(hits, s.b_king, s.b_bish, s.b_cone, s.w_king, s.boxed, c.b_twin)
        leaks |= ASK_BLACK
      end
    end
    return leaks
  end

  # The frozen king. A king whose every step is held by the pawns may be tried as a wall: `frozen` is its
  # square (0: none), and the level fails if it can move after all.
  def self.stalemate_guard(taken, reach, shut, enemy_king, enemy_bishops, block)
    guard = 0
    while taken != 0
      sq = (((taken & -taken).bit_length) - 1)
      pawn = (1 << sq) & ALL
      near = KING_FROM[sq]
      from = near & enemy_king
      kings = reach & ~(near | pawn)
      closed = shut | near | pawn
      held = true
      taken &= taken - 1
      while kings != 0 && held
        k = (((kings & -kings).bit_length) - 1)
        kings &= kings - 1
        if (KING_FROM[k] & ~closed) != 0
          held = false
        elsif enemy_bishops && (BISHOP_FROM[k][(block | pawn) & BISHOP_MASK[k]] & from) != 0
          held = false
        end
      end
      if held
        guard |= pawn
      end
    end
    return guard
  end

  # The check seed. In a pawn's check the king to move must step out now, so its reach starts on the
  # squares it can step to: those, or its own square when the rule does not apply (no step at all, a
  # pawn that can take the checking one, a bishop on the board).
  def self.check_seed(c)
    white = c.side == WHITE
    king = white ? c.wk : c.bk
    enemy = white ? c.bk : c.wk
    own = white ? c.wp : c.bp
    pawns = white ? c.bp : c.wp
    if (c.wb | c.bb) != 0
      return king
    end
    checking = (white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & pawns
    if checking == 0
      return king
    end
    steps = KING_FROM[(((king & -king).bit_length) - 1)] & ~own & ~(!white ? (((t2 = (pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~KING_FROM[(((enemy & -enemy).bit_length) - 1)]
    if steps == 0 || ((!white ? (((t2 = (checking << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = checking >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & own) != 0
      return king
    end
    return steps
  end

  # One level of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  def self.lock_level(c, frozen, out)
    wp = c.wp
    bp = c.bp
    wk = c.wk
    bk = c.bk
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    if (((t10 = fill_north(wp, ((bp & ~wk) | frozen) ^ ALL)) & RANK_8) | ((t11 = fill_south(bp, ((wp & ~bk) | frozen) ^ ALL)) & RANK_1) | (((((t10 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t10 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t11)) != 0
      return false
    end
    near_white = white_frozen ? zone(wk) : 0
    near_black = black_frozen ? zone(bk) : 0
    w_seed = frozen == 0 && c.side == WHITE ? check_seed(c) : wk
    b_seed = frozen == 0 && c.side == BLACK ? check_seed(c) : bk
    w_fixed = wp
    b_fixed = bp
    w_king = w_seed
    b_king = b_seed
    w_take = w_seed
    b_take = b_seed
    w_wall = ALL
    b_wall = ALL
    w_guard = ALL
    b_guard = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = (wp & ~(b_take & ~w_guard)) | frozen
      b_wall = (bp & ~(w_take & ~b_guard)) | frozen
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      b_hits = (((t12 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t12 >> 1) & 0x7F7F7F7F7F7F7F7F)
      w_hits = (((t13 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t13 >> 1) & 0x7F7F7F7F7F7F7F7F)
      w = w_king
      b = b_king
      w_open = (wf | b_hits | near_black) ^ ALL
      b_open = (bf | w_hits | near_white) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      if (white_frozen && w != wk) || (black_frozen && b != bk)
        return false   # the frozen king can move
      end
      bt = (t14 = b_take | b) | (fill_south(t14 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t15 = w_take | w) | (fill_north(t15 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
      block = wf | bf
      w_taken = wp & bt & wf
      b_taken = bp & wt & bf
      wg = 0
      bg = 0
      if c.wb == 0 && w_taken != 0 && wp == wf
        wg = stalemate_guard(w_taken, w, wf | b_hits, b, c.bb != 0, block)
      end
      if c.bb == 0 && b_taken != 0 && bp == bf
        bg = stalemate_guard(b_taken, b, bf | w_hits, w, c.wb != 0, block)
      end
      changed = wg != w_guard || bg != b_guard || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take
      w_fixed = wf
      b_fixed = bf
      w_king = w
      b_king = b
      w_take = wt
      b_take = bt
      w_guard = wg
      b_guard = bg
    end
    if (w_guard | b_guard) != 0   # a king that takes a guarded pawn ends the game: its reach stops there
      w_open = (w_fixed | (((t16 = b_fixed >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t16 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black | (bp & b_guard)) ^ ALL
      b_open = (b_fixed | (((t17 = (w_fixed << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t17 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white | (wp & w_guard)) ^ ALL
      w_king = w_seed
      b_king = b_seed
      w_king = fill_king(w_king, w_open)
      b_king = fill_king(b_king, b_open)
    end
    w_cone = fill_north(wp, b_wall ^ ALL)
    b_cone = fill_south(bp, w_wall ^ ALL)
    w_bish = c.wb
    b_bish = c.bb
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0
      return false
    end
    if (w_bish | b_bish) != 0
      open = (w_fixed | b_fixed) ^ ALL
      w_bish = fill_bishops(w_bish, open)
      b_bish = fill_bishops(b_bish, open)
      if ((((((t1 = ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 = ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0
        return false   # a bishop meets a pawn's path
      end
    end
    out.w_cone = w_cone
    out.b_cone = b_cone
    out.w_king = w_king
    out.b_king = b_king
    out.w_bish = w_bish
    out.b_bish = b_bish
    out.boxed = 0
    return true
  end

  # Open pawn pairs. A white pawn and a black pawn on one file with one empty square, the gap, between
  # them: the reachable positions fall into three families by what the pair has done: A, neither has
  # moved (both held, the gap a wall for the pawns); B, the white pawn stands in the gap; C, the black
  # one does. With k pairs there are 3^k families, each started from the ones a step before it.
  MAX_PAIRS = 3

  # A family. In: the pawns, the walls for both sides, and the sets the kings' reaches, the takeable
  # squares and the bishops' reaches start from. Out: the same sets at the end, the cones, the fixed pawns.
  class Family
    attr_accessor :wp, :bp, :wall, :w_king, :b_king, :w_take, :b_take, :w_bish, :b_bish, :w_cone, :b_cone,
                  :w_fixed, :b_fixed

    def initialize
      @wp = 0
      @bp = 0
      @wall = 0
      @w_king = 0
      @b_king = 0
      @w_take = 0
      @b_take = 0
      @w_bish = 0
      @b_bish = 0
      @w_cone = 0
      @b_cone = 0
      @w_fixed = 0
      @b_fixed = 0
    end
  end

  # lock_level on a family, in place.
  def self.family_level(c, g, frozen)
    wp = g.wp
    bp = g.bp
    wk = c.wk
    bk = c.bk
    wall = g.wall | frozen
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = white_frozen ? zone(wk) : 0
    near_black = black_frozen ? zone(bk) : 0
    if (((t18 = fill_north(wp, ((bp & ~g.w_take) | wall) ^ ALL)) & RANK_8) | ((t19 = fill_south(bp, ((wp & ~g.b_take) | wall) ^ ALL)) & RANK_1) | (((((t18 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t18 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t19)) != 0
      return false
    end
    w_fixed = wp
    b_fixed = bp
    w_king = g.w_king
    b_king = g.b_king
    w_take = g.w_take
    b_take = g.b_take
    w_wall = ALL
    b_wall = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = (wp & ~b_take) | wall
      b_wall = (bp & ~w_take) | wall
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      w = w_king
      b = b_king
      w_open = (wf | (((t20 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t20 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black) ^ ALL
      b_open = (bf | (((t21 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t21 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      if (white_frozen && w != wk) || (black_frozen && b != bk)
        return false
      end
      bt = (t22 = b_take | b) | (fill_south(t22 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t23 = w_take | w) | (fill_north(t23 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
      changed = wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || bt != b_take || wt != w_take
      w_fixed = wf
      b_fixed = bf
      w_king = w
      b_king = b
      w_take = wt
      b_take = bt
    end
    w_cone = fill_north(wp, b_wall ^ ALL)
    b_cone = fill_south(bp, w_wall ^ ALL)
    w_bish = g.w_bish
    b_bish = g.b_bish
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0
      return false
    end
    if (w_bish | b_bish) != 0
      open = (w_fixed | b_fixed) ^ ALL
      w_bish = fill_bishops(w_bish, open)
      b_bish = fill_bishops(b_bish, open)
      if ((((((t1 = ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 = ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0
        return false
      end
    end
    g.w_king = w_king
    g.b_king = b_king
    g.w_take = w_take
    g.b_take = b_take
    g.w_bish = w_bish
    g.b_bish = b_bish
    g.w_cone = w_cone
    g.b_cone = b_cone
    g.w_fixed = w_fixed
    g.b_fixed = b_fixed
    return true
  end

  # A family's level and nets: of the sides in ask, those it does not leak to. held: the pawns of the pairs
  # that have not moved; they must be fixed.
  def self.family_proves(c, g, frozen, held, ask)
    if !family_level(c, g, frozen)
      return 0
    end
    if (held & ~(g.w_fixed | g.b_fixed)) != 0
      return 0
    end
    s = Reach.new
    s.w_cone = g.w_cone
    s.b_cone = g.b_cone
    s.w_king = g.w_king
    s.b_king = g.b_king
    s.w_bish = g.w_bish
    s.b_bish = g.b_bish
    s.boxed = 0
    return ask & ~net_leaks_to(c, s, ask)
  end

  # The other families, after A: of the sides in ask, those that none leaks to. first: family A at its end.
  POWER_OF_3 = [1, 3, 9, 27].freeze
  def self.families_prove(c, first, gaps, k, frozen, ask)
    sets = Array.new(162, 0)   # of each family at its end: the kings' reaches, the takeable squares, the bishops' reaches
    gap = Array.new(3, 0)
    0.upto(k - 1) do |i|
      gap[i] = (1 << (((gaps & -gaps).bit_length) - 1)) & ALL
      gaps &= gaps - 1
    end
    sets[0] = first.w_king
    sets[1] = first.b_king
    sets[2] = first.w_take
    sets[3] = first.b_take
    sets[4] = first.w_bish
    sets[5] = first.b_bish
    1.upto(POWER_OF_3[k] - 1) do |f|
      if ask == 0
        return 0
      end
      g = Family.new
      g.wp = c.wp
      g.bp = c.bp
      g.wall = 0
      g.w_king = 0
      g.b_king = 0
      g.w_take = 0
      g.b_take = 0
      g.w_bish = 0
      g.b_bish = 0
      held = 0
      rest = f
      0.upto(k - 1) do |i|
        state = rest % 3
        pawn = state == 1 ? gap[i] >> 8 : (gap[i] << 8) & ALL
        rest /= 3
        if state == 0
          g.wall |= gap[i]
          held |= ((gap[i] >> 8) | (gap[i] << 8)) & ALL
          next
        end
        if state == 1
          g.wp = (g.wp & ~pawn) | gap[i]
        else
          g.bp = (g.bp & ~pawn) | gap[i]
        end
        from = 6 * (f - state * POWER_OF_3[i])
        g.w_king |= sets[from] & ~gap[i]
        g.b_king |= sets[from + 1] & ~gap[i]
        g.w_take |= sets[from + 2]
        g.b_take |= sets[from + 3]
        g.w_bish |= sets[from + 4] & ~gap[i]
        g.b_bish |= sets[from + 5] & ~gap[i]
      end
      ask = family_proves(c, g, frozen, held, ask)
      sets[6 * f] = g.w_king
      sets[6 * f + 1] = g.b_king
      sets[6 * f + 2] = g.w_take
      sets[6 * f + 3] = g.b_take
      sets[6 * f + 4] = g.w_bish
      sets[6 * f + 5] = g.b_bish
    end
    return ask
  end

  # A level with open pairs: the families first, then the level itself for the sides family A did not leak
  # to (it has fewer walls than A, so it leaks wherever A does). Of the sides in ask, those proven.
  def self.pairs_level(c, gaps, k, frozen, ask)
    rest = ask
    proven = 0
    s = Reach.new
    if k <= MAX_PAIRS
      g = Family.new
      g.wp = c.wp
      g.bp = c.bp
      g.wall = gaps
      g.w_king = c.wk
      g.b_king = c.bk
      g.w_take = c.wk
      g.b_take = c.bk
      g.w_bish = c.wb
      g.b_bish = c.bb
      if !family_level(c, g, frozen)
        return 0
      end
      s.w_cone = g.w_cone
      s.b_cone = g.b_cone
      s.w_king = g.w_king
      s.b_king = g.b_king
      s.w_bish = g.w_bish
      s.b_bish = g.b_bish
      s.boxed = 0
      if (((gaps >> 8) | (gaps << 8)) & ~(g.w_fixed | g.b_fixed) & ALL) == 0
        rest = ask & ~net_leaks_to(c, s, ask)
        if rest != 0
          proven = families_prove(c, g, gaps, k, frozen, rest)
        end
      end
      rest &= ~proven
    end
    if rest != 0 && lock_level(c, frozen, s)
      proven |= rest & ~net_leaks_to(c, s, rest)
    end
    return proven
  end

  # Boxed knights, rooks and queens. One whose every step is held for good by its own men (a fixed pawn,
  # another boxed man, a bishop that cannot move, its frozen king) never moves and attacks nothing free:
  # it only stands in the way.
  class Boxes
    attr_accessor :wx, :bx, :w_steps, :b_steps, :wk_holds, :bk_holds

    def initialize
      @wx = 0
      @bx = 0
      @w_steps = 0
      @b_steps = 0
      @wk_holds = false
      @bk_holds = false
    end
  end

  # The squares these knights, rooks and queens step to, or 0 when one of them is not their own side's.
  def self.boxed_steps(knights, rooks, queens, own)
    straight = rooks | queens
    steps = (((straight << 1) & 0xFEFEFEFEFEFEFEFE) | ((straight >> 1) & 0x7F7F7F7F7F7F7F7F) | (straight << 8) | (straight >> 8) | (((t1 = ((queens << 8) | (queens >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ALL
    if (steps & ~own) != 0
      return 0
    end
    while knights != 0
      steps |= KNIGHT_FROM[(((knights & -knights).bit_length) - 1)]
      knights &= knights - 1
    end
    return (steps & ~own) != 0 ? 0 : steps
  end

  # Of the bishops b, those that can never move and never be taken: every diagonal neighbour held for good,
  # and out of the enemy king's and bishops' reach.
  def self.still_bishops(b, held, enemy_reach)
    still = b & ~enemy_reach
    last = 0
    while still != last
      m = still
      last = still
      while m != 0
        one = (1 << (((m & -m).bit_length) - 1)) & ALL
        m &= m - 1
        if (((((t1 = ((one << 8) | (one >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~(held | last)) != 0
          still &= ~one
        end
      end
    end
    return still
  end

  # One level with boxed men: the bishops are in the cycle, as they decide which men stay boxed.
  def self.boxed_level(c, x, frozen, out)
    wp = c.wp
    bp = c.bp
    wk = c.wk
    bk = c.bk
    wx = x.wx
    bx = x.bx
    white_frozen = frozen == wk
    black_frozen = frozen == bk
    near_white = white_frozen ? zone(wk) : 0
    near_black = black_frozen ? zone(bk) : 0
    w_cone = wp
    b_cone = bp
    w_fixed = wp
    b_fixed = bp
    w_king = wk
    b_king = bk
    w_bish = c.wb
    b_bish = c.bb
    w_take = wk
    b_take = bk
    changed = true
    while changed
      w_boxed = wx & ~(b_king | b_bish)
      b_boxed = bx & ~(w_king | w_bish)
      walls = frozen | w_boxed | b_boxed
      w_wall = (wp & ~b_take) | walls
      b_wall = (bp & ~w_take) | walls
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      wc = fill_north(w_cone, b_wall ^ ALL)
      bc = fill_south(b_cone, w_wall ^ ALL)
      w_still = still_bishops(c.wb, wf | w_boxed, b_king | b_bish)
      b_still = still_bishops(c.bb, bf | b_boxed, w_king | w_bish)
      w = w_king
      b = b_king
      wb = w_bish
      bb = b_bish
      open = (wf | bf) ^ ALL
      w_open = (wf | (((t24 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t24 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_black | w_boxed | w_still) ^ ALL
      b_open = (bf | (((t25 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t25 >> 1) & 0x7F7F7F7F7F7F7F7F) | near_white | b_boxed | b_still) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      wb = fill_bishops(wb, open)
      bb = fill_bishops(bb, open)
      bt = (t26 = b_take | b) | (fill_south(t26 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t27 = w_take | w) | (fill_north(t27 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
      changed = wc != w_cone || bc != b_cone || wf != w_fixed || bf != b_fixed || w != w_king || b != b_king || wb != w_bish || bb != b_bish || bt != b_take || wt != w_take
      w_cone = wc
      b_cone = bc
      w_fixed = wf
      b_fixed = bf
      w_king = w
      b_king = b
      w_bish = wb
      b_bish = bb
      w_take = wt
      b_take = bt
    end
    w_last = wx & ~(b_king | b_bish)
    b_last = bx & ~(w_king | w_bish)
    if ((w_cone & RANK_8) | (b_cone & RANK_1) | (((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & b_cone)) != 0
      return false
    end
    if ((((((w_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((w_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & bx) | (((((b_cone << 1) & 0xFEFEFEFEFEFEFEFE) | ((b_cone >> 1) & 0x7F7F7F7F7F7F7F7F)) >> 8) & wx)) != 0
      return false   # a pawn can take one
    end
    if (white_frozen && w_king != wk) || (black_frozen && b_king != bk)
      return false
    end
    if ((((((t1 = ((w_bish << 8) | (w_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b_cone) | (((((t1 = ((b_bish << 8) | (b_bish >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t1 >> 1) & 0x7F7F7F7F7F7F7F7F)) & w_cone)) != 0
      return false
    end
    # does every step square stay held?
    w_held = w_fixed | w_last | still_bishops(c.wb, w_fixed | w_last, b_king | b_bish) | (white_frozen && x.wk_holds ? wk : 0)
    b_held = b_fixed | b_last | still_bishops(c.bb, b_fixed | b_last, w_king | w_bish) | (black_frozen && x.bk_holds ? bk : 0)
    if ((x.w_steps & ~w_held) | (x.b_steps & ~b_held)) != 0
      return false
    end
    out.w_cone = w_cone
    out.b_cone = b_cone
    out.w_king = w_king
    out.b_king = b_king
    out.w_bish = w_bish
    out.b_bish = b_bish
    out.boxed = wx | bx
    return true
  end

  # A quick look first: a rook or queen with a free square beside it. In a game that settles it nearly always.
  def self.rook_or_queen_free(b)
    w = b[WHITE | ROOK] | b[WHITE | QUEEN]
    v = b[BLACK | ROOK] | b[BLACK | QUEEN]
    return (((((w << 1) & 0xFEFEFEFEFEFEFEFE) | ((w >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~b[WHITE]) | ((((v << 1) & 0xFEFEFEFEFEFEFEFE) | ((v >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~b[BLACK])) != 0
  end

  # The lock detector with knights, rooks or queens on the board: of the sides in ask, those it proves.
  def self.boxed_test(b, side, castling, ask)
    wk = b[WHITE | KING]
    bk = b[BLACK | KING]
    none = 0
    x = Boxes.new
    x.wx = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN]
    x.bx = b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    # A frozen king may hold a step only without a castling right left, and not where a castling leaves
    # it beside its rook (the tests are not asked after a castling).
    x.wk_holds = (castling & 3) == 0 && (b[WHITE | ROOK] & (((wk & (1 << 6)) >> 1) | ((wk & (1 << 2)) << 1))) == 0
    x.bk_holds = (castling & 12) == 0 && (b[BLACK | ROOK] & (((bk & (1 << 62)) >> 1) | ((bk & (1 << 58)) << 1))) == 0
    x.w_steps = boxed_steps(b[WHITE | KNIGHT], b[WHITE | ROOK], b[WHITE | QUEEN], b[WHITE] & ~(x.wk_holds ? none : wk))
    if x.wx != 0 && x.w_steps == 0
      return 0
    end
    x.b_steps = boxed_steps(b[BLACK | KNIGHT], b[BLACK | ROOK], b[BLACK | QUEEN], b[BLACK] & ~(x.bk_holds ? none : bk))
    if x.bx != 0 && x.b_steps == 0
      return 0
    end
    c = Census.new
    take_census(b, side, c)
    held = c.wp | c.bp | (((t28 = ((c.wp << 8) | (c.bp >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t28 >> 1) & 0x7F7F7F7F7F7F7F7F)
    open = ask
    s = Reach.new
    0.upto(2) do |i|
      if open == 0
        break
      end
      frozen = i == 0 ? 0 : i == 1 ? wk : bk
      own = i == 1 ? x.wx | c.wb : x.bx | c.bb
      if frozen != 0 && (KING_FROM[(((frozen & -frozen).bit_length) - 1)] & ~(held | own)) != 0
        next
      end
      if boxed_level(c, x, frozen, s)
        open = net_leaks_to(c, s, open)
      end
    end
    return ask & ~open
  end

  # The stuck mater: with the side asked about to move, whatever it plays, the mater (kings and pawns only) has
  # no legal move at its next turn. Then the game ends there, and not with the mate of the side asked about.
  def self.mater_stuck(b, flagged)
    mater = flagged ^ WHITE
    white = flagged == WHITE
    pawns = b[flagged | PAWN]
    king = b[flagged | KING]
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    occ = pawns | king | enemy_pawns | enemy_king
    up = white ? (pawns << 8) & ALL : pawns >> 8
    enemy_up = !white ? (enemy_pawns << 8) & ALL : enemy_pawns >> 8
    if (enemy_up & ~occ) != 0 && (up & ~occ) != 0
      return false
    end
    hits = white ? (((t2 = (pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    enemy_hits = !white ? (((t2 = (enemy_pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = enemy_pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    if (hits & (enemy_pawns | enemy_king)) != 0
      return false   # a capture is left
    end
    one = up & ~occ
    two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
    pushes = one | two
    near = KING_FROM[(((enemy_king & -enemy_king).bit_length) - 1)]
    steps = KING_FROM[(((king & -king).bit_length) - 1)] & ~pawns & ~enemy_hits & ~near
    check = (king & enemy_hits) != 0
    if check && steps == 0
      return false   # mated now
    end
    stays = pushes != 0 && !check   # a pawn moves instead: the king stays
    if steps == 0 && !stays
      return true   # stalemate now
    end
    covered = stays ? KING_FROM[(((king & -king).bit_length) - 1)] : ALL   # next to the king wherever it goes
    m = steps
    while m != 0
      covered &= KING_FROM[(((m & -m).bit_length) - 1)]
      m &= m - 1
    end
    if (enemy_up & ~(pawns | enemy_pawns | enemy_king | (steps == 0 ? king : 0))) != 0
      return false   # a pawn may be freed
    end
    if (enemy_hits & pawns) != 0
      return false   # or take one
    end
    blocked = pawns & (!white ? ((up & occ) << 8) & ALL : (up & occ) >> 8)   # these pawns keep their attacks
    if (near & ~(enemy_pawns | (white ? (((t2 = (blocked << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = blocked >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) | covered)) != 0
      return false
    end
    if (pushes & (enemy_hits | near)) != 0
      return false   # a push opens a capture
    end
    return (two & (((enemy_pawns << 1) & 0xFEFEFEFEFEFEFEFE) | ((enemy_pawns >> 1) & 0x7F7F7F7F7F7F7F7F))) == 0   # no en passant
  end

  # The forced step: kings and pawns only, the side to move in a pawn's check (as the caller has seen), and one legal
  # move, its king's step. Every line goes through it, so the lock of the position after it, written to `after`, proves
  # this one.
  def self.forced_step(b, side, after)
    them = side ^ WHITE
    white = side == WHITE
    king = b[side | KING]
    own = b[side | PAWN]
    enemies = b[them | PAWN]
    checking = (white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & enemies
    step = KING_FROM[(((king & -king).bit_length) - 1)] & ~own & ~(!white ? (((t2 = (enemies << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = enemies >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & ~KING_FROM[lsb(b[them | KING])]
    if step == 0 || (step & (step - 1)) != 0 || ((!white ? (((t2 = (checking << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = checking >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & own) != 0
      return false
    end
    0.upto(15) do |i|
      after[i] = b[i]
    end
    after[side | KING] = step
    after[side] = (b[side] & ~king) | step
    after[them | PAWN] = enemies & ~step
    after[them] = b[them] & ~step
    return true
  end

  # One level: of the sides in open, those it leaves open.
  def self.one_level(c, gaps, frozen, open)
    if gaps != 0
      return open & ~pairs_level(c, gaps, count(gaps), frozen, open)
    end
    s = Reach.new
    if !lock_level(c, frozen, s)
      return open
    end
    return net_leaks_to(c, s, open)
  end

  # The lock detector with kings, pawns and bishops only on the board: of the sides in ask, those it proves. No king is
  # frozen at first, then White's, then Black's.
  def self.simple_test(b, side, ask)
    c = Census.new
    take_census(b, side, c)
    gaps = (c.wp << 8) & (c.bp >> 8) & ~(c.wp | c.bp)
    open = one_level(c, gaps, 0, ask)
    if open != 0
      held = c.wp | c.bp | (((t29 = ((c.wp << 8) | (c.bp >> 8)) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t29 >> 1) & 0x7F7F7F7F7F7F7F7F)
      if (KING_FROM[lsb(c.wk)] & ~held) == 0
        open = one_level(c, gaps, c.wk, open)
      end
      if open != 0 && (KING_FROM[lsb(c.bk)] & ~held) == 0
        open = one_level(c, gaps, c.bk, open)
      end
      if (open & (side == WHITE ? ASK_WHITE : ASK_BLACK)) != 0 && (c.wb | c.bb) == 0 && mater_stuck(b, side)
        open &= ~(side == WHITE ? ASK_WHITE : ASK_BLACK)
      end
    end
    return ask & ~open
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  def self.lock_board(b, side, castling, ask)
    bishops = b[WHITE | BISHOP] | b[BLACK | BISHOP]
    simple = b[WHITE | PAWN] | b[BLACK | PAWN] | b[WHITE | KING] | b[BLACK | KING] | bishops
    if (b[WHITE] | b[BLACK]) != simple
      return rook_or_queen_free(b) ? 0 : boxed_test(b, side, castling, ask)
    end
    if bishops == 0 && ((side == WHITE ? (((t2 = (b[side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = b[side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[(side ^ WHITE) | PAWN]) != 0
      after = Array.new(16, 0)
      if forced_step(b, side, after)
        return simple_test(after, side ^ WHITE, ask)
      end
    end
    return simple_test(b, side, ask)
  end

  def self.lock_test(p, ask)
    return p.en_passant != NO_SQUARE ? 0 : lock_board(p.bb, p.side, p.castling, ask)
  end

  # Which static tests can answer anew after a move: the material test after a capture or a promotion, the lock
  # detector after a capture, a pawn move, a move that lets an en passant right lapse, and a step out of a pawn's check.
  TEST_MATERIAL = 1
  TEST_LOCK = 2
  TEST_BOTH = 3

  # Of the sides in ask, those the static tests in `tests` prove.
  def self.static_tests(p, ask, tests)
    proven = 0
    if (tests & TEST_MATERIAL) != 0
      if (ask & ASK_WHITE) != 0 && material_test(p, WHITE)
        proven |= ASK_WHITE
      end
      if (ask & ASK_BLACK) != 0 && material_test(p, BLACK)
        proven |= ASK_BLACK
      end
    end
    if (tests & TEST_LOCK) != 0 && (ask & ~proven) != 0
      proven |= lock_test(p, ask & ~proven)
    end
    return proven
  end

  # ==== 9. The stuck mater and the stalemated side, move by move ====

  # With the side asked about to move and a mater of a king and pawns: does every legal move of that side
  # leave the mater without a legal move? Then the game ends at the mater's turn, and the side is never
  # mated. Decided on the bitboards; no position is searched. And the other way round, the stalemated side:
  # whatever the mater plays, the side asked about (a king and pawns) is stalemated.

  # Has the side `mover` (a king and pawns, to move) a legal move on the bitboards b? en_passant: the square
  # behind a double step just made (64: none). An en passant capture counts even where a pin along
  # the rank forbids it, so "none" is always right.
  def self.can_move(b, mover, en_passant)
    other = mover ^ WHITE
    white = mover == WHITE
    pawns = b[mover | PAWN]
    king = b[mover | KING]
    occ = b[WHITE] | b[BLACK]
    k = (((king & -king).bit_length) - 1)
    steps = KING_FROM[k] & ~b[mover]
    if steps != 0 && (steps & ~attacks_of(b, other, occ & ~king)) != 0
      return true
    end
    if pawns == 0
      return false
    end
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = ((white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | (BISHOP_FROM[k][occ & BISHOP_MASK[k]] & bishops) | (ROOK_FROM[k][occ & ROOK_MASK[k]] & rooks)
    if (checking & (checking - 1)) != 0
      return false
    end
    evade = checking == 0 ? ALL : BETWEEN[(k << 6) | (((checking & -checking).bit_length) - 1)] | checking
    pinned = 0
    snipers = (BISHOP_OPEN[k] & bishops) | (ROOK_OPEN[k] & rooks)
    while snipers != 0
      on_line = BETWEEN[(k << 6) | (((snipers & -snipers).bit_length) - 1)] & occ
      snipers &= snipers - 1
      if on_line != 0 && !((on_line & (on_line - 1)) != 0)
        pinned |= on_line & pawns
      end
    end
    passant = en_passant < 64 ? (1 << en_passant) & ALL : 0
    while pawns != 0
      from = (((pawns & -pawns).bit_length) - 1)
      pawn = (1 << from) & ALL
      one = (white ? (pawn << 8) & ALL : pawn >> 8) & ~occ & ALL
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
      hits = white ? (((t2 = (pawn << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawn >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
      line = (pinned & pawn) != 0 ? LINE_OF[(k << 6) | from] : ALL
      capture = hits & passant & line
      pawns &= pawns - 1
      if ((one | two | (hits & b[other])) & line & evade) != 0
        return true
      end
      # an en passant capture answers the check of the pawn it takes too
      if capture != 0 && (checking == 0 || (((!white ? (capture << 8) & ALL : capture >> 8) & checking) | (evade & capture)) != 0)
        return true
      end
    end
    return false
  end

  # After the move from -> to of a man of `side`, of kind `kind` and `now` on its new square: has the other side
  # a legal move? With quiet, a move that gives check counts as one that leaves it a move.
  def self.leaves_a_move(b, side, from, to, kind, now, two, en_passant, quiet)
    mater = side ^ WHITE
    after = Array.new(16, 0)
    t = (1 << to) & ALL
    taken = en_passant ? (mater == WHITE ? (t << 8) & ALL : t >> 8) : t & b[mater]
    0.upto(15) do |i|
      after[i] = b[i]
    end
    after[side | kind] ^= (1 << from) & ALL
    after[side] ^= ((1 << from) | t) & ALL
    after[mater | PAWN] &= ~taken
    after[mater] &= ~taken
    after[side | now] |= t
    if can_move(after, mater, two ? (from + to) >> 1 : 64)
      return true
    end
    return quiet && (attacks_of(after, side, after[WHITE] | after[BLACK]) & after[mater | KING]) != 0
  end

  # Does every legal move of `side`, to move, leave the other side (a king and pawns only) without one? With
  # quiet every move must be a stalemate, and there must be a move unless none_is_right. No answer
  # (false) with a castling right of side's, or where no single move can mend what is open.
  PIECE_KINDS = [KNIGHT, BISHOP, ROOK, QUEEN].freeze
  def self.every_move_sticks(b, side, castling, en_passant, quiet, none_is_right)
    mater = side ^ WHITE
    white = side == WHITE
    enemy_pawns = b[mater | PAWN]
    enemy_king = b[mater | KING]
    own = b[side]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    if b[mater] != (enemy_pawns | enemy_king)
      return false
    end
    if (castling & (white ? 3 : 12)) != 0
      return false
    end
    enemy_hits = !white ? (((t2 = (enemy_pawns << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = enemy_pawns >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    if !quiet && (((t30 = (!white ? (enemy_pawns << 8) & ALL : enemy_pawns >> 8) & ~occ & ALL) & (t30 - 1)) != 0 || ((t31 = enemy_hits & own) & (t31 - 1)) != 0)
      return false
    end
    checking = (white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & enemy_pawns
    check = checking != 0
    twice = (checking & (checking - 1)) != 0
    any = false
    if twice && !quiet
      return false
    end
    allowed = !check ? ALL : twice ? 0 : checking   # in check: the king's steps, and taking the checking pawn
    k = (((king & -king).bit_length) - 1)
    targets = KING_FROM[k] & ~own & ~enemy_hits & ~KING_FROM[(((enemy_king & -enemy_king).bit_length) - 1)]
    while targets != 0
      any = true
      if leaves_a_move(b, side, k, (((targets & -targets).bit_length) - 1), KING, KING, false, false, quiet)
        return false
      end
      targets &= targets - 1
    end
    0.upto(3) do |i|
      kind = PIECE_KINDS[i]
      pieces = b[side | kind]
      while pieces != 0
        from = (((pieces & -pieces).bit_length) - 1)
        pieces &= pieces - 1
        targets = 0
        if kind == KNIGHT
          targets = KNIGHT_FROM[from]
        end
        if kind == BISHOP || kind == QUEEN
          targets |= BISHOP_FROM[from][occ & BISHOP_MASK[from]]
        end
        if kind == ROOK || kind == QUEEN
          targets |= ROOK_FROM[from][occ & ROOK_MASK[from]]
        end
        targets &= ~own & allowed
        while targets != 0
          any = true
          if leaves_a_move(b, side, from, (((targets & -targets).bit_length) - 1), kind, kind, false, false, quiet)
            return false
          end
          targets &= targets - 1
        end
      end
    end
    passant = en_passant == NO_SQUARE ? 0 : (1 << en_passant) & ALL
    pawns = b[side | PAWN]
    if check && (twice || ((!white ? (passant << 8) & ALL : passant >> 8) & checking) == 0)
      passant = 0
    end
    while pawns != 0
      from = (((pawns & -pawns).bit_length) - 1)
      hits = white ? (((t2 = ((1 << from) << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = ((1 << from) & ALL) >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
      one = check ? 0 : (white ? ((1 << from) << 8) & ALL : ((1 << from) & ALL) >> 8) & ~occ & ALL
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
      pawns &= pawns - 1
      targets = one | two | (hits & b[mater] & allowed) | (hits & passant)
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        any = true
        targets &= targets - 1
        if to < 8 || to > 55
          0.upto(3) do |i|
            if leaves_a_move(b, side, from, to, PAWN, PIECE_KINDS[i], false, false, quiet)
              return false
            end
          end
        elsif leaves_a_move(b, side, from, to, PAWN, PAWN, (two & (1 << to)) != 0, (hits & passant & (1 << to)) != 0, quiet)
          return false
        end
      end
    end
    return any || (quiet ? none_is_right : !check)
  end

  # The one legal move of `side`, a king and pawns, to move, with no en passant right: from | to << 6, or -1 when it
  # has none or more than one.
  def self.only_move(b, side)
    other = side ^ WHITE
    move = -1
    white = side == WHITE
    pawns = b[side | PAWN]
    king = b[side | KING]
    occ = b[WHITE] | b[BLACK]
    k = (((king & -king).bit_length) - 1)
    steps = KING_FROM[k] & ~b[side]
    if steps != 0
      steps &= ~attacks_of(b, other, occ & ~king)
    end
    if (steps & (steps - 1)) != 0
      return -1
    end
    if steps != 0
      move = k | ((((steps & -steps).bit_length) - 1) << 6)
    end
    bishops = b[other | BISHOP] | b[other | QUEEN]
    rooks = b[other | ROOK] | b[other | QUEEN]
    checking = ((white ? (((t2 = (king << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = king >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other | PAWN]) | (KNIGHT_FROM[k] & b[other | KNIGHT]) | (BISHOP_FROM[k][occ & BISHOP_MASK[k]] & bishops) | (ROOK_FROM[k][occ & ROOK_MASK[k]] & rooks)
    if (checking & (checking - 1)) != 0
      return move
    end
    evade = checking == 0 ? ALL : BETWEEN[(k << 6) | (((checking & -checking).bit_length) - 1)] | checking
    pinned = 0
    snipers = (BISHOP_OPEN[k] & bishops) | (ROOK_OPEN[k] & rooks)
    while snipers != 0
      on_line = BETWEEN[(k << 6) | (((snipers & -snipers).bit_length) - 1)] & occ
      snipers &= snipers - 1
      if on_line != 0 && !((on_line & (on_line - 1)) != 0)
        pinned |= on_line & pawns
      end
    end
    while pawns != 0
      from = (((pawns & -pawns).bit_length) - 1)
      pawn = (1 << from) & ALL
      one = (white ? (pawn << 8) & ALL : pawn >> 8) & ~occ & ALL
      two = (white ? ((one & (white ? RANK_3 : RANK_6)) << 8) & ALL : (one & (white ? RANK_3 : RANK_6)) >> 8) & ~occ & ALL
      targets = (one | two | ((white ? (((t2 = (pawn << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = pawn >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & b[other])) & evade
      pawns &= pawns - 1
      if (pinned & pawn) != 0
        targets &= LINE_OF[(k << 6) | from]
      end
      if targets == 0
        next
      end
      if move >= 0 || (targets & (targets - 1)) != 0 || (targets & (RANK_1 | RANK_8)) != 0
        return -1   # a promotion is four moves
      end
      move = from | ((((targets & -targets).bit_length) - 1) << 6)
    end
    return move
  end

  # The stalemated side: with the mater (kings, pawns and its bishops only on the board) to move, does each of its
  # moves stalemate `flagged`? With flagged to move: has it one legal move, after which the same holds? Not with an
  # en passant right.
  def self.stalemated_on(b, side, castling, flagged)
    mater = flagged ^ WHITE
    if b[flagged] != (b[flagged | PAWN] | b[flagged | KING])
      return false
    end
    if (b[mater | KNIGHT] | b[mater | ROOK] | b[mater | QUEEN]) != 0
      return false
    end
    if side == mater
      return every_move_sticks(b, mater, castling, NO_SQUARE, true, false)
    end
    move = only_move(b, flagged)
    if move < 0
      return false
    end
    from = move & 63
    to = move >> 6
    f = (1 << from) & ALL
    t = (1 << to) & ALL
    after = Array.new(16, 0)
    0.upto(15) do |i|
      after[i] = b[i]
    end
    after[mater | PAWN] &= ~t
    after[mater | BISHOP] &= ~t
    after[mater] &= ~t
    after[flagged | ((b[flagged | KING] & f) != 0 ? KING : PAWN)] ^= f | t
    after[flagged] ^= f | t
    two = (b[flagged | PAWN] & f) != 0 && (to == from + 16 || from == to + 16)
    return every_move_sticks(after, mater, castling, two ? (from + to) >> 1 : NO_SQUARE, true, true)
  end

  def self.stalemated_side(p, flagged)
    return p.en_passant == NO_SQUARE && stalemated_on(p.bb, p.side, p.castling, flagged)
  end

  # Of the sides in ask not yet in proven, those it proves, with proven.
  def self.stalemated_sides(p, ask, proven)
    open = ask & ~proven
    if (open & ASK_WHITE) != 0 && stalemated_side(p, WHITE)
      proven |= ASK_WHITE
    end
    if (open & ASK_BLACK) != 0 && stalemated_side(p, BLACK)
      proven |= ASK_BLACK
    end
    return proven
  end

  # ==== 10. The clock: can a mate, a capture or a pawn move still come in time? ====

  # Near the move rule a line without captures and pawn moves stays in one region: the pawns stand still and the
  # men stay the same, for at most MAX_LEFT plies. The bound asks whether the side asked about can be mated, or an exit
  # (a capture or a pawn move) can come, in the plies left. It never says no to what can happen: every man moves
  # as if only the pawns stood on the board, and the king asked about helps.
  MAX_LEFT = 40
  LEVELS = 21
  FAR = 63
  EXACT_MEN = 4
  MAX_PLACES = 8192

  # The men of a region by index: their kind, 7 for the mater's king, 0 for the king asked about. The net of a king
  # on k: k itself (0) and the squares it could flee to (1 to 8), a set of them as a mask of bits.
  MATER_KING = 7
  OTHER_KING = 0

  # The region of one pawn structure and one mater.
  class Region
    attr_accessor :started, :wp, :bp, :mater, :helpers, :kings, :depth, :stamp, :made, :reach, :hits, :attack,
                  :moves, :slot, :flight, :net, :whole, :front_at, :fronts, :first_front, :fronts_used,
                  :fronts_size, :places, :place_slots, :first_place, :places_used, :places_size, :gap_at, :gaps,
                  :gaps_used, :gaps_size

    def initialize
      @started = false
      @wp = 0   # the pawns
      @bp = 0
      @mater = 0   # helpers: how many men besides the king the side asked about has
      @helpers = 0
      @kings = 0   # where the king asked about may stand
      @depth = 0   # the tables go this many moves deep
      @stamp = 0   # what is stamped lower belongs to a region before this one
      @made = []   # [index * 64 + square]: the stamp of the man's rows of tables
      @reach = []   # [(index * 64 + square) * LEVELS + m]: where the man may stand after at most m moves
      @hits = []   # and what it may then attack
      @attack = []   # [index * 64 + square]: what it attacks from there
      @moves = []   # [(index * 64 + from) * 64 + to]: the moves it needs, or FAR
      @slot = []   # [k * 64 + square]: the square's number in the net on k
      @flight = []   # [k * 9 + number]: the other way round
      @net = []   # [k]: the squares of the net on k
      @whole = []   # [k]: the mask of them all
      # [(index * 64 + square) * 64 + k]: where in fronts a man's list for the net on k begins, if not below first_front
      @front_at = []
      @fronts = []   # lists: the mask of all it can cover, then its ways, cheapest first: moves << 9 | mask; then -1
      @first_front = 0
      @fronts_used = 0
      @fronts_size = 0
      # the placements of the mater's men met so far, each PLACE words: its code, the kings' squares looked at, and those where no mate can come
      @places = []
      @place_slots = []   # their hash table: first_place + number, or less for a free slot
      @first_place = 0
      @places_used = 0
      @places_size = 0
      @gap_at = []   # [placement * 64 + k]: where in gaps the list for a mate on k begins
      @gaps = []   # lists: the mater's moves << 9 | the mask it leaves open, for the helpers to stand on; then -1
      @gaps_used = 0
      @gaps_size = 0
    end
  end

  PLACE = 5
  def self.region_start(r)
    r.started = true
    r.mater = -1
    r.stamp = 0
    r.made = Array.new(512, 0)
    r.reach = Array.new(512 * LEVELS, 0)
    r.hits = Array.new(512 * LEVELS, 0)
    r.attack = Array.new(512, 0)
    r.moves = Array.new(512 * 64, 0)
    r.slot = Array.new(4096, 0)
    r.flight = Array.new(64 * 9, 0)
    r.net = Array.new(64, 0)
    r.whole = Array.new(64, 0)
    r.front_at = Array.new(512 * 64, 0)
    r.fronts_used = 1
    r.fronts_size = 4096
    r.fronts = Array.new(r.fronts_size, 0)
    r.first_place = 1
    r.places_used = 0
    r.places_size = 256
    r.places = Array.new(PLACE * r.places_size, 0)
    r.place_slots = {}
    r.gap_at = Array.new(64 * r.places_size, 0)
    r.gaps_size = 4096
    r.gaps = Array.new(r.gaps_size, 0)
  end

  def self.forget_places(r)
    r.place_slots.clear
    r.places_used = 0
    r.gaps_used = 0
  end

  # The number of the placement of the mater's men.
  def self.find_place(r, a, b, c)
    key = [a, b, c]
    place = r.place_slots[key]
    return place if place

    forget_places(r) if r.places_used == MAX_PLACES
    place = r.place_slots[key] = r.places_used
    r.places_used += 1
    r.places[PLACE * place + 3] = 0
    r.places[PLACE * place + 4] = 0
    place
  end

  # The region of the pawns wp and bp, with nothing in its tables yet.
  def self.region_open(r, wp, bp, mater, helpers, depth)
    mater_hits = mater == WHITE ? (((t2 = (wp << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = bp >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
    own = mater == WHITE ? bp : wp
    r.wp = wp
    r.bp = bp
    r.mater = mater
    r.helpers = helpers
    r.depth = depth
    r.kings = (wp | bp | mater_hits) ^ ALL
    r.stamp += 1
    if r.fronts_used > 1000000
      0.upto(512 * 64 - 1) do |i|
        r.front_at[i] = 0
      end
      r.fronts_used = 1
    end
    r.first_front = r.fronts_used
    rest = r.kings
    while rest != 0
      k = (((rest & -rest).bit_length) - 1)
      n = 1
      flights = KING_FROM[k] & ~own & ~mater_hits
      rest &= rest - 1
      r.net[k] = (flights | (1 << k)) & ALL
      r.slot[k * 64 + k] = 0
      r.flight[k * 9] = k
      while flights != 0
        sq = (((flights & -flights).bit_length) - 1)
        flights &= flights - 1
        r.slot[k * 64 + sq] = n
        r.flight[k * 9 + n] = sq
        n += 1
      end
      r.whole[k] = (1 << n) - 1
    end
    0.upto(63) do |sq|   # what each man attacks, the pawns alone on the board
      rook = ROOK_FROM[sq][(wp | bp) & ROOK_MASK[sq]]
      bishop = BISHOP_FROM[sq][(wp | bp) & BISHOP_MASK[sq]]
      r.attack[OTHER_KING * 64 + sq] = KING_FROM[sq]
      r.attack[MATER_KING * 64 + sq] = KING_FROM[sq]
      r.attack[KNIGHT * 64 + sq] = KNIGHT_FROM[sq]
      r.attack[BISHOP * 64 + sq] = bishop
      r.attack[ROOK * 64 + sq] = rook
      r.attack[QUEEN * 64 + sq] = rook | bishop
    end
    forget_places(r)
  end

  # The rows of the tables for one man (index, on sq): the walk from its square, move by move.
  def self.make_rows(r, index, sq)
    from = index * 64 + sq
    open = (r.wp | r.bp) ^ ALL
    seen = (1 << sq) & ALL
    hits = r.attack[from]
    r.made[from] = r.stamp
    if index == MATER_KING || index == OTHER_KING   # a king never steps where a pawn attacks
      white = (index == MATER_KING) == (r.mater == WHITE)
      open &= ~(white ? (((t3 = r.bp >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t2 = (r.wp << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F))
    end
    0.upto(63) do |to|
      r.moves[from * 64 + to] = FAR
    end
    r.moves[from * 64 + sq] = 0
    r.reach[from * LEVELS] = seen
    r.hits[from * LEVELS] = hits
    1.upto(r.depth) do |m|
      fresh = hits & open & ~seen
      seen |= fresh
      while fresh != 0
        to = (((fresh & -fresh).bit_length) - 1)
        fresh &= fresh - 1
        hits |= r.attack[index * 64 + to]
        r.moves[from * 64 + to] = m
      end
      r.reach[from * LEVELS + m] = seen
      r.hits[from * LEVELS + m] = hits
    end
  end

  # The ways of one man (index, on sq) to cover squares of the net on k, none better than another.
  def self.make_front(r, index, sq, k)
    if r.fronts_used + 600 > r.fronts_size
      r.fronts = r.fronts + Array.new(2 * r.fronts_size - r.fronts_size, 0)
      r.fronts_size *= 2
    end
    at = r.fronts_used
    end_ = at + 1
    all = 0
    from = (index * 64 + sq) * LEVELS
    # a man never stands on k, and the mater's king neither gives the check nor stands next to k
    net = index == MATER_KING ? r.net[k] & ~((1 << k) & ALL) : r.net[k]
    before = 0
    useful = 0   # the squares it covers something from
    rest = net
    while rest != 0
      useful |= r.attack[index * 64 + (((rest & -rest).bit_length) - 1)]
      rest &= rest - 1
    end
    useful &= index == MATER_KING ? ~KING_FROM[k] & ~((1 << k) & ALL) & ALL : ((1 << k) & ALL) ^ ALL
    0.upto(r.depth) do |m|
      squares = r.reach[from + m] & ~before & useful
      before = r.reach[from + m]
      while squares != 0
        w = r.attack[index * 64 + (((squares & -squares).bit_length) - 1)] & net
        mask = 0
        squares &= squares - 1
        while w != 0
          mask |= 1 << r.slot[k * 64 + (((w & -w).bit_length) - 1)]
          w &= w - 1
        end
        useless = false
        (at + 1).upto(end_ - 1) do |i|
          if (r.fronts[i] & mask) == mask
            useless = true
          end
        end
        if useless
          next
        end
        kept = at + 1   # drop the ways of the same cost that cover less
        (at + 1).upto(end_ - 1) do |i|
          way = r.fronts[i]
          if (way >> 9) == m && (way & 511 & ~mask) == 0
            next
          end
          r.fronts[kept] = way
          kept += 1
        end
        r.fronts[kept] = (m << 9) | mask
        end_ = kept + 1
        all |= mask
      end
    end
    r.fronts[at] = all
    r.fronts[end_] = -1
    r.fronts_used = end_ + 1
    r.front_at[(index * 64 + sq) * 64 + k] = at
    return at
  end

  # The searches under a move rule (section 11 has the others): one region at a time.
  class Clock
    attr_accessor :regions, :region, :mater_index, :mater_square, :mater_men, :helper_index, :helper_square,
                  :helpers, :king, :pushes, :pawns_hit, :prey, :pawn_takes, :victim, :found, :found_count,
                  :limit, :front, :beyond

    def initialize
      @regions = [Region.new, Region.new]   # the last region of each mater: 0 Black, 1 White
      @region = nil
      @mater_index = Array.new(16, 0)   # the men on the board now, but the pawns
      @mater_square = Array.new(16, 0)
      @mater_men = 0
      @helper_index = Array.new(16, 0)
      @helper_square = Array.new(16, 0)
      @helpers = 0
      @king = 0
      @pushes = Array.new(2, 0)   # by colour: where its pawns can step, what they attack, the pawns worth taking
      @pawns_hit = Array.new(2, 0)
      @prey = Array.new(2, 0)
      @pawn_takes = Array.new(2, false)   # can one of its pawns take a pawn; is a man worth taking
      @victim = Array.new(16, false)
      @found = Array.new(256, 0)   # the list being made; no way of this many moves or more can add to it
      @found_count = 0
      @limit = 0
      @front = Array.new(16, 0)   # the men's fronts, and all that the men from each on can cover
      @beyond = Array.new(17, 0)
    end
  end

  # Adds to the list: `cost` moves of the mater's leave the squares `open` of the net uncovered.
  def self.add_gap(c, cost, open)
    n = 0
    0.upto(c.found_count - 1) do |i|
      if (c.found[i] >> 9) <= cost && (c.found[i] & 511 & ~open) == 0
        return
      end
    end
    0.upto(c.found_count - 1) do |i|
      gap = c.found[i]
      if (gap >> 9) >= cost && (open & ~gap) == 0
        next
      end
      c.found[n] = gap
      n += 1
    end
    c.found[n] = (cost << 9) | open
    c.found_count = n + 1
    if open == 0
      c.limit = cost
    end
  end

  # Every way of the mater's men from number j on to cover the net, after `cost` moves that cover `covered`.
  def self.cover_net(c, whole, j, cost, covered)
    fronts = c.region.fronts
    best = whole & ~(covered | c.beyond[j])
    i = c.front[j] + 1
    if !((best & 1) == 0 && BITS_IN[best] <= c.helpers)
      return
    end
    0.upto(c.found_count - 1) do |f|
      if (c.found[f] >> 9) <= cost && (c.found[f] & 511 & ~best) == 0
        return
      end
    end
    if j == c.mater_men - 1
      if ((t32 = whole & ~covered) & 1) == 0 && BITS_IN[t32] <= c.helpers
        add_gap(c, cost, whole & ~covered)
      end
      while fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit
        open = whole & ~(covered | fronts[i])
        if (open & 1) == 0 && BITS_IN[open] <= c.helpers
          add_gap(c, cost + (fronts[i] >> 9), open)
        end
        i += 1
      end
      return
    end
    cover_net(c, whole, j + 1, cost, covered)
    while fronts[i] >= 0 && cost + (fronts[i] >> 9) < c.limit
      cover_net(c, whole, j + 1, cost + (fronts[i] >> 9), covered | (fronts[i] & 511))
      i += 1
    end
  end

  # Makes the list for a mate on k with the mater's men where they stand: false when it is empty.
  def self.make_gaps(c, place, k)
    r = c.region
    whole = r.whole[k]
    c.found_count = 0
    c.limit = r.depth + 1
    c.beyond[c.mater_men] = 0
    (c.mater_men - 1).downto(0) do |j|
      at = r.front_at[(c.mater_index[j] * 64 + c.mater_square[j]) * 64 + k]
      if at < r.first_front
        at = make_front(r, c.mater_index[j], c.mater_square[j], k)
      end
      c.front[j] = at
      c.beyond[j] = c.beyond[j + 1] | r.fronts[at]
    end
    if c.mater_men <= EXACT_MEN
      cover_net(c, whole, 0, 0, 0)
    else
      0.upto(r.depth) do |m|
        open = whole
        0.upto(c.mater_men - 1) do |j|
          i = c.front[j] + 1
          while r.fronts[i] >= 0 && (r.fronts[i] >> 9) <= m
            open &= ~r.fronts[i]
            i += 1
          end
        end
        if (open & 1) == 0 && BITS_IN[open] <= c.helpers
          add_gap(c, m, open)
        end
      end
    end
    if c.found_count == 0
      return false
    end
    if r.gaps_used + 257 > r.gaps_size
      r.gaps = r.gaps + Array.new(2 * r.gaps_size - r.gaps_size, 0)
      r.gaps_size *= 2
    end
    r.gap_at[place * 64 + k] = r.gaps_used
    0.upto(c.found_count - 1) do |i|   # the cheapest first
      gap = c.found[i]
      j = r.gaps_used + i
      while j > r.gaps_used && r.gaps[j - 1] > gap
        r.gaps[j] = r.gaps[j - 1]
        j -= 1
      end
      r.gaps[j] = gap
    end
    r.gaps_used += c.found_count
    r.gaps[r.gaps_used] = -1
    r.gaps_used += 1
    return true
  end

  # The number of the placement of the mater's men.

  # Can the helpers not in `used` stand on the squares `open` of the net on k within `moves` moves in all?
  def self.helpers_stand(c, k, open, used, moves)
    if open == 0
      return true
    end
    r = c.region
    number = lsb(open)
    sq = r.flight[k * 9 + number]
    0.upto(c.helpers - 1) do |j|
      need = r.moves[(c.helper_index[j] * 64 + c.helper_square[j]) * 64 + sq]
      if ((used >> j) & 1) == 0 && need <= moves && helpers_stand(c, k, open & (open - 1), used | (1 << j), moves - need)
        return true
      end
    end
    return false
  end

  # Can the side asked about be mated within `left` plies?
  def self.mate_in_time(c, p, left)
    r = c.region
    mater_moves = p.side == r.mater
    most = mater_moves ? (left + 1) >> 1 : left >> 1   # the moves each side has
    own = mater_moves ? most - 1 : most
    if most < 1
      return false
    end
    checks = 0   # the squares some man may attack by then: any but the king, any
    covered = 0
    0.upto(c.mater_men - 1) do |j|
      hits = r.hits[(c.mater_index[j] * 64 + c.mater_square[j]) * LEVELS + most]
      if c.mater_index[j] != MATER_KING
        checks |= hits
      end
      covered |= hits
    end
    squares = r.reach[c.king * LEVELS + own] & r.kings & checks
    if squares == 0
      return false
    end
    b = p.bb
    m = r.mater
    queens = b[m | QUEEN]
    rooks = b[m | ROOK]
    bishops = b[m | BISHOP]
    knights = b[m | KNIGHT]
    king = b[m | KING]
    place = find_place(r, queens | rooks | king, queens | bishops | king, knights | rooks | bishops | king)
    at = PLACE * place
    squares &= ~r.places[at + 4]
    while squares != 0
      k = (((squares & -squares).bit_length) - 1)
      open = r.net[k] & ~covered
      squares &= squares - 1
      if open != 0 && (c.helpers == 0 || ((open & (open - 1)) != 0 && count(open) > c.helpers))
        next
      end
      if (r.places[at + 3] & (1 << k)) == 0
        r.places[at + 3] |= (1 << k) & ALL
        if !make_gaps(c, place, k)
          r.places[at + 4] |= (1 << k) & ALL
        end
      end
      if (r.places[at + 4] & (1 << k)) != 0
        next
      end
      i = r.gap_at[place * 64 + k]
      spare = own - r.moves[c.king * 64 + k]
      while r.gaps[i] >= 0 && (r.gaps[i] >> 9) <= most
        if helpers_stand(c, k, r.gaps[i] & 511, 0, spare)
          return true
        end
        i += 1
      end
    end
    return false
  end

  # Can a capture or a pawn move that does not leave the mater without mating material come within `left` plies?
  def self.exit_in_time(c, p, left)
    r = c.region
    us = p.side >> 3
    if p.en_passant != NO_SQUARE
      return true
    end
    if left >= 2 && ((c.pushes[0] | c.pushes[1]) != 0 || c.pawn_takes[0] || c.pawn_takes[1])
      return true
    end
    if (c.pushes[us] & ~(p.bb[WHITE] | p.bb[BLACK])) != 0 || c.pawn_takes[us]
      return true
    end
    0.upto(1) do |by|
      # the moves of the side that takes, and those of the other one before the last of them
      most = by == us ? (left + 1) >> 1 : left >> 1
      other = by == us ? most - 1 : most
      if most < 1
        next
      end
      mater = (by << 3) == r.mater
      met = 0   # where a man worth taking may stand by then
      men_taken = mater ? c.helpers : c.mater_men
      men_taking = mater ? c.mater_men : c.helpers
      0.upto(men_taken - 1) do |j|
        index = mater ? c.helper_index[j] : c.mater_index[j]
        sq = mater ? c.helper_square[j] : c.mater_square[j]
        if index != MATER_KING && c.victim[(by == 0 ? WHITE : BLACK) | index]
          met |= r.reach[(index * 64 + sq) * LEVELS + other]
        end
      end
      if (met & c.pawns_hit[by]) != 0
        return true
      end
      0.upto(men_taking - 1) do |j|
        index = mater ? c.mater_index[j] : c.helper_index[j]
        sq = mater ? c.mater_square[j] : c.helper_square[j]
        row = index * 64 + sq
        if (r.reach[row * LEVELS + most] & met & ~((1 << sq) & ALL)) != 0 || (r.hits[row * LEVELS + most - 1] & c.prey[by]) != 0
          return true
        end
      end
      if !mater
        if (r.reach[c.king * LEVELS + most] & met & ~((1 << c.king) & ALL)) != 0 || (r.hits[c.king * LEVELS + most - 1] & c.prey[by]) != 0
          return true
        end
      end
    end
    return false
  end

  # Can a mate or an exit still come in the `left` plies before the rule ends the game?
  def self.in_time(c, p, left)
    r = c.region
    mater = p.bb[r.mater] & ~p.bb[r.mater | PAWN]
    others = p.bb[r.mater ^ WHITE] & ~p.bb[(r.mater ^ WHITE) | PAWN]
    c.mater_men = 0
    while mater != 0
      sq = (((mater & -mater).bit_length) - 1)
      kind = p.board.getbyte(sq) & 7
      mater &= mater - 1
      if kind == KING
        kind = MATER_KING
      end
      if !(r.made[kind * 64 + sq] == r.stamp)
        make_rows(r, kind, sq)
      end
      c.mater_index[c.mater_men] = kind
      c.mater_square[c.mater_men] = sq
      c.mater_men += 1
    end
    c.helpers = 0
    while others != 0
      sq = (((others & -others).bit_length) - 1)
      kind = p.board.getbyte(sq) & 7
      others &= others - 1
      if kind == KING
        kind = OTHER_KING
      end
      if !(r.made[kind * 64 + sq] == r.stamp)
        make_rows(r, kind, sq)
      end
      if kind == OTHER_KING
        c.king = sq
        next
      end
      c.helper_index[c.helpers] = kind
      c.helper_square[c.helpers] = sq
      c.helpers += 1
    end
    return exit_in_time(c, p, left) || mate_in_time(c, p, left)
  end

  # Does taking this man leave the mater without the material to mate?
  def self.dead_without(p, mater, man)
    q = count(p.bb[mater | QUEEN])
    r = count(p.bb[mater | ROOK])
    b = count(p.bb[mater | BISHOP])
    n = count(p.bb[mater | KNIGHT])
    pawns = count(p.bb[mater | PAWN])
    others = count(p.bb[mater ^ WHITE]) - 1
    if (man & WHITE) != mater
      others -= 1
    elsif (man & 7) == PAWN
      pawns -= 1
    elsif (man & 7) == KNIGHT
      n -= 1
    elsif (man & 7) == BISHOP
      b -= 1
    elsif (man & 7) == ROOK
      r -= 1
    else
      q -= 1
    end
    if q + r + b + n + pawns == 0
      return true
    end
    return pawns == 0 && q + r == 0 && b + n <= 1 && others == 0
  end

  # Gets the clock ready for a search from p.
  def self.clock_open(c, p, mater, left)
    wp = p.bb[WHITE | PAWN]
    bp = p.bb[BLACK | PAWN]
    pawns = wp | bp
    other = mater ^ WHITE
    helpers = count(p.bb[other] & ~p.bb[other | PAWN]) - 1
    depth = (left + 1) >> 1
    r = c.regions[mater >> 3]
    if !r.started
      region_start(r)
    end
    c.region = r
    if r.mater != mater || r.wp != wp || r.bp != bp || r.depth < depth
      region_open(r, wp, bp, mater, helpers, depth)
    elsif r.helpers != helpers
      r.helpers = helpers
      forget_places(r)
    end
    0.upto(1) do |i|
      white = i == 1
      own = white ? wp : bp
      enemies = white ? bp : wp
      enemy_pawn = white ? BLACK | PAWN : WHITE | PAWN
      worth = enemies != 0 && !dead_without(p, mater, enemy_pawn)
      c.pushes[i] = (white ? (own << 8) & ALL : own >> 8) & ~pawns & ALL
      c.pawns_hit[i] = white ? (((t2 = (own << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = own >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)
      c.prey[i] = worth ? enemies : 0
      c.pawn_takes[i] = (c.pawns_hit[i] & c.prey[i]) != 0
      QUEEN.upto(BISHOP) do |kind|
        man = (i << 3) | kind
        c.victim[man] = p.bb[man] != 0 && !dead_without(p, mater, man)
      end
    end
  end

  # ==== 11. The searches ====

  # The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  # to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  # met before, and where the static tests prove the side.
  DOMINO_PLIES = 3
  DOMINO_MOVES = 10
  DEEP_PLIES = 9
  DEEP_MOVES = 5000
  RULE_MOVES = 200000
  MAX_DEPTH = 48

  # What a proof rests on, or why there is none.
  MATERIAL = 0
  LOCK = 1
  DOMINO = 2
  STUCK = 3
  DEEP = 4
  RULES = 5
  MATE = 6
  HORIZON = 7
  BUDGET = 8
  NOTHING = 9
  REASON_NAMES = ["material", "lock", "domino", "stuck", "deep", "rules", "mate", "horizon", "budget", ""].freeze

  # The memory of the searches; one is enough for any number of them, one after another.
  class Search
    attr_accessor :position, :code, :seen, :flagged, :budget, :failure, :budgets, :failures, :dead, :drawn,
                  :use_drawn, :heed_drawn, :clock, :rule_position, :rule_seen, :rule_dead, :rule_targets,
                  :rule_from, :rule_flagged, :rule_budget, :rule_failure, :move_rule, :bounded, :moves

    def initialize
      @position = Position.new
      @code = Array.new(4, 0)   # of the position a search stands at
      @seen = PositionSet.new
      @flagged = 0   # one side: the search's budget left and why it failed
      @budget = 0
      @failure = 0
      @budgets = Array.new(2, 0)   # both sides at once: the same for each, and the sides whose search failed
      @failures = Array.new(2, 0)
      @dead = 0
      @drawn = PositionSet.new   # the positions where the repetition rule ends the game
      @use_drawn = false   # are there any; does the search running now stop at them
      @heed_drawn = false
      @clock = Clock.new
      @rule_position = Position.new   # the search under a move rule
      @rule_seen = PositionSet.new   # positions met, with their clocks; exits proven
      @rule_dead = PositionSet.new
      @rule_targets = Array.new(768, 0)
      @rule_from = Array.new(768, 0)
      @rule_flagged = 0
      @rule_budget = 0
      @rule_failure = 0
      @move_rule = 0
      @bounded = false   # no castling rights left
      @moves = 0   # the moves played for the last answer
    end
  end

  # The static tests that a move can change, asked after it while no en passant square stands.
  def self.tests_after(p, checked, kind, to, flags)
    capture = (p.board.getbyte(to) != 0 && (flags & FLAG_CASTLE) == 0) || (flags & FLAG_EN_PASSANT) != 0
    tests = capture || (flags & FLAG_PROMOTION) != 0 ? TEST_MATERIAL : 0
    if capture || kind == PAWN || p.en_passant != NO_SQUARE || checked
      tests |= TEST_LOCK
    end
    return tests
  end

  def self.fails(s, why)
    s.failure = why
    return false
  end

  def self.domino(s, depth, tests)
    p = s.position
    write_code(p, s.code, 0)
    if s.heed_drawn && set_has(s.drawn, s.code, 0)
      return true   # the repetition rule ends the game
    end
    if set_put(s.seen, s.code, 0, 0) >= 0
      return true   # met before: looked at there
    end
    if tests != 0 && static_tests(p, s.flagged == WHITE ? ASK_WHITE : ASK_BLACK, tests) != 0
      return true
    end
    if depth == 0
      stands = standing(p)
      if stands == PLAYING
        return fails(s, HORIZON)
      end
      return stands == MATED && p.side == s.flagged ? fails(s, MATE) : true
    end
    c = Context.new
    look(p, c)
    checked = c.checks > 0 && ((p.side == WHITE ? (((t2 = (p.bb[p.side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = p.bb[p.side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.bb[(p.side ^ WHITE) | PAWN]) != 0
    any = false
    own = p.bb[p.side] & ~stuck_pawns(p)
    while own != 0
      from = (((own & -own).bit_length) - 1)
      kind = p.board.getbyte(from) & 7
      targets = targets_of(p, from, c)
      own &= own - 1
      if targets != 0
        any = true
      end
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        flags = flags_of(p, kind, from, to)
        choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1
        next_ = tests_after(p, checked, kind, to, flags)
        targets &= targets - 1
        0.upto(choices - 1) do |i|
          if s.budget <= 0
            return fails(s, BUDGET)
          end
          s.budget -= 1
          undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i])
          ok = domino(s, depth - 1, p.en_passant == NO_SQUARE ? next_ : 0)
          unmake(p, undo)
          if !ok
            return false
          end
        end
      end
    end
    return !any && p.side == s.flagged && c.checks > 0 ? fails(s, MATE) : true
  end

  # The search from s.position for one side; the static tests have been asked there. True when it is proven. The position
  # stands as before when it is done.
  def self.run(s, flagged, plies, budget)
    set_clear(s.seen)
    s.flagged = flagged
    s.budget = budget
    s.failure = NOTHING
    return domino(s, plies, 0)
  end

  # Both sides' searches in one walk. They play the same moves in the same order; each side pays its own budget and
  # keeps its own record of the positions met (two bits of one tag), and stops where its own search would.
  def self.fail_both(s, sides, why)
    m = sides & ~s.dead
    if (m & ASK_WHITE) != 0
      s.failures[0] = why
    end
    if (m & ASK_BLACK) != 0
      s.failures[1] = why
    end
    s.dead |= m
  end

  # One more move for the sides in live: those that can pay for it.
  def self.pay(s, live)
    spent = 0
    0.upto(1) do |i|
      if ((live >> i) & 1) == 0
        next
      end
      if s.budgets[i] <= 0
        spent |= 1 << i
      else
        s.budgets[i] -= 1
      end
    end
    if spent != 0
      fail_both(s, spent, BUDGET)
    end
    return live & ~spent
  end

  def self.domino_both(s, depth, live, tests)
    p = s.position
    write_code(p, s.code, 0)
    met = set_put(s.seen, s.code, 0, live)
    if met >= 0
      live &= ~met
      if live == 0
        return
      end
      set_tag(s.seen, s.code, 0, met | live)
    end
    if tests != 0
      live &= ~static_tests(p, live, tests)
    end
    if live == 0
      return
    end
    mated = p.side == WHITE ? ASK_WHITE : ASK_BLACK
    if depth == 0
      stands = standing(p)
      if stands == PLAYING
        fail_both(s, live, HORIZON)
      elsif stands == MATED
        fail_both(s, live & mated, MATE)
      end
      return
    end
    c = Context.new
    look(p, c)
    checked = c.checks > 0 && ((p.side == WHITE ? (((t2 = (p.bb[p.side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = p.bb[p.side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.bb[(p.side ^ WHITE) | PAWN]) != 0
    any = false
    own = p.bb[p.side] & ~stuck_pawns(p)
    while own != 0
      from = (((own & -own).bit_length) - 1)
      kind = p.board.getbyte(from) & 7
      targets = targets_of(p, from, c)
      own &= own - 1
      if targets != 0
        any = true
      end
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        flags = flags_of(p, kind, from, to)
        choices = (flags & FLAG_PROMOTION) != 0 ? 4 : 1
        next_ = tests_after(p, checked, kind, to, flags)
        targets &= targets - 1
        0.upto(choices - 1) do |i|
          live = pay(s, live)
          if live == 0
            return
          end
          undo = make(p, from | (to << 6) | (flags << 12), PROMOTIONS[i])
          domino_both(s, depth - 1, live, p.en_passant == NO_SQUARE ? next_ : 0)
          unmake(p, undo)
          live &= ~s.dead
          if live == 0
            return
          end
        end
      end
    end
    if !any && c.checks > 0
      fail_both(s, live & mated, MATE)
    end
  end

  # Of the sides in ask, those the searches from p prove.
  def self.run_both(s, p, ask, plies, budget)
    copy_position(s.position, p)
    if ask == ASK_WHITE || ask == ASK_BLACK
      proven = run(s, ask == ASK_WHITE ? WHITE : BLACK, plies, budget)
      s.failures[ask >> 1] = s.failure
      return proven ? ask : 0
    end
    set_clear(s.seen)
    s.budgets[0] = budget
    s.budgets[1] = budget
    s.failures[0] = NOTHING
    s.failures[1] = NOTHING
    s.dead = 0
    domino_both(s, plies, ask, 0)
    return ask & ~s.dead
  end

  # The ladder without the rules at an exit of the search under a move rule; its moves are paid from that budget.
  def self.exit_is_dead(s)
    p = s.rule_position
    flagged = s.rule_flagged
    write_code(p, s.code, 0)
    if set_has(s.rule_dead, s.code, 0)
      return true
    end
    proven = static_tests(p, flagged == WHITE ? ASK_WHITE : ASK_BLACK, TEST_BOTH) != 0 || stalemated_side(p, flagged)
    if !proven
      copy_position(s.position, p)
      proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
      s.rule_budget -= DOMINO_MOVES - s.budget
      if !proven && s.failure != MATE
        proven = p.side == flagged && every_move_sticks(p.bb, flagged, p.castling, p.en_passant, false, true)
        if !proven
          proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
          s.rule_budget -= DEEP_MOVES - s.budget
        end
      end
    end
    if !proven
      return false
    end
    write_code(p, s.code, 0)
    set_put(s.rule_dead, s.code, 0, 0)
    return true
  end

  # Plays a move in the search under a move rule: does it lead to a mate, to an exit that is not dead, or out of the budget?
  def self.rule_move(s, ply, move, is_exit)
    p = s.rule_position
    choices = ((move >> 12) & FLAG_PROMOTION) != 0 ? 4 : 1
    0.upto(choices - 1) do |i|
      if s.rule_budget <= 0
        s.rule_failure = BUDGET
        return true
      end
      s.rule_budget -= 1
      undo = make(p, move, PROMOTIONS[i])
      hit = false
      if p.side == s.rule_flagged && in_check(p) && standing(p) == MATED
        s.rule_failure = MATE
        hit = true
      elsif !is_exit
        hit = rule_hits(s, ply + 1)
      elsif !exit_is_dead(s)
        s.rule_failure = HORIZON
        hit = true
      end
      unmake(p, undo)
      if hit
        return true
      end
    end
    return false
  end

  # The search under a move rule: depth first through the region, the exits of each position first, cut where the
  # rule or repetition ends the game and where the clock's bound says that nothing can come in time.
  def self.rule_hits(s, ply)
    p = s.rule_position
    write_code(p, s.code, 0)
    if s.use_drawn && set_has(s.drawn, s.code, 0)
      return false
    end
    met = set_put(s.rule_seen, s.code, 0, p.halfmove)
    if met >= 0   # met before: again only with a lower clock
      if met <= p.halfmove
        return false
      end
      set_tag(s.rule_seen, s.code, 0, p.halfmove)
    end
    left = s.move_rule - p.halfmove
    if left <= 0
      return false
    end
    if s.bounded && !in_time(s.clock, p, left)
      return false
    end
    c = Context.new
    look(p, c)
    n = 16 * ply
    own = p.bb[p.side] & ~stuck_pawns(p)
    enemies = p.bb[p.side ^ WHITE]
    while own != 0
      from = (((own & -own).bit_length) - 1)
      own &= own - 1
      s.rule_from[n] = from
      s.rule_targets[n] = targets_of(p, from, c)
      n += 1
    end
    (16 * ply).upto(n - 1) do |i|
      from = s.rule_from[i]
      kind = p.board.getbyte(from) & 7
      targets = kind == PAWN ? s.rule_targets[i] : s.rule_targets[i] & enemies
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        targets &= targets - 1
        if rule_move(s, ply, from | (to << 6) | (flags_of(p, kind, from, to) << 12), true)
          return true
        end
      end
    end
    (16 * ply).upto(n - 1) do |i|
      from = s.rule_from[i]
      kind = p.board.getbyte(from) & 7
      targets = kind == PAWN ? 0 : s.rule_targets[i] & ~enemies
      while targets != 0
        to = (((targets & -targets).bit_length) - 1)
        targets &= targets - 1
        if rule_move(s, ply, from | (to << 6) | (flags_of(p, kind, from, to) << 12), false)
          return true
        end
      end
    end
    return false
  end

  # The searches again under the rules, for a side they left open without them (first: why the first one failed). True
  # when it is proven; otherwise s.failure says why. Their moves are added to s.moves.
  def self.run_rules(s, p, flagged, move_rule, first)
    proven = false
    if move_rule > 0 && p.halfmove + MAX_LEFT >= move_rule
      stands = standing(p)
      copy_position(s.rule_position, p)
      set_clear(s.rule_seen)
      set_clear(s.rule_dead)
      s.rule_flagged = flagged
      s.rule_budget = RULE_MOVES
      s.rule_failure = NOTHING
      s.move_rule = move_rule
      s.bounded = p.castling == 0
      if stands != PLAYING
        proven = p.side != flagged || stands == STALEMATED
        if !proven
          s.rule_failure = MATE
        end
      else
        clock_open(s.clock, p, flagged ^ WHITE, move_rule - p.halfmove)
        proven = !rule_hits(s, 0)
      end
      s.moves += RULE_MOVES - (s.rule_budget > 0 ? s.rule_budget : 0)
      s.failure = s.rule_failure
    elsif s.use_drawn
      budget = first == MATE ? DOMINO_MOVES : DEEP_MOVES
      copy_position(s.position, p)
      s.heed_drawn = true
      proven = run(s, flagged, DEEP_PLIES, budget)
      s.heed_drawn = false
      s.moves += budget - s.budget
    end
    return proven
  end

  # ==== 12. The ladder ====

  # An answer: can the side never be mated, what that rests on or why there is no proof, and the moves the searches played.
  class Proof
    attr_accessor :proven, :reason, :moves

    def initialize
      @proven = false
      @reason = 0
      @moves = 0
    end
  end

  def self.answer(s, proven, reason)
    a = Proof.new
    a.proven = proven
    a.reason = reason
    a.moves = s.moves
    return a
  end

  # Can White (white = true) or Black never be mated from p, whatever legal moves are played?
  def self.cannot_be_mated(s, p, white, move_rule)
    flagged = white ? WHITE : BLACK
    s.moves = 0
    if material_test(p, flagged)
      return answer(s, true, MATERIAL)
    end
    if lock_test(p, flagged == WHITE ? ASK_WHITE : ASK_BLACK) != 0
      return answer(s, true, LOCK)
    end
    if stalemated_side(p, flagged)
      return answer(s, true, LOCK)
    end
    copy_position(s.position, p)
    proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if proven
      return answer(s, true, DOMINO)
    end
    first = s.failure
    if first != MATE
      if p.side == flagged && every_move_sticks(p.bb, flagged, p.castling, p.en_passant, false, true)
        return answer(s, true, STUCK)
      end
      proven = run(s, flagged, DEEP_PLIES, DEEP_MOVES)
      s.moves += DEEP_MOVES - s.budget
      if proven
        return answer(s, true, DEEP)
      end
    end
    s.use_drawn = false
    proven = run_rules(s, p, flagged, move_rule, first)
    if proven
      return answer(s, true, RULES)
    end
    return answer(s, false, s.failure)
  end

  # ==== 13. Reading a FEN ====

  # Why a FEN is refused; 0: it is read.
  READ = 0
  SYNTAX = 1
  KINGS = 2
  PAWN_RANK = 3
  OPPONENT_IN_CHECK = 4
  PAWNS = 5
  PIECES = 6
  PROMOTED = 7
  CAPTURES = 8
  CHECKS = 9
  FEN_ERRORS = [
    "", "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces", "promo", "captures", "checks"
  ].freeze

  # Puts a man (or 0) on a square and returns the one that was there.
  def self.put(p, sq, man)
    before = p.board.getbyte(sq)
    if before != 0
      p.bb[before] ^= (1 << sq) & ALL
      p.bb[before & WHITE] ^= (1 << sq) & ALL
    end
    if man != 0
      p.bb[man] |= (1 << sq) & ALL
      p.bb[man & WHITE] |= (1 << sq) & ALL
    end
    p.board.setbyte(sq, man)
    return before
  end

  def self.material_problem(p)
    0.upto(1) do |i|
      us = i == 0 ? WHITE : BLACK
      pawns = count(p.bb[us | PAWN])
      bishops = p.bb[us | BISHOP]
      extra = ((t33 = count(p.bb[us | QUEEN])) > 1 ? t33 - 1 : 0) + ((t34 = count(p.bb[us | ROOK])) > 2 ? t34 - 2 : 0) + ((t35 = count(p.bb[us | KNIGHT])) > 2 ? t35 - 2 : 0) + ((t36 = count(bishops & DARK_SQUARES)) > 1 ? t36 - 1 : 0) + ((t37 = count(bishops & 0x55AA55AA55AA55AA)) > 1 ? t37 - 1 : 0)
      if pawns > 8
        return PAWNS
      end
      if count(p.bb[us]) > 16
        return PIECES
      end
      if extra > 8 - pawns
        return PROMOTED
      end
    end
    fewest = Array.new(9, 0)   # [j]: the fewest file changes for the pawns so far, from the first j starting files
    0.upto(1) do |i|
      us = i == 0 ? WHITE : BLACK
      pawns = p.bb[us | PAWN]
      pawn_file = FILE_A
      if ((fill_north(pawns, ALL) << 8) & pawns) == 0
        next   # no two on one file: each may have stayed on its own
      end
      0.upto(8) do |j|
        fewest[j] = 0
      end
      0.upto(7) do |file|
        n = count(pawns & pawn_file)
        pawn_file = (pawn_file << 1) & ALL
        0.upto(n - 1) do |_one|
          left = fewest[0]
          fewest[0] = 99
          1.upto(8) do |j|
            away = file > j - 1 ? file - (j - 1) : j - 1 - file
            here = left + away
            left = fewest[j]
            fewest[j] = here < fewest[j - 1] ? here : fewest[j - 1]
          end
        end
      end
      if fewest[8] > 16 - count(p.bb[us ^ WHITE])
        return CAPTURES
      end
    end
    return READ
  end

  # The men that check the king on `king`, of colour by.
  def self.checkers(p, king, by)
    occ = p.bb[WHITE] | p.bb[BLACK]
    queens = p.bb[by | QUEEN]
    return ((by == WHITE ? BLACK_PAWN_FROM[king] : WHITE_PAWN_FROM[king]) & p.bb[by | PAWN]) | (KNIGHT_FROM[king] & p.bb[by | KNIGHT]) | (ROOK_FROM[king][occ & ROOK_MASK[king]] & (p.bb[by | ROOK] | queens)) | (BISHOP_FROM[king][occ & BISHOP_MASK[king]] & (p.bb[by | BISHOP] | queens))
  end

  # Would the king of the side to move be out of check with man_a on a, man_b on b and (c >= 0) man_c on c?
  def self.safe_with(p, a, man_a, b, man_b, c, man_c)
    old_a = put(p, a, man_a)
    old_b = put(p, b, man_b)
    old_c = c >= 0 ? put(p, c, man_c) : 0
    safe = !in_check(p)
    if c >= 0
      put(p, c, old_c)
    end
    put(p, b, old_b)
    put(p, a, old_a)
    return safe
  end

  # Would a move of the man on s that filled the squares `filled` take every check of `checking` away?
  def self.answers_all(king, checking, s, filled)
    rest = checking & ~((1 << s) & ALL)
    while rest != 0
      if (BETWEEN[(king << 6) | (((rest & -rest).bit_length) - 1)] & filled) == 0
        return false
      end
      rest &= rest - 1
    end
    return true
  end

  # Did the check on the side to move come from a last move? True when some move of the other side, the mover, made
  # back, leaves the king out of check. en_passant: only the two-square advance it records; quiet: only moves that leave
  # the halfmove clock running.
  def self.check_explained(p, en_passant, quiet)
    side = p.side
    mover = side ^ WHITE
    king = lsb(p.bb[side | KING])
    white = mover == WHITE
    up = white ? 8 : -8
    first = white ? 0 : 7
    if en_passant != NO_SQUARE
      return safe_with(p, en_passant - up, mover | PAWN, en_passant + up, 0, -1, 0)
    end
    checking = checkers(p, king, mover)
    all = p.bb[mover]
    empty = (p.bb[WHITE] | p.bb[BLACK]) ^ ALL
    # what the last move can have taken (any man blocks a line as a knight does), a pawn taken en passant, and a
    # pawn that promoted: each only if one is missing
    missing = count(p.bb[side]) < 16
    passant = missing && count(p.bb[side | PAWN]) < 8
    promoted = count(p.bb[mover | PAWN]) < 8
    taken = missing && !quiet ? side | KNIGHT : 0
    while all != 0
      s = (((all & -all).bit_length) - 1)
      man = p.board.getbyte(s)
      kind = man & 7
      file = s & 7
      rank = white ? s >> 3 : 7 - (s >> 3)
      one = s - up
      all &= all - 1
      if !quiet && (kind == PAWN ? rank >= 2 : promoted && kind != KING && rank == 7)   # a pawn's advance or capture
        free = (empty & (1 << one)) != 0
        if free && answers_all(king, checking, s, (1 << one) & ALL) && safe_with(p, one, mover | PAWN, s, 0, -1, 0)
          return true
        end
        if free && kind == PAWN && rank == 3 && (empty & (1 << (one - up))) != 0 && answers_all(king, checking, s, (1 << (one - up)) & ALL) && safe_with(p, one - up, mover | PAWN, s, 0, -1, 0)
          return true
        end
        -1.step(1, 2) do |side_step|
          x = one + side_step
          if file + side_step < 0 || file + side_step > 7 || (empty & (1 << x)) == 0
            next
          end
          if taken != 0 && answers_all(king, checking, s, (1 << x) & ALL) && safe_with(p, x, mover | PAWN, s, taken, -1, 0)
            return true
          end
          if kind == PAWN && passant && rank == 5 && free && answers_all(king, checking, s, ((1 << x) | (1 << one)) & ALL) && safe_with(p, x, mover | PAWN, s, 0, one, side | PAWN)
            return true
          end
        end
      end
      if kind == PAWN
        next
      end
      from = KING_FROM[s]   # a piece's move
      if kind == KNIGHT
        from = KNIGHT_FROM[s]
      end
      if kind == BISHOP
        from = BISHOP_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[s]]
      end
      if kind == ROOK
        from = ROOK_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[s]]
      end
      if kind == QUEEN
        from = ROOK_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & ROOK_MASK[s]] | BISHOP_FROM[s][(p.bb[WHITE] | p.bb[BLACK]) & BISHOP_MASK[s]]
      end
      from &= empty
      while from != 0
        x = (((from & -from).bit_length) - 1)
        from &= from - 1
        if answers_all(king, checking, s, (1 << x) & ALL) && safe_with(p, x, man, s, taken, -1, 0)
          return true
        end
      end
      if kind == KING && rank == 0 && (file == 2 || file == 6)   # castling, from any two files
        rook = file == 6 ? s - 1 : s + 1
        if p.board.getbyte(rook) != (mover | ROOK)
          next
        end
        1.upto(6) do |king_file|
          0.upto(7) do |rook_file|
            a = 8 * first + king_file
            b = 8 * first + rook_file
            if rook_file == king_file || (file == 6) != (rook_file > king_file)
              next
            end
            if (((1 << a) | (1 << b)) & ~((empty | (1 << s) | (1 << rook)) & ALL) & ALL) != 0
              next
            end
            if !answers_all(king, checking, rook, ((1 << a) | (1 << b)) & ALL)
              next
            end
            put(p, s, 0)
            put(p, rook, 0)
            put(p, a, man)
            put(p, b, mover | ROOK)
            safe = !in_check(p)
            put(p, a, 0)
            put(p, b, 0)
            put(p, s, man)
            put(p, rook, mover | ROOK)
            if safe
              return true
            end
          end
        end
      end
    end
    return false
  end

  # A letter of a FEN: the man it stands for, or 0.
  def self.man_of(letter)
    small = letter | 32
    colour = letter == small ? BLACK : WHITE
    if small == 112
      return colour | PAWN
    end
    if small == 110
      return colour | KNIGHT
    end
    if small == 98
      return colour | BISHOP
    end
    if small == 114
      return colour | ROOK
    end
    if small == 113
      return colour | QUEEN
    end
    if small == 107
      return colour | KING
    end
    return 0
  end

  # The castling rights: KQkq (the outermost rook on that side of the king) or the files of the rooks (HAha). A right the
  # board does not allow is dropped, and so is one whose king or rook stands on another file than the rights before it
  # have given: both colours start alike.
  def self.read_castling(p, text, from, to)
    king_file = -1
    rook_files = Array.new(2, 0)
    rook_files[0] = -1
    rook_files[1] = -1
    p.castling = 0
    from.upto(to - 1) do |i|
      letter = text[i] | 32
      white = letter != text[i]
      us = white ? WHITE : BLACK
      first = white ? 0 : 56
      king = lsb(p.bb[us | KING]) - first
      file = -1
      if text[i] == 45 || king < 0 || king > 7
        next
      end
      rooks = p.bb[us | ROOK]
      if letter == 107
        (king + 1).upto(7) do |f|
          if (rooks & (1 << (first + f))) != 0
            file = f
          end
        end
      elsif letter == 113
        (king - 1).downto(0) do |f|
          if (rooks & (1 << (first + f))) != 0
            file = f
          end
        end
      elsif letter >= 97 && letter <= 104 && (rooks & (1 << (first + letter - 97))) != 0
        file = letter - 97
      end
      if file < 0
        next
      end
      wing = file > king ? 0 : 1
      if (king_file >= 0 && king_file != king) || (rook_files[wing] >= 0 && rook_files[wing] != file)
        next
      end
      king_file = king
      rook_files[wing] = file
      right = (white ? 0 : 2) + wing
      p.castling |= 1 << right
      p.castling_rook[right] = first + file
    end
    0.upto(63) do |sq|
      p.rights_at[sq] = 0
    end
    if king_file >= 0
      p.rights_at[king_file] = 3
      p.rights_at[56 + king_file] = 12
    end
    0.upto(1) do |wing|
      if rook_files[wing] < 0
        next
      end
      p.rights_at[rook_files[wing]] = 1 << wing
      p.rights_at[56 + rook_files[wing]] = 4 << wing
    end
  end

  # A number, at most 9999, or -1 when something else than a digit is in it.
  def self.read_number(text, from, to)
    n = 0
    if to == from + 1 && text[from] == 45
      return 0
    end
    from.upto(to - 1) do |i|
      if text[i] < 48 || text[i] > 57
        return -1
      end
      n = 10 * n + (text[i] - 48)
      if n > 9999
        n = 9999
      end
    end
    return n
  end

  def self.castling_letter(letter)
    small = letter | 32
    return (small >= 97 && small <= 104) || small == 107 || small == 113
  end

  # Reads the n bytes of a FEN. Strict refuses what no game can reach; READ or why it is refused.
  def self.read_fen_bytes(p, text, n, strict)
    start = Array.new(6, 0)
    end_ = Array.new(6, 0)
    fields = 0
    i = 0
    0.upto(5) do |f|   # the fields; those after the side to move may be missing
      start[f] = 0
      end_[f] = 0
    end
    while i < n && fields < 6
      while i < n && (text[i] == 32 || (text[i] >= 9 && text[i] <= 13))
        i += 1
      end
      if i == n
        break
      end
      start[fields] = i
      while i < n && text[i] != 32 && (text[i] < 9 || text[i] > 13)
        i += 1
      end
      end_[fields] = i
      fields += 1
    end
    if fields < 2
      return SYNTAX
    end
    # the board
    0.upto(15) do |k|
      p.bb[k] = 0
    end
    0.upto(63) do |sq|
      p.board.setbyte(sq, 0)
    end
    rank = 7
    file = 0
    (start[0]).upto(end_[0] - 1) do |k|
      letter = text[k]
      if letter == 47
        if file != 8 || rank == 0
          return SYNTAX
        end
        rank -= 1
        file = 0
      elsif letter >= 49 && letter <= 56
        file += letter - 48
      else
        man = man_of(letter)
        if man == 0 || file > 7
          return SYNTAX
        end
        put(p, 8 * rank + file, man)
        file += 1
      end
    end
    if file != 8 || rank != 0
      return SYNTAX
    end
    # the other fields
    if end_[1] - start[1] != 1 || (text[start[1]] != 119 && text[start[1]] != 98)
      return SYNTAX
    end
    white = text[start[1]] == 119
    rights = end_[2] - start[2] > 1 || (fields > 2 && text[start[2]] != 45)
    if rights
      (start[2]).upto(end_[2] - 1) do |k|
        if !castling_letter(text[k])
          return SYNTAX
        end
      end
    end
    square = NO_SQUARE
    if end_[3] - start[3] == 2
      f = text[start[3]] - 97
      r = text[start[3] + 1] - 49
      if !(f >= 0 && f < 8 && r >= 0 && r < 8)
        return SYNTAX
      end
      square = 8 * r + f
    elsif fields > 3 && (end_[3] - start[3] != 1 || text[start[3]] != 45)
      return SYNTAX
    end
    p.side = white ? WHITE : BLACK
    p.en_passant = NO_SQUARE
    p.halfmove = read_number(text, start[4], end_[4])
    if p.halfmove < 0 || read_number(text, start[5], end_[5]) < 0
      return SYNTAX
    end
    if count(p.bb[WHITE | KING]) != 1 || count(p.bb[BLACK | KING]) != 1
      return KINGS
    end
    if ((p.bb[WHITE | PAWN] | p.bb[BLACK | PAWN]) & (RANK_1 | RANK_8)) != 0
      return PAWN_RANK
    end
    read_castling(p, text, start[2], end_[2])
    # the en passant square stands only behind a pawn that has just advanced two squares
    up = white ? 8 : -8
    if square != NO_SQUARE
      stands = (square >> 3) == (white ? 5 : 2) && p.halfmove == 0 && p.board.getbyte(square) == 0
      if !stands || p.board.getbyte(square + up) != 0 || p.board.getbyte(square - up) != ((p.side ^ WHITE) | PAWN)
        square = NO_SQUARE
      end
    end
    if attacked_by(p, lsb(p.bb[(p.side ^ WHITE) | KING]), p.side, p.bb[WHITE] | p.bb[BLACK])
      return OPPONENT_IN_CHECK
    end
    if strict
      problem = material_problem(p)
      if problem != READ
        return problem
      end
      if square != NO_SQUARE && !check_explained(p, square, false)
        square = NO_SQUARE
      end
      if square == NO_SQUARE && in_check(p) && (p.halfmove == 0 || !check_explained(p, NO_SQUARE, true))
        if !check_explained(p, NO_SQUARE, false)
          return CHECKS
        end
        p.halfmove = 0   # only a capture or a pawn move gives this check: the clock starts again
      end
    end
    if square != NO_SQUARE && can_capture_en_passant(p, square)
      p.en_passant = square
    end
    return READ
  end

  # ==== 14. A game ====

  # How a game stands.
  ONGOING = 0
  WHITE_MATES = 1
  BLACK_MATES = 2
  STALEMATE = 3
  SEVENTY_FIVE_MOVES = 4
  FIVEFOLD = 5
  DEAD_POSITION = 6
  WHITE_ON_TIME = 7
  BLACK_ON_TIME = 8
  WHITE_BY_RESIGNATION = 9
  BLACK_BY_RESIGNATION = 10
  DRAW_ON_TIME = 11
  DRAW_ON_RESIGNATION = 12
  FIFTY_MOVES = 13
  THREEFOLD = 14
  RESULT_NAMES = [
    "ongoing", "white checkmates", "black checkmates", "stalemate", "75-move rule", "fivefold repetition",
    "dead position", "white wins on time", "black wins on time", "white wins by resignation",
    "black wins by resignation", "draw on time", "draw on resignation", "50-move rule", "threefold repetition"
  ].freeze
  MAX_HISTORY = 160

  # A game from a position. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  class Game
    attr_accessor :position, :result, :ply, :repetitions, :white_down_at, :black_down_at, :fifty_moves,
                  :threefold, :history, :length, :passant_before, :check_before, :search

    def initialize
      @position = Position.new
      @result = 0   # ONGOING until the game ends
      @ply = 0   # plies played
      @repetitions = 0   # how many times the position has occurred
      @white_down_at = 0   # the ply at which each side was proven unable to mate, or -1
      @black_down_at = 0
      @fifty_moves = false   # the rules it ends at by itself
      @threefold = false
      @history = Array.new(640, 0)   # the codes of the positions since the last capture or pawn move
      @length = 0
      @passant_before = false   # of the position before: did an en passant capture stand, a pawn's check?
      @check_before = false
      @search = Search.new
    end
  end

  # The positions before this one that need to come only once more for the game to end.
  def self.find_drawn(g, repetition)
    s = g.search
    n = g.length - 1
    s.use_drawn = false
    if n < 4 * (repetition - 2) + 1
      return   # a position comes back at the earliest 4 plies later
    end
    set_clear(s.drawn)
    0.upto(n - 1) do |i|
      times = 0
      i.step(n - 1, 2) do |j|
        if same_code(g.history, WORDS * i, WORDS * j)
          times += 1
        end
      end
      if times >= repetition - 1 && set_put(s.drawn, g.history, WORDS * i, 0) < 0
        s.use_drawn = true
      end
    end
  end

  # Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
  def self.lower_flags(g, tests)
    p = g.position
    s = g.search
    ask = (g.black_down_at < 0 ? ASK_WHITE : 0) | (g.white_down_at < 0 ? ASK_BLACK : 0)
    if ask == 0
      return
    end
    proven = tests != 0 ? static_tests(p, ask, tests) : 0
    proven = stalemated_sides(p, ask, proven)
    if (ask & ~proven) != 0
      open = ask & ~proven
      proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
      first = Array.new(2, 0)
      deep = 0
      me = p.side == WHITE ? ASK_WHITE : ASK_BLACK
      0.upto(1) do |i|
        first[i] = s.failures[i]
        if (open & ~proven & (1 << i)) != 0 && first[i] != MATE
          deep |= 1 << i
        end
      end
      if (deep & me) != 0 && p.side == p.side && every_move_sticks(p.bb, p.side, p.castling, p.en_passant, false, true)
        proven |= me
        deep &= ~me
      end
      if deep != 0
        proven |= run_both(s, p, deep, DEEP_PLIES, DEEP_MOVES)
      end
      if (ask & ~proven) != 0
        find_drawn(g, g.threefold ? 3 : 5)
        0.upto(1) do |i|
          if (ask & ~proven & (1 << i)) != 0 && run_rules(s, p, i == 0 ? WHITE : BLACK, g.fifty_moves ? 100 : 150, first[i])
            proven |= 1 << i
          end
        end
      end
    end
    if (proven & ASK_BLACK) != 0
      g.white_down_at = g.ply
    end
    if (proven & ASK_WHITE) != 0
      g.black_down_at = g.ply
    end
  end

  # How the game stands now: checkmate and stalemate first, then the move rule, repetition, and last a dead position.
  def self.judge(g, tests)
    p = g.position
    stands = standing(p)
    if stands != PLAYING
      g.result = stands == STALEMATED ? STALEMATE : p.side == WHITE ? BLACK_MATES : WHITE_MATES
      return
    end
    lower_flags(g, tests)
    if p.halfmove >= (g.fifty_moves ? 100 : 150)
      g.result = g.fifty_moves ? FIFTY_MOVES : SEVENTY_FIVE_MOVES
    elsif g.repetitions >= (g.threefold ? 3 : 5)
      g.result = g.threefold ? THREEFOLD : FIVEFOLD
    elsif g.white_down_at >= 0 && g.black_down_at >= 0
      g.result = DEAD_POSITION
    end
    g.passant_before = p.en_passant != NO_SQUARE
    g.check_before = ((p.side == WHITE ? (((t2 = (p.bb[p.side | KING] << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t2 >> 1) & 0x7F7F7F7F7F7F7F7F) : (((t3 = p.bb[p.side | KING] >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t3 >> 1) & 0x7F7F7F7F7F7F7F7F)) & p.bb[(p.side ^ WHITE) | PAWN]) != 0
  end

  def self.game_open(g, p, fifty_moves, threefold)
    copy_position(g.position, p)
    g.result = ONGOING
    g.ply = 0
    g.repetitions = 1
    g.white_down_at = -1
    g.black_down_at = -1
    g.fifty_moves = fifty_moves
    g.threefold = threefold
    g.length = 1
    write_code(p, g.history, 0)
    judge(g, TEST_BOTH)
  end

  # Plays a move (promotion: the kind a pawn becomes on the last rank, otherwise 0) and brings the result up to date;
  # false when it is not legal or the game is over.
  def self.game_play(g, from, to, promotion)
    p = g.position
    if g.result != ONGOING || from < 0 || from > 63 || to < 0 || to > 63
      return false
    end
    if (p.bb[p.side] & (1 << from)) == 0
      return false
    end
    c = Context.new
    look(p, c)
    if (targets_of(p, from, c) & (1 << to)) == 0
      return false
    end
    flags = flags_of(p, p.board.getbyte(from) & 7, from, to)
    promotes = (flags & FLAG_PROMOTION) != 0
    if promotes != (promotion != 0) || (promotes && promotion != QUEEN && promotion != ROOK && promotion != BISHOP && promotion != KNIGHT)
      return false
    end
    make(p, from | (to << 6) | (flags << 12), promotion)
    g.ply += 1
    # a position before a capture or a pawn move can never come back
    if p.halfmove == 0
      g.length = 0
    end
    if g.length == MAX_HISTORY
      WORDS.upto(MAX_HISTORY * WORDS - 1) do |i|
        g.history[i - WORDS] = g.history[i]
      end
      g.length -= 1
    end
    now = WORDS * g.length
    write_code(p, g.history, now)
    g.length += 1
    g.repetitions = 1
    (now - 2 * WORDS).step(0, -8) do |i|
      if same_code(g.history, i, now)
        g.repetitions += 1
      end
    end
    tests = p.halfmove == 0 ? TEST_BOTH : g.passant_before || g.check_before ? TEST_LOCK : 0
    judge(g, p.en_passant != NO_SQUARE ? 0 : tests)
    return true
  end

  # May the player to move claim a draw (the 50-move rule or threefold repetition)?
  def self.game_can_claim(g)
    return g.result == ONGOING && (g.position.halfmove >= 100 || g.repetitions >= 3)
  end

  # The result if the flag of White (white = true) or Black falls now, or that side resigns.
  def self.game_verdict(g, white, resigns)
    if g.result != ONGOING
      return g.result
    end
    if (white ? g.black_down_at : g.white_down_at) >= 0
      return resigns ? DRAW_ON_RESIGNATION : DRAW_ON_TIME
    end
    if white
      return resigns ? BLACK_BY_RESIGNATION : BLACK_ON_TIME
    end
    return resigns ? WHITE_BY_RESIGNATION : WHITE_ON_TIME
  end

  # ==== 15. The rest of the interface ====

  # Reads a FEN. Raises ArgumentError with the reason: "syntax", "kings", "pawnrank", "oppcheck", "pawns", "pieces",
  # "promo", "captures" or "checks" (the last five only when strict).
  def self.read_fen(fen, strict: true)
    p = Position.new
    text = fen.bytes
    why = read_fen_bytes(p, text, text.size, strict)
    raise ArgumentError, FEN_ERRORS[why] if why != READ

    p
  end

  # Starts a game. It ends by itself at the 75-move rule and at fivefold repetition, or at the 50-move rule with
  # fifty_moves and at threefold repetition with threefold; and at a dead position.
  def self.new_game(p, fifty_moves: false, threefold: false)
    g = Game.new
    game_open(g, p, fifty_moves, threefold)
    g
  end
end
