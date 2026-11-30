import Game
import Model
import SwiftUI

/// This device and another both have progress: the player keeps one.
struct SyncChoiceSheet: View {
  @Environment(AppStore.self) private var store
  var choice: SyncChoice

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(choice.title).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.text)
      Text(choice.body).font(.system(size: 15)).foregroundStyle(Theme.text2).padding(.top, 10)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 24)
      BigButton(label: choice.keepLabel) { store.chooseSync(keepThisDevice: true) }
      BigButton(label: choice.useLabel, accent: false) { store.chooseSync(keepThisDevice: false) }.padding(.top, 12)
    }
    .padding(20)
    .presentationDetents([.height(300)])
  }
}

/// Purchases undone because another device spent the pawns first, and the pawns coming back.
struct RefundSheet: View {
  @Environment(AppStore.self) private var store
  var notice: RefundNotice

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(notice.title).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.text)
      Text(notice.body).font(.system(size: 15)).foregroundStyle(Theme.text2).padding(.top, 10)
        .fixedSize(horizontal: false, vertical: true)
      ListCard {
        ForEach(Array(notice.rows.enumerated()), id: \.offset) { _, row in
          HStack {
            Text(row.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            Text("+\(row.price)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.pawn)
          }
          .padding(.horizontal, 16).frame(minHeight: 48)
        }
      }
      .padding(.top, 18)
      Spacer(minLength: 24)
      BigButton(label: "OK") { store.dismissRefundNotice() }
    }
    .padding(20)
    .presentationDetents([.medium])
  }
}
