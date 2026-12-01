import Game
import GameKit
import Model
import SwiftUI

/// Game Center: the player signed in quietly at launch, and milestones reported as achievements
/// while signed in. iOS's own sign-in screen waits for the Game Center button.
@Observable @MainActor
final class GameCenter: AchievementCenter {
  /// iOS's sign-in screen, when the player isn't signed in.
  @ObservationIgnored private var login: UIViewController?
  @ObservationIgnored private weak var store: Game.AppStore?

  /// Start once the saved state is loaded.
  func start(_ store: Game.AppStore) {
    self.store = store
    GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, _ in
      nonisolated(unsafe) let login = viewController
      Task { @MainActor in self?.authenticated(login) }
    }
  }

  private func authenticated(_ login: UIViewController?) {
    self.login = login
    guard let store else { return }
    if GKLocalPlayer.local.isAuthenticated {
      store.services.achievements = self
      // A player just signed in hears every milestone, the ones earned before included.
      store.reportAchievements(fresh: true)
    } else {
      store.services.achievements = nil
    }
  }

  func report(_ reports: [AchievementReport]) {
    let achievements = reports.map { report in
      let achievement = GKAchievement(identifier: report.id)
      achievement.percentComplete = report.percent
      achievement.showsCompletionBanner = true
      return achievement
    }
    GKAchievement.report(achievements, withCompletionHandler: nil)
  }

  /// The achievements in Game Center, or iOS's sign-in screen first when the player isn't signed in.
  func open() {
    if GKLocalPlayer.local.isAuthenticated {
      GKAccessPoint.shared.trigger(state: .achievements) {}
    } else if let login, let top = Self.topController() {
      top.present(login, animated: true)
    } else if let top = Self.topController() {
      // iOS has stopped offering its sign-in screen here (Game Center is off, or it was turned
      // away before): the player signs in from Settings.
      let alert = UIAlertController(title: "Game Center", message: "Sign in to Game Center in Settings to see achievements.", preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "OK", style: .default))
      top.present(alert, animated: true)
    }
  }

  private static func topController() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
    var top = scene?.keyWindow?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
