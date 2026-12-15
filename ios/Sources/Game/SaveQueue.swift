import Foundation
import Model

/// Where the save's files are written. In the app the work runs on one background queue, in
/// order, so a burst of changes doesn't hold up the screen; a headless game writes at once.
final class SaveQueue: @unchecked Sendable {
  let background: Bool
  private let queue = DispatchQueue(label: "chessplaybook.save", qos: .utility)

  init(background: Bool) { self.background = background }

  /// File work, after everything sent before it.
  func run(_ work: @escaping @Sendable () -> Void) {
    if background { queue.async(execute: work) } else { work() }
  }

  /// Everything sent has finished.
  func wait() {
    if background { queue.sync {} }
  }
}

/// The storage, handed to the save queue. Only the queue touches it while work is waiting there.
struct SharedStorage: @unchecked Sendable {
  let storage: SaveStorage
}

/// One write of the save on the queue: what it wrote and the change sync records for it.
final class SaveFlight: @unchecked Sendable {
  struct Result {
    var failed: Bool
    /// The save as written, for sync; nil when sync isn't recording.
    var after: SyncValue?
    var ops: [SyncOp]
    /// The count of the state's tail appends it wrote; nil when it failed.
    var appended: Int?
  }

  private let lock = NSLock()
  private var done: Result?

  var result: Result? { lock.withLock { done } }

  func finish(_ result: Result) { lock.withLock { done = result } }

  /// Encode and write `state`, and find its change from `before` when sync is recording.
  /// `appended` is the count of the state's tail appends `before` already had.
  static func write(_ state: AppState, before: SyncValue?, appended: Int, to storage: SaveStorage, file: String) -> Result {
    do {
      let data = try JSONEncoder().encode(state)
      try storage.write(file, data)
      let count = state.tailAppends.count
      guard let before, let after = try? SyncValue(json: data) else { return Result(failed: false, after: nil, ops: [], appended: count) }
      let ops = syncDiff(before, after, SAVE_SCHEMA, appends: state.tailAppends.since(appended))
      return Result(failed: false, after: after, ops: ops, appended: count)
    } catch {
      print("save failed: \(error)")
      return Result(failed: true, after: nil, ops: [])
    }
  }
}
