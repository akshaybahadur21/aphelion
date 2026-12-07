import SwiftUI
import UIKit
import WatchConnectivity

@MainActor
final class PhoneBatteryService: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var reading: BatteryReading?
    @Published private(set) var watchReady = false
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        UIDevice.current.isBatteryMonitoringEnabled = true
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        for name in [UIDevice.batteryLevelDidChangeNotification,
                     UIDevice.batteryStateDidChangeNotification,
                     UIApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sampleAndPublish() }
            })
        }
        sampleAndPublish()
    }

    private func sample() -> BatteryReading? {
        let device = UIDevice.current
        let state: ChargeState
        switch device.batteryState {
        case .charging: state = .charging
        case .full: state = .full
        case .unplugged: state = .unplugged
        case .unknown: state = .unknown
        @unknown default: state = .unknown
        }
        return BatteryReading(level: Double(device.batteryLevel), state: state, measuredAt: .now)
    }

    private func sampleAndPublish() {
        reading = sample()
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        watchReady = session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
        guard watchReady, let reading else { return }
        try? session.updateApplicationContext(reading.payload)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.sampleAndPublish() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sampleAndPublish() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in self.watchReady = false }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message[BatteryCache.requestKey] as? String == BatteryCache.requestValue else {
            replyHandler(["error": "unsupported request"])
            return
        }
        Task { @MainActor in
            let snapshot = self.sample()
            self.reading = snapshot
            replyHandler(snapshot?.payload ?? ["error": "battery unavailable"])
        }
    }
}

@main @MainActor
struct AphelionPhoneApp: App {
    @StateObject private var service = PhoneBatteryService()

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 15) {
                Image(systemName: "sparkle").font(.largeTitle).foregroundStyle(.cyan)
                    .accessibilityHidden(true)
                Text("Aphelion").font(.largeTitle.bold())
                Text("iPhone battery on your wrist").foregroundStyle(.secondary)
                Text(service.reading.map { "\($0.percent)%" } ?? "—")
                    .font(.system(size: 66, weight: .bold, design: .rounded)).monospacedDigit()
                    .accessibilityLabel(service.reading.map { "iPhone battery \($0.percent) percent" } ?? "iPhone battery unavailable")
                Text(service.reading?.state.title ?? "Battery unavailable")
                Label(service.watchReady ? "Apple Watch paired · Aphelion installed" : "Install Aphelion on your paired Apple Watch",
                      systemImage: "applewatch")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
                Text("Open Aphelion on your Watch to check your phone. No account or server needed.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .preferredColorScheme(.dark)
        }
    }
}
