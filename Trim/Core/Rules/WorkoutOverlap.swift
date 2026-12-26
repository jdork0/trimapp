import Foundation

/// Finds workouts that two apps recorded at once, such as a Fitness+ workout
/// that a Garmin watch also tracked, so only one of them counts.
///
/// Worked out from a day's entries whenever it is needed and never stored,
/// like the day's totals.
enum WorkoutOverlap {
    /// The synced workouts that don't count: each one's `healthUuid`, with
    /// the name of the app that recorded the workout counted instead.
    /// Typed-in exercise always counts, because it has no times to compare.
    static func uncounted(_ entries: [ExerciseEntry]) -> [String: String] {
        var counted: [ExerciseEntry] = []
        var uncounted: [String: String] = [:]
        for entry in entries.filter(\.isSynced).sorted(by: countsBefore) {
            guard let uuid = entry.healthUuid else { continue }
            if let other = counted.first(where: { isPair($0, entry) }) {
                uncounted[uuid] = other.sourceName ?? "another app"
            } else {
                counted.append(entry)
            }
        }
        return uncounted
    }

    /// True for two synced workouts from different apps that share at least
    /// half of the shorter one's time.
    static func isPair(_ a: ExerciseEntry, _ b: ExerciseEntry) -> Bool {
        guard a.isSynced, b.isSynced, a.sourceId != b.sourceId,
              let aStart = a.startAt, let aEnd = a.endAt, let bStart = b.startAt, let bEnd = b.endAt
        else { return false }
        let shared = min(aEnd, bEnd) - max(aStart, bStart)
        return shared > 0 && shared >= min(aEnd - aStart, bEnd - bStart) / 2
    }

    /// The order in which workouts get to count: the user's choice, then one
    /// with calories, then fewer calories, so a wrong match never raises the
    /// budget. The start and ID only make the order stable.
    private static func countsBefore(_ a: ExerciseEntry, _ b: ExerciseEntry) -> Bool {
        if a.preferred != b.preferred { return a.preferred }
        if (a.kcal > 0) != (b.kcal > 0) { return a.kcal > 0 }
        if a.kcal != b.kcal { return a.kcal < b.kcal }
        if a.startAt != b.startAt { return (a.startAt ?? 0) < (b.startAt ?? 0) }
        return (a.healthUuid ?? "") < (b.healthUuid ?? "")
    }
}
