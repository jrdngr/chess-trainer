import Foundation
import Model
import Shared
import Testing

/// The streak milestones read: the longest run of days in a row, in Golden/cases/functions/home.json.
@Test func longestStreakOnHome() throws {
  func stats(_ days: [JSON]) -> NodeStats {
    var s = NodeStats()
    for d in days {
      let rounds = d[1].int
      s.days[d[0].string] = DayTally(answered: rounds * 5, correct: rounds * 4, rounds: rounds)
    }
    return s
  }

  try check("home", [
    "milestones.longestStreak": { longestStreak(stats($0[0].array)).json },
  ], only: ["milestones.longestStreak"])
}
