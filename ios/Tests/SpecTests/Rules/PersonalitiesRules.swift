import ChessCore
import Model
import Testing

/// 1.e4 e5 2.Nf3 Nc6 3.Bc4 Nf6: White to move, castling open.
private let ITALIAN = "r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4"

private func line(_ rank: Int, _ uci: String, _ cp: Double) -> EngineLine {
  EngineLine(multipv: rank, depth: 2, cp: cp, mate: nil, pv: [uci])
}

@Suite("docs/rules/personalities.md") struct PersonalitiesRules {
  /// Rule 1: three personalities at 5,000 each, needing nothing, not part of the unlock; buying one picks it.
  @Test func soldOnTheirOwnInAnyOrder() throws {
    #expect(OPPONENTS.map(\.name) == ["Aggressive", "Defensive", "Pawn Pusher"])
    #expect(OPPONENTS.allSatisfy { $0.price == 5_000 && $0.needs.isEmpty })
    #expect(UNLOCK_ITEMS.allSatisfy { $0.shelf != .opponents }, "Playbook Pro doesn't include them")
    var s = AppState()
    s.pawns = 10_000
    let pusher = s.buy("personalityPawnPusher")
    #expect(pusher && s.pawns == 5_000)
    #expect(s.settings.personality == .pawnPusher, "the one just bought is the opponent")
    let aggressive = s.buy("personalityAggressive")
    #expect(aggressive && s.pawns == 0)
    #expect(s.settings.personality == .aggressive)
  }

  /// Rule 2: the picker lists Default first, then yours; without the one chosen, Default.
  @Test func homeOffersDefaultAndYours() {
    var s = AppState()
    #expect(s.personalities == [.standard] && !s.ownsAPersonality)
    s.unlocked = [ShopFeature.personalityDefensive.rawValue]
    #expect(s.personalities == [.standard, .defensive] && s.ownsAPersonality)
    s.settings.personality = .aggressive
    s.holdToUnlocks()
    #expect(s.settings.personality == .standard)
    s.settings.personality = .defensive
    s.holdToUnlocks()
    #expect(s.settings.personality == .defensive)
  }

  /// Rule 3: each personality's kind of move.
  @Test func eachHasItsKindOfMove() {
    func kinds(_ san: String) -> [Personality] { Personality.allCases.filter { $0.fits(ITALIAN, san: san) } }
    #expect(kinds("Bxf7+") == [.aggressive], "a check")
    #expect(kinds("Ng5") == [], "a knight still three squares from the king")
    #expect(kinds("O-O") == [.defensive])
    #expect(kinds("Bb3") == [.defensive], "a retreat")
    #expect(kinds("d3") == [.defensive], "a step to its third rank")
    #expect(kinds("h4") == [.pawnPusher], "a wing pawn")
    #expect(kinds("a3") == [.defensive, .pawnPusher], "a step home, and a wing pawn")
    #expect(kinds("Nc3") == [])
    // After 4.Ng5 d5: Black's ...h6 is a wing push; White's Nxf7 takes beside the king.
    let fen = walkSan(["e4", "e5", "Nf3", "Nc6", "Bc4", "Nf6", "Ng5", "d5", "exd5"]).fens.last!
    #expect(Personality.aggressive.fits(fen, san: "Nxd5") == false)
    #expect(Personality.pawnPusher.fits(fen, san: "h6"))
    let white = walkSan(["e4", "e5", "Nf3", "Nc6", "Bc4", "Nf6", "Ng5", "d5"]).fens.last!
    #expect(Personality.aggressive.fits(white, san: "Nxf7"), "a capture beside the king")
  }

  /// Rule 4: a book reply of its kind weighs twice as much; a line by the share of its kind ahead.
  @Test func theBookLeansTwofold() {
    let replies: [(san: String, weight: Double)] = [("O-O", 3), ("Nc3", 3), ("h4", 1)]
    #expect(Personality.defensive.leanBook(ITALIAN, replies).map(\.weight) == [6, 3, 1])
    #expect(Personality.pawnPusher.leanBook(ITALIAN, replies).map(\.weight) == [3, 3, 2])
    #expect(Personality.standard.leanBook(ITALIAN, replies).map(\.weight) == [3, 3, 1])
    // You play Black: White's e4 and h4 are the opponent's; h4 is a wing push.
    let sans = ["e4", "e5", "h4", "Nc6"]
    #expect(Personality.pawnPusher.leanLine(sans, from: 0, side: .b) == 1.5)
    #expect(Personality.pawnPusher.leanLine(sans, from: 2, side: .b) == 2, "only the moves still ahead count")
    #expect(Personality.aggressive.leanLine(sans, from: 0, side: .b) == 1.5, "e4 rolls on the king's file")
    #expect(Personality.defensive.leanLine(sans, from: 0, side: .b) == 1)
    #expect(Personality.standard.leanLine(sans, from: 0, side: .b) == 1)
  }

  /// Rule 5: past the book its kind weighs five times as much, and nothing outside the window is played.
  @Test func pastTheBookItsKindWeighsFivefold() {
    let level = levelFor(rating: 1200)
    let lines = [line(1, "e1g1", 30), line(2, "b1c3", 30), line(3, "c4f7", -300)]
    // Equal moves: castling 5, Nc3 1 for Defensive; 1 and 1 for Default.
    #expect(chooseMove(lines, level, { 0.7 }) == "b1c3")
    #expect(chooseMove(lines, level, { 0.7 }, personality: .defensive, fen: ITALIAN) == "e1g1")
    #expect(chooseMove(lines, level, { 0.85 }, personality: .defensive, fen: ITALIAN) == "b1c3")
    for roll in stride(from: 0.0, to: 1.0, by: 0.05) {
      #expect(chooseMove(lines, level, { roll }, personality: .aggressive, fen: ITALIAN) != "c4f7", "Bxf7+ costs too much")
    }
  }
}
