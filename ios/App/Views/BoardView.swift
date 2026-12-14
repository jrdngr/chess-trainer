import ChessCore
import Game
import Model
import SwiftUI

/// An arrow drawn over the board.
struct BoardArrow: Equatable {
  var from: String
  var to: String
  var color: SwiftUI.Color
  /// Growth's nudge toward or away from your patterns: a band of this color
  /// keeps flowing along the arrow toward its tip.
  var tone: SwiftUI.Color? = nil
  /// Drawn over the pieces: a threat that has to read even across the pieces in its way.
  var over = false
}

/// The legal moves of the positions boards last asked about: a board redraws many times on one
/// position (every frame of a swipe through a finished game, say), and each would list them again.
@MainActor
enum LegalMovesMemo {
  private static var kept: [(fen: String, moves: [LegalMove])] = []

  static func of(_ fen: String) -> [LegalMove] {
    if let hit = kept.first(where: { $0.fen == fen }) { return hit.moves }
    let moves = legalMoves(fen)
    kept.insert((fen, moves), at: 0)
    if kept.count > 4 { kept.removeLast() }
    return moves
  }
}

/// The board: tap a piece, then a square. Moves are only offered to `movable`'s side.
struct BoardView: View {
  var fen: String
  var orientation: ChessCore.Color
  var interactive: Bool
  var lastMove: (from: String, to: String)?
  var highlights: [String: SwiftUI.Color] = [:]
  var arrows: [BoardArrow] = []
  var glow: Glow?
  var pop: Pop?
  /// Which popup `pop` is: a new one floats up, the same one doesn't start over when the board moves.
  var popId = 0
  /// Nil follows the setting.
  var coordinates: Bool?
  @Environment(\.boardLook) private var look
  /// What a held lens draws over the position.
  var marks: LensMarks?
  /// Either side may move, not only `orientation`'s: the browsers, the board builder and Analysis.
  var bothSides = false
  /// Only these moves, by SAN, may be played: Growth's answers at a hole.
  var allowed: [String]? = nil
  /// A move part of the way along, as a swipe through a finished game has it.
  var slide: BoardSlide? = nil
  /// With no legal move on the board, a red glow on the stuck king's square: checkmate or stalemate in analysis.
  var stuckKing = false
  /// A king glowing red as at checkmate: the one a blunder lets be mated.
  var glowKing: String? = nil
  var onMove: (LegalMove) -> Void
  /// A legal move `allowed` held back.
  var onRefused: (() -> Void)? = nil

  @State private var selected: String?
  /// A pawn's move to the last rank, waiting for the piece it becomes.
  @State private var promoting: [LegalMove] = []
  @State private var tracker = PieceTracker()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var light: SwiftUI.Color { SwiftUI.Color(hex: look.art.light) }
  private var dark: SwiftUI.Color { SwiftUI.Color(hex: look.art.dark) }
  private var lastTint: SwiftUI.Color { SwiftUI.Color(red: 1, green: 214 / 255, blue: 90 / 255).opacity(look.art.lastAlpha) }
  private static let selectedTint = SwiftUI.Color(red: 1, green: 214 / 255, blue: 90 / 255).opacity(0.55)

