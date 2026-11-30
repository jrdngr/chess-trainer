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
  public var state = AppState()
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
  /// The save exists but could not be read (locked, say): saving now would replace it with a fresh state.
  @ObservationIgnored var saveBlocked = false
  /// What Game Center has been told this launch.
  @ObservationIgnored private var achievementLedger = AchievementLedger()

  /// The profiles on this device and the one in use.
  public internal(set) var profiles = ProfileList()
  /// Changes whenever the state is swapped out (a switch or a reset), so screens start over.
  public private(set) var session = UUID()
  /// The developer tools' settings for this device.
  public internal(set) var dev = DevSettings()
  /// Whether this build may use the developer settings: Release builds don't, whatever the device kept.
  public var devAllowed = true
  /// Settings was open when the session changed under it: Home opens it again.
  @ObservationIgnored private var settingsHeld = false

  /// Whether this device's progress is reaching iCloud, as the app last heard.
  public var syncStatus = SyncStatus.on
  /// Profiles whose save failed to load here: they opened on a fresh start, which isn't synced
  /// until the profile is reset.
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
  /// The active profile's sync record; nil while its save can't be read.
  @ObservationIgnored var ledger: SyncLedger?
  /// Every event the active profile has, from every device.
  @ObservationIgnored var syncEvents: [SyncEvent] = []
  /// The save as of the last event: the next save's change is found against it.
  @ObservationIgnored var syncBase: SyncValue?
  /// This device has its own progress and iCloud has another device's: the player picks one.
  public internal(set) var syncChoice: SyncChoice?
  /// Purchases another device's earlier spend undid, for the refund notice.
  var refundSkips: [SyncSkip] = []
  /// The profile list as iCloud knows it.
  @ObservationIgnored var syncProfiles = SyncProfiles()
  /// Something new for iCloud: the app sends it.
  @ObservationIgnored public var syncChanged: (() -> Void)?

  private let heldFile = "held.json"
  private let profilesFile = "profiles.json"
  private var file: String { ProfileList.savePath(profiles.active) }

  /// `storage` holds the saves; `deviceName` is this device's model.
  public init(storage: SaveStorage, services: GameServices = GameServices(), deviceName: String = "Device") {
    self.storage = storage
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
    if let data = try? storage.read(profilesFile), let list = try? JSONDecoder().decode(ProfileList.self, from: data) {
      profiles = list
    }
    if let built {
      index = built.0
      tree = built.1
      catalog = pickerCatalog(built.1)
    }
    loadSyncProfiles()
    readState()
  }

  /// Read the active profile's save into `state`; none yet is a fresh start. A `fresh` one
  /// (a reset) starts over on every device it syncs to.
  func readState(fresh: Bool = false) {
    state = AppState()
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
      hold(profiles.active)
    }
  }

  /// A save this version cannot read, kept as `playbook-unreadable-<time>.json`.
  private func keepUnreadable(_ data: Data) {
    let stamp = Int(Date().timeIntervalSince1970)
    try? storage.write(sibling(file, "playbook-unreadable-\(stamp).json"), data)
  }

  func saveProfiles() {
    do {
      try storage.write(profilesFile, JSONEncoder().encode(profiles))
    } catch {
      print("save failed: \(error)")
    }
  }

  /// Save this profile and open another.
  public func switchProfile(_ id: String) {
    guard id != profiles.active else { return }
    save()
    profiles.activate(id)
    saveProfiles()
    readState()
  }

  /// A new profile, opened on a fresh start.
  public func createProfile(_ name: String) {
    save()
    let id = UUID().uuidString.lowercased()
    profiles.add(name, id: id)
    saveProfiles()
    profileChanged(id)
    readState()
  }

  public func renameProfile(_ id: String, _ name: String) {
    profiles.rename(id, name)
    saveProfiles()
    profileChanged(id)
  }

  /// Delete a profile and its save. Deleting the one in use opens the next,
  /// and Settings opens again over its Home.
  public func deleteProfile(_ id: String) {
    let wasActive = id == profiles.active
    if !wasActive { save() }
    guard profiles.remove(id) else { return }
    saveProfiles()
    removeSave(id)
    release(id)
    profileChanged(id, deleted: true)
    guard wasActive else { return }
    readState()
    // Home opens Settings again; a profile still on its welcome has no Home yet.
    settingsHeld = state.settings.seenIntro && state.settings.onboarded
  }

  /// Whether Settings should open again on the new session, asked once.
  public func takeSettingsHeld() -> Bool {
    defer { settingsHeld = false }
    return settingsHeld
  }

  /// Wipe the profile in use: a fresh start under the same name.
  /// Start the profile over, on every device it syncs to.
  public func resetProfile() {
    release(profiles.active)
    removeSave(profiles.active)
    readState(fresh: true)
  }

  func removeSave(_ id: String) {
    storage.remove(folderOf(ProfileList.savePath(id)))
  }

  public func save() {
    guard !saveBlocked else { return }
    do {
      let data = try JSONEncoder().encode(state)
      try storage.write(file, data)
      recordSync(data)
      lastSaveFailed = false
    } catch {
      lastSaveFailed = true
      print("save failed: \(error)")
    }
  }

  // MARK: Held profiles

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

  /// The profile in use isn't synced: its save failed to load, so it opened on a fresh start.
  public var syncHeld: Bool { held.contains(profiles.active) }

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
  public func reportAchievements(fresh: Bool = false) {
    if fresh { achievementLedger = AchievementLedger() }
    guard let center = services.achievements else { return }
    let news = achievementLedger.news(milestones(state, tree))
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
    return done
  }

  /// The App Store took a purchase back: a refunded unlock takes back the features only it gave.
  public func revoke(_ product: CashProduct, transaction: String) {
    update { $0.revoke(product, transaction: transaction) }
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
