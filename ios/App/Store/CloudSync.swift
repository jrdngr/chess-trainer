import CloudKit
import Game
import Model
import UIKit

/// Sync's way to iCloud: CloudKit's private database, run by CKSyncEngine. Every record is
/// written once and never changed, so the only conflict CloudKit can report is a record
/// that's already there.
@MainActor
final class CloudSync {
  static let shared = CloudSync()

  private let container = CKContainer(identifier: "iCloud.com.jordangrace.chessplaybook")
  nonisolated static let zone = CKRecordZone.ID(zoneName: BuildSpace.zone)
  private let stateFile = BuildSpace.folder.appending(path: "cloud-sync-state.json")
  /// The CloudKit environment the saved state and the sent records belong to.
  private let environmentFile = BuildSpace.folder.appending(path: "cloud-sync-environment")
  /// A build installed from Xcode carries its provisioning profile and talks to the Development
  /// database; TestFlight and App Store builds carry none and talk to Production.
  private static let environment = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") == nil ? "production" : "development"
  private let delegate = CloudSyncDelegate()
  private(set) var engine: CKSyncEngine?
  private weak var store: AppStore?

  /// Start syncing the store, once its saves are read.
  func start(_ store: AppStore) {
    guard engine == nil else { return }
    self.store = store
    // Another environment's database has none of what was sent to this one, and a save whose sync
    // started over has to read iCloud again: everything is fetched and sent from the beginning.
    let last = (try? String(contentsOf: environmentFile, encoding: .utf8)) ?? Self.environment
    if last != Self.environment || store.syncRestart {
      try? FileManager.default.removeItem(at: stateFile)
      store.syncForgetSent()
      store.syncRestart = false
    }
    try? Self.environment.write(to: environmentFile, atomically: true, encoding: .utf8)
    let saved = (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
    let engine = CKSyncEngine(
      CKSyncEngine.Configuration(database: container.privateCloudDatabase, stateSerialization: saved, delegate: delegate))
    self.engine = engine
    if saved == nil { engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))]) }
    store.syncChanged = { [weak self] in self?.queue() }
    queue()
    UIApplication.shared.registerForRemoteNotifications()
    // The app became active before the engine was made, so the fetch on becoming active missed it.
    fetchNow()
  }

  /// Hand CloudKit whatever iCloud doesn't have yet.
  private func queue() {
    guard let engine, let store else { return }
    let waiting = Set(engine.state.pendingRecordZoneChanges.compactMap { change -> String? in
      if case .saveRecord(let id) = change { return id.recordName }
      return nil
    })
    let new = store.syncPending().map(\.id).filter { !waiting.contains($0) }
    guard !new.isEmpty else { return }
    engine.state.add(pendingRecordZoneChanges: new.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: Self.zone)) })
  }

  /// The records still to send, by name. Ones iCloud has already are dropped from the engine's list.
  func pendingRecords() -> [String: SyncRecord] {
    guard let engine, let store else { return [:] }
    let pending = Dictionary(store.syncPending().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let stale = engine.state.pendingRecordZoneChanges.filter { change in
      if case .saveRecord(let id) = change { return pending[id.recordName] == nil }
      return false
    }
    if !stale.isEmpty { engine.state.remove(pendingRecordZoneChanges: stale) }
    return pending
  }

  /// Send now: on leaving the app.
  func sendNow() {
    guard let engine else { return }
    Task { try? await engine.sendChanges() }
  }

  /// Fetch now: on coming back to the app.
  func fetchNow() {
    guard let engine else { return }
    Task {
      try? await engine.fetchChanges()
      await refreshStatus()
    }
  }

  private func refreshStatus() async {
    let status = (try? await container.accountStatus()) ?? .couldNotDetermine
    switch status {
    case .available: store?.syncStatus = .on
    case .noAccount: store?.syncStatus = .signedOut
    default: store?.syncStatus = .off
    }
  }

  func handle(_ event: CKSyncEngine.Event, _ engine: CKSyncEngine) async {
    guard let store else { return }
    switch event {
    case .stateUpdate(let update):
      try? JSONEncoder().encode(update.stateSerialization).write(to: stateFile, options: .atomic)
    case .accountChange(let change):
      // A new account's iCloud has none of what was sent.
      switch change.changeType {
      case .signIn, .switchAccounts:
        store.syncForgetSent()
        queue()
      default:
        break
      }
      await refreshStatus()
    case .fetchedDatabaseChanges(let changes):
      // The zone was deleted (iCloud data cleared): everything goes up again.
      if changes.deletions.contains(where: { $0.zoneID == Self.zone }) {
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
        store.syncForgetSent()
        queue()
      }
    case .fetchedRecordZoneChanges(let changes):
      // Another build's zone (App Store or test) is passed over.
      store.syncReceive(changes.modifications.filter { $0.record.recordID.zoneID == Self.zone }.compactMap { Self.syncRecord($0.record) })
    case .sentRecordZoneChanges(let sent):
      var done = sent.savedRecords.map(\.recordID.recordName)
      for failure in sent.failedRecordSaves {
        let id = failure.record.recordID
        switch failure.error.code {
        case .serverRecordChanged:
          done.append(id.recordName)
        case .zoneNotFound:
          engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
          engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        default:
          engine.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        }
      }
      store.syncSent(done)
    default:
      break
    }
  }

  // MARK: Records

  /// A record's payload goes in a field up to this size, and in a file beyond it.
  nonisolated private static let fieldLimit = 500_000

  nonisolated static func ckRecord(_ record: SyncRecord) -> CKRecord? {
    let out = CKRecord(recordType: "SyncItem", recordID: CKRecord.ID(recordName: record.id, zoneID: zone))
    let data: Data?
    switch record {
    case .start(let start):
      out["kind"] = "start"
      out["profile"] = SavePaths.mainId
      data = try? JSONEncoder().encode(start)
    case .event(let event):
      out["kind"] = "event"
      out["profile"] = SavePaths.mainId
      data = try? JSONEncoder().encode(event)
    }
    guard let data else { return nil }
    if data.count <= fieldLimit {
      out["payload"] = data
    } else {
      let file = FileManager.default.temporaryDirectory.appending(path: "\(record.id).json")
      guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }
      out["asset"] = CKAsset(fileURL: file)
    }
    return out
  }

  nonisolated static func syncRecord(_ record: CKRecord) -> SyncRecord? {
    // Records of an older version's other profiles are passed over.
    guard let kind = record["kind"] as? String, record["profile"] as? String == SavePaths.mainId else { return nil }
    let data = (record["payload"] as? Data) ?? (record["asset"] as? CKAsset)?.fileURL.flatMap { try? Data(contentsOf: $0) }
    guard let data else { return nil }
    let decoder = JSONDecoder()
    switch kind {
    case "start": return (try? decoder.decode(SyncStart.self, from: data)).map(SyncRecord.start)
    case "event": return (try? decoder.decode(SyncEvent.self, from: data)).map(SyncRecord.event)
    default: return nil
    }
  }
}

/// CKSyncEngine's delegate: everything goes to the one CloudSync on the main actor.
final class CloudSyncDelegate: CKSyncEngineDelegate {
  func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
    await CloudSync.shared.handle(event, syncEngine)
  }

  func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
    let records = await CloudSync.shared.pendingRecords()
    let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
    guard !changes.isEmpty else { return nil }
    return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { id in
      records[id.recordName].flatMap(CloudSync.ckRecord)
    }
  }
}
