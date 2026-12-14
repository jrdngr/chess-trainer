import Book
import ChessCore
import Engine
import Foundation
import Game
import Model
import SwiftUI

/// Middlegame mode, opened from Home: one of your lines played out to a
/// middlegame, then a run from there. The screen waits while a handoff is built
/// with nothing on the board. A run plays on `RunModel` and `RunView`, and a
/// finished run stays on its board with the deck under it, as Play's do.
struct MiddlegameView: View {
  let tree: OpeningTree
  let index: ReferenceIndex
  let onExit: () -> Void
  /// Leave for the Analysis tab on this line, seen from this side.
  let onAnalyze: (_ sans: [String], _ side: ChessCore.Color) -> Void

  @Environment(AppStore.self) private var store
  @Environment(Toasts.self) private var toasts
  @State private var session: MiddlegameSession?

  var body: some View {
    Group {
      if let session { content(session) } else { Theme.background.ignoresSafeArea() }
    }
    .task {
      guard session == nil else { return }
      let made = MiddlegameSession(store: store, tree: tree, index: index)
      // No line to play out: back Home, with the toast saying why.
      made.onFail = { [weak made] message in
        toasts.show(message)
        if made?.model == nil { exit() }
      }
      session = made
      made.start()
    }
  }

  @ViewBuilder private func content(_ session: MiddlegameSession) -> some View {
    if let model = session.model {
      RunView(
        model: model, onExit: exit, onAnalyze: { onAnalyze(model.run.played, model.run.color) },
        onDraw: { session.draw().map { RoundCard(fen: START_FEN, lastMove: nil, color: $0) } },
        onDealt: { session.dealt() }, fliesPawns: false)
        // A fresh screen for each run: nothing carries over from the last.
        .id(ObjectIdentifier(model))
        // Except pawns still on their way to the counter: they finish their flight over the next run.
        .pawnFlights(orientation: model.run.color)
    } else {
      // The handoff being built: a long build waits here, and can be left.
      VStack(spacing: 18) {
        ProgressView().tint(Theme.text2)
        Button("Cancel", action: exit).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text2)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
    }
  }

  private func exit() {
    session?.exit()
    onExit()
  }
}
