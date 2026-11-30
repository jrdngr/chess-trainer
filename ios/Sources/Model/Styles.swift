/// Styles: boards, piece sets, card backs and card icons, each bought on its own
/// in the Pawn Shop and picked on its category's page. The first of each kind is everyone's.

/// What a style changes.
public enum StyleKind: String, Sendable, Codable, CaseIterable {
  case board, pieces, cardBack, cardIcon

  /// The category's name in the Shop.
  public var name: String {
    switch self {
    case .board: "Boards"
    case .pieces: "Pieces"
    case .cardBack: "Card backs"
    case .cardIcon: "Card icons"
    }
  }

  /// The heading over the dearer group, when the kind has one.
  public var fancyHeading: String? {
    switch self {
    case .board: "Textured"
    case .pieces: "Weird"
    case .cardBack, .cardIcon: nil
    }
  }
}

/// One style.
public struct StyleItem: Equatable, Sendable, Identifiable {
  public var id: String
  public var kind: StyleKind
  public var name: String
  /// 0 for the one everyone has.
  public var price: Int
  /// In the dearer group: a textured board or a weird piece set.
  public var fancy: Bool
  public init(_ id: String, _ kind: StyleKind, _ name: String, _ price: Int, fancy: Bool = false) {
    self.id = id
    self.kind = kind
    self.name = name
    self.price = price
    self.fancy = fancy
  }

  /// The part of the id after its kind: "felt" for "board.felt".
  public var key: String { String(id.split(separator: ".").last ?? "") }
}

/// The choice that draws a different style of yours for every run.
public let RANDOM_STYLE = "random"

public let PLAIN_BOARD_PRICE = 1_000
public let TEXTURED_BOARD_PRICE = 2_000
public let NORMAL_PIECES_PRICE = 1_000
public let WEIRD_PIECES_PRICE = 2_000
public let CARD_BACK_PRICE = 1_000
public let CARD_ICON_PRICE = 1_000

/// Every style, the free one of each kind first, in the order the Shop shows them.
public let STYLE_ITEMS: [StyleItem] = {
  func boards(_ names: [String], _ price: Int, fancy: Bool) -> [StyleItem] {
    names.map { StyleItem("board.\($0.lowercased())", .board, $0, price, fancy: fancy) }
  }
  func pieces(_ names: [String], _ price: Int, fancy: Bool) -> [StyleItem] {
    names.map { StyleItem("pieces.\($0.lowercased())", .pieces, $0, price, fancy: fancy) }
  }
  return [StyleItem("board.slate", .board, "Slate", 0)]
    + boards(["Felt", "Ink", "Diagram", "Rosewood", "Graphite"], PLAIN_BOARD_PRICE, fancy: false)
    + boards(["Oak", "Marble", "Linen", "Wash", "Bluestone"], TEXTURED_BOARD_PRICE, fancy: true)
    + [StyleItem("pieces.classic", .pieces, "Classic", 0)]
    + pieces(["Tournament", "Blok", "Pebble", "Arc", "Facet"], NORMAL_PIECES_PRICE, fancy: false)
    + pieces(["Countertop", "Tidepool", "Snackbar", "Haunt", "Encore"], WEIRD_PIECES_PRICE, fancy: true)
    + [StyleItem("back.blue", .cardBack, "Blue", 0)]
    + ["Lattice", "Ivory", "Baize", "Gilt", "Claret", "Slate"].map {
      StyleItem("back.\($0.lowercased())", .cardBack, $0, CARD_BACK_PRICE)
    }
    + [StyleItem("icon.knight", .cardIcon, "Knight", 0)]
    + ["Bishop", "Rook", "King", "Queen", "Pawn", "None"].map {
      StyleItem("icon.\($0.lowercased())", .cardIcon, $0, CARD_ICON_PRICE)
    }
}()

public func styleItem(_ id: String) -> StyleItem? { STYLE_ITEMS.first { $0.id == id } }

