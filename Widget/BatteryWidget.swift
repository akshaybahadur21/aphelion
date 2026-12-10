import SwiftUI
import WidgetKit

extension FuelArcSnapshot: TimelineEntry {}

private struct BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> FuelArcSnapshot {
        let now = Date.now
        let reading = BatteryReading(percent: 74, state: .unknown, measuredAt: now)
        return FuelArcSnapshot.timeline(for: reading, refresh: .defaultValue, now: now)[0]
    }

    func getSnapshot(in context: Context, completion: @escaping (FuelArcSnapshot) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : snapshot().entries[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FuelArcSnapshot>) -> Void) {
        let current = snapshot()
        let entries = context.family == .accessoryCircular ? current.entries : Array(current.entries.prefix(1))
        // Explicit reloads are still the fast path. If one was deferred or
        // coalesced, give WidgetKit another chance to pick up the shared cache.
        // A timeline refresh does not request or fabricate a phone reading.
        let policy = current.refresh.cacheReloadDate(now: current.entries[0].date)
            .map { TimelineReloadPolicy.after($0) } ?? .never
        completion(Timeline(entries: entries, policy: policy))
    }

    private func snapshot() -> (entries: [FuelArcSnapshot], refresh: WatchFaceRefresh) {
        let now = Date.now
        let defaults = UserDefaults(suiteName: BatteryCache.appGroup)
        let reading = defaults.flatMap { BatteryCache.read(from: $0, now: now) }
        let refresh = WatchFaceRefresh(storedValue: defaults?.string(forKey: WatchFaceRefresh.key))
        return (FuelArcSnapshot.timeline(for: reading, refresh: refresh, now: now), refresh)
    }
}

private struct BatteryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let entry: FuelArcSnapshot

    var body: some View {
        Group {
            if family == .accessoryCircular {
                CircularFuelArc(value: value, progress: entry.progress,
                                isLastKnown: entry.age == .lastKnown, showsCharging: entry.showsCharging,
                                deviceSymbol: "iphone")
            } else {
                EclipseSmartStack(value: value, measuredAt: entry.reading?.measuredAt,
                                  usesEclipseColors: renderingMode == .fullColor && showsBackground)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.reading.map {
            let charging = family == .accessoryCircular && entry.showsCharging ? " Charging when last checked." : ""
            return "iPhone battery last seen at \($0.percent) percent, \($0.measuredAt.formatted(date: .abbreviated, time: .shortened)).\(charging)"
        } ?? "iPhone battery unavailable. Open Aphelion to check.")
        .widgetURL(URL(string: "aphelion://refresh"))
        .containerBackground(for: .widget) {
            if family == .accessoryRectangular && renderingMode == .fullColor {
                EclipseSmartStackBackdrop()
            } else {
                Color.clear
            }
        }
    }

    private var value: String { entry.reading.map { "\($0.percent)%" } ?? "—" }
}

private struct EclipseSmartStack: View {
    let value: String
    let measuredAt: Date?
    let usesEclipseColors: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("iPhone battery", systemImage: "iphone")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(usesEclipseColors ? EclipseTheme.lilac : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(usesEclipseColors ? Color.white : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Group {
                if let measuredAt {
                    Text("Last seen · \(Text(measuredAt, style: .relative)) ago")
                } else {
                    Text("Open to check")
                }
            }
            .font(.caption2)
            .foregroundStyle(usesEclipseColors ? EclipseTheme.muted : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct EclipseSmartStackBackdrop: View {
    var body: some View {
        GeometryReader { geometry in
            let diameter = geometry.size.height * 1.6
            LinearGradient(colors: [EclipseTheme.night, EclipseTheme.panel],
                           startPoint: .leading, endPoint: .trailing)
            .overlay(alignment: .trailing) {
                EclipseRim(intensity: 0.62)
                    .frame(width: diameter, height: diameter)
                    .offset(x: diameter * 0.18, y: -diameter * 0.18)
                    .mask {
                        LinearGradient(colors: [.clear, .white],
                                       startPoint: .leading, endPoint: .trailing)
                    }
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// Only the glyph is device-specific. The same layout can represent another
/// device later without changing the ring, percentage, or age treatment.
private struct CircularFuelArc: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    let value: String
    let progress: Double?
    let isLastKnown: Bool
    let showsCharging: Bool
    let deviceSymbol: String

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let stroke = StrokeStyle(lineWidth: side * 0.059, lineCap: .round)
            let isFullColor = renderingMode == .fullColor
            ZStack {
                arc(0.75, stroke: stroke)
                    .foregroundStyle(isFullColor ? EclipseTheme.track.opacity(0.65) : Color.primary.opacity(0.24))
                    .padding(side * 0.048)
                if let progress, progress > 0 {
                    arc(0.75 * progress, stroke: stroke)
                        .foregroundStyle(EclipseTheme.lilac)
                        .widgetAccentable()
                        .padding(side * 0.048)
                }
                Text(value)
                    .font(.system(size: side * 0.32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.66)
                    .frame(width: side * 0.79)
                    .foregroundStyle(isFullColor ? Color.white : Color.primary)
                    .position(x: side / 2, y: side * 0.415)
                Image(systemName: deviceSymbol)
                    .font(.system(size: side * 0.27, weight: .medium))
                    .foregroundStyle(isFullColor ? EclipseTheme.muted : Color.primary)
                    .position(x: side / 2, y: side * 0.735)
                if showsCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: side * 0.18, weight: .semibold))
                        .foregroundStyle(EclipseTheme.charging)
                        .widgetAccentable()
                        .position(x: side * 0.68, y: side * 0.735)
                } else if isLastKnown {
                    Image(systemName: "clock")
                        .font(.system(size: side * 0.155, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.82))
                        .position(x: side * 0.69, y: side * 0.74)
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func arc(_ length: Double, stroke: StrokeStyle) -> some View {
        Circle()
            .trim(from: 0, to: CGFloat(length))
            .stroke(style: stroke)
            .rotationEffect(.degrees(135))
    }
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
