import ChessCore
import Foundation
import Shared

/// Milestones: goals reached once and kept. They pay nothing. Streaks, games and the Playbook
/// ones read what the app already keeps; the rest read `MilestoneRecord`, which counts from the
/// games played since it existed. Each one is also a Game Center achievement, under its id.

public enum MilestoneKind: String, Sendable, Codable {
  /// Days in a row: shown in the streak ring's color.
  case streak
  /// A count to reach: its badge shows the count.
  case count
  /// Done once: its badge shows a glyph.
  case once
}

public struct Milestone: Equatable, Sendable {
  public var id: String
  public var kind: MilestoneKind
  /// The milestone's name: "Punishment", "Streak".
  public var name: String
  /// What earns it: "First blunder punished".
  public var detail: String
  /// The name under its badge: the name, or the count where tiers share a name ("7 days").
  public var label: String
  public var target: Double
  /// How far along you are, in the target's units. Earned at `value >= target`.
  public var value: Double
  /// Earned before and kept, whatever `value` reads now.
  public var kept = false
}

/// What the milestones count that the app keeps nowhere else.
public struct MilestoneRecord: Equatable, Sendable, Codable {
  public var punished = 0
  public var moments = 0
  public var mates = 0
  public var heldDraws = 0
  public var comebacks = 0
  public var smothered = 0
  /// The strongest opponent you have mated, by rating.
  public var beaten = 0
  /// Games in a row whose prep was completed, now and at best.
  public var cleanPrep = 0
  public var cleanPrepBest = 0
  /// The most moves past your prep in one game.
  public var offPrepBest = 0
  /// The milestones earned, by id: they stay earned.
  public var earned: Set<String> = []
  /// The last game counted, so a game ended again after a takeback counts once.
  public var lastGame: String?
  public init() {}

  enum CodingKeys: String, CodingKey {
    case punished, moments, mates, heldDraws, comebacks, smothered, beaten, cleanPrep, cleanPrepBest, offPrepBest, earned, lastGame
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func int(_ key: CodingKeys) throws -> Int { try c.decodeIfPresent(Int.self, forKey: key) ?? 0 }
    punished = try int(.punished)
    moments = try int(.moments)
    mates = try int(.mates)
    heldDraws = try int(.heldDraws)
    comebacks = try int(.comebacks)
    smothered = try int(.smothered)
    beaten = try int(.beaten)
    cleanPrep = try int(.cleanPrep)
    cleanPrepBest = try int(.cleanPrepBest)
    offPrepBest = try int(.offPrepBest)
    earned = try c.decodeIfPresent(Set<String>.self, forKey: .earned) ?? []
    lastGame = try c.decodeIfPresent(String.self, forKey: .lastGame)
  }
}

/// One finished game, as the milestones read it.
public struct MilestoneGame: Equatable, Sendable {
  public var id: String
  public var how: Ending
  /// Where the game ended.
  public var fen: String
  public var color: Color
  /// Your prep at the end: nil where it asked nothing (Middlegame, or a prep that ran out before asking).
  public var prep: PrepStatus?
  public var punished: Int
  public var moments: Int
  public var offPrep: Int
  /// Your worst score all game, from your side.
  public var low: Double?
  /// The game ended in a draw held from a lost ending.
  public var heldDraw: Bool
  /// The opponent's rating.
  public var opponent: Int
  public init(
    id: String, how: Ending, fen: String, color: Color, prep: PrepStatus?, punished: Int = 0, moments: Int = 0, offPrep: Int = 0,
    low: Double? = nil, heldDraw: Bool = false, opponent: Int
  ) {
    self.id = id
    self.how = how
    self.fen = fen
    self.color = color
    self.prep = prep
    self.punished = punished
    self.moments = moments
    self.offPrep = offPrep
    self.low = low
    self.heldDraw = heldDraw
    self.opponent = opponent
  }
}

/// How far behind a win must come back from for Comeback, from your side: a lost position.
public let COMEBACK_FROM: Double = -RESULT_WIN_CP

/// A smothered mate: the mated king's every neighbor square holds one of its own pieces, so
/// only a knight can be giving the check.
public func isSmotheredMate(_ fen: String) -> Bool {
  guard positionStatus(fen).checkmate else { return false }
  let mated = fenTurn(fen)
  let pieces = piecesFromFen(fen)
  guard let king = pieces.first(where: { $0.type == .k && $0.color == mated })?.square else { return false }
  let file = Int(king.unicodeScalars.first!.value) - 97
  let rank = Int(String(king.last!))!
  let own = Set(pieces.filter { $0.color == mated }.map(\.square))
  for df in -1...1 {
    for dr in -1...1 where df != 0 || dr != 0 {
      let (f, r) = (file + df, rank + dr)
      guard (0..<8).contains(f), (1...8).contains(r) else { continue }
      let square = String(UnicodeScalar(UInt8(97 + f))) + "\(r)"
      if !own.contains(square) { return false }
    }
  }
  return true
}

