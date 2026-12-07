import ChessCore

/// Why a move was called a blunder, in a few words, and what the board draws for it.
/// Read from the board and the engine's line that shows the blunder (`PunishLine`), checked in this order, the first
/// that fits winning: a mate, a piece left en prise, a fork, a pin, a skewer, a discovered attack, then the material
/// the line takes. A tactic is named only when the line's own capture matches its geometry. A line from before your
/// move (`before`) shows a gain you missed: a free piece, or what the line wins.
public enum BlunderReason: Equatable, Sendable {
  /// The line mates you in this many of its moves.
  case mate(Int)
  /// Your move leaves this piece en prise, and the line takes it.
  case hangs(PieceType)
  case fork, pin, skewer, discovered
  /// The material the line takes: "a knight", "the exchange", "material".
  case loses(String)
  /// One capture took this piece outright.
  case free(PieceType)
  /// The material the missed line wins.
  case couldWin(String)

  public var text: String {
    switch self {
    case .mate(let n): return "Mate in \(n)"
    case .hangs(let piece): return "Hangs \(pieceWithArticle(piece))"
    case .fork: return "Fork"
    case .pin: return "Pin"
    case .skewer: return "Skewer"
    case .discovered: return "Discovered attack"
    case .loses(let what): return "Loses \(what)"
    case .free(let piece): return "Free \(pieceWord(piece)) missed"
    case .couldWin(let what): return "Could win \(what)"
    }
  }
}

/// What the board draws for a blunder's reason, on the board as it stands after your move. Lines and squares of a
/// tactic the computer's line sets up later are drawn where its pieces will stand.
public struct BlunderMarks: Equatable, Sendable {
  /// Squares tinted red.
  public var squares: [String] = []
  /// Arrows, tone "bad" (red) or "good" (green).
  public var arrows: [LensArrow] = []
  /// Thin red lines: a pin or skewer from its slider to the piece behind.
  public var lines: [Segment] = []
  /// The king that is mated: it glows red.
  public var king: String?
  public init() {}
}

public struct BlunderCall: Equatable, Sendable {
  public var reason: BlunderReason
  public var marks: BlunderMarks
  public var text: String { reason.text }
}

/// The reason for the blunder `played` from `fen`, where its player is to move, shown by `line`. Nil when the line
/// shows nothing (an endgame blunder judged by its result alone).
public func blunderCall(_ fen: String, played: String, line: PunishLine) -> BlunderCall? {
  let color = fenTurn(fen)
  guard !line.moves.isEmpty, let yours = applySan(fen, played) else { return nil }
  if line.before { return missedCall(fen, color, line.moves) }
  let walk = walkUci(yours.after, line.moves)
  guard !walk.moves.isEmpty else { return nil }
  let m = walk.moves, p = walk.fens
  var marks = BlunderMarks()

  // Mated at the line's end.
  if let last = p.last, positionStatus(last).checkmate, fenTurn(last) == color {
    marks.king = kingSquare(yours.after, color)
    marks.arrows = [LensArrow(from: m[0].from, to: m[0].to, tone: "bad")]
    return BlunderCall(reason: .mate((m.count + 1) / 2), marks: marks)
  }

  // En prise: the line is the trade on the square its first move takes on.
  if let taken = m[0].captured, m.allSatisfy({ $0.to == m[0].to }), exchangeGain(yours.after, on: m[0].to) > 0 {
    marks.arrows = [LensArrow(from: m[0].from, to: m[0].to, tone: "bad")]
    return BlunderCall(reason: .hangs(taken), marks: marks)
  }

  if let fork = findFork(m, p, color) { return BlunderCall(reason: .fork, marks: fork) }
  if let pin = findPin(m, p, color) { return BlunderCall(reason: .pin, marks: pin) }
  if let skewer = findSkewer(m, p, color) { return BlunderCall(reason: .skewer, marks: skewer) }
  if let found = findDiscovered(m, p, color) { return BlunderCall(reason: .discovered, marks: found) }

  // The material the line takes, your own move's capture counted.
  let taken = captures([yours] + m, color)
  marks.squares = [yours.from, yours.to]
  marks.arrows = [LensArrow(from: m[0].from, to: m[0].to, tone: "bad")]
  return BlunderCall(reason: .loses(materialName(lost: taken.mine, won: taken.theirs)), marks: marks)
}

