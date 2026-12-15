import Foundation

/// How a field merges when two devices change it.
public enum SyncPolicy: Equatable, Sendable {
  /// The latest change wins.
  case replace
  /// An object: each key merges on its own.
  case recurse
  /// A whole number that devices add to and take from: changes add up.
  case counter
  /// A best: the higher wins.
  case max
  /// A list with no order (a Swift Set): what each device added or took out.
  case set
  /// A list in an order the player set: additions and removals merge, the latest order wins.
  case ordered
  /// A log of entries, each with its time in `sortKey`: entries merge in time order, at most `cap`.
  case log(cap: Int?, sortKey: String, newestFirst: Bool)
  /// The last `cap` values, added at the end.
  case tail(cap: Int)
}

/// One change to the save, at a path of object keys.
public struct SyncOp: Equatable, Sendable, Codable {
  public enum Kind: String, Sendable, Codable {
    /// `value` takes the field's place.
    case replace
    /// A new key: `value` goes in, or merges with one another device put there first.
    case create
    /// The key is gone.
    case remove
    /// `delta` added to a counter; for a best, `delta` is the new best.
    case add, max
    /// `adds` and `removes` on a set, ordered list, log or tail; an ordered list takes `order` after.
    case list
  }

  public var path: [String]
  public var kind: Kind
  public var value: SyncValue?
  public var delta: Int64?
  public var adds: [SyncValue]?
  public var removes: [SyncValue]?
  public var order: [SyncValue]?

  public init(
    _ path: [String], _ kind: Kind, value: SyncValue? = nil, delta: Int64? = nil,
    adds: [SyncValue]? = nil, removes: [SyncValue]? = nil, order: [SyncValue]? = nil
  ) {
    self.path = path
    self.kind = kind
    self.value = value
    self.delta = delta
    self.adds = adds
    self.removes = removes
    self.order = order
  }
}

/// The policies for a save, by path. `*` matches any key.
public struct SyncSchema: Sendable {
  public var rules: [([String], SyncPolicy)]

  public init(_ rules: [([String], SyncPolicy)]) { self.rules = rules }

  public func policy(_ path: [String], _ value: SyncValue?) -> SyncPolicy {
    for (pattern, policy) in rules where pattern.count == path.count {
      if zip(pattern, path).allSatisfy({ $0 == "*" || $0 == $1 }) { return policy }
    }
    if case .object = value { return .recurse }
    return .replace
  }
}

/// Values put on the end of the save's capped lists (form answers, run lengths, Endgames
/// results), oldest first, for sync. A value that pushes an equal one out of a full list leaves
/// the list as it was, so only this says it came. Not saved, and never makes two saves differ.
public struct TailAppends: Equatable, Sendable {
  struct Entry: Sendable {
    let path: [String]
    let value: SyncValue
  }

  /// How many were ever put in; the latest of them are kept.
  public private(set) var count = 0
  private var entries: [Entry] = []

  public init() {}

  public static func == (_: TailAppends, _: TailAppends) -> Bool { true }

  /// `value` put on the end of the list at `path`.
  public mutating func add(_ path: [String], _ value: some Encodable) {
    guard let value = try? SyncValue.of(value) else { return }
    entries.append(Entry(path: path, value: value))
    count += 1
    if entries.count > 2 * TAIL_APPENDS_KEPT { entries.removeFirst(entries.count - TAIL_APPENDS_KEPT) }
  }

  /// Those put in after the first `mark`, by list; nil when they aren't all kept.
  public func since(_ mark: Int) -> [[String]: [SyncValue]]? {
    let new = count - mark
    guard new >= 0, new <= entries.count else { return nil }
    var out: [[String]: [SyncValue]] = [:]
    for entry in entries.suffix(new) { out[entry.path, default: []].append(entry.value) }
    return out
  }
}

/// The values `TailAppends` keeps: far more than one save adds.
private let TAIL_APPENDS_KEPT = 1_000

// MARK: Finding changes

