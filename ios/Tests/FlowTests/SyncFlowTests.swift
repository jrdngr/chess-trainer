import Foundation
import Game
import Model
import Testing

/// iCloud in memory: every record, by name.
@MainActor private final class Cloud {
  var records: [String: SyncRecord] = [:]

  /// A device sends what it has and takes in everything.
  func sync(_ store: AppStore) {
    let out = store.syncPending()
    for record in out { records[record.id] = record }
    store.syncSent(out.map(\.id))
    store.syncReceive(records.keys.sorted().compactMap { records[$0] })
  }
}

/// A device that has played: a save from before sync, with `pawns`. `checked` is StoreKit's
/// first check of the launch done, finding no Playbook Pro.
@MainActor private func device(
  _ name: String, pawns: Int? = nil, storage: MemoryStorage = MemoryStorage(), backgroundSaves: Bool = false, checked: Bool = true
) async throws -> AppStore {
  if let pawns {
    var state = AppState()
    state.pawns = pawns
    state.playGamesPlayed = 4
    try storage.write(SavePaths.save, JSONEncoder().encode(state))
  }
  let store = AppStore(storage: storage, deviceName: name, backgroundSaves: backgroundSaves)
  await store.load(book: nil)
  if checked { store.finishProCheck(owned: false) }
  return store
}

/// The app writes the save off the main thread: the changes of one moment are written once, as
/// one event, and reach the other device as they would written at once.
@MainActor @Test func savesWrittenInTheBackgroundGoOutAsOneEvent() async throws {
  let cloud = Cloud()
  let storage = MemoryStorage()
  let phone = try await device("iPhone", pawns: 700, storage: storage, backgroundSaves: true)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  let sent = phone.syncPending().count

  phone.update { $0.earn(10) }
  phone.update { $0.earn(20) }
  phone.update { $0.earn(30) }
  #expect(try decodeSave(storage.read(SavePaths.save)).pawns == 700, "not written while the moment lasts")
  // Written off the main thread, then recorded back on it: waits for that, however busy the main actor is.
  for _ in 0..<1000 where phone.syncPending().count == sent { try await Task.sleep(for: .milliseconds(10)) }
  #expect(phone.syncPending().count == sent + 1)
  #expect(try decodeSave(storage.read(SavePaths.save)).pawns == 760)

  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.state.pawns == 760)
}

/// Sync never reads around a save still waiting to be written: a change made just before the
/// other device's events come in is kept.
@MainActor @Test func syncWaitsForASaveInTheBackground() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700, backgroundSaves: true)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  pad.update { $0.earn(5) }
  cloud.sync(pad)

  phone.update { $0.earn(40) }
  cloud.sync(phone)
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(phone.state.pawns == 745)
  #expect(pad.state.pawns == 745)
}

/// A device that played before sync starts every device on its save; a new device picks it up,
/// and pawns earned on each add up everywhere.
@MainActor @Test func aNewDeviceTakesTheSaveAndEarningsAddUp() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.state.pawns == 700)
  #expect(pad.syncChoice == nil)

  phone.update { $0.earn(30) }
  pad.update { $0.earn(20) }
  cloud.sync(phone)
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.state.pawns == 750)
  #expect(pad.state.pawns == 750)
}

/// A new device with only the App Store unlock credited has nothing of its own to keep: it
/// takes the save without asking, and keeps the unlock.
@MainActor @Test func theUnlockAloneIsNoProgress() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  #expect(pad.credit(.unlock, transaction: "1", bought: false))
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.syncChoice == nil)
  #expect(pad.state.pawns == 700)
  #expect(pad.state.paidUnlock)
}

