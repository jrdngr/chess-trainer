import ChessCore
import Foundation
import Model
import Testing

/// Rounds of one entry, from a fixed seed. The tables are not in this target: no result is known.
private func starts(_ id: String, _ count: Int = 40) -> [String] {
  let entry = ENDGAME_LIBRARY.first { $0.id == id }!
  let rand = mulberry32(11)
  return (0..<count).map { _ in endgameStart(entry, rand) { _, _ in nil } }
}

private func coordsOf(_ square: String) -> (Int, Int) {
  let u = Array(square.utf8)
  return (Int(u[0]) - 97, Int(u[1]) - 49)
}

@Suite("docs/rules/endgames.md") struct EndgamesRules {
  /// Rule 2.
  @Test func libraryEntriesAreSetUpFreshEachRound() {
    for entry in ENDGAME_LIBRARY {
      #expect(ENDGAME_FAMILIES.contains { $0.id == entry.family }, "\(entry.id)")
      #expect(entry.intro != nil, "\(entry.id)")
      #expect(entry.fen == nil && entry.setup != nil, "\(entry.id)")
    }
  }

  /// Rule 2.
  @Test func rookEndingsVaryAndStayTheKnownEnding() {
    for (id, name, result) in [("rook-lucena", "Lucena", EndResult.win), ("rook-philidor", "Philidor", .draw)] {
      let fens = starts(id)
      for fen in fens {
        #expect(isEndgame(fen), "\(fen)")
        #expect(!positionStatus(fen).gameOver, "\(fen)")
        let known = knownEnding(fen)
        #expect(known?.name == name, "\(fen)")
        #expect(known?.result(for: fenTurn(fen)) == result, "\(fen)")
      }
      #expect(Set(fens.map(positionKey)).count >= 20, "\(id)")
      #expect(Set(fens.map(fenTurn)).count == 2, "\(id)")
    }
  }

  /// Rule 2.
  @Test func basicMatesComeInBothColors() {
    let fens = starts("mate-rook")
    #expect(Set(fens.map(fenTurn)).count == 2)
    for fen in fens {
      let you = fenTurn(fen)
      let pieces = piecesFromFen(fen)
      #expect(pieces.filter { $0.color != you }.map(\.type) == [.k], "\(fen)")
      #expect(pieces.filter { $0.color == you }.map(\.type.rawValue).sorted() == ["k", "r"], "\(fen)")
      #expect(!positionStatus(fen).gameOver, "\(fen)")
    }
  }

  /// Rule 2.
  @Test func basicMateSetupsAreLegalAndQuiet() {
    let rand = mulberry32(7)
    for kind in BasicMate.allCases {
      for _ in 0..<40 {
        let fen = basicMateSetup(kind, rand)
        #expect(fenTurn(fen) == .w)
        let pieces = piecesFromFen(fen)
        let white = pieces.filter { $0.color == .w }.map(\.type.rawValue).sorted().joined()
        #expect(pieces.filter { $0.color == .b }.map(\.type) == [.k], "\(fen)")
        #expect(white == (kind == .queen ? "kq" : kind == .rook ? "kr" : "bbk"), "\(fen)")
        #expect(!positionStatus(fen.replacingOccurrences(of: " w ", with: " b ")).check, "\(fen)")
        #expect(!positionStatus(fen).gameOver, "\(fen)")
        // Nothing of yours stands next to their king.
        let them = coordsOf(kingSquare(fen, .b)!)
        for p in pieces where p.color == .w {
          let at = coordsOf(p.square)
          #expect(max(abs(at.0 - them.0), abs(at.1 - them.1)) >= 2, "\(fen)")
        }
      }
    }
  }

  /// Rule 5.
  @Test func successesSpreadOutAndMissesComeBack() {
    var record = EndgameRecord()
    let entry = ENDGAME_LIBRARY[0]
    record.review(entry, success: true)
    #expect(record.cards[entry.id]?.dueRound == 1 + 3)
    #expect(record.due.isEmpty)
    record.review(entry, success: true)
    #expect(record.cards[entry.id]?.interval == 7.5)
    #expect(record.cards[entry.id]?.dueRound == 2 + 8)
    record.review(entry, success: false)
    #expect(record.cards[entry.id]?.dueRound == 3)
    #expect(record.cards[entry.id]?.lapses == 1)
    #expect(record.due.map(\.id) == [entry.id])
  }

  /// Rule 7: a family's form is its last rounds (see the form suite).
  @Test func aFamilyKeepsItsResults() {
    var record = EndgameRecord()
    let entry = ENDGAME_LIBRARY[0]
    record.review(entry, success: true)
    record.review(entry, success: false)
    #expect(record.results[entry.family] == [true, false])
    #expect(record.form(entry.family) == nil)
  }