  var body: some View {
    GeometryReader { geo in
      let size = min(geo.size.width, geo.size.height)
      let cell = size / 8
      let pieces = Dictionary(piecesFromFen(fen).map { ($0.square, $0) }, uniquingKeysWith: { a, _ in a })
      let targets = selected.map { from in playable.filter { $0.from == from }.map(\.to) } ?? []
      ZStack(alignment: .topLeading) {
        // The squares, then the board's texture over them, under everything else.
        Canvas { context, _ in
          for i in 0..<64 {
            let col = i % 8, row = i / 8
            let rect = CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
            context.fill(Path(rect), with: .color((col + row) % 2 == 0 ? light : dark))
          }
        }
        .frame(width: size, height: size)
        BoardTexture(art: look.art, size: size)
        ForEach(0..<64, id: \.self) { i in
          let square = squareAt(i)
          let (col, row) = position(square)
          let isLight = (col + row) % 2 == 0
          ZStack {
            Rectangle().fill(SwiftUI.Color.clear).contentShape(Rectangle())
            if let tint = highlights[square] {
              Rectangle().fill(tint.opacity(0.45))
            } else if square == selected {
              Rectangle().fill(Self.selectedTint)
            } else if let last = lastMove, last.from == square || last.to == square {
              Rectangle().fill(lastTint)
            }
            if coordinates ?? look.coordinates { coordinateLabels(square, col: col, row: row, onLight: isLight, cell: cell) }
          }
          .frame(width: cell, height: cell)
          .offset(x: CGFloat(col) * cell, y: CGFloat(row) * cell)
          .onTapGesture { tap(square, pieces) }
        }
        if let king = glowKing ?? (stuckKing ? stuckKingSquare(pieces) : nil) {
          let (col, row) = position(king)
          StuckKingGlow(cell: cell)
            .offset(x: CGFloat(col) * cell, y: CGFloat(row) * cell)
        }
        if let marks { LensUnderView(marks: marks, cell: cell, position: position) }
        // Under the pieces: an arrow never hides what it points at.
        ArrowsView(arrows: arrows.filter { !$0.over }, cell: cell, position: position).allowsHitTesting(false)
        let ids = tracker.ids(fen, pieces)
        let tints = LensColors.pieceTints(marks)
        let sliding = slide.map { $0.motion(pieces) }
        // A capture taken back comes in again under the piece that made it.
        if let back = sliding?.returning {
          PieceView(piece: back, size: cell * 0.78)
            .frame(width: cell, height: cell)
            .offset(x: CGFloat(position(back.square).col) * cell, y: CGFloat(position(back.square).row) * cell)
            .opacity(sliding?.amount ?? 0)
            .allowsHitTesting(false)
        }
        ForEach(pieces.keys.sorted().map { (id: ids[$0] ?? 0, square: $0) }, id: \.id) { placed in
          let piece = pieces[placed.square]!
          let target = sliding?.moving[placed.square]
          let shift = target.map { t -> CGSize in
            let a = position(placed.square), b = position(t), k = sliding?.amount ?? 0
            return CGSize(width: CGFloat(b.col - a.col) * cell * k, height: CGFloat(b.row - a.row) * cell * k)
          } ?? .zero
          PlacedPiece(id: placed.id, square: placed.square, piece: piece, cell: cell, position: position(placed.square),
                      tint: tints[placed.square], ghost: marks.map { $0.focus.map { !$0.contains(placed.square) } ?? ($0.ghost == true && piece.type != .p) } ?? false,
                      shift: shift, fade: sliding?.fading == placed.square ? 1 - (sliding?.amount ?? 0) : 1)
            .zIndex(target != nil ? 1 : 0)
        }
        .animation(reduceMotion ? nil : Motion.slide(0.16), value: fen)
        // Over the pieces, so a capture's dot shows on the piece it takes; a light rim keeps it seen on a dark piece.
        ForEach(Set(targets).sorted(), id: \.self) { square in
          let (col, row) = position(square)
          Circle().fill(SwiftUI.Color.black.opacity(0.22))
            .overlay { if pieces[square] != nil { Circle().stroke(SwiftUI.Color.white.opacity(0.7), lineWidth: 1.5) } }
            .frame(width: cell * 0.3, height: cell * 0.3)
            .frame(width: cell, height: cell)
            .offset(x: CGFloat(col) * cell, y: CGFloat(row) * cell)
            .allowsHitTesting(false)
        }
        if let marks { LensOverView(marks: marks, cell: cell, position: position) }
        ArrowsView(arrows: arrows.filter(\.over), cell: cell, position: position).allowsHitTesting(false)
        if !promoting.isEmpty { promotionPicker(cell: cell) }
        if let pop {
          PopView(pop: pop)
            .modifier(MoveScoreFloat())
            .id(popId)
            .position(x: (CGFloat(position(pop.square).col) + 0.5) * cell, y: (CGFloat(position(pop.square).row) + 0.1) * cell)
            .allowsHitTesting(false)
        }
      }
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: size * 0.03))
      .overlay(glowBorder)
    }
    .aspectRatio(1, contentMode: .fit)
    .onChange(of: fen) {
      selected = nil
      promoting = []
    }
  }

  /// The pieces a pawn can become, as keys down its file from the promotion square over a dimmed
  /// board: queen on the square itself. A tap anywhere else takes the move back.
  @ViewBuilder private func promotionPicker(cell: CGFloat) -> some View {
    let to = position(promoting[0].to)
    let step = to.row == 0 ? 1 : -1
    let color = fenTurn(fen)
    let lip = KeyKind.primary.lip
    ZStack(alignment: .topLeading) {
      Rectangle().fill(SwiftUI.Color.black.opacity(0.5))
        .contentShape(Rectangle())
        .onTapGesture {
          promoting = []
          selected = nil
        }
      ForEach(Array(promoting.enumerated()), id: \.offset) { index, move in
        Button {
          promoting = []
          selected = nil
          onMove(move)
        } label: {
          PieceView(piece: BoardPiece(square: move.to, type: move.promotion!, color: color), size: cell * 0.74, outlined: true)
            .frame(width: cell - 4, height: cell - 4 - lip)
        }
        .buttonStyle(PromotionKeyStyle())
        .offset(x: CGFloat(to.col) * cell + 2, y: CGFloat(to.row + step * index) * cell + 2)
      }
    }
  }

  /// The side to move's king when it has no legal move.
  private func stuckKingSquare(_ pieces: [String: BoardPiece]) -> String? {
    guard LegalMovesMemo.of(fen).isEmpty else { return nil }
    let turn = fenTurn(fen)
    return pieces.values.first { $0.type == .k && $0.color == turn }?.square
  }

  @ViewBuilder private var glowBorder: some View {
    if let glow {
      let color: SwiftUI.Color = glow.tone == .green ? Theme.good : glow.tone == .yellow ? Theme.warn : Theme.bad
      RoundedRectangle(cornerRadius: 2)
        .stroke(color.opacity(0.35 + 0.55 * glow.strength), lineWidth: 3 + 5 * glow.strength)
        .blur(radius: 2)
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: glow)
        // Gone at once, so a moment's found pulse never lands on its fading glow.
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
    }
  }

  /// Rank numbers down the left edge and file letters along the bottom, in the other square's color
  /// unless the board names its own.
  @ViewBuilder private func coordinateLabels(_ square: String, col: Int, row: Int, onLight: Bool, cell: CGFloat) -> some View {
    let ink = SwiftUI.Color(hex: (onLight ? look.art.coordOnLight : look.art.coordOnDark) ?? (onLight ? look.art.dark : look.art.light))
    ZStack {
      if col == 0 {
        Text(String(square.last!)).font(.system(size: cell * 0.2, weight: .semibold)).foregroundStyle(ink)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(cell * 0.05)
      }
      if row == 7 {
        Text(String(square.first!)).font(.system(size: cell * 0.2, weight: .semibold)).foregroundStyle(ink)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(cell * 0.05)
      }
    }
    .allowsHitTesting(false)
  }

  /// The legal moves, held to `allowed` when it is set.
  private var playable: [LegalMove] {
    let moves = LegalMovesMemo.of(fen)
    guard let allowed else { return moves }
    return moves.filter { allowed.contains($0.san) }
  }

  private func squareAt(_ i: Int) -> String {
    let file = i % 8, rank = i / 8
    return String(UnicodeScalar(UInt8(97 + file))) + String(rank + 1)
  }

  private func position(_ square: String) -> (col: Int, row: Int) {
    let u = Array(square.utf8)
    let file = Int(u[0]) - 97, rank = Int(u[1]) - 49
    return orientation == .w ? (file, 7 - rank) : (7 - file, rank)
  }

  private func tap(_ square: String, _ pieces: [String: BoardPiece]) {
    guard interactive else { return }
    let turn = fenTurn(fen)
    if let from = selected {
      let choices = promotionChoices(playable, from: from, to: square)
      if choices.count > 1 {
        promoting = choices
        return
      }
      if let move = choices.first ?? playable.first(where: { $0.from == from && $0.to == square }) {
        selected = nil
        onMove(move)
        return
      }
      if allowed != nil, legalMoves(fen).contains(where: { $0.from == from && $0.to == square }) {
        selected = nil
        onRefused?()
        return
      }
    }
    if let piece = pieces[square], piece.color == turn, bothSides || piece.color == orientation {
      selected = square == selected ? nil : square
    } else {
      selected = nil
    }
  }
}

