import Foundation

/// How each part of the save merges across devices. Anything not listed: an object merges key
/// by key, anything else takes the latest change.
public let SAVE_SCHEMA: SyncSchema = {
  var rules: [([String], SyncPolicy)] = [
    (["pawns"], .counter),
    (["playGamesPlayed"], .counter),
    (["families", "bought", "*"], .counter),
    (["strength", "moves"], .counter),
    (["endgames", "rounds"], .counter),
    (["score", "lineRounds"], .counter),
    (["unlocked"], .set),
    (["credited"], .set),
    (["cashUnlocked"], .set),
    (["levelsOpened"], .set),
    (["settings", "seenTips"], .set),
    (["families", "off"], .set),
    (["endgames", "families"], .set),
    (["endgames", "seenIntros"], .set),
    (["playbookOrder"], .ordered),
    (["playbooks", "*", "rootChildren"], .ordered),
    (["playbooks", "*", "nodes", "*", "children"], .ordered),
    (["settings", "favoriteOpenings"], .ordered),
    (["events"], .log(cap: EVENT_CAP, sortKey: "at", newestFirst: false)),
    (["games"], .log(cap: GAMES_CAP, sortKey: "at", newestFirst: true)),
    (["log"], .log(cap: nil, sortKey: "at", newestFirst: false)),
    (["mistakes"], .log(cap: MISTAKE_LIMIT, sortKey: "at", newestFirst: false)),
    (["score", "rounds"], .log(cap: nil, sortKey: "at", newestFirst: false)),
    (["endgames", "saved"], .log(cap: SAVED_ENDGAMES_CAP, sortKey: "at", newestFirst: true)),
    (["form", "openings", "*"], .tail(cap: FORM_ANSWERS)),
    (["form", "black", "*"], .tail(cap: FORM_ANSWERS)),
    (["formAtMove", "white", "*"], .tail(cap: FORM_ANSWERS)),
    (["formAtMove", "black", "*"], .tail(cap: FORM_ANSWERS)),
    (["endgames", "results", "*"], .tail(cap: FORM_ROUNDS)),
    (["endgames", "progress", "*", "successDays"], .tail(cap: ENDGAME_MASTERY_DAYS)),
    (["cards", "*"], .replace),
    (["endgames", "cards", "*"], .replace),
    (["pawnStreak"], .replace),
    (["milestones", "earned"], .set),
    (["milestones", "beaten"], .max),
    (["milestones", "cleanPrepBest"], .max),
    (["milestones", "offPrepBest"], .max),
  ]
  for count in ["punished", "moments", "mates", "heldDraws", "comebacks", "smothered"] {
    rules.append((["milestones", count], .counter))
  }
  for stats in [["score", "global"], ["score", "nodes", "*"]] {
    rules += [
      (stats + ["answered"], .counter), (stats + ["correct"], .counter), (stats + ["bestRun"], .max),
      (stats + ["byMode", "*", "rounds"], .counter), (stats + ["byMode", "*", "answered"], .counter),
      (stats + ["byMode", "*", "correct"], .counter),
      (stats + ["days", "*", "rounds"], .counter), (stats + ["days", "*", "answered"], .counter),
      (stats + ["days", "*", "correct"], .counter),
    ]
  }
  for record in ["runRecord", "middlegame"] {
    for run in [[record, "global"], [record, "openings", "*"]] {
      rules += [
        (run + ["best"], .max), (run + ["runs"], .counter), (run + ["ended"], .counter),
        (run + ["recent"], .tail(cap: RECENT_RUNS)), (run + ["history"], .tail(cap: HISTORY_RUNS)),
      ]
    }
  }
  return SyncSchema(rules)
}()

/// Whether a save has anything worth keeping: a fresh install's doesn't.
public func hasProgress(_ state: AppState) -> Bool {
  state.pawns != 0 || !state.games.isEmpty || !state.playbooks.isEmpty || !state.unlocked.isEmpty
    || state.playGamesPlayed > 0
}

/// The save every device's events build on: the first device's save when sync began,
/// or a device's save the player chose over it.
public struct SyncStart: Equatable, Sendable, Codable {
  public var id: String
  public var device: String
  public var deviceName: String
  public var at: Double
  /// The player picked this device's save over the one in iCloud.
  public var chosen: Bool
  /// The save had no progress: its events go on top of any other start.
  public var fresh: Bool
  public var state: SyncValue