/// The callout for a moment you missed, from `fen` before your move and the engine's best line `best` there: a mate it
/// had, else what it would have won ("Free knight missed", "Could win the exchange"), else "Missed a strong move".
public func missedMomentText(_ fen: String, best: [String]) -> String {
  let color = fenTurn(fen)
  let walk = walkUci(fen, best)
  if !walk.moves.isEmpty, let last = walk.fens.last, positionStatus(last).checkmate, fenTurn(last) != color {
    return "Missed mate in \((walk.moves.count + 1) / 2)"
  }
  if let line = gainLine(fen, color, best: best), let call = missedCall(fen, color, line) { return call.text }
  return "Missed a strong move"
}

/// A gain missed: the line from before your move.
private func missedCall(_ fen: String, _ color: Color, _ uci: [String]) -> BlunderCall? {
  let walk = walkUci(fen, uci)
  guard let first = walk.moves.first else { return nil }
  var marks = BlunderMarks()
  marks.arrows = [LensArrow(from: first.from, to: first.to, tone: "good")]
  if walk.moves.count == 1, let piece = first.captured { return BlunderCall(reason: .free(piece), marks: marks) }
  let taken = captures(walk.moves, color)
  return BlunderCall(reason: .couldWin(materialName(lost: taken.theirs, won: taken.mine)), marks: marks)
}

/* ── tactics ── */

/// A piece of theirs moves where it attacks two of yours worth attacking (your king, a piece worth more than it, or one
/// undefended), and later in the line takes one of them.
private func findFork(_ m: [LegalMove], _ p: [String], _ color: Color) -> BlunderMarks? {
  for k in stride(from: 0, to: m.count, by: 2) {
    let at = m[k].to
    let grid = Grid(p[k + 1])
    guard let forker = grid.men.first(where: { $0.square == at }) else { continue }
    let targets = attacksOf(grid, forker).compactMap { grid.man($0.file, $0.rank) }.filter { man in
      man.color == color
        && (man.type == .k || PIECE_VALUES[man.type]! > PIECE_VALUES[forker.type]! || !defended(grid, man))
    }
    guard targets.count >= 2 else { continue }
    let squares = Set(targets.map(\.square))
    let takes = stride(from: k + 2, to: m.count, by: 2).contains { j in
      m[j].from == at && m[j].captured != nil && squares.contains(m[j].to)
    }
    guard takes else { continue }
    var marks = BlunderMarks()
    marks.squares = [at] + targets.map(\.square)
    marks.arrows = [LensArrow(from: m[k].from, to: at, tone: "bad")] + targets.map { LensArrow(from: at, to: $0.square, tone: "bad") }
    return marks
  }
  return nil
}

/// The line takes a piece of yours that a slider of theirs pins to something worth more behind it: the slider takes it,
/// or it was pinned there already when you last moved.
private func findPin(_ m: [LegalMove], _ p: [String], _ color: Color) -> BlunderMarks? {
  for j in stride(from: 0, to: m.count, by: 2) where m[j].captured != nil {
    let grid = Grid(p[j])
    let target = coords(m[j].to)
    guard let pinned = grid.man(target.file, target.rank), pinned.color == color, pinned.type != .k else { continue }
    for slider in grid.men where slider.color != color {
      guard let dir = rayDirection(slider, to: m[j].to), clear(grid, from: slider.square, to: m[j].to, dir) else { continue }
      guard let behind = firstMan(grid, from: m[j].to, dir), behind.color == color,
        behind.type == .k || PIECE_VALUES[behind.type]! > PIECE_VALUES[pinned.type]!
      else { continue }
      // The pin has to be why the piece falls: the slider takes it, or it was already pinned there when you last moved.
      guard m[j].from == slider.square || pinnedBefore(j == 0 ? nil : p[j - 1], slider: slider, pinned: pinned, behind: behind, dir)
      else { continue }
      var marks = BlunderMarks()
      marks.squares = [pinned.square]
      marks.lines = [Segment(from: slider.square, to: behind.square)]
      return marks
    }
  }
  return nil
}