/// Two devices spend the same pawns: the later purchase is undone and refunded, and that
/// device gets the notice naming the device that spent first. It waits, across launches, until
/// it is dismissed.
@MainActor @Test func theLaterSpendIsRefundedWithANotice() async throws {
  let cloud = Cloud()
  let plan = try #require(shopItem("lensPlan")).price
  let phone = try await device("iPhone", pawns: plan + 100)
  let padFiles = MemoryStorage()
  let pad = try await device("iPhone", storage: padFiles)
  cloud.sync(phone)
  cloud.sync(pad)

  phone.update { $0.buy("lensPlan") }
  pad.update {
    $0.buy("lensPawns")
    $0.buy("sidePicker")
  }
  #expect(pad.state.unlocked == ["lensPawns", "sidePicker"])
  cloud.sync(phone)
  cloud.sync(pad)
  cloud.sync(phone)

  for store in [phone, pad] {
    #expect(store.state.pawns == 100)
    #expect(store.state.unlocked == ["lensPlan"])
  }
  #expect(phone.refundNotice == nil)
  let notice = try #require(pad.refundNotice)
  #expect(notice.title == "Unlocks returned")
  #expect(notice.body == "Your other iPhone spent these pawns first. Returning 150 pawns.")
  #expect(notice.rows == [.init(name: "Pawns lens", price: 100), .init(name: "Side picker", price: 50)])
  cloud.sync(pad)
  #expect(pad.refundNotice == notice)
  #expect(try await device("iPhone", storage: padFiles).refundNotice == notice)

  pad.dismissRefundNotice()
  cloud.sync(pad)
  #expect(pad.refundNotice == nil)
  #expect(try await device("iPhone", storage: padFiles).refundNotice == nil)
}

/// The notice names the other device by its model.
@Test func theNoticeNamesTheOtherModel() throws {
  let first = SyncEvent(device: "a", deviceName: "iPad", seq: 1, at: 1, start: "s", ops: [])
  let mine = SyncEvent(device: "b", deviceName: "iPhone", seq: 1, at: 2, start: "s", ops: [], spend: [SyncSpend(item: "lensPlan", price: 500)])
  let notice = refundNotice([SyncSkip(event: mine, first: first)], device: "iPhone")
  #expect(notice?.body == "Your iPad spent these pawns first. Returning 500 pawns.")
  #expect(notice?.rows == [.init(name: "Plan", price: 500)])
}

/// A device's events never reuse an id, even after its save starts over: what it does after a
/// reset reaches the other device, which passes over ids it has already seen.
@MainActor @Test func eventsAfterAResetReachTheOtherDevice() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  phone.update { $0.earn(10) }
  cloud.sync(phone)
  cloud.sync(pad)

  phone.resetSave()
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.state.pawns == 0)
  phone.update { $0.earn(25) }
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.state.pawns == 25)
}

/// The device's sync id stays out of its backups, so a device restored from one doesn't pass
/// over the other's records as its own.
@MainActor @Test func theSyncIdStaysOnTheDevice() async throws {
  let storage = MemoryStorage()
  _ = try await device("iPhone", storage: storage)
  #expect(storage.deviceOnly.contains("sync-device.json"))
}

/// A save sync brings in is read as a save on launch is: a start from an older version
/// arrives as the next launch would read it, stamped with this version.
@MainActor @Test func aSyncedSaveReadsTheSameNextLaunch() async throws {
  let cloud = Cloud()
  var old = AppState()
  old.pawns = 700
  old.version = SAVE_VERSION - 1
  let start = SyncStart(id: "old", device: "other", deviceName: "iPhone", at: 0, chosen: false, fresh: false, state: try SyncValue.of(old))
  cloud.records[SyncRecord.start(start).id] = .start(start)
  let storage = MemoryStorage()
  let pad = try await device("iPad", storage: storage)
  cloud.sync(pad)
  let saved = try decodeSave(storage.read(SavePaths.save))
  #expect(pad.state.version == SAVE_VERSION)
  #expect(saved.version == SAVE_VERSION)
  #expect(saved.pawns == pad.state.pawns)
}

/// Two devices that each played before sync: the second asks once. Taking iCloud's save keeps
/// this device's beside it.
@MainActor @Test func theSecondDeviceWithProgressAsksAndCanTakeICloud() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let padFiles = MemoryStorage()
  let pad = try await device("iPad", pawns: 300, storage: padFiles)
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.syncChoice == SyncChoice(device: "iPad", other: "iPhone"))
  #expect(pad.syncChoice?.body == "This iPad and your iPhone both have progress. Which do you want to keep?")
  #expect(pad.syncChoice?.keepLabel == "Keep this iPad's")
  #expect(pad.syncChoice?.useLabel == "Use iPhone's")
  #expect(pad.state.pawns == 300)

  pad.chooseSync(keepThisDevice: false)
  #expect(pad.syncChoice == nil)
  #expect(pad.state.pawns == 700)
  let kept = padFiles.files.keys.filter { $0.contains("playbook-before-sync-") }
  #expect(kept.count == 1)

  pad.update { $0.earn(10) }
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.state.pawns == 710)
}

