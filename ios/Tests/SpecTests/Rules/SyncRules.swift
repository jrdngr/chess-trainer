import ChessCore
import Foundation
@testable import Model
import Testing

/// Device `name`'s change from `before` to `after`, as its event number `seq` at `at`.
private func event(_ name: String, _ seq: Int, at: Double, start: String = "s", _ before: AppState, _ after: AppState) throws -> SyncEvent {
  let appends = after.tailAppends.since(before.tailAppends.count)
  let ops = syncDiff(try SyncValue.of(before), try SyncValue.of(after), SAVE_SCHEMA, appends: appends)
  let spends = syncSpends(ops)
  return SyncEvent(device: name, deviceName: "iPhone", seq: seq, at: at, start: start, ops: ops, spend: spends.isEmpty ? nil : spends)
}

private func start(_ state: AppState, id: String = "s", device: String = "a", at: Double = 0, chosen: Bool = false) throws -> SyncStart {
  SyncStart(id: id, device: device, deviceName: "iPhone", at: at, chosen: chosen, fresh: !hasProgress(state), state: try SyncValue.of(state))
}

private func replayed(_ start: SyncStart, _ events: [SyncEvent]) throws -> (AppState, [SyncSkip]) {
  let out = syncReplay(start, events)
  return (try out.state.decoded(AppState.self), out.skipped)
}

@Suite("docs/rules/sync.md") struct SyncRules {
  /// Rule 1: a save's change, replayed on the save before it, gives the save after it.
  @Test func aChangeReplaysToTheSameSave() throws {
    var before = AppState()
    before.recommend(openingTree(bookIndex))
    before.pawns = 600
    var after = before
    after.earn(40)
    after.buy("sidePicker")
    after.settings.showCoordinates = false
    after.recordGame(GameRecord(id: "g1", mode: .play, at: 5, color: .w, picked: DEFAULT_SELECTION, opening: "x", moves: ["e4"], opened: 1, result: "1-0", termination: "mate"))
    let (state, skipped) = try replayed(try start(before), [try event("a", 1, at: 1, before, after)])
    #expect(skipped.isEmpty)
    #expect(state == after)
  }

  /// Rule 2: pawns earned on two devices add up, and so do games played.
  @Test func countsAddUp() throws {
    var base = AppState()
    base.pawns = 100
    base.playGamesPlayed = 3
    var phone = base, pad = base
    phone.earn(20)
    phone.playGamesPlayed += 1
    pad.earn(30)
    pad.playGamesPlayed += 2
    let (state, _) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    #expect(state.pawns == 150)
    #expect(state.playGamesPlayed == 6)
  }

  /// Rule 3: what each device adds to a set or a log stays: unlocks, tips seen and games played merge.
  @Test func setsAndLogsMerge() throws {
    let base = AppState()
    var phone = base, pad = base
    phone.unlocked.insert("lensPawns")
    phone.settings.seenTips.insert(.tidy)
    phone.recordGame(GameRecord(id: "p", mode: .play, at: 10, color: .w, picked: DEFAULT_SELECTION, opening: "x", moves: ["e4"], opened: 0, result: "*", termination: ""))
    pad.unlocked.insert("lensPlan")
    pad.recordGame(GameRecord(id: "q", mode: .play, at: 20, color: .b, picked: DEFAULT_SELECTION, opening: "y", moves: ["d4"], opened: 0, result: "*", termination: ""))
    let (state, _) = try replayed(try start(base), [try event("a", 1, at: 30, base, phone), try event("b", 1, at: 31, base, pad)])
    #expect(state.unlocked == ["lensPawns", "lensPlan"])
    #expect(state.settings.seenTips.contains(.tidy))
    #expect(state.games.map(\.id) == ["q", "p"])
  }

