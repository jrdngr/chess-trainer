import Foundation
import Model

/// Pawns on their way to the counter: each drop is one award, its pawns popping out where they
/// were earned. The balance takes them at once; the counter shows them as they land.
public struct PawnDrop: Equatable, Identifiable, Sendable {
  public var id: Int
  public var award: PawnAward
  /// Its pawns not yet in the counter.
  public var flying: Int
  /// Flying into the prep's pot, not the counter: not on the balance yet.
  public var toPot = false
}

/// Why the latest pawns were paid. Each landing drop gets a new id, so the same reason twice shows twice.
public struct PawnReason: Equatable, Sendable {
  public var text: String
  public var id: Int

  public init(text: String, id: Int) {
    self.text = text
    self.id = id
  }
}

extension AppStore {
  /// How long a drop may take before its pawns count anyway.
  public static let dropSeconds = 3.0

  /// The balance as the counter shows it: pawns still flying aren't in it yet.
  public var shownPawns: Int { state.pawns - streakWaiting - pawnDrops.reduce(0) { $0 + ($1.toPot ? 0 : $1.flying) } }

  /// Pawns on their way into the prep's pot.
  public var flyingToPot: Int { pawnDrops.reduce(0) { $0 + ($1.toPot ? $1.flying : 0) } }

  /// Pawns on their way out of the prep's pot to the counter.
  public var flyingFromPot: Int { pawnDrops.reduce(0) { $0 + (!$1.toPot && $1.award.source == .pot ? $1.flying : 0) } }

  /// A prepared move found: a pawn pops out of its square into the prep's pot. It isn't
  /// earned until the prep completes.
  public func dropInPot(_ square: String) {
    dropCount += 1
    let id = dropCount
    pawnDrops.append(PawnDrop(id: id, award: PawnAward(.prepComplete, .square(square), count: 1), flying: 1, toPot: true))
    let clock = services.clock
    Task { @MainActor [weak self] in
      await clock.sleep(Self.dropSeconds)
      self?.pawnDrops.removeAll { $0.id == id }
    }
  }

  /// Pawns earned, at the pawn rate: onto the balance (unless `paid` already), and off to the counter.
  /// `game` tags the event with the game that earned them.
  public func pay(_ award: PawnAward, paid: Bool = false, game: String? = nil) {
    guard award.count > 0 else { return }
    var award = award
    award.count *= state.pawnRate
    var event = AppEvent(kind: "pawns", source: award.event.rawValue, count: award.count, text: "\(award.source)")
    event.game = game
    log(event)
    if !paid { update { $0.earn(award.count) } }
    drop(award)
  }

  /// A prep's pot paid out the turn its last prepared move was found: that move's pawn, still on
  /// its way into the pot, turns for the counter, and the pot pays out the rest. With nothing on
  /// its way in, the last pawn pops out of its square instead.
  /// At the pawn rate, the pot pays out more than went into it.
  public func payPot(_ award: PawnAward, lastSquare square: String, game: String? = nil) {
    guard award.count > 0 else { return }
    var award = award
    award.count *= state.pawnRate
    var event = AppEvent(kind: "pawns", source: award.event.rawValue, count: award.count, text: "\(award.source)")
    event.game = game
    log(event)
    update { $0.earn(award.count) }
    let last = PawnAward(award.event, .square(square), count: 1)
    if let i = pawnDrops.lastIndex(where: { $0.toPot && $0.flying > 0 }) {
      pawnDrops[i].toPot = false
      pawnDrops[i].award = last
      pawnDrops[i].flying = 1
      services.emit(.pawns(last))
    } else {
      drop(last)
    }
    if award.count > 1 { drop(PawnAward(award.event, .pot, count: award.count - 1)) }
  }

  /// An award's pawns off to the counter.
  private func drop(_ award: PawnAward) {
    dropCount += 1
    let id = dropCount
    pawnDrops.append(PawnDrop(id: id, award: award, flying: award.count))
    services.emit(.pawns(award))
    // Not counted as the game's work: a headless game doesn't wait on the counter.
    let clock = services.clock
    Task { @MainActor [weak self] in
      await clock.sleep(Self.dropSeconds)
      self?.pawnDrops.removeAll { $0.id == id }
    }
  }

  /// One of a drop's pawns reached the counter. The first to land says why they were paid.
  public func landed(_ id: Int) {
    guard let i = pawnDrops.firstIndex(where: { $0.id == id }) else { return }
    if !pawnDrops[i].toPot && pawnDrops[i].flying == pawnDrops[i].award.count, let text = Model.pawnReason(pawnDrops[i].award.event) {
      pawnReason = PawnReason(text: text, id: id)
    }
    pawnDrops[i].flying -= 1
    if pawnDrops[i].flying <= 0 { pawnDrops.remove(at: i) }
  }

  /// A game finished: the day's first in a streak pays. The pawns go onto the balance
  /// now and wait to pop out of the streak ring on Home.
  public func finishedGame() {
    var streak = 0
    update { streak = $0.finishedGame() }
    guard streak > 0 else { return }
    log(AppEvent(kind: "pawns", source: PawnEvent.streak.rawValue, count: streak, text: "waiting"))
    streakWaiting += streak
  }

  /// Home is up: the streak pawns waiting pop out of its streak ring.
  public func showStreakPawns() {
    guard streakWaiting > 0 else { return }
    let count = streakWaiting
    streakWaiting = 0
    drop(PawnAward(.streak, .streak, count: count))
  }
}

extension AppStore {
  /// Buy an item in the Pawn Shop. Returns whether it was bought.
  @discardableResult
  public func buy(_ id: String) -> Bool {
    var bought = false
    update { bought = $0.buy(id) }
    if bought, let item = shopItem(id) { justUnlocked = item.feature }
    return bought
  }

  /// Buy a style in the Pawn Shop: it goes into use. Returns whether it was bought.
  @discardableResult
  public func buyStyle(_ id: String) -> Bool {
    var bought = false
    update { bought = $0.buyStyle(id) }
    return bought
  }

  /// Pick a style of yours, or Random, for its kind.
  public func chooseStyle(_ kind: StyleKind, _ id: String) {
    update { $0.chooseStyle(kind, id) }
  }

  /// A feature's place showed it off: it is no longer new.
  public func shownUnlock(_ feature: ShopFeature) {
    if justUnlocked == feature { justUnlocked = nil }
  }
}
