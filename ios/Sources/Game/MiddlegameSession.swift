import Book
import ChessCore
import Engine
import Model
import Observation

/// A line drawn to play out: yours, to its end or to the gap it hands over at.
struct MiddlegameLine: Equatable, Sendable {
  var color: ChessCore.Color
  var sans: [String]
  /// The line ends on a reply your Playbook can't meet: you take over there.
  var gap = false
}

/// Middlegame mode: one of your lines played out to a middlegame, then a run from there. While the first
/// handoff is built, the screen waits; once it is, the run's card is dealt onto the board. A finished run
/// stays on its board with the deck under it, and the next run is drawn from the deck, as in Play.
@MainActor @Observable
public final class MiddlegameSession {
  public let tree: OpeningTree
  public let index: ReferenceIndex
  @ObservationIgnored private let store: AppStore

  public private(set) var model: RunModel?
  /// The handoff being built with nothing on the board, named by the opening it is in.
  public private(set) var building: [String]?
  /// The run drawn from the deck: its side, and its run once the handoff is built.
  @ObservationIgnored private var upcoming: (color: ChessCore.Color, trail: [String], run: RunModel?)?
  /// The drawn card is on the board but its handoff isn't built yet: the run takes over once it is.
  @ObservationIgnored private var dealtEarly = false
  /// A run couldn't start: what to say.
  @ObservationIgnored public var onFail: ((_ message: String) -> Void)?
  @ObservationIgnored private var job: Task<Void, Never>?

  public init(store: AppStore, tree: OpeningTree, index: ReferenceIndex) {
    self.store = store
    self.tree = tree
    self.index = index
  }

  private var services: GameServices { store.services }

  /// A line drawn from the setup, and how its run starts.
  private struct Drawn {
    var line: MiddlegameLine
    var options: StartOptions
    var selection: Selection
    var prefs: RunPrefs
    var seed: Double
  }

  /// A line from the setup, drawn now. Nil, with a toast, when there is none.
  private func drawLine(_ saved: RunPrefs) -> Drawn? {
    let prefs = middlegamePrefs(saved)
    let selection = store.takeRoundSelection()
    let seed = (Env.random() * 2_147_483_648).rounded(.down)
    var options = runStart(prefs, selection, store.state, tree, seed: seed)
    guard let line = startRun(options).map({ begun -> MiddlegameLine in
      let yours = middlegameLine(begun, store.state.playbookList)
      return MiddlegameLine(color: begun.state.run.color, sans: yours.sans, gap: yours.gap)
    }),
      !line.sans.isEmpty
    else {
      services.emit(.toast("No line to play out here"))
      onFail?("No line to play out here")
      return nil
    }
    options.color = line.color == .w ? .w : .b
    return Drawn(line: line, options: options, selection: selection, prefs: prefs, seed: seed)
  }

  /// Build the drawn line's handoff, then its run, not yet started. Nil, with a toast, when it can't be played out.
  private func build(_ drawn: Drawn, then: @escaping (RunModel?) -> Void) {
    let tools = handoffTools(services.engine("middlegame-builder"), index, drawn.prefs.opponentLevel(store.state.strength))
    let engine = services.engine("middlegame")
    job?.cancel()
    job = services.spawn { [weak self] in
      let handoff = await buildHandoff(drawn.line.sans, color: drawn.line.color, tools: tools, seed: drawn.seed, gap: drawn.line.gap)
      guard let self, !Task.isCancelled else { return }
      guard let handoff,
        let run = RunModel(
          middlegame: drawn.options, handoff: handoff, prefs: drawn.prefs, selection: drawn.selection,
          store: self.store, tree: self.tree, index: self.index, engine: engine)
      else {
        self.services.emit(.toast("This line couldn't be played out"))
        self.onFail?("This line couldn't be played out")
        then(nil)
        return
      }
      then(run)
    }
  }

  /// Draw a line from the setup, build its handoff, then deal its run onto the board.
  public func start(_ saved: RunPrefs) {
    guard let drawn = drawLine(saved) else { return }
    // A run still in play ends where it stands, and is recorded, before the next one.
    if let model, model.finish == nil { model.endRound() }
    model?.stop()
    model = nil
    upcoming = nil
    dealtEarly = false
    building = trail(drawn.line.sans)
    build(drawn) { [weak self] run in
      guard let self else { return }
      self.building = nil
      guard let run else { return }
      self.model = run
      run.start()
    }
  }

  /// The deck was touched under a finished run: the next line, drawn now, and its handoff built while the card
  /// is dealt. Its side, for the card; nil when there is none.
  public func draw() -> ChessCore.Color? {
    if let upcoming { return upcoming.color }
    guard let drawn = drawLine(store.state.settings.middlegame) else { return nil }
    upcoming = (drawn.line.color, trail(drawn.line.sans), nil)
    build(drawn) { [weak self] run in
      guard let self, self.upcoming != nil else { return }
      guard let run else {
        self.upcoming = nil
        if self.dealtEarly {
          self.dealtEarly = false
          self.building = nil
        }
        return
      }
      self.upcoming?.run = run
      if self.dealtEarly { self.dealt() }
    }
    return drawn.line.color
  }

  /// The drawn card is on the board: its run takes over, straight onto the board. A handoff still being
  /// built has the screen wait for it.
  public func dealt() {
    guard let next = upcoming else { return }
    model?.stop()
    guard let run = next.run else {
      model = nil
      building = next.trail
      dealtEarly = true
      return
    }
    upcoming = nil
    dealtEarly = false
    building = nil
    model = run
    run.start(dealt: true)
  }

  /// The opening the line is in, as the wait names it.
  private func trail(_ sans: [String]) -> [String] {
    let node = deepestNodeWithin(tree, tree.root, sans)
    guard let catalog = store.catalog else { return [node.name] }
    return selectionTrail(tree, catalog, node.id)
  }

  /// Leaving the mode: the build and the run stop.
  public func exit() {
    job?.cancel()
    model?.stop()
  }
}
