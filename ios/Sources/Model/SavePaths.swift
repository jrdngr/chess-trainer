import Foundation

/// Where the save lives, under the app's data folder. Older versions kept one save per
/// profile, each in a folder named by the profile's id; the main one is the save now.
public enum SavePaths {
  /// The folder id of the save.
  public static let mainId = "main"
  /// The save.
  public static let save = folder(mainId) + "/playbook.json"

  /// A folder an older version kept a profile's save in.
  public static func folder(_ id: String) -> String { "profiles/\(id)" }
}

/// An older version's profile list, read once to find the save the player was on.
public struct OldProfileList: Decodable {
  public var active: String?
}
