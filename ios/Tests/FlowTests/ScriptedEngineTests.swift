import ChessCore
import Engine
import Game
import Model
import Testing

/// The headless engine reports mates and scores as the real engine does: a mate as `mate`,
/// in moves from White's side, and centipawns held inside ±2000.
@Test func scriptedEngineReportsMatesAndScoresLikeTheRealEngine() {
  let all = EngineLimits(multiPv: 99)

  // White mates at once: mate 1 for White.
  let mating = ScriptedEngine().lines("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", EngineLimits(multiPv: 1)).first
  #expect(mating?.pv.first == "a1a8" && mating?.mate == 1 && mating?.cp == nil)

  // Bg5 leaves the back rank to ...Re1#: mate 1 for Black.
  let lines = ScriptedEngine().lines("4r1k1/5ppp/8/8/8/8/3B1PPP/6K1 w - - 0 1", all)
  let allowsMate = lines.first { $0.pv.first == "d2g5" }
  #expect(allowsMate?.mate == -1 && allowsMate?.cp == nil && allowsMate?.pv.dropFirst().first == "e8e1")

  // Three queens up: the score is held at 2000.
  let up = ScriptedEngine().lines("7k/8/8/8/8/8/8/K1QQQ3 w - - 0 1", all).filter { $0.mate == nil }
  #expect(!up.isEmpty && up.allSatisfy { $0.cp == 2000 })
}
