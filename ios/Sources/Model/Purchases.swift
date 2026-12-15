import Foundation

/// What cash buys: the one-time unlock of the Pawn Shop's feature tree and endgame families.
/// Nothing else is sold for money. The id matches the product in App Store Connect.
public enum CashProduct: String, CaseIterable, Sendable {
  case unlock = "com.jordangrace.chessplaybook.unlock"
}

extension AppState {
  /// Whether every item the unlock gives is yours.
  public var ownsUnlockItems: Bool { UNLOCK_ITEMS.allSatisfy { unlocked.contains($0.id) } }

  /// Whether Playbook Pro is offered: until the unlock is bought, even with every item bought with
  /// pawns, since its 2x pawns comes only with the purchase.
  public var offersPro: Bool { !paidUnlock }

  /// Pawns earned count this many times over: 2 with the App Store unlock, else 1.
  public var pawnRate: Int { paidUnlock ? 2 : 1 }

  /// A purchase from the App Store, credited once per transaction: the unlock makes the
  /// feature tree and the endgame families yours (not openings), and doubles every pawn earned.
  /// An unlock seen again still grants every feature, so items added to the tree later come with
  /// it. The side picker starts on Either, as when bought with pawns, unless the log shows it was
  /// yours before (Pro credited, on this device or another): then the side stays as it is.
  /// Returns whether it was credited.
  @discardableResult
  public mutating func credit(_ product: CashProduct, transaction: String) -> Bool {
    let fresh = credited.insert(transaction).inserted
    if product == .unlock {
      paidUnlock = true
      let hadSides = events.contains { ($0.kind == "cash" && $0.picked == product.rawValue) || ($0.kind == "buy" && $0.picked == "sidePicker") }
      for item in UNLOCK_ITEMS where unlocked.insert(item.id).inserted {
        cashUnlocked.insert(item.id)
        if item.feature == .sidePicker && !hadSides { settings.selection.color = .either }
      }
      syncEndgameFamilies()
    }
    guard fresh else { return false }
    logEvent(AppEvent(kind: "cash", picked: product.rawValue, text: "balance \(pawns)"))
    return true
  }

  /// The App Store took the unlock back (a refund): the features only it gave go, and so does
  /// the 2x pawns. Features bought with pawns stay.
  /// Returns whether anything was taken back.
  @discardableResult
  public mutating func revoke(_ product: CashProduct, transaction: String) -> Bool {
    guard product == .unlock, withdrawPro() else { return false }
    logEvent(AppEvent(kind: "cash-revoked", picked: product.rawValue, text: "transaction \(transaction)"))
    return true
  }

  /// Playbook Pro goes: the features only it gave and the 2x pawns. Features bought with pawns
  /// stay, also when another device's Pro gave them too. Returns whether it had anything to take.
  @discardableResult
  public mutating func withdrawPro() -> Bool {
    guard paidUnlock || !cashUnlocked.isEmpty else { return false }
    paidUnlock = false
    let bought = Set(events.filter { $0.kind == "buy" }.compactMap(\.picked))
    unlocked.subtract(cashUnlocked.subtracting(bought))
    cashUnlocked = []
    holdToUnlocks()
    syncEndgameFamilies()
    return true
  }
}
