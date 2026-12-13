import SwiftUI
import WatchConnectivity
import WatchKit
import WidgetKit
import OSLog

@MainActor
final class WatchBatteryService: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var reading: BatteryReading?
    @Published private(set) var accent: WatchBatteryAccent = .muted
    @Published private(set) var refreshing = false
    @Published private(set) var unreachable = false
    static let instance = WatchBatteryService()
    private static let log = Logger(subsystem: "com.akshaybahadur.aphelion", category: "battery-refresh")
    private var requestID: UUID?
    private var immediateRequestSent = false
    private var deferredRequestAt: Date?
    private var publishedPreference: WatchFaceRefresh?
    private let local = UserDefaults.standard
    private let shared = UserDefaults(suiteName: BatteryCache.appGroup)

    override init() {
        super.init()
        #if DEBUG && targetEnvironment(simulator)
        if let sample = SimulatorBatterySample.selected {
            reading = sample.reading()
            accent = sample.isCurrent ? .freshSample : .muted
            unreachable = sample == .empty || sample == .stale
            return
        }
        #endif
        reading = BatteryCache.read(from: shared ?? local) ?? BatteryCache.read(from: local)
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    enum Trigger: Equatable {
        case openOrManual, foregroundTimer, backgroundTask
    }

    static let backgroundTaskID = "aphelion.battery-snapshot"
    private static let scheduledDateKey = "aphelion.preferred-wake"
    private static let scheduledModeKey = "aphelion.preferred-wake-mode"
    private static let lastWidgetRequestSampleKey = "aphelion.widget-request-sample"
    static let lastBackgroundWakeKey = "aphelion.last-background-wake"
    static let lastBackgroundSampleKey = "aphelion.last-background-sample"
    private var pendingTrigger: Trigger?
    private var pendingCompletion: (() -> Void)?
    private var timeout: Task<Void, Never>?
    private var scheduleToken: UUID?
    private var requestingMode: WatchFaceRefresh?
    private(set) var isInteractive = false

    func setInteractive(_ value: Bool) {
        guard isInteractive != value else { return }
        isInteractive = value
        if value { refresh() }
    }

    func refresh(_ trigger: Trigger = .openOrManual) {
        #if DEBUG && targetEnvironment(simulator)
        if SimulatorBatterySample.selected != nil { return }
        #endif
        guard isInteractive else { return }
        _ = beginRefresh(id: UUID(), trigger: trigger, completion: nil)
    }

    private func beginRefresh(id: UUID, trigger: Trigger, completion: (() -> Void)?) -> Bool {
        guard requestID == nil else { return false }
        guard WCSession.isSupported() else {
            accent = .muted
            unreachable = true
            return false
        }

        requestID = id
        pendingTrigger = trigger
        pendingCompletion = completion
        refreshing = true
        timeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            self?.finish(id, reading: nil)
        }
        if WCSession.default.activationState == .activated {
            request(id)
        } else {
            WCSession.default.activate()
        }
        return true
    }

    private func request(_ id: UUID) {
        let session = WCSession.default
        guard requestID == id, !immediateRequestSent, session.activationState == .activated else { return }
        guard pendingTrigger == .backgroundTask || isInteractive else {
            finish(id, reading: nil, cancelled: true)
            return
        }
        // Activation and live reachability can arrive separately. Give a
        // background wake the same bounded window as a foreground check.
        // If it never becomes reachable, finish() queues the durable request.
        guard session.isReachable else { return }
        immediateRequestSent = true
        session.sendMessage([BatteryCache.requestKey: BatteryCache.requestValue], replyHandler: { [weak self] response in
            let reading = BatteryReading(payload: response)
            Task { @MainActor in self?.finish(id, reading: reading) }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in self?.finish(id, reading: nil) }
        })
    }

    private func finish(_ id: UUID, reading newReading: BatteryReading?, cancelled: Bool = false) {
        guard requestID == id else { return }
        let trigger = pendingTrigger
        let completion = pendingCompletion
        requestID = nil
        immediateRequestSent = false
        pendingTrigger = nil
        pendingCompletion = nil
        timeout?.cancel()
        timeout = nil
        refreshing = false

        if let newReading, newReading.canShowCurrent(at: .now) {
            // Frequent in-app checks still save the latest timestamp. Avoid asking
            // WidgetKit to redraw every 15 seconds when its percentage is unchanged.
            receive(newReading, reloadUnchanged: trigger != .foregroundTimer,
                    scheduledReply: trigger == .backgroundTask)
            // A duplicate may have already arrived via the passive channel.
            if reading == newReading { accent = WatchBatteryAccent.receiving(newReading, at: .now) }
            unreachable = false
        } else if !cancelled {
            if trigger == .backgroundTask {
                Self.log.info("Scheduled live check didn't get a fresh reply")
                deferredRequestAt = .now
                enqueueDeferredRequest()
            } else {
                // A failed request must not hide a fresh sample already delivered
                // while that request was in flight.
                if !accent.isFresh(reading: reading, at: .now) { accent = .muted }
                unreachable = true
            }
        }

        completion?()
    }

    private func receive(_ newReading: BatteryReading, reloadUnchanged: Bool = true, scheduledReply: Bool = false) {
        let now = Date.now
        guard newReading.shouldReplace(reading, at: now) else { return }
        let faceValueChanged = newReading.changesFaceValue(from: reading)
        reading = newReading
        accent = WatchBatteryAccent.receiving(newReading, at: now)
        if accent == .freshSample { unreachable = false }
        BatteryCache.write(newReading, to: local)
        if let shared {
            BatteryCache.write(newReading, to: shared)
            if scheduledReply || WKApplication.shared().applicationState == .background {
                local.set(newReading.measuredAt.timeIntervalSince1970, forKey: Self.lastBackgroundSampleKey)
            }
            let mode = WatchFaceRefresh(storedValue: shared.string(forKey: WatchFaceRefresh.key))
            let lastRequestedSample = local.object(forKey: Self.lastWidgetRequestSampleKey) as? Date
            if reloadUnchanged || faceValueChanged || mode.shouldRestoreAccent(
                lastRequestedSample: lastRequestedSample, newSample: newReading.measuredAt, now: now
            ) {
                reloadBatteryWidgets(sample: newReading)
                Self.log.info("Saved new shared battery snapshot and requested a widget reload")
            }
        } else {
            Self.log.error("Shared Watch App Group unavailable")
        }
    }

    private func reloadBatteryWidgets(sample: BatteryReading?) {
        local.set(sample?.measuredAt, forKey: Self.lastWidgetRequestSampleKey)
        WidgetCenter.shared.reloadTimelines(ofKind: BatteryCache.widgetKind)
    }

    private func enqueueDeferredRequest() {
        guard let date = deferredRequestAt,
              WatchFaceRefresh(storedValue: local.string(forKey: WatchFaceRefresh.key)) != .off,
              WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        deferredRequestAt = nil
        let now = Date.now
        let request = BackgroundBatteryRequest(issuedAt: date)
        guard BackgroundBatteryRequest.isCurrent(request.payload, now: now) else { return }
        #if !targetEnvironment(simulator)
        // Keep one live request, even if several scheduled checks fire offline.
        let transfers = session.outstandingUserInfoTransfers.filter { BackgroundBatteryRequest.matches($0.userInfo) }
        for stale in transfers where !BackgroundBatteryRequest.isCurrent(stale.userInfo, now: now) {
            stale.cancel()
        }
        guard !transfers.contains(where: { BackgroundBatteryRequest.isCurrent($0.userInfo, now: now) }) else { return }
        session.transferUserInfo(request.payload)
        Self.log.info("Queued a battery request for background delivery")
        #endif
    }

    func receiveBackgroundConnectivity() async {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.activationState != .activated { session.activate() }
        // User info arrives by delegate. Reconcile context as soon as the
        // session activates, even if unrelated content is still pending at the
        // end of this bounded wake. The timestamp check deduplicates both.
        for _ in 0..<25 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            if session.activationState == .activated {
                if let latest = BatteryReading(payload: session.receivedApplicationContext) { receive(latest) }
                if !session.hasContentPending { return }
            }
        }
    }

    private func publishCompanionPreference(_ mode: WatchFaceRefresh) {
        guard publishedPreference != mode, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        do {
            try session.updateApplicationContext(mode.companionContext)
            publishedPreference = mode
        } catch {
            Self.log.error("Couldn't share the refresh preference with iPhone")
        }
    }

    func updateWidgetAgeWindow(_ mode: WatchFaceRefresh) {
        #if DEBUG && targetEnvironment(simulator)
        if SimulatorBatterySample.selected != nil { return }
        #endif
        guard let shared, WatchFaceRefresh(storedValue: shared.string(forKey: WatchFaceRefresh.key)) != mode else { return }
        shared.set(mode.rawValue, forKey: WatchFaceRefresh.key)
        reloadBatteryWidgets(sample: BatteryCache.read(from: shared))
    }

    func scheduleWatchFaceRefresh(_ mode: WatchFaceRefresh, afterWake: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        if SimulatorBatterySample.selected != nil { return }
        #endif
        publishCompanionPreference(mode)
        guard mode != .off else {
            // WatchKit has no cancellation call for this request. A previously
            // queued callback is harmless: it sees Off and exits without sampling.
            scheduleToken = nil
            requestingMode = nil
            deferredRequestAt = nil
            #if !targetEnvironment(simulator)
            if WCSession.isSupported(), WCSession.default.activationState == .activated {
                for transfer in WCSession.default.outstandingUserInfoTransfers
                where BackgroundBatteryRequest.matches(transfer.userInfo) {
                    transfer.cancel()
                }
            }
            #endif
            local.removeObject(forKey: Self.scheduledDateKey)
            local.removeObject(forKey: Self.scheduledModeKey)
            return
        }
        if mode == requestingMode && !afterWake { return }
        let storedMode = local.string(forKey: Self.scheduledModeKey)
            .flatMap(WatchFaceRefresh.init(rawValue:))
        let pending = afterWake || requestingMode != nil
            ? nil : local.object(forKey: Self.scheduledDateKey) as? Date
        guard let next = mode.preferredDate(now: .now, pending: pending, pendingMode: storedMode) else { return }

        let token = UUID()
        scheduleToken = token
        requestingMode = mode
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: next,
            userInfo: Self.backgroundTaskID as NSString
        ) { [weak self] error in
            let scheduled = error == nil
            Task { @MainActor in
                guard let self, self.scheduleToken == token else { return }
                self.requestingMode = nil
                self.scheduleToken = nil
                if scheduled {
                    self.local.set(next, forKey: Self.scheduledDateKey)
                    self.local.set(mode.rawValue, forKey: Self.scheduledModeKey)
                    Self.log.info("WatchKit accepted the preferred background wake")
                } else {
                    Self.log.error("WatchKit rejected the preferred background wake")
                    self.local.removeObject(forKey: Self.scheduledDateKey)
                    self.local.removeObject(forKey: Self.scheduledModeKey)
                }
            }
        }
    }

    func runWatchFaceRefresh() async {
        let mode = WatchFaceRefresh(storedValue: local.string(forKey: WatchFaceRefresh.key))
        guard mode != .off, !Task.isCancelled else { return }
        local.set(Date.now.timeIntervalSince1970, forKey: Self.lastBackgroundWakeKey)
        Self.log.info("Scheduled watch-face refresh granted")
        scheduleWatchFaceRefresh(mode, afterWake: true)
        let id = UUID()
        // Hold the SwiftUI background task until the reply, failure, timeout,
        // or cancellation. An unavailable phone never produces a newer timestamp.
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                guard !Task.isCancelled, beginRefresh(id: id, trigger: .backgroundTask, completion: {
                    continuation.resume()
                }) else {
                    continuation.resume()
                    return
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.finish(id, reading: nil, cancelled: true) }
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
            if activationState == .activated {
                self.publishedPreference = nil
                self.publishCompanionPreference(WatchFaceRefresh(storedValue: self.local.string(forKey: WatchFaceRefresh.key)))
                self.enqueueDeferredRequest()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            if let id = self.requestID { self.request(id) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let snapshot = BatteryReading(payload: userInfo) else { return }
        Task { @MainActor in self.receive(snapshot) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let snapshot = BatteryReading(payload: applicationContext) else { return }
        Task { @MainActor in self.receive(snapshot) }
    }
}

private struct BatteryScreen: View {
    @ObservedObject var service: WatchBatteryService
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @AppStorage(InAppRefresh.key) private var inAppRefresh: InAppRefresh = .defaultValue
    @AppStorage(WatchFaceRefresh.key) private var watchFaceRefresh: WatchFaceRefresh = .defaultValue
    @ScaledMetric(relativeTo: .largeTitle) private var percentageSize: CGFloat = 48
    #if DEBUG && targetEnvironment(simulator)
    @State private var showingSettings = SimulatorBatterySample.selected == .settings
    #else
    @State private var showingSettings = false
    #endif

    private var isInteractive: Bool { scenePhase == .active && !isLuminanceReduced }
    private var activeInterval: InAppRefresh? { isInteractive ? inAppRefresh : nil }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { time in
            let reading = service.reading
            let current = service.accent.isFresh(reading: reading, at: time.date)
            let isCharging = current && reading?.state == .charging
            ScrollView {
                VStack(spacing: 2) {
                    VStack(spacing: 2) {
                        Label("iPhone battery", systemImage: "iphone")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(EclipseTheme.muted)
                        Text(reading.map { "\($0.percent)%" } ?? "—")
                            .font(.system(size: percentageSize, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                            .foregroundStyle(current ? Color.white : EclipseTheme.muted)
                            .accessibilityLabel(reading.map { "iPhone battery \($0.percent) percent" } ?? "iPhone battery unavailable")
                        FuelGauge(percent: reading?.percent, isCurrent: current, height: 25,
                                  accent: EclipseTheme.lilac)
                            .shadow(color: isCharging && !isLuminanceReduced ? EclipseTheme.charging.opacity(0.22) : .clear,
                                    radius: 3)
                            .frame(maxWidth: 112)
                        status(reading: reading, isCurrent: current)
                            .font(.footnote.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 21)
                    }
                    .frame(maxWidth: .infinity)
                    HStack(spacing: 12) {
                        Button { service.refresh() } label: { actionIcon("arrow.clockwise") }
                            .accessibilityLabel("Refresh iPhone battery")
                            .disabled(service.refreshing)
                        Button { showingSettings = true } label: { actionIcon("gearshape") }
                            .accessibilityLabel("Refresh settings")
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 3)
            }
            .background(alignment: .topTrailing) {
                if !isLuminanceReduced {
                    EclipseRim(intensity: current ? 0.42 : 0.19)
                        .frame(width: 120, height: 120)
                        .padding(.top, 13)
                        .padding(.trailing, 1)
                }
            }
            .background {
                if !isLuminanceReduced {
                    EclipseTheme.night.ignoresSafeArea()
                }
            }
        }
        .sheet(isPresented: $showingSettings) {
            RefreshSettings(inApp: $inAppRefresh, watchFace: $watchFaceRefresh)
        }
        .onChange(of: isInteractive, initial: true) { _, value in
            service.setInteractive(value)
        }
        .onChange(of: watchFaceRefresh, initial: true) { _, mode in
            service.updateWidgetAgeWindow(mode)
            service.scheduleWatchFaceRefresh(mode)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { service.scheduleWatchFaceRefresh(watchFaceRefresh) }
        }
        .task(id: activeInterval) {
            guard let interval = activeInterval else { return }
            await interval.poll(isInteractive: { service.isInteractive }) {
                service.refresh(.foregroundTimer)
            }
        }
        .onOpenURL { _ in service.refresh() }
    }

    private func actionIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 44, height: 44)
            .foregroundStyle(EclipseTheme.lilac)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func status(reading: BatteryReading?, isCurrent: Bool) -> some View {
        if service.refreshing && !isCurrent {
            Text("Checking iPhone…").foregroundStyle(.secondary)
        } else if isCurrent, let reading {
            if reading.state == .charging {
                Label("Charging", systemImage: "bolt.fill").foregroundStyle(EclipseTheme.charging)
            } else {
                Text(reading.state.title)
            }
        } else if let reading {
            let age = reading.measuredAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
            Text("Last seen · \(age)")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Last seen \(age)")
        } else {
            Text(service.unreachable ? "iPhone unavailable" : "No reading yet").foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct RefreshSettings: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var inApp: InAppRefresh
    @Binding var watchFace: WatchFaceRefresh
    @AppStorage(WatchBatteryService.lastBackgroundWakeKey) private var lastWake: Double = 0
    @AppStorage(WatchBatteryService.lastBackgroundSampleKey) private var lastSample: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("While open", selection: $inApp) {
                        ForEach(InAppRefresh.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } footer: {
                    Text("Always checks on open. Pauses when the screen dims or you leave the app.")
                }
                Section {
                    Picker("Watch face", selection: $watchFace) {
                        ForEach(WatchFaceRefresh.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } footer: {
                    Text("Preferred interval. watchOS can delay or skip checks. Add Aphelion to your active face for best results.")
                }
                Section("Background status") {
                    statusRow("Watch woke", at: lastWake)
                    statusRow("Reading saved", at: lastSample)
                }
            }
            .navigationTitle("Refresh")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func statusRow(_ title: String, at seconds: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote)
            if seconds > 0, seconds.isFinite {
                Text(Date(timeIntervalSince1970: seconds), format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption2).foregroundStyle(EclipseTheme.muted)
            } else {
                Text("Not yet").font(.caption2).foregroundStyle(EclipseTheme.muted)
            }
        }
    }
}

@MainActor
private final class WatchLaunchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        _ = WatchBatteryService.instance
    }
}

@main @MainActor
struct AphelionWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchLaunchDelegate.self) private var launchDelegate

    var body: some Scene {
        WindowGroup {
            BatteryScreen(service: WatchBatteryService.instance)
                .tint(EclipseTheme.lilac)
                .preferredColorScheme(.dark)
        }
        .backgroundTask(.appRefresh(WatchBatteryService.backgroundTaskID)) {
            await WatchBatteryService.instance.runWatchFaceRefresh()
        }
        .backgroundTask(.watchConnectivity) {
            await WatchBatteryService.instance.receiveBackgroundConnectivity()
        }
    }
}