/// A promotion key: the indigo key, the piece its label.
private struct PromotionKeyStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.key(.primary, radius: 8, pressed: configuration.isPressed)
  }
}

/// A piece, drawn with the app's own shapes.
struct PieceView: View {
  var piece: BoardPiece
  var size: CGFloat
  /// A black piece edged in white, to read on the dark background off the board.
  var outlined = false
  /// A lens's color laid over the piece's own, light on White's pieces and dark on Black's.
  var tint: SwiftUI.Color? = nil

  private static let shapes: [PieceType: String] = [
    .p: PieceShapes.p, .n: PieceShapes.n, .b: PieceShapes.b, .r: PieceShapes.r, .q: PieceShapes.q, .k: PieceShapes.k,
  ]

  @Environment(\.boardLook) private var look

  /// The part of the 45×45 grid the piece's ink covers, strokes included.
  static func inkBounds(_ piece: BoardPiece, in set: [String: [PiecePart]]?) -> CGRect {
    if let parts = set?[piece.color.rawValue + piece.type.rawValue.uppercased()] {
      return parts.reduce(CGRect.null) { box, part in
        let half = part.stroke == nil ? 0 : CGFloat(part.width) / 2
        return box.union(SVGPath.parse(part.d).boundingRect.insetBy(dx: -half, dy: -half))
      }
    }
    var box = SVGPath.parse(shapes[piece.type]!).boundingRect.insetBy(dx: -0.75, dy: -0.75)
    if piece.type == .k { box = box.union(SVGPath.parse(PieceShapes.kingCross).boundingRect.insetBy(dx: -1.1, dy: -1.1)) }
    return box
  }

