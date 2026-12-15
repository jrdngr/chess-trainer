import Foundation

/// Where the app keeps its files, by path under one folder: the save, its sync record, and
/// this device's own settings.
public protocol SaveStorage: AnyObject {
  func exists(_ path: String) -> Bool
  func read(_ path: String) throws -> Data
  /// Write a file, making its folders.
  func write(_ path: String, _ data: Data) throws
  /// Write a file that stays with this device: kept out of its backups, so a device restored
  /// from one doesn't take it on.
  func writeDeviceOnly(_ path: String, _ data: Data) throws
  /// Add to the end of a file, making it if it isn't there.
  func append(_ path: String, _ data: Data) throws
  /// Remove a file or a folder and everything in it.
  func remove(_ path: String)
}

/// Files in a folder on disk: Application Support in the app.
public final class FileStorage: SaveStorage {
  public let folder: URL

  public init(folder: URL) { self.folder = folder }

  private func url(_ path: String) -> URL { folder.appendingPathComponent(path) }

  public func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path) }

  public func read(_ path: String) throws -> Data { try Data(contentsOf: url(path)) }

  public func write(_ path: String, _ data: Data) throws {
    let file = url(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file, options: .atomic)
  }

  public func writeDeviceOnly(_ path: String, _ data: Data) throws {
    try write(path, data)
    #if canImport(Darwin)
      var file = url(path)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try file.setResourceValues(values)
    #endif
  }

  public func append(_ path: String, _ data: Data) throws {
    let file = url(path)
    guard FileManager.default.fileExists(atPath: file.path) else { return try write(path, data) }
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
  }

  public func remove(_ path: String) { try? FileManager.default.removeItem(at: url(path)) }
}

/// Files kept in memory, gone with the game: a headless game's saves. Safe to use from the save
/// queue and the main thread at once.
public final class MemoryStorage: SaveStorage, @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [String: Data] = [:]
  private var local: Set<String> = []

  public init() {}

  public var files: [String: Data] { lock.withLock { stored } }

  /// The files written to stay with this device, out of its backups.
  public var deviceOnly: Set<String> { lock.withLock { local } }

  public func exists(_ path: String) -> Bool { lock.withLock { stored[path] != nil } }

  public func read(_ path: String) throws -> Data {
    guard let data = lock.withLock({ stored[path] }) else { throw CocoaError(.fileReadNoSuchFile) }
    return data
  }

  public func write(_ path: String, _ data: Data) throws { lock.withLock { stored[path] = data } }

  public func writeDeviceOnly(_ path: String, _ data: Data) throws {
    lock.withLock {
      stored[path] = data
      local.insert(path)
    }
  }

  public func append(_ path: String, _ data: Data) throws { lock.withLock { stored[path, default: Data()].append(data) } }

  public func remove(_ path: String) {
    let folder = path.hasSuffix("/") ? path : path + "/"
    lock.withLock { stored = stored.filter { $0.key != path && !$0.key.hasPrefix(folder) } }
  }
}
