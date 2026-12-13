import SwiftUI
import UIKit
import WatchConnectivity
import BackgroundTasks
import OSLog

@MainActor
final class PhoneBatteryService: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var reading: BatteryReading?
    @Published private(set) var watchReady = false
    static let instance = PhoneBatteryService()
    private var observers: [NSObjectProtocol] = []
    private var publishedToWatch: BatteryReading?

    override init() {
        super.init()
        #if DEBUG && targetEnvironment(simulator)
        if let sample = SimulatorBatterySample.selected {
            reading = sample.reading()
            watchReady = sample != .empty
            return
        }
        #endif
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
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in PhoneBatteryBackgroundRefresh.reconcile() }
        })
        sampleAndPublish()
    }

    var hasActiveWatchSession: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated
    }

    var companionRefreshMode: WatchFaceRefresh? {
        guard hasActiveWatchSession else { return nil }
        let session = WCSession.default
        guard session.isPaired, session.isWatchAppInstalled else { return nil }
        return WatchFaceRefresh.companionPreference(session.receivedApplicationContext)
    }

    func publishBackgroundSample() -> Bool {
        guard let mode = companionRefreshMode, mode != .off else { return false }
        return sampleAndPublish(requestedInBackground: true)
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

    @discardableResult
    private func sampleAndPublish(requestedInBackground: Bool = false) -> Bool {
        reading = sample()
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        watchReady = session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
        guard watchReady, let reading else { return false }
        var submitted = false
        let changed = reading.changesFaceValue(from: publishedToWatch)
        do {
            try session.updateApplicationContext(reading.payload)
            publishedToWatch = reading
            submitted = true
        } catch {
            // The high-priority path can still be attempted if available.
        }
        #if !targetEnvironment(simulator)
        switch BackgroundBatteryReply.delivery(
            faceChanged: changed, requestedInBackground: requestedInBackground,
            complicationEnabled: session.isComplicationEnabled,
            priorityTransfersRemaining: session.remainingComplicationUserInfoTransfers
        ) {
        case .complication:
            session.transferCurrentComplicationUserInfo(reading.payload)
            submitted = true
        case .queued:
            // Keep at most the latest durable reply, without touching any
            // other user-info or high-priority transfers.
            for transfer in session.outstandingUserInfoTransfers
            where BackgroundBatteryReply.matches(transfer.userInfo) {
                transfer.cancel()
            }
            session.transferUserInfo(BackgroundBatteryReply.queuedPayload(for: reading))
            submitted = true
        case .contextOnly:
            break
        }
        #endif
        return submitted
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.sampleAndPublish()
            PhoneBatteryBackgroundRefresh.reconcile()
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.sampleAndPublish()
            PhoneBatteryBackgroundRefresh.reconcile()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in PhoneBatteryBackgroundRefresh.reconcile() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in
            self.watchReady = false
            self.publishedToWatch = nil
        }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard BackgroundBatteryRequest.isCurrent(userInfo, now: .now) else { return }
        Task { @MainActor in self.sampleAndPublish(requestedInBackground: true) }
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

/// A second, independent opportunity to sample on iOS even when watchOS
/// hasn't run its own check. No network, notifications, or fixed interval.
@MainActor
private enum PhoneBatteryBackgroundRefresh {
    private static let identifier = "com.akshaybahadur.aphelion.battery-refresh"
    private static let modeKey = "aphelion.phone-scheduled-watch-mode"
    private static let log = Logger(subsystem: "com.akshaybahadur.aphelion", category: "battery-refresh")
    private static var registered = false
    private static var revision = 0

    static func register() {
        #if !targetEnvironment(simulator)
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            Task { @MainActor in
                guard let refresh = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                handle(refresh)
            }
        }
        if !registered { log.error("iPhone battery refresh registration failed") }
        #endif
    }

    static func reconcile() {
        guard registered else { return }
        let service = PhoneBatteryService.instance
        guard service.hasActiveWatchSession else { return }
        revision += 1
        let currentRevision = revision
        let scheduler = BGTaskScheduler.shared
        guard let mode = service.companionRefreshMode, mode != .off else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            UserDefaults.standard.removeObject(forKey: modeKey)
            return
        }
        let requestIdentifier = identifier
        scheduler.getPendingTaskRequests { requests in
            let hasPendingRequest = requests.contains { $0.identifier == requestIdentifier }
            Task { @MainActor in
                guard revision == currentRevision, service.companionRefreshMode == mode else { return }
                let lastMode = UserDefaults.standard.string(forKey: modeKey).flatMap(WatchFaceRefresh.init(rawValue:))
                guard let due = mode.phonePreferredDate(now: .now, hasPendingRequest: hasPendingRequest,
                                                        lastSubmittedMode: lastMode) else { return }
                let request = BGAppRefreshTaskRequest(identifier: identifier)
                request.earliestBeginDate = due
                do {
                    try scheduler.submit(request)
                    UserDefaults.standard.set(mode.rawValue, forKey: modeKey)
                } catch {
                    log.error("iOS rejected the preferred battery refresh: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    private static func handle(_ task: BGAppRefreshTask) {
        let service = PhoneBatteryService.instance
        // iOS can cold-launch the app for this task. Allow activation to finish
        // before reading the paired Watch's preference or sending a snapshot.
        let work = Task { @MainActor in
            var submitted = false
            defer {
                task.expirationHandler = nil
                task.setTaskCompleted(success: submitted)
            }
            for _ in 0..<30 {
                if service.hasActiveWatchSession || Task.isCancelled { break }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            reconcile()
            submitted = service.publishBackgroundSample()
            log.info("iPhone background wake; battery transfer queued: \(submitted)")
        }
        task.expirationHandler = { work.cancel() }
    }
}

@MainActor
private final class PhoneLaunchDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        PhoneBatteryBackgroundRefresh.register()
        _ = PhoneBatteryService.instance
        return true
    }
}

@main @MainActor
struct AphelionPhoneApp: App {
    @UIApplicationDelegateAdaptor(PhoneLaunchDelegate.self) private var launchDelegate

    var body: some Scene {
        WindowGroup {
            PhoneRoot(service: PhoneBatteryService.instance)
                .tint(EclipseTheme.lilac)
                .preferredColorScheme(.dark)
        }
    }
}

private struct PhoneRoot: View {
    @ObservedObject var service: PhoneBatteryService

    var body: some View {
        PhoneBatteryScreen(reading: service.reading, watchReady: service.watchReady)
    }
}

private struct PhoneBatteryScreen: View {
    let reading: BatteryReading?
    let watchReady: Bool

    @ScaledMetric(relativeTo: .largeTitle) private var percentageSize: CGFloat = 76

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 5) {
                        Text("Aphelion")
                            .font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("iPhone battery on your wrist")
                            .font(.subheadline)
                            .foregroundStyle(EclipseTheme.muted)
                    }
                    .multilineTextAlignment(.center)

                    batteryHero
                    watchPanel
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background {
            EclipseTheme.night.ignoresSafeArea()
        }
    }

    private var batteryHero: some View {
        VStack(spacing: 7) {
            Text(reading.map { "\($0.percent)%" } ?? "—")
                .font(.system(size: percentageSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(.white)
                .accessibilityLabel(reading.map { "iPhone battery \($0.percent) percent" } ?? "iPhone battery unavailable")

            if let reading {
                if reading.state == .charging {
                    Label("Charging", systemImage: "bolt.fill")
                        .foregroundStyle(EclipseTheme.charging)
                } else {
                    Text(reading.state.title)
                        .foregroundStyle(EclipseTheme.muted)
                }

                Text("Last checked \(reading.measuredAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(EclipseTheme.muted)
                    .padding(.top, 4)
            } else {
                Text("No battery reading yet")
                    .foregroundStyle(EclipseTheme.muted)
            }
        }
        .font(.subheadline.weight(.semibold))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 34)
        .frame(maxWidth: .infinity, minHeight: 265)
        .background {
            EclipseRim(intensity: 0.92, stars: true)
        }
    }

    private var watchPanel: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: "applewatch")
                .font(.title2.weight(.medium))
                .foregroundStyle(EclipseTheme.lilac)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text("Apple Watch")
                    .font(.headline)
                Text(watchReady
                     ? "Paired · Aphelion installed"
                     : "Pair your Watch and install Aphelion.")
                    .font(.subheadline)
                    .foregroundStyle(EclipseTheme.muted)
                if watchReady {
                    Text("Open Aphelion on your Watch to check your phone.")
                        .font(.caption)
                        .foregroundStyle(EclipseTheme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20).fill(EclipseTheme.panel)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(EclipseTheme.lilac.opacity(0.18), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
    }
}
