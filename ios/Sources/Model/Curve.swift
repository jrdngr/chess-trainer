import Book
import ChessCore
import Foundation
import Shared

/// The coverage curve: where the Playbook grows next. Depth first: the hole
/// you meet most often inside your lines grows next, one fill at a time. Replies
/// that leave your lines at the opponent's move 2, then move 1, open as levels,
/// each once there is nothing deeper to grow, you have played enough games and
/// every opening you have is green.

/// The least share of your games that must reach a hole for it to grow.
public let CURVE_MIN_REACH = 0.01
/// The games you must have played before a level opens.
public let CURVE_LEVEL_GAMES: [Int: Int] = [2: 20, 1: 40]
/// The form every opening you have needs before a level opens.
public let CURVE_GREEN = 0.8
/// How deep holes are looked for, in plies.
private let CURVE_MAX_PLY = 40

/// A hole's level: 1 or 2 when its reply is the opponent's first or second
/// move and you answer another reply there, so it leaves your openings; 0 for
/// every hole deeper in, and where a line just stops.
public func curveLevel(_ gap: Gap) -> Int {
  guard gap.kind == .noAnswer else { return 0 }
  let move = gap.hole.path.count / 2 + 1
  return move <= 2 ? move : 0
}

/// The sides the curve grows: Black only once the side picker is yours.
public func curveSides(_ state: AppState) -> [Playbook] {
  state.playbookList.filter { !$0.nodes.isEmpty && ($0.color == .w || state.owns(.sidePicker)) }
}

/// Every hole the curve could grow in some sides' Playbooks, whatever its level:
/// played in at least 5% of games at its position (or kept in your Playbook), met in at least
/// 1% of your games, still inside the opening the book names.
/// Most met first; ties go shallower, then White first, then by the line.
public func curveHoles(_ reps: [Playbook], _ index: ReferenceIndex, tree: OpeningTree? = nil, scope: OpeningNode? = nil) -> [Gap] {
  var out: [Gap] = []
  for rep in reps where !rep.nodes.isEmpty {
    let region = tree.flatMap { t in scope.flatMap { $0.depth > 0 ? (tree: t, node: $0) : nil } }
    let holes = findHoles(rep, index, GrowthOptions(minShare: GAP_SHARE, maxPly: CURVE_MAX_PLY, region: region))
    // Growth stays inside the openings you have: anything else is bought, not grown.
    let lines = leafLines(rep).map(\.sans)
    let owned = openingList(rep.color).filter { opening in lines.contains { opening.holds($0) } }
    let kept = holes.compactMap { hole -> (hole: Hole, reach: Double, end: (ply: Int, name: String))? in
      let reach = hole.reach * hole.share / 100
      guard reach >= CURVE_MIN_REACH else { return nil }
      let line = hole.path + [hole.san]
      guard owned.contains(where: { $0.roots.contains { line.count > $0.count && line.starts(with: $0) } }) else { return nil }
      guard let end = namedEnd(index, line), end.ply >= line.count else { return nil }
      return (hole, reach, end)
    }
    // Where a line just stops, its most played hole is where it goes on; the others leave it.
    var stops: [String: Hole] = [:]
    for (hole, _, _) in kept where !hole.path.isEmpty {
      guard let id = hole.nodeId, !childrenOf(rep, id).contains(where: { !childrenOf(rep, $0.id).isEmpty }) else { continue }
      if stops[id].map({ hole.share > $0.share }) ?? true { stops[id] = hole }
    }
    for (hole, reach, end) in kept {
      let line = hole.path + [hole.san]
      out.append(Gap(
        kind: hole.nodeId.flatMap { stops[$0]?.san } == hole.san ? .tooShort : .noAnswer, playbookId: rep.id, color: rep.color, hole: hole,
        importance: reach, name: deepestName(index, line)?.name ?? end.name, missing: max(1, (end.ply - line.count + 1) / 2)))
    }
  }
  return rankGaps(out)
}

/// What the levels wait for besides the holes: the games you have played, and
/// how many of the openings you have are green.
public struct CurveGate: Equatable, Sendable {
  public var games: Int
  public var green: Int
  public var openings: Int
  public init(games: Int, green: Int, openings: Int) {
    self.games = games
    self.green = green
    self.openings = openings
  }
  /// Every opening you have is green.
  public var allGreen: Bool { green >= openings }
  /// Whether a level's game count and form are met.
  public func met(_ level: Int) -> Bool { allGreen && games >= (CURVE_LEVEL_GAMES[level] ?? 0) }
}

/// An opening you have, on the side you play it.
public struct OwnedOpening: Sendable {
  public var node: OpeningNode
  public var color: Color
  public var id: String { "\(color.rawValue) \(node.id)" }
}

/// The openings you have on some sides: the deepest named opening each of your lines reaches.
/// The same opening on both sides counts twice.
public func ownedOpenings(_ reps: [Playbook], _ tree: OpeningTree) -> [OwnedOpening] {
  var seen = Set<String>()
  var out: [OwnedOpening] = []
  for rep in reps {
    for line in leafLines(rep) {
      guard let node = deepestNodeAlong(tree, line.sans), node.depth >= 2 else { continue }
      let owned = OwnedOpening(node: node, color: rep.color)
      if seen.insert(owned.id).inserted { out.append(owned) }
    }
  }
  return out
}

/// An opening's form on one side, the average of its last answers; nil before it has enough.
public func formAverage(_ form: FormRecord, _ id: String, _ color: Color) -> Double? { form.value(id, color) }

