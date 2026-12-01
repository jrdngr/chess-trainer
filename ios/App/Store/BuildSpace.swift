import Foundation
import Game

/// Which data this build uses. App Store builds use the app's folder and the App Store iCloud zone.
/// Test builds (TestFlight, Xcode, the simulator) buy Playbook Pro free from a test store, so they keep
/// their own save in `TEST_FOLDER` and sync in their own zone: nothing they earn reaches an App Store build.
enum BuildSpace {
  static let isTest: Bool = {
    #if DEBUG || targetEnvironment(simulator)
    return true
    #else
    // Xcode installs carry a provisioning profile; TestFlight installs have a sandbox receipt.
    return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
      || Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    #endif
  }()

  /// The folder this build keeps its files in.
  static let folder: URL = isTest ? testSaveFolder(in: .applicationSupportDirectory) : .applicationSupportDirectory

  /// The iCloud zone this build syncs in.
  static let zone = isTest ? TEST_SYNC_ZONE : STORE_SYNC_ZONE
}
