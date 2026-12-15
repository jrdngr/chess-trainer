import ChessCore
import Game
import Model
import SwiftUI

/// Where the run's board sits, for Play's deal to grow its card onto.
struct BoardFrameKey: PreferenceKey {
  static var defaultValue: Anchor<CGRect>? { nil }
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = value ?? nextValue()
  }
}

/// Stepping through a finished game from the deck: a swipe left goes back a move, right goes forward.
/// `slide` reports a step part of the way along (0 when there is none), `step` takes it, `cancel` puts it back.
struct DeckSteps {
  let can: (Int) -> Bool
  let slide: (Int, Double) -> Void
  let step: (Int) -> Void
  let cancel: () -> Void
}

/// What a round's card shows: its start position and side.
struct RoundCard {
  let fen: String
  let lastMove: (from: String, to: String)?
  let color: ChessCore.Color
}

extension RunModel {
  /// This round's card, as the deal shows it: the board it grows into. A Middlegame run's is where its handoff's
  /// replay starts.
  var card: RoundCard {
    let path = Array(introPath.prefix(introPly))
    return introPath.isEmpty
      ? RoundCard(fen: run.fen, lastMove: lastMoveOf(run.played), color: run.color)
      : RoundCard(fen: shownFen, lastMove: lastMoveOf(path), color: run.color)
  }
}

/// Play's round, announced: its card leaves the deck small and flips face up on
/// the round's start position, then grows straight onto the board (`board`) as the
/// rest clears. Plays once, in `length`, then `onDone`; a tap goes straight to the board.
///
/// With `draw`, the deck waits under a finished run instead: a finger pulls the next
/// round's card out along the same path, turning it over as it comes, and a flick up
/// deals it. Let go before its face shows and it goes back; once the face shows, the rest
/// plays by itself and `onDone` follows, as does a tap while it plays. Sideways steps
/// through the game (`steps`); down, at a blunder (`onDown`), drops the deck away and the
/// game goes on. A tap labels every gesture around the deck for a few seconds (`labelsUp`),
/// and a deck left untouched shows one gesture at a time: a finger swipes it, its name under the deck.
struct RoundDeal: View {
  /// The card dealt; with `draw`, the one drawn comes from it instead.
  var card: RoundCard?
  /// The run's board, in this view's space.
  let board: CGRect?
  /// The next round's card, taken when the deck is first touched; nil when there is none.
  var draw: (() -> RoundCard?)? = nil
  var onDone: (() -> Void)? = nil
  /// With the deck under a finished run: swipes step through its game.
  var steps: DeckSteps? = nil
  /// A tip over the deck, until it is tapped or the deck is touched; `onTip` puts it away.
  var tip: String? = nil
  var onTip: () -> Void = {}
  /// Swiping down drops the deck away and keeps playing: only at a blunder.
  var onDown: (() -> Void)? = nil
  /// The gestures are labeled around the deck.
  var labelsUp: Binding<Bool> = .constant(false)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// The card back in use sets the face's rim.
  @Environment(\.cardLook) private var cardLook
  /// How far the card has come from the deck, 0...1, small and face up at 1.
  @State private var dealt = 0.0
  @State private var grown = false
  @State private var drawn: RoundCard?
  /// The drawn card's face has shown: the rest plays by itself.
  @State private var committed = false
  @State private var over = false
  @State private var playing: Task<Void, Never>?
  /// Which way the finger on the deck is going: up to draw, sideways to step, down to keep playing.
  @State private var way: DeckWay?
  /// The deck pulled down, and dropped away once let go far enough.
  @State private var downY: CGFloat = 0
  @State private var dropped = false
  /// The drop's beat before the game goes on: called off if the deck leaves the screen first.
  @State private var dropping: Task<Void, Never>?
  /// Every gesture labeled around the deck, after a tap.
  @State private var compass = false
  @State private var compassCount = 0
  /// Counts touches on the deck: the idle hint starts over after each.
  @State private var touches = 0
  /// The idle hint showing: its gesture, and how far its finger has gone, 0...1.
  @State private var hint: DeckWay?
  @State private var hintGone = 0.0
  /// How long the deck sits untouched before a hint, and how long each hint takes.
  private static let idleSeconds = 4.0, hintSeconds = 1.1, compassSeconds = 3.0
  /// The deck's top card, swiped to the side.
  @State private var swipeX: CGFloat = 0
  /// A card tucking back under the deck after a step, from the side it went to.
  @State private var tuckX: CGFloat?
  @State private var tucks = 0
  private static let swipeRange: CGFloat = 112