public func styleItems(_ kind: StyleKind) -> [StyleItem] { STYLE_ITEMS.filter { $0.kind == kind } }

extension StyleKind {
  /// The style everyone has.
  public var free: StyleItem { STYLE_ITEMS.first { $0.kind == self }! }
}

extension AppState {
  /// Whether a style is yours: the free one, or one bought.
  public func ownsStyle(_ id: String) -> Bool {
    guard let item = styleItem(id) else { return false }
    return item.price == 0 || unlocked.contains(id)
  }

  /// The styles of a kind that are yours, in the Shop's order.
  public func ownedStyles(_ kind: StyleKind) -> [StyleItem] { styleItems(kind).filter { ownsStyle($0.id) } }

  /// What is picked for a kind: a style's id, or `RANDOM_STYLE`.
  public func styleChoice(_ kind: StyleKind) -> String { settings.styles[kind.rawValue] ?? kind.free.id }

  public func styleStatus(_ item: StyleItem) -> ShopStatus {
    if ownsStyle(item.id) { return .owned }
    return pawns >= item.price ? .buyable : .short(item.price - pawns)
  }

  /// Buy a style: its price comes off the balance, and it is put in use. Returns whether it was bought.
  @discardableResult
  public mutating func buyStyle(_ id: String) -> Bool {
    guard let item = styleItem(id), styleStatus(item) == .buyable else { return false }
    pawns -= item.price
    unlocked.insert(id)
    settings.styles[item.kind.rawValue] = id
    logEvent(AppEvent(kind: "buy", count: item.price, picked: id, text: "balance \(pawns)"))
    return true
  }

  /// Pick a style of yours, or Random. Returns whether it was picked.
  @discardableResult
  public mutating func chooseStyle(_ kind: StyleKind, _ id: String) -> Bool {
    if id == RANDOM_STYLE {
      // With one style of a kind there is nothing to draw between.
      guard ownedStyles(kind).count > 1 else { return false }
      settings.styles[kind.rawValue] = RANDOM_STYLE
      drawStyles()
      return true
    }
    guard let item = styleItem(id), item.kind == kind, ownsStyle(id) else { return false }
    settings.styles[kind.rawValue] = id
    return true
  }

  /// The style in use for a kind: the one picked, or under Random this run's draw.
  public func style(_ kind: StyleKind) -> StyleItem {
    let choice = styleChoice(kind)
    let id = choice == RANDOM_STYLE ? drawnStyles[kind.rawValue] ?? kind.free.id : choice
    return styleItem(id).flatMap { ownsStyle($0.id) && $0.kind == kind ? $0 : nil } ?? kind.free
  }

  /// A new run: each kind on Random draws one of your styles, never the one it drew last
  /// when you have two or more.
  public mutating func drawStyles(random: () -> Double = Env.random) {
    for kind in StyleKind.allCases where styleChoice(kind) == RANDOM_STYLE {
      let owned = ownedStyles(kind).map(\.id)
      let last = drawnStyles[kind.rawValue]
      let pool = owned.count > 1 ? owned.filter { $0 != last } : owned
      let pick = min(Int(random() * Double(pool.count)), pool.count - 1)
      drawnStyles[kind.rawValue] = pool[pick]
    }
  }

  /// Styles picked but no longer yours go back to the free ones, and Random with only one left.
  mutating func holdStylesToUnlocks() {
    for (key, id) in settings.styles {
      let random = id == RANDOM_STYLE
      let kind = StyleKind(rawValue: key)
      if kind == nil || (random ? ownedStyles(kind!).count < 2 : !ownsStyle(id) || styleItem(id)?.kind != kind) {
        settings.styles[key] = nil
      }
    }
  }
}

/* ── how each style looks ── */

