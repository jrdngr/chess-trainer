import Book
import Foundation
import Engine
import Model
import Observation

/// Play: one round after another, each a run decided for you. A finished
/// round stays on its board and the next is drawn from the deck; Next run goes
/// straight on; Home ends the session. An empty Playbook starts a first game as White, adding moves from move 1.
@MainActor @Observable
public final class PlaySession {
  public let tree: OpeningTree
  public let index: ReferenceIndex
  @ObservationIgnored private let store: AppStore

  /// The round on the board.
  public private(set) var model: RunModel?
  /// Nothing to practice: the Playbook has no lines in the selection.
  public private(set) var nothing = false
  /// The round drawn from the deck, ready to take over once its card is on the board.
  public private(set) var upcoming: RunModel?
  /// The next round picked ahead, off the main thread, while the finished one is on its board.
  @ObservationIgnored private var ahead: PickAhead?
  /// The finished round's start is already counted for the next one.
  @ObservationIgnored private var counted = false
  /// Grow on an opening's page: the gap the first round starts at and grows. Later rounds are Home's.
  @ObservationIgnored private var grow: Gap?

  public init(store: AppStore, tree: OpeningTree, index: ReferenceIndex, grow: Gap? = nil) {
    self.store = store
    self.tree = tree
    self.index = index
    self.grow = grow
  }

  private var engine: ChessEngine { store.services.engine("play") }

  /// The first round, unless one is under way.
  public func open() {
    if model == nil && !nothing { begin() }
  }

  /// A finished Play round stays on its board and deals the next from the deck.
  public func deals(_ model: RunModel) -> Bool { model.round != nil }

  /// The next round, picked when it starts: what the last one changed is in the store by then.
  private func begin() {
    guard let run = make() else {
      nothing = true
      return
    }
    model = run
    run.start()
  }

  /// The next round's run, not yet started.
  private func make() -> RunModel? {
    if let gap = grow {
      grow = nil
      // The opening's own selection, so Home's stays as it was.
      let selection = Selection(color: gap.color == .w ? .w : .b, opening: deepestNodeWithin(tree, tree.root, gap.line).id)
      return RunModel(round: growRound(tree, gap), selection: selection, store: store, tree: tree, index: index, engine: engine)
    }
    if store.state.playbooks.values.allSatisfy({ $0.nodes.isEmpty }) {
      return RunModel(firstGame: store, tree: tree, index: index, engine: engine)
    }
    guard let (round, selection) = playableRound(store.state, tree, store.takeRoundSelection(), store.autoHistory) else { return nil }
    return RunModel(round: round, selection: selection, store: store, tree: tree, index: index, engine: engine)
  }

  /// The deck was touched: the next round, picked now, to deal. Nil when there is none.
  public func draw() -> RunModel? {
    if upcoming == nil {
      count()
      upcoming = pickedAhead() ?? make()
    }
    return upcoming
  }

  /// A finished round is on its board: the next round's pick starts off the main thread, so the
  /// deck's touch has it ready. It is the pick `draw` would make, from the state as it is now.
  public func pickAhead() {
    guard upcoming == nil, grow == nil, let model, model.finish != nil, let round = model.round,
      ahead?.revision != store.revision, !store.state.playbooks.values.allSatisfy({ $0.nodes.isEmpty })
    else { return }
    let history = counted ? store.autoHistory : afterRound(store.autoHistory, round, model.selection)
    let made = PickAhead(revision: store.revision, history: history)
    let (state, tree, selection) = (store.state, tree, store.takeRoundSelection())
    Task.detached(priority: .utility) { made.finish(playableRound(state, tree, selection, history)) }
    ahead = made
  }

  /// The round picked ahead, if it is done and nothing has changed since: the same round `make` would pick.
  private func pickedAhead() -> RunModel? {
    defer { ahead = nil }
    guard let ahead, ahead.revision == store.revision, ahead.history == store.autoHistory, let picked = ahead.picked else { return nil }
    guard let (round, selection) = picked else { return nil }
    return RunModel(round: round, selection: selection, store: store, tree: tree, index: index, engine: engine)
  }

  /// The drawn card is on the board: its round takes over, straight onto the board.
  public func dealt() {
    guard let run = upcoming else { return next() }
    model?.stop()
    upcoming = nil
    counted = false
    run.start(dealt: true)
    model = run
  }

  /// The finished round's start counted for the next one, once.
  private func count() {
    guard !counted, let model, let round = model.round else { return }
    store.autoHistory = afterRound(store.autoHistory, round, model.selection)
    counted = true
  }

  /// Home after a finished round, its start counted for the next one.
  public func home() {
    count()
    exit()
  }

  /// The X: Home from a finished round counts it; from one under way it just leaves.
  public func leave() {
    if model?.finish != nil { home() } else { exit() }
  }

  /// Next run: straight on to the next round, its start counted like a finished one's.
  public func next() {
    count()
    model?.stop()
    model = nil
    upcoming = nil
    counted = false
    begin()
  }

  /// Leaving Play: the round stops where it stands.
  public func exit() {
    model?.stop()
  }
}

/// A round being picked off the main thread, and the state's revision and session history it was picked from.
private final class PickAhead: @unchecked Sendable {
  let revision: Int
  let history: AutoHistory
  private let lock = NSLock()
  private var done: (round: AutoRound, selection: Selection)??

  init(revision: Int, history: AutoHistory) {
    self.revision = revision
    self.history = history
  }

  /// The pick, once it is done: nil while it runs, `.some(nil)` when there is no round.
  var picked: (round: AutoRound, selection: Selection)?? { lock.withLock { done } }

  func finish(_ pick: (round: AutoRound, selection: Selection)?) { lock.withLock { done = .some(pick) } }
}