  static let deal = 0.5, beat = 0.06, grow = 0.4
  /// The whole announcement, timed from its first frame.
  static var length: Double { deal + beat + grow }
  private static var dealCurve: Animation { .timingCurve(0.5, 0, 0.2, 1, duration: deal) }

  private var shown: RoundCard? { draw == nil ? card : drawn }

  var body: some View {
    GeometryReader { geo in
      let side = min(264, geo.size.width - 126)
      let rest = CGRect(x: (geo.size.width - side) / 2, y: geo.size.height * 0.38 - side / 2, width: side, height: side)
      // The card is drawn at the board's own size and scaled down, so the board inside never relays out
      // (its coordinate labels would fade out and back in) as it grows.
      let full = board?.width ?? side - 24
      let scale = grown ? 1 : (side - 24) / full
      let center = grown ? CGPoint(x: board?.midX ?? rest.midX, y: board?.midY ?? rest.midY) : CGPoint(x: rest.midX, y: rest.midY)
      let inset: CGFloat = grown ? 0 : 12 / scale
      // Low enough to leave room for a finished run's ending: its name, and Show under it.
      let deck = CGPoint(x: geo.size.width / 2, y: geo.size.height - Self.deckFromBottom)
      // Drawn by hand, the finished run shows until the card comes out, and stays hidden
      // until the card is the board: it is the old game's board, not the next one's.
      let cover = draw == nil ? (grown ? 0 : 1) : min(1, dealt * 1.15)
      // Drawn by hand, the header stays: only the old game's board and what is under it go.
      let coverTop = draw == nil ? 0 : max(0, (board?.minY ?? 0) - 48)
      ZStack(alignment: .topLeading) {
        Theme.background.opacity(cover)
          .padding(.top, coverTop)
          .ignoresSafeArea(edges: draw == nil ? .all : [.horizontal, .bottom])
          .allowsHitTesting(false)
        // Once the drawn card has turned over, a tap anywhere goes straight to the board.
        if committed {
          Color.clear.contentShape(Rectangle()).onTapGesture { done() }
        }
        ZStack {
          if let tuckX {
            WelcomeCardBack(radius: 12).frame(width: 106, height: 115).offset(x: tuckX, y: 6)
          }
          ForEach([-6.0, -3, 0], id: \.self) { o in
            WelcomeCardBack(radius: 12).frame(width: 106, height: 115)
              .offset(x: o + (o == 0 ? swipeX : 0), y: -o - (o == 0 ? abs(swipeX) * 0.06 : 0))
              .rotationEffect(.degrees(o == 0 ? Double(swipeX) * 0.1 : 0))
          }
        }
        .contentShape(Rectangle())
        .gesture(pull(from: deck, to: CGPoint(x: rest.midX, y: rest.midY)), including: draw == nil ? .none : .all)
        .accessibilityElement()
        .accessibilityLabel("Next run")
        .accessibilityAddTraits(.isButton)
        .accessibilityHidden(draw == nil)
        .accessibilityAction { if draw != nil { tapped() } }
        .accessibilityActions {
          if onDown != nil { Button("Keep playing") { drop() } }
        }
        .offset(y: downY)
        .opacity(dropped ? 0 : 1)
        .position(deck)
        .opacity(grown ? 0 : 1)
        if draw != nil && !committed && dealt == 0 && !dropped {
          gestureLabels(geo.size, deck)
          if let hint { HintFinger(way: hint, gone: hintGone).position(deck).allowsHitTesting(false) }
        }
        // Hung over the deck's top edge, the width of the screen less its margins.
        Color.clear.frame(width: max(0, geo.size.width - 32), height: 0)
          .tip(text: draw != nil && !committed && dealt == 0 && !compass ? tip : nil, arrow: .down, onDismiss: onTip)
          .position(x: geo.size.width / 2, y: deck.y - 60)
        if let shown {
          face(shown, size: full, inset: inset, scale: scale)
            .modifier(DealFlip(progress: dealt, radius: 29 / scale, thickness: grown ? 0 : (full + 2 * inset) * 0.035))
            .frame(width: full + 2 * inset, height: full + 2 * inset)
            .scaleEffect(scale * (grown ? 1 : 0.4 + 0.2 * dealt))
            .offset(x: (deck.x - rest.midX) * (1 - dealt), y: (deck.y - rest.midY) * (1 - dealt))
            .position(center)
            .allowsHitTesting(false)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
    .task { if draw == nil { await play() } }
    // Left untouched, the deck shows its gestures one at a time.
    .task(id: touches) { if draw != nil { await idleHints() } }
    .onDisappear {
      playing?.cancel()
      dropping?.cancel()
      labelsUp.wrappedValue = false
    }
  }

  /// How far above the bottom the deck sits.
  static let deckFromBottom: CGFloat = 69

  /// The gestures the deck takes now: down only at a blunder, sideways only where the game has a move that way.
  private var ways: [DeckWay] {
    var out: [DeckWay] = []
    if onDown != nil { out.append(.down) }
    out.append(.up)
    if steps?.can(-1) == true { out.append(.left) }
    if steps?.can(1) == true { out.append(.right) }
    return out
  }

  /// Every gesture's name around the deck, after a tap; the idle hint's own under the deck.
  @ViewBuilder private func gestureLabels(_ size: CGSize, _ deck: CGPoint) -> some View {
    let half = CGSize(width: 53, height: 57.5)
    let shown = compass ? ways : []
    let side = max(0, deck.x - half.width - 16)
    ZStack {
      ForEach(shown, id: \.self) { way in
        let label = DeckLabel(text: way.label)
        switch way {
        case .up:
          label.position(x: deck.x, y: deck.y - half.height - 16)
        case .down:
          label.position(x: deck.x, y: deck.y + half.height + 14)
        case .left:
          label.frame(width: side, alignment: .trailing).position(x: 8 + side / 2, y: deck.y)
        case .right:
          label.frame(width: side, alignment: .leading).position(x: size.width - 8 - side / 2, y: deck.y)
        }
      }
    }
    .frame(width: size.width, height: size.height)
    // The idle hint's name always sits under the deck, whichever way it goes.
    .overlay {
      if !compass, let hint {
        DeckLabel(text: hint.label).position(x: deck.x, y: deck.y + half.height + 14)
      }
    }
    .allowsHitTesting(false)
    .transition(.opacity)
    .animation(.easeOut(duration: 0.18), value: compass)
  }

  /// Each gesture in turn, a finger swiping it, until the deck is touched.
  private func idleHints() async {
    var next = 0
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(Self.idleSeconds))
      let all = ways
      guard !Task.isCancelled, !all.isEmpty, !committed, !dropped, !compass, dealt == 0 else { continue }
      hintGone = 0
      withAnimation(.easeOut(duration: 0.15)) { hint = all[next % all.count] }
      if !reduceMotion { withAnimation(.easeInOut(duration: Self.hintSeconds)) { hintGone = 1 } }
      try? await Task.sleep(for: .seconds(Self.hintSeconds + 0.6))
      withAnimation(.easeOut(duration: 0.2)) { hint = nil }
      next += 1
    }
    hint = nil
  }

  /// A touch on the deck: the hint stops and starts over, and the labels go.
  private func touched() {
    touches += 1
    hint = nil
    hideCompass()
  }

  /// A tap: every gesture labeled around the deck, for a few seconds or until the next touch, and the finger swipes
  /// up once to show how the next run is dealt.
  private func showCompass() {
    compassCount += 1
    let count = compassCount
    withAnimation(.easeOut(duration: 0.18)) { compass = true }
    labelsUp.wrappedValue = true
    hintGone = 0
    hint = .up
    if !reduceMotion { withAnimation(.easeInOut(duration: Self.hintSeconds)) { hintGone = 1 } }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(Self.hintSeconds + 0.3))
      if compassCount == count && hint == .up { withAnimation(.easeOut(duration: 0.2)) { hint = nil } }
    }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(Self.compassSeconds))
      if compassCount == count { hideCompass() }
    }
  }

  private func hideCompass() {
    guard compass else { return }
    withAnimation(.easeOut(duration: 0.18)) { compass = false }
    labelsUp.wrappedValue = false
  }

  /// Down far enough, or flicked: the deck drops away and the game goes on.
  private func drop() {
    guard let onDown, !dropped else { return }
    hideCompass()
    if reduceMotion {
      dropped = true
      onDown()
      return
    }
    withAnimation(.easeIn(duration: 0.22)) {
      downY += 260
      dropped = true
    }
    dropping = Task { @MainActor in
      try? await Task.sleep(for: .seconds(0.22))
      guard !Task.isCancelled else { return }
      onDown()
    }
  }

  /// The card: the round's position in the card's frame, the frame and its accent gone once it is the board.
  /// Sizes are in the board's own units, so each is divided by `scale` to look right once scaled down.
  private func face(_ card: RoundCard, size: CGFloat, inset: CGFloat, scale: CGFloat) -> some View {
    BoardView(
      fen: card.fen, orientation: card.color, interactive: false, lastMove: card.lastMove,
      highlights: [:], onMove: { _ in })
      .frame(width: size, height: size)
      .padding(inset)
      .background(RoundedRectangle(cornerRadius: grown ? 4 : 29 / scale).fill(Theme.surface.opacity(grown ? 0 : 1)))
      .overlay(RoundedRectangle(cornerRadius: grown ? 4 : 29 / scale).strokeBorder(SwiftUI.Color(hex: cardLook.back.faceRim).opacity(grown ? 0 : 1), lineWidth: 1.5 / scale))
      .shadow(color: .black.opacity(grown ? 0 : 0.55), radius: 17 / scale, y: 14 / scale)
  }

  /// A finger on the deck. Up, the card follows it along the deal's path, nowhere else, and a quick
  /// flick up deals it. Sideways, the top card follows and the game steps a move that way.
  private func pull(from deck: CGPoint, to rest: CGPoint) -> some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        guard !committed, !over else { return }
        guard !dropped else { return }
        let t = value.translation
        if way == nil {
          guard abs(t.width) + abs(t.height) > 8 else { return }
          if tip != nil { onTip() }
          touched()
          if steps != nil && abs(t.width) > abs(t.height) {
            way = t.width < 0 ? .left : .right
            tucks += 1
          } else {
            way = t.height > 0 && onDown != nil ? .down : .up
          }
        }
        if way == .left || way == .right {
          swipe(t.width)
          return
        }
        if way == .down {
          var still = Transaction()
          still.disablesAnimations = true
          withTransaction(still) { downY = max(0, t.height) * 0.8 }
          return
        }
        guard take() else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { dealt = along(t, deck, rest) }
        // The face is showing: the deal takes over.
        if dealt > 0.5 { commit() }
      }
      .onEnded { value in
        defer { way = nil }
        guard !committed, !over, !dropped else { return }
        switch way {
        case nil:
          // A tap names the deck's gestures; dealing takes a flick up.
          if tip != nil { onTip() }
          touches += 1
          hint = nil
          if compass { hideCompass() } else { showCompass() }
        case .left?, .right?:
          endSwipe(value.translation.width, predicted: value.predictedEndTranslation.width)
        case .down?:
          if value.translation.height >= 30 || value.predictedEndTranslation.height >= 90 {
            drop()
          } else {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { downY = 0 }
          }
        case .up?:
          // Flung up quickly enough to turn over: dealt.
          if along(value.predictedEndTranslation, deck, rest) > 0.5, take() {
            commit()
          } else {
            withAnimation(.easeOut(duration: max(0.12, 0.3 * dealt))) { dealt = 0 }
          }
        }
      }
  }

  /// How far a finger's travel takes the card along the deal's path, 0...1.
  private func along(_ t: CGSize, _ deck: CGPoint, _ rest: CGPoint) -> Double {
    let v = CGSize(width: rest.x - deck.x, height: rest.y - deck.y)
    return min(1, max(0, (t.width * v.width + t.height * v.height) / (v.width * v.width + v.height * v.height)))
  }

  /// The top card follows the finger, and the move with it. With no move that way, it only gives a little.
  private func swipe(_ dx: CGFloat) {
    guard let steps else { return }
    let dir = dx < 0 ? -1 : 1
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) {
      tuckX = nil
      if steps.can(dir) {
        swipeX = CGFloat(dir) * min(56, abs(dx) * 0.5)
        steps.slide(dir, Double(min(1, abs(dx) / Self.swipeRange)))
      } else {
        swipeX = CGFloat(dir) * min(14, abs(dx) * 0.2)
        steps.slide(dir, 0)
      }
    }
  }

  /// Far enough, or flicked: the step is taken and the card tucks back into the deck on that side.
  /// Otherwise everything goes back.
  private func endSwipe(_ dx: CGFloat, predicted: CGFloat) {
    guard let steps else { return }
    let dir = dx < 0 ? -1 : 1
    guard dx != 0, steps.can(dir), abs(dx) >= 36 || abs(predicted) >= 90 else {
      steps.cancel()
      withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { swipeX = 0 }
      return
    }
    steps.step(dir)
    let tuck = tucks
    guard !reduceMotion else {
      swipeX = 0
      return
    }
    withAnimation(.easeOut(duration: 0.09)) { swipeX = CGFloat(dir) * 62 }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(0.09))
      guard tucks == tuck else { return }
      var still = Transaction()
      still.disablesAnimations = true
      withTransaction(still) {
        swipeX = 0
        tuckX = CGFloat(dir) * 62
      }
      withAnimation(.easeOut(duration: 0.2)) { tuckX = -6 }
      try? await Task.sleep(for: .seconds(0.2))
      if tucks == tuck { tuckX = nil }
    }
  }

  /// The next round's card, taken once. With none to deal, straight on.
  private func take() -> Bool {
    if drawn != nil { return true }
    guard let next = draw?() else {
      done()
      return false
    }
    drawn = next
    return true
  }

  private func tapped() {
    if tip != nil { onTip() }
    guard !committed, !over, take() else { return }
    commit()
  }

  private func commit() {
    committed = true
    playing = Task { @MainActor in
      if reduceMotion {
        dealt = 1
      } else {
        let left = Self.deal * (1 - dealt)
        withAnimation(dealt > 0 ? .easeOut(duration: left) : Self.dealCurve) { dealt = 1 }
        try? await Task.sleep(for: .seconds(left + Self.beat))
      }
      await settle()
      try? await Task.sleep(for: .seconds(Self.grow))
      if !Task.isCancelled { done() }
    }
  }

  private func done() {
    guard !over else { return }
    over = true
    playing?.cancel()
    onDone?()
  }

  private func play() async {
    if reduceMotion {
      dealt = 1
    } else {
      withAnimation(Self.dealCurve) { dealt = 1 }
    }
    try? await Task.sleep(for: .seconds(Self.deal + Self.beat))
    await settle()
    try? await Task.sleep(for: .seconds(Self.grow))
    if !Task.isCancelled { onDone?() }
  }

  /// Face up: straight onto the board.
  private func settle() async {
    guard !Task.isCancelled else { return }
    withAnimation(reduceMotion ? .easeOut(duration: Self.grow) : .easeInOut(duration: Self.grow)) { grown = true }
  }
}

