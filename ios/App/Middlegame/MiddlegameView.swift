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
  /// From Home, start a run at once, without the setup screen.
  var straight = false

  @Environment(AppStore.self) private var store
  @Environment(Toasts.self) private var toasts
  @State private var session: MiddlegameSession?
  /// Whether the first run has been tried: until then a straight start shows nothing.
  @State private var opened = false

  var body: some View {
    Group {
      if let session { content(session) } else { Theme.background.ignoresSafeArea() }
    }
    .task {
      let session = self.session ?? made()
      if straight && !opened && session.model == nil && session.building == nil {
        session.start(store.state.settings.middlegame)
      }
      opened = true
    }
  }

  private func made() -> MiddlegameSession {
    let made = MiddlegameSession(store: store, tree: tree, index: index)
    made.onFail = { toasts.show($0) }
    session = made
    return made
  }

  @ViewBuilder private func content(_ session: MiddlegameSession) -> some View {
    if session.building != nil {
      // A long build waits here, and can be left.
      VStack(spacing: 18) {
        ProgressView().tint(Theme.text2)
        Button("Cancel", action: exit).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text2)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
    } else if let model = session.model {
      RunView(
        model: model, onExit: exit, onAnalyze: { onAnalyze(model.run.played, model.run.color) },
        onDraw: { session.draw().map { RoundCard(fen: START_FEN, lastMove: nil, color: $0) } },
        onDealt: { session.dealt() })
        // A fresh screen for each run: nothing carries over from the last.
        .id(ObjectIdentifier(model))
    } else if straight && !opened {
      Theme.background.ignoresSafeArea()
    } else {
      MiddlegameSetupView(tree: tree, onStart: { session.start($0) }, onExit: onExit)
    }
  }

  private func exit() {
    session?.exit()
    onExit()
  }
}
