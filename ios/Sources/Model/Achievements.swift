import Foundation

/// A milestone as Game Center hears it: the achievement under `achievementID`, and how far
/// along it is in whole percents.
public struct AchievementReport: Equatable, Sendable {
  public var id: String
  public var percent: Double
  public init(id: String, percent: Double) {
    self.id = id
    self.percent = percent
  }
}

/// The milestone's Game Center id: its id with underscores for hyphens, since App Store
/// Connect takes only letters, digits, underscores and periods.
public func achievementID(_ milestoneID: String) -> String {
  milestoneID.replacingOccurrences(of: "-", with: "_")
}

/// A milestone's progress in whole percents: 100 only once earned.
public func achievementPercent(_ milestone: Milestone) -> Double {
  earned(milestone) ? 100 : max(0, min(99, (milestone.value * 100 / milestone.target).rounded(.down)))
}

/// What has been told to Game Center, so each report holds only what moved on since.
public struct AchievementLedger: Equatable, Sendable {
  /// The percent last told, by milestone id.
  public private(set) var told: [String: Double] = [:]
  public init() {}

  /// The milestones further along than last told, noted as told. Nothing at 0 is told, and
  /// nothing goes back: Game Center keeps the highest it has heard.
  public mutating func news(_ list: [Milestone]) -> [AchievementReport] {
    var reports: [AchievementReport] = []
    for milestone in list {
      let percent = achievementPercent(milestone)
      guard percent > (told[milestone.id] ?? 0) else { continue }
      told[milestone.id] = percent
      reports.append(AchievementReport(id: achievementID(milestone.id), percent: percent))
    }
    return reports
  }
}
