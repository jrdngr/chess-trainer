import Model
import Testing

@Suite("docs/rules/styles.md") struct StylesRules {
  /// Rule 1: the styles, their prices, one free per kind, and none in Playbook Pro.
  @Test func pricesAndFreeStyles() {
    func priced(_ kind: StyleKind) -> [String: Int] {
      Dictionary(uniqueKeysWithValues: styleItems(kind).map { ($0.name, $0.price) })
    }
    #expect(priced(.board) == [
      "Slate": 0, "Felt": 1_000, "Ink": 1_000, "Diagram": 1_000, "Rosewood": 1_000, "Graphite": 1_000,
      "Oak": 2_000, "Marble": 2_000, "Linen": 2_000, "Wash": 2_000, "Bluestone": 2_000,
    ])
    #expect(priced(.pieces) == [
      "Classic": 0, "Tournament": 1_000, "Blok": 1_000, "Pebble": 1_000, "Arc": 1_000, "Facet": 1_000,
      "Countertop": 2_000, "Tidepool": 2_000, "Snackbar": 2_000, "Haunt": 2_000, "Encore": 2_000,
    ])
    #expect(priced(.cardBack) == [
      "Blue": 0, "Lattice": 1_000, "Ivory": 1_000, "Baize": 1_000, "Gilt": 1_000, "Claret": 1_000, "Slate": 1_000,
    ])
    #expect(priced(.cardIcon) == [
      "Knight": 0, "Bishop": 1_000, "Rook": 1_000, "King": 1_000, "Queen": 1_000, "Pawn": 1_000, "None": 1_000,
    ])
    let s = AppState()
    for kind in StyleKind.allCases {
      #expect(s.ownedStyles(kind).map(\.id) == [kind.free.id], "only the free \(kind) is yours at first")
      #expect(s.style(kind) == kind.free)
    }
    var pro = AppState()
    pro.credit(.unlock, transaction: "t1")
    #expect(STYLE_ITEMS.filter { pro.ownsStyle($0.id) }.allSatisfy { $0.price == 0 }, "Playbook Pro includes none")
  }

  /// Rule 1: every style has its look: board colors, a full piece set, a back, an icon.
  @Test func everyStyleHasItsArt() {
    for item in STYLE_ITEMS {
      switch item.kind {
      case .board: #expect(BOARD_ART[item.key] != nil, "\(item.name)")
      case .pieces:
        if item.price > 0 {
          #expect(PieceArt.sets[item.key]?.keys.sorted() == ["bB", "bK", "bN", "bP", "bQ", "bR", "wB", "wK", "wN", "wP", "wQ", "wR"], "\(item.name)")
        }
      case .cardBack: #expect(CARD_BACK_ART[item.key] != nil, "\(item.name)")
      case .cardIcon: #expect(CARD_ICON_ART[item.key] != nil, "\(item.name)")
      }
    }
    #expect(CARD_ICON_ART["none"]?.shape == nil, "None leaves the back plain")
  }

  /// Rule 2: a page lists the free style first, then the plain ones, then the dearer ones.
  @Test func pageOrder() {
    for kind in StyleKind.allCases {
      let items = styleItems(kind)
      #expect(items.first == kind.free)
      let fancy = items.firstIndex(where: \.fancy) ?? items.count
      let lastOnes = items[fancy...].allSatisfy(\.fancy)
      #expect(lastOnes, "the dearer ones come last")
      #expect((kind.fancyHeading != nil) == items.contains(where: \.fancy))
    }
    #expect(StyleKind.board.fancyHeading == "Textured" && StyleKind.pieces.fancyHeading == "Weird")
  }

  /// Rule 2: buying takes the price and puts the style in use; a tap picks one of yours.
  @Test func buyingPutsItInUse() {
    var s = AppState()
    s.pawns = 2_500
    #expect(s.styleStatus(styleItem("board.oak")!) == .buyable)
    let early = s.chooseStyle(.board, "board.oak")
    #expect(!early, "not yours yet")
    let bought = s.buyStyle("board.oak")
    #expect(bought && s.pawns == 500 && s.style(.board).name == "Oak")
    #expect(s.boardArt == BOARD_ART["oak"]!)
    let again = s.buyStyle("board.oak")
    #expect(!again, "bought once")
    #expect(s.styleStatus(styleItem("pieces.haunt")!) == .short(1_500))
    let short = s.buyStyle("pieces.haunt")
    #expect(!short)
    let back = s.chooseStyle(.board, "board.slate")
    #expect(back && s.style(.board).name == "Slate")
    let wrongKind = s.chooseStyle(.pieces, "board.oak")
    #expect(!wrongKind, "a board is not a piece set")
  }

  /// Rule 3: Random needs two of yours, then never draws the same one twice running.
  @Test func randomNeverRepeats() {
    var s = AppState()
    let alone = s.chooseStyle(.pieces, RANDOM_STYLE)
    #expect(!alone, "nothing to draw between")
    s.unlocked = ["pieces.blok", "pieces.encore"]
    let random = s.chooseStyle(.pieces, RANDOM_STYLE)
    #expect(random)
    var drawn: [String] = []
    var seed = 0.0
    for _ in 0..<12 {
      seed = (seed + 0.37).truncatingRemainder(dividingBy: 1)
      let pick = seed
      s.drawStyles { pick }
      drawn.append(s.style(.pieces).id)
    }
    #expect(Set(drawn) == ["pieces.classic", "pieces.blok", "pieces.encore"], "only yours")
    #expect(zip(drawn, drawn.dropFirst()).allSatisfy { $0 != $1 }, "never the last one again")
  }

  /// Rule 4: the back sets the icon's color and the face's rim; any icon goes on any back.
  @Test func backSetsTheIconColor() {
    var s = AppState()
    s.unlocked = ["back.gilt", "icon.king"]
    s.chooseStyle(.cardBack, "back.gilt")
    s.chooseStyle(.cardIcon, "icon.king")
    #expect(s.cardBackArt.icon == 0xfbbf24 && s.cardBackArt.faceRim == 0xfbbf24)
    #expect(s.cardIconArt.shape == .cardKing)
    s.chooseStyle(.cardBack, "back.blue")
    #expect(s.cardBackArt.icon == 0x0e0e2a && s.cardIconArt.shape == .cardKing, "the icon stays when the back changes")
  }

  /// Rule 5: a style no longer yours, or Random with one left, goes back to the free one.
  @Test func heldToWhatYouOwn() {
    var s = AppState()
    s.unlocked = ["board.ink", "pieces.arc"]
    s.chooseStyle(.board, "board.ink")
    s.chooseStyle(.pieces, RANDOM_STYLE)
    #expect(s.styleChoice(.board) == "board.ink" && s.styleChoice(.pieces) == RANDOM_STYLE)
    s.unlocked = []
    s.holdToUnlocks()
    #expect(s.styleChoice(.board) == "board.slate" && s.style(.board).name == "Slate")
    #expect(s.styleChoice(.pieces) == "pieces.classic")
  }
}
