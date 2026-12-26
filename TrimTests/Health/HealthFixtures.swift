import Foundation
@testable import Trim

/// Workouts and readings for tests. The workouts are a Fitness+ one and a
/// Garmin one that overlap.
enum HealthFixtures {
    static let utc = TimeZone(identifier: "UTC")!
    /// 2026-12-08 18:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_796_752_800)

    /// A workout of `minutes` starting `offset` minutes after `start`.
    static func workout(
        id: UUID = UUID(), name: String = "HIIT", source: String = "Fitness", offset: Double = 0,
        minutes: Double = 30, kcal: Double? = 210, timeZone: TimeZone? = utc
    ) -> HealthWorkout {
        let begins = start.addingTimeInterval(offset * 60)
        return HealthWorkout(
            id: id, name: name, sourceID: "id.\(source)", sourceName: source, start: begins,
            end: begins.addingTimeInterval(minutes * 60), timeZone: timeZone, kcal: kcal)
    }

    static func garmin(id: UUID = UUID(), kcal: Double? = 260) -> HealthWorkout {
        workout(id: id, name: "Cardio", source: "Garmin Connect", offset: -2, minutes: 35, kcal: kcal)
    }

    /// A weight or body fat reading taken `offset` seconds after `start`.
    static func reading(
        kind: WeightKind = .weight, value: Double = 80, offset: Double = 0, source: String = "Withings",
        id: UUID = UUID(), timeZone: TimeZone? = utc
    ) -> HealthReading {
        HealthReading(
            id: id, kind: kind, value: value, sourceID: "id.\(source)", sourceName: source,
            takenAt: start.addingTimeInterval(offset), timeZone: timeZone)
    }
}
