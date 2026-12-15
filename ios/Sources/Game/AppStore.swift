import Book
import Engine
import Foundation
import Model
import Observation

/// The app's state and the book, kept on the main actor and saved as JSON.
@MainActor @Observable
public final class AppStore {
  public private(set) var index: ReferenceIndex?
  public private(set) var tree: OpeningTree?
  /// The opening picker's catalogue, built once from the tree.
  public private(set) var catalog: PickerCatalog?
  public var state = AppState() {
    didSet {
      revision &+= 1
      let next = StateGlance(state)
      if next != glance { glance = next }
    }
  }
  /// Counts changes to the state: work done on a copy of it is good while this is unchanged.
  @ObservationIgnored public private(set) var revision = 0
  /// The state's parts screens read on every redraw, changed only when one of them changes.
  public private(set) var glance = StateGlance()
  /// Play's recent rounds this session, kept across trips Home so the next round's start follows them.
  public var autoHistory = AutoHistory()
  /// Pawns earned and on their way to the counter.
  public internal(set) var pawnDrops: [PawnDrop] = []
  /// Streak pawns paid but not shown yet: they pop out of the streak ring on Home.
  public internal(set) var streakWaiting = 0
  /// Why the latest pawns were paid, from when the first of them lands in the counter.
  public internal(set) var pawnReason: PawnReason?
  /// The feature just bought, until its place shows it off.
  public internal(set) var justUnlocked: ShopFeature?
  @ObservationIgnored var dropCount = 0
  /// Where the save's files are written: off the main thread in the app.
  @ObservationIgnored var saveQueue: SaveQueue
  /// A change not written yet, and whether a write is on its way.
  @ObservationIgnored private var savePending = false
  @ObservationIgnored private var saveScheduled = false
  /// The save being written on the queue.
  @ObservationIgnored private var saveFlight: SaveFlight?
  /// The count of the state's tail appends the last save written had.
  @ObservationIgnored var tailsWritten = 0
  /// The save exists but could not be read (locked, say): saving now would replace it with a fresh state.
  @ObservationIgnored var saveBlocked = false
  /// What Game Center has been told this launch.
  @ObservationIgnored private var achievementLedger = AchievementLedger()

  /// Changes whenever the state is swapped out (a reset, say), so screens start over.
  public private(set) var session = UUID()
  /// The developer tools' settings for this device.
  public internal(set) var dev = DevSettings()
  /// Whether this build may use the developer settings: Release builds don't, whatever the device kept.
  public var devAllowed = true

  /// Whether this device's progress is reaching iCloud, as the app last heard.
  public var syncStatus = SyncStatus.on
  /// Saves that failed to load here, by folder id: the app opened on a fresh start, which isn't
  /// synced until the save is reset.
  public private(set) var held: [String] = []
  /// The clock, the engines and where signals go.
  @ObservationIgnored public let services: GameServices
  @ObservationIgnored let storage: SaveStorage
  /// This device's model ("iPhone"), as the refund notice and the sync choice name it.
  @ObservationIgnored let deviceName: String
  /// The last write of the save failed.
  @ObservationIgnored private var lastSaveFailed = false

  /// This device as sync knows it.
  @ObservationIgnored var syncDevice = SyncDevice(id: "", name: "")
  /// The save's sync record; nil while the save can't be read.
  @ObservationIgnored var ledger: SyncLedger?
  /// Every event the save has, from every device.
  @ObservationIgnored var syncEvents: [SyncEvent] = []
  /// The save as of the last event: the next save's change is found against it.
  @ObservationIgnored var syncBase: SyncValue?
  /// This device has its own progress and iCloud has another device's: the player picks one.
  public internal(set) var syncChoice: SyncChoice?
  /// Purchases another device's earlier spend undid, for the refund notice.
  var refundSkips: [SyncSkip] = []
  /// Sync started over on this device: the app reads iCloud again from the beginning.
  @ObservationIgnored public var syncRestart = false
  /// Something new for iCloud: the app sends it.
  @ObservationIgnored public var syncChanged: (() -> Void)?
  /// StoreKit has finished its first check of this launch: until then this device's Playbook Pro
  /// isn't known, and sync leaves Pro another device's events bring in.
  @ObservationIgnored var proChecked = false
  /// Sync brought in Pro this device hadn't before StoreKit checked.
  @ObservationIgnored var proFromSync = false
  /// The iCloud zone this build syncs in, set before loading; nil leaves sync as it is.
  @ObservationIgnored public var syncZone: String?