/// A result that leaves a full list of the last few looking as it was still reaches the other
/// device, after the other device's own.
@MainActor @Test func aResultOnAFullListReachesTheOtherDevice() async throws {
  let cloud = Cloud()
  let entry = ENDGAME_LIBRARY[0]
  let phone = try await device("iPhone", pawns: 700)
  phone.update { for _ in 0..<FORM_ROUNDS { $0.reviewEndgame(entry, success: true) } }
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  pad.update { $0.reviewEndgame(entry, success: false) }
  cloud.sync(pad)
  try await Task.sleep(for: .milliseconds(5))
  phone.update { $0.reviewEndgame(entry, success: true) }
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.state.endgames.results[entry.family]?.suffix(2) == [false, true])
  #expect(phone.state.endgames.results[entry.family] == pad.state.endgames.results[entry.family])
}

/// A device that played doesn't ask about a device that never did, even one that started
/// syncing first: its progress becomes the save every device follows.
@MainActor @Test func aDeviceThatNeverPlayedIsNotAChoice() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone")
  cloud.sync(phone)
  try await Task.sleep(for: .milliseconds(5))
  let pad = try await device("iPad")
  pad.update { $0.earn(30) }
  cloud.sync(pad)
  #expect(pad.syncChoice == nil)
  #expect(pad.state.pawns == 30)
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.syncChoice == nil)
  #expect(phone.state.pawns == 30)
}

/// Keeping this device's progress makes it the save every device follows.
@MainActor @Test func keepingThisDevicesProgressWinsEverywhere() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad", pawns: 300)
  cloud.sync(phone)
  cloud.sync(pad)
  pad.chooseSync(keepThisDevice: true)
  #expect(pad.state.pawns == 300)
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.syncChoice == nil)
  #expect(phone.state.pawns == 300)
}

/// Starting the save over starts it over on every device.
@MainActor @Test func aResetReachesEveryDevice() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  pad.resetSave()
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.state.pawns == 0)
  #expect(phone.state.playGamesPlayed == 0)
}

/// A phone whose save moved in from an older version's profile starts sync over. A new device
/// that has earned something of its own asks; taking the phone's save leaves its own out.
@MainActor @Test func aMovedSaveReachesAFreshDevice() async throws {
  let cloud = Cloud()
  let storage = MemoryStorage()
  var mine = AppState()
  mine.pawns = 900
  mine.playGamesPlayed = 12
  try storage.write(SavePaths.folder("mine") + "/playbook.json", JSONEncoder().encode(mine))
  try storage.write("profiles.json", Data(#"{"active":"mine"}"#.utf8))
  let pad = try await device("iPad")
  pad.update { $0.earn(20) }
  cloud.sync(pad)
  let phone = try await device("iPhone", storage: storage)
  #expect(phone.syncRestart)
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.syncChoice != nil)
  pad.chooseSync(keepThisDevice: false)
  #expect(pad.state.pawns == 900)
  #expect(phone.state.pawns == 900)
}

/// Sync rule 10: Playbook Pro bought on one device doesn't reach another through sync, and a
/// device that has it keeps it when another device's save doesn't. Pawns still add up.
@MainActor @Test func proStaysWithTheDeviceThatOwnsIt() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(phone.credit(.unlock, transaction: "1", bought: true))
  phone.update { $0.earn(10) }
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(phone.state.paidUnlock)
  #expect(!pad.state.paidUnlock)
  #expect(!pad.state.unlocked.contains { id in UNLOCK_ITEMS.contains { $0.id == id } })
  #expect(pad.state.pawns == phone.state.pawns)
}

/// Sync rule 10: a new device that owns Pro hears from iCloud before StoreKit has checked. Pro
/// stays until the check, and crediting it then changes nothing on the other device.
@MainActor @Test func proWaitsForTheStoreCheck() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  #expect(phone.credit(.unlock, transaction: "1", bought: true))
  phone.update { $0.settings.selection.color = .b }
  cloud.sync(phone)
  let pad = try await device("iPad", checked: false)
  cloud.sync(pad)
  #expect(pad.state.paidUnlock)
  pad.credit(.unlock, transaction: "1", bought: false)
  pad.finishProCheck(owned: true)
  pad.update { $0.earn(10) }
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(pad.state.paidUnlock)
  #expect(phone.state.settings.selection.color == .b)
  #expect(phone.state.pawns == 710)
}

