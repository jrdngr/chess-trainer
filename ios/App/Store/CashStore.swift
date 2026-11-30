import Game
import Model
import StoreKit
import SwiftUI

/// The App Store side of cash purchases: the products' prices, buying, and every transaction
/// handed to the model to credit once, including ones finished elsewhere (another device,
/// Ask to Buy, a reinstall) and the unlock already owned.
@Observable @MainActor
final class CashStore {
  /// The products the App Store offers, by id; empty until they load, or where it offers none.
  private(set) var products: [CashProduct: Product] = [:]
  /// The product being bought.
  private(set) var buying: CashProduct?
  /// Whether the products are being asked for.
  private(set) var loading = false
  @ObservationIgnored private weak var store: Game.AppStore?
  @ObservationIgnored private var updates: Task<Void, Never>?

  /// Start once the saved state is loaded: listen for transactions, load the prices, and credit the unlock if owned.
  func start(_ store: Game.AppStore) async {
    self.store = store
    if updates == nil {
      updates = Task { [weak self] in
        for await result in StoreKit.Transaction.updates { await self?.handle(result, bought: false) }
      }
    }
    await loadProducts()
    await restore()
  }

  /// Ask the App Store for the products, unless it has already given them or is being asked.
  func loadProducts() async {
    guard products.isEmpty, !loading else { return }
    loading = true
    defer { loading = false }
    if let found = try? await Product.products(for: CashProduct.allCases.map(\.rawValue)) {
      for product in found { if let id = CashProduct(rawValue: product.id) { products[id] = product } }
    }
  }

  /// Buy a product. Returns whether it was bought and credited.
  @discardableResult
  func buy(_ product: CashProduct) async -> Bool {
    guard let item = products[product], buying == nil else { return false }
    buying = product
    defer { buying = nil }
    guard case .success(let result) = try? await item.purchase() else { return false }
    return await handle(result, bought: true)
  }

  /// The unlock, when the App Store says it is owned: credited to the profile open now.
  func restore() async {
    for await result in StoreKit.Transaction.currentEntitlements { await handle(result, bought: false) }
  }

  /// Restore purchases: sync with the App Store first, which may ask the player to sign in.
  func syncAndRestore() async {
    try? await StoreKit.AppStore.sync()
    await restore()
  }

  /// Credits a transaction, or takes back a refunded one, and finishes it with the App Store
  /// once that is saved. One not saved stays unfinished, so the App Store hands it back later.
  @discardableResult
  private func handle(_ result: VerificationResult<StoreKit.Transaction>, bought: Bool) async -> Bool {
    guard case .verified(let transaction) = result, let store else { return false }
    var credited = false
    if let product = CashProduct(rawValue: transaction.productID) {
      if transaction.revocationDate == nil {
        credited = store.credit(product, transaction: String(transaction.id), bought: bought)
      } else {
        store.revoke(product, transaction: String(transaction.id))
      }
    }
    guard store.savesKept else { return credited }
    await transaction.finish()
    return credited
  }
}

/// Playbook Pro's title row: the star, its name, and the key that buys it at the App Store's price.
/// Tapping the name calls `onTitle`.
private struct ProTitle: View {
  let product: Product
  var onTitle: (() -> Void)? = nil
  @Environment(CashStore.self) private var cash

  var body: some View {
    HStack(spacing: 10) {
      Icon(name: "star", size: 20).foregroundStyle(Theme.accent)
      if let onTitle {
        Button(action: onTitle) { title.contentShape(Rectangle()) }.buttonStyle(.plain)
      } else {
        title
      }
      Button { Task { await cash.buy(.unlock) } } label: { Text(product.displayPrice) }
        .buttonStyle(PlayButtonStyle(kind: .accent, height: 40, inset: 14))
        .disabled(cash.buying != nil)
    }
    .padding(.leading, 14).padding(.trailing, 9)
  }

  private var title: some View {
    Text("Playbook Pro").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text)
      .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
  }
}

/// The top of the Pawn Shop until Playbook Pro is bought: one line; tapping it opens the short
/// card over the Shop.
struct ShopProLine: View {
  let onOpen: () -> Void
  @Environment(Game.AppStore.self) private var store
  @Environment(CashStore.self) private var cash

  var body: some View {
    Group {
      if store.state.offersPro, let product = cash.products[.unlock] {
        ProTitle(product: product, onTitle: onOpen)
          .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
          .padding(.horizontal, 16).padding(.bottom, 8)
      }
    }
    .task { await cash.loadProducts() }
  }
}

/// Playbook Pro's short card, over the Shop where its line sits: what it gives by group, and a
/// link to the full card in Settings. Tapping its name closes it.
struct ShopProCard: View {
  let onClose: () -> Void
  let onAll: () -> Void
  @Environment(CashStore.self) private var cash
  /// What Playbook Pro gives, by group.
  static let groups = ["Run customization", "Lenses", "Freeform, Middlegame, and Endgame modes", "2x pawns"]

  var body: some View {
    if let product = cash.products[.unlock] {
      VStack(alignment: .leading, spacing: 0) {
        ProTitle(product: product, onTitle: onClose)
        VStack(alignment: .leading, spacing: 4) {
          ForEach(Self.groups, id: \.self) { group in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Circle().fill(Theme.accent).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
              Text(group).font(.system(size: 15)).foregroundStyle(Theme.text2)
            }
          }
        }
        .padding(.leading, 44).padding(.trailing, 16)
        Button(action: onAll) {
          HStack(spacing: 6) {
            Text("All Pro features").font(.system(size: 15, weight: .semibold))
            Icon(name: "chevron", size: 12)
          }
          .foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 44).padding(.top, 4).padding(.bottom, 6)
      }
      .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
      .shadow(color: .black.opacity(0.55), radius: 20, y: 18)
    }
  }
}

/// Playbook Pro's full card, at the top of Settings until it is bought: every item it gives,
/// each with its Shop description, then Restore purchases.
struct SettingsProCard: View {
  @Environment(Game.AppStore.self) private var store
  @Environment(CashStore.self) private var cash

  var body: some View {
    Group {
      if store.state.offersPro, let product = cash.products[.unlock] {
        VStack(alignment: .leading, spacing: 0) {
          ProTitle(product: product)
          VStack(alignment: .leading, spacing: 0) {
            group("Pawns", first: true)
            row("2x pawns", "Double every pawn you earn.", last: true)
            ForEach(PRO_GROUPS, id: \.title) { g in
              group(g.title)
              let items = g.items.compactMap(shopItem)
              ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                row(item.name, item.about, last: i == items.count - 1)
              }
            }
          }
          .padding(.leading, 44).padding(.trailing, 16).padding(.bottom, 6)
          ShopRestore().frame(maxWidth: .infinity)
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
      }
    }
    .task { await cash.loadProducts() }
  }

  private func group(_ title: String, first: Bool = false) -> some View {
    Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
      .padding(.top, first ? 6 : 14).padding(.bottom, 2)
  }

  private func row(_ name: String, _ about: String, last: Bool) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
      Text(about).font(.system(size: 14)).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 8)
    .overlay(alignment: .bottom) {
      if !last { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
    }
  }
}

/// Restore purchases: at the bottom of the Pawn Shop, and in Settings' Pro card.
struct ShopRestore: View {
  @Environment(CashStore.self) private var cash

  var body: some View {
    Button { Task { await cash.syncAndRestore() } } label: {
      Text("Restore purchases").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text3)
        .frame(minHeight: 36)
    }
    .buttonStyle(.plain)
  }
}