/// A board's colors, as 0xRRGGBB, and what goes over its squares.
public struct BoardArt: Equatable, Sendable {
  public var light: UInt32
  public var dark: UInt32
  /// The coordinates' color on light and on dark squares: by default the other square's color.
  public var coordOnLight: UInt32?
  public var coordOnDark: UInt32?
  /// How strong the last move's tint is: 0.42 unless the board needs more.
  public var lastAlpha = 0.42
  /// A frame inside the board's edge: color and width in 370ths of the board.
  public var rim: (color: UInt32, width: Double)?
  /// A thin white line inside the edge, at this opacity.
  public var hairline: Double?
  /// Images laid over the squares, under everything else, in order.
  public var layers: [BoardLayer] = []

  public static func == (a: BoardArt, b: BoardArt) -> Bool {
    a.light == b.light && a.dark == b.dark && a.coordOnLight == b.coordOnLight && a.coordOnDark == b.coordOnDark
      && a.lastAlpha == b.lastAlpha && a.rim?.color == b.rim?.color && a.rim?.width == b.rim?.width
      && a.hairline == b.hairline && a.layers == b.layers
  }
}

/// One texture over a board: an image in the app's assets, how it blends, and how strongly.
public struct BoardLayer: Equatable, Sendable {
  public enum Blend: String, Sendable { case normal, multiply, softLight }
  public var image: String
  public var blend: Blend
  public var opacity: Double
  public init(_ image: String, _ blend: Blend, _ opacity: Double) {
    self.image = image
    self.blend = blend
    self.opacity = opacity
  }
}

public let BOARD_ART: [String: BoardArt] = [
  "slate": BoardArt(light: 0xe4e8ef, dark: 0x8290a6),
  "felt": BoardArt(light: 0xedf0e6, dark: 0x6e9277),
  "ink": BoardArt(light: 0xe3e4f7, dark: 0x7b7dc8),
  "diagram": BoardArt(light: 0xf3f1ea, dark: 0xaca598, coordOnLight: 0x8d8576, coordOnDark: 0xf3f1ea,
                      layers: [BoardLayer("board-diagram-0", .normal, 1)]),
  "rosewood": BoardArt(light: 0xf0e6d6, dark: 0x9a6850, lastAlpha: 0.52, rim: (0x3a2a23, 5),
                       layers: [BoardLayer("board-rosewood-0", .normal, 1)]),
  "graphite": BoardArt(light: 0xb3b8c1, dark: 0x737986, coordOnLight: 0x5f6570, coordOnDark: 0xc9cdd4, hairline: 0.16),
  "oak": BoardArt(light: 0xeee3cf, dark: 0xa07a54, lastAlpha: 0.52, layers: [BoardLayer("board-oak-0", .multiply, 0.22)]),
  "marble": BoardArt(light: 0xf0eee9, dark: 0x94887f,
                     layers: [BoardLayer("board-marble-0", .multiply, 0.2), BoardLayer("board-marble-1", .softLight, 0.12)]),
  "linen": BoardArt(light: 0xece8dc, dark: 0x8a8a66, layers: [BoardLayer("board-linen-0", .normal, 1)]),
  "wash": BoardArt(light: 0xf2eee6, dark: 0x9a7a8d,
                   layers: [BoardLayer("board-wash-0", .softLight, 0.3), BoardLayer("board-wash-1", .softLight, 0.35)]),
  "bluestone": BoardArt(light: 0xe2e8e6, dark: 0x56808c,
                        layers: [BoardLayer("board-bluestone-0", .multiply, 0.18), BoardLayer("board-bluestone-1", .softLight, 0.2)]),
]

/// A card back's look, on a 200×218 card.
public struct CardBackArt: Equatable, Sendable {
  /// The fill, top to bottom: one color, or two for a gradient.
  public var fill: [UInt32]
  /// The line inside the edge: color, width and inset.
  public var line: UInt32
  public var lineWidth = 1.5
  public var inset = 8.0
  /// A thinner second line further in, at this opacity: color, width, inset.
  public var innerLine: (color: UInt32, width: Double, inset: Double, opacity: Double)?
  /// A line on the card's very edge.
  public var edge: UInt32?
  /// A panel with a diamond lattice inside the line.
  public var lattice: (panel: UInt32, line: UInt32, lattice: UInt32)?
  /// The icon's color on this back.
  public var icon: UInt32
  /// The rim on a card's face in the deck.
  public var faceRim: UInt32

