import Foundation
import Game

/// Which data this build uses. App Store builds use the app's folder and the App Store iCloud zone.
/// Test builds (TestFlight, Xcode, the simulator) buy Playbook Pro free from a test store, so they keep
/// their own save in `TEST_FOLDER` and sync in their own zone: nothing they earn reaches an App Store build.
enum BuildSpace {
  static let isTest: Bool = isXcode || Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"

  /// Whether Xcode installed this build: a Debug build, the simulator, or an install carrying a
  /// provisioning profile, which TestFlight and App Store installs never have.
  static let isXcode: Bool = {
    #if DEBUG || targetEnvironment(simulator)
    return true
    #else
    return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
    #endif
  }()

  /// The folder this build keeps its files in.
  static let folder: URL = isTest ? testSaveFolder(in: .applicationSupportDirectory) : .applicationSupportDirectory

  /// The iCloud zone this build syncs in.
  static let zone = isTest ? TEST_SYNC_ZONE : STORE_SYNC_ZONE
}