  /// Rule 6.
  @Test func theNextPositionIsTheFirstDueThenTheFirstNew() {
    var record = EndgameRecord()
    #expect(record.next?.id == ENDGAME_LIBRARY[0].id)
    record.review(ENDGAME_LIBRARY[0], success: true)
    #expect(record.next?.id == ENDGAME_LIBRARY[1].id)
    record.review(ENDGAME_LIBRARY[3], success: false)
    #expect(record.next?.id == ENDGAME_LIBRARY[3].id)
    // Three rounds on, the first success is due again, after the miss due since round 2.
    for entry in ENDGAME_LIBRARY[4...6] { record.review(entry, success: false) }
    #expect(record.due.first?.id == ENDGAME_LIBRARY[3].id)
    #expect(record.due.map(\.id).contains(ENDGAME_LIBRARY[0].id))
  }

  /// Rule 3.
  @Test func savedEndgamesAreKeptOncePerPosition() {
    var record = EndgameRecord()
    let fen = "8/8/4k3/8/4K3/8/4P3/8 w - - 0 40"
    record.save(SavedEndgame(id: "a", fen: fen, goal: .win, name: "Italian Game", at: 1))
    record.save(SavedEndgame(id: "b", fen: fen.replacingOccurrences(of: "0 40", with: "3 52"), goal: .win, name: "Italian Game", at: 2))
    #expect(record.saved.map(\.id) == ["a"])
    #expect(record.entries.last?.family == "games")
    #expect(record.entries.last?.mission == .queenPawn)
    // Their king on a different square each time: a new position each time.
    for i in 0..<(SAVED_ENDGAMES_CAP + 5) {
      let rows = (0..<8).map { r in r == 7 - i / 8 ? (i % 8 == 0 ? "k7" : "\(i % 8)k\(i % 8 == 7 ? "" : "\(7 - i % 8)")") : "8" }
      record.save(SavedEndgame(id: "\(i)", fen: rows.joined(separator: "/") + " w - - 0 1", goal: .hold, name: "", at: 0))
    }
    #expect(record.saved.count == SAVED_ENDGAMES_CAP)
    #expect(record.saved.first?.id == "\(SAVED_ENDGAMES_CAP + 4)")
  }

  /// Rule 3.
  @Test func aSavedEndgameStartsAFreshFiftyMoveCount() {
    // Saved deep into a game's fifty-move count: one quiet move would draw it there.
    let saved = SavedEndgame(id: "s", fen: "8/8/4k3/8/8/8/4K3/7R w - - 99 80", goal: .win, name: "", at: 0)
    let entry = saved.entry
    let move = applyUci(entry.fen!, "h1h2")!
    #expect(endgameOutcome(entry, move.after, you: .w, yourMoves: 1, promoted: false, stillWon: true) == nil)
    // No pawn of yours to queen: the win is to be mated.
    #expect(entry.mission == .mateIn(50))
  }