  public static func == (a: CardBackArt, b: CardBackArt) -> Bool {
    a.fill == b.fill && a.line == b.line && a.lineWidth == b.lineWidth && a.inset == b.inset
      && a.innerLine?.color == b.innerLine?.color && a.edge == b.edge && a.lattice?.panel == b.lattice?.panel
      && a.icon == b.icon && a.faceRim == b.faceRim
  }
}

public let CARD_BACK_ART: [String: CardBackArt] = [
  "blue": CardBackArt(fill: [0x4fb3ff], line: 0x0e0e2a, inset: 6, icon: 0x0e0e2a, faceRim: 0x8a8cff),
  "lattice": CardBackArt(fill: [0x5557dc], line: 0x9395fb, lineWidth: 1.4, inset: 14,
                         lattice: (0x4a4cd2, 0x9395fb, 0x6668e6), icon: 0xf5f5f7, faceRim: 0x8a8cff),
  "ivory": CardBackArt(fill: [0xe9ecf2], line: 0x8492ab, lineWidth: 1.6, innerLine: (0x8492ab, 0.8, 13, 0.7),
                       icon: 0x5d6a84, faceRim: 0xe4e8ef),
  "baize": CardBackArt(fill: [0x1d6a4d, 0x155540], line: 0xe9dfc4, icon: 0xe9dfc4, faceRim: 0xe9dfc4),
  "gilt": CardBackArt(fill: [0x141317], line: 0xfbbf24, inset: 9, edge: 0x34313a, icon: 0xfbbf24, faceRim: 0xfbbf24),
  "claret": CardBackArt(fill: [0x6a2238, 0x541a2c], line: 0xf0bfca, icon: 0xf0bfca, faceRim: 0xf0bfca),
  "slate": CardBackArt(fill: [0x8b99b2, 0x7786a0], line: 0xe9ecf2, icon: 0xeef0f5, faceRim: 0x8492ab),
]

/// A card icon: a piece's shape, its width on a 200-wide card, and how far it sits below
/// center (negative is up), in the card's units. None has no shape.
public struct CardIconArt: Equatable, Sendable {
  public enum Shape: String, Sendable { case knight, bishop, rook, queen, pawn, cardKing }
  public var shape: Shape?
  public var width: Double
  public var nudge: Double
}

public let CARD_ICON_ART: [String: CardIconArt] = [
  "knight": CardIconArt(shape: .knight, width: 92, nudge: 0),
  "bishop": CardIconArt(shape: .bishop, width: 98, nudge: 0),
  "rook": CardIconArt(shape: .rook, width: 96, nudge: -4),
  // The app's king reads as a heart this small: the cards draw their own.
  "king": CardIconArt(shape: .cardKing, width: 96, nudge: 2),
  "queen": CardIconArt(shape: .queen, width: 94, nudge: 1),
  "pawn": CardIconArt(shape: .pawn, width: 94, nudge: -5),
  "none": CardIconArt(shape: nil, width: 0, nudge: 0),
]

extension AppState {
  public var boardArt: BoardArt { BOARD_ART[style(.board).key] ?? BOARD_ART["slate"]! }
  /// The piece set in use: nil for the app's own pieces.
  public var pieceArt: [String: [PiecePart]]? { PieceArt.sets[style(.pieces).key] }
  public var cardBackArt: CardBackArt { CARD_BACK_ART[style(.cardBack).key] ?? CARD_BACK_ART["blue"]! }
  public var cardIconArt: CardIconArt { CARD_ICON_ART[style(.cardIcon).key] ?? CARD_ICON_ART["knight"]! }
}
