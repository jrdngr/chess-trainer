import ChessCore
import Game
import Model
import Testing

/// Home with the Classical starter set, White, Drill.
@MainActor private func drillAsWhite(_ app: HeadlessApp) async throws {
  onboard(app)
  try app.select(side: .w, start: .drill)
  await app.openPlay()
}

/// Play every prepared move until the prep runs out.
@MainActor private func playPrep(_ app: HeadlessApp) async throws {
  while let run = app.run, run.live, let next = run.prepNow.first { try await app.move(next) }
}

/// A Drill round: it starts on a move of yours past move one, scores each prepared move,
/// leaves the end of the prep to its pawns, and an ended round goes into the history and counts for the next.
@MainActor @Test func drillRoundScoresPrepAndIsRecorded() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let run = try #require(app.run)
    #expect(run.run.played.isEmpty == false, "a Drill run never starts from White's move one")
    #expect(run.myTurn && !run.prepNow.isEmpty, "it starts on one of your prepared moves")
    #expect(run.label == .on)

    _ = app.takeSignals()
    try await playPrep(app)
    let pops = app.signals.compactMap { if case .pop(let pop) = $0 { return pop } else { return nil } }
    #expect(!pops.isEmpty && pops.allSatisfy(\.found), "every prepared move is ticked")
    #expect(!app.callouts.contains("Prep complete"), "a finished prep says so only with its pawns")
    #expect(app.run?.label != .on)

    await app.endRound()
    let finish = try #require(app.run?.finish)
    #expect(finish.how == .ended)
    let game = try #require(app.state.games.last)
    #expect(game.mode == .play && game.moves == app.moves)

    let before = app.store.autoHistory.focuses.count
    try await app.next()
    #expect(app.store.autoHistory.focuses.count == before + 1, "the finished round counts toward the next one's start")
    #expect(app.run?.finish == nil && app.run?.live == true)
  }
}

/// A finished round counts toward the milestones: a completed prep toward Consistency.
@MainActor @Test func aFinishedRoundCountsTowardMilestones() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    try await playPrep(app)
    await app.endRound()
    #expect(app.state.milestoneRecord.cleanPrep == 1)
    #expect(app.state.milestoneRecord.lastGame == app.state.games.first?.id)
  }
}

/// Game Center, while signed in, hears the milestones a finished round moved on, and only those.
@MainActor @Test func aFinishedRoundReportsAchievements() async throws {
  try await headless { app in
    let center = RecordingCenter()
    app.services.achievements = center
    try await drillAsWhite(app)
    app.store.reportAchievements(fresh: true)
    let before = center.reports.count
    try await playPrep(app)
    await app.endRound()
    let sent = center.reports.dropFirst(before)
    #expect(sent.contains { $0.id == "consistency" && $0.percent == 10 }, "one clean prep of ten")
    #expect(!sent.contains { $0.id == "first-mate" })
    app.store.reportAchievements()
    #expect(center.reports.count == before + sent.count, "nothing new, nothing sent")
  }
}

@MainActor private final class RecordingCenter: AchievementCenter {
  var reports: [AchievementReport] = []
  func report(_ reports: [AchievementReport]) { self.reports += reports }
}

/// A round leaves a trail in the event log: its start, each move with its judgement, the
/// pawns it paid and its end.
@MainActor @Test func aRoundIsLogged() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let id = try #require(app.run).run.id
    try await playPrep(app)
    await app.endRound()
    let mine = app.state.events.filter { $0.game == id }
    let kinds = mine.map(\.kind)
    for kind in ["game-start", "prep-answer", "end-round", "game-end"] {
      #expect(kinds.contains(kind), "\(kind) is logged")
    }
    #expect(kinds.first == "game-start")
    let answer = try #require(mine.first { $0.kind == "prep-answer" })
    #expect(answer.san != nil && answer.fen != nil)
    let paid = app.state.events.filter { $0.kind == "pawns" }
    #expect(paid.contains { $0.source == "prepComplete" && ($0.count ?? 0) >= 1 })
  }
}

