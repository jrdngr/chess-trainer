import Foundation
import Model

/// This device as sync knows it: an id made up on first launch, and its model ("iPhone").
public struct SyncDevice: Equatable, Sendable, Codable {
  public var id: String
  public var name: String
  /// The count of this device's latest event, kept apart from the save's sync record so an id
  /// never comes again when the record goes (a reset, or sync starting over).
  public var seq = 0

  init(id: String, name: String) {
    self.id = id
    self.name = name
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
  }
}

/// The save's sync record on this device: the starts it knows, every event (its own and
/// other devices'), and what has gone up to iCloud.
struct SyncLedger: Codable, Sendable {
  /// The start this device's new events build on.
  var current: String
  var starts: [SyncStart] = []
  /// This device's count of events.
  var seq = 0
  /// Ids of starts and events iCloud has.
  var sent: Set<String> = []
  /// This device's undone purchases already put in a notice.
  var noticed: Set<String> = []
  /// Those in the notice not dismissed yet.
  var refunds: [SyncSkip]?
  /// The latest time of any event: a new one goes after it, whatever this device's clock says.
  var latest: Double = 0
  /// What the save was last replayed from: the starts and other devices' events then.
  var replayed: String?
}

/// The player's choice when this device has its own progress and iCloud has a different save.
public struct SyncChoice: Equatable, Sendable {
  /// This device's model.
  public var device: String
  /// The model of the device whose save is in iCloud.
  public var other: String

  public init(device: String, other: String) {
    self.device = device
    self.other = other
  }

  /// The other device as the sheet names it: "iPad", or "other iPhone" when both are iPhones.
  private var otherName: String { other == device ? "other \(other)" : other }

  public var title: String { "Two saves" }
  public var body: String { "This \(device) and your \(otherName) both have progress. Which do you want to keep?" }
  public var keepLabel: String { "Keep this \(device)'s" }
  public var useLabel: String { "Use \(otherName)'s" }
}

/// Whether progress is reaching iCloud, as Settings shows it.
public enum SyncStatus: String, Sendable {
  case on = "On"
  case signedOut = "Signed out of iCloud"
  case off = "Off for this app"
}

/// One thing iCloud keeps: a start or an event. Each is written once. Names carry the save's
/// folder id; records under any other id came from older versions' profiles and are passed over.
public enum SyncRecord: Equatable, Sendable {
  case start(SyncStart)
  case event(SyncEvent)

  /// Its name in iCloud.
  public var id: String {
    switch self {
    case .start(let start): "start.\(SavePaths.mainId).\(start.id)"
    case .event(let event): "event.\(SavePaths.mainId).\(event.id)"
    }
  }

  /// The start's or event's own id, for a record of the save.
  static func item(_ id: String) -> String? {
    let parts = id.split(separator: ".", maxSplits: 2).map(String.init)
    guard parts.count == 3, parts[0] != "profile", parts[1] == SavePaths.mainId else { return nil }
    return parts[2]
  }
}

/// Purchases undone because another device spent the pawns first.
public struct RefundNotice: Equatable, Sendable {
  public struct Row: Equatable, Sendable {
    public var name: String
    public var price: Int

    public init(name: String, price: Int) {
      self.name = name
      self.price = price
    }
  }

  public var title: String
  public var body: String
  public var rows: [Row]
}

/// The notice for purchases this device made that another device's earlier spend undid.
/// `device` is the model of this device, so a spend from the same model reads "your other iPhone".
public func refundNotice(_ skips: [SyncSkip], device: String) -> RefundNotice? {
  guard !skips.isEmpty else { return nil }
  let rows = skips.flatMap { $0.event.spend ?? [] }.map { RefundNotice.Row(name: spendName($0.item), price: $0.price) }
  let total = rows.reduce(0) { $0 + $1.price }
  let other = skips.compactMap(\.first).last.map { $0.deviceName == device ? "other \($0.deviceName)" : $0.deviceName } ?? "other device"
  return RefundNotice(title: "Unlocks returned", body: "Your \(other) spent these pawns first. Returning \(total) pawns.", rows: rows)
}

