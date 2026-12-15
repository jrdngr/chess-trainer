import ChessCore
import Foundation
import Model
import Testing

private func state(pawns: Int, owning: [String] = []) -> AppState {
  var s = AppState()
  s.pawns = pawns
  s.unlocked = Set(owning)
  return s
}

@Suite("docs/rules/shop.md") struct ShopRules {
  /// Rule 1: the features, their prices and what each needs first.
  @Test func featuresAndTheirPrerequisites() throws {
    let features = SHOP.map { "\($0.id) \($0.price) \($0.needs.joined(separator: ","))" }
    #expect(features == [
      "sidePicker 50 ", "openingPicker 100 sidePicker", "freeform 2000 openingPicker",
      "lensPawns 100 ", "lensStructure 500 lensPawns", "lensEndgamePawns 500 lensPawns",
      "lensPieces 200 lensPawns", "lensControl 500 lensPieces", "lensEndgamePieces 500 lensPieces",
      "lensKings 200 lensPieces", "lensEndgameKings 500 lensKings",
      "lensEval 300 lensKings", "lensEvalHistory 500 lensEval",
      "lensPlan 1000 ", "middlegame 5000 freeform", "endgames 5000 ", "endgamesPawn 2500 endgames", "endgamesRook 2500 endgames",
      "personalityAggressive 5000 ", "personalityDefensive 5000 ", "personalityPawnPusher 5000 ",
    ])
    #expect(FEATURE_TREE.reduce(0) { $0 + $1.price } == 16_950, "the $10 unlock's worth")
  }

  /// Rule 1: Endgames plays Basic mates and From your games; King and pawn and Rook endings are bought apart.
  @Test func endgameFamiliesAreBoughtApart() {
    var s = state(pawns: 20_000)
    _ = s.buy("endgames")
    #expect(Set(s.endgames.entries.map(\.family)) == ["mates"])
    _ = s.buy("endgamesRook")
    #expect(Set(s.endgames.entries.map(\.family)) == ["mates", "rook"])
    #expect(s.pawns == 20_000 - 5_000 - 2_500)
  }

  /// Rule 2: buying takes the price, and only when every item it needs is yours.
  @Test func buyingNeedsPawnsAndPrerequisites() throws {
    var s = state(pawns: 2_000)
    let early = s.buy("openingPicker")
    #expect(!early)
    #expect(s.status(try #require(shopItem("openingPicker"))) == .locked)
    let side = s.buy("sidePicker")
    #expect(side && s.pawns == 1_950 && s.owns(.sidePicker))
    #expect(s.settings.selection.color == .either, "the side picker starts on Either")
    let again = s.buy("sidePicker")
    #expect(!again, "an item is bought once")
    let opening = s.buy("openingPicker")
    #expect(opening && s.pawns == 1_850)
    var poor = state(pawns: 49)
    #expect(poor.status(try #require(shopItem("sidePicker"))) == .short(1))
    let bought = poor.buy("sidePicker")
    #expect(!bought && poor.pawns == 49)
  }

  /// Rule 3: Home's choices stay within what you own.
  @Test func homeHoldsToTheFeaturesYouOwn() {
    var s = state(pawns: 0)
    s.settings.selection = Selection(color: .either, opening: "e4 c5")
    s.settings.start = .freeform
    s.holdToUnlocks()
    #expect(s.settings.selection == Selection(color: .w, opening: ANY_OPENING))
    #expect(s.settings.start == .drill)

    var side = state(pawns: 0, owning: ["sidePicker"])
    side.settings.selection = Selection(color: .b, opening: "")
    side.holdToUnlocks()
    #expect(side.settings.selection.color == .b)
    side.settings.selection.color = .either
    side.holdToUnlocks()
    #expect(side.settings.selection.color == .either, "Either comes with the side picker")
  }

  /// Rule 3: only a feature with a control on Home, or the first personality, takes you there when bought.
  @Test func onlyHomeFeaturesGoHome() {
    let home = ShopFeature.allCases.filter(\.showsOnHome)
    #expect(home == [.sidePicker, .openingPicker, .freeform, .middlegame, .endgames])
    var s = AppState()
    s.pawns = 10_000
    #expect(s.buy("personalityDefensive") && s.takesYouHome(.personalityDefensive), "the first brings the opponent button")
    #expect(s.buy("personalityAggressive") && !s.takesYouHome(.personalityAggressive), "the button is already there")
    #expect(!s.takesYouHome(.lensPawns))
  }

  /// Rule 5: the unlock gives the feature tree and the endgame families, and a transaction is credited once.
  @Test func cashBuysTheTree() {
    var s = AppState()
    #expect(!s.ownsUnlockItems)
    let unlocked = s.credit(.unlock, transaction: "1")
    #expect(unlocked && s.ownsUnlockItems && s.pawns == 0)
    #expect(s.owns(.endgamesPawn) && s.owns(.endgamesRook), "the endgame families come with it")
    #expect(s.endgames.families == Set(["mates", "pawn", "rook", "games"]))
    #expect(s.ownedFamilies(.w).isEmpty, "no openings")
    s.unlocked.remove("lensEvalHistory")
    let again = s.credit(.unlock, transaction: "1")
    #expect(!again && s.owns(.lensEvalHistory), "an unlock seen again still grants items added to the tree since")
  }

  /// Rule 5: Playbook Pro's full card (Details in Settings) lists every item the unlock gives, once each.
  @Test func proCardListsEveryUnlockItem() {
    let listed = PRO_GROUPS.flatMap(\.items)
    #expect(listed.sorted() == UNLOCK_ITEMS.map(\.id).sorted())
    #expect(Set(listed).count == listed.count)
  }

  /// Rule 5: Pro is offered until it is bought, even once pawns have bought every item it gives.
  @Test func proIsOfferedUntilBought() {
    var s = AppState()
    s.unlocked.formUnion(UNLOCK_ITEMS.map(\.id))
    #expect(s.ownsUnlockItems && s.offersPro, "2x pawns still comes only with Pro")
    s.credit(.unlock, transaction: "1")
    #expect(!s.offersPro)
    s.revoke(.unlock, transaction: "1")
    #expect(s.offersPro, "a refund offers it again")
  }

  /// Rule 5: the unlock starts the side picker on Either; a refund takes back only what the unlock gave.
  @Test func aRefundTakesBackTheUnlock() {
    var s = AppState()
    s.holdToUnlocks()
    #expect(s.settings.selection.color == .w)
    s.pawns = 100
    let bought = s.buy("sidePicker")
    #expect(bought)
    s.settings.selection.color = .b
    s.credit(.unlock, transaction: "1")
    #expect(s.settings.selection.color == .b, "a side picker you had keeps its side")
    let balance = s.pawns
    let revoked = s.revoke(.unlock, transaction: "1")
    #expect(revoked)
    #expect(s.owns(.sidePicker), "bought with pawns, kept")
    #expect(!s.owns(.freeform) && !s.ownsUnlockItems)
    #expect(!s.owns(.endgamesRook), "an endgame family it gave goes too")
    #expect(s.pawns == balance, "pawns stay")

    var endgames = state(pawns: 5_000)
    _ = endgames.buy("endgames")
    endgames.credit(.unlock, transaction: "1")
    endgames.revoke(.unlock, transaction: "1")
    #expect(endgames.owns(.endgames) && endgames.endgames.families == Set(["mates", "games"]), "Endgames bought with pawns keeps only its own families")

    var fresh = AppState()
    fresh.holdToUnlocks()
    fresh.credit(.unlock, transaction: "9")
    #expect(fresh.settings.selection.color == .either, "the side picker starts on Either")
    fresh.revoke(.unlock, transaction: "9")
    fresh.credit(.unlock, transaction: "10")
    #expect(fresh.settings.selection.color == .w, "Pro credited before: the side stays")

    // Another device's Pro listed the side picker too: the pawns paid for it here still count.
    var merged = state(pawns: 100)
    _ = merged.buy("sidePicker")
    merged.credit(.unlock, transaction: "1")
    merged.cashUnlocked.insert("sidePicker")
    merged.withdrawPro()
    #expect(merged.owns(.sidePicker))
  }

  /// Rule 4: a lens draws its first part; each upgrade adds its own.
  @Test func lensUpgradesAddTheirParts() {
    let none = LensParts([])
    // An isolated queen pawn: the Pawns lens names it only with Pawn structure.
    var iqp = START_FEN
    for san in "e4 c6 d4 d5 exd5 cxd5 c4 Nf6 Nc3 e6 Nf3 Be7 cxd5 Nxd5".split(separator: " ") {
      iqp = applySan(iqp, String(san))!.after
    }
    let named = lensMarks(.pawns, iqp, .w)
    #expect(named.caption != nil)
    #expect(lensMarks(.pawns, iqp, .w, parts: none).caption == nil)
    #expect(lensMarks(.pawns, iqp, .w, parts: none).tags == named.tags, "tags and holes are the lens's first part")
    #expect(lensMarks(.pawns, iqp, .w, parts: none).dots == named.dots)
    // Square control: the Pieces lens's tints.
    #expect(lensMarks(.pieces, iqp, .w).tints?.isEmpty == false)
    #expect(lensMarks(.pieces, iqp, .w, parts: none).tints == nil)
    #expect(lensMarks(.pieces, iqp, .w, parts: none).rings == lensMarks(.pieces, iqp, .w).rings)

    // A king and pawn ending: each endgame upgrade brings its lens's endgame marks.
    let ending = "8/8/4k3/8/4P3/4K3/8/8 w - - 0 1"
    #expect(lensMarks(.pawns, ending, .w).boxes?.isEmpty == false)
    let plainPawns = lensMarks(.pawns, ending, .w, parts: none)
    #expect(plainPawns.boxes == nil && plainPawns.letters == nil && plainPawns.tags == lensMarks(.pawns, ending, .w).tags)
    #expect(lensMarks(.kings, ending, .w, parts: LensParts([.lensEndgameKings])) == lensMarks(.kings, ending, .w))
    #expect(lensMarks(.kings, ending, .w, parts: none) == kingsLens(ending, .w))
    #expect(lensMarks(.pieces, ending, .w, parts: LensParts([.lensControl])) == piecesLens(ending, .w))
  }

  /// Rule 4: the parts that are yours.
  @Test func lensPartsFollowWhatYouOwn() {
    var s = state(pawns: 10_000)
    #expect(s.lensParts == LensParts([]))
    for id in ["lensPawns", "lensStructure", "lensPieces", "lensControl"] { _ = s.buy(id) }
    #expect(s.lensParts == LensParts([.lensStructure, .lensControl]))
    let early = s.buy("lensEvalHistory")
    #expect(!early, "an upgrade needs its lens")
  }
}