/// A clean prep pays pawns onto the balance as it runs out, and the day's first finished game pays the streak,
/// which waits to pop out of the streak ring on Home.
@MainActor @Test func aCleanPrepPaysPawns() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let before = app.state.pawns
    _ = app.takeSignals()
    try await playPrep(app)
    let paid = app.signals.compactMap { if case .pawns(let award) = $0 { return award } else { return nil } }
    let asked = try #require(app.run).session.prepTimes.count
    let prep = paid.filter { $0.event == .prepComplete }
    #expect(prep.reduce(0) { $0 + $1.count } == asked, "a pawn for each prep move asked")
    let last = try #require(prep.first)
    if case .square = last.source {} else { Issue.record("the last prep move's pawn goes straight to the counter, not \(last.source)") }
    #expect(last.count == 1)
    if asked > 1 { #expect(prep.dropFirst().first == PawnAward(.prepComplete, .pot, count: asked - 1), "the pot pays the rest") }
    let earned = try #require(app.run).session.state.extras.pawns
    #expect(earned == paid.reduce(0) { $0 + $1.count } && earned >= 1)
    #expect(app.state.pawns == before + earned)
    let runId = try #require(app.run).run.id
    #expect(app.state.events.contains { $0.kind == "pawns" && $0.game == runId }, "the pawns are the game's, for its export")

    await app.endRound()
    #expect(app.state.pawns == before + earned + 10, "the day's first game pays the streak")
    #expect(app.state.pawnStreak.days == 1)
    #expect(app.store.streakWaiting == 10 && app.store.shownPawns == app.state.pawns - 10 - app.store.pawnDrops.reduce(0) { $0 + $1.flying },
            "the streak pawn waits for Home before the counter shows it")

    app.store.showStreakPawns()
    #expect(app.store.streakWaiting == 0)
    #expect(app.store.pawnDrops.last?.award == PawnAward(.streak, .streak, count: 10), "it pops out of the streak ring")
  }
}

/// With the App Store unlock, every award pays double: the counter, the end screen and the streak all
/// show the doubled pawns, and the balance takes exactly them.
@MainActor @Test func theUnlockDoublesEveryPawn() async throws {
  try await headless { app in
    app.store.credit(.unlock, transaction: "1")
    try await drillAsWhite(app)
    let before = app.state.pawns
    _ = app.takeSignals()
    try await playPrep(app)
    let paid = app.signals.compactMap { if case .pawns(let award) = $0 { return award } else { return nil } }
    let asked = try #require(app.run).session.prepTimes.count
    #expect(paid.reduce(0) { $0 + $1.count } == 2 * asked, "two pawns for each prep move asked")
    #expect(app.state.pawns == before + 2 * asked)

    await app.endRound()
    #expect(app.run?.finish?.ended.extras.pawns == 2 * asked, "the end screen counts the doubled pawns")
    #expect(app.state.pawns == before + 2 * asked + 20, "the streak's 10 pays 20")
    #expect(app.store.streakWaiting == 20)
  }
}

/// Pawns paid in Play that take the balance to 50 point out the close button, the way to the Pawn Shop.
@MainActor @Test func enoughPawnsPointToTheShop() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    app.store.update {
      $0.settings.seenTips = Set(GameTip.allCases).subtracting([.endSession])
      $0.pawns = END_SESSION_TIP_PAWNS - 1
    }
    try await playPrep(app)
    #expect(app.state.pawns >= END_SESSION_TIP_PAWNS)
    #expect(app.run?.tip == .endSession)
    #expect(app.state.settings.seen(.endSession))
  }
}

/// Short of 50, pawns paid say nothing about the Pawn Shop.
@MainActor @Test func fewPawnsDontPointToTheShop() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    app.store.update {
      $0.settings.seenTips = Set(GameTip.allCases).subtracting([.endSession])
      $0.pawns = 0
    }
    try await playPrep(app)
    #expect(app.state.pawns < END_SESSION_TIP_PAWNS)
    #expect(app.run?.tip != .endSession && !app.state.settings.seen(.endSession))
  }
}

