import Game
import Model
import SwiftUI

/// Your playing strength as the judge estimates it, the rating Play's and Middlegame's opponent plays at.
struct RatingSection: View {
  @Environment(AppStore.self) private var store

  var body: some View {
    StatsSection(title: "Rating")
    StatsCard {
      Text("\(Int(store.state.strength.rating.rounded()))")
        .font(.system(size: 30, weight: .heavy).monospacedDigit()).foregroundStyle(Theme.text)
    }
  }
}