  var body: some View {
    Group {
      if let parts = look.pieces?[piece.color.rawValue + piece.type.rawValue.uppercased()] {
        art(parts)
      } else {
        classic
      }
    }
    .frame(width: size, height: size)
    .shadow(color: .black.opacity(0.42), radius: 1.5 * size / 45, y: size / 45)
  }

  /// A Shop piece set's piece: its parts in order, a lens's tint over the filled ones.
  private func art(_ parts: [PiecePart]) -> some View {
    let white = piece.color == .w
    let edged = outlined && !white
    return ZStack {
      ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
        if let fill = part.fill { SVGPath(d: part.d).fill(SwiftUI.Color(hex: fill)) }
        if let stroke = part.stroke {
          SVGPath(d: part.d).stroke(
            SwiftUI.Color(hex: stroke),
            style: StrokeStyle(lineWidth: part.width * size / 45, lineCap: part.round ? .round : .butt, lineJoin: part.round ? .round : .miter))
        }
      }
      if let tint {
        ForEach(Array(parts.enumerated()).filter { $0.element.fill != nil }, id: \.offset) { _, part in
          SVGPath(d: part.d).fill(tint.opacity(white ? 0.45 : 0.55))
        }
      }
      if edged, let outline = parts.first {
        SVGPath(d: outline.d).stroke(SwiftUI.Color(hex: 0xf2f4f8), style: StrokeStyle(lineWidth: 1.8 * size / 45, lineCap: .round, lineJoin: .round))
      }
    }
  }

  /// The app's own pieces.
  private var classic: some View {
    let white = piece.color == .w
    let fill = SwiftUI.Color(hex: white ? 0xf6f8fb : 0x20262f)
    let stroke = SwiftUI.Color(hex: white ? 0x2b3441 : 0x05080c)
    let edged = outlined && !white
    let line = StrokeStyle(lineWidth: (edged ? 1.8 : 1.5) * size / 45, lineCap: .round, lineJoin: .round)
    return ZStack {
      SVGPath(d: Self.shapes[piece.type]!).fill(fill)
      if let tint { SVGPath(d: Self.shapes[piece.type]!).fill(tint.opacity(white ? 0.6 : 0.7)) }
      SVGPath(d: Self.shapes[piece.type]!).stroke(edged ? SwiftUI.Color(hex: 0xf2f4f8) : stroke, style: line)
      if piece.type == .k {
        SVGPath(d: PieceShapes.kingCross).stroke(stroke, style: StrokeStyle(lineWidth: 2.2 * size / 45, lineCap: .round))
      }
      if piece.type == .b {
        SVGPath(d: PieceShapes.bishopMark).stroke(stroke, style: StrokeStyle(lineWidth: 1.4 * size / 45, lineCap: .round))
      }
      if piece.type == .n {
        Circle().fill(white ? stroke : SwiftUI.Color(hex: 0x8d97a5))
          .frame(width: 2.2 * size / 45, height: 2.2 * size / 45)
          .position(x: 14.3 * size / 45, y: 20.2 * size / 45)
      }
    }
    .frame(width: size, height: size)
  }
}

