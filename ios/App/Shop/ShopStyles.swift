import ChessCore
import Game
import Model
import SwiftUI

/// The Styles heading under the Opponents row: a tile per kind, each opening its page.
struct ShopStylesRow: View {
  let onOpen: (StyleKind) -> Void

  /// What each kind's tile shows: always the same style, whatever is yours.
  private static let shown: [StyleKind: String] = [
    .board: "board.oak", .pieces: "pieces.tournament", .cardBack: "back.lattice", .cardIcon: "icon.rook",
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Styles").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2).padding(.leading, 8)
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
        ForEach(StyleKind.allCases, id: \.self) { kind in
          Button { onOpen(kind) } label: {
            HStack(spacing: 12) {
              StyleThumb(item: styleItem(Self.shown[kind]!)!, size: 52, shopTile: true)
              Text(kind.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
              Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
    }
  }
}

/// A style as a small picture: a corner of the board, a king and knight of the set, a card back,
/// or an icon on the card back in use.
struct StyleThumb: View {
  let item: StyleItem
  let size: CGFloat
  /// The Shop's own tile: the icon on Gilt's dark back rather than the one in use.
  var shopTile = false
  @Environment(\.cardLook) private var cardLook

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: size * 0.16)
    switch item.kind {
    case .board:
      let art = BOARD_ART[item.key]!
      // The board's top-left corner, at the size its texture is drawn on a full board.
      ZStack(alignment: .topLeading) {
        Canvas { context, canvas in
          let cell = canvas.width / 2
          for i in 0..<4 {
            let rect = CGRect(x: CGFloat(i % 2) * cell, y: CGFloat(i / 2) * cell, width: cell, height: cell)
            context.fill(Path(rect), with: .color(SwiftUI.Color(hex: (i % 2 + i / 2) % 2 == 0 ? art.light : art.dark)))
          }
        }
        .frame(width: size, height: size)
        BoardTexture(art: art, size: size * 4)
      }
      .frame(width: size, height: size, alignment: .topLeading)
      .clipShape(shape)
    case .pieces:
      if shopTile {
        PieceView(piece: BoardPiece(square: "a1", type: .n, color: .w), size: size * 0.82)
          .environment(\.boardLook, BoardLook(art: BOARD_ART["slate"]!, pieces: PieceArt.sets[item.key]))
          .frame(width: size, height: size)
          .background(shape.fill(SwiftUI.Color(hex: BOARD_ART["slate"]!.dark)))
      } else {
        // Black's king on a light half and White's knight on a dark one, each inside its half.
        let slate = BOARD_ART["slate"]!
        let set = PieceArt.sets[item.key]
        let pieces = [BoardPiece(square: "a1", type: .k, color: .b), BoardPiece(square: "a1", type: .n, color: .w)]
        let inks = pieces.map { PieceView.inkBounds($0, in: set) }
        // One scale for both, the most that keeps each within its half's margins and under 0.56 of the tile.
        let room = CGSize(width: size * 0.38, height: size * 0.6)
        let scale = inks.reduce(size * 0.56 / 45) { min($0, room.width / $1.width, room.height / $1.height) }
        // Their feet on one line, set so the taller one is centered top to bottom.
        let foot = (size + inks.map(\.height).max()! * scale) / 2
        HStack(spacing: 0) {
          SwiftUI.Color(hex: slate.light)
          SwiftUI.Color(hex: slate.dark)
        }
        .overlay(alignment: .topLeading) {
          ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { i in
              // Centered across its half.
              PieceView(piece: pieces[i], size: 45 * scale)
                .offset(x: size * (0.25 + 0.5 * CGFloat(i)) - inks[i].midX * scale, y: foot - inks[i].maxY * scale)
            }
          }
        }
        .environment(\.boardLook, BoardLook(art: slate, pieces: set))
        .frame(width: size, height: size)
        .clipShape(shape)
      }
    case .cardBack:
      WelcomeCardBack(radius: size * 0.12)
        .environment(\.cardLook, CardLook(back: CARD_BACK_ART[item.key]!, icon: shopTile ? CARD_ICON_ART["none"]! : cardLook.icon))
        .frame(width: size * 106 / 115, height: size)
        .frame(width: size, height: size)
    case .cardIcon:
      WelcomeCardBack(radius: size * 0.12)
        .environment(\.cardLook, CardLook(back: shopTile ? CARD_BACK_ART["gilt"]! : cardLook.back, icon: CARD_ICON_ART[item.key]!))
        .frame(width: size * 106 / 115, height: size)
        .frame(width: size, height: size)
    }
  }
}

/// A kind's page: Random, then its styles, the dearer ones under their own heading. A style of
/// yours is picked by a tap; one not yours opens its Buy sheet, and buying puts it in use.
struct StylePage: View {
  let kind: StyleKind
  let onBack: () -> Void
  @Environment(AppStore.self) private var store
  @State private var buying: StyleItem?