/// The same pin stood in `fen`, the position before your last move: the slider, the pinned piece and the one behind on
/// their squares, nothing between them. With no earlier move in the line (`fen` nil), the pin stood after your blunder.
private func pinnedBefore(_ fen: String?, slider: Man, pinned: Man, behind: Man, _ dir: (Int, Int)) -> Bool {
  guard let fen else { return true }
  let grid = Grid(fen)
  func stands(_ man: Man) -> Bool { grid.men.contains { $0.square == man.square && $0.type == man.type && $0.color == man.color } }
  return stands(slider) && stands(pinned) && stands(behind) && clear(grid, from: slider.square, to: pinned.square, dir)
    && firstMan(grid, from: pinned.square, dir)?.square == behind.square
}

/// A slider of theirs takes a piece of yours from behind one worth more (or your king) that had to step off its line.
private func findSkewer(_ m: [LegalMove], _ p: [String], _ color: Color) -> BlunderMarks? {
  for j in stride(from: 2, to: m.count, by: 2) where m[j].captured != nil {
    let grid = Grid(p[j - 1])
    guard let slider = grid.men.first(where: { $0.square == m[j].from }), slider.color != color,
      let dir = rayDirection(slider, to: m[j].to)
    else { continue }
    // Your move just before stepped the front piece off the line.
    guard let front = firstMan(grid, from: slider.square, dir), front.square == m[j - 1].from, front.color == color,
      let back = firstMan(grid, from: front.square, dir), back.square == m[j].to, back.color == color,
      front.type == .k || PIECE_VALUES[front.type]! > PIECE_VALUES[back.type]!
    else { continue }
    var marks = BlunderMarks()
    marks.squares = [front.square]
    marks.lines = [Segment(from: slider.square, to: back.square)]
    return marks
  }
  return nil
}

/// A piece of theirs moves off a line and uncovers a slider's attack on a piece of yours; later the slider takes that
/// piece, or, where it was a discovered check, the piece that moved takes something.
private func findDiscovered(_ m: [LegalMove], _ p: [String], _ color: Color) -> BlunderMarks? {
  for k in stride(from: 0, to: m.count, by: 2) {
    let before = Grid(p[k])
    let after = Grid(p[k + 1])
    for slider in before.men where slider.color != color && slider.square != m[k].from {
      guard let dir = rayDirection(slider, to: m[k].from), clear(before, from: slider.square, to: m[k].from, dir) else { continue }
      guard let target = firstMan(after, from: slider.square, dir), target.color == color else { continue }
      // The moving piece left the line.
      if rayDirection(slider, to: m[k].to).map({ $0 == dir }) == true && onSegment(slider.square, target.square, m[k].to) { continue }
      let wins = stride(from: k + 2, to: m.count, by: 2).contains { j in
        guard m[j].captured != nil else { return false }
        if m[j].from == slider.square && m[j].to == target.square { return true }
        return target.type == .k && m[j].from == m[k].to
      }
      guard wins else { continue }
      var marks = BlunderMarks()
      marks.squares = [target.square]
      marks.arrows = [LensArrow(from: m[k].from, to: m[k].to, tone: "bad")]
      marks.lines = [Segment(from: slider.square, to: target.square)]
      return marks
    }
  }
  return nil
}

/* ── board geometry ── */

/// The direction a slider would move along to reach `square`, if its kind moves that way.
private func rayDirection(_ man: Man, to square: String) -> (Int, Int)? {
  let to = coords(square)
  let df = to.file - man.file, dr = to.rank - man.rank
  guard df != 0 || dr != 0 else { return nil }
  let diagonal = abs(df) == abs(dr), straight = df == 0 || dr == 0
  guard diagonal || straight else { return nil }
  switch man.type {
  case .b where !diagonal, .r where !straight: return nil
  case .b, .r, .q: return (df.signum(), dr.signum())
  default: return nil
  }
}

