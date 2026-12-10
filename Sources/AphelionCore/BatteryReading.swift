import Foundation

enum ChargeState: String, Codable, CaseIterable {
    case charging, full, unplugged, unknown

    var title: String {
        switch self {
        case .charging: return "Charging"
        case .full: return "Full"
        case .unplugged: return "Not charging"
        case .unknown: return "Charge status unknown"
        }
    }
}

struct BatteryReading: Codable, Equatable {
    let percent: Int
    let state: ChargeState
    let measuredAt: Date

    init?(percent: Int, state: ChargeState, measuredAt: Date) {
        guard (0...100).contains(percent), measuredAt.timeIntervalSince1970.isFinite else { return nil }
        self.percent = percent
        self.state = state
        self.measuredAt = measuredAt
    }

    init?(level: Double, state: ChargeState, measuredAt: Date) {
        guard (0...1).contains(level) else { return nil }
        self.init(percent: Int((level * 100).rounded()), state: state, measuredAt: measuredAt)
    }

    var payload: [String: Any] {
        ["battery.percent": percent, "battery.state": state.rawValue,
         "battery.measuredAt": measuredAt.timeIntervalSince1970]
    }

    init?(payload: [String: Any]) {
        guard let percent = payload["battery.percent"] as? Int,
              let label = payload["battery.state"] as? String,
              let state = ChargeState(rawValue: label),
              let seconds = payload["battery.measuredAt"] as? Double else { return nil }
        self.init(percent: percent, state: state, measuredAt: Date(timeIntervalSince1970: seconds))
    }

    /// A reply is fresh only if the phone took the reading recently. Widgets never use this to claim live charging.
    func canShowCurrent(at now: Date) -> Bool {
        let age = now.timeIntervalSince(measuredAt)
        return (-5...30).contains(age)
    }

    func isPlausible(at now: Date) -> Bool {
        (0...100).contains(percent) && measuredAt.timeIntervalSince1970.isFinite
            && measuredAt <= now.addingTimeInterval(5)
    }
}


extension BatteryReading {
    /// Both Watch Connectivity channels can deliver the same (or an older) sample.
    func shouldReplace(_ existing: BatteryReading?, at now: Date) -> Bool {
        guard isPlausible(at: now) else { return false }
        return existing.map { measuredAt > $0.measuredAt } ?? true
    }

    /// Only these fields affect the complication's displayed value.
    func changesFaceValue(from previous: BatteryReading?) -> Bool {
        previous?.percent != percent || (previous?.state == .charging) != (state == .charging)
    }
}

/// A queued request is permission to take a fresh sample on arrival,
/// not a sample itself. Ignore requests that sat offline for too long.
struct BackgroundBatteryRequest {
    static let value = "battery.background.v1"
    static let timeKey = "request.issuedAt"
    static let maximumAge: TimeInterval = 60 * 60
    let issuedAt: Date

    var payload: [String: Any] {
        [BatteryCache.requestKey: Self.value, Self.timeKey: issuedAt.timeIntervalSince1970]
    }

    static func matches(_ payload: [String: Any]) -> Bool {
        payload[BatteryCache.requestKey] as? String == value
    }

    static func isCurrent(_ payload: [String: Any], now: Date) -> Bool {
        guard matches(payload), let issuedAt = payload[timeKey] as? Double, issuedAt.isFinite else { return false }
        let age = now.timeIntervalSince1970 - issuedAt
        return (-60...maximumAge).contains(age)
    }
}

enum BatteryCache {
    static let appGroup = "group.com.akshaybahadur.aphelion"
    static let key = "aphelion.latest-reading"
    static let widgetKind = "AphelionBattery"
    static let requestKey = "request"
    static let requestValue = "battery.v1"

    static func read(from defaults: UserDefaults, now: Date = .now) -> BatteryReading? {
        guard let data = defaults.data(forKey: key),
              let reading = try? JSONDecoder().decode(BatteryReading.self, from: data),
              reading.isPlausible(at: now) else { return nil }
        return reading
    }

    static func write(_ reading: BatteryReading, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(reading) else { return }
        defaults.set(data, forKey: key)
    }
}

#if DEBUG && targetEnvironment(simulator)
/// Synthetic samples for visual QA. Not included in device or Release builds.
enum SimulatorBatterySample: String {
    case fresh, full, stale, empty, settings

    static var selected: Self? {
        ProcessInfo.processInfo.environment["APHELION_UI_REVIEW"].flatMap(Self.init(rawValue:))
    }

    func reading(now: Date = .now) -> BatteryReading? {
        switch self {
        case .fresh, .settings:
            return BatteryReading(percent: 74, state: .charging, measuredAt: now)
        case .full:
            return BatteryReading(percent: 100, state: .full, measuredAt: now)
        case .stale:
            return BatteryReading(percent: 74, state: .charging, measuredAt: now.addingTimeInterval(-12 * 60))
        case .empty:
            return nil
        }
    }

    var isCurrent: Bool { self == .fresh || self == .full || self == .settings }
}
#endif

/// A reply to the Watch's scheduled request. If the complication-priority
/// channel isn't available, use the normal durable transfer queue.
enum BackgroundBatteryReply {
    enum Delivery: Equatable { case complication, queued, contextOnly }
    static let markerKey = "battery.background-reply"

    static func delivery(faceChanged: Bool, requestedInBackground: Bool,
                         complicationEnabled: Bool, priorityTransfersRemaining: Int) -> Delivery {
        if (faceChanged || requestedInBackground), complicationEnabled, priorityTransfersRemaining > 0 {
            return .complication
        }
        return requestedInBackground ? .queued : .contextOnly
    }

    static func queuedPayload(for reading: BatteryReading) -> [String: Any] {
        reading.payload.merging([markerKey: true]) { first, _ in first }
    }

    static func matches(_ payload: [String: Any]) -> Bool {
        payload[markerKey] as? Bool == true && BatteryReading(payload: payload) != nil
    }
}