  public init(id: String, device: String, deviceName: String, at: Double, chosen: Bool, fresh: Bool, state: SyncValue) {
    self.id = id
    self.device = device
    self.deviceName = deviceName
    self.at = at
    self.chosen = chosen
    self.fresh = fresh
    self.state = state
  }
}

/// Something bought with pawns: the item's id (a Shop item, or an opening) and its price.
public struct SyncSpend: Equatable, Sendable, Codable {
  public var item: String
  public var price: Int

  public init(item: String, price: Int) {
    self.item = item
    self.price = price
  }
}

/// One saved change on one device. Events never change once made.
public struct SyncEvent: Equatable, Sendable, Codable {
  public var device: String
  public var deviceName: String
  /// This device's count: its first event is 1.
  public var seq: Int
  public var at: Double
  /// The start it was made on.
  public var start: String
  public var ops: [SyncOp]
  /// What it bought with pawns; nil when nothing.
  public var spend: [SyncSpend]?

  public var id: String { "\(device)-\(seq)" }

  public init(device: String, deviceName: String, seq: Int, at: Double, start: String, ops: [SyncOp], spend: [SyncSpend]? = nil) {
    self.device = device
    self.deviceName = deviceName
    self.seq = seq
    self.at = at
    self.start = start
    self.ops = ops
    self.spend = spend
  }

  /// The pawns it adds or takes.
  public var pawns: Int64 { ops.filter { $0.path == ["pawns"] && $0.kind == .add }.compactMap(\.delta).reduce(0, +) }
}

/// The order events replay in: by time, then device, then the device's count.
public func syncOrder(_ a: SyncEvent, _ b: SyncEvent) -> Bool {
  if a.at != b.at { return a.at < b.at }
  if a.device != b.device { return a.device < b.device }
  return a.seq < b.seq
}

/// The purchases in a change: the "buy" entries it added to the event log.
public func syncSpends(_ ops: [SyncOp]) -> [SyncSpend] {
  ops.filter { $0.path == ["events"] && $0.kind == .list }.flatMap { $0.adds ?? [] }.compactMap { added in
    guard case .string("buy") = added["kind"], case .string(let item) = added["picked"], let price = added["count"]?.int else { return nil }
    return SyncSpend(item: item, price: Int(price))
  }
}

/// The start every device follows: the latest one a player chose, else the earliest with
/// progress, else the earliest.
public func winningStart(_ starts: [SyncStart]) -> SyncStart? {
  let byTime = starts.sorted { $0.at != $1.at ? $0.at < $1.at : $0.device < $1.device }
  return byTime.last(where: \.chosen) ?? byTime.first { !$0.fresh } ?? byTime.first
}

/// A purchase undone in a replay: another device spent the pawns first.
public struct SyncSkip: Equatable, Sendable {
  public var event: SyncEvent
  /// The spend that came first: the last one before it from another device.
  public var first: SyncEvent?

  public init(event: SyncEvent, first: SyncEvent?) {
    self.event = event
    self.first = first
  }
}

public struct SyncReplay: Equatable, Sendable {
  public var state: SyncValue
  public var skipped: [SyncSkip]
}

/// The save the events make from `start`, in time order. Events made on another start count
/// only if that start was fresh. A purchase that would take the pawns below zero is undone
/// whole: the earlier spend keeps the pawns.
public func syncReplay(_ start: SyncStart, _ starts: [SyncStart], _ events: [SyncEvent], _ schema: SyncSchema = SAVE_SCHEMA) -> SyncReplay {
  let fresh = Set(starts.filter(\.fresh).map(\.id))
  let kept = events.filter { $0.start == start.id || fresh.contains($0.start) }.sorted(by: syncOrder)
  var state = start.state
  var skipped: [SyncSkip] = []
  var spends: [SyncEvent] = []
  for event in kept {
    if event.spend != nil, (state["pawns"]?.int ?? 0) + event.pawns < 0 {
      skipped.append(SyncSkip(event: event, first: spends.last { $0.device != event.device }))
      continue
    }
    if event.spend != nil { spends.append(event) }
    state = syncApply(event.ops, to: state, schema)
  }
  return SyncReplay(state: state, skipped: skipped)
}