/// A Play game ended before its prep was completed doesn't make the streak's day.
@MainActor @Test func theStreakWaitsForACompletedPrep() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let before = app.state.pawns
    await app.endRound()
    #expect(app.state.pawnStreak.days == 0 && app.store.streakWaiting == 0)
    #expect(app.state.pawns == before)
  }
}

/// Under the counter, the first pawn of each award to land says why it was paid; pawns going into the pot say nothing.
@MainActor @Test func landingPawnsSayWhyTheyWerePaid() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    app.store.dropInPot("e4")
    let toPot = try #require(app.store.pawnDrops.last)
    app.store.landed(toPot.id)
    #expect(app.store.pawnReason == nil, "a pawn into the pot isn't paid yet")
    app.store.pay(PawnAward(.blunderPunished, .square("d5"), count: 3))
    let drop = try #require(app.store.pawnDrops.last)
    app.store.landed(drop.id)
    #expect(app.store.pawnReason == PawnReason(text: "Blunder punished", id: drop.id))
    app.store.pay(PawnAward(.checkmate, .board, count: 15))
    let mate = try #require(app.store.pawnDrops.last)
    app.store.landed(drop.id)
    #expect(app.store.pawnReason?.text == "Blunder punished", "only the first pawn of an award names it")
    app.store.landed(mate.id)
    #expect(app.store.pawnReason?.text == "Checkmate")
    app.store.pay(PawnAward(.distance, .marker, count: 10))
    let marker = try #require(app.store.pawnDrops.last)
    app.store.landed(marker.id)
    #expect(app.store.pawnReason?.text == "Checkmate", "distance pawns say nothing: the bar they leave says it")
  }
}

/// A wrong move on your prep shows the prepared one, fails its card and logs the mistake.
@MainActor @Test func missingAPreparedMoveShowsItAndLogsIt() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let run = try #require(app.run)
    let fen = run.run.fen
    let expected = try #require(run.prepNow.first)
    let wrong = try #require(legalMoves(fen).first { !run.prepNow.contains($0.san) })
    _ = app.takeSignals()
    try await app.move(wrong.san)

    let miss = app.signals.compactMap { if case .miss(let m) = $0 { return m } else { return nil } }.first
    #expect(miss?.expected == expected)
    #expect(app.state.mistakes.contains { $0.fen == fen && $0.played == wrong.san && $0.expected == expected })
    #expect(app.run?.label == .off)
    #expect(app.run?.tip == .missedMove,
            "the miss says to remember the move")
  }
}

/// A blunder where the prep had a move is a miss too: the pot's pawns drain and nothing pays.
@MainActor @Test func aBlunderOnAPreparedMoveDrainsThePot() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let before = app.state.pawns
    try await app.move(try #require(app.run?.prepNow.first))
    let run = try #require(app.run)
    #expect(run.pot == 1 && !run.prepNow.isEmpty)
    try await app.move(try #require(freeCapture(run.run.fen)))
    guard case .blunder = app.run?.session.ending else {
      Issue.record("the run didn't end on a blunder")
      return
    }
    #expect(app.run?.pot == 0 && app.run?.potDrain?.count == 1)
    #expect(app.state.pawns == before)
  }
}

/// Past the prep, a move that hangs the queen ends the run on the blunder, with the threat to show,
/// and going on reaches the end screen. The game's history ends on the move that lost.
@MainActor @Test func aBlunderEndsTheRun() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    try await playPrep(app)
    for _ in 0..<20 {
      guard let run = app.run, run.live else { break }
      let hang = try #require(hangingQueenMove(run.run.fen) ?? quietMove(run.run.fen))
      try await app.move(hang)
    }
    let run = try #require(app.run)
    #expect(run.phase == .blunder)
    guard case .blunder(let played, _, let lost, _, _) = run.session.ending else {
      Issue.record("the run didn't end on a blunder")
      return
    }
    #expect(lost >= 80)
    #expect(run.blunder?.threat != nil)
    app.continueToEnd()
    #expect(app.run?.phase == .over)
    let game = try #require(app.state.games.last)
    #expect(game.moves == run.run.played + [played], "the history keeps the move that lost")
  }
}

