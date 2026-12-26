import SwiftUI
import WidgetKit

/// Cards at a tap. "Edit Widget" picks them, and places without a choice take the cards of this time of day.
@main struct Cards: Widget {
  var body: some WidgetConfiguration {
    IntentConfiguration(kind: "card", intent: PickCardsIntent.self, provider: Provider()) { Face(cards: $0.cards) }
      .configurationDisplayName("卡片").description("轻点即用，不打开 App。长按小组件可以选卡，不选就自动换成这个时间常用的。")
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct Moment: TimelineEntry {
  let date: Date
  let cards: [Tag]
}

struct Provider: IntentTimelineProvider {
  func placeholder(in context: Context) -> Moment { Moment(date: Date(), cards: []) }
  func getSnapshot(for intent: PickCardsIntent, in context: Context, completion: @escaping (Moment) -> Void) { completion(day(intent, context)[0]) }
  func getTimeline(for intent: PickCardsIntent, in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
    completion(Timeline(entries: day(intent, context), policy: .after(Date() + 86400)))
  }

  /// What to show from now on, with an entry only where it changes.
  private func day(_ intent: PickCardsIntent, _ context: Context) -> [Moment] {
    let cards = Store.saved ?? [], picked = (intent.cards ?? []).compactMap { choice in cards.first { $0.id.uuidString == choice.identifier } }
    return (0..<48).reduce(into: []) { day, half in
      let date = Date() + Double(half) * 1800, rest = cards.likely(at: date).filter { !picked.contains($0) }
      let shown = Array((picked + rest).prefix([.systemMedium: 4, .systemLarge: 8][context.family] ?? 1))
      if day.last?.cards != shown { day.append(Moment(date: date, cards: shown)) }
    }
  }
}

private struct Face: View {
  let cards: [Tag]
  @Environment(\.widgetFamily) private var family

  var body: some View {
    let title = cards.first?.title ?? "Inlay"
    Group {
      switch family {
      case .accessoryInline: Label(title, systemImage: "wave.3.right")
      case .accessoryCircular:
        ZStack {
          AccessoryWidgetBackground()
          VStack(spacing: 2) { Image(systemName: "wave.3.right").font(.body.weight(.semibold)); Text(title).font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7) }.padding(.horizontal, 8)
        }
      case .accessoryRectangular:
        HStack(spacing: 7) { Image(systemName: "wave.3.right").font(.headline); Text(title).font(.headline).lineLimit(2).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity, alignment: .leading)
      default:
        if cards.count < 2 { Tile(card: cards.first, isLarge: true) } else {
          VStack(spacing: 8) {
            ForEach(0..<(cards.count + 1) / 2, id: \.self) { row in
              HStack(spacing: 8) { ForEach(cards.dropFirst(row * 2).prefix(2)) { card in Link(destination: link(to: card)) { Tile(card: card).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) } } }
            }
          }
          .padding(9).background(Color(0x101114))
        }
      }
    }
    .widgetURL(link(to: cards.count == 1 ? cards[0] : nil))  // a tap without a link would open the runner itself, which has nothing to show
  }
}

private func link(to card: Tag?) -> URL { URL(string: "\(Store.id).runner://\(card?.id.uuidString ?? "")")! }

private struct Tile: View {
  let card: Tag?
  var isLarge = false

  var body: some View {
    let board = Board(cover: card?.cover ?? .mask(.black), isPlain: true)
    board.overlay(alignment: .leading) {
      VStack(alignment: .leading, spacing: 1) {
        if isLarge { Image(systemName: "wave.3.right").font(.title2.weight(.semibold)); Spacer() }
        Text(card?.title ?? String(localized: "先在 App 里添加卡片")).font(isLarge ? .headline : .subheadline.weight(.semibold)).lineLimit(isLarge ? 2 : 1)
        if let last = card?.uses?.last?.date { Text(last, format: .dateTime.weekday().hour().minute()).font(.caption2.weight(.medium)).opacity(0.7) }
      }
      .minimumScaleFactor(0.5).foregroundStyle(board.ink).padding(isLarge ? 22 : 17)
    }
  }
}
