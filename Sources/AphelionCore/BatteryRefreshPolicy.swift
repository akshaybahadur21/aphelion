import Foundation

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

    /// A preferred OS wake, never a deadline. Don't postpone an existing request
    /// simply because the user opens or closes the app before its preferred time.
    func preferredDate(now: Date, pending: Date?, pendingMode: Self?) -> Date? {
        guard let minutes else { return nil }
        if let pending, pendingMode == self, pending > now { return nil }
        return now.addingTimeInterval(TimeInterval(minutes * 60))
    }
}
