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

/// The bottom of the Pawn Shop: Playbook Pro, the $10 unlock, until all it gives is yours, then Restore purchases.
struct ShopUnlock: View {
  @Environment(Game.AppStore.self) private var store
  @Environment(CashStore.self) private var cash
  /// What Playbook Pro gives, by group.
  static let groups = ["Run customization", "Lenses", "Freeform, Middlegame, and Endgame modes", "2x pawns"]

  var body: some View {
    VStack(spacing: 14) {
      if let product = cash.products[.unlock], !store.state.ownsUnlockItems {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 12) {
            Icon(name: "star", size: 20).foregroundStyle(Theme.accent)
            Text("Playbook Pro").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text)
            Spacer(minLength: 0)
            Button { Task { await cash.buy(.unlock) } } label: { Text(product.displayPrice) }
              .buttonStyle(PlayButtonStyle(kind: .accent, height: 40, inset: 14))
              .disabled(cash.buying != nil)
          }
          VStack(alignment: .leading, spacing: 4) {
            ForEach(Self.groups, id: \.self) { group in
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(Theme.accent).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                Text(group).font(.system(size: 15)).foregroundStyle(Theme.text2)
              }
            }
          }
          .padding(.leading, 30)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
      } else if cash.loading && !store.state.ownsUnlockItems {
        ProgressView().frame(minHeight: 68)
      }
      Button { Task { await cash.syncAndRestore() } } label: {
        Text("Restore purchases").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text3)
          .frame(minHeight: 36)
      }
      .buttonStyle(.plain)
    }
    .task { await cash.loadProducts() }
  }
}
