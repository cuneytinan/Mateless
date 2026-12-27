# frozen_string_literal: false

# Mateless's arbiter: can this side still be mated? On the standard library only; see ../README.md.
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

  # A set of positions, each with a small tag.
  class PositionSet < Hash
  end

  def self.set_start(_set); end

  def self.set_clear(s)
    s.clear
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
    attr_accessor :wp, :bp, :wk, :bk, :wb, :bb, :w_twin, :b_twin

    def initialize
      @wp = 0
      @bp = 0
      @wk = 0
      @bk = 0
      @wb = 0
      @bb = 0
      @w_twin = 0
      @b_twin = 0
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

  def self.take_census(b, c)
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

  # One pass of the lock detector: walls -> fixed pawns -> the kings' reaches -> the squares they take on
  # -> walls, until nothing changes; then the pawns' cones and the bishops' reaches, once. False when the
  # structure leaks whichever side is asked about, otherwise the sets the net reads.
  def self.lock_level(c, out)
    wp = c.wp
    bp = c.bp
    if (((t10 = fill_north(wp, (bp & ~c.wk) ^ ALL)) & RANK_8) | ((t11 = fill_south(bp, (wp & ~c.bk) ^ ALL)) & RANK_1) | (((((t10 << 1) & 0xFEFEFEFEFEFEFEFE) | ((t10 >> 1) & 0x7F7F7F7F7F7F7F7F)) << 8) & t11)) != 0
      return false
    end
    w_fixed = wp
    b_fixed = bp
    w_king = c.wk
    b_king = c.bk
    w_take = c.wk
    b_take = c.bk
    w_wall = ALL
    b_wall = ALL
    changed = true
    while changed
      w_wall_before = w_wall
      b_wall_before = b_wall
      w_wall = wp & ~b_take
      b_wall = bp & ~w_take
      wf = w_fixed & w_wall & ((b_wall | w_fixed) >> 8)
      bf = b_fixed & b_wall & ((w_wall | b_fixed) << 8)
      if w_wall == w_wall_before && b_wall == b_wall_before && wf == w_fixed && bf == b_fixed
        break
      end
      w = w_king
      b = b_king
      w_open = (wf | (((t12 = bf >> 8) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t12 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
      b_open = (bf | (((t13 = (wf << 8) & ALL) << 1) & 0xFEFEFEFEFEFEFEFE) | ((t13 >> 1) & 0x7F7F7F7F7F7F7F7F)) ^ ALL
      w = fill_king(w, w_open)
      b = fill_king(b, b_open)
      bt = (t14 = b_take | b) | (fill_south(t14 & ~b_wall, b_wall ^ ALL) >> 8)
      wt = ((t15 = w_take | w) | (fill_north(t15 & ~w_wall, w_wall ^ ALL) << 8)) & ALL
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

  # Of the sides in ask, those the lock detector proves, with kings, pawns and bishops only on the board: no two
  # bishops of one side on one colour.
  def self.lock_census(c, ask)
    if (c.w_twin | c.b_twin) != 0
      return 0
    end
    s = Reach.new
    if !lock_level(c, s)
      return 0
    end
    return ask & ~net_leaks_to(c, s, ask)
  end

  # The lock detector on bitboards with no en passant square: of the sides in ask, those it proves.
  def self.lock_board(b, ask)
    pieces = b[WHITE | KNIGHT] | b[WHITE | ROOK] | b[WHITE | QUEEN] | b[BLACK | KNIGHT] | b[BLACK | ROOK] | b[BLACK | QUEEN]
    if pieces != 0
      return 0
    end
    c = Census.new
    take_census(b, c)
    return lock_census(c, ask)
  end

  def self.lock_test(p, ask)
    return p.en_passant != NO_SQUARE ? 0 : lock_board(p.bb, ask)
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

  # ==== 11. The searches ====

  # The Domino search: is every line of legal moves cut short before the side asked about can be mated? Depth first
  # to a few plies, with a budget of moves; a line ends where the game ends without that mate, at a position
  # met before, and where the static tests prove the side.
  DOMINO_PLIES = 3
  DOMINO_MOVES = 10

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
    attr_accessor :position, :code, :seen, :flagged, :budget, :failure, :budgets, :failures, :dead, :moves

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
  def self.cannot_be_mated(s, p, white)
    flagged = white ? WHITE : BLACK
    s.moves = 0
    if material_test(p, flagged)
      return answer(s, true, MATERIAL)
    end
    if lock_test(p, flagged == WHITE ? ASK_WHITE : ASK_BLACK) != 0
      return answer(s, true, LOCK)
    end
    copy_position(s.position, p)
    proven = run(s, flagged, DOMINO_PLIES, DOMINO_MOVES)
    s.moves = DOMINO_MOVES - s.budget
    if proven
      return answer(s, true, DOMINO)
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
      extra = ((t16 = count(p.bb[us | QUEEN])) > 1 ? t16 - 1 : 0) + ((t17 = count(p.bb[us | ROOK])) > 2 ? t17 - 2 : 0) + ((t18 = count(p.bb[us | KNIGHT])) > 2 ? t18 - 2 : 0) + ((t19 = count(bishops & DARK_SQUARES)) > 1 ? t19 - 1 : 0) + ((t20 = count(bishops & 0x55AA55AA55AA55AA)) > 1 ? t20 - 1 : 0)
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

  # Asks for each side not yet proven unable to mate whether it is now. tests: the static tests that can say something new.
  def self.lower_flags(g, tests)
    p = g.position
    s = g.search
    ask = (g.black_down_at < 0 ? ASK_WHITE : 0) | (g.white_down_at < 0 ? ASK_BLACK : 0)
    if ask == 0
      return
    end
    proven = tests != 0 ? static_tests(p, ask, tests) : 0
    if (ask & ~proven) != 0
      open = ask & ~proven
      proven |= run_both(s, p, open, DOMINO_PLIES, DOMINO_MOVES)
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
