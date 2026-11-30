import Foundation
import Model

/// This device as sync knows it: an id made up on first launch, and its model ("iPhone").
public struct SyncDevice: Equatable, Sendable, Codable {
  public var id: String
  public var name: String
}

/// A profile's sync record on this device: the starts it knows, every event (its own and
/// other devices'), and what has gone up to iCloud.
struct SyncLedger: Codable {
  /// The start this device's new events build on.
  var current: String
  var starts: [SyncStart] = []
  /// This device's count of events.
  var seq = 0
  /// Ids of starts and events iCloud has.
  var sent: Set<String> = []
  /// This device's undone purchases already put in a notice.
  var noticed: Set<String> = []
  /// The latest time of any event: a new one goes after it, whatever this device's clock says.
  var latest: Double = 0
}

/// The player's choice when this device has its own progress and iCloud has a different save.
public struct SyncChoice: Equatable, Sendable {
  /// The device whose save is in iCloud.
  public var deviceName: String

  public init(deviceName: String) { self.deviceName = deviceName }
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
  shopItem(item)?.name ?? curatedOpening(item)?.name ?? item
}

extension AppStore {
  private var ledgerFile: String { sibling(ProfileList.savePath(profiles.active), "sync.json") }
  private var eventsFile: String { sibling(ProfileList.savePath(profiles.active), "sync-events.jsonl") }

  /// This device's id and model for sync, made up on first launch.
  func loadSyncDevice() {
    if let data = try? storage.read("sync-device.json"), let saved = try? JSONDecoder().decode(SyncDevice.self, from: data) {
      syncDevice = saved
    } else {
      syncDevice = SyncDevice(id: UUID().uuidString.lowercased(), name: deviceName)
      try? storage.write("sync-device.json", JSONEncoder().encode(syncDevice))
    }
  }

  /// Purchases this device made that another device's earlier spend undid, not seen yet.
  public var refundNotice: RefundNotice? { Game.refundNotice(refundSkips, device: syncDevice.name) }

  /// The refund notice, seen.
  public func dismissRefundNotice() { refundSkips = [] }

  /// Open the active profile's sync record. A profile seen for the first time starts from its
  /// save; a reset one starts fresh on every device (`chosen`).
  func openLedger(chosen: Bool = false) {
    ledger = nil
    syncEvents = []
    syncBase = nil
    syncChoice = nil
    refundSkips = []
    guard !saveBlocked, !backupHeld, let base = try? SyncValue.of(state) else { return }
    syncBase = base
    if let data = try? storage.read(ledgerFile), let saved = try? JSONDecoder().decode(SyncLedger.self, from: data) {
      ledger = saved
      syncEvents = readEvents()
      return
    }
    storage.remove(eventsFile)
    ledger = SyncLedger(current: "")
    addStart(chosen: chosen)
  }

  /// The save as it is now becomes this device's start: every device follows a chosen one.
  private func addStart(chosen: Bool) {
    guard var ledger, let base = syncBase else { return }
    let start = SyncStart(
      id: UUID().uuidString.lowercased(), device: syncDevice.id, deviceName: syncDevice.name, at: Env.now(),
      chosen: chosen, fresh: !hasProgress(state), state: base)
    ledger.starts.append(start)
    ledger.current = start.id
    self.ledger = ledger
    writeLedger()
  }

