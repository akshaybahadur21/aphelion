import Foundation

struct FuelArcSnapshot {
    enum Age: Equatable {
        case unavailable
        case recent
        case lastKnown
    }

    private static let chargingDisplayWindow: TimeInterval = 5 * 60

    let date: Date
    let reading: BatteryReading?
    let age: Age

    var progress: Double? {
        guard age == .recent else { return nil }
        return reading.map { Double($0.percent) / 100 }
    }

    var showsCharging: Bool {
        guard age == .recent, let reading, reading.state == .charging else { return false }
        return date < reading.measuredAt.addingTimeInterval(Self.chargingDisplayWindow)
    }

    /// Represents cached readings, not live charge state or a sampling schedule.
    /// With background checks Off, use the default age window for display only.
    static func timeline(for reading: BatteryReading?, refresh: WatchFaceRefresh, now: Date) -> [Self] {
        guard let reading, reading.isPlausible(at: now) else {
            return [Self(date: now, reading: nil, age: .unavailable)]
        }
        let minutes = refresh.minutes ?? WatchFaceRefresh.defaultValue.minutes ?? 30
        let lastKnownAt = reading.measuredAt.addingTimeInterval(TimeInterval(minutes * 60))
        guard lastKnownAt > now else {
            return [Self(date: now, reading: reading, age: .lastKnown)]
        }
        var entries = [Self(date: now, reading: reading, age: .recent)]
        let boltExpiresAt = reading.measuredAt.addingTimeInterval(Self.chargingDisplayWindow)
        if reading.state == .charging, now < boltExpiresAt, boltExpiresAt < lastKnownAt {
            entries.append(Self(date: boltExpiresAt, reading: reading, age: .recent))
        }
        entries.append(Self(date: lastKnownAt, reading: reading, age: .lastKnown))
        return entries
    }
}
