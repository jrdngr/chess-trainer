import ChessCore
import Foundation
import Model
import Testing

private var ctx: RunContext { RunContext(index: bookIndex, prefs: autoRun(DEFAULT_PLAY), play: true) }

/// A Play session on a White Ruy Lopez, its prep run out at move 3...a6.
private func pastPrep() throws -> RunSession {
  let tree = openingTree(bookIndex)
  var s = beginSession(try #require(startRun(StartOptions(steer: .lines, tree: tree, reps: [rep(.w, ["e4 e5 Nf3 Nc6 Bb5"])], node: tree.root, color: .w))))
  let played = line("e4 e5 Nf3 Nc6 Bb5 a6")
  s.state.run.played = played
  s.state.run.fen = walkSan(played).fens[played.count]
  s.state.run.target = []
  return prepRanOut(s, bookIndex).session
}

private func judged(_ san: String, lost: Double = 0, before: Double = 0, after: Double = 0) -> Judgement {
  Judgement(san: san, ok: true, lost: lost, best: san, before: before, after: after, moment: false, found: false, reply: nil)
}

private let SMOTHERED = "6rk/5Npp/8/8/8/8/8/6K1 b - - 0 1"
private let BACK_RANK = "R5k1/5ppp/8/8/8/8/8/6K1 b - - 0 1"

private func game(_ id: String, _ how: Ending = .ended, fen: String = START_FEN, prep: PrepStatus? = .complete, punished: Int = 0,
                  moments: Int = 0, offPrep: Int = 0, low: Double? = nil, held: Bool = false, opponent: Int = 1200) -> MilestoneGame {
  MilestoneGame(id: id, how: how, fen: fen, color: .w, prep: prep, punished: punished, moments: moments, offPrep: offPrep, low: low,
                heldDraw: held, opponent: opponent)
}

private func earnedIds(_ state: AppState) -> Set<String> { Set(milestones(state, openingTree(bookIndex)).filter(earned).map(\.id)) }

@Suite("docs/rules/milestones.md") struct MilestonesRules {
  /// Rule 1.
  @Test func theList() {
    let ids = milestones(AppState(), nil).map(\.id)
    let all = openingList(.w).count + openingList(.b).count
    #expect(ids == [
      "punishment", "first-mate", "consistency", "extended-punishment", "momentous", "escape-artist", "comeback", "smothered",
      "bot-basher", "brilliant-bot-basher", "deep-run", "deeper-run", "marathon",
      "streak-7", "streak-30", "streak-60", "streak-90", "streak-100", "streak-180", "streak-365",
      "games-100", "games-1000", "games-10000", "all-green", "collector-5", "collector-10", "collector-all",
      "green-light", "perfect-form", "level-up", "growing-50", "growing-100", "growing-250", "deep-book",
    ])
    #expect(milestones(AppState(), nil).first { $0.id == "collector-all" }?.target == Double(all))
    #expect(milestones(AppState(), nil).first { $0.id == "games-1000" }?.detail == "1,000 games")
  }

  /// Rule 2.
  @Test func earnedStaysEarned() {
    var state = AppState()
    let id = "some-opening"
    state.form.openings[id] = Array(repeating: 1, count: 10)
    let kept = state.keepMilestones(nil).map(\.id)
    #expect(kept == ["green-light", "perfect-form"])
    state.form.openings[id] = Array(repeating: 0, count: 10)
    #expect(earnedIds(state).isSuperset(of: ["green-light", "perfect-form"]))
    #expect(state.keepMilestones(nil).isEmpty, "kept once")
  }

  /// Rule 3.
  @Test func aGameCountsOnce() {
    var record = MilestoneRecord()
    record.count(game("a", .won))
    record.count(game("a", .won))
    #expect(record.mates == 1)
    record.count(game("b", .won))
    #expect(record.mates == 2)
  }

  /// Rule 4: blunders punished and moments found, as the run counts them.
  @Test func punishmentsAndMoments() throws {
    var past = try pastPrep()
    past.lastScored = 30
    let took = judgedMove(past, ctx, judged("Bxc6", lost: 50, before: 230, after: 220), 1, 0)
    #expect(took.session.punished == 1)
    #expect(judgedMove(past, ctx, judged("Bxc6", lost: 0, before: 30, after: 30), 1, 0).session.punished == 0)

    var state = AppState()
    state.countMilestones(game("a", punished: 1, moments: 25), nil)
    #expect(earnedIds(state).isSuperset(of: ["punishment", "momentous"]))
    #expect(!earnedIds(state).contains("extended-punishment"))
    state.countMilestones(game("b", punished: 49), nil)
    #expect(earnedIds(state).contains("extended-punishment"))
  }

  /// Rule 5.
  @Test func mates() {
    #expect(isSmotheredMate(SMOTHERED))
    #expect(!isSmotheredMate(BACK_RANK))
    #expect(!isSmotheredMate(START_FEN))
    var state = AppState()
    state.countMilestones(game("a", .won, fen: BACK_RANK, low: -299, opponent: 1550), nil)
    #expect(earnedIds(state).intersection(["first-mate", "comeback", "smothered", "bot-basher"]) == ["first-mate"])
    state.countMilestones(game("b", .won, fen: SMOTHERED, low: -300, opponent: 1600), nil)
    #expect(earnedIds(state).isSuperset(of: ["comeback", "smothered", "bot-basher"]))
    #expect(!earnedIds(state).contains("brilliant-bot-basher"))
    state.countMilestones(game("c", .lost, low: -900, opponent: 2000), nil)
    #expect(!earnedIds(state).contains("brilliant-bot-basher"), "only a mate you give")
    state.countMilestones(game("d", .draw, held: true), nil)
    #expect(earnedIds(state).contains("escape-artist"))
  }

  /// Rule 6: a prep completed counts, one missed starts again, one ended early or that asked nothing leaves it.
  @Test func consistency() throws {
    let nothingAsked = try pastPrep()
    #expect(nothingAsked.prepStatus == .complete && milestonePrep(nothingAsked) == nil)
    var asked = nothingAsked
    asked.answers = [MoveResult(mode: .run, line: [], color: .w, correct: true, rated: true, at: 0)]
    #expect(milestonePrep(asked) == .complete)
    var record = MilestoneRecord()
    for i in 0..<9 { record.count(game("a\(i)")) }
    record.count(game("on", prep: .on))
    record.count(game("mid", prep: nil))
    #expect(record.cleanPrep == 9)
    record.count(game("miss", prep: .off))
    #expect(record.cleanPrep == 0 && record.cleanPrepBest == 9)
    for i in 0..<10 { record.count(game("b\(i)")) }
    #expect(record.cleanPrepBest == 10)
  }

  /// Rule 7: moves past prep, with no cap and on under endgame rules; a piece sent back doesn't count.
  @Test func movesPastPrep() throws {
    var s = try pastPrep()
    for (mine, theirs) in [("Ba4", "Nf6"), ("Bb3", "Be7"), ("Ba4", "b5")] {
      s = engineMove(judgedMove(s, ctx, judged(mine), 1, 0).session, theirs).session
    }
    #expect(s.offPrep == 2, "Ba4 straight back from b3 doesn't count")
    s.pastPrep = 50
    s.state.extras.endgame = true
    #expect(judgedMove(s, ctx, judged("d3"), 1, 0).session.offPrep == 3)

    var state = AppState()
    state.countMilestones(game("a", offPrep: 50), nil)
    state.countMilestones(game("b", offPrep: 10), nil)
    #expect(state.milestoneRecord.offPrepBest == 50)
    #expect(earnedIds(state).isSuperset(of: ["deep-run", "deeper-run"]) && !earnedIds(state).contains("marathon"))
  }

  /// Rule 5 and the run: your worst score all game, from your side.
  @Test func theRunKeepsItsLow() throws {
    let s = try pastPrep()
    let step = judgedMove(s, ctx, judged("Ba4", before: -320, after: -310), 1, 0)
    #expect(step.session.low == -320)
  }

  /// Rule 8.
  @Test func streakAndGames() {
    var state = AppState()
    state.score.global.byMode[.run]?.rounds = 100
    #expect(earnedIds(state).contains("games-100") && !earnedIds(state).contains("games-1000"))
    #expect(milestones(state, nil).first { $0.id == "games-10000" }?.label == "10k games")
  }

  /// Rule 9.
  @Test func playbookMilestones() {
    var state = AppState()
    let white = state.ensurePlaybook(.w)
    state.addLine(white, line("e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7 Re1 b5 Bb3 d6 c3 O-O h3 Nb8 d4 Nbd7 c4 c6 cxb5 axb5 Nc3 Bb7 Bg5 b4 Nb1 h6"), .fixed(.book))
    #expect(playbookMoves(state.playbookList) == 15, "your own moves")
    #expect(deepestLine(state.playbookList) == 15)
    #expect(earnedIds(state).contains("deep-book"))
    #expect(!earnedIds(state).contains("growing-50"))
    #expect(!earnedIds(state).contains("level-up"))
    state.levelsOpened = [2]
    #expect(earnedIds(state).contains("level-up"))
  }

  /// Rule 10.
  @Test func olderSavesCountTheirMates() throws {
    var state = AppState()
    state.games = [
      GameRecord(id: "1", mode: .play, at: 0, color: .w, picked: DEFAULT_SELECTION, opening: "", moves: line("e4 e5 Qh5 Nc6 Bc4 Nf6 Qxf7#"),
                 result: "1-0", termination: "checkmate"),
      GameRecord(id: "2", mode: .play, at: 0, color: .b, picked: DEFAULT_SELECTION, opening: "", moves: line("f3 e5 g4 Qh4#"),
                 result: "1-0", termination: "checkmate"),
    ]
    let data = try JSONEncoder().encode(state)
    var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    json["milestones"] = nil
    let old = try JSONDecoder().decode(AppState.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.milestoneRecord.mates == 1, "the game Black lost isn't yours")
  }

  /// Rule 11.
  @Test func gameCenterHearsWhatMovedOn() {
    var state = AppState()
    state.milestoneRecord.punished = 1
    state.milestoneRecord.moments = 10
    state.milestoneRecord.offPrepBest = 29
    var ledger = AchievementLedger()
    let first = ledger.news(milestones(state, nil))
    #expect(first.first { $0.id == "punishment" }?.percent == 100)
    #expect(first.first { $0.id == "momentous" }?.percent == 40)
    #expect(first.first { $0.id == "deep_run" }?.percent == 96, "underscores for hyphens")
    #expect(first.first { $0.id == "marathon" }?.percent == 29)
    #expect(!first.contains { $0.id == "first_mate" }, "nothing at 0")

    state.milestoneRecord.moments = 11
    #expect(ledger.news(milestones(state, nil)) == [AchievementReport(id: "momentous", percent: 44)], "only what moved on")
    state.milestoneRecord.moments = 5
    #expect(ledger.news(milestones(state, nil)).isEmpty, "nothing goes back")

    state.milestoneRecord.offPrepBest = 1
    state.milestoneRecord.earned = ["deep-run"]
    #expect(achievementPercent(milestones(state, nil).first { $0.id == "deep-run" }!) == 100, "a kept milestone is 100")
    var nearly = milestones(AppState(), nil).first { $0.id == "momentous" }!
    nearly.value = 24.9
    #expect(achievementPercent(nearly) == 99, "never 100 before it's earned")
  }

  /// Rule 12.
  @Test func groups() {
    var byGroup: [String: [String]] = [:]
    for m in milestones(AppState(), nil) { byGroup[milestoneGroup(m.id), default: []].append(m.id) }
    #expect(byGroup == [
      "tactics": ["punishment", "extended-punishment", "momentous"],
      "checkmates": ["first-mate", "smothered"],
      "fightbacks": ["escape-artist", "comeback"],
      "bot-basher": ["bot-basher", "brilliant-bot-basher"],
      "runs": ["deep-run", "deeper-run", "marathon"],
      "streak": ["streak-7", "streak-30", "streak-60", "streak-90", "streak-100", "streak-180", "streak-365"],
      "games": ["games-100", "games-1000", "games-10000"],
      "collector": ["collector-5", "collector-10", "collector-all"],
      "form": ["consistency", "all-green", "green-light", "perfect-form"],
      "playbook": ["level-up", "growing-50", "growing-100", "growing-250", "deep-book"],
    ])
  }
}
