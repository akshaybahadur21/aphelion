import Foundation

struct FuelArcSnapshot {
    enum Age: Equatable {
        case unavailable
        case recent
        case lastKnown
    }

    let date: Date
    let reading: BatteryReading?
    let age: Age

    var progress: Double? {
        guard age == .recent else { return nil }
        return reading.map { Double($0.percent) / 100 }
    }

    /// Expresses only the age of a cached sample, never a live charging state.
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
        return [Self(date: now, reading: reading, age: .recent),
                Self(date: lastKnownAt, reading: reading, age: .lastKnown)]
    }
}
