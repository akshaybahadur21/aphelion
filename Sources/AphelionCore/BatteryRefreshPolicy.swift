import Foundation

enum WatchBatteryAccent: Equatable {
    case muted, freshSample

    /// The color describes a recent phone sample, regardless of how it arrived.
    static func receiving(_ reading: BatteryReading, at now: Date) -> Self {
        reading.canShowCurrent(at: now) ? .freshSample : .muted
    }

    func isFresh(reading: BatteryReading?, at now: Date) -> Bool {
        self == .freshSample && (reading?.canShowCurrent(at: now) ?? false)
    }
}

enum InAppRefresh: String, CaseIterable {
    case every15Seconds, every30Seconds, onOpenOnly

    static let key = "aphelion.in-app-refresh"
    static let defaultValue: Self = .every15Seconds

    var title: String {
        switch self {
        case .every15Seconds: return "Every 15 sec"
        case .every30Seconds: return "Every 30 sec"
        case .onOpenOnly: return "On open only"
        }
    }

    var interval: Duration? {
        switch self {
        case .every15Seconds: return .seconds(15)
        case .every30Seconds: return .seconds(30)
        case .onOpenOnly: return nil
        }
    }

    /// Opening the app is handled separately. Here every request follows a delay.
    @MainActor
    func poll(
        sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        isInteractive: () -> Bool,
        sample: () -> Void
    ) async {
        guard let interval else { return }
        while !Task.isCancelled && isInteractive() {
            do { try await sleep(interval) } catch { return }
            guard !Task.isCancelled, isInteractive() else { return }
            sample()
        }
    }
}

enum WatchFaceRefresh: String, CaseIterable {
    case every15Minutes, every30Minutes, every60Minutes, off

    static let key = "aphelion.watch-face-refresh"
    private static let contextKey = "battery.watchFaceRefresh.v1"

    /// The phone must receive an explicit preference; an older Watch or an
    /// uninitialized session is not a request to do background work.
    var companionContext: [String: Any] { [Self.contextKey: rawValue] }

    static func companionPreference(_ context: [String: Any]) -> Self? {
        (context[contextKey] as? String).flatMap(Self.init(rawValue:))
    }

    /// Keep a pending iOS wake even after the earliest date has passed. iOS
    /// may run it later, and replacing it on every app open can postpone it.
    func phonePreferredDate(now: Date, hasPendingRequest: Bool, lastSubmittedMode: Self?) -> Date? {
        guard let minutes, !(hasPendingRequest && lastSubmittedMode == self) else { return nil }
        return now.addingTimeInterval(TimeInterval(minutes * 60))
    }
    static let defaultValue: Self = .every30Minutes

    init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? Self.defaultValue
    }

    var title: String {
        switch self {
        case .every15Minutes: return "15 minutes"
        case .every30Minutes: return "30 minutes"
        case .every60Minutes: return "60 minutes"
        case .off: return "Off"
        }
    }

    var minutes: Int? {
        switch self {
        case .every15Minutes: return 15
        case .every30Minutes: return 30
        case .every60Minutes: return 60
        case .off: return nil
        }
    }

    /// With checks Off, keep the default coloring window for display only.
    func accentExpires(at measuredAt: Date) -> Date {
        measuredAt.addingTimeInterval(TimeInterval((minutes ?? Self.defaultValue.minutes ?? 30) * 60))
    }

    /// Even if the percentage is identical, refresh an expired arc once a new
    /// sample is cached. Compare against the last reload request, not the last
    /// sample (foreground polls may keep the cache newer than the displayed arc).
    func shouldRestoreAccent(lastRequestedSample: Date?, newSample: Date, now: Date) -> Bool {
        guard accentExpires(at: newSample) > now else { return false }
        guard let lastRequestedSample else { return true }
        return accentExpires(at: lastRequestedSample) <= now
    }

    /// WidgetKit may re-read the cache at or after this point. This does not
    /// wake the phone, make an older reading fresh, or enforce a redraw deadline.
    func cacheReloadDate(now: Date) -> Date? {
        minutes.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
    }

    /// A preferred OS wake, never a deadline. Don't postpone an existing request
    /// simply because the user opens or closes the app before its preferred time.
    func preferredDate(now: Date, pending: Date?, pendingMode: Self?) -> Date? {
        guard let minutes else { return nil }
        if let pending, pendingMode == self, pending > now { return nil }
        return now.addingTimeInterval(TimeInterval(minutes * 60))
    }
}