/// Keep playing past a blunder: the blunder lands, the computer answers, and the game is played out with nothing
/// scoring. A later blunder stops it again, and keep playing goes on past that too. The run counted once, at the
/// first blunder; its end shows the deck again and the history keeps every move.
@MainActor @Test func keepPlayingPastABlunderScoresNothing() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    try await playPrep(app)
    for _ in 0..<20 {
      guard let run = app.run, run.live else { break }
      try await app.move(try #require(hangingQueenMove(run.run.fen) ?? quietMove(run.run.fen)))
    }
    let run = try #require(app.run)
    #expect(run.phase == .blunder)
    guard case .blunder(let played, _, _, _, _) = run.session.ending else {
      Issue.record("the run didn't end on a blunder")
      return
    }
    #expect(run.blunderCall != nil, "the blunder has a reason")
    let blunderAt = run.run.played.count
    let pawns = app.state.pawns, score = app.state.score, record = app.state.runRecord, gamesPlayed = app.state.playGamesPlayed
    await app.keepPlaying()
    #expect(run.afterBlunder && run.finish == nil)
    #expect(run.run.played.count > blunderAt && run.run.played[blunderAt] == played, "the blunder is on the board, answered")
    #expect(run.blunderMove == moveNumber(blunderAt))
    // Another blunder stops the game the same way, with its reason, and keep playing goes on past it.
    for _ in 0..<20 {
      guard run.live else { break }
      try await app.move(try #require(hangingQueenMove(run.run.fen) ?? quietMove(run.run.fen)))
    }
    #expect(run.phase == .blunder && run.finish != nil, "a later blunder stops the game again")
    guard case .blunder(let again, _, _, _, _) = run.session.ending else {
      Issue.record("the played-out game didn't stop on a later blunder")
      return
    }
    #expect(run.blunderCall != nil, "the later blunder has a reason")
    let againAt = run.run.played.count
    await app.keepPlaying()
    #expect(run.live && run.run.played[againAt] == again, "the later blunder lands and the game goes on")
    #expect(run.blunderMove == moveNumber(blunderAt), "the header keeps the first blunder's move")
    for _ in 0..<12 {
      guard run.live, let move = legalMoves(run.run.fen).first?.san else { break }
      try await app.move(move)
      if run.phase == .blunder { await app.keepPlaying() }
    }
    if run.live { await app.endRound() }
    #expect(run.phase == .over && run.finish != nil, "the game's end brings the deck back")
    #expect(app.state.pawns == pawns, "no pawns after the blunder")
    #expect(app.state.score == score && app.state.runRecord == record && app.state.playGamesPlayed == gamesPlayed, "the run counted once, at the blunder")
    let game = try #require(app.state.games.first { $0.id == run.run.id })
    #expect(game.moves == run.run.played, "the history keeps the game played out")
  }
}

/// Freeform starts from move one: nothing is played for you.
@MainActor @Test func freeformStartsFromMoveOne() async throws {
  try await headless { app in
    onboard(app)
    try app.select(side: .w, start: .freeform)
    await app.openPlay()
    let run = try #require(app.run)
    #expect(run.run.played.isEmpty)
    #expect(run.round?.free == true)
  }
}

