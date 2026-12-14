import Game
import Model
import SwiftUI

@main
struct ChessPlaybookApp: App {
  @State private var store = AppStore.live()
  @State private var toasts = Toasts()
  @State private var cash = CashStore()
  @State private var gameCenter = GameCenter()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      // A new session (a reset, say) starts every screen over.
      RootView().id(store.session)
        .environment(store)
        .environment(toasts)
        .environment(cash)
        .environment(gameCenter)
        .preferredColorScheme(.dark)
        .task {
          // A Release build ignores developer settings a Debug build left on the device.
          store.devAllowed = DevAccess.allowed
          await store.load()
          CloudSync.shared.start(store)
          // The developer tools' clock, kept on this device.
          if store.dev.daysAhead > 0 {
            Env.travel.set(store.dev.daysAhead)
            store.restartScreens()
          }
          gameCenter.start(store)
          await cash.start(store)
        }
        // A new session: the unlock, if owned, is credited again, and Game Center hears the milestones.
        .onChange(of: store.session) {
          store.reportAchievements()
          Task { await cash.restore() }
        }
        .onChange(of: scenePhase) { _, phase in
          if phase == .background {
            store.settleSaves()
            CloudSync.shared.sendNow()
          }
          if phase == .active { CloudSync.shared.fetchNow() }
        }
    }
  }
}