/// One piece on its square. Keyed by the piece, not the square, so a move
/// slides it.
private struct PlacedPiece: View {
  let id: Int
  let square: String
  let piece: BoardPiece
  let cell: CGFloat
  let position: (col: Int, row: Int)
  /// A lens's word on the piece, as its color.
  let tint: SwiftUI.Color?
  let ghost: Bool
  /// Part of the way to another square, under a swipe.
  var shift: CGSize = .zero
  var fade: Double = 1

  var body: some View {
    PieceView(piece: piece, size: cell * 0.78, tint: tint)
      .opacity((ghost ? 0.18 : 1) * fade)
      .frame(width: cell, height: cell)
      .offset(x: CGFloat(position.col) * cell + shift.width, y: CGFloat(position.row) * cell + shift.height)
      .allowsHitTesting(false)
  }
}

/// Arrows over the board. A disc under the piece a run of arrows starts from, a dark
/// edge under each so it reads on light and dark squares, every shaft before
/// any head. A toned arrow carries a band of its tone flowing toward the tip.
struct ArrowsView: View {
  var arrows: [BoardArrow]
  var cell: CGFloat
  var position: (String) -> (col: Int, row: Int)
  /// The disc under where a run of arrows starts; a lens's arrows have none.
  var origins = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Widths in squares.
  static let width: CGFloat = 0.13
  static let edge: CGFloat = 0.025
  static let ink = SwiftUI.Color(red: 10 / 255, green: 12 / 255, blue: 20 / 255).opacity(0.7)
  /// One trip of the tone's band from the piece to past the tip.
  static let flowSeconds = 1.8
  /// The gradient's period, in lengths of the arrow, so one band is on it at a time.
  static let flowSpan: CGFloat = 1.2

