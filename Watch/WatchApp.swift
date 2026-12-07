import SwiftUI
import WatchConnectivity
import WidgetKit

@MainActor
final class WatchBatteryService: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var reading: BatteryReading?
    @Published private(set) var hasCurrentReply = false
    @Published private(set) var refreshing = false
    @Published private(set) var unreachable = false
    private var requestID: UUID?
    private let local = UserDefaults.standard
    private let shared = UserDefaults(suiteName: BatteryCache.appGroup)

    override init() {
        super.init()
        reading = BatteryCache.read(from: shared ?? local) ?? BatteryCache.read(from: local)
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() {
        guard !refreshing else { return }
        hasCurrentReply = false
        guard WCSession.isSupported() else { unreachable = true; return }
        let id = UUID()
        requestID = id
        refreshing = true
        unreachable = false
        if WCSession.default.activationState == .activated {
            request(id)
        } else {
            WCSession.default.activate()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.finish(id, reading: nil)
        }
    }

    private func request(_ id: UUID) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { finish(id, reading: nil); return }
        session.sendMessage([BatteryCache.requestKey: BatteryCache.requestValue], replyHandler: { [weak self] response in
            let reading = BatteryReading(payload: response)
            Task { @MainActor in self?.finish(id, reading: reading) }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in self?.finish(id, reading: nil) }
        })
    }

    private func finish(_ id: UUID, reading newReading: BatteryReading?) {
        guard requestID == id else { return }
        requestID = nil
        refreshing = false
        if let newReading, newReading.canShowCurrent(at: .now) {
            receive(newReading)
            hasCurrentReply = reading == newReading
            unreachable = false
        } else {
            unreachable = true
        }
    }

    private func receive(_ newReading: BatteryReading) {
        guard newReading.isPlausible(at: .now), reading != newReading else { return }
        if let reading, reading.measuredAt > newReading.measuredAt { return }
        reading = newReading
        // A passive context update is a new snapshot, not proof of a current connection.
        hasCurrentReply = false
        BatteryCache.write(newReading, to: local)
        if let shared {
            BatteryCache.write(newReading, to: shared)
            WidgetCenter.shared.reloadTimelines(ofKind: BatteryCache.widgetKind)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let initial = BatteryReading(payload: session.receivedApplicationContext)
        Task { @MainActor in
            if let initial { self.receive(initial) }
            if let id = self.requestID {
                if activationState == .activated { self.request(id) }
                else { self.finish(id, reading: nil) }
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let snapshot = BatteryReading(payload: applicationContext) else { return }
        Task { @MainActor in self.receive(snapshot) }
    }
}

private struct BatteryScreen: View {
    @ObservedObject var service: WatchBatteryService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { time in
            let reading = service.reading
            let current = service.hasCurrentReply && (reading?.canShowCurrent(at: time.date) ?? false)
            ScrollView {
                VStack(spacing: 7) {
                    Label("iPhone battery", systemImage: "sparkle")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Text(reading.map { "\($0.percent)%" } ?? "—")
                        .font(.system(size: 48, weight: .heavy, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                        .foregroundStyle(current ? Color.primary : Color.secondary)
                        .accessibilityLabel(reading.map { "iPhone battery \($0.percent) percent" } ?? "iPhone battery unavailable")
                    FuelGauge(percent: reading?.percent, isCurrent: current)
                        .frame(maxWidth: 120)
                    status(reading: reading, isCurrent: current)
                        .font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                        .frame(minHeight: 25)
                    Button(action: service.refresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.13), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Refresh iPhone battery")
                    .disabled(service.refreshing)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 3)
            }
        }
    }

    @ViewBuilder
    private func status(reading: BatteryReading?, isCurrent: Bool) -> some View {
        if service.refreshing {
            Text("Checking iPhone…").foregroundStyle(.secondary)
        } else if isCurrent, let reading {
            if reading.state == .charging {
                Label("Charging", systemImage: "bolt.fill").foregroundStyle(OrbitColor.amber)
            } else {
                Text(reading.state.title)
            }
        } else if let reading {
            HStack(spacing: 3) {
                Text("Last seen ·")
                Text(reading.measuredAt, style: .relative)
                Text("ago")
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        } else {
            Text(service.unreachable ? "iPhone unavailable" : "No reading yet").foregroundStyle(.secondary)
        }
    }
}

@main @MainActor
struct AphelionWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var service = WatchBatteryService()

    var body: some Scene {
        WindowGroup {
            BatteryScreen(service: service)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { service.refresh() }
                }
                .onOpenURL { _ in service.refresh() }
        }
    }
}
