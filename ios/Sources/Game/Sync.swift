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

/// A profile as iCloud keeps it: its name, or that it was deleted, as of `at`.
public struct SyncProfile: Equatable, Sendable, Codable {
  public var id: String
  public var name: String
  public var at: Double
  public var deleted: Bool

  public init(id: String, name: String, at: Double, deleted: Bool = false) {
    self.id = id
    self.name = name
    self.at = at
    self.deleted = deleted
  }
}

/// One thing iCloud keeps: a profile's latest change, or a start or an event of one. Each is
/// written once: a profile's next change is a new record.
public enum SyncRecord: Equatable, Sendable {
  case profile(SyncProfile)
  case start(profile: String, SyncStart)
  case event(profile: String, SyncEvent)

  /// Its name in iCloud.
  public var id: String {
    switch self {
    case .profile(let p): "profile.\(p.id).\(Int64(p.at))"
    case .start(let profile, let start): "start.\(profile).\(start.id)"
    case .event(let profile, let event): "event.\(profile).\(event.id)"
    }
  }

  /// The record a name belongs to: its kind, its profile, and its own id.
  static func parse(_ id: String) -> (kind: String, profile: String, item: String)? {
    let parts = id.split(separator: ".", maxSplits: 2).map(String.init)
    guard parts.count == 3 else { return nil }
    return (parts[0], parts[1], parts[2])
  }
}

/// The profiles iCloud knows of, kept beside the profile list: each one's latest change, and
/// which of them iCloud has.
struct SyncProfiles: Codable {
  var known: [String: SyncProfile] = [:]
  var sent: Set<String> = []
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
  private func ledgerFile(_ profile: String) -> String { sibling(ProfileList.savePath(profile), "sync.json") }
  private func eventsFile(_ profile: String) -> String { sibling(ProfileList.savePath(profile), "sync-events.jsonl") }
  private var syncProfilesFile: String { "sync-profiles.json" }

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

  // MARK: The active profile

  /// Open the active profile's sync record and replay what came in while it was closed. A
  /// profile seen for the first time starts from its save; a reset one starts fresh on every
  /// device (`chosen`).
  func openLedger(chosen: Bool = false) {
    ledger = nil
    syncEvents = []
    syncBase = nil
    syncChoice = nil
    refundSkips = []
    guard !saveBlocked, !syncHeld, let base = try? SyncValue.of(state) else { return }
    syncBase = base
    let profile = profiles.active
    if !chosen, let saved = storedLedger(profile) {
      ledger = saved
      syncEvents = storedEvents(profile)
      // A profile that came from another device has no start of this device's yet: the save
      // it has here, if any, becomes one.
      if saved.current.isEmpty && hasProgress(state) { addStart(chosen: false) }
      // The save already holds every event replayed last time and this device's own since.
      if saved.replayed != replayKey(saved) || winningStart(saved.starts)?.id != saved.current { resolveSync() }
      return
    }
    storage.remove(eventsFile(profile))
    ledger = SyncLedger(current: "")
    addStart(chosen: chosen)
    resolveSync()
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
    syncChanged?()
  }

  private func storedLedger(_ profile: String) -> SyncLedger? {
    guard let data = try? storage.read(ledgerFile(profile)) else { return nil }
    return try? JSONDecoder().decode(SyncLedger.self, from: data)
  }