private func spendName(_ item: String) -> String {
  shopItem(item)?.name ?? styleItem(item)?.name ?? curatedOpening(item)?.name ?? item
}

extension AppStore {
  private var ledgerFile: String { sibling(SavePaths.save, "sync.json") }
  private var eventsFile: String { sibling(SavePaths.save, "sync-events.jsonl") }

  /// This device's id and model for sync, made up on first launch. It stays out of the
  /// device's backups: a device restored from one is a device of its own.
  func loadSyncDevice() {
    if let data = try? storage.read(syncDeviceFile), let saved = try? JSONDecoder().decode(SyncDevice.self, from: data) {
      syncDevice = saved
    } else {
      syncDevice = SyncDevice(id: UUID().uuidString.lowercased(), name: deviceName)
    }
    try? storage.writeDeviceOnly(syncDeviceFile, JSONEncoder().encode(syncDevice))
  }

  private var syncDeviceFile: String { "sync-device.json" }

  /// This device's events have counted to `seq`: a later record of the save counts on from there.
  private func countedTo(_ seq: Int) {
    guard seq > syncDevice.seq else { return }
    syncDevice.seq = seq
    let (shared, device, file) = (SharedStorage(storage: storage), syncDevice, syncDeviceFile)
    saveQueue.run { try? shared.storage.writeDeviceOnly(file, JSONEncoder().encode(device)) }
  }

  /// Purchases this device made that another device's earlier spend undid, not seen yet.
  public var refundNotice: RefundNotice? { Game.refundNotice(refundSkips, device: syncDevice.name) }

  /// The refund notice, seen.
  public func dismissRefundNotice() {
    refundSkips = []
    guard ledger?.refunds != nil else { return }
    ledger?.refunds = nil
    writeLedger()
  }

  // MARK: The save

  /// Open the save's sync record and replay what came in while the app was closed. A save seen
  /// by sync for the first time becomes a start; a reset one starts fresh on every device
  /// (`chosen`).
  func openLedger(chosen: Bool = false) {
    settleSaves()
    ledger = nil
    syncEvents = []
    syncBase = nil
    syncChoice = nil
    refundSkips = []
    guard !saveBlocked, !syncHeld, let base = try? SyncValue.of(state) else { return }
    syncBase = base
    if !chosen, let saved = storedLedger() {
      countedTo(saved.seq)
      ledger = saved
      refundSkips = saved.refunds ?? []
      syncEvents = storedEvents()
      // A record with no start of this device's yet: the save it has here, if any, becomes one.
      if saved.current.isEmpty && hasProgress(state) { addStart(chosen: false) }
      // The save already holds every event replayed last time and this device's own since.
      if saved.replayed != replayKey(saved) || winningStart(saved.starts)?.id != saved.current { resolveSync() }
      return
    }
    storage.remove(eventsFile)
    ledger = SyncLedger(current: "")
    addStart(chosen: chosen)
    resolveSync()
  }

  /// The save as it is now becomes this device's start: every device follows a chosen one.
  private func addStart(chosen: Bool) {
    settleSaves()
    guard var ledger, let base = syncBase else { return }
    let start = SyncStart(
      id: UUID().uuidString.lowercased(), device: syncDevice.id, deviceName: syncDevice.name, at: Env.now(),
      chosen: chosen, fresh: !hasProgress(state), state: base)
    ledger.starts.append(start)
    ledger.current = start.id
    self.ledger = ledger
    writeLedger()
    syncChanged?()
  }

  private func storedLedger() -> SyncLedger? {
    guard let data = try? storage.read(ledgerFile) else { return nil }
    return try? JSONDecoder().decode(SyncLedger.self, from: data)
  }