/// With an empty Playbook, Play's first game adds moves from move one: each pick goes into the
/// Playbook and is played, Undo takes the last one out, and the game goes on once the fill is done.
@MainActor @Test func firstGameGrowsThePlaybookFromMoveOne() async throws {
  try await headless { app in
    onboard(app, recommended: false)
    await app.openPlay()
    let run = try #require(app.run)
    #expect(run.firstGame && run.fill != nil)
    #expect(run.tip == .growth, "growth's tip shows as the fill opens")
    #expect(app.choices.contains("e4"))

    try await app.move("e4")
    let white = { app.state.playbookList.first { $0.color == .w } }
    #expect(white().flatMap { nodeAtLine($0, ["e4"]) } != nil)
    #expect(app.moves.count == 2, "the opponent replies to the added move")

    let second = try #require(app.choices.first)
    try await app.move(second)
    #expect(white().flatMap { nodeAtLine($0, Array(app.moves.prefix(3))) } != nil)
    await app.undo()
    #expect(app.moves.count == 2)
    #expect(white().flatMap { nodeAtLine($0, ["e4", app.moves[1], second]) } == nil, "Undo takes the move out of the Playbook")
  }
}

/// Home set for a Drill run heading for a gap with none of your moves on its line past White's
/// first, 1.c4: the English, known well and played often since its last move was added.
@MainActor private func englishGapDue(_ app: HeadlessApp) throws {
  onboard(app, recommended: false)
  app.store.update { state in
    let id = state.ensurePlaybook(.w)
    state.addLine(id, ["c4", "e5", "g3"], .fixed(.book))
    for _ in 0..<4 { state.answered(id, START_FEN, "c4", .easy) }
    if let english = deepestNodeAlong(app.tree, ["c4", "e5", "g3"]) {
      state.formAtMove.white[english.key] = Array(repeating: 1, count: FORM_MIN_ANSWERS)
    }
    let selection = Selection(color: .w, opening: ANY_OPENING)
    let after = lastAddedAt(state.playbookList) + 1
    for i in 0..<CURVE_LEVEL_GAMES[1]! {
      state.recordGame(GameRecord(
        id: "g\(i)", mode: .play, at: after + Double(i), color: .w, picked: selection, opening: selection.opening, moves: ["c4"],
        result: "*", termination: "ended"))
    }
  }
  try app.select(side: .w, start: .drill)
}

/// A Drill run heading for a gap with none of your moves on its line past White's first starts at
/// the gap, the moves to it played for you, and opens growth there at once. Never at move one.
@MainActor @Test func aGapRunWithNothingOnItsLineStartsAtTheGap() async throws {
  try await headless { app in
    try englishGapDue(app)
    let gap = try #require(steerGap(app.state, app.tree, app.state.settings.selection))
    #expect(gap.path == ["c4"])
    await app.openPlay()
    let run = try #require(app.run)
    #expect(run.run.played == gap.line, "it opens at the reply you have no answer to")
    #expect(run.fill != nil, "growth is open")
  }
}