/// Sync rule 10: Pro another device's events brought in before StoreKit checked goes once the
/// check finds this device doesn't own it.
@MainActor @Test func proFromSyncGoesWhenTheCheckFindsNone() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  #expect(phone.credit(.unlock, transaction: "1", bought: true))
  cloud.sync(phone)
  let pad = try await device("iPad", checked: false)
  cloud.sync(pad)
  pad.finishProCheck(owned: false)
  #expect(!pad.state.paidUnlock)
  #expect(!pad.state.unlocked.contains { id in UNLOCK_ITEMS.contains { $0.id == id } })
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.state.paidUnlock)
}

/// Shop rule 5: Pro bought later on a device whose save had the side picker through another
/// device's Pro leaves every device's side as it was.
@MainActor @Test func proBoughtLaterKeepsTheSide() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  #expect(phone.credit(.unlock, transaction: "1", bought: true))
  phone.update { $0.settings.selection.color = .b }
  cloud.sync(phone)
  let pad = try await device("iPad")
  cloud.sync(pad)
  #expect(!pad.state.paidUnlock)
  #expect(pad.credit(.unlock, transaction: "2", bought: true))
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.state.settings.selection.color == .b)
}

/// Shop rule 5: a feature bought with pawns on one device stays when Pro, which gave it on
/// another, is taken off.
@MainActor @Test func aFeatureBoughtWithPawnsOutlastsAnotherDevicesPro() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  pad.update { $0.buy("sidePicker") }
  try await Task.sleep(for: .milliseconds(5))
  #expect(phone.credit(.unlock, transaction: "1", bought: true))
  cloud.sync(phone)
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(!pad.state.paidUnlock)
  #expect(pad.state.unlocked == ["sidePicker"])
  #expect(pad.state.pawns == 650)
  #expect(phone.state.pawns == 650)
}

/// Sync rule 11: a save that moves to another iCloud zone starts sync over, so nothing it took in
/// from the old zone goes up to the new one. A save already in its zone carries on.
@MainActor @Test func aSaveMovingToAnotherZoneStartsSyncOver() async throws {
  let cloud = Cloud()
  let storage = MemoryStorage()
  let first = try await device("iPhone", pawns: 700, storage: storage)
  cloud.sync(first)

  let test = AppStore(storage: storage, deviceName: "iPhone")
  test.syncZone = TEST_SYNC_ZONE
  await test.load(book: nil)
  #expect(!test.syncRestart)
  #expect(test.syncPending().isEmpty)

  let store = AppStore(storage: storage, deviceName: "iPhone")
  store.syncZone = STORE_SYNC_ZONE
  await store.load(book: nil)
  #expect(store.syncRestart)
  #expect(store.state.pawns == 700)
  let pending = store.syncPending()
  #expect(pending.count == 1)
  #expect(!pending.contains { cloud.records[$0.id] != nil })

  let again = AppStore(storage: storage, deviceName: "iPhone")
  again.syncZone = STORE_SYNC_ZONE
  await again.load(book: nil)
  #expect(!again.syncRestart)
}

/// Saves rule 4: a test build's folder starts as a copy of the app's folder, once; the original
/// stays as it was for the App Store build.
@Test func aTestBuildCopiesTheSaveOnce() throws {
  let root = FileManager.default.temporaryDirectory.appending(path: "test-space-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: root) }
  let app = FileStorage(folder: root)
  try app.write(SavePaths.save, Data("store".utf8))
  try app.write("sync-device.json", Data("device".utf8))

  let folder = testSaveFolder(in: root)
  let test = FileStorage(folder: folder)
  #expect(try test.read(SavePaths.save) == Data("store".utf8))
  #expect(try test.read("sync-device.json") == Data("device".utf8))
  #expect(!test.exists(TEST_FOLDER))

  try test.write(SavePaths.save, Data("test".utf8))
  try app.write(SavePaths.save, Data("store 2".utf8))
  #expect(testSaveFolder(in: root) == folder)
  #expect(try test.read(SavePaths.save) == Data("test".utf8))
  #expect(try app.read(SavePaths.save) == Data("store 2".utf8))
}