  var body: some View {
    let toned = arrows.contains { $0.tone != nil }
    TimelineView(.animation(paused: !toned || reduceMotion)) { timeline in
      // Still, the band rests on the head.
      let phase = reduceMotion ? 1 / 3 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.flowSeconds) / Self.flowSeconds
      Canvas { context, _ in draw(&context, phase: CGFloat(phase)) }
    }
  }

  private func draw(_ context: inout GraphicsContext, phase: CGFloat) {
    let drawn = arrows.map { shape(center($0.from), center($0.to)) }
    // Where a run of arrows starts: a disc under the piece that moves first.
    for (arrow, d) in zip(arrows, drawn) where origins && !arrows.contains(where: { $0.to == arrow.from }) {
      let r = cell * 0.4
      let disc = Path(ellipseIn: CGRect(x: d.from.x - r, y: d.from.y - r, width: 2 * r, height: 2 * r))
      var faint = context
      faint.opacity = 0.45
      faint.fill(disc, with: .color(arrow.color))
      faint.stroke(disc, with: .color(Self.ink), lineWidth: cell * Self.edge)
    }
    for (_, d) in zip(arrows, drawn) {
      context.stroke(d.shaft, with: .color(Self.ink),
                     style: StrokeStyle(lineWidth: cell * (Self.width + Self.edge * 2), lineCap: .round))
    }
    let paints = zip(arrows, drawn).map { arrow, d in paint(arrow, d, phase: phase) }
    for (paint, d) in zip(paints, drawn) {
      context.stroke(d.shaft, with: paint, style: StrokeStyle(lineWidth: cell * Self.width, lineCap: .round))
    }
    for (paint, d) in zip(paints, drawn) {
      context.stroke(d.head, with: .color(Self.ink), style: StrokeStyle(lineWidth: cell * Self.edge * 2, lineJoin: .round))
      context.fill(d.head, with: paint)
    }
  }

  /// The arrow's own color, or for a toned arrow a repeating gradient that
  /// slides from the piece toward the tip: own color, a band of the tone, own color.
  private func paint(_ arrow: BoardArrow, _ d: (from: CGPoint, tip: CGPoint, shaft: Path, head: Path), phase: CGFloat) -> GraphicsContext.Shading {
    guard let tone = arrow.tone else { return .color(arrow.color) }
    let dx = d.tip.x - d.from.x, dy = d.tip.y - d.from.y
    let span = Self.flowSpan
    let start = CGPoint(x: d.from.x + dx * span * phase, y: d.from.y + dy * span * phase)
    let end = CGPoint(x: start.x + dx * span, y: start.y + dy * span)
    let gradient = Gradient(stops: [
      .init(color: arrow.color, location: 0), .init(color: arrow.color, location: 0.3),
      .init(color: tone, location: 0.5),
      .init(color: arrow.color, location: 0.7), .init(color: arrow.color, location: 1),
    ])
    return .linearGradient(gradient, startPoint: start, endPoint: end, options: .repeat)
  }

  /// The head is three stroke widths long, its tip a little past the target's
  /// centre; the shaft stops at the head's base, its round cap just reaching it.
  private func shape(_ from: CGPoint, _ to: CGPoint) -> (from: CGPoint, tip: CGPoint, shaft: Path, head: Path) {
    let w = Self.width * cell
    let dx = to.x - from.x, dy = to.y - from.y
    let len = max(hypot(dx, dy), 1)
    let ux = dx / len, uy = dy / len
    let tip = CGPoint(x: to.x + ux * w * 1.4, y: to.y + uy * w * 1.4)
    let base = CGPoint(x: tip.x - ux * w * 3, y: tip.y - uy * w * 3)
    let half = w * 1.5
    var head = Path()
    head.move(to: tip)
    head.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
    head.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
    head.closeSubpath()
    let back = w / 2 - 0.01 * cell
    var shaft = Path()
    shaft.move(to: from)
    shaft.addLine(to: CGPoint(x: base.x - ux * back, y: base.y - uy * back))
    return (from, tip, shaft, head)
  }

  private func center(_ square: String) -> CGPoint {
    let p = position(square)
    return CGPoint(x: (CGFloat(p.col) + 0.5) * cell, y: (CGFloat(p.row) + 0.5) * cell)
  }
}

/// A move's popup over its square: a prepared or common move's tick, or what a move cost.
struct PopView: View {
  var pop: Pop

  var body: some View {
    let tone: SwiftUI.Color = pop.tone == .up ? Theme.good : pop.tone == .slight ? Theme.warn : Theme.bad
    plain(tone)
  }

  private func plain(_ tone: SwiftUI.Color) -> some View {
    HStack(spacing: 3) {
      if pop.found { Text("\u{2713}").foregroundStyle(pop.book ? Theme.book : tone) }
      // A ✓ stands alone: no time, no word.
      if !pop.text.isEmpty { Text(pop.text).foregroundStyle(tone) }
    }
    .font(.system(size: 13, weight: .bold).monospacedDigit())
    .padding(.horizontal, 6)
    .padding(.vertical, 2)
    .background(Capsule().fill(Theme.background.opacity(0.85)))
  }
}

