import SwiftUI
import WidgetKit

private struct BatteryEntry: TimelineEntry {
    let date: Date
    let reading: BatteryReading?
}

private struct BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(date: .now, reading: BatteryReading(percent: 74, state: .unknown, measuredAt: .now.addingTimeInterval(-720)))
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .never))
    }

    private func entry() -> BatteryEntry {
        BatteryEntry(date: .now, reading: UserDefaults(suiteName: BatteryCache.appGroup).flatMap { BatteryCache.read(from: $0) })
    }
}

private struct BatteryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BatteryEntry

    var body: some View {
        Group {
            if family == .accessoryCircular {
                VStack(spacing: 1) {
                    Text(value).font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit()
                    HStack(spacing: 2) {
                        Image(systemName: "clock").font(.system(size: 7))
                        FuelGauge(percent: entry.reading?.percent, isCurrent: false, height: 7).frame(width: 29)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Label("iPhone battery", systemImage: "sparkle").font(.caption2.weight(.semibold))
                    HStack(spacing: 7) {
                        Text(value).font(.system(.headline, design: .rounded)).monospacedDigit()
                        FuelGauge(percent: entry.reading?.percent, isCurrent: false, height: 12)
                    }
                    if let reading = entry.reading {
                        HStack(spacing: 2) {
                            Text("Last seen ·")
                            Text(reading.measuredAt, style: .relative)
                            Text("ago")
                        }
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.72)
                    } else {
                        Text("Open to check").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.reading.map {
            "iPhone battery last seen at \($0.percent) percent, \($0.measuredAt.formatted(date: .abbreviated, time: .shortened))."
        } ?? "iPhone battery unavailable. Open Aphelion to check.")
        .widgetURL(URL(string: "aphelion://refresh"))
        .containerBackground(for: .widget) { Color.clear }
    }

    private var value: String { entry.reading.map { "\($0.percent)%" } ?? "—" }
}

@main
struct AphelionWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: BatteryCache.widgetKind, provider: BatteryProvider()) { entry in
            BatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("iPhone Battery")
        .description("Last seen iPhone battery level. Tap to refresh in Aphelion.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