  private func storedEvents(_ profile: String) -> [SyncEvent] {
    guard let data = try? storage.read(eventsFile(profile)) else { return [] }
    return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(SyncEvent.self, from: Data($0)) }
  }

  private func writeLedger() {
    guard let ledger else { return }
    write(ledger, profiles.active)
  }

  private func write(_ ledger: SyncLedger, _ profile: String) {
    try? storage.write(ledgerFile(profile), JSONEncoder().encode(ledger))
  }

  /// Events added to a profile's file, and to the active profile's list.
  private func keep(_ events: [SyncEvent], _ profile: String) {
    guard !events.isEmpty else { return }
    var lines = Data()
    for event in events {
      guard let line = try? JSONEncoder().encode(event) else { continue }
      lines.append(line)
      lines.append(UInt8(ascii: "\n"))
    }
    try? storage.append(eventsFile(profile), lines)
    if profile == profiles.active { syncEvents += events }
  }

  /// The change a save made, as this device's next event.
  func recordSync(_ saved: Data) {
    guard var ledger, !ledger.current.isEmpty, let before = syncBase, let after = try? SyncValue(json: saved) else { return }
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
    keep([event], profiles.active)
    writeLedger()
    syncChanged?()
  }

  /// The starts and other devices' events a replay works from.
  private func replayKey(_ ledger: SyncLedger) -> String {
    "\(ledger.starts.count)/\(syncEvents.count { $0.device != syncDevice.id })"
  }

  /// Follow the winning start and replay every event on it. This device's own start, with
  /// progress, gives way to another device's only when the player says so.
  func resolveSync() {
    guard var ledger, let winner = winningStart(ledger.starts) else { return }
    if winner.id != ledger.current {
      let current = ledger.starts.first { $0.id == ledger.current }
      if let current, current.device == syncDevice.id, !current.fresh, !winner.chosen {
        syncChoice = SyncChoice(device: syncDevice.name, other: winner.deviceName)
        return
      }
      ledger.current = winner.id
    }
    syncChoice = nil
    let replay = syncReplay(winner, ledger.starts, syncEvents)
    guard var next = try? replay.state.decoded(AppState.self) else { return }
    next.holdToUnlocks()
    // The run's Random styles were drawn here and aren't saved.
    next.drawnStyles = state.drawnStyles
    if next != state {
      state = next
      if let data = try? JSONEncoder().encode(state) {
        try? storage.write(ProfileList.savePath(profiles.active), data)
        syncBase = try? SyncValue(json: data)
      }
    }
    let unseen = replay.skipped.filter { $0.event.device == syncDevice.id && !ledger.noticed.contains($0.event.id) }
    refundSkips += unseen
    ledger.noticed.formUnion(unseen.map(\.event.id))
    ledger.replayed = replayKey(ledger)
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

  // MARK: Profiles

  /// The profile list as iCloud should know it: every profile here, as of no time at all, so
  /// any rename or delete from another device wins over it.
  func loadSyncProfiles() {
    var saved = (try? storage.read(syncProfilesFile)).flatMap { try? JSONDecoder().decode(SyncProfiles.self, from: $0) } ?? SyncProfiles()
    for profile in profiles.profiles where saved.known[profile.id] == nil {
      saved.known[profile.id] = SyncProfile(id: profile.id, name: profile.name, at: 0)
    }
    syncProfiles = saved
    writeSyncProfiles()
  }

  private func writeSyncProfiles() {
    try? storage.write(syncProfilesFile, JSONEncoder().encode(syncProfiles))
  }

  /// A profile made, renamed or deleted here.
  func profileChanged(_ id: String, deleted: Bool = false) {
    let name = profiles.profiles.first { $0.id == id }?.name ?? syncProfiles.known[id]?.name ?? ""
    syncProfiles.known[id] = SyncProfile(id: id, name: name, at: Env.now(), deleted: deleted)
    writeSyncProfiles()
    syncChanged?()
  }

  /// A profile from iCloud: the latest change to it wins.
  private func receive(_ profile: SyncProfile) {
    if let known = syncProfiles.known[profile.id], known.at >= profile.at { return }
    syncProfiles.known[profile.id] = profile
    let here = profiles.profiles.contains { $0.id == profile.id }
    if profile.deleted {
      guard here else { return }
      let wasActive = profile.id == profiles.active
      guard profiles.remove(profile.id) else { return }
      saveProfiles()
      removeSave(profile.id)
      if wasActive { readState() }
    } else if here {
      profiles.rename(profile.id, profile.name)
      saveProfiles()
    } else {
      let active = profiles.active
      profiles.add(profile.name, id: profile.id)
      profiles.activate(active)
      saveProfiles()
    }
  }

  // MARK: iCloud

  /// What iCloud doesn't have yet: profile changes, and this device's starts and events in
  /// every profile, or only the one in use.
  public func syncPending(activeOnly: Bool = false) -> [SyncRecord] {
    var out = syncProfiles.known.values.sorted { $0.id < $1.id }.map(SyncRecord.profile)
      .filter { !syncProfiles.sent.contains($0.id) }
    for profile in profiles.profiles.map(\.id) where !activeOnly || profile == profiles.active {
      let active = profile == profiles.active
      guard let ledger = active ? ledger : storedLedger(profile) else { continue }
      let events = active ? syncEvents : storedEvents(profile)
      out += ledger.starts.filter { $0.device == syncDevice.id && !ledger.sent.contains($0.id) }.map { .start(profile: profile, $0) }
      out += events.filter { $0.device == syncDevice.id && !ledger.sent.contains($0.id) }.map { .event(profile: profile, $0) }
    }
    return out
  }

  /// iCloud lost everything (another account, its data cleared, or another environment): all of it goes up again.
  public func syncForgetSent() {
    syncProfiles.sent = []
    writeSyncProfiles()
    for profile in profiles.profiles.map(\.id) {
      if profile == profiles.active {
        ledger?.sent = []
        writeLedger()
      } else if var stored = storedLedger(profile) {
        stored.sent = []
        write(stored, profile)
      }
    }
  }

  /// iCloud has these now.
  public func syncSent(_ ids: [String]) {
    var byProfile: [String: [String]] = [:]
    for id in ids {
      guard let parsed = SyncRecord.parse(id) else { continue }
      if parsed.kind == "profile" {
        syncProfiles.sent.insert(id)
      } else {
        byProfile[parsed.profile, default: []].append(parsed.item)
      }
    }
    writeSyncProfiles()
    for (profile, items) in byProfile {
      if profile == profiles.active {
        ledger?.sent.formUnion(items)
        writeLedger()
      } else if var stored = storedLedger(profile) {
        stored.sent.formUnion(items)
        write(stored, profile)
      }
    }
  }

  /// Records from iCloud, made on other devices: profiles come and go, and each profile's save
  /// becomes what every device's events make together.
  public func syncReceive(_ records: [SyncRecord]) {
    var starts: [String: [SyncStart]] = [:]
    var events: [String: [SyncEvent]] = [:]
    for record in records {
      switch record {
      case .profile(let profile):
        receive(profile)
        syncProfiles.sent.insert(record.id)
      case .start(let profile, let start):
        starts[profile, default: []].append(start)
      case .event(let profile, let event):
        events[profile, default: []].append(event)
      }
    }
    writeSyncProfiles()
    for profile in Set(starts.keys).union(events.keys) where profiles.profiles.contains(where: { $0.id == profile }) {
      let active = profile == profiles.active
      if active && ledger == nil { continue }
      var stored = (active ? ledger : storedLedger(profile)) ?? SyncLedger(current: "")
      let knownStarts = Set(stored.starts.map(\.id))
      let newStarts = (starts[profile] ?? []).filter { !knownStarts.contains($0.id) && $0.device != syncDevice.id }
      let known = Set((active ? syncEvents : storedEvents(profile)).map(\.id))
      let new = (events[profile] ?? []).filter { !known.contains($0.id) && $0.device != syncDevice.id }
      guard !newStarts.isEmpty || !new.isEmpty else { continue }
      stored.starts += newStarts
      stored.latest = max(stored.latest, new.map(\.at).max() ?? 0)
      stored.sent.formUnion(newStarts.map(\.id) + new.map(\.id))
      if active { ledger = stored }
      write(stored, profile)
      keep(new, profile)
      if active { resolveSync() }
    }
  }
}
