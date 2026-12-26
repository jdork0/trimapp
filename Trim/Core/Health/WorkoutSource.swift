import Foundation

/// One workout read from Apple Health.
struct HealthWorkout: Hashable, Sendable {
    var id: UUID
    /// "HIIT", from the workout's type, or "Indoor Run (5.01km / 35:00)".
    var name: String
    /// The bundle ID and name of the app that recorded it.
    var sourceID: String
    var sourceName: String
    var start: Date
    var end: Date
    /// Where it was recorded, when the app saved that.
    var timeZone: TimeZone?
    /// Active calories, or nil when Health has none or Trim can't read them.
    var kcal: Double?

    /// Whole calories, as the edit form shows them. 0 when there are none.
    var wholeKcal: Double {
        guard let kcal, kcal.isFinite, kcal > 0 else { return 0 }
        return kcal.rounded()
    }

    /// The row to add. It belongs to the day the workout started, where it
    /// was recorded, and stays there.
    var entry: ExerciseEntry {
        ExerciseEntry(
            date: .today(calendar: .gregorian(timeZone: timeZone ?? .current), now: start),
            description: name, kcal: wholeKcal, createdAt: start.timeIntervalSince1970,
            healthUuid: id.uuidString, sourceId: sourceID, sourceName: sourceName,
            startAt: start.timeIntervalSince1970, endAt: end.timeIntervalSince1970)
    }
}

/// What changed in Health since an anchor.
struct WorkoutChanges: Sendable {
    var added: [HealthWorkout]
    var deleted: [UUID]
    /// Where the next query continues from.
    var anchor: Data

    var isEmpty: Bool { added.isEmpty && deleted.isEmpty }
}

/// Where workouts come from: Apple Health, or a stand-in for tests and
/// previews.
protocol WorkoutSource: Sendable {
    var isAvailable: Bool { get }
    /// True when this phone has never asked for access. Whether access was
    /// then allowed can't be known: Health answers as if it had no workouts.
    func needsAccessRequest() async throws -> Bool
    func requestAccess() async throws
    /// The workouts that start at `since` or later, added or deleted after
    /// `anchor`. A nil or unreadable anchor reads them all.
    func changes(since: Date, anchor: Data?) async throws -> WorkoutChanges
    func workouts(ids: Set<UUID>) async throws -> [HealthWorkout]
}
