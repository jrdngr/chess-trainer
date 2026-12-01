import Foundation

/// Two devices that add the same move while apart each give it a node of its own. After each
/// replayed event, a move found twice under one parent becomes one node: the one added first
/// keeps its place and takes the other's replies. A move whose parent became another node
/// follows it there, and one whose parent is gone goes too.
public struct SyncTwins: Sendable {
  /// Folded nodes, by "playbook/node", and the node each became.
  var folded: [String: String] = [:]

  public init() {}

  /// The save with the twins in the playbooks the ops touched folded together.
  public mutating func fold(_ state: SyncValue, after ops: [SyncOp]) -> SyncValue {
    guard case .object(var root) = state, case .object(var playbooks) = root["playbooks"] else { return state }
    var changed = false
    for id in touched(ops, in: playbooks) {
      guard case .object(var rep) = playbooks[id], needsFold(rep, id, ops) else { continue }
      foldAll(&rep, id)
      playbooks[id] = .object(rep)
      changed = true
    }
    guard changed else { return state }
    root["playbooks"] = .object(playbooks)
    return .object(root)
  }

  /// The playbooks an op changed.
  private func touched(_ ops: [SyncOp], in playbooks: [String: SyncValue]) -> [String] {
    var out: [String] = []
    for op in ops where op.path.first == "playbooks" {
      let ids = op.path.count == 1 ? playbooks.keys.sorted() : [op.path[1]]
      for id in ids where !out.contains(id) { out.append(id) }
    }
    return out
  }

  /// Whether a twin or a stray move may be in what the ops changed: any change to the tree's
  /// lists or a new node.
  private func needsFold(_ rep: [String: SyncValue], _ id: String, _ ops: [SyncOp]) -> Bool {
    let nodes = rep["nodes"]?.object ?? [:]
    for op in ops where op.path.first == "playbooks" && (op.path.count == 1 || op.path[1] == id) {
      let rest = Array(op.path.dropFirst(2))
      switch rest.count {
      case 0, 1:
        // The whole playbook, its node table or its first moves.
        if rest.first == nil || rest.first == "nodes" { return true }
        if rest.first == "rootChildren", hasTwins(rep["rootChildren"]?.array ?? [], nodes) { return true }
      default:
        guard rest[0] == "nodes" else { continue }
        let nodeId = rest[1]
        guard let node = nodes[nodeId]?.object else { continue }
        if rest.count == 2 && !parentStands(node, nodes, id) { return true }
        if rest.count == 3 && rest[2] == "children", hasTwins(node["children"]?.array ?? [], nodes) { return true }
        if rest.count == 2, hasTwins(siblings(node, rep), nodes) { return true }
      }
    }
    return false
  }

  private func parentStands(_ node: [String: SyncValue], _ nodes: [String: SyncValue], _ rep: String) -> Bool {
    guard case .string(let parent) = node["parentId"] else { return true }
    return nodes[parent] != nil && folded["\(rep)/\(parent)"] == nil
  }

  private func siblings(_ node: [String: SyncValue], _ rep: [String: SyncValue]) -> [SyncValue] {
    if case .string(let parent) = node["parentId"] { return rep["nodes"]?[parent]?["children"]?.array ?? [] }
    return rep["rootChildren"]?.array ?? []
  }

  private func hasTwins(_ list: [SyncValue], _ nodes: [String: SyncValue]) -> Bool {
    var seen = Set<String>()
    for item in list {
      guard case .string(let id) = item, case .string(let san) = nodes[id]?["san"] else { continue }
      if !seen.insert(san).inserted { return true }
    }
    return false
  }

  /// The node a folded one became, following folds of folds.
  private func target(_ rep: String, _ id: String) -> String {
    var id = id
    while let next = folded["\(rep)/\(id)"] { id = next }
    return id
  }