extension MilestoneRecord {
  /// A save from before the record: the mates in its game history count.
  public init(games: [GameRecord]) {
    self.init()
    for game in games where game.termination == "checkmate" && game.result == pgnResult(won: true, color: game.color) {
      mates += 1
      if let end = walkSan(game.moves).fens.last, isSmotheredMate(end) { smothered += 1 }
    }
  }

  /// A finished game counted.
  public mutating func count(_ game: MilestoneGame) {
    guard lastGame != game.id else { return }
    lastGame = game.id
    punished += game.punished
    moments += game.moments
    offPrepBest = max(offPrepBest, game.offPrep)
    if game.heldDraw { heldDraws += 1 }
    if game.how == .won {
      mates += 1
      if (game.low ?? 0) <= COMEBACK_FROM { comebacks += 1 }
      if isSmotheredMate(game.fen) { smothered += 1 }
      beaten = max(beaten, game.opponent)
    }
    switch game.prep {
    case .complete:
      cleanPrep += 1
      cleanPrepBest = max(cleanPrepBest, cleanPrep)
    case .off: cleanPrep = 0
    case .on, nil: break
    }
  }
}

/// Days in a row with a round, the longest run of them ever.
public func longestStreak(_ stats: NodeStats) -> Int {
  let day = 86_400_000.0
  let played = stats.days.filter { $0.value.rounds > 0 }.map(\.key).sorted()
  var best = 0
  var run = 0
  var previous: String?
  for key in played {
    // A day's noon, so a daylight-saving shift cannot skip or repeat a day.
    let p = key.split(separator: "-").map { Int($0)! }
    let noon = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))!
    let yesterday = dayKey(noon.timeIntervalSince1970 * 1000 - day)
    run = previous == yesterday ? run + 1 : 1
    best = max(best, run)
    previous = key
  }
  return best
}

private let STREAKS = [7, 30, 60, 90, 100, 180, 365]
private let GAMES = [100, 1000, 10_000]
private let COLLECTOR = [5, 10]
private let GROWING = [50, 100, 250]
/// Full moves deep for Deep Book.
public let DEEP_BOOK_MOVES = 15

private func grouped(_ n: Int) -> String {
  n >= 1000 ? "\(grouped(n / 1000)),\(String(format: "%03d", n % 1000))" : "\(n)"
}

private func short(_ n: Int) -> String { n >= 1000 && n % 1000 == 0 ? "\(n / 1000)k" : "\(n)" }

/// Your own moves in your Playbooks, both sides.
public func playbookMoves(_ reps: [Playbook]) -> Int {
  reps.reduce(0) { total, rep in total + rep.nodes.values.filter { fenTurn($0.fenBefore) == rep.color }.count }
}

/// Your Playbooks' deepest line, in full moves.
public func deepestLine(_ reps: [Playbook]) -> Int {
  reps.flatMap { leafLines($0) }.map { ($0.sans.count + 1) / 2 }.max() ?? 0
}