/// The changes that turn `before` into `after`. Applying them to `before` gives `after`
/// (with sets in any order); a field whose merge can't say so exactly is replaced whole.
/// `appends` are the values put on the end of capped lists in between, by list: a list they
/// name records them, even where they left it looking as it was; one they don't name is found
/// from how it looks.
public func syncDiff(_ before: SyncValue, _ after: SyncValue, _ schema: SyncSchema, appends: [[String]: [SyncValue]]? = nil) -> [SyncOp] {
  var ops: [SyncOp] = []
  diff([], before, after, schema, appends ?? [:], &ops)
  guard case .object = before, case .object(let a) = after else { return ops }
  let applied = syncApply(ops, to: before, schema)
  // A top-level field that didn't come out right goes whole.
  var fixed: [SyncOp] = []
  var wrong: Set<String> = []
  // Fields no change touched are equal before and after already.
  for key in Set(ops.compactMap(\.path.first)) {
    let got = applied[key].map { syncNormalized($0, [key], schema) }
    let want = a[key].map { syncNormalized($0, [key], schema) }
    if got != want { wrong.insert(key) }
  }
  guard !wrong.isEmpty else { return ops }
  fixed = ops.filter { !wrong.contains($0.path.first ?? "") }
  for key in wrong.sorted() {
    fixed.append(a[key].map { SyncOp([key], .replace, value: $0) } ?? SyncOp([key], .remove))
  }
  return fixed
}

private func diff(
  _ path: [String], _ before: SyncValue?, _ after: SyncValue?, _ schema: SyncSchema, _ appends: [[String]: [SyncValue]],
  _ ops: inout [SyncOp]
) {
  if before == after {
    // Unchanged, unless a capped list in it had values put on the end.
    guard before != nil, appends.keys.contains(where: { $0.starts(with: path) }) else { return }
  }
  guard let after else { ops.append(SyncOp(path, .remove)); return }
  guard let before else { ops.append(SyncOp(path, .create, value: after)); return }
  let policy = schema.policy(path, after)
  if before == after {
    switch policy {
    case .recurse, .tail: break
    default: return
    }
  }
  switch policy {
  case .recurse:
    guard case .object(let b) = before, case .object(let a) = after else { break }
    for key in Set(a.keys).union(b.keys).sorted() { diff(path + [key], b[key], a[key], schema, appends, &ops) }
    return
  case .counter:
    if let b = before.int, let a = after.int { ops.append(SyncOp(path, .add, delta: a - b)); return }
  case .max:
    if let b = before.int, let a = after.int, a > b { ops.append(SyncOp(path, .max, delta: a)); return }
  case .set:
    if case .array(let b) = before, case .array(let a) = after {
      let adds = a.filter { !b.contains($0) }, removes = b.filter { !a.contains($0) }
      if !adds.isEmpty || !removes.isEmpty { ops.append(SyncOp(path, .list, adds: adds, removes: removes)) }
      return
    }
  case .ordered:
    if case .array(let b) = before, case .array(let a) = after {
      ops.append(SyncOp(path, .list, adds: a.filter { !b.contains($0) }, removes: b.filter { !a.contains($0) }, order: a))
      return
    }
  case .log:
    if case .array(let b) = before, case .array(let a) = after {
      var counts: [SyncValue: Int] = [:]
      for item in b { counts[item, default: 0] += 1 }
      var adds: [SyncValue] = []
      for item in a {
        if let n = counts[item], n > 0 { counts[item] = n - 1 } else { adds.append(item) }
      }
      var removes: [SyncValue] = []
      for item in b {
        if let n = counts[item], n > 0 {
          removes.append(item)
          counts[item] = n - 1
        }
      }
      ops.append(SyncOp(path, .list, adds: adds, removes: removes))
      return
    }
  case .tail(let cap):
    if let added = appends[path], case .array = before, case .array = after {
      ops.append(SyncOp(path, .list, adds: Array(added.suffix(cap))))
      return
    }
    if before == after { return }
    if case .array(let b) = before, case .array(let a) = after {
      let overlap = (0...min(b.count, a.count)).reversed().first { Array(b.suffix($0)) == Array(a.prefix($0)) } ?? 0
      ops.append(SyncOp(path, .list, adds: Array(a.dropFirst(overlap))))
      return
    }
  case .replace:
    break
  }
  ops.append(SyncOp(path, .replace, value: after))
}

// MARK: Applying changes

/// The save with the changes made, in order. A change inside something another device removed is dropped.
public func syncApply(_ ops: [SyncOp], to value: SyncValue, _ schema: SyncSchema) -> SyncValue {
  var out = value
  for op in ops { apply(op, &out, at: 0, schema) }
  return out
}