  private let heldFile = "held.json"
  private let profilesFile = "profiles.json"
  private var file: String { SavePaths.save }

  /// `storage` holds the saves; `deviceName` is this device's model.
  /// `backgroundSaves` writes the save off the main thread, as the app does.
  public init(storage: SaveStorage, services: GameServices = GameServices(), deviceName: String = "Device", backgroundSaves: Bool = false) {
    self.storage = storage
    saveQueue = SaveQueue(background: backgroundSaves)
    self.services = services
    self.deviceName = deviceName
  }

  /// Load the book (and build the opening tree) off the main actor, then the saved state.
  public func load(book url: URL?) async {
    guard index == nil else { return }
    let built = await Task.detached(priority: .userInitiated) { () -> (ReferenceIndex, OpeningTree)? in
      guard let url, let data = try? Data(contentsOf: url), let index = try? decodeBook(data) else { return nil }
      return (index, openingTree(index))
    }.value
    loadHeld()
    loadSyncDevice()
    loadDev()
    takeProfileInUse()
    takeSyncZone()
    if let built {
      index = built.0
      tree = built.1
      catalog = pickerCatalog(built.1)
    }
    readState()
  }

  /// Read the save into `state`; none yet is a fresh start. A `fresh` one
  /// (a reset) starts over on every device it syncs to.
  func readState(fresh: Bool = false) {
    settleSaves()
    state = AppState()
    tailsWritten = 0
    saveBlocked = false
    autoHistory = AutoHistory()
    session = UUID()
    defer { state.drawStyles() }
    if storage.exists(file) {
      if let data = try? storage.read(file) {
        decode(data)
      } else {
        print("load failed: \(file) could not be read")
        saveBlocked = true
      }
    }
    openLedger(chosen: fresh)
  }

  /// Screens start over on the state as it is.
  public func restartScreens() { session = UUID() }

  private func decode(_ data: Data) {
    do {
      state = try decodeSave(data)
    } catch {
      // The next save would overwrite it with a fresh state: keep the unreadable one beside it.
      print("load failed: \(error)")
      keepUnreadable(data)
      hold(SavePaths.mainId)
    }
  }

  /// A save this version cannot read, kept as `playbook-unreadable-<time>.json`.
  private func keepUnreadable(_ data: Data) {
    let stamp = Int(Date().timeIntervalSince1970)
    try? storage.write(sibling(file, "playbook-unreadable-\(stamp).json"), data)
  }

  /// An older version's profiles: the one the player was on becomes the save. The main save it
  /// replaces is kept beside it, and every other profile's folder stays as it was. The moved
  /// save starts sync over as this device's own, so iCloud is read again from the beginning.
  private func takeProfileInUse() {
    guard let data = try? storage.read(profilesFile) else { return }
    let active = (try? JSONDecoder().decode(OldProfileList.self, from: data))?.active ?? SavePaths.mainId
    if active != SavePaths.mainId {
      let moved = SavePaths.folder(active) + "/playbook.json"
      if let main = try? storage.read(file) {
        try? storage.write(sibling(file, "playbook-before-profiles-\(Int(Date().timeIntervalSince1970)).json"), main)
      }
      if let save = try? storage.read(moved) {
        try? storage.write(file, save)
      } else {
        storage.remove(file)
      }
      forgetSync()
      let wasHeld = held.contains(active)
      held = wasHeld ? [SavePaths.mainId] : []
      try? storage.write(heldFile, JSONEncoder().encode(held))
    }
    storage.remove(profilesFile)
    storage.remove("sync-profiles.json")
  }

