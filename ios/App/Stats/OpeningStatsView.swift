import ChessCore
import Game
import Model
import Shared
import SwiftUI

/// One opening's page: its form and numbers, its charts, its modes and its
/// played variations.
struct OpeningStatsView: View {
  let tree: OpeningTree
  let node: OpeningNode
  /// The side it is yours on, which selecting it selects too; nil leaves the side as it is.
  let side: ChessCore.Color?
  @Binding var days: Int
  let onOpen: (String) -> Void
  let onBack: () -> Void
  @Environment(AppStore.self) private var store

  var body: some View {
    let score = store.state.score
    let stats = nodeStats(score, node.id)
    let trail = crumbs(ancestorsOf(tree, node.id).dropLast().map(\.name), node.name)
    VStack(spacing: 0) {
      PageBar(title: node.name, subtitle: trail.isEmpty ? bookMoveText(node.sans) : trail.joined(separator: " \u{203a} "), onBack: onBack) { EmptyView() }
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          hero(stats)
          selectButton.unlockedBy(.openingPicker).padding(.top, 12)
          SegmentedControl(value: $days, options: STATS_WINDOWS).padding(.top, 24)
          AccuracySection(stats: stats, days: days)
          StatsSection(title: "By mode", aside: "rounds")
          ListCard { ForEach(SHOWN_MODES, id: \.self) { modeRow($0, stats.byMode[$0]) } }
          children(score)
          if stats.lastAt != nil {
            StatsNote(
              text: Text("\(colorSquare) Rounds and accuracy here count every game played through this position, in any mode."),
              center: true
            )
            .padding(.top, 12)
          }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 44)
      }
      .defaultScrollAnchor(StatsDebug.scrollToBottom ? .bottom : .top)
    }
  }

  /// The opening's form, then its numbers in a row.
  private func hero(_ stats: NodeStats) -> some View {
    let rounds = roundsOf(stats)
    let acc = accuracy(answered: stats.answered, correct: stats.correct)
    return VStack(alignment: .leading, spacing: 0) {
      FormRing(form: store.state.formValue(node), size: 48, lineWidth: 4, value: true)
      HStack(alignment: .top, spacing: 0) {
        figure("\(rounds)", rounds == 1 ? "round" : "rounds")
        if let acc { figure(percentText(acc), "accuracy") }
        if let last = stats.lastAt { figure(shortDate(last), "last played") }
      }
      .padding(.top, 18)
    }
    .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 22).fill(Theme.surface))
  }

  private func figure(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(value).font(.system(size: 17, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.text)
      Text(label).font(.system(size: 12)).foregroundStyle(Theme.text3)
    }
    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
  }

  private var selectButton: some View {
    let color: ColorChoice? = side.map { $0 == .w ? .w : .b }
    let selection = store.state.settings.selection
    let selected = selection.opening == node.id && (color == nil || selection.color == color)
    return Button {
      store.update {
        $0.settings.selection.opening = node.id
        if let color { $0.settings.selection.color = color }
      }
    } label: {
      Text(selected ? "Selected" : "Select this opening").font(.system(size: 16, weight: .semibold)).tracking(-0.16)
    }
    .buttonStyle(KeyButtonStyle(kind: selected ? .secondary : .primary, height: 50, radius: 14)).disabled(selected)
  }

  private func modeRow(_ mode: ActivityMode, _ tally: ModeTally?) -> some View {
    let (rounds, answered, correct) = (tally?.rounds ?? 0, tally?.answered ?? 0, tally?.correct ?? 0)
    let share = answered > 0 ? ", \(percentText(Double(correct) / Double(answered))) right" : ""
    return HStack(spacing: 12) {
      Text(modeName(mode)).font(.system(size: 13)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity, alignment: .leading)
      Text((rounds == 1 ? "1 round" : "\(rounds) rounds") + share).font(.system(size: 12.5)).foregroundStyle(Theme.text3)
    }
    .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 44)
  }

  @ViewBuilder private func children(_ score: ScoreState) -> some View {
    let kids = orderedChildren(node).filter { nodeStats(score, $0.id).answered > 0 }
      .jsSorted { a, b in Double(roundsOf(nodeStats(score, b.id)) - roundsOf(nodeStats(score, a.id))) }
    if !kids.isEmpty {
      StatsSection(title: node.depth == 1 ? "Openings" : "Variations", aside: "by rounds")
      ListCard {
        ForEach(kids, id: \.id) { kid in
          let stats = nodeStats(score, kid.id)
          StatsRow(
            dot: nil, title: kid.name,
            meta: bookMoveText(kid.sans),
            value: "\(roundsOf(stats))"
          ) { onOpen(kid.id) }
        }
      }
    }
  }

  /// The side you play, drawn inline with the note.
  private var colorSquare: Image {
    let renderer = ImageRenderer(content: ColorSquare(choice: store.state.settings.selection.color, size: 10))
    renderer.scale = 3
    return Image(uiImage: renderer.uiImage ?? UIImage())
  }
}

/// The names over an opening's own, each once: a name its child repeats says nothing new.
func crumbs(_ names: [String], _ own: String) -> [String] {
  var out: [String] = []
  for name in names where name != own && out.last != name { out.append(name) }
  return out
}