/// Whether an opening is green on one side: enough answers, averaging at least `CURVE_GREEN`.
public func isGreen(_ form: FormRecord, _ id: String, _ color: Color) -> Bool { (formAverage(form, id, color) ?? 0) >= CURVE_GREEN }

/// The Play games you have played, all of them, not only those the history keeps.
public func playGames(_ state: AppState) -> Int { max(state.playGamesPlayed, state.games.filter { $0.mode == .play }.count) }

/// The gate counts the openings that are on: one turned off sits out the levels.
public func curveGate(_ state: AppState, _ tree: OpeningTree) -> CurveGate {
  let owned = ownedOpenings(curveSides(state), tree).filter { !state.lineIsOff($0.color, $0.node.sans) }
  return CurveGate(games: playGames(state), green: owned.filter { isGreen(state.form, $0.node.id, $0.color) }.count, openings: owned.count)
}

/// The levels open now. Depth is always open. Level 2 opens once no hole is left
/// in the open levels and its gate is met; level 1 the same after level 2. A level in `opened` has opened
/// before and stays open.
public func openLevels(_ holes: [Gap], _ gate: CurveGate, opened: Set<Int> = []) -> Set<Int> {
  var open: Set<Int> = [0]
  for level in [2, 1] {
    if opened.contains(level) {
      open.insert(level)
      continue
    }
    if holes.contains(where: { open.contains(curveLevel($0)) }) || !gate.met(level) { break }
    open.insert(level)
  }
  return open
}

extension AppState {
  /// The levels open now are kept as opened, so they never close.
  public mutating func noteOpenLevels(_ tree: OpeningTree) {
    let holes = curveHoles(curveSides(self), tree.index, tree: tree).filter { !lineIsOff($0.color, $0.line) }
    levelsOpened.formUnion(openLevels(holes, curveGate(self, tree), opened: levelsOpened).subtracting([0]))
  }
}

/// The holes the curve may grow now in the whole Playbook, most met first. Openings that are
/// off grow nothing and hold no level shut.
public func curvePlaybookGaps(_ state: AppState, _ tree: OpeningTree) -> [Gap] {
  let holes = curveHoles(curveSides(state), tree.index, tree: tree).filter { !state.lineIsOff($0.color, $0.line) }
  let open = openLevels(holes, curveGate(state, tree), opened: state.levelsOpened)
  return holes.filter { open.contains(curveLevel($0)) }
}

/// The holes the curve may grow now inside a selection. Levels open by the whole Playbook.
/// Openings that are off grow only when the selection is inside one.
public func curveSelectionGaps(_ state: AppState, _ tree: OpeningTree, _ selection: Selection) -> [Gap] {
  let sides = curveSides(state)
  let chosen = nodeById(tree, selection.opening).sans
  let all = curveHoles(sides, tree.index, tree: tree).filter { !state.lineIsOff($0.color, $0.line) }
  let open = openLevels(all, curveGate(state, tree), opened: state.levelsOpened)
  var out: [Gap] = []
  for region in regionsBySide(tree, selection) {
    out += curveHoles(sides.filter { $0.color == region.side }, tree.index, tree: tree, scope: region.node)
  }
  var seen = Set<String>()
  return rankGaps(out.filter {
    open.contains(curveLevel($0)) && !state.lineIsOff($0.color, $0.line, except: chosen) && seen.insert($0.id).inserted
  })
}

/// Play runs until the next growth is due, 0 when it is due now.
public func runsUntilGrowth(_ state: AppState) -> Int {
  max(0, MOVES_PER_FILL - runsSinceAdded(state.games, state.playbookList))
}


/* ── Black's answers ── */

/// How sharp the opening a line reaches is, 1 to 5; 3 when the picker doesn't know it.
public func sharpnessOf(_ tree: OpeningTree, _ line: [String]) -> Sharpness {
  guard let node = deepestNodeAlong(tree, line) else { return 3 }
  return entryForNode(pickerCatalog(tree), node)?.sharpness ?? 3
}

/// Answers as Black: the calmest of the three most played goes first, the rest
/// keep their order. As White the order stays.
public func calmFirst<T>(_ tree: OpeningTree, _ path: [String], color: Color, _ answers: [T], san: (T) -> String) -> [T] {
  guard color == .b, answers.count > 1 else { return answers }
  let top = Array(answers.prefix(3))
  let calmest = top.indices.min { a, b in
    let sa = sharpnessOf(tree, path + [san(top[a])]), sb = sharpnessOf(tree, path + [san(top[b])])
    return sa != sb ? sa < sb : a < b
  }!
  var out = answers
  out.insert(out.remove(at: calmest), at: 0)
  return out
}

/* ── where a hole leads ── */

/// The moves a hole grows into: the reply, then your answer and the most played reply in turn,
/// for `size` of your moves, ending with the named opening or where no reply is common enough.
/// The tree hangs a locked opening where this line first names one you don't have.
public func unlockLine(_ tree: OpeningTree, _ gap: Gap, size: Int) -> [String] {
  let index = tree.index
  var line = gap.line
  var added = 0
  while true {
    let walked = walkSan(line)
    guard walked.moves.count == line.count else { break }
    let fen = walked.fens[line.count]
    if fenTurn(fen) == gap.color {
      let answers = calmFirst(tree, line, color: gap.color, popularReplies(index, fen, 0).prefix(3).map(\.san), san: { $0 })
      guard let pick = answers.first else { break }
      line.append(pick)
      added += 1
      if fillEnds(index, line, added: added, size: size) { break }
    } else {
      guard let reply = popularReplies(index, fen, GAP_SHARE).first else { break }
      line.append(reply.san)
    }
  }
  return line
}
