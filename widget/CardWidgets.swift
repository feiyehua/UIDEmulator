import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    let date = Date()
    let slot: WidgetSlot
    let name: String?
    let cardID: UUID?

    var url: URL? {
        guard let cardID else { return URL(string: "uidemulator://widgets") }
        return URL(string: "uidemulator://emulate/\(cardID.uuidString)")
    }
}

private struct Provider: TimelineProvider {
    let slot: WidgetSlot
    func placeholder(in context: Context) -> Entry {
        Entry(slot: slot, name: slot.title, cardID: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(slot: slot, name: slot.name, cardID: slot.cardID))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        getSnapshot(in: context) { completion(Timeline(entries: [$0], policy: .never)) }
    }
}

private struct CardView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    @ViewBuilder private var label: some View {
        let title = entry.name ?? entry.slot.title
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: "creditcard.fill").font(.title3)
                    Text(title).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 5)
                }
            }
        case .accessoryInline:
            Label(title, systemImage: "creditcard.fill")
        default:
            HStack(spacing: 7) {
                Image(systemName: "wave.3.right.circle.fill").font(.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(entry.cardID == nil ? "Choose a card" : "Start emulation").font(.caption).lineLimit(1)
                }
            }
        }
    }

    var body: some View {
        if #available(iOS 17.0, *) {
            label.widgetURL(entry.url).containerBackground(for: .widget) { Color.clear }
        } else {
            label.widgetURL(entry.url)
        }
    }
}

private protocol SlotWidget: Widget {
    static var number: Int { get }
}

private extension SlotWidget {
    var body: some WidgetConfiguration {
        let slot = WidgetSlot(id: Self.number)
        return StaticConfiguration(kind: slot.kind, provider: Provider(slot: slot)) { CardView(entry: $0) }
            .configurationDisplayName(slot.title)
            .description("Start the card assigned to this shortcut in UID Emulator.")
            .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// Each widget must retain its own kind even when initialized via Widget.init().
private struct FirstCard: SlotWidget { static let number = 1 }
private struct SecondCard: SlotWidget { static let number = 2 }
private struct ThirdCard: SlotWidget { static let number = 3 }

@main struct CardWidgets: WidgetBundle {
    var body: some Widget {
        FirstCard()
        SecondCard()
        ThirdCard()
    }
}