/// A gap run's prep asks nothing: growing it and ending the round leaves Consistency as it was.
@MainActor @Test func aPrepThatAskedNothingLeavesConsistency() async throws {
  try await headless { app in
    try englishGapDue(app)
    await app.openPlay()
    #expect(app.run?.fill != nil && app.run?.session.prepStatus == .complete)
    try await app.move(try #require(app.choices.first))
    await app.endRound()
    #expect(app.state.milestoneRecord.lastGame == app.state.games.first?.id)
    #expect(app.state.milestoneRecord.cleanPrep == 0)
  }
}

/// A gap run ended before a move of your own doesn't make the streak's day, though its prep is complete.
@MainActor @Test func aRunEndedBeforeYourFirstMovePaysNoStreak() async throws {
  try await headless { app in
    try englishGapDue(app)
    await app.openPlay()
    #expect(app.run?.session.prepStatus == .complete)
    await app.endRound()
    #expect(app.state.pawnStreak.days == 0 && app.store.streakWaiting == 0)
  }
}

/// A Drill run on the Ruy Lopez, e4 e5 Nf3 Nc6 Bb5, with every move known well and no answer
/// past it: growth is due at the end of the prep.
@MainActor private func ruyLopezWithGrowthDue(_ app: HeadlessApp) async throws {
  onboard(app, recommended: false)
  let moves = ["e4", "e5", "Nf3", "Nc6", "Bb5"]
  app.store.update { state in
    state.unlocked.insert(ShopFeature.openingPicker.rawValue)
    let id = state.ensurePlaybook(.w)
    state.addLine(id, moves, .fixed(.book))
    let fens = walkSan(moves).fens
    for _ in 0..<4 { for i in stride(from: 0, to: moves.count, by: 2) { state.answered(id, fens[i], moves[i], .easy) } }
    let selection = Selection(color: .w, opening: ANY_OPENING)
    let after = lastAddedAt(state.playbookList) + 1
    for i in 0..<5 {
      state.recordGame(GameRecord(
        id: "g\(i)", mode: .play, at: after + Double(i), color: .w, picked: selection, opening: selection.opening,
        moves: moves, result: "*", termination: "ended"))
    }
  }
  try app.select(side: .w, start: .drill, opening: "e4 e5 Nf3 Nc6 Bb5")
  #expect(steerGap(app.state, app.tree, app.state.settings.selection)?.path == moves)
  await app.openPlay()
}

/// When growth is due, the prep's pot waits for a move added: one pays it out of the pot.
@MainActor @Test func dueGrowthHoldsThePrepPawnUntilAMoveIsAdded() async throws {
  try await headless { app in
    try await ruyLopezWithGrowthDue(app)
    let before = app.state.pawns
    try await playPrep(app)
    let run = try #require(app.run)
    #expect(run.fill != nil, "growth opens where the prep ran out")
    #expect(run.heldPrepPawn?.event == .prepComplete)
    let held = try #require(run.heldPrepPawn).count
    #expect(held == run.session.prepTimes.count && run.pot == held, "the pot holds a pawn for each prep move")
    #expect(run.tip == .growth || run.tip == .growthPawn)
    #expect(app.state.pawns == before, "nothing paid yet")

    let pick = try #require(app.choices.first)
    _ = app.takeSignals()
    try await app.move(pick)
    let paid = app.signals.compactMap { if case .pawns(let award) = $0 { return award } else { return nil } }
    #expect(paid.first?.source == .pot, "they fly out of the pot")
    #expect(app.run?.heldPrepPawn == nil && app.run?.pot == 0)
    #expect(app.state.pawns == before + held)

    // Undo of the only move added puts the pawns back in the pot; Done then drains it.
    app.run?.undoAdded()
    #expect(app.run?.heldPrepPawn?.count == held && app.run?.pot == held)
    #expect(app.state.pawns == before)
    await app.doneAdding()
    #expect(app.state.pawns == before)
  }
}

/// With the unlock, Undo of the move added takes back the doubled pawns the add paid, no more and no less.
@MainActor @Test func undoTakesBackTheDoubledPawnsTheAddPaid() async throws {
  try await headless { app in
    app.store.credit(.unlock, transaction: "1")
    try await ruyLopezWithGrowthDue(app)
    let before = app.state.pawns
    try await playPrep(app)
    let held = try #require(app.run?.heldPrepPawn).count
    try await app.move(try #require(app.choices.first))
    #expect(app.state.pawns == before + 2 * held)
    app.run?.undoAdded()
    #expect(app.state.pawns == before)
    #expect(app.run?.heldPrepPawn?.count == held && app.run?.pot == held)
  }
}

/// Done with nothing added drains the pot.
@MainActor @Test func doneWithNothingAddedLosesThePrepPawn() async throws {
  try await headless { app in
    try await ruyLopezWithGrowthDue(app)
    let before = app.state.pawns
    try await playPrep(app)
    #expect(app.run?.heldPrepPawn != nil)
    let held = try #require(app.run?.pot)
    await app.doneAdding()
    #expect(app.run?.heldPrepPawn == nil)
    #expect(app.run?.pot == 0 && app.run?.potDrain?.count == held)
    #expect(app.state.pawns == before)
    #expect(app.run?.session.state.extras.pawns == 0, "the run's score leaves it out")
  }
}

/// A run ended while the prep pawns wait on growth: the pot drains, and the end screen doesn't count it.
@MainActor @Test func endingWithThePotHeldCountsNoneOfIt() async throws {
  try await headless { app in
    try await ruyLopezWithGrowthDue(app)
    try await playPrep(app)
    #expect(app.run?.heldPrepPawn != nil)
    await app.endRound()
    let finish = try #require(app.run?.finish)
    #expect(finish.ended.extras.pawns == app.run?.session.state.extras.pawns)
  }
}

/// A Drill run is named by the opening it tests, not the position it starts in.
@MainActor @Test func aDrillRunIsNamedByTheOpeningItTests() async throws {
  try await headless { app in
    onboard(app, recommended: false)
    app.store.update { state in
      let id = state.ensurePlaybook(.w)
      state.addLine(id, ["e4", "e5", "Nf3", "Nc6", "Bb5"], .fixed(.book))
    }
    try app.select(side: .w, start: .drill)
    await app.openPlay()
    let run = try #require(app.run)
    #expect(run.run.played == ["e4", "e5"], "it starts at 2.Nf3, your first move past move one")
    #expect(run.headerName == "Ruy Lopez")
  }
}

/// A run is named by its opening's family, or by the book's name with the family over it when Settings asks.
@MainActor @Test func aRunIsNamedByFamilyUnlessBookNamesAreOn() async throws {
  try await headless { app in
    onboard(app, recommended: false)
    app.store.update { state in
      let id = state.ensurePlaybook(.w)
      state.addLine(id, ["e4", "c5", "Nf3", "d6", "d4", "cxd4", "Nxd4", "Nf6", "Nc3", "a6", "Be3"], .fixed(.book))
    }
    try app.select(side: .w, start: .drill)
    await app.openPlay()
    let run = try #require(app.run)
    #expect(run.headerName == "Sicilian Defense")
    #expect(run.headerFamily == nil, "the family is the name, so nothing over it")
    app.settings { $0.openingNames = .book }
    #expect(run.headerName != "Sicilian Defense", "the book names the variation")
    #expect(run.headerFamily == "Sicilian Defense")
  }
}

/// Past the prep the header's bar counts toward the next distance marker; it waits for your first
/// move there, so the prep's pot pays out under its own bar.
@MainActor @Test func theDistanceBarTakesOverPastThePrep() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    #expect(app.run?.marker == nil, "in the prep, the prep's bar shows")
    try await playPrep(app)
    #expect(app.run?.marker == nil, "until the first move past it")
    let run = try #require(app.run)
    #expect(run.live && run.myTurn)
    try await app.move(try #require(quietMove(run.run.fen)))
    let marker = try #require(app.run?.marker)
    #expect(marker == (1, 20))
    #expect(!app.store.state.settings.seen(.distancePawns))
    while let run = app.run, run.live, run.marker?.moves != 0 {
      run.dismissTip()
      try await app.move(try #require(quietMove(run.run.fen)))
    }
    #expect(app.run?.marker?.moves == 0, "five moves past the prep, still playing")
    #expect(app.run?.tip == .distancePawns, "the first distance pawns explain the bar")
  }
}

/// A run with a miss still records the line it went through, so its positions count as just seen.
@MainActor @Test func aRunWithAMissMarksItsLineSeen() async throws {
  try await headless { app in
    try await drillAsWhite(app)
    let run = try #require(app.run)
    let wrong = try #require(legalMoves(run.run.fen).first { !run.prepNow.contains($0.san) })
    try await app.move(wrong.san)
    await app.endRound()
    let played = try #require(app.run?.run.played)
    let round = try #require(app.state.score.rounds.last)
    #expect(round.line == played)
    let fen = try #require(walkSan(played).fens.last)
    #expect(app.state.score.seen[positionKey(fen)] == app.state.score.lineRounds)
  }
}
