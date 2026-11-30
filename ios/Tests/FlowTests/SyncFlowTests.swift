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

/// A device that has played: a save from before sync, with `pawns`.
@MainActor private func device(_ name: String, pawns: Int? = nil, storage: MemoryStorage = MemoryStorage()) async throws -> AppStore {
  if let pawns {
    var state = AppState()
    state.pawns = pawns
    state.playGamesPlayed = 4
    try storage.write(ProfileList.savePath(ProfileList.mainId), JSONEncoder().encode(state))
  }
  let store = AppStore(storage: storage, deviceName: name)
  await store.load(book: nil)
  return store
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

/// Two devices spend the same pawns: the later purchase is undone and refunded, and that
/// device gets the notice naming the device that spent first.
@MainActor @Test func theLaterSpendIsRefundedWithANotice() async throws {
  let cloud = Cloud()
  let plan = try #require(shopItem("lensPlan")).price
  let phone = try await device("iPhone", pawns: plan + 100)
  let pad = try await device("iPhone")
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

  pad.dismissRefundNotice()
  cloud.sync(pad)
  #expect(pad.refundNotice == nil)
}

/// The notice names the other device by its model.
@Test func theNoticeNamesTheOtherModel() throws {
  let first = SyncEvent(device: "a", deviceName: "iPad", seq: 1, at: 1, start: "s", ops: [])
  let mine = SyncEvent(device: "b", deviceName: "iPhone", seq: 1, at: 2, start: "s", ops: [], spend: [SyncSpend(item: "lensPlan", price: 500)])
  let notice = refundNotice([SyncSkip(event: mine, first: first)], device: "iPhone")
  #expect(notice?.body == "Your iPad spent these pawns first. Returning 500 pawns.")
  #expect(notice?.rows == [.init(name: "Plan", price: 500)])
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

/// Starting a profile over starts it over on every device.
@MainActor @Test func aResetReachesEveryDevice() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 700)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  pad.resetProfile()
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.state.pawns == 0)
  #expect(phone.state.playGamesPlayed == 0)
}

/// A profile made on one device shows up on the other with its progress; a rename and a
/// delete follow it.
@MainActor @Test func profilesFollowTheirChanges() async throws {
  let cloud = Cloud()
  let phone = try await device("iPhone", pawns: 100)
  let pad = try await device("iPad")
  cloud.sync(phone)
  cloud.sync(pad)
  phone.createProfile("Kid")
  let kid = phone.profiles.active
  phone.update { $0.earn(40) }
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.profiles.profiles.map(\.name) == ["Main", "Kid"])
  pad.switchProfile(kid)
  #expect(pad.state.pawns == 40)

  pad.renameProfile(kid, "Sam")
  cloud.sync(pad)
  cloud.sync(phone)
  #expect(phone.profiles.profiles.map(\.name) == ["Main", "Sam"])

  phone.deleteProfile(kid)
  cloud.sync(phone)
  cloud.sync(pad)
  #expect(pad.profiles.profiles.map(\.id) == [ProfileList.mainId])
  #expect(pad.state.pawns == 100)
}