  /// Rule 3: an answer or a run that leaves a full list of the last few looking as it was still
  /// goes on its end: the merged list ends with each device's, in time order.
  @Test func aFullListKeepsEveryDevicesLast() throws {
    let tree = openingTree(bookIndex)
    let line = ["e4", "e5"]
    let opening = try #require(creditedNodes(tree, line).last)
    var base = AppState()
    base.form.openings[opening] = Array(repeating: 1, count: FORM_ANSWERS)
    base.runRecord.global.recent = Array(repeating: 5, count: RECENT_RUNS)
    var phone = base, pad = base
    pad.recordMove(tree, MoveResult(mode: .run, line: line, color: .w, correct: false, rated: true, at: 1))
    pad.recordRunEnd(tree, [], 3)
    phone.recordMove(tree, MoveResult(mode: .run, line: line, color: .w, correct: true, rated: true, at: 2, seconds: 1))
    phone.recordRunEnd(tree, [], 5)
    let (state, _) = try replayed(try start(base), [try event("b", 1, at: 1, base, pad), try event("a", 1, at: 2, base, phone)])
    #expect(state.form.openings[opening]?.suffix(2) == [0, 1])
    #expect(state.runRecord.global.recent.suffix(2) == [3, 5])
  }

  /// Rule 3: lines added to the same Playbook on two devices are both kept.
  @Test func playbookLinesMerge() throws {
    var base = AppState()
    let id = base.ensurePlaybook(.w)
    var phone = base, pad = base
    phone.addLine(id, ["e4", "e5", "Nf3"], .fixed(.manual))
    pad.addLine(id, ["d4", "d5", "c4"], .fixed(.manual))
    let (state, _) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    let sans = Set(state.playbooks[id]?.nodes.values.map(\.san) ?? [])
    #expect(sans.isSuperset(of: ["e4", "e5", "Nf3", "d4", "d5", "c4"]))
    #expect(state.playbooks[id]?.rootChildren.count == 2)
  }

  /// Rule 3: a side's Playbook started on two devices while apart is one Playbook, with the
  /// move both played once and each device's reply under it.
  @Test func aPlaybookStartedTwiceIsOne() throws {
    let base = AppState()
    var phone = base, pad = base
    let phoneId = phone.ensurePlaybook(.w)
    phone.addLine(phoneId, ["e4", "e5"], .fixed(.manual))
    let padId = pad.ensurePlaybook(.w)
    pad.addLine(padId, ["e4", "c5"], .fixed(.manual))
    let (state, _) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    #expect(state.playbookList.count == 1)
    let rep = try #require(state.playbookList.first)
    let first = rep.rootChildren.compactMap { rep.nodes[$0] }
    #expect(first.map(\.san) == ["e4"])
    #expect(childrenOf(rep, first[0].id).map(\.san) == ["e5", "c5"])
    #expect(rep.nodes.count == 3)
  }