/// The card turning over on its way from the deck: face down at 0, face up at 1.
/// Its body is thin copies of its rounded outline between the faces, so side-on it keeps an edge.
private struct DealFlip: ViewModifier, Animatable {
  var progress: Double
  var radius: CGFloat
  var thickness: CGFloat = 0

  nonisolated var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  private static let layers = 7

  func body(content: Content) -> some View {
    let flip = 180 * (1 - progress)
    let side = CGFloat(sin(flip * .pi / 180))
    ZStack {
      if thickness > 0 && side > 0.01 {
        ForEach(0..<Self.layers, id: \.self) { i in
          let depth = thickness * (CGFloat(i) / CGFloat(Self.layers - 1) - 0.5)
          RoundedRectangle(cornerRadius: radius)
            .fill(i % 2 == 0 ? SwiftUI.Color(hex: 0xaab0be) : SwiftUI.Color(hex: 0xc3c8d3))
            .rotation3DEffect(.degrees(flip), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .offset(x: depth * side)
        }
      }
      Group {
        if flip < 90 {
          content
        } else {
          // Seen through the flip, so mirrored back to read the right way round.
          WelcomeCardBack(radius: radius).scaleEffect(x: -1)
        }
      }
      .rotation3DEffect(.degrees(flip), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
      .offset(x: (flip < 90 ? 0.5 : -0.5) * thickness * side)
    }
  }
}

/// A way to swipe the deck, and its name.
enum DeckWay: Hashable {
  case up, down, left, right

  var label: String {
    switch self {
    case .up: "\u{2191} Next run"
    case .down: "\u{2193} Keep playing"
    case .left: "\u{2190} Previous move"
    case .right: "Next move \u{2192}"
    }
  }

  /// Which way a finger goes for it, in points.
  var travel: CGSize {
    switch self {
    case .up: CGSize(width: 0, height: -64)
    case .down: CGSize(width: 0, height: 64)
    case .left: CGSize(width: -64, height: 0)
    case .right: CGSize(width: 64, height: 0)
    }
  }
}

/// A gesture's name beside the deck.
private struct DeckLabel: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
      .lineLimit(1).fixedSize()
      .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
  }
}

/// The idle hint's finger: a soft dot that presses on the deck and swipes the gesture, fading as it goes.
private struct HintFinger: View {
  let way: DeckWay
  /// How far it has gone, 0...1.
  let gone: Double

  var body: some View {
    Circle().fill(SwiftUI.Color.white.opacity(0.85)).frame(width: 26, height: 26)
      .overlay(Circle().strokeBorder(SwiftUI.Color.white, lineWidth: 2).scaleEffect(1.5).opacity(0.4 * (1 - gone)))
      .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
      .offset(x: way.travel.width * gone, y: way.travel.height * gone)
      .opacity(gone < 0.75 ? 1 : (1 - gone) * 4)
  }
}