  /// Start the save over, on every device it syncs to.
  public func resetSave() {
    release(SavePaths.mainId)
    removeSave()
    readState(fresh: true)
  }

  func removeSave() {
    settleSaves()
    storage.remove(SavePaths.folder(SavePaths.mainId))
  }

  /// Save the state. In the app the changes of one moment go out together, written off the main
  /// thread; a headless game writes at once.
  public func save() {
    guard !saveBlocked else { return }
    guard saveQueue.background else { return writeSave() }
    savePending = true
    guard !saveScheduled else { return }
    saveScheduled = true
    Task { @MainActor [weak self] in self?.startSave() }
  }

  /// The save written now, on this thread.
  private func writeSave() {
    savePending = false
    finished(SaveFlight.write(state, before: recordingBase, appended: tailsWritten, to: storage, file: file))
  }

  /// What sync compares the next save with; nil when it isn't recording.
  private var recordingBase: SyncValue? {
    guard let ledger, !ledger.current.isEmpty else { return nil }
    return syncBase
  }

  /// The waiting save goes to the queue, unless one is already being written: it goes after.
  private func startSave() {
    saveScheduled = false
    guard savePending, saveFlight == nil, !saveBlocked else { return }
    savePending = false
    let flight = SaveFlight()
    saveFlight = flight
    let (snapshot, before, appended, shared, file) = (state, recordingBase, tailsWritten, SharedStorage(storage: storage), file)
    saveQueue.run {
      flight.finish(SaveFlight.write(snapshot, before: before, appended: appended, to: shared.storage, file: file))
      Task { @MainActor [weak self] in self?.landSave(flight) }
    }
  }

  /// A save written on the queue: sync records it, and a save that waited goes next.
  private func landSave(_ flight: SaveFlight) {
    guard saveFlight === flight, let result = flight.result else { return }
    saveFlight = nil
    finished(result)
    if savePending { save() }
  }

  private func finished(_ result: SaveFlight.Result) {
    lastSaveFailed = result.failed
    if let appended = result.appended { tailsWritten = appended }
    if let after = result.after { recordSync(after, result.ops) }
  }

  /// Every save asked for is written and recorded before this returns: sync and the save's
  /// files are read or replaced next.
  public func settleSaves() {
    if let flight = saveFlight {
      saveQueue.wait()
      landSave(flight)
    }
    if savePending && !saveBlocked { writeSave() }
    savePending = false
    saveQueue.wait()
  }

  // MARK: Held saves

  private func loadHeld() {
    if let data = try? storage.read(heldFile), let saved = try? JSONDecoder().decode([String].self, from: data) {
      held = saved
    } else if let data = try? storage.read("backup-device.json"), let old = try? JSONDecoder().decode(OldBackupDevice.self, from: data) {
      // Before sync, the held profiles were kept with the iCloud backup's record.
      held = old.held ?? []
      try? storage.write(heldFile, JSONEncoder().encode(held))
    }
  }

  private struct OldBackupDevice: Decodable { var held: [String]? }

  /// The save isn't synced: it failed to load, so the app opened on a fresh start.
  public var syncHeld: Bool { held.contains(SavePaths.mainId) }

  private func hold(_ id: String) {
    guard !held.contains(id) else { return }
    held.append(id)
    try? storage.write(heldFile, JSONEncoder().encode(held))
  }

  private func release(_ id: String) {
    held.removeAll { $0 == id }
    try? storage.write(heldFile, JSONEncoder().encode(held))
  }

  /// The next round's selection, without taking it: `peekRoundSelection`.
  public func peekRoundSelection() -> Selection { state.settings.selection }

  /// The next round's selection, taken.
  public func takeRoundSelection() -> Selection { state.settings.selection }