  private mutating func foldAll(_ rep: inout [String: SyncValue], _ repId: String) {
    var nodes = rep["nodes"]?.object ?? [:]
    var rootList = (rep["rootChildren"]?.array ?? []).compactMap { v -> String? in if case .string(let s) = v { s } else { nil } }

    // Moves whose parent was folded follow it; moves whose parent is gone go too.
    var moved = true
    while moved {
      moved = false
      for id in nodes.keys.sorted() {
        guard case .object(var node) = nodes[id], case .string(let parent) = node["parentId"] else { continue }
        let to = target(repId, parent)
        if to != parent, case .object(var into) = nodes[to] {
          node["parentId"] = .string(to)
          nodes[id] = .object(node)
          var kids = into["children"]?.array ?? []
          if !kids.contains(.string(id)) { kids.append(.string(id)) }
          into["children"] = .array(kids)
          nodes[to] = .object(into)
          moved = true
        } else if nodes[to] == nil {
          nodes[id] = nil
          moved = true
        }
      }
    }
    // Lists hold only nodes that are there.
    rootList = rootList.filter { nodes[$0] != nil }
    for id in nodes.keys.sorted() {
      guard case .object(var node) = nodes[id] else { continue }
      let kids = (node["children"]?.array ?? []).filter { if case .string(let k) = $0 { nodes[k] != nil } else { false } }
      node["children"] = .array(kids)
      nodes[id] = .object(node)
    }

    rootList = foldList(rootList, &nodes, repId)
    rep["rootChildren"] = .array(rootList.map(SyncValue.string))
    rep["nodes"] = .object(nodes)
  }

  /// One list's twins folded, then each kept move's replies.
  private mutating func foldList(_ list: [String], _ nodes: inout [String: SyncValue], _ repId: String) -> [String] {
    func added(_ id: String) -> (Double, String) { (nodes[id]?["addedAt"]?.number ?? 0, id) }
    var out: [String] = []
    for id in list {
      guard case .string(let san) = nodes[id]?["san"] else { continue }
      if let twinAt = out.firstIndex(where: { nodes[$0]?["san"] == .string(san) }) {
        let twin = out[twinAt]
        let (keep, drop) = added(id) < added(twin) ? (id, twin) : (twin, id)
        merge(drop, into: keep, &nodes, repId)
        out[twinAt] = keep
      } else {
        out.append(id)
      }
    }
    // One preferred move per position.
    var preferred = false
    for id in out {
      guard case .object(var node) = nodes[id] else { continue }
      if node["preferred"] == .bool(true) {
        if preferred { node["preferred"] = .bool(false); nodes[id] = .object(node) }
        preferred = true
      }
    }
    for id in out {
      let kids = (nodes[id]?["children"]?.array ?? []).compactMap { v -> String? in if case .string(let s) = v { s } else { nil } }
      let folded = foldList(kids, &nodes, repId)
      if folded != kids, case .object(var node) = nodes[id] {
        node["children"] = .array(folded.map(SyncValue.string))
        nodes[id] = .object(node)
      }
    }
    return out
  }

  /// One node taken into its twin: its replies, its note and its being preferred.
  private mutating func merge(_ drop: String, into keep: String, _ nodes: inout [String: SyncValue], _ repId: String) {
    guard case .object(let gone) = nodes[drop], case .object(var kept) = nodes[keep] else { return }
    var kids = kept["children"]?.array ?? []
    for case .string(let kid) in gone["children"]?.array ?? [] {
      guard case .object(var child) = nodes[kid] else { continue }
      child["parentId"] = .string(keep)
      nodes[kid] = .object(child)
      if !kids.contains(.string(kid)) { kids.append(.string(kid)) }
    }
    kept["children"] = .array(kids)
    if gone["preferred"] == .bool(true) { kept["preferred"] = .bool(true) }
    let note = { (v: SyncValue?) -> String in if case .string(let s) = v { s } else { "" } }
    if note(kept["note"]).isEmpty && !note(gone["note"]).isEmpty { kept["note"] = gone["note"] }
    nodes[keep] = .object(kept)
    nodes[drop] = nil
    folded["\(repId)/\(drop)"] = keep
  }
}