  private let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3)

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        RoundIconButton(icon: "back", action: onBack).accessibilityLabel("Back")
        Text(kind.name).font(.system(size: 26, weight: .heavy)).tracking(-0.6).foregroundStyle(Theme.text)
        Spacer()
        PawnAmount(count: store.state.pawns, doubled: store.state.paidUnlock)
          .padding(.horizontal, 14).frame(height: 42)
          .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
      }
      .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          LazyVGrid(columns: columns, spacing: 16) {
            randomTile
            ForEach(styleItems(kind).filter { !$0.fancy }) { tile($0) }
          }
          if let heading = kind.fancyHeading {
            Text(heading).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2).padding(.leading, 4)
            LazyVGrid(columns: columns, spacing: 16) {
              ForEach(styleItems(kind).filter(\.fancy)) { tile($0) }
            }
          }
        }
        // Room for the picked tile's ring, which reaches past its edge.
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
      }
    }
    .background(Theme.background.ignoresSafeArea())
    .sheet(item: $buying) { item in
      StyleBuySheet(item: item) {
        withAnimation(.easeOut(duration: 0.4)) { _ = store.buyStyle(item.id) }
        buying = nil
      } onClose: {
        buying = nil
      }
      .presentationDetents([.height(item.kind == .pieces ? 320 : item.kind == .board ? 380 : 400)])
      .presentationBackground(SwiftUI.Color(hex: 0x131317))
    }
  }

  private var choice: String { store.state.styleChoice(kind) }

  /// Random draws among yours: with only one, there is nothing to draw between.
  private var randomTile: some View {
    let open = store.state.ownedStyles(kind).count > 1
    return Button { store.chooseStyle(kind, RANDOM_STYLE) } label: {
      VStack(spacing: 6) {
        Icon(name: "dice", size: 30).foregroundStyle(Theme.accent)
          .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
          .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
          .overlay(outline(choice == RANDOM_STYLE))
        Text("Random").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
      }
    }
    .buttonStyle(.plain)
    .disabled(!open).opacity(open ? 1 : 0.35)
  }

  private func tile(_ item: StyleItem) -> some View {
    let owned = store.state.ownsStyle(item.id)
    return Button {
      if owned { store.chooseStyle(kind, item.id) } else { buying = item }
    } label: {
      VStack(spacing: 6) {
        GeometryReader { geo in
          StyleThumb(item: item, size: geo.size.width)
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(outline(choice == item.id))
        Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
        if owned {
          Icon(name: "check", size: 15).foregroundStyle(Theme.good).frame(height: 18)
        } else {
          PawnAmount(count: item.price, size: 14, color: store.state.pawns >= item.price ? Theme.pawn : Theme.text3)
            .frame(height: 18)
        }
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(item.name)
  }

  /// The one in use.
  @ViewBuilder private func outline(_ on: Bool) -> some View {
    if on { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.accent, lineWidth: 2.5).padding(-4) }
  }
}

/// A style's Buy sheet: its picture and name, and Buy or what it costs. A piece set shows all of its pieces.
private struct StyleBuySheet: View {
  let item: StyleItem
  let onBuy: () -> Void
  let onClose: () -> Void
  @Environment(AppStore.self) private var store

  var body: some View {
    VStack(spacing: 18) {
      ZStack {
        Text(item.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
        HStack {
          Button(action: onClose) {
            Icon(name: "close", size: 19).foregroundStyle(Theme.text).frame(width: 37, height: 37)
              .background(Circle().fill(Theme.surface2))
          }
          .buttonStyle(.plain).accessibilityLabel("Close")
          Spacer()
        }
      }
      .frame(height: 56)
      if item.kind == .pieces {
        PieceSetStrip(item: item)
      } else {
        StyleThumb(item: item, size: 180)
      }
      if store.state.styleStatus(item) == .buyable {
        Button(action: onBuy) {
          HStack(spacing: 7) {
            Text("Buy")
            PawnAmount(count: item.price, size: 17, color: .white)
          }
          .font(.system(size: 17, weight: .semibold))
        }
        .buttonStyle(KeyButtonStyle(kind: .primary, height: 54, radius: 18))
      } else {
        PawnAmount(count: item.price, size: 17, color: Theme.text2)
          .font(.system(size: 17, weight: .semibold))
          .frame(maxWidth: .infinity, minHeight: 54).background(RoundedRectangle(cornerRadius: 18).fill(Theme.surface2))
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(item.price) pawns")
      }
    }
    .padding(.horizontal, 20).padding(.top, 10)
    .frame(maxHeight: .infinity, alignment: .top)
  }
}

/// A piece set whole: Black's six pieces over White's on two rows of the Slate board.
private struct PieceSetStrip: View {
  let item: StyleItem

  private static let order: [PieceType] = [.k, .q, .r, .b, .n, .p]

  var body: some View {
    let slate = BOARD_ART["slate"]!
    GeometryReader { geo in
      let cell = geo.size.width / 6
      VStack(spacing: 0) {
        ForEach([ChessCore.Color.b, .w], id: \.self) { color in
          HStack(spacing: 0) {
            ForEach(Array(Self.order.enumerated()), id: \.offset) { i, type in
              PieceView(piece: BoardPiece(square: "a1", type: type, color: color), size: cell * 0.82)
                .frame(width: cell, height: cell)
                .background(SwiftUI.Color(hex: (i + (color == .b ? 0 : 1)) % 2 == 0 ? slate.light : slate.dark))
            }
          }
        }
      }
    }
    .aspectRatio(3, contentMode: .fit)
    .environment(\.boardLook, BoardLook(art: slate, pieces: PieceArt.sets[item.key]))
    .clipShape(RoundedRectangle(cornerRadius: 18))
  }
}
