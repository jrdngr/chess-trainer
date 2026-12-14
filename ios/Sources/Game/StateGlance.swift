import Model

/// What screens read of the state on almost every redraw during play: the look of the board and
/// cards, the pawn rate, the lenses owned and a few settings. The store changes it only when one
/// of these does, so a pawn earned or an event logged doesn't redraw what reads only these.
public struct StateGlance: Equatable, Sendable {
  public var seenIntro = false
  public var onboarded = false
  public var boardArt = BOARD_ART["slate"]!
  /// The Shop piece set's key; none for the app's own pieces.
  public var pieceSet: String?
  public var coordinates = true
  public var cardBack = CARD_BACK_ART["blue"]!
  public var cardIcon = CARD_ICON_ART["knight"]!
  public var pawnRate = 1
  public var lensParts = LensParts([])
  public var seenDeckTip = false
  public var hapticFeedback = true
  public var openingNames = OpeningNames.family
  private var unlocked: Set<String> = []

  public init() {}

  init(_ state: AppState) {
    seenIntro = state.settings.seenIntro
    onboarded = state.settings.onboarded
    boardArt = state.boardArt
    let pieces = state.style(.pieces).key
    pieceSet = PieceArt.sets[pieces] == nil ? nil : pieces
    coordinates = state.settings.showCoordinates
    cardBack = state.cardBackArt
    cardIcon = state.cardIconArt
    pawnRate = state.pawnRate
    lensParts = state.lensParts
    seenDeckTip = state.settings.seenDeckTip
    hapticFeedback = state.settings.hapticFeedback
    openingNames = state.settings.openingNames
    unlocked = state.unlocked
  }

  /// The Shop piece set's drawings; nil for the app's own pieces.
  public var pieceArt: [String: [PiecePart]]? { pieceSet.flatMap { PieceArt.sets[$0] } }

  public func owns(_ feature: ShopFeature) -> Bool { unlocked.contains(feature.rawValue) }

  public func owns(lens kind: LensKind) -> Bool { owns(.lens(kind)) }
}