  /// Your openings, most worth focusing on first: `yourOpenings`.
  public func yourOpenings() -> [YourOpening] {
    guard let tree else { return [] }
    return Model.yourOpenings(state.playbookList, tree, state.score)
  }

  /// Change the state and save it. A change to the settings goes in the log.
  public func update(_ change: (inout AppState) -> Void) {
    let settings = state.settings
    change(&state)
    state.holdToUnlocks()
    if state.settings != settings, let changed = settingsChanged(settings, state.settings) {
      state.logEvent(AppEvent(kind: "settings", rows: changed))
    }
    save()
  }

  /// Tell Game Center the milestones further along since it last heard, when a player is
  /// signed in. `fresh` forgets what was told before: a player just signed in hears everything.
  /// `listed` is the milestones as they read now, when already worked out.
  public func reportAchievements(fresh: Bool = false, listed: [Milestone]? = nil) {
    if fresh { achievementLedger = AchievementLedger() }
    guard let center = services.achievements else { return }
    let news = achievementLedger.news(listed ?? milestones(state, tree))
    if !news.isEmpty { center.report(news) }
  }

  /// One more event in the log, saved with the next change.
  public func log(_ event: AppEvent) {
    state.logEvent(event)
  }

  /* ── onboarding ── */

  /// "Recommend some openings": the recommended openings go in, and onboarding is done.
  public func recommendOpenings() {
    guard let tree else { return }
    update { $0.recommend(tree) }
  }

  /// "Choose my openings" done: the openings picked for the slots go in, and onboarding is done.
  public func chooseOpenings(_ ids: [String]) {
    guard let tree else { return }
    update { $0.choose(tree, ids) }
  }

  /// An App Store purchase, credited once per transaction. Returns whether it was credited.
  /// `bought` is a purchase made just now; otherwise the App Store is handing back one made
  /// before, which the developer tools can have this device ignore for the unlock.
  @discardableResult
  public func credit(_ product: CashProduct, transaction: String, bought: Bool = true) -> Bool {
    if product == .unlock && !bought && dev.ignoreStoreUnlock { return false }
    var done = false
    update { done = $0.credit(product, transaction: transaction) }
    settleSaves()
    return done
  }

  /// The App Store took a purchase back: a refunded unlock takes back the features only it gave.
  public func revoke(_ product: CashProduct, transaction: String) {
    update { $0.revoke(product, transaction: transaction) }
    settleSaves()
  }

  /// Whether the state is being kept: the save was read and the last write went through.
  /// A purchase is finished with the App Store only then, so one not kept comes back.
  public var savesKept: Bool { !saveBlocked && !lastSaveFailed }

  /// A tip shown off the board, put away for good.
  public func see(_ tip: GameTip) {
    update { $0.sawTip(tip) }
  }
}

/// The folder a path is in: "" at the top.
private func folderOf(_ path: String) -> String {
  path.split(separator: "/").dropLast().joined(separator: "/")
}

/// A file named `name` beside `path`.
func sibling(_ path: String, _ name: String) -> String {
  let folder = folderOf(path)
  return folder.isEmpty ? name : folder + "/" + name
}

/// What changed between two versions of the settings, a row per setting, `key: old → new`.
/// Tips seen are logged on their own.
func settingsChanged(_ before: Settings, _ after: Settings) -> [String]? {
  func fields(_ settings: Settings) -> [String: String] {
    guard let data = try? JSONEncoder().encode(settings),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    var out: [String: String] = [:]
    for (key, value) in object where key != "seenTips" {
      let json = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
      out[key] = String(data: json, encoding: .utf8) ?? "\(value)"
    }
    return out
  }
  let was = fields(before), now = fields(after)
  let rows = Set(was.keys).union(now.keys).sorted().compactMap { key -> String? in
    was[key] == now[key] ? nil : "\(key): \(was[key] ?? "none") \u{2192} \(now[key] ?? "none")"
  }
  return rows.isEmpty ? nil : rows
}
