import ChessCore
import Game
import Model
import Testing

/// Endgames: Practice starts the first ending to learn; giving away the win ends the round as a miss,
/// and resigning the next one counts as a miss too.
@MainActor @Test func endgameRoundsEndOnASlip() async throws {
  try await headless { app in
    onboard(app)
    try app.openEndgames()
    try await app.practice()
    let game = try #require(app.endgame?.game)
    #expect(game.phase == .playing && game.myTurn)
    let rounds = app.state.endgames.rounds

    let hang = try #require(freeCapture(game.fen))
    try await app.move(hang)
    guard case .failure = try #require(game.outcome) else {
      Issue.record("giving the queen away didn't end the round")
      return
    }
    #expect(game.phase == .over)
    #expect(app.state.endgames.rounds == rounds + 1)
  }
}

/// Endgames: a stalemate you give ends a Win round as "Stalemate", not as a result given away.
@MainActor @Test func aStalemateYouGiveIsStalemate() async throws {
  try await headless { app in
    onboard(app)
    try app.openEndgames()
    app.store.update { $0.endgames.save(SavedEndgame(id: "stale", fen: "k7/8/1K6/8/8/8/8/2Q5 w - - 0 1", goal: .win, name: "Test", at: 0)) }
    let id = try #require(app.state.endgames.entries.first { $0.fen?.hasPrefix("k7/8/1K6") == true }).id
    try await app.playEnding(id)
    try await app.move("Qc7")
    let game = try #require(app.endgame?.game)
    #expect(game.outcome == .failure(text: "Stalemate"))
  }
}

/// Endgames: only a queen counts as queening: a rook promotion plays on.
@MainActor @Test func onlyAQueenIsQueened() async throws {
  try await headless { app in
    onboard(app)
    try app.openEndgames()
    app.store.update { $0.endgames.save(SavedEndgame(id: "rook", fen: "7k/4P3/8/8/8/8/8/K7 w - - 0 1", goal: .win, name: "Test", at: 0)) }
    let id = try #require(app.state.endgames.entries.first { $0.fen?.hasPrefix("7k/4P3") == true }).id
    try await app.playEnding(id)
    try await app.move("e8=R+")
    #expect(app.endgame?.game?.outcome == nil)
  }
}

/// Endgames: a Hold Draw asks only for the draw: a win you let go back to a draw plays on.
@MainActor @Test func aHoldDrawPlaysOnWhenAWinGoesBackToADraw() async throws {
  try await headless { app in
    onboard(app)
    try app.openEndgames()
    app.store.update { $0.endgames.save(SavedEndgame(id: "hold", fen: "4k3/8/8/8/8/8/4P3/3RK3 w - - 0 1", goal: .hold, name: "Test", at: 0)) }
    let id = try #require(app.state.endgames.entries.first { $0.fen?.hasPrefix("4k3/8/8/8/8/8/4P3/3RK3") == true }).id
    try await app.playEnding(id)
    try await app.move("Rd7")
    let game = try #require(app.endgame?.game)
    #expect(game.outcome == nil)
    #expect(game.moves == ["Rd7", "Kxd7"])
  }
}

/// Middlegame: one of your lines is played out to a middlegame for you, then the run is yours from there.
@MainActor @Test func middlegameHandsOverAfterYourLine() async throws {
  try await headless { app in
    onboard(app)
    try await app.openMiddlegame()
    #expect(app.screen == .middlegame)
    let run = try #require(app.run)
    let handoff = try #require(run.handoff)
    #expect(run.intro == .done)
    #expect(run.run.played == handoff.line)
    let rep = try #require(app.state.playbookList.first { $0.color == run.run.color })
    let yours = Array(handoff.line.prefix(handoff.prep))
    #expect(!yours.isEmpty && nodeAtLine(rep, yours) != nil, "the handoff starts with a line from your Playbook")
    #expect(run.myTurn && run.live)
  }
}

