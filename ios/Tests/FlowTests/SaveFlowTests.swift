import Foundation
import Game
import Model
import Testing

/// What a session changes is saved: a relaunch on the same storage picks up where it left off.
@MainActor @Test func aRelaunchKeepsTheSave() async throws {
  let storage = MemoryStorage()
  let before = try await HeadlessApp.run(book: BOOK, storage: storage) { app in
    onboard(app)
    await app.openPlay()
    await app.endRound()
    return app.state
  }
  #expect(before.games.count == 1)
  try await HeadlessApp.run(book: BOOK, storage: storage) { app in
    #expect(app.screen == .home)
    #expect(app.state.games == before.games)
    #expect(app.state.playbooks == before.playbooks)
  }
}

/// Saves rule 3: an older version's profile in use becomes the save; the main save it replaces
/// is kept beside it, and sync starts over.
@MainActor @Test func theProfileInUseBecomesTheSave() async throws {
  let storage = MemoryStorage()
  var main = AppState()
  main.pawns = 100
  var mine = AppState()
  mine.pawns = 900
  mine.playGamesPlayed = 12
  try storage.write(SavePaths.save, JSONEncoder().encode(main))
  try storage.write(SavePaths.folder("mine") + "/playbook.json", JSONEncoder().encode(mine))
  try storage.write("profiles.json", Data(#"{"profiles":[{"id":"main","name":"Main"},{"id":"mine","name":"Mine"}],"active":"mine"}"#.utf8))
  let store = AppStore(storage: storage)
  await store.load(book: nil)
  #expect(store.state.pawns == 900)
  #expect(store.state.playGamesPlayed == 12)
  #expect(store.syncRestart)
  #expect(!storage.exists("profiles.json"))
  let kept = storage.files.keys.filter { $0.hasPrefix(SavePaths.folder(SavePaths.mainId) + "/playbook-before-profiles-") }
  #expect(kept.count == 1)
  let old = try JSONDecoder().decode(AppState.self, from: storage.read(try #require(kept.first)))
  #expect(old.pawns == 100)
}

/// Saves rule 3: on the main profile already, the save stays as it was.
@MainActor @Test func theMainProfileStaysTheSave() async throws {
  let storage = MemoryStorage()
  var main = AppState()
  main.pawns = 100
  try storage.write(SavePaths.save, JSONEncoder().encode(main))
  try storage.write("profiles.json", Data(#"{"profiles":[{"id":"main","name":"Main"},{"id":"mine","name":"Mine"}],"active":"main"}"#.utf8))
  let store = AppStore(storage: storage)
  await store.load(book: nil)
  #expect(store.state.pawns == 100)
  #expect(!store.syncRestart)
}

/// The same seed plays the same game: a headless run replays exactly.
@MainActor @Test func theSameSeedReplaysTheSameGame() async throws {
  func game(_ seed: UInt32) async throws -> [String] {
    try await headless(seed: seed) { app in
      onboard(app)
      try app.select(side: .b, start: .freeform)
      await app.openPlay()
      for _ in 0..<12 {
        guard let run = app.run, run.live, let move = run.prepNow.first ?? goodMove(run.run.fen) else { break }
        try await app.move(move)
      }
      return app.moves
    }
  }
  let first = try await game(7)
  #expect(first.count > 6)
  #expect(try await game(7) == first)
}
