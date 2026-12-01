import Foundation

/// The iCloud zone App Store builds sync in.
public let STORE_SYNC_ZONE = "AppStore"
/// The iCloud zone test builds (TestFlight, Xcode) sync in. Builds before the split all used it.
public let TEST_SYNC_ZONE = "Playbook"
/// The folder a test build keeps its files in, inside the app's folder.
public let TEST_FOLDER = "TestBuild"

/// A test build's folder for its files: `TEST_FOLDER` inside `root`. The first time, it starts
/// as a copy of everything `root` holds, so a tester carries on from the shared save while the
/// original stays for the App Store build.
public func testSaveFolder(in root: URL) -> URL {
  let files = FileManager.default
  let folder = root.appending(path: TEST_FOLDER)
  guard !files.fileExists(atPath: folder.path) else { return folder }
  // Copied aside and moved in whole, so a copy cut short is started again next launch.
  let copying = root.appending(path: TEST_FOLDER + "-copying")
  try? files.removeItem(at: copying)
  do {
    try files.createDirectory(at: copying, withIntermediateDirectories: true)
    for name in try files.contentsOfDirectory(atPath: root.path) where name != TEST_FOLDER && name != TEST_FOLDER + "-copying" {
      try files.copyItem(at: root.appending(path: name), to: copying.appending(path: name))
    }
    try files.moveItem(at: copying, to: folder)
  } catch {
    try? files.removeItem(at: copying)
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  return folder
}

extension AppStore {
  private var zoneFile: String { "sync-zone" }

  /// The save starts sync over when it moves to another iCloud zone: what it took in from the
  /// old zone stays out of the new one. A save with no zone recorded was synced in `TEST_SYNC_ZONE`.
  func takeSyncZone() {
    guard let syncZone else { return }
    let last = (try? storage.read(zoneFile)).flatMap { String(data: $0, encoding: .utf8) } ?? TEST_SYNC_ZONE
    if last != syncZone { forgetSync() }
    try? storage.write(zoneFile, Data(syncZone.utf8))
  }
}
