import ChessCore
import Foundation
import Model
import Testing

private let ALL = ExtrasPrefs(moments: true, missions: true)

private func move(lost: Double, after: Double = 0, moment: Bool = false, found: Bool = false) -> JudgedMove {
  JudgedMove(lost: lost, after: after, moment: moment, found: found)
}

@Suite("docs/rules/scoring.md") struct ScoringRules {
  /// Rule 1: what a moment is, what finding one pays, and what missing one breaks.
  @Test func moments() {
    #expect(isMoment(.w, 250, 100))
    #expect(!isMoment(.w, 249, 100))
    #expect(!isMoment(.w, 99, -100))
    #expect(isMoment(.b, -250, -100))
    #expect(isMoment(.w, 10_000, 300))
    #expect(!isMoment(.w, 10_000, 10_000))
    #expect(MOMENT_FOUND == 50)
    var extras = NO_EXTRAS
    extras.moments.streak = 2
    let missed = judgedExtras(extras, ALL, .w, move(lost: 300, moment: true, found: false))
    #expect(missed.extras.moments.streak == 0)
    let found = judgedExtras(extras, ALL, .w, move(lost: 0, moment: true, found: true))
    #expect(found.earned.pawns == 6 && found.extras.pawns == 6 && found.extras.moments.streak == 3)
    var unseen = move(lost: 300, moment: true, found: false)
    unseen.announced = false
    let quiet = judgedExtras(extras, ALL, .w, unseen)
    #expect(quiet.extras.moments.streak == 2 && quiet.extras.moments.missed == 0, "a moment never shown costs nothing")
    #expect(quiet.earned.moment?.found == false, "its callout and arrow still come")
  }

  /// Rule 2: a missed moment's callout says what the engine's line had, in the missed-chance tone.
  @Test func aMissedMomentSaysWhatItHad() {
    let missed = judgedExtras(NO_EXTRAS, ALL, .w, move(lost: 300, moment: true, found: false)).earned
    #expect(noteFor(missed, missed: "Free knight missed") == Note(text: "Free knight missed", tone: "missed"))
    let found = judgedExtras(NO_EXTRAS, ALL, .w, move(lost: 0, moment: true, found: true)).earned
    #expect(noteFor(found, missed: "Free knight missed") == nil, "a find says nothing here")
    #expect(missedMomentText("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", best: ["a1a8"]) == "Missed mate in 1")
    #expect(missedMomentText("4k3/8/8/4n3/3Q4/8/8/4K3 w - - 0 1", best: ["d4e5", "e8f7"]) == "Free knight missed")
    // The fork: the check, the king's step, then the rook.
    #expect(missedMomentText("r3k3/8/8/3N4/8/8/8/4K3 w - - 0 1", best: ["d5c7", "e8d7", "c7a8", "d7c7"]) == "Could win a rook")
    // A line that wins nothing back is no free piece: the knight takes a defended pawn and is taken.
    #expect(missedMomentText("4k3/8/3p4/4p3/8/5N2/8/4K3 w - - 0 1", best: ["f3e5", "d6e5"]) == "Missed a strong move")
  }

  /// Rule 3: the first mission is set from the eval where the prep runs out.
  @Test func firstMissionFromTheEval() {
    let pieces = "r3k3/8/8/8/8/8/8/R3K3 w - - 0 1"
    #expect(firstMission(NO_EXTRAS, missions: true, .w, 200, pieces).mission?.kind == .convert)
    #expect(firstMission(NO_EXTRAS, missions: true, .w, 200, "4k3/8/8/8/8/8/8/R3K3 w - - 0 1").mission?.kind == .edge)
    #expect(firstMission(NO_EXTRAS, missions: true, .w, 100).mission?.kind == .edge)
    #expect(firstMission(NO_EXTRAS, missions: true, .b, 100).mission?.kind == .dig)
    #expect(firstMission(NO_EXTRAS, missions: true, .w, 99).mission?.kind == .lead)
    #expect(stepMission(Mission(kind: .edge), .w, 99).result == .failed)
    #expect(stepMission(Mission(kind: .lead, moves: 14), .w, 99).result == .failed)
    #expect(stepMission(Mission(kind: .dig), .w, -50).result == .done)
    #expect(stepMission(Mission(kind: .convert, pieces: PieceCount(mine: 1, theirs: 1)), .w, 99, pieces).result == .failed)
  }

  /// Rule 4: three judged moves after a mission settles, the next is set. A mission done pays 2 pawns.
  @Test func missionsFollowEachOther() {
    var extras = NO_EXTRAS
    extras.mission = Mission(kind: .edge)
    extras = judgedExtras(extras, ALL, .w, move(lost: 0, after: 0)).extras
    #expect(extras.mission == nil && extras.missions.failed == 1)
    extras = judgedExtras(extras, ALL, .w, move(lost: 0, after: -200)).extras
    extras = judgedExtras(extras, ALL, .w, move(lost: 0, after: -200)).extras
    #expect(extras.mission == nil)
    extras = judgedExtras(extras, ALL, .w, move(lost: 0, after: -200)).extras
    #expect(extras.mission?.kind == .dig)
    #expect(extras.pawns == 0)
    var edge = NO_EXTRAS
    edge.mission = Mission(kind: .edge, held: EDGE_MOVES - 1)
    let done = judgedExtras(edge, ALL, .w, move(lost: 0, after: 150))
    #expect(done.earned.pawns == 6 && done.extras.missions.done == 1)
  }
}
