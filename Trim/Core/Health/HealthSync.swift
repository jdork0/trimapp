import Foundation
import GRDB

/// What a sync starts from, read from the settings.
struct HealthSyncState: Hashable, Sendable {
    var since: Date
    /// The stored `health_anchor`: the phone's ID, a colon and the anchor.
    var anchor: String?

    /// Nil when Apple Health or exercise tracking is off.
    static func fetch(_ db: Database) throws -> HealthSyncState? {
        let settings = try AppSettings.fetch(db)
        guard settings.exerciseMode != .off, let since = settings.healthSince else { return nil }
        let anchor = try String.fetchOne(
            db, sql: "SELECT value FROM setting WHERE key = ?", arguments: [AppSettings.Key.healthAnchor.rawValue])
        return HealthSyncState(since: since, anchor: anchor)
    }
}

enum HealthSyncError: Error, LocalizedError {
    /// Deleted in Health too, or Trim can't read it: Health doesn't say which.
    case workoutNotFound

    var errorDescription: String? {
        switch self {
        case .workoutNotFound:
            "Apple Health doesn't have this workout any more, or Trim can't read it. Check Trim's access in iOS Settings > Privacy & Security > Health."
        }
    }
}

/// Copies workouts from Apple Health into the day's exercise.
///
/// A workout missing from Health's answer is never treated as deleted:
/// without access, Health answers as if it had no workouts.
actor HealthSync {
    private let database: AppDatabase
    private let source: any WorkoutSource
    /// Identifies this phone. An anchor only means something on the phone it
    /// came from, and the database can move to another one in a backup.
    private let deviceID: @Sendable () async -> String?

    /// How long to keep looking for calories that a workout came without.
    static let calorieDays = 7

    init(database: AppDatabase, source: any WorkoutSource, deviceID: @escaping @Sendable () async -> String?) {
        self.database = database
        self.source = source
        self.deviceID = deviceID
    }

    /// False on a device without Apple Health.
    nonisolated var isAvailable: Bool { source.isAvailable }

    /// True when Apple Health is on but this phone has never asked for
    /// access, as after importing a backup on a new phone.
    func needsAccess() async throws -> Bool {
        guard source.isAvailable, try database.healthSyncState() != nil else { return false }
        return try await source.needsAccessRequest()
    }

    /// Asks for access, starts with today's workouts and syncs. When asking
    /// fails, Apple Health stays off.
    func turnOn(now: Date = .now) async throws {
        try await source.requestAccess()
        try database.setHealthSync(since: Calendar.gregorian(timeZone: .current).startOfDay(for: now))
        // It is on now; a failed sync is tried again the next time Trim opens.
        try? await sync(now: now)
    }

    /// Asks for access on a new phone and syncs, keeping the start date.
    func requestAccess() async throws {
        try await source.requestAccess()
        try? await sync()
    }

    func sync(now: Date = .now) async throws {
        guard source.isAvailable, let state = try database.healthSyncState(),
              try await !source.needsAccessRequest()
        else { return }
        let device = await deviceID()
        let changes = try await source.changes(since: state.since, anchor: HealthBookmark.decode(state.anchor, device: device))
        // Nothing changed, or Trim can't read workouts: which one can't be
        // known. Moving on could skip those workouts once access is allowed.
        let newAnchor = changes.isEmpty ? nil : device.map { HealthBookmark.encode(changes.anchor, device: $0) }
        guard try database.applyWorkouts(
            changes.added, deleted: changes.deleted, newAnchor: newAnchor, expected: state)
        else { return }

        let start = now.addingTimeInterval(-Double(Self.calorieDays) * 86_400)
        let pending = try database.workoutsWithoutCalories(from: start)
        if !pending.isEmpty {
            try database.fillWorkoutCalories(try await source.workouts(ids: pending))
        }
    }

    /// Brings back a workout deleted in Trim, read again from Health.
    func restore(_ deleted: DeletedWorkout) async throws {
        guard let id = UUID(uuidString: deleted.healthUuid),
              let workout = try await source.workouts(ids: [id]).first
        else { throw HealthSyncError.workoutNotFound }
        try database.restoreWorkout(workout)
    }
}
