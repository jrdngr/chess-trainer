import ChessCore

/// The opponent's personality: a lean toward one kind of move, in the book and past it.
/// Default leans nowhere. The others are bought in the Pawn Shop, in any order.
public enum Personality: String, Sendable, Codable, CaseIterable {
  case standard = "default"
  /// Checks, pieces closing on your king, pawns rolling at it, captures beside it.
  case aggressive
  /// Castling, retreats, short pawn steps at home.
  case defensive
  /// Pawn pushes on the wings or into your half.
  case pawnPusher

  public var name: String {
    switch self {
    case .standard: "Default"
    case .aggressive: "Aggressive"
    case .defensive: "Defensive"
    case .pawnPusher: "Pawn Pusher"
    }
  }

  /// The Pawn Shop feature that makes it yours; Default is everyone's.
  public var feature: ShopFeature? {
    switch self {
    case .standard: nil
    case .aggressive: .personalityAggressive
    case .defensive: .personalityDefensive
    case .pawnPusher: .personalityPawnPusher
    }
  }

  /// Whether a move from a position is this personality's kind of move.
  public func fits(_ fen: String, _ move: LegalMove) -> Bool {
    let me = fenTurn(fen)
    let check = move.san.contains("+") || move.san.contains("#")
    switch self {
    case .standard:
      return false
    case .aggressive:
      if check { return true }
      guard let king = kingSquare(fen, me.other) else { return false }
      let near = squareDistance(move.to, king)
      if move.captured != nil && near <= 2 { return true }
      if move.piece == .p {
        return move.captured == nil && abs(fileIndex(move.to) - fileIndex(king)) <= 1 && relativeRank(move.to, me) >= 4
      }
      return move.piece != .k && near <= 2 && near < squareDistance(move.from, king)
    case .defensive:
      if move.san.hasPrefix("O-O") { return true }
      if check || move.captured != nil { return false }
      let from = relativeRank(move.from, me), to = relativeRank(move.to, me)
      if move.piece == .p { return to <= 3 && to - from == 1 }
      return move.piece != .k && to < from
    case .pawnPusher:
      guard move.piece == .p, move.captured == nil else { return false }
      return [0, 1, 6, 7].contains(fileIndex(move.to)) || relativeRank(move.to, me) >= 5
    }
  }

  /// Whether the move written `san` from `fen` is this personality's kind of move.
  public func fits(_ fen: String, san: String) -> Bool {
    guard self != .standard, let move = applySan(fen, san) else { return false }
    return fits(fen, move)
  }
}

/// How much more a book reply weighs when it is the personality's kind of move.
public let PERSONALITY_BOOK_LEAN = 2.0
/// How much more one of the engine's moves weighs when it is the personality's kind of move.
public let PERSONALITY_ENGINE_LEAN = 5.0

extension Personality {
  /// The opponent's book replies here, each that fits weighing `PERSONALITY_BOOK_LEAN` times as much.
  public func leanBook(_ fen: String, _ replies: [(san: String, weight: Double)]) -> [(san: String, weight: Double)] {
    if self == .standard { return replies }
    return replies.map { ($0.san, fits(fen, san: $0.san) ? $0.weight * PERSONALITY_BOOK_LEAN : $0.weight) }
  }

  /// How much more a line weighs in the draw: 1, plus the share of the opponent's moves
  /// still ahead on it that fit, so a line that fits all the way weighs `PERSONALITY_BOOK_LEAN` times as much.
  public func leanLine(_ sans: [String], from ply: Int, side: Color) -> Double {
    if self == .standard { return 1 }
    let walk = walkSan(sans)
    var theirs = 0, fitting = 0
    for i in ply..<walk.moves.count where fenTurn(walk.fens[i]) != side {
      theirs += 1
      if fits(walk.fens[i], walk.moves[i]) { fitting += 1 }
    }
    if theirs == 0 { return 1 }
    return 1 + (PERSONALITY_BOOK_LEAN - 1) * Double(fitting) / Double(theirs)
  }

  /// The engine's moves a level may play here, each that fits weighing `PERSONALITY_ENGINE_LEAN` times as much.
  public func leanEngine(_ fen: String, _ moves: [LevelMove]) -> [LevelMove] {
    if self == .standard { return moves }
    return moves.map { move in
      guard let uci = move.line.pv.first, let legal = applyUci(fen, uci), fits(fen, legal) else { return move }
      return (move.line, move.cp, move.weight * PERSONALITY_ENGINE_LEAN)
    }
  }
}

private func rankIndex(_ square: String) -> Int { Int(String(square.last!))! }
/// A square's rank counted from a side's own back rank.
private func relativeRank(_ square: String, _ side: Color) -> Int { side == .w ? rankIndex(square) : 9 - rankIndex(square) }
/// King steps between two squares.
private func squareDistance(_ a: String, _ b: String) -> Int {
  max(abs(fileIndex(a) - fileIndex(b)), abs(rankIndex(a) - rankIndex(b)))
}

extension AppState {
  /// The personalities that are yours, Default first.
  public var personalities: [Personality] {
    Personality.allCases.filter { $0.feature.map(owns) ?? true }
  }

  /// Whether any personality is yours: Home's picker shows from then on.
  public var ownsAPersonality: Bool { personalities.count > 1 }

  /// The personality whose purchase put the opponent button on Home: the first one yours.
  public var firstPersonality: Personality? { personalities.dropFirst().first }

  /// Whether a feature just bought takes you to Home to see it: one with a control there,
  /// or the first personality, which brings the opponent button.
  public func takesYouHome(_ feature: ShopFeature) -> Bool {
    if feature.showsOnHome { return true }
    guard let first = firstPersonality, personalities.count == 2 else { return false }
    return first.feature == feature
  }
}