  /// Rule 4.
  @Test func roundsEndAtTheGoal() {
    let queen = ENDGAME_LIBRARY.first { $0.id == "mate-queen" }!
    // Mate delivered inside the mission's count, and past it.
    let mated = "k7/1Q6/1K6/8/8/8/8/8 b - - 0 1"
    #expect(endgameOutcome(queen, mated, you: .w, yourMoves: 6, promoted: false, stillWon: true) == .success(text: "Checkmate", mission: true))
    #expect(endgameOutcome(queen, mated, you: .w, yourMoves: 12, promoted: false, stillWon: true) == .success(text: "Checkmate", mission: false))
    // Stalemate gives the win away.
    #expect(endgameOutcome(queen, "k7/2Q5/1K6/8/8/8/8/8 b - - 0 1", you: .w, yourMoves: 6, promoted: false, stillWon: false) == .failure(text: "Stalemate"))
    #expect(endgameOutcome(queen, "k7/8/1K6/8/8/8/8/2Q5 b - - 0 1", you: .w, yourMoves: 6, promoted: false, stillWon: true) == nil)

    let hold = ENDGAME_LIBRARY.first { $0.id == "kp-opposition" }!
    #expect(endgameOutcome(hold, "8/8/4k3/8/8/4K3/4P3/8 b - - 0 1", you: .b, yourMoves: 15, promoted: false, stillWon: false) == .success(text: "Draw held", mission: true))
    #expect(endgameOutcome(hold, "8/8/4k3/8/8/4K3/4P3/8 b - - 0 1", you: .b, yourMoves: 14, promoted: false, stillWon: false) == nil)
    // The pawn taken: bare kings, a draw held.
    #expect(endgameOutcome(hold, "8/8/4k3/8/8/4K3/8/8 w - - 0 1", you: .b, yourMoves: 3, promoted: false, stillWon: false) == .success(text: "Draw held", mission: true))

    let pawn = ENDGAME_LIBRARY.first { $0.id == "kp-square" }!
    #expect(endgameOutcome(pawn, "Q7/8/8/8/8/8/5k2/7K b - - 0 1", you: .w, yourMoves: 4, promoted: true, stillWon: true) == .success(text: "Queened", mission: true))
    #expect(endgameOutcome(pawn, "Q7/8/8/8/8/8/5k2/7K b - - 0 1", you: .w, yourMoves: 4, promoted: true, stillWon: false) == nil)
    #expect(endgameOutcome(pawn, "8/8/4k3/8/8/4K3/4P3/8 b - - 0 1", you: .w, yourMoves: 50, promoted: false, stillWon: true) == .failure(text: "Out of moves"),
      "a Win of any mission is out of moves after 50 of yours")
  }

  /// Rule 4: a Hold Draw fails a move only below a draw; a Win fails any result given away.
  @Test func aHoldDrawFailsOnlyBelowADraw() {
    func judged(_ before: Double, _ after: Double, exact: ResultSlip? = nil) -> Judgement {
      let verdict = judgeEndgame(.w, before, after, exact: exact.map { ($0.from, $0.to) })
      return Judgement(san: "Kd2", ok: verdict.ok, lost: verdict.lost, best: "Rd8", before: before, after: after,
        moment: false, found: false, reply: nil, exact: exact)
    }
    let winToDraw = judged(900, 0)
    #expect(endgameRoundSlip(.hold, .w, winToDraw) == nil, "a win handed over by the engine may go back to a draw")
    #expect(endgameRoundSlip(.win, .w, winToDraw) == ResultSlip(from: .win, to: .draw))
    #expect(endgameRoundSlip(.hold, .w, judged(900, -900)) == ResultSlip(from: .win, to: .loss))
    #expect(endgameRoundSlip(.hold, .w, judged(0, -900)) == ResultSlip(from: .draw, to: .loss))
    let exactWinToDraw = judged(900, 0, exact: ResultSlip(from: .win, to: .draw))
    #expect(endgameRoundSlip(.hold, .w, exactWinToDraw) == nil)
    #expect(endgameRoundSlip(.win, .w, exactWinToDraw) == ResultSlip(from: .win, to: .draw))
  }

  /// Rule 8: first clear, first mission and mastery each pay once; mastery takes 3 days in a row.
  @Test func bountiesPayOnce() {
    let queen = ENDGAME_LIBRARY.first { $0.id == "mate-queen" }!
    var record = EndgameRecord()
    let day0 = 1_790_000_000_000.0
    let paid = { (r: inout EndgameRecord, success: Bool, mission: Bool, at: Double) in
      r.bounties(queen, success: success, mission: mission, now: at).map(\.event)
    }
    #expect(paid(&record, true, false, day0) == [.endgameClear])
    #expect(paid(&record, true, false, day0 + 1000).isEmpty, "a second success the same day counts once")
    #expect(paid(&record, true, true, day0 + DAY) == [.endgameMission])
    #expect(paid(&record, false, false, day0 + 2 * DAY).isEmpty, "a failure starts mastery's count again")
    #expect(paid(&record, true, true, day0 + 3 * DAY).isEmpty)
    #expect(paid(&record, true, true, day0 + 4 * DAY).isEmpty)
    #expect(paid(&record, true, true, day0 + 5 * DAY) == [.endgameMastery])
    #expect(record.progress[queen.id]?.mastered == true)
    #expect(paid(&record, true, true, day0 + 6 * DAY).isEmpty, "mastery pays once")

    // From your games: once, on the first conversion.
    let saved = SavedEndgame(id: "s", fen: "8/8/4k3/8/8/8/4K3/7R w - - 0 1", goal: .win, name: "", at: 0).entry
    #expect(record.bounties(saved, success: false, mission: false, now: day0).isEmpty)
    #expect(record.bounties(saved, success: true, mission: true, now: day0).map(\.count) == [100])
    #expect(record.bounties(saved, success: true, mission: true, now: day0 + DAY).isEmpty)
  }

  /// Rule 9: tune-ups at 14 days, doubling to 90; a failure comes back in 3 days and keeps mastery.
  @Test func tuneUpsKeepMastery() {
    let queen = ENDGAME_LIBRARY.first { $0.id == "mate-queen" }!
    var record = EndgameRecord()
    var mastered = EndgameProgress()
    mastered.cleared = true
    mastered.missionMet = true
    mastered.mastered = true
    mastered.tuneDays = 14
    let t0 = 1_790_000_000_000.0
    mastered.tuneAt = t0 + 14 * DAY
    record.progress[queen.id] = mastered
    #expect(record.tuneUpsDue(now: t0 + 13 * DAY).isEmpty)
    #expect(record.practice(now: t0 + 14 * DAY).first?.id == queen.id, "Practice plays the tune-up first")
    #expect(record.bounties(queen, success: false, mission: false, now: t0 + 14 * DAY).isEmpty)
    #expect(record.progress[queen.id]?.mastered == true)
    #expect(record.progress[queen.id]?.tuneAt == t0 + 17 * DAY)
    #expect(record.bounties(queen, success: true, mission: true, now: t0 + 17 * DAY).map(\.event) == [.endgameTuneUp])
    #expect(record.progress[queen.id]?.tuneAt == t0 + 45 * DAY)
    var at = t0 + 45 * DAY
    for _ in 0..<3 {
      _ = record.bounties(queen, success: true, mission: true, now: at)
      at = record.progress[queen.id]!.tuneAt!
    }
    #expect(record.progress[queen.id]?.tuneDays == 90)
    // Between tune-ups a round pays nothing.
    #expect(record.bounties(queen, success: true, mission: true, now: at - DAY).isEmpty)
  }
}
