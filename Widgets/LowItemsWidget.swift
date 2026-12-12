import SwiftUI
import WidgetKit

struct LowItemsEntry: TimelineEntry {
    var date: Date
    var snapshot: LowItemsSnapshot?
}

struct LowItemsProvider: TimelineProvider {
    func placeholder(in context: Context) -> LowItemsEntry {
        LowItemsEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (LowItemsEntry) -> Void) {
        completion(LowItemsEntry(date: .now, snapshot: context.isPreview ? .preview : LowItemsSnapshot.load() ?? .preview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LowItemsEntry>) -> Void) {
        // The app reloads timelines whenever the pantry changes, so no scheduled refresh is needed.
        completion(Timeline(entries: [LowItemsEntry(date: .now, snapshot: LowItemsSnapshot.load())], policy: .never))
    }
}

struct LowItemsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LowItems", provider: LowItemsProvider()) { entry in
            LowItemsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(LowItemsSnapshot.deepLink)
        }
        .configurationDisplayName("Running Low")
        .description("Items in your pantry that are running low.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct LowItemsWidgetView: View {
    var entry: LowItemsEntry
    @Environment(\.widgetFamily) private var family

    private var items: [LowItemsSnapshot.Item] { entry.snapshot?.items ?? [] }

    var body: some View {
        switch family {
        case .accessoryInline:
            if entry.snapshot == nil {
                Text("Open myPantry")
            } else if items.isEmpty {
                Label("Nothing running low", systemImage: "checkmark.circle")
            } else {
                Label("\(items.count) running low", systemImage: "exclamationmark.circle")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: items.isEmpty ? "checkmark" : "exclamationmark")
                        .font(.caption.bold())
                    Text("\(items.count)")
                        .font(.title2.bold())
                        .minimumScaleFactor(0.5)
                }
            }
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(items.isEmpty ? "All stocked" : "\(items.count) Running Low", systemImage: "cabinet")
                    .font(.headline)
                    .widgetAccentable()
                ForEach(items.prefix(2)) { item in
                    Text(item.name).lineLimit(1)
                }
                if items.isEmpty {
                    Text("Nothing to buy").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            homeScreen
        }
    }

    private var rowLimit: Int {
        switch family {
        case .systemSmall: 3
        case .systemMedium: 3
        default: 8
        }
    }

    private var homeScreen: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(family == .systemSmall ? "Running Low" : "Running Low in \(entry.snapshot?.pantryName ?? "myPantry")")
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !items.isEmpty {
                    Text("\(items.count)")
                        .font(.headline)
                        .foregroundStyle(.orange)
                }
            }
            if entry.snapshot == nil {
                Spacer()
                Text("Open myPantry to load your items.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            } else if items.isEmpty {
                Spacer()
                Label("Everything's stocked", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.green)
                Spacer()
            } else {
                ForEach(items.prefix(rowLimit)) { item in
                    HStack(spacing: 8) {
                        Gauge(value: item.fraction) { EmptyView() }
                            .gaugeStyle(ThickRingGaugeStyle(lineWidth: 3.5, tint: item.fraction == 0 ? .red : .orange))
                            .frame(width: 18, height: 18)
                        Text(item.name)
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if family != .systemSmall {
                            Text(item.levelLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if items.count > rowLimit {
                    Text("+\(items.count - rowLimit) more")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

@main
struct MyPantryWidgets: WidgetBundle {
    var body: some Widget {
        LowItemsWidget()
    }
}

#Preview(as: .systemMedium) {
    LowItemsWidget()
} timeline: {
    LowItemsEntry(date: .now, snapshot: .preview)
}

#Preview(as: .accessoryRectangular) {
    LowItemsWidget()
} timeline: {
    LowItemsEntry(date: .now, snapshot: .preview)
}