  private func storedEvents() -> [SyncEvent] {
    guard let data = try? storage.read(eventsFile) else { return [] }
    return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(SyncEvent.self, from: Data($0)) }
  }

  private func writeLedger() {
    guard let ledger else { return }
    let (shared, file) = (SharedStorage(storage: storage), ledgerFile)
    saveQueue.run { try? shared.storage.write(file, JSONEncoder().encode(ledger)) }
  }

  /// Sync starts over here: the save's record goes, and the next opening makes the save a new start.
  func forgetSync() {
    settleSaves()
    if let saved = storedLedger() { countedTo(saved.seq) }
    storage.remove(ledgerFile)
    storage.remove(eventsFile)
    syncRestart = true
  }

  /// Events added to the file and the list.
  private func keep(_ events: [SyncEvent]) {
    guard !events.isEmpty else { return }
    let (shared, file) = (SharedStorage(storage: storage), eventsFile)
    saveQueue.run {
      var lines = Data()
      for event in events {
        guard let line = try? JSONEncoder().encode(event) else { continue }
        lines.append(line)
        lines.append(UInt8(ascii: "\n"))
      }
      try? shared.storage.append(file, lines)
    }
    syncEvents += events
  }

  /// The change a save made, as this device's next event.
  /// `ops` take the save from the last event's to `after`.
  func recordSync(_ after: SyncValue, _ ops: [SyncOp]) {
    guard var ledger, !ledger.current.isEmpty else { return }
    syncBase = after
    guard !ops.isEmpty else { return }
    let spends = syncSpends(ops)
    ledger.seq = max(ledger.seq, syncDevice.seq) + 1
    countedTo(ledger.seq)
    ledger.latest = max(Env.now(), ledger.latest + 1)
    let event = SyncEvent(
      device: syncDevice.id, deviceName: syncDevice.name, seq: ledger.seq, at: ledger.latest, start: ledger.current,
      ops: ops, spend: spends.isEmpty ? nil : spends)
    self.ledger = ledger
    keep([event])
    writeLedger()
    syncChanged?()
  }

  /// The replay rules, the starts and other devices' events a replay works from. A change to
  /// the rules bumps the first number, so every save is replayed once under the new ones.
  private func replayKey(_ ledger: SyncLedger) -> String {
    "3/\(ledger.starts.count)/\(syncEvents.count { $0.device != syncDevice.id })"
  }

  /// Follow the winning start and replay every event on it. While this device is on its own
  /// start and has progress there, another device's start with progress takes over only when the
  /// player says so; one without progress gives way to this device's save.
  func resolveSync() {
    settleSaves()
    guard var ledger, let winner = winningStart(ledger.starts) else { return }
    if winner.id != ledger.current {
      let current = ledger.starts.first { $0.id == ledger.current }
      if let current, current.device == syncDevice.id, hasProgress(state), !winner.chosen {
        if let theirs = try? syncReplay(winner, syncEvents).state.decoded(AppState.self), !hasProgress(theirs) {
          addStart(chosen: true)
          return resolveSync()
        }
        syncChoice = SyncChoice(device: syncDevice.name, other: winner.deviceName)
        return
      }
      ledger.current = winner.id
    }
    syncChoice = nil
    let replay = syncReplay(winner, syncEvents)
    // Read as a save is read, so a start from an older version comes in as it would on launch.
    guard let data = try? JSONEncoder().encode(replay.state), var next = try? decodeSave(data) else { return }
    next.version = SAVE_VERSION
    // Playbook Pro is what the App Store says on this device, not what another device's save
    // says: sync neither brings it nor takes it away.
    // Until StoreKit has checked, Pro the events bring stays: this device may own it too.
    if state.paidUnlock && !next.paidUnlock {
      next.credit(.unlock, transaction: state.credited.subtracting(next.credited).sorted().first ?? "sync")
    } else if !state.paidUnlock && next.paidUnlock {
      if proChecked { next.withdrawPro() } else { proFromSync = true }
    }
    next.holdToUnlocks()
    // The run's Random styles were drawn here and aren't saved, and neither is what the
    // capped lists had put on their ends.
    next.drawnStyles = state.drawnStyles
    next.tailAppends = state.tailAppends
    adopt(next)
    let unseen = replay.skipped.filter { $0.event.device == syncDevice.id && !ledger.noticed.contains($0.event.id) }
    if !unseen.isEmpty {
      ledger.refunds = (ledger.refunds ?? []) + unseen
      ledger.noticed.formUnion(unseen.map(\.event.id))
    }
    refundSkips = ledger.refunds ?? []
    ledger.replayed = replayKey(ledger)
    self.ledger = ledger
    writeLedger()
  }

  /// The save becomes `next` without an event: what sync made, or this device's Pro put right.
  private func adopt(_ next: AppState) {
    guard next != state else { return }
    state = next
    if let data = try? JSONEncoder().encode(state) {
      try? storage.write(SavePaths.save, data)
      syncBase = try? SyncValue(json: data)
    }
  }

  /// StoreKit has checked, this launch, whether this device owns Playbook Pro. Pro that sync
  /// brought in before then goes when it doesn't, as sync would have taken it.
  public func finishProCheck(owned: Bool) {
    proChecked = true
    guard proFromSync else { return }
    proFromSync = false
    settleSaves()
    guard !(owned && !dev.ignoreStoreUnlock), ledger != nil else { return }
    var next = state
    next.withdrawPro()
    next.holdToUnlocks()
    adopt(next)
  }

  /// The player's answer: keep this device's progress (it becomes the save every device
  /// follows), or take iCloud's (this device's save is kept beside it).
  public func chooseSync(keepThisDevice: Bool) {
    settleSaves()
    guard syncChoice != nil, var ledger, let winner = winningStart(ledger.starts) else { return }
    syncChoice = nil
    if keepThisDevice {
      addStart(chosen: true)
    } else {
      if let data = try? JSONEncoder().encode(state) {
        let stamp = Int(Env.now() / 1000)
        try? storage.write(sibling(SavePaths.save, "playbook-before-sync-\(stamp).json"), data)
      }
      ledger.current = winner.id
      self.ledger = ledger
      writeLedger()
    }
    resolveSync()
  }

  // MARK: iCloud

  /// What iCloud doesn't have yet: this device's starts and events.
  public func syncPending() -> [SyncRecord] {
    guard let ledger else { return [] }
    return ledger.starts.filter { $0.device == syncDevice.id && !ledger.sent.contains($0.id) }.map(SyncRecord.start)
      + syncEvents.filter { $0.device == syncDevice.id && !ledger.sent.contains($0.id) }.map(SyncRecord.event)
  }

  /// iCloud lost everything (another account, its data cleared, or another environment): all of it goes up again.
  public func syncForgetSent() {
    ledger?.sent = []
    writeLedger()
  }

  /// iCloud has these now.
  public func syncSent(_ ids: [String]) {
    ledger?.sent.formUnion(ids.compactMap(SyncRecord.item))
    writeLedger()
  }

  /// Records from iCloud, made on other devices: the save becomes what every device's events
  /// make together.
  public func syncReceive(_ records: [SyncRecord]) {
    settleSaves()
    guard var ledger else { return }
    var knownStarts = Set(ledger.starts.map(\.id))
    var known = Set(syncEvents.map(\.id))
    var newStarts: [SyncStart] = []
    var new: [SyncEvent] = []
    for record in records {
      switch record {
      case .start(let start) where start.device != syncDevice.id && knownStarts.insert(start.id).inserted:
        newStarts.append(start)
      case .event(let event) where event.device != syncDevice.id && known.insert(event.id).inserted:
        new.append(event)
      default:
        break
      }
    }
    guard !newStarts.isEmpty || !new.isEmpty else { return }
    ledger.starts += newStarts
    ledger.latest = max(ledger.latest, new.map(\.at).max() ?? 0)
    ledger.sent.formUnion(newStarts.map(\.id) + new.map(\.id))
    self.ledger = ledger
    writeLedger()
    keep(new)
    resolveSync()
  }
}