  /// Rule 3: a move added on two devices while apart shows once, and a reply the second
  /// device adds under its copy afterwards lands under the one kept.
  @Test func theSameMoveIsKeptOnce() throws {
    var base = AppState()
    let id = base.ensurePlaybook(.w)
    base.addLine(id, ["d4"], .fixed(.manual))
    var phone = base, pad = base
    phone.addLine(id, ["e4", "e5"], .fixed(.manual))
    var padLater = pad
    padLater.addLine(id, ["e4", "c5"], .fixed(.manual))
    var padLast = padLater
    padLast.addLine(id, ["e4", "c5", "Nf3"], .fixed(.manual))
    let events = [
      try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, pad, padLater), try event("b", 2, at: 3, padLater, padLast),
    ]
    let (state, _) = try replayed(try start(base), events)
    let rep = try #require(state.playbooks[id])
    #expect(rep.rootChildren.compactMap { rep.nodes[$0]?.san } == ["d4", "e4"])
    let e4 = try #require(childrenOf(rep, nil).first { $0.san == "e4" })
    #expect(childrenOf(rep, e4.id).map(\.san) == ["e5", "c5"])
    let c5 = try #require(childrenOf(rep, e4.id).first { $0.san == "c5" })
    #expect(childrenOf(rep, c5.id).map(\.san) == ["Nf3"])
    #expect(rep.nodes.count == 5)
    #expect(rep.nodes.values.allSatisfy { node in node.parentId.map { rep.nodes[$0] != nil } ?? true })
  }

  /// Rule 4: a setting changed on two devices takes the later change.
  @Test func laterSettingWins() throws {
    let base = AppState()
    var phone = base, pad = base
    phone.settings.lichessUsername = "phone"
    pad.settings.lichessUsername = "pad"
    let (state, _) = try replayed(try start(base), [try event("b", 1, at: 2, base, pad), try event("a", 1, at: 1, base, phone)])
    #expect(state.settings.lichessUsername == "pad")
  }

  /// Rule 5: when two devices spend the same pawns, the earlier purchase stands and the later
  /// one is undone whole: its unlock goes and its pawns come back.
  @Test func earliestSpendWins() throws {
    let plan = try #require(shopItem("lensPlan")).price
    var base = AppState()
    base.pawns = plan + 100
    var phone = base, pad = base
    phone.buy("lensPlan")
    pad.buy("lensPawns")
    pad.buy("sidePicker")
    let first = try event("a", 1, at: 1, base, phone)
    let later = try event("b", 1, at: 2, base, pad)
    #expect(later.spend?.map(\.item) == ["lensPawns", "sidePicker"])
    let (state, skipped) = try replayed(try start(base), [later, first])
    #expect(state.pawns == 100)
    #expect(state.unlocked == ["lensPlan"])
    #expect(skipped.map(\.event.id) == [later.id])
    #expect(skipped.first?.first?.id == first.id)
  }

  /// Rule 5: a purchase the pawns cover stands, wherever it was made.
  @Test func coveredSpendsBothStand() throws {
    let prices = try ["lensPawns", "lensPlan"].map { try #require(shopItem($0)).price }
    var base = AppState()
    base.pawns = prices.reduce(0, +) + 400
    var phone = base, pad = base
    phone.buy("lensPawns")
    pad.buy("lensPlan")
    let (state, skipped) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    #expect(skipped.isEmpty)
    #expect(state.pawns == 400)
    #expect(state.unlocked == ["lensPawns", "lensPlan"])
  }

  /// Rule 5: something bought on two devices before they synced is paid for once: the later
  /// purchase is undone and its pawns come back.
  @Test func theSameItemIsBoughtOnce() throws {
    let plan = try #require(shopItem("lensPlan")).price
    var base = AppState()
    base.pawns = plan * 3
    var phone = base, pad = base
    phone.buy("lensPlan")
    pad.buy("lensPlan")
    let later = try event("b", 1, at: 2, base, pad)
    let (state, skipped) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), later])
    #expect(state.pawns == plan * 2)
    #expect(state.unlocked == ["lensPlan"])
    #expect(skipped.map(\.event.id) == [later.id])
  }

  /// Rule 5: two openings bought on one side on two devices before they synced both paid the
  /// first step of the ladder: the later one is undone, so the next costs the second step.
  @Test func openingsPayTheLadder() throws {
    let tree = openingTree(bookIndex)
    let white = OPENING_LIST.filter { $0.color == .w }
    let (first, second) = (white[0], white[1])
    var base = AppState()
    base.pawns = 5_000
    var phone = base, pad = base
    let phoneBought = phone.buyFamily(first.id, tree)
    let padBought = pad.buyFamily(second.id, tree)
    #expect(phoneBought && padBought)
    let later = try event("b", 1, at: 2, base, pad)
    let (state, skipped) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), later])
    #expect(skipped.map(\.event.id) == [later.id])
    #expect(state.pawns == 5_000 - FAMILY_FIRST_PRICE)
    #expect(state.ownsFamily(first.id))
    #expect(!state.ownsFamily(second.id))
    #expect(state.families.price(.w) == FAMILY_FIRST_PRICE * 2)
  }

  /// Rule 5: an opening bought on two devices before they synced is paid for once, even when
  /// the later purchase paid the next step of the ladder.
  @Test func theSameOpeningIsBoughtOnce() throws {
    let tree = openingTree(bookIndex)
    let white = OPENING_LIST.filter { $0.color == .w }
    let (first, second) = (white[0], white[1])
    var base = AppState()
    base.pawns = 5_000
    var phone = base, pad = base
    let phoneBought = phone.buyFamily(first.id, tree)
    let padBought = pad.buyFamily(second.id, tree)
    let padSecond = pad
    let padBoughtAgain = pad.buyFamily(first.id, tree)
    #expect(phoneBought && padBought && padBoughtAgain)
    let events = [
      try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, padSecond), try event("b", 2, at: 3, padSecond, pad),
    ]
    let (state, skipped) = try replayed(try start(base), events)
    #expect(skipped.map(\.event.id) == ["b-1", "b-2"])
    #expect(state.pawns == 5_000 - FAMILY_FIRST_PRICE)
    #expect(state.families.bought["w"] == 1)
  }

  /// Rule 6: every device follows one start: the latest one a player chose, else the earliest
  /// with progress, else the earliest.
  @Test func oneStartWins() throws {
    var played = AppState()
    played.pawns = 50
    let freshEarly = try start(AppState(), id: "f", device: "a", at: 1)
    let playedLate = try start(played, id: "p", device: "b", at: 2)
    let playedLater = try start(played, id: "q", device: "c", at: 3)
    #expect(winningStart([freshEarly, playedLater, playedLate])?.id == "p")
    #expect(winningStart([freshEarly])?.id == "f")
    let chosen = try start(AppState(), id: "c", device: "a", at: 4, chosen: true)
    let chosenEarlier = try start(played, id: "d", device: "b", at: 0, chosen: true)
    #expect(winningStart([playedLate, chosen, chosenEarlier])?.id == "c")
  }

  /// Rule 6: only events made on the winning start count; a fresh start's are left out too.
  @Test func onlyTheWinnersEventsCount() throws {
    var played = AppState()
    played.pawns = 500
    let winner = try start(played, id: "w", device: "a", at: 1)
    var earned = AppState()
    earned.earn(20)
    var more = played
    more.earn(70)
    let events = [try event("b", 1, at: 5, start: "f", AppState(), earned), try event("a", 1, at: 6, start: "w", played, more)]
    let (state, _) = try replayed(winner, events)
    #expect(state.pawns == more.pawns)
  }

  /// Rules 3 and 4: styles and opponents bought on two devices are both kept; the style and
  /// personality picked take the later pick.
  @Test func stylesAndOpponentsMerge() throws {
    let style = try #require(STYLE_ITEMS.first { $0.price > 0 })
    let opponent = try #require(shopItem("personalityAggressive"))
    var base = AppState()
    base.pawns = style.price + opponent.price
    var phone = base, pad = base
    phone.buyStyle(style.id)
    pad.buy(opponent.id)
    pad.settings.personality = .aggressive
    let (state, skipped) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    #expect(skipped.isEmpty)
    #expect(state.pawns == 0)
    #expect(state.unlocked == [style.id, opponent.id])
    #expect(state.settings.styles[style.kind.rawValue] == style.id)
    #expect(state.settings.personality == .aggressive)
  }

  /// Rule 5: a style bought with pawns another device spent first is undone with its pick.
  @Test func anOverdrawnStyleIsUndone() throws {
    let style = try #require(STYLE_ITEMS.first { $0.price > 0 })
    let opponent = try #require(shopItem("personalityAggressive"))
    var base = AppState()
    base.pawns = opponent.price
    var phone = base, pad = base
    phone.buy(opponent.id)
    pad.buyStyle(style.id)
    var (state, skipped) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    state.holdToUnlocks()
    #expect(skipped.first?.event.spend?.map(\.item) == [style.id])
    #expect(!state.unlocked.contains(style.id))
    #expect(state.styleChoice(style.kind) != style.id)
  }

  /// Rules 2 and 3: milestone counts add up, bests keep the higher, and milestones earned stay.
  @Test func milestonesMerge() throws {
    var base = AppState()
    base.milestoneRecord.mates = 2
    var phone = base, pad = base
    phone.milestoneRecord.mates += 1
    phone.milestoneRecord.beaten = 1400
    phone.milestoneRecord.earned.insert("a")
    pad.milestoneRecord.mates += 2
    pad.milestoneRecord.beaten = 1200
    pad.milestoneRecord.earned.insert("b")
    let (state, _) = try replayed(try start(base), [try event("a", 1, at: 1, base, phone), try event("b", 1, at: 2, base, pad)])
    #expect(state.milestoneRecord.mates == 5)
    #expect(state.milestoneRecord.beaten == 1400)
    #expect(state.milestoneRecord.earned == ["a", "b"])
  }

  /// Every merge rule names a field the save has: a renamed field can't fall back to "later wins" unnoticed.
  @Test func mergeRulesNameSavedFields() throws {
    let saved = try #require(try SyncValue.of(AppState()).object)
    for (path, _) in SAVE_SCHEMA.rules { #expect(saved[path[0]] != nil, "\(path)") }
  }
}