/// Every milestone with how far along it is, in the order they are listed. `tree` reads All
/// Green; without it All Green counts only once kept.
public func milestones(_ state: AppState, _ tree: OpeningTree?) -> [Milestone] {
  let r = state.milestoneRecord
  let streak = Double(longestStreak(state.score.global))
  let games = Double(ACTIVITY_MODES.reduce(0) { $0 + (state.score.global.byMode[$1]?.rounds ?? 0) })
  let formScores = [state.form.openings, state.form.black].flatMap(\.values)
  let green = formScores.contains { (formOf($0) ?? 0) >= CURVE_GREEN }
  let perfect = formScores.contains { $0.count >= FORM_ANSWERS && $0.allSatisfy { $0 == 1 } }
  let allGreen = tree.map { t in curveGate(state, t) }.map { $0.openings > 0 && $0.allGreen } ?? false
  let owned = state.ownedFamilies(.w).count + state.ownedFamilies(.b).count
  let all = openingList(.w).count + openingList(.b).count
  let moves = playbookMoves(state.playbookList)
  let deepest = deepestLine(state.playbookList)
  func b(_ yes: Bool) -> Double { yes ? 1 : 0 }

  func once(_ id: String, _ name: String, _ detail: String, _ done: Bool) -> Milestone {
    Milestone(id: id, kind: .once, name: name, detail: detail, label: name, target: 1, value: b(done))
  }
  func count(_ id: String, _ name: String, _ detail: String, _ target: Int, _ value: Int, label: String? = nil) -> Milestone {
    Milestone(id: id, kind: .count, name: name, detail: detail, label: label ?? name, target: Double(target), value: Double(value))
  }

  var list: [Milestone] = [
    once("punishment", "Punishment", "First blunder punished", r.punished > 0),
    once("first-mate", "First Mate", "First checkmate you give", r.mates > 0),
    count("consistency", "Consistency", "Prep complete in 10 games in a row", 10, r.cleanPrepBest),
    count("extended-punishment", "Extended Punishment", "50 blunders punished", 50, r.punished),
    count("momentous", "Momentous", "25 moments found", 25, r.moments),
    once("escape-artist", "Escape Artist", "First held draw from \u{2212}3 or worse", r.heldDraws > 0),
    once("comeback", "Comeback", "A win after being \u{2212}3 or worse", r.comebacks > 0),
    once("smothered", "Smothered", "A smothered mate", r.smothered > 0),
    once("bot-basher", "Bot Basher", "Beat the 1600 bot", r.beaten >= 1600),
    once("brilliant-bot-basher", "Brilliant Bot Basher", "Beat the 2000 bot", r.beaten >= 2000),
    count("deep-run", "Deep Run", "30 moves past prep in one run", 30, r.offPrepBest),
    count("deeper-run", "Deeper Run", "50 moves past prep in one run", 50, r.offPrepBest),
    count("marathon", "Marathon", "100 moves past prep in one run", 100, r.offPrepBest),
  ]
  list += STREAKS.map {
    Milestone(id: "streak-\($0)", kind: .streak, name: "Streak", detail: "\($0) days in a row", label: "\($0) days", target: Double($0), value: streak)
  }
  list += GAMES.map { count("games-\($0)", "Games", "\(grouped($0)) games", $0, Int(games), label: "\(short($0)) games") }
  list += [once("all-green", "All Green", "Every opening you own green at once", allGreen)]
  list += COLLECTOR.map { count("collector-\($0)", "Collector", "Own \($0) openings", $0, owned, label: "\($0) openings") }
  list += [
    count("collector-all", "Collector", "Own all \(all) openings", all, owned, label: "All openings"),
    once("green-light", "Green Light", "Your first opening reaches green form", green),
    once("perfect-form", "Perfect Form", "An opening's last 10 answers all perfect", perfect),
    once("level-up", "Level Up", "Your first growth level opens", !state.levelsOpened.subtracting([0]).isEmpty),
  ]
  list += GROWING.map { count("growing-\($0)", "Growing", "Playbook reaches \($0) moves", $0, moves, label: "\($0) moves") }
  list += [count("deep-book", "Deep Book", "A line in your Playbook \(DEEP_BOOK_MOVES) moves deep", DEEP_BOOK_MOVES, deepest)]
  for i in list.indices where r.earned.contains(list[i].id) { list[i].kept = true }
  return list
}

/// The group a milestone belongs to, which names its badge icon and its Game Center image.
public func milestoneGroup(_ id: String) -> String {
  switch id {
  case "punishment", "extended-punishment", "momentous": "tactics"
  case "first-mate", "smothered": "checkmates"
  case "comeback", "escape-artist": "fightbacks"
  case "bot-basher", "brilliant-bot-basher": "bot-basher"
  case "deep-run", "deeper-run", "marathon": "runs"
  case "consistency", "green-light", "perfect-form", "all-green": "form"
  case _ where id.hasPrefix("streak-"): "streak"
  case _ where id.hasPrefix("games-"): "games"
  case _ where id.hasPrefix("collector-"): "collector"
  default: "playbook"
  }
}

public func earned(_ milestone: Milestone) -> Bool { milestone.kept || milestone.value >= milestone.target }

/// How close an unearned milestone is, 0...1.
public func progress(_ milestone: Milestone) -> Double {
  earned(milestone) ? 1 : max(0, min(1, milestone.value / milestone.target))
}

/// The unearned milestones closest to done, first. Ties keep the list's own order.
public func nextUp(_ list: [Milestone], _ count: Int) -> [Milestone] {
  Array(list.filter { !earned($0) }.jsSorted { progress($1) - progress($0) }.prefix(count))
}

extension AppState {
  /// Milestones earned now are kept, so they stay earned whatever their count reads later.
  /// Returns those newly kept.
  @discardableResult
  public mutating func keepMilestones(_ tree: OpeningTree?) -> [Milestone] {
    keepListing(tree).fresh
  }

  /// A finished game counted toward the milestones, and what it earned kept.
  @discardableResult
  public mutating func countMilestones(_ game: MilestoneGame, _ tree: OpeningTree?) -> [Milestone] {
    countListing(game, tree).fresh
  }

  /// A finished game counted, as `countMilestones`, with every milestone as it reads now (for Game Center).
  public mutating func countListing(_ game: MilestoneGame, _ tree: OpeningTree?) -> (fresh: [Milestone], all: [Milestone]) {
    milestoneRecord.count(game)
    return keepListing(tree)
  }

  private mutating func keepListing(_ tree: OpeningTree?) -> (fresh: [Milestone], all: [Milestone]) {
    var all = milestones(self, tree)
    let fresh = all.filter { earned($0) && !$0.kept }
    milestoneRecord.earned.formUnion(fresh.map(\.id))
    for i in all.indices where !all[i].kept && earned(all[i]) { all[i].kept = true }
    return (fresh, all)
  }
}