  private func readEvents() -> [SyncEvent] {
    guard let data = try? storage.read(eventsFile) else { return [] }
    return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(SyncEvent.self, from: Data($0)) }
  }

  private func writeLedger() {
    guard let ledger else { return }
    try? storage.write(ledgerFile, JSONEncoder().encode(ledger))
  }

  private func keep(_ events: [SyncEvent]) {
    guard !events.isEmpty else { return }
    var lines = Data()
    for event in events {
      guard let line = try? JSONEncoder().encode(event) else { continue }
      lines.append(line)
      lines.append(UInt8(ascii: "\n"))
    }
    try? storage.append(eventsFile, lines)
    syncEvents += events
  }

  /// The change a save made, as this device's next event.
  func recordSync(_ saved: Data) {
    guard var ledger, let before = syncBase, let after = try? SyncValue(json: saved) else { return }
    syncBase = after
    let ops = syncDiff(before, after, SAVE_SCHEMA)
    guard !ops.isEmpty else { return }
    let spends = syncSpends(ops)
    ledger.seq += 1
    ledger.latest = max(Env.now(), ledger.latest + 1)
    let event = SyncEvent(
      device: syncDevice.id, deviceName: syncDevice.name, seq: ledger.seq, at: ledger.latest, start: ledger.current,
      ops: ops, spend: spends.isEmpty ? nil : spends)
    self.ledger = ledger
    keep([event])
    writeLedger()
  }

  // MARK: iCloud

  /// The starts and events iCloud doesn't have yet: this device's own.
  public func syncOutbox() -> (starts: [SyncStart], events: [SyncEvent]) {
    guard let ledger else { return ([], []) }
    return (
      ledger.starts.filter { $0.device == syncDevice.id && !ledger.sent.contains($0.id) },
      syncEvents.filter { $0.device == syncDevice.id && !ledger.sent.contains($0.id) }
    )
  }

  /// iCloud has these now.
  public func syncSent(_ ids: [String]) {
    ledger?.sent.formUnion(ids)
    writeLedger()
  }

  /// Starts and events from iCloud, made on other devices: the save becomes what they all make together.
  public func syncReceive(starts: [SyncStart], events: [SyncEvent]) {
    guard var ledger else { return }
    let knownStarts = Set(ledger.starts.map(\.id))
    let newStarts = starts.filter { !knownStarts.contains($0.id) && $0.device != syncDevice.id }
    let known = Set(syncEvents.map(\.id))
    let new = events.filter { !known.contains($0.id) && $0.device != syncDevice.id }
    guard !newStarts.isEmpty || !new.isEmpty else { return }
    ledger.starts += newStarts
    ledger.latest = max(ledger.latest, new.map(\.at).max() ?? 0)
    ledger.sent.formUnion(newStarts.map(\.id) + new.map(\.id))
    self.ledger = ledger
    keep(new)
    writeLedger()
    resolveSync()
  }

  /// Follow the winning start and replay every event on it. This device's own start, with
  /// progress, gives way to another device's only when the player says so.
  func resolveSync() {
    guard var ledger, let winner = winningStart(ledger.starts) else { return }
    if winner.id != ledger.current {
      let current = ledger.starts.first { $0.id == ledger.current }
      if let current, current.device == syncDevice.id, !current.fresh, !winner.chosen {
        syncChoice = SyncChoice(deviceName: winner.deviceName)
        return
      }
      ledger.current = winner.id
    }
    syncChoice = nil
    let replay = syncReplay(winner, ledger.starts, syncEvents)
    guard var next = try? replay.state.decoded(AppState.self) else { return }
    next.holdToUnlocks()
    state = next
    if let data = try? JSONEncoder().encode(state) {
      try? storage.write(ProfileList.savePath(profiles.active), data)
      syncBase = try? SyncValue(json: data)
    }
    let unseen = replay.skipped.filter { $0.event.device == syncDevice.id && !ledger.noticed.contains($0.event.id) }
    refundSkips += unseen
    ledger.noticed.formUnion(unseen.map(\.event.id))
    self.ledger = ledger
    writeLedger()
  }

  /// The player's answer: keep this device's progress (it becomes the save every device
  /// follows), or take iCloud's (this device's save is kept beside it).
  public func chooseSync(keepThisDevice: Bool) {
    guard syncChoice != nil, var ledger, let winner = winningStart(ledger.starts) else { return }
    syncChoice = nil
    if keepThisDevice {
      addStart(chosen: true)
    } else {
      if let data = try? JSONEncoder().encode(state) {
        let stamp = Int(Env.now() / 1000)
        try? storage.write(sibling(ProfileList.savePath(profiles.active), "playbook-before-sync-\(stamp).json"), data)
      }
      ledger.current = winner.id
      self.ledger = ledger
      writeLedger()
    }
    resolveSync()
  }
}