private func apply(_ op: SyncOp, _ node: inout SyncValue, at depth: Int, _ schema: SyncSchema) {
  guard case .object(var obj) = node else { return }
  let key = op.path[depth]
  if depth < op.path.count - 1 {
    guard var child = obj[key] else { return }
    obj[key] = nil
    apply(op, &child, at: depth + 1, schema)
    obj[key] = child
    node = .object(obj)
    return
  }
  let current = obj[key]
  switch op.kind {
  case .replace:
    obj[key] = op.value
  case .remove:
    obj[key] = nil
  case .create:
    guard let value = op.value else { return }
    obj[key] = current.map { merged($0, value, op.path, schema) } ?? value
  case .add:
    obj[key] = .int((current?.int ?? 0) + (op.delta ?? 0))
  case .max:
    obj[key] = .int(Swift.max(current?.int ?? Int64.min, op.delta ?? 0))
  case .list:
    obj[key] = .array(listed(current?.array ?? [], op, schema.policy(op.path, current)))
  }
  node = .object(obj)
}

private func listed(_ list: [SyncValue], _ op: SyncOp, _ policy: SyncPolicy) -> [SyncValue] {
  var out = list
  for item in op.removes ?? [] { if let i = out.firstIndex(of: item) { out.remove(at: i) } }
  switch policy {
  case .set, .ordered:
    for item in op.adds ?? [] where !out.contains(item) { out.append(item) }
    if let order = op.order {
      let ranks = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
      out = out.enumerated().sorted { a, b in
        let ra = ranks[a.element] ?? (order.count + a.offset), rb = ranks[b.element] ?? (order.count + b.offset)
        return ra != rb ? ra < rb : a.offset < b.offset
      }.map(\.element)
    }
  case .log(let cap, let sortKey, let newestFirst):
    out = logged(out + (op.adds ?? []), cap: cap, sortKey: sortKey, newestFirst: newestFirst)
  case .tail(let cap):
    out = Array((out + (op.adds ?? [])).suffix(cap))
  default:
    out += op.adds ?? []
  }
  return out
}

/// A log's entries in time order, the newest `cap` kept. Entries at the same time keep their order.
private func logged(_ items: [SyncValue], cap: Int?, sortKey: String, newestFirst: Bool) -> [SyncValue] {
  let times = items.map { $0[sortKey]?.number ?? 0 }
  let inOrder = zip(times, times.dropFirst()).allSatisfy { newestFirst ? $0 >= $1 : $0 <= $1 }
  let sorted = inOrder ? items : items.indices.sorted { a, b in
    if times[a] != times[b] { return newestFirst ? times[a] > times[b] : times[a] < times[b] }
    return a < b
  }.map { items[$0] }
  guard let cap, sorted.count > cap else { return sorted }
  return newestFirst ? Array(sorted.prefix(cap)) : Array(sorted.suffix(cap))
}

/// A new key's value folded into the one already there, as if both devices' changes were made.
private func merged(_ old: SyncValue, _ new: SyncValue, _ path: [String], _ schema: SyncSchema) -> SyncValue {
  switch schema.policy(path, old) {
  case .recurse:
    guard case .object(var o) = old, case .object(let n) = new else { return new }
    for (key, value) in n { o[key] = o[key].map { merged($0, value, path + [key], schema) } ?? value }
    return .object(o)
  case .counter:
    guard let a = old.int, let b = new.int else { return new }
    return .int(a + b)
  case .max:
    guard let a = old.int, let b = new.int else { return new }
    return .int(Swift.max(a, b))
  case .set, .ordered, .log, .tail:
    guard case .array(let o) = old, case .array(let n) = new else { return new }
    let policy = schema.policy(path, old)
    if case .tail = policy { return .array(listed(o, SyncOp(path, .list, adds: n), policy)) }
    return .array(listed(o, SyncOp(path, .list, adds: n.filter { !o.contains($0) }), policy))
  case .replace:
    return new
  }
}

/// The value with every set sorted, so two that hold the same things compare equal.
public func syncNormalized(_ value: SyncValue, _ path: [String], _ schema: SyncSchema) -> SyncValue {
  switch value {
  case .object(let o):
    return .object(Dictionary(uniqueKeysWithValues: o.map { ($0, syncNormalized($1, path + [$0], schema)) }))
  case .array(let a):
    if schema.policy(path, value) == .set {
      return .array(a.sorted { sortKey($0) < sortKey($1) })
    }
    return value
  default:
    return value
  }
}

private func sortKey(_ value: SyncValue) -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
}