/// Nothing stands between `from` and `to` along `dir`.
private func clear(_ grid: Grid, from: String, to: String, _ dir: (Int, Int)) -> Bool {
  let a = coords(from), b = coords(to)
  var f = a.file + dir.0, r = a.rank + dir.1
  while (f, r) != (b.file, b.rank) {
    guard f >= 0, f < 8, r >= 0, r < 8 else { return false }
    if grid.man(f, r) != nil { return false }
    f += dir.0
    r += dir.1
  }
  return true
}

/// The first man along `dir` past `from`.
private func firstMan(_ grid: Grid, from: String, _ dir: (Int, Int)) -> Man? {
  let a = coords(from)
  var f = a.file + dir.0, r = a.rank + dir.1
  while f >= 0 && f < 8 && r >= 0 && r < 8 {
    if let man = grid.man(f, r) { return man }
    f += dir.0
    r += dir.1
  }
  return nil
}

/// `square` lies strictly between `a` and `b` on their line.
private func onSegment(_ a: String, _ b: String, _ square: String) -> Bool {
  let x = coords(a), y = coords(b), s = coords(square)
  let df = (y.file - x.file).signum(), dr = (y.rank - x.rank).signum()
  var f = x.file + df, r = x.rank + dr
  while (f, r) != (y.file, y.rank) {
    if (f, r) == (s.file, s.rank) { return true }
    f += df
    r += dr
  }
  return false
}

/// Another man of its own side guards it.
private func defended(_ grid: Grid, _ man: Man) -> Bool {
  grid.men.contains { other in
    other.color == man.color && other.square != man.square && attacksOf(grid, other).contains { $0 == (man.file, man.rank) }
  }
}

/* ── material ── */

private func walkUci(_ fen: String, _ uci: [String]) -> (moves: [LegalMove], fens: [String]) {
  var at = fen
  var moves: [LegalMove] = [], fens = [fen]
  for u in uci {
    guard let move = applyUci(at, u) else { break }
    moves.append(move)
    at = move.after
    fens.append(at)
  }
  return (moves, fens)
}

/// The pieces each side took along `moves`, the first of them played by `fenTurn` of its position: what you lost and
/// what they lost.
private func captures(_ moves: [LegalMove], _ color: Color) -> (mine: [PieceType], theirs: [PieceType]) {
  var mine: [PieceType] = [], theirs: [PieceType] = []
  for move in moves {
    guard let taken = move.captured else { continue }
    // The mover is the side not to move after it.
    if fenTurn(move.after) == color { mine.append(taken) } else { theirs.append(taken) }
  }
  return (mine, theirs)
}

/// What one side came out behind, in words: a single piece, two pawns, the exchange, or "material".
public func materialName(lost: [PieceType], won: [PieceType]) -> String {
  // A piece for a piece of the same kind is a trade, not a loss.
  var lost = lost, kept: [PieceType] = []
  for piece in won {
    if let i = lost.firstIndex(of: piece) { lost.remove(at: i) } else { kept.append(piece) }
  }
  let won = kept
  let minors: Set<PieceType> = [.n, .b]
  if won.isEmpty && lost.count == 1 { return pieceWithArticle(lost[0]) }
  if won.isEmpty && lost == [.p, .p] { return "two pawns" }
  if lost == [.r] && won.count == 1 && minors.contains(won[0]) { return "the exchange" }
  return "material"
}

func pieceWord(_ piece: PieceType) -> String {
  switch piece {
  case .p: return "pawn"
  case .n: return "knight"
  case .b: return "bishop"
  case .r: return "rook"
  case .q: return "queen"
  case .k: return "king"
  }
}

func pieceWithArticle(_ piece: PieceType) -> String {
  piece == .q ? "the queen" : "a \(pieceWord(piece))"
}