/// Middlegame: Next on a run still in play ends it where it stands and records it before the next begins.
@MainActor @Test func middlegameNextRecordsTheRunInPlay() async throws {
  try await headless { app in
    onboard(app)
    try await app.openMiddlegame()
    let games = app.state.games.count
    let ended = app.state.middlegame
    #expect(app.run?.finish == nil)
    try await app.next()
    #expect(app.state.games.count == games + 1)
    #expect(app.state.middlegame != ended)
  }
}

/// Middlegame rule 11: the first run's card is dealt before its board, and the handoff replays from move one.
@MainActor @Test func middlegameDealsItsFirstRun() async throws {
  try await headless { app in
    onboard(app)
    let session = MiddlegameSession(store: app.store, tree: app.tree, index: app.index)
    session.start()
    // The handoff is built, but nothing on the clock has run: the card is still being dealt.
    await app.idle(limit: 0)
    let run = try #require(session.model)
    #expect(run.intro == .announce && run.held)
    #expect(run.shownFen == START_FEN, "the card shows where the replay starts")
    session.exit()
  }
}

/// Middlegame rule 12: a finished run stays on its board, and the next run is drawn from the deck and dealt
/// straight onto the board, past the replay.
@MainActor @Test func middlegameDrawsTheNextRunFromTheDeck() async throws {
  try await headless { app in
    onboard(app)
    try await app.openMiddlegame()
    let first = try #require(app.run)
    await app.endRound()
    #expect(first.phase == .over && first.finish != nil && app.run === first, "the finished run stays on its board")
    let session = try #require(app.middlegame)
    let color = try #require(session.draw())
    #expect(session.draw() == color, "a card drawn again is the same card")
    session.dealt()
    await app.idle()
    let next = try #require(app.run)
    #expect(next !== first && session.building == nil)
    #expect(next.run.color == color)
    #expect(next.run.played == next.handoff?.line)
    #expect(next.intro != .announce, "a card dealt from the deck isn't announced again")
  }
}

/// Middlegame rule 12: with no next line to draw from the deck, the mode goes back Home with a toast, as when
/// the first run can't start.
@MainActor @Test func middlegameGoesHomeWhenTheDeckHasNoLine() async throws {
  try await headless { app in
    onboard(app)
    try await app.openMiddlegame()
    await app.endRound()
    app.store.update { state in
      for id in state.playbooks.keys {
        state.playbooks[id]?.rootChildren = []
        state.playbooks[id]?.nodes = [:]
      }
    }
    _ = app.takeSignals()
    try await app.next()
    #expect(app.screen == .home)
    #expect(app.takeSignals().contains(.toast("No line to play out here")))
  }
}

/// Middlegame rule 13: a blunder pauses the game instead of ending it. Swiping the deck down plays on, and
/// Middlegame's record, counted at the blunder, doesn't move again.
@MainActor @Test func middlegameKeepsPlayingPastABlunder() async throws {
  try await headless { app in
    onboard(app)
    try await app.openMiddlegame()
    let run = try #require(app.run)
    let before = app.state.middlegame
    for _ in 0..<20 {
      guard run.live else { break }
      try await app.move(try #require(hangingQueenMove(run.run.fen) ?? quietMove(run.run.fen)))
    }
    #expect(run.phase == .blunder)
    guard case .blunder = run.session.ending else {
      Issue.record("the run didn't end on a blunder")
      return
    }
    let counted = app.state.middlegame
    #expect(counted != before, "the run counted at the blunder")
    let pawns = app.state.pawns
    await app.keepPlaying()
    #expect(run.afterBlunder && run.finish == nil && run.blunderMove != nil)
    for _ in 0..<8 {
      guard run.live, let move = legalMoves(run.run.fen).first?.san else { break }
      try await app.move(move)
    }
    if run.live { await app.endRound() }
    #expect(run.finish != nil)
    #expect(app.state.middlegame == counted && app.state.pawns == pawns, "nothing after the blunder counts")
  }
}