/// How boards look: the board and piece set in use, and from the settings whether coordinates show.
struct BoardLook: Equatable {
  var art = BOARD_ART["slate"]!
  /// A Shop piece set's key, or nil for the app's own pieces.
  var pieceSet: String? = nil
  var coordinates = true

  /// The Shop piece set's drawings, or nil for the app's own pieces.
  var pieces: [String: [PiecePart]]? { pieceSet.flatMap { PieceArt.sets[$0] } }
}

extension EnvironmentValues {
  @Entry var boardLook = BoardLook()
}

/// What a board style lays over its squares: its textures, then a rim or a hairline inside the edge.
struct BoardTexture: View {
  var art: BoardArt
  var size: CGFloat

  var body: some View {
    ZStack {
      ForEach(Array(art.layers.enumerated()), id: \.offset) { _, layer in
        Image(layer.image).resizable().interpolation(.high)
          .blendMode(layer.blend.mode)
          .opacity(layer.opacity)
      }
      if let rim = art.rim {
        Rectangle().strokeBorder(SwiftUI.Color(hex: rim.color), lineWidth: size * rim.width / 370)
      }
      if let hairline = art.hairline {
        RoundedRectangle(cornerRadius: size * 0.03).strokeBorder(SwiftUI.Color.white.opacity(hairline), lineWidth: 1)
      }
    }
    .frame(width: size, height: size)
    .allowsHitTesting(false)
  }
}

extension BoardLayer.Blend {
  var mode: BlendMode {
    switch self {
    case .normal: .normal
    case .multiply: .multiply
    case .softLight: .softLight
    }
  }
}

/// A move part of the way along: forward from the board's position, or (`back`) the move
/// that led to it being taken back. `before` is the position the move was played from.
/// `progress` runs 0...1, and the pieces follow it on an S curve.
struct BoardSlide: Equatable {
  var move: LegalMove
  var before: String
  var back: Bool
  var progress: Double

  /// Where each moving piece is headed, the capture fading out, the one taken back, and how far along.
  func motion(_ pieces: [String: BoardPiece]) -> (moving: [String: String], fading: String?, returning: BoardPiece?, amount: Double) {
    let amount = (1 - cos(Double.pi * min(1, max(0, progress)))) / 2
    let from = move.from, to = move.to
    var moving: [String: String] = back ? [to: from] : [from: to]
    // Castling: the rook comes along.
    if move.piece == .k, abs(Int(from.utf8.first!) - Int(to.utf8.first!)) == 2 {
      let rank = String(from.last!)
      let rook = to.first == "g" ? ("h" + rank, "f" + rank) : ("a" + rank, "d" + rank)
      if back { moving[rook.1] = rook.0 } else { moving[rook.0] = rook.1 }
    }
    guard let captured = move.captured else { return (moving, nil, nil, amount) }
    // En passant takes a pawn beside the square moved to, which was empty.
    let enPassant = move.piece == .p && !piecesFromFen(before).contains { $0.square == to }
    let square = enPassant ? String(to.first!) + String(from.last!) : to
    if back {
      let mover = fenTurn(before)
      return (moving, nil, BoardPiece(square: square, type: captured, color: mover.other), amount)
    }
    return (moving, square, nil, amount)
  }
}

/// A red glow filling a king's square, multiplied into the square so the piece on it stays dark.
private struct StuckKingGlow: View {
  let cell: CGFloat
  var body: some View {
    RadialGradient(
      gradient: Gradient(stops: [
        .init(color: Theme.bad, location: 0), .init(color: Theme.bad, location: 0.44), .init(color: Theme.bad.opacity(0), location: 1),
      ]),
      center: .center, startRadius: 0, endRadius: cell * 0.64)
      .frame(width: cell, height: cell)
      .clipped()
      .blendMode(.multiply)
      .allowsHitTesting(false)
  }
}
